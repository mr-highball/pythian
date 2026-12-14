(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.replies;

{$mode objfpc}{$H+}

interface

uses pythian.audio, pythian.music.proposal, pythian.progress;

{ Experimental local repetition. Only compare gaps with an intervening
  backing passage. A repeated sound by itself does not identify a player. }
function MeasureReplyLinks(const AClip: TAudioClip; const AOffsets: TMusicalCellOffsets;
  const ABreaks: TMusicalProposalFlags;
  const AProgress: TWorkProgressCallback = nil): TReplyLinks;

implementation

uses Math, pythian.fourier;

type
  TSlices = array of TFourierValues;

function MeasureReplyLinks(const AClip: TAudioClip; const AOffsets: TMusicalCellOffsets;
  const ABreaks: TMusicalProposalFlags;
  const AProgress: TWorkProgressCallback): TReplyLinks;
var
  LWidth, LSize, LLow, LHigh, I, J, LSpan, LStep: Integer;
  LReal, LImag: TFourierValues;
  LFirst, LSecond: TSlices;
  LCandidate: TReplyLink;

  function BreakLength(const AStart: Integer): Integer;
  begin
    Result := 0;
    if (AStart > 0) and ABreaks[AStart - 1] then Exit;
    while (AStart + Result < Length(ABreaks)) and ABreaks[AStart + Result] do Inc(Result);
  end;

  procedure Extract(var ASlices: TSlices; const AStart: Int64; const ACount, AHop: Integer);
  var
    S, B, C, K: Integer;
    LTotal: Double;
    LAt: Int64;
  begin
    SetLength(ASlices, ACount);
    for S := 0 to ACount - 1 do
    begin
      LAt := AStart + Int64(S) * AHop;
      SetLength(ASlices[S], LHigh - LLow + 1);
      for B := LLow to LHigh do ASlices[S][B - LLow] := 0;
      for C := 0 to AClip.Channels - 1 do
      begin
        for K := 0 to LSize - 1 do
        begin
          if K < LWidth then
            LReal[K] := AClip.SampleAt(LAt + K, C) * PeriodicHannWeight(K, LWidth)
          else LReal[K] := 0;
          LImag[K] := 0;
        end;
        Fourier(LReal, LImag);
        for B := LLow to LHigh do
          ASlices[S][B - LLow] := ASlices[S][B - LLow] + Sqr(LReal[B]) + Sqr(LImag[B]);
      end;
      LTotal := 0.0;
      for B := 0 to High(ASlices[S]) do LTotal := LTotal + ASlices[S][B];
      if LTotal > 1e-12 then
        for B := 0 to High(ASlices[S]) do
          ASlices[S][B] := Sqrt(ASlices[S][B] / LTotal);
    end;
  end;

  function Similarity(const AOffset: Integer): Integer;
  var
    B, S, N: Integer;
    X, Y, XX, YY, XY, SX, SY: Double;
  begin
    { Center each bin independently over the passage. Loudness is already
      removed per slice. A sustained tone must not pass by matching itself. }
    Result := 0;
    N := Length(LFirst);
    XX := 0.0;
    YY := 0.0;
    XY := 0.0;
    for B := 0 to LHigh - LLow do
    begin
      SX := 0.0;
      SY := 0.0;
      for S := 0 to N - 1 do
      begin
        X := LFirst[S][B];
        Y := LSecond[S + AOffset][B];
        SX := SX + X;
        SY := SY + Y;
        XX := XX + X * X;
        YY := YY + Y * Y;
        XY := XY + X * Y;
      end;
      XX := XX - SX * SX / N;
      YY := YY - SY * SY / N;
      XY := XY - SX * SY / N;
    end;
    if (XX < 0.14 * N) or (YY < 0.14 * N) then Exit;
    Result := Max(0, Min(1000, Round(1000.0 * XY / Sqrt(XX * YY))));
  end;

  function CompareBreaks(const AFirst, ASecond, ASpan: Integer): TReplyLink;
  var
    LCount, LHop, LRadius, LLeft, LRight, D, LScore: Integer;
    LFrames: Int64;
  begin
    Result := Default(TReplyLink);
    LFrames := Min(AOffsets[AFirst + ASpan] - AOffsets[AFirst],
      AOffsets[ASecond + ASpan] - AOffsets[ASecond]);
    { Bound the work on slow passages. Search at most half a cell either
      side of the second onset using one shared sequence of spectra. }
    LHop := Max(Round(AClip.SampleRate * 0.010), LFrames div 112);
    LCount := (LFrames - LWidth) div LHop + 1;
    if LCount < 10 then Exit;
    LRadius := LFrames div (2 * ASpan * LHop);
    LLeft := Min(LRadius, AOffsets[ASecond] div LHop);
    LRight := Min(LRadius, (AClip.FrameCount - AOffsets[ASecond] - LFrames) div LHop);
    Extract(LFirst, AOffsets[AFirst], LCount, LHop);
    Extract(LSecond, AOffsets[ASecond] - LLeft * LHop, LCount + LLeft + LRight, LHop);
    for D := -LLeft to LRight do
    begin
      LScore := Similarity(D + LLeft);
      if LScore <= Result.Similarity1000 then Continue;
      Result.First := AFirst;
      Result.Second := ASecond;
      Result.Span := ASpan;
      Result.LagFrames := AOffsets[ASecond] - AOffsets[AFirst] + D * LHop;
      Result.Similarity1000 := LScore;
    end;
  end;

begin
  Result := nil;
  if (AClip = nil) or (Length(ABreaks) = 0) then Exit;
  if Length(AOffsets) <> Length(ABreaks) + 1 then
    raise EAudio.Create('Missing reply clock');
  for I := 0 to High(AOffsets) do
    if (AOffsets[I] < 0) or (AOffsets[I] > AClip.FrameCount) or
       ((I > 0) and (AOffsets[I] < AOffsets[I - 1])) then
      raise EAudio.Create('Invalid reply clock');
  SetLength(Result, Length(ABreaks));
  if (AClip.SampleRate < 8000) or (AClip.SampleRate > 192000) then Exit;
  LWidth := Round(AClip.SampleRate * 0.070);
  LSize := 1;
  while LSize < LWidth do LSize := LSize * 2;
  LLow := Ceil(200.0 * LSize / AClip.SampleRate);
  LHigh := Floor(4000.0 * LSize / AClip.SampleRate);
  SetLength(LReal, LSize);
  SetLength(LImag, LSize);
  for I := 0 to High(ABreaks) do
  begin
    LSpan := BreakLength(I);
    if (LSpan < 2) or (LSpan > 7) then Continue;
    ReportWork(AProgress, 'reply_links', wuFrames, AOffsets[I], AClip.FrameCount);
    LStep := Min(Length(ABreaks), I + 16) - LSpan;
    for J := I + LSpan + 1 to LStep do
      if BreakLength(J) = LSpan then
      begin
        LCandidate := CompareBreaks(I, J, LSpan);
        if ValidReplyLink(LCandidate, Length(ABreaks), AClip.FrameCount) and
           (LCandidate.Similarity1000 > Result[I].Similarity1000) then
          Result[I] := LCandidate;
      end;
  end;
  ReportWork(AProgress, 'reply_links', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

end.