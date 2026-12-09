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
program pythian_tests_dsp_tone_rig;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.fourier,
  pythian.biquad,
  pythian.dynamics,
  pythian.effects,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.effects.studio,
  pythian.reverb,
  pythian.delay.modulated,
  pythian.bus,
  pythian.mix.recipe,
  pythian.tone.rig,
  pythian.instrument.fingerprint,
  pythian.acoustic.profile;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create(AMessage);
end;

function ComputeStereoCorrelation(const ASamples: TAudioSamples; const AFrames: Integer): Double;
var
  I: Integer;
  L, R, SumSqL, SumSqR, SumLR, Denom: Double;
begin
  SumSqL := 0.0;
  SumSqR := 0.0;
  SumLR := 0.0;
  for I := 0 to AFrames - 1 do
  begin
    L := ASamples[I * 2];
    R := ASamples[I * 2 + 1];
    SumSqL := SumSqL + L * L;
    SumSqR := SumSqR + R * R;
    SumLR := SumLR + L * R;
  end;
  Denom := Sqrt(SumSqL * SumSqR);
  if Denom <= 1e-12 then
    Exit(1.0);
  Result := SumLR / Denom;
end;

procedure FillMusicalTestSignal(out ASamples: TAudioSamples;
  const AFrames, ASampleRate: Integer; const APreWide: Boolean);
var
  I: Integer;
  T, LEnv, LSig, LSide: Double;
begin
  SetLength(ASamples, AFrames * 2);
  for I := 0 to AFrames - 1 do
  begin
    T := I / Double(ASampleRate);
    if I < (AFrames * 3) div 4 then
      LEnv := 0.72 * Exp(-1.3 * (T - Floor(T * 2.0) * 0.5))
    else
      LEnv := 0.0;
    LSig := LEnv * (
      0.34 * Sin(2.0 * Pi * 146.83 * T) +
      0.28 * Sin(2.0 * Pi * 220.00 * T) +
      0.24 * Sin(2.0 * Pi * 293.66 * T) +
      0.20 * Sin(2.0 * Pi * 440.00 * T) +
      0.16 * Sin(2.0 * Pi * 659.25 * T) +
      0.12 * Sin(2.0 * Pi * 1318.5 * T) +
      0.08 * Cos(2.0 * Pi * 2637.0 * T));
    if APreWide then
    begin
      LSide := LEnv * (
        0.18 * Cos(2.0 * Pi * 329.63 * T) +
        0.15 * Sin(2.0 * Pi * 880.00 * T + 1.1) +
        0.10 * Cos(2.0 * Pi * 1760.0 * T + 0.7));
      ASamples[I * 2] := Single(LSig + LSide);
      ASamples[I * 2 + 1] := Single(LSig - LSide);
    end
    else
    begin
      ASamples[I * 2] := Single(LSig);
      ASamples[I * 2 + 1] := Single(LSig);
    end;
  end;
end;

procedure CheckLib10AllPresetsMonoSafe;
const
  CRate = 48000;
  CFrames = 48000; { 1.0 s rich harmonic test signal }
var
  LFamily: TToneRigFamily;
  LPresets: TToneRigPresets;
  LPreset: TToneRigPreset;
  LRig: TRoleToneRig;
  LSamples, LGraphOut: TAudioSamples;
  LCorr, LMinCorr: Double;
  LPresetCount, I: Integer;
  LWidths: array[0..2] of Double;
  W, F: Integer;
  LRecipe: TStemMixRecipe;
  LCleanParts: TPartMixRecipes;
  LGraph: TBusGraph;
  LInputs: TBusFrames;
  LCleanOff, LStemOff, LMasterBus: Integer;
  LOutL, LOutR: Double;
  LTestNames: array[0..1] of String;
begin
  LMinCorr := 1.0;
  LPresetCount := 0;

  { 1. Audit EVERY built-in preset across all 4 families at default AND max width (1.0),
       for BOTH synth-stem (AIsPhysicalStem=False) AND wide physical-stem (AIsPhysicalStem=True). }
  for LFamily := Low(TToneRigFamily) to High(TToneRigFamily) do
  begin
    LPresets := ToneRigPresetsForFamily(LFamily);
    for I := 0 to High(LPresets) do
    begin
      Inc(LPresetCount);
      { Default preset settings, synth path }
      LRig := LPresets[I].Rig;
      FillMusicalTestSignal(LSamples, CFrames, CRate, False);
      ApplyToneRigPostChainToStereoSamples(LSamples, CFrames, CRate, LRig, False);
      LCorr := ComputeStereoCorrelation(LSamples, CFrames);
      if LCorr < LMinCorr then LMinCorr := LCorr;
      Check(LCorr > 0.15, Format('LIB-10 preset %s (default synth) stereo correlation too low: %.3f',
        [LPresets[I].Id, LCorr]));

      { Max stereo width (1.0), synth path }
      LRig := LPresets[I].Rig;
      LRig.WarmthEnabled := True;
      LRig.StereoWidth := 1.0;
      FillMusicalTestSignal(LSamples, CFrames, CRate, False);
      ApplyToneRigPostChainToStereoSamples(LSamples, CFrames, CRate, LRig, False);
      LCorr := ComputeStereoCorrelation(LSamples, CFrames);
      if LCorr < LMinCorr then LMinCorr := LCorr;
      Check(LCorr > 0.15, Format('LIB-10 preset %s (max width synth) stereo correlation too low: %.3f',
        [LPresets[I].Id, LCorr]));

      { Max stereo width (1.0), pre-wide physical stem path }
      FillMusicalTestSignal(LSamples, CFrames, CRate, True);
      ApplyToneRigPostChainToStereoSamples(LSamples, CFrames, CRate, LRig, True);
      LCorr := ComputeStereoCorrelation(LSamples, CFrames);
      if LCorr < LMinCorr then LMinCorr := LCorr;
      Check(LCorr > 0.15, Format('LIB-10 preset %s (max width physical) stereo correlation too low: %.3f',
        [LPresets[I].Id, LCorr]));
    end;
  end;
  Check(LPresetCount >= 20, 'Expected at least 20 built-in tone rig presets');

  { 2. Explicit regression check on desert_fuzz at widths 0.72, 0.76, 1.00 and psych_phaser }
  LWidths[0] := 0.72;
  LWidths[1] := 0.76;
  LWidths[2] := 1.00;
  Check(FindToneRigPreset(trfElectricGuitar, 'desert_fuzz', LPreset), 'desert_fuzz preset missing');
  for W := 0 to High(LWidths) do
  begin
    LRig := LPreset.Rig;
    LRig.WarmthEnabled := True;
    LRig.StereoWidth := LWidths[W];
    FillMusicalTestSignal(LSamples, CFrames, CRate, False);
    ApplyToneRigPostChainToStereoSamples(LSamples, CFrames, CRate, LRig, False);
    LCorr := ComputeStereoCorrelation(LSamples, CFrames);
    Check(LCorr > 0.35, Format('LIB-10 desert_fuzz width=%.2f correlation=%.3f <= 0.35',
      [LWidths[W], LCorr]));
  end;

  Check(FindToneRigPreset(trfElectricGuitar, 'psych_phaser', LPreset), 'psych_phaser preset missing');
  LRig := LPreset.Rig;
  LRig.WarmthEnabled := True;
  LRig.StereoWidth := 1.0;
  FillMusicalTestSignal(LSamples, CFrames, CRate, False);
  ApplyToneRigPostChainToStereoSamples(LSamples, CFrames, CRate, LRig, False);
  LCorr := ComputeStereoCorrelation(LSamples, CFrames);
  Check(LCorr > 0.35, Format('LIB-10 psych_phaser max width correlation=%.3f <= 0.35', [LCorr]));

  { 3. Live StemMixGraph & DualClassStemMixGraph regression on pre-wide stereo inputs
       with AppendToneRigEffects at StereoWidth=1.0 (desert_fuzz & psych_phaser) }
  LTestNames[0] := 'desert_fuzz';
  LTestNames[1] := 'psych_phaser';
  SetLength(LGraphOut, CFrames * 2);
  for W := 0 to 1 do
  begin
    Check(FindToneRigPreset(trfElectricGuitar, LTestNames[W], LPreset), 'Missing preset ' + LTestNames[W]);
    LRig := LPreset.Rig;
    LRig.WarmthEnabled := True;
    LRig.StereoWidth := 1.0;

    { Standard CreateStemMixGraph }
    LRecipe := DefaultStemMixRecipe(1);
    AppendToneRigEffects(LRecipe.Parts[0].Effects, LRig, False, CRate);
    LGraph := CreateStemMixGraph(LRecipe, CRate);
    try
      FillMusicalTestSignal(LSamples, CFrames, CRate, True);
      SetLength(LInputs, LGraph.BusCount);
      for F := 0 to CFrames - 1 do
      begin
        FillChar(LInputs[0], Length(LInputs) * SizeOf(TStereoFrame), 0);
        LInputs[0].Left := LSamples[F * 2];
        LInputs[0].Right := LSamples[F * 2 + 1];
        LGraph.Process(LInputs, LOutL, LOutR);
        LGraphOut[F * 2] := Single(LOutL);
        LGraphOut[F * 2 + 1] := Single(LOutR);
      end;
      LCorr := ComputeStereoCorrelation(LGraphOut, CFrames);
      Check(LCorr > 0.15, Format('LIB-10 CreateStemMixGraph %s (pre-wide, w=1.0) corr=%.3f <= 0.15',
        [LTestNames[W], LCorr]));
    finally
      LGraph.Free;
    end;

    { CreateDualClassStemMixGraph }
    SetLength(LCleanParts, 1);
    LCleanParts[0] := DefaultStemMixRecipe(1).Parts[0];
    LGraph := CreateDualClassStemMixGraph(LRecipe, LCleanParts, CRate, LCleanOff, LStemOff, LMasterBus);
    try
      SetLength(LInputs, LGraph.BusCount);
      for F := 0 to CFrames - 1 do
      begin
        FillChar(LInputs[0], Length(LInputs) * SizeOf(TStereoFrame), 0);
        LInputs[0].Left := LSamples[F * 2];
        LInputs[0].Right := LSamples[F * 2 + 1];
        LGraph.Process(LInputs, LOutL, LOutR);
        LGraphOut[F * 2] := Single(LOutL);
        LGraphOut[F * 2 + 1] := Single(LOutR);
      end;
      LCorr := ComputeStereoCorrelation(LGraphOut, CFrames);
      Check(LCorr > 0.15, Format('LIB-10 CreateDualClassStemMixGraph %s (pre-wide, w=1.0) corr=%.3f <= 0.15',
        [LTestNames[W], LCorr]));
    finally
      LGraph.Free;
    end;
  end;

  WriteLn(Format('1) LIB-10 passed: audited %d built-in presets x3 configs + StemMixGraph/DualClass pre-wide, worst corr = +%.3f (> +0.15)',
    [LPresetCount, LMinCorr]));
end;

procedure ComputeCentroidAndBands(const ASamples: array of Double;
  const ASampleRate: Integer; out ARmsDb, ACentroidHz, ABass60_250Pct, AHighMid800_4kPct: Double);
const
  CN = 2048;
var
  LRe, LIm: TFourierValues;
  I, K, LBin, LWinCount: Integer;
  LSumSq, LMag, LFreq, LSpecSum, LWeighted, LCentSum: Double;
  LESub, LEBass, LELowMid, LEHighMid, LEAir, LETot: Double;
begin
  LSumSq := 0.0;
  for I := 0 to High(ASamples) do
    LSumSq := LSumSq + ASamples[I] * ASamples[I];
  if Length(ASamples) > 0 then
    ARmsDb := 20.0 * Log10(Max(1e-9, Sqrt(LSumSq / Length(ASamples))))
  else
    ARmsDb := -120.0;

  SetLength(LRe, CN);
  SetLength(LIm, CN);
  LESub := 0.0; LEBass := 0.0; LELowMid := 0.0; LEHighMid := 0.0; LEAir := 0.0;
  LCentSum := 0.0;
  LWinCount := 0;
  I := 0;
  while I + CN <= Length(ASamples) do
  begin
    for K := 0 to CN - 1 do
    begin
      LRe[K] := ASamples[I + K] * PeriodicHannWeight(K, CN);
      LIm[K] := 0.0;
    end;
    Fourier(LRe, LIm, False);
    LSpecSum := 0.0;
    LWeighted := 0.0;
    for LBin := 1 to (CN div 2) - 1 do
    begin
      LMag := Sqrt(LRe[LBin] * LRe[LBin] + LIm[LBin] * LIm[LBin]);
      LFreq := (Double(LBin) * ASampleRate) / CN;
      LSpecSum := LSpecSum + LMag * LMag;
      LWeighted := LWeighted + LFreq * (LMag * LMag);
      if (LFreq >= 20.0) and (LFreq < 60.0) then LESub := LESub + LMag * LMag
      else if (LFreq >= 60.0) and (LFreq < 250.0) then LEBass := LEBass + LMag * LMag
      else if (LFreq >= 250.0) and (LFreq < 800.0) then LELowMid := LELowMid + LMag * LMag
      else if (LFreq >= 800.0) and (LFreq < 4000.0) then LEHighMid := LEHighMid + LMag * LMag
      else if LFreq >= 4000.0 then LEAir := LEAir + LMag * LMag;
    end;
    if LSpecSum > 1e-9 then
    begin
      LCentSum := LCentSum + (LWeighted / LSpecSum);
      Inc(LWinCount);
    end;
    Inc(I, CN);
  end;
  if LWinCount > 0 then ACentroidHz := LCentSum / LWinCount else ACentroidHz := 0.0;
  LETot := Max(1e-12, LESub + LEBass + LELowMid + LEHighMid + LEAir);
  ABass60_250Pct := (LEBass / LETot) * 100.0;
  AHighMid800_4kPct := (LEHighMid / LETot) * 100.0;
end;

procedure CheckLib04AdaptiveTimbreDarkRefGuard;
const
  CRate = 48000;
  CFrames = 24000;
var
  LDarkRef, LBassCat, LLeadCat: TTimbreVector;
  LXferBass, LXferLead: TAdaptiveTimbreTransfer;
  LEff: TAdaptiveTimbreEffect;
  LDry, LWet: array of Double;
  I: Integer;
  T, LOutL, LOutR: Double;
  LDryRms, LWetRms, LDryCent, LWetCent, LDryBass, LWetBass, LDryHi, LWetHi: Double;
  LOverlap, LCombinedLow: Double;
  LClipSamples: TAudioSamples;
  LClip: TAudioClip;
  LProfile: TAcousticProfile;
begin
  { Extreme dark reference (290 Hz centroid, heavy sub/bass, very dark top) }
  LDarkRef := DefaultTimbreVector;
  LDarkRef.Valid := True;
  LDarkRef.Centroid01 := 0.08;
  LDarkRef.HighHarmRoll01 := 0.06;
  LDarkRef.FormantF101 := 0.14;
  LDarkRef.FormantF201 := 0.22;
  LDarkRef.OddHarmonic01 := 0.65;
  LDarkRef.Flatness01 := 0.12;
  LDarkRef.AttackSharp01 := 0.30;

  LBassCat := DefaultTimbreVector;
  LBassCat.Valid := True;
  LBassCat.Centroid01 := 0.42;
  LBassCat.HighHarmRoll01 := 0.45;
  LBassCat.FormantF101 := 0.35;
  LBassCat.FormantF201 := 0.55;

  LLeadCat := DefaultTimbreVector;
  LLeadCat.Valid := True;
  LLeadCat.Centroid01 := 0.62;
  LLeadCat.HighHarmRoll01 := 0.65;
  LLeadCat.FormantF101 := 0.48;
  LLeadCat.FormantF201 := 0.68;

  LXferBass := SolveAdaptiveTimbreTransfer(LDarkRef, LBassCat, 0.65);
  LXferLead := SolveAdaptiveTimbreTransfer(LDarkRef, LLeadCat, 0.65);

  { Verify universal spectral bounds prevent low-end swamping and muffled collapse }
  Check(LXferBass.LowTiltDb <= 2.65, Format('LIB-04 Bass LowTiltDb exceeded bound: %.2f', [LXferBass.LowTiltDb]));
  LOverlap := Max(0.0, Min(1.0, (420.0 - LXferBass.FormantF1Hz) / 260.0));
  LCombinedLow := Max(0.0, LXferBass.LowTiltDb) + LOverlap * Max(0.0, LXferBass.FormantF1Db);
  Check(LCombinedLow <= 2.85, Format('LIB-04 Bass coupled 60-250 Hz boost exceeded bound: %.2f dB', [LCombinedLow]));
  Check(LXferBass.HighRollHz >= 3800.0, Format('LIB-04 Bass HighRollHz collapsed below floor: %.1f Hz', [LXferBass.HighRollHz]));
  Check(LXferBass.FormantF2Db >= -1.55, Format('LIB-04 Bass FormantF2Db crushed presence: %.2f dB', [LXferBass.FormantF2Db]));

  Check(LXferLead.LowTiltDb <= 2.65, Format('LIB-04 Lead LowTiltDb exceeded bound: %.2f', [LXferLead.LowTiltDb]));
  Check(LXferLead.FormantF2Db >= -1.55, Format('LIB-04 Lead FormantF2Db crushed presence: %.2f dB', [LXferLead.FormantF2Db]));
  Check(LXferLead.HighRollHz >= 3800.0, Format('LIB-04 Lead HighRollHz collapsed below floor: %.1f Hz', [LXferLead.HighRollHz]));

  { Verify loudness-neutral gain trim & high-mid clarity retention on real Lead audio }
  SetLength(LDry, CFrames);
  SetLength(LWet, CFrames);
  for I := 0 to CFrames - 1 do
  begin
    T := I / Double(CRate);
    LDry[I] := 0.14 * Sin(2.0 * Pi * 220.0 * T) +
               0.11 * Sin(2.0 * Pi * 440.0 * T) +
               0.08 * Sin(2.0 * Pi * 660.0 * T) +
               0.07 * Sin(2.0 * Pi * 1320.0 * T) +
               0.05 * Sin(2.0 * Pi * 2200.0 * T);
  end;
  LEff := TAdaptiveTimbreEffect.Create(CRate,
    LXferLead.Alignment01, LXferLead.LowTiltDb, LXferLead.FormantF1Hz, LXferLead.FormantF1Db,
    LXferLead.FormantF2Hz, LXferLead.FormantF2Db, LXferLead.HighRollHz,
    LXferLead.OddDrive, LXferLead.EvenDrive, LXferLead.NoiseFuzz,
    LXferLead.NoiseToneHz, LXferLead.TransientPunch, LXferLead.ModQuirk);
  try
    for I := 0 to CFrames - 1 do
    begin
      LEff.Process(LDry[I], LDry[I], LOutL, LOutR);
      LWet[I] := 0.5 * (LOutL + LOutR);
    end;
  finally
    LEff.Free;
  end;

  ComputeCentroidAndBands(LDry, CRate, LDryRms, LDryCent, LDryBass, LDryHi);
  ComputeCentroidAndBands(LWet, CRate, LWetRms, LWetCent, LWetBass, LWetHi);
  Check(Abs(LWetRms - LDryRms) <= 2.5,
    Format('LIB-04 Adaptive timbre RMS drift too large: dry=%.2f wet=%.2f dB', [LDryRms, LWetRms]));
  Check(LWetCent >= 380.0,
    Format('LIB-04 Lead centroid collapsed too low: %.1f Hz', [LWetCent]));
  Check(LWetHi >= 8.0,
    Format('LIB-04 Lead 800-4k high-mid clarity crushed: %.1f%%', [LWetHi]));
  Check(LWetBass <= LDryBass + 12.0,
    Format('LIB-04 Lead 60-250 Hz ballooned excessively: dry=%.1f%% wet=%.1f%%', [LDryBass, LWetBass]));

  { Verify MeasureAcousticProfile isolates High band from heavy 70 Hz dark sub }
  SetLength(LClipSamples, CRate * 2); { 1.0 s stereo }
  for I := 0 to CRate - 1 do
  begin
    T := I / Double(CRate);
    LOutL := 0.58 * Sin(2.0 * Pi * 70.0 * T) +
             0.10 * Sin(2.0 * Pi * 1100.0 * T) +
             0.09 * Sin(2.0 * Pi * 2200.0 * T) +
             0.08 * Sin(2.0 * Pi * 3300.0 * T) +
             0.07 * Sin(2.0 * Pi * 4400.0 * T);
    LClipSamples[I * 2] := Single(LOutL);
    LClipSamples[I * 2 + 1] := Single(LOutL);
  end;
  LClip := TAudioClip.Create(CRate, 2, LClipSamples);
  try
    LProfile := MeasureAcousticProfile(LClip, 500000);
    Check(LProfile.HasBandTimbres and LProfile.LowBand.Valid and LProfile.MidBand.Valid and LProfile.HighBand.Valid,
      'LIB-04 MeasureAcousticProfile did not populate all 3 harmonic bands');
    Check(LProfile.HighBand.Centroid01 > LProfile.LowBand.Centroid01 + 0.15,
      Format('LIB-04 High band centroid polluted by 70 Hz sub: low=%.3f high=%.3f',
        [LProfile.LowBand.Centroid01, LProfile.HighBand.Centroid01]));
  finally
    LClip.Free;
  end;

  WriteLn(Format('2) LIB-04 passed: BassLow=+%.2fdB Roll=%.0fHz | Lead RMS %.2f->%.2fdB Cent %.0f->%.0fHz HiMid %.1f->%.1f%%',
    [LCombinedLow, LXferBass.HighRollHz, LDryRms, LWetRms, LDryCent, LWetCent, LDryHi, LWetHi]));
end;

procedure CheckLib02cQuiescenceAndThroughput;
const
  CRate = 48000;
  CFrames = 48000;
var
  LFdn: TFdnReverbEffect;
  LBloom: TBloomReverbEffect;
  LEcho: TTapeEchoEffect;
  LPhaser: TPhaserEffect;
  LWidth: TStereoWidthEffect;
  LAdapt: TAdaptiveTimbreEffect;
  LAmp, LAmpRef: TAmpCabEffect;
  LOutL, LOutR, LOut2L, LOut2R: Double;
  LInL, LInR: Double;
  LRefL, LRefR: array of Double;
  I: Integer;
  T0, T1: QWord;
  LElapsedMs: Double;
  LFps: Double;
begin
  { Verify every optimized hot-loop effect reports IsSilent=True on fresh Reset,
    wakes cleanly on audio, and replays bit-identically after Reset. }
  LFdn := TFdnReverbEffect.Create(CRate, DefaultFdnReverbSettings(CRate));
  LBloom := TBloomReverbEffect.Create(CRate, 2.2, 12.0, 0.45, 180.0, 0.25, 180.0, 0.0, 0.80, 0.35);
  LEcho := TTapeEchoEffect.Create(CRate, 280.0, 0.35, 0.55, 4200.0, 140.0, 0.25, 0.20, 0.28);
  LPhaser := TPhaserEffect.Create(CRate, 6.0, 0.45, 0.72, 950.0, 0.52, 0.48);
  LWidth := TStereoWidthEffect.Create(CRate, 165.0, 1.35, 0.72);
  LAdapt := TAdaptiveTimbreEffect.Create(CRate, 0.65, 1.8, 220.0, 1.1, 1400.0, -0.8, 4200.0,
    0.45, 0.35, 0.0, 2600.0, 0.15, 0.0);
  LAmp := TAmpCabEffect.Create(CRate, 16.0, 0.55, 3600.0, 0.45);
  try
    Check(LFdn.IsSilent, 'LIB-02c TFdnReverbEffect should start silent');
    Check(LBloom.IsSilent, 'LIB-02c TBloomReverbEffect should start silent');
    Check(LEcho.IsSilent, 'LIB-02c TTapeEchoEffect should start silent');
    Check(LPhaser.IsSilent, 'LIB-02c TPhaserEffect should start silent');
    Check(LWidth.IsSilent, 'LIB-02c TStereoWidthEffect should start silent');
    Check(LAdapt.IsSilent, 'LIB-02c TAdaptiveTimbreEffect should start silent');
    Check(LAmp.IsSilent, 'LIB-02c TAmpCabEffect should start silent');

    { Exact FMonoLocked handoff check: unlock LAmpRef before frame 0 with a
      sub-1e-25 opposite-sign probe (flushed to exact 0.0 inside every filter,
      so LAmpRef runs the full dual-channel stereo path while LAmp runs the
      mono-locked fast path for frames 0..255 and unlocks on frame 256). }
    LAmpRef := TAmpCabEffect.Create(CRate, 16.0, 0.55, 3600.0, 0.45);
    try
      LAmpRef.Process(1e-30, -1e-30, LOut2L, LOut2R);
      for I := 0 to 1023 do
      begin
        if I < 256 then
        begin
          LInL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate);
          LInR := LInL;
        end
        else
        begin
          LInL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate);
          LInR := 0.22 * Cos(2.0 * Pi * 330.0 * I / CRate);
        end;
        LAmp.Process(LInL, LInR, LOutL, LOutR);
        LAmpRef.Process(LInL, LInR, LOut2L, LOut2R);
        Check((Abs(LOutL - LOut2L) < 1e-13) and (Abs(LOutR - LOut2R) < 1e-13),
          Format('LIB-02c TAmpCabEffect mono->stereo handoff mismatch at frame %d: %.3e %.3e',
            [I, Abs(LOutL - LOut2L), Abs(LOutR - LOut2R)]));
      end;
      { Now force a stereo signal where L and R cross equal values mid-stream and
        verify channels stay genuinely independent (no accidental mono-lock re-entry) }
      LAmp.Reset;
      LAmp.Process(0.3, -0.3, LOutL, LOutR);
      LAmp.Process(0.0, 0.0, LOutL, LOutR);
      Check(Abs(LOutL - LOutR) > 1e-4, 'LIB-02c TAmpCabEffect lost stereo independence on equal-input crossing');
      LAmp.Reset;
    finally
      LAmpRef.Free;
    end;

    { Verify deterministic replay + active throughput of combined pedalboard chain }
    SetLength(LRefL, 2048);
    SetLength(LRefR, 2048);
    for I := 0 to 2047 do
    begin
      LOutL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate);
      LOutR := LOutL;
      LAmp.Process(LOutL, LOutR, LOutL, LOutR);
      LAdapt.Process(LOutL, LOutR, LOutL, LOutR);
      LPhaser.Process(LOutL, LOutR, LOutL, LOutR);
      LEcho.Process(LOutL, LOutR, LOutL, LOutR);
      LBloom.Process(LOutL, LOutR, LOutL, LOutR);
      LWidth.Process(LOutL, LOutR, LOutL, LOutR);
      LRefL[I] := LOutL;
      LRefR[I] := LOutR;
    end;
    LAmp.Reset; LAdapt.Reset; LPhaser.Reset; LEcho.Reset; LBloom.Reset; LWidth.Reset;
    for I := 0 to 2047 do
    begin
      LOut2L := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate);
      LOut2R := LOut2L;
      LAmp.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      LAdapt.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      LPhaser.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      LEcho.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      LBloom.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      LWidth.Process(LOut2L, LOut2R, LOut2L, LOut2R);
      Check((LOut2L = LRefL[I]) and (LOut2R = LRefR[I]),
        'LIB-02c Reset replay was not bit-exact');
    end;

    { Benchmark 1 second (48k frames) through full 6-stage active pedalboard }
    T0 := GetTickCount64;
    for I := 0 to CFrames - 1 do
    begin
      LOutL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate);
      LOutR := LOutL;
      LAmp.Process(LOutL, LOutR, LOutL, LOutR);
      LAdapt.Process(LOutL, LOutR, LOutL, LOutR);
      LPhaser.Process(LOutL, LOutR, LOutL, LOutR);
      LEcho.Process(LOutL, LOutR, LOutL, LOutR);
      LBloom.Process(LOutL, LOutR, LOutL, LOutR);
      LWidth.Process(LOutL, LOutR, LOutL, LOutR);
    end;
    T1 := GetTickCount64;
    LElapsedMs := Max(1.0, Double(T1 - T0));
    LFps := (Double(CFrames) * 1000.0) / LElapsedMs;
    Check(LFps > 100000.0,
      Format('LIB-02c 6-stage pedalboard throughput below 100k f/s floor: %.0f f/s', [LFps]));
    WriteLn(Format('3) LIB-02c passed: IsSilent quiescence + bit-exact Reset + 6-stage pedalboard %.0f f/s (%.2fx RT)',
      [LFps, LFps / CRate]));
  finally
    LAmp.Free;
    LAdapt.Free;
    LWidth.Free;
    LPhaser.Free;
    LEcho.Free;
    LBloom.Free;
    LFdn.Free;
  end;
end;

begin
  try
    CheckLib10AllPresetsMonoSafe;
    CheckLib04AdaptiveTimbreDarkRefGuard;
    CheckLib02cQuiescenceAndThroughput;
    WriteLn('DSP Tone Rig / Adaptive Timbre / Throughput suite PASSED (checks=', GChecks, ')');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
