(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.universal.learner;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.wave,
  pythian.time,
  pythian.fourier,
  pythian.chord,
  pythian.pitch.track,
  pythian.music.pattern,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.instrument,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.percussion,
  pythian.effects.catalog,
  pythian.mix.recipe,
  pythian.bus,
  pythian.music.stream,
  pythian.music.decisions,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.musical.corpus,
  pythian.wfc.instrumental,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.wfc.percussion,
  pythian.tools.listen.assets,
  pythian.tools.studio.sounds,
  pythian.tools.studio.style.json,
  pythian.tools.studio.projects,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.playlist.learning,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.instrumental;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function NextRand01(var ASeed: Cardinal): Double;
begin
  ASeed := Cardinal((QWord(ASeed) * 1664525 + 1013904223) and $FFFFFFFF);
  Result := (ASeed and $FFFFFF) / 16777216.0;
end;

function MidiToHz(const AMidi: Integer): Double;
begin
  Result := 440.0 * Power(2.0, (AMidi - 69) / 12.0);
end;

procedure AddKick(var ASamples: TAudioSamples; const ASr, AStart: Integer; const AGain: Double);
var
  K, LLen: Integer;
  LT, LPhase, LFreq, LEnv, LSamp: Double;
begin
  LLen := Round(0.095 * ASr);
  LPhase := 0.0;
  for K := 0 to LLen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    { Clean studio sub-kick (112 Hz -> 48 Hz, smooth 3.5 ms attack) so its energy
      stays cleanly inside 0..200 Hz without mid-band 200..2000 Hz chirp bleed. }
    LFreq := 48.0 + 64.0 * Exp(-LT * 42.0);
    LPhase := LPhase + 2.0 * Pi * LFreq / ASr;
    LEnv := Exp(-LT * 32.0) * Min(1.0, LT / 0.0035);
    LSamp := AGain * LEnv * Sin(LPhase);
    ASamples[AStart + K] := ASamples[AStart + K] + ToFloat32(LSamp);
  end;
end;

procedure AddSnare(var ASamples: TAudioSamples; const ASr, AStart: Integer;
  const AGain: Double; var ASeed: Cardinal);
var
  K, LLen: Integer;
  LT, LBody, LNoise, LPrevHp, LPrevLp, LAlphaHp, LAlphaLp, LBand, LEnv: Double;
begin
  LLen := Round(0.080 * ASr);
  LPrevHp := 0.0;
  LPrevLp := 0.0;
  { Real studio snare body+crack spans 320..3400 Hz (dominant 200..2000 Hz body + crisp wire snap) }
  LAlphaHp := 1.0 - Exp(-2.0 * Pi * 340.0 / ASr);
  LAlphaLp := 1.0 - Exp(-2.0 * Pi * 3200.0 / ASr);
  for K := 0 to LLen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    LBody := Exp(-LT * 44.0) * (Sin(2.0 * Pi * 315.0 * LT) + 0.55 * Sin(2.0 * Pi * 610.0 * LT));
    LNoise := NextRand01(ASeed) * 2.0 - 1.0;
    LPrevHp := LPrevHp + LAlphaHp * (LNoise - LPrevHp);
    LBand := LNoise - LPrevHp;
    LPrevLp := LPrevLp + LAlphaLp * (LBand - LPrevLp);
    LEnv := Exp(-LT * 36.0) * Min(1.0, LT / 0.0012);
    ASamples[AStart + K] := ASamples[AStart + K] +
      ToFloat32(AGain * (0.48 * LBody + 1.15 * LEnv * LPrevLp));
  end;
end;

procedure AddHat(var ASamples: TAudioSamples; const ASr, AStart: Integer;
  const AGain: Double; var ASeed: Cardinal);
var
  K, LLen: Integer;
  LT, LNoise, LPrevN, LHigh, LEnv: Double;
begin
  LLen := Round(0.045 * ASr);
  LPrevN := 0.0;
  for K := 0 to LLen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    LNoise := NextRand01(ASeed) * 2.0 - 1.0;
    LHigh := LNoise - LPrevN;
    LPrevN := LNoise;
    LEnv := Exp(-LT * 80.0) * Min(1.0, LT / 0.001);
    ASamples[AStart + K] := ASamples[AStart + K] + ToFloat32(AGain * LEnv * LHigh * 0.65);
  end;
end;

procedure AddSustainedBass(var ASamples: TAudioSamples; const ASr, AStart, ALen: Integer;
  const AFreqHz, AGain: Double);
var
  K: Integer;
  LT, LFade, LDur: Double;
begin
  if ALen <= 0 then Exit;
  LDur := ALen / ToFloat64(ASr);
  for K := 0 to ALen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    LFade := Min(1.0, LT / 0.015) * Min(1.0, (LDur - LT) / 0.020);
    ASamples[AStart + K] := ASamples[AStart + K] +
      ToFloat32(AGain * LFade * (0.86 * Sin(2.0 * Pi * AFreqHz * LT) +
                              0.14 * Sin(4.0 * Pi * AFreqHz * LT)));
  end;
end;

procedure AddPulsedBass(var ASamples: TAudioSamples; const ASr, AStart, ALen: Integer;
  const AFreqHz, AGain: Double);
var
  K: Integer;
  LT, LEnv: Double;
begin
  for K := 0 to ALen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    LEnv := Exp(-LT * 18.0) * Min(1.0, LT / 0.003);
    ASamples[AStart + K] := ASamples[AStart + K] +
      ToFloat32(AGain * LEnv * (0.68 * Sin(2.0 * Pi * AFreqHz * LT) +
                             0.24 * Sin(4.0 * Pi * AFreqHz * LT) +
                             0.12 * Sin(6.0 * Pi * AFreqHz * LT)));
  end;
end;

procedure AddWarmChord(var ASamples: TAudioSamples; const ASr, AStart, ALen: Integer;
  const AMidis: array of Integer; const AGain: Double;
  const AH2: Double = 0.28; const AH3: Double = 0.10);
var
  K, M: Integer;
  LT, LDur, LEnv, LSum, LF: Double;
begin
  if (ALen <= 0) or (Length(AMidis) = 0) then Exit;
  LDur := ALen / ToFloat64(ASr);
  for K := 0 to ALen - 1 do
  begin
    if (AStart + K < 0) or (AStart + K >= Length(ASamples)) then Continue;
    LT := K / ToFloat64(ASr);
    LEnv := Min(1.0, LT / 0.035) * Min(1.0, (LDur - LT) / 0.035) * (0.58 + 0.42 * Exp(-LT * 2.0));
    LSum := 0.0;
    for M := 0 to High(AMidis) do
    begin
      LF := MidiToHz(AMidis[M]);
      LSum := LSum + Sin(2.0 * Pi * LF * LT) +
        AH2 * Sin(4.0 * Pi * LF * LT) +
        AH3 * Sin(6.0 * Pi * LF * LT);
    end;
    ASamples[AStart + K] := ASamples[AStart + K] + ToFloat32(AGain * LEnv * LSum / Length(AMidis));
  end;
end;

procedure NormalizePeak(var ASamples: TAudioSamples; const ATargetPeak: Double);
var
  I: Integer;
  LPeak, LScale: Double;
begin
  LPeak := 0.0;
  for I := 0 to High(ASamples) do
    if Abs(ASamples[I]) > LPeak then LPeak := Abs(ASamples[I]);
  if LPeak > ATargetPeak then
  begin
    LScale := ATargetPeak / LPeak;
    for I := 0 to High(ASamples) do
      ASamples[I] := ToFloat32(ASamples[I] * LScale);
  end;
end;

procedure RenderGrooveSegment(var ASamples: TAudioSamples; const ASr: Integer;
  const AStartSec, AEndSec, ABpm: Double; const AHalfTime, ADriveBass: Boolean;
  const ASwingRatio: Double; const AGainScale: Double; var ASeed: Cardinal);
const
  CChords: array[0..3, 0..2] of Integer = (
    (57, 60, 64), // Am
    (53, 57, 60), // F
    (60, 64, 67), // C
    (55, 59, 62)  // G
  );
  CBass: array[0..3] of Integer = (45, 41, 48, 43);
var
  LStepSec, LBarSec, LT, LBarT, LStepT, LSwingDelay: Double;
  LBarIdx, S, LFrame, LStepFrames, LBarFrames, LChordIdx: Integer;
  LMidis: array[0..2] of Integer;
begin
  LStepSec := 30.0 / ABpm; // 1 eighth-note cell
  LBarSec := LStepSec * 8.0;
  LStepFrames := Round(LStepSec * ASr);
  LBarFrames := Round(LBarSec * ASr);
  LT := AStartSec;
  LBarIdx := 0;
  while LT < AEndSec - 0.02 do
  begin
    LBarT := LT;
    LChordIdx := LBarIdx mod 4;
    LMidis[0] := CChords[LChordIdx, 0];
    LMidis[1] := CChords[LChordIdx, 1];
    LMidis[2] := CChords[LChordIdx, 2];

    LFrame := Round(LBarT * ASr);
    if LBarT + LBarSec <= AEndSec + 0.1 then
      AddWarmChord(ASamples, ASr, LFrame, LBarFrames, LMidis, 0.16 * AGainScale);

    if not ADriveBass then
      AddSustainedBass(ASamples, ASr, LFrame, LBarFrames, MidiToHz(CBass[LChordIdx]), 0.17 * AGainScale);

    for S := 0 to 7 do
    begin
      LSwingDelay := 0.0;
      if (S and 1) = 1 then
        LSwingDelay := ASwingRatio * (LStepSec * 0.3333);
      LStepT := LBarT + S * LStepSec + LSwingDelay;
      if LStepT >= AEndSec then Break;
      LFrame := Round(LStepT * ASr);

      if ADriveBass then
      begin
        { Driving 8th-note melodic/rock bassline (root-5th-root-3rd-root-5th-4th-5th) }
        case S of
          0, 2, 4: AddPulsedBass(ASamples, ASr, LFrame, Round(LStepFrames * 0.72),
            MidiToHz(CBass[LChordIdx]), 0.36 * AGainScale);
          1, 5, 7: AddPulsedBass(ASamples, ASr, LFrame, Round(LStepFrames * 0.72),
            MidiToHz(CBass[LChordIdx] + 7), 0.36 * AGainScale);
          3: AddPulsedBass(ASamples, ASr, LFrame, Round(LStepFrames * 0.72),
            MidiToHz(CBass[LChordIdx] + 3), 0.36 * AGainScale);
        else
          AddPulsedBass(ASamples, ASr, LFrame, Round(LStepFrames * 0.72),
            MidiToHz(CBass[LChordIdx] + 5), 0.36 * AGainScale);
        end;
      end;

      if AHalfTime then
      begin
        if (S = 0) or (S = 2) then
          AddKick(ASamples, ASr, LFrame, 0.85 * AGainScale);
        if S = 4 then
          AddSnare(ASamples, ASr, LFrame, 0.65 * AGainScale, ASeed);
        if (S and 1) = 0 then
          AddHat(ASamples, ASr, LFrame, 0.04 * AGainScale, ASeed);
      end
      else
      begin
        if (S = 0) or (S = 4) then
          AddKick(ASamples, ASr, LFrame, 0.85 * AGainScale);
        if (S = 2) or (S = 6) then
          AddSnare(ASamples, ASr, LFrame, 0.62 * AGainScale, ASeed);
        if (S and 1) = 0 then
          AddHat(ASamples, ASr, LFrame, 0.04 * AGainScale, ASeed)
        else if ASwingRatio > 0.05 then
          AddHat(ASamples, ASr, LFrame, 0.24 * AGainScale, ASeed);
      end;
    end;
    LT := LT + LBarSec;
    Inc(LBarIdx);
  end;
end;

{ ============================================================================
  TEST 1: Sub-Beat Phase Invariance (0, +60, +120, +180 ms)
  ============================================================================ }
procedure Test1SubBeatPhaseInvariance;
const
  CSr = 24000;
  CShiftsMs: array[0..3] of Integer = (0, 60, 120, 180);
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LRefKick, LRefSnare: array[0..7] of Double;
  LSeed: Cardinal;
  K, S: Integer;
  LMaxDiff, LD: Double;
begin
  WriteLn('--- Test 1: Sub-Beat Phase Invariance (0, +60, +120, +180 ms) ---');
  for K := 0 to High(CShiftsMs) do
  begin
    SetLength(LSamples, Round(17.0 * CSr));
    FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
    LSeed := 1001 + Cardinal(K) * 17;
    RenderGrooveSegment(LSamples, CSr, CShiftsMs[K] / 1000.0, 16.0 + CShiftsMs[K] / 1000.0,
      120.0, False, False, 0.0, 1.0, LSeed);
    NormalizePeak(LSamples, 0.90);
    LClip := TAudioClip.Create(CSr, 1, LSamples);
    try
      LObs := MeasureMusicalObservations(LClip);
      LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, 500000, 0);
      LProf := MeasureAcousticProfile(LClip, 500000);
      LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'phase-' + IntToStr(CShiftsMs[K]));
      Check(LCorp.Valid and LCorp.HasLearnedGroove,
        'Phase shift ' + IntToStr(CShiftsMs[K]) + 'ms must produce valid groove');
      WriteLn(Format('  Shift +%3dms (shift=%d): Kick[0]=%.2f [4]=%.2f | Snare[2]=%.2f [6]=%.2f | SnareOdd=%.2f',
        [CShiftsMs[K], ComputeMusicalGridDownbeatShift(LGrid, True),
         LCorp.DrumStepProb[0, 0], LCorp.DrumStepProb[0, 4],
         LCorp.DrumStepProb[1, 2], LCorp.DrumStepProb[1, 6],
         Max(Max(LCorp.DrumStepProb[1, 1], LCorp.DrumStepProb[1, 3]),
             Max(LCorp.DrumStepProb[1, 5], LCorp.DrumStepProb[1, 7]))]));
      Check((LCorp.DrumStepProb[0, 0] >= 0.70) and (LCorp.DrumStepProb[0, 4] >= 0.70),
        'Kick must remain locked to steps 0 & 4 at shift +' + IntToStr(CShiftsMs[K]) + 'ms');
      Check((LCorp.DrumStepProb[1, 2] >= 0.70) and (LCorp.DrumStepProb[1, 6] >= 0.70),
        'Snare must remain locked to steps 2 & 6 at shift +' + IntToStr(CShiftsMs[K]) + 'ms');
      Check((LCorp.DrumStepProb[1, 1] <= 0.25) and (LCorp.DrumStepProb[1, 3] <= 0.25) and
            (LCorp.DrumStepProb[1, 5] <= 0.25) and (LCorp.DrumStepProb[1, 7] <= 0.25),
        'Snare must not smear onto odd steps at shift +' + IntToStr(CShiftsMs[K]) + 'ms');
      if K = 0 then
      begin
        for S := 0 to 7 do
        begin
          LRefKick[S] := LCorp.DrumStepProb[0, S];
          LRefSnare[S] := LCorp.DrumStepProb[1, S];
        end;
      end
      else
      begin
        LMaxDiff := 0.0;
        for S := 0 to 7 do
        begin
          LD := Abs(LCorp.DrumStepProb[0, S] - LRefKick[S]);
          if LD > LMaxDiff then LMaxDiff := LD;
          if S in [1, 2, 3, 5, 6, 7] then
          begin
            LD := Abs(LCorp.DrumStepProb[1, S] - LRefSnare[S]);
            if LD > LMaxDiff then LMaxDiff := LD;
          end;
        end;
        Check(LMaxDiff <= 0.15,
          Format('Aligned DrumStepProb diverged by %.2f at +%dms', [LMaxDiff, CShiftsMs[K]]));
      end;
    finally
      LClip.Free;
    end;
  end;
  WriteLn('  OK: Sub-beat phase invariance passed across all 4 offsets.');
end;

{ ============================================================================
  TEST 2: Joint Downbeat Alignment Across All 8 Circular Rotations
  ============================================================================ }
function MakeRotatedGrid(const AKind, ARot: Integer): TProposedMusicalGrid;
var
  LCells, C, LLogical, B, S: Integer;
begin
  Result := Default(TProposedMusicalGrid);
  Result.Version := MusicalProposalVersion;
  Result.Policy := MusicalProposalPolicy;
  Result.SampleRate := 24000;
  Result.TempoMicroseconds := 500000;
  LCells := 10 * 8;
  SetLength(Result.Frames, LCells);
  SetLength(Result.Known, LCells);
  SetLength(Result.Drums, LCells);
  for C := 0 to LCells - 1 do
  begin
    LLogical := (C - ARot + 800) mod 80;
    B := LLogical div 8;
    S := LLogical mod 8;
    Result.Known[C] := True;
    SetLength(Result.Frames[C], 3);

    { Bass: root changes per bar on step 0 }
    if (S = 0) or ((AKind = 0) and (S = 4)) then
      Result.Frames[C][0].Action := caAttack
    else
      Result.Frames[C][0].Action := caHold;
    SetLength(Result.Frames[C][0].Tones, 1);
    Result.Frames[C][0].Tones[0].Pitch := 36 + ((B mod 4) * 2);
    Result.Frames[C][0].Tones[0].Velocity := 90;

    { Harmony: chord changes cleanly on Beat 1 (step 0) }
    if S = 0 then
    begin
      Result.Frames[C][1].Action := caAttack;
      SetLength(Result.Frames[C][1].Tones, 3);
      Result.Frames[C][1].Tones[0].Pitch := 48 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[0].Velocity := 84;
      Result.Frames[C][1].Tones[1].Pitch := 52 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[1].Velocity := 84;
      Result.Frames[C][1].Tones[2].Pitch := 55 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[2].Velocity := 84;
    end
    else
    begin
      Result.Frames[C][1].Action := caHold;
      SetLength(Result.Frames[C][1].Tones, 3);
      Result.Frames[C][1].Tones[0].Pitch := 48 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[0].Velocity := 84;
      Result.Frames[C][1].Tones[1].Pitch := 52 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[1].Velocity := 84;
      Result.Frames[C][1].Tones[2].Pitch := 55 + ((B mod 4) * 2);
      Result.Frames[C][1].Tones[2].Velocity := 84;
    end;

    Result.Frames[C][2].Action := caRest;

    case AKind of
      0: // Standard 4/4 rock/pop
      begin
        Result.Drums[C][0] := IfThen((S = 0) or (S = 4), 108, 0);
        Result.Drums[C][1] := IfThen((S = 2) or (S = 6), 110, 0);
        Result.Drums[C][2] := IfThen((S and 1) = 0, 76, 52);
      end;
      1: // Half-time boom-bap (Kick 0, 2, 7; Snare Beat 3 = 4)
      begin
        Result.Drums[C][0] := IfThen((S = 0) or (S = 2), 104, IfThen(S = 7, 72, 0));
        Result.Drums[C][1] := IfThen(S = 4, 112, 0);
        Result.Drums[C][2] := IfThen((S and 1) = 0, 68, 0);
      end;
    else
      // Drumless chords
      Result.Drums[C][0] := 0;
      Result.Drums[C][1] := 0;
      Result.Drums[C][2] := 0;
    end;
  end;
end;

procedure Test2JointDownbeatRotations;
var
  R, LShift: Integer;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
begin
  WriteLn('--- Test 2: Joint Downbeat Alignment (24 circular rotations) ---');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.65;

  for R := 0 to 7 do
  begin
    { Standard 4/4 }
    LGrid := MakeRotatedGrid(0, R);
    LShift := ComputeMusicalGridDownbeatShift(LGrid, True);
    Check(LShift = R, Format('Standard 4/4 rot=%d got shift=%d', [R, LShift]));
    LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'std44');
    Check((LCorp.DrumStepProb[1, 2] >= 0.90) and (LCorp.DrumStepProb[1, 6] >= 0.90) and
          (LCorp.DrumStepProb[1, 3] < 0.05) and (LCorp.DrumStepProb[1, 7] < 0.05),
      Format('Standard 4/4 rot=%d snare must align to 2 & 6', [R]));

    { Half-time boom-bap }
    LGrid := MakeRotatedGrid(1, R);
    LShift := ComputeMusicalGridDownbeatShift(LGrid, True);
    Check(LShift = R, Format('Half-time boom-bap rot=%d got shift=%d', [R, LShift]));
    LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'boombap');
    Check((LCorp.DrumStepProb[1, 4] >= 0.90) and (LCorp.DrumStepProb[0, 0] >= 0.90),
      Format('Half-time boom-bap rot=%d snare must align to step 4 & kick to step 0', [R]));

    { Drumless chords }
    LGrid := MakeRotatedGrid(2, R);
    LShift := ComputeMusicalGridDownbeatShift(LGrid, False);
    Check(LShift = R, Format('Drumless chords rot=%d got shift=%d', [R, LShift]));
  end;
  WriteLn('  OK: All 24/24 rotations (Standard 4/4, Half-Time Boom-Bap, Drumless) aligned exactly.');
end;

{ ============================================================================
  TEST 3: Full-Window Tempo Consensus + 5ms Swing + Snare Half-Time Separation
  ============================================================================ }
procedure Test3TempoConsensusSwingAndHalfTime;
const
  CSr = 24000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LBogusBpms, LBogusScores: array of Double;
  LBpm, LConf: Double;
  LProfStraight, LProfSwung: TAcousticProfile;
  LObsHalf, LObsStd: TBarTempoObservations;
  LHalfMean, LStdMean: Double;
  LSeed: Cardinal;
  B: Integer;
begin
  WriteLn('--- Test 3: Full-Window Tempo Consensus, 5ms Swing & Snare Half-Time ---');

  { 3A: 30s clip = 8s quiet ambient intro + 22s 124 BPM half-time groove }
  SetLength(LSamples, 30 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  AddWarmChord(LSamples, CSr, 0, 8 * CSr, [57, 60, 64], 0.04);
  LSeed := 3001;
  RenderGrooveSegment(LSamples, CSr, 8.0, 30.0, 124.0, True, False, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SetLength(LBogusBpms, 2);
    SetLength(LBogusScores, 2);
    LBogusBpms[0] := 150.0; LBogusScores[0] := 0.95;
    LBogusBpms[1] := 88.9;  LBogusScores[1] := 0.80;
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LBogusBpms, LBogusScores, LConf);
    WriteLn(Format('  3A TempoConsensus (8s intro + 22s 124 BPM, bogus 150/88.9): %.2f BPM (conf=%.3f)',
      [LBpm, LConf]));
    Check((Abs(LBpm - 124.0) <= 2.0) and (LConf >= 0.30),
      Format('Full-window tempo consensus must recover ~124 BPM (got %.2f, conf=%.3f)', [LBpm, LConf]));
  finally
    LClip.Free;
  end;

  { 3B: 5ms SwingRatio01 (straight vs triplet swung groove at 100 BPM — identical
        hits on off-beats, 50% straight vs 65% triplet shuffle) }
  SetLength(LSamples, 12 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3002;
  RenderGrooveSegment(LSamples, CSr, 0.0, 12.0, 100.0, False, False, 0.0, 1.0, LSeed);
  for B := 0 to 19 do
    AddSnare(LSamples, CSr, Round((B * 0.600 + 0.300) * CSr), 0.36, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LProfStraight := MeasureAcousticProfile(LClip, 600000);
  finally
    LClip.Free;
  end;

  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3003;
  RenderGrooveSegment(LSamples, CSr, 0.0, 12.0, 100.0, False, False, 0.0, 1.0, LSeed);
  for B := 0 to 19 do
    AddSnare(LSamples, CSr, Round((B * 0.600 + 0.390) * CSr), 0.36, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LProfSwung := MeasureAcousticProfile(LClip, 600000);
  finally
    LClip.Free;
  end;
  WriteLn(Format('  3B 5ms SwingRatio01: straight=%.3f, swung=%.3f',
    [LProfStraight.SwingRatio01, LProfSwung.SwingRatio01]));
  Check(LProfStraight.SwingRatio01 <= 0.18,
    Format('Straight groove swing must stay low (got %.3f)', [LProfStraight.SwingRatio01]));
  Check((LProfSwung.SwingRatio01 >= 0.40) and
        (LProfSwung.SwingRatio01 > LProfStraight.SwingRatio01 + 0.30),
    Format('Swung triplet groove must show high swing (straight=%.3f swung=%.3f)',
      [LProfStraight.SwingRatio01, LProfSwung.SwingRatio01]));

  { 3C: Snare-aware Half-Time vs Standard 4/4 separation in MeasureBarTempoObservations }
  SetLength(LSamples, Round(16.0 * CSr));
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3004;
  RenderGrooveSegment(LSamples, CSr, 0.0, 15.5, 124.0, True, False, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObsHalf := MeasureBarTempoObservations(LClip, 483871, 8);
  finally
    LClip.Free;
  end;

  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3005;
  RenderGrooveSegment(LSamples, CSr, 0.0, 15.5, 124.0, False, False, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObsStd := MeasureBarTempoObservations(LClip, 483871, 8);
  finally
    LClip.Free;
  end;

  LHalfMean := 0.0;
  LStdMean := 0.0;
  for B := 1 to 6 do
  begin
    LHalfMean := LHalfMean + LObsHalf[B].HalfTimeRatio;
    LStdMean := LStdMean + LObsStd[B].HalfTimeRatio;
  end;
  LHalfMean := LHalfMean / 6.0;
  LStdMean := LStdMean / 6.0;
  WriteLn(Format('  3C Snare HalfTimeRatio: boom-bap=%.3f, standard44=%.3f', [LHalfMean, LStdMean]));
  Check((LHalfMean >= 0.52) and (LStdMean <= 0.48) and (LHalfMean > LStdMean + 0.14),
    Format('Snare half-time must clearly separate from standard 4/4 (half=%.3f std=%.3f)',
      [LHalfMean, LStdMean]));

  { 3D: Half-time boom-bap 124 BPM octave-trap regression (Beat 1 kick, Beat 2 kick,
        Beat 3 snare, Beat 4 empty + strong bar-downbeat chord -> weak 62 BPM R1 vs
        strong 124 BPM R1; must promote to 124 BPM even against a high-scored 62 BPM cand!) }
  SetLength(LSamples, 30 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3006;
  for B := 0 to 14 do
  begin
    AddWarmChord(LSamples, CSr, Round((B * 1.935484) * CSr), Round(1.85 * CSr),
      [57, 60, 64], 0.28);
    AddKick(LSamples, CSr, Round((B * 1.935484) * CSr), 0.72);
    AddKick(LSamples, CSr, Round((B * 1.935484 + 0.483871) * CSr), 0.55);
    AddSnare(LSamples, CSr, Round((B * 1.935484 + 0.967742) * CSr), 0.68, LSeed);
  end;
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SetLength(LBogusBpms, 2);
    SetLength(LBogusScores, 2);
    LBogusBpms[0] := 62.0;  LBogusScores[0] := 0.95;
    LBogusBpms[1] := 124.0; LBogusScores[1] := 0.50;
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LBogusBpms, LBogusScores, LConf);
    WriteLn(Format('  3D Boom-Bap Octave Guard (124 BPM w/ 62 BPM cand): %.2f BPM (conf=%.3f)', [LBpm, LConf]));
    Check((Abs(LBpm - 124.0) <= 2.0) and (LConf >= 0.25),
      Format('Half-time 124 BPM groove must NOT collapse to 62 BPM subharmonic (got %.2f)', [LBpm]));
  finally
    LClip.Free;
  end;

  { 3E: True slow 80 BPM ballad/piano control (strict 0.750s beat pulse, zero 2x hits ->
        must remain at 80 BPM and NEVER falsely double to 160 BPM!) }
  SetLength(LSamples, 24 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 31 do
  begin
    if (B mod 4) = 0 then
      AddWarmChord(LSamples, CSr, Round(B * 0.750 * CSr), Round(0.68 * CSr), [57, 60, 64], 0.50)
    else
      AddWarmChord(LSamples, CSr, Round(B * 0.750 * CSr), Round(0.60 * CSr), [60, 64, 67], 0.34);
  end;
  NormalizePeak(LSamples, 0.85);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SetLength(LBogusBpms, 1);
    SetLength(LBogusScores, 1);
    LBogusBpms[0] := 160.0; LBogusScores[0] := 0.85;
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LBogusBpms, LBogusScores, LConf);
    WriteLn(Format('  3E True Slow 80 BPM Control (w/ 160 BPM cand): %.2f BPM (conf=%.3f)', [LBpm, LConf]));
    Check((Abs(LBpm - 80.0) <= 2.0) and (LConf >= 0.25),
      Format('True slow 80 BPM pulse must remain at 80 BPM (got %.2f)', [LBpm]));
  finally
    LClip.Free;
  end;
end;

procedure TestRepeatedPulseLowConfidence;
const
  CSr = 24000;
  CBeatSec = 0.600;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LCandBpms, LCandScores: array of Double;
  LBpm, LConf, LCycleSec, LT: Double;
  LSeed: Cardinal;
  LFigureBeats, LCycle, P, J: Integer;
begin
  WriteLn('--- Test 3F: Low-Confidence Repeated-Pulse Clock ---');
  SetLength(LCandBpms, 1);
  SetLength(LCandScores, 1);
  LCandBpms[0] := 150.0;
  LCandScores[0] := 0.98;

  { Both bands repeat a sparse three- or four-pulse figure at 100 BPM. A denser,
    high-only 150 BPM subdivision is deliberately the stronger external rival. }
  for LFigureBeats := 3 to 4 do
  begin
    SetLength(LSamples, 30 * CSr);
    FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
    LSeed := 3500 + Cardinal(LFigureBeats);
    LCycleSec := LFigureBeats * CBeatSec;
    LCycle := 0;
    while LCycle * LCycleSec < 5.5 do
    begin
      for P := 0 to LFigureBeats - 1 do
      begin
        LT := LCycle * LCycleSec + P * CBeatSec;
        AddKick(LSamples, CSr, Round(LT * CSr), 0.22 + 0.03 * ((LCycle + P) mod 3));
        AddSnare(LSamples, CSr, Round(LT * CSr), 0.18, LSeed);
      end;
      Inc(LCycle);
    end;
    { Competing 150 BPM upper-band subdivision, with omissions preventing it
      from forming a matching low/high repeated figure. }
    for J := 0 to 74 do
      if (J mod 5) <> 2 then
        AddHat(LSamples, CSr, Round(J * 0.400 * CSr), 0.12, LSeed);
    { Unrelated weak transients keep this an honestly uncertain clock rather
      than an unrealistically perfect metronome. }
    for J := 0 to 74 do
    begin
      LT := 0.15 + NextRand01(LSeed) * 29.6;
      AddKick(LSamples, CSr, Round(LT * CSr), 0.22);
      AddSnare(LSamples, CSr, Round(LT * CSr), 0.18, LSeed);
    end;
    NormalizePeak(LSamples, 0.88);
    LClip := TAudioClip.Create(CSr, 1, LSamples);
    try
      LBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LConf);
      WriteLn(Format('  %d-pulse figure: %.2f BPM (conf=%.3f)',
        [LFigureBeats, LBpm, LConf]));
      Check((Abs(LBpm - 100.0) <= 2.0) and (LConf >= 0.08) and (LConf < 0.25),
        Format('%d-pulse figure must resolve 100 BPM over 150 BPM rival at low confidence (got %.2f, conf=%.3f)',
          [LFigureBeats, LBpm, LConf]));
      { A beat tracker can resolve smaller differences than the 10 ms
        correlation hop. Do not quantize this estimate before folding. }
      LCandBpms[0] := 100.125;
      LBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LConf);
      Check(Abs(LBpm - LCandBpms[0]) < 1E-6,
        'A corroborating figure rounded a finer pulse estimate');
      LCandBpms[0] := 150.0;
    finally
      LClip.Free;
    end;
  end;

  { A high-only subdivision has no corroborating low-band beat and cycle. It
    must not be reinterpreted as a repeated cross-band figure. }
  SetLength(LSamples, 30 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 3599;
  for J := 0 to 74 do
    AddHat(LSamples, CSr, Round(J * 0.400 * CSr), 0.10, LSeed);
  NormalizePeak(LSamples, 0.88);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LConf);
    WriteLn(Format('  unsupported control: %.2f BPM (conf=%.3f)', [LBpm, LConf]));
    Check(Abs(LBpm - 150.0) <= 2.0,
      Format('Unsupported high-only control must retain the 150 BPM clock (got %.2f)', [LBpm]));
  finally
    LClip.Free;
  end;
end;

{ ============================================================================
  TEST 4: Bass Sustain vs 8th-Drive + Lead Overtone Rejection & Motif Ranking
  ============================================================================ }
procedure TestOvertoneAndOctave;
type
  TCase = (tcBriefFade, tcOctave, tcLongFade, tcChangingOdd);
const
  Rate = 24000;
  Beat = 5760;
  Tones: array[0..7] of Double = (187.5, 156.25, 125, 125, 125, 125, 156.25, 187.5);
var
  S: TAudioSamples;
  Clip: TAudioClip;
  O: TMusicalObservations;
  Trial: TCase;
  I, J, C, Center, HalfGap, Inside, LowNote, HighNote: Integer;
  Phase, Value: Double;
begin
  SetLength(S, Beat * 8);
  Center := Beat * 4;
  { A moving line surrounds a 125 Hz note. Its second harmonic is
    strongest. Remove the base briefly, keeping the third and fifth
    partials, then compare with an actual jump to 250 Hz. }
  for Trial := Low(TCase) to High(TCase) do
  begin
    HalfGap := Rate * 80 div 1000;
    if Trial = tcLongFade then HalfGap := Rate * 192 div 1000;
    Phase := 0;
    for I := 0 to High(S) do
    begin
      Phase := Phase + 2 * Pi * Tones[I div Beat] / Rate;
      Value := Sin(2 * Phase) + 0.47 * Sin(4 * Phase) + 0.33 * Sin(6 * Phase);
      if Abs(I - Center) >= HalfGap then Value := Value + 0.30 * Sin(Phase);
      if (Abs(I - Center) >= HalfGap) or (Trial in [tcBriefFade, tcLongFade]) or
         ((Trial = tcChangingOdd) and (I < Center)) then
        Value := Value + 0.24 * Sin(3 * Phase);
      if (Abs(I - Center) >= HalfGap) or (Trial in [tcBriefFade, tcLongFade]) or
         ((Trial = tcChangingOdd) and (I >= Center)) then
        Value := Value + 0.19 * Sin(5 * Phase);
      S[I] := 0.31 * Value;
    end;
    Clip := TAudioClip.Create(Rate, 1, S);
    try
      O := MeasureMusicalObservations(Clip);
      Inside := 0;
      LowNote := 0;
      HighNote := 0;
      for J := 0 to High(O.MovingMidi) do
      begin
        C := O.Features[J].StartFrame + O.Features[J].ValidFrames div 2;
        if Abs(C - Center) > Rate * 40 div 1000 then Continue;
        Inc(Inside);
        if O.MovingMidi[J] = 47 then Inc(LowNote);
        if O.MovingMidi[J] = 59 then Inc(HighNote);
      end;
      Check(Inside > 0, 'Missing observations inside octave test');
      case Trial of
        tcBriefFade: Check(LowNote = Inside, 'Lost the lower line under a strong overtone');
        tcOctave: Check(HighNote = Inside, 'Flattened a played octave');
        tcLongFade: Check(HighNote = Inside, 'Extended a correction beyond a single analysis window');
        tcChangingOdd: Check(HighNote = Inside, 'Joined unrelated partials across an octave');
      end;
    finally
      Clip.Free;
    end;
  end;
end;

procedure Test4BassSustainAndLeadMotifHygiene;
const
  CSr = 24000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpSust, LCorpDrive: TLearnedProductionCorpus;
  LMotifGrid: TProposedMusicalGrid;
  LBank: TLearnedMotifBank;
  LSeed: Cardinal;
  I, C, B, S, LActiveHops, LTotalHops: Integer;
  LFreq: Double;
  LLeadRatio: Double;
  LMovingHops, LPaired, LCorrect: Integer;
const
  CRun: array[0..7] of Integer = (45, 48, 50, 48, 52, 50, 48, 45);
begin
  WriteLn('--- Test 4: Bass Sustain vs 8th-Drive & Lead/Motif Hygiene ---');

  { 4A: Sustained sub-bass vs driving 8th-note bass }
  SetLength(LSamples, 16 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 4001;
  RenderGrooveSegment(LSamples, CSr, 0.0, 16.0, 120.0, True, False, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, 500000, 0);
    LProf := MeasureAcousticProfile(LClip, 500000);
    { Force mellow electronic profile envelope to test learner texture gate directly }
    LProf.PulseSubdivision := 2;
    LProf.SubBeatDrive01 := 0.14;
    LProf.BassPulse01 := 0.12;
    LProf.BassEighthCoherence := 1.4;
    LCorpSust := LearnProductionCorpusFromGrid(LGrid, LProf, 'sustained-bass');
  finally
    LClip.Free;
  end;

  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 4002;
  RenderGrooveSegment(LSamples, CSr, 0.0, 16.0, 120.0, False, True, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, 500000, 0);
    LProf := MeasureAcousticProfile(LClip, 500000);
    LProf.PulseSubdivision := 2;
    LProf.SubBeatDrive01 := Min(0.38, LProf.SubBeatDrive01);
    LCorpDrive := LearnProductionCorpusFromGrid(LGrid, LProf, 'driving-8th-bass');
  finally
    LClip.Free;
  end;

  WriteLn(Format('  4A Bass: sustained=%.2f atk/bar (8th=%.2f, pocket=%.2f) | drive=%.2f atk/bar (8th=%.2f, BassPulse=%.2f)',
    [LCorpSust.AvgBassAttacks, LCorpSust.TexWeights[SL_TEX_EIGHTH_DRIVE],
     LCorpSust.TexWeights[SL_TEX_WARM_POCKET],
     LCorpDrive.AvgBassAttacks, LCorpDrive.TexWeights[SL_TEX_EIGHTH_DRIVE], LProf.BassPulse01]));
  Check((LCorpSust.AvgBassAttacks <= 2.5) and
        (LCorpSust.TexWeights[SL_TEX_EIGHTH_DRIVE] < 0.15) and
        (LCorpSust.TexWeights[SL_TEX_WARM_POCKET] >= 0.50),
    Format('Sustained bass must classify into warm_pocket, not eighth_drive (atk=%.2f 8th=%.2f pocket=%.2f)',
      [LCorpSust.AvgBassAttacks, LCorpSust.TexWeights[SL_TEX_EIGHTH_DRIVE],
       LCorpSust.TexWeights[SL_TEX_WARM_POCKET]]));
  Check((LCorpDrive.AvgBassAttacks >= 5.0) and
        (LCorpDrive.AvgBassAttacks > LCorpSust.AvgBassAttacks + 3.0) and
        (LCorpDrive.TexWeights[SL_TEX_EIGHTH_DRIVE] >= 0.50),
    Format('Driving 8th bass must trigger >=5 attacks/bar & eighth_drive (drive=%.2f 8th=%.2f)',
      [LCorpDrive.AvgBassAttacks, LCorpDrive.TexWeights[SL_TEX_EIGHTH_DRIVE]]));

  { 4B: Lead harmonic-overtone rejection on rich chord progression (no lead melody!) }
  SetLength(LSamples, 16 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 7 do
  begin
    case B mod 4 of
      0: begin
           AddWarmChord(LSamples, CSr, B * 2 * CSr, 2 * CSr, [57, 60, 64], 0.42, 0.55, 0.35);
           AddSustainedBass(LSamples, CSr, B * 2 * CSr, 2 * CSr, MidiToHz(45), 0.28);
         end;
      1: begin
           AddWarmChord(LSamples, CSr, B * 2 * CSr, 2 * CSr, [53, 57, 60], 0.42, 0.55, 0.35);
           AddSustainedBass(LSamples, CSr, B * 2 * CSr, 2 * CSr, MidiToHz(41), 0.28);
         end;
      2: begin
           AddWarmChord(LSamples, CSr, B * 2 * CSr, 2 * CSr, [60, 64, 67], 0.42, 0.55, 0.35);
           AddSustainedBass(LSamples, CSr, B * 2 * CSr, 2 * CSr, MidiToHz(48), 0.28);
         end;
    else
      begin
        AddWarmChord(LSamples, CSr, B * 2 * CSr, 2 * CSr, [55, 59, 62], 0.42, 0.55, 0.35);
        AddSustainedBass(LSamples, CSr, B * 2 * CSr, 2 * CSr, MidiToHz(43), 0.28);
      end;
    end;
  end;
  NormalizePeak(LSamples, 0.85);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    LTotalHops := Length(LObs.LeadSpectralMidi);
    LActiveHops := 0;
    Check(Length(LObs.MovingMidi) = LTotalHops, 'Short and long pitch observations must align');
    for I := 0 to LTotalHops - 1 do
      if (LObs.LeadSpectralMidi[I] >= 0) or (LObs.MovingMidi[I] >= 0) then Inc(LActiveHops);
    if LTotalHops > 0 then LLeadRatio := LActiveHops / ToFloat64(LTotalHops) else LLeadRatio := 0.0;
    WriteLn(Format('  4B Lead Overtone Rejection (harmonic-rich chords, no lead): activeLeadHops=%.1f%%',
      [LLeadRatio * 100.0]));
    Check(LLeadRatio <= 0.25,
      Format('Overtone rejection must suppress upper chord partials as false lead (got %.1f%%)',
        [LLeadRatio * 100.0]));
  finally
    LClip.Free;
  end;

  { 4C: Singable lyrical motif outranks hyperactive chord-hopping chatter }
  LMotifGrid := Default(TProposedMusicalGrid);
  LMotifGrid.Version := MusicalProposalVersion;
  LMotifGrid.Policy := MusicalProposalPolicy;
  LMotifGrid.SampleRate := CSr;
  LMotifGrid.TempoMicroseconds := 500000;
  SetLength(LMotifGrid.Frames, 12 * 8);
  SetLength(LMotifGrid.Known, 12 * 8);
  SetLength(LMotifGrid.Drums, 12 * 8);
  for B := 0 to 11 do
  begin
    for S := 0 to 7 do
    begin
      C := B * 8 + S;
      LMotifGrid.Known[C] := True;
      SetLength(LMotifGrid.Frames[C], 3);
      if S = 0 then LMotifGrid.Frames[C][0].Action := caAttack
      else LMotifGrid.Frames[C][0].Action := caHold;
      SetLength(LMotifGrid.Frames[C][0].Tones, 1);
      LMotifGrid.Frames[C][0].Tones[0].Pitch := 45;
      LMotifGrid.Frames[C][0].Tones[0].Velocity := 86;

      if S = 0 then LMotifGrid.Frames[C][1].Action := caAttack
      else LMotifGrid.Frames[C][1].Action := caHold;
      SetLength(LMotifGrid.Frames[C][1].Tones, 3);
      LMotifGrid.Frames[C][1].Tones[0].Pitch := 57; LMotifGrid.Frames[C][1].Tones[0].Velocity := 82;
      LMotifGrid.Frames[C][1].Tones[1].Pitch := 60; LMotifGrid.Frames[C][1].Tones[1].Velocity := 82;
      LMotifGrid.Frames[C][1].Tones[2].Pitch := 64; LMotifGrid.Frames[C][1].Tones[2].Velocity := 82;

      if B < 6 then
      begin
        { Lyrical 2-bar singable motif with sustained holds & breathing rests }
        case (B mod 2) * 8 + S of
          0: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 69; end;
          1: begin LMotifGrid.Frames[C][2].Action := caHold;   LFreq := 69; end;
          2: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 72; end;
          3: begin LMotifGrid.Frames[C][2].Action := caHold;   LFreq := 72; end;
          4: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 74; end;
          5: begin LMotifGrid.Frames[C][2].Action := caHold;   LFreq := 74; end;
          6, 7: begin LMotifGrid.Frames[C][2].Action := caRest; LFreq := 0; end;
          8: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 72; end;
          9: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 71; end;
          10: begin LMotifGrid.Frames[C][2].Action := caAttack; LFreq := 69; end;
          11: begin LMotifGrid.Frames[C][2].Action := caHold;  LFreq := 69; end;
        else
          begin LMotifGrid.Frames[C][2].Action := caRest; LFreq := 0; end;
        end;
        if LMotifGrid.Frames[C][2].Action <> caRest then
        begin
          SetLength(LMotifGrid.Frames[C][2].Tones, 1);
          LMotifGrid.Frames[C][2].Tones[0].Pitch := Round(LFreq);
          LMotifGrid.Frames[C][2].Tones[0].Velocity := 90;
        end;
      end
      else
      begin
        { Hyperactive 14-attack jagged chord-hopping chatter with huge leaps }
        if (S <> 7) then
        begin
          LMotifGrid.Frames[C][2].Action := caAttack;
          SetLength(LMotifGrid.Frames[C][2].Tones, 1);
          if (S and 1) = 0 then
            LMotifGrid.Frames[C][2].Tones[0].Pitch := 60 + (S mod 3)
          else
            LMotifGrid.Frames[C][2].Tones[0].Pitch := 76 + (S mod 4);
          LMotifGrid.Frames[C][2].Tones[0].Velocity := 90;
        end
        else
          LMotifGrid.Frames[C][2].Action := caRest;
      end;
    end;
  end;
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.0;
  LBank := LearnMotifBankFromGrid(LMotifGrid, LProf, 'motif-rank');
  Check(LBank.Valid and (Length(LBank.Motifs) >= 1), 'Motif bank must mine candidate motifs');
  WriteLn(Format('  4C Top Motif: active=%d, rests=%d, meanInt=%.2f, weight=%.2f',
    [LBank.Motifs[0].ActiveSteps, LBank.Motifs[0].RestSteps,
     LBank.Motifs[0].MeanInterval, LBank.Motifs[0].Weight]));
  Check((LBank.Motifs[0].MeanInterval <= 5.5) and (LBank.Motifs[0].RestSteps >= 3),
    Format('Singable motif must outrank jagged chatter (meanInt=%.2f rests=%d)',
      [LBank.Motifs[0].MeanInterval, LBank.Motifs[0].RestSteps]));

  { 4D: A short low-register line. Each note has three partials and lasts
    160 ms. Verify the order and interval of the notes, not just activity. }
  SetLength(LSamples, 32 * (CSr * 16 div 100));
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for I := 0 to 31 do
    AddWarmChord(LSamples, CSr, I * (CSr * 16 div 100), CSr * 16 div 100,
      [CRun[I mod 8]], 0.45, 0.82, 0.70);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    LMovingHops := 0;
    LCorrect := 0;
    for I := 0 to High(LObs.MovingMidi) do
      if LObs.MovingMidi[I] >= 0 then
      begin
        Inc(LMovingHops);
        S := (LObs.Features[I].StartFrame + LObs.Features[I].ValidFrames div 2) div
          (CSr * 16 div 100);
        if LObs.MovingMidi[I] = CRun[S mod 8] then Inc(LCorrect);
      end;
    Check((LMovingHops > Length(LObs.Features) div 2) and
      (LCorrect * 10 >= LMovingHops * 9), 'Recover moving low fundamentals at their original octave');
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, 640000, 0);
    LPaired := 0;
    for I := 0 to High(LGrid.LeadGestures) do
      if (LGrid.LeadGestures[I].ExprFlags and CLgfMoving <> 0) and
         (LGrid.LeadGestures[I].SubCount = 2) and
         (LGrid.LeadGestures[I].SubDelta1 = CRun[(2*I+1) mod 8] - CRun[(2*I) mod 8]) and
         (Length(LGrid.Frames[I]) >= 3) and (LGrid.Frames[I][2].Action = caAttack) then
        Inc(LPaired);
    WriteLn(Format('  4D Moving series: %d/%d aligned hops, %d ordered pairs',
      [LCorrect, LMovingHops, LPaired]));
    Check(LPaired >= 12, 'Retain passing intervals and split attacks in the grid');
    LBank := LearnMotifBankFromGrid(LGrid, LProf, 'moving-series');
    Check(LBank.Valid and (Length(LBank.Motifs) > 0) and
      (LBank.Motifs[0].DistinctPitches >= 3),
      'Changing harmony cannot flatten an entire moving line');
    { Shift just the observed line across the former 79/80 octave boundary. }
    for I := 0 to High(LObs.MovingMidi) do
      if LObs.MovingMidi[I] >= 0 then Inc(LObs.MovingMidi[I], 19);
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, 640000, 0);
    Check((LGrid.LeadGestures[1].SubCount = 2) and (LGrid.LeadGestures[1].SubDelta1 = -2),
      'Changing register must preserve the direction of a measured interval');
  finally
    LClip.Free;
  end;
end;

{ ============================================================================
  TEST 5: Graph 2 Minority-Feel Trap + Bounded Whole-Bar Snap + Relative Drums
  ============================================================================ }
function MakeStarter: TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  LPattern := nil;
  SetLength(LPattern, 8);
  for I := 0 to High(LPattern) do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 57 + (I div 2) * 2;
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, True, LPattern);
end;

function MakeSimpleGraph(const ARate: Integer): TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  I: Integer;
begin
  for I := 0 to 6 do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 0.28;
  end;
  LSettings[6].Gain := 1.0;
  Result := TBusGraph.Create(ARate, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.0);
end;

type
  TDecisionFrameCounter = class
    TotalFrames: Int64;
    TotalCells: Int64;
    procedure Sink(const AChunk: TMusicDecisionChunk);
  end;

procedure TDecisionFrameCounter.Sink(const AChunk: TMusicDecisionChunk);
var
  I: Integer;
begin
  for I := 0 to High(AChunk.Cells) do
  begin
    Inc(TotalFrames, AChunk.Cells[I].FrameCount);
    Inc(TotalCells);
  end;
end;

procedure Test5Graph2FeelTrapSnapAndRelativeDrums;
var
  LCorp, LSteadyCorp: TLearnedProductionCorpus;
  LProf: TAcousticProfile;
  LPlan: TProductionPlan;
  LSeed, I, B, LPullCount, LHalfCount, LCase: Integer;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCounter: TDecisionFrameCounter;
  LBlock: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LMaxJump, LJump, LKickSq, LSnareSq, LKickRms, LSnareRms: Double;
  LFrames, LTargetFrames: Int64;
  LCaseTempoUs, LExpectedCells: Integer;
begin
  WriteLn('--- Test 5: Graph 2 Feel-Trap, Bounded Whole-Bar Snap & Relative Drums ---');

  { 5A: Lo-Fi minority-feel trap (63% halftime, 20% steady, 8% pullback w/ asymmetric trans) }
  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 73;
  LCorp.SourceClipCount := 1;
  LCorp.OriginSummary := 'lofi-trap-test';
  LCorp.ArcWeights[SL_ARC_INTRO] := 0.08;
  LCorp.ArcWeights[SL_ARC_PULSE] := 0.56;
  LCorp.ArcWeights[SL_ARC_LIFT] := 0.14;
  LCorp.ArcWeights[SL_ARC_PEAK] := 0.10;
  LCorp.ArcWeights[SL_ARC_DROP] := 0.06;
  LCorp.ArcWeights[SL_ARC_RESOLVE] := 0.06;
  LCorp.TexWeights[SL_TEX_WARM_POCKET] := 0.72;
  LCorp.TexWeights[SL_TEX_OPEN_WASH] := 0.28;
  LCorp.HasLearnedTempoFeel := True;
  LCorp.FeelWeights[SL_FEEL_HALFTIME] := 0.63;
  LCorp.FeelWeights[SL_FEEL_STEADY] := 0.20;
  LCorp.FeelWeights[SL_FEEL_PULLBACK] := 0.08;
  LCorp.FeelWeights[SL_FEEL_BREAKDOWN] := 0.06;
  LCorp.FeelWeights[SL_FEEL_RITARD] := 0.03;
  LCorp.FeelTrans[SL_FEEL_HALFTIME, SL_FEEL_HALFTIME] := 0.80;
  LCorp.FeelTrans[SL_FEEL_HALFTIME, SL_FEEL_STEADY] := 0.16;
  LCorp.FeelTrans[SL_FEEL_HALFTIME, SL_FEEL_PULLBACK] := 0.018; // asymmetric trap!
  LCorp.FeelTrans[SL_FEEL_STEADY, SL_FEEL_STEADY] := 0.60;
  LCorp.FeelTrans[SL_FEEL_STEADY, SL_FEEL_HALFTIME] := 0.35;
  LCorp.FeelTrans[SL_FEEL_PULLBACK, SL_FEEL_PULLBACK] := 0.75;
  LCorp.FeelTrans[SL_FEEL_PULLBACK, SL_FEEL_HALFTIME] := 0.25;
  LCorp.TempoSpreadRatio := 0.04;
  LCorp.ObservedMinTempoRatio := 0.96;
  LCorp.ObservedMaxTempoRatio := 1.04;
  for I := 0 to StyleArcCount - 1 do
  begin
    LCorp.ArcTexCooccur[I, SL_TEX_WARM_POCKET] := 0.75;
    LCorp.ArcTexCooccur[I, SL_TEX_OPEN_WASH] := 0.25;
    LCorp.ArcFeelCooccur[I, SL_FEEL_HALFTIME] := 0.65;
    LCorp.ArcFeelCooccur[I, SL_FEEL_STEADY] := 0.25;
    LCorp.ArcFeelCooccur[I, SL_FEEL_PULLBACK] := 0.10;
  end;
  for I := 0 to StyleTexCount - 1 do
  begin
    LCorp.TexFeelCooccur[I, SL_FEEL_HALFTIME] := 0.65;
    LCorp.TexFeelCooccur[I, SL_FEEL_STEADY] := 0.25;
    LCorp.TexFeelCooccur[I, SL_FEEL_PULLBACK] := 0.10;
  end;

  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Brightness01 := 0.05;
  LProf.SubWeight01 := 0.45;
  LProf.SpaceTail01 := 0.48;
  LProf.Grit01 := 0.11;
  LProf.Punch01 := 0.38;
  LProf.SubBeatDrive01 := 0.12;
  LProf.BassPulse01 := 0.15;
  LProf.DrumPresence01 := 0.42;

  for LSeed := 2026 to 2033 do
  begin
    LPlan := SolveWfcProductionPlan(16, LProf, Cardinal(LSeed), nil, LCorp);
    Check(LPlan.Solved and (Length(LPlan.Bars) = 16), 'Graph 2 feel-trap plan must solve');
    LPullCount := 0;
    LHalfCount := 0;
    for B := 0 to 15 do
    begin
      if LPlan.Bars[B].Feel = pfkPullback then Inc(LPullCount);
      if LPlan.Bars[B].Feel = pfkHalfTime then Inc(LHalfCount);
    end;
    Check(LPullCount = 0,
      Format('Minority 8%% feel_pullback hijacked %d/16 bars on seed %d', [LPullCount, LSeed]));
    Check(LHalfCount >= 8,
      Format('Dominant 63%% feel_halftime under-represented (%d/16 bars) on seed %d', [LHalfCount, LSeed]));
  end;
  WriteLn('  5A Minority-feel trap: 0/16 pullback hijack across all 8 seeds (halftime dominant).');

  { 5B: Bounded whole-bar snap (MinTempoScale >= 0.88, maxJump=0, total_cells mod 8 = 0)
        + Adaptive relative drum thresholds (all probs < 0.42 yet kick & snare still groove!) }
  LCorp.FeelWeights[SL_FEEL_HALFTIME] := 0.55;
  LCorp.FeelWeights[SL_FEEL_STEADY] := 0.30;
  LCorp.FeelWeights[SL_FEEL_RITARD] := 0.15;
  LCorp.FeelWeights[SL_FEEL_PULLBACK] := 0.0;
  LCorp.FeelWeights[SL_FEEL_BREAKDOWN] := 0.0;
  LCorp.TempoSpreadRatio := 0.07;
  LCorp.ObservedMinTempoRatio := 0.92;
  LCorp.ObservedMaxTempoRatio := 1.04;
  LCorp.HasLearnedGroove := True;
  LCorp.DrumStepProb[0, 0] := 0.38; LCorp.DrumStepVel[0, 0] := 0.82;
  LCorp.DrumStepProb[0, 4] := 0.35; LCorp.DrumStepVel[0, 4] := 0.78;
  LCorp.DrumStepProb[1, 4] := 0.32; LCorp.DrumStepVel[1, 4] := 0.85;
  LCorp.DrumStepProb[2, 0] := 0.30; LCorp.DrumStepVel[2, 0] := 0.65;
  LCorp.DrumStepProb[2, 2] := 0.28; LCorp.DrumStepVel[2, 2] := 0.62;
  LCorp.DrumStepProb[2, 4] := 0.30; LCorp.DrumStepVel[2, 4] := 0.65;
  LCorp.DrumStepProb[2, 6] := 0.28; LCorp.DrumStepVel[2, 6] := 0.62;
  LCorp.BassStepProb[0] := 0.36;
  LCorp.ChordStepProb[0] := 0.36;

  LStarter := MakeStarter;
  LGraph := MakeSimpleGraph(8000);
  LStream := nil;
  try
    { 31.65s at 8 kHz, 124 BPM (~16.35 nominal bars -> 131 cells, stub=3 -> must snap cleanly!) }
    LOpts := DefaultInstrumentalStreamOptions(253200);
    LOpts.TempoMicroseconds := 483871;
    LOpts.StepTicks := 240;
    LOpts.TicksPerQuarter := 480;
    LOpts.TailFrames := 800;
    LOpts.SegmentCells := 16;
    LOpts.Seed := 5555;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LProf;
    LOpts.LearnedProduction := LCorp;

    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOpts, LStarter.ContextModel);
    LPlan := LStream.CopyProductionPlan;

    LKickSq := 0.0;
    LSnareSq := 0.0;
    LFrames := 0;
    while LStream.ReadOutputs(2048, [3, 4], LBlock, LTaps) do
    begin
      for I := 0 to High(LTaps[0]) do LKickSq := LKickSq + Sqr(ToFloat64(LTaps[0][I]));
      for I := 0 to High(LTaps[1]) do LSnareSq := LSnareSq + Sqr(ToFloat64(LTaps[1][I]));
      Inc(LFrames, Length(LBlock) div 2);
    end;
    LKickRms := Sqrt(LKickSq / Max(Int64(1), LFrames * 2));
    LSnareRms := Sqrt(LSnareSq / Max(Int64(1), LFrames * 2));

    LMaxJump := 0.0;
    for B := 1 to High(LPlan.Bars) do
    begin
      LJump := Abs(LPlan.Bars[B].TempoScaleStart - LPlan.Bars[B - 1].TempoScaleEnd);
      if LJump > LMaxJump then LMaxJump := LJump;
    end;
    WriteLn(Format('  5B Snap & RelDrums: cells=%d (mod8=%d), minScale=%.4f, maxJump=%.5f, hits=%d, kickRms=%.4f, snareRms=%.4f',
      [LStream.TotalCells, LStream.TotalCells mod 8, LPlan.MinTempoScale, LMaxJump,
       LStream.PercussionHits, LKickRms, LSnareRms]));

    Check((LStream.TotalCells mod 8) = 0,
      Format('Whole-bar snap must yield total_cells mod 8 = 0 (got %d)', [LStream.TotalCells]));
    Check(LPlan.MinTempoScale >= 0.879,
      Format('Bounded whole-bar snap must enforce MinTempoScale >= 0.88 (got %.4f)', [LPlan.MinTempoScale]));
    Check(LMaxJump <= 0.0002,
      Format('Bar tempo boundary jump must be 0.0000 (got %.5f)', [LMaxJump]));
    Check((LStream.PercussionHits >= 48) and (LKickRms > 0.004) and (LSnareRms > 0.001),
      Format('Relative drum thresholds must fire <0.42 probs (hits=%d kick=%.4f snare=%.4f)',
        [LStream.PercussionHits, LKickRms, LSnareRms]));
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;

  { 5C: Steady-tempo whole-bar snap (HasTempoVariation=False):
        Case 0: 32.0s @ 124 BPM (132 nominal cells, stub=4 -> snaps cleanly to 128)
        Case 1: 23.25s @ 120 BPM (93 nominal cells, stub=5 -> snaps cleanly to 96) }
  LSteadyCorp := DefaultLearnedProductionCorpus;
  LSteadyCorp.Valid := True;
  LSteadyCorp.SourceBarCount := 64;
  LSteadyCorp.SourceClipCount := 1;
  LSteadyCorp.OriginSummary := 'steady-snap-test';
  LSteadyCorp.ArcWeights[SL_ARC_PULSE] := 1.0;
  LSteadyCorp.TexWeights[SL_TEX_WARM_POCKET] := 1.0;
  LSteadyCorp.HasLearnedTempoFeel := True;
  LSteadyCorp.FeelWeights[SL_FEEL_STEADY] := 1.0;
  LSteadyCorp.FeelTrans[SL_FEEL_STEADY, SL_FEEL_STEADY] := 1.0;
  LSteadyCorp.TempoSpreadRatio := 0.01;
  LSteadyCorp.ObservedMinTempoRatio := 0.99;
  LSteadyCorp.ObservedMaxTempoRatio := 1.01;
  for I := 0 to StyleArcCount - 1 do
  begin
    LSteadyCorp.ArcTexCooccur[I, SL_TEX_WARM_POCKET] := 1.0;
    LSteadyCorp.ArcFeelCooccur[I, SL_FEEL_STEADY] := 1.0;
  end;
  for I := 0 to StyleTexCount - 1 do
    LSteadyCorp.TexFeelCooccur[I, SL_FEEL_STEADY] := 1.0;

  for LCase := 0 to 1 do
  begin
    if LCase = 0 then
    begin
      LTargetFrames := 256000; // 32.0s @ 8kHz, 124 BPM -> 132 cells (stub=4) -> 128
      LCaseTempoUs := 483871;
      LExpectedCells := 128;
    end
    else
    begin
      LTargetFrames := 186000; // 23.25s @ 8kHz, 120 BPM -> 93 cells (stub=5) -> 96
      LCaseTempoUs := 500000;
      LExpectedCells := 96;
    end;
    LStarter := MakeStarter;
    LGraph := MakeSimpleGraph(8000);
    LCounter := TDecisionFrameCounter.Create;
    LStream := nil;
    try
      LOpts := DefaultInstrumentalStreamOptions(LTargetFrames);
      LOpts.TempoMicroseconds := LCaseTempoUs;
      LOpts.StepTicks := 240;
      LOpts.TicksPerQuarter := 480;
      LOpts.TailFrames := 400;
      LOpts.SegmentCells := 16;
      LOpts.Seed := Cardinal(5800 + LCase);
      LOpts.EnableProductionGraph := True;
      LOpts.AcousticProfile := LProf;
      LOpts.LearnedProduction := LSteadyCorp;

      LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
        LStarter.CopyPercussion(8000), LGraph, LOpts, LStarter.ContextModel, LCounter.Sink);
      LPlan := LStream.CopyProductionPlan;
      while LStream.ReadOutputs(2048, [6], LBlock, LTaps) do ;

      LMaxJump := 0.0;
      for B := 1 to High(LPlan.Bars) do
      begin
        LJump := Abs(LPlan.Bars[B].TempoScaleStart - LPlan.Bars[B - 1].TempoScaleEnd);
        if LJump > LMaxJump then LMaxJump := LJump;
      end;
      WriteLn(Format('  5C Steady Snap #%d: cells=%d (mod8=%d), decFrames=%d/%d, scale=%.4f..%.4f, var=%s, maxJump=%.5f',
        [LCase, LStream.TotalCells, LStream.TotalCells mod 8, LCounter.TotalFrames, LTargetFrames,
         LPlan.MinTempoScale, LPlan.MaxTempoScale, BoolToStr(LPlan.HasTempoVariation, True), LMaxJump]));

      Check((LStream.TotalCells = LExpectedCells) and ((LStream.TotalCells mod 8) = 0),
        Format('Steady snap #%d expected %d cells (got %d)', [LCase, LExpectedCells, LStream.TotalCells]));
      Check(LCounter.TotalCells = LStream.TotalCells,
        'Steady snap decision cell count must match TotalCells');
      Check(LCounter.TotalFrames = LTargetFrames,
        Format('Steady snap #%d must sum to exact MusicFrames (%d vs %d)',
          [LCase, LCounter.TotalFrames, LTargetFrames]));
      Check(not LPlan.HasTempoVariation,
        Format('Uniform steady snap #%d must keep HasTempoVariation=False', [LCase]));
      Check((LPlan.MinTempoScale >= 0.964) and (LPlan.MaxTempoScale <= 1.036) and
            (Abs(LPlan.MaxTempoScale - LPlan.MinTempoScale) <= 0.0002),
        Format('Steady snap #%d must use uniform alpha in [0.965, 1.035] (got %.4f..%.4f)',
          [LCase, LPlan.MinTempoScale, LPlan.MaxTempoScale]));
      Check(LMaxJump <= 0.0001,
        Format('Steady snap #%d must have 0.00000 boundary jump (got %.5f)', [LCase, LMaxJump]));
    finally
      LStream.Free;
      LCounter.Free;
      LGraph.Free;
      LStarter.Free;
    end;
  end;
end;

{ ============================================================================
  TEST 6: Multi-Profile Instrument & Mix Calibration (48 kHz)
  ============================================================================ }
procedure MeasureSpectralBands(const AMasterStereo: TAudioSamples; const ASr: Integer;
  out ALowPct, AMidPct, AHighPct: Double);
const
  CN = 4096;
  CHop = 2048;
var
  LRe, LIm: TFourierValues;
  LFrames, LPos, I, LBin: Integer;
  LFreq, LMagSq, LLowE, LMidE, LHighE, LTotE: Double;
begin
  LFrames := Length(AMasterStereo) div 2;
  LLowE := 0.0;
  LMidE := 0.0;
  LHighE := 0.0;
  SetLength(LRe, CN);
  SetLength(LIm, CN);
  LPos := 0;
  while LPos + CN <= LFrames do
  begin
    for I := 0 to CN - 1 do
    begin
      LRe[I] := 0.5 * (AMasterStereo[(LPos + I) * 2] + AMasterStereo[(LPos + I) * 2 + 1]) *
                PeriodicHannWeight(I, CN);
      LIm[I] := 0.0;
    end;
    Fourier(LRe, LIm, False);
    for LBin := 1 to CN div 2 do
    begin
      LFreq := LBin * ToFloat64(ASr) / CN;
      LMagSq := LRe[LBin] * LRe[LBin] + LIm[LBin] * LIm[LBin];
      if LFreq < 250.0 then LLowE := LLowE + LMagSq
      else if LFreq < 800.0 then LMidE := LMidE + LMagSq
      else LHighE := LHighE + LMagSq;
    end;
    Inc(LPos, CHop);
  end;
  LTotE := Max(1E-12, LLowE + LMidE + LHighE);
  ALowPct := 100.0 * LLowE / LTotE;
  AMidPct := 100.0 * LMidE / LTotE;
  AHighPct := 100.0 * LHighE / LTotE;
end;

function LinearToDb(const AVal: Double): Double;
begin
  if AVal <= 1E-9 then Result := -180.0
  else Result := 20.0 * Log10(AVal);
end;

procedure RenderProfileMix(const AProfile: TAcousticProfile;
  const AInst0, AInst1, AInst2: String; const ATempoUs: Integer;
  const AHalfTime: Boolean;
  out AMasterRmsDb, AMasterPeakDb, ACrestDb, ALowPct, AMidPct: Double;
  out AStemDb: array of Double);
const
  CSr = 48000;
var
  LDesign: TJSONObject;
  LMix: TStemMixRecipe;
  LGraph: TBusGraph;
  LStarter: TInstrumentalStarter;
  LInsts: array[0..2] of TRecipeInstrument;
  LRoles: TInstrumentalRoles;
  LDrums: TPercussionDefinitions;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCorp: TLearnedProductionCorpus;
  LBlock, LMasterAll: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LStemSq: array[0..5] of Double;
  LMasterSq, LMasterPeak: Double;
  LTotalSamples, LWritePos, I, S: Integer;
begin
  LDesign := StudioAdaptiveSoundDesign('', AProfile, ATempoUs, AInst0, AInst1, AInst2, CSr);
  LStarter := MakeStarter;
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
      if I = 0 then LRoles[I].InstrumentId := AInst0
      else if I = 1 then LRoles[I].InstrumentId := AInst1
      else LRoles[I].InstrumentId := AInst2;
      LRoles[I].OutputBus := I;
    end;
    LDrums := LStarter.CopyPercussion(CSr);
    ApplyAdaptivePercussionProfile(LDrums, AProfile, CSr, AInst1, AInst2);

    LCorp := DefaultLearnedProductionCorpus;
    LCorp.Valid := True;
    LCorp.SourceBarCount := 16;
    LCorp.HasLearnedGroove := True;
    if AHalfTime then
    begin
      LCorp.ArcWeights[SL_ARC_PULSE] := 1.0;
      LCorp.TexWeights[SL_TEX_WARM_POCKET] := 1.0;
      LCorp.DrumStepProb[0, 0] := 0.85; LCorp.DrumStepVel[0, 0] := 0.85;
      LCorp.DrumStepProb[0, 2] := 0.65; LCorp.DrumStepVel[0, 2] := 0.72;
      LCorp.DrumStepProb[1, 4] := 0.90; LCorp.DrumStepVel[1, 4] := 0.88;
      LCorp.DrumStepProb[2, 0] := 0.60; LCorp.DrumStepVel[2, 0] := 0.55;
      LCorp.DrumStepProb[2, 2] := 0.60; LCorp.DrumStepVel[2, 2] := 0.52;
      LCorp.DrumStepProb[2, 4] := 0.60; LCorp.DrumStepVel[2, 4] := 0.55;
      LCorp.DrumStepProb[2, 6] := 0.60; LCorp.DrumStepVel[2, 6] := 0.52;
      LCorp.BassStepProb[0] := 0.80;
      LCorp.ChordStepProb[0] := 0.85;
    end
    else
    begin
      LCorp.ArcWeights[SL_ARC_PEAK] := 0.5;
      LCorp.ArcWeights[SL_ARC_PULSE] := 0.5;
      LCorp.TexWeights[SL_TEX_EIGHTH_DRIVE] := 0.6;
      LCorp.TexWeights[SL_TEX_ARP16_UP] := 0.4;
      for S := 0 to 7 do
      begin
        LCorp.BassStepProb[S] := 0.85;
        LCorp.DrumStepProb[2, S] := 0.75; LCorp.DrumStepVel[2, S] := 0.65;
      end;
      LCorp.DrumStepProb[0, 0] := 0.95; LCorp.DrumStepVel[0, 0] := 0.92;
      LCorp.DrumStepProb[0, 2] := 0.85; LCorp.DrumStepVel[0, 2] := 0.86;
      LCorp.DrumStepProb[0, 4] := 0.95; LCorp.DrumStepVel[0, 4] := 0.92;
      LCorp.DrumStepProb[0, 6] := 0.85; LCorp.DrumStepVel[0, 6] := 0.86;
      LCorp.DrumStepProb[1, 2] := 0.92; LCorp.DrumStepVel[1, 2] := 0.90;
      LCorp.DrumStepProb[1, 6] := 0.92; LCorp.DrumStepVel[1, 6] := 0.90;
      LCorp.ChordStepProb[0] := 0.90;
      LCorp.ChordStepProb[4] := 0.80;
    end;

    { 8 bars at 48 kHz (~15.5s for 124 BPM, 16.0s for 120 BPM) }
    LOpts := DefaultInstrumentalStreamOptions(Round(8.0 * 4.0 * (ATempoUs / 1000000.0) * CSr));
    LOpts.TempoMicroseconds := ATempoUs;
    LOpts.StepTicks := 240;
    LOpts.TicksPerQuarter := 480;
    LOpts.TailFrames := CSr;
    LOpts.SegmentCells := 16;
    LOpts.Seed := 6060;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := AProfile;
    LOpts.LearnedProduction := LCorp;

    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LRoles, LDrums, LGraph, LOpts,
      LStarter.ContextModel);

    SetLength(LMasterAll, (LOpts.MusicFrames + LOpts.TailFrames + 4096) * 2);
    LWritePos := 0;
    LMasterSq := 0.0;
    LMasterPeak := 0.0;
    for S := 0 to 5 do LStemSq[S] := 0.0;

    while LStream.ReadOutputs(2048, [6, 7, 8, 9, 10, 11], LBlock, LTaps) do
    begin
      for I := 0 to High(LBlock) do
      begin
        if LWritePos < Length(LMasterAll) then
        begin
          LMasterAll[LWritePos] := LBlock[I];
          Inc(LWritePos);
        end;
        if LWritePos <= LOpts.MusicFrames * 2 then
        begin
          LMasterSq := LMasterSq + Sqr(ToFloat64(LBlock[I]));
          if Abs(LBlock[I]) > LMasterPeak then LMasterPeak := Abs(LBlock[I]);
        end;
      end;
      if LWritePos <= LOpts.MusicFrames * 2 then
        for S := 0 to 5 do
          for I := 0 to High(LTaps[S]) do
            LStemSq[S] := LStemSq[S] + Sqr(ToFloat64(LTaps[S][I]));
    end;
    LTotalSamples := Min(LWritePos, Integer(LOpts.MusicFrames * 2));
    SetLength(LMasterAll, LTotalSamples);

    AMasterRmsDb := LinearToDb(Sqrt(LMasterSq / Max(1, LTotalSamples)));
    AMasterPeakDb := LinearToDb(LMasterPeak);
    ACrestDb := AMasterPeakDb - AMasterRmsDb;
    for S := 0 to 5 do
      if S <= High(AStemDb) then
        AStemDb[S] := LinearToDb(Sqrt(LStemSq[S] / Max(1, LTotalSamples)));
    MeasureSpectralBands(LMasterAll, CSr, ALowPct, AMidPct, LMasterPeak);
  finally
    LStream.Free;
    LGraph.Free;
    for I := 0 to 2 do LInsts[I].Free;
    LStarter.Free;
    LDesign.Free;
  end;
end;

procedure Test6MultiProfileMixCalibration;
var
  LLofiRecipe: TInstrumentRecipe;
  LProfLofi, LProfSynth: TAcousticProfile;
  LLofiRms, LLofiPeak, LLofiCrest, LLofiLow, LLofiMid: Double;
  LSynthRms, LSynthPeak, LSynthCrest, LSynthLow, LSynthMid: Double;
  LLofiStems, LSynthStems: array[0..5] of Double;
begin
  WriteLn('--- Test 6: Multi-Profile Instrument & Mix Calibration (48 kHz) ---');

  { Verify 2-zone lofi-keys recipe structure }
  LLofiRecipe := FindInstrumentRecipe(BuiltInInstrumentRecipes, 'lofi-keys');
  Check((Length(LLofiRecipe.Zones) = 2) and
        (LLofiRecipe.Zones[0].Source.Kind = iskUnison) and
        (LLofiRecipe.Zones[1].Source.Kind = iskPm),
    'lofi-keys must be upgraded 2-zone (Unison body + PM Rhodes tine)');

  { Dark Mellow Profile: sub-bass + lofi-keys + soft-lead }
  LProfLofi := DefaultAcousticProfile;
  LProfLofi.Valid := True;
  LProfLofi.Brightness01 := 0.04;
  LProfLofi.SubWeight01 := 0.45;
  LProfLofi.SpaceTail01 := 0.48;
  LProfLofi.StereoWidth01 := 0.55;
  LProfLofi.Grit01 := 0.11;
  LProfLofi.Punch01 := 0.38;
  LProfLofi.SubBeatDrive01 := 0.12;
  LProfLofi.BassPulse01 := 0.15;
  LProfLofi.DynamicRange01 := 0.25;
  LProfLofi.DrumPresence01 := 0.45;
  LProfLofi.PulseSubdivision := 2;
  LProfLofi.TimbreFamily := atfElectronicSynth;

  RenderProfileMix(LProfLofi, 'sub-bass', 'lofi-keys', 'soft-lead', 483871, True,
    LLofiRms, LLofiPeak, LLofiCrest, LLofiLow, LLofiMid, LLofiStems);
  WriteLn(Format('  6A Dark Mellow: RMS=%.1fdB Peak=%.1fdB Crest=%.1fdB | <250Hz=%.1f%% 250-800Hz=%.1f%%',
    [LLofiRms, LLofiPeak, LLofiCrest, LLofiLow, LLofiMid]));
  WriteLn(Format('     Stems(dB): Bass=%.1f Keys=%.1f Lead=%.1f Kick=%.1f Snare=%.1f Hat=%.1f',
    [LLofiStems[0], LLofiStems[1], LLofiStems[2], LLofiStems[3], LLofiStems[4], LLofiStems[5]]));

  Check(LLofiPeak <= -0.1, Format('Dark mellow mix must not clip (peak=%.2fdB)', [LLofiPeak]));
  Check(LLofiLow < 60.0, Format('Dark mellow <250Hz energy must stay < 60%% (got %.1f%%)', [LLofiLow]));
  Check(LLofiMid >= 30.0, Format('Dark mellow 250-800Hz energy must be >= 30%% (got %.1f%%)', [LLofiMid]));
  Check(LLofiCrest >= 12.0, Format('Dark mellow crest must stay airy >= 12.0 dB (got %.1f dB)', [LLofiCrest]));
  Check(LLofiStems[1] >= LLofiStems[0] - 4.0,
    Format('lofi-keys (%.1fdB) must stay balanced with sub-bass (%.1fdB)', [LLofiStems[1], LLofiStems[0]]));
  Check((LLofiStems[3] >= LLofiStems[0] - 7.5) and (LLofiStems[4] >= LLofiStems[0] - 8.5),
    Format('Kick (%.1fdB) & Snare (%.1fdB) must not be buried under sub-bass (%.1fdB)',
      [LLofiStems[3], LLofiStems[4], LLofiStems[0]]));

  { Driving Synthwave Profile: analog-bass + unison-pad + soft-lead }
  LProfSynth := DefaultAcousticProfile;
  LProfSynth.Valid := True;
  LProfSynth.Brightness01 := 0.55;
  LProfSynth.SubWeight01 := 0.72;
  LProfSynth.SpaceTail01 := 0.62;
  LProfSynth.StereoWidth01 := 0.75;
  LProfSynth.Grit01 := 0.45;
  LProfSynth.Punch01 := 0.65;
  LProfSynth.SubBeatDrive01 := 0.88;
  LProfSynth.BassPulse01 := 0.85;
  LProfSynth.DynamicRange01 := 0.16;
  LProfSynth.DrumPresence01 := 0.68;
  LProfSynth.PulseSubdivision := 4;
  LProfSynth.TimbreFamily := atfElectronicSynth;

  RenderProfileMix(LProfSynth, 'analog-bass', 'unison-pad', 'soft-lead', 500000, False,
    LSynthRms, LSynthPeak, LSynthCrest, LSynthLow, LSynthMid, LSynthStems);
  WriteLn(Format('  6B Synthwave:   RMS=%.1fdB Peak=%.1fdB Crest=%.1fdB | <250Hz=%.1f%% 250-800Hz=%.1f%%',
    [LSynthRms, LSynthPeak, LSynthCrest, LSynthLow, LSynthMid]));
  Check(LSynthPeak <= -0.1, Format('Synthwave mix must not clip (peak=%.2fdB)', [LSynthPeak]));
  Check((LSynthRms >= -14.5) and (LSynthRms <= -9.5),
    Format('Synthwave RMS must stay punchy in -14.5..-9.5 dB (got %.1fdB)', [LSynthRms]));
  Check(LSynthRms > LLofiRms + 1.0,
    Format('Driving Synthwave (%.1fdB) must master louder than airy Lo-Fi (%.1fdB)',
      [LSynthRms, LLofiRms]));
end;

{ ============================================================================
  TEST 7: End-to-End LearnStudioPlaylist (Quiet-Tail, Tempo Lock & Beat-1)
  ============================================================================ }
procedure BuildPlaylistItem(const AEntry: TJSONObject; const ADiscRev: Integer;
  out APlaylist: TJSONObject);
var
  LItems: TJSONArray;
  LItem: TJSONObject;
begin
  APlaylist := TJSONObject.Create;
  APlaylist.Add('format', StudioPlaylistFormat);
  LItems := TJSONArray.Create;
  APlaylist.Add('items', LItems);
  LItem := TJSONObject.Create;
  LItems.Add(LItem);
  LItem.Add('kind', 'library');
  LItem.Add('id', AEntry.Strings['entry_id']);
  LItem.Add('snapshot_sha256', AEntry.Strings['entry_snapshot_sha256']);
  LItem.Add('discovery_revision', ADiscRev);
  LItem.Add('title', AEntry.Strings['original_name']);
  LItem.Add('sample_rate', AEntry.Int64s['sample_rate']);
  LItem.Add('frame_count', AEntry.Int64s['frame_count']);
  LItem.Add('influence', 1);
  LItem.Add('extent', 'whole');
  LItem.Add('clips', TJSONArray.Create);
end;

procedure Test7LearnStudioPlaylistEndToEnd(const ARoot: String);
const
  CSr = 24000;
var
  LCatalog, LLibrary, LCache, LWavPath, LOutlierPath, LOldDir: String;
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LDiscovery, LPlaylist, LReceipt, LWarmReceipt, LWinObj: TJSONObject;
  LEntries, LProvWins: TJSONArray;
  LCold, LWarm: TMusicalCorpus;
  LStyle: TLearnedStyleGraph;
  LContribs: TMusicalCorpusContributions;
  LSeed: Cardinal;
  LOutBpm, LWinBpm, LMinWinBpm, LMaxWinBpm: Double;
  I, LShift: Integer;
  procedure CheckActivity(const AReceipt: TJSONObject);
  var
    Rows: TJSONArray;
    Counts, Total: TJSONObject;
    J, N, K, H: Integer;
  begin
    Rows := AReceipt.Arrays['provider_windows'];
    Total := AReceipt.Objects['source_activity'];
    N := 0;
    K := 0;
    H := 0;
    for J := 0 to Rows.Count - 1 do
    begin
      Counts := Rows.Objects[J].Objects['source_activity'];
      Check((Counts.Integers['cells'] >= Rows.Objects[J].Arrays['admitted_cells'].Count) and
        (Counts.Integers['cells'] = Counts.Integers['periodic'] + Counts.Integers['spectral'] +
          Counts.Integers['unknown'] + Counts.Integers['silence']),
        'Every source step must have one pitch origin before admission');
      Check((Counts.Integers['bass_in_chord'] <= Counts.Integers['bass_with_chord']) and
        (Counts.Integers['three_voices'] <= Counts.Integers['bass_with_chord']) and
        (Counts.Integers['bass_with_chord'] <= Counts.Integers['periodic'] + Counts.Integers['spectral']),
        'Joint voicing counts must fit the pitched source steps');
      Inc(N, Counts.Integers['cells']);
      if Counts.Booleans['kit_eligible'] then
      begin
        Inc(K);
        Inc(H, Counts.Integers['drum_candidates']);
      end;
    end;
    Check((Total.Integers['windows'] = Rows.Count) and (N > 0) and
      (Total.Integers['cells'] = N) and (Total.Integers['kit_windows'] = K) and
      (Total.Integers['kit_eligible_candidates'] = H),
      'Full provider windows must count once, with percussion eligibility applied separately');
  end;
begin
  WriteLn('--- Test 7: End-to-End LearnStudioPlaylist (Multi-Window, Tail Guard, Consensus & Beat-1) ---');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibrary := IncludeTrailingPathDelimiter(ARoot) + 'library';
  LCache := IncludeTrailingPathDelimiter(ARoot) + 'cache';
  Check(ForceDirectories(LLibrary + PathDelim + 'collections' + PathDelim + 'DeepDive'),
    'Create test library dir');

  { 7A: 66s WAV (3 windows: 30s + 30s + 6s)
        Win0 (0..30s): 8s quiet intro + 22s 124 BPM half-time boom-bap
        Win1 (30..60s): 30s 124 BPM half-time boom-bap (naturally +4 steps shifted!)
        Win2 (60..66s): -24 dB quiet fade-out outro tail (gain=0.06, ~2-3 bars) }
  SetLength(LSamples, 66 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  AddWarmChord(LSamples, CSr, 0, 8 * CSr, [57, 60, 64], 0.035);
  LSeed := 7001;
  RenderGrooveSegment(LSamples, CSr, 8.0, 60.0, 124.0, True, False, 0.0, 1.0, LSeed);
  AddWarmChord(LSamples, CSr, 60 * CSr, 6 * CSr, [53, 57, 60], 0.025);
  NormalizePeak(LSamples, 0.90);
  LWavPath := LLibrary + PathDelim + 'collections' + PathDelim + 'DeepDive' + PathDelim + 'LofiMultiWin.wav';
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SaveWavePcm16(LWavPath, LClip);
  finally
    LClip.Free;
  end;

  { 7B: 90s WAV (3 windows: 30s + 30s + 30s) for Cross-Window Consensus Outlier Re-Grid
        Win0 (0..30s): sparse 84 BPM pulse (near 2/3 subharmonic of 124 BPM!)
        Win1 (30..60s): strong 124 BPM groove
        Win2 (60..90s): strong 124 BPM groove }
  SetLength(LSamples, 90 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeed := 7002;
  RenderGrooveSegment(LSamples, CSr, 0.0, 30.0, 84.0, False, False, 0.0, 0.45, LSeed);
  RenderGrooveSegment(LSamples, CSr, 30.0, 90.0, 124.0, True, False, 0.0, 1.0, LSeed);
  NormalizePeak(LSamples, 0.90);
  LOutlierPath := LLibrary + PathDelim + 'collections' + PathDelim + 'DeepDive' + PathDelim + 'OutlierRegrid.wav';
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SaveWavePcm16(LOutlierPath, LClip);
  finally
    LClip.Free;
  end;

  LOldDir := GetCurrentDir;
  LDiscovery := nil;
  LPlaylist := nil;
  LReceipt := nil;
  LWarmReceipt := nil;
  LCold := nil;
  LWarm := nil;
  try
    SetCurrentDir(ARoot);
    LDiscovery := DiscoverStudioLibrary(LCatalog, LLibrary);
    LEntries := LDiscovery.Arrays['entries'];
    Check(LEntries.Count = 2, 'Expected 2 discovered synthetic fixtures');

    { Find LofiMultiWin.wav entry }
    I := 0;
    if Pos('LofiMultiWin', LEntries.Objects[1].Strings['original_name']) > 0 then I := 1;
    BuildPlaylistItem(LEntries.Objects[I], LDiscovery.Integers['revision'], LPlaylist);

    { Cold run 7A }
    LCold := LearnStudioPlaylist(LCatalog, LLibrary, LCache, 'universal-7a-cold', LPlaylist, LReceipt);
    Check(LReceipt.Strings['analysis_policy'] = StudioPlaylistAnalysisPolicy,
      'Receipt must record updated v6 analysis_policy');
    Check(LReceipt.Arrays['sources'].Objects[0].Int64s['analyzed_frames'] = Int64(66) * CSr,
      'Quiet tail must remain honestly counted in analyzed_frames');
    Check((LReceipt.Arrays['sources'].Objects[0].Integers['windows'] = 3) and
          (LReceipt.Arrays['sources'].Objects[0].Integers['measured_windows'] = 3) and
          (LReceipt.Arrays['sources'].Objects[0].Integers['cache_hits'] = 0),
      'Cold 66s clip must measure all 3 windows');
    CheckActivity(LReceipt);

    LProvWins := LReceipt.Arrays['provider_windows'];
    Check(LProvWins.Count = 2,
      Format('Quiet -24 dB tail Win2 must be excluded from admitted windows (got %d)', [LProvWins.Count]));
    LOutBpm := 60000000.0 / LReceipt.Integers['output_tempo_microseconds'];
    WriteLn(Format('  7A Multi-Window: outBpm=%.2f, admittedWins=%d/3 (Win0=%.2f Win1=%.2f)',
      [LOutBpm, LProvWins.Count,
       60000000.0 / LProvWins.Objects[0].Integers['tempo_microseconds'],
       60000000.0 / LProvWins.Objects[1].Integers['tempo_microseconds']]));
    Check(Abs(LOutBpm - 124.0) <= 2.5,
      Format('Consensus output tempo must lock onto ~124 BPM (got %.2f)', [LOutBpm]));

    { Verify Beat-1 Graph-1 block snapping on every admitted contribution }
    LContribs := LCold.CopyContributions;
    Check(Length(LContribs) >= 2, 'Corpus must contain admitted Beat-1 blocks');
    for I := 0 to High(LContribs) do
    begin
      LWinObj := LProvWins.Objects[LContribs[I].RunIndex];
      LShift := LWinObj.Integers['downbeat_shift'];
      Check(((LContribs[I].FirstCell - LShift) mod 8) = 0,
        Format('Graph-1 block %d FirstCell=%d must align to downbeat_shift=%d',
          [I, LContribs[I].FirstCell, LShift]));
      Check((LContribs[I].CellCount mod 8) = 0,
        Format('Graph-1 block %d CellCount=%d must be exact multiple of 8',
          [I, LContribs[I].CellCount]));
    end;

    { Verify Beat-1 aligned DrumStepProb in learned_style }
    LStyle := DecodeLearnedStyleGraph(LReceipt.Objects['learned_style']);
    Check(LStyle.Valid and LStyle.ProductionCorpus.Valid and LStyle.ProductionCorpus.HasLearnedGroove,
      'Learned style must carry valid aligned groove');
    WriteLn(Format('  7A Aligned Groove: Kick[0]=%.2f [2]=%.2f | Snare[4]=%.2f | Snare[3]=%.2f [7]=%.2f',
      [LStyle.ProductionCorpus.DrumStepProb[0, 0], LStyle.ProductionCorpus.DrumStepProb[0, 2],
       LStyle.ProductionCorpus.DrumStepProb[1, 4],
       LStyle.ProductionCorpus.DrumStepProb[1, 3], LStyle.ProductionCorpus.DrumStepProb[1, 7]]));
    Check(LStyle.ProductionCorpus.DrumStepProb[0, 0] >= 0.55,
      Format('Aligned Kick[0] must peak strongly (got %.2f)', [LStyle.ProductionCorpus.DrumStepProb[0, 0]]));
    Check((LStyle.ProductionCorpus.DrumStepProb[1, 4] >= 0.55) and
          (LStyle.ProductionCorpus.DrumStepProb[1, 3] < 0.25) and
          (LStyle.ProductionCorpus.DrumStepProb[1, 7] < 0.25),
      Format('Aligned Snare must peak on even step 4, never 3 or 7 (s4=%.2f s3=%.2f s7=%.2f)',
        [LStyle.ProductionCorpus.DrumStepProb[1, 4],
         LStyle.ProductionCorpus.DrumStepProb[1, 3],
         LStyle.ProductionCorpus.DrumStepProb[1, 7]]));

    { Warm run 7A: verify v4 .pbt.json cache hits & exact revision parity }
    LWarm := LearnStudioPlaylist(LCatalog, LLibrary, LCache, 'universal-7a-warm', LPlaylist, LWarmReceipt);
    Check((LWarmReceipt.Arrays['sources'].Objects[0].Integers['measured_windows'] = 0) and
          (LWarmReceipt.Arrays['sources'].Objects[0].Integers['cache_hits'] = 3),
      'Warm run must hit v4 caches for all 3 windows with 0 WAV re-measures');
    Check(LWarm.RevisionIdentity = LCold.RevisionIdentity,
      'Warm cache reuse must produce bit-identical corpus revision');
    CheckActivity(LWarmReceipt);
    Check(LWarmReceipt.Objects['source_activity'].AsJSON = LReceipt.Objects['source_activity'].AsJSON,
      'Warm proposal cache must reproduce the same source activity');

    FreeAndNil(LCold);
    FreeAndNil(LWarm);
    FreeAndNil(LReceipt);
    FreeAndNil(LWarmReceipt);
    FreeAndNil(LPlaylist);

    { 7B: Cross-Window Consensus Outlier Re-Gridding (84 BPM Win0 + 124 BPM Win1 & Win2) }
    I := 0;
    if Pos('OutlierRegrid', LEntries.Objects[1].Strings['original_name']) > 0 then I := 1;
    BuildPlaylistItem(LEntries.Objects[I], LDiscovery.Integers['revision'], LPlaylist);

    LCold := LearnStudioPlaylist(LCatalog, LLibrary, LCache, 'universal-7b-cold', LPlaylist, LReceipt);
    LProvWins := LReceipt.Arrays['provider_windows'];
    Check(LProvWins.Count = 3,
      Format('OutlierRegrid must admit all 3 non-quiet windows (got %d)', [LProvWins.Count]));
    LMinWinBpm := 1e9;
    LMaxWinBpm := 0.0;
    for I := 0 to LProvWins.Count - 1 do
    begin
      LWinObj := LProvWins.Objects[I];
      Check((LWinObj.Integers['measured_tempo_microseconds'] > 0) and
        (LWinObj.Floats['tempo_confidence'] >= 0) and
        (LWinObj.Floats['tempo_confidence'] <= 1) and
        (LWinObj.Booleans['tempo_regridded'] =
          (LWinObj.Integers['measured_tempo_microseconds'] <>
           LWinObj.Integers['tempo_microseconds'])), 'Trace original and applied window clocks');
      LWinBpm := 60000000.0 / LWinObj.Integers['tempo_microseconds'];
      if LWinBpm < LMinWinBpm then LMinWinBpm := LWinBpm;
      if LWinBpm > LMaxWinBpm then LMaxWinBpm := LWinBpm;
    end;
    LOutBpm := 60000000.0 / LReceipt.Integers['output_tempo_microseconds'];
    WriteLn(Format('  7B Outlier Re-Grid: outBpm=%.2f, winBpmRange=%.2f..%.2f',
      [LOutBpm, LMinWinBpm, LMaxWinBpm]));
    Check((Abs(LOutBpm - 124.0) <= 2.5) and ((LMaxWinBpm - LMinWinBpm) <= 4.0),
      Format('Pass-2 consensus re-grid must lock outlier Win0 to ~124 BPM (range=%.2f..%.2f)',
        [LMinWinBpm, LMaxWinBpm]));

    { Warm run 7B: verify locked |tempo= cache key hits cleanly }
    LWarm := LearnStudioPlaylist(LCatalog, LLibrary, LCache, 'universal-7b-warm', LPlaylist, LWarmReceipt);
    Check((LWarmReceipt.Arrays['sources'].Objects[0].Integers['measured_windows'] = 0) and
          (LWarmReceipt.Arrays['sources'].Objects[0].Integers['cache_hits'] = 3),
      'Warm run of re-gridded clip must reuse both default and |tempo= caches');
    Check(LWarm.RevisionIdentity = LCold.RevisionIdentity,
      'Warm re-grid run must preserve exact revision identity');
    Check((LReceipt.Integers['output_tempo_microseconds'] =
      LWarmReceipt.Integers['output_tempo_microseconds']) and
      (LProvWins.AsJSON = LWarmReceipt.Arrays['provider_windows'].AsJSON),
      'Cached timing evidence and final tempo must replay exactly');
  finally
    SetCurrentDir(LOldDir);
    LCold.Free;
    LWarm.Free;
    LReceipt.Free;
    LWarmReceipt.Free;
    LPlaylist.Free;
    LDiscovery.Free;
  end;
  WriteLn('  OK: End-to-end LearnStudioPlaylist (7A + 7B) passed cleanly.');
end;

{ ============================================================================
  TEST 8: Defects A/B/C, Pass 3 fx_space, .pysg JSON, Pins & Dynamic FX Sends
  ============================================================================ }
procedure Test8DefectsPass3FxSpaceAndDynamicSends(const ARoot: String);
const
  CSr = 24000;
var
  { 8A }
  LCorpTrap: TLearnedProductionCorpus;
  LProf, LProfPad, LProfRock, LProfRt, LProfLeg, LOverProf: TAcousticProfile;
  LPlan: TProductionPlan;
  LSeed, B, I, J, LPulseCount, LMidIntroCount, LDropRun, LMaxDropRun: Integer;
  { 8B }
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LDesign: TJSONObject;
  LMix: TStemMixRecipe;
  LRec1: TInstrumentRecipe;
  LHasLp, LHasHs, LHasDrive, LHasTapeWarm, LHasTapeEcho, LHasPlainDelay, LHasWidth, LHasAmpCab: Boolean;
  LEchoDelayMs, LMonoBelowHz: Double;
  { 8C }
  LCandBpms, LCandScores: array of Double;
  LBpm, LConf: Double;
  LSeedRng: Cardinal;
  LFrame: Integer;
  { 8D }
  LGrid: TProposedMusicalGrid;
  LBarTempos: TBarTempoObservations;
  LBarFx: TBarFxObservations;
  LCorpFx, LCorpRt, LCorpLeg: TLearnedProductionCorpus;
  LProfJson, LCorpJson: TJSONObject;
  { 8E }
  LMgObj, LAcObj, LPinRow: TJSONObject;
  LPinsArr: TJSONArray;
  LProdPins: TProductionBarPins;
  LPhrasePins: TPhrasePins;
  LHasMg, LHasAc, LRejectedBadFx: Boolean;
  { 8F }
  LFxCatalog: String;
  LLevels: TJSONArray;
  LDryMix: TStemMixRecipe;
  LOut: TStudioInstrumentalOutput;
  LOutRes: TJSONObject;
  LBlkMaster: TAudioSamples;
  LBlkStems: TBusSampleBlocks;
  LStemClips: array[0..5] of TAudioClip;
  LMasterClip: TAudioClip;
  LPos, LChunk, F, LGlobalF: Integer;
  LV, LBassTailPeak, LKickTailPeak, LHarmTailSq, LLeadEchoSq, LLeadEarlyPeak, LSnareTailSq, LMaxSumDiff, LSumL, LSumR: Double;

  function HasEffectKind(const AEffects: TEffectRecipes; const AKind: TCatalogEffect;
    out AIdx: Integer): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    AIdx := -1;
    for K := 0 to High(AEffects) do
      if AEffects[K].Settings.Kind = AKind then
      begin
        AIdx := K;
        Exit(True);
      end;
  end;

begin
  WriteLn('--- Test 8: Defects A/B/C, Pass 3 fx_space, .pysg JSON, Pins & Dynamic FX Sends ---');

  { 8A: Defect A — 20-seed Pass 0 (macro_arc) absorbing-trap regression }
  LCorpTrap := DefaultLearnedProductionCorpus;
  LCorpTrap.Valid := True;
  LCorpTrap.SourceBarCount := 64;
  LCorpTrap.SourceClipCount := 1;
  LCorpTrap.OriginSummary := 'defect-a-trap';
  LCorpTrap.ArcWeights[SL_ARC_INTRO] := 0.05;
  LCorpTrap.ArcWeights[SL_ARC_PULSE] := 0.56;
  LCorpTrap.ArcWeights[SL_ARC_LIFT] := 0.14;
  LCorpTrap.ArcWeights[SL_ARC_PEAK] := 0.12;
  LCorpTrap.ArcWeights[SL_ARC_DROP] := 0.08;
  LCorpTrap.ArcWeights[SL_ARC_RESOLVE] := 0.05;
  LCorpTrap.ArcTrans[SL_ARC_PULSE, SL_ARC_PULSE] := 0.72;
  LCorpTrap.ArcTrans[SL_ARC_PULSE, SL_ARC_LIFT] := 0.18;
  LCorpTrap.ArcTrans[SL_ARC_PULSE, SL_ARC_PEAK] := 0.08;
  LCorpTrap.ArcTrans[SL_ARC_PULSE, SL_ARC_DROP] := 0.02;
  LCorpTrap.ArcTrans[SL_ARC_DROP, SL_ARC_DROP] := 0.85;
  LCorpTrap.ArcTrans[SL_ARC_DROP, SL_ARC_INTRO] := 0.15;
  LCorpTrap.ArcTrans[SL_ARC_INTRO, SL_ARC_INTRO] := 0.90;
  LCorpTrap.ArcTrans[SL_ARC_INTRO, SL_ARC_PULSE] := 0.10;
  LCorpTrap.TexWeights[SL_TEX_WARM_POCKET] := 0.75;
  LCorpTrap.TexWeights[SL_TEX_OPEN_WASH] := 0.25;
  for I := 0 to StyleArcCount - 1 do
  begin
    LCorpTrap.ArcTexCooccur[I, SL_TEX_WARM_POCKET] := 0.75;
    LCorpTrap.ArcTexCooccur[I, SL_TEX_OPEN_WASH] := 0.25;
  end;
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.SpaceTail01 := 0.55;
  LProf.DrumPresence01 := 0.55;
  for LSeed := 8000 to 8019 do
  begin
    LPlan := SolveWfcProductionPlan(24, LProf, Cardinal(LSeed), nil, LCorpTrap);
    Check(LPlan.Solved and (Length(LPlan.Bars) = 24) and (LPlan.PassCount = WfcProductionPassCount),
      Format('8A seed %d must solve 7-pass 24-bar plan', [LSeed]));
    LPulseCount := 0;
    LMidIntroCount := 0;
    LDropRun := 0;
    LMaxDropRun := 0;
    for B := 0 to 23 do
    begin
      if LPlan.Bars[B].Arc = pakPulse then Inc(LPulseCount);
      if (B >= 4) and (LPlan.Bars[B].Arc = pakIntro) then Inc(LMidIntroCount);
      if LPlan.Bars[B].Arc = pakDrop then
      begin
        Inc(LDropRun);
        if LDropRun > LMaxDropRun then LMaxDropRun := LDropRun;
      end
      else
        LDropRun := 0;
    end;
    Check(LMidIntroCount = 0,
      Format('8A seed %d emitted %d mid-song arc_intro bars', [LSeed, LMidIntroCount]));
    Check(LMaxDropRun <= 2,
      Format('8A seed %d emitted %d consecutive unpinned arc_drop bars', [LSeed, LMaxDropRun]));
    Check(LPulseCount >= 8,
      Format('8A seed %d dominant arc_pulse collapsed (%d/24 bars)', [LSeed, LPulseCount]));
  end;
  WriteLn('  8A Defect A (20-seed Pass 0 trap): 0 mid-song intro, <=2 drop runs, dominant pulse preserved.');

  { 8B: Defect B — clean stereo pad Grit01 + StudioAdaptiveSoundDesign clean pad vs rock amp }
  SetLength(LSamples, 8 * CSr * 2);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for I := 0 to 8 * CSr - 1 do
  begin
    LV := I / ToFloat64(CSr);
    LSumL := (0.24 * Sin(2.0 * Pi * 220.0 * LV) + 0.18 * Sin(2.0 * Pi * 261.63 * LV) +
              0.15 * Sin(2.0 * Pi * 329.63 * LV)) * Min(1.0, LV / 0.35);
    LSumR := (0.24 * Sin(2.0 * Pi * 220.6 * LV + 0.7) + 0.18 * Sin(2.0 * Pi * 262.2 * LV + 1.1) +
              0.15 * Sin(2.0 * Pi * 330.3 * LV + 0.5)) * Min(1.0, LV / 0.35);
    LSamples[2 * I] := ToFloat32(LSumL);
    LSamples[2 * I + 1] := ToFloat32(LSumR);
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    LProfPad := MeasureAcousticProfile(LClip, 500000);
  finally
    LClip.Free;
  end;
  WriteLn(Format('  8B Clean stereo pad Grit01=%.3f (GuitarFuzz01=%.3f, SpaceTail01=%.3f)',
    [LProfPad.Grit01, LProfPad.GuitarFuzz01, LProfPad.SpaceTail01]));
  Check(LProfPad.Grit01 < 0.40,
    Format('8B Clean stereo pad must not trigger high Grit01 (got %.3f)', [LProfPad.Grit01]));

  { Verify StudioAdaptiveSoundDesign gates synth drive on LEffectiveSynthGrit >= 0.48,
    uses ceTapeWarmth on warm low-brightness/low-fuzz synth, locks ceTapeEcho to
    EchoDelayBeatRatio, adds ceStereoWidth(135 Hz) on Master, and keeps TailSeconds >= 2.8..3.6 }
  LProfPad := DefaultAcousticProfile;
  LProfPad.Valid := True;
  LProfPad.Brightness01 := 0.24;
  LProfPad.SpaceTail01 := 0.80;
  LProfPad.StereoWidth01 := 0.72;
  LProfPad.Grit01 := 0.52;        // High raw grit, but clean spacious synth (LGFuzz=0.05 -> EffGrit ~ 0.24)
  LProfPad.GuitarFuzz01 := 0.05;
  LProfPad.KeyDownBloom01 := 0.65;
  LProfPad.EchoStrength01 := 0.55;
  LProfPad.EchoDelayBeatRatio := 1.00;
  LProfPad.ModulationDepth01 := 0.48;
  LProfPad.TimbreFamily := atfElectronicSynth;
  LDesign := StudioAdaptiveSoundDesign('', LProfPad, 500000, 'analog-bass', 'unison-pad', 'soft-lead', 48000);
  try
    Check(LDesign <> nil, '8B clean synth adaptive design must build');
    LRec1 := DecodeStudioInstrumentRecipe(LDesign.Arrays['instruments'].Objects[1]);
    LMix := DecodeStudioMixRecipe(LDesign.Objects['mix'], 48000);
    Check(LRec1.Zones[0].Voice.Envelope.AttackSeconds > 0.05,
      Format('8B clean unison-pad attack must stay lush (>0.05s, got %.3f)', [LRec1.Zones[0].Voice.Envelope.AttackSeconds]));
    LHasLp := HasEffectKind(LMix.Parts[1].Effects, ceLowPass, I);
    LHasHs := HasEffectKind(LMix.Parts[1].Effects, ceHighShelf, I);
    LHasDrive := HasEffectKind(LMix.Parts[1].Effects, ceDrive, I);
    LHasTapeWarm := HasEffectKind(LMix.Parts[1].Effects, ceTapeWarmth, I);
    Check(LHasLp and LHasHs and (not LHasDrive) and LHasTapeWarm,
      '8B clean warm synth pad must keep ceLowPass + ceHighShelf + ceTapeWarmth and skip harsh ceDrive');
    LHasDrive := HasEffectKind(LMix.Parts[2].Effects, ceDrive, I);
    LHasTapeWarm := HasEffectKind(LMix.Parts[2].Effects, ceTapeWarmth, I);
    LHasTapeEcho := HasEffectKind(LMix.Parts[2].Effects, ceTapeEcho, J);
    LHasPlainDelay := HasEffectKind(LMix.Parts[2].Effects, ceDelay, I);
    Check((not LHasDrive) and LHasTapeWarm and LHasTapeEcho and (not LHasPlainDelay),
      '8B clean warm synth lead must use ceTapeWarmth + ceTapeEcho (not ceDrive / plain ceDelay)');
    LEchoDelayMs := CatalogEffectValue(LMix.Parts[2].Effects[J].Settings, 'delay_ms');
    Check(Abs(LEchoDelayMs - 500.0) <= 1.0,
      Format('8B lead ceTapeEcho delay_ms must lock to 1.00 * 500ms (got %.1f)', [LEchoDelayMs]));
    LHasWidth := HasEffectKind(LMix.MasterEffects, ceStereoWidth, J);
    Check(LHasWidth, '8B non-acoustic Master bus must include ceStereoWidth');
    LMonoBelowHz := CatalogEffectValue(LMix.MasterEffects[J].Settings, 'mono_below_hz');
    Check(Abs(LMonoBelowHz - 135.0) <= 0.5,
      Format('8B Master ceStereoWidth mono_below_hz must be 135 Hz (got %.1f)', [LMonoBelowHz]));
    Check(LMix.TailSeconds >= 3.1,
      Format('8B spacious/blooming mix TailSeconds must be >= 3.1s (got %.2f)', [LMix.TailSeconds]));
  finally
    LDesign.Free;
  end;

  { Verify Rock Band still gets fierce ceAmpCab untouched }
  LProfRock := DefaultAcousticProfile;
  LProfRock.Valid := True;
  LProfRock.Brightness01 := 0.58;
  LProfRock.SpaceTail01 := 0.28;
  LProfRock.Grit01 := 0.72;
  LProfRock.GuitarFuzz01 := 0.78;
  LProfRock.CymbalWash01 := 0.52;
  LProfRock.DrumPresence01 := 0.75;
  LProfRock.EchoDelayBeatRatio := 0.50;
  LProfRock.TimbreFamily := atfRockGuitar;
  LDesign := StudioAdaptiveSoundDesign('stoner rock', LProfRock, 500000, 'picked-rock-bass', 'crunch-guitar', 'fuzz-guitar', 48000);
  try
    Check(LDesign <> nil, '8B rock adaptive design must build');
    LMix := DecodeStudioMixRecipe(LDesign.Objects['mix'], 48000);
    LHasAmpCab := HasEffectKind(LMix.Parts[1].Effects, ceAmpCab, I) and
                  HasEffectKind(LMix.Parts[2].Effects, ceAmpCab, J);
    Check(LHasAmpCab, '8B rock band rhythm & lead guitars must preserve fierce ceAmpCab');
    LHasTapeEcho := HasEffectKind(LMix.Parts[2].Effects, ceTapeEcho, J);
    Check(LHasTapeEcho, '8B rock lead must use ceTapeEcho');
    LEchoDelayMs := CatalogEffectValue(LMix.Parts[2].Effects[J].Settings, 'delay_ms');
    Check(Abs(LEchoDelayMs - 250.0) <= 1.0,
      Format('8B rock lead ceTapeEcho must lock to 0.50 * 500ms = 250ms (got %.1f)', [LEchoDelayMs]));
    Check((Length(LMix.Parts[4].Effects) > 0) and
          ((LMix.Parts[4].Effects[High(LMix.Parts[4].Effects)].Settings.Kind <> ceGain) or
           (CatalogEffectValue(LMix.Parts[4].Effects[High(LMix.Parts[4].Effects)].Settings, 'gain_db') <= 1.5)),
      '8B rock snare trailing makeup ceGain must stay <= 1.5 dB (or omitted) for parallel gated hall headroom');
    Check(HasEffectKind(LMix.Parts[4].Effects, ceDrive, J) and
          (CatalogEffectValue(LMix.Parts[4].Effects[J].Settings, 'mix') <= 0.45),
      '8B rock snare ceDrive must stay parallel (mix <= 0.45) to preserve natural drum dynamics');
    Check(LMix.TailSeconds >= 2.8,
      Format('8B rock mix TailSeconds must be >= 2.8s (got %.2f)', [LMix.TailSeconds]));
  finally
    LDesign.Free;
  end;
  WriteLn('  8B Defect B: clean synth pad/lead stay lush (ceTapeWarmth/ceTapeEcho/ceStereoWidth), rock ceAmpCab fierce.');

  { 8C: Defect C — 4:3 polymetric 120 BPM vs true 90 BPM control }
  SetLength(LSamples, 24 * CSr);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeedRng := 8301;
  { 12 bars at 120 BPM (bar = 2.000 s): strong 4-beat bar-locked kick/snare/chord + 3-per-bar (90 BPM) pluck }
  for B := 0 to 11 do
  begin
    AddWarmChord(LSamples, CSr, Round(B * 2.0 * CSr), Round(1.90 * CSr), [57, 60, 64], 0.24);
    for I := 0 to 3 do
      AddKick(LSamples, CSr, Round((B * 2.0 + I * 0.500) * CSr), IfThen(I = 0, 0.85, 0.72));
    AddSnare(LSamples, CSr, Round((B * 2.0 + 0.500) * CSr), 0.62, LSeedRng);
    AddSnare(LSamples, CSr, Round((B * 2.0 + 1.500) * CSr), 0.62, LSeedRng);
    { 4:3 polymetric overlay: 3 bright plucks per 2.000 s bar (= 90 BPM period 0.6667 s) }
    for I := 0 to 2 do
    begin
      LFrame := Round((B * 2.0 + I * (2.0 / 3.0)) * CSr);
      AddPulsedBass(LSamples, CSr, LFrame, Round(0.18 * CSr), MidiToHz(64 + (I mod 2) * 3), 0.34);
    end;
  end;
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SetLength(LCandBpms, 2);
    SetLength(LCandScores, 2);
    LCandBpms[0] := 90.0;  LCandScores[0] := 0.90;
    LCandBpms[1] := 120.0; LCandScores[1] := 0.75;
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LConf);
    WriteLn(Format('  8C Polymetric 4:3 (true 120 BPM + 90 BPM 3-per-bar overlay): %.2f BPM (conf=%.3f)', [LBpm, LConf]));
    Check((Abs(LBpm - 120.0) <= 2.5) and (LConf >= 0.20),
      Format('8C 4:3 polymetric 120 BPM groove must NOT alias to 90 BPM (got %.2f)', [LBpm]));
  finally
    LClip.Free;
  end;

  { True 90 BPM control groove }
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeedRng := 8302;
  RenderGrooveSegment(LSamples, CSr, 0.0, 24.0, 90.0, False, False, 0.0, 1.0, LSeedRng);
  NormalizePeak(LSamples, 0.90);
  LClip := TAudioClip.Create(CSr, 1, LSamples);
  try
    SetLength(LCandBpms, 2);
    SetLength(LCandScores, 2);
    LCandBpms[0] := 120.0; LCandScores[0] := 0.85;
    LCandBpms[1] := 90.0;  LCandScores[1] := 0.75;
    LBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, LConf);
    WriteLn(Format('  8C True 90 BPM control (w/ 120 BPM cand): %.2f BPM (conf=%.3f)', [LBpm, LConf]));
    Check((Abs(LBpm - 90.0) <= 2.5) and (LConf >= 0.20),
      Format('8C true 90 BPM groove must stay at ~90 BPM (got %.2f)', [LBpm]));
  finally
    LClip.Free;
  end;

  { 8D: Pass 3 fx_space + .pysg JSON round-trip + legacy .pysg compatibility }
  SetLength(LSamples, 16 * CSr * 2);
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  LSeedRng := 8401;
  for B := 0 to 7 do
  begin
    { Beat 1 chord attack in center, followed by stereo bloom & 0.75x echo return }
    for I := 0 to Round(1.85 * CSr) - 1 do
    begin
      LFrame := B * 2 * CSr + I;
      if LFrame >= 16 * CSr then Break;
      LV := I / ToFloat64(CSr);
      LSumL := 0.22 * Exp(-LV * 1.4) * (Sin(2.0 * Pi * 261.63 * LV) + Sin(2.0 * Pi * 329.63 * LV));
      LSumR := 0.22 * Exp(-LV * 1.4) * (Sin(2.0 * Pi * 262.1 * LV + 0.4) + Sin(2.0 * Pi * 330.2 * LV + 0.8));
      { Swelling stereo side bloom 0.20..0.90s after key-down }
      if LV >= 0.18 then
      begin
        LSumL := LSumL + 0.14 * Sin(Min(Pi, (LV - 0.18) * 2.2)) * Sin(2.0 * Pi * 523.25 * LV);
        LSumR := LSumR - 0.14 * Sin(Min(Pi, (LV - 0.18) * 2.2)) * Sin(2.0 * Pi * 523.25 * LV);
      end;
      { Dotted-eighth (0.375s) echo burst }
      if (LV >= 0.375) and (LV < 0.65) then
        LSumR := LSumR + 0.18 * Exp(-(LV - 0.375) * 9.0) * Sin(2.0 * Pi * 659.25 * LV);
      LSamples[2 * LFrame] := LSamples[2 * LFrame] + ToFloat32(LSumL);
      LSamples[2 * LFrame + 1] := LSamples[2 * LFrame + 1] + ToFloat32(LSumR);
    end;
  end;
  NormalizePeak(LSamples, 0.88);
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    LProf := MeasureAcousticProfile(LClip, 500000);
    LBarTempos := MeasureBarTempoObservations(LClip, 500000, 8);
    LBarFx := MeasureBarFxObservations(LClip, 500000, 8, LProf.EchoDelayBeatRatio);
  finally
    LClip.Free;
  end;
  LGrid := MakeRotatedGrid(0, 0);
  LCorpFx := LearnProductionCorpusFromGrid(LGrid, LProf, 'fx-space-8d', LBarTempos, 500000, LBarFx);
  Check(LCorpFx.Valid and LCorpFx.HasLearnedFxSpace,
    '8D 6-arg LearnProductionCorpusFromGrid must learn Pass 3 fx_space');
  LPlan := SolveWfcProductionPlan(16, LProf, 8888, nil, LCorpFx);
  Check(LPlan.Solved and (LPlan.PassCount = WfcProductionPassCount) and (Trim(LPlan.FxSummary) <> ''),
    '8D 7-pass Graph 2 plan must solve with non-empty FxSummary');

  { AcousticProfile + LearnedProductionCorpus JSON round-trip }
  LProf.LowWidth01 := 0.12;
  LProf.MidStereoWidth01 := 0.64;
  LProf.HighAirWidth01 := 0.78;
  LProf.MidSpaceTail01 := 0.58;
  LProf.KeyDownBloom01 := 0.66;
  LProf.EchoStrength01 := 0.52;
  LProf.EchoDelayBeatRatio := 1.50;
  LProf.ModulationDepth01 := 0.44;
  LProfJson := EncodeStudioAcousticProfile(LProf);
  LCorpJson := EncodeLearnedProductionCorpus(LCorpFx);
  try
    LProfRt := DecodeStudioAcousticProfile(LProfJson);
    Check(LProfRt.Valid and
          (Abs(LProfRt.LowWidth01 - 0.12) <= 0.002) and
          (Abs(LProfRt.MidStereoWidth01 - 0.64) <= 0.002) and
          (Abs(LProfRt.HighAirWidth01 - 0.78) <= 0.002) and
          (Abs(LProfRt.MidSpaceTail01 - 0.58) <= 0.002) and
          (Abs(LProfRt.KeyDownBloom01 - 0.66) <= 0.002) and
          (Abs(LProfRt.EchoStrength01 - 0.52) <= 0.002) and
          (Abs(LProfRt.EchoDelayBeatRatio - 1.50) <= 0.001) and
          (Abs(LProfRt.ModulationDepth01 - 0.44) <= 0.002),
      '8D AcousticProfile 8 new FX descriptors must JSON round-trip accurately');

    LCorpRt := DecodeLearnedProductionCorpus(LCorpJson);
    Check(LCorpRt.Valid and LCorpRt.HasLearnedFxSpace and
          (Abs(LCorpRt.ObservedEchoBeatRatio - LCorpFx.ObservedEchoBeatRatio) <= 0.002) and
          (Abs(LCorpRt.ObservedKeyBloom01 - LCorpFx.ObservedKeyBloom01) <= 0.002) and
          (Abs(LCorpRt.ObservedModDepth01 - LCorpFx.ObservedModDepth01) <= 0.002),
      '8D LearnedProductionCorpus fx_space fields must JSON round-trip accurately');
    for I := 0 to StyleFxCount - 1 do
      Check(Abs(LCorpRt.FxWeights[I] - LCorpFx.FxWeights[I]) <= 0.002,
        '8D FxWeights must round-trip accurately');

    { Legacy .pysg compatibility: strip all new FX keys from both JSON objects }
    LProfJson.Delete('low_width');
    LProfJson.Delete('mid_stereo_width');
    LProfJson.Delete('high_air_width');
    LProfJson.Delete('mid_space_tail');
    LProfJson.Delete('key_down_bloom');
    LProfJson.Delete('echo_strength');
    LProfJson.Delete('echo_delay_beat_ratio');
    LProfJson.Delete('modulation_depth');
    LProfLeg := DecodeStudioAcousticProfile(LProfJson);
    Check(LProfLeg.Valid and (Abs(LProfLeg.EchoDelayBeatRatio - 0.75) <= 1E-6) and
          (LProfLeg.KeyDownBloom01 = 0.0) and (LProfLeg.EchoStrength01 = 0.0) and
          (LProfLeg.ModulationDepth01 = 0.0) and (LProfLeg.LowWidth01 = 0.0),
      '8D legacy AcousticProfile JSON without FX keys must decode with clean defaults');

    LCorpJson.Delete('has_learned_fx_space');
    LCorpJson.Delete('fx_weights');
    LCorpJson.Delete('fx_trans');
    LCorpJson.Delete('arc_fx_cooccur');
    LCorpJson.Delete('tex_fx_cooccur');
    LCorpJson.Delete('observed_echo_beat_ratio');
    LCorpJson.Delete('observed_key_bloom');
    LCorpJson.Delete('observed_mod_depth');
    LCorpLeg := DecodeLearnedProductionCorpus(LCorpJson);
    Check(LCorpLeg.Valid and (not LCorpLeg.HasLearnedFxSpace),
      '8D legacy LearnedProductionCorpus JSON without fx_space must decode HasLearnedFxSpace=False');
  finally
    LCorpJson.Free;
    LProfJson.Free;
  end;
  WriteLn('  8D Pass 3 fx_space learning, .pysg JSON round-trip, and legacy .pysg decode passed.');

  { 8E: production_pins[].fx & FX acoustic_overrides decoding + WFC pin enforcement }
  LMgObj := TJSONObject.Create;
  try
    LPinsArr := TJSONArray.Create;
    LPinRow := TJSONObject.Create(['bar', 2, 'fx', 'fx_key_bloom']);
    LPinsArr.Add(LPinRow);
    LPinRow := TJSONObject.Create(['bar', 5, 'arc', 'arc_peak', 'fx', 'fx_dub_echo']);
    LPinsArr.Add(LPinRow);
    LMgObj.Add('production_pins', LPinsArr);
    LAcObj := TJSONObject.Create([
      'key_down_bloom', 72, 'echo_strength', 64, 'modulation_depth', 55,
      'mid_stereo_width', 68, 'mid_space_tail', 60]);
    LMgObj.Add('acoustic_overrides', LAcObj);

    ValidateStudioMultiGraphOverrides(LMgObj);
    LOverProf := DefaultAcousticProfile;
    LProdPins := nil;
    LPhrasePins := nil;
    DecodeMultiGraphOverridesAndPins(LMgObj, LOverProf, LProdPins, LPhrasePins, LHasMg, LHasAc);
    Check(LHasMg and LHasAc and (Length(LProdPins) = 2),
      '8E DecodeMultiGraphOverridesAndPins must decode fx pins and acoustic_overrides');
    Check((LProdPins[0].BarIndex = 2) and (LProdPins[0].FxToken = 'fx_key_bloom') and
          (LProdPins[1].BarIndex = 5) and (LProdPins[1].ArcToken = 'arc_peak') and
          (LProdPins[1].FxToken = 'fx_dub_echo'),
      '8E production_pins[].fx tokens must decode accurately');
    Check((Abs(LOverProf.KeyDownBloom01 - 0.72) <= 0.002) and
          (Abs(LOverProf.EchoStrength01 - 0.64) <= 0.002) and
          (Abs(LOverProf.ModulationDepth01 - 0.55) <= 0.002) and
          (Abs(LOverProf.MidStereoWidth01 - 0.68) <= 0.002) and
          (Abs(LOverProf.MidSpaceTail01 - 0.60) <= 0.002),
      '8E FX acoustic_overrides must apply to TAcousticProfile');

    LPlan := SolveWfcProductionPlan(8, LOverProf, 8421, LProdPins, LCorpFx);
    Check(LPlan.Solved and (LPlan.Bars[2].FxSpace = pfxKeyBloom) and LPlan.Bars[2].Pinned and
          (LPlan.Bars[5].FxSpace = pfxDubEcho) and (LPlan.Bars[5].Arc = pakPeak) and LPlan.Bars[5].Pinned,
      '8E SolveWfcProductionPlan must enforce decoded production_pins[].fx');

    { Verify invalid fx pin token is cleanly rejected }
    LPinsArr.Objects[0].Strings['fx'] := 'fx_invalid_token';
    LRejectedBadFx := False;
    try
      DecodeMultiGraphOverridesAndPins(LMgObj, LOverProf, LProdPins, LPhrasePins, LHasMg, LHasAc);
    except
      on E: EAudio do LRejectedBadFx := True;
    end;
    Check(LRejectedBadFx, '8E invalid production_pins[].fx token must raise EAudio');
  finally
    LMgObj.Free;
  end;
  WriteLn('  8E production_pins[].fx & FX acoustic_overrides validation, decoding & WFC pinning passed.');

  { 8F: TStudioInstrumentalOutput dynamic per-stem FX render (Bass/Kick 100% dry,
        isolated Chords bloom & Lead echo & Snare hall, Sum(Stems)==Pre-Master, 0 leaks) }
  LFxCatalog := IncludeTrailingPathDelimiter(ARoot) + 'fx-output-test';
  Check(ForceDirectories(LFxCatalog), '8F create fx output test dir');
  LDryMix := DefaultStemMixRecipe(6);
  LDryMix.BypassEffects := True;
  LDryMix.MasterGain := 1.0;
  LDryMix.StemGain := 1.0;
  LDryMix.LimitOutputs := False;
  LLevels := TJSONArray.Create([100, 100, 100, 100, 100, 100]);
  LOut := nil;
  LOutRes := nil;
  LMasterClip := nil;
  for I := 0 to 5 do LStemClips[I] := nil;
  try
    LOut := TStudioInstrumentalOutput.Create(LFxCatalog, 'fx-iso-8f', CSr, 3 * 48000, LLevels, 8888, LDryMix);
    LPlan := Default(TProductionPlan);
    LPlan.Enabled := True;
    LPlan.Solved := True;
    LPlan.Version := WfcProductionPlanVersion;
    LPlan.BarCount := 3;
    LPlan.PassCount := 4;
    LPlan.Profile := DefaultAcousticProfile;
    LPlan.Profile.Valid := True;
    LPlan.Profile.EchoDelayBeatRatio := 0.75;
    LPlan.Profile.TimbreFamily := atfAcousticPiano; // Bypass LP sweep & sidechain so dry isolation is exact
    SetLength(LPlan.Bars, 3);
    for B := 0 to 2 do
    begin
      LPlan.Bars[B] := Default(TProductionBarPlan);
      LPlan.Bars[B].BarIndex := B;
      LPlan.Bars[B].TempoScaleStart := 1.0;
      LPlan.Bars[B].TempoScaleEnd := 1.0;
      LPlan.Bars[B].FilterCutoffScale := 1.0;
      LPlan.Bars[B].StereoWidth := 1.15;
      LPlan.Bars[B].FxWetScale01 := 1.0;
    end;
    { Bar 0: Harmony Bloom + Snare Gated Hall }
    LPlan.Bars[0].FxSpace := pfxKeyBloom;
    LPlan.Bars[0].FxSpaceToken := 'fx_key_bloom';
    LPlan.Bars[0].BloomSend01 := 0.85;
    LPlan.Bars[0].BloomDuck01 := 0.45;
    LPlan.Bars[0].BloomShimmer01 := 0.30;
    LPlan.Bars[0].DrumHallSend01 := 0.70;
    LPlan.Bars[0].SnareGate01 := 0.65;
    { Bar 1 & 2: Lead Tape Echo }
    for B := 1 to 2 do
    begin
      LPlan.Bars[B].FxSpace := pfxDubEcho;
      LPlan.Bars[B].FxSpaceToken := 'fx_dub_echo';
      LPlan.Bars[B].EchoSend01 := 0.85;
    end;

    LOut.ConfigureDynamicMix(LPlan, LPlan.Profile, 48000, [0, 48000, 96000], 500000);

    SetLength(LBlkStems, 6);
    LPos := 0;
    LSeedRng := 8601;
    while LPos < 3 * 48000 do
    begin
      LChunk := Min(2048, 3 * 48000 - LPos);
      SetLength(LBlkMaster, LChunk * 2);
      for I := 0 to 5 do
      begin
        SetLength(LBlkStems[I], LChunk * 2);
        FillChar(LBlkStems[I][0], LChunk * 2 * SizeOf(Single), 0);
      end;
      for F := 0 to LChunk - 1 do
      begin
        LGlobalF := LPos + F;
        LV := LGlobalF / ToFloat64(CSr);
        { Part 0 (Bass): 100 Hz burst ONLY in [0..6000) }
        if LGlobalF < 6000 then
        begin
          LBlkStems[0][2 * F] := ToFloat32(0.25 * Sin(2.0 * Pi * 100.0 * LV));
          LBlkStems[0][2 * F + 1] := LBlkStems[0][2 * F];
        end;
        { Part 1 (Harmony): 440+660 Hz burst ONLY in [0..6000) }
        if LGlobalF < 6000 then
        begin
          LBlkStems[1][2 * F] := ToFloat32(0.22 * Sin(2.0 * Pi * 440.0 * LV));
          LBlkStems[1][2 * F + 1] := ToFloat32(0.22 * Sin(2.0 * Pi * 660.0 * LV));
        end;
        { Part 2 (Lead): 880 Hz burst ONLY in [48000..52000) }
        if (LGlobalF >= 48000) and (LGlobalF < 52000) then
        begin
          LBlkStems[2][2 * F] := ToFloat32(0.22 * Sin(2.0 * Pi * 880.0 * LV));
          LBlkStems[2][2 * F + 1] := LBlkStems[2][2 * F];
        end;
        { Part 3 (Kick): 70 Hz burst ONLY in [0..3000) }
        if LGlobalF < 3000 then
        begin
          LBlkStems[3][2 * F] := ToFloat32(0.25 * Sin(2.0 * Pi * 70.0 * LV));
          LBlkStems[3][2 * F + 1] := LBlkStems[3][2 * F];
        end;
        { Part 4 (Snare): burst ONLY in [4000..6000) }
        if (LGlobalF >= 4000) and (LGlobalF < 6000) then
        begin
          LBlkStems[4][2 * F] := ToFloat32(0.20 * (NextRand01(LSeedRng) * 2.0 - 1.0));
          LBlkStems[4][2 * F + 1] := LBlkStems[4][2 * F];
        end;
        { Pre-master sum }
        LSumL := 0.0;
        LSumR := 0.0;
        for I := 0 to 5 do
        begin
          LSumL := LSumL + LBlkStems[I][2 * F];
          LSumR := LSumR + LBlkStems[I][2 * F + 1];
        end;
        LBlkMaster[2 * F] := ToFloat32(LSumL);
        LBlkMaster[2 * F + 1] := ToFloat32(LSumR);
      end;
      LOut.Append(LBlkMaster, LBlkStems);
      Inc(LPos, LChunk);
    end;

    LOutRes := LOut.Finish;
    for I := 0 to 5 do
      LStemClips[I] := LoadWave(ListeningAssetPath(LFxCatalog,
        LOutRes.Arrays['parts'].Objects[I].Strings['wav_sha256']));
    LMasterClip := LoadWave(ListeningAssetPath(LFxCatalog,
      LOutRes.Arrays['outputs'].Objects[0].Strings['wav_sha256']));

    LBassTailPeak := 0.0;
    LKickTailPeak := 0.0;
    LHarmTailSq := 0.0;
    LLeadEchoSq := 0.0;
    LLeadEarlyPeak := 0.0;
    LSnareTailSq := 0.0;
    LMaxSumDiff := 0.0;
    for F := 0 to LMasterClip.FrameCount - 1 do
    begin
      if F >= 12000 then
      begin
        LBassTailPeak := Max(LBassTailPeak, Max(Abs(LStemClips[0].SampleAt(F, 0)), Abs(LStemClips[0].SampleAt(F, 1))));
        LKickTailPeak := Max(LKickTailPeak, Max(Abs(LStemClips[3].SampleAt(F, 0)), Abs(LStemClips[3].SampleAt(F, 1))));
      end;
      if (F >= 12000) and (F < 46000) then
        LHarmTailSq := LHarmTailSq + Sqr(ToFloat64(LStemClips[1].SampleAt(F, 0))) + Sqr(ToFloat64(LStemClips[1].SampleAt(F, 1)));
      if F < 47999 then
        LLeadEarlyPeak := Max(LLeadEarlyPeak, Max(Abs(LStemClips[2].SampleAt(F, 0)), Abs(LStemClips[2].SampleAt(F, 1))));
      if (F >= 58000) and (F < 94000) then
        LLeadEchoSq := LLeadEchoSq + Sqr(ToFloat64(LStemClips[2].SampleAt(F, 0))) + Sqr(ToFloat64(LStemClips[2].SampleAt(F, 1)));
      if (F >= 8000) and (F < 24000) then
        LSnareTailSq := LSnareTailSq + Sqr(ToFloat64(LStemClips[4].SampleAt(F, 0))) + Sqr(ToFloat64(LStemClips[4].SampleAt(F, 1)));

      LSumL := 0.0;
      LSumR := 0.0;
      for I := 0 to 5 do
      begin
        LSumL := LSumL + LStemClips[I].SampleAt(F, 0);
        LSumR := LSumR + LStemClips[I].SampleAt(F, 1);
      end;
      if (Abs(LSumL) < 0.80) and (Abs(LSumR) < 0.80) then
        LMaxSumDiff := Max(LMaxSumDiff, Max(Abs(LSumL - LMasterClip.SampleAt(F, 0)),
                                            Abs(LSumR - LMasterClip.SampleAt(F, 1))));
    end;
    LHarmTailSq := Sqrt(LHarmTailSq / (2.0 * 34000));
    LLeadEchoSq := Sqrt(LLeadEchoSq / (2.0 * 36000));
    LSnareTailSq := Sqrt(LSnareTailSq / (2.0 * 16000));

    WriteLn(Format('  8F Dynamic FX Stems: BassTail=%.5f KickTail=%.5f HarmBloom=%.4f LeadEcho=%.4f LeadEarly=%.5f SnareHall=%.4f MaxSumDiff=%.5f',
      [LBassTailPeak, LKickTailPeak, LHarmTailSq, LLeadEchoSq, LLeadEarlyPeak, LSnareTailSq, LMaxSumDiff]));
    Check(LBassTailPeak <= 1E-5,
      Format('8F Bass stem must stay 100%% dry with zero tail bleed (got %.5f)', [LBassTailPeak]));
    Check(LKickTailPeak <= 1E-5,
      Format('8F Kick stem must stay 100%% dry with zero tail bleed (got %.5f)', [LKickTailPeak]));
    Check(LLeadEarlyPeak <= 1E-5,
      Format('8F Lead stem must have zero bleed from Harmony/Snare (got %.5f)', [LLeadEarlyPeak]));
    Check(LHarmTailSq >= 0.005,
      Format('8F Harmony stem must exhibit bloom tail in Bar 0 (got %.4f)', [LHarmTailSq]));
    Check(LLeadEchoSq >= 0.005,
      Format('8F Lead stem must exhibit tempo-synced echo tail in Bar 1 (got %.4f)', [LLeadEchoSq]));
    Check(LSnareTailSq >= 0.003,
      Format('8F Snare stem must exhibit gated hall tail in Bar 0 (got %.4f)', [LSnareTailSq]));
    Check(LMaxSumDiff <= 0.001,
      Format('8F Sum(Stems 0..5) must match pre-master mix (maxDiff=%.5f)', [LMaxSumDiff]));
    { Verify post-FX SoftLimit ceiling protects Master and solo stems <= 0.892 (-1.0 dBFS) }
    LV := 0.0;
    for F := 0 to LMasterClip.FrameCount - 1 do
    begin
      LV := Max(LV, Max(Abs(LMasterClip.SampleAt(F, 0)), Abs(LMasterClip.SampleAt(F, 1))));
      for I := 0 to 5 do
        LV := Max(LV, Max(Abs(LStemClips[I].SampleAt(F, 0)), Abs(LStemClips[I].SampleAt(F, 1))));
    end;
    Check(LV <= 0.892,
      Format('8F Master & post-FX solo stem peaks must stay <= -1.0 dBFS (got %.4f)', [LV]));
  finally
    LMasterClip.Free;
    for I := 0 to 5 do LStemClips[I].Free;
    LOutRes.Free;
    LOut.Free;
    LLevels.Free;
  end;
  WriteLn('  OK: Test 8 (Defects A/B/C, Pass 3 fx_space, .pysg JSON, Pins & Dynamic FX Sends) passed cleanly.');
end;

{ ============================================================================
  TEST 9: Universal Rhythm, Meter, Beat-Phase DSP, 3:2 Fold & .pysg Legacy Compat
  ============================================================================ }
procedure Test9UniversalRhythmMeterAndBones;
const
  CSr = 48000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LP: TAcousticProfile;
  LTempoUs, NF, B: Integer;
  LBeatSec, LT: Double;
  LFolded: Boolean;
  LCorp, LCorpDec, LLegacyDec: TLearnedProductionCorpus;
  LJson, LLegacyJson, LProfJson: TJSONObject;
  LPDec: TAcousticProfile;

  procedure AddRhythmBurst(const AStartSec, ADurSec, AFreqHz, AAmp: Double);
  var
    I, S0, Len, Idx: Integer;
    T, Env, V: Double;
  begin
    S0 := Round(AStartSec * CSr);
    Len := Round(ADurSec * CSr);
    for I := 0 to Len - 1 do
    begin
      if (S0 + I < 0) or (S0 + I >= NF) then Continue;
      T := I / CSr;
      Env := Exp(-T / Max(0.015, ADurSec * 0.35)) * Min(1.0, T / 0.004);
      V := AAmp * Env * (0.7 * Sin(2 * Pi * AFreqHz * T) + 0.3 * Sin(4 * Pi * AFreqHz * T));
      Idx := (S0 + I) * 2;
      LSamples[Idx] := LSamples[Idx] + V;
      LSamples[Idx + 1] := LSamples[Idx + 1] + V;
    end;
  end;

  function MeasureStereo(const ABpm: Double): TAcousticProfile;
  begin
    LClip := TAudioClip.Create(CSr, 2, LSamples);
    try
      Result := MeasureAcousticProfile(LClip, Round(60000000.0 / ABpm));
    finally
      LClip.Free;
    end;
  end;

begin
  WriteLn('--- Test 9: Universal Rhythm/Meter DSP, 3:2 Harmonic Fold & Legacy .pysg Compat ---');
  LBeatSec := 0.5; // 120 BPM

  { 9A: Straight 8th }
  NF := Round(12.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    AddRhythmBurst(LT, 0.12, 90, IfThen((B mod 4) = 0, 0.55, 0.32));
    AddRhythmBurst(LT, 0.18, 440, 0.28);
    AddRhythmBurst(LT + LBeatSec * 0.5, 0.14, 520, 0.25);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.PulseSubdivision = 2) and (LP.TripletFeel01 <= 0.15) and (LP.GallopFeel01 <= 0.15) and (LP.MeterNumerator = 4),
    Format('9A Straight8 expected Sub=2 Tri<=0.15 Gal<=0.15 Met=4 (got Sub=%d Tri=%.2f Gal=%.2f Met=%d)',
      [LP.PulseSubdivision, LP.TripletFeel01, LP.GallopFeel01, LP.MeterNumerator]));

  { 9B: Straight 16th }
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    AddRhythmBurst(LT, 0.08, 90, IfThen((B mod 4) = 0, 0.55, 0.30));
    AddRhythmBurst(LT, 0.07, 660, 0.26);
    AddRhythmBurst(LT + LBeatSec * 0.25, 0.07, 740, 0.22);
    AddRhythmBurst(LT + LBeatSec * 0.50, 0.07, 660, 0.25);
    AddRhythmBurst(LT + LBeatSec * 0.75, 0.07, 820, 0.22);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.PulseSubdivision = 4) and (LP.TripletFeel01 <= 0.15) and (LP.GallopFeel01 <= 0.15),
    Format('9B Straight16 expected Sub=4 Tri<=0.15 Gal<=0.15 (got Sub=%d Tri=%.2f Gal=%.2f)',
      [LP.PulseSubdivision, LP.TripletFeel01, LP.GallopFeel01]));

  { 9C: Off-Beat Triplet Stop-Time }
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    if (B mod 4) in [0, 2] then
    begin
      AddRhythmBurst(LT, 0.10, 95, 0.50);
      AddRhythmBurst(LT, 0.10, 330, 0.42);
      AddRhythmBurst(LT + LBeatSec * (1.0 / 3.0), 0.08, 370, 0.28);
      AddRhythmBurst(LT + LBeatSec * (2.0 / 3.0), 0.14, 440, 0.48);
    end;
  end;
  LP := MeasureStereo(120.0);
  Check((LP.PulseSubdivision = 3) and (LP.TripletFeel01 >= 0.85) and (LP.RhythmicRest01 >= 0.50) and LP.HasBeatPhase,
    Format('9C OffTripletRest expected Sub=3 Tri>=0.85 Rest>=0.50 (got Sub=%d Tri=%.2f Rest=%.2f)',
      [LP.PulseSubdivision, LP.TripletFeel01, LP.RhythmicRest01]));

  { 9D: Metal Gallop (0, 1/2, 3/4) }
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    AddRhythmBurst(LT, 0.08, 95, IfThen((B mod 4) = 0, 0.52, 0.32));
    AddRhythmBurst(LT, 0.10, 330, 0.34);
    AddRhythmBurst(LT + LBeatSec * 0.50, 0.08, 330, 0.26);
    AddRhythmBurst(LT + LBeatSec * 0.75, 0.08, 330, 0.32);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.GallopFeel01 >= 0.80) and (LP.TripletFeel01 <= 0.15) and (LP.BeatPhaseProfile[9] > LP.BeatPhaseProfile[3] * 2.0),
    Format('9D MetalGallop expected Gal>=0.80 Tri<=0.15 (got Gal=%.2f Tri=%.2f)',
      [LP.GallopFeel01, LP.TripletFeel01]));

  { 9E: Reggae Off-Beat Skank }
  FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    if (B mod 4) = 2 then AddRhythmBurst(LT, 0.12, 80, 0.48);
    AddRhythmBurst(LT + LBeatSec * 0.50, 0.06, 980, 0.46);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.Syncopation01 >= 0.75) and (LP.RhythmicRest01 >= 0.50) and (LP.BandBeatPhase[1, 6] > LP.BandBeatPhase[1, 0] * 2.0),
    Format('9E ReggaeSkank expected Sync>=0.75 Rest>=0.50 Mid[6]>Mid[0] (got Sync=%.2f Rest=%.2f)',
      [LP.Syncopation01, LP.RhythmicRest01]));

  { 9F: 3/4 Waltz & 5/4 Odd Meter }
  NF := Round(15.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 29 do
  begin
    LT := B * LBeatSec;
    if (B mod 3) = 0 then begin AddRhythmBurst(LT, 0.16, 85, 0.65); AddRhythmBurst(LT, 0.22, 330, 0.35); end
    else AddRhythmBurst(LT, 0.14, 520, 0.24);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.MeterNumerator = 3) and (LP.MeterConfidence01 >= 0.80),
    Format('9F Waltz3_4 expected Met=3 conf>=0.80 (got Met=%d conf=%.2f)', [LP.MeterNumerator, LP.MeterConfidence01]));

  NF := Round(20.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 39 do
  begin
    LT := B * LBeatSec;
    if (B mod 5) = 0 then begin AddRhythmBurst(LT, 0.16, 85, 0.68); AddRhythmBurst(LT, 0.20, 330, 0.36); end
    else if (B mod 5) = 3 then AddRhythmBurst(LT, 0.14, 420, 0.38)
    else AddRhythmBurst(LT, 0.10, 620, 0.18);
  end;
  LP := MeasureStereo(120.0);
  Check((LP.MeterNumerator = 5) and (LP.MeterConfidence01 >= 0.80),
    Format('9F Odd5_4 expected Met=5 conf>=0.80 (got Met=%d conf=%.2f)', [LP.MeterNumerator, LP.MeterConfidence01]));

  { 9G: 3:2 Compound-Triplet Harmonic Fold (98.7 BPM triplet evaluated at 148 BPM -> folds back to 98.7;
        true straight 148 BPM rock must NEVER fold!) }
  LBeatSec := 60.0 / 98.67;
  NF := Round(14.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 21 do
  begin
    LT := B * LBeatSec;
    AddRhythmBurst(LT, 0.10, 90, IfThen((B mod 4) = 0, 0.60, 0.36));
    AddRhythmBurst(LT, 0.09, 440, 0.32);
    AddRhythmBurst(LT + LBeatSec * (1.0 / 3.0), 0.08, 520, 0.26);
    AddRhythmBurst(LT + LBeatSec * (2.0 / 3.0), 0.09, 580, 0.34);
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    LTempoUs := Round(60000000.0 / 148.0);
    LP := MeasureAcousticProfile(LClip, LTempoUs);
    LFolded := ResolveHarmonicTempoFold(LClip, nil, nil, LTempoUs, LP);
    Check(LFolded and (Abs((60000000.0 / LTempoUs) - 98.67) <= 1.5) and (LP.PulseSubdivision = 3),
      Format('9G Triplet at 1.5x harmonic must fold 148->98.7 BPM Sub=3 (folded=%d bpm=%.1f sub=%d)',
        [Ord(LFolded), 60000000.0 / LTempoUs, LP.PulseSubdivision]));
  finally
    LClip.Free;
  end;

  { 9G2: Adversarial control — straight 148 BPM 4/4 punk/rock must NEVER fold to 98.7! }
  LBeatSec := 60.0 / 148.0;
  NF := Round(14.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 33 do
  begin
    LT := B * LBeatSec;
    if (B mod 2) = 0 then AddRhythmBurst(LT, 0.12, 85, 0.70)
    else AddRhythmBurst(LT, 0.10, 1200, 0.55);
    AddRhythmBurst(LT + LBeatSec * 0.50, 0.07, 520, 0.30);
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    LTempoUs := Round(60000000.0 / 148.0);
    LP := MeasureAcousticProfile(LClip, LTempoUs);
    LFolded := ResolveHarmonicTempoFold(LClip, nil, nil, LTempoUs, LP);
    Check((not LFolded) and (Abs((60000000.0 / LTempoUs) - 148.0) <= 1.0) and (LP.TripletFeel01 <= 0.15),
      Format('9G2 Straight 148 BPM rock must NEVER fold (folded=%d bpm=%.1f tri=%.2f)',
        [Ord(LFolded), 60000000.0 / LTempoUs, LP.TripletFeel01]));
  finally
    LClip.Free;
  end;

  { 9G3: 4:3 straight-16th un-alias — 90 BPM straight 16th evaluated at 120 BPM must unfold back to 90! }
  LBeatSec := 60.0 / 90.0;
  NF := Round(16.0 * CSr); SetLength(LSamples, NF * 2); FillChar(LSamples[0], Length(LSamples) * SizeOf(Single), 0);
  for B := 0 to 23 do
  begin
    LT := B * LBeatSec;
    AddRhythmBurst(LT, 0.12, 80, 0.72);
    AddRhythmBurst(LT, 0.06, 520, 0.38);
    AddRhythmBurst(LT + LBeatSec * 0.25, 0.05, 660, 0.30);
    AddRhythmBurst(LT + LBeatSec * 0.50, 0.06, 780, 0.34);
    AddRhythmBurst(LT + LBeatSec * 0.75, 0.05, 880, 0.30);
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamples);
  try
    LTempoUs := Round(60000000.0 / 120.0);
    LP := MeasureAcousticProfile(LClip, LTempoUs);
    LFolded := ResolveHarmonicTempoFold(LClip, nil, nil, LTempoUs, LP);
    Check(LFolded and (Abs((60000000.0 / LTempoUs) - 90.0) <= 1.5) and
          (LP.PulseSubdivision in [2, 4]) and (LP.TripletFeel01 <= 0.25),
      Format('9G3 90 BPM straight-16th at 4:3 alias (120 BPM) must unfold -> 90 BPM (folded=%d bpm=%.1f sub=%d tri=%.2f)',
        [Ord(LFolded), 60000000.0 / LTempoUs, LP.PulseSubdivision, LP.TripletFeel01]));
  finally
    LClip.Free;
  end;

  { 9H: Acoustic Profile + LearnedProductionCorpus JSON round-trip & legacy v10 15-texture compat }
  LProfJson := EncodeStudioAcousticProfile(LP);
  try
    LPDec := DecodeStudioAcousticProfile(LProfJson);
    Check(LPDec.Valid and (LPDec.PulseSubdivision = LP.PulseSubdivision) and
          (Abs(LPDec.TripletFeel01 - LP.TripletFeel01) <= 0.01) and LPDec.HasBeatPhase,
      '9H Acoustic profile rhythm/beat-phase JSON round-trip');
  finally
    LProfJson.Free;
  end;

  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 16;
  LCorp.TexWeights[SL_TEX_TRIPLET_GROOVE] := 0.70;
  LCorp.TexWeights[SL_TEX_OPEN_WASH] := 0.30;
  LCorp.HasBeatPhase := True;
  LCorp.LearnedPulseSubdiv := 3;
  LCorp.LearnedTripletFeel01 := 0.85;
  LCorp.LearnedSyncopation01 := 0.52;
  LCorp.LearnedMeterNumerator := 6;
  LCorp.LearnedMeterConfidence01 := 0.78;
  LCorp.BeatPhaseProb[1, 8] := 0.92;
  LJson := EncodeLearnedProductionCorpus(LCorp);
  try
    LCorpDec := DecodeLearnedProductionCorpus(LJson);
    Check(LCorpDec.Valid and LCorpDec.HasBeatPhase and
          (LCorpDec.LearnedPulseSubdiv = 3) and (LCorpDec.LearnedMeterNumerator = 6) and
          (Abs(LCorpDec.TexWeights[SL_TEX_TRIPLET_GROOVE] - 0.70) <= 0.01) and
          (Abs(LCorpDec.BeatPhaseProb[1, 8] - 0.92) <= 0.01),
      '9H LearnedProductionCorpus v11 rhythm/beat-phase JSON round-trip');
  finally
    LJson.Free;
  end;

  { Simulate legacy v10 15-element tex_weights without has_beat_phase }
  LLegacyJson := TJSONObject.Create;
  try
    LLegacyJson.Add('valid', True);
    LLegacyJson.Add('source_bar_count', 8);
    LLegacyJson.Add('tex_weights', TJSONArray.Create([0.2, 0.8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
    LLegacyDec := DecodeLearnedProductionCorpus(LLegacyJson);
    Check(LLegacyDec.Valid and (not LLegacyDec.HasBeatPhase) and
          (LLegacyDec.LearnedPulseSubdiv = 2) and (LLegacyDec.LearnedMeterNumerator = 4) and
          (Abs(LLegacyDec.TexWeights[SL_TEX_WARM_POCKET] - 0.8) <= 0.01) and
          (LLegacyDec.TexWeights[SL_TEX_TRIPLET_GROOVE] = 0.0),
      '9H Legacy 15-texture .pysg must decode gracefully with zero crashes');
  finally
    LLegacyJson.Free;
  end;
  WriteLn('  OK: Test 9 (8-Groove Universal Rhythm/Meter DSP, 3:2 Fold & Legacy .pysg Compat) passed cleanly.');
end;

var
  LRoot: String;
begin
  try
    if ParamCount >= 1 then
      LRoot := ExpandFileName(ParamStr(1))
    else
      LRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
        'pythian-universal-learner-' + IntToStr(GetProcessID) + '-' + IntToStr(GetTickCount64);
    Check(ForceDirectories(LRoot), 'Create universal learner test root');

    Test1SubBeatPhaseInvariance;
    Test2JointDownbeatRotations;
    Test3TempoConsensusSwingAndHalfTime;
    TestRepeatedPulseLowConfidence;
    TestOvertoneAndOctave;
    Test4BassSustainAndLeadMotifHygiene;
    Test5Graph2FeelTrapSnapAndRelativeDrums;
    Test6MultiProfileMixCalibration;
    Test7LearnStudioPlaylistEndToEnd(LRoot);
    Test8DefectsPass3FxSpaceAndDynamicSends(LRoot);
    Test9UniversalRhythmMeterAndBones;

    WriteLn(Format('PASS: pythian.tests.universal.learner (%d checks passed across all 9 suites)', [GChecks]));
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
