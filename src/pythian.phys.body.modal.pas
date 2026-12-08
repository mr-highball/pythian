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
unit pythian.phys.body.modal;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.linalg;

type
  { One physical structural-acoustic eigenmode of a 3D instrument body }
  TBodyEigenMode = record
    FreqHz: Double;
    DampingRatio: Double;
    ModalMassKg: Double;
    PhiBridgeU: Double;       { Bridge normal mode shape (1/sqrt(kg)) }
    PhiBridgeV: Double;       { Bridge parallel mode shape }
    RadGainL: Double;         { Left virtual microphone acoustic radiation gain }
    RadGainR: Double;         { Right virtual microphone acoustic radiation gain }
    { Discrete exact exponentially-damped 2nd-order state-space coefficients }
    A1, A2, BForce: Double;
    Q, QPrev: Double;         { Modal coordinate q^n and q^(n-1) }
  end;
  TBodyEigenModes = array of TBodyEigenMode;

  { Pure-Pascal 3D Orthotropic Soundboard + Bracing + Coupled Helmholtz Air Cavity
    Modal Bank with Bidirectional Bridge Mobility Coupling.

    1. Solves orthotropic Kirchhoff-Love flexural plate modes + Bessel circular
       membrane modes (banjo/shamisen) + coupled structural-acoustic Helmholtz
       cavity eigenproblem (A0/T1 guitar doublet, A0/B1-/B1+ violin signature)
       using our pure-Pascal Jacobi generalized eigensolver!
    2. Accepts custom 3D mesh eigenmodes extracted by Phase 5 pythian.phys.body.mesh.
    3. Exchanges force <-> bridge displacement bidirectionally with ALL strings at
       every audio sample -> automatic sympathetic resonance & realistic sustain! }
  TBodyModalBank = class
  private
    FSpec: TBodyModalSpec;
    FSimRate: Integer;
    FK: Double;
    FModes: TBodyEigenModes;
    FModeCount: Integer;
    FBridgeU: Double;
    FBridgeV: Double;
    FPrevBridgeU: Double;
    FPrevBridgeV: Double;
    FHalfSimRate: Double;
    FNormOut: Double;
    FBridgeScale: Double;
    FIsQuiescent: Boolean;
    FDcPrevL, FDcStateL, FDcPrevR, FDcStateR: Double;

    procedure FinalizeModeCoefficients;
    procedure BuildOrthotropicPlateAndCavity;
    procedure BuildCircularMembraneModes;
  public
    constructor Create(const ASpec: TBodyModalSpec; const ASimRate: Integer;
      const ASeed: Cardinal = 1);
    procedure LoadCustomModes(const AModes: TBodyEigenModes);
    procedure Reset;

    { Bidirectional step: takes summed normal & parallel bridge force (N) from all
      coupled strings, updates all structural-acoustic modes, writes live bridge
      displacement (m) back for the strings, and emits stereo virtual-mic audio! }
    procedure Step(const ABridgeForceU, ABridgeForceV: Double;
      out ABridgeDispU, ABridgeDispV, AMicLeft, AMicRight: Double);

    property ModeCount: Integer read FModeCount;
    property BridgeDispU: Double read FBridgeU;
    property BridgeDispV: Double read FBridgeV;
    function BridgeVelU: Double; inline;
    function BridgeVelV: Double; inline;
    function GetMode(const AIndex: Integer): TBodyEigenMode;
  end;

implementation

uses
  Math;

function BodyHashRand(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $27D4EB2D;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TBodyModalBank.Create(const ASpec: TBodyModalSpec;
  const ASimRate: Integer; const ASeed: Cardinal);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  FHalfSimRate := 0.5 * Double(FSimRate);
  FBridgeScale := FSpec.BridgeAdmittanceScale * 0.08;
  FNormOut := 0.0;
  FModeCount := 0;
  if FSpec.Enabled and (FSpec.Kind <> bkNone) then
  begin
    if FSpec.Kind in [bkBanjoMembrane, bkShamisenSkin] then
      BuildCircularMembraneModes
    else
      BuildOrthotropicPlateAndCavity;
  end;
  Reset;
end;

procedure TBodyModalBank.FinalizeModeCoefficients;
var
  I: Integer;
  LW0, LZeta, LWd, LR, LExpDamp: Double;
begin
  for I := 0 to FModeCount - 1 do
  begin
    LW0 := 2.0 * Pi * Max(25.0, Min(FSimRate * 0.42, FModes[I].FreqHz));
    LZeta := Max(0.0025, Min(0.35, FModes[I].DampingRatio * FSpec.DampingScale));
    LWd := LW0 * Sqrt(Max(0.01, 1.0 - LZeta * LZeta));
    LR := Exp(-LZeta * LW0 * FK);
    { Exact impulse-invariant 2nd-order modal oscillator:
      q[n+1] = 2*R*cos(Wd*k)*q[n] - R^2*q[n-1] + (k*R*sin(Wd*k)/(M*Wd))*F[n] }
    FModes[I].A1 := 2.0 * LR * Cos(LWd * FK);
    FModes[I].A2 := -LR * LR;
    LExpDamp := (FK * LR * Sin(LWd * FK)) / Max(1e-6, FModes[I].ModalMassKg * LWd);
    FModes[I].BForce := LExpDamp;
    FModes[I].Q := 0.0;
    FModes[I].QPrev := 0.0;
  end;
  FHalfSimRate := 0.5 * Double(FSimRate);
  FBridgeScale := FSpec.BridgeAdmittanceScale * 0.08;
  FNormOut := (FSpec.RadiationGain * 11.5) / Sqrt(Max(16.0, Double(FModeCount)));
end;

procedure TBodyModalBank.BuildCircularMembraneModes;
const
  { Exact zeros alpha_(m,n) of Bessel functions J_m(r) for circular drum head }
  CBesselZeros: array[0..23] of Double = (
    2.4048, 3.8317, 5.1356, 5.5201, 6.3802, 7.0156,
    7.5883, 8.4172, 8.6537, 8.7715, 9.7610, 9.9361,
    10.1735, 11.0647, 11.0864, 11.6198, 11.7915, 12.2251,
    12.3386, 13.0152, 13.3237, 13.3543, 13.5893, 14.3725
  );
var
  I, LTarget, LSeed: Integer;
  LF0, LFreq, LZeta, LPan, LPhiU, LPhiV, LRad, LMass: Double;
  LRng: Cardinal;
begin
  LTarget := Max(24, Min(MaxPhysicalBodyModes, FSpec.ModeCount));
  SetLength(FModes, LTarget);
  LRng := Cardinal(Ord(FSpec.Kind) * 7919 + 1337);
  { Fundamental drum-head tensioned resonance (banjo ~260..320 Hz, shamisen ~320..380 Hz) }
  if FSpec.Kind = bkShamisenSkin then LF0 := 340.0 else LF0 := 285.0;
  LMass := Max(0.018, FSpec.DensityKgM3 * Pi * Sqr(FSpec.LengthM * 0.5) * FSpec.ThicknessM);

  for I := 0 to LTarget - 1 do
  begin
    if I <= High(CBesselZeros) then
      LFreq := LF0 * (CBesselZeros[I] / CBesselZeros[0]) * (1.0 + 0.015 * BodyHashRand(LRng))
    else
      LFreq := LF0 * (CBesselZeros[High(CBesselZeros)] / CBesselZeros[0]) *
        Power(Double(I + 1) / Double(Length(CBesselZeros)), 0.88) *
        (1.0 + 0.03 * BodyHashRand(LRng));

    if LFreq > FSimRate * 0.40 then
    begin
      LTarget := I;
      Break;
    end;

    LZeta := 0.014 + 0.004 * Sqrt(LFreq / LF0);
    LPhiU := (0.45 + 0.55 * Abs(Cos(Double(I) * 1.17))) / Sqrt(LMass);
    LPhiV := LPhiU * 0.28;
    LRad := (1.0 / Power(Max(1.0, LFreq / LF0), 0.35)) * (0.65 + 0.35 * Abs(BodyHashRand(LRng)));
    LPan := BodyHashRand(LRng) * FSpec.MicStereoSpread * Min(1.0, Double(I) / 10.0);

    FModes[I].FreqHz := LFreq;
    FModes[I].DampingRatio := LZeta;
    FModes[I].ModalMassKg := LMass * (0.45 + 0.55 * (1.0 / (1.0 + 0.04 * I)));
    FModes[I].PhiBridgeU := LPhiU;
    FModes[I].PhiBridgeV := LPhiV;
    FModes[I].RadGainL := LRad * Cos((LPan + 1.0) * Pi * 0.25);
    FModes[I].RadGainR := LRad * Sin((LPan + 1.0) * Pi * 0.25);
  end;
  FModeCount := LTarget;
  SetLength(FModes, FModeCount);
  FinalizeModeCoefficients;
end;

procedure TBodyModalBank.BuildOrthotropicPlateAndCavity;
type
  TRawPlateMode = record
    FreqHz: Double;
    M, N: Integer;
    PhiU, PhiV, MonoStrength: Double;
  end;
var
  LRaw: array of TRawPlateMode;
  LCount, LTarget, M, N, I, J, LMinIdx, LCoupN: Integer;
  LDx, LDy, LDxy, LH, LNuRL, LPlateArea, LPlateMass, LThickness: Double;
  LLx, LLy, LFmn, LAsym, LBx, LBy, LPhiU, LPhiV, LMono: Double;
  LFA0, LAhole, LLeff, LMaxHz: Double;
  LKMat: TPhysDoubleMatrix;
  LMassDiag, LEvals: TPhysDoubleArray;
  LEvecs: TPhysDoubleMatrix;
  LCoupK, LOmegaP, LOmegaA, LRad, LPan, LZeta: Double;
  LTmp: TRawPlateMode;
  LRng: Cardinal;
begin
  LTarget := Max(24, Min(MaxPhysicalBodyModes, FSpec.ModeCount));
  LMaxHz := Min(12500.0, FSimRate * 0.40);
  LLx := Max(0.18, FSpec.LengthM);
  LLy := Max(0.14, FSpec.WidthM);
  LThickness := Max(0.0018, FSpec.ThicknessM);

  { Orthotropic Kirchhoff-Love bending rigidities (N*m) }
  LNuRL := FSpec.NuLR * (FSpec.ETransPa / Max(1e7, FSpec.ELongPa));
  LDx := (FSpec.ELongPa * Power(LThickness, 3)) / (12.0 * Max(0.2, 1.0 - FSpec.NuLR * LNuRL));
  LDy := (FSpec.ETransPa * Power(LThickness, 3)) / (12.0 * Max(0.2, 1.0 - FSpec.NuLR * LNuRL));
  LDxy := (FSpec.GxyPa * Power(LThickness, 3)) / 12.0;
  LH := FSpec.NuLR * LDy + 2.0 * LDxy;

  { Effective vibrating plate mass (~0.75 oval/guitar/violin outline factor) }
  LPlateArea := LLx * LLy * 0.76;
  LPlateMass := Max(0.04, FSpec.DensityKgM3 * LPlateArea * LThickness);
  LBx := Max(0.10, Min(0.90, FSpec.BridgeXRatio));
  LBy := Max(0.10, Min(0.90, FSpec.BridgeYRatio));

  { Enumerate candidate (m, n) orthotropic flexural eigenmodes }
  SetLength(LRaw, 40 * 32);
  LCount := 0;
  LRng := Cardinal(Ord(FSpec.Kind) * 2654435761 + 424242);
  for M := 1 to 32 do
  begin
    for N := 1 to 28 do
    begin
      LFmn := (Pi * 0.5) * Sqrt(
        (LDx * Power(Double(M) / LLx, 4) +
         2.0 * LH * Sqr(Double(M) / LLx) * Sqr(Double(N) / LLy) +
         LDy * Power(Double(N) / LLy, 4)) / Max(1e-4, FSpec.DensityKgM3 * LThickness));
      { Internal X-bracing / bass-bar + soundpost slight mode-splitting asymmetry }
      LAsym := 1.0 + FSpec.BracingAsymmetry * 0.14 * BodyHashRand(LRng);
      LFmn := LFmn * LAsym;
      if (LFmn < 48.0) or (LFmn > LMaxHz) then Continue;

      { Evaluate exact 2D mode shape at bridge (violin/cello bridge rocking strongly
        converts lateral bowing force F_v into normal top-plate pumping via bass-bar/soundpost!) }
      LPhiU := 2.0 * Sin(Double(M) * Pi * LBx) * Sin(Double(N) * Pi * (LBy + 0.04 * FSpec.BracingAsymmetry));
      if FSpec.Kind in [bkViolinSpruceMaple, bkViolaSpruceMaple, bkCelloSpruceMaple, bkContrabassSpruce] then
        LPhiV := 0.92 * LPhiU + 0.30 * 2.0 * Cos(Double(M) * Pi * LBx) * Sin(Double(N) * Pi * LBy)
      else
        LPhiV := 0.36 * 2.0 * Cos(Double(M) * Pi * LBx) * Sin(Double(N) * Pi * LBy);
      { Skip modes with exact zero admittance at the bridge }
      if (Abs(LPhiU) + Abs(LPhiV)) < 0.08 then Continue;

      { Monopole net volume-displacement coupling strength (largest for odd m, odd n!) }
      if ((M mod 2) = 1) and ((N mod 2) = 1) then
        LMono := 1.0 / Double(M * N)
      else
        LMono := 0.08 / Double(M * N);

      LRaw[LCount].FreqHz := LFmn;
      LRaw[LCount].M := M;
      LRaw[LCount].N := N;
      LRaw[LCount].PhiU := LPhiU;
      LRaw[LCount].PhiV := LPhiV;
      LRaw[LCount].MonoStrength := LMono;
      Inc(LCount);
    end;
  end;

  { Sort ascending by eigenfrequency }
  for I := 0 to LCount - 2 do
  begin
    LMinIdx := I;
    for J := I + 1 to LCount - 1 do
      if LRaw[J].FreqHz < LRaw[LMinIdx].FreqHz then
        LMinIdx := J;
    if LMinIdx <> I then
    begin
      LTmp := LRaw[I]; LRaw[I] := LRaw[LMinIdx]; LRaw[LMinIdx] := LTmp;
    end;
  end;

  if LCount > LTarget then LCount := LTarget;
  if LCount < 4 then Exit;

  { Solve true Fluid-Structure Interaction (FSI) coupling between lowest 4 plate modes
    and enclosed Helmholtz air cavity A0 using pure-Pascal GeneralizedDiagMassEigen! }
  if (FSpec.CavityVolumeM3 > 1e-5) and (FSpec.SoundholeRadiusM > 0.005) and
     (FSpec.CavityCoupling > 0.01) then
  begin
    LAhole := Pi * Sqr(FSpec.SoundholeRadiusM);
    LLeff := LThickness + 1.65 * FSpec.SoundholeRadiusM;
    LFA0 := (CSpeedOfSoundAir / (2.0 * Pi)) * Sqrt(LAhole / (FSpec.CavityVolumeM3 * LLeff));
    LFA0 := Max(48.0, Min(420.0, LFA0));

    LCoupN := Min(5, LCount + 1); { 4 lowest plate modes + 1 Helmholtz air piston mode }
    SetLength(LKMat, LCoupN, LCoupN);
    SetLength(LMassDiag, LCoupN);
    for I := 0 to LCoupN - 1 do
      for J := 0 to LCoupN - 1 do
        LKMat[I][J] := 0.0;

    LOmegaA := 2.0 * Pi * LFA0;
    LMassDiag[0] := 1.0;
    LKMat[0][0] := LOmegaA * LOmegaA;

    for I := 1 to LCoupN - 1 do
    begin
      LOmegaP := 2.0 * Pi * LRaw[I - 1].FreqHz;
      LMassDiag[I] := 1.0;
      LKMat[I][I] := LOmegaP * LOmegaP;
      LCoupK := FSpec.CavityCoupling * 0.42 * LRaw[I - 1].MonoStrength * LOmegaA * LOmegaP;
      LKMat[0][I] := -LCoupK;
      LKMat[I][0] := -LCoupK;
    end;

    GeneralizedDiagMassEigen(LKMat, LMassDiag, LCoupN, LEvals, LEvecs);

    { Insert coupled A0/T1/B1 hybrid modes at the front of our modal bank! }
    FModeCount := Min(LTarget, LCount + 1);
    SetLength(FModes, FModeCount);
    for I := 0 to LCoupN - 1 do
    begin
      LFmn := Sqrt(Max(100.0, LEvals[I])) / (2.0 * Pi);
      LPhiU := 0.0; LPhiV := 0.0; LRad := 0.0;
      for J := 1 to LCoupN - 1 do
      begin
        LPhiU := LPhiU + LEvecs[I][J] * LRaw[J - 1].PhiU;
        LPhiV := LPhiV + LEvecs[I][J] * LRaw[J - 1].PhiV;
      end;
      { Both soundhole air piston (LEvecs[I][0]) and plate monopole radiate strongly! }
      LRad := 1.35 * Abs(LEvecs[I][0]) + 0.95 * Abs(LPhiU) * 0.55;
      LZeta := 0.016 + 0.008 * Abs(LEvecs[I][0]);
      LPan := BodyHashRand(LRng) * FSpec.MicStereoSpread * 0.25; { Low A0/T1 stay centered & warm }

      FModes[I].FreqHz := LFmn;
      FModes[I].DampingRatio := LZeta;
      FModes[I].ModalMassKg := LPlateMass * 0.35;
      FModes[I].PhiBridgeU := LPhiU / Sqrt(Max(0.02, LPlateMass * 0.35));
      FModes[I].PhiBridgeV := LPhiV / Sqrt(Max(0.02, LPlateMass * 0.35));
      FModes[I].RadGainL := LRad * Cos((LPan + 1.0) * Pi * 0.25);
      FModes[I].RadGainR := LRad * Sin((LPan + 1.0) * Pi * 0.25);
    end;

    for I := LCoupN to FModeCount - 1 do
    begin
      J := I - 1;
      LFmn := LRaw[J].FreqHz;
      { Realistic wood internal viscoelastic loss rises slowly with frequency }
      LZeta := 0.009 + 0.0045 * Sqrt(LFmn / 250.0);
      LRad := (0.72 + 0.28 * LRaw[J].MonoStrength) / Power(Max(1.0, LFmn / 400.0), 0.32);
      LPan := BodyHashRand(LRng) * FSpec.MicStereoSpread * Min(1.0, (LFmn - 180.0) / 900.0);
      if LPan < -0.92 then LPan := -0.92 else if LPan > 0.92 then LPan := 0.92;

      FModes[I].FreqHz := LFmn;
      FModes[I].DampingRatio := LZeta;
      FModes[I].ModalMassKg := LPlateMass * 0.38;
      FModes[I].PhiBridgeU := LRaw[J].PhiU / Sqrt(Max(0.02, LPlateMass * 0.38));
      FModes[I].PhiBridgeV := LRaw[J].PhiV / Sqrt(Max(0.02, LPlateMass * 0.38));
      FModes[I].RadGainL := LRad * Cos((LPan + 1.0) * Pi * 0.25);
      FModes[I].RadGainR := LRad * Sin((LPan + 1.0) * Pi * 0.25);
    end;
  end
  else
  begin
    { Solid-body guitar / piano soundboard (no Helmholtz cavity) }
    FModeCount := LCount;
    SetLength(FModes, FModeCount);
    for I := 0 to FModeCount - 1 do
    begin
      LFmn := LRaw[I].FreqHz;
      LZeta := 0.010 + 0.005 * Sqrt(LFmn / 260.0);
      LRad := (0.68 + 0.32 * LRaw[I].MonoStrength) / Power(Max(1.0, LFmn / 420.0), 0.30);
      LPan := BodyHashRand(LRng) * FSpec.MicStereoSpread * Min(1.0, Double(I) / 14.0);

      FModes[I].FreqHz := LFmn;
      FModes[I].DampingRatio := LZeta;
      FModes[I].ModalMassKg := LPlateMass * 0.42;
      FModes[I].PhiBridgeU := LRaw[I].PhiU / Sqrt(Max(0.02, LPlateMass * 0.42));
      FModes[I].PhiBridgeV := LRaw[I].PhiV / Sqrt(Max(0.02, LPlateMass * 0.42));
      FModes[I].RadGainL := LRad * Cos((LPan + 1.0) * Pi * 0.25);
      FModes[I].RadGainR := LRad * Sin((LPan + 1.0) * Pi * 0.25);
    end;
  end;

  FinalizeModeCoefficients;
end;

procedure TBodyModalBank.LoadCustomModes(const AModes: TBodyEigenModes);
begin
  FModes := Copy(AModes);
  FModeCount := Length(FModes);
  if FModeCount > MaxPhysicalBodyModes then
  begin
    FModeCount := MaxPhysicalBodyModes;
    SetLength(FModes, FModeCount);
  end;
  FinalizeModeCoefficients;
  Reset;
end;

procedure TBodyModalBank.Reset;
var
  I: Integer;
begin
  for I := 0 to FModeCount - 1 do
  begin
    FModes[I].Q := 0.0;
    FModes[I].QPrev := 0.0;
  end;
  FBridgeU := 0.0; FPrevBridgeU := 0.0;
  FBridgeV := 0.0; FPrevBridgeV := 0.0;
  FDcPrevL := 0.0; FDcStateL := 0.0;
  FDcPrevR := 0.0; FDcStateR := 0.0;
  FIsQuiescent := True;
end;

procedure TBodyModalBank.Step(const ABridgeForceU, ABridgeForceV: Double;
  out ABridgeDispU, ABridgeDispV, AMicLeft, AMicRight: Double);
var
  I: Integer;
  LFModal, LQNew, LQVel, LDispU, LDispV, LRadL, LRadR, LMaxQ: Double;
  LOutL, LOutR: Double;
begin
  FPrevBridgeU := FBridgeU;
  FPrevBridgeV := FBridgeV;

  if (not FSpec.Enabled) or (FModeCount = 0) then
  begin
    FBridgeU := 0.0;
    FBridgeV := 0.0;
    ABridgeDispU := 0.0;
    ABridgeDispV := 0.0;
    AMicLeft := 0.0;
    AMicRight := 0.0;
    Exit;
  end;

  if FIsQuiescent then
  begin
    if (Abs(ABridgeForceU) < 1e-12) and (Abs(ABridgeForceV) < 1e-12) then
    begin
      FBridgeU := 0.0; FBridgeV := 0.0;
      ABridgeDispU := 0.0; ABridgeDispV := 0.0;
      AMicLeft := 0.0; AMicRight := 0.0;
      Exit;
    end;
    FIsQuiescent := False;
  end;

  LDispU := 0.0;
  LDispV := 0.0;
  LRadL := 0.0;
  LRadR := 0.0;
  LMaxQ := 0.0;

  for I := 0 to FModeCount - 1 do
  begin
    LFModal := FModes[I].PhiBridgeU * ABridgeForceU + FModes[I].PhiBridgeV * ABridgeForceV;
    LQNew := FModes[I].A1 * FModes[I].Q + FModes[I].A2 * FModes[I].QPrev + FModes[I].BForce * LFModal;
    if Abs(LQNew) < 1e-28 then LQNew := 0.0;
    if Abs(LQNew) > LMaxQ then LMaxQ := Abs(LQNew);
    LQVel := (LQNew - FModes[I].QPrev) * FHalfSimRate;
    FModes[I].QPrev := FModes[I].Q;
    FModes[I].Q := LQNew;

    { Sum physical bridge displacement (m) feeding BACK into all coupled strings! }
    LDispU := LDispU + LQNew * FModes[I].PhiBridgeU;
    LDispV := LDispV + LQNew * FModes[I].PhiBridgeV;

    { Far-field acoustic sound pressure is proportional to modal surface velocity/acceleration }
    LRadL := LRadL + LQVel * FModes[I].RadGainL;
    LRadR := LRadR + LQVel * FModes[I].RadGainR;
  end;

  if (LMaxQ < 1e-19) and (Abs(ABridgeForceU) < 1e-12) and (Abs(ABridgeForceV) < 1e-12) then
    FIsQuiescent := True;

  { Clamp bridge feedback gently to preserve unconditional coupled-system passivity }
  FBridgeU := Max(-0.0012, Min(0.0012, LDispU * FBridgeScale));
  FBridgeV := Max(-0.0012, Min(0.0012, LDispV * FBridgeScale));
  ABridgeDispU := FBridgeU;
  ABridgeDispV := FBridgeV;

  LOutL := LRadL * FNormOut;
  LOutR := LRadR * FNormOut;

  { Clean DC blocker (~15 Hz) on virtual stereo mic outputs }
  AMicLeft := LOutL - FDcPrevL + 0.9990 * FDcStateL;
  FDcPrevL := LOutL; FDcStateL := AMicLeft;
  if Abs(FDcStateL) < 1e-24 then FDcStateL := 0.0;

  AMicRight := LOutR - FDcPrevR + 0.9990 * FDcStateR;
  FDcPrevR := LOutR; FDcStateR := AMicRight;
  if Abs(FDcStateR) < 1e-24 then FDcStateR := 0.0;
end;

function TBodyModalBank.BridgeVelU: Double;
begin
  Result := (FBridgeU - FPrevBridgeU) * Double(FSimRate);
end;

function TBodyModalBank.BridgeVelV: Double;
begin
  Result := (FBridgeV - FPrevBridgeV) * Double(FSimRate);
end;

function TBodyModalBank.GetMode(const AIndex: Integer): TBodyEigenMode;
begin
  Result := FModes[AIndex];
end;

end.
