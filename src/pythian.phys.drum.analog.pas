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
unit pythian.phys.drum.analog;

{$mode delphi}
{$H+}

interface

uses
  pythian.percussion,
  pythian.phys.drum.types;

type
  { Pure-Pascal Wave Digital Filter / Circuit-Level Analog Drum Machine Engine
    for pcAnalog808:
      - Bridged-T kick resonator with real residual capacitor charge on rapid hits
        + punch pitch accent + asymmetric transistor warmth
      - Twin-T dual-body analog snare + snappy band-shaped white-noise VCA
      - Authentic 6-oscillator Schmitt-trigger metallic hi-hat network
        (205.3, 304.4, 369.6, 522.7, 540.0, 800.0 Hz) + resonant BPF/HPF + choke
      - Classic dual-oscillator analog cowbell (540 / 800 Hz) }
  TWdfAnalogDrumKit = class
  private
    FSimRate: Integer;
    FDt: Double;
    FRig: TPhysicalDrumRig;
    { Bridged-T Kick circuit state }
    FKickBaseHz: Double;
    FKickY1, FKickY2: Double;
    FKickPitchEnv: Double;
    FKickPulseEnv: Double;
    FKickDamp: Double;
    FKickDrive: Double;

    { Twin-T Snare circuit state }
    FSnareF1, FSnareF2: Double;
    FSnareA1, FSnareA2, FSnareB1, FSnareB2: Double;
    FSnareNoiseEnv: Double;
    FSnareHpIn, FSnareHpOut, FSnareLpOut: Double;

    { 6-Oscillator Schmitt Metallic Hat + Choke circuit state }
    FMetalPhases: array[0..5] of Double;
    FMetalInc: array[0..5] of Double;
    FHatVcaEnv: Double;
    FHatDecayRate: Double;
    FHatBp1, FHatBp2, FHatHpIn, FHatHpOut: Double;

    { Dual-oscillator analog cowbell / rim }
    FCbEnv: Double;
    FCbBp1, FCbBp2: Double;

    FRngState: Cardinal;
    function NextNoise: Double; inline;
  public
    constructor Create(const ASimRate: Integer; const ARig: TPhysicalDrumRig;
      const ASeed: Cardinal);
    procedure Reset;
    procedure TriggerStrike(const AEvent: TDrumStrikeEvent);
    procedure StepSamples(out AKick, ASnare, AHat: Double);
  end;

implementation

uses
  Math;

const
  CMetalOscHz: array[0..5] of Double = (205.3, 304.4, 369.6, 522.7, 540.0, 800.0);

function AnalogSat(const X: Double): Double; inline;
var
  E: Double;
begin
  if X >= 6.0 then Exit(1.0);
  if X <= -6.0 then Exit(-1.0);
  E := Exp(2.0 * X);
  Result := (E - 1.0) / (E + 1.0);
end;

function TWdfAnalogDrumKit.NextNoise: Double;
begin
  FRngState := FRngState xor (FRngState shl 13);
  FRngState := FRngState xor (FRngState shr 17);
  FRngState := FRngState xor (FRngState shl 5);
  Result := (Double(FRngState and $00FFFFFF) / Double($00800000)) - 1.0;
end;

constructor TWdfAnalogDrumKit.Create(const ASimRate: Integer;
  const ARig: TPhysicalDrumRig; const ASeed: Cardinal);
var
  I: Integer;
  LTuneK, LTuneS, LDrift: Double;
begin
  inherited Create;
  FSimRate := Max(24000, ASimRate);
  FDt := 1.0 / Double(FSimRate);
  FRig := ARig;
  FRngState := ASeed xor $80800808;
  if FRngState = 0 then FRngState := $80808081;

  LTuneK := Power(2.0, ARig.KickTuneSemi / 12.0);
  LTuneS := Power(2.0, ARig.SnareTuneSemi / 12.0);
  FKickBaseHz := 51.0 * LTuneK;
  FKickDamp := 4.0 + 7.2 * ARig.KickDamp01;
  FKickDrive := 1.08 + 0.55 * ARig.BusGlue01;

  FSnareF1 := 184.0 * LTuneS;
  FSnareF2 := 338.0 * LTuneS;

  for I := 0 to 5 do
  begin
    LDrift := 1.0 + 0.004 * NextNoise; // Subtle vintage analog resistor tolerance
    FMetalInc[I] := (CMetalOscHz[I] * LDrift * (0.94 + 0.14 * ARig.HatBrightness01)) * FDt;
    FMetalPhases[I] := Double(I) * 0.17;
  end;

  Reset;
end;

procedure TWdfAnalogDrumKit.Reset;
begin
  FKickY1 := 0.0; FKickY2 := 0.0;
  FKickPitchEnv := 0.0; FKickPulseEnv := 0.0;
  FSnareA1 := 0.0; FSnareA2 := 0.0; FSnareB1 := 0.0; FSnareB2 := 0.0;
  FSnareNoiseEnv := 0.0; FSnareHpIn := 0.0; FSnareHpOut := 0.0; FSnareLpOut := 0.0;
  FHatVcaEnv := 0.0; FHatDecayRate := 35.0;
  FHatBp1 := 0.0; FHatBp2 := 0.0; FHatHpIn := 0.0; FHatHpOut := 0.0;
  FCbEnv := 0.0; FCbBp1 := 0.0; FCbBp2 := 0.0;
end;

procedure TWdfAnalogDrumKit.TriggerStrike(const AEvent: TDrumStrikeEvent);
var
  V: Double;
begin
  V := Max(0.08, Min(1.0, AEvent.EffectiveVelocity01));
  case AEvent.Piece of
    pkKick:
    begin
      { Bridged-T resonator keeps residual capacitor charge (FKickY1) and injects a
        rate-invariant Sin(w*dt) pulse so peak amplitude is calibrated across 48/96/192 kHz! }
      FKickPitchEnv := Min(1.4, FKickPitchEnv * 0.3 + V * (0.65 + 0.70 * FRig.KickPunch01));
      FKickY1 := FKickY1 * 0.35 + (0.90 * V) * Sin(2.0 * Pi * FKickBaseHz * (1.0 + 1.85 * FKickPitchEnv) * FDt);
      FKickPulseEnv := V * (0.20 + 0.28 * FRig.KickPunch01);
    end;
    pkSnare, pkClap:
    begin
      FSnareA1 := FSnareA1 * 0.35 + (0.76 * V) * Sin(2.0 * Pi * FSnareF1 * FDt);
      FSnareB1 := FSnareB1 * 0.35 + (0.56 * V) * Sin(2.0 * Pi * FSnareF2 * FDt);
      FSnareNoiseEnv := Min(1.2, FSnareNoiseEnv * 0.25 + V * (0.52 + 0.68 * FRig.SnareWireMix01));
    end;
    pkClosedHat:
    begin
      FHatVcaEnv := V * 0.85;
      FHatDecayRate := 26.0 + 36.0 * FRig.HatTightness01;
      if AEvent.IsChoke then
        FHatDecayRate := FHatDecayRate * 1.35; // Hard analog VCA choke
    end;
    pkOpenHat, pkRide:
    begin
      FHatVcaEnv := V * 0.92;
      FHatDecayRate := 4.2 + 5.5 * (1.0 - FRig.HatWash01);
    end;
    pkCowbell, pkRim:
    begin
      FCbEnv := Min(1.0, FCbEnv * 0.3 + V * 0.85);
    end;
  else
    FKickY1 := FKickY1 * 0.4 + 0.55 * V;
  end;
end;

procedure TWdfAnalogDrumKit.StepSamples(out AKick, ASnare, AHat: Double);
var
  I: Integer;
  LKOmega, LKDamp, LNew, LSA, LSB, LN, LSnHp, LMetal, LW0, LF, LCb: Double;
begin
  { 1) WDF Bridged-T Kick Resonator }
  LKOmega := 2.0 * Pi * (FKickBaseHz * (1.0 + 1.85 * FKickPitchEnv));
  LKDamp := Exp(-FKickDamp * FDt);
  LNew := (2.0 * LKDamp * Cos(LKOmega * FDt)) * FKickY1 - (LKDamp * LKDamp) * FKickY2;
  FKickY2 := FKickY1;
  FKickY1 := LNew;
  FKickPitchEnv := FKickPitchEnv * Exp(-38.0 * FDt);
  AKick := LNew + FKickPulseEnv * 0.32;
  FKickPulseEnv := FKickPulseEnv * Exp(-620.0 * FDt);
  AKick := 0.90 * AnalogSat(AKick * FKickDrive);

  { 2) Twin-T Dual-Body Snare + Band-Shaped Analog Noise VCA }
  LKDamp := Exp(-(14.0 + 10.0 * FRig.SnareDamp01) * FDt);
  LSA := (2.0 * LKDamp * Cos(2.0 * Pi * FSnareF1 * FDt)) * FSnareA1 - (LKDamp * LKDamp) * FSnareA2;
  FSnareA2 := FSnareA1; FSnareA1 := LSA;
  LSB := (2.0 * LKDamp * Cos(2.0 * Pi * FSnareF2 * FDt)) * FSnareB1 - (LKDamp * LKDamp) * FSnareB2;
  FSnareB2 := FSnareB1; FSnareB1 := LSB;

  LN := NextNoise;
  { Smooth analog noise band: HPF ~1.1 kHz + LPF ~6.8 kHz (crisp without sizzle!) }
  FSnareLpOut := 0.62 * FSnareLpOut + 0.38 * LN;
  LSnHp := 0.88 * (FSnareHpOut + FSnareLpOut - FSnareHpIn);
  FSnareHpIn := FSnareLpOut; FSnareHpOut := LSnHp;
  ASnare := (LSA * 0.52 + LSB * 0.30 + LSnHp * FSnareNoiseEnv * 0.78);
  FSnareNoiseEnv := FSnareNoiseEnv * Exp(-(12.5 + 14.0 * FRig.SnareWireTension01) * FDt);
  ASnare := 0.88 * AnalogSat(ASnare * (1.0 + 0.45 * FRig.BusGlue01));

  { 3) 6-Oscillator Schmitt-Trigger Metallic Hat + Cowbell }
  LMetal := 0.0;
  for I := 0 to 5 do
  begin
    FMetalPhases[I] := FMetalPhases[I] + FMetalInc[I];
    if FMetalPhases[I] >= 1.0 then FMetalPhases[I] := FMetalPhases[I] - 1.0;
    if FMetalPhases[I] < 0.5 then LMetal := LMetal + 0.16667
    else LMetal := LMetal - 0.16667;
  end;
  { Resonant 7.2 kHz analog bandpass + 5 kHz HPF }
  LW0 := 2.0 * Sin(Pi * Min(0.38, (5400.0 + 2600.0 * FRig.HatBrightness01) * FDt));
  LF := LMetal - FHatBp2 - 0.72 * FHatBp1;
  FHatBp1 := FHatBp1 + LW0 * LF;
  FHatBp2 := FHatBp2 + LW0 * FHatBp1;
  FHatHpOut := 0.78 * (FHatHpOut + FHatBp1 - FHatHpIn);
  FHatHpIn := FHatBp1;
  AHat := FHatHpOut * FHatVcaEnv * 1.18;
  FHatVcaEnv := FHatVcaEnv * Exp(-FHatDecayRate * FDt);

  if FCbEnv > 1e-5 then
  begin
    LCb := (IfThen(FMetalPhases[4] < 0.5, 0.5, -0.5) + IfThen(FMetalPhases[5] < 0.5, 0.5, -0.5));
    LW0 := 2.0 * Sin(Pi * Min(0.35, 920.0 * FDt));
    LF := LCb - FCbBp2 - 0.55 * FCbBp1;
    FCbBp1 := FCbBp1 + LW0 * LF;
    FCbBp2 := FCbBp2 + LW0 * FCbBp1;
    AHat := AHat + FCbBp1 * FCbEnv * 0.42;
    FCbEnv := FCbEnv * Exp(-14.0 * FDt);
  end;
  AHat := 0.86 * AnalogSat(AHat * 1.15);
end;

end.
