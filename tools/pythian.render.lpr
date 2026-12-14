(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_render;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.audio,
  pythian.wave,
  pythian.oscillator,
  pythian.synth,
  pythian.tools.progress;

const
  CPitches: array[0..7] of Integer = (60, 64, 67, 71, 69, 67, 64, 62);

var
  LTones: TTones;
  LClip: TAudioClip;
  LIndex: Integer;
  LObserver: TConsoleWorkProgress;
begin
  try
    if ParamCount <> 1 then
    begin
      WriteLn('Usage: pythian.render OUTPUT.wav');
      Halt(2);
    end;
    SetLength(LTones, 32);
    for LIndex := 0 to High(LTones) do
    begin
      LTones[LIndex].Voice := DefaultSynthVoice;
      LTones[LIndex].Voice.Shape := TWaveShape((LIndex div 8) mod 4);
      LTones[LIndex].Voice.Pan := (LIndex mod 3 - 1) * 0.6;
      LTones[LIndex].Voice.Gain := 0.28;
      LTones[LIndex].StartSeconds := LIndex * 0.25;
      LTones[LIndex].GateSeconds := 0.2;
      LTones[LIndex].FrequencyHz := MidiFrequency(CPitches[LIndex mod 8]);
      LTones[LIndex].Velocity := 0.8;
      LTones[LIndex].Seed := 731 + LIndex;
    end;
    LObserver := TConsoleWorkProgress.Create;
    try
      LClip := RenderTones(LTones, 44100, 0, LObserver.Observe);
      try
        SaveWavePcm16(ParamStr(1), LClip, LObserver.Observe);
        WriteLn('Rendered ', LClip.FrameCount, ' stereo frames at ', LClip.SampleRate, ' Hz');
      finally
        LClip.Free;
      end;
    finally
      LObserver.Free;
    end;
  except
    on LException: Exception do
    begin
      WriteLn(StdErr, LException.ClassName, ': ', LException.Message);
      Halt(1);
    end;
  end;
end.
