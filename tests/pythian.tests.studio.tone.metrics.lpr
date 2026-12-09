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
program pythian_tests_studio_tone_metrics;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Classes,
  Math,
  fpjson,
  pythian.audio,
  pythian.wave,
  pythian.tone.rig,
  pythian.tools.studio.metrics,
  pythian.tools.studio.tone;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create(AMessage);
end;

function FlagsContain(const AObj: TJSONObject; const AFlag: String): Boolean;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  if (AObj = nil) or (AObj.Find('flags') = nil) or (AObj.Find('flags').JSONType <> jtArray) then Exit;
  LArr := AObj.Arrays['flags'];
  for I := 0 to LArr.Count - 1 do
    if LArr.Strings[I] = AFlag then
      Exit(True);
end;

procedure VerifyTonePreviewCase(const ALabel: String; const ARole: Integer;
  const AInstId, APresetId: String; const AFamily: TToneRigFamily;
  const AStereoWidth: Double; const APhysicalStrings: Boolean);
var
  LPreset: TToneRigPreset;
  LRig: TRoleToneRig;
  LBody, LRes, LBands: TJSONObject;
  LSub, LBass, LLowMid, LHighMid, LAir, LBandSum, LCent, LCorr: Double;
begin
  Check(FindToneRigPreset(AFamily, APresetId, LPreset), 'Missing preset: ' + APresetId);
  LRig := LPreset.Rig;
  if AStereoWidth >= 0.0 then
  begin
    LRig.WarmthEnabled := True;
    LRig.StereoWidth := AStereoWidth;
  end;

  LBody := TJSONObject.Create;
  LRes := nil;
  try
    LBody.Add('role', ARole);
    LBody.Add('instrument_id', AInstId);
    LBody.Add('source_mode', 'riff');
    LBody.Add('physical_strings', APhysicalStrings);
    LBody.Add('tone_rig', EncodeRoleToneRig(LRig));

    LRes := RenderStudioTonePreviewMetrics('', LBody);
    Check(LRes <> nil, ALabel + ': nil response');
    Check(LRes.Get('ok', False), ALabel + ': ok must be true');
    Check(LRes.Get('format', '') = 'pythian.studio.tone.preview.metrics.v1',
      ALabel + ': unexpected format');
    Check(LRes.Get('role', -1) = ARole, ALabel + ': role mismatch');
    Check(LRes.Get('instrument_id', '') = AInstId, ALabel + ': instrument_id mismatch');
    Check(LRes.Get('preset_id', '') = APresetId, ALabel + ': preset_id mismatch');
    Check(LRes.Get('wav_bytes', 0) > 44, ALabel + ': wav_bytes too small');
    Check(Length(LRes.Get('wav_sha256', '')) = 64, ALabel + ': wav_sha256 invalid');
    Check(LRes.Get('sample_rate', 0) = 48000, ALabel + ': sample_rate mismatch');
    Check(LRes.Get('channels', 0) = 2, ALabel + ': channels mismatch');
    Check(LRes.Get('duration_sec', 0.0) >= 2.0, ALabel + ': duration_sec too short');
    Check(LRes.Get('silence_pct', 100.0) < 85.0, ALabel + ': preview mostly silent');

    LCent := LRes.Get('spectral_centroid_hz', 0.0);
    LCorr := LRes.Get('stereo_correlation', -2.0);
    Check((LCent > 120.0) and (LCent < 18000.0),
      Format('%s: spectral_centroid_hz out of musical range: %.1f', [ALabel, LCent]));
    Check(LCorr > 0.15,
      Format('%s: stereo_correlation too low (phase risk): %.3f', [ALabel, LCorr]));
    Check(not FlagsContain(LRes, 'stereo_phase_cancellation'),
      ALabel + ': stereo_phase_cancellation flag triggered');

    Check((LRes.Find('band_energy') <> nil) and (LRes.Find('band_energy').JSONType = jtObject),
      ALabel + ': missing band_energy object');
    LBands := LRes.Objects['band_energy'];
    Check(LBands.Find('sub_20_60_pct') <> nil, ALabel + ': missing sub_20_60_pct');
    Check(LBands.Find('bass_60_250_pct') <> nil, ALabel + ': missing bass_60_250_pct');
    Check(LBands.Find('lowmid_250_800_pct') <> nil, ALabel + ': missing lowmid_250_800_pct');
    Check(LBands.Find('highmid_800_4k_pct') <> nil, ALabel + ': missing highmid_800_4k_pct');
    Check(LBands.Find('air_4k_20k_pct') <> nil, ALabel + ': missing air_4k_20k_pct');

    LSub := LBands.Get('sub_20_60_pct', -1.0);
    LBass := LBands.Get('bass_60_250_pct', -1.0);
    LLowMid := LBands.Get('lowmid_250_800_pct', -1.0);
    LHighMid := LBands.Get('highmid_800_4k_pct', -1.0);
    LAir := LBands.Get('air_4k_20k_pct', -1.0);
    LBandSum := LSub + LBass + LLowMid + LHighMid + LAir;
    Check((LSub >= 0.0) and (LBass >= 0.0) and (LLowMid >= 0.0) and (LHighMid >= 0.0) and (LAir >= 0.0),
      ALabel + ': negative band energy pct');
    Check((LBandSum >= 98.0) and (LBandSum <= 102.0),
      Format('%s: 5-band energy sum %.1f%% not near 100%%', [ALabel, LBandSum]));

    WriteLn(Format('  %-30s cent=%6.1f Hz corr=%6.3f bands=[%.1f, %.1f, %.1f, %.1f, %.1f] rms=%.1f dBFS',
      [ALabel, LCent, LCorr, LSub, LBass, LLowMid, LHighMid, LAir, LRes.Get('rms_dbfs', -120.0)]));
  finally
    LRes.Free;
    LBody.Free;
  end;
end;

procedure CheckDirectWaveStreamMetrics;
const
  CRate = 48000;
  CFrames = 24000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LWav: TAudioBytes;
  LMem: TMemoryStream;
  LRes, LBands: TJSONObject;
  I: Integer;
  T, LSig: Double;
begin
  { Pure 1000 Hz mono-identical sine wave -> centroid ~1000 Hz, highmid ~100%, corr ~1.0 }
  SetLength(LSamples, CFrames * 2);
  for I := 0 to CFrames - 1 do
  begin
    T := I / Double(CRate);
    LSig := 0.4 * Sin(2.0 * Pi * 1000.0 * T);
    LSamples[I * 2] := Single(LSig);
    LSamples[I * 2 + 1] := Single(LSig);
  end;
  LClip := TAudioClip.Create(CRate, 2, LSamples);
  LMem := TMemoryStream.Create;
  LRes := nil;
  try
    LWav := EncodeWavePcm16(LClip);
    LMem.WriteBuffer(LWav[0], Length(LWav));
    LMem.Position := 0;
    LRes := AnalyzeStudioWaveStreamMetrics(LMem, 0.0, 0.0, 2);
    Check(Abs(LRes.Get('spectral_centroid_hz', 0.0) - 1000.0) < 35.0,
      Format('Direct stream centroid expected ~1000 Hz, got %.1f', [LRes.Get('spectral_centroid_hz', 0.0)]));
    Check(LRes.Get('stereo_correlation', 0.0) > 0.99,
      'Direct mono-identical stream correlation expected > 0.99');
    LBands := LRes.Objects['band_energy'];
    Check(LBands.Get('highmid_800_4k_pct', 0.0) > 95.0,
      Format('1000 Hz sine expected >95%% in highmid_800_4k_pct, got %.1f%%',
        [LBands.Get('highmid_800_4k_pct', 0.0)]));
  finally
    LRes.Free;
    LMem.Free;
    LClip.Free;
  end;
end;

begin
  try
    WriteLn('=== [MCP-06] Studio Tone Preview Spectral Metrics Suite ===');
    CheckDirectWaveStreamMetrics;
    VerifyTonePreviewCase('desert_fuzz synth w=0.76', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 0.76, False);
    VerifyTonePreviewCase('desert_fuzz synth w=1.00', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 1.00, False);
    VerifyTonePreviewCase('desert_fuzz phys  w=1.00', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 1.00, True);
    VerifyTonePreviewCase('psych_phaser synth w=1.00', 2, 'fuzz-guitar', 'psych_phaser', trfElectricGuitar, 1.00, False);
    VerifyTonePreviewCase('shoegaze_shimmer  w=1.00', 1, 'clean-guitar', 'shoegaze_shimmer', trfElectricGuitar, 1.00, False);
    WriteLn('Studio Tone Preview Metrics suite PASSED (checks=', GChecks, ')');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
