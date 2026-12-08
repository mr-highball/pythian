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
unit pythian.phys.speaker;

{$mode delphi}
{$H+}

interface

uses
  pythian.phys.types;

const
  MaxSpeakerConeModes = 32;

type
  TSpeakerConeMode = record
    FreqHz: Double;
    CosW, SinW, Decay: Double;
    GainOnAxis: Double;
    GainOffAxis: Double;
    X, Y: Double;
  end;

  { Physical Electro-Mechanical Loudspeaker + 2D Paper Cone Breakup Modal Bank
    + Closed/Open Cabinet Cavity + Dual Stereo Virtual Mic + Closed-Loop SPL Feedback.

    Models:
      - Nonlinear Thiele-Small electro-mechanical voice coil: Bl(x) magnetic rolloff
        and progressive spider compliance Kms(x) at high excursion
      - 24..32 calibrated axisymmetric & circumferential paper cone breakup modes
        (Celestion Greenback, Vintage 30, Jensen C12N, Ampeg 8x10, Jazz 1x12)
      - Steep physical radiation low-pass + dual-mic stereo phase decorrelation
      - Delayed stage SPL acoustic feedback signal back into guitar string PDEs! }
  TPhysicalSpeakerCabinet = class
  private
    FSpec: TSpeakerSpec;
    FSimRate: Integer;
    FK: Double;

    { Nonlinear Thiele-Small voice-coil / piston electro-mechanical state }
    FMms, FRms, FKms0, FBl0, FRe, FLe: Double;
    FCoilCurrent: Double;
    FConeDispX: Double;
    FConeVelV: Double;

    { 2D paper cone breakup + cabinet standing-wave modal bank }
    FModes: array[0..MaxSpeakerConeModes - 1] of TSpeakerConeMode;
    FModeCount: Integer;

    { Physical radiation steep 24 dB/oct cabinet rolloff (on-axis & off-axis) }
    FLp1A, FLp2A, FLp1B, FLp2B: Double;
    FLpOnAlpha, FLpOffAlpha: Double;

    { Off-axis mic acoustic micro-delay (~1.1 ms) & closed-loop stage SPL feedback buffer }
    FMicDelayBuf: array of Double;
    FMicDelayPos: Integer;
    FMicDelayLen: Integer;

    FFeedBuf: array of Double;
    FFeedPos: Integer;
    FFeedLen: Integer;
    FFeedEnv: Double;
    FFeedLp: Double;
    FFeedHpIn, FFeedHpOut: Double;

    procedure InitCabinetPhysics;
  public
    constructor Create(const ASpec: TSpeakerSpec; const ASimRate: Integer);
    procedure Reset;
    { Steps speaker cabinet and returns dual-mic stereo output plus delayed
      acoustic SPL feedback force (N) to inject back onto guitar strings. }
    procedure ProcessSample(const AAmpVoltage: Double;
      out ALeft, ARight, AAcousticFeedbackForceN: Double);
    property LastExcursionM: Double read FConeDispX;
  end;

implementation

uses
  Math;

constructor TPhysicalSpeakerCabinet.Create(const ASpec: TSpeakerSpec;
  const ASimRate: Integer);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / Double(FSimRate);
  InitCabinetPhysics;
  Reset;
end;

procedure TPhysicalSpeakerCabinet.InitCabinetPhysics;
  procedure SetMode(const AIdx: Integer; const AFreqHz, AQ, AOn, AOff: Double);
  var
    LF, LW, LT60: Double;
  begin
    if (AIdx < 0) or (AIdx >= MaxSpeakerConeModes) then Exit;
    LF := Min(FSimRate * 0.42, Max(40.0, AFreqHz));
    LW := 2.0 * Pi * LF * FK;
    LT60 := Max(0.002, (AQ * 2.2) / Max(30.0, LF));
    FModes[AIdx].FreqHz := LF;
    FModes[AIdx].CosW := Cos(LW);
    FModes[AIdx].SinW := Sin(LW);
    FModes[AIdx].Decay := Exp(-6.907755 / (LT60 * Double(FSimRate)));
    FModes[AIdx].GainOnAxis := AOn;
    FModes[AIdx].GainOffAxis := AOff;
    FModes[AIdx].X := 0.0;
    FModes[AIdx].Y := 0.0;
  end;
var
  I: Integer;
  LFBase, LRat, LQ, LOn, LOff, LCutOn, LCutOff: Double;
begin
  { Calibrated physical driver Thiele-Small parameters }
  case FSpec.Kind of
    ckBass8x10Ampeg:
      begin
        FMms := 0.048; FRms := 3.2; FKms0 := 4800.0; FBl0 := 14.5; FRe := 8.0; FLe := 0.0014;
        LFBase := 58.0;
      end;
    ckOpen1x12Jensen:
      begin
        FMms := 0.026; FRms := 1.9; FKms0 := 5800.0; FBl0 := 11.2; FRe := 8.0; FLe := 0.00085;
        LFBase := 92.0;
      end;
    ckJazz1x12Clean:
      begin
        FMms := 0.032; FRms := 2.4; FKms0 := 6200.0; FBl0 := 12.8; FRe := 8.0; FLe := 0.00095;
        LFBase := 86.0;
      end;
    ckClosed4x12V30:
      begin
        FMms := 0.034; FRms := 2.3; FKms0 := 7200.0; FBl0 := 15.2; FRe := 8.0; FLe := 0.00105;
        LFBase := 105.0;
      end;
  else
    begin
      { Celestion G12M Greenback in closed-back 4x12 cabinet }
      FMms := 0.031; FRms := 2.1; FKms0 := 6500.0; FBl0 := 13.8; FRe := 8.0; FLe := 0.0011;
      LFBase := 98.0;
    end;
  end;

  { Build 24 physical cabinet standing-wave + axisymmetric/circumferential paper cone breakup modes }
  FModeCount := 24;
  { 1. Cabinet box fundamental & chest resonance }
  SetMode(0, LFBase * 1.15, 2.4, 0.34, 0.42);
  SetMode(1, LFBase * 1.48, 2.8, 0.28, 0.34);
  { 2. Internal cabinet standing-wave notches/peaks (280..620 Hz) }
  SetMode(2, 240.0, 2.2,  0.18,  0.22);
  SetMode(3, 385.0, 2.6, -0.14, -0.10);
  SetMode(4, 520.0, 2.5,  0.12,  0.16);
  SetMode(5, 690.0, 2.8,  0.14,  0.18);
  { 3. Mid-band voice-coil dustcap & inner-cone piston transition (850..1800 Hz) }
  SetMode(6,  920.0, 2.4,  0.18,  0.20);
  SetMode(7, 1180.0, 2.6,  0.16,  0.14);
  SetMode(8, 1450.0, 2.8, -0.12, -0.08);
  SetMode(9, 1740.0, 2.6,  0.15,  0.11);
  { 4. Paper cone radial & circumferential breakup region (2.0..4.5 kHz)
       On-axis dynamic (SM57) sees crisp upper-mid edge; off-axis ribbon (R121) is smoother! }
  for I := 10 to FModeCount - 1 do
  begin
    LRat := Double(I - 10) / Double(FModeCount - 10);
    if FSpec.Kind = ckClosed4x12V30 then
    begin
      LOn := (0.20 - 0.14 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.65);
      LOff := (0.11 - 0.09 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.55);
    end
    else if FSpec.Kind = ckBass8x10Ampeg then
    begin
      LOn := (0.09 - 0.07 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.50);
      LOff := (0.05 - 0.04 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.40);
    end
    else
    begin
      LOn := (0.16 - 0.12 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.60);
      LOff := (0.09 - 0.07 * LRat) * IfThen((I mod 2) = 0, 1.0, -0.50);
    end;
    LQ := 2.4 + 1.8 * LRat;
    SetMode(I, 1980.0 + 2450.0 * LRat, LQ, LOn, LOff);
  end;

  LCutOn := Max(1400.0, Min(FSimRate * 0.40, FSpec.CabinetCutoffHz * 1.08));
  LCutOff := Max(1100.0, Min(FSimRate * 0.40, FSpec.CabinetCutoffHz * 0.80));
  FLpOnAlpha := 1.0 - Exp(-2.0 * Pi * LCutOn * FK);
  FLpOffAlpha := 1.0 - Exp(-2.0 * Pi * LCutOff * FK);

  FMicDelayLen := Max(4, Round(FSimRate * 0.00115));
  SetLength(FMicDelayBuf, FMicDelayLen);
  FFeedLen := Max(8, Round(FSimRate * Max(0.001, Min(0.020, FSpec.AcousticFeedbackDelayMs * 0.001))));
  SetLength(FFeedBuf, FFeedLen);
end;

procedure TPhysicalSpeakerCabinet.Reset;
var
  I: Integer;
begin
  FCoilCurrent := 0.0;
  FConeDispX := 0.0;
  FConeVelV := 0.0;
  for I := 0 to FModeCount - 1 do
  begin
    FModes[I].X := 0.0;
    FModes[I].Y := 0.0;
  end;
  FLp1A := 0.0; FLp2A := 0.0;
  FLp1B := 0.0; FLp2B := 0.0;
  for I := 0 to High(FMicDelayBuf) do FMicDelayBuf[I] := 0.0;
  FMicDelayPos := 0;
  for I := 0 to High(FFeedBuf) do FFeedBuf[I] := 0.0;
  FFeedPos := 0;
  FFeedEnv := 0.0;
  FFeedLp := 0.0;
  FFeedHpIn := 0.0;
  FFeedHpOut := 0.0;
end;

procedure TPhysicalSpeakerCabinet.ProcessSample(const AAmpVoltage: Double;
  out ALeft, ARight, AAcousticFeedbackForceN: Double);
var
  LVin, LNormX, LBl, LKms, LForce, LAcc, LAccelRad, LNewX, LNewY: Double;
  LOnSum, LOffSum, LOn, LOff, LOffDel, LM, LS, LWidth, LRawFeed, LFeedScale: Double;
  I: Integer;
begin
  if (not FSpec.Enabled) or (FSpec.Kind = ckNone) then
  begin
    ALeft := AAmpVoltage;
    ARight := AAmpVoltage;
    AAcousticFeedbackForceN := 0.0;
    Exit;
  end;

  { 1. Nonlinear Thiele-Small voice-coil + piston excursion ODE (semi-implicit Euler at 96..192 kHz) }
  LVin := AAmpVoltage * 14.0; { Nominal power-amp speaker terminal voltage }
  LNormX := Max(-1.5, Min(1.5, FConeDispX / 0.0045)); { Normalized to 4.5 mm Xmax }
  LBl := FBl0 * Max(0.35, 1.0 - FSpec.MotorNonlinearity * (0.14 * LNormX + 0.34 * LNormX * LNormX));
  LKms := FKms0 * (1.0 + FSpec.MotorNonlinearity * 1.45 * LNormX * LNormX);

  { Electrical loop: Le * di/dt + Re * i + Bl(x) * v = Vin }
  FCoilCurrent := (FCoilCurrent + (FK / FLe) * (LVin - LBl * FConeVelV)) / (1.0 + (FK * FRe / FLe));
  if Abs(FCoilCurrent) < 1e-24 then FCoilCurrent := 0.0;

  { Mechanical piston: Mms * dv/dt + Rms * v + Kms(x) * x = Bl(x) * i }
  LForce := LBl * FCoilCurrent;
  LAcc := (LForce - FRms * FConeVelV - LKms * FConeDispX) / FMms;
  FConeVelV := FConeVelV + FK * LAcc;
  FConeDispX := FConeDispX + FK * FConeVelV;
  if FConeDispX > 0.012 then FConeDispX := 0.012
  else if FConeDispX < -0.012 then FConeDispX := -0.012;

  { Acoustic far-field pressure is proportional to cone acceleration! }
  LAccelRad := LAcc * 0.00068;

  { 2. Excite 24-mode paper cone breakup & closed-back cabinet modal bank }
  LOnSum := LAccelRad * (1.0 - 0.35 * FSpec.ConeBreakupMix);
  LOffSum := LAccelRad * (1.0 - 0.40 * FSpec.ConeBreakupMix);
  for I := 0 to FModeCount - 1 do
  begin
    FModes[I].X := FModes[I].X + LAccelRad * 0.14;
    LNewX := FModes[I].Decay * (FModes[I].CosW * FModes[I].X - FModes[I].SinW * FModes[I].Y);
    LNewY := FModes[I].Decay * (FModes[I].SinW * FModes[I].X + FModes[I].CosW * FModes[I].Y);
    if Abs(LNewX) < 1e-24 then LNewX := 0.0;
    if Abs(LNewY) < 1e-24 then LNewY := 0.0;
    FModes[I].X := LNewX;
    FModes[I].Y := LNewY;

    LOnSum := LOnSum + LNewY * FModes[I].GainOnAxis * FSpec.ConeBreakupMix;
    LOffSum := LOffSum + LNewY * FModes[I].GainOffAxis * FSpec.ConeBreakupMix;
  end;

  { 3. Physical cabinet acoustic beaming & air rolloff (dual-pole LPF per virtual mic) }
  FLp1A := FLp1A + FLpOnAlpha * (LOnSum - FLp1A);
  FLp2A := FLp2A + FLpOnAlpha * (FLp1A - FLp2A);
  LOn := FLp2A;

  FLp1B := FLp1B + FLpOffAlpha * (LOffSum - FLp1B);
  FLp2B := FLp2B + FLpOffAlpha * (FLp1B - FLp2B);
  LOff := FLp2B;

  { Off-axis virtual ribbon mic micro-delay for true stereo cabinet depth }
  LOffDel := FMicDelayBuf[FMicDelayPos];
  FMicDelayBuf[FMicDelayPos] := LOff;
  FMicDelayPos := (FMicDelayPos + 1) mod FMicDelayLen;

  { Blend SM57 on-axis + R121 off-axis with controlled stereo width }
  LM := LOn * FSpec.MicOnAxisMix + LOffDel * FSpec.MicOffAxisMix;
  LS := (LOn - LOffDel) * 0.5 * FSpec.MicStereoWidth;
  LWidth := 1.0 / Max(0.2, FSpec.MicOnAxisMix + FSpec.MicOffAxisMix);
  ALeft := (LM + LS) * LWidth;
  ARight := (LM - LS) * LWidth;

  { 4. Closed-loop stage SPL-to-string acoustic feedback (delayed & softly AGC-regulated
       so held notes bloom organically into harmonic sustain without runaway screech!) }
  if FSpec.AcousticFeedbackGain > 0.002 then
  begin
    LRawFeed := FFeedBuf[FFeedPos];
    FFeedBuf[FFeedPos] := LM * LWidth;
    FFeedPos := (FFeedPos + 1) mod FFeedLen;

    { Band-limit acoustic feedback to warm fundamental/body coupling band (~110..1150 Hz) }
    FFeedHpOut := 0.992 * (FFeedHpOut + LRawFeed - FFeedHpIn);
    FFeedHpIn := LRawFeed;
    FFeedLp := FFeedLp + (FLpOffAlpha * 0.42) * (FFeedHpOut - FFeedLp);

    { Self-regulating acoustic ceiling keeps feedback bloom organic & strictly sub-siren }
    FFeedEnv := FFeedEnv + 0.0018 * (Abs(FFeedLp) - FFeedEnv);
    LFeedScale := FSpec.AcousticFeedbackGain * 0.014 / (1.0 + 9.0 * FFeedEnv);
    AAcousticFeedbackForceN := Max(-0.075, Min(0.075, FFeedLp * LFeedScale));
  end
  else
    AAcousticFeedbackForceN := 0.0;
end;

end.
