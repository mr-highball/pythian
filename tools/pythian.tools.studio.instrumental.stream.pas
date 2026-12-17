(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.instrumental.stream;
{$mode delphi}
{$modeswitch nestedprocvars}
{$H+}

interface
uses fpjson, pythian.progress, pythian.music.observations, pythian.vocal.blueprint,
  pythian.music.form, pythian.music.sound, pythian.instrument.recipe,
  pythian.acoustic.profile, pythian.wfc.style.learner,
  pythian.music.directions, pythian.wfc.hook, pythian.wfc.production, pythian.wfc.phrase, pythian.wfc.evolution,
  pythian.phys.types, pythian.phys.render, pythian.phys.drum.types, pythian.phys.drum.render,
  pythian.phys.drum.score,
  pythian.wfc.entrance, pythian.wfc.layers, pythian.wfc.voices, pythian.wfc.instrumental.stream,
  wfc_sequence, wfc_music_voices_graph,
  pythian.wfc.instrumental, pythian.wfc.percussion,
  pythian.wfc.musical.corpus, pythian.wfc.semantic.style,
  pythian.tools.studio.instrumental.publication;

type
  TStudioStreamMaterial = record
    Config: TWfcMusicVoicesGraphConfig;
    Context: TWfcSequenceModel;
    ContextBinding: TInstrumentalContextBinding;
    Models: TLayerModelTexts;
    Labels: TLayerModelTexts;
    Form: TMusicForm;
    DomainProvider: TInstrumentalDomainProvider;
    TempoMicroseconds: Integer;
    Origin: String;
    Reference: TJSONObject;
    Material: TJSONObject;
    RecipeHash: String;
    HasSound: Boolean;
    Sound: TMusicalSound;
    SoundPart: Integer;
    SoundRecipes: TInstrumentRecipes;
    { Borrowed only for this synchronous job; native owner remains alive. }
    Corpus: TMusicalCorpus;
    { Borrowed immutable style. Its primary factory owns models/instruments;
      this runner continues to own output, decisions and publication. }
    Style: TSemanticStyle;
    StyleOptions: TInstrumentalStreamOptions;
    SavedStyle: TJSONObject;
    { Opt-in Linked Multi-Graph WFC Production (Graph 2), Phrase (Graph 3) & DSP Profile }
    EnableProductionGraph: Boolean;
    AcousticProfile: TAcousticProfile;
    LearnedProduction: TLearnedProductionCorpus;
    LearnedMotifs: TLearnedMotifBank;
    ProductionPins: TProductionBarPins;
    PhrasePins: TPhrasePins;
    OrchestrationConfig: TProductionOrchestrationConfig;
    EvolutionSteps: Integer;
    AdaptiveTimbreEnabled: Boolean;
    AdaptiveTimbrePct: Integer;
    PhysicalStringsEnabled: Boolean;
    PhysicalDrumsMode: String; { 'auto' | 'on' | 'off' }
    HasCustomDrumRig: Boolean;
    DrumRig: TPhysicalDrumRig;
    PhysicalQuality: TPhysicalQualityTier;
    HarmonicClashGuard: Boolean;
    DisableLearnedGroove: Boolean;
    DisableLearnedEntries: Boolean;
    MatchPhraseBacking: Boolean;
    DisableLearnedMotifs: Boolean;
    DisableDynamicVoices: Boolean;
    PinFlatTempoMap: Boolean;
    DisabledParts: array[0..5] of Boolean;
    InstrumentSelection: TJSONObject;
    StyleBlendReceipt: TJSONObject;
    { Layer 0: Collapsed Song Archetype provenance from long-form multi-graph learning }
    Archetypes: TLearnedSongArchetypes;
    SelectedArchetypeId: String;
    SelectedArchetypeLabel: String;
    SelectedArchetypeTempoUs: Integer;
    { Experimental Vocal Separation & dedicated Vocal Track state }
    VocalMode: TVocalSeparationMode;
    HasVocalTrack: Boolean;
    VocalMonoFallback: Boolean;
    VocalPresence01: Double;
    VocalGuideInstrument: String;
    VocalLevelPct: Integer;
    VocalMuted: Boolean;
    LearnedVocalMotifs: TLearnedMotifBank;
    { Performance synthesis expression version: 0 = legacy v0 recipes/defaults, 1 = Phase E1-E3 expressive defaults }
    PerformanceExpressionVersion: Integer;
  end;

{ Borrows explicit musical providers, instruments and percussion models. The ordinary
  durable worker owns scheduling/cancellation. No browser lease or source PCM is
  performed. Models/options/actual origins are saved without a full score. }
function RunStudioInstrumentalStream(const ACatalogRoot, AJobId: String;
  const ARequest, ASettings, ALearning: TJSONObject; const AMaterial: TStudioStreamMaterial;
  const ARoles: TInstrumentalRoles; const ADrums: TPercussionDefinitions;
  const ACheck: TInstrumentalWorkCheck; const AProgress: TWorkProgressCallback): TJSONObject;

implementation
uses {$ifdef windows}Windows,{$endif}
  SysUtils, Math, pythian.audio, pythian.bus, pythian.time, pythian.music.controls, pythian.music.proposal,
  pythian.percussion, pythian.mix.recipe,
  pythian.tools.studio.adaptive, pythian.instrument.fingerprint,
  pythian.music.stream, pythian.wave.stream, pythian.wfc.instrumental.controls,
  pythian.wfc.instrumental.policy, pythian.wfc.rhythm.lattice,
  pythian.tools.listen.assets,
  pythian.tools.studio.jobs, pythian.tools.studio.projects,
  pythian.tools.studio.instrumental.output, pythian.tools.studio.instrumental.config,
  pythian.tools.studio.form,
  pythian.tools.studio.material.reference, pythian.tools.studio.decisions,
  pythian.tools.studio.instrumental.settings, pythian.tools.studio.sounds,
  pythian.tools.studio.style.json,
  pythian.tools.studio.style.candidate,
  pythian.tools.studio.vocal.master,
  pythian.tools.studio.hook.compare,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.wfc.behavior.negotiate,
  pythian.wfc.relationship.bridge,
  pythian.wfc.pocket.bridge,
  pythian.wfc.source.activity;

function EncodeRecordedReplyBridgesJSON(const ADecisions: TReplyNegotiatedDecisions;
  const ABridgeEnabled: Boolean): TJSONArray;
var
  I, J, K: Integer;
  LDec: TReplyNegotiatedDecision;
  LObj, LContribObj: TJSONObject;
  LContribs, LDonors: TJSONArray;
  LCntb: TSupportContribution;
  LIntentStr, LSgn: String;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(ADecisions) do
  begin
    LDec := ADecisions[I];
    case LDec.ReplyIntent of
      mriPreferLinked:  LIntentStr := 'prefer_linked';
      mriRequireLinked: LIntentStr := 'require_linked';
      mriForbidLinked:  LIntentStr := 'forbid_linked';
      mriMuteBridge:    LIntentStr := 'mute_bridge';
    else
      LIntentStr := 'auto';
    end;
    LObj := TJSONObject.Create([
      'bridge_id', Format('br_reply_p%d_b%d', [LDec.GlobalPhraseIndex, LDec.GlobalPhraseIndex * 2 + 1]),
      'kind', 'call_answer',
      'phrase_index', LDec.GlobalPhraseIndex,
      'start_bar', LDec.GlobalPhraseIndex * 2,
      'end_bar', LDec.GlobalPhraseIndex * 2 + 1,
      'call_bar', LDec.GlobalCallBar,
      'answer_bar', LDec.GlobalAnswerBar,
      'relation_id', LDec.RelationId,
      'donor_example_index', LDec.ExampleIndex,
      'required_example_index', LDec.RequiredExampleIndex,
      'preferred_example_index', LDec.PreferredExampleIndex,
      'enabled', ABridgeEnabled and (not LDec.BridgeMuted),
      'bridge_muted', LDec.BridgeMuted,
      'required_by_operator', LDec.RequiredByOperator,
      'yielded_to_pin', LDec.YieldedToPin,
      'opened_answer_bar', LDec.OpenedAnswerBar,
      'opened_call_bar', LDec.OpenedCallBar,
      'reply_intent', LIntentStr,
      'chosen_arc', ProductionArcToken(LDec.ChosenArc),
      'chosen_call_arc', ProductionArcToken(LDec.ChosenCallArc),
      'record_source', 'recorded_runtime']);
    LDonors := TJSONArray.Create;
    for J := 0 to High(LDec.AvailableDonorRelIds) do
      LDonors.Add(LDec.AvailableDonorRelIds[J]);
    LObj.Add('available_donor_ids', LDonors);
    LContribs := TJSONArray.Create;
    for J := 0 to High(LDec.Trace.FinalEvaluation.Candidates) do
      if LDec.Trace.FinalEvaluation.Candidates[J].CandidateKey = LDec.Trace.ChosenCandidateKey then
      begin
        for K := 0 to High(LDec.Trace.FinalEvaluation.Candidates[J].Contributions) do
        begin
          LCntb := LDec.Trace.FinalEvaluation.Candidates[J].Contributions[K];
          LContribObj := TJSONObject.Create;
          LContribObj.Add('behavior_id', LCntb.BehaviorId);
          LContribObj.Add('evidence_id', LCntb.EvidenceId);
          LContribObj.Add('origin', RelationshipOriginName(LCntb.Origin));
          LContribObj.Add('delta_milli', LCntb.EffectiveDeltaMilli);
          if LCntb.EffectiveDeltaMilli >= 0 then LSgn := '+' else LSgn := '';
          LContribObj.Add('summary', Format('%s (%s%d milli)',
            [LCntb.BehaviorId, LSgn, LCntb.EffectiveDeltaMilli]));
          LContribs.Add(LContribObj);
        end;
        Break;
      end;
    LObj.Add('contributions', LContribs);
    Result.Add(LObj);
  end;
end;

function EncodeRecordedPocketsJSON(const APockets: TBassKitPocketDecisions;
  const ABridgeEnabled: Boolean; const ARecordSource: String = 'recorded_runtime'): TJSONArray;
var
  I, J, K: Integer;
  LDec: TBassKitPocketDecision;
  LObj, LAltObj, LContribObj: TJSONObject;
  LAlts, LContribs: TJSONArray;
  LCand: TCandidateEvaluation;
  LCntb: TSupportContribution;
  LSgn, LStage: String;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(APockets) do
  begin
    LDec := APockets[I];
    LStage := Trim(LDec.Stage);
    if LStage = '' then LStage := 'final_runtime';
    LObj := TJSONObject.Create([
      'bridge_id', LDec.Bridge.BridgeId,
      'kind', 'bass_kit_pocket',
      'bar_index', LDec.BarIndex,
      'start_bar', LDec.BarIndex,
      'end_bar', LDec.BarIndex,
      'phrase_index', LDec.BarIndex div 2,
      'relation_id', Format('bass_kit:bar%d:gp%d', [LDec.BarIndex, LDec.ChosenGrooveIndex]),
      'origin', 'measured_source',
      'record_source', ARecordSource,
      'stage', LStage,
      'revised_by_pass', LDec.RevisedByPass,
      'revision_reason', LDec.RevisionReason,
      'prior_groove_index', LDec.PriorGrooveIndex,
      'enabled', ABridgeEnabled,
      'bridge_muted', False,
      'was_pinned', LDec.KitTrace.WasPinned,
      'chosen_groove_index', LDec.ChosenGrooveIndex,
      'chosen_bass_mode', LDec.ChosenBassMode,
      'shared_accent_steps', LDec.SharedAccentSteps,
      'used_transition_support', LDec.UsedTransitionSupport]);
    LAlts := TJSONArray.Create;
    LContribs := TJSONArray.Create;
    for J := 0 to High(LDec.KitTrace.FinalEvaluation.Candidates) do
    begin
      LCand := LDec.KitTrace.FinalEvaluation.Candidates[J];
      LAltObj := TJSONObject.Create([
        'candidate_key', LCand.CandidateKey,
        'score_milli', LCand.TotalScoreMilli,
        'chosen', LCand.CandidateKey = LDec.KitTrace.ChosenCandidateKey]);
      LAlts.Add(LAltObj);
      if LCand.CandidateKey = LDec.KitTrace.ChosenCandidateKey then
      begin
        for K := 0 to High(LCand.Contributions) do
        begin
          LCntb := LCand.Contributions[K];
          LContribObj := TJSONObject.Create;
          LContribObj.Add('behavior_id', LCntb.BehaviorId);
          LContribObj.Add('evidence_id', LCntb.EvidenceId);
          LContribObj.Add('origin', RelationshipOriginName(LCntb.Origin));
          LContribObj.Add('delta_milli', LCntb.EffectiveDeltaMilli);
          if LCntb.EffectiveDeltaMilli >= 0 then LSgn := '+' else LSgn := '';
          LContribObj.Add('summary', Format('%s (%s%d milli)',
            [LCntb.BehaviorId, LSgn, LCntb.EffectiveDeltaMilli]));
          LContribs.Add(LContribObj);
        end;
      end;
    end;
    LObj.Add('alternatives', LAlts);
    LObj.Add('contributions', LContribs);
    Result.Add(LObj);
  end;
end;

function EncodeWfcEvolutionReport(const ARep: TWfcEvolutionReport): TJSONObject;
var
  LRoundsArr, LSlicesArr, LPairArr: TJSONArray;
  LRndObj: TJSONObject;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('version', WfcEvolutionVersion);
  Result.Add('enabled', ARep.Enabled);
  Result.Add('steps_requested', ARep.StepsRequested);
  Result.Add('steps_completed', ARep.StepsCompleted);
  Result.Add('total_cells', ARep.TotalCells);
  Result.Add('total_cells_mutated', ARep.TotalCellsMutated);
  Result.Add('total_holes_solved', ARep.TotalHolesSolved);
  Result.Add('total_holes_preserved', ARep.TotalHolesPreserved);
  Result.Add('graph2_bars_mutated', ARep.Graph2BarsMutated);
  Result.Add('graph3_phrases_mutated', ARep.Graph3PhrasesMutated);
  Result.Add('graph4_bars_mutated', ARep.Graph4BarsMutated);
  Result.Add('total_graph1_fallbacks', ARep.TotalGraph1Fallbacks);
  Result.Add('total_graph2_contradictions', ARep.TotalGraph2Contradictions);
  Result.Add('total_graph3_contradictions', ARep.TotalGraph3Contradictions);
  Result.Add('total_graph4_contradictions', ARep.TotalGraph4Contradictions);
  if ARep.BaselineActivity.Available then
    Result.Add('baseline_activity', EncodeSourceActivityStageJSON(ARep.BaselineActivity));
  Result.Add('elapsed_ms', ARep.ElapsedMs);
  LRoundsArr := TJSONArray.Create;
  for I := 0 to High(ARep.Rounds) do
  begin
    LRndObj := TJSONObject.Create;
    LRndObj.Add('round', ARep.Rounds[I].RoundIndex);
    LRndObj.Add('slice_count', ARep.Rounds[I].SliceCount);
    LRndObj.Add('target_width_cells', ARep.Rounds[I].TargetWidthCells);
    LRndObj.Add('erased_cells', ARep.Rounds[I].ErasedCells);
    LRndObj.Add('changed_cells', ARep.Rounds[I].ChangedCells);
    LRndObj.Add('holes_solved', ARep.Rounds[I].HolesSolved);
    LRndObj.Add('holes_preserved', ARep.Rounds[I].HolesPreserved);
    LRndObj.Add('graph2_bars_changed', ARep.Rounds[I].Graph2BarsChanged);
    LRndObj.Add('graph3_phrases_changed', ARep.Rounds[I].Graph3PhrasesChanged);
    LRndObj.Add('graph4_bars_changed', ARep.Rounds[I].Graph4BarsChanged);
    LRndObj.Add('graph1_fallbacks', ARep.Rounds[I].Graph1FallbackCount);
    LRndObj.Add('graph1_contradictions', ARep.Rounds[I].Graph1ContradictionCount);
    LRndObj.Add('graph2_contradictions', ARep.Rounds[I].Graph2ContradictionCount);
    LRndObj.Add('graph3_contradictions', ARep.Rounds[I].Graph3ContradictionCount);
    LRndObj.Add('graph4_contradictions', ARep.Rounds[I].Graph4ContradictionCount);
    LRndObj.Add('groove_trans_preserved', ARep.Rounds[I].GrooveTransPreserved);
    if ARep.Rounds[I].BeforeActivity.Available then
      LRndObj.Add('before_activity', EncodeSourceActivityStageJSON(ARep.Rounds[I].BeforeActivity));
    if ARep.Rounds[I].AfterActivity.Available then
      LRndObj.Add('after_activity', EncodeSourceActivityStageJSON(ARep.Rounds[I].AfterActivity));
    if ARep.Rounds[I].FirstChange.Detected then
      LRndObj.Add('first_change', TJSONObject.Create([
        'detected', True,
        'role', SourceActivityRoleKey(ARep.Rounds[I].FirstChange.Role),
        'cell', ARep.Rounds[I].FirstChange.CellIndex,
        'frame', ARep.Rounds[I].FirstChange.Frame,
        'before_state', RoleEvidenceStateKey(ARep.Rounds[I].FirstChange.BeforeState),
        'after_state', RoleEvidenceStateKey(ARep.Rounds[I].FirstChange.AfterState),
        'before_pitch', ARep.Rounds[I].FirstChange.BeforePitch,
        'after_pitch', ARep.Rounds[I].FirstChange.AfterPitch,
        'reason', ARep.Rounds[I].FirstChange.Reason]));
    LSlicesArr := TJSONArray.Create;
    for J := 0 to High(ARep.Rounds[I].Slices) do
    begin
      LPairArr := TJSONArray.Create;
      LPairArr.Add(ARep.Rounds[I].Slices[J].StartCell);
      LPairArr.Add(ARep.Rounds[I].Slices[J].EndCell);
      LSlicesArr.Add(LPairArr);
    end;
    LRndObj.Add('slices', LSlicesArr);
    LRoundsArr.Add(LRndObj);
  end;
  Result.Add('rounds', LRoundsArr);
end;

function EncodeOrchestrationSummary(const AOrch: TProductionOrchestrationConfig;
  const APlan: TProductionPlan): TJSONObject;
type
  TPairRec = record
    LeftKey: String;
    RightKey: String;
    Weight: Double;
  end;
var
  LVoicesArr, LHL, LHK, LKits, LAuxs: TJSONArray;
  LRow: TJSONObject;
  LPairs: array of TPairRec;
  LPairTmp: TPairRec;
  I, J, N, LCount: Integer;
  W: Double;
  LKit: TPercussionCharacter;
  LAux: TOrchestrationAuxKind;
begin
  Result := TJSONObject.Create;
  Result.Add('enabled', AOrch.Enabled and APlan.OrchestrationEnabled);
  Result.Add('dynamic_mode', AOrch.DynamicMode);
  Result.Add('source_windows', AOrch.Corpus.SourceWindowCount);
  Result.Add('origin', AOrch.Corpus.OriginSummary);
  Result.Add('summary', APlan.OrchestrationSummary);
  Result.Add('voices_summary', APlan.OrchestrationVoicesSummary);
  Result.Add('default_bass', AOrch.DefaultBassId);
  Result.Add('default_harmony', AOrch.DefaultHarmId);
  Result.Add('default_lead', AOrch.DefaultLeadId);
  Result.Add('default_kit', PercussionCharacterKey(AOrch.DefaultKit));
  Result.Add('default_aux', OrchestrationAuxKey(AOrch.DefaultAux));
  Result.Add('force_aux', AOrch.ForceAux);

  N := Length(AOrch.Corpus.Voices);
  LVoicesArr := TJSONArray.Create;
  for I := 0 to N - 1 do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('id', AOrch.Corpus.Voices[I].InstrumentId);
    LRow.Add('weight', Round(AOrch.Corpus.Voices[I].ObservedWeight * 1000) / 1000);
    if I < Length(AOrch.Corpus.BassWeights) then
      LRow.Add('bass_weight', Round(AOrch.Corpus.BassWeights[I] * 1000) / 1000)
    else
      LRow.Add('bass_weight', 0.0);
    if I < Length(AOrch.Corpus.HarmWeights) then
      LRow.Add('harm_weight', Round(AOrch.Corpus.HarmWeights[I] * 1000) / 1000)
    else
      LRow.Add('harm_weight', 0.0);
    if I < Length(AOrch.Corpus.LeadWeights) then
      LRow.Add('lead_weight', Round(AOrch.Corpus.LeadWeights[I] * 1000) / 1000)
    else
      LRow.Add('lead_weight', 0.0);
    LVoicesArr.Add(LRow);
  end;
  Result.Add('voices', LVoicesArr);

  { Top vertical Harmony <-> Lead co-occurrence neighbor pairs }
  LHL := TJSONArray.Create;
  LPairs := nil;
  if (N > 0) and (Length(AOrch.Corpus.HarmLeadCooccur) >= N * N) then
  begin
    for I := 0 to N - 1 do
      for J := 0 to N - 1 do
      begin
        W := AOrch.Corpus.HarmLeadCooccur[I * N + J];
        if W > 0.015 then
        begin
          LCount := Length(LPairs);
          SetLength(LPairs, LCount + 1);
          LPairs[LCount].LeftKey := AOrch.Corpus.Voices[I].InstrumentId;
          LPairs[LCount].RightKey := AOrch.Corpus.Voices[J].InstrumentId;
          LPairs[LCount].Weight := W;
        end;
      end;
    for I := 0 to High(LPairs) - 1 do
      for J := I + 1 to High(LPairs) do
        if LPairs[J].Weight > LPairs[I].Weight then
        begin
          LPairTmp := LPairs[I];
          LPairs[I] := LPairs[J];
          LPairs[J] := LPairTmp;
        end;
    for I := 0 to Min(7, High(LPairs)) do
      LHL.Add(TJSONObject.Create([
        'harmony', LPairs[I].LeftKey,
        'lead', LPairs[I].RightKey,
        'weight', Round(LPairs[I].Weight * 1000) / 1000]));
  end;
  Result.Add('top_harm_lead_pairs', LHL);

  { Top vertical Harmony <-> Kit co-occurrence neighbor pairs }
  LHK := TJSONArray.Create;
  LPairs := nil;
  if (N > 0) and (Length(AOrch.Corpus.HarmKitCooccur) >= N * OrchestrationKitCount) then
  begin
    for I := 0 to N - 1 do
      for J := 0 to OrchestrationKitCount - 1 do
      begin
        W := AOrch.Corpus.HarmKitCooccur[I * OrchestrationKitCount + J];
        if W > 0.02 then
        begin
          LCount := Length(LPairs);
          SetLength(LPairs, LCount + 1);
          LPairs[LCount].LeftKey := AOrch.Corpus.Voices[I].InstrumentId;
          LPairs[LCount].RightKey := PercussionCharacterKey(TPercussionCharacter(J));
          LPairs[LCount].Weight := W;
        end;
      end;
    for I := 0 to High(LPairs) - 1 do
      for J := I + 1 to High(LPairs) do
        if LPairs[J].Weight > LPairs[I].Weight then
        begin
          LPairTmp := LPairs[I];
          LPairs[I] := LPairs[J];
          LPairs[J] := LPairTmp;
        end;
    for I := 0 to Min(5, High(LPairs)) do
      LHK.Add(TJSONObject.Create([
        'harmony', LPairs[I].LeftKey,
        'kit', LPairs[I].RightKey,
        'weight', Round(LPairs[I].Weight * 1000) / 1000]));
  end;
  Result.Add('top_harm_kit_pairs', LHK);

  LKits := TJSONArray.Create;
  for LKit := Low(TPercussionCharacter) to High(TPercussionCharacter) do
  begin
    W := AOrch.Corpus.KitWeights[Ord(LKit)];
    if W > 0.01 then
      LKits.Add(TJSONObject.Create([
        'key', PercussionCharacterKey(LKit),
        'label', PercussionCharacterLabel(LKit),
        'weight', Round(W * 1000) / 1000]));
  end;
  Result.Add('kit_weights', LKits);

  LAuxs := TJSONArray.Create;
  for LAux := Low(TOrchestrationAuxKind) to High(TOrchestrationAuxKind) do
  begin
    W := AOrch.Corpus.AuxWeights[Ord(LAux)];
    if W > 0.01 then
      LAuxs.Add(TJSONObject.Create([
        'key', OrchestrationAuxKey(LAux),
        'label', OrchestrationAuxLabel(LAux),
        'weight', Round(W * 1000) / 1000]));
  end;
  Result.Add('aux_weights', LAuxs);
end;

function RunStudioInstrumentalStream(const ACatalogRoot, AJobId: String;
  const ARequest, ASettings, ALearning: TJSONObject; const AMaterial: TStudioStreamMaterial;
  const ARoles: TInstrumentalRoles; const ADrums: TPercussionDefinitions;
  const ACheck: TInstrumentalWorkCheck; const AProgress: TWorkProgressCallback): TJSONObject;
var
  LOptions: TInstrumentalStreamOptions;
  LStyleRecipe: TSemanticInstrumentalRecipe;
  LStream: TInstrumentalMusicStream;
  LStyleStream: TSemanticInstrumentalStream;
  LOutput: TStudioInstrumentalOutput;
  LDecisions, LPerformedDecisions: TStudioDecisionWriter;
  LEnabledPartsArr: TJSONArray;
  LIsolObj: TJSONObject;
  LMaster: TAudioSamples;
  LStems: TBusSampleBlocks;
  LModels: TLayerModelTexts;
  LProviderNames: TLayerModelTexts;
  LMeta, LStored, LReference, LEstimate, LRow, LKeptRelObj: TJSONObject;
  LKeptDir: TRelationshipDirective;
  LProviders, LGraph, LModelsJson, LModelNames: TJSONArray;
  LRecipeRows: TJSONArray;
  LRhythms, LConstraints, LTokens: TJSONArray;
  LDirectory, LModelText, LModelHash: String;
  LConfig: TWfcMusicVoicesGraphConfig;
  LReplayConfig: TJSONObject;
  LPairs, LDrumRecipes: TJSONArray;
  I, J, K, LDrumWidth: Integer;
  LTailFrames: Int64;
  LClock: TIncrementalTempoClock;
  LExpression: TMusicalExpressions;
  LControls: TMusicalPartControls;
  LPolicies: TInstrumentalProviderPolicies;
  LRoleNames: TLayerNames;
  LTonic, LTonicBias: Integer;
  LHasGraphControls, LHasExpression: Boolean;
  LTotalCells: Int64;
  LProdPlan: TProductionPlan;
  LPhrasePlan, LHotPhrasePlan: TPhrasePlan;
  LProdJson, LPhraseJson: TJSONObject;
  LBarsArr, LPhrasesArr, LMotifPrevArr, LGrooveOptions: TJSONArray;
  LAllBarStarts: TInt64Array;
  LActiveStyleGraph: TLearnedStyleGraph;
  LFramesPerBar, LLastFlushFrame, LHeaderBytes: Int64;
  LLastChapter, LBaseBpm, LMinBpm, LMaxBpm: Integer;
  LHasTempoVar: Boolean;
  LCheckpoint: TJSONObject;
  LStagePath, LLastArc, LLastTex: String;
  LHotPlan: TProductionPlan;
  LEvoRep: TWfcEvolutionReport;
  LMixRecipe: TStemMixRecipe;
  LCleanParts: TPartMixRecipes;
  LAdaptReceipt, LAdaptPartObj: TJSONObject;
  LAdaptPartsArr, LAdaptVoicesArr: TJSONArray;
  LCatFps: TInstrumentFingerprints;
  LSrcBandVec, LCatVec: TTimbreVector;
  LAdaptXfer, LCleanInitXfer: TAdaptiveTimbreTransfer;
  LRoleIdx, LFpIdx, LVoiceIdx, LAtEntry: Integer;
  LFoundCat, LIsCond, LAnyCond, LAlreadyAdded, LHasCleanInit: Boolean;
  LBestCleanW, LVoiceRoleW: Double;
  LBandLabel, LAdaptInstId, LFallbackInstId, LVoiceId: String;
  LAdaptPct: Integer;
  LAdaptAlign01: Double;
  { Physical string modeling parallel render state }
  LHasPotentialPhysical, LUsePhysicalPath: Boolean;
  LPhysKind: TPhysicalInstrumentKind;
  LPhysCapFrames, LMaxPhysFrames, LRecFrames, LBlockStart, LBlockLen, LGlobalFrameIdx: Int64;
  LRecBlocks, LBlockIdx, LStemIdx, LPhysRoleIdx, LFrameIdx, LSnapCursor: Integer;
  LCandInstIds: array[0..3] of String;
  LCandIdx: Integer;
  LPbufMaster: TPhysFloatSamples;
  LPbufStems: array[0..5] of TPhysFloatSamples;
  LPbufArc: array of Single;
  LFrameArc: TPhysicalArcCurve;
  LPbufBlockStart, LPbufBlockLen: array of Int64;
  LChapBlock: array of Integer;
  LChapPlan: array of TProductionPlan;
  LChapStartBar: array of Int64;
  LChapBarStarts: array of TInt64Array;
  LChapCount: Integer;
  LPhysLedgers: TPhysicalRoleLedgers;
  LPhysResults: TPhysicalRoleRenderResults;
  LPhysDrumResult: TPhysicalDrumRenderResult;
  LDrumWork: TPhysicalRenderWork;
  LUsePhysicalStrings, LUsePhysicalDrums: Boolean;
  LUserLevels: array[0..5] of Double;
  LDrumStemIdx: Integer;
  LPhysDeltaScale: Double;
  LPhysMeta: TJSONObject;
  LPhysAnyRendered: Boolean;
  LVocalStemBuf: TAudioSamples;
  LVocalEvents: TVocalScoreEvents;
  LVocalMeta: TVocalScoreMetadata;
  LVocalScoreJson, LVocalTrackMeta, LVocalAsset, LVocalPartRow: TJSONObject;
  LVocalAssetWriter: TListeningAssetWriter;
  LVocalWavWriter: TWavePcm16Writer;
  LVocalPhrCount, LVocalLastPhrId, LVocalIdx: Integer;
  LVocalGain: Double;

  function CanOverlapDrums: Boolean;
  const
    { Three extra stereo float32 stems can coexist with the string buffers. }
    MaxFrames = (96 * 1024 * 1024) div (3 * 2 * SizeOf(Single));
  var
    LRole, LWorkers, LCpus: Integer;
    {$ifdef windows}
    LProcessMask, LSystemMask: DWORD_PTR;
    {$endif}
  begin
    if LRecFrames > MaxFrames then Exit(False);
    LWorkers := 0;
    for LRole := 0 to 2 do
      if LPhysLedgers[LRole].HasPhysicalNotes and (LPhysLedgers[LRole].Count > 0) then
        Inc(LWorkers);
    LCpus := System.CPUCount;
    {$ifdef windows}
    { The Windows RTL reports the whole machine even for a pinned worker. }
    if GetProcessAffinityMask(GetCurrentProcess, LProcessMask, LSystemMask) then
      LCpus := PopCnt(LProcessMask);
    {$endif}
    Result := LCpus > LWorkers;
  end;

  procedure RenderDrums;
  var
    LLedger: TPhysicalDrumLedger;
  begin
    LLedger := LStream.CopyPhysicalDrumLedger;
    RenderPhysicalDrumStems(LLedger, StudioInstrumentalRate, LRecFrames,
      LOptions.PhysicalQuality, AMaterial.AcousticProfile, LOptions.Seed xor $57D00,
      LPhysDrumResult, TPhysicalRenderCheck(ACheck), AProgress,
      AMaterial.PerformanceExpressionVersion);
    if LPhysDrumResult.Active then
      MixPhysicalDrumStems(LPhysDrumResult, LOutput.CopyMixRecipe, StudioInstrumentalRate,
        TPhysicalRenderCheck(ACheck), AProgress);
  end;

  function EncodeCompositionSectionsFromStitched(const ABarsArr, APhrasesArr: TJSONArray;
    const AMusicFrames: Int64; const ASampleRate: Integer): TJSONArray;
  var
    LStitched: TProductionPlan;
    LStarts: TProductionBarFrames;
    LSecs: TCompositionSections;
    LBarObj, LPhrObj, LSecObj: TJSONObject;
    LEntrArr: TJSONArray;
    LSecKind: TProductionSectionKind;
    LDrumRole: TProductionDrumPhraseRole;
    I, S, PIdx, LMotifSlot, LPStart, LPEnd: Integer;
    LCadSum, LPrevCad, LCadTok, LMDev: String;
    LHasRet, LHasLead, LHasDrums, LHasBass, LHasHarm: Boolean;
    LRateF: Double;
  begin
    Result := TJSONArray.Create;
    if (ABarsArr = nil) or (ABarsArr.Count <= 0) then Exit;
    LStitched := Default(TProductionPlan);
    LStitched.Enabled := True;
    LStitched.Solved := True;
    LStitched.BarCount := ABarsArr.Count;
    SetLength(LStitched.Bars, ABarsArr.Count);
    SetLength(LStarts, ABarsArr.Count);
    for I := 0 to ABarsArr.Count - 1 do
    begin
      LBarObj := ABarsArr.Objects[I];
      LStarts[I] := LBarObj.Get('start_frame', Int64(0));
      LSecKind := pskThemeA;
      if not TryParseProductionSectionToken(LBarObj.Get('section', ''), LSecKind) then
        LSecKind := pskThemeA;
      LDrumRole := dprPocketA;
      if not TryParseProductionDrumPhraseToken(LBarObj.Get('drum_phrase', ''), LDrumRole) then
        LDrumRole := dprPocketA;
      LStitched.Bars[I].BarIndex := I;
      LStitched.Bars[I].Section := LSecKind;
      LStitched.Bars[I].SectionToken := ProductionSectionToken(LSecKind);
      LStitched.Bars[I].ArcToken := LBarObj.Get('arc', '');
      LStitched.Bars[I].DrumPhrase := LDrumRole;
      if (LLastChapter = 0) and (I <= High(LProdPlan.Bars)) then
        LStitched.Bars[I].SectionMotifSlot := LProdPlan.Bars[I].SectionMotifSlot
      else if LSecKind in [pskThemeA, pskThemeAVar] then
        LStitched.Bars[I].SectionMotifSlot := IfThen(LPhrasePlan.PrimaryHookSlot >= 0, LPhrasePlan.PrimaryHookSlot, 0)
      else if LSecKind = pskContrastB then
        LStitched.Bars[I].SectionMotifSlot := IfThen(LPhrasePlan.ContrastHookSlot >= 0, LPhrasePlan.ContrastHookSlot, 1)
      else
        LStitched.Bars[I].SectionMotifSlot := -1;
    end;
    LSecs := BuildCompositionSections(LStitched, LStarts, AMusicFrames);
    LRateF := 1.0 * Max(1, ASampleRate);
    for S := 0 to High(LSecs) do
    begin
      LCadSum := '';
      LPrevCad := '';
      LHasRet := LSecs[S].HasHookReturn;
      LMDev := LSecs[S].MotifDevelopment;
      LHasBass := False;
      LHasHarm := False;
      LHasLead := False;
      LHasDrums := False;
      for I := LSecs[S].StartBar to Min(ABarsArr.Count - 1, LSecs[S].EndBar) do
      begin
        LBarObj := ABarsArr.Objects[I];
        if LBarObj.Get('dyn_pct', 100) > 15 then
        begin
          LHasBass := True;
          LHasHarm := True;
        end;
        if (LBarObj.Get('drum_pct', 100) > 15) and
           (LBarObj.Get('drum_phrase', '') <> 'drum_tacet') then
          LHasDrums := True;
      end;
      LMotifSlot := LSecs[S].MotifSlot;
      if (LSecs[S].Kind in [pskThemeA, pskThemeAVar]) and (LPhrasePlan.PrimaryHookSlot >= 0) then
        LMotifSlot := LPhrasePlan.PrimaryHookSlot
      else if (LSecs[S].Kind = pskContrastB) and (LPhrasePlan.ContrastHookSlot >= 0) then
        LMotifSlot := LPhrasePlan.ContrastHookSlot;
      if APhrasesArr <> nil then
      begin
        for PIdx := 0 to APhrasesArr.Count - 1 do
        begin
          if APhrasesArr[PIdx].JSONType <> jtObject then Continue;
          LPhrObj := APhrasesArr.Objects[PIdx];
          LPStart := LPhrObj.Get('start_bar', 0);
          LPEnd := LPhrObj.Get('end_bar', LPStart);
          if (LPEnd < LSecs[S].StartBar) or (LPStart > LSecs[S].EndBar) then Continue;
          if (LPhrObj.Get('density', '') <> 'cd_tacet') and
             (LPhrObj.Get('role', '') <> 'phr_breath') then
            LHasLead := True;
          if LPhrObj.Get('is_hook_return', False) then
          begin
            LHasRet := True;
            if (LPhrObj.Get('variation_contour_shift', 0) <> 0) or
               (LPhrObj.Get('variation_ending_delta', 0) <> 0) or
               (LPhrObj.Get('variation_step', -1) >= 0) then
              LMDev := 'return_varied';
          end;
          if (LMotifSlot < 0) and (LSecs[S].Kind in [pskThemeA, pskThemeAVar, pskContrastB]) and
             (LPhrObj.Get('motif_slot', -1) >= 0) then
            LMotifSlot := LPhrObj.Get('motif_slot', -1);
          LCadTok := LPhrObj.Get('harmonic_cadence', '');
          if (LCadTok <> '') and (LCadTok <> LPrevCad) then
          begin
            if LCadSum <> '' then LCadSum := LCadSum + ' -> ';
            LCadSum := LCadSum + LCadTok;
            LPrevCad := LCadTok;
          end;
        end;
      end;
      LEntrArr := TJSONArray.Create;
      if LHasBass and (not AMaterial.DisabledParts[0]) then LEntrArr.Add('bass');
      if LHasHarm and (not AMaterial.DisabledParts[1]) then LEntrArr.Add('harmony');
      if LHasLead and (not AMaterial.DisabledParts[2]) then LEntrArr.Add('lead');
      if LHasDrums then
      begin
        if not AMaterial.DisabledParts[3] then LEntrArr.Add('kick');
        if not AMaterial.DisabledParts[4] then LEntrArr.Add('snare');
        if not AMaterial.DisabledParts[5] then LEntrArr.Add('hat');
      end;
      LSecObj := TJSONObject.Create;
      LSecObj.Add('index', LSecs[S].Index);
      LSecObj.Add('section_id', LSecs[S].SectionId);
      LSecObj.Add('kind', LSecs[S].LabelName);
      LSecObj.Add('token', LSecs[S].Token);
      LSecObj.Add('start_bar', LSecs[S].StartBar);
      LSecObj.Add('end_bar', LSecs[S].EndBar);
      LSecObj.Add('start_frame', LSecs[S].StartFrame);
      LSecObj.Add('end_frame', LSecs[S].EndFrame);
      LSecObj.Add('start_sec', Round(((1.0 * LSecs[S].StartFrame) / LRateF) * 1000.0) / 1000.0);
      LSecObj.Add('end_sec', Round(((1.0 * LSecs[S].EndFrame) / LRateF) * 1000.0) / 1000.0);
      LSecObj.Add('motif_slot', LMotifSlot);
      LSecObj.Add('motif_development', LMDev);
      LSecObj.Add('tension_01', LSecs[S].Tension01);
      LSecObj.Add('entrances', LEntrArr);
      LSecObj.Add('arc_summary', LSecs[S].ArcSummary);
      LSecObj.Add('cadence_summary', LCadSum);
      LSecObj.Add('transition_kind', LSecs[S].TransitionKind);
      LSecObj.Add('transition_in', LSecs[S].TransitionKind);
      LSecObj.Add('transition_out', LSecs[S].TransitionOut);
      LSecObj.Add('has_hook_return', LHasRet);
      LSecObj.Add('planned_ending', LSecs[S].PlannedEnding);
      Result.Add(LSecObj);
    end;
  end;
  procedure BuildGlobalBarStartFrames(const AStreamObj: TInstrumentalMusicStream;
    out AStarts: TInt64Array);
  var
    LSimClock: TIncrementalTempoClock;
    LSimFrames, LCell, LStep, LTotalBarsCount: Int64;
    LBar: Integer;
  begin
    LTotalBarsCount := Max(Int64(1), AStreamObj.TotalBars);
    AStarts := AStreamObj.CopyBarStartFrames;
    if Length(AStarts) >= LTotalBarsCount then Exit;
    SetLength(AStarts, Integer(LTotalBarsCount));
    for LBar := 0 to High(AStarts) do AStarts[LBar] := 0;
    LSimClock := TIncrementalTempoClock.Create(LOptions.TicksPerQuarter, StudioInstrumentalRate);
    try
      LSimFrames := 0;
      LCell := 0;
      while LCell < AStreamObj.TotalCells do
      begin
        if LSimFrames >= LOptions.MusicFrames then Break;
        if (LCell mod 8) = 0 then
        begin
          LBar := Integer(LCell div 8);
          if LBar < Length(AStarts) then
            AStarts[LBar] := LSimFrames;
        end;
        LStep := LSimClock.Advance(LOptions.StepTicks, LOptions.TempoMicroseconds);
        LStep := Min(LStep, LOptions.MusicFrames - LSimFrames);
        Inc(LSimFrames, LStep);
        Inc(LCell);
      end;
      for LBar := 1 to High(AStarts) do
        if (AStarts[LBar] = 0) and (AStarts[LBar - 1] > 0) then
          AStarts[LBar] := Min(LOptions.MusicFrames, AStarts[LBar - 1] + LFramesPerBar);
    finally
      LSimClock.Free;
    end;
  end;
  procedure AppendProductionChapterBars(const APlan: TProductionPlan; const AChapterStartBar: Int64);
  var
    LBIdx, LBarBpmVal: Integer;
    LGlobalBar, LBarStartF, LBarEndF: Int64;
    LBarObj: TJSONObject;
  begin
    if (LBarsArr = nil) or (not APlan.Enabled) then Exit;
    if APlan.HasTempoVariation then LHasTempoVar := True;
    for LBIdx := 0 to High(APlan.Bars) do
    begin
      LGlobalBar := AChapterStartBar + LBIdx;
      if LGlobalBar < LBarsArr.Count then Continue;
      if (LStream <> nil) and (LGlobalBar >= LStream.TotalBars) then Break;
      LBarBpmVal := Max(40, Min(240, Round(LBaseBpm *
        ((APlan.Bars[LBIdx].TempoScaleStart + APlan.Bars[LBIdx].TempoScaleEnd) * 0.5))));
      if LBarBpmVal < LMinBpm then LMinBpm := LBarBpmVal;
      if LBarBpmVal > LMaxBpm then LMaxBpm := LBarBpmVal;
      if (LGlobalBar >= 0) and (LGlobalBar < Length(LAllBarStarts)) then
        LBarStartF := LAllBarStarts[Integer(LGlobalBar)]
      else
        LBarStartF := Min(LOptions.MusicFrames, LGlobalBar * LFramesPerBar);
      if (LGlobalBar + 1 >= 0) and (LGlobalBar + 1 < Length(LAllBarStarts)) then
        LBarEndF := LAllBarStarts[Integer(LGlobalBar + 1)]
      else
        LBarEndF := Min(LOptions.MusicFrames, LBarStartF + LFramesPerBar);
      if LBarEndF < LBarStartF then LBarEndF := LBarStartF;
      LBarObj := TJSONObject.Create;
      LBarObj.Add('bar', LGlobalBar);
      LBarObj.Add('start_frame', LBarStartF);
      LBarObj.Add('end_frame', LBarEndF);
      LBarObj.Add('section', APlan.Bars[LBIdx].SectionToken);
      LBarObj.Add('section_block', APlan.Bars[LBIdx].SectionBlockIdx);
      LBarObj.Add('bar_in_section', APlan.Bars[LBIdx].BarInSection);
      LBarObj.Add('arc', APlan.Bars[LBIdx].ArcToken);
      LBarObj.Add('texture', APlan.Bars[LBIdx].TextureToken);
      LBarObj.Add('feel', APlan.Bars[LBIdx].FeelToken);
      LBarObj.Add('fx', APlan.Bars[LBIdx].FxSpaceToken);
      LBarObj.Add('tempo_scale_start', Round(APlan.Bars[LBIdx].TempoScaleStart * 1000) / 1000);
      LBarObj.Add('tempo_scale_end', Round(APlan.Bars[LBIdx].TempoScaleEnd * 1000) / 1000);
      LBarObj.Add('bar_bpm', LBarBpmVal);
      LBarObj.Add('bass', ProductionBassStyleName(APlan.Bars[LBIdx].BassStyle));
      LBarObj.Add('arp', ProductionArpStyleName(APlan.Bars[LBIdx].ArpStyle));
      LBarObj.Add('guitar', ProductionGuitarStyleName(APlan.Bars[LBIdx].GuitarStyle));
      LBarObj.Add('dyn_pct', APlan.Bars[LBIdx].DynamicPercent);
      LBarObj.Add('drum_pct', APlan.Bars[LBIdx].DrumDensityPercent);
      if APlan.Bars[LBIdx].MeasuredKitOnly then LBarObj.Add('measured_kit_only', True);
      LBarObj.Add('drum_phrase', APlan.Bars[LBIdx].DrumPhraseToken);
      LBarObj.Add('groove_pattern', APlan.Bars[LBIdx].GroovePatternToken);
      LBarObj.Add('groove_pattern_index', APlan.Bars[LBIdx].GroovePatternIndex);
      LBarObj.Add('voicing_role', APlan.Bars[LBIdx].VoicingToken);
      if APlan.Bars[LBIdx].DisplacedVoicingToken <> '' then
        LBarObj.Add('replaced_voicing', APlan.Bars[LBIdx].DisplacedVoicingToken);
      if APlan.Bars[LBIdx].VoicingPinConflict then
        LBarObj.Add('voicing_pin_conflict', True);
      if APlan.OrchestrationEnabled then
      begin
        LBarObj.Add('orch_bass', APlan.Bars[LBIdx].BassInstId);
        LBarObj.Add('orch_harmony', APlan.Bars[LBIdx].HarmInstId);
        LBarObj.Add('orch_lead', APlan.Bars[LBIdx].LeadInstId);
        LBarObj.Add('orch_perc', APlan.Bars[LBIdx].PercToken);
        LBarObj.Add('perc_kit', PercussionCharacterKey(APlan.Bars[LBIdx].PercKit));
        LBarObj.Add('aux_perc', OrchestrationAuxKey(APlan.Bars[LBIdx].AuxPerc));
      end;
      LBarObj.Add('cutoff_scale', Round(APlan.Bars[LBIdx].FilterCutoffScale * 100) / 100);
      LBarObj.Add('bloom_send', Round(APlan.Bars[LBIdx].BloomSend01 * 100));
      LBarObj.Add('echo_send', Round(APlan.Bars[LBIdx].EchoSend01 * 100));
      LBarObj.Add('chorus_send', Round(APlan.Bars[LBIdx].ChorusSend01 * 100));
      LBarObj.Add('phaser_send', Round(APlan.Bars[LBIdx].PhaserSend01 * 100));
      LBarObj.Add('drum_hall_send', Round(APlan.Bars[LBIdx].DrumHallSend01 * 100));
      LBarObj.Add('bloom_duck', Round(APlan.Bars[LBIdx].BloomDuck01 * 100));
      LBarObj.Add('sidechain_pump', Round(APlan.Bars[LBIdx].SidechainPump01 * 100));
      LBarObj.Add('pinned', APlan.Bars[LBIdx].Pinned);
      LBarsArr.Add(LBarObj);
    end;
  end;
  function OpeningJson(const APlan: THookPlan): TJSONObject;
  var
    LSteps, LEnds: TJSONArray;
    I: Integer;
  begin
    Result := TJSONObject.Create(['version', 1, 'experimental', True,
      'clock', 'eighth_notes', 'candidate_count', APlan.CandidateCount,
      'pair_count', APlan.PairCount, 'focus_matches', APlan.FocusMatches,
      'focus_factor', APlan.FocusFactor, 'harmony_velocity_pct', APlan.HarmonyVelocityPercent,
      'kept_count', APlan.KeptCount, 'inherited_lock', APlan.InheritedLock,
      'head_slot', APlan.Head, 'answer_slot', APlan.Answer,
      'split_step', APlan.Split, 'answer_start_step', APlan.AnswerStart,
      'phrase_end_step', APlan.PhraseEnd, 'kit_eligible_step', APlan.KitEligible,
      'bass_links', APlan.BassLinks, 'closest_differences', APlan.ClosestDifferences]);
    LEnds := TJSONArray.Create;
    Result.Add('ending_counts', LEnds);
    for I := 0 to 16 do LEnds.Add(APlan.EndingCounts[I]);
    Result.Add('return_bar', APlan.ReturnBar);
    Result.Add('follow_contour', APlan.FollowContour);
    Result.Add('follow_breaks', APlan.FollowBreaks);
    Result.Add('require_breaks', APlan.RequireBreaks);
    if APlan.AutomaticFigure then Result.Add('automatic_figure', True);
    if APlan.AutomaticAnswers then
    begin
      Result.Add('automatic_answers', True);
      Result.Add('backed_answers', Length(APlan.Answers));
    end;
    if APlan.RequireFigure then Result.Add('require_figure', True);
    if APlan.DevelopAnswer then
    begin
      Result.Add('develop_answer', True);
      if APlan.ExchangeSelected then Result.Add('backed_answers', 0)
      else Result.Add('backed_answers', Length(APlan.Answers));
    end;
    Result.Add('follow_pairs', APlan.FollowPairs);
    if APlan.ExchangeCandidates > 0 then
    begin
      Result.Add('exchange_candidates', APlan.ExchangeCandidates);
      Result.Add('exchange_weight', APlan.ExchangeWeight);
      Result.Add('exchange_selected', APlan.ExchangeSelected);
      if APlan.ExchangeSelected then
      begin
        Result.Add('exchange_groups', APlan.ExchangeGroups);
        LSteps := TJSONArray.Create;
        Result.Add('exchange_steps', LSteps);
        for I := 0 to 15 do
          if I in APlan.ExchangeSteps then LSteps.Add(I);
      end;
    end;
    if APlan.FigureCandidates > 0 then
    begin
      Result.Add('figure_candidates', APlan.FigureCandidates);
      Result.Add('figure_weight', APlan.FigureWeight);
      Result.Add('figure_selected', APlan.FigureSelected);
    end;
    Result.Add('head', EncodeMotifExample(APlan.HeadExample));
    Result.Add('answer', EncodeMotifExample(APlan.AnswerExample));
    LSteps := TJSONArray.Create;
    Result.Add('steps', LSteps);
    for I := 0 to APlan.PhraseEnd - 1 do
      LSteps.Add(TJSONObject.Create(['action', Ord(APlan.Motif.Action[I]),
        'accent', APlan.Motif.Accent[I], 'sub_count', APlan.Motif.SubCount[I],
        'relative_pitch', APlan.Motif.RelSemitone[I],
        'contour_evidence', I in APlan.Contour.Known,
        'backing_break_evidence', I in APlan.BreakEvidence,
        'backing_break', I in APlan.BreakSteps,
        'pair_eligible', I in APlan.PairEvidence, 'paired', I in APlan.PairSteps,
        'resolve_pitch', APlan.Contour.Pairs[I][0].ResolveTo,
        'first_interval', APlan.Contour.Pairs[I][0].Upper - APlan.Contour.Pairs[I][0].Lower,
        'second_interval', APlan.Contour.Pairs[I][1].Upper - APlan.Contour.Pairs[I][1].Lower,
        'moving_series', (APlan.Motif.ExprFlags[I] and CLgfMoving) <> 0,
        'sub_offset', APlan.Motif.SubOffsetQ[I],
        'sub_delta_1', APlan.Motif.SubDelta1[I], 'sub_delta_2', APlan.Motif.SubDelta2[I],
        'shared_parts', APlan.Motif.SharedRiff[I].Partners,
        'shared_pitch', APlan.Motif.SharedRiff[I].Semitones]));
    if APlan.FigureSelected then
      for I := 0 to APlan.PhraseEnd - 1 do
        if I in APlan.FigureSteps then
        begin
          LSteps.Objects[I].Add('figure_attack', True);
          LSteps.Objects[I].Add('source_band_accent', I in APlan.FigureAnchors);
        end;
  end;

  function StepList(const ASteps: THookSteps): TJSONArray;
  var
    S: Integer;
  begin
    Result := TJSONArray.Create;
    for S := 0 to 15 do
      if S in ASteps then Result.Add(S);
  end;

  function ThemeLineJson(const ALine: TThemeLine): TJSONObject;
  var
    LAnswer: TJSONObject;
    LNotes, LSteps, LFigures: TJSONArray;
    I: Integer;
  begin
    Result := TJSONObject.Create(['example_index', ALine.Example, 'step_budget', ALine.Budget]);
    if ALine.SinglePassage then Result.Add('single_passage', True);
    Result.Add('selected_steps', StepList(ALine.Played));
    Result.Add('backing_accents', StepList(ALine.BackingAccents));
    if ALine.BassAnchors <> [] then
    begin
      Result.Add('bass_anchors', StepList(ALine.BassAnchors));
      Result.Add('fitted_shift', ALine.FittedShift);
    end;
    if ALine.Turns.Steps <> [] then
      Result.Add('turn', TJSONObject.Create(['steps', StepList(ALine.Turns.Steps),
        'octave_choices', StepList(ALine.Turns.Options), 'returns', StepList(ALine.Turns.Returns)]));
    with ALine.Answer do
      if Count > 0 then
      begin
        LAnswer := TJSONObject.Create(['join_at', JoinAt, 'root', Root]);
        Result.Add('answer', LAnswer);
        LNotes := TJSONArray.Create;
        LSteps := TJSONArray.Create;
        LFigures := TJSONArray.Create;
        LAnswer.Add('pitches', LNotes);
        LAnswer.Add('steps', LSteps);
        LAnswer.Add('figures', LFigures);
        for I := 0 to Count - 1 do
        begin
          LNotes.Add(Integer(Notes[I]));
          LSteps.Add(Integer(Steps[I]));
          if I < Count - 2 then
            LFigures.Add(TJSONObject.Create(['slot', Integer(Slots[I]), 'example', Integer(Examples[I]),
              'attack', Integer(Offsets[I]), 'choices', Choices[I]]));
        end;
      end;
  end;

  function ReplyJson(const ACell: TPhraseCellPlan): TJSONObject;
  var
    I: Integer;
    LResolved: THookSteps;
    procedure AddSteps(const AName: String; const ASteps: THookSteps);
    begin
      Result.Add(AName, StepList(ASteps));
    end;
  begin
    Result := TJSONObject.Create;
    I := ACell.Reply.SourceIndex;
    Result.Add('example_index', I);
    if (I >= 0) and (ACell.MotifSlot >= 0) and (ACell.MotifSlot < Length(LOptions.LearnedMotifs.Motifs)) then
      with LOptions.LearnedMotifs.Motifs[ACell.MotifSlot] do
        if I < ExampleCount then Result.Add('example', EncodeMotifExample(Examples[I]));
    if ACell.Reply.LinkOffered then
    begin
      if ACell.Reply.Linked then Result.Add('link_choice', 'linked')
      else Result.Add('link_choice', 'local');
      AddSteps('lead_rest_steps', ACell.Reply.LeadRests);
      if ACell.Reply.KitChoice then
        Result.Add('kit_velocity_pct', ACell.Reply.KitVelocityPercent);
      Result.Add('second_tail_varied', ACell.Reply.SecondTailVaried);
      if ACell.Reply.SecondTailVaried then
      begin
        Result.Add('second_tail_kind', ACell.Reply.SecondTailKind);
        Result.Add('second_tail_pitch_delta', ACell.Reply.SecondTailPitchDelta);
        Result.Add('second_tail_accent_pct', ACell.Reply.SecondTailAccentPercent);
        Result.Add('second_tail_gate_pct', ACell.Reply.SecondTailGatePercent);
      end;
    end;
    AddSteps('eligible_steps', ACell.Reply.Offered);
    AddSteps('break_steps', ACell.Reply.BreakSteps);
    AddSteps('pair_eligible_steps', ACell.Reply.PairEvidence);
    AddSteps('paired_steps', ACell.Reply.PairSteps);
    if ACell.Reply.OctaveOptions <> [] then
    begin
      AddSteps('octave_options', ACell.Reply.OctaveOptions);
      AddSteps('lower_octaves', ACell.Reply.LowerOctaves);
    end;
    LResolved := [];
    for I := 0 to 15 do
      if (I in ACell.Reply.PairSteps) and
        (ACell.Reply.Contour.Pairs[I][0].ResolveTo <> 0) then Include(LResolved, I);
    AddSteps('resolution_steps', LResolved);
  end;

  function HookAnswerJson(const A: THookAnswer): TJSONObject;
  begin
    Result := TJSONObject.Create(['choices', A.Choices, 'slot', A.Slot, 'example', A.Example,
      'start_step', A.Start, 'first_step', A.FirstStep, 'first_pitch', A.FirstPitch,
      'low_pitch', A.LowPitch, 'high_pitch', A.HighPitch]);
    if not A.BackedReturn then Exit;
    if A.PriorWeight > 0 then
    begin
      Result.Add('prior_weight', A.PriorWeight);
      Result.Add('weight', A.Weight);
      Result.Add('motion', A.Motion);
    end;
    Result.Add('kind', 'backed');
    if (A.Slot >= 0) and (A.Slot < Length(LOptions.LearnedMotifs.Motifs)) then
      with LOptions.LearnedMotifs.Motifs[A.Slot] do
        if (A.Example >= 0) and (A.Example < ExampleCount) then
          with Examples[A.Example] do
            Result.Add('source', TJSONObject.Create(['source_id', SourceId, 'sample_rate', SampleRate,
              'first_frame', FirstFrame, 'end_frame', EndFrame]));
  end;

  procedure AppendPhraseChapterItems(const APlan: TPhrasePlan; const AChapterStartBar: Int64);
  var
    LPIdx, K: Integer;
    LDensity: TPhraseContourDensity;
    LTheme: TJSONArray;
    LStartB, LEndB, LMaxB: Int64;
    LItemObj: TJSONObject;
  begin
    if (LPhrasesArr = nil) or (not APlan.Enabled) then Exit;
    LMaxB := Max(Int64(0), LStream.TotalBars - 1);
    for LPIdx := 0 to High(APlan.Phrases) do
    begin
      LStartB := AChapterStartBar + APlan.Phrases[LPIdx].StartBar;
      if LStartB > LMaxB then Break;
      LEndB := Min(LMaxB, AChapterStartBar + APlan.Phrases[LPIdx].EndBar);
      if (LPhrasesArr.Count > 0) and
         (LStartB <= LPhrasesArr.Objects[LPhrasesArr.Count - 1].Int64s['start_bar']) then
        Continue;
      LItemObj := TJSONObject.Create;
      LItemObj.Add('phrase', LPhrasesArr.Count);
      LItemObj.Add('start_bar', LStartB);
      LItemObj.Add('end_bar', LEndB);
      LItemObj.Add('role', APlan.Phrases[LPIdx].RoleToken);
      LItemObj.Add('plays_hook', APlan.Phrases[LPIdx].PlaysHook);
      LItemObj.Add('return_suggested', APlan.Phrases[LPIdx].ReturnSuggested);
      LItemObj.Add('return_pinned', APlan.Phrases[LPIdx].ReturnPinned);
      LItemObj.Add('return_weight', APlan.Phrases[LPIdx].ReturnWeight);
      if APlan.Phrases[LPIdx].HookAnswer.Choices > 0 then
        LItemObj.Add('hook_answer', HookAnswerJson(APlan.Phrases[LPIdx].HookAnswer));
      LItemObj.Add('density', APlan.Phrases[LPIdx].DensityToken);
      LItemObj.Add('motif_slot', APlan.Phrases[LPIdx].MotifSlot);
      { These indices describe the input to the phrase solve. A subsequent
        production refinement may choose a different performed groove. }
      LTheme := nil;
      for K := 0 to High(APlan.Phrases[LPIdx].Backing) do
        with APlan.Phrases[LPIdx].Backing[K] do
          if BaseWeight > 0 then
          begin
            if LTheme = nil then
            begin
              LTheme := TJSONArray.Create;
              LItemObj.Add('backing_preferences_v1', LTheme);
              LItemObj.Add('input_groove_a', APlan.Phrases[LPIdx].BackingFirst);
              LItemObj.Add('input_groove_b', APlan.Phrases[LPIdx].BackingSecond);
            end;
            LTheme.Add(TJSONObject.Create(['slot', K, 'example', Example,
              'first_matches', FirstMatches, 'second_matches', SecondMatches,
              'before', BaseWeight, 'weight', Weight]));
          end;
      LTheme := nil;
      for LDensity := Low(TThemeDensity) to High(TThemeDensity) do
        with APlan.Phrases[LPIdx].ThemeDensity[LDensity] do
          if Weight > BaseWeight then
          begin
            if LTheme = nil then
            begin
              LTheme := TJSONArray.Create;
              LItemObj.Add('density_preferences', LTheme);
            end;
            LTheme.Add(TJSONObject.Create(['density', PhraseDensityTokenName(LDensity),
              'steps', PhraseDensityBudget(LDensity), 'before', BaseWeight, 'weight', Weight]));
          end;
      LTheme := nil;
      for K := 0 to High(APlan.Phrases[LPIdx].Theme) do
        with APlan.Phrases[LPIdx].Theme[K] do
          if (Weight <> BaseWeight) or (SoundingSteps > 0) or
             ((K = APlan.Phrases[LPIdx].MotifSlot) and not APlan.Phrases[LPIdx].ThemeLine.SinglePassage and
              (APlan.Phrases[LPIdx].ThemeLine.Played <> [])) then
          begin
            if LTheme = nil then
            begin
              LTheme := TJSONArray.Create;
              LItemObj.Add('theme_preferences', LTheme);
            end;
            LTheme.Add(TJSONObject.Create(['slot', K, 'before', BaseWeight, 'weight', Weight,
              'example', Example, 'support_steps', SupportSteps]));
            if SoundingSteps > 0 then LTheme.Objects[LTheme.Count - 1].Add('sounding_steps', SoundingSteps);
          end;
      if APlan.Phrases[LPIdx].ThemeLine.Played <> [] then
        LItemObj.Add('theme_line', ThemeLineJson(APlan.Phrases[LPIdx].ThemeLine));
      if APlan.Phrases[LPIdx].Reply.Offered <> [] then
        LItemObj.Add('reply', ReplyJson(APlan.Phrases[LPIdx]));
      LItemObj.Add('register_arc', APlan.Phrases[LPIdx].RegisterToken);
      LItemObj.Add('harmonic_cadence', APlan.Phrases[LPIdx].CadenceToken);
      if APlan.Phrases[LPIdx].SectionToken <> '' then
        LItemObj.Add('section', APlan.Phrases[LPIdx].SectionToken);
      LItemObj.Add('is_hook_return', APlan.Phrases[LPIdx].IsHookReturn);
      if APlan.Phrases[LPIdx].VariationContourShift <> 0 then
        LItemObj.Add('variation_contour_shift', APlan.Phrases[LPIdx].VariationContourShift);
      if APlan.Phrases[LPIdx].VariationEndingDelta <> 0 then
        LItemObj.Add('variation_ending_delta', APlan.Phrases[LPIdx].VariationEndingDelta);
      if APlan.Phrases[LPIdx].VariationStep >= 0 then
        LItemObj.Add('variation_step', APlan.Phrases[LPIdx].VariationStep);
      LItemObj.Add('breath_pct', APlan.Phrases[LPIdx].BreathPct);
      LItemObj.Add('pinned', APlan.Phrases[LPIdx].Pinned);
      if APlan.Phrases[LPIdx].VocalActive or APlan.Phrases[LPIdx].VocalBreathBar then
      begin
        LItemObj.Add('vocal_active', APlan.Phrases[LPIdx].VocalActive);
        LItemObj.Add('vocal_breath', APlan.Phrases[LPIdx].VocalBreathBar);
        LItemObj.Add('vocal_motif_slot', APlan.Phrases[LPIdx].VocalMotifSlot);
        if APlan.Phrases[LPIdx].VocalSectionRole <> '' then
          LItemObj.Add('vocal_section_role', APlan.Phrases[LPIdx].VocalSectionRole);
      end;
      LPhrasesArr.Add(LItemObj);
    end;
  end;
begin
  Result := nil;
  LStream := nil;
  LStyleStream := nil;
  LOutput := nil;
  LDecisions := nil;
  LPerformedDecisions := nil;
  LReference := nil;
  LStored := nil;
  if AMaterial.Style <> nil then
  begin
    { the primary blend already chose its complete parent tail. Use
      that exact frame clock instead of deriving it again from the master mix. }
    LTailFrames := AMaterial.StyleOptions.TailFrames;
  end
  else
  begin
    LTailFrames := StudioSoundTailFrames(ASettings, StudioInstrumentalRate);
  end;
  if Length(AMaterial.Form) > 0 then
    LEstimate := StudioInstrumentalOutputEstimateFrames(StudioFormFramesAtTempo(AMaterial.Form,
      AMaterial.TempoMicroseconds, StudioInstrumentalRate),
      LTailFrames)
  else if ARequest.Find('duration_ms') <> nil then
    LEstimate := StudioInstrumentalOutputEstimate(ARequest.Int64s['duration_ms'], LTailFrames)
  else
  begin
    LClock := TIncrementalTempoClock.Create(480, StudioInstrumentalRate);
    try
      LEstimate := StudioInstrumentalOutputEstimateFrames(LClock.Advance(
        ASettings.Integers['cells'] * 240, AMaterial.TempoMicroseconds), LTailFrames);
    finally
      LClock.Free;
    end;
  end;
  LMeta := TJSONObject.Create;
  try
    LDirectory := StudioJobDirectory(ACatalogRoot, AJobId);
    LOptions := DefaultInstrumentalStreamOptions(LEstimate.Int64s['music_frames']);
    if AMaterial.Style <> nil then
      LOptions := AMaterial.StyleOptions;
    LOptions.MusicFrames := LEstimate.Int64s['music_frames'];
    LOptions.TailFrames := LEstimate.Int64s['tail_frames'];
    LOptions.TempoMicroseconds := AMaterial.TempoMicroseconds;
    LOptions.ContextBinding := AMaterial.ContextBinding;
    LOptions.EnableProductionGraph := AMaterial.EnableProductionGraph;
    LOptions.AcousticProfile := AMaterial.AcousticProfile;
    LOptions.LearnedProduction := CopyLearnedProductionCorpus(AMaterial.LearnedProduction);
    LOptions.LearnedMotifs := CopyLearnedMotifBank(AMaterial.LearnedMotifs);
    LOptions.ProductionPins := Copy(AMaterial.ProductionPins);
    LOptions.PhrasePins := Copy(AMaterial.PhrasePins);
    LOptions.OrchestrationConfig := CopyProductionOrchestrationConfig(AMaterial.OrchestrationConfig);
    LOptions.EvolutionSteps := AMaterial.EvolutionSteps;
    LOptions.PerformanceExpressionVersion := AMaterial.PerformanceExpressionVersion;
    LOptions.Directions := StudioCompositionDirections(ASettings, ARequest);
    { Load explicitly kept child-style discoveries (kept_relationships and
      kept_behavior_bundle) when generating from a saved style, unless the
      caller explicitly disabled relationship bridges. }
    if (not LOptions.Directions.DisableRelationshipBridge) and (AMaterial.SavedStyle <> nil) then
    begin
      if (Trim(LOptions.Directions.BehaviorBundleText) = '') and
         (AMaterial.SavedStyle.Find('kept_behavior_bundle') <> nil) and
         (AMaterial.SavedStyle.Find('kept_behavior_bundle').JSONType = jtString) then
      begin
        { Avoid double-voting on legacy child styles that saved both kept_relationships
          and an auto-generated duplicate kept_* bundle; load only explicit user bundles. }
        if (AMaterial.SavedStyle.Find('kept_relationships') = nil) or
           (Pos('PYTHIAN_BEHAVIOR_BUNDLE|v1|kept_', AMaterial.SavedStyle.Strings['kept_behavior_bundle']) <> 1) then
          LOptions.Directions.BehaviorBundleText := Trim(AMaterial.SavedStyle.Strings['kept_behavior_bundle']);
      end;
      if (AMaterial.SavedStyle.Find('kept_relationships') <> nil) and
         (AMaterial.SavedStyle.Find('kept_relationships').JSONType = jtArray) then
      begin
        for I := 0 to AMaterial.SavedStyle.Arrays['kept_relationships'].Count - 1 do
          if AMaterial.SavedStyle.Arrays['kept_relationships'][I].JSONType = jtObject then
          begin
            LKeptRelObj := AMaterial.SavedStyle.Arrays['kept_relationships'].Objects[I];
            LKeptDir := DefaultRelationshipDirective;
            if LowerCase(Trim(LKeptRelObj.Get('kind', 'answer_return'))) = 'rest_before_answer' then
              LKeptDir.Kind := rdkRestBeforeAnswer
            else
              LKeptDir.Kind := rdkAnswerReturn;
            if LKeptRelObj.Get('locked', False) then
              LKeptDir.Strength := wcsRequire
            else
              LKeptDir.Strength := wcsPrefer;
            LKeptDir.RelationId := Trim(LKeptRelObj.Get('relation_id', ''));
            LKeptDir.RoleName := LowerCase(Trim(LKeptRelObj.Get('role', 'lead')));
            LKeptDir.PhraseIndex := LKeptRelObj.Get('phrase_index', -1);
            LKeptDir.StartBar := LKeptRelObj.Get('start_bar', -1);
            LKeptDir.EndBar := LKeptRelObj.Get('end_bar', -1);
            LKeptDir.PreAnswerRestSteps := Max(1, Min(4, LKeptRelObj.Get('steps', 1)));
            LKeptDir.Weight := Max(1, Min(64, LKeptRelObj.Get('weight', 6)));
            LKeptDir.Origin := LowerCase(Trim(LKeptRelObj.Get('origin', 'kept_discovery')));
            if (LKeptDir.Origin <> 'kept_discovery') and (LKeptDir.Origin <> 'authored_guidance') then
              LKeptDir.Origin := 'kept_discovery';
            LKeptDir.LabelText := Trim(LKeptRelObj.Get('label', LKeptDir.Origin));
            SetLength(LOptions.Directions.RelationshipDirectives,
              Length(LOptions.Directions.RelationshipDirectives) + 1);
            LOptions.Directions.RelationshipDirectives[High(LOptions.Directions.RelationshipDirectives)] := LKeptDir;
          end;
      end;
    end;
    LOptions.Tonic := ASettings.Get('tonic', 0);
    LOptions.TonicBias := 0;
    if (ASettings.Find('controls') <> nil) and (ASettings.Find('controls').JSONType = jtObject) then
      LOptions.TonicBias := ASettings.Objects['controls'].Get('tonic_bias', 0);
    LExpression := nil;
    LPolicies := nil;
    LConfig := AMaterial.Config;
    if (AMaterial.Style = nil) and (ASettings.Find('controls') <> nil) then
    begin
      LControls := DecodeStudioMusicalControls(ASettings.Objects['controls']);
      LTonic := ASettings.Get('tonic', 0);
      LTonicBias := ASettings.Objects['controls'].Integers['tonic_bias'];
      LHasGraphControls := LTonicBias <> 0;
      LHasExpression := False;
      for I := 0 to High(LControls) do
      begin
        LHasGraphControls := LHasGraphControls or
          (LControls[I].MinimumPitch <> 0) or
          (LControls[I].MaximumPitch <> 127) or
          (LControls[I].ActivityBias <> 0);
        LHasExpression := LHasExpression or
          (LControls[I].Expression.VelocityPercent <> 100) or
          (LControls[I].Expression.GatePercent <> 100);
      end;
      if LHasExpression then
      begin
        SetLength(LExpression, Length(ARoles) + Length(ADrums));
        for I := 0 to High(LExpression) do
        begin
          LExpression[I] := DefaultMusicalExpression;
          if I < Length(LControls) then
            LExpression[I] := LControls[I].Expression;
        end;
      end;
      if LHasGraphControls then
      begin
        SetLength(LRoleNames, Length(ARoles));
        for I := 0 to High(ARoles) do
          LRoleNames[I] := ARoles[I].Name;
        LTotalCells := InstrumentalStreamTotalCells(LOptions.MusicFrames,
          StudioInstrumentalRate, LOptions.TicksPerQuarter, LOptions.StepTicks,
          LOptions.TempoMicroseconds);
        try
          LPolicies := CompileInstrumentalScopedControls(LConfig, LRoleNames,
            AMaterial.Context, 0, LTotalCells * LOptions.StepTicks,
            LOptions.TicksPerQuarter, LOptions.StepTicks,
            LTonic, LTonicBias, LControls, 'studio_controls', AProgress);
        except
          on E: EAudio do
            raise EAudio.Create('Musical controls rejected: ' + E.Message);
        end;
      end;
    end;
    if Length(AMaterial.Form) > 0 then
      LOptions.SegmentCells := MusicFormLookahead(AMaterial.Form, LOptions.SegmentCells);
    LEstimate.Integers['lookahead_cells'] := LOptions.SegmentCells;
    AdmitStudioInstrumentalOutputFrames(ACatalogRoot, LOptions.MusicFrames,
      LOptions.TailFrames);
    LOptions.Seed := ARequest.Arrays['seeds'].Int64s[0];
    LModels := AMaterial.Models;
    LModelsJson := TJSONArray.Create;
    LMeta.Add('models', LModelsJson);
    LModelText := '';
    for I := 0 to High(LModels) do
    begin
      LModelsJson.Add(LModels[I]);
      LModelText := LModelText + IntToStr(Length(LModels[I])) + ':' + LModels[I];
    end;
    LModelHash := StudioTextHash(LModelText);
    LMeta.Add('format', 'pythian.studio.instrumental.stream.v1');
    LMeta.Add('runtime_version', InstrumentalStreamVersion);
    LMeta.Add('drum_seed_clock', DrumFrameSeedClock);
    LMeta.Add('lead_pick_clock', LeadPickFrameClock);
    LMeta.Add('physical_arc_clock', PhysicalArcFrameClock);
    LMeta.Add('math_target', {$I %FPCTARGETCPU%} + '-' + {$I %FPCTARGETOS%} + '/FPC' + {$I %FPCVERSION%});
    LMeta.Add('material_origin', AMaterial.Origin);
    LMeta.Add('instrument_template', 'primary-synth-v1');
    LMeta.Add('model_sha256', LModelHash);
    LMeta.Add('settings', ASettings.Clone);
    if AMaterial.Material <> nil then
    begin
      LMeta.Add('musical_material', AMaterial.Material.Clone);
      LMeta.Add('recipe_sha256', AMaterial.RecipeHash);
      if (AMaterial.Material.Integers['part'] >= 0) and (AMaterial.Context <> nil) then
        LMeta.Add('context_role', ARoles[AMaterial.Material.Integers['part']].Name);
    end;
    if (ALearning <> nil) or (AMaterial.Style <> nil) then
    begin
      LMeta.Objects['settings'].Delete('tonic');
      LMeta.Objects['settings'].Delete('mode');
    end;
    LMeta.Add('seed', Int64(LOptions.Seed));
    LMeta.Add('tempo_microseconds', LOptions.TempoMicroseconds);
    LMeta.Add('ticks_per_quarter', LOptions.TicksPerQuarter);
    LMeta.Add('step_ticks', LOptions.StepTicks);
    if (AMaterial.Context = nil) and (AMaterial.Style = nil) then LMeta.Add('context_binding', 'none')
    else if AMaterial.ContextBinding = icbChordRhythm then LMeta.Add('context_binding', 'chord_rhythm')
    else if AMaterial.ContextBinding = icbAllRoles then LMeta.Add('context_binding', 'all_roles')
    else LMeta.Add('context_binding', 'driven_role');
    LMeta.Add('continuation_policy', 'require_structural_support_for_remaining_cells');
    LMeta.Add('lookahead_cells', LOptions.SegmentCells);
    LMeta.Add('articulation_lookahead_cells', LOptions.ArticulationLookaheadCells);
    LMeta.Add('voice_limit', LOptions.VoiceLimit);
    LMeta.Add('work_limit', LOptions.WorkLimit);
    LMeta.Add('max_backtracks', LOptions.MaxBacktracks);
    LMeta.Add('max_pass_backtracks', LOptions.MaxPassBacktracks);
    LMeta.Add('output', LEstimate.Clone);
    if Length(AMaterial.Form) > 0 then
      LMeta.Add('sections', StudioFormTimeline(AMaterial.Form,
        AMaterial.TempoMicroseconds, StudioInstrumentalRate));
    if ALearning <> nil then LMeta.Add('playlist_learning', ALearning.Clone);
    if AMaterial.SavedStyle <> nil then LMeta.Add('style_source', AMaterial.SavedStyle.Clone);
    if AMaterial.HasSound then
      LMeta.Add('applied_sound', TJSONObject.Create(['cutoff_hz', AMaterial.Sound.CutoffHz,
        'sustain_percent', AMaterial.Sound.SustainPercent, 'part', AMaterial.SoundPart,
        'origin', 'Experimental brightness/dynamics mapping']));
    if AMaterial.InstrumentSelection <> nil then
      LMeta.Add('instrument_selection', AMaterial.InstrumentSelection.Clone);
    if AMaterial.StyleBlendReceipt <> nil then
      LMeta.Add('style_blend', AMaterial.StyleBlendReceipt.Clone);
    LActiveStyleGraph := DefaultLearnedStyleGraph;
    LActiveStyleGraph.Profile := AMaterial.AcousticProfile;
    LActiveStyleGraph.ProductionCorpus := CopyLearnedProductionCorpus(AMaterial.LearnedProduction);
    LActiveStyleGraph.MotifBank := CopyLearnedMotifBank(AMaterial.LearnedMotifs);
    LActiveStyleGraph.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(AMaterial.OrchestrationConfig.Corpus);
    SetLength(LActiveStyleGraph.Archetypes, Length(AMaterial.Archetypes));
    for I := 0 to High(AMaterial.Archetypes) do
      LActiveStyleGraph.Archetypes[I] := CopyLearnedSongArchetype(AMaterial.Archetypes[I]);
    LActiveStyleGraph.SelectedArchetypeId := AMaterial.SelectedArchetypeId;
    LActiveStyleGraph.SelectedArchetypeTempoUs := AMaterial.SelectedArchetypeTempoUs;
    LActiveStyleGraph.VocalMode := AMaterial.VocalMode;
    LActiveStyleGraph.HasVocalTrack := AMaterial.HasVocalTrack;
    LActiveStyleGraph.VocalMonoFallback := AMaterial.VocalMonoFallback;
    LActiveStyleGraph.VocalPresence01 := AMaterial.VocalPresence01;
    LActiveStyleGraph.VocalMotifBank := CopyLearnedMotifBank(AMaterial.LearnedVocalMotifs);
    LActiveStyleGraph.Valid := LActiveStyleGraph.ProductionCorpus.Valid or
      LActiveStyleGraph.MotifBank.Valid or LActiveStyleGraph.OrchestrationCorpus.Valid or
      LActiveStyleGraph.Profile.Valid;
    LActiveStyleGraph.DonorLabel := LActiveStyleGraph.ProductionCorpus.OriginSummary;
    if LActiveStyleGraph.DonorLabel = '' then LActiveStyleGraph.DonorLabel := LActiveStyleGraph.MotifBank.OriginSummary;
    if (LActiveStyleGraph.DonorLabel = '') and (AMaterial.SavedStyle <> nil) then
      LActiveStyleGraph.DonorLabel := AMaterial.SavedStyle.Get('name', '');
    if LActiveStyleGraph.Valid then
      LMeta.Add('learned_style', EncodeLearnedStyleGraph(LActiveStyleGraph));
    LProviders := TJSONArray.Create;
    LMeta.Add('roles', LProviders);
    LModelNames := TJSONArray.Create;
    LMeta.Add('model_labels', LModelNames);
    LProviderNames := AMaterial.Labels;
    for I := 0 to High(LProviderNames) do
    begin
      LModelNames.Add(LProviderNames[I]);
    end;
    for I := 0 to High(ARoles) do
    begin
      LProviders.Add(TJSONObject.Create(['name', ARoles[I].Name,
        'instrument_id', ARoles[I].InstrumentId, 'output_bus', ARoles[I].OutputBus,
        'minimum_pitch', LConfig.Voices[I].MinPitch, 'maximum_pitch', LConfig.Voices[I].MaxPitch]));
      if Length(AMaterial.SoundRecipes) = 3 then
      begin
        LProviders.Objects[I].Add('instrument_recipe', EncodeStudioInstrumentRecipe(AMaterial.SoundRecipes[I]));
      end;
    end;
    LReplayConfig := TJSONObject.Create;
    LMeta.Add('musical_config', LReplayConfig);
    LReplayConfig.Add('steps_per_octave', LConfig.StepsPerOctave);
    LReplayConfig.Add('harmony_mode', Ord(LConfig.HarmonyMode));
    LPairs := TJSONArray.Create;
    LReplayConfig.Add('voice_pairs', LPairs);
    for I := 0 to High(LConfig.PairConstraints) do
      LPairs.Add(TJSONObject.Create(['lower', LConfig.PairConstraints[I].LowerVoice,
        'upper', LConfig.PairConstraints[I].UpperVoice, 'min_gap', LConfig.PairConstraints[I].MinGap,
        'max_gap', LConfig.PairConstraints[I].MaxGap, 'rest_policy', Ord(LConfig.PairConstraints[I].RestPolicy)]));
    LDrumRecipes := TJSONArray.Create;
    LMeta.Add('percussion', LDrumRecipes);
    for I := 0 to High(ADrums) do
    begin
      LRow := TJSONObject.Create(['name', ADrums[I].Name,
        'kind', Ord(ADrums[I].Settings.Kind), 'gain', ADrums[I].Settings.Gain,
        'pan', ADrums[I].Settings.Pan, 'gate_seconds', ADrums[I].Settings.GateSeconds,
        'release_seconds', ADrums[I].Settings.ReleaseSeconds, 'tone_hz', ADrums[I].Settings.ToneHz,
        'cutoff_hz', ADrums[I].Settings.CutoffHz, 'character', Ord(ADrums[I].Settings.Character),
        'output_bus', ADrums[I].OutputBus,
        'enabled', ADrums[I].Enabled, 'hit_weight', ADrums[I].HitWeight]);
      LDrumRecipes.Add(LRow);
      LRhythms := TJSONArray.Create;
      LRow.Add('allowed_hit_rhythms', LRhythms);
      for J := 0 to High(ADrums[I].AllowedHitRhythms) do LRhythms.Add(ADrums[I].AllowedHitRhythms[J]);
      LConstraints := TJSONArray.Create;
      LRow.Add('constraints', LConstraints);
      for J := 0 to High(ADrums[I].Constraints) do
      begin
        LTokens := TJSONArray.Create;
        LConstraints.Add(TJSONObject.Create(['position', ADrums[I].Constraints[J].Position,
          'allowed_tokens', LTokens]));
        for K := 0 to High(ADrums[I].Constraints[J].AllowedTokens) do
          LTokens.Add(ADrums[I].Constraints[J].AllowedTokens[K]);
      end;
    end;
    if LModelNames.Count <> Length(LModels) then
      raise EAudio.Create('Musical corpus model layout differs from stream replay metadata');
    LMixRecipe := StudioSoundMix(ASettings, StudioInstrumentalRate);
    LCleanParts := nil;
    if LOptions.OrchestrationConfig.Enabled and LOptions.OrchestrationConfig.DynamicMode then
      LCleanParts := StudioCleanCompanionParts(AMaterial.AcousticProfile, StudioInstrumentalRate);

    { Experimental Per-Instrument Class-Conditional Adaptive Timbre Alignment (A_k * X + beta_k):
      When explicitly enabled with alignment > 0%, solve the 12D waveform residual
      per active instrument class (using class-conditional OrchestrationCorpus
      timbres when present, falling back cleanly to global band timbres on legacy
      v10 styles). Prepend ceAdaptiveTimbre at index 0 (FIRST-CLASS PRIORITY before
      all other effects) on both primary & clean buses, and pass the per-voice table
      into TInstrumentalMusicStream for click-free 35 ms live bus morphing on every
      dynamic section voice switch! }
    LOptions.AdaptiveTimbreVoices := nil;
    LAdaptAlign01 := 0.0;
    LAdaptPct := Max(0, Min(100, AMaterial.AdaptiveTimbrePct));
    if AMaterial.AdaptiveTimbreEnabled and (LAdaptPct > 0) and
       ((AMaterial.AcousticProfile.Valid and AMaterial.AcousticProfile.HasBandTimbres) or
        AMaterial.OrchestrationConfig.Corpus.Valid) then
    begin
      LAdaptAlign01 := LAdaptPct / 100.0;
      LCatFps := BuiltInInstrumentFingerprints;
      LAnyCond := False;
      LAdaptReceipt := TJSONObject.Create;
      LAdaptReceipt.Add('enabled', True);
      LAdaptReceipt.Add('experimental', True);
      LAdaptReceipt.Add('alignment_pct', LAdaptPct);
      LAdaptReceipt.Add('priority', 'first_stage_pre_fx');
      LAdaptReceipt.Add('model', 'A_k*X + beta_k (per-instrument class-conditional formants/tilt + 2x odd/even harmonics + envelope-coupled fuzz/air noise)');
      LAdaptPartsArr := TJSONArray.Create;
      LAdaptVoicesArr := TJSONArray.Create;
      LAdaptReceipt.Add('parts', LAdaptPartsArr);
      LAdaptReceipt.Add('voice_transfers', LAdaptVoicesArr);

      for LRoleIdx := 0 to Min(2, High(ARoles)) do
      begin
        case LRoleIdx of
          0: LBandLabel := 'low';
          1: LBandLabel := 'mid';
        else
          LBandLabel := 'high';
        end;

        { 1. Solve default / primary role instrument (including custom SoundRecipes) }
        LFoundCat := False;
        LCatVec := DefaultTimbreVector;
        LAdaptInstId := ARoles[LRoleIdx].InstrumentId;
        for LFpIdx := 0 to High(LCatFps) do
          if LCatFps[LFpIdx].Id = LAdaptInstId then
          begin
            LCatVec := LCatFps[LFpIdx].Vector;
            LFoundCat := True;
            Break;
          end;
        if (not LFoundCat) and (LRoleIdx <= High(AMaterial.SoundRecipes)) and
           (Length(AMaterial.SoundRecipes[LRoleIdx].Zones) > 0) then
        begin
          LCatVec := MeasureInstrumentRecipeFingerprint(AMaterial.SoundRecipes[LRoleIdx]).Vector;
          if LCatVec.Valid then
          begin
            LFoundCat := True;
            if Trim(AMaterial.SoundRecipes[LRoleIdx].Id) <> '' then
              LAdaptInstId := Trim(AMaterial.SoundRecipes[LRoleIdx].Id);
          end;
        end;
        if (not LFoundCat) and (ASettings.Find('instruments') <> nil) and
           (ASettings.Find('instruments').JSONType = jtArray) and
           (LRoleIdx < ASettings.Arrays['instruments'].Count) then
        begin
          LFallbackInstId := ASettings.Arrays['instruments'].Strings[LRoleIdx];
          for LFpIdx := 0 to High(LCatFps) do
            if LCatFps[LFpIdx].Id = LFallbackInstId then
            begin
              LCatVec := LCatFps[LFpIdx].Vector;
              LAdaptInstId := LFallbackInstId;
              LFoundCat := True;
              Break;
            end;
        end;

        LSrcBandVec := ResolveOrchestrationVoiceTimbre(AMaterial.OrchestrationConfig.Corpus,
          LAdaptInstId, LRoleIdx, AMaterial.AcousticProfile, LIsCond);
        if LIsCond then LAnyCond := True;
        if LFoundCat and LSrcBandVec.Valid then
        begin
          LAdaptXfer := SolveAdaptiveTimbreTransfer(LSrcBandVec, LCatVec, LAdaptAlign01);
          if LAdaptXfer.Valid then
          begin
            PrependAdaptiveFx(LMixRecipe.Parts[LRoleIdx].Effects, LAdaptXfer, StudioInstrumentalRate, True);
            LAtEntry := Length(LOptions.AdaptiveTimbreVoices);
            SetLength(LOptions.AdaptiveTimbreVoices, LAtEntry + 1);
            LOptions.AdaptiveTimbreVoices[LAtEntry].RoleIndex := LRoleIdx;
            LOptions.AdaptiveTimbreVoices[LAtEntry].InstrumentId := LAdaptInstId;
            LOptions.AdaptiveTimbreVoices[LAtEntry].Transfer := LAdaptXfer;
            LOptions.AdaptiveTimbreVoices[LAtEntry].ConditionalSource := LIsCond;
            LAdaptPartObj := BuildAdaptJson(ARoles[LRoleIdx].Name, LAdaptInstId, LBandLabel, LAdaptXfer, LIsCond);
            LAdaptPartsArr.Add(LAdaptPartObj);
            LAdaptVoicesArr.Add(BuildAdaptJson(ARoles[LRoleIdx].Name, LAdaptInstId, LBandLabel, LAdaptXfer, LIsCond));
          end;
        end;

        { 2. Solve per-instrument class transfers for every dynamic corpus voice in this role,
             and initialize clean companion buses with the top clean-class voice's own transfer
             (never polluting clean guitars/winds with heavy primary amp/fuzz residuals!). }
        LHasCleanInit := False;
        LBestCleanW := -1.0;
        LCleanInitXfer := DefaultAdaptiveTimbreTransfer;
        if AMaterial.OrchestrationConfig.Corpus.Valid then
        begin
          for LVoiceIdx := 0 to High(AMaterial.OrchestrationConfig.Corpus.Voices) do
          begin
            case LRoleIdx of
              0: LVoiceRoleW := AMaterial.OrchestrationConfig.Corpus.BassWeights[LVoiceIdx];
              1: LVoiceRoleW := AMaterial.OrchestrationConfig.Corpus.HarmWeights[LVoiceIdx];
            else
              LVoiceRoleW := AMaterial.OrchestrationConfig.Corpus.LeadWeights[LVoiceIdx];
            end;
            if LVoiceRoleW <= 0.02 then Continue;
            LVoiceId := AMaterial.OrchestrationConfig.Corpus.Voices[LVoiceIdx].InstrumentId;
            if LVoiceId = '' then Continue;

            LFoundCat := False;
            LCatVec := DefaultTimbreVector;
            for LFpIdx := 0 to High(LCatFps) do
              if LCatFps[LFpIdx].Id = LVoiceId then
              begin
                LCatVec := LCatFps[LFpIdx].Vector;
                LFoundCat := True;
                Break;
              end;
            if not LFoundCat then Continue;

            LSrcBandVec := ResolveOrchestrationVoiceTimbre(AMaterial.OrchestrationConfig.Corpus,
              LVoiceId, LRoleIdx, AMaterial.AcousticProfile, LIsCond);
            if not LSrcBandVec.Valid then Continue;
            if LIsCond then LAnyCond := True;

            LAdaptXfer := SolveAdaptiveTimbreTransfer(LSrcBandVec, LCatVec, LAdaptAlign01);
            if not LAdaptXfer.Valid then Continue;

            LAlreadyAdded := False;
            for LAtEntry := 0 to High(LOptions.AdaptiveTimbreVoices) do
              if (LOptions.AdaptiveTimbreVoices[LAtEntry].RoleIndex = LRoleIdx) and
                 (LOptions.AdaptiveTimbreVoices[LAtEntry].InstrumentId = LVoiceId) then
              begin
                LAlreadyAdded := True;
                Break;
              end;
            if not LAlreadyAdded then
            begin
              LAtEntry := Length(LOptions.AdaptiveTimbreVoices);
              SetLength(LOptions.AdaptiveTimbreVoices, LAtEntry + 1);
              LOptions.AdaptiveTimbreVoices[LAtEntry].RoleIndex := LRoleIdx;
              LOptions.AdaptiveTimbreVoices[LAtEntry].InstrumentId := LVoiceId;
              LOptions.AdaptiveTimbreVoices[LAtEntry].Transfer := LAdaptXfer;
              LOptions.AdaptiveTimbreVoices[LAtEntry].ConditionalSource := LIsCond;
              LAdaptVoicesArr.Add(BuildAdaptJson(ARoles[LRoleIdx].Name, LVoiceId, LBandLabel, LAdaptXfer, LIsCond));
            end;

            if (LCatFps[LFpIdx].MixClass in [imcElectricClean, imcAcousticNatural, imcAmbientPad]) and
               (LVoiceRoleW > LBestCleanW) then
            begin
              LBestCleanW := LVoiceRoleW;
              LCleanInitXfer := LAdaptXfer;
              LHasCleanInit := True;
            end;
          end;
        end;

        { Install ceAdaptiveTimbre at index 0 of clean companion bus using its own clean
          transfer (or neutral unity pass-through ready to morph cleanly on voice switch) }
        if LRoleIdx <= High(LCleanParts) then
        begin
          if LHasCleanInit then
            PrependAdaptiveFx(LCleanParts[LRoleIdx].Effects, LCleanInitXfer, StudioInstrumentalRate, True)
          else
            PrependAdaptiveFx(LCleanParts[LRoleIdx].Effects, DefaultAdaptiveTimbreTransfer, StudioInstrumentalRate, True);
        end;
      end;

      if LAnyCond then LAdaptReceipt.Add('scope', 'per_instrument_class')
      else LAdaptReceipt.Add('scope', 'band_fallback');
      LMeta.Add('adaptive_timbre', LAdaptReceipt);
    end;

    if LOptions.OrchestrationConfig.Enabled and LOptions.OrchestrationConfig.DynamicMode then
    begin
      LOutput := TStudioInstrumentalOutput.Create(ACatalogRoot, AJobId,
        StudioInstrumentalRate, LEstimate.Int64s['frame_count'], ASettings.Arrays['levels'], LOptions.Seed,
        LMixRecipe, LCleanParts);
      LOptions.CleanBusOffset := LOutput.CleanBusOffset;
    end
    else
    begin
      LOutput := TStudioInstrumentalOutput.Create(ACatalogRoot, AJobId,
        StudioInstrumentalRate, LEstimate.Int64s['frame_count'], ASettings.Arrays['levels'], LOptions.Seed,
        LMixRecipe);
      LOptions.CleanBusOffset := 0;
    end;
    { Resolve human catalog instrument IDs (handling hashed operator-patch-v1 IDs
      cleanly!) and detect whether any active or major orchestration role maps to a
      physical string instrument. Pure electronic/synth tracks stay 100% on the
      zero-overhead progressive streaming path! }
    LHasPotentialPhysical := False;
    for I := 0 to 2 do
    begin
      LOptions.PhysicalRoleIds[I] := '';
      LCandInstIds[0] := '';
      LCandInstIds[1] := '';
      LCandInstIds[2] := '';
      LCandInstIds[3] := '';
      if I = 0 then LCandInstIds[0] := Trim(LOptions.OrchestrationConfig.DefaultBassId)
      else if I = 1 then LCandInstIds[0] := Trim(LOptions.OrchestrationConfig.DefaultHarmId)
      else LCandInstIds[0] := Trim(LOptions.OrchestrationConfig.DefaultLeadId);
      if (ASettings.Find('instruments') <> nil) and
         (ASettings.Find('instruments').JSONType = jtArray) and
         (I < ASettings.Arrays['instruments'].Count) then
        LCandInstIds[1] := Trim(ASettings.Arrays['instruments'].Strings[I]);
      if I <= High(AMaterial.SoundRecipes) then
        LCandInstIds[2] := Trim(String(AMaterial.SoundRecipes[I].Id));
      if I <= High(ARoles) then
        LCandInstIds[3] := Trim(ARoles[I].InstrumentId);
      { Prefer the first candidate that maps to a physical string model so hashed
        operator-patch-v1-* SoundRecipe IDs never shadow real catalog string IDs! }
      for LCandIdx := 0 to 3 do
        if (LCandInstIds[LCandIdx] <> '') and
           TryMapRecipeIdToPhysicalKind(LCandInstIds[LCandIdx], LPhysKind) then
        begin
          LOptions.PhysicalRoleIds[I] := LCandInstIds[LCandIdx];
          LHasPotentialPhysical := True;
          Break;
        end;
      if LOptions.PhysicalRoleIds[I] = '' then
        for LCandIdx := 0 to 3 do
          if LCandInstIds[LCandIdx] <> '' then
          begin
            LOptions.PhysicalRoleIds[I] := LCandInstIds[LCandIdx];
            Break;
          end;
    end;
    if (not LHasPotentialPhysical) and LOptions.OrchestrationConfig.Enabled and
       LOptions.OrchestrationConfig.Corpus.Valid then
      for I := 0 to High(LOptions.OrchestrationConfig.Corpus.Voices) do
        if ((I <= High(LOptions.OrchestrationConfig.Corpus.BassWeights)) and (LOptions.OrchestrationConfig.Corpus.BassWeights[I] >= 0.15)) or
           ((I <= High(LOptions.OrchestrationConfig.Corpus.HarmWeights)) and (LOptions.OrchestrationConfig.Corpus.HarmWeights[I] >= 0.15)) or
           ((I <= High(LOptions.OrchestrationConfig.Corpus.LeadWeights)) and (LOptions.OrchestrationConfig.Corpus.LeadWeights[I] >= 0.15)) then
          if TryMapRecipeIdToPhysicalKind(LOptions.OrchestrationConfig.Corpus.Voices[I].InstrumentId, LPhysKind) then
          begin
            LHasPotentialPhysical := True;
            Break;
          end;
    {$IFDEF CPU32}
    LMaxPhysFrames := Int64(StudioInstrumentalRate) * 90;
    {$ELSE}
    LMaxPhysFrames := StudioMasterOnlyThresholdFrames;
    {$ENDIF}
    LUsePhysicalStrings := AMaterial.PhysicalStringsEnabled and (not LOutput.MasterOnly) and
      LHasPotentialPhysical and (LEstimate.Int64s['frame_count'] <= LMaxPhysFrames);
    if LowerCase(Trim(AMaterial.PhysicalDrumsMode)) = 'off' then
      LUsePhysicalDrums := False
    else if LowerCase(Trim(AMaterial.PhysicalDrumsMode)) = 'on' then
      LUsePhysicalDrums := (not LOutput.MasterOnly) and (LEstimate.Int64s['frame_count'] <= LMaxPhysFrames)
    else
      LUsePhysicalDrums := AMaterial.PhysicalStringsEnabled and (not LOutput.MasterOnly) and
        (LEstimate.Int64s['frame_count'] <= LMaxPhysFrames);
    LUsePhysicalPath := LUsePhysicalStrings or LUsePhysicalDrums or
      ((AMaterial.HasVocalTrack or (AMaterial.VocalMode = vmSplit)) and
       (not LOutput.MasterOnly) and (LEstimate.Int64s['frame_count'] <= LMaxPhysFrames));
    LOptions.EnablePhysicalStrings := LUsePhysicalStrings;
    LOptions.EnablePhysicalDrums := LUsePhysicalDrums;
    LOptions.HasCustomDrumRig := AMaterial.HasCustomDrumRig;
    LOptions.PhysicalDrumRig := AMaterial.DrumRig;
    LOptions.PhysicalQuality := AMaterial.PhysicalQuality;
    LOptions.HarmonicClashGuard := AMaterial.HarmonicClashGuard;
    LOptions.DisableLearnedGroove := AMaterial.DisableLearnedGroove;
    LOptions.DisableLearnedEntries := AMaterial.DisableLearnedEntries;
    LOptions.MatchPhraseBacking := AMaterial.MatchPhraseBacking;
    LOptions.DisableLearnedMotifs := AMaterial.DisableLearnedMotifs;
    LOptions.DisableDynamicVoices := AMaterial.DisableDynamicVoices;
    LOptions.PinFlatTempoMap := AMaterial.PinFlatTempoMap;
    for I := 0 to 5 do
      LOptions.DisabledParts[I] := AMaterial.DisabledParts[I];
    LOptions.VocalMode := AMaterial.VocalMode;
    LOptions.HasVocalTrack := AMaterial.HasVocalTrack or (AMaterial.VocalMode = vmSplit);
    LOptions.VocalMonoFallback := AMaterial.VocalMonoFallback;
    LOptions.VocalPresence01 := AMaterial.VocalPresence01;
    LOptions.VocalGuideInstrument := AMaterial.VocalGuideInstrument;
    if LOptions.VocalGuideInstrument = '' then LOptions.VocalGuideInstrument := 'vocal-guide-ooh';
    if AMaterial.VocalLevelPct > 0 then LOptions.VocalLevelPct := AMaterial.VocalLevelPct
    else LOptions.VocalLevelPct := 78;
    LOptions.VocalMuted := AMaterial.VocalMuted;
    LOptions.LearnedVocalMotifs := CopyLearnedMotifBank(AMaterial.LearnedVocalMotifs);
    LDecisions := TStudioDecisionWriter.Create(ACatalogRoot, AJobId);
    if LOptions.EnableProductionGraph or LOptions.HarmonicClashGuard then
      LPerformedDecisions := TStudioDecisionWriter.Create(ACatalogRoot, AJobId, '.perf');
    ReportWork(AProgress, 'instrumental_plan_begin', wuItems, 0, 1);
    if AMaterial.Style <> nil then
    begin
      LStyleStream := AMaterial.Style.CreateInstrumentalStream(LOptions,
        LDecisions.Append, LOutput.Graph, AProgress);
      LStream := LStyleStream.Stream;
    end
    else
      LStream := TInstrumentalMusicStream.Create(LConfig, ARoles, ADrums,
        LOutput.Graph, LOptions, AMaterial.Context, LDecisions.Append,
        AMaterial.Form, AMaterial.DomainProvider, nil, nil, LExpression,
        LPolicies, AProgress);
    if LPerformedDecisions <> nil then
      LStream.SetPerformedDecisionSink(LPerformedDecisions.Append);
    LMeta.Add('voice_lookahead_cells', LStream.VoiceLookaheadCells);
    LMeta.Add('context_lookahead_cells', LStream.ContextLookaheadCells);
    LMeta.Add('total_cells', LStream.TotalCells);
    LGraph := TJSONArray.Create;
    LMeta.Add('graph', LGraph);
    if (AMaterial.Context <> nil) or (AMaterial.Style <> nil) then
      LGraph.Add(TJSONObject.Create(['name', 'musical-context', 'kind', 'sequence',
        'binding', LMeta.Strings['context_binding'],
        'transaction', 0,
        'maximum_width', LStream.ContextLookaheadCells, 'height', 1, 'depth', 1]));
    LGraph.Add(TJSONObject.Create(['name', 'Joint harmony, rhythm and pitched roles',
      'kind', 'joint_voices_graph_with_auxiliary_and_coverage',
      'providers', Length(LModels), 'model_labels', LModelNames.Clone,
      'transaction', 0,
      'maximum_width', LStream.VoiceLookaheadCells, 'height', 1, 'depth', 1]));
    LDrumWidth := LStream.VoiceLookaheadCells;
    for I := 0 to High(ADrums) do
      LGraph.Add(TJSONObject.Create(['name', ADrums[I].Name, 'kind', 'rhythm_conditioned_sequence',
        'transaction', 0,
        'maximum_width', LDrumWidth, 'height', 1, 'depth', 1]));
    if AMaterial.AcousticProfile.Valid then
      LMeta.Add('acoustic_profile', EncodeStudioAcousticProfile(AMaterial.AcousticProfile, True));
    LProdJson := nil;
    LBarsArr := nil;
    LPhraseJson := nil;
    LPhrasesArr := nil;
    LAllBarStarts := nil;
    LBaseBpm := Round(60000000.0 / Max(1, LOptions.TempoMicroseconds));
    LMinBpm := LBaseBpm;
    LMaxBpm := LBaseBpm;
    LHasTempoVar := False;
    LFramesPerBar := (Int64(LOptions.TempoMicroseconds) * Int64(StudioInstrumentalRate) * 4) div 1000000;
    if LFramesPerBar < 1024 then LFramesPerBar := StudioInstrumentalRate * 2;
    LProdPlan := LStream.CopyProductionPlan;
    if LProdPlan.Enabled then
    begin
      BuildGlobalBarStartFrames(LStream, LAllBarStarts);
      LMinBpm := Max(40, Min(240, Round(LBaseBpm * LProdPlan.MinTempoScale)));
      LMaxBpm := Max(40, Min(240, Round(LBaseBpm * LProdPlan.MaxTempoScale)));
      if LMaxBpm < LMinBpm then LMaxBpm := LMinBpm;
      LHasTempoVar := LProdPlan.HasTempoVariation;
      if LProdPlan.OrchestrationEnabled then
        LGraph.Add(TJSONObject.Create([
          'name', 'Linked 11-pass production, groove, voicing & orchestration graph (Graph 2)',
          'kind', 'multi_pass_bar_wfc_linked',
          'passes', TJSONArray.Create(['macro_arc', 'texture', 'tempo_feel', 'fx_space',
            'drum_phrase', 'groove_pattern', 'voicing_role',
            'orch_bass', 'orch_harmony', 'orch_lead', 'orch_perc']),
          'transaction', 1,
          'maximum_width', LProdPlan.BarCount, 'height', 1, 'depth', 1]))
      else
        LGraph.Add(TJSONObject.Create([
          'name', 'Linked 7-pass production, groove & voicing graph (Graph 2)',
          'kind', 'multi_pass_bar_wfc_linked',
          'passes', TJSONArray.Create(['macro_arc', 'texture', 'tempo_feel', 'fx_space',
            'drum_phrase', 'groove_pattern', 'voicing_role']),
          'transaction', 1,
          'maximum_width', LProdPlan.BarCount, 'height', 1, 'depth', 1]));
      LProdJson := TJSONObject.Create;
      if LProdPlan.OrchestrationEnabled then
        LProdJson.Add('format', 'pythian.wfc.production.v5')
      else
        LProdJson.Add('format', 'pythian.wfc.production.v4');
      LProdJson.Add('enabled', LProdPlan.Enabled);
      LProdJson.Add('solved', LProdPlan.Solved);
      LProdJson.Add('pass_count', LProdPlan.PassCount);
      LProdJson.Add('shape', LProdPlan.GraphShape);
      if LProdPlan.OrchestrationEnabled then
        LProdJson.Add('passes', TJSONArray.Create(['macro_arc', 'texture', 'tempo_feel', 'fx_space',
          'drum_phrase', 'groove_pattern', 'voicing_role',
          'orch_bass', 'orch_harmony', 'orch_lead', 'orch_perc']))
      else
        LProdJson.Add('passes', TJSONArray.Create(['macro_arc', 'texture', 'tempo_feel', 'fx_space',
          'drum_phrase', 'groove_pattern', 'voicing_role']));
      LProdJson.Add('bar_count', LProdPlan.BarCount);
      LProdJson.Add('total_bars', LStream.TotalBars);
      if LStream.EntryPlan.Solved then
        with LStream.EntryPlan do
          LProdJson.Add('entry_plan', TJSONObject.Create(['pass', 'entry',
            'experimental', True, 'bass', FirstBar[erBass], 'lead', FirstBar[erLead],
            'kit', FirstBar[erKit], 'opening_level', OpeningLevel]));
      LProdJson.Add('chapter_count', 1);
      LProdJson.Add('seed', Int64(LProdPlan.Seed));
      if AMaterial.SelectedArchetypeId <> '' then
      begin
        LProdJson.Add('archetype_id', AMaterial.SelectedArchetypeId);
        LProdJson.Add('archetype_label', AMaterial.SelectedArchetypeLabel);
        LProdJson.Add('archetype_count', Length(AMaterial.Archetypes));
        LGraph.Add(TJSONObject.Create([
          'name', 'Layer 0: Song Archetype selector (' + AMaterial.SelectedArchetypeId + ')',
          'kind', 'song_archetype_wfc_root',
          'passes', TJSONArray.Create(['song_archetype']),
          'transaction', 0,
          'maximum_width', 1, 'height', 1, 'depth', 1]));
      end;
      LProdJson.Add('section_summary', LProdPlan.SectionSummary);
      LGraph.Add(TJSONObject.Create([
        'name', 'Layer 1: Macro Section / Form graph (4-bar blocks)',
        'kind', 'macro_section_form_wfc',
        'passes', TJSONArray.Create(['macro_section']),
        'transaction', 1,
        'maximum_width', Max(1, (LProdPlan.BarCount + 3) div 4), 'height', 1, 'depth', 1]));
      LProdJson.Add('arc_summary', LProdPlan.ArcSummary);
      LProdJson.Add('texture_summary', LProdPlan.TextureSummary);
      LProdJson.Add('feel_summary', LProdPlan.FeelSummary);
      LProdJson.Add('fx_summary', LProdPlan.FxSummary);
      LProdJson.Add('drum_phrase_summary', LProdPlan.DrumPhraseSummary);
      LProdJson.Add('groove_pattern_summary', LProdPlan.GroovePatternSummary);
      LGrooveOptions := TJSONArray.Create(['gp_auto', 'gp_sparse']);
      LProdJson.Add('groove_options', LGrooveOptions);
      for I := 0 to LProdPlan.CorePatternCount - 1 do
        LGrooveOptions.Add(ProductionGroovePatternToken(TProductionGroovePatternKind(Ord(pgkCore0) + I)));
      for I := 0 to LProdPlan.FillPatternCount - 1 do
        LGrooveOptions.Add(ProductionGroovePatternToken(TProductionGroovePatternKind(Ord(pgkFill0) + I)));
      LProdJson.Add('voicing_summary', LProdPlan.VoicingSummary);
      LProdJson.Add('orchestration_enabled', LProdPlan.OrchestrationEnabled);
      LProdJson.Add('orchestration_dynamic', LOptions.OrchestrationConfig.DynamicMode);
      LProdJson.Add('orchestration_summary', LProdPlan.OrchestrationSummary);
      LProdJson.Add('orchestration_voices_summary', LProdPlan.OrchestrationVoicesSummary);
      LProdJson.Add('base_bpm', LBaseBpm);
      LProdJson.Add('min_bpm', LMinBpm);
      LProdJson.Add('max_bpm', LMaxBpm);
      LProdJson.Add('has_tempo_variation', LHasTempoVar);
      LProdJson.Add('learned_from_corpus', LProdPlan.LearnedFromCorpus);
      LProdJson.Add('learned_bar_count', LProdPlan.LearnedBarCount);
      LProdJson.Add('used_groove_transitions', LProdPlan.UsedGrooveTransitions);
      LProdJson.Add('groove_trans_relaxed', LProdPlan.GrooveTransRelaxed);
      LProdJson.Add('donor_summary', LProdPlan.DonorSummary);
      LProdJson.Add('learned_summary', LProdPlan.LearnedSummary);
      LProdJson.Add('form_origin', LProdPlan.FormOrigin);
      LProdJson.Add('form_tendencies_summary', LProdPlan.FormTendenciesSummary);
      LBarsArr := TJSONArray.Create;
      AppendProductionChapterBars(LProdPlan, LStream.ChapterStartBar);
      LProdJson.Add('bars', LBarsArr);
      LMeta.Add('production_graph', LProdJson);
      if LProdPlan.OrchestrationEnabled then
        LMeta.Add('orchestration_summary', EncodeOrchestrationSummary(LOptions.OrchestrationConfig, LProdPlan));

      { Activate macro-arc dynamic filter sweeps, kick sidechain ducking, and Pass 3
        per-stem parallel dynamic FX sends locked sample-accurately to bar downbeats. }
      LOutput.ConfigureDynamicMix(LProdPlan, AMaterial.AcousticProfile, LFramesPerBar,
        LStream.CopyBarStartFrames, LOptions.TempoMicroseconds);
    end;
    LPhrasePlan := LStream.CopyPhrasePlan;
    if LPhrasePlan.Enabled then
    begin
      LGraph.Add(TJSONObject.Create([
        'name', 'Linked melodic motif, register & cadence form (Graph 3)',
        'kind', 'multi_pass_phrase_wfc_linked',
        'passes', TJSONArray.Create(['bar_context', 'phrase_role', 'contour_density', 'motif_slot', 'register_arc', 'harmonic_cadence']),
        'transaction', 2,
        'maximum_width', LPhrasePlan.PhraseCount, 'height', 1, 'depth', 1]));
      LPhraseJson := TJSONObject.Create;
      LPhraseJson.Add('format', 'pythian.wfc.phrase.v3');
      case LOptions.Directions.Replies of
        rmThrough: LPhraseJson.Add('replies', 'through');
        rmSingle: LPhraseJson.Add('replies', 'single');
        rmExplore: LPhraseJson.Add('replies', 'auto');
      end;
      LPhraseJson.Add('enabled', LPhrasePlan.Enabled);
      LPhraseJson.Add('solved', LPhrasePlan.Solved);
      LPhraseJson.Add('fallback', LPhrasePlan.Fallback);
      if LStream.Opening.Enabled then
        LPhraseJson.Add('opening', OpeningJson(LStream.Opening));
      LPhraseJson.Add('pass_count', 6);
      LPhraseJson.Add('linked_to_production', True);
      LPhraseJson.Add('shape', LPhrasePlan.GraphShape);
      LPhraseJson.Add('passes', TJSONArray.Create(['bar_context', 'phrase_role', 'contour_density', 'motif_slot', 'register_arc', 'harmonic_cadence']));
      LPhraseJson.Add('phrase_count', LPhrasePlan.PhraseCount);
      LPhraseJson.Add('bar_count', LStream.TotalBars);
      LPhraseJson.Add('seed', Int64(LPhrasePlan.Seed));
      LPhraseJson.Add('role_summary', LPhrasePlan.RoleSummary);
      LPhraseJson.Add('density_summary', LPhrasePlan.DensitySummary);
      LPhraseJson.Add('learned_from_corpus', LPhrasePlan.LearnedFromCorpus);
      LPhraseJson.Add('mined_motif_count', LPhrasePlan.MinedMotifCount);
      LPhraseJson.Add('primary_hook_slot', LPhrasePlan.PrimaryHookSlot);
      LPhraseJson.Add('contrast_hook_slot', LPhrasePlan.ContrastHookSlot);
      LPhraseJson.Add('primary_hook_origin', LPhrasePlan.PrimaryHookOrigin);
      if LPhrasePlan.PrimaryHookContourShift <> 0 then
        LPhraseJson.Add('primary_hook_contour_shift', LPhrasePlan.PrimaryHookContourShift);
      if LPhrasePlan.PrimaryHookEndingDelta <> 0 then
        LPhraseJson.Add('primary_hook_ending_delta', LPhrasePlan.PrimaryHookEndingDelta);
      if LPhrasePlan.PrimaryHookVarStep >= 0 then
        LPhraseJson.Add('primary_hook_var_step', LPhrasePlan.PrimaryHookVarStep);
      LPhraseJson.Add('donor_summary', LPhrasePlan.DonorSummary);
      LPhraseJson.Add('learned_summary', LPhrasePlan.LearnedSummary);
      LPhraseJson.Add('unison_riff_ratio', LOptions.LearnedMotifs.UnisonRiffRatio01);
      LPhraseJson.Add('sub_beat_run_ratio', Round(LOptions.LearnedMotifs.SubBeatRunRatio * 1000.0) / 1000.0);
      LPhraseJson.Add('off_beat_entry_ratio', Round(LOptions.LearnedMotifs.OffBeatEntryRatio * 1000.0) / 1000.0);
      LPhraseJson.Add('dynamic_contour_span', Round(LOptions.LearnedMotifs.DynamicContourSpan * 1000.0) / 1000.0);
      LMotifPrevArr := TJSONArray.Create;
      for I := 0 to High(LOptions.LearnedMotifs.Motifs) do
        LMotifPrevArr.Add(SummarizeMotifItem(LOptions.LearnedMotifs.Motifs[I]));
      LPhraseJson.Add('motifs_preview', LMotifPrevArr);
      LPhrasesArr := TJSONArray.Create;
      AppendPhraseChapterItems(LPhrasePlan, LStream.ChapterStartBar);
      LPhraseJson.Add('phrases', LPhrasesArr);
      LMeta.Add('phrase_graph', LPhraseJson);
    end;
    WriteStudioJSONNew(LDirectory + PathDelim + 'instrumental-stream.json', LMeta);
    ReportWork(AProgress, 'instrumental_render', wuFrames, 0, LStream.FrameCount);
    LLastChapter := LStream.CurrentChapterIndex;
    LLastFlushFrame := 0;
    LHeaderBytes := Length(WavePcm16Header(StudioInstrumentalRate, 2, LEstimate.Int64s['frame_count']));
    LStagePath := LOutput.MasterStagePath;
    LPhysAnyRendered := False;
    LVocalStemBuf := nil;
    LPhysDrumResult := Default(TPhysicalDrumRenderResult);
    for LPhysRoleIdx := 0 to 2 do
      LPhysResults[LPhysRoleIdx] := Default(TPhysicalRoleRenderResult);

    if not LUsePhysicalPath then
    begin
      while LStream.ReadOutputs(2048, LOutput.StemBusIndices, LMaster, LStems, AProgress) do
      begin
        if Assigned(ACheck) then ACheck;
        LOutput.RecordArcTarget(LStream.Position - Length(LMaster) div 2, LStream.ArcGainTarget);
        if LStream.CurrentChapterIndex <> LLastChapter then
        begin
          LLastChapter := LStream.CurrentChapterIndex;
          LHotPlan := LStream.CopyProductionPlan;
          AppendProductionChapterBars(LHotPlan, LStream.ChapterStartBar);
          LHotPhrasePlan := LStream.CopyPhrasePlan;
          AppendPhraseChapterItems(LHotPhrasePlan, LStream.ChapterStartBar);
          LOutput.UpdateDynamicMixPlan(LHotPlan, LStream.ChapterStartBar,
            LStream.CopyBarStartFrames, LOptions.TempoMicroseconds);
        end;
        LOutput.Append(LMaster, LStems);
        { Periodically flush master WAV & write streaming checkpoint (~every 2s of audio)
          so long/marathon tracks (1 min -> 2 hours) can start streaming immediately while
          WFC chapters hot-load ahead of the playhead! }
        if (LStagePath <> '') and
          ((LOutput.MasterFramesWritten - LLastFlushFrame >= Int64(StudioInstrumentalRate) * 2) or
           (LOutput.MasterFramesWritten >= LStream.FrameCount)) then
        begin
          LLastFlushFrame := LOutput.MasterFramesWritten;
          LOutput.FlushMaster;
          LHotPlan := LStream.CopyProductionPlan;
          LLastArc := '';
          LLastTex := '';
          if Length(LHotPlan.Bars) > 0 then
          begin
            LLastArc := LHotPlan.Bars[High(LHotPlan.Bars)].ArcToken;
            LLastTex := LHotPlan.Bars[High(LHotPlan.Bars)].TextureToken;
          end;
          LCheckpoint := TJSONObject.Create;
          try
            LCheckpoint.Add('format', 'pythian.studio.stream.checkpoint.v1');
            LCheckpoint.Add('streaming_ready', True);
            LCheckpoint.Add('progressive_path', LStagePath);
            LCheckpoint.Add('header_bytes', LHeaderBytes);
            LCheckpoint.Add('sample_rate', StudioInstrumentalRate);
            LCheckpoint.Add('channels', 2);
            LCheckpoint.Add('rendered_frames', LOutput.MasterFramesWritten);
            LCheckpoint.Add('total_frames', LStream.FrameCount);
            LCheckpoint.Add('chapter_index', LStream.CurrentChapterIndex);
            LCheckpoint.Add('chapter_start_bar', LStream.ChapterStartBar);
            LCheckpoint.Add('total_bars', LStream.TotalBars);
            LCheckpoint.Add('master_only', LOutput.MasterOnly);
            LCheckpoint.Add('last_arc', LLastArc);
            LCheckpoint.Add('last_texture', LLastTex);
            if AMaterial.SavedStyle <> nil then
              LCheckpoint.Add('style_sha256', AMaterial.SavedStyle.Get('sha256', ''));
            ReplaceStudioJSON(LDirectory + PathDelim + 'stream-checkpoint.json', LCheckpoint);
          except
          end;
          LCheckpoint.Free;
        end;
        ReportWork(AProgress, 'instrumental_render', wuFrames, LStream.Position, LStream.FrameCount);
      end;
    end
    else
    begin
      { Two-stage physical string path:
        Stage 1 (fast): Run WFC + percussion + electronic synths, capturing the full-track
          note ledger for every physical string role (Bass/Harmony/Lead) & arc gain curve.
        Stage 2 (multi-core): Render all active physical string rigs concurrently on up to
          3 native cores with full-song biomechanical lookahead, blend into stems + master,
          and feed through TStudioInstrumentalOutput.Append (FX sends + sidechain + limiter). }
      LPhysCapFrames := Max(Int64(4096), LStream.FrameCount + 4096);
      SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
      for LStemIdx := 0 to 5 do
        SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
      LPbufArc := nil;
      LPbufBlockStart := nil;
      LPbufBlockLen := nil;
      LChapBlock := nil;
      LChapPlan := nil;
      LChapStartBar := nil;
      LChapBarStarts := nil;
      LChapCount := 0;
      LRecFrames := 0;
      LRecBlocks := 0;

      while LStream.ReadOutputs(2048, LOutput.StemBusIndices, LMaster, LStems, AProgress) do
      begin
        if Assigned(ACheck) then ACheck;
        LOutput.RecordArcTarget(LStream.Position - Length(LMaster) div 2, LStream.ArcGainTarget);
        if LStream.CurrentChapterIndex <> LLastChapter then
        begin
          LLastChapter := LStream.CurrentChapterIndex;
          LHotPlan := LStream.CopyProductionPlan;
          AppendProductionChapterBars(LHotPlan, LStream.ChapterStartBar);
          LHotPhrasePlan := LStream.CopyPhrasePlan;
          AppendPhraseChapterItems(LHotPhrasePlan, LStream.ChapterStartBar);
          Inc(LChapCount);
          SetLength(LChapBlock, LChapCount);
          SetLength(LChapPlan, LChapCount);
          SetLength(LChapStartBar, LChapCount);
          SetLength(LChapBarStarts, LChapCount);
          LChapBlock[LChapCount - 1] := LRecBlocks;
          LChapPlan[LChapCount - 1] := LHotPlan;
          LChapStartBar[LChapCount - 1] := LStream.ChapterStartBar;
          LChapBarStarts[LChapCount - 1] := LStream.CopyBarStartFrames;
        end;
        LBlockLen := Length(LMaster) div 2;
        if LRecFrames + LBlockLen > LPhysCapFrames then
        begin
          LPhysCapFrames := Max(LPhysCapFrames * 2, LRecFrames + LBlockLen + 4096);
          SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
          for LStemIdx := 0 to 5 do
            SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
        end;
        if LRecBlocks >= Length(LPbufArc) then
        begin
          SetLength(LPbufArc, Max(256, Length(LPbufArc) * 2));
          SetLength(LPbufBlockStart, Length(LPbufArc));
          SetLength(LPbufBlockLen, Length(LPbufArc));
        end;
        LPbufArc[LRecBlocks] := ToFloat32(LStream.CurrentArcGain);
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

      if LStream.State <> issCompleted then
        raise EAudio.Create('Instrumental stream ended before the requested clock');

      if (LStream.HasPhysicalStringRoles or LStream.HasPhysicalDrums or LStream.HasVocalTrack) and (LRecFrames > 0) then
      begin
        if (not LMixRecipe.BypassEffects) and (Length(LMixRecipe.MasterEffects) > 0) then
          LPhysDeltaScale := 0.90
        else if LMixRecipe.StemGain > 1E-6 then
          LPhysDeltaScale := LMixRecipe.MasterGain / LMixRecipe.StemGain
        else
          LPhysDeltaScale := 1.0;

        for LPhysRoleIdx := 0 to 5 do
        begin
          LUserLevels[LPhysRoleIdx] := 1.0;
          if (ASettings.Find('levels') <> nil) and (ASettings.Find('levels').JSONType = jtArray) and
             (LPhysRoleIdx < ASettings.Arrays['levels'].Count) then
            LUserLevels[LPhysRoleIdx] := Max(0.0, Min(2.0, ASettings.Arrays['levels'].Floats[LPhysRoleIdx] / 100.0));
        end;

        LFrameArc := LOutput.BuildPhysicalArcCurve(LRecFrames);
        LDrumWork := nil;
        if LStream.HasPhysicalStringRoles then
        begin
          LPhysLedgers := LStream.CopyPhysicalRoleLedgers;
          { When the string workers already occupy the available processors,
            release their stems before allocating the kit. }
          if LStream.HasPhysicalDrums and CanOverlapDrums then
            LDrumWork := RenderDrums;
          LPhysLedgers[2].PickClock.ByFrame := True;
          for LPhysRoleIdx := 0 to 2 do
            LPhysLedgers[LPhysRoleIdx].AdaptiveAlignment01 := LAdaptAlign01;
          RenderPhysicalRoleStemsParallel(LPhysLedgers, StudioInstrumentalRate,
            LRecFrames, LOptions.PhysicalQuality, AMaterial.AcousticProfile,
            LOptions.Tonic, LOptions.Seed, LPhysResults,
            TPhysicalRenderCheck(ACheck), AProgress,
            AMaterial.PerformanceExpressionVersion, LDrumWork);

          for LPhysRoleIdx := 0 to 2 do
          begin
            if LPhysResults[LPhysRoleIdx].Active and (Length(LPhysResults[LPhysRoleIdx].Samples) >= SizeInt(LRecFrames) * 2) then
            begin
              LPhysAnyRendered := True;
              AccumulateStemFrames(LPhysResults[LPhysRoleIdx].Samples,
                LPbufStems[LPhysRoleIdx], LPbufMaster, LFrameArc, LRecFrames,
                LUserLevels[LPhysRoleIdx], LPhysDeltaScale);
              LPhysResults[LPhysRoleIdx].Samples := nil;
            end;
          end;
        end;

        if LStream.HasPhysicalDrums then
        begin
          { Always accumulate in role order, independent of completion order. }
          if not Assigned(LDrumWork) then RenderDrums;
          if LPhysDrumResult.Active then
          begin
            LPhysAnyRendered := True;
            for LDrumStemIdx := 0 to 2 do
            begin
              if AMaterial.DisabledParts[3 + LDrumStemIdx] then Continue;
              if Length(LPhysDrumResult.Stems[LDrumStemIdx]) >= SizeInt(LRecFrames) * 2 then
              begin
                AccumulateStemFrames(LPhysDrumResult.Stems[LDrumStemIdx],
                  LPbufStems[3 + LDrumStemIdx], LPbufMaster, LFrameArc, LRecFrames,
                  1.0, LPhysDeltaScale);
                LPhysDrumResult.Stems[LDrumStemIdx] := nil;
              end;
            end;
          end;
        end;
        if LStream.HasVocalTrack and (LRecFrames > 0) then
        begin
          LVocalEvents := LStream.CopyVocalScoreEvents;
          LVocalStemBuf := RenderVocalGuideStem(LVocalEvents, LOptions.VocalGuideInstrument,
            StudioInstrumentalRate, LRecFrames, LOptions.Seed xor $70CA1);
          if (not LOptions.VocalMuted) and (Length(LVocalStemBuf) >= SizeInt(LRecFrames) * 2) then
          begin
            LVocalGain := Max(0.0, Min(1.5, LOptions.VocalLevelPct / 100.0));
            MixVocalStemWithPresenceDucking(LPbufMaster, LPbufStems[1], LPbufStems[2],
              LVocalStemBuf, LVocalGain, 2.2, 16.0, LPhysDeltaScale, StudioInstrumentalRate);
          end;
        end;
      end;

      { Replay blended blocks through TStudioInstrumentalOutput.Append (sidechain,
        Graph 2 spatial FX send rack, stereo stem writers & 4x lookahead true-peak limiter) }
      LStems := nil;
      SetLength(LStems, 6);
      LSnapCursor := 0;
      for LBlockIdx := 0 to LRecBlocks - 1 do
      begin
        if Assigned(ACheck) then ACheck;
        while (LSnapCursor < LChapCount) and (LChapBlock[LSnapCursor] = LBlockIdx) do
        begin
          LOutput.UpdateDynamicMixPlan(LChapPlan[LSnapCursor], LChapStartBar[LSnapCursor],
            LChapBarStarts[LSnapCursor], LOptions.TempoMicroseconds);
          Inc(LSnapCursor);
        end;
        LBlockStart := LPbufBlockStart[LBlockIdx];
        LBlockLen := LPbufBlockLen[LBlockIdx];
        if LBlockLen <= 0 then Continue;
        SetLength(LMaster, Integer(LBlockLen) * 2);
        for LStemIdx := 0 to 5 do
          SetLength(LStems[LStemIdx], Integer(LBlockLen) * 2);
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
      LPbufArc := nil;
      LPbufBlockStart := nil;
      LPbufBlockLen := nil;
      LChapBlock := nil;
      LChapPlan := nil;
      LChapStartBar := nil;
      LChapBarStarts := nil;
    end;
    if LStream.State <> issCompleted then raise EAudio.Create('Instrumental stream ended before the requested clock');
    { Finalize stitched multi-chapter production_graph and phrase_graph so long-form
      600s+ tracks retain all chapters' bar/phrase metadata and true musical bar counts! }
    if (LProdJson <> nil) and (LBarsArr <> nil) then
    begin
      if LStream.CurrentChapterIndex <> LLastChapter then
      begin
        LLastChapter := LStream.CurrentChapterIndex;
        LHotPlan := LStream.CopyProductionPlan;
        AppendProductionChapterBars(LHotPlan, LStream.ChapterStartBar);
        LHotPhrasePlan := LStream.CopyPhrasePlan;
        AppendPhraseChapterItems(LHotPhrasePlan, LStream.ChapterStartBar);
      end;
      if LBarsArr.Count > 0 then
        LBarsArr.Objects[LBarsArr.Count - 1].Int64s['end_frame'] := LOptions.MusicFrames;
      LProdJson.Integers['bar_count'] := LBarsArr.Count;
      LProdJson.Int64s['total_bars'] := LStream.TotalBars;
      LProdJson.Integers['chapter_count'] := LLastChapter + 1;
      LProdJson.Integers['min_bpm'] := LMinBpm;
      LProdJson.Integers['max_bpm'] := LMaxBpm;
      LProdJson.Booleans['has_tempo_variation'] := LHasTempoVar;
    end;
    if (LPhraseJson <> nil) and (LPhrasesArr <> nil) then
    begin
      LPhraseJson.Integers['phrase_count'] := LPhrasesArr.Count;
      LPhraseJson.Int64s['bar_count'] := LStream.TotalBars;
    end;
    if (LBarsArr <> nil) and (LBarsArr.Count > 0) then
      LMeta.Add('composition_sections',
        EncodeCompositionSectionsFromStitched(LBarsArr, LPhrasesArr,
          LOptions.MusicFrames, StudioInstrumentalRate));
    if (LPhrasesArr <> nil) and (LPhrasesArr.Count > 0) then
      LMeta.Add('hook_return_constraints',
        BuildHookReturnConstraintsJSON(LPhrasesArr, LPhrasePlan.PrimaryHookSlot,
          IfThen(LOptions.Directions.ReturnBar > 0, LOptions.Directions.ReturnBar - 1, -1)));
    { Always persist effective physical engine state (including off/inactive)
      so pair comparators and followups never guess omitted defaults. }
    LPhysMeta := EncodeStudioPhysicalPerformance(LMeta.Arrays['roles'], LPhysResults,
      LPhysDrumResult, AMaterial.PhysicalStringsEnabled, LPhysAnyRendered,
      LUsePhysicalDrums, LOptions.PhysicalQuality, StudioInstrumentalRate);
    LMeta.Add('physical_modeling', LPhysMeta);
    ReportWork(AProgress, 'instrumental_save', wuItems, 0, 1);
    LStored := LOutput.Finish(AProgress);
    LOutput.SaveProductionPlayback(LMeta);
    if LStream.HasVocalTrack or (AMaterial.VocalMode <> vmInclude) then
    begin
      LVocalEvents := LStream.CopyVocalScoreEvents;
      LVocalMeta := LStream.CopyVocalScoreMetadata;
      if LStream.HasVocalTrack then
      begin
        LVocalScoreJson := EncodeVocalScoreJSON(LVocalEvents, LVocalMeta);
        try
          ReplaceStudioJSON(LDirectory + PathDelim + 'vocal-score.json', LVocalScoreJson);
        finally
          LVocalScoreJson.Free;
        end;
        if (Length(LVocalStemBuf) >= 2) and (not LOutput.MasterOnly) and
           (LStored.Find('parts') <> nil) and (LStored.Find('parts').JSONType = jtArray) then
        begin
          LVocalAssetWriter := TListeningAssetWriter.Create(ACatalogRoot, AJobId + '-part-6-vocal');
          LVocalWavWriter := nil;
          LVocalAsset := nil;
          try
            LVocalWavWriter := TWavePcm16Writer.Create(LVocalAssetWriter,
              StudioInstrumentalRate, 2, Length(LVocalStemBuf) div 2);
            LVocalWavWriter.AppendSamples(LVocalStemBuf);
            LVocalWavWriter.Finish;
            LVocalAsset := LVocalAssetWriter.Finish;
            LVocalPartRow := TJSONObject.Create;
            LVocalPartRow.Add('storage', 'listening');
            LVocalPartRow.Add('wav_sha256', LVocalAsset.Strings['sha256']);
            LVocalPartRow.Add('wav_bytes', LVocalAsset.Int64s['bytes']);
            LVocalPartRow.Add('sample_rate', LVocalAsset.Integers['sample_rate']);
            LVocalPartRow.Add('channels', LVocalAsset.Integers['channels']);
            LVocalPartRow.Add('frame_count', LVocalAsset.Int64s['frames']);
            LVocalPartRow.Add('seed', Int64(LOptions.Seed));
            LVocalPartRow.Add('status', 'verified');
            LVocalPartRow.Add('name', 'Vocal');
            LVocalPartRow.Add('part_index', 6);
            LStored.Arrays['parts'].Add(LVocalPartRow);
          finally
            LVocalAsset.Free;
            LVocalWavWriter.Free;
            LVocalAssetWriter.Free;
          end;
        end;
      end;
      LVocalPhrCount := 0;
      LVocalLastPhrId := -1;
      for LVocalIdx := 0 to High(LVocalEvents) do
        if LVocalEvents[LVocalIdx].PhraseId <> LVocalLastPhrId then
        begin
          Inc(LVocalPhrCount);
          LVocalLastPhrId := LVocalEvents[LVocalIdx].PhraseId;
        end;
      LVocalTrackMeta := TJSONObject.Create;
      LVocalTrackMeta.Add('mode', VocalModeToString(AMaterial.VocalMode));
      LVocalTrackMeta.Add('has_vocal_track', LStream.HasVocalTrack);
      LVocalTrackMeta.Add('mono_fallback', AMaterial.VocalMonoFallback);
      LVocalTrackMeta.Add('vocal_presence', Round(AMaterial.VocalPresence01 * 1000.0) / 1000.0);
      LVocalTrackMeta.Add('guide_instrument', LVocalMeta.GuideInstrument);
      LVocalTrackMeta.Add('vocal_level_pct', LOptions.VocalLevelPct);
      LVocalTrackMeta.Add('vocal_muted', LOptions.VocalMuted);
      LVocalTrackMeta.Add('syllable_count', Length(LVocalEvents));
      LVocalTrackMeta.Add('phrase_count', LVocalPhrCount);
      LVocalTrackMeta.Add('mined_vocal_motifs', Length(LOptions.LearnedVocalMotifs.Motifs));
      if LStream.HasVocalTrack then
      begin
        LVocalTrackMeta.Add('vocal_score_artifact', 'vocal-score.json');
        LVocalTrackMeta.Add('part_index', 6);
        LVocalTrackMeta.Add('audio_part_query', 8);
      end;
      LMeta.Add('vocal_track', LVocalTrackMeta);
    end;
    LVocalStemBuf := nil;
    if FileExists(LDirectory + PathDelim + 'stream-checkpoint.json') then
      SysUtils.DeleteFile(LDirectory + PathDelim + 'stream-checkpoint.json');
    LMeta.Add('decisions', LDecisions.Finish(LStream.TotalCells,
      LOptions.MusicFrames, AProgress));
    if (LPerformedDecisions <> nil) and (LStream.PerformedCells > 0) then
      LMeta.Add('performed_decisions', LPerformedDecisions.Finish(LStream.PerformedCells,
        LOptions.MusicFrames, AProgress));
    LEnabledPartsArr := TJSONArray.Create;
    for I := 0 to 5 do
      LEnabledPartsArr.Add(not AMaterial.DisabledParts[I]);
    LIsolObj := TJSONObject.Create;
    LIsolObj.Add('harmonic_clash_guard', AMaterial.HarmonicClashGuard);
    LIsolObj.Add('disable_learned_groove', AMaterial.DisableLearnedGroove);
    if AMaterial.DisableLearnedEntries then LIsolObj.Add('disable_learned_entries', True);
    LIsolObj.Add('match_phrase_backing', AMaterial.MatchPhraseBacking);
    LIsolObj.Add('disable_learned_motifs', AMaterial.DisableLearnedMotifs);
    LIsolObj.Add('disable_dynamic_voices', AMaterial.DisableDynamicVoices);
    LIsolObj.Add('pin_flat_tempo_map', AMaterial.PinFlatTempoMap);
    LIsolObj.Add('enabled_parts', LEnabledPartsArr);
    LMeta.Add('isolation', LIsolObj);
    LMeta.Add('completed_frames', LStream.Position);
    LMeta.Add('planned_segments', LStream.PlannedSegments);
    LMeta.Add('peak_voices', LStream.PeakVoices);
    LMeta.Add('percussion_hits', LStream.PercussionHits);
    LMeta.Add('sub_cell_lead_events', LStream.SubCellLeadEvents);
    if (LMeta.Find('phrase_graph') <> nil) and (LMeta.Find('phrase_graph').JSONType = jtObject) then
      LMeta.Objects['phrase_graph'].Add('sub_cell_lead_events', LStream.SubCellLeadEvents);
    LMeta.Add('maximum_queued_cells', LStream.MaximumQueuedCells);
    LMeta.Add('rhythm_lattice', TJSONObject.Create([
      'enabled', LStream.RhythmLatticeBarsSolved > 0,
      'shape', LStream.RhythmLatticeShape,
      'bars_solved', LStream.RhythmLatticeBarsSolved,
      'limb_collisions', LStream.RhythmLatticeLimbCollisions,
      'bass_kick_locked_hits', LStream.RhythmLatticeBassLockedHits,
      'sub_mode', RhythmSubdivisionModeName(LStream.DominantRhythmSubMode),
      'sub_mode_summary', LStream.RhythmSubModeSummary,
      'meter_numerator', LStream.RhythmMeterNumerator,
      'pulse_subdivision', AMaterial.AcousticProfile.PulseSubdivision,
      'triplet_feel', Round(AMaterial.AcousticProfile.TripletFeel01 * 1000.0) / 1000.0,
      'syncopation', Round(AMaterial.AcousticProfile.Syncopation01 * 1000.0) / 1000.0,
      'gallop_feel', Round(AMaterial.AcousticProfile.GallopFeel01 * 1000.0) / 1000.0,
      'rhythmic_rest', Round(AMaterial.AcousticProfile.RhythmicRest01 * 1000.0) / 1000.0,
      'meter_confidence', Round(AMaterial.AcousticProfile.MeterConfidence01 * 1000.0) / 1000.0]));
    if LStream.RhythmLatticeBarsSolved > 0 then
      LGraph.Add(TJSONObject.Create([
        'name', 'Linked 2D rhythm-section lattice (Graph 4)',
        'kind', '2d_rhythm_section_wfc_linked',
        'passes', TJSONArray.Create(['rhythm_2d']),
        'transaction', 1,
        'maximum_width', 8, 'height', 4, 'depth', 1]));
    LEvoRep := LStream.CopyEvolutionReport;
    if LEvoRep.Enabled then
      LMeta.Add('evolution', EncodeWfcEvolutionReport(LEvoRep));
    LMeta.Add('relationship_bridge_enabled', LStream.RelationshipBridgeEnabled);
    LMeta.Add('recorded_bridges', EncodeRecordedReplyBridgesJSON(
      LStream.CopyRecordedReplyDecisions, LStream.RelationshipBridgeEnabled));
    LMeta.Add('recorded_pockets', EncodeRecordedPocketsJSON(
      LStream.CopyRecordedPockets, LStream.RelationshipBridgeEnabled, 'recorded_runtime'));
    if Length(LStream.CopyIntermediatePockets) > 0 then
      LMeta.Add('recorded_pockets_intermediate', EncodeRecordedPocketsJSON(
        LStream.CopyIntermediatePockets, LStream.RelationshipBridgeEnabled, 'recorded_intermediate'));
    if AMaterial.SavedStyle <> nil then
      LMeta.Add('style_candidate', TJSONObject.Create(['status', 'ready',
        'sha256', AMaterial.SavedStyle.Strings['sha256'],
        'artifact', 'styles/' + AMaterial.SavedStyle.Strings['sha256'] + '.pysg',
        'bytes', AMaterial.SavedStyle.Int64s['bytes'],
        'provider_count', AMaterial.SavedStyle.Integers['provider_count'],
        'source_count', AMaterial.SavedStyle.Integers['source_count'],
        'contribution_count', AMaterial.SavedStyle.Integers['contribution_count'],
        'corpus_revision', AMaterial.SavedStyle.Strings['corpus_revision']]))
    else if AMaterial.Corpus <> nil then
    begin
      LStyleRecipe := Default(TSemanticInstrumentalRecipe);
      LStyleRecipe.Enabled := True;
      LStyleRecipe.LabelText := 'Playlist style';
      LStyleRecipe.Origin := AMaterial.Origin;
      LStyleRecipe.SampleRate := StudioInstrumentalRate;
      LStyleRecipe.Options := LOptions;
      LStyleRecipe.Instruments := AMaterial.SoundRecipes;
      LStyleRecipe.Mix := LOutput.CopyMixRecipe;
      LStyleRecipe.Percussion := ADrums;
      LStyleRecipe.Form := AMaterial.Form;
      LStyleRecipe.Expression := LExpression;
      if Assigned(AMaterial.DomainProvider) then
        LMeta.Add('style_candidate', TJSONObject.Create(['status', 'unavailable',
          'reason', 'The caller-defined domain callback needs a serializable graph recipe']))
      else
        LMeta.Add('style_candidate', RetainStudioStyleCandidate(ACatalogRoot,
          AMaterial.Corpus, ALearning.Arrays['audio_sources'], LStyleRecipe, ACheck, AProgress));
    end;
    { Sync post-tempo streamed cell count into completion metadata so variable-tempo
      multi-chapter tracks match decisions.cells exactly. }
    if LMeta.Find('total_cells') <> nil then
      LMeta.Int64s['total_cells'] := LStream.TotalCells
    else
      LMeta.Add('total_cells', LStream.TotalCells);
    { Requested replay metadata is immutable; completion is a separate receipt. }
    WriteStudioJSONNew(LDirectory + PathDelim + 'instrumental-stream-completed.json', LMeta);
    if (ALearning <> nil) and (AMaterial.Reference <> nil) then
      LReference := StageStudioMaterialReference(ACatalogRoot, AJobId, AMaterial.Reference, AProgress)
    else if (AMaterial.SavedStyle <> nil) and (AMaterial.SavedStyle.Find('original_reference') <> nil) then
      LReference := TJSONObject(AMaterial.SavedStyle.Objects['original_reference'].Clone)
    else if AMaterial.Reference <> nil then
      LReference := StageStudioMaterialReference(ACatalogRoot, AJobId, AMaterial.Reference, AProgress);
    Result := TJSONObject.Create;
    try
      Result.Add('kind', 'instrumental');
      Result.Add('runtime', 'bounded_instrumental_stream');
      Result.Add('drum_seed_clock', DrumFrameSeedClock);
      Result.Add('lead_pick_clock', LeadPickFrameClock);
      Result.Add('physical_arc_clock', PhysicalArcFrameClock);
      Result.Add('completed_render_count', 1);
      Result.Add('expected_render_count', 1);
      Result.Add('experimental', True);
      Result.Add('material_origin', AMaterial.Origin);
      Result.Add('settings', LMeta.Objects['settings'].Clone);
      if AMaterial.Material <> nil then
      begin
        Result.Add('musical_material', AMaterial.Material.Clone);
        Result.Add('recipe_sha256', AMaterial.RecipeHash);
      end;
      if LMeta.Find('context_role') <> nil then
        Result.Add('context_role', LMeta.Strings['context_role']);
      if AMaterial.HasSound then
      begin
        if AMaterial.Material <> nil then
          Result.Add('applied_sound', AMaterial.Material.Objects['sound'].Clone)
        else
          Result.Add('applied_sound', LMeta.Objects['applied_sound'].Clone);
      end;
      LRecipeRows := TJSONArray.Create;
      Result.Add('instrument_recipes', LRecipeRows);
      for I := 0 to High(AMaterial.SoundRecipes) do
      begin
        LRecipeRows.Add(EncodeStudioInstrumentRecipe(AMaterial.SoundRecipes[I]));
      end;
      if ASettings.Find('sound_design') <> nil then
      begin
        if AMaterial.Style <> nil then Result.Add('sound_design_origin', 'saved_style_recipe')
        else Result.Add('sound_design_origin', 'operator_selected');
      end;
      if LMeta.Find('sections') <> nil then Result.Add('sections', LMeta.Arrays['sections'].Clone);
      if LMeta.Find('acoustic_profile') <> nil then Result.Add('acoustic_profile', LMeta.Objects['acoustic_profile'].Clone);
      if LMeta.Find('instrument_selection') <> nil then Result.Add('instrument_selection', LMeta.Objects['instrument_selection'].Clone);
      if LMeta.Find('style_blend') <> nil then Result.Add('style_blend', LMeta.Objects['style_blend'].Clone);
      if LMeta.Find('learned_style') <> nil then Result.Add('learned_style', LMeta.Objects['learned_style'].Clone);
      if LMeta.Find('production_graph') <> nil then Result.Add('production_graph', LMeta.Objects['production_graph'].Clone);
      if LMeta.Find('composition_sections') <> nil then Result.Add('composition_sections', LMeta.Arrays['composition_sections'].Clone);
      if LMeta.Find('hook_return_constraints') <> nil then Result.Add('hook_return_constraints', LMeta.Arrays['hook_return_constraints'].Clone);
      if LMeta.Find('orchestration_summary') <> nil then Result.Add('orchestration_summary', LMeta.Objects['orchestration_summary'].Clone);
      if LMeta.Find('phrase_graph') <> nil then Result.Add('phrase_graph', LMeta.Objects['phrase_graph'].Clone);
      if LMeta.Find('relationship_bridge_enabled') <> nil then
        Result.Add('relationship_bridge_enabled', LMeta.Booleans['relationship_bridge_enabled']);
      if LMeta.Find('recorded_bridges') <> nil then
        Result.Add('recorded_bridges', LMeta.Arrays['recorded_bridges'].Clone);
      if LMeta.Find('recorded_pockets') <> nil then
        Result.Add('recorded_pockets', LMeta.Arrays['recorded_pockets'].Clone);
      if LMeta.Find('recorded_pockets_intermediate') <> nil then
        Result.Add('recorded_pockets_intermediate', LMeta.Arrays['recorded_pockets_intermediate'].Clone);
      if LMeta.Find('rhythm_lattice') <> nil then Result.Add('rhythm_lattice', LMeta.Objects['rhythm_lattice'].Clone);
      if LMeta.Find('evolution') <> nil then Result.Add('evolution', LMeta.Objects['evolution'].Clone);
      if LMeta.Find('adaptive_timbre') <> nil then Result.Add('adaptive_timbre', LMeta.Objects['adaptive_timbre'].Clone);
      if LMeta.Find('physical_modeling') <> nil then Result.Add('physical_modeling', LMeta.Objects['physical_modeling'].Clone);
      if LMeta.Find('vocal_track') <> nil then Result.Add('vocal_track', LMeta.Objects['vocal_track'].Clone);
      if ALearning <> nil then Result.Add('playlist_learning', ALearning.Clone);
      if AMaterial.SavedStyle <> nil then
      begin
        Result.Add('style_source', AMaterial.SavedStyle.Clone);
        Result.Add('learning_performed', (ALearning <> nil) or (AMaterial.SavedStyle.Get('kind', '') = 'blend'));
        Result.Add('recording_analysis_performed', ALearning <> nil);
        Result.Add('model_recombination_performed', (ALearning <> nil) or (AMaterial.SavedStyle.Get('kind', '') = 'blend'));
      end;
      if ARequest.Find('comparison_before') <> nil then
      begin
        Result.Add('before', ARequest.Objects['comparison_before'].Clone);
      end;
      if LMeta.Find('style_candidate') <> nil then
        Result.Add('style_candidate', LMeta.Objects['style_candidate'].Clone);
      Result.Add('decisions', LMeta.Objects['decisions'].Clone);
      if LMeta.Find('performed_decisions') <> nil then
        Result.Add('performed_decisions', LMeta.Objects['performed_decisions'].Clone);
      Result.Add('output_resources', LEstimate.Clone);
      Result.Add('stream', TJSONObject.Create(['version', InstrumentalStreamVersion,
        'lookahead_cells', LOptions.SegmentCells, 'total_cells', LStream.TotalCells,
        'planned_segments', LStream.PlannedSegments, 'peak_voices', LStream.PeakVoices,
        'articulation_lookahead_cells', LOptions.ArticulationLookaheadCells,
        'maximum_queued_cells', LStream.MaximumQueuedCells,
        'percussion_hits', LStream.PercussionHits, 'frame_count', LStream.FrameCount,
        'replay_artifact', 'instrumental-stream.json',
        'completed_artifact', 'instrumental-stream-completed.json']));
      Result.Add('graph', LGraph.Clone);
      Result.Add('model_sha256', LModelHash);
      Result.Add('material_sha256', StudioTextHash(AMaterial.Origin +
        ARequest.Strings['project_snapshot_sha256'] + LModelHash));
      Result.Add('plan_sha256', StudioTextHash(LMeta.AsJSON));
      Result.Add('project_id', ARequest.Strings['project_id']);
      Result.Add('project_revision', ARequest.Int64s['project_revision']);
      Result.Add('project_snapshot_sha256', ARequest.Strings['project_snapshot_sha256']);
      Result.Add('request_sha256', ARequest.Strings['request_sha256']);
      if (AMaterial.Reference <> nil) and (AMaterial.Reference.Find('source') <> nil) then
        Result.Add('sources', TJSONArray.Create([AMaterial.Reference.Objects['source'].Clone]))
      else Result.Add('sources', TJSONArray.Create);
      Result.Add('used_sources', TJSONArray.Create);
      Result.Add('parts', LStored.Arrays['parts'].Clone);
      Result.Add('outputs', LStored.Arrays['outputs'].Clone);
      if LReference <> nil then Result.Add('original_reference', LReference.Clone);
      PublishStudioInstrumental(ACatalogRoot, AJobId, ARequest, Result, LReference,
        (ALearning <> nil) or (AMaterial.Style <> nil), ACheck, AProgress);
    except
      FreeAndNil(Result);
      raise;
    end;
  finally
    if LStyleStream <> nil then LStyleStream.Free else LStream.Free;
    LPerformedDecisions.Free;
    LDecisions.Free;
    LOutput.Free;
    LStored.Free;
    LReference.Free;
    LMeta.Free;
    LEstimate.Free;
  end;
end;
end.
