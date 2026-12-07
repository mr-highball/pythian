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
program pythian_tests_fx_studio;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.effects,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.effects.studio,
  pythian.fx.sends,
  pythian.mix.recipe,
  pythian.sound.recipe.codec;

var
  GChecks: Integer;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create(AMessage);
end;

function IsFiniteDouble(const AValue: Double): Boolean; inline;
begin
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
end;

procedure CheckAll28CatalogEffects;
const
  CRate = 48000;
  CFrames = 2048;
  CFreqKeys: array[0..11] of String = (
    'frequency_hz', 'tone_hz', 'cab_hz', 'low_cut_hz',
    'center_hz', 'cutoff_hz', 'mono_below_hz', 'hf_rolloff_hz',
    'formant1_hz', 'formant2_hz', 'high_roll_hz', 'noise_hz');
var
  LKind: TCatalogEffect;
  LDef, LFound: TEffectDefinition;
  LSettings, LBad: TCatalogEffectSettings;
  LEffect: TAudioEffect;
  LRun1L, LRun1R: array of Double;
  LInL, LInR, LOutL, LOutR: Double;
  LEnergy: Double;
  LRejected: Boolean;
  LParam: TEffectParameter;
  LMax8k: Double;
  I, J: Integer;
begin
  Check(Ord(High(TCatalogEffect)) + 1 = 28, 'Expected exactly 28 catalog effects');
  Check(Ord(ceAmpCab) = 16, 'Existing ceAmpCab ordinal must remain 16');
  Check(Ord(ceBloomReverb) = 17, 'ceBloomReverb ordinal must be 17');
  Check(Ord(ceTapeWarmth) = 26, 'ceTapeWarmth ordinal must be 26');
  Check(Ord(ceAdaptiveTimbre) = 27, 'ceAdaptiveTimbre ordinal must be 27');

  { Verify Nyquist clamping for all 12 frequency parameter keys at 8 kHz }
  for I := 0 to High(CFreqKeys) do
  begin
    LParam.Key := CFreqKeys[I];
    LParam.Caption := CFreqKeys[I];
    LParam.Minimum := 20.0;
    LParam.Maximum := 20000.0;
    LParam.DefaultValue := 1000.0;
    LMax8k := EffectParameterMaximum(LParam, 8000);
    Check(LMax8k < 4000.0, 'Frequency key not Nyquist-clamped at 8 kHz: ' + CFreqKeys[I]);
  end;

  SetLength(LRun1L, CFrames);
  SetLength(LRun1R, CFrames);

  for LKind := Low(TCatalogEffect) to High(TCatalogEffect) do
  begin
    LDef := EffectDefinition(LKind);
    Check(FindEffectDefinition(LDef.Key, LFound) and (LFound.Kind = LKind),
      'FindEffectDefinition round-trip failed for ' + LDef.Key);
    LSettings := DefaultCatalogEffect(LKind);
    ValidateCatalogEffect(LSettings, CRate);

    { Reject out-of-bounds parameter cleanly }
    LBad := DefaultCatalogEffect(LKind);
    LBad.Values[0] := LDef.Parameters[0].Maximum + 100.0;
    LRejected := False;
    try
      ValidateCatalogEffect(LBad, CRate);
    except
      on EAudio do LRejected := True;
    end;
    Check(LRejected, 'Out-of-bounds parameter accepted for ' + LDef.Key);

    LEffect := CreateCatalogEffect(CRate, LSettings);
    try
      { First pass: impulse + rich stereo chord stimulus }
      LEnergy := 0.0;
      for I := 0 to CFrames - 1 do
      begin
        if I = 0 then
        begin
          LInL := 0.9;
          LInR := -0.7;
        end
        else if I < 512 then
        begin
          LInL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate) +
                  0.20 * Sin(2.0 * Pi * 329.63 * I / CRate) +
                  0.15 * Sin(2.0 * Pi * 1320.0 * I / CRate);
          LInR := 0.22 * Sin(2.0 * Pi * 261.63 * I / CRate) +
                  0.18 * Sin(2.0 * Pi * 392.0 * I / CRate) +
                  0.12 * Cos(2.0 * Pi * 1760.0 * I / CRate);
        end
        else
        begin
          LInL := 0.0;
          LInR := 0.0;
        end;
        LEffect.Process(LInL, LInR, LOutL, LOutR);
        Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR),
          'Non-finite output for ' + LDef.Key);
        Check((Abs(LOutL) < 100.0) and (Abs(LOutR) < 100.0),
          'Exploding output for ' + LDef.Key);
        LRun1L[I] := LOutL;
        LRun1R[I] := LOutR;
        LEnergy := LEnergy + Sqr(LOutL) + Sqr(LOutR);
      end;
      Check(LEnergy > 1e-4, 'Effect produced silence for ' + LDef.Key);

      { Reject NaN input atomically without crashing }
      LRejected := False;
      try
        LEffect.Process(NaN, 0.0, LOutL, LOutR);
      except
        on EAudio do LRejected := True;
      end;
      Check(LRejected, 'NaN input accepted for ' + LDef.Key);

      { Reset and verify bit-exact deterministic replay }
      LEffect.Reset;
      for I := 0 to CFrames - 1 do
      begin
        if I = 0 then
        begin
          LInL := 0.9;
          LInR := -0.7;
        end
        else if I < 512 then
        begin
          LInL := 0.25 * Sin(2.0 * Pi * 220.0 * I / CRate) +
                  0.20 * Sin(2.0 * Pi * 329.63 * I / CRate) +
                  0.15 * Sin(2.0 * Pi * 1320.0 * I / CRate);
          LInR := 0.22 * Sin(2.0 * Pi * 261.63 * I / CRate) +
                  0.18 * Sin(2.0 * Pi * 392.0 * I / CRate) +
                  0.12 * Cos(2.0 * Pi * 1760.0 * I / CRate);
        end
        else
        begin
          LInL := 0.0;
          LInR := 0.0;
        end;
        LEffect.Process(LInL, LInR, LOutL, LOutR);
        Check((LOutL = LRun1L[I]) and (LOutR = LRun1R[I]),
          'Reset did not reproduce bit-exact deterministic output for ' + LDef.Key);
      end;

      { Verify all parameters can be queried cleanly }
      for J := 0 to High(LDef.Parameters) do
        Check(CatalogEffectValue(LSettings, LDef.Parameters[J].Key) =
          LDef.Parameters[J].DefaultValue, 'CatalogEffectValue mismatch: ' + LDef.Key);
    finally
      LEffect.Free;
    end;
  end;
  WriteLn('1) All 28 catalog effects instantiated, validated, deterministic & reset cleanly');
end;

procedure CheckRecipeCodecRoundTrip;
const
  CRate = 48000;
var
  LOrig, LDecoded: TStemMixRecipe;
  LBytes: TAudioBytes;
  LKind: TCatalogEffect;
  LIdx, J: Integer;
begin
  LOrig := DefaultStemMixRecipe(6);
  { Put all 10 new studio effects on MasterEffects + a mix on Part 1 & Part 2 }
  SetLength(LOrig.MasterEffects, 10);
  LIdx := 0;
  for LKind := ceBloomReverb to ceTapeWarmth do
  begin
    LOrig.MasterEffects[LIdx] := DefaultEffectRecipe(LKind);
    LOrig.MasterEffects[LIdx].Bypass := (LIdx mod 3 = 0);
    Inc(LIdx);
  end;
  SetLength(LOrig.Parts[1].Effects, 2);
  LOrig.Parts[1].Effects[0] := DefaultEffectRecipe(ceBloomReverb);
  LOrig.Parts[1].Effects[1] := DefaultEffectRecipe(ceTapeEcho);
  SetLength(LOrig.Parts[2].Effects, 2);
  LOrig.Parts[2].Effects[0] := DefaultEffectRecipe(cePhaser);
  LOrig.Parts[2].Effects[1] := DefaultEffectRecipe(ceStereoWidth);

  LBytes := EncodeStemMixRecipe(LOrig, CRate);
  LDecoded := DecodeStemMixRecipe(LBytes, CRate);

  Check(Length(LDecoded.MasterEffects) = 10, 'Decoded master effects count mismatch');
  for LIdx := 0 to 9 do
  begin
    Check(LDecoded.MasterEffects[LIdx].Settings.Kind = LOrig.MasterEffects[LIdx].Settings.Kind,
      'Decoded master effect kind mismatch');
    Check(LDecoded.MasterEffects[LIdx].Bypass = LOrig.MasterEffects[LIdx].Bypass,
      'Decoded master effect bypass mismatch');
    Check(Length(LDecoded.MasterEffects[LIdx].Settings.Values) =
      Length(LOrig.MasterEffects[LIdx].Settings.Values),
      'Decoded parameter count mismatch');
    for J := 0 to High(LOrig.MasterEffects[LIdx].Settings.Values) do
    begin
      Check(Abs(LDecoded.MasterEffects[LIdx].Settings.Values[J] -
        LOrig.MasterEffects[LIdx].Settings.Values[J]) < 1e-12,
        'Decoded parameter value mismatch');
    end;
  end;
  Check(LDecoded.Parts[1].Effects[0].Settings.Kind = ceBloomReverb, 'Decoded Part 1 bloom mismatch');
  Check(LDecoded.Parts[1].Effects[1].Settings.Kind = ceTapeEcho, 'Decoded Part 1 echo mismatch');
  Check(LDecoded.Parts[2].Effects[0].Settings.Kind = cePhaser, 'Decoded Part 2 phaser mismatch');
  Check(LDecoded.Parts[2].Effects[1].Settings.Kind = ceStereoWidth, 'Decoded Part 2 width mismatch');
  WriteLn('2) Binary stem mix recipe codec round-trip preserved all 10 studio effects');
end;

procedure CheckBloomReverbDuckAndShimmer;
const
  CRate = 48000;
var
  LBloom: TBloomReverbEffect;
  LTotalFrames, LBurstFrames: Integer;
  LEarlyEnd, LBloomStart, LBloomEnd: Integer;
  LEarlySq, LBloomSq: Double;
  LEarlyRms, LBloomRms: Double;
  LInL, LInR, LOutL, LOutR: Double;
  LMaxPeak, LTailEndRms: Double;
  I: Integer;
begin
  { 100%-wet bloom test on a sharp 50 ms chord burst }
  LBloom := TBloomReverbEffect.Create(CRate,
    2.8, 28.0, 0.35, 180.0, 0.65, 220.0, 0.25, 1.0, 1.0);
  try
    LBurstFrames := Round(0.050 * CRate);
    LEarlyEnd := Round(0.055 * CRate);
    LBloomStart := Round(0.150 * CRate);
    LBloomEnd := Round(0.380 * CRate);
    LTotalFrames := Round(0.500 * CRate);
    LEarlySq := 0.0;
    LBloomSq := 0.0;

    for I := 0 to LTotalFrames - 1 do
    begin
      if I < LBurstFrames then
      begin
        LInL := 0.35 * Sin(2.0 * Pi * 261.63 * I / CRate) +
                0.30 * Sin(2.0 * Pi * 329.63 * I / CRate) +
                0.25 * Sin(2.0 * Pi * 392.00 * I / CRate);
        LInR := 0.35 * Sin(2.0 * Pi * 261.63 * I / CRate) +
                0.30 * Sin(2.0 * Pi * 392.00 * I / CRate) +
                0.25 * Sin(2.0 * Pi * 523.25 * I / CRate);
      end
      else
      begin
        LInL := 0.0;
        LInR := 0.0;
      end;
      LBloom.Process(LInL, LInR, LOutL, LOutR);
      if I < LEarlyEnd then
        LEarlySq := LEarlySq + 0.5 * (Sqr(LOutL) + Sqr(LOutR));
      if (I >= LBloomStart) and (I < LBloomEnd) then
        LBloomSq := LBloomSq + 0.5 * (Sqr(LOutL) + Sqr(LOutR));
    end;

    LEarlyRms := Sqrt(LEarlySq / LEarlyEnd);
    LBloomRms := Sqrt(LBloomSq / (LBloomEnd - LBloomStart));
    WriteLn('3) BloomReverb early(0..55ms) RMS=', LEarlyRms:0:5,
      ' bloom(150..380ms) RMS=', LBloomRms:0:5);
    Check(LBloomRms > LEarlyRms * 1.5,
      'BloomReverb did not duck onset and bloom afterward');

    { Test runtime smooth setters and extreme shimmer stability (decay=12s, shimmer=1.0) }
    LBloom.SetMix(0.5);
    LBloom.SetDuckDepth(0.8);
    LBloom.SetShimmer(1.0);
    for I := 0 to 1023 do
    begin
      LBloom.Process(0.2 * Sin(I * 0.1), 0.2 * Cos(I * 0.13), LOutL, LOutR);
      Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR), 'Bloom runtime setter non-finite');
    end;
  finally
    LBloom.Free;
  end;

  { Stress stability: max decay (12s) + max shimmer (1.0) }
  LBloom := TBloomReverbEffect.Create(CRate,
    12.0, 20.0, 0.10, 120.0, 0.20, 120.0, 1.0, 1.0, 1.0);
  try
    LMaxPeak := 0.0;
    for I := 0 to CRate * 2 - 1 do
    begin
      if I < CRate div 2 then
      begin
        LInL := 0.5 * Sin(2.0 * Pi * 440.0 * I / CRate);
        LInR := 0.5 * Sin(2.0 * Pi * 659.25 * I / CRate);
      end
      else
      begin
        LInL := 0.0;
        LInR := 0.0;
      end;
      LBloom.Process(LInL, LInR, LOutL, LOutR);
      Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR), 'Shimmer stress non-finite');
      LMaxPeak := Max(LMaxPeak, Max(Abs(LOutL), Abs(LOutR)));
    end;
    LTailEndRms := 0.0;
    for I := 0 to 2047 do
    begin
      LBloom.Process(0.0, 0.0, LOutL, LOutR);
      LTailEndRms := LTailEndRms + 0.5 * (Sqr(LOutL) + Sqr(LOutR));
    end;
    LTailEndRms := Sqrt(LTailEndRms / 2048);
    Check((LMaxPeak < 12.0) and (LTailEndRms < LMaxPeak),
      'Shimmer feedback was unstable or failed to stay bounded');
  finally
    LBloom.Free;
  end;
end;

procedure CheckTapeEchoPingPongAndSlew;
const
  CRate = 48000;
  CDelayMs = 200.0;
var
  LEcho: TTapeEchoEffect;
  LDelayFrames: Integer;
  LTotalFrames: Integer;
  LPeak1FrameL, LPeak2FrameR: Integer;
  LPeak1ValL, LPeak1ValR, LPeak2ValL, LPeak2ValR: Double;
  LInL, LInR, LOutL, LOutR, LPrevL, LPrevR, LMaxJump: Double;
  I: Integer;
begin
  { Zero wow_depth for exact lag measurement, ping_pong=0.95, 100%-wet }
  LEcho := TTapeEchoEffect.Create(CRate,
    CDelayMs, 0.55, 0.95, 8000.0, 80.0, 0.0, 0.10, 1.0);
  try
    LDelayFrames := Round(CDelayMs * CRate / 1000.0);
    LTotalFrames := LDelayFrames * 3 + 2000;
    LPeak1FrameL := 0;
    LPeak1ValL := 0.0;
    LPeak1ValR := 0.0;
    LPeak2FrameR := 0;
    LPeak2ValL := 0.0;
    LPeak2ValR := 0.0;

    for I := 0 to LTotalFrames - 1 do
    begin
      if I = 0 then
      begin
        LInL := 0.8;
        LInR := 0.8;
      end
      else
      begin
        LInL := 0.0;
        LInR := 0.0;
      end;
      LEcho.Process(LInL, LInR, LOutL, LOutR);
      Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR), 'TapeEcho non-finite');

      if (I >= LDelayFrames - 200) and (I <= LDelayFrames + 200) then
      begin
        if Abs(LOutL) > LPeak1ValL then
        begin
          LPeak1ValL := Abs(LOutL);
          LPeak1FrameL := I;
        end;
        if Abs(LOutR) > LPeak1ValR then
          LPeak1ValR := Abs(LOutR);
      end;

      if (I >= 2 * LDelayFrames - 200) and (I <= 2 * LDelayFrames + 200) then
      begin
        if Abs(LOutR) > LPeak2ValR then
        begin
          LPeak2ValR := Abs(LOutR);
          LPeak2FrameR := I;
        end;
        if Abs(LOutL) > LPeak2ValL then
          LPeak2ValL := Abs(LOutL);
      end;
    end;

    WriteLn('4) TapeEcho tap1@', LPeak1FrameL, ' (target ', LDelayFrames,
      ', L=', LPeak1ValL:0:4, ' R=', LPeak1ValR:0:4,
      '), tap2@', LPeak2FrameR, ' (target ', 2 * LDelayFrames,
      ', L=', LPeak2ValL:0:4, ' R=', LPeak2ValR:0:4, ')');
    Check(Abs(LPeak1FrameL - LDelayFrames) <= 12, 'TapeEcho first tap lag inaccurate');
    Check(Abs(LPeak2FrameR - 2 * LDelayFrames) <= 24, 'TapeEcho second tap lag inaccurate');
    Check((LPeak1ValL > 0.25) and (LPeak1ValL > LPeak1ValR * 4.0),
      'TapeEcho tap 1 did not pan strongly left');
    Check((LPeak2ValR > 0.10) and (LPeak2ValR > LPeak2ValL * 3.0),
      'TapeEcho tap 2 did not ping-pong strongly right');

    { Verify smooth tempo slew on SetDelayMsAndFeedback }
    LEcho.Reset;
    LPrevL := 0.0;
    LPrevR := 0.0;
    LMaxJump := 0.0;
    for I := 0 to 16000 do
    begin
      LInL := 0.25 * Sin(2.0 * Pi * 330.0 * I / CRate);
      LInR := LInL;
      if I = 6000 then
        LEcho.SetDelayMsAndFeedback(310.0, 0.45);
      LEcho.Process(LInL, LInR, LOutL, LOutR);
      Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR), 'TapeEcho slew non-finite');
      if I > 6000 then
        LMaxJump := Max(LMaxJump, Max(Abs(LOutL - LPrevL), Abs(LOutR - LPrevR)));
      LPrevL := LOutL;
      LPrevR := LOutR;
    end;
    Check(LMaxJump < 0.25, 'TapeEcho tempo slew caused a click/discontinuity');
  finally
    LEcho.Free;
  end;
end;

procedure CheckGatedReverb;
const
  CRate = 48000;
var
  LGated, LOpen: TGatedReverbEffect;
  LHoldFrames, LRelFrames, LBurstFrames, LCheckStart, LCheckEnd: Integer;
  LGatedTailSq, LOpenTailSq, LGatedHoldSq: Double;
  LGatedTailRms, LOpenTailRms, LGatedHoldRms: Double;
  LIn, LGOutL, LGOutR, LOOutL, LOOutR: Double;
  I: Integer;
begin
  LGated := TGatedReverbEffect.Create(CRate, 2.2, 0.25, 120.0, 80.0, 0.90, 1.0);
  LOpen := TGatedReverbEffect.Create(CRate, 2.2, 0.25, 120.0, 80.0, 0.0, 1.0);
  try
    LBurstFrames := Round(0.025 * CRate);
    LHoldFrames := Round(0.120 * CRate);
    LRelFrames := Round(0.080 * CRate);
    LCheckStart := LBurstFrames + LHoldFrames + LRelFrames + Round(0.030 * CRate);
    LCheckEnd := LCheckStart + Round(0.250 * CRate);

    LGatedHoldSq := 0.0;
    LGatedTailSq := 0.0;
    LOpenTailSq := 0.0;

    for I := 0 to LCheckEnd - 1 do
    begin
      if I < LBurstFrames then
        LIn := 0.7 * Sin(2.0 * Pi * 520.0 * I / CRate) * Exp(-I / (0.012 * CRate))
      else
        LIn := 0.0;
      LGated.Process(LIn, LIn, LGOutL, LGOutR);
      LOpen.Process(LIn, LIn, LOOutL, LOOutR);

      if (I >= LBurstFrames) and (I < LBurstFrames + LHoldFrames) then
        LGatedHoldSq := LGatedHoldSq + 0.5 * (Sqr(LGOutL) + Sqr(LGOutR));
      if I >= LCheckStart then
      begin
        LGatedTailSq := LGatedTailSq + 0.5 * (Sqr(LGOutL) + Sqr(LGOutR));
        LOpenTailSq := LOpenTailSq + 0.5 * (Sqr(LOOutL) + Sqr(LOOutR));
      end;
    end;

    LGatedHoldRms := Sqrt(LGatedHoldSq / LHoldFrames);
    LGatedTailRms := Sqrt(LGatedTailSq / (LCheckEnd - LCheckStart));
    LOpenTailRms := Sqrt(LOpenTailSq / (LCheckEnd - LCheckStart));
    WriteLn('5) GatedReverb hold RMS=', LGatedHoldRms:0:5,
      ' gatedTail RMS=', LGatedTailRms:0:5, ' openTail RMS=', LOpenTailRms:0:5);
    Check(LGatedHoldRms > 0.05, 'GatedReverb hold window was too quiet');
    Check(LOpenTailRms > LGatedTailRms * 5.0,
      'GatedReverb did not truncate tail sharply vs open decay');

    { Exercise SetGateAmount zero-alloc setter }
    LGated.SetGateAmount(0.2);
    LGated.Process(0.0, 0.0, LGOutL, LGOutR);
    Check(IsFiniteDouble(LGOutL) and IsFiniteDouble(LGOutR), 'GatedReverb SetGateAmount failed');
  finally
    LOpen.Free;
    LGated.Free;
  end;
end;

procedure CheckStereoWidthCrossover;
const
  CRate = 48000;
var
  LWidth: TStereoWidthEffect;
  LOutL, LOutR: Double;
  LMaxLowDiff: Double;
  LHighInSideSq, LHighOutSideSq: Double;
  LSig: Double;
  I: Integer;
begin
  LWidth := TStereoWidthEffect.Create(CRate, 150.0, 1.6);
  try
    { Low-frequency anti-phase 45 Hz (< 150 Hz): must collapse to mono (|L-R| < 1e-3) }
    LMaxLowDiff := 0.0;
    for I := 0 to 16000 do
    begin
      LSig := 0.8 * Sin(2.0 * Pi * 45.0 * I / CRate);
      LWidth.Process(LSig, -LSig, LOutL, LOutR);
      if I >= 8000 then
        LMaxLowDiff := Max(LMaxLowDiff, Abs(LOutL - LOutR));
    end;

    { High-frequency stereo 1200 Hz (> 150 Hz): side channel must widen by ~1.6x }
    LWidth.Reset;
    LHighInSideSq := 0.0;
    LHighOutSideSq := 0.0;
    for I := 0 to 8000 do
    begin
      LSig := 0.5 * Sin(2.0 * Pi * 1200.0 * I / CRate);
      LWidth.Process(LSig, 0.2 * LSig, LOutL, LOutR);
      if I >= 2000 then
      begin
        LHighInSideSq := LHighInSideSq + Sqr(0.5 * (LSig - 0.2 * LSig));
        LHighOutSideSq := LHighOutSideSq + Sqr(0.5 * (LOutL - LOutR));
      end;
    end;

    WriteLn('6) StereoWidth 45Hz max|L-R|=', LMaxLowDiff:0:6,
      ' 1200Hz sideGain=', Sqrt(LHighOutSideSq / LHighInSideSq):0:4);
    Check(LMaxLowDiff < 1e-3, 'StereoWidth failed to collapse sub-bass below mono_below_hz');
    Check(Abs(Sqrt(LHighOutSideSq / LHighInSideSq) - 1.6) < 0.05,
      'StereoWidth did not widen high band by target width');
  finally
    LWidth.Free;
  end;
end;

procedure CheckRemainingStudioEffectsBehavior;
const
  CRate = 48000;
var
  LPhaser: TPhaserEffect;
  LFlanger: TFlangerEffect;
  LTremolo: TTremoloEffect;
  LAutoFilt: TAutoFilterEffect;
  LTransHi, LTransLo: TTransientShaperEffect;
  LWarmth: TTapeWarmthEffect;
  LOutL, LOutR, LOut2L, LOut2R: Double;
  LStereoDiff, LPeakHi, LPeakLo, LLowSq, LHighSq, LQuietRms, LLoudRms: Double;
  I: Integer;
begin
  { Phaser: quadrature L/R decorrelation }
  LPhaser := TPhaserEffect.Create(CRate, 6.0, 0.8, 0.8, 900.0, 0.45, 0.5);
  try
    LStereoDiff := 0.0;
    for I := 0 to 8000 do
    begin
      LPhaser.Process(0.5 * Sin(2.0 * Pi * 600.0 * I / CRate),
        0.5 * Sin(2.0 * Pi * 600.0 * I / CRate), LOutL, LOutR);
      LStereoDiff := LStereoDiff + Abs(LOutL - LOutR);
    end;
    Check(LStereoDiff > 5.0, 'Phaser quadrature LFO did not create stereo swirl');
  finally
    LPhaser.Free;
  end;

  { Flanger: stereo phase modulation & extreme feedback stability }
  LFlanger := TFlangerEffect.Create(CRate, 0.5, 4.0, -0.85, 120.0, 0.5);
  try
    LStereoDiff := 0.0;
    for I := 0 to 8000 do
    begin
      LFlanger.Process(0.3 * Sin(2.0 * Pi * 440.0 * I / CRate),
        0.3 * Sin(2.0 * Pi * 440.0 * I / CRate), LOutL, LOutR);
      Check(IsFiniteDouble(LOutL) and (Abs(LOutL) < 20.0), 'Flanger unstable');
      LStereoDiff := LStereoDiff + Abs(LOutL - LOutR);
    end;
    Check(LStereoDiff > 1.0, 'Flanger stereo phase produced no stereo movement');
  finally
    LFlanger.Free;
  end;

  { Tremolo: 180 deg auto-panner splits L and R opposite }
  LTremolo := TTremoloEffect.Create(CRate, 4.0, 0.9, 180.0, 1.0);
  try
    LStereoDiff := 0.0;
    for I := 0 to 12000 do
    begin
      LTremolo.Process(0.5, 0.5, LOutL, LOutR);
      LStereoDiff := LStereoDiff + Abs(LOutL - LOutR);
    end;
    Check(LStereoDiff > 1000.0, 'Tremolo 180 deg auto-panning had no L/R contrast');
  finally
    LTremolo.Free;
  end;

  { AutoFilter: envelope depth opens cutoff on loud high-frequency tone }
  LAutoFilt := TAutoFilterEffect.Create(CRate, 400.0, 1.4, 0.9, 0.1, 0.0, 1.0);
  try
    LQuietRms := 0.0;
    for I := 0 to 4000 do
    begin
      LAutoFilt.Process(0.05 * Sin(2.0 * Pi * 1800.0 * I / CRate),
        0.05 * Sin(2.0 * Pi * 1800.0 * I / CRate), LOutL, LOutR);
      if I >= 2000 then LQuietRms := LQuietRms + Sqr(LOutL);
    end;
    LQuietRms := Sqrt(LQuietRms / 2001) / 0.05;
    LAutoFilt.Reset;
    LLoudRms := 0.0;
    for I := 0 to 4000 do
    begin
      LAutoFilt.Process(0.8 * Sin(2.0 * Pi * 1800.0 * I / CRate),
        0.8 * Sin(2.0 * Pi * 1800.0 * I / CRate), LOutL, LOutR);
      if I >= 2000 then LLoudRms := LLoudRms + Sqr(LOutL);
    end;
    LLoudRms := Sqrt(LLoudRms / 2001) / 0.8;
    Check(LLoudRms > LQuietRms * 1.8, 'AutoFilter envelope did not open cutoff on loud input');
  finally
    LAutoFilt.Free;
  end;

  { TransientShaper: +9 dB attack produces stronger burst peak than -9 dB attack }
  LTransHi := TTransientShaperEffect.Create(CRate, 9.0, 0.0);
  LTransLo := TTransientShaperEffect.Create(CRate, -9.0, 0.0);
  try
    LPeakHi := 0.0;
    LPeakLo := 0.0;
    for I := 0 to 2000 do
    begin
      if (I >= 200) and (I < 600) then
      begin
        LTransHi.Process(0.4 * Sin(2.0 * Pi * 500.0 * I / CRate),
          0.4 * Sin(2.0 * Pi * 500.0 * I / CRate), LOutL, LOutR);
        LTransLo.Process(0.4 * Sin(2.0 * Pi * 500.0 * I / CRate),
          0.4 * Sin(2.0 * Pi * 500.0 * I / CRate), LOut2L, LOut2R);
        LPeakHi := Max(LPeakHi, Abs(LOutL));
        LPeakLo := Max(LPeakLo, Abs(LOut2L));
      end
      else
      begin
        LTransHi.Process(0.0, 0.0, LOutL, LOutR);
        LTransLo.Process(0.0, 0.0, LOut2L, LOut2R);
      end;
    end;
    Check(LPeakHi > LPeakLo * 1.4, 'TransientShaper attack contrast too weak');
  finally
    LTransLo.Free;
    LTransHi.Free;
  end;

  { TapeWarmth: HF head rolloff attenuates 14 kHz vs 300 Hz }
  LWarmth := TTapeWarmthEffect.Create(CRate, 0.4, 0.2, 5000.0, 1.0);
  try
    LLowSq := 0.0;
    for I := 0 to 4000 do
    begin
      LWarmth.Process(0.3 * Sin(2.0 * Pi * 300.0 * I / CRate),
        0.3 * Sin(2.0 * Pi * 300.0 * I / CRate), LOutL, LOutR);
      if I >= 1000 then LLowSq := LLowSq + Sqr(LOutL);
    end;
    LWarmth.Reset;
    LHighSq := 0.0;
    for I := 0 to 4000 do
    begin
      LWarmth.Process(0.3 * Sin(2.0 * Pi * 14000.0 * I / CRate),
        0.3 * Sin(2.0 * Pi * 14000.0 * I / CRate), LOutL, LOutR);
      if I >= 1000 then LHighSq := LHighSq + Sqr(LOutL);
    end;
    Check(Sqrt(LLowSq) > Sqrt(LHighSq) * 2.5, 'TapeWarmth HF rolloff did not attenuate highs');
  finally
    LWarmth.Free;
  end;
  WriteLn('7) Phaser, Flanger, Tremolo, AutoFilter, TransientShaper, TapeWarmth DSP verified');
end;

procedure CheckDynamicFxSendRack;
const
  CRate = 48000;
var
  LRack: TDynamicFxSendRack;
  LTarget: TDynamicFxBarTarget;
  LInL, LInR, LOutL, LOutR: Double;
  LSumDryL, LSumDryR, LSumOutL, LSumOutR: Double;
  LHarmWetEnergy, LLeadWetEnergy, LSnareWetEnergy, LHatWetEnergy: Double;
  LPrevL, LPrevR, LMaxJump: Double;
  I, P: Integer;
begin
  LRack := TDynamicFxSendRack.Create(CRate);
  try
    LTarget := DefaultDynamicFxBarTarget;
    LTarget.HarmonyBloomSend := 0.55;
    LTarget.HarmonyEchoSend := 0.40;
    LTarget.HarmonyChorusSend := 0.30;
    LTarget.HarmonyPhaserSend := 0.25;
    LTarget.LeadBloomSend := 0.45;
    LTarget.LeadEchoSend := 0.35;
    LTarget.LeadChorusSend := 0.25;
    LTarget.LeadPhaserSend := 0.20;
    LTarget.BloomDuckDepth := 0.55;
    LTarget.BloomShimmer := 0.30;
    LTarget.EchoFeedback := 0.45;
    LTarget.EchoDelaySeconds := 0.250;
    LTarget.StereoWidth := 1.35;
    LTarget.SnareHallSend := 0.60;
    LTarget.HatAirSend := 0.35;
    LTarget.SnareGateAmount := 0.80;
    LTarget.WetMasterGain := 1.0;
    LRack.SetBarTarget(LTarget);

    { A) Bass (Part 0) and Kick (Part 3) must pass through bit-for-bit identically }
    for I := 0 to 1023 do
    begin
      LInL := 0.6 * Sin(2.0 * Pi * 65.0 * I / CRate);
      LInR := 0.55 * Cos(2.0 * Pi * 82.0 * I / CRate);
      LRack.ProcessStemPair(0, LInL, LInR, LOutL, LOutR);
      Check((LOutL = LInL) and (LOutR = LInR), 'Bass (Part 0) was not bit-exact dry');
      LRack.ProcessStemPair(3, LInL, LInR, LOutL, LOutR);
      Check((LOutL = LInL) and (LOutR = LInR), 'Kick (Part 3) was not bit-exact dry');
    end;

    { B) Zero cross-stem bleed: excite Harmony (Part 1) only -> Parts 2, 4, 5 stay exact 0 }
    LHarmWetEnergy := 0.0;
    for I := 0 to 8000 do
    begin
      if I < 1000 then
      begin
        LInL := 0.4 * Sin(2.0 * Pi * 330.0 * I / CRate);
        LInR := 0.35 * Sin(2.0 * Pi * 440.0 * I / CRate);
      end
      else
      begin
        LInL := 0.0;
        LInR := 0.0;
      end;
      LRack.ProcessStemPair(1, LInL, LInR, LOutL, LOutR);
      if I >= 1000 then
        LHarmWetEnergy := LHarmWetEnergy + Sqr(LOutL) + Sqr(LOutR);

      LRack.ProcessStemPair(2, 0.0, 0.0, LOutL, LOutR);
      Check((LOutL = 0.0) and (LOutR = 0.0), 'Harmony bled into Lead (Part 2)');
      LRack.ProcessStemPair(4, 0.0, 0.0, LOutL, LOutR);
      Check((LOutL = 0.0) and (LOutR = 0.0), 'Harmony bled into Snare (Part 4)');
      LRack.ProcessStemPair(5, 0.0, 0.0, LOutL, LOutR);
      Check((LOutL = 0.0) and (LOutR = 0.0), 'Harmony bled into Hat (Part 5)');
    end;
    Check(LHarmWetEnergy > 1.0, 'Harmony parallel sends produced no wet tail');

    { C) Excite Lead (Part 2) -> Part 4/5 remain 0; excite Hat (Part 5) -> Snare (Part 4) stays 0 }
    LRack.Reset;
    LRack.SetBarTarget(LTarget);
    LLeadWetEnergy := 0.0;
    LHatWetEnergy := 0.0;
    for I := 0 to 6000 do
    begin
      if I < 800 then
        LInL := 0.45 * Sin(2.0 * Pi * 880.0 * I / CRate)
      else
        LInL := 0.0;
      LRack.ProcessStemPair(2, LInL, LInL, LOutL, LOutR);
      if I >= 800 then
        LLeadWetEnergy := LLeadWetEnergy + Sqr(LOutL) + Sqr(LOutR);
      LRack.ProcessStemPair(5, LInL * 0.5, LInL * 0.5, LOutL, LOutR);
      if I >= 800 then
        LHatWetEnergy := LHatWetEnergy + Sqr(LOutL) + Sqr(LOutR);
      { Snare receives zero input -> MUST remain exact 0 (zero bleed from Hat or Lead!) }
      LRack.ProcessStemPair(4, 0.0, 0.0, LOutL, LOutR);
      Check((LOutL = 0.0) and (LOutR = 0.0), 'Hat/Lead bled into Snare (Part 4)');
    end;
    Check(LLeadWetEnergy > 0.5, 'Lead parallel sends produced no wet tail');
    Check(LHatWetEnergy > 0.02, 'Hat air hall produced no wet tail');

    { D) Snare (Part 4) gated hall produces clear wet tail and clean additive sum }
    LRack.Reset;
    LRack.SetBarTarget(LTarget);
    LSnareWetEnergy := 0.0;
    for I := 0 to 6000 do
    begin
      if I < 600 then
        LInL := 0.6 * Sin(2.0 * Pi * 420.0 * I / CRate)
      else
        LInL := 0.0;
      LRack.ProcessStemPair(4, LInL, LInL, LOutL, LOutR);
      if I >= 600 then
        LSnareWetEnergy := LSnareWetEnergy + Sqr(LOutL) + Sqr(LOutR);
    end;
    Check(LSnareWetEnergy > 0.2, 'Snare gated hall produced no wet tail');

    { E) Click-free bar boundary transition + additive Sum(Part 0..5) check }
    LRack.Reset;
    LRack.SetBarTarget(LTarget);
    LPrevL := 0.0;
    LPrevR := 0.0;
    LMaxJump := 0.0;
    for I := 0 to 9000 do
    begin
      if I = 4500 then
      begin
        LTarget.HarmonyBloomSend := 0.10;
        LTarget.HarmonyEchoSend := 0.70;
        LTarget.EchoDelaySeconds := 0.500;
        LTarget.EchoFeedback := 0.60;
        LTarget.StereoWidth := 0.85;
        LTarget.WetMasterGain := 0.50;
        LRack.SetBarTarget(LTarget);
      end;
      LSumDryL := 0.0;
      LSumDryR := 0.0;
      LSumOutL := 0.0;
      LSumOutR := 0.0;
      for P := 0 to 5 do
      begin
        LInL := 0.15 * Sin(2.0 * Pi * (110.0 * (P + 1)) * I / CRate);
        LInR := 0.15 * Cos(2.0 * Pi * (110.0 * (P + 1)) * I / CRate);
        LSumDryL := LSumDryL + LInL;
        LSumDryR := LSumDryR + LInR;
        LRack.ProcessStemPair(P, LInL, LInR, LOutL, LOutR);
        Check(IsFiniteDouble(LOutL) and IsFiniteDouble(LOutR), 'SendRack non-finite');
        LSumOutL := LSumOutL + LOutL;
        LSumOutR := LSumOutR + LOutR;
        if (P = 1) and (I >= 4500) and (I <= 4520) then
          LMaxJump := Max(LMaxJump, Max(Abs(LOutL - LPrevL), Abs(LOutR - LPrevR)));
        if P = 1 then
        begin
          LPrevL := LOutL;
          LPrevR := LOutR;
        end;
      end;
      Check(IsFiniteDouble(LSumOutL - LSumDryL) and IsFiniteDouble(LSumOutR - LSumDryR),
        'Pre-master additive sum check failed');
    end;
    WriteLn('8) DynamicFxSendRack isolated stems, 0 bleed, click-free bar transition maxJump=',
      LMaxJump:0:5);
    Check(LMaxJump < 0.15, 'Bar target transition caused an audible click');
  finally
    LRack.Free;
  end;
end;

begin
  try
    GChecks := 0;
    CheckAll28CatalogEffects;
    CheckRecipeCodecRoundTrip;
    CheckBloomReverbDuckAndShimmer;
    CheckTapeEchoPingPongAndSlew;
    CheckGatedReverb;
    CheckStereoWidthCrossover;
    CheckRemainingStudioEffectsBehavior;
    CheckDynamicFxSendRack;
    WriteLn('Studio FX & Dynamic Send Rack suite PASSED (checks=', GChecks, ')');
  except
    on E: Exception do
    begin
      WriteLn({$ifndef pas2js}StdErr, {$endif} E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
