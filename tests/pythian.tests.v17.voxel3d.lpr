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
program pythian.tests.v17.voxel3d;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.studio.voxel3d.math;

procedure Require(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AMsg);
    Halt(1);
  end;
end;

procedure TestVariableTempoLookup;
var
  LSpans: TVoxelCellSpans;
  LLook: TVoxelCellLookup;
  I: Integer;
  LT, LDur: Double;
begin
  { 24 cells: bar 0 slow (0.30s/cell), bar 1 medium (0.25s/cell), bar 2 fast (0.20s/cell) }
  SetLength(LSpans, 24);
  LT := 0.0;
  for I := 0 to 23 do
  begin
    if I < 8 then LDur := 0.30
    else if I < 16 then LDur := 0.25
    else LDur := 0.20;
    LSpans[I].StartSec := LT;
    LSpans[I].DurSec := LDur;
    LT := LT + LDur;
  end;

  { Pre-start clamps cleanly }
  LLook := FindVoxelCellAtTime(LSpans, -0.5);
  Require((LLook.CellIndex = 0) and (LLook.CellFrac = 0.0) and (LLook.BarIndex = 0),
    'Negative time must clamp to cell 0');

  { Midpoint of cell 4 (bar 0: 4*0.30 + 0.15 = 1.35s) }
  LLook := FindVoxelCellAtTime(LSpans, 1.35);
  Require((LLook.CellIndex = 4) and (LLook.BarIndex = 0) and (Abs(LLook.CellFrac - 0.5) < 0.01),
    'Slow bar midpoint lookup failed');

  { Exact start of bar 1 (cell 8: 8*0.30 = 2.40s) }
  LLook := FindVoxelCellAtTime(LSpans, 2.40);
  Require((LLook.CellIndex = 8) and (LLook.BarIndex = 1) and (Abs(LLook.CellFrac) < 0.01),
    'Bar 1 boundary lookup failed');

  { Quarter into cell 20 (bar 2: 2.40 + 2.00 + 4*0.20 + 0.05 = 5.25s) }
  LLook := FindVoxelCellAtTime(LSpans, 5.25);
  Require((LLook.CellIndex = 20) and (LLook.BarIndex = 2) and (Abs(LLook.CellFrac - 0.25) < 0.01),
    'Fast bar variable-tempo lookup failed');

  { Past end clamps cleanly to final cell }
  LLook := FindVoxelCellAtTime(LSpans, 99.0);
  Require((LLook.CellIndex = 23) and (LLook.BarIndex = 2) and (Abs(LLook.CellFrac - 1.0) < 0.01),
    'Past-end time must clamp to final cell');
end;

procedure TestProjectionAndFaces;
var
  LCam: TVoxelCamera;
  PBot, PTop, PBack, PFront: TVoxelProjected;
  LF: TVoxelVisibleFaces;
begin
  LCam := DefaultVoxelCamera;
  PBot := ProjectVoxelPoint(12.0, 2.5, 0.0, LCam, 400.0, 300.0, 18.0);
  PTop := ProjectVoxelPoint(12.0, 2.5, 3.0, LCam, 400.0, 300.0, 18.0);
  Require(PTop.Y < PBot.Y - 20.0, 'Higher Z must project higher on screen (smaller Y)');
  Require(PTop.Depth > PBot.Depth, 'Higher Z must have larger painter depth from elevated camera');

  PBack := ProjectVoxelPoint(12.0, 0.0, 1.0, LCam, 400.0, 300.0, 18.0);
  PFront := ProjectVoxelPoint(12.0, 5.0, 1.0, LCam, 400.0, 300.0, 18.0);
  Require(PFront.Depth > PBack.Depth, 'Front lane (+Y) must sort in front of back lane (-Y) at default yaw');

  { Visible face parity across quadrants }
  LF := VisibleVoxelSideFaces(-30.0);
  Require(LF.ShowNegX and (not LF.ShowPosX) and LF.ShowPosY and (not LF.ShowNegY),
    'Yaw -30 deg must show -X and +Y side faces');

  LF := VisibleVoxelSideFaces(35.0);
  Require(LF.ShowPosX and (not LF.ShowNegX) and LF.ShowPosY and (not LF.ShowNegY),
    'Yaw +35 deg must show +X and +Y side faces');

  LF := VisibleVoxelSideFaces(145.0);
  Require(LF.ShowPosX and LF.ShowNegY, 'Yaw +145 deg must flip to +X and -Y side faces');

  LCam.PitchDeg := 99.0;
  LCam.Zoom := 9.0;
  LCam.YawDeg := 220.0;
  ClampVoxelCamera(LCam, 64.0);
  Require((LCam.PitchDeg <= 68.0) and (LCam.Zoom <= 2.50) and (LCam.YawDeg >= -180.0) and (LCam.YawDeg <= 180.0),
    'ClampVoxelCamera must enforce bounds and wrap yaw');
end;

procedure TestQuadHitTest;
var
  Q, QRev: TVoxelQuad2D;
begin
  { Isometric diamond centered at (100, 100) }
  Q[0].X := 100; Q[0].Y := 80;
  Q[1].X := 130; Q[1].Y := 100;
  Q[2].X := 100; Q[2].Y := 120;
  Q[3].X := 70;  Q[3].Y := 100;
  Require(PointInVoxelQuad(100, 100, Q), 'Center must hit diamond quad');
  Require(PointInVoxelQuad(112, 104, Q), 'Interior point must hit diamond quad');
  Require(not PointInVoxelQuad(125, 82, Q), 'Corner outside diamond must miss');
  Require(not PointInVoxelQuad(40, 100, Q), 'Far outside point must miss');

  { Reversed winding order must behave identically }
  QRev[0] := Q[3]; QRev[1] := Q[2]; QRev[2] := Q[1]; QRev[3] := Q[0];
  Require(PointInVoxelQuad(100, 100, QRev), 'Reversed winding interior must still hit');
  Require(not PointInVoxelQuad(125, 82, QRev), 'Reversed winding exterior must still miss');
end;

begin
  TestVariableTempoLookup;
  TestProjectionAndFaces;
  TestQuadHitTest;
  WriteLn('PASS: pythian.tests.v17.voxel3d');
end.
