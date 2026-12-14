(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.acoustic.profile;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.progress,
  pythian.instrument.fingerprint;

const
  AcousticProfileVersion = 1;
  AcousticProfilePolicy = 'pure-dsp-spectral-fx-groove-v16';
  PreviousAcousticProfilePolicy = 'pure-dsp-spectral-fx-groove-v15';
  MixedAcousticProfilePolicy = 'mixed';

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

  { Measurement provenance is distinct from the profile's data format.
    Combining saved profiles cannot remeasure their source recordings. }
  TAcousticBandMeasurement = (abmNativeRate, abmLegacyStride, abmMixed, abmUnknown);

  { Deterministic pure-DSP acoustic & rhythmic pulse fingerprint measured from a
    recording window. Experimental control signals for adaptive sound/FX mapping
    and linked WFC production texture weighting — never claimed as instrument
    identification, stem separation, or source timbre cloning. }
  TAcousticProfile = record
    Valid: Boolean;
    BandMeasurement: TAcousticBandMeasurement;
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
    { Dominant rhythmic subdivision: 1 = quarter/open, 2 = 8th, 3 = triplet/12-8, 4 = 16th, 6 = sextuplet }
    PulseSubdivision: Integer;
    { Universal rhythmic pattern & meter DNA (0..1, pure DSP, zero genre hardcoding) }
    TripletFeel01: Double;
    Syncopation01: Double;
    GallopFeel01: Double;
    RhythmicRest01: Double;
    MeterNumerator: Integer;     // 3, 4, 5, 6, or 7 (default 4)
    MeterConfidence01: Double;   // 0..1 bar-level accent periodicity margin
    { Proposed experimental acoustic timbre family (overridable) }
    TimbreFamily: TAcousticTimbreFamily;
    { Physical spectral anchors (Hz) }
    SpectralCentroidHz: Double;
    Rolloff85Hz: Double;
    { Diagnostic coherence ratios (on-grid vs off-grid modulation SNR) }
    EighthCoherence: Double;
    SixteenthCoherence: Double;
    BassEighthCoherence: Double;
    TripletCoherence: Double;
    SextupletCoherence: Double;
    { Universal 12-slot beat-phase onset profile (0, 1/12, ..., 11/12 of beat:
      0=downbeat, 3=1/4, 4=1/3 triplet, 6=1/2 8th, 8=2/3 triplet, 9=3/4 gallop) }
    HasBeatPhase: Boolean;
    BeatPhaseProfile: array[0..11] of Double;
    BandBeatPhase: array[0..2, 0..11] of Double; // 0=Low/Kick-Bass, 1=Mid/Snare-Harm, 2=High/Hat-Lead
    { Pure-DSP band-isolated spatial & FX isolation descriptors }
    LowWidth01: Double;
    MidStereoWidth01: Double;
    HighAirWidth01: Double;
    MidSpaceTail01: Double;
    KeyDownBloom01: Double;
    EchoStrength01: Double;
    EchoDelayBeatRatio: Double;
    ModulationDepth01: Double;
    SidechainPump01: Double; { Universal kick-to-midband rhythmic ducking depth (0..1) }
    { Universal pure-DSP drum micro-groove & articulation descriptors (0..1) }
    DrumMicroJitter01: Double;
    SnareLayback01: Double;
    HatSubdiv16th01: Double;
    DrumDynContrast01: Double;
    { Universal 4-band 12D physical timbre fingerprints & auxiliary percussion cues
      (pure DSP, zero ML; enables full-catalog 104-instrument & 7-kit auto scoring) }
    HasBandTimbres: Boolean;
    LowBand: TTimbreVector;
    MidBand: TTimbreVector;
    HighBand: TTimbreVector;
    PercBand: TTimbreVector;
    PercAux: TPercussionAuxSignature;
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

  { Per-bar pure-DSP spatial & FX observation measured directly from source audio
    over 10 ms stereo M/S band envelopes. Captures bar-to-bar reverb tail, key-down
    stereo bloom, tempo-synced echo return, stereo/LFO modulation, snare hall tail,
    and local saturation/grit without any ML runtime or genre shortcuts. }
  TBarFxObservation = record
    WetTail01: Double;     // 0..1 mid-band reverb/wash tail density in this bar
    KeyBloom01: Double;    // 0..1 post-key-down stereo bloom swell in this bar
    EchoReturn01: Double;  // 0..1 tempo-synced mid/side echo energy in this bar
    StereoMod01: Double;   // 0..1 stereo width & chorus/phaser modulation in this bar
    SnareHall01: Double;   // 0..1 upper-mid/high percussive hall/plate tail in this bar
    Grit01: Double;        // 0..1 local distortion/saturation density in this bar
    Confidence: Double;    // 0..1 bar audio activity confidence (0 on silence)
  end;
  TBarFxObservations = array of TBarFxObservation;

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
{ Same bounded acoustic profile measurement, optionally accepting HPSS-separated
  AHarmonic and APercussive clips (any nil entry falls back seamlessly to AClip).
  When APercussive carries active percussive energy, micro-groove & snare-layback
  timing are measured directly on APercussive so dense guitars/pads cannot mask
  millisecond-scale drum transients. }
function MeasureAcousticProfileSeparated(const AClip, AHarmonic, APercussive: TAudioClip;
  const ATempoMicroseconds: Integer;
  const AProgress: TWorkProgressCallback = nil): TAcousticProfile;
{ Universal tempo harmonic disambiguation (2:1 double-time octave fold on slow
  drumless recordings + 3:2 compound-triplet fold when a 12/8 or triplet groove
  locked onto its 1.5x dotted-quarter harmonic). Updates ATempoMicroseconds and
  AProfile in place only when physical evidence strongly confirms the fold. }
function ResolveHarmonicTempoFold(const AClip, AHarmonic, APercussive: TAudioClip;
  var ATempoMicroseconds: Integer; var AProfile: TAcousticProfile;
  const AProgress: TWorkProgressCallback = nil): Boolean;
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
  curve. A weak result may be disambiguated by a pulse and longer figure
  that recur in both low and high bands. Returns consensus BPM
  and AConfidence (0..1). Pure Pascal DSP with no beat-unit dependency. }
function EstimateWindowTempoConsensusBpm(const AClip: TAudioClip;
  const ACandidateBpms, ACandidateScores: array of Double;
  out AConfidence: Double): Double;
{ Measures per-bar spatial & FX observations (wet tail, key-down stereo bloom,
  tempo-synced echo return, stereo/LFO modulation, snare hall tail, and local grit)
  over 10 ms stereo M/S band envelopes in O(N) pure Pascal DSP. Mono clips degrade
  width/bloom cleanly to 0 without NaNs; silent bars report Confidence = 0. }
function MeasureBarFxObservations(const AClip: TAudioClip;
  const ABaseTempoMicroseconds: Integer;
  const ABarCount: Integer;
  const AEchoDelayBeatRatio: Double = 0.75): TBarFxObservations;
function AcousticProfileToMixContext(const AProfile: TAcousticProfile): TFullMixAcousticContext;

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
  Result.TripletFeel01 := 0.0;
  Result.Syncopation01 := 0.25;
  Result.GallopFeel01 := 0.0;
  Result.RhythmicRest01 := 0.15;
  Result.MeterNumerator := 4;
  Result.MeterConfidence01 := 0.0;
  Result.TripletCoherence := 0.0;
  Result.SextupletCoherence := 0.0;
  Result.HasBeatPhase := False;
  Result.TimbreFamily := atfElectronicSynth;
  Result.SpectralCentroidHz := 1400.0;
  Result.Rolloff85Hz := 2800.0;
  Result.LowWidth01 := 0.0;
  Result.MidStereoWidth01 := 0.35;
  Result.HighAirWidth01 := 0.40;
  Result.MidSpaceTail01 := 0.40;
  Result.KeyDownBloom01 := 0.0;
  Result.EchoStrength01 := 0.0;
  Result.EchoDelayBeatRatio := 0.75;
  Result.ModulationDepth01 := 0.0;
  Result.SidechainPump01 := 0.0;
  Result.DrumMicroJitter01 := 0.25;
  Result.SnareLayback01 := 0.25;
  Result.HatSubdiv16th01 := 0.15;
  Result.DrumDynContrast01 := 0.50;
  Result.HasBandTimbres := False;
  Result.LowBand := DefaultTimbreVector;
  Result.MidBand := DefaultTimbreVector;
  Result.HighBand := DefaultTimbreVector;
  Result.PercBand := DefaultTimbreVector;
  Result.PercAux := DefaultPercussionAuxSignature;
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
  Check01(AProfile.TripletFeel01, 'TripletFeel01');
  Check01(AProfile.Syncopation01, 'Syncopation01');
  Check01(AProfile.GallopFeel01, 'GallopFeel01');
  Check01(AProfile.RhythmicRest01, 'RhythmicRest01');
  Check01(AProfile.MeterConfidence01, 'MeterConfidence01');
  if not (AProfile.MeterNumerator in [2, 3, 4, 5, 6, 7]) then
    raise EAudio.Create('MeterNumerator must be 2, 3, 4, 5, 6, or 7');
  Check01(AProfile.LowWidth01, 'LowWidth01');
  Check01(AProfile.MidStereoWidth01, 'MidStereoWidth01');
  Check01(AProfile.HighAirWidth01, 'HighAirWidth01');
  Check01(AProfile.MidSpaceTail01, 'MidSpaceTail01');
  Check01(AProfile.KeyDownBloom01, 'KeyDownBloom01');
  Check01(AProfile.EchoStrength01, 'EchoStrength01');
  Check01(AProfile.ModulationDepth01, 'ModulationDepth01');
  Check01(AProfile.SidechainPump01, 'SidechainPump01');
  Check01(AProfile.DrumMicroJitter01, 'DrumMicroJitter01');
  Check01(AProfile.SnareLayback01, 'SnareLayback01');
  Check01(AProfile.HatSubdiv16th01, 'HatSubdiv16th01');
  Check01(AProfile.DrumDynContrast01, 'DrumDynContrast01');
  RequireFinite(AProfile.EchoDelayBeatRatio, 'EchoDelayBeatRatio');
  if (Abs(AProfile.EchoDelayBeatRatio - 0.50) > 1E-6) and
     (Abs(AProfile.EchoDelayBeatRatio - 0.75) > 1E-6) and
     (Abs(AProfile.EchoDelayBeatRatio - 1.00) > 1E-6) and
     (Abs(AProfile.EchoDelayBeatRatio - 1.50) > 1E-6) then
    raise EAudio.Create('EchoDelayBeatRatio must be 0.50, 0.75, 1.00, or 1.50');
  if not (AProfile.PulseSubdivision in [1, 2, 3, 4, 6]) then
    raise EAudio.Create('PulseSubdivision must be 1, 2, 3, 4, or 6');
  if not (AProfile.TimbreFamily in [Low(TAcousticTimbreFamily)..High(TAcousticTimbreFamily)]) then
    raise EAudio.Create('Unsupported acoustic timbre family');
  RequireFinite(AProfile.SpectralCentroidHz, 'SpectralCentroidHz');
  RequireFinite(AProfile.Rolloff85Hz, 'Rolloff85Hz');
  RequireFinite(AProfile.EighthCoherence, 'EighthCoherence');
  RequireFinite(AProfile.SixteenthCoherence, 'SixteenthCoherence');
  RequireFinite(AProfile.BassEighthCoherence, 'BassEighthCoherence');
  RequireFinite(AProfile.TripletCoherence, 'TripletCoherence');
  RequireFinite(AProfile.SextupletCoherence, 'SextupletCoherence');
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

{ Mean-removed normalized autocorrelation on ASeries[AStart .. AStart+ALen-1]
  at integer lag ALag. Returns 0.0 on insufficient length or near-zero variance. }
function WindowedAutocorr(const ASeries: array of Double;
  const AStart, ALen, ALag: Integer): Double;
var
  K, LN: Integer;
  LMean, LVar, LSum, LD: Double;
begin
  if (ALen < 8) or (ALag < 1) or (ALag >= ALen - 3) then Exit(0.0);
  LMean := 0.0;
  for K := 0 to ALen - 1 do
    LMean := LMean + ASeries[AStart + K];
  LMean := LMean / ALen;
  LVar := 0.0;
  for K := 0 to ALen - 1 do
  begin
    LD := ASeries[AStart + K] - LMean;
    LVar := LVar + LD * LD;
  end;
  LVar := LVar / ALen;
  if LVar <= 1E-12 then Exit(0.0);
  LN := ALen - ALag;
  LSum := 0.0;
  for K := 0 to LN - 1 do
    LSum := LSum + (ASeries[AStart + K] - LMean) * (ASeries[AStart + K + ALag] - LMean);
  Result := LSum / (LN * LVar);
end;

{ Computes 10 ms positive log-compressed onset flux Max(0, LogEnv[k] - LogEnv[k-1]).
  Produces crisp impulse peaks at both note attacks and tempo-synced echo repeats
  without slow phrase-fade plateaus or negative periodic envelope troughs. }
procedure BuildPositiveLogFlux(const AEnv: array of Double; const ALen: Integer;
  var AOut: array of Double);
var
  K: Integer;
  LLogV, LPrev: Double;
begin
  if ALen <= 0 then Exit;
  LPrev := Ln(1.0 + 35.0 * Max(0.0, AEnv[0]));
  AOut[0] := 0.0;
  for K := 1 to ALen - 1 do
  begin
    LLogV := Ln(1.0 + 35.0 * Max(0.0, AEnv[K]));
    AOut[K] := Max(0.0, LLogV - LPrev);
    LPrev := LLogV;
  end;
end;

{ Maps any echo beat ratio to the nearest supported musical tap bucket (0.50, 0.75,
  1.00, 1.50). Defaults to 0.75 on non-finite or non-positive input. }
function NearestEchoBeatRatioIndex(const ARatio: Double): Integer;
const
  CBuckets: array[0..3] of Double = (0.50, 0.75, 1.00, 1.50);
var
  K: Integer;
  LBestD, LD: Double;
begin
  if IsNan(ARatio) or IsInfinite(ARatio) or (ARatio <= 0.0) then Exit(1);
  Result := 1;
  LBestD := Abs(ARatio - CBuckets[1]);
  for K := 0 to 3 do
  begin
    LD := Abs(ARatio - CBuckets[K]);
    if LD < LBestD then
    begin
      LBestD := LD;
      Result := K;
    end;
  end;
end;

function MeasureAcousticProfile(const AClip: TAudioClip;
  const ATempoMicroseconds: Integer;
  const AProgress: TWorkProgressCallback): TAcousticProfile;
begin
  Result := MeasureAcousticProfileSeparated(AClip, nil, nil, ATempoMicroseconds, AProgress);
end;

function ResolveHarmonicTempoFold(const AClip, AHarmonic, APercussive: TAudioClip;
  var ATempoMicroseconds: Integer; var AProfile: TAcousticProfile;
  const AProgress: TWorkProgressCallback): Boolean;
var
  LBpm: Double;
  LAltTempoUs: Integer;
  LAltProfile: TAcousticProfile;
begin
  Result := False;
  if (AClip = nil) or (not AProfile.Valid) or (ATempoMicroseconds < 250000) or
     (ATempoMicroseconds > 1500000) then
    Exit;
  LBpm := 60000000.0 / ATempoMicroseconds;

  { 1. 2:1 double-time octave fold for slow drumless acoustic recordings }
  if (LBpm > 122.0) and (AProfile.DrumPresence01 < 0.15) and (AProfile.SubBeatDrive01 < 0.15) then
  begin
    LAltTempoUs := Min(1500000, Round(ATempoMicroseconds * 2.0));
    AProfile := MeasureAcousticProfileSeparated(AClip, AHarmonic, APercussive, LAltTempoUs, AProgress);
    ATempoMicroseconds := LAltTempoUs;
    Exit(True);
  end;

  { 1B. Guarded 2:1 half-time octave fold for slow spacious live grooves (e.g. 60..75 BPM
        blues/psych jams that locked onto double-time 120..150 BPM): requires near-zero
        SubBeatDrive & BassPulse, spacious mid tail, low punch, and strict verification
        that halving the tempo sharpens backbeat or sub-beat phrasing while keeping
        kick downbeat lock tight. Never triggers on driving rock/metal/EDM. }
  if (LBpm >= 115.0) and (LBpm <= 160.0) and
     (AProfile.SubBeatDrive01 < 0.10) and (AProfile.BassPulse01 < 0.10) and
     (AProfile.MidSpaceTail01 >= 0.60) and (AProfile.Punch01 < 0.35) then
  begin
    LAltTempoUs := Min(1500000, Round(ATempoMicroseconds * 2.0));
    if (60000000.0 / LAltTempoUs) >= 54.0 then
    begin
      LAltProfile := MeasureAcousticProfileSeparated(AClip, AHarmonic, APercussive, LAltTempoUs, AProgress);
      if LAltProfile.Valid and LAltProfile.HasBeatPhase and
         (LAltProfile.BandBeatPhase[0, 0] >= 0.80) and
         ((LAltProfile.BandBeatPhase[1, 6] >= AProfile.BandBeatPhase[1, 6] * 1.10) or
          (LAltProfile.TripletFeel01 >= AProfile.TripletFeel01 + 0.10) or
          (LAltProfile.SixteenthCoherence > AProfile.SixteenthCoherence * 1.15) or
          (LAltProfile.Syncopation01 >= AProfile.Syncopation01 + 0.08)) then
      begin
        ATempoMicroseconds := LAltTempoUs;
        AProfile := LAltProfile;
        Exit(True);
      end;
    end;
  end;

  { 1C. Universal 2:1 high-BPM double-time un-aliasing (>=148 BPM):
        When a driving 74..108 BPM 16th-note groove aliases onto 148..215 BPM,
        its real 16th-note drive appears as 8th-note coherence while
        SixteenthCoherence collapses near zero. Probe half-tempo (2x period):
        if halving sharply restores true 16th-note coherence (>= 2.5x and >= 3.2)
        while preserving locked kick downbeat (BandBeatPhase[0,0] >= 0.78),
        fold back to the true half-tempo! Never fires on genuine high-BPM
        tracks with real 16ths (e.g. DnB/thrash where SixteenthCoherence >= 2.2). }
  if (LBpm >= 148.0) and (LBpm <= 215.0) and
     ((AProfile.SixteenthCoherence < 2.2) or
      (AProfile.EighthCoherence >= Max(3.5, AProfile.SixteenthCoherence * 4.0))) then
  begin
    LAltTempoUs := Min(1500000, Round(ATempoMicroseconds * 2.0));
    if (60000000.0 / LAltTempoUs) >= 68.0 then
    begin
      LAltProfile := MeasureAcousticProfileSeparated(AClip, AHarmonic, APercussive, LAltTempoUs, AProgress);
      if LAltProfile.Valid and LAltProfile.HasBeatPhase and
         (LAltProfile.BandBeatPhase[0, 0] >= 0.78) and
         (((LAltProfile.SixteenthCoherence >= Max(3.2, AProfile.SixteenthCoherence * 2.5)) and
           (AProfile.EighthCoherence >= 2.2)) or
          (LAltProfile.BandBeatPhase[1, 6] >= AProfile.BandBeatPhase[1, 6] * 1.18)) then
      begin
        ATempoMicroseconds := LAltTempoUs;
        AProfile := LAltProfile;
        Exit(True);
      end;
    end;
  end;

  { 2. 4:3 straight-16th un-aliasing: a straight 4/4 track at T_true BPM with
       16th notes (4 * T_true pulses/min) can lock onto 4/3 * T_true (e.g. 120 BPM
       for a 90 BPM track) where 3 * (4/3 * T_true) = 4 * T_true. By Z/3Z modular
       arithmetic, the true 4/4 kicks drift uniformly across all three triplet slots
       (0, 4, 8) (Low[4] >= 0.65 and Low[8] >= 0.65). Unfolding by 3/4 collapses
       all kicks sharply onto bin 0 and restores true 16th-note straight feel. }
  if (LBpm >= 96.0) and (AProfile.PulseSubdivision in [3, 6]) and
     (AProfile.TripletFeel01 >= 0.70) and AProfile.HasBeatPhase and
     (AProfile.BandBeatPhase[0, 4] >= 0.65) and (AProfile.BandBeatPhase[0, 8] >= 0.65) then
  begin
    LAltTempoUs := Min(1500000, Round(ATempoMicroseconds * 4.0 / 3.0));
    LAltProfile := MeasureAcousticProfileSeparated(AClip, AHarmonic, APercussive, LAltTempoUs, AProgress);
    if LAltProfile.Valid and (LAltProfile.TripletFeel01 <= 0.25) and
       (LAltProfile.PulseSubdivision in [2, 4]) and
       (LAltProfile.SixteenthCoherence >= Max(8.0, AProfile.TripletCoherence * 0.75)) and
       LAltProfile.HasBeatPhase and
       (Max(LAltProfile.BandBeatPhase[0, 4], LAltProfile.BandBeatPhase[0, 8]) <=
        Min(AProfile.BandBeatPhase[0, 4], AProfile.BandBeatPhase[0, 8]) * 0.60) then
    begin
      ATempoMicroseconds := LAltTempoUs;
      AProfile := LAltProfile;
      Exit(True);
    end;
  end;

  { 3. 3:2 compound-triplet disambiguation: a compound 12/8 or triplet groove at
       T BPM (84..124 BPM, 3*T subdivisions/min) frequently causes autocorrelation
       to lock onto 1.5*T (126..186 BPM, where 2*(1.5T) = 3T). By the Z/3Z kick
       theorem, folding a genuine straight 2/4 or 4/4 groove at 1.5*T by 2/3 smears
       kicks equally across all three triplet bins (0, 4, 8), whereas a true triplet
       groove concentrates kicks on bin 0 (Low[4] <= 0.62 and Low[8] <= 0.62) while
       exhibiting unmistakable triplet feel, 3x coherence dominance, and mid/all
       triplet peaks exceeding the straight-8th midpoint bin 6. }
  if (LBpm >= 126.0) and (LBpm <= 186.0) and
     (AProfile.TripletFeel01 < 0.30) and
     (AProfile.PulseSubdivision <> 4) and
     (((AProfile.MeterNumerator in [3, 6]) and (AProfile.MeterConfidence01 >= 0.35)) or
      ((AProfile.SixteenthCoherence < 4.5) and
       (AProfile.MeterNumerator = 4) and (AProfile.MeterConfidence01 < 0.20))) then
  begin
    LAltTempoUs := Min(1500000, Round(ATempoMicroseconds * 1.5));
    LAltProfile := MeasureAcousticProfileSeparated(AClip, AHarmonic, APercussive, LAltTempoUs, AProgress);
    if LAltProfile.Valid and
       (LAltProfile.PulseSubdivision = 3) and
       (LAltProfile.TripletFeel01 >= 0.58) and
       (LAltProfile.TripletCoherence >= Max(1.25, AProfile.EighthCoherence * 0.85)) and
       (LAltProfile.TripletCoherence > LAltProfile.EighthCoherence * 1.40) and
       LAltProfile.HasBeatPhase and
       (LAltProfile.BandBeatPhase[0, 0] >= 0.85) and
       (Max(LAltProfile.BandBeatPhase[0, 4], LAltProfile.BandBeatPhase[0, 8]) <= 0.62) and
       ((Max(LAltProfile.BeatPhaseProfile[4], Max(LAltProfile.BeatPhaseProfile[7], LAltProfile.BeatPhaseProfile[8])) >
         LAltProfile.BeatPhaseProfile[6] * 1.04) or
        (Max(LAltProfile.BandBeatPhase[1, 4], Max(LAltProfile.BandBeatPhase[1, 7], LAltProfile.BandBeatPhase[1, 8])) >
         LAltProfile.BandBeatPhase[1, 6] * 1.15)) then
    begin
      ATempoMicroseconds := LAltTempoUs;
      AProfile := LAltProfile;
      Exit(True);
    end;
  end;
end;

function AcousticProfileToMixContext(const AProfile: TAcousticProfile): TFullMixAcousticContext;
begin
  Result := DefaultFullMixAcousticContext;
  if not AProfile.Valid then Exit;
  Result.Valid := True;
  Result.Grit01 := AProfile.Grit01;
  Result.GuitarFuzz01 := AProfile.GuitarFuzz01;
  Result.HarmonicPurity01 := AProfile.HarmonicPurity01;
  Result.AttackSoftness01 := AProfile.AttackSoftness01;
  Result.Pluckiness01 := AProfile.Pluckiness01;
  Result.SpaceTail01 := AProfile.SpaceTail01;
  Result.DynamicRange01 := AProfile.DynamicRange01;
  Result.SubWeight01 := AProfile.SubWeight01;
  Result.Brightness01 := AProfile.Brightness01;
  Result.DrumPresence01 := AProfile.DrumPresence01;
  Result.CymbalWash01 := AProfile.CymbalWash01;
  Result.SubBeatDrive01 := AProfile.SubBeatDrive01;
end;

procedure PopulateProfileBandTimbres(const AClip, AHarmonic, APercussive: TAudioClip;
  var AProfile: TAcousticProfile);
var
  LHarmSrc, LPercSrc: TAudioClip;
  LMono: TFourierValues;

  procedure ReadWindow(const ASource: TAudioClip);
  var
    I, Count: Integer;
  begin
    { Bound time and keep the recording clock. Both fingerprint routines
      already cap the number of FFT windows. Skipping individual samples
      folds treble into lower bands and can drop the rate below 8 kHz. }
    Count := Min(ASource.FrameCount, ASource.SampleRate * 6);
    SetLength(LMono, Count);
    if ASource.Channels = 1 then
      for I := 0 to Count - 1 do LMono[I] := ASource.SampleAt(I, 0)
    else
      for I := 0 to Count - 1 do
        LMono[I] := 0.5 * (ASource.SampleAt(I, 0) + ASource.SampleAt(I, 1));
  end;

begin
  LHarmSrc := AHarmonic;
  if (LHarmSrc = nil) or (LHarmSrc.FrameCount < 1024) then LHarmSrc := AClip;
  LPercSrc := APercussive;
  if (LPercSrc = nil) or (LPercSrc.FrameCount < 1024) then LPercSrc := AClip;
  if LHarmSrc <> nil then
  begin
    ReadWindow(LHarmSrc);
    AProfile.LowBand := ExtractTimbreVectorFromMono(LMono, LHarmSrc.SampleRate, 38.0, 900.0);
    AProfile.MidBand := ExtractTimbreVectorFromMono(LMono, LHarmSrc.SampleRate, 185.0, 4200.0);
    AProfile.HighBand := ExtractTimbreVectorFromMono(LMono, LHarmSrc.SampleRate, 420.0, 8800.0);
  end;
  if LPercSrc <> nil then
  begin
    if LPercSrc <> LHarmSrc then ReadWindow(LPercSrc);
    AProfile.PercBand := ExtractTimbreVectorFromMono(LMono, LPercSrc.SampleRate, 38.0, 9500.0);
    AProfile.PercAux := ExtractPercussionAuxFromMono(LMono, LPercSrc.SampleRate);
  end;
  AProfile.HasBandTimbres := AProfile.LowBand.Valid or AProfile.MidBand.Valid or
    AProfile.HighBand.Valid or AProfile.PercBand.Valid;
end;

procedure PopulateBlendedBandTimbres(const AProfiles: TAcousticProfiles;
  const AWeights: array of Double; var AResult: TAcousticProfile);
var
  LLowArr, LMidArr, LHighArr, LPercArr: array of TTimbreVector;
  LAuxArr: array of TPercussionAuxSignature;
  LWArr: array of Double;
  I, LBandCnt: Integer;
  LW: Double;
begin
  LBandCnt := 0;
  SetLength(LLowArr, Length(AProfiles));
  SetLength(LMidArr, Length(AProfiles));
  SetLength(LHighArr, Length(AProfiles));
  SetLength(LPercArr, Length(AProfiles));
  SetLength(LAuxArr, Length(AProfiles));
  SetLength(LWArr, Length(AProfiles));
  for I := 0 to High(AProfiles) do
  begin
    if (not AProfiles[I].Valid) or (not AProfiles[I].HasBandTimbres) then Continue;
    if I <= High(AWeights) then LW := AWeights[I] else LW := 1.0;
    if LW <= 0.0 then Continue;
    LLowArr[LBandCnt] := AProfiles[I].LowBand;
    LMidArr[LBandCnt] := AProfiles[I].MidBand;
    LHighArr[LBandCnt] := AProfiles[I].HighBand;
    LPercArr[LBandCnt] := AProfiles[I].PercBand;
    LAuxArr[LBandCnt] := AProfiles[I].PercAux;
    LWArr[LBandCnt] := LW;
    Inc(LBandCnt);
  end;
  if LBandCnt > 0 then
  begin
    SetLength(LLowArr, LBandCnt);
    SetLength(LMidArr, LBandCnt);
    SetLength(LHighArr, LBandCnt);
    SetLength(LPercArr, LBandCnt);
    SetLength(LAuxArr, LBandCnt);
    SetLength(LWArr, LBandCnt);
    AResult.LowBand := BlendTimbreVectors(LLowArr, LWArr);
    AResult.MidBand := BlendTimbreVectors(LMidArr, LWArr);
    AResult.HighBand := BlendTimbreVectors(LHighArr, LWArr);
    AResult.PercBand := BlendTimbreVectors(LPercArr, LWArr);
    AResult.PercAux := BlendPercussionAuxSignatures(LAuxArr, LWArr);
    AResult.HasBandTimbres := AResult.LowBand.Valid or AResult.MidBand.Valid or
      AResult.HighBand.Valid or AResult.PercBand.Valid;
  end;
end;

function MeasureAcousticProfileSeparated(const AClip, AHarmonic, APercussive: TAudioClip;
  const ATempoMicroseconds: Integer;
  const AProgress: TWorkProgressCallback): TAcousticProfile;
const
  CEchoRatios: array[0..3] of Double = (0.50, 0.75, 1.00, 1.50);
var
  LSr, LCh, LFrames, LWin, LHop, LHalf, LNumHops: Integer;
  LHann: array of Double;
  LRe, LIm, LPrevMag: TFourierValues;
  LAvgSpecMag: array of Double;
  LBassEnv, LMidEnv, LMidFlux, LFullFlux, LFullRms, LHighEnv, LHighFlux: array of Double;
  LFlatnessVals, LActiveMidEnv, LActiveFlux, LActiveMidFlux, LActiveHighEnv, LActiveHighFlux, LActiveRms, LCrestVals: array of Double;
  { 10 ms stereo M/S band-isolated FX analysis buffers }
  LFxHop, LFxHops, LFxH, LFxCnt, LFxPeakCnt, LFxActCnt, LFxWarmup, K, LLagC, LLagProbe, LLagOffLo, LLagOffHi: Integer;
  LFxHopSec, LFxRateHz, LA180, LA250, LA2500, LA3500, LM180a, LM180b, LM250, LM2500, LM3500, LS250, LS2500, LS3500: Double;
  LMLow, LMMid, LMHigh, LSLow, LSMid, LSHigh, LMEcho, LSEcho: Double;
  LELowM, LELowS, LEMidM, LEMidS, LEHighM, LEHighS, LELow180M, LEEchoM, LEEchoS: Double;
  LHopLowM, LHopMidM, LHopMidS, LHopEchoM, LHopEchoS: Double;
  LFxMidM, LFxMidS, LFxMidTot, LFxSideRatio, LFxMidFlux: array of Double;
  LFxEchoM, LFxEchoS, LFxLowM, LEchoMFlx, LEchoSFlx, LLowFlx: array of Double;
  LFxActiveMid, LFxActiveFlux: array of Double;
  LPrevLogFxMid, LFxLogMid, LFxMidP20, LFxMidP85, LFxFluxP90: Double;
  LOnM, LOnS, LOnTot, LTlM, LTlS, LTlTot, LOnSR, LTlSR: Double;
  LFxTailSum, LFxBloomSum, LMidTailRet, LMidFloor, LRawKeyBloom: Double;
  LBloomTailSide, LBloomWidthSwell, LBloomSustain: Double;
  LLowDom, LKickLeak, LFxBeatHops, LRMid, LRSide, LRLow, LRBaseM, LRBaseS, LMidEcho, LSideEcho, LMidClean: Double;
  LTapScore, LBestTapScore, LBestTapRatio, LMidPresence: Double;
  LAModFast, LAModSlow, LSRFast, LSRSlow, LAmpFast, LAmpSlow, LDiff: Double;
  LSRModSum, LSRModSq, LAmpModSum, LAmpModSq, LSRModRms, LAmpModRms: Double;
  LModCnt: Integer;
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
  LCoh3Mid, LCoh3Env, LCoh3Bass, LCoh6Mid: Double;
  LTriE, LDupE, LOnBeatE, LOffAllE, LEx6, LEx18, LEx8, LEx16, LEx12, LEx4, LEx20: Double;
  LPhaseTriRatio, LCohTriRatio, LMidOffShift, LRestLowCnt, LRestSpanCnt: Double;
  LFirstActHop, LLastActHop, LRestH, LP12Idx, LNumBeats, LBeatI, LMeterLag: Integer;
  LPhaseMax, LBandMax, LRestMidP85: Double;
  LFxMidSorted: array of Double;
  LChunkBins, LChunkKick, LChunkSnare, LChunkHat, LChunkW: array[0..23] of Double;
  LChunkStart, LChunkEnd, LChunkLen, LChunkPeak, LChunkKickPeak, LChunkAnchor: Integer;
  LChunkPeakV, LChunkMean, LChunkKickV, LChunkKickMean: Double;
  LAlignedAll, LAlignedKick, LAlignedSnare, LAlignedHat: array[0..23] of Double;
  LAlignedChunks: Integer;
  LBeatAcc, LBeatAccAll, LBeatAccLow: array of Double;
  LBeatAccMean, LBeatAccVar, LAccNum, LAccDen, LMeanBeatAll, LMeanBeatLow: Double;
  LPllPos, LPllPeakV, LPllCandV: Double;
  LPllBestOff, LPllRad: Integer;
  LMeterCorr: array[2..8] of Double;
  LSubBeatScore, LBassPulseScore: Double;
  LBrightNorm, LRolloffNorm, LCentroidNorm: Double;
  LGritFlat, LGritDens, LGritComp, LRawGrit, LRawPurity: Double;
  LMidWall, LSubPenalty, LDrivePenalty, LGritTerm, LBrightPresence, LGtrWall: Double;
  LHeadroomCrest, LCleanSpatialWash: Double;
  LCymFloor, LCymPres, LHighPerc, LPercDrive, LBassTrans, LPurityDamp, LSharpness: Double;
  LPunchFlux, LPunchCrest: Double;
  LSpaceFloor, LSpaceTail, LSpaceWidth: Double;
  LSwingBins, LSwingBinW: array[0..23] of Double;
  LKickBins, LSnareBins, LHatBins: array[0..23] of Double;
  LKickFine, LSnareFine, LFineBinW: array[0..95] of Double;
  LSwFluxSeries: array of Double;
  LSwBandLinSeries: array[0..2] of array of Double;
  LSwOnsetSeries: array of Double;
  LSwBandOnset: array[0..2] of array of Double;
  LSwPrefAll, LSwPrefB0, LSwPrefB1, LSwPrefB2: array of Double;
  LLocL, LLocR, LLocN: Integer;
  LRestP20, LRestModDepth: Double;
  LPercPeakVals: array of Double;
  LSwA220, LSwA420, LSwA3400, LSwA4800, LSwLp220, LSwLp420, LSwLp3400, LSwLp4800: Double;
  LSwKickE, LSwSnareE, LSwHatE, LSwKickS, LSwSnareS, LSwHatS: Double;
  LSwPrevKick, LSwPrevSnare, LSwPrevHat, LSwKickLog, LSwSnareLog, LSwHatLog: Double;
  LSwKickRms, LSwSnareRms, LSwHatRms, LSwPrevKickRms, LSwPrevSnareRms, LSwPrevHatRms: Double;
  LSwKickLinFlux, LSwSnareLinFlux, LSwHatLinFlux: Double;
  LSwKickFlux, LSwSnareFlux, LSwHatFlux: Double;
  LKickMean, LKickPeakV, LSnareMean, LSnarePeakV, LHatMean: Double;
  LKickCent, LSnareCent, LDeltBins, LLagMs, LHatOnE, LHat16E: Double;
  LHatTrough, LHatFloor, LHat16Avg, LHat16Mod: Double;
  LSwBeatMs, LPercFloor, LPercP35, LPercP95, LJitterSqSum, LPeakBinF, LOffBinF, LDistBins, LDist0, LDist1: Double;
  LBandDynSum, LBandFloor, LMidSubFloor, LMidOffSum, LMidOnSum, LMidOffRatio, LMidTriPeak: Double;
  LBandDynCnt, LBandIdx: Integer;
  LKickPeakBin, LSnarePeakBin, LPercPeakCnt, LJitterCnt, LFine0, LFine1: Integer;
  LFinePos, LFineFrac: Double;
  LBeatHops, LPhasePos, LPhaseFrac, LPeakVal, LMeanBin, LOffPeakVal, LOffSum, LOffW, LEx: Double;
  LSwRateHz, LSwE, LSwLogE, LSwPrevLogE, LSwFlux, LBin12, LPeakW, LPeakOffSum, LPeakSubOff: Double;
  LBin0, LBin1, LPeakBin, LOffPeak, LAligned, LSwHop, LSwHops, LSwBase: Integer;
  LGrooveClip: TAudioClip;
  LGrSr, LGrCh, LGrFrames: Integer;
  LPercCheckSq, LMixCheckRms, LPercCheckRms: Double;
  LPumpSum, LPumpAtKick, LPumpAfter: Double;
  LPumpCnt: Integer;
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

  { 1. Unified stereo M/S band-split (<250 Hz, 250-2500 Hz, >2500 Hz, 250-3500 Hz)
       + global RMS + 10 ms M/S envelope pass (single O(N) traversal). }
  LFxHop := Max(64, LSr div 100);
  LFxHops := LFrames div LFxHop;
  LFxHopSec := LFxHop / LSr;
  LFxRateHz := LSr / LFxHop;
  SetLength(LFxMidM, LFxHops);
  SetLength(LFxMidS, LFxHops);
  SetLength(LFxMidTot, LFxHops);
  SetLength(LFxSideRatio, LFxHops);
  SetLength(LFxMidFlux, LFxHops);
  SetLength(LFxEchoM, LFxHops);
  SetLength(LFxEchoS, LFxHops);
  SetLength(LFxLowM, LFxHops);

  LA180 := 1.0 - Exp(-2.0 * Pi * Min(180.0, LSr * 0.44) / LSr);
  LA250 := 1.0 - Exp(-2.0 * Pi * Min(250.0, LSr * 0.44) / LSr);
  LA2500 := 1.0 - Exp(-2.0 * Pi * Min(2500.0, LSr * 0.44) / LSr);
  LA3500 := 1.0 - Exp(-2.0 * Pi * Min(3500.0, LSr * 0.44) / LSr);
  LM180a := 0.0; LM180b := 0.0;
  LM250 := 0.0; LM2500 := 0.0; LM3500 := 0.0;
  LS250 := 0.0; LS2500 := 0.0; LS3500 := 0.0;
  LELowM := 0.0; LELowS := 0.0;
  LEMidM := 0.0; LEMidS := 0.0;
  LEHighM := 0.0; LEHighS := 0.0;
  LELow180M := 0.0; LEEchoM := 0.0; LEEchoS := 0.0;
  LMidEnergy := 0.0;
  LSideEnergy := 0.0;
  LTotalSq := 0.0;
  LTotalAbsPeak := 0.0;

  LFxH := 0;
  LFxCnt := 0;
  LHopLowM := 0.0; LHopMidM := 0.0; LHopMidS := 0.0;
  LHopEchoM := 0.0; LHopEchoS := 0.0;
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
    begin
      LMidS := LLeft;
      LSideS := 0.0;
      LMono := LLeft;
    end;
    LTotalSq := LTotalSq + LMono * LMono;
    if Abs(LMono) > LTotalAbsPeak then LTotalAbsPeak := Abs(LMono);

    LM180a := LM180a + LA180 * (LMidS - LM180a);
    LM180b := LM180b + LA180 * (LM180a - LM180b);
    LM250 := LM250 + LA250 * (LMidS - LM250);
    LM2500 := LM2500 + LA2500 * (LMidS - LM2500);
    LM3500 := LM3500 + LA3500 * (LMidS - LM3500);
    LMLow := LM250;
    LMMid := LM2500 - LM250;
    LMHigh := LMidS - LM2500;
    LMEcho := LM3500 - LM250;
    LELowM := LELowM + LMLow * LMLow;
    LEMidM := LEMidM + LMMid * LMMid;
    LEHighM := LEHighM + LMHigh * LMHigh;
    LELow180M := LELow180M + LM180b * LM180b;
    LEEchoM := LEEchoM + LMEcho * LMEcho;

    if LCh = 2 then
    begin
      LS250 := LS250 + LA250 * (LSideS - LS250);
      LS2500 := LS2500 + LA2500 * (LSideS - LS2500);
      LS3500 := LS3500 + LA3500 * (LSideS - LS3500);
      LSLow := LS250;
      LSMid := LS2500 - LS250;
      LSHigh := LSideS - LS2500;
      LSEcho := LS3500 - LS250;
      LELowS := LELowS + LSLow * LSLow;
      LEMidS := LEMidS + LSMid * LSMid;
      LEHighS := LEHighS + LSHigh * LSHigh;
      LEEchoS := LEEchoS + LSEcho * LSEcho;
    end
    else
    begin
      LSMid := 0.0;
      LSEcho := 0.0;
    end;

    if LFxH < LFxHops then
    begin
      LHopLowM := LHopLowM + LM180b * LM180b;
      LHopMidM := LHopMidM + LMMid * LMMid;
      LHopMidS := LHopMidS + LSMid * LSMid;
      LHopEchoM := LHopEchoM + LMEcho * LMEcho;
      LHopEchoS := LHopEchoS + LSEcho * LSEcho;
      Inc(LFxCnt);
      if LFxCnt = LFxHop then
      begin
        LFxLowM[LFxH] := Sqrt(LHopLowM / LFxHop);
        LFxMidM[LFxH] := Sqrt(LHopMidM / LFxHop);
        LFxMidS[LFxH] := Sqrt(LHopMidS / LFxHop);
        LFxEchoM[LFxH] := Sqrt(LHopEchoM / LFxHop);
        LFxEchoS[LFxH] := Sqrt(LHopEchoS / LFxHop);
        LFxMidTot[LFxH] := Sqrt((LHopMidM + LHopMidS) / LFxHop);
        if (LCh = 2) and (LHopMidM + LHopMidS > 1E-12) then
          LFxSideRatio[LFxH] := Sqrt(LHopMidS / (LHopMidM + LHopMidS))
        else
          LFxSideRatio[LFxH] := 0.0;
        Inc(LFxH);
        LFxCnt := 0;
        LHopLowM := 0.0; LHopMidM := 0.0; LHopMidS := 0.0;
        LHopEchoM := 0.0; LHopEchoS := 0.0;
      end;
    end;
  end;
  if (LTotalSq / LFrames) < 1E-10 then
    Exit; // Silence -> Valid remains False

  if LCh = 2 then
  begin
    LSideRatio := Sqrt(LSideEnergy / Max(1E-12, LMidEnergy + LSideEnergy));
    Result.StereoWidth01 := Clamp01(LSideRatio / 0.50);
    { Canonical stereo decorrelation width per band: Sqrt(2*S/(M+S)) = Sqrt(1 - r_LR),
      0.0 = mono, 1.0 = uncorrelated stereo reverb/chorus. Zero on negligible bands. }
    if LELowM + LELowS > LTotalSq * 1E-6 then
      Result.LowWidth01 := Clamp01(Sqrt(2.0 * LELowS / Max(1E-12, LELowM + LELowS)))
    else
      Result.LowWidth01 := 0.0;
    if LEMidM + LEMidS > LTotalSq * 1E-6 then
      Result.MidStereoWidth01 := Clamp01(Sqrt(2.0 * LEMidS / Max(1E-12, LEMidM + LEMidS)))
    else
      Result.MidStereoWidth01 := 0.0;
    if LEHighM + LEHighS > LTotalSq * 1E-6 then
      Result.HighAirWidth01 := Clamp01(Sqrt(2.0 * LEHighS / Max(1E-12, LEHighM + LEHighS)))
    else
      Result.HighAirWidth01 := 0.0;
  end
  else
  begin
    Result.StereoWidth01 := 0.50;
    Result.LowWidth01 := 0.0;
    Result.MidStereoWidth01 := 0.0;
    Result.HighAirWidth01 := 0.0;
  end;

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
  LRawPurity := Clamp01(1.0 - (LMedFlatness - 0.10) / 0.42);
  Result.HarmonicPurity01 := LRawPurity;

  { 6. Preliminary raw Grit: magnitude flatness + mid-high wall density (gated by purity)
       + crest compression. Final Grit01 is damped in Step 10 by universal clean spatial wash
       once MidSpaceTail01 & non-flatness guitar wall are computed. }
  LGritFlat := Clamp01((LMedFlatness - 0.26) / 0.36);
  LGritDens := Clamp01(((LMidRms + LHighMidRms) / LBandTotalRms - 0.24) / 0.34) *
               (1.0 - 0.72 * Clamp01((LRawPurity - 0.58) / 0.38));
  LGritComp := Clamp01((3.5 - LMedCrest) / 1.7);
  LRawGrit := Clamp01(0.45 * LGritFlat + 0.35 * LGritDens + 0.20 * LGritComp);
  Result.Grit01 := LRawGrit;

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

  { 8b. Band-isolated 250-2500 Hz MidSpaceTail01, post-key-down stereo KeyDownBloom01,
        tempo-aligned EchoStrength01 / EchoDelayBeatRatio, and 0.2-6.0 Hz ModulationDepth01 }
  LRawKeyBloom := 0.0;
  Result.MidSpaceTail01 := 0.0;
  Result.EchoStrength01 := 0.0;
  Result.EchoDelayBeatRatio := 0.75;
  Result.ModulationDepth01 := 0.0;
  Result.SidechainPump01 := 0.0;
  if LFxHops >= 8 then
  begin
    SetLength(LFxActiveMid, LFxHops);
    SetLength(LFxActiveFlux, LFxHops);
    LPrevLogFxMid := 0.0;
    LFxActCnt := 0;
    for H := 0 to LFxHops - 1 do
    begin
      LFxLogMid := Ln(1.0 + 35.0 * LFxMidTot[H]);
      if H = 0 then
        LFxMidFlux[0] := 0.0
      else
        LFxMidFlux[H] := Max(0.0, LFxLogMid - LPrevLogFxMid);
      LPrevLogFxMid := LFxLogMid;
      if LFxMidTot[H] > 0.0015 then
      begin
        LFxActiveMid[LFxActCnt] := LFxMidTot[H];
        LFxActiveFlux[LFxActCnt] := LFxMidFlux[H];
        Inc(LFxActCnt);
      end;
    end;

    if LFxActCnt >= 4 then
    begin
      SortDoubles(LFxActiveMid, LFxActCnt);
      SortDoubles(LFxActiveFlux, LFxActCnt);
      LFxMidP20 := PercentileSorted(LFxActiveMid, LFxActCnt, 0.20);
      LFxMidP85 := Max(1E-6, PercentileSorted(LFxActiveMid, LFxActCnt, 0.85));
      LFxFluxP90 := PercentileSorted(LFxActiveFlux, LFxActCnt, 0.90);

      LMidFloor := Clamp01((LFxMidP20 / LFxMidP85 - 0.16) / 0.56);
      LFxTailSum := 0.0;
      LFxBloomSum := 0.0;
      LFxPeakCnt := 0;
      if LFxHops >= 42 then
      begin
        H := 3;
        while H <= LFxHops - 38 do
        begin
          if (LFxMidFlux[H] >= Max(0.030, LFxFluxP90 * 0.50)) and
             (LFxMidFlux[H] >= LFxMidFlux[H - 1]) and (LFxMidFlux[H] >= LFxMidFlux[H + 1]) and
             (LFxMidTot[H] >= Max(0.003, LFxMidP20 * 0.75)) then
          begin
            LOnM := 0.0; LOnS := 0.0;
            for K := 0 to 6 do
            begin
              LOnM := LOnM + LFxMidM[H + K];
              LOnS := LOnS + LFxMidS[H + K];
            end;
            LOnM := LOnM / 7.0;
            LOnS := LOnS / 7.0;
            LOnTot := Sqrt(LOnM * LOnM + LOnS * LOnS);

            LTlM := 0.0; LTlS := 0.0;
            for K := 12 to 36 do
            begin
              LTlM := LTlM + LFxMidM[H + K];
              LTlS := LTlS + LFxMidS[H + K];
            end;
            LTlM := LTlM / 25.0;
            LTlS := LTlS / 25.0;
            LTlTot := Sqrt(LTlM * LTlM + LTlS * LTlS);

            if LOnTot > 1E-5 then
            begin
              LFxTailSum := LFxTailSum + Clamp01(LTlTot / LOnTot);
              if LCh = 2 then
              begin
                LOnSR := LOnS / LOnTot;
                LTlSR := LTlS / Max(1E-6, LTlTot);
                LBloomTailSide := Clamp01((LTlS / LOnTot - 0.14) / 0.34);
                LBloomWidthSwell := Clamp01((LTlSR - LOnSR + 0.01) / 0.11);
                LBloomSustain := Clamp01((LTlTot / LOnTot - 0.25) / 0.55);
                LFxBloomSum := LFxBloomSum + LBloomSustain *
                  (0.55 * LBloomTailSide + 0.45 * LBloomWidthSwell);
              end;
              Inc(LFxPeakCnt);
            end;
            Inc(H, 10); // 100 ms refractory period between distinct key-down attacks
          end
          else
            Inc(H);
        end;
      end;

      if LFxPeakCnt >= 2 then
      begin
        LMidTailRet := Clamp01(((LFxTailSum / LFxPeakCnt) - 0.28) / 0.54);
        LRawKeyBloom := Clamp01(LFxBloomSum / LFxPeakCnt);
      end
      else
      begin
        LMidTailRet := LMidFloor;
        LRawKeyBloom := 0.0;
      end;
      Result.MidSpaceTail01 := Clamp01(0.55 * LMidTailRet + 0.45 * LMidFloor);

      { Tempo-aligned mid-band (250-3500 Hz) + stereo-side positive log-flux echo
        autocorrelation across musical beat tap ratios (0.50, 0.75, 1.00, 1.50).
        Positive onset flux removes slow phrase fades and negative envelope troughs;
        2-pole <180 Hz low-band discounting weighted by sub/mid energy balance keeps
        raw kick loops from mimicking synth/lead echo repeats without cancelling
        mid-band synth echoes. }
      LMidPresence := Clamp01(((LMidRms + LHighMidRms) / LBandTotalRms - 0.06) / 0.16);
      if (LFxHops >= 48) and (LMidPresence > 0.02) then
      begin
        SetLength(LEchoMFlx, LFxHops);
        SetLength(LEchoSFlx, LFxHops);
        SetLength(LLowFlx, LFxHops);
        BuildPositiveLogFlux(LFxEchoM, LFxHops, LEchoMFlx);
        if LCh = 2 then
          BuildPositiveLogFlux(LFxEchoS, LFxHops, LEchoSFlx);
        BuildPositiveLogFlux(LFxLowM, LFxHops, LLowFlx);
        LLowDom := Clamp01((LELow180M / Max(1E-12, LELow180M + LEEchoM + LEEchoS)) / 0.55);

        LFxBeatHops := (ATempoMicroseconds / 1000000.0) / LFxHopSec;
        LBestTapScore := 0.0;
        LBestTapRatio := 0.75;
        for K := 0 to 3 do
        begin
          LLagC := Round(LFxBeatHops * CEchoRatios[K]);
          if (LLagC < 6) or (LLagC + 2 >= LFxHops div 2) then Continue;
          LRMid := -1.0;
          LRSide := -1.0;
          LRLow := 0.0;
          for LLagProbe := LLagC - 2 to LLagC + 2 do
          begin
            if (LLagProbe < 4) or (LLagProbe >= LFxHops - 4) then Continue;
            LRMid := Max(LRMid, WindowedAutocorr(LEchoMFlx, 0, LFxHops, LLagProbe));
            if LCh = 2 then
              LRSide := Max(LRSide, WindowedAutocorr(LEchoSFlx, 0, LFxHops, LLagProbe));
            LRLow := Max(LRLow, WindowedAutocorr(LLowFlx, 0, LFxHops, LLagProbe));
          end;
          if LRMid < 0.0 then LRMid := 0.0;
          if LRSide < 0.0 then LRSide := 0.0;

          LLagOffLo := Max(4, Round(LLagC * 0.84));
          LLagOffHi := Min(LFxHops - 5, Round(LLagC * 1.16));
          LRBaseM := 0.5 * (Max(0.0, WindowedAutocorr(LEchoMFlx, 0, LFxHops, LLagOffLo)) +
                            Max(0.0, WindowedAutocorr(LEchoMFlx, 0, LFxHops, LLagOffHi)));
          LMidEcho := 0.50 * LRMid + 0.50 * Max(0.0, LRMid - LRBaseM);

          if LCh = 2 then
          begin
            LRBaseS := 0.5 * (Max(0.0, WindowedAutocorr(LEchoSFlx, 0, LFxHops, LLagOffLo)) +
                              Max(0.0, WindowedAutocorr(LEchoSFlx, 0, LFxHops, LLagOffHi)));
            LSideEcho := 0.50 * LRSide + 0.50 * Max(0.0, LRSide - LRBaseS);
          end
          else
            LSideEcho := 0.0;

          LKickLeak := LRLow * LLowDom;
          LMidClean := Max(0.0, LMidEcho - 0.50 * LKickLeak) + 0.25 * Min(LMidEcho, LKickLeak);
          if (LCh = 2) and (LRMid > 0.04) then
            LTapScore := (0.72 * LMidClean + 0.28 * LSideEcho) * LMidPresence
          else if LCh = 2 then
            LTapScore := (0.72 * LMidClean + 0.12 * LSideEcho) * LMidPresence
          else
            LTapScore := LMidClean * LMidPresence;

          if LTapScore > LBestTapScore then
          begin
            LBestTapScore := LTapScore;
            LBestTapRatio := CEchoRatios[K];
          end;
        end;
        Result.EchoStrength01 := Clamp01((LBestTapScore - 0.03) / 0.35);
        if Result.EchoStrength01 >= 0.14 then
          Result.EchoDelayBeatRatio := LBestTapRatio
        else
          Result.EchoDelayBeatRatio := 0.75;
      end;

      { Slow 0.2-6.0 Hz LFO modulation depth of mid-band stereo side-ratio &
        log-amplitude envelope (isolates chorus, phaser, and tremolo movement). }
      if LFxHops >= 32 then
      begin
        LAModFast := 1.0 - Exp(-2.0 * Pi * Min(6.0, LFxRateHz * 0.42) / LFxRateHz);
        LAModSlow := 1.0 - Exp(-2.0 * Pi * 0.20 / LFxRateHz);
        LSRFast := LFxSideRatio[0];
        LSRSlow := LFxSideRatio[0];
        LAmpFast := Ln(1.0 + 35.0 * LFxMidTot[0]);
        LAmpSlow := LAmpFast;
        LFxWarmup := Min(25, LFxHops div 4);
        LSRModSum := 0.0; LSRModSq := 0.0;
        LAmpModSum := 0.0; LAmpModSq := 0.0;
        LModCnt := 0;
        for H := 0 to LFxHops - 1 do
        begin
          LSRFast := LSRFast + LAModFast * (LFxSideRatio[H] - LSRFast);
          LSRSlow := LSRSlow + LAModSlow * (LFxSideRatio[H] - LSRSlow);
          LFxLogMid := Ln(1.0 + 35.0 * LFxMidTot[H]);
          LAmpFast := LAmpFast + LAModFast * (LFxLogMid - LAmpFast);
          LAmpSlow := LAmpSlow + LAModSlow * (LFxLogMid - LAmpSlow);
          if (H >= LFxWarmup) and (LFxMidTot[H] > Max(0.0015, LFxMidP20 * 0.35)) then
          begin
            LDiff := LSRFast - LSRSlow;
            LSRModSum := LSRModSum + LDiff;
            LSRModSq := LSRModSq + LDiff * LDiff;
            LDiff := LAmpFast - LAmpSlow;
            LAmpModSum := LAmpModSum + LDiff;
            LAmpModSq := LAmpModSq + LDiff * LDiff;
            Inc(LModCnt);
          end;
        end;
        if LModCnt >= 8 then
        begin
          LSRModRms := Sqrt(Max(0.0, LSRModSq / LModCnt - Sqr(LSRModSum / LModCnt)));
          LAmpModRms := Sqrt(Max(0.0, LAmpModSq / LModCnt - Sqr(LAmpModSum / LModCnt)));
          if LCh = 2 then
            Result.ModulationDepth01 := Clamp01(
              0.65 * Clamp01((LSRModRms - 0.025) / 0.115) +
              0.35 * Clamp01((LAmpModRms - 0.08) / 0.36))
          else
            Result.ModulationDepth01 := Clamp01((LAmpModRms - 0.10) / 0.38) * 0.75;
        end;
      end;
    end;
  end;

  { 9. Sub-Beat Pulse & Arpeggio Modulation Coherence (2x=8th, 3x=triplet, 4x=16th, 6x=sextuplet) }
  LCoh2Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 2.0);
  LCoh3Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 3.0);
  LCoh3Env := SubdivisionCoherence(LMidEnv, LNumHops, LEnvRateHz, LBeatHz, 3.0);
  LCoh3Bass := SubdivisionCoherence(LBassEnv, LNumHops, LEnvRateHz, LBeatHz, 3.0);
  LCoh4Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 4.0);
  LCoh4Env := SubdivisionCoherence(LMidEnv, LNumHops, LEnvRateHz, LBeatHz, 4.0);
  LCoh6Mid := SubdivisionCoherence(LMidFlux, LNumHops, LEnvRateHz, LBeatHz, 6.0);
  LCoh2Bass := SubdivisionCoherence(LBassEnv, LNumHops, LEnvRateHz, LBeatHz, 2.0);

  Result.EighthCoherence := LCoh2Mid;
  Result.SixteenthCoherence := Max(LCoh4Mid, LCoh4Env * 0.85);
  Result.BassEighthCoherence := LCoh2Bass;
  Result.TripletCoherence := Max(Max(LCoh3Mid, LCoh3Env * 0.85), LCoh3Bass * 0.90);
  Result.SextupletCoherence := LCoh6Mid;

  { Scale length-invariant coherence SNR smoothly without early saturation }
  LSubBeatScore := Clamp01((Result.SixteenthCoherence - 2.5) / 36.0);
  LSubBeatScore := Max(LSubBeatScore, Clamp01((LCoh2Mid - 2.0) / 14.0) * 0.48);
  LSubBeatScore := Max(LSubBeatScore, Clamp01((Result.TripletCoherence - 2.4) / 22.0) * 0.62);
  LSubBeatScore := Max(LSubBeatScore, Clamp01((Result.SextupletCoherence - 3.5) / 24.0) * 0.78);
  Result.SubBeatDrive01 := Clamp01(LSubBeatScore);

  LBassPulseScore := Clamp01((Max(LCoh2Bass, LCoh3Bass * 0.92) - 2.0) / 30.0);
  Result.BassPulse01 := Clamp01(LBassPulseScore);

  if (Result.SixteenthCoherence >= 16.0) and (Result.SubBeatDrive01 >= 0.38) then
    Result.PulseSubdivision := 4
  else if (Result.EighthCoherence >= 2.2) or (Result.BassEighthCoherence >= 5.0) or
          (Result.BassPulse01 >= 0.25) then
    Result.PulseSubdivision := 2
  else
    Result.PulseSubdivision := 1;

  { 9b. Universal physical off-beat swing ratio (0.0 = straight 50/50, 1.0 = triplet 67/33)
        plus 5 ms band-split micro-groove metrics (DrumMicroJitter01, SnareLayback01,
        HatSubdiv16th01, DrumDynContrast01) in a single O(N) pass.
        When an HPSS APercussive clip is supplied with active percussive energy,
        run micro-groove & snare-layback on APercussive so dense guitars/pads cannot
        mask millisecond-scale drum transients. }
  Result.SwingRatio01 := 0.0;
  Result.DrumMicroJitter01 := 0.25;
  Result.SnareLayback01 := 0.25;
  Result.HatSubdiv16th01 := 0.15;
  Result.DrumDynContrast01 := 0.50;
  LGrooveClip := AClip;
  if (APercussive <> nil) and (APercussive.SampleRate >= 8000) and
     (APercussive.FrameCount >= APercussive.SampleRate div 2) then
  begin
    LPercCheckSq := 0.0;
    for I := 0 to APercussive.FrameCount - 1 do
      LPercCheckSq := LPercCheckSq + Sqr(APercussive.SampleAt(I, 0));
    LPercCheckRms := Sqrt(LPercCheckSq / Max(1, APercussive.FrameCount));
    LMixCheckRms := Sqrt(LTotalSq / Max(1, LFrames));
    if (LPercCheckRms >= 0.006) and (LPercCheckRms >= LMixCheckRms * 0.08) then
      LGrooveClip := APercussive;
  end;
  LGrSr := LGrooveClip.SampleRate;
  LGrCh := LGrooveClip.Channels;
  LGrFrames := LGrooveClip.FrameCount;
  LSwHop := Max(32, LGrSr div 200);
  LSwHops := LGrFrames div LSwHop;
  if (LBeatHz >= 0.6) and (LBeatHz <= 4.0) and (LSwHops >= 120) then
  begin
    LSwRateHz := LGrSr / LSwHop;
    LBeatHops := LSwRateHz / LBeatHz;
    LSwBeatMs := 1000.0 / LBeatHz;
    if LBeatHops >= 24.0 then
    begin
      for I := 0 to 23 do
      begin
        LSwingBins[I] := 0.0;
        LSwingBinW[I] := 0.0;
        LKickBins[I] := 0.0;
        LSnareBins[I] := 0.0;
        LHatBins[I] := 0.0;
      end;
      SetLength(LSwFluxSeries, LSwHops);
      for LBandIdx := 0 to 2 do
        SetLength(LSwBandLinSeries[LBandIdx], LSwHops);
      LSwA220 := 1.0 - Exp(-2.0 * Pi * Min(220.0, LGrSr * 0.42) / LGrSr);
      LSwA420 := 1.0 - Exp(-2.0 * Pi * Min(420.0, LGrSr * 0.42) / LGrSr);
      LSwA3400 := 1.0 - Exp(-2.0 * Pi * Min(3400.0, LGrSr * 0.42) / LGrSr);
      LSwA4800 := 1.0 - Exp(-2.0 * Pi * Min(4800.0, LGrSr * 0.42) / LGrSr);
      LSwLp220 := 0.0;
      LSwLp420 := 0.0;
      LSwLp3400 := 0.0;
      LSwLp4800 := 0.0;
      for I := 0 to 95 do
      begin
        LKickFine[I] := 0.0;
        LSnareFine[I] := 0.0;
        LFineBinW[I] := 0.0;
      end;
      LSwPrevLogE := 0.0;
      LSwPrevKick := 0.0;
      LSwPrevSnare := 0.0;
      LSwPrevHat := 0.0;
      LSwPrevKickRms := 0.0;
      LSwPrevSnareRms := 0.0;
      LSwPrevHatRms := 0.0;
      for H := 0 to LSwHops - 1 do
      begin
        LSwBase := H * LSwHop;
        LSwE := 0.0;
        LSwKickE := 0.0;
        LSwSnareE := 0.0;
        LSwHatE := 0.0;
        for I := 0 to LSwHop - 1 do
        begin
          if LGrCh = 2 then
            LMono := 0.5 * (LGrooveClip.SampleAt(LSwBase + I, 0) + LGrooveClip.SampleAt(LSwBase + I, 1))
          else
            LMono := LGrooveClip.SampleAt(LSwBase + I, 0);
          LSwE := LSwE + LMono * LMono;
          LSwLp220 := LSwLp220 + LSwA220 * (LMono - LSwLp220);
          LSwLp420 := LSwLp420 + LSwA420 * (LMono - LSwLp420);
          LSwLp3400 := LSwLp3400 + LSwA3400 * (LMono - LSwLp3400);
          LSwLp4800 := LSwLp4800 + LSwA4800 * (LMono - LSwLp4800);
          LSwKickS := LSwLp220;
          LSwSnareS := LSwLp3400 - LSwLp420;
          LSwHatS := LMono - LSwLp4800;
          LSwKickE := LSwKickE + LSwKickS * LSwKickS;
          LSwSnareE := LSwSnareE + LSwSnareS * LSwSnareS;
          LSwHatE := LSwHatE + LSwHatS * LSwHatS;
        end;
        LSwKickRms := Sqrt(LSwKickE / LSwHop);
        LSwSnareRms := Sqrt(LSwSnareE / LSwHop);
        LSwHatRms := Sqrt(LSwHatE / LSwHop);
        LSwLogE := Ln(1.0 + 35.0 * Sqrt(LSwE / LSwHop));
        LSwKickLog := Ln(1.0 + 40.0 * LSwKickRms);
        LSwSnareLog := Ln(1.0 + 45.0 * LSwSnareRms);
        LSwHatLog := Ln(1.0 + 60.0 * LSwHatRms);
        if H = 0 then
        begin
          LSwFlux := 0.0;
          LSwKickFlux := 0.0;
          LSwSnareFlux := 0.0;
          LSwHatFlux := 0.0;
          LSwKickLinFlux := 0.0;
          LSwSnareLinFlux := 0.0;
          LSwHatLinFlux := 0.0;
        end
        else
        begin
          LSwFlux := Max(0.0, LSwLogE - LSwPrevLogE);
          LSwKickFlux := Max(0.0, LSwKickLog - LSwPrevKick);
          LSwSnareFlux := Max(0.0, LSwSnareLog - LSwPrevSnare);
          LSwHatFlux := Max(0.0, LSwHatLog - LSwPrevHat);
          LSwKickLinFlux := Max(0.0, LSwKickRms - LSwPrevKickRms);
          LSwSnareLinFlux := Max(0.0, LSwSnareRms - LSwPrevSnareRms);
          LSwHatLinFlux := Max(0.0, LSwHatRms - LSwPrevHatRms);
        end;
        LSwPrevLogE := LSwLogE;
        LSwPrevKick := LSwKickLog;
        LSwPrevSnare := LSwSnareLog;
        LSwPrevHat := LSwHatLog;
        LSwPrevKickRms := LSwKickRms;
        LSwPrevSnareRms := LSwSnareRms;
        LSwPrevHatRms := LSwHatRms;
        LSwBandLinSeries[0][H] := LSwKickLinFlux;
        LSwBandLinSeries[1][H] := LSwSnareLinFlux;
        LSwBandLinSeries[2][H] := LSwHatLinFlux;
        LSwFluxSeries[H] := LSwFlux + 0.55 * LSwSnareFlux + 0.45 * LSwKickFlux;

        LPhasePos := Frac(H / LBeatHops) * 24.0;
        LBin0 := Floor(LPhasePos) mod 24;
        if LBin0 < 0 then Inc(LBin0, 24);
        LBin1 := (LBin0 + 1) mod 24;
        LPhaseFrac := LPhasePos - Floor(LPhasePos);
        LSwingBins[LBin0] := LSwingBins[LBin0] + LSwFlux * (1.0 - LPhaseFrac);
        LSwingBinW[LBin0] := LSwingBinW[LBin0] + (1.0 - LPhaseFrac);
        LSwingBins[LBin1] := LSwingBins[LBin1] + LSwFlux * LPhaseFrac;
        LSwingBinW[LBin1] := LSwingBinW[LBin1] + LPhaseFrac;
        LKickBins[LBin0] := LKickBins[LBin0] + LSwKickFlux * (1.0 - LPhaseFrac);
        LKickBins[LBin1] := LKickBins[LBin1] + LSwKickFlux * LPhaseFrac;
        LSnareBins[LBin0] := LSnareBins[LBin0] + LSwSnareFlux * (1.0 - LPhaseFrac);
        LSnareBins[LBin1] := LSnareBins[LBin1] + LSwSnareFlux * LPhaseFrac;
        LHatBins[LBin0] := LHatBins[LBin0] + LSwHatFlux * (1.0 - LPhaseFrac);
        LHatBins[LBin1] := LHatBins[LBin1] + LSwHatFlux * LPhaseFrac;
        { 96-bin fine phase (~5 ms/bin matching LSwHop) using linear RMS flux so main
          backbeat snare cracks (420..3400 Hz) dominate over soft ghost/hat crosstalk }
        LFinePos := Frac(H / LBeatHops) * 96.0;
        LFine0 := Floor(LFinePos) mod 96;
        if LFine0 < 0 then Inc(LFine0, 96);
        LFine1 := (LFine0 + 1) mod 96;
        LFineFrac := LFinePos - Floor(LFinePos);
        LKickFine[LFine0] := LKickFine[LFine0] + IfThen(LSwKickLinFlux >= LSwSnareLinFlux * 0.65, LSwKickLinFlux, 0.0) * (1.0 - LFineFrac);
        LKickFine[LFine1] := LKickFine[LFine1] + IfThen(LSwKickLinFlux >= LSwSnareLinFlux * 0.65, LSwKickLinFlux, 0.0) * LFineFrac;
        LSnareFine[LFine0] := LSnareFine[LFine0] + IfThen(LSwSnareLinFlux > LSwKickLinFlux * 0.85, LSwSnareLinFlux, 0.0) * (1.0 - LFineFrac);
        LSnareFine[LFine1] := LSnareFine[LFine1] + IfThen(LSwSnareLinFlux > LSwKickLinFlux * 0.85, LSwSnareLinFlux, 0.0) * LFineFrac;
        LFineBinW[LFine0] := LFineBinW[LFine0] + (1.0 - LFineFrac);
        LFineBinW[LFine1] := LFineBinW[LFine1] + LFineFrac;
      end;
      for I := 0 to 95 do
        if LFineBinW[I] > 1E-9 then
        begin
          LKickFine[I] := LKickFine[I] / LFineBinW[I];
          LSnareFine[I] := LSnareFine[I] / LFineBinW[I];
        end;
      for I := 0 to 23 do
        if LSwingBinW[I] > 1E-9 then
        begin
          LSwingBins[I] := LSwingBins[I] / LSwingBinW[I];
          LKickBins[I] := LKickBins[I] / LSwingBinW[I];
          LSnareBins[I] := LSnareBins[I] / LSwingBinW[I];
          LHatBins[I] := LHatBins[I] / LSwingBinW[I];
        end;

      LPeakBin := 0;
      LPeakVal := -1.0;
      LMeanBin := 0.0;
      LKickMean := 0.0;
      LKickPeakBin := 0;
      LKickPeakV := -1.0;
      LSnareMean := 0.0;
      LSnarePeakBin := 0;
      LSnarePeakV := -1.0;
      LHatMean := 0.0;
      for I := 0 to 23 do
      begin
        LMeanBin := LMeanBin + LSwingBins[I];
        if LSwingBins[I] > LPeakVal then
        begin
          LPeakVal := LSwingBins[I];
          LPeakBin := I;
        end;
        LKickMean := LKickMean + LKickBins[I];
        if LKickBins[I] > LKickPeakV then
        begin
          LKickPeakV := LKickBins[I];
          LKickPeakBin := I;
        end;
        LSnareMean := LSnareMean + LSnareBins[I];
        if LSnareBins[I] > LSnarePeakV then
        begin
          LSnarePeakV := LSnareBins[I];
          LSnarePeakBin := I;
        end;
        LHatMean := LHatMean + LHatBins[I];
      end;
      LMeanBin := LMeanBin / 24.0;
      LKickMean := LKickMean / 24.0;
      LSnareMean := LSnareMean / 24.0;
      LHatMean := LHatMean / 24.0;

      LPeakSubOff := 0.0;
      LPeakBinF := LPeakBin;
      LOffBinF := LPeakBin + 12.0;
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
        LPeakBinF := LPeakBin + LPeakSubOff;
        LOffBinF := LPeakBinF + 12.0;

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
          begin
            LOffBinF := LPeakBin + (LOffSum / LOffW);
            Result.SwingRatio01 := Clamp01(Abs(((LOffSum / LOffW) - LPeakSubOff) - 12.0) / 4.0);
          end;
        end;
      end;

      { SnareLayback01: fine 96-bin (~5 ms/bin) circular onset lag of snare-band (1.4-4.8 kHz)
        behind low/kick-band (<220 Hz) transient peak, mapped cleanly to 0..1 (0..18 ms). }
      Result.SnareLayback01 := 0.0;
      LKickMean := 0.0; LKickPeakV := -1.0; LKickPeakBin := 0;
      LSnareMean := 0.0; LSnarePeakV := -1.0; LSnarePeakBin := 0;
      for I := 0 to 95 do
      begin
        LKickMean := LKickMean + LKickFine[I];
        if LKickFine[I] > LKickPeakV then
        begin
          LKickPeakV := LKickFine[I];
          LKickPeakBin := I;
        end;
        LSnareMean := LSnareMean + LSnareFine[I];
        if LSnareFine[I] > LSnarePeakV then
        begin
          LSnarePeakV := LSnareFine[I];
          LSnarePeakBin := I;
        end;
      end;
      LKickMean := LKickMean / 96.0;
      LSnareMean := LSnareMean / 96.0;
      if (LKickMean > 1E-7) and (LSnareMean > 1E-7) and
         (LKickPeakV > LKickMean * 1.45) and (LSnarePeakV > LSnareMean * 1.45) then
      begin
        LPeakOffSum := 0.0; LPeakW := 0.0;
        for I := -2 to 2 do
        begin
          LEx := Max(0.0, LKickFine[(LKickPeakBin + I + 96) mod 96] - LKickMean * 1.15);
          LPeakOffSum := LPeakOffSum + I * LEx;
          LPeakW := LPeakW + LEx;
        end;
        LKickCent := LKickPeakBin + IfThen(LPeakW > 1E-9, Max(-1.0, Min(1.0, LPeakOffSum / LPeakW)), 0.0);

        LPeakOffSum := 0.0; LPeakW := 0.0;
        for I := -2 to 2 do
        begin
          LEx := Max(0.0, LSnareFine[(LSnarePeakBin + I + 96) mod 96] - LSnareMean * 1.15);
          LPeakOffSum := LPeakOffSum + I * LEx;
          LPeakW := LPeakW + LEx;
        end;
        LSnareCent := LSnarePeakBin + IfThen(LPeakW > 1E-9, Max(-1.0, Min(1.0, LPeakOffSum / LPeakW)), 0.0);

        LDeltBins := LSnareCent - LKickCent;
        while LDeltBins > 24.0 do LDeltBins := LDeltBins - 48.0;
        while LDeltBins < -24.0 do LDeltBins := LDeltBins + 48.0;
        { Compensate ~3.0 ms intrinsic low-band (<220 Hz) quarter-cycle rise delay vs 2 kHz snare }
        LLagMs := LDeltBins * (LSwBeatMs / 96.0) + 3.0;
        if (LLagMs > 2.0) and (LLagMs <= 36.0) then
          Result.SnareLayback01 := Clamp01((LLagMs - 2.0) / 16.0);
      end;

      { HatSubdiv16th01: excess high-band (>4.8 kHz) onset flux on odd 16th-note
        subdivisions (bins 6 & 18 +/-1) vs 8th-note beats (bins 0 & 12 +/-1),
        strictly gated above the inter-16th 32nd-note trough floor (bins 3, 9, 15, 21)
        so broadband guitar fuzz or continuous cymbal wash never spoofs 16th hats. }
      Result.HatSubdiv16th01 := 0.0;
      if LHatMean > 1E-7 then
      begin
        LHatTrough := 0.25 * (
          LHatBins[(LPeakBin + 3) mod 24] + LHatBins[(LPeakBin + 9) mod 24] +
          LHatBins[(LPeakBin + 15) mod 24] + LHatBins[(LPeakBin + 21) mod 24]);
        LHatFloor := Max(LHatMean * 1.02, LHatTrough * 1.10);
        LHat16Avg := 0.5 * (
          LHatBins[(LPeakBin + 6) mod 24] + LHatBins[(LPeakBin + 18) mod 24]);
        LHat16Mod := Clamp01(((LHat16Avg / Max(1E-7, LHatTrough)) - 1.08) / 0.55);
        LHatOnE := 0.0;
        LHat16E := 0.0;
        for I := -1 to 1 do
        begin
          LHatOnE := LHatOnE + Max(0.0, LHatBins[(LPeakBin + I + 24) mod 24] - LHatFloor) +
            Max(0.0, LHatBins[(LPeakBin + 12 + I + 24) mod 24] - LHatFloor);
          LHat16E := LHat16E + Max(0.0, LHatBins[(LPeakBin + 6 + I + 24) mod 24] - LHatFloor) +
            Max(0.0, LHatBins[(LPeakBin + 18 + I + 24) mod 24] - LHatFloor);
        end;
        if ((LHatOnE + LHat16E) > LHatMean * 0.20) and (LHat16E > LHatMean * 0.08) then
          Result.HatSubdiv16th01 := Clamp01((LHat16E / (LHatOnE + LHat16E)) * 2.05 * LHat16Mod);
      end;

      { DrumDynContrast01 & DrumMicroJitter01 from detected 5 ms percussive spikes }
      LPercFloor := 0.0;
      for H := 1 to LSwHops - 2 do
        LPercFloor := LPercFloor + LSwFluxSeries[H];
      LPercFloor := (LPercFloor / Max(1, LSwHops - 2)) * 1.45;
      SetLength(LPercPeakVals, LSwHops);
      LPercPeakCnt := 0;
      H := 2;
      while H < LSwHops - 2 do
      begin
        if (LSwFluxSeries[H] > Max(0.04, LPercFloor)) and
           (LSwFluxSeries[H] >= LSwFluxSeries[H - 1]) and
           (LSwFluxSeries[H] >= LSwFluxSeries[H + 1]) then
        begin
          LPercPeakVals[LPercPeakCnt] := LSwFluxSeries[H];
          Inc(LPercPeakCnt);
          Inc(H, 6); // 30 ms refractory
        end
        else
          Inc(H);
      end;
      if LPercPeakCnt >= 8 then
      begin
        SortDoubles(LPercPeakVals, LPercPeakCnt);
        LPercP35 := Max(1E-6, PercentileSorted(LPercPeakVals, LPercPeakCnt, 0.35));
        LPercP95 := PercentileSorted(LPercPeakVals, LPercPeakCnt, 0.95);
        Result.DrumDynContrast01 := Clamp01(((LPercP95 / LPercP35) - 1.35) / 2.45);

        { Prefer within-band dynamic contrast (Kick / Snare / Hat separately) so
          Kick-vs-Hat mix balance never masquerades as velocity nuance while real
          ghost-vs-accent drumming reads clearly high. }
        LBandDynSum := 0.0;
        LBandDynCnt := 0;
        for LBandIdx := 0 to 2 do
        begin
          LBandFloor := 0.0;
          for H := 1 to LSwHops - 2 do
            LBandFloor := LBandFloor + LSwBandLinSeries[LBandIdx][H];
          LBandFloor := Max(0.004, (LBandFloor / Max(1, LSwHops - 2)) * 2.15);
          I := 0;
          H := 2;
          while H < LSwHops - 2 do
          begin
            if (LSwBandLinSeries[LBandIdx][H] > LBandFloor) and
               (LSwBandLinSeries[LBandIdx][H] >= LSwBandLinSeries[LBandIdx][H - 1]) and
               (LSwBandLinSeries[LBandIdx][H] >= LSwBandLinSeries[LBandIdx][H + 1]) then
            begin
              LPercPeakVals[I] := LSwBandLinSeries[LBandIdx][H];
              Inc(I);
              Inc(H, 7); // 35 ms refractory
            end
            else
              Inc(H);
          end;
          if I >= 6 then
          begin
            SortDoubles(LPercPeakVals, I);
            LPercP35 := Max(1E-6, PercentileSorted(LPercPeakVals, I, 0.30));
            LPercP95 := PercentileSorted(LPercPeakVals, I, 0.95);
            LBandDynSum := LBandDynSum + Clamp01(((LPercP95 / LPercP35) - 1.25) / 2.25);
            Inc(LBandDynCnt);
          end;
        end;
        if LBandDynCnt > 0 then
          Result.DrumDynContrast01 := Clamp01(LBandDynSum / LBandDynCnt);

        { Re-extract broadband peaks for jitter threshold P55 }
        LPercPeakCnt := 0;
        H := 2;
        while H < LSwHops - 2 do
        begin
          if (LSwFluxSeries[H] > Max(0.04, LPercFloor)) and
             (LSwFluxSeries[H] >= LSwFluxSeries[H - 1]) and
             (LSwFluxSeries[H] >= LSwFluxSeries[H + 1]) then
          begin
            LPercPeakVals[LPercPeakCnt] := LSwFluxSeries[H];
            Inc(LPercPeakCnt);
            Inc(H, 6);
          end
          else
            Inc(H);
        end;
        if LPercPeakCnt >= 8 then
          SortDoubles(LPercPeakVals, LPercPeakCnt);

        { Measure RMS timing spread (in ms) of strong percussive peaks around the
          nearest on-beat / off-beat grid bin (strictly within +/-1.45 bins ~= +/-30 ms
          so 16th-note subdivisions never masquerade as jitter; gated on genuine beat lock). }
        if (LMeanBin > 1E-9) and (LPeakVal > LMeanBin * 1.28) then
        begin
          LJitterSqSum := 0.0;
          LJitterCnt := 0;
          H := 2;
          while H < LSwHops - 2 do
          begin
            if (LSwFluxSeries[H] >= PercentileSorted(LPercPeakVals, LPercPeakCnt, 0.55)) and
               (LSwFluxSeries[H] >= LSwFluxSeries[H - 1]) and
               (LSwFluxSeries[H] >= LSwFluxSeries[H + 1]) then
            begin
              LPhasePos := Frac(H / LBeatHops) * 24.0;
              LDist0 := Abs(LPhasePos - LPeakBinF);
              while LDist0 > 12.0 do LDist0 := Abs(LDist0 - 24.0);
              LDist1 := Abs(LPhasePos - LOffBinF);
              while LDist1 > 12.0 do LDist1 := Abs(LDist1 - 24.0);
              LDistBins := Min(LDist0, LDist1);
              if LDistBins <= 1.45 then
              begin
                LJitterSqSum := LJitterSqSum + Sqr(LDistBins * (LSwBeatMs / 24.0));
                Inc(LJitterCnt);
              end;
              Inc(H, 6);
            end
            else
              Inc(H);
          end;
          if LJitterCnt >= 6 then
            Result.DrumMicroJitter01 := Clamp01((Sqrt(LJitterSqSum / LJitterCnt) - 3.0) / 14.0);
        end;
      end;

      { 9c. Adaptive-Baseline Drift-Immune Local-Chunk Beat-Phase Accumulation
            Subtract a +/-120 ms local moving-average floor from 5 ms flux so
            continuous distorted guitars / cymbal noise never swamp the 24-bin
            beat phase histogram, then align 4-beat chunks to local downbeat. }
      SetLength(LSwOnsetSeries, LSwHops);
      for LBandIdx := 0 to 2 do SetLength(LSwBandOnset[LBandIdx], LSwHops);
      SetLength(LSwPrefAll, LSwHops + 1);
      SetLength(LSwPrefB0, LSwHops + 1);
      SetLength(LSwPrefB1, LSwHops + 1);
      SetLength(LSwPrefB2, LSwHops + 1);
      LSwPrefAll[0] := 0.0; LSwPrefB0[0] := 0.0; LSwPrefB1[0] := 0.0; LSwPrefB2[0] := 0.0;
      for H := 0 to LSwHops - 1 do
      begin
        LSwPrefAll[H + 1] := LSwPrefAll[H] + LSwFluxSeries[H];
        LSwPrefB0[H + 1] := LSwPrefB0[H] + LSwBandLinSeries[0][H];
        LSwPrefB1[H + 1] := LSwPrefB1[H] + LSwBandLinSeries[1][H];
        LSwPrefB2[H + 1] := LSwPrefB2[H] + LSwBandLinSeries[2][H];
      end;
      for H := 0 to LSwHops - 1 do
      begin
        LLocL := Max(0, H - 24);
        LLocR := Min(LSwHops - 1, H + 24);
        LLocN := LLocR - LLocL + 1;
        LSwOnsetSeries[H] := Max(0.0, LSwFluxSeries[H] - 1.05 * ((LSwPrefAll[LLocR + 1] - LSwPrefAll[LLocL]) / LLocN));
        LSwBandOnset[0][H] := Max(0.0, LSwBandLinSeries[0][H] - 1.05 * ((LSwPrefB0[LLocR + 1] - LSwPrefB0[LLocL]) / LLocN));
        LSwBandOnset[1][H] := Max(0.0, LSwBandLinSeries[1][H] - 1.05 * ((LSwPrefB1[LLocR + 1] - LSwPrefB1[LLocL]) / LLocN));
        LSwBandOnset[2][H] := Max(0.0, LSwBandLinSeries[2][H] - 1.05 * ((LSwPrefB2[LLocR + 1] - LSwPrefB2[LLocL]) / LLocN));
      end;

      for I := 0 to 23 do
      begin
        LAlignedAll[I] := 0.0;
        LAlignedKick[I] := 0.0;
        LAlignedSnare[I] := 0.0;
        LAlignedHat[I] := 0.0;
      end;
      LAlignedChunks := 0;
      LChunkLen := Max(Round(LBeatHops * 4.0), 48);
      LChunkStart := 0;
      while LChunkStart + Round(LBeatHops * 2.5) <= LSwHops do
      begin
        LChunkEnd := Min(LSwHops - 1, LChunkStart + LChunkLen - 1);
        for I := 0 to 23 do
        begin
          LChunkBins[I] := 0.0;
          LChunkKick[I] := 0.0;
          LChunkSnare[I] := 0.0;
          LChunkHat[I] := 0.0;
          LChunkW[I] := 0.0;
        end;
        for H := LChunkStart to LChunkEnd do
        begin
          LPhasePos := Frac((H - LChunkStart) / LBeatHops) * 24.0;
          LBin0 := Floor(LPhasePos) mod 24;
          if LBin0 < 0 then Inc(LBin0, 24);
          LBin1 := (LBin0 + 1) mod 24;
          LPhaseFrac := LPhasePos - Floor(LPhasePos);
          LChunkBins[LBin0] := LChunkBins[LBin0] + LSwOnsetSeries[H] * (1.0 - LPhaseFrac);
          LChunkBins[LBin1] := LChunkBins[LBin1] + LSwOnsetSeries[H] * LPhaseFrac;
          LChunkKick[LBin0] := LChunkKick[LBin0] + LSwBandOnset[0][H] * (1.0 - LPhaseFrac);
          LChunkKick[LBin1] := LChunkKick[LBin1] + LSwBandOnset[0][H] * LPhaseFrac;
          LChunkSnare[LBin0] := LChunkSnare[LBin0] + LSwBandOnset[1][H] * (1.0 - LPhaseFrac);
          LChunkSnare[LBin1] := LChunkSnare[LBin1] + LSwBandOnset[1][H] * LPhaseFrac;
          LChunkHat[LBin0] := LChunkHat[LBin0] + LSwBandOnset[2][H] * (1.0 - LPhaseFrac);
          LChunkHat[LBin1] := LChunkHat[LBin1] + LSwBandOnset[2][H] * LPhaseFrac;
          LChunkW[LBin0] := LChunkW[LBin0] + (1.0 - LPhaseFrac);
          LChunkW[LBin1] := LChunkW[LBin1] + LPhaseFrac;
        end;
        LChunkMean := 0.0; LChunkPeakV := -1.0; LChunkPeak := 0;
        LChunkKickMean := 0.0; LChunkKickV := -1.0; LChunkKickPeak := 0;
        for I := 0 to 23 do
        begin
          if LChunkW[I] > 1E-9 then
          begin
            LChunkBins[I] := LChunkBins[I] / LChunkW[I];
            LChunkKick[I] := LChunkKick[I] / LChunkW[I];
            LChunkSnare[I] := LChunkSnare[I] / LChunkW[I];
            LChunkHat[I] := LChunkHat[I] / LChunkW[I];
          end;
          LChunkMean := LChunkMean + LChunkBins[I];
          if LChunkBins[I] > LChunkPeakV then begin LChunkPeakV := LChunkBins[I]; LChunkPeak := I; end;
          LChunkKickMean := LChunkKickMean + LChunkKick[I];
          if LChunkKick[I] > LChunkKickV then begin LChunkKickV := LChunkKick[I]; LChunkKickPeak := I; end;
        end;
        LChunkMean := LChunkMean / 24.0;
        LChunkKickMean := LChunkKickMean / 24.0;
        if (LChunkMean > 1E-9) and (LChunkPeakV > LChunkMean * 1.15) then
        begin
          { Anchor each 4-beat chunk to its low-band kick downbeat when clearly
            periodic so off-beat skank/syncopated chops never masquerade as bin 0! }
          if (LChunkKickMean > 1E-7) and (LChunkKickV > LChunkKickMean * 1.45) then
            LChunkAnchor := LChunkKickPeak
          else
            LChunkAnchor := LChunkPeak;
          for I := 0 to 23 do
          begin
            LAligned := (LChunkAnchor + I) mod 24;
            LAlignedAll[I] := LAlignedAll[I] + LChunkBins[LAligned];
            LAlignedKick[I] := LAlignedKick[I] + LChunkKick[LAligned];
            LAlignedSnare[I] := LAlignedSnare[I] + LChunkSnare[LAligned];
            LAlignedHat[I] := LAlignedHat[I] + LChunkHat[LAligned];
          end;
          Inc(LAlignedChunks);
        end;
        Inc(LChunkStart, Max(24, LChunkLen div 2)); // 50% overlapping 4-beat chunks
      end;

      if LAlignedChunks > 0 then
      begin
        LMeanBin := 0.0;
        LKickMean := 0.0; LKickPeakV := -1.0; LKickPeakBin := 0;
        LSnareMean := 0.0; LSnarePeakV := -1.0; LSnarePeakBin := 0;
        for I := 0 to 23 do
        begin
          LAlignedAll[I] := LAlignedAll[I] / LAlignedChunks;
          LAlignedKick[I] := LAlignedKick[I] / LAlignedChunks;
          LAlignedSnare[I] := LAlignedSnare[I] / LAlignedChunks;
          LAlignedHat[I] := LAlignedHat[I] / LAlignedChunks;
          LMeanBin := LMeanBin + LAlignedAll[I];
          LKickMean := LKickMean + LAlignedKick[I];
          if LAlignedKick[I] > LKickPeakV then begin LKickPeakV := LAlignedKick[I]; LKickPeakBin := I; end;
          LSnareMean := LSnareMean + LAlignedSnare[I];
          if LAlignedSnare[I] > LSnarePeakV then begin LSnarePeakV := LAlignedSnare[I]; LSnarePeakBin := I; end;
        end;
        LMeanBin := LMeanBin / 24.0;
        LKickMean := LKickMean / 24.0;
        LSnareMean := LSnareMean / 24.0;

        Result.HasBeatPhase := True;
        LPhaseMax := 0.0;
        for LP12Idx := 0 to 11 do
        begin
          LAligned := (LP12Idx * 2) mod 24;
          Result.BeatPhaseProfile[LP12Idx] :=
            0.60 * LAlignedAll[LAligned] +
            0.20 * LAlignedAll[(LAligned + 23) mod 24] +
            0.20 * LAlignedAll[(LAligned + 1) mod 24];
          if Result.BeatPhaseProfile[LP12Idx] > LPhaseMax then
            LPhaseMax := Result.BeatPhaseProfile[LP12Idx];
        end;
        if LPhaseMax > 1E-9 then
          for LP12Idx := 0 to 11 do
            Result.BeatPhaseProfile[LP12Idx] := Clamp01(Result.BeatPhaseProfile[LP12Idx] / LPhaseMax);

        { Per-band 12-slot beat phase (0=Low/Kick-Bass, 1=Mid/Snare-Harm, 2=High/Hat-Lead) }
        for LBandIdx := 0 to 2 do
        begin
          LBandMax := 0.0;
          for LP12Idx := 0 to 11 do
          begin
            LAligned := (LP12Idx * 2) mod 24;
            case LBandIdx of
              0: Result.BandBeatPhase[0, LP12Idx] :=
                   0.60 * LAlignedKick[LAligned] + 0.20 * LAlignedKick[(LAligned + 23) mod 24] + 0.20 * LAlignedKick[(LAligned + 1) mod 24];
              1: Result.BandBeatPhase[1, LP12Idx] :=
                   0.60 * LAlignedSnare[LAligned] + 0.20 * LAlignedSnare[(LAligned + 23) mod 24] + 0.20 * LAlignedSnare[(LAligned + 1) mod 24];
            else
              Result.BandBeatPhase[2, LP12Idx] :=
                0.60 * LAlignedHat[LAligned] + 0.20 * LAlignedHat[(LAligned + 23) mod 24] + 0.20 * LAlignedHat[(LAligned + 1) mod 24];
            end;
            if Result.BandBeatPhase[LBandIdx, LP12Idx] > LBandMax then
              LBandMax := Result.BandBeatPhase[LBandIdx, LP12Idx];
          end;
          if LBandMax > 1E-9 then
            for LP12Idx := 0 to 11 do
              Result.BandBeatPhase[LBandIdx, LP12Idx] := Clamp01(Result.BandBeatPhase[LBandIdx, LP12Idx] / LBandMax);
        end;

        { Non-overlapping exact subdivision excess energy above floor (0.85 * LMeanBin) }
        LEx4  := Max(0.0, LAlignedAll[4] - LMeanBin * 0.85);
        LEx6  := Max(0.0, LAlignedAll[6] - LMeanBin * 0.85) +
                 0.25 * Max(0.0, LAlignedAll[5] - LMeanBin * 0.85);
        LEx8  := Max(0.0, LAlignedAll[8] - LMeanBin * 0.85) +
                 0.25 * Max(0.0, LAlignedAll[9] - LMeanBin * 0.85);
        LEx12 := Max(0.0, LAlignedAll[12] - LMeanBin * 0.85) +
                 0.35 * (Max(0.0, LAlignedAll[11] - LMeanBin * 0.85) +
                         Max(0.0, LAlignedAll[13] - LMeanBin * 0.85));
        LEx16 := Max(0.0, LAlignedAll[16] - LMeanBin * 0.85) +
                 0.35 * Max(0.0, LAlignedAll[15] - LMeanBin * 0.85) +
                 0.28 * Max(0.0, LAlignedAll[14] - LMeanBin * 0.85);
        LEx18 := Max(0.0, LAlignedAll[18] - LMeanBin * 0.85) +
                 0.25 * Max(0.0, LAlignedAll[19] - LMeanBin * 0.85);
        LEx20 := Max(0.0, LAlignedAll[20] - LMeanBin * 0.85);
        LOnBeatE := Max(0.0, LAlignedAll[0] - LMeanBin * 0.85) +
                    0.40 * (Max(0.0, LAlignedAll[23] - LMeanBin * 0.85) +
                            Max(0.0, LAlignedAll[1] - LMeanBin * 0.85));

        { Also rescue SwingRatio01 from drift-immune aligned chunks when global clock smeared }
        if Result.SwingRatio01 < 0.05 then
        begin
          LOffPeak := 12; LOffPeakVal := -1.0;
          for I := 7 to 17 do
            if LAlignedAll[I] > LOffPeakVal then
            begin
              LOffPeakVal := LAlignedAll[I];
              LOffPeak := I;
            end;
          if (LOffPeak <> 12) and (LOffPeakVal > LMeanBin * 1.15) and
             (LOffPeakVal > LAlignedAll[12] * 1.12) and
             ((LOffPeak > 7) or (LAlignedAll[6] <= LOffPeakVal * 1.05)) and
             ((LOffPeak < 17) or (LAlignedAll[18] <= LOffPeakVal * 1.05)) then
            Result.SwingRatio01 := Clamp01(Abs(LOffPeak - 12.0) / 4.0);
        end;

        { TripletFeel01: combines drift-immune 1/3 + 2/3 phase dominance, orthogonal 3x
          vs 2x/4x coherence SNR, and deep swing while rejecting straight 16th grids }
        LTriE := LEx8 + LEx16 + 0.30 * (LEx4 + LEx20);
        LDupE := LEx12 + 0.90 * (LEx6 + LEx18);
        if (LTriE + LDupE) > LMeanBin * 0.14 then
          LPhaseTriRatio := LTriE / (LTriE + LDupE)
        else
          LPhaseTriRatio := 0.0;
        if (Result.TripletCoherence >= 2.0) or
           ((Result.TripletCoherence >= 1.25) and
            (Result.TripletCoherence > Max(Result.EighthCoherence, Result.SixteenthCoherence) * 1.35)) then
          LCohTriRatio := Result.TripletCoherence /
            Max(1E-6, Result.TripletCoherence + Max(Result.EighthCoherence, Result.SixteenthCoherence) * 0.95)
        else
          LCohTriRatio := 0.0;
        Result.TripletFeel01 := Clamp01(
          0.62 * Clamp01((LPhaseTriRatio - 0.34) / 0.38) +
          0.32 * Clamp01((LCohTriRatio - 0.42) / 0.34) +
          0.22 * Clamp01((Result.SwingRatio01 - 0.55) / 0.40) * (1.0 - Clamp01((LEx6 + LEx18) / Max(1E-9, LMeanBin * 1.4))));

        { Rescue mid-band (solo/lead/guitar) triplet & off-beat syncopation when a
          sustained bass/reverb floor raises LMeanBin on the full mix }
        LMidSubFloor := Result.BandBeatPhase[1, 0];
        for LP12Idx := 1 to 11 do
          if Result.BandBeatPhase[1, LP12Idx] < LMidSubFloor then
            LMidSubFloor := Result.BandBeatPhase[1, LP12Idx];
        LMidTriPeak := Max(
          Max(Result.BandBeatPhase[1, 4] - LMidSubFloor, Result.BandBeatPhase[1, 8] - LMidSubFloor),
          0.85 * Max(Result.BandBeatPhase[1, 2] - LMidSubFloor, Result.BandBeatPhase[1, 10] - LMidSubFloor));
        if (Result.SextupletCoherence >= 0.45) and
           (LMidTriPeak > Max(0.06, (Result.BandBeatPhase[1, 6] - LMidSubFloor) * 0.65)) and
           (Result.SixteenthCoherence < 2.0) then
          Result.TripletFeel01 := Max(Result.TripletFeel01,
            Clamp01(0.28 + 0.36 * Clamp01((Result.SextupletCoherence - 0.42) / 0.35) *
                    Clamp01(LMidTriPeak / 0.25)));

        { GallopFeel01: asymmetric 1/4 vs 3/4 16th-note push (metal gallop 0-1/2-3/4,
          reverse gallop 0-1/4-1/2, or dotted-8th + 16th), damped on pure triplets
          and guarded against flat sustained fuzz/noise floors without rhythmic peaks }
        if (LMeanBin >= 0.004) and (LAlignedAll[0] > LMeanBin * 1.28) and
           ((LEx6 + LEx18) > LMeanBin * 0.16) then
          Result.GallopFeel01 := Clamp01(
            (Abs(LEx18 - LEx6) / Max(1E-9, LEx6 + LEx18)) *
            Clamp01((Max(LEx6, LEx18) / Max(1E-9, LMeanBin * 0.75))) *
            (1.0 - 0.72 * Result.TripletFeel01))
        else
          Result.GallopFeel01 := 0.0;

        { Syncopation01: off-beat onset ratio across all non-downbeat subdivisions +
          mid-band (guitar/keys/snare) off-beat displacement relative to kick downbeat }
        LOffAllE := LEx4 + LEx6 + LEx8 + LEx12 + LEx16 + LEx18 + LEx20;
        LMidOffShift := 0.0;
        if (LKickMean > 1E-9) and (LSnareMean > 1E-9) and
           (LKickPeakV > LKickMean * 1.20) and (LSnarePeakV > LSnareMean * 1.20) then
        begin
          I := Abs(LSnarePeakBin - LKickPeakBin);
          if I > 12 then I := 24 - I;
          if I >= 4 then
            LMidOffShift := Clamp01((I - 3.0) / 9.0);
        end;
        if (LOnBeatE + LOffAllE) > LMeanBin * 0.14 then
          Result.Syncopation01 := Clamp01(
            0.65 * Clamp01((LOffAllE / (LOnBeatE + LOffAllE) - 0.22) / 0.55) +
            0.35 * LMidOffShift)
        else
          Result.Syncopation01 := 0.18;

        { Fold pedestal-subtracted mid-band (lead/snare/guitar) off-beat onset density
          into Syncopation01 so syncopated solos over lush reverb beds stay measurable }
        LMidOnSum := Max(0.0, Result.BandBeatPhase[1, 0] - LMidSubFloor) +
                     0.75 * Max(0.0, Result.BandBeatPhase[1, 6] - LMidSubFloor);
        LMidOffSum := 0.0;
        for LP12Idx := 1 to 11 do
          if LP12Idx <> 6 then
            LMidOffSum := LMidOffSum + Max(0.0, Result.BandBeatPhase[1, LP12Idx] - LMidSubFloor);
        if (LMidOnSum + LMidOffSum) > 0.20 then
        begin
          LMidOffRatio := (LMidOffSum / 10.0) / Max(1E-6, (LMidOnSum / 1.75) + (LMidOffSum / 10.0));
          Result.Syncopation01 := Max(Result.Syncopation01,
            Clamp01((LMidOffRatio - 0.18) / 0.42) * 0.72 + 0.28 * LMidOffShift);
        end;

        { Upgrade PulseSubdivision with anti-alias phase guards:
          6 = sextuplets (requires real odd 1/6 & 5/6 energy, not 2nd harmonic of triplets!)
          3 = triplets/12-8 (requires real 1/3 or 2/3 energy or dominant 3x coherence)
          4 = 16ths (requires real 1/4 or 3/4 energy, not 2nd harmonic of 8ths!) }
        if (Result.SextupletCoherence >= 11.0) and (Result.TripletFeel01 >= 0.42) and
           ((LEx4 + LEx20) >= Max(LMeanBin * 0.22, (LEx8 + LEx16) * 0.35)) then
          Result.PulseSubdivision := 6
        else if (Result.TripletFeel01 >= 0.40) or
                ((Result.TripletFeel01 >= 0.30) and
                 (Result.TripletCoherence >= 2.8) and
                 (LTriE >= Max(LMeanBin * 0.28, LEx12 * 0.90)) and
                 (Result.TripletCoherence > Result.EighthCoherence * 1.18) and
                 (Result.TripletCoherence > Result.SixteenthCoherence * 0.85)) then
          Result.PulseSubdivision := 3
        else if (Result.SixteenthCoherence >= 14.0) and (Result.SubBeatDrive01 >= 0.36) and
                ((LEx6 + LEx18) >= Max(LMeanBin * 0.20, LEx12 * 0.28)) then
          Result.PulseSubdivision := 4
        else if ((LEx12 >= LMeanBin * 0.22) and (LMeanBin >= 0.005) and
                 ((Result.SubBeatDrive01 >= 0.14) or (Result.EighthCoherence >= 1.6))) or
                (Result.EighthCoherence >= 2.2) or
                (Result.BassEighthCoherence >= 5.0) or (Result.BassPulse01 >= 0.25) or
                (Result.GallopFeel01 >= 0.38) then
          Result.PulseSubdivision := 2
        else
          Result.PulseSubdivision := 1;
      end;

      { Bar-level meter autocorrelation (3/4, 4/4, 5/4, 6/8, 7/8) on beat-aligned accents }
      LNumBeats := Trunc(LSwHops / LBeatHops);
      if LNumBeats >= 12 then
      begin
        { Anchor beat sampling to the low-band kick downbeat bin when clearly periodic
          so off-beat hi-hats/skanks never shift beat accents onto weak subdivisions. }
        LChunkAnchor := LPeakBin;
        LChunkKickMean := 0.0; LChunkKickV := -1.0; LChunkKickPeak := 0;
        for I := 0 to 23 do
        begin
          LChunkKickMean := LChunkKickMean + LKickBins[I];
          if LKickBins[I] > LChunkKickV then begin LChunkKickV := LKickBins[I]; LChunkKickPeak := I; end;
        end;
        LChunkKickMean := LChunkKickMean / 24.0;
        if (LChunkKickMean > 1E-7) and (LChunkKickV > LChunkKickMean * 1.45) then
          LChunkAnchor := LChunkKickPeak;

        SetLength(LBeatAcc, LNumBeats);
        SetLength(LBeatAccAll, LNumBeats);
        SetLength(LBeatAccLow, LNumBeats);
        LMeanBeatAll := 0.0;
        LMeanBeatLow := 0.0;
        { Gentle PLL beat-center tracker so 0.3..1.0% clock drift over a 30s window
          never smears beat accents into false odd-meter aliases. }
        LPllPos := (LChunkAnchor / 24.0) * LBeatHops;
        LPllRad := Max(3, Min(6, Round(LBeatHops * 0.08)));
        for LBeatI := 0 to LNumBeats - 1 do
        begin
          LSwBase := Round(LPllPos);
          if LBeatI > 0 then
          begin
            LPllPeakV := -1.0;
            LPllBestOff := 0;
            for I := -LPllRad to LPllRad do
            begin
              H := LSwBase + I;
              if (H >= 0) and (H < LSwHops) then
              begin
                LPllCandV := LSwOnsetSeries[H] + 4.0 * LSwBandOnset[0][H];
                if LPllCandV > LPllPeakV then
                begin
                  LPllPeakV := LPllCandV;
                  LPllBestOff := I;
                end;
              end;
            end;
            if LPllPeakV > 0.05 then
            begin
              LPllPos := LPllPos + 0.25 * LPllBestOff;
              LSwBase := Round(LPllPos);
            end;
          end;
          LAccNum := 0.0;
          LAccDen := 0.0;
          for I := -2 to 2 do
          begin
            H := LSwBase + I;
            if (H >= 0) and (H < LSwHops) then
            begin
              LAccNum := LAccNum + LSwOnsetSeries[H];
              LAccDen := LAccDen + LSwBandOnset[0][H];
            end;
          end;
          LBeatAccAll[LBeatI] := LAccNum;
          LBeatAccLow[LBeatI] := LAccDen;
          LMeanBeatAll := LMeanBeatAll + LAccNum;
          LMeanBeatLow := LMeanBeatLow + LAccDen;
          LPllPos := LPllPos + LBeatHops;
        end;
        LMeanBeatAll := LMeanBeatAll / LNumBeats;
        LMeanBeatLow := LMeanBeatLow / LNumBeats;
        LBeatAccMean := 0.0;
        for LBeatI := 0 to LNumBeats - 1 do
        begin
          if (LMeanBeatAll > 1E-7) and (LMeanBeatLow > 1E-7) then
            LBeatAcc[LBeatI] := 0.58 * (LBeatAccAll[LBeatI] / LMeanBeatAll) +
                                0.42 * (LBeatAccLow[LBeatI] / LMeanBeatLow)
          else if LMeanBeatAll > 1E-7 then
            LBeatAcc[LBeatI] := LBeatAccAll[LBeatI] / LMeanBeatAll
          else if LMeanBeatLow > 1E-7 then
            LBeatAcc[LBeatI] := LBeatAccLow[LBeatI] / LMeanBeatLow
          else
            LBeatAcc[LBeatI] := 0.0;
          LBeatAccMean := LBeatAccMean + LBeatAcc[LBeatI];
        end;
        LBeatAccMean := LBeatAccMean / LNumBeats;
        LBeatAccVar := 0.0;
        for LBeatI := 0 to LNumBeats - 1 do
        begin
          LBeatAcc[LBeatI] := LBeatAcc[LBeatI] - LBeatAccMean;
          LBeatAccVar := LBeatAccVar + Sqr(LBeatAcc[LBeatI]);
        end;
        if LBeatAccVar > 1E-12 then
        begin
          for LMeterLag := 2 to 8 do
          begin
            LMeterCorr[LMeterLag] := 0.0;
            if LMeterLag < LNumBeats - 3 then
            begin
              LAccNum := 0.0;
              LAccDen := 0.0;
              for LBeatI := 0 to LNumBeats - 1 - LMeterLag do
              begin
                LAccNum := LAccNum + LBeatAcc[LBeatI] * LBeatAcc[LBeatI + LMeterLag];
                LAccDen := LAccDen + 0.5 * (Sqr(LBeatAcc[LBeatI]) + Sqr(LBeatAcc[LBeatI + LMeterLag]));
              end;
              if LAccDen > 1E-12 then
                LMeterCorr[LMeterLag] := LAccNum / LAccDen;
            end;
          end;
          Result.MeterNumerator := 4;
          Result.MeterConfidence01 := Clamp01(LMeterCorr[4]);
          if (LMeterCorr[3] >= 0.22) and (LMeterCorr[3] > LMeterCorr[4] * 1.22) and
             (LMeterCorr[3] > LMeterCorr[2] * 1.12) and
             ((LNumBeats < 14) or (LMeterCorr[6] >= Max(0.16, LMeterCorr[3] * 0.45))) then
          begin
            if (LMeterCorr[6] > LMeterCorr[3] * 1.12) and (Result.TripletFeel01 >= 0.30) then
              Result.MeterNumerator := 6
            else
              Result.MeterNumerator := 3;
            Result.MeterConfidence01 := Clamp01((LMeterCorr[3] - Max(0.0, LMeterCorr[4])) * 2.4);
          end
          else if (LAlignedAll[0] > LMeanBin * 1.48) and
                  (LMeterCorr[5] >= 0.36) and (LMeterCorr[5] > LMeterCorr[4] * 1.35) and
                  (LMeterCorr[5] > LMeterCorr[3] * 1.35) and (LMeterCorr[5] > LMeterCorr[2] * 1.25) then
          begin
            Result.MeterNumerator := 5;
            Result.MeterConfidence01 := Clamp01((LMeterCorr[5] - Max(0.0, Max(LMeterCorr[4], LMeterCorr[3]))) * 2.4);
          end
          else if (LAlignedAll[0] > LMeanBin * 1.48) and
                  (LMeterCorr[6] >= 0.36) and (LMeterCorr[6] > LMeterCorr[4] * 1.35) and
                  (LMeterCorr[6] > LMeterCorr[2] * 1.25) then
          begin
            Result.MeterNumerator := 6;
            Result.MeterConfidence01 := Clamp01((LMeterCorr[6] - Max(0.0, LMeterCorr[4])) * 2.4);
          end
          else if (LAlignedAll[0] > LMeanBin * 1.48) and
                  (LMeterCorr[7] >= 0.38) and (LMeterCorr[7] > LMeterCorr[4] * 1.38) and
                  (LMeterCorr[7] > LMeterCorr[3] * 1.38) and (LMeterCorr[7] > LMeterCorr[2] * 1.25) then
          begin
            Result.MeterNumerator := 7;
            Result.MeterConfidence01 := Clamp01((LMeterCorr[7] - Max(0.0, Max(LMeterCorr[4], LMeterCorr[3]))) * 2.4);
          end;
        end;
      end;
    end;
  end;

  { RhythmicRest01: fraction of active-span 10 ms mid-band hops carrying genuine
    stop-time / staccato breathing pockets + peak-to-trough groove modulation depth }
  Result.RhythmicRest01 := 0.15;
  if LFxHops >= 32 then
  begin
    SetLength(LFxMidSorted, LFxHops);
    for LRestH := 0 to LFxHops - 1 do LFxMidSorted[LRestH] := LFxMidTot[LRestH];
    SortDoubles(LFxMidSorted, LFxHops);
    LRestMidP85 := PercentileSorted(LFxMidSorted, LFxHops, 0.85);
    LRestP20 := PercentileSorted(LFxMidSorted, LFxHops, 0.20);
    if LRestMidP85 > 1E-5 then
    begin
      LFirstActHop := -1;
      LLastActHop := -1;
      for LRestH := 0 to LFxHops - 1 do
        if LFxMidTot[LRestH] >= LRestMidP85 * 0.35 then
        begin
          if LFirstActHop < 0 then LFirstActHop := LRestH;
          LLastActHop := LRestH;
        end;
      if (LFirstActHop >= 0) and (LLastActHop - LFirstActHop >= 24) then
      begin
        LRestLowCnt := 0.0;
        LRestSpanCnt := LLastActHop - LFirstActHop + 1;
        for LRestH := LFirstActHop to LLastActHop do
          if LFxMidTot[LRestH] < LRestMidP85 * 0.34 then
            LRestLowCnt := LRestLowCnt + 1.0;
        LRestModDepth := Clamp01(((1.0 - LRestP20 / LRestMidP85) - 0.38) / 0.48);
        Result.RhythmicRest01 := Clamp01(
          0.68 * Clamp01((LRestLowCnt / LRestSpanCnt - 0.05) / 0.50) +
          0.32 * LRestModDepth);
      end;
    end;
  end;

  { 10. GuitarFuzz01 (amp-cab mid-wall saturation), CymbalWash01 (acoustic bronze wash),
        and universal CleanSpatialWash vs Distortion Grit01 discrimination }
  LCymFloor := Clamp01((LP30High / LP85High - 0.12) / 0.44);
  LCymPres := Clamp01((LAirRms / LBandTotalRms - 0.015) / 0.095);
  Result.CymbalWash01 := Clamp01(0.55 * LCymPres + 0.45 * LCymFloor * Clamp01(LCymPres * 1.8 + 0.10));

  LMidWall := Clamp01(
    ((LMidRms + LHighMidRms) / Max(1E-12, LSubRms + LLowBodyRms + LMidRms + LHighMidRms) - 0.28) / 0.36);
  LSubPenalty := Clamp01((0.68 - Result.SubWeight01) / 0.42);
  LDrivePenalty := 1.0 - 0.55 * Clamp01((Result.SubBeatDrive01 - 0.50) / 0.45);
  LBrightPresence := Clamp01((Result.Brightness01 - 0.18) / 0.46);

  { Compute preliminary GuitarFuzz01 BEFORE final Grit01 so genuine amp-cab fuzz
    walls (>= 0.32, e.g. stoner/doom rock) are never damped by LCleanSpatialWash,
    while wide clean stereo reverb/supersaw mixes (< 0.28) are cleanly protected. }
  LGritTerm := Clamp01((LRawGrit - 0.16) / 0.42);
  LGtrWall := Clamp01(
    (0.42 * LGritTerm + 0.30 * LMidWall + 0.18 * LBrightPresence + 0.10 * Result.CymbalWash01) *
    (0.38 + 0.62 * LSubPenalty) * LDrivePenalty *
    (1.0 - 0.76 * Clamp01((LRawPurity - 0.58) / 0.36)));

  { Universal clean spatial wash detector: wide mid stereo + sustained mid reverb tail +
    low guitar-amp wall + healthy crest/dynamic headroom. }
  LHeadroomCrest := Max(LMedCrest, 2.0 + 3.0 * Result.DynamicRange01);
  LCleanSpatialWash :=
    Clamp01((Result.MidStereoWidth01 - 0.34) / 0.34) *
    Clamp01((Result.MidSpaceTail01 - 0.36) / 0.34) *
    Clamp01((0.32 - LGtrWall) / 0.12) *
    Clamp01((LHeadroomCrest - 2.2) / 1.4);

  { Damp flatness-induced false distortion in Grit01 & restore HarmonicPurity01 when
    clean wide stereo reverb/supersaw wash is present (leaving real guitar fuzz untouched). }
  Result.Grit01 := Clamp01(LRawGrit * (1.0 - 0.60 * LCleanSpatialWash));
  Result.HarmonicPurity01 := Clamp01(LRawPurity + 0.48 * LCleanSpatialWash * (1.0 - LRawPurity));

  LGritTerm := Clamp01((Result.Grit01 - 0.16) / 0.42);
  Result.GuitarFuzz01 := Clamp01(
    (0.42 * LGritTerm + 0.30 * LMidWall + 0.18 * LBrightPresence + 0.10 * Result.CymbalWash01) *
    (0.38 + 0.62 * LSubPenalty) * LDrivePenalty *
    (1.0 - 0.76 * Clamp01((Result.HarmonicPurity01 - 0.58) / 0.36)));

  { Penalize raw fuzzy/compressed distortion wall masquerading as cavernous
    reverb tail, chorus modulation, or soft pad attacks while preserving genuine
    lush stereo reverb (high KeyDownBloom01 / high DynamicRange01) and clean synth pads (low Grit01). }
  Result.KeyDownBloom01 := Clamp01(
    LRawKeyBloom * (1.0 - 0.65 * Clamp01((Result.GuitarFuzz01 - 0.24) / 0.32)));
  LGritTerm := Max(
    Clamp01((Result.GuitarFuzz01 - 0.18) / 0.34) *
      Clamp01((Result.Grit01 - 0.30) / 0.34) *
      Clamp01((0.30 - Result.DynamicRange01) / 0.24),
    0.85 * Clamp01((0.12 - Result.DynamicRange01) / 0.10) *
      Clamp01((0.14 - Result.KeyDownBloom01) / 0.12) *
      Clamp01((Result.Grit01 - 0.18) / 0.28));
  Result.SpaceTail01 := Clamp01(
    (0.45 * LSpaceTail + 0.35 * LSpaceFloor + 0.20 * LSpaceWidth) *
    (1.0 - 0.45 * Max(0.0, Result.Grit01 - 0.42)) *
    (1.0 - 0.56 * LGritTerm * (1.0 - 0.55 * Result.KeyDownBloom01)));
  Result.MidSpaceTail01 := Clamp01(
    Result.MidSpaceTail01 *
    (1.0 - 0.65 * LGritTerm * (1.0 - 0.55 * Result.KeyDownBloom01)));
  Result.ModulationDepth01 := Clamp01(
    Result.ModulationDepth01 *
    (1.0 - 0.58 * LGritTerm * (1.0 - 0.50 * Result.KeyDownBloom01)));

  { 10b. Universal kick-to-midband rhythmic sidechain pumping measurement (10 ms M/S envelopes):
         detects genuine post-kick midband dip -> 110..200 ms recovery swell without genre shortcuts. }
  LPumpSum := 0.0;
  LPumpCnt := 0;
  if LFxHops >= 26 then
  begin
    H := 2;
    while H <= LFxHops - 22 do
    begin
      if (LFxLowM[H] > Max(0.014, LFxLowM[H - 2] * 1.42)) and
         (LFxLowM[H] >= LFxLowM[H - 1]) and (LFxLowM[H] >= LFxLowM[H + 1]) then
      begin
        LPumpAtKick := 0.5 * (LFxMidTot[H] + LFxMidTot[H + 1]);
        LPumpAfter := 0.25 * (LFxMidTot[H + 11] + LFxMidTot[H + 14] +
                              LFxMidTot[H + 17] + LFxMidTot[H + 20]);
        if (LPumpAtKick > 0.002) and (LPumpAfter > 0.002) then
        begin
          LPumpSum := LPumpSum + Clamp01(((LPumpAfter / LPumpAtKick) - 1.06) / 0.68);
          Inc(LPumpCnt);
        end;
        Inc(H, 12);
      end
      else
        Inc(H);
    end;
  end;
  if LPumpCnt >= 4 then
    Result.SidechainPump01 := Clamp01((LPumpSum / LPumpCnt) *
      (1.0 - 0.55 * Clamp01((Result.GuitarFuzz01 - 0.22) / 0.34)))
  else
    Result.SidechainPump01 := 0.0;

  { 11. Universal AttackSoftness01 (bowed/pad vs hammered/plucked/picked) & DrumPresence01
        (unpitched high-band snare/hat/cymbal bursts + rhythmic sub-kick pulse, attenuated for pure tonal audio).
        In loud compressed fuzz mixes (high LGritTerm), raw floor-to-peak mid ratio collapses even
        when pick & drum transients are sharp — rescue true transient bite via high-band flux & drum contrast. }
  LSharpness := Clamp01(
    0.55 * Clamp01((LMidFluxP90 / LMidFluxMed - 1.35) / 2.6) +
    0.45 * Result.Pluckiness01 +
    0.46 * LGritTerm * Max(Clamp01((LHighFluxP95 - 0.05) / 0.26), Result.DrumDynContrast01 * 0.80));
  Result.AttackSoftness01 := Clamp01(1.0 - LSharpness);

  LHighPerc := Clamp01((LAirRms / LBandTotalRms - 0.008) / 0.065) *
               Clamp01((LHighFluxP95 - 0.04) / 0.28);
  LPercDrive := Max(Result.SubBeatDrive01 * 0.85, Result.BassPulse01 * 0.75);
  { Low keys and sustained pads can have considerable bass weight and crest.
    Count those as drum evidence only to the extent that a pulse or a
    broadband percussion transient corroborates them. }
  LBassTrans := Clamp01((Result.SubWeight01 - 0.22) / 0.34) *
                Clamp01((Result.Punch01 - 0.14) / 0.38) *
                Clamp01(2.0 * Max(LPercDrive, Max(LHighPerc, Result.CymbalWash01)));
  LPurityDamp := (1.0 - 0.60 * Clamp01((Result.HarmonicPurity01 - 0.58) / 0.36)) *
                 (1.0 - 0.32 * Clamp01((Result.DynamicRange01 - 0.52) / 0.40));
  Result.DrumPresence01 := Clamp01(
    (0.78 * Max(Result.CymbalWash01, LHighPerc) +
     0.38 * LPercDrive +
     0.45 * LBassTrans) * LPurityDamp);

  { 12. Universal 4-band 12D physical timbre & auxiliary percussion fingerprinting }
  PopulateProfileBandTimbres(AClip, AHarmonic, APercussive, Result);

  Result.Valid := True;
  Result.TimbreFamily := ClassifyAcousticTimbreFamily(Result);
  ValidateAcousticProfile(Result);
  ReportWork(AProgress, 'acoustic_profile_measure', wuItems, LNumHops, LNumHops);
end;

function BlendAcousticProfiles(const AProfiles: TAcousticProfiles;
  const AWeights: array of Double): TAcousticProfile;
const
  CEchoBuckets: array[0..3] of Double = (0.50, 0.75, 1.00, 1.50);
var
  I, K, LBestBucket: Integer;
  LW, LSumW, LBestBucketW: Double;
  LB, LSub, LSpace, LWidth, LGrit, LPunch, LDrive, LBassP: Double;
  LPluck, LGFuzz, LCym, LPur, LSoft, LDrums, LDyn, LSwing: Double;
  LLowW, LMidW, LHighW, LMidSp, LBloom, LEchoS, LModD, LPumpD: Double;
  LDJitter, LDLay, LDHat16, LDDynC: Double;
  LTriFeel, LSyncop, LGallop, LRRest, LMeterConf, LC3, LC6: Double;
  LPhaseAcc: array[0..11] of Double;
  LBandPhaseAcc: array[0..2, 0..11] of Double;
  LPhaseW: Double;
  LMeterVotes: array[2..7] of Double;
  LBestMeter, LMeterIdx, LPIdx, LBIdx: Integer;
  LBestMeterW: Double;
  LEchoBucketW: array[0..3] of Double;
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
  LLowW := 0.0; LMidW := 0.0; LHighW := 0.0; LMidSp := 0.0;
  LBloom := 0.0; LEchoS := 0.0; LModD := 0.0; LPumpD := 0.0;
  LDJitter := 0.0; LDLay := 0.0; LDHat16 := 0.0; LDDynC := 0.0;
  LTriFeel := 0.0; LSyncop := 0.0; LGallop := 0.0; LRRest := 0.0;
  LMeterConf := 0.0; LC3 := 0.0; LC6 := 0.0; LPhaseW := 0.0;
  for LPIdx := 0 to 11 do
  begin
    LPhaseAcc[LPIdx] := 0.0;
    for LBIdx := 0 to 2 do LBandPhaseAcc[LBIdx, LPIdx] := 0.0;
  end;
  for LMeterIdx := 2 to 7 do LMeterVotes[LMeterIdx] := 0.0;
  for K := 0 to 3 do LEchoBucketW[K] := 0.0;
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
    if LSumW = 0.0 then Result.BandMeasurement := AProfiles[I].BandMeasurement
    else if Result.BandMeasurement <> AProfiles[I].BandMeasurement then
      Result.BandMeasurement := abmMixed;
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
    LLowW := LLowW + AProfiles[I].LowWidth01 * LW;
    LMidW := LMidW + AProfiles[I].MidStereoWidth01 * LW;
    LHighW := LHighW + AProfiles[I].HighAirWidth01 * LW;
    LMidSp := LMidSp + AProfiles[I].MidSpaceTail01 * LW;
    LBloom := LBloom + AProfiles[I].KeyDownBloom01 * LW;
    LEchoS := LEchoS + AProfiles[I].EchoStrength01 * LW;
    LModD := LModD + AProfiles[I].ModulationDepth01 * LW;
    LPumpD := LPumpD + AProfiles[I].SidechainPump01 * LW;
    LDJitter := LDJitter + AProfiles[I].DrumMicroJitter01 * LW;
    LDLay := LDLay + AProfiles[I].SnareLayback01 * LW;
    LDHat16 := LDHat16 + AProfiles[I].HatSubdiv16th01 * LW;
    LDDynC := LDDynC + AProfiles[I].DrumDynContrast01 * LW;
    K := NearestEchoBeatRatioIndex(AProfiles[I].EchoDelayBeatRatio);
    LEchoBucketW[K] := LEchoBucketW[K] + LW * Max(0.05, AProfiles[I].EchoStrength01);
    LCent := LCent + AProfiles[I].SpectralCentroidHz * LW;
    LRoll := LRoll + AProfiles[I].Rolloff85Hz * LW;
    LC2 := LC2 + AProfiles[I].EighthCoherence * LW;
    LC4 := LC4 + AProfiles[I].SixteenthCoherence * LW;
    LCB2 := LCB2 + AProfiles[I].BassEighthCoherence * LW;
    LC3 := LC3 + AProfiles[I].TripletCoherence * LW;
    LC6 := LC6 + AProfiles[I].SextupletCoherence * LW;
    LTriFeel := LTriFeel + AProfiles[I].TripletFeel01 * LW;
    LSyncop := LSyncop + AProfiles[I].Syncopation01 * LW;
    LGallop := LGallop + AProfiles[I].GallopFeel01 * LW;
    LRRest := LRRest + AProfiles[I].RhythmicRest01 * LW;
    LMeterConf := LMeterConf + AProfiles[I].MeterConfidence01 * LW;
    if AProfiles[I].MeterNumerator in [2..7] then
      LMeterVotes[AProfiles[I].MeterNumerator] :=
        LMeterVotes[AProfiles[I].MeterNumerator] + LW * (0.20 + AProfiles[I].MeterConfidence01);
    if AProfiles[I].HasBeatPhase then
    begin
      LPhaseW := LPhaseW + LW;
      for LPIdx := 0 to 11 do
      begin
        LPhaseAcc[LPIdx] := LPhaseAcc[LPIdx] + AProfiles[I].BeatPhaseProfile[LPIdx] * LW;
        for LBIdx := 0 to 2 do
          LBandPhaseAcc[LBIdx, LPIdx] := LBandPhaseAcc[LBIdx, LPIdx] + AProfiles[I].BandBeatPhase[LBIdx, LPIdx] * LW;
      end;
    end;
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
  Result.LowWidth01 := Clamp01(LLowW / LSumW);
  Result.MidStereoWidth01 := Clamp01(LMidW / LSumW);
  Result.HighAirWidth01 := Clamp01(LHighW / LSumW);
  Result.MidSpaceTail01 := Clamp01(LMidSp / LSumW);
  Result.KeyDownBloom01 := Clamp01(LBloom / LSumW);
  Result.EchoStrength01 := Clamp01(LEchoS / LSumW);
  Result.ModulationDepth01 := Clamp01(LModD / LSumW);
  Result.SidechainPump01 := Clamp01(LPumpD / LSumW);
  Result.DrumMicroJitter01 := Clamp01(LDJitter / LSumW);
  Result.SnareLayback01 := Clamp01(LDLay / LSumW);
  Result.HatSubdiv16th01 := Clamp01(LDHat16 / LSumW);
  Result.DrumDynContrast01 := Clamp01(LDDynC / LSumW);
  if Result.EchoStrength01 < 0.14 then
    Result.EchoDelayBeatRatio := 0.75
  else
  begin
    LBestBucket := 1;
    LBestBucketW := LEchoBucketW[1];
    for K := 0 to 3 do
      if LEchoBucketW[K] > LBestBucketW then
      begin
        LBestBucketW := LEchoBucketW[K];
        LBestBucket := K;
      end;
    Result.EchoDelayBeatRatio := CEchoBuckets[LBestBucket];
  end;
  Result.SpectralCentroidHz := LCent / LSumW;
  Result.Rolloff85Hz := LRoll / LSumW;
  Result.EighthCoherence := LC2 / LSumW;
  Result.SixteenthCoherence := LC4 / LSumW;
  Result.BassEighthCoherence := LCB2 / LSumW;
  Result.TripletCoherence := LC3 / LSumW;
  Result.SextupletCoherence := LC6 / LSumW;
  Result.TripletFeel01 := Clamp01(LTriFeel / LSumW);
  Result.Syncopation01 := Clamp01(LSyncop / LSumW);
  Result.GallopFeel01 := Clamp01(LGallop / LSumW);
  Result.RhythmicRest01 := Clamp01(LRRest / LSumW);
  Result.MeterConfidence01 := Clamp01(LMeterConf / LSumW);
  LBestMeter := 4;
  LBestMeterW := LMeterVotes[4];
  for LMeterIdx := 2 to 7 do
    if LMeterVotes[LMeterIdx] > LBestMeterW then
    begin
      LBestMeterW := LMeterVotes[LMeterIdx];
      LBestMeter := LMeterIdx;
    end;
  Result.MeterNumerator := LBestMeter;
  if LPhaseW > 1E-12 then
  begin
    Result.HasBeatPhase := True;
    for LPIdx := 0 to 11 do
    begin
      Result.BeatPhaseProfile[LPIdx] := Clamp01(LPhaseAcc[LPIdx] / LPhaseW);
      for LBIdx := 0 to 2 do
        Result.BandBeatPhase[LBIdx, LPIdx] := Clamp01(LBandPhaseAcc[LBIdx, LPIdx] / LPhaseW);
    end;
  end;

  if (Result.SextupletCoherence >= 11.0) and (Result.TripletFeel01 >= 0.42) and
     (Result.SubBeatDrive01 >= 0.34) and
     ((not Result.HasBeatPhase) or
      (((Result.BeatPhaseProfile[2] + Result.BeatPhaseProfile[10]) >= 0.72) and
       ((Result.BeatPhaseProfile[2] + Result.BeatPhaseProfile[10]) >=
        (Result.BeatPhaseProfile[4] + Result.BeatPhaseProfile[8]) * 0.55))) then
    Result.PulseSubdivision := 6
  else if (Result.TripletFeel01 >= 0.42) or
          ((Result.TripletFeel01 >= 0.30) and
           (Result.TripletCoherence >= 3.2) and
           (Result.TripletCoherence > Result.EighthCoherence * 1.18) and
           (Result.TripletCoherence > Result.SixteenthCoherence * 0.85) and
           ((not Result.HasBeatPhase) or
            ((Result.BeatPhaseProfile[4] + Result.BeatPhaseProfile[8]) >=
             Result.BeatPhaseProfile[6] * 1.05))) then
    Result.PulseSubdivision := 3
  else if (Result.SixteenthCoherence >= 16.0) and (Result.SubBeatDrive01 >= 0.38) then
    Result.PulseSubdivision := 4
  else if (Result.EighthCoherence >= 2.2) or (Result.BassEighthCoherence >= 5.0) or
          (Result.BassPulse01 >= 0.25) or (Result.GallopFeel01 >= 0.40) then
    Result.PulseSubdivision := 2
  else
    Result.PulseSubdivision := 1;
  Result.TimbreFamily := ClassifyAcousticTimbreFamily(Result);
  PopulateBlendedBandTimbres(AProfiles, AWeights, Result);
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
    6: LDrive := 'sextuplet 6x drive';
    4: LDrive := '16th sub-beat drive';
    3: LDrive := 'triplet 12/8 groove';
    2: LDrive := '8th groove pulse';
  else
    LDrive := 'open sustained pulse';
  end;
  if AProfile.MeterNumerator <> 4 then
    LDrive := LDrive + Format(' (%d/4)', [AProfile.MeterNumerator]);

  Result := Format('%s | %s | %s | %s (B:%d%% Sub:%d%% Sp:%d%% Grit:%d%% Plk:%d%% Gtr:%d%% Cym:%d%% Pur:%d%% Soft:%d%% Dr:%d%% Dyn:%d%% Drive:%d%% Tri:%d%% Sync:%d%% Gal:%d%% Rest:%d%% MidW:%d%% MidSp:%d%% Blm:%d%% Echo:%d%%@%.2f Mod:%d%% DJit:%d%% Lay:%d%% H16:%d%% DC:%d%%)',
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
     Round(AProfile.SubBeatDrive01 * 100),
     Round(AProfile.TripletFeel01 * 100),
     Round(AProfile.Syncopation01 * 100),
     Round(AProfile.GallopFeel01 * 100),
     Round(AProfile.RhythmicRest01 * 100),
     Round(AProfile.MidStereoWidth01 * 100),
     Round(AProfile.MidSpaceTail01 * 100),
     Round(AProfile.KeyDownBloom01 * 100),
     Round(AProfile.EchoStrength01 * 100),
     AProfile.EchoDelayBeatRatio,
     Round(AProfile.ModulationDepth01 * 100),
     Round(AProfile.DrumMicroJitter01 * 100),
     Round(AProfile.SnareLayback01 * 100),
     Round(AProfile.HatSubdiv16th01 * 100),
     Round(AProfile.DrumDynContrast01 * 100)]);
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
  CPolyMinBpm = 68.0;
  CPolyMaxBpm = 178.0;
var
  LRate, LCh, LFrames, LHop, LWin, LHops, H, I, LMaxLag, L, LSteps, S, M, LH0, LH1: Integer;
  LLowAlpha, LHighAlpha, LLow250Alpha, LHigh1400Alpha: Double;
  LLowState, LHighLpState, LLow250State, LHigh1400LpState, LMono, LHighS, LHigh1400S, LW2: Double;
  LLogF, LLogL, LLogH, LLogL250, LLogH1400: Double;
  LMonoSq, LLowSq, LHighSq, LLow250Sq, LHigh1400Sq: Double;
  LPrevFull, LPrevLow, LPrevHigh, LPrevLow250, LPrevHigh1400: Double;
  LFlux, LFullFlux, LLow250Flux, LHigh1400Flux: array of Double;
  LAutoCorr, LAutoFull, LAutoLow, LAutoHigh: array of Double;
  LHannSq, LFullEArr, LLowEArr, LHighEArr, LLow250EArr, LHigh1400EArr: array of Double;
  LMean, LVar, LSum, LHopSec, LFluxActivity: Double;
  LBpm, LPeakBpm, LPeakWeighted, LPeakRaw, LRaw, LWeighted, LBaseSum, LBaseMean: Double;
  LRefineStart, LRefineBpm, LRefineWeighted, LRefineRaw: Double;
  LBestCandBpm, LBestCandScore, LBestCandRaw, LMaxCandScore, LCScoreNorm: Double;
  LFallbackBpm, LFallbackScore, LCandBpm, LCandScore, LTestBpm: Double;
  LDoubleBpm, LHalfBpm, LR1Main, LR1Double, LR1Half, LCombDouble, LCombHalf: Double;
  LPeakBarLock, LTestBarLock: Double;
  LMult: array[0..2] of Double;

  procedure ComputeBandAutocorr(var ASeries: array of Double; var AOut: array of Double);
  var
    K, Lg: Integer;
    LMn, LVr, LSm: Double;
  begin
    AOut[0] := 1.0;
    LMn := 0.0;
    for K := 0 to LHops - 1 do
      LMn := LMn + ASeries[K];
    LMn := LMn / LHops;
    LVr := 0.0;
    for K := 0 to LHops - 1 do
    begin
      ASeries[K] := ASeries[K] - LMn;
      LVr := LVr + ASeries[K] * ASeries[K];
    end;
    LVr := LVr / LHops;
    if LVr <= 1E-12 then
    begin
      for Lg := 1 to LMaxLag do
        AOut[Lg] := 0.0;
      Exit;
    end;
    for Lg := 1 to LMaxLag do
    begin
      LSm := 0.0;
      for K := 0 to LHops - Lg - 1 do
        LSm := LSm + ASeries[K] * ASeries[K + Lg];
      AOut[Lg] := LSm / ((LHops - Lg) * LVr);
    end;
  end;

  function InterpArr(const AArr: array of Double; const ALagF: Double): Double;
  var
    LIdx: Integer;
    LFrac: Double;
  begin
    if (ALagF < 1.0) or (ALagF >= LMaxLag) then Exit(0.0);
    LIdx := Floor(ALagF);
    LFrac := ALagF - LIdx;
    Result := AArr[LIdx] * (1.0 - LFrac) + AArr[LIdx + 1] * LFrac;
  end;

  function InterpCorr(const ALagF: Double): Double;
  begin
    Result := InterpArr(LAutoCorr, ALagF);
  end;

  { Universal 4-beat bar-lock score combining 4-beat bar repetition R4 and 2-beat
    half-bar repetition R2 across Full, Low (<250 Hz), and High/Snare (>1.4 kHz)
    bands, modulated by 4-beat vs 3-beat bar-closure contrast so true 4-beat bars
    dominate 3:4 / 4:3 polymetric subharmonics without genre assumptions. }
  function BarLockScore(const ABpm: Double): Double;
  var
    LLag1, LR4F, LR4L, LR4H, LR2F, LR2L, LR2H, LR3F, LR3L, LR3H: Double;
    LR4, LR2, LR3, LBarContrast: Double;
  begin
    if (ABpm < 45.0) or (ABpm > 200.0) then Exit(0.0);
    LLag1 := 60.0 / (ABpm * LHopSec);
    if LLag1 * 4.0 >= LMaxLag then Exit(0.0);
    LR4F := Max(0.0, InterpArr(LAutoFull, LLag1 * 4.0));
    LR4L := Max(0.0, InterpArr(LAutoLow,  LLag1 * 4.0));
    LR4H := Max(0.0, InterpArr(LAutoHigh, LLag1 * 4.0));
    LR2F := Max(0.0, InterpArr(LAutoFull, LLag1 * 2.0));
    LR2L := Max(0.0, InterpArr(LAutoLow,  LLag1 * 2.0));
    LR2H := Max(0.0, InterpArr(LAutoHigh, LLag1 * 2.0));
    LR3F := Max(0.0, InterpArr(LAutoFull, LLag1 * 3.0));
    LR3L := Max(0.0, InterpArr(LAutoLow,  LLag1 * 3.0));
    LR3H := Max(0.0, InterpArr(LAutoHigh, LLag1 * 3.0));
    LR4 := 0.35 * LR4F + 0.30 * LR4L + 0.35 * LR4H;
    LR2 := 0.35 * LR2F + 0.30 * LR2L + 0.35 * LR2H;
    LR3 := 0.35 * LR3F + 0.30 * LR3L + 0.35 * LR3H;
    LBarContrast := Clamp01((LR4 - LR3 + 0.04) / 0.22);
    Result := (0.72 * LR4 + 0.28 * LR2) * (0.22 + 0.78 * LBarContrast);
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

  procedure RefineAround(const ACenterBpm: Double; out AOutBpm, AOutRaw, AOutWeighted: Double;
    const AMaxCap: Double = CMaxBpm);
  var
    K: Integer;
    LProbe, LPRaw, LPW: Double;
  begin
    AOutBpm := Max(CMinBpm, Min(AMaxCap, ACenterBpm));
    AOutRaw := EvalRawComb(AOutBpm);
    AOutWeighted := AOutRaw * TempoPrior(AOutBpm);
    LRefineStart := Max(CMinBpm, ACenterBpm - 0.5);
    for K := 0 to 10 do
    begin
      LProbe := Min(AMaxCap, LRefineStart + K * 0.1);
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

  { A pulse can be clearer at the end of a repeating figure than at
    its midpoint. Test the existing peak and its compound-meter rivals
    against both bands. Allow one hop of onset uncertainty per band
    and up to a quarter beat of drift over a three- or four-beat figure.
    This resolves a clock only. It does not label the time signature. }
  procedure CheckRepeatedPulse(var AEstimate: Double);
  var
    LFamily, LBeat, LBeats, LCycle, LBest, LFrom, LTo: Integer;
    LCenter, LBeatSupport, LCycleSupport, LBestSupport, LSupport: Double;

    function CommonPeak(const ALag: Integer): Double;
    begin
      Result := Min(LAutoCorr[ALag],
        Min(Max(LAutoLow[ALag - 1], Max(LAutoLow[ALag], LAutoLow[ALag + 1])),
            Max(LAutoHigh[ALag - 1], Max(LAutoHigh[ALag], LAutoHigh[ALag + 1]))));
    end;

  begin
    if (AConfidence < 0.08) or (AConfidence >= 0.25) then Exit;
    LBest := 0;
    LBestSupport := 0;
    for LFamily := 0 to 2 do
    begin
      LCenter := 60.0 / (LPeakBpm * LHopSec);
      case LFamily of
        1: LCenter := LCenter * 1.5;
        2: LCenter := LCenter / 1.5;
      end;
      for LBeat := Round(LCenter) - 2 to Round(LCenter) + 2 do
      begin
        if (LBeat < Ceil(60.0 / (CMaxBpm * LHopSec))) or
           (LBeat > Floor(60.0 / (CMinBpm * LHopSec))) or (LBeat >= LMaxLag) then Continue;
        LBeatSupport := CommonPeak(LBeat);
        if LBeatSupport < 0.08 then Continue;
        for LBeats := 3 to 4 do
        begin
          LFrom := LBeat * LBeats - LBeat div 4;
          LTo := Min(Min(LMaxLag - 1, LHops div 3), LBeat * LBeats + LBeat div 4);
          for LCycle := LFrom to LTo do
          begin
            LCycleSupport := CommonPeak(LCycle);
            if LCycleSupport < 0.08 then Continue;
            LSupport := LBeatSupport * LCycleSupport;
            if LSupport <= LBestSupport then Continue;
            LBestSupport := LSupport;
            LBest := LBeat;
          end;
        end;
      end;
    end;
    { The lag search can distinguish a rival pulse, but not refine
      timing within its own two-hop search radius. Keep the finer
      external estimate there so later octave checks see the same grid. }
    if (LBest = 0) or (Abs(60.0 / (AEstimate * LHopSec) - LBest) <= 2.0) then Exit;
    AEstimate := 60.0 / (LBest * LHopSec);
    { Corroboration can settle an ambiguity, never increase confidence. }
    AConfidence := Min(AConfidence, Clamp01((EvalRawComb(AEstimate) - Max(0.0, LBaseMean)) *
      1.85) * LFluxActivity);
  end;

  function TryPromotePolymetricCandidate(var ABpm, ARaw, AWeighted: Double;
    const ARatio: Double): Boolean;
  var
    LAltBpm, LLagAlt, LR1Alt, LR2Alt, LBarMain, LBarAlt: Double;
    LRefB, LRefR, LRefW: Double;
  begin
    Result := False;
    LAltBpm := ABpm * ARatio;
    if (LAltBpm < CPolyMinBpm) or (LAltBpm > CPolyMaxBpm) then Exit;
    LLagAlt := 60.0 / (LAltBpm * LHopSec);
    if LLagAlt * 4.0 >= LMaxLag then Exit;
    LR1Alt := Max(0.0, InterpCorr(LLagAlt));
    LR2Alt := Max(0.0, InterpCorr(LLagAlt * 2.0));
    if (LR1Alt < 0.14) or (LR2Alt < 0.16) then Exit;
    LBarMain := BarLockScore(ABpm);
    LBarAlt := BarLockScore(LAltBpm);
    if (LBarAlt >= 0.26) and (LBarAlt >= LBarMain * 1.40) then
    begin
      RefineAround(LAltBpm, LRefB, LRefR, LRefW, CPolyMaxBpm);
      if (BarLockScore(LRefB) >= 0.26) and (BarLockScore(LRefB) >= LBarMain * 1.40) then
      begin
        ABpm := LRefB;
        ARaw := LRefR;
        AWeighted := LRefW;
        Result := True;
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
  SetLength(LLow250EArr, LHops);
  SetLength(LHigh1400EArr, LHops);
  for H := 0 to LHops - 1 do
  begin
    LFullEArr[H] := 0.0;
    LLowEArr[H] := 0.0;
    LHighEArr[H] := 0.0;
    LLow250EArr[H] := 0.0;
    LHigh1400EArr[H] := 0.0;
  end;

  LLowAlpha := 1.0 - Exp(-2.0 * Pi * Min(160.0, LRate * 0.44) / LRate);
  LHighAlpha := 1.0 - Exp(-2.0 * Pi * Min(1800.0, LRate * 0.44) / LRate);
  LLow250Alpha := 1.0 - Exp(-2.0 * Pi * Min(250.0, LRate * 0.44) / LRate);
  LHigh1400Alpha := 1.0 - Exp(-2.0 * Pi * Min(1400.0, LRate * 0.44) / LRate);
  LLowState := 0.0;
  LHighLpState := 0.0;
  LLow250State := 0.0;
  LHigh1400LpState := 0.0;
  for I := 0 to LFrames - 1 do
  begin
    if LCh = 2 then
      LMono := 0.5 * (AClip.SampleAt(I, 0) + AClip.SampleAt(I, 1))
    else
      LMono := AClip.SampleAt(I, 0);
    LLowState := LLowState + LLowAlpha * (LMono - LLowState);
    LHighLpState := LHighLpState + LHighAlpha * (LMono - LHighLpState);
    LLow250State := LLow250State + LLow250Alpha * (LMono - LLow250State);
    LHigh1400LpState := LHigh1400LpState + LHigh1400Alpha * (LMono - LHigh1400LpState);
    LHighS := LMono - LHighLpState;
    LHigh1400S := LMono - LHigh1400LpState;
    LMonoSq := LMono * LMono;
    LLowSq := LLowState * LLowState;
    LHighSq := LHighS * LHighS;
    LLow250Sq := LLow250State * LLow250State;
    LHigh1400Sq := LHigh1400S * LHigh1400S;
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
      LLow250EArr[H] := LLow250EArr[H] + LLow250Sq * LW2;
      LHigh1400EArr[H] := LHigh1400EArr[H] + LHigh1400Sq * LW2;
    end;
  end;

  SetLength(LFlux, LHops);
  SetLength(LFullFlux, LHops);
  SetLength(LLow250Flux, LHops);
  SetLength(LHigh1400Flux, LHops);
  LPrevFull := 0.0;
  LPrevLow := 0.0;
  LPrevHigh := 0.0;
  LPrevLow250 := 0.0;
  LPrevHigh1400 := 0.0;
  for H := 0 to LHops - 1 do
  begin
    LLogF := Ln(1.0 + 35.0 * Sqrt(2.0 * LFullEArr[H] / LWin));
    LLogL := Ln(1.0 + 35.0 * Sqrt(2.0 * LLowEArr[H] / LWin));
    LLogH := Ln(1.0 + 35.0 * Sqrt(2.0 * LHighEArr[H] / LWin));
    LLogL250 := Ln(1.0 + 35.0 * Sqrt(2.0 * LLow250EArr[H] / LWin));
    LLogH1400 := Ln(1.0 + 35.0 * Sqrt(2.0 * LHigh1400EArr[H] / LWin));
    if H = 0 then
    begin
      LFlux[0] := 0.0;
      LFullFlux[0] := 0.0;
      LLow250Flux[0] := 0.0;
      LHigh1400Flux[0] := 0.0;
    end
    else
    begin
      LFullFlux[H] := Max(0.0, LLogF - LPrevFull);
      LLow250Flux[H] := Max(0.0, LLogL250 - LPrevLow250);
      LHigh1400Flux[H] := Max(0.0, LLogH1400 - LPrevHigh1400);
      LFlux[H] := 0.50 * LFullFlux[H] +
                  0.30 * Max(0.0, LLogL - LPrevLow) +
                  0.20 * Max(0.0, LLogH - LPrevHigh);
    end;
    LPrevFull := LLogF;
    LPrevLow := LLogL;
    LPrevHigh := LLogH;
    LPrevLow250 := LLogL250;
    LPrevHigh1400 := LLogH1400;
  end;

  { Extend autocorrelation horizon cleanly to >= 380 hops (3.80 s) so full 4-beat
    bar periods down to 63 BPM (and 55 BPM when clip is long enough) resolve cleanly. }
  LMaxLag := Min(LHops - 4, Max(380, Ceil(4.0 * 60.0 / (CMinBpm * LHopSec)) + 4));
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
  SetLength(LAutoFull, LMaxLag + 1);
  SetLength(LAutoLow, LMaxLag + 1);
  SetLength(LAutoHigh, LMaxLag + 1);
  ComputeBandAutocorr(LFullFlux, LAutoFull);
  ComputeBandAutocorr(LLow250Flux, LAutoLow);
  ComputeBandAutocorr(LHigh1400Flux, LAutoHigh);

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

  { 4:3 / 3:4 polymetric bar-period arbiter: when a 3-over-4 pulse (e.g. 90 BPM)
    splits a true 4-beat bar (e.g. 2.000 s = 4 x 500 ms at 120 BPM = 3 x 667 ms at
    90 BPM), promote the true 4-beat bar-locked tempo when BarLockScore dominates
    by >= 1.40x with verified 1-beat & 2-beat pulse support. }
  if not TryPromotePolymetricCandidate(LPeakBpm, LPeakRaw, LPeakWeighted, 4.0 / 3.0) then
    TryPromotePolymetricCandidate(LPeakBpm, LPeakRaw, LPeakWeighted, 3.0 / 4.0);

  AConfidence := Clamp01((LPeakRaw - Max(0.0, LBaseMean)) * 1.85) * LFluxActivity;
  if (LPeakRaw < 0.08) or (AConfidence < 0.08) then
  begin
    Result := LFallbackBpm;
    CheckRepeatedPulse(Result);
    Exit;
  end;

  { Score external beat candidates (and their 0.5x/2x octave partners) against the
    full-window curve; only candidates genuinely supported across the full window
    can refine or win over the full-window autocorrelation peak, and never by
    reverting a strongly bar-locked 4:3/3:4 resolution back to its polymetric alias. }
  LBestCandBpm := LPeakBpm;
  LBestCandScore := LPeakWeighted;
  LBestCandRaw := LPeakRaw;
  LPeakBarLock := BarLockScore(LPeakBpm);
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
      if (LTestBpm < CMinBpm) or (LTestBpm > CPolyMaxBpm) then Continue;
      if (LTestBpm < 84.0) and (Abs(LPeakBpm - LTestBpm * 2.0) <= 6.0) then Continue;
      if ((Abs(LTestBpm - LPeakBpm * 0.75) <= 4.5) or
          (Abs(LTestBpm - LPeakBpm * (4.0 / 3.0)) <= 4.5)) and
         (LPeakBarLock >= 0.26) then
      begin
        LTestBarLock := BarLockScore(LTestBpm);
        if LPeakBarLock >= LTestBarLock * 1.40 then Continue;
      end;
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

  { Re-check polymetric bar lock if an external candidate overrode LPeakBpm }
  if Abs(LBestCandBpm - LPeakBpm) > 1.0 then
  begin
    if not TryPromotePolymetricCandidate(LBestCandBpm, LBestCandRaw, LBestCandScore, 4.0 / 3.0) then
      TryPromotePolymetricCandidate(LBestCandBpm, LBestCandRaw, LBestCandScore, 3.0 / 4.0);
  end;

  Result := LBestCandBpm;
  AConfidence := Clamp01((Max(LPeakRaw, LBestCandRaw) - Max(0.0, LBaseMean)) * 1.85) * LFluxActivity;
  CheckRepeatedPulse(Result);
end;

function MeasureBarFxObservations(const AClip: TAudioClip;
  const ABaseTempoMicroseconds: Integer;
  const ABarCount: Integer;
  const AEchoDelayBeatRatio: Double): TBarFxObservations;
var
  LRate, LCh, LFrames, LHop, LHops, H, I, B, K, LBarStart, LBarEnd, LBarLen: Integer;
  LHopSec, LEnvRateHz, LBeatSec, LBeatHops, LBarHops, LEchoRatio: Double;
  LA180, LA250, LA800, LA1400, LA2500, LA3500, LA4500, LA6000: Double;
  LM180a, LM180b, LM250, LM800a, LM800b, LM1400, LM2500, LM3500, LM4500, LM6000: Double;
  LS250, LS1400, LS2500, LS3500, LS6000: Double;
  LLeft, LRight, LMidS, LSideS, LMMid, LSMid, LMEcho, LSEcho: Double;
  LSnareM, LSnareS, LHiMid, LHiMidHp: Double;
  LHopFullE, LHopLowE, LHopMidME, LHopMidSE, LHopEchoME, LHopEchoSE: Double;
  LHopSnareME, LHopSnareSE, LHopHiMidE, LHopPeak: Double;
  LFullEnv, LLowEnv, LMidM, LMidSArr, LMidTot, LSideRatio: array of Double;
  LEchoM, LEchoS, LSnareM_Arr, LSnareS_Arr, LSnareTot, LHiMidEnv: array of Double;
  LHopPeakArr, LMidFlux, LSnareFlux: array of Double;
  LEchoMFlx, LEchoSFlx, LLowFlx, LSRModBP, LAmpModBP: array of Double;
  LGlobalRmsSorted, LBarMidSorted, LBarRmsSorted, LBarCrestSorted, LBarMidFluxSorted, LBarSnareFluxSorted: array of Double;
  LGlobalActCnt, LBarActCnt, LBarCrestCnt, LBarPeakCnt, LBarSnareCnt, LPad, LWinStart, LWinEnd, LWinLen: Integer;
  LGlobalP85Rms, LPrevLogMid, LPrevLogSnare, LLogM, LLogS: Double;
  LAModFast, LAModSlow, LSRFast, LSRSlow, LAmpFast, LAmpSlow: Double;
  LBarFullSq, LBarLowSq, LBarMidMSq, LBarMidSSq, LBarEchoMSq, LBarEchoSSq, LBarHiMidSq, LBarSnareMSq, LBarSnareSSq: Double;
  LBarRms, LBarMidWidth, LBarSnareWidth, LBarMidP20, LBarMidP85, LBarMidFluxP90, LBarSnareFluxP90: Double;
  LBarMidFloor, LBarMidTailSum, LBarBloomSum, LBarMidTailRet, LBarRawBloom: Double;
  LOnM, LOnS, LOnTot, LTlM, LTlS, LTlTot, LOnSR, LTlSR, LBloomSide, LBloomSwell, LBloomSust: Double;
  LBarSnareTailSum, LBarSnareDropSum, LSnOn, LSnTl, LSnTailAvg, LSnDropAvg: Double;
  LWinPeak40, LWinSq40, LWinRms40, LBarMedCrest, LBarRmsP15, LBarRmsP95, LBarDynDb, LBarDynComp: Double;
  LBarHiMidRatio, LBarSubRatio, LBarMidWall, LBarGritDens, LBarGritComp, LBarRawGrit, LBarFuzzWall: Double;
  LBarCleanWash, LBarHeadroomCrest: Double;
  LBarModSRSq, LBarModAmpSq, LBarModSRSum, LBarModAmpSum: Double;
  LBarModSRRms, LBarModAmpRms, LBarMod01: Double;
  LLagC, LLagProbe, LLagOffLo, LLagOffHi, LModCnt, LTailEnd: Integer;
  LRMid, LRSide, LRLow, LRBaseM, LRBaseS, LMidEcho, LSideEcho, LMidClean, LMidPres, LLowDom, LKickLeak: Double;
begin
  Result := nil;
  if (AClip = nil) or (ABarCount < 1) or (ABaseTempoMicroseconds < 200000) or
     (ABaseTempoMicroseconds > 2000000) then
    Exit;
  LRate := AClip.SampleRate;
  LCh := AClip.Channels;
  LFrames := AClip.FrameCount;
  if (LRate < 8000) or (LRate > 192000) or not (LCh in [1, 2]) or (LFrames < 1) then
    Exit;

  SetLength(Result, ABarCount);
  for B := 0 to ABarCount - 1 do
    Result[B] := Default(TBarFxObservation);

  if IsNan(AEchoDelayBeatRatio) or IsInfinite(AEchoDelayBeatRatio) or
     (AEchoDelayBeatRatio < 0.25) or (AEchoDelayBeatRatio > 2.0) then
    LEchoRatio := 0.75
  else
    LEchoRatio := AEchoDelayBeatRatio;

  LHop := Max(64, LRate div 100); // ~10 ms resolution
  LHops := LFrames div LHop;
  if LHops < 8 then Exit;
  LHopSec := LHop / LRate;
  LEnvRateHz := LRate / LHop;
  LBeatSec := ABaseTempoMicroseconds / 1000000.0;
  LBeatHops := LBeatSec / LHopSec;
  LBarHops := 4.0 * LBeatHops;
  if LBarHops < 8.0 then Exit;

  SetLength(LFullEnv, LHops);
  SetLength(LLowEnv, LHops);
  SetLength(LMidM, LHops);
  SetLength(LMidSArr, LHops);
  SetLength(LMidTot, LHops);
  SetLength(LSideRatio, LHops);
  SetLength(LEchoM, LHops);
  SetLength(LEchoS, LHops);
  SetLength(LSnareM_Arr, LHops);
  SetLength(LSnareS_Arr, LHops);
  SetLength(LSnareTot, LHops);
  SetLength(LHiMidEnv, LHops);
  SetLength(LHopPeakArr, LHops);
  SetLength(LMidFlux, LHops);
  SetLength(LSnareFlux, LHops);
  SetLength(LGlobalRmsSorted, LHops);

  LA180 := 1.0 - Exp(-2.0 * Pi * Min(180.0, LRate * 0.44) / LRate);
  LA250 := 1.0 - Exp(-2.0 * Pi * Min(250.0, LRate * 0.44) / LRate);
  LA800 := 1.0 - Exp(-2.0 * Pi * Min(800.0, LRate * 0.44) / LRate);
  LA1400 := 1.0 - Exp(-2.0 * Pi * Min(1400.0, LRate * 0.44) / LRate);
  LA2500 := 1.0 - Exp(-2.0 * Pi * Min(2500.0, LRate * 0.44) / LRate);
  LA3500 := 1.0 - Exp(-2.0 * Pi * Min(3500.0, LRate * 0.44) / LRate);
  LA4500 := 1.0 - Exp(-2.0 * Pi * Min(4500.0, LRate * 0.44) / LRate);
  LA6000 := 1.0 - Exp(-2.0 * Pi * Min(6000.0, LRate * 0.44) / LRate);

  LM180a := 0.0; LM180b := 0.0;
  LM250 := 0.0; LM800a := 0.0; LM800b := 0.0; LM1400 := 0.0; LM2500 := 0.0;
  LM3500 := 0.0; LM4500 := 0.0; LM6000 := 0.0;
  LS250 := 0.0; LS1400 := 0.0; LS2500 := 0.0; LS3500 := 0.0; LS6000 := 0.0;
  LPrevLogMid := 0.0;
  LPrevLogSnare := 0.0;
  LGlobalActCnt := 0;

  { Single O(N) sample pass generating 10 ms stereo M/S multi-band envelopes }
  for H := 0 to LHops - 1 do
  begin
    LHopFullE := 0.0; LHopLowE := 0.0;
    LHopMidME := 0.0; LHopMidSE := 0.0;
    LHopEchoME := 0.0; LHopEchoSE := 0.0;
    LHopSnareME := 0.0; LHopSnareSE := 0.0;
    LHopHiMidE := 0.0;
    LHopPeak := 0.0;
    for I := 0 to LHop - 1 do
    begin
      LLeft := AClip.SampleAt(H * LHop + I, 0);
      if LCh = 2 then
      begin
        LRight := AClip.SampleAt(H * LHop + I, 1);
        LMidS := 0.5 * (LLeft + LRight);
        LSideS := 0.5 * (LLeft - LRight);
      end
      else
      begin
        LMidS := LLeft;
        LSideS := 0.0;
      end;

      if Abs(LMidS) > LHopPeak then LHopPeak := Abs(LMidS);
      LHopFullE := LHopFullE + LMidS * LMidS;

      LM180a := LM180a + LA180 * (LMidS - LM180a);
      LM180b := LM180b + LA180 * (LM180a - LM180b);
      LM250 := LM250 + LA250 * (LMidS - LM250);
      LM1400 := LM1400 + LA1400 * (LMidS - LM1400);
      LM2500 := LM2500 + LA2500 * (LMidS - LM2500);
      LM3500 := LM3500 + LA3500 * (LMidS - LM3500);
      LM4500 := LM4500 + LA4500 * (LMidS - LM4500);
      LM6000 := LM6000 + LA6000 * (LMidS - LM6000);
      { 2-pole high-pass at 800 Hz on <4500 Hz band suppresses dark <300 Hz warmth
        at 12 dB/oct so clean dark keys/bass never register as upper-mid saturation. }
      LM800a := LM800a + LA800 * (LM4500 - LM800a);
      LHiMidHp := LM4500 - LM800a;
      LM800b := LM800b + LA800 * (LHiMidHp - LM800b);
      LHiMid := LHiMidHp - LM800b;

      LMMid := LM2500 - LM250;
      LMEcho := LM3500 - LM250;
      LSnareM := LM6000 - LM1400;

      LHopLowE := LHopLowE + LM180b * LM180b;
      LHopMidME := LHopMidME + LMMid * LMMid;
      LHopEchoME := LHopEchoME + LMEcho * LMEcho;
      LHopSnareME := LHopSnareME + LSnareM * LSnareM;
      LHopHiMidE := LHopHiMidE + LHiMid * LHiMid;

      if LCh = 2 then
      begin
        LS250 := LS250 + LA250 * (LSideS - LS250);
        LS1400 := LS1400 + LA1400 * (LSideS - LS1400);
        LS2500 := LS2500 + LA2500 * (LSideS - LS2500);
        LS3500 := LS3500 + LA3500 * (LSideS - LS3500);
        LS6000 := LS6000 + LA6000 * (LSideS - LS6000);
        LSMid := LS2500 - LS250;
        LSEcho := LS3500 - LS250;
        LSnareS := LS6000 - LS1400;
        LHopMidSE := LHopMidSE + LSMid * LSMid;
        LHopEchoSE := LHopEchoSE + LSEcho * LSEcho;
        LHopSnareSE := LHopSnareSE + LSnareS * LSnareS;
      end;
    end;

    LFullEnv[H] := Sqrt(LHopFullE / LHop);
    LLowEnv[H] := Sqrt(LHopLowE / LHop);
    LMidM[H] := Sqrt(LHopMidME / LHop);
    LMidSArr[H] := Sqrt(LHopMidSE / LHop);
    LMidTot[H] := Sqrt((LHopMidME + LHopMidSE) / LHop);
    if (LCh = 2) and (LHopMidME + LHopMidSE > 1E-12) then
      LSideRatio[H] := Sqrt(LHopMidSE / (LHopMidME + LHopMidSE))
    else
      LSideRatio[H] := 0.0;
    LEchoM[H] := Sqrt(LHopEchoME / LHop);
    LEchoS[H] := Sqrt(LHopEchoSE / LHop);
    LSnareM_Arr[H] := Sqrt(LHopSnareME / LHop);
    LSnareS_Arr[H] := Sqrt(LHopSnareSE / LHop);
    LSnareTot[H] := Sqrt((LHopSnareME + LHopSnareSE) / LHop);
    LHiMidEnv[H] := Sqrt(LHopHiMidE / LHop);
    LHopPeakArr[H] := LHopPeak;

    if LFullEnv[H] > 0.002 then
    begin
      LGlobalRmsSorted[LGlobalActCnt] := LFullEnv[H];
      Inc(LGlobalActCnt);
    end;

    LLogM := Ln(1.0 + 35.0 * LMidTot[H]);
    LLogS := Ln(1.0 + 35.0 * LSnareTot[H]);
    if H = 0 then
    begin
      LMidFlux[0] := 0.0;
      LSnareFlux[0] := 0.0;
    end
    else
    begin
      LMidFlux[H] := Max(0.0, LLogM - LPrevLogMid);
      LSnareFlux[H] := Max(0.0, LLogS - LPrevLogSnare);
    end;
    LPrevLogMid := LLogM;
    LPrevLogSnare := LLogS;
  end;

  if LGlobalActCnt < 4 then Exit; // Silent clip -> all bars remain Confidence=0
  SortDoubles(LGlobalRmsSorted, LGlobalActCnt);
  LGlobalP85Rms := Max(0.005, PercentileSorted(LGlobalRmsSorted, LGlobalActCnt, 0.85));

  { Precompute positive log-flux (echo) and 0.2-6.0 Hz LFO bandpass (modulation) }
  SetLength(LEchoMFlx, LHops);
  SetLength(LEchoSFlx, LHops);
  SetLength(LLowFlx, LHops);
  BuildPositiveLogFlux(LEchoM, LHops, LEchoMFlx);
  if LCh = 2 then
    BuildPositiveLogFlux(LEchoS, LHops, LEchoSFlx);
  BuildPositiveLogFlux(LLowEnv, LHops, LLowFlx);

  SetLength(LSRModBP, LHops);
  SetLength(LAmpModBP, LHops);
  LAModFast := 1.0 - Exp(-2.0 * Pi * Min(6.0, LEnvRateHz * 0.42) / LEnvRateHz);
  LAModSlow := 1.0 - Exp(-2.0 * Pi * 0.20 / LEnvRateHz);
  LSRFast := LSideRatio[0]; LSRSlow := LSideRatio[0];
  LAmpFast := Ln(1.0 + 35.0 * LMidTot[0]); LAmpSlow := LAmpFast;
  for H := 0 to LHops - 1 do
  begin
    LSRFast := LSRFast + LAModFast * (LSideRatio[H] - LSRFast);
    LSRSlow := LSRSlow + LAModSlow * (LSideRatio[H] - LSRSlow);
    LSRModBP[H] := LSRFast - LSRSlow;
    LLogM := Ln(1.0 + 35.0 * LMidTot[H]);
    LAmpFast := LAmpFast + LAModFast * (LLogM - LAmpFast);
    LAmpSlow := LAmpSlow + LAModSlow * (LLogM - LAmpSlow);
    LAmpModBP[H] := LAmpFast - LAmpSlow;
  end;

  { Per-bar FX measurement pass }
  LPad := Max(8, Round(0.35 * LBarHops));
  LLagC := Round(LBeatHops * LEchoRatio);
  for B := 0 to ABarCount - 1 do
  begin
    LBarStart := Max(0, Round(B * LBarHops));
    LBarEnd := Min(LHops, Round((B + 1) * LBarHops));
    LBarLen := LBarEnd - LBarStart;
    if LBarLen < 4 then Continue;

    LBarFullSq := 0.0; LBarLowSq := 0.0; LBarMidMSq := 0.0; LBarMidSSq := 0.0;
    LBarEchoMSq := 0.0; LBarEchoSSq := 0.0;
    LBarHiMidSq := 0.0; LBarSnareMSq := 0.0; LBarSnareSSq := 0.0;
    LBarActCnt := 0;
    LBarCrestCnt := 0;
    SetLength(LBarMidSorted, LBarLen);
    SetLength(LBarRmsSorted, LBarLen);
    SetLength(LBarCrestSorted, LBarLen);
    SetLength(LBarMidFluxSorted, LBarLen);
    SetLength(LBarSnareFluxSorted, LBarLen);

    for H := LBarStart to LBarEnd - 1 do
    begin
      LBarFullSq := LBarFullSq + LFullEnv[H] * LFullEnv[H];
      LBarLowSq := LBarLowSq + LLowEnv[H] * LLowEnv[H];
      LBarMidMSq := LBarMidMSq + LMidM[H] * LMidM[H];
      LBarMidSSq := LBarMidSSq + LMidSArr[H] * LMidSArr[H];
      LBarEchoMSq := LBarEchoMSq + LEchoM[H] * LEchoM[H];
      LBarEchoSSq := LBarEchoSSq + LEchoS[H] * LEchoS[H];
      LBarHiMidSq := LBarHiMidSq + LHiMidEnv[H] * LHiMidEnv[H];
      LBarSnareMSq := LBarSnareMSq + LSnareM_Arr[H] * LSnareM_Arr[H];
      LBarSnareSSq := LBarSnareSSq + LSnareS_Arr[H] * LSnareS_Arr[H];
      LBarMidFluxSorted[H - LBarStart] := LMidFlux[H];
      LBarSnareFluxSorted[H - LBarStart] := LSnareFlux[H];
      if LFullEnv[H] > 0.002 then
      begin
        LBarMidSorted[LBarActCnt] := LMidTot[H];
        LBarRmsSorted[LBarActCnt] := LFullEnv[H];
        Inc(LBarActCnt);
      end;
      { 40 ms sliding window crest (4 hops = 40 ms) spans multiple low-frequency
        cycles so bass sine waves are never misread as clipped saturation. }
      if H + 3 < LBarEnd then
      begin
        LWinPeak40 := Max(Max(LHopPeakArr[H], LHopPeakArr[H + 1]),
                          Max(LHopPeakArr[H + 2], LHopPeakArr[H + 3]));
        LWinSq40 := 0.25 * (Sqr(LFullEnv[H]) + Sqr(LFullEnv[H + 1]) +
                            Sqr(LFullEnv[H + 2]) + Sqr(LFullEnv[H + 3]));
        LWinRms40 := Sqrt(LWinSq40);
        if LWinRms40 > 0.005 then
        begin
          LBarCrestSorted[LBarCrestCnt] := LWinPeak40 / LWinRms40;
          Inc(LBarCrestCnt);
        end;
      end;
    end;

    LBarRms := Sqrt(LBarFullSq / LBarLen);
    if (LBarRms < 0.002) or (LBarActCnt < 3) then Continue;

    Result[B].Confidence :=
      Clamp01(LBarRms / Max(0.015, LGlobalP85Rms * 0.35)) *
      Clamp01((LBarRms - 0.0015) / 0.012);

    SortDoubles(LBarMidSorted, LBarActCnt);
    SortDoubles(LBarRmsSorted, LBarActCnt);
    if LBarCrestCnt > 0 then
      SortDoubles(LBarCrestSorted, LBarCrestCnt);
    SortDoubles(LBarMidFluxSorted, LBarLen);
    SortDoubles(LBarSnareFluxSorted, LBarLen);
    LBarMidP20 := PercentileSorted(LBarMidSorted, LBarActCnt, 0.20);
    LBarMidP85 := Max(1E-6, PercentileSorted(LBarMidSorted, LBarActCnt, 0.85));
    LBarRmsP15 := Max(1E-5, PercentileSorted(LBarRmsSorted, LBarActCnt, 0.15));
    LBarRmsP95 := Max(LBarRmsP15, PercentileSorted(LBarRmsSorted, LBarActCnt, 0.95));
    LBarDynDb := 20.0 * Log10(LBarRmsP95 / LBarRmsP15);
    if LBarCrestCnt > 0 then
      LBarMedCrest := PercentileSorted(LBarCrestSorted, LBarCrestCnt, 0.50)
    else
      LBarMedCrest := 3.0;
    LBarMidFluxP90 := PercentileSorted(LBarMidFluxSorted, LBarLen, 0.90);
    LBarSnareFluxP90 := PercentileSorted(LBarSnareFluxSorted, LBarLen, 0.90);

    if (LCh = 2) and (LBarMidMSq + LBarMidSSq > LBarFullSq * 1E-5) then
      LBarMidWidth := Clamp01(Sqrt(2.0 * LBarMidSSq / Max(1E-12, LBarMidMSq + LBarMidSSq)))
    else
      LBarMidWidth := 0.0;
    if (LCh = 2) and (LBarSnareMSq + LBarSnareSSq > LBarFullSq * 1E-6) then
      LBarSnareWidth := Clamp01(Sqrt(2.0 * LBarSnareSSq / Max(1E-12, LBarSnareMSq + LBarSnareSSq)))
    else
      LBarSnareWidth := 0.0;

    { 1. WetTail01 & KeyBloom01 from mid-band (250-2500 Hz) key-down attacks in bar B }
    LBarMidFloor := Clamp01((LBarMidP20 / LBarMidP85 - 0.16) / 0.56);
    LBarMidTailSum := 0.0;
    LBarBloomSum := 0.0;
    LBarPeakCnt := 0;
    H := Max(1, LBarStart);
    while H < Min(LHops - 14, LBarEnd) do
    begin
      if (LMidFlux[H] >= Max(0.030, LBarMidFluxP90 * 0.50)) and
         (LMidFlux[H] >= LMidFlux[H - 1]) and (LMidFlux[H] >= LMidFlux[H + 1]) and
         (LMidTot[H] >= Max(0.003, LBarMidP20 * 0.70)) then
      begin
        LOnM := 0.0; LOnS := 0.0;
        LTailEnd := Min(LHops - 1, H + 6);
        for K := H to LTailEnd do
        begin
          LOnM := LOnM + LMidM[K];
          LOnS := LOnS + LMidSArr[K];
        end;
        LOnM := LOnM / (LTailEnd - H + 1);
        LOnS := LOnS / (LTailEnd - H + 1);
        LOnTot := Sqrt(LOnM * LOnM + LOnS * LOnS);

        LTlM := 0.0; LTlS := 0.0;
        LTailEnd := Min(LHops - 1, H + 36);
        if LTailEnd >= H + 12 then
        begin
          for K := H + 12 to LTailEnd do
          begin
            LTlM := LTlM + LMidM[K];
            LTlS := LTlS + LMidSArr[K];
          end;
          LTlM := LTlM / (LTailEnd - (H + 12) + 1);
          LTlS := LTlS / (LTailEnd - (H + 12) + 1);
          LTlTot := Sqrt(LTlM * LTlM + LTlS * LTlS);
          if LOnTot > 1E-5 then
          begin
            LBarMidTailSum := LBarMidTailSum + Clamp01(LTlTot / LOnTot);
            if LCh = 2 then
            begin
              LOnSR := LOnS / LOnTot;
              LTlSR := LTlS / Max(1E-6, LTlTot);
              LBloomSide := Clamp01((LTlS / LOnTot - 0.14) / 0.34);
              LBloomSwell := Clamp01((LTlSR - LOnSR + 0.01) / 0.11);
              LBloomSust := Clamp01((LTlTot / LOnTot - 0.25) / 0.55);
              LBarBloomSum := LBarBloomSum + LBloomSust * (0.55 * LBloomSide + 0.45 * LBloomSwell);
            end;
            Inc(LBarPeakCnt);
          end;
        end;
        Inc(H, 10);
      end
      else
        Inc(H);
    end;
    if LBarPeakCnt >= 1 then
    begin
      LBarMidTailRet := Clamp01(((LBarMidTailSum / LBarPeakCnt) - 0.28) / 0.54);
      LBarRawBloom := Clamp01(LBarBloomSum / LBarPeakCnt);
    end
    else
    begin
      LBarMidTailRet := LBarMidFloor;
      LBarRawBloom := 0.0;
    end;
    Result[B].WetTail01 := Clamp01(0.55 * LBarMidTailRet + 0.45 * LBarMidFloor);

    { 2. Sample-rate-independent local Grit01: stereo M+S upper-mid (800-4500 Hz) + high
         saturation wall density + 40 ms crest compression + within-bar dynamic brickwalling,
         protected by universal CleanSpatialWash guard (never damping brickwalled
         mid-dominant guitar fuzz walls). }
    LBarHiMidRatio := Sqrt((LBarHiMidSq + LBarSnareMSq + LBarSnareSSq) /
      Max(1E-12, LBarFullSq + LBarMidSSq + LBarSnareSSq));
    LBarSubRatio := Sqrt(LBarLowSq / Max(1E-12, LBarFullSq + LBarMidSSq + LBarSnareSSq));
    LBarMidWall := Clamp01((Sqrt((LBarMidMSq + LBarMidSSq + LBarHiMidSq + LBarSnareSSq) /
      Max(1E-12, LBarFullSq + LBarMidSSq + LBarSnareSSq)) - 0.34) / 0.42);
    LBarGritDens := Clamp01((LBarHiMidRatio - 0.14) / 0.36);
    LBarGritComp := Clamp01((3.4 - LBarMedCrest) / 1.6);
    LBarDynComp := Clamp01((10.5 - LBarDynDb) / 7.5);
    { Fuzz wall indicator: dense M+S mid/upper-mid wall + low sub weight + crushed dynamics }
    LBarFuzzWall := Clamp01(
      (0.38 * LBarGritDens + 0.34 * LBarMidWall + 0.28 * LBarDynComp) *
      (0.28 + 0.72 * Clamp01((0.58 - LBarSubRatio) / 0.34)));
    LBarRawGrit := Clamp01(
      Max(0.45 * LBarGritDens +
          0.28 * LBarGritComp * (0.15 + 0.85 * LBarGritDens) +
          0.27 * LBarDynComp * (0.15 + 0.85 * LBarGritDens),
          0.95 * LBarFuzzWall));
    LBarHeadroomCrest := Max(LBarMedCrest, 2.0 + 3.0 * Clamp01((LBarDynDb - 5.0) / 18.0));
    LBarCleanWash :=
      Clamp01((LBarMidWidth - 0.34) / 0.34) *
      Clamp01((Result[B].WetTail01 - 0.36) / 0.34) *
      Clamp01((0.42 - LBarFuzzWall) / 0.18) *
      Clamp01((LBarHeadroomCrest - 2.2) / 1.4);
    Result[B].Grit01 := Clamp01(LBarRawGrit * (1.0 - 0.60 * LBarCleanWash));
    Result[B].KeyBloom01 := Clamp01(
      LBarRawBloom * (1.0 - 0.65 * Clamp01((LBarFuzzWall - 0.36) / 0.30)));

    { 3. StereoMod01: local mid stereo width + 0.2-6.0 Hz LFO modulation depth }
    LBarModSRSum := 0.0; LBarModSRSq := 0.0;
    LBarModAmpSum := 0.0; LBarModAmpSq := 0.0;
    LModCnt := 0;
    for H := LBarStart to LBarEnd - 1 do
    begin
      if LMidTot[H] > Max(0.0015, LBarMidP20 * 0.35) then
      begin
        LBarModSRSum := LBarModSRSum + LSRModBP[H];
        LBarModSRSq := LBarModSRSq + LSRModBP[H] * LSRModBP[H];
        LBarModAmpSum := LBarModAmpSum + LAmpModBP[H];
        LBarModAmpSq := LBarModAmpSq + LAmpModBP[H] * LAmpModBP[H];
        Inc(LModCnt);
      end;
    end;
    if LModCnt >= 4 then
    begin
      LBarModSRRms := Sqrt(Max(0.0, LBarModSRSq / LModCnt - Sqr(LBarModSRSum / LModCnt)));
      LBarModAmpRms := Sqrt(Max(0.0, LBarModAmpSq / LModCnt - Sqr(LBarModAmpSum / LModCnt)));
      if LCh = 2 then
        LBarMod01 := Clamp01(
          0.65 * Clamp01((LBarModSRRms - 0.025) / 0.115) +
          0.35 * Clamp01((LBarModAmpRms - 0.08) / 0.36))
      else
        LBarMod01 := Clamp01((LBarModAmpRms - 0.10) / 0.38) * 0.75;
    end
    else
      LBarMod01 := 0.0;
    if LCh = 2 then
      Result[B].StereoMod01 := Clamp01(0.50 * LBarMidWidth + 0.50 * LBarMod01)
    else
      Result[B].StereoMod01 := Clamp01(0.55 * LBarMod01);

    { 4. SnareHall01: upper-mid/high (1400-6000 Hz) percussive plate/hall tail }
    LBarSnareTailSum := 0.0;
    LBarSnareDropSum := 0.0;
    LBarSnareCnt := 0;
    H := Max(1, LBarStart);
    while H < Min(LHops - 12, LBarEnd) do
    begin
      if (LSnareFlux[H] >= Max(0.040, LBarSnareFluxP90 * 0.55)) and
         (LSnareFlux[H] >= LSnareFlux[H - 1]) and (LSnareFlux[H] >= LSnareFlux[H + 1]) and
         (LSnareTot[H] > 0.002) then
      begin
        LSnOn := 0.0;
        LTailEnd := Min(LHops - 1, H + 3);
        for K := H to LTailEnd do
          if LSnareTot[K] > LSnOn then LSnOn := LSnareTot[K];
        LSnTl := 0.0;
        LTailEnd := Min(LHops - 1, H + 26);
        if (LSnOn > 1E-5) and (LTailEnd >= H + 10) then
        begin
          for K := H + 10 to LTailEnd do
            LSnTl := LSnTl + LSnareTot[K];
          LSnTl := LSnTl / (LTailEnd - (H + 10) + 1);
          LBarSnareTailSum := LBarSnareTailSum + Clamp01(LSnTl / LSnOn);
          LBarSnareDropSum := LBarSnareDropSum + Clamp01(LSnareFlux[H] / 0.25);
          Inc(LBarSnareCnt);
        end;
        Inc(H, 8);
      end
      else
        Inc(H);
    end;
    if LBarSnareCnt >= 1 then
    begin
      LSnTailAvg := Clamp01(((LBarSnareTailSum / LBarSnareCnt) - 0.14) / 0.52);
      LSnDropAvg := Clamp01(LBarSnareDropSum / LBarSnareCnt);
      if LCh = 2 then
        Result[B].SnareHall01 := Clamp01((0.72 * LSnTailAvg + 0.28 * LBarSnareWidth * LSnTailAvg) *
          (0.45 + 0.55 * LSnDropAvg))
      else
        Result[B].SnareHall01 := Clamp01(LSnTailAvg * (0.45 + 0.55 * LSnDropAvg));
    end;

    { 5. EchoReturn01: tempo-synced positive log-flux mid/side echo autocorrelation in bar B }
    LWinStart := Max(0, LBarStart - LPad);
    LWinEnd := Min(LHops, LBarEnd + LPad);
    LWinLen := LWinEnd - LWinStart;
    LMidPres := Clamp01((Sqrt((LBarMidMSq + LBarMidSSq) / Max(1E-12, LBarFullSq)) - 0.10) / 0.24);
    LLowDom := Clamp01((LBarLowSq / Max(1E-12, LBarLowSq + LBarEchoMSq + LBarEchoSSq)) / 0.55);
    if (LLagC >= 6) and (LWinLen >= LLagC * 2 + 8) and (LMidPres > 0.02) then
    begin
      LRMid := 0.0;
      LRSide := 0.0;
      LRLow := 0.0;
      for LLagProbe := LLagC - 2 to LLagC + 2 do
      begin
        if (LLagProbe < 4) or (LLagProbe >= LWinLen - 4) then Continue;
        LRMid := Max(LRMid, WindowedAutocorr(LEchoMFlx, LWinStart, LWinLen, LLagProbe));
        if LCh = 2 then
          LRSide := Max(LRSide, WindowedAutocorr(LEchoSFlx, LWinStart, LWinLen, LLagProbe));
        LRLow := Max(LRLow, WindowedAutocorr(LLowFlx, LWinStart, LWinLen, LLagProbe));
      end;
      LLagOffLo := Max(4, Round(LLagC * 0.84));
      LLagOffHi := Min(LWinLen - 5, Round(LLagC * 1.16));
      LRBaseM := 0.5 * (Max(0.0, WindowedAutocorr(LEchoMFlx, LWinStart, LWinLen, LLagOffLo)) +
                        Max(0.0, WindowedAutocorr(LEchoMFlx, LWinStart, LWinLen, LLagOffHi)));
      LMidEcho := 0.50 * LRMid + 0.50 * Max(0.0, LRMid - LRBaseM);
      if LCh = 2 then
      begin
        LRBaseS := 0.5 * (Max(0.0, WindowedAutocorr(LEchoSFlx, LWinStart, LWinLen, LLagOffLo)) +
                          Max(0.0, WindowedAutocorr(LEchoSFlx, LWinStart, LWinLen, LLagOffHi)));
        LSideEcho := 0.50 * LRSide + 0.50 * Max(0.0, LRSide - LRBaseS);
      end
      else
        LSideEcho := 0.0;
      LKickLeak := LRLow * LLowDom;
      LMidClean := Max(0.0, LMidEcho - 0.50 * LKickLeak) + 0.25 * Min(LMidEcho, LKickLeak);
      if (LCh = 2) and (LRMid > 0.04) then
        Result[B].EchoReturn01 := Clamp01(((0.72 * LMidClean + 0.28 * LSideEcho) * LMidPres - 0.03) / 0.35)
      else if LCh = 2 then
        Result[B].EchoReturn01 := Clamp01(((0.72 * LMidClean + 0.12 * LSideEcho) * LMidPres - 0.03) / 0.35)
      else
        Result[B].EchoReturn01 := Clamp01((LMidClean * LMidPres - 0.03) / 0.35);
    end;
  end;
end;

end.
