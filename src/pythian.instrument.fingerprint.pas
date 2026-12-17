(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.instrument.fingerprint;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  pythian.audio,
  pythian.envelope,
  pythian.instrument.recipe,
  pythian.percussion;

const
  TimbreFingerprintVersion = 1;
  TimbreFeatureCount = 12;
  FingerprintSampleRate = 22050;

type
  { Pure-DSP 12-dimensional normalized physical timbre fingerprint (0..1 each).
    Identical analyzer runs on both real source audio bands (HPSS harmonic/percussive)
    and rendered built-in catalog recipes/kits so all 104 instruments and 7 percussion
    kits live in one continuous, universal, zero-ML acoustic space. }
  TTimbreVector = record
    Valid: Boolean;
    Centroid01: Double;
    Spread01: Double;
    Flatness01: Double;
    OddHarmonic01: Double;
    HighHarmRoll01: Double;
    FormantF101: Double;
    FormantF201: Double;
    Inharmonicity01: Double;
    AttackSharp01: Double;
    SustainRatio01: Double;
    ModDepth01: Double;
    Grit01: Double;
    EnergyRms: Double;
  end;

  { Universal pure-DSP auxiliary percussion detector measured directly from the
    percussive stem (zero genre hardcoding). }
  TPercussionAuxSignature = record
    Valid: Boolean;
    Metallic01: Double;     // Narrowband 450..1400 Hz bell/cowbell/agogo prominence
    MetallicHz: Double;     // Dominant metallic resonance frequency
    WoodClick01: Double;    // Short <35 ms resonant 1300..3400 Hz clave/woodblock clicks
    Shaker01: Double;       // Sustained granular 4200..11500 Hz shaker/maraca texture
    Jingle01: Double;       // Shimmering 5500..12000 Hz tambourine/triangle/hand-bell sparkle
    LowPunch01: Double;     // Sub/low membrane weight (< 160 Hz)
    BrushAir01: Double;     // Wideband soft brush/swish noise profile
  end;

  TInstrumentFingerprint = record
    Id: String;
    Caption: String;
    Category: TInstrumentCategory;
    MixClass: TInstrumentMixClass;
    Roles: TInstrumentRoles;
    Vector: TTimbreVector;
  end;
  TInstrumentFingerprints = array of TInstrumentFingerprint;

  TPercussionKitFingerprint = record
    Character: TPercussionCharacter;
    Key: String;
    LabelText: String;
    Vector: TTimbreVector;
    Aux: TPercussionAuxSignature;
  end;
  TPercussionKitFingerprints = array of TPercussionKitFingerprint;

  TInstrumentMatch = record
    InstrumentId: String;
    Caption: String;
    Category: TInstrumentCategory;
    MixClass: TInstrumentMixClass;
    Distance: Double;
    Probability: Double;
  end;
  TInstrumentMatches = array of TInstrumentMatch;

  TPercussionKitMatch = record
    Character: TPercussionCharacter;
    Key: String;
    Distance: Double;
    Probability: Double;
  end;
  TPercussionKitMatches = array of TPercussionKitMatch;

  { Pure-DSP full-mix physical acoustic context (zero genre labels).
    When Valid=False (e.g. isolated single-instrument recording), scoring uses
    pure 12D single-note distance. When Valid=True on a polyphonic full mix,
    scoring accounts for polyphonic sustain/flatness masking and physical
    drive/purity/sub/space compatibility across MixClasses & drum kits. }
  TFullMixAcousticContext = record
    Valid: Boolean;
    Grit01: Double;
    GuitarFuzz01: Double;
    HarmonicPurity01: Double;
    AttackSoftness01: Double;
    Pluckiness01: Double;
    SpaceTail01: Double;
    DynamicRange01: Double;
    SubWeight01: Double;
    Brightness01: Double;
    DrumPresence01: Double;
    CymbalWash01: Double;
    SubBeatDrive01: Double;
  end;

  { Experimental pure-DSP residual timbre alignment operator (A * X + beta).
    Solved deterministically from the 12D physical deviation between the chosen
    catalog instrument waveform ("ours") and the measured source audio band
    ("theirs"), then applied as a first-class pre-FX stage scaled by Alignment01. }
  TAdaptiveTimbreTransfer = record
    Valid: Boolean;
    Alignment01: Double;       // 0..1 user alignment blend (0 = exact bypass)
    VectorDistance: Double;    // Raw 12D acoustic residual distance
    LowTiltDb: Double;         // -5.5..+5.5 dB @ 125 Hz low-body tilt
    FormantF1Hz: Double;       // 160..950 Hz primary chest/body resonance
    FormantF1Db: Double;       // -4.5..+5.0 dB
    FormantF2Hz: Double;       // 950..4200 Hz upper wood/pickup/presence formant
    FormantF2Db: Double;       // -4.5..+4.5 dB
    HighRollHz: Double;        // 2400..16000 Hz upper harmonic ceiling
    OddDrive: Double;          // 0..1 symmetric odd-harmonic fuzz/edge
    EvenDrive: Double;         // 0..1 asymmetric even-harmonic tube/body warmth
    NoiseFuzz: Double;         // 0..1 signal-coupled envelope-following fuzz/air/noise texture (beta)
    NoiseToneHz: Double;       // 800..7500 Hz spectral focus of coupled fuzz/air texture
    TransientPunch: Double;    // -1..+1 attack/sustain micro-contour alignment
    ModQuirk: Double;          // 0..1 subtle organic micro-flutter / pitch-amp drift
  end;

function DefaultTimbreVector: TTimbreVector;
function DefaultPercussionAuxSignature: TPercussionAuxSignature;
function DefaultFullMixAcousticContext: TFullMixAcousticContext;
function DefaultAdaptiveTimbreTransfer: TAdaptiveTimbreTransfer;
procedure ValidateTimbreVector(var AVec: TTimbreVector);
procedure ValidatePercussionAuxSignature(var AAux: TPercussionAuxSignature);
function SolveAdaptiveTimbreTransfer(const ASourceVec, ACatalogVec: TTimbreVector;
  const AAlignment01: Double): TAdaptiveTimbreTransfer;
{ Match a faster rise and a weaker post-peak body only when both
  observations agree. Never infer a note-off from a mixed recording. }
function FitInstrumentEnvelope(const AObserved, ACatalog: TTimbreVector;
  const AOriginal: TAdsr; out AFitted: TAdsr): Boolean;
function BlendTimbreVectors(const AVectors: array of TTimbreVector;
  const AWeights: array of Double): TTimbreVector;
function BlendPercussionAuxSignatures(const ASigs: array of TPercussionAuxSignature;
  const AWeights: array of Double): TPercussionAuxSignature;
function TimbreVectorDistance(const ALeft, ARight: TTimbreVector;
  const AIsPercussion: Boolean = False): Double;

{ Extracts a 12D pure-DSP timbre vector from mono samples (optionally band-limited
  to [ALowHz .. AHighHz] inside the FFT spectrum for bass/mid/lead band isolation). }
function ExtractTimbreVectorFromMono(const AMono: array of Double;
  const ASampleRate: Integer; const ALowHz: Double = 40.0;
  const AHighHz: Double = 7500.0): TTimbreVector;

{ Extracts auxiliary percussion cues (metallic cowbell/bell, wood clave/block,
  granular shaker, shimmering tambourine/triangle, brush/sub weight) from mono
  percussive audio samples. }
function ExtractPercussionAuxFromMono(const AMono: array of Double;
  const ASampleRate: Integer): TPercussionAuxSignature;

{ Self-calibrates a single instrument recipe or percussion kit through the exact
  same pure-DSP ExtractTimbreVectorFromMono pipeline used on source recordings. }
function MeasureInstrumentRecipeFingerprint(const ARecipe: TInstrumentRecipe): TInstrumentFingerprint;
function MeasurePercussionKitFingerprint(const ACharacter: TPercussionCharacter): TPercussionKitFingerprint;

{ Lazy-cached process-wide deterministic fingerprints for all built-in catalog
  instruments (104) and all 7 percussion kits. }
function BuiltInInstrumentFingerprints: TInstrumentFingerprints;
function BuiltInPercussionKitFingerprints: TPercussionKitFingerprints;

{ Scores all role-compatible built-in instruments in continuous 12D acoustic space
  and returns top-K softmax-normalized candidates (sorted best-first). }
function ScoreCatalogInstrumentsForBand(const AObserved: TTimbreVector;
  const ARole: TInstrumentRole; const ATopK: Integer = 6;
  const ATemperature: Double = 0.24): TInstrumentMatches;

function ScoreCatalogInstrumentsForContext(const AObserved: TTimbreVector;
  const AContext: TFullMixAcousticContext; const ARole: TInstrumentRole;
  const ATopK: Integer = 6; const ATemperature: Double = 0.24): TInstrumentMatches;

{ Scores all 7 percussion kits in continuous 12D acoustic space + aux cues and
  returns softmax-normalized candidates (sorted best-first). }
function ScorePercussionKitsForBand(const AObserved: TTimbreVector;
  const AAux: TPercussionAuxSignature;
  const ATemperature: Double = 0.28): TPercussionKitMatches;

function ScorePercussionKitsForContext(const AObserved: TTimbreVector;
  const AAux: TPercussionAuxSignature; const AContext: TFullMixAcousticContext;
  const ATemperature: Double = 0.28): TPercussionKitMatches;

implementation

uses
  Math,
  pythian.fourier,
  pythian.engine,
  pythian.instrument.catalog;

var
  GInstFingerprintsReady: Boolean = False;
  GInstFingerprints: TInstrumentFingerprints = nil;
  GKitFingerprintsReady: Boolean = False;
  GKitFingerprints: TPercussionKitFingerprints = nil;

function Clamp01(const AValue: Double): Double;
begin
  if IsNan(AValue) or (AValue <= 0.0) then Result := 0.0
  else if IsInfinite(AValue) or (AValue >= 1.0) then Result := 1.0
  else Result := AValue;
end;

function LogNormHz(const AHz, AMinHz, AMaxHz: Double): Double;
var
  LClamped: Double;
begin
  if AHz <= AMinHz then Exit(0.0);
  if AHz >= AMaxHz then Exit(1.0);
  LClamped := AHz;
  Result := Clamp01((Ln(LClamped) - Ln(AMinHz)) / Max(1e-6, Ln(AMaxHz) - Ln(AMinHz)));
end;

function DefaultTimbreVector: TTimbreVector;
begin
  Result := Default(TTimbreVector);
  Result.Valid := False;
  Result.Centroid01 := 0.45;
  Result.Spread01 := 0.35;
  Result.Flatness01 := 0.18;
  Result.OddHarmonic01 := 0.50;
  Result.HighHarmRoll01 := 0.30;
  Result.FormantF101 := 0.40;
  Result.FormantF201 := 0.45;
  Result.Inharmonicity01 := 0.12;
  Result.AttackSharp01 := 0.50;
  Result.SustainRatio01 := 0.45;
  Result.ModDepth01 := 0.15;
  Result.Grit01 := 0.20;
  Result.EnergyRms := 0.0;
end;

function DefaultPercussionAuxSignature: TPercussionAuxSignature;
begin
  Result := Default(TPercussionAuxSignature);
  Result.Valid := False;
  Result.MetallicHz := 720.0;
end;

function DefaultFullMixAcousticContext: TFullMixAcousticContext;
begin
  Result := Default(TFullMixAcousticContext);
  Result.Valid := False;
end;

function DefaultAdaptiveTimbreTransfer: TAdaptiveTimbreTransfer;
begin
  Result := Default(TAdaptiveTimbreTransfer);
  Result.Valid := False;
  Result.Alignment01 := 0.0;
  Result.VectorDistance := 0.0;
  Result.LowTiltDb := 0.0;
  Result.FormantF1Hz := 340.0;
  Result.FormantF1Db := 0.0;
  Result.FormantF2Hz := 1900.0;
  Result.FormantF2Db := 0.0;
  Result.HighRollHz := 14000.0;
  Result.OddDrive := 0.0;
  Result.EvenDrive := 0.0;
  Result.NoiseFuzz := 0.0;
  Result.NoiseToneHz := 2600.0;
  Result.TransientPunch := 0.0;
  Result.ModQuirk := 0.0;
end;

function ClampRange(const AValue, AMin, AMax: Double): Double;
begin
  if IsNan(AValue) then Result := AMin
  else if AValue < AMin then Result := AMin
  else if AValue > AMax then Result := AMax
  else Result := AValue;
end;

function FitInstrumentEnvelope(const AObserved, ACatalog: TTimbreVector;
  const AOriginal: TAdsr; out AFitted: TAdsr): Boolean;
var
  LRiseDifference: Double;
  LRatio: Double;
begin
  Result := False;
  AFitted := AOriginal;
  if not AObserved.Valid or not ACatalog.Valid or
     (AObserved.EnergyRms <= 0) or (ACatalog.EnergyRms <= 0) or
     (AObserved.AttackSharp01 <= ACatalog.AttackSharp01) or
     (AObserved.SustainRatio01 >= ACatalog.SustainRatio01) or
     (ACatalog.SustainRatio01 <= 0) or (AOriginal.SustainLevel <= 0) then Exit;

  { ExtractTimbreVectorFromMono expresses rise over 140 ms and averages
    retained amplitude 140..260 ms after the peak. Scale the original
    sustain and tail by that relative amplitude, with at most a 6 dB
    reduction. Keep the attack peak and the performer's gate intact. }
  LRiseDifference := 0.14 * (AObserved.AttackSharp01 - ACatalog.AttackSharp01);
  LRatio := Max(0.5, AObserved.SustainRatio01 / ACatalog.SustainRatio01);
  AFitted.AttackSeconds := Max(AOriginal.AttackSeconds * LRatio,
    AOriginal.AttackSeconds - LRiseDifference);
  AFitted.DecaySeconds := AOriginal.DecaySeconds * LRatio;
  AFitted.SustainLevel := AOriginal.SustainLevel * LRatio;
  AFitted.ReleaseSeconds := AOriginal.ReleaseSeconds * LRatio;
  Result := True;
end;

function SolveAdaptiveTimbreTransfer(const ASourceVec, ACatalogVec: TTimbreVector;
  const AAlignment01: Double): TAdaptiveTimbreTransfer;
var
  LAlign, LDc, LDs, LDf, LDo, LDh, LDf1, LDf2, LDi, LDa, LDsus, LDm, LDg: Double;
  LBodyWeight, LFuzzRaw, LNoiseRaw, LTargetRollHz: Double;
  LLowOverlap, LCombinedLow, LLowScale, LTiltSpan: Double;
begin
  Result := DefaultAdaptiveTimbreTransfer;
  LAlign := Clamp01(AAlignment01);
  if (LAlign <= 0.001) or (not ASourceVec.Valid) or (not ACatalogVec.Valid) then
    Exit;

  { Compute continuous signed 12D deviation vector: delta = "theirs" - "ours" }
  LDc   := ClampRange(ASourceVec.Centroid01     - ACatalogVec.Centroid01,     -1.0, 1.0);
  LDs   := ClampRange(ASourceVec.Spread01       - ACatalogVec.Spread01,       -1.0, 1.0);
  LDf   := ClampRange(ASourceVec.Flatness01     - ACatalogVec.Flatness01,     -1.0, 1.0);
  LDo   := ClampRange(ASourceVec.OddHarmonic01  - ACatalogVec.OddHarmonic01,  -1.0, 1.0);
  LDh   := ClampRange(ASourceVec.HighHarmRoll01 - ACatalogVec.HighHarmRoll01, -1.0, 1.0);
  LDf1  := ClampRange(ASourceVec.FormantF101    - ACatalogVec.FormantF101,    -1.0, 1.0);
  LDf2  := ClampRange(ASourceVec.FormantF201    - ACatalogVec.FormantF201,    -1.0, 1.0);
  LDi   := ClampRange(ASourceVec.Inharmonicity01 - ACatalogVec.Inharmonicity01, -1.0, 1.0);
  LDa   := ClampRange(ASourceVec.AttackSharp01  - ACatalogVec.AttackSharp01,  -1.0, 1.0);
  LDsus := ClampRange(ASourceVec.SustainRatio01 - ACatalogVec.SustainRatio01, -1.0, 1.0);
  LDm   := ClampRange(ASourceVec.ModDepth01     - ACatalogVec.ModDepth01,     -1.0, 1.0);
  LDg   := ClampRange(ASourceVec.Grit01         - ACatalogVec.Grit01,         -1.0, 1.0);

  Result.Valid := True;
  Result.Alignment01 := LAlign;
  Result.VectorDistance := TimbreVectorDistance(ASourceVec, ACatalogVec, False);

  { 1. Linear Spectral & Formant Operator (A * X) with Universal Mix-Balance Guards:
       - LowTiltDb warms/tightens 125 Hz body (bounded <= +2.6 dB so extreme dark
         references honor warmth without swamping 60-250 Hz or burying drums/lead).
       - Coupled low-end ceiling prevents LowTiltDb and sub-380 Hz FormantF1Db from
         double-stacking positive boosts in the 60-250 Hz mud band (combined <= +2.8 dB).
       - Protective high-mid/presence floor bounds FormantF2Db >= -1.5 dB, caps total
         low-boost-to-presence-cut tilt span <= 3.6 dB, and keeps HighRollHz >= 3800 Hz
         so lead/snare/hat intelligibility survives dark reference matching. }
  LBodyWeight := ClampRange(-0.70 * LDc - 0.30 * LDh, -1.0, 1.0);
  Result.LowTiltDb := ClampRange(LBodyWeight * 4.8, -4.2, 3.6);

  Result.FormantF1Hz := ClampRange(Exp(Ln(160.0) + Clamp01(ASourceVec.FormantF101) * (Ln(920.0) - Ln(160.0))), 160.0, 920.0);
  Result.FormantF1Db := ClampRange((0.50 * (-LDc) + 0.40 * Abs(LDf1) * (1.0 - 0.5 * ASourceVec.Centroid01)) * 3.8 +
    0.30 * Max(0.0, LDg) * 1.8, -3.5, 3.4);

  LLowOverlap := Clamp01((380.0 - Result.FormantF1Hz) / 220.0);
  LCombinedLow := Max(0.0, Result.LowTiltDb) + LLowOverlap * Max(0.0, Result.FormantF1Db);
  if LCombinedLow > 4.0 then
  begin
    LLowScale := 4.0 / LCombinedLow;
    if Result.LowTiltDb > 0.0 then
      Result.LowTiltDb := Result.LowTiltDb * LLowScale;
    if Result.FormantF1Db > 0.0 then
      Result.FormantF1Db := Result.FormantF1Db * (1.0 - LLowOverlap * (1.0 - LLowScale));
    LCombinedLow := Max(0.0, Result.LowTiltDb) + LLowOverlap * Max(0.0, Result.FormantF1Db);
  end;

  Result.FormantF2Hz := ClampRange(Exp(Ln(950.0) + Clamp01(ASourceVec.FormantF201) * (Ln(4100.0) - Ln(950.0))), 950.0, 4100.0);
  Result.FormantF2Db := ClampRange((0.60 * LDc + 0.40 * LDs + 0.30 * LDf2) * 4.0, -2.8, 3.8);

  { Prevent simultaneous warm low boost and upper-mid scoop from collapsing mix clarity }
  LTiltSpan := LCombinedLow - Min(0.0, Result.FormantF2Db);
  if (LTiltSpan > 5.4) and (Result.FormantF2Db < 0.0) then
    Result.FormantF2Db := Min(0.0, Result.FormantF2Db + (LTiltSpan - 5.4));

  LTargetRollHz := Exp(Ln(2800.0) + Clamp01(0.55 * ASourceVec.HighHarmRoll01 + 0.45 * ASourceVec.Centroid01) * (Ln(14800.0) - Ln(2800.0)));
  if LDh < -0.02 then
    Result.HighRollHz := ClampRange(LTargetRollHz * (1.0 + 0.20 * LDh), 2800.0, 15000.0)
  else
    Result.HighRollHz := ClampRange(Max(LTargetRollHz, 6000.0 + 8000.0 * Clamp01(ASourceVec.HighHarmRoll01)), 3400.0, 15500.0);

  { 2. Nonlinear Harmonic Quirk Transfer:
       - Positive residual Grit + OddHarmonic drives symmetric odd-order fuzz/bite.
       - Positive residual Grit + low/negative OddHarmonic drives warm asymmetric
         even-order tube/tape/body saturation.
       Prefer real harmonic saturation over broadband white-noise injection so
       driven sources sound warm & saturated instead of fizzy. }
  LFuzzRaw := Max(0.0, LDg * 1.05 + Max(0.0, LDf) * 0.35);
  Result.OddDrive := Clamp01(LFuzzRaw * (0.50 + 0.78 * Clamp01(ASourceVec.OddHarmonic01 + 0.4 * LDo)) +
    Max(0.0, LDo) * 0.38 * ASourceVec.Grit01);
  Result.EvenDrive := Clamp01(LFuzzRaw * (0.50 + 0.78 * Clamp01(1.0 - ASourceVec.OddHarmonic01 - 0.35 * LDo)) +
    Max(0.0, -LDc) * 0.25 * (0.35 + 0.65 * ASourceVec.Grit01));

  { 3. Signal-Coupled Envelope-Following Noise / Fuzz / Air Quirk Operator (beta):
       Bounded organic pick/tape/amp air micro-texture (capped <= 0.38 so driven
       sources rely on nonlinear harmonic clipping rather than white-noise hiss).
       Always gated by signal envelope inside TAdaptiveTimbreEffect (0.0 on silence). }
  LNoiseRaw := Max(0.0, LDf) * 0.28 + Max(0.0, LDi) * 0.26 + Max(0.0, LDg) * 0.14 +
    0.06 * Clamp01(ASourceVec.Flatness01 * 0.5 + ASourceVec.Grit01 * 0.5);
  Result.NoiseFuzz := ClampRange(LNoiseRaw * 0.85, 0.0, 0.38);
  Result.NoiseToneHz := ClampRange(Exp(Ln(850.0) +
    Clamp01(0.50 * ASourceVec.Centroid01 + 0.30 * ASourceVec.FormantF201 + 0.20 * ASourceVec.HighHarmRoll01) *
    (Ln(6800.0) - Ln(850.0))), 850.0, 6800.0);

  { 4. Transient/Sustain Contour & Organic Micro-Modulation Quirks }
  Result.TransientPunch := ClampRange(0.65 * LDa - 0.35 * LDsus, -0.85, 0.85);
  Result.ModQuirk := Clamp01(Max(0.0, LDm) * 0.85 + 0.20 * Clamp01(ASourceVec.ModDepth01));
end;

procedure ValidateTimbreVector(var AVec: TTimbreVector);
begin
  AVec.Centroid01 := Clamp01(AVec.Centroid01);
  AVec.Spread01 := Clamp01(AVec.Spread01);
  AVec.Flatness01 := Clamp01(AVec.Flatness01);
  AVec.OddHarmonic01 := Clamp01(AVec.OddHarmonic01);
  AVec.HighHarmRoll01 := Clamp01(AVec.HighHarmRoll01);
  AVec.FormantF101 := Clamp01(AVec.FormantF101);
  AVec.FormantF201 := Clamp01(AVec.FormantF201);
  AVec.Inharmonicity01 := Clamp01(AVec.Inharmonicity01);
  AVec.AttackSharp01 := Clamp01(AVec.AttackSharp01);
  AVec.SustainRatio01 := Clamp01(AVec.SustainRatio01);
  AVec.ModDepth01 := Clamp01(AVec.ModDepth01);
  AVec.Grit01 := Clamp01(AVec.Grit01);
  if IsNan(AVec.EnergyRms) or IsInfinite(AVec.EnergyRms) or (AVec.EnergyRms < 0.0) then
    AVec.EnergyRms := 0.0;
end;

procedure ValidatePercussionAuxSignature(var AAux: TPercussionAuxSignature);
begin
  AAux.Metallic01 := Clamp01(AAux.Metallic01);
  if IsNan(AAux.MetallicHz) or IsInfinite(AAux.MetallicHz) or (AAux.MetallicHz < 200.0) then
    AAux.MetallicHz := 720.0
  else if AAux.MetallicHz > 6000.0 then
    AAux.MetallicHz := 6000.0;
  AAux.WoodClick01 := Clamp01(AAux.WoodClick01);
  AAux.Shaker01 := Clamp01(AAux.Shaker01);
  AAux.Jingle01 := Clamp01(AAux.Jingle01);
  AAux.LowPunch01 := Clamp01(AAux.LowPunch01);
  AAux.BrushAir01 := Clamp01(AAux.BrushAir01);
end;

function BlendTimbreVectors(const AVectors: array of TTimbreVector;
  const AWeights: array of Double): TTimbreVector;
var
  I: Integer;
  W, WSum: Double;
begin
  Result := DefaultTimbreVector;
  WSum := 0.0;
  Result.Centroid01 := 0.0;
  Result.Spread01 := 0.0;
  Result.Flatness01 := 0.0;
  Result.OddHarmonic01 := 0.0;
  Result.HighHarmRoll01 := 0.0;
  Result.FormantF101 := 0.0;
  Result.FormantF201 := 0.0;
  Result.Inharmonicity01 := 0.0;
  Result.AttackSharp01 := 0.0;
  Result.SustainRatio01 := 0.0;
  Result.ModDepth01 := 0.0;
  Result.Grit01 := 0.0;
  Result.EnergyRms := 0.0;
  for I := 0 to Min(High(AVectors), High(AWeights)) do
  begin
    if (not AVectors[I].Valid) or (AWeights[I] <= 0.0) or IsNan(AWeights[I]) then Continue;
    W := AWeights[I];
    WSum := WSum + W;
    Result.Centroid01 := Result.Centroid01 + AVectors[I].Centroid01 * W;
    Result.Spread01 := Result.Spread01 + AVectors[I].Spread01 * W;
    Result.Flatness01 := Result.Flatness01 + AVectors[I].Flatness01 * W;
    Result.OddHarmonic01 := Result.OddHarmonic01 + AVectors[I].OddHarmonic01 * W;
    Result.HighHarmRoll01 := Result.HighHarmRoll01 + AVectors[I].HighHarmRoll01 * W;
    Result.FormantF101 := Result.FormantF101 + AVectors[I].FormantF101 * W;
    Result.FormantF201 := Result.FormantF201 + AVectors[I].FormantF201 * W;
    Result.Inharmonicity01 := Result.Inharmonicity01 + AVectors[I].Inharmonicity01 * W;
    Result.AttackSharp01 := Result.AttackSharp01 + AVectors[I].AttackSharp01 * W;
    Result.SustainRatio01 := Result.SustainRatio01 + AVectors[I].SustainRatio01 * W;
    Result.ModDepth01 := Result.ModDepth01 + AVectors[I].ModDepth01 * W;
    Result.Grit01 := Result.Grit01 + AVectors[I].Grit01 * W;
    Result.EnergyRms := Result.EnergyRms + AVectors[I].EnergyRms * W;
  end;
  if WSum <= 1e-9 then
  begin
    Result := DefaultTimbreVector;
    Exit;
  end;
  Result.Valid := True;
  Result.Centroid01 := Result.Centroid01 / WSum;
  Result.Spread01 := Result.Spread01 / WSum;
  Result.Flatness01 := Result.Flatness01 / WSum;
  Result.OddHarmonic01 := Result.OddHarmonic01 / WSum;
  Result.HighHarmRoll01 := Result.HighHarmRoll01 / WSum;
  Result.FormantF101 := Result.FormantF101 / WSum;
  Result.FormantF201 := Result.FormantF201 / WSum;
  Result.Inharmonicity01 := Result.Inharmonicity01 / WSum;
  Result.AttackSharp01 := Result.AttackSharp01 / WSum;
  Result.SustainRatio01 := Result.SustainRatio01 / WSum;
  Result.ModDepth01 := Result.ModDepth01 / WSum;
  Result.Grit01 := Result.Grit01 / WSum;
  Result.EnergyRms := Result.EnergyRms / WSum;
  ValidateTimbreVector(Result);
end;

function BlendPercussionAuxSignatures(const ASigs: array of TPercussionAuxSignature;
  const AWeights: array of Double): TPercussionAuxSignature;
var
  I: Integer;
  W, WSum, LMetW: Double;
begin
  Result := DefaultPercussionAuxSignature;
  WSum := 0.0;
  LMetW := 0.0;
  Result.MetallicHz := 0.0;
  for I := 0 to Min(High(ASigs), High(AWeights)) do
  begin
    if (not ASigs[I].Valid) or (AWeights[I] <= 0.0) or IsNan(AWeights[I]) then Continue;
    W := AWeights[I];
    WSum := WSum + W;
    Result.Metallic01 := Result.Metallic01 + ASigs[I].Metallic01 * W;
    Result.MetallicHz := Result.MetallicHz + ASigs[I].MetallicHz * W * (0.05 + ASigs[I].Metallic01);
    LMetW := LMetW + W * (0.05 + ASigs[I].Metallic01);
    Result.WoodClick01 := Result.WoodClick01 + ASigs[I].WoodClick01 * W;
    Result.Shaker01 := Result.Shaker01 + ASigs[I].Shaker01 * W;
    Result.Jingle01 := Result.Jingle01 + ASigs[I].Jingle01 * W;
    Result.LowPunch01 := Result.LowPunch01 + ASigs[I].LowPunch01 * W;
    Result.BrushAir01 := Result.BrushAir01 + ASigs[I].BrushAir01 * W;
  end;
  if WSum <= 1e-9 then
  begin
    Result := DefaultPercussionAuxSignature;
    Exit;
  end;
  Result.Valid := True;
  Result.Metallic01 := Result.Metallic01 / WSum;
  if LMetW > 1e-9 then Result.MetallicHz := Result.MetallicHz / LMetW
  else Result.MetallicHz := 720.0;
  Result.WoodClick01 := Result.WoodClick01 / WSum;
  Result.Shaker01 := Result.Shaker01 / WSum;
  Result.Jingle01 := Result.Jingle01 / WSum;
  Result.LowPunch01 := Result.LowPunch01 / WSum;
  Result.BrushAir01 := Result.BrushAir01 / WSum;
  ValidatePercussionAuxSignature(Result);
end;

function TimbreVectorDistance(const ALeft, ARight: TTimbreVector;
  const AIsPercussion: Boolean): Double;
var
  DSum: Double;
  procedure AddDim(const A, B, W: Double);
  var
    D: Double;
  begin
    D := A - B;
    DSum := DSum + W * D * D;
  end;
begin
  if (not ALeft.Valid) or (not ARight.Valid) then Exit(4.0);
  DSum := 0.0;
  if AIsPercussion then
  begin
    AddDim(ALeft.Centroid01, ARight.Centroid01, 1.50);
    AddDim(ALeft.Spread01, ARight.Spread01, 1.15);
    AddDim(ALeft.Flatness01, ARight.Flatness01, 1.40);
    AddDim(ALeft.HighHarmRoll01, ARight.HighHarmRoll01, 1.25);
    AddDim(ALeft.FormantF101, ARight.FormantF101, 1.10);
    AddDim(ALeft.FormantF201, ARight.FormantF201, 1.00);
    AddDim(ALeft.Inharmonicity01, ARight.Inharmonicity01, 1.30);
    AddDim(ALeft.AttackSharp01, ARight.AttackSharp01, 1.50);
    AddDim(ALeft.SustainRatio01, ARight.SustainRatio01, 1.30);
    AddDim(ALeft.Grit01, ARight.Grit01, 1.10);
  end
  else
  begin
    AddDim(ALeft.Centroid01, ARight.Centroid01, 1.65);
    AddDim(ALeft.Spread01, ARight.Spread01, 0.95);
    AddDim(ALeft.Flatness01, ARight.Flatness01, 1.25);
    AddDim(ALeft.OddHarmonic01, ARight.OddHarmonic01, 1.20);
    AddDim(ALeft.HighHarmRoll01, ARight.HighHarmRoll01, 1.30);
    AddDim(ALeft.FormantF101, ARight.FormantF101, 1.10);
    AddDim(ALeft.FormantF201, ARight.FormantF201, 1.15);
    AddDim(ALeft.Inharmonicity01, ARight.Inharmonicity01, 1.35);
    AddDim(ALeft.AttackSharp01, ARight.AttackSharp01, 1.55);
    AddDim(ALeft.SustainRatio01, ARight.SustainRatio01, 1.55);
    AddDim(ALeft.ModDepth01, ARight.ModDepth01, 1.05);
    AddDim(ALeft.Grit01, ARight.Grit01, 1.40);
  end;
  Result := Sqrt(DSum / 12.0);
end;

function ExtractTimbreVectorFromMono(const AMono: array of Double;
  const ASampleRate: Integer; const ALowHz: Double;
  const AHighHz: Double): TTimbreVector;
var
  LFftSize, LHop, LTotal, LFrames, F, I, B, LMinBin, LMaxBin, LF1Lo, LF1Hi, LF2Lo, LF2Hi: Integer;
  LHann, LRe, LIm, LMag: TFourierValues;
  LFrameRms, LFrameCent: array of Double;
  LBinHz, LFreq, LMagVal, LMagSum, LLogSum, LCentNum, LSpreadNum: Double;
  LPeakMag, LF0Hz, LOddE, LEvenE, LHighE, LTotE, LF1BestHz, LF1BestMag, LF2BestHz, LF2BestMag: Double;
  LInharmSum, LInharmW, LRat, LDev, LGritBins, LGritCount, LThresh: Double;
  LW, LWSum, LGlobalPeakRms, LGlobalMeanSq, LStepSec, LStrideSamples: Double;
  LCentAcc, LSpreadAcc, LFlatAcc, LOddAcc, LHighAcc, LF1Acc, LF2Acc, LInharmAcc, LGritAcc: Double;
  LOnsetIdx, LPeakIdx, LIdx10, LIdx90, LRiseFrames, LMinPeakGap, LLastPeakF: Integer;
  LSustLoOff, LSustHiOff, LSustF, LPeakCount: Integer;
  LAtkAcc, LSustAcc, LSustLocalSum, LSustLocalCnt, LModSum, LModCentSum, LModCnt, LModRateScale: Double;
  LHarmBin, H, K: Integer;
  LPeakBins: array[0..5] of Integer;
  LPeakMags: array[0..5] of Double;
  LBestP, LGritLo, LGritHi: Integer;
  LRawSq, LBandPow, LParsevalNorm: Double;
begin
  Result := DefaultTimbreVector;
  LTotal := Length(AMono);
  if ASampleRate >= 36000 then LFftSize := 2048
  else LFftSize := 1024;
  LHop := LFftSize div 4;
  if (ASampleRate < 8000) or (LTotal < LFftSize) then Exit;

  LBinHz := ToFloat64(ASampleRate) / ToFloat64(LFftSize);
  LMinBin := Max(1, Round(ALowHz / LBinHz));
  LMaxBin := Min((LFftSize div 2) - 1, Round(Min(AHighHz, ASampleRate * 0.45) / LBinHz));
  if LMaxBin <= LMinBin + 2 then Exit;
  LParsevalNorm := ToFloat64(LFftSize) * ToFloat64(LFftSize) * 0.375;
  { Measure spectral grit over a fixed physical presence band (500..3400 Hz on
    mid/high/full bands, or upper half of low bass bands <= 1100 Hz) so wider
    upper bands (e.g. up to 8500 Hz) never dilute guitar/amp grit with empty
    above-cabinet bins, matching full-range reference fingerprints apples-to-apples. }
  if AHighHz <= 1100.0 then
  begin
    LGritLo := Max(LMinBin, Round(Max(180.0, ALowHz + (AHighHz - ALowHz) * 0.35) / LBinHz));
    LGritHi := LMaxBin;
  end
  else
  begin
    LGritLo := Max(LMinBin, Round(500.0 / LBinHz));
    LGritHi := Min(LMaxBin, Round(3400.0 / LBinHz));
  end;
  if LGritHi < LGritLo then LGritHi := LGritLo;

  LF1Lo := Max(LMinBin, Round(160.0 / LBinHz));
  LF1Hi := Min(LMaxBin, Round(1200.0 / LBinHz));
  LF2Lo := Max(LMinBin, Round(1200.0 / LBinHz));
  LF2Hi := Min(LMaxBin, Round(4800.0 / LBinHz));

  SetLength(LHann, LFftSize);
  for I := 0 to LFftSize - 1 do
    LHann[I] := PeriodicHannWeight(I, LFftSize);

  LFrames := 1 + (LTotal - LFftSize) div LHop;
  if LFrames > 220 then LFrames := 220;
  if LTotal > LFftSize + (LFrames - 1) * LHop then
    LStrideSamples := ToFloat64(LTotal - LFftSize) / ToFloat64(Max(1, LFrames - 1))
  else
    LStrideSamples := ToFloat64(LHop);
  LStepSec := Max(0.002, LStrideSamples / ToFloat64(ASampleRate));
  SetLength(LFrameRms, LFrames);
  SetLength(LFrameCent, LFrames);
  SetLength(LRe, LFftSize);
  SetLength(LIm, LFftSize);
  SetLength(LMag, LFftSize div 2);

  LWSum := 0.0;
  LGlobalPeakRms := 0.0;
  LGlobalMeanSq := 0.0;
  LCentAcc := 0.0;
  LSpreadAcc := 0.0;
  LFlatAcc := 0.0;
  LOddAcc := 0.0;
  LHighAcc := 0.0;
  LF1Acc := 0.0;
  LF2Acc := 0.0;
  LInharmAcc := 0.0;
  LGritAcc := 0.0;

  for F := 0 to LFrames - 1 do
  begin
    I := Round(ToFloat64(F) * LStrideSamples);
    if I > LTotal - LFftSize then I := LTotal - LFftSize;
    LFrameRms[F] := 0.0;
    LRawSq := 0.0;
    for B := 0 to LFftSize - 1 do
    begin
      LRe[B] := AMono[I + B] * LHann[B];
      LIm[B] := 0.0;
      LRawSq := LRawSq + AMono[I + B] * AMono[I + B];
    end;
    if (LRawSq / ToFloat64(LFftSize)) < 1e-10 then
    begin
      LFrameCent[F] := 0.0;
      Continue;
    end;

    Fourier(LRe, LIm, False);

    LBandPow := 0.0;
    LMagSum := 0.0;
    LLogSum := 0.0;
    LCentNum := 0.0;
    LPeakMag := 0.0;
    LF0Hz := Max(ALowHz, 110.0);
    LF1BestHz := 450.0;
    LF1BestMag := 0.0;
    LF2BestHz := 2200.0;
    LF2BestMag := 0.0;

    for B := LMinBin to LMaxBin do
    begin
      LMagVal := Sqrt(LRe[B] * LRe[B] + LIm[B] * LIm[B]);
      LMag[B] := LMagVal;
      LBandPow := LBandPow + LMagVal * LMagVal;
      LFreq := B * LBinHz;
      LMagSum := LMagSum + LMagVal;
      LLogSum := LLogSum + Ln(Max(1e-12, LMagVal));
      LCentNum := LCentNum + LFreq * LMagVal;
      if LMagVal > LPeakMag then
      begin
        LPeakMag := LMagVal;
        LF0Hz := LFreq;
      end;
      if (B >= LF1Lo) and (B <= LF1Hi) and (LMagVal > LF1BestMag) then
      begin
        LF1BestMag := LMagVal;
        LF1BestHz := LFreq;
      end;
      if (B >= LF2Lo) and (B <= LF2Hi) and (LMagVal > LF2BestMag) then
      begin
        LF2BestMag := LMagVal;
        LF2BestHz := LFreq;
      end;
    end;

    { True in-band Parseval RMS so Low/Mid/High bands each measure their OWN
      distinct envelope (AttackSharp01, SustainRatio01, ModDepth01, EnergyRms). }
    LFrameRms[F] := Sqrt(2.0 * LBandPow / Max(1.0, LParsevalNorm));
    LGlobalMeanSq := LGlobalMeanSq + LFrameRms[F] * LFrameRms[F];
    if LFrameRms[F] > LGlobalPeakRms then
      LGlobalPeakRms := LFrameRms[F];

    if (LFrameRms[F] < 1e-5) or (LMagSum <= 1e-9) or (LPeakMag <= 1e-9) then
    begin
      LFrameCent[F] := 0.0;
      Continue;
    end;

    LFrameCent[F] := LCentNum / LMagSum;
    LW := LFrameRms[F];
    LWSum := LWSum + LW;

    { 2. Spread around centroid (octave-normalized) }
    LSpreadNum := 0.0;
    for B := LMinBin to LMaxBin do
    begin
      LFreq := B * LBinHz;
      LDev := Ln(Max(30.0, LFreq) / Max(30.0, LFrameCent[F]));
      LSpreadNum := LSpreadNum + LMag[B] * LDev * LDev;
    end;
    LSpreadAcc := LSpreadAcc + Clamp01(Sqrt(LSpreadNum / LMagSum) / 1.45) * LW;

    { 3. Spectral flatness (breath/noise vs pure harmonics) }
    LDev := Exp(LLogSum / ToFloat64(LMaxBin - LMinBin + 1)) / (LMagSum / ToFloat64(LMaxBin - LMinBin + 1));
    LFlatAcc := LFlatAcc + Clamp01(Power(Max(0.0, LDev), 0.38)) * LW;

    { 4. Estimate lowest significant fundamental near peak (handles strong 2nd/3rd harmonics) }
    for H := 3 downto 2 do
    begin
      LHarmBin := Round((LF0Hz / ToFloat64(H)) / LBinHz);
      if (LHarmBin >= LMinBin) and (LHarmBin <= LMaxBin) then
      begin
        if LMag[LHarmBin] >= LPeakMag * 0.24 then
        begin
          LF0Hz := LHarmBin * LBinHz;
          Break;
        end;
      end;
    end;

    { 1. Pitch-relative + register-aware spectral centroid (timbre brightness above f0) }
    LCentAcc := LCentAcc + (0.65 * Clamp01(Ln(Max(0.85, LFrameCent[F] / Max(35.0, LF0Hz)) / 0.85) / Ln(11.0 / 0.85)) +
      0.35 * LogNormHz(LFrameCent[F], 55.0, 6500.0)) * LW;

    { Odd vs Even harmonic ratio (harmonics 1..8) }
    LOddE := 0.0;
    LEvenE := 0.0;
    for H := 1 to 8 do
    begin
      LHarmBin := Round((LF0Hz * ToFloat64(H)) / LBinHz);
      if (LHarmBin < LMinBin) or (LHarmBin > LMaxBin) then Continue;
      LMagVal := LMag[LHarmBin];
      if (LHarmBin - 1 >= LMinBin) and (LMag[LHarmBin - 1] > LMagVal) then LMagVal := LMag[LHarmBin - 1];
      if (LHarmBin + 1 <= LMaxBin) and (LMag[LHarmBin + 1] > LMagVal) then LMagVal := LMag[LHarmBin + 1];
      if (H and 1) = 1 then LOddE := LOddE + LMagVal * LMagVal
      else LEvenE := LEvenE + LMagVal * LMagVal;
    end;
    if LOddE + LEvenE > 1e-12 then
      LOddAcc := LOddAcc + Clamp01(LOddE / (LOddE + LEvenE)) * LW
    else
      LOddAcc := LOddAcc + 0.50 * LW;

    { 5. High-harmonic rolloff richness (energy above 2.3 * f0) }
    LHighE := 0.0;
    LTotE := 0.0;
    for B := LMinBin to LMaxBin do
    begin
      LMagVal := LMag[B] * LMag[B];
      LTotE := LTotE + LMagVal;
      if (B * LBinHz) >= Max(LF0Hz * 2.3, LFrameCent[F] * 1.15) then
        LHighE := LHighE + LMagVal;
    end;
    if LTotE > 1e-12 then
      LHighAcc := LHighAcc + Clamp01(Sqrt(LHighE / LTotE)) * LW;

    { 6-7. Formant F1 (160..1200 Hz) and Formant F2 (1200..4800 Hz) }
    LF1Acc := LF1Acc + LogNormHz(LF1BestHz, 160.0, 1200.0) * LW;
    LF2Acc := LF2Acc + LogNormHz(LF2BestHz, 1200.0, 4800.0) * LW;

    { 8. Inharmonicity: deviation of top 6 local spectral peaks from integer multiples of f0 }
    for K := 0 to 5 do
    begin
      LPeakBins[K] := -1;
      LPeakMags[K] := 0.0;
    end;
    for B := LMinBin + 1 to LMaxBin - 1 do
    begin
      if (LMag[B] >= LMag[B - 1]) and (LMag[B] > LMag[B + 1]) and (LMag[B] >= LPeakMag * 0.07) then
      begin
        LBestP := -1;
        for K := 0 to 5 do
          if (LBestP < 0) or (LPeakMags[K] < LPeakMags[LBestP]) then
            LBestP := K;
        if (LBestP >= 0) and (LMag[B] > LPeakMags[LBestP]) then
        begin
          LPeakBins[LBestP] := B;
          LPeakMags[LBestP] := LMag[B];
        end;
      end;
    end;
    LInharmSum := 0.0;
    LInharmW := 0.0;
    for K := 0 to 5 do
    begin
      if LPeakBins[K] < 0 then Continue;
      LRat := (LPeakBins[K] * LBinHz) / Max(35.0, LF0Hz);
      if LRat < 1.25 then Continue;
      LDev := Abs(LRat - Round(LRat)); // 0 = exact harmonic, 0.5 = maximally inharmonic
      LInharmSum := LInharmSum + Min(0.5, LDev) * 2.0 * LPeakMags[K];
      LInharmW := LInharmW + LPeakMags[K];
    end;
    if LInharmW > 1e-12 then
      LInharmAcc := LInharmAcc + Clamp01(LInharmSum / LInharmW) * LW;

    { 12. Grit / harmonic buzz density in presence band (500..3400 Hz, or upper bass) }
    if AHighHz <= 1100.0 then
      LThresh := LPeakMag * 0.085
    else
      LThresh := LPeakMag * 0.05;
    LGritBins := 0.0;
    LGritCount := 0.0;
    for B := LGritLo to LGritHi do
    begin
      LGritCount := LGritCount + 1.0;
      if LMag[B] >= LThresh then
        LGritBins := LGritBins + 1.0;
    end;
    if LGritCount > 0.0 then
      LGritAcc := LGritAcc + Clamp01((LGritBins / LGritCount) * 2.2) * LW;
  end;

  if (LWSum <= 1e-9) or (LGlobalPeakRms <= 1e-5) then
  begin
    Result := DefaultTimbreVector;
    Exit;
  end;

  Result.Valid := True;
  Result.EnergyRms := Sqrt(LGlobalMeanSq / ToFloat64(Max(1, LFrames)));
  Result.Centroid01 := LCentAcc / LWSum;
  Result.Spread01 := LSpreadAcc / LWSum;
  Result.Flatness01 := LFlatAcc / LWSum;
  Result.OddHarmonic01 := LOddAcc / LWSum;
  Result.HighHarmRoll01 := LHighAcc / LWSum;
  Result.FormantF101 := LF1Acc / LWSum;
  Result.FormantF201 := LF2Acc / LWSum;
  Result.Inharmonicity01 := LInharmAcc / LWSum;
  Result.Grit01 := LGritAcc / LWSum;

  { 9-10. Sample-rate & clip-length invariant AttackSharp01 & SustainRatio01:
    evaluate local onset rise time (12%->85%) and post-peak body retention
    (+140ms..+260ms after each prominent local onset peak). Identical behavior
    on single-note reference audits, multi-note solos, and full-song windows. }
  LMinPeakGap := Max(4, Round(0.24 / LStepSec));
  LSustLoOff := Max(2, Round(0.14 / LStepSec));
  LSustHiOff := Max(LSustLoOff + 1, Round(0.26 / LStepSec));
  LAtkAcc := 0.0;
  LSustAcc := 0.0;
  LPeakCount := 0;
  LLastPeakF := -LMinPeakGap;
  for F := 0 to LFrames - 1 do
  begin
    if (F - LLastPeakF < LMinPeakGap) then Continue;
    if LFrameRms[F] < LGlobalPeakRms * 0.45 then Continue;
    if (F > 0) and (LFrameRms[F] < LFrameRms[F - 1]) then Continue;
    if (F + 1 < LFrames) and (LFrameRms[F] < LFrameRms[F + 1]) then Continue;
    LPeakIdx := F;
    LLastPeakF := F;
    { Walk back to local valley or 12% of peak to measure true onset rise }
    LOnsetIdx := LPeakIdx;
    while (LOnsetIdx > 0) and (LPeakIdx - LOnsetIdx < Max(6, Round(0.25 / LStepSec))) and
          (LFrameRms[LOnsetIdx] > LFrameRms[LPeakIdx] * 0.14) and
          (LFrameRms[LOnsetIdx - 1] <= LFrameRms[LOnsetIdx] * 1.04) do
      Dec(LOnsetIdx);
    LIdx10 := LOnsetIdx;
    LIdx90 := LPeakIdx;
    for K := LOnsetIdx to LPeakIdx do
      if LFrameRms[K] >= LFrameRms[LPeakIdx] * 0.85 then
      begin
        LIdx90 := K;
        Break;
      end;
    LRiseFrames := Max(0, LIdx90 - LIdx10);
    LAtkAcc := LAtkAcc + Clamp01(1.0 - (ToFloat64(LRiseFrames) * LStepSec) / 0.14);

    LSustLocalSum := 0.0;
    LSustLocalCnt := 0.0;
    for LSustF := LPeakIdx + LSustLoOff to Min(LFrames - 1, LPeakIdx + LSustHiOff) do
    begin
      LSustLocalSum := LSustLocalSum + LFrameRms[LSustF];
      LSustLocalCnt := LSustLocalCnt + 1.0;
    end;
    if LSustLocalCnt > 0.0 then
      LSustAcc := LSustAcc + Clamp01((LSustLocalSum / LSustLocalCnt) / Max(1e-9, LFrameRms[LPeakIdx]))
    else
      LSustAcc := LSustAcc + 0.45;
    Inc(LPeakCount);
  end;
  if LPeakCount > 0 then
  begin
    Result.AttackSharp01 := LAtkAcc / ToFloat64(LPeakCount);
    Result.SustainRatio01 := LSustAcc / ToFloat64(LPeakCount);
  end
  else
  begin
    Result.AttackSharp01 := 0.55;
    Result.SustainRatio01 := 0.50;
  end;

  { 11. Modulation depth: step-normalized frame-to-frame amplitude + centroid fluctuation }
  LModRateScale := Min(2.0, Max(0.35, 0.0107 / LStepSec));
  LModSum := 0.0;
  LModCentSum := 0.0;
  LModCnt := 0.0;
  for F := 2 to LFrames - 2 do
  begin
    if (LFrameRms[F] >= LGlobalPeakRms * 0.22) and (LFrameRms[F - 1] >= LGlobalPeakRms * 0.22) then
    begin
      LModSum := LModSum + Abs(LFrameRms[F] - LFrameRms[F - 1]) / Max(1e-6, LFrameRms[F]);
      if (LFrameCent[F] > 40.0) and (LFrameCent[F - 1] > 40.0) then
        LModCentSum := LModCentSum + Abs(Ln(LFrameCent[F] / LFrameCent[F - 1]));
      LModCnt := LModCnt + 1.0;
    end;
  end;
  if LModCnt > 0.0 then
    Result.ModDepth01 := Clamp01((0.55 * (LModSum / LModCnt) * 2.2 + 0.45 * (LModCentSum / LModCnt) * 3.0) * LModRateScale)
  else
    Result.ModDepth01 := 0.10;

  ValidateTimbreVector(Result);
end;

function ExtractPercussionAuxFromMono(const AMono: array of Double;
  const ASampleRate: Integer): TPercussionAuxSignature;
var
  LFftSize, LHop, LTotal, LFrames, F, I, B, LHalf: Integer;
  LHann, LRe, LIm, LMag: TFourierValues;
  LBinHz, LFreq, LRms, LPeakRms, LTotalE, LLowE, LMetE, LWoodE, LShakerE, LJingleE, LBrushE: Double;
  LMetPeak, LMetMedSum, LMetCnt, LMetBestHz, LMetProm: Double;
  LWoodPeak, LWoodMedSum, LWoodCnt, LWoodProm: Double;
  LShakerFlatLog, LShakerFlatMean, LShakerCnt: Double;
  LJinglePeak, LJingleSum, LJingleCnt: Double;
  LFrameMet, LFrameWood, LFrameShaker, LFrameJingle, LFrameLow, LFrameBrush: Double;
  LW, LWSum, LMetHzNum, LMetHzDen: Double;
begin
  Result := DefaultPercussionAuxSignature;
  LTotal := Length(AMono);
  if ASampleRate >= 36000 then LFftSize := 2048
  else LFftSize := 1024;
  LHop := LFftSize div 4;
  if (ASampleRate < 8000) or (LTotal < LFftSize) then Exit;

  LHalf := LFftSize div 2;
  LBinHz := ToFloat64(ASampleRate) / ToFloat64(LFftSize);
  SetLength(LHann, LFftSize);
  for I := 0 to LFftSize - 1 do
    LHann[I] := PeriodicHannWeight(I, LFftSize);

  LFrames := 1 + (LTotal - LFftSize) div LHop;
  if LFrames > 180 then LFrames := 180;
  SetLength(LRe, LFftSize);
  SetLength(LIm, LFftSize);
  SetLength(LMag, LHalf);

  LPeakRms := 0.0;
  LWSum := 0.0;
  LMetHzNum := 0.0;
  LMetHzDen := 0.0;
  LFrameMet := 0.0;
  LFrameWood := 0.0;
  LFrameShaker := 0.0;
  LFrameJingle := 0.0;
  LFrameLow := 0.0;
  LFrameBrush := 0.0;

  for F := 0 to LFrames - 1 do
  begin
    I := F * LHop;
    if LTotal > LFftSize + (LFrames - 1) * LHop then
      I := Round(ToFloat64(F) * ToFloat64(LTotal - LFftSize) / ToFloat64(Max(1, LFrames - 1)));
    LRms := 0.0;
    for B := 0 to LFftSize - 1 do
    begin
      LRe[B] := AMono[I + B] * LHann[B];
      LIm[B] := 0.0;
      LRms := LRms + AMono[I + B] * AMono[I + B];
    end;
    LRms := Sqrt(LRms / ToFloat64(LFftSize));
    if LRms > LPeakRms then LPeakRms := LRms;
    if LRms < 1e-4 then Continue;

    Fourier(LRe, LIm, False);

    LTotalE := 1e-12;
    LLowE := 0.0;
    LMetE := 0.0;
    LWoodE := 0.0;
    LShakerE := 0.0;
    LJingleE := 0.0;
    LBrushE := 0.0;

    LMetPeak := 0.0; LMetMedSum := 0.0; LMetCnt := 0.0; LMetBestHz := 720.0;
    LWoodPeak := 0.0; LWoodMedSum := 0.0; LWoodCnt := 0.0;
    LShakerFlatLog := 0.0; LShakerFlatMean := 0.0; LShakerCnt := 0.0;
    LJinglePeak := 0.0; LJingleSum := 0.0; LJingleCnt := 0.0;

    for B := 1 to LHalf - 1 do
    begin
      LMag[B] := Sqrt(LRe[B] * LRe[B] + LIm[B] * LIm[B]);
      LFreq := B * LBinHz;
      LTotalE := LTotalE + LMag[B] * LMag[B];
      if (LFreq >= 38.0) and (LFreq <= 165.0) then
        LLowE := LLowE + LMag[B] * LMag[B];
      if (LFreq >= 460.0) and (LFreq <= 1450.0) then
      begin
        LMetE := LMetE + LMag[B] * LMag[B];
        LMetMedSum := LMetMedSum + LMag[B];
        LMetCnt := LMetCnt + 1.0;
        if LMag[B] > LMetPeak then
        begin
          LMetPeak := LMag[B];
          LMetBestHz := LFreq;
        end;
      end;
      if (LFreq >= 1350.0) and (LFreq <= 3400.0) then
      begin
        LWoodE := LWoodE + LMag[B] * LMag[B];
        LWoodMedSum := LWoodMedSum + LMag[B];
        LWoodCnt := LWoodCnt + 1.0;
        if LMag[B] > LWoodPeak then
          LWoodPeak := LMag[B];
      end;
      if (LFreq >= 1800.0) and (LFreq <= 6500.0) then
        LBrushE := LBrushE + LMag[B] * LMag[B];
      if (LFreq >= 4200.0) and (LFreq <= Min(11500.0, ASampleRate * 0.45)) then
      begin
        LShakerE := LShakerE + LMag[B] * LMag[B];
        LShakerFlatLog := LShakerFlatLog + Ln(Max(1e-12, LMag[B]));
        LShakerFlatMean := LShakerFlatMean + LMag[B];
        LShakerCnt := LShakerCnt + 1.0;
      end;
      if (LFreq >= 5500.0) and (LFreq <= Min(12000.0, ASampleRate * 0.45)) then
      begin
        LJingleE := LJingleE + LMag[B] * LMag[B];
        LJingleSum := LJingleSum + LMag[B];
        LJingleCnt := LJingleCnt + 1.0;
        if LMag[B] > LJinglePeak then
          LJinglePeak := LMag[B];
      end;
    end;

    LW := LRms;
    LWSum := LWSum + LW;
    LFrameLow := LFrameLow + Clamp01(Sqrt(LLowE / LTotalE) * 1.25) * LW;

    { Narrowband metallic bell / cowbell prominence in 460..1450 Hz }
    if (LMetCnt > 2.0) and (LMetMedSum > 1e-9) then
    begin
      LMetProm := Clamp01(((LMetPeak / (LMetMedSum / LMetCnt)) - 2.6) / 6.0);
      LFrameMet := LFrameMet + Clamp01(LMetProm * Sqrt(LMetE / LTotalE) * 2.1) * LW;
      LMetHzNum := LMetHzNum + LMetBestHz * LMetProm * LW;
      LMetHzDen := LMetHzDen + LMetProm * LW;
    end;

    { Narrowband dry woody click / clave prominence in 1350..3400 Hz }
    if (LWoodCnt > 2.0) and (LWoodMedSum > 1e-9) then
    begin
      LWoodProm := Clamp01(((LWoodPeak / (LWoodMedSum / LWoodCnt)) - 2.4) / 5.5);
      LFrameWood := LFrameWood + Clamp01(LWoodProm * Sqrt(LWoodE / LTotalE) * 2.2) * LW;
    end;

    { High-frequency flat granular shaker vs sparkly tambourine/bell }
    if (LShakerCnt > 4.0) and (LShakerFlatMean > 1e-9) then
    begin
      LMetProm := Exp(LShakerFlatLog / LShakerCnt) / (LShakerFlatMean / LShakerCnt);
      LFrameShaker := LFrameShaker + Clamp01(Sqrt(LShakerE / LTotalE) * Power(Max(0.0, LMetProm), 0.45) * 1.9) * LW;
      LFrameBrush := LFrameBrush + Clamp01(Sqrt(LBrushE / LTotalE) * Power(Max(0.0, LMetProm), 0.42) * 1.7) * LW;
    end;
    if (LJingleCnt > 4.0) and (LJingleSum > 1e-9) then
    begin
      LMetProm := Clamp01(((LJinglePeak / (LJingleSum / LJingleCnt)) - 2.2) / 5.0);
      LFrameJingle := LFrameJingle + Clamp01(LMetProm * Sqrt(LJingleE / LTotalE) * 2.4) * LW;
    end;
  end;

  if (LWSum <= 1e-9) or (LPeakRms <= 1e-4) then
  begin
    Result := DefaultPercussionAuxSignature;
    Exit;
  end;

  Result.Valid := True;
  Result.Metallic01 := LFrameMet / LWSum;
  if LMetHzDen > 1e-9 then Result.MetallicHz := LMetHzNum / LMetHzDen
  else Result.MetallicHz := 720.0;
  Result.WoodClick01 := LFrameWood / LWSum;
  Result.Shaker01 := LFrameShaker / LWSum;
  Result.Jingle01 := LFrameJingle / LWSum;
  Result.LowPunch01 := LFrameLow / LWSum;
  Result.BrushAir01 := LFrameBrush / LWSum;
  ValidatePercussionAuxSignature(Result);
end;

function NaturalAuditMidiNote(const ARecipe: TInstrumentRecipe): Integer;
begin
  if (ARecipe.Id = 'didgeridoo') or (ARecipe.Id = 'tuba') or (ARecipe.Id = 'sub-bass') or
     (ARecipe.Id = 'analog-bass') or (ARecipe.Id = 'upright-bass') or (ARecipe.Id = 'guitarron') or
     (ARecipe.Id = 'timpani') or (ARecipe.Id = 'taiko-pitched') or (ARecipe.Id = 'powwow-drum') or
     (ARecipe.Id = 'overtone-chant') or (ARecipe.Id = 'bassoon') or (ARecipe.Id = 'bass-clarinet') then
    Result := 43 // G2
  else if (irBass in ARecipe.Roles) and not (irLead in ARecipe.Roles) then
    Result := 45 // A2
  else if (ARecipe.Id = 'piccolo') or (ARecipe.Id = 'shinobue') or (ARecipe.Id = 'charango') then
    Result := 76 // E5
  else if (ARecipe.Id = 'concert-flute') or (ARecipe.Id = 'bansuri') or (ARecipe.Id = 'quena') then
    Result := 72 // C5
  else if (ARecipe.Id = 'cowbell') or (ARecipe.Id = 'tubular-bells') or (ARecipe.Id = 'celesta') then
    Result := 69 // A4
  else if (ARecipe.Id = 'grand-piano') or (ARecipe.Id = 'upright-piano') or (ARecipe.Id = 'rhodes-ep') then
    Result := 60 // C4
  else if (irHarmony in ARecipe.Roles) and not (irLead in ARecipe.Roles) then
    Result := 57 // A3
  else
    Result := 64; // E4
end;

function PortableTanh(const AX: Double): Double;
var
  LE: Double;
begin
  if AX > 18.0 then Exit(1.0);
  if AX < -18.0 then Exit(-1.0);
  if AX >= 0.0 then
  begin
    LE := Exp(-2.0 * AX);
    Result := (1.0 - LE) / (1.0 + LE);
  end
  else
  begin
    LE := Exp(2.0 * AX);
    Result := (LE - 1.0) / (LE + 1.0);
  end;
end;

function RenderInstrumentMonoAudit(const ARecipe: TInstrumentRecipe): TFourierValues;
var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LNote, LFrames, I: Integer;
  LDrive, LAsym, LAsymBias, LCabA, LLp1, LLp2, LX, LPeak: Double;
begin
  Result := nil;
  LEngine := TPythianSynthEngine.Create(FingerprintSampleRate, 1, 731, 32);
  try
    LEngine.LoadRecipe(0, ARecipe);
    LNote := NaturalAuditMidiNote(ARecipe);
    { Pad onset by 60 ms so reference fingerprints pass through the exact same
      FFT window onset geometry as multi-note real recordings. }
    LEngine.ScheduleNote(0, LNote, 106, 0.06, 0.42);
    LClip := LEngine.RenderClip(0.64);
    try
      LFrames := LClip.FrameCount;
      SetLength(Result, LFrames);
      for I := 0 to LFrames - 1 do
        Result[I] := 0.5 * (LClip.SampleAt(I, 0) + LClip.SampleAt(I, 1));
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
  { Calibrate electric-driven pickup models (picked-rock-bass, crunch-guitar,
    fuzz-guitar) through their natural tube-amp/cabinet saturation stage so
    their reference fingerprints reflect real amplified guitar/bass grit,
    sustain compression, and speaker midrange rather than dry DI plucks. }
  if (ARecipe.MixClass = imcElectricDriven) and (Length(Result) > 0) then
  begin
    LPeak := 0.0;
    for I := 0 to High(Result) do
      if Abs(Result[I]) > LPeak then LPeak := Abs(Result[I]);
    if LPeak > 1e-5 then
    begin
      if irBass in ARecipe.Roles then
      begin
        LDrive := 2.4;
        LAsym := 0.12;
        LCabA := 1.0 - Exp(-2.0 * Pi * 2400.0 / ToFloat64(FingerprintSampleRate));
      end
      else if ARecipe.Id = 'fuzz-guitar' then
      begin
        LDrive := 4.8;
        LAsym := 0.20;
        LCabA := 1.0 - Exp(-2.0 * Pi * 4200.0 / ToFloat64(FingerprintSampleRate));
      end
      else
      begin
        LDrive := 3.2;
        LAsym := 0.14;
        LCabA := 1.0 - Exp(-2.0 * Pi * 3800.0 / ToFloat64(FingerprintSampleRate));
      end;
      LAsymBias := PortableTanh(LAsym);
      LLp1 := 0.0;
      LLp2 := 0.0;
      for I := 0 to High(Result) do
      begin
        LX := (Result[I] / LPeak) * LDrive;
        LX := PortableTanh(LX + LAsym) - LAsymBias;
        LLp1 := LLp1 + LCabA * (LX - LLp1);
        LLp2 := LLp2 + LCabA * (LLp1 - LLp2);
        Result[I] := LLp2 * 0.48;
      end;
    end;
  end;
end;

function MeasureInstrumentRecipeFingerprint(const ARecipe: TInstrumentRecipe): TInstrumentFingerprint;
var
  LMono: TFourierValues;
begin
  Result := Default(TInstrumentFingerprint);
  Result.Id := String(ARecipe.Id);
  Result.Caption := String(ARecipe.Caption);
  Result.Category := ARecipe.Category;
  Result.MixClass := ARecipe.MixClass;
  Result.Roles := ARecipe.Roles;
  LMono := RenderInstrumentMonoAudit(ARecipe);
  Result.Vector := ExtractTimbreVectorFromMono(LMono, FingerprintSampleRate, 35.0, 9500.0);
end;

function MeasurePercussionKitFingerprint(const ACharacter: TPercussionCharacter): TPercussionKitFingerprint;
var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LMono: TFourierValues;
  LFrames, I: Integer;
begin
  Result := Default(TPercussionKitFingerprint);
  Result.Character := ACharacter;
  Result.Key := PercussionCharacterKey(ACharacter);
  Result.LabelText := PercussionCharacterLabel(ACharacter);

  LEngine := TPythianSynthEngine.Create(FingerprintSampleRate, 1, 731, 64);
  try
    LEngine.SetDrumCharacter(ACharacter);
    { Standard 1-second 8th-note mini-groove exercising Kick, Snare, Hat, Rim, Ride, Tom }
    LEngine.ScheduleDrum(pkKick, 108, 0.000);
    LEngine.ScheduleDrum(pkClosedHat, 76, 0.000);
    LEngine.ScheduleDrum(pkClosedHat, 70, 0.125);
    LEngine.ScheduleDrum(pkSnare, 104, 0.250);
    LEngine.ScheduleDrum(pkClosedHat, 74, 0.250);
    LEngine.ScheduleDrum(pkRim, 86, 0.375);
    LEngine.ScheduleDrum(pkKick, 106, 0.500);
    LEngine.ScheduleDrum(pkOpenHat, 88, 0.500);
    LEngine.ScheduleDrum(pkRide, 84, 0.625);
    LEngine.ScheduleDrum(pkSnare, 108, 0.750);
    LEngine.ScheduleDrum(pkClosedHat, 74, 0.750);
    LEngine.ScheduleDrum(pkTom, 92, 0.875);
    LClip := LEngine.RenderClip(1.10);
    try
      LFrames := LClip.FrameCount;
      SetLength(LMono, LFrames);
      for I := 0 to LFrames - 1 do
        LMono[I] := 0.5 * (LClip.SampleAt(I, 0) + LClip.SampleAt(I, 1));
      Result.Vector := ExtractTimbreVectorFromMono(LMono, FingerprintSampleRate, 35.0, 9500.0);
      Result.Aux := ExtractPercussionAuxFromMono(LMono, FingerprintSampleRate);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
end;

function BuiltInInstrumentFingerprints: TInstrumentFingerprints;
var
  LRecipes: TInstrumentRecipes;
  I: Integer;
begin
  if not GInstFingerprintsReady then
  begin
    LRecipes := BuiltInInstrumentRecipes;
    SetLength(GInstFingerprints, Length(LRecipes));
    for I := 0 to High(LRecipes) do
      GInstFingerprints[I] := MeasureInstrumentRecipeFingerprint(LRecipes[I]);
    GInstFingerprintsReady := True;
  end;
  Result := Copy(GInstFingerprints);
end;

function BuiltInPercussionKitFingerprints: TPercussionKitFingerprints;
var
  C: TPercussionCharacter;
  I: Integer;
begin
  if not GKitFingerprintsReady then
  begin
    SetLength(GKitFingerprints, Ord(High(TPercussionCharacter)) - Ord(Low(TPercussionCharacter)) + 1);
    I := 0;
    for C := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    begin
      GKitFingerprints[I] := MeasurePercussionKitFingerprint(C);
      Inc(I);
    end;
    GKitFingerprintsReady := True;
  end;
  Result := Copy(GKitFingerprints);
end;

function TimbreVectorDistancePoly(const ALeft, ARight: TTimbreVector;
  const AIsPercussion: Boolean; const AMixDensity01: Double): Double;
var
  DSum, LWScale, WSum: Double;
  procedure AddDim(const A, B, W: Double);
  var
    D: Double;
  begin
    D := A - B;
    DSum := DSum + W * D * D;
    WSum := WSum + W;
  end;
begin
  if (not ALeft.Valid) or (not ARight.Valid) then Exit(4.0);
  if AMixDensity01 <= 1e-6 then
    Exit(TimbreVectorDistance(ALeft, ARight, AIsPercussion));
  DSum := 0.0;
  WSum := 0.0;
  LWScale := Clamp01(AMixDensity01);
  if AIsPercussion then
  begin
    AddDim(ALeft.Centroid01, ARight.Centroid01, 1.50);
    AddDim(ALeft.Spread01, ARight.Spread01, 1.15);
    AddDim(ALeft.Flatness01, ARight.Flatness01, 1.40 * (1.0 - 0.68 * LWScale));
    AddDim(ALeft.HighHarmRoll01, ARight.HighHarmRoll01, 1.30);
    AddDim(ALeft.FormantF101, ARight.FormantF101, 1.10);
    AddDim(ALeft.FormantF201, ARight.FormantF201, 1.00);
    AddDim(ALeft.Inharmonicity01, ARight.Inharmonicity01, 1.15);
    AddDim(ALeft.AttackSharp01, ARight.AttackSharp01, 1.50 * (1.0 - 0.45 * LWScale));
    AddDim(ALeft.SustainRatio01, ARight.SustainRatio01, 1.30 * (1.0 - 0.72 * LWScale));
    AddDim(ALeft.Grit01, ARight.Grit01, 1.25);
  end
  else
  begin
    AddDim(ALeft.Centroid01, ARight.Centroid01, 1.70);
    AddDim(ALeft.Spread01, ARight.Spread01, 0.95);
    AddDim(ALeft.Flatness01, ARight.Flatness01, 1.25 * (1.0 - 0.62 * LWScale));
    AddDim(ALeft.OddHarmonic01, ARight.OddHarmonic01, 1.25);
    AddDim(ALeft.HighHarmRoll01, ARight.HighHarmRoll01, 1.40);
    AddDim(ALeft.FormantF101, ARight.FormantF101, 1.15);
    AddDim(ALeft.FormantF201, ARight.FormantF201, 1.20);
    AddDim(ALeft.Inharmonicity01, ARight.Inharmonicity01, 1.15 * (1.0 - 0.35 * LWScale));
    AddDim(ALeft.AttackSharp01, ARight.AttackSharp01, 1.55 * (1.0 - 0.52 * LWScale));
    AddDim(ALeft.SustainRatio01, ARight.SustainRatio01, 1.55 * (1.0 - 0.65 * LWScale));
    AddDim(ALeft.ModDepth01, ARight.ModDepth01, 1.00);
    AddDim(ALeft.Grit01, ARight.Grit01, 1.65);
  end;
  Result := Sqrt(DSum / Max(1.0, WSum * 0.80));
end;

function ScoreCatalogInstrumentsForBand(const AObserved: TTimbreVector;
  const ARole: TInstrumentRole; const ATopK: Integer;
  const ATemperature: Double): TInstrumentMatches;
begin
  Result := ScoreCatalogInstrumentsForContext(AObserved, DefaultFullMixAcousticContext,
    ARole, ATopK, ATemperature);
end;

function FullMixGuitarDrive01(const AContext: TFullMixAcousticContext): Double;
var
  LFuzzAbove, LGritAbove, LSubSynthDamp: Double;
begin
  if not AContext.Valid then Exit(0.0);
  { Physical mid-band guitar-amp wall drive: preserves full sensitivity on
    moderate 2-second rock windows (GuitarFuzz01 >= 0.15, low sub-bass) while
    cleanly attenuating to ~0 when electronic sub-bass or sequenced 16th pulse
    dominates without a mid-band guitar fuzz wall. }
  LFuzzAbove := Clamp01((AContext.GuitarFuzz01 - 0.04) / 0.16);
  LGritAbove := Clamp01((AContext.Grit01 - 0.16) / 0.26);
  LSubSynthDamp := Clamp01(1.0 -
    Clamp01((AContext.SubWeight01 - 0.50) / 0.22) * 0.85 *
    Clamp01((0.20 - AContext.GuitarFuzz01) / 0.09) -
    Clamp01((AContext.SubBeatDrive01 - 0.30) / 0.32) * 0.55 *
    Clamp01((0.22 - AContext.GuitarFuzz01) / 0.10));
  Result := Clamp01((0.62 * LFuzzAbove + 0.38 * LGritAbove) * LSubSynthDamp);
end;

function ScoreCatalogInstrumentsForContext(const AObserved: TTimbreVector;
  const AContext: TFullMixAcousticContext; const ARole: TInstrumentRole;
  const ATopK: Integer; const ATemperature: Double): TInstrumentMatches;
var
  LFps: TInstrumentFingerprints;
  LAll: TInstrumentMatches;
  I, J, LCount, LOutCount: Integer;
  LTmp: TInstrumentMatch;
  LMinDist, LTemp, LSumExp, LDist: Double;
  LMixDensity, LGlobalDrive, LBandDrive, LPure01, LSynth01, LAmbient01, LClassPen: Double;
  LEffObs: TTimbreVector;
  LSoftTonal, LSoftSustained: Double;
begin
  Result := nil;
  if not AObserved.Valid then Exit;
  LFps := BuiltInInstrumentFingerprints;
  LCount := 0;
  SetLength(LAll, Length(LFps));

  LMixDensity := 0.0;
  LGlobalDrive := 0.0;
  LBandDrive := 0.0;
  LPure01 := 0.5;
  LSynth01 := 0.0;
  LAmbient01 := 0.0;
  LSoftTonal := 0.0;
  LSoftSustained := 0.0;
  LEffObs := AObserved;
  if AContext.Valid then
  begin
    LMixDensity := Clamp01(
      0.42 * (1.0 - AContext.HarmonicPurity01) +
      0.33 * (1.0 - Min(1.0, AContext.DynamicRange01 * 1.6)) +
      0.25 * AContext.DrumPresence01);
    LGlobalDrive := FullMixGuitarDrive01(AContext);
    if ARole = irBass then
      LBandDrive := Clamp01(0.85 * LGlobalDrive + 0.15 * Clamp01((AObserved.Grit01 - 0.14) / 0.36))
    else
      LBandDrive := Clamp01(0.82 * LGlobalDrive + 0.18 * Clamp01((AObserved.Grit01 - 0.14) / 0.36));
    { HPSS harmonic median smoothing attenuates broadband fuzz grit in sub-bands
      relative to the pre-HPSS mix Grit01; restore measured mix grit on dense
      driven mixes so saturated guitars compare apples-to-apples with references. }
    if (LGlobalDrive > 0.35) and (AContext.Grit01 > LEffObs.Grit01) then
      LEffObs.Grit01 := LEffObs.Grit01 + (AContext.Grit01 - LEffObs.Grit01) * LGlobalDrive;
    LPure01 := Clamp01(
      0.52 * AContext.HarmonicPurity01 +
      0.28 * AContext.DynamicRange01 +
      0.20 * (1.0 - AContext.Grit01));
    { A dark, pitched sustain is a poor indicator of an electronic bass
      oscillator. Require low-band modulation before counting bass weight. }
    LSoftTonal := Clamp01((AContext.HarmonicPurity01 - 0.40) / 0.35) *
      (1.0 - AContext.Brightness01) * (1.0 - AContext.DrumPresence01) *
      AContext.AttackSoftness01;
    LSynth01 := Clamp01(
      0.46 * Clamp01((AContext.SubWeight01 - 0.42) / 0.30) *
        Clamp01(Max(AContext.SubBeatDrive01, AContext.DrumPresence01) / 0.30) +
      0.28 * Clamp01((AContext.SubBeatDrive01 - 0.18) / 0.42) +
      0.16 * Clamp01((0.58 - AContext.HarmonicPurity01) / 0.35) +
      0.10 * Clamp01((0.16 - AContext.CymbalWash01) / 0.16)) *
      Clamp01(1.0 - LGlobalDrive * 1.15);
    LAmbient01 := Clamp01(
      0.48 * AContext.SpaceTail01 +
      0.32 * AContext.AttackSoftness01 +
      0.20 * (1.0 - AContext.DrumPresence01)) * Clamp01(1.0 - LGlobalDrive * 1.20);
    { Universal soft-attack sustained-envelope indicator (works even over an
      active drum groove): high AttackSoftness01 + low Pluckiness01 + low drive. }
    LSoftSustained := Clamp01((AContext.AttackSoftness01 - 0.60) / 0.28) *
      Clamp01((0.24 - AContext.Pluckiness01) / 0.16) *
      Clamp01(1.0 - LGlobalDrive * 1.15);
  end;

  for I := 0 to High(LFps) do
  begin
    if not (ARole in LFps[I].Roles) then Continue;
    if not LFps[I].Vector.Valid then Continue;
    LAll[LCount].InstrumentId := LFps[I].Id;
    LAll[LCount].Caption := LFps[I].Caption;
    LAll[LCount].Category := LFps[I].Category;
    LAll[LCount].MixClass := LFps[I].MixClass;
    if AContext.Valid then
    begin
      LDist := TimbreVectorDistancePoly(LEffObs, LFps[I].Vector, ARole = irPercussive, LMixDensity);
      LClassPen := 0.0;
      case LFps[I].MixClass of
        imcElectricDriven:
          { Driven electric guitars/bass match high physical guitar-amp drive;
            strongly discouraged on clean acoustic or sub-heavy electronic synth mixes. }
          LClassPen := 0.34 * (1.0 - LBandDrive) * Clamp01(0.35 + LPure01) +
            0.26 * Max(0.0, LSynth01 - 0.35);
        imcElectricClean:
        begin
          LClassPen := 0.42 * Max(0.0, LBandDrive - 0.22) + 0.22 * Max(0.0, LSynth01 - 0.42);
          if (LFps[I].Category = icGuitarPlucked) and (LSynth01 > 0.50) and (AContext.Pluckiness01 < 0.22) then
            LClassPen := LClassPen + 0.10 * (LSynth01 - 0.50) * Clamp01((0.22 - AContext.Pluckiness01) / 0.14);
          if (LPure01 > 0.72) and (AContext.DrumPresence01 < 0.15) then
            LClassPen := LClassPen + 0.08 * (LPure01 - 0.60);
        end;
        imcAcousticNatural:
        begin
          LClassPen := 0.52 * LBandDrive + 0.32 * Max(0.0, LSynth01 - 0.30);
        end;
        imcElectronicSynth:
        begin
          LClassPen := 0.30 * LGlobalDrive;
          if (LPure01 > 0.55) and (LSynth01 < 0.30) then
            LClassPen := LClassPen + 0.20 * Max(0.0, LPure01 - 0.45);
        end;
        imcAmbientPad:
        begin
          LClassPen := 0.36 * LGlobalDrive;
          if (LFps[I].Category in [icVocalChoir, icWorldIndigenous]) then
            LClassPen := LClassPen + 0.34 * Max(0.0, LSynth01 - 0.18);
          if (AContext.DrumPresence01 > 0.30) and (LAmbient01 < 0.35) and (LSynth01 < 0.45) then
            LClassPen := LClassPen + 0.18 * Max(0.0, AContext.DrumPresence01 - 0.25);
          { Slow ambient pads/choirs should not overtake crisp rhythmic leads when
            the measured high band has articulated attacks and the mix is not soft/sustained. }
          if (ARole = irLead) and (LSoftSustained < 0.45) and
             ((AObserved.AttackSharp01 > 0.22) or (AContext.DrumPresence01 >= 0.28)) then
            LClassPen := LClassPen +
              (1.0 - LSoftSustained) *
              (0.16 * Clamp01((AObserved.AttackSharp01 - 0.18) / 0.30) +
               0.12 * Clamp01((AContext.DrumPresence01 - 0.24) / 0.36));
        end;
      end;
      { In full-band mixes with measured drums, dedicated bass instruments (icBass)
        anchor the low register rather than keyboard/synth-lead left-hand overlap,
        while drumless solo pieces (piano/organ/harp) keep zero penalty. }
      if (ARole = irBass) and (AContext.DrumPresence01 >= 0.22) and (LFps[I].Category <> icBass) then
        LClassPen := LClassPen + 0.26 * Clamp01(AContext.DrumPresence01 * 1.5);
      if (ARole = irBass) and (LFps[I].Category = icElectronicSynth) and (LSynth01 >= 0.35) then
        LClassPen := LClassPen + 0.16 * Clamp01((LSynth01 - 0.30) / 0.45);
      { When the low-end context is soft and sustained (soft attacks, low pluck,
        low distortion), non-bass synth leads (icElectronicSynth) should not
        displace dedicated bass voices even on sparse or drumless mixes. }
      if (ARole = irBass) and (LFps[I].Category = icElectronicSynth) and (LSoftSustained > 0.01) then
        LClassPen := LClassPen + 0.24 * LSoftSustained *
          (0.60 + 0.40 * Clamp01((LFps[I].Vector.Centroid01 - AObserved.Centroid01) / 0.30));
      { For electronic sub-heavy low end (high SubWeight, low drive), favor
        electronic/sub bass over acoustic slap/picked basses. }
      if (ARole = irBass) and (LSynth01 > 0.45) and (LFps[I].MixClass <> imcElectronicSynth) then
        LClassPen := LClassPen + 0.18 * (LSynth01 - 0.32);
      { In a sparse, dark mix the measured noise and modulation floors
        are useful upper bounds on individual voices. A penetrating or
        strongly beating voice cannot hide behind other parts here. }
      LClassPen := LClassPen + LSoftTonal * (
        Max(0.0, LFps[I].Vector.Grit01 - AObserved.Grit01) +
        0.7 * Max(0.0, LFps[I].Vector.ModDepth01 - AObserved.ModDepth01) +
        0.6 * Max(0.0, LFps[I].Vector.Centroid01 - AObserved.Centroid01) +
        Max(0.0, LFps[I].Vector.SustainRatio01 - AObserved.SustainRatio01 +
          IfThen(ARole = irBass, 0.0, AContext.SpaceTail01 * AObserved.AttackSharp01 * 0.65)));
      { Fast pulses with short, distinct attacks need space before the
        following onset. Long sustained leads can mask those gaps. }
      if ARole = irLead then
        LClassPen := LClassPen + 0.24 * AContext.SubBeatDrive01 *
          AContext.Pluckiness01 * Max(0.0, LFps[I].Vector.SustainRatio01 -
          AObserved.SustainRatio01);
      { Symmetric inverse: when the source exhibits soft attacks, minimal pluck,
        and sustained harmonic tails, penalize sharp short-decay plucks that
        contradict the measured envelope (zero genre branches). }
      if (ARole in [irHarmony, irLead]) and (LSoftSustained > 0.01) then
        LClassPen := LClassPen + LSoftSustained * (
          0.32 * Max(0.0, AObserved.SustainRatio01 - LFps[I].Vector.SustainRatio01) +
          0.26 * Clamp01((LFps[I].Vector.AttackSharp01 - 0.42) / 0.45) +
          0.16 * Clamp01((LFps[I].Vector.Centroid01 - AObserved.Centroid01 - 0.10) / 0.35));
      LDist := Max(0.0, LDist + LClassPen);
    end
    else
      LDist := TimbreVectorDistance(AObserved, LFps[I].Vector, ARole = irPercussive);
    LAll[LCount].Distance := LDist;
    LAll[LCount].Probability := 0.0;
    Inc(LCount);
  end;
  SetLength(LAll, LCount);
  if LCount = 0 then Exit;

  { Sort ascending by Distance (deterministic tie-break by InstrumentId) }
  for I := 0 to LCount - 2 do
    for J := I + 1 to LCount - 1 do
      if (LAll[J].Distance < LAll[I].Distance) or
         ((Abs(LAll[J].Distance - LAll[I].Distance) <= 1e-12) and
          (LAll[J].InstrumentId < LAll[I].InstrumentId)) then
      begin
        LTmp := LAll[I];
        LAll[I] := LAll[J];
        LAll[J] := LTmp;
      end;

  LOutCount := LCount;
  if (ATopK > 0) and (ATopK < LOutCount) then
    LOutCount := ATopK;
  SetLength(Result, LOutCount);
  LMinDist := LAll[0].Distance;
  LTemp := Max(0.05, ATemperature);
  LSumExp := 0.0;
  for I := 0 to LOutCount - 1 do
  begin
    Result[I] := LAll[I];
    Result[I].Probability := Exp(-(Result[I].Distance - LMinDist) / LTemp);
    LSumExp := LSumExp + Result[I].Probability;
  end;
  if LSumExp > 1e-12 then
    for I := 0 to LOutCount - 1 do
      Result[I].Probability := Result[I].Probability / LSumExp;
end;

function ScorePercussionKitsForBand(const AObserved: TTimbreVector;
  const AAux: TPercussionAuxSignature;
  const ATemperature: Double): TPercussionKitMatches;
begin
  Result := ScorePercussionKitsForContext(AObserved, AAux, DefaultFullMixAcousticContext, ATemperature);
end;

function ScorePercussionKitsForContext(const AObserved: TTimbreVector;
  const AAux: TPercussionAuxSignature; const AContext: TFullMixAcousticContext;
  const ATemperature: Double): TPercussionKitMatches;
var
  LFps: TPercussionKitFingerprints;
  I, J, LCount: Integer;
  LTmp: TPercussionKitMatch;
  LDist, LAuxD, LMinDist, LTemp, LSumExp: Double;
  LStemBleed, LDrive01, LPure01, LSynthSub01, LKitPen: Double;
begin
  Result := nil;
  if not AObserved.Valid then Exit;
  LFps := BuiltInPercussionKitFingerprints;
  LCount := Length(LFps);
  if LCount = 0 then Exit;

  LStemBleed := 0.0;
  LDrive01 := 0.0;
  LPure01 := 0.5;
  LSynthSub01 := 0.0;
  if AContext.Valid then
  begin
    LStemBleed := Clamp01((AObserved.SustainRatio01 - 0.30) / 0.42);
    LDrive01 := FullMixGuitarDrive01(AContext);
    LPure01 := Clamp01(0.55 * AContext.HarmonicPurity01 + 0.25 * AContext.DynamicRange01 +
      0.20 * (1.0 - AContext.Grit01));
    LSynthSub01 := Clamp01((AContext.SubWeight01 - 0.48) / 0.24) * Clamp01((0.25 - LDrive01) / 0.25);
  end;

  SetLength(Result, LCount);
  for I := 0 to LCount - 1 do
  begin
    if AContext.Valid then
      LDist := TimbreVectorDistancePoly(AObserved, LFps[I].Vector, True, LStemBleed)
    else
      LDist := TimbreVectorDistance(AObserved, LFps[I].Vector, True);
    if AAux.Valid and LFps[I].Aux.Valid then
    begin
      LAuxD := Sqrt((
        Sqr(AAux.LowPunch01 - LFps[I].Aux.LowPunch01) * 1.6 +
        Sqr(AAux.BrushAir01 - LFps[I].Aux.BrushAir01) * 1.4 +
        Sqr(AAux.WoodClick01 - LFps[I].Aux.WoodClick01) * 1.2 +
        Sqr(AAux.Shaker01 - LFps[I].Aux.Shaker01) * 1.0 +
        Sqr(AAux.Jingle01 - LFps[I].Aux.Jingle01) * 0.9) / 6.1);
      if AContext.Valid then
        LDist := 0.56 * LDist + 0.44 * LAuxD
      else
        LDist := 0.72 * LDist + 0.28 * LAuxD;
    end;
    if AContext.Valid then
    begin
      LKitPen := 0.0;
      case LFps[I].Character of
        pcLiveRock:
        begin
          { Live rock kit aligns with driven guitar saturation, punchy low end, and cymbal energy;
            discouraged on sub-heavy electronic mixes with low guitar-amp wall drive. }
          LKitPen := 0.24 * Max(0.0, 0.35 - LDrive01) * Max(0.0, 0.22 - AContext.CymbalWash01) * 3.0 +
            0.20 * Clamp01((AContext.SubWeight01 - 0.52) / 0.24) * Clamp01((0.20 - LDrive01) / 0.20);
          if (LDrive01 > 0.45) and (AAux.LowPunch01 > 0.45) then
            LKitPen := LKitPen - 0.14 * LDrive01;
        end;
        pcRichStudio:
        begin
          LKitPen := 0.06 * Max(0.0, LDrive01 - 0.65) + 0.08 * AAux.BrushAir01;
        end;
        pcBrushedJazz:
        begin
          LKitPen := 0.34 * LDrive01 + 0.18 * Max(0.0, 0.18 - AAux.BrushAir01) * 3.0;
          if (AAux.BrushAir01 > 0.22) and (LDrive01 < 0.20) then
            LKitPen := LKitPen - 0.14 * AAux.BrushAir01;
        end;
        pcWorldHand:
        begin
          { Acoustic hand drums belong to low-drive, non-sub-heavy acoustic grooves;
            electronic sub-heavy synth mixes must never be hijacked by hand percussion
            just because claps/rims register upper-mid click transients. }
          LKitPen := 0.32 * LDrive01 + 0.16 * Max(0.0, AContext.CymbalWash01 - 0.14) +
            0.30 * LSynthSub01;
          if (AAux.WoodClick01 + AAux.Shaker01 > 0.30) and (LDrive01 < 0.20) and (LSynthSub01 < 0.35) then
            LKitPen := LKitPen - 0.14 * Clamp01(AAux.WoodClick01 + AAux.Shaker01);
        end;
        pcOrchestral:
        begin
          { Orchestral percussion belongs to high-purity spacious acoustic mixes,
            never saturated fuzz/rock full-mix HPSS bleed or sub-heavy electronic
            grooves. }
          LKitPen := 0.42 * LDrive01 + 0.22 * Max(0.0, AContext.DrumPresence01 - 0.30) +
            0.16 * Max(0.0, 0.55 - LPure01) + 0.32 * LSynthSub01;
          if (LPure01 > 0.65) and (AContext.SpaceTail01 > 0.45) and (LDrive01 < 0.12) and
             (LSynthSub01 < 0.35) then
            LKitPen := LKitPen - 0.12 * LPure01;
        end;
        pcAnalog808:
        begin
          LKitPen := 0.30 * LDrive01 +
            0.18 * Max(0.0, LPure01 - 0.55) * (1.0 - 0.70 * LSynthSub01) +
            0.14 * Max(0.0, AContext.CymbalWash01 - 0.20);
          if (AContext.SubWeight01 > 0.55) and (LDrive01 < 0.20) and (LPure01 < 0.72) then
            LKitPen := LKitPen - 0.12 * AContext.SubWeight01;
          if (AContext.SubBeatDrive01 > 0.35) and (LDrive01 < 0.20) then
            LKitPen := LKitPen - 0.06 * Clamp01((AContext.SubBeatDrive01 - 0.30) / 0.40);
        end;
        pcStandard:
          LKitPen := 0.08;
      end;
      LDist := Max(0.0, LDist + LKitPen);
    end;
    Result[I].Character := LFps[I].Character;
    Result[I].Key := LFps[I].Key;
    Result[I].Distance := LDist;
    Result[I].Probability := 0.0;
  end;

  for I := 0 to LCount - 2 do
    for J := I + 1 to LCount - 1 do
      if Result[J].Distance < Result[I].Distance then
      begin
        LTmp := Result[I];
        Result[I] := Result[J];
        Result[J] := LTmp;
      end;

  LMinDist := Result[0].Distance;
  if AContext.Valid then
    LTemp := Max(0.05, Min(ATemperature, 0.14))
  else
    LTemp := Max(0.05, ATemperature);
  LSumExp := 0.0;
  for I := 0 to LCount - 1 do
  begin
    Result[I].Probability := Exp(-(Result[I].Distance - LMinDist) / LTemp);
    LSumExp := LSumExp + Result[I].Probability;
  end;
  if LSumExp > 1e-12 then
    for I := 0 to LCount - 1 do
      Result[I].Probability := Result[I].Probability / LSumExp;
end;

end.
