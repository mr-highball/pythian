(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program DrumRealismAndGrooveTests;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.time,
  pythian.fourier,
  pythian.bus,
  pythian.chord,
  pythian.instrument,
  pythian.percussion,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.mix.recipe,
  pythian.instrument.recipe,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.percussion,
  pythian.wfc.instrumental,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.studio.sounds,
  pythian.tools.studio.style.json;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function NextRand(var ASeed: Cardinal): Double;
begin
  ASeed := Cardinal((QWord(ASeed) * 1664525 + 1013904223) and $FFFFFFFF);
  Result := (ASeed / 4294967296.0) * 2.0 - 1.0;
end;

procedure AddKickHit(var ASamples: TAudioSamples; const ASr, AAt: Integer; const AAmp: Double);
var
  I, LLen, LPos: Integer;
  LT, LFreq, LPhase, LEnv: Double;
begin
  LLen := Round(ASr * 0.095);
  LPhase := 0.0;
  for I := 0 to LLen - 1 do
  begin
    LPos := AAt + I;
    if (LPos < 0) or (LPos >= Length(ASamples)) then Continue;
    LT := I / ASr;
    LFreq := 48.0 + 64.0 * Exp(-LT * 42.0);
    LPhase := LPhase + 2.0 * Pi * LFreq / ASr;
    LEnv := Exp(-LT * 32.0) * Min(1.0, LT / 0.0035);
    ASamples[LPos] := ASamples[LPos] + ToFloat32(AAmp * LEnv * Sin(LPhase));
  end;
end;

procedure AddSnareHit(var ASamples: TAudioSamples; const ASr, AAt: Integer;
  const AAmp: Double; var ASeed: Cardinal);
var
  I, LLen, LPos: Integer;
  LT, LEnv, LBody, LNoise, LPrevHp, LPrevLp, LAlphaHp, LAlphaLp, LBand: Double;
begin
  LLen := Round(ASr * 0.080);
  LPrevHp := 0.0;
  LPrevLp := 0.0;
  LAlphaHp := 1.0 - Exp(-2.0 * Pi * 340.0 / ASr);
  LAlphaLp := 1.0 - Exp(-2.0 * Pi * 3200.0 / ASr);
  for I := 0 to LLen - 1 do
  begin
    LPos := AAt + I;
    if (LPos < 0) or (LPos >= Length(ASamples)) then Continue;
    LT := I / ASr;
    LBody := Exp(-LT * 44.0) * (Sin(2.0 * Pi * 315.0 * LT) + 0.55 * Sin(2.0 * Pi * 610.0 * LT));
    LNoise := NextRand(ASeed);
    LPrevHp := LPrevHp + LAlphaHp * (LNoise - LPrevHp);
    LBand := LNoise - LPrevHp;
    LPrevLp := LPrevLp + LAlphaLp * (LBand - LPrevLp);
    LEnv := Exp(-LT * 36.0) * Min(1.0, LT / 0.0012);
    ASamples[LPos] := ASamples[LPos] + ToFloat32(AAmp * (0.48 * LBody + 1.15 * LEnv * LPrevLp));
  end;
end;

procedure AddHatHit(var ASamples: TAudioSamples; const ASr, AAt: Integer;
  const AAmp: Double; var ASeed: Cardinal);
var
  I, LLen, LPos: Integer;
  LT, LEnv, LN, LP1, LP2, LHp: Double;
begin
  LLen := Round(ASr * 0.042);
  LP1 := 0.0;
  LP2 := 0.0;
  for I := 0 to LLen - 1 do
  begin
    LPos := AAt + I;
    if (LPos < 0) or (LPos >= Length(ASamples)) then Continue;
    LT := I / ASr;
    LEnv := Exp(-LT * 86.0) * Min(1.0, LT / 0.0005);
    LN := NextRand(ASeed);
    { 2nd-order high-pass + metallic cymbal harmonics strictly above 5 kHz }
    LHp := (LN - 2.0 * LP1 + LP2) * 0.45 +
      0.32 * Sin(2.0 * Pi * 6400.0 * LT) +
      0.26 * Sin(2.0 * Pi * 8300.0 * LT);
    LP2 := LP1;
    LP1 := LN;
    ASamples[LPos] := ASamples[LPos] + ToFloat32(AAmp * LEnv * LHp);
  end;
end;

function RenderOneShotMono(const AInst: TPercussionInstrument; const AGateSeconds: Double;
  const ASr, AKey, AVel, AFrames: Integer; const ASeed: Cardinal = 1234): TAudioSamples;
var
  LGraph: TBusGraph;
  LBus: array[0..0] of TBusSettings;
  LBind: TInstrumentStreamBindings;
  LOpts: TInstrumentStreamOptions;
  LStream: TInstrumentMusicStream;
  LFrame: TChordFrame;
  LBlk: TAudioSamples;
  LPos, I, LCopy: Integer;
begin
  Result := nil;
  SetLength(Result, AFrames);
  LBus[0] := DefaultBusSettings;
  LBus[0].Gain := 1.0;
  LGraph := TBusGraph.Create(ASr, LBus);
  LStream := nil;
  try
    SetLength(LBind, 1);
    LBind[0] := Default(TInstrumentStreamBinding);
    LBind[0].Instrument := AInst.Instrument;
    LBind[0].Bus := 0;
    LBind[0].MaximumTones := 1;
    LBind[0].GateFrames := SampleFramesFromSeconds(AGateSeconds, ASr);
    LOpts := DefaultInstrumentStreamOptions(AFrames);
    LOpts.TailFrames := 0;
    LOpts.Seed := ASeed;
    LStream := TInstrumentMusicStream.Create(LBind, LGraph, LOpts);
    SetLength(LFrame, 1);
    LFrame[0].Action := caAttack;
    SetLength(LFrame[0].Tones, 1);
    LFrame[0].Tones[0].Pitch := AKey;
    LFrame[0].Tones[0].Velocity := AVel;
    LStream.AdmitFrame(LFrame, AFrames);
    LPos := 0;
    while (LPos < AFrames) and LStream.ReadSamples(1024, LBlk) do
    begin
      LCopy := Min(Length(LBlk) div 2, AFrames - LPos);
      for I := 0 to LCopy - 1 do
        Result[LPos + I] := 0.5 * (LBlk[2 * I] + LBlk[2 * I + 1]);
      Inc(LPos, LCopy);
    end;
  finally
    LStream.Free;
    LGraph.Free;
  end;
end;

function ComputeCentroidHz(const AMono: TAudioSamples; const ASr: Integer): Double;
const
  CN = 4096;
var
  LRe, LIm: TFourierValues;
  I, LBin: Integer;
  LMag, LSumW, LSumF: Double;
begin
  SetLength(LRe, CN);
  SetLength(LIm, CN);
  for I := 0 to CN - 1 do
  begin
    if I < Length(AMono) then
      LRe[I] := AMono[I] * PeriodicHannWeight(I, CN)
    else
      LRe[I] := 0.0;
    LIm[I] := 0.0;
  end;
  Fourier(LRe, LIm, False);
  LSumW := 0.0;
  LSumF := 0.0;
  for LBin := 1 to CN div 2 do
  begin
    LMag := Sqrt(LRe[LBin] * LRe[LBin] + LIm[LBin] * LIm[LBin]);
    LSumW := LSumW + LMag;
    LSumF := LSumF + LMag * (LBin * ToFloat64(ASr) / CN);
  end;
  if LSumW > 1E-12 then Result := LSumF / LSumW else Result := 0.0;
end;

function WindowRms(const AMono: TAudioSamples; const AStart, AEnd: Integer): Double;
var
  I, L0, L1: Integer;
  LSq: Double;
begin
  L0 := Max(0, AStart);
  L1 := Min(Length(AMono) - 1, AEnd);
  if L1 < L0 then Exit(0.0);
  LSq := 0.0;
  for I := L0 to L1 do
    LSq := LSq + ToFloat64(AMono[I]) * ToFloat64(AMono[I]);
  Result := Sqrt(LSq / (L1 - L0 + 1));
end;

{ ============================================================================
  TEST 1: Per-Bar Adaptive Beat-Phase Tracker on Drifting Live Drummer (±3.5%)
  ============================================================================ }
procedure Test1AdaptiveBeatPhaseTracker;
const
  CSr = 24000;
  CDurSec = 24;
var
  LSamples: TAudioSamples;
  LSeed: Cardinal;
  LTimeSec, LBeatDur, LStepDur: Double;
  LBar, LStep, LAt: Integer;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LKick0, LSnare2, LSnare6: Double;
begin
  WriteLn('--- Test 1: Per-Bar Adaptive Beat-Phase Tracker (±3.5% Human Tempo Drift) ---');
  SetLength(LSamples, CDurSec * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 9001;
  LTimeSec := 0.08;
  LBar := 0;
  while LTimeSec < CDurSec - 1.5 do
  begin
    { Continuous sinusoidal human tempo breathing ±3.5% around 120 BPM }
    LBeatDur := 0.50 * (1.0 + 0.035 * Sin(LBar * 0.65));
    LStepDur := LBeatDur * 0.5;
    for LStep := 0 to 7 do
    begin
      LAt := Round((LTimeSec + LStep * LStepDur) * CSr);
      if (LStep = 0) or (LStep = 4) then
        AddKickHit(LSamples, CSr, LAt, 0.85);
      if (LStep = 2) or (LStep = 6) then
        AddSnareHit(LSamples, CSr, LAt, 0.72, LSeed)
      else if (LStep = 5) and ((LBar and 1) = 1) then
        AddSnareHit(LSamples, CSr, LAt, 0.24, LSeed); // soft ghost snare
      AddHatHit(LSamples, CSr, LAt, IfThen((LStep and 1) = 0, 0.36, 0.20), LSeed);
    end;
    LTimeSec := LTimeSec + 4.0 * LBeatDur;
    Inc(LBar);
  end;

  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LProf := MeasureAcousticProfile(LClip, 500000);
    LGrid := ProposeMusicalGrid(MeasureMusicalObservations(LClip), CSr, LClip.FrameCount, 500000);
    LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'DriftingLiveDrummer');
    LKick0 := LCorp.DrumStepProb[0, 0];
    LSnare2 := LCorp.DrumStepProb[1, 2];
    LSnare6 := LCorp.DrumStepProb[1, 6];
    WriteLn(Format('  1A Drifting ±3.5%%: Kick[0]=%.2f [4]=%.2f | Snare[2]=%.2f [6]=%.2f | Patterns=%d | BarDens=(%.1f,%.1f,%.1f)',
      [LKick0, LCorp.DrumStepProb[0, 4], LSnare2, LSnare6, Length(LCorp.DrumPatterns),
       LCorp.DrumBarDensity[0], LCorp.DrumBarDensity[1], LCorp.DrumBarDensity[2]]));
    WriteLn(Format('     SnareProb[0..7]=%.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f',
      [LCorp.DrumStepProb[1,0], LCorp.DrumStepProb[1,1], LCorp.DrumStepProb[1,2], LCorp.DrumStepProb[1,3],
       LCorp.DrumStepProb[1,4], LCorp.DrumStepProb[1,5], LCorp.DrumStepProb[1,6], LCorp.DrumStepProb[1,7]]));
    Check(LKick0 >= 0.75, Format('Beat-1 Kick must stay locked >= 0.75 under ±3.5%% drift (got %.2f)', [LKick0]));
    Check((LSnare2 >= 0.70) and (LSnare6 >= 0.70),
      Format('Backbeat Snares [2,6] must stay locked >= 0.70 under drift (got %.2f, %.2f)', [LSnare2, LSnare6]));
    Check(Length(LCorp.DrumPatterns) >= 1,
      'LearnProductionCorpusFromGrid must mine >= 1 clean 1-bar DrumPattern');
    Check((LCorp.DrumBarDensity[0] >= 1.5) and (LCorp.DrumBarDensity[0] <= 3.5),
      Format('Kick bar density must stay accurate ~2.0/bar (got %.2f)', [LCorp.DrumBarDensity[0]]));
  finally
    LClip.Free;
  end;
end;

{ ============================================================================
  TEST 2: Universal Micro-Groove DSP (Tight Machine vs Laid-Back Human 16ths)
  ============================================================================ }
procedure Test2MicroGrooveDsp;
const
  CSr = 24000;
  CDurSec = 16;
var
  LTight, LHuman: TAudioSamples;
  LClipTight, LClipHuman: TAudioClip;
  LProfTight, LProfHuman: TAcousticProfile;
  LSeed: Cardinal;
  LBar, LStep, LAt: Integer;
  LStepSec, LJitSec: Double;
begin
  WriteLn('--- Test 2: Micro-Groove DSP (Tight Machine vs Laid-Back Human 16th Groove) ---');
  SetLength(LTight, CDurSec * CSr);
  SetLength(LHuman, CDurSec * CSr);
  FillChar(LTight[0], Length(LTight) * SizeOf(Single), 0);
  FillChar(LHuman[0], Length(LHuman) * SizeOf(Single), 0);
  LStepSec := 0.25; // 120 BPM
  LSeed := 9002;
  for LBar := 0 to 7 do
  begin
    for LStep := 0 to 7 do
    begin
      { Tight sample-locked drum machine (0ms jitter, 0ms snare layback, flat velocity, 8th hats) }
      LAt := Round((LBar * 8 + LStep) * LStepSec * CSr);
      if (LStep = 0) or (LStep = 4) then
        AddKickHit(LTight, CSr, LAt, 0.80);
      if (LStep = 2) or (LStep = 6) then
        AddSnareHit(LTight, CSr, LAt, 0.78, LSeed);
      AddHatHit(LTight, CSr, LAt, 0.34, LSeed);

      { Humanized laid-back drummer (+13ms snare layback, ±8ms jitter, 16th hats, dynamic accents/ghosts) }
      LJitSec := NextRand(LSeed) * 0.009;
      LAt := Round(((LBar * 8 + LStep) * LStepSec + LJitSec) * CSr);
      if (LStep = 0) or (LStep = 4) then
        AddKickHit(LHuman, CSr, Max(0, LAt), IfThen(LStep = 0, 0.92, 0.60));
      if (LStep = 2) or (LStep = 6) then
        AddSnareHit(LHuman, CSr, Round(((LBar * 8 + LStep) * LStepSec + 0.013 + NextRand(LSeed) * 0.004) * CSr),
          0.88, LSeed)
      else if (LStep = 5) or (LStep = 7) then
        AddSnareHit(LHuman, CSr, Max(0, LAt), 0.22, LSeed);
      AddHatHit(LHuman, CSr, Max(0, LAt), IfThen((LStep and 1) = 0, 0.42, 0.16), LSeed);
      { Add 16th-note hat subdivision hits }
      AddHatHit(LHuman, CSr, Round(((LBar * 8 + LStep + 0.5) * LStepSec + NextRand(LSeed) * 0.005) * CSr),
        0.24, LSeed);
    end;
  end;

  LClipTight := TAudioClip.Create(CSr, 1, LTight);
  LClipHuman := TAudioClip.Create(CSr, 1, LHuman);
  try
    LProfTight := MeasureAcousticProfile(LClipTight, 500000);
    LProfHuman := MeasureAcousticProfile(LClipHuman, 500000);
    WriteLn(Format('  2A Tight Machine:  DJit=%.2f Lay=%.2f H16=%.2f DC=%.2f',
      [LProfTight.DrumMicroJitter01, LProfTight.SnareLayback01, LProfTight.HatSubdiv16th01, LProfTight.DrumDynContrast01]));
    WriteLn(Format('  2B Human LaidBack: DJit=%.2f Lay=%.2f H16=%.2f DC=%.2f',
      [LProfHuman.DrumMicroJitter01, LProfHuman.SnareLayback01, LProfHuman.HatSubdiv16th01, LProfHuman.DrumDynContrast01]));
    Check(LProfTight.DrumMicroJitter01 < 0.25,
      Format('Tight machine must measure low DrumMicroJitter01 < 0.25 (got %.2f)', [LProfTight.DrumMicroJitter01]));
    Check(LProfHuman.DrumMicroJitter01 > LProfTight.DrumMicroJitter01 + 0.15,
      Format('Human groove jitter (%.2f) must exceed tight machine (%.2f) by > 0.15',
        [LProfHuman.DrumMicroJitter01, LProfTight.DrumMicroJitter01]));
    Check(LProfHuman.SnareLayback01 > LProfTight.SnareLayback01 + 0.25,
      Format('Human +13ms snare layback (%.2f) must clearly exceed tight machine (%.2f)',
        [LProfHuman.SnareLayback01, LProfTight.SnareLayback01]));
    Check(LProfHuman.HatSubdiv16th01 > LProfTight.HatSubdiv16th01 + 0.20,
      Format('Human 16th hats (%.2f) must clearly exceed 8th-only machine (%.2f)',
        [LProfHuman.HatSubdiv16th01, LProfTight.HatSubdiv16th01]));
    Check(LProfHuman.DrumDynContrast01 > LProfTight.DrumDynContrast01,
      Format('Human ghost+accent dynamic contrast (%.2f) must exceed flat machine (%.2f)',
        [LProfHuman.DrumDynContrast01, LProfTight.DrumDynContrast01]));
  finally
    LClipHuman.Free;
    LClipTight.Free;
  end;
end;

{ ============================================================================
  TEST 3: True Hi-Hat Choke Group (Closed Chokes Open, Preserves Bronze Crash)
  ============================================================================ }
procedure Test3HiHatChokeGroup;
const
  CSr = 48000;
var
  LSet: TPercussionSettings;
  LHat: TPercussionInstrument;

  function RenderTwoHits(const AVel0, AVel1: Integer; const AEnableChoke: Boolean): TAudioSamples;
  var
    LGraph: TBusGraph;
    LBus: array[0..0] of TBusSettings;
    LBind: TInstrumentStreamBindings;
    LOpts: TInstrumentStreamOptions;
    LStream: TInstrumentMusicStream;
    LF0, LF1: TChordFrame;
    LBlk: TAudioSamples;
    LTotal, LGap, LPos, LCopy, I: Integer;
  begin
    LTotal := CSr; // 1.0 s
    LGap := Round(CSr * 0.120); // 120 ms between hit 0 and hit 1
    Result := nil;
    SetLength(Result, LTotal);
    LBus[0] := DefaultBusSettings;
    LBus[0].Gain := 1.0;
    LGraph := TBusGraph.Create(CSr, LBus);
    LStream := nil;
    try
      SetLength(LBind, 1);
      LBind[0] := Default(TInstrumentStreamBinding);
      LBind[0].Instrument := LHat.Instrument;
      LBind[0].Bus := 0;
      LBind[0].MaximumTones := 1;
      LBind[0].GateFrames := SampleFramesFromSeconds(LSet.GateSeconds, CSr);
      if AEnableChoke then
      begin
        LBind[0].ChokeTriggerMaxVelocity := 78;
        LBind[0].ChokeExcludeMinVelocity := 115;
      end;
      LOpts := DefaultInstrumentStreamOptions(LTotal);
      LOpts.TailFrames := 0;
      LOpts.Seed := 5555;
      LStream := TInstrumentMusicStream.Create(LBind, LGraph, LOpts);

      SetLength(LF0, 1);
      LF0[0].Action := caAttack;
      SetLength(LF0[0].Tones, 1);
      LF0[0].Tones[0].Pitch := 42;
      LF0[0].Tones[0].Velocity := AVel0;
      LStream.AdmitFrame(LF0, LGap);

      LPos := 0;
      while (LPos < LTotal) and (not LStream.NeedsInput) and LStream.ReadSamples(1024, LBlk) do
      begin
        LCopy := Min(Length(LBlk) div 2, LTotal - LPos);
        for I := 0 to LCopy - 1 do
          Result[LPos + I] := 0.5 * (LBlk[2 * I] + LBlk[2 * I + 1]);
        Inc(LPos, LCopy);
      end;

      SetLength(LF1, 1);
      if AVel1 > 0 then
      begin
        LF1[0].Action := caAttack;
        SetLength(LF1[0].Tones, 1);
        LF1[0].Tones[0].Pitch := 42;
        LF1[0].Tones[0].Velocity := AVel1;
      end
      else
      begin
        LF1[0].Action := caRest;
        LF1[0].Tones := nil;
      end;
      LStream.AdmitFrame(LF1, LTotal - LGap);

      while (LPos < LTotal) and LStream.ReadSamples(1024, LBlk) do
      begin
        LCopy := Min(Length(LBlk) div 2, LTotal - LPos);
        for I := 0 to LCopy - 1 do
          Result[LPos + I] := 0.5 * (LBlk[2 * I] + LBlk[2 * I + 1]);
        Inc(LPos, LCopy);
      end;
    finally
      LStream.Free;
      LGraph.Free;
    end;
  end;

var
  LOpenSolo, LOpenChoked, LCrashSolo, LCrashPlusClosed: TAudioSamples;
  LRmsOpenSolo, LRmsOpenChoked, LChokeDropDb: Double;
  LRmsCrashSolo, LRmsCrashClosed, LCrashDiffDb: Double;
begin
  WriteLn('--- Test 3: True Hi-Hat Choke Group (Closed Chokes Open, Crash Rings Freely) ---');
  LSet := DefaultPercussionSettings(pkClosedHat, CSr);
  LSet.Character := pcLiveRock;
  LSet.GateSeconds := 0.10;
  LSet.ReleaseSeconds := 0.06;
  LHat := TPercussionInstrument.Create(CSr, LSet);
  try
    LOpenSolo := RenderTwoHits(105, 0, True);
    LOpenChoked := RenderTwoHits(105, 60, True);
    { Measure open-hat tail in 175..280 ms (55 ms after closed-hat choke at 120 ms) }
    LRmsOpenSolo := WindowRms(LOpenSolo, Round(CSr * 0.175), Round(CSr * 0.280));
    LRmsOpenChoked := WindowRms(LOpenChoked, Round(CSr * 0.175), Round(CSr * 0.280));
    LChokeDropDb := 20.0 * Log10(Max(1E-7, LRmsOpenSolo) / Max(1E-7, LRmsOpenChoked));

    LCrashSolo := RenderTwoHits(122, 0, True);
    LCrashPlusClosed := RenderTwoHits(122, 60, True);
    { Measure bronze crash tail in 240..550 ms (120 ms after closed hat at 120 ms) }
    LRmsCrashSolo := WindowRms(LCrashSolo, Round(CSr * 0.240), Round(CSr * 0.550));
    LRmsCrashClosed := WindowRms(LCrashPlusClosed, Round(CSr * 0.240), Round(CSr * 0.550));
    LCrashDiffDb := Abs(20.0 * Log10(Max(1E-7, LRmsCrashClosed) / Max(1E-7, LRmsCrashSolo)));

    WriteLn(Format('  3A Open Hat Tail: unchoked=%.5f choked=%.5f -> drop=%.1f dB',
      [LRmsOpenSolo, LRmsOpenChoked, LChokeDropDb]));
    WriteLn(Format('  3B Crash Tail:    solo=%.5f +closedHat=%.5f -> diff=%.2f dB',
      [LRmsCrashSolo, LRmsCrashClosed, LCrashDiffDb]));
    Check(LChokeDropDb >= 15.0,
      Format('Closed hat must choke open hat tail by >= 15 dB (got %.1f dB)', [LChokeDropDb]));
    Check((LRmsCrashClosed > 0.002) and (LCrashDiffDb <= 1.5),
      Format('Closed hat must NOT choke active bronze crash (diff=%.2f dB, rms=%.5f)',
        [LCrashDiffDb, LRmsCrashClosed]));
  finally
    LHat.Free;
  end;
end;

{ ============================================================================
  TEST 4: Multi-Tier Percussion (Rock & Studio) + Physical Toms (48/45/41)
  ============================================================================ }
procedure Test4MultiTierPercussionAndToms;
const
  CSr = 48000;
var
  LChar: TPercussionCharacter;
  LSet: TPercussionSettings;
  LSnare, LHat: TPercussionInstrument;
  LGhost, LBackbeat, LRim, LTomHi, LTomMid, LTomFloor: TAudioSamples;
  LClosed, LRide, LOpen, LCrash: TAudioSamples;
  LCentHi, LCentMid, LCentFloor: Double;
  LTailClosed, LTailRide, LTailOpen, LTailCrash: Double;
begin
  WriteLn('--- Test 4: Multi-Tier Snare/Hat (pcLiveRock & pcRichStudio) & Tom Keys 48/45/41 ---');
  for LChar in [pcLiveRock, pcRichStudio] do
  begin
    LSet := DefaultPercussionSettings(pkSnare, CSr);
    LSet.Character := LChar;
    LSnare := TPercussionInstrument.Create(CSr, LSet);
    try
      LGhost := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 38, 48, Round(CSr * 0.35));
      LBackbeat := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 38, 96, Round(CSr * 0.35));
      LRim := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 38, 122, Round(CSr * 0.35));
      LTomHi := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 48, 96, Round(CSr * 0.40));
      LTomMid := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 45, 96, Round(CSr * 0.40));
      LTomFloor := RenderOneShotMono(LSnare, LSet.GateSeconds, CSr, 41, 96, Round(CSr * 0.40));

      LCentHi := ComputeCentroidHz(LTomHi, CSr);
      LCentMid := ComputeCentroidHz(LTomMid, CSr);
      LCentFloor := ComputeCentroidHz(LTomFloor, CSr);
      WriteLn(Format('  4A Char=%d Snare RMS: ghost=%.4f crack=%.4f rim=%.4f | Toms Hz: Hi=%.0f Mid=%.0f Floor=%.0f',
        [Ord(LChar), WindowRms(LGhost, 0, 4800), WindowRms(LBackbeat, 0, 4800), WindowRms(LRim, 0, 4800),
         LCentHi, LCentMid, LCentFloor]));
      Check(WindowRms(LGhost, 0, 4800) < WindowRms(LBackbeat, 0, 4800) * 0.65,
        'Ghost snare must be clearly softer than center backbeat');
      Check(WindowRms(LRim, 0, 4800) > WindowRms(LBackbeat, 0, 4800),
        'Rimshot accent must exceed standard backbeat');
      Check((LCentHi > LCentMid + 15.0) and (LCentMid > LCentFloor + 15.0),
        Format('Tom pitch cascade must descend Hi(%.0f) > Mid(%.0f) > Floor(%.0f)',
          [LCentHi, LCentMid, LCentFloor]));
    finally
      LSnare.Free;
    end;

    LSet := DefaultPercussionSettings(pkClosedHat, CSr);
    LSet.Character := LChar;
    LSet.GateSeconds := 0.10;
    LSet.ReleaseSeconds := 0.05;
    LHat := TPercussionInstrument.Create(CSr, LSet);
    try
      LClosed := RenderOneShotMono(LHat, LSet.GateSeconds, CSr, 42, 62, CSr);
      LRide := RenderOneShotMono(LHat, LSet.GateSeconds, CSr, 42, 88, CSr);
      LOpen := RenderOneShotMono(LHat, LSet.GateSeconds, CSr, 42, 105, CSr);
      LCrash := RenderOneShotMono(LHat, LSet.GateSeconds, CSr, 42, 122, CSr);
      LTailClosed := WindowRms(LClosed, Round(CSr * 0.12), Round(CSr * 0.35));
      LTailRide := WindowRms(LRide, Round(CSr * 0.12), Round(CSr * 0.35));
      LTailOpen := WindowRms(LOpen, Round(CSr * 0.12), Round(CSr * 0.35));
      LTailCrash := WindowRms(LCrash, Round(CSr * 0.35), Round(CSr * 0.80));
      WriteLn(Format('  4B Char=%d Hat Tails: closed=%.5f ride=%.5f open=%.5f crashLate=%.5f',
        [Ord(LChar), LTailClosed, LTailRide, LTailOpen, LTailCrash]));
      Check(LTailClosed < LTailOpen * 0.25,
        'Closed hi-hat must stay tight (< 25% of open-hat tail)');
      Check(LTailRide > LTailClosed * 2.0,
        'Ride bow tier must ring longer than tight closed hi-hat');
      Check(LTailCrash > LTailClosed * 8.0,
        'Hammered bronze crash must ring dramatically longer than closed hi-hat');
    finally
      LHat.Free;
    end;
  end;
end;

{ ============================================================================
  TEST 5: Flat-Smear Density Conservation (Exact music-1796409207121-548243)
  ============================================================================ }
procedure Test5FlatSmearDensityConservation;
const
  CSr = 48000;
  CKickSmeared: array[0..7] of Double = (0.47, 0.38, 0.36, 0.41, 0.44, 0.35, 0.34, 0.41);
  CSnareSmeared: array[0..7] of Double = (0.32, 0.25, 0.41, 0.28, 0.30, 0.24, 0.37, 0.23);
  CHatSmeared: array[0..7] of Double = (0.38, 0.29, 0.32, 0.26, 0.35, 0.25, 0.32, 0.22);
var
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LPattern: TPitchPattern;
  LStarter: TInstrumentalStarter;
  LDesign: TJSONObject;
  LMix: TStemMixRecipe;
  LGraph: TBusGraph;
  LInsts: array[0..2] of TRecipeInstrument;
  LRoles: TInstrumentalRoles;
  LDrums: TPercussionDefinitions;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LPlan: TProductionPlan;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  I, S, LBarCount, LFillBigCount, LFillLightCount: Integer;
  LHitsPerBar, LPeakMaster, LPeakSnare, LPeakHat: Double;
  LSnarePeaks: array[0..63] of Double;
  LCellFrames, LFramePos, LBinIdx: Int64;
  LSnareMean, LSnareVar, LSnareCv: Double;
  LActiveSnareBins: Integer;
begin
  WriteLn('--- Test 5: Flat-Smear Density Conservation (music-1796409207121-548243 Repro) ---');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Brightness01 := 0.42;
  LProf.SubWeight01 := 0.32;
  LProf.SpaceTail01 := 0.46;
  LProf.StereoWidth01 := 0.56;
  LProf.Grit01 := 0.62;
  LProf.Punch01 := 0.55;
  LProf.SubBeatDrive01 := 0.36;
  LProf.BassPulse01 := 0.45;
  LProf.GuitarFuzz01 := 0.72;
  LProf.CymbalWash01 := 0.44;
  LProf.DrumPresence01 := 0.65;
  LProf.DynamicRange01 := 0.38;
  LProf.SwingRatio01 := 0.14;
  LProf.DrumMicroJitter01 := 0.58;
  LProf.SnareLayback01 := 0.48;
  LProf.HatSubdiv16th01 := 0.34;
  LProf.DrumDynContrast01 := 0.66;
  LProf.PulseSubdivision := 2;
  LProf.TimbreFamily := atfRockGuitar;

  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 1599;
  LCorp.HasLearnedGroove := True;
  LCorp.ArcWeights[SL_ARC_PULSE] := 0.50;
  LCorp.ArcWeights[SL_ARC_LIFT] := 0.25;
  LCorp.ArcWeights[SL_ARC_PEAK] := 0.25;
  LCorp.TexWeights[SL_TEX_POWER_RIFF] := 0.60;
  LCorp.TexWeights[SL_TEX_PALM_CHUG] := 0.40;
  for S := 0 to 7 do
  begin
    LCorp.DrumStepProb[0, S] := CKickSmeared[S];
    LCorp.DrumStepProb[1, S] := CSnareSmeared[S];
    LCorp.DrumStepProb[2, S] := CHatSmeared[S];
    { Exact flat compressed velocity range 0.65..0.78 from music-1796409207121-548243 }
    LCorp.DrumStepVel[0, S] := 0.70 + 0.06 * Ord((S and 1) = 0);
    LCorp.DrumStepVel[1, S] := 0.67 + 0.09 * Ord(S in [2, 6]);
    LCorp.DrumStepVel[2, S] := 0.66 + 0.08 * Ord((S and 1) = 0);
    LCorp.BassStepProb[S] := 0.45;
    LCorp.ChordStepProb[S] := 0.42;
  end;
  LCorp.AvgDrumHits := 7.95;

  SetLength(LPattern, 8);
  for I := 0 to 7 do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 52 + (I div 2) * 3;
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  LStarter := TInstrumentalStarter.Create(0, False, LPattern);
  LDesign := StudioAdaptiveSoundDesign('', LProf, 454545, 'picked-rock-bass', 'crunch-guitar', 'fuzz-guitar', CSr);
  LGraph := nil;
  LStream := nil;
  LInsts[0] := nil; LInsts[1] := nil; LInsts[2] := nil;
  try
    LMix := DecodeStudioMixRecipe(LDesign.Objects['mix'], CSr);
    LGraph := CreateStemMixGraph(LMix, CSr);
    LRoles := LStarter.CopyRoles;
    for I := 0 to 2 do
    begin
      LInsts[I] := TRecipeInstrument.Create(
        DecodeStudioInstrumentRecipe(LDesign.Arrays['instruments'].Objects[I]), CSr);
      LRoles[I].Instrument := LInsts[I].Instrument;
      LRoles[I].OutputBus := I;
    end;
    LDrums := LStarter.CopyPercussion(CSr);
    ApplyAdaptivePercussionProfile(LDrums, LProf, CSr, 'crunch-guitar', 'fuzz-guitar');

    LOpts := DefaultInstrumentalStreamOptions(CSr * 28); // ~16 bars @ 132 BPM
    LOpts.TempoMicroseconds := 454545;
    LOpts.TailFrames := CSr;
    LOpts.Seed := 548243;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LProf;
    LOpts.LearnedProduction := LCorp;

    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LRoles, LDrums,
      LGraph, LOpts, LStarter.ContextModel);
    LPlan := LStream.CopyProductionPlan;
    LBarCount := Max(1, LPlan.BarCount);
    LFillBigCount := 0;
    LFillLightCount := 0;
    for I := 0 to High(LPlan.Bars) do
    begin
      if LPlan.Bars[I].DrumPhrase = dprFillBig then Inc(LFillBigCount);
      if LPlan.Bars[I].DrumPhrase = dprFillLight then Inc(LFillLightCount);
    end;

    LPeakMaster := 0.0;
    LPeakSnare := 0.0;
    LPeakHat := 0.0;
    for I := 0 to 63 do LSnarePeaks[I] := 0.0;
    LCellFrames := Max(1, Round(CSr * 0.227));
    LFramePos := 0;
    while LStream.ReadOutputs(2048, [6, 0, 1, 2, 3, 4, 5], LBlk, LTaps) do
    begin
      for I := 0 to (Length(LBlk) div 2) - 1 do
      begin
        LPeakMaster := Max(LPeakMaster, Max(Abs(LBlk[2 * I]), Abs(LBlk[2 * I + 1])));
        LPeakSnare := Max(LPeakSnare, Max(Abs(LTaps[5][2 * I]), Abs(LTaps[5][2 * I + 1])));
        LPeakHat := Max(LPeakHat, Max(Abs(LTaps[6][2 * I]), Abs(LTaps[6][2 * I + 1])));
        LBinIdx := (LFramePos + I) div LCellFrames;
        if (LBinIdx >= 0) and (LBinIdx < 64) then
          LSnarePeaks[LBinIdx] := Max(LSnarePeaks[LBinIdx],
            Max(Abs(LTaps[5][2 * I]), Abs(LTaps[5][2 * I + 1])));
      end;
      Inc(LFramePos, Length(LBlk) div 2);
    end;

    LHitsPerBar := LStream.PercussionHits / Max(1.0, LStream.TotalCells / 8.0);
    LSnareMean := 0.0;
    LActiveSnareBins := 0;
    for I := 0 to 63 do
      if LSnarePeaks[I] > 0.025 then
      begin
        LSnareMean := LSnareMean + LSnarePeaks[I];
        Inc(LActiveSnareBins);
      end;
    if LActiveSnareBins > 1 then
    begin
      LSnareMean := LSnareMean / LActiveSnareBins;
      LSnareVar := 0.0;
      for I := 0 to 63 do
        if LSnarePeaks[I] > 0.025 then
          LSnareVar := LSnareVar + Sqr(LSnarePeaks[I] - LSnareMean);
      LSnareCv := Sqrt(LSnareVar / LActiveSnareBins) / Max(1E-6, LSnareMean);
    end
    else
      LSnareCv := 0.0;

    WriteLn(Format('  5A Flat-Smear Rescue: %.2f hits/bar (%d hits / %d bars) | FillLight=%d FillBig=%d | SnareCV=%.2f | Peaks(M=%.3f Sn=%.3f Ht=%.3f)',
      [LHitsPerBar, LStream.PercussionHits, LBarCount, LFillLightCount, LFillBigCount, LSnareCv, LPeakMaster, LPeakSnare, LPeakHat]));
    Check((LHitsPerBar >= 6.0) and (LHitsPerBar <= 14.5),
      Format('Flat-smear density rescue must stay in 6..14.5 hits/bar instead of 22.2! (got %.2f)', [LHitsPerBar]));
    Check((LFillLightCount + LFillBigCount) >= 2,
      Format('16-bar rock plan must schedule phrase turnarounds (FillLight=%d, FillBig=%d)',
        [LFillLightCount, LFillBigCount]));
    Check(LSnareCv >= 0.22,
      Format('Snare stem must exhibit real ghost/backbeat/tom velocity contrast CV >= 0.22 (got %.2f)', [LSnareCv]));
    Check(LPeakMaster <= 0.96,
      Format('Master bus must stay unclipped (peak=%.3f)', [LPeakMaster]));
  finally
    LStream.Free;
    LGraph.Free;
    for I := 0 to 2 do LInsts[I].Free;
    LStarter.Free;
    LDesign.Free;
  end;
end;

{ ============================================================================
  TEST 6: .pysg & AcousticProfile JSON Round-Trip + Legacy Backward Compat
  ============================================================================ }
procedure Test6CodecRoundTripAndLegacyFallback;
var
  LProf, LProfDec, LProfLeg: TAcousticProfile;
  LCorp, LCorpDec, LCorpLeg: TLearnedProductionCorpus;
  LObj, LLegObj: TJSONObject;
  LFailed: Boolean;
begin
  WriteLn('--- Test 6: AcousticProfile & ProductionCorpus JSON Round-Trip + Legacy .pysg ---');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumMicroJitter01 := 0.62;
  LProf.SnareLayback01 := 0.48;
  LProf.HatSubdiv16th01 := 0.37;
  LProf.DrumDynContrast01 := 0.74;

  LObj := EncodeStudioAcousticProfile(LProf);
  try
    LProfDec := DecodeStudioAcousticProfile(LObj);
    Check(Abs(LProfDec.DrumMicroJitter01 - 0.62) < 0.005, 'Round-trip drum_micro_jitter');
    Check(Abs(LProfDec.SnareLayback01 - 0.48) < 0.005, 'Round-trip snare_layback');
    Check(Abs(LProfDec.HatSubdiv16th01 - 0.37) < 0.005, 'Round-trip hat_subdiv_16th');
    Check(Abs(LProfDec.DrumDynContrast01 - 0.74) < 0.005, 'Round-trip drum_dyn_contrast');
    { Remove v8 groove keys to simulate legacy .pysg }
    LObj.Delete('drum_micro_jitter');
    LObj.Delete('snare_layback');
    LObj.Delete('hat_subdiv_16th');
    LObj.Delete('drum_dyn_contrast');
    LProfLeg := DecodeStudioAcousticProfile(LObj);
    Check(Abs(LProfLeg.DrumMicroJitter01 - 0.25) < 0.005, 'Legacy default drum_micro_jitter');
    Check(Abs(LProfLeg.SnareLayback01 - 0.25) < 0.005, 'Legacy default snare_layback');
    Check(Abs(LProfLeg.HatSubdiv16th01 - 0.15) < 0.005, 'Legacy default hat_subdiv_16th');
    Check(Abs(LProfLeg.DrumDynContrast01 - 0.50) < 0.005, 'Legacy default drum_dyn_contrast');
  finally
    LObj.Free;
  end;

  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 24;
  LCorp.HasLearnedGroove := True;
  LCorp.DrumStepProb[0, 0] := 0.90; LCorp.DrumStepProb[0, 4] := 0.85;
  LCorp.DrumStepProb[1, 2] := 0.92; LCorp.DrumStepProb[1, 6] := 0.95;
  LCorp.DrumGhostProb[1, 5] := 0.44;
  LCorp.DrumBarDensity[0] := 2.40;
  LCorp.DrumBarDensity[1] := 2.35;
  LCorp.DrumBarDensity[2] := 5.80;
  SetLength(LCorp.DrumPatterns, 2);
  LCorp.DrumPatterns[0] := Default(TLearnedDrumPattern);
  LCorp.DrumPatterns[0].Steps[0, 0] := 112;
  LCorp.DrumPatterns[0].Steps[1, 2] := 100;
  LCorp.DrumPatterns[0].Steps[1, 5] := 44;
  LCorp.DrumPatterns[0].IsFill := False;
  LCorp.DrumPatterns[0].Energy01 := 0.62;
  LCorp.DrumPatterns[0].Weight := 0.72;
  LCorp.DrumPatterns[0].HitCount := 9;
  LCorp.DrumPatterns[1] := Default(TLearnedDrumPattern);
  LCorp.DrumPatterns[1].Steps[1, 6] := 104;
  LCorp.DrumPatterns[1].Steps[1, 7] := 114;
  LCorp.DrumPatterns[1].IsFill := True;
  LCorp.DrumPatterns[1].Energy01 := 0.91;
  LCorp.DrumPatterns[1].Weight := 0.28;
  LCorp.DrumPatterns[1].HitCount := 13;

  LObj := EncodeLearnedProductionCorpus(LCorp);
  try
    LCorpDec := DecodeLearnedProductionCorpus(LObj);
    Check(Abs(LCorpDec.DrumGhostProb[1, 5] - 0.44) < 0.002, 'Round-trip drum_ghost_prob');
    Check(Abs(LCorpDec.DrumBarDensity[2] - 5.80) < 0.01, 'Round-trip drum_bar_density');
    Check((Length(LCorpDec.DrumPatterns) = 2) and (LCorpDec.DrumPatterns[0].Steps[1, 5] = 44) and
          LCorpDec.DrumPatterns[1].IsFill and (LCorpDec.DrumPatterns[1].HitCount = 13),
      'Round-trip drum_patterns[]');
    Check((LCorpDec.DrumPatterns[0].Example.SourceId = '') and
      (LObj.Arrays['drum_patterns'].Objects[0].Find('bar_source_v1') = nil),
      'Legacy patterns have no inferred recording');
    { Legacy .pysg without drum_bar_density / drum_patterns must derive density cleanly }
    LLegObj := TJSONObject(LObj.Clone);
    try
      LLegObj.Delete('drum_ghost_prob');
      LLegObj.Delete('drum_bar_density');
      LLegObj.Delete('drum_patterns');
      LCorpLeg := DecodeLearnedProductionCorpus(LLegObj);
      Check(Abs(LCorpLeg.DrumBarDensity[0] - 1.75) < 0.01,
        Format('Legacy derived Kick density must equal Sum(DrumStepProb)=1.75 (got %.2f)',
          [LCorpLeg.DrumBarDensity[0]]));
      Check(Length(LCorpLeg.DrumPatterns) = 0, 'Legacy drum_patterns empty');
    finally
      LLegObj.Free;
    end;
  finally
    LObj.Free;
  end;
  SetLength(LCorp.DrumPatterns, 1);
  LCorp.DrumPatterns[0] := Default(TLearnedDrumPattern);
  with LCorp.DrumPatterns[0] do
  begin
    KitUnknown := True;
    Example.SourceId := StringOfChar('a', 64);
    Example.SampleRate := 48000;
    Example.FirstFrame := 5000000000;
    Example.EndFrame := 5000144000;
    ChordSteps[1] := 83;
    ChordAttacks[1].Level := 120000;
    ChordReleases[1] := 74;
  end;
  LObj := EncodeLearnedProductionCorpus(LCorp);
  try
    LCorpDec := DecodeLearnedProductionCorpus(LObj);
    with LCorpDec.DrumPatterns[0] do
      Check(KitUnknown and not HasObservedKit(LCorpDec) and (ChordSteps[1] = 83) and
        (ChordAttacks[1].Level = 120000) and (ChordReleases[1] = 74), 'Unknown kit round trip');
    with LCorpDec.DrumPatterns[0].Example do
      Check((SourceId = LCorp.DrumPatterns[0].Example.SourceId) and (SampleRate = 48000) and
        (FirstFrame = 5000000000) and (EndFrame = 5000144000), 'Groove source uses absolute frames');
    LObj.Arrays['drum_patterns'].Objects[0].Arrays['steps'].Arrays[1].Integers[3] := 116;
    LFailed := False;
    try
      LCorpDec := DecodeLearnedProductionCorpus(LObj);
    except
      on E: EAudio do LFailed := True;
    end;
    Check(LFailed, 'Unknown kit cannot also claim a snare hit');
    LObj.Arrays['drum_patterns'].Objects[0].Arrays['steps'].Arrays[1].Integers[3] := 0;
    LObj.Arrays['drum_patterns'].Objects[0].Objects['bar_source_v1'].Int64s['end_frame'] := 5000000000;
    LFailed := False;
    try
      LCorpDec := DecodeLearnedProductionCorpus(LObj);
    except
      on E: EAudio do LFailed := True;
    end;
    Check(LFailed, 'Reject a groove source with an empty frame interval');
  finally
    LObj.Free;
  end;
  WriteLn('  OK: Codecs & legacy .pysg fallback verified.');
end;

begin
  try
    Test1AdaptiveBeatPhaseTracker;
    Test2MicroGrooveDsp;
    Test3HiHatChokeGroup;
    Test4MultiTierPercussionAndToms;
    Test5FlatSmearDensityConservation;
    Test6CodecRoundTripAndLegacyFallback;
    WriteLn(Format('PASS: pythian.tests.drum.realism (%d checks passed across all 6 suites)', [GChecks]));
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
