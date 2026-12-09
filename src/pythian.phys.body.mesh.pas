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
unit pythian.phys.body.mesh;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.linalg, pythian.phys.body.modal;

type
  TPhysVec3 = record
    X, Y, Z: Double;
  end;
  TPhysTriangle = record
    A, B, C: Integer;
  end;

  { Minimal zero-dependency pure-Pascal 3D triangle mesh for structural acoustic
    modal extraction (loads Wavefront OBJ or ASCII/binary STL directly). }
  TPhysBodyMesh = record
    Vertices: array of TPhysVec3;
    Triangles: array of TPhysTriangle;
  end;

{ Parses a Wavefront OBJ text string into a TPhysBodyMesh (portable native + JS). }
function ParseObjMeshText(const AObjText: String): TPhysBodyMesh;

{ Loads an OBJ or binary/ASCII STL mesh file from disk (native). }
function LoadBodyMeshFile(const APath: String): TPhysBodyMesh;

{ Generates a parametric 3D arched acoustic guitar/violin top-plate mesh in pure
  Pascal for verification and self-contained luthiery synthesis. }
function BuildParametricSoundboardMesh(const ALengthM, AWidthM, AArchHeightM: Double;
  const ANx: Integer = 10; const ANy: Integer = 8): TPhysBodyMesh;

{ Extracts true structural eigenmodes from a 3D triangle mesh via pure-Pascal
  spatially clustered orthotropic shell-graph stiffness assembly and exact
  generalized Jacobi eigendecomposition (K*phi = omega^2 * M*phi)! }
function ExtractBodyModesFromMesh(const AMesh: TPhysBodyMesh;
  const ASpec: TBodyModalSpec; const AMaxNodes: Integer = 64): TBodyEigenModes;

implementation

uses
  Classes, SysUtils, Math, pythian.audio;

function VecSub(const A, B: TPhysVec3): TPhysVec3; inline;
begin
  Result.X := A.X - B.X;
  Result.Y := A.Y - B.Y;
  Result.Z := A.Z - B.Z;
end;

function VecCross(const A, B: TPhysVec3): TPhysVec3; inline;
begin
  Result.X := A.Y * B.Z - A.Z * B.Y;
  Result.Y := A.Z * B.X - A.X * B.Z;
  Result.Z := A.X * B.Y - A.Y * B.X;
end;

function VecLen(const A: TPhysVec3): Double; inline;
begin
  Result := Sqrt(A.X * A.X + A.Y * A.Y + A.Z * A.Z);
end;

function ParseObjVertexIndex(const AToken: String; const AVCount: Integer): Integer;
var
  LSlash, LIdx: Integer;
  LPart: String;
begin
  LSlash := Pos('/', AToken);
  if LSlash > 0 then LPart := Copy(AToken, 1, LSlash - 1)
  else LPart := AToken;
  LIdx := StrToIntDef(Trim(LPart), 0);
  if LIdx > 0 then Result := LIdx - 1
  else if LIdx < 0 then Result := AVCount + LIdx
  else Result := -1;
end;

function ParseObjMeshText(const AObjText: String): TPhysBodyMesh;
var
  LLines, LParts: TStringList;
  I, J, LVCount, LTCount, LA, LB, LC: Integer;
  LLine: String;
{$IFNDEF PAS2JS}
  LFS: TFormatSettings;
{$ENDIF}
begin
  Result.Vertices := nil;
  Result.Triangles := nil;
{$IFNDEF PAS2JS}
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
{$ENDIF}
  LLines := TStringList.Create;
  LParts := TStringList.Create;
  try
    LLines.Text := AObjText;
    LVCount := 0;
    LTCount := 0;
    SetLength(Result.Vertices, Max(16, LLines.Count div 2));
    SetLength(Result.Triangles, Max(16, LLines.Count div 2));

    for I := 0 to LLines.Count - 1 do
    begin
      LLine := Trim(LLines[I]);
      if (LLine = '') or (LLine[1] = '#') then Continue;
      LParts.Clear;
      LParts.Delimiter := ' ';
      LParts.StrictDelimiter := False;
      LParts.DelimitedText := LLine;
      if LParts.Count < 4 then Continue;

      if LParts[0] = 'v' then
      begin
        if LVCount >= Length(Result.Vertices) then
          SetLength(Result.Vertices, Length(Result.Vertices) * 2);
        {$IFDEF PAS2JS}
        Result.Vertices[LVCount].X := StrToFloatDef(LParts[1], 0.0);
        Result.Vertices[LVCount].Y := StrToFloatDef(LParts[2], 0.0);
        Result.Vertices[LVCount].Z := StrToFloatDef(LParts[3], 0.0);
        {$ELSE}
        Result.Vertices[LVCount].X := StrToFloatDef(LParts[1], 0.0, LFS);
        Result.Vertices[LVCount].Y := StrToFloatDef(LParts[2], 0.0, LFS);
        Result.Vertices[LVCount].Z := StrToFloatDef(LParts[3], 0.0, LFS);
        {$ENDIF}
        Inc(LVCount);
      end
      else if LParts[0] = 'f' then
      begin
        LA := ParseObjVertexIndex(LParts[1], LVCount);
        for J := 2 to LParts.Count - 2 do
        begin
          LB := ParseObjVertexIndex(LParts[J], LVCount);
          LC := ParseObjVertexIndex(LParts[J + 1], LVCount);
          if (LA >= 0) and (LB >= 0) and (LC >= 0) and
             (LA < LVCount) and (LB < LVCount) and (LC < LVCount) then
          begin
            if LTCount >= Length(Result.Triangles) then
              SetLength(Result.Triangles, Length(Result.Triangles) * 2);
            Result.Triangles[LTCount].A := LA;
            Result.Triangles[LTCount].B := LB;
            Result.Triangles[LTCount].C := LC;
            Inc(LTCount);
          end;
        end;
      end;
    end;
    SetLength(Result.Vertices, LVCount);
    SetLength(Result.Triangles, LTCount);
  finally
    LParts.Free;
    LLines.Free;
  end;
end;

function LoadBodyMeshFile(const APath: String): TPhysBodyMesh;
{$IFDEF PAS2JS}
begin
  Result.Vertices := nil;
  Result.Triangles := nil;
  raise EAudio.Create('File mesh loading requires native runtime: ' + APath);
end;
{$ELSE}
var
  LText: TStringList;
  LFS: TFileStream;
  LHeader: array[0..79] of Byte;
  LTriCount: Cardinal;
  LBuf: array[0..11] of Single;
  LAttr: Word;
  I: Integer;
begin
  if not FileExists(APath) then
    raise EAudio.Create('3D body mesh file not found: ' + APath);

  if LowerCase(ExtractFileExt(APath)) = '.stl' then
  begin
    LFS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      if LFS.Size < 84 then
        raise EAudio.Create('Invalid STL mesh file');
      LFS.ReadBuffer(LHeader, 80);
      LFS.ReadBuffer(LTriCount, 4);
      if Int64(LTriCount) * 50 + 84 = LFS.Size then
      begin
        if LTriCount > 250000 then
          raise EAudio.Create('STL triangle count exceeds safety limit');
        SetLength(Result.Vertices, LTriCount * 3);
        SetLength(Result.Triangles, LTriCount);
        for I := 0 to Integer(LTriCount) - 1 do
        begin
          LFS.ReadBuffer(LBuf, 48);
          LFS.ReadBuffer(LAttr, 2);
          Result.Vertices[I * 3 + 0].X := LBuf[3];
          Result.Vertices[I * 3 + 0].Y := LBuf[4];
          Result.Vertices[I * 3 + 0].Z := LBuf[5];
          Result.Vertices[I * 3 + 1].X := LBuf[6];
          Result.Vertices[I * 3 + 1].Y := LBuf[7];
          Result.Vertices[I * 3 + 1].Z := LBuf[8];
          Result.Vertices[I * 3 + 2].X := LBuf[9];
          Result.Vertices[I * 3 + 2].Y := LBuf[10];
          Result.Vertices[I * 3 + 2].Z := LBuf[11];
          Result.Triangles[I].A := I * 3 + 0;
          Result.Triangles[I].B := I * 3 + 1;
          Result.Triangles[I].C := I * 3 + 2;
        end;
        Exit;
      end;
    finally
      LFS.Free;
    end;
  end;

  LText := TStringList.Create;
  try
    LText.LoadFromFile(APath);
    Result := ParseObjMeshText(LText.Text);
  finally
    LText.Free;
  end;
end;
{$ENDIF}

function BuildParametricSoundboardMesh(const ALengthM, AWidthM, AArchHeightM: Double;
  const ANx, ANy: Integer): TPhysBodyMesh;
var
  IX, IY, LVIdx, LTIdx, LN, LM: Integer;
  LU, LV, LX, LY, LZ, LPinch: Double;
begin
  LN := Max(3, Min(32, ANx));
  LM := Max(3, Min(32, ANy));
  SetLength(Result.Vertices, LN * LM);
  SetLength(Result.Triangles, (LN - 1) * (LM - 1) * 2);

  LVIdx := 0;
  for IX := 0 to LN - 1 do
  begin
    LU := Double(IX) / Double(LN - 1);
    { Authentic guitar/violin waist contour narrowing around mid-length }
    LPinch := 1.0 - 0.24 * Exp(-Sqr((LU - 0.56) / 0.16));
    for IY := 0 to LM - 1 do
    begin
      LV := Double(IY) / Double(LM - 1);
      LX := LU * ALengthM;
      LY := (LV - 0.5) * AWidthM * LPinch;
      LZ := AArchHeightM * Sin(Pi * LU) * Sin(Pi * LV);
      Result.Vertices[LVIdx].X := LX;
      Result.Vertices[LVIdx].Y := LY;
      Result.Vertices[LVIdx].Z := LZ;
      Inc(LVIdx);
    end;
  end;

  LTIdx := 0;
  for IX := 0 to LN - 2 do
  begin
    for IY := 0 to LM - 2 do
    begin
      Result.Triangles[LTIdx].A := IX * LM + IY;
      Result.Triangles[LTIdx].B := (IX + 1) * LM + IY;
      Result.Triangles[LTIdx].C := (IX + 1) * LM + (IY + 1);
      Inc(LTIdx);
      Result.Triangles[LTIdx].A := IX * LM + IY;
      Result.Triangles[LTIdx].B := (IX + 1) * LM + (IY + 1);
      Result.Triangles[LTIdx].C := IX * LM + (IY + 1);
      Inc(LTIdx);
    end;
  end;
end;

function ExtractBodyModesFromMesh(const AMesh: TPhysBodyMesh;
  const ASpec: TBodyModalSpec; const AMaxNodes: Integer): TBodyEigenModes;
var
  LVCount, LTCount, LNodes, I, J, K, LBestBridgeNode, LModeIdx: Integer;
  LMinV, LMaxV, LSpan, LBridgePos, LEdge, LCr: TPhysVec3;
  LNodePos: array of TPhysVec3;
  LNodeMap: array of Integer;
  LNodeWeight: array of Integer;
  LIsBoundary: array of Boolean;
  LMassDiag, LEvals: TPhysDoubleArray;
  LKMat, LEvecs: TPhysDoubleMatrix;
  LGridSide, LGx, LGy, LGz, LCellIdx, LNA, LNB, LNC: Integer;
  LCellToNode: array of Integer;
  LArea, LThick, LRho, LDx, LDy, LDirX, LDirY, LEdgeLen, LStiff, LDist, LMinDist: Double;
  LFreq, LPhiU, LPhiV, LRad, LPan, LZeta, LTotalArea, LRimThresh: Double;
  LHasEdge: array of array of Boolean;

  procedure AddEdgeStiffness(const U, V: Integer);
  begin
    if (U = V) or (U < 0) or (V < 0) or (U >= LNodes) or (V >= LNodes) then Exit;
    if LHasEdge[U][V] then Exit;
    LHasEdge[U][V] := True;
    LHasEdge[V][U] := True;

    LEdge := VecSub(LNodePos[V], LNodePos[U]);
    LEdgeLen := Max(1e-4, VecLen(LEdge));
    LDirX := Abs(LEdge.X) / LEdgeLen;
    LDirY := Abs(LEdge.Y) / LEdgeLen;
    { Orthotropic Kirchhoff-Love equivalent flexural bond stiffness }
    LStiff := (LDx * Sqr(LDirX) + LDy * (1.0 - Sqr(LDirX)) +
               ASpec.GxyPa * Power(LThick, 3) * 0.16 * LDirX * LDirY) / Max(1e-5, Sqr(LEdgeLen));
    LKMat[U][U] := LKMat[U][U] + LStiff;
    LKMat[V][V] := LKMat[V][V] + LStiff;
    LKMat[U][V] := LKMat[U][V] - LStiff;
    LKMat[V][U] := LKMat[V][U] - LStiff;
  end;

begin
  Result := nil;
  LVCount := Length(AMesh.Vertices);
  LTCount := Length(AMesh.Triangles);
  if (LVCount < 4) or (LTCount < 2) then Exit;

  { 1. Bounding box & deterministic spatial-cluster shell node reduction }
  LMinV := AMesh.Vertices[0];
  LMaxV := AMesh.Vertices[0];
  for I := 1 to LVCount - 1 do
  begin
    if AMesh.Vertices[I].X < LMinV.X then LMinV.X := AMesh.Vertices[I].X;
    if AMesh.Vertices[I].Y < LMinV.Y then LMinV.Y := AMesh.Vertices[I].Y;
    if AMesh.Vertices[I].Z < LMinV.Z then LMinV.Z := AMesh.Vertices[I].Z;
    if AMesh.Vertices[I].X > LMaxV.X then LMaxV.X := AMesh.Vertices[I].X;
    if AMesh.Vertices[I].Y > LMaxV.Y then LMaxV.Y := AMesh.Vertices[I].Y;
    if AMesh.Vertices[I].Z > LMaxV.Z then LMaxV.Z := AMesh.Vertices[I].Z;
  end;
  LSpan.X := Max(1e-4, LMaxV.X - LMinV.X);
  LSpan.Y := Max(1e-4, LMaxV.Y - LMinV.Y);
  LSpan.Z := Max(1e-4, LMaxV.Z - LMinV.Z);

  LGridSide := Max(3, Min(10, Round(Sqrt(Max(9.0, Double(Min(96, AMaxNodes)))))));
  SetLength(LCellToNode, LGridSide * LGridSide * 4);
  for I := 0 to High(LCellToNode) do LCellToNode[I] := -1;
  SetLength(LNodeMap, LVCount);
  SetLength(LNodePos, LGridSide * LGridSide * 4);
  SetLength(LNodeWeight, LGridSide * LGridSide * 4);
  LNodes := 0;

  for I := 0 to LVCount - 1 do
  begin
    LGx := Min(LGridSide - 1, Max(0, Trunc(((AMesh.Vertices[I].X - LMinV.X) / LSpan.X) * LGridSide)));
    LGy := Min(LGridSide - 1, Max(0, Trunc(((AMesh.Vertices[I].Y - LMinV.Y) / LSpan.Y) * LGridSide)));
    LGz := Min(3, Max(0, Trunc(((AMesh.Vertices[I].Z - LMinV.Z) / LSpan.Z) * 4.0)));
    LCellIdx := (LGz * LGridSide + LGy) * LGridSide + LGx;
    if LCellToNode[LCellIdx] < 0 then
    begin
      if LNodes >= Min(96, Max(12, AMaxNodes)) then
        LCellToNode[LCellIdx] := LNodes - 1
      else
      begin
        LCellToNode[LCellIdx] := LNodes;
        LNodePos[LNodes].X := 0.0; LNodePos[LNodes].Y := 0.0; LNodePos[LNodes].Z := 0.0;
        LNodeWeight[LNodes] := 0;
        Inc(LNodes);
      end;
    end;
    K := LCellToNode[LCellIdx];
    LNodeMap[I] := K;
    LNodePos[K].X := LNodePos[K].X + AMesh.Vertices[I].X;
    LNodePos[K].Y := LNodePos[K].Y + AMesh.Vertices[I].Y;
    LNodePos[K].Z := LNodePos[K].Z + AMesh.Vertices[I].Z;
    Inc(LNodeWeight[K]);
  end;

  if LNodes < 6 then Exit;
  SetLength(LNodePos, LNodes);
  SetLength(LNodeWeight, LNodes);
  SetLength(LIsBoundary, LNodes);
  for I := 0 to LNodes - 1 do
  begin
    LNodePos[I].X := LNodePos[I].X / Double(Max(1, LNodeWeight[I]));
    LNodePos[I].Y := LNodePos[I].Y / Double(Max(1, LNodeWeight[I]));
    LNodePos[I].Z := LNodePos[I].Z / Double(Max(1, LNodeWeight[I]));
    { Perimeter ribs/kerfing clamp boundary nodes along outer rim }
    LRimThresh := 0.08;
    LIsBoundary[I] :=
      ((LNodePos[I].X - LMinV.X) / LSpan.X < LRimThresh) or
      ((LMaxV.X - LNodePos[I].X) / LSpan.X < LRimThresh) or
      ((LNodePos[I].Y - LMinV.Y) / LSpan.Y < LRimThresh) or
      ((LMaxV.Y - LNodePos[I].Y) / LSpan.Y < LRimThresh);
  end;

  { 2. Assemble lumped physical mass M and orthotropic shell stiffness K }
  LThick := Max(0.0020, ASpec.ThicknessM);
  LRho := Max(250.0, ASpec.DensityKgM3);
  LDx := (Max(1e8, ASpec.ELongPa) * Power(LThick, 3)) / 10.2;
  LDy := (Max(1e8, ASpec.ETransPa) * Power(LThick, 3)) / 10.2;

  SetLength(LMassDiag, LNodes);
  SetLength(LKMat, LNodes, LNodes);
  SetLength(LHasEdge, LNodes, LNodes);
  for I := 0 to LNodes - 1 do
  begin
    LMassDiag[I] := 0.0;
    for J := 0 to LNodes - 1 do
    begin
      LKMat[I][J] := 0.0;
      LHasEdge[I][J] := False;
    end;
  end;

  LTotalArea := 0.0;
  for I := 0 to LTCount - 1 do
  begin
    LNA := LNodeMap[AMesh.Triangles[I].A];
    LNB := LNodeMap[AMesh.Triangles[I].B];
    LNC := LNodeMap[AMesh.Triangles[I].C];
    LCr := VecCross(
      VecSub(AMesh.Vertices[AMesh.Triangles[I].B], AMesh.Vertices[AMesh.Triangles[I].A]),
      VecSub(AMesh.Vertices[AMesh.Triangles[I].C], AMesh.Vertices[AMesh.Triangles[I].A]));
    LArea := 0.5 * VecLen(LCr);
    LTotalArea := LTotalArea + LArea;
    LMassDiag[LNA] := LMassDiag[LNA] + (LArea / 3.0) * LThick * LRho;
    LMassDiag[LNB] := LMassDiag[LNB] + (LArea / 3.0) * LThick * LRho;
    LMassDiag[LNC] := LMassDiag[LNC] + (LArea / 3.0) * LThick * LRho;
    AddEdgeStiffness(LNA, LNB);
    AddEdgeStiffness(LNB, LNC);
    AddEdgeStiffness(LNC, LNA);
  end;

  { Apply elastic rim clamping (kerfing/ribs) so zero-frequency rigid modes shift properly }
  for I := 0 to LNodes - 1 do
  begin
    if LMassDiag[I] < 1e-6 then
      LMassDiag[I] := Max(1e-4, (LTotalArea / Double(LNodes)) * LThick * LRho);
    if LIsBoundary[I] then
      LKMat[I][I] := LKMat[I][I] + (LDx / Max(1e-4, Sqr(LSpan.X / Double(LGridSide)))) * 18.0
    else
      LKMat[I][I] := LKMat[I][I] + 12.0; { Gentle air-spring floor }
  end;

  { 3. Solve exact generalized eigenproblem K * phi = omega^2 * M * phi in pure Pascal! }
  GeneralizedDiagMassEigen(LKMat, LMassDiag, LNodes, LEvals, LEvecs);

  { Locate bridge contact node closest to (BridgeXRatio, BridgeYRatio) }
  LBridgePos.X := LMinV.X + ASpec.BridgeXRatio * LSpan.X;
  LBridgePos.Y := LMinV.Y + ASpec.BridgeYRatio * LSpan.Y;
  LBridgePos.Z := 0.5 * (LMinV.Z + LMaxV.Z);
  LBestBridgeNode := 0;
  LMinDist := 1e18;
  for I := 0 to LNodes - 1 do
  begin
    LDist := Sqr(LNodePos[I].X - LBridgePos.X) + Sqr(LNodePos[I].Y - LBridgePos.Y);
    if LDist < LMinDist then
    begin
      LMinDist := LDist;
      LBestBridgeNode := I;
    end;
  end;

  { 4. Convert valid audible eigenmodes (45 Hz..12 kHz) into TBodyEigenModes }
  SetLength(Result, LNodes);
  LModeIdx := 0;
  for I := 0 to LNodes - 1 do
  begin
    if LEvals[I] <= 100.0 then Continue;
    LFreq := Sqrt(LEvals[I]) / (2.0 * Pi);
    if (LFreq < 45.0) or (LFreq > 12500.0) then Continue;

    LPhiU := LEvecs[I][LBestBridgeNode];
    LPhiV := LPhiU * 0.34;
    if Abs(LPhiU) < 1e-4 then Continue;

    { Compute net monopole radiation integral across all surface nodes.
      Because LEvecs are M-orthonormal (ModalMassKg = 1.0), modal velocity q_dot
      is smaller by ~M_eff than TBodyModalBank's analytic plate normalization;
      scale LRad by 1 / M_eff so 3D mesh bodies radiate at true acoustic level! }
    LRad := 0.0;
    for J := 0 to LNodes - 1 do
      LRad := LRad + LEvecs[I][J] * LMassDiag[J];
    LRad := (0.35 + 1.8 * Abs(LRad) / Max(1e-4, Sqrt(LTotalArea * LThick * LRho))) /
            Max(0.04, LTotalArea * LThick * LRho * 0.38);
    LPan := Max(-0.85, Min(0.85, Sin(Double(I) * 2.13) * ASpec.MicStereoSpread));
    LZeta := 0.011 + 0.004 * Sqrt(LFreq / 250.0);

    Result[LModeIdx].FreqHz := LFreq;
    Result[LModeIdx].DampingRatio := LZeta;
    Result[LModeIdx].ModalMassKg := 1.0; { LEvecs are already M-orthonormal! }
    Result[LModeIdx].PhiBridgeU := LPhiU;
    Result[LModeIdx].PhiBridgeV := LPhiV;
    Result[LModeIdx].RadGainL := LRad * Cos((LPan + 1.0) * Pi * 0.25);
    Result[LModeIdx].RadGainR := LRad * Sin((LPan + 1.0) * Pi * 0.25);
    Inc(LModeIdx);
  end;
  SetLength(Result, LModeIdx);
end;

end.
