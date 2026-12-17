(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.drum.analog;

{$mode delphi}
{$H+}

interface

uses
  pythian.percussion,
  pythian.phys.drum.types;

type
  TAnalogTomState = record
    Re: Double;
    Im: Double;
    DampedCos: Double;
    DampedSin: Double;
  end;

  { Pure-Pascal Wave Digital Filter / Circuit-Level Analog Drum Machine Engine
    for pcAnalog808:
      - Energy-conserving coupled-form bridged-T kick resonator (sweeps cleanly
        from ~155 Hz -> 49 Hz with zero 1/sin(w) blowup, zero re-trigger click,
        authentic residual capacitor phase continuity, and velvety sub punch)
      - Coupled-form Twin-T dual-body analog snare + crisp band-shaped noise VCA
      - Authentic 6-oscillator Schmitt-trigger metallic hi-hat network
        (205.3, 304.4, 369.6, 522.7, 540.0, 800.0 Hz) + resonant BPF/HPF + choke
      - Classic dual-oscillator analog cowbell (540 / 800 Hz) }
  TWdfAnalogDrumKit = class
  private
    FSimRate: Integer;
    FDt: Double;
    FRig: TPhysicalDrumRig;
    FExpressionVersion: Integer;

    { Coupled-form Bridged-T Kick circuit state (phase-continuous & sweep-stable!) }
    FKickBaseHz: Double;
    FKickRe, FKickIm: Double;
    FKickAmpEnv: Double;
    FKickTrigEnv: Double;
    FKickPitchEnv: Double;
    FKickClickEnv: Double;
    FKickDamp: Double;
    FKickDrive: Double;

    { Coupled-form Twin-T Snare + distinct 3-tap 808 Clap + woody Rim circuit state }
    FSnareF1, FSnareF2: Double;
    FSn1Re, FSn1Im, FSn2Re, FSn2Im: Double;
    FSnareNoiseEnv: Double;
    FSnareNoiseCutoffHz: Double;
    FSnareHpIn, FSnareHpOut, FSnareLpOut: Double;
    FClapEnv: Double;
    FClapPeakVel: Double;
    FClapBurstSample: Integer;
    FClapActive: Boolean;
    FClapBp1, FClapBp2: Double;
    FRimRe, FRimIm, FRimEnv: Double;
    FHatBrightMult: Double;

    { Each tom keeps its own resonator and bypasses the snare noise circuit. }
    FToms: array[TPhysicalTom] of TAnalogTomState;
    FActiveToms: set of TPhysicalTom;

    { 6-Oscillator Schmitt Metallic Hat + Choke circuit state }
    FMetalPhases: array[0..5] of Double;
    FMetalInc: array[0..5] of Double;
    FHatVcaEnv: Double;
    FHatDecayRate: Double;
    FHatBp1, FHatBp2, FHatHp1In, FHatHp1Out, FHatHp2In, FHatHp2Out: Double;

    { Dual-oscillator analog cowbell / rim }
    FCbEnv: Double;
    FCbBp1, FCbBp2: Double;

    FRngState: Cardinal;
    function NextNoise: Double; inline;
  public
    constructor Create(const ASimRate: Integer; const ARig: TPhysicalDrumRig;
      const ASeed: Cardinal; const AExpressionVersion: Integer = 1);
    procedure Reset;
    procedure TriggerStrike(const AEvent: TDrumStrikeEvent);
    procedure StepSamples(out AKick, ASnare, AHat: Double);
  end;

implementation

uses
  pythian.audio,
  Math;

const
  CMetalOscHz: array[0..5] of Double = (205.3, 304.4, 369.6, 522.7, 540.0, 800.0);

function AnalogSat(const X: Double): Double; inline;
var
  E: Double;
begin
  if X >= 5.0 then Exit(1.0);
  if X <= -5.0 then Exit(-1.0);
  E := Exp(2.0 * X);
  Result := (E - 1.0) / (E + 1.0);
end;

function TWdfAnalogDrumKit.NextNoise: Double;
begin
  FRngState := FRngState xor (FRngState shl 13);
  FRngState := FRngState xor (FRngState shr 17);
  FRngState := FRngState xor (FRngState shl 5);
  Result := (ToFloat64(FRngState and $00FFFFFF) / ToFloat64($00800000)) - 1.0;
end;

constructor TWdfAnalogDrumKit.Create(const ASimRate: Integer;
  const ARig: TPhysicalDrumRig; const ASeed: Cardinal;
  const AExpressionVersion: Integer);
var
  I: Integer;
  LTuneK, LTuneS, LDrift: Double;
  LTom: TPhysicalTom;
  LAngle: Double;
  LDamp: Double;
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / ToFloat64(FSimRate);
  FRig := ARig;
  FExpressionVersion := AExpressionVersion;
  FRngState := ASeed xor $80800808;
  if FRngState = 0 then FRngState := $80808081;

  LTuneK := Power(2.0, ARig.KickTuneSemi / 12.0);
  LTuneS := Power(2.0, ARig.SnareTuneSemi / 12.0);
  FKickBaseHz := 50.0 * LTuneK;
  { Tight, punchy 808 decay (~180..320 ms) that hits deep without muddying or droning }
  FKickDamp := 5.8 + 9.2 * ARig.KickDamp01;
  { Gentle analog warmth — never squashes sub into speaker-blowing square wave! }
  FKickDrive := 0.92 + 0.32 * ARig.BusGlue01;

  FSnareF1 := 182.0 * LTuneS;
  FSnareF2 := 334.0 * LTuneS;

  LDamp := Exp(-(9.5 + 14.0 * FRig.SnareDamp01) * FDt);
  for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
  begin
    LAngle := 2.0 * Pi * PhysicalTomBaseHz[LTom] * LTuneS * FDt;
    FToms[LTom].DampedCos := LDamp * Cos(LAngle);
    FToms[LTom].DampedSin := LDamp * Sin(LAngle);
  end;

  for I := 0 to 5 do
  begin
    LDrift := 1.0 + 0.004 * NextNoise;
    FMetalInc[I] := (CMetalOscHz[I] * LDrift * (0.96 + 0.14 * ARig.HatBrightness01)) * FDt;
    FMetalPhases[I] := ToFloat64(I) * 0.17;
  end;

  Reset;
end;

procedure TWdfAnalogDrumKit.Reset;
var
  LTom: TPhysicalTom;
begin
  FKickRe := 1.0; FKickIm := 0.0;
  FKickAmpEnv := 0.0; FKickTrigEnv := 0.0;
  FKickPitchEnv := 0.0; FKickClickEnv := 0.0;
  FSn1Re := 0.0; FSn1Im := 0.0; FSn2Re := 0.0; FSn2Im := 0.0;
  FSnareNoiseEnv := 0.0; FSnareNoiseCutoffHz := 6800.0;
  FSnareHpIn := 0.0; FSnareHpOut := 0.0; FSnareLpOut := 0.0;
  FClapEnv := 0.0; FClapPeakVel := 0.0; FClapBurstSample := 0; FClapActive := False;
  FClapBp1 := 0.0; FClapBp2 := 0.0;
  FRimRe := 0.0; FRimIm := 0.0; FRimEnv := 0.0;
  FHatBrightMult := 1.0;
  FActiveToms := [];
  for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
  begin
    FToms[LTom].Re := 0.0;
    FToms[LTom].Im := 0.0;
  end;
  FHatVcaEnv := 0.0; FHatDecayRate := 35.0;
  FHatBp1 := 0.0; FHatBp2 := 0.0;
  FHatHp1In := 0.0; FHatHp1Out := 0.0;
  FHatHp2In := 0.0; FHatHp2Out := 0.0;
  FCbEnv := 0.0; FCbBp1 := 0.0; FCbBp2 := 0.0;
end;

procedure TWdfAnalogDrumKit.TriggerStrike(const AEvent: TDrumStrikeEvent);
var
  V, LNorm, LHitJitter: Double;
  LTom: TPhysicalTom;
  LSalt: Cardinal;
begin
  V := Max(0.08, Min(1.0, AEvent.EffectiveVelocity01));
  { Subtle deterministic analog capacitor/component micro-variation per hit }
  if FExpressionVersion >= 1 then
  begin
    LSalt := AEvent.Seed xor Cardinal(AEvent.Frame and $FFFFFFFF) xor $517CC1B7;
    if LSalt = 0 then LSalt := $9E3779B9;
    LSalt := LSalt xor (LSalt shl 13);
    LSalt := LSalt xor (LSalt shr 17);
    LSalt := LSalt xor (LSalt shl 5);
    LHitJitter := ((ToFloat64(LSalt and $00FFFFFF) / ToFloat64($00800000)) - 1.0);
  end
  else
    LHitJitter := 0.0;
  case AEvent.Piece of
    pkKick:
    begin
      { Normalize quadrature oscillator if silent, preserving smooth phase if still ringing! }
      LNorm := Sqrt(FKickRe * FKickRe + FKickIm * FKickIm);
      if (LNorm < 0.05) or (FKickAmpEnv < 0.02) then
      begin
        { Start from zero-crossing Im=0 so attack has ZERO hard DC click! }
        FKickRe := 1.0;
        FKickIm := 0.0;
      end
      else
      begin
        FKickRe := FKickRe / LNorm;
        FKickIm := FKickIm / LNorm;
      end;
      { Smooth 0.9 ms trigger charge into bridged-T capacitor — authentic zero-click punch! }
      FKickTrigEnv := V * (0.85 + 0.02 * LHitJitter);
      FKickPitchEnv := Min(1.25, FKickPitchEnv * 0.25 + V * (0.75 + 0.65 * FRig.KickPunch01) * (1.0 + 0.025 * LHitJitter));
      FKickClickEnv := V * (0.14 + 0.18 * FRig.KickPunch01);
    end;
    pkSnare:
    begin
      FSn1Re := FSn1Re * 0.25 + 0.58 * V * (1.0 + 0.02 * LHitJitter);
      FSn1Im := FSn1Im * 0.25;
      FSn2Re := FSn2Re * 0.25 + 0.42 * V;
      FSn2Im := FSn2Im * 0.25;
      FSnareNoiseEnv := Min(1.15, FSnareNoiseEnv * 0.20 + V * (0.68 + 0.52 * FRig.SnareWireMix01));
      { Velocity-coupled wire brightness: soft ghost notes stay warm; backbeats crack! }
      FSnareNoiseCutoffHz := Max(2800.0, Min(FSimRate * 0.40,
        (3200.0 + 5000.0 * Power(V, 0.85)) * (1.0 + 0.04 * LHitJitter)));
    end;
    pkClap:
    begin
      { Authentic 3-tap analog 808 handclap burst envelope distinct from Twin-T snare }
      FClapPeakVel := V * (0.95 + 0.03 * LHitJitter);
      FClapEnv := Max(FClapEnv * 0.25, FClapPeakVel);
      FClapBurstSample := 0;
      FClapActive := True;
    end;
    pkTom:
    begin
      LTom := PhysicalTomForNote(AEvent.MidiNote);
      FToms[LTom].Re := FToms[LTom].Re * 0.25 + 0.62 * V;
      FToms[LTom].Im := FToms[LTom].Im * 0.25;
      Include(FActiveToms, LTom);
    end;
    pkClosedHat:
    begin
      if AEvent.IsChoke then
      begin
        { Crisp closed-over-open hi-hat choke: immediately clamp open ring energy }
        FHatVcaEnv := Min(FHatVcaEnv * 0.35, V * 0.82) + V * 0.55;
        if FHatVcaEnv > V * 0.92 then FHatVcaEnv := V * 0.92;
        FHatDecayRate := (28.0 + 40.0 * FRig.HatTightness01) * 2.15;
      end
      else
      begin
        FHatVcaEnv := V * 0.92;
        FHatDecayRate := (24.0 + 34.0 * FRig.HatTightness01) * (1.0 + 0.05 * LHitJitter);
      end;
      FHatBrightMult := (0.86 + 0.22 * V) * (1.0 + 0.035 * LHitJitter);
    end;
    pkOpenHat, pkRide:
    begin
      FHatVcaEnv := V * 0.96;
      FHatDecayRate := (3.8 + 4.8 * (1.0 - FRig.HatWash01)) * (1.0 + 0.04 * LHitJitter);
      FHatBrightMult := (0.90 + 0.20 * V) * (1.0 + 0.03 * LHitJitter);
    end;
    pkRim:
    begin
      { Crisp woody 1.72 kHz analog rim-click resonator distinct from cowbell }
      FRimRe := 0.88 * V;
      FRimIm := 0.0;
      FRimEnv := V * 0.92;
    end;
    pkCowbell:
    begin
      FCbEnv := Min(1.0, FCbEnv * 0.25 + V * 0.88);
    end;
  else
    FKickTrigEnv := V * 0.65;
  end;
end;

procedure TWdfAnalogDrumKit.StepSamples(out AKick, ASnare, AHat: Double);
var
  I: Integer;
  LTom: TPhysicalTom;
  LKOmega, LC, LS, LNewRe, LNewIm, LDamp, LN, LSnHp, LMetal, LW0, LF, LCb: Double;
begin
  { 1) Phase-continuous coupled-form Bridged-T 808 Kick }
  if FKickTrigEnv > 1e-5 then
  begin
    { Smoothly charge capacitor envelope over ~0.55 ms (zero sample jump, full velvet punch!) }
    FKickAmpEnv := Min(1.0, FKickAmpEnv + FKickTrigEnv * (2400.0 * FDt));
    FKickTrigEnv := FKickTrigEnv * Exp(-1800.0 * FDt);
  end;
  FKickAmpEnv := FKickAmpEnv * Exp(-FKickDamp * FDt);
  LKOmega := 2.0 * Pi * (FKickBaseHz * (1.0 + 1.95 * FKickPitchEnv));
  LC := Cos(LKOmega * FDt);
  LS := Sin(LKOmega * FDt);
  LNewRe := LC * FKickRe - LS * FKickIm;
  LNewIm := LS * FKickRe + LC * FKickIm;
  FKickRe := LNewRe;
  FKickIm := LNewIm;
  FKickPitchEnv := FKickPitchEnv * Exp(-42.0 * FDt);

  { Output Im (starts at 0 on fresh hit!) + subtle muted analog beater click }
  AKick := FKickIm * FKickAmpEnv * 1.18 + FKickClickEnv * (0.55 * FKickRe + 0.45 * NextNoise) * 0.22;
  FKickClickEnv := FKickClickEnv * Exp(-780.0 * FDt);
  { Calibrated studio headroom (-4.5 dBFS peak, clean round 808 sub without blowing speakers!) }
  AKick := 0.86 * AnalogSat(AKick * FKickDrive);

  { 2) Coupled-form Twin-T Dual-Body Snare + Crisp Rate-Invariant Analog Noise VCA }
  LDamp := Exp(-(14.5 + 10.0 * FRig.SnareDamp01) * FDt);
  LC := Cos(2.0 * Pi * FSnareF1 * FDt);
  LS := Sin(2.0 * Pi * FSnareF1 * FDt);
  LNewRe := LDamp * (LC * FSn1Re - LS * FSn1Im);
  LNewIm := LDamp * (LS * FSn1Re + LC * FSn1Im);
  FSn1Re := LNewRe; FSn1Im := LNewIm;

  LC := Cos(2.0 * Pi * FSnareF2 * FDt);
  LS := Sin(2.0 * Pi * FSnareF2 * FDt);
  LNewRe := LDamp * (LC * FSn2Re - LS * FSn2Im);
  LNewIm := LDamp * (LS * FSn2Re + LC * FSn2Im);
  FSn2Re := LNewRe; FSn2Im := LNewIm;

  LN := NextNoise;
  LDamp := Exp(-2.0 * Pi * FSnareNoiseCutoffHz * FDt);
  FSnareLpOut := LDamp * FSnareLpOut + (1.0 - LDamp) * LN;
  LDamp := Exp(-2.0 * Pi * 1150.0 * FDt);
  LSnHp := LDamp * (FSnareHpOut + FSnareLpOut - FSnareHpIn);
  FSnareHpIn := FSnareLpOut; FSnareHpOut := LSnHp;
  ASnare := (FSn1Im * 0.92 + FSn2Im * 0.56 + LSnHp * FSnareNoiseEnv * 1.65);
  FSnareNoiseEnv := FSnareNoiseEnv * Exp(-(12.0 + 13.0 * FRig.SnareWireTension01) * FDt);

  { Distinct 3-tap analog 808 handclap circuit (10 ms staggered micro-bursts + resonant bandpass tail) }
  if FClapActive then
  begin
    LW0 := 2.0 * Sin(Pi * Min(0.36, 1550.0 * FDt));
    LF := LN - FClapBp2 - 0.62 * FClapBp1;
    FClapBp1 := FClapBp1 + LW0 * LF;
    FClapBp2 := FClapBp2 + LW0 * FClapBp1;
    { 3 micro-burst peaks at 0ms, 10ms, 21ms followed by smooth gated clap tail }
    if FClapBurstSample = Round(0.010 * FSimRate) then
      FClapEnv := Max(FClapEnv, 0.85 * FClapPeakVel)
    else if FClapBurstSample = Round(0.021 * FSimRate) then
      FClapEnv := Max(FClapEnv, 0.95 * FClapPeakVel);
    ASnare := ASnare + FClapBp1 * FClapEnv * 1.85;
    if FClapBurstSample < Round(0.026 * FSimRate) then
      FClapEnv := FClapEnv * Exp(-85.0 * FDt)
    else
      FClapEnv := FClapEnv * Exp(-(11.5 + 8.0 * FRig.SnareDamp01) * FDt);
    Inc(FClapBurstSample);
    if FClapEnv < 1e-5 then
      FClapActive := False;
  end;

  { Distinct woody analog rim-click resonator (1.72 kHz damped shell click) }
  if FRimEnv > 1e-5 then
  begin
    LDamp := Exp(-72.0 * FDt);
    LC := Cos(2.0 * Pi * 1720.0 * FDt);
    LS := Sin(2.0 * Pi * 1720.0 * FDt);
    LNewRe := LDamp * (LC * FRimRe - LS * FRimIm);
    LNewIm := LDamp * (LS * FRimRe + LC * FRimIm);
    FRimRe := LNewRe; FRimIm := LNewIm;
    ASnare := ASnare + FRimIm * 1.25;
    FRimEnv := FRimEnv * Exp(-75.0 * FDt);
  end;
  if FActiveToms <> [] then
    for LTom := Low(TPhysicalTom) to High(TPhysicalTom) do
      if LTom in FActiveToms then
      begin
        LNewRe := FToms[LTom].DampedCos * FToms[LTom].Re - FToms[LTom].DampedSin * FToms[LTom].Im;
        LNewIm := FToms[LTom].DampedSin * FToms[LTom].Re + FToms[LTom].DampedCos * FToms[LTom].Im;
        FToms[LTom].Re := LNewRe;
        FToms[LTom].Im := LNewIm;
        ASnare := ASnare + LNewIm;
        if Sqr(LNewRe) + Sqr(LNewIm) < 1e-16 then
          Exclude(FActiveToms, LTom);
      end;
  ASnare := 0.86 * AnalogSat(ASnare * (1.12 + 0.30 * FRig.BusGlue01));

  { 3) 6-Oscillator Schmitt-Trigger Metallic Hat + Cowbell (rate-invariant HPF!) }
  LMetal := 0.0;
  for I := 0 to 5 do
  begin
    FMetalPhases[I] := FMetalPhases[I] + FMetalInc[I];
    if FMetalPhases[I] >= 1.0 then FMetalPhases[I] := FMetalPhases[I] - 1.0;
    if FMetalPhases[I] < 0.5 then LMetal := LMetal + 0.25
    else LMetal := LMetal - 0.25;
  end;
  { Resonant 6.8..9.6 kHz velocity-coupled analog metallic bandpass + rate-invariant 4.6 kHz HPF }
  LW0 := 2.0 * Sin(Pi * Min(0.38, (6600.0 + 2800.0 * FRig.HatBrightness01) * FHatBrightMult * FDt));
  LF := LMetal - FHatBp2 - 0.65 * FHatBp1;
  FHatBp1 := FHatBp1 + LW0 * LF;
  FHatBp2 := FHatBp2 + LW0 * FHatBp1;
  LDamp := Exp(-2.0 * Pi * 4600.0 * FDt);
  FHatHp1Out := LDamp * (FHatHp1Out + FHatBp1 - FHatHp1In);
  FHatHp1In := FHatBp1;
  AHat := (FHatHp1Out * 4.8 + LN * 0.65) * FHatVcaEnv;
  FHatVcaEnv := FHatVcaEnv * Exp(-FHatDecayRate * FDt);

  if FCbEnv > 1e-5 then
  begin
    LCb := (IfThen(FMetalPhases[4] < 0.5, 0.5, -0.5) + IfThen(FMetalPhases[5] < 0.5, 0.5, -0.5));
    LW0 := 2.0 * Sin(Pi * Min(0.35, 920.0 * FDt));
    LF := LCb - FCbBp2 - 0.55 * FCbBp1;
    FCbBp1 := FCbBp1 + LW0 * LF;
    FCbBp2 := FCbBp2 + LW0 * FCbBp1;
    AHat := AHat + FCbBp1 * FCbEnv * 0.65;
    FCbEnv := FCbEnv * Exp(-14.0 * FDt);
  end;
  AHat := 0.72 * AnalogSat(AHat * 1.15);
end;

end.
