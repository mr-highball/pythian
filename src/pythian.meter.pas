(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.meter;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio;

type
  TChannelLevels = record
    Peak: Double;
    Rms: Double;
    Mean: Double;
  end;
  TAudioLevels = array[0..1] of TChannelLevels;

{ Linear sample-domain measurements, without perceptual loudness weighting.
  Empty and unused channels report zero. The clip is borrowed. }
function MeasureAudio(const AClip: TAudioClip): TAudioLevels;

implementation

uses
  Math;

function MeasureAudio(const AClip: TAudioClip): TAudioLevels;
var
  LFrame: Integer;
  LChannel: Integer;
  LValue: Double;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('Audio metering requires a clip');
  end;
  Result := Default(TAudioLevels);
  for LFrame := 0 to AClip.FrameCount - 1 do
  begin
    for LChannel := 0 to AClip.Channels - 1 do
    begin
      LValue := AClip.SampleAt(LFrame, LChannel);
      Result[LChannel].Peak := Max(Result[LChannel].Peak, Abs(LValue));
      Result[LChannel].Rms := Result[LChannel].Rms + Sqr(LValue);
      Result[LChannel].Mean := Result[LChannel].Mean + LValue;
    end;
  end;
  if AClip.FrameCount > 0 then
  begin
    for LChannel := 0 to AClip.Channels - 1 do
    begin
      Result[LChannel].Rms := Sqrt(Result[LChannel].Rms / AClip.FrameCount);
      Result[LChannel].Mean := Result[LChannel].Mean / AClip.FrameCount;
    end;
  end;
end;

end.
