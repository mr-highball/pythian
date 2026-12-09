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
program pythian.tests.v55.musical.fixes;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.chord,
  pythian.music,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.phys.rig,
  pythian.wfc.style.learner,
  pythian.tools.studio.style.json;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

function MakeTestTone(const APitch, AVel: Integer): TChordTone;
begin
  Result := Default(TChordTone);
  Result.Pitch := APitch;
  Result.Velocity := AVel;
end;

function MakeAttackChord(const APitches: array of Integer; const AVel: Integer): TChordVoice;
var
  I: Integer;
begin
  Result := Default(TChordVoice);
  Result.Action := caAttack;
  SetLength(Result.Tones, Length(APitches));
  for I := 0 to High(APitches) do
    Result.Tones[I] := MakeTestTone(APitches[I], AVel);
end;

function MakeRestChord: TChordVoice;
begin
  Result := Default(TChordVoice);
  Result.Action := caRest;
end;

function MakeHoldChord: TChordVoice;
begin
  Result := Default(TChordVoice);
  Result.Action := caHold;
end;

{ 1. [v54-LRN-01] & [v54-LRN-02]: Contiguous metrically-anchored cadential motif mining,
     low-confidence blip filtering, learned phrase/breath profile & JSON/blend round-trip }
procedure TestMotifMiningAndProfile;
const
  CNumBars = 8;
  CStepsPerBar = 8;
  CTotalSteps = CNumBars * CStepsPerBar;
  { Clean 6-step stepwise minor motif starting on downbeat (step 0) resolving on C4 (60),
    followed by 2-step breath (steps 6..7) }
  CMotifPitches: array[0..5] of Integer = (60, 62, 63, 67, 63, 60);
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LBank, LDecoded, LBankB, LBlended: TLearnedMotifBank;
  LJson: TJSONObject;
  B, S, G, I, LTopStrong, LTopTotal: Integer;
  LFoundDownbeatTop: Boolean;
begin
  WriteLn('=== 1. [v54-LRN-01/02] Metrically-Anchored Motif Mining, Phrase Stats & JSON/Blend ===');
  LGrid := Default(TProposedMusicalGrid);
  LGrid.Version := 1;
  LGrid.SampleRate := 48000;
  LGrid.TempoMicroseconds := 500000; { 120 BPM }
  SetLength(LGrid.RoleNames, 3);
  LGrid.RoleNames[0] := 'bass';
  LGrid.RoleNames[1] := 'harmony';
  LGrid.RoleNames[2] := 'lead';
  SetLength(LGrid.Frames, CTotalSteps);
  SetLength(LGrid.Known, CTotalSteps);
  SetLength(LGrid.PitchOrigins, CTotalSteps);

  for B := 0 to CNumBars - 1 do
  begin
    for S := 0 to CStepsPerBar - 1 do
    begin
      G := B * CStepsPerBar + S;
      SetLength(LGrid.Frames[G], 3);
      LGrid.Known[G] := True;
      LGrid.PitchOrigins[G] := mppPeriodic;

      { Bass: solid C2 root on downbeat + G2 fifth on beat 3 }
      if S = 0 then LGrid.Frames[G][0] := MakeAttackChord([36], 100)
      else if S = 4 then LGrid.Frames[G][0] := MakeAttackChord([43], 92)
      else LGrid.Frames[G][0] := MakeHoldChord;

      { Harmony: C minor triad on downbeat, held across bar }
      if S = 0 then LGrid.Frames[G][1] := MakeAttackChord([48, 51, 55], 90)
      else LGrid.Frames[G][1] := MakeHoldChord;

      { Lead: bars 0,1,2,3,4,6 carry clean downbeat-anchored contiguous cadential motifs;
        bars 5 & 7 inject isolated weak off-beat pitch-tracker blips on step 3! }
      if (B = 5) or (B = 7) then
      begin
        if S = 3 then
          LGrid.Frames[G][2] := MakeAttackChord([73], 38) { weak isolated C#5 off-beat blip }
        else
          LGrid.Frames[G][2] := MakeRestChord;
      end
      else
      begin
        if S <= 5 then
          LGrid.Frames[G][2] := MakeAttackChord([CMotifPitches[S]], 96)
        else
          LGrid.Frames[G][2] := MakeRestChord;
      end;
    end;
  end;

  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Grit01 := 0.55;
  LProf.Brightness01 := 0.48;

  LBank := LearnMotifBankFromGrid(LGrid, LProf, 'unit-test-v55');
  AssertTrue(LBank.Valid and (Length(LBank.Motifs) >= 1),
    'LearnMotifBankFromGrid mines valid motifs (' + IntToStr(Length(LBank.Motifs)) + ')');
  AssertTrue(LBank.MeanPhraseSteps >= 4.0,
    'Learned MeanPhraseSteps >= 4.0 (' + FormatFloat('0.00', LBank.MeanPhraseSteps) + ')');
  AssertTrue(LBank.MeanBreathSteps >= 1.5,
    'Learned MeanBreathSteps >= 1.5 (' + FormatFloat('0.00', LBank.MeanBreathSteps) + ')');
  AssertTrue(LBank.StrongBeatOnsetRatio >= 0.65,
    'Learned StrongBeatOnsetRatio >= 0.65 (' + FormatFloat('0.00', LBank.StrongBeatOnsetRatio) + ')');
  AssertTrue(LBank.CadenceToneRatio >= 0.65,
    'Learned CadenceToneRatio >= 0.65 (' + FormatFloat('0.00', LBank.CadenceToneRatio) + ')');

  { Top motif must be downbeat-anchored (step 0 active) and multi-note (not isolated blip) }
  LFoundDownbeatTop := False;
  LTopStrong := 0;
  LTopTotal := 0;
  if Length(LBank.Motifs) > 0 then
  begin
    for I := 0 to 15 do
      if LBank.Motifs[0].Action[I] = lmsAttack then
      begin
        Inc(LTopTotal);
        if (I mod 2) = 0 then Inc(LTopStrong);
      end;
    LFoundDownbeatTop := (LBank.Motifs[0].Action[0] = lmsAttack) and (LTopTotal >= 4);
  end;
  AssertTrue(LFoundDownbeatTop,
    'Top-ranked mined motif is downbeat-anchored & contiguous (notes=' + IntToStr(LTopTotal) +
    ', strong=' + IntToStr(LTopStrong) + ')');

  { JSON encode -> decode round-trip of v55 phrase profile fields }
  LJson := EncodeLearnedMotifBank(LBank);
  try
    LDecoded := DecodeLearnedMotifBank(LJson);
    AssertTrue(Abs(LDecoded.MeanPhraseSteps - LBank.MeanPhraseSteps) < 0.05,
      'JSON round-trips MeanPhraseSteps cleanly');
    AssertTrue(Abs(LDecoded.MeanBreathSteps - LBank.MeanBreathSteps) < 0.05,
      'JSON round-trips MeanBreathSteps cleanly');
    AssertTrue(Abs(LDecoded.StrongBeatOnsetRatio - LBank.StrongBeatOnsetRatio) < 0.02,
      'JSON round-trips StrongBeatOnsetRatio cleanly');
    AssertTrue(Abs(LDecoded.CadenceToneRatio - LBank.CadenceToneRatio) < 0.02,
      'JSON round-trips CadenceToneRatio cleanly');
  finally
    LJson.Free;
  end;

  { BlendMotifBanks weighted average of v55 phrase profile fields }
  LBankB := LBank;
  LBankB.MeanPhraseSteps := 10.0;
  LBankB.MeanBreathSteps := 4.0;
  LBankB.StrongBeatOnsetRatio := 0.90;
  LBankB.CadenceToneRatio := 0.80;
  LBlended := BlendMotifBanks([LBank, LBankB], [1.0, 1.0]);
  AssertTrue(Abs(LBlended.MeanPhraseSteps - 0.5 * (LBank.MeanPhraseSteps + 10.0)) < 0.15,
    'BlendMotifBanks weighted-averages MeanPhraseSteps (' + FormatFloat('0.00', LBlended.MeanPhraseSteps) + ')');
  AssertTrue(Abs(LBlended.MeanBreathSteps - 0.5 * (LBank.MeanBreathSteps + 4.0)) < 0.15,
    'BlendMotifBanks weighted-averages MeanBreathSteps (' + FormatFloat('0.00', LBlended.MeanBreathSteps) + ')');
end;

function WindowRms(const ASamples: TAudioSamples; const AStartFrame, AEndFrame: Integer): Double;
var
  I, N: Integer;
  LSumSq, L, R: Double;
begin
  LSumSq := 0.0;
  N := 0;
  for I := Max(0, AStartFrame) to Min((Length(ASamples) div 2) - 1, AEndFrame) do
  begin
    L := ASamples[I * 2];
    R := ASamples[I * 2 + 1];
    LSumSq := LSumSq + 0.5 * (L * L + R * R);
    Inc(N);
  end;
  if N <= 0 then Result := 0.0
  else Result := Sqrt(LSumSq / Double(N));
end;

{ 2. [v54-SYN-01]: Fretted performer PhraseFinal lookahead & natural physical string ring-out }
procedure TestPhraseFinalNaturalRingOut;
const
  CRate = 48000;
var
  LProf: TPhysicalRigProfile;
  LPlanner: TFrettedPerformerPlanner;
  LNotes: TMusicalNoteRequests;
  LGestures, LSingleA, LSingleB: TStringGestureEvents;
  LRigTight, LRigPhrase: TPhysicalStringRig;
  LSmpTight, LSmpPhrase: TAudioSamples;
  LRmsBodyTight, LRmsTailTight, LRmsBodyPhrase, LRmsTailPhrase: Double;
  LDropTightDb, LDropPhraseDb: Double;
begin
  WriteLn('=== 2. [v54-SYN-01] PhraseFinal Lookahead & Natural Physical Guitar Ring-Out ===');
  LProf := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtDraft);

  { Test A: Planner sets PhraseFinal=False before tight 40ms gap, True before 1.5s breath }
  SetLength(LNotes, 2);
  LNotes[0] := Default(TMusicalNoteRequest);
  LNotes[0].StartFrame := 0;
  LNotes[0].EndFrame := Round(0.30 * CRate);
  LNotes[0].MidiNote := 64; { E4 }
  LNotes[0].Velocity01 := 0.85;
  LNotes[0].Staccato01 := 0.0;
  LNotes[0].ChordGroupId := -1;

  LNotes[1] := Default(TMusicalNoteRequest);
  LNotes[1].StartFrame := Round(0.34 * CRate); { only 40ms after note 0 }
  LNotes[1].EndFrame := Round(0.84 * CRate);
  LNotes[1].MidiNote := 67; { G4 }
  LNotes[1].Velocity01 := 0.85;
  LNotes[1].Staccato01 := 0.0;
  LNotes[1].ChordGroupId := -1;

  LPlanner := TFrettedPerformerPlanner.Create(LProf, CRate, 42);
  try
    LGestures := LPlanner.PlanGestures(LNotes);
  finally
    LPlanner.Free;
  end;
  AssertTrue(Length(LGestures) = 2, 'Fretted planner emitted 2 gesture events');
  AssertTrue(not LGestures[0].PhraseFinal,
    'Tight consecutive note (40ms gap) has PhraseFinal=False');
  AssertTrue(LGestures[1].PhraseFinal,
    'Phrase-ending note (open breath) has PhraseFinal=True');

  { Test B: Direct A/B physical simulation of identical E4 crunch note:
    LSingleA (PhraseFinal=False tight damp) vs LSingleB (PhraseFinal=True natural ring-out) }
  SetLength(LSingleA, 1);
  LSingleA[0] := LGestures[1];
  LSingleA[0].StartFrame := 0;
  LSingleA[0].EndFrame := Round(0.45 * CRate);
  LSingleA[0].PhraseFinal := False;

  SetLength(LSingleB, 1);
  LSingleB[0] := LSingleA[0];
  LSingleB[0].PhraseFinal := True;

  LRigTight := TPhysicalStringRig.Create(LProf, CRate, 77);
  try
    LRigTight.ScheduleGestures(LSingleA);
    LRigTight.RenderFrames(Round(1.0 * CRate), LSmpTight);
  finally
    LRigTight.Free;
  end;

  LRigPhrase := TPhysicalStringRig.Create(LProf, CRate, 77);
  try
    LRigPhrase.ScheduleGestures(LSingleB);
    LRigPhrase.RenderFrames(Round(1.0 * CRate), LSmpPhrase);
  finally
    LRigPhrase.Free;
  end;

  { Compare note body (0.15..0.40s) vs post-release tail (0.58..0.72s, i.e. +130..+270ms after EndFrame) }
  LRmsBodyTight  := WindowRms(LSmpTight,  Round(0.15 * CRate), Round(0.40 * CRate));
  LRmsTailTight  := WindowRms(LSmpTight,  Round(0.58 * CRate), Round(0.72 * CRate));
  LRmsBodyPhrase := WindowRms(LSmpPhrase, Round(0.15 * CRate), Round(0.40 * CRate));
  LRmsTailPhrase := WindowRms(LSmpPhrase, Round(0.58 * CRate), Round(0.72 * CRate));

  LDropTightDb  := 20.0 * Log10(Max(1E-6, LRmsTailTight) / Max(1E-6, LRmsBodyTight));
  LDropPhraseDb := 20.0 * Log10(Max(1E-6, LRmsTailPhrase) / Max(1E-6, LRmsBodyPhrase));

  AssertTrue(LRmsBodyPhrase > 0.01,
    'Physical electric guitar renders healthy body level (' + FormatFloat('0.000', LRmsBodyPhrase) + ')');
  AssertTrue(LRmsTailPhrase > LRmsTailTight * 1.6,
    'PhraseFinal=True rings noticeably fuller +130..+270ms post-release than tight mute (' +
    FormatFloat('0.0', LDropPhraseDb) + ' dB vs ' + FormatFloat('0.0', LDropTightDb) + ' dB)');
  AssertTrue((LDropPhraseDb - LDropTightDb) >= 4.0,
    'Natural phrase ring-out preserves >= 4 dB more sustain tail than tight rhythmic mute (delta=' +
    FormatFloat('0.0', LDropPhraseDb - LDropTightDb) + ' dB)');
end;

{ 3. [v53-OBS-02]: Calibrated aux percussion admission (genuine rock cowbell vs drumless acoustic) }
procedure TestCalibratedAuxPercussionAdmission;
var
  LProfRock, LProfAcoustic: TAcousticProfile;
  LProbsRock, LProbsAcoustic: array of Double;
  LNonNoneRock, LNonNoneAcoustic: Double;
  I: Integer;
begin
  WriteLn('=== 3. [v53-OBS-02] Calibrated Aux Percussion Admission ===');
  SetLength(LProbsRock, OrchestrationAuxCount);
  SetLength(LProbsAcoustic, OrchestrationAuxCount);

  { Rock track with moderate cowbell/shaker acoustic evidence }
  LProfRock := DefaultAcousticProfile;
  LProfRock.Valid := True;
  LProfRock.DrumPresence01 := 0.72;
  LProfRock.PercAux.Valid := True;
  LProfRock.PercAux.Metallic01 := 0.34;
  LProfRock.PercAux.WoodClick01 := 0.12;
  LProfRock.PercAux.Shaker01 := 0.14;
  LProfRock.PercAux.Jingle01 := 0.06;
  ScoreAuxPercussionFromProfile(LProfRock, LProbsRock);
  LNonNoneRock := 0.0;
  for I := 1 to OrchestrationAuxCount - 1 do
    LNonNoneRock := LNonNoneRock + LProbsRock[I];
  AssertTrue(LProbsRock[Ord(oakCowbell)] >= 0.06,
    'Rock+cowbell profile admits oakCowbell >= 0.06 into Graph 2 (' +
    FormatFloat('0.000', LProbsRock[Ord(oakCowbell)]) + ')');
  AssertTrue(LNonNoneRock >= 0.06,
    'Total non-none aux probability >= 0.06 (' + FormatFloat('0.000', LNonNoneRock) + ')');

  { Drumless solo acoustic track must stay oakNone }
  LProfAcoustic := DefaultAcousticProfile;
  LProfAcoustic.Valid := True;
  LProfAcoustic.DrumPresence01 := 0.04;
  LProfAcoustic.PercAux.Valid := True;
  LProfAcoustic.PercAux.Metallic01 := 0.02;
  LProfAcoustic.PercAux.WoodClick01 := 0.05;
  LProfAcoustic.PercAux.Shaker01 := 0.03;
  LProfAcoustic.PercAux.Jingle01 := 0.02;
  ScoreAuxPercussionFromProfile(LProfAcoustic, LProbsAcoustic);
  LNonNoneAcoustic := 0.0;
  for I := 1 to OrchestrationAuxCount - 1 do
    LNonNoneAcoustic := LNonNoneAcoustic + LProbsAcoustic[I];
  AssertTrue(LNonNoneAcoustic < 0.06,
    'Drumless acoustic profile stays oakNone (< 0.06, got ' + FormatFloat('0.000', LNonNoneAcoustic) + ')');
end;

begin
  TestMotifMiningAndProfile;
  TestPhraseFinalNaturalRingOut;
  TestCalibratedAuxPercussionAdmission;
  WriteLn('========================================');
  WriteLn('V55 MUSICAL FIXES TESTS — PASSED: ', GPassed, '   FAILED: ', GFailed);
  if GFailed > 0 then ExitCode := 1;
end.
