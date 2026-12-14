(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.pairs;

{$mode objfpc}{$H+}

interface

uses pythian.audio, pythian.music.proposal, pythian.progress;

{ Experimental pitch evidence in measured backing breaks. Neither the
  instruments nor the number of players can be identified this way. }
function MeasureLeadPairs(const AClip: TAudioClip; const AOffsets: TMusicalCellOffsets;
  const ABreaks: TMusicalProposalFlags;
  const AProgress: TWorkProgressCallback = nil): TPitchPairCells;

implementation

uses Math, pythian.fourier;

type
  TPeak = record
    Frequency, Power, LeftShare: Double;
    Pitch: Integer;
  end;
  TSpectrum = record
    Re, Im, Power, LeftPower: TFourierValues;
    BinWidth, Total: Double;
    Radius, LastBin: Integer;
  end;

function WindowPair(const AClip: TAudioClip; const AFirst: Int64;
  const AWidth: Integer; var S: TSpectrum): TPitchPair;
var
  LPeaks: array[0..31] of TPeak;
  LCount, I, J, K, C, N: Integer;
  LTotal, LOffset, LScore, LBest, LLeft, LRight, LCenter, LP, LQ: Double;
  function BandPower(const ABin: Integer): Double;
  var
    B: Integer;
  begin
    Result := 0;
    for B := Max(1, ABin - S.Radius) to Min(S.LastBin, ABin + S.Radius) do
      Result := Result + S.Power[B];
  end;
  function HasCommonFundamental(const A, B: TPeak): Boolean;
  var
    LDivisor, LMultiple, LBin, LIndex: Integer;
    LHz: Double;
  begin
    { The second and third harmonics of a single distorted note can
      dominate its fundamental. Prefer that simpler explanation when
      there is an actual peak below both families. }
    Result := False;
    { Two independently placed fundamentals can also produce a low
      difference tone. A clear separation in channel balance supplies
      additional evidence for the competing two-pitch interpretation. }
    if (AClip.Channels = 2) and (Abs(A.LeftShare - B.LeftShare) >= 0.32) then Exit;
    for LDivisor := 2 to 6 do
    begin
      LHz := A.Frequency / LDivisor;
      if LHz < 45 then Break;
      LMultiple := Round(B.Frequency / LHz);
      if Abs(LHz * LMultiple - B.Frequency) > S.BinWidth then Continue;
      LBin := Round(LHz / S.BinWidth);
      for LIndex := LBin - 1 to LBin + 1 do
        if (S.Power[LIndex] > S.Power[LIndex - 1]) and
           (S.Power[LIndex] > S.Power[LIndex + 1]) and
           (BandPower(LIndex) >= 0.003 * LTotal) then Exit(True);
    end;
  end;
  function IndependentPower(const A, B: TPeak): Double;
  var
    H, LBin, LIndex, LBestBin, LHits: Integer;
    LHz, LEnergy: Double;
  begin
    { Shared partials cannot corroborate either fundamental. Look for
      separate local maxima belonging to each candidate harmonic series. }
    Result := A.Power;
    LHits := 0;
    for H := 2 to 7 do
    begin
      LHz := H * A.Frequency;
      LBin := Round(LHz / S.BinWidth);
      if LBin >= S.LastBin - S.Radius then Break;
      if Abs(LHz - Round(LHz / B.Frequency) * B.Frequency) <=
        2.5 * S.Radius * S.BinWidth then Continue;
      LBestBin := LBin;
      for LIndex := LBin - S.Radius to LBin + S.Radius do
        if S.Power[LIndex] > S.Power[LBestBin] then LBestBin := LIndex;
      if (S.Power[LBestBin] <= S.Power[LBestBin - 1]) or
         (S.Power[LBestBin] <= S.Power[LBestBin + 1]) then Continue;
      LEnergy := BandPower(LBestBin);
      if LEnergy < 0.006 * LTotal then Continue;
      Inc(LHits);
      Result := Result + LEnergy;
    end;
    if LHits < 2 then Result := 0;
  end;
begin
  Result := Default(TPitchPair);
  N := Length(S.Re);
  for I := 0 to S.LastBin do S.Power[I] := 0;
  for C := 0 to AClip.Channels - 1 do
  begin
    for I := 0 to N - 1 do
    begin
      if I < AWidth then
        S.Re[I] := AClip.SampleAt(AFirst + I, C) * PeriodicHannWeight(I, AWidth)
      else S.Re[I] := 0;
      S.Im[I] := 0;
    end;
    Fourier(S.Re, S.Im);
    for I := 0 to S.LastBin do
    begin
      S.Power[I] := S.Power[I] + Sqr(S.Re[I]) + Sqr(S.Im[I]);
      if C = 0 then S.LeftPower[I] := S.Power[I];
    end;
  end;
  LTotal := 0;
  for I := 1 to S.LastBin do LTotal := LTotal + S.Power[I];
  S.Total := 0;
  if LTotal < 1e-10 * AWidth * N then Exit;
  S.Total := LTotal;
  LCount := 0;
  for K := Ceil(145 / S.BinWidth) to Floor(1050 / S.BinWidth) do
  begin
    LCenter := S.Power[K];
    LLeft := S.Power[K - 1];
    LRight := S.Power[K + 1];
    if (LCenter <= LLeft) or (LCenter <= LRight) then Continue;
    LP := BandPower(K);
    if LP < 0.016 * LTotal then Continue;
    LOffset := 0.5 * (LLeft - LRight) / (LLeft + LRight - 2 * LCenter);
    with LPeaks[LCount] do
    begin
      Frequency := (K + LOffset) * S.BinWidth;
      Pitch := Round(69 + 12 * Log2(Frequency / 440));
      Power := LP;
      LeftShare := 0;
      for I := K - S.Radius to K + S.Radius do
        LeftShare := LeftShare + S.LeftPower[I] / LP;
    end;
    Inc(LCount);
    if LCount = Length(LPeaks) then Break;
  end;
  LBest := 0;
  for I := 0 to LCount - 2 do
    for J := I + 1 to LCount - 1 do
    begin
      if not ((LPeaks[J].Pitch - LPeaks[I].Pitch) in [2..10]) or
         (LPeaks[J].Frequency - LPeaks[I].Frequency < 2.5 * S.Radius * S.BinWidth) then Continue;
      LP := IndependentPower(LPeaks[I], LPeaks[J]);
      LQ := IndependentPower(LPeaks[J], LPeaks[I]);
      if (Min(LP, LQ) < 0.14 * LTotal) or (LP + LQ < 0.5 * LTotal) then Continue;
      if HasCommonFundamental(LPeaks[I], LPeaks[J]) then Continue;
      LScore := LP * LQ;
      if LScore <= LBest then Continue;
      LBest := LScore;
      Result.Lower := LPeaks[I].Pitch;
      Result.Upper := LPeaks[J].Pitch;
    end;
end;

function PartialPower(const S: TSpectrum; const ATarget, ARadius: Double;
  out ALeft: Double): Double;
var
  J, LFirst, LLast, LPeak: Integer;
begin
  Result := 0;
  ALeft := 0;
  LFirst := Max(1, Ceil((ATarget - ARadius) / S.BinWidth));
  LLast := Min(S.LastBin - 1, Floor((ATarget + ARadius) / S.BinWidth));
  if LFirst > LLast then Exit;
  LPeak := LFirst;
  for J := LFirst + 1 to LLast do
    if S.Power[J] > S.Power[LPeak] then LPeak := J;
  if (S.Power[LPeak] <= S.Power[LPeak - 1]) or
    (S.Power[LPeak] <= S.Power[LPeak + 1]) then Exit;
  for J := Max(1, LPeak - S.Radius) to Min(S.LastBin, LPeak + S.Radius) do
  begin
    Result := Result + S.Power[J];
    ALeft := ALeft + S.LeftPower[J];
  end;
end;

{ An octave alone could be an independent lead over a quieter backing
  pitch. Require the same prominent fundamental and its second and
  third partials at compatible channel positions. This only proposes
  an alternative to the previous attack, never a new attack. }
function ApproachMember(const S: TSpectrum; const APair: TPitchPair): Byte;
  function Supported(const APitch: Byte): Boolean;
  var
    H: Integer;
    LHz, LTarget, LRadius, LShare, LPower, LLeft, LBase: Double;
  begin
    Result := False;
    LHz := 440 * Power(2.0, (Integer(APitch) - 69) / 12.0);
    LShare := 0;
    LBase := 0;
    for H := 1 to 3 do
    begin
      LTarget := LHz * H;
      LRadius := Max(1.5 * S.BinWidth, 0.03 * LTarget);
      LPower := PartialPower(S, LTarget, LRadius, LLeft);
      if LPower < 0.03 * S.Total then Exit;
      if H = 1 then
      begin
        if LPower < 0.15 * S.Total then Exit;
        LBase := LPower;
        LShare := LLeft / LPower;
      end
      else if (Abs(LLeft / LPower - LShare) >= 0.32) or
        ((H = 2) and (LPower > 2 * LBase)) then Exit;
    end;
    Result := True;
  end;
begin
  Result := 0;
  if S.Total <= 0 then Exit;
  if Supported(APair.Lower) then Result := APair.Lower;
  if Supported(APair.Upper) then
    if Result = 0 then Result := APair.Upper else Result := 0;
end;

function MeasureApproach(const AClip: TAudioClip; const AFirst, AEnd: Int64;
  const AWidth: Integer; const APair: TPitchPair; var S: TSpectrum): Byte;
var
  LHalf, LInset: Int64;
  LPitch: Byte;
  LPair: TPitchPair;
begin
  Result := 0;
  LHalf := (AEnd - AFirst) div 2;
  if LHalf < AWidth * 5 div 4 then Exit;
  LInset := (LHalf - AWidth) div 4;
  LPair := WindowPair(AClip, AEnd - LHalf + LInset, AWidth, S);
  LPitch := ApproachMember(S, APair);
  if (LPitch = 0) or ((LPair.Lower <> 0) and
    (LPair.Lower <> LPitch) and (LPair.Upper <> LPitch)) then Exit;
  LPair := WindowPair(AClip, AEnd - LHalf + 3 * LInset, AWidth, S);
  if (LPair.Lower <> 0) and (LPair.Lower <> LPitch) and (LPair.Upper <> LPitch) then Exit;
  if ApproachMember(S, APair) = LPitch then Result := LPitch;
end;

type
  TFamily = record
    Energy: Double;
    Fundamental: Boolean;
    Peaks: Integer;
  end;
  TPairSupport = record
    Low, High: TFamily;
    Total: Double;
  end;

{ Inspect only the partials that distinguish two already verified pitches.
  A shared overtone cannot tell us which pitch continues. }
function PairSupport(const S: TSpectrum; const APair: TPitchPair): TPairSupport;
var
  LLow, LHigh: Double;
  procedure Measure(const AHz, AOther: Double; out AFamily: TFamily);
  var
    H: Integer;
    LHz, LRadius, LEnergy, LLeft: Double;
  begin
    AFamily := Default(TFamily);
    for H := 1 to 5 do
    begin
      LHz := AHz * H;
      LRadius := 0.03 * LHz + 0.5 * S.BinWidth;
      if Abs(LHz - Round(LHz / AOther) * AOther) <=
        2 * Max(LRadius, S.BinWidth * S.Radius) then Continue;
      LEnergy := PartialPower(S, LHz, LRadius, LLeft);
      if LEnergy < 0.006 * Result.Total then Continue;
      if H = 1 then AFamily.Fundamental := True;
      Inc(AFamily.Peaks);
      AFamily.Energy := AFamily.Energy + LEnergy;
    end;
  end;
begin
  Result := Default(TPairSupport);
  Result.Total := S.Total;
  if Result.Total <= 0 then Exit;
  LLow := 440.0 * Power(2.0, (Integer(APair.Lower) - 69) / 12.0);
  LHigh := 440.0 * Power(2.0, (Integer(APair.Upper) - 69) / 12.0);
  Measure(LLow, LHigh, Result.Low);
  Measure(LHigh, LLow, Result.High);
end;

{ A missing pair alone says nothing about the next attack. Require a
  fresh increase in one member's absolute energy and loss of the other
  family in both late windows. The thresholds are experimental. }
function ResolutionPitch(const APair: TPitchPair; const AEarly, AFirst,
  ALast: TPairSupport): Byte;
  function Reinforced(const ABefore, AOther: TFamily; const AAfter,
    AReleased: TFamily; const ATotal: Double): Boolean;
  begin
    Result := (ATotal > 0.0) and ABefore.Fundamental and (ABefore.Peaks >= 2) and
      (ABefore.Energy >= 0.10 * AEarly.Total) and (AOther.Energy >= 0.10 * AEarly.Total) and
      AAfter.Fundamental and (AAfter.Peaks >= 3) and
      (AAfter.Energy >= 0.32 * ATotal) and (AAfter.Energy >= 1.4 * ABefore.Energy) and
      (AReleased.Energy < 0.05 * ATotal) and (AReleased.Energy < 0.25 * AOther.Energy);
  end;
begin
  Result := 0;
  if (AEarly.Total <= 0.0) or (APair.Lower = 0) then Exit;
  if Reinforced(AEarly.Low, AEarly.High, AFirst.Low, AFirst.High, AFirst.Total) and
    Reinforced(AEarly.Low, AEarly.High, ALast.Low, ALast.High, ALast.Total) then
    Result := APair.Lower
  else if Reinforced(AEarly.High, AEarly.Low, AFirst.High, AFirst.Low, AFirst.Total) and
    Reinforced(AEarly.High, AEarly.Low, ALast.High, ALast.Low, ALast.Total) then
    Result := APair.Upper;
end;

function MeasureLeadPairs(const AClip: TAudioClip; const AOffsets: TMusicalCellOffsets;
  const ABreaks: TMusicalProposalFlags;
  const AProgress: TWorkProgressCallback): TPitchPairCells;
var
  S: TSpectrum;
  I, H, N, LWidth: Integer;
  LHalf, LFirst, LInset: Int64;
  A, B: TPitchPair;
  LEarly, LLate: TPairSupport;
begin
  Result := nil;
  if (AClip = nil) or (Length(ABreaks) = 0) then Exit;
  if Length(AOffsets) <> Length(ABreaks) + 1 then
    raise EAudio.Create('Missing clock for pitch pairs');
  for I := 0 to High(AOffsets) do
    if (AOffsets[I] < 0) or (AOffsets[I] > AClip.FrameCount) or
       ((I > 0) and (AOffsets[I] < AOffsets[I - 1])) then
      raise EAudio.Create('Invalid clock for pitch pairs');
  SetLength(Result, Length(ABreaks));
  if (AClip.SampleRate < 8000) or (AClip.SampleRate > 192000) then Exit;
  LWidth := Round(AClip.SampleRate * 0.080);
  N := 1;
  while N < LWidth do N := N * 2;
  S.BinWidth := AClip.SampleRate / N;
  S.Radius := Max(1, Round(15 / S.BinWidth));
  S.LastBin := Min(N div 2, Floor(4400 / S.BinWidth));
  SetLength(S.Re, N);
  SetLength(S.Im, N);
  SetLength(S.Power, S.LastBin + 1);
  SetLength(S.LeftPower, S.LastBin + 1);
  for I := 0 to High(ABreaks) do
  begin
    if not ABreaks[I] then Continue;
    ReportWork(AProgress, 'lead_pairs', wuFrames, AOffsets[I], AClip.FrameCount);
    LHalf := (AOffsets[I + 1] - AOffsets[I]) div 2;
    if LHalf < LWidth * 5 div 4 then Continue;
    LInset := (LHalf - LWidth) div 4;
    for H := 0 to 1 do
    begin
      LFirst := AOffsets[I] + H * LHalf;
      A := WindowPair(AClip, LFirst + LInset, LWidth, S);
      if (H = 1) and (Result[I][0].Lower <> 0) then
        LLate := PairSupport(S, Result[I][0])
      else if A.Lower = 0 then Continue;
      B := WindowPair(AClip, LFirst + 3 * LInset, LWidth, S);
      if (A.Lower <> 0) and (A.Lower = B.Lower) and (A.Upper = B.Upper) then
      begin
        if H = 0 then
        begin
          Result[I][0] := A;
          LEarly := PairSupport(S, A);
          if (I > 0) and ABreaks[I - 1] then
            Result[I][0].Approach := MeasureApproach(AClip, AOffsets[I - 1],
              AOffsets[I], LWidth, A, S);
        end
        else if (A.Lower <> Result[I][0].Lower) or (A.Upper <> Result[I][0].Upper) then
          Result[I][1] := A;
      end
      else if (H = 1) and (Result[I][0].Lower <> 0) then
        Result[I][0].ResolveTo := ResolutionPitch(Result[I][0], LEarly,
          LLate, PairSupport(S, Result[I][0]));
    end;
  end;
  ReportWork(AProgress, 'lead_pairs', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

end.