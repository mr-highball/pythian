(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.linalg;

{$mode delphi}
{$H+}

interface

type
  TPhysDoubleArray = array of Double;
  TPhysDoubleMatrix = array of TPhysDoubleArray;

  { Zero-allocation banded pentadiagonal LU solver for semi-implicit Euler-Bernoulli
    stiff string PDEs: A[i,i-2]=E[i], A[i,i-1]=D[i], A[i,i]=C[i],
    A[i,i+1]=B[i], A[i,i+2]=A[i]. Factorized once; O(N) solve per audio step. }
  TBanded5Solver = record
    Size: Integer;
    { Pre-factored L (unit diagonal, subdiagonals L1, L2) and U (U0, U1, U2) }
    L1, L2: TPhysDoubleArray;
    U0, U1, U2: TPhysDoubleArray;
    InvU0: TPhysDoubleArray;
    WorkY: TPhysDoubleArray;
    Factorized: Boolean;
    procedure Init(const ASize: Integer);
    procedure Factorize(const ASub2, ASub1, ADiag, ASup1, ASup2: TPhysDoubleArray);
    procedure Solve(const ARhs: TPhysDoubleArray; var ASol: TPhysDoubleArray);
    { Two independent right hand sides, with distinct solution arrays. }
    procedure SolvePair(const ARhsU, ARhsV: array of Double;
      var AU, AV: array of Double);
    { Two polarization pairs share one forward/back substitution.
      Each column follows the same operation order as SolvePair. }
    procedure SolveFour(const A, B, C, D: array of Double;
      var X, Y, Z, W: array of Double);
  end;

  { Zero-allocation tridiagonal Thomas solver for 2nd-order torsional / 1D wave PDEs }
  TTridiagSolver = record
    Size: Integer;
    L1, U0, U1, InvU0, WorkY: TPhysDoubleArray;
    Factorized: Boolean;
    procedure Init(const ASize: Integer);
    procedure Factorize(const ASub1, ADiag, ASup1: TPhysDoubleArray);
    procedure Solve(const ARhs: TPhysDoubleArray; var ASol: TPhysDoubleArray);
  end;

{ Computes all eigenvalues and orthonormal eigenvectors of a dense symmetric N x N
  matrix via cyclic Jacobi rotations (pure Pascal, guaranteed convergence).
  Output eigenvalues are sorted ascending; Eigenvectors[col][row] stores column col. }
procedure DenseSymmetricEigen(const AMatrix: TPhysDoubleMatrix; const ASize: Integer;
  out AEigenvalues: TPhysDoubleArray; out AEigenvectors: TPhysDoubleMatrix;
  const AMaxSweeps: Integer = 48; const ATolerance: Double = 1e-12);

{ Solves generalized symmetric positive-definite eigenproblem K*phi = lambda*M*phi
  for lumped diagonal mass vector AMassDiag[0..N-1] > 0.
  Returns ascending eigenvalues lambda = omega^2 and M-orthonormal mode shapes
  (phi_i^T * M * phi_j = delta_ij) in AEigenvectors[mode][dof]. }
procedure GeneralizedDiagMassEigen(const AStiffness: TPhysDoubleMatrix;
  const AMassDiag: TPhysDoubleArray; const ASize: Integer;
  out AEigenvalues: TPhysDoubleArray; out AEigenvectors: TPhysDoubleMatrix);

{ 4-point cubic Lagrange spatial interpolation weights for continuous sub-grid
  coordinates x / h (gives exact C1-smooth sub-grid stopping and pickup readout). }
procedure CubicLagrangeWeights(const AFracIndex: Double; const AGridSize: Integer;
  out ABaseIndex: Integer; out AW0, AW1, AW2, AW3: Double);

implementation

uses
  Math, pythian.audio;

procedure TBanded5Solver.Init(const ASize: Integer);
begin
  Size := ASize;
  SetLength(L1, ASize);
  SetLength(L2, ASize);
  SetLength(U0, ASize);
  SetLength(U1, ASize);
  SetLength(U2, ASize);
  SetLength(InvU0, ASize);
  SetLength(WorkY, ASize);
  Factorized := False;
end;

procedure TBanded5Solver.Factorize(const ASub2, ASub1, ADiag, ASup1, ASup2: TPhysDoubleArray);
var
  I: Integer;
  LPivot: Double;
begin
  if Size < 1 then
    raise EAudio.Create('Banded5 solver requires positive size');
  for I := 0 to Size - 1 do
  begin
    L1[I] := 0.0;
    L2[I] := 0.0;
    U0[I] := 0.0;
    U1[I] := 0.0;
    U2[I] := 0.0;
  end;

  for I := 0 to Size - 1 do
  begin
    if I >= 2 then
      L2[I] := ASub2[I] * InvU0[I - 2];

    if I >= 1 then
    begin
      if I >= 2 then
        L1[I] := (ASub1[I] - L2[I] * U1[I - 2]) * InvU0[I - 1]
      else
        L1[I] := ASub1[I] * InvU0[I - 1];
    end;

    LPivot := ADiag[I];
    if I >= 1 then
      LPivot := LPivot - L1[I] * U1[I - 1];
    if I >= 2 then
      LPivot := LPivot - L2[I] * U2[I - 2];
    if Abs(LPivot) < 1e-30 then
      raise EAudio.Create('Singular pivot in pentadiagonal banded factorization');
    U0[I] := LPivot;
    InvU0[I] := 1.0 / LPivot;

    if I + 1 < Size then
    begin
      if I >= 1 then
        U1[I] := ASup1[I] - L1[I] * U2[I - 1]
      else
        U1[I] := ASup1[I];
    end;

    if I + 2 < Size then
      U2[I] := ASup2[I];
  end;
  Factorized := True;
end;

procedure TBanded5Solver.Solve(const ARhs: TPhysDoubleArray; var ASol: TPhysDoubleArray);
var
  I: Integer;
  LSum: Double;
begin
  { Forward substitution: L * y = b }
  WorkY[0] := ARhs[0];
  if Size > 1 then
    WorkY[1] := ARhs[1] - L1[1] * WorkY[0];
  for I := 2 to Size - 1 do
    WorkY[I] := ARhs[I] - L1[I] * WorkY[I - 1] - L2[I] * WorkY[I - 2];

  { Back substitution: U * x = y }
  ASol[Size - 1] := WorkY[Size - 1] * InvU0[Size - 1];
  if Size > 1 then
    ASol[Size - 2] := (WorkY[Size - 2] - U1[Size - 2] * ASol[Size - 1]) * InvU0[Size - 2];
  for I := Size - 3 downto 0 do
  begin
    LSum := WorkY[I] - U1[I] * ASol[I + 1] - U2[I] * ASol[I + 2];
    ASol[I] := LSum * InvU0[I];
  end;
end;

procedure TBanded5Solver.SolvePair(const ARhsU, ARhsV: array of Double;
  var AU, AV: array of Double);
  { Supply each band as an open array. The native compiler receives
    the bounds once and can check each access without a runtime call. }
  procedure Substitute(const AFirst, ASecond, BFirst, BSecond, AInv: array of Double);
  var
    I: Integer;
    LU1, LU2, LV1, LV2, LU, LV: Double;
  begin
    LU2 := ARhsU[0];
    LV2 := ARhsV[0];
    AU[0] := LU2;
    AV[0] := LV2;
    if Size > 1 then
    begin
      LU1 := ARhsU[1] - AFirst[1] * LU2;
      LV1 := ARhsV[1] - AFirst[1] * LV2;
      AU[1] := LU1;
      AV[1] := LV1;
    end;
    for I := 2 to Size - 1 do
    begin
      LU := ARhsU[I] - AFirst[I] * LU1 - ASecond[I] * LU2;
      LV := ARhsV[I] - AFirst[I] * LV1 - ASecond[I] * LV2;
      AU[I] := LU;
      AV[I] := LV;
      LU2 := LU1; LU1 := LU;
      LV2 := LV1; LV1 := LV;
    end;
    LU2 := AU[Size - 1] * AInv[Size - 1];
    LV2 := AV[Size - 1] * AInv[Size - 1];
    AU[Size - 1] := LU2;
    AV[Size - 1] := LV2;
    if Size > 1 then
    begin
      I := Size - 2;
      LU1 := (AU[I] - BFirst[I] * LU2) * AInv[I];
      LV1 := (AV[I] - BFirst[I] * LV2) * AInv[I];
      AU[I] := LU1;
      AV[I] := LV1;
    end;
    for I := Size - 3 downto 0 do
    begin
      LU := (AU[I] - BFirst[I] * LU1 - BSecond[I] * LU2) * AInv[I];
      LV := (AV[I] - BFirst[I] * LV1 - BSecond[I] * LV2) * AInv[I];
      AU[I] := LU;
      AV[I] := LV;
      LU2 := LU1; LU1 := LU;
      LV2 := LV1; LV1 := LV;
    end;
  end;
begin
  Substitute(L1, L2, U1, U2, InvU0);
end;

procedure TBanded5Solver.SolveFour(const A, B, C, D: array of Double;
  var X, Y, Z, W: array of Double);
var
  I: Integer;
  X1, Y1, Z1, W1, X2, Y2, Z2, W2, LFirst, LSecond, LInv: Double;
begin
  X2 := A[0]; Y2 := B[0]; Z2 := C[0]; W2 := D[0];
  X[0] := X2; Y[0] := Y2; Z[0] := Z2; W[0] := W2;
  if Size > 1 then
  begin
    LFirst := L1[1];
    X1 := A[1] - LFirst * X2;
    Y1 := B[1] - LFirst * Y2;
    Z1 := C[1] - LFirst * Z2;
    W1 := D[1] - LFirst * W2;
    X[1] := X1; Y[1] := Y1; Z[1] := Z1; W[1] := W1;
  end;
  for I := 2 to Size - 1 do
  begin
    LFirst := L1[I]; LSecond := L2[I];
    X[I] := A[I] - LFirst * X1 - LSecond * X2;
    Y[I] := B[I] - LFirst * Y1 - LSecond * Y2;
    Z[I] := C[I] - LFirst * Z1 - LSecond * Z2;
    W[I] := D[I] - LFirst * W1 - LSecond * W2;
    X2 := X1; Y2 := Y1; Z2 := Z1; W2 := W1;
    X1 := X[I]; Y1 := Y[I]; Z1 := Z[I]; W1 := W[I];
  end;
  I := Size - 1;
  LInv := InvU0[I];
  X2 := X[I] * LInv; Y2 := Y[I] * LInv;
  Z2 := Z[I] * LInv; W2 := W[I] * LInv;
  X[I] := X2; Y[I] := Y2; Z[I] := Z2; W[I] := W2;
  if Size > 1 then
  begin
    I := Size - 2;
    LFirst := U1[I]; LInv := InvU0[I];
    X1 := (X[I] - LFirst * X2) * LInv;
    Y1 := (Y[I] - LFirst * Y2) * LInv;
    Z1 := (Z[I] - LFirst * Z2) * LInv;
    W1 := (W[I] - LFirst * W2) * LInv;
    X[I] := X1; Y[I] := Y1; Z[I] := Z1; W[I] := W1;
  end;
  for I := Size - 3 downto 0 do
  begin
    LFirst := U1[I]; LSecond := U2[I]; LInv := InvU0[I];
    X[I] := (X[I] - LFirst * X1 - LSecond * X2) * LInv;
    Y[I] := (Y[I] - LFirst * Y1 - LSecond * Y2) * LInv;
    Z[I] := (Z[I] - LFirst * Z1 - LSecond * Z2) * LInv;
    W[I] := (W[I] - LFirst * W1 - LSecond * W2) * LInv;
    X2 := X1; Y2 := Y1; Z2 := Z1; W2 := W1;
    X1 := X[I]; Y1 := Y[I]; Z1 := Z[I]; W1 := W[I];
  end;
end;

procedure TTridiagSolver.Init(const ASize: Integer);
begin
  Size := ASize;
  SetLength(L1, ASize);
  SetLength(U0, ASize);
  SetLength(U1, ASize);
  SetLength(InvU0, ASize);
  SetLength(WorkY, ASize);
  Factorized := False;
end;

procedure TTridiagSolver.Factorize(const ASub1, ADiag, ASup1: TPhysDoubleArray);
var
  I: Integer;
  LPivot: Double;
begin
  if Size < 1 then
    raise EAudio.Create('Tridiagonal solver requires positive size');
  L1[0] := 0.0;
  LPivot := ADiag[0];
  if Abs(LPivot) < 1e-30 then
    raise EAudio.Create('Singular tridiagonal pivot');
  U0[0] := LPivot;
  InvU0[0] := 1.0 / LPivot;
  if Size > 1 then
    U1[0] := ASup1[0]
  else
    U1[0] := 0.0;

  for I := 1 to Size - 1 do
  begin
    L1[I] := ASub1[I] * InvU0[I - 1];
    LPivot := ADiag[I] - L1[I] * U1[I - 1];
    if Abs(LPivot) < 1e-30 then
      raise EAudio.Create('Singular tridiagonal pivot');
    U0[I] := LPivot;
    InvU0[I] := 1.0 / LPivot;
    if I + 1 < Size then
      U1[I] := ASup1[I]
    else
      U1[I] := 0.0;
  end;
  Factorized := True;
end;

procedure TTridiagSolver.Solve(const ARhs: TPhysDoubleArray; var ASol: TPhysDoubleArray);
var
  I: Integer;
begin
  WorkY[0] := ARhs[0];
  for I := 1 to Size - 1 do
    WorkY[I] := ARhs[I] - L1[I] * WorkY[I - 1];
  ASol[Size - 1] := WorkY[Size - 1] * InvU0[Size - 1];
  for I := Size - 2 downto 0 do
    ASol[I] := (WorkY[I] - U1[I] * ASol[I + 1]) * InvU0[I];
end;

procedure DenseSymmetricEigen(const AMatrix: TPhysDoubleMatrix; const ASize: Integer;
  out AEigenvalues: TPhysDoubleArray; out AEigenvectors: TPhysDoubleMatrix;
  const AMaxSweeps: Integer; const ATolerance: Double);
var
  LA, LV: TPhysDoubleMatrix;
  I, J, P, Q, K, LSweep, LMinIdx: Integer;
  LMaxOff, LApp, LAqq, LApq, LTau, LT, LC, LS, LTmp, LTmp2: Double;
  LVal: Double;
  LColTmp: TPhysDoubleArray;
begin
  SetLength(AEigenvalues, ASize);
  SetLength(AEigenvectors, ASize, ASize);
  if ASize <= 0 then Exit;

  SetLength(LA, ASize, ASize);
  SetLength(LV, ASize, ASize);
  for I := 0 to ASize - 1 do
  begin
    for J := 0 to ASize - 1 do
    begin
      LA[I][J] := 0.5 * (AMatrix[I][J] + AMatrix[J][I]);
      if I = J then LV[I][J] := 1.0 else LV[I][J] := 0.0;
    end;
  end;

  for LSweep := 1 to AMaxSweeps do
  begin
    LMaxOff := 0.0;
    for P := 0 to ASize - 2 do
      for Q := P + 1 to ASize - 1 do
        if Abs(LA[P][Q]) > LMaxOff then
          LMaxOff := Abs(LA[P][Q]);
    if LMaxOff <= ATolerance then
      Break;

    for P := 0 to ASize - 2 do
    begin
      for Q := P + 1 to ASize - 1 do
      begin
        LApq := LA[P][Q];
        if Abs(LApq) <= ATolerance * 0.1 then
          Continue;
        LApp := LA[P][P];
        LAqq := LA[Q][Q];
        LTau := (LAqq - LApp) / (2.0 * LApq);
        if LTau >= 0.0 then
          LT := 1.0 / (LTau + Sqrt(1.0 + LTau * LTau))
        else
          LT := -1.0 / (-LTau + Sqrt(1.0 + LTau * LTau));
        LC := 1.0 / Sqrt(1.0 + LT * LT);
        LS := LT * LC;

        LA[P][P] := LApp - LT * LApq;
        LA[Q][Q] := LAqq + LT * LApq;
        LA[P][Q] := 0.0;
        LA[Q][P] := 0.0;

        for K := 0 to ASize - 1 do
        begin
          if (K <> P) and (K <> Q) then
          begin
            LTmp := LA[K][P];
            LTmp2 := LA[K][Q];
            LA[K][P] := LC * LTmp - LS * LTmp2;
            LA[P][K] := LA[K][P];
            LA[K][Q] := LS * LTmp + LC * LTmp2;
            LA[Q][K] := LA[K][Q];
          end;
          { Update eigenvectors stored row-major as LV[row][col] }
          LTmp := LV[K][P];
          LTmp2 := LV[K][Q];
          LV[K][P] := LC * LTmp - LS * LTmp2;
          LV[K][Q] := LS * LTmp + LC * LTmp2;
        end;
      end;
    end;
  end;

  for I := 0 to ASize - 1 do
  begin
    AEigenvalues[I] := LA[I][I];
    for J := 0 to ASize - 1 do
      AEigenvectors[I][J] := LV[J][I]; { Column I -> AEigenvectors[I][row] }
  end;

  { Sort ascending by eigenvalue }
  for I := 0 to ASize - 2 do
  begin
    LMinIdx := I;
    for J := I + 1 to ASize - 1 do
      if AEigenvalues[J] < AEigenvalues[LMinIdx] then
        LMinIdx := J;
    if LMinIdx <> I then
    begin
      LVal := AEigenvalues[I];
      AEigenvalues[I] := AEigenvalues[LMinIdx];
      AEigenvalues[LMinIdx] := LVal;
      LColTmp := AEigenvectors[I];
      AEigenvectors[I] := AEigenvectors[LMinIdx];
      AEigenvectors[LMinIdx] := LColTmp;
    end;
  end;
end;

procedure GeneralizedDiagMassEigen(const AStiffness: TPhysDoubleMatrix;
  const AMassDiag: TPhysDoubleArray; const ASize: Integer;
  out AEigenvalues: TPhysDoubleArray; out AEigenvectors: TPhysDoubleMatrix);
var
  LInvSqrtM: TPhysDoubleArray;
  LRed: TPhysDoubleMatrix;
  I, J: Integer;
begin
  SetLength(LInvSqrtM, ASize);
  SetLength(LRed, ASize, ASize);
  for I := 0 to ASize - 1 do
  begin
    if AMassDiag[I] <= 0.0 then
      raise EAudio.Create('Mass diagonal must be strictly positive');
    LInvSqrtM[I] := 1.0 / Sqrt(AMassDiag[I]);
  end;
  for I := 0 to ASize - 1 do
    for J := 0 to ASize - 1 do
      LRed[I][J] := AStiffness[I][J] * LInvSqrtM[I] * LInvSqrtM[J];

  DenseSymmetricEigen(LRed, ASize, AEigenvalues, AEigenvectors);

  { Recover M-orthonormal physical mode shapes: phi = M^(-1/2) * q }
  for I := 0 to ASize - 1 do
    for J := 0 to ASize - 1 do
      AEigenvectors[I][J] := AEigenvectors[I][J] * LInvSqrtM[J];
end;

procedure CubicLagrangeWeights(const AFracIndex: Double; const AGridSize: Integer;
  out ABaseIndex: Integer; out AW0, AW1, AW2, AW3: Double);
var
  LIdx: Integer;
  LAlpha: Double;
begin
  if AGridSize < 4 then
  begin
    ABaseIndex := 0;
    AW0 := 1.0; AW1 := 0.0; AW2 := 0.0; AW3 := 0.0;
    Exit;
  end;
  LIdx := Floor(AFracIndex) - 1;
  if LIdx < 0 then LIdx := 0
  else if LIdx > AGridSize - 4 then LIdx := AGridSize - 4;
  ABaseIndex := LIdx;
  LAlpha := AFracIndex - ToFloat64(LIdx);
  { Clamp evaluation inside stencil span [0..3] }
  if LAlpha < 0.0 then LAlpha := 0.0
  else if LAlpha > 3.0 then LAlpha := 3.0;
  AW0 := -((LAlpha - 1.0) * (LAlpha - 2.0) * (LAlpha - 3.0)) / 6.0;
  AW1 :=  ((LAlpha      ) * (LAlpha - 2.0) * (LAlpha - 3.0)) / 2.0;
  AW2 := -((LAlpha      ) * (LAlpha - 1.0) * (LAlpha - 3.0)) / 2.0;
  AW3 :=  ((LAlpha      ) * (LAlpha - 1.0) * (LAlpha - 2.0)) / 6.0;
end;

end.
