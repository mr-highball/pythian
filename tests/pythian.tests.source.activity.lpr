(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.source.activity;

{$mode delphi}
{$H+}

uses
  Classes,
  Math,
  SysUtils,
  fpjson,
  pythian.audio,
  pythian.bus,
  pythian.hash,
  pythian.wave,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.chord,
  pythian.pitch.track,
  pythian.music.pattern,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.music.proposal.codec,
  pythian.music.backing,
  pythian.music.decisions,
  pythian.acoustic.profile,
  pythian.instrument.recipe,
  pythian.instrument.fingerprint,
  pythian.wfc.musical.corpus,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.rhythm.lattice,
  pythian.wfc.instrumental,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.wfc.source.activity,
  pythian.tools.studio.jobs,
  pythian.tools.studio.projects,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.playlist.learning,
  pythian.tools.studio.sounds,
  pythian.tools.studio.style.json,
  pythian.tools.studio.source.activity;

type
  TSAChunkCollector = class
  private
    FChunks: TMusicDecisionChunks;
  public
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Chunks: TMusicDecisionChunks read FChunks;
  end;

const
  CSampleRate = 48000;
  CTempoUs100 = 600000; { 100 BPM -> 0.30s per 8th cell -> 14400 frames/cell -> 2.4s/bar }

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if ACondition then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('FAIL: ', AMessage);
  end;
end;

procedure TSAChunkCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  N: Integer;
begin
  N := Length(FChunks);
  SetLength(FChunks, N + 1);
  FChunks[N] := AChunk;
end;

procedure CheckAccountingInvariant(const AStage: TSourceActivityStage; const ATag: String);
var
  R: TSourceActivityRole;
  LSum: Int64;
begin
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LSum := AStage.Roles[R].AttackCells + AStage.Roles[R].HoldCells +
      AStage.Roles[R].RestCells + AStage.Roles[R].WeakUncertainCells +
      AStage.Roles[R].UnknownMissingCells + AStage.Roles[R].UnrecordedCells;
    Check(LSum = AStage.Roles[R].TotalCells,
      ATag + ': accounting invariant failed for ' + SourceActivityRoleKey(R));
    Check((AStage.Roles[R].RestRatio01 >= 0.0) and (AStage.Roles[R].RestRatio01 <= 1.0),
      ATag + ': RestRatio01 out of range for ' + SourceActivityRoleKey(R));
    Check((AStage.Roles[R].EmittedActiveRatio01 >= 0.0) and (AStage.Roles[R].EmittedActiveRatio01 <= 1.0),
      ATag + ': EmittedActiveRatio01 out of range for ' + SourceActivityRoleKey(R));
  end;
end;

function MakeSamples(const ASeconds: Double): TAudioSamples;
var
  LFrames: Integer;
begin
  Result := nil;
  LFrames := Round(ASeconds * CSampleRate);
  SetLength(Result, LFrames * 2);
end;

procedure AddToneRange(var ASamples: TAudioSamples; const AStartSec, AEndSec, AFreqHz, AAmp: Double;
  const AFadeSec: Double = 0.025);
var
  LFrames, LStart, LEnd, F, LFadeFrames: Integer;
  LT, LEnv, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Max(0, Round(AStartSec * CSampleRate));
  LEnd := Min(LFrames, Round(AEndSec * CSampleRate));
  LFadeFrames := Max(1, Round(AFadeSec * CSampleRate));
  for F := LStart to LEnd - 1 do
  begin
    LT := ToFloat64(F) / ToFloat64(CSampleRate);
    LEnv := 1.0;
    if (F - LStart) < LFadeFrames then
      LEnv := ToFloat64(F - LStart) / ToFloat64(LFadeFrames)
    else if (LEnd - 1 - F) < LFadeFrames then
      LEnv := ToFloat64(LEnd - 1 - F) / ToFloat64(LFadeFrames);
    LVal := AAmp * LEnv * Sin(2.0 * Pi * AFreqHz * LT);
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure AddKickHit(var ASamples: TAudioSamples; const ATimeSec, AAmp: Double);
var
  LFrames, LStart, LLen, I, F: Integer;
  LT, LFreq, LPhase, LEnv, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Round(ATimeSec * CSampleRate);
  LLen := Round(0.14 * CSampleRate);
  LPhase := 0.0;
  for I := 0 to LLen - 1 do
  begin
    F := LStart + I;
    if (F < 0) or (F >= LFrames) then Continue;
    LT := ToFloat64(I) / ToFloat64(CSampleRate);
    LFreq := 52.0 + 95.0 * Exp(-LT * 35.0);
    LPhase := LPhase + (2.0 * Pi * LFreq) / ToFloat64(CSampleRate);
    LEnv := Exp(-LT * 22.0);
    LVal := AAmp * LEnv * Sin(LPhase);
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure AddSnareHit(var ASamples: TAudioSamples; const ATimeSec, AAmp: Double; var ASeed: Cardinal);
var
  LFrames, LStart, LLen, I, F: Integer;
  LT, LEnv, LNoise, LBody, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Round(ATimeSec * CSampleRate);
  LLen := Round(0.11 * CSampleRate);
  for I := 0 to LLen - 1 do
  begin
    F := LStart + I;
    if (F < 0) or (F >= LFrames) then Continue;
    LT := ToFloat64(I) / ToFloat64(CSampleRate);
    ASeed := Cardinal(QWord(ASeed) * 1664525 + 1013904223);
    LNoise := (ToFloat64(ASeed and $FFFF) / 32768.0) - 1.0;
    LBody := Sin(2.0 * Pi * 195.0 * LT) * Exp(-LT * 30.0);
    LEnv := Exp(-LT * 26.0);
    LVal := AAmp * (0.45 * LBody + 0.55 * LNoise * LEnv);
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure AddHatHit(var ASamples: TAudioSamples; const ATimeSec, AAmp: Double; var ASeed: Cardinal);
var
  LFrames, LStart, LLen, I, F: Integer;
  LT, LEnv, LPrev, LCur, LHp, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Round(ATimeSec * CSampleRate);
  LLen := Round(0.045 * CSampleRate);
  LPrev := 0.0;
  for I := 0 to LLen - 1 do
  begin
    F := LStart + I;
    if (F < 0) or (F >= LFrames) then Continue;
    LT := ToFloat64(I) / ToFloat64(CSampleRate);
    ASeed := Cardinal(QWord(ASeed) * 1664525 + 1013904223);
    LCur := (ToFloat64(ASeed and $FFFF) / 32768.0) - 1.0;
    LHp := LCur - LPrev;
    LPrev := LCur;
    LEnv := Exp(-LT * 70.0);
    LVal := AAmp * 0.5 * LHp * LEnv;
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure AddNoiseRange(var ASamples: TAudioSamples; const AStartSec, AEndSec,
  AAmp: Double; var ASeed: Cardinal);
var
  LFrames: Integer;
  LStart: Integer;
  LEnd: Integer;
  F: Integer;
  LNoise: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Max(0, Round(AStartSec * CSampleRate));
  LEnd := Min(LFrames, Round(AEndSec * CSampleRate));
  for F := LStart to LEnd - 1 do
  begin
    ASeed := Cardinal(QWord(ASeed) * 1664525 + 1013904223);
    LNoise := AAmp * ((ToFloat64(ASeed and $FFFF) / 32768.0) - 1.0);
    ASamples[F * 2] := ASamples[F * 2] + LNoise;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LNoise;
  end;
end;

procedure RunRealProposalPipeline(const AClip: TAudioClip; const ASourceId: String;
  out AGrid: TProposedMusicalGrid; out AProfile: TAcousticProfile;
  out ACorpus: TLearnedProductionCorpus; out AMotifs: TLearnedMotifBank);
var
  LHarm, LPerc: TAudioClip;
  LMeasured: TMusicalObservations;
  LExpectedBars: Integer;
  LBarTempos: TBarTempoObservations;
  LBarFx: TBarFxObservations;
begin
  LHarm := nil;
  LPerc := nil;
  try
    LMeasured := MeasureMusicalObservationsWithClips(AClip, LHarm, LPerc);
    AProfile := MeasureAcousticProfileSeparated(AClip, LHarm, LPerc, CTempoUs100);
    AGrid := ProposeMusicalGrid(LMeasured, AClip.SampleRate, AClip.FrameCount, CTempoUs100, 0);
    AGrid.SourceId := ASourceId;
    AGrid.SourceOffset := 0;
    MeasureBackingPerformance(AClip, AGrid);
    LExpectedBars := Length(AGrid.Frames) div 8;
    LBarTempos := nil;
    LBarFx := nil;
    if LExpectedBars > 0 then
    begin
      LBarTempos := MeasureBarTempoObservations(AClip, CTempoUs100, LExpectedBars);
      LBarFx := MeasureBarFxObservations(AClip, CTempoUs100, LExpectedBars,
        AProfile.EchoDelayBeatRatio);
    end;
    ACorpus := LearnProductionCorpusFromGrid(AGrid, AProfile, ASourceId,
      LBarTempos, CTempoUs100, LBarFx);
    AMotifs := LearnMotifBankFromGrid(AGrid, AProfile, ASourceId);
  finally
    LPerc.Free;
    LHarm.Free;
  end;
end;

procedure TestSilentControl;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage, LCorpStage: TSourceActivityStage;
  LRep: TSourceActivityReport;
  LJson: TJSONObject;
begin
  WriteLn('Running Test 1: Silent synthetic control...');
  LSamples := MakeSamples(9.6); { 4 bars @ 100 BPM }
  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-silent', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;

  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, True, True);
  Check(LPropStage.Available, 'silent: proposal stage available');
  Check(LPropStage.CellCount >= 24, 'silent: at least 24 cells proposed');
  CheckAccountingInvariant(LPropStage, 'silent-proposal');
  Check(LPropStage.Roles[sarBass].RestRatio01 = 1.0, 'silent: bass 100% rest');
  Check(LPropStage.Roles[sarHarmony].RestRatio01 = 1.0, 'silent: harmony 100% rest');
  Check(LPropStage.Roles[sarLead].RestRatio01 = 1.0, 'silent: lead 100% rest');
  Check(LPropStage.Roles[sarKick].AttackCells = 0, 'silent: zero kick hits');
  Check(LPropStage.Roles[sarSnare].AttackCells = 0, 'silent: zero snare hits');
  Check(LPropStage.Roles[sarHat].AttackCells = 0, 'silent: zero hat hits');
  Check(Length(LPropStage.Timeline) = LPropStage.CellCount, 'silent: timeline matches cell count');
  Check(LPropStage.Timeline[0].StartFrame >= 0, 'silent: cell 0 has valid source frame coordinate');
  Check(LPropStage.Timeline[0].EndFrame > LPropStage.Timeline[0].StartFrame,
    'silent: cell 0 has positive frame span');

  LCorpStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoSyntheticFixture);
  CheckAccountingInvariant(LCorpStage, 'silent-corpus');

  LRep := BuildSourceActivityReport('synthetic-silent', [LPropStage, LCorpStage]);
  Check(LRep.Valid, 'silent: report valid');
  LJson := EncodeSourceActivityReportJSON(LRep);
  try
    Check(LJson.Strings['format'] = SourceActivityDiagnosticFormat, 'silent: JSON format');
  finally
    LJson.Free;
  end;
end;

procedure TestSparseSustainedControl;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage, LCorpStage: TSourceActivityStage;
  LRep: TSourceActivityReport;
begin
  WriteLn('Running Test 2: Sparse sustained synthetic control...');
  LSamples := MakeSamples(9.6); { 4 bars @ 100 BPM }
  { Bar 0..1: soft sustained C2 bass (65.41 Hz) + C3-E3-G3 triad (130.81, 164.81, 196.0 Hz).
    Bar 2..3: F2 bass (87.31 Hz) + F3-A3-C4 triad (174.61, 220.0, 261.63 Hz).
    Zero drums, zero lead melody. }
  AddToneRange(LSamples, 0.0, 4.8, 65.41, 0.24, 0.12);
  AddToneRange(LSamples, 0.0, 4.8, 130.81, 0.14, 0.15);
  AddToneRange(LSamples, 0.0, 4.8, 164.81, 0.13, 0.15);
  AddToneRange(LSamples, 0.0, 4.8, 196.00, 0.12, 0.15);

  AddToneRange(LSamples, 4.8, 9.6, 87.31, 0.24, 0.12);
  AddToneRange(LSamples, 4.8, 9.6, 174.61, 0.14, 0.15);
  AddToneRange(LSamples, 4.8, 9.6, 220.00, 0.13, 0.15);
  AddToneRange(LSamples, 4.8, 9.6, 261.63, 0.12, 0.15);
  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-sparse-sustained', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;
  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, True, True);
  LCorpStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoSyntheticFixture);

  Check(LPropStage.Available, 'sparse: proposal available');
  CheckAccountingInvariant(LPropStage, 'sparse-proposal');
  CheckAccountingInvariant(LCorpStage, 'sparse-corpus');
  Check(LPropStage.Roles[sarBass].EmittedActiveRatio01 >= 0.70,
    'sparse: bass is detected as active');
  Check(LPropStage.Roles[sarHarmony].EmittedActiveRatio01 >= 0.70,
    'sparse: harmony is detected as active');
  Check(LPropStage.Roles[sarHarmony].HoldRatio01 >= 0.50,
    'sparse: sustained harmony has majority hold cells');
  Check(LPropStage.Roles[sarLead].RestRatio01 = 1.0,
    'sparse: proposal correctly measures 100% lead rest on leadless pad');
  Check(LPropStage.Roles[sarKick].AttackCells = 0, 'sparse: zero kick hits');
  Check(LPropStage.Roles[sarSnare].AttackCells = 0, 'sparse: zero phantom snare hits on drumless pad');
  Check(LPropStage.Roles[sarHat].AttackCells = 0, 'sparse: zero hat hits');

  LRep := BuildSourceActivityReport('synthetic-sparse-sustained', [LPropStage, LCorpStage]);
  Check(Length(LMotifs.Motifs) = 0,
    'sparse: motif miner preserves 100% lead rest instead of fabricating soprano fallback motif');
  Check(not LRep.Divergences[sarLead].Detected,
    'sparse: zero proposal -> pooled_corpus lead divergence on leadless pad');
  WriteLn(FormatSourceActivityReportText(LRep));
end;

procedure TestPulseOnlyControl;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage, LCorpStage: TSourceActivityStage;
  LSeed: Cardinal;
  B: Integer;
  LBarStart: Double;
begin
  WriteLn('Running Test 3: Pulse-only (drums only, no pitched parts) synthetic control...');
  LSamples := MakeSamples(9.6); { 4 bars @ 100 BPM }
  LSeed := 424242;
  for B := 0 to 3 do
  begin
    LBarStart := B * 2.4;
    AddKickHit(LSamples, LBarStart + 0.0, 0.55);
    AddHatHit(LSamples, LBarStart + 0.3, 0.35, LSeed);
    AddSnareHit(LSamples, LBarStart + 0.6, 0.50, LSeed);
    AddHatHit(LSamples, LBarStart + 0.9, 0.35, LSeed);
    AddKickHit(LSamples, LBarStart + 1.2, 0.55);
    AddHatHit(LSamples, LBarStart + 1.5, 0.35, LSeed);
    AddSnareHit(LSamples, LBarStart + 1.8, 0.50, LSeed);
    AddHatHit(LSamples, LBarStart + 2.1, 0.35, LSeed);
  end;
  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-pulse-only', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;
  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, False, True);
  LCorpStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoSyntheticFixture);

  Check(LPropStage.Available, 'pulse: proposal available');
  CheckAccountingInvariant(LPropStage, 'pulse-proposal');
  CheckAccountingInvariant(LCorpStage, 'pulse-corpus');
  Check((LPropStage.Roles[sarKick].AttackCells + LPropStage.Roles[sarSnare].AttackCells +
    LPropStage.Roles[sarHat].AttackCells) >= 8,
    'pulse: drum transients detected across 4 bars');
  Check(LPropStage.Roles[sarKick].RestCells > 0, 'pulse: kick has rests between beats');
  Check(LPropStage.Roles[sarHarmony].RestRatio01 >= 0.50,
    'pulse: harmony rests on drum-only percussive audio');
  Check(LPropStage.Roles[sarBass].RestRatio01 >= 0.50,
    'pulse: bass rests on drum-only percussive audio');
end;

procedure TestUpperChordPadNoPhantomLeadControl;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage: TSourceActivityStage;
  F: Integer;
  LT, LV, LLfo1, LLfo2: Double;
begin
  WriteLn('Running Test 3b: Upper-register modulated 4-voice chord pad (no foreground lead)...');
  LSamples := MakeSamples(9.6); { 4 bars @ 100 BPM }
  { C2 bass (65.41 Hz) + lush upper-mid 4-note chord pad in 260..500 Hz
    (C4=261.63, E4=329.63, G4=392.00, B4=493.88 Hz) with gentle slow chorus
    amplitude beating so tones trade dominance without any foreground lead! }
  for F := 0 to (Length(LSamples) div 2) - 1 do
  begin
    LT := ToFloat64(F) / ToFloat64(CSampleRate);
    LLfo1 := 1.0 + 0.14 * Sin(2.0 * Pi * 0.85 * LT);
    LLfo2 := 1.0 + 0.14 * Cos(2.0 * Pi * 1.15 * LT);
    LV := 0.22 * Sin(2.0 * Pi * 65.41 * LT) +
          0.11 * LLfo1 * Sin(2.0 * Pi * 261.63 * LT) +
          0.11 * LLfo2 * Sin(2.0 * Pi * 329.63 * LT) +
          0.11 * LLfo1 * Sin(2.0 * Pi * 392.00 * LT) +
          0.11 * LLfo2 * Sin(2.0 * Pi * 493.88 * LT);
    LSamples[F * 2] := LV;
    LSamples[F * 2 + 1] := LV;
  end;
  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-upper-chord-pad', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;
  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, False, True);
  CheckAccountingInvariant(LPropStage, 'upper-chord-pad-proposal');
  Check(LPropStage.Roles[sarHarmony].EmittedActiveRatio01 >= 0.70,
    'upper-chord-pad: harmony stays active');
  Check(LPropStage.Roles[sarLead].AttackRatePerBar <= 1.0,
    'upper-chord-pad: competing chord partials do not fabricate dense lead attacks');
  Check(LPropStage.Roles[sarLead].RestRatio01 >= 0.65,
    'upper-chord-pad: lead remains predominantly at rest without foreground melody');
  Check(LPropStage.Roles[sarBass].AttackRatePerBar <= 2.0,
    'upper-chord-pad: sustained sub-bass does not fragment into rapid re-attacks');
  Check(LPropStage.Roles[sarSnare].AttackCells = 0,
    'upper-chord-pad: zero phantom snare hits');
end;

procedure TestDenseWithRestDropControl;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage: TSourceActivityStage;
  LSeed: Cardinal;
  B, C, LDropSilenceCells, LActiveBarCells: Integer;
  LBarStart, LCellStartSec, LCellEndSec: Double;
begin
  WriteLn('Running Test 4: Dense multi-part with explicit bar-2 rest drop...');
  LSamples := MakeSamples(9.6); { 4 bars @ 100 BPM: bars 0, 1, 3 dense; bar 2 (4.8s..7.2s) total rest }
  LSeed := 991122;
  for B := 0 to 3 do
  begin
    if B = 2 then Continue; { full-bar negative space / rest bar! }
    LBarStart := B * 2.4;
    AddToneRange(LSamples, LBarStart, LBarStart + 2.35, 82.41, 0.25, 0.02); { E2 bass }
    AddToneRange(LSamples, LBarStart, LBarStart + 2.35, 164.81, 0.14, 0.03); { E3 }
    AddToneRange(LSamples, LBarStart, LBarStart + 2.35, 246.94, 0.13, 0.03); { B3 }
    AddToneRange(LSamples, LBarStart + 0.0, LBarStart + 0.55, 659.25, 0.18, 0.015); { E5 lead }
    AddToneRange(LSamples, LBarStart + 0.6, LBarStart + 1.15, 783.99, 0.18, 0.015); { G5 lead }
    AddToneRange(LSamples, LBarStart + 1.2, LBarStart + 1.75, 880.00, 0.18, 0.015); { A5 lead }
    AddKickHit(LSamples, LBarStart + 0.0, 0.45);
    AddSnareHit(LSamples, LBarStart + 0.6, 0.40, LSeed);
    AddKickHit(LSamples, LBarStart + 1.2, 0.45);
    AddSnareHit(LSamples, LBarStart + 1.8, 0.40, LSeed);
    AddHatHit(LSamples, LBarStart + 0.3, 0.25, LSeed);
    AddHatHit(LSamples, LBarStart + 0.9, 0.25, LSeed);
    AddHatHit(LSamples, LBarStart + 1.5, 0.25, LSeed);
    AddHatHit(LSamples, LBarStart + 2.1, 0.25, LSeed);
  end;
  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-dense-drop', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;
  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, True, True);
  CheckAccountingInvariant(LPropStage, 'dense-drop-proposal');

  LDropSilenceCells := 0;
  LActiveBarCells := 0;
  for C := 0 to High(LPropStage.Timeline) do
  begin
    LCellStartSec := ToFloat64(LPropStage.Timeline[C].StartFrame) / ToFloat64(CSampleRate);
    LCellEndSec := ToFloat64(LPropStage.Timeline[C].EndFrame) / ToFloat64(CSampleRate);
    if (LCellStartSec >= 4.95) and (LCellEndSec <= 7.05) then
    begin
      if (LPropStage.Timeline[C].States[sarBass] = resMeasuredRest) and
         (LPropStage.Timeline[C].States[sarHarmony] = resMeasuredRest) and
         (LPropStage.Timeline[C].States[sarLead] = resMeasuredRest) then
        Inc(LDropSilenceCells);
    end
    else if (LCellStartSec >= 0.1) and (LCellEndSec <= 2.3) then
    begin
      if (LPropStage.Timeline[C].States[sarBass] <> resMeasuredRest) or
         (LPropStage.Timeline[C].States[sarHarmony] <> resMeasuredRest) then
        Inc(LActiveBarCells);
    end;
  end;
  Check(LDropSilenceCells >= 4, 'dense-drop: bar 2 rest cells localized by frame coordinates');
  Check(LActiveBarCells >= 4, 'dense-drop: bar 0 active cells localized by frame coordinates');
end;

procedure TestBassRestAfterUnknownGap;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LHarm: TAudioClip;
  LPerc: TAudioClip;
  LMeasured: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  LSeed: Cardinal;
  B: Integer;
  C: Integer;
  F: Integer;
  J: Integer;
  LFirst: Integer;
  LLast: Integer;
  LGap: Integer;
  LReturn: Integer;
  LStart: Double;
begin
  WriteLn('Running Test 4b: Bass rest after an unknown evidence gap...');
  LSamples := MakeSamples(9.6);
  LSeed := 8675309;
  { Two strong pitched bars establish genuine bass contrast and enough
    percussion for separated low-band evidence. }
  for B := 0 to 1 do
  begin
    LStart := B * 2.4;
    AddToneRange(LSamples, LStart, LStart + 2.35, 82.41, 0.28, 0.02);
    AddToneRange(LSamples, LStart, LStart + 2.35, 164.81, 0.15, 0.02);
    AddToneRange(LSamples, LStart, LStart + 2.35, 246.94, 0.12, 0.02);
    AddKickHit(LSamples, LStart, 0.32);
    AddSnareHit(LSamples, LStart + 0.6, 0.28, LSeed);
    AddKickHit(LSamples, LStart + 1.2, 0.32);
    AddSnareHit(LSamples, LStart + 1.8, 0.28, LSeed);
  end;
  { One active, unpitched cell creates an honest unknown proposal cell. The
    next cell has a clear chord bed but a deep bass trough. It cannot hold a
    voice from the unknown cell and must begin with a measured bass rest. }
  AddNoiseRange(LSamples, 4.8, 5.4, 0.18, LSeed);
  AddToneRange(LSamples, 5.4, 5.7, 82.41, 0.006, 0.01);
  AddToneRange(LSamples, 5.4, 5.7, 164.81, 0.22, 0.01);
  AddToneRange(LSamples, 5.4, 5.7, 246.94, 0.18, 0.01);

  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  LHarm := nil;
  LPerc := nil;
  try
    LMeasured := MeasureMusicalObservationsWithClips(LClip, LHarm, LPerc);
    { Keep this boundary case deterministic. The noise interval has measured
      energy and no reliable pitch class, exactly the observation contract
      represented by an unknown proposal cell. }
    LFirst := Round(4.7 * CSampleRate) div LMeasured.AnalysisOptions.HopFrames;
    LLast := (Round(5.35 * CSampleRate) - 1) div LMeasured.AnalysisOptions.HopFrames;
    LFirst := Max(0, Min(High(LMeasured.Features), LFirst));
    LLast := Max(LFirst, Min(High(LMeasured.Features), LLast));
    for F := LFirst to LLast do
      for J := 0 to 11 do
      begin
        LMeasured.Features[F].Chroma[J] := 0.0;
        if F <= High(LMeasured.HarmonicFeatures) then
          LMeasured.HarmonicFeatures[F].Chroma[J] := 0.0;
        if F <= High(LMeasured.BassFeatures) then
          LMeasured.BassFeatures[F].Chroma[J] := 0.0;
      end;
    LGrid := ProposeMusicalGrid(LMeasured, LClip.SampleRate, LClip.FrameCount,
      CTempoUs100, 0);
  finally
    LPerc.Free;
    LHarm.Free;
    LClip.Free;
  end;
  LGap := -1;
  LReturn := -1;
  for C := 0 to High(LGrid.Known) - 1 do
    if (not LGrid.Known[C]) and LGrid.Known[C + 1] then
    begin
      LGap := C;
      LReturn := C + 1;
      Break;
    end;
  Check((LGap >= 0) and (LReturn >= 0),
    'bass-gap: synthetic noise creates unknown-to-known transition');
  if LReturn >= 0 then
  begin
    Check(Length(LGrid.Frames[LGap]) = 0,
      'bass-gap: unknown cell has no invented voices');
    Check((Length(LGrid.Frames[LReturn]) >= 1) and
      (LGrid.Frames[LReturn][0].Action = caRest),
      'bass-gap: bass trough after unknown cell starts at rest');
  end;
end;

procedure TestMissingFieldHonestyAndDivergenceDetector;
var
  LEmptyGrid: TProposedMusicalGrid;
  LEmptyCorpus: TLearnedProductionCorpus;
  LEmptyMotifs: TLearnedMotifBank;
  LS1, LS2, LS3, LS4: TSourceActivityStage;
  LRep: TSourceActivityReport;
  LChunks: TMusicDecisionChunks;
  LCellFrames, I: Integer;
  LClips: array[0..5] of TAudioClip;
  LStemBuf: TAudioSamples;
begin
  WriteLn('Running Test 5: Missing-field honesty, decision cue slicing, stem RMS, and divergence detector...');

  { 5a. Empty grid reports missing proposal.frames without fabricating }
  LEmptyGrid := Default(TProposedMusicalGrid);
  LS1 := AnalyzeProposalGridActivity(LEmptyGrid, saoRecordedRuntime, False, True);
  Check(not LS1.Available, 'empty grid: not available');
  Check(Length(LS1.MissingFields) >= 1, 'empty grid: records missing field');
  Check(LS1.MissingFields[0] = 'proposal.frames', 'empty grid: names proposal.frames');

  { 5b. Empty corpus reports missing production_corpus and motif_bank }
  LEmptyCorpus := DefaultLearnedProductionCorpus;
  LEmptyMotifs := DefaultLearnedMotifBank;
  LS2 := AnalyzeProductionCorpusActivity(LEmptyCorpus, LEmptyMotifs, saoRecordedRuntime);
  Check(not LS2.Available, 'empty corpus: not available');
  Check(Length(LS2.MissingFields) = 2, 'empty corpus: records both missing fields');

  { 5c. Synthetic divergence detection: rest collapsed, sustain fragmented, unsupported activity }
  LS1 := EmptySourceActivityStage(saskProposal, saoSyntheticFixture);
  LS1.Available := True;
  LS1.CellCount := 32;
  { Bass: sustained (4 attacks, 28 holds) }
  LS1.Roles[sarBass].AttackCells := 4;
  LS1.Roles[sarBass].EmittedAttackCells := 4;
  LS1.Roles[sarBass].HoldCells := 28;
  LS1.Roles[sarBass].EmittedHoldCells := 28;
  FinalizeRoleActivityCounts(LS1.Roles[sarBass], 0, 0, 0);
  { Harmony: 50% rest, 50% active }
  LS1.Roles[sarHarmony].AttackCells := 4;
  LS1.Roles[sarHarmony].EmittedAttackCells := 4;
  LS1.Roles[sarHarmony].HoldCells := 12;
  LS1.Roles[sarHarmony].EmittedHoldCells := 12;
  LS1.Roles[sarHarmony].RestCells := 16;
  FinalizeRoleActivityCounts(LS1.Roles[sarHarmony], 0, 0, 0);
  { Lead: 100% rest }
  LS1.Roles[sarLead].RestCells := 32;
  FinalizeRoleActivityCounts(LS1.Roles[sarLead], 0, 0, 0);
  { Kick: 8 attacks, 24 rests (consistent) }
  LS1.Roles[sarKick].AttackCells := 8;
  LS1.Roles[sarKick].EmittedAttackCells := 8;
  LS1.Roles[sarKick].RestCells := 24;
  FinalizeRoleActivityCounts(LS1.Roles[sarKick], 0, 0, 0);

  LS2 := EmptySourceActivityStage(saskLogicalJournal, saoSyntheticFixture);
  LS2.Available := True;
  LS2.CellCount := 32;
  { Bass fragmented to 24 attacks/32 cells = 6.0 atk/bar }
  LS2.Roles[sarBass].AttackCells := 24;
  LS2.Roles[sarBass].EmittedAttackCells := 24;
  LS2.Roles[sarBass].HoldCells := 8;
  LS2.Roles[sarBass].EmittedHoldCells := 8;
  FinalizeRoleActivityCounts(LS2.Roles[sarBass], 0, 0, 0);
  { Harmony rest collapsed to 0% rest }
  LS2.Roles[sarHarmony].AttackCells := 8;
  LS2.Roles[sarHarmony].EmittedAttackCells := 8;
  LS2.Roles[sarHarmony].HoldCells := 24;
  LS2.Roles[sarHarmony].EmittedHoldCells := 24;
  FinalizeRoleActivityCounts(LS2.Roles[sarHarmony], 0, 0, 0);
  { Lead gained 20 attacks out of nowhere }
  LS2.Roles[sarLead].AttackCells := 20;
  LS2.Roles[sarLead].EmittedAttackCells := 20;
  LS2.Roles[sarLead].RestCells := 12;
  FinalizeRoleActivityCounts(LS2.Roles[sarLead], 0, 0, 0);
  { Kick stayed consistent }
  LS2.Roles[sarKick].AttackCells := 8;
  LS2.Roles[sarKick].EmittedAttackCells := 8;
  LS2.Roles[sarKick].RestCells := 24;
  FinalizeRoleActivityCounts(LS2.Roles[sarKick], 0, 0, 0);

  LRep := BuildSourceActivityReport('synthetic-divergences', [LS1, LS2]);
  Check(LRep.Divergences[sarBass].Detected and
    (LRep.Divergences[sarBass].DivergenceKind = 'sustain_fragmented_to_reattacks'),
    'divergence: detects bass sustain fragmentation');
  Check(LRep.Divergences[sarHarmony].Detected and
    (LRep.Divergences[sarHarmony].DivergenceKind = 'rest_collapsed_to_activity'),
    'divergence: detects harmony rest collapse');
  Check(LRep.Divergences[sarLead].Detected and
    (LRep.Divergences[sarLead].DivergenceKind = 'unsupported_activity_added'),
    'divergence: detects unsupported lead activity');
  Check((not LRep.Divergences[sarKick].Detected) and
    (LRep.Divergences[sarKick].DivergenceKind = 'consistent'),
    'divergence: kick remains consistent');
  Check(LRep.Divergences[sarSnare].DivergenceKind = 'unknown_evidence_gap',
    'divergence: snare reports unknown_evidence_gap honestly');

  { 5d. Decision chunk cue-window slicing: 16 cells, cells 0..7 lead active, cells 8..15 lead rest }
  LCellFrames := 14400;
  SetLength(LChunks, 1);
  LChunks[0] := Default(TMusicDecisionChunk);
  LChunks[0].Version := MusicDecisionVersion;
  LChunks[0].FirstCell := 0;
  LChunks[0].StartFrame := 0;
  SetLength(LChunks[0].Cells, 16);
  for I := 0 to 15 do
  begin
    LChunks[0].Cells[I].FrameCount := LCellFrames;
    SetLength(LChunks[0].Cells[I].Parts, 6);
    { Bass always holds after cell 0 }
    if I = 0 then LChunks[0].Cells[I].Parts[0].Action := caAttack
    else LChunks[0].Cells[I].Parts[0].Action := caHold;
    SetLength(LChunks[0].Cells[I].Parts[0].Tones, 1);
    LChunks[0].Cells[I].Parts[0].Tones[0].Pitch := 40;
    LChunks[0].Cells[I].Parts[0].Tones[0].Velocity := 90;
    { Lead active cells 0..7, rest cells 8..15 }
    if I < 8 then
    begin
      LChunks[0].Cells[I].Parts[2].Action := caAttack;
      SetLength(LChunks[0].Cells[I].Parts[2].Tones, 1);
      LChunks[0].Cells[I].Parts[2].Tones[0].Pitch := 72;
      LChunks[0].Cells[I].Parts[2].Tones[0].Velocity := 88;
    end
    else
      LChunks[0].Cells[I].Parts[2].Action := caRest;
  end;

  { Slice only cells 8..15 (frames 8*14400 .. 16*14400) }
  LS3 := AnalyzeDecisionChunksActivity(LChunks, saskLogicalJournal, CSampleRate,
    saoSyntheticFixture, True, Int64(8) * LCellFrames, Int64(16) * LCellFrames);
  Check(LS3.Available, 'cue slice: available');
  Check(LS3.CellCount = 8, 'cue slice: exactly 8 cells in cue window');
  Check(LS3.Roles[sarLead].RestRatio01 = 1.0, 'cue slice: lead is 100% rest in dropout cue');
  Check(LS3.Roles[sarBass].ActiveRatio01 = 1.0, 'cue slice: bass stays 100% active during lead dropout');
  CheckAccountingInvariant(LS3, 'cue-slice-journal');

  { 5e. Rendered stem clips activity analyzer }
  for I := 0 to 5 do LClips[I] := nil;
  try
    for I := 0 to 5 do
    begin
      LStemBuf := MakeSamples(4.8); { 2 bars = 16 cells }
      if I = 0 then
        AddToneRange(LStemBuf, 0.0, 4.8, 65.41, 0.30, 0.01) { Bass active all 2 bars }
      else if I = 2 then
        AddToneRange(LStemBuf, 0.0, 2.4, 523.25, 0.25, 0.01); { Lead active bar 0, silent bar 1 }
      LClips[I] := TAudioClip.Create(CSampleRate, 2, LStemBuf);
    end;
    LS4 := AnalyzeStemClipsActivity(LClips, LCellFrames, saoSyntheticFixture,
      Int64(8) * LCellFrames, Int64(16) * LCellFrames);
    Check(LS4.Available, 'stems cue: available');
    CheckAccountingInvariant(LS4, 'stems-cue');
    Check(LS4.Roles[sarBass].ActiveRatio01 >= 0.90, 'stems cue: bass stem active in bar 1');
    Check(LS4.Roles[sarLead].RestRatio01 >= 0.90, 'stems cue: lead stem silent in bar 1');
  finally
    for I := 0 to 5 do LClips[I].Free;
  end;
end;

procedure TestCorpusSparseBarTextureAndSoftTimbre;
var
  LGrid: TProposedMusicalGrid;
  LSoftProf, LPluckProf: TAcousticProfile;
  LSoftCorp, LPluckCorp: TLearnedProductionCorpus;
  C, B, S, LSparseCount: Integer;
  LInst0, LInst1, LInst2, LReason: String;
  LLev0, LLev1, LLev2, LLev3, LLev4, LLev5: Integer;
begin
  WriteLn('Running Test 6: Sparse-bar retention, soft-pad texture gating, and soft-attack timbre match...');
  { Construct a 4-bar proposed grid: bars 0, 1, 3 have 4 drum hits; bar 2 is a sparse
    1-hit breathing bar. Sustained whole-bar chords, soft sustained bass. }
  LGrid := Default(TProposedMusicalGrid);
  LGrid.Version := MusicalProposalVersion;
  LGrid.Policy := MusicalProposalPolicy;
  LGrid.SampleRate := CSampleRate;
  LGrid.TempoMicroseconds := CTempoUs100;
  LGrid.SourceId := 'synthetic-sparse-bar-grid';
  LGrid.SourceFrames := 32 * 14400;
  SetLength(LGrid.Frames, 32);
  SetLength(LGrid.Known, 32);
  SetLength(LGrid.PitchOrigins, 32);
  SetLength(LGrid.Drums, 32);
  SetLength(LGrid.CellOffsets, 33);
  for C := 0 to 32 do
    LGrid.CellOffsets[C] := Int64(C) * 14400;

  for B := 0 to 3 do
    for S := 0 to 7 do
    begin
      C := B * 8 + S;
      LGrid.Known[C] := True;
      LGrid.PitchOrigins[C] := mppSpectral;
      SetLength(LGrid.Frames[C], 3);
      { Sustained bass: attack on step 0, hold 1..7 }
      if S = 0 then LGrid.Frames[C][0].Action := caAttack else LGrid.Frames[C][0].Action := caHold;
      SetLength(LGrid.Frames[C][0].Tones, 1);
      LGrid.Frames[C][0].Tones[0].Pitch := 36;
      LGrid.Frames[C][0].Tones[0].Velocity := 96;
      { Sustained triad harmony: attack on step 0, hold 1..7 }
      if S = 0 then LGrid.Frames[C][1].Action := caAttack else LGrid.Frames[C][1].Action := caHold;
      SetLength(LGrid.Frames[C][1].Tones, 3);
      LGrid.Frames[C][1].Tones[0].Pitch := 60; LGrid.Frames[C][1].Tones[0].Velocity := 90;
      LGrid.Frames[C][1].Tones[1].Pitch := 64; LGrid.Frames[C][1].Tones[1].Velocity := 90;
      LGrid.Frames[C][1].Tones[2].Pitch := 67; LGrid.Frames[C][1].Tones[2].Velocity := 90;
      { Gentle sparse lead attacks }
      if (S = 0) or (S = 2) or (S = 4) then
      begin
        LGrid.Frames[C][2].Action := caAttack;
        SetLength(LGrid.Frames[C][2].Tones, 1);
        LGrid.Frames[C][2].Tones[0].Pitch := 72 + S;
        LGrid.Frames[C][2].Tones[0].Velocity := 88;
      end
      else
        LGrid.Frames[C][2].Action := caRest;

      if B = 2 then
      begin
        { Sparse breathing bar: only 1 soft kick on beat 1! }
        if S = 0 then LGrid.Drums[C][0] := 78;
      end
      else
      begin
        if (S = 0) or (S = 4) then LGrid.Drums[C][0] := 102;
        if (S = 2) or (S = 6) then LGrid.Drums[C][1] := 94;
      end;
    end;

  { Soft sustained dark profile with sub-beat drive (classic soft synth pad over beat) }
  LSoftProf := DefaultAcousticProfile;
  LSoftProf.Valid := True;
  LSoftProf.TimbreFamily := atfElectronicSynth;
  LSoftProf.Brightness01 := 0.11;
  LSoftProf.SubWeight01 := 0.70;
  LSoftProf.SpaceTail01 := 0.75;
  LSoftProf.MidSpaceTail01 := 0.92;
  LSoftProf.Grit01 := 0.12;
  LSoftProf.GuitarFuzz01 := 0.00;
  LSoftProf.AttackSoftness01 := 0.81;
  LSoftProf.Pluckiness01 := 0.12;
  LSoftProf.SubBeatDrive01 := 0.63;
  LSoftProf.PulseSubdivision := 4;
  LSoftProf.HatSubdiv16th01 := 0.01;
  LSoftProf.DrumPresence01 := 0.33;
  LSoftProf.HarmonicPurity01 := 0.80;
  LSoftProf.HasBandTimbres := True;
  LSoftProf.LowBand.Valid := True;
  LSoftProf.LowBand.Centroid01 := 0.45; LSoftProf.LowBand.SustainRatio01 := 0.80; LSoftProf.LowBand.AttackSharp01 := 0.55;
  LSoftProf.MidBand.Valid := True;
  LSoftProf.MidBand.Centroid01 := 0.48; LSoftProf.MidBand.Spread01 := 0.48; LSoftProf.MidBand.Flatness01 := 0.45;
  LSoftProf.MidBand.OddHarmonic01 := 0.69; LSoftProf.MidBand.HighHarmRoll01 := 0.27;
  LSoftProf.MidBand.FormantF101 := 0.35; LSoftProf.MidBand.FormantF201 := 0.10;
  LSoftProf.MidBand.Inharmonicity01 := 0.44; LSoftProf.MidBand.AttackSharp01 := 0.61;
  LSoftProf.MidBand.SustainRatio01 := 0.73; LSoftProf.MidBand.ModDepth01 := 0.12; LSoftProf.MidBand.Grit01 := 0.18;
  LSoftProf.HighBand := LSoftProf.MidBand;
  LSoftProf.HighBand.SustainRatio01 := 0.52;
  LSoftProf.PercBand.Valid := True;
  LSoftProf.PercBand.Centroid01 := 0.65; LSoftProf.PercBand.AttackSharp01 := 0.58; LSoftProf.PercBand.SustainRatio01 := 0.50;

  LSoftCorp := LearnProductionCorpusFromGrid(LGrid, LSoftProf, 'synthetic-soft-pad');
  Check(LSoftCorp.Valid, 'step5: soft corpus valid');
  LSparseCount := 0;
  for B := 0 to High(LSoftCorp.DrumPatterns) do
    if (not LSoftCorp.DrumPatterns[B].KitUnknown) and (LSoftCorp.DrumPatterns[B].HitCount <= 2) then
      Inc(LSparseCount);
  Check(LSparseCount >= 1, 'step5: sparse breathing bar (HitCount <= 2) retained in DrumPatterns');
  Check((LSoftCorp.TexWeights[SL_TEX_ARP16_UP] = 0.0) and
        (LSoftCorp.TexWeights[SL_TEX_ARP16_UPDOWN] = 0.0),
    'step5: soft sustained pad is NOT misclassified as SL_TEX_ARP16_*');

  StudioProposeInstrumentsFromAcoustics(LSoftProf, '',
    LInst0, LInst1, LInst2, LLev0, LLev1, LLev2, LLev3, LLev4, LLev5, LReason);
  WriteLn('  [step5 soft-pad timbre proposal] Bass=', LInst0, ' Harm=', LInst1, ' Lead=', LInst2);
  Check((LInst1 <> 'synth-pluck') and (LInst2 <> 'synth-pluck'),
    'step5: soft sustained source does not pick synth-pluck for Harmony or Lead');

  { Dark, soft, drumless low-end profile (M4-E universal acoustic guard):
    must not assign a bright/resonant synth lead (e.g. acid-lead) to Bass. }
  LPluckProf := LSoftProf;
  LPluckProf.DrumPresence01 := 0.12;
  LPluckProf.SubWeight01 := 0.45;
  LPluckProf.Brightness01 := 0.16;
  LPluckProf.AttackSoftness01 := 0.77;
  LPluckProf.Pluckiness01 := 0.14;
  LPluckProf.LowBand.Centroid01 := 0.28;
  LPluckProf.LowBand.AttackSharp01 := 0.32;
  LPluckProf.LowBand.SustainRatio01 := 0.78;
  LPluckProf.LowBand.Grit01 := 0.10;
  StudioProposeInstrumentsFromAcoustics(LPluckProf, '',
    LInst0, LInst1, LInst2, LLev0, LLev1, LLev2, LLev3, LLev4, LLev5, LReason);
  WriteLn('  [m4-e dark-soft drumless proposal] Bass=', LInst0, ' Harm=', LInst1, ' Lead=', LInst2);
  Check(LInst0 <> 'acid-lead',
    'm4-e: dark soft drumless low end does not pick acid-lead for Bass');

  { Contrasting crisp plucky 16th-note profile still selects ARP16 cleanly }
  LPluckProf := LSoftProf;
  LPluckProf.AttackSoftness01 := 0.25;
  LPluckProf.Pluckiness01 := 0.72;
  LPluckProf.Brightness01 := 0.65;
  LPluckProf.HatSubdiv16th01 := 0.55;
  LPluckCorp := LearnProductionCorpusFromGrid(LGrid, LPluckProf, 'synthetic-crisp-arp');
  Check((LPluckCorp.TexWeights[SL_TEX_ARP16_UP] + LPluckCorp.TexWeights[SL_TEX_ARP16_UPDOWN]) > 0.0,
    'step5: crisp plucky 16th-subdiv profile still classifies SL_TEX_ARP16_*');
end;

procedure TestMultiSourceWeightedOverlapAndUnresolvedReplay;
var
  LSamplesA, LSamplesB: TAudioSamples;
  LClipA, LClipB: TAudioClip;
  LGridA, LGridB: TProposedMusicalGrid;
  LProfA, LProfB: TAcousticProfile;
  LCorpA, LCorpB: TLearnedProductionCorpus;
  LMotA, LMotB: TLearnedMotifBank;
  LStageA, LStageB, LMerged, LDecoded, LReplayed: TSourceActivityStage;
  LJsonObj, LPlObj, LWin0, LWin1, LSrc0, LSrc1: TJSONObject;
  LTmpWav, LActualClipSha: String;
  LFS: TFileStream;
  I: Integer;
  LHasSrcA, LHasSrcB, LFoundUnres: Boolean;
begin
  WriteLn('Running Test 7: Multi-source overlapping frames, weighted merge, JSON roundtrip, and unresolved window honesty...');
  { Source A: 4.8s active bass tone, overlapping frames 0..230400, weight 3.0 }
  LSamplesA := MakeSamples(4.8);
  AddToneRange(LSamplesA, 0.0, 4.75, 82.41, 0.30, 0.02);
  LClipA := TAudioClip.Create(CSampleRate, 2, LSamplesA);
  { Source B: 4.8s complete silence, IDENTICAL overlapping frames 0..230400, weight 1.0 }
  LSamplesB := MakeSamples(4.8);
  LClipB := TAudioClip.Create(CSampleRate, 2, LSamplesB);
  try
    RunRealProposalPipeline(LClipA, 'source-alpha.wav', LGridA, LProfA, LCorpA, LMotA);
    RunRealProposalPipeline(LClipB, 'source-beta.wav', LGridB, LProfB, LCorpB, LMotB);
    LStageA := AnalyzeProposalGridActivity(LGridA, saoSyntheticFixture, True, True);
    LStageB := AnalyzeProposalGridActivity(LGridB, saoSyntheticFixture, True, True);
    LStageA.Weight := 3.0;
    if Length(LStageA.Windows) > 0 then LStageA.Windows[0].Weight := 3.0;
    LStageB.Weight := 1.0;
    if Length(LStageB.Windows) > 0 then LStageB.Windows[0].Weight := 1.0;

    LMerged := MergeProposalActivityStages([LStageA, LStageB], saoSyntheticFixture);
    Check(LMerged.Available, 'multi-source merge available');
    Check(Length(LMerged.Windows) = 2, 'multi-source merge retains both distinct source windows');
    Check((LMerged.Windows[0].SourceId = 'source-alpha.wav') and (LMerged.Windows[1].SourceId = 'source-beta.wav') and
          (Abs(LMerged.Windows[0].Weight - 3.0) < 0.01) and (Abs(LMerged.Windows[1].Weight - 1.0) < 0.01),
      'multi-source merge preserves per-window source_id and weight despite overlapping frames');
    Check(LMerged.Roles[sarBass].ActiveRatio01 > 0.55,
      Format('multi-source weighted bass ratio reflects 3:1 weight (%.2f > 0.55)', [LMerged.Roles[sarBass].ActiveRatio01]));

    LHasSrcA := False; LHasSrcB := False;
    for I := 0 to High(LMerged.Timeline) do
    begin
      if LMerged.Timeline[I].SourceId = 'source-alpha.wav' then LHasSrcA := True;
      if LMerged.Timeline[I].SourceId = 'source-beta.wav' then LHasSrcB := True;
    end;
    Check(LHasSrcA and LHasSrcB, 'multi-source timeline retains source_id on every overlapping cell');

    { JSON round-trip preserves Windows[], Weight, and per-cell SourceId }
    LJsonObj := EncodeSourceActivityStageJSON(LMerged);
    try
      LDecoded := DecodeSourceActivityStageJSON(LJsonObj);
      Check(LDecoded.Available and (Length(LDecoded.Windows) = 2) and
            (LDecoded.Windows[0].SourceId = 'source-alpha.wav') and
            (LDecoded.Windows[1].SourceId = 'source-beta.wav') and
            (Length(LDecoded.Timeline) = Length(LMerged.Timeline)),
        'Encode/DecodeSourceActivityStageJSON round-trips multi-source windows and timeline');
    finally
      LJsonObj.Free;
    end;

    { Unresolved window honesty: ReplayProposalFromProviderWindows must NEVER read Source A WAV for Source B window }
    LTmpWav := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_sa_alpha_' + IntToStr(Random(999999)) + '.wav';
    SaveWavePcm16(LTmpWav, LClipA);
    try
      LPlObj := TJSONObject.Create;
      try
        LSrc0 := TJSONObject.Create(['source_sha256', 'aaaa', 'original_name', ExtractFileName(LTmpWav), 'influence', 2.0]);
        LSrc1 := TJSONObject.Create(['source_sha256', 'bbbb', 'original_name', 'missing-source-b.wav', 'influence', 1.0]);
        LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0, LSrc1]));
        LWin0 := TJSONObject.Create([
          'source_index', 0, 'original_start_frame', Int64(0), 'original_end_frame', Int64(LClipA.FrameCount),
          'tempo_microseconds', CTempoUs100]);
        LWin1 := TJSONObject.Create([
          'source_index', 1, 'original_start_frame', Int64(0), 'original_end_frame', Int64(LClipA.FrameCount),
          'tempo_microseconds', CTempoUs100]);
        LPlObj.Add('provider_windows', TJSONArray.Create([LWin0, LWin1]));
        LReplayed := ReplayProposalFromProviderWindows(LPlObj, LTmpWav, True);
        LFoundUnres := False;
        for I := 0 to High(LReplayed.MissingFields) do
          if Pos('provider_windows[1].unresolved_source:', LReplayed.MissingFields[I]) = 1 then
            LFoundUnres := True;
        Check(LReplayed.Available and (Length(LReplayed.Windows) = 1) and LFoundUnres,
          'ReplayProposalFromProviderWindows replays matched window 0 and marks unmatched window 1 unresolved_source');
      finally
        LPlObj.Free;
      end;

      { NS-3 Follow-Up: Real cw-learn schema (nested source_metadata.title / parent_metadata.title,
        playlist_item parent_frame_count, clip-local vs parent-absolute offsets, strict 64-hex SHA-256
        mismatch rejection, and per-cell timeline weight round-trip). }
      LPlObj := TJSONObject.Create;
      try
        LSrc0 := TJSONObject.Create([
          'source_sha256', '1111111111111111111111111111111111111111111111111111111111111111',
          'audio', TJSONObject.Create([
            'sha256', '1111111111111111111111111111111111111111111111111111111111111111',
            'frames', Int64(LClipA.FrameCount)]),
          'source_metadata', TJSONObject.Create(['title', 'chillwave / ' + ExtractFileName(LTmpWav)]),
          'parent_metadata', TJSONObject.Create(['title', 'chillwave / ' + ExtractFileName(LTmpWav)]),
          'influence', 2.0]);
        LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
        LWin0 := TJSONObject.Create([
          'source_index', 0, 'weight', 0.25,
          'start_frame', Int64(0), 'end_frame', Int64(LClipA.FrameCount),
          'original_start_frame', Int64(0), 'original_end_frame', Int64(LClipA.FrameCount),
          'tempo_microseconds', CTempoUs100]);
        LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
        LReplayed := ReplayProposalFromProviderWindows(LPlObj, LTmpWav, True);
        LFoundUnres := False;
        for I := 0 to High(LReplayed.MissingFields) do
          if Pos('source_wav_hash_mismatch', LReplayed.MissingFields[I]) > 0 then
            LFoundUnres := True;
        Check((not LReplayed.Available) and LFoundUnres,
          'ReplayProposalFromProviderWindows rejects wrong-content filename collision when 64-hex SHA-256 mismatches');
      finally
        LPlObj.Free;
      end;

      { Exact clip WAV replay with nested parent_metadata + non-zero original_start_frame (clip-local read!) }
      LFS := TFileStream.Create(LTmpWav, fmOpenRead or fmShareDenyNone);
      try
        LActualClipSha := LowerCase(Sha256Stream(LFS, LFS.Size));
      finally
        LFS.Free;
      end;
      LPlObj := TJSONObject.Create;
      try
        LSrc0 := TJSONObject.Create([
          'source_sha256', LActualClipSha,
          'source_metadata', TJSONObject.Create(['title', 'chillwave / ' + ExtractFileName(LTmpWav)]),
          'parent_metadata', TJSONObject.Create(['title', 'chillwave / other_parent.wav']),
          'playlist_item', TJSONObject.Create([
            'parent_id', 'par-1',
            'parent_frame_count', Int64(LClipA.FrameCount * 4)]),
          'audio', TJSONObject.Create([
            'sha256', LActualClipSha,
            'frames', Int64(LClipA.FrameCount)]),
          'influence', 1.0]);
        LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
        LWin0 := TJSONObject.Create([
          'source_index', 0, 'weight', 0.25,
          'start_frame', Int64(0), 'end_frame', Int64(LClipA.FrameCount),
          'original_start_frame', Int64(LClipA.FrameCount * 2),
          'original_end_frame', Int64(LClipA.FrameCount * 3),
          'tempo_microseconds', CTempoUs100]);
        LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
        LReplayed := ReplayProposalFromProviderWindows(LPlObj, LTmpWav, True);
        Check(LReplayed.Available and (Length(LReplayed.Timeline) > 0) and
              (LReplayed.StartFrame = Int64(LClipA.FrameCount * 2)) and
              (Abs(LReplayed.Timeline[0].Weight - 0.25) < 0.001),
          'ReplayProposalFromProviderWindows replays cached clip WAV via clip-local offsets while preserving parent SourceOffset and cell weight=0.25');
      finally
        LPlObj.Free;
      end;

      { Verify weighted cell timeline propagation & JSON round-trip with non-uniform weights (0.25 vs 0.75) }
      LStageA.Weight := 0.25;
      for I := 0 to High(LStageA.Timeline) do LStageA.Timeline[I].Weight := 0.25;
      if Length(LStageA.Windows) > 0 then LStageA.Windows[0].Weight := 0.25;
      LStageB.Weight := 0.75;
      for I := 0 to High(LStageB.Timeline) do LStageB.Timeline[I].Weight := 0.75;
      if Length(LStageB.Windows) > 0 then LStageB.Windows[0].Weight := 0.75;
      LMerged := MergeProposalActivityStages([LStageA, LStageB], saoSyntheticFixture);
      LJsonObj := EncodeSourceActivityStageJSON(LMerged);
      try
        LDecoded := DecodeSourceActivityStageJSON(LJsonObj);
        Check((Length(LDecoded.Timeline) = Length(LStageA.Timeline) + Length(LStageB.Timeline)) and
              (Abs(LDecoded.Timeline[0].Weight - 0.25) < 0.001) and
              (Abs(LDecoded.Timeline[High(LDecoded.Timeline)].Weight - 0.75) < 0.001),
          'Weighted multi-window timeline preserves exact per-cell weights (0.25 vs 0.75) across merge and JSON round-trip');
      finally
        LJsonObj.Free;
      end;
    finally
      if FileExists(LTmpWav) then DeleteFile(LTmpWav);
    end;
  finally
    LClipB.Free;
    LClipA.Free;
  end;
end;

procedure AddClapHit(var ASamples: TAudioSamples; const ATimeSec, AAmp: Double; var ASeed: Cardinal);
var
  LFrames, LStart, LLen, I, F: Integer;
  LT, LEnv, LNoise, LBody, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Round(ATimeSec * CSampleRate);
  LLen := Round(0.11 * CSampleRate);
  for I := 0 to LLen - 1 do
  begin
    F := LStart + I;
    if (F < 0) or (F >= LFrames) then Continue;
    LT := ToFloat64(I) / ToFloat64(CSampleRate);
    ASeed := Cardinal(QWord(ASeed) * 1664525 + 1013904223);
    LNoise := (ToFloat64(ASeed and $FFFF) / 32768.0) - 1.0;
    { Broadband snare/clap transient: 200..1800 Hz body + white noise air crack }
    LBody := 0.50 * Sin(2.0 * Pi * 420.0 * LT) + 0.50 * Sin(2.0 * Pi * 1150.0 * LT);
    LEnv := Exp(-LT * 26.0);
    if (LT >= 0.008) and (LT < 0.022) then
      LEnv := LEnv + 0.40 * Exp(-(LT - 0.008) * 85.0);
    LVal := AAmp * (0.45 * LBody + 0.55 * LNoise) * LEnv;
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure AddPluckedNote(var ASamples: TAudioSamples; const ATimeSec, ADurSec, AFreqHz, AAmp: Double);
var
  LFrames, LStart, LLen, I, F: Integer;
  LT, LEnv, LPick, LVal: Double;
begin
  LFrames := Length(ASamples) div 2;
  LStart := Round(ATimeSec * CSampleRate);
  LLen := Round(ADurSec * CSampleRate);
  for I := 0 to LLen - 1 do
  begin
    F := LStart + I;
    if (F < 0) or (F >= LFrames) then Continue;
    LT := ToFloat64(I) / ToFloat64(CSampleRate);
    LEnv := Exp(-LT * 4.5);
    if I < 96 then LEnv := LEnv * (ToFloat64(I) / 96.0);
    LPick := Exp(-LT * 38.0);
    LVal := AAmp * (
      0.55 * LEnv * Sin(2.0 * Pi * AFreqHz * LT) +
      0.30 * LEnv * Sin(2.0 * Pi * AFreqHz * 2.0 * LT) +
      0.18 * (0.5 * LEnv + 0.5 * LPick) * Sin(2.0 * Pi * AFreqHz * 3.0 * LT) +
      0.10 * LPick * Sin(2.0 * Pi * AFreqHz * 4.0 * LT) +
      0.06 * LPick * Sin(2.0 * Pi * AFreqHz * 5.0 * LT));
    ASamples[F * 2] := ASamples[F * 2] + LVal;
    ASamples[F * 2 + 1] := ASamples[F * 2 + 1] + LVal;
  end;
end;

procedure TestPhase3CoincidentClapChordRestAndBassTrough;
const
  CStreamSr = 8000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus, LDecoded: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage, LCorpStage, LJournalStage: TSourceActivityStage;
  LJson, LBadJson: TJSONObject;
  LPatArr: TJSONArray;
  LPatObj: TJSONObject;
  LSeed: Cardinal;
  B, S, C, P, LCoincHits, LMaskPats, LRestStep, LActiveStep: Integer;
  LT, LCellSec: Double;
  LPlan: TProductionBarPlan;
  LRejectedAct, LRejectedUnk: Boolean;
  LPattern: TPitchPattern;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LSettings: array[0..6] of TBusSettings;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCol: TSAChunkCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
begin
  WriteLn('Running Test 8: Phase 3 M-A/M-B/M-D coincident kick+clap, ChordRestMask round-trip/WFC stream, and bass troughs...');
  LSeed := 90210;
  LCellSec := 0.30; { 100 BPM 8th-note cell }
  LSamples := MakeSamples(9.6); { 4 bars = 32 cells }

  for B := 0 to 3 do
    for S := 0 to 7 do
    begin
      LT := (B * 8 + S) * LCellSec;
      { 4-on-the-floor kick on steps 0, 2, 4, 6 }
      if S in [0, 2, 4, 6] then
        AddKickHit(LSamples, LT, 0.42);
      { Coincident broadband clap directly ON TOP of kick on beats 2 & 4 (steps 2, 6) }
      if S in [2, 6] then
        AddClapHit(LSamples, LT, 0.34, LSeed);
      { Crisp offbeat hats on steps 1, 3, 5, 7 }
      if S in [1, 3, 5, 7] then
        AddHatHit(LSamples, LT, 0.22, LSeed);
      { Syncopated harmony stabs ONLY on steps 0 and 4 (leaving clean harmony rests on 1,2,3,5,6,7) }
      if (S = 0) or (S = 4) then
      begin
        AddToneRange(LSamples, LT + 0.005, LT + 0.22, 261.63, 0.14, 0.015);
        AddToneRange(LSamples, LT + 0.005, LT + 0.22, 329.63, 0.13, 0.015);
        AddToneRange(LSamples, LT + 0.005, LT + 0.22, 392.00, 0.12, 0.015);
      end;
      { Bass stabs on steps 0 & 4 of bars 0, 1, 3; clean bass dropout bar on bar 2 }
      if (B <> 2) and ((S = 0) or (S = 4)) then
        AddToneRange(LSamples, LT + 0.005, LT + 0.24, 65.41, 0.28, 0.015);
    end;

  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  try
    RunRealProposalPipeline(LClip, 'synthetic-phase3-coincident-clap', LGrid, LProf, LCorpus, LMotifs);
  finally
    LClip.Free;
  end;

  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, True, True);
  LCorpStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoSyntheticFixture);
  CheckAccountingInvariant(LPropStage, 'phase3-test8-proposal');
  CheckAccountingInvariant(LCorpStage, 'phase3-test8-corpus');

  { M-B: Coincident kick + clap/snare recovery }
  LCoincHits := 0;
  for C := 0 to High(LGrid.Drums) do
    if (LGrid.Drums[C][0] > 0) and (LGrid.Drums[C][1] > 0) then
      Inc(LCoincHits);
  WriteLn(Format('  [Test8] prop kick=%d snare=%d coinc=%d harmRest=%.1f%% bass(atk=%d hold=%d rest=%d weak=%d) | corp snare=%d harmRest=%.1f%% unk=%d',
    [LPropStage.Roles[sarKick].AttackCells, LPropStage.Roles[sarSnare].AttackCells, LCoincHits,
     LPropStage.Roles[sarHarmony].RestRatio01 * 100.0,
     LPropStage.Roles[sarBass].AttackCells, LPropStage.Roles[sarBass].HoldCells,
     LPropStage.Roles[sarBass].RestCells, LPropStage.Roles[sarBass].WeakUncertainCells,
     LCorpStage.Roles[sarSnare].AttackCells, LCorpStage.Roles[sarHarmony].RestRatio01 * 100.0,
     LCorpStage.Roles[sarHarmony].UnknownMissingCells]));
  Check(LPropStage.Roles[sarKick].AttackCells >= 12,
    'phase3 M-B: 4-on-the-floor kick detected (>= 12 hits)');
  Check(LPropStage.Roles[sarSnare].AttackCells >= 4,
    'phase3 M-B: coincident backbeat clap recovered as snare (>= 4 hits)');
  Check(LCoincHits >= 4,
    'phase3 M-B: coincident snare attacks occur on kick-active cells (>= 4 cells)');
  Check(LCorpStage.Roles[sarSnare].AttackCells >= 2,
    'phase3 M-B: coincident snare survives into pooled_corpus');

  { M-A: ChordRestMask mined in pooled_corpus, counted as measured RestCells (not UnknownMissingCells) }
  LMaskPats := 0;
  LRestStep := -1;
  LActiveStep := -1;
  P := -1;
  for C := 0 to High(LCorpus.DrumPatterns) do
  begin
    if LCorpus.DrumPatterns[C].ChordRestMask <> 0 then
    begin
      Inc(LMaskPats);
      if P < 0 then P := C;
      for S := 0 to 7 do
      begin
        if (LRestStep < 0) and ((LCorpus.DrumPatterns[C].ChordRestMask and (1 shl S)) <> 0) then
          LRestStep := S;
        if (LActiveStep < 0) and (LCorpus.DrumPatterns[C].ChordSteps[S] <> 0) then
          LActiveStep := S;
      end;
    end;
  end;
  Check(LPropStage.Roles[sarHarmony].RestRatio01 >= 0.25,
    'phase3 M-A: proposal detects syncopated harmony rests (>= 25%)');
  Check((LMaskPats >= 1) and (LRestStep >= 0) and (LActiveStep >= 0),
    'phase3 M-A: pooled_corpus populates non-zero ChordRestMask alongside active ChordSteps');
  Check((LCorpStage.Roles[sarHarmony].RestRatio01 >= 0.20) and
        (LCorpStage.Roles[sarHarmony].UnknownMissingCells = 0),
    'phase3 M-A: pooled_corpus accounts ChordRestMask as measured RestCells, zero UnknownMissingCells');

  { M-A: JSON codec round-trip + strict contradictory chord_rest_mask rejection }
  LJson := EncodeLearnedProductionCorpus(LCorpus);
  try
    LDecoded := DecodeLearnedProductionCorpus(LJson);
    Check(Length(LDecoded.DrumPatterns) = Length(LCorpus.DrumPatterns),
      'phase3 M-A JSON: round-trip preserves DrumPatterns length');
    Check(LDecoded.DrumPatterns[P].ChordRestMask = LCorpus.DrumPatterns[P].ChordRestMask,
      'phase3 M-A JSON: round-trip preserves exact ChordRestMask');

    { Mutate chord_rest_mask to collide with active ChordSteps[LActiveStep] -> must raise EAudio }
    LBadJson := TJSONObject(LJson.Clone);
    try
      LPatArr := LBadJson.Arrays['drum_patterns'];
      LPatObj := LPatArr.Objects[P];
      LPatObj.Integers['chord_rest_mask'] := LCorpus.DrumPatterns[P].ChordRestMask or (1 shl LActiveStep);
      LRejectedAct := False;
      try
        DecodeLearnedProductionCorpus(LBadJson);
      except
        on E: EAudio do LRejectedAct := True;
      end;
      Check(LRejectedAct, 'phase3 M-A JSON: contradictory chord_rest_mask overlapping active chord_steps rejected');
    finally
      LBadJson.Free;
    end;

    { Mutate chord_rest_mask to collide with unknown_steps -> must raise EAudio }
    LBadJson := TJSONObject(LJson.Clone);
    try
      LPatArr := LBadJson.Arrays['drum_patterns'];
      LPatObj := LPatArr.Objects[P];
      LPatObj.Integers['unknown_steps'] := (1 shl LRestStep);
      LRejectedUnk := False;
      try
        DecodeLearnedProductionCorpus(LBadJson);
      except
        on E: EAudio do LRejectedUnk := True;
      end;
      Check(LRejectedUnk, 'phase3 M-A JSON: contradictory chord_rest_mask overlapping unknown_steps rejected');
    finally
      LBadJson.Free;
    end;
  finally
    LJson.Free;
  end;

  { M-A: SelectedChordStep returns 255 for ChordRestMask and real WFC stream preserves harmony rests }
  LPlan := Default(TProductionBarPlan);
  LPlan.GroovePatternIndex := P;
  Check(SelectedChordStep(LPlan, LCorpus, LRestStep) = 255,
    'phase3 M-A lattice: SelectedChordStep returns 255 on measured ChordRestMask step');
  Check((SelectedChordStep(LPlan, LCorpus, LActiveStep) > 0) and
        (SelectedChordStep(LPlan, LCorpus, LActiveStep) < 255),
    'phase3 M-A lattice: SelectedChordStep returns active/hold token on active step');

  SetLength(LPattern, 16);
  for C := 0 to 15 do
  begin
    LPattern[C] := Default(TPitchPatternCell);
    LPattern[C].Kind := pskPitch;
    LPattern[C].Note := 48 + (((C div 4) * 2) mod 12);
    LPattern[C].Velocity := 88;
    LPattern[C].Attack := (C mod 4) = 0;
  end;
  LStarter := TInstrumentalStarter.Create(0, False, LPattern);
  for C := 0 to 5 do
  begin
    LSettings[C].Gain := 0.72;
    LSettings[C].SmoothingSeconds := 0.005;
  end;
  LSettings[6].Gain := 0.90;
  LSettings[6].SmoothingSeconds := 0.005;
  LGraph := TBusGraph.Create(CStreamSr, LSettings);
  LCol := TSAChunkCollector.Create;
  LStream := nil;
  try
    for C := 0 to 5 do
      LGraph.AddSend(C, 6, stPostFader, 1.0, 0.005);
    LOpts := DefaultInstrumentalStreamOptions(CStreamSr * 6);
    LOpts.TempoMicroseconds := 250000; { 6s = 48 cells = 6 bars }
    LOpts.TailFrames := CStreamSr div 2;
    LOpts.Seed := 2026;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LProf;
    LOpts.LearnedProduction := LCorpus;
    LOpts.LearnedMotifs := LMotifs;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CStreamSr),
      LGraph, LOpts, LStarter.ContextModel, nil);
    LStream.SetPerformedDecisionSink(LCol.Sink);
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;
    LJournalStage := AnalyzeDecisionChunksActivity(LCol.Chunks, saskPerformedJournal, CStreamSr,
      saoSyntheticFixture, False);
    CheckAccountingInvariant(LJournalStage, 'phase3-test8-journal');
    WriteLn(Format('  [Test8] performed journal harmony rest=%.1f%% (rest=%d/%d)',
      [LJournalStage.Roles[sarHarmony].RestRatio01 * 100.0,
       LJournalStage.Roles[sarHarmony].RestCells, LJournalStage.Roles[sarHarmony].TotalCells]));
    Check(LJournalStage.Roles[sarHarmony].RestRatio01 >= 0.15,
      'phase3 M-A end-to-end: performed WFC stream preserves measured harmony rests (>= 15%)');
  finally
    LStream.Free;
    LCol.Free;
    LGraph.Free;
    LStarter.Free;
  end;

  { M-D: Bass stab rests preserved across empty troughs }
  Check(LPropStage.Roles[sarBass].RestCells >= 2,
    'phase3 M-D: proposal preserves bass rests across empty stab troughs (>= 2 cells)');
end;

procedure TestPhase3DrumlessPluckedGuitarControl;
const
  CTempoUs83 = 722892; { 83 BPM -> 0.3614s per 8th cell }
  CNotes: array[0..7] of Double = (146.83, 220.00, 293.66, 329.63, 261.63, 220.00, 174.61, 220.00);
var
  LSamples: TAudioSamples;
  LClip, LHarm, LPerc: TAudioClip;
  LMeasured: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LPropStage, LCorpStage: TSourceActivityStage;
  B, S: Integer;
  LT, LCellSec: Double;
begin
  WriteLn('Running Test 9: Phase 3 M-C drumless solo plucked guitar (no phantom kicks/snares, periodic lead)...');
  LCellSec := (CTempoUs83 / 1000000.0) * 0.5;
  LSamples := MakeSamples(32.0 * LCellSec + 0.5);
  for B := 0 to 3 do
    for S := 0 to 7 do
    begin
      LT := (B * 8 + S) * LCellSec;
      AddPluckedNote(LSamples, LT, LCellSec * 0.92, CNotes[S], 0.28);
    end;

  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  LHarm := nil;
  LPerc := nil;
  try
    LMeasured := MeasureMusicalObservationsWithClips(LClip, LHarm, LPerc);
    LProf := MeasureAcousticProfileSeparated(LClip, LHarm, LPerc, CTempoUs83);
    LGrid := ProposeMusicalGrid(LMeasured, LClip.SampleRate, LClip.FrameCount, CTempoUs83, 0);
    LGrid.SourceId := 'synthetic-phase3-drumless-guitar';
    LGrid.SourceOffset := 0;
    MeasureBackingPerformance(LClip, LGrid);
    LCorpus := LearnProductionCorpusFromGrid(LGrid, LProf, LGrid.SourceId);
    LMotifs := LearnMotifBankFromGrid(LGrid, LProf, LGrid.SourceId);
  finally
    LPerc.Free;
    LHarm.Free;
    LClip.Free;
  end;

  LPropStage := AnalyzeProposalGridActivity(LGrid, saoSyntheticFixture, True, True);
  LCorpStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoSyntheticFixture);
  CheckAccountingInvariant(LPropStage, 'phase3-test9-proposal');
  CheckAccountingInvariant(LCorpStage, 'phase3-test9-corpus');

  WriteLn(Format('  [Test9] prop kick=%d snare=%d hat=%d leadEmit=%.1f%% leadPer=%d leadMov=%d leadSpec=%d | corp kick=%d snare=%d',
    [LPropStage.Roles[sarKick].AttackCells, LPropStage.Roles[sarSnare].AttackCells,
     LPropStage.Roles[sarHat].AttackCells,
     LPropStage.Roles[sarLead].EmittedActiveRatio01 * 100.0,
     LPropStage.Roles[sarLead].PeriodicPitchCells,
     LPropStage.Roles[sarLead].MovingEstimatePitchCells,
     LPropStage.Roles[sarLead].SpectralPitchCells,
     LCorpStage.Roles[sarKick].AttackCells, LCorpStage.Roles[sarSnare].AttackCells]));
  Check(LPropStage.Roles[sarKick].AttackCells <= 1,
    'phase3 M-C: drumless plucked guitar triggers <= 1 phantom kick in proposal');
  Check(LPropStage.Roles[sarSnare].AttackCells = 0,
    'phase3 M-C: drumless plucked guitar triggers 0 phantom snares in proposal');
  Check((LCorpStage.Roles[sarKick].AttackCells = 0) and (LCorpStage.Roles[sarSnare].AttackCells = 0),
    'phase3 M-C: pooled_corpus records 0 phantom drum hits on drumless guitar');
  Check(LPropStage.Roles[sarLead].EmittedActiveRatio01 >= 0.45,
    'phase3 M-C: drumless solo guitar is detected as active lead (>= 45%)');
  Check((LPropStage.Roles[sarLead].PeriodicPitchCells + LPropStage.Roles[sarLead].MovingEstimatePitchCells) >
        LPropStage.Roles[sarLead].SpectralPitchCells,
    'phase3 M-C: moving-gesture solo guitar records periodic+moving_estimate > spectral-only');
  Check(LPropStage.Roles[sarLead].MovingEstimatePitchCells > 0,
    'third-review: moving-estimate pitch origin is retained separately from strict mppPeriodic');
end;

procedure TestThirdReviewCacheUpgradeAndCryptoSourceReplay;
var
  LRoot, LCatDir, LLibDir, LWavPath, LCacheWarm, LCacheCold: String;
  LParentSamples: TAudioSamples;
  LParentClip: TAudioClip;
  LFS, LSliceOut: TFileStream;
  LReader: TWaveFrameReader;
  LSink: TStreamAudioSink;
  LZeroClipPath, LOffClipPath, LZeroClipSha, LOffClipSha: String;
  LOffStart, LOffEnd, LClipLen: Int64;
  LPlObj, LSrc0, LWin0, LDisc, LEntry, LClipObj, LItemObj, LPlJson: TJSONObject;
  LRecWarm, LRecCold, LRecWarm2: TJSONObject;
  LCorpWarm, LCorpCold, LCorpWarm2: TMusicalCorpus;
  LReplayed: TSourceActivityStage;
  LBound, LDecoded: TBoundMusicalProposal;
  LPropBytes: TAudioBytes;
  LOldKey, LOldPmpPath, LClipFileSha: String;
  LFoundHashMismatch, LFoundLinked: Boolean;
  LLearnDir, LStyleDir: String;
  LLearnRes, LStyleRes: TJSONObject;
  LReport: TSourceActivityReport;
  LCorpSil: TLearnedProductionCorpus;
  LMotEmpty: TLearnedMotifBank;
  LStageDelib, LStageUnk, LStageLog, LStagePerf, LStageStem, LStageDec, LSharedPerfStage: TSourceActivityStage;
  LRep4: TSourceActivityReport;
  LStageJson: TJSONObject;
  LPerfSubChunks: TMusicDecisionChunks;
  LBarClockStarts: TSourceActivityInt64Array;
  I, LSubIdx: Integer;
  function HashFileHex(const APath: String): String;
  var S: TFileStream;
  begin
    S := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try Result := LowerCase(Sha256Stream(S, S.Size)); finally S.Free; end;
  end;
begin
  WriteLn('Running Test 10: Third-review cache versioning (v20/v19->v21/v20), cryptographic zero/offset clip verification & saved-style learn linking...');
  LRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'pythian-sa-t10-' + IntToStr(GetProcessID) + '-' + IntToStr(Random(999999));
  LCatDir := LRoot + PathDelim + 'cat';
  LLibDir := LRoot + PathDelim + 'lib';
  LCacheWarm := LRoot + PathDelim + 'cache-warm';
  LCacheCold := LRoot + PathDelim + 'cache-cold';
  LWavPath := LLibDir + PathDelim + 'collections' + PathDelim + 'rock' + PathDelim + 'parent_source.wav';
  LZeroClipPath := LRoot + PathDelim + 'clip_zero.wav';
  LOffClipPath := LRoot + PathDelim + 'clip_offset.wav';
  ForceDirectories(ExtractFileDir(LWavPath));
  ForceDirectories(LCatDir);
  ForceDirectories(LCacheWarm);
  ForceDirectories(LCacheCold);

  { 1. Build 10s parent recording with distinct musical activity across [0..5s] and [5..10s] }
  LParentSamples := MakeSamples(10.0);
  AddToneRange(LParentSamples, 0.0, 4.9, 110.0, 0.28, 0.02);
  AddToneRange(LParentSamples, 0.0, 4.9, 329.63, 0.20, 0.02);
  AddToneRange(LParentSamples, 5.0, 9.9, 146.83, 0.28, 0.02);
  AddToneRange(LParentSamples, 5.0, 9.9, 440.00, 0.20, 0.02);
  LParentClip := TAudioClip.Create(CSampleRate, 2, LParentSamples);
  try
    SaveWavePcm16(LWavPath, LParentClip);

    { Extract canonical zero-offset [0..4.8s) and non-zero-offset [2.4s..7.2s) clips via CopyRangeToWave }
    LClipLen := Int64(CSampleRate) * 24 div 5; { 230400 frames = 4.8s }
    LOffStart := Int64(CSampleRate) * 12 div 5; { 115200 frames = 2.4s }
    LOffEnd := LOffStart + LClipLen;
    LFS := TFileStream.Create(LWavPath, fmOpenRead or fmShareDenyNone);
    try
      LReader := TWaveFrameReader.Create(LFS);
      try
        LSliceOut := TFileStream.Create(LZeroClipPath, fmCreate);
        LSink := TStreamAudioSink.Create(LSliceOut);
        try LReader.CopyRangeToWave(LSink, 0, LClipLen); finally LSink.Free; LSliceOut.Free; end;
        LSliceOut := TFileStream.Create(LOffClipPath, fmCreate);
        LSink := TStreamAudioSink.Create(LSliceOut);
        try LReader.CopyRangeToWave(LSink, LOffStart, LOffEnd); finally LSink.Free; LSliceOut.Free; end;
      finally LReader.Free; end;
    finally LFS.Free; end;

    LZeroClipSha := HashFileHex(LZeroClipPath);
    LOffClipSha := HashFileHex(LOffClipPath);
    Check((Length(LZeroClipSha) = 64) and (Length(LOffClipSha) = 64) and (LZeroClipSha <> LOffClipSha),
      't10: zero-offset and offset clips have distinct canonical 64-hex digests');

    { 2. Backward-compatible DecodeMusicalProposal: legacy v19 decodes cleanly + v20 mppMovingEstimate round-trips }
    LBound := Default(TBoundMusicalProposal);
    LBound.SourceSha256 := LZeroClipSha;
    LBound.StartFrame := 0;
    LBound.Grid.Version := MusicalProposalVersion;
    LBound.Grid.Policy := 'periodic-spectral-arrangement-bands-v19';
    LBound.Grid.SampleRate := CSampleRate;
    LBound.Grid.SourceFrames := LClipLen;
    LBound.Grid.TempoMicroseconds := CTempoUs100;
    LBound.Grid.RoleNames := ['bass', 'chords', 'lead'];
    LBound.Grid.RoleOrigins := ['test-bass', 'test-chords', 'test-lead'];
    SetLength(LBound.Grid.Frames, 2);
    SetLength(LBound.Grid.Known, 2);
    SetLength(LBound.Grid.PitchOrigins, 2);
    SetLength(LBound.Grid.Drums, 2);
    for I := 0 to 1 do
    begin
      LBound.Grid.Known[I] := True;
      LBound.Grid.PitchOrigins[I] := mppSilence;
      SetLength(LBound.Grid.Frames[I], 3);
      LBound.Grid.Frames[I][0].Action := caRest;
      LBound.Grid.Frames[I][1].Action := caRest;
      LBound.Grid.Frames[I][2].Action := caRest;
    end;
    LPropBytes := EncodeMusicalProposal(LBound);
    LDecoded := DecodeMusicalProposal(LPropBytes);
    Check(LDecoded.Grid.Policy = 'periodic-spectral-arrangement-bands-v19',
      't10: legacy v19 saved proposal still decodes cleanly for historical replay');

    LBound.Grid.Policy := MusicalProposalPolicy;
    LBound.Grid.PitchOrigins[0] := mppMovingEstimate;
    LPropBytes := EncodeMusicalProposal(LBound);
    LDecoded := DecodeMusicalProposal(LPropBytes);
    Check((LDecoded.Grid.Policy = MusicalProposalPolicy) and (LDecoded.Grid.PitchOrigins[0] = mppMovingEstimate),
      't10: v20 proposal with mppMovingEstimate encodes and decodes cleanly');

    { 3. Warm cache upgrade: seed stale v20/v19 cache entry in LCacheWarm, verify 0 stale hits & bit-identical cold/warm }
    LDisc := DiscoverStudioLibrary(LCatDir, LLibDir);
    try
      LEntry := LDisc.Arrays['entries'].Objects[0];
      LClipObj := TJSONObject.Create([
        'start_frame', Int64(0), 'end_frame', LClipLen, 'included', True,
        'classifications', TJSONArray.Create(['test'])]);
      LItemObj := TJSONObject.Create([
        'kind', 'library',
        'id', LEntry.Strings['entry_id'],
        'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
        'discovery_revision', LDisc.Integers['revision'],
        'title', 'parent_source',
        'sample_rate', LEntry.Int64s['sample_rate'],
        'frame_count', LEntry.Int64s['frame_count'],
        'influence', 4,
        'extent', 'clips',
        'clips', TJSONArray.Create([LClipObj])]);
      LPlJson := TJSONObject.Create(['format', StudioPlaylistFormat, 'items', TJSONArray.Create([LItemObj])]);
      try
        { Seed stale old-key cache file (window-pulse-drum-groove-v20 | bands-v19 | v59-subbeat) }
        LClipFileSha := LZeroClipSha;
        LOldKey := StudioTextHash('window-pulse-drum-groove-v20|periodic-spectral-arrangement-bands-v19|' +
          AcousticProfilePolicy + '|v59-subbeat|' + LClipFileSha + '|0|' + IntToStr(LClipLen));
        LOldPmpPath := IncludeTrailingPathDelimiter(LCacheWarm) + LOldKey + '.pmp';
        LBound.Grid.Policy := 'periodic-spectral-arrangement-bands-v19';
        LBound.Grid.PitchOrigins[0] := mppSilence;
        LPropBytes := EncodeMusicalProposal(LBound);
        LFS := TFileStream.Create(LOldPmpPath, fmCreate);
        try LFS.WriteBuffer(LPropBytes[0], Length(LPropBytes)); finally LFS.Free; end;

        LRecWarm := nil; LRecCold := nil; LRecWarm2 := nil;
        LCorpWarm := LearnStudioPlaylist(LCatDir, LLibDir, LCacheWarm, 'job-warm-upg', LPlJson, LRecWarm);
        LCorpCold := LearnStudioPlaylist(LCatDir, LLibDir, LCacheCold, 'job-cold', LPlJson, LRecCold);
        LCorpWarm2 := LearnStudioPlaylist(LCatDir, LLibDir, LCacheCold, 'job-warm-2', LPlJson, LRecWarm2);
        try
          Check(FileExists(LOldPmpPath), 't10: stale v20/v19 cache entry is preserved untouched (never deleted)');
          Check((LRecWarm.Arrays['sources'].Count = 1) and
                (LRecWarm.Arrays['sources'].Objects[0].Get('cache_hits', -1) = 0) and
                (LRecWarm.Arrays['sources'].Objects[0].Get('measured_windows', 0) >= 1) and
                (LRecWarm.Get('analysis_policy', '') = StudioPlaylistAnalysisPolicy) and
                (LRecWarm.Get('proposal_policy', '') = MusicalProposalPolicy),
            't10: warm catalog with stale v20/v19 cache entry gets 0 stale hits and computes fresh v21/v20 proposal');
          Check(LCorpWarm.RevisionIdentity = LCorpCold.RevisionIdentity,
            't10: upgraded warm learn matches cold learn bit-identically');
          Check((LRecWarm2.Arrays['sources'].Count = 1) and
                (LRecWarm2.Arrays['sources'].Objects[0].Get('cache_hits', 0) >= 1) and
                (LRecWarm2.Arrays['sources'].Objects[0].Get('measured_windows', -1) = 0) and
                (LCorpWarm2.RevisionIdentity = LCorpCold.RevisionIdentity),
            't10: second warm learn hits fresh v21/v20 cache and matches cold learn bit-identically');
        finally
          LCorpWarm2.Free; LCorpCold.Free; LCorpWarm.Free;
          LRecWarm2.Free; LRecCold.Free; LRecWarm.Free;
        end;
      finally
        LPlJson.Free;
      end;
    finally
      LDisc.Free;
    end;

    { 4a. Zero-offset clip verified against the full parent WAV. }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LZeroClipSha,
        'playlist_item', TJSONObject.Create(['title', 'rock / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', Int64(0), 'end_frame', LClipLen]),
          'audio', TJSONObject.Create(['sha256', LZeroClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen,
        'original_start_frame', Int64(0), 'original_end_frame', LClipLen,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      Check(LReplayed.Available and (Length(LReplayed.MissingFields) = 0) and (LReplayed.CellCount > 0),
        't10: zero-offset clip cryptographically verified against full parent WAV (0 hash mismatches)');
    finally LPlObj.Free; end;

    { 4b. Non-zero-offset clip verified against full parent WAV (Chillwave real case!) }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LOffClipSha,
        'playlist_item', TJSONObject.Create(['title', 'chill / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', LOffStart, 'end_frame', LOffEnd]),
          'audio', TJSONObject.Create(['sha256', LOffClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen,
        'original_start_frame', LOffStart, 'original_end_frame', LOffEnd,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      Check(LReplayed.Available and (Length(LReplayed.MissingFields) = 0) and (LReplayed.StartFrame = LOffStart),
        't10: non-zero-offset clip cryptographically verified against full parent WAV');
    finally LPlObj.Free; end;

    { 4c. Forged all-'a' digest with differing clip-local vs parent offsets MUST BE REJECTED! }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', StringOfChar('a', 64),
        'playlist_item', TJSONObject.Create(['title', 'forged / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', LOffStart, 'end_frame', LOffEnd]),
          'audio', TJSONObject.Create(['sha256', StringOfChar('a', 64), 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen,
        'original_start_frame', LOffStart, 'original_end_frame', LOffEnd,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      LFoundHashMismatch := False;
      for I := 0 to High(LReplayed.MissingFields) do
        if Pos('source_wav_hash_mismatch', LReplayed.MissingFields[I]) > 0 then LFoundHashMismatch := True;
      Check((not LReplayed.Available) and LFoundHashMismatch,
        't10: forged all-a digest is rejected even when clip-local and parent offsets differ');
    finally LPlObj.Free; end;

    { 4d. Fourth-review NS-3: Valid zero-offset clip hash + shifted OUTSIDE-range original coordinates MUST BE REJECTED! }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LZeroClipSha,
        'playlist_item', TJSONObject.Create(['title', 'rock / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', Int64(0), 'end_frame', LClipLen]),
          'audio', TJSONObject.Create(['sha256', LZeroClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen div 2,
        'original_start_frame', LOffStart, 'original_end_frame', LOffStart + (LClipLen div 2),
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      LFoundHashMismatch := False;
      for I := 0 to High(LReplayed.MissingFields) do
        if Pos('source_range_mismatch', LReplayed.MissingFields[I]) > 0 then LFoundHashMismatch := True;
      Check((not LReplayed.Available) and LFoundHashMismatch,
        't10: verified clip bytes CANNOT authorize shifted outside-range original coordinates');
    finally LPlObj.Free; end;

    { 4e. Fourth-review NS-3: Valid clip hash + shifted IN-RANGE original coordinates MUST BE REJECTED! }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LZeroClipSha,
        'playlist_item', TJSONObject.Create(['title', 'rock / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', Int64(0), 'end_frame', LClipLen]),
          'audio', TJSONObject.Create(['sha256', LZeroClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen div 2,
        'original_start_frame', Int64(4800), 'original_end_frame', Int64(4800) + (LClipLen div 2),
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      LFoundHashMismatch := False;
      for I := 0 to High(LReplayed.MissingFields) do
        if Pos('source_range_mismatch', LReplayed.MissingFields[I]) > 0 then LFoundHashMismatch := True;
      Check((not LReplayed.Available) and LFoundHashMismatch,
        't10: verified clip bytes CANNOT authorize shifted in-range original coordinates');
    finally LPlObj.Free; end;

    { 4f. Fourth-review NS-3: Conflicting clip digests across receipt fields MUST BE REJECTED! }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LZeroClipSha,
        'playlist_item', TJSONObject.Create(['title', 'rock / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', Int64(0), 'end_frame', LClipLen]),
          'audio', TJSONObject.Create(['sha256', LOffClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen,
        'original_start_frame', Int64(0), 'original_end_frame', LClipLen,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      LFoundHashMismatch := False;
      for I := 0 to High(LReplayed.MissingFields) do
        if Pos('conflicting_source_hashes', LReplayed.MissingFields[I]) > 0 then LFoundHashMismatch := True;
      Check((not LReplayed.Available) and LFoundHashMismatch,
        't10: conflicting digests across source_sha256 and clip_receipt.audio.sha256 are rejected');
    finally LPlObj.Free; end;

    { 4g. Fourth-review NS-3: Cached clip WAV accepts matching recipe+local range and rejects shifted original range! }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create([
        'source_sha256', LOffClipSha,
        'clip_receipt', TJSONObject.Create([
          'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', LOffStart, 'end_frame', LOffEnd]),
          'audio', TJSONObject.Create(['sha256', LOffClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])]);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'start_frame', Int64(0), 'end_frame', LClipLen,
        'original_start_frame', LOffStart, 'original_end_frame', LOffEnd,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LOffClipPath, True);
      Check(LReplayed.Available and (Length(LReplayed.MissingFields) = 0) and (LReplayed.StartFrame = LOffStart),
        't10: cached clip WAV replays cleanly when recipe + local + original coordinates agree');
      LWin0.Int64s['original_start_frame'] := LOffStart + 2400;
      LWin0.Int64s['original_end_frame'] := LOffEnd + 2400;
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LOffClipPath, True);
      Check(not LReplayed.Available,
        't10: cached clip WAV rejects shifted original coordinates even when file hash matches');
    finally LPlObj.Free; end;

    { 4h. Fourth-review NS-3: Honest legacy replay with no digest/recipe still succeeds on valid bounds and fails honestly when out-of-bounds }
    LPlObj := TJSONObject.Create;
    try
      LSrc0 := TJSONObject.Create(['original_name', 'parent_source.wav']);
      LPlObj.Add('audio_sources', TJSONArray.Create([LSrc0]));
      LWin0 := TJSONObject.Create([
        'source_index', 0, 'weight', 1.0,
        'original_start_frame', Int64(0), 'original_end_frame', LClipLen,
        'tempo_microseconds', CTempoUs100]);
      LPlObj.Add('provider_windows', TJSONArray.Create([LWin0]));
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      Check(LReplayed.Available and (LReplayed.StartFrame = 0),
        't10: legacy window without digest/recipe replays honestly within valid WAV bounds');
      LWin0.Int64s['original_end_frame'] := Int64(LParentClip.FrameCount) + 48000;
      LReplayed := ReplayProposalFromProviderWindows(LPlObj, LWavPath, True);
      Check((not LReplayed.Available) and (Length(LReplayed.MissingFields) > 0),
        't10: legacy window outside WAV bounds fails honestly with missing_fields');
    finally LPlObj.Free; end;

    { 5. Saved-style job links original learn job's playlist_learning via style_source.source_job_id }
    LLearnDir := StudioJobDirectory(LCatDir, 't10-learn-job');
    LStyleDir := StudioJobDirectory(LCatDir, 't10-style-job');
    ForceDirectories(LLearnDir);
    ForceDirectories(LStyleDir);
    LLearnRes := TJSONObject.Create([
      'style_candidate', TJSONObject.Create(['corpus_revision', 'rev-t10-abc']),
      'playlist_learning', TJSONObject.Create([
        'audio_sources', TJSONArray.Create([
          TJSONObject.Create([
            'source_sha256', LZeroClipSha,
            'playlist_item', TJSONObject.Create(['title', 'rock / parent_source.wav', 'frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate]),
            'clip_receipt', TJSONObject.Create([
              'recipe', TJSONObject.Create(['parent_frame_count', Int64(LParentClip.FrameCount), 'sample_rate', CSampleRate, 'start_frame', Int64(0), 'end_frame', LClipLen]),
              'audio', TJSONObject.Create(['sha256', LZeroClipSha, 'sample_rate', CSampleRate, 'channels', 2, 'frames', LClipLen])])])]),
        'provider_windows', TJSONArray.Create([
          TJSONObject.Create([
            'source_index', 0, 'weight', 1.0,
            'start_frame', Int64(0), 'end_frame', LClipLen,
            'original_start_frame', Int64(0), 'original_end_frame', LClipLen,
            'tempo_microseconds', CTempoUs100])])])]);
    LStyleRes := TJSONObject.Create([
      'style_source', TJSONObject.Create(['source_job_id', 't10-learn-job', 'corpus_revision', 'rev-t10-abc']),
      'settings', TJSONObject.Create(['tempo_bpm', 100])]);
    try
      ReplaceStudioJSON(LLearnDir + PathDelim + 'result.json', LLearnRes);
      ReplaceStudioJSON(LStyleDir + PathDelim + 'result.json', LStyleRes);
      LReport := TraceStudioJobSourceActivity(LCatDir, 't10-style-job', LWavPath, False);
      LFoundLinked := False;
      for I := 0 to High(LReport.Stages) do
        if (LReport.Stages[I].Kind = saskProposal) and (LReport.Stages[I].Origin = saoRecomputedFromSource) and
           LReport.Stages[I].Available and (Pos('linked_learn_job_id=t10-learn-job', LReport.Stages[I].Details) > 0) then
          LFoundLinked := True;
      Check(LFoundLinked,
        't10: saved-style run links original learn job playlist_learning receipt for verified end-to-end replay');
    finally
      LStyleRes.Free;
      LLearnRes.Free;
    end;

    { 6. Four-way silence separation: deliberate silence vs unknown_missing vs performer suppression vs mixer mute }
    begin
      LCorpSil := DefaultLearnedProductionCorpus;
      LCorpSil.Valid := True;
      LCorpSil.SourceBarCount := 4;
      LCorpSil.AvgDrumHits := 0.0;
      SetLength(LCorpSil.DrumPatterns, 4);
      for I := 0 to 3 do
      begin
        LCorpSil.DrumPatterns[I] := Default(TLearnedDrumPattern);
        LCorpSil.DrumPatterns[I].KitUnknown := True;
        LCorpSil.DrumPatterns[I].HitCount := 0;
        LCorpSil.DrumPatterns[I].Weight := 1.0;
      end;
      LMotEmpty := DefaultLearnedMotifBank;
      { 6a: With measured low drum_presence (<0.20) -> deliberate_silence, 0 unknown_missing }
      LStageDelib := AnalyzeProductionCorpusActivity(LCorpSil, LMotEmpty, saoRecordedRuntime, True, 0.01);
      Check(LStageDelib.Roles[sarKick].DeliberateSilence and
            (LStageDelib.Roles[sarKick].RestCells = 32) and
            (LStageDelib.Roles[sarKick].UnknownMissingCells = 0),
        't10: measured drumless corpus separates deliberate_silence (rest=32, unk=0) from unknown_missing');
      { 6b: Without profile measurement -> genuinely unknown_missing, NOT deliberate_silence }
      LStageUnk := AnalyzeProductionCorpusActivity(LCorpSil, LMotEmpty, saoRecordedRuntime, False, -1.0);
      Check((not LStageUnk.Roles[sarKick].DeliberateSilence) and
            (LStageUnk.Roles[sarKick].UnknownMissingCells = 32) and
            (LStageUnk.Roles[sarKick].RestCells = 0),
        't10: unmeasured corpus keeps drum cells as unknown_missing (not fabricated deliberate_silence)');
      { 6c: Logical attacks suppressed before performed journal -> performer_suppressed_attacks + retention }
      LStageLog := EmptySourceActivityStage(saskLogicalJournal, saoRecordedRuntime);
      LStageLog.Available := True; LStageLog.CellCount := 32; LStageLog.BarCount := 4;
      LStageLog.Roles[sarKick].AttackCells := 5; LStageLog.Roles[sarKick].EmittedAttackCells := 5;
      LStageLog.Roles[sarKick].RestCells := 27;
      FinalizeRoleActivityCounts(LStageLog.Roles[sarKick], 450.0, 5, 0.0);
      LStageLog.Roles[sarLead].AttackCells := 12; LStageLog.Roles[sarLead].EmittedAttackCells := 12;
      LStageLog.Roles[sarLead].RestCells := 20;
      FinalizeRoleActivityCounts(LStageLog.Roles[sarLead], 1080.0, 12, 0.0);

      LStagePerf := EmptySourceActivityStage(saskPerformedJournal, saoRecordedRuntime);
      LStagePerf.Available := True; LStagePerf.CellCount := 32; LStagePerf.BarCount := 4;
      LStagePerf.Roles[sarKick].AttackCells := 0; LStagePerf.Roles[sarKick].RestCells := 32;
      FinalizeRoleActivityCounts(LStagePerf.Roles[sarKick], 0.0, 0, 0.0);
      LStagePerf.Roles[sarLead].AttackCells := 3; LStagePerf.Roles[sarLead].EmittedAttackCells := 3;
      LStagePerf.Roles[sarLead].RestCells := 29;
      FinalizeRoleActivityCounts(LStagePerf.Roles[sarLead], 270.0, 3, 0.0);

      LStageStem := EmptySourceActivityStage(saskRenderedStems, saoRecordedRuntime);
      LStageStem.Available := True; LStageStem.CellCount := 32; LStageStem.BarCount := 4;
      LStageStem.Roles[sarKick].RestCells := 32; LStageStem.Roles[sarKick].MeanRmsDb := -120.0;
      LStageStem.Roles[sarKick].MixerMuted := True; LStageStem.Roles[sarKick].MixerLevelPct := 0;
      FinalizeRoleActivityCounts(LStageStem.Roles[sarKick], 0.0, 0, 0.0);
      LStageStem.Roles[sarLead].AttackCells := 3; LStageStem.Roles[sarLead].EmittedAttackCells := 3;
      LStageStem.Roles[sarLead].RestCells := 29; LStageStem.Roles[sarLead].MeanRmsDb := -18.0;
      LStageStem.Roles[sarLead].MixerMuted := False; LStageStem.Roles[sarLead].MixerLevelPct := 100;
      FinalizeRoleActivityCounts(LStageStem.Roles[sarLead], 0.0, 0, 0.0);

      LRep4 := BuildSourceActivityReport('four-way-silence-test', [LStageLog, LStagePerf, LStageStem]);
      Check((LRep4.Stages[1].Roles[sarKick].PerformerSuppressedAttacks = 5) and
            (LRep4.Stages[1].Roles[sarKick].PerformerRetentionRatio01 < 0.001) and
            (LRep4.Divergences[sarKick].DivergenceKind = 'performer_suppressed_attacks') and
            (LRep4.Stages[1].Roles[sarLead].PerformerSuppressedAttacks = 9) and
            (Abs(LRep4.Stages[1].Roles[sarLead].PerformerRetentionRatio01 - 0.25) < 0.01) and
            (LRep4.Divergences[sarLead].DivergenceKind = 'performer_suppressed_attacks'),
        't10: performer suppression detects logical->performed drop (5->0 kick, 12->3 lead)');
      { 6d: Stem muted at mixer level 0 with active performed journal -> mixer_muted_silence }
      LStagePerf.Roles[sarSnare].AttackCells := 4; LStagePerf.Roles[sarSnare].EmittedAttackCells := 4;
      LStagePerf.Roles[sarSnare].RestCells := 28;
      FinalizeRoleActivityCounts(LStagePerf.Roles[sarSnare], 360.0, 4, 0.0);
      LStageStem.Roles[sarSnare].RestCells := 32; LStageStem.Roles[sarSnare].MeanRmsDb := -120.0;
      LStageStem.Roles[sarSnare].MixerMuted := True; LStageStem.Roles[sarSnare].MixerLevelPct := 0;
      FinalizeRoleActivityCounts(LStageStem.Roles[sarSnare], 0.0, 0, 0.0);
      LRep4 := BuildSourceActivityReport('mixer-mute-test', [LStagePerf, LStageStem]);
      Check((LRep4.Divergences[sarSnare].DivergenceKind = 'mixer_muted_silence') and
            LRep4.Stages[1].Roles[sarSnare].MixerMuted and
            (LRep4.Stages[1].Roles[sarSnare].MixerLevelPct = 0),
        't10: mixer level=0 silencing is classified separately as mixer_muted_silence');
      { 6e: JSON round-trip preserves all 4-way silence fields including SuppressionCause }
      LStageJson := EncodeSourceActivityStageJSON(LRep4.Stages[1]);
      try
        LStageDec := DecodeSourceActivityStageJSON(LStageJson);
        Check(LStageDec.Roles[sarSnare].MixerMuted and (LStageDec.Roles[sarSnare].MixerLevelPct = 0) and
              (LStageDec.Roles[sarSnare].SuppressionCause = 'mixer_muting') and
              LStageDec.Roles[sarKick].DeliberateSilence,
          't10: 4-way silence/suppression/mute fields & suppression_cause survive JSON round-trip');
      finally
        LStageJson.Free;
      end;

      { 6f: Fifth-review shared frame-range bar clock keeps performed sub-cell journal
        on the exact logical bar count (e.g. 18 bars, NOT inflated to 24 bars!) }
      begin
        SetLength(LPerfSubChunks, 1);
        LPerfSubChunks[0] := Default(TMusicDecisionChunk);
        LPerfSubChunks[0].Version := MusicDecisionVersion;
        LPerfSubChunks[0].FirstCell := 0;
        LPerfSubChunks[0].StartFrame := 0;
        SetLength(LPerfSubChunks[0].Previous, 6);
        SetLength(LPerfSubChunks[0].Cells, 192);
        for LSubIdx := 0 to 191 do
        begin
          LPerfSubChunks[0].Cells[LSubIdx].FrameCount := 10800; { 192 * 10800 = 18 bars * 115200 }
          SetLength(LPerfSubChunks[0].Cells[LSubIdx].Parts, 6);
          if (LSubIdx mod 16) = 0 then
          begin
            LPerfSubChunks[0].Cells[LSubIdx].Parts[4].Action := caAttack;
            SetLength(LPerfSubChunks[0].Cells[LSubIdx].Parts[4].Tones, 1);
            LPerfSubChunks[0].Cells[LSubIdx].Parts[4].Tones[0].Pitch := 38;
            LPerfSubChunks[0].Cells[LSubIdx].Parts[4].Tones[0].Velocity := 100;
          end;
        end;
        SetLength(LBarClockStarts, 19);
        for LSubIdx := 0 to 18 do
          LBarClockStarts[LSubIdx] := Int64(LSubIdx) * 115200;
        LSharedPerfStage := AnalyzeDecisionChunksActivity(LPerfSubChunks, saskPerformedJournal,
          CSampleRate, saoSyntheticFixture, True, -1, -1, 18, 115200.0, LBarClockStarts);
        Check((LSharedPerfStage.BarCount = 18) and (LSharedPerfStage.CellCount = 192) and
              (Length(LSharedPerfStage.Timeline) = 192) and
              (LSharedPerfStage.Timeline[191].BarIndex = 17),
          Format('t10: shared frame-range bar clock maps 192 performed sub-cells onto exact 18 bars (got bars=%d, lastBar=%d)',
            [LSharedPerfStage.BarCount, LSharedPerfStage.Timeline[191].BarIndex]));
      end;
    end;
  finally
    LParentClip.Free;
  end;
end;

procedure TestSixthReviewOnsetCorrespondence;
var
  LLogChunks, LPerfChunks: TMusicDecisionChunks;
  LStageLog, LStagePerf, LStageDec: TSourceActivityStage;
  LRep: TSourceActivityReport;
  LJson: TJSONObject;
  I: Integer;
  LStepFrames: Int64;
begin
  WriteLn('Running Test 11 (Finding 8): Exact Onset Correspondence (Matched/Moved/Suppressed/Added & Replacement Detection)...');
  { 48 kHz, 0.30 s per 8th-note step = 14400 frames; 16 cells = 4.8 s.
    Logical Snare attacks at:
      cell 2 (0.60 s = 28800)  -> performed at cell 2 (0.60 s)       => MATCHED (<= 50 ms)
      cell 6 (1.80 s = 86400)  -> performed at cell 7 (2.10 s, +300ms)=> MOVED (50 ms..750 ms)
      cell 10 (3.00 s = 144000)-> omitted (rest)                     => SUPPRESSED
    Plus an extra performed Snare attack at:
      cell 14 (4.20 s = 201600)-> not in logical                     => ADDED
    Notice total counts are EQUAL (3 planned vs 3 performed -> naive count ratio = 100%!),
    yet exact onset correspondence exposes: match=1, moved=1, suppressed=1, added=1, exact_ret=33.3%! }
  LStepFrames := 14400;
  SetLength(LLogChunks, 1);
  LLogChunks[0] := Default(TMusicDecisionChunk);
  LLogChunks[0].Version := MusicDecisionVersion;
  LLogChunks[0].FirstCell := 0;
  LLogChunks[0].StartFrame := 0;
  SetLength(LLogChunks[0].Cells, 16);
  SetLength(LPerfChunks, 1);
  LPerfChunks[0] := Default(TMusicDecisionChunk);
  LPerfChunks[0].Version := MusicDecisionVersion;
  LPerfChunks[0].FirstCell := 0;
  LPerfChunks[0].StartFrame := 0;
  SetLength(LPerfChunks[0].Cells, 16);
  for I := 0 to 15 do
  begin
    LLogChunks[0].Cells[I].FrameCount := LStepFrames;
    SetLength(LLogChunks[0].Cells[I].Parts, 6);
    LPerfChunks[0].Cells[I].FrameCount := LStepFrames;
    SetLength(LPerfChunks[0].Cells[I].Parts, 6);
    if (I = 2) or (I = 6) or (I = 10) then
    begin
      LLogChunks[0].Cells[I].Parts[4].Action := caAttack;
      SetLength(LLogChunks[0].Cells[I].Parts[4].Tones, 1);
      LLogChunks[0].Cells[I].Parts[4].Tones[0].Pitch := 38;
      LLogChunks[0].Cells[I].Parts[4].Tones[0].Velocity := 100;
    end;
    if (I = 2) or (I = 7) or (I = 14) then
    begin
      LPerfChunks[0].Cells[I].Parts[4].Action := caAttack;
      SetLength(LPerfChunks[0].Cells[I].Parts[4].Tones, 1);
      LPerfChunks[0].Cells[I].Parts[4].Tones[0].Pitch := 38;
      LPerfChunks[0].Cells[I].Parts[4].Tones[0].Velocity := 100;
    end;
  end;

  LStageLog := AnalyzeDecisionChunksActivity(LLogChunks, saskLogicalJournal, CSampleRate, saoSyntheticFixture, False);
  LStagePerf := AnalyzeDecisionChunksActivity(LPerfChunks, saskPerformedJournal, CSampleRate, saoSyntheticFixture, False);
  LRep := BuildSourceActivityReport('finding8-onset-correspondence', [LStageLog, LStagePerf]);

  Check(LRep.Stages[1].Roles[sarSnare].HasOnsetCorrespondence,
    't11: exact onset correspondence flag set when decision journals contain attack frames');
  Check((LRep.Stages[1].Roles[sarSnare].MatchedOnsetsExactOr50ms = 1) and
        (LRep.Stages[1].Roles[sarSnare].MovedOnsetHits = 1) and
        (LRep.Stages[1].Roles[sarSnare].SuppressedPlannedHits = 1) and
        (LRep.Stages[1].Roles[sarSnare].AddedPerformedHits = 1),
    Format('t11: exact onset correspondence separates match=1 moved=1 supp=1 add=1 despite equal 3==3 totals (got %d/%d/%d/%d)',
      [LRep.Stages[1].Roles[sarSnare].MatchedOnsetsExactOr50ms,
       LRep.Stages[1].Roles[sarSnare].MovedOnsetHits,
       LRep.Stages[1].Roles[sarSnare].SuppressedPlannedHits,
       LRep.Stages[1].Roles[sarSnare].AddedPerformedHits]));
  Check(Abs(LRep.Stages[1].Roles[sarSnare].PlannedOnsetRetention01 - (1.0 / 3.0)) < 0.01,
    Format('t11: exact planned_onset_retention=0.333 distinct from naive 1.0 count ratio (got %.3f)',
      [LRep.Stages[1].Roles[sarSnare].PlannedOnsetRetention01]));

  LJson := EncodeSourceActivityStageJSON(LRep.Stages[1]);
  try
    LStageDec := DecodeSourceActivityStageJSON(LJson);
    Check(LStageDec.Roles[sarSnare].HasOnsetCorrespondence and
          (LStageDec.Roles[sarSnare].MatchedOnsetsExactOr50ms = 1) and
          (LStageDec.Roles[sarSnare].MovedOnsetHits = 1) and
          (LStageDec.Roles[sarSnare].SuppressedPlannedHits = 1) and
          (LStageDec.Roles[sarSnare].AddedPerformedHits = 1) and
          (Abs(LStageDec.Roles[sarSnare].PlannedOnsetRetention01 - (1.0 / 3.0)) < 0.01),
      't11: exact onset correspondence fields survive JSON encode/decode round-trip');
  finally
    LJson.Free;
  end;
end;

procedure TestPhaseDTernaryEvidenceOffsetsAndFormTendencies;
var
  LClip, LHarm, LPerc: TAudioClip;
  LSamples: TAudioSamples;
  LObs: TMusicalObservations;
  LProf: TAcousticProfile;
  LGrid: TProposedMusicalGrid;
  LCorp, LDec, LLegacyDec: TLearnedProductionCorpus;
  LJson, LLegJson: TJSONObject;
  LRReq: TRhythmBarRequest;
  LRSol: TRhythmBarSolution;
  N, I, S, B, LStepFrames, LBeatPos, LOffF, LClapHits, LBareKickSnare, LAmbigHits, LRestHits: Integer;
  LSeed: Cardinal;
  LT, LKickEnv, LHatEnv, LClapEnv, LNoise, LPrevNoise, LPad, LBass: Double;
begin
  WriteLn('Running Test 12 (Phase D2-D7): Offset coincident kick+clap decay physics, ternary evidence, form tendencies & JSON/WFC...');
  { 4 bars at 100 BPM (48 kHz, 14400 frames/step = 300ms, 32 steps = 9.6 s).
    - Continuous mid-band pad (330/495/660 Hz) flattens Band 1 P90/Flr (< 2.1).
    - Pulsing 8th-note bass on every step.
    - 4-on-the-floor kick + razor-thin closed hi-hat (12 ms decay) on steps 0, 2, 4, 6
      shifted by +70 ms local timing offset (3360 frames).
    - Gated broadband clap (110 ms tail) layered ON TOP OF kick at steps 2 and 6! }
  LStepFrames := 14400;
  N := 32 * LStepFrames;
  SetLength(LSamples, N * 2);
  LSeed := 918273645;
  LPrevNoise := 0.0;
  for I := 0 to N - 1 do
  begin
    LT := I / CSampleRate;
    if I < 3360 then
    begin
      LBeatPos := -1;
      S := -1;
    end
    else
    begin
      LBeatPos := (I - 3360) mod (LStepFrames * 2);
      S := ((I - 3360) div LStepFrames) mod 8;
    end;
    LSeed := Cardinal((QWord(LSeed) * 1664525 + 1013904223) and $FFFFFFFF);
    LNoise := ((Integer(LSeed shr 16) and $FFFF) / 32768.0) - 1.0;

    { Continuous mid-band synth bed + 8th bass }
    LPad := 0.14 * Sin(2 * Pi * 330 * LT) + 0.12 * Sin(2 * Pi * 495 * LT) + 0.10 * Sin(2 * Pi * 660 * LT);
    LBass := 0.16 * Sin(2 * Pi * 65.4 * LT) * Exp(-((I mod LStepFrames) / (0.18 * CSampleRate)));

    LKickEnv := 0.0;
    LHatEnv := 0.0;
    LClapEnv := 0.0;
    if LBeatPos >= 0 then
    begin
      LOffF := LBeatPos;
      { 4-on-the-floor kick on steps 0, 2, 4, 6 }
      if LOffF < 4800 then
        LKickEnv := 0.45 * Exp(-LOffF / 1200.0) * Sin(2 * Pi * (52.0 + 90.0 * Exp(-LOffF / 600.0)) * (LOffF / CSampleRate));
      { Short crisp high-passed closed hi-hat (12 ms decay, >3 kHz metallic hiss) on every kick beat }
      if LOffF < 2400 then
        LHatEnv := 0.24 * Exp(-LOffF / 580.0) * (LNoise - LPrevNoise);
      { Gated broadband clap (115 ms decay) ONLY on steps 2 & 6 }
      if (S in [2, 6]) and (LOffF < 7200) then
        LClapEnv := 0.30 * Exp(-LOffF / 4200.0) * LNoise;
    end;
    LPrevNoise := LNoise;
    LSamples[2 * I] := Max(-0.95, Min(0.95, LPad + LBass + LKickEnv + LHatEnv + LClapEnv));
    LSamples[2 * I + 1] := LSamples[2 * I];
  end;

  LClip := TAudioClip.Create(CSampleRate, 2, LSamples);
  LHarm := nil; LPerc := nil;
  try
    LObs := MeasureMusicalObservationsWithClips(LClip, LHarm, LPerc);
    LProf := MeasureAcousticProfileSeparated(LClip, LHarm, LPerc, CTempoUs100);
    LGrid := ProposeMusicalGrid(LObs, CSampleRate, LClip.FrameCount, CTempoUs100, 0);
    LGrid.SourceId := 't12-phase-d-coincident';
    LCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 't12-phase-d');

    Check((Length(LGrid.DrumEvidence) = Length(LGrid.Frames)) and
          (Length(LGrid.DrumConfidence01) = Length(LGrid.Frames)) and
          (Length(LGrid.DrumOffsetsMs) = Length(LGrid.Frames)),
      't12: ProposeMusicalGrid populates DrumEvidence, DrumConfidence01, and DrumOffsetsMs arrays');

    LClapHits := 0;
    LBareKickSnare := 0;
    for B := 0 to High(LCorp.DrumPatterns) do
      if not LCorp.DrumPatterns[B].KitUnknown then
      begin
        for S := 0 to 7 do
          if LCorp.DrumPatterns[B].Steps[1, S] > 0 then
          begin
            if S in [2, 6] then Inc(LClapHits)
            else if S in [0, 4] then Inc(LBareKickSnare);
          end;
      end;
    Check((LClapHits >= 2) and (LBareKickSnare = 0),
      Format('t12: bimodal post-onset decay recovers backbeat claps (%d) with 0 false hits on kick+hat beats (%d)',
        [LClapHits, LBareKickSnare]));
    Check(LCorp.FormTendencies.Valid and (LCorp.FormTendencies.ObservedBars >= 3),
      Format('t12: FormTendencies populated (bars=%d, cadence=%.2f, bassHold=%.2f, offMs=%.1f)',
        [LCorp.FormTendencies.ObservedBars, LCorp.FormTendencies.ContrastCadenceBars,
         LCorp.FormTendencies.BassHoldRatio01, LCorp.FormTendencies.BassKitOffsetMs]));

    { JSON round-trip preserves StepEvidence, StepConfidence, StepOffsetMs and FormTendencies;
      stripping those optional fields decodes cleanly as a legacy corpus. }
    if Length(LCorp.DrumPatterns) > 0 then
    begin
      LCorp.DrumPatterns[0].StepEvidence[1, 5] := Byte(Ord(dseAmbiguousCandidate));
      LCorp.DrumPatterns[0].StepConfidence[1, 5] := 48;
      LCorp.DrumPatterns[0].StepOffsetMs[1, 5] := 72;
    end;
    LJson := EncodeLearnedProductionCorpus(LCorp);
    try
      LDec := DecodeLearnedProductionCorpus(LJson);
      Check((Length(LDec.DrumPatterns) = Length(LCorp.DrumPatterns)) and
            (LDec.DrumPatterns[0].StepEvidence[1, 5] = Byte(Ord(dseAmbiguousCandidate))) and
            (LDec.DrumPatterns[0].StepConfidence[1, 5] = 48) and
            (LDec.DrumPatterns[0].StepOffsetMs[1, 5] = 72) and
            LDec.FormTendencies.Valid and
            (LDec.FormTendencies.ObservedBars = LCorp.FormTendencies.ObservedBars),
        't12: StepEvidence, StepConfidence, StepOffsetMs, and form_tendencies_v1 survive JSON round-trip');

      LLegJson := TJSONObject(LJson.Clone);
      try
        LLegJson.Delete('form_tendencies_v1');
        if (LLegJson.Find('drum_patterns') is TJSONArray) and (LLegJson.Arrays['drum_patterns'].Count > 0) then
        begin
          LLegJson.Arrays['drum_patterns'].Objects[0].Delete('step_evidence');
          LLegJson.Arrays['drum_patterns'].Objects[0].Delete('step_confidence');
          LLegJson.Arrays['drum_patterns'].Objects[0].Delete('step_offset_ms');
        end;
        LLegacyDec := DecodeLearnedProductionCorpus(LLegJson);
        Check(LLegacyDec.Valid and (not LLegacyDec.FormTendencies.Valid) and
              (LLegacyDec.DrumPatterns[0].StepEvidence[1, 5] = 0),
          't12: legacy corpus JSON without Phase D fields decodes cleanly with zero defaults');
      finally
        LLegJson.Free;
      end;
    finally
      LJson.Free;
    end;

    { Verify dseAmbiguousCandidate influences SolveWfcRhythmBar while respecting SilentSteps }
    LRReq := DefaultRhythmBarRequest;
    LRReq.HasLearnedGroove := True;
    LRReq.Learned.Valid := True;
    LRReq.Learned.HasLearnedGroove := True;
    LRReq.Learned.DrumBarDensity[1] := 1.0;
    LRReq.Learned.DrumStepProb[0, 0] := 0.85;
    LRReq.Learned.DrumStepProb[1, 2] := 0.70;
    LRReq.Learned.DrumStepProb[1, 6] := 0.70;
    SetLength(LRReq.Learned.DrumPatterns, 1);
    LRReq.Learned.DrumPatterns[0] := Default(TLearnedDrumPattern);
    LRReq.Learned.DrumPatterns[0].Steps[0, 0] := 110;
    LRReq.Learned.DrumPatterns[0].Steps[1, 2] := 105;
    LRReq.Learned.DrumPatterns[0].StepEvidence[1, 2] := Byte(Ord(dseConfirmedAttack));
    LRReq.Learned.DrumPatterns[0].StepEvidence[1, 6] := Byte(Ord(dseAmbiguousCandidate));
    LRReq.Learned.DrumPatterns[0].StepConfidence[1, 6] := 55;
    LRReq.BarPlan.Arc := pakPulse;
    LRReq.BarPlan.Feel := pfkSteady;
    LRReq.BarPlan.DrumPhrase := dprPocketA;
    LRReq.BarPlan.DrumDensityPercent := 100;
    LRReq.BarPlan.GroovePattern := pgkCore0;
    LRReq.BarPlan.GroovePatternIndex := 0;
    LRReq.Learned.DrumBarDensity[1] := 2.0;

    LAmbigHits := 0; LRestHits := 0;
    for I := 1 to 16 do
    begin
      LRReq.Seed := Cardinal(I);
      LRSol := SolveWfcRhythmBar(LRReq);
      if LRSol.Solved and (LRSol.Snare[6] <> rstRest) then Inc(LAmbigHits);
    end;
    LRReq.Learned.DrumPatterns[0].SilentSteps := (1 shl 6);
    for I := 1 to 8 do
    begin
      LRReq.Seed := Cardinal(I);
      LRSol := SolveWfcRhythmBar(LRReq);
      if LRSol.Solved and (LRSol.Snare[6] = rstRest) then Inc(LRestHits);
    end;
    Check((LAmbigHits >= 4) and (LRestHits = 8),
      Format('t12: ambiguous snare candidate reaches WFC (%d/16) while SilentSteps stays strictly silent (%d/8)',
        [LAmbigHits, LRestHits]));
  finally
    LPerc.Free;
    LHarm.Free;
    LClip.Free;
  end;
end;

begin
  try
    TestSilentControl;
    TestSparseSustainedControl;
    TestPulseOnlyControl;
    TestUpperChordPadNoPhantomLeadControl;
    TestDenseWithRestDropControl;
    TestBassRestAfterUnknownGap;
    TestMissingFieldHonestyAndDivergenceDetector;
    TestCorpusSparseBarTextureAndSoftTimbre;
    TestMultiSourceWeightedOverlapAndUnresolvedReplay;
    TestPhase3CoincidentClapChordRestAndBassTrough;
    TestPhase3DrumlessPluckedGuitarControl;
    TestThirdReviewCacheUpgradeAndCryptoSourceReplay;
    TestSixthReviewOnsetCorrespondence;
    TestPhaseDTernaryEvidenceOffsetsAndFormTendencies;
  except
    on E: Exception do
    begin
      Inc(GFailed);
      WriteLn('UNHANDLED EXCEPTION [', E.ClassName, ']: ', E.Message);
    end;
  end;

  WriteLn;
  WriteLn('Source-activity tests completed: ', GPassed, ' passed, ', GFailed, ' failed.');
  if GFailed > 0 then
    Halt(1);
end.
