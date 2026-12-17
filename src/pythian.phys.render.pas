(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.render;

{$mode delphi}
{$H+}
{$IFNDEF PAS2JS}
{$modeswitch nestedprocvars}
{$ENDIF}

interface

uses
  pythian.audio,
  pythian.chord,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.acoustic.profile,
  pythian.progress,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.tone.rig;

const
  LeadPickFrameClock = 'lead-stroke-frame-v1';

type
  TPhysFloatSamples = array of Single;

  { One recorded musical note in a role's offline lookahead ledger }
  TPhysicalLedgerNote = record
    Request: TMusicalNoteRequest;
    InstrumentId: String;
  end;
  TPhysicalLedgerNotes = array of TPhysicalLedgerNote;

  { Full-track (or chapter-window) note ledger for one musical role (0=Bass, 1=Harmony, 2=Lead) }
  TPhysicalRoleLedger = record
    RoleIndex: Integer;
    Notes: TPhysicalLedgerNotes;
    Count: Integer;
    HasPhysicalNotes: Boolean;
    DefaultInstrumentId: String;
    ToneRig: TRoleToneRig;
    PickClock: TPhysicalPickClock;
    AdaptiveAlignment01: Double; { 0..1 universal source-profile spectral tilt alignment }
  end;
  TPhysicalRoleLedgers = array[0..2] of TPhysicalRoleLedger;

  TPhysicalLeadRoute = record
    SourceIndex: Integer;
    Partner: Boolean;
  end;
  TPhysicalLeadRoutes = array of TPhysicalLeadRoute;

  TPhysicalAttackState = record
    FirstOpen, ChordSequence: Integer;
    Physical: Boolean;
  end;

  { One entry per actual player after pickup, drive and cabinet overrides. }
  TPhysicalPlayerInfo = record
    InstrumentId: String;
    NoteCount: Integer;
    Partner, Amplified: Boolean;
    InputGainDb, DirectLowMix: Double;
  end;
  TPhysicalPlayerInfos = array of TPhysicalPlayerInfo;

  TPhysicalRoleRenderResult = record
    RoleIndex: Integer;
    Active: Boolean;
    Samples: TPhysFloatSamples; { Interleaved stereo float32 [L0, R0, L1, R1, ...] }
    NoteCount: Integer;
    RigCount: Integer;
    Players: TPhysicalPlayerInfos;
    PeakLevel: Double;
    RmsLevel: Double;
    Summary: String;
  end;
  TPhysicalRoleRenderResults = array[0..2] of TPhysicalRoleRenderResult;

  TPhysicalRenderCheck = procedure of object;
  {$IFNDEF PAS2JS}
  TPhysicalRenderWork = procedure is nested;
  {$ENDIF}

procedure InitPhysicalRoleLedgers(var ALedgers: TPhysicalRoleLedgers);
procedure AppendPhysicalLedgerNote(var ALedger: TPhysicalRoleLedger;
  const ANote: TMusicalNoteRequest; const AInstrumentId: String);

{ One state per role and append-only ledger. True routes the cell to the
  physical player, including holds after an exact release. }
function CapturePhysicalRoleCell(var ALedger: TPhysicalRoleLedger;
  var AState: TPhysicalAttackState; const APart: TChordVoice;
  const AInstrumentId: String; const AStartFrame, AFrameCount: Int64;
  const AExpression: TMusicalExpression; const AGate: TMusicAttackGate;
  const ADelayFrames: Integer = 0; const AStrumStepFrames: Integer = 0): Boolean;

{ Playback order and amp assignment for a lead. An empty result uses
  the original ledger in order. The input notes and clocks never change. }
function PlanPhysicalLeadVoices(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer): TPhysicalLeadRoutes;

{ Renders one role's physical string stem across all distinct physical string
  instruments used by that role (handling Graph 2 dynamic switches cleanly by
  running a dedicated persistent rig per physical instrument ID with full-song
  offline biomechanical lookahead!). }
procedure ApplyAcousticSpectralTiltToStereoSamples(var ASamples: TPhysFloatSamples;
  const AFrameCount, ASampleRate, ARoleIndex: Integer;
  const AAcoustic: TAcousticProfile; const AAlignment01: Double);

procedure RenderPhysicalRoleStem(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResult: TPhysicalRoleRenderResult;
  const ACheck: TPhysicalRenderCheck = nil
  {$IFNDEF PAS2JS}; const AProgressFrames: PInt64 = nil{$ENDIF};
  const AExpressionVersion: Integer = 1);

{ Native callers can run independent work on the calling thread while the
  string workers render. Called once, even with no active strings. It must
  leave the inputs and results alone. Exceptions cancel and join the workers. }
procedure RenderPhysicalRoleStemsParallel(const ALedgers: TPhysicalRoleLedgers;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResults: TPhysicalRoleRenderResults;
  const ACheck: TPhysicalRenderCheck = nil;
  const AProgress: TWorkProgressCallback = nil;
  const AExpressionVersion: Integer = 1
  {$IFNDEF PAS2JS}; const ACallerWork: TPhysicalRenderWork = nil{$ENDIF});

implementation

uses
  {$IFNDEF PAS2JS}Classes, {$ENDIF}SysUtils, Math,
  pythian.phys.obstacles.world,
  pythian.phys.rig,
  pythian.phys.section;

procedure InitPhysicalRoleLedgers(var ALedgers: TPhysicalRoleLedgers);
var
  I: Integer;
begin
  for I := 0 to 2 do
  begin
    ALedgers[I] := Default(TPhysicalRoleLedger);
    ALedgers[I].RoleIndex := I;
    ALedgers[I].ToneRig := DefaultRoleToneRig;
  end;
end;

procedure AppendPhysicalLedgerNote(var ALedger: TPhysicalRoleLedger;
  const ANote: TMusicalNoteRequest; const AInstrumentId: String);
var
  LCap: Integer;
begin
  if ALedger.Count >= Length(ALedger.Notes) then
  begin
    LCap := Max(64, Length(ALedger.Notes) * 2);
    SetLength(ALedger.Notes, LCap);
  end;
  ALedger.Notes[ALedger.Count].Request := ANote;
  ALedger.Notes[ALedger.Count].InstrumentId := AInstrumentId;
  Inc(ALedger.Count);
  ALedger.HasPhysicalNotes := True;
end;

function CapturePhysicalRoleCell(var ALedger: TPhysicalRoleLedger;
  var AState: TPhysicalAttackState; const APart: TChordVoice;
  const AInstrumentId: String; const AStartFrame, AFrameCount: Int64;
  const AExpression: TMusicalExpression; const AGate: TMusicAttackGate;
  const ADelayFrames: Integer; const AStrumStepFrames: Integer): Boolean;
var
  I, LChordId: Integer;
  LEnd: Int64;
  LWasPhysical: Boolean;
  LKind: TPhysicalInstrumentKind;
  LNote: TMusicalNoteRequest;
begin
  { Keep ownership until a rest or new attack, even after a known gate has
    elapsed. The parallel synth must never re-trigger a held physical note. }
  if APart.Action = caHold then
  begin
    if AState.Physical then
    begin
      for I := AState.FirstOpen to ALedger.Count - 1 do
        ALedger.Notes[I].Request.EndFrame := Max(ALedger.Notes[I].Request.EndFrame,
          AStartFrame + AFrameCount);
      { The sounding string still belongs to its original player. A
        subdivision with no new evidence leaves its tone clock alone. }
      if (ALedger.Count > 0) and (Length(APart.Tones) = 1) and HasMusicTone(AGate.ToneHz) then
        with ALedger.Notes[ALedger.Count - 1].Request do
          if (ChordGroupId < 0) and (MidiNote = APart.Tones[0].Pitch) and
             (StartFrame < AStartFrame) and (AStartFrame < EndFrame) then
          begin
            ValidateMusicTone(AGate.ToneHz);
            I := Length(HeldTones);
            SetLength(HeldTones, I + 1);
            HeldTones[I].StartFrame := AStartFrame;
            HeldTones[I].ToneHz := AGate.ToneHz;
          end;
    end;
    Exit(AState.Physical);
  end;
  LWasPhysical := AState.Physical;
  AState.Physical := False;
  if (APart.Action <> caAttack) or (Length(APart.Tones) = 0) or
    not TryMapRecipeIdToPhysicalKind(AInstrumentId, LKind) then Exit(False);

  ValidateMusicAttackGate(AGate, caAttack, AExpression.GatePercent);
  if AGate.Mode = mgUnspecified then
    LEnd := AStartFrame + AFrameCount
  else
    LEnd := AStartFrame + AGate.GateFrames;
  LChordId := -1;
  if Length(APart.Tones) > 1 then
  begin
    Inc(AState.ChordSequence);
    LChordId := AState.ChordSequence;
  end;
  AState.FirstOpen := ALedger.Count;
  LNote := Default(TMusicalNoteRequest);
  if (ADelayFrames = 0) and (AStrumStepFrames = 0) then
  begin
    LNote.StartFrame := AStartFrame + AGate.Timing.DelayFrames;
    LNote.StrumStepFrames := AGate.Timing.StrumStepFrames;
  end
  else
  begin
    LNote.StartFrame := AStartFrame + Max(0, ADelayFrames);
    LNote.StrumStepFrames := AStrumStepFrames;
  end;
  LNote.EndFrame := Max(LNote.StartFrame + 1, LEnd);
  LNote.ChordGroupId := LChordId;
  LNote.JoinPrevious := AGate.JoinPrevious and LWasPhysical and (Length(APart.Tones) = 1) and
    (ALedger.Count > 0) and (ALedger.Notes[ALedger.Count - 1].InstrumentId = AInstrumentId) and
    (ALedger.Notes[ALedger.Count - 1].Request.EndFrame >= AStartFrame);
  if Length(APart.Tones) = 1 then
  begin
    LNote.ToneHz := AGate.ToneHz;
    LNote.PitchCents := AGate.PitchCents;
  end;
  LNote.Staccato01 := Max(0.0, Min(1.0, (100.0 - AExpression.GatePercent) / 60.0));
  for I := 0 to High(APart.Tones) do
  begin
    LNote.MidiNote := APart.Tones[I].Pitch;
    LNote.Velocity01 := Max(0.08, Min(1.0, (APart.Tones[I].Velocity / 127.0) *
      (AExpression.VelocityPercent / 100.0)));
    LNote.Expressive01 := Max(0.0, Min(1.0, (LNote.Velocity01 - 0.52) / 0.48));
    AppendPhysicalLedgerNote(ALedger, LNote, AInstrumentId);
  end;
  { Only a neutral attack without a known end can grow with more holds. }
  if AGate.Mode <> mgUnspecified then AState.FirstOpen := ALedger.Count;
  AState.Physical := True;
  Result := True;
end;

function PlanPhysicalLeadVoices(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer): TPhysicalLeadRoutes;
var
  I, J, K, LMain, LOther, LChainEnd, LTemp: Integer;
  LAnchored, LSwap: Boolean;
  LKind: TPhysicalInstrumentKind;
  LId: String;
  function Instrument(const AIndex: Integer): String;
  begin
    Result := ALedger.Notes[AIndex].InstrumentId;
    if Result = '' then Result := ALedger.DefaultInstrumentId;
  end;
  function SameGroup(const A, B: Integer): Boolean;
  begin
    with ALedger.Notes[A].Request do
      Result := (ChordGroupId >= 0) and (ChordGroupId = ALedger.Notes[B].Request.ChordGroupId) and
        (StartFrame = ALedger.Notes[B].Request.StartFrame);
  end;
  function SharedPitch(const A, B: Integer): Boolean;
  var
    LGap: Int64;
  begin
    Result := False;
    if (B < 0) or (Instrument(B) <> LId) then Exit;
    with ALedger.Notes[A].Request do
    begin
      LGap := ALedger.Notes[B].Request.StartFrame - EndFrame;
      Result := (MidiNote = ALedger.Notes[B].Request.MidiNote) and
        (LGap >= 0) and (LGap <= ASampleRate div 50);
    end;
  end;
begin
  Result := nil;
  if (ALedger.RoleIndex <> 2) or (ALedger.Count < 2) then Exit;
  { A high-gain amp can mask a second pitch with intermodulation.
    Follow an unstrummed pair backwards from its resolution so a common
    note uses the same player even when it changes position in the pair.
    Keep both pick attacks. Allow the same 20 ms gap as the fretting hand. }
  SetLength(Result, ALedger.Count);
  for I := 0 to ALedger.Count - 1 do Result[I].SourceIndex := I;
  LChainEnd := -1;
  LAnchored := False;
  LMain := -1;
  LOther := -1;
  I := ALedger.Count - 1;
  while I >= 0 do
  begin
    J := I;
    while (J > 0) and SameGroup(J - 1, I) do Dec(J);
    LId := Instrument(J);
    if (I = J + 1) and (LId = Instrument(I)) and
       (ALedger.Notes[J].Request.StrumStepFrames = 0) and
       (ALedger.Notes[I].Request.StrumStepFrames = 0) and
       TryMapRecipeIdToPhysicalKind(LId, LKind) and
       (LKind in [pikElectricGuitarCrunch, pikElectricGuitarFuzz]) then
    begin
      Result[I].Partner := True;
      LSwap := SharedPitch(J, LOther) or SharedPitch(I, LMain);
      if not (LSwap or SharedPitch(J, LMain) or SharedPitch(I, LOther)) then
      begin
        LAnchored := False;
        LChainEnd := I;
      end
      else if LOther < 0 then LAnchored := True;
      if LSwap then
      begin
        Result[J].SourceIndex := I;
        Result[I].SourceIndex := J;
      end;
      LMain := Result[J].SourceIndex;
      LOther := Result[I].SourceIndex;
    end
    else
    begin
      { Without a shared resolution, follow the single note leading in.
        Flip only the connected pairs, leaving the player slots in order. }
      if (J = I) and not LAnchored and SharedPitch(I, LOther) then
      begin
        K := I + 1;
        while K < LChainEnd do
        begin
          LTemp := Result[K].SourceIndex;
          Result[K].SourceIndex := Result[K + 1].SourceIndex;
          Result[K + 1].SourceIndex := LTemp;
          Inc(K, 2);
        end;
      end;
      LOther := -1;
      if J = I then LMain := I else LMain := -1;
    end;
    I := J - 1;
  end;
end;

function CalibratedRoleGain(const ARoleIndex: Integer;
  const AKind: TPhysicalInstrumentKind): Double;
begin
  { Deterministic gain calibration per physical instrument class (preserves exact
    dynamic contrast without normalizing quiet drops upward!) }
  case AKind of
    pikElectricGuitarFuzz:
      if ARoleIndex = 2 then Result := 0.74 else Result := 0.82;
    pikElectricGuitarCrunch:
      if ARoleIndex = 1 then Result := 0.86 else Result := 0.76;
    pikElectricGuitarClean, pikHollowbodyJazzGuitar:
      Result := 1.02;
    pikElectricBassPicked:
      Result := 0.98;
    pikElectricBassFingered, pikElectricBassSlap:
      Result := 1.05;
    pikAcousticSteelGuitar, pikClassicalNylonGuitar, pikMandolin, pikBanjo,
    pikCharango, pikCuatro, pikAppalachianDulcimer, pikConcertHarp, pikKora:
      Result := 1.15;
    pikUprightBass, pikGuitarron:
      Result := 1.10;
    pikSitar, pikBiwa, pikShamisen, pikKoto, pikOud, pikBerimbau:
      Result := 1.25;
    pikSoloViolin, pikFolkFiddle, pikBowedViola, pikSoloCello, pikBowedContrabass:
      Result := 0.96;
    pikBowedEnsemble, pikPizzicatoEnsemble:
      Result := 1.22;
    pikGrandPiano, pikUprightPiano, pikHarpsichord, pikClavinet:
      Result := 1.05;
  else
    Result := 0.85;
  end;
end;

  { Universal closed-loop spectral-tilt alignment for Physical Strings:
    Measures the rendered physical stem's actual 3-band tilt (<480 Hz chest,
    480..2200 Hz mid, >2200 Hz presence/air) and applies smooth RMS-matched RBJ
    shelves + source-matched rolloff toward AAcoustic's continuous profile.
    Zero genre hardcoding: dark sources warm low-chest & tame nasal mids; bright
    sources open air & clarity; alignment=0 is exact bit-identical bypass. }
procedure ApplyAcousticSpectralTiltToStereoSamples(var ASamples: TPhysFloatSamples;
  const AFrameCount, ASampleRate, ARoleIndex: Integer;
  const AAcoustic: TAcousticProfile; const AAlignment01: Double);
type
  TSimpleBiquad = record
    B0, B1, B2, A1, A2: Double;
    Z1L, Z2L, Z1R, Z2R: Double;
  end;
  procedure InitIdentity(var Q: TSimpleBiquad);
  begin
    Q := Default(TSimpleBiquad);
    Q.B0 := 1.0;
  end;
  procedure MakeLowShelf(var Q: TSimpleBiquad; const AFreqHz, ADb, ARate: Double);
  var
    A, W0, C, S, Alpha, A0, Beta: Double;
  begin
    InitIdentity(Q);
    if Abs(ADb) < 0.05 then Exit;
    A := Power(10.0, ADb / 40.0);
    W0 := 2.0 * Pi * Max(40.0, Min(ARate * 0.40, AFreqHz)) / ToFloat64(ARate);
    C := Cos(W0); S := Sin(W0);
    Alpha := S / 2.0 * Sqrt(2.0);
    Beta := 2.0 * Sqrt(A) * Alpha;
    A0 := (A + 1.0) + (A - 1.0) * C + Beta;
    Q.B0 := (A * ((A + 1.0) - (A - 1.0) * C + Beta)) / A0;
    Q.B1 := (2.0 * A * ((A - 1.0) - (A + 1.0) * C)) / A0;
    Q.B2 := (A * ((A + 1.0) - (A - 1.0) * C - Beta)) / A0;
    Q.A1 := (-2.0 * ((A - 1.0) + (A + 1.0) * C)) / A0;
    Q.A2 := ((A + 1.0) + (A - 1.0) * C - Beta) / A0;
  end;
  procedure MakeHighShelf(var Q: TSimpleBiquad; const AFreqHz, ADb, ARate: Double);
  var
    A, W0, C, S, Alpha, A0, Beta: Double;
  begin
    InitIdentity(Q);
    if Abs(ADb) < 0.05 then Exit;
    A := Power(10.0, ADb / 40.0);
    W0 := 2.0 * Pi * Max(200.0, Min(ARate * 0.42, AFreqHz)) / ToFloat64(ARate);
    C := Cos(W0); S := Sin(W0);
    Alpha := S / 2.0 * Sqrt(2.0);
    Beta := 2.0 * Sqrt(A) * Alpha;
    A0 := (A + 1.0) - (A - 1.0) * C + Beta;
    Q.B0 := (A * ((A + 1.0) + (A - 1.0) * C + Beta)) / A0;
    Q.B1 := (-2.0 * A * ((A - 1.0) + (A + 1.0) * C)) / A0;
    Q.B2 := (A * ((A + 1.0) + (A - 1.0) * C - Beta)) / A0;
    Q.A1 := (2.0 * ((A - 1.0) - (A + 1.0) * C)) / A0;
    Q.A2 := ((A + 1.0) - (A - 1.0) * C - Beta) / A0;
  end;
  procedure MakePeaking(var Q: TSimpleBiquad; const AFreqHz, AQVal, ADb, ARate: Double);
  var
    A, W0, C, S, Alpha, A0: Double;
  begin
    InitIdentity(Q);
    if Abs(ADb) < 0.05 then Exit;
    A := Power(10.0, ADb / 40.0);
    W0 := 2.0 * Pi * Max(80.0, Min(ARate * 0.42, AFreqHz)) / ToFloat64(ARate);
    C := Cos(W0); S := Sin(W0);
    Alpha := S / (2.0 * Max(0.35, AQVal));
    A0 := 1.0 + Alpha / A;
    Q.B0 := (1.0 + Alpha * A) / A0;
    Q.B1 := (-2.0 * C) / A0;
    Q.B2 := (1.0 - Alpha * A) / A0;
    Q.A1 := (-2.0 * C) / A0;
    Q.A2 := (1.0 - Alpha / A) / A0;
  end;
  procedure StepBiq(var Q: TSimpleBiquad; var XL, XR: Double); inline;
  var
    YL, YR: Double;
  begin
    YL := Q.B0 * XL + Q.Z1L;
    Q.Z1L := Q.B1 * XL - Q.A1 * YL + Q.Z2L;
    Q.Z2L := Q.B2 * XL - Q.A2 * YL;
    YR := Q.B0 * XR + Q.Z1R;
    Q.Z1R := Q.B1 * XR - Q.A1 * YR + Q.Z2R;
    Q.Z2R := Q.B2 * XR - Q.A2 * YR;
    XL := YL;
    XR := YR;
  end;
var
  LAlign, LBright01, LCentHz, LCentNorm, LRollHz, LDark01, LSub01: Double;
  LAlphaLo, LAlphaHi, LLoState, LHiState, LMono, LLo, LMid, LHi: Double;
  ETot, ELo, EMid, EHi, LCurLoDb, LCurMidDb, LCurHiDb: Double;
  LTgtLoDb, LTgtMidDb, LTgtHiDb, LLowShelfDb, LMidBellDb, LHiShelfDb: Double;
  LRoleLoScale, LRoleMidScale, LRoleHiScale, LLpCutHz, LLpAlpha: Double;
  LLpL, LLpR, XL, XR, LPreSq, LPostSq, LRmsTrim, LPeak: Double;
  QLo, QMid, QHi: TSimpleBiquad;
  F: Integer;
begin
  LAlign := Max(0.0, Min(1.0, AAlignment01));
  if (not AAcoustic.Valid) or (LAlign <= 0.001) or (AFrameCount < 64) or (ASampleRate < 8000) then
    Exit;

  { 1) Measure rendered stem's actual 3-band spectral energy (<480 Hz, 480..2200 Hz, >2200 Hz) }
  LAlphaLo := Exp(-2.0 * Pi * 480.0 / ToFloat64(ASampleRate));
  LAlphaHi := Exp(-2.0 * Pi * 2200.0 / ToFloat64(ASampleRate));
  LLoState := 0.0; LHiState := 0.0;
  ETot := 0.0; ELo := 0.0; EMid := 0.0; EHi := 0.0;
  for F := 0 to AFrameCount - 1 do
  begin
    LMono := 0.5 * (ToFloat64(ASamples[F * 2]) + ToFloat64(ASamples[F * 2 + 1]));
    LLoState := LAlphaLo * LLoState + (1.0 - LAlphaLo) * LMono;
    LHiState := LAlphaHi * LHiState + (1.0 - LAlphaHi) * LMono;
    LLo := LLoState;
    LMid := LHiState - LLoState;
    LHi := LMono - LHiState;
    ETot := ETot + LMono * LMono;
    ELo := ELo + LLo * LLo;
    EMid := EMid + LMid * LMid;
    EHi := EHi + LHi * LHi;
  end;
  if ETot <= 1E-10 then Exit;
  LPreSq := ETot;

  LCurLoDb  := 10.0 * Log10(Max(1E-12, ELo / ETot));
  LCurMidDb := 10.0 * Log10(Max(1E-12, EMid / ETot));
  LCurHiDb  := 10.0 * Log10(Max(1E-12, EHi / ETot));

  { 2) Derive continuous target band shares purely from source acoustic profile }
  LBright01 := Max(0.0, Min(1.0, AAcoustic.Brightness01));
  LSub01 := Max(0.0, Min(1.0, AAcoustic.SubWeight01));
  LCentHz := AAcoustic.SpectralCentroidHz;
  if LCentHz <= 50.0 then LCentHz := 1400.0;
  LCentNorm := Max(0.0, Min(1.0, (Ln(Max(350.0, Min(5600.0, LCentHz))) - Ln(550.0)) / (Ln(3800.0) - Ln(550.0))));
  LDark01 := Max(0.0, Min(1.0, 1.0 - (0.55 * LBright01 + 0.45 * LCentNorm)));
  LRollHz := AAcoustic.Rolloff85Hz;
  if LRollHz <= 300.0 then LRollHz := 3200.0 + 7000.0 * LBright01;

  case ARoleIndex of
    0: { Bass: anchor low chest & tame upper mid buzz }
      begin
        LTgtLoDb  := -1.2 - 1.4 * (1.0 - LDark01) + 0.6 * (LSub01 - 0.4);
        LTgtMidDb := -11.0 + 3.5 * LBright01;
        LTgtHiDb  := -22.0 + 6.0 * LBright01;
        LRoleLoScale := 0.85; LRoleMidScale := 0.85; LRoleHiScale := 0.90;
      end;
    1: { Harmony/Chords: carry the full warm chest tilt of the source recording! }
      begin
        LTgtLoDb  := -2.0 - 4.2 * (1.0 - LDark01);
        LTgtMidDb := -10.0 + 4.8 * (1.0 - LDark01);
        LTgtHiDb  := -17.5 + 12.2 * (1.0 - LDark01);
        LRoleLoScale := 1.00; LRoleMidScale := 1.00; LRoleHiScale := 1.00;
      end;
  else { Lead: preserve singing mid clarity while still matching source warmth/darkness! }
      begin
        LTgtLoDb  := -4.0 - 3.4 * (1.0 - LDark01);
        LTgtMidDb := -6.2 + 3.0 * (1.0 - LDark01);
        LTgtHiDb  := -15.5 + 10.5 * (1.0 - LDark01);
        LRoleLoScale := 0.68; LRoleMidScale := 0.62; LRoleHiScale := 0.72;
      end;
  end;

  { Closed-loop proportional correction scaled by LAlign }
  LLowShelfDb := Max(-4.2, Min(6.0, (LTgtLoDb  - LCurLoDb)  * 0.85 * LRoleLoScale)) * LAlign;
  LMidBellDb  := Max(-5.0, Min(3.5, (LTgtMidDb - LCurMidDb) * 0.78 * LRoleMidScale)) * LAlign;
  LHiShelfDb  := Max(-7.5, Min(5.5, (LTgtHiDb  - LCurHiDb)  * 0.90 * LRoleHiScale)) * LAlign;

  { Smooth source-matched upper rolloff when source Rolloff85Hz is dark (<5.4 kHz) }
  LLpCutHz := 0.0;
  LLpAlpha := 0.0;
  if (LRollHz < 5400.0) and (LAlign > 0.05) then
  begin
    LLpCutHz := Max(2200.0, Min(ToFloat64(ASampleRate) * 0.38,
      LRollHz * (0.90 + 0.40 * (1.0 - LAlign) + IfThen(ARoleIndex = 2, 0.22, 0.0))));
    LLpAlpha := Exp(-2.0 * Pi * LLpCutHz / ToFloat64(ASampleRate));
  end;

  if (Abs(LLowShelfDb) < 0.08) and (Abs(LMidBellDb) < 0.08) and
     (Abs(LHiShelfDb) < 0.08) and (LLpCutHz <= 0.0) then
    Exit;

  MakeLowShelf(QLo, 320.0, LLowShelfDb, ASampleRate);
  MakePeaking(QMid, 1080.0, 0.75, LMidBellDb, ASampleRate);
  MakeHighShelf(QHi, 1800.0, LHiShelfDb, ASampleRate);

  LLpL := 0.0; LLpR := 0.0;
  LPostSq := 0.0;
  LPeak := 0.0;
  for F := 0 to AFrameCount - 1 do
  begin
    XL := ToFloat64(ASamples[F * 2]);
    XR := ToFloat64(ASamples[F * 2 + 1]);
    StepBiq(QLo, XL, XR);
    StepBiq(QMid, XL, XR);
    StepBiq(QHi, XL, XR);
    if LLpCutHz > 0.0 then
    begin
      LLpL := LLpAlpha * LLpL + (1.0 - LLpAlpha) * XL;
      LLpR := LLpAlpha * LLpR + (1.0 - LLpAlpha) * XR;
      XL := LLpL;
      XR := LLpR;
    end;
    ASamples[F * 2]     := ToFloat32(XL);
    ASamples[F * 2 + 1] := ToFloat32(XR);
    LMono := 0.5 * (XL + XR);
    LPostSq := LPostSq + LMono * LMono;
    if Abs(XL) > LPeak then LPeak := Abs(XL);
    if Abs(XR) > LPeak then LPeak := Abs(XR);
  end;

  { Preserve original RMS cleanly (bounded trim, never clip!) }
  if LPostSq > 1E-10 then
  begin
    LRmsTrim := Max(0.65, Min(1.45, Sqrt(LPreSq / LPostSq)));
    if (LPeak * LRmsTrim) > 0.94 then
      LRmsTrim := 0.94 / Max(1E-6, LPeak);
    if Abs(LRmsTrim - 1.0) > 0.005 then
      for F := 0 to AFrameCount * 2 - 1 do
        ASamples[F] := ToFloat32(ToFloat64(ASamples[F]) * LRmsTrim);
  end;
end;

type
  { One follower per physical player, after the cabinet. A positive
    center belongs to the midpoint of a measured third of the note. }
  TToneFollower = record
    G, Wet, Smoothing, Depth: Double;
    BandL, LowL, BandR, LowR: Double;
    Power, Color, Drive, PreviousL, PreviousR: Double;
    InverseSpan, CenterOffsetHz: Double;
    StartFrame, NextFrame: Int64;
    ToneHz: TMusicToneCurve;
    NextHold: Integer;
  end;

function ToneOffsetHz(const ACurve: TMusicToneCurve; const AMidi: Integer): Double;
var
  I, Lowest: Integer;
begin
  { A transposed lead can be higher than the center of the original
    partials. Translate this segment just enough to reach the played
    fundamental. Keep differences in Hz, gaps and the original evidence. }
  Lowest := 0;
  for I := 0 to High(ACurve) do
    if (ACurve[I] > 0) and ((Lowest = 0) or (ACurve[I] < Lowest)) then
      Lowest := ACurve[I];
  Result := 0;
  if Lowest > 0 then Result := Max(0.0, MidiNoteToHz(AMidi) - Lowest);
end;

procedure FollowAttackTone(var AState: TToneFollower; const ANote: TMusicalNoteRequest;
  const AFrame, ARate: Integer; var ALeft, ARight: Double);
const
  Damping = 0.46; { reciprocal Q }
var
  LG, LA, LWet, LTargetWet, LPos, LHz, LEdge, LAge, LLevel: Double;

  procedure Filter(var X, ABand, ALow, APrevious: Double);
  var
    V1, V2, LBand, LHigh, LChange, LSignal, U, LDriven: Double;
  begin
    { The wider band follows the center of a group of partials. Keep
      the high pass for the pick transient only. A permanent high shelf
      masks downward movement on sustained notes. }
    V1 := (ABand + LG * (X - ALow)) * LA;
    V2 := ALow + LG * V1;
    ABand := 2.0 * V1 - ABand;
    ALow := 2.0 * V2 - ALow;
    LBand := Damping * V1;
    LHigh := X - V2 - LBand;
    LChange := 1.54 * LBand + 0.74 * (LEdge * LHigh - X);
    if AState.Color > 0 then
    begin
      { A driven resonance also excites higher partials. Use the actual
        pedal setting and the local stereo level so the changing band
        retains its edge without lifting the floor between notes.
        First-order antiderivative antialiasing for u / sqrt(1 + u^2).
        Rationalizing the divided difference also handles equal samples. }
      LSignal := X + LChange;
      U := AState.Drive * LSignal / LLevel;
      LDriven := (U + APrevious) / (Sqrt(1 + Sqr(U)) + Sqrt(1 + Sqr(APrevious)));
      APrevious := U;
      LChange := LChange + AState.Color * (1.25 * LLevel * LDriven - LSignal);
    end;
    X := X + LWet * LChange;
  end;

begin
  LLevel := 1;
  if AState.Color > 0 then
  begin
    AState.Power := AState.Power + AState.Smoothing *
      (0.5 * (Sqr(ALeft) + Sqr(ARight)) - AState.Power);
    LLevel := Sqrt(Max(1E-10, AState.Power));
  end;
  LTargetWet := 0;
  LEdge := 0;
  if AFrame < ANote.EndFrame then
  begin
    if AFrame >= AState.NextFrame then
    begin
      { Retain the filter state across a hold, but let each measured
        segment traverse its own three centers at the performed time. }
      if AState.NextHold < 0 then
      begin
        AState.StartFrame := ANote.StartFrame;
        AState.ToneHz := ANote.ToneHz;
      end
      else
      begin
        AState.StartFrame := ANote.HeldTones[AState.NextHold].StartFrame;
        AState.ToneHz := ANote.HeldTones[AState.NextHold].ToneHz;
      end;
      AState.CenterOffsetHz := ToneOffsetHz(AState.ToneHz, ANote.MidiNote);
      Inc(AState.NextHold);
      AState.NextFrame := ANote.EndFrame;
      if AState.NextHold < Length(ANote.HeldTones) then
        AState.NextFrame := Min(AState.NextFrame, ANote.HeldTones[AState.NextHold].StartFrame);
      AState.InverseSpan := 1.0 / Max(Int64(1), AState.NextFrame - AState.StartFrame);
    end;
    LPos := (AFrame - AState.StartFrame) * AState.InverseSpan;
    LHz := MusicToneCenter(AState.ToneHz, LPos);
    if LHz > 0 then
    begin
      LG := Pi * Min(0.40, (LHz + AState.CenterOffsetHz) / ARate);
      {$IFDEF PAS2JS}
      LG := Sin(LG) / Cos(LG); { No Tan in the portable Math unit. }
      {$ELSE}
      LG := Tan(LG);
      {$ENDIF}
      if AState.Wet = 0 then AState.G := LG
      else AState.G := AState.G + (LG - AState.G) * AState.Smoothing;
      LTargetWet := AState.Depth;
      { Ease in over 2 ms to avoid a gain step at a repeated attack.
        Do not impose a new pick on a requested legato connection. }
      if (AState.NextHold = 0) and not ANote.JoinPrevious and (ANote.ToneHz[0] <> 0) then
      begin
        LAge := (AFrame - ANote.StartFrame) / ARate;
        LEdge := Min(1.0, LAge / 0.002) * Exp(-LAge / 0.016);
      end;
    end;
  end;
  if (LTargetWet = 0) and (AState.Wet < 0.000001) then
  begin
    if AState.Wet > 0 then
    begin
      AState.Wet := 0;
      AState.PreviousL := 0;
      AState.PreviousR := 0;
      AState.BandL := 0;
      AState.BandR := 0;
      AState.LowL := 0;
      AState.LowR := 0;
    end;
    Exit;
  end;
  AState.Wet := AState.Wet + (LTargetWet - AState.Wet) * AState.Smoothing;
  LG := AState.G;
  LWet := AState.Wet;
  LA := 1.0 / (1.0 + LG * (LG + Damping));
  Filter(ALeft, AState.BandL, AState.LowL, AState.PreviousL);
  Filter(ARight, AState.BandR, AState.LowR, AState.PreviousR);
end;

procedure RenderPhysicalRoleStem(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResult: TPhysicalRoleRenderResult;
  const ACheck: TPhysicalRenderCheck
  {$IFNDEF PAS2JS}; const AProgressFrames: PInt64{$ENDIF};
  const AExpressionVersion: Integer);
type
  TInstBucket = record
    InstId: String;
    Kind: TPhysicalInstrumentKind;
    Partner: Boolean;
    Notes: TMusicalNoteRequests;
    Count: Integer;
    FirstFrame: Int64;
    LastFrame: Int64;
  end;
var
  LBuckets: array of TInstBucket;
  LBucketCount, I, B, LFound, LFrameCount, F, LEndF: Integer;
  LKind: TPhysicalInstrumentKind;
  LProf: TPhysicalRigProfile;
  LSec: TStringSectionEnsemble;
  LL, LR, LGain, LSumSq, LPeak, LMono, LPan, LPanL, LPanR: Double;
  LStrikesPerSecond: Double;
  LNextAttack, LChordEnd, LToneNote, LPoint: Integer;
  LPitchDepth: Double;
  LFollower: TToneFollower;
  LHasMotion: Boolean;
  LVelocity, LTrim, LTargetTrim, LSmoothing: Double;
  LDriven, LPartner: Boolean;
  LInstId: String;
  LAnyAmpEnabled: Boolean;
  LRoutes: TPhysicalLeadRoutes;
  LNoteIndex: Integer;
begin
  AResult := Default(TPhysicalRoleRenderResult);
  AResult.RoleIndex := ALedger.RoleIndex;
  if (not ALedger.HasPhysicalNotes) or (ALedger.Count <= 0) or (ATotalFrames <= 0) then
    Exit;

  LFrameCount := Integer(Min(Int64(High(Integer) div 2), ATotalFrames));
  SetLength(AResult.Samples, LFrameCount * 2);
  for I := 0 to High(AResult.Samples) do
    AResult.Samples[I] := 0.0;

  { Partition ledger notes by physical instrument ID (supports Graph 2 dynamic
    instrument switches mid-song without ever clicking or cutting ringing tails!) }
  LBuckets := nil;
  LBucketCount := 0;
  LRoutes := PlanPhysicalLeadVoices(ALedger, ASampleRate);
  for I := 0 to ALedger.Count - 1 do
  begin
    LNoteIndex := I;
    LPartner := False;
    if Length(LRoutes) > 0 then
    begin
      LNoteIndex := LRoutes[I].SourceIndex;
      LPartner := LRoutes[I].Partner;
    end;
    LInstId := ALedger.Notes[LNoteIndex].InstrumentId;
    if LInstId = '' then LInstId := ALedger.DefaultInstrumentId;
    if not TryMapRecipeIdToPhysicalKind(LInstId, LKind) then Continue;

    LFound := -1;
    for B := 0 to LBucketCount - 1 do
      if (LBuckets[B].InstId = LInstId) and (LBuckets[B].Partner = LPartner) then
      begin
        LFound := B;
        Break;
      end;
    if LFound < 0 then
    begin
      LFound := LBucketCount;
      Inc(LBucketCount);
      SetLength(LBuckets, LBucketCount);
      LBuckets[LFound] := Default(TInstBucket);
      LBuckets[LFound].InstId := LInstId;
      LBuckets[LFound].Kind := LKind;
      LBuckets[LFound].Partner := LPartner;
      LBuckets[LFound].FirstFrame := ALedger.Notes[LNoteIndex].Request.StartFrame;
      LBuckets[LFound].LastFrame := ALedger.Notes[LNoteIndex].Request.EndFrame;
    end;

    if LBuckets[LFound].Count >= Length(LBuckets[LFound].Notes) then
      SetLength(LBuckets[LFound].Notes, Max(32, Length(LBuckets[LFound].Notes) * 2));
    LBuckets[LFound].Notes[LBuckets[LFound].Count] := ALedger.Notes[LNoteIndex].Request;
    { A separate amp must not turn a partner's last note into a phrase
      ending while the primary line continues. Keep the input ledger intact. }
    if LPartner and (ALedger.Notes[LNoteIndex].Request.StartFrame <
      ALedger.Notes[ALedger.Count - 1].Request.StartFrame) then
      LBuckets[LFound].Notes[LBuckets[LFound].Count].RoleContinues := True;
    Inc(LBuckets[LFound].Count);
    if ALedger.Notes[LNoteIndex].Request.StartFrame < LBuckets[LFound].FirstFrame then
      LBuckets[LFound].FirstFrame := ALedger.Notes[LNoteIndex].Request.StartFrame;
    if ALedger.Notes[LNoteIndex].Request.EndFrame > LBuckets[LFound].LastFrame then
      LBuckets[LFound].LastFrame := ALedger.Notes[LNoteIndex].Request.EndFrame;
  end;

  if LBucketCount = 0 then Exit;

  { Subtle stereo stage placement for Harmony vs Lead while Bass anchors center }
  case ALedger.RoleIndex of
    0: LPan :=  0.00;
    1: LPan := -0.18;
  else LPan :=  0.22;
  end;
  LPanL := Cos((LPan + 1.0) * Pi * 0.25) * 1.41421356;
  LPanR := Sin((LPan + 1.0) * Pi * 0.25) * 1.41421356;

  SetLength(AResult.Players, LBucketCount);
  AResult.Summary := '';
  LAnyAmpEnabled := False;
  for B := 0 to LBucketCount - 1 do
  begin
    SetLength(LBuckets[B].Notes, LBuckets[B].Count);
    { Apply to the player's copy after routing. The score, original attack
      ledger and held segments stay intact across repeated auditions. }
    if (ALedger.RoleIndex = 2) and ALedger.ToneRig.Enabled and
       (ALedger.ToneRig.AttackDynamics < 1) then
      for I := 0 to LBuckets[B].Count - 1 do
        with LBuckets[B].Notes[I] do
        begin
          Velocity01 := MusicalAttackVelocity(Velocity01 * 127.0,
            ALedger.ToneRig.AttackDynamics) / 127.0;
          Expressive01 := Max(0.0, Min(1.0, (Velocity01 - 0.52) / 0.48));
        end;
    LPitchDepth := 1;
    if ALedger.ToneRig.Enabled then
      LPitchDepth := Max(0.0, Min(1.0, ALedger.ToneRig.PitchMotion));
    if LPitchDepth < 1 then
      for I := 0 to LBuckets[B].Count - 1 do
        for LPoint := 0 to High(TMusicPitchCurve) do
          with LBuckets[B].Notes[I] do
            PitchCents[LPoint] := Round(PitchCents[LPoint] * LPitchDepth);
    LProf := DefaultPhysicalRigProfile(LBuckets[B].Kind, AQuality);
    { On a moving piano bass line the next hammer can strike before the
      previous string has decayed. Let the recorded note ends bring the
      dampers back down. Slower phrases retain the natural pedal ring. }
    if (ALedger.RoleIndex = 0) and LProf.Hammer.SustainPedal and
       (LBuckets[B].Count >= 3) then
    begin
      LStrikesPerSecond := ToFloat64(ASampleRate) * LBuckets[B].Count /
        Max(Int64(1), LBuckets[B].LastFrame - LBuckets[B].FirstFrame);
      if LStrikesPerSecond > 3 then
        LProf.Hammer.SustainPedal := False;
      { Keep the resonant soundboard out of saturation before the rig
        clips its output. Trim only the faster runs of low strikes. }
      LProf.OutputTrimGain := LProf.OutputTrimGain /
        (1.0 + 1.5 * Max(0.0, Min(3.0, LStrikesPerSecond - 2.0)));
    end;
    if AAcoustic.Valid then
      AdaptPhysicalRigProfile(LProf,
        AAcoustic.Brightness01, AAcoustic.GuitarFuzz01, AAcoustic.Grit01,
        AAcoustic.SubWeight01, 1.0 - AAcoustic.AttackSoftness01, AAcoustic.SpaceTail01,
        AAcoustic.MidStereoWidth01, AAcoustic.DynamicRange01);
    if IsRoleToneRigActive(ALedger.ToneRig) then
      ApplyToneRigToPhysicalProfile(LProf, ALedger.ToneRig);
    if LProf.Amp.Enabled then
      LAnyAmpEnabled := True;
    if LBuckets[B].Kind = pikSitar then
      TuneSympatheticStringsToTonic(LProf, ATonicPitchClass, False);

    AResult.Players[B].InstrumentId := LBuckets[B].InstId;
    AResult.Players[B].NoteCount := LBuckets[B].Count;
    AResult.Players[B].Partner := LBuckets[B].Partner;
    AResult.Players[B].Amplified := LProf.Pickup.Enabled and LProf.Amp.Enabled;
    AResult.Players[B].InputGainDb := LProf.Amp.InputGainDb;
    AResult.Players[B].DirectLowMix := PhysicalDirectLowMix(LProf);
    LGain := CalibratedRoleGain(ALedger.RoleIndex, LBuckets[B].Kind);
    { The three-stage preamp clips even light picks. Preserve the requested
      dynamics at the cabinet output as well as in the string excitation.
      One fader per strum, with a 5 ms time constant between attacks. }
    LDriven := LProf.Amp.Enabled and (LProf.Amp.PreampStages >= 3);
    LNextAttack := 0;
    LToneNote := -1;
    LFollower := Default(TToneFollower);
    LFollower.Depth := 1.0;
    LFollower.Color := Min(0.65, 1.8 * LProf.Amp.FuzzPedalAmount);
    LFollower.Drive := 1.0 + 4.0 * LProf.Amp.FuzzPedalAmount;
    if ALedger.ToneRig.Enabled then
      LFollower.Depth := Max(0.0, Min(1.0, ALedger.ToneRig.ToneMotion));
    LFollower.Smoothing := 1.0 - Exp(-1.0 / (0.012 * ASampleRate));
    LHasMotion := False;
    if (ALedger.RoleIndex = 2) and AResult.Players[B].Amplified and (LFollower.Depth > 0) then
      for I := 0 to LBuckets[B].Count - 1 do
        if HasMusicTone(LBuckets[B].Notes[I].ToneHz) or
           (Length(LBuckets[B].Notes[I].HeldTones) > 0) then
        begin
          LHasMotion := True;
          Break;
        end;
    LTargetTrim := 1.0;
    LTrim := 1.0;
    LSmoothing := 1.0 - Exp(-1.0 / (0.005 * ASampleRate));
    if AResult.Summary <> '' then AResult.Summary := AResult.Summary + ', ';
    if LBuckets[B].Partner then AResult.Summary := AResult.Summary + 'paired ';
    AResult.Summary := AResult.Summary + LBuckets[B].InstId +
      '(' + IntToStr(LBuckets[B].Count) + ')';

    if LProf.DoubleTrack > 0 then
      AResult.Summary := AResult.Summary + ' double ' + IntToStr(Round(LProf.DoubleTrack * 100)) +
        '% spread ' + IntToStr(Round(LProf.SectionSpread * 100)) + '%';

    LProf.PickClock := ALedger.PickClock;
    LSec := TStringSectionEnsemble.Create(LProf, ASampleRate,
      ASeed xor Cardinal(ALedger.RoleIndex * 7919 + B * 104729), AExpressionVersion);
    try
      Inc(AResult.RigCount, LSec.PlayerCount);
      LSec.PlanAndScheduleNotes(LBuckets[B].Notes);
      { Render cleanly through last note + 2.5s natural acoustic/cabinet tail }
      LEndF := Min(LFrameCount, Integer(LBuckets[B].LastFrame + Int64(ASampleRate) * 3));
      for F := 0 to LEndF - 1 do
      begin
        if ((F and 4095) = 0) then
        begin
          if Assigned(ACheck) then
            ACheck;
          {$IFNDEF PAS2JS}
          if AProgressFrames <> nil then
            AProgressFrames^ := (Int64(B) * Int64(LFrameCount) + Int64(F)) div Int64(Max(1, LBucketCount));
          {$ENDIF}
        end;
        LSec.ReadFrame(LL, LR);
        if LDriven or LHasMotion then
        begin
          while (LNextAttack < LBuckets[B].Count) and
                (LBuckets[B].Notes[LNextAttack].StartFrame <= F) do
          begin
            LChordEnd := FrettedChordEnd(LBuckets[B].Notes, LNextAttack, ASampleRate);
            LToneNote := LNextAttack;
            LFollower.NextHold := -1;
            LFollower.NextFrame := LBuckets[B].Notes[LToneNote].StartFrame;
            LVelocity := 0.0;
            for I := LNextAttack to LChordEnd do
              LVelocity := Max(LVelocity, LBuckets[B].Notes[I].Velocity01);
            { Calibrate unity at velocity 80/127 and bound the extra headroom. }
            LTargetTrim := Min(1.25, Max(0.08, LVelocity) * (127.0 / 80.0));
            if LNextAttack = 0 then LTrim := LTargetTrim;
            LNextAttack := LChordEnd + 1;
          end;
          if LDriven then
          begin
            LTrim := LTrim + (LTargetTrim - LTrim) * LSmoothing;
            LL := LL * LTrim;
            LR := LR * LTrim;
          end;
          if LHasMotion and (LToneNote >= 0) then
            FollowAttackTone(LFollower, LBuckets[B].Notes[LToneNote], F, ASampleRate, LL, LR);
        end;
        if ALedger.RoleIndex = 0 then
        begin
          { Keep physical bass tight & phase-coherent in stereo center }
          LMono := 0.5 * (LL + LR);
          LL := LMono + 0.18 * (LL - LR);
          LR := LMono - 0.18 * (LL - LR);
        end
        else
        begin
          if LBuckets[B].Partner then
          begin
            LL := LL * LPanR;
            LR := LR * LPanL;
          end
          else
          begin
            LL := LL * LPanL;
            LR := LR * LPanR;
          end;
        end;
        AResult.Samples[F * 2]     := AResult.Samples[F * 2]     + ToFloat32(LL * LGain);
        AResult.Samples[F * 2 + 1] := AResult.Samples[F * 2 + 1] + ToFloat32(LR * LGain);
      end;
    finally
      LSec.Free;
    end;
    Inc(AResult.NoteCount, LBuckets[B].Count);
  end;

  { Apply post-amp pedalboard stompbox chain (Modulation, Tape Echo, Bloom Reverb,
    Compression, Tape Warmth, Stereo Width — and Drive/EQ if acoustic non-amp rig). }
  if IsRoleToneRigActive(ALedger.ToneRig) then
    ApplyToneRigPostChainToStereoSamples(AResult.Samples, LFrameCount, ASampleRate,
      ALedger.ToneRig, LAnyAmpEnabled);

  { Apply universal source-profile spectral-tilt alignment when Adaptive Timbre is active! }
  if (ALedger.AdaptiveAlignment01 > 0.001) and AAcoustic.Valid then
    ApplyAcousticSpectralTiltToStereoSamples(AResult.Samples, LFrameCount, ASampleRate,
      ALedger.RoleIndex, AAcoustic, ALedger.AdaptiveAlignment01);

  { Measure final stem RMS & Peak }
  LSumSq := 0.0;
  LPeak := 0.0;
  for F := 0 to LFrameCount - 1 do
  begin
    LL := AResult.Samples[F * 2];
    LR := AResult.Samples[F * 2 + 1];
    LMono := 0.5 * (LL + LR);
    LSumSq := LSumSq + LMono * LMono;
    if Abs(LL) > LPeak then LPeak := Abs(LL);
    if Abs(LR) > LPeak then LPeak := Abs(LR);
  end;
  AResult.RmsLevel := Sqrt(LSumSq / ToFloat64(Max(1, LFrameCount)));
  AResult.PeakLevel := LPeak;
  AResult.Active := True;
  {$IFNDEF PAS2JS}
  if AProgressFrames <> nil then
    AProgressFrames^ := LFrameCount;
  {$ENDIF}
end;

{$IFNDEF PAS2JS}
type
  TPhysicalRoleWorkerThread = class(TThread)
  private
    FLedger: TPhysicalRoleLedger;
    FSampleRate: Integer;
    FTotalFrames: Int64;
    FQuality: TPhysicalQualityTier;
    FAcoustic: TAcousticProfile;
    FTonic: Integer;
    FSeed: Cardinal;
    FExpressionVersion: Integer;
    FResult: TPhysicalRoleRenderResult;
    FErrorMessage: String;
    FDone: Boolean;
    FFramesDone: Int64;
    procedure CheckTerminated;
  protected
    procedure Execute; override;
  public
    constructor CreateWorker(const ALedger: TPhysicalRoleLedger;
      const ASampleRate: Integer; const ATotalFrames: Int64;
      const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
      const ATonic: Integer; const ASeed: Cardinal;
      const AExpressionVersion: Integer = 1);
    property RenderResult: TPhysicalRoleRenderResult read FResult;
    property ErrorMessage: String read FErrorMessage;
    property Done: Boolean read FDone;
    property FramesDone: Int64 read FFramesDone;
  end;

constructor TPhysicalRoleWorkerThread.CreateWorker(
  const ALedger: TPhysicalRoleLedger; const ASampleRate: Integer;
  const ATotalFrames: Int64; const AQuality: TPhysicalQualityTier;
  const AAcoustic: TAcousticProfile; const ATonic: Integer;
  const ASeed: Cardinal; const AExpressionVersion: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FLedger := ALedger;
  FLedger.Notes := Copy(ALedger.Notes, 0, ALedger.Count);
  FSampleRate := ASampleRate;
  FTotalFrames := ATotalFrames;
  FQuality := AQuality;
  FAcoustic := AAcoustic;
  FTonic := ATonic;
  FSeed := ASeed;
  FExpressionVersion := AExpressionVersion;
  FErrorMessage := '';
  FDone := False;
  FFramesDone := 0;
end;

procedure TPhysicalRoleWorkerThread.CheckTerminated;
begin
  if Terminated then
    raise EAbort.Create('Physical string render cancelled');
end;

procedure TPhysicalRoleWorkerThread.Execute;
begin
  try
    try
      RenderPhysicalRoleStem(FLedger, FSampleRate, FTotalFrames, FQuality,
        FAcoustic, FTonic, FSeed, FResult, CheckTerminated, @FFramesDone, FExpressionVersion);
    except
      on E: EAbort do
        FErrorMessage := 'cancelled';
      on E: Exception do
        FErrorMessage := E.ClassName + ': ' + E.Message;
    end;
  finally
    FDone := True;
  end;
end;
{$ENDIF}

procedure RenderPhysicalRoleStemsParallel(const ALedgers: TPhysicalRoleLedgers;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResults: TPhysicalRoleRenderResults;
  const ACheck: TPhysicalRenderCheck;
  const AProgress: TWorkProgressCallback;
  const AExpressionVersion: Integer
  {$IFNDEF PAS2JS}; const ACallerWork: TPhysicalRenderWork{$ENDIF});
var
  I, LActiveCount: Integer;
  LTotalWorkFrames: Int64;
{$IFDEF PAS2JS}
  LDoneCount: Integer;
{$ELSE}
  LThreads: array[0..2] of TPhysicalRoleWorkerThread;
  LErr: String;
  LAllDone: Boolean;
  LSumFrames, LLastReportedFrames, LRoleDone: Int64;
{$ENDIF}
begin
  LActiveCount := 0;
  for I := 0 to 2 do
  begin
    AResults[I] := Default(TPhysicalRoleRenderResult);
    AResults[I].RoleIndex := I;
    if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
      Inc(LActiveCount);
  end;
  if LActiveCount = 0 then
  begin
    {$IFNDEF PAS2JS}
    if Assigned(ACallerWork) then ACallerWork;
    {$ENDIF}
    Exit;
  end;

  LTotalWorkFrames := Int64(LActiveCount) * Max(Int64(1), ATotalFrames);

{$IFDEF PAS2JS}
  ReportWork(AProgress, 'instrumental_physical_strings', wuFrames, 0, LTotalWorkFrames);
  LDoneCount := 0;
  for I := 0 to 2 do
  begin
    if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
    begin
      RenderPhysicalRoleStem(ALedgers[I], ASampleRate, ATotalFrames, AQuality,
        AAcoustic, ATonicPitchClass, ASeed, AResults[I], ACheck, AExpressionVersion);
      Inc(LDoneCount);
      ReportWork(AProgress, 'instrumental_physical_strings', wuFrames,
        Int64(LDoneCount) * Max(Int64(1), ATotalFrames), LTotalWorkFrames);
    end;
  end;
{$ELSE}
  for I := 0 to 2 do LThreads[I] := nil;
  try
    for I := 0 to 2 do
    begin
      if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
      begin
        LThreads[I] := TPhysicalRoleWorkerThread.CreateWorker(
          ALedgers[I], ASampleRate, ATotalFrames, AQuality,
          AAcoustic, ATonicPitchClass, ASeed, AExpressionVersion);
        LThreads[I].Start;
      end;
    end;

    if Assigned(ACallerWork) then ACallerWork;
    ReportWork(AProgress, 'instrumental_physical_strings', wuFrames, 0, LTotalWorkFrames);
    LLastReportedFrames := 0;
    repeat
      LSumFrames := 0;
      LAllDone := True;
      for I := 0 to 2 do
      begin
        if LThreads[I] <> nil then
        begin
          if LThreads[I].Done then
            Inc(LSumFrames, Max(Int64(1), ATotalFrames))
          else
          begin
            LAllDone := False;
            LRoleDone := LThreads[I].FramesDone;
            if LRoleDone < 0 then LRoleDone := 0
            else if LRoleDone > ATotalFrames then LRoleDone := ATotalFrames;
            Inc(LSumFrames, LRoleDone);
          end;
        end;
      end;
      if LSumFrames > LTotalWorkFrames then LSumFrames := LTotalWorkFrames;
      if (LSumFrames <> LLastReportedFrames) or LAllDone then
      begin
        ReportWork(AProgress, 'instrumental_physical_strings', wuFrames,
          LSumFrames, LTotalWorkFrames);
        LLastReportedFrames := LSumFrames;
      end;
      if not LAllDone then
      begin
        if Assigned(ACheck) then ACheck;
        Sleep(50);
      end;
    until LAllDone;

    LErr := '';
    for I := 0 to 2 do
    begin
      if LThreads[I] <> nil then
      begin
        LThreads[I].WaitFor;
        if (LErr = '') and (LThreads[I].ErrorMessage <> '') then
          LErr := LThreads[I].ErrorMessage;
        AResults[I] := LThreads[I].RenderResult;
      end;
    end;
    if LErr <> '' then
      raise EAudio.Create('Physical string rig render failed: ' + LErr);
  finally
    for I := 0 to 2 do
      if LThreads[I] <> nil then
      begin
        LThreads[I].Terminate;
        LThreads[I].WaitFor;
        LThreads[I].Free;
      end;
  end;
{$ENDIF}
end;

end.
