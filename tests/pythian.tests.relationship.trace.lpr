(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.relationship.trace;

{$mode delphi}
{$H+}

{ Checked Win64 FPC 3.2.2 regression suite for Stage R1:
  Zero-diff musical relationship opportunity tracing across WFC passes,
  performed decision journals, and dry Lead vs Mix WAV audits. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.music.proposal,
  pythian.music.directions,
  pythian.music.decisions,
  pythian.music.relationships,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook,
  pythian.wfc.evolution,
  pythian.wfc.relationship.trace,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.studio.jobs,
  pythian.tools.studio.schema,
  pythian.tools.studio.decisions,
  pythian.tools.studio.style.json,
  pythian.tools.studio.relationship.trace;

const
  CSr = 8000;
  CSourceHex = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

type
  TLiveTraceCollector = class
  private
    FReport: TRelationshipTraceReport;
    FPasses: TRelationshipStringArray;
  public
    constructor Create(const ASubjectId: String);
    procedure OnPass(const APassName: String; const AChapterIndex: Integer;
      const AFirstBar: Int64; const AProd: TProductionPlan;
      const APhrase: TPhrasePlan; const AMotifs: TLearnedMotifBank;
      const ATotalCells: Int64; const ATempoMicroseconds: Integer);
    property Report: TRelationshipTraceReport read FReport;
    property Passes: TRelationshipStringArray read FPasses;
  end;

  TChunkCollector = class
  private
    FChunks: TMusicDecisionChunks;
  public
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Chunks: TMusicDecisionChunks read FChunks;
  end;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

constructor TLiveTraceCollector.Create(const ASubjectId: String);
begin
  inherited Create;
  FReport := EmptyRelationshipTraceReport(ASubjectId);
  FPasses := nil;
end;

procedure TLiveTraceCollector.OnPass(const APassName: String;
  const AChapterIndex: Integer; const AFirstBar: Int64;
  const AProd: TProductionPlan; const APhrase: TPhrasePlan;
  const AMotifs: TLearnedMotifBank; const ATotalCells: Int64;
  const ATempoMicroseconds: Integer);
begin
  AddRelationshipString(FPasses, APassName);
  TraceLiveChapterReplyOpportunities(APassName, AChapterIndex, AFirstBar,
    AProd, APhrase, AMotifs, ATotalCells, ATempoMicroseconds, FReport);
end;

procedure TChunkCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  N: Integer;
begin
  N := Length(FChunks);
  SetLength(FChunks, N + 1);
  FChunks[N] := CopyMusicDecisionChunk(AChunk);
end;

function MakeMixGraph: TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  I: Integer;
begin
  for I := 0 to 5 do
  begin
    LSettings[I].Gain := 0.72;
    LSettings[I].SmoothingSeconds := 0.005;
  end;
  LSettings[6].Gain := 0.90;
  LSettings[6].SmoothingSeconds := 0.005;
  Result := TBusGraph.Create(CSr, LSettings);
end;

function MakeLinkedMotifBank: TLearnedMotifBank;
var
  M: TLearnedMotifItem;
  I: Integer;
begin
  Result := Default(TLearnedMotifBank);
  SetLength(Result.Motifs, 1);
  M := Default(TLearnedMotifItem);
  M.Weight := 10.0;
  M.ActiveSteps := 6;
  M.RestSteps := 10;
  M.DistinctPitches := 3;
  for I := 0 to 15 do
  begin
    M.Action[I] := lmsRest;
    M.RelSemitone[I] := 0;
    M.Accent[I] := 0;
    M.SubCount[I] := 1;
    M.SubOffsetQ[I] := 0;
  end;
  { Exposed 3-step call at steps 4..6 and linked answer at steps 12..14 }
  for I := 4 to 6 do
  begin
    M.Action[I] := lmsAttack;
    M.RelSemitone[I] := (I - 4) * 2;
    M.Accent[I] := 180;
  end;
  for I := 12 to 14 do
  begin
    M.Action[I] := lmsAttack;
    M.RelSemitone[I] := (I - 12) * 2;
    M.Accent[I] := 180;
  end;
  M.ExampleCount := 1;
  M.Examples[0] := Default(TMotifExample);
  M.Examples[0].SourceId := CSourceHex;
  M.Examples[0].SampleRate := 44100;
  M.Examples[0].FirstFrame := 100000;
  M.Examples[0].EndFrame := 350000;
  M.Examples[0].ReplyLowPercent := 30;
  M.Examples[0].ReplyLink.First := 4;
  M.Examples[0].ReplyLink.Second := 12;
  M.Examples[0].ReplyLink.Span := 3;
  M.Examples[0].ReplyLink.LagFrames := 125000;
  M.Examples[0].ReplyLink.Similarity1000 := 820;
  M.Examples[0].Lead.Known := [4, 5, 6, 12, 13, 14];
  M.Examples[0].Lead.BackingBreaks := [4, 5, 6, 12, 13, 14];
  M.Examples[0].Lead.Pitch[4] := 69;
  M.Examples[0].Lead.Pitch[5] := 65;
  M.Examples[0].Lead.Pitch[6] := 64;
  M.Examples[0].Lead.Pitch[12] := 69;
  M.Examples[0].Lead.Pitch[13] := 65;
  M.Examples[0].Lead.Pitch[14] := 64;
  Result.Motifs[0] := M;
  Result.Valid := True;
  Result.SourcePhraseCount := 4;
end;

function MakeSimpleProdPlan(const ABar0Arc, ABar1Arc: TProductionArcKind;
  const ABar1Pinned: Boolean): TProductionPlan;
begin
  Result := Default(TProductionPlan);
  Result.Enabled := True;
  Result.Solved := True;
  Result.BarCount := 2;
  SetLength(Result.Bars, 2);
  Result.Bars[0] := Default(TProductionBarPlan);
  Result.Bars[0].BarIndex := 0;
  Result.Bars[0].Arc := ABar0Arc;
  Result.Bars[1] := Default(TProductionBarPlan);
  Result.Bars[1].BarIndex := 1;
  Result.Bars[1].Arc := ABar1Arc;
  Result.Bars[1].Pinned := ABar1Pinned;
end;

function MakeSimplePhrasePlan(const ADensity: TPhraseContourDensity;
  const ABreathPct: Integer; const AReply: TMotifReply): TPhrasePlan;
begin
  Result := Default(TPhrasePlan);
  Result.Enabled := True;
  Result.Solved := True;
  Result.PhraseCount := 1;
  SetLength(Result.Phrases, 1);
  Result.Phrases[0] := Default(TPhraseCellPlan);
  Result.Phrases[0].PhraseIndex := 0;
  Result.Phrases[0].StartBar := 0;
  Result.Phrases[0].EndBar := 1;
  Result.Phrases[0].Role := prLearnedMotif;
  Result.Phrases[0].Density := ADensity;
  Result.Phrases[0].BreathPct := ABreathPct;
  Result.Phrases[0].MotifSlot := 0;
  Result.Phrases[0].Reply := AReply;
end;

procedure TestEligibilityAndOutcomeTaxonomy;
var
  LBank, LUnsupBank: TLearnedMotifBank;
  LEligFull, LEligDrop, LEligBudget: TMotifReplyEligibility;
  LRepSolved: TMotifReply;
  LProdOpen, LProdDropFree, LProdDropPin: TProductionPlan;
  LPhr: TPhrasePlan;
  LReport: TRelationshipTraceReport;
  LJson: TJSONObject;
  LText: String;
begin
  WriteLn('=== Test 1: QueryMotifReplyEligibility & Outcome Taxonomy ===');
  LBank := MakeLinkedMotifBank;

  LEligFull := QueryMotifReplyEligibility(LBank.Motifs[0], [0..15], [], 16);
  Check(LEligFull.ExampleCount = 1, 'Full eligibility sees 1 example');
  Check(LEligFull.Examples[0].HasRawLink, 'Full eligibility detects valid raw link');
  Check(LEligFull.Examples[0].CanLink and LEligFull.Examples[0].CanLinkUnconstrained,
    'Full eligibility allows linking under full allowed mask');
  Check(not LEligFull.Examples[0].BlockedByAllowed and not LEligFull.Examples[0].BlockedByBudget,
    'Full eligibility has no block flags');

  LEligDrop := QueryMotifReplyEligibility(LBank.Motifs[0], [0..7], [], 16);
  Check(not LEligDrop.Examples[0].CanLink, 'Bar 1 drop mask blocks CanLink');
  Check(LEligDrop.Examples[0].CanLinkUnconstrained, 'Unconstrained source eligibility remains True under bar 1 drop');
  Check(LEligDrop.Examples[0].BlockedByAllowed and not LEligDrop.Examples[0].BlockedByBudget,
    'Bar 1 drop classified as BlockedByAllowed');

  { Parity with SolveMotifReply }
  LRepSolved := SolveMotifReply(LBank.Motifs[0], [0..7], rmExplore, 2026);
  Check(LRepSolved.Offered = LEligDrop.Offered, 'SolveMotifReply.Offered matches QueryMotifReplyEligibility.Offered');
  Check(not LRepSolved.LinkOffered, 'SolveMotifReply does not offer link under bar 1 drop');

  { Budget block when late steps exceed activity max }
  LEligBudget := QueryMotifReplyEligibility(LBank.Motifs[0], [0..15], [12..15], 4);
  Check(not LEligBudget.Examples[0].CanLink and LEligBudget.Examples[0].CanLinkUnconstrained,
    'Tight sparse budget blocks CanLink while source remains unconstrained-linkable');
  Check(LEligBudget.Examples[0].BlockedByBudget, 'Tight sparse budget classified as BlockedByBudget');

  { Outcome 1: rokArrangementConflict (unlocked arc_drop) }
  LProdDropFree := MakeSimpleProdPlan(pakPulse, pakDrop, False);
  LRepSolved := Default(TMotifReply);
  LRepSolved.SourceIndex := 0;
  LPhr := MakeSimplePhrasePlan(pcdSparseSing, 25, LRepSolved);
  LReport := EmptyRelationshipTraceReport('drop-free');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdDropFree, LPhr, LBank, 16, 500000, LReport);
  Check(Length(LReport.Entries) = 1, 'Unlocked drop yields 1 trace entry');
  Check(LReport.Entries[0].Outcome = rokArrangementConflict, 'Unlocked bar-1 arc_drop classified as rokArrangementConflict');
  Check(Pos('unlocked', LReport.Entries[0].EarlierDecisionThatCouldChange) > 0,
    'Unlocked arc_drop hints reconsiderable earlier decision');
  Check(Length(LReport.Entries[0].StillLegalBeforeExclusion) = 3,
    'Unlocked arc_drop records still_legal_before=[linked, independent, through]');

  { Outcome 2: rokArrangementConflict (operator-pinned arc_drop) }
  LProdDropPin := MakeSimpleProdPlan(pakPulse, pakDrop, True);
  LReport := EmptyRelationshipTraceReport('drop-pin');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdDropPin, LPhr, LBank, 16, 500000, LReport);
  Check(LReport.Entries[0].Outcome = rokArrangementConflict, 'Pinned arc_drop classified as rokArrangementConflict');
  Check(Pos('operator_pinned', LReport.Entries[0].EarlierDecisionThatCouldChange) > 0,
    'Pinned arc_drop explicitly notes operator_pinned');

  { Outcome 3: rokPlayedLinked }
  LProdOpen := MakeSimpleProdPlan(pakLift, pakLift, False);
  LRepSolved := Default(TMotifReply);
  LRepSolved.SourceIndex := 0;
  LRepSolved.LinkOffered := True;
  LRepSolved.Linked := True;
  LRepSolved.SecondTailVaried := True;
  LRepSolved.SecondTailKind := 'interval';
  LRepSolved.SecondTailPitchDelta := 5;
  LRepSolved.KitVelocityPercent := 30;
  LPhr := MakeSimplePhrasePlan(pcdLyricalHook, 0, LRepSolved);
  LReport := EmptyRelationshipTraceReport('linked');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdOpen, LPhr, LBank, 16, 500000, LReport);
  Check(LReport.Entries[0].Outcome = rokPlayedLinked, 'Linked reply classified as rokPlayedLinked');
  Check(LReport.PlayedLinked = 1, 'Report summary counts played_linked=1');
  Check(LReport.Entries[0].SecondTailVaried and (LReport.Entries[0].SecondTailPitchDelta = 5),
    'Linked reply retains tail variation details');

  { Outcome 4: rokPlayedIndependent }
  LRepSolved.Linked := False;
  LPhr := MakeSimplePhrasePlan(pcdLyricalHook, 0, LRepSolved);
  LReport := EmptyRelationshipTraceReport('independent');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdOpen, LPhr, LBank, 16, 500000, LReport);
  Check(LReport.Entries[0].Outcome = rokPlayedIndependent, 'Offered-but-unlinked classified as rokPlayedIndependent');
  Check(LReport.IndependentChoices = 1, 'Report summary counts independent=1');

  { Outcome 5: rokUnchosenOption }
  LRepSolved := Default(TMotifReply);
  LRepSolved.SourceIndex := -1;
  LPhr := MakeSimplePhrasePlan(pcdLyricalHook, 0, LRepSolved);
  LReport := EmptyRelationshipTraceReport('unchosen');
  TraceLiveChapterReplyOpportunities('initial_production', 0, 0, LProdOpen, LPhr, LBank, 16, 500000, LReport);
  Check(LReport.Entries[0].Outcome = rokUnchosenOption, 'Pre-reply legal opportunity classified as rokUnchosenOption');

  { Outcome 6: rokUnavailableEvidence (raw link present but backing breaks missing on answer) }
  LUnsupBank := CopyLearnedMotifBank(LBank);
  LUnsupBank.Motifs[0].Examples[0].Lead.BackingBreaks := [4, 5, 6]; { answer 12..14 unsupported }
  LReport := EmptyRelationshipTraceReport('unavailable');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdOpen, LPhr, LUnsupBank, 16, 500000, LReport);
  Check(LReport.Entries[0].Outcome = rokUnavailableEvidence, 'Unsupported answer steps classified as rokUnavailableEvidence');
  Check(LReport.UnavailableEvidence = 1, 'Report summary counts unavailable=1');

  { Outcome 7 & 8: rokDroppedInPerformance and rokObscuredInMix accounting + JSON + Text }
  LReport := EmptyRelationshipTraceReport('perf-and-mix');
  TraceLiveChapterReplyOpportunities('plan_motif_replies', 0, 0, LProdOpen,
    MakeSimplePhrasePlan(pcdLyricalHook, 0, LRepSolved), LBank, 16, 500000, LReport);
  LReport.Entries[0].Outcome := rokDroppedInPerformance;
  FinalizeRelationshipTraceReport(LReport);
  Check(LReport.DroppedInPerformance = 1, 'FinalizeRelationshipTraceReport counts rokDroppedInPerformance');
  LReport.Entries[0].Outcome := rokObscuredInMix;
  LReport.Entries[0].HasMixAudit := True;
  LReport.Entries[0].DryAnswerRmsDb := -42.0;
  LReport.Entries[0].MixAnswerRmsDb := -16.0;
  LReport.Entries[0].AnswerObscurationMarginDb := 26.0;
  FinalizeRelationshipTraceReport(LReport);
  Check(LReport.ObscuredInMix = 1, 'FinalizeRelationshipTraceReport counts rokObscuredInMix');

  LJson := EncodeRelationshipTraceReportJSON(LReport);
  try
    Check(LJson.Get('format', '') = 'pythian.music.relationship.trace.v1', 'JSON format tag matches v1');
    Check(LJson.Get('obscured_in_mix', 0) = 1, 'JSON summary encodes obscured_in_mix');
    Check(LJson.Arrays['entries'].Count = 1, 'JSON encodes entries array');
  finally
    LJson.Free;
  end;

  LText := FormatRelationshipTraceText(LReport);
  Check(Pos('outcome=obscured_in_mix', LText) > 0, 'Text report includes outcome name');
  Check(Pos('mix_audit:', LText) > 0, 'Text report includes mix audit line');
end;

function SamplesBitEqual(const A, B: TAudioSamples): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
    if CompareByte(A[I], B[I], SizeOf(Single)) <> 0 then Exit(False);
end;

function ChunksBitEqual(const A, B: TMusicDecisionChunks): Boolean;
var
  I, J, K: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
  begin
    if (A[I].FirstCell <> B[I].FirstCell) or
       (A[I].StartFrame <> B[I].StartFrame) or
       (Length(A[I].Cells) <> Length(B[I].Cells)) then Exit(False);
    for J := 0 to High(A[I].Cells) do
    begin
      if (A[I].Cells[J].FrameCount <> B[I].Cells[J].FrameCount) or
         (Length(A[I].Cells[J].Parts) <> Length(B[I].Cells[J].Parts)) then Exit(False);
      for K := 0 to High(A[I].Cells[J].Parts) do
      begin
        if (A[I].Cells[J].Parts[K].Action <> B[I].Cells[J].Parts[K].Action) or
           (Length(A[I].Cells[J].Parts[K].Tones) <> Length(B[I].Cells[J].Parts[K].Tones)) then
          Exit(False);
        if (Length(A[I].Cells[J].Parts[K].Tones) > 0) and
           (A[I].Cells[J].Parts[K].Tones[0].Pitch <> B[I].Cells[J].Parts[K].Tones[0].Pitch) then
          Exit(False);
      end;
    end;
  end;
end;

procedure RunLiveStream(const AStarter: TInstrumentalStarter;
  const AMotifs: TLearnedMotifBank; const AEvoSteps: Integer;
  const ASink: TRelationshipLiveTraceSink;
  out ASamples: TAudioSamples; out ALogical, APerformed: TMusicDecisionChunks);
var
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LLogCol, LPerfCol: TChunkCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LWritePos: Integer;
begin
  ASamples := nil;
  ALogical := nil;
  APerformed := nil;
  LGraph := MakeMixGraph;
  LLogCol := TChunkCollector.Create;
  LPerfCol := TChunkCollector.Create;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 8);
    LOpts.TempoMicroseconds := 250000; { 8 cells/sec -> 8 bars }
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 4242;
    LOpts.EnableProductionGraph := True;
    LOpts.LearnedMotifs := CopyLearnedMotifBank(AMotifs);
    LOpts.EvolutionSteps := AEvoSteps;
    LOpts.RelationshipTraceSink := ASink;

    LStream := TInstrumentalMusicStream.Create(
      AStarter.Config, AStarter.CopyRoles, AStarter.CopyPercussion(CSr),
      LGraph, LOpts, AStarter.ContextModel, LLogCol.Sink);
    LStream.SetPerformedDecisionSink(LPerfCol.Sink);

    SetLength(ASamples, LStream.FrameCount * 2);
    LWritePos := 0;
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do
    begin
      if Length(LBlk) > 0 then
      begin
        if LWritePos + Length(LBlk) > Length(ASamples) then
          SetLength(ASamples, LWritePos + Length(LBlk));
        Move(LBlk[0], ASamples[LWritePos], Length(LBlk) * SizeOf(Single));
        Inc(LWritePos, Length(LBlk));
      end;
    end;
    SetLength(ASamples, LWritePos);
    ALogical := LLogCol.Chunks;
    APerformed := LPerfCol.Chunks;
  finally
    LStream.Free;
    LPerfCol.Free;
    LLogCol.Free;
    LGraph.Free;
  end;
end;

function HasPass(const APasses: TRelationshipStringArray; const AName: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(APasses) do
    if APasses[I] = AName then Exit(True);
end;

procedure TestZeroDiffLiveStreamGate;
var
  LStarter: TInstrumentalStarter;
  LMotifs: TLearnedMotifBank;
  LSampOff, LSampOn: TAudioSamples;
  LLogOff, LLogOn, LPerfOff, LPerfOn: TMusicDecisionChunks;
  LTrace0, LTrace1: TLiveTraceCollector;
begin
  WriteLn('=== Test 2: Zero-Diff Live Stream Gate (Evo=0 and Evo=1) ===');
  LStarter := TInstrumentalStarter.Create;
  LMotifs := MakeLinkedMotifBank;
  LTrace0 := TLiveTraceCollector.Create('live-evo0');
  LTrace1 := TLiveTraceCollector.Create('live-evo1');
  try
    { Evo = 0 }
    RunLiveStream(LStarter, LMotifs, 0, nil, LSampOff, LLogOff, LPerfOff);
    RunLiveStream(LStarter, LMotifs, 0, LTrace0.OnPass, LSampOn, LLogOn, LPerfOn);
    Check(Length(LSampOff) > 0, 'Evo=0 generated non-empty audio');
    Check(SamplesBitEqual(LSampOff, LSampOn), 'Evo=0 mix audio is 100% bit-identical with RelationshipTraceSink ON');
    Check(ChunksBitEqual(LLogOff, LLogOn), 'Evo=0 logical decisions are 100% identical with tracing ON');
    Check(ChunksBitEqual(LPerfOff, LPerfOn), 'Evo=0 performed decisions are 100% identical with tracing ON');
    Check(HasPass(LTrace0.Passes, 'initial_production') and
          HasPass(LTrace0.Passes, 'couple_refine') and
          HasPass(LTrace0.Passes, 'fit_backing') and
          HasPass(LTrace0.Passes, 'plan_motif_replies'),
      'Evo=0 live trace captured all 4 chapter pass boundaries');

    { Evo = 1 }
    RunLiveStream(LStarter, LMotifs, 1, nil, LSampOff, LLogOff, LPerfOff);
    RunLiveStream(LStarter, LMotifs, 1, LTrace1.OnPass, LSampOn, LLogOn, LPerfOn);
    Check(Length(LSampOff) > 0, 'Evo=1 generated non-empty audio');
    Check(SamplesBitEqual(LSampOff, LSampOn), 'Evo=1 mix audio is 100% bit-identical with RelationshipTraceSink ON');
    Check(ChunksBitEqual(LLogOff, LLogOn), 'Evo=1 logical decisions are 100% identical with tracing ON');
    Check(ChunksBitEqual(LPerfOff, LPerfOn), 'Evo=1 performed decisions are 100% identical with tracing ON');
    Check(HasPass(LTrace1.Passes, 'evolution_post') and
          HasPass(LTrace1.Passes, 'evolution_replies'),
      'Evo=1 live trace captured post-evolution pass boundaries');
  finally
    LTrace1.Free;
    LTrace0.Free;
    LStarter.Free;
  end;
end;

procedure TestFinding5CanonicalTraceAndRecordedBridges;
var
  LRoot, LJobDir, LReqSha: String;
  LJobObj, LEvtObj, LResObj, LProdObj, LPhrObj, LStyleObj, LRepObj, LPerfReceipt: TJSONObject;
  LBarsArr, LPhrArr: TJSONArray;
  LBank: TLearnedMotifBank;
  LWriter: TStudioDecisionWriter;
  LChunk: TMusicDecisionChunk;
  LReport: TRelationshipTraceReport;
  LJson: TJSONObject;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  I: Integer;
begin
  WriteLn('=== Test 3 (Finding 5): Child Event Trace, Left-Edge Onset, Unverified Downgrade & Recorded Bridges ===');
  Randomize;
  LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_rel_trace_f5_' +
    IntToStr(GetProcessID) + '_' + IntToStr(Random(999999));
  ForceDirectories(LRoot);
  LBank := MakeLinkedMotifBank;

  { 1. Build a child job that has ONLY job.json + 000001.event.json (NO result.json),
       plus a performed_decisions journal with a left-edge carry-over attack ending inside
       the answer window [96000..120000) and NO stems -> MUST trace via ReadStudioJob,
       NOT double-count the left-edge attack, and downgrade played_linked -> planned_linked_unverified! }
  LJobDir := StudioJobDirectory(LRoot, 'f5-child-event-only');
  ForceDirectories(LJobDir);
  LJobObj := TJSONObject.Create([
    'format', StudioJobWriteFormat,
    'job_id', 'f5-child-event-only',
    'kind', 'instrumental_regenerate']);
  LReqSha := StudioTextHash(LJobObj.AsJSON);
  LJobObj.Add('request_sha256', LReqSha);
  try
    WriteStudioJSONNew(LJobDir + PathDelim + 'request.json', LJobObj);
  finally
    LJobObj.Free;
  end;

  { Write performed journal:
    - Cell 0: frames [0..40000) rest
    - Cell 1: frames [40000..72000) Lead Attack pitch 69 (call window [32000..56000) -> onset at 40000 inside call!)
    - Cell 2: frames [72000..100000) Lead Attack pitch 60 (starts BEFORE answer window 96000, ends at 100000 inside!)
    - Cell 3: frames [100000..128000) Lead Attack pitch 72 (starts INSIDE answer window [96000..120000)!) }
  LWriter := TStudioDecisionWriter.Create(LRoot, 'f5-child-event-only', '-performed');
  try
    LChunk := Default(TMusicDecisionChunk);
    LChunk.Version := MusicDecisionVersion;
    LChunk.FirstCell := 0;
    LChunk.StartFrame := 0;
    SetLength(LChunk.Previous, 6);
    for I := 0 to 5 do LChunk.Previous[I].Action := caRest;
    SetLength(LChunk.Cells, 4);
    for I := 0 to 3 do
    begin
      SetLength(LChunk.Cells[I].Parts, 6);
      LChunk.Cells[I].Parts[2].Action := caRest;
    end;
    LChunk.Cells[0].FrameCount := 40000;
    LChunk.Cells[1].FrameCount := 32000;
    LChunk.Cells[1].Parts[2].Action := caAttack;
    SetLength(LChunk.Cells[1].Parts[2].Tones, 1);
    LChunk.Cells[1].Parts[2].Tones[0].Pitch := 69;
    LChunk.Cells[1].Parts[2].Tones[0].Velocity := 100;

    LChunk.Cells[2].FrameCount := 28000;
    LChunk.Cells[2].Parts[2].Action := caAttack;
    SetLength(LChunk.Cells[2].Parts[2].Tones, 1);
    LChunk.Cells[2].Parts[2].Tones[0].Pitch := 60; { left-edge carry-over: MUST NOT count in [96000..120000)! }
    LChunk.Cells[2].Parts[2].Tones[0].Velocity := 90;

    LChunk.Cells[3].FrameCount := 28000;
    LChunk.Cells[3].Parts[2].Action := caAttack;
    SetLength(LChunk.Cells[3].Parts[2].Tones, 1);
    LChunk.Cells[3].Parts[2].Tones[0].Pitch := 72; { onset at 100000 inside [96000..120000) -> MUST count! }
    LChunk.Cells[3].Parts[2].Tones[0].Velocity := 100;

    LWriter.Append(LChunk);
    LPerfReceipt := LWriter.Finish(4, 128000);
  finally
    LWriter.Free;
  end;

  LBarsArr := TJSONArray.Create([
    TJSONObject.Create(['bar', 0, 'arc', 'arc_pulse', 'pinned', False,
      'start_frame', Int64(0), 'end_frame', Int64(64000)]),
    TJSONObject.Create(['bar', 1, 'arc', 'arc_lift', 'pinned', False,
      'start_frame', Int64(64000), 'end_frame', Int64(128000)])]);
  LProdObj := TJSONObject.Create(['enabled', True, 'solved', True, 'base_bpm', 120.0]);
  LProdObj.Add('bars', LBarsArr);

  LRepObj := TJSONObject.Create(['example_index', 0, 'link_choice', 'linked',
    'second_tail_varied', False, 'second_tail_kind', '', 'second_tail_pitch_delta', 0, 'kit_velocity_pct', 100]);
  LPhrArr := TJSONArray.Create([
    TJSONObject.Create(['phrase', 0, 'start_bar', 0, 'end_bar', 1, 'role', 'phr_learned_motif',
      'density', 'cd_lyrical_hook', 'plays_hook', False, 'vocal_active', False,
      'motif_slot', 0, 'breath_pct', 0, 'pinned', False, 'reply', LRepObj])]);
  LPhrObj := TJSONObject.Create(['enabled', True, 'solved', True, 'fallback', False]);
  LPhrObj.Add('phrases', LPhrArr);

  LStyleObj := TJSONObject.Create;
  LStyleObj.Add('motif_bank', EncodeLearnedMotifBank(LBank));

  LResObj := TJSONObject.Create;
  LResObj.Add('output_resources', TJSONObject.Create(['sample_rate', 16000]));
  LResObj.Add('decisions', TJSONObject.Create(['cells', Int64(16)]));
  LResObj.Add('production_graph', LProdObj);
  LResObj.Add('phrase_graph', LPhrObj);
  LResObj.Add('learned_style', LStyleObj);
  LResObj.Add('performed_decisions', LPerfReceipt);
  LResObj.Add('recorded_bridges', TJSONArray.Create([
    TJSONObject.Create(['phrase_index', 0, 'record_source', 'recorded_runtime', 'enabled', True])]));

  LEvtObj := TJSONObject.Create([
    'format', StudioJobFormat,
    'job_id', 'f5-child-event-only',
    'kind', 'instrumental_regenerate',
    'request_sha256', LReqSha,
    'event_revision', 1,
    'status', 'completed',
    'stage', 'completed',
    'done', 1,
    'total', 1,
    'cancel_requested', False]);
  LEvtObj.Add('results', LResObj);
  try
    WriteStudioJSONNew(LJobDir + PathDelim + '00000001.event.json', LEvtObj);
  finally
    LEvtObj.Free;
  end;

  Check(not FileExists(LJobDir + PathDelim + 'result.json'),
    'F5 fixture confirms child job has NO result.json (only *.event.json)');
  LReport := TraceStudioJobRelationships(LRoot, 'f5-child-event-only', -1);
  Check(Length(LReport.Entries) = 1,
    'F5 TraceStudioJobRelationships reads child *.event.json via ReadStudioJob');
  Check(LReport.TraceSource = 'recorded_runtime',
    'F5 TraceSource detects recorded_bridges -> recorded_runtime');
  if Length(LReport.Entries) = 1 then
  begin
    Check(LReport.Entries[0].AnswerPerformedAttacks = 1,
      Format('F5 left-edge onset filter counts strictly 1 answer attack (not 2 with carry-over; got %d)',
        [LReport.Entries[0].AnswerPerformedAttacks]));
    Check((Length(LReport.Entries[0].AnswerPerformedPitches) = 1) and
          (LReport.Entries[0].AnswerPerformedPitches[0] = 72),
      'F5 left-edge onset filter keeps only onset-inside-window pitch 72 (excludes carry-over 60)');
    Check(LReport.Entries[0].Outcome = rokPlannedLinkedUnverified,
      'F5 missing WAV stems downgrades played_linked -> planned_linked_unverified (never claims verified)');
    Check(LReport.PlannedLinkedUnverified = 1,
      'F5 summary counts planned_linked_unverified=1');
  end;
  LJson := EncodeRelationshipTraceReportJSON(LReport);
  try
    Check(LJson.Get('trace_source', '') = 'recorded_runtime',
      'F5 JSON encodes trace_source=recorded_runtime');
    Check(LJson.Get('planned_linked_unverified', 0) = 1,
      'F5 JSON encodes planned_linked_unverified=1');
  finally
    LJson.Free;
  end;

  { 2. Verify live stream RelationshipBridgeEnabled=False + CopyRecordedReplyDecisions }
  LStarter := TInstrumentalStarter.Create;
  LGraph := MakeMixGraph;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 4);
    LOpts.TempoMicroseconds := 250000;
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 4242;
    LOpts.EnableProductionGraph := True;
    LOpts.LearnedMotifs := CopyLearnedMotifBank(LBank);
    LOpts.Directions.DisableRelationshipBridge := True;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel, nil);
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;
    Check(not LStream.RelationshipBridgeEnabled,
      'F5 stream honestly reports RelationshipBridgeEnabled=False when disabled');
    Check(Length(LStream.CopyRecordedReplyDecisions) = 0,
      'F5 disabled bridge records 0 active reply bridge decisions');
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

begin
  TestEligibilityAndOutcomeTaxonomy;
  TestZeroDiffLiveStreamGate;
  TestFinding5CanonicalTraceAndRecordedBridges;
  WriteLn(Format('Stage R1 Relationship Trace Summary: %d passed, %d failed', [GPassed, GFailed]));
  if GFailed > 0 then ExitCode := 1;
end.
