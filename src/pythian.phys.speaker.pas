(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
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
    CosW, SinW, Decay, InputScale: Double;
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

    { Physical radiation cabinet rolloff + box low-cut HPF }
    FLp1A, FLp2A, FLp3A, FLp1B, FLp2B, FLp3B: Double;
    FLpOnAlpha, FLpOffAlpha: Double;
    FCabHpAlpha, FCabHpIn, FCabHpOut: Double;

    { Dual-mic delay, studio room early reflections & stage SPL feedback }
    FMicOnDelayBuf, FMicOffDelayBuf: array of Double;
    FMicDelayPos: Integer;
    FMicDelayLen: Integer;
    FRoomBuf: array of Double;
    FRoomPos: Integer;
    FRoomLen: Integer;
    FRoomTap1, FRoomTap2, FRoomTap3: Integer;

    FFeedBuf: array of Double;
    FFeedPos: Integer;
    FFeedLen: Integer;
    FFeedEnv: Double;
    FFeedLp, FFeedLpAlpha: Double;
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
  pythian.audio,
  Math;

constructor TPhysicalSpeakerCabinet.Create(const ASpec: TSpeakerSpec;
  const ASimRate: Integer);
begin
  inherited Create;
  FSpec := ASpec;
  FSimRate := Max(24000, ASimRate);
  FK := 1.0 / ToFloat64(FSimRate);
  InitCabinetPhysics;
  Reset;
end;

procedure TPhysicalSpeakerCabinet.InitCabinetPhysics;
  function RadiationAlpha(const ACutoffHz: Double): Double;
  var
    LRatio: Double;
  begin
    { Three identical digital poles together pass half power at the axis
      cutoff. Each pole must therefore pass 2^(-1/3) of the input power.
      Solve alpha^2 / (1 - alpha) for that response at the simulation rate. }
    LRatio := 4.0 * Sqr(Sin(Pi * ACutoffHz * FK)) / (Power(2.0, 1.0 / 3.0) - 1.0);
    Result := 0.5 * (Sqrt(LRatio * (LRatio + 4.0)) - LRatio);
  end;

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
    FModes[AIdx].Decay := Exp(-6.907755 / (LT60 * ToFloat64(FSimRate)));
    { Exact sample-rate & frequency-invariant peak normalization: gain at resonance = 1.0! }
    FModes[AIdx].InputScale := 1.0 - FModes[AIdx].Decay;
    FModes[AIdx].GainOnAxis := AOn;
    FModes[AIdx].GainOffAxis := AOff;
    FModes[AIdx].X := 0.0;
    FModes[AIdx].Y := 0.0;
  end;
var
  I: Integer;
  LFBase, LRat, LQ, LOn, LOff, LCutOn, LCutOff, LHpHz: Double;
begin
  { Calibrated physical driver Thiele-Small parameters with realistic pole-piece
    eddy-current semi-inductance (FLe) so 1.5..4.5 kHz guitar presence stays alive! }
  case FSpec.Kind of
    ckBass8x10Ampeg:
      begin
        FMms := 0.044; FRms := 5.8; FKms0 := 4800.0; FBl0 := 14.5; FRe := 8.0; FLe := 0.00038;
        LFBase := 58.0; LHpHz := 38.0;
      end;
    ckOpen1x12Jensen:
      begin
        FMms := 0.025; FRms := 3.8; FKms0 := 6200.0; FBl0 := 11.4; FRe := 8.0; FLe := 0.00024;
        LFBase := 92.0; LHpHz := 78.0;
      end;
    ckJazz1x12Clean:
      begin
        FMms := 0.030; FRms := 4.4; FKms0 := 6400.0; FBl0 := 12.6; FRe := 8.0; FLe := 0.00028;
        LFBase := 86.0; LHpHz := 68.0;
      end;
    ckClosed4x12V30:
      begin
        FMms := 0.031; FRms := 4.6; FKms0 := 7600.0; FBl0 := 15.0; FRe := 8.0; FLe := 0.00025;
        LFBase := 104.0; LHpHz := 82.0;
      end;
  else
    begin
      { Celestion G12M Greenback in closed-back 4x12 cabinet }
      FMms := 0.029; FRms := 4.4; FKms0 := 6800.0; FBl0 := 13.8; FRe := 8.0; FLe := 0.00026;
      LFBase := 98.0; LHpHz := 76.0;
    end;
  end;

  { Build 24 physically normalized cabinet standing-wave + paper cone breakup modes }
  FModeCount := 24;
  { 1. Closed-back box fundamental chest warmth & low-mid wood body (80..550 Hz) }
  SetMode(0, LFBase * 1.06, 1.5,  0.44,  0.50);
  SetMode(1, LFBase * 1.50, 1.6,  0.34,  0.40);
  { 2. Lower-mid woody cabinet body (220..680 Hz) }
  SetMode(2, 235.0, 1.5,  0.24,  0.28);
  SetMode(3, 365.0, 1.7,  0.10,  0.12);
  SetMode(4, 510.0, 1.7,  0.18,  0.20);
  SetMode(5, 680.0, 1.8,  0.16,  0.16);
  { 3. Balanced guitar/bass midrange growl & voice-coil transition (880..1850 Hz) }
  if FSpec.Kind = ckBass8x10Ampeg then
  begin
    SetMode(6,  920.0, 1.9,  0.16,  0.12);
    SetMode(7, 1280.0, 2.0,  0.18,  0.12);
    SetMode(8, 1620.0, 2.1,  0.14,  0.09);
    SetMode(9, 2100.0, 2.2,  0.12,  0.07);
  end
  else
  begin
    SetMode(6,  940.0, 1.9,  0.16,  0.12);
    SetMode(7, 1260.0, 2.0,  0.18,  0.13);
    SetMode(8, 1580.0, 2.1,  0.14,  0.10);
    SetMode(9, 1920.0, 2.2,  0.16,  0.10);
  end;
  { 4. Paper cone radial & circumferential breakup plateau (2.1..4.2 kHz)
       Controlled Celestion presence bite — woody and smooth, never ice-pick kazoo! }
  for I := 10 to FModeCount - 1 do
  begin
    LRat := ToFloat64(I - 10) / ToFloat64(FModeCount - 10);
    if FSpec.Kind = ckClosed4x12V30 then
    begin
      LOn := (0.24 - 0.16 * LRat) * IfThen((I mod 3) = 2, -0.35, 1.0);
      LOff := (0.11 - 0.08 * LRat) * IfThen((I mod 3) = 2, -0.30, 1.0);
    end
    else if FSpec.Kind = ckBass8x10Ampeg then
    begin
      LOn := (0.14 - 0.11 * LRat) * IfThen((I mod 3) = 2, -0.30, 1.0);
      LOff := (0.07 - 0.05 * LRat) * IfThen((I mod 3) = 2, -0.25, 1.0);
    end
    else
    begin
      { Warm vintage Celestion G12M Greenback upper-mid edge }
      LOn := (0.18 - 0.12 * LRat) * IfThen((I mod 3) = 2, -0.32, 1.0);
      LOff := (0.09 - 0.06 * LRat) * IfThen((I mod 3) = 2, -0.28, 1.0);
    end;
    LQ := 2.0 + 1.2 * LRat;
    SetMode(I, 2120.0 + 2100.0 * LRat, LQ, LOn, LOff);
  end;

  { Steep 3-pole cabinet radiation beaming rolloff: warm vintage 4x12 top-end }
  LCutOn := Max(2100.0, Min(FSimRate * 0.40, FSpec.CabinetCutoffHz * 1.12));
  LCutOff := Max(1600.0, Min(FSimRate * 0.40, FSpec.CabinetCutoffHz * 0.82));
  FLpOnAlpha := RadiationAlpha(LCutOn);
  FLpOffAlpha := RadiationAlpha(LCutOff);
  { The acoustic return keeps its own single-pole bandwidth. }
  FFeedLpAlpha := 0.42 * (1.0 - Exp(-2.0 * Pi * LCutOff * FK));
  FCabHpAlpha := Exp(-2.0 * Pi * LHpHz * FK);

  FMicDelayLen := Max(4, Round(FSimRate * 0.00085));
  SetLength(FMicOnDelayBuf, FMicDelayLen);
  SetLength(FMicOffDelayBuf, FMicDelayLen);
  FRoomLen := Max(32, Round(FSimRate * 0.015));
  SetLength(FRoomBuf, FRoomLen);
  FRoomTap1 := Max(4, Round(FSimRate * 0.0043));
  FRoomTap2 := Max(8, Round(FSimRate * 0.0079));
  FRoomTap3 := Max(12, Round(FSimRate * 0.0126));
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
  FLp1A := 0.0; FLp2A := 0.0; FLp3A := 0.0;
  FLp1B := 0.0; FLp2B := 0.0; FLp3B := 0.0;
  FCabHpIn := 0.0; FCabHpOut := 0.0;
  for I := 0 to FMicDelayLen - 1 do
  begin
    FMicOnDelayBuf[I] := 0.0;
    FMicOffDelayBuf[I] := 0.0;
  end;
  FMicDelayPos := 0;
  for I := 0 to High(FRoomBuf) do FRoomBuf[I] := 0.0;
  FRoomPos := 0;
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
  LOnSum, LOffSum, LOn, LOff, LOnDel, LOffDel, LM, LS, LWidth: Double;
  LRawFeed, LFeedScale, LReturn: Double;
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

  { Acoustic far-field pressure is proportional to cone acceleration + cabinet sub-cut HPF!
    Calibrated headroom (~0.35..0.65 peak) ensures ZERO post-cabinet clipping fizz! }
  LAccelRad := LAcc * 0.00058;
  FCabHpOut := FCabHpAlpha * (FCabHpOut + LAccelRad - FCabHpIn);
  FCabHpIn := LAccelRad;
  if Abs(FCabHpOut) < 1e-24 then FCabHpOut := 0.0;
  LAccelRad := FCabHpOut;

  { 2. Excite 24-mode normalized paper cone breakup & closed-back cabinet modal bank
       (each resonator uses exact InputScale = 1 - Decay so gain is sample-rate & freq invariant!) }
  LOnSum := LAccelRad * 0.85;
  LOffSum := LAccelRad * 0.82;
  for I := 0 to FModeCount - 1 do
    with FModes[I] do
    begin
      X := X + LAccelRad * InputScale;
      LNewX := Decay * (CosW * X - SinW * Y);
      LNewY := Decay * (SinW * X + CosW * Y);
      if Abs(LNewX) < 1e-24 then LNewX := 0.0;
      if Abs(LNewY) < 1e-24 then LNewY := 0.0;
      X := LNewX;
      Y := LNewY;

      LOnSum := LOnSum + LNewX * GainOnAxis * FSpec.ConeBreakupMix;
      LOffSum := LOffSum + LNewX * GainOffAxis * FSpec.ConeBreakupMix;
    end;

  { 3. Three-pole radiation rolloff for each microphone axis. }
  FLp1A := FLp1A + FLpOnAlpha * (LOnSum - FLp1A);
  FLp2A := FLp2A + FLpOnAlpha * (FLp1A - FLp2A);
  FLp3A := FLp3A + FLpOnAlpha * (FLp2A - FLp3A);
  LOn := FLp3A;

  FLp1B := FLp1B + FLpOffAlpha * (LOffSum - FLp1B);
  FLp2B := FLp2B + FLpOffAlpha * (FLp1B - FLp2B);
  FLp3B := FLp3B + FLpOffAlpha * (FLp2B - FLp3B);
  LOff := FLp3B;

  { Read both axes at the same delay for stereo decorrelation. }
  LOnDel := FMicOnDelayBuf[FMicDelayPos];
  FMicOnDelayBuf[FMicDelayPos] := LOn;
  LOffDel := FMicOffDelayBuf[FMicDelayPos];
  FMicOffDelayBuf[FMicDelayPos] := LOff;
  FMicDelayPos := (FMicDelayPos + 1) mod FMicDelayLen;

  { Align the two direct mics in the centre. Their decorrelation delay
    belongs to the stereo difference only. Limit that difference to the
    quieter mic so a muted mic cannot leak into either channel. }
  LWidth := 1.0 / Max(0.2, FSpec.MicOnAxisMix + FSpec.MicOffAxisMix);
  LM := (LOn * FSpec.MicOnAxisMix + LOff * FSpec.MicOffAxisMix) * LWidth;
  LS := (LOnDel - LOffDel) * Min(FSpec.MicOnAxisMix, FSpec.MicOffAxisMix) *
    FSpec.MicStereoWidth * LWidth;
  { Retain the existing acoustic path to the string independently of
    time alignment in the monitoring mix. }
  LReturn := (LOn * FSpec.MicOnAxisMix + LOffDel * FSpec.MicOffAxisMix) * LWidth;

  FRoomBuf[FRoomPos] := LM;
  LOn := FRoomBuf[(FRoomPos + FRoomLen - FRoomTap1) mod FRoomLen] * 0.11 -
         FRoomBuf[(FRoomPos + FRoomLen - FRoomTap3) mod FRoomLen] * 0.06;
  LOff := FRoomBuf[(FRoomPos + FRoomLen - FRoomTap2) mod FRoomLen] * 0.10 +
          FRoomBuf[(FRoomPos + FRoomLen - FRoomTap3) mod FRoomLen] * 0.05;
  FRoomPos := (FRoomPos + 1) mod FRoomLen;

  ALeft := (LM + LS) + LOn;
  ARight := (LM - LS) + LOff;

  { 4. Closed-loop stage SPL-to-string acoustic feedback (delayed & softly AGC-regulated
       so held notes bloom organically into harmonic sustain without runaway screech!) }
  if FSpec.AcousticFeedbackGain > 0.002 then
  begin
    LRawFeed := FFeedBuf[FFeedPos];
    FFeedBuf[FFeedPos] := LReturn;
    FFeedPos := (FFeedPos + 1) mod FFeedLen;

    { Band-limit acoustic feedback to warm fundamental/body coupling band (~110..1150 Hz) }
    FFeedHpOut := 0.992 * (FFeedHpOut + LRawFeed - FFeedHpIn);
    FFeedHpIn := LRawFeed;
    FFeedLp := FFeedLp + FFeedLpAlpha * (FFeedHpOut - FFeedLp);

    { Self-regulating acoustic ceiling keeps feedback bloom organic with zero comb-wobble }
    FFeedEnv := FFeedEnv + 0.0020 * (Abs(FFeedLp) - FFeedEnv);
    LFeedScale := FSpec.AcousticFeedbackGain * 0.006 / (1.0 + 10.0 * FFeedEnv);
    AAcousticFeedbackForceN := Max(-0.040, Min(0.040, FFeedLp * LFeedScale));
  end
  else
    AAcousticFeedbackForceN := 0.0;
end;

end.
