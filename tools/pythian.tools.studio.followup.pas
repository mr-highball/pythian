(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.followup;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.tools.studio.instrumental.publication,
  pythian.tools.studio.inpaint;

function ApplyAuthoritativeRelationshipEdit(const ACatalogRoot, AJobId: String;
  const ANoteEdit, AMeta, ALogicalDec: TJSONObject;
  var APerfDec: TJSONObject; var ANotesChanged: Boolean;
  const AInpaintParts: TStudioInpaintPartFlags; const AInpaintStartF, AInpaintEndF: Int64;
  out APerfChangedCells, APerfStartF, APerfEndF: Int64;
  const AProgress: TWorkProgressCallback): Boolean;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;

implementation

uses Classes, SysUtils, StrUtils, Math, pythian.audio, pythian.wave.read, pythian.bus, pythian.time, pythian.chord,
  pythian.instrument, pythian.instrument.recipe, pythian.instrument.catalog, pythian.percussion, pythian.music.sound,
  pythian.music.controls, pythian.music.directions, pythian.music.proposal,
  pythian.music.relationships, pythian.music.articulation, pythian.music.stream,
  pythian.music.decisions, pythian.music.replay,
  pythian.mix.recipe, pythian.effects, pythian.effects.studio, pythian.instrument.fingerprint, pythian.tools.studio.adaptive,
  pythian.acoustic.profile, pythian.phys.types, pythian.phys.performer.fretted,
  pythian.phys.drum.score, pythian.tools.studio.drum.clock,
  pythian.phys.render, pythian.phys.drum.types, pythian.phys.drum.render, pythian.tone.rig,
  pythian.wfc.style.learner, pythian.wfc.production, pythian.wfc.phrase, pythian.wfc.hook,
  pythian.wfc.instrumental.stream,
  pythian.wfc.behavior.negotiate, pythian.wfc.relationship.bridge,
  pythian.tools.studio.jobs, pythian.tools.studio.decisions, pythian.tools.studio.notes,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.relationship.trace, pythian.tools.studio.style.json,
  pythian.tools.studio.instrumental.config, pythian.tools.studio.instrumental.output,
  pythian.tools.studio.sounds, pythian.tools.studio.tone, pythian.tools.json,
  pythian.tools.studio.style.candidate, pythian.tools.studio.styles,
  pythian.wfc.semantic.style;

type
  TPerfMemDecisionSink = class
  private
    FWriter: TMusicDecisionWriter;
  public
    constructor Create(const AStream: TStream);
    destructor Destroy; override;
    procedure Sink(const AChunk: TMusicDecisionChunk);
    procedure Seal;
  end;

constructor TPerfMemDecisionSink.Create(const AStream: TStream);
begin
  inherited Create;
  FWriter := TMusicDecisionWriter.Create(AStream);
end;

destructor TPerfMemDecisionSink.Destroy;
begin
  FWriter.Free;
  inherited Destroy;
end;

procedure TPerfMemDecisionSink.Sink(const AChunk: TMusicDecisionChunk);
begin
  FWriter.Append(AChunk);
end;

procedure TPerfMemDecisionSink.Seal;
begin
  FWriter.Seal;
end;

function FollowupMul32Wrap(const A, B: Cardinal): Cardinal; inline;
begin
  Result := Cardinal((QWord(A) * QWord(B)) and $FFFFFFFF);
end;

function FollowupHashMix32(const AValue: Cardinal): Cardinal; inline;
var
  X: Cardinal;
begin
  X := AValue;
  X := X xor (X shr 16);
  X := FollowupMul32Wrap(X, $7FEB352D);
  X := X xor (X shr 15);
  X := FollowupMul32Wrap(X, $846CA68B);
  Result := X xor (X shr 16);
end;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then raise EAudio.Create(AMessage);
end;

{ Executes authoritative wdkRelationAnswer directives (prefer/require/forbid/mute)
  against the take's saved production_graph, phrase_graph, learned motif_bank, and
  performed decision journal so Studio/MCP relationship edits update actual WFC
  negotiation, recorded_bridges, and performed Lead audio via the real stream
  performer without mutating unrelated spans or other stems. }
function ApplyAuthoritativeRelationshipEdit(const ACatalogRoot, AJobId: String;
  const ANoteEdit, AMeta, ALogicalDec: TJSONObject;
  var APerfDec: TJSONObject; var ANotesChanged: Boolean;
  const AInpaintParts: TStudioInpaintPartFlags; const AInpaintStartF, AInpaintEndF: Int64;
  out APerfChangedCells, APerfStartF, APerfEndF: Int64;
  const AProgress: TWorkProgressCallback): Boolean;
type
  TPendingReplyMeta = record
    Valid: Boolean;
    PhraseIdx: Integer;
    NewChoice: String;
    NowLinked: Boolean;
    IsMutedEffective: Boolean;
    Rep: TMotifReply;
    OpenAnsBar: Integer;
    OpenAnsArc: String;
    OpenCallBar: Integer;
    OpenCallArc: String;
    NewDensityTok: String;
  end;
var
  LScript: TWfcEditScript;
  LRelDirs: TRelationshipDirectives;
  LCompDirs: TCompositionDirections;
  LProd: TProductionPlan;
  LPhrase: TPhrasePlan;
  LMotifs: TLearnedMotifBank;
  LCorpus: TLearnedProductionCorpus;
  LOpPins: TProductionBarPins;
  LBarRanges: TBarFrameRanges;
  LNegBundle: TReplyNegotiationBundle;
  LDec: TReplyNegotiatedDecision;
  LRep: TMotifReply;
  LSectionsArr, LPhrasesArr, LBarsArr, LRecBridgesArr, LOldBridgesArr: TJSONArray;
  LStyleObj, LPObj, LRepObj, LBarObj, LBrObj, LOldBrObj, LIsoObj, LSettObj, LMgObj: TJSONObject;
  LErr, LOldChoice, LNewChoice, LQualStr: String;
  LBaseBpm, LStepSec: Double;
  I, J, K, P, Q, LSlot, LSeed, LSr, LMaxActive, LOldSourceIdx: Integer;
  LTrackSeed: Int64;
  LPhrSeed: Cardinal;
  LHasRelAnswer, LWasLinked, LNowLinked, LNeedLeadRewrite, LTargeted, LIsMutedEffective: Boolean;
  LChangedOcc, LPhraseTargeted: array of Boolean;
  LTotalCells, LAnsStartF, LAnsEndF, LWinStartF, LWinEndF: Int64;
  LRelSpliceChanged, LRelActS, LRelActE: Int64;
  LAllowed, LLate: THookSteps;
  LLogStream, LParentPerfStream: TFileStream;
  LLogReader: TMusicDecisionReader;
  LLogChunk: TMusicDecisionChunk;
  LLogicalChunks: array of TMusicDecisionChunk;
  LLogChunkCount: Integer;
  LMemStream: TMemoryStream;
  LMemSink: TPerfMemDecisionSink;
  LPerfOpts: TInstrumentalStreamOptions;
  LRelSpans: TStudioFrameSpans;
  LRelParts: TStudioInpaintPartFlags;
  LNewPerf: TJSONObject;
  LOldIntent: TMotifReplyIntent;
  LCellStartFrames, LCellEndFrames: array of Int64;
  LCellClockCount, LCurCellIdx, LCi: Integer;
  LFrameCursor: Int64;
  LPendingReply: array of TPendingReplyMeta;

  function EncodeStepSetJSON(const ASteps: THookSteps): TJSONArray;
  var
    S: Integer;
  begin
    Result := TJSONArray.Create;
    for S := 0 to 15 do
      if S in ASteps then Result.Add(S);
  end;

  procedure SetOrReplaceArray(const AObj: TJSONObject; const AKey: String; const AArr: TJSONArray);
  begin
    if AObj.Find(AKey) <> nil then AObj.Delete(AKey);
    AObj.Add(AKey, AArr);
  end;

  procedure ComputePhraseReplyWindow(const APhrIdx: Integer;
    out AOutAllowed, AOutLate: THookSteps; out AOutMaxActive: Integer);
  var
    SI, BI: Integer;
  begin
    AOutAllowed := [];
    AOutLate := [];
    AOutMaxActive := 16;
    if (APhrIdx < 0) or (APhrIdx > High(LPhrase.Phrases)) then Exit;
    if LPhrase.Phrases[APhrIdx].Density = pcdSparseSing then
      AOutMaxActive := Round(16 * (100 - LPhrase.Phrases[APhrIdx].BreathPct) / 100);
    for SI := 0 to 15 do
    begin
      if Int64(APhrIdx) * 16 + SI >= LTotalCells then Break;
      BI := APhrIdx * 2 + (SI div 8);
      if (BI < 0) or (BI > High(LProd.Bars)) then Break;
      if LProd.Bars[BI].Arc = pakDrop then Continue;
      Include(AOutAllowed, SI);
      if (LPhrase.Phrases[APhrIdx].Density = pcdSparseSing) and (SI >= 12) then
        Include(AOutLate, SI);
    end;
  end;

  procedure UpdatePhraseThemeLine(const APhrIdx: Integer; const AAllowed, ALate: THookSteps;
    const ASeed: Cardinal; const ADisableGroove: Boolean);
  var
    LSl: Integer;
  begin
    if (APhrIdx < 0) or (APhrIdx > High(LPhrase.Phrases)) then Exit;
    with LPhrase.Phrases[APhrIdx] do
    begin
      LSl := MotifSlot;
      if (LSl < 0) or (LSl > High(LMotifs.Motifs)) then Exit;
      ThemeLine := Default(TThemeLine);
      if (AAllowed = [0..15]) and (Density in [pcdSparseSing, pcdLyricalHook]) then
      begin
        if Reply.Offered = [] then
          ThemeLine := SolvePassageLine(LMotifs.Motifs[LSl],
            Round(16 * (100 - BreathPct) / 100), ASeed)
        else
          ThemeLine := SolveReplyLine(LMotifs.Motifs[LSl], Reply,
            Round(16 * (100 - BreathPct) / 100), ASeed, ALate, rmExplore);
      end;
      if (not ADisableGroove) and (ThemeLine.Played <> []) then
      begin
        FitThemeRegister(LMotifs.Motifs[LSl], AAllowed, RegisterShift, ThemeLine);
        if Role = prLearnedMotif then
          ThemeLine.Turns := SolveThemeTurns(LMotifs.Motifs[LSl],
            ThemeLine, AAllowed, RegisterShift, ASeed);
      end;
    end;
  end;

  function PhraseStepFrameRange(const APhrIdx, AStepStart, ASpan: Integer;
    out AStartF, AEndF: Int64): Boolean;
  var
    LB1, LB2, LS1, LS2, LC0, LC1: Integer;
    LStepF: Int64;
  begin
    Result := False; AStartF := 0; AEndF := 0;
    if ASpan <= 0 then Exit;
    { Phase B5: use exact logical-journal cell frame boundaries when available
      so non-integer bar/8 divisions (e.g. 83 BPM at 48 kHz) never introduce a
      1-frame hold/rest sliver right before the spliced answer span! }
    LC0 := APhrIdx * 16 + AStepStart;
    LC1 := LC0 + ASpan - 1;
    if (LCellClockCount > 0) and (LC0 >= 0) and (LC1 >= LC0) and (LC1 < LCellClockCount) then
    begin
      AStartF := LCellStartFrames[LC0];
      AEndF := LCellEndFrames[LC1];
      Result := AEndF > AStartF;
      Exit;
    end;
    LB1 := APhrIdx * 2 + (AStepStart div 8);
    LS1 := AStepStart mod 8;
    LB2 := APhrIdx * 2 + ((AStepStart + ASpan - 1) div 8);
    LS2 := ((AStepStart + ASpan - 1) mod 8) + 1;
    if (LB1 >= 0) and (LB1 <= High(LBarRanges)) and LBarRanges[LB1].Valid and
       (LB2 >= 0) and (LB2 <= High(LBarRanges)) and LBarRanges[LB2].Valid then
    begin
      AStartF := LBarRanges[LB1].StartFrame + ((LBarRanges[LB1].EndFrame - LBarRanges[LB1].StartFrame) * LS1) div 8;
      AEndF := LBarRanges[LB2].StartFrame + ((LBarRanges[LB2].EndFrame - LBarRanges[LB2].StartFrame) * LS2) div 8;
      Result := AEndF > AStartF;
    end
    else
    begin
      LStepF := Max(Int64(1), Round(LStepSec * LSr));
      AStartF := Int64(APhrIdx * 16 + AStepStart) * LStepF;
      AEndF := AStartF + Int64(ASpan) * LStepF;
      Result := AEndF > AStartF;
    end;
  end;
begin
  Result := False;
  APerfChangedCells := 0;
  APerfStartF := -1;
  APerfEndF := -1;
  if (ANoteEdit = nil) or (AMeta = nil) then Exit;
  if (ANoteEdit.Find('wfc_script') = nil) and (ANoteEdit.Find('wfc_directives') = nil) then Exit;
  LSectionsArr := nil;
  if (AMeta.Find('composition_sections') <> nil) and
     (AMeta.Find('composition_sections').JSONType = jtArray) then
    LSectionsArr := AMeta.Arrays['composition_sections'];
  if not DecodeWfcEditScriptJSON(ANoteEdit, LSectionsArr, LScript, LErr) then Exit;

  LRelDirs := TranslateScriptToRelationshipDirectives(LScript);
  LHasRelAnswer := False;
  for I := 0 to High(LRelDirs) do
    if LRelDirs[I].Kind = rdkAnswerReturn then LHasRelAnswer := True;
  if not LHasRelAnswer then Exit;

  LProd := Default(TProductionPlan);
  LBarRanges := nil;
  LBaseBpm := 100.0;
  if (AMeta.Find('production_graph') <> nil) and (AMeta.Find('production_graph').JSONType = jtObject) then
    LProd := DecodeProductionFromJSON(AMeta.Objects['production_graph'], LBarRanges, LBaseBpm);
  if LBaseBpm <= 0.0 then LBaseBpm := 100.0;
  LStepSec := (60.0 / LBaseBpm) * 0.5;
  LSr := 48000;
  if (AMeta.Find('output_resources') <> nil) and (AMeta.Find('output_resources').JSONType = jtObject) then
    LSr := Max(8000, AMeta.Objects['output_resources'].Get('sample_rate', 48000));

  LPhrase := Default(TPhrasePlan);
  if (AMeta.Find('phrase_graph') <> nil) and (AMeta.Find('phrase_graph').JSONType = jtObject) then
    LPhrase := DecodePhraseFromJSON(AMeta.Objects['phrase_graph']);

  LMotifs := Default(TLearnedMotifBank);
  LCorpus := DefaultLearnedProductionCorpus;
  if (AMeta.Find('learned_style') <> nil) and (AMeta.Find('learned_style').JSONType = jtObject) then
  begin
    LStyleObj := AMeta.Objects['learned_style'];
    if LStyleObj.Find('motif_bank') <> nil then
      LMotifs := DecodeLearnedMotifBank(LStyleObj.Find('motif_bank'));
    if LStyleObj.Find('production_corpus') <> nil then
      LCorpus := DecodeLearnedProductionCorpus(LStyleObj.Find('production_corpus'));
  end;
  if (not LProd.Solved) or (not LPhrase.Solved) or (Length(LMotifs.Motifs) = 0) then Exit;

  LOpPins := nil;
  for I := 0 to High(LProd.Bars) do
    if LProd.Bars[I].Pinned then
    begin
      J := Length(LOpPins);
      SetLength(LOpPins, J + 1);
      LOpPins[J] := Default(TProductionBarPin);
      LOpPins[J].BarIndex := LProd.Bars[I].BarIndex;
      LOpPins[J].ArcToken := ProductionArcToken(LProd.Bars[I].Arc);
    end;

  LTotalCells := Int64(Length(LProd.Bars)) * 8;
  if (ALogicalDec <> nil) then
    LTotalCells := Max(LTotalCells, ALogicalDec.Get('cells', Int64(0)));
  LSeed := Max(1, ANoteEdit.Get('seed', LScript.Seed));
  LTrackSeed := AMeta.Get('seed', Int64(LSeed));
  if LTrackSeed <= 0 then LTrackSeed := LSeed;
  LCompDirs := DefaultCompositionDirections;
  LCompDirs.RelationshipDirectives := LRelDirs;

  LNegBundle := NegotiatePhraseArrangementReplies(0, LProd, LPhrase, LMotifs,
    LCorpus, LOpPins, LCompDirs, LTotalCells, Cardinal(LSeed));
  if LNegBundle.Status <> nsSolved then
    raise EAudio.Create('Relationship edit conflict: ' + LNegBundle.ConflictDetail);

  LPhrasesArr := AMeta.Objects['phrase_graph'].Arrays['phrases'];
  LBarsArr := AMeta.Objects['production_graph'].Arrays['bars'];
  LOldBridgesArr := nil;
  if (AMeta.Find('recorded_bridges') <> nil) and (AMeta.Find('recorded_bridges').JSONType = jtArray) then
    LOldBridgesArr := AMeta.Arrays['recorded_bridges'];

  { Load saved logical journal chunks up front so PhraseStepFrameRange uses
    exact cell start/end frames with zero div-8 rounding slivers. }
  LLogicalChunks := nil;
  LLogChunkCount := 0;
  LCellStartFrames := nil;
  LCellEndFrames := nil;
  LCellClockCount := 0;
  if ALogicalDec <> nil then
  begin
    LLogStream := OpenStudioDecisionJournal(ACatalogRoot, ALogicalDec, AProgress);
    try
      LLogReader := TMusicDecisionReader.Create(LLogStream);
      try
        while LLogReader.TryNext(LLogChunk) do
        begin
          SetLength(LLogicalChunks, LLogChunkCount + 1);
          LLogicalChunks[LLogChunkCount] := LLogChunk;
          Inc(LLogChunkCount);
          Inc(LCellClockCount, Length(LLogChunk.Cells));
        end;
      finally
        LLogReader.Free;
      end;
    finally
      LLogStream.Free;
    end;
    if LCellClockCount > 0 then
    begin
      SetLength(LCellStartFrames, LCellClockCount);
      SetLength(LCellEndFrames, LCellClockCount);
      LCurCellIdx := 0;
      for K := 0 to LLogChunkCount - 1 do
      begin
        LFrameCursor := LLogicalChunks[K].StartFrame;
        for LCi := 0 to High(LLogicalChunks[K].Cells) do
        begin
          LCellStartFrames[LCurCellIdx] := LFrameCursor;
          LFrameCursor := LFrameCursor + LLogicalChunks[K].Cells[LCi].FrameCount;
          LCellEndFrames[LCurCellIdx] := LFrameCursor;
          Inc(LCurCellIdx);
        end;
      end;
    end;
  end;

  LRecBridgesArr := TJSONArray.Create;
  LNeedLeadRewrite := False;
  LWinStartF := High(Int64);
  LWinEndF := 0;
  SetLength(LChangedOcc, Length(LNegBundle.Decisions));
  SetLength(LPendingReply, Length(LNegBundle.Decisions));
  for I := 0 to High(LChangedOcc) do
  begin
    LChangedOcc[I] := False;
    LPendingReply[I] := Default(TPendingReplyMeta);
    LPendingReply[I].PhraseIdx := -1;
    LPendingReply[I].OpenAnsBar := -1;
    LPendingReply[I].OpenCallBar := -1;
  end;
  SetLength(LPhraseTargeted, Length(LPhrase.Phrases));
  for I := 0 to High(LPhraseTargeted) do LPhraseTargeted[I] := False;

  try
    for I := 0 to High(LNegBundle.Decisions) do
    begin
      LDec := LNegBundle.Decisions[I];
      P := LDec.PhraseIndex;
      LIsMutedEffective := (LDec.ReplyIntent = mriMuteBridge);
      LBrObj := TJSONObject.Create([
        'bridge_id', LDec.Bridge.BridgeId,
        'kind', 'call_answer',
        'phrase_index', LDec.GlobalPhraseIndex,
        'start_bar', LDec.GlobalPhraseIndex * 2,
        'end_bar', LDec.GlobalPhraseIndex * 2 + 1,
        'call_bar', LDec.GlobalCallBar,
        'answer_bar', LDec.GlobalAnswerBar,
        'relation_id', LDec.RelationId,
        'donor_example_index', LDec.ExampleIndex,
        'required_example_index', LDec.RequiredExampleIndex,
        'enabled', not LIsMutedEffective,
        'bridge_muted', LDec.BridgeMuted,
        'required_by_operator', LDec.RequiredByOperator,
        'yielded_to_pin', LDec.YieldedToPin,
        'opened_answer_bar', LDec.OpenedAnswerBar,
        'opened_call_bar', LDec.OpenedCallBar,
        'chosen_arc', ProductionArcToken(LDec.ChosenArc),
        'record_source', 'recorded_runtime']);
      case LDec.ReplyIntent of
        mriPreferLinked:  LBrObj.Add('reply_intent', 'prefer_linked');
        mriRequireLinked: LBrObj.Add('reply_intent', 'require_linked');
        mriForbidLinked:  LBrObj.Add('reply_intent', 'forbid_linked');
        mriMuteBridge:    LBrObj.Add('reply_intent', 'mute_bridge');
      else
        LBrObj.Add('reply_intent', 'auto');
      end;

      { Apply updates strictly to phrases explicitly targeted by an operator
        wdkRelationAnswer directive within the authorized Lead scope. Never
        touch unrelated phrases whose automatic measured preference was active. }
      LTargeted := LDec.ExplicitlyTargetedByOperator and AInpaintParts[2];
      if (not LTargeted) and (LOldBridgesArr <> nil) then
      begin
        LOldBrObj := nil;
        for J := 0 to LOldBridgesArr.Count - 1 do
          if (LOldBridgesArr[J].JSONType = jtObject) and
             (LOldBridgesArr.Objects[J].Get('phrase_index', -1) = LDec.GlobalPhraseIndex) then
          begin
            LOldBrObj := LOldBridgesArr.Objects[J];
            Break;
          end;
        if LOldBrObj <> nil then
        begin
          LBrObj.Free;
          LBrObj := TJSONObject(LOldBrObj.Clone);
          LRecBridgesArr.Add(LBrObj);
          Continue;
        end;
      end;
      if (P >= 0) and (P < LPhrasesArr.Count) and (LPhrasesArr[P].JSONType = jtObject) then
      begin
        LPObj := LPhrasesArr.Objects[P];
        LSlot := LDec.MotifSlot;
        LOldChoice := '';
        LWasLinked := False;
        LOldSourceIdx := -1;
        if (LPObj.Find('reply') <> nil) and (LPObj.Find('reply').JSONType = jtObject) then
        begin
          LOldChoice := LowerCase(LPObj.Objects['reply'].Get('link_choice', ''));
          LWasLinked := (LOldChoice = 'linked');
          LOldSourceIdx := LPObj.Objects['reply'].Get('example_index', -1);
        end;

        if not LTargeted then
        begin
          LBrObj.Add('link_chosen', LWasLinked);
        end
        else
        begin
          LPhraseTargeted[P] := True;
          LPendingReply[I].PhraseIdx := P;
          if LDec.OpenedAnswerBar and (LDec.AnswerBar >= 0) and (LDec.AnswerBar < LBarsArr.Count) and
             (LBarsArr[LDec.AnswerBar].JSONType = jtObject) then
          begin
            LBarObj := LBarsArr.Objects[LDec.AnswerBar];
            if not LBarObj.Get('pinned', False) then
            begin
              LPendingReply[I].OpenAnsBar := LDec.AnswerBar;
              LPendingReply[I].OpenAnsArc := ProductionArcToken(LDec.ChosenArc);
              if LDec.AnswerBar <= High(LProd.Bars) then
              begin
                LProd.Bars[LDec.AnswerBar].Arc := LDec.ChosenArc;
                LProd.Bars[LDec.AnswerBar].ArcToken := ProductionArcToken(LDec.ChosenArc);
              end;
            end;
          end;
          if LDec.OpenedCallBar and (LDec.CallBar >= 0) and (LDec.CallBar < LBarsArr.Count) and
             (LBarsArr[LDec.CallBar].JSONType = jtObject) then
          begin
            LBarObj := LBarsArr.Objects[LDec.CallBar];
            if not LBarObj.Get('pinned', False) then
            begin
              LPendingReply[I].OpenCallBar := LDec.CallBar;
              LPendingReply[I].OpenCallArc := ProductionArcToken(LDec.ChosenCallArc);
              if LDec.CallBar <= High(LProd.Bars) then
              begin
                LProd.Bars[LDec.CallBar].Arc := LDec.ChosenCallArc;
                LProd.Bars[LDec.CallBar].ArcToken := ProductionArcToken(LDec.ChosenCallArc);
              end;
            end;
          end;
          if LDec.ReconsiderDensity and (not LPhrase.Phrases[P].Pinned) and
             (LPhrase.Phrases[P].Density = pcdSparseSing) then
          begin
            LPhrase.Phrases[P].Density := pcdLyricalHook;
            LPhrase.Phrases[P].DensityToken := PhraseDensityTokenName(pcdLyricalHook);
            LPendingReply[I].NewDensityTok := LPhrase.Phrases[P].DensityToken;
          end;

          if (LSlot >= 0) and (LSlot <= High(LMotifs.Motifs)) then
          begin
            ComputePhraseReplyWindow(P, LAllowed, LLate, LMaxActive);
            LPhrSeed := FollowupHashMix32(Cardinal(LTrackSeed and $FFFFFFFF) xor
              FollowupMul32Wrap(Cardinal(P + 1), 2654435761));
            LRep := SolveMotifReply(LMotifs.Motifs[LSlot], LAllowed, rmExplore,
              LPhrSeed, LLate, LMaxActive, True,
              LDec.ReplyIntent, LDec.RequiredExampleIndex, LDec.PreferredExampleIndex,
              LDec.ForbiddenExamplesMask, LDec.DonorPreferenceWeights);
            if LRep.Linked then
              SolveLinkedReplySecondTail(LMotifs.Motifs[LSlot], LMotifs, LRep,
                LPhrSeed xor $5441494C);
            { Consume ONLY the negotiator's resolved ReplyIntent: a hard require
              must survive a concurrent soft mute! }
            LNowLinked := LRep.Linked and (not LIsMutedEffective) and (LDec.ReplyIntent <> mriForbidLinked);
            if LIsMutedEffective then LNewChoice := 'muted'
            else if LNowLinked then LNewChoice := 'linked'
            else LNewChoice := 'local';

            LPhrase.Phrases[P].Reply := LRep;
            UpdatePhraseThemeLine(P, LAllowed, LLate, LPhrSeed, False);

            { Phase B5: stage candidate reply metadata locally; NEVER mutate AMeta
              until a real performed splice actually commits! }
            LPendingReply[I].Valid := True;
            LPendingReply[I].NewChoice := LNewChoice;
            LPendingReply[I].NowLinked := LNowLinked;
            LPendingReply[I].IsMutedEffective := LIsMutedEffective;
            LPendingReply[I].Rep := LRep;
            LBrObj.Add('link_chosen', LNowLinked);

            { Only mark this occurrence for performed rewrite when its solved
              decision actually changed AND its answer span lies strictly inside
              the previewed authorized bounds [AInpaintStartF, AInpaintEndF). }
            if (LWasLinked <> LNowLinked) or
               (LNowLinked and (LRep.SourceIndex >= 0) and (LRep.SourceIndex <> LOldSourceIdx)) then
            begin
              if PhraseStepFrameRange(P, LDec.Link.Second, LDec.Link.Span, LAnsStartF, LAnsEndF) and
                 (LAnsStartF >= AInpaintStartF - 2) and (LAnsEndF <= AInpaintEndF + 2) then
              begin
                LChangedOcc[I] := True;
                LNeedLeadRewrite := True;
                if LAnsStartF < LWinStartF then LWinStartF := LAnsStartF;
                if LAnsEndF > LWinEndF then LWinEndF := LAnsEndF;
              end;
            end;
          end;
        end;
      end;
      LRecBridgesArr.Add(LBrObj);
    end;

    Result := True;

    { Materialize performed Lead answer update via the REAL TInstrumentalMusicStream
      performer (AdmitProductionCell -> AdmitMusicFrame) and splice strictly the
      changed targeted Lead answer spans onto the parent performed journal! }
    if LNeedLeadRewrite and (APerfDec <> nil) and (ALogicalDec <> nil) and (LWinEndF > LWinStartF) then
    begin
      { Build stream options matching the saved parent track }
      LPerfOpts := DefaultInstrumentalStreamOptions(ALogicalDec.Get('music_frames', Int64(0)));
      LPerfOpts.Seed := LTrackSeed;
      LPerfOpts.EnableProductionGraph := True;
      LPerfOpts.LearnedProduction := LCorpus;
      LPerfOpts.LearnedMotifs := LMotifs;
      LPerfOpts.MatchPhraseBacking := True;
      LPerfOpts.HarmonicClashGuard := True;
      if AMeta.Find('acoustic_profile') <> nil then
        LPerfOpts.AcousticProfile := DecodeStudioAcousticProfile(AMeta.Find('acoustic_profile'));
      if (AMeta.Find('isolation') <> nil) and (AMeta.Find('isolation').JSONType = jtObject) then
      begin
        LIsoObj := AMeta.Objects['isolation'];
        LPerfOpts.HarmonicClashGuard := LIsoObj.Get('harmonic_guard', True);
        LPerfOpts.DisableLearnedGroove := LIsoObj.Get('disable_learned_groove', False);
        LPerfOpts.DisableLearnedMotifs := LIsoObj.Get('disable_learned_motifs', False);
        LPerfOpts.DisableDynamicVoices := LIsoObj.Get('disable_dynamic_voices', False);
      end;
      if (AMeta.Find('settings') <> nil) and (AMeta.Find('settings').JSONType = jtObject) then
      begin
        LSettObj := AMeta.Objects['settings'];
        LPerfOpts.Tonic := LSettObj.Get('tonic', 0);
        if (LSettObj.Find('multi_graph') <> nil) and (LSettObj.Find('multi_graph').JSONType = jtObject) then
        begin
          LMgObj := LSettObj.Objects['multi_graph'];
          LPerfOpts.EnablePhysicalStrings := LMgObj.Get('physical_strings', False);
          LPerfOpts.EnablePhysicalDrums := LMgObj.Get('physical_drums', False);
          LQualStr := LowerCase(Trim(LMgObj.Get('physical_quality', 'studio')));
          if LQualStr = 'draft' then LPerfOpts.PhysicalQuality := pqtDraft
          else if LQualStr = 'luthiery' then LPerfOpts.PhysicalQuality := pqtLuthiery
          else LPerfOpts.PhysicalQuality := pqtStudio;
        end;
      end;
      if (AMeta.Find('roles') <> nil) and (AMeta.Find('roles').JSONType = jtArray) then
        for K := 0 to Min(2, AMeta.Arrays['roles'].Count - 1) do
          if AMeta.Arrays['roles'][K].JSONType = jtObject then
            LPerfOpts.PhysicalRoleIds[K] := Trim(AMeta.Arrays['roles'].Objects[K].Get('instrument_id', ''));

      { Hydrate untargeted phrases so preceding lead/pair/fragment state matches
        the parent generation when the real stream enters the targeted phrase. }
      for Q := 0 to High(LPhrase.Phrases) do
      begin
        if LPhraseTargeted[Q] then Continue;
        LSlot := LPhrase.Phrases[Q].MotifSlot;
        if LPhrase.Phrases[Q].PlaysHook or LPhrase.Phrases[Q].VocalActive or
           (LPhrase.Phrases[Q].Density = pcdTacet) or
           (not (LPhrase.Phrases[Q].Role in [prLearnedMotif, prLearnedVar])) or
           (LSlot < 0) or (LSlot > High(LMotifs.Motifs)) then Continue;
        ComputePhraseReplyWindow(Q, LAllowed, LLate, LMaxActive);
        LPhrSeed := FollowupHashMix32(Cardinal(LTrackSeed and $FFFFFFFF) xor
          FollowupMul32Wrap(Cardinal(Q + 1), 2654435761));
        if LPhrase.Phrases[Q].Reply.SourceIndex >= 0 then
        begin
          if LPhrase.Phrases[Q].Reply.Linked then
            LOldIntent := mriRequireLinked
          else
            LOldIntent := mriForbidLinked;
          try
            LRep := SolveMotifReply(LMotifs.Motifs[LSlot], LAllowed, rmExplore,
              LPhrSeed, LLate, LMaxActive, True, LOldIntent,
              IfThen(LOldIntent = mriRequireLinked, LPhrase.Phrases[Q].Reply.SourceIndex, -1), -1);
            if LRep.Linked then
              SolveLinkedReplySecondTail(LMotifs.Motifs[LSlot], LMotifs, LRep,
                LPhrSeed xor $5441494C);
            LPhrase.Phrases[Q].Reply := LRep;
          except
            { Keep decoded reply on untargeted phrase if arrangement changed }
          end;
        end;
        UpdatePhraseThemeLine(Q, LAllowed, LLate, LPhrSeed, LPerfOpts.DisableLearnedGroove);
      end;

      { Build exact authorized Lead answer splice spans (aligned to logical cell boundaries) }
      for K := 0 to 5 do LRelParts[K] := (K = 2);
      LRelSpans := nil;
      for I := 0 to High(LNegBundle.Decisions) do
      begin
        if not LChangedOcc[I] then Continue;
        LDec := LNegBundle.Decisions[I];
        if PhraseStepFrameRange(LDec.PhraseIndex, LDec.Link.Second, LDec.Link.Span, LAnsStartF, LAnsEndF) then
        begin
          K := Length(LRelSpans);
          SetLength(LRelSpans, K + 1);
          LRelSpans[K].StartFrame := LAnsStartF;
          LRelSpans[K].EndFrame := LAnsEndF;
          LRelSpans[K].Parts := LRelParts;
          LRelSpans[K].EditHarmony := False;
          LRelSpans[K].EditRhythm := False;
        end;
      end;

      if (LLogChunkCount > 0) and (Length(LRelSpans) > 0) then
      begin
        LNewPerf := nil;
        LMemStream := TMemoryStream.Create;
        LParentPerfStream := nil;
        try
          LMemSink := TPerfMemDecisionSink.Create(LMemStream);
          try
            ReperformLogicalJournalWithPlans(LLogicalChunks, LTotalCells, LSr,
              LPerfOpts, LProd, LPhrase, LMemSink.Sink, AProgress);
            LMemSink.Seal;
          finally
            LMemSink.Free;
          end;
          LMemStream.Position := 0;
          LParentPerfStream := OpenStudioDecisionJournal(ACatalogRoot, APerfDec, AProgress);
          LRelSpliceChanged := 0;
          LRelActS := -1;
          LRelActE := -1;
          LNewPerf := SpliceStudioDecisionJournal(ACatalogRoot, AJobId, '-rel',
            LParentPerfStream, LMemStream, LRelParts, LWinStartF, LWinEndF,
            False, False, LRelSpliceChanged, LRelActS, LRelActE, AProgress,
            nil, False, nil, LRelSpans);
        finally
          LParentPerfStream.Free;
          LMemStream.Free;
        end;

        if (LRelSpliceChanged > 0) and (LNewPerf <> nil) then
        begin
          { Phase B5 atomic commit: update performed journal AND corresponding
            AMeta phrase/production/bridge metadata together ONLY for actually
            spliced occurrences! A no-op retains parent metadata verbatim. }
          for I := 0 to High(LNegBundle.Decisions) do
          begin
            if (not LChangedOcc[I]) or (not LPendingReply[I].Valid) then Continue;
            P := LPendingReply[I].PhraseIdx;
            if (LPendingReply[I].OpenAnsBar >= 0) and (LPendingReply[I].OpenAnsBar < LBarsArr.Count) and
               (LBarsArr[LPendingReply[I].OpenAnsBar].JSONType = jtObject) then
              LBarsArr.Objects[LPendingReply[I].OpenAnsBar].Strings['arc'] := LPendingReply[I].OpenAnsArc;
            if (LPendingReply[I].OpenCallBar >= 0) and (LPendingReply[I].OpenCallBar < LBarsArr.Count) and
               (LBarsArr[LPendingReply[I].OpenCallBar].JSONType = jtObject) then
              LBarsArr.Objects[LPendingReply[I].OpenCallBar].Strings['arc'] := LPendingReply[I].OpenCallArc;
            if (P >= 0) and (P < LPhrasesArr.Count) and (LPhrasesArr[P].JSONType = jtObject) then
            begin
              LPObj := LPhrasesArr.Objects[P];
              if (LPendingReply[I].NewDensityTok <> '') and (LPObj.Find('density') <> nil) then
                LPObj.Strings['density'] := LPendingReply[I].NewDensityTok;
              if (LPObj.Find('reply') <> nil) and (LPObj.Find('reply').JSONType = jtObject) then
              begin
                LRepObj := LPObj.Objects['reply'];
                LRepObj.Strings['link_choice'] := LPendingReply[I].NewChoice;
                if LPendingReply[I].Rep.SourceIndex >= 0 then
                  LRepObj.Integers['example_index'] := LPendingReply[I].Rep.SourceIndex;
                if LPendingReply[I].IsMutedEffective or (not LPendingReply[I].NowLinked) then
                begin
                  { Clear stale second-tail variation metadata on mute/unlink }
                  if LRepObj.Find('second_tail_varied') <> nil then
                    LRepObj.Booleans['second_tail_varied'] := False
                  else
                    LRepObj.Add('second_tail_varied', False);
                  if LRepObj.Find('second_tail_kind') <> nil then
                    LRepObj.Strings['second_tail_kind'] := '';
                  if LRepObj.Find('second_tail_pitch_delta') <> nil then
                    LRepObj.Delete('second_tail_pitch_delta');
                  if LRepObj.Find('second_tail_accent_pct') <> nil then
                    LRepObj.Delete('second_tail_accent_pct');
                  if LRepObj.Find('second_tail_gate_pct') <> nil then
                    LRepObj.Delete('second_tail_gate_pct');
                end
                else
                begin
                  if LRepObj.Find('second_tail_varied') <> nil then
                    LRepObj.Booleans['second_tail_varied'] := LPendingReply[I].Rep.SecondTailVaried
                  else
                    LRepObj.Add('second_tail_varied', LPendingReply[I].Rep.SecondTailVaried);
                  if LPendingReply[I].Rep.SecondTailVaried then
                  begin
                    if LRepObj.Find('second_tail_kind') <> nil then
                      LRepObj.Strings['second_tail_kind'] := LPendingReply[I].Rep.SecondTailKind
                    else
                      LRepObj.Add('second_tail_kind', LPendingReply[I].Rep.SecondTailKind);
                    if LRepObj.Find('second_tail_pitch_delta') <> nil then
                      LRepObj.Integers['second_tail_pitch_delta'] := LPendingReply[I].Rep.SecondTailPitchDelta
                    else
                      LRepObj.Add('second_tail_pitch_delta', LPendingReply[I].Rep.SecondTailPitchDelta);
                    if LRepObj.Find('second_tail_accent_pct') <> nil then
                      LRepObj.Integers['second_tail_accent_pct'] := LPendingReply[I].Rep.SecondTailAccentPercent
                    else
                      LRepObj.Add('second_tail_accent_pct', LPendingReply[I].Rep.SecondTailAccentPercent);
                    if LRepObj.Find('second_tail_gate_pct') <> nil then
                      LRepObj.Integers['second_tail_gate_pct'] := LPendingReply[I].Rep.SecondTailGatePercent
                    else
                      LRepObj.Add('second_tail_gate_pct', LPendingReply[I].Rep.SecondTailGatePercent);
                  end
                  else
                  begin
                    if LRepObj.Find('second_tail_kind') <> nil then
                      LRepObj.Strings['second_tail_kind'] := '';
                    if LRepObj.Find('second_tail_pitch_delta') <> nil then
                      LRepObj.Delete('second_tail_pitch_delta');
                    if LRepObj.Find('second_tail_accent_pct') <> nil then
                      LRepObj.Delete('second_tail_accent_pct');
                    if LRepObj.Find('second_tail_gate_pct') <> nil then
                      LRepObj.Delete('second_tail_gate_pct');
                  end;
                end;
                SetOrReplaceArray(LRepObj, 'break_steps', EncodeStepSetJSON(LPendingReply[I].Rep.BreakSteps));
                SetOrReplaceArray(LRepObj, 'lead_rest_steps', EncodeStepSetJSON(LPendingReply[I].Rep.LeadRests));
                SetOrReplaceArray(LRepObj, 'pair_eligible_steps', EncodeStepSetJSON(LPendingReply[I].Rep.PairEvidence));
                SetOrReplaceArray(LRepObj, 'paired_steps', EncodeStepSetJSON(LPendingReply[I].Rep.PairSteps));
              end;
            end;
          end;
          if AMeta.Find('recorded_bridges') <> nil then AMeta.Delete('recorded_bridges');
          AMeta.Add('recorded_bridges', LRecBridgesArr);
          LRecBridgesArr := nil;

          FreeAndNil(APerfDec);
          APerfDec := LNewPerf;
          ANotesChanged := True;
          APerfChangedCells := LRelSpliceChanged;
          APerfStartF := LRelActS;
          APerfEndF := LRelActE;
        end
        else
          LNewPerf.Free;
      end;
    end;
  finally
    LRecBridgesArr.Free;
  end;
end;

function BuildPartsSummary(const AEnabled: array of Boolean): String;
const
  CNames: array[0..5] of String = ('Bass', 'Harmony', 'Lead', 'Kick', 'Snare', 'Hat');
var
  I, LOnCount: Integer;
  LOn, LOff: String;
begin
  LOnCount := 0;
  LOn := '';
  LOff := '';
  for I := 0 to 5 do
    if AEnabled[I] then
    begin
      Inc(LOnCount);
      if LOn <> '' then LOn := LOn + '+';
      LOn := LOn + CNames[I];
    end
    else
    begin
      if LOff <> '' then LOff := LOff + '+';
      LOff := LOff + CNames[I];
    end;
  if LOnCount = 6 then Exit('');
  if LOnCount = 0 then Exit('All Muted');
  if (not AEnabled[3]) and (not AEnabled[4]) and (not AEnabled[5]) and
     AEnabled[0] and AEnabled[1] and AEnabled[2] then
    Exit('No Drums');
  if LOnCount <= 3 then
    Result := 'Only ' + LOn
  else
    Result := 'No ' + LOff;
end;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LParent, LRoot, LMeta, LParentReplayMeta, LSettings, LReplayMeta, LStored, LResult: TJSONObject;
  LParentResult, LRootResult, LDecisions, LScoreReceipt, LRow: TJSONObject;
  LNoteChanges, LLengthEdit: TJSONObject;
  LResources: TJSONObject;
  LRecipeJSON, LAdaptObj, LPhysMeta: TJSONObject;
  LRecipeRows, LEnabledArr: TJSONArray;
  LActualRecipes: TInstrumentRecipes;
  LStyleCandidate: TJSONObject;
  LRetainedStyle: TSemanticStyle;
  LFile: TFileStream;
  LOutput: TStudioInstrumentalOutput;
  LReplay: TMusicDecisionReplay;
  LInput: TMusicReplayInput;
  LMusicStream: TInstrumentMusicStream;
  LCell: TMusicDecisionCell;
  LReplayStats: TMusicReplayStats;
  LRenderedFrames, LStepCounter: Int64;
  LPrevFrame, LCurFrame: TChordFrame;
  LCurGates: TMusicAttackGates;
  LCurExpr: TMusicalExpressions;
  LBindings: TInstrumentStreamBindings;
  LOptions: TInstrumentStreamOptions;
  LMixRecipe: TStemMixRecipe;
  LInstruments: array[0..2] of TRecipeInstrument;
  LDrums: array[0..2] of TPercussionInstrument;
  LDynamicKitDrums: array[TPercussionCharacter, 0..4] of TPercussionInstrument;
  LCurrentPercKit: TPercussionCharacter;
  LHasDynamicPerc, LHasDynamicArrangement: Boolean;
  LAuxCowbellDrum, LAuxRimDrum: TPercussionInstrument;
  LHatAuxSlot, LDesiredHatSlot, LSnareAuxSlot, LDesiredSnareSlot: Integer;
  LAdaptVoiceTransfers: TJSONArray;
  LPercKitIter: TPercussionCharacter;
  LPercSlotIter: Integer;
  LSound: TMusicalSound;
  LDrumSettings, LAuxDrumSettings: TPercussionSettings;
  LDrumKeys: array[0..2] of Integer;
  LGlobalFrameIdx: Int64;
  LOverrideKit: TPercussionCharacter;
  LHasOverrideKit: Boolean;
  LKitKey, LPhysQualStr, LPhysDrumsMode, LDrumRigSum, LVariantSummary, LPartsSum, LCustomLabel, LMetaPath, LParentReplayPath, LToneSum: String;
  LRoleToneRigs: TRoleToneRigs;
  LHasAnyToneRig: Boolean;
  LExtraToneTailSec: Double;
  LMaster: TAudioSamples;
  LStems: TBusSampleBlocks;
  LRootId, LRootPlan, LPlanHash: String;
  LHasSound, LNoteEdit, LIsRevert, LNotesChanged: Boolean;
  LUseCustomLoop, LUsePhysicalPath, LUsePhysicalStrings, LUsePhysicalDrums, LPhysEnabled, LAdaptEnabled, LHarmGuard: Boolean;
  LAllPartsEnabled, LHasPotentialPhysical, LHasAnyDrumEnabled, LPhysAnyRendered, LUsingPerformedJournal: Boolean;
  LParentPhysDrumsEnabled, LHasCustomDrumRig, LReusedPhysDrums, LUseFrameArc: Boolean;
  LDrumRig: TPhysicalDrumRig;
  LPhysDrumLedger: TPhysicalDrumLedger;
  LPhysDrumResult: TPhysicalDrumRenderResult;
  LDrumHitInput: TPhysicalDrumHitInput;
  LDrumStemIdx, LOrigDrumHitCount: Integer;
  LActiveKit: TPercussionCharacter;
  LDrumClock: TStudioDrumClock;
  LVelocityPercent, LHitDelay: Integer;
  LParentPerfDec, LNewPerfDec, LInpaintOpObj, LRevertSrcPerfDec: TJSONObject;
  LSourcePerformed: Boolean;
  LParentPerfStream, LOverlayPerfStream, LOriginalNotes: TFileStream;
  LGuardLead: Boolean;
  LInpaintParts: TStudioInpaintPartFlags;
  LInpaintSpans: TStudioFrameSpans;
  LSpansArr: TJSONArray;
  LInpaintStartF, LInpaintEndF, LPerfChanged, LPerfActS, LPerfActE: Int64;
  LInpaintPartsSum, LRevSrcId: String;
  LPartsArrJson: TJSONArray;
  LPhysQuality, LParentPhysQuality: TPhysicalQualityTier;
  LParentPhysEnabled, LParentHarmGuard, LNoAudioOverrides, LEditHarmOrRhy: Boolean;
  LHasPlayback, LJournalGuarded, LParentJournalGuarded: Boolean;
  LReusedPhysRole: array[0..2] of Boolean;
  LReusedResults: TPhysicalRoleRenderResults;
  LOrigLedgerCount: array[0..2] of Integer;
  LReuseStream: TStream;
  LReuseReader: TWaveFrameReader;
  LReuseClip: TAudioClip;
  LReuseHash: String;
  LReusePos, LReuseRem, LReuseRead: Int64;
  LReuseSumSq, LReusePeak: Double;
  LSplicePre, LSplicePost, LWinStart, LWinEnd, LWinFrames, LXfadeFrames, LNoteS, LNoteE: Int64;
  LSliceLedger: TPhysicalRoleLedger;
  LSliceResult: TPhysicalRoleRenderResult;
  LSliceNote: TMusicalNoteRequest;
  LWinBlend, LSrcL, LSrcR: Double;
  LSliceNoteIdx: Integer;
  LAdaptPct, LParentAdaptPct, LTonic, LReplayRate, LExprVersion, LReplayTempoUs: Integer;
  LRebuiltDesign: TJSONObject;
  LStyleHintStr: String;
  LEnabledParts: array[0..5] of Boolean;
  LInstIds: array[0..2] of String;
  LAcousticProfile: TAcousticProfile;
  LPhysKind: TPhysicalInstrumentKind;
  LPhysLedgers: TPhysicalRoleLedgers;
  LPhysAttacks: array[0..2] of TPhysicalAttackState;
  LPhysicalExpr: TMusicalExpression;
  LPhysicalGate: TMusicAttackGate;
  LPhysResults: TPhysicalRoleRenderResults;
  LPbufMaster, LPbufArc: array of Single;
  LFrameArc: TPhysicalArcCurve;
  LBlockArc: Single;
  LPbufStems: array[0..5] of array of Single;
  LPbufBlockStart, LPbufBlockLen: array of Int64;
  LPhysCapFrames, LRecFrames, LRecBlocks, LBlockLen, LBlockStart, LCellStart: Int64;
  LRelPerfChanged, LRelPerfStartF, LRelPerfEndF: Int64;
  LPhysDeltaScale, LPL, LPR, LGrit01: Double;
  LUserLevels: array[0..5] of Double;
  I, J, R, LFrameIdx, LStemIdx, LBlockIdx: Integer;
  LPartAdaptObj: TJSONObject;
  LArranged: array[0..2] of Boolean;
  LPlayingIds: array[0..2] of String;
  LBarVoices: TJSONArray;
  LVoiceBank: TCatalogVoiceBank;
  LCleanParts: TPartMixRecipes;
  LCurrentBar: Int64;
  LOrchMode: String;

  procedure LimitNoteLengths;
  var
    LWriter: TStudioDecisionWriter;
    LReader: TMusicDecisionReader;
    LEdit: TMusicLengthEdit;
    LLimits: TJSONArray;
  begin
    Need(LUsingPerformedJournal, 'Note length requires a saved performed score');
    LLimits := ARequest.Arrays['note_length_pct'];
    LReader := TMusicDecisionReader.Create(LFile);
    try
      LWriter := TStudioDecisionWriter.Create(ACatalogRoot, AJobId, '-performed');
      try
        LEdit := LimitPerformedNoteLengths(LReader,
          [LLimits.Integers[0], LLimits.Integers[1], LLimits.Integers[2]],
          LWriter.Append, AProgress);
        LNewPerfDec := LWriter.Finish(LScoreReceipt.Int64s['cells'],
          LScoreReceipt.Int64s['music_frames'], AProgress);
      finally
        LWriter.Free;
      end;
    finally
      LReader.Free;
    end;
    LLengthEdit := TJSONObject.Create(['version', 1, 'shortened', LEdit.Shortened,
      'parent_sha256', LScoreReceipt.Strings['sha256'], 'peak_cells', LEdit.PeakCells]);
    LLengthEdit.Add('limits_pct', LLimits.Clone);
    FreeAndNil(LFile);
    LScoreReceipt := LNewPerfDec;
    LMeta.Delete('performed_decisions');
    LMeta.Add('performed_decisions', LNewPerfDec.Clone);
    LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, AProgress);
  end;

  function BarVoice(const ABar, ARole: Integer): String;
  const
    Keys: array[0..2] of String = ('orch_bass', 'orch_harmony', 'orch_lead');
  begin
    Result := LBarVoices.Objects[ABar].Get(Keys[ARole], '');
  end;

  function TryParseBarPercKit(const ABar: Integer; out AKit: TPercussionCharacter): Boolean;
  var
    LRaw, LKitPart: String;
    LPlus: Integer;
  begin
    Result := False;
    AKit := LCurrentPercKit;
    if (LBarVoices = nil) or (ABar < 0) or (ABar >= LBarVoices.Count) then Exit;
    LRaw := LowerCase(Trim(LBarVoices.Objects[ABar].Get('orch_perc', '')));
    if LRaw = '' then Exit;
    if Copy(LRaw, 1, 4) = 'kit_' then Delete(LRaw, 1, 4);
    LPlus := Pos('+', LRaw);
    if LPlus > 0 then LKitPart := Trim(Copy(LRaw, 1, LPlus - 1))
    else LKitPart := Trim(LRaw);
    if LKitPart = '' then Exit;
    Result := TryParsePercussionCharacter(LKitPart, AKit);
  end;

  function GetOrCreateReplayDynamicDrum(const AKit: TPercussionCharacter;
    const ASlot: Integer): TPercussionInstrument;
  var
    LKind: TPercussionKind;
    LSet, LBaseSet: TPercussionSettings;
  begin
    if (ASlot < 0) or (ASlot > 4) then Exit(nil);
    if LDynamicKitDrums[AKit, ASlot] <> nil then
      Exit(LDynamicKitDrums[AKit, ASlot]);
    case ASlot of
      0: if LDrums[0] <> nil then LKind := LDrums[0].CopySettings.Kind else LKind := pkKick;
      1: if LDrums[1] <> nil then LKind := LDrums[1].CopySettings.Kind else LKind := pkSnare;
      2: if LDrums[2] <> nil then LKind := LDrums[2].CopySettings.Kind else LKind := pkClosedHat;
      3: LKind := pkCowbell;
    else
      LKind := pkRim;
    end;
    LSet := DefaultPercussionSettings(LKind, LReplayRate);
    if (ASlot <= 2) and (LDrums[ASlot] <> nil) then
    begin
      LBaseSet := LDrums[ASlot].CopySettings;
      LSet.Gain := LBaseSet.Gain;
      LSet.Pan := LBaseSet.Pan;
    end;
    LSet.Character := AKit;
    LDynamicKitDrums[AKit, ASlot] := TPercussionInstrument.Create(LReplayRate, LSet);
    Result := LDynamicKitDrums[AKit, ASlot];
  end;

  procedure ApplyReplayAdaptiveTimbreForBus(const ARole, ATargetBus: Integer;
    const AInstrumentId: String);
  var
    LEff: TAudioEffect;
    LIdx, LMatch: Integer;
    LObj: TJSONObject;
    LRoleName: String;
    LScale, LAlign01: Double;
  begin
    if (not LAdaptEnabled) or (LAdaptPct <= 0) or (LAdaptVoiceTransfers = nil) or
       (LOutput = nil) or (LOutput.Graph = nil) or (ATargetBus < 0) or
       (ATargetBus >= LOutput.Graph.BusCount) or (AInstrumentId = '') then
      Exit;
    if LOutput.Graph.BusEffectCount(ATargetBus) <= 0 then Exit;
    LEff := LOutput.Graph.BusEffect(ATargetBus, 0);
    if not (LEff is TAdaptiveTimbreEffect) then Exit;

    case ARole of
      0: LRoleName := 'bass';
      1: LRoleName := 'harmony';
    else
      LRoleName := 'lead';
    end;
    LMatch := -1;
    for LIdx := 0 to LAdaptVoiceTransfers.Count - 1 do
    begin
      if LAdaptVoiceTransfers[LIdx].JSONType <> jtObject then Continue;
      LObj := LAdaptVoiceTransfers.Objects[LIdx];
      if (LowerCase(Trim(LObj.Get('role', ''))) = LRoleName) and
         (LObj.Get('instrument_id', '') = AInstrumentId) then
      begin
        LMatch := LIdx;
        Break;
      end;
    end;
    if LMatch < 0 then
      for LIdx := 0 to LAdaptVoiceTransfers.Count - 1 do
      begin
        if LAdaptVoiceTransfers[LIdx].JSONType <> jtObject then Continue;
        LObj := LAdaptVoiceTransfers.Objects[LIdx];
        if LObj.Get('instrument_id', '') = AInstrumentId then
        begin
          LMatch := LIdx;
          Break;
        end;
      end;
    if LMatch < 0 then Exit;

    LObj := LAdaptVoiceTransfers.Objects[LMatch];
    LScale := 1.0;
    if (LParentAdaptPct > 0) and (LAdaptPct <> LParentAdaptPct) then
      LScale := Min(1.8, ToFloat64(LAdaptPct) / LParentAdaptPct);
    LAlign01 := Min(100, LAdaptPct) / 100.0;
    TAdaptiveTimbreEffect(LEff).ApplyTransfer(
      LAlign01,
      EnsureRange(LObj.Get('low_tilt_db', 0.0) * LScale, -6.0, 6.0),
      Max(80.0, LObj.Get('formant1_hz', 400.0)),
      EnsureRange(LObj.Get('formant1_db', 0.0) * LScale, -6.0, 6.0),
      Max(250.0, LObj.Get('formant2_hz', 1500.0)),
      EnsureRange(LObj.Get('formant2_db', 0.0) * LScale, -6.0, 6.0),
      Max(800.0, LObj.Get('high_roll_hz', 8000.0)),
      EnsureRange(LObj.Get('odd_drive', 0.0) * LScale, 0.0, 1.0),
      EnsureRange(LObj.Get('even_drive', 0.0) * LScale, 0.0, 1.0),
      EnsureRange(LObj.Get('noise_fuzz', 0.0) * LScale, 0.0, 1.0),
      Max(500.0, LObj.Get('noise_hz', 2200.0)),
      EnsureRange(LObj.Get('transient_punch', 0.0) * LScale, -1.0, 1.0),
      EnsureRange(LObj.Get('mod_quirk', 0.0) * LScale, 0.0, 1.0));
  end;

  procedure PrepareArrangement;
  const
    Defaults: array[0..2] of String = ('default_bass', 'default_harmony', 'default_lead');
  var
    K, B: Integer;
    LSummary, LGraph: TJSONObject;
    LSaved: TJSONArray;
    LId: String;
    LRequestedDynamic: Boolean;
    LBarKit: TPercussionCharacter;
  begin
    LCurrentBar := -1;
    LHasDynamicPerc := False;
    LHasDynamicArrangement := False;
    if LDrums[0] <> nil then LCurrentPercKit := LDrums[0].CopySettings.Character
    else LCurrentPercKit := pcRichStudio;
    LOrchMode := LowerCase(Trim(ARequest.Get('orchestration_mode', '')));
    LRequestedDynamic := LOrchMode = 'dynamic';
    if (LOrchMode = '') and (LParentReplayMeta <> nil) then
      LOrchMode := LParentReplayMeta.Get('orchestration_mode', '');
    for K := 0 to 2 do
    begin
      LPlayingIds[K] := LInstIds[K];
      LArranged[K] := False;
    end;
    if (LOrchMode = 'lock_trio') or (ARequest.Find('sound_design') <> nil) or
       not (LMeta.Find('orchestration_summary') is TJSONObject) or
       not (LMeta.Find('production_graph') is TJSONObject) then Exit;
    if (LMeta.Find('isolation') is TJSONObject) and
      LMeta.Objects['isolation'].Get('disable_dynamic_voices', False) then Exit;
    LSummary := LMeta.Objects['orchestration_summary'];
    LGraph := LMeta.Objects['production_graph'];
    if not LSummary.Get('enabled', False) or not LSummary.Get('dynamic_mode', False) or
      not (LGraph.Find('bars') is TJSONArray) then Exit;
    LBarVoices := LGraph.Arrays['bars'];
    if LBarVoices.Count = 0 then Exit;
    LSaved := nil;
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('arranged_roles') is TJSONArray) then
      LSaved := LParentReplayMeta.Arrays['arranged_roles'];
    for K := 0 to 2 do
    begin
      { Keep an explicit replacement fixed through subsequent edits.
        Asking for dynamic mode again can release an earlier trio lock. }
      if (LSaved <> nil) and not LRequestedDynamic and not LSaved.Booleans[K] then Continue;
      if LInstIds[K] <> LSummary.Get(Defaults[K], '') then Continue;
      LArranged[K] := True;
      for B := 0 to LBarVoices.Count - 1 do
      begin
        LId := BarVoice(B, K);
        if (LId = '') or (LId = LInstIds[K]) then Continue;
        if LVoiceBank = nil then LVoiceBank := TCatalogVoiceBank.Create(LReplayRate, LExprVersion);
        if LEnabledParts[K] and TryMapRecipeIdToPhysicalKind(LId, LPhysKind) then
          LHasPotentialPhysical := True;
      end;
    end;
    if not LHasOverrideKit then
      for B := 0 to LBarVoices.Count - 1 do
        if TryParseBarPercKit(B, LBarKit) and (LBarKit <> LCurrentPercKit) then
        begin
          LHasDynamicPerc := True;
          Break;
        end;
    LHasDynamicArrangement := (LVoiceBank <> nil) or LHasDynamicPerc;
    if LHasDynamicArrangement or (LSummary.Get('enabled', False) and LSummary.Get('dynamic_mode', False)) then
      LCleanParts := StudioCleanCompanionParts(LAcousticProfile, LReplayRate);
  end;

  procedure ApplyArrangement;
  var
    K, LBus: Integer;
    LBar: Int64;
    LId: String;
    LTarget: TInstrument;
    LBarKit: TPercussionCharacter;
    LDynDrum: TPercussionInstrument;
  begin
    { Subdivisions in the performed journal do not advance the logical
      score. Rebind future attacks only, letting sounding voices finish. }
    LBar := LDrumClock.PositionAt(LMusicStream.AdmittedFrames).LogicalCell div 8;
    if LBar = LCurrentBar then Exit;
    Need((LBar >= 0) and (LBar < LBarVoices.Count) and
      (LBarVoices.Objects[Integer(LBar)].Get('bar', Int64(-1)) = LBar),
      'Saved instrument changes do not cover the logical score');
    LCurrentBar := LBar;
    if LVoiceBank <> nil then
      for K := 0 to 2 do
        if LArranged[K] and LEnabledParts[K] then
        begin
          LId := BarVoice(Integer(LBar), K);
          if (LId = '') or (LId = LPlayingIds[K]) then Continue;
          LTarget := LVoiceBank.Resolve(LId, LInstIds[K], LBindings[K].Instrument,
            K, LBindings[K].Bus, LOutput.CleanBusOffset, LBus);
          LMusicStream.SetBindingTarget(K, LTarget, LBus);
          ApplyReplayAdaptiveTimbreForBus(K, LBus, LId);
          LPlayingIds[K] := LId;
        end;
    if LHasDynamicPerc and (not LUsePhysicalDrums) and (not LHasOverrideKit) and
       TryParseBarPercKit(Integer(LBar), LBarKit) and (LBarKit <> LCurrentPercKit) then
    begin
      for K := 0 to 2 do
      begin
        LDynDrum := GetOrCreateReplayDynamicDrum(LBarKit, K);
        if LDynDrum <> nil then
          LMusicStream.SetBindingTarget(3 + K, LDynDrum.Instrument, LBindings[3 + K].Bus);
      end;
      LCurrentPercKit := LBarKit;
      LHatAuxSlot := 2;
      LSnareAuxSlot := 1;
    end;
  end;

  function UsePlayedKit(const ASource: TJSONObject; var AKit: TPercussionCharacter): Boolean;
  var
    LPhysical, LPlayed: TJSONObject;
    LSaved: TPercussionCharacter;
  begin
    Result := False;
    if (ASource = nil) or not (ASource.Find('physical_modeling') is TJSONObject) then Exit;
    LPhysical := ASource.Objects['physical_modeling'];
    if not (LPhysical.Find('drums') is TJSONObject) then Exit;
    LPlayed := LPhysical.Objects['drums'];
    if not LPlayed.Get('active', False) or not (LPlayed.Find('kit') is TJSONString) then Exit;
    Result := TryParsePercussionCharacter(LPlayed.Strings['kit'], LSaved);
    if Result then AKit := LSaved;
  end;

  procedure AppendSummaryPart(const ASeg: String);
  begin
    if Trim(ASeg) = '' then Exit;
    if LVariantSummary <> '' then LVariantSummary := LVariantSummary + ' | ';
    LVariantSummary := LVariantSummary + Trim(ASeg);
  end;

  function HashRawFileBytes(const APath: String): String;
  var
    LS: TFileStream;
    LBuf: RawByteString;
  begin
    Result := '';
    if not FileExists(APath) then Exit;
    LS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      if (LS.Size <= 0) or (LS.Size > 16 * 1024 * 1024) then Exit;
      SetLength(LBuf, Integer(LS.Size));
      LS.ReadBuffer(LBuf[1], Length(LBuf));
      Result := StudioTextHash(LBuf);
    finally
      LS.Free;
    end;
  end;
begin
  Result := nil;
  LParent := nil;
  LRoot := nil;
  LMeta := nil;
  LParentReplayMeta := nil;
  LSettings := nil;
  LReplayMeta := nil;
  LStored := nil;
  LResult := nil;
  LNoteChanges := nil;
  LLengthEdit := nil;
  LResources := nil;
  LFile := nil;
  LParentPerfDec := nil;
  LNewPerfDec := nil;
  LInpaintOpObj := nil;
  LRevertSrcPerfDec := nil;
  LParentPerfStream := nil;
  LOverlayPerfStream := nil;
  LIsRevert := False;
  LInpaintSpans := nil;
  for I := 0 to 5 do LInpaintParts[I] := False;
  LOutput := nil;
  LReplay := nil;
  LInput := nil;
  LDrumClock := nil;
  LVoiceBank := nil;
  LCleanParts := nil;
  LMusicStream := nil;
  LRetainedStyle := nil;
  FillChar(LInstruments, SizeOf(LInstruments), 0);
  FillChar(LDrums, SizeOf(LDrums), 0);
  FillChar(LDynamicKitDrums, SizeOf(LDynamicKitDrums), 0);
  LCurrentPercKit := pcRichStudio;
  LHasDynamicPerc := False;
  LHasDynamicArrangement := False;
  LAdaptVoiceTransfers := nil;
  LAuxCowbellDrum := nil;
  LAuxRimDrum := nil;
  LHatAuxSlot := 2;
  LSnareAuxSlot := 1;
  for I := 0 to 5 do LEnabledParts[I] := True;
  InitPhysicalRoleLedgers(LPhysLedgers);
  InitPhysicalDrumLedger(LPhysDrumLedger, pcStandard);
  LDrumRig := DefaultPhysicalDrumRig;
  LHasCustomDrumRig := False;
  LPhysDrumsMode := 'auto';
  LUsePhysicalStrings := False;
  LUsePhysicalDrums := False;
  LParentPhysDrumsEnabled := False;
  LReusedPhysDrums := False;
  LUseFrameArc := False;
  LPhysDrumResult := Default(TPhysicalDrumRenderResult);
  InitRoleToneRigs(LRoleToneRigs);
  LHasAnyToneRig := False;
  LExtraToneTailSec := 0.0;
  for I := 0 to 2 do
  begin
    LPhysAttacks[I] := Default(TPhysicalAttackState);
    LPhysResults[I] := Default(TPhysicalRoleRenderResult);
  end;
  try
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    LGuardLead := False;
    LNoteEdit := ARequest.Strings['kind'] = 'instrumental_regenerate';
    LIsRevert := LNoteEdit and (ARequest.Find('revert_edit') <> nil) and
      (ARequest.Find('revert_edit').JSONType = jtObject);
    LNotesChanged := False;
    LParent := ReadStudioInstrumentalParent(ACatalogRoot, ARequest);
    LParentResult := LParent.Objects['results'];
    LRootId := ARequest.Strings['replay_source_job_id'];
    LRootPlan := ARequest.Strings['replay_source_plan_sha256'];
    LRoot := ReadStudioJob(ACatalogRoot, LRootId);
    Need(((LRoot.Strings['kind'] = 'instrumental_generate') or
      (LRoot.Strings['kind'] = 'instrumental_style') or
      (LRoot.Strings['kind'] = 'instrumental_regenerate')) and
      (LRoot.Strings['status'] = 'completed'), 'Saved note source is unavailable');
    LRootResult := LRoot.Objects['results'];
    Need((LRootResult.Strings['plan_sha256'] = LRootPlan) and
      (LRootResult.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved notes differ from the previous track');
    LMetaPath := StudioJobDirectory(ACatalogRoot, LRootId) +
      PathDelim + 'instrumental-stream-completed.json';
    LMeta := ReadStudioJSON(LMetaPath);
    Need((LMeta.Strings['format'] = 'pythian.studio.instrumental.stream.v1') and
      ((StudioTextHash(LMeta.AsJSON) = LRootPlan) or (HashRawFileBytes(LMetaPath) = LRootPlan)),
      'Saved musical plan differs from its completed track');
    { The verified plan, never a current default or an edit request,
      identifies the original lead's pick noise. }
    if LMeta.Find('lead_pick_clock') <> nil then
    begin
      Need((LMeta.Find('lead_pick_clock').JSONType = jtString) and
        (LMeta.Strings['lead_pick_clock'] = LeadPickFrameClock), 'Unknown lead pick clock');
      LPhysLedgers[2].PickClock.ByFrame := True;
    end;
    if LMeta.Find('physical_arc_clock') <> nil then
    begin
      Need((LMeta.Find('physical_arc_clock').JSONType = jtString) and
        (LMeta.Strings['physical_arc_clock'] = PhysicalArcFrameClock), 'Unknown physical arc clock');
      LUseFrameArc := True;
    end;
    Need((LMeta.Arrays['roles'].Count = 3) and (LMeta.Arrays['percussion'].Count = 3),
      'This editor requires the three pitched parts and three drum parts');
    Need((LMeta.Strings['model_sha256'] = LParentResult.Strings['model_sha256']) and
      (LMeta.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved model or notes differ from the previous track');
    { Saved decision journals store exact per-cell FrameCount at the parent job's
      sample rate. Replay and edit at the parent's recorded clock (48 kHz for new
      jobs, 24 kHz for legacy jobs) so tempo and pitch stay 1:1 exact. }
    LReplayRate := LParentResult.Arrays['outputs'].Objects[0].Integers['sample_rate'];
    Need(IsSupportedStudioInstrumentalRate(LReplayRate),
      'Saved track sample clock is unsupported');
    LSettings := StudioFollowupSoundSettings(LParentResult.Objects['settings'],
      ARequest, LReplayRate);
    LDecisions := LParentResult.Objects['decisions'];
    AdmitStudioInstrumentalOutputFrames(ACatalogRoot, LDecisions.Int64s['music_frames'],
      StudioSoundTailFrames(LSettings, LReplayRate), LReplayRate);

    { Resolve AcousticProfile, Physical Strings, Adaptive Timbre, Harmonic Guard & Part Isolation }
    if LMeta.Find('acoustic_profile') <> nil then
      LAcousticProfile := DecodeStudioAcousticProfile(LMeta.Find('acoustic_profile'))
    else
      LAcousticProfile := DefaultAcousticProfile;
    LGrit01 := IfThen(LAcousticProfile.Valid, LAcousticProfile.Grit01, 0.0);
    LTonic := LSettings.Get('tonic', 0);

    LExprVersion := DefaultInstrumentExpressionVersion;
    if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) and
       (LSettings.Objects['multi_graph'].Find('expression_version') <> nil) then
      LExprVersion := Max(0, Min(1, LSettings.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)));
    if ARequest.Find('expression_version') <> nil then
    begin
      LExprVersion := Max(0, Min(1, ARequest.Integers['expression_version']));
      if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) then
      begin
        if LSettings.Objects['multi_graph'].Find('expression_version') <> nil then
          LSettings.Objects['multi_graph'].Delete('expression_version');
        LSettings.Objects['multi_graph'].Add('expression_version', LExprVersion);
      end;
      if (ARequest.Find('sound_design') = nil) and
         (LSettings.Find('instruments') <> nil) and (LSettings.Find('instruments').JSONType = jtArray) and
         (LSettings.Arrays['instruments'].Count = 3) then
      begin
        LReplayTempoUs := Round(60000000.0 / Max(40, LSettings.Get('tempo_bpm', 116)));
        LStyleHintStr := '';
        if (LMeta.Find('production_graph') <> nil) and (LMeta.Find('production_graph').JSONType = jtObject) then
          LStyleHintStr := LMeta.Objects['production_graph'].Get('style_hint', '');
        LRebuiltDesign := StudioAdaptiveSoundDesign(LStyleHintStr, LAcousticProfile, LReplayTempoUs,
          LSettings.Arrays['instruments'].Strings[0],
          LSettings.Arrays['instruments'].Strings[1],
          LSettings.Arrays['instruments'].Strings[2], LReplayRate, False, LExprVersion);
        if LRebuiltDesign <> nil then
        begin
          if LSettings.Find('sound_design') <> nil then LSettings.Delete('sound_design');
          LSettings.Add('sound_design', LRebuiltDesign);
        end;
      end;
    end;

    LParentReplayPath := StudioJobDirectory(ACatalogRoot, ARequest.Strings['parent_job_id']) +
      PathDelim + 'instrumental-reperformance.json';
    if FileExists(LParentReplayPath) then
    try
      LParentReplayMeta := ReadStudioJSON(LParentReplayPath);
    except
      FreeAndNil(LParentReplayMeta);
    end;

    LPhysEnabled := False;
    LPhysQuality := pqtStudio;
    LPhysDrumsMode := 'auto';
    LParentPhysDrumsEnabled := False;
    if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) then
    begin
      if LSettings.Objects['multi_graph'].Find('physical_strings') <> nil then
        LPhysEnabled := LSettings.Objects['multi_graph'].Booleans['physical_strings'];
      if LSettings.Objects['multi_graph'].Find('physical_quality') <> nil then
      begin
        LPhysQualStr := LowerCase(Trim(LSettings.Objects['multi_graph'].Strings['physical_quality']));
        if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
        else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
        else LPhysQuality := pqtStudio;
      end;
      if LSettings.Objects['multi_graph'].Find('physical_drums') <> nil then
        LPhysDrumsMode := StudioPhysicalDrumsMode(LSettings.Objects['multi_graph']);
      if LSettings.Objects['multi_graph'].Find('drum_rig') <> nil then
      begin
        LDrumRig := DecodePhysicalDrumRig(LSettings.Objects['multi_graph'].Find('drum_rig'));
        LHasCustomDrumRig := True;
      end;
    end;
    if (LMeta.Find('physical_modeling') <> nil) and (LMeta.Find('physical_modeling').JSONType = jtObject) then
    begin
      LPhysEnabled := LMeta.Objects['physical_modeling'].Get('enabled', LPhysEnabled);
      LPhysQualStr := LowerCase(Trim(LMeta.Objects['physical_modeling'].Get('quality', 'studio')));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
      if (LMeta.Objects['physical_modeling'].Find('drums') <> nil) and
         (LMeta.Objects['physical_modeling'].Find('drums').JSONType = jtObject) then
      begin
        LParentPhysDrumsEnabled := LMeta.Objects['physical_modeling'].Objects['drums'].Get('enabled', False);
        LPhysDrumsMode := IfThen(LParentPhysDrumsEnabled, 'on', 'off');
      end;
    end;
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('physical_modeling') <> nil) and
       (LParentReplayMeta.Find('physical_modeling').JSONType = jtObject) then
    begin
      LPhysEnabled := LParentReplayMeta.Objects['physical_modeling'].Get('enabled', LPhysEnabled);
      LPhysQualStr := LowerCase(Trim(LParentReplayMeta.Objects['physical_modeling'].Get('quality', 'studio')));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
      if (LParentReplayMeta.Objects['physical_modeling'].Find('drums') <> nil) and
         (LParentReplayMeta.Objects['physical_modeling'].Find('drums').JSONType = jtObject) then
      begin
        LParentPhysDrumsEnabled := LParentReplayMeta.Objects['physical_modeling'].Objects['drums'].Get('enabled', False);
        LPhysDrumsMode := IfThen(LParentPhysDrumsEnabled, 'on', 'off');
      end;
    end;
    LParentPhysEnabled := LPhysEnabled;
    LParentPhysQuality := LPhysQuality;
    if ARequest.Find('physical_strings') <> nil then
      LPhysEnabled := ARequest.Booleans['physical_strings'];
    if ARequest.Find('physical_quality') <> nil then
    begin
      LPhysQualStr := LowerCase(Trim(ARequest.Strings['physical_quality']));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
    end;
    if ARequest.Find('physical_drums') <> nil then
      LPhysDrumsMode := StudioPhysicalDrumsMode(ARequest);
    if ARequest.Find('drum_rig') <> nil then
    begin
      LDrumRig := DecodePhysicalDrumRig(ARequest.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end
    else if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('drum_rig') <> nil) then
    begin
      LDrumRig := DecodePhysicalDrumRig(LParentReplayMeta.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end
    else if LMeta.Find('drum_rig') <> nil then
    begin
      LDrumRig := DecodePhysicalDrumRig(LMeta.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end;

    LAdaptEnabled := False;
    LAdaptPct := 0;
    LParentAdaptPct := 0;
    if (LMeta.Find('adaptive_timbre') <> nil) and (LMeta.Find('adaptive_timbre').JSONType = jtObject) then
    begin
      LAdaptEnabled := LMeta.Objects['adaptive_timbre'].Get('enabled', False);
      LParentAdaptPct := LMeta.Objects['adaptive_timbre'].Get('alignment_pct', 0);
      LAdaptPct := LParentAdaptPct;
    end;
    if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) then
    begin
      if LSettings.Objects['multi_graph'].Find('adaptive_timbre_enabled') <> nil then
        LAdaptEnabled := LSettings.Objects['multi_graph'].Booleans['adaptive_timbre_enabled'];
      if LSettings.Objects['multi_graph'].Find('adaptive_timbre_pct') <> nil then
        LAdaptPct := Max(0, Min(100, LSettings.Objects['multi_graph'].Integers['adaptive_timbre_pct']));
    end;
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('adaptive_timbre') <> nil) and
       (LParentReplayMeta.Find('adaptive_timbre').JSONType = jtObject) then
    begin
      LAdaptEnabled := LParentReplayMeta.Objects['adaptive_timbre'].Get('enabled', LAdaptEnabled);
      LAdaptPct := LParentReplayMeta.Objects['adaptive_timbre'].Get('alignment_pct', LAdaptPct);
    end;
    if ARequest.Find('adaptive_timbre_enabled') <> nil then
      LAdaptEnabled := ARequest.Booleans['adaptive_timbre_enabled'];
    if ARequest.Find('adaptive_timbre_pct') <> nil then
      LAdaptPct := Max(0, Min(100, ARequest.Integers['adaptive_timbre_pct']));
    if not LAdaptEnabled then LAdaptPct := 0;

    LHarmGuard := False;
    if (LMeta.Find('isolation') <> nil) and (LMeta.Find('isolation').JSONType = jtObject) then
      LHarmGuard := LMeta.Objects['isolation'].Get('harmonic_clash_guard', False);
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('harmonic_clash_guard') <> nil) then
      LHarmGuard := LParentReplayMeta.Get('harmonic_clash_guard', LHarmGuard);
    LParentHarmGuard := LHarmGuard;
    if ARequest.Find('harmonic_clash_guard') <> nil then
      LHarmGuard := ARequest.Booleans['harmonic_clash_guard'];

    LAllPartsEnabled := True;
    if (ARequest.Find('enabled_parts') <> nil) and (ARequest.Find('enabled_parts').JSONType = jtArray) and
       (ARequest.Arrays['enabled_parts'].Count = 6) then
    begin
      for I := 0 to 5 do
      begin
        LEnabledParts[I] := ARequest.Arrays['enabled_parts'].Booleans[I];
        if not LEnabledParts[I] then LAllPartsEnabled := False;
      end;
    end;
    if ARequest.Find('tone_rigs') <> nil then
    begin
      ValidateStudioToneRigs(ARequest.Find('tone_rigs'));
      DecodeRoleToneRigs(ARequest.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end
    else if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('tone_rigs') <> nil) then
    begin
      DecodeRoleToneRigs(LParentReplayMeta.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end
    else if LMeta.Find('tone_rigs') <> nil then
    begin
      DecodeRoleToneRigs(LMeta.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end;

    { A re-performance can have its own releases while its nominal notes
      still belong to the root plan. Only follow a replacement journal
      bound to the immediate parent's verified performance receipt. }
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('performed_decisions') is TJSONObject) then
    begin
      Need(((StudioTextHash(LParentReplayMeta.AsJSON) = ARequest.Strings['parent_plan_sha256']) or
        (HashRawFileBytes(LParentReplayPath) = ARequest.Strings['parent_plan_sha256'])) and
        (LParentResult.Find('performed_decisions') is TJSONObject) and
        (LParentReplayMeta.Objects['performed_decisions'].AsJSON =
          LParentResult.Objects['performed_decisions'].AsJSON),
        'Saved performance differs from the parent replay');
      if LMeta.Find('performed_decisions') <> nil then LMeta.Delete('performed_decisions');
      LMeta.Add('performed_decisions', LParentReplayMeta.Objects['performed_decisions'].Clone);
    end
    else if LParentResult.Find('performed_decisions') is TJSONObject then
      Need((LMeta.Find('performed_decisions') is TJSONObject) and
        (LParentResult.Objects['performed_decisions'].AsJSON = LMeta.Objects['performed_decisions'].AsJSON),
        'Saved performance is missing its replay receipt');

    { Preserve parent performed_decisions receipt before LNoteEdit modifies LMeta }
    if (LMeta.Find('performed_decisions') <> nil) and
       (LMeta.Find('performed_decisions').JSONType = jtObject) and
       (LMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LParentPerfDec := TJSONObject(LMeta.Objects['performed_decisions'].Clone);

    { Choose score journal: performed_decisions captures post-production grooves & chords on
      v48+ tracks; legacy tracks fall back seamlessly to decisions! }
    LUsingPerformedJournal := False;
    LScoreReceipt := LDecisions;
    if (not LNoteEdit) and (LParentPerfDec <> nil) then
    begin
      LScoreReceipt := LParentPerfDec;
      LUsingPerformedJournal := True;
    end;

    LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, AProgress);
    ReportWork(AProgress, 'instrumental_plan_begin', wuItems, 0, 1);
    if ARequest.Find('note_length_pct') <> nil then LimitNoteLengths;
    LParentJournalGuarded := False;
    if LNoteEdit then
    begin
      if LIsRevert then
      begin
        LNoteChanges := RevertStudioRetainedNotes(ACatalogRoot, AJobId, LMeta,
          ARequest.Objects['revert_edit'], LFile, AProgress);
        LInpaintStartF := ARequest.Objects['revert_edit'].Int64s['start_frame'];
        LInpaintEndF := ARequest.Objects['revert_edit'].Int64s['end_frame'];
        for I := 0 to 5 do
          LInpaintParts[I] := ARequest.Objects['revert_edit'].Arrays['parts'].Booleans[I];
      end
      else
      begin
        if (LParentResult.Find('style_candidate') <> nil) and
          (LParentResult.Objects['style_candidate'].Get('status', '') = 'ready') then
          LRetainedStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
            LParentResult.Objects['style_candidate'].Strings['sha256'], AProgress), nil, nil, AProgress);
        LNoteChanges := EditStudioRetainedNotes(ACatalogRoot, AJobId, LMeta,
          ARequest.Objects['note_edit'], LFile, AProgress, LInpaintSpans, LRetainedStyle);
        LInpaintStartF := ARequest.Objects['note_edit'].Int64s['start_frame'];
        LInpaintEndF := ARequest.Objects['note_edit'].Int64s['end_frame'];
        for I := 0 to 5 do
          LInpaintParts[I] := ARequest.Objects['note_edit'].Arrays['parts'].Booleans[I];
        { Validate any request-supplied resolved_spans masks strictly so malformed or
          short armed_parts arrays are rejected rather than silently widening scope. }
        if ARequest.Objects['note_edit'].Find('resolved_spans') <> nil then
        begin
          Need(ARequest.Objects['note_edit'].Find('resolved_spans').JSONType = jtArray,
            'note_edit.resolved_spans must be an array');
          LSpansArr := ARequest.Objects['note_edit'].Arrays['resolved_spans'];
          for I := 0 to LSpansArr.Count - 1 do
          begin
            Need(LSpansArr[I].JSONType = jtObject, 'note_edit.resolved_spans entry must be an object');
            if LSpansArr.Objects[I].Find('armed_parts') <> nil then
              Need((LSpansArr.Objects[I].Find('armed_parts').JSONType = jtArray) and
                   (LSpansArr.Objects[I].Arrays['armed_parts'].Count = 6),
                'note_edit.resolved_spans armed_parts must contain 6 booleans');
          end;
        end;
      end;
      FreeAndNil(LFile);
      LDecisions := LNoteChanges.Objects['decisions'];
      LScoreReceipt := LDecisions;
      LNotesChanged := LNoteChanges.Objects['edit_report'].Int64s['changed_cells'] > 0;

      { If the parent track had a post-production performed_decisions journal, splice ONLY
        the edited/reverted (Parts, [StartFrame..EndFrame)) onto it so untouched tracks and
        bars remain 100% bit-exact performed audio! }
      if LParentPerfDec <> nil then
      begin
        LParentJournalGuarded := StudioJournalHasHarmonicGuard(LMeta, LParentPerfDec);
        LParentPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LParentPerfDec, AProgress);
        LOriginalNotes := nil;
        try
          if not LIsRevert and LInpaintParts[2] and not (LInpaintParts[0] or LInpaintParts[1] or
             LInpaintParts[3] or LInpaintParts[4] or LInpaintParts[5]) and
             not ARequest.Objects['note_edit'].Get('harmony', False) and
             not ARequest.Objects['note_edit'].Get('rhythm', False) then
          begin
            LOriginalNotes := OpenStudioDecisionJournal(ACatalogRoot, LMeta.Objects['decisions'], AProgress);
            LGuardLead := LHarmGuard and StudioJournalHasHarmonicGuard(LMeta, LParentPerfDec);
          end;
          if LIsRevert then
          begin
            LRevSrcId := Trim(ARequest.Objects['revert_edit'].Strings['source_job_id']);
            LRevertSrcPerfDec := LoadStudioJournalReceipt(ACatalogRoot, LRevSrcId,
              True, LSourcePerformed);
            Need(LRevertSrcPerfDec <> nil, 'Missing retained journal for the restore source');
            LOverlayPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LRevertSrcPerfDec, AProgress);
          end
          else
            LOverlayPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LDecisions, AProgress);

          if (not LIsRevert) and (not LNotesChanged) and
             (LDecisions.Strings['sha256'] = LMeta.Objects['decisions'].Strings['sha256']) then
          begin
            { Zero logical cells changed: retain exact parent performed journal so an
              unchanged Hold is NEVER overwritten into an Attack by overlaying the
              unperformed logical journal! }
            LNewPerfDec := TJSONObject(LParentPerfDec.Clone);
            LPerfChanged := 0;
            if LOriginalNotes <> nil then
            begin
              LNoteChanges.Objects['edit_report'].Add('lead_mapping', 'played_attacks');
              LNoteChanges.Objects['edit_report'].Add('repitched_cells', 0);
            end;
          end
          else
            LNewPerfDec := SpliceStudioDecisionJournal(ACatalogRoot, AJobId, '-performed',
              LParentPerfStream, LOverlayPerfStream, LInpaintParts, LInpaintStartF, LInpaintEndF,
              False, False, LPerfChanged, LPerfActS, LPerfActE, AProgress, LOriginalNotes, LGuardLead,
              LNoteChanges.Objects['edit_report'], LInpaintSpans);
          if LPerfChanged > 0 then LNotesChanged := True;
        finally
          LOriginalNotes.Free;
          FreeAndNil(LOverlayPerfStream);
          FreeAndNil(LParentPerfStream);
          FreeAndNil(LRevertSrcPerfDec);
        end;
        LRelPerfChanged := 0;
        LRelPerfStartF := -1;
        LRelPerfEndF := -1;
        if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
          ApplyAuthoritativeRelationshipEdit(ACatalogRoot, AJobId,
            ARequest.Objects['note_edit'], LMeta, LDecisions,
            LNewPerfDec, LNotesChanged, LInpaintParts, LInpaintStartF, LInpaintEndF,
            LRelPerfChanged, LRelPerfStartF, LRelPerfEndF, AProgress);
        if LRelPerfChanged > 0 then
        begin
          if LPerfChanged = 0 then
          begin
            LPerfActS := LRelPerfStartF;
            LPerfActE := LRelPerfEndF;
          end
          else
          begin
            LPerfActS := Min(LPerfActS, LRelPerfStartF);
            LPerfActE := Max(LPerfActE, LRelPerfEndF);
          end;
          Inc(LPerfChanged, LRelPerfChanged);
        end;
        if LNoteChanges.Objects['edit_report'].Find('logical_changed_cells') = nil then
          LNoteChanges.Objects['edit_report'].Add('logical_changed_cells',
            LNoteChanges.Objects['edit_report'].Int64s['changed_cells']);
        if LNoteChanges.Objects['edit_report'].Find('performed_changed_cells') <> nil then
          LNoteChanges.Objects['edit_report'].Int64s['performed_changed_cells'] := LPerfChanged
        else
          LNoteChanges.Objects['edit_report'].Add('performed_changed_cells', LPerfChanged);
        if LPerfChanged > 0 then
        begin
          if LNoteChanges.Objects['edit_report'].Find('performed_start_frame') <> nil then
            LNoteChanges.Objects['edit_report'].Int64s['performed_start_frame'] := LPerfActS
          else
            LNoteChanges.Objects['edit_report'].Add('performed_start_frame', LPerfActS);
          if LNoteChanges.Objects['edit_report'].Find('performed_end_frame') <> nil then
            LNoteChanges.Objects['edit_report'].Int64s['performed_end_frame'] := LPerfActE
          else
            LNoteChanges.Objects['edit_report'].Add('performed_end_frame', LPerfActE);
          if LNoteChanges.Objects['edit_report'].Int64s['changed_cells'] = 0 then
          begin
            LNoteChanges.Objects['edit_report'].Int64s['actual_start_frame'] := LPerfActS;
            LNoteChanges.Objects['edit_report'].Int64s['actual_end_frame'] := LPerfActE;
          end;
        end;
        LScoreReceipt := LNewPerfDec;
        LUsingPerformedJournal := True;
        if LMeta.Find('performed_decisions') <> nil then
          LMeta.Delete('performed_decisions');
        LMeta.Add('performed_decisions', LNewPerfDec.Clone);
      end
      else if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
      begin
        LRelPerfChanged := 0;
        LRelPerfStartF := -1;
        LRelPerfEndF := -1;
        ApplyAuthoritativeRelationshipEdit(ACatalogRoot, AJobId,
          ARequest.Objects['note_edit'], LMeta, LDecisions,
          LNewPerfDec, LNotesChanged, LInpaintParts, LInpaintStartF, LInpaintEndF,
          LRelPerfChanged, LRelPerfStartF, LRelPerfEndF, AProgress);
      end;

      LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, AProgress);
      LMeta.Delete('decisions');
      LMeta.Add('decisions', LDecisions.Clone);
      LMeta.Delete('settings');
      LMeta.Add('settings', LSettings.Clone);
      LMeta.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
      LMeta.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
      LMeta.Booleans['learning_performed'] := False;
      if LMeta.Find('note_edit') <> nil then LMeta.Delete('note_edit');
      if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
        LMeta.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      if LMeta.Find('revert_edit') <> nil then LMeta.Delete('revert_edit');
      if LIsRevert then
        LMeta.Add('revert_edit', ARequest.Objects['revert_edit'].Clone);
      if LMeta.Find('edit_report') <> nil then LMeta.Delete('edit_report');
      LMeta.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);

      { Build structured inpaint_op provenance record for Git-Blame & version history }
      LInpaintOpObj := TJSONObject.Create;
      LInpaintOpObj.Add('op_kind', IfThen(LIsRevert, 'revert', 'inpaint'));
      if LGuardLead then LInpaintOpObj.Add('performed_lead_guard', True);
      LInpaintOpObj.Add('start_frame', LInpaintStartF);
      LInpaintOpObj.Add('end_frame', LInpaintEndF);
      LPartsArrJson := TJSONArray.Create;
      for I := 0 to 5 do LPartsArrJson.Add(LInpaintParts[I]);
      LInpaintOpObj.Add('parts', LPartsArrJson);
      if LIsRevert then
      begin
        LInpaintOpObj.Add('source_rev_job_id', Trim(ARequest.Objects['revert_edit'].Strings['source_job_id']));
        LInpaintOpObj.Add('reverted_job_id', Trim(ARequest.Objects['revert_edit'].Get('reverted_job_id', '')));
        LInpaintOpObj.Add('mode', Trim(ARequest.Objects['revert_edit'].Get('mode', 'edit_part')));
        LInpaintOpObj.Add('seed', Int64(0));
        LInpaintOpObj.Add('harmony', False);
        LInpaintOpObj.Add('rhythm', False);
      end
      else
      begin
        LInpaintOpObj.Add('seed', ARequest.Objects['note_edit'].Int64s['seed']);
        LInpaintOpObj.Add('harmony', ARequest.Objects['note_edit'].Booleans['harmony']);
        LInpaintOpObj.Add('rhythm', ARequest.Objects['note_edit'].Booleans['rhythm']);
      end;
      if (ARequest.Find('inpaint_meta') <> nil) and (ARequest.Find('inpaint_meta').JSONType = jtObject) then
      begin
        LInpaintOpObj.Add('label', Trim(ARequest.Objects['inpaint_meta'].Get('label', '')));
        LInpaintOpObj.Add('start_bar', ARequest.Objects['inpaint_meta'].Get('start_bar', 0));
        LInpaintOpObj.Add('end_bar', ARequest.Objects['inpaint_meta'].Get('end_bar', 0));
        LInpaintOpObj.Add('guidance_summary', Trim(ARequest.Objects['inpaint_meta'].Get('guidance_summary', '')));
        if Trim(ARequest.Objects['inpaint_meta'].Get('section_id', '')) <> '' then
          LInpaintOpObj.Add('section_id', Trim(ARequest.Objects['inpaint_meta'].Get('section_id', '')));
        if Trim(ARequest.Objects['inpaint_meta'].Get('section_kind', '')) <> '' then
          LInpaintOpObj.Add('section_kind', Trim(ARequest.Objects['inpaint_meta'].Get('section_kind', '')));
      end
      else
      begin
        LInpaintOpObj.Add('label', Trim(ARequest.Get('variant_label', '')));
        LInpaintOpObj.Add('start_bar', 0);
        LInpaintOpObj.Add('end_bar', 0);
        LInpaintOpObj.Add('guidance_summary', '');
      end;
      if LMeta.Find('inpaint_op') <> nil then LMeta.Delete('inpaint_op');
      LMeta.Add('inpaint_op', LInpaintOpObj.Clone);
    end;
    LSound := Default(TMusicalSound);
    LHasSound := LMeta.Find('applied_sound') <> nil;
    if LHasSound then
    begin
      LSound.CutoffHz := LMeta.Objects['applied_sound'].Integers['cutoff_hz'];
      LSound.SustainPercent := LMeta.Objects['applied_sound'].Integers['sustain_percent'];
    end;
    LHasOverrideKit := False;
    LOverrideKit := pcStandard;
    if (ARequest.Find('percussion_kit') <> nil) and (ARequest.Find('percussion_kit').JSONType = jtString) then
    begin
      LKitKey := LowerCase(Trim(ARequest.Strings['percussion_kit']));
      if (LKitKey <> '') and (LKitKey <> 'auto') and TryParsePercussionCharacter(LKitKey, LOverrideKit) then
        LHasOverrideKit := True;
    end;

    LHasPotentialPhysical := False;
    SetLength(LBindings, 6);
    for I := 0 to 2 do
    begin
      Need((LSettings.Find('sound_design') <> nil) or
        (LMeta.Get('instrument_template', '') = 'primary-synth-v1'),
        'Choose full instrument recipes for this saved track');
      LInstIds[I] := Trim(LSettings.Arrays['instruments'].Strings[I]);
      LPhysLedgers[I].DefaultInstrumentId := LInstIds[I];
      LPhysLedgers[I].ToneRig := LRoleToneRigs[I];
      if LAdaptEnabled and (LAdaptPct > 0) then
        LPhysLedgers[I].AdaptiveAlignment01 := LAdaptPct / 100.0
      else
        LPhysLedgers[I].AdaptiveAlignment01 := 0.0;
      if LEnabledParts[I] and TryMapRecipeIdToPhysicalKind(LInstIds[I], LPhysKind) then
        LHasPotentialPhysical := True;
      LInstruments[I] := CreateStudioRecipeInstrument(StudioPlaylistInstrumentZones,
        LInstIds[I], LSound,
        LHasSound and ((LMeta.Objects['applied_sound'].Find('part') = nil) or
          (LMeta.Objects['applied_sound'].Integers['part'] < 0) or
          (LMeta.Objects['applied_sound'].Integers['part'] = I)), LReplayRate,
        LSettings, I, LExprVersion);
      LBindings[I].Instrument := LInstruments[I].Instrument;
      LRecipeJSON := EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe);
      if LMeta.Arrays['roles'].Objects[I].Find('instrument_recipe') <> nil then
        LMeta.Arrays['roles'].Objects[I].Delete('instrument_recipe');
      if LSettings.Find('sound_design') <> nil then
        LMeta.Arrays['roles'].Objects[I].Strings['instrument_id'] := 'operator-patch-v1-' +
          HashNativeText(WriteNativeJSON(LRecipeJSON, 262144));
      LMeta.Arrays['roles'].Objects[I].Add('instrument_recipe', LRecipeJSON);
      LBindings[I].Bus := LMeta.Arrays['roles'].Objects[I].Integers['output_bus'];
      LBindings[I].MaximumTones := 128;

      LRow := LMeta.Arrays['percussion'].Objects[I];
      LDrumSettings := DecodeStudioPercussionSettings(LRow, LReplayRate);
      if LHasOverrideKit then
      begin
        LDrumSettings.Character := LOverrideKit;
        if LRow.Find('character') <> nil then
          LRow.Integers['character'] := Ord(LOverrideKit)
        else
          LRow.Add('character', Ord(LOverrideKit));
      end;
      LDrums[I] := TPercussionInstrument.Create(LReplayRate, LDrumSettings);
      LDrumKeys[I] := PercussionKey(LDrumSettings.Kind);
      LBindings[I + 3].Instrument := LDrums[I].Instrument;
      LBindings[I + 3].Bus := LRow.Integers['output_bus'];
      LBindings[I + 3].MaximumTones := 1;
      LBindings[I + 3].GateFrames :=
        SampleFramesFromSeconds(LDrumSettings.GateSeconds, LReplayRate);
    end;

    LOptions := DefaultInstrumentStreamOptions(LScoreReceipt.Int64s['music_frames']);
    PrepareArrangement;
    LMixRecipe := StudioSoundMix(LSettings, LReplayRate);
    if LExtraToneTailSec > 0.0 then
      LMixRecipe.TailSeconds := Max(LMixRecipe.TailSeconds, Min(8.0, 1.0 + LExtraToneTailSec));
    LResources := StudioInstrumentalOutputEstimateFrames(LOptions.MusicFrames,
      Max(StudioSoundTailFrames(LSettings, LReplayRate),
        SampleFramesFromSeconds(LMixRecipe.TailSeconds, LReplayRate)), LReplayRate);
    LOptions.TailFrames := LResources.Int64s['tail_frames'];
    LOptions.Seed := LMeta.Int64s['seed'];
    LOptions.VoiceLimit := LMeta.Integers['voice_limit'];
    LOptions.WorkLimit := LMeta.Integers['work_limit'];

    { Apply Adaptive Timbre override cleanly onto part buses (and clean companion buses
      for dynamic voice switching) when enabled. }
    if LAdaptEnabled and (LAdaptPct > 0) and
       (LMeta.Find('adaptive_timbre') <> nil) and (LMeta.Find('adaptive_timbre').JSONType = jtObject) and
       (LMeta.Objects['adaptive_timbre'].Find('parts') <> nil) and
       (LMeta.Objects['adaptive_timbre'].Find('parts').JSONType = jtArray) then
    begin
      if (LMeta.Objects['adaptive_timbre'].Find('voice_transfers') <> nil) and
         (LMeta.Objects['adaptive_timbre'].Find('voice_transfers').JSONType = jtArray) then
        LAdaptVoiceTransfers := LMeta.Objects['adaptive_timbre'].Arrays['voice_transfers'];
      for I := 0 to Min(2, LMeta.Objects['adaptive_timbre'].Arrays['parts'].Count - 1) do
      begin
        LPartAdaptObj := LMeta.Objects['adaptive_timbre'].Arrays['parts'].Objects[I];
        PrependReplayAdaptiveFx(LMixRecipe.Parts[I].Effects, LPartAdaptObj,
          LAdaptPct, LParentAdaptPct, LReplayRate);
        if I <= High(LCleanParts) then
          PrependAdaptiveFx(LCleanParts[I].Effects, DefaultAdaptiveTimbreTransfer, LReplayRate, True);
      end;
    end;

    { Append per-role pedalboard / FX rack onto non-physical/electronic part buses;
      physical string roles receive their exact WDF amp + post-amp pedal chain
      inside RenderPhysicalRoleStemsParallel (now active on Guided Inpaint & Revert too!). }
    LActiveKit := LDrums[0].CopySettings.Character;
    { Physical rendering elects one kit from the arranged hits. A saved
      child may have a different winner than the root or its template. }
    if not LHasOverrideKit and not UsePlayedKit(LParentReplayMeta, LActiveKit) then
      UsePlayedKit(LMeta, LActiveKit);
    InitPhysicalDrumLedger(LPhysDrumLedger, LActiveKit);
    if LHasCustomDrumRig then
    begin
      LPhysDrumLedger.HasCustomRig := True;
      LPhysDrumLedger.Rig := LDrumRig;
    end;
    LHasAnyDrumEnabled := LEnabledParts[3] or LEnabledParts[4] or LEnabledParts[5];
    LUsePhysicalStrings := LPhysEnabled and LHasPotentialPhysical and
      (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames);
    if LPhysDrumsMode = 'off' then
      LUsePhysicalDrums := False
    else if LPhysDrumsMode = 'on' then
      LUsePhysicalDrums := LHasAnyDrumEnabled and (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames)
    else
      LUsePhysicalDrums := LPhysEnabled and LHasAnyDrumEnabled and
        (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames);
    LUsePhysicalPath := LUsePhysicalStrings or LUsePhysicalDrums;
    if LHasAnyToneRig then
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) and
           (not (LUsePhysicalStrings and TryMapRecipeIdToPhysicalKind(LInstIds[I], LPhysKind))) then
          AppendToneRigEffects(LMixRecipe.Parts[I].Effects, LRoleToneRigs[I], False, LReplayRate);

    for I := 0 to 5 do
    begin
      LUserLevels[I] := 1.0;
      if (LSettings.Find('levels') <> nil) and (LSettings.Find('levels').JSONType = jtArray) and
         (I < LSettings.Arrays['levels'].Count) then
        LUserLevels[I] := Max(0.0, Min(2.0, LSettings.Arrays['levels'].Floats[I] / 100.0));
      if not LEnabledParts[I] then
        LUserLevels[I] := 0.0;
    end;

    LOutput := TStudioInstrumentalOutput.Create(ACatalogRoot, AJobId,
      LReplayRate, LResources.Int64s['frame_count'],
      LSettings.Arrays['levels'], LOptions.Seed, LMixRecipe, LCleanParts);
    { Validate against the source clock. A new sound may request a different
      effects tail, which continues the last bar as on first playback. }
    LHasPlayback := LOutput.RestoreProductionPlayback(LMeta, LAcousticProfile,
      LMeta.Get('completed_frames', Int64(0)));

    LUsePhysicalStrings := LUsePhysicalStrings and (not LOutput.MasterOnly);
    LUsePhysicalDrums := LUsePhysicalDrums and (not LOutput.MasterOnly);
    LUsePhysicalPath := LUsePhysicalStrings or LUsePhysicalDrums;
    LJournalGuarded := StudioJournalHasHarmonicGuard(LMeta, LScoreReceipt);
    LUseCustomLoop := LUsePhysicalPath or LHarmGuard or (not LAllPartsEnabled) or
      LUsingPerformedJournal or LHasDynamicArrangement;
    LPhysAnyRendered := False;

    ReportWork(AProgress, 'instrumental_render', wuFrames, 0, LResources.Int64s['frame_count']);

    if not LUseCustomLoop then
    begin
      LReplay := TMusicDecisionReplay.Create(LFile, LBindings, LOutput.Graph, LOptions);
      if (Length(LBindings) > 2) and LRoleToneRigs[2].Enabled then
        LReplay.SetMotionDepth(2, LRoleToneRigs[2].ToneMotion, LRoleToneRigs[2].PitchMotion,
          LRoleToneRigs[2].AttackDynamics);
      while LReplay.ReadOutputs(2048, LOutput.StemBusIndices, LMaster, LStems, AProgress) do
      begin
        if Assigned(ACheck) then ACheck;
        LOutput.ApplyReplayArc(LMaster, LStems);
        LOutput.Append(LMaster, LStems);
        ReportWork(AProgress, 'instrumental_render', wuFrames, LReplay.Position,
          LResources.Int64s['frame_count']);
      end;
      Need(LReplay.State = issCompleted, 'Saved score playback did not complete');
      LReplayStats := LReplay.Stats;
      LRenderedFrames := LReplay.Position;
    end
    else
    begin
      LInput := TMusicReplayInput.Create(LFile, LOptions.MusicFrames);
      LMusicStream := TInstrumentMusicStream.Create(LBindings, LOutput.Graph, LOptions);
      if (Length(LBindings) > 2) and LRoleToneRigs[2].Enabled then
        LMusicStream.SetMotionDepth(2, LRoleToneRigs[2].ToneMotion, LRoleToneRigs[2].PitchMotion,
          LRoleToneRigs[2].AttackDynamics);
      LPrevFrame := nil;
      if LUsePhysicalDrums or LHasDynamicArrangement then
        LDrumClock := TStudioDrumClock.Create(ACatalogRoot, LDecisions, LMeta, AProgress);

      if LUsePhysicalPath then
      begin
        LPhysCapFrames := Max(Int64(4096), LResources.Int64s['frame_count'] + 4096);
        SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
        for LStemIdx := 0 to 5 do
          SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
        LPbufBlockStart := nil;
        LPbufBlockLen := nil;
        LRecFrames := 0;
        LRecBlocks := 0;
      end;

      while LMusicStream.State = issReady do
      begin
        if Assigned(ACheck) then ACheck;
        if LMusicStream.NeedsInput then
        begin
          LStepCounter := LInput.Stats.ReadCells;
          LCell := LInput.ReadCell(AProgress);
          if LHasDynamicArrangement then ApplyArrangement;
          LCurFrame := CopyChordFrame(LCell.Parts);
          if Length(LCell.Gates) > 0 then
            LCurGates := Copy(LCell.Gates)
          else
            LCurGates := nil;

          { 1. Optional Universal Harmonic Consonance Guard (A/B testable on any song!) }
          { Production has already resolved the performed journal against its
            original step clock. A second guard would treat subdivisions as steps. }
          if LHarmGuard and not LJournalGuarded then
          begin
            if LNoteEdit and LParentJournalGuarded then
            begin
              if not LIsRevert then
              begin
                LCellStart := LMusicStream.AdmittedFrames;
                if ((Length(LInpaintSpans) > 0) and
                    StudioSpanIntersects(LInpaintSpans, LCellStart, LCellStart + LCell.FrameCount, -1)) or
                   ((Length(LInpaintSpans) = 0) and
                    (LCellStart + LCell.FrameCount > LInpaintStartF) and (LCellStart < LInpaintEndF)) then
                begin
                  ApplyUniversalHarmonicGuard(LCurFrame, LStepCounter mod 8, LPlayingIds[1], LGrit01);
                  for R := 0 to Min(2, High(LCurFrame)) do
                    if (not LInpaintParts[R]) or
                       ((Length(LInpaintSpans) > 0) and
                        (not StudioSpanIntersects(LInpaintSpans, LCellStart, LCellStart + LCell.FrameCount, R))) then
                    begin
                      LCurFrame[R].Action := LCell.Parts[R].Action;
                      LCurFrame[R].Tones := Copy(LCell.Parts[R].Tones);
                    end;
                end;
              end;
            end
            else
              ApplyUniversalHarmonicGuard(LCurFrame, LStepCounter mod 8, LPlayingIds[1], LGrit01);
          end;

          { 2. Selective Part Isolation (mute disabled parts cleanly before synthesis) }
          if not LAllPartsEnabled then
            for R := 0 to Min(5, High(LCurFrame)) do
              if not LEnabledParts[R] then
              begin
                LCurFrame[R].Action := caRest;
                LCurFrame[R].Tones := nil;
                if R <= High(LCurGates) then LCurGates[R] := Default(TMusicAttackGate);
              end;

          SanitizeChordFrameTransition(LCurFrame, LPrevFrame);

          { 3. Capture Physical String note ledgers when Physical Strings enabled }
          if LUsePhysicalStrings and (LCell.FrameCount > 0) then
          begin
            LCellStart := LMusicStream.AdmittedFrames;
            for R := 0 to Min(2, High(LCurFrame)) do
            begin
              if not LEnabledParts[R] then Continue;
              LPhysicalExpr := DefaultMusicalExpression;
              if R <= High(LCell.Expression) then
                LPhysicalExpr := LCell.Expression[R];
              LPhysicalGate := Default(TMusicAttackGate);
              if R <= High(LCurGates) then LPhysicalGate := LCurGates[R];
              if CapturePhysicalRoleCell(LPhysLedgers[R], LPhysAttacks[R], LCurFrame[R],
                LPlayingIds[R], LCellStart, LCell.FrameCount,
                LPhysicalExpr, LPhysicalGate) then
              begin
                LCurFrame[R] := Default(TChordVoice);
                if R <= High(LCurGates) then LCurGates[R] := Default(TMusicAttackGate);
              end;
            end;
          end;

          { 3b. Capture Physical Percussion hit ledger when Physical Drums enabled }
          if LUsePhysicalDrums and (LCell.FrameCount > 0) then
          begin
            LCellStart := LMusicStream.AdmittedFrames;
            for R := 3 to Min(5, High(LCurFrame)) do
            begin
              if (not LEnabledParts[R]) or (LCurFrame[R].Action <> caAttack) or
                 (Length(LCurFrame[R].Tones) = 0) then
                Continue;
              LVelocityPercent := 100;
              if R <= High(LCell.Expression) then
                LVelocityPercent := LCell.Expression[R].VelocityPercent;
              LHitDelay := 0;
              if R <= High(LCurGates) then LHitDelay := LCurGates[R].Timing.DelayFrames;
              LDrumHitInput := ScoredDrumHit(LDrumClock.PositionAt(LCellStart),
                LCellStart + LHitDelay, LDrumClock.SeedIndex(LCellStart, LStepCounter),
                R, LCurFrame[R].Tones[0],
                LVelocityPercent, LActiveKit);
              AppendPhysicalDrumHit(LPhysDrumLedger, LDrumHitInput);
              LCurFrame[R] := Default(TChordVoice);
              if R <= High(LCurGates) then LCurGates[R] := Default(TMusicAttackGate);
            end;
          end;

          { 4. Dynamic per-step aux percussion routing on Hat/Aux bus (Part 5: 56=Cowbell,
               37=Clave/Rim) & Snare bus (Part 4: 37=Rim) so performed_decisions replay
               matches live TInstrumentalMusicStream cleanly without SelectZones mismatch. }
          if (Length(LCurFrame) > 5) and (LCurFrame[5].Action = caAttack) and
             (Length(LCurFrame[5].Tones) > 0) then
          begin
            if LCurFrame[5].Tones[0].Pitch = PercussionKey(pkCowbell) then
              LDesiredHatSlot := 3
            else if LCurFrame[5].Tones[0].Pitch = PercussionKey(pkRim) then
              LDesiredHatSlot := 4
            else
            begin
              LDesiredHatSlot := 2;
              if LCurFrame[5].Tones[0].Pitch <> LDrumKeys[2] then
                LCurFrame[5].Tones[0].Pitch := LDrumKeys[2];
            end;
          end
          else
            LDesiredHatSlot := 2;
          if LDesiredHatSlot <> LHatAuxSlot then
          begin
            if LHasDynamicPerc and (not LUsePhysicalDrums) then
              LMusicStream.SetBindingTarget(5, GetOrCreateReplayDynamicDrum(LCurrentPercKit, LDesiredHatSlot).Instrument, LBindings[5].Bus)
            else if LDesiredHatSlot = 3 then
            begin
              if LAuxCowbellDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkCowbell, LReplayRate);
                LAuxDrumSettings.Character := LDrums[2].CopySettings.Character;
                LAuxCowbellDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(5, LAuxCowbellDrum.Instrument, LBindings[5].Bus);
            end
            else if LDesiredHatSlot = 4 then
            begin
              if LAuxRimDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkRim, LReplayRate);
                LAuxDrumSettings.Character := LDrums[2].CopySettings.Character;
                LAuxRimDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(5, LAuxRimDrum.Instrument, LBindings[5].Bus);
            end
            else
              LMusicStream.SetBindingTarget(5, LDrums[2].Instrument, LBindings[5].Bus);
            LHatAuxSlot := LDesiredHatSlot;
          end;

          if (Length(LCurFrame) > 4) and (LCurFrame[4].Action = caAttack) and
             (Length(LCurFrame[4].Tones) > 0) then
          begin
            if LCurFrame[4].Tones[0].Pitch = PercussionKey(pkRim) then
              LDesiredSnareSlot := 4
            else
            begin
              LDesiredSnareSlot := 1;
              if (LCurFrame[4].Tones[0].Pitch <> LDrumKeys[1]) and
                 (not (LCurFrame[4].Tones[0].Pitch in [48, 45, 41])) then
                LCurFrame[4].Tones[0].Pitch := LDrumKeys[1];
            end;
          end
          else
            LDesiredSnareSlot := 1;
          if LDesiredSnareSlot <> LSnareAuxSlot then
          begin
            if LHasDynamicPerc and (not LUsePhysicalDrums) then
              LMusicStream.SetBindingTarget(4, GetOrCreateReplayDynamicDrum(LCurrentPercKit, LDesiredSnareSlot).Instrument, LBindings[4].Bus)
            else if LDesiredSnareSlot = 4 then
            begin
              if LAuxRimDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkRim, LReplayRate);
                LAuxDrumSettings.Character := LDrums[1].CopySettings.Character;
                LAuxRimDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(4, LAuxRimDrum.Instrument, LBindings[4].Bus);
            end
            else
              LMusicStream.SetBindingTarget(4, LDrums[1].Instrument, LBindings[4].Bus);
            LSnareAuxSlot := LDesiredSnareSlot;
          end;

          if (Length(LCurFrame) > 3) and (LCurFrame[3].Action = caAttack) and
             (Length(LCurFrame[3].Tones) > 0) and (LCurFrame[3].Tones[0].Pitch <> LDrumKeys[0]) then
            LCurFrame[3].Tones[0].Pitch := LDrumKeys[0];

          { On first playback production gives physical players a per-cell
            release, while pitched synth voices run until a new note or rest.
            Never apply a physical gate to their sustained binding. }
          LCurExpr := LCell.Expression;
          if LUsingPerformedJournal then
          begin
            LCurExpr := Copy(LCell.Expression);
            for R := 0 to Min(2, Min(High(LCurGates), High(LCurExpr))) do
              if (LCurFrame[R].Action = caAttack) and (LBindings[R].GateFrames = 0) then
                ProjectPitchedSynthAttack(LCurGates[R], LCurExpr[R].GatePercent);
          end;
          LMusicStream.AdmitFrame(LCurFrame, LCell.FrameCount,
            AProgress, LCurExpr, LCurGates);
        end;

        if not LMusicStream.ReadOutputs(2048, LOutput.StemBusIndices, LMaster, LStems, AProgress) then
          Break;

        LBlockArc := LOutput.ApplyReplayArc(LMaster, LStems);
        if not LUsePhysicalPath then
        begin
          LOutput.Append(LMaster, LStems);
          ReportWork(AProgress, 'instrumental_render', wuFrames, LMusicStream.Position,
            LResources.Int64s['frame_count']);
        end
        else
        begin
          LBlockLen := Length(LMaster) div 2;
          if LRecFrames + LBlockLen > LPhysCapFrames then
          begin
            LPhysCapFrames := Max(LPhysCapFrames * 2, LRecFrames + LBlockLen + 4096);
            SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
            for LStemIdx := 0 to 5 do
              SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
          end;
          if LRecBlocks >= Length(LPbufBlockStart) then
          begin
            SetLength(LPbufBlockStart, Max(256, Length(LPbufBlockStart) * 2));
            SetLength(LPbufBlockLen, Length(LPbufBlockStart));
            SetLength(LPbufArc, Length(LPbufBlockStart));
          end;
          LPbufArc[LRecBlocks] := LBlockArc;
          LPbufBlockStart[LRecBlocks] := LRecFrames;
          LPbufBlockLen[LRecBlocks] := LBlockLen;
          for LFrameIdx := 0 to Integer(LBlockLen) - 1 do
          begin
            LGlobalFrameIdx := LRecFrames + LFrameIdx;
            LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     := ToFloat32(LMaster[LFrameIdx * 2]);
            LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] := ToFloat32(LMaster[LFrameIdx * 2 + 1]);
            for LStemIdx := 0 to 5 do
            begin
              LPbufStems[LStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := ToFloat32(LStems[LStemIdx][LFrameIdx * 2]);
              LPbufStems[LStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := ToFloat32(LStems[LStemIdx][LFrameIdx * 2 + 1]);
            end;
          end;
          Inc(LRecFrames, LBlockLen);
          Inc(LRecBlocks);
        end;
      end;

      Need(LMusicStream.State = issCompleted, 'Custom score playback did not complete');
      LReplayStats := LInput.Stats;
      LRenderedFrames := LMusicStream.Position;

      if LUsePhysicalPath and (LRecFrames > 0) then
      begin
        if (not LMixRecipe.BypassEffects) and (Length(LMixRecipe.MasterEffects) > 0) then
          LPhysDeltaScale := 0.90
        else if LMixRecipe.StemGain > 1E-6 then
          LPhysDeltaScale := LMixRecipe.MasterGain / LMixRecipe.StemGain
        else
          LPhysDeltaScale := 1.0;

        { [v54-OBS-02] Fast partial-stem physical WAV reuse on Guided Inpaint / Revert:
          when a physical-string role R (0=Bass, 1=Chords, 2=Lead) was NOT edited and
          sound/rig/level/engine settings match parent, stream parent's pre-rendered stem
          WAV directly instead of re-running 15-40 min of physical string simulation! }
        for R := 0 to 2 do
        begin
          LReusedPhysRole[R] := False;
          LOrigLedgerCount[R] := LPhysLedgers[R].Count;
        end;
        LEditHarmOrRhy := (LNoteEdit) and (not LIsRevert) and
          (ARequest.Find('note_edit') <> nil) and
          (ARequest.Objects['note_edit'].Get('harmony', False) or
           ARequest.Objects['note_edit'].Get('rhythm', False));
        { A published stem already includes the dynamic mix. Reapplying the
          sends, filter and kick envelope to those samples would color it twice. }
        LNoAudioOverrides := LNoteEdit and (not LHasPlayback) and
          (LPhysEnabled = LParentPhysEnabled) and (LPhysQuality = LParentPhysQuality) and
          (LHarmGuard = LParentHarmGuard) and
          (ARequest.Find('instruments') = nil) and (ARequest.Find('tone_rigs') = nil) and
          (ARequest.Find('levels') = nil) and (ARequest.Find('enabled_parts') = nil) and
          (ARequest.Find('adaptive_timbre_enabled') = nil) and (ARequest.Find('adaptive_timbre_pct') = nil) and
          (ARequest.Find('sound_design') = nil) and (ARequest.Find('percussion_kit') = nil) and
          (ARequest.Find('expression_version') = nil);
        if LNoAudioOverrides and (not LEditHarmOrRhy) then
        begin
          for R := 0 to 2 do
          begin
            if (LPhysLedgers[R].Count > 0) and (not LInpaintParts[R]) then
            begin
              LReuseStream := nil;
              LReuseReader := nil;
              try
                LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                  ARequest.Strings['parent_job_id'], R, LReuseHash);
                LReuseReader := TWaveFrameReader.Create(LReuseStream);
                if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                   (LReuseReader.FrameCount = LRecFrames) then
                begin
                  LReusePos := 0;
                  LReuseRem := LRecFrames;
                  LReuseSumSq := 0.0;
                  LReusePeak := 0.0;
                  while LReuseRem > 0 do
                  begin
                    if Assigned(ACheck) then ACheck;
                    LReuseRead := Min(Int64(8192), LReuseRem);
                    LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                    try
                      for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                      begin
                        LGlobalFrameIdx := LReusePos + LFrameIdx;
                        LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                        LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                        LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     + ToFloat32(LPL);
                        LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] + ToFloat32(LPR);
                        LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       + ToFloat32(LPL * LPhysDeltaScale);
                        LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   + ToFloat32(LPR * LPhysDeltaScale);
                        LReuseSumSq := LReuseSumSq + 0.5 * (LPL * LPL + LPR * LPR);
                        if Abs(LPL) > LReusePeak then LReusePeak := Abs(LPL);
                        if Abs(LPR) > LReusePeak then LReusePeak := Abs(LPR);
                      end;
                    finally
                      LReuseClip.Free;
                    end;
                    Inc(LReusePos, LReuseRead);
                    Dec(LReuseRem, LReuseRead);
                  end;
                  LReusedPhysRole[R] := True;
                  LPhysLedgers[R].Count := 0;
                  LPhysLedgers[R].HasPhysicalNotes := False;
                  LPhysLedgers[R].Notes := nil;
                  LPhysAnyRendered := True;
                  LReusedResults[R] := Default(TPhysicalRoleRenderResult);
                  LReusedResults[R].RoleIndex := R;
                  LReusedResults[R].Active := True;
                  LReusedResults[R].NoteCount := LOrigLedgerCount[R];
                  LReusedResults[R].RigCount := 1;
                  LReusedResults[R].RmsLevel := Sqrt(LReuseSumSq / Max(1.0, ToFloat64(LRecFrames)));
                  LReusedResults[R].PeakLevel := LReusePeak;
                  LReusedResults[R].Summary := LInstIds[R] + ' (reused from parent)';
                  LPhysResults[R] := LReusedResults[R];
                end;
              except
                { On any mismatch or missing parent stem, fall back cleanly to fresh simulation }
              end;
              LReuseReader.Free;
              LReuseStream.Free;
            end
            else if (LPhysLedgers[R].Count > 0) and LInpaintParts[R] and
                    (LInpaintEndF > LInpaintStartF) and
                    ((LInpaintEndF - LInpaintStartF) < (LRecFrames div 3)) then
            begin
              { [v58] Fast surgical window-splice physical simulation:
                When only a short slice (<1/3 track, e.g. 1..16 bars) of role R was
                reverted or inpainted with identical rigs/levels, stream parent's stem WAV,
                simulate ONLY [editStart - 2s .. editEnd + 3s], and crossfade seamlessly
                over 25 ms (15-35x faster than full-song 96 kHz re-simulation!). }
              LReuseStream := nil;
              LReuseReader := nil;
              try
                LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                  ARequest.Strings['parent_job_id'], R, LReuseHash);
                LReuseReader := TWaveFrameReader.Create(LReuseStream);
                if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                   (LReuseReader.FrameCount = LRecFrames) then
                begin
                  LSplicePre := Int64(LReplayRate) * 2;
                  LSplicePost := Int64(LReplayRate) * 3;
                  LWinStart := Max(Int64(0), LInpaintStartF - LSplicePre);
                  LWinEnd := Min(LRecFrames, LInpaintEndF + LSplicePost);
                  LWinFrames := LWinEnd - LWinStart;
                  LXfadeFrames := Min(LWinFrames div 4, Int64(Max(64, LReplayRate div 40)));

                  LSliceLedger := Default(TPhysicalRoleLedger);
                  LSliceLedger.RoleIndex := R;
                  LSliceLedger.DefaultInstrumentId := LPhysLedgers[R].DefaultInstrumentId;
                  LSliceLedger.ToneRig := LPhysLedgers[R].ToneRig;
                  LSliceLedger.PickClock := LPhysLedgers[R].PickClock;
                  LSliceLedger.PickClock.Origin := LWinStart;
                  LSliceLedger.AdaptiveAlignment01 := LPhysLedgers[R].AdaptiveAlignment01;
                  for LSliceNoteIdx := 0 to LPhysLedgers[R].Count - 1 do
                  begin
                    LNoteS := LPhysLedgers[R].Notes[LSliceNoteIdx].Request.StartFrame;
                    LNoteE := LPhysLedgers[R].Notes[LSliceNoteIdx].Request.EndFrame;
                    if (LNoteE >= LWinStart) and (LNoteS < LWinEnd) then
                    begin
                      LSliceNote := LPhysLedgers[R].Notes[LSliceNoteIdx].Request;
                      LSliceNote.StartFrame := Max(Int64(0), LNoteS - LWinStart);
                      LSliceNote.EndFrame := Max(LSliceNote.StartFrame + 1, Min(LWinFrames, LNoteE - LWinStart));
                      AppendPhysicalLedgerNote(LSliceLedger, LSliceNote,
                        LPhysLedgers[R].Notes[LSliceNoteIdx].InstrumentId);
                    end;
                  end;

                  LSliceResult := Default(TPhysicalRoleRenderResult);
                  if LSliceLedger.Count > 0 then
                    RenderPhysicalRoleStem(LSliceLedger, LReplayRate, LWinFrames,
                      LPhysQuality, LAcousticProfile, LTonic, LOptions.Seed, LSliceResult,
                      TPhysicalRenderCheck(ACheck))
                  else
                  begin
                    { Window edited to pure rest -> splice clean silence into edited span }
                    LSliceResult.Active := True;
                    SetLength(LSliceResult.Samples, SizeInt(LWinFrames) * 2);
                  end;

                  if LSliceResult.Active and (Length(LSliceResult.Samples) >= SizeInt(LWinFrames) * 2) then
                  begin
                    LReusePos := 0;
                    LReuseRem := LRecFrames;
                    LReuseSumSq := 0.0;
                    LReusePeak := 0.0;
                    while LReuseRem > 0 do
                    begin
                      if Assigned(ACheck) then ACheck;
                      LReuseRead := Min(Int64(8192), LReuseRem);
                      LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                      try
                        for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                        begin
                          LGlobalFrameIdx := LReusePos + LFrameIdx;
                          LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                          LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                          if (LGlobalFrameIdx >= Max(LWinStart, LInpaintStartF - LXfadeFrames)) and (LGlobalFrameIdx < LWinEnd) then
                          begin
                            LWinBlend := 1.0;
                            if (LInpaintStartF > LXfadeFrames) and (LGlobalFrameIdx < LInpaintStartF) then
                              LWinBlend := 0.5 - 0.5 * Cos(Pi * ToFloat64(LGlobalFrameIdx - (LInpaintStartF - LXfadeFrames)) / ToFloat64(Max(1, LXfadeFrames)))
                            else if (LWinEnd < LRecFrames) and (LGlobalFrameIdx >= LWinEnd - LXfadeFrames) then
                              LWinBlend := 0.5 - 0.5 * Cos(Pi * ToFloat64(LWinEnd - 1 - LGlobalFrameIdx) / ToFloat64(Max(1, LXfadeFrames)));
                            LSrcL := ToFloat64(LSliceResult.Samples[SizeInt(LGlobalFrameIdx - LWinStart) * 2]) * LUserLevels[R];
                            LSrcR := ToFloat64(LSliceResult.Samples[SizeInt(LGlobalFrameIdx - LWinStart) * 2 + 1]) * LUserLevels[R];
                            LPL := LPL * (1.0 - LWinBlend) + LSrcL * LWinBlend;
                            LPR := LPR * (1.0 - LWinBlend) + LSrcR * LWinBlend;
                          end;
                          LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     + ToFloat32(LPL);
                          LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] + ToFloat32(LPR);
                          LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       + ToFloat32(LPL * LPhysDeltaScale);
                          LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   + ToFloat32(LPR * LPhysDeltaScale);
                          LReuseSumSq := LReuseSumSq + 0.5 * (LPL * LPL + LPR * LPR);
                          if Abs(LPL) > LReusePeak then LReusePeak := Abs(LPL);
                          if Abs(LPR) > LReusePeak then LReusePeak := Abs(LPR);
                        end;
                      finally
                        LReuseClip.Free;
                      end;
                      Inc(LReusePos, LReuseRead);
                      Dec(LReuseRem, LReuseRead);
                    end;
                    LSliceResult.Samples := nil;
                    LReusedPhysRole[R] := True;
                    LPhysLedgers[R].Count := 0;
                    LPhysLedgers[R].HasPhysicalNotes := False;
                    LPhysLedgers[R].Notes := nil;
                    LPhysAnyRendered := True;
                    LReusedResults[R] := Default(TPhysicalRoleRenderResult);
                    LReusedResults[R].RoleIndex := R;
                    LReusedResults[R].Active := True;
                    LReusedResults[R].NoteCount := LOrigLedgerCount[R];
                    LReusedResults[R].RigCount := 1;
                    LReusedResults[R].RmsLevel := Sqrt(LReuseSumSq / Max(1.0, ToFloat64(LRecFrames)));
                    LReusedResults[R].PeakLevel := LReusePeak;
                    LReusedResults[R].Summary := LInstIds[R] + ' (window-spliced from parent)';
                    LPhysResults[R] := LReusedResults[R];
                  end;
                end;
              except
                { Fall back cleanly to full physical simulation if parent stem differs }
              end;
              LReuseReader.Free;
              LReuseStream.Free;
            end;
          end;
        end;

        LFrameArc := nil;
        if LUseFrameArc then
          LFrameArc := LOutput.BuildPhysicalArcCurve(LRecFrames);
        if (LPhysLedgers[0].Count > 0) or (LPhysLedgers[1].Count > 0) or (LPhysLedgers[2].Count > 0) then
        begin
          RenderPhysicalRoleStemsParallel(LPhysLedgers, LReplayRate, LRecFrames,
            LPhysQuality, LAcousticProfile, LTonic, LOptions.Seed, LPhysResults,
            TPhysicalRenderCheck(ACheck), AProgress, LExprVersion);

          for R := 0 to 2 do
            if LReusedPhysRole[R] then
              LPhysResults[R] := LReusedResults[R]
            else if LPhysResults[R].Active and
               (Length(LPhysResults[R].Samples) >= SizeInt(LRecFrames) * 2) then
            begin
              LPhysAnyRendered := True;
              if LUseFrameArc then
                AccumulateStemFrames(LPhysResults[R].Samples, LPbufStems[R], LPbufMaster,
                  LFrameArc, LRecFrames, LUserLevels[R], LPhysDeltaScale)
              else
                AccumulateStemBlocks(LPhysResults[R].Samples, LPbufStems[R], LPbufMaster,
                  LPbufBlockStart, LPbufBlockLen, LPbufArc, LRecBlocks, LUserLevels[R], LPhysDeltaScale);
              LPhysResults[R].Samples := nil;
            end;
        end;

        { [v57] Fast partial-stem reuse or fresh simulation for Physical Drums (Parts 3..5) }
        LReusedPhysDrums := False;
        LOrigDrumHitCount := LPhysDrumLedger.Count;
        if LUsePhysicalDrums and (LOrigDrumHitCount > 0) and LNoAudioOverrides and (not LEditHarmOrRhy) and
           (LUsePhysicalDrums = LParentPhysDrumsEnabled) and
           (ARequest.Find('physical_drums') = nil) and (ARequest.Find('drum_rig') = nil) and
           (not LInpaintParts[3]) and (not LInpaintParts[4]) and (not LInpaintParts[5]) then
        begin
          LReusedPhysDrums := True;
          for LDrumStemIdx := 0 to 2 do
          begin
            LReuseStream := nil;
            LReuseReader := nil;
            try
              LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                ARequest.Strings['parent_job_id'], 3 + LDrumStemIdx, LReuseHash);
              LReuseReader := TWaveFrameReader.Create(LReuseStream);
              if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                 (LReuseReader.FrameCount = LRecFrames) then
              begin
                LReusePos := 0;
                LReuseRem := LRecFrames;
                while LReuseRem > 0 do
                begin
                  if Assigned(ACheck) then ACheck;
                  LReuseRead := Min(Int64(8192), LReuseRem);
                  LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                  try
                    for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                    begin
                      LGlobalFrameIdx := LReusePos + LFrameIdx;
                      LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                      LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                      LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     + ToFloat32(LPL);
                      LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] + ToFloat32(LPR);
                      LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      + ToFloat32(LPL * LPhysDeltaScale);
                      LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  + ToFloat32(LPR * LPhysDeltaScale);
                    end;
                  finally
                    LReuseClip.Free;
                  end;
                  Inc(LReusePos, LReuseRead);
                  Dec(LReuseRem, LReuseRead);
                end;
              end
              else
                LReusedPhysDrums := False;
            except
              LReusedPhysDrums := False;
            end;
            LReuseReader.Free;
            LReuseStream.Free;
            if not LReusedPhysDrums then Break;
          end;
          if LReusedPhysDrums then
          begin
            LPhysAnyRendered := True;
            LPhysDrumResult := Default(TPhysicalDrumRenderResult);
            LPhysDrumResult.Active := True;
            LPhysDrumResult.EngineMode := PhysicalDrumEngineModeForKit(LActiveKit);
            LPhysDrumResult.KitCharacter := LActiveKit;
            LPhysDrumResult.HitCount := LOrigDrumHitCount;
            case LPhysQuality of
              pqtDraft:    LPhysDrumResult.SimRateHz := LReplayRate;
              pqtLuthiery: LPhysDrumResult.SimRateHz := LReplayRate * 4;
            else           LPhysDrumResult.SimRateHz := LReplayRate * 2;
            end;
            LPhysDrumResult.HumanFeelPct := Round(IfThen(LHasCustomDrumRig, LDrumRig.Performer.HumanFeel01, 0.65) * 100);
            LPhysDrumResult.Summary := PercussionCharacterKey(LActiveKit) + ' (reused from parent)';
          end
          else
          begin
            { Reset any partial reused drum buffer before falling back cleanly to fresh simulation }
            for LDrumStemIdx := 0 to 2 do
              for LGlobalFrameIdx := 0 to LRecFrames - 1 do
              begin
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     - LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     * ToFloat32(LPhysDeltaScale);
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] - LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] * ToFloat32(LPhysDeltaScale);
                LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := 0.0;
                LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := 0.0;
              end;
          end;
        end;

        if LUsePhysicalDrums and (not LReusedPhysDrums) and (LPhysDrumLedger.Count > 0) then
        begin
          RenderPhysicalDrumStems(LPhysDrumLedger, LReplayRate, LRecFrames,
            LPhysQuality, LAcousticProfile, Cardinal(LOptions.Seed xor $57D00),
            LPhysDrumResult, TPhysicalRenderCheck(ACheck), AProgress, LExprVersion);
          if LPhysDrumResult.Active then
          begin
            LPhysAnyRendered := True;
            MixPhysicalDrumStems(LPhysDrumResult, LOutput.CopyMixRecipe, LReplayRate,
              TPhysicalRenderCheck(ACheck), AProgress);
            for LDrumStemIdx := 0 to 2 do
            begin
              if not LEnabledParts[3 + LDrumStemIdx] then Continue;
              if Length(LPhysDrumResult.Stems[LDrumStemIdx]) >= SizeInt(LRecFrames) * 2 then
              begin
                if LUseFrameArc then
                  AccumulateStemFrames(LPhysDrumResult.Stems[LDrumStemIdx],
                    LPbufStems[3 + LDrumStemIdx], LPbufMaster, LFrameArc, LRecFrames,
                    1.0, LPhysDeltaScale)
                else
                  AccumulateStemBlocks(LPhysDrumResult.Stems[LDrumStemIdx],
                    LPbufStems[3 + LDrumStemIdx], LPbufMaster, LPbufBlockStart, LPbufBlockLen,
                    LPbufArc, LRecBlocks, 1.0, LPhysDeltaScale);
                LPhysDrumResult.Stems[LDrumStemIdx] := nil;
              end;
            end;
          end;
        end;

        LStems := nil;
        SetLength(LStems, 6);
        for LBlockIdx := 0 to LRecBlocks - 1 do
        begin
          if Assigned(ACheck) then ACheck;
          LBlockStart := LPbufBlockStart[LBlockIdx];
          LBlockLen := LPbufBlockLen[LBlockIdx];
          if LBlockLen <= 0 then Continue;
          SetLength(LMaster, Integer(LBlockLen) * 2);
          for LStemIdx := 0 to 5 do SetLength(LStems[LStemIdx], Integer(LBlockLen) * 2);
          for LFrameIdx := 0 to Integer(LBlockLen) - 1 do
          begin
            LMaster[LFrameIdx * 2]     := LPbufMaster[(SizeInt(LBlockStart) + LFrameIdx) * 2];
            LMaster[LFrameIdx * 2 + 1] := LPbufMaster[(SizeInt(LBlockStart) + LFrameIdx) * 2 + 1];
            for LStemIdx := 0 to 5 do
            begin
              LStems[LStemIdx][LFrameIdx * 2]     := LPbufStems[LStemIdx][(SizeInt(LBlockStart) + LFrameIdx) * 2];
              LStems[LStemIdx][LFrameIdx * 2 + 1] := LPbufStems[LStemIdx][(SizeInt(LBlockStart) + LFrameIdx) * 2 + 1];
            end;
          end;
          LOutput.Append(LMaster, LStems);
          ReportWork(AProgress, 'instrumental_render', wuFrames, LBlockStart + LBlockLen, LRecFrames);
        end;
        LPbufMaster := nil;
        for LStemIdx := 0 to 5 do LPbufStems[LStemIdx] := nil;
      end;
    end;

    Need((LReplayStats.ReadCells = LScoreReceipt.Int64s['cells']) and
      (LReplayStats.DecodedCells = LReplayStats.ReadCells) and
      (LReplayStats.ReadFrames = LScoreReceipt.Int64s['music_frames']) and
      (LRenderedFrames = LResources.Int64s['frame_count']),
      'Saved score did not complete on its declared cell and frame clocks');

    { Build concise human-readable variant summary for Stage parent->child comparison }
    LVariantSummary := '';
    LCustomLabel := Trim(ARequest.Get('variant_label', ''));
    if LCustomLabel <> '' then AppendSummaryPart(LCustomLabel);
    if not LNoteEdit then
    begin
      if ARequest.Find('physical_strings') <> nil then
      begin
        if not LPhysEnabled then
          AppendSummaryPart('Physical: Off (Synth)')
        else case LPhysQuality of
          pqtDraft:    AppendSummaryPart('Physical: Draft 48k');
          pqtLuthiery: AppendSummaryPart('Physical: Luthiery 192k');
        else           AppendSummaryPart('Physical: Studio 96k');
        end;
      end
      else if ARequest.Find('physical_quality') <> nil then
      begin
        case LPhysQuality of
          pqtDraft:    AppendSummaryPart('Draft 48k');
          pqtLuthiery: AppendSummaryPart('Luthiery 192k');
        else           AppendSummaryPart('Studio 96k');
        end;
      end;
      if ARequest.Find('harmonic_clash_guard') <> nil then
        AppendSummaryPart(IfThen(LHarmGuard, 'Harmonic Guard: On', 'Harmonic Guard: Off'));
      if (ARequest.Find('adaptive_timbre_enabled') <> nil) or (ARequest.Find('adaptive_timbre_pct') <> nil) then
        AppendSummaryPart(IfThen(LAdaptEnabled and (LAdaptPct > 0), 'Adapt: ' + IntToStr(LAdaptPct) + '%', 'Adapt: Off'));
      LPartsSum := BuildPartsSummary(LEnabledParts);
      if LPartsSum <> '' then AppendSummaryPart(LPartsSum);
      if ARequest.Find('instruments') <> nil then
      begin
        for I := 0 to 2 do
          if (I < LParentResult.Objects['settings'].Arrays['instruments'].Count) and
             (LInstIds[I] <> LParentResult.Objects['settings'].Arrays['instruments'].Strings[I]) then
            AppendSummaryPart(LInstIds[I]);
      end;
      if LHasOverrideKit then AppendSummaryPart('Kit: ' + LKitKey);
      if ARequest.Find('physical_drums') <> nil then
        AppendSummaryPart(IfThen(LUsePhysicalDrums, 'Phys Drums: On', 'Phys Drums: Off (Synth)'));
      if LHasCustomDrumRig then
      begin
        LDrumRigSum := StudioDrumRigSummary(LDrumRig);
        if LDrumRigSum <> '' then AppendSummaryPart(LDrumRigSum);
      end;
      if ARequest.Find('levels') <> nil then AppendSummaryPart('Mix Levels');
      if LHasAnyToneRig then
      begin
        LToneSum := StudioToneRigsSummary(LRoleToneRigs);
        if LToneSum <> '' then AppendSummaryPart(LToneSum);
      end;
      if LLengthEdit <> nil then
        AppendSummaryPart('Note length · ' + IntToStr(LLengthEdit.Int64s['shortened']) + ' shortened');
      if LVariantSummary = '' then AppendSummaryPart('Re-Render WAV');
    end
    else
    begin
      LInpaintPartsSum := '';
      for I := 0 to 5 do
        if LInpaintParts[I] then
        begin
          if LInpaintPartsSum <> '' then LInpaintPartsSum := LInpaintPartsSum + '+';
          case I of
            0: LInpaintPartsSum := LInpaintPartsSum + 'Bass';
            1: LInpaintPartsSum := LInpaintPartsSum + 'Chords';
            2: LInpaintPartsSum := LInpaintPartsSum + 'Lead';
            3: LInpaintPartsSum := LInpaintPartsSum + 'Kick';
            4: LInpaintPartsSum := LInpaintPartsSum + 'Snare';
            5: LInpaintPartsSum := LInpaintPartsSum + 'Hat';
          end;
        end;
      if LVariantSummary = '' then
      begin
        if LIsRevert then
          AppendSummaryPart('Revert ' + IfThen(LInpaintPartsSum <> '', LInpaintPartsSum, 'Passage'))
        else
          AppendSummaryPart('Inpaint ' + IfThen(LInpaintPartsSum <> '', LInpaintPartsSum, 'Passage'));
      end;
      if (LInpaintOpObj <> nil) and (LInpaintOpObj.Get('end_bar', 0) >= LInpaintOpObj.Get('start_bar', 0)) and
         ((LInpaintOpObj.Get('start_bar', 0) > 0) or (LInpaintOpObj.Get('end_bar', 0) > 0)) then
        AppendSummaryPart('Bars ' + IntToStr(LInpaintOpObj.Get('start_bar', 0) + 1) + '-' +
          IntToStr(LInpaintOpObj.Get('end_bar', 0) + 1));
    end;

    ReportWork(AProgress, 'instrumental_save', wuItems, 0, 1);
    LStored := LOutput.Finish(AProgress);
    if LNoteEdit then
    begin
      LMeta.Int64s['frame_count'] := LResources.Int64s['frame_count'];
      LMeta.Int64s['tail_frames'] := LResources.Int64s['tail_frames'];
      if (LSettings.Find('sound_design') <> nil) and (LMeta.Find('applied_sound') <> nil) then
        LMeta.Delete('applied_sound');
      { [v56 MCP-CW-05] Always persist the child's actual physical_modeling and
        adaptive_timbre settings onto LMeta so reperform->inpaint children never
        drift back to the root job's original settings! }
      begin
        LPhysMeta := EncodeStudioPhysicalPerformance(LMeta.Arrays['roles'], LPhysResults,
          LPhysDrumResult, LPhysEnabled, LPhysAnyRendered, LUsePhysicalDrums, LPhysQuality, LReplayRate);
        if LMeta.Find('physical_modeling') <> nil then LMeta.Delete('physical_modeling');
        LMeta.Add('physical_modeling', LPhysMeta);
        if LHasCustomDrumRig then
        begin
          if LMeta.Find('drum_rig') <> nil then LMeta.Delete('drum_rig');
          LMeta.Add('drum_rig', EncodePhysicalDrumRig(LDrumRig));
        end;
      end;
      if (LMeta.Find('adaptive_timbre') <> nil) and
         (LMeta.Find('adaptive_timbre').JSONType = jtObject) then
      begin
        LAdaptObj := LMeta.Objects['adaptive_timbre'];
        if LAdaptObj.Find('enabled') <> nil then
          LAdaptObj.Booleans['enabled'] := LAdaptEnabled and (LAdaptPct > 0)
        else
          LAdaptObj.Add('enabled', LAdaptEnabled and (LAdaptPct > 0));
        if LAdaptObj.Find('alignment_pct') <> nil then
          LAdaptObj.Integers['alignment_pct'] := LAdaptPct
        else
          LAdaptObj.Add('alignment_pct', LAdaptPct);
      end
      else
      begin
        LAdaptObj := TJSONObject.Create;
        LAdaptObj.Add('enabled', LAdaptEnabled and (LAdaptPct > 0));
        LAdaptObj.Add('alignment_pct', LAdaptPct);
        if LMeta.Find('adaptive_timbre') <> nil then LMeta.Delete('adaptive_timbre');
        LMeta.Add('adaptive_timbre', LAdaptObj);
      end;
      if LHasAnyToneRig then
      begin
        if LMeta.Find('tone_rigs') <> nil then LMeta.Delete('tone_rigs');
        LMeta.Add('tone_rigs', EncodeRoleToneRigs(LRoleToneRigs));
      end;
      if LHarmGuard or (ARequest.Find('harmonic_clash_guard') <> nil) then
      begin
        if (LMeta.Find('isolation') = nil) or (LMeta.Find('isolation').JSONType <> jtObject) then
          LMeta.Add('isolation', TJSONObject.Create);
        if LMeta.Objects['isolation'].Find('harmonic_clash_guard') <> nil then
          LMeta.Objects['isolation'].Booleans['harmonic_clash_guard'] := LHarmGuard
        else
          LMeta.Objects['isolation'].Add('harmonic_clash_guard', LHarmGuard);
      end;
      LPlanHash := StudioTextHash(LMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-stream-completed.json', LMeta);
      LRootId := AJobId;
      LRootPlan := LPlanHash;
    end
    else
    begin
      LReplayMeta := TJSONObject.Create(['format', 'pythian.studio.reperformance.v1',
        'parent_job_id', ARequest.Strings['parent_job_id'],
        'parent_plan_sha256', ARequest.Strings['parent_plan_sha256'],
        'replay_source_job_id', LRootId, 'replay_source_plan_sha256', LRootPlan,
        'model_sha256', LParentResult.Strings['model_sha256'],
        'seed', Int64(LOptions.Seed), 'learning_performed', False, 'notes_changed', False,
        'used_performed_journal', LUsingPerformedJournal,
        'harmonic_clash_guard', LHarmGuard,
        'variant_summary', LVariantSummary,
        'math_target', {$I %FPCTARGETCPU%} + '-' + {$I %FPCTARGETOS%} + '/FPC' + {$I %FPCVERSION%}]);
      LReplayMeta.Add('settings', LSettings.Clone);
      if LOrchMode <> '' then LReplayMeta.Add('orchestration_mode', LOrchMode);
      LReplayMeta.Add('arranged_roles', TJSONArray.Create([LArranged[0], LArranged[1], LArranged[2]]));
      if (ARequest.Find('aux_percussion') <> nil) and (ARequest.Find('aux_percussion').JSONType = jtString) then
        LReplayMeta.Add('aux_percussion', ARequest.Strings['aux_percussion']);
      LEnabledArr := TJSONArray.Create;
      for I := 0 to 5 do LEnabledArr.Add(LEnabledParts[I]);
      LReplayMeta.Add('enabled_parts', LEnabledArr);
      if LHasAnyToneRig then
        LReplayMeta.Add('tone_rigs', EncodeRoleToneRigs(LRoleToneRigs));

      LPhysMeta := EncodeStudioPhysicalPerformance(LMeta.Arrays['roles'], LPhysResults,
        LPhysDrumResult, LPhysEnabled, LPhysAnyRendered, LUsePhysicalDrums, LPhysQuality, LReplayRate);
      LReplayMeta.Add('physical_modeling', LPhysMeta);
      if LHasCustomDrumRig then
        LReplayMeta.Add('drum_rig', EncodePhysicalDrumRig(LDrumRig));

      LAdaptObj := TJSONObject.Create;
      LAdaptObj.Add('enabled', LAdaptEnabled and (LAdaptPct > 0));
      LAdaptObj.Add('alignment_pct', LAdaptPct);
      LReplayMeta.Add('adaptive_timbre', LAdaptObj);

      LRecipeRows := TJSONArray.Create;
      LReplayMeta.Add('instrument_recipes', LRecipeRows);
      for I := 0 to 2 do
        LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
      LReplayMeta.Add('production_playback_restored', LHasPlayback);
      LReplayMeta.Add('decisions', LDecisions.Clone);
      if LUsingPerformedJournal then LReplayMeta.Add('performed_decisions', LScoreReceipt.Clone);
      if LLengthEdit <> nil then LReplayMeta.Add('note_length_edit', LLengthEdit.Clone);
      LReplayMeta.Add('output_resources', LResources.Clone);
      LPlanHash := StudioTextHash(LReplayMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-reperformance.json', LReplayMeta);
    end;
    LResult := TJSONObject(LParentResult.Clone);
    if LResult.Find('style_candidate') <> nil then
    begin
      if LNoteEdit and (not LIsRevert) then
      begin
        LStyleCandidate := RetainStudioPassageStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], ARequest.Objects['note_edit'],
          LMeta, LNoteChanges.Objects['edit_report'], LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, ACheck, AProgress);
        LResult.Delete('style_candidate');
        LResult.Add('style_candidate', LStyleCandidate);
      end
      else if not LNoteEdit then
      begin
        SetLength(LActualRecipes, 3);
        for I := 0 to 2 do LActualRecipes[I] := LInstruments[I].CopyRecipe;
        LStyleCandidate := RetainStudioSoundStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], LActualRecipes,
          LOutput.CopyMixRecipe, LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, LMeta, ACheck, AProgress);
        LResult.Delete('style_candidate');
        LResult.Add('style_candidate', LStyleCandidate);
      end;
    end;
    for I := LResult.Count - 1 downto 0 do
      if Pos('|' + LResult.Names[I] + '|',
        '|outputs|parts|settings|stream|before|decisions|note_length_edit|note_edit|revert_edit|inpaint_op|edit_report|wfc_edit_trail|output_resources|instrument_recipes|sound_design_origin|variant_summary|enabled_parts|harmonic_clash_guard|physical_modeling|adaptive_timbre|drum_seed_clock|lead_pick_clock|physical_arc_clock|production_playback_restored|') > 0 then
        LResult.Delete(I);
    LResult.Add('outputs', LStored.Arrays['outputs'].Clone);
    LResult.Add('parts', LStored.Arrays['parts'].Clone);
    LResult.Add('settings', LSettings.Clone);
    if (LResult.Find('composition_sections') = nil) and
       (LMeta.Find('composition_sections') <> nil) and
       (LMeta.Find('composition_sections').JSONType = jtArray) then
      LResult.Add('composition_sections', LMeta.Arrays['composition_sections'].Clone);
    if (LResult.Find('hook_return_constraints') = nil) and
       (LMeta.Find('hook_return_constraints') <> nil) and
       (LMeta.Find('hook_return_constraints').JSONType = jtArray) then
      LResult.Add('hook_return_constraints', LMeta.Arrays['hook_return_constraints'].Clone);
    if LNoteEdit then
    begin
      if (LMeta.Find('phrase_graph') <> nil) and (LMeta.Find('phrase_graph').JSONType = jtObject) then
      begin
        if LResult.Find('phrase_graph') <> nil then LResult.Delete('phrase_graph');
        LResult.Add('phrase_graph', LMeta.Objects['phrase_graph'].Clone);
      end;
      if (LMeta.Find('production_graph') <> nil) and (LMeta.Find('production_graph').JSONType = jtObject) then
      begin
        if LResult.Find('production_graph') <> nil then LResult.Delete('production_graph');
        LResult.Add('production_graph', LMeta.Objects['production_graph'].Clone);
      end;
      if (LMeta.Find('recorded_bridges') <> nil) and (LMeta.Find('recorded_bridges').JSONType = jtArray) then
      begin
        if LResult.Find('recorded_bridges') <> nil then LResult.Delete('recorded_bridges');
        LResult.Add('recorded_bridges', LMeta.Arrays['recorded_bridges'].Clone);
      end;
      if (LMeta.Find('recorded_pockets') <> nil) and (LMeta.Find('recorded_pockets').JSONType = jtArray) then
      begin
        if LResult.Find('recorded_pockets') <> nil then LResult.Delete('recorded_pockets');
        LResult.Add('recorded_pockets', LMeta.Arrays['recorded_pockets'].Clone);
      end;
      if (LMeta.Find('recorded_pockets_intermediate') <> nil) and
         (LMeta.Find('recorded_pockets_intermediate').JSONType = jtArray) then
      begin
        if LResult.Find('recorded_pockets_intermediate') <> nil then
          LResult.Delete('recorded_pockets_intermediate');
        LResult.Add('recorded_pockets_intermediate', LMeta.Arrays['recorded_pockets_intermediate'].Clone);
      end;
    end;
    if (LResult.Find('recorded_pockets') = nil) and
       (LMeta.Find('recorded_pockets') <> nil) and
       (LMeta.Find('recorded_pockets').JSONType = jtArray) then
      LResult.Add('recorded_pockets', LMeta.Arrays['recorded_pockets'].Clone);
    if (LResult.Find('recorded_pockets_intermediate') = nil) and
       (LMeta.Find('recorded_pockets_intermediate') <> nil) and
       (LMeta.Find('recorded_pockets_intermediate').JSONType = jtArray) then
      LResult.Add('recorded_pockets_intermediate', LMeta.Arrays['recorded_pockets_intermediate'].Clone);
    if LNoteEdit then
    begin
      if LMeta.Find('physical_modeling') <> nil then
        LResult.Add('physical_modeling', LMeta.Objects['physical_modeling'].Clone);
      if LMeta.Find('adaptive_timbre') <> nil then
        LResult.Add('adaptive_timbre', LMeta.Objects['adaptive_timbre'].Clone);
    end
    else
    begin
      if (LReplayMeta <> nil) and (LReplayMeta.Find('physical_modeling') <> nil) then
        LResult.Add('physical_modeling', LReplayMeta.Objects['physical_modeling'].Clone);
      if (LReplayMeta <> nil) and (LReplayMeta.Find('adaptive_timbre') <> nil) then
        LResult.Add('adaptive_timbre', LReplayMeta.Objects['adaptive_timbre'].Clone);
    end;
    if LMeta.Find('drum_seed_clock') <> nil then
      LResult.Add('drum_seed_clock', LMeta.Strings['drum_seed_clock']);
    if LMeta.Find('lead_pick_clock') <> nil then
      LResult.Add('lead_pick_clock', LMeta.Strings['lead_pick_clock']);
    if LMeta.Find('physical_arc_clock') <> nil then
      LResult.Add('physical_arc_clock', LMeta.Strings['physical_arc_clock']);
    LResult.Add('decisions', LDecisions.Clone);
    if LNewPerfDec <> nil then
    begin
      if LResult.Find('performed_decisions') <> nil then LResult.Delete('performed_decisions');
      LResult.Add('performed_decisions', LNewPerfDec.Clone);
    end
    else if LParentPerfDec <> nil then
    begin
      if LResult.Find('performed_decisions') <> nil then LResult.Delete('performed_decisions');
      LResult.Add('performed_decisions', LParentPerfDec.Clone);
    end;
    if LLengthEdit <> nil then LResult.Add('note_length_edit', LLengthEdit.Clone);
    LResult.Add('variant_summary', LVariantSummary);
    LResult.Add('production_playback_restored', LHasPlayback);
    LResult.Add('harmonic_clash_guard', LHarmGuard);
    LEnabledArr := TJSONArray.Create;
    for I := 0 to 5 do LEnabledArr.Add(LEnabledParts[I]);
    LResult.Add('enabled_parts', LEnabledArr);
    LRecipeRows := TJSONArray.Create;
    LResult.Add('instrument_recipes', LRecipeRows);
    for I := 0 to 2 do
      LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
    LResult.Add('output_resources', LResources.Clone);
    { The segments of a retained plan are the chunks actually read, including
      subdivisions when replay uses a performed journal. No new WFC solve. }
    LResult.Add('stream', TJSONObject.Create(['version', 1,
      'segment_source', 'retained_journal', 'journal_sha256', LScoreReceipt.Strings['sha256'],
      'lookahead_cells', MaximumMusicDecisionCells,
      'total_cells', LReplayStats.ReadCells, 'planned_segments', LReplayStats.Chunks,
      'maximum_queued_cells', LReplayStats.MaximumQueuedCells,
      'music_frames', LReplayStats.ReadFrames, 'frame_count', LRenderedFrames]));
    if LSettings.Find('sound_design') <> nil then
    begin
      if LResult.Find('applied_sound') <> nil then
        LResult.Delete('applied_sound');
      LResult.Strings['sound_design_origin'] := 'operator_selected';
    end;
    LResult.Strings['runtime'] := 'retained_instrumental_score_replay';
    if LNoteEdit then
    begin
      LResult.Strings['runtime'] := IfThen(LIsRevert, 'retained_instrumental_git_revert', 'retained_instrumental_graph_edit');
      if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
        LResult.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      if LIsRevert then
        LResult.Add('revert_edit', ARequest.Objects['revert_edit'].Clone);
      if LInpaintOpObj <> nil then
        LResult.Add('inpaint_op', LInpaintOpObj.Clone);
      LResult.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);
      if (LNoteChanges.Objects['edit_report'].Find('wfc_edit_trail') <> nil) and
         (LNoteChanges.Objects['edit_report'].Find('wfc_edit_trail').JSONType = jtObject) then
        LResult.Add('wfc_edit_trail', LNoteChanges.Objects['edit_report'].Objects['wfc_edit_trail'].Clone);
    end;
    LResult.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
    LResult.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
    LResult.Strings['replay_source_job_id'] := LRootId;
    LResult.Strings['replay_source_plan_sha256'] := LRootPlan;
    LResult.Strings['plan_sha256'] := LPlanHash;
    LResult.Strings['request_sha256'] := ARequest.Strings['request_sha256'];
    LResult.Booleans['learning_performed'] := False;
    LResult.Booleans['notes_changed'] := LNotesChanged;
    LResult.Add('before', TJSONObject.Create(['job_id', ARequest.Strings['parent_job_id'],
      'plan_sha256', ARequest.Strings['parent_plan_sha256'],
      'wav_sha256', LParentResult.Arrays['outputs'].Objects[0].Strings['wav_sha256']]));
    if Assigned(ACheck) then ACheck;
    Result := LResult;
    LResult := nil;
  finally
    LRetainedStyle.Free;
    LMusicStream.Free;
    LVoiceBank.Free;
    LDrumClock.Free;
    LInput.Free;
    LReplay.Free;
    LOutput.Free;
    LFile.Free;
    for I := 0 to 2 do
    begin
      LInstruments[I].Free;
      LDrums[I].Free;
    end;
    for LPercKitIter := Low(TPercussionCharacter) to High(TPercussionCharacter) do
      for LPercSlotIter := 0 to 4 do
        LDynamicKitDrums[LPercKitIter, LPercSlotIter].Free;
    LAuxCowbellDrum.Free;
    LAuxRimDrum.Free;
    LOverlayPerfStream.Free;
    LParentPerfStream.Free;
    LRevertSrcPerfDec.Free;
    LInpaintOpObj.Free;
    LLengthEdit.Free;
    LNewPerfDec.Free;
    LParentPerfDec.Free;
    LResult.Free;
    LNoteChanges.Free;
    LResources.Free;
    LStored.Free;
    LReplayMeta.Free;
    LSettings.Free;
    LParentReplayMeta.Free;
    LMeta.Free;
    LRoot.Free;
    LParent.Free;
  end;
end;

end.
