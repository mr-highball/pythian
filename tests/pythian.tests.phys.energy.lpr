(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program phys_energy_checks;

{$mode delphi}
{$H+}

uses
  SysUtils, Math,
  pythian.audio,
  pythian.phys.types,
  pythian.phys.linalg,
  pythian.phys.strings.sav,
  pythian.phys.exciter.pluck;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function EstimateFundamentalHz(const ASamples: array of Double;
  const ASampleRate: Integer; const AMinHz, AMaxHz: Double): Double;
var
  LMinLag, LMaxLag, LLag, LBestLag, I, LStart, LLen: Integer;
  LSum, LBestCorr, LPrev, LNext, LDelta, LAlpha, LLp: Double;
  LFilt: array of Double;
begin
  { Gentle 1-pole LPF at 2.5*AMaxHz isolates fundamental + low partials cleanly
    even when crisp metallic strings carry strong 2..8 kHz upper harmonics. }
  SetLength(LFilt, Length(ASamples));
  LAlpha := 1.0 - Exp(-2.0 * Pi * (AMaxHz * 2.5) / ToFloat64(ASampleRate));
  LLp := 0.0;
  for I := 0 to High(ASamples) do
  begin
    LLp := LLp + LAlpha * (ASamples[I] - LLp);
    LFilt[I] := LLp;
  end;
  LStart := Length(LFilt) div 4;
  LLen := Length(LFilt) div 2;
  LMinLag := Max(8, Trunc(ASampleRate / AMaxHz));
  LMaxLag := Min(LLen - 4, Ceil(ASampleRate / AMinHz));
  LBestLag := LMinLag;
  LBestCorr := -1e30;
  for LLag := LMinLag to LMaxLag do
  begin
    LSum := 0.0;
    for I := LStart to LStart + LLen - LLag - 1 do
      LSum := LSum + LFilt[I] * LFilt[I + LLag];
    if LSum > LBestCorr then
    begin
      LBestCorr := LSum;
      LBestLag := LLag;
    end;
  end;
  { Parabolic interpolation around peak autocorrelation lag }
  LPrev := 0.0; LNext := 0.0;
  if (LBestLag > LMinLag) and (LBestLag < LMaxLag) then
  begin
    for I := LStart to LStart + LLen - LBestLag - 2 do
    begin
      LPrev := LPrev + LFilt[I] * LFilt[I + LBestLag - 1];
      LNext := LNext + LFilt[I] * LFilt[I + LBestLag + 1];
    end;
    LDelta := 0.5 * (LPrev - LNext) / Max(1e-18, LPrev - 2.0 * LBestCorr + LNext);
    if Abs(LDelta) > 0.6 then LDelta := 0.0;
  end
  else
    LDelta := 0.0;
  Result := ASampleRate / (ToFloat64(LBestLag) + LDelta);
end;

procedure TestLinearAlgebra;
var
  LM: TPhysDoubleMatrix;
  LEvals: TPhysDoubleArray;
  LEvecs: TPhysDoubleMatrix;
  LMass: TPhysDoubleArray;
begin
  SetLength(LM, 3, 3);
  LM[0][0] := 2.0; LM[0][1] := -1.0; LM[0][2] := 0.0;
  LM[1][0] := -1.0; LM[1][1] := 2.0; LM[1][2] := -1.0;
  LM[2][0] := 0.0; LM[2][1] := -1.0; LM[2][2] := 2.0;
  DenseSymmetricEigen(LM, 3, LEvals, LEvecs);
  Check(Abs(LEvals[0] - (2.0 - Sqrt(2.0))) < 1e-10, 'Jacobi smallest eigenvalue');
  Check(Abs(LEvals[1] - 2.0) < 1e-10, 'Jacobi middle eigenvalue');
  Check(Abs(LEvals[2] - (2.0 + Sqrt(2.0))) < 1e-10, 'Jacobi largest eigenvalue');

  SetLength(LMass, 3);
  LMass[0] := 2.0; LMass[1] := 2.0; LMass[2] := 2.0;
  GeneralizedDiagMassEigen(LM, LMass, 3, LEvals, LEvecs);
  Check(Abs(LEvals[1] - 1.0) < 1e-10, 'Generalized diagonal-mass eigenvalue');
end;

procedure TestPassivityAndPitch;
const
  CSimRate = 96000;
var
  LProf: TPhysicalRigProfile;
  LStr: TSavPhysicalString;
  LExc: TPluckExciter;
  LBuf: array of Double;
  I: Integer;
  LFu, LFv, LE0, LE1, LE2, LMaxFret, LHz, LCentsErr, LExpectedHz: Double;
begin
  LProf := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtStudio);
  LStr := TSavPhysicalString.Create(LProf.Strings[0], LProf.Fretboard, CSimRate, 60, 42);
  LExc := TPluckExciter.Create(CSimRate, 77);
  try
    { 1. Open E2 pluck: pitch accuracy + passive energy decay }
    LExc.Trigger(saPickDown, 0.22, 0.72, 0.35, LProf.Strings[0].TensionN);
    SetLength(LBuf, 48000); { 0.5 sec at 96 kHz }
    LE0 := 0.0;
    for I := 0 to High(LBuf) do
    begin
      LExc.Step(LStr);
      LStr.Step(0.0, 0.0, LFu, LFv);
      LBuf[I] := LFu + 0.5 * LFv;
      if I = 1200 then LE0 := LStr.ComputeEnergyJ;
    end;
    LE1 := LStr.ComputeEnergyJ;
    Check((not IsNan(LE0)) and (LE0 > 1e-7), 'Open pluck injects positive physical energy');
    Check((not IsNan(LE1)) and (LE1 > 0.0) and (LE1 < LE0), 'Unforced SAV string strictly dissipates energy');

    LExpectedHz := MidiNoteToHz(40); { E2 = 82.4069 Hz }
    LHz := EstimateFundamentalHz(LBuf, CSimRate, 65.0, 110.0);
    LCentsErr := Abs(1200.0 * Log2(LHz / LExpectedHz));
    WriteLn(Format('Open E2: measured=%.3f Hz expected=%.3f Hz err=%.2f cents E0=%.3e E1=%.3e',
      [LHz, LExpectedHz, LCentsErr, LE0, LE1]));
    Check(LCentsErr < 8.0, Format('Open E2 pitch within 8 cents (got %.2f)', [LCentsErr]));

    { 2. Continuous Woodbury sub-grid stopping at Fret 5 (A2 = 110.0 Hz) }
    LStr.Reset;
    LExc.Reset;
    LStr.SetLeftHandState(5.0, 1.0, 0.0, 0.0, 0.0, 0.0);
    LExc.Trigger(saPickDown, 0.78, 0.65, 0.32, LProf.Strings[0].TensionN);
    for I := 0 to High(LBuf) do
    begin
      LExc.Step(LStr);
      LStr.Step(0.0, 0.0, LFu, LFv);
      LBuf[I] := LFu + 0.5 * LFv;
    end;
    LExpectedHz := MidiNoteToHz(45); { A2 = 110.00 Hz }
    LHz := EstimateFundamentalHz(LBuf, CSimRate, 90.0, 135.0);
    LCentsErr := Abs(1200.0 * Log2(LHz / LExpectedHz));
    WriteLn(Format('Fret 5 A2: measured=%.3f Hz expected=%.3f Hz err=%.2f cents',
      [LHz, LExpectedHz, LCentsErr]));
    Check(LCentsErr < 18.0, Format('Fret 5 A2 continuous stop pitch within tolerance (got %.2f)', [LCentsErr]));

    { 3. Physical string bend (+2 semitones on Fret 5 -> B2 = 123.47 Hz!) }
    LStr.Reset;
    LExc.Reset;
    LStr.SetLeftHandState(5.0, 1.0, 2.0, 0.0, 0.0, 0.0);
    LExc.Trigger(saPickDown, 0.78, 0.62, 0.32, LProf.Strings[0].TensionN);
    for I := 0 to High(LBuf) do
    begin
      LExc.Step(LStr);
      LStr.Step(0.0, 0.0, LFu, LFv);
      LBuf[I] := LFu + 0.5 * LFv;
    end;
    LHz := EstimateFundamentalHz(LBuf, CSimRate, 105.0, 145.0);
    WriteLn(Format('Fret 5 +2st bend B2: measured=%.3f Hz expected=%.3f Hz',
      [LHz, MidiNoteToHz(47)]));
    Check(LHz > 117.0, 'Physical tension bend raises pitch smoothly');

    { 4. Violent thumb-slap into steel frets: triggers unilateral fret collision & stays passive }
    LStr.Reset;
    LExc.Reset;
    LStr.SetLeftHandState(0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    LExc.Trigger(saThumbSlap, 0.65, 1.0, 0.1, LProf.Strings[0].TensionN);
    LMaxFret := 0.0;
    LE1 := 0.0;
    for I := 0 to 47999 do
    begin
      LExc.Step(LStr);
      LStr.Step(0.0, 0.0, LFu, LFv);
      if LStr.LastMaxFretForce > LMaxFret then
        LMaxFret := LStr.LastMaxFretForce;
      if I = 2400 then LE1 := LStr.ComputeEnergyJ;
    end;
    LE2 := LStr.ComputeEnergyJ;
    WriteLn(Format('Thumb slap max fret force=%.3f N E_after=%.3e E_end=%.3e',
      [LMaxFret, LE1, LE2]));
    Check(LMaxFret > 0.0, 'Thumb slap physically collides with unilateral steel frets');
    Check((not IsNan(LE2)) and (LE2 < LE1) and (LE2 > 0.0), 'Unilateral fret collision remains strictly passive');
  finally
    LExc.Free;
    LStr.Free;
  end;
end;

procedure TestStringHistory;
var
  LProfile: TPhysicalRigProfile;
  LString, LReference: TSavPhysicalString;
  LFu, LFv, LRefU, LRefV, LTheta, LOmega, LThetaRef, LOmegaRef: Double;
  I: Integer;
begin
  LProfile := DefaultPhysicalRigProfile(pikUprightBass, pqtStudio);
  LProfile.Strings[0].EnableTorsion := True;
  LString := TSavPhysicalString.Create(LProfile.Strings[0], LProfile.Fretboard, 96000, 72);
  LReference := TSavPhysicalString.Create(LProfile.Strings[0], LProfile.Fretboard, 96000, 72);
  try
    { A sleeping string accepts bridge motion below its wake threshold.
      Both ways of waking must retain that last position in the stencil. }
    LString.Step(5e-14, -4e-14, LFu, LFv);
    LReference.Step(5e-14, -4e-14, LRefU, LRefV);
    Check(LString.IsQuiescent and LReference.IsQuiescent, 'Small bridge motion woke a string');
    LString.AddForceAtRatio(0.5, 0.01, 0.01);
    LString.ClearForces;
    Check(not LString.IsQuiescent, 'Applied force failed to wake the string');
    LString.Step(2e-12, 3e-12, LFu, LFv);
    LReference.Step(2e-12, 3e-12, LRefU, LRefV);
    Check((LFu = LRefU) and (LFv = LRefV), 'Wake paths disagree on previous bridge position');
    LReference.Reset;
    LReference.Step(2e-12, 3e-12, LRefU, LRefV);
    Check((LFu <> LRefU) and (LFv <> LRefV), 'Lost bridge motion during sleep');
    LString.Reset;
    LReference.Reset;
    LString.AddForceAtRatio(0.4, 0.15, 0.12);
    for I := 0 to 255 do LString.Step(1e-7, -2e-7, LFu, LFv);
    LString.SampleTorsionAtRatio(0.5, LTheta, LOmega);
    Check((LTheta = 0) and (LOmega = 0), 'Transverse force excited twist');
    LString.AddForceAtRatio(0.5, 0, 0, 1e-7);
    LReference.AddForceAtRatio(0.5, 0, 0, 1e-7);
    for I := 0 to 31 do
    begin
      LString.Step(0, 0, LFu, LFv);
      LReference.Step(0, 0, LRefU, LRefV);
      LString.SampleTorsionAtRatio(0.5, LTheta, LOmega);
      LReference.SampleTorsionAtRatio(0.5, LThetaRef, LOmegaRef);
      Check((LTheta = LThetaRef) and (LOmega = LOmegaRef), 'Late torque changed the twist response');
      if I = 0 then Check(LTheta <> 0, 'Late torque did not wake twist');
    end;
    LString.Reset;
    LReference.Reset;
    LString.SampleTorsionAtRatio(0.5, LTheta, LOmega);
    Check((LTheta = 0) and (LOmega = 0), 'Reset retained twist');
    LString.AddForceAtRatio(0.5, 0.05, 0.075);
    LReference.AddForceAtRatio(0.5, 0.05, 0.075);
    for I := 0 to 255 do
    begin
      if I = 90 then
      begin
        LString.RetuneOpenMidi(38);
        LReference.RetuneOpenMidi(38);
      end;
      LString.Step(1e-8 * Sin(I), 0, LFu, LFv);
      LReference.Step(1e-8 * Sin(I), 0, LRefU, LRefV);
      Check((LFu = LRefU) and (LFv = LRefV), 'Reset retained spatial history');
    end;
  finally
    LReference.Free;
    LString.Free;
  end;
end;

begin
  TestStringHistory;
  TestLinearAlgebra;
  TestPassivityAndPitch;
  WriteLn(Format('PASS phys_energy_checks (%d checks)', [GChecks]));
end.
