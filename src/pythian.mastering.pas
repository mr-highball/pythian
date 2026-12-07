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
unit pythian.mastering;

{$mode delphi}
{$H+}

interface

uses
  pythian.acoustic.profile,
  pythian.audio,
  pythian.biquad,
  pythian.dynamics,
  pythian.effects.studio,
  pythian.progress,
  pythian.wave.read,
  pythian.wave.stream;

const
  MasteringVersion = 1;

type
  TMasteringPreset = (
    mpAuto,
    mpStreamingBalanced,
    mpPunchyLoud,
    mpWarmAnalog,
    mpOpenDynamic,
    mpBassClub,
    mpCustom
  );

  TMasteringBandArray = array[0..3] of Double;

  { Streaming ITU-R BS.1770-4 loudness, 4x true-peak, stereo correlation, and
    4-band RMS spectral balance measurement. }
  TMasteringMetrics = record
    Valid: Boolean;
    SampleRate: Integer;
    Channels: Integer;
    FrameCount: Int64;
    IntegratedLufs: Double;
    ShortTermMaxLufs: Double;
    LoudnessRangeLu: Double;
    SamplePeakDbFs: Double;
    TruePeakDbTp: Double;
    CrestFactorDb: Double;
    StereoCorrelation: Double;
    { 0: Sub 20-90 Hz, 1: Low-Mid 90-400 Hz, 2: Presence 400-3500 Hz, 3: Air 3500-16000 Hz }
    BandRmsDb: TMasteringBandArray;
  end;

  TMasteringSettings = record
    Preset: TMasteringPreset;
    TargetLufs: Double;       { -20.0 .. -7.0 LUFS }
    CeilingDbTp: Double;      { -2.0 .. -0.1 dBTP }
    HighPassHz: Double;       { 0.0 (off) or 15.0 .. 45.0 Hz }
    LowShelfDb: Double;       { -4.0 .. +4.0 dB @ 80 Hz }
    LowMidDb: Double;         { -3.0 .. +3.0 dB @ 260 Hz }
    PresenceDb: Double;       { -3.0 .. +3.0 dB @ 2500 Hz }
    HighAirDb: Double;        { -4.0 .. +4.0 dB @ 9500 Hz }
    GlueAmount01: Double;     { 0.0 .. 1.0 mastering bus compressor depth }
    Warmth01: Double;         { 0.0 .. 1.0 subtle analog tape warmth }
    StereoWidth: Double;      { 0.80 .. 1.35 Mid/Side width above MonoBelowHz }
    MonoBelowHz: Double;      { 0.0 (off) or 60.0 .. 200.0 Hz }
    DitherEnabled: Boolean;
    DitherSeed: Cardinal;
  end;

  TMasteringPlan = record
    Settings: TMasteringSettings;
    Origin: String;           { auto_source_matched | auto_self_balanced | preset | custom }
    PreGainDb: Double;
    CrestGuardScale: Double;  { 0.0 .. 1.0 automatic compression backoff on dense mixes }
    SummaryText: String;
  end;

  TMasteringReport = record
    InputMetrics: TMasteringMetrics;
    OutputMetrics: TMasteringMetrics;
    Plan: TMasteringPlan;
    GainAppliedDb: Double;
    MaxLimiterGrDb: Double;
    MaxCompGrDb: Double;
  end;

  { Single-pass O(1)-memory ITU-R BS.1770-4 loudness, 4x true-peak, stereo
    correlation, and 4-band RMS meter. }
  TMasteringMeter = class
  strict private
    FSampleRate: Integer;
    FChannels: Integer;
    FFrameCount: Int64;
    FHopFrames: Integer;
    FHopCount: Integer;
    FHopSqL: Double;
    FHopSqR: Double;
    FHops: array of Double; { mean-square stereo sum per 100ms hop }
    FHopLen: Integer;
    FKStage1L: TBiquadState;
    FKStage1R: TBiquadState;
    FKStage2L: TBiquadState;
    FKStage2R: TBiquadState;
    FKCoef1: TBiquadCoefficients;
    FKCoef2: TBiquadCoefficients;
    FTruePeakDet: TTruePeakDetector4x;
    FMaxSamplePeak: Double;
    FMaxTruePeak: Double;
    FSumLL: Double;
    FSumRR: Double;
    FSumLR: Double;
    { 3 Butterworth crossover filters splitting mono sum into 4 bands }
    FLp90: TBiquadFilter;
    FLp400: TBiquadFilter;
    FLp3500: TBiquadFilter;
    FBandSq: array[0..3] of Double;
    procedure InitKWeighting;
    procedure PushHop(const AMeanSq: Double);
  public
    constructor Create(const ASampleRate, AChannels: Integer);
    destructor Destroy; override;
    procedure Reset;
    procedure FeedFrame(const ALeft, ARight: Double);
    procedure FlushTruePeakTail;
    function Snapshot: TMasteringMetrics;
  end;

function MasteringPresetKey(const APreset: TMasteringPreset): String;
function MasteringPresetLabel(const APreset: TMasteringPreset): String;
function ParseMasteringPreset(const AKey: String): TMasteringPreset;
function DefaultMasteringSettings(const APreset: TMasteringPreset): TMasteringSettings;
procedure ValidateMasteringSettings(var ASettings: TMasteringSettings);

{ Universal data-first target resolver for Auto mastering: derives targets
  continuously from measured pre-master audio stats and optional source
  TAcousticProfile with zero genre-hardcoded branches. }
function ResolveMasteringPlan(const ARequested: TMasteringSettings;
  const AInputMetrics: TMasteringMetrics;
  const ASourceProfile: TAcousticProfile): TMasteringPlan;

{ Standalone Pass A measurement over any seekable WAV stream. }
function MeasureWaveMasteringMetrics(const AReader: TWaveFrameReader;
  const AProgress: TWorkProgressCallback = nil): TMasteringMetrics;

{ Full two-pass O(1)-memory streaming master:
  Pass A measures input LUFS / LRA / 4x true peak / 4-band RMS;
  Resolves Auto / Preset / Custom mastering plan;
  Pass B seeks to frame 0, runs mastering DSP chain with exact latency-aligned
  4x true-peak limiting and optional deterministic TPDF dither into ASink, and
  measures final output metrics in-flight. }
function MasterWaveStream(const AReader: TWaveFrameReader;
  const ASink: TAudioByteSink;
  const ARequested: TMasteringSettings;
  const ASourceProfile: TAcousticProfile;
  const AProgress: TWorkProgressCallback = nil): TMasteringReport;

implementation

uses
  Math,
  SysUtils;

function ClampDouble(const AValue, AMin, AMax: Double): Double;
begin
  if AValue < AMin then Exit(AMin);
  if AValue > AMax then Exit(AMax);
  Result := AValue;
end;

function LerpDouble(const A, B, T: Double): Double;
begin
  Result := A + (B - A) * ClampDouble(T, 0.0, 1.0);
end;

function LinToDb(const ALinear: Double; const AFloorDb: Double = -120.0): Double;
begin
  if ALinear <= 1E-12 then
    Exit(AFloorDb);
  Result := Max(AFloorDb, 20.0 * Log10(ALinear));
end;

function StepBiquadDirect(const ACoef: TBiquadCoefficients;
  var AState: TBiquadState; const AInput: Double): Double; inline;
begin
  Result := ACoef.B0 * AInput + ACoef.B1 * AState.X1 + ACoef.B2 * AState.X2 -
    ACoef.A1 * AState.Y1 - ACoef.A2 * AState.Y2;
  AState.X2 := AState.X1;
  AState.X1 := AInput;
  AState.Y2 := AState.Y1;
  AState.Y1 := Result;
end;

procedure SortDoubles(var AValues: array of Double; const ACount: Integer);
  procedure QSort(ALeft, ARight: Integer);
  var
    I, J: Integer;
    LPivot, LTmp: Double;
  begin
    I := ALeft;
    J := ARight;
    LPivot := AValues[(ALeft + ARight) div 2];
    while I <= J do
    begin
      while AValues[I] < LPivot do Inc(I);
      while AValues[J] > LPivot do Dec(J);
      if I <= J then
      begin
        LTmp := AValues[I];
        AValues[I] := AValues[J];
        AValues[J] := LTmp;
        Inc(I);
        Dec(J);
      end;
    end;
    if ALeft < J then QSort(ALeft, J);
    if I < ARight then QSort(I, ARight);
  end;
begin
  if ACount > 1 then
    QSort(0, ACount - 1);
end;

function MasteringPresetKey(const APreset: TMasteringPreset): String;
begin
  case APreset of
    mpAuto: Result := 'auto';
    mpStreamingBalanced: Result := 'streaming_balanced';
    mpPunchyLoud: Result := 'punchy_loud';
    mpWarmAnalog: Result := 'warm_analog';
    mpOpenDynamic: Result := 'open_dynamic';
    mpBassClub: Result := 'bass_club';
    mpCustom: Result := 'custom';
  end;
end;

function MasteringPresetLabel(const APreset: TMasteringPreset): String;
begin
  case APreset of
    mpAuto: Result := 'Auto (Match Source)';
    mpStreamingBalanced: Result := 'Streaming Balanced (-14 LUFS)';
    mpPunchyLoud: Result := 'Punchy & Loud (-10.5 LUFS)';
    mpWarmAnalog: Result := 'Warm Analog (-13 LUFS)';
    mpOpenDynamic: Result := 'Open & Dynamic (-16 LUFS)';
    mpBassClub: Result := 'Bass Heavy / Club (-9.5 LUFS)';
    mpCustom: Result := 'Custom Master';
  end;
end;

function ParseMasteringPreset(const AKey: String): TMasteringPreset;
var
  LK: String;
begin
  LK := LowerCase(Trim(AKey));
  if (LK = '') or (LK = 'auto') then Result := mpAuto
  else if (LK = 'streaming_balanced') or (LK = 'streaming') then Result := mpStreamingBalanced
  else if (LK = 'punchy_loud') or (LK = 'punchy') or (LK = 'loud') then Result := mpPunchyLoud
  else if (LK = 'warm_analog') or (LK = 'warm') or (LK = 'analog') then Result := mpWarmAnalog
  else if (LK = 'open_dynamic') or (LK = 'dynamic') or (LK = 'open') then Result := mpOpenDynamic
  else if (LK = 'bass_club') or (LK = 'club') or (LK = 'bass') then Result := mpBassClub
  else if LK = 'custom' then Result := mpCustom
  else raise EAudio.Create('Unknown mastering preset: ' + AKey);
end;

function DefaultMasteringSettings(const APreset: TMasteringPreset): TMasteringSettings;
begin
  Result := Default(TMasteringSettings);
  Result.Preset := APreset;
  Result.DitherEnabled := True;
  Result.DitherSeed := $9E3779B9;

  case APreset of
    mpAuto:
      begin
        { Starting baseline before ResolveMasteringPlan adapts to Pass A + source profile }
        Result.TargetLufs := -13.5;
        Result.CeilingDbTp := -1.0;
        Result.HighPassHz := 24.0;
        Result.LowShelfDb := 0.0;
        Result.LowMidDb := 0.0;
        Result.PresenceDb := 0.0;
        Result.HighAirDb := 0.0;
        Result.GlueAmount01 := 0.35;
        Result.Warmth01 := 0.10;
        Result.StereoWidth := 1.03;
        Result.MonoBelowHz := 125.0;
      end;
    mpStreamingBalanced:
      begin
        Result.TargetLufs := -14.0;
        Result.CeilingDbTp := -1.0;
        Result.HighPassHz := 24.0;
        Result.LowShelfDb := 0.4;
        Result.LowMidDb := 0.0;
        Result.PresenceDb := 0.3;
        Result.HighAirDb := 0.6;
        Result.GlueAmount01 := 0.30;
        Result.Warmth01 := 0.08;
        Result.StereoWidth := 1.04;
        Result.MonoBelowHz := 120.0;
      end;
    mpPunchyLoud:
      begin
        Result.TargetLufs := -10.5;
        Result.CeilingDbTp := -1.0;
        Result.HighPassHz := 28.0;
        Result.LowShelfDb := 0.9;
        Result.LowMidDb := -0.5;
        Result.PresenceDb := 0.8;
        Result.HighAirDb := 0.7;
        Result.GlueAmount01 := 0.60;
        Result.Warmth01 := 0.22;
        Result.StereoWidth := 1.08;
        Result.MonoBelowHz := 135.0;
      end;
    mpWarmAnalog:
      begin
        Result.TargetLufs := -13.0;
        Result.CeilingDbTp := -1.0;
        Result.HighPassHz := 24.0;
        Result.LowShelfDb := 1.1;
        Result.LowMidDb := 0.6;
        Result.PresenceDb := -0.3;
        Result.HighAirDb := -0.8;
        Result.GlueAmount01 := 0.42;
        Result.Warmth01 := 0.55;
        Result.StereoWidth := 1.02;
        Result.MonoBelowHz := 125.0;
      end;
    mpOpenDynamic:
      begin
        Result.TargetLufs := -16.0;
        Result.CeilingDbTp := -1.2;
        Result.HighPassHz := 22.0;
        Result.LowShelfDb := 0.0;
        Result.LowMidDb := 0.0;
        Result.PresenceDb := 0.0;
        Result.HighAirDb := 0.4;
        Result.GlueAmount01 := 0.15;
        Result.Warmth01 := 0.0;
        Result.StereoWidth := 1.03;
        Result.MonoBelowHz := 100.0;
      end;
    mpBassClub:
      begin
        Result.TargetLufs := -9.5;
        Result.CeilingDbTp := -0.8;
        Result.HighPassHz := 30.0;
        Result.LowShelfDb := 1.8;
        Result.LowMidDb := -0.8;
        Result.PresenceDb := 0.6;
        Result.HighAirDb := 0.8;
        Result.GlueAmount01 := 0.68;
        Result.Warmth01 := 0.18;
        Result.StereoWidth := 1.10;
        Result.MonoBelowHz := 145.0;
      end;
    mpCustom:
      begin
        Result := DefaultMasteringSettings(mpStreamingBalanced);
        Result.Preset := mpCustom;
      end;
  end;
end;

procedure ValidateMasteringSettings(var ASettings: TMasteringSettings);
begin
  RequireFinite(ASettings.TargetLufs, 'Target LUFS');
  RequireFinite(ASettings.CeilingDbTp, 'Ceiling dBTP');
  RequireFinite(ASettings.HighPassHz, 'High-pass Hz');
  RequireFinite(ASettings.LowShelfDb, 'Low shelf dB');
  RequireFinite(ASettings.LowMidDb, 'Low-mid dB');
  RequireFinite(ASettings.PresenceDb, 'Presence dB');
  RequireFinite(ASettings.HighAirDb, 'High air dB');
  RequireFinite(ASettings.GlueAmount01, 'Glue amount');
  RequireFinite(ASettings.Warmth01, 'Warmth');
  RequireFinite(ASettings.StereoWidth, 'Stereo width');
  RequireFinite(ASettings.MonoBelowHz, 'Mono below Hz');

  ASettings.TargetLufs := ClampDouble(ASettings.TargetLufs, -22.0, -6.5);
  ASettings.CeilingDbTp := ClampDouble(ASettings.CeilingDbTp, -3.0, -0.1);
  if ASettings.HighPassHz > 0.0 then
    ASettings.HighPassHz := ClampDouble(ASettings.HighPassHz, 15.0, 45.0)
  else
    ASettings.HighPassHz := 0.0;
  ASettings.LowShelfDb := ClampDouble(ASettings.LowShelfDb, -4.0, 4.0);
  ASettings.LowMidDb := ClampDouble(ASettings.LowMidDb, -3.0, 3.0);
  ASettings.PresenceDb := ClampDouble(ASettings.PresenceDb, -3.0, 3.0);
  ASettings.HighAirDb := ClampDouble(ASettings.HighAirDb, -4.0, 4.0);
  ASettings.GlueAmount01 := ClampDouble(ASettings.GlueAmount01, 0.0, 1.0);
  ASettings.Warmth01 := ClampDouble(ASettings.Warmth01, 0.0, 1.0);
  ASettings.StereoWidth := ClampDouble(ASettings.StereoWidth, 0.75, 1.35);
  if ASettings.MonoBelowHz > 0.0 then
    ASettings.MonoBelowHz := ClampDouble(ASettings.MonoBelowHz, 60.0, 220.0)
  else
    ASettings.MonoBelowHz := 0.0;
  if ASettings.DitherSeed = 0 then
    ASettings.DitherSeed := $9E3779B9;
end;

{ TMasteringMeter }

constructor TMasteringMeter.Create(const ASampleRate, AChannels: Integer);
var
  LBq: TBiquadSettings;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, AChannels);
  FSampleRate := ASampleRate;
  FChannels := AChannels;
  FHopFrames := Max(1, Round(ASampleRate * 0.1)); { 100 ms hop for BS.1770-4 }
  FTruePeakDet := TTruePeakDetector4x.Create;

  LBq := DefaultBiquadSettings;
  LBq.Kind := bkLowPass;
  LBq.Q := 0.70710678;
  LBq.FrequencyHz := Min(90.0, ASampleRate * 0.42);
  FLp90 := TBiquadFilter.Create(ASampleRate, LBq, 1);

  LBq.FrequencyHz := Min(400.0, ASampleRate * 0.42);
  FLp400 := TBiquadFilter.Create(ASampleRate, LBq, 1);

  LBq.FrequencyHz := Min(3500.0, ASampleRate * 0.42);
  FLp3500 := TBiquadFilter.Create(ASampleRate, LBq, 1);

  InitKWeighting;
  Reset;
end;

destructor TMasteringMeter.Destroy;
begin
  FLp3500.Free;
  FLp400.Free;
  FLp90.Free;
  FTruePeakDet.Free;
  inherited Destroy;
end;

procedure TMasteringMeter.InitKWeighting;
var
  LF0, LQ, LDb, LK, LVh, LVb, LA0: Double;
begin
  { ITU-R BS.1770-4 Stage 1: Acoustic head high-shelf pre-filter (+4 dB @ 1681.97 Hz) }
  LDb := 3.999843853973347;
  LF0 := Min(1681.974450955533, FSampleRate * 0.44);
  LQ := 0.7071752369554196;
  LK := Sin(Pi * LF0 / FSampleRate) / Cos(Pi * LF0 / FSampleRate);
  LVh := Power(10.0, LDb / 20.0);
  LVb := Power(LVh, 0.4996667741545416);
  LA0 := 1.0 + LK / LQ + LK * LK;
  FKCoef1.B0 := (LVh + LVb * LK / LQ + LK * LK) / LA0;
  FKCoef1.B1 := 2.0 * (LK * LK - LVh) / LA0;
  FKCoef1.B2 := (LVh - LVb * LK / LQ + LK * LK) / LA0;
  FKCoef1.A1 := 2.0 * (LK * LK - 1.0) / LA0;
  FKCoef1.A2 := (1.0 - LK / LQ + LK * LK) / LA0;

  { ITU-R BS.1770-4 Stage 2: RLB high-pass weighting filter (38.14 Hz, Q = 0.5003) }
  LF0 := 38.13547087602444;
  LQ := 0.5003270373238773;
  LK := Sin(Pi * LF0 / FSampleRate) / Cos(Pi * LF0 / FSampleRate);
  LA0 := 1.0 + LK / LQ + LK * LK;
  FKCoef2.B0 := 1.0 / LA0;
  FKCoef2.B1 := -2.0 / LA0;
  FKCoef2.B2 := 1.0 / LA0;
  FKCoef2.A1 := 2.0 * (LK * LK - 1.0) / LA0;
  FKCoef2.A2 := (1.0 - LK / LQ + LK * LK) / LA0;
end;

procedure TMasteringMeter.Reset;
var
  I: Integer;
begin
  FFrameCount := 0;
  FHopCount := 0;
  FHopSqL := 0.0;
  FHopSqR := 0.0;
  FHopLen := 0;
  SetLength(FHops, 0);
  FKStage1L := Default(TBiquadState);
  FKStage1R := Default(TBiquadState);
  FKStage2L := Default(TBiquadState);
  FKStage2R := Default(TBiquadState);
  FTruePeakDet.Reset;
  FMaxSamplePeak := 0.0;
  FMaxTruePeak := 0.0;
  FSumLL := 0.0;
  FSumRR := 0.0;
  FSumLR := 0.0;
  FLp90.Reset;
  FLp400.Reset;
  FLp3500.Reset;
  for I := 0 to 3 do FBandSq[I] := 0.0;
end;

procedure TMasteringMeter.PushHop(const AMeanSq: Double);
begin
  if FHopLen >= Length(FHops) then
    SetLength(FHops, Max(256, Length(FHops) * 2));
  FHops[FHopLen] := AMeanSq;
  Inc(FHopLen);
end;

procedure TMasteringMeter.FeedFrame(const ALeft, ARight: Double);
var
  LPk, LAlignedL, LAlignedR, LTp, LKL, LKR, LMono: Double;
  LB0, LB1, LB2, LB3: Double;
begin
  Inc(FFrameCount);
  LPk := Max(Abs(ALeft), Abs(ARight));
  if LPk > FMaxSamplePeak then FMaxSamplePeak := LPk;

  LTp := FTruePeakDet.ProcessFrame(ALeft, ARight, LAlignedL, LAlignedR);
  if LTp > FMaxTruePeak then FMaxTruePeak := LTp;

  FSumLL := FSumLL + ALeft * ALeft;
  FSumRR := FSumRR + ARight * ARight;
  FSumLR := FSumLR + ALeft * ARight;

  { K-weighted loudness filtering }
  LKL := StepBiquadDirect(FKCoef2, FKStage2L, StepBiquadDirect(FKCoef1, FKStage1L, ALeft));
  if FChannels = 1 then
    LKR := 0.0
  else
    LKR := StepBiquadDirect(FKCoef2, FKStage2R, StepBiquadDirect(FKCoef1, FKStage1R, ARight));
  FHopSqL := FHopSqL + LKL * LKL;
  FHopSqR := FHopSqR + LKR * LKR;
  Inc(FHopCount);
  if FHopCount >= FHopFrames then
  begin
    PushHop((FHopSqL + FHopSqR) / FHopCount);
    FHopSqL := 0.0;
    FHopSqR := 0.0;
    FHopCount := 0;
  end;

  { 4-band spectral RMS accumulator on mono sum }
  if FChannels = 1 then LMono := ALeft
  else LMono := 0.5 * (ALeft + ARight);
  LB0 := FLp90.Process(LMono);
  LB1 := FLp400.Process(LMono) - LB0;
  LB2 := FLp3500.Process(LMono) - (LB0 + LB1);
  LB3 := LMono - (LB0 + LB1 + LB2);
  FBandSq[0] := FBandSq[0] + LB0 * LB0;
  FBandSq[1] := FBandSq[1] + LB1 * LB1;
  FBandSq[2] := FBandSq[2] + LB2 * LB2;
  FBandSq[3] := FBandSq[3] + LB3 * LB3;
end;

procedure TMasteringMeter.FlushTruePeakTail;
var
  I: Integer;
  LAlignedL, LAlignedR, LTp: Double;
begin
  for I := 1 to TTruePeakDetector4x.LatencyFrames do
  begin
    LTp := FTruePeakDet.ProcessFrame(0.0, 0.0, LAlignedL, LAlignedR);
    if LTp > FMaxTruePeak then FMaxTruePeak := LTp;
  end;
end;

function TMasteringMeter.Snapshot: TMasteringMetrics;
var
  LBlocks, LShort: array of Double;
  I, LBlockCount, LShortCount, LAbsCount, LRelCount, LStCount: Integer;
  LSum4, LSum30, LAbsSum, LRelSum, LRelGate, LLoud, LDenom: Double;
  LP10Idx, LP95Idx: Integer;
begin
  Result := Default(TMasteringMetrics);
  Result.SampleRate := FSampleRate;
  Result.Channels := FChannels;
  Result.FrameCount := FFrameCount;
  Result.IntegratedLufs := -70.0;
  Result.ShortTermMaxLufs := -70.0;
  Result.LoudnessRangeLu := 0.0;
  Result.SamplePeakDbFs := LinToDb(FMaxSamplePeak, -120.0);
  Result.TruePeakDbTp := LinToDb(Max(FMaxSamplePeak, FMaxTruePeak), -120.0);
  Result.CrestFactorDb := 0.0;
  Result.StereoCorrelation := 1.0;
  for I := 0 to 3 do Result.BandRmsDb[I] := -96.0;

  if FFrameCount <= 0 then Exit;
  Result.Valid := True;

  { Stereo correlation }
  if FChannels >= 2 then
  begin
    LDenom := Sqrt(FSumLL * FSumRR);
    if LDenom > 1E-15 then
      Result.StereoCorrelation := ClampDouble(FSumLR / LDenom, -1.0, 1.0)
    else
      Result.StereoCorrelation := 1.0;
  end;

  { 4-band RMS }
  for I := 0 to 3 do
    Result.BandRmsDb[I] := LinToDb(Sqrt(FBandSq[I] / FFrameCount), -96.0);

  { If audio is shorter than 400 ms, fall back cleanly to ungated whole-clip K-weighted LUFS }
  if FHopLen < 4 then
  begin
    LSum4 := 0.0;
    for I := 0 to FHopLen - 1 do LSum4 := LSum4 + FHops[I];
    if FHopCount > 0 then
      LSum4 := (LSum4 * FHopFrames + (FHopSqL + FHopSqR)) / FFrameCount
    else if FHopLen > 0 then
      LSum4 := LSum4 / FHopLen;
    if LSum4 > 1E-15 then
      Result.IntegratedLufs := Max(-70.0, -0.691 + 10.0 * Log10(LSum4));
    Result.ShortTermMaxLufs := Result.IntegratedLufs;
    Result.CrestFactorDb := Max(0.0, Result.TruePeakDbTp - Result.IntegratedLufs);
    Exit;
  end;

  { 400 ms overlapping blocks (4 consecutive 100 ms hops) -> BS.1770-4 Integrated LUFS }
  LBlockCount := FHopLen - 3;
  SetLength(LBlocks, LBlockCount);
  LAbsSum := 0.0;
  LAbsCount := 0;
  for I := 0 to LBlockCount - 1 do
  begin
    LSum4 := 0.25 * (FHops[I] + FHops[I + 1] + FHops[I + 2] + FHops[I + 3]);
    LBlocks[I] := LSum4;
    if LSum4 > 1E-15 then
    begin
      LLoud := -0.691 + 10.0 * Log10(LSum4);
      if LLoud > -70.0 then
      begin
        LAbsSum := LAbsSum + LSum4;
        Inc(LAbsCount);
      end;
    end;
  end;

  if LAbsCount > 0 then
  begin
    LRelGate := -0.691 + 10.0 * Log10(LAbsSum / LAbsCount) - 10.0;
    LRelSum := 0.0;
    LRelCount := 0;
    for I := 0 to LBlockCount - 1 do
    begin
      if LBlocks[I] > 1E-15 then
      begin
        LLoud := -0.691 + 10.0 * Log10(LBlocks[I]);
        if LLoud > LRelGate then
        begin
          LRelSum := LRelSum + LBlocks[I];
          Inc(LRelCount);
        end;
      end;
    end;
    if LRelCount > 0 then
      Result.IntegratedLufs := Max(-70.0, -0.691 + 10.0 * Log10(LRelSum / LRelCount))
    else
      Result.IntegratedLufs := Max(-70.0, -0.691 + 10.0 * Log10(LAbsSum / LAbsCount));
  end;

  { 3-second short-term sliding windows (30 hops) -> Short-Term Max & EBU Tech 3342 LRA }
  if FHopLen >= 30 then
  begin
    LShortCount := FHopLen - 29;
    SetLength(LShort, LShortCount);
    LSum30 := 0.0;
    for I := 0 to 29 do LSum30 := LSum30 + FHops[I];
    LAbsSum := 0.0;
    LAbsCount := 0;
    for I := 0 to LShortCount - 1 do
    begin
      if I > 0 then
        LSum30 := LSum30 - FHops[I - 1] + FHops[I + 29];
      LShort[I] := LSum30 / 30.0;
      if LShort[I] > 1E-15 then
      begin
        LLoud := -0.691 + 10.0 * Log10(LShort[I]);
        if LLoud > Result.ShortTermMaxLufs then
          Result.ShortTermMaxLufs := LLoud;
        if LLoud > -70.0 then
        begin
          LAbsSum := LAbsSum + LShort[I];
          Inc(LAbsCount);
        end;
      end;
    end;
    if LAbsCount >= 2 then
    begin
      LRelGate := -0.691 + 10.0 * Log10(LAbsSum / LAbsCount) - 20.0;
      LStCount := 0;
      for I := 0 to LShortCount - 1 do
      begin
        if LShort[I] > 1E-15 then
        begin
          LLoud := -0.691 + 10.0 * Log10(LShort[I]);
          if LLoud > LRelGate then
          begin
            LShort[LStCount] := LLoud;
            Inc(LStCount);
          end;
        end;
      end;
      if LStCount >= 2 then
      begin
        SortDoubles(LShort, LStCount);
        LP10Idx := Max(0, Min(LStCount - 1, Round((LStCount - 1) * 0.10)));
        LP95Idx := Max(0, Min(LStCount - 1, Round((LStCount - 1) * 0.95)));
        Result.LoudnessRangeLu := Max(0.0, LShort[LP95Idx] - LShort[LP10Idx]);
      end;
    end;
  end
  else
    Result.ShortTermMaxLufs := Result.IntegratedLufs;

  Result.CrestFactorDb := Max(0.0, Result.TruePeakDbTp - Result.IntegratedLufs);
end;

function FormatSignedDb(const ADb: Double): String;
begin
  if ADb >= 0.0 then
    Result := '+' + Format('%.1f', [ADb])
  else
    Result := Format('%.1f', [ADb]);
end;

function EstimateEqLoudnessShiftDb(const ABandRmsDb: TMasteringBandArray;
  const ASettings: TMasteringSettings): Double;
var
  I: Integer;
  LEnergy, LWeighted, LSumE, LGainLin: Double;
  LGains: array[0..3] of Double;
begin
  { Estimate net broadband loudness shift induced by the 4-band EQ using Pass A band weights }
  LGains[0] := ASettings.LowShelfDb * 0.65;   { K-weighting attenuates sub band }
  LGains[1] := ASettings.LowMidDb * 0.85;
  LGains[2] := ASettings.PresenceDb * 1.00;
  LGains[3] := ASettings.HighAirDb * 0.90;
  LSumE := 0.0;
  LWeighted := 0.0;
  for I := 0 to 3 do
  begin
    LEnergy := Power(10.0, ABandRmsDb[I] / 10.0);
    LGainLin := Power(10.0, LGains[I] / 10.0);
    LSumE := LSumE + LEnergy;
    LWeighted := LWeighted + LEnergy * LGainLin;
  end;
  if LSumE > 1E-18 then
    Result := 10.0 * Log10(LWeighted / LSumE)
  else
    Result := 0.0;
end;

function ResolveMasteringPlan(const ARequested: TMasteringSettings;
  const AInputMetrics: TMasteringMetrics;
  const ASourceProfile: TAcousticProfile): TMasteringPlan;
var
  LS: TMasteringSettings;
  LCrestGuard, LDensity01, LSubRelDb, LAirRelDb, LMidRefDb, LLmPrDiffDb: Double;
  LTargetSubRelDb, LTargetAirRelDb, LTargetLmPrDb, LDarkWarm01: Double;
  LEqShiftDb, LRawTrimDb, LProjectedPeak, LCompLossDb: Double;
begin
  Result := Default(TMasteringPlan);
  LS := ARequested;
  ValidateMasteringSettings(LS);

  { Automatic crest-factor guard: if an existing rendered WAV is already tightly
    compressed/glued (CrestFactor < 10 dB), progressively back off extra mastering
    bus compression so we never double-squash transients. }
  if AInputMetrics.Valid then
    LCrestGuard := ClampDouble((AInputMetrics.CrestFactorDb - 6.5) / 5.5, 0.15, 1.0)
  else
    LCrestGuard := 1.0;

  if LS.Preset = mpAuto then
  begin
    LS := DefaultMasteringSettings(mpAuto);
    LS.DitherEnabled := ARequested.DitherEnabled;
    LS.DitherSeed := ARequested.DitherSeed;

    if ASourceProfile.Valid then
    begin
      Result.Origin := 'auto_source_matched';
      { Continuous density/punch index from source physical measurements (zero genre branches) }
      LDensity01 := ClampDouble(
        0.50 * (1.0 - ClampDouble(ASourceProfile.DynamicRange01, 0.0, 1.0)) +
        0.30 * ClampDouble(ASourceProfile.Punch01, 0.0, 1.0) +
        0.20 * ClampDouble(ASourceProfile.Grit01, 0.0, 1.0), 0.0, 1.0);
      LS.TargetLufs := LerpDouble(-15.5, -11.0, LDensity01);
      LS.CeilingDbTp := -1.0;
      LS.HighPassHz := LerpDouble(22.0, 28.0, LDensity01);
      LS.GlueAmount01 := LerpDouble(0.18, 0.55, LDensity01) * LCrestGuard;
      LS.Warmth01 := LerpDouble(0.0, 0.28, ClampDouble(ASourceProfile.Grit01, 0.0, 1.0)) * LCrestGuard;
      LS.MonoBelowHz := LerpDouble(105.0, 140.0, ClampDouble(ASourceProfile.SubWeight01, 0.0, 1.0));
      LS.StereoWidth := ClampDouble(LerpDouble(0.98, 1.12, ClampDouble(ASourceProfile.StereoWidth01, 0.0, 1.0)), 0.95, 1.15);

      { Continuous 4-band source-matched tonal balance (Sub, LowMid, Presence, Air)
        derived directly from physical TAcousticProfile measurements — zero genre branches! }
      if AInputMetrics.Valid then
      begin
        LMidRefDb := 0.5 * (AInputMetrics.BandRmsDb[1] + AInputMetrics.BandRmsDb[2]);
        LSubRelDb := AInputMetrics.BandRmsDb[0] - LMidRefDb;
        LAirRelDb := AInputMetrics.BandRmsDb[3] - LMidRefDb;
        LLmPrDiffDb := AInputMetrics.BandRmsDb[1] - AInputMetrics.BandRmsDb[2];

        { Target sub & air relative to midrange from continuous SubWeight01, Brightness01 & Rolloff85Hz }
        LTargetSubRelDb := LerpDouble(-7.0, -0.8, ClampDouble(ASourceProfile.SubWeight01, 0.0, 1.0));
        LDarkWarm01 := ClampDouble(
          0.55 * (1.0 - ClampDouble(ASourceProfile.Brightness01, 0.0, 1.0)) +
          0.45 * ClampDouble((6200.0 - ASourceProfile.Rolloff85Hz) / 4200.0, 0.0, 1.0), 0.0, 1.0);
        LTargetAirRelDb := LerpDouble(-6.5, -14.8, LDarkWarm01);
        { Target LowMid-vs-Presence warmth tilt: dark/warm low-centroid sources carry
          +1.5..+2.8 dB fuller LowMid over Presence; crisp bright sources sit near 0 dB }
        LTargetLmPrDb := LerpDouble(-0.4, 2.4, LDarkWarm01);

        LS.LowShelfDb := ClampDouble((LTargetSubRelDb - LSubRelDb) * 0.45, -2.8, 2.8);
        LS.HighAirDb := ClampDouble((LTargetAirRelDb - LAirRelDb) * 0.52, -3.0, 2.5);
        { Split half of LowMid-vs-Presence tilt onto warm 260 Hz body and opposing 2.5 kHz presence }
        if Abs(LTargetLmPrDb - LLmPrDiffDb) > 0.6 then
        begin
          LS.LowMidDb := ClampDouble((LTargetLmPrDb - LLmPrDiffDb) * 0.28, -1.8, 1.8);
          LS.PresenceDb := ClampDouble(-(LTargetLmPrDb - LLmPrDiffDb) * 0.22, -1.6, 1.6);
        end;
        { Extra stereo-width nudge when input mix is noticeably narrower than source }
        if (AInputMetrics.StereoCorrelation > 0.72) and (ASourceProfile.StereoWidth01 >= 0.45) then
          LS.StereoWidth := ClampDouble(LS.StereoWidth + (AInputMetrics.StereoCorrelation - 0.72) * 0.45, 0.95, 1.24);
      end;

      Result.SummaryText := Format(
        'Auto (Match Source): target %.1f LUFS, %.1f dBTP, crest guard %.0f%%, Low %s / LM %s / Pres %s / Air %s dB',
        [LS.TargetLufs, LS.CeilingDbTp, LCrestGuard * 100.0,
         FormatSignedDb(LS.LowShelfDb), FormatSignedDb(LS.LowMidDb),
         FormatSignedDb(LS.PresenceDb), FormatSignedDb(LS.HighAirDb)]);
    end
    else
    begin
      Result.Origin := 'auto_self_balanced';
      LS.TargetLufs := -13.5;
      LS.CeilingDbTp := -1.0;
      LS.HighPassHz := 24.0;
      LS.GlueAmount01 := 0.32 * LCrestGuard;
      LS.Warmth01 := 0.08 * LCrestGuard;
      LS.MonoBelowHz := 125.0;
      LS.StereoWidth := 1.03;
      if AInputMetrics.Valid then
      begin
        LMidRefDb := 0.5 * (AInputMetrics.BandRmsDb[1] + AInputMetrics.BandRmsDb[2]);
        if (AInputMetrics.BandRmsDb[3] - LMidRefDb) < -14.0 then
          LS.HighAirDb := ClampDouble((-14.0 - (AInputMetrics.BandRmsDb[3] - LMidRefDb)) * 0.25, 0.0, 1.8);
        if (AInputMetrics.BandRmsDb[1] - AInputMetrics.BandRmsDb[2]) > 4.5 then
          LS.LowMidDb := ClampDouble(-0.25 * ((AInputMetrics.BandRmsDb[1] - AInputMetrics.BandRmsDb[2]) - 4.5), -1.5, 0.0);
      end;
      Result.SummaryText := Format(
        'Auto (Self-Balanced): target %.1f LUFS, %.1f dBTP, crest guard %.0f%%',
        [LS.TargetLufs, LS.CeilingDbTp, LCrestGuard * 100.0]);
    end;
  end
  else if LS.Preset = mpCustom then
  begin
    Result.Origin := 'custom';
    Result.SummaryText := Format('Custom Master: target %.1f LUFS, %.1f dBTP',
      [LS.TargetLufs, LS.CeilingDbTp]);
  end
  else
  begin
    Result.Origin := 'preset';
    { Apply gentle crest-factor guard to preset glue compression as well }
    LS.GlueAmount01 := LS.GlueAmount01 * LerpDouble(0.50, 1.0, LCrestGuard);
    Result.SummaryText := Format('%s: target %.1f LUFS, %.1f dBTP',
      [MasteringPresetLabel(LS.Preset), LS.TargetLufs, LS.CeilingDbTp]);
  end;

  ValidateMasteringSettings(LS);
  Result.Settings := LS;
  Result.CrestGuardScale := LCrestGuard;

  { Compute analytical pre-limiter loudness gain compensating for EQ tilt & expected limiting }
  if AInputMetrics.Valid and (AInputMetrics.IntegratedLufs > -69.0) then
  begin
    LEqShiftDb := EstimateEqLoudnessShiftDb(AInputMetrics.BandRmsDb, LS);
    LCompLossDb := LS.GlueAmount01 * 0.35;
    LRawTrimDb := (LS.TargetLufs - AInputMetrics.IntegratedLufs) - LEqShiftDb + LCompLossDb;
    LProjectedPeak := AInputMetrics.TruePeakDbTp + LRawTrimDb + Max(0.0, LEqShiftDb);
    { If limiter will shave peaks, add a small gentle loudness compensation so integrated LUFS lands on target }
    if LProjectedPeak > LS.CeilingDbTp then
      LRawTrimDb := LRawTrimDb + ClampDouble((LProjectedPeak - LS.CeilingDbTp) * 0.16, 0.0, 1.6);
    Result.PreGainDb := ClampDouble(LRawTrimDb, -14.0, 18.0);
  end
  else
    Result.PreGainDb := 0.0;
end;

function MeasureWaveMasteringMetrics(const AReader: TWaveFrameReader;
  const AProgress: TWorkProgressCallback): TMasteringMetrics;
var
  LMeter: TMasteringMeter;
  LBlock: TAudioSamples;
  LFrames, LDone: Int64;
  I, LCh, LCount: Integer;
  LL, LR: Double;
begin
  if AReader = nil then
    raise EAudio.Create('WAVE reader is required for mastering analysis');
  AReader.SeekFrame(0);
  LFrames := AReader.FrameCount;
  LCh := AReader.Channels;
  LMeter := TMasteringMeter.Create(AReader.SampleRate, LCh);
  try
    LDone := 0;
    while True do
    begin
      LBlock := AReader.ReadFrames(4096);
      if Length(LBlock) = 0 then Break;
      LCount := Length(LBlock) div LCh;
      for I := 0 to LCount - 1 do
      begin
        LL := LBlock[I * LCh];
        if LCh >= 2 then LR := LBlock[I * LCh + 1]
        else LR := LL;
        LMeter.FeedFrame(LL, LR);
      end;
      Inc(LDone, LCount);
      if Assigned(AProgress) then
        ReportWork(AProgress, 'master_analyze', wuFrames, LDone, Max(Int64(1), LFrames));
    end;
    LMeter.FlushTruePeakTail;
    Result := LMeter.Snapshot;
  finally
    LMeter.Free;
  end;
end;

function MasterWaveStream(const AReader: TWaveFrameReader;
  const ASink: TAudioByteSink;
  const ARequested: TMasteringSettings;
  const ASourceProfile: TAcousticProfile;
  const AProgress: TWorkProgressCallback): TMasteringReport;
const
  CBlockFrames = 4096;
var
  LRate, LCh, LOutCh, LCount, I, LLatency, LSkipped, LOutPos: Integer;
  LTotalFrames, LDone: Int64;
  LPlan: TMasteringPlan;
  LS: TMasteringSettings;
  LHpf, LLows, LLowMid, LPres, LAir: TBiquadFilter;
  LWidthFx: TStereoWidthEffect;
  LWarmthFx: TTapeWarmthEffect;
  LComp: TStereoCompressor;
  LLimiter: TTruePeakLimiter;
  LOutMeter: TMasteringMeter;
  LWriter: TWavePcm16Writer;
  LBq: TBiquadSettings;
  LCompSet: TCompressorSettings;
  LPreGainLin, LL, LR, LOutL, LOutR, LMaxCompGr: Double;
  LInBlock, LOutBlock: TAudioSamples;

  procedure PushSampleToOut(const AOutL, AOutR: Double);
  begin
    if LSkipped < LLatency then
    begin
      Inc(LSkipped);
      Exit;
    end;
    LOutMeter.FeedFrame(AOutL, AOutR);
    if LOutCh = 1 then
    begin
      LOutBlock[LOutPos] := 0.5 * (AOutL + AOutR);
      Inc(LOutPos);
    end
    else
    begin
      LOutBlock[LOutPos] := AOutL;
      LOutBlock[LOutPos + 1] := AOutR;
      Inc(LOutPos, 2);
    end;
    if LOutPos >= CBlockFrames * LOutCh then
    begin
      LWriter.AppendSamples(LOutBlock);
      LOutPos := 0;
    end;
  end;

begin
  if AReader = nil then
    raise EAudio.Create('WAVE reader is required for mastering');
  if ASink = nil then
    raise EAudio.Create('Audio byte sink is required for mastering');

  Result := Default(TMasteringReport);
  LRate := AReader.SampleRate;
  LCh := AReader.Channels;
  LOutCh := LCh;
  if LOutCh > 2 then LOutCh := 2;
  LTotalFrames := AReader.FrameCount;
  if LTotalFrames <= 0 then
    raise EAudio.Create('Cannot master an empty audio stream');

  { Pass A: Streaming loudness, true-peak & 4-band spectral measurement }
  Result.InputMetrics := MeasureWaveMasteringMetrics(AReader, AProgress);
  LPlan := ResolveMasteringPlan(ARequested, Result.InputMetrics, ASourceProfile);
  Result.Plan := LPlan;
  LS := LPlan.Settings;

  { Build Pass B mastering chain }
  LHpf := nil;
  LLows := nil;
  LLowMid := nil;
  LPres := nil;
  LAir := nil;
  LWidthFx := nil;
  LWarmthFx := nil;
  LComp := nil;
  LLimiter := nil;
  LOutMeter := nil;
  LWriter := nil;
  try
    if LS.HighPassHz > 0.0 then
    begin
      LBq := DefaultBiquadSettings;
      LBq.Kind := bkHighPass;
      LBq.FrequencyHz := Min(LS.HighPassHz, LRate * 0.40);
      LBq.Q := 0.70710678;
      LHpf := TBiquadFilter.Create(LRate, LBq, 2);
    end;

    if Abs(LS.LowShelfDb) > 0.02 then
    begin
      LBq := DefaultBiquadSettings;
      LBq.Kind := bkLowShelf;
      LBq.FrequencyHz := Min(100.0, LRate * 0.40);
      LBq.Q := 0.68;
      LBq.GainDb := LS.LowShelfDb;
      LLows := TBiquadFilter.Create(LRate, LBq, 2);
    end;

    if Abs(LS.LowMidDb) > 0.02 then
    begin
      LBq := DefaultBiquadSettings;
      LBq.Kind := bkPeak;
      LBq.FrequencyHz := Min(260.0, LRate * 0.40);
      LBq.Q := 0.85;
      LBq.GainDb := LS.LowMidDb;
      LLowMid := TBiquadFilter.Create(LRate, LBq, 2);
    end;

    if Abs(LS.PresenceDb) > 0.02 then
    begin
      LBq := DefaultBiquadSettings;
      LBq.Kind := bkPeak;
      LBq.FrequencyHz := Min(2500.0, LRate * 0.42);
      LBq.Q := 0.75;
      LBq.GainDb := LS.PresenceDb;
      LPres := TBiquadFilter.Create(LRate, LBq, 2);
    end;

    if Abs(LS.HighAirDb) > 0.02 then
    begin
      { 5200 Hz shelf corner accurately shapes the 3.5-16 kHz Air meter band
        (unlike 9500 Hz which missed 4-8 kHz guitar fizz / brightness balance) }
      LBq := DefaultBiquadSettings;
      LBq.Kind := bkHighShelf;
      LBq.FrequencyHz := Min(5200.0, LRate * 0.44);
      LBq.Q := 0.65;
      LBq.GainDb := LS.HighAirDb;
      LAir := TBiquadFilter.Create(LRate, LBq, 2);
    end;

    if (LOutCh = 2) and ((LS.MonoBelowHz > 0.0) or (Abs(LS.StereoWidth - 1.0) > 0.005)) then
      LWidthFx := TStereoWidthEffect.Create(LRate, Max(60.0, LS.MonoBelowHz), LS.StereoWidth);

    if LS.Warmth01 > 0.01 then
      LWarmthFx := TTapeWarmthEffect.Create(LRate, LS.Warmth01 * 0.65, 0.0,
        Min(LRate * 0.44, LerpDouble(17500.0, 12800.0, LS.Warmth01)),
        Min(0.65, LS.Warmth01 * 0.75));

    if LS.GlueAmount01 > 0.02 then
    begin
      LCompSet := DefaultCompressorSettings;
      { Threshold anchored relative to input loudness so glue engages musically }
      if Result.InputMetrics.Valid and (Result.InputMetrics.IntegratedLufs > -60.0) then
        LCompSet.ThresholdDb := ClampDouble(
          Result.InputMetrics.IntegratedLufs + LerpDouble(4.0, -1.5, LS.GlueAmount01),
          -30.0, -4.0)
      else
        LCompSet.ThresholdDb := -14.0;
      LCompSet.Ratio := LerpDouble(1.20, 2.35, LS.GlueAmount01);
      LCompSet.KneeDb := 6.0;
      LCompSet.AttackSeconds := LerpDouble(0.032, 0.020, LS.GlueAmount01);
      LCompSet.ReleaseSeconds := LerpDouble(0.210, 0.135, LS.GlueAmount01);
      LCompSet.MakeupDb := 0.0;
      LComp := TStereoCompressor.Create(LRate, LCompSet);
    end;

    LLimiter := TTruePeakLimiter.Create(LRate, LS.CeilingDbTp, 0.085, 0.002);
    LLatency := LLimiter.LatencyFrames;
    LOutMeter := TMasteringMeter.Create(LRate, LOutCh);
    LWriter := TWavePcm16Writer.Create(ASink, LRate, LOutCh, LTotalFrames);
    LWriter.EnableDither(LS.DitherEnabled, LS.DitherSeed);

    LPreGainLin := Power(10.0, LPlan.PreGainDb / 20.0);
    LMaxCompGr := 0.0;
    LSkipped := 0;
    LOutPos := 0;
    SetLength(LOutBlock, CBlockFrames * LOutCh);

    { Pass B: Rewind and stream through mastering DSP chain }
    AReader.SeekFrame(0);
    LDone := 0;
    while True do
    begin
      LInBlock := AReader.ReadFrames(CBlockFrames);
      if Length(LInBlock) = 0 then Break;
      LCount := Length(LInBlock) div LCh;
      for I := 0 to LCount - 1 do
      begin
        LL := LInBlock[I * LCh];
        if LCh >= 2 then LR := LInBlock[I * LCh + 1]
        else LR := LL;

        if LHpf <> nil then LHpf.ProcessStereo(LL, LR, LL, LR);
        if LLows <> nil then LLows.ProcessStereo(LL, LR, LL, LR);
        if LLowMid <> nil then LLowMid.ProcessStereo(LL, LR, LL, LR);
        if LPres <> nil then LPres.ProcessStereo(LL, LR, LL, LR);
        if LAir <> nil then LAir.ProcessStereo(LL, LR, LL, LR);
        if LWidthFx <> nil then LWidthFx.Process(LL, LR, LL, LR);
        if LWarmthFx <> nil then LWarmthFx.Process(LL, LR, LL, LR);
        if LComp <> nil then
        begin
          LComp.Process(LL, LR, LL, LR);
          if LComp.ReductionDb > LMaxCompGr then
            LMaxCompGr := LComp.ReductionDb;
        end;

        LL := LL * LPreGainLin;
        LR := LR * LPreGainLin;
        LLimiter.Process(LL, LR, LOutL, LOutR);
        PushSampleToOut(LOutL, LOutR);
      end;
      Inc(LDone, LCount);
      if Assigned(AProgress) then
        ReportWork(AProgress, 'master_render', wuFrames, LDone, Max(Int64(1), LTotalFrames));
    end;

    { Drain exact limiter lookahead latency so output aligns sample-for-sample }
    for I := 1 to LLatency do
    begin
      LLimiter.Process(0.0, 0.0, LOutL, LOutR);
      PushSampleToOut(LOutL, LOutR);
    end;

    if LOutPos > 0 then
    begin
      SetLength(LOutBlock, LOutPos);
      LWriter.AppendSamples(LOutBlock);
    end;
    LWriter.Finish;

    LOutMeter.FlushTruePeakTail;
    Result.OutputMetrics := LOutMeter.Snapshot;
    Result.GainAppliedDb := LPlan.PreGainDb;
    Result.MaxLimiterGrDb := LLimiter.MaxReductionDb;
    Result.MaxCompGrDb := LMaxCompGr;
  finally
    LWriter.Free;
    LOutMeter.Free;
    LLimiter.Free;
    LComp.Free;
    LWarmthFx.Free;
    LWidthFx.Free;
    LAir.Free;
    LPres.Free;
    LLowMid.Free;
    LLows.Free;
    LHpf.Free;
  end;
end;

end.
