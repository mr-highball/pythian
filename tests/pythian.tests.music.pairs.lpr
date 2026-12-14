(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program PythianTestsMusicPairs;

{$mode delphi}{$H+}

uses SysUtils, Math, pythian.audio, pythian.music.proposal, pythian.music.pairs,
  pythian.music.replies;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then raise Exception.Create(AMessage);
end;

procedure TestPairMeasurement;
const
  Rate = 16000;
  StepFrames = 4800;
var
  Samples: TAudioSamples;
  Clip: TAudioClip;
  Clock: TMusicalCellOffsets;
  Breaks: TMusicalProposalFlags;
  Observed: TPitchPairCells;
  I, J, H: Integer;
  Time, A, B: Double;
  function Tone(const AHz: Double): Double;
  var
    K: Integer;
  begin
    Result := 0;
    for K := 1 to 7 do Result := Result + Sin(2 * Pi * K * AHz * Time) / (K + 1);
  end;
begin
  SetLength(Clock, 17);
  SetLength(Breaks, 16);
  for I := 0 to High(Clock) do Clock[I] := StepFrames * I;
  for I := 0 to High(Breaks) do Breaks[I] := I <> 7;
  SetLength(Samples, StepFrames * Length(Breaks) * 2);
  for I := 0 to StepFrames * Length(Breaks) - 1 do
  begin
    J := I div StepFrames;
    Time := I / Rate;
    A := Tone(392);
    B := Tone(466.164);
    case J of
      0: if I >= StepFrames div 2 then
        begin
          A := Tone(311.127);
          B := Tone(392);
        end;
      1: B := -A;
      2: begin A := 0; B := 0; end;
      3: begin
          if (I mod StepFrames) >= StepFrames div 2 then A := B;
          B := 0;
        end;
      4: begin
          A := A + B;
          B := -A;
        end;
      5: begin
          { One harmonic series, strong second and third harmonics. }
          A := 0.4 * Sin(2 * Pi * 165 * Time);
          for H := 2 to 16 do A := A + 2 / H * Sin(2 * Pi * H * 165 * Time);
          B := A;
        end;
      6: begin
          A := EnsureRange(9 * Tone(110), -1.0, 1.0);
          B := A;
        end;
      8: if (I mod StepFrames) < StepFrames div 2 then B := 0;
      9: begin
          { A shared low difference tone plus two distinct channel positions. }
          A := A + 0.2 * Sin(2 * Pi * 78 * Time);
          B := B + 0.2 * Sin(2 * Pi * 78 * Time);
        end;
      10: if I mod StepFrames >= StepFrames div 2 then B := A;
      11: if I mod StepFrames >= StepFrames div 2 then A := B;
      12: if I mod StepFrames >= StepFrames div 2 then B := 0;
      13: if I mod StepFrames >= StepFrames div 2 then
        begin
          A := 0;
          B := 0;
        end;
      14: if I mod StepFrames >= StepFrames div 2 then
        begin
          A := Tone(523.251);
          B := A;
        end;
      15: if I mod StepFrames >= StepFrames div 2 then
        begin
          A := 2 * A;
          B := 2 * B;
        end;
    end;
    Samples[2 * I] := 0.1 * A;
    Samples[2 * I + 1] := 0.1 * B;
  end;
  Clip := TAudioClip.Create(Rate, 2, Samples);
  try
    Observed := MeasureLeadPairs(Clip, Clock, Breaks);
    Check(Length(Observed) = Length(Breaks), 'Wrong pitch pair clock');
    Check((Observed[0][0].Lower = 67) and (Observed[0][0].Upper = 70) and
          (Observed[0][1].Lower = 63) and (Observed[0][1].Upper = 67),
          'Two changing pitch pairs were missed');
    Check((Observed[4][0].Lower = 67) and (Observed[4][0].Upper = 70) and
          (Observed[4][1].Lower = 0), 'Phase cancellation or invented reattack');
    Check((Observed[8][0].Lower = 0) and (Observed[8][1].Lower = 67) and
          (Observed[8][1].Upper = 70), 'Assigned second-half evidence to the first pick');
    Check((Observed[9][0].Lower = 67) and (Observed[9][0].Upper = 70),
          'Low difference tone erased distinct stereo evidence');
    Check((Observed[10][0].ResolveTo = 67) and (Observed[11][0].ResolveTo = 70),
      'A reinforced member should remain identifiable after its partner leaves');
    for J := 0 to High(Observed) do
    begin
      Check(ValidPitchPairCell(Observed[J], Breaks[J]), 'Invalid measured pair');
      if not (J in [10, 11]) then Check(Observed[J][0].ResolveTo = 0,
        'Invented resolution on a fade, missing partner or unrelated attack');
    end;
    Observed[10][1] := Observed[0][1];
    Check(not ValidPitchPairCell(Observed[10], True), 'Single and pair both occupied second half');
    Observed[0][1].ResolveTo := Observed[0][1].Upper;
    Check(not ValidPitchPairCell(Observed[0], True), 'Late pair extended past cell');
    Clock[9] := Clock[8];
    Observed := MeasureLeadPairs(Clip, Clock, Breaks);
    Check((Observed[8][0].Lower = 0) and (Observed[8][1].Lower = 0),
          'Zero clock created simultaneous pitches');
    for J := 1 to 7 do
      if J <> 4 then
        for H := 0 to 1 do
          Check(Observed[J][H].Lower = 0, Format('False pair in cell %d, half %d', [J, H]));
  finally
    Clip.Free;
  end;
end;

procedure TestPairApproach;
const
  Rate = 16000;
  StepFrames = 4800;
var
  Samples: TAudioSamples;
  Clip: TAudioClip;
  Clock: TMusicalCellOffsets;
  Breaks: TMusicalProposalFlags;
  Observed: TPitchPairCells;
  I, J, K: Integer;
  T, L, R, Low, HighTone, Third: Double;
begin
  SetLength(Clock, 3);
  Clock[1] := StepFrames;
  Clock[2] := 2 * StepFrames;
  SetLength(Breaks, 2);
  Breaks[1] := True;
  SetLength(Samples, 4 * StepFrames);
  for J := 0 to 8 do
  begin
    Breaks[0] := J <> 5;
    for I := 0 to 2 * StepFrames - 1 do
    begin
      T := I / Rate;
      if I >= StepFrames then
      begin
        L := 0;
        R := 0;
        for K := 1 to 7 do
        begin
          L := L + Sin(2 * Pi * 311.127 * K * T) / K;
          R := R + Sin(2 * Pi * 392 * K * T) / K;
        end;
      end
      else
      begin
        Low := Sin(2 * Pi * 392 * T);
        HighTone := Sin(2 * Pi * 784 * T);
        Third := 0.5 * Sin(2 * Pi * 1176 * T);
        L := Low + HighTone + Third;
        R := L;
        case J of
          1: begin L := HighTone; R := L; end;
          2: begin
            { Independent quiet backing octave under a genuine high entry. }
            L := 0.4 * Low;
            if I >= StepFrames div 2 then L := L + HighTone;
            R := L;
          end;
          3: begin L := Low + Third; R := HighTone; end;
          4: if I >= 3 * StepFrames div 4 then begin L := HighTone; R := L; end;
          6: begin L := HighTone + 0.4 * (Low + Third); R := L; end;
          7: R := -L;
          8: begin L := 1e-8 * L; R := L; end;
        end;
      end;
      Samples[2 * I] := 0.2 * L;
      Samples[2 * I + 1] := 0.2 * R;
    end;
    Clip := TAudioClip.Create(Rate, 2, Samples);
    try
      Observed := MeasureLeadPairs(Clip, Clock, Breaks);
      with Observed[1][0] do
      begin
        Check((Lower = 63) and (Upper = 67), 'Changed the following pair');
        if J in [0, 7] then Check(Approach = 67, 'Lost the incoming harmonic series')
        else Check(Approach = 0, 'False lower octave in control ' + IntToStr(J));
        Approach := 69;
        Check(not ValidPitchPairCell(Observed[1], True), 'Unrelated approach pitch accepted');
      end;
    finally
      Clip.Free;
    end;
  end;
end;

procedure TestReplyLinks;
const
  Rate = 12000;
  Width = 2400;
  Shift = 720;
var
  Samples: TAudioSamples;
  Clip: TAudioClip;
  Clock: TMusicalCellOffsets;
  Breaks: TMusicalProposalFlags;
  Observed: TReplyLinks;
  I, J, Mode: Integer;
  Hz: Double;
begin
  SetLength(Clock, 17);
  SetLength(Breaks, 16);
  for I := 0 to High(Clock) do Clock[I] := Width * I;
  for I := 0 to High(Breaks) do Breaks[I] := I in [2..4, 9..11];
  SetLength(Samples, 16 * Width);
  for Mode := 0 to 3 do
  begin
    for I := 0 to High(Samples) do Samples[I] := 0;
    for J := 0 to 3 * Width - 1 do
    begin
      Hz := 260 + 70 * (J div (Width div 2));
      if Mode = 1 then Hz := 364;
      Samples[2 * Width + J] := 0.25 * Sin(2 * Pi * Hz * J / Rate);
      if Mode = 2 then Hz := 1300 - Hz;
      Samples[9 * Width + J + Shift] := -0.08 * Sin(2 * Pi * Hz * J / Rate);
    end;
    if Mode = 3 then Breaks[10] := False;
    Clip := TAudioClip.Create(Rate, 1, Samples);
    try
      Observed := MeasureReplyLinks(Clip, Clock, Breaks);
      Check(Length(Observed) = 16, 'Lost the reply clock');
      if Mode = 0 then
        Check((Observed[2].First = 2) and (Observed[2].Second = 9) and
          (Observed[2].Span = 3) and (Observed[2].LagFrames = 7 * Width + Shift) and
          (Observed[2].Similarity1000 > 985), 'Missed a shifted, quieter seven-step reply')
      else
        Check(Observed[2].Span = 0, 'Invented a repeat from tone, timing or an incomplete break');
    finally
      Clip.Free;
    end;
  end;
end;

begin
  TestReplyLinks;
  TestPairMeasurement;
  TestPairApproach;
  WriteLn('PASS measured reply links, lead pitch pairs, changing intervals, reattacks, phase and overtone controls');
end.