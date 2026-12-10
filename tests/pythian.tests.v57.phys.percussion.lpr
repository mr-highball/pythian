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
program pythian.tests.v57.phys.percussion;

{$mode delphi}
{$H+}

uses
  SysUtils, Math, fpjson,
  pythian.audio,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.drum.types,
  pythian.phys.performer.percussion,
  pythian.phys.drum.membrane,
  pythian.phys.drum.cymbal,
  pythian.phys.drum.analog,
  pythian.phys.drum.room,
  pythian.phys.drum.render,
  pythian.tools.studio.tone,
  pythian.tools.studio.metrics,
  pythian.tools.studio.mcp.schema;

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
  Result := (LCross * 0.5) * (Double(ARate) / Double(ALen));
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

  { 5D: MCP v57.0.0 schema exposes exactly 63 tools including studio_drum_preview }
  AssertTrue(StudioMcpServerVersion = '57.0.0', 'Studio MCP server version bumped to 57.0.0');
  LTools := BuildStudioMcpToolsList;
  try
    AssertTrue(LTools.Count = 63, 'MCP v57 schema registers exactly 63 tools (got ' + IntToStr(LTools.Count) + ')');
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

begin
  TestBiomechanicalKinematics;
  TestCoupledMembranePhysics;
  TestBronzeCymbalAndChoke;
  TestWdfAnalog808Circuit;
  TestFullRenderStereoRoomAndUniversalProfile;
  TestJsonRigPreviewCatalogAndMcpSchema;

  WriteLn('v57 physical percussion tests: ', GPassCount, ' passed, ', GFailCount, ' failed');
  if GFailCount > 0 then
    Halt(1);
end.
