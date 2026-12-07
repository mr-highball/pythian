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
unit pythian.effects.rack;

{$mode delphi}
{$H+}

interface

uses
  pythian.effects,
  pythian.effects.catalog;

type
  TCatalogEffectRecipe = record
    Settings: TCatalogEffectSettings;
    Bypass: Boolean;
  end;
  TCatalogEffectRecipes = array of TCatalogEffectRecipe;

function DefaultEffectRecipe(const AKind: TCatalogEffect): TCatalogEffectRecipe;
function CopyEffectRecipes(const ARecipes: TCatalogEffectRecipes): TCatalogEffectRecipes;
procedure ValidateEffectRecipes(const ARecipes: TCatalogEffectRecipes;
  const ASampleRate: Integer);
{ Detached ordered recipes; bypassed stages are validated too. The owned chain
  retains its history across pulls. No stage borrows the input recipe. }
function CreateCatalogEffectChain(const ASampleRate: Integer;
  const ARecipes: TCatalogEffectRecipes): TEffectChain;

{ Returns an owned, reset effect. Settings are borrowed only during creation.
  Mix is linear dry=1-mix, wet=mix. Delay uses opposed stereo sine modulation;
  zero depth is a steady echo. No JSON, playback or WFC dependency. }
function CreateCatalogEffect(const ASampleRate: Integer;
  const ASettings: TCatalogEffectSettings): TAudioEffect;

implementation

uses
  Math,
  pythian.audio,
  pythian.automation,
  pythian.biquad,
  pythian.dynamics,
  pythian.delay.modulated,
  pythian.effects.studio,
  pythian.reverb;

function DefaultEffectRecipe(const AKind: TCatalogEffect): TCatalogEffectRecipe;
begin
  Result := Default(TCatalogEffectRecipe);
  Result.Settings := DefaultCatalogEffect(AKind);
end;

function CopyEffectRecipes(const ARecipes: TCatalogEffectRecipes): TCatalogEffectRecipes;
var
  I: Integer;
begin
  Result := Copy(ARecipes);
  for I := 0 to High(Result) do
  begin
    Result[I].Settings.Values := Copy(ARecipes[I].Settings.Values);
  end;
end;

procedure ValidateEffectRecipes(const ARecipes: TCatalogEffectRecipes;
  const ASampleRate: Integer);
var
  I: Integer;
begin
  if Length(ARecipes) > MaximumEffects then
  begin
    raise EAudio.Create('Effect recipe exceeds the primary stage limit');
  end;
  for I := 0 to High(ARecipes) do
  begin
    ValidateCatalogEffect(ARecipes[I].Settings, ASampleRate);
  end;
end;

function CreateCatalogEffectChain(const ASampleRate: Integer;
  const ARecipes: TCatalogEffectRecipes): TEffectChain;
var
  I: Integer;
  LEffect: TAudioEffect;
begin
  ValidateEffectRecipes(ARecipes, ASampleRate);
  Result := TEffectChain.Create(ASampleRate);
  try
    for I := 0 to High(ARecipes) do
    begin
      if ARecipes[I].Bypass then
      begin
        Continue;
      end;
      LEffect := CreateCatalogEffect(ASampleRate, ARecipes[I].Settings);
      try
        Result.Add(LEffect);
        LEffect := nil;
      finally
        LEffect.Free;
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function CreateCatalogEffect(const ASampleRate: Integer;
  const ASettings: TCatalogEffectSettings): TAudioEffect;
var
  LDefinition: TEffectDefinition;
  LFilter: TBiquadSettings;
  LCompressor: TCompressorSettings;
  LDelay: TModulatedDelaySettings;
  LReverb: TFdnReverbSettings;
  LLfo: TAutomationCurve;
  LLfoRight: TAutomationCurve;
  LLeft: TAutomationCurve;
  LRight: TAutomationCurve;
  LPeriod: Int64;
  LBase: Double;
  LRightBase: Double;
  LDepth: Double;

  function Value(const AKey: String): Double;
  begin
    Result := CatalogEffectValue(ASettings, AKey);
  end;

begin
  ValidateCatalogEffect(ASettings, ASampleRate);
  LDefinition := EffectDefinition(ASettings.Kind);
  if LDefinition.IsBiquad then
  begin
    LFilter := DefaultBiquadSettings;
    LFilter.Kind := LDefinition.BiquadKind;
    LFilter.FrequencyHz := Value('frequency_hz');
    if not (ASettings.Kind in [ceLowShelf, ceHighShelf]) then
    begin
      LFilter.Q := Value('q');
    end;
    if ASettings.Kind in [cePeak, ceLowShelf, ceHighShelf] then
    begin
      LFilter.GainDb := Value('gain_db');
    end;
    Exit(TBiquadEffect.Create(ASampleRate, LFilter));
  end;
  case ASettings.Kind of
    ceGain:
      Result := TGainEffect.Create(ASampleRate, Power(10, Value('gain_db') / 20), 0);
    ceBalance:
      Result := TStereoBalanceEffect.Create(ASampleRate, Value('pan'));
    ceCompressor:
      begin
        LCompressor := DefaultCompressorSettings;
        LCompressor.ThresholdDb := Value('threshold_db');
        LCompressor.Ratio := Value('ratio');
        LCompressor.AttackSeconds := Value('attack_ms') / 1000;
        LCompressor.ReleaseSeconds := Value('release_ms') / 1000;
        LCompressor.MakeupDb := Value('makeup_db');
        LCompressor.KneeDb := 6;
        Result := TCompressorEffect.Create(ASampleRate, LCompressor);
      end;
    ceLimiter:
      Result := TLimiterEffect.Create(ASampleRate, Value('ceiling_db'),
        Value('release_ms') / 1000);
    ceDelay:
      begin
        LBase := Value('delay_ms') * ASampleRate / 1000;
        LDepth := Value('depth_ms') * ASampleRate / 1000;
        LPeriod := Round(ASampleRate / Value('rate_hz'));
        LDelay.MaximumDelayFrames := Ceil(LBase + LDepth);
        LDelay.Feedback := Value('feedback');
        LDelay.WetGain := Value('mix');
        LDelay.DryGain := 1 - LDelay.WetGain;
        LLfo := nil;
        LLeft := nil;
        LRight := nil;
        try
          LLfo := TAutomationCurve.CreateLfo(LPeriod, alsSine);
          LLeft := TAutomationCurve.CreateAffine(LLfo, LDepth, LBase);
          LRight := TAutomationCurve.CreateAffine(LLfo, -LDepth, LBase);
          Result := TModulatedDelayEffect.Create(ASampleRate, LDelay, LLeft, LRight);
        finally
          LRight.Free;
          LLeft.Free;
          LLfo.Free;
        end;
      end;
    ceReverb:
      begin
        LReverb := DefaultFdnReverbSettings(ASampleRate);
        LReverb.DecaySeconds := Value('decay_seconds');
        LReverb.Damping := Value('damping');
        LReverb.Diffusion := Value('diffusion');
        LReverb.Width := Value('width');
        LReverb.WetGain := Value('mix');
        LReverb.DryGain := 1 - LReverb.WetGain;
        Result := TFdnReverbEffect.Create(ASampleRate, LReverb);
      end;
    ceDrive:
      Result := TDriveEffect.Create(ASampleRate, Value('drive_db'),
        Value('tone_hz'), Value('mix'));
    ceChorus:
      begin
        LDepth := Value('depth_ms') * ASampleRate / 1000;
        LBase := Max(11.5 * ASampleRate / 1000, LDepth + 1.0);
        LRightBase := Max(16.2 * ASampleRate / 1000, LDepth + 1.0);
        LPeriod := Max(16, Round(ASampleRate / Value('rate_hz')));
        LDelay.MaximumDelayFrames := Ceil(Max(LBase, LRightBase) + LDepth) + 4;
        LDelay.Feedback := 0.08;
        LDelay.WetGain := Value('mix');
        LDelay.DryGain := 1 - LDelay.WetGain;
        LLfo := nil;
        LLfoRight := nil;
        LLeft := nil;
        LRight := nil;
        try
          LLfo := TAutomationCurve.CreateLfo(LPeriod, alsSine, 0);
          LLfoRight := TAutomationCurve.CreateLfo(LPeriod, alsSine, LPeriod div 4);
          LLeft := TAutomationCurve.CreateAffine(LLfo, LDepth, LBase);
          LRight := TAutomationCurve.CreateAffine(LLfoRight, LDepth, LRightBase);
          Result := TModulatedDelayEffect.Create(ASampleRate, LDelay, LLeft, LRight);
        finally
          LRight.Free;
          LLeft.Free;
          LLfoRight.Free;
          LLfo.Free;
        end;
      end;
    ceAmpCab:
      Result := TAmpCabEffect.Create(ASampleRate, Value('drive_db'),
        Value('fuzz'), Value('cab_hz'), Value('presence'));
    ceBloomReverb:
      Result := TBloomReverbEffect.Create(ASampleRate,
        Value('decay_seconds'), Value('pre_delay_ms'), Value('damping'),
        Value('low_cut_hz'), Value('duck_depth'), Value('duck_release_ms'),
        Value('shimmer'), Value('width'), Value('mix'));
    ceTapeEcho:
      Result := TTapeEchoEffect.Create(ASampleRate,
        Value('delay_ms'), Value('feedback'), Value('ping_pong'),
        Value('tone_hz'), Value('low_cut_hz'), Value('wow_depth'),
        Value('drive'), Value('mix'));
    ceGatedReverb:
      Result := TGatedReverbEffect.Create(ASampleRate,
        Value('decay_seconds'), Value('damping'), Value('hold_ms'),
        Value('release_ms'), Value('gate_amount'), Value('mix'));
    cePhaser:
      Result := TPhaserEffect.Create(ASampleRate,
        Value('stages'), Value('rate_hz'), Value('depth'),
        Value('center_hz'), Value('feedback'), Value('mix'));
    ceFlanger:
      Result := TFlangerEffect.Create(ASampleRate,
        Value('rate_hz'), Value('depth_ms'), Value('feedback'),
        Value('stereo_phase'), Value('mix'));
    ceTremolo:
      Result := TTremoloEffect.Create(ASampleRate,
        Value('rate_hz'), Value('depth'), Value('stereo_phase'),
        Value('shape'));
    ceAutoFilter:
      Result := TAutoFilterEffect.Create(ASampleRate,
        Value('cutoff_hz'), Value('resonance'), Value('env_depth'),
        Value('lfo_hz'), Value('lfo_depth'), Value('mix'));
    ceStereoWidth:
      Result := TStereoWidthEffect.Create(ASampleRate,
        Value('mono_below_hz'), Value('width'));
    ceTransient:
      Result := TTransientShaperEffect.Create(ASampleRate,
        Value('attack_db'), Value('sustain_db'));
    ceTapeWarmth:
      Result := TTapeWarmthEffect.Create(ASampleRate,
        Value('warmth'), Value('wow_flutter'), Value('hf_rolloff_hz'),
        Value('mix'));
    ceAdaptiveTimbre:
      Result := TAdaptiveTimbreEffect.Create(ASampleRate,
        Value('alignment'), Value('low_tilt_db'),
        Value('formant1_hz'), Value('formant1_db'),
        Value('formant2_hz'), Value('formant2_db'),
        Value('high_roll_hz'), Value('odd_drive'), Value('even_drive'),
        Value('noise_fuzz'), Value('noise_hz'),
        Value('transient_punch'), Value('mod_quirk'));
  else
    raise EAudio.Create('Unsupported catalog effect');
  end;
end;

end.
