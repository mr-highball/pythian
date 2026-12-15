(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian_tests_articulation_parity;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.hash,
  pythian.synth,
  pythian.oscillator,
  pythian.envelope,
  pythian.filter,
  pythian.instrument,
  pythian.bus,
  pythian.chord,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.music.stream;

const
  CSampleRate = 48000;
  CCellFrames = 6000; { 125 ms at 48 kHz }
  CCellCount = 8;
  CMusicFrames = CCellFrames * CCellCount; { 48000 frames = 1.000 s }
  CTailFrames = 4096;
  CTotalFrames = CMusicFrames + CTailFrames;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACondition: Boolean; const AName: String);
begin
  if ACondition then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AName);
  end;
end;

function MakeTestVoice(const AReleaseSec, ACutoffHz, AGain: Double;
  const AShape: TWaveShape): TSynthVoice;
begin
  Result := DefaultSynthVoice;
  Result.Shape := AShape;
  Result.CutoffHz := ACutoffHz;
  Result.FilterKind := fkLowPass;
  Result.FilterModel := vfmOnePole;
  Result.Gain := AGain;
  Result.Pan := 0.0;
  Result.Envelope.AttackSeconds := 0.004;
  Result.Envelope.DecaySeconds := 0.040;
  Result.Envelope.SustainLevel := 0.72;
  Result.Envelope.ReleaseSeconds := AReleaseSec;
end;

function MakeInstrument(const AVoice: TSynthVoice): TInstrument;
var
  LZones: TInstrumentZones;
begin
  SetLength(LZones, 1);
  LZones[0].MinimumKey := 0;
  LZones[0].MaximumKey := 127;
  LZones[0].MinimumVelocity := 1;
  LZones[0].MaximumVelocity := 127;
  LZones[0].Voice := AVoice;
  Result := TInstrument.Create(LZones);
end;

procedure BuildScoreCell(const AIdx: Integer; out AFrame: TChordFrame;
  out AExpr: TMusicalExpressions; out AGates: TMusicAttackGates);
var
  LTone: TChordTone;
begin
  SetLength(AFrame, 2);
  SetLength(AExpr, 2);
  SetLength(AGates, 2);
  AFrame[0] := Default(TChordVoice);
  AFrame[1] := Default(TChordVoice);
  AExpr[0] := DefaultMusicalExpression;
  AExpr[1] := DefaultMusicalExpression;
  AGates[0] := Default(TMusicAttackGate);
  AGates[1] := Default(TMusicAttackGate);

  { Voice 0: Sustained melodic voice (attacks, holds, legato join, rests, mid-cell gate, accents) }
  case AIdx of
    0:
      begin
        AFrame[0].Action := caAttack;
        SetLength(AFrame[0].Tones, 1);
        LTone.Pitch := 60;
        LTone.Velocity := 100;
        AFrame[0].Tones[0] := LTone;
        AExpr[0].VelocityPercent := 105;
        AExpr[0].GatePercent := 100;
        AGates[0] := MakeMusicAttackGate(CCellFrames * 2, 100, mgSustained);
        AGates[0].ToneHz[0] := 900;
        AGates[0].ToneHz[1] := 1450;
        AGates[0].ToneHz[2] := 1100;
        AGates[0].PitchCents[0] := -12;
        AGates[0].PitchCents[1] := 6;
        AGates[0].PitchCents[2] := 12;
        AGates[0].PitchCents[3] := 0;
        AGates[0].PitchCents[4] := -6;
      end;
    1:
      begin
        AFrame[0].Action := caHold;
        SetLength(AFrame[0].Tones, 1);
        AFrame[0].Tones[0].Pitch := 60;
        AFrame[0].Tones[0].Velocity := 100;
      end;
    2:
      begin
        { Legato connected note with micro-timing delay and 75% gate }
        AFrame[0].Action := caAttack;
        SetLength(AFrame[0].Tones, 1);
        AFrame[0].Tones[0].Pitch := 64;
        AFrame[0].Tones[0].Velocity := 96;
        AExpr[0].VelocityPercent := 90;
        AExpr[0].GatePercent := 75;
        AGates[0] := MakeMusicAttackGate(CCellFrames, 75, mgSustained);
        AGates[0].JoinPrevious := True;
        AGates[0].Timing.DelayFrames := 360;
      end;
    3:
      begin
        { Clean rest across block boundary }
        AFrame[0].Action := caRest;
      end;
    4:
      begin
        { Accented triad with chord strum and explicit 55% mid-span release }
        AFrame[0].Action := caAttack;
        SetLength(AFrame[0].Tones, 3);
        AFrame[0].Tones[0].Pitch := 60; AFrame[0].Tones[0].Velocity := 115;
        AFrame[0].Tones[1].Pitch := 64; AFrame[0].Tones[1].Velocity := 115;
        AFrame[0].Tones[2].Pitch := 67; AFrame[0].Tones[2].Velocity := 115;
        AExpr[0].VelocityPercent := 130;
        AExpr[0].GatePercent := 55;
        AGates[0] := MakeMusicAttackGate(CCellFrames * 2, 55, mgSustained);
        AGates[0].Timing.StrumStepFrames := 240;
      end;
    5:
      begin
        { Hold through explicit release tail }
        AFrame[0].Action := caHold;
        SetLength(AFrame[0].Tones, 3);
        AFrame[0].Tones[0].Pitch := 60; AFrame[0].Tones[0].Velocity := 115;
        AFrame[0].Tones[1].Pitch := 64; AFrame[0].Tones[1].Velocity := 115;
        AFrame[0].Tones[2].Pitch := 67; AFrame[0].Tones[2].Velocity := 115;
      end;
    6:
      begin
        { Soft quiet note for accent vs soft dynamic comparison }
        AFrame[0].Action := caAttack;
        SetLength(AFrame[0].Tones, 1);
        AFrame[0].Tones[0].Pitch := 62;
        AFrame[0].Tones[0].Velocity := 52;
        AExpr[0].VelocityPercent := 55;
        AExpr[0].GatePercent := 100;
        AGates[0] := MakeMusicAttackGate(CCellFrames, 100, mgSustained);
      end;
    7:
      begin
        AFrame[0].Action := caRest;
      end;
  end;

  { Voice 1: One-shot percussion voice with open-hat -> closed-hat choke & unchoked crash }
  case AIdx of
    0:
      begin
        AFrame[1].Action := caAttack;
        SetLength(AFrame[1].Tones, 1);
        AFrame[1].Tones[0].Pitch := 46;
        AFrame[1].Tones[0].Velocity := 106; { Open hat }
      end;
    2:
      begin
        AFrame[1].Action := caAttack;
        SetLength(AFrame[1].Tones, 1);
        AFrame[1].Tones[0].Pitch := 42;
        AFrame[1].Tones[0].Velocity := 72; { Closed hat chokes open hat }
      end;
    4:
      begin
        AFrame[1].Action := caAttack;
        SetLength(AFrame[1].Tones, 1);
        AFrame[1].Tones[0].Pitch := 42;
        AFrame[1].Tones[0].Velocity := 44; { Ghost hat }
      end;
    5:
      begin
        AFrame[1].Action := caAttack;
        SetLength(AFrame[1].Tones, 1);
        AFrame[1].Tones[0].Pitch := 49;
        AFrame[1].Tones[0].Velocity := 124; { Crash >= ChokeExcludeMinVelocity }
      end;
    6:
      begin
        AFrame[1].Action := caAttack;
        SetLength(AFrame[1].Tones, 1);
        AFrame[1].Tones[0].Pitch := 42;
        AFrame[1].Tones[0].Velocity := 70; { Closed hat must not cut ringing crash }
      end;
  else
    AFrame[1].Action := caRest;
  end;
end;

procedure RenderScore(const ABlockSize: Integer; const AExpressionDepth: Double;
  out AMaster, AVoice0, AVoice1: TAudioSamples; out AFramesOut: Integer);
var
  LMelInst, LPercInst: TInstrument;
  LBusCfg: array of TBusSettings;
  LGraph: TBusGraph;
  LBindings: TInstrumentStreamBindings;
  LOpts: TInstrumentStreamOptions;
  LStream: TInstrumentMusicStream;
  LFrame: TChordFrame;
  LExpr: TMusicalExpressions;
  LGates: TMusicAttackGates;
  LBlkMaster: TAudioSamples;
  LBlkOut: TBusSampleBlocks;
  LCellIdx, LPos, LBlkFrames, I: Integer;
begin
  LMelInst := MakeInstrument(MakeTestVoice(0.035, 2200.0, 0.34, wsSaw));
  LPercInst := MakeInstrument(MakeTestVoice(0.180, 6200.0, 0.24, wsNoise));
  LGraph := nil;
  LStream := nil;
  try
    SetLength(LBusCfg, 3);
    LBusCfg[0] := DefaultBusSettings; LBusCfg[0].Gain := 1.0; { Melodic }
    LBusCfg[1] := DefaultBusSettings; LBusCfg[1].Gain := 1.0; { Perc }
    LBusCfg[2] := DefaultBusSettings; LBusCfg[2].Gain := 1.0; { Master }
    LGraph := TBusGraph.Create(CSampleRate, LBusCfg);
    LGraph.AddSend(0, 2, stPostFader, 1.0, 0.0);
    LGraph.AddSend(1, 2, stPostFader, 1.0, 0.0);

    SetLength(LBindings, 2);
    LBindings[0] := Default(TInstrumentStreamBinding);
    LBindings[0].Instrument := LMelInst;
    LBindings[0].Bus := 0;
    LBindings[0].MaximumTones := 4;
    LBindings[0].GateFrames := 0;

    LBindings[1] := Default(TInstrumentStreamBinding);
    LBindings[1].Instrument := LPercInst;
    LBindings[1].Bus := 1;
    LBindings[1].MaximumTones := 4;
    LBindings[1].GateFrames := 4800;
    LBindings[1].ChokeTriggerMaxVelocity := 88;
    LBindings[1].ChokeExcludeMinVelocity := 120;

    LOpts := DefaultInstrumentStreamOptions(CMusicFrames);
    LOpts.TailFrames := CTailFrames;
    LOpts.Seed := 2026;
    LStream := TInstrumentMusicStream.Create(LBindings, LGraph, LOpts);
    LStream.SetMotionDepth(0, AExpressionDepth, AExpressionDepth, AExpressionDepth);

    SetLength(AMaster, CTotalFrames * 2);
    SetLength(AVoice0, CTotalFrames * 2);
    SetLength(AVoice1, CTotalFrames * 2);
    LPos := 0;
    LCellIdx := 0;
    while True do
    begin
      while LStream.NeedsInput and (LCellIdx < CCellCount) do
      begin
        BuildScoreCell(LCellIdx, LFrame, LExpr, LGates);
        LStream.AdmitFrame(LFrame, CCellFrames, nil, LExpr, LGates);
        Inc(LCellIdx);
      end;
      if not LStream.ReadOutputs(ABlockSize, [0, 1], LBlkMaster, LBlkOut) then
        Break;
      LBlkFrames := Length(LBlkMaster) div 2;
      for I := 0 to LBlkFrames * 2 - 1 do
      begin
        if (LPos * 2 + I) < Length(AMaster) then
        begin
          AMaster[LPos * 2 + I] := LBlkMaster[I];
          AVoice0[LPos * 2 + I] := LBlkOut[0][I];
          AVoice1[LPos * 2 + I] := LBlkOut[1][I];
        end;
      end;
      Inc(LPos, LBlkFrames);
    end;
    AFramesOut := LPos;
  finally
    LStream.Free;
    LGraph.Free;
    LPercInst.Free;
    LMelInst.Free;
  end;
end;

function WindowRms(const ASamples: TAudioSamples; const AStartFrame, AEndFrame: Integer): Double;
var
  I, LCount: Integer;
  LSum, LL, LR: Double;
begin
  LSum := 0.0;
  LCount := 0;
  for I := AStartFrame to AEndFrame - 1 do
  begin
    if I * 2 + 1 >= Length(ASamples) then Break;
    LL := ASamples[I * 2];
    LR := ASamples[I * 2 + 1];
    LSum := LSum + 0.5 * (LL * LL + LR * LR);
    Inc(LCount);
  end;
  if LCount = 0 then Exit(0.0);
  Result := Sqrt(LSum / LCount);
end;

function FirstActiveFrame(const ASamples: TAudioSamples;
  const AStartFrame, AEndFrame: Integer; const AThresh: Double): Integer;
var
  I: Integer;
begin
  for I := AStartFrame to AEndFrame - 1 do
  begin
    if I * 2 + 1 >= Length(ASamples) then Break;
    if (Abs(ASamples[I * 2]) >= AThresh) or (Abs(ASamples[I * 2 + 1]) >= AThresh) then
      Exit(I);
  end;
  Result := -1;
end;

function MaxAbsDiff(const A, B: TAudioSamples): Double;
var
  I: Integer;
  LD: Double;
begin
  Result := 0.0;
  if Length(A) <> Length(B) then Exit(999.0);
  for I := 0 to High(A) do
  begin
    LD := Abs(A[I] - B[I]);
    if LD > Result then Result := LD;
  end;
end;

function QuantizedPcmHash(const ASamples: TAudioSamples): String;
var
  LBytes: TAudioBytes;
  I, LQ: Integer;
  LV: Double;
begin
  SetLength(LBytes, Length(ASamples) * 2);
  for I := 0 to High(ASamples) do
  begin
    LV := ASamples[I];
    if LV > 1.0 then LV := 1.0
    else if LV < -1.0 then LV := -1.0;
    LQ := Round(LV * 32767.0);
    if LQ < -32768 then LQ := -32768
    else if LQ > 32767 then LQ := 32767;
    LBytes[I * 2] := Byte(LQ and $FF);
    LBytes[I * 2 + 1] := Byte((LQ shr 8) and $FF);
  end;
  Result := Sha256Bytes(LBytes);
end;

procedure RunParitySuite;
const
  CBlocks: array[0..3] of Integer = (128, 512, 1024, 2048);
var
  LMasterRef, LV0Ref, LV1Ref: TAudioSamples;
  LMasterBlk, LV0Blk, LV1Blk: TAudioSamples;
  LMasterByp, LV0Byp, LV1Byp: TAudioSamples;
  LFramesRef, LFramesBlk, LFramesByp, I: Integer;
  LDiffM, LDiff0, LDiff1, LDiffByp: Double;
  LRmsCell0, LRmsCell1, LRmsRestEnd, LRmsAccent, LRmsSoft, LRmsGateEnd: Double;
  LOnset0, LOnset2, LOnset4, LOnset6: Integer;
  LFitted: TMusicMicroTiming;
  LHashM, LHash0, LHash1: String;
begin
  { Verify portable micro-timing / pitch / tone interpolation primitives }
  LFitted := FitAttackTiming(Default(TMusicMicroTiming), 3, 6000, 3300);
  Check((LFitted.DelayFrames = 0) and (LFitted.StrumStepFrames = 0), 'FitAttackTiming neutral');
  Check(MusicAttackOffset(360, 240, 2, 3) = 840, 'MusicAttackOffset downstroke exact');
  Check(MusicAttackOffset(360, -240, 0, 3) = 840, 'MusicAttackOffset upstroke exact');

  { Reference render at block=2048 }
  RenderScore(2048, 1.0, LMasterRef, LV0Ref, LV1Ref, LFramesRef);
  Check(LFramesRef = CTotalFrames, 'Stream produces exact music + tail frame count');

  { Compare block sizes 128, 512, 1024 against 2048 for strict block-boundary invariance }
  for I := 0 to 2 do
  begin
    RenderScore(CBlocks[I], 1.0, LMasterBlk, LV0Blk, LV1Blk, LFramesBlk);
    Check(LFramesBlk = LFramesRef, Format('Block %d preserves exact frame count', [CBlocks[I]]));
    LDiffM := MaxAbsDiff(LMasterRef, LMasterBlk);
    LDiff0 := MaxAbsDiff(LV0Ref, LV0Blk);
    LDiff1 := MaxAbsDiff(LV1Ref, LV1Blk);
    Check((LDiffM < 1e-11) and (LDiff0 < 1e-11) and (LDiff1 < 1e-11),
      Format('Block %d matches block 2048 across legato/holds/rests/releases (maxDiff=%.3e)',
        [CBlocks[I], Max(LDiffM, Max(LDiff0, LDiff1))]));
  end;

  { Verify onset timing and articulation behavior on voice 0 }
  LOnset0 := FirstActiveFrame(LV0Ref, 0, CCellFrames, 0.001);
  LOnset2 := FirstActiveFrame(LV0Ref, CCellFrames * 2, CCellFrames * 3, 0.001);
  LOnset4 := FirstActiveFrame(LV0Ref, CCellFrames * 4, CCellFrames * 5, 0.001);
  LOnset6 := FirstActiveFrame(LV0Ref, CCellFrames * 6, CCellFrames * 7, 0.001);
  Check((LOnset0 >= 0) and (LOnset0 < 128), 'Cell 0 attack onset lands immediately');
  Check((LOnset4 >= CCellFrames * 4) and (LOnset4 < CCellFrames * 4 + 128),
    'Cell 4 accented chord onset lands at exact cell boundary');
  Check((LOnset6 >= CCellFrames * 6) and (LOnset6 < CCellFrames * 6 + 128),
    'Cell 6 soft attack onset lands at exact cell boundary');

  LRmsCell0 := WindowRms(LV0Ref, 1000, 5500);
  LRmsCell1 := WindowRms(LV0Ref, CCellFrames + 1000, CCellFrames * 2 - 500);
  LRmsRestEnd := WindowRms(LV0Ref, CCellFrames * 3 + 3000, CCellFrames * 4);
  LRmsAccent := WindowRms(LV0Ref, CCellFrames * 4 + 500, CCellFrames * 4 + 5500);
  LRmsGateEnd := WindowRms(LV0Ref, CCellFrames * 5 + 3000, CCellFrames * 6);
  LRmsSoft := WindowRms(LV0Ref, CCellFrames * 6 + 500, CCellFrames * 6 + 5500);

  Check(LRmsCell1 > LRmsCell0 * 0.45, 'Cell 1 held note sustains across cell boundary');
  Check(LRmsRestEnd < LRmsCell0 * 0.05, 'Cell 3 rest silences sustained voice cleanly');
  Check(LRmsAccent > LRmsSoft * 1.6, 'Accented chord is clearly louder than soft note');
  Check(LRmsGateEnd < LRmsAccent * 0.10, '55% mid-span gate releases cleanly before cell 5 end');

  { Verify expression bypass (depth=0) changes voice 0 while keeping voice 1 identical }
  RenderScore(512, 0.0, LMasterByp, LV0Byp, LV1Byp, LFramesByp);
  Check(LFramesByp = LFramesRef, 'Expression bypass preserves exact frame count');
  LDiffByp := MaxAbsDiff(LV0Ref, LV0Byp);
  Check(LDiffByp > 0.01, 'Expression depth=0 bypass produces measurable audible delta on voice 0');
  Check(MaxAbsDiff(LV1Ref, LV1Byp) < 1e-12, 'Expression bypass on voice 0 leaves voice 1 bit-identical');

  LHashM := QuantizedPcmHash(LMasterRef);
  LHash0 := QuantizedPcmHash(LV0Ref);
  LHash1 := QuantizedPcmHash(LV1Ref);
  WriteLn(Format('PARITY_ONSETS=%d,%d,%d,%d', [LOnset0, LOnset2, LOnset4, LOnset6]));
  WriteLn(Format('PARITY_RMS=%.4f,%.4f,%.4f,%.4f,%.4f,%.4f',
    [LRmsCell0, LRmsCell1, LRmsRestEnd, LRmsAccent, LRmsGateEnd, LRmsSoft]));
  WriteLn('PARITY_MASTER_SHA256=' + LHashM);
  WriteLn('PARITY_VOICE0_SHA256=' + LHash0);
  WriteLn('PARITY_VOICE1_SHA256=' + LHash1);
end;

begin
  RunParitySuite;
  WriteLn(Format('=== ARTICULATION PARITY SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then
    raise EAudio.Create('Articulation parity checks failed');
end.
