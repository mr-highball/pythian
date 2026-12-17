(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.phys.portable;

{$mode delphi}
{$H+}

{ Verifies 100% pure-Pascal pas2js / Node.js portability of all 5 Physical
  Modeling Synthesis phases (SAV stiff string, frets, pickups, WDF tube amp,
  nonlinear speaker, orthotropic modal body + Helmholtz, thermal bow,
  Hunt-Crossley felt hammer, 3D mesh modal extraction, and role renderer). }

uses
  SysUtils, Math,
  pythian.audio,
  pythian.chord,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.linalg,
  pythian.phys.strings.sav,
  pythian.phys.exciter.pluck,
  pythian.phys.exciter.bow,
  pythian.phys.exciter.hammer,
  pythian.phys.body.modal,
  pythian.phys.body.mesh,
  pythian.phys.obstacles.world,
  pythian.phys.pickup,
  pythian.phys.amp.wdf,
  pythian.phys.speaker,
  pythian.phys.performer.fretted,
  pythian.phys.performer.bowed,
  pythian.phys.telemetry,
  pythian.phys.rig,
  pythian.phys.section,
  pythian.phys.render,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.tone.rig;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

procedure CheckPairedSolves;
const
  Sizes: array[0..10] of Integer = (1, 2, 3, 16, 40, 44, 64, 72, 96, 108, 160);
var
  Solver: TBanded5Solver;
  Sub2, Sub1, Diag, Sup1, Sup2, U, V, RefU, RefV, GotU, GotV: TPhysDoubleArray;
  RefA, RefB, GotA, GotB: TPhysDoubleArray;
  I, J, N: Integer;
begin
  for J := Low(Sizes) to High(Sizes) do
  begin
    N := Sizes[J];
    Solver.Init(N);
    SetLength(Sub2, N); SetLength(Sub1, N); SetLength(Diag, N);
    SetLength(Sup1, N); SetLength(Sup2, N);
    SetLength(U, N); SetLength(V, N);
    SetLength(RefU, N); SetLength(RefV, N);
    SetLength(GotU, N); SetLength(GotV, N);
    SetLength(RefA, N); SetLength(RefB, N);
    SetLength(GotA, N); SetLength(GotB, N);
    for I := 0 to N - 1 do
    begin
      Sub2[I] := 0.17;
      Sub1[I] := -0.83;
      Diag[I] := 3 + I * 0.003;
      Sup1[I] := -0.72;
      Sup2[I] := 0.13;
      U[I] := Sin(0.34 * I) - 0.27;
      V[I] := Cos(0.53 * I) + 0.49;
    end;
    Solver.Factorize(Sub2, Sub1, Diag, Sup1, Sup2);
    Solver.Solve(U, RefU);
    Solver.Solve(V, RefV);
    Solver.SolvePair(U, V, GotU, GotV);
    for I := 0 to N - 1 do
      Check((GotU[I] = RefU[I]) and (GotV[I] = RefV[I]), 'Paired string solve differs from independent solves');
    Solver.SolvePair(V, U, GotU, GotV);
    for I := 0 to N - 1 do
      Check((GotU[I] = RefV[I]) and (GotV[I] = RefU[I]), 'Paired solve retained a previous result');
    Solver.Solve(Sub2, RefA);
    Solver.Solve(Diag, RefB);
    Solver.SolveFour(U, V, Sub2, Diag, GotU, GotV, GotA, GotB);
    for I := 0 to N - 1 do
      Check((GotU[I] = RefU[I]) and (GotV[I] = RefV[I]) and
        (GotA[I] = RefA[I]) and (GotB[I] = RefB[I]), 'Four-column solve differs from independent solves');
  end;
  WriteLn('PASS paired string solves at ', Length(Sizes), ' grid sizes');
end;

procedure RunPortableRigCheck(const AInstId: String; const AMidi: Integer;
  const AFrames: Integer);
var
  LLedgers: TPhysicalRoleLedgers;
  LRes: TPhysicalRoleRenderResults;
  LNote: TMusicalNoteRequest;
  LAc: TAcousticProfile;
begin
  InitPhysicalRoleLedgers(LLedgers);
  LLedgers[2].DefaultInstrumentId := AInstId;
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 0;
  LNote.EndFrame := AFrames - 4000;
  LNote.MidiNote := AMidi;
  LNote.Velocity01 := 0.85;
  LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, AInstId);

  LAc := DefaultAcousticProfile;
  RenderPhysicalRoleStemsParallel(LLedgers, 24000, AFrames, pqtDraft, LAc, 0, 777, LRes);
  Check(LRes[2].Active, AInstId + ' active');
  Check((LRes[2].RmsLevel > 0.005) and (not IsNan(LRes[2].RmsLevel)),
    AInstId + ' finite audible RMS');
  WriteLn('PASS portable ', AInstId, ' RMS=', FloatToStr(Round(LRes[2].RmsLevel * 10000) / 10000));
end;

procedure RunPhysicalGateCheck;
var
  LLedgers: TPhysicalRoleLedgers;
  LAttack: TPhysicalAttackState;
  LPart: TChordVoice;
  LExpr: TMusicalExpression;
  LGate: TMusicAttackGate;
  I: Integer;
  LRejected: Boolean;

  procedure Play(const AAction: TChordAction; const ATime: Int64;
    const ARouted: Boolean; const AInstrument: String = 'fuzz-guitar');
  begin
    LPart.Action := AAction;
    if AAction = caAttack then
    begin
      LGate.Timing.DelayFrames := 17;
      LGate.Timing.StrumStepFrames := -50;
    end;
    Check(CapturePhysicalRoleCell(LLedgers[2], LAttack, LPart, AInstrument,
      ATime, 2000, LExpr, LGate) = ARouted, 'Physical role ownership');
    LGate := Default(TMusicAttackGate);
    LExpr := DefaultMusicalExpression;
  end;

begin
  InitPhysicalRoleLedgers(LLedgers);
  LAttack := Default(TPhysicalAttackState);
  SetLength(LPart.Tones, 2);
  for I := 0 to 1 do
  begin
    LPart.Tones[I].Pitch := 52 + 7 * I;
    LPart.Tones[I].Velocity := 80;
  end;
  LExpr := DefaultMusicalExpression;
  LExpr.VelocityPercent := 75;
  LExpr.GatePercent := 75;
  LGate := MakeMusicAttackGate(4000, 75);
  Play(caAttack, 0, True);
  Play(caHold, 2000, True);
  for I := 0 to 1 do
    with LLedgers[2].Notes[I].Request do
    begin
      Check((StartFrame = 17) and (EndFrame = 3000), 'Hold changed the known 75% release');
      Check((StrumStepFrames = -50) and (ChordGroupId = 1), 'Lost physical strum group');
      Check(Abs(Velocity01 - 60.0 / 127.0) < 1e-6, 'Physical attack lost expression');
    end;
  LExpr.GatePercent := 75;
  LGate := MakeMusicAttackGate(2000, 75, mgOneShot);
  Play(caAttack, 4000, True);
  Play(caHold, 6000, True);
  Check(LLedgers[2].Notes[2].Request.EndFrame = 5500, 'One-shot grew into its hold');
  Play(caAttack, 8000, True);
  Play(caHold, 10000, True);
  Play(caHold, 12000, True);
  Check((LLedgers[2].Count = 6) and (LLedgers[2].Notes[5].Request.EndFrame = 14000),
    'Open physical chord should grow through both holds');
  Play(caAttack, 14000, False, 'saw');
  Play(caHold, 16000, False, 'saw');
  Check(LLedgers[2].Notes[4].Request.EndFrame = 14000, 'Synth extended a physical note');
  LExpr.GatePercent := 75;
  LRejected := False;
  try
    Play(caAttack, 18000, True);
  except
    on E: EAudio do LRejected := True;
  end;
  Check(LRejected and (LLedgers[2].Count = 6), 'Shortened an unknown span');
end;

procedure RunDrivenGuitarCheck;
const
  CRate = 24000;
var
  LLedgers: TPhysicalRoleLedgers;
  LNote: TMusicalNoteRequest;
  LResult: TPhysicalRoleRenderResult;
  LQuiet, LRest, LAccent, LTail: Double;

  function Rms(const AStartMs, AEndMs: Integer): Double;
  var
    I, LFirst, LAfter: Integer;
    LSum: Double;
  begin
    LFirst := AStartMs * (CRate div 1000) * 2;
    LAfter := AEndMs * (CRate div 1000) * 2;
    LSum := 0.0;
    for I := LFirst to LAfter - 1 do
      LSum := LSum + Sqr(ToFloat64(LResult.Samples[I]));
    Result := Sqrt(LSum / (LAfter - LFirst));
  end;

begin
  { Identical pitch and duration, with a 350 ms rest between picks. }
  InitPhysicalRoleLedgers(LLedgers);
  LNote := Default(TMusicalNoteRequest);
  LNote.MidiNote := 53;
  LNote.ChordGroupId := -1;
  LNote.Velocity01 := 0.36;
  LNote.EndFrame := CRate div 4;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  LNote.StartFrame := (CRate * 6) div 10;
  LNote.EndFrame := LNote.StartFrame + CRate div 4;
  LNote.Velocity01 := 0.72;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  RenderPhysicalRoleStem(LLedgers[2], CRate, (CRate * 12) div 10,
    pqtDraft, DefaultAcousticProfile, 0, 2026, LResult);
  LQuiet := Rms(60, 220);
  LRest := Rms(430, 550);
  LAccent := Rms(660, 820);
  LTail := Rms(1030, 1150);
  Check((LQuiet > 0.005) and (LAccent > 1.4 * LQuiet),
    'High-gain amp lost the contrast between soft and accented picks');
  Check(LRest < 0.25 * LQuiet, 'Mid-phrase rest filled by the fretted string');
  Check(LTail > 0.25 * LAccent, 'Final note lost its natural ring-out');
  WriteLn('PASS driven guitar RMS ', LQuiet:0:5, ' rest ', LRest:0:5,
    ' accent ', LAccent:0:5, ' tail ', LTail:0:5);
end;

procedure CheckFrettedMode(const AFret, APartial, AGrid: Integer;
  const AFromHarmonic: Boolean = False);
const
  CRate = 48000;
  CWindow = CRate div 20;
var
  LProfile: TPhysicalRigProfile;
  LString: TSavPhysicalString;
  LSpec: TStringSpec;
  LMode: array of Double;
  LSpan, LX, LForce, LFu, LFv, LValue, LPrev, LEarly, LLate: Double;
  LFirst, LLast, LHz, LExpected: Double;
  I, J, LCount: Integer;
  LCase: String;
begin
  { At frets 12 and 19, the unused span can resonate at the played
    frequency. Excite just the speaking span, then measure the same
    spatial mode. The amp and pickup cannot mask a loss at the stop. }
  LCase := Format('Fret %d, partial %d, grid %d. ', [AFret, APartial, AGrid]);
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
  LSpec := LProfile.Strings[5];
  LString := TSavPhysicalString.Create(LSpec, LProfile.Fretboard, CRate, AGrid);
  try
    if AFromHarmonic then
    begin
      { Press the same fret after touching the node. Reusing the
        harmonic's cached position would shift the pitch. }
      LString.SetLeftHandState(AFret, 0, 0, 1, 0, 0);
      LString.Step(0, 0, LFu, LFv);
    end;
    LString.SetLeftHandState(AFret, 1, 0, 0, 0, 0);
    LSpan := Power(2.0, -AFret / 12.0);
    SetLength(LMode, AGrid);
    LForce := 0.015 * LSpec.LinearMassKgPerM * LSpec.LengthM * CRate / (AGrid + 1);
    for I := 0 to AGrid - 1 do
    begin
      LX := (I + 1) / (AGrid + 1);
      if LX <= 1.0 - LSpan then Continue;
      LMode[I] := Sin(Pi * APartial * (1.0 - LX) / LSpan);
      LString.AddForceAtRatio(LX, LForce * LMode[I], 0);
    end;
    LValue := 0;
    LEarly := 0;
    LLate := 0;
    LCount := 0;
    LFirst := 0;
    LLast := 0;
    for J := 0 to 4 * CWindow - 1 do
    begin
      LString.Step(0, 0, LFu, LFv);
      LPrev := LValue;
      LValue := 0;
      for I := 0 to AGrid - 1 do
        LValue := LValue + LMode[I] * LString.GetDispU(I);
      if J < CWindow then LEarly := LEarly + Sqr(LValue);
      if J >= 3 * CWindow then LLate := LLate + Sqr(LValue);
      if (J > CRate div 100) and (LPrev <= 0) and (LValue > 0) then
      begin
        LLast := J - 1 - LPrev / (LValue - LPrev);
        if LCount = 0 then LFirst := LLast;
        Inc(LCount);
      end;
    end;
    Check((LLate > 0.5 * LEarly) and (LLate < LEarly),
      LCase + 'A stopped string must ring and decay on the speaking side');
    if APartial = 1 then
    begin
      Check((LCount > 1) and (LLast > LFirst), LCase + 'Missing fretted cycles');
      LHz := (LCount - 1) * CRate / (LLast - LFirst);
      LExpected := MidiNoteToHz(LSpec.OpenMidiNote + AFret);
      Check(Abs(1200.0 * Log2(LHz / LExpected)) < 4.0,
        LCase + 'Fretted fundamental outside four cents');
    end;
  finally
    LString.Free;
  end;
end;

procedure CheckFuzzInput;
const
  Rate = 24000;
  Frames = Rate div 3;
var
  P: TPhysicalRigProfile;
  Strokes: TStringGestureEvents;
  Dry, Loaded, Mic, Reference: TAudioSamples;
  Low, HighPartial: Double;
  I: Integer;

  procedure Play(out ACoil, AAudio: TAudioSamples);
  var
    Rig: TPhysicalStringRig;
    F: Integer;
    L, R: Double;
  begin
    Rig := TPhysicalStringRig.Create(P, Rate, 42);
    try
      Rig.ScheduleGestures(Strokes);
      SetLength(ACoil, Frames);
      SetLength(AAudio, Frames);
      for F := 0 to Frames - 1 do
      begin
        Rig.ReadFrame(L, R);
        ACoil[F] := Rig.Pickup.LastVoltage;
        AAudio[F] := 0.5 * (L + R);
      end;
    finally
      Rig.Free;
    end;
  end;

  function Partial(const ASignal: TAudioSamples; const AStartMs, AHz: Integer): Double;
  const
    Window = Rate div 12;
  var
    K: Integer;
    X, Angle, Re, Im: Double;
  begin
    Re := 0;
    Im := 0;
    for K := 0 to Window - 1 do
    begin
      X := ASignal[AStartMs * (Rate div 1000) + K] * (1 - Cos(2 * Pi * K / Window));
      Angle := 2 * Pi * K * AHz / Rate;
      Re := Re + X * Cos(Angle);
      Im := Im + X * Sin(Angle);
    end;
    Result := 2 * Sqrt(Sqr(Re) + Sqr(Im)) / Window;
  end;

begin
  P := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
  { Remove speaker feedback so both pickups see the same moving strings.
    Bend A4 up a semitone while the open E4 starts to ring. }
  P.Speaker.AcousticFeedbackGain := 0;
  Check(PhysicalPedalLoadOhm(P.Amp) > P.Amp.FuzzInputOhm, 'Partial fuzz needs a lighter input load');
  SetLength(Strokes, 2);
  with Strokes[0] do
  begin
    Articulation := saPickDown;
    MidiNote := 69;
    StringIndex := 4;
    FretIndex := 10;
    ExcitePosRatio := 0.214;
    Velocity01 := 0.63;
    PickAngleRad := 0.31;
    EndFrame := Frames;
    TargetBendSemitones := 1;
    BendStartFrac := 0.35;
    BendPeakFrac := 0.58;
  end;
  with Strokes[1] do
  begin
    StartFrame := Frames div 2;
    EndFrame := Frames;
    StringIndex := 5;
    MidiNote := 64;
    Articulation := saPickUp;
    Velocity01 := 0.50;
    PickAngleRad := 0.37;
    ExcitePosRatio := 0.19;
  end;
  Play(Loaded, Mic);
  P.Amp.FuzzInputOhm := 0;
  Play(Dry, Reference);
  Check((Partial(Dry, 16, 440) > 0.01) and (Partial(Dry, 16, 2200) > 0.001),
    'Missing partials in the buffered pickup reference');
  Low := Partial(Loaded, 16, 440) / Partial(Dry, 16, 440);
  HighPartial := Partial(Loaded, 16, 2200) / Partial(Dry, 16, 2200);
  Check((Low > 0.80) and (Low < 1.0) and (HighPartial < Low * 0.7) and (HighPartial > 0.1),
    'Fuzz input should damp the pickup resonance selectively');
  Check((Partial(Mic, 16, 440) > 2 * Partial(Mic, 16, 466)) and
    (Partial(Mic, 220, 466) > 2 * Partial(Mic, 220, 440)) and (Partial(Mic, 220, 330) > 0.01),
    'Lost the bend or the second string at the cabinet');
  P.Amp.FuzzPedalAmount := 0;
  Play(Dry, Reference);
  P.Amp.FuzzInputOhm := 56000;
  Play(Loaded, Mic);
  for I := 0 to High(Dry) do
    Check((Loaded[I] = Dry[I]) and (Mic[I] = Reference[I]), 'Bypassed fuzz still loads the coil');
  P.Amp.FuzzPedalAmount := 1.0;
  Check(PhysicalPedalLoadOhm(P.Amp) = P.Amp.FuzzInputOhm, 'Full fuzz input load');
  P.Amp.Enabled := False;
  Check(PhysicalPedalLoadOhm(P.Amp) = 0, 'Disconnected pedal still loads the pickup');
  WriteLn('PASS fuzz input amplitude ratios ', Low:0:3, ' fundamental, ', HighPartial:0:3, ' fifth partial');
end;

procedure RunFuzzAttackCheck;
const
  Rate = 24000;
  Frames = Rate div 5;
  SamplesPerMs = Rate * 2 div 1000;  { Interleaved stereo }
var
  Profile: TPhysicalRigProfile;
  Stroke: TStringGestureEvents;
  Plain, Lead: TAudioSamples;
  I: Integer;
  A, B, E1, E2: Double;

  function Render(const ADepth: Double; out AWave: TAudioSamples): Double;
  var
    Rig: TPhysicalStringRig;
    Settings: TRoleToneRig;
    P: TPhysicalRigProfile;
  begin
    P := Profile;
    Settings := DefaultRoleToneRig;
    Settings.Enabled := True;
    Settings.PickDynamics := ADepth;
    ApplyToneRigToPhysicalProfile(P, Settings);
    Check((P.Amp.PickDynamics = ADepth) and (P.Amp.FuzzPedalAmount = Profile.Amp.FuzzPedalAmount) and
      (P.Amp.InputGainDb = Profile.Amp.InputGainDb), 'Pick control changed the amplifier');
    Rig := TPhysicalStringRig.Create(P, Rate, 53);
    try
      Rig.ScheduleGestures(Stroke);
      Rig.RenderFrames(Frames, AWave);
      Result := Rig.TotalEnergyJ;
    finally
      Rig.Free;
    end;
  end;

  function PowerAt(const AWave: TAudioSamples; const AStartMs: Integer): Double;
  var
    K: Integer;
  begin
    Result := 0;
    for K := AStartMs * SamplesPerMs to (AStartMs + 32) * SamplesPerMs - 1 do
      Result := Result + Sqr(ToFloat64(AWave[K]));
  end;

begin
  Profile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
  SetLength(Stroke, 1);
  with Stroke[0] do
  begin
    EndFrame := Frames;
    StringIndex := 5;
    FretIndex := 12;
    MidiNote := 76;
    Velocity01 := 0.57;
    Articulation := saPickDown;
    PickAngleRad := 0.34;
    ExcitePosRatio := 0.22;
  end;
  E1 := Render(0, Plain);
  E2 := Render(1, Lead);
  Check((E1 > 0) and (E1 = E2), 'Mic gain altered the vibrating string or feedback');
  A := PowerAt(Plain, 0) / PowerAt(Plain, 128);
  B := PowerAt(Lead, 0) / PowerAt(Lead, 128);
  WriteLn('Fuzz attack and sustain power ratios ', A:0:3, ' and ', B:0:3);
  Check((B > A * 1.5) and (PowerAt(Lead, 128) > 0.15 * PowerAt(Plain, 128)),
    'High pick lost its attack or cut the held note');
  Render(0.5, Lead);
  E1 := PowerAt(Lead, 0) / PowerAt(Lead, 128);
  Check((E1 > A) and (E1 < B), 'Half depth lost the intermediate attack');
  Profile.Amp.FuzzPedalAmount := 0;
  Render(0, Plain);
  Render(1, Lead);
  for I := 0 to High(Lead) do
    Check(Lead[I] = Plain[I], 'Zero fuzz left pick dynamics active');
end;

procedure RunSecondGuitarCheck;
const
  CRate = 24000;
  CFrames = 8400;
var
  LLedgers: TPhysicalRoleLedgers;
  LNote: TMusicalNoteRequest;
  LSolo, LTwo, LAgain, LFull: TPhysicalRoleRenderResult;
  LAcoustic: TAcousticProfile;
  LProfile: TPhysicalRigProfile;
  I: Integer;
  LSum, LDiff, LDry, LChanged: Double;

  procedure Render(const ALevel: Double; out AResult: TPhysicalRoleRenderResult);
  begin
    LLedgers[2].ToneRig.Enabled := True;
    LLedgers[2].ToneRig.DoubleTrack := ALevel;
    RenderPhysicalRoleStem(LLedgers[2], CRate, CFrames, pqtDraft, LAcoustic, 0, 2026, AResult);
    Check(AResult.NoteCount = 2, 'Doubled guitar changed score count');
    Check((AResult.PeakLevel < 1.0) and (AResult.RmsLevel > 0.001), 'Second guitar level');
  end;

begin
  Check(CanDoubleTrackGuitar('crunch-guitar') and CanDoubleTrackGuitar('jazz-guitar') and
    not CanDoubleTrackGuitar('picked-rock-bass') and not CanDoubleTrackGuitar('unknown'),
    'Physical double track instrument mapping');
  InitPhysicalRoleLedgers(LLedgers);
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 400;
  LNote.EndFrame := 4000;
  LNote.ChordGroupId := -1;
  LNote.MidiNote := 74;
  LNote.Velocity01 := 0.65;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  LNote.JoinPrevious := True;
  LNote.StartFrame := LNote.EndFrame;
  LNote.EndFrame := 8000;
  LNote.MidiNote := 76;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  LAcoustic := DefaultAcousticProfile;
  LAcoustic.Valid := True;
  LAcoustic.MidStereoWidth01 := 0.62;
  Render(0.0, LSolo);
  Render(0.65, LTwo);
  Render(0.65, LAgain);
  Render(1.0, LFull);
  Check((LSolo.RigCount = 1) and (LTwo.RigCount = 2) and (LFull.RigCount = 2),
    'Second guitar used the wrong number of physical rigs');
  Check((Pos('double 65% spread 62%', LTwo.Summary) > 0) and (Pos('double', LSolo.Summary) = 0),
    'Missing physical section settings');
  LSum := 0;
  LDiff := 0;
  LDry := 0;
  LChanged := 0;
  for I := 0 to CFrames - 1 do
  begin
    Check((LTwo.Samples[I*2] = LAgain.Samples[I*2]) and
      (LTwo.Samples[I*2+1] = LAgain.Samples[I*2+1]), 'Second guitar drifted on replay');
    { Include the idle tube circuit, which settles below half a PCM16 step. }
    if I < 400 then
      Check((Abs(LTwo.Samples[I*2]) < 1 / 65536) and (Abs(LTwo.Samples[I*2+1]) < 1 / 65536),
        'Guitar sounded before the score entrance');
    LSum := LSum + Sqr(ToFloat64(LTwo.Samples[I*2]) + LTwo.Samples[I*2+1]);
    LDiff := LDiff + Sqr(ToFloat64(LTwo.Samples[I*2]) - LTwo.Samples[I*2+1]);
    LDry := LDry + Sqr(ToFloat64(LSolo.Samples[I*2]) + LSolo.Samples[I*2+1]);
    LChanged := LChanged + Sqr(ToFloat64(LTwo.Samples[I*2]) - LFull.Samples[I*2]);
  end;
  Check((LSum > 0.25 * LDry) and (LDiff > 0.01 * LSum) and (LChanged > 0.001 * LSum),
    'Second guitar lost the mono riff, stereo spread or level control');
  Check((LLedgers[2].Notes[1].Request.StartFrame = 4000) and LLedgers[2].Notes[1].Request.JoinPrevious,
    'Second pass edited the fretting request');
  LProfile := DefaultPhysicalRigProfile(pikElectricBassPicked, pqtDraft);
  ApplyToneRigToPhysicalProfile(LProfile, LLedgers[2].ToneRig);
  Check(LProfile.SectionPlayerCount = 1, 'Guitar control doubled the bass');
  WriteLn('PASS second guitar, relative mono power ', LSum / LDry:0:3);
end;

procedure RunChordDecayCheck;
const
  CRate = 24000;
  CPitches: array[0..2] of Integer = (44, 51, 56);
var
  LProfile: TPhysicalRigProfile;
  LNotes: TMusicalNoteRequests;
  LRig: TPhysicalStringRig;
  I: Integer;
  LEarly, LLate, LPrevious: Double;

  function ReadSlope(const AMS: Integer): Double;
  var
    J: Integer;
    LLeft, LRight, LMono, LPower, LDifference: Double;
  begin
    { The first difference emphasizes the upper partials. Normalize
      by signal power so extra cabinet gain cannot pass the check. }
    LPower := 0;
    LDifference := 0;
    for J := 1 to AMS * (CRate div 1000) do
    begin
      LRig.ReadFrame(LLeft, LRight);
      LMono := 0.5 * (LLeft + LRight);
      LPower := LPower + Sqr(LMono);
      LDifference := LDifference + Sqr(LMono - LPrevious);
      LPrevious := LMono;
    end;
    Check(LPower > 1e-5, 'Silent held chord');
    Result := Sqrt(LDifference / LPower);
  end;

begin
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft);
  SetLength(LNotes, Length(CPitches));
  for I := 0 to High(LNotes) do
  begin
    LNotes[I] := Default(TMusicalNoteRequest);
    LNotes[I].MidiNote := CPitches[I];
    LNotes[I].EndFrame := CRate;
    LNotes[I].ChordGroupId := 1;
    LNotes[I].StrumStepFrames := CRate div 50;
    LNotes[I].Velocity01 := 0.58 - I * 0.03;
  end;
  LRig := TPhysicalStringRig.Create(LProfile, CRate, 2026);
  try
    LRig.PlanAndScheduleNotes(LNotes);
    LPrevious := 0;
    ReadSlope(50);
    LEarly := ReadSlope(150);
    ReadSlope(550);
    LLate := ReadSlope(200);
    WriteLn('Crunch chord normalized slope ', LEarly:0:5, ' to ', LLate:0:5);
    { This voicing retained 32% with the over-damped preset. }
    Check((LLate > 0.36 * LEarly) and (LLate < LEarly),
      'Held chord must retain upper partials while decaying');
  finally
    LRig.Free;
  end;
end;

procedure RunFrettedJoinCheck;
const
  CRate = 24000;
  CJoin = CRate div 6;
  CFrames = CJoin + CRate div 8;
var
  LProfile: TPhysicalRigProfile;
  LEvents: TStringGestureEvents;

  procedure ComparePositions(const AKind: TStringArticulation;
    const AGapMs: Integer; const AUsePick: Boolean; const ALabel: String);
  var
    LNear, LFar: TAudioSamples;
    I: Integer;
    LDiff, LEnergy: Double;

    procedure Render(const APosition: Double; out ABuffer: TAudioSamples);
    var
      LRig: TPhysicalStringRig;
    begin
      LEvents[1].ExcitePosRatio := APosition;
      LRig := TPhysicalStringRig.Create(LProfile, CRate, 90210);
      try
        LRig.ScheduleGestures(LEvents);
        LRig.RenderFrames(CFrames, ABuffer);
      finally
        LRig.Free;
      end;
    end;

  begin
    LEvents[0].EndFrame := CJoin - AGapMs * (CRate div 1000);
    LEvents[1].Articulation := AKind;
    LEvents[1].SlideFromFret := -1.0;
    if AKind = saSlideLegato then
      LEvents[1].SlideFromFret := LEvents[0].FretIndex;
    Render(0.19, LNear);
    Render(0.38, LFar);
    LDiff := 0.0;
    LEnergy := 0.0;
    for I := 2 * CJoin to 2 * CFrames - 1 do
    begin
      LDiff := LDiff + Sqr(ToFloat64(LNear[I]) - LFar[I]);
      if I >= 2 * (CJoin + CRate div 16) then
        LEnergy := LEnergy + Sqr(ToFloat64(LNear[I]));
    end;
    Check(LEnergy > 0.001, ALabel + ' destination did not sound');
    if AUsePick then
      Check(LDiff > 0.001, ALabel + ' lost the pick')
    else
      Check(LDiff = 0.0, ALabel + ' depended on right-hand position');
  end;

begin
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
  SetLength(LEvents, 2);
  LEvents[0].StringIndex := 2;
  LEvents[0].FretIndex := 8;
  LEvents[0].MidiNote := LProfile.Strings[2].OpenMidiNote + 8;
  LEvents[0].Articulation := saPickDown;
  LEvents[0].Velocity01 := 0.56;
  LEvents[0].PickAngleRad := 0.34;
  LEvents[0].ExcitePosRatio := 0.21;
  LEvents[0].SlideFromFret := -1;
  LEvents[1] := LEvents[0];
  LEvents[1].StartFrame := CJoin;
  LEvents[1].EndFrame := CFrames;
  LEvents[1].FretIndex := 6;
  Dec(LEvents[1].MidiNote, 2);
  LEvents[1].SlideDurationSec := 0.046;
  ComparePositions(saPullOff, 0, False, 'Pull-off');
  ComparePositions(saSlideLegato, 10, False, 'Connected slide');
  ComparePositions(saSlideLegato, 100, True, 'Slide after rest');
  ComparePositions(saPickUp, 0, True, 'Deliberate re-pick');
  WriteLn('PASS fretting hand, connected slide, fresh slide and re-pick');
end;

procedure CheckSignedStroke;
var
  Notes: TMusicalNoteRequests;
  Events: TStringGestureEvents;
  Planner: TFrettedPerformerPlanner;
  I: Integer;
begin
  SetLength(Notes, 4);
  for I := 0 to 3 do
  begin
    Notes[I].MidiNote := 52 + (I mod 2) * 7;
    Notes[I].Velocity01 := 0.7;
    Notes[I].ChordGroupId := I div 2;
    Notes[I].StartFrame := (I div 2) * 6000;
    Notes[I].EndFrame := Notes[I].StartFrame + 4800;
    if I < 2 then Notes[I].StrumStepFrames := -360
    else Notes[I].StrumStepFrames := 240;
  end;
  Planner := TFrettedPerformerPlanner.Create(
    DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft), 24000, 43);
  try
    Events := Planner.PlanGestures(Notes);
    Check(Length(Events) = 4, 'Changed stroke count');
    for I := 0 to 3 do
      with Events[I] do
        if StartFrame < 6000 then
          Check((Articulation = saPickUp) and (StartFrame = 360 * Ord(MidiNote = 52)),
            'High string first must use upward contact')
        else
          Check((Articulation = saPickDown) and (StartFrame = 6000 + 240 * Ord(MidiNote = 59)),
            'Low string first must use downward contact');
  finally
    Planner.Free;
  end;
end;

procedure RunLearnedJoinCheck;
const
  CRate = 24000;
  CLength = CRate div 8;
var
  LNotes: TMusicalNoteRequests;
  LEvents: TStringGestureEvents;
  LPlanner: TFrettedPerformerPlanner;
  I: Integer;
begin
  SetLength(LNotes, 3);
  for I := 0 to High(LNotes) do
  begin
    LNotes[I] := Default(TMusicalNoteRequest);
    LNotes[I].StartFrame := I * CLength;
    LNotes[I].EndFrame := (I + 1) * CLength;
    LNotes[I].Velocity01 := 0.92;
    LNotes[I].MidiNote := 64;
    LNotes[I].ChordGroupId := -1;
  end;
  LNotes[1].MidiNote := 66;
  LPlanner := TFrettedPerformerPlanner.Create(
    DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft), CRate, 43);
  try
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(LEvents[1].Articulation in [saPickDown, saPickUp], 'Lost accented re-pick');
    for I := 0 to High(LNotes) do LNotes[I].JoinPrevious := True;
    LEvents := LPlanner.PlanGestures(LNotes);
    Check((LEvents[0].Articulation in [saPickDown, saPickUp]) and
      (LEvents[1].Articulation = saHammerOn) and (LEvents[2].Articulation = saPullOff) and
      (LEvents[0].StringIndex = LEvents[1].StringIndex) and
      (LEvents[1].StringIndex = LEvents[2].StringIndex),
      'Reachable joined triplet must start with a pick and use one string');
    LNotes[0].EndFrame := CLength div 2;
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(LEvents[1].Articulation in [saPickDown, saPickUp], 'Joined across a gap');
    LNotes[0].EndFrame := CLength;
    LNotes[1].MidiNote := 76;
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(LEvents[1].Articulation in [saPickDown, saPickUp], 'Joined an octave leap');
  finally
    LPlanner.Free;
  end;
end;

procedure RunStringChangeCheck;
const
  CRate = 24000;
  CPick = CRate div 6;
var
  LProfile: TPhysicalRigProfile;
  LPlanner: TFrettedPerformerPlanner;
  LNotes: TMusicalNoteRequests;
  LEvents: TStringGestureEvents;
  LNormal, LMuted: TAudioSamples;
  I: Integer;
  LRing, LRemaining: Double;

  procedure Note(const AIndex, AMidi, AStart: Integer);
  begin
    LNotes[AIndex] := Default(TMusicalNoteRequest);
    LNotes[AIndex].StartFrame := AStart;
    LNotes[AIndex].EndFrame := AStart + CPick;
    LNotes[AIndex].MidiNote := AMidi;
    LNotes[AIndex].Velocity01 := 0.64;
    LNotes[AIndex].ChordGroupId := -1;
  end;

  function TailEnergy(const AMute: Boolean; out ASamples: TAudioSamples): Double;
  var
    LRig: TPhysicalStringRig;
    LFirst: TStringGestureEvents;
  begin
    { Isolate the departing string. Measure its energy 40 ms into
      the new attack without counting the new string's energy. }
    SetLength(LFirst, 1);
    LFirst[0] := LEvents[0];
    LFirst[0].MuteAtEnd := AMute;
    LRig := TPhysicalStringRig.Create(LProfile, CRate, 73);
    try
      LRig.ScheduleGestures(LFirst);
      LRig.RenderFrames(CPick + CRate div 25, ASamples);
      Result := LRig.TotalEnergyJ;
    finally
      LRig.Free;
    end;
  end;

begin
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
  LPlanner := TFrettedPerformerPlanner.Create(LProfile, CRate, 73);
  try
    SetLength(LNotes, 2);
    Note(0, 65, 0);
    Note(1, 54, CPick);
    LEvents := LPlanner.PlanGestures(LNotes);
    Check((LEvents[0].StringIndex <> LEvents[1].StringIndex) and
      LEvents[0].MuteAtEnd and not LEvents[1].MuteAtEnd and
      (LEvents[0].EndFrame = CPick) and (LEvents[1].StartFrame = CPick),
      'A pick on another string must damp the old string at the written end');
    LRing := TailEnergy(False, LNormal);
    LRemaining := TailEnergy(True, LMuted);
    for I := 0 to CPick * 2 - 1 do
      Check(LNormal[I] = LMuted[I], 'Mute changed the sound before the handoff');
    Check((LRing > 0) and (LRemaining < 0.2 * LRing),
      'Old string still ringing under the new pick');
    for I := -1 to 1 do
      if I <> 0 then
      begin
        Note(1, 54, CPick + I);
        LEvents := LPlanner.PlanGestures(LNotes);
        Check(not LEvents[0].MuteAtEnd, 'A rest or overlap lost its release');
      end;
    Note(1, 63, CPick);
    LNotes[1].JoinPrevious := True;
    LEvents := LPlanner.PlanGestures(LNotes);
    Check((LEvents[0].StringIndex = LEvents[1].StringIndex) and
      not LEvents[0].MuteAtEnd, 'Muted a same-string connection');
    SetLength(LNotes, 3);
    Note(1, 60, 0);
    Note(2, 54, CPick);
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(not LEvents[0].MuteAtEnd and not LEvents[1].MuteAtEnd,
      'Muted an outgoing chord');
    Note(1, 54, CPick);
    Note(2, 60, CPick);
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(not LEvents[0].MuteAtEnd, 'Treated a chord as a single pick');
    WriteLn('PASS change of string, old string energy ratio ', LRemaining / LRing:0:5);
  finally
    LPlanner.Free;
  end;
end;

procedure RunPhrasePositionCheck;
const
  CRate = 24000;
  CStep = CRate div 8;
var
  LNotes: TMusicalNoteRequests;
  LEvents: TStringGestureEvents;
  LPlanner: TFrettedPerformerPlanner;
  LOrdinary: Integer;

  procedure MakeFigure(const APitches: array of Integer; const ARestAt: Integer);
  var
    I: Integer;
  begin
    SetLength(LNotes, Length(APitches));
    for I := 0 to High(LNotes) do
    begin
      LNotes[I] := Default(TMusicalNoteRequest);
      LNotes[I].MidiNote := APitches[I];
      LNotes[I].StartFrame := I * CStep;
      if (ARestAt > 0) and (I >= ARestAt) then
        Inc(LNotes[I].StartFrame, CRate - CStep);
      LNotes[I].EndFrame := LNotes[I].StartFrame + CStep;
      LNotes[I].Velocity01 := 0.7;
      LNotes[I].ChordGroupId := -1;
    end;
  end;

  function StartString(const AFirst, AHz: Integer): Integer;
  var
    I: Integer;
  begin
    { The first note of the run deliberately lacks a reading. }
    for I := AFirst + 1 to High(LNotes) do LNotes[I].ToneHz[1] := AHz;
    LEvents := LPlanner.PlanGestures(LNotes);
    Result := LEvents[AFirst].StringIndex;
  end;

begin
  MakeFigure([45, 64, 63, 64, 66], 1);
  LNotes[2].JoinPrevious := True;
  LNotes[4].JoinPrevious := True;
  LPlanner := TFrettedPerformerPlanner.Create(
    DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft), CRate, 43);
  try
    LOrdinary := StartString(1, 0);
    Check(StartString(1, 210) = 2, 'Darker run should begin on the D string');
    Check((LEvents[2].Articulation = saPullOff) and
      (LEvents[4].Articulation = saHammerOn) and
      (LEvents[1].StringIndex = LEvents[2].StringIndex) and
      (LEvents[3].StringIndex = LEvents[4].StringIndex),
      'Position change lost the requested joins');
    Check(StartString(1, 700) > 2, 'Brighter run should favor a thinner string');
    LNotes[0].MidiNote := 84;
    Check(StartString(1, 210) = 2, 'Rested hand still follows the previous phrase');
    LNotes[0].MidiNote := 45;
    LNotes[0].EndFrame := CRate div 2;
    Check(StartString(1, 210) = 2, 'Half-second rest should allow a position change');
    Inc(LNotes[0].EndFrame);
    Check(StartString(1, 210) = LOrdinary, 'Moved before the previous note had cleared');
    LNotes[0].EndFrame := CStep;
    LNotes[3].StartFrame := LNotes[2].StartFrame;
    Check(StartString(1, 210) = LOrdinary, 'Used pitches across a chord to place the hand');
    LNotes[3].StartFrame := LNotes[2].EndFrame;
    LNotes[3].MidiNote := 72;
    Check(StartString(1, 210) = LOrdinary, 'Used evidence across a leap');
    SetLength(LNotes, 3);
    Check(StartString(1, 210) = LOrdinary, 'A single observation shifted the hand');

    MakeFigure([41, 57, 64, 63, 66], 2);
    LNotes[0].EndFrame := CRate + 2 * CStep;
    LOrdinary := StartString(2, 0);
    Check(LEvents[0].StringIndex <> LEvents[1].StringIndex, 'Overlap needs two strings');
    Check(StartString(2, 210) = LOrdinary, 'Moved across a note ringing on another string');
    LNotes[0].EndFrame := CStep;
    Check(StartString(2, 210) = 2, 'Position should be free once both strings clear');

    MakeFigure([58, 56, 53], 0);
    LNotes[0].ToneHz[1] := 195;
    LNotes[1].ToneHz[1] := 152;
    LNotes[2].ToneHz[1] := 209;
    LEvents := LPlanner.PlanGestures(LNotes);
    Check(LEvents[0].FretIndex = 13, 'Small tone difference favored an extreme starting fret');
  finally
    LPlanner.Free;
  end;
  WriteLn('PASS recorded tone can place a rested hand for a connected guitar phrase');
end;

procedure RunToneCenterCheck;
var
  C: TMusicToneCurve;
  I: Integer;
  F: Double;
begin
  C[0] := 300;
  C[1] := 900;
  C[2] := 400;
  Check((MusicToneCenter(C, 0) = 300) and (MusicToneCenter(C, 1) = 400),
    'Tone envelope has different endpoints');
  Check((MusicToneCenter(C, 1/6) = 300) and (MusicToneCenter(C, 0.5) = 900) and
    (MusicToneCenter(C, 5/6) = 400), 'Missed a measured harmonic center');
  Check((MusicToneCenter(C, 1/3) = 600) and (MusicToneCenter(C, 2/3) = 650),
    'Tone should pass through the midpoint between observations');
  C[1] := 0;
  for I := 0 to 59 do
  begin
    F := (I + 0.5) / 60;
    Check(MusicToneCenter(C, F) = C[I div 20], 'Interpolated through missing evidence');
  end;
  C[0] := 0;
  C[1] := 500;
  Check((MusicToneCenter(C, 0.25) = 0) and (MusicToneCenter(C, 0.4) = 500) and
    (MusicToneCenter(C, 2/3) = 450), 'Missing attack obscured the later sweep');
  C[2] := 0;
  Check((MusicToneCenter(C, 0.5) = 500) and (MusicToneCenter(C, 0.75) = 0),
    'Isolated observation spread into the next third');
  WriteLn('PASS continuous tone through adjacent observations only');
end;

procedure CheckTransposedTone;
const
  Rate = 24000;
  Frames = Rate div 4;
var
  Ledgers: TPhysicalRoleLedgers;
  Note: TMusicalNoteRequest;
  Recorded, Raised, Other, Off, Dry: TPhysicalRoleRenderResult;
  I: Integer;
  Change, Error: Double;

  procedure Render(out AResult: TPhysicalRoleRenderResult);
  begin
    RenderPhysicalRoleStem(Ledgers[2], Rate, Frames, pqtDraft, DefaultAcousticProfile, 0, 71, AResult);
  end;

begin
  InitPhysicalRoleLedgers(Ledgers);
  Note := Default(TMusicalNoteRequest);
  Note.EndFrame := Frames;
  Note.ChordGroupId := -1;
  Note.MidiNote := 69;
  Note.Velocity01 := 0.63;
  Note.ToneHz[0] := 310;
  Note.ToneHz[1] := 170;
  SetLength(Note.HeldTones, 1);
  Note.HeldTones[0].StartFrame := Frames div 2;
  Note.HeldTones[0].ToneHz[1] := 120;
  Note.HeldTones[0].ToneHz[2] := 285;
  AppendPhysicalLedgerNote(Ledgers[2], Note, 'fuzz-guitar');
  Render(Recorded);
  with Ledgers[2].Notes[0].Request do
  begin
    Check((ToneHz[1] = 170) and (HeldTones[0].ToneHz[1] = 120), 'The player rewrote source evidence');
    { The same two sweeps placed manually at the 440 Hz fundamental.
      The unmeasured thirds must remain gaps. }
    ToneHz[0] := 580;
    ToneHz[1] := 440;
    HeldTones[0].ToneHz[1] := 440;
    HeldTones[0].ToneHz[2] := 605;
  end;
  Render(Raised);
  Ledgers[2].Notes[0].Request.HeldTones[0].ToneHz[1] := 105;
  Render(Other);
  Ledgers[2].ToneRig.Enabled := True;
  Ledgers[2].ToneRig.ToneMotion := 0;
  Render(Off);
  with Ledgers[2].Notes[0].Request do
  begin
    HeldTones := nil;
    ToneHz := Default(TMusicToneCurve);
  end;
  Ledgers[2].ToneRig.Enabled := False;
  Render(Dry);
  Change := 0;
  Error := 0;
  for I := 0 to High(Raised.Samples) do
  begin
    Check(Dry.Samples[I] = Off.Samples[I], 'Tone bypass changed transposed notes');
    Error := Max(Error, Abs(Raised.Samples[I] - Recorded.Samples[I]));
    if I < Frames then
      Check(Other.Samples[I] = Raised.Samples[I], 'A future hold moved the first center');
    Change := Change + Sqr(Raised.Samples[I] - Off.Samples[I]);
  end;
  Check((Error < 0.00001) and (Change > 0.001), 'Low measured sweep lost its shape in a higher register');
  WriteLn('PASS transposed attack and hold, peak difference ', Error:0:8);
end;

procedure RunAttackDynamicsCheck;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  N: TMusicalNoteRequest;
  A, B, C: TPhysicalRoleRenderResult;
  I: Integer;
  LChanged: Boolean;

  procedure Render(const ARole: Integer; const ADepth: Double;
    out AResult: TPhysicalRoleRenderResult);
  begin
    L[ARole].ToneRig.Enabled := True;
    L[ARole].ToneRig.AttackDynamics := ADepth;
    NormalizeRoleToneRig(L[ARole].ToneRig);
    RenderPhysicalRoleStem(L[ARole], Rate, 2400, pqtDraft, DefaultAcousticProfile, 0, 71, AResult);
    Check(AResult.Active and (Length(AResult.Samples) = 4800), 'Missing physical attack');
  end;

begin
  InitPhysicalRoleLedgers(L);
  N := Default(TMusicalNoteRequest);
  N.StartFrame := 180;
  N.EndFrame := 1900;
  N.MidiNote := 55;
  N.ChordGroupId := -1;
  N.Velocity01 := 110 / 127;
  N.Expressive01 := (N.Velocity01 - 0.52) / 0.48;
  AppendPhysicalLedgerNote(L[2], N, 'crunch-guitar');
  AppendPhysicalLedgerNote(L[1], N, 'crunch-guitar');
  Render(2, 0, A);
  Render(2, 1, B);
  Check((L[2].Notes[0].Request.Velocity01 = N.Velocity01) and
    (L[2].Notes[0].Request.Expressive01 = N.Expressive01), 'Audition changed the physical ledger');
  with L[2].Notes[0].Request do
  begin
    Velocity01 := 80 / 127;
    Expressive01 := (Velocity01 - 0.52) / 0.48;
  end;
  Render(2, 1, C);
  LChanged := False;
  for I := 0 to High(A.Samples) do
  begin
    Check(Abs(A.Samples[I] - C.Samples[I]) < 1e-6, 'Neutral pick differs from velocity 80');
    if Abs(A.Samples[I] - B.Samples[I]) > 1e-5 then LChanged := True;
  end;
  Check(LChanged, 'Physical attack dynamics changed no audio');
  Render(1, 0, A);
  Render(1, 1, B);
  for I := 0 to High(A.Samples) do
    Check(A.Samples[I] = B.Samples[I], 'Lead dynamics changed the harmony player');
  WriteLn('PASS physical attack dynamics, bypass and isolated ledger');
end;

procedure RunToneMotionCheck;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  N: TMusicalNoteRequest;
  Dry, Off, Half, Full, Reversed: TPhysicalRoleRenderResult;
  I: Integer;
  Delta, Error, Change: Double;

  { A normalized first difference measures high-frequency content
    independently of the note's overall gain. Use the same segment of
    the same string for both paths, well after each transition. }
  function Brightness(const AStem: TPhysicalRoleRenderResult; const AMs: Integer): Double;
  var
    F, First: Integer;
    E, D, X: Double;
  begin
    First := N.StartFrame + (AMs * Rate) div 1000;
    E := 0;
    D := 0;
    for F := First to First + Rate div 40 - 1 do
    begin
      X := AStem.Samples[2 * F];
      E := E + Sqr(X);
      D := D + Sqr(X - AStem.Samples[2 * F - 2]);
    end;
    Result := D / Max(1e-12, E);
  end;

  procedure Render(out AResult: TPhysicalRoleRenderResult);
  begin
    NormalizeRoleToneRig(L[2].ToneRig);
    RenderPhysicalRoleStem(L[2], Rate, Rate div 3, pqtDraft, DefaultAcousticProfile, 0, 71, AResult);
  end;

begin
  InitPhysicalRoleLedgers(L);
  N := Default(TMusicalNoteRequest);
  N.StartFrame := Rate div 20;
  N.EndFrame := Rate div 4;
  N.ChordGroupId := -1;
  N.MidiNote := 55;
  N.Velocity01 := 0.67;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  Render(Dry);
  with L[2].Notes[0].Request do
  begin
    ToneHz[0] := 310;
    ToneHz[1] := 820;
    ToneHz[2] := 380;
  end;
  Render(Full);
  L[2].ToneRig.Enabled := True;
  L[2].ToneRig.ToneMotion := 0.5;
  Render(Half);
  L[2].ToneRig.ToneMotion := 0;
  Render(Off);
  Check(IsRoleToneRigActive(L[2].ToneRig) and not L[2].ToneRig.ToneEnabled,
    'Motion alone must leave the amp controls unchanged');
  Error := 0;
  Change := 0;
  for I := 0 to High(Dry.Samples) do
  begin
    Check(Dry.Samples[I] = Off.Samples[I], 'Disabling tone motion changed the source rig');
    Delta := Full.Samples[I] - Dry.Samples[I];
    Check(not IsNan(Delta) and not IsInfinite(Delta), 'Tone motion became unstable');
    if I < N.StartFrame * 2 then Check(Delta = 0, 'Motion preceded the attack');
    Error := Max(Error, Abs(Half.Samples[I] - Dry.Samples[I] - 0.5 * Delta));
    Change := Change + Sqr(Delta);
  end;
  Check((Change > 0.001) and (Error < 0.00001), 'Tone motion depth lost its scale');
  WriteLn('PASS measured tone depth, change ', Change:0:6, ' error ', Error:0:8);
  with L[2].Notes[0].Request do
  begin
    ToneHz[0] := 820;
    ToneHz[1] := 310;
  end;
  L[2].ToneRig.ToneMotion := 1;
  Render(Reversed);
  Check((Brightness(Reversed, 25) > Brightness(Full, 25)) and
    (Brightness(Reversed, 100) < Brightness(Full, 100)),
    'Reversing the measured centers should reverse the brightness contrast');
  { Full depth normalizes to stock. Re-enable the rig for both bypasses. }
  L[2].ToneRig.Enabled := True;
  L[2].ToneRig.ToneMotion := 0;
  with L[2].Notes[0].Request do
  begin
    PitchCents[0] := -32;
    PitchCents[2] := 48;
    PitchCents[4] := -16;
    Check((Abs(MusicPitchOffset(PitchCents, 0) + 0.32) < 1e-6) and
      (Abs(MusicPitchOffset(PitchCents, 0.4) - 0.24) < 1e-6) and
      (Abs(MusicPitchOffset(PitchCents, 0.5) - 0.48) < 1e-6) and
      (Abs(MusicPitchOffset(PitchCents, 1) + 0.16) < 1e-6), 'Bend interpolation');
  end;
  L[2].ToneRig.PitchMotion := 1;
  Render(Full);
  L[2].ToneRig.PitchMotion := 0;
  Render(Off);
  Change := 0;
  for I := 0 to High(Dry.Samples) do
  begin
    Check(Off.Samples[I] = Dry.Samples[I], 'Pitch bypass altered the original player');
    Delta := Full.Samples[I] - Dry.Samples[I];
    Check(not IsNan(Delta) and not IsInfinite(Delta), 'Bend became unstable');
    if I < N.StartFrame * 2 then Check(Delta = 0, 'Bend preceded the attack');
    Change := Change + Sqr(Delta);
  end;
  Check((Change > 0.001) and (L[2].Notes[0].Request.PitchCents[0] = -32),
    'Bend did not reach the string or changed the ledger');
  WriteLn('PASS measured pitch and bypass, change ', Change:0:6);
end;

procedure RunHeldToneCheck;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  State: TPhysicalAttackState;
  Voice: TChordVoice;
  Gate: TMusicAttackGate;
  A, B, C: TPhysicalRoleRenderResult;
  I: Integer;
  Delta: Double;
  procedure Add(const At, Frames: Integer);
  begin
    Check(CapturePhysicalRoleCell(L[2], State, Voice, 'fuzz-guitar', At,
      Frames, DefaultMusicalExpression, Gate), 'String ownership lost');
  end;
  procedure Render(out Stem: TPhysicalRoleRenderResult);
  begin
    RenderPhysicalRoleStem(L[2], Rate, 5800, pqtDraft, DefaultAcousticProfile, 0, 71, Stem);
  end;
begin
  InitPhysicalRoleLedgers(L);
  State := Default(TPhysicalAttackState);
  Voice := Default(TChordVoice);
  SetLength(Voice.Tones, 1);
  Voice.Tones[0].Pitch := 55;
  Voice.Tones[0].Velocity := 84;
  Voice.Action := caAttack;
  Gate := Default(TMusicAttackGate);
  Add(0, 1600);
  Voice.Action := caHold;
  Gate.ToneHz[0] := 420;
  Gate.ToneHz[1] := 980;
  Gate.ToneHz[2] := 450;
  Add(1600, 800);
  Gate := Default(TMusicAttackGate);
  Add(2400, 800);
  Gate.ToneHz[1] := 230;
  Add(3200, 1600);
  with L[2].Notes[0].Request do
    Check((L[2].Count = 1) and (EndFrame = 4800) and (Length(HeldTones) = 2) and
      (HeldTones[0].StartFrame = 1600) and (HeldTones[1].StartFrame = 3200),
      'A subdivision caused another pick or restarted the curve');
  Render(A);
  L[2].ToneRig.Enabled := True;
  L[2].ToneRig.ToneMotion := 0;
  Render(B);
  L[2].Notes[0].Request.HeldTones := nil;
  L[2].ToneRig.Enabled := False;
  Render(C);
  Delta := 0;
  for I := 0 to High(A.Samples) do
  begin
    Check(B.Samples[I] = C.Samples[I], 'Bypass leaked a held curve');
    if I < 3200 then Check(A.Samples[I] = C.Samples[I], 'A future sweep changed the attack');
    Delta := Delta + Sqr(A.Samples[I] - C.Samples[I]);
  end;
  Check(Delta > 0.001, 'An unmeasured attack suppressed a measured hold');
  Voice.Action := caAttack;
  Gate := MakeMusicAttackGate(3200, 100, mgSustained);
  Add(4800, 1600);
  Voice.Action := caHold;
  Gate := Default(TMusicAttackGate);
  Gate.ToneHz[1] := 750;
  Add(6400, 1600);
  Add(8000, 800);
  with L[2].Notes[1].Request do
    Check((Length(HeldTones) = 1) and (HeldTones[0].StartFrame = 6400) and
      (EndFrame = 8000), 'An exact gate gained a sweep after its release');
  WriteLn('PASS two held sweeps, split sustain, exact end and bypass');
end;

procedure RunPartnerReleaseCheck;
const
  Rate = 16000;
var
  L: TPhysicalRoleLedgers;
  N: TMusicalNoteRequest;
  A, B: TPhysicalRoleRenderResult;
  I: Integer;
  LEnding, LRest: Double;
begin
  InitPhysicalRoleLedgers(L);
  N := Default(TMusicalNoteRequest);
  N.EndFrame := Rate div 5;
  N.ChordGroupId := 1;
  N.MidiNote := 62;
  N.Velocity01 := 0.63;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  N.MidiNote := 67;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  RenderPhysicalRoleStem(L[2], Rate, Rate div 2, pqtDraft, DefaultAcousticProfile, 0, 71, A);
  N.StartFrame := Rate * 2 div 5;
  N.EndFrame := Rate div 2;
  N.ChordGroupId := -1;
  N.MidiNote := 62;
  AppendPhysicalLedgerNote(L[2], N, 'fuzz-guitar');
  RenderPhysicalRoleStem(L[2], Rate, Rate div 2, pqtDraft, DefaultAcousticProfile, 0, 71, B);
  { 120 to 160 ms into the gap, before the solo pick. The partner's last
    attack only gets the longer release when the whole role ends. }
  LEnding := 0.0;
  LRest := 0.0;
  for I := 2 * (Rate * 32 div 100) to 2 * (Rate * 36 div 100) - 1 do
  begin
    LEnding := LEnding + Sqr(ToFloat64(A.Samples[I]));
    LRest := LRest + Sqr(ToFloat64(B.Samples[I]));
  end;
  WriteLn('Paired ending energy ', LEnding:0:5, ' and interior gap ', LRest:0:5);
  { Allow the cabinet to decay through the gap. Require at least a
    twofold reduction in RMS relative to a true ending. }
  Check((LEnding > 0.001) and (LRest < 0.25 * LEnding),
    'The last partner note rang into a continuing lead');
end;

procedure RunPickedBassCheck;
const
  CRate = 24000;
  CNote = 33;
var
  LProfile: TPhysicalRigProfile;
  LNotes: TMusicalNoteRequests;
  LCabinet, LCombined: Double;

  function FundamentalShare(const AProfile: TPhysicalRigProfile): Double;
  var
    LRig: TPhysicalStringRig;
    I, LCount: Integer;
    LLeft, LRight, LMono, LSum, LSin, LCos, LPhase, LStep: Double;
    LColdLeft, LColdRight: Double;
  begin
    { Project ten whole periods of the sustained note onto its two
      quadratures. Normalizing by total power rules out a volume boost. }
    LStep := 2.0 * Pi * MidiNoteToHz(CNote) / CRate;
    LCount := Round(10 * CRate / MidiNoteToHz(CNote));
    LSum := 0;
    LSin := 0;
    LCos := 0;
    LRig := TPhysicalStringRig.Create(AProfile, CRate, 42);
    try
      LRig.ReadFrame(LColdLeft, LColdRight);
      LRig.Reset;
      LRig.PlanAndScheduleNotes(LNotes);
      for I := 1 to CRate div 20 do LRig.ReadFrame(LLeft, LRight);
      for I := 0 to LCount - 1 do
      begin
        LRig.ReadFrame(LLeft, LRight);
        LMono := 0.5 * (LLeft + LRight);
        LPhase := I * LStep;
        LSin := LSin + LMono * Sin(LPhase);
        LCos := LCos + LMono * Cos(LPhase);
        LSum := LSum + Sqr(LMono);
      end;
      Check(LSum > 1e-6, 'Silent picked bass');
      Result := 2 * (Sqr(LSin) + Sqr(LCos)) / (LCount * LSum);
      LRig.ClearScheduledGestures;
      LRig.Reset;
      LRig.ReadFrame(LLeft, LRight);
      { The triode lookup has a tiny initial DC offset. Compare with a
        cold rig to detect any carry from the preceding note. }
      Check((LLeft = LColdLeft) and (LRight = LColdRight),
        'Bass path retained signal across reset');
    finally
      LRig.Free;
    end;
  end;

begin
  SetLength(LNotes, 1);
  LNotes[0] := Default(TMusicalNoteRequest);
  LNotes[0].MidiNote := CNote;
  LNotes[0].Velocity01 := 0.72;
  LNotes[0].ChordGroupId := -1;
  LNotes[0].EndFrame := CRate div 2;
  LProfile := DefaultPhysicalRigProfile(pikElectricBassPicked, pqtDraft);
  LCombined := FundamentalShare(LProfile);
  LProfile.DirectLowMix := 0;
  LCabinet := FundamentalShare(LProfile);
  LProfile.DirectLowMix := 1;
  LProfile.Speaker.MicOnAxisMix := 0;
  LProfile.Speaker.MicOffAxisMix := 0;
  Check(PhysicalDirectLowMix(LProfile) = 0, 'Both muted mics left a direct signal');
  LProfile := DefaultPhysicalRigProfile(pikElectricBassPicked, pqtDraft);
  LProfile.Amp.Enabled := False;
  Check(PhysicalDirectLowMix(LProfile) = 0, 'Disconnected amp left a direct signal');
  WriteLn('Picked bass fundamental share ', LCombined:0:4, ' cabinet ', LCabinet:0:4);
  Check((LCombined > LCabinet) and (LCombined > 0.20),
    'Picked bass lost its low fundamental through the driven cabinet');
end;

procedure RunPortableMeshCheck;
var
  LMesh: TPhysBodyMesh;
  LProf: TPhysicalRigProfile;
  LModes: TBodyEigenModes;
begin
  LMesh := BuildParametricSoundboardMesh(0.46, 0.36, 0.004, 7, 5);
  LProf := DefaultPhysicalRigProfile(pikAcousticSteelGuitar, pqtDraft);
  LModes := ExtractBodyModesFromMesh(LMesh, LProf.Body, 48);
  Check(Length(LModes) >= 8, 'Portable 3D mesh modal extraction produced >= 8 eigenmodes');
  Check((LModes[0].FreqHz > 40.0) and (LModes[0].FreqHz < 500.0), 'Portable 3D mesh f0 physical range');
  WriteLn('PASS portable 3D mesh modal extraction: modes=', Length(LModes),
    ' f0=', FloatToStr(Round(LModes[0].FreqHz * 10) / 10), ' Hz');
end;

procedure RunPortableToneRigCheck;
var
  LP: TToneRigPreset;
  LPresets: TToneRigPresets;
  LProfStock, LProfFuzz, LProfClean: TPhysicalRigProfile;
  LDry, LWet: array of Single;
  I, LFrames: Integer;
  LPhase, LDiffEnergy, LMaxAbs: Double;
  LFx: TCatalogEffectRecipes;
begin
  Check(ClassifyInstrumentToneFamily('fuzz-guitar') = trfElectricGuitar, 'fuzz-guitar family');
  Check(ClassifyInstrumentToneFamily('picked-rock-bass') = trfBass, 'picked-rock-bass family');
  Check(ClassifyInstrumentToneFamily('unison-pad') = trfSynthElectronic, 'unison-pad family');
  Check(ClassifyInstrumentToneFamily('acoustic-guitar') = trfAcousticStrings, 'acoustic-guitar family');

  LPresets := ToneRigPresetsForFamily(trfElectricGuitar);
  Check(Length(LPresets) >= 6, 'Electric guitar preset count >= 6');
  Check(not IsRoleToneRigActive(LPresets[0].Rig), 'Stock preset is bypassed');
  Check(FindToneRigPreset(trfElectricGuitar, 'desert_fuzz', LP), 'Find desert_fuzz');
  Check(IsRoleToneRigActive(LP.Rig), 'desert_fuzz is active');

  LProfStock := DefaultPhysicalRigProfile(pikElectricGuitarClean, pqtDraft);
  LProfFuzz := LProfStock;
  ApplyToneRigToPhysicalProfile(LProfFuzz, LP.Rig);
  Check(LProfFuzz.Amp.InputGainDb > LProfStock.Amp.InputGainDb, 'Fuzz preset increases WDF amp drive');
  Check(LProfFuzz.Amp.FuzzPedalAmount > 0.5, 'Fuzz preset engages WDF fuzz stage');
  Check(LProfFuzz.Speaker.Kind = ckClosed4x12Greenback, 'Fuzz preset selects 4x12 Greenback cab');

  Check(FindToneRigPreset(trfElectricGuitar, 'glass_chorus', LP), 'Find glass_chorus');
  LProfClean := LProfStock;
  ApplyToneRigToPhysicalProfile(LProfClean, LP.Rig);
  Check(LProfClean.Amp.InputGainDb < LProfFuzz.Amp.InputGainDb, 'Clean preset has lower drive than fuzz');
  Check(LProfClean.Pickup.Kind = pkSingleCoil, 'Clean preset selects single-coil pickup');

  Check(FindToneRigPreset(trfSynthElectronic, 'shimmer_cathedral', LP), 'Find shimmer_cathedral');
  LFx := BuildToneRigPostEffects(LP.Rig, False, 48000);
  Check(Length(LFx) >= 3, 'Synth shimmer rig builds multi-effect rack');
  Check(ToneRigExtraTailSeconds(LP.Rig) > 0.5, 'Reverb/delay rig requests extra tail');

  LFrames := 4800;
  SetLength(LDry, LFrames * 2);
  SetLength(LWet, LFrames * 2);
  for I := 0 to LFrames - 1 do
  begin
    LPhase := 2.0 * Pi * 220.0 * I / 48000.0;
    LDry[I * 2] := 0.35 * Sin(LPhase) * Exp(-3.5 * I / LFrames);
    LDry[I * 2 + 1] := LDry[I * 2];
    LWet[I * 2] := LDry[I * 2];
    LWet[I * 2 + 1] := LDry[I * 2 + 1];
  end;
  ApplyToneRigPostChainToStereoSamples(LWet, LFrames, 48000, LP.Rig, False);
  LDiffEnergy := 0.0;
  LMaxAbs := 0.0;
  for I := 0 to High(LWet) do
  begin
    Check((not IsNan(LWet[I])) and (not IsInfinite(LWet[I])), 'Tone rig sample finite');
    if Abs(LWet[I]) > LMaxAbs then LMaxAbs := Abs(LWet[I]);
    LDiffEnergy := LDiffEnergy + Sqr(LWet[I] - LDry[I]);
  end;
  Check(LMaxAbs <= 1.05, 'Tone rig output peak bounded');
  Check(Sqrt(LDiffEnergy / Length(LWet)) > 0.005, 'Active tone rig audibly transforms stereo signal');
  WriteLn('PASS portable tone rig presets + WDF/post-FX DSP (fx=', Length(LFx),
    ' peak=', FloatToStr(Round(LMaxAbs * 1000) / 1000), ')');
end;

begin
  CheckPairedSolves;
  RunPortableRigCheck('fuzz-guitar', 64, 12000);
  RunPortableRigCheck('acoustic-guitar', 52, 12000);
  RunPortableRigCheck('solo-violin', 69, 14000);
  RunPortableRigCheck('grand-piano', 60, 12000);
  RunPhysicalGateCheck;
  RunDrivenGuitarCheck;
  CheckFrettedMode(12, 1, 40);
  CheckFrettedMode(12, 1, 41, True);
  CheckFrettedMode(12, 3, 40);
  CheckFrettedMode(19, 1, 40);
  CheckFrettedMode(19, 3, 40);
  CheckFuzzInput;
  RunFuzzAttackCheck;
  RunSecondGuitarCheck;
  RunChordDecayCheck;
  RunFrettedJoinCheck;
  CheckSignedStroke;
  RunLearnedJoinCheck;
  RunPhrasePositionCheck;
  RunStringChangeCheck;
  RunPartnerReleaseCheck;
  RunToneCenterCheck;
  CheckTransposedTone;
  RunAttackDynamicsCheck;
  RunToneMotionCheck;
  RunHeldToneCheck;
  RunPickedBassCheck;
  RunPortableMeshCheck;
  RunPortableToneRigCheck;
  WriteLn('ALL PORTABLE PHYSICAL MODELING CHECKS PASSED.');
end.
