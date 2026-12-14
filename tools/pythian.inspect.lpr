(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_inspect;

{$mode delphi}
{$H+}

uses
  SysUtils,
  fpjson,
  pythian.audio,
  pythian.meter,
  pythian.tools.files;

procedure InspectFile(const AFileName: String);
var
  LClip: TAudioClip;
  LHash: String;
  LLevels: TAudioLevels;
  LDocument: TJSONObject;
  LChannels: TJSONArray;
  LChannel: TJSONObject;
  LIndex: Integer;
begin
  LClip := LoadWaveSource(AFileName, LHash);
  try
    LLevels := MeasureAudio(LClip);
    LDocument := TJSONObject.Create;
    try
      LDocument.Add('file', ExtractFileName(AFileName));
      LDocument.Add('sha256', LHash);
      LDocument.Add('sample_rate', LClip.SampleRate);
      LDocument.Add('frames', LClip.FrameCount);
      LDocument.Add('duration_seconds', LClip.FrameCount / LClip.SampleRate);
      LChannels := TJSONArray.Create;
      LDocument.Add('channels', LChannels);
      for LIndex := 0 to LClip.Channels - 1 do
      begin
        LChannel := TJSONObject.Create;
        LChannels.Add(LChannel);
        LChannel.Add('peak', LLevels[LIndex].Peak);
        LChannel.Add('rms', LLevels[LIndex].Rms);
        LChannel.Add('mean', LLevels[LIndex].Mean);
      end;
      WriteLn(LDocument.FormatJSON);
    finally
      LDocument.Free;
    end;
  finally
    LClip.Free;
  end;
end;

begin
  try
    if ParamCount <> 1 then
    begin
      WriteLn('Usage: pythian.inspect INPUT.wav');
      Halt(2);
    end;
    InspectFile(ParamStr(1));
  except
    on LException: Exception do
    begin
      WriteLn(StdErr, LException.ClassName, ': ', LException.Message);
      Halt(1);
    end;
  end;
end.
