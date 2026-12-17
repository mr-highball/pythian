(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.drum.membrane;

{$mode delphi}
{$H+}

interface

uses
  pythian.percussion,
  pythian.phys.types,
  pythian.phys.drum.types;

const
  MaxMembraneModes = 24;

type
  { Energy-conserving coupled-form quadrature Bessel J(m,n) modal state:
    sweeping omega via nonlinear membrane tension NEVER injects spurious
    1/sin(w) energy and stays 100% rate-invariant across 48 / 96 / 192 kHz! }
  TMembraneModeState = record
    Ratio: Double;       { Bessel J(m,n) / alpha(0,1) eigenfrequency ratio }
    AzimuthM: Integer;   { 0 = radial symmetric, 1..4 = asymmetric overtones }
    BaseOmega: Double;   { rad/s at rest tension }
    DampRate: Double;    { 1/s decay rate }
    DecayCoeff: Double;  { precomputed Exp(-DampRate * FDt) }
    BaseCos: Double;     { precomputed Cos(Min(FMaxOmega, BaseOmega) * FDt) }
    BaseSin: Double;     { precomputed Sin(Min(FMaxOmega, BaseOmega) * FDt) }
    Re, Im: Double;      { Coupled-form complex resonator states (output = Im) }
    Gain: Double;        { Modal acoustic radiation weight }
  end;

  { Continuous coupled two-head circular membrane + Helmholtz shell chest +
    Hunt-Crossley Hertzian beater/stick contact + unilateral snare-wire bed.
    Never resets vibrating heads on rapid strokes — striking an already ringing
    membrane physically adds momentum to the live modes! }
  TPhysicalMembraneDrum = class
  private
    FKind: TPercussionKind;
    FSimRate: Integer;
    FDt: Double;
    FModeCount: Integer;
    FBaseHz: Double;
    FTensionModDepth: Double;
    FModes: array[0..MaxMembraneModes - 1] of TMembraneModeState;

    { Hunt-Crossley nonlinear beater/stick contact state }
    FBeaterActive: Boolean;
    FBeaterPos: Double;
    FBeaterVel: Double;
    FBeaterMass: Double;
    FBeaterStiff: Double;
    FImpulseScale: Double;
    FBeaterNoiseGain: Double;
    FBeaterHyst: Double;
    FBeaterRadius01: Double;
    FBeaterRimshot01: Double;
    FBeaterClickEnv: Double;
    FBeaterBp1, FBeaterBp2, FBeaterBpFreq: Double;
    FBrushEnv: Double;

    { Coupled Helmholtz air cavity + resonant bottom head (coupled-form!) }
    FCavityOmega: Double;
    FCavityDamp: Double;
    FCavRe, FCavIm: Double;
    FCavGain, FCavDrive: Double;

    { Unilateral snare-wire bed contact nonlinearity + sympathetic bleed }
    FHasSnareWires: Boolean;
    FWireTension01: Double;
    FWireMix01: Double;
    FWireNoiseGain: Double;
    FWireEnv: Double;
    FWireAttackEnv: Double;
    FWireHp1, FWireHp2, FWireLp1, FWireLp2: Double;
    FWireHighPass, FWireLowPass: Double;
    FWireBpFreq, FWireBpQ: Double;
    FWireBpS1, FWireBpS2: Double;
    FRngState: Cardinal;

    { Instantaneous membrane energy for nonlinear tension-stretch pitch bend }
    FMembraneEnergy: Double;
    FDcPrevIn, FDcState, FDcPole: Double;
    FOutScale: Double;
    { Precomputed bit-exact per-sample constants (mild render perf pass) }
    FMaxOmega: Double;
    FMemEnergyDecay: Double;
    FCavDecay, FCavCos, FCavSin: Double;
    FBeaterBpW0, FBeaterClickDecay, FBrushDecay: Double;
    FWireBpW0, FWireInvQ, FWireEnvDecay, FWireAtkDecay: Double;

    function NextWhiteNoise: Double; inline;
    function ModeSpatialCoupling(const AModeIdx: Integer; const ARadius01: Double): Double; inline;
  public
    constructor Create(const AKind: TPercussionKind; const ASimRate: Integer;
      const AQuality: TPhysicalQualityTier; const ARig: TPhysicalDrumRig;
      const AKit: TPercussionCharacter; const ASeed: Cardinal;
      const ATom: TPhysicalTom = phtMid);
    procedure Reset;
    procedure TriggerStrike(const AEvent: TDrumStrikeEvent; const ARig: TPhysicalDrumRig);
    { Injects sympathetic low-frequency air pressure (e.g. kick blast exciting snare wires) }
    procedure InjectSympatheticAir(const AAirSample, ABleedGain: Double); inline;
    { Steps one physics sample and returns dry close-mic + overhead radiation sample }
    function StepSample(out AOverheadSample: Double): Double;
    property BaseHz: Double read FBaseHz;
    property ModeCount: Integer read FModeCount;
  end;

implementation

uses
  pythian.audio,
  Math;

const
  { Exact normalized circular membrane Bessel zeros alpha(m,n) / alpha(0,1) }
  CBesselRatios: array[0..MaxMembraneModes - 1] of Double = (
    1.0000, 1.5933, 2.1355, 2.2954, 2.6531, 2.9173,
    3.1555, 3.5001, 3.5985, 3.6515, 4.0589, 4.1544,
    4.2304, 4.6012, 4.7107, 4.8321, 5.1310, 5.2584,
    5.4126, 5.6524, 5.8390, 6.0825, 6.3210, 6.5780
  );
  CBesselM: array[0..MaxMembraneModes - 1] of Integer = (
    0, 1, 2, 0, 3, 1,
    4, 2, 0, 5, 3, 1,
    6, 4, 2, 0, 5, 3,
    1, 6, 4, 2, 0, 5
  );

function FastTanh(const X: Double): Double; inline;
var
  E: Double;
begin
  if X >= 5.5 then Exit(1.0);
  if X <= -5.5 then Exit(-1.0);
  E := Exp(2.0 * X);
  Result := (E - 1.0) / (E + 1.0);
end;

function TPhysicalMembraneDrum.NextWhiteNoise: Double;
begin
  FRngState := FRngState xor (FRngState shl 13);
  FRngState := FRngState xor (FRngState shr 17);
  FRngState := FRngState xor (FRngState shl 5);
  Result := (ToFloat64(FRngState and $00FFFFFF) / ToFloat64($00800000)) - 1.0;
end;

function TPhysicalMembraneDrum.ModeSpatialCoupling(const AModeIdx: Integer;
  const ARadius01: Double): Double;
var
  R, X: Double;
  M: Integer;
begin
  R := Max(0.02, Min(0.92, ARadius01));
  M := FModes[AModeIdx].AzimuthM;
  X := 2.4048 * FModes[AModeIdx].Ratio * R;
  if M = 0 then
    Result := Cos(Min(1.57, X * 0.65)) * (1.0 - 0.62 * R * R)
  else
    Result := Power(Min(1.0, R * 2.15), Min(2, M)) * (1.0 - R) * (0.65 + 0.35 * Cos(X * 0.5));
end;

constructor TPhysicalMembraneDrum.Create(const AKind: TPercussionKind;
  const ASimRate: Integer; const AQuality: TPhysicalQualityTier;
  const ARig: TPhysicalDrumRig; const AKit: TPercussionCharacter;
  const ASeed: Cardinal; const ATom: TPhysicalTom);
var
  I: Integer;
  LTuneRatio, LDampBase, LFreqHz, LDecaySec, LNyq: Double;
  LDecayPower, LGainPower: Double;
begin
  inherited Create;
  FKind := AKind;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / ToFloat64(FSimRate);
  FDcPole := Exp(-2.0 * Pi * 22.0 * FDt);
  { Fresh noise per simulation step, referenced to the 48 kHz impact. }
  FBeaterNoiseGain := Sqrt(FSimRate / 48000.0);
  FWireHighPass := Exp(-2.0 * Pi * 520.0 * FDt);
  FWireLowPass := Exp(-2.0 * Pi * 5400.0 * FDt);
  FRngState := ASeed xor $6C078965;
  if FRngState = 0 then FRngState := $12345678;

  case AQuality of
    pqtDraft:    FModeCount := 12;
    pqtLuthiery: FModeCount := 24;
  else           FModeCount := 18;
  end;

  FHasSnareWires := False;
  FWireTension01 := ARig.SnareWireTension01;
  FWireMix01 := ARig.SnareWireMix01;
  { Convert force impulse into the modal velocity coordinate. The stick
    and kick beater drive different effective head masses. }
  FImpulseScale := 8.0;
  FCavDrive := 16.0;
  LDecayPower := 1.32;
  LGainPower := 1.12;
  FCavGain := 0.25;
  FOutScale := 0.68;
  FBeaterBpFreq := 2600.0;

  if AKind = pkKick then
  begin
    LTuneRatio := Power(2.0, ARig.KickTuneSemi / 12.0);
    case AKit of
      pcLiveRock:    FBaseHz := 55.0 * LTuneRatio;
      pcBrushedJazz: FBaseHz := 68.0 * LTuneRatio;
      pcWorldHand:   FBaseHz := 76.0 * LTuneRatio;
      pcOrchestral:  FBaseHz := 48.0 * LTuneRatio;
    else             FBaseHz := 58.0 * LTuneRatio;
    end;
    { Punchy acoustic kick decay (~160..260 ms) — weighty rock chest thump, never muddy sine drone! }
    LDampBase := 8.2 + 11.5 * ARig.KickDamp01;
    FTensionModDepth := 1.45 + 1.05 * ARig.KickPunch01;
    { Shell chest cavity sits right in the 85..105 Hz punch pocket }
    FCavityOmega := 2.0 * Pi * (FBaseHz * 1.55);
    FCavityDamp := 11.5 + 11.0 * ARig.KickDamp01;
    FCavGain := 0.50;
    FCavDrive := 87.0;
    FImpulseScale := 10.5;
    LDecayPower := 0.86;
    LGainPower := 0.70;
    FBeaterBpFreq := 2400.0 + 1500.0 * ARig.KickPunch01;
    FOutScale := 0.88;
  end
  else if AKind = pkSnare then
  begin
    LTuneRatio := Power(2.0, ARig.SnareTuneSemi / 12.0);
    case AKit of
      pcLiveRock:    FBaseHz := 184.0 * LTuneRatio;
      pcBrushedJazz: FBaseHz := 214.0 * LTuneRatio;
      pcWorldHand:   FBaseHz := 230.0 * LTuneRatio;
      pcOrchestral:  FBaseHz := 224.0 * LTuneRatio;
    else             FBaseHz := 196.0 * LTuneRatio;
    end;
    { On strong hits the head pitch rises toward the cavity. The longer-lived
      cavity then keeps the wires moving as the high modes decay. }
    LDampBase := 11.8 + 16.0 * ARig.SnareDamp01;
    FTensionModDepth := 0.53 + 0.38 * (1.0 - ARig.SnareDamp01);
    FCavityOmega := 2.0 * Pi * (FBaseHz * 1.27);
    FCavityDamp := 9.0 + 12.0 * ARig.SnareDamp01;
    FCavGain := 0.52;
    FCavDrive := 190.0;
    LDecayPower := 0.86;
    LGainPower := 0.37;
    FHasSnareWires := (AKit <> pcWorldHand) and (ARig.SnareWireMix01 > 0.02);
    { Each simulation sample draws fresh white noise. Keep its power per Hz
      constant at the 48 kHz Luthiery reference (4x), before the wire filters. }
    FWireNoiseGain := Sqrt(FSimRate / 192000.0);
    FWireBpFreq := 1750.0 + 1250.0 * ARig.SnareWireTension01;
    FWireBpQ := 0.80 + 0.32 * ARig.SnareWireTension01;
    FBeaterBpFreq := 2650.0 + 1050.0 * ARig.SnareWireTension01;
    FOutScale := 0.98;
  end
  else
  begin
    LTuneRatio := Power(2.0, ARig.SnareTuneSemi / 12.0);
    if AKind = pkTom then
      FBaseHz := PhysicalTomBaseHz[ATom] * LTuneRatio
    else
      FBaseHz := 125.0 * LTuneRatio;
    LDampBase := 9.5 + 14.0 * ARig.SnareDamp01;
    FTensionModDepth := 0.42;
    FCavityOmega := 2.0 * Pi * (FBaseHz * 1.05);
    FCavityDamp := 10.0;
    FCavGain := 0.35;
    FOutScale := 0.66;
  end;

  LNyq := ToFloat64(FSimRate) * 0.42;
  FMaxOmega := Pi * ToFloat64(FSimRate) * 0.85;
  for I := 0 to FModeCount - 1 do
  begin
    FModes[I].Ratio := CBesselRatios[I];
    FModes[I].AzimuthM := CBesselM[I];
    LFreqHz := FBaseHz * CBesselRatios[I];
    if LFreqHz > LNyq then
    begin
      FModeCount := I;
      Break;
    end;
    FModes[I].BaseOmega := 2.0 * Pi * LFreqHz;
    LDecaySec := 1.0 / (LDampBase * Power(CBesselRatios[I], LDecayPower));
    FModes[I].DampRate := 1.0 / Max(0.004, LDecaySec);
    FModes[I].DecayCoeff := Exp(-FModes[I].DampRate * FDt);
    FModes[I].BaseCos := Cos(Min(FMaxOmega, FModes[I].BaseOmega) * FDt);
    FModes[I].BaseSin := Sin(Min(FMaxOmega, FModes[I].BaseOmega) * FDt);
    FModes[I].Gain := 1.0 / Power(CBesselRatios[I], LGainPower);
    FModes[I].Re := 0.0;
    FModes[I].Im := 0.0;
  end;

  FMemEnergyDecay := Exp(-48.0 * FDt);
  FCavDecay := Exp(-FCavityDamp * FDt);
  FCavCos := Cos(FCavityOmega * FDt);
  FCavSin := Sin(FCavityOmega * FDt);
  FBeaterBpW0 := 2.0 * Sin(Pi * Min(0.36, FBeaterBpFreq * FDt));
  FBeaterClickDecay := Exp(-340.0 * FDt);
  FBrushDecay := Exp(-15.0 * FDt);
  FWireBpW0 := 2.0 * Sin(Pi * Min(0.36, FWireBpFreq * FDt));
  FWireInvQ := 1.0 / Max(0.65, FWireBpQ);
  FWireEnvDecay := Exp(-(6.0 + 8.0 * FWireTension01) * FDt);
  FWireAtkDecay := Exp(-(30.0 + 24.0 * FWireTension01) * FDt);

  Reset;
end;

procedure TPhysicalMembraneDrum.Reset;
var
  I: Integer;
begin
  for I := 0 to MaxMembraneModes - 1 do
  begin
    FModes[I].Re := 0.0;
    FModes[I].Im := 0.0;
  end;
  FBeaterActive := False;
  FBeaterPos := 0.0;
  FBeaterVel := 0.0;
  FBeaterClickEnv := 0.0;
  FBeaterBp1 := 0.0; FBeaterBp2 := 0.0;
  FBrushEnv := 0.0;
  FCavRe := 0.0; FCavIm := 0.0;
  FWireEnv := 0.0; FWireAttackEnv := 0.0;
  FWireHp1 := 0.0; FWireHp2 := 0.0;
  FWireLp1 := 0.0; FWireLp2 := 0.0;
  FWireBpS1 := 0.0; FWireBpS2 := 0.0;
  FMembraneEnergy := 0.0;
  FDcPrevIn := 0.0;
  FDcState := 0.0;
end;

procedure TPhysicalMembraneDrum.TriggerStrike(const AEvent: TDrumStrikeEvent;
  const ARig: TPhysicalDrumRig);
var
  V, LHard: Double;
  I: Integer;
begin
  V := Max(0.06, Min(1.0, AEvent.EffectiveVelocity01));
  LHard := Max(0.10, Min(1.0, AEvent.BeaterHardness01));
  FBeaterRadius01 := AEvent.StrikeRadius01;
  FBeaterRimshot01 := AEvent.Rimshot01;

  { Keep the Hertz exponent fixed at 3/2. Raising the exponent with
    hardness reduced force for millimetre-scale penetrations in metres.
    Stiffness below is in N/m^(3/2), calibrated together with impulse scale. }
  if FKind = pkKick then
  begin
    FBeaterMass := 0.030;
    FBeaterStiff := 2.0e5 * (0.45 + 1.35 * LHard) * (0.65 + 0.70 * ARig.KickPunch01);
    FBeaterHyst := 0.38;
    FBeaterPos := 0.0;
    FBeaterVel := 0.65 + 3.45 * Power(V, 1.25);
    FBeaterActive := True;
    { Warm woody beater-on-mylar impact slap }
    FBeaterClickEnv := V * (0.18 + 0.30 * ARig.KickPunch01 * LHard);
    FMembraneEnergy := Min(1.6, FMembraneEnergy + 0.95 * V * V);
  end
  else
  begin
    FBeaterMass := 0.010;
    FBeaterStiff := 1.2e6 * (0.45 + 1.35 * LHard);
    FBeaterHyst := 0.30;
    FBeaterPos := 0.0;
    FBeaterVel := 0.55 + 3.60 * Power(V, 1.22);
    FBeaterActive := True;
    { Controlled woody stick-on-coated-head crack (prevents 29 dB rimshot needle spikes!) }
    FBeaterClickEnv := V * (0.22 + 0.28 * LHard + 0.34 * AEvent.Rimshot01);
    if ARig.SnareStick = dbmWireBrush then
      FBrushEnv := Min(1.0, FBrushEnv + 0.78 * V);
    FMembraneEnergy := Min(1.2, FMembraneEnergy + 0.42 * V * V);
    { Snare wire instant transient snap on stick impact (proportional to hit force!) }
    if FHasSnareWires then
      FWireAttackEnv := Min(1.1, FWireAttackEnv * 0.25 + Power(V, 1.35) * (0.65 + 0.45 * FWireMix01));
    { Rimshot excites crisp woody upper shell/hoop modes continuously }
    if AEvent.Rimshot01 > 0.05 then
      for I := 3 to Min(FModeCount - 1, 11) do
        FModes[I].Im := FModes[I].Im + 0.27 * V * AEvent.Rimshot01 *
          IfThen((I and 1) = 0, 1.0, -1.0);
  end;
end;

procedure TPhysicalMembraneDrum.InjectSympatheticAir(const AAirSample, ABleedGain: Double);
begin
  if (not FHasSnareWires) or (ABleedGain <= 1e-5) then Exit;
  { Sympathetic kick pressure gently nudges snare bottom-head cavity -> subtle wire buzz }
  FCavIm := FCavIm + AAirSample * ABleedGain * 14.0 * FDt;
end;

function TPhysicalMembraneDrum.StepSample(out AOverheadSample: Double): Double;
var
  I: Integer;
  LMemDisp, LMemVel, LDelta, LDeltaDot, LForce, LStretch, LOmega, LDamp: Double;
  LC, LS, LNewRe, LNewIm, LCloseSum, LOverSum, LClick, LWire, LRattle, LNoise: Double;
  LF, LQ, LW0, LBand, LBpW0, LBpF, LWireContact: Double;
begin
  { 1) Step Hunt-Crossley nonlinear beater/stick contact against live membrane }
  LForce := 0.0;
  if FBeaterActive then
  begin
    LMemDisp := 0.0;
    LMemVel := 0.0;
    for I := 0 to Min(FModeCount - 1, 8) do
    begin
      LMemDisp := LMemDisp + FModes[I].Im * ModeSpatialCoupling(I, FBeaterRadius01);
      LMemVel := LMemVel + (FModes[I].Re * FModes[I].BaseOmega) * ModeSpatialCoupling(I, FBeaterRadius01);
    end;
    LDelta := FBeaterPos - LMemDisp * 0.003;
    if LDelta > 0.0 then
    begin
      LDeltaDot := FBeaterVel - LMemVel * 0.003;
      LForce := FBeaterStiff * LDelta * Sqrt(LDelta) * Max(0.0, 1.0 + FBeaterHyst * LDeltaDot);
      if LForce > 950.0 then LForce := 950.0;
      FBeaterVel := FBeaterVel - (LForce / FBeaterMass) * FDt;
      FBeaterPos := FBeaterPos + FBeaterVel * FDt;
    end
    else
    begin
      FBeaterPos := FBeaterPos + FBeaterVel * FDt;
      if (FBeaterVel <= 0.0) and (FBeaterPos < -0.0004) then
        FBeaterActive := False;
    end;
    if (FBeaterVel < -12.0) or (FBeaterPos > 0.02) then
      FBeaterActive := False;
  end;

  { 2) Step energy-conserving Coupled-Form Bessel J(m,n) modal bank }
  if FMembraneEnergy > 1e-12 then
    LStretch := Sqrt(1.0 + FTensionModDepth * Min(1.5, FMembraneEnergy))
  else
    LStretch := 1.0;
  LCloseSum := 0.0;
  LOverSum := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    LDamp := FModes[I].DecayCoeff;
    if LStretch = 1.0 then
    begin
      LC := FModes[I].BaseCos;
      LS := FModes[I].BaseSin;
    end
    else
    begin
      LOmega := FModes[I].BaseOmega * LStretch;
      if LOmega > FMaxOmega then LOmega := FMaxOmega;
      LC := Cos(LOmega * FDt);
      LS := Sin(LOmega * FDt);
    end;
    LNewRe := LDamp * (LC * FModes[I].Re - LS * FModes[I].Im);
    LNewIm := LDamp * (LS * FModes[I].Re + LC * FModes[I].Im);
    if LForce > 0.0 then
      LNewRe := LNewRe + (LForce * FImpulseScale) * ModeSpatialCoupling(I, FBeaterRadius01) * FDt;
    if LNewRe > 2.8 then LNewRe := 2.8 else if LNewRe < -2.8 then LNewRe := -2.8;
    if LNewIm > 2.8 then LNewIm := 2.8 else if LNewIm < -2.8 then LNewIm := -2.8;
    FModes[I].Re := LNewRe;
    FModes[I].Im := LNewIm;

    LCloseSum := LCloseSum + LNewIm * FModes[I].Gain;
    if I = 0 then
      LOverSum := LOverSum + LNewIm * FModes[I].Gain * 0.58
    else
      LOverSum := LOverSum + LNewIm * FModes[I].Gain * 1.12;
  end;

  { Fast-decaying membrane tension stretch (~35 ms punchy pitch drop on attack!) }
  FMembraneEnergy := FMembraneEnergy * FMemEnergyDecay + (LCloseSum * LCloseSum) * 6.0 * FDt;
  if FMembraneEnergy > 1.8 then FMembraneEnergy := 1.8;

  { 3) Coupled-form Helmholtz shell chest cavity + resonant bottom head }
  LDamp := FCavDecay;
  LC := FCavCos;
  LS := FCavSin;
  LNewRe := LDamp * (LC * FCavRe - LS * FCavIm) + LCloseSum * FCavDrive * FDt;
  LNewIm := LDamp * (LS * FCavRe + LC * FCavIm);
  if LNewRe > 2.5 then LNewRe := 2.5 else if LNewRe < -2.5 then LNewRe := -2.5;
  if LNewIm > 2.5 then LNewIm := 2.5 else if LNewIm < -2.5 then LNewIm := -2.5;
  FCavRe := LNewRe;
  FCavIm := LNewIm;

  { 4) Band-shaped wooden beater/stick transient slap + jazz wire brush sweep }
  LClick := 0.0;
  if (FBeaterClickEnv > 1e-5) or (Abs(FBeaterBp1) > 1e-6) then
  begin
    LNoise := NextWhiteNoise * FBeaterClickEnv * FBeaterNoiseGain;
    LBpW0 := FBeaterBpW0;
    LBpF := LNoise - FBeaterBp2 - 0.85 * FBeaterBp1;
    FBeaterBp1 := FBeaterBp1 + LBpW0 * LBpF;
    FBeaterBp2 := FBeaterBp2 + LBpW0 * FBeaterBp1;
    LClick := FBeaterBp1 * 0.85;
    FBeaterClickEnv := FBeaterClickEnv * FBeaterClickDecay;
  end;
  if FBrushEnv > 1e-5 then
  begin
    LClick := LClick + FBrushEnv * 0.20 * NextWhiteNoise;
    FBrushEnv := FBrushEnv * FBrushDecay;
  end;

  { 5) Coupled unilateral snare-wire bed (tight woody crack + crisp wire snap, zero detached hiss!) }
  LWire := 0.0;
  if FHasSnareWires then
  begin
    LRattle := Abs(FCavIm * 1.15 + LCloseSum * 0.55);
    if LRattle > 0.012 then
      FWireEnv := Max(FWireEnv, Min(1.1, Power((LRattle - 0.012) * 2.2, 1.12)));
    if (FWireEnv > 1e-5) or (FWireAttackEnv > 1e-5) then
    begin
      LNoise := NextWhiteNoise * FWireNoiseGain;
      { Smooth 5.4 kHz LPF + 520 Hz HPF + warm 1.7..3.0 kHz snare-wire body }
      FWireLp1 := FWireLowPass * FWireLp1 + (1.0 - FWireLowPass) * LNoise;
      FWireHp1 := FWireHighPass * (FWireHp1 + FWireLp1 - FWireLp2);
      FWireLp2 := FWireLp1;

      LW0 := FWireBpW0;
      LQ := FWireInvQ;
      LF := FWireHp1 - FWireBpS2 - LQ * FWireBpS1;
      FWireBpS1 := FWireBpS1 + LW0 * LF;
      FWireBpS2 := FWireBpS2 + LW0 * FWireBpS1;
      LBand := FWireBpS1;

      { Let the head modulate contact inside the slower wire decay.
        The floor keeps the modulation bounded as the wires settle. }
      LWireContact := 0.75 + 0.50 * Min(1.0, LRattle / Max(0.012, FWireEnv));
      LWire := (FWireAttackEnv * 0.50 + FWireEnv * 0.80 * LWireContact) * FWireMix01 *
        (0.60 * LBand + 0.40 * FWireHp1) * (0.82 + 0.30 * FWireTension01);
      FWireEnv := FWireEnv * FWireEnvDecay;
      FWireAttackEnv := FWireAttackEnv * FWireAtkDecay;
    end;
  end;

  { Combine close mic & overhead radiation + 22 Hz DC blocker + natural preamp saturation }
  if FKind = pkSnare then
  begin
    Result := (LCloseSum * 1.02 + FCavIm * FCavGain + LClick * 0.76 + LWire) * FOutScale;
    AOverheadSample := (LOverSum * 0.88 + FCavIm * FCavGain * 0.65 + LClick * 0.70 + LWire * 1.15) * FOutScale;
  end
  else
  begin
    Result := (LCloseSum * 0.86 + FCavIm * FCavGain + LClick * 1.15 + LWire) * FOutScale;
    AOverheadSample := (LOverSum * 0.78 + FCavIm * FCavGain * 0.55 + LClick * 1.05 + LWire * 1.15) * FOutScale;
  end;

  FDcState := Result - FDcPrevIn + FDcPole * FDcState;
  FDcPrevIn := Result;
  if FKind = pkSnare then
  begin
    { Console mic-preamp soft limiting rounds needle stick spikes while lifting warm shell body! }
    Result := 0.74 * FastTanh(FDcState * 1.48);
    AOverheadSample := 0.78 * FastTanh(AOverheadSample * 1.38);
  end
  else
  begin
    Result := 0.88 * FastTanh(FDcState * 1.05);
    AOverheadSample := 0.88 * FastTanh(AOverheadSample * 1.05);
  end;
end;

end.
