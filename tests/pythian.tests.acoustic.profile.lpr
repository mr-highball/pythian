(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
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
  if not ACondition then raise Exception.Create('FAIL: ' + AMessage);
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

function MakeFuzzRockRiff(const ASr, ASeconds: Integer; const ABpm: Double): TAudioClip;
var
  N, I, LStep: Integer;
  S: TAudioSamples;
  T, LBeatSec, LPhase, LEnv, LRoot, LRaw, LClip, LCym, LPink: Double;
  LState: Cardinal;
begin
  N := ASr * ASeconds;
  SetLength(S, N * 2);
  LBeatSec := 60.0 / ABpm;
  LState := $12345678;
  LPink := 0.0;
  for I := 0 to N - 1 do
  begin
    T := I / ASr;
    LStep := Trunc(T / LBeatSec);
    LPhase := (T - LStep * LBeatSec) / LBeatSec;
    LEnv := Exp(-LPhase * 2.1);
    case LStep mod 4 of
      0: LRoot := 110.0;
      1: LRoot := 130.81;
      2: LRoot := 146.83;
    else
      LRoot := 98.0;
    end;
    { Saturated power-chord mid wall (root + 5th + octave + 2nd/3rd harmonics clipped hard) }
    LRaw := LEnv * (
      0.55 * Sin(2 * Pi * LRoot * 2.0 * T) +
      0.45 * Sin(2 * Pi * LRoot * 3.0 * T) +
      0.38 * Sin(2 * Pi * LRoot * 4.0 * T) +
      0.30 * Sin(2 * Pi * LRoot * 6.0 * T) +
      0.24 * Sin(2 * Pi * LRoot * 9.0 * T) +
      0.18 * Sin(2 * Pi * LRoot * 13.0 * T));
    LClip := (Exp(2 * LRaw * 4.5) - 1.0) / (Exp(2 * LRaw * 4.5) + 1.0);
    { Add broadband cymbal wash noise }
    LState := LState xor (LState shl 13);
    LState := LState xor (LState shr 17);
    LState := LState xor (LState shl 5);
    LCym := ((LState / 4294967295.0) * 2.0 - 1.0) * 0.24;
    LPink := LPink + 0.15 * (LCym - LPink);
    LCym := LCym - LPink; // high-passed bronze cymbal wash
    S[I * 2] := 0.55 * LClip + 0.34 * LCym;
    S[I * 2 + 1] := 0.55 * LClip + 0.24 * LCym;
  end;
  Result := TAudioClip.Create(ASr, 2, S);
end;

function MakeCleanPluckedAcoustic(const ASr, ASeconds: Integer; const ABpm: Double): TAudioClip;
const
  CNotes: array[0..3] of Double = (220.0, 261.63, 329.63, 392.0);
var
  N, I, LStep: Integer;
  S: TAudioSamples;
  T, LBeatSec, LPhase, LEnv, LF, LPlk: Double;
begin
  N := ASr * ASeconds;
  SetLength(S, N * 2);
  LBeatSec := 60.0 / ABpm;
  for I := 0 to N - 1 do
  begin
    T := I / ASr;
    LStep := Trunc(T / LBeatSec);
    LPhase := (T - LStep * LBeatSec) / LBeatSec;
    { Crisp rapid pluck attack decaying sharply over 120ms }
    LEnv := Exp(-LPhase * 7.5);
    LF := CNotes[LStep mod 4];
    LPlk := LEnv * (
      0.55 * Sin(2 * Pi * LF * T) +
      0.26 * Sin(2 * Pi * LF * 2.0 * T) * Exp(-LPhase * 3.0) +
      0.12 * Sin(2 * Pi * LF * 3.0 * T) * Exp(-LPhase * 6.0));
    S[I * 2] := LPlk;
    S[I * 2 + 1] := LPlk * 0.94;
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

procedure CheckBandRate(const ARate: Integer);
var
  S: TAudioSamples;
  I: Integer;
  T: Double;
  Clip: TAudioClip;
  P: TAcousticProfile;
begin
  { Measurement fixture only. At an unfiltered 8 kHz a 6.5 kHz tone
    folds to 1.5 kHz, so the middle band would receive both tones. }
  SetLength(S, ARate * 6);
  for I := 0 to High(S) do
  begin
    T := I / ARate;
    S[I] := 0.10 * Sin(2 * Pi * 320 * T) + 0.30 * Sin(2 * Pi * 6500 * T);
  end;
  Clip := TAudioClip.Create(ARate, 1, S);
  try
    P := MeasureAcousticProfile(Clip, 500000);
    WriteLn('Rate ', ARate, ' mid ', P.MidBand.EnergyRms:0:4, ' high ', P.HighBand.EnergyRms:0:4);
    Require(P.Valid and P.HasBandTimbres and P.LowBand.Valid and P.MidBand.Valid and
      P.HighBand.Valid and P.PercBand.Valid and P.PercAux.Valid, 'Missing six-second band profile');
    Require(Abs(P.MidBand.EnergyRms - 0.10 / Sqrt(2)) < 0.004, 'Treble folded into the middle band');
    Require(Abs(P.HighBand.EnergyRms - 0.30 / Sqrt(2)) < 0.004, 'Lost high-band energy');
  finally
    Clip.Free;
  end;
end;

var
  LPad, LArp, LRock, LClean, LSil: TAudioClip;
  PPad, PPad2, PArp, PRock, PClean, PSil, PBlend: TAcousticProfile;
  LArr: TAcousticProfiles;
begin
  { Studio separates the 44.1 and 48 kHz sources at their half rates. }
  CheckBandRate(22050);
  CheckBandRate(24000);
  CheckBandRate(44100);
  CheckBandRate(48000);
  LPad := MakeDarkSlowPad(24000, 8);
  LArp := MakeBrightArp16(24000, 8, 96.0);
  LRock := MakeFuzzRockRiff(24000, 8, 108.0);
  LClean := MakeCleanPluckedAcoustic(24000, 8, 96.0);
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

    PRock := MeasureAcousticProfile(LRock, Round(60000000 / 108.0));
    Require(PRock.Valid, 'Fuzz rock riff must produce a valid profile');

    PClean := MeasureAcousticProfile(LClean, Round(60000000 / 96.0));
    Require(PClean.Valid, 'Clean plucked acoustic must produce a valid profile');

    WriteLn('DarkPad: ', AcousticProfileSummary(PPad));
    WriteLn('Arp16:   ', AcousticProfileSummary(PArp));
    WriteLn('RockFuzz:', AcousticProfileSummary(PRock));
    WriteLn('CleanPlk:', AcousticProfileSummary(PClean));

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

    Require(PRock.GuitarFuzz01 > PPad.GuitarFuzz01 + 0.30,
      'Fuzz rock riff must score much higher GuitarFuzz01 than dark sub pad');
    Require(PRock.CymbalWash01 > PPad.CymbalWash01 + 0.25,
      'Fuzz rock riff with cymbal noise must score higher CymbalWash01 than dark pad');
    Require(PRock.TimbreFamily = atfRockGuitar,
      'Fuzz rock riff must propose atfRockGuitar');
    Require(PClean.Pluckiness01 > PPad.Pluckiness01 + 0.25,
      'Clean plucked acoustic must score much higher Pluckiness01 than sustained pad');
    Require(PClean.TimbreFamily = atfCleanPlucked,
      'Clean plucked acoustic must propose atfCleanPlucked');
    Require(PArp.TimbreFamily = atfElectronicSynth,
      'Bright 16th arp must propose atfElectronicSynth');

    SetLength(LArr, 2);
    LArr[0] := PPad;
    LArr[1] := PArp;
    PBlend := BlendAcousticProfiles(LArr, [1.0, 3.0]);
    Require(PBlend.Valid, 'Blended profile must be valid');
    Require(Abs(PBlend.Brightness01 - (PPad.Brightness01 * 0.25 + PArp.Brightness01 * 0.75)) < 1E-9,
      'BlendAcousticProfiles must compute exact weighted average');

    { Dark downtuned doom/stoner rock must classify as atfRockGuitar, not fall back to synth }
    PBlend := DefaultAcousticProfile;
    PBlend.Valid := True;
    PBlend.Brightness01 := 0.30;
    PBlend.SubWeight01 := 0.36;
    PBlend.SpaceTail01 := 0.74;
    PBlend.Grit01 := 0.43;
    PBlend.Punch01 := 0.32;
    PBlend.SubBeatDrive01 := 0.08;
    PBlend.Pluckiness01 := 0.12;
    PBlend.GuitarFuzz01 := 0.30;
    PBlend.CymbalWash01 := 0.23;
    Require(ClassifyAcousticTimbreFamily(PBlend) = atfRockGuitar,
      'Dark downtuned doom/stoner rock must classify as atfRockGuitar');

    { Verify chillwave, lo-fi and ambient stay cleanly separated }
    PBlend := DefaultAcousticProfile;
    PBlend.Valid := True;
    PBlend.Brightness01 := 0.09; PBlend.SubWeight01 := 0.63; PBlend.SpaceTail01 := 0.75;
    PBlend.Grit01 := 0.17; PBlend.SubBeatDrive01 := 0.52; PBlend.GuitarFuzz01 := 0.01; PBlend.CymbalWash01 := 0.01;
    Require(ClassifyAcousticTimbreFamily(PBlend) = atfElectronicSynth,
      'Sub-heavy pulsing chillwave must remain atfElectronicSynth');

    { v44: Straight 4/4 profile with low TripletFeel01 (0.15) must NEVER be hijacked
      into PulseSubdivision=3 by weak TripletCoherence=3.6, while genuine triplet
      grooves (TripletFeel01=0.72) must still classify PulseSubdivision=3. }
    SetLength(LArr, 1);
    LArr[0] := DefaultAcousticProfile;
    LArr[0].Valid := True;
    LArr[0].TripletFeel01 := 0.15;
    LArr[0].TripletCoherence := 3.6;
    LArr[0].EighthCoherence := 2.4;
    LArr[0].SixteenthCoherence := 2.0;
    LArr[0].BassPulse01 := 0.32;
    PBlend := BlendAcousticProfiles(LArr, [1.0]);
    Require(PBlend.PulseSubdivision <> 3,
      'Low TripletFeel01=0.15 straight-4/4 profile must not be hijacked into PulseSubdivision=3');
    LArr[0].TripletFeel01 := 0.72;
    LArr[0].TripletCoherence := 5.2;
    PBlend := BlendAcousticProfiles(LArr, [1.0]);
    Require(PBlend.PulseSubdivision = 3,
      'Genuine triplet groove (TripletFeel01=0.72) must classify PulseSubdivision=3');

    PBlend := DefaultAcousticProfile;
    PBlend.Valid := True;
    PBlend.Brightness01 := 0.03; PBlend.SubWeight01 := 0.38; PBlend.SpaceTail01 := 0.69;
    PBlend.Grit01 := 0.18; PBlend.SubBeatDrive01 := 0.0; PBlend.Pluckiness01 := 0.14;
    PBlend.GuitarFuzz01 := 0.06; PBlend.CymbalWash01 := 0.02;
    Require(ClassifyAcousticTimbreFamily(PBlend) = atfCleanPlucked,
      'Dark warm lo-fi keys/guitar must remain atfCleanPlucked');

    PBlend := DefaultAcousticProfile;
    PBlend.Valid := True;
    PBlend.Brightness01 := 0.15; PBlend.SubWeight01 := 0.30; PBlend.SpaceTail01 := 0.80;
    PBlend.Grit01 := 0.12; PBlend.SubBeatDrive01 := 0.0; PBlend.Pluckiness01 := 0.02;
    PBlend.GuitarFuzz01 := 0.04; PBlend.CymbalWash01 := 0.02;
    Require(ClassifyAcousticTimbreFamily(PBlend) = atfAmbientWash,
      'Cavernous low-grit wash must remain atfAmbientWash');

    WriteLn('PASS: pythian.tests.acoustic.profile');
  finally
    LSil.Free;
    LClean.Free;
    LRock.Free;
    LArp.Free;
    LPad.Free;
  end;
end.
