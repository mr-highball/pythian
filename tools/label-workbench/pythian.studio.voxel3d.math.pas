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
unit pythian.studio.voxel3d.math;

{$mode delphi}
{$H+}

interface

type
  TVoxelPoint2D = record
    X: Double;
    Y: Double;
  end;

  TVoxelQuad2D = array[0..3] of TVoxelPoint2D;

  TVoxelProjected = record
    X: Double;
    Y: Double;
    Depth: Double;
  end;

  TVoxelCamera = record
    YawDeg: Double;
    PitchDeg: Double;
    Zoom: Double;
    CenterCell: Double;
    TargetCell: Double;
    Explode01: Double;
    TargetExplode01: Double;
    FollowPlayhead: Boolean;
    ShowGraph1: Boolean;
    ShowGraph2: Boolean;
    ShowGraph3: Boolean;
  end;

  TVoxelCellSpan = record
    StartSec: Double;
    DurSec: Double;
  end;
  TVoxelCellSpans = array of TVoxelCellSpan;

  TVoxelCellLookup = record
    CellIndex: Integer;
    CellFrac: Double;
    BarIndex: Integer;
  end;

  TVoxelVisibleFaces = record
    ShowPosX: Boolean;
    ShowNegX: Boolean;
    ShowPosY: Boolean;
    ShowNegY: Boolean;
  end;

function DefaultVoxelCamera: TVoxelCamera;
procedure ClampVoxelCamera(var ACam: TVoxelCamera; const AMaxCells: Double);

function ProjectVoxelPoint(const AWx, AWy, AWz: Double;
  const ACam: TVoxelCamera; const AOriginX, AOriginY, ABaseScale: Double): TVoxelProjected;

function VisibleVoxelSideFaces(const AYawDeg: Double): TVoxelVisibleFaces;

{ Exact 2D convex-quad hit test (winding-order independent). }
function PointInVoxelQuad(const APx, APy: Double; const AQuad: TVoxelQuad2D): Boolean;

{ Binary-search variable-tempo cell spans to map audio playback seconds to the
  exact active cell index, smooth intra-cell fraction [0..1], and bar index. }
function FindVoxelCellAtTime(const ASpans: TVoxelCellSpans;
  const ATimeSec: Double): TVoxelCellLookup;

implementation

uses
  Math;

function DefaultVoxelCamera: TVoxelCamera;
begin
  Result.YawDeg := -30.0;
  Result.PitchDeg := 33.0;
  Result.Zoom := 1.0;
  Result.CenterCell := 12.0;
  Result.TargetCell := 12.0;
  Result.Explode01 := 0.0;
  Result.TargetExplode01 := 0.0;
  Result.FollowPlayhead := True;
  Result.ShowGraph1 := True;
  Result.ShowGraph2 := True;
  Result.ShowGraph3 := True;
end;

procedure ClampVoxelCamera(var ACam: TVoxelCamera; const AMaxCells: Double);
var
  LMax: Double;
begin
  while ACam.YawDeg > 180.0 do ACam.YawDeg := ACam.YawDeg - 360.0;
  while ACam.YawDeg < -180.0 do ACam.YawDeg := ACam.YawDeg + 360.0;
  if ACam.PitchDeg < 14.0 then ACam.PitchDeg := 14.0;
  if ACam.PitchDeg > 68.0 then ACam.PitchDeg := 68.0;
  if ACam.Zoom < 0.50 then ACam.Zoom := 0.50;
  if ACam.Zoom > 2.50 then ACam.Zoom := 2.50;
  if ACam.Explode01 < 0.0 then ACam.Explode01 := 0.0;
  if ACam.Explode01 > 1.0 then ACam.Explode01 := 1.0;
  if ACam.TargetExplode01 < 0.0 then ACam.TargetExplode01 := 0.0;
  if ACam.TargetExplode01 > 1.0 then ACam.TargetExplode01 := 1.0;
  LMax := Max(8.0, AMaxCells);
  if ACam.CenterCell < -2.0 then ACam.CenterCell := -2.0;
  if ACam.CenterCell > LMax + 2.0 then ACam.CenterCell := LMax + 2.0;
  if ACam.TargetCell < -2.0 then ACam.TargetCell := -2.0;
  if ACam.TargetCell > LMax + 2.0 then ACam.TargetCell := LMax + 2.0;
end;

function ProjectVoxelPoint(const AWx, AWy, AWz: Double;
  const ACam: TVoxelCamera; const AOriginX, AOriginY, ABaseScale: Double): TVoxelProjected;
var
  LYawRad, LPitchRad, LCosY, LSinY, LCosP, LSinP: Double;
  LDx, LDy, LDz, LRx, LRy, LScale: Double;
begin
  LYawRad := ACam.YawDeg * (Pi / 180.0);
  LPitchRad := ACam.PitchDeg * (Pi / 180.0);
  LCosY := Cos(LYawRad);
  LSinY := Sin(LYawRad);
  LCosP := Cos(LPitchRad);
  LSinP := Sin(LPitchRad);

  LDx := AWx - ACam.CenterCell;
  LDy := AWy - 2.5;
  LDz := AWz - 1.65;

  LRx := LDx * LCosY - LDy * LSinY;
  LRy := LDx * LSinY + LDy * LCosY;

  LScale := ABaseScale * ACam.Zoom;
  Result.X := AOriginX + LRx * LScale;
  Result.Y := AOriginY + (LRy * LSinP - LDz * LCosP) * LScale;
  { Orthographic painter's depth: larger = closer to viewer (drawn later). }
  Result.Depth := LRy * LCosP + LDz * LSinP;
end;

function VisibleVoxelSideFaces(const AYawDeg: Double): TVoxelVisibleFaces;
var
  LYawRad, LCosY, LSinY: Double;
begin
  LYawRad := AYawDeg * (Pi / 180.0);
  LCosY := Cos(LYawRad);
  LSinY := Sin(LYawRad);
  { Camera looks from the +Depth direction: V_xy = (sinY, cosY).
    A side face with outward normal N is visible iff dot(N, V_xy) > 0. }
  Result.ShowPosX := LSinY > 1e-6;
  Result.ShowNegX := LSinY <= 1e-6;
  Result.ShowPosY := LCosY >= -1e-6;
  Result.ShowNegY := LCosY < -1e-6;
end;

function PointInVoxelQuad(const APx, APy: Double; const AQuad: TVoxelQuad2D): Boolean;
var
  I, J: Integer;
  LCross: Double;
  LHasPos, LHasNeg: Boolean;
begin
  LHasPos := False;
  LHasNeg := False;
  for I := 0 to 3 do
  begin
    J := (I + 1) and 3;
    LCross := (AQuad[J].X - AQuad[I].X) * (APy - AQuad[I].Y) -
              (AQuad[J].Y - AQuad[I].Y) * (APx - AQuad[I].X);
    if LCross > 1e-6 then LHasPos := True
    else if LCross < -1e-6 then LHasNeg := True;
    if LHasPos and LHasNeg then Exit(False);
  end;
  Result := LHasPos or LHasNeg;
end;

function FindVoxelCellAtTime(const ASpans: TVoxelCellSpans;
  const ATimeSec: Double): TVoxelCellLookup;
var
  LLo, LHi, LMid, LN: Integer;
  LStart, LDur: Double;
begin
  Result.CellIndex := 0;
  Result.CellFrac := 0.0;
  Result.BarIndex := 0;
  LN := Length(ASpans);
  if LN <= 0 then Exit;
  if ATimeSec <= ASpans[0].StartSec then Exit;

  LLo := 0;
  LHi := LN - 1;
  while LLo < LHi do
  begin
    LMid := (LLo + LHi + 1) div 2;
    if ASpans[LMid].StartSec <= ATimeSec then
      LLo := LMid
    else
      LHi := LMid - 1;
  end;

  Result.CellIndex := LLo;
  Result.BarIndex := LLo div 8;
  LStart := ASpans[LLo].StartSec;
  LDur := ASpans[LLo].DurSec;
  if LDur <= 1e-6 then
  begin
    if (LLo + 1 < LN) and (ASpans[LLo + 1].StartSec > LStart) then
      LDur := ASpans[LLo + 1].StartSec - LStart
    else
      LDur := 0.25;
  end;
  Result.CellFrac := Max(0.0, Min(1.0, (ATimeSec - LStart) / LDur));
end;

end.
