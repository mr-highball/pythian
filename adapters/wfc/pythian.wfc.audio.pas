(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.audio;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  wfc_music_audio;

{ Both conversions return caller-owned detached clips. Conversion to WFC
  preserves its mono, sample-rate and preview-size limits; no implicit downmix. }
function FromWfcClip(const AClip: TWfcMusicPcm16Clip): TAudioClip;
function ToWfcClip(const AClip: TAudioClip): TWfcMusicPcm16Clip;

implementation

function FromWfcClip(const AClip: TWfcMusicPcm16Clip): TAudioClip;
var
  LSamples: TAudioSamples;
  LIndex: Integer;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('WFC clip is required');
  end;
  SetLength(LSamples, AClip.FrameCount);
  for LIndex := 0 to High(LSamples) do
  begin
    LSamples[LIndex] := AClip.SampleAt(LIndex) / 32768;
  end;
  Result := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
end;

function ToWfcClip(const AClip: TAudioClip): TWfcMusicPcm16Clip;
var
  LSamples: TWfcMusicPcm16Samples;
  LIndex: Integer;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('Pythian clip is required');
  end;
  if (AClip.Channels <> 1) or
    (AClip.SampleRate < WFC_MUSIC_AUDIO_MIN_SAMPLE_RATE) or
    (AClip.SampleRate > WFC_MUSIC_AUDIO_MAX_SAMPLE_RATE) or
    (AClip.FrameCount > WFC_MUSIC_AUDIO_MAX_SAMPLE_FRAME_COUNT) then
  begin
    raise EAudio.Create('Clip is outside WFC mono preview contract');
  end;
  SetLength(LSamples, AClip.FrameCount);
  for LIndex := 0 to High(LSamples) do
  begin
    LSamples[LIndex] := QuantizePcm16(AClip.SampleAt(LIndex, 0));
  end;
  Result := TWfcMusicPcm16Clip.Create(AClip.SampleRate, LSamples);
end;

end.
