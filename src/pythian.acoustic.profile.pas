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

unit pythian.acoustic.profile;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.progress;

const
  AcousticProfileVersion = 1;
  AcousticProfilePolicy = 'pure-dsp-spectral-envelope-pulse-v6';

type
  { Experimental pure-DSP timbre family proposal derived strictly from measured
    continuous spectral/envelope/saturation/percussion acoustics (zero ML, never
    claimed as instrument identification; always overridable by operator). }
  TAcousticTimbreFamily = (
    atfElectronicSynth,
    atfRockGuitar,
    atfCleanPlucked,
    atfAmbientWash,
    atfAcousticPiano,
    atfChamberStrings
  );
  TAcousticFamilyScores = array[TAcousticTimbreFamily] of Double;

  { Deterministic pure-DSP acoustic & rhythmic pulse fingerprint measured from a
    recording window. Experimental control signals for adaptive sound/FX mapping
    and linked WFC production texture weighting — never claimed as instrument
    identification, stem separation, or source timbre cloning. }
  TAcousticProfile = record
    Valid: Boolean;
    Version: Integer;
    { Normalized 0..1 descriptors }
    Brightness01: Double;
    SubWeight01: Double;
    SpaceTail01: Double;
    StereoWidth01: Double;
    Grit01: Double;
    Punch01: Double;
    SubBeatDrive01: Double;
    BassPulse01: Double;
    { Extended organic/guitar pure-DSP descriptors (0..1) }
    Pluckiness01: Double;
    GuitarFuzz01: Double;
    CymbalWash01: Double;
    { Universal acoustic/orchestral/percussion pure-DSP descriptors (0..1) }
    HarmonicPurity01: Double;
    AttackSoftness01: Double;
    DrumPresence01: Double;
    DynamicRange01: Double;
    { Universal physical beat-phase swing ratio: 0.0 = straight 50/50, 1.0 = triplet 67/33 }
    SwingRatio01: Double;
    { Dominant rhythmic subdivision: 1 = quarter/open, 2 = 8th pulse, 4 = 16th arp/drive }
    PulseSubdivision: Integer;
    { Proposed experimental acoustic timbre family (overridable) }
    TimbreFamily: TAcousticTimbreFamily;
    { Physical spectral anchors (Hz) }
    SpectralCentroidHz: Double;
    Rolloff85Hz: Double;
    { Diagnostic coherence ratios (on-grid vs off-grid modulation SNR) }
    EighthCoherence: Double;
    SixteenthCoherence: Double;
    BassEighthCoherence: Double;
  end;

  TAcousticProfiles = array of TAcousticProfile;

  { Per-bar physical onset-periodicity observation measured directly from source
    audio (pure DSP, zero ML). Captures local tempo drift/rubato and half-time vs
    straight vs double-time pulse balance per bar for Graph 2 tempo_feel WFC. }
  TBarTempoObservation = record
    TempoRatio: Double;      // Local bar BPM / base BPM (0.80..1.20)
    HalfTimeRatio: Double;   // 0..1 relative strength of 2-beat half-time periodicity
    DoubleTimeRatio: Double; // 0..1 relative strength of 0.5-beat double-time periodicity
    Confidence: Double;      // 0..1 local rhythmic periodicity confidence
  end;
  TBarTempoObservations = array of TBarTempoObservation;

function DefaultAcousticProfile: TAcousticProfile;
procedure ValidateAcousticProfile(const AProfile: TAcousticProfile);
procedure ScoreAcousticTimbreFamilies(const AProfile: TAcousticProfile;
  out AScores: TAcousticFamilyScores);
function ClassifyAcousticTimbreFamily(const AProfile: TAcousticProfile): TAcousticTimbreFamily;
function AcousticTimbreFamilyKey(const AFamily: TAcousticTimbreFamily): String;
function AcousticTimbreFamilyLabel(const AFamily: TAcousticTimbreFamily): String;
function TryParseAcousticTimbreFamily(const AKey: String;
  out AFamily: TAcousticTimbreFamily): Boolean;
{ Measures deterministic spectral, spatial, saturation, transient, and sub-beat
  modulation features from any mono or stereo recording slice at 8..192 kHz.
  ATempoMicroseconds supplies the beat period (e.g. 500000 = 120 BPM) for
  phase-invariant 8th- and 16th-note modulation coherence checks. }
function MeasureAcousticProfile(const AClip: TAudioClip;
  const ATempoMicroseconds: Integer;
  const AProgress: TWorkProgressCallback = nil): TAcousticProfile;
{ Weighted average across multiple windows/clips (positive weights only).
  Silent/invalid entries are skipped; returns DefaultAcousticProfile if none. }
function BlendAcousticProfiles(const AProfiles: TAcousticProfiles;
  const AWeights: array of Double): TAcousticProfile;
function AcousticProfileSummary(const AProfile: TAcousticProfile): String;
{ Measures per-bar local tempo ratio (0.80..1.20) and half-time / double-time
  pulse periodicity directly from AClip using 10ms broadband, low-band and
  high/mid snare-band positive energy-flux autocorrelation around
  ABaseTempoMicroseconds. Pure Pascal DSP. }
function MeasureBarTempoObservations(const AClip: TAudioClip;
  const ABaseTempoMicroseconds: Integer;
  const ABarCount: Integer): TBarTempoObservations;
{ Estimates full-window (up to 30 s) consensus BPM from 10 ms multi-band positive
  log-energy flux (Full, Low <= 160 Hz, High >= 1800 Hz) comb autocorrelation
  (0.50*r(lag) + 0.35*r(2*lag) + 0.15*r(4*lag)) over 55..175 BPM, scoring optional
  beat-tracker candidates (and their 0.5x/2x octave partners) against the full-window
  curve so quiet/ambient intros cannot hijack a steady groove. Returns consensus BPM
  and AConfidence (0..1). Pure Pascal DSP with no beat-unit dependency. }
function EstimateWindowTempoConsensusBpm(const AClip: TAudioClip;
  const ACandidateBpms, ACandidateScores: array of Double;
  out AConfidence: Double): Double;

implementation

uses
  SysUtils,
  Math,
  pythian.fourier;

function Clamp01(const AValue: Double): Double;
begin
  if AValue <= 0.0 then Result := 0.0
  else if AValue >= 1.0 then Result := 1.0
  else Result := AValue;
end;

function DefaultAcousticProfile: TAcousticProfile;
begin
  Result := Default(TAcousticProfile);
  Result.Valid := False;
  Result.Version := AcousticProfileVersion;
  Result.Brightness01 := 0.50;
  Result.SubWeight01 := 0.45;
  Result.SpaceTail01 := 0.45;
  Result.StereoWidth01 := 0.50;
  Result.Grit01 := 0.30;
  Result.Punch01 := 0.50;
  Result.SubBeatDrive01 := 0.25;
  Result.BassPulse01 := 0.35;
  Result.Pluckiness01 := 0.35;
  Result.GuitarFuzz01 := 0.20;
  Result.CymbalWash01 := 0.20;
  Result.HarmonicPurity01 := 0.55;
  Result.AttackSoftness01 := 0.45;
  Result.DrumPresence01 := 0.45;
  Result.DynamicRange01 := 0.40;
  Result.SwingRatio01 := 0.0;
  Result.PulseSubdivision := 2;
  Result.TimbreFamily := atfElectronicSynth;
  Result.SpectralCentroidHz := 1400.0;
  Result.Rolloff85Hz := 2800.0;
end;

function AcousticTimbreFamilyKey(const AFamily: TAcousticTimbreFamily): String;
begin
  case AFamily of
    atfElectronicSynth: Result := 'electronic_synth';
    atfRockGuitar:      Result := 'rock_guitar';
    atfCleanPlucked:    Result := 'clean_plucked';
    atfAmbientWash:     Result := 'ambient_wash';
    atfAcousticPiano:   Result := 'acoustic_piano';
    atfChamberStrings:  Result := 'chamber_strings';
  end;
end;

function AcousticTimbreFamilyLabel(const AFamily: TAcousticTimbreFamily): String;
begin
  case AFamily of
    atfElectronicSynth: Result := 'Electronic / Synth';
    atfRockGuitar:      Result := 'Rock / Fuzz Guitar Band';
    atfCleanPlucked:    Result := 'Clean Plucked / Keys';
    atfAmbientWash:     Result := 'Ambient / Wash';
    atfAcousticPiano:   Result := 'Acoustic Piano / Hammered Keys';
    atfChamberStrings:  Result := 'Bowed Strings / Chamber';
  end;
end;

function TryParseAcousticTimbreFamily(const AKey: String;
  out AFamily: TAcousticTimbreFamily): Boolean;
var
  LKey: String;
begin
  LKey := LowerCase(Trim(AKey));
  if LKey = 'electronic_synth' then
  begin
    AFamily := atfElectronicSynth;
    Exit(True);
  end;
  if LKey = 'rock_guitar' then
  begin
    AFamily := atfRockGuitar;
    Exit(True);
  end;
  if LKey = 'clean_plucked' then
  begin
    AFamily := atfCleanPlucked;
    Exit(True);
  end;
  if LKey = 'ambient_wash' then
  begin
    AFamily := atfAmbientWash;
    Exit(True);
  end;
  if LKey = 'acoustic_piano' then
  begin
    AFamily := atfAcousticPiano;
    Exit(True);
  end;
  if LKey = 'chamber_strings' then
  begin
    AFamily := atfChamberStrings;
    Exit(True);
  end;
  AFamily := atfElectronicSynth;
  Result := False;
end;

procedure ScoreAcousticTimbreFamilies(const AProfile: TAcousticProfile;
  out AScores: TAcousticFamilyScores);
var
  F: TAcousticTimbreFamily;
  LB, LSub, LSp, LGrit, LPunch, LDrive, LBassP, LPlk, LGtr, LCym: Double;
  LPur, LSoft, LDrums, LDyn: Double;
begin
  for F := Low(TAcousticTimbreFamily) to High(TAcousticTimbreFamily) do
    AScores[F] := 0.0;
  if not AProfile.Valid then
  begin
    AScores[atfElectronicSynth] := 50.0;
    Exit;
  end;
  LB := AProfile.Brightness01;
  LSub := AProfile.SubWeight01;
  LSp := AProfile.SpaceTail01;
  LGrit := AProfile.Grit01;
  LPunch := AProfile.Punch01;
  LDrive := AProfile.SubBeatDrive01;
  LBassP := AProfile.BassPulse01;
  LPlk := AProfile.Pluckiness01;
  LGtr := AProfile.GuitarFuzz01;
  LCym := AProfile.CymbalWash01;
  LPur := AProfile.HarmonicPurity01;
  LSoft := AProfile.AttackSoftness01;
  LDrums := AProfile.DrumPresence01;
  LDyn := AProfile.DynamicRange01;

  { Continuous multi-feature acoustic matching across 6 universal physical families
    (0..100 score; eliminates brittle single-threshold cliffs across dark/bright/quiet mixes). }

  { 1. Saturated Guitar / Rock Band (bright rock, blues-rock, dark doom/stoner/sludge, punk) }
  AScores[atfRockGuitar] := Clamp01(
    0.42 * Clamp01(LGtr / 0.40) +
    0.34 * Clamp01((LGrit - 0.16) / 0.36) +
    0.28 * Clamp01(LCym / 0.26) +
    0.10 * Clamp01(LDrums / 0.35) -
    0.35 * Clamp01((LSub - 0.52) / 0.30) -
    0.30 * Clamp01((LDrive - 0.42) / 0.35) -
    0.45 * Clamp01((LPur - 0.65) / 0.28)) * 100.0;

  { 2. Electronic / Synth (sub-heavy or tightly sequenced sub-beat/bass pulse) }
  AScores[atfElectronicSynth] := Clamp01(
    0.42 * Clamp01(LDrive / 0.45) +
    0.46 * Clamp01((LSub - 0.30) / 0.35) +
    0.18 * Clamp01(LBassP / 0.45) +
    0.14 * Clamp01(LDrums / 0.50) +
    0.10 * Clamp01(1.0 - LDyn) -
    0.42 * Clamp01((LGtr - 0.14) / 0.28) -
    0.32 * Clamp01((LCym - 0.12) / 0.22) * (1.0 - Clamp01(LDrive / 0.50)) -
    0.28 * Clamp01((LPlk - 0.40) / 0.35) * (1.0 - Clamp01(LDrive / 0.45))) * 100.0;

  { 3. Acoustic Piano / Hammered Keys (high harmonic purity, wide dynamics, hammer impact,
       soundboard/pedal resonance tail, minimal sub-bass/fuzz/cymbals/drum kit) }
  AScores[atfAcousticPiano] := Clamp01(
    0.36 * Clamp01((LPur - 0.52) / 0.36) +
    0.20 * Clamp01((1.0 - LSoft) / 0.65) +
    0.24 * Clamp01((LDyn - 0.24) / 0.42) +
    0.20 * Clamp01((0.22 - LDrums) / 0.20) +
    0.16 * Clamp01((LSp - 0.18) / 0.35) +
    0.12 * Clamp01((0.28 - LSub) / 0.25) -
    0.65 * Clamp01((LSub - 0.32) / 0.28) -
    0.45 * Clamp01((0.18 - LSp) / 0.16) -
    0.35 * Clamp01((LPlk - 0.44) / 0.24) -
    0.48 * Clamp01((LGtr - 0.16) / 0.22) -
    0.45 * Clamp01((LCym - 0.10) / 0.16) -
    0.38 * Clamp01((LDrive - 0.22) / 0.26) -
    0.35 * Clamp01((LDrums - 0.22) / 0.25)) * 100.0;

  { 4. Bowed Strings / Chamber Ensemble (high harmonic purity, soft bowed attacks,
       wide dynamic range, resonant room, low grit & low drum presence) }
  AScores[atfChamberStrings] := Clamp01(
    0.34 * Clamp01((LPur - 0.52) / 0.36) +
    0.34 * Clamp01((LSoft - 0.50) / 0.38) +
    0.22 * Clamp01((LDyn - 0.22) / 0.45) +
    0.18 * Clamp01((0.22 - LDrums) / 0.20) +
    0.14 * Clamp01((LSp - 0.20) / 0.35) -
    0.60 * Clamp01((LSub - 0.36) / 0.28) -
    0.48 * Clamp01((LPlk - 0.28) / 0.26) -
    0.48 * Clamp01((LGtr - 0.16) / 0.22) -
    0.45 * Clamp01((LCym - 0.10) / 0.16) -
    0.38 * Clamp01((LDrive - 0.22) / 0.26)) * 100.0;

  { 5. Clean Plucked / Electric Keys / Lo-Fi Groove (clean plucked transients OR dark warm
       groove with gentle drums/sub without fuzz wall) }
  AScores[atfCleanPlucked] := Clamp01(
    0.42 * Clamp01((LPlk - 0.10) / 0.42) +
    0.26 * Clamp01((0.28 - LB) / 0.25) * Clamp01((0.50 - LSub) / 0.30) +
    0.20 * Clamp01((0.32 - LGrit) / 0.26) +
    0.18 * Clamp01(LDrums / 0.32) +
    0.16 * Clamp01((0.25 - LSp) / 0.24) * Clamp01((LPlk - 0.30) / 0.30) +
    0.12 * Clamp01((LPunch - 0.18) / 0.40) +
    0.10 * Clamp01((0.52 - LSub) / 0.35) -
    0.45 * Clamp01((LGtr - 0.20) / 0.24) -
    0.35 * Clamp01((LDrive - 0.42) / 0.30) -
    0.28 * Clamp01((LDyn - 0.40) / 0.35) * Clamp01((0.10 - LDrums) / 0.10) * Clamp01((LSp - 0.25) / 0.30)) * 100.0;

  { 6. Ambient / Atmospheric Wash (cavernous reverb floor, soft attacks, low grit,
       low pluckiness, low drum drive, steady atmospheric swell) }
  AScores[atfAmbientWash] := Clamp01(
    0.38 * Clamp01((LSp - 0.48) / 0.36) +
    0.26 * Clamp01((LSoft - 0.45) / 0.40) +
    0.22 * Clamp01((0.22 - LDrums) / 0.20) +
    0.18 * Clamp01((0.28 - LGrit) / 0.24) +
    0.14 * Clamp01((0.22 - LPlk) / 0.20) +
    0.12 * Clamp01((0.45 - LDyn) / 0.35) -
    0.45 * Clamp01((LCym - 0.10) / 0.16) -
    0.45 * Clamp01((LDrive - 0.25) / 0.28) -
    0.40 * Clamp01((LGtr - 0.18) / 0.24) -
    0.38 * Clamp01((LSub - 0.56) / 0.30)) * 100.0;
end;

function ClassifyAcousticTimbreFamily(const AProfile: TAcousticProfile): TAcousticTimbreFamily;
var
  LScores: TAcousticFamilyScores;
  F, LBest: TAcousticTimbreFamily;
begin
  if not AProfile.Valid then
    Exit(atfElectronicSynth);
  ScoreAcousticTimbreFamilies(AProfile, LScores);
  LBest := atfElectronicSynth;
  for F := Low(TAcousticTimbreFamily) to High(TAcousticTimbreFamily) do
    if LScores[F] > LScores[LBest] then
      LBest := F;
  Result := LBest;
end;

procedure ValidateAcousticProfile(const AProfile: TAcousticProfile);
  procedure Check01(const AVal: Double; const AName: String);
  begin
    RequireFinite(AVal, AName);
    if (AVal < 0.0) or (AVal > 1.0) then
      raise EAudio.Create(AName + ' must be within 0..1');
  end;
begin
  if AProfile.Version <> AcousticProfileVersion then
    raise EAudio.Create('Unsupported acoustic profile version');
  Check01(AProfile.Brightness01, 'Brightness01');
  Check01(AProfile.SubWeight01, 'SubWeight01');
  Check01(AProfile.SpaceTail01, 'SpaceTail01');
  Check01(AProfile.StereoWidth01, 'StereoWidth01');
  Check01(AProfile.Grit01, 'Grit01');
  Check01(AProfile.Punch01, 'Punch01');
  Check01(AProfile.SubBeatDrive01, 'SubBeatDrive01');
  Check01(AProfile.BassPulse01, 'BassPulse01');
  Check01(AProfile.Pluckiness01, 'Pluckiness01');
  Check01(AProfile.GuitarFuzz01, 'GuitarFuzz01');
  Check01(AProfile.CymbalWash01, 'CymbalWash01');
  Check01(AProfile.HarmonicPurity01, 'HarmonicPurity01');
  Check01(AProfile.AttackSoftness01, 'AttackSoftness01');
  Check01(AProfile.DrumPresence01, 'DrumPresence01');
  Check01(AProfile.DynamicRange01, 'DynamicRange01');
  Check01(AProfile.SwingRatio01, 'SwingRatio01');
  if not (AProfile.PulseSubdivision in [1, 2, 4]) then
    raise EAudio.Create('PulseSubdivision must be 1, 2, or 4');
  if not (AProfile.TimbreFamily in [Low(TAcousticTimbreFamily)..High(TAcousticTimbreFamily)]) then
    raise EAudio.Create('Unsupported acoustic timbre family');
  RequireFinite(AProfile.SpectralCentroidHz, 'SpectralCentroidHz');
  RequireFinite(AProfile.Rolloff85Hz, 'Rolloff85Hz');
  RequireFinite(AProfile.EighthCoherence, 'EighthCoherence');
  RequireFinite(AProfile.SixteenthCoherence, 'SixteenthCoherence');
  RequireFinite(AProfile.BassEighthCoherence, 'BassEighthCoherence');
  if (AProfile.SpectralCentroidHz < 0.0) or (AProfile.Rolloff85Hz < 0.0) then
    raise EAudio.Create('Spectral profile frequencies must be nonnegative');
end;

procedure SortDoubles(var AValues: array of Double; const ACount: Integer);
var
  I, J, LGap: Integer;
  LTmp: Double;
begin
  LGap := ACount div 2;
  while LGap > 0 do
  begin
    for I := LGap to ACount - 1 do
    begin
      LTmp := AValues[I];
      J := I;
      while (J >= LGap) and (AValues[J - LGap] > LTmp) do
      begin
        AValues[J] := AValues[J - LGap];
        Dec(J, LGap);
      end;
      AValues[J] := LTmp;
    end;
    LGap := LGap div 2;
  end;
end;

function PercentileSorted(const ASorted: array of Double; const ACount: Integer;
  const AFraction: Double): Double;
var
  LPos: Double;
  LIdx: Integer;
  LFrac: Double;
begin
  if ACount <= 0 then Exit(0.0);
  if ACount = 1 then Exit(ASorted[0]);
  LPos := Clamp01(AFraction) * (ACount - 1);
  LIdx := Trunc(LPos);
  if LIdx >= ACount - 1 then Exit(ASorted[ACount - 1]);
  LFrac := LPos - LIdx;
  Result := ASorted[LIdx] * (1.0 - LFrac) + ASorted[LIdx + 1] * LFrac;
end;

{ Phase-invariant modulation energy of a mean-removed nonnegative envelope/flux
  series at frequency AFreqHz, normalized as fraction of total AC variance (0..1),
  completely invariant to clip duration ACount. }
function ModulationEnergyAt(const ASeries: array of Double; const ACount: Integer;
  const AEnvRateHz, AFreqHz: Double): Double;
var
  I: Integer;
  LMean, LVar, LVal, LW, LSumCos, LSumSin: Double;
begin
  Result := 0.0;
  if (ACount < 16) or (AFreqHz <= 0.1) or (AFreqHz >= AEnvRateHz * 0.48) then Exit;
  LMean := 0.0;
  for I := 0 to ACount - 1 do
    LMean := LMean + ASeries[I];
  LMean := LMean / ACount;

  LVar := 0.0;
  LSumCos := 0.0;
  LSumSin := 0.0;
  LW := 2.0 * Pi * AFreqHz / AEnvRateHz;
  for I := 0 to ACount - 1 do
  begin
    LVal := ASeries[I] - LMean;
    LVar := LVar + LVal * LVal;
    LSumCos := LSumCos + LVal * Cos(LW * I);
    LSumSin := LSumSin + LVal * Sin(LW * I);
  end;
  if LVar <= 1E-12 then Exit(0.0);
  { For a pure cosine of amplitude A: Sum(Val^2) = N*A^2/2, SumCos = N*A/2 ->
    2 * (SumCos^2 + SumSin^2) / (N * LVar) = 1.0 exactly, independent of N. }
  Result := Clamp01(2.0 * (LSumCos * LSumCos + LSumSin * LSumSin) / (ACount * LVar));
end;

{ Searches ±3.2% around target modulation frequency to accommodate small tempo
  rounding between beat-grid estimation and true recording clock. }
function LocalPeakModulation(const ASeries: array of Double; const ACount: Integer;
  const AEnvRateHz, ATargetHz: Double): Double;
const
  COffsets: array[0..4] of Double = (-0.032, -0.016, 0.0, 0.016, 0.032);
var
  K: Integer;
  LProbe: Double;
begin
  Result := 0.0;
  for K := 0 to High(COffsets) do
  begin
    LProbe := ModulationEnergyAt(ASeries, ACount, AEnvRateHz, ATargetHz * (1.0 + COffsets[K]));
    if LProbe > Result then Result := LProbe;
  end;
end;

{ Computes length-invariant on-grid vs off-grid modulation prominence for a target
  beat multiple (e.g. 2x = 8th, 4x = 16th). Scales prominence by absolute periodic
  power fraction so weak coincidental ripples stay near 0 while true grooves soar. }
function SubdivisionCoherence(const ASeries: array of Double; const ACount: Integer;
  const AEnvRateHz, ABeatHz, AMult: Double): Double;
var
  LOnGrid, LOff1, LOff2, LOff3, LBase, LNoiseFloor: Double;
begin
  if (ACount < 24) or (ABeatHz <= 0.3) then Exit(0.0);
  if ABeatHz * AMult >= AEnvRateHz * 0.46 then Exit(0.0);
  LOnGrid := LocalPeakModulation(ASeries, ACount, AEnvRateHz, ABeatHz * AMult);
  LOff1 := ModulationEnergyAt(ASeries, ACount, AEnvRateHz, ABeatHz * (AMult * 0.77));
  LOff2 := ModulationEnergyAt(ASeries, ACount, AEnvRateHz, ABeatHz * (AMult * 0.87));
  LOff3 := ModulationEnergyAt(ASeries, ACount, AEnvRateHz,
    Min(AEnvRateHz * 0.45, ABeatHz * (AMult * 1.15)));
  LNoiseFloor := 4.0 / Max(32, ACount);
  LBase := Max(LNoiseFloor, (LOff1 + LOff2 + LOff3) / 3.0);
  { Require meaningful absolute periodic power fraction (> ~3..8% of AC variance)
    AND strong on-grid vs off-grid ratio }
  Result := (LOnGrid / LBase) * Clamp01(LOnGrid / 0.045);
end;

function MeasureAcousticProfile(const AClip: TAudioClip;
  const ATempoMicroseconds: Integer;
  const AProgress: TWorkProgressCallback): TAcousticProfile;
var
  LSr, LCh, LFrames, LWin, LHop, LHalf, LNumHops: Integer;
  LHann: array of Double;
  LRe, LIm, LPrevMag: TFourierValues;
  LAvgSpecMag: array of Double;
  LBassEnv, LMidEnv, LMidFlux, LFullFlux, LFullRms, LHighEnv, LHighFlux: array of Double;
  LFlatnessVals, LActiveMidEnv, LActiveFlux, LActiveMidFlux, LActiveHighEnv, LActiveHighFlux, LActiveRms, LCrestVals: array of Double;
  LFrameIdx, H, I, B, LActiveCount, LCrestCount: Integer;
  LLeft, LRight, LMono, LMidS, LSideS: Double;
  LMidEnergy, LSideEnergy, LTotalAbsPeak, LTotalSq: Double;
  LFramePeak, LFrameSq, LFrameRms: Double;
  LSubPow, LLowBodyPow, LMidPow, LHighMidPow, LAirPow: Double;
  LSubRms, LLowBodyRms, LMidRms, LHighMidRms, LAirRms, LBandTotalRms: Double;
  LFreq, LBinHz, LPow, LMag, LFrameMagSum, LFrameCentroidNum: Double;
  LUpperMagSum, LUpperCentroidNum: Double;
  LWeightSum, LCentroidSum, LUpperCentSum: Double;
  LBassPowF, LMidPowF, LHighPowF, LMidFluxF, LFullFluxF, LHighFluxF, LMidMagSum, LFullMagSum, LHighMagSum: Double;
  LGeoLogSum, LArithSum, LFlatCount: Double;
  LSubRatio, LUpperRatio, LSpecCum, LSpecTotMag, LRolloff85, LMeanCentroid, LUpperCentroid: Double;
  LSideRatio, LMedFlatness, LMedCrest, LFluxMed, LFluxP95, LMidFluxMed, LMidFluxP90, LP20Mid, LP85Mid: Double;
  LP30High, LP85High, LHighFluxP95, LP15Rms, LP95Rms, LDynDb, LPluckDropSum, LPluckSharp, LPluckDrop: Double;
  LTailSum, LPeakAfter, LTailRatio: Double;
  LTailCount, LPluckCount, LOffset110, LOffset200, LOffset320: Integer;
  LBeatHz, LEnvRateHz: Double;
  LCoh2Mid, LCoh4Mid, LCoh2Bass, LCoh4Env: Double;
  LSubBeatScore, LBassPulseScore: Double;
  LBrightNorm, LRolloffNorm, LCentroidNorm: Double;
  LGritFlat, LGritDens, LGritComp: Double;
  LMidWall, LSubPenalty, LDrivePenalty, LGritTerm, LBrightPresence: Double;
  LCymFloor, LCymPres, LHighPerc, LPercDrive, LBassTrans, LPurityDamp, LSharpness: Double;
  LPunchFlux, LPunchCrest: Double;
  LSpaceFloor, LSpaceTail, LSpaceWidth: Double;
  LSwingBins, LSwingBinW: array[0..23] of Double;
  LBeatHops, LPhasePos, LPhaseFrac, LPeakVal, LMeanBin, LOffPeakVal, LOffSum, LOffW, LEx: Double;
  LSwRateHz, LSwE, LSwLogE, LSwPrevLogE, LSwFlux, LBin12, LPeakW, LPeakOffSum, LPeakSubOff: Double;
  LBin0, LBin1, LPeakBin, LOffPeak, LAligned, LSwHop, LSwHops, LSwBase: Integer;
begin
  Result := DefaultAcousticProfile;
  if AClip = nil then
    raise EAudio.Create('Acoustic profile measurement requires audio');
  LSr := AClip.SampleRate;
  LCh := AClip.Channels;
  LFrames := AClip.FrameCount;
  if (LSr < 8000) or (LSr > 192000) or not (LCh in [1, 2]) or (LFrames < 1) then
    raise EAudio.Create('Acoustic profile supports mono/stereo audio at 8..192 kHz');
  if (ATempoMicroseconds < 200000) or (ATempoMicroseconds > 2000000) then
    raise EAudio.Create('Acoustic profile tempo must be 30..300 BPM');

  { Choose window ~32..43 ms and hop ~16..21 ms (~46..62 Hz envelope rate) so
    even 16th-note modulation at 160 BPM (10.7 Hz) sits comfortably below Nyquist. }
  if LSr > 32000 then
    LWin := 2048
  else if LSr > 16000 then
    LWin := 1024
  else
    LWin := 512;
  LHop := LWin div 2;
  if LFrames < LWin then Exit;

  LHalf := LWin div 2;
  LBinHz := LSr / LWin;
  LEnvRateHz := LSr / LHop;
  LBeatHz := 1000000.0 / ATempoMicroseconds;
  LNumHops := (LFrames - LWin) div LHop + 1;
  if LNumHops < 4 then Exit;

  ReportWork(AProgress, 'acoustic_profile_measure', wuItems, 0, LNumHops);

  { 1. Stereo Mid-Side width & global RMS pass }
  LMidEnergy := 0.0;
  LSideEnergy := 0.0;
  LTotalSq := 0.0;
  LTotalAbsPeak := 0.0;
  for I := 0 to LFrames - 1 do
  begin
    LLeft := AClip.SampleAt(I, 0);
    if LCh = 2 then
    begin
      LRight := AClip.SampleAt(I, 1);
      LMidS := 0.5 * (LLeft + LRight);
      LSideS := 0.5 * (LLeft - LRight);
      LMidEnergy := LMidEnergy + LMidS * LMidS;
      LSideEnergy := LSideEnergy + LSideS * LSideS;
      LMono := LMidS;
    end
    else
      LMono := LLeft;
    LTotalSq := LTotalSq + LMono * LMono;
    if Abs(LMono) > LTotalAbsPeak then LTotalAbsPeak := Abs(LMono);
  end;
  if (LTotalSq / LFrames) < 1E-10 then
    Exit; // Silence -> Valid remains False

  if LCh = 2 then
  begin
    LSideRatio := Sqrt(LSideEnergy / Max(1E-12, LMidEnergy + LSideEnergy));
    Result.StereoWidth01 := Clamp01(LSideRatio / 0.50);
  end
  else
    Result.StereoWidth01 := 0.50;

  { 2. Precompute Hann window and allocate FFT / time-series buffers }
  SetLength(LHann, LWin);
  for I := 0 to LWin - 1 do
    LHann[I] := PeriodicHannWeight(I, LWin);

  SetLength(LRe, LWin);
  SetLength(LIm, LWin);
  SetLength(LPrevMag, LHalf + 1);
  SetLength(LAvgSpecMag, LHalf + 1);
  for B := 0 to LHalf do
  begin
    LPrevMag[B] := 0.0;
    LAvgSpecMag[B] := 0.0;
  end;

  SetLength(LBassEnv, LNumHops);
  SetLength(LMidEnv, LNumHops);
  SetLength(LHighEnv, LNumHops);
  SetLength(LHighFlux, LNumHops);
  SetLength(LMidFlux, LNumHops);
  SetLength(LFullFlux, LNumHops);
  SetLength(LFullRms, LNumHops);
  SetLength(LFlatnessVals, LNumHops);
  SetLength(LActiveMidEnv, LNumHops);
  SetLength(LActiveFlux, LNumHops);
  SetLength(LActiveMidFlux, LNumHops);
  SetLength(LActiveHighEnv, LNumHops);
  SetLength(LActiveHighFlux, LNumHops);
  SetLength(LActiveRms, LNumHops);
  SetLength(LCrestVals, LNumHops);

  LSubPow := 0.0;
  LLowBodyPow := 0.0;
  LMidPow := 0.0;
  LHighMidPow := 0.0;
  LAirPow := 0.0;
  LCentroidSum := 0.0;
  LUpperCentSum := 0.0;
  LWeightSum := 0.0;
  LActiveCount := 0;
  LCrestCount := 0;

  { 3. STFT frame loop }
  for H := 0 to LNumHops - 1 do
  begin
    if (H and 63) = 0 then
      ReportWork(AProgress, 'acoustic_profile_measure', wuItems, H, LNumHops);
    LFrameIdx := H * LHop;
    LFrameSq := 0.0;
    LFramePeak := 0.0;
    for I := 0 to LWin - 1 do
    begin
      if LCh = 2 then
        LMono := 0.5 * (AClip.SampleAt(LFrameIdx + I, 0) + AClip.SampleAt(LFrameIdx + I, 1))
      else
        LMono := AClip.SampleAt(LFrameIdx + I, 0);
      LFrameSq := LFrameSq + LMono * LMono;
      if Abs(LMono) > LFramePeak then LFramePeak := Abs(LMono);
      LRe[I] := LMono * LHann[I];
      LIm[I] := 0.0;
    end;
    LFrameRms := Sqrt(LFrameSq / LWin);
    LFullRms[H] := LFrameRms;

    Fourier(LRe, LIm, False);

    LBassPowF := 0.0;
    LMidPowF := 0.0;
    LHighPowF := 0.0;
    LMidFluxF := 0.0;
    LFullFluxF := 0.0;
    LHighFluxF := 0.0;
    LMidMagSum := 0.0;
    LFullMagSum := 0.0;
    LHighMagSum := 0.0;
    LFrameMagSum := 0.0;
    LFrameCentroidNum := 0.0;
    LUpperMagSum := 0.0;
    LUpperCentroidNum := 0.0;
    LGeoLogSum := 0.0;
    LArithSum := 0.0;
    LFlatCount := 0.0;

    for B := 1 to LHalf do
    begin
      LFreq := B * LBinHz;
      LPow := LRe[B] * LRe[B] + LIm[B] * LIm[B];
      LMag := Sqrt(LPow);

      if LFreq <= 10000.0 then
      begin
        LAvgSpecMag[B] := LAvgSpecMag[B] + LMag;
        LFrameMagSum := LFrameMagSum + LMag;
        LFrameCentroidNum := LFrameCentroidNum + LFreq * LMag;
        LFullMagSum := LFullMagSum + LMag;
        if LFreq >= 180.0 then
        begin
          LUpperMagSum := LUpperMagSum + LMag;
          LUpperCentroidNum := LUpperCentroidNum + LFreq * LMag;
        end;
        if (H > 0) and (LMag > LPrevMag[B]) then
          LFullFluxF := LFullFluxF + (LMag - LPrevMag[B]);
      end;

      if (LFreq >= 30.0) and (LFreq < 140.0) then
        LSubPow := LSubPow + LPow
      else if (LFreq >= 140.0) and (LFreq < 450.0) then
        LLowBodyPow := LLowBodyPow + LPow
      else if (LFreq >= 450.0) and (LFreq < 1800.0) then
        LMidPow := LMidPow + LPow
      else if (LFreq >= 1800.0) and (LFreq < 5000.0) then
        LHighMidPow := LHighMidPow + LPow
      else if (LFreq >= 5000.0) and (LFreq <= 10000.0) then
        LAirPow := LAirPow + LPow;

      if (LFreq >= 40.0) and (LFreq <= 220.0) then
        LBassPowF := LBassPowF + LPow;

      { Keep melodic arp/chord flux strictly in 280..2400 Hz so 3.5..10 kHz
        hi-hats and cymbals do not trigger false 16th-note arpeggio detection. }
      if (LFreq >= 280.0) and (LFreq <= 2400.0) then
      begin
        LMidPowF := LMidPowF + LPow;
        LMidMagSum := LMidMagSum + LMag;
        if (H > 0) and (LMag > LPrevMag[B]) then
          LMidFluxF := LMidFluxF + (LMag - LPrevMag[B]);
      end;

      { Magnitude spectral flatness in 400..4500 Hz separates saturated fuzz/rock
        distortion from clean harmonic synth tones. }
      if (LFreq >= 400.0) and (LFreq <= 4500.0) then
      begin
        LGeoLogSum := LGeoLogSum + Ln(LMag + 1E-9);
        LArithSum := LArithSum + LMag;
        LFlatCount := LFlatCount + 1.0;
      end;

      if (LFreq >= 3500.0) and (LFreq <= 9500.0) then
      begin
        LHighMagSum := LHighMagSum + LMag;
        if (H > 0) and (LMag > LPrevMag[B]) then
          LHighFluxF := LHighFluxF + (LMag - LPrevMag[B]);
      end;

      if (LFreq >= 4500.0) and (LFreq <= 9500.0) then
        LHighPowF := LHighPowF + LPow;

      LPrevMag[B] := LMag;
    end;

    LBassEnv[H] := Sqrt(LBassPowF);
    LMidEnv[H] := Sqrt(LMidPowF);
    LHighEnv[H] := Sqrt(LHighPowF);
    if LMidMagSum > 1E-9 then
      LMidFlux[H] := LMidFluxF / LMidMagSum
    else
      LMidFlux[H] := 0.0;
    if LFullMagSum > 1E-9 then
      LFullFlux[H] := LFullFluxF / LFullMagSum
    else
      LFullFlux[H] := 0.0;
    if LHighMagSum > 1E-9 then
      LHighFlux[H] := LHighFluxF / LHighMagSum
    else
      LHighFlux[H] := 0.0;

    if LFrameRms > 0.002 then
    begin
      if LFrameMagSum > 1E-9 then
      begin
        LCentroidSum := LCentroidSum + (LFrameCentroidNum / LFrameMagSum) * LFrameRms;
        if LUpperMagSum > 1E-9 then
          LUpperCentSum := LUpperCentSum + (LUpperCentroidNum / LUpperMagSum) * LFrameRms
        else
          LUpperCentSum := LUpperCentSum + 300.0 * LFrameRms;
        LWeightSum := LWeightSum + LFrameRms;
      end;
      LActiveMidEnv[LActiveCount] := LMidEnv[H];
      LActiveFlux[LActiveCount] := LFullFlux[H];
      LActiveMidFlux[LActiveCount] := LMidFlux[H];
      LActiveHighEnv[LActiveCount] := LHighEnv[H];
      LActiveHighFlux[LActiveCount] := LHighFlux[H];
      LActiveRms[LActiveCount] := LFrameRms;
      if (LFlatCount > 0.5) and (LArithSum > 1E-9) then
        LFlatnessVals[LActiveCount] := Clamp01(Exp(LGeoLogSum / LFlatCount) / (LArithSum / LFlatCount))
      else
        LFlatnessVals[LActiveCount] := 0.0;
      Inc(LActiveCount);

      if LFrameRms > 0.005 then
      begin
        LCrestVals[LCrestCount] := LFramePeak / LFrameRms;
        Inc(LCrestCount);
      end;
    end;
  end;

  if LActiveCount < 4 then Exit;

  { 4. Perceptual Band-RMS Spectral Balance, Centroid, and 85% Magnitude Rolloff }
  LSubRms := Sqrt(Max(0.0, LSubPow));
  LLowBodyRms := Sqrt(Max(0.0, LLowBodyPow));
  LMidRms := Sqrt(Max(0.0, LMidPow));
  LHighMidRms := Sqrt(Max(0.0, LHighMidPow));
  LAirRms := Sqrt(Max(0.0, LAirPow));
  LBandTotalRms := Max(1E-12, LSubRms + LLowBodyRms + LMidRms + LHighMidRms + LAirRms);
  LSubRatio := LSubRms / LBandTotalRms;
  { Evaluate upper-band brightness strictly above sub-bass (140..10000 Hz) so a
    sub-heavy bright synthwave mix is not falsely labeled dark. }
  LUpperRatio := (LHighMidRms + LAirRms) /
    Max(1E-12, LLowBodyRms + LMidRms + LHighMidRms + LAirRms);

  LSpecCum := 0.0;
  LSpecTotMag := 0.0;
  for B := 1 to LHalf do
    if (B * LBinHz >= 180.0) and (B * LBinHz <= 10000.0) then
      LSpecTotMag := LSpecTotMag + LAvgSpecMag[B];
  LRolloff85 := 1200.0;
  if LSpecTotMag > 1E-12 then
  begin
    for B := 1 to LHalf do
    begin
      if B * LBinHz < 180.0 then Continue;
      if B * LBinHz > 10000.0 then Break;
      LSpecCum := LSpecCum + LAvgSpecMag[B];
      if LSpecCum >= LSpecTotMag * 0.85 then
      begin
        LRolloff85 := B * LBinHz;
        Break;
      end;
    end;
  end;
  if LWeightSum > 1E-12 then
  begin
    LMeanCentroid := LCentroidSum / LWeightSum;
    LUpperCentroid := LUpperCentSum / LWeightSum;
  end
  else
  begin
    LMeanCentroid := 1200.0;
    LUpperCentroid := 1400.0;
  end;

  Result.SpectralCentroidHz := LMeanCentroid;
  Result.Rolloff85Hz := LRolloff85;

  { SubWeight01 using band RMS (pink-spectrum resilient): 0.16 thin -> 0.56 sub-heavy }
  Result.SubWeight01 := Clamp01((LSubRatio - 0.16) / 0.40);

  { Brightness01: sub-independent upper-band presence + 85% rolloff + upper centroid }
  LBrightNorm := Clamp01((LUpperRatio - 0.06) / 0.42);
  LRolloffNorm := Clamp01((LRolloff85 - 1100.0) / 4800.0);
  LCentroidNorm := Clamp01((LUpperCentroid - 950.0) / 2600.0);
  Result.Brightness01 := Clamp01(0.42 * LBrightNorm + 0.33 * LRolloffNorm + 0.25 * LCentroidNorm);

  { 5. Sort active distributions for robust percentiles (outlier-proof) }
  SortDoubles(LActiveMidEnv, LActiveCount);
  SortDoubles(LActiveFlux, LActiveCount);
  SortDoubles(LActiveMidFlux, LActiveCount);
  SortDoubles(LActiveHighEnv, LActiveCount);
  SortDoubles(LActiveHighFlux, LActiveCount);
  SortDoubles(LActiveRms, LActiveCount);
  SortDoubles(LFlatnessVals, LActiveCount);
  if LCrestCount > 0 then
    SortDoubles(LCrestVals, LCrestCount);

  LMedFlatness := PercentileSorted(LFlatnessVals, LActiveCount, 0.50);
  if LCrestCount > 0 then
    LMedCrest := PercentileSorted(LCrestVals, LCrestCount, 0.50)
  else
    LMedCrest := 3.0;
  LFluxMed := Max(1E-6, PercentileSorted(LActiveFlux, LActiveCount, 0.50));
  LFluxP95 := PercentileSorted(LActiveFlux, LActiveCount, 0.95);
  LMidFluxMed := Max(0.018, PercentileSorted(LActiveMidFlux, LActiveCount, 0.50));
  LMidFluxP90 := PercentileSorted(LActiveMidFlux, LActiveCount, 0.90);
  LP20Mid := PercentileSorted(LActiveMidEnv, LActiveCount, 0.20);
  LP85Mid := Max(1E-6, PercentileSorted(LActiveMidEnv, LActiveCount, 0.85));
  LP30High := PercentileSorted(LActiveHighEnv, LActiveCount, 0.30);
  LP85High := Max(1E-6, PercentileSorted(LActiveHighEnv, LActiveCount, 0.85));
  LHighFluxP95 := PercentileSorted(LActiveHighFlux, LActiveCount, 0.95);
  LP15Rms := Max(1E-5, PercentileSorted(LActiveRms, LActiveCount, 0.15));
  LP95Rms := Max(LP15Rms, PercentileSorted(LActiveRms, LActiveCount, 0.95));
  LDynDb := 20.0 * Log10(LP95Rms / LP15Rms);
  Result.DynamicRange01 := Clamp01((LDynDb - 5.0) / 20.0);
  Result.HarmonicPurity01 := Clamp01(1.0 - (LMedFlatness - 0.10) / 0.42);

  { 6. Grit01: magnitude flatness (distortion fill) + mid-high wall density (gated by purity) + crest compression }
  LGritFlat := Clamp01((LMedFlatness - 0.26) / 0.36);
  LGritDens := Clamp01(((LMidRms + LHighMidRms) / LBandTotalRms - 0.24) / 0.34) *
               (1.0 - 0.72 * Clamp01((Result.HarmonicPurity01 - 0.58) / 0.38));
  LGritComp := Clamp01((3.5 - LMedCrest) / 1.7);
  Result.Grit01 := Clamp01(0.45 * LGritFlat + 0.35 * LGritDens + 0.20 * LGritComp);

  { 7. Punch01: onset sharpness (P95 flux / median flux + transient crest headroom) }
  LPunchFlux := Clamp01((LFluxP95 / LFluxMed - 1.55) / 3.2);
  LPunchCrest := Clamp01((LMedCrest - 1.7) / 2.6);
  Result.Punch01 := Clamp01(0.72 * LPunchFlux + 0.28 * LPunchCrest);

  { 8. SpaceTail01 & Pluckiness01: sustained reverb floor vs fast plucked/strummed transient decay }
  LOffset110 := Max(1, Round(0.11 * LEnvRateHz));
  LOffset200 := Max(2, Round(0.20 * LEnvRateHz));
  LOffset320 := Max(LOffset200 + 1, Round(0.32 * LEnvRateHz));
  LTailSum := 0.0;
  LTailCount := 0;
  LPluckDropSum := 0.0;
  LPluckCount := 0;
  for H := 2 to LNumHops - LOffset320 - 1 do
  begin
    if (LMidFlux[H] > LMidFlux[H - 1]) and (LMidFlux[H] >= LMidFlux[H + 1]) and
       (LMidFlux[H] >= Max(0.035, LMidFluxP90 * 0.65)) and
       (LMidEnv[H] > Max(LP20Mid * 0.8, LFullRms[H] * 0.08)) then
    begin
      LPeakAfter := Max(LMidEnv[H], LMidEnv[H + 1]);
      if LPeakAfter > 1E-6 then
      begin
        LPluckDropSum := LPluckDropSum + Clamp01(1.0 - (LMidEnv[H + LOffset110] / LPeakAfter));
        Inc(LPluckCount);
        if LMidFlux[H] >= LFluxP95 * 0.55 then
        begin
          LTailRatio := Clamp01(0.5 * (LMidEnv[H + LOffset200] + LMidEnv[H + LOffset320]) / LPeakAfter);
          LTailSum := LTailSum + LTailRatio;
          Inc(LTailCount);
        end;
      end;
    end;
  end;
  if LTailCount >= 3 then
    LSpaceTail := Clamp01(((LTailSum / LTailCount) - 0.32) / 0.55)
  else
    LSpaceTail := Clamp01((LP20Mid / LP85Mid - 0.25) / 0.55);

  if LPluckCount >= 3 then
    LPluckDrop := Clamp01(((LPluckDropSum / LPluckCount) - 0.14) / 0.52)
  else
    LPluckDrop := 0.0;
  if (LMidFluxP90 < 0.025) or ((LMidRms + LHighMidRms) < LBandTotalRms * 0.08) then
    LPluckSharp := 0.0
  else
    LPluckSharp := Clamp01((LMidFluxP90 / LMidFluxMed - 1.45) / 2.8);
  Result.Pluckiness01 := Clamp01(0.58 * LPluckDrop + 0.42 * LPluckSharp);

  LSpaceFloor := Clamp01((LP20Mid / LP85Mid - 0.22) / 0.58);
  LSpaceWidth := Result.StereoWidth01;
  { Penalize raw fuzzy distortion masquerading as reverb tail }
  Result.SpaceTail01 := Clamp01(
    (0.45 * LSpaceTail + 0.35 * LSpaceFloor + 0.20 * LSpaceWidth) *
    (1.0 - 0.45 * Max(0.0, Result.Grit01 - 0.42)));

  { 9. Sub-Beat Pulse & Arpeggio Modulation Coherence (2x = 8th, 4x = 16th) }
  LCoh2Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 2.0);
  LCoh4Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 4.0);
  LCoh4Env := SubdivisionCoherence(LMidEnv, LNumHops, LEnvRateHz, LBeatHz, 4.0);
  LCoh2Bass := SubdivisionCoherence(LBassEnv, LNumHops, LEnvRateHz, LBeatHz, 2.0);

  Result.EighthCoherence := LCoh2Mid;
  Result.SixteenthCoherence := Max(LCoh4Mid, LCoh4Env * 0.85);
  Result.BassEighthCoherence := LCoh2Bass;

  { Scale length-invariant coherence SNR smoothly without early saturation }
  LSubBeatScore := Clamp01((Result.SixteenthCoherence - 2.5) / 36.0);
  LSubBeatScore := Max(LSubBeatScore, Clamp01((LCoh2Mid - 2.0) / 14.0) * 0.48);
  Result.SubBeatDrive01 := Clamp01(LSubBeatScore);

  LBassPulseScore := Clamp01((LCoh2Bass - 2.0) / 30.0);
  Result.BassPulse01 := Clamp01(LBassPulseScore);

  if (Result.SixteenthCoherence >= 16.0) and (Result.SubBeatDrive01 >= 0.38) then
    Result.PulseSubdivision := 4
  else if (Result.EighthCoherence >= 2.2) or (Result.BassEighthCoherence >= 5.0) or
          (Result.BassPulse01 >= 0.25) then
    Result.PulseSubdivision := 2
  else
    Result.PulseSubdivision := 1;

  { 9b. Universal physical off-beat swing ratio (0.0 = straight 50/50, 1.0 = triplet 67/33):
        compute a fast 5 ms time-domain positive log-energy flux series (~4x finer than one
        swing bin), fold modulo 1 beat into 24 phase bins, align strongest beat peak to bin 0,
        and gate non-zero swing on genuine off-beat prominence. }
  Result.SwingRatio01 := 0.0;
  LSwHop := Max(32, LSr div 200);
  LSwHops := LFrames div LSwHop;
  if (LBeatHz >= 0.6) and (LBeatHz <= 4.0) and (LSwHops >= 120) then
  begin
    LSwRateHz := LSr / LSwHop;
    LBeatHops := LSwRateHz / LBeatHz;
    if LBeatHops >= 24.0 then
    begin
      for I := 0 to 23 do
      begin
        LSwingBins[I] := 0.0;
        LSwingBinW[I] := 0.0;
      end;
      LSwPrevLogE := 0.0;
      for H := 0 to LSwHops - 1 do
      begin
        LSwBase := H * LSwHop;
        LSwE := 0.0;
        for I := 0 to LSwHop - 1 do
        begin
          if LCh = 2 then
            LMono := 0.5 * (AClip.SampleAt(LSwBase + I, 0) + AClip.SampleAt(LSwBase + I, 1))
          else
            LMono := AClip.SampleAt(LSwBase + I, 0);
          LSwE := LSwE + LMono * LMono;
        end;
        LSwLogE := Ln(1.0 + 35.0 * Sqrt(LSwE / LSwHop));
        if H = 0 then
          LSwFlux := 0.0
        else
          LSwFlux := Max(0.0, LSwLogE - LSwPrevLogE);
        LSwPrevLogE := LSwLogE;

        LPhasePos := Frac(H / LBeatHops) * 24.0;
        LBin0 := Floor(LPhasePos) mod 24;
        if LBin0 < 0 then Inc(LBin0, 24);
        LBin1 := (LBin0 + 1) mod 24;
        LPhaseFrac := LPhasePos - Floor(LPhasePos);
        LSwingBins[LBin0] := LSwingBins[LBin0] + LSwFlux * (1.0 - LPhaseFrac);
        LSwingBinW[LBin0] := LSwingBinW[LBin0] + (1.0 - LPhaseFrac);
        LSwingBins[LBin1] := LSwingBins[LBin1] + LSwFlux * LPhaseFrac;
        LSwingBinW[LBin1] := LSwingBinW[LBin1] + LPhaseFrac;
      end;
      for I := 0 to 23 do
        if LSwingBinW[I] > 1E-9 then
          LSwingBins[I] := LSwingBins[I] / LSwingBinW[I];

      LPeakBin := 0;
      LPeakVal := -1.0;
      LMeanBin := 0.0;
      for I := 0 to 23 do
      begin
        LMeanBin := LMeanBin + LSwingBins[I];
        if LSwingBins[I] > LPeakVal then
        begin
          LPeakVal := LSwingBins[I];
          LPeakBin := I;
        end;
      end;
      LMeanBin := LMeanBin / 24.0;
      if (LMeanBin > 1E-9) and (LPeakVal > LMeanBin * 1.25) then
      begin
        LPeakOffSum := 0.0;
        LPeakW := 0.0;
        for I := -1 to 1 do
        begin
          LAligned := (LPeakBin + I + 24) mod 24;
          LEx := Max(0.0, LSwingBins[LAligned] - LMeanBin * 0.90);
          LPeakOffSum := LPeakOffSum + I * LEx;
          LPeakW := LPeakW + LEx;
        end;
        if LPeakW > 1E-9 then
          LPeakSubOff := Max(-0.5, Min(0.5, LPeakOffSum / LPeakW))
        else
          LPeakSubOff := 0.0;

        LBin12 := LSwingBins[(LPeakBin + 12) mod 24];
        LOffPeak := 12;
        LOffPeakVal := -1.0;
        { Search symmetric off-beat window 7..17 around straight 50% (bin 12) so swing
          is invariant to whether the on-beat or swung off-beat transient has the larger
          5 ms flux peak (a 60/40 groove places the companion at +14.4 or +9.6 = 24 - 14.4). }
        for I := 7 to 17 do
        begin
          LAligned := (LPeakBin + I) mod 24;
          if LSwingBins[LAligned] > LOffPeakVal then
          begin
            LOffPeakVal := LSwingBins[LAligned];
            LOffPeak := I;
          end;
        end;
        if (LOffPeak <> 12) and
           (LOffPeakVal > LMeanBin * 1.28) and
           (LOffPeakVal > LBin12 * 1.15) and
           (LOffPeakVal >= LPeakVal * 0.18) and
           ((LOffPeak > 7) or (LSwingBins[(LPeakBin + 6) mod 24] <= LOffPeakVal * 1.05)) and
           ((LOffPeak < 17) or (LSwingBins[(LPeakBin + 18) mod 24] <= LOffPeakVal * 1.05)) then
        begin
          LOffSum := 0.0;
          LOffW := 0.0;
          for I := Max(7, LOffPeak - 1) to Min(17, LOffPeak + 1) do
          begin
            LEx := Max(0.0, LSwingBins[(LPeakBin + I) mod 24] - LMeanBin * 0.90);
            LOffSum := LOffSum + I * LEx;
            LOffW := LOffW + LEx;
          end;
          if LOffW > 1E-9 then
            Result.SwingRatio01 := Clamp01(Abs(((LOffSum / LOffW) - LPeakSubOff) - 12.0) / 4.0);
        end;
      end;
    end;
  end;

  { 10. GuitarFuzz01 (amp-cab mid-wall saturation) & CymbalWash01 (acoustic bronze wash) }
  LCymFloor := Clamp01((LP30High / LP85High - 0.12) / 0.44);
  LCymPres := Clamp01((LAirRms / LBandTotalRms - 0.015) / 0.095);
  Result.CymbalWash01 := Clamp01(0.55 * LCymPres + 0.45 * LCymFloor * Clamp01(LCymPres * 1.8 + 0.10));

  LMidWall := Clamp01(
    ((LMidRms + LHighMidRms) / Max(1E-12, LSubRms + LLowBodyRms + LMidRms + LHighMidRms) - 0.28) / 0.36);
  LSubPenalty := Clamp01((0.68 - Result.SubWeight01) / 0.42);
  LDrivePenalty := 1.0 - 0.55 * Clamp01((Result.SubBeatDrive01 - 0.50) / 0.45);
  LGritTerm := Clamp01((Result.Grit01 - 0.16) / 0.42);
  LBrightPresence := Clamp01((Result.Brightness01 - 0.18) / 0.46);
  Result.GuitarFuzz01 := Clamp01(
    (0.42 * LGritTerm + 0.30 * LMidWall + 0.18 * LBrightPresence + 0.10 * Result.CymbalWash01) *
    (0.38 + 0.62 * LSubPenalty) * LDrivePenalty *
    (1.0 - 0.76 * Clamp01((Result.HarmonicPurity01 - 0.58) / 0.36)));

  { 11. Universal AttackSoftness01 (bowed/pad vs hammered/plucked) & DrumPresence01
        (unpitched high-band snare/hat/cymbal bursts + rhythmic sub-kick pulse, attenuated for pure tonal audio) }
  LSharpness := Clamp01(
    0.55 * Clamp01((LMidFluxP90 / LMidFluxMed - 1.35) / 2.6) +
    0.45 * Result.Pluckiness01);
  Result.AttackSoftness01 := Clamp01(1.0 - LSharpness);

  LHighPerc := Clamp01((LAirRms / LBandTotalRms - 0.008) / 0.065) *
               Clamp01((LHighFluxP95 - 0.04) / 0.28);
  LPercDrive := Max(Result.SubBeatDrive01 * 0.85, Result.BassPulse01 * 0.75);
  LBassTrans := Clamp01((Result.SubWeight01 - 0.22) / 0.34) *
                Clamp01((Result.Punch01 - 0.14) / 0.38);
  LPurityDamp := (1.0 - 0.60 * Clamp01((Result.HarmonicPurity01 - 0.58) / 0.36)) *
                 (1.0 - 0.32 * Clamp01((Result.DynamicRange01 - 0.52) / 0.40));
  Result.DrumPresence01 := Clamp01(
    (0.78 * Max(Result.CymbalWash01, LHighPerc) +
     0.38 * LPercDrive +
     0.45 * LBassTrans) * LPurityDamp);

  Result.Valid := True;
  Result.TimbreFamily := ClassifyAcousticTimbreFamily(Result);
  ValidateAcousticProfile(Result);
  ReportWork(AProgress, 'acoustic_profile_measure', wuItems, LNumHops, LNumHops);
end;

function BlendAcousticProfiles(const AProfiles: TAcousticProfiles;
  const AWeights: array of Double): TAcousticProfile;
var
  I: Integer;
  LW, LSumW: Double;
  LB, LSub, LSpace, LWidth, LGrit, LPunch, LDrive, LBassP: Double;
  LPluck, LGFuzz, LCym, LPur, LSoft, LDrums, LDyn, LSwing: Double;
  LMaxDrums, LMaxSub: Double;
  LCent, LRoll, LC2, LC4, LCB2: Double;
begin
  Result := DefaultAcousticProfile;
  if Length(AProfiles) = 0 then Exit;
  LSumW := 0.0;
  LB := 0.0; LSub := 0.0; LSpace := 0.0; LWidth := 0.0;
  LGrit := 0.0; LPunch := 0.0; LDrive := 0.0; LBassP := 0.0;
  LPluck := 0.0; LGFuzz := 0.0; LCym := 0.0;
  LPur := 0.0; LSoft := 0.0; LDrums := 0.0; LDyn := 0.0; LSwing := 0.0;
  LMaxDrums := 0.0; LMaxSub := 0.0;
  LCent := 0.0; LRoll := 0.0; LC2 := 0.0; LC4 := 0.0; LCB2 := 0.0;

  for I := 0 to High(AProfiles) do
  begin
    if not AProfiles[I].Valid then Continue;
    if I <= High(AWeights) then
      LW := AWeights[I]
    else
      LW := 1.0;
    if LW <= 0.0 then Continue;
    LSumW := LSumW + LW;
    LB := LB + AProfiles[I].Brightness01 * LW;
    LSub := LSub + AProfiles[I].SubWeight01 * LW;
    LSpace := LSpace + AProfiles[I].SpaceTail01 * LW;
    LWidth := LWidth + AProfiles[I].StereoWidth01 * LW;
    LGrit := LGrit + AProfiles[I].Grit01 * LW;
    LPunch := LPunch + AProfiles[I].Punch01 * LW;
    LDrive := LDrive + AProfiles[I].SubBeatDrive01 * LW;
    LBassP := LBassP + AProfiles[I].BassPulse01 * LW;
    LPluck := LPluck + AProfiles[I].Pluckiness01 * LW;
    LGFuzz := LGFuzz + AProfiles[I].GuitarFuzz01 * LW;
    LCym := LCym + AProfiles[I].CymbalWash01 * LW;
    LPur := LPur + AProfiles[I].HarmonicPurity01 * LW;
    LSoft := LSoft + AProfiles[I].AttackSoftness01 * LW;
    LDrums := LDrums + AProfiles[I].DrumPresence01 * LW;
    LDyn := LDyn + AProfiles[I].DynamicRange01 * LW;
    LSwing := LSwing + AProfiles[I].SwingRatio01 * LW;
    LCent := LCent + AProfiles[I].SpectralCentroidHz * LW;
    LRoll := LRoll + AProfiles[I].Rolloff85Hz * LW;
    LC2 := LC2 + AProfiles[I].EighthCoherence * LW;
    LC4 := LC4 + AProfiles[I].SixteenthCoherence * LW;
    LCB2 := LCB2 + AProfiles[I].BassEighthCoherence * LW;
  end;

  if LSumW <= 1E-12 then Exit;
  { Preserve drum kit and sub-bass groove presence when a track opens with a quiet
    ambient intro window followed by a full groove window (share >= 25%). }
  for I := 0 to High(AProfiles) do
  begin
    if not AProfiles[I].Valid then Continue;
    if I <= High(AWeights) then LW := AWeights[I] else LW := 1.0;
    if (LW > 0.0) and ((LW / LSumW) >= 0.25) then
    begin
      if AProfiles[I].DrumPresence01 > LMaxDrums then
        LMaxDrums := AProfiles[I].DrumPresence01;
      if AProfiles[I].SubWeight01 > LMaxSub then
        LMaxSub := AProfiles[I].SubWeight01;
    end;
  end;

  Result.Valid := True;
  Result.Version := AcousticProfileVersion;
  Result.Brightness01 := Clamp01(LB / LSumW);
  Result.SubWeight01 := Clamp01(Max(LSub / LSumW, 0.65 * (LSub / LSumW) + 0.35 * LMaxSub));
  Result.SpaceTail01 := Clamp01(LSpace / LSumW);
  Result.StereoWidth01 := Clamp01(LWidth / LSumW);
  Result.Grit01 := Clamp01(LGrit / LSumW);
  Result.Punch01 := Clamp01(LPunch / LSumW);
  Result.SubBeatDrive01 := Clamp01(LDrive / LSumW);
  Result.BassPulse01 := Clamp01(LBassP / LSumW);
  Result.Pluckiness01 := Clamp01(LPluck / LSumW);
  Result.GuitarFuzz01 := Clamp01(LGFuzz / LSumW);
  Result.CymbalWash01 := Clamp01(LCym / LSumW);
  Result.HarmonicPurity01 := Clamp01(LPur / LSumW);
  Result.AttackSoftness01 := Clamp01(LSoft / LSumW);
  Result.DrumPresence01 := Clamp01(Max(LDrums / LSumW, 0.60 * (LDrums / LSumW) + 0.40 * LMaxDrums));
  Result.DynamicRange01 := Clamp01(LDyn / LSumW);
  Result.SwingRatio01 := Clamp01(LSwing / LSumW);
  Result.SpectralCentroidHz := LCent / LSumW;
  Result.Rolloff85Hz := LRoll / LSumW;
  Result.EighthCoherence := LC2 / LSumW;
  Result.SixteenthCoherence := LC4 / LSumW;
  Result.BassEighthCoherence := LCB2 / LSumW;

  if (Result.SixteenthCoherence >= 16.0) and (Result.SubBeatDrive01 >= 0.38) then
    Result.PulseSubdivision := 4
  else if (Result.EighthCoherence >= 2.2) or (Result.BassEighthCoherence >= 5.0) or
          (Result.BassPulse01 >= 0.25) then
    Result.PulseSubdivision := 2
  else
    Result.PulseSubdivision := 1;
  Result.TimbreFamily := ClassifyAcousticTimbreFamily(Result);
  ValidateAcousticProfile(Result);
end;

function AcousticProfileSummary(const AProfile: TAcousticProfile): String;
var
  LTone, LSpace, LDrive: String;
begin
  if not AProfile.Valid then
    Exit('No acoustic profile measured (authored or silent source)');
  if AProfile.Brightness01 >= 0.62 then LTone := 'bright'
  else if AProfile.Brightness01 <= 0.36 then LTone := 'dark'
  else LTone := 'warm';
  if AProfile.Grit01 >= 0.55 then LTone := LTone + '/gritty'
  else if AProfile.SubWeight01 >= 0.58 then LTone := LTone + '/sub-heavy';

  if AProfile.SpaceTail01 >= 0.62 then LSpace := 'cavernous space'
  else if AProfile.SpaceTail01 <= 0.38 then LSpace := 'tight dry room'
  else LSpace := 'medium space';

  case AProfile.PulseSubdivision of
    4: LDrive := '16th sub-beat drive';
    2: LDrive := '8th groove pulse';
  else
    LDrive := 'open sustained pulse';
  end;

  Result := Format('%s | %s | %s | %s (B:%d%% Sub:%d%% Sp:%d%% Grit:%d%% Plk:%d%% Gtr:%d%% Cym:%d%% Pur:%d%% Soft:%d%% Dr:%d%% Dyn:%d%% Drive:%d%%)',
    [AcousticTimbreFamilyLabel(AProfile.TimbreFamily), LTone, LSpace, LDrive,
     Round(AProfile.Brightness01 * 100),
     Round(AProfile.SubWeight01 * 100),
     Round(AProfile.SpaceTail01 * 100),
     Round(AProfile.Grit01 * 100),
     Round(AProfile.Pluckiness01 * 100),
     Round(AProfile.GuitarFuzz01 * 100),
     Round(AProfile.CymbalWash01 * 100),
     Round(AProfile.HarmonicPurity01 * 100),
     Round(AProfile.AttackSoftness01 * 100),
     Round(AProfile.DrumPresence01 * 100),
     Round(AProfile.DynamicRange01 * 100),
     Round(AProfile.SubBeatDrive01 * 100)]);
end;

function MeasureBarTempoObservations(const AClip: TAudioClip;
  const ABaseTempoMicroseconds: Integer;
  const ABarCount: Integer): TBarTempoObservations;
var
  LSamples: TAudioSamples;
  LRate, LCh, LFrames, LHop, LHops, H, I, B: Integer;
  LFlux, LLowFlux, LHiFlux: array of Double;
  LLpAlpha, LLpState, LLpMidAlpha, LLpMidState, LLpHiAlpha, LLpHiState, LMono, LHiS: Double;
  LPrevFull, LPrevLow, LPrevHi, LFullE, LLowE, LHiE, LLogF, LLogL, LLogH: Double;
  LBeatSec, LHopSec, LBaseLagHops, LBarHops: Double;
  LWinStart, LWinEnd, LWinLen, LLagMin, LLagMax, LLag, LBestLag, LLag2, LLag4, LLagHalf: Integer;
  LMean, LVar, LLowMean, LLowVar, LHiMean, LHiVar: Double;
  LCorr, LBestCorr, LBaseCorr, LCorrHalf, LCorrBar4, LCorrDouble: Double;
  LLowCorr1, LLowCorr2, LHiCorr1, LHiCorr2, LHiCorr4, LHiExcess2, LHiExcess4, LBaseHalf: Double;
  LPrevC, LNextC, LDen, LFrac, LRefinedLag, LRatio, LConfBlend: Double;
  LRawTempo, LRawHalf, LRawDbl: array of Double;
  LM0, LM1, LM2: Integer;

  function Median3(const A, B, C: Double): Double;
  begin
    if A <= B then
    begin
      if B <= C then Result := B
      else if A <= C then Result := C
      else Result := A;
    end
    else
    begin
      if A <= C then Result := A
      else if B <= C then Result := C
      else Result := B;
    end;
  end;

  function LocalAutocorr(const ASeries: array of Double;
    const AStart, ALen, ALag: Integer; const AMean, AVar: Double): Double;
  var
    K, LN: Integer;
    LSum: Double;
  begin
    if (ALag < 2) or (ALag >= ALen - 2) or (AVar <= 1e-12) then Exit(0.0);
    LN := ALen - ALag;
    LSum := 0.0;
    for K := 0 to LN - 1 do
      LSum := LSum + (ASeries[AStart + K] - AMean) * (ASeries[AStart + K + ALag] - AMean);
    Result := LSum / (LN * AVar);
  end;

  function CombScore(const AStart, ALen, ALag: Integer; const AMean, AVar: Double): Double;
  var
    LC1, LC2: Double;
  begin
    LC1 := Max(0.0, LocalAutocorr(LFlux, AStart, ALen, ALag, AMean, AVar));
    LC2 := Max(0.0, LocalAutocorr(LFlux, AStart, ALen, ALag * 2, AMean, AVar));
    { Combine 1-beat + 2-beat periodicity so half-time grooves (which peak strongly
      at 2-beat lag with sparse 1-beat energy) still lock accurately onto tempo! }
    Result := LC1 * 0.55 + LC2 * 0.45;
  end;
begin
  Result := nil;
  if (AClip = nil) or (ABarCount < 1) or (ABaseTempoMicroseconds < 200000) or
     (ABaseTempoMicroseconds > 1600000) then Exit;
  LRate := AClip.SampleRate;
  LCh := Max(1, AClip.Channels);
  LFrames := AClip.FrameCount;
  if (LRate < 8000) or (LFrames < LRate div 2) then Exit;

  SetLength(Result, ABarCount);
  for B := 0 to ABarCount - 1 do
  begin
    Result[B].TempoRatio := 1.0;
    Result[B].HalfTimeRatio := 0.0;
    Result[B].DoubleTimeRatio := 0.0;
    Result[B].Confidence := 0.0;
  end;

  LHop := Max(64, LRate div 100); // ~10ms resolution
  LHops := LFrames div LHop;
  if LHops < 32 then Exit;

  LSamples := AClip.CopySamples;
  SetLength(LFlux, LHops);
  SetLength(LLowFlux, LHops);
  SetLength(LHiFlux, LHops);
  // One-pole low-pass ~220 Hz (kick/bass) and band-limited snare-crack band ~1400..5000 Hz
  // (suppresses >6 kHz closed hi-hat sizzle so 8th-note hats cannot mask 4-beat snare half-time)
  LLpAlpha := 1.0 - Exp(-2.0 * Pi * 220.0 / LRate);
  LLpMidAlpha := 1.0 - Exp(-2.0 * Pi * 1400.0 / LRate);
  LLpHiAlpha := 1.0 - Exp(-2.0 * Pi * Min(5000.0, LRate * 0.42) / LRate);
  LLpState := 0.0;
  LLpMidState := 0.0;
  LLpHiState := 0.0;
  LPrevFull := 0.0;
  LPrevLow := 0.0;
  LPrevHi := 0.0;

  for H := 0 to LHops - 1 do
  begin
    LFullE := 0.0;
    LLowE := 0.0;
    LHiE := 0.0;
    for I := 0 to LHop - 1 do
    begin
      if LCh = 1 then
        LMono := LSamples[H * LHop + I]
      else
        LMono := 0.5 * (LSamples[(H * LHop + I) * LCh] + LSamples[(H * LHop + I) * LCh + 1]);
      LLpState := LLpState + LLpAlpha * (LMono - LLpState);
      LLpMidState := LLpMidState + LLpMidAlpha * (LMono - LLpMidState);
      LHiS := LMono - LLpMidState;
      LLpHiState := LLpHiState + LLpHiAlpha * (LHiS - LLpHiState);
      LFullE := LFullE + LMono * LMono;
      LLowE := LLowE + LLpState * LLpState;
      LHiE := LHiE + LLpHiState * LLpHiState;
    end;
    LLogF := Ln(1.0 + 35.0 * Sqrt(LFullE / LHop));
    LLogL := Ln(1.0 + 35.0 * Sqrt(LLowE / LHop));
    { Linear RMS flux on 1400..5000 Hz snare-crack band preserves snare-over-hat
      amplitude contrast (14x variance advantage) so steady 8th-note hi-hats never
      wash out 4-beat vs 2-beat snare periodicity. }
    LLogH := Sqrt(LHiE / LHop);
    LLowFlux[H] := Max(0.0, LLogL - LPrevLow);
    LHiFlux[H] := Max(0.0, LLogH - LPrevHi);
    LFlux[H] := Max(0.0, LLogF - LPrevFull) * 0.65 + LLowFlux[H] * 0.35;
    LPrevFull := LLogF;
    LPrevLow := LLogL;
    LPrevHi := LLogH;
  end;

  LHopSec := LHop / LRate;
  LBeatSec := ABaseTempoMicroseconds / 1000000.0;
  LBaseLagHops := LBeatSec / LHopSec;
  LBarHops := 4.0 * LBaseLagHops;
  if LBaseLagHops < 12.0 then Exit;

  LLagMin := Max(8, Round(LBaseLagHops / 1.22));
  LLagMax := Min(LHops div 2, Round(LBaseLagHops / 0.80));
  if LLagMax <= LLagMin + 1 then Exit;

  for B := 0 to ABarCount - 1 do
  begin
    // Overlapping ~2.5-bar window centered on bar B for crisp tempo + 2-beat/4-beat lag resolution
    LWinStart := Max(0, Round((B - 0.75) * LBarHops));
    LWinEnd := Min(LHops, Round((B + 1.75) * LBarHops));
    if LWinEnd - LWinStart < Max(Round(LBarHops * 1.8), LLagMax * 2 + 12) then
    begin
      LWinStart := Max(0, LWinEnd - Max(Round(LBarHops * 2.2), LLagMax * 2 + 16));
      LWinEnd := Min(LHops, LWinStart + Max(Round(LBarHops * 2.2), LLagMax * 2 + 16));
    end;
    LWinLen := LWinEnd - LWinStart;
    if LWinLen < LLagMax + 6 then Continue;

    LMean := 0.0;
    LLowMean := 0.0;
    LHiMean := 0.0;
    for I := 0 to LWinLen - 1 do
    begin
      LMean := LMean + LFlux[LWinStart + I];
      LLowMean := LLowMean + LLowFlux[LWinStart + I];
      LHiMean := LHiMean + LHiFlux[LWinStart + I];
    end;
    LMean := LMean / LWinLen;
    LLowMean := LLowMean / LWinLen;
    LHiMean := LHiMean / LWinLen;
    LVar := 0.0;
    LLowVar := 0.0;
    LHiVar := 0.0;
    for I := 0 to LWinLen - 1 do
    begin
      LVar := LVar + Sqr(LFlux[LWinStart + I] - LMean);
      LLowVar := LLowVar + Sqr(LLowFlux[LWinStart + I] - LLowMean);
      LHiVar := LHiVar + Sqr(LHiFlux[LWinStart + I] - LHiMean);
    end;
    LVar := LVar / LWinLen;
    LLowVar := LLowVar / LWinLen;
    LHiVar := LHiVar / LWinLen;
    if LVar <= 1e-10 then Continue;

    LBestLag := Round(LBaseLagHops);
    LBaseCorr := CombScore(LWinStart, LWinLen, LBestLag, LMean, LVar);
    LBestCorr := LBaseCorr;

    for LLag := LLagMin to LLagMax do
    begin
      LCorr := CombScore(LWinStart, LWinLen, LLag, LMean, LVar);
      // Light prior favoring proximity to base beat period unless local peak is stronger
      LRatio := LBaseLagHops / LLag;
      LCorr := LCorr - Abs(LRatio - 1.0) * 0.06;
      if LCorr > LBestCorr then
      begin
        LBestCorr := LCorr;
        LBestLag := LLag;
      end;
    end;

    // Parabolic sub-hop refinement around best lag using the same comb objective
    LRefinedLag := LBestLag;
    if (LBestLag > LLagMin) and (LBestLag < LLagMax) then
    begin
      LPrevC := CombScore(LWinStart, LWinLen, LBestLag - 1, LMean, LVar);
      LCorr := CombScore(LWinStart, LWinLen, LBestLag, LMean, LVar);
      LNextC := CombScore(LWinStart, LWinLen, LBestLag + 1, LMean, LVar);
      LDen := LPrevC - 2.0 * LCorr + LNextC;
      if Abs(LDen) > 1e-9 then
      begin
        LFrac := 0.5 * (LPrevC - LNextC) / LDen;
        if Abs(LFrac) <= 0.6 then
          LRefinedLag := LBestLag + LFrac;
      end;
    end;

    // Measure full, low-kick, and high/mid snare-band periodicities (1-beat, 2-beat, 4-beat, 0.5-beat)
    LCorr := Max(0.0, LocalAutocorr(LFlux, LWinStart, LWinLen, LBestLag, LMean, LVar));
    LLag2 := Round(LRefinedLag * 2.0);
    LLag4 := Round(LRefinedLag * 4.0);
    LLagHalf := Max(4, Round(LRefinedLag * 0.5));
    LCorrHalf := Max(0.0, LocalAutocorr(LFlux, LWinStart, LWinLen, LLag2, LMean, LVar));
    { Search +/-2 hops (+/-20ms) around 4*LRefinedLag to absorb 4x rounding error on crisp kick/snare transients }
    LCorrBar4 := 0.0;
    for I := -2 to 2 do
      LCorrBar4 := Max(LCorrBar4, LocalAutocorr(LFlux, LWinStart, LWinLen, LLag4 + I, LMean, LVar));
    LCorrDouble := Max(0.0, LocalAutocorr(LFlux, LWinStart, LWinLen, LLagHalf, LMean, LVar));

    LLowCorr1 := 0.0;
    LLowCorr2 := 0.0;
    if LLowVar > 1e-10 then
    begin
      LLowCorr1 := Max(0.0, LocalAutocorr(LLowFlux, LWinStart, LWinLen, LBestLag, LLowMean, LLowVar));
      for I := -1 to 1 do
        LLowCorr2 := Max(LLowCorr2, LocalAutocorr(LLowFlux, LWinStart, LWinLen, LLag2 + I, LLowMean, LLowVar));
    end;

    LHiCorr1 := 0.0;
    LHiCorr2 := 0.0;
    LHiCorr4 := 0.0;
    if LHiVar > 1e-10 then
    begin
      for I := -1 to 1 do
        LHiCorr1 := Max(LHiCorr1, LocalAutocorr(LHiFlux, LWinStart, LWinLen, LBestLag + I, LHiMean, LHiVar));
      for I := -1 to 1 do
        LHiCorr2 := Max(LHiCorr2, LocalAutocorr(LHiFlux, LWinStart, LWinLen, LLag2 + I, LHiMean, LHiVar));
      for I := -3 to 3 do
        LHiCorr4 := Max(LHiCorr4, LocalAutocorr(LHiFlux, LWinStart, LWinLen, LLag4 + I, LHiMean, LHiVar));
    end;
    LHiExcess2 := Max(0.0, LHiCorr2 - LHiCorr1);
    LHiExcess4 := Max(0.0, LHiCorr4 - Max(LHiCorr1, LHiCorr2));

    Result[B].Confidence := Clamp01(
      Max(LCorr, Max(LCorrHalf, Max(LCorrDouble, Max(LCorrBar4, LHiCorr4) * 0.90))) * 1.8);
    if Result[B].Confidence >= 0.08 then
    begin
      LRatio := LBaseLagHops / Max(8.0, LRefinedLag);
      { Damp uncertain low-confidence fuzz/wash bars smoothly toward 1.00 so single-bar
        autocorrelation jitter never injects spurious +/-20% tempo swings. }
      if Result[B].Confidence < 0.18 then
      begin
        LConfBlend := (Result[B].Confidence - 0.08) / 0.10;
        LRatio := 1.0 + (LRatio - 1.0) * LConfBlend;
      end;
      Result[B].TempoRatio := Max(0.84, Min(1.18, LRatio));

      { Snare-aware true half-time discrimination (hat-invariant via excess above 1-beat):
        1) True half-time (boom-bap/doom/lo-fi): snare repeats once per 4-beat bar
           (HiCorr4 > HiCorr2 * 1.25 and HiCorr4 >= 0.14, OR clear 4-beat excess above
           steady 1-beat/2-beat hi-hats).
        2) Standard 4/4 backbeat (snare every 2 beats: strong HiCorr2 rising clearly above
           1-beat hat floor with no 4-beat snare excess): keep HalfTimeRatio damped!
        3) Weak 2-beat snare (dark/drumless/low-kick half-time): allow strong 2-beat
           low-kick or full-band half-time dominance when 1-beat pulse is clearly weaker. }
      if ((LHiCorr4 >= 0.14) and (LHiCorr4 > LHiCorr2 * 1.25)) or
         ((LHiCorr4 >= 0.20) and (LHiExcess4 >= 0.06) and (LHiExcess4 > LHiExcess2 * 1.5)) then
      begin
        Result[B].HalfTimeRatio := Max(
          Clamp01(LHiCorr4 / Max(1e-6, LHiCorr4 + LHiCorr2 * 0.75)),
          Clamp01(LHiExcess4 / Max(1e-6, LHiExcess4 + LHiExcess2 + 0.025)));
      end
      else if (LHiCorr2 >= 0.16) and (LHiExcess2 >= 0.08) and
              (LHiCorr4 <= LHiCorr2 * 1.20) and (LHiExcess4 < 0.08) then
      begin
        if LCorr + LCorrHalf > 1e-6 then
          Result[B].HalfTimeRatio := Clamp01(0.35 * (LCorrHalf / (LCorr + LCorrHalf)))
        else
          Result[B].HalfTimeRatio := 0.0;
      end
      else
      begin
        LBaseHalf := 0.0;
        if LCorr + LCorrHalf > 1e-6 then
        begin
          if LCorrHalf > LCorr * 1.15 then
            LBaseHalf := Clamp01(LCorrHalf / (LCorr + LCorrHalf))
          else
            LBaseHalf := Clamp01(0.50 * (LCorrHalf / (LCorr + LCorrHalf)));
        end;
        if (LLowCorr2 >= 0.18) and (LLowCorr2 > LLowCorr1 * 1.35) and
           (LCorr < LCorrHalf * 0.85) then
          LBaseHalf := Max(LBaseHalf, Clamp01(LLowCorr2 / Max(1e-6, LLowCorr1 + LLowCorr2)));
        if (ABaseTempoMicroseconds <= 575000) and
           (LCorrBar4 >= 0.16) and
           (LCorrBar4 > LCorr * 1.05) and
           (LCorrHalf < LCorrBar4 * 0.45) then
          LBaseHalf := Max(LBaseHalf, Clamp01(LCorrBar4 / Max(1e-6, LCorrHalf + LCorrBar4)));
        Result[B].HalfTimeRatio := LBaseHalf;
      end;

      // DoubleTimeRatio > 0.52 means 0.5-beat sub-pulse rivals or exceeds 1-beat pulse!
      if LCorr + LCorrDouble > 1e-6 then
        Result[B].DoubleTimeRatio := Clamp01(LCorrDouble / (LCorr + LCorrDouble));
    end;
  end;

  { 3-bar median filter preserves clean multi-bar section boundaries (e.g. 4-bar straight
    into 4-bar half-time) while eliminating isolated single-bar harmonic-jump outliers. }
  if ABarCount >= 3 then
  begin
    SetLength(LRawTempo, ABarCount);
    SetLength(LRawHalf, ABarCount);
    SetLength(LRawDbl, ABarCount);
    for B := 0 to ABarCount - 1 do
    begin
      LRawTempo[B] := Result[B].TempoRatio;
      LRawHalf[B] := Result[B].HalfTimeRatio;
      LRawDbl[B] := Result[B].DoubleTimeRatio;
    end;
    for B := 0 to ABarCount - 1 do
    begin
      if B = 0 then
      begin
        LM0 := 0; LM1 := 1; LM2 := 2;
      end
      else if B = ABarCount - 1 then
      begin
        LM0 := ABarCount - 3; LM1 := ABarCount - 2; LM2 := ABarCount - 1;
      end
      else
      begin
        LM0 := B - 1; LM1 := B; LM2 := B + 1;
      end;
      Result[B].TempoRatio := Median3(LRawTempo[LM0], LRawTempo[LM1], LRawTempo[LM2]);
      Result[B].HalfTimeRatio := Median3(LRawHalf[LM0], LRawHalf[LM1], LRawHalf[LM2]);
      Result[B].DoubleTimeRatio := Median3(LRawDbl[LM0], LRawDbl[LM1], LRawDbl[LM2]);
    end;
  end;
end;

function EstimateWindowTempoConsensusBpm(const AClip: TAudioClip;
  const ACandidateBpms, ACandidateScores: array of Double;
  out AConfidence: Double): Double;
const
  CMinBpm = 55.0;
  CMaxBpm = 175.0;
var
  LRate, LCh, LFrames, LHop, LWin, LHops, H, I, LMaxLag, L, LSteps, S, M, LH0, LH1: Integer;
  LLowAlpha, LHighAlpha, LLowState, LHighLpState, LMono, LHighS, LW2: Double;
  LLogF, LLogL, LLogH, LMonoSq, LLowSq, LHighSq: Double;
  LPrevFull, LPrevLow, LPrevHigh: Double;
  LFlux, LAutoCorr, LHannSq, LFullEArr, LLowEArr, LHighEArr: array of Double;
  LMean, LVar, LSum, LHopSec, LFluxActivity: Double;
  LBpm, LPeakBpm, LPeakWeighted, LPeakRaw, LRaw, LWeighted, LBaseSum, LBaseMean: Double;
  LRefineStart, LRefineBpm, LRefineWeighted, LRefineRaw: Double;
  LBestCandBpm, LBestCandScore, LBestCandRaw, LMaxCandScore, LCScoreNorm: Double;
  LFallbackBpm, LFallbackScore, LCandBpm, LCandScore, LTestBpm: Double;
  LDoubleBpm, LHalfBpm, LR1Main, LR1Double, LR1Half, LCombDouble, LCombHalf: Double;
  LMult: array[0..2] of Double;

  function InterpCorr(const ALagF: Double): Double;
  var
    LIdx: Integer;
    LFrac: Double;
  begin
    if (ALagF < 1.0) or (ALagF >= LMaxLag) then Exit(0.0);
    LIdx := Floor(ALagF);
    LFrac := ALagF - LIdx;
    Result := LAutoCorr[LIdx] * (1.0 - LFrac) + LAutoCorr[LIdx + 1] * LFrac;
  end;

  function EvalRawComb(const ABpm: Double): Double;
  var
    LLag1, LR1, LR2, LR4: Double;
  begin
    if (ABpm < 30.0) or (ABpm > 300.0) then Exit(0.0);
    LLag1 := 60.0 / (ABpm * LHopSec);
    LR1 := Max(0.0, InterpCorr(LLag1));
    if LLag1 * 2.0 < LMaxLag then
      LR2 := Max(0.0, InterpCorr(LLag1 * 2.0))
    else
      LR2 := LR1;
    if LLag1 * 4.0 < LMaxLag then
      LR4 := Max(0.0, InterpCorr(LLag1 * 4.0))
    else
      LR4 := LR2;
    Result := 0.50 * LR1 + 0.35 * LR2 + 0.15 * LR4;
  end;

  function TempoPrior(const ABpm: Double): Double;
  var
    LOct: Double;
  begin
    LOct := Log2(Max(30.0, ABpm) / 118.0);
    Result := 0.82 + 0.18 * Exp(-0.5 * Sqr(LOct / 0.55));
  end;

  function FoldFallbackBpm(const ABpm: Double): Double;
  begin
    Result := ABpm;
    while Result > 152.0 do Result := Result * 0.5;
    while Result < 55.0 do Result := Result * 2.0;
  end;

  procedure RefineAround(const ACenterBpm: Double; out AOutBpm, AOutRaw, AOutWeighted: Double);
  var
    K: Integer;
    LProbe, LPRaw, LPW: Double;
  begin
    AOutBpm := Max(CMinBpm, Min(CMaxBpm, ACenterBpm));
    AOutRaw := EvalRawComb(AOutBpm);
    AOutWeighted := AOutRaw * TempoPrior(AOutBpm);
    LRefineStart := Max(CMinBpm, ACenterBpm - 0.5);
    for K := 0 to 10 do
    begin
      LProbe := Min(CMaxBpm, LRefineStart + K * 0.1);
      LPRaw := EvalRawComb(LProbe);
      LPW := LPRaw * TempoPrior(LProbe);
      if LPW > AOutWeighted then
      begin
        AOutWeighted := LPW;
        AOutRaw := LPRaw;
        AOutBpm := LProbe;
      end;
    end;
  end;
begin
  AConfidence := 0.0;
  LFallbackBpm := 120.0;
  LFallbackScore := -1.0;
  LMaxCandScore := 0.0;
  for I := 0 to High(ACandidateBpms) do
  begin
    LCandBpm := ACandidateBpms[I];
    if IsNan(LCandBpm) or IsInfinite(LCandBpm) or (LCandBpm < 30.0) or (LCandBpm > 300.0) then
      Continue;
    if I <= High(ACandidateScores) then
    begin
      LCandScore := ACandidateScores[I];
      if IsNan(LCandScore) or IsInfinite(LCandScore) or (LCandScore < 0.0) then
        LCandScore := 0.0;
    end
    else
      LCandScore := 1.0;
    if LCandScore > LMaxCandScore then
      LMaxCandScore := LCandScore;
    if LCandScore > LFallbackScore then
    begin
      LFallbackScore := LCandScore;
      LFallbackBpm := FoldFallbackBpm(LCandBpm);
    end;
  end;
  Result := LFallbackBpm;

  if (AClip = nil) or (AClip.SampleRate < 8000) or (AClip.SampleRate > 192000) or
     (AClip.FrameCount < 1) or not (AClip.Channels in [1, 2]) then
    Exit;

  LRate := AClip.SampleRate;
  LCh := AClip.Channels;
  if AClip.FrameCount > LRate * 30 then
    LFrames := LRate * 30
  else
    LFrames := AClip.FrameCount;

  LHop := Max(64, LRate div 100); // ~10 ms hop, 40 ms Hann window suppresses >50 Hz chord-beating ripple
  LWin := LHop * 4;
  if LFrames < LWin then Exit;
  LHops := (LFrames - LWin) div LHop + 1;
  if LHops < 48 then Exit;
  LHopSec := LHop / LRate;

  SetLength(LHannSq, LWin);
  for I := 0 to LWin - 1 do
    LHannSq[I] := Sqr(PeriodicHannWeight(I, LWin));

  SetLength(LFullEArr, LHops);
  SetLength(LLowEArr, LHops);
  SetLength(LHighEArr, LHops);
  for H := 0 to LHops - 1 do
  begin
    LFullEArr[H] := 0.0;
    LLowEArr[H] := 0.0;
    LHighEArr[H] := 0.0;
  end;

  LLowAlpha := 1.0 - Exp(-2.0 * Pi * 160.0 / LRate);
  LHighAlpha := 1.0 - Exp(-2.0 * Pi * 1800.0 / LRate);
  LLowState := 0.0;
  LHighLpState := 0.0;
  for I := 0 to LFrames - 1 do
  begin
    if LCh = 2 then
      LMono := 0.5 * (AClip.SampleAt(I, 0) + AClip.SampleAt(I, 1))
    else
      LMono := AClip.SampleAt(I, 0);
    LLowState := LLowState + LLowAlpha * (LMono - LLowState);
    LHighLpState := LHighLpState + LHighAlpha * (LMono - LHighLpState);
    LHighS := LMono - LHighLpState;
    LMonoSq := LMono * LMono;
    LLowSq := LLowState * LLowState;
    LHighSq := LHighS * LHighS;
    LH1 := I div LHop;
    LH0 := LH1 - 3;
    if LH0 < 0 then LH0 := 0;
    if LH1 >= LHops then LH1 := LHops - 1;
    for H := LH0 to LH1 do
    begin
      LW2 := LHannSq[I - H * LHop];
      LFullEArr[H] := LFullEArr[H] + LMonoSq * LW2;
      LLowEArr[H] := LLowEArr[H] + LLowSq * LW2;
      LHighEArr[H] := LHighEArr[H] + LHighSq * LW2;
    end;
  end;

  SetLength(LFlux, LHops);
  LPrevFull := 0.0;
  LPrevLow := 0.0;
  LPrevHigh := 0.0;
  for H := 0 to LHops - 1 do
  begin
    LLogF := Ln(1.0 + 35.0 * Sqrt(2.0 * LFullEArr[H] / LWin));
    LLogL := Ln(1.0 + 35.0 * Sqrt(2.0 * LLowEArr[H] / LWin));
    LLogH := Ln(1.0 + 35.0 * Sqrt(2.0 * LHighEArr[H] / LWin));
    if H = 0 then
      LFlux[0] := 0.0
    else
      LFlux[H] := 0.50 * Max(0.0, LLogF - LPrevFull) +
                  0.30 * Max(0.0, LLogL - LPrevLow) +
                  0.20 * Max(0.0, LLogH - LPrevHigh);
    LPrevFull := LLogF;
    LPrevLow := LLogL;
    LPrevHigh := LLogH;
  end;

  LMaxLag := Min(LHops - 4, Ceil(4.0 * 60.0 / (CMinBpm * LHopSec)) + 4);
  if LMaxLag < 20 then Exit;

  LMean := 0.0;
  for H := 0 to LHops - 1 do
    LMean := LMean + LFlux[H];
  LMean := LMean / LHops;

  LVar := 0.0;
  for H := 0 to LHops - 1 do
  begin
    LFlux[H] := LFlux[H] - LMean;
    LVar := LVar + LFlux[H] * LFlux[H];
  end;
  LVar := LVar / LHops;
  { Require meaningful transient flux variance so continuous pads/drones with
    microscopic window ripple never claim high rhythmic confidence. }
  LFluxActivity := Clamp01((Sqrt(Max(0.0, LVar)) - 0.018) / 0.055);
  if (LVar <= 1E-10) or (LFluxActivity <= 0.01) then Exit;

  SetLength(LAutoCorr, LMaxLag + 1);
  LAutoCorr[0] := 1.0;
  for L := 1 to LMaxLag do
  begin
    LSum := 0.0;
    for H := 0 to LHops - L - 1 do
      LSum := LSum + LFlux[H] * LFlux[H + L];
    LAutoCorr[L] := LSum / ((LHops - L) * LVar);
  end;

  LSteps := Round((CMaxBpm - CMinBpm) * 2.0); // 0.5 BPM grid over 55..175 BPM
  LPeakBpm := 120.0;
  LPeakWeighted := -1.0;
  LPeakRaw := 0.0;
  LBaseSum := 0.0;
  for S := 0 to LSteps do
  begin
    LBpm := CMinBpm + S * 0.5;
    LRaw := EvalRawComb(LBpm);
    LBaseSum := LBaseSum + LRaw;
    LWeighted := LRaw * TempoPrior(LBpm);
    if LWeighted > LPeakWeighted then
    begin
      LPeakWeighted := LWeighted;
      LPeakRaw := LRaw;
      LPeakBpm := LBpm;
    end;
  end;
  LBaseMean := LBaseSum / (LSteps + 1);
  RefineAround(LPeakBpm, LPeakBpm, LPeakRaw, LPeakWeighted);

  { Octave disambiguation: promote subharmonic < 84 BPM to 2x when 1-beat correlation
    at 2x is genuinely strong (prevents 124 BPM grooves from halving to 62 BPM while
    preserving true slow ballads whose 2x beat lag is empty). }
  if (LPeakBpm < 84.0) and (LPeakBpm * 2.0 <= CMaxBpm) then
  begin
    LDoubleBpm := LPeakBpm * 2.0;
    LR1Main := Max(0.0, InterpCorr(60.0 / (LPeakBpm * LHopSec)));
    LR1Double := Max(0.0, InterpCorr(60.0 / (LDoubleBpm * LHopSec)));
    LCombDouble := EvalRawComb(LDoubleBpm);
    { Promote < 84 BPM subharmonics to 2x either when 2x dominates a weak/absent
      1-beat pulse (half-time boom-bap where 62 BPM wins comb solely from bar/2-bar
      lags while R1Main ~ 0 and R1Double >> R1Main), or when 2x has strong pulse and
      competitive comb. True slow 60..80 BPM ballads/piano have strong R1Main and
      near-zero R1Double so neither branch triggers. }
    if ((LR1Double >= 0.12) and (LR1Double >= LR1Main * 1.50) and
        (LCombDouble >= LPeakRaw * 0.50)) or
       ((LR1Double >= 0.16) and (LR1Double >= LR1Main * 0.62) and
        (LCombDouble >= LPeakRaw * 0.65)) then
    begin
      RefineAround(LDoubleBpm, LRefineBpm, LRefineRaw, LRefineWeighted);
      LPeakBpm := LRefineBpm;
      LPeakRaw := LRefineRaw;
      LPeakWeighted := LRefineWeighted;
    end;
  end
  else if (LPeakBpm > 148.0) and (LPeakBpm * 0.5 >= CMinBpm) then
  begin
    LHalfBpm := LPeakBpm * 0.5;
    LR1Main := Max(0.0, InterpCorr(60.0 / (LPeakBpm * LHopSec)));
    LR1Half := Max(0.0, InterpCorr(60.0 / (LHalfBpm * LHopSec)));
    LCombHalf := EvalRawComb(LHalfBpm);
    if (LCombHalf >= LPeakRaw * 0.96) and (LR1Main < LR1Half * 0.70) then
    begin
      RefineAround(LHalfBpm, LRefineBpm, LRefineRaw, LRefineWeighted);
      LPeakBpm := LRefineBpm;
      LPeakRaw := LRefineRaw;
      LPeakWeighted := LRefineWeighted;
    end;
  end;

  AConfidence := Clamp01((LPeakRaw - Max(0.0, LBaseMean)) * 1.85) * LFluxActivity;
  if (LPeakRaw < 0.08) or (AConfidence < 0.08) then
  begin
    Result := LFallbackBpm;
    Exit;
  end;

  { Score external beat candidates (and their 0.5x/2x octave partners) against the
    full-window curve; only candidates genuinely supported across the full window
    can refine or win over the full-window autocorrelation peak. }
  LBestCandBpm := LPeakBpm;
  LBestCandScore := LPeakWeighted;
  LBestCandRaw := LPeakRaw;
  LMult[0] := 1.0;
  LMult[1] := 0.5;
  LMult[2] := 2.0;
  for I := 0 to High(ACandidateBpms) do
  begin
    LCandBpm := ACandidateBpms[I];
    if IsNan(LCandBpm) or IsInfinite(LCandBpm) or (LCandBpm < 30.0) or (LCandBpm > 300.0) then
      Continue;
    if I <= High(ACandidateScores) then
    begin
      LCandScore := ACandidateScores[I];
      if IsNan(LCandScore) or IsInfinite(LCandScore) or (LCandScore < 0.0) then
        LCandScore := 0.0;
    end
    else
      LCandScore := 1.0;
    if LMaxCandScore > 1E-6 then
      LCScoreNorm := Clamp01(LCandScore / LMaxCandScore)
    else
      LCScoreNorm := 0.5;

    for M := 0 to 2 do
    begin
      LTestBpm := LCandBpm * LMult[M];
      if (LTestBpm < CMinBpm) or (LTestBpm > CMaxBpm) then Continue;
      if (LTestBpm < 84.0) and (Abs(LPeakBpm - LTestBpm * 2.0) <= 6.0) then Continue;
      LRaw := EvalRawComb(LTestBpm);
      if LRaw < LPeakRaw * 0.80 then Continue;
      LWeighted := LRaw * TempoPrior(LTestBpm) * (1.0 + 0.12 * LCScoreNorm);
      if LWeighted > LBestCandScore then
      begin
        LBestCandScore := LWeighted;
        LBestCandBpm := LTestBpm;
        LBestCandRaw := LRaw;
      end;
    end;
  end;

  Result := LBestCandBpm;
  AConfidence := Clamp01((Max(LPeakRaw, LBestCandRaw) - Max(0.0, LBaseMean)) * 1.85) * LFluxActivity;
end;

end.
