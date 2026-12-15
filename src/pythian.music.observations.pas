(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.observations;

{$mode delphi}
{$H+}

interface

uses pythian.audio, pythian.analysis, pythian.tonal, pythian.pitch.track,
  pythian.progress, pythian.beat.wave;

const
  MusicalObservationVersion = 1;
  MaximumMusicalObservationFrames = 2000000;
  MusicalObservationSeconds = 30;
  MusicalPitchSeconds = 8;
  MusicalPitchRate = 8000;

type
  TVocalSeparationMode = (vmInclude, vmRemove, vmSplit);
  TChannelPitchSpans = array of TPitchSpans;
  TChannelBeatEvidence = array of TWaveBeatEvidence;
  TLeadMidiSeries = array of Integer;
  TEnvelopeSeries = array of Double;
  TMovingSpectrum = record
    PitchHz: Double; { harmonic estimate before MIDI rounding }
    CenterFrame: Integer; { source time of this FFT, shared by several feature hops }
    CenterHz, Power: Double; { matched peaks of the accepted series only }
  end;
  TMovingSpectra = array of TMovingSpectrum;
  TMusicalObservations = record
    AnalysisOptions: TAnalysisOptions;
    Features: TAudioFeatures;
    { Same FFT pass, explicit low/mid/high spectral-change measurements.
      These are bands of the mix, never separated instrument tracks. }
    Bands: TAudioBandSeriesArray;
    Tonal: TTonalReport;
    ChannelPitches: TChannelPitchSpans;
    { Pulse proposals use the same already resampled first-eight-second channel
      as periodic pitch. They are not whole-track tempo/downbeat truth. }
    ChannelBeats: TChannelBeatEvidence;
    PitchFrames: Integer;
    MeanCentroidHz: Double;
    MinimumRms: Double;
    MaximumRms: Double;
    { Optional HPSS-separated harmonic/bass/percussive feature streams for
      role-aware proposal extraction without mix cross-talk. }
    HasSeparatedFeatures: Boolean;
    HasHiResChroma: Boolean;
    PercussiveRatio: Double;
    HarmonicFeatures: TAudioFeatures;
    BassFeatures: TAudioFeatures;
    LeadSpectralMidi: TLeadMidiSeries;
    MovingMidi: TLeadMidiSeries; { experimental short-window harmonic runs, -1 if ambiguous }
    MovingSpectra: TMovingSpectra;
    PercussiveBands: TAudioBandSeriesArray;
    SubKickShare01: TEnvelopeSeries; { 0..1 fraction of 0..200 Hz percussive magnitude below 105 Hz }
    UpperAttacks: TEnvelopeSeries; { optional full-rate broadband attack strength per FFT window }
    { Aligned per-feature-hop RMS envelopes for Input WAV Clip X-Ray visualization }
    HarmonicEnv: TEnvelopeSeries;
    PercussiveEnv: TEnvelopeSeries;
    { Experimental stereo Mid/Side vocal separation outputs (pure Pascal DSP) }
    VocalMode: TVocalSeparationMode;
    VocalSeparationAvailable: Boolean;
    VocalMonoFallback: Boolean;
    VocalPresenceRatio: Double;
    VocalSpectralMidi: TLeadMidiSeries;
    VocalEnv: TEnvelopeSeries;
    VocalProminence: TEnvelopeSeries;
  end;

function VocalModeToString(const AMode: TVocalSeparationMode): String;
function StringToVocalMode(const AValue: String): TVocalSeparationMode;

{ Experimental measurements, never admitted notes, roles or key truth.
  Chroma and sound features cover the complete bounded clip. Each channel's
  periodic-pitch hypotheses cover only its first eight seconds at 8 kHz.
  Reuses primary analysis, tonal, resampling and pitch implementations.
  Callback exceptions propagate; no partial result is published. }
function MeasureMusicalObservations(const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations; overload;
function MeasureMusicalObservations(const AClip: TAudioClip;
  const AVocalMode: TVocalSeparationMode;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations; overload;
{ Same bounded measurement, also returning owned detached HPSS Harmonic and
  Percussive clips (nil when HPSS was skipped for short clips) so callers such
  as acoustic profiling or Studio Clip X-Ray can reuse the exact separation
  without running STFT median filtering twice. Caller frees both clips. }
function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
  out AHarmonicClip, APercussiveClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations; overload;
function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
  const AVocalMode: TVocalSeparationMode;
  out AHarmonicClip, APercussiveClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations; overload;

implementation

uses SysUtils, Math, pythian.onset, pythian.resample, pythian.beat,
  pythian.separation, pythian.biquad, pythian.fourier;

function VocalModeToString(const AMode: TVocalSeparationMode): String;
begin
  case AMode of
    vmRemove: Result := 'remove';
    vmSplit:  Result := 'split';
  else
    Result := 'include';
  end;
end;

function StringToVocalMode(const AValue: String): TVocalSeparationMode;
var
  LS: String;
begin
  LS := LowerCase(Trim(AValue));
  if (LS = 'remove') or (LS = 'strip') or (LS = 'instrumental') then
    Result := vmRemove
  else if (LS = 'split') or (LS = 'track') or (LS = 'separate') then
    Result := vmSplit
  else
    Result := vmInclude;
end;

{ The separated percussion pass runs at a lower rate on large recordings.
  Keep short, broad attacks above 4 kHz from the original spectrum. A rise
  in a single harmonic, a broadband body transient or a continuous wash
  is insufficient. These are experimental attack strengths, not stems. }
function MeasureMusicalBands(const AClip: TAudioClip; const AOptions: TAnalysisOptions;
  out AUpperAttacks: TEnvelopeSeries; const AProgress: TWorkProgressCallback): TAudioBandAnalysis;
var
  I, J, N, LPre, LNear, LAfter, LHold, LAttack, LLast: Integer;
  LMean, LLevel, LRise: array[1..5] of Double;
  LWidth, LContrast, LAir, LScore, LFloor, LStepMs: Double;
  LBands: TAudioBandSeriesArray;

  function Level(const ABand, AFirst, ALast: Integer): Double;
  var
    K: Integer;
  begin
    Result := 0.0;
    for K := AFirst to ALast do
      Result := Result + LBands[ABand].Magnitude[K];
    Result := Result / (ALast - AFirst + 1);
  end;

begin
  AUpperAttacks := nil;
  if AClip.SampleRate < 32000 then
    Exit(AnalyzeAudioBands(AClip, AOptions, [0, 200, 2000, AClip.SampleRate / 2], AProgress));

  Result := AnalyzeAudioBands(AClip, AOptions,
    [0, 200, 2000, 4100, 6200, 9400, 14500, AClip.SampleRate / 2], AProgress);
  LBands := Result.Bands;
  N := Length(Result.Features);
  LStepMs := 1000.0 * AOptions.HopFrames / AClip.SampleRate;
  LPre := Round(52.0 / LStepMs);
  LNear := Round(23.0 / LStepMs);
  LAfter := Round(58.0 / LStepMs);
  LHold := Round(70.0 / LStepMs);
  if N > LPre + LAfter then
  begin
    SetLength(AUpperAttacks, N);
    for J := 1 to 5 do
      LMean[J] := Level(J, 0, N - 1);
    LLast := -LHold;
    for I := LPre to N - LAfter - 1 do
    begin
      if Result.Features[I].Silent or
         (Result.Features[I + LAfter].ValidFrames < AOptions.WindowFrames) then Continue;
      LWidth := 10.0;
      LContrast := 10.0;
      for J := 1 to 5 do
      begin
        LLevel[J] := Level(J, I, I + 1);
        LFloor := Max(1E-7, Max(0.05 * LMean[J], Level(J, I - LPre, I - LNear)));
        LRise[J] := LLevel[J] / LFloor;
        if J < 3 then Continue;
        { Require energy in every upper band, with some ring after the edge. }
        if Level(J, I + LNear, I + LAfter) < LLevel[J] / 3.0 then
        begin
          LWidth := 0.0;
          Break;
        end;
        LWidth := Min(LWidth, LLevel[J] / Max(1E-7, LMean[J]));
        LContrast := Min(LContrast, LRise[J]);
      end;
      if (LWidth < 1.15) or (LContrast < 1.5) then Continue;
      LAir := LLevel[3] + LLevel[4] + LLevel[5];
      if (LAir < 0.22 * LLevel[1]) or
         (LLevel[4] + LLevel[5] < 0.52 * LLevel[2]) or
         (LLevel[5] < 0.21 * (LLevel[3] + LLevel[4])) or
         ((LRise[1] > 1.65) and (LLevel[1] > LAir)) or
         ((LRise[2] > LContrast) and (LLevel[2] > LAir * 0.5)) then Continue;

      { One maximum per transient, with strength relative to the local
        background and this window's upper-band level. }
      LScore := Min(1.0, Sqrt(LWidth) * (1.0 - 1.0 / LContrast));
      LAttack := I;
      if LAttack - LLast < LHold then
      begin
        if AUpperAttacks[LLast] >= LScore then Continue;
        AUpperAttacks[LLast] := 0.0;
      end;
      AUpperAttacks[LAttack] := LScore;
      LLast := LAttack;
    end;
  end;

  { Return the usual three bands. Positive flux was normalized by the
    same full-spectrum magnitude in all sub-bands. }
  for J := 3 to High(LBands) do
    for I := 0 to N - 1 do
    begin
      LBands[2].Magnitude[I] := LBands[2].Magnitude[I] + LBands[J].Magnitude[I];
      LBands[2].PositiveFlux[I] := LBands[2].PositiveFlux[I] + LBands[J].PositiveFlux[I];
    end;
  Result.Bands[2].UpperHz := AClip.SampleRate / 2;
  SetLength(Result.Bands, 3);
end;

function LowPassBassClip(const ASource: TAudioClip): TAudioClip;
var
  LFilter: TBiquadFilter;
  LSet: TBiquadSettings;
  LSamples: TAudioSamples;
  I: Integer;
  LVal: Double;
begin
  LSet := DefaultBiquadSettings;
  LSet.Kind := bkLowPass;
  LSet.FrequencyHz := Min(260.0, ASource.SampleRate * 0.4);
  LSet.Q := 0.707;
  LFilter := TBiquadFilter.Create(ASource.SampleRate, LSet, 1);
  try
    SetLength(LSamples, ASource.FrameCount);
    for I := 0 to ASource.FrameCount - 1 do
    begin
      if ASource.Channels = 2 then
        LVal := 0.5 * (ASource.SampleAt(I, 0) + ASource.SampleAt(I, 1))
      else
        LVal := ASource.SampleAt(I, 0);
      LSamples[I] := LFilter.Process(LVal);
    end;
    Result := TAudioClip.Create(ASource.SampleRate, 1, LSamples);
  finally
    LFilter.Free;
  end;
end;

{ High-resolution band-separated harmonic/bass/lead spectrum at 8 kHz with a
  4096-point Hann FFT (1.953 Hz bin spacing, <0.3 semitone accuracy down to E1).
  Avoids the 46.875 Hz bin aliasing of 1024-point onset FFTs at 48 kHz while
  mapping aligned feature entries back onto the base observation grid. }
{ Experimental short-window fundamental tracking. A dense group of partials
  changing together can be a passing note below the lead band's cutoff.
  Keep the longer window for harmony and for ambiguous mixtures. }
procedure MovingFundamentals(const AMono: TAudioClip;
  const AFeatures: TAudioFeatures; const ASampleRate: Integer;
  const ASilence: Double; out APitches: TLeadMidiSeries; out ASpectra: TMovingSpectra;
  const AProgress: TWorkProgressCallback);
const
  WindowSize = 1024;  { 128 ms at MusicalPitchRate }
  Hop = 256;
  PeakLimit = 16;
  PartialLimit = 12;
type
  TPeak = record
    Hz, Power: Double;
  end;
  TPartials = set of 1..PartialLimit;
  TSupport = record
    HasBase: Boolean;
    LowerOdd: TPartials;
    Spectrum: TMovingSpectrum;
  end;
var
  LWindow, LReal, LImag: TFourierValues;
  LPower: array[0..WindowSize div 2] of Double;
  LPeaks: array[0..PeakLimit-1] of TPeak;
  LRaw, LStable: TLeadMidiSeries;
  LSupport: array of TSupport;
  LFrames, H, I, J, LFirst, LLast, LChanges, LPrevious: Integer;
  LCenter: Double;

  function Fundamental(const ACenter: Integer; out ASupport: TSupport): Integer;
  var
    B, K, N, D, P, LIndex, LCount, LHits: Integer;
    LTotal, LOffset, LFrequency, LCandidate, LError, LMatched, LScore,
      LBest, LEnergy, LMissingPower, LWeightedHz: Double;
    LSeen, LOdd: TPartials;
    LMissingPitch: Integer;
  begin
    Result := -1;
    ASupport := Default(TSupport);
    LMissingPower := 0;
    LMissingPitch := -1;
    LOdd := [];
    LEnergy := 0;
    for B := 0 to WindowSize - 1 do
    begin
      LIndex := ACenter + B - WindowSize div 2;
      if (LIndex >= 0) and (LIndex < AMono.FrameCount) then
        LReal[B] := AMono.SampleAt(LIndex, 0) * LWindow[B]
      else LReal[B] := 0;
      LImag[B] := 0;
      LEnergy := LEnergy + Sqr(LReal[B]);
    end;
    if LEnergy <= Sqr(ASilence) * WindowSize * 0.375 then Exit;
    Fourier(LReal, LImag);
    for B := 0 to High(LPower) do
      LPower[B] := Sqr(LReal[B]) + Sqr(LImag[B]);
    LCount := 0;
    LTotal := 0;
    for B := 10 to 384 do
    begin
      if (LPower[B] <= LPower[B-1]) or (LPower[B] < LPower[B+1]) then Continue;
      LTotal := LTotal + LPower[B];
      K := LCount;
      while (K > 0) and (LPower[B] > LPeaks[K-1].Power) do
      begin
        if K < PeakLimit then LPeaks[K] := LPeaks[K-1];
        Dec(K);
      end;
      if K = PeakLimit then Continue;
      LOffset := 0.5 * (LPower[B-1] - LPower[B+1]) /
        (LPower[B-1] + LPower[B+1] - 2 * LPower[B]);
      LPeaks[K].Hz := (B + LOffset) * (MusicalPitchRate / WindowSize);
      LPeaks[K].Power := LPower[B];
      if LCount < PeakLimit then Inc(LCount);
    end;
    if (LCount < 3) or (LTotal <= 0) then Exit;
    LBest := 0;
    { Test subharmonics of the strongest peaks. Weight by explained power,
      require distinct partials, penalize missing fundamentals and reject
      even-only series that would invent a lower octave. }
    for N := 0 to Min(5, LCount-1) do
      for D := 1 to 9 do
      begin
        LCandidate := LPeaks[N].Hz / D;
        if (LCandidate < 80) or (LCandidate > 660) then Continue;
        LSeen := [];
        LHits := 0;
        LMatched := 0;
        LWeightedHz := 0;
        LFrequency := 0;
        for K := 0 to LCount - 1 do
        begin
          if LPeaks[K].Power < LTotal * 0.012 then Break;
          P := Round(LPeaks[K].Hz / LCandidate);
          if (P < 1) or (P > PartialLimit) or (P in LSeen) then Continue;
          LError := Abs(LPeaks[K].Hz - P * LCandidate);
          if LError > Max(4.0, LPeaks[K].Hz * 0.016) then Continue;
          Include(LSeen, P);
          Inc(LHits);
          LMatched := LMatched + LPeaks[K].Power;
          LWeightedHz := LWeightedHz + LPeaks[K].Power * LPeaks[K].Hz;
          LFrequency := LFrequency + LPeaks[K].Power * LPeaks[K].Hz / P;
        end;
        if (LHits < 3) or (LMatched < 0.57 * LTotal) or
           (LSeen * [1,3,5,7,9,11] = []) or (LSeen * [1,2,3] = []) then Continue;
        LScore := LMatched;
        if not (1 in LSeen) then
        begin
          { Retain an octave alternative before penalizing the missing
            fundamental. Its second partial must actually be present. }
          if (2 in LSeen) and (LMatched > LMissingPower) then
          begin
            LMissingPower := LMatched;
            LMissingPitch := Round(69 + 12 * Log2(LFrequency / (440 * LMatched)));
            LOdd := LSeen * [3,5,7,9,11];
          end;
          LScore := LScore * 0.83;
        end;
        if LScore <= LBest then Continue;
        LBest := LScore;
        ASupport.HasBase := 1 in LSeen;
        ASupport.Spectrum.PitchHz := LFrequency / LMatched;
        ASupport.Spectrum.CenterFrame := Round(ACenter * (ASampleRate / MusicalPitchRate));
        ASupport.Spectrum.Power := LMatched;
        ASupport.Spectrum.CenterHz := LWeightedHz / LMatched;
        Result := Round(69 + 12 * Log2(LFrequency / (440 * LMatched)));
      end;
    if ASupport.HasBase and (LMissingPitch = Result - 12) and (LMissingPower > LBest) then
      ASupport.LowerOdd := LOdd;
  end;

  procedure ResolveBriefOctaves;
  var
    A, B, K: Integer;
    LCommon: TPartials;
  begin
    { A fading fundamental can make the second harmonic briefly win.
      Require a measured base twice on both sides, the same odd partial
      throughout, and no more than one analysis window of ambiguity. }
    A := 2;
    while A + 2 < LFrames do
    begin
      if (LSupport[A].LowerOdd = []) or not LSupport[A-2].HasBase or
         not LSupport[A-1].HasBase or (LRaw[A-2] <> LRaw[A-1]) or
         (LRaw[A] <> LRaw[A-1] + 12) then
      begin
        Inc(A);
        Continue;
      end;
      LCommon := LSupport[A].LowerOdd;
      B := A;
      while (B < LFrames) and (LRaw[B] = LRaw[A]) do
      begin
        LCommon := LCommon * LSupport[B].LowerOdd;
        Inc(B);
      end;
      if (B - A <= WindowSize div Hop) and (LCommon <> []) and (B + 1 < LFrames) and
         LSupport[B].HasBase and LSupport[B+1].HasBase and
         (LRaw[B] = LRaw[A-1]) and (LRaw[B+1] = LRaw[B]) then
        for K := A to B - 1 do
        begin
          LRaw[K] := LRaw[B];
          LSupport[K].Spectrum.PitchHz := LSupport[K].Spectrum.PitchHz * 0.5;
        end;
      A := B;
    end;
  end;

begin
  LFrames := (AMono.FrameCount + Hop - 1) div Hop;
  SetLength(LWindow, WindowSize);
  SetLength(LReal, WindowSize);
  SetLength(LImag, WindowSize);
  for I := 0 to WindowSize - 1 do LWindow[I] := PeriodicHannWeight(I, WindowSize);
  SetLength(LRaw, LFrames);
  SetLength(LStable, LFrames);
  SetLength(LSupport, LFrames);
  for H := 0 to LFrames - 1 do
  begin
    if H mod 32 = 0 then ReportWork(AProgress, 'musical_moving_pitch', wuItems, H, LFrames);
    LRaw[H] := Fundamental(H * Hop + Hop div 2, LSupport[H]);
    LStable[H] := -1;
  end;
  ReportWork(AProgress, 'musical_moving_pitch', wuItems, LFrames, LFrames);
  ResolveBriefOctaves;
  { Three successive observations protect against attack noise. Require at
    least two nearby changes of pitch class before admitting any run. }
  for H := 1 to LFrames - 2 do
    if (LRaw[H] >= 0) and (LRaw[H-1] = LRaw[H]) and (LRaw[H+1] = LRaw[H]) then
      for I := H-1 to H+1 do LStable[I] := LRaw[H];
  SetLength(APitches, Length(AFeatures));
  SetLength(ASpectra, Length(AFeatures));
  for I := 0 to High(AFeatures) do
  begin
    APitches[I] := -1;
    LCenter := (AFeatures[I].StartFrame + AFeatures[I].ValidFrames * 0.5) *
      (MusicalPitchRate * 1.0 / ASampleRate);
    H := Min(LFrames-1, Max(0, Trunc(LCenter / Hop)));
    if (H < 0) or (LStable[H] < 0) then Continue;
    LFirst := Max(0, H - 24);
    LLast := Min(LFrames - 1, H + 24);
    LPrevious := -1;
    LChanges := 0;
    for J := LFirst to LLast do
      if LStable[J] >= 0 then
      begin
        if (LPrevious >= 0) and (LStable[J] mod 12 <> LPrevious) then Inc(LChanges);
        LPrevious := LStable[J] mod 12;
      end;
    if LChanges >= 2 then
    begin
      APitches[I] := LStable[H];
      ASpectra[I] := LSupport[H].Spectrum;
    end;
  end;
end;

procedure ComputeHiResHarmonicStreams(const AHarmonic, AStereoSource: TAudioClip;
  const AVocalMode: TVocalSeparationMode;
  const ABaseSampleRate: Integer;
  const ABaseFeatures: TAudioFeatures; const AOptions: TAnalysisOptions;
  out AHarmonicFeatures, ABassFeatures: TAudioFeatures;
  out ALeadMidi, AMovingMidi, AVocalMidi: TLeadMidiSeries;
  out AMovingSpectra: TMovingSpectra;
  out AVocalEnv, AVocalProm: TEnvelopeSeries;
  out AVocalSepAvail, AVocalMonoFallback: Boolean;
  out AVocalPresenceRatio: Double;
  const AProgress: TWorkProgressCallback);
const
  CHiResRate = 8000;
  CHiResFft = 4096;
  CHiResHop = 512; // 64 ms
var
  LMonoSamples, LMidSamples, LSideSamples: TAudioSamples;
  LMonoClip, LMono8k, LMidClip, LMid8k, LSideClip, LSide8k: TAudioClip;
  I, H, B, LHiCount, LHalf, LStart8k, LSrcIdx, LBestLeadBin, LBestVoxBin: Integer;
  LNbStart, LNbEnd, LNbCount, K, LSubStart, LSubEnd, LPrevLead, LCurLead, LNextLead: Integer;
  LIsOvertone, LUseStereoMask, LUseMonoVoxSplit: Boolean;
  LReal, LImag, LWin, LMag, LInstMag, LVoxMag, LMidMag, LSideMag, LPrevHarmMag, LPrevBassMag: TFourierValues;
  LBinFreq, LBinSemiWeight, LBinBassScale, LBinHarmScale, LBinVocalTap: array of Double;
  LBinMidi, LBinPc: array of Integer;
  LHiHarmChroma, LHiBassChroma: array of TPitchClassWeights;
  LHiHarmRms, LHiBassRms, LHiHarmFlux, LHiBassFlux, LHiVoxRms, LHiVoxProm: array of Double;
  LHiLeadMidi, LLowMidi, LRawLeadMidi, LHiVoxMidi, LRawVoxMidi: array of Integer;
  LFreq, LMidiF, LFrac, LPeakFactor, LW, LParsevalScale: Double;
  LBassPow, LHarmPow, LVoxPow, LBassSum, LHarmSum, LBassMagTot, LHarmMagTot, LVoxMagTot: Double;
  LPrevBassTot, LPrevHarmTot, LBassFluxVal, LHarmFluxVal: Double;
  LLowPeak: Integer;
  LCompetitor: Double;
  LLeadMax, LVoxMax, LNbSum, LCenter8k, LMaxSub2, LMaxSub3: Double;
  LMidEnergy, LSideEnergy, LStereoSpread, LStereoCenter, LMVocal, LInstScale, LPromSum: Double;
  LMidiNote, LActiveHops, LVoxActiveHops: Integer;
begin
  AHarmonicFeatures := nil;
  ABassFeatures := nil;
  ALeadMidi := nil;
  AMovingMidi := nil;
  AMovingSpectra := nil;
  AVocalMidi := nil;
  AVocalEnv := nil;
  AVocalProm := nil;
  AVocalSepAvail := False;
  AVocalMonoFallback := False;
  AVocalPresenceRatio := 0.0;

  SetLength(LMonoSamples, AHarmonic.FrameCount);
  for I := 0 to AHarmonic.FrameCount - 1 do
    if AHarmonic.Channels = 2 then
      LMonoSamples[I] := 0.5 * (AHarmonic.SampleAt(I, 0) + AHarmonic.SampleAt(I, 1))
    else
      LMonoSamples[I] := AHarmonic.SampleAt(I, 0);
  LMonoClip := TAudioClip.Create(AHarmonic.SampleRate, 1, LMonoSamples);
  LMono8k := nil;
  LMidClip := nil;
  LMid8k := nil;
  LSideClip := nil;
  LSide8k := nil;
  LUseStereoMask := False;
  LUseMonoVoxSplit := False;
  try
    LMono8k := ResampleClip(LMonoClip, CHiResRate, AProgress);
    if AVocalMode = vmInclude then
      MovingFundamentals(LMono8k, ABaseFeatures, ABaseSampleRate,
        AOptions.SilenceRms, AMovingMidi, AMovingSpectra, AProgress);
    if AVocalMode <> vmInclude then
    begin
      if (AStereoSource <> nil) and (AStereoSource.Channels = 2) and (AStereoSource.FrameCount >= 512) then
      begin
        SetLength(LMidSamples, AStereoSource.FrameCount);
        SetLength(LSideSamples, AStereoSource.FrameCount);
        LMidEnergy := 0.0;
        LSideEnergy := 0.0;
        for I := 0 to AStereoSource.FrameCount - 1 do
        begin
          LMidSamples[I] := 0.5 * (AStereoSource.SampleAt(I, 0) + AStereoSource.SampleAt(I, 1));
          LSideSamples[I] := 0.5 * (AStereoSource.SampleAt(I, 0) - AStereoSource.SampleAt(I, 1));
          LMidEnergy := LMidEnergy + Sqr(LMidSamples[I]);
          LSideEnergy := LSideEnergy + Sqr(LSideSamples[I]);
        end;
        LStereoSpread := Sqrt(LSideEnergy / Max(1E-12, LMidEnergy));
        if LStereoSpread >= 0.055 then
        begin
          LMidClip := TAudioClip.Create(AStereoSource.SampleRate, 1, LMidSamples);
          LSideClip := TAudioClip.Create(AStereoSource.SampleRate, 1, LSideSamples);
          LMid8k := ResampleClip(LMidClip, CHiResRate, AProgress);
          LSide8k := ResampleClip(LSideClip, CHiResRate, AProgress);
          LUseStereoMask := True;
          AVocalSepAvail := True;
        end
        else
        begin
          AVocalMonoFallback := True;
          LUseMonoVoxSplit := (AVocalMode = vmSplit);
        end;
      end
      else
      begin
        AVocalMonoFallback := True;
        LUseMonoVoxSplit := (AVocalMode = vmSplit);
      end;
    end;

    LHalf := CHiResFft div 2;
    LHiCount := Max(1, (LMono8k.FrameCount + CHiResHop - 1) div CHiResHop);
    SetLength(LWin, CHiResFft);
    for I := 0 to CHiResFft - 1 do
      LWin[I] := 0.5 * (1.0 - Cos(2.0 * Pi * I / CHiResFft));
    SetLength(LReal, CHiResFft);
    SetLength(LImag, CHiResFft);
    SetLength(LMag, LHalf + 1);
    SetLength(LInstMag, LHalf + 1);
    SetLength(LVoxMag, LHalf + 1);
    SetLength(LMidMag, LHalf + 1);
    SetLength(LSideMag, LHalf + 1);
    SetLength(LPrevHarmMag, LHalf + 1);
    SetLength(LPrevBassMag, LHalf + 1);
    SetLength(LBinFreq, LHalf + 1);
    SetLength(LBinMidi, LHalf + 1);
    SetLength(LBinPc, LHalf + 1);
    SetLength(LBinSemiWeight, LHalf + 1);
    SetLength(LBinBassScale, LHalf + 1);
    SetLength(LBinHarmScale, LHalf + 1);
    SetLength(LBinVocalTap, LHalf + 1);

    for B := 0 to LHalf do
    begin
      LFreq := (B * 1.0) * CHiResRate / CHiResFft;
      LBinFreq[B] := LFreq;
      LBinMidi[B] := -1;
      LBinPc[B] := -1;
      LBinSemiWeight[B] := 0;
      LBinBassScale[B] := 0;
      LBinHarmScale[B] := 0;
      LBinVocalTap[B] := 0;
      { Smooth vocal-band cosine taper: 0 below 160 Hz (protects Bass/Kick),
        1.0 across 240..2800 Hz (human fundamentals & primary formants), 0 above 3800 Hz. }
      if (LFreq >= 160.0) and (LFreq <= 3800.0) then
      begin
        if LFreq < 240.0 then
          LBinVocalTap[B] := 0.5 * (1.0 - Cos(Pi * (LFreq - 160.0) / 80.0))
        else if LFreq <= 2800.0 then
          LBinVocalTap[B] := 1.0
        else
          LBinVocalTap[B] := 0.5 * (1.0 + Cos(Pi * (LFreq - 2800.0) / 1000.0));
      end;
      if (LFreq >= 36.0) and (LFreq <= 2400.0) then
      begin
        LMidiF := 69.0 + 12.0 * Log2(LFreq / 440.0);
        LMidiNote := Floor(LMidiF + 0.5);
        LFrac := LMidiF - LMidiNote;
        LBinMidi[B] := LMidiNote;
        LBinPc[B] := ((LMidiNote mod 12) + 12) mod 12;
        // Gaussian semitone-center taper suppresses inter-semitone sidelobe leakage
        LBinSemiWeight[B] := Exp(-Sqr(LFrac / 0.34));
        if LFreq <= 220.0 then
          LBinBassScale[B] := 1.0 / Max(1.0, LFreq / 55.0);
        if (LFreq >= 130.0) and (LFreq <= 2200.0) then
          LBinHarmScale[B] := 1.0 / Sqrt(Max(1.0, LFreq / 220.0));
      end;
    end;

    SetLength(LHiHarmChroma, LHiCount);
    SetLength(LHiBassChroma, LHiCount);
    SetLength(LHiHarmRms, LHiCount);
    SetLength(LHiBassRms, LHiCount);
    SetLength(LHiHarmFlux, LHiCount);
    SetLength(LHiBassFlux, LHiCount);
    SetLength(LHiLeadMidi, LHiCount);
    SetLength(LLowMidi, LHiCount);
    SetLength(LHiVoxMidi, LHiCount);
    SetLength(LHiVoxRms, LHiCount);
    SetLength(LHiVoxProm, LHiCount);
    // Hann window Parseval factor: RMS = Sqrt(2 * Sum(|Y[k]|^2) / (0.375 * N^2))
    LParsevalScale := 2.0 / (0.375 * (CHiResFft * 1.0) * (CHiResFft * 1.0));
    LPrevBassTot := 0;
    LPrevHarmTot := 0;
    LActiveHops := 0;
    LVoxActiveHops := 0;

    for H := 0 to LHiCount - 1 do
    begin
      if (H mod 64 = 0) and (H > 0) then
        ReportWork(AProgress, 'musical_hires_chroma', wuObservations, H, LHiCount);
      LStart8k := H * CHiResHop + (CHiResHop div 2) - (CHiResFft div 2);
      for I := 0 to CHiResFft - 1 do
      begin
        LSrcIdx := LStart8k + I;
        if (LSrcIdx >= 0) and (LSrcIdx < LMono8k.FrameCount) then
          LReal[I] := LMono8k.SampleAt(LSrcIdx, 0) * LWin[I]
        else
          LReal[I] := 0;
        LImag[I] := 0;
      end;
      Fourier(LReal, LImag);
      for B := 0 to LHalf do
        LMag[B] := Sqrt(Sqr(LReal[B]) + Sqr(LImag[B]));

      { Stereo Mid/Side soft vocal mask on exact aligned 8 kHz STFT hop }
      if LUseStereoMask then
      begin
        for I := 0 to CHiResFft - 1 do
        begin
          LSrcIdx := LStart8k + I;
          if (LSrcIdx >= 0) and (LSrcIdx < LMid8k.FrameCount) then
            LReal[I] := LMid8k.SampleAt(LSrcIdx, 0) * LWin[I]
          else
            LReal[I] := 0;
          LImag[I] := 0;
        end;
        Fourier(LReal, LImag);
        for B := 0 to LHalf do
          LMidMag[B] := Sqrt(Sqr(LReal[B]) + Sqr(LImag[B]));

        for I := 0 to CHiResFft - 1 do
        begin
          LSrcIdx := LStart8k + I;
          if (LSrcIdx >= 0) and (LSrcIdx < LSide8k.FrameCount) then
            LReal[I] := LSide8k.SampleAt(LSrcIdx, 0) * LWin[I]
          else
            LReal[I] := 0;
          LImag[I] := 0;
        end;
        Fourier(LReal, LImag);
        for B := 0 to LHalf do
          LSideMag[B] := Sqrt(Sqr(LReal[B]) + Sqr(LImag[B]));

        LPromSum := 0.0;
        LVoxMagTot := 0.0;
        LVoxPow := 0.0;
        for B := 0 to LHalf do
        begin
          if LBinVocalTap[B] > 0.0 then
          begin
            LStereoCenter := Sqr(LMidMag[B]) /
              (Sqr(LMidMag[B]) + 1.65 * Sqr(LSideMag[B]) + 1E-12);
            LMVocal := LBinVocalTap[B] * Max(0.0, Min(1.0, (LStereoCenter - 0.56) / 0.44));
            LInstScale := 1.0 - 0.88 * LMVocal;
            LInstMag[B] := LMag[B] * LInstScale;
            LVoxMag[B] := LMag[B] * LMVocal;
            LVoxPow := LVoxPow + Sqr(LVoxMag[B]);
            LVoxMagTot := LVoxMagTot + LVoxMag[B];
            LPromSum := LPromSum + LMVocal * LMag[B];
          end
          else
          begin
            LInstMag[B] := LMag[B];
            LVoxMag[B] := 0.0;
          end;
        end;
        LHiVoxRms[H] := Sqrt(LVoxPow * LParsevalScale);
      end
      else
      begin
        LPromSum := 0.0;
        LVoxMagTot := 0.0;
        LVoxPow := 0.0;
        for B := 0 to LHalf do
        begin
          LInstMag[B] := LMag[B];
          if LUseMonoVoxSplit and (LBinVocalTap[B] > 0.0) then
          begin
            { Honest mono fallback in split mode: conservative formant-band projection }
            LVoxMag[B] := LMag[B] * LBinVocalTap[B] * 0.55;
            LVoxPow := LVoxPow + Sqr(LVoxMag[B]);
            LVoxMagTot := LVoxMagTot + LVoxMag[B];
            LPromSum := LPromSum + 0.35 * LBinVocalTap[B] * LMag[B];
          end
          else
            LVoxMag[B] := 0.0;
        end;
        LHiVoxRms[H] := Sqrt(LVoxPow * LParsevalScale);
      end;

      LHiHarmChroma[H] := Default(TPitchClassWeights);
      LHiBassChroma[H] := Default(TPitchClassWeights);
      LBassPow := 0;
      LHarmPow := 0;
      LBassSum := 0;
      LHarmSum := 0;
      LBassMagTot := 0;
      LHarmMagTot := 0;
      LBassFluxVal := 0;
      LHarmFluxVal := 0;
      LLeadMax := 0;
      LBestLeadBin := -1;
      LLowPeak := -1;
      LVoxMax := 0;
      LBestVoxBin := -1;

      for B := 1 to LHalf - 1 do
      begin
        if LBinPc[B] < 0 then Continue;
        if (LInstMag[B] >= LInstMag[B - 1]) and (LInstMag[B] >= LInstMag[B + 1]) then
          LPeakFactor := 1.0
        else
          LPeakFactor := 0.16;

        if LBinBassScale[B] > 0 then
        begin
          { Bass (<220 Hz) always uses unattenuated LMag so Kick & Bass remain 100% intact }
          LBassPow := LBassPow + Sqr(LMag[B]);
          LBassMagTot := LBassMagTot + LMag[B];
          LBassFluxVal := LBassFluxVal + Max(0.0, LMag[B] - LPrevBassMag[B]);
          LPrevBassMag[B] := LMag[B];
          LW := LMag[B];
          if 2 * B <= LHalf then LW := LW + 0.42 * LMag[2 * B];
          if 3 * B <= LHalf then LW := LW + 0.20 * LMag[3 * B];
          LW := LW * LPeakFactor * LBinSemiWeight[B] * LBinBassScale[B];
          LHiBassChroma[H][LBinPc[B]] := LHiBassChroma[H][LBinPc[B]] + LW;
          LBassSum := LBassSum + LW;
        end;

        if LBinHarmScale[B] > 0 then
        begin
          LHarmPow := LHarmPow + Sqr(LInstMag[B]);
          LHarmMagTot := LHarmMagTot + LInstMag[B];
          LHarmFluxVal := LHarmFluxVal + Max(0.0, LInstMag[B] - LPrevHarmMag[B]);
          LPrevHarmMag[B] := LInstMag[B];
          LW := LInstMag[B];
          if 2 * B <= LHalf then LW := LW + 0.35 * LInstMag[2 * B];
          if 3 * B <= LHalf then LW := LW + 0.16 * LInstMag[3 * B];
          LW := LW * LPeakFactor * LBinSemiWeight[B] * LBinHarmScale[B];
          LHiHarmChroma[H][LBinPc[B]] := LHiHarmChroma[H][LBinPc[B]] + LW;
          LHarmSum := LHarmSum + LW;
        end;

        { A low melody can sit below middle C. Retain a separate candidate
          supported by a harmonic, without displacing a clear upper voice. }
        if (LBinFreq[B] >= 110.0) and (LBinFreq[B] < 260.0) and
           (LPeakFactor >= 0.99) and (LInstMag[B] > 0) and
           ((LLowPeak < 0) or (LInstMag[B] > LInstMag[LLowPeak])) and
           (Max(Max(LInstMag[2 * B - 1], LInstMag[2 * B + 1]),
             Max(LInstMag[2 * B], LInstMag[3 * B])) > LInstMag[B] * 0.18) then
          LLowPeak := B;
        if (LBinFreq[B] >= 260.0) and (LBinFreq[B] <= 2200.0) and
          (LPeakFactor >= 0.99) and (LInstMag[B] > LLeadMax) then
        begin
          LLeadMax := LInstMag[B];
          LBestLeadBin := B;
        end;

        if (AVocalMode = vmSplit) and (LBinFreq[B] >= 165.0) and (LBinFreq[B] <= 1180.0) and
          (LVoxMag[B] >= LVoxMag[B - 1]) and (LVoxMag[B] >= LVoxMag[B + 1]) and
          (LVoxMag[B] > LVoxMax) then
        begin
          LVoxMax := LVoxMag[B];
          LBestVoxBin := B;
        end;
      end;

      LHiBassRms[H] := Sqrt(LBassPow * LParsevalScale);
      LHiHarmRms[H] := Sqrt(LHarmPow * LParsevalScale);
      if (LHarmMagTot + LVoxMagTot) > 1E-12 then
        LHiVoxProm[H] := Max(0.0, Min(1.0, LPromSum / (LHarmMagTot + LVoxMagTot)))
      else
        LHiVoxProm[H] := 0.0;
      if LHiHarmRms[H] > AOptions.SilenceRms then
        Inc(LActiveHops);

      if Max(LBassMagTot, LPrevBassTot) > 1E-12 then
        LHiBassFlux[H] := LBassFluxVal / Max(LBassMagTot, LPrevBassTot)
      else
        LHiBassFlux[H] := 0;
      if Max(LHarmMagTot, LPrevHarmTot) > 1E-12 then
        LHiHarmFlux[H] := LHarmFluxVal / Max(LHarmMagTot, LPrevHarmTot)
      else
        LHiHarmFlux[H] := 0;
      LPrevBassTot := LBassMagTot;
      LPrevHarmTot := LHarmMagTot;

      if (LHiBassRms[H] <= AOptions.SilenceRms) or (LBassSum <= 1E-12) then
        LHiBassChroma[H] := Default(TPitchClassWeights)
      else
        for I := 0 to 11 do
          LHiBassChroma[H][I] := LHiBassChroma[H][I] / LBassSum;

      if (LHiHarmRms[H] <= AOptions.SilenceRms) or (LHarmSum <= 1E-12) then
        LHiHarmChroma[H] := Default(TPitchClassWeights)
      else
        for I := 0 to 11 do
          LHiHarmChroma[H][I] := LHiHarmChroma[H][I] / LHarmSum;

      // Require clear upper melodic prominence above local spectral floor, harmonic-overtone
      // rejection (f/2 & f/3 subharmonics), and minimum share of harmonic energy before proposing lead
      LHiLeadMidi[H] := -1;
      if (LBestLeadBin > 0) and (LHiHarmRms[H] > AOptions.SilenceRms) and
        (LHarmMagTot > 1E-12) and (LLeadMax >= LHarmMagTot * 0.022) then
      begin
        LIsOvertone := False;
        LMaxSub2 := 0.0;
        LMaxSub3 := 0.0;
        LSubStart := Max(1, (LBestLeadBin div 2) - 1);
        LSubEnd := Min(LHalf - 1, ((LBestLeadBin + 1) div 2) + 1);
        for K := LSubStart to LSubEnd do
          if LInstMag[K] > LMaxSub2 then
            LMaxSub2 := LInstMag[K];
        LSubStart := Max(1, (LBestLeadBin div 3) - 1);
        LSubEnd := Min(LHalf - 1, ((LBestLeadBin + 2) div 3) + 1);
        for K := LSubStart to LSubEnd do
          if LInstMag[K] > LMaxSub3 then
            LMaxSub3 := LInstMag[K];
        { Reject single-fundamental overtones (f/2 or f/3 >= 1.15x peak) as well as
          constructive chord-fifth coincidence where both f/2 and f/3 sum into the peak. }
        if (LMaxSub2 >= LLeadMax * 1.15) or (LMaxSub3 >= LLeadMax * 1.15) or
           ((LMaxSub2 >= LLeadMax * 0.45) and (LMaxSub3 >= LLeadMax * 0.45) and
            ((LMaxSub2 + LMaxSub3) >= LLeadMax * 1.15)) then
          LIsOvertone := True;
        if (not LIsOvertone) and (LBestLeadBin >= 16) then
        begin
          LSubStart := Max(1, (LBestLeadBin div 4) - 1);
          LSubEnd := Min(LHalf - 1, ((LBestLeadBin + 3) div 4) + 1);
          for K := LSubStart to LSubEnd do
            if LInstMag[K] >= LLeadMax * 1.15 then
            begin
              LIsOvertone := True;
              Break;
            end;
        end;
        if not LIsOvertone then
        begin
          LNbStart := Max(1, LBestLeadBin - 16);
          LNbEnd := Min(LHalf - 1, LBestLeadBin + 16);
          LNbSum := 0;
          LNbCount := 0;
          for K := LNbStart to LNbEnd do
            if Abs(K - LBestLeadBin) > 2 then
            begin
              LNbSum := LNbSum + LInstMag[K];
              Inc(LNbCount);
            end;
          if (LNbCount > 0) and (LBinFreq[LBestLeadBin] >= 260.0) and
            (LLeadMax >= (LNbSum / LNbCount) * 2.85) then
          begin
            { A sustained chord pad supplies several comparable peaks in
              260..2200 Hz. Require the foreground upper melodic peak to stand
              above unrelated non-harmonic competing peaks so chorus/LFO
              beating inside a held chord does not read as a frantic lead line. }
            LCompetitor := 0;
            for K := 1 to LHalf - 1 do
            begin
              if LBinFreq[K] > 2200.0 then Break;
              if (LBinFreq[K] < 260.0) or (Abs(K - LBestLeadBin) <= 2) or
                 (Abs(K - 2 * LBestLeadBin) <= 3) or (Abs(K - 3 * LBestLeadBin) <= 4) or
                 (Abs(2 * K - LBestLeadBin) <= 3) or (Abs(3 * K - LBestLeadBin) <= 4) then Continue;
              if (LInstMag[K] >= LInstMag[K - 1]) and (LInstMag[K] >= LInstMag[K + 1]) then
                LCompetitor := Max(LCompetitor, LInstMag[K]);
            end;
            if ((LBinFreq[LBestLeadBin] < 900.0) and (LLeadMax >= LCompetitor * 1.42)) or
               ((LBinFreq[LBestLeadBin] >= 900.0) and (LLeadMax >= LCompetitor * 1.24)) then
              LHiLeadMidi[H] := LBinMidi[LBestLeadBin];
          end;
        end;
      end;

      LLowMidi[H] := -1;
      if (LHiLeadMidi[H] < 0) and (LLowPeak > 0) and
         (LHiHarmRms[H] > AOptions.SilenceRms) and (LHarmMagTot > 1E-12) and
         (LInstMag[LLowPeak] >= LHarmMagTot * 0.04) and
         (LInstMag[LLowPeak] > Max(LInstMag[LLowPeak div 2],
           LInstMag[(LLowPeak + 1) div 2]) * 1.15) then
      begin
        { A chord can supply a strong lower fundamental too. Only use a
          foreground line when unrelated peaks are clearly quieter. }
        LCompetitor := 0;
        for K := 1 to LHalf - 1 do
        begin
          if LBinFreq[K] > 620 then Break;
          if (LBinFreq[K] < 100) or (Abs(K - LLowPeak) <= 2) or
             (Abs(K - 2 * LLowPeak) <= 2) or (Abs(K - 3 * LLowPeak) <= 2) then Continue;
          if (LInstMag[K] >= LInstMag[K - 1]) and (LInstMag[K] >= LInstMag[K + 1]) then
            LCompetitor := Max(LCompetitor, LInstMag[K]);
        end;
        if LInstMag[LLowPeak] > 1.6 * LCompetitor then
          LLowMidi[H] := LBinMidi[LLowPeak];
      end;

      { Dedicated Vocal Pitch Extraction in vmSplit mode }
      LHiVoxMidi[H] := -1;
      if (AVocalMode = vmSplit) and (LBestVoxBin > 0) and
         (LHiVoxRms[H] > AOptions.SilenceRms * 1.25) and
         (LVoxMagTot > 1E-12) and (LVoxMax >= LVoxMagTot * 0.025) and
         (LHiVoxProm[H] >= 0.08) then
      begin
        LIsOvertone := False;
        LMaxSub2 := 0.0;
        LMaxSub3 := 0.0;
        LSubStart := Max(1, (LBestVoxBin div 2) - 1);
        LSubEnd := Min(LHalf - 1, ((LBestVoxBin + 1) div 2) + 1);
        for K := LSubStart to LSubEnd do
          if LVoxMag[K] > LMaxSub2 then
            LMaxSub2 := LVoxMag[K];
        LSubStart := Max(1, (LBestVoxBin div 3) - 1);
        LSubEnd := Min(LHalf - 1, ((LBestVoxBin + 2) div 3) + 1);
        for K := LSubStart to LSubEnd do
          if LVoxMag[K] > LMaxSub3 then
            LMaxSub3 := LVoxMag[K];
        { If the fundamental sits an octave lower (f/2 strong in vocal range >= 110 Hz),
          snap down to the true singing fundamental rather than dropping the vocal frame! }
        if (LMaxSub2 >= LVoxMax * 0.72) and (LBinFreq[LBestVoxBin] >= 220.0) then
          LBestVoxBin := Max(1, LBestVoxBin div 2)
        else if (LMaxSub3 >= LVoxMax * 0.85) and (LBinFreq[LBestVoxBin] >= 330.0) then
          LBestVoxBin := Max(1, LBestVoxBin div 3);
        LNbStart := Max(1, LBestVoxBin - 14);
        LNbEnd := Min(LHalf - 1, LBestVoxBin + 14);
        LNbSum := 0;
        LNbCount := 0;
        for K := LNbStart to LNbEnd do
          if Abs(K - LBestVoxBin) > 2 then
          begin
            LNbSum := LNbSum + LVoxMag[K];
            Inc(LNbCount);
          end;
        if (LNbCount > 0) and (LBinMidi[LBestVoxBin] >= 45) and (LBinMidi[LBestVoxBin] <= 85) and
           (LVoxMag[LBestVoxBin] >= (LNbSum / LNbCount) * 2.35) then
        begin
          LHiVoxMidi[H] := LBinMidi[LBestVoxBin];
          Inc(LVoxActiveHops);
        end;
      end;
    end;

    if LActiveHops > 0 then
      AVocalPresenceRatio := Max(0.0, Min(1.0, LVoxActiveHops / Max(1, LActiveHops)));

    // 3-hop temporal debounce filter: reject isolated 1-hop (~64 ms) pitch flickers
    { A static bass fundamental alone says little about a lead line.
      Require another stable, distinct pitch within half a second. }
    for H := 0 to LHiCount - 1 do
      if (LLowMidi[H] >= 0) and
         (((H > 0) and (LLowMidi[H - 1] = LLowMidi[H])) or
          ((H + 1 < LHiCount) and (LLowMidi[H + 1] = LLowMidi[H]))) then
        for K := Max(1, H - CHiResRate div (2 * CHiResHop)) to
          Min(LHiCount - 1, H + CHiResRate div (2 * CHiResHop)) do
          if (LLowMidi[K] >= 0) and (LLowMidi[K] = LLowMidi[K - 1]) and
             (LLowMidi[K] <> LLowMidi[H]) then
          begin
            LHiLeadMidi[H] := LLowMidi[H];
            Break;
          end;

    if LHiCount >= 3 then
    begin
      SetLength(LRawLeadMidi, LHiCount);
      for H := 0 to LHiCount - 1 do
        LRawLeadMidi[H] := LHiLeadMidi[H];
      if (LRawLeadMidi[0] >= 0) and (LRawLeadMidi[1] < 0) then
        LHiLeadMidi[0] := -1;
      for H := 1 to LHiCount - 2 do
      begin
        LPrevLead := LRawLeadMidi[H - 1];
        LCurLead := LRawLeadMidi[H];
        LNextLead := LRawLeadMidi[H + 1];
        if (LCurLead <> LPrevLead) and (LCurLead <> LNextLead) then
        begin
          if LPrevLead = LNextLead then
            LHiLeadMidi[H] := LPrevLead
          else if (LPrevLead >= 0) and (LNextLead >= 0) and
            (Abs(LCurLead - LPrevLead) <= 2) and (Abs(LCurLead - LNextLead) <= 2) then
            LHiLeadMidi[H] := LCurLead
          else
            LHiLeadMidi[H] := -1;
        end;
      end;
      if (LRawLeadMidi[LHiCount - 1] >= 0) and (LRawLeadMidi[LHiCount - 2] < 0) then
        LHiLeadMidi[LHiCount - 1] := -1;

      if AVocalMode = vmSplit then
      begin
        SetLength(LRawVoxMidi, LHiCount);
        for H := 0 to LHiCount - 1 do
          LRawVoxMidi[H] := LHiVoxMidi[H];
        if (LRawVoxMidi[0] >= 0) and (LRawVoxMidi[1] < 0) then
          LHiVoxMidi[0] := -1;
        for H := 1 to LHiCount - 2 do
        begin
          LPrevLead := LRawVoxMidi[H - 1];
          LCurLead := LRawVoxMidi[H];
          LNextLead := LRawVoxMidi[H + 1];
          if (LCurLead <> LPrevLead) and (LCurLead <> LNextLead) then
          begin
            if LPrevLead = LNextLead then
              LHiVoxMidi[H] := LPrevLead
            else if (LPrevLead >= 0) and (LNextLead >= 0) and
              (Abs(LCurLead - LPrevLead) <= 2) and (Abs(LCurLead - LNextLead) <= 2) then
              LHiVoxMidi[H] := LCurLead
            else
              LHiVoxMidi[H] := -1;
          end;
        end;
        if (LRawVoxMidi[LHiCount - 1] >= 0) and (LRawVoxMidi[LHiCount - 2] < 0) then
          LHiVoxMidi[LHiCount - 1] := -1;
      end;
    end;

    SetLength(AHarmonicFeatures, Length(ABaseFeatures));
    SetLength(ABassFeatures, Length(ABaseFeatures));
    SetLength(ALeadMidi, Length(ABaseFeatures));
    SetLength(AVocalMidi, Length(ABaseFeatures));
    SetLength(AVocalEnv, Length(ABaseFeatures));
    SetLength(AVocalProm, Length(ABaseFeatures));
    for I := 0 to High(ABaseFeatures) do
    begin
      LCenter8k := (ABaseFeatures[I].StartFrame + ABaseFeatures[I].ValidFrames * 0.5) *
        (CHiResRate * 1.0 / Max(1, ABaseSampleRate));
      H := Min(LHiCount - 1, Max(0, Round((LCenter8k - (CHiResHop * 0.5)) / CHiResHop)));

      AHarmonicFeatures[I] := ABaseFeatures[I];
      AHarmonicFeatures[I].Rms := LHiHarmRms[H];
      AHarmonicFeatures[I].Flux := LHiHarmFlux[H];
      for K := 0 to 11 do
        AHarmonicFeatures[I].Chroma[K] := LHiHarmChroma[H][K];
      AHarmonicFeatures[I].Silent := LHiHarmRms[H] <= AOptions.SilenceRms;

      ABassFeatures[I] := ABaseFeatures[I];
      ABassFeatures[I].Rms := LHiBassRms[H];
      ABassFeatures[I].Flux := LHiBassFlux[H];
      for K := 0 to 11 do
        ABassFeatures[I].Chroma[K] := LHiBassChroma[H][K];
      ABassFeatures[I].Silent := LHiBassRms[H] <= AOptions.SilenceRms;

      ALeadMidi[I] := LHiLeadMidi[H];
      AVocalMidi[I] := LHiVoxMidi[H];
      AVocalEnv[I] := LHiVoxRms[H];
      AVocalProm[I] := LHiVoxProm[H];
    end;
  finally
    LSide8k.Free;
    LMid8k.Free;
    LSideClip.Free;
    LMidClip.Free;
    LMono8k.Free;
    LMonoClip.Free;
  end;
end;

function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
  const AVocalMode: TVocalSeparationMode;
  out AHarmonicClip, APercussiveClip: TAudioClip;
  const AProgress: TWorkProgressCallback): TMusicalObservations;
var
  LResult: TMusicalObservations;
  LSamples: TAudioSamples;
  LMono: TAudioClip;
  LHpssInput: TAudioClip;
  LHpssInputOwned: Boolean;
  LResampled: TAudioClip;
  LHarmResampled: TAudioClip;
  LTrack: TPitchTrack;
  LPitchOptions: TPitchTrackOptions;
  LChannel: Integer;
  LFrame: Integer;
  LFrames: Integer;
  LFeature: TAudioFeature;
  LWeight: Double;
  LWeightSum: Double;
  LBandAnalysis: TAudioBandAnalysis;
  LHpssOpts: THarmonicPercussiveOptions;
  LHpss: THarmonicPercussive;
  LBassClip: TAudioClip;
  LPercOpts: TAnalysisOptions;
  LSubOpts: TAnalysisOptions;
  LPercBands: TAudioBandAnalysis;
  LSubBands: TAudioBandAnalysis;
  LMappedBands: TAudioBandSeriesArray;
  LPercSubShare: TEnvelopeSeries;
  LPercEnergy, LHarmEnergy, LMaxPercRms, LPercGate, LCenterPerc, LLowMagSum: Double;
  LHpssFrame, LBandIdx, LFeatIdx, LMappedIdx, LTargetRate: Integer;
  LPlanOk: Boolean;
  LMonoSpans: TPitchSpans;
  LMonoBeats: TWaveBeatEvidence;
begin
  AHarmonicClip := nil;
  APercussiveClip := nil;
  if (AClip = nil) then
  begin
    raise EAudio.Create('Musical observation requires audio');
  end;
  if (AClip.FrameCount < 1) or
    (AClip.FrameCount > MaximumMusicalObservationFrames) or
    (AClip.FrameCount > Int64(AClip.SampleRate) * MusicalObservationSeconds) or
    (AClip.SampleRate < 8000) or (AClip.SampleRate > 192000) or
    not (AClip.Channels in [1, 2]) then
  begin
    raise EAudio.Create('Musical observation supports up to 30 seconds of mono/stereo at 8–192 kHz');
  end;
  LResult := Default(TMusicalObservations);
  LResult.VocalMode := AVocalMode;
  LResult.AnalysisOptions := DefaultOnsetAnalysisOptions(AClip.SampleRate);
  LBandAnalysis := MeasureMusicalBands(AClip, LResult.AnalysisOptions,
    LResult.UpperAttacks, AProgress);
  LResult.Features := LBandAnalysis.Features;
  LResult.Bands := LBandAnalysis.Bands;
  LResult.Tonal := RankDiatonicFits(FeaturePitchClassWeights(LResult.Features,
    LResult.AnalysisOptions, AClip.FrameCount, True));
  LResult.MinimumRms := LResult.Features[0].Rms;
  LWeightSum := 0;
  for LFeature in LResult.Features do
  begin
    LResult.MinimumRms := Min(LResult.MinimumRms, LFeature.Rms);
    LResult.MaximumRms := Max(LResult.MaximumRms, LFeature.Rms);
    LWeight := Sqr(LFeature.Rms) *
      Min(LResult.AnalysisOptions.HopFrames, AClip.FrameCount - LFeature.StartFrame);
    LResult.MeanCentroidHz := LResult.MeanCentroidHz + LFeature.CentroidHz * LWeight;
    LWeightSum := LWeightSum + LWeight;
  end;
  if LWeightSum > 0 then
  begin
    LResult.MeanCentroidHz := LResult.MeanCentroidHz / LWeightSum;
  end;
  SetLength(LResult.HarmonicEnv, Length(LResult.Features));
  SetLength(LResult.PercussiveEnv, Length(LResult.Features));

  // Run higher-resolution mono HPSS (24 kHz / 2048-pt FFT = 11.7 Hz/bin when >= 32 kHz)
  // for sharper bass-vs-kick resolution and faster single-channel separation.
  if AClip.FrameCount >= 4096 then
  begin
    SetLength(LSamples, AClip.FrameCount);
    if AClip.Channels = 2 then
    begin
      for LFrame := 0 to AClip.FrameCount - 1 do
        LSamples[LFrame] := 0.5 * (AClip.SampleAt(LFrame, 0) + AClip.SampleAt(LFrame, 1));
    end
    else
    begin
      for LFrame := 0 to AClip.FrameCount - 1 do
        LSamples[LFrame] := AClip.SampleAt(LFrame, 0);
    end;
    LMono := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
    LHpssInput := LMono;
    LHpssInputOwned := False;
    try
      if (AClip.SampleRate >= 32000) and (AClip.FrameCount >= 8192) then
      begin
        if (AClip.SampleRate mod 24000) = 0 then
          LTargetRate := 24000
        else if (AClip.SampleRate mod 22050) = 0 then
          LTargetRate := 22050
        else
          LTargetRate := 24000;
        LHpssInput := ResampleClip(LMono, LTargetRate, AProgress);
        LHpssInputOwned := True;
      end;

      LHpssOpts := DefaultHarmonicPercussiveOptions;
      if (LHpssInput.SampleRate >= 20000) and (LHpssInput.FrameCount >= 4096) then
      begin
        { 24 kHz / 1024-pt FFT (23.4 Hz/bin = 2x sharper bass resolution than 48k/1024)
          with 256-sample hop (10.67 ms) preserves razor-sharp kick/snare transient
          precision while 11-frame (~117 ms) horizontal median keeps drum tails out
          of Harmonic. }
        LHpssOpts.WindowFrames := 1024;
        LHpssOpts.HopFrames := 256;
        LHpssOpts.HarmonicMedianFrames := 11;
        LHpssOpts.PercussiveMedianBins := 9;
      end
      else
      begin
        LHpssOpts.WindowFrames := 1024;
        LHpssOpts.HopFrames := 512;
        LHpssOpts.HarmonicMedianFrames := 9;
        LHpssOpts.PercussiveMedianBins := 9;
      end;
      LPlanOk := True;
      try
        PlanHarmonicPercussive(LHpssInput.FrameCount, LHpssInput.Channels, LHpssOpts);
      except
        on EAudio do LPlanOk := False;
      end;
      if LPlanOk then
      begin
        LHpss := THarmonicPercussive.Create(LHpssInput, LHpssOpts, AProgress);
        LBassClip := nil;
        try
          LHarmEnergy := 0;
          LPercEnergy := 0;
          for LHpssFrame := 0 to LHpss.Harmonic.FrameCount - 1 do
          begin
            LHarmEnergy := LHarmEnergy + Sqr(LHpss.Harmonic.SampleAt(LHpssFrame, 0));
            LPercEnergy := LPercEnergy + Sqr(LHpss.Percussive.SampleAt(LHpssFrame, 0));
          end;
          if (LHarmEnergy + LPercEnergy) > 1e-12 then
            LResult.PercussiveRatio := Sqrt(LPercEnergy / (LHarmEnergy + LPercEnergy))
          else
            LResult.PercussiveRatio := 0;

          if AClip.SampleRate >= 16000 then
          begin
            ComputeHiResHarmonicStreams(LHpss.Harmonic, AClip, AVocalMode, AClip.SampleRate,
              LResult.Features, LResult.AnalysisOptions,
              LResult.HarmonicFeatures, LResult.BassFeatures,
              LResult.LeadSpectralMidi, LResult.MovingMidi, LResult.VocalSpectralMidi,
              LResult.MovingSpectra, LResult.VocalEnv, LResult.VocalProminence,
              LResult.VocalSeparationAvailable, LResult.VocalMonoFallback,
              LResult.VocalPresenceRatio, AProgress);
            LResult.HasHiResChroma :=
              (Length(LResult.HarmonicFeatures) = Length(LResult.Features)) and
              (Length(LResult.BassFeatures) = Length(LResult.Features)) and
              (Length(LResult.LeadSpectralMidi) = Length(LResult.Features));
            if LResult.HasHiResChroma then
              LResult.Tonal := RankDiatonicFits(FeaturePitchClassWeights(LResult.HarmonicFeatures,
                LResult.AnalysisOptions, AClip.FrameCount, True));
          end
          else
          begin
            LResult.HarmonicFeatures := AnalyzeAudio(LHpss.Harmonic, LResult.AnalysisOptions, AProgress);
            LBassClip := LowPassBassClip(LHpss.Harmonic);
            LResult.BassFeatures := AnalyzeAudio(LBassClip, LResult.AnalysisOptions, AProgress);
          end;

          LPercOpts := DefaultOnsetAnalysisOptions(LHpss.Percussive.SampleRate);
          LPercBands := AnalyzeAudioBands(LHpss.Percussive, LPercOpts,
            [0, 200, 2000, LHpss.Percussive.SampleRate / 2], AProgress);
          LMaxPercRms := 0.0;
          for LHpssFrame := 0 to High(LPercBands.Features) do
            if LPercBands.Features[LHpssFrame].Rms > LMaxPercRms then
              LMaxPercRms := LPercBands.Features[LHpssFrame].Rms;
          if (AClip.SampleRate >= 16000) and (LMaxPercRms > 1E-6) then
          begin
            { Attenuate low-level HPSS harmonic-leakage ripple between drum hits. }
            for LHpssFrame := 0 to High(LPercBands.Features) do
            begin
              LPercGate := Min(1.0, LPercBands.Features[LHpssFrame].Rms / (LMaxPercRms * 0.22));
              LPercGate := LPercGate * LPercGate;
              for LBandIdx := 0 to High(LPercBands.Bands) do
                LPercBands.Bands[LBandIdx].PositiveFlux[LHpssFrame] :=
                  LPercBands.Bands[LBandIdx].PositiveFlux[LHpssFrame] * LPercGate;
            end;
          end;

          { Measure universal sub-105 Hz kick-body share vs 105..220 Hz low-mid
            string/body energy on the full mono mix (before HPSS removes pitched
            low-mid string fundamentals) with an ~85 ms Hann window (df ~11.7 Hz at 24 kHz)
            so 65 Hz sub-kicks resolve cleanly from 150 Hz plucks, excluding DC (0..30 Hz). }
          LSubOpts := LPercOpts;
          if LHpssInput.SampleRate >= 16000 then
            LSubOpts.WindowFrames := 2048
          else
            LSubOpts.WindowFrames := 1024;
          while (LSubOpts.WindowFrames > LPercOpts.WindowFrames) and
                (LSubOpts.WindowFrames > LHpssInput.FrameCount) do
            LSubOpts.WindowFrames := LSubOpts.WindowFrames div 2;
          LSubOpts.HopFrames := Max(64, LSubOpts.WindowFrames div 4);
          LSubBands := AnalyzeAudioBands(LHpssInput, LSubOpts,
            [0, 30, 105, 220, LHpssInput.SampleRate / 2], AProgress);
          SetLength(LPercSubShare, Length(LSubBands.Features));
          if Length(LSubBands.Bands) = 4 then
          begin
            for LHpssFrame := 0 to High(LSubBands.Features) do
            begin
              LLowMagSum := LSubBands.Bands[1].Magnitude[LHpssFrame] +
                LSubBands.Bands[2].Magnitude[LHpssFrame];
              if LLowMagSum > 1E-12 then
                LPercSubShare[LHpssFrame] := LSubBands.Bands[1].Magnitude[LHpssFrame] / LLowMagSum
              else
                LPercSubShare[LHpssFrame] := 0.0;
            end;
          end;

          { Map HPSS percussive bands, sub-kick share & RMS cleanly onto base AClip feature hops }
          SetLength(LResult.SubKickShare01, Length(LResult.Features));
          for LFeatIdx := 0 to High(LResult.Features) do
          begin
            if Length(LPercSubShare) > 0 then
            begin
              LCenterPerc := (LResult.Features[LFeatIdx].StartFrame +
                LResult.Features[LFeatIdx].ValidFrames * 0.5) *
                (LHpss.Percussive.SampleRate * 1.0 / AClip.SampleRate);
              LMappedIdx := Min(High(LPercSubShare),
                Max(0, Round((LCenterPerc - LSubOpts.WindowFrames * 0.5) / Max(1, LSubOpts.HopFrames))));
              LResult.SubKickShare01[LFeatIdx] := LPercSubShare[LMappedIdx];
            end;
          end;
          if Length(LPercBands.Features) = Length(LResult.Features) then
          begin
            LResult.PercussiveBands := LPercBands.Bands;
            for LFeatIdx := 0 to High(LResult.Features) do
              LResult.PercussiveEnv[LFeatIdx] := LPercBands.Features[LFeatIdx].Rms;
          end
          else if (Length(LPercBands.Features) > 0) and (Length(LPercBands.Bands) = 3) then
          begin
            SetLength(LMappedBands, 3);
            for LBandIdx := 0 to 2 do
            begin
              LMappedBands[LBandIdx].LowerHz := LPercBands.Bands[LBandIdx].LowerHz;
              LMappedBands[LBandIdx].UpperHz := LPercBands.Bands[LBandIdx].UpperHz;
              SetLength(LMappedBands[LBandIdx].Magnitude, Length(LResult.Features));
              SetLength(LMappedBands[LBandIdx].PositiveFlux, Length(LResult.Features));
            end;
            for LFeatIdx := 0 to High(LResult.Features) do
            begin
              LCenterPerc := (LResult.Features[LFeatIdx].StartFrame +
                LResult.Features[LFeatIdx].ValidFrames * 0.5) *
                (LHpss.Percussive.SampleRate * 1.0 / AClip.SampleRate);
              LMappedIdx := Min(High(LPercBands.Features),
                Max(0, Round((LCenterPerc - LPercOpts.HopFrames * 0.5) / Max(1, LPercOpts.HopFrames))));
              LResult.PercussiveEnv[LFeatIdx] := LPercBands.Features[LMappedIdx].Rms;
              for LBandIdx := 0 to 2 do
              begin
                LMappedBands[LBandIdx].Magnitude[LFeatIdx] := LPercBands.Bands[LBandIdx].Magnitude[LMappedIdx];
                LMappedBands[LBandIdx].PositiveFlux[LFeatIdx] := LPercBands.Bands[LBandIdx].PositiveFlux[LMappedIdx];
              end;
            end;
            LResult.PercussiveBands := LMappedBands;
          end;

          for LFeatIdx := 0 to High(LResult.Features) do
          begin
            if LFeatIdx <= High(LResult.HarmonicFeatures) then
              LResult.HarmonicEnv[LFeatIdx] := LResult.HarmonicFeatures[LFeatIdx].Rms
            else
              LResult.HarmonicEnv[LFeatIdx] := LResult.Features[LFeatIdx].Rms;
          end;

          LResult.HasSeparatedFeatures :=
            (Length(LResult.HarmonicFeatures) = Length(LResult.Features)) and
            (Length(LResult.BassFeatures) = Length(LResult.Features)) and
            (Length(LResult.PercussiveBands) = 3);

          AHarmonicClip := TAudioClip.Create(LHpss.Harmonic.SampleRate,
            LHpss.Harmonic.Channels, LHpss.Harmonic.CopySamples);
          APercussiveClip := TAudioClip.Create(LHpss.Percussive.SampleRate,
            LHpss.Percussive.Channels, LHpss.Percussive.CopySamples);
        finally
          LBassClip.Free;
          LHpss.Free;
        end;
      end;
    finally
      if LHpssInputOwned then
        LHpssInput.Free;
      LMono.Free;
    end;
  end;

  { Periodic pitch & beat extraction:
    - For high-rate real mixes (>= 16 kHz) where HPSS succeeded, track periodic
      pitch once on percussion-free mono AHarmonicClip (cleaner + 2x faster) and
      measure beats on mono mix once.
    - For low-rate/short clips (< 16 kHz or no HPSS), retain exact per-channel
      measurement contract. }
  SetLength(LResult.ChannelPitches, AClip.Channels);
  SetLength(LResult.ChannelBeats, AClip.Channels);
  if (AClip.SampleRate >= 16000) and (AHarmonicClip <> nil) then
  begin
    ReportWork(AProgress, 'musical_pitch_channel', wuItems, 0, AClip.Channels);
    LFrames := Min(AClip.FrameCount, AClip.SampleRate * MusicalPitchSeconds);
    SetLength(LSamples, LFrames);
    if AClip.Channels = 2 then
      for LFrame := 0 to LFrames - 1 do
        LSamples[LFrame] := 0.5 * (AClip.SampleAt(LFrame, 0) + AClip.SampleAt(LFrame, 1))
    else
      for LFrame := 0 to LFrames - 1 do
        LSamples[LFrame] := AClip.SampleAt(LFrame, 0);
    LMono := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
    LResampled := nil;
    LHarmResampled := nil;
    LTrack := nil;
    try
      LResampled := ResampleClip(LMono, MusicalPitchRate, AProgress);
      LResult.PitchFrames := LResampled.FrameCount;
      LPitchOptions := DefaultPitchTrackOptions(MusicalPitchRate);
      if LResampled.FrameCount >= PitchTrackRequiredFrames(MusicalPitchRate, LPitchOptions) then
      begin
        LMonoBeats := MeasureWaveBeats(LResampled, DefaultBeatGridOptions, AProgress);
        { Slice harmonic clip to matching MusicalPitchSeconds for percussion-clean YIN.
          When vocal separation removed/split center vocals on stereo sources, track
          instrumental periodic pitch on the Stereo Side signal so YIN does not lock onto the singer! }
        if (AVocalMode <> vmInclude) and LResult.VocalSeparationAvailable and (AClip.Channels = 2) then
        begin
          LFrames := Min(AClip.FrameCount, AClip.SampleRate * MusicalPitchSeconds);
          SetLength(LSamples, LFrames);
          for LFrame := 0 to LFrames - 1 do
            LSamples[LFrame] := 0.5 * (AClip.SampleAt(LFrame, 0) - AClip.SampleAt(LFrame, 1));
          LBassClip := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
        end
        else
        begin
          LFrames := Min(AHarmonicClip.FrameCount, AHarmonicClip.SampleRate * MusicalPitchSeconds);
          SetLength(LSamples, LFrames);
          for LFrame := 0 to LFrames - 1 do
            LSamples[LFrame] := AHarmonicClip.SampleAt(LFrame, 0);
          LBassClip := TAudioClip.Create(AHarmonicClip.SampleRate, 1, LSamples);
        end;
        try
          LHarmResampled := ResampleClip(LBassClip, MusicalPitchRate, AProgress);
        finally
          LBassClip.Free;
        end;
        if LHarmResampled.FrameCount >= PitchTrackRequiredFrames(MusicalPitchRate, LPitchOptions) then
        begin
          LTrack := TPitchTrack.Create(LHarmResampled, 0, LPitchOptions, 0, AProgress);
          LMonoSpans := LTrack.CopySpans;
        end
        else
          LMonoSpans := nil;
        for LChannel := 0 to AClip.Channels - 1 do
        begin
          LResult.ChannelBeats[LChannel] := LMonoBeats;
          LResult.ChannelPitches[LChannel] := Copy(LMonoSpans);
        end;
      end;
    finally
      LTrack.Free;
      LHarmResampled.Free;
      LResampled.Free;
      LMono.Free;
    end;
    ReportWork(AProgress, 'musical_pitch_channel', wuItems, AClip.Channels, AClip.Channels);
  end
  else
  begin
    LFrames := Min(AClip.FrameCount, AClip.SampleRate * MusicalPitchSeconds);
    for LChannel := 0 to AClip.Channels - 1 do
    begin
      ReportWork(AProgress, 'musical_pitch_channel', wuItems, LChannel, AClip.Channels);
      SetLength(LSamples, LFrames);
      for LFrame := 0 to LFrames - 1 do
      begin
        LSamples[LFrame] := AClip.SampleAt(LFrame, LChannel);
      end;
      LMono := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
      LResampled := nil;
      LTrack := nil;
      try
        LResampled := ResampleClip(LMono, MusicalPitchRate, AProgress);
        LResult.PitchFrames := LResampled.FrameCount;
        LPitchOptions := DefaultPitchTrackOptions(MusicalPitchRate);
        if LResampled.FrameCount < PitchTrackRequiredFrames(MusicalPitchRate, LPitchOptions) then
        begin
          Continue;
        end;
        LResult.ChannelBeats[LChannel] := MeasureWaveBeats(LResampled,
          DefaultBeatGridOptions, AProgress);
        LTrack := TPitchTrack.Create(LResampled, 0,
          LPitchOptions, 0, AProgress);
        LResult.ChannelPitches[LChannel] := LTrack.CopySpans;
      finally
        LTrack.Free;
        LResampled.Free;
        LMono.Free;
      end;
    end;
    ReportWork(AProgress, 'musical_pitch_channel', wuItems, AClip.Channels, AClip.Channels);
  end;
  Result := LResult;
end;

function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
  out AHarmonicClip, APercussiveClip: TAudioClip;
  const AProgress: TWorkProgressCallback): TMusicalObservations;
begin
  Result := MeasureMusicalObservationsWithClips(AClip, vmInclude,
    AHarmonicClip, APercussiveClip, AProgress);
end;

function MeasureMusicalObservations(const AClip: TAudioClip;
  const AVocalMode: TVocalSeparationMode;
  const AProgress: TWorkProgressCallback): TMusicalObservations;
var
  LHarm, LPerc: TAudioClip;
begin
  LHarm := nil;
  LPerc := nil;
  try
    Result := MeasureMusicalObservationsWithClips(AClip, AVocalMode, LHarm, LPerc, AProgress);
  finally
    LPerc.Free;
    LHarm.Free;
  end;
end;

function MeasureMusicalObservations(const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback): TMusicalObservations;
begin
  Result := MeasureMusicalObservations(AClip, vmInclude, AProgress);
end;

end.
