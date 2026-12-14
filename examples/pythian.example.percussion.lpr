(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_example_percussion;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  pythian.audio,
  pythian.synth,
  pythian.percussion,
  pythian.wave.stream;

procedure Run;
const
  CNames: array[TPercussionKind] of String = ('kick', 'snare', 'closed-hat',
    'open-hat', 'clap', 'tom', 'rim', 'ride', 'cowbell');
  CRate = 44100;
var
  LKind: TPercussionKind;
  LKit: TPercussionInstrument;
  LTones: TFrameTones;
  LHit: TFrameTones;
  LClip: TAudioClip;
  LFile: TFileStream;
  LIndex: Integer;
  LLayer: Integer;
  LCount: Integer;
begin
  if ParamCount <> 1 then
  begin
    raise EAudio.Create('Usage: pythian.example.percussion OUTPUT_PREFIX');
  end;
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
  begin
    LKit := TPercussionInstrument.Create(CRate, DefaultPercussionSettings(LKind, CRate));
    LClip := nil;
    LFile := nil;
    try
      LTones := nil;
      for LIndex := 0 to 3 do
      begin
        LHit := LKit.PlanHit(Int64(LIndex) * (CRate div 2), 110 - LIndex * 10, LIndex + 1);
        LCount := Length(LTones);
        SetLength(LTones, LCount + Length(LHit));
        for LLayer := 0 to High(LHit) do
        begin
          LTones[LCount + LLayer] := LHit[LLayer];
        end;
      end;
      LClip := RenderFrameTones(LTones, CRate, CRate * 2);
      LFile := TFileStream.Create(ParamStr(1) + '-' + CNames[LKind] + '.wav', fmCreate);
      WriteWavePcm16(LFile, LClip);
      WriteLn(CNames[LKind], ': source-free core recipe, four velocity-controlled hits');
    finally
      LFile.Free;
      LClip.Free;
      LKit.Free;
    end;
  end;
end;

begin
  try
    Run;
  except
    on LException: Exception do
    begin
      WriteLn(StdErr, LException.ClassName, ': ', LException.Message);
      ExitCode := 1;
    end;
  end;
end.
