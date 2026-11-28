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
program pythian_example_synth;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.audio,
  pythian.engine,
  pythian.percussion,
  pythian.effects.catalog,
  pythian.wave;

var
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LReverb: TCatalogEffectSettings;
  LStep: Integer;
  LOutPath: String;
const
  CBassNotes: array[0..7] of Integer = (36, 36, 43, 41, 39, 39, 41, 43);
  CLeadNotes: array[0..7] of Integer = (72, 75, 79, 77, 75, 72, 74, 79);
begin
  if ParamCount >= 1 then
    LOutPath := ParamStr(1)
  else
    LOutPath := 'pythian-synth-demo.wav';

  LEngine := TPythianSynthEngine.Create(44100, 4, 2026);
  try
    LEngine.LoadBuiltInPatch(0, 'analog-bass');
    LEngine.LoadBuiltInPatch(1, 'unison-pad');
    LEngine.LoadBuiltInPatch(2, 'plucked-string');
    LEngine.LoadBuiltInPatch(3, 'acid-lead');

    LEngine.SetChannelGain(0, 0.90);
    LEngine.SetChannelGain(1, 0.55);
    LEngine.SetChannelGain(2, 0.70);
    LEngine.SetChannelGain(3, 0.65);

    LEngine.AddChannelEffect(1, DefaultCatalogEffect(ceChorus));
    LReverb := DefaultCatalogEffect(ceReverb);
    LEngine.AddMasterEffect(LReverb);

    // Warm Cm7 pad chord held for 4 seconds
    LEngine.ScheduleNote(1, 48, 86, 0.0, 3.6);
    LEngine.ScheduleNote(1, 55, 82, 0.0, 3.6);
    LEngine.ScheduleNote(1, 58, 80, 0.0, 3.6);
    LEngine.ScheduleNote(1, 63, 78, 0.0, 3.6);

    for LStep := 0 to 7 do
    begin
      LEngine.ScheduleNote(0, CBassNotes[LStep], 108, LStep * 0.5, 0.42);
      LEngine.ScheduleNote(2, CLeadNotes[LStep] - 12, 92, LStep * 0.5 + 0.25, 0.35);
      LEngine.ScheduleNote(3, CLeadNotes[LStep], 84, LStep * 0.5, 0.30);
      if (LStep mod 2) = 0 then
        LEngine.ScheduleDrum(pkKick, 112, LStep * 0.5)
      else
      begin
        LEngine.ScheduleDrum(pkSnare, 96, LStep * 0.5);
        LEngine.ScheduleDrum(pkClap, 78, LStep * 0.5);
      end;
      LEngine.ScheduleDrum(pkClosedHat, 72, LStep * 0.5 + 0.25);
    end;
    LEngine.ScheduleDrum(pkOpenHat, 82, 3.75);

    LClip := LEngine.RenderClip(4.5);
    try
      SaveWavePcm16(LOutPath, LClip);
      WriteLn('Rendered ', LClip.FrameCount, ' stereo frames @ ',
        LClip.SampleRate, ' Hz -> ', LOutPath);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
end.
