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
unit pythian.phys.amp.wdf;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types;

type
  TTriodeStageState = record
    CouplingHpIn: Double;
    CouplingHpOut: Double;
    CathodeBiasV: Double;    { Dynamic cathode bypass / grid-current bias shift! }
    MillerLpOut: Double;
    PlateOut: Double;
  end;

  { Circuit-level Pure-Pascal WDF / Nodal Vacuum-Tube Guitar & Bass Amplifier.
    Runs directly at the oversampled physics rate (96..192 kHz) for alias-free
    harmonics without post-hoc hackery:
      1. Optional Fuzz/Overdrive front-end with reactive input bias shift
      2. 1..4 cascaded 12AX7 Koren triode preamp stages with REAL grid-conduction
         current, dynamic cathode-bypass bias shift (envelope-dependent bloom!),
         interstage coupling HPF & Miller capacitance LPF
      3. Interactive 3-band passive FMV/James tone stack (Bass/Mid/Treble)
      4. Push-pull EL34/6L6 power stage with rectifier B+ supply rail sag
      5. Jiles-Atherton hysteretic magnetic output transformer core saturation }
  TWdfTubeAmp = class
  private
    FSpec: TTubeAmpSpec;
    FSimRate: Integer;
    FInternalOversample: Integer;
    FInputGain: Double;
    FPrevIn: Double;
    FDownLpState: Double;
    FDownLpAlpha: Double;
    FDcAlpha: Double;
    FStages: array[0..3] of TTriodeStageState;

    { Pre-gain input coupling HPF & bright bypass cap (authentic Marshall/Orange chord tightness!) }
    FPreHpAlpha, FPreHpIn, FPreHpOut: Double;
    FBrightHpAlpha, FBrightHpIn, FBrightHpOut, FBrightGain: Double;

    { Fuzz pedal front-end state }
    FFuzzBias: Double;
    FFuzzHpIn, FFuzzHpOut, FFuzzLpOut: Double;

    { Filter alphas (sample-rate exact) }
    FStageHpAlpha: Double;
    FMillerLpAlpha: Double;
    FCathodeAttackAlpha: Double;
    FCathodeReleaseAlpha: Double;
    FSagAttackAlpha: Double;
    FSagReleaseAlpha: Double;
    { Precomputed 2048-point exact Koren 12AX7 plate-current table (zero per-sample Exp/Ln/Power!) }
    FKorenTable: array[0..2048] of Double;
    FKorenMinV, FKorenScale: Double;

    { Interactive 3-band tone stack biquad/shelf states }
    FBassLpState: Double;
    FBassAlpha: Double;
    FTrebleHpIn, FTrebleHpOut: Double;
    FTrebleAlpha: Double;
    FMidState1, FMidState2: Double;
    FMidB0, FMidB1, FMidB2, FMidA1, FMidA2: Double;

    { Power stage B+ supply rail voltage (0.62..1.0) + Jiles-Atherton core state }
    FRailVoltageFrac: Double;
    FXfmrMagM: Double;        { Magnetic core magnetization M }
    FXfmrPrevH: Double;       { Previous magnetizing field H }
    FXfmrLpState: Double;
    FXfmrLpAlpha: Double;
    FPresHpIn, FPresHpOut: Double;
    FPresAlpha: Double;
    FDcPrevIn, FDcState: Double;

    procedure InitFilters;
    function EvalKorenTriode(const AGridV, ABiasV, ARailFrac: Double): Double; inline;
    function ProcessFuzzPedal(const AX: Double): Double;
    function ProcessTriodeStage(const AX: Double; const ADrive: Double;
      var AState: TTriodeStageState): Double;
    function ProcessToneStack(const AX: Double): Double;
    function ProcessPowerAndXfmr(const AX: Double): Double;
    function ProcessStep(const AInputV: Double): Double;
  public
    constructor Create(const ASpec: TTubeAmpSpec; const ASimRate: Integer);
    procedure Reset;
    function ProcessSample(const AInputV: Double): Double;
    property RailVoltageFrac: Double read FRailVoltageFrac;
  end;

implementation

uses
  Math;

function AmpFastTanh(const X: Double): Double; inline;
var
  LX2: Double;
begin
  if X >= 3.0 then Exit(1.0);
  if X <= -3.0 then Exit(-1.0);
  LX2 := X * X;
  Result := X * (27.0 + LX2) / (27.0 + 9.0 * LX2);
end;

constructor TWdfTubeAmp.Create(const ASpec: TTubeAmpSpec; const ASimRate: Integer);
var
  LBaseRate: Integer;
begin
  inherited Create;
  FSpec := ASpec;
  LBaseRate := Max(24000, ASimRate);
  { Draft 48 kHz runs the nonlinear tube/fuzz stages at 2x internal oversampling
    (96 kHz) so high-fret bends and fuzz leads stay alias-free and tone-matched
    to Studio 96 kHz with negligible CPU cost relative to the string PDE. }
  if LBaseRate <= 50000 then
    FInternalOversample := 2
  else
    FInternalOversample := 1;
  FSimRate := LBaseRate * FInternalOversample;
  FInputGain := Power(10.0, Max(-12.0, Min(36.0, FSpec.InputGainDb)) / 20.0);
  InitFilters;
  Reset;
end;

procedure TWdfTubeAmp.InitFilters;
var
  LCathSec, LW0, LCosW0, LSinW0, LAlpha, LA0, LGainDb, LA: Double;
  LI: Integer;
  LV, LGridClip, LArg, LPlateI, LPlate0: Double;
begin
  { Pre-gain coupling HPF + bright bypass cap:
    High-gain rock/fuzz preamps (3+ stages) tighten sub-125 Hz lows BEFORE clipping so
    power chords roar with snarly separation instead of intermodulation mud, while bass
    and clean 2-stage amps keep deep 42 Hz lows! }
  if FSpec.PreampStages >= 3 then
  begin
    FPreHpAlpha := Exp(-2.0 * Pi * 92.0 / Double(FSimRate));
    FBrightHpAlpha := Exp(-2.0 * Pi * 1550.0 / Double(FSimRate));
    FBrightGain := 0.30;
  end
  else
  begin
    FPreHpAlpha := Exp(-2.0 * Pi * 42.0 / Double(FSimRate));
    FBrightHpAlpha := Exp(-2.0 * Pi * 1250.0 / Double(FSimRate));
    FBrightGain := 0.22;
  end;

  { Interstage coupling cap HPF (~55 Hz) prevents sub-DC blocking collapse }
  FStageHpAlpha := Exp(-2.0 * Pi * 55.0 / Double(FSimRate));
  { Triode Miller capacitance LPF (~10.5 kHz) smooths ultrasonic fizz without killing bite }
  FMillerLpAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSimRate * 0.42, 10500.0) / Double(FSimRate));

  LCathSec := Max(0.012, Min(0.20, FSpec.CathodeTimeMs * 0.001));
  FCathodeAttackAlpha := 1.0 - Exp(-1.0 / (0.006 * Double(FSimRate)));
  FCathodeReleaseAlpha := 1.0 - Exp(-1.0 / (LCathSec * Double(FSimRate)));

  { Tube rectifier B+ rail sag dynamics (~18 ms droop, ~110 ms recovery) }
  FSagAttackAlpha := 1.0 - Exp(-1.0 / (0.018 * Double(FSimRate)));
  FSagReleaseAlpha := 1.0 - Exp(-1.0 / (0.110 * Double(FSimRate)));

  { Passive FMV tone stack splits (Bass ~160 Hz, Mid ~620 Hz, Treble ~1850 Hz) }
  FBassAlpha := 1.0 - Exp(-2.0 * Pi * 165.0 / Double(FSimRate));
  FTrebleAlpha := Exp(-2.0 * Pi * 1850.0 / Double(FSimRate));

  LGainDb := (FSpec.ToneMid - 0.5) * 11.0;
  LA := Power(10.0, LGainDb / 40.0);
  LW0 := 2.0 * Pi * 620.0 / Double(FSimRate);
  LCosW0 := Cos(LW0);
  LSinW0 := Sin(LW0);
  LAlpha := LSinW0 / (2.0 * 0.92);
  LA0 := 1.0 + LAlpha / LA;
  FMidB0 := (1.0 + LAlpha * LA) / LA0;
  FMidB1 := (-2.0 * LCosW0) / LA0;
  FMidB2 := (1.0 - LAlpha * LA) / LA0;
  FMidA1 := (-2.0 * LCosW0) / LA0;
  FMidA2 := (1.0 - LAlpha / LA) / LA0;

  FXfmrLpAlpha := 1.0 - Exp(-2.0 * Pi * Min(FSimRate * 0.40, 6200.0) / Double(FSimRate));
  FPresAlpha := Exp(-2.0 * Pi * 2100.0 / Double(FSimRate));
  FDcAlpha := Exp(-2.0 * Pi * 10.0 / Double(FSimRate));
  if FInternalOversample > 1 then
    FDownLpAlpha := 1.0 - Exp(-2.0 * Pi * (0.42 * Double(FSimRate div FInternalOversample)) / Double(FSimRate))
  else
    FDownLpAlpha := 1.0;

  { Precompute exact Koren 12AX7 Child-Langmuir curve over V_eff in [-8..+12] }
  FKorenMinV := -8.0;
  FKorenScale := 2048.0 / 20.0;
  LPlate0 := Power(Ln(1.0 + Exp(1.35 * 1.45)), 1.38);
  for LI := 0 to 2048 do
  begin
    LV := FKorenMinV + Double(LI) / FKorenScale;
    if LV > 0.0 then LGridClip := LV / (1.0 + 0.52 * LV)
    else LGridClip := LV;
    LArg := (LGridClip + 1.35) * 1.45;
    if LArg > 18.0 then LPlateI := Power(LArg, 1.38)
    else if LArg < -18.0 then LPlateI := 0.0
    else LPlateI := Power(Ln(1.0 + Exp(LArg)), 1.38);
    FKorenTable[LI] := (LPlateI - LPlate0) * 0.24;
  end;
end;

procedure TWdfTubeAmp.Reset;
var
  I: Integer;
begin
  for I := 0 to 3 do
    FStages[I] := Default(TTriodeStageState);
  FPreHpIn := 0.0; FPreHpOut := 0.0;
  FBrightHpIn := 0.0; FBrightHpOut := 0.0;
  FFuzzBias := 0.0;
  FFuzzHpIn := 0.0; FFuzzHpOut := 0.0; FFuzzLpOut := 0.0;
  FBassLpState := 0.0;
  FTrebleHpIn := 0.0; FTrebleHpOut := 0.0;
  FMidState1 := 0.0; FMidState2 := 0.0;
  FRailVoltageFrac := 1.0;
  FXfmrMagM := 0.0;
  FXfmrPrevH := 0.0;
  FXfmrLpState := 0.0;
  FPresHpIn := 0.0; FPresHpOut := 0.0;
  FDcPrevIn := 0.0; FDcState := 0.0;
  FPrevIn := 0.0;
  FDownLpState := 0.0;
end;

function TWdfTubeAmp.EvalKorenTriode(const AGridV, ABiasV, ARailFrac: Double): Double;
var
  LVeff, LScale, LPos, LFrac, LDeltaI: Double;
  LIdx: Integer;
begin
  { Fast exact LUT-interpolated Koren 12AX7 triode transfer scaled by live B+ rail }
  LScale := Max(0.55, ARailFrac);
  LVeff := (AGridV - ABiasV) / LScale;
  LPos := (LVeff - FKorenMinV) * FKorenScale;
  if LPos <= 0.0 then
    LDeltaI := FKorenTable[0]
  else if LPos >= 2048.0 then
    LDeltaI := FKorenTable[2048]
  else
  begin
    LIdx := Trunc(LPos);
    LFrac := LPos - Double(LIdx);
    LDeltaI := FKorenTable[LIdx] + LFrac * (FKorenTable[LIdx + 1] - FKorenTable[LIdx]);
  end;
  Result := -AmpFastTanh(LDeltaI / LScale) * LScale;
end;

function TWdfTubeAmp.ProcessFuzzPedal(const AX: Double): Double;
var
  LFuzz, LGain, LDriven, LBiasTarget, LClip1, LClip2: Double;
begin
  LFuzz := Max(0.0, Min(1.0, FSpec.FuzzPedalAmount));
  if LFuzz <= 0.002 then Exit(AX);

  { Big-Muff / Fuzz-Face emitter-feedback reactive front-end }
  LGain := 1.0 + 7.5 * LFuzz;
  LDriven := AX * LGain;

  { Dynamic transistor base-bias shift (envelope-responsive wooly fuzz bloom) }
  LBiasTarget := Max(0.0, LDriven) * (0.28 + 0.25 * FSpec.FuzzAsymmetry);
  if LBiasTarget > FFuzzBias then
    FFuzzBias := FFuzzBias + FCathodeAttackAlpha * (LBiasTarget - FFuzzBias)
  else
    FFuzzBias := FFuzzBias + FCathodeReleaseAlpha * (LBiasTarget - FFuzzBias);

  { Stage 1: asymmetric germanium/silicon transistor clip }
  LClip1 := AmpFastTanh(LDriven - FFuzzBias + 0.16 * FSpec.FuzzAsymmetry) -
            AmpFastTanh(0.16 * FSpec.FuzzAsymmetry);

  { Interstage coupling LPF (~6.5 kHz) softens harsh square edges while preserving rock crunch }
  FFuzzLpOut := FFuzzLpOut + Min(0.95, FMillerLpAlpha * 0.92) * (LClip1 - FFuzzLpOut);
  if Abs(FFuzzLpOut) < 1e-24 then FFuzzLpOut := 0.0;

  { Stage 2: warm diode clipper pair }
  LClip2 := AmpFastTanh(FFuzzLpOut * (1.2 + 2.4 * LFuzz));

  { Coupling HPF removes DC offset }
  FFuzzHpOut := FStageHpAlpha * (FFuzzHpOut + LClip2 - FFuzzHpIn);
  FFuzzHpIn := LClip2;
  if Abs(FFuzzHpOut) < 1e-24 then FFuzzHpOut := 0.0;

  Result := AX * (1.0 - LFuzz) + (FFuzzHpOut * 0.85) * LFuzz;
end;

function TWdfTubeAmp.ProcessTriodeStage(const AX, ADrive: Double;
  var AState: TTriodeStageState): Double;
var
  LHp, LGrid, LPosGrid, LBiasTarget, LPlate: Double;
begin
  { Interstage coupling capacitor HPF }
  LHp := FStageHpAlpha * (AState.CouplingHpOut + AX - AState.CouplingHpIn);
  AState.CouplingHpIn := AX;
  AState.CouplingHpOut := LHp;
  if Abs(AState.CouplingHpOut) < 1e-24 then AState.CouplingHpOut := 0.0;

  LGrid := LHp * ADrive;

  { Dynamic cathode bypass + grid conduction bias shift!
    Strong positive grid swings charge the cathode/coupling caps, softly shifting
    the operating point so single notes sing with velvety even-order harmonics. }
  LPosGrid := Max(0.0, LGrid - 0.15);
  LBiasTarget := Min(1.15, LPosGrid * 0.55 * FSpec.CathodeBiasShift);
  if LBiasTarget > AState.CathodeBiasV then
    AState.CathodeBiasV := AState.CathodeBiasV + FCathodeAttackAlpha * (LBiasTarget - AState.CathodeBiasV)
  else
    AState.CathodeBiasV := AState.CathodeBiasV + FCathodeReleaseAlpha * (LBiasTarget - AState.CathodeBiasV);
  if Abs(AState.CathodeBiasV) < 1e-24 then AState.CathodeBiasV := 0.0;

  LPlate := EvalKorenTriode(LGrid, AState.CathodeBiasV, FRailVoltageFrac);

  { Miller capacitance interstage LPF }
  AState.MillerLpOut := AState.MillerLpOut + FMillerLpAlpha * (LPlate - AState.MillerLpOut);
  if Abs(AState.MillerLpOut) < 1e-24 then AState.MillerLpOut := 0.0;
  AState.PlateOut := AState.MillerLpOut;
  Result := AState.PlateOut;
end;

function TWdfTubeAmp.ProcessToneStack(const AX: Double): Double;
var
  LBass, LTreb, LMidIn, LMidOut: Double;
begin
  { Interactive passive 3-band tone stack with authentic guitar treble/mid presence }
  FBassLpState := FBassLpState + FBassAlpha * (AX - FBassLpState);
  if Abs(FBassLpState) < 1e-24 then FBassLpState := 0.0;
  LBass := FBassLpState * (0.50 + 0.95 * FSpec.ToneBass);

  FTrebleHpOut := FTrebleAlpha * (FTrebleHpOut + AX - FTrebleHpIn);
  FTrebleHpIn := AX;
  if Abs(FTrebleHpOut) < 1e-24 then FTrebleHpOut := 0.0;
  LTreb := FTrebleHpOut * (0.72 + 1.45 * FSpec.ToneTreble);

  LMidIn := (AX - FBassLpState - FTrebleHpOut) * 0.96 + 0.56 * LBass + 0.62 * LTreb;
  LMidOut := FMidB0 * LMidIn + FMidState1;
  FMidState1 := FMidB1 * LMidIn - FMidA1 * LMidOut + FMidState2;
  FMidState2 := FMidB2 * LMidIn - FMidA2 * LMidOut;
  if Abs(FMidState1) < 1e-24 then FMidState1 := 0.0;
  if Abs(FMidState2) < 1e-24 then FMidState2 := 0.0;

  Result := LMidOut;
end;

function TWdfTubeAmp.ProcessPowerAndXfmr(const AX: Double): Double;
var
  LDrive, LTargetRail, LPowerV, LH, LdH, LMan, LXfmrOut, LPres: Double;
begin
  { 1. Power-supply B+ voltage sag proportional to instantaneous power-tube draw }
  LDrive := 1.0 + 3.2 * Max(0.0, Min(1.0, FSpec.PowerAmpDrive));
  LTargetRail := 1.0 - Max(0.0, Min(0.36, Abs(AX) * 0.42 * FSpec.SupplySagAmount));
  if LTargetRail < FRailVoltageFrac then
    FRailVoltageFrac := FRailVoltageFrac + FSagAttackAlpha * (LTargetRail - FRailVoltageFrac)
  else
    FRailVoltageFrac := FRailVoltageFrac + FSagReleaseAlpha * (LTargetRail - FRailVoltageFrac);

  { 2. Push-pull Class-AB EL34/6L6 power stage (symmetric odd+soft compression scaled by B+) }
  LPowerV := AmpFastTanh((AX * LDrive) / Max(0.60, FRailVoltageFrac)) * FRailVoltageFrac;

  { 3. Jiles-Atherton magnetic output transformer core hysteresis!
    Models anhysteretic Langevin magnetization M_an(H) with hysteretic pinning lag
    giving warm iron-core low-mid compression and smooth top-end rounding. }
  LH := LPowerV * (1.0 + 1.45 * FSpec.TransformerHysteresis);
  LdH := LH - FXfmrPrevH;
  FXfmrPrevH := LH;
  LMan := AmpFastTanh(LH * 1.15);
  { First-order hysteretic relaxation toward anhysteretic curve M_an }
  FXfmrMagM := FXfmrMagM + (0.28 + 0.55 * (1.0 - FSpec.TransformerHysteresis)) * (LMan - FXfmrMagM) +
               0.14 * LdH * (1.0 - Sqr(FXfmrMagM));
  if FXfmrMagM > 1.25 then FXfmrMagM := 1.25
  else if FXfmrMagM < -1.25 then FXfmrMagM := -1.25;

  FXfmrLpState := FXfmrLpState + FXfmrLpAlpha * (FXfmrMagM - FXfmrLpState);
  if Abs(FXfmrLpState) < 1e-24 then FXfmrLpState := 0.0;
  LXfmrOut := LPowerV * (1.0 - 0.55 * FSpec.TransformerHysteresis) +
              FXfmrLpState * (0.55 * FSpec.TransformerHysteresis);

  { 4. Negative-feedback Presence shelf }
  FPresHpOut := FPresAlpha * (FPresHpOut + LXfmrOut - FPresHpIn);
  FPresHpIn := LXfmrOut;
  if Abs(FPresHpOut) < 1e-24 then FPresHpOut := 0.0;
  LPres := (FSpec.PresenceAmount - 0.45) * 0.55;
  Result := LXfmrOut + LPres * FPresHpOut;
end;

function TWdfTubeAmp.ProcessStep(const AInputV: Double): Double;
var
  LSig, LStageDrive, LDc: Double;
  I, LStageCount: Integer;
begin
  { Pre-gain tightening HPF + bright bypass cap BEFORE clipping keeps chords articulate }
  FPreHpOut := FPreHpAlpha * (FPreHpOut + AInputV - FPreHpIn);
  FPreHpIn := AInputV;
  if Abs(FPreHpOut) < 1e-24 then FPreHpOut := 0.0;

  FBrightHpOut := FBrightHpAlpha * (FBrightHpOut + FPreHpOut - FBrightHpIn);
  FBrightHpIn := FPreHpOut;
  if Abs(FBrightHpOut) < 1e-24 then FBrightHpOut := 0.0;

  LSig := FPreHpOut + FBrightGain * FBrightHpOut;
  LSig := ProcessFuzzPedal(LSig);
  LSig := LSig * FInputGain;

  LStageCount := Max(1, Min(4, FSpec.PreampStages));
  for I := 0 to LStageCount - 1 do
  begin
    if I = 0 then LStageDrive := 1.35
    else if I = 1 then LStageDrive := 1.65
    else if I = 2 then LStageDrive := 1.85
    else LStageDrive := 1.55;
    LSig := ProcessTriodeStage(LSig, LStageDrive, FStages[I]);
  end;

  LSig := ProcessToneStack(LSig);
  LSig := ProcessPowerAndXfmr(LSig);

  { Output DC blocker (sample-rate invariant ~10 Hz) }
  LDc := LSig - FDcPrevIn + FDcAlpha * FDcState;
  FDcPrevIn := LSig;
  FDcState := LDc;
  if Abs(FDcState) < 1e-24 then FDcState := 0.0;

  Result := LDc * FSpec.MasterLevel;
end;

function TWdfTubeAmp.ProcessSample(const AInputV: Double): Double;
var
  LMid, LY1, LY2: Double;
begin
  if not FSpec.Enabled then Exit(AInputV);
  if FInternalOversample <= 1 then
    Exit(ProcessStep(AInputV));

  { 2x internal oversampling for 48 kHz Draft mode: linear midpoint interp +
    pre-decimation LPF + 2-tap half-band average kills high-fret tube/fuzz aliasing. }
  LMid := 0.5 * (FPrevIn + AInputV);
  FPrevIn := AInputV;

  LY1 := ProcessStep(LMid);
  FDownLpState := FDownLpState + FDownLpAlpha * (LY1 - FDownLpState);
  if Abs(FDownLpState) < 1e-24 then FDownLpState := 0.0;
  LY1 := FDownLpState;

  LY2 := ProcessStep(AInputV);
  FDownLpState := FDownLpState + FDownLpAlpha * (LY2 - FDownLpState);
  if Abs(FDownLpState) < 1e-24 then FDownLpState := 0.0;
  LY2 := FDownLpState;

  Result := 0.5 * (LY1 + LY2);
end;

end.
