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
  TChannelPitchSpans = array of TPitchSpans;
  TChannelBeatEvidence = array of TWaveBeatEvidence;
  TLeadMidiSeries = array of Integer;
  TEnvelopeSeries = array of Double;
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
    PercussiveBands: TAudioBandSeriesArray;
    { Aligned per-feature-hop RMS envelopes for Input WAV Clip X-Ray visualization }
    HarmonicEnv: TEnvelopeSeries;
    PercussiveEnv: TEnvelopeSeries;
  end;

{ Experimental measurements, never admitted notes, roles or key truth.
  Chroma and sound features cover the complete bounded clip. Each channel's
  periodic-pitch hypotheses cover only its first eight seconds at 8 kHz.
  Reuses primary analysis, tonal, resampling and pitch implementations.
  Callback exceptions propagate; no partial result is published. }
function MeasureMusicalObservations(const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations;
{ Same bounded measurement, also returning owned detached HPSS Harmonic and
  Percussive clips (nil when HPSS was skipped for short clips) so callers such
  as acoustic profiling or Studio Clip X-Ray can reuse the exact separation
  without running STFT median filtering twice. Caller frees both clips. }
function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
  out AHarmonicClip, APercussiveClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil): TMusicalObservations;

implementation

uses Math, pythian.onset, pythian.resample, pythian.beat,
  pythian.separation, pythian.biquad, pythian.fourier;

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
procedure ComputeHiResHarmonicStreams(const AHarmonic: TAudioClip;
  const ABaseSampleRate: Integer;
  const ABaseFeatures: TAudioFeatures; const AOptions: TAnalysisOptions;
  out AHarmonicFeatures, ABassFeatures: TAudioFeatures;
  out ALeadMidi: TLeadMidiSeries;
  const AProgress: TWorkProgressCallback);
const
  CHiResRate = 8000;
  CHiResFft = 4096;
  CHiResHop = 512; // 64 ms
var
  LMonoSamples: TAudioSamples;
  LMonoClip, LMono8k: TAudioClip;
  I, H, B, LHiCount, LHalf, LStart8k, LSrcIdx, LBestLeadBin, LNbStart, LNbEnd, LNbCount, K: Integer;
  LSubStart, LSubEnd, LPrevLead, LCurLead, LNextLead: Integer;
  LIsOvertone: Boolean;
  LReal, LImag, LWin, LMag, LPrevHarmMag, LPrevBassMag: TFourierValues;
  LBinFreq, LBinSemiWeight, LBinBassScale, LBinHarmScale: array of Double;
  LBinMidi, LBinPc: array of Integer;
  LHiHarmChroma, LHiBassChroma: array of TPitchClassWeights;
  LHiHarmRms, LHiBassRms, LHiHarmFlux, LHiBassFlux: array of Double;
  LHiLeadMidi, LRawLeadMidi: array of Integer;
  LFreq, LMidiF, LFrac, LPeakFactor, LW, LParsevalScale: Double;
  LBassPow, LHarmPow, LBassSum, LHarmSum, LBassMagTot, LHarmMagTot: Double;
  LPrevBassTot, LPrevHarmTot, LBassFluxVal, LHarmFluxVal: Double;
  LLeadMax, LNbSum, LCenter8k, LMaxSub2, LMaxSub3: Double;
  LMidiNote: Integer;
begin
  AHarmonicFeatures := nil;
  ABassFeatures := nil;
  ALeadMidi := nil;
  SetLength(LMonoSamples, AHarmonic.FrameCount);
  for I := 0 to AHarmonic.FrameCount - 1 do
    if AHarmonic.Channels = 2 then
      LMonoSamples[I] := 0.5 * (AHarmonic.SampleAt(I, 0) + AHarmonic.SampleAt(I, 1))
    else
      LMonoSamples[I] := AHarmonic.SampleAt(I, 0);
  LMonoClip := TAudioClip.Create(AHarmonic.SampleRate, 1, LMonoSamples);
  LMono8k := nil;
  try
    LMono8k := ResampleClip(LMonoClip, CHiResRate, AProgress);
    LHalf := CHiResFft div 2;
    LHiCount := Max(1, (LMono8k.FrameCount + CHiResHop - 1) div CHiResHop);
    SetLength(LWin, CHiResFft);
    for I := 0 to CHiResFft - 1 do
      LWin[I] := 0.5 * (1.0 - Cos(2.0 * Pi * I / CHiResFft));
    SetLength(LReal, CHiResFft);
    SetLength(LImag, CHiResFft);
    SetLength(LMag, LHalf + 1);
    SetLength(LPrevHarmMag, LHalf + 1);
    SetLength(LPrevBassMag, LHalf + 1);
    SetLength(LBinFreq, LHalf + 1);
    SetLength(LBinMidi, LHalf + 1);
    SetLength(LBinPc, LHalf + 1);
    SetLength(LBinSemiWeight, LHalf + 1);
    SetLength(LBinBassScale, LHalf + 1);
    SetLength(LBinHarmScale, LHalf + 1);

    for B := 0 to LHalf do
    begin
      LFreq := (B * 1.0) * CHiResRate / CHiResFft;
      LBinFreq[B] := LFreq;
      LBinMidi[B] := -1;
      LBinPc[B] := -1;
      LBinSemiWeight[B] := 0;
      LBinBassScale[B] := 0;
      LBinHarmScale[B] := 0;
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
    // Hann window Parseval factor: RMS = Sqrt(2 * Sum(|Y[k]|^2) / (0.375 * N^2))
    LParsevalScale := 2.0 / (0.375 * (CHiResFft * 1.0) * (CHiResFft * 1.0));
    LPrevBassTot := 0;
    LPrevHarmTot := 0;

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

      for B := 1 to LHalf - 1 do
      begin
        if LBinPc[B] < 0 then Continue;
        if (LMag[B] >= LMag[B - 1]) and (LMag[B] >= LMag[B + 1]) then
          LPeakFactor := 1.0
        else
          LPeakFactor := 0.16;

        if LBinBassScale[B] > 0 then
        begin
          LBassPow := LBassPow + Sqr(LMag[B]);
          LBassMagTot := LBassMagTot + LMag[B];
          LBassFluxVal := LBassFluxVal + Max(0.0, LMag[B] - LPrevBassMag[B]);
          LPrevBassMag[B] := LMag[B];
          { Harmonic-comb reinforcement (f + 0.42*2f + 0.20*3f) helps true bass
            fundamentals stand out cleanly against subharmonic rumble and fuzz overtones. }
          LW := LMag[B];
          if 2 * B <= LHalf then LW := LW + 0.42 * LMag[2 * B];
          if 3 * B <= LHalf then LW := LW + 0.20 * LMag[3 * B];
          LW := LW * LPeakFactor * LBinSemiWeight[B] * LBinBassScale[B];
          LHiBassChroma[H][LBinPc[B]] := LHiBassChroma[H][LBinPc[B]] + LW;
          LBassSum := LBassSum + LW;
        end;

        if LBinHarmScale[B] > 0 then
        begin
          LHarmPow := LHarmPow + Sqr(LMag[B]);
          LHarmMagTot := LHarmMagTot + LMag[B];
          LHarmFluxVal := LHarmFluxVal + Max(0.0, LMag[B] - LPrevHarmMag[B]);
          LPrevHarmMag[B] := LMag[B];
          LW := LMag[B];
          if 2 * B <= LHalf then LW := LW + 0.35 * LMag[2 * B];
          if 3 * B <= LHalf then LW := LW + 0.16 * LMag[3 * B];
          LW := LW * LPeakFactor * LBinSemiWeight[B] * LBinHarmScale[B];
          LHiHarmChroma[H][LBinPc[B]] := LHiHarmChroma[H][LBinPc[B]] + LW;
          LHarmSum := LHarmSum + LW;
        end;

        if (LBinFreq[B] >= 260.0) and (LBinFreq[B] <= 2200.0) and
          (LPeakFactor >= 0.99) and (LMag[B] > LLeadMax) then
        begin
          LLeadMax := LMag[B];
          LBestLeadBin := B;
        end;
      end;

      LHiBassRms[H] := Sqrt(LBassPow * LParsevalScale);
      LHiHarmRms[H] := Sqrt(LHarmPow * LParsevalScale);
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
          if LMag[K] > LMaxSub2 then
            LMaxSub2 := LMag[K];
        LSubStart := Max(1, (LBestLeadBin div 3) - 1);
        LSubEnd := Min(LHalf - 1, ((LBestLeadBin + 2) div 3) + 1);
        for K := LSubStart to LSubEnd do
          if LMag[K] > LMaxSub3 then
            LMaxSub3 := LMag[K];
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
            if LMag[K] >= LLeadMax * 1.15 then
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
              LNbSum := LNbSum + LMag[K];
              Inc(LNbCount);
            end;
          if (LNbCount > 0) and (LBinFreq[LBestLeadBin] >= 260.0) and
            (LLeadMax >= (LNbSum / LNbCount) * 2.85) then
            LHiLeadMidi[H] := LBinMidi[LBestLeadBin];
        end;
      end;
    end;

    // 3-hop temporal debounce filter: reject isolated 1-hop (~64 ms) pitch flickers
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
    end;

    SetLength(AHarmonicFeatures, Length(ABaseFeatures));
    SetLength(ABassFeatures, Length(ABaseFeatures));
    SetLength(ALeadMidi, Length(ABaseFeatures));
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
    end;
  finally
    LMono8k.Free;
    LMonoClip.Free;
  end;
end;

function MeasureMusicalObservationsWithClips(const AClip: TAudioClip;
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
  LPercBands: TAudioBandAnalysis;
  LMappedBands: TAudioBandSeriesArray;
  LPercEnergy, LHarmEnergy, LMaxPercRms, LPercGate, LCenterPerc: Double;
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
  LResult.AnalysisOptions := DefaultOnsetAnalysisOptions(AClip.SampleRate);
  LBandAnalysis := AnalyzeAudioBands(AClip, LResult.AnalysisOptions,
    [0, 200, 2000, AClip.SampleRate / 2], AProgress);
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
            ComputeHiResHarmonicStreams(LHpss.Harmonic, AClip.SampleRate, LResult.Features,
              LResult.AnalysisOptions, LResult.HarmonicFeatures, LResult.BassFeatures,
              LResult.LeadSpectralMidi, AProgress);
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

          { Map HPSS percussive bands & RMS cleanly onto base AClip feature hops }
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
        { Slice harmonic clip to matching MusicalPitchSeconds for percussion-clean YIN }
        LFrames := Min(AHarmonicClip.FrameCount, AHarmonicClip.SampleRate * MusicalPitchSeconds);
        SetLength(LSamples, LFrames);
        for LFrame := 0 to LFrames - 1 do
          LSamples[LFrame] := AHarmonicClip.SampleAt(LFrame, 0);
        LBassClip := TAudioClip.Create(AHarmonicClip.SampleRate, 1, LSamples);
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

function MeasureMusicalObservations(const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback): TMusicalObservations;
var
  LHarm, LPerc: TAudioClip;
begin
  LHarm := nil;
  LPerc := nil;
  try
    Result := MeasureMusicalObservationsWithClips(AClip, LHarm, LPerc, AProgress);
  finally
    LPerc.Free;
    LHarm.Free;
  end;
end;

end.
