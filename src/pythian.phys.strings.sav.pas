(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.strings.sav;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.linalg;

type
  { Pure-Pascal energy-conserving 2-polarization (+ optional torsional) stiff
    nonlinear string PDE solver using Bilbao & Ducceschi's Scalar Auxiliary
    Variable (SAV) formulation + semi-implicit Newmark pentadiagonal operator
    + exact 2x2 Woodbury continuous sub-grid stopping constraint.

    Captures from first principles:
      - Exact Euler-Bernoulli stiffness dispersion (B = pi^2 E I / (T L^2))
      - Two coupled transverse polarizations u(x,t) normal & v(x,t) parallel
      - Kirchhoff-Carrier geometric tension modulation & physical pitch bends
      - Distributed unilateral 24-fret / fingerboard / curved jawari collisions
      - Continuous sub-grid left-hand stopping, slides, vibrato, & natural harmonics
      - Wound-string helical finger-slide friction micro-excitations
      - Bidirectional bridge force <-> velocity coupling to 3D modal body
      - Optional axial torsional wave theta(x,t) for bowed strings }
  TSavPhysicalString = class
  private type
    TSpatialHistory = record
      DxxU, DxxV: Double;
      Dxx4U, Dxx4V: Double;
      DxxxxU, DxxxxV: Double;
    end;
  private
    FSpec: TStringSpec;
    FFretboard: TFretboardSpec;
    FSimRate: Integer;
    FN: Integer;                { Interior spatial grid points }
    FH: Double;                 { Spatial grid spacing L / (N + 1) }
    FInvH: Double;
    FInvH2: Double;
    FInvH4: Double;
    FK: Double;                 { Time step 1 / FSimRate }
    FInvK: Double;
    FInvK2: Double;
    FRhoA: Double;              { Linear mass density kg/m }
    FEI: Double;                { Bending stiffness E * I (N m^2) }
    FEAe: Double;               { Axial stretch stiffness E * A_core (N) }
    FC0Sq: Double;              { Dispersion-compensated open c0^2 (m^2/s^2) }
    FKappaSq: Double;           { EI / (rho * A) (m^4/s^2) }
    FTorsionCSq: Double;        { G / rho (m^2/s^2) }
    FThetaRotI: Double;         { Polar moment rho * J (kg m) }
    FSigma0: Double;
    FSigma1: Double;

    { Displacement states at n+1, n, n-1 for u (normal), v (parallel), theta (torsion) }
    FUn1, FUn, FUm1: TPhysDoubleArray;
    FVn1, FVn, FVm1: TPhysDoubleArray;
    FThn1, FThn, FThm1: TPhysDoubleArray;
    FTorsionExcited: Boolean;
    FHistory: array of TSpatialHistory;
    FHasSlope: Boolean;
    FSlopeBeforeBridge: Double;

    { Accumulated external forces (N) at current step (cleared after each Step) }
    FExtForceU: TPhysDoubleArray;
    FExtForceV: TPhysDoubleArray;
    FExtTorque: TPhysDoubleArray;

    { Distributed unilateral obstacle profile b(x) <= 0 (frets, fretboard, jawari) }
    FObstacleHeight: TPhysDoubleArray;
    FObstacleStiffness: TPhysDoubleArray;
    FObstacleDamping: TPhysDoubleArray;
    FIsJawariPoint: array of Boolean;

    { Pre-factored linear operators (O(N) solve per step, zero heap churn) }
    FSolverTrans: TBanded5Solver;
    FSolverTorsion: TTridiagSolver;

    { Reusable scratch buffers (zero per-sample allocation!) }
    FRhsU, FRhsV, FRhsTh: TPhysDoubleArray;
    FGradU, FGradV: TPhysDoubleArray;
    FStopVec: TPhysDoubleArray;
    FWorkY, FWorkYV, FWorkZ1, FWorkZ2, FWorkZ2V: TPhysDoubleArray;

    { SAV auxiliary energy state psi = sqrt(2 * V_nl + eps0) }
    FPsi: Double;
    FPsiEps0: Double;
    FLastMaxFretForce: Double;

    { Continuous left-hand stop, bend, vibrato, slide, harmonic & palm-mute controls }
    FStopRatio: Double;         { 0 = open string; >0 = stop coordinate x_stop / L }
    FPrevStopRatio: Double;
    FStopForce01: Double;       { 0 = open; 1 = fully pressed }
    FHarmonicTouch01: Double;   { >0 = light nodal harmonic touch }
    FPalmMute01: Double;        { 0 = ring; 1 = tight heel bridge mute }
    FBendSemitones: Double;     { Physical left-hand bend (+ vibrato) in semitones }
    FExtraDamping: Double;      { Optional damper pad (piano damper / rest mute) }
    FSlidePhase: Double;
    FSlideRng: Cardinal;

    { Cached fret/bend/stop-solve quantities (zero redundant Power() or banded solves!) }
    FCachedFretArg: Double;
    FCachedBendArg: Double;
    FCachedBendDeltaT: Double;
    FRelaxDeltaT: Double;       { Nonpositive change in the linear tension, N }
    FLastBendDeltaT: Double;    { Applied tension increment at the previous simulation step, N }
    FCachedStopRatio: Double;
    FCachedStopBase: Integer;
    FCachedStopW0, FCachedStopW1, FCachedStopW2, FCachedStopW3: Double;
    FCachedStopZ1: TPhysDoubleArray;
    FCachedStopM11, FCachedFretRateSq: Double;
    FCachedStopValid: Boolean;
    FHasExtForce: Boolean;
    FIsQuiescent: Boolean;
    FQuietCheckCounter: Integer;

    { Previous bridge displacement for exact boundary velocity }
    FBridgeU, FPrevBridgeU: Double;
    FBridgeV, FPrevBridgeV: Double;

    procedure BuildObstacleProfile;
    procedure BuildLinearSolvers;
    function EffectiveBendDeltaT: Double; inline;
    function FretStopRateSq: Double;
    function StopSample(const AState: array of Double): Double; inline;
    procedure ApplyFretHistory(const ACurrent, APrevious: TPhysDoubleArray;
      const ARateSq: Double; var ARhs: TPhysDoubleArray);
    procedure ApplyStop(const AStopZ: array of Double;
      const AStopAlpha: Double; var AU, AV: array of Double);
    function AssembleStringForces(const AUn, AVn, AUm1, AVm1,
      AExtForceU, AExtForceV, AObstacleHeight, AObstacleDamping: array of Double;
      var AGradU, AGradV, ARhsU, ARhsV: array of Double;
      const ATotalT, AInvMassCell, AInvPsi, ARelaxSpeedSq, AAlpha: Double;
      const AStopGridIdx: Integer): Double;
    procedure SolveCoupledWoodbury(const AStopAlpha, ASavWeight: Double);
  public
    constructor Create(const ASpec: TStringSpec; const AFretboard: TFretboardSpec;
      const ASimRate, AGridPoints: Integer; const ASeed: Cardinal = 1);
    procedure Reset;
    procedure ClearForces;

    { Set continuous left-hand / damper state before Step }
    procedure SetLeftHandState(const AFretIndex, AStopForce01, ABendSemitones,
      AHarmonicTouch01, APalmMute01, AExtraDamping: Double);

    { Retune string dynamically (used for pooled piano/harp strings cleanly) }
    procedure RetuneOpenMidi(const AOpenMidi: Double);

    { Inject point/distributed external force (N) and axial torque (N*m) at x / L in (0..1) }
    procedure AddForceAtRatio(const AXRatio, AFu, AFv: Double; const ATorque: Double = 0.0);

    { Read cubic-interpolated displacement (m) and velocity (m/s) at x / L in (0..1) }
    procedure SampleStateAtRatio(const AXRatio: Double;
      out ADispU, ADispV, AVelU, AVelV: Double);
    procedure SampleTorsionAtRatio(const AXRatio: Double;
      out ATheta, AOmega: Double);

    { Advance one time step with bidirectional bridge displacement input and
      physical bridge reaction force output (N). }
    procedure Step(const ABridgeDispU, ABridgeDispV: Double;
      out ABridgeForceU, ABridgeForceV: Double);

    { Exact discrete Hamiltonian energy (Joules) for passivity verification }
    function ComputeEnergyJ: Double;

    { Direct read access for pickup spatial integration and telemetry }
    property GridCount: Integer read FN;
    property GridSpacingM: Double read FH;
    property Spec: TStringSpec read FSpec;
    property StopRatio: Double read FStopRatio;
    property LastMaxFretForce: Double read FLastMaxFretForce;
    property IsQuiescent: Boolean read FIsQuiescent;
    function GetDispU(const AIndex: Integer): Double; inline;
    function GetDispV(const AIndex: Integer): Double; inline;
    function GetVelU(const AIndex: Integer): Double; inline;
    function GetVelV(const AIndex: Integer): Double; inline;
  end;

implementation

uses
  Math, pythian.audio;

const
  CNewmarkTheta = 0.25; { Unconditionally stable trapezoidal Newmark parameter }

function NextPhysRand(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $6D2B79F5;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TSavPhysicalString.Create(const ASpec: TStringSpec;
  const AFretboard: TFretboardSpec; const ASimRate, AGridPoints: Integer;
  const ASeed: Cardinal);
var
  LCoreR: Double;
begin
  inherited Create;
  FSpec := ASpec;
  FFretboard := AFretboard;
  FSimRate := Max(24000, ASimRate);
  FN := Max(16, Min(160, AGridPoints));
  FH := FSpec.LengthM / ToFloat64(FN + 1);
  FInvH := 1.0 / FH;
  FInvH2 := FInvH * FInvH;
  FInvH4 := FInvH2 * FInvH2;
  FK := 1.0 / ToFloat64(FSimRate);
  FInvK := ToFloat64(FSimRate);
  FInvK2 := FInvK * FInvK;

  FRhoA := Max(1e-6, FSpec.LinearMassKgPerM);
  LCoreR := Max(4e-5, FSpec.CoreRadiusM);
  FEI := FSpec.YoungsModulusPa * (Pi * 0.25 * Power(LCoreR, 4));
  FEAe := FSpec.YoungsModulusPa * (Pi * LCoreR * LCoreR);
  FKappaSq := FEI / FRhoA;
  FSigma0 := Max(0.05, FSpec.Sigma0);
  FSigma1 := Max(1e-6, FSpec.Sigma1);

  { Torsional wave parameters (solid cylindrical approximation with winding inertia) }
  FThetaRotI := FRhoA * 0.5 * Sqr(Max(LCoreR, FSpec.OuterRadiusM));
  FTorsionCSq := Max(1e4, FSpec.ShearModulusPa / Max(500.0, FRhoA / (Pi * Sqr(Max(LCoreR, FSpec.OuterRadiusM)))));

  SetLength(FUn1, FN); SetLength(FUn, FN); SetLength(FUm1, FN);
  SetLength(FVn1, FN); SetLength(FVn, FN); SetLength(FVm1, FN);
  SetLength(FThn1, FN); SetLength(FThn, FN); SetLength(FThm1, FN);
  SetLength(FHistory, FN);
  SetLength(FExtForceU, FN); SetLength(FExtForceV, FN); SetLength(FExtTorque, FN);
  SetLength(FObstacleHeight, FN);
  SetLength(FObstacleStiffness, FN);
  SetLength(FObstacleDamping, FN);
  SetLength(FIsJawariPoint, FN);

  SetLength(FRhsU, FN); SetLength(FRhsV, FN); SetLength(FRhsTh, FN);
  SetLength(FGradU, FN); SetLength(FGradV, FN);
  SetLength(FStopVec, FN);
  SetLength(FWorkY, FN); SetLength(FWorkYV, FN);
  SetLength(FWorkZ1, FN); SetLength(FWorkZ2, FN); SetLength(FWorkZ2V, FN);
  SetLength(FCachedStopZ1, FN);

  FSolverTrans.Init(FN);
  FSolverTorsion.Init(FN);

  FPsiEps0 := 1e-6;
  FSlideRng := ASeed xor $9E3779B9;

  BuildObstacleProfile;
  BuildLinearSolvers;
  Reset;
end;

procedure TSavPhysicalString.BuildObstacleProfile;
var
  I, LFret: Integer;
  LX, LXFrac, LAction, LBoardH, LFretX, LDist, LMinFretDist, LFromBridge, LJawariH: Double;
begin
  for I := 0 to FN - 1 do
  begin
    LX := ToFloat64(I + 1) * FH;
    LXFrac := LX / FSpec.LengthM;
    FIsJawariPoint[I] := False;

    { Action slopes linearly from nut to 12th fret (LXFrac = 0.5) and beyond }
    LAction := FFretboard.ActionNutM + (FFretboard.Action12thM - FFretboard.ActionNutM) * (LXFrac * 2.0);
    if LAction < 0.00025 then LAction := 0.00025;
    LBoardH := -(LAction + FFretboard.FretCrownHeightM);

    { Only cover neck span (up to ~78% of scale length for fretted/fingerboard) }
    if LXFrac <= 0.78 then
    begin
      if FFretboard.Fretted and (FFretboard.FretCount > 0) then
      begin
        LMinFretDist := 1e9;
        for LFret := 1 to Min(MaxPhysicalFrets, FFretboard.FretCount) do
        begin
          LFretX := FSpec.LengthM * (1.0 - Power(2.0, -ToFloat64(LFret) / 12.0));
          LDist := Abs(LX - LFretX);
          if LDist < LMinFretDist then
            LMinFretDist := LDist;
        end;
        if LMinFretDist <= FH * 0.65 then
        begin
          { Steel fret crown rises above fingerboard }
          FObstacleHeight[I] := -LAction;
          FObstacleStiffness[I] := FFretboard.FretStiffness;
          FObstacleDamping[I] := FFretboard.FretDamping;
        end
        else
        begin
          { Hardwood fingerboard surface between frets }
          FObstacleHeight[I] := LBoardH;
          FObstacleStiffness[I] := FFretboard.FretStiffness * 0.45;
          FObstacleDamping[I] := FFretboard.FretDamping * 2.2;
        end;
      end
      else
      begin
        { Smooth fretless ebony fingerboard (violin/cello/upright/oud) }
        FObstacleHeight[I] := -LAction;
        FObstacleStiffness[I] := FFretboard.FretStiffness * 0.55;
        FObstacleDamping[I] := FFretboard.FretDamping * 1.8;
      end;
    end
    else
    begin
      { Open bridge clearance over body top }
      FObstacleHeight[I] := -0.020;
      FObstacleStiffness[I] := FFretboard.FretStiffness * 0.3;
      FObstacleDamping[I] := FFretboard.FretDamping;
    end;

    { Curved parabolic Jawari / Sawari bridge obstacle (sitar, biwa, shamisen) }
    if FFretboard.JawariLengthM > 0.0 then
    begin
      LFromBridge := FSpec.LengthM - LX;
      if (LFromBridge > 0.0) and (LFromBridge <= FFretboard.JawariLengthM) then
      begin
        { Parabolic bone/wood ramp grazing the string tangentially near x = L }
        LJawariH := -(FFretboard.JawariSlope * LFromBridge +
          0.5 * FFretboard.JawariCurvature * LFromBridge * LFromBridge);
        if LJawariH > FObstacleHeight[I] then
        begin
          FObstacleHeight[I] := LJawariH;
          FObstacleStiffness[I] := FFretboard.FretStiffness * 0.65;
          FObstacleDamping[I] := FFretboard.FretDamping * 0.45;
          FIsJawariPoint[I] := True;
        end;
      end;
    end;
  end;
end;

procedure TSavPhysicalString.BuildLinearSolvers;
var
  LSub2, LSub1, LDiag, LSup1, LSup2: TPhysDoubleArray;
  LTSub1, LTDiag, LTSup1: TPhysDoubleArray;
  LK1, LDiscreteK1Sq, LDiscreteK1, LSpaceComp, LOmega1, LTimeComp, LF0: Double;
  LCoeffDampDxx, LCoeffElastDxx, LCoeffDxxxx, LCoeffDiag: Double;
  LTorsDxx, LTorsDiag: Double;
  I: Integer;
begin
  { Exact analytic spatial (4th-order Dxx4) & temporal (Newmark) dispersion compensation
    plus bending-stiffness fundamental tuning (tunes f0 to exact MIDI pitch like a real
    chromatic tuner instead of sharp by +B/2!) }
  LF0 := Sqrt(Max(1.0, FSpec.TensionN) / FRhoA) / (2.0 * FSpec.LengthM);
  LK1 := Pi / FSpec.LengthM;
  LDiscreteK1Sq := (15.0 - 16.0 * Cos(LK1 * FH) + Cos(2.0 * LK1 * FH)) / (6.0 * FH * FH);
  LDiscreteK1 := Sqrt(Max(1e-18, LDiscreteK1Sq));
  LSpaceComp := Sqr(LK1 / Max(1e-9, LDiscreteK1));
  LOmega1 := 2.0 * Pi * LF0;
  if LOmega1 * FK < 0.8 then
    LTimeComp := Sqr((Sin(0.5 * LOmega1 * FK) / Max(1e-9, Cos(0.5 * LOmega1 * FK))) / Max(1e-9, 0.5 * LOmega1 * FK))
  else
    LTimeComp := 1.0;

  FC0Sq := Max(0.25 * (FSpec.TensionN / FRhoA), (FSpec.TensionN / FRhoA) - FKappaSq * Sqr(LK1)) *
    LSpaceComp * LTimeComp;

  { Semi-implicit Newmark (theta=0.25) LHS operator using 4th-order 5-point Laplacian Dxx4
    for elastic wave propagation (60x lower fretted high-harmonic spatial dispersion in the
    exact same pentadiagonal bandwidth!) and 2nd-order Dxx for sigma1 viscous damping:
      A = (1/k^2 + sigma0/k) I - (sigma1/k) Dxx2 - (theta*c0^2) Dxx4 + (theta*kappa^2) Dxxxx
    Stencil contributions:
      -Dxx2:  diag +2/h^2,     sub1/sup1 -1/h^2
      -Dxx4:  diag +30/(12h^2), sub1/sup1 -16/(12h^2), sub2/sup2 +1/(12h^2)
      +Dxxxx: diag +6/h^4,     sub1/sup1 -4/h^4,       sub2/sup2 +1/h^4 }
  LCoeffDiag := FInvK2 + FSigma0 * FInvK;
  LCoeffDampDxx := (FSigma1 * FInvK) * FInvH2;
  LCoeffElastDxx := (CNewmarkTheta * FC0Sq) * FInvH2;
  LCoeffDxxxx := (CNewmarkTheta * FKappaSq) * FInvH4;

  SetLength(LSub2, FN); SetLength(LSub1, FN); SetLength(LDiag, FN);
  SetLength(LSup1, FN); SetLength(LSup2, FN);

  for I := 0 to FN - 1 do
  begin
    LSub2[I] := LCoeffDxxxx + LCoeffElastDxx * (1.0 / 12.0);
    LSub1[I] := -LCoeffDampDxx - LCoeffElastDxx * (4.0 / 3.0) - 4.0 * LCoeffDxxxx;
    LDiag[I] := LCoeffDiag + 2.0 * LCoeffDampDxx + LCoeffElastDxx * (5.0 / 2.0) + 6.0 * LCoeffDxxxx;
    LSup1[I] := -LCoeffDampDxx - LCoeffElastDxx * (4.0 / 3.0) - 4.0 * LCoeffDxxxx;
    LSup2[I] := LCoeffDxxxx + LCoeffElastDxx * (1.0 / 12.0);
  end;
  { Simply-supported odd ghost points at nut (u[-2]=-u[0]) & bridge (u[N+1]=2*uB-u[N-1]):
    subtract 1*Dxxxx and (1/12)*ElastDxx from the two endpoint diagonals }
  LDiag[0] := LDiag[0] - LCoeffDxxxx - LCoeffElastDxx * (1.0 / 12.0);
  LDiag[FN - 1] := LDiag[FN - 1] - LCoeffDxxxx - LCoeffElastDxx * (1.0 / 12.0);
  LSub2[0] := 0.0; LSub2[1] := 0.0; LSub1[0] := 0.0;
  LSup1[FN - 1] := 0.0; LSup2[FN - 2] := 0.0; LSup2[FN - 1] := 0.0;

  FSolverTrans.Factorize(LSub2, LSub1, LDiag, LSup1, LSup2);

  { Pre-factor tridiagonal torsional operator (theta=0.25) }
  SetLength(LTSub1, FN); SetLength(LTDiag, FN); SetLength(LTSup1, FN);
  LTorsDiag := FInvK2 + (FSigma0 * 3.5) * FInvK;
  LTorsDxx := (FSigma1 * 2.5 * FInvK + CNewmarkTheta * FTorsionCSq) * FInvH2;
  for I := 0 to FN - 1 do
  begin
    LTSub1[I] := -LTorsDxx;
    LTDiag[I] := LTorsDiag + 2.0 * LTorsDxx;
    LTSup1[I] := -LTorsDxx;
  end;
  LTSub1[0] := 0.0;
  LTSup1[FN - 1] := 0.0;
  FSolverTorsion.Factorize(LTSub1, LTDiag, LTSup1);
end;

procedure TSavPhysicalString.RetuneOpenMidi(const AOpenMidi: Double);
var
  LF0: Double;
begin
  LF0 := MidiNoteToHz(AOpenMidi + FSpec.DetuneCents / 100.0);
  FSpec.OpenMidiNote := Round(AOpenMidi);
  FSpec.TensionN := 4.0 * Sqr(FSpec.LengthM) * Sqr(LF0) * FRhoA;
  BuildLinearSolvers;
  FCachedStopValid := False;
end;

procedure TSavPhysicalString.Reset;
var
  I: Integer;
begin
  for I := 0 to FN - 1 do
  begin
    FUn1[I] := 0.0; FUn[I] := 0.0; FUm1[I] := 0.0;
    FVn1[I] := 0.0; FVn[I] := 0.0; FVm1[I] := 0.0;
    FThn1[I] := 0.0; FThn[I] := 0.0; FThm1[I] := 0.0;
    FHistory[I] := Default(TSpatialHistory);
    FExtForceU[I] := 0.0; FExtForceV[I] := 0.0; FExtTorque[I] := 0.0;
  end;
  FPsi := Sqrt(FPsiEps0);
  FTorsionExcited := False;
  FHasSlope := False;
  FLastMaxFretForce := 0.0;
  FStopRatio := 0.0;
  FPrevStopRatio := 0.0;
  FStopForce01 := 0.0;
  FHarmonicTouch01 := 0.0;
  FPalmMute01 := 0.0;
  FBendSemitones := 0.0;
  FExtraDamping := 0.0;
  FSlidePhase := 0.0;
  FBridgeU := 0.0; FPrevBridgeU := 0.0;
  FBridgeV := 0.0; FPrevBridgeV := 0.0;
  FCachedFretArg := -999.0;
  FCachedBendArg := -999.0;
  FCachedBendDeltaT := 0.0;
  FRelaxDeltaT := 0.0;
  FLastBendDeltaT := 0.0;
  FCachedStopRatio := -1.0;
  FCachedStopValid := False;
  FHasExtForce := False;
  FIsQuiescent := True;
  FQuietCheckCounter := 0;
end;

procedure TSavPhysicalString.ClearForces;
var
  I: Integer;
begin
  if not FHasExtForce then Exit;
  for I := 0 to FN - 1 do
  begin
    FExtForceU[I] := 0.0;
    FExtForceV[I] := 0.0;
    FExtTorque[I] := 0.0;
  end;
  FHasExtForce := False;
end;

procedure TSavPhysicalString.SetLeftHandState(const AFretIndex, AStopForce01,
  ABendSemitones, AHarmonicTouch01, APalmMute01, AExtraDamping: Double);
var
  LSpeakFrac, LNewRatio: Double;
begin
  FPrevStopRatio := FStopRatio;
  if (AFretIndex <= 0.01) or (AStopForce01 <= 0.001) then
  begin
    { The cached ratio now describes an open string, even if the finger
      returns to the same fret after this release. }
    FCachedFretArg := 0.0;
    LNewRatio := 0.0;
    FStopForce01 := 0.0;
  end
  else
  begin
    if (Abs(AFretIndex - FCachedFretArg) > 1e-6) or
       ((AHarmonicTouch01 > 0.05) <> (FHarmonicTouch01 > 0.05)) then
    begin
      FCachedFretArg := AFretIndex;
      { Fretted stops use the geometric length. Retain the pin correction
        for fretless stopping and light harmonic touches. }
      if FFretboard.Fretted and (AHarmonicTouch01 <= 0.05) then
        LSpeakFrac := Power(2.0, -Min(28.0, AFretIndex) / 12.0)
      else
        LSpeakFrac := Power(2.0, -Max(0.0, Min(28.0, AFretIndex - 0.045 * Min(1.0, AFretIndex))) / 12.0);
      LNewRatio := Max(0.0, Min(0.84, 1.0 - LSpeakFrac));
    end
    else
      LNewRatio := FStopRatio;
    FStopForce01 := Max(0.0, Min(1.0, AStopForce01));
  end;
  FStopRatio := LNewRatio;
  FBendSemitones := Max(-4.0, Min(5.0, ABendSemitones));
  FHarmonicTouch01 := Max(0.0, Min(1.0, AHarmonicTouch01));
  FPalmMute01 := Max(0.0, Min(1.0, APalmMute01));
  FExtraDamping := Max(0.0, Min(1.0, AExtraDamping));
end;

procedure TSavPhysicalString.AddForceAtRatio(const AXRatio, AFu, AFv, ATorque: Double);
var
  LFracIdx, LFrac, LW0, LW1: Double;
  LIdx0, LIdx1: Integer;
begin
  if (AXRatio <= 0.0) or (AXRatio >= 1.0) then Exit;
  if (AFu = 0.0) and (AFv = 0.0) and (ATorque = 0.0) then Exit;
  FHasExtForce := True;
  FIsQuiescent := False;
  { Sharp 2-point linear nodal hat distribution preserves exact total force (LW0+LW1=1)
    with half the spatial width of a 4-point spline, keeping 2..8 kHz pick/hammer bite alive! }
  LFracIdx := AXRatio * ToFloat64(FN + 1) - 1.0;
  if LFracIdx <= 0.0 then
  begin
    LIdx0 := 0; LIdx1 := 0; LW0 := 1.0; LW1 := 0.0;
  end
  else if LFracIdx >= ToFloat64(FN - 1) then
  begin
    LIdx0 := FN - 1; LIdx1 := FN - 1; LW0 := 1.0; LW1 := 0.0;
  end
  else
  begin
    LIdx0 := Trunc(LFracIdx);
    LIdx1 := LIdx0 + 1;
    LFrac := LFracIdx - ToFloat64(LIdx0);
    LW0 := 1.0 - LFrac;
    LW1 := LFrac;
  end;

  FExtForceU[LIdx0] := FExtForceU[LIdx0] + AFu * LW0;
  if LIdx1 <> LIdx0 then
    FExtForceU[LIdx1] := FExtForceU[LIdx1] + AFu * LW1;

  FExtForceV[LIdx0] := FExtForceV[LIdx0] + AFv * LW0;
  if LIdx1 <> LIdx0 then
    FExtForceV[LIdx1] := FExtForceV[LIdx1] + AFv * LW1;

  if FSpec.EnableTorsion and (ATorque <> 0.0) then
  begin
    FTorsionExcited := True;
    FExtTorque[LIdx0] := FExtTorque[LIdx0] + ATorque * LW0;
    if LIdx1 <> LIdx0 then
      FExtTorque[LIdx1] := FExtTorque[LIdx1] + ATorque * LW1;
  end;
end;

procedure TSavPhysicalString.SampleStateAtRatio(const AXRatio: Double;
  out ADispU, ADispV, AVelU, AVelV: Double);
var
  LFracIdx: Double;
  LBase: Integer;
  LW0, LW1, LW2, LW3, LPrevU, LPrevV: Double;
begin
  LFracIdx := Max(0.0, Min(1.0, AXRatio)) * ToFloat64(FN + 1) - 1.0;
  CubicLagrangeWeights(LFracIdx, FN, LBase, LW0, LW1, LW2, LW3);
  ADispU := LW0 * FUn[LBase] + LW1 * FUn[LBase + 1] + LW2 * FUn[LBase + 2] + LW3 * FUn[LBase + 3];
  ADispV := LW0 * FVn[LBase] + LW1 * FVn[LBase + 1] + LW2 * FVn[LBase + 2] + LW3 * FVn[LBase + 3];
  LPrevU := LW0 * FUm1[LBase] + LW1 * FUm1[LBase + 1] + LW2 * FUm1[LBase + 2] + LW3 * FUm1[LBase + 3];
  LPrevV := LW0 * FVm1[LBase] + LW1 * FVm1[LBase + 1] + LW2 * FVm1[LBase + 2] + LW3 * FVm1[LBase + 3];
  AVelU := (ADispU - LPrevU) * FInvK;
  AVelV := (ADispV - LPrevV) * FInvK;
end;

procedure TSavPhysicalString.SampleTorsionAtRatio(const AXRatio: Double;
  out ATheta, AOmega: Double);
var
  LFracIdx: Double;
  LBase: Integer;
  LW0, LW1, LW2, LW3, LPrevTh: Double;
begin
  if not FSpec.EnableTorsion then
  begin
    ATheta := 0.0;
    AOmega := 0.0;
    Exit;
  end;
  LFracIdx := Max(0.0, Min(1.0, AXRatio)) * ToFloat64(FN + 1) - 1.0;
  CubicLagrangeWeights(LFracIdx, FN, LBase, LW0, LW1, LW2, LW3);
  ATheta := LW0 * FThn[LBase] + LW1 * FThn[LBase + 1] + LW2 * FThn[LBase + 2] + LW3 * FThn[LBase + 3];
  LPrevTh := LW0 * FThm1[LBase] + LW1 * FThm1[LBase + 1] + LW2 * FThm1[LBase + 2] + LW3 * FThm1[LBase + 3];
  AOmega := (ATheta - LPrevTh) * FInvK;
end;

function TSavPhysicalString.EffectiveBendDeltaT: Double;
begin
  if Abs(FBendSemitones) < 1e-4 then
    Exit(0.0);
  if Abs(FBendSemitones - FCachedBendArg) > 1e-5 then
  begin
    FCachedBendArg := FBendSemitones;
    FCachedBendDeltaT := FSpec.TensionN * (Power(2.0, FBendSemitones / 6.0) - 1.0);
  end;
  Result := FCachedBendDeltaT;
end;

function TSavPhysicalString.FretStopRateSq: Double;
var
  LBeta, LRoot, LR, LSelf, LOne, LTwo, LThree, LFlex: Double;
  LGridRateSq, LFingerRateSq: Double;
begin
  { A fret usually falls between samples. A rigid pin on the interpolated
    displacement also clamps the change in slope across that cell. Energy
    then crosses the fret into the damped nut side, especially when both
    spans resonate together.

    Restore the point compliance missing from the sampled string, in
    units of h / tension. For linear weights this first term would be
    fraction * (1 - fraction). For cubic interpolation sum pairs of
    weights times their distance in cells. }
  LSelf := Sqr(FCachedStopW0) + Sqr(FCachedStopW1) +
    Sqr(FCachedStopW2) + Sqr(FCachedStopW3);
  LOne := FCachedStopW0 * FCachedStopW1 + FCachedStopW1 * FCachedStopW2 +
    FCachedStopW2 * FCachedStopW3;
  LTwo := FCachedStopW0 * FCachedStopW2 + FCachedStopW1 * FCachedStopW3;
  LThree := FCachedStopW0 * FCachedStopW3;
  LFlex := LOne + 2.0 * LTwo + 3.0 * LThree;

  { With D the positive second difference, the elastic stencil is
    D + beta D^2. Its inverse differs from the tension-only inverse by
    -beta (I + beta D)^-1. Use the interior kernel r^|i-j| / root for
    this short-range correction, then add the finger compliance in series. }
  LBeta := 1.0 / 12.0 + FKappaSq * FInvH2 / FC0Sq;
  LRoot := Sqrt(1.0 + 4.0 * LBeta);
  LR := (LRoot - 1.0) / (LRoot + 1.0);
  LFlex := LFlex + LBeta / LRoot *
    (LSelf + 2.0 * LR * (LOne + LR * (LTwo + LR * LThree)));
  LGridRateSq := FC0Sq * FInvH2 / Max(1e-6, LFlex);
  LFingerRateSq := FFretboard.FingerStiffness * 85.0 / (FRhoA * FH);
  Result := LGridRateSq * LFingerRateSq / (LGridRateSq + LFingerRateSq);
end;

function TSavPhysicalString.StopSample(const AState: array of Double): Double;
begin
  Result := FCachedStopW0 * AState[FCachedStopBase] +
    FCachedStopW1 * AState[FCachedStopBase + 1] +
    FCachedStopW2 * AState[FCachedStopBase + 2] +
    FCachedStopW3 * AState[FCachedStopBase + 3];
end;

procedure TSavPhysicalString.ApplyFretHistory(const ACurrent, APrevious: TPhysDoubleArray;
  const ARateSq: Double; var ARhs: TPhysDoubleArray);
var
  LForce: Double;
  I: Integer;
begin
  { Use the same time centering as the elastic string. The rank-one
    solve already supplies the remaining n+1 term. }
  LForce := ARateSq * ((1.0 - 2.0 * CNewmarkTheta) * StopSample(ACurrent) +
    CNewmarkTheta * StopSample(APrevious));
  I := FCachedStopBase;
  ARhs[I] := ARhs[I] - FCachedStopW0 * LForce;
  ARhs[I + 1] := ARhs[I + 1] - FCachedStopW1 * LForce;
  ARhs[I + 2] := ARhs[I + 2] - FCachedStopW2 * LForce;
  ARhs[I + 3] := ARhs[I + 3] - FCachedStopW3 * LForce;
end;

procedure TSavPhysicalString.ApplyStop(const AStopZ: array of Double;
  const AStopAlpha: Double; var AU, AV: array of Double);
var
  I: Integer;
  LU, LV, LDen: Double;
begin
  if (AStopAlpha > 1e-18) and FCachedStopValid then
  begin
    LDen := 1.0 + AStopAlpha * FCachedStopM11;
    LU := (AStopAlpha * StopSample(AU)) / LDen;
    LV := (AStopAlpha * StopSample(AV)) / LDen;
    for I := 0 to FN - 1 do
    begin
      AU[I] := AU[I] - LU * AStopZ[I];
      AV[I] := AV[I] - LV * AStopZ[I];
    end;
  end;
end;

procedure ApplyCoupling(const AGradU, AGradV, AWorkY, AWorkYV, AWorkZ2, AWorkZ2V: array of Double;
  const ASavWeight: Double; var AUn1, AVn1: array of Double);
var
  I: Integer;
  LNum, LDen, LLambda: Double;
begin
  LNum := 0.0;
  LDen := 0.0;
  for I := 0 to High(AGradU) do
  begin
    LNum := LNum + AGradU[I] * AWorkY[I] + AGradV[I] * AWorkYV[I];
    LDen := LDen + AGradU[I] * AWorkZ2[I] + AGradV[I] * AWorkZ2V[I];
  end;
  LLambda := (ASavWeight * LNum) / (1.0 + ASavWeight * LDen);
  for I := 0 to High(AGradU) do
  begin
    AUn1[I] := AWorkY[I] - LLambda * AWorkZ2[I];
    AVn1[I] := AWorkYV[I] - LLambda * AWorkZ2V[I];
  end;
end;

procedure TSavPhysicalString.SolveCoupledWoodbury(const AStopAlpha, ASavWeight: Double);
begin
  { Exact coupled 2-polarization SAV solve:
      (diag(A_s, A_s) + ASavWeight * [g_u; g_v] * [g_u^T, g_v^T]) * [u(n+1); v(n+1)] = [b_u; b_v]
    Eliminates cross-polarization SAV decoupling drift completely in exact O(N) Sherman-Morrison! }
  if ASavWeight <= 1e-18 then
  begin
    FSolverTrans.SolvePair(FRhsU, FRhsV, FUn1, FVn1);
    ApplyStop(FCachedStopZ1, AStopAlpha, FUn1, FVn1);
    Exit;
  end;
  FSolverTrans.SolveFour(FRhsU, FRhsV, FGradU, FGradV, FWorkY, FWorkYV, FWorkZ2, FWorkZ2V);
  ApplyStop(FCachedStopZ1, AStopAlpha, FWorkY, FWorkYV);
  ApplyStop(FCachedStopZ1, AStopAlpha, FWorkZ2, FWorkZ2V);

  ApplyCoupling(FGradU, FGradV, FWorkY, FWorkYV, FWorkZ2, FWorkZ2V, ASavWeight, FUn1, FVn1);
end;

{ Open array parameters pass bounds with each grid. Keep both
  polarizations in the same traversal and retain the evaluation
  order of each stencil and the accumulated gradient norm. }
function TSavPhysicalString.AssembleStringForces(const AUn, AVn, AUm1, AVm1,
  AExtForceU, AExtForceV, AObstacleHeight, AObstacleDamping: array of Double;
  var AGradU, AGradV, ARhsU, ARhsV: array of Double;
  const ATotalT, AInvMassCell, AInvPsi, ARelaxSpeedSq, AAlpha: Double;
  const AStopGridIdx: Integer): Double;
var
  I: Integer;
  LVelU, LVelV, LLocDamp, LXFrac, LPalmZone, LDelta: Double;
  LUm2, LUm1, LU0, LUp1, LUp2: Double;
  LVm2, LVm1, LV0, LVp1, LVp2: Double;
  LDxxU, LDxx4U, LDxxxxU, LDxxV, LDxx4V, LDxxxxV: Double;
  LDxxUOld, LDxx4UOld, LDxxVOld, LDxx4VOld, LDxxxxUOld, LDxxxxVOld: Double;
  LInvH2Div12, LC0Cur, LC0Old, LKapCur, LKapOld, LSig0K, LSig1K: Double;
  LBaseDamp, LFingerDamp, LTotalTH, LScaleAcc, LInvNP1, LPalmEdge, LPalmInvW, LPalmScale: Double;
  LObsExp: Double;
  LHasTotalT, LHasFinger, LHasPalm, LHasRelax: Boolean;
begin
  Result := 0.0;
  LInvH2Div12 := FInvH2 * (1.0 / 12.0);
  LC0Cur := FC0Sq * (1.0 - 2.0 * CNewmarkTheta);
  LC0Old := FC0Sq * CNewmarkTheta;
  LKapCur := FKappaSq * (1.0 - 2.0 * CNewmarkTheta);
  LKapOld := FKappaSq * CNewmarkTheta;
  LSig0K := FSigma0 * FInvK;
  LSig1K := FSigma1 * FInvK;
  LBaseDamp := FExtraDamping * 140.0;
  LHasFinger := (FStopForce01 > 0.1) and (FStopRatio > 0.01);
  LFingerDamp := FStopForce01 * FFretboard.FingerDamping * 6.5;
  LHasPalm := FPalmMute01 > 0.005;
  LInvNP1 := 1.0 / ToFloat64(FN + 1);
  LPalmEdge := 1.0 - 0.16 * FPalmMute01;
  LPalmInvW := 1.0 / Max(0.02, 0.16 * FPalmMute01);
  LPalmScale := FPalmMute01 * 520.0;
  LHasTotalT := ATotalT > 1e-12;
  LTotalTH := ATotalT * FH;
  LScaleAcc := AInvMassCell * AInvPsi;
  LHasRelax := ARelaxSpeedSq < 0.0;
  LObsExp := Max(0.2, AAlpha - 1.0);

  for I := 0 to FN - 1 do
  begin
    LU0 := AUn[I];
    LV0 := AVn[I];
    if (I >= 2) and (I <= FN - 3) then
    begin
      LUm2 := AUn[I - 2]; LUm1 := AUn[I - 1]; LUp1 := AUn[I + 1]; LUp2 := AUn[I + 2];
      LVm2 := AVn[I - 2]; LVm1 := AVn[I - 1]; LVp1 := AVn[I + 1]; LVp2 := AVn[I + 2];
      LDxxU := (LUp1 - 2.0 * LU0 + LUm1) * FInvH2;
      LDxx4U := (-LUp2 + 16.0 * LUp1 - 30.0 * LU0 + 16.0 * LUm1 - LUm2) * LInvH2Div12;
      LDxxxxU := (LUp2 - 4.0 * LUp1 + 6.0 * LU0 - 4.0 * LUm1 + LUm2) * FInvH4;
      LDxxV := (LVp1 - 2.0 * LV0 + LVm1) * FInvH2;
      LDxx4V := (-LVp2 + 16.0 * LVp1 - 30.0 * LV0 + 16.0 * LVm1 - LVm2) * LInvH2Div12;
      LDxxxxV := (LVp2 - 4.0 * LVp1 + 6.0 * LV0 - 4.0 * LVm1 + LVm2) * FInvH4;

      { Rotation makes the current spatial derivatives exactly the history
        needed next step. Keep them unscaled by tension so retuning is safe.
        Boundary stencils below still use the actual previous bridge. }
      LDxxUOld := FHistory[I].DxxU;
      LDxxVOld := FHistory[I].DxxV;
      LDxx4UOld := FHistory[I].Dxx4U;
      LDxx4VOld := FHistory[I].Dxx4V;
      LDxxxxUOld := FHistory[I].DxxxxU;
      LDxxxxVOld := FHistory[I].DxxxxV;
      FHistory[I].DxxU := LDxxU;
      FHistory[I].DxxV := LDxxV;
      FHistory[I].Dxx4U := LDxx4U;
      FHistory[I].Dxx4V := LDxx4V;
      FHistory[I].DxxxxU := LDxxxxU;
      FHistory[I].DxxxxV := LDxxxxV;
    end
    else
    begin
      if I = 0 then LUm1 := 0.0 else LUm1 := AUn[I - 1];
      if I = FN - 1 then LUp1 := FBridgeU else LUp1 := AUn[I + 1];
      if I = 0 then LUm2 := -AUn[0]
      else if I = 1 then LUm2 := 0.0
      else LUm2 := AUn[I - 2];
      if I >= FN - 2 then
      begin
        if I = FN - 2 then LUp2 := FBridgeU else LUp2 := 2.0 * FBridgeU - AUn[FN - 1];
      end
      else
        LUp2 := AUn[I + 2];

      if I = 0 then LVm1 := 0.0 else LVm1 := AVn[I - 1];
      if I = FN - 1 then LVp1 := FBridgeV else LVp1 := AVn[I + 1];
      if I = 0 then LVm2 := -AVn[0]
      else if I = 1 then LVm2 := 0.0
      else LVm2 := AVn[I - 2];
      if I >= FN - 2 then
      begin
        if I = FN - 2 then LVp2 := FBridgeV else LVp2 := 2.0 * FBridgeV - AVn[FN - 1];
      end
      else
        LVp2 := AVn[I + 2];

      LDxxU := (LUp1 - 2.0 * LU0 + LUm1) * FInvH2;
      LDxx4U := (-LUp2 + 16.0 * LUp1 - 30.0 * LU0 + 16.0 * LUm1 - LUm2) * LInvH2Div12;
      LDxxxxU := (LUp2 - 4.0 * LUp1 + 6.0 * LU0 - 4.0 * LUm1 + LUm2) * FInvH4;
      LDxxV := (LVp1 - 2.0 * LV0 + LVm1) * FInvH2;
      LDxx4V := (-LVp2 + 16.0 * LVp1 - 30.0 * LV0 + 16.0 * LVm1 - LVm2) * LInvH2Div12;
      LDxxxxV := (LVp2 - 4.0 * LVp1 + 6.0 * LV0 - 4.0 * LVm1 + LVm2) * FInvH4;

      if I = 0 then LUm1 := 0.0 else LUm1 := AUm1[I - 1];
      if I = FN - 1 then LUp1 := FPrevBridgeU else LUp1 := AUm1[I + 1];
      if I = 0 then LUm2 := -AUm1[0]
      else if I = 1 then LUm2 := 0.0
      else LUm2 := AUm1[I - 2];
      if I >= FN - 2 then
      begin
        if I = FN - 2 then LUp2 := FPrevBridgeU else LUp2 := 2.0 * FPrevBridgeU - AUm1[FN - 1];
      end
      else
        LUp2 := AUm1[I + 2];
      LDxxUOld := (LUp1 - 2.0 * AUm1[I] + LUm1) * FInvH2;
      LDxx4UOld := (-LUp2 + 16.0 * LUp1 - 30.0 * AUm1[I] + 16.0 * LUm1 - LUm2) * LInvH2Div12;
      LDxxxxUOld := (LUp2 - 4.0 * LUp1 + 6.0 * AUm1[I] - 4.0 * LUm1 + LUm2) * FInvH4;

      if I = 0 then LVm1 := 0.0 else LVm1 := AVm1[I - 1];
      if I = FN - 1 then LVp1 := FPrevBridgeV else LVp1 := AVm1[I + 1];
      if I = 0 then LVm2 := -AVm1[0]
      else if I = 1 then LVm2 := 0.0
      else LVm2 := AVm1[I - 2];
      if I >= FN - 2 then
      begin
        if I = FN - 2 then LVp2 := FPrevBridgeV else LVp2 := 2.0 * FPrevBridgeV - AVm1[FN - 1];
      end
      else
        LVp2 := AVm1[I + 2];
      LDxxVOld := (LVp1 - 2.0 * AVm1[I] + LVm1) * FInvH2;
      LDxx4VOld := (-LVp2 + 16.0 * LVp1 - 30.0 * AVm1[I] + 16.0 * LVm1 - LVm2) * LInvH2Div12;
      LDxxxxVOld := (LVp2 - 4.0 * LVp1 + 6.0 * AVm1[I] - 4.0 * LVm1 + LVm2) * FInvH4;
    end;

    { Add Kirchhoff/bend tension gradient (-T_nl * h * Dxx u) into SAV vector }
    if LHasTotalT then
    begin
      AGradU[I] := AGradU[I] - LTotalTH * LDxxU;
      AGradV[I] := AGradV[I] - LTotalTH * LDxxV;
    end;
    { Scale SAV gradient into acceleration units: g_acc = (dV/du) / (rho*A*h * psi) }
    AGradU[I] := AGradU[I] * LScaleAcc;
    AGradV[I] := AGradV[I] * LScaleAcc;
    Result := Result + Sqr(AGradU[I]) + Sqr(AGradV[I]);

    { Localized velocity damping: contact loss + nut-side finger flesh + palm mute + damper }
    LVelU := (LU0 - AUm1[I]) * FInvK;
    LVelV := (LV0 - AVm1[I]) * FInvK;
    LLocDamp := LBaseDamp;

    if LHasFinger and (I < AStopGridIdx) then
      LLocDamp := LLocDamp + LFingerDamp;

    if LHasPalm then
    begin
      LXFrac := ToFloat64(I + 1) * LInvNP1;
      LPalmZone := (LXFrac - LPalmEdge) * LPalmInvW;
      if LPalmZone > 0.0 then
        LLocDamp := LLocDamp + (LPalmZone * LPalmZone) * LPalmScale;
    end;

    LDelta := AObstacleHeight[I] - LU0;
    if LDelta > 0.0 then
      LLocDamp := LLocDamp + AObstacleDamping[I] * AInvMassCell * Power(LDelta, LObsExp);

    { Standard Newmark theta=0.25 RHS for polarization U and V (4th-order Dxx4 elastic wave!) }
    ARhsU[I] :=
      (2.0 * LU0 - AUm1[I]) * FInvK2 +
      LSig0K * AUm1[I] -
      LSig1K * LDxxUOld +
      (LC0Cur * LDxx4U + LC0Old * LDxx4UOld) -
      (LKapCur * LDxxxxU + LKapOld * LDxxxxUOld) +
      AExtForceU[I] * AInvMassCell -
      LLocDamp * LVelU;

    ARhsV[I] :=
      (2.0 * LV0 - AVm1[I]) * FInvK2 +
      LSig0K * AVm1[I] -
      LSig1K * LDxxVOld +
      (LC0Cur * LDxx4V + LC0Old * LDxx4VOld) -
      (LKapCur * LDxxxxV + LKapOld * LDxxxxVOld) +
      AExtForceV[I] * AInvMassCell -
      LLocDamp * LVelV;

    if LHasRelax then
    begin
      ARhsU[I] := ARhsU[I] + ARelaxSpeedSq * LDxx4U;
      ARhsV[I] := ARhsV[I] + ARelaxSpeedSq * LDxx4V;
    end;

    ARhsU[I] := ARhsU[I] - AGradU[I] * FPsi;
    ARhsV[I] := ARhsV[I] - AGradV[I] * FPsi;
  end;
end;

procedure TSavPhysicalString.Step(const ABridgeDispU, ABridgeDispV: Double;
  out ABridgeForceU, ABridgeForceV: Double);
var
  I, LBase, LStopGridIdx: Integer;
  LRelaxSpeedSq, LSlopeSum, LStretchS, LDeltaTBend, LNonlinV, LNonlinVNext, LPsiTrue, LAlpha, LDelta, LFretForce: Double;
  LInvMassCell, LInvPsi, LGradNormSq, LSavWeight, LStopAlpha: Double;
  LSlideVel, LSlideFreq, LSlideForce: Double;
  LW0, LW1, LW2, LW3, LStopDispU, LStopDispV, LStopVelU, LStopVelV: Double;
  LSavDotDelta, LTotalT, LThm1v, LTh0, LThp1, LDxxTh, LDxxThOld: Double;
  LTmp: TPhysDoubleArray;
begin
  FPrevBridgeU := FBridgeU;
  FPrevBridgeV := FBridgeV;
  FBridgeU := ABridgeDispU;
  FBridgeV := ABridgeDispV;

  { Fast O(1) sleep for completely quiescent strings (wakes immediately on ANY force or bridge motion!) }
  if FIsQuiescent then
  begin
    if (not FHasExtForce) and (Abs(ABridgeDispU) < 1e-13) and (Abs(ABridgeDispV) < 1e-13) then
    begin
      ABridgeForceU := 0.0;
      ABridgeForceV := 0.0;
      FLastMaxFretForce := 0.0;
      Exit;
    end;
    FIsQuiescent := False;
  end;

  LInvMassCell := 1.0 / (FRhoA * FH);
  FLastMaxFretForce := 0.0;

  { 1. Left-hand wound-string finger slide micro-friction excitation }
  if (FSpec.WoundPitchM > 0.0) and (FStopForce01 > 0.15) and (FStopRatio > 0.01) and
     (FPrevStopRatio > 0.01) then
  begin
    LSlideVel := Abs(FStopRatio - FPrevStopRatio) * FSpec.LengthM * FInvK;
    if LSlideVel > 0.02 then
    begin
      { Winding crossing frequency f = v_slide / pitch -> authentic finger squeak! }
      LSlideFreq := Min(FSimRate * 0.28, LSlideVel / FSpec.WoundPitchM);
      FSlidePhase := FSlidePhase + LSlideFreq * FK;
      if FSlidePhase >= 1.0 then FSlidePhase := FSlidePhase - Trunc(FSlidePhase);
      LSlideForce := Min(0.35, LSlideVel * 0.14) * FStopForce01 *
        (0.55 * Sin(2.0 * Pi * FSlidePhase) + 0.45 * NextPhysRand(FSlideRng));
      AddForceAtRatio(FStopRatio, LSlideForce * 0.65, LSlideForce * 0.85, 0.0);
    end;
  end;

  { 2. Compute Kirchhoff-Carrier geometric stretch integral S_n and nonlinear SAV energy }
  if FHasSlope then
    LSlopeSum := FSlopeBeforeBridge
  else
  begin
    LSlopeSum := Sqr(FUn[0]) + Sqr(FVn[0]);
    for I := 0 to FN - 2 do
      LSlopeSum := LSlopeSum + Sqr(FUn[I + 1] - FUn[I]) + Sqr(FVn[I + 1] - FVn[I]);
  end;
  FHasSlope := False;
  LSlopeSum := LSlopeSum + Sqr(FBridgeU - FUn[FN - 1]) + Sqr(FBridgeV - FVn[FN - 1]);
  LStretchS := 0.5 * LSlopeSum * FInvH;

  { A signed pitch offset can relax the string relative to the nominal
    note. The SAV square root requires a nonnegative potential, so keep
    only added tension there. A reduction acts on both polarizations as
    a linear wave correction at the current step. Its magnitude cannot
    exceed the compensated baseline stiffness. }
  LDeltaTBend := EffectiveBendDeltaT;
  FRelaxDeltaT := Min(0.0, LDeltaTBend);
  if FRelaxDeltaT < 0 then
    LRelaxSpeedSq := FC0Sq * (FRelaxDeltaT / FSpec.TensionN)
  else LRelaxSpeedSq := 0;
  LDeltaTBend := Max(0.0, LDeltaTBend);
  if LDeltaTBend <> FLastBendDeltaT then
  begin
    { The displacement update below assumes fixed tension. At fixed geometry
      the player's change in tension also does work (T_new - T_old) * stretch.
      Psi squared stores twice the potential plus epsilon. A release can
      remove at most the remaining energy in that auxiliary variable. }
    FPsi := Sqrt(Max(FPsiEps0, Sqr(FPsi) +
      2.0 * (LDeltaTBend - FLastBendDeltaT) * LStretchS));
    FLastBendDeltaT := LDeltaTBend;
  end;
  { Total nonlinear potential V_nl >= 0: Kirchhoff stretch + bend tension + unilateral frets/jawari }
  LNonlinV := (0.5 * FEAe / FSpec.LengthM) * Sqr(LStretchS);
  if LDeltaTBend > 0.0 then
    LNonlinV := LNonlinV + LDeltaTBend * LStretchS;

  LAlpha := Max(1.2, FFretboard.FretExponent);
  for I := 0 to FN - 1 do
  begin
    FGradU[I] := 0.0;
    FGradV[I] := 0.0;
    { Unilateral obstacle penetration delta = b_j - u_j > 0 }
    LDelta := FObstacleHeight[I] - FUn[I];
    if LDelta > 0.0 then
    begin
      LNonlinV := LNonlinV + (FObstacleStiffness[I] / (LAlpha + 1.0)) * Power(LDelta, LAlpha + 1.0);
      LFretForce := FObstacleStiffness[I] * Power(LDelta, LAlpha);
      if LFretForce > FLastMaxFretForce then
        FLastMaxFretForce := LFretForce;
      { Gradient of V_obs wrt u_j is -LFretForce (pushes string in +u away from fret) }
      FGradU[I] := FGradU[I] - LFretForce;
    end;
  end;

  { Re-synchronize passive SAV scalar cleanly when nonlinear energy vanishes }
  if LNonlinV < 1e-18 then
    FPsi := Sqrt(FPsiEps0);

  LInvPsi := 1.0 / Sqrt(2.0 * LNonlinV + FPsiEps0);

  { 3. Assemble Kirchhoff stretch + bend gradients and semi-implicit Newmark RHS }
  LTotalT := (FEAe / FSpec.LengthM) * LStretchS + LDeltaTBend;
  LStopGridIdx := Round(FStopRatio * ToFloat64(FN + 1)) - 1;

  LGradNormSq := AssembleStringForces(FUn, FVn, FUm1, FVm1, FExtForceU, FExtForceV,
    FObstacleHeight, FObstacleDamping, FGradU, FGradV, FRhsU, FRhsV,
    LTotalT, LInvMassCell, LInvPsi, LRelaxSpeedSq, LAlpha, LStopGridIdx);

  { Complete SAV midpoint contribution from u^(n-1) so psi^(n+1/2) = psi^(n-1/2) + 0.5*g.(u^(n+1)-u^(n-1)).
    When nonlinear energy is negligible (< 1e-11 J and zero fret contact), skip the
    two extra banded SAV Woodbury solves cleanly with zero audible or passivity impact! }
  LSavWeight := 0.0;
  if (LGradNormSq > 1e-22) and ((LNonlinV >= 1e-11) or (FLastMaxFretForce > 0.0)) then
  begin
    LSavDotDelta := 0.0;
    for I := 0 to FN - 1 do
      LSavDotDelta := LSavDotDelta + FGradU[I] * FUm1[I] + FGradV[I] * FVm1[I];
    LSavDotDelta := LSavDotDelta * (FRhoA * FH);
    for I := 0 to FN - 1 do
    begin
      FRhsU[I] := FRhsU[I] + 0.25 * FGradU[I] * LSavDotDelta;
      FRhsV[I] := FRhsV[I] + 0.25 * FGradV[I] * LSavDotDelta;
    end;
    LSavWeight := 0.25 * (FRhoA * FH);
  end;

  { 4. Continuous sub-grid left-hand stopping constraint (cached Z1 = A^-1 w + Woodbury!) }
  LStopAlpha := 0.0;
  if (FStopRatio > 0.005) and ((FStopForce01 > 0.005) or (FHarmonicTouch01 > 0.005)) then
  begin
    if (not FCachedStopValid) or (Abs(FStopRatio - FCachedStopRatio) > 2e-5) then
    begin
      CubicLagrangeWeights(FStopRatio * ToFloat64(FN + 1) - 1.0, FN, LBase, LW0, LW1, LW2, LW3);
      for I := 0 to FN - 1 do FStopVec[I] := 0.0;
      FStopVec[LBase]     := LW0;
      FStopVec[LBase + 1] := LW1;
      FStopVec[LBase + 2] := LW2;
      FStopVec[LBase + 3] := LW3;
      FSolverTrans.Solve(FStopVec, FCachedStopZ1);
      FCachedStopBase := LBase;
      FCachedStopW0 := LW0; FCachedStopW1 := LW1;
      FCachedStopW2 := LW2; FCachedStopW3 := LW3;
      FCachedStopM11 := LW0 * FCachedStopZ1[LBase] + LW1 * FCachedStopZ1[LBase + 1] +
                        LW2 * FCachedStopZ1[LBase + 2] + LW3 * FCachedStopZ1[LBase + 3];
      if FFretboard.Fretted then
        FCachedFretRateSq := FretStopRateSq;
      FCachedStopRatio := FStopRatio;
      FCachedStopValid := True;
    end
    else
    begin
      LBase := FCachedStopBase;
      LW0 := FCachedStopW0; LW1 := FCachedStopW1;
      LW2 := FCachedStopW2; LW3 := FCachedStopW3;
    end;

    if FHarmonicTouch01 > 0.05 then
    begin
      { Nodal natural/pinch harmonic: viscous velocity damping at exact node only! }
      LStopDispU := LW0 * FUn[LBase] + LW1 * FUn[LBase + 1] + LW2 * FUn[LBase + 2] + LW3 * FUn[LBase + 3];
      LStopDispV := LW0 * FVn[LBase] + LW1 * FVn[LBase + 1] + LW2 * FVn[LBase + 2] + LW3 * FVn[LBase + 3];
      LStopVelU := (LStopDispU - (LW0 * FUm1[LBase] + LW1 * FUm1[LBase + 1] + LW2 * FUm1[LBase + 2] + LW3 * FUm1[LBase + 3])) * FInvK;
      LStopVelV := (LStopDispV - (LW0 * FVm1[LBase] + LW1 * FVm1[LBase + 1] + LW2 * FVm1[LBase + 2] + LW3 * FVm1[LBase + 3])) * FInvK;
      LStopAlpha := (FHarmonicTouch01 * 1800.0) * FInvK;
      FRhsU[LBase]     := FRhsU[LBase]     + LStopAlpha * LW0 * (LStopDispU - FK * LStopVelU);
      FRhsU[LBase + 1] := FRhsU[LBase + 1] + LStopAlpha * LW1 * (LStopDispU - FK * LStopVelU);
      FRhsU[LBase + 2] := FRhsU[LBase + 2] + LStopAlpha * LW2 * (LStopDispU - FK * LStopVelU);
      FRhsU[LBase + 3] := FRhsU[LBase + 3] + LStopAlpha * LW3 * (LStopDispU - FK * LStopVelU);
      FRhsV[LBase]     := FRhsV[LBase]     + LStopAlpha * LW0 * (LStopDispV - FK * LStopVelV);
      FRhsV[LBase + 1] := FRhsV[LBase + 1] + LStopAlpha * LW1 * (LStopDispV - FK * LStopVelV);
      FRhsV[LBase + 2] := FRhsV[LBase + 2] + LStopAlpha * LW2 * (LStopDispV - FK * LStopVelV);
      FRhsV[LBase + 3] := FRhsV[LBase + 3] + LStopAlpha * LW3 * (LStopDispV - FK * LStopVelV);
    end
    else if FFretboard.Fretted then
    begin
      LStopAlpha := FStopForce01 * FCachedFretRateSq;
      ApplyFretHistory(FUn, FUm1, LStopAlpha, FRhsU);
      ApplyFretHistory(FVn, FVm1, LStopAlpha, FRhsV);
      LStopAlpha := CNewmarkTheta * LStopAlpha;
    end
    else
    begin
      { Fretless finger stop. }
      LStopAlpha := (FStopForce01 * FFretboard.FingerStiffness * 85.0) * LInvMassCell +
                    (FStopForce01 * 650.0) * FInvK;
    end;
  end;

  { 5. Solve BOTH polarizations coupled in exact O(N) via pre-factored banded LU + coupled Woodbury }
  SolveCoupledWoodbury(LStopAlpha, LSavWeight);

  { 6. Update SAV auxiliary scalar psi^(n+1/2) preserving exact discrete Hamiltonian passivity
       with Relaxed-SAV (R-SAV) passive upper-bound projection against secular psi drift! }
  if (LSavWeight > 1e-18) and (LGradNormSq > 1e-22) then
  begin
    LSavDotDelta := 0.0;
    for I := 0 to FN - 1 do
      LSavDotDelta := LSavDotDelta +
        FGradU[I] * (FUn1[I] - FUm1[I]) +
        FGradV[I] * (FVn1[I] - FVm1[I]);
    FPsi := FPsi + 0.5 * (FRhoA * FH) * LSavDotDelta;
    if (IsNan(FPsi)) or (IsInfinite(FPsi)) then
      FPsi := Sqrt(FPsiEps0)
    else
    begin
      { Passive Relaxed-SAV (Jiang et al.): compute true post-step V_nl(u(n+1), v(n+1));
        whenever |FPsi| > sqrt(2*V_nl + eps0), projecting FPsi -> sqrt(2*V_nl + eps0) strictly
        reduces discrete Hamiltonian energy (100% passive!) while preventing any secular
        psi drift from ever over-multiplying Kirchhoff tension and detuning the string! }
      LSlopeSum := Sqr(FUn1[0]) + Sqr(FVn1[0]);
      for I := 0 to FN - 2 do
        LSlopeSum := LSlopeSum + Sqr(FUn1[I + 1] - FUn1[I]) + Sqr(FVn1[I + 1] - FVn1[I]);
      { The next step supplies a new bridge displacement. Only the interior
        contribution to the stretch integral survives unchanged. }
      FSlopeBeforeBridge := LSlopeSum;
      FHasSlope := True;
      LSlopeSum := LSlopeSum + Sqr(FBridgeU - FUn1[FN - 1]) + Sqr(FBridgeV - FVn1[FN - 1]);
      LStretchS := 0.5 * LSlopeSum * FInvH;
      LNonlinVNext := (0.5 * FEAe / FSpec.LengthM) * Sqr(LStretchS);
      if LDeltaTBend > 0.0 then
        LNonlinVNext := LNonlinVNext + LDeltaTBend * LStretchS;
      if FLastMaxFretForce > 0.0 then
        for I := 0 to FN - 1 do
        begin
          LDelta := FObstacleHeight[I] - FUn1[I];
          if LDelta > 0.0 then
            LNonlinVNext := LNonlinVNext + (FObstacleStiffness[I] / (LAlpha + 1.0)) * Power(LDelta, LAlpha + 1.0);
        end;
      LPsiTrue := Sqrt(2.0 * LNonlinVNext + FPsiEps0);
      if Abs(FPsi) > LPsiTrue then
        FPsi := LPsiTrue;
    end;
  end;

  { 7. With zero initial twist and no torque, the homogeneous torsional
    system stays exactly zero. Once excited, solve every step until reset. }
  if FTorsionExcited then
  begin
    for I := 0 to FN - 1 do
    begin
      if I = 0 then LThm1v := 0.0 else LThm1v := FThn[I - 1];
      LTh0 := FThn[I];
      if I = FN - 1 then LThp1 := 0.0 else LThp1 := FThn[I + 1];
      LDxxTh := (LThp1 - 2.0 * LTh0 + LThm1v) * FInvH2;

      if I = 0 then LThm1v := 0.0 else LThm1v := FThm1[I - 1];
      if I = FN - 1 then LThp1 := 0.0 else LThp1 := FThm1[I + 1];
      LDxxThOld := (LThp1 - 2.0 * FThm1[I] + LThm1v) * FInvH2;

      FRhsTh[I] :=
        (2.0 * FThn[I] - FThm1[I]) * FInvK2 +
        (FSigma0 * 3.5) * FThm1[I] * FInvK -
        (FSigma1 * 2.5) * LDxxThOld * FInvK +
        FTorsionCSq * ((1.0 - 2.0 * CNewmarkTheta) * LDxxTh + CNewmarkTheta * LDxxThOld) +
        FExtTorque[I] / Max(1e-12, FThetaRotI * FH);
    end;
    FSolverTorsion.Solve(FRhsTh, FThn1);
  end;

  { 8. Compute exact physical bridge reaction forces (N) at x = L }
  LTotalT := FSpec.TensionN + FRelaxDeltaT + LDeltaTBend + (FEAe / FSpec.LengthM) * LStretchS;
  ABridgeForceU := LTotalT * (FUn1[FN - 1] - FBridgeU) * FInvH -
    FEI * (FUn1[FN - 2] - 2.0 * FUn1[FN - 1] + FBridgeU) * (FInvH2 * FInvH);
  ABridgeForceV := LTotalT * (FVn1[FN - 1] - FBridgeV) * FInvH -
    FEI * (FVn1[FN - 2] - 2.0 * FVn1[FN - 1] + FBridgeV) * (FInvH2 * FInvH);

  { 9. Rotate time-level pointers in O(1) (zero array copying!) }
  LTmp := FUm1; FUm1 := FUn; FUn := FUn1; FUn1 := LTmp;
  LTmp := FVm1; FVm1 := FVn; FVn := FVn1; FVn1 := LTmp;
  if FTorsionExcited then
  begin
    LTmp := FThm1; FThm1 := FThn; FThn := FThn1; FThn1 := LTmp;
  end;

  Inc(FQuietCheckCounter);
  if FQuietCheckCounter >= 512 then
  begin
    FQuietCheckCounter := 0;
    if (Abs(ABridgeForceU) < 1e-10) and (Abs(ABridgeForceV) < 1e-10) and
       (ComputeEnergyJ < 1e-15) then
      FIsQuiescent := True;
  end;

  ClearForces;
end;

function TSavPhysicalString.ComputeEnergyJ: Double;
var
  I: Integer;
  LKin, LPotT, LPotB, LDu, LDv, LDxxU, LDxxV, LUm1, LUp1, LVm1, LVp1: Double;
begin
  LKin := 0.0;
  LPotT := 0.0;
  LPotB := 0.0;

  for I := 0 to FN - 1 do
  begin
    LDu := (FUn[I] - FUm1[I]) * FInvK;
    LDv := (FVn[I] - FVm1[I]) * FInvK;
    LKin := LKin + 0.5 * FRhoA * FH * (LDu * LDu + LDv * LDv);

    if I = 0 then LUm1 := 0.0 else LUm1 := FUn[I - 1];
    if I = FN - 1 then LUp1 := FBridgeU else LUp1 := FUn[I + 1];
    if I = 0 then LVm1 := 0.0 else LVm1 := FVn[I - 1];
    if I = FN - 1 then LVp1 := FBridgeV else LVp1 := FVn[I + 1];

    LDxxU := (LUp1 - 2.0 * FUn[I] + LUm1) * FInvH2;
    LDxxV := (LVp1 - 2.0 * FVn[I] + LVm1) * FInvH2;
    LPotB := LPotB + 0.5 * FEI * FH * (LDxxU * LDxxU + LDxxV * LDxxV);
  end;

  LPotT := 0.5 * (FSpec.TensionN + FRelaxDeltaT) * FInvH * (Sqr(FUn[0]) + Sqr(FVn[0]));
  for I := 0 to FN - 2 do
    LPotT := LPotT + 0.5 * (FSpec.TensionN + FRelaxDeltaT) * FInvH *
      (Sqr(FUn[I + 1] - FUn[I]) + Sqr(FVn[I + 1] - FVn[I]));
  LPotT := LPotT + 0.5 * (FSpec.TensionN + FRelaxDeltaT) * FInvH *
    (Sqr(FBridgeU - FUn[FN - 1]) + Sqr(FBridgeV - FVn[FN - 1]));

  Result := LKin + LPotT + LPotB + 0.5 * Max(0.0, FPsi * FPsi - FPsiEps0);
end;

function TSavPhysicalString.GetDispU(const AIndex: Integer): Double;
begin
  Result := FUn[AIndex];
end;

function TSavPhysicalString.GetDispV(const AIndex: Integer): Double;
begin
  Result := FVn[AIndex];
end;

function TSavPhysicalString.GetVelU(const AIndex: Integer): Double;
begin
  Result := (FUn[AIndex] - FUm1[AIndex]) * FInvK;
end;

function TSavPhysicalString.GetVelV(const AIndex: Integer): Double;
begin
  Result := (FVn[AIndex] - FVm1[AIndex]) * FInvK;
end;

end.
