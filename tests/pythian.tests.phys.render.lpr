(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.phys.render;

{$mode delphi}
{$H+}
{$modeswitch nestedprocvars}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Math,
  pythian.audio,
  pythian.hash,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.exciter.pluck, pythian.phys.strings.sav,
  pythian.phys.performer.fretted,
  pythian.tone.rig,
  pythian.phys.render;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AMsg);
    Halt(1);
  end;
end;

function HashFloatSamples(const ASamples: TPhysFloatSamples): String;
var
  LBytes: array of Byte;
  LH: TSha256Hasher;
begin
  if Length(ASamples) = 0 then Exit('empty');
  SetLength(LBytes, Length(ASamples) * SizeOf(Single));
  Move(ASamples[0], LBytes[0], Length(LBytes));
  LH := TSha256Hasher.Create;
  try
    LH.Update(LBytes, 0, Length(LBytes));
    Result := LH.Finish;
  finally
    LH.Free;
  end;
  Check(Length(Result) = 64, 'SHA-256 hex length');
end;

procedure TestFrettedChordReleases;
const
  CRate = 48000;
var
  LNotes: TMusicalNoteRequests;
  LEvents: TStringGestureEvents;
  LPlayer: TFrettedPerformerPlanner;
  I: Integer;
begin
  SetLength(LNotes, 4);
  for I := 0 to High(LNotes) do
  begin
    LNotes[I].StartFrame := (I div 2) * CRate + (I mod 2) * (CRate div 100);
    LNotes[I].EndFrame := LNotes[I].StartFrame + CRate div 3;
    LNotes[I].MidiNote := 53 + (I mod 2) * 7;
    LNotes[I].Velocity01 := 0.65;
    LNotes[I].ChordGroupId := I div 2;
  end;
  LNotes[3].Staccato01 := 1.0;
  LPlayer := TFrettedPerformerPlanner.Create(
    DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft), CRate, 42);
  try
    LEvents := LPlayer.PlanGestures(LNotes);
  finally
    LPlayer.Free;
  end;
  Check(Length(LEvents) = 4, 'Missing note in two strummed chords');
  Check(not LEvents[0].PhraseFinal and not LEvents[1].PhraseFinal,
    'Interior chord rang across a written rest');
  Check(LEvents[2].PhraseFinal and not LEvents[3].PhraseFinal,
    'Final strum must respect each string''s staccato setting');
  for I := 0 to High(LNotes) do
    Check(LEvents[I].EndFrame = LNotes[I].EndFrame, 'Strum moved a gate');
end;

procedure TestAllCatalogMappings;
const
  CIds: array[0..32] of String = (
    'clean-guitar', 'crunch-guitar', 'fuzz-guitar', 'jazz-guitar',
    'picked-rock-bass', 'fingered-ebass', 'slap-bass',
    'acoustic-guitar', 'nylon-guitar', 'mandolin', 'banjo', 'charango',
    'cuatro', 'appalachian-dulcimer', 'concert-harp', 'kora', 'upright-bass', 'guitarron',
    'sitar', 'biwa', 'shamisen', 'koto', 'oud', 'berimbau',
    'solo-violin', 'folk-fiddle', 'bowed-viola', 'solo-cello', 'cello-bass',
    'bowed-strings', 'pizzicato-strings',
    'grand-piano', 'harpsichord'
  );
var
  I: Integer;
  LKind: TPhysicalInstrumentKind;
  LProf: TPhysicalRigProfile;
begin
  for I := 0 to High(CIds) do
  begin
    Check(TryMapRecipeIdToPhysicalKind(CIds[I], LKind), 'Map catalog ID: ' + CIds[I]);
    LProf := DefaultPhysicalRigProfile(LKind, pqtDraft);
    Check(Length(LProf.Strings) >= 1, 'Strings defined for ' + CIds[I]);
  end;
  Check(TryMapRecipeIdToPhysicalKind('upright-piano', LKind), 'Map upright-piano');
  Check(TryMapRecipeIdToPhysicalKind('clavinet', LKind), 'Map clavinet');
  Check(not TryMapRecipeIdToPhysicalKind('analog-bass', LKind), 'Electronic synth excluded');
  Check(not TryMapRecipeIdToPhysicalKind('unison-pad', LKind), 'Electronic pad excluded');
  WriteLn('PASS: All 35 string catalog IDs mapped cleanly; electronic synths excluded.');
end;

procedure TestParallelVsSequentialDeterminismAndDynamicSwitch;
const
  CRate = 48000;
  CTotalFrames = 48000 * 3; { 3.0 seconds }
var
  LLedgers: TPhysicalRoleLedgers;
  LPar, LSeq: TPhysicalRoleRenderResults;
  LAcBright, LAcDark: TAcousticProfile;
  LResBright, LResDark: TPhysicalRoleRenderResult;
  LNote: TMusicalNoteRequest;
  I, R: Integer;
  HPar, HSeq: String;
  LDiff: Double;
  LCalls: Integer;
  LCancel: Boolean;

  procedure CallerWork;
  begin
    Inc(LCalls);
    if LCancel then raise EAbort.Create('stop kit');
  end;

begin
  InitPhysicalRoleLedgers(LLedgers);
  LCalls := 0;
  LCancel := False;
  RenderPhysicalRoleStemsParallel(LLedgers, CRate, CTotalFrames, pqtDraft,
    DefaultAcousticProfile, 4, 202601, LPar, nil, nil, 1, CallerWork);
  Check(LCalls = 1, 'Caller work skipped without strings');
  LLedgers[0].DefaultInstrumentId := 'picked-rock-bass';
  LLedgers[1].DefaultInstrumentId := 'clean-guitar';
  LLedgers[2].DefaultInstrumentId := 'fuzz-guitar';

  { Bass: 4 steady eighth/quarter root hits }
  for I := 0 to 3 do
  begin
    LNote := Default(TMusicalNoteRequest);
    LNote.StartFrame := Int64(I) * 24000;
    LNote.EndFrame := LNote.StartFrame + 20000;
    LNote.MidiNote := 40 + (I mod 2) * 3;
    LNote.Velocity01 := 0.85;
    LNote.ChordGroupId := -1;
    AppendPhysicalLedgerNote(LLedgers[0], LNote, 'picked-rock-bass');
  end;

  { Harmony: Dynamic Graph 2 mid-song switch clean-guitar -> crunch-guitar! }
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 0; LNote.EndFrame := 40000; LNote.MidiNote := 52; LNote.Velocity01 := 0.72; LNote.ChordGroupId := 1;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'clean-guitar');
  LNote.MidiNote := 59;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'clean-guitar');

  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 48000; LNote.EndFrame := 92000; LNote.MidiNote := 40; LNote.Velocity01 := 0.92; LNote.ChordGroupId := 2;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'crunch-guitar');
  LNote.MidiNote := 47;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'crunch-guitar');

  { Lead: singing fuzz notes }
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 12000; LNote.EndFrame := 56000; LNote.MidiNote := 64; LNote.Velocity01 := 0.88; LNote.Expressive01 := 0.85; LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  LNote.StartFrame := 60000; LNote.EndFrame := 102000; LNote.MidiNote := 67; LNote.Velocity01 := 0.92; LNote.Expressive01 := 0.90; LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');

  LAcBright := DefaultAcousticProfile;
  LAcBright.Valid := True;
  LAcBright.Brightness01 := 0.85;
  LAcBright.GuitarFuzz01 := 0.85;
  LAcBright.Grit01 := 0.82;
  LAcBright.SubWeight01 := 0.70;
  LAcBright.AttackSoftness01 := 0.15;
  LAcBright.SpaceTail01 := 0.45;
  LAcBright.MidStereoWidth01 := 0.70;
  LAcBright.DynamicRange01 := 0.50;

  LCancel := True;
  try
    RenderPhysicalRoleStemsParallel(LLedgers, CRate, CTotalFrames, pqtDraft,
      LAcBright, 4, 202601, LPar, nil, nil, 1, CallerWork);
    Check(False, 'Caller cancellation was swallowed');
  except
    on E: EAbort do Check(E.Message = 'stop kit', 'Wrong cancellation');
  end;
  LCancel := False;
  RenderPhysicalRoleStemsParallel(LLedgers, CRate, CTotalFrames, pqtDraft,
    LAcBright, 4, 202601, LPar, nil, nil, 1, CallerWork);
  Check(LCalls = 3, 'Caller work must run once per render');

  for R := 0 to 2 do
  begin
    RenderPhysicalRoleStem(LLedgers[R], CRate, CTotalFrames, pqtDraft, LAcBright, 4, 202601, LSeq[R]);
    Check(LPar[R].Active and LSeq[R].Active, Format('Role %d active', [R]));
    Check(LPar[R].RmsLevel > 0.02, Format('Role %d non-silent RMS=%.4f', [R, LPar[R].RmsLevel]));
    HPar := HashFloatSamples(LPar[R].Samples);
    HSeq := HashFloatSamples(LSeq[R].Samples);
    Check(HPar = HSeq, Format('Role %d parallel vs sequential bit-exact mismatch', [R]));
    WriteLn(Format('PASS: Role %d (%s) parallel==sequential SHA256=%s... RMS=%.4f Peak=%.4f Rigs=%d',
      [R, LPar[R].Summary, Copy(HPar, 1, 12), LPar[R].RmsLevel, LPar[R].PeakLevel, LPar[R].RigCount]));
  end;
  Check(LPar[1].RigCount = 2, 'Dynamic mid-song instrument switch created 2 persistent rigs on Harmony');

  Check((Length(LPar[0].Players) = 1) and (LPar[0].Players[0].DirectLowMix > 0) and
    (LPar[0].Players[0].NoteCount = 4) and LPar[0].Players[0].Amplified,
    'Picked bass signal path missing from the rendered players');
  Check((Length(LPar[1].Players) = 2) and (LPar[1].Players[0].InstrumentId = 'clean-guitar') and
    (LPar[1].Players[1].InstrumentId = 'crunch-guitar') and
    (LPar[1].Players[1].DirectLowMix = 0), 'Instrument switch lost a player or leaked bass');

  { Verify continuous AcousticProfile adaptation changes physical tone with zero genre branches }
  LAcDark := LAcBright;
  LAcDark.Brightness01 := 0.15;
  LAcDark.GuitarFuzz01 := 0.10;
  LAcDark.Grit01 := 0.12;
  RenderPhysicalRoleStem(LLedgers[2], CRate, CTotalFrames, pqtDraft, LAcBright, 4, 202601, LResBright);
  RenderPhysicalRoleStem(LLedgers[2], CRate, CTotalFrames, pqtDraft, LAcDark, 4, 202601, LResDark);
  Check(LResBright.Players[0].InputGainDb > LResDark.Players[0].InputGainDb,
    'Rendered player reported stock gain instead of acoustic adaptation');
  LDiff := 0.0;
  for I := 0 to High(LResBright.Samples) do
    LDiff := LDiff + Abs(ToFloat64(LResBright.Samples[I]) - ToFloat64(LResDark.Samples[I]));
  LDiff := LDiff / ToFloat64(Max(1, Length(LResBright.Samples)));
  Check(LDiff > 0.005, Format('AcousticProfile adaptation produced audible physical change (meanDiff=%.5f)', [LDiff]));
  WriteLn(Format('PASS: Continuous AcousticProfile adaptation verified (meanDiff=%.5f).', [LDiff]));
end;

procedure TestDrivenLeadVoices;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  N: TMusicalNoteRequest;
  A, B, C: TPhysicalRoleRenderResult;
  procedure Play(const ARole: Integer; out AResult: TPhysicalRoleRenderResult);
  begin
    L[2].RoleIndex := ARole;
    RenderPhysicalRoleStem(L[2], Rate, Rate div 2, pqtDraft, DefaultAcousticProfile, 0, 71, AResult);
  end;
begin
  InitPhysicalRoleLedgers(L);
  N := Default(TMusicalNoteRequest);
  N.EndFrame := Rate div 3;
  N.ChordGroupId := 1;
  N.MidiNote := 62;
  N.Velocity01 := 0.63;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  N.MidiNote := 65;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  Play(2, A);
  Play(2, B);
  Check((A.NoteCount = 2) and (Pos('paired fuzz-guitar(1)', A.Summary) > 0) and
    (A.RmsLevel > 0.001) and (HashFloatSamples(A.Samples) = HashFloatSamples(B.Samples)),
    'Simultaneous driven lead pitches need two reproducible amp paths');
  Check((Length(A.Players) = 2) and not A.Players[0].Partner and A.Players[1].Partner and
    (A.Players[1].NoteCount = 1), 'Second lead voice missing from player list');
  Play(1, C);
  Check((C.NoteCount = 2) and (Pos('paired ', C.Summary) = 0), 'Split a backing chord');
  L[2].Notes[0].Request.StrumStepFrames := 120;
  L[2].Notes[1].Request.StrumStepFrames := 120;
  Play(2, C);
  Check((C.NoteCount = 2) and (Pos('paired ', C.Summary) = 0) and
    (HashFloatSamples(C.Samples) <> HashFloatSamples(A.Samples)), 'Split an intentional strum');
  L[2].Notes[0].Request.StrumStepFrames := 0;
  L[2].Notes[1].Request.StrumStepFrames := 0;
  N.MidiNote := 69;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  Play(2, C);
  Check((C.NoteCount = 3) and (Pos('paired ', C.Summary) = 0), 'Split a larger chord');
end;

procedure TestCommonLeadNotes;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  A, B: TPhysicalRoleRenderResult;
  R: TPhysicalLeadRoutes;
  N: TMusicalNoteRequest;
  procedure Attack(const ABeat, AGroup, APitch: Integer);
  begin
    N := Default(TMusicalNoteRequest);
    N.StartFrame := ABeat * 2000;
    N.EndFrame := N.StartFrame + 2000;
    N.MidiNote := APitch;
    N.ChordGroupId := AGroup;
    N.Velocity01 := 0.63;
    AppendPhysicalLedgerNote(L[2], N, '');
  end;
  procedure ExpectOrder(const AIndices: array of Integer; const AMessage: String);
  var
    I: Integer;
  begin
    R := PlanPhysicalLeadVoices(L[2], Rate);
    Check(Length(R) = Length(AIndices), AMessage + ' (count)');
    for I := 0 to High(AIndices) do
      Check(R[I].SourceIndex = AIndices[I], AMessage + ' at ' + IntToStr(I));
  end;
begin
  InitPhysicalRoleLedgers(L);
  L[2].DefaultInstrumentId := 'fuzz-guitar';
  Attack(0, 1, 67);
  Attack(0, 1, 70);
  Attack(1, 2, 63);
  Attack(1, 2, 67);
  Attack(2, -1, 63);
  ExpectOrder([1, 0, 2, 3, 4], 'Lost common note moving up in the pair');
  Check(not R[0].Partner and R[1].Partner and not R[2].Partner and
    R[3].Partner and not R[4].Partner, 'Moved a player slot');
  RenderPhysicalRoleStem(L[2], Rate, Rate div 2, pqtDraft, DefaultAcousticProfile, 0, 71, A);
  Check((A.NoteCount = 5) and (Length(A.Players) = 2) and
    (A.Players[0].NoteCount = 3) and (A.Players[1].NoteCount = 2) and
    (L[2].Notes[0].Request.MidiNote = 67) and not L[2].Notes[0].Request.RoleContinues,
    'Changed the ledger or lost a pick attack');
  N := L[2].Notes[0].Request;
  L[2].Notes[0].Request := L[2].Notes[1].Request;
  L[2].Notes[1].Request := N;
  RenderPhysicalRoleStem(L[2], Rate, Rate div 2, pqtDraft, DefaultAcousticProfile, 0, 71, B);
  Check(HashFloatSamples(A.Samples) = HashFloatSamples(B.Samples),
    'Input order changed the sound of the same resolved pair');
  L[2].Notes[4].Request.MidiNote := 67;
  ExpectOrder([1, 0, 3, 2, 4], 'Lost a higher resolution');
  L[2].Notes[4].InstrumentId := 'crunch-guitar';
  ExpectOrder([0, 1, 2, 3, 4], 'Followed the pitch into another instrument');

  InitPhysicalRoleLedgers(L);
  L[2].DefaultInstrumentId := 'crunch-guitar';
  Attack(0, -1, 67);
  Attack(1, 1, 63);
  Attack(1, 1, 67);
  Attack(2, 2, 67);
  Attack(2, 2, 70);
  ExpectOrder([0, 2, 1, 3, 4], 'Lost common note moving down in the pair');
  L[2].Notes[3].Request.MidiNote := 62;
  L[2].Notes[4].Request.MidiNote := 67;
  ExpectOrder([0, 2, 1, 4, 3], 'Did not carry the opening voice across both pairs');
  Dec(L[2].Notes[0].Request.EndFrame, Rate div 50);
  ExpectOrder([0, 2, 1, 4, 3], 'Rejected a short gap');
  Dec(L[2].Notes[0].Request.EndFrame);
  ExpectOrder([0, 1, 2, 3, 4], 'Joined across a rest');
  L[2].Notes[0].Request.EndFrame := 2001;
  ExpectOrder([0, 1, 2, 3, 4], 'Joined overlapping attacks');
  L[2].Notes[0].Request.EndFrame := 2000;
  L[2].Notes[2].Request.StrumStepFrames := 80;
  ExpectOrder([0, 1, 2, 3, 4], 'Routed through a strum');
  Check(not R[2].Partner and R[4].Partner, 'Split a partial strum');
end;

procedure TestStrokeClock;
const
  CRate = 48000;
  COrigin = Int64(4294967296);
var
  P: TPhysicalRigProfile;
  L: TPhysicalRoleLedgers;
  N: TMusicalNoteRequest;
  A, B: TPluckExciter;
  Key: Cardinal;
  First, Second, Replayed, NextStroke: String;

  function Trace(const AExciter: TPluckExciter; const AKey: Cardinal): String;
  var
    S: TSavPhysicalString;
    TraceSamples: TPhysFloatSamples;
    I: Integer;
    U, V: Double;
  begin
    { Use a fresh string to compare only the contact. Old vibrations on
      a live string are supposed to change the sound of the next pick. }
    S := TSavPhysicalString.Create(P.Strings[0], P.Fretboard, CRate,
      PhysicalGridPoints(pqtDraft, False), 42);
    try
      AExciter.Trigger(saPickDown, 0.77, 0.74, 0.18, P.Strings[0].TensionN, AKey);
      SetLength(TraceSamples, 1920);
      for I := 0 to 959 do
      begin
        S.ClearForces;
        if AExciter.Active then AExciter.Step(S);
        S.Step(0, 0, U, V);
        TraceSamples[I * 2] := U;
        TraceSamples[I * 2 + 1] := V;
      end;
      Result := HashFloatSamples(TraceSamples);
    finally
      S.Free;
    end;
  end;

  function Render(const AKeyed: Boolean; const AOrigin: Int64): String;
  var
    R: TPhysicalRoleRenderResult;
  begin
    L[2].PickClock.ByFrame := AKeyed;
    L[2].PickClock.Origin := AOrigin;
    RenderPhysicalRoleStem(L[2], CRate, 7200, pqtDraft,
      DefaultAcousticProfile, 0, 2026, R);
    Check(R.Active and (R.PeakLevel > 0), 'Test lead is silent');
    Result := HashFloatSamples(R.Samples);
  end;

begin
  Key := PhysicalPickSeed(42, 48000, 60, 2, saPickDown);
  Check((Key = 2122934348) and
    (PhysicalPickSeed(42, COrigin + 48000, 60, 2, saPickDown) = 3336915003),
    'Lead stroke clock changed or lost the upper frame bits');
  Check((Key <> PhysicalPickSeed(42, 48000, 60, 2, saPickUp)) and
    (Key <> PhysicalPickSeed(42, 48000, 60, 3, saPickDown)) and
    (Key <> PhysicalPickSeed(42, 48000, 61, 2, saPickDown)) and
    (Key <> PhysicalPickSeed(43, 48000, 60, 2, saPickDown)),
    'Distinct strokes lost their identity');
  P := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft);
  A := TPluckExciter.Create(CRate, 100);
  B := TPluckExciter.Create(CRate, 100);
  try
    First := Trace(A, 0);
    Second := Trace(A, 0);
    Check(First <> Second, 'Sequential contact history disappeared');
    Replayed := Trace(A, Key);
    Check(Replayed = Trace(B, Key), 'An earlier pick moved a later keyed attack');
    Check(Replayed <> Trace(B, Key + 1), 'Distinct pick noise is missing');
    Check(First = Trace(B, 0), 'A keyed attack advanced the sequential generator');
  finally
    B.Free;
    A.Free;
  end;

  InitPhysicalRoleLedgers(L);
  N := Default(TMusicalNoteRequest);
  N.MidiNote := 55;
  N.Velocity01 := 0.74;
  N.EndFrame := 4800;
  N.ChordGroupId := -1;
  AppendPhysicalLedgerNote(L[2], N, 'crunch-guitar');
  First := Render(False, 0);
  Second := Render(True, 0);
  Replayed := Render(True, 0);
  NextStroke := Render(True, COrigin);
  Check((First = Render(False, COrigin)) and (First <> Second) and
    (Second = Replayed) and (NextStroke <> Replayed),
    'The physical lead ignored or misapplied the saved pick clock');
  WriteLn('Physical lead pick clock, legacy stream and cropped origin passed.');
end;

procedure TestRepeatedPickPreparation;
const
  CRate = 48000;
  CBoundary = 20177;
  CEndFrame = 30265;
  CPrepare = 2160; { full 45 ms contact, below the quarter-note cap }
var
  LProfile: TPhysicalRigProfile;
  LPlanner: TFrettedPerformerPlanner;
  LNotes: TMusicalNoteRequests;
  LEvents: TStringGestureEvents;
  LLedgers: TPhysicalRoleLedgers;
  LNote: TMusicalNoteRequest;
  LToneRig: TRoleToneRig;
  LDefault, LExplicitZero, LPrepared: TPhysicalRoleRenderResult;

  function WindowRms(const ASamples: TPhysFloatSamples;
    const AFirst, ACount: Integer): Double;
  var
    I: Integer;
    LMono, LSum: Double;
  begin
    LSum := 0;
    for I := AFirst to AFirst + ACount - 1 do
    begin
      LMono := 0.5 * (ASamples[I * 2] + ASamples[I * 2 + 1]);
      LSum := LSum + LMono * LMono;
    end;
    Result := Sqrt(LSum / ACount);
  end;

  procedure MakeNotes(const AMidi: Integer);
  begin
    SetLength(LNotes, 2);
    LNotes[0] := Default(TMusicalNoteRequest);
    LNotes[0].StartFrame := 0;
    LNotes[0].EndFrame := CBoundary;
    LNotes[0].MidiNote := AMidi;
    LNotes[0].Velocity01 := 96 / 127;
    LNotes[0].ChordGroupId := -1;
    LNotes[1] := LNotes[0];
    LNotes[1].StartFrame := CBoundary;
    LNotes[1].EndFrame := CEndFrame;
  end;

  function Plan(const AProfile: TPhysicalRigProfile): TStringGestureEvents;
  begin
    LPlanner := TFrettedPerformerPlanner.Create(AProfile, CRate, 1213);
    try
      Result := LPlanner.PlanGestures(LNotes);
    finally
      LPlanner.Free;
    end;
  end;

  procedure CheckKind(const AKind: TPhysicalInstrumentKind;
    const AMidi: Integer; const ASupported: Boolean);
  var
    P: TPhysicalRigProfile;
    E: TStringGestureEvents;
  begin
    MakeNotes(AMidi);
    P := DefaultPhysicalRigProfile(AKind, pqtDraft);
    LToneRig := Default(TRoleToneRig);
    LToneRig.Enabled := True;
    LToneRig.PickSeparation := 1;
    ApplyToneRigToPhysicalProfile(P, LToneRig);
    Check((P.PickSeparation > 0) = ASupported,
      'Tone rig pick separation support changed for kind ' + IntToStr(Ord(AKind)));
    E := Plan(P);
    Check((E[0].PreparePickFrames > 0) = ASupported,
      'Tone-applied pick contact support changed for kind ' + IntToStr(Ord(AKind)));
    if not ASupported then
    begin
      P.PickSeparation := 1;
      E := Plan(P);
      Check(E[0].PreparePickFrames = 0,
        'Forced unsupported profile planned pick contact for kind ' + IntToStr(Ord(AKind)));
    end;
  end;

  procedure CheckRuntime(const AInstrument: String; const AMidi: Integer);
  var
    LStable, LDip, LRecovery: Double;
  begin
    InitPhysicalRoleLedgers(LLedgers);
    LLedgers[2].DefaultInstrumentId := AInstrument;
    LNote := Default(TMusicalNoteRequest);
    LNote.StartFrame := 0;
    LNote.EndFrame := CBoundary;
    LNote.MidiNote := AMidi;
    LNote.Velocity01 := 96 / 127;
    LNote.ChordGroupId := -1;
    AppendPhysicalLedgerNote(LLedgers[2], LNote, AInstrument);
    LNote.StartFrame := CBoundary;
    LNote.EndFrame := CEndFrame;
    AppendPhysicalLedgerNote(LLedgers[2], LNote, AInstrument);
    RenderPhysicalRoleStem(LLedgers[2], CRate, CEndFrame + 4800, pqtDraft,
      DefaultAcousticProfile, 0, 1213, LDefault);
    LLedgers[2].ToneRig.Enabled := True;
    LLedgers[2].ToneRig.PickSeparation := 0;
    RenderPhysicalRoleStem(LLedgers[2], CRate, CEndFrame + 4800, pqtDraft,
      DefaultAcousticProfile, 0, 1213, LExplicitZero);
    Check(HashFloatSamples(LDefault.Samples) = HashFloatSamples(LExplicitZero.Samples),
      AInstrument + ' default pick separation changed an archived render');
    LLedgers[2].ToneRig.PickSeparation := 1;
    RenderPhysicalRoleStem(LLedgers[2], CRate, CEndFrame + 4800, pqtDraft,
      DefaultAcousticProfile, 0, 1213, LPrepared);
    LStable := WindowRms(LPrepared.Samples, CBoundary - 3360, 480);
    LDip := WindowRms(LPrepared.Samples, CBoundary - 480, 480);
    LRecovery := WindowRms(LPrepared.Samples, CBoundary, 480);
    Check((LStable > 0.001) and (LDip < LStable * 0.35),
      Format('%s pick contact did not damp naturally: %.6f -> %.6f',
        [AInstrument, LStable, LDip]));
    Check((LRecovery > LDip * 4) and (LRecovery > LStable * 0.70),
      Format('%s second pick did not recover from contact: %.6f -> %.6f',
        [AInstrument, LDip, LRecovery]));
  end;

begin
  MakeNotes(64);
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft);
  LEvents := Plan(LProfile);
  Check((Length(LEvents) = 2) and (LEvents[0].PreparePickFrames = 0),
    'Default profile prepared a repeated pick');
  LProfile.PickSeparation := 1;
  LEvents := Plan(LProfile);
  Check((Length(LEvents) = 2) and
    (LEvents[0].StringIndex = LEvents[1].StringIndex) and
    (LEvents[0].PreparePickFrames = CPrepare) and
    (LEvents[1].PreparePickFrames = 0) and
    (LEvents[1].Articulation in [saPickDown, saPickUp, saPalmMute]),
    'Contiguous same-note picks lost their physical contact');

  LNotes[0].EndFrame := CBoundary + 1;
  Check(Plan(LProfile)[0].PreparePickFrames = 0,
    'Overlapping picks acquired a contact');
  LNotes[0].EndFrame := CBoundary - 1;
  Check(Plan(LProfile)[0].PreparePickFrames = 0,
    'Separated picks acquired a contact');
  LNotes[0].EndFrame := CBoundary;
  Inc(LNotes[1].MidiNote, 2);
  LNotes[1].JoinPrevious := True;
  LEvents := Plan(LProfile);
  Check((LEvents[0].PreparePickFrames = 0) and
    (LEvents[1].Articulation in [saHammerOn, saPullOff, saSlideLegato]),
    'Genuine legato was prepared as another pick');
  SetLength(LNotes, 1);
  Check(Plan(LProfile)[0].PreparePickFrames = 0,
    'A held note prepared a nonexistent pick');

  CheckKind(pikElectricGuitarClean, 64, True);
  CheckKind(pikElectricGuitarCrunch, 64, True);
  CheckKind(pikElectricGuitarFuzz, 64, True);
  CheckKind(pikElectricBassPicked, 40, True);
  CheckKind(pikAcousticSteelGuitar, 64, False);
  CheckKind(pikHollowbodyJazzGuitar, 64, False);
  CheckKind(pikElectricBassFingered, 40, False);

  CheckRuntime('crunch-guitar', 64);
  CheckRuntime('picked-rock-bass', 40);
  WriteLn('PASS repeated physical pick contact, recovery, controls and default parity');
end;

procedure TestPianoBassRelease;
const
  CRate = 48000;
var
  LLedgers: TPhysicalRoleLedgers;
  LNote: TMusicalNoteRequest;
  LResult: TPhysicalRoleRenderResult;
  I, J: Integer;
  LEnergy, LFirst, LTail: Double;
begin
  InitPhysicalRoleLedgers(LLedgers);
  LLedgers[0].DefaultInstrumentId := 'grand-piano';
  for I := 0 to 7 do
  begin
    LNote := Default(TMusicalNoteRequest);
    LNote.StartFrame := I * 9000;
    LNote.EndFrame := LNote.StartFrame + 7500;
    LNote.MidiNote := 41 + (I mod 3) * 2;
    LNote.Velocity01 := 0.85;
    LNote.ChordGroupId := -1;
    AppendPhysicalLedgerNote(LLedgers[0], LNote, 'grand-piano');
  end;
  RenderPhysicalRoleStem(LLedgers[0], CRate, 3 * CRate, pqtDraft,
    DefaultAcousticProfile, 0, 2026, LResult);
  Check(LResult.Active and (LResult.NoteCount = 8), 'Fast piano bass lost a strike');
  LFirst := 0;
  LTail := 0;
  for I := 0 to 5 do
  begin
    LEnergy := 0;
    for J := I * CRate to (I + 1) * CRate - 1 do
      LEnergy := LEnergy + Sqr(ToFloat64(LResult.Samples[J]));
    if I = 0 then LFirst := Sqrt(LEnergy / CRate);
    if I = 5 then LTail := Sqrt(LEnergy / CRate);
  end;
  Check((LFirst > 0.01) and (LFirst < 0.35), 'Fast bass strikes saturated or silent');
  Check(LTail < LFirst * 0.02, 'Damper did not release after the last bass note');
  WriteLn(Format('Piano bass first and last half-second RMS %.5f and %.5f', [LFirst, LTail]));
end;

begin
  TestAllCatalogMappings;
  TestFrettedChordReleases;
  TestDrivenLeadVoices;
  TestCommonLeadNotes;
  TestStrokeClock;
  TestRepeatedPickPreparation;
  TestPianoBassRelease;
  TestParallelVsSequentialDeterminismAndDynamicSwitch;
  WriteLn('ALL PHYSICAL RENDER INTEGRATION CHECKS PASSED.');
end.
