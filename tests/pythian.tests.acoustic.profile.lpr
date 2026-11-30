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
program pythian.tests.acoustic.profile;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.acoustic.profile;

procedure Require(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    WriteLn('FAIL: ', AMessage);
    Halt(1);
  end;
end;

function MakeDarkSlowPad(const ASr, ASeconds: Integer): TAudioClip;
var
  N, I: Integer;
  S: TAudioSamples;
  T, LVal, RVal: Double;
begin
  N := ASr * ASeconds;
  SetLength(S, N * 2);
  for I := 0 to N - 1 do
  begin
    T := I / ASr;
    { Deep sub 65 Hz + warm fifth 98 Hz + soft low pad 196 Hz with wide stereo detune }
    LVal := 0.55 * Sin(2 * Pi * 65.41 * T) +
            0.22 * Sin(2 * Pi * 98.00 * T) +
            0.14 * Sin(2 * Pi * 196.00 * T);
    RVal := 0.55 * Sin(2 * Pi * 65.41 * T) +
            0.22 * Sin(2 * Pi * 98.00 * T + 0.9) +
            0.14 * Sin(2 * Pi * 197.20 * T + 1.4);
    S[I * 2] := LVal;
    S[I * 2 + 1] := RVal;
  end;
  Result := TAudioClip.Create(ASr, 2, S);
end;

function MakeBrightArp16(const ASr, ASeconds: Integer; const ABpm: Double): TAudioClip;
const
  CArpHz: array[0..3] of Double = (523.25, 659.25, 783.99, 1046.50);
var
  N, I, LStep16, LStep8: Integer;
  S: TAudioSamples;
  T, LBeatSec, LSixteenthSec, LEighthSec, LPhase16, LPhase8, LEnv16, LEnv8: Double;
  LFreq, LArp, LBass: Double;
begin
  N := ASr * ASeconds;
  SetLength(S, N * 2);
  LBeatSec := 60.0 / ABpm;
  LSixteenthSec := LBeatSec / 4.0;
  LEighthSec := LBeatSec / 2.0;
  for I := 0 to N - 1 do
  begin
    T := I / ASr;
    LStep16 := Trunc(T / LSixteenthSec);
    LPhase16 := (T - LStep16 * LSixteenthSec) / LSixteenthSec;
    LEnv16 := Exp(-LPhase16 * 4.5);
    LFreq := CArpHz[LStep16 mod 4];
    { Bright saw-like upper harmonics at 16th-note pulse }
    LArp := LEnv16 * (
      0.34 * Sin(2 * Pi * LFreq * T) +
      0.20 * Sin(2 * Pi * LFreq * 2.0 * T) +
      0.14 * Sin(2 * Pi * LFreq * 3.0 * T) +
      0.09 * Sin(2 * Pi * LFreq * 4.0 * T));

    LStep8 := Trunc(T / LEighthSec);
    LPhase8 := (T - LStep8 * LEighthSec) / LEighthSec;
    LEnv8 := Exp(-LPhase8 * 3.2);
    LBass := LEnv8 * 0.28 * Sin(2 * Pi * 130.81 * T);

    S[I * 2] := LArp + LBass;
    S[I * 2 + 1] := LArp + LBass;
  end;
  Result := TAudioClip.Create(ASr, 2, S);
end;

function MakeSilence(const ASr, ASeconds: Integer): TAudioClip;
var
  S: TAudioSamples;
begin
  SetLength(S, ASr * ASeconds);
  Result := TAudioClip.Create(ASr, 1, S);
end;

var
  LPad, LArp, LSil: TAudioClip;
  PPad, PPad2, PArp, PSil, PBlend: TAcousticProfile;
  LArr: TAcousticProfiles;
begin
  LPad := MakeDarkSlowPad(24000, 8);
  LArp := MakeBrightArp16(24000, 8, 96.0);
  LSil := MakeSilence(24000, 4);
  try
    PSil := MeasureAcousticProfile(LSil, 500000);
    Require(not PSil.Valid, 'Silence must return Valid=False');

    PPad := MeasureAcousticProfile(LPad, 625000);
    PPad2 := MeasureAcousticProfile(LPad, 625000);
    Require(PPad.Valid, 'Dark pad must produce a valid profile');
    Require(Abs(PPad.Brightness01 - PPad2.Brightness01) < 1E-12, 'Measurement must be deterministic');
    Require(Abs(PPad.SubWeight01 - PPad2.SubWeight01) < 1E-12, 'SubWeight01 must be deterministic');

    PArp := MeasureAcousticProfile(LArp, Round(60000000 / 96.0));
    Require(PArp.Valid, 'Bright 16th arp must produce a valid profile');

    WriteLn('DarkPad: ', AcousticProfileSummary(PPad));
    WriteLn('Arp16:   ', AcousticProfileSummary(PArp));

    Require(PArp.Brightness01 > PPad.Brightness01 + 0.35,
      'Bright arp must score much brighter than dark sub pad');
    Require(PPad.SubWeight01 > PArp.SubWeight01 + 0.35,
      'Dark sub pad must score much higher SubWeight01 than bright arp');
    Require(PArp.SubBeatDrive01 > PPad.SubBeatDrive01 + 0.35,
      '16th arp must score much higher SubBeatDrive01 than sustained pad');
    Require(PArp.PulseSubdivision = 4, '16th arp must classify PulseSubdivision=4');
    Require(PPad.PulseSubdivision = 1, 'Sustained pad must classify PulseSubdivision=1');
    Require(PArp.BassPulse01 > PPad.BassPulse01 + 0.25,
      '8th pulsing bass must exceed flat sustained sub bass');
    Require(PPad.StereoWidth01 > PArp.StereoWidth01 + 0.10,
      'Stereo detuned pad must exceed centered mono-like stereo mix');

    SetLength(LArr, 2);
    LArr[0] := PPad;
    LArr[1] := PArp;
    PBlend := BlendAcousticProfiles(LArr, [1.0, 3.0]);
    Require(PBlend.Valid, 'Blended profile must be valid');
    Require(Abs(PBlend.Brightness01 - (PPad.Brightness01 * 0.25 + PArp.Brightness01 * 0.75)) < 1E-9,
      'BlendAcousticProfiles must compute exact weighted average');

    WriteLn('PASS: pythian.tests.acoustic.profile');
  finally
    LSil.Free;
    LArp.Free;
    LPad.Free;
  end;
end.
