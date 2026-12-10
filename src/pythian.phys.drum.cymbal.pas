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
    FStickClickEnv: Double;
    FSizzleEnv: Double;
    { Acoustic 2-pole radiation HPF (~2.6 kHz) & smooth silky 12.5 kHz air LPF }
    FHp1In, FHp1Out, FHp2In, FHp2Out: Double;
    FSizHp1In, FSizHp1Out, FSizHp2In, FSizHp2Out, FSizLp: Double;
    FRngState: Cardinal;
    { Modal aux resonator (cowbell / woodblock / rim) }
    FAuxCount: Integer;
    FAuxOmega: array[0..5] of Double;
    FAuxDamp: array[0..5] of Double;
    FAuxRe, FAuxIm, FAuxGain: array[0..5] of Double;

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
  Result := (Double(FRngState and $00FFFFFF) / Double($00800000)) - 1.0;
end;

constructor TPhysicalBronzeCymbal.Create(const ASimRate: Integer;
  const AQuality: TPhysicalQualityTier; const ARig: TPhysicalDrumRig;
  const AKit: TPercussionCharacter; const ASeed: Cardinal);
var
  I: Integer;
  LBaseHz, LFreqHz, LJitter, LNyq, LFrac: Double;
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / Double(FSimRate);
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

  { True B20 hi-hat/cymbal shimmer base: 1,950..2,450 Hz so modes dense-pack 2.1..14.5 kHz! }
  LBaseHz := 2420.0 - 460.0 * ARig.CymbalSize01;
  if AKit = pcBrushedJazz then LBaseHz := LBaseHz * 0.90
  else if AKit = pcLiveRock then LBaseHz := LBaseHz * 0.95;

  LNyq := Double(FSimRate) * 0.42;
  for I := 0 to FModeCount - 1 do
  begin
    LJitter := 1.0 + 0.018 * NextWhiteNoise;
    LFreqHz := LBaseHz * CBronzeRatios[I] * LJitter;
    if LFreqHz > LNyq then
    begin
      FModeCount := I;
      Break;
    end;
    LFrac := Double(I) / Double(Max(1, FModeCount - 1));
    FModes[I].Omega := 2.0 * Pi * LFreqHz;
    FModes[I].BaseDamp := (1.4 + 3.8 * LFrac) * (1.20 - 0.40 * ARig.CymbalSize01);
    FModes[I].ZoneWeight := LFrac;
    FModes[I].Gain := (0.55 + 0.75 * Power(LFrac, 0.55) * (0.65 + 0.60 * FBrightness01)) /
      Sqrt(Double(FModeCount));
    FModes[I].Re := 0.0;
    FModes[I].Im := 0.0;
  end;

  FAuxCount := 0;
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
  FStickClickEnv := 0.0;
  FSizzleEnv := 0.0;
  FHp1In := 0.0; FHp1Out := 0.0;
  FHp2In := 0.0; FHp2Out := 0.0;
  FSizHp1In := 0.0; FSizHp1Out := 0.0;
  FSizHp2In := 0.0; FSizHp2Out := 0.0;
  FSizLp := 0.0;
end;

procedure TPhysicalBronzeCymbal.TriggerStrike(const AEvent: TDrumStrikeEvent;
  const ARig: TPhysicalDrumRig);
var
  I: Integer;
  V, LRad, LZoneMatch, LExc, LPhase: Double;
begin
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
      FAuxRe[I] := FAuxRe[I] + V * FAuxGain[I] * 0.55;
    Exit;
  end;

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
    FTargetOpen01 := 0.78;
    FCurrentOpen01 := 0.78;
  end;

  { Excite coupled-form bronze plate modes continuously with randomized modal phase }
  for I := 0 to FModeCount - 1 do
  begin
    LZoneMatch := 1.0 - Abs(FModes[I].ZoneWeight - (0.38 + 0.52 * LRad)) * 0.45;
    LExc := V * LZoneMatch * (0.34 + 0.24 * Abs(NextWhiteNoise)) * (0.75 + 0.50 * ARig.HatBrightness01);
    LPhase := NextWhiteNoise * Pi;
    FModes[I].Re := FModes[I].Re + LExc * Cos(LPhase);
    FModes[I].Im := FModes[I].Im + LExc * Sin(LPhase);
  end;

  { Crisp wooden/nylon tip ping + top/bottom bronze air-gap sizzle }
  FStickClickEnv := V * (0.24 + 0.28 * AEvent.BeaterHardness01);
  if AEvent.Piece = pkOpenHat then
    FSizzleEnv := Min(1.05, FSizzleEnv * 0.35 + 0.78 * V * (0.55 + 0.45 * FWash01))
  else
    FSizzleEnv := Min(0.82, FSizzleEnv * 0.20 + 0.58 * V);
end;

function TPhysicalBronzeCymbal.StepSample(out AOverheadSample: Double): Double;
var
  I: Integer;
  LOpenRate, LDampMult, LDamp, LC, LS, LNewRe, LNewIm, LLowEnergy, LSum, LAuxSum: Double;
  LNoise, LSizBand, LClick, LSizzle, LNonlin, LPlateHp, LAlphaLp, LAlphaHp: Double;
begin
  { Smooth physical hi-hat clutch openness }
  LOpenRate := IfThen(FChokeTimerSec > 0.0, 110.0, 28.0);
  if FChokeTimerSec > 0.0 then
    FChokeTimerSec := Max(0.0, FChokeTimerSec - FDt);
  FCurrentOpen01 := FCurrentOpen01 + (FTargetOpen01 - FCurrentOpen01) * Min(1.0, LOpenRate * FDt);

  { Closed hat clamps damping tightly (~35..60 ms chick); open hat blooms lushly }
  LDampMult := (1.0 - FCurrentOpen01) * (12.0 + 13.0 * FTightness01) + FCurrentOpen01 * (0.85 - 0.25 * FWash01);
  if FChokeTimerSec > 0.0 then
    LDampMult := LDampMult * 4.2;

  { Step coupled-form B20 bronze modal plate + cubic von Karman shimmer transfer }
  LLowEnergy := 0.0;
  LSum := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    LDamp := Exp(-FModes[I].BaseDamp * LDampMult * FDt);
    LC := Cos(FModes[I].Omega * FDt);
    LS := Sin(FModes[I].Omega * FDt);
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
    LDamp := Exp(-FAuxDamp[I] * FDt);
    LC := Cos(FAuxOmega[I] * FDt);
    LS := Sin(FAuxOmega[I] * FDt);
    LNewRe := LDamp * (LC * FAuxRe[I] - LS * FAuxIm[I]);
    LNewIm := LDamp * (LS * FAuxRe[I] + LC * FAuxIm[I]);
    FAuxRe[I] := LNewRe; FAuxIm[I] := LNewIm;
    LAuxSum := LAuxSum + LNewIm * FAuxGain[I];
  end;

  { Acoustic 2-pole radiation HPF (~2.8 kHz) removes all boxy woodblock low-mids from bronze plate! }
  LAlphaHp := Exp(-2.0 * Pi * 2800.0 * FDt);
  FHp1Out := LAlphaHp * (FHp1Out + LSum - FHp1In);
  FHp1In := LSum;
  FHp2Out := LAlphaHp * (FHp2Out + FHp1Out - FHp2In);
  FHp2In := FHp1Out;
  LPlateHp := FHp2Out;

  { Top/bottom cymbal bronze sizzle friction band (4.4..13.2 kHz silky acoustic hi-hat air!) }
  LNoise := NextWhiteNoise;
  LAlphaLp := Exp(-2.0 * Pi * (11200.0 + 2600.0 * FBrightness01) * FDt);
  FSizLp := LAlphaLp * FSizLp + (1.0 - LAlphaLp) * LNoise;
  LAlphaHp := Exp(-2.0 * Pi * 4400.0 * FDt);
  FSizHp1Out := LAlphaHp * (FSizHp1Out + FSizLp - FSizHp1In);
  FSizHp1In := FSizLp;
  LSizBand := FSizHp1Out;

  LClick := 0.0;
  if FStickClickEnv > 1e-5 then
  begin
    LClick := FStickClickEnv * LSizBand * 0.95;
    FStickClickEnv := FStickClickEnv * Exp(-520.0 * FDt);
  end;

  LSizzle := 0.0;
  if FSizzleEnv > 1e-5 then
  begin
    { Acoustic bronze air-gap sizzle dominates closed chicks and washes smoothly when open }
    LSizzle := FSizzleEnv * LSizBand * (2.65 + 1.15 * Abs(LPlateHp)) * (0.72 + 0.42 * FBrightness01);
    FSizzleEnv := FSizzleEnv * Exp(-(IfThen(FChokeTimerSec > 0.0, 95.0,
      (1.0 - FCurrentOpen01) * (20.0 + 18.0 * FTightness01) + FCurrentOpen01 * (2.0 + 2.0 * (1.0 - FWash01)))) * FDt);
  end;

  { Closed hats are mostly crisp bronze friction sizzle (muted modal ping); open hats bloom with shimmering modes! }
  LPlateHp := LPlateHp * (0.35 + 1.45 * FCurrentOpen01);
  Result := 0.78 * FastTanh((LPlateHp + LSizzle + LClick + LAuxSum) * 1.05);
  AOverheadSample := 0.82 * FastTanh((LPlateHp * 1.15 + LSizzle * 1.12 + LClick * 0.88 + LAuxSum * 0.90) * 1.05);
end;

end.
