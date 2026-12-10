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
  TCymbalModeState = record
    Omega: Double;
    BaseDamp: Double;
    Y1, Y2: Double;
    Gain: Double;
    ZoneWeight: Double; { 0 = bell/low, 1 = edge/shimmer }
  end;

  { Continuous nonlinear bronze plate cymbal & physical hi-hat clutch simulator:
    - 16..32 inharmonic radial/azimuthal bronze modes
    - Cubic von Karman mode-to-mode energy transfer (low/mid ping nonlinearly
      cascades into shimmering high bronze partials on harder strikes!)
    - Real-time physical hi-hat pedal openness & closed-hat clutch choke!
    - Also simulates modal metal/wood auxiliary percussion (cowbell, rim, bell). }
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
    FHpPrev, FHpState: Double;
    FRngState: Cardinal;
    { Modal aux resonator (cowbell / woodblock / rim) }
    FAuxCount: Integer;
    FAuxOmega: array[0..5] of Double;
    FAuxDamp: array[0..5] of Double;
    FAuxY1, FAuxY2, FAuxGain: array[0..5] of Double;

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
  { Realistic inharmonic bronze circular plate eigenfrequency ratios }
  CBronzeRatios: array[0..MaxCymbalModes - 1] of Double = (
    1.000, 1.318, 1.547, 1.883, 2.174, 2.512, 2.839, 3.196,
    3.581, 3.924, 4.317, 4.742, 5.138, 5.591, 6.084, 6.531,
    7.028, 7.562, 8.119, 8.693, 9.284, 9.912, 10.58, 11.27,
    11.98, 12.74, 13.52, 14.33, 15.19, 16.08, 17.01, 17.96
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
  LBaseHz, LFreqHz, LNyq, LFrac, LJitter: Double;
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / Double(FSimRate);
  FBrightness01 := ARig.HatBrightness01;
  FWash01 := ARig.HatWash01;
  FTightness01 := ARig.HatTightness01;
  FRngState := ASeed xor $A5A51357;
  if FRngState = 0 then FRngState := $5A5A3579;

  case AQuality of
    pqtDraft:    FModeCount := 16;
    pqtLuthiery: FModeCount := 32;
  else           FModeCount := 24;
  end;

  { Larger bronze plates have lower fundamental pitch & darker shimmer }
  LBaseHz := 690.0 - 220.0 * ARig.CymbalSize01;
  if AKit = pcBrushedJazz then LBaseHz := LBaseHz * 0.88
  else if AKit = pcLiveRock then LBaseHz := LBaseHz * 0.94;

  LNyq := Double(FSimRate) * 0.40;
  for I := 0 to FModeCount - 1 do
  begin
    LJitter := 1.0 + 0.014 * NextWhiteNoise;
    LFreqHz := LBaseHz * CBronzeRatios[I] * LJitter;
    if LFreqHz > LNyq then
    begin
      FModeCount := I;
      Break;
    end;
    LFrac := Double(I) / Double(Max(1, FModeCount - 1));
    FModes[I].Omega := 2.0 * Pi * LFreqHz;
    FModes[I].BaseDamp := (1.8 + 4.8 * LFrac) * (1.25 - 0.45 * ARig.CymbalSize01);
    FModes[I].ZoneWeight := LFrac;
    { Warm musical tilt: bright shimmer without painful 14 kHz ice-pick }
    FModes[I].Gain := (0.45 + 0.85 * Power(LFrac, 0.75) * (0.60 + 0.65 * FBrightness01)) /
      Sqrt(Double(FModeCount));
    FModes[I].Y1 := 0.0;
    FModes[I].Y2 := 0.0;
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
    FModes[I].Y1 := 0.0;
    FModes[I].Y2 := 0.0;
  end;
  for I := 0 to 5 do
  begin
    FAuxY1[I] := 0.0; FAuxY2[I] := 0.0;
  end;
  FCurrentOpen01 := 0.08;
  FTargetOpen01 := 0.08;
  FChokeTimerSec := 0.0;
  FStickClickEnv := 0.0;
  FSizzleEnv := 0.0;
  FHpPrev := 0.0;
  FHpState := 0.0;
end;

procedure TPhysicalBronzeCymbal.TriggerStrike(const AEvent: TDrumStrikeEvent;
  const ARig: TPhysicalDrumRig);
var
  I: Integer;
  V, LRad, LZoneMatch, LExc: Double;
begin
  V := Max(0.06, Min(1.0, AEvent.EffectiveVelocity01));
  LRad := AEvent.StrikeRadius01;

  if AEvent.Piece in [pkCowbell, pkRim, pkClap] then
  begin
    { Physical modal metal/wood bar percussion }
    if AEvent.Piece = pkCowbell then
    begin
      FAuxCount := 4;
      FAuxOmega[0] := 2.0 * Pi * 548.0; FAuxDamp[0] := 11.0; FAuxGain[0] := 0.55;
      FAuxOmega[1] := 2.0 * Pi * 822.0; FAuxDamp[1] := 14.0; FAuxGain[1] := 0.45;
      FAuxOmega[2] := 2.0 * Pi * 1495.0; FAuxDamp[2] := 26.0; FAuxGain[2] := 0.25;
      FAuxOmega[3] := 2.0 * Pi * 2680.0; FAuxDamp[3] := 44.0; FAuxGain[3] := 0.16;
    end
    else
    begin
      FAuxCount := 4;
      FAuxOmega[0] := 2.0 * Pi * 740.0;  FAuxDamp[0] := 28.0; FAuxGain[0] := 0.48;
      FAuxOmega[1] := 2.0 * Pi * 1680.0; FAuxDamp[1] := 42.0; FAuxGain[1] := 0.42;
      FAuxOmega[2] := 2.0 * Pi * 2890.0; FAuxDamp[2] := 60.0; FAuxGain[2] := 0.30;
      FAuxOmega[3] := 2.0 * Pi * 4350.0; FAuxDamp[3] := 85.0; FAuxGain[3] := 0.18;
    end;
    for I := 0 to FAuxCount - 1 do
      FAuxY1[I] := FAuxY1[I] + V * FAuxGain[I] * 0.95 * Sin(FAuxOmega[I] * FDt);
    Exit;
  end;

  { Physical Hi-Hat clutch target & immediate choke clamping }
  if AEvent.Piece = pkOpenHat then
    FTargetOpen01 := Max(0.55, AEvent.HatOpenness01)
  else if AEvent.Piece = pkClosedHat then
  begin
    FTargetOpen01 := Min(0.22, AEvent.HatOpenness01);
    if AEvent.IsChoke then
    begin
      FCurrentOpen01 := 0.02;
      FChokeTimerSec := 0.045; // 45 ms firm clutch damping clamp!
      FSizzleEnv := Min(0.65, FSizzleEnv + 0.30 * V); // Crisp "tss-chk" closure friction
    end;
  end
  else if AEvent.Piece = pkRide then
    FTargetOpen01 := 0.78;

  { Excite bronze plate modes continuously with Sin(w*dt) rate/freq-invariant scaling! }
  for I := 0 to FModeCount - 1 do
  begin
    { Bell/low strikes emphasize lower modes; edge strikes drive full upper wash }
    LZoneMatch := 1.0 - Abs(FModes[I].ZoneWeight - (0.35 + 0.55 * LRad)) * 0.55;
    LExc := V * LZoneMatch * (1.35 + 0.95 * NextWhiteNoise) * (0.75 + 0.55 * ARig.HatBrightness01);
    FModes[I].Y1 := FModes[I].Y1 + LExc * Sin(FModes[I].Omega * FDt);
  end;

  { Wood/nylon tip ping on bronze }
  FStickClickEnv := V * (0.16 + 0.22 * AEvent.BeaterHardness01);
  if AEvent.Piece = pkOpenHat then
    FSizzleEnv := Min(1.0, FSizzleEnv + 0.36 * V * (0.45 + 0.55 * FWash01))
  else
    FSizzleEnv := Min(0.55, FSizzleEnv + 0.18 * V);
end;

function TPhysicalBronzeCymbal.StepSample(out AOverheadSample: Double): Double;
var
  I: Integer;
  LOpenRate, LDampMult, LDamp, LA1, LB0, LNewY, LLowEnergy, LSum, LAuxSum: Double;
  LClick, LSizzle, LNonlin: Double;
begin
  { Smooth physical hi-hat clutch openness }
  LOpenRate := IfThen(FChokeTimerSec > 0.0, 95.0, 24.0);
  if FChokeTimerSec > 0.0 then
    FChokeTimerSec := Max(0.0, FChokeTimerSec - FDt);
  FCurrentOpen01 := FCurrentOpen01 + (FTargetOpen01 - FCurrentOpen01) * Min(1.0, LOpenRate * FDt);

  { Closed hat clamps damping aggressively; open hat lets bronze bloom freely }
  LDampMult := (1.0 - FCurrentOpen01) * (5.8 + 7.5 * FTightness01) + FCurrentOpen01 * (1.05 - 0.35 * FWash01);
  if FChokeTimerSec > 0.0 then
    LDampMult := LDampMult * 3.8; // Hard clutch choke kills open tail cleanly >18 dB in <40 ms!

  { Step bronze modal plate + cubic von Karman low->high shimmer transfer }
  LLowEnergy := 0.0;
  LSum := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    LDamp := Exp(-FModes[I].BaseDamp * LDampMult * FDt);
    LA1 := 2.0 * LDamp * Cos(FModes[I].Omega * FDt);
    LB0 := LDamp * LDamp;
    LNewY := LA1 * FModes[I].Y1 - LB0 * FModes[I].Y2;
    { Cubic energy transfer: strong low/mid modes pump shimmering upper modes }
    if (I >= 5) and (LLowEnergy > 1e-4) then
    begin
      LNonlin := LLowEnergy * (0.045 + 0.085 * FWash01) * (0.35 + 0.65 * FCurrentOpen01) * NextWhiteNoise;
      LNewY := LNewY + LNonlin * FDt * 60.0;
    end;
    if LNewY > 2.5 then LNewY := 2.5 else if LNewY < -2.5 then LNewY := -2.5;
    FModes[I].Y2 := FModes[I].Y1;
    FModes[I].Y1 := LNewY;

    if I < 6 then
      LLowEnergy := LLowEnergy + LNewY * LNewY;
    LSum := LSum + LNewY * FModes[I].Gain;
  end;

  { Step modal auxiliary percussion (cowbell / rim) }
  LAuxSum := 0.0;
  for I := 0 to FAuxCount - 1 do
  begin
    LDamp := Exp(-FAuxDamp[I] * FDt);
    LNewY := (2.0 * LDamp * Cos(FAuxOmega[I] * FDt)) * FAuxY1[I] - (LDamp * LDamp) * FAuxY2[I];
    FAuxY2[I] := FAuxY1[I];
    FAuxY1[I] := LNewY;
    LAuxSum := LAuxSum + LNewY * FAuxGain[I];
  end;

  { Stick tip transient + inter-plate sizzle friction }
  LClick := 0.0;
  if FStickClickEnv > 1e-5 then
  begin
    LClick := FStickClickEnv * 0.24 * NextWhiteNoise;
    FStickClickEnv := FStickClickEnv * Exp(-520.0 * FDt);
  end;
  LSizzle := 0.0;
  if FSizzleEnv > 1e-5 then
  begin
    LSizzle := FSizzleEnv * 0.14 * NextWhiteNoise * (0.45 + 0.55 * FBrightness01);
    FSizzleEnv := FSizzleEnv * Exp(-(14.0 + 38.0 * (1.0 - FCurrentOpen01)) * FDt);
  end;

  { Clean 380 Hz HPF on bronze output so hat/cymbal never muddies bass }
  Result := LSum * 0.68 + LClick + LSizzle;
  FHpState := 0.955 * (FHpState + Result - FHpPrev);
  FHpPrev := Result;
  Result := 0.88 * FastTanh((FHpState + LAuxSum) * 1.10);
  AOverheadSample := 0.90 * FastTanh((FHpState * 1.15 + LAuxSum * 0.85) * 1.10);
end;

end.
