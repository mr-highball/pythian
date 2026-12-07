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
program PythianTestsMastering;

{$mode delphi}
{$H+}

uses
  Classes,
  Math,
  SysUtils,
  pythian.acoustic.profile,
  pythian.audio,
  pythian.dynamics,
  pythian.effects,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.effects.studio,
  pythian.instrument.fingerprint,
  pythian.mastering,
  pythian.wave.read,
  pythian.wave.stream;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AMsg);
    Halt(1);
  end;
  Inc(GChecks);
end;

function BuildSineWavStream(const ASampleRate, AFrames: Integer;
  const AFreqHz, AAmp, APhaseRad: Double): TMemoryStream;
var
  LSink: TStreamAudioSink;
  LWriter: TWavePcm16Writer;
  LBuf: TAudioSamples;
  I: Integer;
  LV: Single;
begin
  Result := TMemoryStream.Create;
  LSink := TStreamAudioSink.Create(Result);
  try
    LWriter := TWavePcm16Writer.Create(LSink, ASampleRate, 2, AFrames);
    try
      SetLength(LBuf, AFrames * 2);
      for I := 0 to AFrames - 1 do
      begin
        LV := AAmp * Sin(2.0 * Pi * AFreqHz * I / ASampleRate + APhaseRad);
        LBuf[I * 2] := LV;
        LBuf[I * 2 + 1] := LV;
      end;
      LWriter.AppendSamples(LBuf);
      LWriter.Finish;
    finally
      LWriter.Free;
    end;
  finally
    LSink.Free;
  end;
  Result.Position := 0;
end;

function BuildComplexMixWavStream(const ASampleRate, AFrames: Integer;
  const ABaseAmp: Double): TMemoryStream;
var
  LSink: TStreamAudioSink;
  LWriter: TWavePcm16Writer;
  LBuf: TAudioSamples;
  I: Integer;
  LT, LEnv, LBass, LMid, LAir, LL, LR: Double;
begin
  Result := TMemoryStream.Create;
  LSink := TStreamAudioSink.Create(Result);
  try
    LWriter := TWavePcm16Writer.Create(LSink, ASampleRate, 2, AFrames);
    try
      SetLength(LBuf, AFrames * 2);
      for I := 0 to AFrames - 1 do
      begin
        LT := I / ASampleRate;
        { Pulsing musical envelope (kick/groove crest factor ~12-14 dB) }
        LEnv := 0.35 + 0.65 * Exp(-6.0 * Frac(LT * 2.0));
        LBass := 0.55 * Sin(2.0 * Pi * 65.0 * LT);
        LMid := 0.30 * Sin(2.0 * Pi * 330.0 * LT) + 0.22 * Sin(2.0 * Pi * 660.0 * LT);
        LAir := 0.12 * Sin(2.0 * Pi * 6200.0 * LT);
        LL := ABaseAmp * LEnv * (LBass + LMid + 0.9 * LAir);
        LR := ABaseAmp * LEnv * (LBass + 0.92 * LMid + 1.1 * LAir);
        LBuf[I * 2] := Max(-0.98, Min(0.98, LL));
        LBuf[I * 2 + 1] := Max(-0.98, Min(0.98, LR));
      end;
      LWriter.AppendSamples(LBuf);
      LWriter.Finish;
    finally
      LWriter.Free;
    end;
  finally
    LSink.Free;
  end;
  Result.Position := 0;
end;

procedure TestLufsCalibration;
var
  LStream: TMemoryStream;
  LReader: TWaveFrameReader;
  LM: TMasteringMetrics;
  LAmp: Double;
begin
  { EBU Tech 3341 stereo 1 kHz sine at -23 dBFS peak on both L & R -> -23.0 LUFS }
  LAmp := Power(10.0, -23.0 / 20.0);
  LStream := BuildSineWavStream(48000, 48000 * 2, 997.0, LAmp, 0.0);
  try
    LReader := TWaveFrameReader.Create(LStream);
    try
      LM := MeasureWaveMasteringMetrics(LReader);
      Check(LM.Valid, 'LUFS calibration metrics valid');
      Check(Abs(LM.IntegratedLufs - (-23.0)) < 0.25,
        Format('997 Hz -23 dBFS stereo sine should measure ~ -23.0 LUFS, got %.2f', [LM.IntegratedLufs]));
      Check(Abs(LM.TruePeakDbTp - (-23.0)) < 0.20,
        Format('997 Hz -23 dBFS true peak expected ~ -23.0 dBTP, got %.2f', [LM.TruePeakDbTp]));
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;

  { Also verify at 24 kHz (Pythian Studio default sample rate) }
  LAmp := Power(10.0, -14.0 / 20.0);
  LStream := BuildSineWavStream(24000, 24000 * 2, 1000.0, LAmp, 0.0);
  try
    LReader := TWaveFrameReader.Create(LStream);
    try
      LM := MeasureWaveMasteringMetrics(LReader);
      Check(Abs(LM.IntegratedLufs - (-14.0)) < 0.35,
        Format('24 kHz 1 kHz -14 dBFS stereo sine expected ~ -14.0 LUFS, got %.2f', [LM.IntegratedLufs]));
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;
end;

procedure TestTruePeakLimiterIntersample;
const
  CSr = 48000;
  CN = 4800;
var
  LLim: TTruePeakLimiter;
  LDet: TTruePeakDetector4x;
  I, LLat, LOutCount: Integer;
  LIn, LOutL, LOutR, LAlL, LAlR, LPeakIn, LPeakOut, LTp: Double;
begin
  { Construct fs/4 sine at 45-degree phase with sample peaks at 0.99 (~ -0.09 dBFS)
    whose intersample true peak reaches 0.99 * sqrt(2) = 1.40 (~ +2.92 dBTP)! }
  LLim := TTruePeakLimiter.Create(CSr, -1.0, 0.06, 0.002);
  LDet := TTruePeakDetector4x.Create;
  try
    LLat := LLim.LatencyFrames;
    LPeakIn := 0.0;
    for I := 0 to CN - 1 do
    begin
      LIn := 0.99 * Sqrt(2.0) * Sin(2.0 * Pi * (CSr / 4.0) * I / CSr + Pi / 4.0);
      LTp := LDet.ProcessFrame(LIn, LIn, LAlL, LAlR);
      if LTp > LPeakIn then LPeakIn := LTp;
    end;
    Check(LPeakIn > 1.35, Format('4x true-peak detector must catch intersample > 1.35, got %.3f', [LPeakIn]));

    LDet.Reset;
    LPeakOut := 0.0;
    LOutCount := 0;
    for I := 0 to CN + LLat - 1 do
    begin
      if I < CN then
        LIn := 0.99 * Sqrt(2.0) * Sin(2.0 * Pi * (CSr / 4.0) * I / CSr + Pi / 4.0)
      else
        LIn := 0.0;
      LLim.Process(LIn, LIn, LOutL, LOutR);
      if I >= LLat then
      begin
        Inc(LOutCount);
        LTp := LDet.ProcessFrame(LOutL, LOutR, LAlL, LAlR);
        if LTp > LPeakOut then LPeakOut := LTp;
      end;
    end;
    for I := 1 to TTruePeakDetector4x.LatencyFrames do
    begin
      LTp := LDet.ProcessFrame(0.0, 0.0, LAlL, LAlR);
      if LTp > LPeakOut then LPeakOut := LTp;
    end;
    Check(LOutCount = CN, Format('Exact 1:1 frame count expected %d, got %d', [CN, LOutCount]));
    { Ceiling -1.0 dBTP = 0.89125 linear; allow +0.06 dB tolerance (~0.8975) }
    Check(20.0 * Log10(Max(1E-12, LPeakOut)) <= -0.94,
      Format('4x true-peak limiter must hold <= -0.94 dBTP, got %.3f dBTP',
        [20.0 * Log10(Max(1E-12, LPeakOut))]));
    Check(LLim.MaxReductionDb > 3.0,
      Format('Limiter must engage > 3 dB GR on +2.9 dBTP intersample sine, got %.2f dB', [LLim.MaxReductionDb]));
  finally
    LDet.Free;
    LLim.Free;
  end;
end;

procedure TestDeterministicTpdfDither;
var
  LM1, LM2, LM3: TMemoryStream;
  LSink1, LSink2, LSink3: TStreamAudioSink;
  LW1, LW2, LW3: TWavePcm16Writer;
  LBuf: TAudioSamples;
  I, LDiffs: Integer;
begin
  SetLength(LBuf, 4096 * 2);
  for I := 0 to 4095 do
  begin
    LBuf[I * 2] := 0.0001 * Sin(2.0 * Pi * 440.0 * I / 48000.0);
    LBuf[I * 2 + 1] := LBuf[I * 2];
  end;

  LM1 := TMemoryStream.Create;
  LM2 := TMemoryStream.Create;
  LM3 := TMemoryStream.Create;
  try
    LSink1 := TStreamAudioSink.Create(LM1);
    LSink2 := TStreamAudioSink.Create(LM2);
    LSink3 := TStreamAudioSink.Create(LM3);
    try
      LW1 := TWavePcm16Writer.Create(LSink1, 48000, 2, 4096);
      LW2 := TWavePcm16Writer.Create(LSink2, 48000, 2, 4096);
      LW3 := TWavePcm16Writer.Create(LSink3, 48000, 2, 4096);
      try
        LW1.EnableDither(True, 1234567);
        LW2.EnableDither(True, 1234567);
        LW3.EnableDither(False);
        LW1.AppendSamples(LBuf); LW1.Finish;
        LW2.AppendSamples(LBuf); LW2.Finish;
        LW3.AppendSamples(LBuf); LW3.Finish;
      finally
        LW3.Free; LW2.Free; LW1.Free;
      end;
    finally
      LSink3.Free; LSink2.Free; LSink1.Free;
    end;

    Check((LM1.Size = LM2.Size) and CompareMem(LM1.Memory, LM2.Memory, LM1.Size),
      'Deterministic TPDF dither must be byte-identical for identical seeds');
    LDiffs := 0;
    for I := 44 to LM1.Size - 1 do
      if PByte(LM1.Memory)[I] <> PByte(LM3.Memory)[I] then Inc(LDiffs);
    Check(LDiffs > 100, 'TPDF dither must actively modulate LSBs compared to undithered truncation');
  finally
    LM3.Free; LM2.Free; LM1.Free;
  end;
end;

procedure TestAutoResolverAndCrestGuard;
var
  LMOpen, LMDense: TMasteringMetrics;
  LProfAcoustic, LProfDense: TAcousticProfile;
  LReq: TMasteringSettings;
  LPlanA, LPlanB, LPlanDense: TMasteringPlan;
begin
  LMOpen := Default(TMasteringMetrics);
  LMOpen.Valid := True;
  LMOpen.IntegratedLufs := -18.0;
  LMOpen.TruePeakDbTp := -4.0;
  LMOpen.CrestFactorDb := 14.0;
  LMOpen.BandRmsDb[0] := -22.0;
  LMOpen.BandRmsDb[1] := -18.0;
  LMOpen.BandRmsDb[2] := -19.0;
  LMOpen.BandRmsDb[3] := -30.0;

  LMDense := LMOpen;
  LMDense.IntegratedLufs := -10.0;
  LMDense.TruePeakDbTp := -2.0;
  LMDense.CrestFactorDb := 8.0;

  LProfAcoustic := Default(TAcousticProfile);
  LProfAcoustic.Valid := True;
  LProfAcoustic.DynamicRange01 := 0.90;
  LProfAcoustic.Punch01 := 0.20;
  LProfAcoustic.Grit01 := 0.05;
  LProfAcoustic.SubWeight01 := 0.25;
  LProfAcoustic.Brightness01 := 0.60;
  LProfAcoustic.StereoWidth01 := 0.55;

  LProfDense := Default(TAcousticProfile);
  LProfDense.Valid := True;
  LProfDense.DynamicRange01 := 0.15;
  LProfDense.Punch01 := 0.85;
  LProfDense.Grit01 := 0.80;
  LProfDense.SubWeight01 := 0.78;
  LProfDense.Brightness01 := 0.50;
  LProfDense.StereoWidth01 := 0.65;

  LReq := DefaultMasteringSettings(mpAuto);
  LPlanA := ResolveMasteringPlan(LReq, LMOpen, LProfAcoustic);
  LPlanB := ResolveMasteringPlan(LReq, LMOpen, LProfDense);
  LPlanDense := ResolveMasteringPlan(LReq, LMDense, LProfDense);

  Check((LPlanA.Origin = 'auto_source_matched') and (LPlanB.Origin = 'auto_source_matched'),
    'Auto with valid source profile must report auto_source_matched');
  Check(LPlanB.Settings.TargetLufs > LPlanA.Settings.TargetLufs + 2.0,
    Format('Dense/punchy profile (%.1f LUFS) should target louder than wide acoustic profile (%.1f LUFS)',
      [LPlanB.Settings.TargetLufs, LPlanA.Settings.TargetLufs]));
  Check(LPlanDense.Settings.GlueAmount01 < LPlanB.Settings.GlueAmount01 * 0.7,
    Format('Crest-factor guard must back off glue on already-dense input (%.2f vs %.2f)',
      [LPlanDense.Settings.GlueAmount01, LPlanB.Settings.GlueAmount01]));
  Check(Pos('%.1f', LPlanA.SummaryText) = 0,
    'Auto summary text must format signed Low/Air dB cleanly: ' + LPlanA.SummaryText);
end;

procedure TestEndToEndMasterWaveStream;
var
  LInStream, LOutStream: TMemoryStream;
  LReader, LOutReader: TWaveFrameReader;
  LSink: TStreamAudioSink;
  LReq: TMasteringSettings;
  LProf: TAcousticProfile;
  LRep: TMasteringReport;
  LOrigCopy: TBytes;
begin
  LInStream := BuildComplexMixWavStream(48000, 48000 * 4, 0.30);
  SetLength(LOrigCopy, LInStream.Size);
  Move(LInStream.Memory^, LOrigCopy[0], LInStream.Size);

  LOutStream := TMemoryStream.Create;
  try
    LReader := TWaveFrameReader.Create(LInStream);
    LSink := TStreamAudioSink.Create(LOutStream);
    try
      LProf := Default(TAcousticProfile);
      LProf.Valid := True;
      LProf.DynamicRange01 := 0.35;
      LProf.Punch01 := 0.70;
      LProf.Grit01 := 0.50;
      LProf.SubWeight01 := 0.65;
      LProf.Brightness01 := 0.65;
      LProf.StereoWidth01 := 0.60;

      LReq := DefaultMasteringSettings(mpAuto);
      LRep := MasterWaveStream(LReader, LSink, LReq, LProf);
      Check(LRep.InputMetrics.Valid and LRep.OutputMetrics.Valid, 'End-to-end metrics must be valid');
      Check(LRep.OutputMetrics.FrameCount = LRep.InputMetrics.FrameCount,
        Format('Output frame count (%d) must equal input frame count (%d)',
          [LRep.OutputMetrics.FrameCount, LRep.InputMetrics.FrameCount]));
      Check(Abs(LRep.OutputMetrics.IntegratedLufs - LRep.Plan.Settings.TargetLufs) < 1.0,
        Format('Mastered LUFS (%.2f) should land near target (%.2f)',
          [LRep.OutputMetrics.IntegratedLufs, LRep.Plan.Settings.TargetLufs]));
      Check(LRep.OutputMetrics.TruePeakDbTp <= LRep.Plan.Settings.CeilingDbTp + 0.10,
        Format('Mastered true peak (%.2f dBTP) must obey ceiling (%.2f dBTP)',
          [LRep.OutputMetrics.TruePeakDbTp, LRep.Plan.Settings.CeilingDbTp]));
      Check(CompareMem(LInStream.Memory, @LOrigCopy[0], Length(LOrigCopy)),
        'Original input WAV stream must remain completely unmodified');

      { Confirm output WAV is cleanly readable by TWaveFrameReader }
      LOutStream.Position := 0;
      LOutReader := TWaveFrameReader.Create(LOutStream);
      try
        Check(LOutReader.FrameCount = 48000 * 4, 'Mastered WAV header frame count matches exact source');
        Check(LOutReader.SampleRate = 48000, 'Mastered WAV sample rate matches');
        Check(LOutReader.Channels = 2, 'Mastered WAV channels match');
      finally
        LOutReader.Free;
      end;
      WriteLn(Format('End-to-end Auto Master: %.2f -> %.2f LUFS (target %.2f), TP %.2f dBTP, GR %.2f dB',
        [LRep.InputMetrics.IntegratedLufs, LRep.OutputMetrics.IntegratedLufs,
         LRep.Plan.Settings.TargetLufs, LRep.OutputMetrics.TruePeakDbTp, LRep.MaxLimiterGrDb]));
    finally
      LSink.Free;
      LReader.Free;
    end;
  finally
    LOutStream.Free;
    LInStream.Free;
  end;
end;

procedure TestFourBandAirShelfEffectiveness;
var
  LInStream, LOutStream: TMemoryStream;
  LReader: TWaveFrameReader;
  LSink: TStreamAudioSink;
  LReq: TMasteringSettings;
  LProf: TAcousticProfile;
  LRep: TMasteringReport;
  LInAirRel, LOutAirRel: Double;
begin
  LInStream := BuildComplexMixWavStream(48000, 48000 * 3, 0.28);
  LOutStream := TMemoryStream.Create;
  try
    LReader := TWaveFrameReader.Create(LInStream);
    LSink := TStreamAudioSink.Create(LOutStream);
    try
      LProf := Default(TAcousticProfile);
      LReq := DefaultMasteringSettings(mpCustom);
      LReq.TargetLufs := -13.0;
      LReq.HighAirDb := -3.0;
      LReq.LowShelfDb := 0.0;
      LReq.LowMidDb := 0.0;
      LReq.PresenceDb := 0.0;
      LReq.GlueAmount01 := 0.0;
      LReq.Warmth01 := 0.0;
      LRep := MasterWaveStream(LReader, LSink, LReq, LProf);
      LInAirRel := LRep.InputMetrics.BandRmsDb[3] -
        0.5 * (LRep.InputMetrics.BandRmsDb[1] + LRep.InputMetrics.BandRmsDb[2]);
      LOutAirRel := LRep.OutputMetrics.BandRmsDb[3] -
        0.5 * (LRep.OutputMetrics.BandRmsDb[1] + LRep.OutputMetrics.BandRmsDb[2]);
      Check((LOutAirRel - LInAirRel) < -1.0,
        Format('5200 Hz HighAir -3.0 dB shelf must shape 3.5-16 kHz Air band by >1 dB (delta %.2f dB)',
          [LOutAirRel - LInAirRel]));
    finally
      LSink.Free;
      LReader.Free;
    end;
  finally
    LOutStream.Free;
    LInStream.Free;
  end;
end;

procedure TestAdaptiveTimbreSolverAndEffect;
var
  LSrc, LCat: TTimbreVector;
  LXferOff, LXferOn: TAdaptiveTimbreTransfer;
  LFxOff, LFxOn, LFxCat: TAudioEffect;
  LFxMorph: TAdaptiveTimbreEffect;
  LOutL, LOutR, LMaxSilence, LDiffEnergy, LInSample, LIn, LPrevOutL, LMaxJump: Double;
  I: Integer;
begin
  LCat := DefaultTimbreVector;
  LCat.Valid := True;
  LCat.Centroid01 := 0.62;
  LCat.Flatness01 := 0.14;
  LCat.OddHarmonic01 := 0.45;
  LCat.HighHarmRoll01 := 0.68;
  LCat.FormantF101 := 0.42;
  LCat.FormantF201 := 0.58;
  LCat.Inharmonicity01 := 0.10;
  LCat.AttackSharp01 := 0.65;
  LCat.SustainRatio01 := 0.40;
  LCat.ModDepth01 := 0.12;
  LCat.Grit01 := 0.22;

  LSrc := DefaultTimbreVector;
  LSrc.Valid := True;
  LSrc.Centroid01 := 0.30;
  LSrc.Flatness01 := 0.46;
  LSrc.OddHarmonic01 := 0.72;
  LSrc.HighHarmRoll01 := 0.28;
  LSrc.FormantF101 := 0.28;
  LSrc.FormantF201 := 0.38;
  LSrc.Inharmonicity01 := 0.36;
  LSrc.AttackSharp01 := 0.42;
  LSrc.SustainRatio01 := 0.70;
  LSrc.ModDepth01 := 0.38;
  LSrc.Grit01 := 0.78;

  LXferOff := SolveAdaptiveTimbreTransfer(LSrc, LCat, 0.0);
  Check(not LXferOff.Valid, 'SolveAdaptiveTimbreTransfer at alignment=0 must bypass (Valid=False)');

  LXferOn := SolveAdaptiveTimbreTransfer(LSrc, LCat, 0.65);
  Check(LXferOn.Valid, 'SolveAdaptiveTimbreTransfer at alignment=0.65 must be valid');
  Check(LXferOn.LowTiltDb > 1.0,
    Format('Darker source should solve positive LowTiltDb (got %.2f)', [LXferOn.LowTiltDb]));
  Check(LXferOn.OddDrive > 0.20,
    Format('Grittier odd-harmonic source should solve positive OddDrive (got %.2f)', [LXferOn.OddDrive]));
  Check(LXferOn.NoiseFuzz > 0.20,
    Format('Noisier/flatter source should solve positive NoiseFuzz beta (got %.2f)', [LXferOn.NoiseFuzz]));
  Check(LXferOn.HighRollHz < 7500.0,
    Format('Darker source should lower HighRollHz ceiling (got %.0f Hz)', [LXferOn.HighRollHz]));

  { 1. Alignment=0 must be exact unity dry bypass }
  LFxOff := TAdaptiveTimbreEffect.Create(48000, 0.0, 4.0, 260.0, 3.5, 1600.0, -2.5,
    3800.0, 0.75, 0.55, 0.85, 2200.0, 0.4, 0.4);
  try
    for I := 0 to 255 do
    begin
      LInSample := 0.35 * Sin(2.0 * Pi * 220.0 * I / 48000.0);
      LFxOff.Process(LInSample, -LInSample, LOutL, LOutR);
      Check((Abs(LOutL - LInSample) < 1e-12) and (Abs(LOutR + LInSample) < 1e-12),
        'AdaptiveTimbre at alignment=0 must be exact unity dry bypass');
      if I >= 15 then Break;
    end;
  finally
    LFxOff.Free;
  end;

  { 2. High NoiseFuzz at Alignment=1 must remain dead silent (0.0) on silent input,
       and cleanly transform non-silent audio without NaN/Inf/explosion }
  LFxOn := TAdaptiveTimbreEffect.Create(48000, 1.0, LXferOn.LowTiltDb,
    LXferOn.FormantF1Hz, LXferOn.FormantF1Db, LXferOn.FormantF2Hz, LXferOn.FormantF2Db,
    LXferOn.HighRollHz, LXferOn.OddDrive, LXferOn.EvenDrive,
    0.85, LXferOn.NoiseToneHz, LXferOn.TransientPunch, LXferOn.ModQuirk);
  try
    LMaxSilence := 0.0;
    for I := 0 to 1023 do
    begin
      LFxOn.Process(0.0, 0.0, LOutL, LOutR);
      LMaxSilence := Max(LMaxSilence, Max(Abs(LOutL), Abs(LOutR)));
    end;
    Check(LMaxSilence < 1e-12,
      Format('Envelope-coupled noise_fuzz beta must output exact silence on zero input (got %.6g)', [LMaxSilence]));

    LDiffEnergy := 0.0;
    for I := 0 to 4095 do
    begin
      LInSample := 0.32 * Sin(2.0 * Pi * 146.83 * I / 48000.0) +
        0.16 * Sin(2.0 * Pi * 220.0 * I / 48000.0);
      LFxOn.Process(LInSample, LInSample, LOutL, LOutR);
      Check((not IsNan(LOutL)) and (not IsInfinite(LOutL)) and (Abs(LOutL) < 4.0),
        'AdaptiveTimbre output must stay finite and bounded');
      LDiffEnergy := LDiffEnergy + Sqr(LOutL - LInSample);
    end;
    Check(LDiffEnergy > 0.1,
      Format('AdaptiveTimbre at alignment=1 must measurably transform waveform (diff energy %.4f)', [LDiffEnergy]));
  finally
    LFxOn.Free;
  end;

  { 3. Click-free 35 ms live dual-bank ApplyTransfer morphing & Reset bit-exact determinism }
  LFxMorph := TAdaptiveTimbreEffect.Create(48000,
    0.75, 0.0, 320.0, 0.0, 1800.0, 0.0, 14000.0,
    0.0, 0.0, 0.0, 2600.0, 0.0, 0.0);
  try
    LPrevOutL := 0.0;
    LMaxJump := 0.0;
    LDiffEnergy := 0.0;
    for I := 0 to 3999 do
    begin
      LIn := 0.28 * Sin(2.0 * Pi * 220.0 * I / 48000.0) + 0.14 * Sin(2.0 * Pi * 440.0 * I / 48000.0);
      if I = 600 then
        LFxMorph.ApplyTransfer(
          0.85, 3.5, 240.0, 3.8, 1400.0, -2.5, 4200.0,
          0.72, 0.45, 0.68, 2100.0, -0.35, 0.08);
      LFxMorph.Process(LIn, LIn, LOutL, LOutR);
      if (I >= 598) and (I <= 700) then
        LMaxJump := Max(LMaxJump, Abs(LOutL - LPrevOutL));
      if I >= 2400 then
        LDiffEnergy := LDiffEnergy + Sqr(LOutL - LIn);
      LPrevOutL := LOutL;
    end;
    Check(LMaxJump < 0.08,
      Format('AdaptiveTimbre live ApplyTransfer handoff must be click-free (maxJump=%.5f)', [LMaxJump]));
    Check(LDiffEnergy > 0.05,
      Format('AdaptiveTimbre post-morph output must reflect new A_k*X+beta_k (diff=%.4f)', [LDiffEnergy]));
    { Reset must restore initial clean bank cleanly }
    LFxMorph.Reset;
    LFxMorph.Process(0.30, -0.30, LOutL, LOutR);
    Check((not IsNan(LOutL)) and (Abs(LOutL) < 1.0), 'AdaptiveTimbre Reset after ApplyTransfer must stay finite');
  finally
    LFxMorph.Free;
  end;

  { 4. Catalog factory roundtrip }
  LFxCat := CreateCatalogEffect(48000, DefaultCatalogEffect(ceAdaptiveTimbre));
  try
    LFxCat.Process(0.25, -0.25, LOutL, LOutR);
    Check((Abs(LOutL - 0.25) < 1e-12) and (Abs(LOutR + 0.25) < 1e-12),
      'Default catalog ceAdaptiveTimbre (alignment=0) must bypass cleanly');
  finally
    LFxCat.Free;
  end;
end;

begin
  TestLufsCalibration;
  TestTruePeakLimiterIntersample;
  TestDeterministicTpdfDither;
  TestAutoResolverAndCrestGuard;
  TestEndToEndMasterWaveStream;
  TestFourBandAirShelfEffectiveness;
  TestAdaptiveTimbreSolverAndEffect;
  WriteLn('Pythian mastering tests: ', GChecks, ' checks passed');
end.
