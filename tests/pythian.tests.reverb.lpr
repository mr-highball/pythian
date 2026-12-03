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

program pythian_tests_reverb;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.effects,
  pythian.reverb;

type
  TReferenceSignal = array[0..2047] of Double;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
  begin
    raise Exception.Create(AMessage);
  end;
end;

function Past(const AValues: TReferenceSignal; const AFrame: Integer): Double;
begin
  if AFrame < 0 then
  begin
    Result := 0;
  end
  else
  begin
    Result := AValues[AFrame];
  end;
end;

procedure ReferenceCheck;
var
  LSettings: TReverbSettings;
  LEffect: TReverbEffect;
  LInput: array[0..1] of TReferenceSignal;
  LComb: array[0..1, 0..3] of TReferenceSignal;
  LStages: array[0..1, 0..2] of TReferenceSignal;
  LFeedback: Double;
  LExpected: Double;
  LOutput: array[0..1] of Double;
  LError: Double;
  LChannel: Integer;
  LIndex: Integer;
  LFrame: Integer;
  LDelay: Integer;
begin
  FillChar(LInput, SizeOf(LInput), 0);
  FillChar(LComb, SizeOf(LComb), 0);
  FillChar(LStages, SizeOf(LStages), 0);
  LSettings := DefaultReverbSettings(1000);
  LSettings.DecaySeconds := 0.25;
  LSettings.Damping := 0.43;
  LSettings.Diffusion := -0.61;
  LSettings.Width := 0.37;
  LSettings.DryGain := 0.4;
  LSettings.WetGain := 0.7;
  for LFrame := 0 to 250 do
  begin
    LInput[0, LFrame] := 0.3 * Sin(LFrame * 0.13);
    LInput[1, LFrame] := 0.2 * Cos(LFrame * 0.37);
  end;
  LEffect := TReverbEffect.Create(1000, LSettings);
  try
    LError := 0;
    for LFrame := 0 to 2047 do
    begin
      for LChannel := 0 to 1 do
      begin
        for LIndex := 0 to 3 do
        begin
          LDelay := LSettings.CombFrames[LChannel, LIndex];
          LFeedback := Exp(-3 * Ln(10) * LDelay / (1000 * LSettings.DecaySeconds));
          { Independent transfer-function recurrence: no circular delay or
            separately stored damping state from the implementation. }
          LComb[LChannel, LIndex, LFrame] :=
            LSettings.Damping * Past(LComb[LChannel, LIndex], LFrame - 1) +
            Past(LInput[LChannel], LFrame - LDelay) -
            LSettings.Damping * Past(LInput[LChannel], LFrame - LDelay - 1) +
            LFeedback * (1 - LSettings.Damping) *
              Past(LComb[LChannel, LIndex], LFrame - LDelay);
          LStages[LChannel, 0, LFrame] := LStages[LChannel, 0, LFrame] +
            LComb[LChannel, LIndex, LFrame] / 4;
        end;
        for LIndex := 0 to 1 do
        begin
          LDelay := LSettings.DiffuserFrames[LChannel, LIndex];
          LStages[LChannel, LIndex + 1, LFrame] :=
            -LSettings.Diffusion * LStages[LChannel, LIndex, LFrame] +
            Past(LStages[LChannel, LIndex], LFrame - LDelay) +
            LSettings.Diffusion * Past(LStages[LChannel, LIndex + 1], LFrame - LDelay);
        end;
      end;
      LEffect.Process(LInput[0, LFrame], LInput[1, LFrame], LOutput[0], LOutput[1]);
      for LChannel := 0 to 1 do
      begin
        LExpected := LSettings.DryGain * LInput[LChannel, LFrame] +
          LSettings.WetGain * ((1 + LSettings.Width) / 2 * LStages[LChannel, 2, LFrame] +
          (1 - LSettings.Width) / 2 * LStages[1 - LChannel, 2, LFrame]);
        LError := Max(LError, Abs(LExpected - LOutput[LChannel]));
      end;
    end;
    Check(LError < 1e-12, 'Independent transfer-function recurrence');
    WriteLn('Full stereo recurrence maximum error: ', LError);
  finally
    LEffect.Free;
  end;
end;

procedure ImpulseCheck;
var
  LSettings: TReverbSettings;
  LEffect: TReverbEffect;
  LFrame: Integer;
  LChannel: Integer;
  LIndex: Integer;
  LLeft: Double;
  LRight: Double;
  LExpected: Double;
begin
  LSettings := DefaultReverbSettings(1000);
  for LChannel := 0 to 1 do
  begin
    for LIndex := 0 to 3 do
    begin
      LSettings.CombFrames[LChannel, LIndex] := 10;
    end;
    LSettings.DiffuserFrames[LChannel, 0] := 3;
    LSettings.DiffuserFrames[LChannel, 1] := 2;
  end;
  LSettings.DecaySeconds := 0.1;
  LSettings.Damping := 0;
  LSettings.Diffusion := 0;
  LSettings.DryGain := 0;
  LSettings.WetGain := 1;
  LEffect := TReverbEffect.Create(1000, LSettings);
  try
    for LFrame := 0 to 125 do
    begin
      LLeft := 0;
      if LFrame = 0 then
      begin
        LLeft := 1;
      end;
      LEffect.Process(LLeft, 0, LLeft, LRight);
      LExpected := 0;
      if (LFrame >= 15) and ((LFrame - 15) mod 10 = 0) then
      begin
        LExpected := Power(10, -3 * ((LFrame - 15) / 100));
      end;
      Check(Abs(LLeft - LExpected) < 1e-13, 'Analytic echo timing and decay');
      Check(LRight = 0, 'Full-width channels have independent excitation');
      if LFrame = 115 then
      begin
        Check(Abs(LLeft - 0.001) < 1e-13, 'Comb decays 60 dB in declared 100 ms');
      end;
    end;
    LEffect.Reset;
    for LFrame := 0 to 125 do
    begin
      LEffect.Process(0, 0, LLeft, LRight);
      Check((LLeft = 0) and (LRight = 0), 'Reset clears every delayed tail');
    end;
  finally
    LEffect.Free;
  end;
end;

procedure FailureCheck;
var
  LSettings: TReverbSettings;
  LEffect: TReverbEffect;
  LReference: TReverbEffect;
  LLeft: Double;
  LRight: Double;
  LRefLeft: Double;
  LRefRight: Double;
  LRejected: Boolean;
  LIndex: Integer;
begin
  LSettings := DefaultReverbSettings(1000);
  LSettings.DryGain := 16;
  LEffect := TReverbEffect.Create(1000, LSettings);
  LReference := TReverbEffect.Create(1000, LSettings);
  try
    LSettings.CombFrames[0, 0] := 0;
    LSettings.WetGain := 0;
    LLeft := 12;
    LRight := 34;
    LRejected := False;
    try
      LEffect.Process(0.1, 1e100, LLeft, LRight);
    except
      on EAudio do
      begin
        LRejected := True;
      end;
    end;
    Check(LRejected and (LLeft = 12) and (LRight = 34), 'Late right failure preserves outputs');
    for LIndex := 0 to 500 do
    begin
      LEffect.Process(0.1 * Sin(LIndex), -0.2 * Cos(LIndex), LLeft, LRight);
      LReference.Process(0.1 * Sin(LIndex), -0.2 * Cos(LIndex), LRefLeft, LRefRight);
      Check((LLeft = LRefLeft) and (LRight = LRefRight),
        'Failure preserves both histories; settings are copied');
    end;
  finally
    LReference.Free;
    LEffect.Free;
  end;
  LRejected := False;
  try
    LEffect := TReverbEffect.Create(1000, LSettings);
    LEffect.Free;
  except
    on EAudio do
    begin
      LRejected := True;
    end;
  end;
  Check(LRejected, 'Invalid delay rejects before use');
end;

function NewChain(const ASettings: TReverbSettings): TEffectChain;
var
  LEffect: TReverbEffect;
begin
  Result := TEffectChain.Create(1000);
  try
    LEffect := TReverbEffect.Create(1000, ASettings);
    try
      Result.Add(LEffect);
    except
      LEffect.Free;
      raise;
    end;
  except
    Result.Free;
    raise;
  end;
end;

procedure PartitionCheck;
var
  LSettings: TReverbSettings;
  LSamples: TAudioSamples;
  LWhole: TAudioClip;
  LFirst: TAudioClip;
  LSecond: TAudioClip;
  LExpected: TAudioClip;
  LPartA: TAudioClip;
  LPartB: TAudioClip;
  LChainA: TEffectChain;
  LChainB: TEffectChain;
  LIndex: Integer;
  LChannel: Integer;
begin
  LWhole := nil;
  LFirst := nil;
  LSecond := nil;
  LExpected := nil;
  LPartA := nil;
  LPartB := nil;
  LChainA := nil;
  LChainB := nil;
  try
    SetLength(LSamples, 201 * 2);
    for LIndex := 0 to High(LSamples) do
    begin
      LSamples[LIndex] := 0.1 * Sin(LIndex * 0.7);
    end;
    LWhole := TAudioClip.Create(1000, 2, LSamples);
    LFirst := TAudioClip.Create(1000, 2, Copy(LSamples, 0, 74));
    LSecond := TAudioClip.Create(1000, 2, Copy(LSamples, 74, Length(LSamples) - 74));
    LSettings := DefaultReverbSettings(1000);
    LSettings.Width := 0;
    LSettings.DryGain := 0;
    LChainA := NewChain(LSettings);
    LChainB := NewChain(LSettings);
    LExpected := RenderEffectClip(LWhole, LChainA, 150);
    LPartA := RenderEffectClip(LFirst, LChainB);
    LPartB := RenderEffectClip(LSecond, LChainB, 150);
    for LIndex := 0 to LExpected.FrameCount - 1 do
    begin
      Check(LExpected.SampleAt(LIndex, 0) = LExpected.SampleAt(LIndex, 1),
        'Zero width produces equal wet channels');
      for LChannel := 0 to 1 do
      begin
        if LIndex < 37 then
        begin
          Check(LExpected.SampleAt(LIndex, LChannel) = LPartA.SampleAt(LIndex, LChannel),
            'First partition parity');
        end
        else
        begin
          Check(LExpected.SampleAt(LIndex, LChannel) = LPartB.SampleAt(LIndex - 37, LChannel),
            'Second partition and tail parity');
        end;
      end;
    end;
  finally
    LChainB.Free;
    LChainA.Free;
    LPartB.Free;
    LPartA.Free;
    LExpected.Free;
    LSecond.Free;
    LFirst.Free;
    LWhole.Free;
  end;
end;

function GcdInt(A, B: Integer): Integer;
var
  LTmp: Integer;
begin
  A := Abs(A);
  B := Abs(B);
  while B <> 0 do
  begin
    LTmp := A mod B;
    A := B;
    B := LTmp;
  end;
  Result := A;
end;

procedure FdnCoprimeCheck(const ASampleRate: Integer);
var
  LSettings: TFdnReverbSettings;
  I, J: Integer;
begin
  LSettings := DefaultFdnReverbSettings(ASampleRate);
  for I := 0 to FdnReverbLineCount - 1 do
  begin
    Check(LSettings.LineFrames[I] >= 2, 'FDN tank line delay must be >= 2');
    for J := I + 1 to FdnReverbLineCount - 1 do
    begin
      Check(LSettings.LineFrames[I] < LSettings.LineFrames[J],
        'FDN tank delays strictly increase');
      Check(GcdInt(LSettings.LineFrames[I], LSettings.LineFrames[J]) = 1,
        'FDN tank delays must be pairwise coprime');
    end;
  end;
  for I := 0 to FdnEarlyTapCount - 1 do
  begin
    Check(LSettings.EarlyTapFrames[I] >= 2, 'FDN early tap delay must be >= 2');
    for J := I + 1 to FdnEarlyTapCount - 1 do
    begin
      Check(LSettings.EarlyTapFrames[I] < LSettings.EarlyTapFrames[J],
        'FDN early tap delays strictly increase');
      Check(GcdInt(LSettings.EarlyTapFrames[I], LSettings.EarlyTapFrames[J]) = 1,
        'FDN early tap delays must be pairwise coprime');
    end;
  end;
end;

procedure FdnStabilityStereoDecayCheck(const ASampleRate: Integer);
var
  LSettings: TFdnReverbSettings;
  LEffect: TFdnReverbEffect;
  LTotalFrames: Integer;
  LEarlyStart, LEarlyEnd, LLateStart, LLateEnd: Integer;
  LFrame: Integer;
  LIn, LL, LR: Double;
  LSumLL, LSumRR, LSumLR, LDiffSum: Double;
  LEarlyEnergy, LLateEnergy: Double;
  LEarlyRms, LLateRms, LCorr, LPeak: Double;
begin
  LSettings := DefaultFdnReverbSettings(ASampleRate);
  LSettings.DecaySeconds := 1.0;
  LSettings.Damping := 0.25;
  LSettings.Diffusion := 0.65;
  LSettings.DryGain := 0.0;
  LSettings.WetGain := 1.0;
  LSettings.Width := 1.0;

  LEffect := TFdnReverbEffect.Create(ASampleRate, LSettings);
  try
    Check(LEffect.FrameCost = 48, 'FDN reverb FrameCost must be 48');
    LTotalFrames := Max(48000, Round(ASampleRate * 1.3));
    LEarlyStart := Round(ASampleRate * 0.03);
    LEarlyEnd := Round(ASampleRate * 0.20);
    LLateStart := Round(ASampleRate * 0.95);
    LLateEnd := Round(ASampleRate * 1.15);

    LSumLL := 0;
    LSumRR := 0;
    LSumLR := 0;
    LDiffSum := 0;
    LEarlyEnergy := 0;
    LLateEnergy := 0;
    LPeak := 0;
    for LFrame := 0 to LTotalFrames - 1 do
    begin
      if LFrame = 0 then
        LIn := 1.0
      else
        LIn := 0.0;
      LEffect.Process(LIn, LIn, LL, LR);
      Check((not IsNan(LL)) and (not IsInfinite(LL)) and
            (not IsNan(LR)) and (not IsInfinite(LR)),
        'FDN impulse output must be finite');
      LPeak := Max(LPeak, Max(Abs(LL), Abs(LR)));
      Check(LPeak < 4.0, 'FDN impulse peak remains bounded');
      if LFrame < Round(ASampleRate * 0.8) then
      begin
        LSumLL := LSumLL + LL * LL;
        LSumRR := LSumRR + LR * LR;
        LSumLR := LSumLR + LL * LR;
        LDiffSum := LDiffSum + Abs(LL - LR);
      end;
      if (LFrame >= LEarlyStart) and (LFrame < LEarlyEnd) then
        LEarlyEnergy := LEarlyEnergy + 0.5 * (LL * LL + LR * LR);
      if (LFrame >= LLateStart) and (LFrame < LLateEnd) then
        LLateEnergy := LLateEnergy + 0.5 * (LL * LL + LR * LR);
    end;
    Check((LSumLL > 0.05) and (LSumRR > 0.05), 'FDN mono impulse produces wet stereo energy');
    Check(LDiffSum > 0.1, 'FDN mono impulse yields distinct L and R channels');
    LCorr := LSumLR / Sqrt(LSumLL * LSumRR);
    Check(Abs(LCorr) < 0.45, 'FDN wet stereo correlation is decorrelated on mono impulse');
    LEarlyRms := Sqrt(LEarlyEnergy / Max(1, LEarlyEnd - LEarlyStart));
    LLateRms := Sqrt(LLateEnergy / Max(1, LLateEnd - LLateStart));
    Check(LEarlyRms > 0.001, 'FDN early tail has measurable energy');
    Check(LLateRms < LEarlyRms * 0.08, 'FDN tail decays cleanly per DecaySeconds');

    { Reset zeroes all delay lines and filter states completely }
    LEffect.Reset;
    for LFrame := 0 to 1999 do
    begin
      LEffect.Process(0.0, 0.0, LL, LR);
      Check((LL = 0.0) and (LR = 0.0), 'FDN Reset zeroes delayed tail');
    end;

    { Continuous stereo excitation stability over 48,000 frames }
    LPeak := 0;
    for LFrame := 0 to 47999 do
    begin
      LEffect.Process(0.25 * Sin(LFrame * 0.11), 0.25 * Cos(LFrame * 0.19), LL, LR);
      Check((not IsNan(LL)) and (not IsInfinite(LL)) and
            (not IsNan(LR)) and (not IsInfinite(LR)),
        'FDN continuous output finite');
      LPeak := Max(LPeak, Max(Abs(LL), Abs(LR)));
    end;
    Check(LPeak < 6.0, 'FDN continuous excitation stays bounded over 48000 frames');

    WriteLn('FDN @', ASampleRate, 'Hz: wet_corr=', LCorr:0:4,
      ' early_rms=', LEarlyRms:0:5, ' late_rms=', LLateRms:0:6,
      ' decay_db=', 20.0 * Log10(Max(1e-12, LLateRms / LEarlyRms)):0:2,
      ' cont_peak=', LPeak:0:4);
  finally
    LEffect.Free;
  end;

  { Zero width collapses asymmetric stereo wet output to identical L/R }
  LSettings.Width := 0.0;
  LEffect := TFdnReverbEffect.Create(ASampleRate, LSettings);
  try
    for LFrame := 0 to 511 do
    begin
      LEffect.Process(0.3 * Sin(LFrame * 0.23), -0.1 * Cos(LFrame * 0.41), LL, LR);
      Check(LL = LR, 'FDN zero width yields equal wet channels');
    end;
  finally
    LEffect.Free;
  end;
end;

procedure FdnLowCutCheck(const ASampleRate: Integer);
var
  LSettings: TFdnReverbSettings;
  LEffect: TFdnReverbEffect;
  LBurstFrames, LTailFrames, LFrame: Integer;
  LMidHz, LSig, LL, LR: Double;
  LLowEnergy, LMidEnergy, LAttenDb: Double;
begin
  LSettings := DefaultFdnReverbSettings(ASampleRate);
  LSettings.DecaySeconds := 1.2;
  LSettings.Damping := 0.15;
  LSettings.LowCutHz := 160.0;
  LSettings.DryGain := 0.0;
  LSettings.WetGain := 1.0;

  LBurstFrames := Round(ASampleRate * 0.25);
  LTailFrames := Round(ASampleRate * 0.50);
  if ASampleRate >= 4000 then
    LMidHz := 1000.0
  else
    LMidHz := 250.0;

  LEffect := TFdnReverbEffect.Create(ASampleRate, LSettings);
  try
    LLowEnergy := 0;
    for LFrame := 0 to LBurstFrames + LTailFrames - 1 do
    begin
      if LFrame < LBurstFrames then
        LSig := 0.5 * Sin(2.0 * Pi * 50.0 * LFrame / ASampleRate)
      else
        LSig := 0.0;
      LEffect.Process(LSig, LSig, LL, LR);
      if LFrame >= LBurstFrames then
        LLowEnergy := LLowEnergy + 0.5 * (LL * LL + LR * LR);
    end;

    LEffect.Reset;
    LMidEnergy := 0;
    for LFrame := 0 to LBurstFrames + LTailFrames - 1 do
    begin
      if LFrame < LBurstFrames then
        LSig := 0.5 * Sin(2.0 * Pi * LMidHz * LFrame / ASampleRate)
      else
        LSig := 0.0;
      LEffect.Process(LSig, LSig, LL, LR);
      if LFrame >= LBurstFrames then
        LMidEnergy := LMidEnergy + 0.5 * (LL * LL + LR * LR);
    end;

    Check(LMidEnergy > 0.01, 'FDN midrange tail has substantial energy');
    LAttenDb := 10.0 * Log10(Max(1e-18, LLowEnergy / LMidEnergy));
    WriteLn('FDN low-cut @', ASampleRate, 'Hz (50Hz vs ', Round(LMidHz), 'Hz): ',
      LAttenDb:0:2, ' dB');
    if ASampleRate >= 4000 then
      Check(LAttenDb < -15.0, 'FDN 160Hz low-cut strongly attenuates 50Hz rumble relative to 1kHz')
    else
      Check(LAttenDb < -9.0, 'FDN 160Hz low-cut attenuates 50Hz rumble relative to 250Hz');
  finally
    LEffect.Free;
  end;
end;

procedure FdnFailureAndPartitionCheck;
var
  LSettings: TFdnReverbSettings;
  LEffect: TFdnReverbEffect;
  LReference: TFdnReverbEffect;
  LLeft, LRight, LRefLeft, LRefRight: Double;
  LRejected: Boolean;
  LIndex, LChannel: Integer;
  LSamples: TAudioSamples;
  LWhole, LFirst, LSecond, LExpected, LPartA, LPartB: TAudioClip;
  LChainA, LChainB: TEffectChain;
begin
  { Atomic failure check: rejected late right overflow preserves history & outputs }
  LSettings := DefaultFdnReverbSettings(24000);
  LSettings.DryGain := 16.0;
  LEffect := TFdnReverbEffect.Create(24000, LSettings);
  LReference := TFdnReverbEffect.Create(24000, LSettings);
  try
    LSettings.LineFrames[0] := 0;
    LSettings.WetGain := 0.0;
    LLeft := 12.0;
    LRight := 34.0;
    LRejected := False;
    try
      LEffect.Process(0.1, 1e100, LLeft, LRight);
    except
      on EAudio do
      begin
        LRejected := True;
      end;
    end;
    Check(LRejected and (LLeft = 12.0) and (LRight = 34.0),
      'FDN late right failure preserves outputs');
    LRejected := False;
    try
      LEffect.Process(0.1, NaN, LLeft, LRight);
    except
      on EAudio do
      begin
        LRejected := True;
      end;
    end;
    Check(LRejected and (LLeft = 12.0) and (LRight = 34.0),
      'FDN NaN failure preserves outputs');
    for LIndex := 0 to 1000 do
    begin
      LEffect.Process(0.1 * Sin(LIndex * 0.13), -0.2 * Cos(LIndex * 0.29), LLeft, LRight);
      LReference.Process(0.1 * Sin(LIndex * 0.13), -0.2 * Cos(LIndex * 0.29), LRefLeft, LRefRight);
      Check((LLeft = LRefLeft) and (LRight = LRefRight),
        'FDN failure preserves all histories and settings are copied');
    end;
  finally
    LReference.Free;
    LEffect.Free;
  end;

  { Invalid settings rejected on Create }
  LRejected := False;
  try
    LEffect := TFdnReverbEffect.Create(24000, LSettings);
    LEffect.Free;
  except
    on EAudio do
    begin
      LRejected := True;
    end;
  end;
  Check(LRejected, 'FDN invalid tank delay rejects before use');

  { Partition parity through TEffectChain across clip boundaries }
  LWhole := nil;
  LFirst := nil;
  LSecond := nil;
  LExpected := nil;
  LPartA := nil;
  LPartB := nil;
  LChainA := nil;
  LChainB := nil;
  try
    SetLength(LSamples, 400 * 2);
    for LIndex := 0 to High(LSamples) do
      LSamples[LIndex] := 0.15 * Sin(LIndex * 0.31);
    LWhole := TAudioClip.Create(24000, 2, LSamples);
    LFirst := TAudioClip.Create(24000, 2, Copy(LSamples, 0, 150));
    LSecond := TAudioClip.Create(24000, 2, Copy(LSamples, 150, Length(LSamples) - 150));
    LSettings := DefaultFdnReverbSettings(24000);
    LChainA := TEffectChain.Create(24000);
    LChainA.Add(TFdnReverbEffect.Create(24000, LSettings));
    LChainB := TEffectChain.Create(24000);
    LChainB.Add(TFdnReverbEffect.Create(24000, LSettings));
    LExpected := RenderEffectClip(LWhole, LChainA, 300);
    LPartA := RenderEffectClip(LFirst, LChainB);
    LPartB := RenderEffectClip(LSecond, LChainB, 300);
    for LIndex := 0 to LExpected.FrameCount - 1 do
    begin
      for LChannel := 0 to 1 do
      begin
        if LIndex < 75 then
          Check(LExpected.SampleAt(LIndex, LChannel) = LPartA.SampleAt(LIndex, LChannel),
            'FDN first partition parity')
        else
          Check(LExpected.SampleAt(LIndex, LChannel) = LPartB.SampleAt(LIndex - 75, LChannel),
            'FDN second partition and tail parity');
      end;
    end;
  finally
    LChainB.Free;
    LChainA.Free;
    LPartB.Free;
    LPartA.Free;
    LExpected.Free;
    LSecond.Free;
    LFirst.Free;
    LWhole.Free;
  end;
end;

begin
  try
    ReferenceCheck;
    ImpulseCheck;
    FailureCheck;
    PartitionCheck;
    WriteLn('Reverb analytic decay, stereo, failure, reset and partition checks pass');
    FdnCoprimeCheck(1000);
    FdnCoprimeCheck(24000);
    FdnCoprimeCheck(48000);
    FdnStabilityStereoDecayCheck(1000);
    FdnStabilityStereoDecayCheck(24000);
    FdnStabilityStereoDecayCheck(48000);
    FdnLowCutCheck(1000);
    FdnLowCutCheck(24000);
    FdnLowCutCheck(48000);
    FdnFailureAndPartitionCheck;
    WriteLn('FDN reverb coprime, stability, stereo decorrelation, decay, low-cut, failure and partition checks pass');
  except
    on LException: Exception do
    begin
      WriteLn(StdErr, LException.ClassName, ': ', LException.Message);
      Halt(1);
    end;
  end;
end.
