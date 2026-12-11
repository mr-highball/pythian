(*
MIT License

Copyright (c) 2026 mr-highball

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*)
unit pythian.phys.render;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.acoustic.profile,
  pythian.progress,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.tone.rig;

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
    AdaptiveAlignment01: Double; { 0..1 universal source-profile spectral tilt alignment }
  end;
  TPhysicalRoleLedgers = array[0..2] of TPhysicalRoleLedger;

  TPhysicalRoleRenderResult = record
    RoleIndex: Integer;
    Active: Boolean;
    Samples: TPhysFloatSamples; { Interleaved stereo float32 [L0, R0, L1, R1, ...] }
    NoteCount: Integer;
    RigCount: Integer;
    PeakLevel: Double;
    RmsLevel: Double;
    Summary: String;
  end;
  TPhysicalRoleRenderResults = array[0..2] of TPhysicalRoleRenderResult;

  TPhysicalRenderCheck = procedure of object;

procedure InitPhysicalRoleLedgers(var ALedgers: TPhysicalRoleLedgers);
procedure AppendPhysicalLedgerNote(var ALedger: TPhysicalRoleLedger;
  const ANote: TMusicalNoteRequest; const AInstrumentId: String);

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
  {$IFNDEF PAS2JS}; const AProgressFrames: PInt64 = nil{$ENDIF});

{ Renders all active physical roles (0=Bass, 1=Harmony, 2=Lead) concurrently on
  dedicated native threads (sequential fallback under pas2js) with 100% bit-exact
  determinism! }
procedure RenderPhysicalRoleStemsParallel(const ALedgers: TPhysicalRoleLedgers;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResults: TPhysicalRoleRenderResults;
  const ACheck: TPhysicalRenderCheck = nil;
  const AProgress: TWorkProgressCallback = nil);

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
    W0 := 2.0 * Pi * Max(40.0, Min(ARate * 0.40, AFreqHz)) / Double(ARate);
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
    W0 := 2.0 * Pi * Max(200.0, Min(ARate * 0.42, AFreqHz)) / Double(ARate);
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
    W0 := 2.0 * Pi * Max(80.0, Min(ARate * 0.42, AFreqHz)) / Double(ARate);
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
  LAlphaLo := Exp(-2.0 * Pi * 480.0 / Double(ASampleRate));
  LAlphaHi := Exp(-2.0 * Pi * 2200.0 / Double(ASampleRate));
  LLoState := 0.0; LHiState := 0.0;
  ETot := 0.0; ELo := 0.0; EMid := 0.0; EHi := 0.0;
  for F := 0 to AFrameCount - 1 do
  begin
    LMono := 0.5 * (Double(ASamples[F * 2]) + Double(ASamples[F * 2 + 1]));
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
    LLpCutHz := Max(2200.0, Min(Double(ASampleRate) * 0.38,
      LRollHz * (0.90 + 0.40 * (1.0 - LAlign) + IfThen(ARoleIndex = 2, 0.22, 0.0))));
    LLpAlpha := Exp(-2.0 * Pi * LLpCutHz / Double(ASampleRate));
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
    XL := Double(ASamples[F * 2]);
    XR := Double(ASamples[F * 2 + 1]);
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
    ASamples[F * 2]     := Single(XL);
    ASamples[F * 2 + 1] := Single(XR);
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
        ASamples[F] := Single(Double(ASamples[F]) * LRmsTrim);
  end;
end;

procedure RenderPhysicalRoleStem(const ALedger: TPhysicalRoleLedger;
  const ASampleRate: Integer; const ATotalFrames: Int64;
  const AQuality: TPhysicalQualityTier; const AAcoustic: TAcousticProfile;
  const ATonicPitchClass: Integer; const ASeed: Cardinal;
  out AResult: TPhysicalRoleRenderResult;
  const ACheck: TPhysicalRenderCheck
  {$IFNDEF PAS2JS}; const AProgressFrames: PInt64{$ENDIF});
type
  TInstBucket = record
    InstId: String;
    Kind: TPhysicalInstrumentKind;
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
  LInstId: String;
  LAnyAmpEnabled: Boolean;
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
  for I := 0 to ALedger.Count - 1 do
  begin
    LInstId := ALedger.Notes[I].InstrumentId;
    if LInstId = '' then LInstId := ALedger.DefaultInstrumentId;
    if not TryMapRecipeIdToPhysicalKind(LInstId, LKind) then Continue;

    LFound := -1;
    for B := 0 to LBucketCount - 1 do
      if LBuckets[B].InstId = LInstId then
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
      LBuckets[LFound].FirstFrame := ALedger.Notes[I].Request.StartFrame;
      LBuckets[LFound].LastFrame := ALedger.Notes[I].Request.EndFrame;
    end;

    if LBuckets[LFound].Count >= Length(LBuckets[LFound].Notes) then
      SetLength(LBuckets[LFound].Notes, Max(32, Length(LBuckets[LFound].Notes) * 2));
    LBuckets[LFound].Notes[LBuckets[LFound].Count] := ALedger.Notes[I].Request;
    Inc(LBuckets[LFound].Count);
    if ALedger.Notes[I].Request.StartFrame < LBuckets[LFound].FirstFrame then
      LBuckets[LFound].FirstFrame := ALedger.Notes[I].Request.StartFrame;
    if ALedger.Notes[I].Request.EndFrame > LBuckets[LFound].LastFrame then
      LBuckets[LFound].LastFrame := ALedger.Notes[I].Request.EndFrame;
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

  AResult.Summary := '';
  LAnyAmpEnabled := False;
  for B := 0 to LBucketCount - 1 do
  begin
    SetLength(LBuckets[B].Notes, LBuckets[B].Count);
    LProf := DefaultPhysicalRigProfile(LBuckets[B].Kind, AQuality);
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

    LGain := CalibratedRoleGain(ALedger.RoleIndex, LBuckets[B].Kind);
    if AResult.Summary <> '' then AResult.Summary := AResult.Summary + ', ';
    AResult.Summary := AResult.Summary + LBuckets[B].InstId +
      '(' + IntToStr(LBuckets[B].Count) + ')';

    LSec := TStringSectionEnsemble.Create(LProf, ASampleRate,
      ASeed xor Cardinal(ALedger.RoleIndex * 7919 + B * 104729));
    try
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
        if ALedger.RoleIndex = 0 then
        begin
          { Keep physical bass tight & phase-coherent in stereo center }
          LMono := 0.5 * (LL + LR);
          LL := LMono + 0.18 * (LL - LR);
          LR := LMono - 0.18 * (LL - LR);
        end
        else
        begin
          LL := LL * LPanL;
          LR := LR * LPanR;
        end;
        AResult.Samples[F * 2]     := AResult.Samples[F * 2]     + Single(LL * LGain);
        AResult.Samples[F * 2 + 1] := AResult.Samples[F * 2 + 1] + Single(LR * LGain);
      end;
    finally
      LSec.Free;
    end;
    Inc(AResult.NoteCount, LBuckets[B].Count);
    Inc(AResult.RigCount);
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
  AResult.RmsLevel := Sqrt(LSumSq / Double(Max(1, LFrameCount)));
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
      const ATonic: Integer; const ASeed: Cardinal);
    property RenderResult: TPhysicalRoleRenderResult read FResult;
    property ErrorMessage: String read FErrorMessage;
    property Done: Boolean read FDone;
    property FramesDone: Int64 read FFramesDone;
  end;

constructor TPhysicalRoleWorkerThread.CreateWorker(
  const ALedger: TPhysicalRoleLedger; const ASampleRate: Integer;
  const ATotalFrames: Int64; const AQuality: TPhysicalQualityTier;
  const AAcoustic: TAcousticProfile; const ATonic: Integer;
  const ASeed: Cardinal);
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
        FAcoustic, FTonic, FSeed, FResult, CheckTerminated, @FFramesDone);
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
  const AProgress: TWorkProgressCallback);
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
  if LActiveCount = 0 then Exit;

  LTotalWorkFrames := Int64(LActiveCount) * Max(Int64(1), ATotalFrames);
  ReportWork(AProgress, 'instrumental_physical_strings', wuFrames, 0, LTotalWorkFrames);

{$IFDEF PAS2JS}
  LDoneCount := 0;
  for I := 0 to 2 do
  begin
    if ALedgers[I].HasPhysicalNotes and (ALedgers[I].Count > 0) then
    begin
      RenderPhysicalRoleStem(ALedgers[I], ASampleRate, ATotalFrames, AQuality,
        AAcoustic, ATonicPitchClass, ASeed, AResults[I], ACheck);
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
          AAcoustic, ATonicPitchClass, ASeed);
        LThreads[I].Start;
      end;
    end;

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
