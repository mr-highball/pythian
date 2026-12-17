(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.relationship.live;

{$mode delphi}
{$H+}

{ Regression tests for live phrase and arrangement negotiation, FitPhraseBacking
  revalidation, conditional rest_before_answer, evolution parity and replay of
  recorded decisions. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes,
  SysUtils,
  Math,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.music.proposal,
  pythian.music.directions,
  pythian.music.decisions,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook,
  pythian.wfc.evolution,
  pythian.wfc.behavior.negotiate,
  pythian.wfc.relationship.trace,
  pythian.wfc.relationship.bridge,
  pythian.wfc.pocket.bridge,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream;

const
  CSr = 8000;
  CSourceHex = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

type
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

function MakeLinkedMotifBank(const AFirstStep, ASecondStep, ASpan, ASim1000: Integer;
  const AIncludeAltTail: Boolean = True): TLearnedMotifBank;
var
  M, M2: TLearnedMotifItem;
  I: Integer;
begin
  Result := Default(TLearnedMotifBank);
  if AIncludeAltTail then SetLength(Result.Motifs, 2) else SetLength(Result.Motifs, 1);

  M := Default(TLearnedMotifItem);
  M.Weight := 12.0;
  M.ActiveSteps := Byte(ASpan * 2);
  M.RestSteps := Byte(16 - ASpan * 2);
  M.DistinctPitches := 3;
  for I := 0 to 15 do
  begin
    M.Action[I] := lmsRest;
    M.SubCount[I] := 1;
    M.SubOffsetQ[I] := 0;
  end;
  for I := 0 to ASpan - 1 do
  begin
    M.Action[AFirstStep + I] := lmsAttack;
    M.RelSemitone[AFirstStep + I] := I * 2;
    M.Accent[AFirstStep + I] := 185;
    M.Action[ASecondStep + I] := lmsAttack;
    M.RelSemitone[ASecondStep + I] := I * 2;
    M.Accent[ASecondStep + I] := 185;
  end;
  M.ExampleCount := 1;
  M.Examples[0] := Default(TMotifExample);
  M.Examples[0].SourceId := CSourceHex;
  M.Examples[0].SampleRate := 44100;
  M.Examples[0].FirstFrame := 100000;
  M.Examples[0].EndFrame := 360000;
  M.Examples[0].ReplyLowPercent := 28;
  M.Examples[0].ReplyLink.First := AFirstStep;
  M.Examples[0].ReplyLink.Second := ASecondStep;
  M.Examples[0].ReplyLink.Span := ASpan;
  M.Examples[0].ReplyLink.LagFrames := 130000;
  M.Examples[0].ReplyLink.Similarity1000 := ASim1000;
  for I := 0 to ASpan - 1 do
  begin
    Include(M.Examples[0].Lead.Known, AFirstStep + I);
    Include(M.Examples[0].Lead.BackingBreaks, AFirstStep + I);
    M.Examples[0].Lead.Pitch[AFirstStep + I] := 69 - I * 2;
    Include(M.Examples[0].Lead.Known, ASecondStep + I);
    Include(M.Examples[0].Lead.BackingBreaks, ASecondStep + I);
    M.Examples[0].Lead.Pitch[ASecondStep + I] := 69 - I * 2;
  end;
  Result.Motifs[0] := M;

  { Optional alternate measured tail landing in motif bank for SolveLinkedReplySecondTail }
  if AIncludeAltTail then
  begin
    M2 := M;
    M2.Weight := 4.0;
    { Measured second-reply tail contrast (+5 semitones relative to first reply tail) }
    M2.Examples[0].Lead.Pitch[ASecondStep + ASpan - 1] := 69 - (ASpan - 1) * 2 + 5;
    Result.Motifs[1] := M2;
  end;

  Result.Valid := True;
  Result.SourcePhraseCount := 8;
end;

function MakeChapterProd(const ABar0Arc, ABar1Arc: TProductionArcKind;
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
  Result.Bars[0].ArcToken := ProductionArcToken(ABar0Arc);
  Result.Bars[1] := Default(TProductionBarPlan);
  Result.Bars[1].BarIndex := 1;
  Result.Bars[1].Arc := ABar1Arc;
  Result.Bars[1].ArcToken := ProductionArcToken(ABar1Arc);
  Result.Bars[1].Pinned := ABar1Pinned;
end;

function MakeChapterPhrase: TPhrasePlan;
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
  Result.Phrases[0].Density := pcdSparseSing;
  Result.Phrases[0].BreathPct := 25;
  Result.Phrases[0].MotifSlot := 0;
  Result.Phrases[0].SectionToken := 'sec_theme_a';
end;

procedure Test1And2LearnedPreferenceAndRequiredAnswer;
var
  LBank: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhr: TPhrasePlan;
  LCorpus: TLearnedProductionCorpus;
  LDirs: TCompositionDirections;
  LBundleOff, LBundleOn, LBundleReq, LBundleSparse, LBundlePinnedSparse: TReplyNegotiationBundle;
  LRefined: TProductionPlan;
  LBreath, LLift: array[0..1] of Boolean;
  LRep: TMotifReply;
  LDir: TRelationshipDirective;
  LBank8: TLearnedMotifBank;
  LPhrSparse: TPhrasePlan;
begin
  WriteLn('=== Tests 1 & 2: Learned Preference & Required Answer Reconsider Unlocked arc_drop ===');
  LBank := MakeLinkedMotifBank(4, 12, 3, 665);
  LProd := MakeChapterProd(pakPulse, pakDrop, False);
  LPhr := MakeChapterPhrase;
  LCorpus := DefaultLearnedProductionCorpus;
  LDirs := DefaultCompositionDirections;

  { Test 1a: Bridge disabled (before) -> no reconsideration, bar 1 stays arc_drop }
  LDirs.DisableRelationshipBridge := True;
  LBundleOff := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank, LCorpus, nil, LDirs, 16, 2026);
  Check(not LBundleOff.Enabled and (Length(LBundleOff.ArcRequests) = 0),
    'Test 1a: Disabled bridge emits 0 arc requests');

  { Test 1b: Bridge enabled (after) -> unlocked bar 1 arc_drop reconsidered to open arc! }
  LDirs.DisableRelationshipBridge := False;
  LBundleOn := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleOn.Status = nsSolved) and (Length(LBundleOn.Decisions) = 1),
    'Test 1b: Bridge solves cleanly for unlocked bar 1 arc_drop');
  Check(LBundleOn.Decisions[0].OpenedAnswerBar and
        (LBundleOn.Decisions[0].ReplyIntent = mriPreferLinked) and
        (LBundleOn.Decisions[0].ChosenArc <> pakDrop),
    'Test 1b: Learned preference reconsiders unlocked bar 1 arc_drop to compatible non-drop arc');
  Check((Length(LBundleOn.ArcRequests) = 2) and
        (LBundleOn.ArcRequests[0].BarIndex = 0) and
        (LBundleOn.ArcRequests[1].BarIndex = 1),
    'Test 1b: Emits sparse call/answer bar-0 and bar-1 arc requests');
  Check(Length(LBundleOn.Bridges) = 1, 'Test 1b: Exposes visible Phrase<->Arrangement bridge');

  { Refine production plan with sparse arc request & verify bar 1 is non-drop and unpinned! }
  LBreath[0] := False; LBreath[1] := False;
  LLift[0] := False; LLift[1] := False;
  LRefined := RefineProductionPlanWithPhraseSignals(2, DefaultAcousticProfile, 2026,
    nil, LCorpus, Default(TProductionOrchestrationConfig), False, LBreath, LLift, LBundleOn.ArcRequests);
  Check(LRefined.Solved and (LRefined.Bars[1].Arc <> pakDrop),
    'Test 1b: RefineProductionPlanWithPhraseSignals opens bar 1 to non-drop arc');
  Check(not LRefined.Bars[1].Pinned,
    'Test 1b: Reconsidered bar 1 stays unpinned (never promoted to permanent operator lock)');

  LRep := SolveMotifReply(LBank.Motifs[0], [0..15], rmExplore, 2026, [12..15], 12, True,
    LBundleOn.Decisions[0].ReplyIntent);
  Check(LRep.LinkOffered and LRep.Linked,
    'Test 1b: PlanMotifReplies links the answer cleanly after bar 1 opens');

  { Test 2: Operator-required answer on free arc }
  LDir := Default(TRelationshipDirective);
  LDir.Kind := rdkAnswerReturn;
  LDir.Strength := wcsRequire;
  LDir.RoleName := 'lead';
  LDir.PhraseIndex := 0;
  LDir.StartBar := -1; LDir.EndBar := -1;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := LDir;
  LBundleReq := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleReq.Status = nsSolved) and LBundleReq.Decisions[0].RequiredByOperator and
        (LBundleReq.Decisions[0].ReplyIntent = mriRequireLinked) and
        LBundleReq.Decisions[0].OpenedAnswerBar,
    'Test 2: Operator require answer opens unlocked bar 1 with mriRequireLinked');

  { Test 1c: Real-world BreathPct=55 (LMaxActive=7) with 8-step motif + SharedRiff step 1
    -> unlocked phrase negotiates OpenedAnswerBar + ReconsiderDensity; pinned phrase stays untouched }
  LBank8 := MakeLinkedMotifBank(4, 12, 3, 665);
  LBank8.Motifs[0].Action[1] := lmsAttack;
  LBank8.Motifs[0].Action[2] := lmsAttack;
  LBank8.Motifs[0].SharedRiff[1].Partners := RiffLead;
  LPhrSparse := MakeChapterPhrase;
  LPhrSparse.Phrases[0].BreathPct := 55;
  LPhrSparse.Phrases[0].Pinned := False;
  LDirs := DefaultCompositionDirections;
  LBundleSparse := NegotiatePhraseArrangementReplies(0, LProd, LPhrSparse, LBank8, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleSparse.Status = nsSolved) and (Length(LBundleSparse.Decisions) = 1) and
        LBundleSparse.Decisions[0].OpenedAnswerBar and
        LBundleSparse.Decisions[0].ReconsiderDensity and
        (LBundleSparse.Decisions[0].ReplyIntent = mriPreferLinked),
    'Test 1c: Unlocked sparse_sing phrase negotiates OpenedAnswerBar + ReconsiderDensity');
  LPhrSparse.Phrases[0].Pinned := True;
  LBundlePinnedSparse := NegotiatePhraseArrangementReplies(0, LProd, LPhrSparse, LBank8, LCorpus, nil, LDirs, 16, 2026);
  Check(Length(LBundlePinnedSparse.Decisions) = 0,
    'Test 1c: Pinned sparse_sing phrase is never lifted or overridden by density reconsideration');

  { Test 1d: Already-open call/answer bars still emit sparse ArcRequests so downstream
    RefineProductionPlanWithPhraseSignals (breath fills / climax lifts) never drops them }
  LProd := MakeChapterProd(pakLift, pakLift, False);
  LBundleOn := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleOn.Status = nsSolved) and (Length(LBundleOn.ArcRequests) = 2) and
        (not LBundleOn.Decisions[0].OpenedAnswerBar) and
        (LBundleOn.ArcRequests[0].BarIndex = 0) and (LBundleOn.ArcRequests[1].BarIndex = 1),
    'Test 1d: Already-open call/answer bars emit sparse protection ArcRequests without claiming OpenedAnswerBar');
end;

procedure Test3MovedCallAndTempoChange;
var
  LBankMoved: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhr: TPhrasePlan;
  LBundle: TReplyNegotiationBundle;
  LRepSlow, LRepFast: TRelationshipTraceReport;
begin
  WriteLn('=== Test 3: Moved Call Window & Tempo Change Follow Beat Clock ===');
  { Move call from 4..6 -> 1..3 and answer from 12..14 -> 9..11 }
  LBankMoved := MakeLinkedMotifBank(1, 9, 3, 720);
  LProd := MakeChapterProd(pakPulse, pakDrop, False);
  LPhr := MakeChapterPhrase;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBankMoved,
    DefaultLearnedProductionCorpus, nil, DefaultCompositionDirections, 16, 2026);
  Check((LBundle.Status = nsSolved) and (Length(LBundle.Decisions) = 1) and
        (LBundle.Decisions[0].Link.First = 1) and (LBundle.Decisions[0].Link.Second = 9) and
        LBundle.Decisions[0].OpenedAnswerBar,
    'Test 3: Negotiation tracks moved call (1..3) -> answer (9..11) on musical beat coordinates');

  LProd.Bars[1].Arc := pakPulse;
  LRepSlow := EmptyRelationshipTraceReport('tempo-100');
  LRepFast := EmptyRelationshipTraceReport('tempo-132');
  TraceLiveChapterReplyOpportunities('plan', 0, 0, LProd, LPhr, LBankMoved, 16, 600000, LRepSlow); { 100 BPM }
  TraceLiveChapterReplyOpportunities('plan', 0, 0, LProd, LPhr, LBankMoved, 16, 454545, LRepFast); { 132 BPM }
  Check((Length(LRepSlow.Entries) = 1) and (Length(LRepFast.Entries) = 1) and
        (LRepFast.Entries[0].AnswerAuditionStartSec < LRepSlow.Entries[0].AnswerAuditionStartSec),
    'Test 3: Audition times scale cleanly with tempo change while keeping exact beat relationship');
end;

procedure Test4PinnedArcDropYieldConflictAndBudget;
var
  LBank: TLearnedMotifBank;
  LProdPin: TProductionPlan;
  LPhr: TPhrasePlan;
  LOpPins: TProductionBarPins;
  LDirs: TCompositionDirections;
  LDir: TRelationshipDirective;
  LBundleSoft, LBundleReq, LBundleBudget: TReplyNegotiationBundle;
begin
  WriteLn('=== Test 4: Pinned arc_drop (Preference Yields, Requirement Conflicts, Budget Separate) ===');
  LBank := MakeLinkedMotifBank(4, 12, 3, 750);
  LProdPin := MakeChapterProd(pakPulse, pakDrop, True);
  LPhr := MakeChapterPhrase;
  SetLength(LOpPins, 1);
  LOpPins[0] := Default(TProductionBarPin);
  LOpPins[0].BarIndex := 1;
  LOpPins[0].ArcToken := 'arc_drop';

  { 4a: Soft learned + operator prefer YIELD to operator-pinned arc_drop }
  LDirs := DefaultCompositionDirections;
  LDir := Default(TRelationshipDirective);
  LDir.Kind := rdkAnswerReturn;
  LDir.Strength := wcsPrefer;
  LDir.Weight := 12;
  LDir.PhraseIndex := 0;
  LDir.StartBar := -1; LDir.EndBar := -1;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := LDir;
  LBundleSoft := NegotiatePhraseArrangementReplies(0, LProdPin, LPhr, LBank,
    DefaultLearnedProductionCorpus, LOpPins, LDirs, 16, 2026);
  Check((LBundleSoft.Status = nsSolved) and LBundleSoft.Decisions[0].YieldedToPin and
        (not LBundleSoft.Decisions[0].OpenedAnswerBar) and (Length(LBundleSoft.ArcRequests) = 0),
    'Test 4a: Soft preference yields cleanly to operator-pinned bar 1 arc_drop');

  { 4b: Hard operator require answer + operator-pinned arc_drop -> nsProvenContradiction! }
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LBundleReq := NegotiatePhraseArrangementReplies(0, LProdPin, LPhr, LBank,
    DefaultLearnedProductionCorpus, LOpPins, LDirs, 16, 2026);
  Check(LBundleReq.Status = nsProvenContradiction,
    Format('Test 4b: Require answer vs pinned arc_drop returns nsProvenContradiction (got %s)',
      [NegotiationStatusName(LBundleReq.Status)]));
  Check((LBundleReq.ConflictDetail <> '') and (Length(LBundleReq.ConflictingRules) > 0),
    'Test 4b: Conflict names exact conflicting rules/constraints');

  { 4c: Search budget limit on unpinned multi-variable negotiation -> nsBudgetExhausted (separate!) }
  LProdPin := MakeChapterProd(pakPulse, pakDrop, False);
  LDirs := DefaultCompositionDirections;
  LBundleBudget := NegotiatePhraseArrangementReplies(0, LProdPin, LPhr, LBank,
    DefaultLearnedProductionCorpus, nil, LDirs, 16, 2026, 1);
  Check(LBundleBudget.Status = nsBudgetExhausted,
    Format('Test 4c: Budget limit (1 step) returns nsBudgetExhausted separately (got %s)',
      [NegotiationStatusName(LBundleBudget.Status)]));
end;

procedure Test5FrozenEndingVariationAndConditionalRest;
var
  LBank: TLearnedMotifBank;
  LRepA, LRepB: TMotifReply;
  LProdOpen, LProdPinDrop: TProductionPlan;
  LPhr: TPhrasePlan;
  LDirs: TCompositionDirections;
  LDir: TRelationshipDirective;
  LOpPins: TProductionBarPins;
  LBundleLinked, LBundleUnlinked: TReplyNegotiationBundle;
  LSawVaried, LSawSameHead: Boolean;
  S: Integer;
begin
  WriteLn('=== Test 5: Frozen Single-Ending Variation & Conditional Rest Before Answer ===');
  LBank := MakeLinkedMotifBank(4, 12, 3, 800, True);

  { 5a: Vary ONLY Reply #2's tail while freezing Call #1 (4..6) and Reply #2 head (12..13) }
  LRepA := SolveMotifReply(LBank.Motifs[0], [0..15], rmExplore, 2026, [], 16, True, mriPreferLinked);
  Check(LRepA.Linked, 'Test 5a: Base frozen reply is linked');
  LSawVaried := False;
  LSawSameHead := True;
  for S := 1 to 16 do
  begin
    LRepB := LRepA;
    SolveLinkedReplySecondTail(LBank.Motifs[0], LBank, LRepB, Cardinal(S * 313));
    if (LRepB.Contour.Pitch[4] <> LRepA.Contour.Pitch[4]) or
       (LRepB.Contour.Pitch[5] <> LRepA.Contour.Pitch[5]) or
       (LRepB.Contour.Pitch[6] <> LRepA.Contour.Pitch[6]) or
       (LRepB.Contour.Pitch[12] <> LRepA.Contour.Pitch[12]) or
       (LRepB.Contour.Pitch[13] <> LRepA.Contour.Pitch[13]) then
      LSawSameHead := False;
    if LRepB.SecondTailVaried and (LRepB.Contour.Pitch[14] <> LRepA.Contour.Pitch[14]) then
      LSawVaried := True;
  end;
  Check(LSawSameHead, 'Test 5a: Frozen-plan tail variation keeps Call #1 and Reply #2 head bit-identical');
  Check(LSawVaried, 'Test 5a: Frozen-plan tail variation varies ONLY Reply #2 final step from measured bank alternative');

  { 5b: Conditional rest_before_answer activates ONLY when answer plays! }
  LProdOpen := MakeChapterProd(pakPulse, pakLift, False);
  LProdPinDrop := MakeChapterProd(pakPulse, pakDrop, True);
  LPhr := MakeChapterPhrase;
  LDirs := DefaultCompositionDirections;
  LDir := Default(TRelationshipDirective);
  LDir.Kind := rdkRestBeforeAnswer;
  LDir.Strength := wcsRequire;
  LDir.RoleName := 'harmony';
  LDir.PhraseIndex := 0;
  LDir.StartBar := -1; LDir.EndBar := -1;
  LDir.PreAnswerRestSteps := 1;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := LDir;

  LBundleLinked := NegotiatePhraseArrangementReplies(0, LProdOpen, LPhr, LBank,
    DefaultLearnedProductionCorpus, nil, LDirs, 16, 2026);
  Check((LBundleLinked.Status = nsSolved) and LBundleLinked.Decisions[0].RestBeforeAnswerActive and
        (LBundleLinked.Decisions[0].RestBeforeAnswerRole = 'harmony') and
        (LBundleLinked.Decisions[0].RestBeforeAnswerSteps = 1),
    'Test 5b: Conditional rest_before_answer activates when answer plays');

  SetLength(LOpPins, 1);
  LOpPins[0] := Default(TProductionBarPin);
  LOpPins[0].BarIndex := 1;
  LOpPins[0].ArcToken := 'arc_drop';
  LBundleUnlinked := NegotiatePhraseArrangementReplies(0, LProdPinDrop, LPhr, LBank,
    DefaultLearnedProductionCorpus, LOpPins, LDirs, 16, 2026);
  Check((LBundleUnlinked.Status = nsSolved) and (not LBundleUnlinked.Decisions[0].RestBeforeAnswerActive),
    'Test 5b: Conditional rest_before_answer stays INACTIVE when answer does not occur');
end;

procedure Test6LiveStreamEvolutionBackingAndDirectionCodec;
var
  LStarter: TInstrumentalStarter;
  LBank: TLearnedMotifBank;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LPerfCol: TChunkCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LPhr0, LPhr1: TPhrasePlan;
  LEvoRep: TWfcEvolutionReport;
  LScript, LScript2: TWfcEditScript;
  LFmt, LErr: String;
  LMatchMode, LEvoMode: Integer;
  LRaisedConflict: Boolean;
  LOpPin: TProductionBarPin;
  LDir: TRelationshipDirective;
begin
  WriteLn('=== Test 6: Live Stream Evo=0 vs Evo=1, FitPhraseBacking Modes & Direction Codec ===');

  { 6a: Direction script parse/format round-trip for answer + rest_before_answer }
  Check(ParseWfcDirectionScript(
    'require lead phrase 3 relation "call_answer:demo" answer;' + #10 +
    'prefer harmony phrase 3 rest_before_answer steps 2 weight 8;',
    LScript, LErr) and (LErr = ''),
    'Test 6a: ParseWfcDirectionScript parses answer and rest_before_answer (' + LErr + ')');
  Check((Length(LScript.Directives) = 2) and
        (LScript.Directives[0].Kind = wdkRelationAnswer) and
        (LScript.Directives[0].PhraseIndex = 3) and
        (LScript.Directives[0].RelationId = 'call_answer:demo') and
        (LScript.Directives[1].Kind = wdkRestBeforeAnswer) and
        (LScript.Directives[1].PreAnswerRestSteps = 2),
    'Test 6a: Parsed relationship directive fields are exact');
  LFmt := FormatWfcDirectionScript(LScript);
  Check(ParseWfcDirectionScript(LFmt, LScript2, LErr) and (Length(LScript2.Directives) = 2) and
        (LScript2.Directives[0].Kind = wdkRelationAnswer) and
        (LScript2.Directives[1].Kind = wdkRestBeforeAnswer) and
        (LScript2.Directives[1].PreAnswerRestSteps = 2),
    'Test 6a: Format -> Parse round-trips relationship directives cleanly');

  { 6b: Live TInstrumentalMusicStream with MatchPhraseBacking False/True and Evo=0/1 }
  LStarter := TInstrumentalStarter.Create;
  LBank := MakeLinkedMotifBank(4, 12, 3, 780, True);
  try
    for LMatchMode := 0 to 1 do
      for LEvoMode := 0 to 1 do
      begin
        LGraph := MakeMixGraph;
        LPerfCol := TChunkCollector.Create;
        LStream := nil;
        try
          LOpts := DefaultInstrumentalStreamOptions(CSr * 8);
          LOpts.TempoMicroseconds := 250000;
          LOpts.TailFrames := CSr div 2;
          LOpts.Seed := 3030;
          LOpts.EnableProductionGraph := True;
          LOpts.LearnedMotifs := CopyLearnedMotifBank(LBank);
          LOpts.MatchPhraseBacking := (LMatchMode = 1);
          LOpts.EvolutionSteps := LEvoMode;
          LDir := Default(TRelationshipDirective);
          LDir.Kind := rdkRestBeforeAnswer;
          LDir.Strength := wcsPrefer;
          LDir.RoleName := 'harmony';
          LDir.PhraseIndex := -1;
          LDir.StartBar := -1; LDir.EndBar := -1;
          LDir.PreAnswerRestSteps := 1;
          LDir.Weight := 8;
          SetLength(LOpts.Directions.RelationshipDirectives, 1);
          LOpts.Directions.RelationshipDirectives[0] := LDir;

          LStream := TInstrumentalMusicStream.Create(
            LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
            LGraph, LOpts, LStarter.ContextModel);
          LStream.SetPerformedDecisionSink(LPerfCol.Sink);
          while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;

          if LEvoMode = 0 then LPhr0 := LStream.CopyPhrasePlan
          else LPhr1 := LStream.CopyPhrasePlan;
          LEvoRep := LStream.CopyEvolutionReport;
          Check(LStream.CopyProductionPlan.Solved and LStream.CopyPhrasePlan.Solved,
            Format('Test 6b: Live stream solves cleanly (MatchBacking=%d, Evo=%d)', [LMatchMode, LEvoMode]));
          Check(LStream.CopyReplyNegotiation.Status = nsSolved,
            Format('Test 6b: Live reply negotiation solved (MatchBacking=%d, Evo=%d)', [LMatchMode, LEvoMode]));
          if LEvoMode = 1 then
            Check(LEvoRep.StepsCompleted = 1,
              Format('Test 6b: Evo=1 completes cleanly with negotiated replies (MatchBacking=%d)', [LMatchMode]));
        finally
          LStream.Free;
          LPerfCol.Free;
          LGraph.Free;
        end;
      end;

    { 6c: Live stream raises explicit conflict when require answer collides with pinned arc_drop on every bar! }
    LRaisedConflict := False;
    LGraph := MakeMixGraph;
    LStream := nil;
    try
      LOpts := DefaultInstrumentalStreamOptions(CSr * 4);
      LOpts.TempoMicroseconds := 250000;
      LOpts.TailFrames := CSr div 2;
      LOpts.Seed := 3030;
      LOpts.EnableProductionGraph := True;
      LOpts.LearnedMotifs := CopyLearnedMotifBank(LBank);
      { Pin all 4 bars to arc_drop AND require answer on any phrase }
      SetLength(LOpts.ProductionPins, 4);
      for LMatchMode := 0 to 3 do
      begin
        LOpPin := Default(TProductionBarPin);
        LOpPin.BarIndex := LMatchMode;
        LOpPin.ArcToken := 'arc_drop';
        LOpts.ProductionPins[LMatchMode] := LOpPin;
      end;
      SetLength(LOpts.PhrasePins, 2);
      for LMatchMode := 0 to 1 do
      begin
        LOpts.PhrasePins[LMatchMode] := Default(TPhrasePin);
        LOpts.PhrasePins[LMatchMode].PhraseIndex := LMatchMode;
        LOpts.PhrasePins[LMatchMode].RoleToken := 'phr_learned_motif';
        LOpts.PhrasePins[LMatchMode].DensityToken := 'cd_sparse_sing';
      end;
      LDir := Default(TRelationshipDirective);
      LDir.Kind := rdkAnswerReturn;
      LDir.Strength := wcsRequire;
      LDir.RoleName := 'lead';
      LDir.PhraseIndex := -1;
      LDir.StartBar := -1; LDir.EndBar := -1;
      SetLength(LOpts.Directions.RelationshipDirectives, 1);
      LOpts.Directions.RelationshipDirectives[0] := LDir;
      try
        LStream := TInstrumentalMusicStream.Create(
          LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
          LGraph, LOpts, LStarter.ContextModel);
      except
        on E: EAudio do
          LRaisedConflict := Pos('Relationship conflict', E.Message) > 0;
      end;
      Check(LRaisedConflict,
        'Test 6c: Live stream refuses to silently discard operator lock when require answer conflicts with pinned arc_drop');
    finally
      LStream.Free;
      LGraph.Free;
    end;
  finally
    LStarter.Free;
  end;
  { Silence unused vars note }
  Check((Length(LPhr0.Phrases) > 0) and (Length(LPhr1.Phrases) > 0),
    'Test 6b: Both Evo=0 and Evo=1 produced non-empty solved phrase plans');
end;

procedure Test7BassKitPocketBridgeAndControls;
var
  LCorpMixed, LCorpSparse, LCorpSilent, LCorpA, LCorpB, LBlended: TLearnedProductionCorpus;
  LDecCw, LDecNext, LDecSparse, LDecSilent: TBassKitPocketDecision;
  LP: TLearnedDrumPattern;
  LPk: TLearnedTwoBarPocket;
  I, S: Integer;
begin
  WriteLn('=== Test 7 (R3.2): Universal Bass <-> Kit Joint-Pocket Bridge & Sparse/Silent Controls ===');

  { 7a: Mixed active + kit_unknown multi-window blend (Chillwave analog):
    Active-kit two-bar pockets MUST NOT be evicted by kit_unknown pockets! }
  LCorpA := DefaultLearnedProductionCorpus;
  LCorpA.Valid := True;
  LCorpA.HasLearnedGroove := True;
  SetLength(LCorpA.DrumPatterns, 1);
  LP := Default(TLearnedDrumPattern);
  LP.KitUnknown := True;
  LP.Weight := 1.0;
  LP.BassSteps[0] := 104; LP.BassSteps[1] := 232;
  LP.Example.SourceId := CSourceHex; LP.Example.SampleRate := 48000;
  LP.Example.FirstFrame := 0; LP.Example.EndFrame := 115200;
  LCorpA.DrumPatterns[0] := LP;
  SetLength(LCorpA.TwoBarPockets, 16);
  for I := 0 to 15 do
  begin
    LPk := Default(TLearnedTwoBarPocket);
    LPk.SourceId := CSourceHex; LPk.SampleRate := 48000;
    LPk.FirstFrame := Int64(I) * 230400;
    LPk.SplitFrame := LPk.FirstFrame + 115200;
    LPk.EndFrame := LPk.FirstFrame + 230400;
    LPk.BarA := LP; LPk.BarB := LP;
    LPk.BarA.Example.FirstFrame := LPk.FirstFrame;
    LPk.BarA.Example.EndFrame := LPk.SplitFrame;
    LPk.BarB.Example.FirstFrame := LPk.SplitFrame;
    LPk.BarB.Example.EndFrame := LPk.EndFrame;
    LPk.Weight := 2.0; { higher per-pocket weight on kit_unknown donor }
    LCorpA.TwoBarPockets[I] := LPk;
  end;

  LCorpB := DefaultLearnedProductionCorpus;
  LCorpB.Valid := True;
  LCorpB.HasLearnedGroove := True;
  SetLength(LCorpB.DrumPatterns, 2);
  { Pattern 0: 4-on-the-floor kick + snare on 2 + pumping 8th bass }
  LP := Default(TLearnedDrumPattern);
  LP.KitUnknown := False; LP.IsFill := False; LP.Weight := 0.60; LP.HitCount := 9;
  LP.Steps[0, 0] := 120; LP.Steps[0, 2] := 110; LP.Steps[0, 4] := 115; LP.Steps[0, 6] := 105;
  LP.Steps[1, 2] := 112;
  LP.Steps[2, 0] := 110; LP.Steps[2, 2] := 105; LP.Steps[2, 4] := 110; LP.Steps[2, 6] := 105;
  for S := 0 to 7 do LP.BassSteps[S] := 100;
  LP.Example.SourceId := CSourceHex; LP.Example.SampleRate := 48000;
  LP.Example.FirstFrame := 5000000; LP.Example.EndFrame := 5115200;
  LCorpB.DrumPatterns[0] := LP;
  { Pattern 1: kick + snare on 2 & 6 + pumping bass }
  LP.Steps[1, 6] := 108; LP.Weight := 0.40; LP.HitCount := 10;
  LP.Example.FirstFrame := 5115200; LP.Example.EndFrame := 5230400;
  LCorpB.DrumPatterns[1] := LP;

  SetLength(LCorpB.TwoBarPockets, 4);
  for I := 0 to 3 do
  begin
    LPk := Default(TLearnedTwoBarPocket);
    LPk.SourceId := CSourceHex; LPk.SampleRate := 48000;
    LPk.FirstFrame := 5000000 + Int64(I) * 230400;
    LPk.SplitFrame := LPk.FirstFrame + 115200;
    LPk.EndFrame := LPk.FirstFrame + 230400;
    LPk.BarA := LCorpB.DrumPatterns[0];
    LPk.BarB := LCorpB.DrumPatterns[1];
    LPk.BarA.Example.FirstFrame := LPk.FirstFrame;
    LPk.BarA.Example.EndFrame := LPk.SplitFrame;
    LPk.BarB.Example.FirstFrame := LPk.SplitFrame;
    LPk.BarB.Example.EndFrame := LPk.EndFrame;
    LPk.Weight := 0.5;
    LCorpB.TwoBarPockets[I] := LPk;
  end;

  LBlended := BlendProductionCorpora([LCorpA, LCorpB], [0.5, 0.5]);
  Check(LBlended.HasTwoBarPockets and (Length(LBlended.TwoBarPockets) >= 4) and
        (not LBlended.TwoBarPockets[0].BarA.KitUnknown) and
        (not LBlended.TwoBarPockets[0].BarB.KitUnknown),
    'Test 7a: Observed-kit two-bar pockets survive multi-window blend ahead of kit_unknown pockets');
  Check(LBlended.HasGrooveTrans,
    'Test 7a: Blended corpus preserves active-kit GrooveTrans matrix');

  { Negotiate Bass <-> Kit joint pocket across bars 0 -> 1 via Stage R2 visible bridge }
  LCorpMixed := LBlended;
  LDecCw := NegotiateBassKitBarPocket(0, -1, LCorpMixed, False, False, -1, 2026);
  Check((LDecCw.Status = nsSolved) and (LDecCw.ChosenGrooveIndex >= 0) and
        (not LCorpMixed.DrumPatterns[LDecCw.ChosenGrooveIndex].KitUnknown) and
        (LDecCw.SharedAccentSteps >= 4),
    Format('Test 7a: Bass<->Kit bridge picks active pocket gp=%d with %d shared accents (no kit_unknown leak)',
      [LDecCw.ChosenGrooveIndex, LDecCw.SharedAccentSteps]));
  LDecNext := NegotiateBassKitBarPocket(1, LDecCw.ChosenGrooveIndex, LCorpMixed, False, False, -1, 2026);
  Check((LDecNext.Status = nsSolved) and (LDecNext.ChosenGrooveIndex >= 0) and
        (not LCorpMixed.DrumPatterns[LDecNext.ChosenGrooveIndex].KitUnknown),
    'Test 7a: Next bar follows active Bass<->Kit pocket bridge cleanly');

  { 7b: Contrasting sparse Lo-Fi control: stays sparse (zero fabricated density!) }
  LCorpSparse := DefaultLearnedProductionCorpus;
  LCorpSparse.Valid := True; LCorpSparse.HasLearnedGroove := True;
  SetLength(LCorpSparse.DrumPatterns, 1);
  LP := Default(TLearnedDrumPattern);
  LP.KitUnknown := False; LP.Weight := 1.0; LP.HitCount := 2;
  LP.Steps[0, 0] := 90; LP.Steps[1, 4] := 84; { sparse 2-hit bar }
  LP.BassSteps[0] := 95; LP.BassSteps[1] := 232; LP.BassSteps[2] := 232; LP.BassSteps[3] := 232;
  LCorpSparse.DrumPatterns[0] := LP;
  LDecSparse := NegotiateBassKitBarPocket(0, -1, LCorpSparse, False, False, -1, 2026);
  Check((LDecSparse.Status = nsSolved) and (LDecSparse.ChosenGrooveIndex = 0) and
        (LDecSparse.ChosenBassMode = 'sparse_hold') and (LDecSparse.SharedAccentSteps = 1),
    'Test 7b: Sparse Lo-Fi control preserves sparse_hold and exact 1 shared accent without inflating hits');

  { 7c: Measured silent window control: keeps 0 hits and measured_silent! }
  LCorpSilent := DefaultLearnedProductionCorpus;
  LCorpSilent.Valid := True; LCorpSilent.HasLearnedGroove := True;
  SetLength(LCorpSilent.DrumPatterns, 1);
  LP := Default(TLearnedDrumPattern);
  LP.KitUnknown := False; LP.Weight := 1.0; LP.HitCount := 0; LP.SilentSteps := $FF;
  LCorpSilent.DrumPatterns[0] := LP;
  LDecSilent := NegotiateBassKitBarPocket(0, -1, LCorpSilent, False, False, -1, 2026);
  Check((LDecSilent.Status = nsSolved) and (LDecSilent.ChosenGrooveIndex = 0) and
        (LDecSilent.ChosenBassMode = 'measured_silent') and (LDecSilent.SharedAccentSteps = 0),
    'Test 7c: Measured silent window preserves measured_silent and 0 hits (zero fabrication)');
end;

procedure Test8Finding3DonorPinsAndChapterSeam;
var
  LBank2: TLearnedMotifBank;
  LProd, LProdCallPin, LProdSeam: TProductionPlan;
  LPhr: TPhrasePlan;
  LCorpus: TLearnedProductionCorpus;
  LDirs: TCompositionDirections;
  LPins: TProductionBarPins;
  LRel0, LRel1: String;
  LBundle, LBundleMiss, LBundleSoft, LBundleReq, LBundleSeamPin, LBundleSeamOpen: TReplyNegotiationBundle;
  LBundleMute, LBundleMuteLock, LBundleChild, LBundleBadChild: TReplyNegotiationBundle;
  LRep: TMotifReply;
  LDec: TReplyNegotiatedDecision;
  S, LHit0, LHit1: Integer;
  LAllEx1, LAllEx0: Boolean;
  LBehBundle: TMusicalBehaviorBundle;
  LKeepReq: TMusicalBehaviorSpec;
  I: Integer;
begin
  WriteLn('=== Test 8 (Finding 3): Exact Donor Selection (64 Seeds), Call Bar Pins, Chapter-64 Seam & Child Bundles ===');
  LCorpus := DefaultLearnedProductionCorpus;
  LBank2 := MakeLinkedMotifBank(2, 10, 4, 940, False);
  { Add a second lower-scoring linked donor in the SAME motif slot with distinct RelationId }
  LBank2.Motifs[0].ExampleCount := 2;
  LBank2.Motifs[0].Examples[1] := LBank2.Motifs[0].Examples[0];
  LBank2.Motifs[0].Examples[1].FirstFrame := 480000;
  LBank2.Motifs[0].Examples[1].EndFrame := 740000;
  LBank2.Motifs[0].Examples[1].ReplyLink.Similarity1000 := 680;
  for I := 0 to 3 do
  begin
    LBank2.Motifs[0].Examples[1].Lead.Pitch[2 + I] := 64 - I * 2;
    LBank2.Motifs[0].Examples[1].Lead.Pitch[10 + I] := 64 - I * 2;
  end;
  LRel0 := MakeSourceRelationId(mrkCallAnswer, CSourceHex, 44100, 100000, 360000, 2, 10, 4);
  LRel1 := MakeSourceRelationId(mrkCallAnswer, CSourceHex, 44100, 480000, 740000, 2, 10, 4);
  Check(LRel0 <> LRel1, 'Test 8a: Two donors in same motif slot have distinct source RelationIds');

  LProd := MakeChapterProd(pakPulse, pakPulse, False);
  LPhr := MakeChapterPhrase;
  LPhr.Phrases[0].Density := pcdLyricalHook;

  { 8a-1: Require LOWER-scoring donor (Example 1) -> exact donor across 64/64 seeds! }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := Default(TRelationshipDirective);
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := LRel1;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].StartBar := 0;
  LDirs.RelationshipDirectives[0].EndBar := 1;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        (LDec.ExampleIndex = 1) and (LDec.RequiredExampleIndex = 1) and (LDec.RelationId = LRel1),
    'Test 8a: Requiring lower-scoring RelationId selects exact donor 1 ahead of higher-scoring donor 0');
  LAllEx1 := True;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex);
    if (not LRep.Linked) or (LRep.SourceIndex <> 1) then
    begin
      LAllEx1 := False;
      Break;
    end;
  end;
  Check(LAllEx1, 'Test 8a: Required lower-scoring donor holds across all 64/64 seeds in SolveMotifReply');

  { 8a-2: Require HIGHER-scoring donor (Example 0) -> exact donor across 64/64 seeds! }
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        (LDec.ExampleIndex = 0) and (LDec.RequiredExampleIndex = 0),
    'Test 8a: Requiring higher-scoring RelationId selects exact donor 0');
  LAllEx0 := True;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex);
    if (not LRep.Linked) or (LRep.SourceIndex <> 0) then
    begin
      LAllEx0 := False;
      Break;
    end;
  end;
  Check(LAllEx0, 'Test 8a: Required higher-scoring donor holds across all 64/64 seeds in SolveMotifReply');

  { 8a-3: Unlocked negotiation keeps BOTH donors open across seeds }
  LDirs := DefaultCompositionDirections;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        (LDec.RequiredExampleIndex = -1) and (Length(LDec.AvailableDonorRelIds) = 2),
    'Test 8a: Unlocked negotiation leaves RequiredExampleIndex=-1 and reports both donors');
  LHit0 := 0; LHit1 := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex);
    if LRep.Linked then
    begin
      if LRep.SourceIndex = 0 then Inc(LHit0)
      else if LRep.SourceIndex = 1 then Inc(LHit1);
    end;
  end;
  Check((LHit0 > 0) and (LHit1 > 0),
    Format('Test 8a: Unlocked SolveMotifReply keeps both donors open across seeds (ex0=%d, ex1=%d)', [LHit0, LHit1]));

  { 8b: Missing required RelationId fails loudly with nsProvenContradiction }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := Default(TRelationshipDirective);
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := 'rel_missing_999';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].StartBar := 0;
  LDirs.RelationshipDirectives[0].EndBar := 1;
  LBundleMiss := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleMiss.Status = nsProvenContradiction) and (Pos('rel_missing_999', LBundleMiss.ConflictDetail) > 0),
    'Test 8b: Missing required RelationId returns nsProvenContradiction naming the missing ID');

  { 8c: Pinned CALL bar 0 = arc_drop while Answer bar 1 is open }
  LProdCallPin := MakeChapterProd(pakDrop, pakPulse, False);
  LProdCallPin.Bars[0].Pinned := True;
  SetLength(LPins, 1);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 0;
  LPins[0].ArcToken := 'arc_drop';

  LDirs := DefaultCompositionDirections;
  LBundleSoft := NegotiatePhraseArrangementReplies(0, LProdCallPin, LPhr, LBank2, LCorpus, LPins, LDirs, 16, 2026);
  Check((LBundleSoft.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundleSoft, 0, LDec) and
        (LDec.ReplyIntent = mriAuto) and LDec.YieldedToPin,
    'Test 8c: Pinned CALL bar 0 arc_drop yields cleanly on soft preference (no broken link request)');

  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := Default(TRelationshipDirective);
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].StartBar := 0;
  LDirs.RelationshipDirectives[0].EndBar := 1;
  LBundleReq := NegotiatePhraseArrangementReplies(0, LProdCallPin, LPhr, LBank2, LCorpus, LPins, LDirs, 16, 2026);
  Check(LBundleReq.Status = nsProvenContradiction,
    'Test 8c: Pinned CALL bar 0 arc_drop + required answer returns nsProvenContradiction BEFORE PlanMotifReplies');

  { 8d: Bar-64 chapter seam global phrase (32) and global bar (64..65) addressing }
  LProdSeam := MakeChapterProd(pakPulse, pakDrop, False);
  SetLength(LPins, 1);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 65; { global answer bar 65 }
  LPins[0].ArcToken := 'arc_drop';

  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := Default(TRelationshipDirective);
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := LRel1;
  LDirs.RelationshipDirectives[0].PhraseIndex := 32; { 64 div 2 }
  LDirs.RelationshipDirectives[0].StartBar := 64;
  LDirs.RelationshipDirectives[0].EndBar := 65;
  LBundleSeamPin := NegotiatePhraseArrangementReplies(64, LProdSeam, LPhr, LBank2, LCorpus, LPins, LDirs, 66 * 8, 2026);
  Check(LBundleSeamPin.Status = nsProvenContradiction,
    'Test 8d: Bar-64 chapter seam honors global pin on bar 65 against global phrase 32 requirement');

  LBundleSeamOpen := NegotiatePhraseArrangementReplies(64, LProdSeam, LPhr, LBank2, LCorpus, nil, LDirs, 66 * 8, 2026);
  Check((LBundleSeamOpen.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundleSeamOpen, 0, LDec) and
        (LDec.GlobalPhraseIndex = 32) and (LDec.GlobalCallBar = 64) and (LDec.GlobalAnswerBar = 65) and
        (LDec.RequiredExampleIndex = 1) and LDec.OpenedAnswerBar,
    'Test 8d: Bar-64 chapter seam opens unlocked global bar 65 and preserves exact donor 1 on global phrase 32');

  { 8e: Explicit wcsMute vs hard lock + saved child BehaviorBundleText }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := Default(TRelationshipDirective);
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsMute;
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].StartBar := 0;
  LDirs.RelationshipDirectives[0].EndBar := 1;
  LBundleMute := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleMute.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundleMute, 0, LDec) and
        LDec.BridgeMuted and (LDec.ReplyIntent = mriMuteBridge),
    'Test 8e: wcsMute mutes soft bridge preference cleanly with ReplyIntent=mriMuteBridge');

  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[1] := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[1].Strength := wcsRequire;
  LBundleMuteLock := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleMuteLock.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundleMuteLock, 0, LDec) and
        (LDec.ReplyIntent = mriRequireLinked),
    'Test 8e: Hard operator require survives wcsMute on the same bridge');

  LBehBundle := Default(TMusicalBehaviorBundle);
  LBehBundle.Version := MusicalBehaviorFormatVersion;
  LBehBundle.BundleId := 'kept_child_discovery_1';
  LKeepReq := BehaviorRequirement('kept_req_link', 'Kept child discovery requires linked answer',
    rkRequireCandidate, mgpPhrase, mepReturnWindow, 'lead', 'linked',
    'Kept discovery from parent take', roChildDiscovery, '');
  SetLength(LBehBundle.Behaviors, 1);
  LBehBundle.Behaviors[0] := LKeepReq;
  LDirs := DefaultCompositionDirections;
  LDirs.BehaviorBundleText := EncodeBehaviorBundleText(LBehBundle);
  LBundleChild := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundleChild.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundleChild, 0, LDec) and
        (LDec.ReplyIntent in [mriPreferLinked, mriRequireLinked]),
    'Test 8e: Saved child BehaviorBundleText decodes and executes inside SolveNegotiatedGraphs');

  LDirs.BehaviorBundleText := 'NOT_A_VALID_BEHAVIOR_BUNDLE';
  LBundleBadChild := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check(LBundleBadChild.Status = nsInvalidWiring,
    'Test 8e: Corrupt child BehaviorBundleText fails loudly with nsInvalidWiring');
end;

procedure Test9Finding6MixedPerBarProductionRetries;
var
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LOrch: TProductionOrchestrationConfig;
  LPins: TProductionBarPins;
  LBreath, LClimax: array of Boolean;
  LReqs: TProductionReplyArcRequests;
  LPlan: TProductionPlan;
begin
  WriteLn('=== Test 9 (Finding 6): Independent Per-Bar Mixed Alternative Search in RefineProductionPlanWithPhraseSignals ===');
  LProf := Default(TAcousticProfile);
  LCorpus := DefaultLearnedProductionCorpus;
  LOrch := Default(TProductionOrchestrationConfig);
  { Pin Bar 0 = arc_intro and Bar 3 = arc_drop:
    - Bar 1 AllowedArcs = [pakPeak (illegal after intro!), pakLift (legal after intro!)]
    - Bar 2 AllowedArcs = [pakPeak (legal before drop!), pakLift (illegal before drop!)]
    Lockstep K=0 (peak, peak) and lockstep K=1 (lift, lift) BOTH FAIL.
    Only mixed (Bar 1 = index 1 = lift, Bar 2 = index 0 = peak) succeeds! }
  SetLength(LPins, 2);
  LPins[0] := Default(TProductionBarPin); LPins[0].BarIndex := 0; LPins[0].ArcToken := 'arc_intro';
  LPins[1] := Default(TProductionBarPin); LPins[1].BarIndex := 3; LPins[1].ArcToken := 'arc_drop';

  SetLength(LBreath, 4);
  SetLength(LClimax, 4);
  SetLength(LReqs, 2);
  LReqs[0] := Default(TProductionReplyArcRequest);
  LReqs[0].BarIndex := 1;
  LReqs[0].PreferredArc := pakPeak;
  SetLength(LReqs[0].AllowedArcs, 2);
  LReqs[0].AllowedArcs[0] := pakPeak;
  LReqs[0].AllowedArcs[1] := pakLift;

  LReqs[1] := Default(TProductionReplyArcRequest);
  LReqs[1].BarIndex := 2;
  LReqs[1].PreferredArc := pakPeak;
  SetLength(LReqs[1].AllowedArcs, 2);
  LReqs[1].AllowedArcs[0] := pakPeak;
  LReqs[1].AllowedArcs[1] := pakLift;

  LPlan := RefineProductionPlanWithPhraseSignals(
    4, LProf, 2026, LPins, LCorpus, LOrch, False, LBreath, LClimax, LReqs);
  Check(LPlan.Solved and (Length(LPlan.Bars) = 4) and
        (LPlan.Bars[0].Arc = pakIntro) and (LPlan.Bars[1].Arc = pakLift) and
        (LPlan.Bars[2].Arc = pakPeak) and (LPlan.Bars[3].Arc = pakDrop),
    'Test 9: Bounded independent per-bar search finds legal mixed combination (intro -> lift -> peak -> drop) when lockstep K=0 and K=1 both fail');
end;

procedure Test10Findings1And2HardLockAndScope;
var
  LBank: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhrase: TPhrasePlan;
  LCorpus: TLearnedProductionCorpus;
  LDirs: TCompositionDirections;
  LBundle: TReplyNegotiationBundle;
  LDec: TReplyNegotiatedDecision;
  I: Integer;
begin
  WriteLn('=== Test 10 (Findings 1 & 2): Hard Lock Survival Over Mute, Non-Overlapping Cell Scope & Wrong Role/Phrase ===');
  LBank := MakeLinkedMotifBank(0, 12, 4, 880, True);
  LProd := Default(TProductionPlan);
  LProd.Enabled := True;
  LProd.Solved := True;
  LProd.BarCount := 8;
  SetLength(LProd.Bars, 8);
  for I := 0 to 7 do
  begin
    LProd.Bars[I] := Default(TProductionBarPlan);
    LProd.Bars[I].BarIndex := I;
    LProd.Bars[I].Arc := pakPulse;
    LProd.Bars[I].ArcToken := ProductionArcToken(pakPulse);
  end;
  LPhrase := Default(TPhrasePlan);
  LPhrase.Enabled := True;
  LPhrase.Solved := True;
  LPhrase.PhraseCount := 4;
  SetLength(LPhrase.Phrases, 4);
  for I := 0 to 3 do
  begin
    LPhrase.Phrases[I] := Default(TPhraseCellPlan);
    LPhrase.Phrases[I].PhraseIndex := I;
    LPhrase.Phrases[I].StartBar := I * 2;
    LPhrase.Phrases[I].EndBar := I * 2 + 1;
    LPhrase.Phrases[I].Role := prLearnedMotif;
    LPhrase.Phrases[I].Density := pcdSparseSing;
    LPhrase.Phrases[I].MotifSlot := 0;
  end;
  LCorpus := DefaultLearnedProductionCorpus;

  { 10a. require + mute in order -> hard requirement survives soft mute }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].PhraseIndex := 3;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[1] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[1].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[1].Strength := wcsMute;
  LDirs.RelationshipDirectives[1].PhraseIndex := 3;
  LDirs.RelationshipDirectives[1].RoleName := 'lead';

  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LBank, LCorpus, nil, LDirs, 64, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 3, LDec) and
        (LDec.ReplyIntent = mriRequireLinked) and LDec.RequiredByOperator and LDec.ExplicitlyTargetedByOperator,
    'Test 10a: require followed by mute preserves mriRequireLinked on phrase 3');
  Check(FindNegotiatedReplyForPhrase(LBundle, 1, LDec) and (not LDec.ExplicitlyTargetedByOperator),
    'Test 10a: untargeted phrase 1 has ExplicitlyTargetedByOperator=False');

  { 10b. mute + require reversed order -> hard requirement STILL survives soft mute }
  LDirs.RelationshipDirectives[0].Strength := wcsMute;
  LDirs.RelationshipDirectives[1].Strength := wcsRequire;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LBank, LCorpus, nil, LDirs, 64, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 3, LDec) and
        (LDec.ReplyIntent = mriRequireLinked) and LDec.RequiredByOperator,
    'Test 10b: mute followed by require preserves mriRequireLinked on phrase 3');

  { 10c. Non-overlapping cell scope (cells 48..48 vs answer at 60..63) does NOT target phrase 3 }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsMute;
  LDirs.RelationshipDirectives[0].PhraseIndex := 3;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].HasCellBounds := True;
  LDirs.RelationshipDirectives[0].StartCell := 48;
  LDirs.RelationshipDirectives[0].EndCell := 48;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LBank, LCorpus, nil, LDirs, 64, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 3, LDec) and
        (not LDec.ExplicitlyTargetedByOperator) and (LDec.ReplyIntent = mriPreferLinked),
    'Test 10c: mute cells 48..48 does not target answer at cells 60..63');

  { 10d. Wrong role (require bass) fails loudly }
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RoleName := 'bass';
  LDirs.RelationshipDirectives[0].HasCellBounds := False;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LBank, LCorpus, nil, LDirs, 64, 2026);
  Check(LBundle.Status = nsProvenContradiction,
    'Test 10d: require bass answer fails loudly with nsProvenContradiction');

  { 10e. Out-of-range phrase 99 + missing relation fails loudly }
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 99;
  LDirs.RelationshipDirectives[0].RelationId := 'missing';
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LBank, LCorpus, nil, LDirs, 64, 2026);
  Check(LBundle.Status = nsProvenContradiction,
    'Test 10e: require lead phrase 99 relation "missing" fails loudly with nsProvenContradiction');
end;

procedure Test11Finding3RealStreamReperform;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LBank: TLearnedMotifBank;
  LOpts: TInstrumentalStreamOptions;
  LLogCol, LPerfOrig, LPerfRe, LPerfMuted: TChunkCollector;
  LProd: TProductionPlan;
  LPhr, LPhrMuted: TPhrasePlan;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  I, C, K, LOrigMatch, LOrigLeadAttacks, LMutedDiffs, LTotalReCells: Integer;
  LOrigFrames, LReFrames, LMutedFrames: Int64;
  function SameLeadCell(const A, B: TMusicDecisionCell): Boolean;
  var
    TI: Integer;
  begin
    Result := (A.FrameCount = B.FrameCount) and
      (Length(A.Parts) > 2) and (Length(B.Parts) > 2) and
      (A.Parts[2].Action = B.Parts[2].Action) and
      (Length(A.Parts[2].Tones) = Length(B.Parts[2].Tones));
    if not Result then Exit;
    for TI := 0 to High(A.Parts[2].Tones) do
      if (A.Parts[2].Tones[TI].Pitch <> B.Parts[2].Tones[TI].Pitch) or
         (A.Parts[2].Tones[TI].Velocity <> B.Parts[2].Tones[TI].Velocity) then
        Exit(False);
  end;
begin
  WriteLn('=== Test 11 (Finding 3): ReperformLogicalJournalWithPlans Matches Live Performer & Mutes Cleanly ===');
  LBank := MakeLinkedMotifBank(0, 12, 4, 900, True);
  LStarter := TInstrumentalStarter.Create;
  LGraph := MakeMixGraph;
  LLogCol := TChunkCollector.Create;
  LPerfOrig := TChunkCollector.Create;
  LPerfRe := TChunkCollector.Create;
  LPerfMuted := TChunkCollector.Create;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 4);
    LOpts.TempoMicroseconds := 250000;
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 4040;
    LOpts.EnableProductionGraph := True;
    LOpts.LearnedMotifs := CopyLearnedMotifBank(LBank);
    LOpts.MatchPhraseBacking := True;
    LOpts.HarmonicClashGuard := True;
    SetLength(LOpts.PhrasePins, 2);
    for I := 0 to 1 do
    begin
      LOpts.PhrasePins[I] := Default(TPhrasePin);
      LOpts.PhrasePins[I].PhraseIndex := I;
      LOpts.PhrasePins[I].RoleToken := 'phr_learned_motif';
      LOpts.PhrasePins[I].DensityToken := 'cd_lyrical_hook';
    end;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel, LLogCol.Sink);
    LStream.SetPerformedDecisionSink(LPerfOrig.Sink);
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;

    LProd := LStream.CopyProductionPlan;
    LPhr := LStream.CopyPhrasePlan;
    LOrigFrames := 0;
    for C := 0 to High(LPerfOrig.FChunks) do
      for K := 0 to High(LPerfOrig.FChunks[C].Cells) do
        Inc(LOrigFrames, LPerfOrig.FChunks[C].Cells[K].FrameCount);

    ReperformLogicalJournalWithPlans(LLogCol.FChunks, LStream.TotalCells, CSr,
      LOpts, LProd, LPhr, LPerfRe.Sink);
    LReFrames := 0;
    LTotalReCells := 0;
    for C := 0 to High(LPerfRe.FChunks) do
      for K := 0 to High(LPerfRe.FChunks[C].Cells) do
      begin
        Inc(LReFrames, LPerfRe.FChunks[C].Cells[K].FrameCount);
        Inc(LTotalReCells);
      end;

    Check((LOrigFrames > 0) and (LReFrames = LOrigFrames),
      Format('Test 11a: ReperformLogicalJournalWithPlans preserves exact total frame clock (%d == %d)',
        [LReFrames, LOrigFrames]));
    Check((Length(LPerfOrig.FChunks) = Length(LPerfRe.FChunks)) and (LTotalReCells > 0),
      Format('Test 11a: Reperformed cell count matches live stream (%d chunks)', [Length(LPerfRe.FChunks)]));
    LOrigMatch := 0;
    LOrigLeadAttacks := 0;
    for C := 0 to Min(High(LPerfOrig.FChunks), High(LPerfRe.FChunks)) do
      for K := 0 to Min(High(LPerfOrig.FChunks[C].Cells), High(LPerfRe.FChunks[C].Cells)) do
      begin
        if (Length(LPerfOrig.FChunks[C].Cells[K].Parts) > 2) and
           (LPerfOrig.FChunks[C].Cells[K].Parts[2].Action = caAttack) then
          Inc(LOrigLeadAttacks);
        if SameLeadCell(LPerfOrig.FChunks[C].Cells[K], LPerfRe.FChunks[C].Cells[K]) then
          Inc(LOrigMatch);
      end;
    Check((LOrigLeadAttacks > 0) and (LOrigMatch = LTotalReCells),
      Format('Test 11a: Reperformed Lead cells match live stream 1:1 (%d/%d cells, %d attacks)',
        [LOrigMatch, LTotalReCells, LOrigLeadAttacks]));

    { Now mute phrase replies via SolveMotifReply(..., mriMuteBridge) and reperform }
    LPhrMuted := LPhr;
    LPhrMuted.Phrases := Copy(LPhr.Phrases);
    for I := 0 to High(LPhrMuted.Phrases) do
      if LPhrMuted.Phrases[I].Reply.Linked and (LPhrMuted.Phrases[I].MotifSlot >= 0) then
        LPhrMuted.Phrases[I].Reply := SolveMotifReply(
          LBank.Motifs[LPhrMuted.Phrases[I].MotifSlot], [0..15], rmExplore,
          Cardinal(4040 xor ((I + 1) * 7919)), [], 16, True, mriMuteBridge, -1, -1);
    ReperformLogicalJournalWithPlans(LLogCol.FChunks, LStream.TotalCells, CSr,
      LOpts, LProd, LPhrMuted, LPerfMuted.Sink);
    LMutedFrames := 0;
    LMutedDiffs := 0;
    for C := 0 to High(LPerfMuted.FChunks) do
      for K := 0 to High(LPerfMuted.FChunks[C].Cells) do
        Inc(LMutedFrames, LPerfMuted.FChunks[C].Cells[K].FrameCount);
    for C := 0 to Min(High(LPerfOrig.FChunks), High(LPerfMuted.FChunks)) do
      for K := 0 to Min(High(LPerfOrig.FChunks[C].Cells), High(LPerfMuted.FChunks[C].Cells)) do
        if not SameLeadCell(LPerfOrig.FChunks[C].Cells[K], LPerfMuted.FChunks[C].Cells[K]) then
          Inc(LMutedDiffs);
    Check(LMutedFrames = LOrigFrames,
      'Test 11b: Muted re-performance preserves exact frame clock');
    Check(LMutedDiffs > 0,
      Format('Test 11b: Muted re-performance alters Lead via real performer (%d changed cells)', [LMutedDiffs]));
  finally
    LStream.Free;
    LPerfMuted.Free;
    LPerfRe.Free;
    LPerfOrig.Free;
    LLogCol.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure Test12Findings4And5KeepDiscoveryAndDonorExclusions;
var
  LBank2, LBankOther: TLearnedMotifBank;
  LProd, LProdPinDrop: TProductionPlan;
  LPhr: TPhrasePlan;
  LCorpus: TLearnedProductionCorpus;
  LPins: TProductionBarPins;
  LDirs: TCompositionDirections;
  LBundle: TReplyNegotiationBundle;
  LDec: TReplyNegotiatedDecision;
  LRep: TMotifReply;
  LRel0, LRel1, LRelOther: String;
  LBehBundle: TMusicalBehaviorBundle;
  LScope: TBehaviorScope;
  LKeepSpec: TMusicalBehaviorSpec;
  I, J, S, LChildVotes, LOpVotes, LForbHits, LOtherHits, LLinkedHits: Integer;
begin
  WriteLn('=== Test 12 (Findings 4 & 5): Single-Vote Scoped Keep Discovery & 64-Seed Exact Donor Exclusions ===');
  LCorpus := DefaultLearnedProductionCorpus;
  LBank2 := MakeLinkedMotifBank(2, 10, 4, 940, False);
  LBank2.Motifs[0].ExampleCount := 2;
  LBank2.Motifs[0].Examples[1] := LBank2.Motifs[0].Examples[0];
  LBank2.Motifs[0].Examples[1].FirstFrame := 480000;
  LBank2.Motifs[0].Examples[1].EndFrame := 740000;
  LBank2.Motifs[0].Examples[1].ReplyLink.Similarity1000 := 680;
  for I := 0 to 3 do
  begin
    LBank2.Motifs[0].Examples[1].Lead.Pitch[2 + I] := 64 - I * 2;
    LBank2.Motifs[0].Examples[1].Lead.Pitch[10 + I] := 64 - I * 2;
  end;
  LRel0 := MakeSourceRelationId(mrkCallAnswer, CSourceHex, 44100, 100000, 360000, 2, 10, 4);
  LRel1 := MakeSourceRelationId(mrkCallAnswer, CSourceHex, 44100, 480000, 740000, 2, 10, 4);

  { Different-source bank for cross-recording leak check }
  LBankOther := MakeLinkedMotifBank(2, 10, 4, 820, False);
  LBankOther.Motifs[0].Examples[0].SourceId := 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
  LRelOther := MakeSourceRelationId(mrkCallAnswer,
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc', 44100, 100000, 360000, 2, 10, 4);
  Check(LRelOther <> LRel0, 'Test 12: Distinct recording produces distinct RelationId');

  LProd := MakeChapterProd(pakPulse, pakPulse, False);
  LPhr := MakeChapterPhrase;
  LPhr.Phrases[0].Density := pcdLyricalHook;

  { 12a (Finding 4): Single kept_discovery casts EXACTLY ONE roChildDiscovery vote
    and ZERO roOperatorDirection op_prefer_answer votes! }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsPrefer;
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].Weight := 6;
  LDirs.RelationshipDirectives[0].Origin := 'kept_discovery';
  LDirs.RelationshipDirectives[0].LabelText := 'Kept child answer preference';

  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec),
    'Test 12a: Single kept_discovery solves cleanly');
  LChildVotes := 0;
  LOpVotes := 0;
  for J := 0 to High(LDec.Trace.FinalEvaluation.Candidates) do
    if LDec.Trace.FinalEvaluation.Candidates[J].CandidateKey = 'linked' then
      for I := 0 to High(LDec.Trace.FinalEvaluation.Candidates[J].Contributions) do
      begin
        if LDec.Trace.FinalEvaluation.Candidates[J].Contributions[I].Origin = roChildDiscovery then Inc(LChildVotes);
        if LDec.Trace.FinalEvaluation.Candidates[J].Contributions[I].Origin = roOperatorDirection then Inc(LOpVotes);
      end;
  Check((LChildVotes = 1) and (LOpVotes = 0),
    Format('Test 12a: Single kept_discovery casts exactly 1 child vote and 0 operator votes (child=%d, op=%d)',
      [LChildVotes, LOpVotes]));

  { 12b (Finding 4): Phrase-3 locked child discovery (and scoped/legacy bundle)
    MUST NOT cause contradiction on unrelated Phrase-0 pinned arc_drop OR different source! }
  LProdPinDrop := MakeChapterProd(pakPulse, pakDrop, True);
  SetLength(LPins, 1);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 1;
  LPins[0].ArcToken := 'arc_drop';

  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 3;
  LDirs.RelationshipDirectives[0].Origin := 'kept_discovery';

  { Also attach a scoped behavior bundle locked to Phrase 3 + LRel0 }
  LBehBundle := Default(TMusicalBehaviorBundle);
  LBehBundle.Version := MusicalBehaviorFormatVersion;
  LBehBundle.BundleId := 'user_scoped_child';
  LScope := ScopePhrase(3);
  LScope.HasRelationId := True;
  LScope.RelationId := LRel0;
  LKeepSpec := BehaviorDuring('scoped_p3_lock',
    BehaviorRequirement('p3_lock', 'Phrase 3 child lock',
      rkRequireCandidate, mgpPhrase, mepReturnWindow, 'lead', 'linked',
      'Kept child discovery lock (' + LRel0 + ')', roChildDiscovery, 'br_reply_template'),
    LScope);
  SetLength(LBehBundle.Behaviors, 1);
  LBehBundle.Behaviors[0] := LKeepSpec;
  LDirs.BehaviorBundleText := EncodeBehaviorBundleText(LBehBundle);

  LBundle := NegotiatePhraseArrangementReplies(0, LProdPinDrop, LPhr, LBank2, LCorpus, LPins, LDirs, 16, 2026);
  Check(LBundle.Status = nsSolved,
    'Test 12b: Phrase-3 locked child discovery + scoped bundle does NOT constrain unrelated Phrase-0 pinned arc_drop');

  { Different recording with Phrase 0 unlocked + legacy kept:<LRel0> bundle: zero child votes! }
  LDirs.RelationshipDirectives[0].PhraseIndex := -1;
  LDirs.RelationshipDirectives[0].Strength := wcsPrefer;
  LBehBundle.Behaviors[0] := BehaviorAtom('kept_pref_0', 'Legacy kept pref',
    mgpPhrase, mepReturnWindow, 'lead', 'linked', 2400, 'kept:' + LRel0, roChildDiscovery, '', 'br_reply_template');
  LDirs.BehaviorBundleText := EncodeBehaviorBundleText(LBehBundle);
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBankOther, LCorpus, nil, LDirs, 16, 2026);
  LChildVotes := 0;
  if FindNegotiatedReplyForPhrase(LBundle, 0, LDec) then
    for J := 0 to High(LDec.Trace.FinalEvaluation.Candidates) do
      for I := 0 to High(LDec.Trace.FinalEvaluation.Candidates[J].Contributions) do
        if LDec.Trace.FinalEvaluation.Candidates[J].Contributions[I].Origin = roChildDiscovery then Inc(LChildVotes);
  Check((LBundle.Status = nsSolved) and (LChildVotes = 0),
    Format('Test 12b: Different-source recording receives 0 child votes from unrelated RelationId (child=%d)', [LChildVotes]));

  { Matching Phrase 0 + matching LRel0 + locked child discovery + pinned arc_drop -> honest contradiction! }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].Origin := 'kept_discovery';
  LBundle := NegotiatePhraseArrangementReplies(0, LProdPinDrop, LPhr, LBank2, LCorpus, LPins, LDirs, 16, 2026);
  Check(LBundle.Status = nsProvenContradiction,
    'Test 12b: Matching Phrase-0 locked child discovery honestly conflicts with pinned arc_drop');

  { Matching locked child discovery survives soft operator mute! }
  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[1] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[1].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[1].Strength := wcsMute;
  LDirs.RelationshipDirectives[1].RoleName := 'lead';
  LDirs.RelationshipDirectives[1].PhraseIndex := 0;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        (LDec.ReplyIntent = mriRequireLinked),
    'Test 12b: Saved child lock survives soft operator mute');

  { 12c (Finding 5): 64-seed exact donor exclusions in SolveMotifReply! }
  { Forbid donor 1 -> 0/64 donor 1, 64/64 donor 0! }
  LDirs := DefaultCompositionDirections;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsForbid;
  LDirs.RelationshipDirectives[0].RelationId := LRel1;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        ((LDec.ForbiddenExamplesMask and 2) <> 0) and LDec.ExplicitlyTargetedByOperator,
    'Test 12c: Forbid donor 1 records ForbiddenExamplesMask bit 1 and ExplicitlyTargetedByOperator');
  LForbHits := 0; LOtherHits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex,
      LDec.ForbiddenExamplesMask);
    if LRep.Linked and (LRep.SourceIndex = 1) then Inc(LForbHits)
    else if LRep.Linked and (LRep.SourceIndex = 0) then Inc(LOtherHits);
  end;
  Check((LForbHits = 0) and (LOtherHits = 64),
    Format('Test 12c: Forbidding donor 1 gives 0/64 donor 1 and 64/64 donor 0 (forb=%d, other=%d)',
      [LForbHits, LOtherHits]));

  { Forbid donor 0 -> 0/64 donor 0, 64/64 donor 1! }
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        ((LDec.ForbiddenExamplesMask and 1) <> 0),
    'Test 12c: Forbid donor 0 records ForbiddenExamplesMask bit 0');
  LForbHits := 0; LOtherHits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex,
      LDec.ForbiddenExamplesMask);
    if LRep.Linked and (LRep.SourceIndex = 0) then Inc(LForbHits)
    else if LRep.Linked and (LRep.SourceIndex = 1) then Inc(LOtherHits);
  end;
  Check((LForbHits = 0) and (LOtherHits = 64),
    Format('Test 12c: Forbidding donor 0 gives 0/64 donor 0 and 64/64 donor 1 (forb=%d, other=%d)',
      [LForbHits, LOtherHits]));

  { Forbid BOTH donors -> mriForbidLinked, 0/64 linked; plus require -> nsProvenContradiction! }
  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[1] := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[1].RelationId := LRel1;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBundle.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBundle, 0, LDec) and
        (LDec.ReplyIntent = mriForbidLinked) and (LDec.ForbiddenExamplesMask = 3),
    'Test 12c: Forbidding all donors yields mriForbidLinked with mask=3');
  LLinkedHits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S * 131),
      [], 16, True, LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex,
      LDec.ForbiddenExamplesMask);
    if LRep.Linked then Inc(LLinkedHits);
  end;
  Check(LLinkedHits = 0, Format('Test 12c: Forbidding all donors plays 0/64 linked replies (%d)', [LLinkedHits]));

  { Require + Forbid same donor -> nsProvenContradiction! }
  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsRequire;
  LDirs.RelationshipDirectives[0].RelationId := LRel0;
  LDirs.RelationshipDirectives[0].RoleName := 'lead';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[1] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[1].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[1].Strength := wcsForbid;
  LDirs.RelationshipDirectives[1].RelationId := LRel0;
  LDirs.RelationshipDirectives[1].RoleName := 'lead';
  LDirs.RelationshipDirectives[1].PhraseIndex := 0;
  LBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check(LBundle.Status = nsProvenContradiction,
    'Test 12c: Requiring and forbidding the same donor returns nsProvenContradiction');
end;

procedure Test13Finding6LiveRecordedPockets;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCorp: TLearnedProductionCorpus;
  LP: TLearnedDrumPattern;
  LProd: TProductionPlan;
  LPockets: TBassKitPocketDecisions;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  I, S: Integer;
  LAllMatchProd, LAllHaveAlts: Boolean;
begin
  WriteLn('=== Test 13 (Finding 6c): Live TInstrumentalMusicStream Records Bass<->Kit Pockets Agreeing 1:1 with Production Plan ===');
  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 16;
  LCorp.HasLearnedGroove := True;
  LCorp.HasGrooveTrans := True;
  SetLength(LCorp.DrumPatterns, 2);

  LP := Default(TLearnedDrumPattern);
  LP.KitUnknown := False; LP.IsFill := False; LP.Weight := 0.55; LP.HitCount := 8;
  LP.Steps[0, 0] := 120; LP.Steps[0, 4] := 115;
  LP.Steps[1, 2] := 112; LP.Steps[1, 6] := 110;
  LP.Steps[2, 0] := 95; LP.Steps[2, 2] := 95; LP.Steps[2, 4] := 95; LP.Steps[2, 6] := 95;
  for S := 0 to 7 do LP.BassSteps[S] := 100;
  LP.Example.SourceId := CSourceHex; LP.Example.SampleRate := CSr;
  LP.Example.FirstFrame := 0; LP.Example.EndFrame := CSr * 2;
  LCorp.DrumPatterns[0] := LP;

  LP.Weight := 0.45; LP.HitCount := 10;
  LP.Steps[0, 2] := 112; LP.Steps[0, 6] := 108;
  LP.Example.FirstFrame := CSr * 2; LP.Example.EndFrame := CSr * 4;
  LCorp.DrumPatterns[1] := LP;
  LCorp.GrooveTrans[0, 1] := 0.85;
  LCorp.GrooveTrans[1, 0] := 0.85;
  LCorp.GrooveTrans[0, 0] := 0.15;
  LCorp.GrooveTrans[1, 1] := 0.15;

  LStarter := TInstrumentalStarter.Create;
  LGraph := MakeMixGraph;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 4);
    LOpts.TempoMicroseconds := 250000;
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 4040;
    LOpts.EnableProductionGraph := True;
    LOpts.LearnedProduction := LCorp;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel);
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;

    LProd := LStream.CopyProductionPlan;
    LPockets := LStream.CopyRecordedPockets;
    Check(Length(LPockets) > 0,
      Format('Test 13a: Live stream records per-bar Bass<->Kit pocket decisions (%d bars)', [Length(LPockets)]));
    LAllMatchProd := Length(LPockets) > 0;
    LAllHaveAlts := Length(LPockets) > 0;
    for I := 0 to High(LPockets) do
    begin
      if (LPockets[I].Status <> nsSolved) or
         (LPockets[I].BarIndex < 0) or (LPockets[I].BarIndex > High(LProd.Bars)) or
         (LPockets[I].ChosenGrooveIndex <> LProd.Bars[LPockets[I].BarIndex].GroovePatternIndex) then
        LAllMatchProd := False;
      if Length(LPockets[I].KitTrace.FinalEvaluation.Candidates) = 0 then
        LAllHaveAlts := False;
    end;
    Check(LAllMatchProd,
      'Test 13b: Every recorded runtime Bass<->Kit pocket agrees 1:1 with production_graph.bars[].GroovePatternIndex');
    Check(LAllHaveAlts,
      'Test 13c: Every recorded runtime Bass<->Kit pocket retains its legal alternatives and trace');
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure Test14PhaseB1B2PreSelectionScopeAndCanonicalPrefs;
var
  LBank2: TLearnedMotifBank;
  LProd, LProdDrop: TProductionPlan;
  LPhr: TPhrasePlan;
  LCorpus: TLearnedProductionCorpus;
  LDirs: TCompositionDirections;
  LCtrlBun, LBunA, LBunB, LBunSwapA, LBunSwapB, LBunBack, LBunBlank: TReplyNegotiationBundle;
  LCtrlDec, LDecA, LDecB, LDecSwapA, LDecSwapB, LDecBack: TReplyNegotiatedDecision;
  LRel0, LRel1: String;
  LDir: TRelationshipDirective;
  LRep: TMotifReply;
  S, LCtrlOther, LOutForbOther, LOutPrefOther, LOutKeptOther: Integer;
  LA0Hits, LB0Hits, LSwapA1Hits, LSwapB1Hits, LBack1Hits: Integer;
begin
  WriteLn('=== Test 14 (Phase B1+B2): Pre-Selection Scope Filtering, Permutation Independence & Reversible Backtracking ===');
  LBank2 := MakeLinkedMotifBank(4, 12, 3, 820);
  LBank2.Motifs[0].ExampleCount := 2;
  LBank2.Motifs[0].Examples[1] := LBank2.Motifs[0].Examples[0];
  LBank2.Motifs[0].Examples[1].FirstFrame := 600000;
  LBank2.Motifs[0].Examples[1].EndFrame := 860000;
  LBank2.Motifs[0].Examples[1].ReplyLink.Similarity1000 := 700;

  LProd := MakeChapterProd(pakPulse, pakPulse, False);
  LProdDrop := MakeChapterProd(pakPulse, pakDrop, True);
  LPhr := MakeChapterPhrase;
  LCorpus := DefaultLearnedProductionCorpus;
  LDirs := DefaultCompositionDirections;

  LCtrlBun := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LCtrlBun.Status = nsSolved) and FindNegotiatedReplyForPhrase(LCtrlBun, 0, LCtrlDec) and
        (Length(LCtrlDec.AvailableDonorRelIds) = 2),
    'Test 14: Two-donor control baseline solved with 2 eligible donors');
  LRel0 := LCtrlDec.AvailableDonorRelIds[0];
  LRel1 := LCtrlDec.AvailableDonorRelIds[1];
  LCtrlOther := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LCtrlDec.ReplyIntent, LCtrlDec.RequiredExampleIndex, LCtrlDec.PreferredExampleIndex,
      LCtrlDec.ForbiddenExamplesMask, LCtrlDec.DonorPreferenceWeights);
    if (LRep.SourceIndex <> 0) and LRep.Linked then Inc(LCtrlOther);
  end;

  { B1a: Out-of-window forbid on donor 0 (cells 0..0 vs answer 12..14) must match control 1:1 }
  LDir := DefaultRelationshipDirective;
  LDir.Kind := rdkAnswerReturn;
  LDir.Strength := wcsForbid;
  LDir.PhraseIndex := 0;
  LDir.HasCellBounds := True;
  LDir.StartCell := 0;
  LDir.EndCell := 0;
  LDir.RelationId := LRel0;
  SetLength(LDirs.RelationshipDirectives, 1);
  LDirs.RelationshipDirectives[0] := LDir;
  LBunA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunA.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunA, 0, LDecA) and
        (LDecA.ForbiddenExamplesMask = 0) and (not LDecA.ExplicitlyTargetedByOperator) and
        (LDecA.ExampleIndex = LCtrlDec.ExampleIndex),
    'Test 14a (B1): Out-of-window forbid does not mutate mask, targeting, or selected donor');
  LOutForbOther := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecA.ReplyIntent, LDecA.RequiredExampleIndex, LDecA.PreferredExampleIndex,
      LDecA.ForbiddenExamplesMask, LDecA.DonorPreferenceWeights);
    if (LRep.SourceIndex <> 0) and LRep.Linked then Inc(LOutForbOther);
  end;
  Check(LOutForbOther = LCtrlOther,
    Format('Test 14a (B1): Out-of-window forbid matches control distribution exactly (%d vs %d)',
      [LOutForbOther, LCtrlOther]));

  { B1b: Out-of-window prefer on donor 1 must match control 1:1 }
  LDir.RelationId := LRel1;
  LDir.Strength := wcsPrefer;
  LDir.Weight := 64;
  LDirs.RelationshipDirectives[0] := LDir;
  LBunA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunA.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunA, 0, LDecA) and
        (LDecA.PreferredExampleIndex = -1) and (LDecA.ExampleIndex = LCtrlDec.ExampleIndex) and
        (not LDecA.ExplicitlyTargetedByOperator),
    'Test 14b (B1): Out-of-window prefer does not bias donor selection');
  LOutPrefOther := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecA.ReplyIntent, LDecA.RequiredExampleIndex, LDecA.PreferredExampleIndex,
      LDecA.ForbiddenExamplesMask, LDecA.DonorPreferenceWeights);
    if (LRep.SourceIndex <> 0) and LRep.Linked then Inc(LOutPrefOther);
  end;
  Check(LOutPrefOther = LCtrlOther,
    Format('Test 14b (B1): Out-of-window prefer matches control distribution (%d vs %d)',
      [LOutPrefOther, LCtrlOther]));

  { B1c: Out-of-window kept_discovery require on donor 1 must match control 1:1 }
  LDir.Origin := 'kept_discovery';
  LDir.Strength := wcsRequire;
  LDirs.RelationshipDirectives[0] := LDir;
  LBunA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunA.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunA, 0, LDecA) and
        (LDecA.RequiredExampleIndex = -1) and (LDecA.ExampleIndex = LCtrlDec.ExampleIndex),
    'Test 14c (B1): Out-of-window kept_discovery require leaves RequiredExampleIndex=-1');
  LOutKeptOther := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecA.ReplyIntent, LDecA.RequiredExampleIndex, LDecA.PreferredExampleIndex,
      LDecA.ForbiddenExamplesMask, LDecA.DonorPreferenceWeights);
    if (LRep.SourceIndex <> 0) and LRep.Linked then Inc(LOutKeptOther);
  end;
  Check(LOutKeptOther = LCtrlOther,
    Format('Test 14c (B1): Out-of-window kept require matches control distribution (%d vs %d)',
      [LOutKeptOther, LCtrlOther]));

  { B1d: Wrong role (bass) on rdkAnswerReturn must be ignored before donor selection }
  LDir := DefaultRelationshipDirective;
  LDir.Kind := rdkAnswerReturn;
  LDir.RoleName := 'bass';
  LDir.Strength := wcsForbid;
  LDir.PhraseIndex := 0;
  LDir.RelationId := LRel0;
  LDirs.RelationshipDirectives[0] := LDir;
  LBunA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunA.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunA, 0, LDecA) and
        (LDecA.ForbiddenExamplesMask = 0) and (not LDecA.ExplicitlyTargetedByOperator),
    'Test 14d (B1): Non-lead role directive does not filter lead reply donors');

  { B2a: Permutation independence + relative strengths (1@1, 0@64 vs 0@64, 1@1) }
  SetLength(LDirs.RelationshipDirectives, 2);
  LDirs.RelationshipDirectives[0] := DefaultRelationshipDirective;
  LDirs.RelationshipDirectives[0].Kind := rdkAnswerReturn;
  LDirs.RelationshipDirectives[0].Strength := wcsPrefer;
  LDirs.RelationshipDirectives[0].Origin := 'operator';
  LDirs.RelationshipDirectives[0].PhraseIndex := 0;
  LDirs.RelationshipDirectives[0].RelationId := LRel1;
  LDirs.RelationshipDirectives[0].Weight := 1;
  LDirs.RelationshipDirectives[1] := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[1].RelationId := LRel0;
  LDirs.RelationshipDirectives[1].Weight := 64;
  LBunA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);

  { Reverse registration order }
  LDir := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[0] := LDirs.RelationshipDirectives[1];
  LDirs.RelationshipDirectives[1] := LDir;
  LBunB := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);

  Check((LBunA.Status = nsSolved) and (LBunB.Status = nsSolved) and
        FindNegotiatedReplyForPhrase(LBunA, 0, LDecA) and
        FindNegotiatedReplyForPhrase(LBunB, 0, LDecB) and
        (LDecA.PreferredExampleIndex = 0) and (LDecB.PreferredExampleIndex = 0) and
        (LDecA.ExampleIndex = 0) and (LDecB.ExampleIndex = 0) and
        (Length(LDecA.DonorPreferenceWeights) = 2) and (Length(LDecB.DonorPreferenceWeights) = 2) and
        (LDecA.DonorPreferenceWeights[0] = 64) and (LDecA.DonorPreferenceWeights[1] = 1) and
        (LDecB.DonorPreferenceWeights[0] = 64) and (LDecB.DonorPreferenceWeights[1] = 1),
    'Test 14e (B2): 1@1 + 0@64 and reversed 0@64 + 1@1 produce identical canonical winner (donor 0) and weights');

  LA0Hits := 0; LB0Hits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecA.ReplyIntent, LDecA.RequiredExampleIndex, LDecA.PreferredExampleIndex,
      LDecA.ForbiddenExamplesMask, LDecA.DonorPreferenceWeights);
    if LRep.Linked and (LRep.SourceIndex = 0) then Inc(LA0Hits);
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecB.ReplyIntent, LDecB.RequiredExampleIndex, LDecB.PreferredExampleIndex,
      LDecB.ForbiddenExamplesMask, LDecB.DonorPreferenceWeights);
    if LRep.Linked and (LRep.SourceIndex = 0) then Inc(LB0Hits);
  end;
  Check((LA0Hits = 64) and (LB0Hits = 64),
    Format('Test 14f (B2): Stronger donor 0@64 beats 1@1 in 64/64 trials in both orders (%d, %d)',
      [LA0Hits, LB0Hits]));

  { B2b: Swap strengths (1@64, 0@1 vs 0@1, 1@64) -> flips winner to donor 1 in both orders }
  LDirs.RelationshipDirectives[0].RelationId := LRel1;
  LDirs.RelationshipDirectives[0].Weight := 64;
  LDirs.RelationshipDirectives[1].RelationId := LRel0;
  LDirs.RelationshipDirectives[1].Weight := 1;
  LBunSwapA := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  LDir := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[0] := LDirs.RelationshipDirectives[1];
  LDirs.RelationshipDirectives[1] := LDir;
  LBunSwapB := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunSwapA.Status = nsSolved) and (LBunSwapB.Status = nsSolved) and
        FindNegotiatedReplyForPhrase(LBunSwapA, 0, LDecSwapA) and
        FindNegotiatedReplyForPhrase(LBunSwapB, 0, LDecSwapB) and
        (LDecSwapA.PreferredExampleIndex = 1) and (LDecSwapB.PreferredExampleIndex = 1),
    'Test 14g (B2): Swapping weights (1@64 vs 0@1) flips winner to donor 1 in both orders');
  LSwapA1Hits := 0; LSwapB1Hits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecSwapA.ReplyIntent, LDecSwapA.RequiredExampleIndex, LDecSwapA.PreferredExampleIndex,
      LDecSwapA.ForbiddenExamplesMask, LDecSwapA.DonorPreferenceWeights);
    if LRep.Linked and (LRep.SourceIndex = 1) then Inc(LSwapA1Hits);
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecSwapB.ReplyIntent, LDecSwapB.RequiredExampleIndex, LDecSwapB.PreferredExampleIndex,
      LDecSwapB.ForbiddenExamplesMask, LDecSwapB.DonorPreferenceWeights);
    if LRep.Linked and (LRep.SourceIndex = 1) then Inc(LSwapB1Hits);
  end;
  Check((LSwapA1Hits = 64) and (LSwapB1Hits = 64),
    Format('Test 14h (B2): Swapped stronger donor 1@64 wins 64/64 in both orders (%d, %d)',
      [LSwapA1Hits, LSwapB1Hits]));

  { B2c: Reversible backtracking & optionality: forbid stronger donor 0@64 -> cleanly falls back to donor 1@1;
    and under pinned arc_drop, soft preferences remain optional (nsSolved, yields to drop) }
  SetLength(LDirs.RelationshipDirectives, 3);
  LDirs.RelationshipDirectives[0].RelationId := LRel0; LDirs.RelationshipDirectives[0].Weight := 64;
  LDirs.RelationshipDirectives[1].RelationId := LRel1; LDirs.RelationshipDirectives[1].Weight := 1;
  LDirs.RelationshipDirectives[2] := LDirs.RelationshipDirectives[0];
  LDirs.RelationshipDirectives[2].Strength := wcsForbid;
  LBunBack := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunBack.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunBack, 0, LDecBack) and
        (LDecBack.PreferredExampleIndex = 1) and (LDecBack.ForbiddenExamplesMask = 1),
    'Test 14i (B2): Forbidding top preferred donor 0@64 cleanly backtracks to secondary donor 1@1');
  LBack1Hits := 0;
  for S := 1 to 64 do
  begin
    LRep := SolveMotifReply(LBank2.Motifs[0], [0..15], rmExplore, Cardinal(S), [], 16, True,
      LDecBack.ReplyIntent, LDecBack.RequiredExampleIndex, LDecBack.PreferredExampleIndex,
      LDecBack.ForbiddenExamplesMask, LDecBack.DonorPreferenceWeights);
    if LRep.Linked and (LRep.SourceIndex = 1) then Inc(LBack1Hits);
  end;
  Check(LBack1Hits = 64,
    Format('Test 14i (B2): Secondary preferred donor 1@1 wins 64/64 after donor 0 exclusion (%d)', [LBack1Hits]));

  SetLength(LDirs.RelationshipDirectives, 2);
  LBunBack := NegotiatePhraseArrangementReplies(0, LProdDrop, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check((LBunBack.Status = nsSolved) and FindNegotiatedReplyForPhrase(LBunBack, 0, LDecBack) and
        LDecBack.YieldedToPin,
    'Test 14j (B2): High-weight preferences (64) remain optional and yield to pinned arc_drop');

  { B3 defense-in-depth at native bridge: blank RelationId kept_discovery lock stays neutral }
  SetLength(LDirs.RelationshipDirectives, 1);
  LDir := DefaultRelationshipDirective;
  LDir.Kind := rdkAnswerReturn;
  LDir.Strength := wcsRequire;
  LDir.Origin := 'kept_discovery';
  LDir.RelationId := '';
  LDir.PhraseIndex := -1;
  LDirs.RelationshipDirectives[0] := LDir;
  LBunBlank := NegotiatePhraseArrangementReplies(0, LProdDrop, LPhr, LBank2, LCorpus, nil, LDirs, 16, 2026);
  Check(LBunBlank.Status = nsSolved,
    'Test 14k (B3): Blank-ID kept_discovery lock stays neutral over unrelated pinned drop');
end;

procedure Test15PhaseB4PostEvolutionAuthoritativePockets;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCorp: TLearnedProductionCorpus;
  LP: TLearnedDrumPattern;
  LProd: TProductionPlan;
  LFinal, LInter: TBassKitPocketDecisions;
  LRec: TBassKitPocketDecision;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  I, J, S, LActiveProdBars, LMatchedFinal, LChangedCount, LFoundInter: Integer;
  LAllStagesOk, LAllAltsOk, LRevisedMetadataOk: Boolean;
begin
  WriteLn('=== Test 15 (Phase B4): Intermediate vs Post-Evolution Authoritative Recorded Pockets ===');
  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.SourceBarCount := 24;
  LCorp.HasLearnedGroove := True;
  LCorp.HasGrooveTrans := True;
  SetLength(LCorp.DrumPatterns, 4);

  for I := 0 to 3 do
  begin
    LP := Default(TLearnedDrumPattern);
    LP.KitUnknown := False;
    LP.IsFill := False;
    LP.Weight := 0.25 + 0.04 * (3 - I);
    LP.HitCount := 6 + I * 2;
    LP.Energy01 := 0.35 + 0.18 * I;
    LP.Steps[0, 0] := 120;
    LP.Steps[0, 4] := 112;
    if (I and 1) = 1 then LP.Steps[0, 2] := 102;
    LP.Steps[1, 2] := 110;
    LP.Steps[1, 6] := 108;
    LP.Steps[2, 0] := 90; LP.Steps[2, 4] := 90;
    for S := 0 to 7 do
      if ((S + I) mod 2) = 0 then LP.BassSteps[S] := 100 else LP.BassSteps[S] := 0;
    LP.Example.SourceId := CSourceHex;
    LP.Example.SampleRate := CSr;
    LP.Example.FirstFrame := Int64(I) * CSr * 2;
    LP.Example.EndFrame := Int64(I + 1) * CSr * 2;
    LCorp.DrumPatterns[I] := LP;
  end;
  for I := 0 to 3 do
    for J := 0 to 3 do
      if I = J then LCorp.GrooveTrans[I, J] := 0.15
      else LCorp.GrooveTrans[I, J] := 0.28;

  { 1. Direct unit check of ReconcileBassKitBarPocket: post-evolution alternatives
       reflect the ACTUAL post-evolution predecessor groove, never stale scores. }
  LRec := ReconcileBassKitBarPocket(4, 2, 1, 3, LCorp, False, False, 2026,
    'evolution_post', 'Evolution re-solved bar 4 groove gp_3 -> gp_1');
  Check((LRec.Stage = 'final_runtime') and (LRec.RevisedByPass = 'evolution_post') and
        (LRec.PriorGrooveIndex = 3) and (LRec.ChosenGrooveIndex = 1) and
        (LRec.KitTrace.ChosenCandidateKey = 'gp_1') and
        (Length(LRec.KitTrace.FinalEvaluation.Candidates) >= 2),
    'Test 15a (B4): ReconcileBassKitBarPocket records final_runtime, evolution_post, prior groove, and fresh alternatives');

  { 2. Live TInstrumentalMusicStream with EvolutionSteps = 1 across 16 bars }
  LStarter := TInstrumentalStarter.Create;
  LGraph := MakeMixGraph;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 16);
    LOpts.TempoMicroseconds := 250000; { 16 bars = 16 s at 240 BPM / 8 steps per bar }
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 2026;
    LOpts.EnableProductionGraph := True;
    LOpts.EvolutionSteps := 1;
    LOpts.LearnedProduction := LCorp;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel);
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;

    LProd := LStream.CopyProductionPlan;
    LFinal := LStream.CopyRecordedPockets;
    LInter := LStream.CopyIntermediatePockets;

    Check(Length(LInter) > 0,
      Format('Test 15b (B4): Evo=1 retains pre-evolution intermediate pockets (%d bars)', [Length(LInter)]));
    LAllStagesOk := Length(LInter) > 0;
    for I := 0 to High(LInter) do
      if LInter[I].Stage <> 'pre_evolution' then
        LAllStagesOk := False;
    Check(LAllStagesOk,
      'Test 15c (B4): Every intermediate pocket explicitly carries Stage = pre_evolution');

    LActiveProdBars := 0;
    LMatchedFinal := 0;
    LAllStagesOk := True;
    LAllAltsOk := True;
    LChangedCount := 0;
    LRevisedMetadataOk := True;

    for I := 0 to High(LProd.Bars) do
      if (LProd.Bars[I].GroovePatternIndex >= 0) and
         (LProd.Bars[I].GroovePatternIndex < Length(LCorp.DrumPatterns)) then
      begin
        Inc(LActiveProdBars);
        LFoundInter := -1;
        for J := 0 to High(LFinal) do
          if LFinal[J].BarIndex = I then
          begin
            LFoundInter := J;
            Break;
          end;
        if (LFoundInter >= 0) and
           (LFinal[LFoundInter].ChosenGrooveIndex = LProd.Bars[I].GroovePatternIndex) then
          Inc(LMatchedFinal);
      end;

    for I := 0 to High(LFinal) do
    begin
      if LFinal[I].Stage <> 'final_runtime' then
        LAllStagesOk := False;
      if Length(LFinal[I].KitTrace.FinalEvaluation.Candidates) = 0 then
        LAllAltsOk := False;
      if (LFinal[I].PriorGrooveIndex >= 0) and
         (LFinal[I].PriorGrooveIndex <> LFinal[I].ChosenGrooveIndex) then
      begin
        Inc(LChangedCount);
        if (LFinal[I].RevisedByPass <> 'evolution_post') or (LFinal[I].RevisionReason = '') then
          LRevisedMetadataOk := False;
      end;
    end;

    Check((LActiveProdBars > 0) and (LMatchedFinal = LActiveProdBars) and
          (Length(LFinal) = LActiveProdBars),
      Format('Test 15d (B4): 100%% of final recorded_pockets match final evo=1 production bars (%d/%d, total=%d)',
        [LMatchedFinal, LActiveProdBars, Length(LFinal)]));
    Check(LAllStagesOk and LAllAltsOk and LRevisedMetadataOk,
      Format('Test 15e (B4): All final pockets carry stage=final_runtime, legal alternatives, and revision reasons (revised=%d)',
        [LChangedCount]));
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

begin
  Test1And2LearnedPreferenceAndRequiredAnswer;
  Test3MovedCallAndTempoChange;
  Test4PinnedArcDropYieldConflictAndBudget;
  Test5FrozenEndingVariationAndConditionalRest;
  Test6LiveStreamEvolutionBackingAndDirectionCodec;
  Test7BassKitPocketBridgeAndControls;
  Test8Finding3DonorPinsAndChapterSeam;
  Test9Finding6MixedPerBarProductionRetries;
  Test10Findings1And2HardLockAndScope;
  Test11Finding3RealStreamReperform;
  Test12Findings4And5KeepDiscoveryAndDonorExclusions;
  Test13Finding6LiveRecordedPockets;
  Test14PhaseB1B2PreSelectionScopeAndCanonicalPrefs;
  Test15PhaseB4PostEvolutionAuthoritativePockets;
  WriteLn(Format('Stage R3.1+R3.2 Live Relationships Summary: %d passed, %d failed', [GPassed, GFailed]));
  if GFailed > 0 then ExitCode := 1;
end.
