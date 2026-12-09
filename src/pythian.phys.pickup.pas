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
unit pythian.phys.pickup;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.strings.sav;

type
  TSavStringArray = array of TSavPhysicalString;

  { Precomputed spatial Gaussian aperture kernel for one coil on one string
    (zero per-sample Exp() overhead!) }
  TPickupCoilKernel = record
    Active: Boolean;
    ApplyPull: Boolean;
    IMin, IMax: Integer;
    Weights: array of Double;   { Normalized sum = 1.0 }
    Ratios: array of Double;    { x_i / L for magnetic pull injection }
    CoilWeight: Double;         { Blending weight in total pickup sum }
  end;

  TStringPickupCache = record
    Coils: array[0..3] of TPickupCoilKernel;
    CoilCount: Integer;
    GaugeWeight: Double;
  end;

  { 2D Nonlinear Faraday Electromagnetic Pickup + Passive Guitar RLC Circuit Load.
    - Integrates magnetic flux across precomputed finite spatial apertures
      (single-coil, dual-coil PAF humbucker with exact 19mm spacing, split P-bass,
      dual J-bass, blended bridge+neck switches)
    - Nonlinear 2D distance flux law generates authentic vertical/horizontal
      harmonic richness and subtle Alnico magnetic pull back onto string PDEs
    - Exact bilinear passive RLC coil + 250k/500k pot + cable capacitance + tone knob }
  TMagneticPickup = class
  private
    FSpec: TPickupSpec;
    FSimRate: Integer;
    FK: Double;
    FInvK: Double;
    FPrevFlux: array of Double;
    FCache: array of TStringPickupCache;
    FCacheBuilt: Boolean;
    FInitialized: Boolean;

    { Precomputed flux geometry constants }
    FZ0, FApSq, FExpHalf, FNormNum, FExpBlend, FEquilGrad: Double;

    { Bilinear 2nd-order RLC pickup resonance + 1st-order passive tone rolloff }
    FB0, FB1, FB2, FA1, FA2: Double;
    FZ1, FZ2: Double;
    FToneAlpha: Double;
    FToneState: Double;
    FDcPrevIn, FDcState: Double;
    FLastVoltage: Double;

    procedure InitCircuit;
    procedure BuildKernels(const AStrings: TSavStringArray);
    procedure InitCoilKernel(const AString: TSavPhysicalString;
      const APosFromBridgeM, ACoilWeight: Double; const AApplyPull: Boolean;
      out AKernel: TPickupCoilKernel);
    function EvalKernelFlux(const AString: TSavPhysicalString;
      const AKernel: TPickupCoilKernel; const APullScale: Double): Double; inline;
  public
    constructor Create(const ASpec: TPickupSpec; const ASimRate, AStringCount: Integer);
    procedure Reset;
    function ProcessStrings(const AStrings: TSavStringArray): Double;
    property LastVoltage: Double read FLastVoltage;
  end;

implementation

uses
  Math;

constructor TMagneticPickup.Create(const ASpec: TPickupSpec;
  const ASimRate, AStringCount: Integer);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  FInvK := Double(FSimRate);
  SetLength(FPrevFlux, Max(1, AStringCount));
  FCacheBuilt := False;
  InitCircuit;
  Reset;
end;

procedure TMagneticPickup.InitCircuit;
var
  LCtotal, LRcoil, LRload, LL, LOmega0, LFres, LQ, LW0, LCosW0, LSinW0, LAlpha, LA0: Double;
  LToneHz: Double;
begin
  FZ0 := Max(0.0012, FSpec.StringHeightM);
  FApSq := Sqr(Max(0.0015, FSpec.ApertureWidthM * 0.42));
  FExpHalf := 0.5 * Max(1.6, Min(3.0, FSpec.FluxExponent));
  { Exact blend between 1/d and 1/(d*sqrt(d)) covers gamma in [2.0..3.0] with ZERO Power()! }
  FExpBlend := Max(0.0, Min(1.0, (FExpHalf - 1.0) * 2.0));
  FNormNum := FZ0 * FZ0 + FApSq;
  FEquilGrad := (2.0 * FExpHalf * FZ0) / FNormNum;

  LL := Max(0.2, FSpec.InductanceH);
  LCtotal := Max(50e-12, FSpec.CapacitanceF + FSpec.CableCapacitanceF);
  LRcoil := Max(500.0, FSpec.ResistanceOhm);
  LRload := Max(50000.0, FSpec.LoadResistanceOhm);

  LOmega0 := 1.0 / Sqrt(LL * LCtotal);
  LFres := LOmega0 / (2.0 * Pi);
  LFres := LFres * (1.0 - 0.36 * Max(0.0, Min(1.0, FSpec.ToneRollOff01)));
  LFres := Max(900.0, Min(FSimRate * 0.40, LFres));

  LQ := 1.0 / (LRcoil * Sqrt(LCtotal / LL) + (1.0 / LRload) * Sqrt(LL / LCtotal));
  LQ := LQ * (1.0 - 0.42 * Max(0.0, Min(1.0, FSpec.ToneRollOff01)));
  LQ := Max(0.75, Min(3.6, LQ));

  LW0 := 2.0 * Pi * LFres / Double(FSimRate);
  LCosW0 := Cos(LW0);
  LSinW0 := Sin(LW0);
  LAlpha := LSinW0 / (2.0 * LQ);
  LA0 := 1.0 + LAlpha;

  FB0 := ((1.0 - LCosW0) * 0.5) / LA0;
  FB1 := (1.0 - LCosW0) / LA0;
  FB2 := FB0;
  FA1 := (-2.0 * LCosW0) / LA0;
  FA2 := (1.0 - LAlpha) / LA0;

  LToneHz := 14000.0 * Power(0.11, Max(0.0, Min(1.0, FSpec.ToneRollOff01)));
  LToneHz := Max(1100.0, Min(FSimRate * 0.42, LToneHz));
  FToneAlpha := 1.0 - Exp(-2.0 * Pi * LToneHz / Double(FSimRate));
end;

procedure TMagneticPickup.InitCoilKernel(const AString: TSavPhysicalString;
  const APosFromBridgeM, ACoilWeight: Double; const AApplyPull: Boolean;
  out AKernel: TPickupCoilKernel);
var
  LLen, LXCenter, LH, LSig, LInvTwoSig2, LWSum, LX, LDistX: Double;
  ICenter, I, LN, LCount: Integer;
begin
  AKernel := Default(TPickupCoilKernel);
  LN := AString.GridCount;
  LLen := AString.Spec.LengthM;
  LH := AString.GridSpacingM;
  LXCenter := Max(0.015, Min(LLen - 0.015, LLen - APosFromBridgeM));
  LSig := Max(LH * 0.75, FSpec.ApertureWidthM);
  LInvTwoSig2 := 1.0 / (2.0 * LSig * LSig);

  ICenter := Round(LXCenter / LH) - 1;
  AKernel.IMin := Max(0, ICenter - Ceil(2.8 * LSig / LH));
  AKernel.IMax := Min(LN - 1, ICenter + Ceil(2.8 * LSig / LH));
  LCount := AKernel.IMax - AKernel.IMin + 1;
  SetLength(AKernel.Weights, LCount);
  SetLength(AKernel.Ratios, LCount);

  LWSum := 0.0;
  for I := AKernel.IMin to AKernel.IMax do
  begin
    LX := Double(I + 1) * LH;
    LDistX := LX - LXCenter;
    AKernel.Weights[I - AKernel.IMin] := Exp(-LDistX * LDistX * LInvTwoSig2);
    AKernel.Ratios[I - AKernel.IMin] := LX / LLen;
    LWSum := LWSum + AKernel.Weights[I - AKernel.IMin];
  end;
  if LWSum > 1e-12 then
    for I := 0 to LCount - 1 do
      AKernel.Weights[I] := AKernel.Weights[I] / LWSum;

  AKernel.Active := LCount > 0;
  AKernel.ApplyPull := AApplyPull;
  AKernel.CoilWeight := ACoilWeight;
end;

procedure TMagneticPickup.BuildKernels(const AStrings: TSavStringArray);
var
  I, LCount, LC: Integer;
  LPos1, LPos2, LHalfSp, LW1, LW2: Double;
  LPull: Boolean;
begin
  LCount := Length(AStrings);
  SetLength(FCache, LCount);
  SetLength(FPrevFlux, LCount);
  LPull := FSpec.MagneticPullGain > 0.001;

  for I := 0 to LCount - 1 do
  begin
    FCache[I] := Default(TStringPickupCache);
    if AStrings[I].Spec.IsSympathetic then Continue;
    FCache[I].GaugeWeight := Power(AStrings[I].Spec.OuterRadiusM / 0.00035, 0.35);

    LPos1 := FSpec.PositionFromBridgeM;
    if (FSpec.Kind = pkSplitPBass) and (I < LCount div 2) then
      LPos1 := LPos1 + 0.024;

    LW2 := 0.0;
    if (FSpec.SecondPickupMix > 0.005) and (FSpec.SecondPositionFromBridgeM > 0.01) then
      LW2 := FSpec.SecondPickupMix;
    LW1 := 1.0 - LW2;

    LC := 0;
    if (FSpec.Kind = pkHumbuckerPAF) and (FSpec.CoilSpacingM > 0.002) then
    begin
      LHalfSp := 0.5 * FSpec.CoilSpacingM;
      InitCoilKernel(AStrings[I], LPos1 - LHalfSp, LW1 * 0.5, LPull, FCache[I].Coils[LC]); Inc(LC);
      InitCoilKernel(AStrings[I], LPos1 + LHalfSp, LW1 * 0.5, LPull, FCache[I].Coils[LC]); Inc(LC);
    end
    else
    begin
      InitCoilKernel(AStrings[I], LPos1, LW1, LPull, FCache[I].Coils[LC]); Inc(LC);
    end;

    if LW2 > 0.005 then
    begin
      LPos2 := FSpec.SecondPositionFromBridgeM;
      if (FSpec.Kind = pkHumbuckerPAF) and (FSpec.CoilSpacingM > 0.002) then
      begin
        LHalfSp := 0.5 * FSpec.CoilSpacingM;
        InitCoilKernel(AStrings[I], LPos2 - LHalfSp, LW2 * 0.5, False, FCache[I].Coils[LC]); Inc(LC);
        InitCoilKernel(AStrings[I], LPos2 + LHalfSp, LW2 * 0.5, False, FCache[I].Coils[LC]); Inc(LC);
      end
      else
      begin
        InitCoilKernel(AStrings[I], LPos2, LW2, False, FCache[I].Coils[LC]); Inc(LC);
      end;
    end;
    FCache[I].CoilCount := LC;
  end;
  FCacheBuilt := True;
end;

procedure TMagneticPickup.Reset;
var
  I: Integer;
begin
  for I := 0 to High(FPrevFlux) do
    FPrevFlux[I] := 1.0;
  FInitialized := False;
  FZ1 := 0.0;
  FZ2 := 0.0;
  FToneState := 0.0;
  FDcPrevIn := 0.0;
  FDcState := 0.0;
  FLastVoltage := 0.0;
end;

function TMagneticPickup.EvalKernelFlux(const AString: TSavPhysicalString;
  const AKernel: TPickupCoilKernel; const APullScale: Double): Double;
var
  I, K: Integer;
  LU, LV, LDenom, LInvRatio, LCellFlux, LW, LPullForce: Double;
begin
  Result := 0.0;
  for I := AKernel.IMin to AKernel.IMax do
  begin
    K := I - AKernel.IMin;
    LW := AKernel.Weights[K];
    LU := AString.GetDispU(I);
    if LU < -FZ0 * 0.68 then LU := -FZ0 * 0.68
    else if LU > FZ0 * 1.5 then LU := FZ0 * 1.5;
    LV := AString.GetDispV(I);
    LDenom := Sqr(FZ0 + LU) + Sqr(LV) + FApSq;
    LInvRatio := FNormNum / LDenom;
    if FExpBlend > 0.001 then
      LCellFlux := LInvRatio * (1.0 - FExpBlend + FExpBlend * Sqrt(LInvRatio))
    else
      LCellFlux := LInvRatio;
    Result := Result + LW * LCellFlux;

    if AKernel.ApplyPull and (APullScale > 0.0) then
    begin
      LPullForce := APullScale * LW * (FEquilGrad - (2.0 * FExpHalf * (FZ0 + LU) / LDenom) * LCellFlux);
      AString.AddForceAtRatio(AKernel.Ratios[K], LPullForce, 0.0, 0.0);
    end;
  end;
end;

function TMagneticPickup.ProcessStrings(const AStrings: TSavStringArray): Double;
var
  I, C, LCount: Integer;
  LFlux, LDeltaFlux, LEmfSum, LPullScale, LIn, LRlcOut, LDcOut: Double;
begin
  if (not FSpec.Enabled) or (FSpec.Kind = pkNone) or (Length(AStrings) = 0) then
  begin
    FLastVoltage := 0.0;
    Exit(0.0);
  end;

  LCount := Length(AStrings);
  if (not FCacheBuilt) or (Length(FCache) <> LCount) then
  begin
    BuildKernels(AStrings);
    FInitialized := False;
  end;

  LEmfSum := 0.0;
  { Real Alnico/ceramic pole-piece magnetic stiffness is ~3..8 N/m (~1% of string
    restoring stiffness), NOT 740 N/m! Over-scaled pull causes violent parametric
    Stratitis wolftones, fret slams, and +/-60..90 cent pitch warble. }
  LPullScale := FSpec.MagneticPullGain * 0.00008;

  for I := 0 to LCount - 1 do
  begin
    if FCache[I].CoilCount = 0 then Continue;

    if AStrings[I].IsQuiescent then
    begin
      LFlux := 1.0;
    end
    else
    begin
      LFlux := 0.0;
      for C := 0 to FCache[I].CoilCount - 1 do
        LFlux := LFlux + FCache[I].Coils[C].CoilWeight *
          EvalKernelFlux(AStrings[I], FCache[I].Coils[C], LPullScale);
    end;

    if not FInitialized then
    begin
      FPrevFlux[I] := LFlux;
      LDeltaFlux := 0.0;
    end
    else
    begin
      LDeltaFlux := -(LFlux - FPrevFlux[I]) * FInvK;
      FPrevFlux[I] := LFlux;
    end;

    LEmfSum := LEmfSum + LDeltaFlux * FCache[I].GaugeWeight;
  end;
  FInitialized := True;

  LIn := LEmfSum * 0.00125 * FSpec.OutputGain;

  LRlcOut := FB0 * LIn + FZ1;
  FZ1 := FB1 * LIn - FA1 * LRlcOut + FZ2;
  FZ2 := FB2 * LIn - FA2 * LRlcOut;
  if Abs(FZ1) < 1e-24 then FZ1 := 0.0;
  if Abs(FZ2) < 1e-24 then FZ2 := 0.0;

  FToneState := FToneState + FToneAlpha * (LRlcOut - FToneState);
  if Abs(FToneState) < 1e-24 then FToneState := 0.0;

  LDcOut := FToneState - FDcPrevIn + 0.9992 * FDcState;
  FDcPrevIn := FToneState;
  FDcState := LDcOut;
  if Abs(FDcState) < 1e-24 then FDcState := 0.0;

  FLastVoltage := LDcOut;
  Result := LDcOut;
end;

end.
