(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.phys.drum.cymbal;

{$mode delphi}
{$H+}

interface

uses
  pythian.percussion,
  pythian.phys.types,
  pythian.phys.drum.types;

const
  MaxCymbalModes = 32;

type
  { Energy-conserving coupled-form quadrature B20 bronze plate mode }
  TCymbalModeState = record
    Omega: Double;
    BaseDamp: Double;
    BaseAngle: Double;
    BaseCos: Double;
    BaseSin: Double;
    CachedDamp: Double;
    Re, Im: Double;
    Gain: Double;
    ZoneWeight: Double; { 0 = bell/mid, 1 = edge/air shimmer }
  end;

  { Continuous nonlinear B20 cast-bronze cymbal & physical hi-hat clutch simulator:
    - 16..32 coupled-form inharmonic bronze plate modes spanning 2.1..14.2 kHz
      with acoustic radiation high-pass rolloff (zero boxy 500 Hz woodblock!)
    - Top/bottom cymbal air-gap sizzle & friction coupled continuously to real-time
      hi-hat clutch openness (tight crisp "tsst" closed -> lush "tsssssh" open ->
      instant >20 dB clutch choke clamp!)
    - Cubic von Karman mode-to-mode shimmer transfer on high-velocity strikes
    - Also simulates modal metal/wood auxiliary percussion (cowbell, rim, clap). }
  TPhysicalBronzeCymbal = class
  private
    FSimRate: Integer;
    FDt: Double;
    FModeCount: Integer;
    FModes: array[0..MaxCymbalModes - 1] of TCymbalModeState;
    FBrightness01: Double;
    FWash01: Double;
    FTightness01: Double;
    FCurrentOpen01: Double;
    FTargetOpen01: Double;
    FChokeTimerSec: Double;
    FPhaseSpread, FFreeDamping: Double;
    FStickClickEnv: Double;
    FStickAttack01: Double;
    FSizzleEnv: Double;
    { Acoustic 2-pole radiation HPF (~1.65 kHz) & smooth silky 2-pole air LPF }
    FHp1In, FHp1Out, FHp2In, FHp2Out, FPlateLp: Double;
    FSizHp1In, FSizHp1Out, FSizHp2In, FSizHp2Out, FSizLp, FSizLp2: Double;
    FRngState: Cardinal;
    { Modal aux resonator (cowbell / woodblock / rim) }
    FAuxCount: Integer;
    FAuxOmega: array[0..5] of Double;
    FAuxDamp: array[0..5] of Double;
    FAuxDecay, FAuxCos, FAuxSin: array[0..5] of Double;
    FAuxRe, FAuxIm, FAuxGain: array[0..5] of Double;
    { Precomputed bit-exact filter & decay coefficients (mild render perf pass) }
    FCachedDampMult: Double;
    FPlateHpAlpha, FPlateLpAlpha, FSizLpAlpha, FSizHpAlpha, FStickClickDecay: Double;

    function NextWhiteNoise: Double; inline;
  public
    constructor Create(const ASimRate: Integer; const AQuality: TPhysicalQualityTier;
      const ARig: TPhysicalDrumRig; const AKit: TPercussionCharacter;
      const ASeed: Cardinal);
    procedure Reset;
    procedure TriggerStrike(const AEvent: TDrumStrikeEvent; const ARig: TPhysicalDrumRig);
    function StepSample(out AOverheadSample: Double): Double;
  end;

implementation

uses
  pythian.audio,
  Math;

const
  { Dense inharmonic B20 bronze cymbal cluster ratios spanning 1.0x .. 6.2x }
  CBronzeRatios: array[0..MaxCymbalModes - 1] of Double = (
    1.000, 1.137, 1.291, 1.463, 1.618, 1.792, 1.964, 2.148,
    2.327, 2.519, 2.714, 2.912, 3.128, 3.341, 3.567, 3.792,
    4.028, 4.261, 4.513, 4.749, 4.996, 5.238, 5.491, 5.734,
    5.987, 6.219, 6.482, 6.731, 6.974, 7.218, 7.469, 7.712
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

function TPhysicalBronzeCymbal.NextWhiteNoise: Double;
begin
  FRngState := FRngState xor (FRngState shl 13);
  FRngState := FRngState xor (FRngState shr 17);
  FRngState := FRngState xor (FRngState shl 5);
  Result := (ToFloat64(FRngState and $00FFFFFF) / ToFloat64($00800000)) - 1.0;
end;

constructor TPhysicalBronzeCymbal.Create(const ASimRate: Integer;
  const AQuality: TPhysicalQualityTier; const ARig: TPhysicalDrumRig;
  const AKit: TPercussionCharacter; const ASeed: Cardinal);
var
  I: Integer;
  LBaseHz, LFreqHz, LJitter, LNyq, LFrac, LModeWeight: Double;
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / ToFloat64(FSimRate);
  FRngState := ASeed xor $9E3779B9;
  if FRngState = 0 then FRngState := $2468ACE1;

  FBrightness01 := ARig.HatBrightness01;
  FWash01 := ARig.HatWash01;
  FTightness01 := ARig.HatTightness01;

  case AQuality of
    pqtDraft:    FModeCount := 18;
    pqtLuthiery: FModeCount := 32;
  else           FModeCount := 24;
  end;

  { Natural B20 bronze plate base: 1,420..1,820 Hz so modes pack warmly across 1.5..10.2 kHz
    with real brassy bronze body instead of a piercing 11.6 kHz needle! }
  LBaseHz := 1800.0 - 380.0 * ARig.CymbalSize01;
  if AKit = pcBrushedJazz then LBaseHz := LBaseHz * 0.90
  else if AKit = pcLiveRock then LBaseHz := LBaseHz * 0.92;

  LNyq := ToFloat64(FSimRate) * 0.42;
  for I := 0 to FModeCount - 1 do
  begin
    LJitter := 1.0 + 0.018 * NextWhiteNoise;
    LFreqHz := LBaseHz * CBronzeRatios[I] * LJitter;
    if LFreqHz > LNyq then
    begin
      FModeCount := I;
      Break;
    end;
    LFrac := ToFloat64(I) / ToFloat64(Max(1, FModeCount - 1));
    FModes[I].Omega := 2.0 * Pi * LFreqHz;
    FModes[I].BaseDamp := (1.25 + 3.6 * LFrac) * (1.18 - 0.40 * ARig.CymbalSize01);
    FModes[I].BaseAngle := FModes[I].Omega * FDt;
    FModes[I].BaseCos := Cos(FModes[I].BaseAngle);
    FModes[I].BaseSin := Sin(FModes[I].BaseAngle);
    FModes[I].CachedDamp := 1.0;
    FModes[I].ZoneWeight := LFrac;
    { Bell-shaped B20 acoustic radiation contour: rich 2.5..6.8 kHz bronze body with natural condenser air rolloff }
    LModeWeight := (0.62 + 0.58 * Exp(-Sqr((LFrac - 0.30) / 0.28))) *
      (1.0 - 0.46 * Power(LFrac, 1.35) * (1.0 - 0.58 * FBrightness01));
    FModes[I].Gain := LModeWeight / Sqrt(ToFloat64(FModeCount));
    FModes[I].Re := 0.0;
    FModes[I].Im := 0.0;
  end;

  FAuxCount := 0;
  FCachedDampMult := -1.0;
  FPlateHpAlpha := Exp(-2.0 * Pi * 1650.0 * FDt);
  FPlateLpAlpha := Exp(-2.0 * Pi * (7800.0 + 3000.0 * FBrightness01) * FDt);
  FSizLpAlpha := Exp(-2.0 * Pi * (5200.0 + 2600.0 * FBrightness01) * FDt);
  FSizHpAlpha := Exp(-2.0 * Pi * 2100.0 * FDt);
  FStickClickDecay := Exp(-360.0 * FDt);
  Reset;
end;

procedure TPhysicalBronzeCymbal.Reset;
var
  I: Integer;
begin
  for I := 0 to MaxCymbalModes - 1 do
  begin
    FModes[I].Re := 0.0;
    FModes[I].Im := 0.0;
  end;
  for I := 0 to 5 do
  begin
    FAuxRe[I] := 0.0; FAuxIm[I] := 0.0;
  end;
  FCurrentOpen01 := 0.06;
  FTargetOpen01 := 0.06;
  FChokeTimerSec := 0.0;
  FPhaseSpread := 0.0;
  FFreeDamping := 0.0;
  FStickClickEnv := 0.0;
  FStickAttack01 := 0.0;
  FSizzleEnv := 0.0;
  FHp1In := 0.0; FHp1Out := 0.0;
  FHp2In := 0.0; FHp2Out := 0.0;
  FPlateLp := 0.0;
  FSizHp1In := 0.0; FSizHp1Out := 0.0;
  FSizHp2In := 0.0; FSizHp2Out := 0.0;
  FSizLp := 0.0;
  FSizLp2 := 0.0;
end;

procedure TPhysicalBronzeCymbal.TriggerStrike(const AEvent: TDrumStrikeEvent;
  const ARig: TPhysicalDrumRig);
var
  I: Integer;
  V, LRad, LZoneMatch, LExc, LPhase: Double;
  LCrash: Boolean;
begin
  LCrash := (AEvent.Piece = pkRide) and (AEvent.MidiNote = PhysicalCrashNote);
  V := Max(0.06, Min(1.0, AEvent.EffectiveVelocity01));
  LRad := AEvent.StrikeRadius01;

  if AEvent.Piece in [pkCowbell, pkRim, pkClap] then
  begin
    if AEvent.Piece = pkCowbell then
    begin
      FAuxCount := 4;
      FAuxOmega[0] := 2.0 * Pi * 548.0;  FAuxDamp[0] := 12.0; FAuxGain[0] := 0.45;
      FAuxOmega[1] := 2.0 * Pi * 822.0;  FAuxDamp[1] := 15.0; FAuxGain[1] := 0.38;
      FAuxOmega[2] := 2.0 * Pi * 1495.0; FAuxDamp[2] := 28.0; FAuxGain[2] := 0.22;
      FAuxOmega[3] := 2.0 * Pi * 2680.0; FAuxDamp[3] := 46.0; FAuxGain[3] := 0.14;
    end
    else
    begin
      FAuxCount := 4;
      FAuxOmega[0] := 2.0 * Pi * 740.0;  FAuxDamp[0] := 32.0; FAuxGain[0] := 0.40;
      FAuxOmega[1] := 2.0 * Pi * 1680.0; FAuxDamp[1] := 48.0; FAuxGain[1] := 0.35;
      FAuxOmega[2] := 2.0 * Pi * 2890.0; FAuxDamp[2] := 66.0; FAuxGain[2] := 0.25;
      FAuxOmega[3] := 2.0 * Pi * 4350.0; FAuxDamp[3] := 90.0; FAuxGain[3] := 0.16;
    end;
    for I := 0 to FAuxCount - 1 do
    begin
      FAuxDecay[I] := Exp(-FAuxDamp[I] * FDt);
      FAuxCos[I] := Cos(FAuxOmega[I] * FDt);
      FAuxSin[I] := Sin(FAuxOmega[I] * FDt);
      FAuxRe[I] := FAuxRe[I] + V * FAuxGain[I] * 0.55;
    end;
    Exit;
  end;

  { A ride or crash is on its own stand, independent of pedal tension. }
  FFreeDamping := 0.0;
  { Physical Hi-Hat clutch target & immediate choke clamping }
  if AEvent.Piece = pkOpenHat then
  begin
    FTargetOpen01 := Max(0.58, AEvent.HatOpenness01);
    FCurrentOpen01 := Max(FCurrentOpen01, FTargetOpen01); { Left foot lifts hat before stick impact! }
  end
  else if AEvent.Piece = pkClosedHat then
  begin
    FTargetOpen01 := Min(0.18, AEvent.HatOpenness01);
    if AEvent.IsChoke then
    begin
      FCurrentOpen01 := 0.02;
      FChokeTimerSec := 0.045;
      FSizzleEnv := Min(0.65, FSizzleEnv * 0.25 + 0.32 * V);
    end;
  end
  else if AEvent.Piece = pkRide then
  begin
    { A freely swinging edge strike excites a longer, more diffuse wash
      than the stick on the ride bow. }
    FFreeDamping := IfThen(LCrash, 1.95 - 0.45 * FWash01, 3.2 - 0.6 * FWash01);
    FChokeTimerSec := 0.0;
    FTargetOpen01 := IfThen(LCrash, 0.90, 0.78);
    FCurrentOpen01 := FTargetOpen01;
  end;

  { Approximate an unresolved band of neighbouring resonances at each mode.
    A uniform phase step has variance spread^2/3. Scaling by sqrt(dt) keeps
    the bandwidth independent of oversampling. A bow hit has a narrower
    spectrum than a loose clutch or an edge strike. }
  if LCrash then
    FPhaseSpread := Sqrt(6.0 * Pi * 220.0 * FDt)
  else if AEvent.Piece = pkRide then
    FPhaseSpread := Sqrt(6.0 * Pi * 64.0 * FDt)
  else if AEvent.Piece = pkOpenHat then
    FPhaseSpread := Sqrt(6.0 * Pi * 145.0 * FDt)
  else
    FPhaseSpread := 0.0;

  { Excite coupled-form bronze plate modes continuously with randomized modal phase }
  for I := 0 to FModeCount - 1 do
  begin
    LZoneMatch := 1.0 - Abs(FModes[I].ZoneWeight - (0.38 + 0.52 * LRad)) * 0.45;
    LExc := V * LZoneMatch * (0.34 + 0.24 * Abs(NextWhiteNoise)) * (0.75 + 0.50 * ARig.HatBrightness01);
    if LCrash then LExc := LExc * 0.36
    else if AEvent.Piece = pkOpenHat then LExc := LExc * 0.56
    else if AEvent.Piece = pkRide then LExc := LExc * 0.69;
    LPhase := NextWhiteNoise * Pi;
    FModes[I].Re := FModes[I].Re + LExc * Cos(LPhase);
    FModes[I].Im := FModes[I].Im + LExc * Sin(LPhase);
  end;

  { Smooth wooden/nylon tip ping (0.7 ms finite stick contact rise avoids sample-0 spikes!) + bronze sizzle }
  FStickClickEnv := V * (0.14 + 0.16 * AEvent.BeaterHardness01);
  FStickAttack01 := 0.0;
  if LCrash then
    FSizzleEnv := Min(0.95, FSizzleEnv * 0.35 + V * (0.64 + 0.30 * FWash01))
  else if AEvent.Piece = pkOpenHat then
    FSizzleEnv := Min(0.95, FSizzleEnv * 0.35 + 0.72 * V * (0.55 + 0.45 * FWash01))
  else
    FSizzleEnv := Min(0.72, FSizzleEnv * 0.22 + 0.52 * V);
end;

function TPhysicalBronzeCymbal.StepSample(out AOverheadSample: Double): Double;
var
  I: Integer;
  LAngle, LSpread, LOpenRate, LDampMult, LDamp, LC, LS, LNewRe, LNewIm, LLowEnergy, LSum, LAuxSum: Double;
  LNoise, LSizBand, LClick, LSizzle, LNonlin, LPlateHp, LAlphaLp, LAlphaHp: Double;
begin
  { Smooth physical hi-hat clutch openness }
  LOpenRate := IfThen(FChokeTimerSec > 0.0, 110.0, 28.0);
  if FChokeTimerSec > 0.0 then
    FChokeTimerSec := Max(0.0, FChokeTimerSec - FDt);
  FCurrentOpen01 := FCurrentOpen01 + (FTargetOpen01 - FCurrentOpen01) * Min(1.0, LOpenRate * FDt);

  { Closed hat clamps damping tightly (~35..60 ms chick); open hat blooms lushly }
  if FFreeDamping > 0.0 then
    LDampMult := FFreeDamping
  else
    LDampMult := (1.0 - FCurrentOpen01) * (12.0 + 13.0 * FTightness01) + FCurrentOpen01 * (0.85 - 0.25 * FWash01);
  if FChokeTimerSec > 0.0 then
    LDampMult := LDampMult * 4.2;

  { Refresh modal damping exponentials only when clutch/choke damping multiplier moves }
  if Abs(LDampMult - FCachedDampMult) > 1e-12 then
  begin
    FCachedDampMult := LDampMult;
    for I := 0 to FModeCount - 1 do
      FModes[I].CachedDamp := Exp(-FModes[I].BaseDamp * LDampMult * FDt);
  end;

  { Step coupled-form B20 bronze modal plate + cubic von Karman shimmer transfer }
  LSpread := FPhaseSpread * Min(1.0, 0.5 + 4.0 * FSizzleEnv);
  LLowEnergy := 0.0;
  LSum := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    LDamp := FModes[I].CachedDamp;
    if LSpread > 0.0 then
    begin
      LAngle := FModes[I].BaseAngle + LSpread * (0.6 + 0.9 * FModes[I].ZoneWeight) * NextWhiteNoise;
      LC := Cos(LAngle);
      LS := Sin(LAngle);
    end
    else
    begin
      LC := FModes[I].BaseCos;
      LS := FModes[I].BaseSin;
    end;
    LNewRe := LDamp * (LC * FModes[I].Re - LS * FModes[I].Im);
    LNewIm := LDamp * (LS * FModes[I].Re + LC * FModes[I].Im);
    if (I >= 6) and (LLowEnergy > 1e-4) then
    begin
      LNonlin := LLowEnergy * (0.04 + 0.07 * FWash01) * (0.30 + 0.70 * FCurrentOpen01) * NextWhiteNoise;
      LNewRe := LNewRe + LNonlin * FDt * 48.0;
    end;
    if LNewRe > 2.2 then LNewRe := 2.2 else if LNewRe < -2.2 then LNewRe := -2.2;
    if LNewIm > 2.2 then LNewIm := 2.2 else if LNewIm < -2.2 then LNewIm := -2.2;
    FModes[I].Re := LNewRe;
    FModes[I].Im := LNewIm;

    if I < 6 then
      LLowEnergy := LLowEnergy + LNewIm * LNewIm;
    LSum := LSum + LNewIm * FModes[I].Gain;
  end;

  { Step modal auxiliary percussion (cowbell / rim) }
  LAuxSum := 0.0;
  for I := 0 to FAuxCount - 1 do
  begin
    LDamp := FAuxDecay[I];
    LC := FAuxCos[I];
    LS := FAuxSin[I];
    LNewRe := LDamp * (LC * FAuxRe[I] - LS * FAuxIm[I]);
    LNewIm := LDamp * (LS * FAuxRe[I] + LC * FAuxIm[I]);
    FAuxRe[I] := LNewRe; FAuxIm[I] := LNewIm;
    LAuxSum := LAuxSum + LNewIm * FAuxGain[I];
  end;

  { Acoustic 2-pole radiation HPF (~1.65 kHz) + 9.2 kHz condenser air rolloff:
    keeps authentic 1.8..7.5 kHz B20 bronze body with zero boxy woodblock AND zero 12 kHz needle! }
  LAlphaHp := FPlateHpAlpha;
  FHp1Out := LAlphaHp * (FHp1Out + LSum - FHp1In);
  FHp1In := LSum;
  FHp2Out := LAlphaHp * (FHp2Out + FHp1Out - FHp2In);
  FHp2In := FHp1Out;
  LAlphaLp := FPlateLpAlpha;
  FPlateLp := LAlphaLp * FPlateLp + (1.0 - LAlphaLp) * FHp2Out;
  LPlateHp := FPlateLp;

  { Top/bottom cymbal bronze sizzle friction band (2.1..7.8 kHz 2-pole smooth vintage bronze shimmer!) }
  LNoise := NextWhiteNoise;
  LAlphaLp := FSizLpAlpha;
  FSizLp := LAlphaLp * FSizLp + (1.0 - LAlphaLp) * LNoise;
  FSizLp2 := LAlphaLp * FSizLp2 + (1.0 - LAlphaLp) * FSizLp;
  LAlphaHp := FSizHpAlpha;
  FSizHp1Out := LAlphaHp * (FSizHp1Out + FSizLp2 - FSizHp1In);
  FSizHp1In := FSizLp2;
  LSizBand := FSizHp1Out;

  { Smooth 0.7 ms finite stick-contact attack ramp prevents artificial razor crest spikes }
  if FStickAttack01 < 1.0 then
    FStickAttack01 := Min(1.0, FStickAttack01 + FDt * 1450.0);

  LClick := 0.0;
  if FStickClickEnv > 1e-5 then
  begin
    LClick := FStickClickEnv * FStickAttack01 * LSizBand * 0.48;
    FStickClickEnv := FStickClickEnv * FStickClickDecay;
  end;

  LSizzle := 0.0;
  if FSizzleEnv > 1e-5 then
  begin
    { Acoustic bronze air-gap sizzle sits smoothly inside 2.6..8.5 kHz with controlled crest }
    LSizzle := FastTanh(FSizzleEnv * FStickAttack01 * LSizBand * (1.55 + 0.55 * Min(1.0, Abs(LPlateHp))) *
      (0.70 + 0.36 * FBrightness01));
    if FFreeDamping > 0.0 then
      LDamp := FFreeDamping * 1.65
    else if FChokeTimerSec > 0.0 then
      LDamp := 95.0
    else
      LDamp := (1.0 - FCurrentOpen01) * (18.0 + 16.0 * FTightness01) + FCurrentOpen01 * (1.9 + 1.9 * (1.0 - FWash01));
    FSizzleEnv := FSizzleEnv * Exp(-LDamp * FDt);
  end;

  { Closed hats sit musically behind snare/guitars (~-14..-17 dBFS peak); open hats bloom warmly! }
  LPlateHp := LPlateHp * (0.48 + 1.38 * FCurrentOpen01);
  Result := 0.50 * FastTanh((LPlateHp + LSizzle * 0.85 + LClick + LAuxSum) * 0.96);
  AOverheadSample := 0.58 * FastTanh((LPlateHp * 1.15 + LSizzle * 0.92 + LClick * 0.72 + LAuxSum * 0.85) * 0.96);
end;

end.
