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
  TMembraneModeState = record
    Ratio: Double;       { Bessel J(m,n) / alpha(0,1) eigenfrequency ratio }
    AzimuthM: Integer;   { 0 = radial symmetric, 1..4 = asymmetric overtones }
    BaseOmega: Double;   { rad/s at rest tension }
    DampRate: Double;    { 1/s decay rate }
    Y1, Y2: Double;      { State-variable / 2nd-order modal oscillator states }
    Gain: Double;        { Modal radiation weight }
  end;

  { Continuous coupled two-head circular membrane + Helmholtz air cavity +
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
    FBeaterAlpha: Double;
    FBeaterHyst: Double;
    FBeaterRadius01: Double;
    FBeaterRimshot01: Double;
    FBeaterClickEnv: Double;
    FBeaterClickPhase: Double;
    FBrushEnv: Double;

    { Coupled Helmholtz air cavity + resonant bottom head (2nd-order resonator) }
    FCavityOmega: Double;
    FCavityDamp: Double;
    FCavU, FCavV: Double;
    FCavGain: Double;

    { Unilateral snare-wire bed contact nonlinearity + sympathetic bleed }
    FHasSnareWires: Boolean;
    FWireTension01: Double;
    FWireMix01: Double;
    FWireEnv: Double;
    FWireHp1, FWireHp2, FWireLp1, FWireLp2: Double;
    FWireBpFreq, FWireBpQ: Double;
    FWireBpS1, FWireBpS2: Double;
    FRngState: Cardinal;

    { Instantaneous membrane energy for nonlinear tension-stretch pitch bend }
    FMembraneEnergy: Double;
    FDcPrevIn, FDcState: Double;
    FOutScale: Double;

    function NextWhiteNoise: Double; inline;
    function ModeSpatialCoupling(const AModeIdx: Integer; const ARadius01: Double): Double; inline;
  public
    constructor Create(const AKind: TPercussionKind; const ASimRate: Integer;
      const AQuality: TPhysicalQualityTier; const ARig: TPhysicalDrumRig;
      const AKit: TPercussionCharacter; const ASeed: Cardinal);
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
  Math;

const
  { Exact normalized circular membrane Bessel zeros alpha(m,n) / alpha(0,1)
    where alpha(0,1) = 2.4048255577 }
  CBesselRatios: array[0..MaxMembraneModes - 1] of Double = (
    1.0000, { (0,1) fundamental }
    1.5933, { (1,1) first dipole }
    2.1355, { (2,1) quadrupole }
    2.2954, { (0,2) second radial }
    2.6531, { (3,1) }
    2.9173, { (1,2) }
    3.1555, { (4,1) }
    3.5001, { (2,2) }
    3.5985, { (0,3) }
    3.6518, { (5,1) }
    4.0589, { (3,2) }
    4.1544, { (6,1) }
    4.2304, { (1,3) }
    4.6012, { (4,2) }
    4.6512, { (7,1) }
    4.8316, { (2,3) }
    4.9033, { (0,4) }
    5.1309, { (5,2) }
    5.1460, { (8,1) }
    5.4150, { (3,3) }
    5.5200, { (1,4) }
    5.6500, { (6,2) }
    5.9800, { (4,3) }
    6.2080  { (0,5) }
  );
  CBesselM: array[0..MaxMembraneModes - 1] of Integer = (
    0, 1, 2, 0, 3, 1, 4, 2, 0, 5, 3, 6, 1, 4, 7, 2, 0, 5, 8, 3, 1, 6, 4, 0
  );

function FastTanh(const X: Double): Double; inline;
var
  E: Double;
begin
  if X >= 6.0 then Exit(1.0);
  if X <= -6.0 then Exit(-1.0);
  E := Exp(2.0 * X);
  Result := (E - 1.0) / (E + 1.0);
end;

function TPhysicalMembraneDrum.NextWhiteNoise: Double;
begin
  FRngState := FRngState xor (FRngState shl 13);
  FRngState := FRngState xor (FRngState shr 17);
  FRngState := FRngState xor (FRngState shl 5);
  Result := (Double(FRngState and $00FFFFFF) / Double($00800000)) - 1.0;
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
    { Radial J0(x) approximation: peak at center (r=0), vanishes at rim (r=1) }
    Result := Cos(Min(1.57, X * 0.65)) * (1.0 - 0.65 * R * R)
  else
    { Asymmetric Jm(x): zero at dead center (r=0), strong off-center (r=0.25..0.65)! }
    Result := Power(Min(1.0, R * 2.1), Min(2, M)) * (1.0 - R) * (0.65 + 0.35 * Cos(X * 0.5));
end;

constructor TPhysicalMembraneDrum.Create(const AKind: TPercussionKind;
  const ASimRate: Integer; const AQuality: TPhysicalQualityTier;
  const ARig: TPhysicalDrumRig; const AKit: TPercussionCharacter;
  const ASeed: Cardinal);
var
  I: Integer;
  LTuneRatio, LDampBase, LFreqHz, LDecaySec, LNyq: Double;
begin
  inherited Create;
  FKind := AKind;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / Double(FSimRate);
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
  FCavGain := 0.25;
  FOutScale := 1.0;

  if AKind = pkKick then
  begin
    LTuneRatio := Power(2.0, ARig.KickTuneSemi / 12.0);
    case AKit of
      pcLiveRock:    FBaseHz := 54.0 * LTuneRatio;
      pcBrushedJazz: FBaseHz := 68.0 * LTuneRatio;
      pcWorldHand:   FBaseHz := 76.0 * LTuneRatio;
      pcOrchestral:  FBaseHz := 46.0 * LTuneRatio;
    else             FBaseHz := 56.0 * LTuneRatio;
    end;
    LDampBase := 5.5 + 11.5 * ARig.KickDamp01;
    FTensionModDepth := 0.68 + 0.55 * ARig.KickPunch01; // Authentic kick pitch drop from tension!
    FCavityOmega := 2.0 * Pi * (FBaseHz * 0.86);
    FCavityDamp := 4.5 + 8.0 * ARig.KickDamp01;
    FCavGain := 0.62;
    FOutScale := 1.05;
  end
  else if AKind = pkSnare then
  begin
    LTuneRatio := Power(2.0, ARig.SnareTuneSemi / 12.0);
    case AKit of
      pcLiveRock:    FBaseHz := 178.0 * LTuneRatio;
      pcBrushedJazz: FBaseHz := 214.0 * LTuneRatio;
      pcWorldHand:   FBaseHz := 230.0 * LTuneRatio;
      pcOrchestral:  FBaseHz := 224.0 * LTuneRatio;
    else             FBaseHz := 192.0 * LTuneRatio;
    end;
    LDampBase := 7.5 + 16.0 * ARig.SnareDamp01;
    FTensionModDepth := 0.24 + 0.16 * (1.0 - ARig.SnareDamp01);
    FCavityOmega := 2.0 * Pi * (FBaseHz * 1.18);
    FCavityDamp := 9.0 + 10.0 * ARig.SnareDamp01;
    FCavGain := 0.30;
    FHasSnareWires := (AKit <> pcWorldHand) and (ARig.SnareWireMix01 > 0.02);
    FWireBpFreq := 2250.0 + 1450.0 * ARig.SnareWireTension01; // Warm crisp wires (never harsh 7.5 kHz!)
    FWireBpQ := 1.05 + 0.45 * ARig.SnareWireTension01;
    FOutScale := 1.08;
  end
  else
  begin
    { Toms / World hand / Rim }
    LTuneRatio := Power(2.0, ARig.SnareTuneSemi / 12.0);
    FBaseHz := 125.0 * LTuneRatio;
    LDampBase := 4.8 + 10.0 * ARig.SnareDamp01;
    FTensionModDepth := 0.36;
    FCavityOmega := 2.0 * Pi * (FBaseHz * 0.92);
    FCavityDamp := 6.0;
    FCavGain := 0.38;
    FOutScale := 0.86;
  end;

  LNyq := Double(FSimRate) * 0.42;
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
    { Higher modes damp proportionally faster (air + internal viscoelastic head loss) }
    LDecaySec := 1.0 / (LDampBase * Power(CBesselRatios[I], 1.18));
    FModes[I].DampRate := 1.0 / Max(0.004, LDecaySec);
    if AKind = pkKick then
      FModes[I].Gain := 1.0 / Power(CBesselRatios[I], 1.45)
    else
      FModes[I].Gain := 1.0 / Power(CBesselRatios[I], 1.02);
    FModes[I].Y1 := 0.0;
    FModes[I].Y2 := 0.0;
  end;

  Reset;
end;

procedure TPhysicalMembraneDrum.Reset;
var
  I: Integer;
begin
  for I := 0 to MaxMembraneModes - 1 do
  begin
    FModes[I].Y1 := 0.0;
    FModes[I].Y2 := 0.0;
  end;
  FBeaterActive := False;
  FBeaterPos := 0.0;
  FBeaterVel := 0.0;
  FBeaterClickEnv := 0.0;
  FBeaterClickPhase := 0.0;
  FBrushEnv := 0.0;
  FCavU := 0.0;
  FCavV := 0.0;
  FWireEnv := 0.0;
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
  V, LHard, LClickHz: Double;
  I: Integer;
begin
  V := Max(0.06, Min(1.0, AEvent.EffectiveVelocity01));
  LHard := Max(0.10, Min(1.0, AEvent.BeaterHardness01));
  FBeaterRadius01 := AEvent.StrikeRadius01;
  FBeaterRimshot01 := AEvent.Rimshot01;

  { Configure Hunt-Crossley beater mass, stiffness & nonlinearity from beater material }
  if FKind = pkKick then
  begin
    FBeaterMass := 0.032; // 32g bass drum beater
    FBeaterStiff := 2.4e5 * (0.45 + 1.35 * LHard) * (0.65 + 0.70 * ARig.KickPunch01);
    FBeaterAlpha := 1.65 + 0.65 * LHard;
    FBeaterHyst := 0.35;
    FBeaterPos := 0.0;
    FBeaterVel := 0.55 + 3.65 * Power(V, 1.30);
    FBeaterActive := True;
    { Crisp beater-on-mylar contact slap scaled by beater hardness & KickPunch01 }
    FBeaterClickEnv := V * (0.14 + 0.32 * ARig.KickPunch01 * LHard);
    LClickHz := 1650.0 + 1800.0 * LHard;
    FBeaterClickPhase := 2.0 * Pi * LClickHz * FDt;
    { Seed instantaneous tension stretch for realistic attack pitch drop }
    FMembraneEnergy := Min(1.5, FMembraneEnergy + 0.62 * V * V);
  end
  else
  begin
    FBeaterMass := 0.011; // 11g drumstick tip effective mass
    FBeaterStiff := 4.8e5 * (0.40 + 1.40 * LHard);
    FBeaterAlpha := 1.75 + 0.55 * LHard;
    FBeaterHyst := 0.28;
    FBeaterPos := 0.0;
    FBeaterVel := 0.50 + 3.80 * Power(V, 1.28);
    FBeaterActive := True;
    FBeaterClickEnv := V * (0.12 + 0.28 * LHard + 0.35 * AEvent.Rimshot01);
    LClickHz := 2600.0 + 1600.0 * LHard;
    FBeaterClickPhase := 2.0 * Pi * LClickHz * FDt;
    if ARig.SnareStick = dbmWireBrush then
      FBrushEnv := Min(1.0, FBrushEnv + 0.75 * V);
    FMembraneEnergy := Min(1.2, FMembraneEnergy + 0.35 * V * V);
    { Rimshot immediately excites upper shell/hoop modes without resetting low modes! }
    if AEvent.Rimshot01 > 0.05 then
      for I := 4 to Min(FModeCount - 1, 11) do
        FModes[I].Y2 := FModes[I].Y2 + 0.22 * V * AEvent.Rimshot01 *
          IfThen((I and 1) = 0, 1.0, -1.0);
  end;
end;

procedure TPhysicalMembraneDrum.InjectSympatheticAir(const AAirSample, ABleedGain: Double);
begin
  if (not FHasSnareWires) or (ABleedGain <= 1e-5) then Exit;
  { Sympathetic kick pressure drives snare Helmholtz cavity & resonant bottom head
    with dimensionally matched cavity acceleration -> authentic subtle wire buzz }
  FCavV := FCavV + (AAirSample * ABleedGain * 0.22) * (FCavityOmega * FCavityOmega) * FDt;
end;

function TPhysicalMembraneDrum.StepSample(out AOverheadSample: Double): Double;
var
  I: Integer;
  LMemDisp, LMemVel, LDelta, LDeltaDot, LForce, LStretch, LOmega, LDamp: Double;
  LA1, LB0, LNewY, LCloseSum, LOverSum, LCavAcc, LClick, LWire, LRattle, LNoise: Double;
  LF, LQ, LW0, LAlpha, LBand: Double;
begin
  { 1) Compute live membrane displacement at beater strike point & step Hunt-Crossley contact }
  LForce := 0.0;
  if FBeaterActive then
  begin
    LMemDisp := 0.0;
    LMemVel := 0.0;
    for I := 0 to Min(FModeCount - 1, 9) do
    begin
      LMemDisp := LMemDisp + FModes[I].Y1 * ModeSpatialCoupling(I, FBeaterRadius01);
      LMemVel := LMemVel + (FModes[I].Y1 - FModes[I].Y2) * Double(FSimRate) * ModeSpatialCoupling(I, FBeaterRadius01);
    end;
    LDelta := FBeaterPos - LMemDisp * 0.004;
    if LDelta > 0.0 then
    begin
      LDeltaDot := FBeaterVel - LMemVel * 0.004;
      LForce := FBeaterStiff * Power(LDelta, FBeaterAlpha) * Max(0.0, 1.0 + FBeaterHyst * LDeltaDot);
      if LForce > 1600.0 then LForce := 1600.0;
      FBeaterVel := FBeaterVel - (LForce / FBeaterMass) * FDt;
      FBeaterPos := FBeaterPos + FBeaterVel * FDt;
    end
    else
    begin
      FBeaterPos := FBeaterPos + FBeaterVel * FDt;
      if (FBeaterVel <= 0.0) and (FBeaterPos < -0.0005) then
        FBeaterActive := False;
    end;
    if (FBeaterVel < -12.0) or (FBeaterPos > 0.02) then
      FBeaterActive := False;
  end;

  { 2) Step circular Bessel J(m,n) modal bank with nonlinear tension pitch modulation }
  LStretch := Sqrt(1.0 + FTensionModDepth * Min(1.4, FMembraneEnergy));
  LCloseSum := 0.0;
  LOverSum := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    LOmega := FModes[I].BaseOmega * LStretch;
    if LOmega > Pi * Double(FSimRate) * 0.85 then
      LOmega := Pi * Double(FSimRate) * 0.85;
    LDamp := Exp(-FModes[I].DampRate * FDt);
    LA1 := 2.0 * LDamp * Cos(LOmega * FDt);
    LB0 := LDamp * LDamp;
    LNewY := LA1 * FModes[I].Y1 - LB0 * FModes[I].Y2;
    if LForce > 0.0 then
      LNewY := LNewY + (LForce * 0.0085) * ModeSpatialCoupling(I, FBeaterRadius01) * Sin(LOmega * FDt);
    { Clamp extreme mode runaway }
    if LNewY > 4.0 then LNewY := 4.0
    else if LNewY < -4.0 then LNewY := -4.0;
    FModes[I].Y2 := FModes[I].Y1;
    FModes[I].Y1 := LNewY;

    LCloseSum := LCloseSum + LNewY * FModes[I].Gain;
    { Overheads pick up slightly more upper shell/head modes than close mic }
    if I = 0 then
      LOverSum := LOverSum + LNewY * FModes[I].Gain * 0.62
    else
      LOverSum := LOverSum + LNewY * FModes[I].Gain * 1.15;
  end;

  { Update smoothed membrane energy envelope for tension modulation }
  FMembraneEnergy := FMembraneEnergy * Exp(-26.0 * FDt) + (LCloseSum * LCloseSum) * 16.0 * FDt;
  if FMembraneEnergy > 1.8 then FMembraneEnergy := 1.8;

  { 3) Step coupled Helmholtz air cavity + resonant bottom head }
  LCavAcc := -(FCavityOmega * FCavityOmega) * FCavU - FCavityDamp * FCavV +
    (LCloseSum * FCavityOmega * FCavityOmega * 0.42);
  FCavV := FCavV + LCavAcc * FDt;
  FCavU := FCavU + FCavV * FDt;
  if FCavU > 3.0 then FCavU := 3.0 else if FCavU < -3.0 then FCavU := -3.0;

  { 4) Beater/Stick impact transient & jazz wire-brush sweep }
  LClick := 0.0;
  if FBeaterClickEnv > 1e-5 then
  begin
    LNoise := NextWhiteNoise;
    LClick := FBeaterClickEnv * (0.55 * LNoise + 0.45 * Sin(FBeaterClickPhase * 12.0));
    FBeaterClickEnv := FBeaterClickEnv * Exp(-420.0 * FDt);
  end;
  if FBrushEnv > 1e-5 then
  begin
    LClick := LClick + FBrushEnv * 0.22 * NextWhiteNoise;
    FBrushEnv := FBrushEnv * Exp(-14.0 * FDt);
  end;

  { 5) Unilateral snare-wire contact nonlinearity coupled to bottom head + cavity }
  LWire := 0.0;
  if FHasSnareWires then
  begin
    LRattle := Abs(FCavU * 1.35 + LCloseSum * 0.65);
    { Unilateral threshold: whisper-soft hits stay woody; loud hits explode with wire snap }
    if LRattle > 0.025 then
      FWireEnv := Max(FWireEnv, Min(1.4, Power((LRattle - 0.025) * 2.6, 1.15)));
    if FWireEnv > 1e-5 then
    begin
      LNoise := NextWhiteNoise;
      { 2-pole SVF bandpass centered at FWireBpFreq (2.25..3.7 kHz) -> warm crisp wires }
      LW0 := 2.0 * Sin(Pi * Min(0.38, FWireBpFreq * FDt));
      LQ := 1.0 / Max(0.6, FWireBpQ);
      LF := LNoise - FWireBpS2 - LQ * FWireBpS1;
      FWireBpS1 := FWireBpS1 + LW0 * LF;
      FWireBpS2 := FWireBpS2 + LW0 * FWireBpS1;
      LBand := FWireBpS1;
      { Add subtle silky upper sizzle (LPF at 8.5 kHz, HPF at 1.4 kHz) }
      LAlpha := Exp(-2.0 * Pi * 7500.0 * FDt);
      FWireLp1 := LAlpha * FWireLp1 + (1.0 - LAlpha) * LNoise;
      FWireHp1 := 0.86 * (FWireHp1 + FWireLp1 - FWireLp2);
      FWireLp2 := FWireLp1;
      LWire := FWireEnv * FWireMix01 * (0.72 * LBand + 0.28 * FWireHp1) * (0.80 + 0.35 * FWireTension01);
      FWireEnv := FWireEnv * Exp(-(11.5 + 14.0 * FWireTension01) * FDt);
    end;
  end;

  { Combine close mic & overhead radiation + gentle DC blocker & analog soft-clip safety }
  Result := (LCloseSum + FCavU * FCavGain + LClick + LWire) * FOutScale;
  AOverheadSample := (LOverSum + FCavU * FCavGain * 0.55 + LClick * 0.85 + LWire * 1.18) * FOutScale;

  { 18 Hz DC blocker }
  FDcState := Result - FDcPrevIn + 0.9985 * FDcState;
  FDcPrevIn := Result;
  Result := 0.94 * FastTanh(FDcState * 1.06);
  AOverheadSample := 0.94 * FastTanh(AOverheadSample * 1.06);
end;

end.
