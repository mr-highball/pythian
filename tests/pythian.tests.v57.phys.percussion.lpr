(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.v57.phys.percussion;

{$mode delphi}
{$H+}

uses
  SysUtils, Math,
  {$IFNDEF PAS2JS}
  fpjson,
  pythian.tools.studio.tone,
  pythian.tools.studio.metrics,
  pythian.tools.studio.mcp.schema,
  {$ENDIF}
  pythian.audio,
  pythian.chord,
  pythian.bus,
  pythian.mix.recipe,
  pythian.effects.catalog,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.drum.types,
  pythian.phys.drum.score,
  pythian.phys.performer.percussion,
  pythian.phys.drum.membrane,
  pythian.phys.drum.cymbal,
  pythian.phys.drum.analog,
  pythian.phys.drum.room,
  pythian.phys.drum.render;

var
  GPassCount: Integer = 0;
  GFailCount: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassCount)
  else
  begin
    Inc(GFailCount);
    WriteLn('FAIL: ', AMsg);
  end;
end;

function MeasureZeroCrossHz(const ASamples: array of Double; const AStart, ALen, ARate: Integer): Double;
var
  I, LCross: Integer;
begin
  LCross := 0;
  for I := AStart + 1 to Min(High(ASamples), AStart + ALen - 1) do
    if ((ASamples[I - 1] <= 0.0) and (ASamples[I] > 0.0)) or
       ((ASamples[I - 1] >= 0.0) and (ASamples[I] < 0.0)) then
      Inc(LCross);
  if ALen <= 1 then Exit(0.0);
  Result := (LCross * 0.5) * (ToFloat64(ARate) / ToFloat64(ALen));
end;

function MeasureRms(const ASamples: array of Double; const AStart, ALen: Integer): Double;
var
  I, LEnd, LN: Integer;
  LSum: Double;
begin
  LSum := 0.0;
  LEnd := Min(High(ASamples), AStart + ALen - 1);
  LN := Max(1, LEnd - AStart + 1);
  for I := AStart to LEnd do
    LSum := LSum + ASamples[I] * ASamples[I];
  Result := Sqrt(LSum / LN);
end;

procedure TestBiomechanicalKinematics;
var
  LRig, L808Rig: TPhysicalDrumRig;
  LHits: TPhysicalDrumHitInputs;
  LEvents, LEvents2, L808Ev: TDrumStrikeEvents;
  I: Integer;
  LRawSpread, LEffSpread, LMinEff, LMaxEff, LDiff: Double;
  LFoundChoke: Boolean;
begin
  LRig := DefaultPhysicalDrumRig;
  LRig.Performer.HumanFeel01 := 0.80;
  LRig.Performer.RapidCoupling01 := 0.72;
  LRig.Performer.WiggleAmount01 := 0.07;
  LRig.Performer.HandAsymmetry01 := 0.12;

  { Test 1A: Spaced heavy accent -> immediate rebound shadow tap }
  SetLength(LHits, 3);
  { Hit 0: initial reference hit at t=0.0s }
  LHits[0] := Default(TPhysicalDrumHitInput);
  LHits[0].Frame := 0; LHits[0].Piece := pkSnare; LHits[0].Velocity := 96;
  LHits[0].Kit := pcRichStudio; LHits[0].StepInBar := 0; LHits[0].Seed := 101;
  { Hit 1: wide-spaced big accent at t=0.60s (dt = 0.60s >= 0.34s!) }
  LHits[1] := Default(TPhysicalDrumHitInput);
  LHits[1].Frame := 28800; LHits[1].Piece := pkSnare; LHits[1].Velocity := 112;
  LHits[1].Kit := pcRichStudio; LHits[1].StepInBar := 4; LHits[1].Seed := 202;
  { Hit 2: close trailing non-accent tap at t=0.68s (dt = 0.08s after heavy hit!) }
  LHits[2] := Default(TPhysicalDrumHitInput);
  LHits[2].Frame := 32640; LHits[2].Piece := pkSnare; LHits[2].Velocity := 88;
  LHits[2].Kit := pcRichStudio; LHits[2].StepInBar := 5; LHits[2].Seed := 303;

  LEvents := PlanBiomechanicalPercussion(LHits, LRig, 48000, 96000, 5701);
  AssertTrue(Length(LEvents) = 3, 'Kinematics emits exact event count for 3 hits');
  AssertTrue(LEvents[1].EffectiveVelocity01 > LEvents[1].RawVelocity01,
    'Spaced accent receives physical stick-lift wind-up boost (' +
    FormatFloat('0.000', LEvents[1].EffectiveVelocity01) + ' > ' +
    FormatFloat('0.000', LEvents[1].RawVelocity01) + ')');
  AssertTrue(LEvents[2].EffectiveVelocity01 < LEvents[2].RawVelocity01,
    'Immediate post-impact trailing tap drops into physical rebound shadow (' +
    FormatFloat('0.000', LEvents[2].EffectiveVelocity01) + ' < ' +
    FormatFloat('0.000', LEvents[2].RawVelocity01) + ')');
  AssertTrue(LEvents[1].EffectiveVelocity01 - LEvents[2].EffectiveVelocity01 > 0.20,
    'Spaced accent vs rebound shadow produces crisp natural dynamic contrast');

  { Test 1B: Rapid 16th-note run -> velocity equalization + alternating hands + deterministic wiggle }
  SetLength(LHits, 8);
  for I := 0 to 7 do
  begin
    LHits[I] := Default(TPhysicalDrumHitInput);
    LHits[I].Frame := Int64(I) * 5280; { 110 ms apart -> rapid run }
    LHits[I].Piece := pkSnare;
    { Raw jagged velocities alternating 64 / 106 inside run, with big final crescendo accent 122 }
    if I = 7 then LHits[I].Velocity := 122
    else if (I mod 2) = 0 then LHits[I].Velocity := 104
    else LHits[I].Velocity := 66;
    LHits[I].Kit := pcRichStudio;
    LHits[I].StepInBar := 8 + I;
    LHits[I].IsFillBar := True;
    LHits[I].Seed := Cardinal(500 + I * 37);
  end;
  LEvents := PlanBiomechanicalPercussion(LHits, LRig, 48000, 96000, 5702);
  LEvents2 := PlanBiomechanicalPercussion(LHits, LRig, 48000, 96000, 5702);

  { Check deterministic exact replay }
  LDiff := 0.0;
  for I := 0 to High(LEvents) do
    LDiff := LDiff + Abs(LEvents[I].EffectiveVelocity01 - LEvents2[I].EffectiveVelocity01) +
      Abs(LEvents[I].Frame - LEvents2[I].Frame);
  AssertTrue(LDiff < 1E-12, 'Biomechanical kinematics planner is 100% deterministic for same seed');

  LEvents2 := PlanBiomechanicalPercussion(LHits, LRig, 48000, 96000, 5702, LHits[0].Frame);
  AssertTrue(LEvents2[0].Frame >= LHits[0].Frame, 'Timing cannot advance a strike across a locked entrance');

  { Check alternating L/R hands during rapid snare run }
  AssertTrue((LEvents[1].HandIndex <> LEvents[2].HandIndex) and
    (LEvents[2].HandIndex <> LEvents[3].HandIndex),
    'Rapid snare run alternates Right/Left hands biomechanically');

  { Check rapid-run body (hits 2..6) has tighter dynamic spread than raw jagged input (104-66)/127 = 0.299 }
  LRawSpread := (104.0 - 66.0) / 127.0;
  LMinEff := 1.0; LMaxEff := 0.0;
  for I := 2 to 6 do
  begin
    if LEvents[I].EffectiveVelocity01 < LMinEff then LMinEff := LEvents[I].EffectiveVelocity01;
    if LEvents[I].EffectiveVelocity01 > LMaxEff then LMaxEff := LEvents[I].EffectiveVelocity01;
  end;
  LEffSpread := LMaxEff - LMinEff;
  AssertTrue(LEffSpread < LRawSpread,
    'Rapid-run rebound coupling equalizes neighbor velocity spread (' +
    FormatFloat('0.000', LEffSpread) + ' < ' + FormatFloat('0.000', LRawSpread) + ')');
  AssertTrue(LEffSpread > 0.005,
    'Rapid-run retains subtle organic L/R + wiggle variation instead of robotic flatline');
  AssertTrue(LEvents[7].EffectiveVelocity01 > LMaxEff,
    'Intentional fill crescendo accent punches cleanly above rapid-run body');

  { Test 1C: Analog 808 tight low-feel variance vs acoustic kit }
  L808Rig := DerivePhysicalDrumRigFromAcoustic(DefaultAcousticProfile, pcAnalog808);
  L808Ev := PlanBiomechanicalPercussion(LHits, L808Rig, 48000, 96000, 5702);
  AssertTrue(L808Rig.Performer.HumanFeel01 <= 0.20, 'Analog 808 auto profile keeps tight drum-machine feel <= 20%');
  AssertTrue(Abs(L808Ev[3].Frame - LHits[3].Frame) <= 60, 'Analog 808 micro-timing stays razor-tight');

  { Test 1D: Open hi-hat followed by closed hi-hat sets physical choke flag }
  SetLength(LHits, 2);
  LHits[0] := Default(TPhysicalDrumHitInput);
  LHits[0].Frame := 4800; LHits[0].Piece := pkOpenHat; LHits[0].Velocity := 108; LHits[0].Kit := pcRichStudio;
  LHits[1] := Default(TPhysicalDrumHitInput);
  LHits[1].Frame := 14400; LHits[1].Piece := pkClosedHat; LHits[1].Velocity := 96; LHits[1].Kit := pcRichStudio;
  LEvents := PlanBiomechanicalPercussion(LHits, LRig, 48000, 48000, 5703);
  LFoundChoke := (Length(LEvents) = 2) and LEvents[1].IsChoke;
  AssertTrue(LFoundChoke, 'Closed hi-hat immediately following ringing open hi-hat triggers physical IsChoke');
end;

procedure TestCoupledMembranePhysics;
const
  CRate = 48000;
  CLen = 24000;
var
  LRig: TPhysicalDrumRig;
  LKick, LSnareCenter, LSnareEdge, LSnareBleed, LSnareNoBleed: TPhysicalMembraneDrum;
  LEv: TDrumStrikeEvent;
  LBuf, LBuf2, LBleedBuf, LNoBleedBuf: array of Double;
  I: Integer;
  LOh, LPeak, LMaxJump, LEarlyHz, LLateHz, LCenterHz, LEdgeHz: Double;
  LBleedRms, LNoBleedRms: Double;
begin
  LRig := DefaultPhysicalDrumRig;
  LRig.KickPunch01 := 0.85;
  LRig.SnareBleed01 := 0.25;

  { 2A: Kick tension pitch drop + zero clipping at max velocity }
  LKick := TPhysicalMembraneDrum.Create(pkKick, CRate, pqtStudio, LRig, pcLiveRock, 5710);
  try
    LEv := Default(TDrumStrikeEvent);
    LEv.Piece := pkKick; LEv.Kit := pcLiveRock;
    LEv.RawVelocity01 := 1.0; LEv.EffectiveVelocity01 := 1.0;
    LEv.StrikeRadius01 := 0.08; LEv.BeaterHardness01 := 0.85; LEv.Seed := 77;
    LKick.TriggerStrike(LEv, LRig);
    SetLength(LBuf, CLen);
    LPeak := 0.0;
    for I := 0 to CLen - 1 do
    begin
      LBuf[I] := LKick.StepSample(LOh);
      AssertTrue(not IsNan(LBuf[I]) and not IsInfinite(LBuf[I]), 'Kick sample finite');
      if Abs(LBuf[I]) > LPeak then LPeak := Abs(LBuf[I]);
    end;
    AssertTrue((LPeak > 0.20) and (LPeak <= 1.0),
      'Max-velocity physical kick hits strong with zero digital clipping (peak=' + FormatFloat('0.000', LPeak) + ')');
    LEarlyHz := MeasureZeroCrossHz(LBuf, 48, 1200, CRate);
    LLateHz := MeasureZeroCrossHz(LBuf, 2800, 4800, CRate);
    AssertTrue(LEarlyHz > LLateHz,
      'Physical kick membrane exhibits nonlinear downward tension pitch bend (' +
      FormatFloat('0.0', LEarlyHz) + ' Hz -> ' + FormatFloat('0.0', LLateHz) + ' Hz)');

    { 2B: Continuous double-hit without discontinuity click }
    LKick.Reset;
    LKick.TriggerStrike(LEv, LRig);
    LMaxJump := 0.0;
    for I := 0 to 8000 do
    begin
      if I = 3840 then LKick.TriggerStrike(LEv, LRig);
      LBuf[I] := LKick.StepSample(LOh);
      if (I > 3835) and (I < 3855) and (I > 0) then
        if Abs(LBuf[I] - LBuf[I - 1]) > LMaxJump then
          LMaxJump := Abs(LBuf[I] - LBuf[I - 1]);
    end;
    AssertTrue(LMaxJump < 0.35,
      'Continuous membrane re-strike adds momentum smoothly without click discontinuity (maxJump=' +
      FormatFloat('0.000', LMaxJump) + ')');
  finally
    LKick.Free;
  end;

  { 2C: Off-center snare strike is brighter than dead-center strike }
  LSnareCenter := TPhysicalMembraneDrum.Create(pkSnare, CRate, pqtStudio, LRig, pcRichStudio, 5711);
  LSnareEdge := TPhysicalMembraneDrum.Create(pkSnare, CRate, pqtStudio, LRig, pcRichStudio, 5711);
  try
    LEv := Default(TDrumStrikeEvent);
    LEv.Piece := pkSnare; LEv.Kit := pcRichStudio;
    LEv.RawVelocity01 := 0.85; LEv.EffectiveVelocity01 := 0.85;
    LEv.BeaterHardness01 := 0.72; LEv.Seed := 88;
    LEv.StrikeRadius01 := 0.06; LEv.Rimshot01 := 0.0;
    LSnareCenter.TriggerStrike(LEv, LRig);
    LEv.StrikeRadius01 := 0.76; LEv.Rimshot01 := 0.35;
    LSnareEdge.TriggerStrike(LEv, LRig);
    SetLength(LBuf, 8000);
    SetLength(LBuf2, 8000);
    for I := 0 to 7999 do
    begin
      LBuf[I] := LSnareCenter.StepSample(LOh);
      LBuf2[I] := LSnareEdge.StepSample(LOh);
    end;
    LCenterHz := MeasureZeroCrossHz(LBuf, 40, 4000, CRate);
    LEdgeHz := MeasureZeroCrossHz(LBuf2, 40, 4000, CRate);
    AssertTrue(LEdgeHz > LCenterHz,
      'Off-center/edge snare strike excites brighter asymmetric modes than center (' +
      FormatFloat('0.0', LEdgeHz) + ' Hz > ' + FormatFloat('0.0', LCenterHz) + ' Hz)');
  finally
    LSnareEdge.Free;
    LSnareCenter.Free;
  end;

  { 2D: Sympathetic kick -> snare wire bleed }
  LSnareBleed := TPhysicalMembraneDrum.Create(pkSnare, CRate, pqtDraft, LRig, pcLiveRock, 5712);
  LSnareNoBleed := TPhysicalMembraneDrum.Create(pkSnare, CRate, pqtDraft, LRig, pcLiveRock, 5712);
  try
    SetLength(LBleedBuf, 4800);
    SetLength(LNoBleedBuf, 4800);
    for I := 0 to 4799 do
    begin
      if I < 1600 then
      begin
        LSnareBleed.InjectSympatheticAir(Sin(2.0 * Pi * 65.0 * I / CRate) * 0.9, 0.35);
        LSnareNoBleed.InjectSympatheticAir(Sin(2.0 * Pi * 65.0 * I / CRate) * 0.9, 0.0);
      end;
      LBleedBuf[I] := LSnareBleed.StepSample(LOh);
      LNoBleedBuf[I] := LSnareNoBleed.StepSample(LOh);
    end;
    LBleedRms := MeasureRms(LBleedBuf, 100, 4000);
    LNoBleedRms := MeasureRms(LNoBleedBuf, 100, 4000);
    AssertTrue(LBleedRms > 1E-4, 'Sympathetic kick air pressure excites audible snare wire buzz');
    AssertTrue(LNoBleedRms < 1E-12, 'Zero snare bleed produces exact zero sympathetic crosstalk');
  finally
    LSnareNoBleed.Free;
    LSnareBleed.Free;
  end;
end;

{ Measure the wire band after the initial stick click. Average the internal
  samples exactly as the kit renderer does, then filter at the output rate. }
function SnareWireLevelDb(const ARate, AOversample: Integer;
  const AQuality: TPhysicalQualityTier; const AVelocity: Double): Double;
var
  LRig: TPhysicalDrumRig;
  LDrum: TPhysicalMembraneDrum;
  LHit: TDrumStrikeEvent;
  I, J: Integer;
  LLow, LHigh, LLowCoeff, LHighCoeff, LSample, LSum, LOverhead: Double;
begin
  LRig := DefaultPhysicalDrumRig;
  LHit := Default(TDrumStrikeEvent);
  LHit.Piece := pkSnare;
  LHit.Kit := pcRichStudio;
  LHit.RawVelocity01 := AVelocity;
  LHit.EffectiveVelocity01 := AVelocity;
  LHit.StrikeRadius01 := 0.12;
  LHit.BeaterHardness01 := 0.72;
  LDrum := TPhysicalMembraneDrum.Create(pkSnare, ARate * AOversample,
    AQuality, LRig, LHit.Kit, 5713);
  try
    LDrum.TriggerStrike(LHit, LRig);
    LLowCoeff := 1.0 - Exp(-2.0 * Pi * 1400.0 / ARate);
    LHighCoeff := 1.0 - Exp(-2.0 * Pi * 6000.0 / ARate);
    LLow := 0.0;
    LHigh := 0.0;
    LSum := 0.0;
    for I := 0 to ARate div 10 - 1 do
    begin
      LSample := 0.0;
      for J := 1 to AOversample do
        LSample := LSample + LDrum.StepSample(LOverhead);
      LSample := LSample / AOversample;
      LLow := LLow + LLowCoeff * (LSample - LLow);
      LHigh := LHigh + LHighCoeff * (LSample - LHigh);
      if I >= ARate div 100 then
        LSum := LSum + Sqr(LHigh - LLow);
    end;
    Result := 10.0 * Log10(Max(1E-15, LSum / (ARate div 10 - ARate div 100)));
  finally
    LDrum.Free;
  end;
end;

type
  THeadLevels = record
    AttackDb, BodyDb, TailDb: Double;
  end;

{ Measure the close mic with wires disengaged. Two low-pass stages keep
  the noisy tip transient from masquerading as a faster head response. }
function HeadLevels(const APiece: TPercussionKind; const ARate: Integer;
  const AQuality: TPhysicalQualityTier; const AHardness, AVelocity: Double): THeadLevels;
var
  LRig: TPhysicalDrumRig;
  LHit: TDrumStrikeEvent;
  LDrum: TPhysicalMembraneDrum;
  LFirst, LSecond, LCoeff, LOverhead, LSample: Double;
  LAttack, LBody, LTail: Double;
  I, LAttackEnd, LBodyStart, LTailStart, LEnd: Integer;
begin
  LRig := DefaultPhysicalDrumRig;
  LRig.SnareWireMix01 := 0.0;
  LHit := Default(TDrumStrikeEvent);
  LHit.Piece := APiece;
  LHit.Kit := pcLiveRock;
  LHit.RawVelocity01 := AVelocity;
  LHit.EffectiveVelocity01 := AVelocity;
  LHit.StrikeRadius01 := 0.12;
  LHit.BeaterHardness01 := AHardness;
  LDrum := TPhysicalMembraneDrum.Create(APiece, ARate, AQuality, LRig, LHit.Kit, 5715);
  try
    LDrum.TriggerStrike(LHit, LRig);
    LCoeff := 1.0 - Exp(-2.0 * Pi * 500.0 / ARate);
    LFirst := 0.0;
    LSecond := 0.0;
    LAttack := 0.0;
    LBody := 0.0;
    LTail := 0.0;
    LAttackEnd := ARate div 1000;
    if APiece = pkKick then LAttackEnd := 3 * LAttackEnd;
    LBodyStart := ARate div 100;
    LTailStart := 9 * ARate div 100;
    LEnd := 16 * ARate div 100;
    for I := 0 to LEnd - 1 do
    begin
      LSample := LDrum.StepSample(LOverhead);
      LFirst := LFirst + LCoeff * (LSample - LFirst);
      LSecond := LSecond + LCoeff * (LFirst - LSecond);
      if I < LAttackEnd then LAttack := LAttack + Sqr(LSecond)
      else if I >= LTailStart then LTail := LTail + Sqr(LSecond)
      else if I >= LBodyStart then LBody := LBody + Sqr(LSecond);
    end;
    Result.AttackDb := 10.0 * Log10(Max(1E-15, LAttack / LAttackEnd));
    Result.BodyDb := 10.0 * Log10(Max(1E-15, LBody / (LTailStart - LBodyStart)));
    Result.TailDb := 10.0 * Log10(Max(1E-15, LTail / (LEnd - LTailStart)));
  finally
    LDrum.Free;
  end;
end;

procedure TestHeadResponse(const APiece: TPercussionKind; const AName: String);
var
  LSoftTip, LHardTip, LQuiet, LHighRate, LQuietHighRate: THeadLevels;
begin
  LSoftTip := HeadLevels(APiece, 48000, pqtDraft, 0.35, 0.90);
  LHardTip := HeadLevels(APiece, 48000, pqtDraft, 1.00, 0.90);
  LQuiet := HeadLevels(APiece, 48000, pqtDraft, 1.00, 0.35);
  LHighRate := HeadLevels(APiece, 192000, pqtLuthiery, 1.00, 0.90);
  LQuietHighRate := HeadLevels(APiece, 192000, pqtLuthiery, 1.00, 0.35);
  AssertTrue(LHardTip.AttackDb > LSoftTip.AttackDb + 0.5,
    AName + ' harder tip excites the head earlier at equal velocity');
  AssertTrue((LHardTip.BodyDb > LSoftTip.BodyDb - 1.0) and
    (LHardTip.BodyDb > -21.0) and (LHardTip.TailDb < LHardTip.BodyDb - 6.0),
    AName + ' firm strike leaves audible, decaying body');
  AssertTrue((LHardTip.BodyDb > LQuiet.BodyDb + 5.0) and
    (LQuiet.AttackDb < LHardTip.AttackDb - 5.0),
    AName + ' light stroke remains distinct from an accent');
  AssertTrue((Abs(LHighRate.BodyDb - LHardTip.BodyDb) < 0.5) and
    (Abs(LHighRate.TailDb - LHardTip.TailDb) < 0.5) and
    (Abs(LQuietHighRate.BodyDb - LQuiet.BodyDb) < 0.5),
    AName + ' body and decay retain level across simulation rates');
end;

procedure TestSnareWireRates;
const
  CRates: array[0..2] of Integer = (44100, 48000, 96000);
var
  I: Integer;
  LDraft, LStudio, LLuthiery, LSoft: Double;
begin
  for I := 0 to High(CRates) do
  begin
    LDraft := SnareWireLevelDb(CRates[I], 1, pqtDraft, 1.0);
    LStudio := SnareWireLevelDb(CRates[I], 2, pqtStudio, 1.0);
    LLuthiery := SnareWireLevelDb(CRates[I], 4, pqtLuthiery, 1.0);
    AssertTrue((Abs(LDraft - LLuthiery) < 1.5) and (Abs(LStudio - LLuthiery) < 1.5),
      'Full snare accent keeps wire level across quality tiers at ' + IntToStr(CRates[I]) + ' Hz');
    if CRates[I] = 48000 then
      AssertTrue(Abs(LLuthiery + 32.20) < 0.25,
        'Known full strike retains the 192 kHz wire level');
    LSoft := SnareWireLevelDb(CRates[I], 1, pqtDraft, 0.40);
    AssertTrue((LSoft > -50.0) and (LDraft - LSoft > 8.0) and
      (Abs(LSoft - SnareWireLevelDb(CRates[I], 4, pqtLuthiery, 0.40)) < 1.5),
      'Quiet snare taps stay audible and distinct at ' + IntToStr(CRates[I]) + ' Hz');
  end;
end;

procedure TestSnareWirePressure(const ASimRate: Integer);
var
  LRig: TPhysicalDrumRig;
  LHit: TDrumStrikeEvent;
  LDrum: TPhysicalMembraneDrum;
  LSample, LOverhead, LPeak: Double;
  I: Integer;
begin
  LRig := DefaultPhysicalDrumRig;
  LRig.SnareWireMix01 := 1.0;
  LRig.SnareWireTension01 := 1.0;
  LRig.SnareBleed01 := 0.50;
  LHit := Default(TDrumStrikeEvent);
  LHit.Piece := pkSnare;
  LHit.Kit := pcRichStudio;
  LHit.EffectiveVelocity01 := 1.0;
  LHit.BeaterHardness01 := 1.0;
  LHit.Rimshot01 := 1.0;
  LDrum := TPhysicalMembraneDrum.Create(pkSnare, ASimRate, pqtLuthiery,
    LRig, LHit.Kit, 5714);
  try
    LPeak := 0.0;
    for I := 0 to ASimRate div 50 - 1 do
    begin
      if (I = 0) or (I = ASimRate div 100) then
        LDrum.TriggerStrike(LHit, LRig);
      LDrum.InjectSympatheticAir(Sin(2.0 * Pi * 65.0 * I / ASimRate), LRig.SnareBleed01);
      LSample := LDrum.StepSample(LOverhead);
      if not ((Abs(LSample) <= 0.74) and (Abs(LOverhead) <= 0.78)) then
      begin
        AssertTrue(False, 'Snare close and overhead stay within preamp limits');
        Exit;
      end;
      LPeak := Max(LPeak, Abs(LSample));
    end;
    AssertTrue(LPeak > 0.1, 'Maximum wire pressure produces a bounded audible strike');
  finally
    LDrum.Free;
  end;
end;

procedure TestBronzeCymbalAndChoke;
const
  CRate = 48000;
  CLen = 28800;
var
  LRig: TPhysicalDrumRig;
  LCymFree, LCymChoked: TPhysicalBronzeCymbal;
  LOpenEv, LChokeEv: TDrumStrikeEvent;
  LFreeBuf, LChokeBuf: array of Double;
  I: Integer;
  LOh, LFreeRms, LChokeRms, LDropDb: Double;
begin
  LRig := DefaultPhysicalDrumRig;
  LRig.HatWash01 := 0.72;
  LRig.HatTightness01 := 0.80;

  LCymFree := TPhysicalBronzeCymbal.Create(CRate, pqtStudio, LRig, pcLiveRock, 5720);
  LCymChoked := TPhysicalBronzeCymbal.Create(CRate, pqtStudio, LRig, pcLiveRock, 5720);
  try
    LOpenEv := Default(TDrumStrikeEvent);
    LOpenEv.Piece := pkOpenHat; LOpenEv.Kit := pcLiveRock;
    LOpenEv.RawVelocity01 := 0.92; LOpenEv.EffectiveVelocity01 := 0.92;
    LOpenEv.HatOpenness01 := 0.95; LOpenEv.BeaterHardness01 := 0.78; LOpenEv.Seed := 111;

    LChokeEv := Default(TDrumStrikeEvent);
    LChokeEv.Piece := pkClosedHat; LChokeEv.Kit := pcLiveRock;
    LChokeEv.RawVelocity01 := 0.70; LChokeEv.EffectiveVelocity01 := 0.70;
    LChokeEv.HatOpenness01 := 0.05; LChokeEv.IsChoke := True; LChokeEv.Seed := 112;

    LCymFree.TriggerStrike(LOpenEv, LRig);
    LCymChoked.TriggerStrike(LOpenEv, LRig);

    SetLength(LFreeBuf, CLen);
    SetLength(LChokeBuf, CLen);
    for I := 0 to CLen - 1 do
    begin
      if I = 9600 then
        LCymChoked.TriggerStrike(LChokeEv, LRig);
      LFreeBuf[I] := LCymFree.StepSample(LOh);
      LChokeBuf[I] := LCymChoked.StepSample(LOh);
    end;

    { Measure ringing tail 40 ms after choke (sample 9600 + 1920 = 11520 .. 20000) }
    LFreeRms := MeasureRms(LFreeBuf, 11520, 8000);
    LChokeRms := MeasureRms(LChokeBuf, 11520, 8000);
    LDropDb := 20.0 * Log10(Max(1E-9, LFreeRms) / Max(1E-9, LChokeRms));
    AssertTrue(LFreeRms > 0.01, 'Open bronze hi-hat sustains rich ringing wash');
    AssertTrue(LDropDb > 18.0,
      'Physical closed hi-hat clutch choke clamps ringing open hat by >18 dB within 40 ms (got ' +
      FormatFloat('0.1', LDropDb) + ' dB)');
  finally
    LCymChoked.Free;
    LCymFree.Free;
  end;
end;

procedure TestWdfAnalog808Circuit;
const
  CRate = 48000;
  CLen = 24000;
var
  LRig: TPhysicalDrumRig;
  L808: TWdfAnalogDrumKit;
  LEv: TDrumStrikeEvent;
  LKickBuf: array of Double;
  I: Integer;
  LK, LS, LH, LPeak, LSubHz: Double;
begin
  LRig := DerivePhysicalDrumRigFromAcoustic(DefaultAcousticProfile, pcAnalog808);
  L808 := TWdfAnalogDrumKit.Create(CRate, LRig, 5730);
  try
    LEv := Default(TDrumStrikeEvent);
    LEv.Piece := pkKick; LEv.Kit := pcAnalog808;
    LEv.RawVelocity01 := 0.95; LEv.EffectiveVelocity01 := 0.95; LEv.Seed := 301;
    L808.TriggerStrike(LEv);

    SetLength(LKickBuf, CLen);
    LPeak := 0.0;
    for I := 0 to CLen - 1 do
    begin
      if I = 9600 then
      begin
        LEv.Piece := pkSnare; L808.TriggerStrike(LEv);
      end;
      if I = 14400 then
      begin
        LEv.Piece := pkOpenHat; LEv.HatOpenness01 := 0.9; L808.TriggerStrike(LEv);
      end;
      if I = 18000 then
      begin
        LEv.Piece := pkClosedHat; LEv.HatOpenness01 := 0.05; LEv.IsChoke := True; L808.TriggerStrike(LEv);
      end;
      L808.StepSamples(LK, LS, LH);
      LKickBuf[I] := LK;
      if Abs(LK) > LPeak then LPeak := Abs(LK);
      AssertTrue(not IsNan(LK) and not IsNan(LS) and not IsNan(LH), 'WDF 808 outputs finite');
    end;
    LSubHz := MeasureZeroCrossHz(LKickBuf, 1200, 12000, CRate);
    AssertTrue((LPeak > 0.25) and (LPeak <= 1.0),
      'WDF 808 bridged-T kick generates clean punchy level without clipping (peak=' + FormatFloat('0.000', LPeak) + ')');
    AssertTrue((LSubHz >= 38.0) and (LSubHz <= 78.0),
      'WDF 808 kick settles cleanly in deep sub range (' + FormatFloat('0.1', LSubHz) + ' Hz)');
  finally
    L808.Free;
  end;
end;

procedure TestFullRenderStereoRoomAndUniversalProfile;
var
  LLedger, LLedger808: TPhysicalDrumLedger;
  LHit: TPhysicalDrumHitInput;
  LRes, LRes2, LRes808: TPhysicalDrumRenderResult;
  LDarkProf, LBrightProf: TAcousticProfile;
  LDarkRig, LBrightRig: TPhysicalDrumRig;
  I, S: Integer;
  LMidSq, LSideSq, LKickSideRatio, LHatSideRatio, LL, LR, LMaxDiff: Double;
begin
  { 4A: Universal acoustic profile mapping (zero genre hardcoding) }
  LDarkProf := DefaultAcousticProfile;
  LDarkProf.Valid := True;
  LDarkProf.Brightness01 := 0.14;
  LDarkProf.SubWeight01 := 0.78;
  LDarkProf.Grit01 := 0.72;
  LDarkProf.SpaceTail01 := 0.80;

  LBrightProf := DefaultAcousticProfile;
  LBrightProf.Valid := True;
  LBrightProf.Brightness01 := 0.86;
  LBrightProf.SubWeight01 := 0.22;
  LBrightProf.Grit01 := 0.10;
  LBrightProf.SpaceTail01 := 0.14;

  LDarkRig := DerivePhysicalDrumRigFromAcoustic(LDarkProf, pcLiveRock);
  LBrightRig := DerivePhysicalDrumRigFromAcoustic(LBrightProf, pcRichStudio);
  AssertTrue(LDarkRig.RoomSize01 > LBrightRig.RoomSize01,
    'High reverb-tail acoustic profile maps continuously to larger drum room');
  AssertTrue(LBrightRig.HatBrightness01 > LDarkRig.HatBrightness01,
    'Brighter acoustic centroid maps continuously to brighter bronze cymbals');

  { 4B: Full multi-stem render with 3D stereo overheads }
  InitPhysicalDrumLedger(LLedger, pcRichStudio);
  for S := 0 to 15 do
  begin
    if S in [0, 6, 8, 14] then
    begin
      LHit := Default(TPhysicalDrumHitInput);
      LHit.Frame := Int64(S) * 7200; LHit.Piece := pkKick; LHit.Velocity := 114;
      LHit.Kit := pcRichStudio; LHit.StepInBar := S; LHit.Seed := Cardinal(1000 + S);
      AppendPhysicalDrumHit(LLedger, LHit);
    end;
    if S in [4, 12, 13, 14, 15] then
    begin
      LHit := Default(TPhysicalDrumHitInput);
      LHit.Frame := Int64(S) * 7200; LHit.Piece := pkSnare; LHit.Velocity := IfThen(S in [4, 12], 118, 92);
      LHit.Kit := pcRichStudio; LHit.StepInBar := S; LHit.IsFillBar := S >= 12; LHit.Seed := Cardinal(2000 + S);
      AppendPhysicalDrumHit(LLedger, LHit);
    end;
    if (S mod 2 = 0) then
    begin
      LHit := Default(TPhysicalDrumHitInput);
      LHit.Frame := Int64(S) * 7200;
      if S = 6 then LHit.Piece := pkOpenHat else LHit.Piece := pkClosedHat;
      LHit.Velocity := 96; LHit.Kit := pcRichStudio; LHit.StepInBar := S; LHit.Seed := Cardinal(3000 + S);
      AppendPhysicalDrumHit(LLedger, LHit);
    end;
  end;

  RenderPhysicalDrumStems(LLedger, 48000, 144000, pqtDraft, DefaultAcousticProfile, 5740, LRes);
  RenderPhysicalDrumStems(LLedger, 48000, 144000, pqtDraft, DefaultAcousticProfile, 5740, LRes2);
  AssertTrue(LRes.Active, 'Acoustic RenderPhysicalDrumStems activates cleanly');
  AssertTrue(LRes.EngineMode = 'coupled_acoustic_membrane', 'Acoustic kit uses coupled_acoustic_membrane engine');
  AssertTrue((Length(LRes.Stems[0]) = 144000 * 2) and (Length(LRes.Stems[1]) = 144000 * 2) and (Length(LRes.Stems[2]) = 144000 * 2),
    'All 3 stereo drum stems rendered to exact requested frame count');

  { Deterministic bit-identical replay }
  LMaxDiff := 0.0;
  for I := 0 to 144000 * 2 - 1 do
    if Abs(LRes.Stems[1][I] - LRes2.Stems[1][I]) > LMaxDiff then
      LMaxDiff := Abs(LRes.Stems[1][I] - LRes2.Stems[1][I]);
  AssertTrue(LMaxDiff < 1E-6, 'Full RenderPhysicalDrumStems replay is deterministic');

  { Kick sub stays tight center; Hat has rich 3D stereo overhead spread }
  LMidSq := 0.0; LSideSq := 0.0;
  for I := 0 to 144000 - 1 do
  begin
    LL := LRes.Stems[0][I * 2]; LR := LRes.Stems[0][I * 2 + 1];
    LMidSq := LMidSq + Sqr(0.5 * (LL + LR));
    LSideSq := LSideSq + Sqr(0.5 * (LL - LR));
  end;
  LKickSideRatio := Sqrt(LSideSq / Max(1E-12, LMidSq));
  AssertTrue(LKickSideRatio < 0.14,
    'Kick drum stem keeps tight mono center anchor (side/mid=' + FormatFloat('0.000', LKickSideRatio) + ')');

  LMidSq := 0.0; LSideSq := 0.0;
  for I := 0 to 144000 - 1 do
  begin
    LL := LRes.Stems[2][I * 2]; LR := LRes.Stems[2][I * 2 + 1];
    LMidSq := LMidSq + Sqr(0.5 * (LL + LR));
    LSideSq := LSideSq + Sqr(0.5 * (LL - LR));
  end;
  LHatSideRatio := Sqrt(LSideSq / Max(1E-12, LMidSq));
  AssertTrue(LHatSideRatio > 0.10,
    'Bronze hi-hat/cymbal stem sits cleanly in 3D stereo overhead field (side/mid=' + FormatFloat('0.000', LHatSideRatio) + ')');

  { 4C: Analog 808 full render routes to WDF engine }
  LLedger808 := CopyPhysicalDrumLedger(LLedger);
  LLedger808.DefaultKit := pcAnalog808;
  for I := 0 to LLedger808.Count - 1 do LLedger808.Hits[I].Kit := pcAnalog808;
  RenderPhysicalDrumStems(LLedger808, 48000, 144000, pqtDraft, DefaultAcousticProfile, 5741, LRes808);
  AssertTrue(LRes808.Active and (LRes808.EngineMode = 'wdf_analog_circuit'),
    'pcAnalog808 automatically routes to wdf_analog_circuit engine');
end;

type
  TDrumMixStop = class
    Checks: Integer;
    procedure Check;
  end;

procedure TDrumMixStop.Check;
begin
  Inc(Checks);
  if Checks = 2 then raise EAudio.Create('Stop physical kit mix');
end;

procedure TestDeferredDrumMix;
const
  CRate = 48000;
  CFrames = 8193;
var
  LMix: TStemMixRecipe;
  LResult: TPhysicalDrumRenderResult;
  LGraph: TBusGraph;
  LInput: TBusFrames;
  LExpected: TStereoFrame;
  I, J: Integer;
  LLeft, LRight, LError, LTail: Double;
  LCancelled: Boolean;
  LStop: TDrumMixStop;

  procedure Prepare;
  var
    S: Integer;
  begin
    LResult := Default(TPhysicalDrumRenderResult);
    LResult.Active := True;
    for S := 0 to 2 do
    begin
      SetLength(LResult.Stems[S], CFrames * 2);
      LResult.Stems[S][0] := 0.125;
      LResult.Stems[S][1] := 0.125;
    end;
  end;

begin
  LMix := DefaultStemMixRecipe(6);
  LMix.StemGain := 1;
  LMix.Parts[3].Gain := 0.5;
  LMix.Parts[4].Pan := 1;
  LMix.Parts[5].Gain := 0;
  SetLength(LMix.Parts[3].Effects, 2);
  LMix.Parts[3].Effects[0].Settings := DefaultCatalogEffect(ceGain);
  LMix.Parts[3].Effects[0].Settings.Values[0] := 6.0;
  LMix.Parts[3].Effects[1].Settings := DefaultCatalogEffect(ceReverb);
  SetLength(LMix.MasterEffects, 1);
  LMix.MasterEffects[0].Settings := DefaultCatalogEffect(ceGain);
  LMix.MasterEffects[0].Settings.Values[0] := -18;

  Prepare;
  MixPhysicalDrumStems(LResult, LMix, CRate);
  LGraph := CreateStemMixGraph(LMix, CRate);
  try
    SetLength(LInput, LGraph.BusCount);
    LError := 0;
    LTail := 0;
    for I := 0 to CFrames - 1 do
    begin
      for J := 3 to 5 do
      begin
        LInput[J].Left := IfThen(I = 0, 0.125, 0.0);
        LInput[J].Right := LInput[J].Left;
      end;
      LGraph.Process(LInput, LLeft, LRight);
      for J := 0 to 2 do
      begin
        LExpected := LGraph.LastOutput(9 + J);
        LError := Max(LError, Abs(LResult.Stems[J][I * 2] - LExpected.Left));
        LError := Max(LError, Abs(LResult.Stems[J][I * 2 + 1] - LExpected.Right));
      end;
      if I >= 4096 then LTail := LTail + Abs(LResult.Stems[0][I * 2]);
    end;
  finally
    LGraph.Free;
  end;
  AssertTrue(LError < 1E-6, 'Physical inputs match the six-channel post-fader taps');
  AssertTrue(LTail > 0.00001, 'Kit effect history passes a processing boundary');
  AssertTrue((LResult.RmsLevels[0] > 0) and (LResult.PeakLevels[0] > 0.0625),
    'Kick channel gain reaches its meters');
  AssertTrue((LResult.Stems[1][0] = 0) and (LResult.Stems[1][1] > 0),
    'Snare balance reaches only its own stem');
  AssertTrue((LResult.RmsLevels[2] = 0) and (LResult.PeakLevels[2] = 0),
    'Muted cymbals stay silent');

  for I := 0 to 1 do
  begin
    Prepare;
    LMix.Parts[3].BypassEffects := I = 0;
    LMix.BypassEffects := I = 1;
    MixPhysicalDrumStems(LResult, LMix, CRate);
    AssertTrue((Abs(LResult.Stems[0][0] - 0.0625) < 1E-6) and
      (LResult.Stems[1][0] = 0) and (LResult.PeakLevels[2] = 0),
      'Bypass leaves the three faders and pan active');
  end;

  Prepare;
  LStop := TDrumMixStop.Create;
  try
    LCancelled := False;
    try
      MixPhysicalDrumStems(LResult, LMix, CRate, LStop.Check);
    except
      on E: EAudio do LCancelled := E.Message = 'Stop physical kit mix';
    end;
    AssertTrue(LCancelled and (LStop.Checks = 2), 'Can cancel during physical channel processing');
  finally
    LStop.Free;
  end;
  Prepare;
  SetLength(LResult.Stems[1], CFrames * 2 - 1);
  try
    MixPhysicalDrumStems(LResult, LMix, CRate);
    AssertTrue(False, 'Reject a truncated snare stem');
  except
    on E: EAudio do AssertTrue(LResult.Stems[0][0] = 0.125, 'Validate before changing any stem');
  end;
end;

procedure TestScoredDrumClock;
var
  LPosition: TDrumScorePosition;
  LTone: TChordTone;
  LHit: TPhysicalDrumHitInput;
begin
  { The first snare in a 75-second Studio score followed five extra
    performed subdivisions. Its logical parent is still eighth note 18. }
  LPosition := Default(TDrumScorePosition);
  LPosition.LogicalCell := 18;
  LTone := Default(TChordTone);
  LTone.Pitch := 38;
  LTone.Velocity := 102;
  LHit := ScoredDrumHit(LPosition, 309788, 23, 4, LTone, 98, pcLiveRock);
  AssertTrue((LHit.BarIndex = 2) and (LHit.StepInBar = 4) and
    (LHit.Frame = 309788) and (LHit.Piece = pkSnare) and (LHit.MidiNote = 38) and
    (LHit.Velocity = 100) and (LHit.Seed = 3576947796) and
    (not LHit.IsFillBar) and (not LHit.IsPeakBar),
    'Snare uses its logical bar and keeps its performed frame, velocity and seed');

  { 2^24 frames later the direct product no longer fits exactly in a
    JavaScript Number. A preview rebases time but keeps the score key. }
  LHit := ScoredDrumHit(LPosition, 0, 16777239, 4, LTone, 98, pcLiveRock);
  AssertTrue((LHit.Frame = 0) and (LHit.Seed = 2251547732),
    'Full-width score frame key survives a rebased preview');
  LHit := ScoredDrumHit(LPosition, 16777246, 16777239, 4, LTone, 98, pcLiveRock);
  AssertTrue((LHit.Frame = 16777246) and (LHit.Seed = 2251547732),
    'Strike timing adjustment must not change the performance seed');

  { The final two sixteenths of a fill share one eighth-note cell. }
  LPosition.LogicalCell := 79;
  LPosition.Fill := True;
  LTone.Pitch := 45;
  LTone.Velocity := 72;
  LHit := ScoredDrumHit(LPosition, 1365469, 94, 4, LTone, 98, pcLiveRock);
  AssertTrue((LHit.BarIndex = 9) and (LHit.StepInBar = 14) and LHit.IsFillBar and
    (LHit.Frame = 1365469) and (LHit.Piece = pkTom) and (LHit.MidiNote = 45) and
    (LHit.Velocity = 71) and (LHit.Seed = 3063325803),
    'Middle tom starts the final logical eighth of a fill');
  LPosition.Subdivision := True;
  LTone.Pitch := 41;
  LTone.Velocity := 76;
  LHit := ScoredDrumHit(LPosition, 1374232, 95, 4, LTone, 98, pcLiveRock);
  AssertTrue((LHit.BarIndex = 9) and (LHit.StepInBar = 15) and LHit.IsFillBar and
    (LHit.Frame = 1374232) and (LHit.Piece = pkTom) and (LHit.MidiNote = 41) and
    (LHit.Velocity = 74) and (LHit.Seed = 1422794268),
    'Floor tom stays in the same bar and keeps its own performed timing');
  AssertTrue((not IsPhysicalTomNote(38)) and (not IsPhysicalTomNote(0)) and
    (not IsPhysicalTomNote(-1)) and (not IsPhysicalTomNote(304)) and
    (PhysicalTomForNote(0) = phtMid) and (PhysicalTomForNote(304) = phtMid),
    'Unknown keys never wrap into tom zones, unspecified tom uses the middle shell');
end;

procedure TestFreePlate(const AKey: Integer);
const
  CRate = 48000;
  CFrames = CRate div 2;
var
  LLedger: TPhysicalDrumLedger;
  LPosition: TDrumScorePosition;
  LTone: TChordTone;
  LHit: TPhysicalDrumHitInput;
  LFree, LClosed, LTight: TPhysicalDrumRenderResult;
  LSame: Boolean;
  LLevel, LDelta: Double;
  I: Integer;
begin
  InitPhysicalDrumLedger(LLedger, pcRichStudio);
  LLedger.HasCustomRig := True;
  LLedger.Rig.PresetId := 'test';
  LLedger.Rig.HatTightness01 := 0.0;
  LLedger.Rig.Performer.HumanFeel01 := 0;
  LPosition := Default(TDrumScorePosition);
  LTone := Default(TChordTone);
  LTone.Pitch := AKey;
  LTone.Velocity := 96;
  LHit := ScoredDrumHit(LPosition, 0, 0, 5, LTone, 60, pcRichStudio);
  AssertTrue((LHit.MidiNote = AKey) and (LHit.Piece = pkRide) and (LHit.Velocity < 78),
    'A soft free cymbal retains its score key');
  AppendPhysicalDrumHit(LLedger, LHit);
  RenderPhysicalDrumStems(LLedger, CRate, CFrames, pqtDraft,
    DefaultAcousticProfile, 5760, LFree);
  LLedger.Rig.HatTightness01 := 1.0;
  RenderPhysicalDrumStems(LLedger, CRate, CFrames, pqtDraft,
    DefaultAcousticProfile, 5760, LTight);
  LSame := True;
  for I := 0 to High(LFree.Stems[2]) do
    if LFree.Stems[2][I] <> LTight.Stems[2][I] then LSame := False;
  AssertTrue(LSame, 'Changing pedal pressure altered a free plate');

  LTone.Pitch := 42;
  LTone.Velocity := 124;
  LHit := ScoredDrumHit(LPosition, CRate div 8, 1, 5, LTone, 100, pcRichStudio);
  AssertTrue(LHit.Piece = pkClosedHat, 'Legacy loud hat reinterpreted as crash');
  AppendPhysicalDrumHit(LLedger, LHit);
  RenderPhysicalDrumStems(LLedger, CRate, CFrames, pqtDraft,
    DefaultAcousticProfile, 5760, LClosed);
  LLevel := 0.0;
  LDelta := 0.0;
  { After the closed hit has died away the same free plate must still ring. }
  for I := 2 * CRate div 3 to High(LFree.Stems[2]) do
  begin
    LLevel := LLevel + Sqr(LFree.Stems[2][I]);
    LDelta := LDelta + Sqr(LFree.Stems[2][I] - LClosed.Stems[2][I]);
  end;
  AssertTrue((LLevel > 0.001) and (LDelta < LLevel * 0.001),
    'Hat choked free plate ' + IntToStr(AKey) + ' or lost its tail');
  AssertTrue((LClosed.PeakLevels[0] = 0) and (LClosed.PeakLevels[1] = 0) and
    (LClosed.PeakLevels[2] > 0.01) and (LClosed.PeakLevels[2] < 1.0),
    'Free cymbal escaped the top lane or exceeded headroom');
  LTone.Pitch := 46;
  LHit := ScoredDrumHit(LPosition, CRate div 4, 2, 5, LTone, 40, pcRichStudio);
  AssertTrue(LHit.Piece = pkOpenHat, 'An open hat must remain open after velocity scaling');
end;

procedure TestPitchedToms(const AKit: TPercussionCharacter);
const
  CRate = 48000;
  CStart = 720;
  CSpacing = 19200;
  CNotes: array[0..2] of Integer = (48, 45, 41);
  CTargetHz: array[0..2] of Double = (130.0, 98.0, 68.0);
var
  LLedger: TPhysicalDrumLedger;
  LPosition: TDrumScorePosition;
  LTone: TChordTone;
  LHit: TPhysicalDrumHitInput;
  LEvents: TDrumStrikeEvents;
  LResult: TPhysicalDrumRenderResult;
  LRepeat: TPhysicalDrumRenderResult;
  LMono: array of Double;
  LHz: Double;
  LPart: Integer;
  LSame: Boolean;
  LStart: Integer;
  LLabel: String;
  I: Integer;
begin
  LLabel := PercussionCharacterKey(AKit);
  InitPhysicalDrumLedger(LLedger, AKit);
  LLedger.HasCustomRig := True;
  LLedger.Rig.PresetId := 'test';
  LLedger.Rig.Performer.HumanFeel01 := 0;
  LPosition := Default(TDrumScorePosition);
  LTone := Default(TChordTone);
  for I := 0 to High(CNotes) do
  begin
    LPosition.LogicalCell := I;
    LTone.Pitch := CNotes[I];
    LTone.Velocity := 96;
    LHit := ScoredDrumHit(LPosition, CStart + I * CSpacing, I, 4, LTone, 100, AKit);
    AppendPhysicalDrumHit(LLedger, LHit);
  end;
  LLedger := CopyPhysicalDrumLedger(LLedger);
  LEvents := PlanBiomechanicalPercussion(LLedger.Hits, LLedger.Rig, CRate, 3 * CSpacing, 5760);
  AssertTrue(Length(LEvents) = Length(CNotes), LLabel + ' preserves tom hit count');
  for I := 0 to High(CNotes) do
    AssertTrue(IsPhysicalTomNote(CNotes[I]) and (LEvents[I].Piece = pkTom) and
      (LEvents[I].MidiNote = CNotes[I]) and (LEvents[I].Frame = LLedger.Hits[I].Frame) and
      (Abs(LEvents[I].RawVelocity01 * 127 - 96) < 1e-6),
      LLabel + ' retains each scored tom key, frame and velocity');

  RenderPhysicalDrumStems(LLedger, CRate, 3 * CSpacing, pqtDraft,
    DefaultAcousticProfile, 5760, LResult);
  AssertTrue((LResult.PeakLevels[0] = 0) and (LResult.PeakLevels[2] = 0) and
    (LResult.PeakLevels[1] > 0.02) and (LResult.PeakLevels[1] < 1.0),
    LLabel + ' routes three audible toms only to Part 4');
  SetLength(LMono, 3 * CSpacing);
  for I := 0 to High(LMono) do
    LMono[I] := (LResult.Stems[1][2 * I] + LResult.Stems[1][2 * I + 1]) * 0.5;
  AssertTrue(MeasureRms(LMono, 0, CStart) = 0, LLabel + ' no early strike');
  for I := 0 to High(CNotes) do
  begin
    LStart := CStart + I * CSpacing + CRate div 20;
    LHz := MeasureZeroCrossHz(LMono, LStart, CRate div 5, CRate);
    AssertTrue((MeasureRms(LMono, LStart, CRate div 5) > 1e-4) and
      (Abs(LHz - CTargetHz[I]) < 5.0), LLabel + ' tom ' + IntToStr(CNotes[I]) +
      ' settled at ' + FormatFloat('0.0', LHz) + ' Hz');
  end;

  { The toms have no snare wires. Changing those controls must leave every
    rendered sample untouched, including overlap between different drums. }
  LLedger.Rig.SnareWireMix01 := 0;
  LLedger.Rig.SnareWireTension01 := 0;
  RenderPhysicalDrumStems(LLedger, CRate, 3 * CSpacing, pqtDraft,
    DefaultAcousticProfile, 5760, LRepeat);
  LSame := True;
  for LPart := 0 to 2 do
    for I := 0 to High(LResult.Stems[LPart]) do
      if LResult.Stems[LPart][I] <> LRepeat.Stems[LPart][I] then
        LSame := False;
  AssertTrue(LSame, LLabel + ' exact tom replay independent of snare wires');
end;

{$IFNDEF PAS2JS}
procedure TestJsonRigPreviewCatalogAndMcpSchema;
var
  LRig, LDec: TPhysicalDrumRig;
  LJson, LReq, LPhysMetrics, LSynthMetrics, LCatalog, LTool: TJSONObject;
  LTools, LPresets: TJSONArray;
  I: Integer;
  LFoundPreview: Boolean;
begin
  { 5A: JSON rig round-trip }
  AssertTrue(FindPhysicalDrumPreset('stoner_bonham_room', LRig), 'Built-in preset stoner_bonham_room found');
  LRig.KickTuneSemi := -2.5;
  LRig.SnareBleed01 := 0.28;
  LRig.Performer.HumanFeel01 := 0.78;
  LJson := EncodePhysicalDrumRig(LRig);
  try
    LDec := DecodePhysicalDrumRig(LJson);
    AssertTrue(Abs(LDec.KickTuneSemi - (-2.5)) < 0.02, 'Drum rig JSON round-trip preserves KickTuneSemi');
    AssertTrue(Abs(LDec.SnareBleed01 - 0.28) < 0.01, 'Drum rig JSON round-trip preserves SnareBleed01');
    AssertTrue(Abs(LDec.Performer.HumanFeel01 - 0.78) < 0.01, 'Drum rig JSON round-trip preserves HumanFeel01');
  finally
    LJson.Free;
  end;

  { 5B: Live Drum Preview DSP Metrics (Physical vs Legacy Synth A/B) }
  LReq := TJSONObject.Create;
  LPhysMetrics := nil;
  LSynthMetrics := nil;
  try
    LReq.Add('source_mode', 'groove');
    LReq.Add('percussion_kit', 'live_rock');
    LReq.Add('dry_bypass', False);
    LReq.Add('drum_rig', EncodePhysicalDrumRig(LRig));
    LPhysMetrics := RenderStudioDrumPreviewMetrics('', LReq);
    AssertTrue(LPhysMetrics.Get('ok', False), 'Physical drum preview metrics succeeded');
    AssertTrue(LPhysMetrics.Get('wav_bytes', 0) > 100000, 'Physical drum preview produced full WAV bytes');

    LReq.Booleans['dry_bypass'] := True;
    LSynthMetrics := RenderStudioDrumPreviewMetrics('', LReq);
    AssertTrue(LSynthMetrics.Get('ok', False), 'Legacy synth A/B drum preview metrics succeeded');
    AssertTrue(LPhysMetrics.Get('wav_sha256', '') <> LSynthMetrics.Get('wav_sha256', ''),
      'Physical drums and legacy synth A/B render genuinely distinct WAVs');
  finally
    LSynthMetrics.Free;
    LPhysMetrics.Free;
    LReq.Free;
  end;

  { 5C: Catalog exposes curated physical_drum_presets }
  LCatalog := BuildStudioInstrumentsAndRigsCatalog;
  try
    LPresets := LCatalog.Arrays['physical_drum_presets'];
    AssertTrue((LPresets <> nil) and (LPresets.Count >= 7),
      'Studio catalog exports all 7 curated physical_drum_presets (got ' + IntToStr(LPresets.Count) + ')');
  finally
    LCatalog.Free;
  end;

  { 5D: The drum preview was introduced in v57. }
  AssertTrue(StrToIntDef(Copy(StudioMcpServerVersion, 1, Pos('.', StudioMcpServerVersion) - 1), 0) >= 57,
    'Studio MCP must support the v57 tool surface');
  LTools := BuildStudioMcpToolsList;
  try
    AssertTrue(LTools.Count >= 63, 'MCP schema registers at least 63 tools (got ' + IntToStr(LTools.Count) + ')');
    LFoundPreview := False;
    for I := 0 to LTools.Count - 1 do
    begin
      LTool := LTools.Objects[I];
      if LTool.Get('name', '') = 'studio_drum_preview' then
        LFoundPreview := True;
    end;
    AssertTrue(LFoundPreview, 'MCP v57 schema includes studio_drum_preview tool');
  finally
    LTools.Free;
  end;
end;
{$ENDIF}

begin
  TestBiomechanicalKinematics;
  TestCoupledMembranePhysics;
  TestHeadResponse(pkKick, 'Kick');
  TestHeadResponse(pkSnare, 'Snare');
  TestSnareWireRates;
  TestSnareWirePressure(24000);
  TestSnareWirePressure(4 * MaximumSampleRate);
  TestBronzeCymbalAndChoke;
  TestWdfAnalog808Circuit;
  TestFullRenderStereoRoomAndUniversalProfile;
  TestDeferredDrumMix;
  TestScoredDrumClock;
  TestFreePlate(49);
  TestFreePlate(51);
  TestPitchedToms(pcLiveRock);
  TestPitchedToms(pcAnalog808);
  {$IFNDEF PAS2JS}
  TestJsonRigPreviewCatalogAndMcpSchema;
  {$ENDIF}

  WriteLn('v57 physical percussion tests: ', GPassCount, ' passed, ', GFailCount, ' failed');
  if GFailCount > 0 then
    ExitCode := 1;
end.
