(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)


unit pythian.music.connections;

{$mode objfpc}{$H+}

interface

uses pythian.audio, pythian.music.proposal, pythian.progress;

{ Experimental. A moving pitch with a continuous envelope and no strong
  new attack can suggest a connection. It cannot identify a technique. }
function MeasureLeadConnections(const AClip: TAudioClip;
  const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback = nil): TLeadConnections;

implementation

uses Math, pythian.chord;

function ContinuousEntry(const AClip: TAudioClip; const AAt: Int64;
  const ABin: Integer): Boolean;
var
  LBody, LHigh: array[-5..4] of Double;
  LFilter, LLow, LSample, LBefore, LAfter, LFloor, LPeak: Double;
  B, C, J: Integer;
  F: Int64;
begin
  Result := False;
  if (AAt < 6 * ABin) or (AAt + 5 * ABin > AClip.FrameCount) then Exit;
  { Sum channel powers without cancelling opposed phases. Warm the low
    pass for one bin, then inspect a 100 ms window around the pitch turn. }
  LFilter := 1 - Exp(-2 * Pi * 2100 / AClip.SampleRate);
  for B := -5 to 4 do
  begin
    LBody[B] := 0;
    LHigh[B] := 0;
  end;
  for C := 0 to AClip.Channels - 1 do
  begin
    LLow := 0;
    F := AAt - 6 * ABin;
    for B := -6 to 4 do
      for J := 1 to ABin do
      begin
        LSample := AClip.SampleAt(F, C);
        Inc(F);
        LLow := LLow + LFilter * (LSample - LLow);
        if B < -5 then Continue;
        LBody[B] := LBody[B] + Sqr(LSample);
        LHigh[B] := LHigh[B] + Sqr(LSample - LLow);
      end;
  end;
  LBefore := (LBody[-5] + LBody[-4] + LBody[-3]) / 3;
  LAfter := (LBody[2] + LBody[3] + LBody[4]) / 3;
  if (Min(LBefore, LAfter) < ABin * AClip.Channels * 1E-7) or
     (Max(LBefore, LAfter) > 4 * Min(LBefore, LAfter)) then Exit;
  LFloor := (LHigh[-5] + LHigh[-4] + LHigh[-3]) / 3;
  LPeak := 0;
  for B := -2 to 2 do
  begin
    if (LBody[B] < 0.10 * Max(LBefore, LAfter)) or
       (LBody[B] > 4 * LBefore) then Exit;
    LPeak := Max(LPeak, LHigh[B]);
  end;
  { Reject a high-frequency burst even when the rest of the mix
    sustains through it. A small noise floor handles very dark notes. }
  Result := LPeak < 3.5 * Max(LFloor, LBefore * 0.001);
end;

function MeasureLeadConnections(const AClip: TAudioClip;
  const AGrid: TProposedMusicalGrid;
  const AProgress: TWorkProgressCallback): TLeadConnections;
const
  Flags: array[0..2] of Byte = (CLgfJoinFirst, CLgfJoinSecond, CLgfJoinThird);
var
  LCell, N, LBin, LNote, LPrevPitch, LPitch: Integer;
  LStart, LSpan, LPrev, LAt, LNext: Int64;
  LGesture: TLeadSubCellGesture;
  LSupported: Boolean;
  function Entry(const AIndex: Integer): Int64;
  begin
    if (AIndex < LGesture.SubCount) and (LGesture.Touches[AIndex].EntryPermille > 0) then
      Result := LStart + LSpan * LGesture.Touches[AIndex].EntryPermille div 1000
    else
      Result := LStart + LSpan * AIndex div LGesture.SubCount;
  end;
begin
  Result := nil;
  N := Length(AGrid.Frames);
  if (Length(AGrid.LeadGestures) <> N) or (Length(AGrid.CellOffsets) <> N + 1) or
     (Length(AGrid.Known) <> N) or (AClip.SampleRate <> AGrid.SampleRate) then Exit;
  SetLength(Result, N);
  if AClip.SampleRate < 8000 then Exit;
  LBin := Round(AClip.SampleRate * 0.010);
  LPrevPitch := -1;
  LPrev := 0;
  LSupported := False;
  for LCell := 0 to N - 1 do
  begin
    LStart := AGrid.CellOffsets[LCell];
    if (LStart < 0) or (AGrid.CellOffsets[LCell + 1] < LStart) or
       (AGrid.CellOffsets[LCell + 1] > AClip.FrameCount) then Exit(nil);
    ReportWork(AProgress, 'lead_connections', wuFrames, LStart, AClip.FrameCount);
    LSpan := AGrid.CellOffsets[LCell + 1] - LStart;
    LGesture := AGrid.LeadGestures[LCell];
    if not AGrid.Known[LCell] or (Length(AGrid.Frames[LCell]) < 3) or
       (AGrid.Frames[LCell][2].Action <> caAttack) or
       (Length(AGrid.Frames[LCell][2].Tones) <> 1) or
       ((LGesture.ExprFlags and (CLgfMoving or CLgfStaccato)) <> CLgfMoving) or
       (LGesture.SubOffsetQ <> 0) or not (LGesture.SubCount in [1..3]) or
       not ValidLeadEntries(LGesture.Touches, LGesture.SubCount) then
    begin
      LSupported := False;
      Continue;
    end;
    for LNote := 0 to LGesture.SubCount - 1 do
    begin
      LPitch := AGrid.Frames[LCell][2].Tones[0].Pitch;
      case LNote of
        1: Inc(LPitch, LGesture.SubDelta1);
        2: Inc(LPitch, LGesture.SubDelta2);
      end;
      LAt := Entry(LNote);
      LNext := Entry(LNote + 1);
      { Tone bins exist only where the observed moving series matched
        this note. A quiet transition in an unrelated part is insufficient. }
      with LGesture.Touches[LNote] do
      begin
        if LSupported and ((ToneHz[0] > 0) or (ToneHz[1] > 0)) and
           (Abs(LPitch - LPrevPitch) in [1..4]) and
           (LAt - LPrev >= 5 * LBin) and (LNext - LAt >= 5 * LBin) and
           ContinuousEntry(AClip, LAt, LBin) then
          Result[LCell] := Result[LCell] or Flags[LNote];
        LSupported := (ToneHz[1] > 0) or (ToneHz[2] > 0);
      end;
      LPrev := LAt;
      LPrevPitch := LPitch;
    end;
  end;
  ReportWork(AProgress, 'lead_connections', wuFrames, AClip.FrameCount, AClip.FrameCount);
end;

end.
