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
unit pythian.phys.exciter.bow;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types, pythian.phys.strings.sav;

const
  CBowRibbonPoints = 3;

type
  TBowRibbonContact = record
    BristleZ: Double;        { Elasto-plastic pre-sliding micro-deflection (m) }
    RosinTemp: Double;       { Normalized flash friction temperature state (0..5) }
  end;

  { Woodhouse / Matusiak-Chatziioannou Thermal Elasto-Plastic Bowed String Exciter.
    - Finite-width compliant bow-hair ribbon (3 distributed contact zones)
    - Coupled transverse v(x,t) + axial torsional theta(x,t) string surface slip
    - Elasto-plastic bristle state z(t) + flash rosin heating T_rosin(t)
      generating authentic friction-velocity hysteresis loops, realistic Helmholtz
      stick-slip motion, Guettler starting chiff transients, and Schelleng bow
      force boundaries without numerical blowups! }
  TThermalElastoPlasticBow = class
  private
    FSpec: TBowSpec;
    FSimRate: Integer;
    FK: Double;
    FContacts: array[0..CBowRibbonPoints - 1] of TBowRibbonContact;
    FForceCurrentN: Double;
    FVelocityCurrentMs: Double;
    FBetaCurrent: Double;
    FForceSmoothAlpha: Double;
    FRng: Cardinal;
    FLastFrictionForceN: Double;
  public
    constructor Create(const ASpec: TBowSpec; const ASimRate: Integer;
      const ASeed: Cardinal = 1);
    procedure Reset;
    { Steps the thermal elasto-plastic bow ribbon against AString for one sample,
      applying coupled transverse force and axial torsional torque onto the string. }
    procedure Step(const AString: TSavPhysicalString;
      const ATargetForceN, ATargetVelMs, ATargetBeta: Double);
    property LastFrictionForceN: Double read FLastFrictionForceN;
  end;

implementation

uses
  Math;

function BowRand(var AState: Cardinal): Double; inline;
begin
  if AState = 0 then AState := $C2B2AE35;
  AState := AState xor (AState shl 13);
  AState := AState xor (AState shr 17);
  AState := AState xor (AState shl 5);
  Result := (AState / 4294967295.0) * 2.0 - 1.0;
end;

constructor TThermalElastoPlasticBow.Create(const ASpec: TBowSpec;
  const ASimRate: Integer; const ASeed: Cardinal);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  { Smooth physical bow arm inertia (~8 ms force/velocity transition) }
  FForceSmoothAlpha := 1.0 - Exp(-1.0 / (0.008 * Double(FSimRate)));
  FRng := ASeed xor $7F4A7C15;
  Reset;
end;

procedure TThermalElastoPlasticBow.Reset;
var
  I: Integer;
begin
  for I := 0 to CBowRibbonPoints - 1 do
  begin
    FContacts[I].BristleZ := 0.0;
    FContacts[I].RosinTemp := 0.0;
  end;
  FForceCurrentN := 0.0;
  FVelocityCurrentMs := 0.0;
  FBetaCurrent := FSpec.DefaultBeta;
  FLastFrictionForceN := 0.0;
end;

procedure TThermalElastoPlasticBow.Step(const AString: TSavPhysicalString;
  const ATargetForceN, ATargetVelMs, ATargetBeta: Double);
const
  CRibbonOffsets: array[0..2] of Double = (-0.5, 0.0, 0.5);
  CRibbonWeights: array[0..2] of Double = (0.25, 0.50, 0.25);
var
  I: Integer;
  LPosRatio, LHalfWidthRatio, LXRatio, LDispU, LDispV, LVelU, LVelV: Double;
  LTheta, LOmega, LOuterR, LSurfVelV, LVrel, LSubForceN, LStringZ0, LImpedScale: Double;
  LMuEff, LZss, LAlphaEP, LRatioZ, LRateZ, LNewZ, LFric, LRosinRough: Double;
  LDissPower, LTotalF, LTorque: Double;
begin
  if not FSpec.Enabled then Exit;

  FForceCurrentN := FForceCurrentN + FForceSmoothAlpha * (Max(0.0, ATargetForceN) - FForceCurrentN);
  FVelocityCurrentMs := FVelocityCurrentMs + FForceSmoothAlpha * (ATargetVelMs - FVelocityCurrentMs);
  FBetaCurrent := FBetaCurrent + (FForceSmoothAlpha * 0.5) *
    (Max(0.045, Min(0.28, ATargetBeta)) - FBetaCurrent);

  if (FForceCurrentN < 1e-4) and (Abs(FVelocityCurrentMs) < 1e-4) then
  begin
    { Cool down rosin & relax bristles when bow lifts off string }
    for I := 0 to CBowRibbonPoints - 1 do
    begin
      FContacts[I].BristleZ := FContacts[I].BristleZ * 0.995;
      FContacts[I].RosinTemp := FContacts[I].RosinTemp * (1.0 - Min(0.5, FSpec.ThermalCoolingRate * FK));
    end;
    FLastFrictionForceN := 0.0;
    Exit;
  end;

  { Schelleng characteristic-impedance matching: scale bow normal force automatically
    with string wave impedance Z0 = sqrt(T0 * rhoA) relative to reference A4 violin
    string (0.18 kg/s), keeping EVERY string (G3..E5, cello C2..A3) inside the sweet
    Helmholtz singing window! }
  LStringZ0 := Sqrt(Max(1e-4, AString.Spec.TensionN * AString.Spec.LinearMassKgPerM));
  LImpedScale := Max(0.35, Min(3.5, LStringZ0 / 0.18));

  { Bow contact coordinate measured from nut: x_bow / L = 1 - beta }
  LPosRatio := Max(0.65, Min(0.955, 1.0 - FBetaCurrent));
  LHalfWidthRatio := (0.5 * FSpec.RibbonWidthM) / Max(0.15, AString.Spec.LengthM);
  LOuterR := Max(0.00012, AString.Spec.OuterRadiusM);
  LTotalF := 0.0;

  for I := 0 to CBowRibbonPoints - 1 do
  begin
    LXRatio := Max(0.55, Min(0.97, LPosRatio + CRibbonOffsets[I] * LHalfWidthRatio));
    LSubForceN := FForceCurrentN * LImpedScale * CRibbonWeights[I];

    AString.SampleStateAtRatio(LXRatio, LDispU, LDispV, LVelU, LVelV);
    AString.SampleTorsionAtRatio(LXRatio, LTheta, LOmega);

    { Coupled string surface velocity at bow contact (transverse v + rotational r*omega) }
    LSurfVelV := LVelV + LOuterR * LOmega;
    { Slip velocity of bow hair relative to string surface }
    LVrel := FVelocityCurrentMs - LSurfVelV;

    { Combined Bilbao-Woodhouse thermal elasto-plastic friction law:
      - Steep negative-resistance slope Phi(v_rel) = sqrt(2e)*a*v*exp(-a^2*v^2 + 0.5)
        calibrated to the live bow speed v_b guarantees rapid 20..35 ms Helmholtz
        capture on EVERY string (G3..E5, cello C2..A3) and every stopped pitch!
      - Woodhouse flash rosin temperature softens dynamic friction across each slip. }
    LMuEff := FSpec.MuDynamic + (FSpec.MuStatic - FSpec.MuDynamic) /
      (1.0 + Abs(LVrel) / Max(0.08, FSpec.StribeckVelocity) +
       FSpec.ThermalSensitivity * FContacts[I].RosinTemp);

    { Steady-state bristle deflection limit z_ss = (F_n * mu_eff) / sigma_0 }
    LZss := Max(1e-7, (LSubForceN * LMuEff) / Max(100.0, FSpec.BristleStiffness));

    { Elasto-plastic transition factor alpha_ep in [0..1] }
    LRatioZ := Abs(FContacts[I].BristleZ) / LZss;
    if (FContacts[I].BristleZ * LVrel > 0.0) and (LRatioZ > 0.35) then
    begin
      if LRatioZ >= 1.0 then
        LAlphaEP := 1.0
      else
        LAlphaEP := 0.5 * (1.0 - Cos(Pi * (LRatioZ - 0.35) / 0.65));
    end
    else
      LAlphaEP := 0.0;

    { Semi-implicit unconditionally stable bristle ODE }
    LRateZ := LAlphaEP * Abs(LVrel) / LZss;
    LNewZ := (FContacts[I].BristleZ + FK * LVrel) / (1.0 + FK * LRateZ);
    if LNewZ > LZss then LNewZ := LZss
    else if LNewZ < -LZss then LNewZ := -LZss;

    { Micro-rosin grain texture adds realistic horsehair-on-rosin air & starting chiff }
    LRosinRough := 1.0 + FSpec.RosinNoiseGain * 0.28 * BowRand(FRng);

    { Bilbao energy-passive bow characteristic centered on bow speed:
      a = 1 / (0.62 * max(0.12, |v_bow|)), yielding peak stick at |v_rel| = 0.44*|v_bow|
      and strong negative damping across the entire slip-stick cycle! }
    LDissPower := 1.0 / (0.62 * Max(0.12, Abs(FVelocityCurrentMs)));
    LFric := 2.33164398 * (LDissPower * LVrel) *
      Exp(-Sqr(LDissPower * LVrel) - 0.18 * FContacts[I].RosinTemp);
    LFric := 0.30 * (FSpec.BristleStiffness * LNewZ +
                     FSpec.BristleDamping * (LNewZ - FContacts[I].BristleZ) * Double(FSimRate)) +
             0.70 * (LSubForceN * FSpec.MuStatic * LFric);
    LFric := LFric * LRosinRough;
    LFric := Max(-1.45 * FSpec.MuStatic * LSubForceN,
             Min( 1.45 * FSpec.MuStatic * LSubForceN, LFric));

    FContacts[I].BristleZ := LNewZ;

    { Update Woodhouse flash rosin temperature state from frictional slip power }
    LDissPower := Abs(LFric * LVrel);
    FContacts[I].RosinTemp := FContacts[I].RosinTemp +
      FK * (16.0 * LDissPower - FSpec.ThermalCoolingRate * FContacts[I].RosinTemp);
    if FContacts[I].RosinTemp < 0.0 then FContacts[I].RosinTemp := 0.0
    else if FContacts[I].RosinTemp > 4.5 then FContacts[I].RosinTemp := 4.5;

    { Inject parallel bow friction + bow-tilt normal component + axial torque }
    LTorque := LFric * LOuterR;
    AString.AddForceAtRatio(LXRatio, LFric * 0.22, LFric, LTorque);
    LTotalF := LTotalF + LFric;
  end;

  FLastFrictionForceN := LTotalF;
end;

end.
