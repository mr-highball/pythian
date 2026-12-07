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
unit pythian.effects.catalog;

{$mode delphi}
{$H+}

interface

uses
  pythian.biquad;

type
  TCatalogEffect = (ceGain, ceLowPass, ceHighPass, ceBandPass, ceNotch,
    ceAllPass, cePeak, ceLowShelf, ceHighShelf, ceCompressor, ceLimiter,
    ceDelay, ceReverb, ceBalance, ceDrive, ceChorus, ceAmpCab,
    ceBloomReverb, ceTapeEcho, ceGatedReverb, cePhaser, ceFlanger,
    ceTremolo, ceAutoFilter, ceStereoWidth, ceTransient, ceTapeWarmth,
    ceAdaptiveTimbre);
  TEffectParameter = record
    Key: String;
    Caption: String;
    Minimum: Double;
    Maximum: Double;
    DefaultValue: Double;
  end;
  TEffectParameters = array of TEffectParameter;
  TEffectDefinition = record
    Kind: TCatalogEffect;
    Key: String;
    Caption: String;
    Purpose: String;
    IsBiquad: Boolean;
    BiquadKind: TBiquadKind;
    Parameters: TEffectParameters;
  end;
  TEffectValues = array of Double;
  TCatalogEffectSettings = record
    Kind: TCatalogEffect;
    Values: TEffectValues;
  end;

{ Shared native/pas2js recipe controls for the built-in rack. The primitive DSP
  retains its wider direct API. Returned definitions own their parameter arrays;
  no JSON, DOM or service types cross this boundary. }
function EffectDefinition(const AKind: TCatalogEffect): TEffectDefinition;
function FindEffectDefinition(const AKey: String; out ADefinition: TEffectDefinition): Boolean;
function EffectParameterMaximum(const AParameter: TEffectParameter;
  const ASampleRate: Integer): Double;
function DefaultCatalogEffect(const AKind: TCatalogEffect): TCatalogEffectSettings;
procedure ValidateCatalogEffect(const ASettings: TCatalogEffectSettings;
  const ASampleRate: Integer);
function CatalogEffectValue(const ASettings: TCatalogEffectSettings;
  const AKey: String): Double;

implementation

uses
  Math,
  pythian.audio;

function EffectDefinition(const AKind: TCatalogEffect): TEffectDefinition;
const
  CKeys: array[TCatalogEffect] of String = ('gain', 'lowpass', 'highpass',
    'bandpass', 'notch', 'allpass', 'peak', 'lowshelf', 'highshelf',
    'compressor', 'limiter', 'delay', 'reverb', 'balance', 'drive', 'chorus',
    'ampcab', 'bloom_reverb', 'tape_echo', 'gated_reverb', 'phaser', 'flanger',
    'tremolo', 'auto_filter', 'stereo_width', 'transient', 'tape_warmth',
    'adaptive_timbre');
  CCaptions: array[TCatalogEffect] of String = ('Gain', 'Low-pass filter',
    'High-pass filter', 'Band-pass filter', 'Notch filter', 'All-pass filter',
    'Peaking EQ', 'Low shelf', 'High shelf', 'Compressor', 'Limiter',
    'Echo / modulated delay', 'Reverb', 'Stereo balance', 'Warm drive',
    'Stereo chorus', 'Guitar amp & 4x12 cab', 'Bloom reverb', 'Tape echo',
    'Gated reverb', 'Stereo phaser', 'Stereo flanger', 'Stereo tremolo',
    'Auto filter', 'Stereo width', 'Transient shaper', 'Tape warmth',
    'Adaptive timbre alignment');
  CPurposes: array[TCatalogEffect] of String = (
    'Make the passage louder or quieter.', 'Soften highs above the cutoff.',
    'Remove lows below the cutoff.', 'Keep a band around the chosen frequency.',
    'Cut a narrow band around the chosen frequency.',
    'Shift phase while keeping the frequency balance. Subtle on its own.',
    'Boost or cut a band around the chosen frequency.', 'Boost or cut the lows.',
    'Boost or cut the highs.', 'Reduce the difference between loud and quiet moments.',
    'Keep peaks below a chosen ceiling.',
    'Add echoes. Modulation gently moves their timing; zero depth keeps it steady.',
    'Add a diffuse room-like tail. Decay controls its feedback, not a measured room.',
    'Balance existing stereo channels: -1 left, 0 unchanged, 1 right. No boost or mono fold.',
    'Add warm harmonic saturation with post-drive tone softening.',
    'Thicken and widen stereo space using opposed modulated short delays.',
    'Two-stage tube/fuzz guitar amplifier feeding a 24 dB/oct 4x12 speaker cabinet.',
    'Pre-delayed lush 8-line shimmer reverb with real-time key-down ducking bloom.',
    'Cross-coupled stereo ping-pong analog tape echo with wow, tone filters and saturation.',
    'Dense studio plate reverb with input-triggered hold and gated tail truncation.',
    'Multi-stage cascaded all-pass notch network with quadrature stereo LFO sweep.',
    'Short modulated feedback comb delay with adjustable stereo phase offset.',
    'Stereo amplitude modulation and auto-panner with morphable LFO shape.',
    'Envelope and LFO modulated resonant 2-pole state-variable low-pass filter.',
    'Frequency-split Mid-Side stereo imager with pure mono sub-bass crossover.',
    'Dual-envelope fast/slow studio transient designer for attack and sustain.',
    'Analog tape hysteresis saturation, subtle wow/flutter and smooth HF head rolloff.',
    'Experimental first-stage A*X + beta residual waveform alignment toward source timbre.');
  CFilters: array[ceLowPass..ceHighShelf] of TBiquadKind = (bkLowPass,
    bkHighPass, bkBandPass, bkNotch, bkAllPass, bkPeak, bkLowShelf, bkHighShelf);
var
  LDefinition: TEffectDefinition;
  LFrequency: Double;
  LCaption: String;

  procedure Parameter(const AKey, ACaption: String;
    const AMinimum, AMaximum, ADefault: Double);
  var
    LIndex: Integer;
  begin
    LIndex := Length(LDefinition.Parameters);
    SetLength(LDefinition.Parameters, LIndex + 1);
    LDefinition.Parameters[LIndex].Key := AKey;
    LDefinition.Parameters[LIndex].Caption := ACaption;
    LDefinition.Parameters[LIndex].Minimum := AMinimum;
    LDefinition.Parameters[LIndex].Maximum := AMaximum;
    LDefinition.Parameters[LIndex].DefaultValue := ADefault;
  end;

begin
  if not (AKind in [Low(TCatalogEffect)..High(TCatalogEffect)]) then
  begin
    raise EAudio.Create('Unsupported catalog effect');
  end;
  LDefinition.Kind := AKind;
  LDefinition.Key := CKeys[AKind];
  LDefinition.Caption := CCaptions[AKind];
  LDefinition.Purpose := CPurposes[AKind];
  LDefinition.IsBiquad := AKind in [ceLowPass..ceHighShelf];
  LDefinition.BiquadKind := bkLowPass;
  LDefinition.Parameters := nil;
  if LDefinition.IsBiquad then
  begin
    LDefinition.BiquadKind := CFilters[AKind];
    LFrequency := 1000;
    if AKind in [ceHighPass, ceLowShelf] then
    begin
      LFrequency := 80;
    end;
    LCaption := 'Frequency (Hz)';
    if AKind in [ceLowPass, ceHighPass] then
    begin
      LCaption := 'Cutoff (Hz)';
    end;
    Parameter('frequency_hz', LCaption, 20, 20000, LFrequency);
    if not (AKind in [ceLowShelf, ceHighShelf]) then
    begin
      Parameter('q', 'Resonance Q (0.1–10)', 0.1, 10, 0.707);
    end;
    if AKind in [cePeak, ceLowShelf, ceHighShelf] then
    begin
      Parameter('gain_db', 'Boost / cut (−24 to +24 dB)', -24, 24, 0);
    end;
  end
  else
  begin
    case AKind of
      ceGain:
        Parameter('gain_db', 'Gain (−48 to +12 dB)', -48, 12, 0);
      ceBalance:
        Parameter('pan', 'Balance (-1 left to +1 right)', -1, 1, 0);
      ceCompressor:
        begin
          Parameter('threshold_db', 'Threshold (−60 to 0 dB)', -60, 0, -18);
          Parameter('ratio', 'Ratio (1–20)', 1, 20, 3);
          Parameter('attack_ms', 'Attack (0–200 ms)', 0, 200, 10);
          Parameter('release_ms', 'Release (1–2,000 ms)', 1, 2000, 100);
          Parameter('makeup_db', 'Makeup gain (0–12 dB)', 0, 12, 0);
        end;
      ceLimiter:
        begin
          Parameter('ceiling_db', 'Ceiling (−24 to 0 dB)', -24, 0, -1);
          Parameter('release_ms', 'Release (1–2,000 ms)', 1, 2000, 100);
        end;
      ceDelay:
        begin
          Parameter('delay_ms', 'Echo delay (ms)', 1, 2000, 250);
          Parameter('depth_ms', 'Modulation depth (ms)', 0, 30, 0);
          Parameter('rate_hz', 'Modulation speed (Hz)', 0.05, 10, 0.5);
          Parameter('feedback', 'Feedback (0–0.95)', 0, 0.95, 0.35);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.3);
        end;
      ceReverb:
        begin
          Parameter('decay_seconds', 'Decay (seconds)', 0.05, 10, 1.5);
          Parameter('damping', 'High-frequency damping (0–0.99)', 0, 0.99, 0.35);
          Parameter('diffusion', 'Diffusion (0–0.9)', 0, 0.9, 0.6);
          Parameter('width', 'Stereo width (0–1)', 0, 1, 1);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.3);
        end;
      ceDrive:
        begin
          Parameter('drive_db', 'Drive (0–30 dB)', 0, 30, 8);
          Parameter('tone_hz', 'Tone cutoff (Hz)', 300, 18000, 3200);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.6);
        end;
      ceChorus:
        begin
          Parameter('rate_hz', 'LFO speed (Hz)', 0.05, 6, 0.55);
          Parameter('depth_ms', 'Modulation depth (ms)', 0.5, 10, 3.2);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.45);
        end;
      ceAmpCab:
        begin
          Parameter('drive_db', 'Tube drive (0–36 dB)', 0, 36, 18);
          Parameter('fuzz', 'Fuzz saturation (0–1)', 0, 1, 0.45);
          Parameter('cab_hz', '4x12 cab cutoff (Hz)', 1800, 7500, 3600);
          Parameter('presence', 'Speaker bite (0–1)', 0, 1, 0.55);
        end;
      ceBloomReverb:
        begin
          Parameter('decay_seconds', 'Decay (seconds)', 0.2, 12, 2.8);
          Parameter('pre_delay_ms', 'Pre-delay (ms)', 0, 120, 28);
          Parameter('damping', 'High-frequency damping (0–0.95)', 0, 0.95, 0.35);
          Parameter('low_cut_hz', 'Low-cut (Hz)', 40, 600, 180);
          Parameter('duck_depth', 'Key-down duck depth (0–0.85)', 0, 0.85, 0.45);
          Parameter('duck_release_ms', 'Bloom release (ms)', 40, 800, 220);
          Parameter('shimmer', 'Harmonic shimmer (0–1)', 0, 1, 0.15);
          Parameter('width', 'Stereo width (0–1)', 0, 1, 1.0);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.38);
        end;
      ceTapeEcho:
        begin
          Parameter('delay_ms', 'Echo delay (ms)', 20, 2000, 375);
          Parameter('feedback', 'Feedback (0–0.9)', 0, 0.90, 0.42);
          Parameter('ping_pong', 'Stereo ping-pong (0–1)', 0, 1, 0.85);
          Parameter('tone_hz', 'Tape tone LP (Hz)', 600, 16000, 4200);
          Parameter('low_cut_hz', 'Low-cut HP (Hz)', 40, 800, 180);
          Parameter('wow_depth', 'Wow & flutter (0–1)', 0, 1, 0.25);
          Parameter('drive', 'Tape drive (0–1)', 0, 1, 0.25);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.32);
        end;
      ceGatedReverb:
        begin
          Parameter('decay_seconds', 'Decay (seconds)', 0.3, 4.0, 1.6);
          Parameter('damping', 'High-frequency damping (0–0.95)', 0, 0.95, 0.32);
          Parameter('hold_ms', 'Gate hold (ms)', 20, 500, 160);
          Parameter('release_ms', 'Gate release (ms)', 15, 400, 110);
          Parameter('gate_amount', 'Gate amount (0–1)', 0, 1, 0.75);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.36);
        end;
      cePhaser:
        begin
          Parameter('stages', 'All-pass stages (4–8)', 4, 8, 6);
          Parameter('rate_hz', 'LFO speed (Hz)', 0.05, 6.0, 0.45);
          Parameter('depth', 'Sweep depth (0–1)', 0, 1, 0.65);
          Parameter('center_hz', 'Center frequency (Hz)', 150, 4500, 900);
          Parameter('feedback', 'Feedback (−0.85 to +0.85)', -0.85, 0.85, 0.35);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.45);
        end;
      ceFlanger:
        begin
          Parameter('rate_hz', 'LFO speed (Hz)', 0.05, 5.0, 0.35);
          Parameter('depth_ms', 'Sweep depth (ms)', 0.2, 8.0, 2.8);
          Parameter('feedback', 'Feedback (−0.88 to +0.88)', -0.88, 0.88, 0.45);
          Parameter('stereo_phase', 'Stereo phase (deg)', 0, 180, 90);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.40);
        end;
      ceTremolo:
        begin
          Parameter('rate_hz', 'LFO speed (Hz)', 0.1, 16.0, 4.0);
          Parameter('depth', 'Modulation depth (0–1)', 0, 1, 0.55);
          Parameter('stereo_phase', 'Stereo phase (deg)', 0, 180, 120);
          Parameter('shape', 'Wave shape (0 sine – 1 square)', 0, 1, 0.25);
        end;
      ceAutoFilter:
        begin
          Parameter('cutoff_hz', 'Base cutoff (Hz)', 120, 12000, 1200);
          Parameter('resonance', 'Resonance Q (0.5–6)', 0.5, 6.0, 1.6);
          Parameter('env_depth', 'Envelope depth (−1 to +1)', -1, 1, 0.55);
          Parameter('lfo_hz', 'LFO speed (Hz)', 0.05, 8.0, 0.40);
          Parameter('lfo_depth', 'LFO depth (0–1)', 0, 1, 0.25);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.75);
        end;
      ceStereoWidth:
        begin
          Parameter('mono_below_hz', 'Mono crossover (Hz)', 20, 400, 150);
          Parameter('width', 'High-band width (0–2)', 0, 2.0, 1.25);
        end;
      ceTransient:
        begin
          Parameter('attack_db', 'Attack (−12 to +12 dB)', -12, 12, 3.0);
          Parameter('sustain_db', 'Sustain (−12 to +12 dB)', -12, 12, 0.0);
        end;
      ceTapeWarmth:
        begin
          Parameter('warmth', 'Tape warmth (0–1)', 0, 1, 0.35);
          Parameter('wow_flutter', 'Wow & flutter (0–1)', 0, 1, 0.20);
          Parameter('hf_rolloff_hz', 'HF head rolloff (Hz)', 3000, 18000, 11000);
          Parameter('mix', 'Wet mix (0–1)', 0, 1, 0.50);
        end;
      ceAdaptiveTimbre:
        begin
          Parameter('alignment', 'Alignment blend (0–1)', 0, 1, 0.0);
          Parameter('low_tilt_db', 'Low body tilt (−6 to +6 dB)', -6, 6, 0.0);
          Parameter('formant1_hz', 'Formant 1 frequency (Hz)', 120, 1200, 340);
          Parameter('formant1_db', 'Formant 1 gain (−6 to +6 dB)', -6, 6, 0.0);
          Parameter('formant2_hz', 'Formant 2 frequency (Hz)', 800, 4800, 1900);
          Parameter('formant2_db', 'Formant 2 gain (−6 to +6 dB)', -6, 6, 0.0);
          Parameter('high_roll_hz', 'Upper harmonic ceiling (Hz)', 1800, 18000, 14000);
          Parameter('odd_drive', 'Odd harmonic grit (0–1)', 0, 1, 0.0);
          Parameter('even_drive', 'Even harmonic warmth (0–1)', 0, 1, 0.0);
          Parameter('noise_fuzz', 'Coupled fuzz/air texture (0–1)', 0, 1, 0.0);
          Parameter('noise_hz', 'Texture tone center (Hz)', 500, 8500, 2600);
          Parameter('transient_punch', 'Transient contour (−1 to +1)', -1, 1, 0.0);
          Parameter('mod_quirk', 'Organic micro-mod (0–1)', 0, 1, 0.0);
        end;
    else
      raise EAudio.Create('Unsupported catalog effect');
    end;
  end;
  Result := LDefinition;
end;

function FindEffectDefinition(const AKey: String; out ADefinition: TEffectDefinition): Boolean;
var
  LKind: TCatalogEffect;
begin
  for LKind := Low(TCatalogEffect) to High(TCatalogEffect) do
  begin
    ADefinition := EffectDefinition(LKind);
    if ADefinition.Key = AKey then
    begin
      Exit(True);
    end;
  end;
  Result := False;
end;

function EffectParameterMaximum(const AParameter: TEffectParameter;
  const ASampleRate: Integer): Double;
var
  LMinimumHz: Double;
  LMaximumHz: Double;
begin
  Result := AParameter.Maximum;
  if ((AParameter.Key = 'frequency_hz') or (AParameter.Key = 'tone_hz') or
      (AParameter.Key = 'cab_hz') or (AParameter.Key = 'low_cut_hz') or
      (AParameter.Key = 'center_hz') or (AParameter.Key = 'cutoff_hz') or
      (AParameter.Key = 'mono_below_hz') or (AParameter.Key = 'hf_rolloff_hz') or
      (AParameter.Key = 'formant1_hz') or (AParameter.Key = 'formant2_hz') or
      (AParameter.Key = 'high_roll_hz') or (AParameter.Key = 'noise_hz')) and
     (ASampleRate > 0) then
  begin
    BiquadFrequencyBounds(ASampleRate, LMinimumHz, LMaximumHz);
    Result := Min(Result, LMaximumHz);
  end;
end;

function DefaultCatalogEffect(const AKind: TCatalogEffect): TCatalogEffectSettings;
var
  LDefinition: TEffectDefinition;
  LIndex: Integer;
begin
  LDefinition := EffectDefinition(AKind);
  Result.Kind := AKind;
  Result.Values := nil;
  SetLength(Result.Values, Length(LDefinition.Parameters));
  for LIndex := 0 to High(Result.Values) do
  begin
    Result.Values[LIndex] := LDefinition.Parameters[LIndex].DefaultValue;
  end;
end;

function CatalogEffectValue(const ASettings: TCatalogEffectSettings;
  const AKey: String): Double;
var
  LDefinition: TEffectDefinition;
  LIndex: Integer;
begin
  LDefinition := EffectDefinition(ASettings.Kind);
  if Length(ASettings.Values) <> Length(LDefinition.Parameters) then
  begin
    raise EAudio.Create('Catalog effect requires every parameter');
  end;
  for LIndex := 0 to High(LDefinition.Parameters) do
  begin
    if LDefinition.Parameters[LIndex].Key = AKey then
    begin
      Exit(ASettings.Values[LIndex]);
    end;
  end;
  raise EAudio.Create('Unsupported catalog effect parameter');
end;

procedure ValidateCatalogEffect(const ASettings: TCatalogEffectSettings;
  const ASampleRate: Integer);
var
  LDefinition: TEffectDefinition;
  LIndex: Integer;
  LParameter: TEffectParameter;
begin
  ValidateAudioFormat(ASampleRate, 2);
  LDefinition := EffectDefinition(ASettings.Kind);
  if Length(ASettings.Values) <> Length(LDefinition.Parameters) then
  begin
    raise EAudio.Create('Catalog effect requires every parameter');
  end;
  for LIndex := 0 to High(LDefinition.Parameters) do
  begin
    LParameter := LDefinition.Parameters[LIndex];
    RequireFinite(ASettings.Values[LIndex], LParameter.Caption);
    if (ASettings.Values[LIndex] < LParameter.Minimum) or
      (ASettings.Values[LIndex] > EffectParameterMaximum(LParameter, ASampleRate)) then
    begin
      raise EAudio.Create('Catalog effect parameter outside bounds: ' + LParameter.Caption);
    end;
  end;
  if (ASettings.Kind = ceDelay) and
    ((CatalogEffectValue(ASettings, 'delay_ms') -
      CatalogEffectValue(ASettings, 'depth_ms')) * ASampleRate / 1000 < 1) then
  begin
    raise EAudio.Create('Modulation depth must leave at least one frame of echo delay');
  end;
end;

end.
