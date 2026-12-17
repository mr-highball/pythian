(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.instrumental.stream;

{$mode delphi}
{$H+}

interface

uses pythian.audio, pythian.time, pythian.progress, pythian.bus, pythian.dynamics, pythian.chord,
  pythian.effects, pythian.effects.studio,
  pythian.instrument, pythian.instrument.recipe, pythian.instrument.catalog, pythian.instrument.fingerprint,
  pythian.acoustic.profile, pythian.wfc.entrance, pythian.wfc.style.learner,
  pythian.music.directions, pythian.music.relationships, pythian.music.behaviors,
  pythian.wfc.hook,
  pythian.wfc.production, pythian.wfc.phrase, pythian.wfc.rhythm.lattice,
  pythian.wfc.evolution, pythian.wfc.relationship.trace,
  pythian.wfc.behavior.negotiate, pythian.wfc.relationship.bridge, pythian.wfc.pocket.bridge,
  pythian.phys.types, pythian.phys.render,
  pythian.phys.drum.types, pythian.phys.drum.render, pythian.phys.drum.score,
  pythian.music.observations, pythian.music.proposal, pythian.vocal.blueprint,
  pythian.music.decisions, pythian.music.form,
  pythian.music.controls, pythian.music.articulation,
  pythian.percussion, pythian.music.stream, pythian.wfc.instrumental,
  pythian.wfc.percussion, pythian.wfc.stream, pythian.wfc.voices,
  pythian.wfc.layers, wfc, wfc_model, wfc_sequence,
  pythian.wfc.instrumental.policy,
  wfc_sequence_graph, wfc_solve_progress, wfc_music_sequence, wfc_music_ensemble,
  wfc_music_voices_graph, wfc_music_voices_stream;

const
  InstrumentalStreamVersion = 6;

type
  { Borrowed immutable authored/caller domain source. Positions in returned
    masks are local to this bounded request. The source must outlive the stream;
    its decisions cannot change or reenter the producer during generation. }
  TInstrumentalDomainProvider = function(const AFirstCell: Int64;
    const ACellCount: Integer): TVoiceMasks of object;
  TInstrumentalTokenStreams = array of TWfcModelTokens;
  TInt64Array = array of Int64;
  TIntArray = array of Integer;
  TSectionHarmonyStep = record
    Pitches: TIntArray;
    BassPitch: Integer;
    Seen: Boolean;
  end;
  TSectionHarmony = record
    Steps: array[0..7] of TSectionHarmonyStep;
    procedure Apply(const AStep: Integer; var AFrame: TChordFrame);
  end;
  TInstrumentalContextBinding = (icbDrivenRole, icbAllRoles, icbChordRhythm);
  TInstrumentalAnchorTokenMeta = record
    Token: String;
    ChordKey: String;
    HarmonyMask: Cardinal;
    ChordAction: TWfcMusicCellAction;
  end;
  TInstrumentalRhythmTokenMeta = record
    BassAction: TWfcMusicCellAction;
    ChordAction: TWfcMusicCellAction;
    LeadAction: TWfcMusicCellAction;
  end;
  TInstrumentalVoiceTokenMeta = record
    Action: TWfcMusicCellAction;
    PitchMask: Cardinal;
  end;
  TMotifStepAction = (msaRest, msaAttack, msaHold);
  TMotifStep = record
    Action: TMotifStepAction;
    Degree: Integer;
    Accent: Integer;
  end;
  TMotifTemplate = array[0..15] of TMotifStep;

  { Per-instrument class-conditional Adaptive Timbre transfer table entry (A_k*X + beta_k).
    Enables click-free live bus morphing whenever Graph 2 switches voices across sections. }
  TAdaptiveTimbreVoiceEntry = record
    RoleIndex: Integer;
    InstrumentId: String;
    Transfer: TAdaptiveTimbreTransfer;
    ConditionalSource: Boolean;
  end;
  TAdaptiveTimbreVoiceEntries = array of TAdaptiveTimbreVoiceEntry;

  TInstrumentalStreamOptions = record
    MusicFrames: Int64;
    TailFrames: Int64;
    TicksPerQuarter: Integer;
    StepTicks: Integer;
    TempoMicroseconds: Integer;
    SegmentCells: Integer;
    Seed: TGraphSeed;
    MaxBacktracks: Integer;
    MaxPassBacktracks: Integer;
    VoiceLimit: Integer;
    WorkLimit: Integer;
    ContextBinding: TInstrumentalContextBinding;
    { Maximum actual committed cells retained to find complete shortened notes.
      This is separate from the provisional WFC solver window. }
    ArticulationLookaheadCells: Integer;
    { Opt-in WFC harmony progression soft-preference threshold (0 = disabled,
      preserves historical replay; 25..95 softly boosts alternate harmony tokens
      after a segment holds or dominates one chord, without adding hard domain
      quotas that could conflict with cross-pass musical-context frontiers). }
    MaxSingleHarmonySharePercent: Integer;
    { Opt-in Linked Multi-Graph WFC Production (Graph 2) & Melodic Phrase (Graph 3)
      Engine. Default False preserves bit-identical historical replay and conformance tests. }
    EnableProductionGraph: Boolean;
    AcousticProfile: TAcousticProfile;
    LearnedProduction: TLearnedProductionCorpus;
    LearnedMotifs: TLearnedMotifBank;
    Directions: TCompositionDirections;
    OrchestrationConfig: TProductionOrchestrationConfig;
    CleanBusOffset: Integer; // -1 = single-bus graph, >=0 = clean acoustic buses CleanBusOffset+0..2
    AdaptiveTimbreVoices: TAdaptiveTimbreVoiceEntries;
    ProductionPins: TProductionBarPins;
    PhrasePins: TPhrasePins;
    { Multi-scale alternating-phase WFC evolution rounds (0 = off / default
      1-pass streaming, 1..10 = erase opposing slices & bidirectionally re-solve
      Graphs 1-4 before single final WAV synthesis). }
    EvolutionSteps: Integer;
    Tonic: Integer;
    TonicBias: Integer;
    { Opt-in First-Principles Physical String Modeling Engine (Phases 1-5: SAV stiff
      strings, unilateral frets, magnetic pickups, WDF tube amps, modal soundboards,
      thermal bow, Hunt-Crossley hammer). Default False preserves historical replay. }
    EnablePhysicalStrings: Boolean;
    EnablePhysicalDrums: Boolean;
    HasCustomDrumRig: Boolean;
    PhysicalDrumRig: TPhysicalDrumRig;
    PhysicalQuality: TPhysicalQualityTier;
    PhysicalRoleIds: array[0..2] of String;
    { Universal harmonic consonance guard + selective learned-layer & part isolation flags.
      All default False (zero-init safe) to preserve historical conformance replay;
      Studio enables HarmonicClashGuard by default unless operator disables it. }
    HarmonicClashGuard: Boolean;
    DisableLearnedGroove: Boolean;
    DisableLearnedEntries: Boolean;
    MatchPhraseBacking: Boolean;
    DisableLearnedMotifs: Boolean;
    DisableDynamicVoices: Boolean;
    PinFlatTempoMap: Boolean;
    DisabledParts: array[0..5] of Boolean;
    { Diagnostic/parity toggle: when False (default), caches and reshapes the
      immutable multi-pass Graph 1 TGraph across segments/chapters for O(Cells*States)
      setup with exact deterministic replay; when True, rebuilds TGraph per segment. }
    DisableAnchorGraphCache: Boolean;
    { Experimental Vocal Separation & dedicated Vocal Track WFC/Blueprint state }
    VocalMode: TVocalSeparationMode;
    HasVocalTrack: Boolean;
    VocalMonoFallback: Boolean;
    VocalPresence01: Double;
    VocalGuideInstrument: String;
    VocalLevelPct: Integer;
    VocalMuted: Boolean;
    LearnedVocalMotifs: TLearnedMotifBank;
    { Optional read-only Stage R1 live relationship tracer callback.
      Strictly nil by default; zero RNG draws and zero state mutation. }
    RelationshipTraceSink: TRelationshipLiveTraceSink;
    { Versioned switchable Phase E synthesis/performance expression level:
      0 = legacy v0 recipes and flat expression (historical replay & A/B control);
      1 = Phase E expressive electronic bass/pad/lead shaping & register separation. }
    PerformanceExpressionVersion: Integer;
  end;
  TInstrumentalPendingSegment = record
    Frames: TWfcMusicEnsembleFrames;
    Decisions: TMusicDecisionChunk;
  end;
  TInstrumentalPendingSegments = array of TInstrumentalPendingSegment;

  TPendingSubEvent = record
    Frame: TChordFrame;
    Frames: Int64;
    Expr: TMusicalExpressions;
    Micro: TMusicMicroTimings;
    JoinLead: Boolean;
    LeadTouch: TLeadTouch;
  end;

  { context, pitched roles and percussion share one primary WFC
    transaction, validated future window and prefix frontier. Musical maps stay
    in Pythian; the companion owns negotiation and independent sequence proof.
    Borrows immutable models, pitched instruments and the matching exclusive bus
    graph. Owns percussion recipes and one persistent scheduler/effect stream.
    Plan failures and cancellation are terminal. Source PCM is not performed.
    Seed, model order, segmentation, tempo and sound recipes define replay. }
  TInstrumentalMusicStream = class
  private
    FOptions: TInstrumentalStreamOptions;
    FConfig: TWfcMusicVoicesGraphConfig;
    FVoices: TWfcMusicVoicesStream;
    FContextIndex: Integer;
    FContextLookaheadCells: Integer;
    FVoiceLookaheadCells: Integer;
    FLastVoicePlanningCells: Integer;
    FFormBoundCells: Int64;
    FDomainBoundCells: Int64;
    FDomainProvider: TInstrumentalDomainProvider;
    FForm: TMusicFormCursor;
    FHasExpression: Boolean;
    FHasArticulation: Boolean;
    FHasDensity: Boolean;
    FProviderPreferences: TVoicePreferences;
    FPolicies: TInstrumentalProviderPolicies;
    FPolicyKeys: TLayerNames;
    FExpression: TMusicalExpressions;
    FDensityProfiles: array of TObject;
    FContinuations: array of TWfcModelIntegerArray;
    FHasFiniteContinuation: Boolean;
    FVoiceProgress: TWorkProgressCallback;
    FDrumModelIndices: array of Integer;
    FDrums: array of TPercussionInstrument;
    FDefinitions: TPercussionDefinitions;
    FMusic: TInstrumentMusicStream;
    FClock: TIncrementalTempoClock;
    FFrames: TWfcMusicEnsembleFrames;
    FDecisions: TMusicDecisionChunk;
    FPlanningPrevious: TChordFrame;
    FQueue: TInstrumentalPendingSegments;
    FQueuedCells: Integer;
    FMaximumQueuedCells: Integer;
    FGatePercents: array of Integer;
    FOneShotFrames: TMusicGateEnds;
    FRoleNames: TMusicDecisionTokens;
    FDecisionSink: TMusicDecisionSink;
    FPerformedDecisionSink: TMusicDecisionSink;
    FPerformedCellCount: Int64;
    FPerformedFrameCount: Int64;
    FPerformedPrevFrame: TChordFrame;
    FVocalEvents: TVocalScoreEvents;
    FVocalActiveIdx: Integer;
    FVocalPhraseSeq: Integer;
    FVocalLastPhraseIdx: Int64;
    FCell: Integer;
    FPlannedCells: Int64;
    FTotalCells: Int64;
    FSegments: Int64;
    FPercussionHits: Int64;
    FLastHarmonyToken: String;
    FLastHarmonyRun: Integer;
    FHeldHarmonyToken: String;
    FHeldHarmonyStrength: Integer;
    FOwnedHarmony: TWfcSequenceModel;
    FOwnedAnchor: TWfcSequenceModel;
    FHasAutoArc: Boolean;
    FAnchorMeta: array of TInstrumentalAnchorTokenMeta;
    FRhythmTokenMeta: array of TInstrumentalRhythmTokenMeta;
    FBassTokenMeta: array of TInstrumentalVoiceTokenMeta;
    FLeadTokenMeta: array of TInstrumentalVoiceTokenMeta;
    FLastAnchorState: Integer;
    FLastRhythmState: Integer;
    FLastBassState: Integer;
    FLastLeadState: Integer;
    FAnchorFrontier: array of Integer;
    FAnchorHasPrev: Boolean;
    FAnchorSegIndex: Int64;
    FAnchorGraph: TGraph;
    FAnchorGraphReady: Boolean;
    FAnchorPassKeys: array of TGraphValues;
    FAnchorPassBaseWeights: array of array of Integer;
    FAnchorPassBaseWeightSum: array of Int64;
    FAnchorPassTokStates: array of array of array of Integer;
    FAnchorPassKeySorted: array of TGraphValues;
    FAnchorPassKeyStateIdx: array of array of Integer;
    FReachSuccAnchor: array of TIntArray;
    FReachSuccRhythm: array of TIntArray;
    FReachSuccBass: array of TIntArray;
    FReachSuccLead: array of TIntArray;
    FSoftNudgeRelaxed: Boolean;
    FDaCapoRelaxed: Boolean;
    FDistinctChordCount: Integer;
    FHasLeadRestAnchor: Boolean;
    FLastChordKey: String;
    FLastChordRun: Integer;
    FLastChordHoldRun: Integer;
    FRecentChordKeys: array[0..2] of String;
    FLastLeadActiveCount: Integer;
    FLastLeadRestRun: Integer;
    FPerformedChordHoldRun: Integer;
    FBassStuck: Boolean;
    FStuckBassTokens: array[0..1] of String;
    FLeadStuck: Boolean;
    FStuckLeadTokens: array[0..1] of String;
    { Linked Graph 2 (Bar-Level WFC Production) & Graph 3 (2-Bar Phrase/Motif WFC) state }
    FProductionPlan: TProductionPlan;
    FPhrasePlan: TPhrasePlan;
    FReplyNegotiation: TReplyNegotiationBundle;
    FRecordedReplyDecisions: TReplyNegotiatedDecisions;
    FRecordedPockets: TBassKitPocketDecisions;
    FIntermediatePockets: TBassKitPocketDecisions;
    FOpening, FReplyLine: THookPlan;
    FBackingBreak: Boolean;  { held across the sub-events of one logical cell }
    FReplyKitPercent: Integer;
    FPairInterval: array[0..1] of Integer;
    FPairAttack: Integer;
    FPairSounding: Boolean;
    { Realized pitches of the newly composed hook. Zero means no attack.
      Keep the interval shape across chords and streaming segment boundaries. }
    FHookLine: array[0..15, 0..2] of Integer;
    FHookRoot, FHookRegister, FHookShift, FAnswerShift: Integer;
    FFragmentShift: Integer;
    FFragmentStarted: Boolean;
    FProdWindowStartBar: Int64;
    FProdChapterLen: Integer;
    FProdChapterIndex: Integer;
    FProdTotalBars: Int64;
    FEntryPlan: TEntryPlan;
    FEntryBar: Int64;
    FBassSpace: Byte;
    FBassSpaceRest: Boolean;
    FLastPlayedSnareMask: Byte;
    FThemeA: TMotifTemplate;
    FThemeB: TMotifTemplate;
    FHasLearnedKick: Boolean;
    FHasLearnedSnare: Boolean;
    FHasLearnedHat: Boolean;
    FMaxDrumStepProb: array[0..2] of Double;
    FMeanDrumStepProb: array[0..2] of Double;
    FMinDrumStepVel: array[0..2] of Double;
    FMaxDrumStepVel: array[0..2] of Double;
    FDrumBarCachedIdx: Int64;
    FDrumBarStepVel: array[0..2, 0..7] of Byte;
    FDrumBarStepPitch: array[0..2, 0..7] of Byte;
    FDrumBarSubVel: array[0..2, 0..7] of Byte;
    FDrumBarSubPitch: array[0..2, 0..7] of Byte;
    FLastRhythmBar: TRhythmBarSolution;
    FRhythmLatticeBarsSolved: Integer;
    FRhythmLatticeLimbCollisions: Integer;
    FRhythmLatticeBassLockedHits: Integer;
    FRhythmLatticeShape: String;
    FRhythmSubModeCounts: array[TRhythmSubdivisionMode] of Integer;
    FLastSubMode: TRhythmSubdivisionMode;
    FLastMeterNumerator: Integer;
    FSubCellLeadEvents: Integer;
    FLeadRestStreak: Integer;
    FMaxBassStepProb: Double;
    FMaxChordStepProb: Double;
    FLastPerformedFrame: TChordFrame;
    FLastPlayedBassWasAttack: Boolean;
    FLastChordPitches: array of Integer;
    FLastBassPitch: Integer;
    FLastLeadPitch: Integer;
    FBarAnchorRoot: Integer;
    FSharedRoot: Integer;
    FBarAnchorMajor: Boolean;
    { Layer 1: Recurring 4-bar harmonic cycle memory for ThemeA (0) and ContrastB (1) }
    FSectionHarmony: array[0..1, 0..3] of TSectionHarmony;
    FPendingSubEvents: array[0..2] of TPendingSubEvent;
    FPendingSubCount: Integer;
    FPendingSubIdx: Integer;
    FChordReleaseFrame: Int64;
    FChordTail: TPendingSubEvent;
    FAllowVariableTempo: Boolean;
    FSimulatingTempo: Boolean;
    FBarStartFrames: TInt64Array;
    FCompleteBackingCells: Int64;
    FEditBaseConfig: TWfcMusicVoicesGraphConfig;
    FEditContext: TWfcSequenceModel;
    FEvolutionActive: Boolean;
    FEvolutionChunks: TMusicDecisionChunks;
    FEvolutionChunkCursor: Integer;
    FEvolutionRhythmBars: TRhythmBarSolutions;
    FEvolutionReport: TWfcEvolutionReport;
    { Dynamic multi-instrument pool & zero-click per-bar orchestration routing }
    FGraph: TBusGraph;
    FRoleOrigInst: array of TInstrument;
    FRoleOrigBus: array of Integer;
    FDynamicVoices: TCatalogVoiceBank;
    FDynamicKitDrums: array[TPercussionCharacter, 0..4] of TPercussionInstrument;
    FAppliedBarOrch: Int64;
    FCurrentRoleIds: array[0..2] of String;
    FCurrentPercKit: TPercussionCharacter;
    FCurrentHatAuxSlot: Integer; // 2=hat, 3=cowbell, 4=rim/clave
    { Smooth post-bus section dynamic loudness shading proportional to measured source DynamicRange01 }
    FArcGain: TGainSmoother;
    { Physical string modeling full-track note ledgers for roles 0..2 }
    FPhysicalLedgers: TPhysicalRoleLedgers;
    FPhysicalDrumLedger: TPhysicalDrumLedger;
    FPhysicalAnyDrum: Boolean;
    FPhysicalAttacks: array[0..2] of TPhysicalAttackState;
    FPhysicalRoleDefaultIds: array[0..2] of String;
    FPhysicalAnyRole: Boolean;
    FPerformanceOnly: Boolean;
    FPerfSampleRate: Integer;
    FBusy: Boolean;
    FFailed: Boolean;
    function StreamAdmittedFrames: Int64;
    function StreamSampleRate: Integer;
    procedure AdmitMusicFrame(var AFrame: TChordFrame;
      const AFrames: Int64; const AProgress: TWorkProgressCallback;
      const AExpr: TMusicalExpressions; const AGates: TMusicAttackGates;
      const AMicro: TMusicMicroTimings; const ALeadTouch: TLeadTouch;
      const AJoinLead: Boolean = False);
    function HasAnyDisabledParts: Boolean;
    function GetCurrentArcGain: Double;
    function GetArcGainTarget: Double;
    procedure UpdateArcDynamicTarget(const AArc: TProductionArcKind);
    procedure ApplyAdaptiveTimbreForBus(const ARole, ATargetBus: Integer;
      const AInstrumentId: String);
    function GetOrCreateDynamicDrum(const AKit: TPercussionCharacter; const ASlot: Integer): TPercussionInstrument;
    procedure ApplyDynamicOrchestrationForStep(const AGlobalBar: Int64;
      const ABarPlan: TProductionBarPlan; const AStepInBar, ADrumBase: Integer;
      const AFrame: TChordFrame);
    procedure RunInitialEvolutionIfNeeded(const AProgress: TWorkProgressCallback);
    function SectionDensityOffsetAt(const ACell: Int64): Integer;
    function SectionEnergyOffsetAt(const ACell: Int64): Integer;
    function TempoMicrosecondsAtCell(const AAbsCell: Int64): Integer;
    procedure RebuildProductionPlanSummaries;
    procedure ComputeChapterBarStartFrames(const ASampleRate: Integer; const ABaseFrame: Int64);
    procedure EnsureMacroGraphsForBar(const AGlobalBar: Int64);
    procedure CoupleProductionPlanToSolvedPhrase(const AChapterBars: Integer;
      const AChapterSeed: TGraphSeed; const AChapterPins: TProductionBarPins;
      const AChapterOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean;
      const AFirstBar: Int64 = 0);
    procedure RecordChapterReplyDecisions;
    procedure RecordChapterBassKitPockets(const AFirstBar: Int64);
    procedure ReconcileChapterBassKitPocketsAfterEvolution(const AFirstBar: Int64);
    procedure FitPhraseBacking(var AOptions: TPhraseGraphOptions;
      const AFirstBar: Int64; const AChapterBars: Integer;
      const AChapterSeed: TGraphSeed; const AChapterPins: TProductionBarPins;
      const AChapterOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean);
    procedure PlanMotifReplies(const AFirstBar: Int64);
    procedure EmitRelationshipTrace(const APassName: String;
      const AChapterIndex: Integer; const AFirstBar: Int64);
    procedure BuildMotifTemplates;
    procedure SanitizePerformedFrame(var AFrame: TChordFrame);
    procedure BuildArpPalette(out APitches: array of Integer; out ACount: Integer);
    procedure BuildScalePalette(out APitches: array of Integer; out ACount: Integer);
    procedure PlanDrumBar(const AGlobalBar: Int64; const ABarIdx: Integer;
      const ABarPlan: TProductionBarPlan; const ADrumBase: Integer;
      const AAllowDrums, AIsRockTrack, AAllowCrash, AHasLearnedGroove,
      ACorpusIsHalfTime: Boolean; const ADrumScale: Double);
    procedure AdmitProductionCell(const AProgress: TWorkProgressCallback);
    procedure RecordVocalStepForCell(const AAbsCell: Int64; const AStartFrame, AStepFrames: Int64;
      const AFrame: TChordFrame);
    procedure BuildAnchorMeta;
    procedure InitAnchorGraphCache;
    function LookupAnchorPassState(const APassIdx: Integer; const AKey: TGraphValue): Integer;
    procedure PrepareCachedAnchorGraph(const APlanningCells: Integer; const ASeed: TGraphSeed;
      const ABoundaries: TWfcMusicVoicesBoundaries);
    procedure IntersectPassAllowedTokensFast(const APassIdx, ACell: Integer;
      const ATokens: TWfcModelTokens);
    procedure ApplyPassPreferencesFast(const APassIdx: Integer;
      const ARows: TLayerPositionPreferences; const AGlobalPrefs: TLayerTokenPreferences);
    function CaptureAnchorSolvedFast(const ABoundaries: TWfcMusicVoicesBoundaries;
      const APlanningCells: Integer; out AGenerated: TWfcMusicVoicesGenerated;
      out AFailDetail: String): Boolean;
    procedure PruneAnchorByVoiceReachability(const AFirstCell: Int64;
      const ACellCount: Integer; const AGraph: TGraph);
    function ChordRhythmAnchorRows(const AFirstCell: Int64; const ACellCount: Integer;
      const ADensityRows: TLayerPositionPreferences;
      const AMaxMultiplier: Integer): TLayerPositionPreferences;
    procedure RequireIdle;
    function DensityRows(const AProvider: Integer; const AFirstCell: Int64;
      const ACellCount: Integer; const AProgress: TWorkProgressCallback): TLayerPositionPreferences;
    procedure ConfigureVoiceDensity(const AStartTick: Int64;
      const ACellCount: Integer; const AGraph: TGraph);
    function SolveAnchorSegment(const ACellCount, APlanningCells: Integer;
      const AObserver: TWfcSolveObserver;
      out AReport: TGraphNegotiationReport;
      out AGenerated: TWfcMusicVoicesGenerated;
      out AFrames: TWfcMusicEnsembleFrames;
      out AFailure: String): Boolean;
    procedure PlanSegment(const AProgress: TWorkProgressCallback);
    function PlanNextSegment(const AProgress: TWorkProgressCallback): TInstrumentalPendingSegment;
    procedure QueueSegment(const AProgress: TWorkProgressCallback);
    procedure AdmitCell(const AProgress: TWorkProgressCallback);
    function FormProviderIndex(const AKey: String): Integer;
    function GetPosition: Int64;
    function GetFrameCount: Int64;
    function GetState: TInstrumentStreamState;
    function GetPeakVoices: Integer;
    function GetPlannedCells: Int64;
    function GetDominantRhythmSubMode: TRhythmSubdivisionMode;
    function GetRhythmSubModeSummary: String;
    function GetHasVocalTrack: Boolean;
  public
    constructor Create(const AConfig: TWfcMusicVoicesGraphConfig;
      const ARoles: TInstrumentalRoles; const APercussion: TPercussionDefinitions;
      const AGraph: TBusGraph; const AOptions: TInstrumentalStreamOptions;
      const AContext: TWfcSequenceModel = nil;
      const ADecisionSink: TMusicDecisionSink = nil;
      const AForm: TMusicForm = nil;
      const ADomainProvider: TInstrumentalDomainProvider = nil;
      { Detached global controls in actual composed model order: H/R/roles,
        optional context, then drums/other auxiliaries. Empty vectors mean none.
        Expression follows performed part order. Shortened sustained notes are
        resolved from actual committed prefixes within ArticulationLookaheadCells;
        an unknown end at that bound rejects instead of guessing a note length. }
      const AMasks: TVoiceMasks = nil;
      const APreferences: TVoicePreferences = nil;
      const AExpression: TMusicalExpressions = nil;
      const APolicies: TInstrumentalProviderPolicies = nil;
      const AProgress: TWorkProgressCallback = nil;
      const APrebuiltHarmony: TWfcSequenceModel = nil;
      const APrebuiltAnchor: TWfcSequenceModel = nil);
    destructor Destroy; override;
    function ReadSamples(const AMaximumFrames: Integer; out ASamples: TAudioSamples;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    function ReadOutputs(const AMaximumFrames: Integer; const AOutputBuses: array of Integer;
      out ASamples: TAudioSamples; out AOutputs: TBusSampleBlocks;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    procedure Pause;
    procedure Resume;
    procedure Stop;
    { Sparse constraints apply only beyond the already planned lookahead.
      Indices: harmony0, rhythm1, then ordered pitched roles. }
    procedure IntersectFutureTokens(const AProvider: Integer; const ACell: Int64;
      const ATokens: TWfcModelTokens);
    function CopyLastFrames: TWfcMusicEnsembleFrames;
    function CopyLastDecisions: TMusicDecisionChunk;
    function CopyProductionPlan: TProductionPlan;
    function CopyPhrasePlan: TPhrasePlan;
    function CopyReplyNegotiation: TReplyNegotiationBundle;
    function CopyRecordedReplyDecisions: TReplyNegotiatedDecisions;
    function CopyRecordedPockets: TBassKitPocketDecisions;
    function CopyIntermediatePockets: TBassKitPocketDecisions;
    function RelationshipBridgeEnabled: Boolean;
    property Opening: THookPlan read FOpening;
    function CopyEvolutionReport: TWfcEvolutionReport;
    function CopyPhysicalRoleLedgers: TPhysicalRoleLedgers;
    function CopyPhysicalDrumLedger: TPhysicalDrumLedger;
    function CopyVocalScoreEvents: TVocalScoreEvents;
    function CopyVocalScoreMetadata: TVocalScoreMetadata;
    procedure SetPerformedDecisionSink(const ASink: TMusicDecisionSink);
    { Returns the exact cumulative sample frame of each bar's downbeat under
      the actual variable-tempo clock for the active plan/chapter. }
    function CopyBarStartFrames: TInt64Array;
    property Position: Int64 read GetPosition;
    property FrameCount: Int64 read GetFrameCount;
    property State: TInstrumentStreamState read GetState;
    property PlannedCells: Int64 read GetPlannedCells;
    property TotalCells: Int64 read FTotalCells;
    property PlannedSegments: Int64 read FSegments;
    property PeakVoices: Integer read GetPeakVoices;
    property PercussionHits: Int64 read FPercussionHits;
    property SubCellLeadEvents: Integer read FSubCellLeadEvents;
    { Context and voice lookahead share one provisional graph. Only the
      returned prefix advances PlannedCells; uncommitted suffixes are editable. }
    property ContextLookaheadCells: Integer read FContextLookaheadCells;
    property VoiceLookaheadCells: Integer read FVoiceLookaheadCells;
    property LastVoicePlanningCells: Integer read FLastVoicePlanningCells;
    property MaximumQueuedCells: Integer read FMaximumQueuedCells;
    property CurrentChapterIndex: Integer read FProdChapterIndex;
    property ChapterStartBar: Int64 read FProdWindowStartBar;
    property TotalBars: Int64 read FProdTotalBars;
    property EntryPlan: TEntryPlan read FEntryPlan;
    property RhythmLatticeBarsSolved: Integer read FRhythmLatticeBarsSolved;
    property RhythmLatticeLimbCollisions: Integer read FRhythmLatticeLimbCollisions;
    property RhythmLatticeBassLockedHits: Integer read FRhythmLatticeBassLockedHits;
    property RhythmLatticeShape: String read FRhythmLatticeShape;
    property DominantRhythmSubMode: TRhythmSubdivisionMode read GetDominantRhythmSubMode;
    property RhythmMeterNumerator: Integer read FLastMeterNumerator;
    property RhythmSubModeSummary: String read GetRhythmSubModeSummary;
    property HasPhysicalStringRoles: Boolean read FPhysicalAnyRole;
    property HasPhysicalDrums: Boolean read FPhysicalAnyDrum;
    property HasVocalTrack: Boolean read GetHasVocalTrack;
    property CurrentArcGain: Double read GetCurrentArcGain;
    property ArcGainTarget: Double read GetArcGainTarget;
    property PerformedCells: Int64 read FPerformedCellCount;
    constructor CreatePerformanceOnly(const AOptions: TInstrumentalStreamOptions;
      const ASampleRate: Integer; const AProduction: TProductionPlan;
      const APhrase: TPhrasePlan; const ATotalCells: Int64;
      const ADecisionSink: TMusicDecisionSink);
    procedure ReperformLogicalChunk(const AChunk: TMusicDecisionChunk;
      const AProgress: TWorkProgressCallback = nil);
  end;

{ Re-runs the real TInstrumentalMusicStream production/phrase/reply performer
  over a saved logical decision journal with updated production and phrase plans
  (zero audio synthesis, zero duplicated performer logic) so relationship edits
  preserve exact multi-tone guitar voicings, timings, bends, and varied tails. }
procedure ReperformLogicalJournalWithPlans(
  const ALogicalChunks: array of TMusicDecisionChunk;
  const ATotalCells: Int64;
  const ASampleRate: Integer;
  const AOptions: TInstrumentalStreamOptions;
  const AProduction: TProductionPlan;
  const APhrase: TPhrasePlan;
  const ADecisionSink: TMusicDecisionSink;
  const AProgress: TWorkProgressCallback = nil);

function DefaultInstrumentalStreamOptions(const AMusicFrames: Int64): TInstrumentalStreamOptions;
function InstrumentalStreamTotalCells(const AMusicFrames: Int64;
  const ASampleRate, ATicksPerQuarter, AStepTicks, ATempoMicroseconds: Integer): Int64;
{ Consolidates adaptive percussion character (7 kits) and acoustic drum voicing
  derived from TAcousticProfile, pitched instrument IDs, and optional explicit
  operator percussion kit override. }
procedure ApplyAdaptivePercussionProfile(var ADrums: TPercussionDefinitions;
  const AProfile: TAcousticProfile; const ASampleRate: Integer;
  const AHarmonyInstrumentId, ALeadInstrumentId: String;
  const APercussionKitOverride: String = '');

implementation

uses SysUtils, Math, pythian.synth,
  pythian.wfc.music,
  pythian.wfc.musical.context, pythian.wfc.instrumental.controls,
  pythian.wfc.providers, pythian.wfc.progress,
  wfc_sequence_analyze, wfc_music_arrangement;

type
  TInstrumentalDensityKind = (idkRhythm, idkContext, idkPercussion);
  { bounded memoization of public vocabulary weights, never decisions.
    Models are borrowed and immutable for the owning stream's lifetime. }
  TInstrumentalDensityProfile = class
  private
    FModel: TWfcSequenceModel;
    FKind: TInstrumentalDensityKind;
    FParts: Integer;
    FReady: array[-50..50] of Boolean;
    FPreferences: array[-50..50] of TLayerTokenPreferences;
  public
    constructor Create(const AModel: TWfcSequenceModel;
      const AKind: TInstrumentalDensityKind; const AParts: Integer);
    function Preferences(const AOffset: Integer;
      const AProgress: TWorkProgressCallback): TLayerTokenPreferences;
  end;

  TInstrumentalFormVoices = class(TWfcMusicVoicesStream)
  private
    FOwner: TInstrumentalMusicStream;
  protected
    procedure ConfigureSegment(const AIndex, AStartTick: TWfcMusicArrangementWide;
      const ACellCount: Integer; const AGraph: TGraph); override;
  public
    constructor Create(const AConfig: TWfcMusicVoicesStreamConfig;
      const AOwner: TInstrumentalMusicStream);
  end;

function Mul32Wrap(const A, B: Cardinal): Cardinal; inline;
{$IFDEF PAS2JS}
var
  ALo, AHi, BLo, BHi, LLow, LMid: Double;
begin
  ALo := A and $FFFF;
  AHi := (A shr 16) and $FFFF;
  BLo := B and $FFFF;
  BHi := (B shr 16) and $FFFF;
  LLow := ALo * BLo;
  LMid := (ALo * BHi) + (AHi * BLo);
  LLow := LLow + (LMid - Trunc(LMid / 65536.0) * 65536.0) * 65536.0;
  Result := Cardinal(Trunc(LLow - Trunc(LLow / 4294967296.0) * 4294967296.0));
end;
{$ELSE}
begin
  Result := Cardinal((QWord(A) * QWord(B)) and $FFFFFFFF);
end;
{$ENDIF}

function HashMix32(const AValue: Cardinal): Cardinal; inline;
begin
  Result := Mul32Wrap(AValue xor (AValue shr 13), 1274126177);
end;

procedure TSectionHarmony.Apply(const AStep: Integer; var AFrame: TChordFrame);
var
  I, OldCount, Velocity: Integer;
  HasBass, HasChord: Boolean;
begin
  if (Length(AFrame) < 2) or (AStep < 0) or (AStep > High(Steps)) then Exit;
  HasBass := (AFrame[0].Action <> caRest) and (Length(AFrame[0].Tones) > 0);
  HasChord := (AFrame[1].Action <> caRest) and (Length(AFrame[1].Tones) > 0);
  with Steps[AStep] do
  begin
    { Remember each position once, including gaps. A downbeat must
      never replace later changes in its own first performance. }
    if not Seen then
    begin
      Seen := True;
      if HasBass then BassPitch := AFrame[0].Tones[0].Pitch;
      if HasChord then
      begin
        SetLength(Pitches, Length(AFrame[1].Tones));
        for I := 0 to High(Pitches) do Pitches[I] := AFrame[1].Tones[I].Pitch;
      end;
      Exit;
    end;
    { Recall pitches only. The new rhythm owns attacks, rests and
      velocities. The normal transition check resolves changed ties. }
    if HasBass and (BassPitch >= 24) then AFrame[0].Tones[0].Pitch := BassPitch;
    if HasChord and (Length(Pitches) > 0) then
    begin
      Velocity := AFrame[1].Tones[0].Velocity;
      OldCount := Length(AFrame[1].Tones);
      SetLength(AFrame[1].Tones, Length(Pitches));
      for I := 0 to High(Pitches) do
      begin
        AFrame[1].Tones[I].Pitch := Pitches[I];
        if I >= OldCount then AFrame[1].Tones[I].Velocity := Max(1, Velocity - I * 3);
      end;
    end;
  end;
end;

constructor TInstrumentalDensityProfile.Create(const AModel: TWfcSequenceModel;
  const AKind: TInstrumentalDensityKind; const AParts: Integer);
begin
  inherited Create;
  FModel := AModel;
  FKind := AKind;
  FParts := AParts;
end;

function TInstrumentalDensityProfile.Preferences(const AOffset: Integer;
  const AProgress: TWorkProgressCallback): TLayerTokenPreferences;
var
  LParts: TMusicalPartControls;
  LCandidate: TLayerTokenPreferences;
  LKind: TStyleProviderVocabulary;
  LIndex: Integer;
  LBias: Integer;
begin
  if (AOffset < -50) or (AOffset > 50) then
    raise EAudio.Create('Section density offset must be -50..50');
  if not FReady[AOffset] then
  begin
    LBias := MapMusicalAffect(50, 50 + AOffset, 50).ActivityBias;
    if FKind = idkPercussion then
      LCandidate := PercussionActivityPreferences(FModel, LBias)
    else
    begin
      SetLength(LParts, FParts);
      for LIndex := 0 to High(LParts) do
      begin
        LParts[LIndex] := DefaultMusicalPartControl;
        LParts[LIndex].ActivityBias := LBias;
      end;
      LKind := spvRhythm;
      if FKind = idkContext then LKind := spvMusicalContext;
      LCandidate := SequenceActivityPreferences(FModel, LKind, LParts, AProgress);
    end;
    ReportWork(AProgress, 'instrumental_density_profile_ready', wuItems, 1, 1);
    FPreferences[AOffset] := LCandidate;
    FReady[AOffset] := True;
  end;
  { Private borrowed view. DensityRows detaches it before any caller can see it. }
  Result := FPreferences[AOffset];
end;

constructor TInstrumentalFormVoices.Create(const AConfig: TWfcMusicVoicesStreamConfig;
  const AOwner: TInstrumentalMusicStream);
begin
  inherited Create(AConfig);
  FOwner := AOwner;
end;

procedure TInstrumentalFormVoices.ConfigureSegment(
  const AIndex, AStartTick: TWfcMusicArrangementWide;
  const ACellCount: Integer; const AGraph: TGraph);
begin
  inherited ConfigureSegment(AIndex, AStartTick, ACellCount, AGraph);
  FOwner.ConfigureVoiceDensity(AStartTick, ACellCount, AGraph);
end;

function DefaultInstrumentalStreamOptions(const AMusicFrames: Int64): TInstrumentalStreamOptions;
begin
  Result := Default(TInstrumentalStreamOptions);
  Result.MusicFrames := AMusicFrames;
  Result.TicksPerQuarter := 480;
  Result.StepTicks := 240;
  Result.TempoMicroseconds := 500000;
  Result.SegmentCells := 16;
  Result.Seed := 731;
  Result.MaxBacktracks := 256;
  Result.MaxPassBacktracks := 16;
  Result.VoiceLimit := 128;
  Result.WorkLimit := 1000000;
  Result.ContextBinding := icbAllRoles;
  Result.ArticulationLookaheadCells := MaximumMusicArticulationCells;
  Result.AcousticProfile := DefaultAcousticProfile;
  Result.LearnedProduction := DefaultLearnedProductionCorpus;
  Result.LearnedMotifs := DefaultLearnedMotifBank;
  Result.OrchestrationConfig := DefaultProductionOrchestrationConfig;
  Result.CleanBusOffset := -1;
  Result.EnablePhysicalStrings := False;
  Result.EnablePhysicalDrums := False;
  Result.HasCustomDrumRig := False;
  Result.PhysicalDrumRig := DefaultPhysicalDrumRig;
  Result.PhysicalQuality := pqtStudio;
  Result.PerformanceExpressionVersion := DefaultInstrumentExpressionVersion;
end;

function InstrumentalStreamTotalCells(const AMusicFrames: Int64;
  const ASampleRate, ATicksPerQuarter, AStepTicks, ATempoMicroseconds: Integer): Int64;
var
  LMap: TTempoMap;
  LTicks, LMaximumTicks: Integer;
begin
  ValidateAudioFormat(ASampleRate, 2);
  if (ATicksPerQuarter < 1) or (AStepTicks < 1) or (ATempoMicroseconds < 1) or
    (AMusicFrames < 0) then
    raise EAudio.Create('Instrumental stream cell clock requires positive tempo/grid and nonnegative frames');
  LMap := nil;
  try
    { Bracket only the requested clock span. A map extending to High(Integer)
      ticks can overflow exact frame arithmetic for otherwise valid short plans. }
    LMaximumTicks := (High(Integer) div AStepTicks) * AStepTicks;
    LTicks := AStepTicks;
    while True do
    begin
      FreeAndNil(LMap);
      LMap := TTempoMap.Create(ATicksPerQuarter, LTicks,
        [MakeTempoChange(0, ATempoMicroseconds)]);
      if LMap.FrameAtTick(LTicks, ASampleRate) >= AMusicFrames then Break;
      if LTicks = LMaximumTicks then
        raise EAudio.Create('Requested music exceeds the supported tick extent');
      LTicks := Min(Int64(LMaximumTicks), Int64(LTicks) * 2);
    end;
    LTicks := LMap.NextGridTick(AMusicFrames, ASampleRate, AStepTicks);
    Result := LTicks div AStepTicks;
  finally
    LMap.Free;
  end;
end;

function HasAnyVoiceMask(const AMasks: TVoiceMasks): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AMasks) do
    if Length(AMasks[I]) > 0 then
      Exit(True);
  Result := False;
end;

procedure ApplyAdaptivePercussionProfile(var ADrums: TPercussionDefinitions;
  const AProfile: TAcousticProfile; const ASampleRate: Integer;
  const AHarmonyInstrumentId, ALeadInstrumentId: String;
  const APercussionKitOverride: String);
var
  LChar: TPercussionCharacter;
  LKitKey: String;
  LHasExplicit: Boolean;
  LUseLiveRockKit: Boolean;
  LBright, LSub, LSpace, LCym: Double;
  LCat: TInstrumentRecipes;
  I: Integer;
  LHarmCat, LLeadCat: TInstrumentCategory;
  LHarmFound, LLeadFound: Boolean;
  function IsJazzId(const AId: String): Boolean;
  begin
    Result := (AId = 'jazz-guitar') or (AId = 'vibraphone') or (AId = 'alto-sax') or
      (AId = 'tenor-sax') or (AId = 'soprano-sax') or (AId = 'baritone-sax') or
      (AId = 'muted-trumpet') or (AId = 'jazz-trumpet') or (AId = 'upright-bass');
  end;
  function IsOrchestralId(const AId: String): Boolean;
  begin
    Result := (AId = 'bowed-strings') or (AId = 'solo-violin') or (AId = 'pizzicato-strings') or
      (AId = 'oboe') or (AId = 'english-horn') or (AId = 'bassoon') or (AId = 'french-horn') or
      (AId = 'timpani') or (AId = 'concert-harp') or (AId = 'celesta') or (AId = 'tubular-bells') or
      (AId = 'warm-brass') or (AId = 'tuba') or (AId = 'piccolo');
  end;
begin
  if (Length(ADrums) <> 3) or (ASampleRate <= 0) then Exit;
  LKitKey := LowerCase(Trim(APercussionKitOverride));
  LHasExplicit := (LKitKey <> '') and (LKitKey <> 'auto') and
    TryParsePercussionCharacter(LKitKey, LChar);
  if (not LHasExplicit) and (not AProfile.Valid) then Exit;

  if AProfile.Valid then
  begin
    LBright := AProfile.Brightness01;
    LSub := AProfile.SubWeight01;
    LSpace := AProfile.SpaceTail01;
    LCym := AProfile.CymbalWash01;
  end
  else
  begin
    LBright := 0.50;
    LSub := 0.45;
    LSpace := 0.40;
    LCym := 0.25;
  end;

  if not LHasExplicit then
  begin
    LHarmCat := icElectronicSynth; LLeadCat := icElectronicSynth;
    LHarmFound := False; LLeadFound := False;
    LCat := BuiltInInstrumentRecipes;
    for I := 0 to High(LCat) do
    begin
      if LCat[I].Id = AHarmonyInstrumentId then begin LHarmCat := LCat[I].Category; LHarmFound := True; end;
      if LCat[I].Id = ALeadInstrumentId then begin LLeadCat := LCat[I].Category; LLeadFound := True; end;
    end;
    LUseLiveRockKit := (AProfile.TimbreFamily = atfRockGuitar) or
      ((LCym >= 0.30) and (LSub < 0.55)) or
      (AHarmonyInstrumentId = 'crunch-guitar') or
      (ALeadInstrumentId = 'fuzz-guitar');
    if (LHarmFound and (LHarmCat = icWorldIndigenous)) or
       (LLeadFound and (LLeadCat = icWorldIndigenous)) or
       (AHarmonyInstrumentId = 'powwow-drum') or (ALeadInstrumentId = 'taiko-pitched') then
      LChar := pcWorldHand
    else if IsJazzId(AHarmonyInstrumentId) or IsJazzId(ALeadInstrumentId) then
      LChar := pcBrushedJazz
    else if IsOrchestralId(AHarmonyInstrumentId) or IsOrchestralId(ALeadInstrumentId) then
      LChar := pcOrchestral
    else if LUseLiveRockKit then
      LChar := pcLiveRock
    else
      LChar := pcRichStudio;
  end;

  case LChar of
    pcLiveRock:
    begin
      ADrums[0].Settings.Character := pcLiveRock;
      ADrums[0].Settings.ToneHz := 52.0 + (1.0 - LSub) * 10.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1900.0 + LBright * 1200.0);
      ADrums[1].Settings.Character := pcLiveRock;
      ADrums[1].Settings.ToneHz := 188.0 + LBright * 38.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 3600.0 + LBright * 3800.0);
      ADrums[1].Settings.GateSeconds := 0.16 + LSpace * 0.08;
      ADrums[1].Settings.ReleaseSeconds := 0.16 + LSpace * 0.14;
      ADrums[2].Settings.Character := pcLiveRock;
      ADrums[2].Settings.GateSeconds := 0.08 + LCym * 0.06;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 5200.0 + LBright * 2600.0);
      ADrums[2].Settings.ReleaseSeconds := 0.045 + LCym * 0.04;
    end;
    pcBrushedJazz:
    begin
      ADrums[0].Settings.Character := pcBrushedJazz;
      ADrums[0].Settings.ToneHz := 54.0 + (1.0 - LSub) * 10.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1300.0 + LBright * 900.0);
      ADrums[1].Settings.Character := pcBrushedJazz;
      ADrums[1].Settings.ToneHz := 196.0 + LBright * 30.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 2800.0 + LBright * 2400.0);
      ADrums[1].Settings.GateSeconds := 0.16 + LSpace * 0.08;
      ADrums[1].Settings.ReleaseSeconds := 0.12 + LSpace * 0.10;
      ADrums[2].Settings.Character := pcBrushedJazz;
      ADrums[2].Settings.GateSeconds := 0.10 + LSpace * 0.06;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 4200.0 + LBright * 2600.0);
      ADrums[2].Settings.ReleaseSeconds := 0.055 + LSpace * 0.05;
    end;
    pcWorldHand:
    begin
      ADrums[0].Settings.Character := pcWorldHand;
      ADrums[0].Settings.ToneHz := 56.0 + (1.0 - LSub) * 14.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1650.0 + LBright * 1000.0);
      ADrums[1].Settings.Character := pcWorldHand;
      ADrums[1].Settings.ToneHz := 220.0 + LBright * 40.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 2800.0 + LBright * 2600.0);
      ADrums[1].Settings.GateSeconds := 0.15 + LSpace * 0.06;
      ADrums[1].Settings.ReleaseSeconds := 0.09 + LSpace * 0.07;
      ADrums[2].Settings.Character := pcWorldHand;
      ADrums[2].Settings.GateSeconds := 0.07 + LSpace * 0.05;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 4800.0 + LBright * 2600.0);
      ADrums[2].Settings.ReleaseSeconds := 0.035 + LSpace * 0.035;
    end;
    pcOrchestral:
    begin
      ADrums[0].Settings.Character := pcOrchestral;
      ADrums[0].Settings.ToneHz := 44.0 + (1.0 - LSub) * 10.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1100.0 + LBright * 800.0);
      ADrums[1].Settings.Character := pcOrchestral;
      ADrums[1].Settings.ToneHz := 204.0 + LBright * 26.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 3400.0 + LBright * 2800.0);
      ADrums[1].Settings.GateSeconds := 0.14 + LSpace * 0.08;
      ADrums[1].Settings.ReleaseSeconds := 0.10 + LSpace * 0.10;
      ADrums[2].Settings.Character := pcOrchestral;
      ADrums[2].Settings.GateSeconds := 0.09 + LSpace * 0.06;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 5400.0 + LBright * 3000.0);
      ADrums[2].Settings.ReleaseSeconds := 0.06 + LSpace * 0.06;
    end;
    pcAnalog808:
    begin
      ADrums[0].Settings.Character := pcAnalog808;
      ADrums[0].Settings.ToneHz := 40.0 + (1.0 - LSub) * 10.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1200.0 + LBright * 900.0);
      ADrums[0].Settings.GateSeconds := 0.24;
      ADrums[1].Settings.Character := pcAnalog808;
      ADrums[1].Settings.ToneHz := 180.0 + LBright * 24.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 3200.0 + LBright * 3400.0);
      ADrums[1].Settings.ReleaseSeconds := 0.06 + LSpace * 0.05;
      ADrums[2].Settings.Character := pcAnalog808;
      ADrums[2].Settings.GateSeconds := 0.05 + LSpace * 0.03;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 6200.0 + LBright * 2800.0);
      ADrums[2].Settings.ReleaseSeconds := 0.018 + LSpace * 0.02;
    end;
    pcStandard:
    begin
      ADrums[0].Settings.Character := pcStandard;
      ADrums[1].Settings.Character := pcStandard;
      ADrums[2].Settings.Character := pcStandard;
    end;
  else
    begin
      ADrums[0].Settings.Character := pcRichStudio;
      ADrums[0].Settings.ToneHz := 42.0 + (1.0 - LSub) * 14.0;
      ADrums[0].Settings.CutoffHz := Min(ASampleRate * 0.4, 1350.0 + LBright * 1250.0);
      ADrums[1].Settings.Character := pcRichStudio;
      ADrums[1].Settings.ToneHz := 162.0 + LBright * 48.0;
      ADrums[1].Settings.CutoffHz := Min(ASampleRate * 0.4, 2600.0 + LBright * 3200.0);
      ADrums[1].Settings.ReleaseSeconds := 0.065 + LSpace * 0.085;
      ADrums[2].Settings.Character := pcRichStudio;
      ADrums[2].Settings.GateSeconds := 0.06 + LSpace * 0.04;
      ADrums[2].Settings.CutoffHz := Min(ASampleRate * 0.4, 4600.0 + LBright * 3200.0);
      ADrums[2].Settings.ReleaseSeconds := 0.025 + LSpace * 0.025;
    end;
  end;
end;

constructor TInstrumentalMusicStream.Create(const AConfig: TWfcMusicVoicesGraphConfig;
  const ARoles: TInstrumentalRoles; const APercussion: TPercussionDefinitions;
  const AGraph: TBusGraph; const AOptions: TInstrumentalStreamOptions;
  const AContext: TWfcSequenceModel; const ADecisionSink: TMusicDecisionSink;
  const AForm: TMusicForm; const ADomainProvider: TInstrumentalDomainProvider;
  const AMasks: TVoiceMasks; const APreferences: TVoicePreferences;
  const AExpression: TMusicalExpressions;
  const APolicies: TInstrumentalProviderPolicies;
  const AProgress: TWorkProgressCallback;
  const APrebuiltHarmony: TWfcSequenceModel;
  const APrebuiltAnchor: TWfcSequenceModel);
var
  LBindings: TInstrumentStreamBindings;
  LOptions: TInstrumentStreamOptions;
  LStreamConfig: TWfcMusicVoicesStreamConfig;
  LTicks: Integer;
  LIndex: Integer;
  LMode: TRhythmSubdivisionMode;
  LStates: Int64;
  LConstraint: TWfcSequenceTokenConstraint;
  LFormKeys: TMusicDecisionTokens;
  LProvider: Integer;
  LPolicyModels: TInstrumentalPolicyModels;
  LPhraseOpts: TPhraseGraphOptions;
  LSimClock: TIncrementalTempoClock;
  LSimFrames, LPrevFrames, LStepFrames, LPrevStepFrames, LRemFrames, LSimCells: Int64;
  LStubCells, LTargetCells, LCheckFrames, LCheckLastStep: Int64;
  LFramesAtLo, LFramesAtHi, LLastStepLo, LLastStepHi: Int64;
  LSimPass, LPlayedLastBar, LPlayedBars, LBisectIter, LBarIdxSnap, LOldLastBar: Integer;
  LOrigHadFinalRitard, LLastBarFeelPinned, LHasAnyFeelPin, LSnapOk: Boolean;
  LOrigRitDelta, LLoScale, LHiScale, LMidScale: Double;
  LAlphaLo, LAlphaHi, LAlphaMid: Double;
  LSavedBars: TProductionBarPlans;
  LBaseStarts, LBaseEnds: array of Double;
  LSinkModel: TWfcSequenceModel;
  LCanSound: array of Boolean;
  LSinkChanged: Boolean;
  LS, LDst, LTokI, LSoundCount, LPrunedCount: Integer;
  LTokStr: String;

  function SimTargetFrames(const ATargetCells: Int64; out ALastStep: Int64): Int64;
  var
    LIdx: Int64;
  begin
    LSimClock.Reset;
    Result := 0;
    ALastStep := 0;
    LIdx := 0;
    while LIdx < ATargetCells do
    begin
      ALastStep := LSimClock.Advance(AOptions.StepTicks, TempoMicrosecondsAtCell(LIdx));
      Inc(Result, ALastStep);
      Inc(LIdx);
    end;
  end;

  procedure ApplyUniformAlpha(const ALastBar: Integer; const AAlpha: Double);
  var
    LB: Integer;
  begin
    for LB := 0 to ALastBar do
    begin
      FProductionPlan.Bars[LB].TempoScaleStart :=
        Max(0.88, Min(1.15, LBaseStarts[LB] * AAlpha));
      FProductionPlan.Bars[LB].TempoScaleEnd :=
        Max(0.88, Min(1.15, LBaseEnds[LB] * AAlpha));
    end;
  end;

begin
  inherited Create;
  FOwnedHarmony := APrebuiltHarmony;
  FOwnedAnchor := APrebuiltAnchor;
  if (AGraph = nil) or (Length(ARoles) < 1) or (Length(ARoles) > 6) or
    (Length(ARoles) <> Length(AConfig.Voices)) or (Length(APercussion) > 6) or
    (AOptions.SegmentCells < 1) or (AOptions.SegmentCells > 256) or
    (AOptions.StepTicks < 1) or (AOptions.MaxBacktracks < 0) or
    (AOptions.MaxBacktracks > 65536) or (AOptions.MaxPassBacktracks < 0) or
    (AOptions.MaxPassBacktracks > 1024) or
    not (AOptions.ContextBinding in [icbDrivenRole, icbAllRoles, icbChordRhythm]) then
    raise EAudio.Create('Instrumental stream needs ordered roles, bounded lookahead and search');
  FOptions := AOptions;
  if FOptions.Directions.DevelopAnswer then
  begin
    if DirectionError(FOptions.Directions) <> '' then
      raise EAudio.Create(DirectionError(FOptions.Directions));
    if FOptions.DisableLearnedGroove or FOptions.DisableLearnedMotifs then
      raise EAudio.Create('A different answer needs Learned Groove and Learned Motifs');
  end;
  if FOptions.Directions.RequireFigure then
  begin
    if not FOptions.Directions.Enabled then
      raise EAudio.Create(DirectionError(FOptions.Directions));
    if FOptions.DisableLearnedGroove or FOptions.DisableLearnedMotifs then
      raise EAudio.Create('A required rhythm needs Learned Groove and Learned Motifs');
  end;
  if FOptions.DisableLearnedMotifs then
    FOptions.LearnedMotifs := DefaultLearnedMotifBank;
  if FOptions.Directions.Enabled or (Length(FOptions.LearnedMotifs.Entrances) > 0) then
  begin
    if not FOptions.EnableProductionGraph or (Length(ARoles) < 3) then
      raise EAudio.Create('A directed guitar opening requires production with bass, harmony and lead');
    FOpening := SolveHook(FOptions.LearnedMotifs, FOptions.Directions, FOptions.Seed,
      FOptions.MatchPhraseBacking and not FOptions.DisableLearnedGroove);
    if FOpening.Enabled and (FOpening.Status <> gnsSolved) then raise EAudio.Create(FOpening.Detail);
  end
  else if FOptions.MatchPhraseBacking and not FOptions.DisableLearnedGroove and
      FOptions.EnableProductionGraph and (Length(ARoles) >= 3) and
      not FOptions.HasVocalTrack and (FOptions.VocalMode <> vmSplit) and
      (Length(FOptions.PhrasePins) = 0) and (Length(FOptions.ProductionPins) = 0) then
    FOpening := SolveHook(FOptions.LearnedMotifs, FOptions.Directions, FOptions.Seed, True);
  FContextIndex := -1;
  FLastAnchorState := -1;
  FLastRhythmState := -1;
  FLastBassState := -1;
  FLastLeadState := -1;
  FDecisionSink := ADecisionSink;
  FPerformedDecisionSink := nil;
  FPerformedCellCount := 0;
  FPerformedFrameCount := 0;
  FPerformedPrevFrame := nil;
  FDomainProvider := ADomainProvider;
  for LIndex := 0 to High(AForm) do
  begin
    FHasExpression := FHasExpression or (AForm[LIndex].EnergyOffset <> 0);
    FHasDensity := FHasDensity or (AForm[LIndex].DensityOffset <> 0);
  end;
  SetLength(FRoleNames, Length(ARoles));
  for LIndex := 0 to High(ARoles) do FRoleNames[LIndex] := ARoles[LIndex].Name;
  SetLength(FPlanningPrevious, Length(ARoles) + Length(APercussion));
  SetLength(FGatePercents, Length(FPlanningPrevious));
  SetLength(FOneShotFrames, Length(FPlanningPrevious));
  for LIndex := 0 to High(FPlanningPrevious) do
  begin
    FPlanningPrevious[LIndex] := Default(TChordVoice);
    FGatePercents[LIndex] := 100;
  end;
  FEditBaseConfig := CopyWfcMusicVoicesGraphConfig(AConfig);
  FEditContext := AContext;
  FConfig := CopyWfcMusicVoicesGraphConfig(AConfig);
  if AContext <> nil then
  begin
    FContextIndex := WfcMusicVoicesModelCount(FConfig);
    if (AOptions.ContextBinding = icbChordRhythm) and (Length(ARoles) >= 3) then
    begin
      if (FOwnedHarmony <> nil) and (FOwnedAnchor <> nil) then
        FConfig := ComposeChordRhythmGraphWithModels(FConfig, FOwnedHarmony,
          FOwnedAnchor, AProgress)
      else
        FConfig := ComposeChordRhythmGraph(FConfig, AContext, FOwnedHarmony,
          FOwnedAnchor, AProgress);
      FEditBaseConfig.HarmonyModel := FOwnedHarmony;
      FEditBaseConfig.HarmonyMode := FConfig.HarmonyMode;
      FEditContext := FOwnedAnchor;
      BuildAnchorMeta;
    end
    else
      FConfig := ComposeMusicalContextGraph(FConfig, AContext,
        AOptions.ContextBinding = icbAllRoles);
  end;
  FDefinitions := CopyPercussionDefinitions(APercussion);
  SetLength(FDrumModelIndices, Length(FDefinitions));
  for LIndex := 0 to High(FDefinitions) do
    FDrumModelIndices[LIndex] := WfcMusicVoicesModelCount(FConfig) + LIndex;
  FConfig := ComposePercussionGraph(FConfig, FDefinitions);
  FPolicies := CopyInstrumentalPolicies(APolicies);
  if (FOwnedAnchor <> nil) and (Length(FPolicies) > 0) then
    FPolicies := ProjectPoliciesForChordRhythm(FPolicies, AConfig.HarmonyModel,
      AContext, FOwnedHarmony, FOwnedAnchor, FRoleNames, AProgress);
  SetLength(FPolicyKeys, WfcMusicVoicesModelCount(FConfig));
  SetLength(LPolicyModels, Length(FPolicyKeys));
  for LProvider := 0 to High(FPolicyKeys) do
  begin
    FPolicyKeys[LProvider] := WfcMusicVoicesPassLabel(FConfig, LProvider);
    if (LProvider >= 2) and (LProvider < 2 + Length(FRoleNames)) then
      FPolicyKeys[LProvider] := FRoleNames[LProvider - 2];
    LPolicyModels[LProvider] := WfcMusicVoicesModelAt(FConfig, LProvider);
  end;
  if ((Length(AMasks) > 0) and
    (Length(AMasks) <> WfcMusicVoicesModelCount(FConfig))) or
    ((Length(APreferences) > 0) and
    (Length(APreferences) <> WfcMusicVoicesModelCount(FConfig))) then
  begin
    raise EAudio.Create('Stream controls must match every actual provider including context and drums');
  end;
  SetLength(FProviderPreferences, WfcMusicVoicesModelCount(FConfig));
  for LProvider := 0 to High(APreferences) do
  begin
    FProviderPreferences[LProvider] := Copy(APreferences[LProvider]);
  end;
  if (Length(AExpression) > 0) and
    (Length(AExpression) <> Length(ARoles) + Length(APercussion)) then
  begin
    raise EAudio.Create('Stream expression must match every performed part');
  end;
  FExpression := Copy(AExpression);
  for LIndex := 0 to High(FExpression) do
  begin
    ValidateMusicalExpression(FExpression[LIndex]);
    FGatePercents[LIndex] := FExpression[LIndex].GatePercent;
    FHasArticulation := FHasArticulation or (FGatePercents[LIndex] <> 100);
    FHasExpression := FHasExpression or (FExpression[LIndex].VelocityPercent <> 100) or
      (FGatePercents[LIndex] <> 100);
  end;
  if FHasArticulation and ((FOptions.ArticulationLookaheadCells < FOptions.SegmentCells) or
    (FOptions.ArticulationLookaheadCells <> Trunc(FOptions.ArticulationLookaheadCells)) or
    (FOptions.ArticulationLookaheadCells > MaximumMusicArticulationCells)) then
    raise EAudio.Create('Shortened notes need one prefix through512 committed lookahead cells');
  FClock := TIncrementalTempoClock.Create(AOptions.TicksPerQuarter, AGraph.SampleRate);
  if FClock.Advance(AOptions.StepTicks, AOptions.TempoMicroseconds) < 1 then
    raise EAudio.Create('Musical stream cells must span at least one sample frame');
  FClock.Reset;
  FTotalCells := InstrumentalStreamTotalCells(AOptions.MusicFrames, AGraph.SampleRate,
    AOptions.TicksPerQuarter, AOptions.StepTicks, AOptions.TempoMicroseconds);
  LTicks := FTotalCells * AOptions.StepTicks;
  if Length(FPolicies) > 0 then
    ValidateInstrumentalPolicies(FPolicies, FPolicyKeys, LPolicyModels, FTotalCells,
      FOptions.TicksPerQuarter, FOptions.StepTicks, AProgress);
  if Length(AForm) > 0 then
  begin
    SetLength(LFormKeys, 2 + Length(ARoles) + Length(APercussion));
    LFormKeys[0] := 'harmony';
    LFormKeys[1] := 'rhythm';
    for LIndex := 0 to High(ARoles) do LFormKeys[LIndex + 2] := ARoles[LIndex].Name;
    for LIndex := 0 to High(APercussion) do
      LFormKeys[LIndex + 2 + Length(ARoles)] := APercussion[LIndex].Name;
    FForm := TMusicFormCursor.Create(AForm, LFormKeys);
    if FForm.TotalCells <> FTotalCells then
      raise EAudio.Create('Musical form must span the requested cell clock exactly');
    FOptions.SegmentCells := MusicFormLookahead(AForm, AOptions.SegmentCells);
  end;
  FHasAutoArc := (FOwnedAnchor <> nil) and (FForm = nil) and (FTotalCells >= 128);
  FProductionPlan := Default(TProductionPlan);
  FLastBassPitch := -1;
  FLastPlayedBassWasAttack := False;
  FLastPlayedSnareMask := 0;
  FLastLeadPitch := -1;
  FBarAnchorRoot := -1;
  FSharedRoot := -1;
  FBarAnchorMajor := False;
  FLastChordPitches := nil;
  FPendingSubCount := 0;
  FPendingSubIdx := 0;
  FChordReleaseFrame := 0;
  FChordTail := Default(TPendingSubEvent);
  for LIndex := 0 to 2 do
    FPendingSubEvents[LIndex] := Default(TPendingSubEvent);
  for LMode := Low(TRhythmSubdivisionMode) to High(TRhythmSubdivisionMode) do
    FRhythmSubModeCounts[LMode] := 0;
  FLastSubMode := rsmStraight8;
  FArcGain := nil;
  FLastMeterNumerator := 4;
  FBarStartFrames := nil;
  FSimulatingTempo := False;
  FProductionPlan := Default(TProductionPlan);
  FPhrasePlan := Default(TPhrasePlan);
  FHasLearnedKick := False;
  FHasLearnedSnare := False;
  FHasLearnedHat := False;
  for LIndex := 0 to High(APercussion) do
    if APercussion[LIndex].Enabled and (APercussion[LIndex].Model <> nil) then
      for LProvider := 0 to APercussion[LIndex].Model.PublicTokenCount - 1 do
        if APercussion[LIndex].Model.PublicTokenAt(LProvider) <> 'rest' then
        begin
          if LIndex = 0 then FHasLearnedKick := True
          else if LIndex = 1 then FHasLearnedSnare := True
          else if LIndex = 2 then FHasLearnedHat := True;
          Break;
        end;
  FDrumBarCachedIdx := -1;
  FLastRhythmBar := Default(TRhythmBarSolution);
  FRhythmLatticeBarsSolved := 0;
  FRhythmLatticeLimbCollisions := 0;
  FRhythmLatticeBassLockedHits := 0;
  FRhythmLatticeShape := '8x4 (2D WFC: bass<->kick<->snare/tom<->hat)';
  for LIndex := 0 to 2 do
  begin
    FMaxDrumStepProb[LIndex] := 0.0;
    FMeanDrumStepProb[LIndex] := 0.0;
    FMinDrumStepVel[LIndex] := 1.0;
    FMaxDrumStepVel[LIndex] := 0.0;
    for LProvider := 0 to 7 do
    begin
      FDrumBarStepVel[LIndex, LProvider] := 0;
      FDrumBarStepPitch[LIndex, LProvider] := 0;
      FDrumBarSubVel[LIndex, LProvider] := 0;
      FDrumBarSubPitch[LIndex, LProvider] := 0;
    end;
  end;
  FMaxBassStepProb := 0.0;
  FMaxChordStepProb := 0.0;
  if FOptions.LearnedProduction.Valid and FOptions.LearnedProduction.HasLearnedGroove then
  begin
    for LProvider := 0 to 7 do
    begin
      if FOptions.LearnedProduction.BassStepProb[LProvider] > FMaxBassStepProb then
        FMaxBassStepProb := FOptions.LearnedProduction.BassStepProb[LProvider];
      if FOptions.LearnedProduction.ChordStepProb[LProvider] > FMaxChordStepProb then
        FMaxChordStepProb := FOptions.LearnedProduction.ChordStepProb[LProvider];
      for LIndex := 0 to 2 do
      begin
        FMeanDrumStepProb[LIndex] := FMeanDrumStepProb[LIndex] +
          FOptions.LearnedProduction.DrumStepProb[LIndex, LProvider] * 0.125;
        if FOptions.LearnedProduction.DrumStepProb[LIndex, LProvider] > FMaxDrumStepProb[LIndex] then
          FMaxDrumStepProb[LIndex] := FOptions.LearnedProduction.DrumStepProb[LIndex, LProvider];
        if FOptions.LearnedProduction.DrumStepProb[LIndex, LProvider] > 0.02 then
        begin
          if FOptions.LearnedProduction.DrumStepVel[LIndex, LProvider] < FMinDrumStepVel[LIndex] then
            FMinDrumStepVel[LIndex] := FOptions.LearnedProduction.DrumStepVel[LIndex, LProvider];
          if FOptions.LearnedProduction.DrumStepVel[LIndex, LProvider] > FMaxDrumStepVel[LIndex] then
            FMaxDrumStepVel[LIndex] := FOptions.LearnedProduction.DrumStepVel[LIndex, LProvider];
        end;
      end;
    end;
    for LIndex := 0 to 2 do
      if FMinDrumStepVel[LIndex] > FMaxDrumStepVel[LIndex] then
        FMinDrumStepVel[LIndex] := 0.0;
  end;
  FProdWindowStartBar := 0;
  FProdChapterLen := 64;
  FProdChapterIndex := 0;
  FProdTotalBars := Max(Int64(1), (FTotalCells + 7) div 8);
  if (FOptions.EvolutionSteps > 0) and (FProdTotalBars > FProdChapterLen) and (FProdTotalBars <= 128) then
    FProdChapterLen := Integer(FProdTotalBars);
  FAllowVariableTempo := (FForm = nil) and (Length(FPolicies) = 0) and
    (not HasAnyVoiceMask(AMasks)) and (not FOptions.PinFlatTempoMap);
  if FOptions.EnableProductionGraph then
  begin
    LProvider := Integer(Min(FProdTotalBars, Int64(FProdChapterLen)));
    if FOptions.OrchestrationConfig.Enabled then
      FProductionPlan := SolveWfcProductionPlan(
        LProvider,
        FOptions.AcousticProfile, FOptions.Seed, FOptions.ProductionPins,
        FOptions.LearnedProduction, FOptions.OrchestrationConfig)
    else
      FProductionPlan := SolveWfcProductionPlan(
        LProvider,
        FOptions.AcousticProfile, FOptions.Seed, FOptions.ProductionPins,
        FOptions.LearnedProduction);
    if FProductionPlan.Solved and FOptions.PinFlatTempoMap then
    begin
      for LIndex := 0 to High(FProductionPlan.Bars) do
      begin
        FProductionPlan.Bars[LIndex].TempoScaleStart := 1.0;
        FProductionPlan.Bars[LIndex].TempoScaleEnd := 1.0;
      end;
      FProductionPlan.MinTempoScale := 1.0;
      FProductionPlan.MaxTempoScale := 1.0;
      FProductionPlan.HasTempoVariation := False;
    end;
    if FProductionPlan.Solved then
    begin
      if FAllowVariableTempo and (FProdTotalBars <= FProdChapterLen) and
         (FProductionPlan.HasTempoVariation or
          ((FProdTotalBars >= 4) and ((FTotalCells mod 8) <> 0))) then
      begin
        { Simulate the exact variable-tempo clock across the solved bar plan so
          FTotalCells matches MusicFrames to the single sample frame with zero drift.
          Also align the solved bar count & final-bar feel_ritard onto the actual
          played last bar and absorb any tiny (<45%) chopped final fragment cell. }
        LOrigHadFinalRitard := (Length(FProductionPlan.Bars) > 0) and
          (FProductionPlan.Bars[High(FProductionPlan.Bars)].Feel = pfkRitard);
        LOrigRitDelta := 0.045;
        if LOrigHadFinalRitard then
          LOrigRitDelta := Max(0.045,
            FProductionPlan.Bars[High(FProductionPlan.Bars)].TempoScaleStart -
            FProductionPlan.Bars[High(FProductionPlan.Bars)].TempoScaleEnd);
        FSimulatingTempo := True;
        LSimClock := TIncrementalTempoClock.Create(AOptions.TicksPerQuarter, AGraph.SampleRate);
        try
          for LSimPass := 0 to 1 do
          begin
            LSimClock.Reset;
            LSimFrames := 0;
            LPrevFrames := 0;
            LStepFrames := 0;
            LPrevStepFrames := 0;
            LSimCells := 0;
            while LSimFrames < AOptions.MusicFrames do
            begin
              LPrevFrames := LSimFrames;
              LPrevStepFrames := LStepFrames;
              LStepFrames := LSimClock.Advance(AOptions.StepTicks, TempoMicrosecondsAtCell(LSimCells));
              Inc(LSimFrames, LStepFrames);
              Inc(LSimCells);
            end;
            if (LSimCells > 1) and (LStepFrames > 0) and (LPrevStepFrames > 0) then
            begin
              LRemFrames := AOptions.MusicFrames - LPrevFrames;
              if (LRemFrames > 0) and (LRemFrames < (LStepFrames * 45) div 100) and
                 (LRemFrames < LPrevStepFrames) then
                Dec(LSimCells);
            end;
            { Bounded musical whole-bar ending alignment:
              1) First try an imperceptible uniform global tempo micro-trim
                 alpha in [0.965, 1.035] across all unpinned bars (exact relative
                 feel contrast, maxJump = 0.0000, zero artificial last-bar slam).
              2) Only if LOrigHadFinalRitard or tiny residual (<= 3%) remains,
                 apply a bounded final-bar ritard with hard floor >= 0.88. }
            LStubCells := LSimCells mod 8;
            LTargetCells := 0;
            if (LSimCells > 8) and (LStubCells >= 1) and (LStubCells <= 3) then
              LTargetCells := LSimCells - LStubCells
            else if (LSimCells > 8) and (LStubCells >= 5) and (LStubCells <= 7) then
              LTargetCells := LSimCells + (8 - LStubCells)
            else if (LSimCells >= 116) and (LStubCells = 4) then
              LTargetCells := LSimCells - 4;

            if LTargetCells >= 8 then
            begin
              LPlayedBars := Integer(LTargetCells div 8);
              LPlayedLastBar := LPlayedBars - 1;
              LHasAnyFeelPin := False;
              for LIndex := 0 to High(FOptions.ProductionPins) do
                if (FOptions.ProductionPins[LIndex].BarIndex >= 0) and
                   (FOptions.ProductionPins[LIndex].BarIndex <= Max(LPlayedLastBar, High(FProductionPlan.Bars))) and
                   (FOptions.ProductionPins[LIndex].FeelToken <> '') then
                begin
                  LHasAnyFeelPin := True;
                  Break;
                end;
              if (not LHasAnyFeelPin) and (LPlayedLastBar >= 1) and
                 (LPlayedBars <= FProdChapterLen) and
                 (LPlayedBars <= Length(FProductionPlan.Bars) + 1) then
              begin
                LSavedBars := Copy(FProductionPlan.Bars);
                if LPlayedBars < Length(FProductionPlan.Bars) then
                  SetLength(FProductionPlan.Bars, LPlayedBars)
                else if LPlayedBars = Length(FProductionPlan.Bars) + 1 then
                begin
                  LOldLastBar := High(FProductionPlan.Bars);
                  SetLength(FProductionPlan.Bars, LPlayedBars);
                  FProductionPlan.Bars[LPlayedLastBar] := FProductionPlan.Bars[LOldLastBar];
                  FProductionPlan.Bars[LPlayedLastBar].BarIndex := LPlayedLastBar;
                  if (FProductionPlan.Bars[LOldLastBar].Feel = pfkRitard) and (LOldLastBar >= 1) then
                  begin
                    FProductionPlan.Bars[LOldLastBar].Feel := FProductionPlan.Bars[LOldLastBar - 1].Feel;
                    FProductionPlan.Bars[LOldLastBar].FeelToken := FProductionPlan.Bars[LOldLastBar - 1].FeelToken;
                    FProductionPlan.Bars[LOldLastBar].TempoScaleStart := FProductionPlan.Bars[LOldLastBar - 1].TempoScaleEnd;
                    FProductionPlan.Bars[LOldLastBar].TempoScaleEnd := FProductionPlan.Bars[LOldLastBar - 1].TempoScaleEnd;
                    FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart := FProductionPlan.Bars[LOldLastBar].TempoScaleEnd;
                  end;
                end;
                FProductionPlan.BarCount := Length(FProductionPlan.Bars);
                if LOrigHadFinalRitard and (FProductionPlan.Bars[LPlayedLastBar].Feel <> pfkRitard) then
                begin
                  FProductionPlan.Bars[LPlayedLastBar].Feel := pfkRitard;
                  FProductionPlan.Bars[LPlayedLastBar].FeelToken := ProductionFeelToken(pfkRitard);
                  FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart :=
                    FProductionPlan.Bars[LPlayedLastBar - 1].TempoScaleEnd;
                  FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd :=
                    Max(0.88, FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart - Min(0.09, LOrigRitDelta));
                end
                else if FProductionPlan.Bars[LPlayedLastBar].Feel = pfkRitard then
                  FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd :=
                    Max(0.88, FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd);

                SetLength(LBaseStarts, LPlayedBars);
                SetLength(LBaseEnds, LPlayedBars);
                for LBarIdxSnap := 0 to LPlayedLastBar do
                begin
                  LBaseStarts[LBarIdxSnap] := FProductionPlan.Bars[LBarIdxSnap].TempoScaleStart;
                  LBaseEnds[LBarIdxSnap] := FProductionPlan.Bars[LBarIdxSnap].TempoScaleEnd;
                end;

                LSnapOk := False;
                LAlphaLo := 0.965;
                LAlphaHi := 1.035;
                ApplyUniformAlpha(LPlayedLastBar, LAlphaLo);
                LFramesAtLo := SimTargetFrames(LTargetCells, LLastStepLo);
                ApplyUniformAlpha(LPlayedLastBar, LAlphaHi);
                LFramesAtHi := SimTargetFrames(LTargetCells, LLastStepHi);

                if (LFramesAtLo >= AOptions.MusicFrames) and (LFramesAtHi <= AOptions.MusicFrames) then
                begin
                  for LBisectIter := 0 to 23 do
                  begin
                    LAlphaMid := 0.5 * (LAlphaLo + LAlphaHi);
                    ApplyUniformAlpha(LPlayedLastBar, LAlphaMid);
                    LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                    if LCheckFrames > AOptions.MusicFrames then
                      LAlphaLo := LAlphaMid
                    else
                      LAlphaHi := LAlphaMid;
                  end;
                  ApplyUniformAlpha(LPlayedLastBar, LAlphaHi);
                  LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                  if (LCheckLastStep > 0) and (AOptions.MusicFrames - LCheckFrames >= LCheckLastStep) then
                  begin
                    ApplyUniformAlpha(LPlayedLastBar, LAlphaLo);
                    LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                  end;
                  LSnapOk := (LCheckFrames >= AOptions.MusicFrames) or
                    ((LCheckLastStep > 0) and (AOptions.MusicFrames - LCheckFrames < LCheckLastStep));
                end
                else if (LFramesAtLo < AOptions.MusicFrames) and (LLastStepLo > 0) and
                        (AOptions.MusicFrames - LFramesAtLo < LLastStepLo) then
                begin
                  ApplyUniformAlpha(LPlayedLastBar, LAlphaLo);
                  LSnapOk := True;
                end
                else if (LFramesAtHi > AOptions.MusicFrames) and (LLastStepHi > 0) and
                        (LFramesAtHi - LLastStepHi < AOptions.MusicFrames) and
                        ((AOptions.MusicFrames - (LFramesAtHi - LLastStepHi)) >= (LLastStepHi * 55) div 100) then
                begin
                  ApplyUniformAlpha(LPlayedLastBar, LAlphaHi);
                  LSnapOk := True;
                end;

                { Step 2: Bounded final-bar ritard ONLY if naturally present or
                  tiny residual (<= 3%) remains, with hard musical floor >= 0.88. }
                if (not LSnapOk) and (LFramesAtLo < AOptions.MusicFrames) and
                   (LOrigHadFinalRitard or
                    ((AOptions.MusicFrames - LFramesAtLo) <= (AOptions.MusicFrames * 3) div 100)) then
                begin
                  ApplyUniformAlpha(LPlayedLastBar, 0.965);
                  LHiScale := FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart;
                  LLoScale := Max(0.88, LHiScale - 0.09);
                  if LLoScale < LHiScale - 0.005 then
                  begin
                    FProductionPlan.Bars[LPlayedLastBar].Feel := pfkRitard;
                    FProductionPlan.Bars[LPlayedLastBar].FeelToken := ProductionFeelToken(pfkRitard);
                    FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd := LLoScale;
                    LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                    if (LCheckFrames >= AOptions.MusicFrames) or
                       ((LCheckLastStep > 0) and (AOptions.MusicFrames - LCheckFrames < LCheckLastStep)) then
                    begin
                      if LCheckFrames >= AOptions.MusicFrames then
                      begin
                        for LBisectIter := 0 to 23 do
                        begin
                          LMidScale := 0.5 * (LLoScale + LHiScale);
                          FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd := LMidScale;
                          LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                          if LCheckFrames > AOptions.MusicFrames then
                            LLoScale := LMidScale
                          else
                            LHiScale := LMidScale;
                        end;
                        FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd := LHiScale;
                        LCheckFrames := SimTargetFrames(LTargetCells, LCheckLastStep);
                        if (LCheckLastStep > 0) and (AOptions.MusicFrames - LCheckFrames >= LCheckLastStep) then
                          FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd := LLoScale;
                      end;
                      LSnapOk := True;
                    end;
                  end;
                end;

                if LSnapOk then
                begin
                  FTotalCells := LTargetCells;
                  RebuildProductionPlanSummaries;
                  LProvider := FProductionPlan.BarCount;
                  Break;
                end
                else
                begin
                  FProductionPlan.Bars := LSavedBars;
                  FProductionPlan.BarCount := Length(FProductionPlan.Bars);
                end;
              end;
            end;
            FTotalCells := Max(Int64(1), LSimCells);
            LPlayedLastBar := Max(0, Integer((FTotalCells - 1) div 8));
            LPlayedBars := LPlayedLastBar + 1;
            if (LSimPass = 0) and (LPlayedBars < FProductionPlan.BarCount) then
            begin
              LLastBarFeelPinned := False;
              for LIndex := 0 to High(FOptions.ProductionPins) do
                if (FOptions.ProductionPins[LIndex].BarIndex = LPlayedLastBar) and
                   (FOptions.ProductionPins[LIndex].FeelToken <> '') then
                begin
                  LLastBarFeelPinned := True;
                  Break;
                end;
              SetLength(FProductionPlan.Bars, LPlayedBars);
              FProductionPlan.BarCount := LPlayedBars;
              if LOrigHadFinalRitard and (LPlayedLastBar >= 1) and
                 (not LLastBarFeelPinned) and
                 (FProductionPlan.Bars[LPlayedLastBar].Feel <> pfkRitard) then
              begin
                FProductionPlan.Bars[LPlayedLastBar].Feel := pfkRitard;
                FProductionPlan.Bars[LPlayedLastBar].FeelToken := ProductionFeelToken(pfkRitard);
                FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart :=
                  FProductionPlan.Bars[LPlayedLastBar - 1].TempoScaleEnd;
                FProductionPlan.Bars[LPlayedLastBar].TempoScaleEnd :=
                  Max(0.88, FProductionPlan.Bars[LPlayedLastBar].TempoScaleStart - Min(0.09, LOrigRitDelta));
              end;
              RebuildProductionPlanSummaries;
              LProvider := FProductionPlan.BarCount;
              Continue;
            end;
            Break;
          end;
          FProdTotalBars := Max(Int64(1), (FTotalCells + 7) div 8);
          LTicks := Integer(Min(Int64(High(Integer)), FTotalCells * Int64(AOptions.StepTicks)));
        finally
          LSimClock.Free;
          FSimulatingTempo := False;
        end;
      end;
      ComputeChapterBarStartFrames(AGraph.SampleRate, 0);
      { Resolve a separate entrance once, on the final bar clock. Never
        conceal an explicit opening, pinned phrase or pinned production. }
      if (Length(ARoles) = 3) and not FOpening.Enabled and not FOptions.HasVocalTrack and
         (FOptions.VocalMode <> vmSplit) and not FOptions.DisableLearnedGroove and
         not FOptions.DisableLearnedEntries and not FOptions.DisabledParts[1] and
         (Length(FOptions.ProductionPins) = 0) and (Length(FOptions.PhrasePins) = 0) and
         (FProdTotalBars <= Length(FProductionPlan.Bars)) then
        FEntryPlan := SolveEntryPlan(FOptions.LearnedProduction.EntryCues, FProdTotalBars, FOptions.Seed);
      LPhraseOpts := DefaultPhraseGraphOptions(LProvider, FOptions.Seed, FOptions.AcousticProfile, FProductionPlan);
      LPhraseOpts.LearnedMotifs := CopyLearnedMotifBank(FOptions.LearnedMotifs);
      LPhraseOpts.TwoBarPockets := FOptions.LearnedProduction.TwoBarPockets;
      LPhraseOpts.Pins := FOptions.PhrasePins;
      if FOpening.AutomaticFigure and ((FOpening.Status <> gnsSolved) or
         (FTotalCells < 16 + FOpening.PhraseEnd)) then FOpening := Default(THookPlan);
      LPhraseOpts.Opening := FOpening;
      LPhraseOpts.TotalCells := FTotalCells;
      if FOpening.Enabled and (FTotalCells < FOpening.PhraseEnd) then
        raise EAudio.Create('The guitar phrase exceeds the take. Shorten the phrase or extend the take.');
      LPhraseOpts.HasVocalTrack := FOptions.HasVocalTrack or (FOptions.VocalMode = vmSplit);
      LPhraseOpts.VocalMotifCount := Length(FOptions.LearnedVocalMotifs.Motifs);
      FPhrasePlan := SolvePhrasePlan(LPhraseOpts);
      if FOpening.AutomaticFigure and not FPhrasePlan.Solved then
      begin
        FOpening := Default(THookPlan);
        LPhraseOpts.Opening := FOpening;
        FPhrasePlan := SolvePhrasePlan(LPhraseOpts);
      end;
      if FOpening.Enabled and not FPhrasePlan.Solved then
      begin
        if FPhrasePlan.SearchStatus = gssBacktrackLimit then
          raise EAudio.Create('Opening phrase search reached its backtrack limit');
        raise EAudio.Create('Opening guitar conflicts with the phrase graph');
      end;
      EmitRelationshipTrace('initial_production', 0, 0);
      CoupleProductionPlanToSolvedPhrase(LProvider, FOptions.Seed,
        FOptions.ProductionPins, FOptions.OrchestrationConfig, FOptions.OrchestrationConfig.Enabled, 0);
      EmitRelationshipTrace('couple_refine', 0, 0);
      ComputeChapterBarStartFrames(AGraph.SampleRate, 0);
      LPhraseOpts.CompleteBackingCells := FCompleteBackingCells;
      FitPhraseBacking(LPhraseOpts, 0, LProvider, FOptions.Seed,
        FOptions.ProductionPins, FOptions.OrchestrationConfig, FOptions.OrchestrationConfig.Enabled);
      RecordChapterBassKitPockets(0);
      EmitRelationshipTrace('fit_backing', 0, 0);
      PlanMotifReplies(0);
      EmitRelationshipTrace('plan_motif_replies', 0, 0);
      BuildMotifTemplates;
    end;
    SetLength(FLastPerformedFrame, Length(ARoles) + Length(APercussion));
    for LIndex := 0 to High(FLastPerformedFrame) do
    begin
      FLastPerformedFrame[LIndex].Action := caRest;
      FLastPerformedFrame[LIndex].Tones := nil;
    end;
    if FProductionPlan.Solved and (FForm = nil) then
    begin
      FHasExpression := True;
      FHasDensity := True;
    end;
  end;
  if FHasAutoArc then
  begin
    FHasExpression := True;
    FHasDensity := True;
  end;
  LStates := 0;
  SetLength(FContinuations, WfcMusicVoicesModelCount(FConfig));
  FHasFiniteContinuation := False;
  for LIndex := 0 to WfcMusicVoicesModelCount(FConfig) - 1 do
  begin
    Inc(LStates, WfcMusicVoicesModelAt(FConfig, LIndex).StateCount);
    FContinuations[LIndex] := AnalyzeSequenceContinuation(WfcMusicVoicesModelAt(FConfig, LIndex));
    for LProvider := 0 to High(FContinuations[LIndex]) do
      if FContinuations[LIndex][LProvider] >= 0 then
      begin
        FHasFiniteContinuation := True;
        Break;
      end;
  end;
  { Universal absorbing-silence-sink pruning: if a source clip ends in trailing
    silence, order-2 WFC can learn an all-rest self-loop with zero outgoing
    transitions back to any sounding chord (continuation = -1 because of the
    self-loop!). Backwards-BFS from sounding states marks pure silence sinks
    as dead-ends (0) so mid-song musical rests stay intact while eternal
    silence black-holes become mathematically impossible across all styles. }
  if (FOwnedAnchor <> nil) and (FContextIndex >= 0) and (FContextIndex < Length(FContinuations)) then
  begin
    LSinkModel := FOwnedAnchor;
    SetLength(LCanSound, LSinkModel.StateCount);
    LSoundCount := 0;
    for LS := 0 to LSinkModel.StateCount - 1 do
    begin
      LTokI := LSinkModel.StateEmittedTokenIndexAt(LS);
      LCanSound[LS] := (LTokI >= 0) and (LTokI < Length(FAnchorMeta)) and
        (FAnchorMeta[LTokI].ChordKey <> '');
      if LCanSound[LS] then Inc(LSoundCount);
    end;
    if (LSoundCount > 0) and (LSoundCount < LSinkModel.StateCount) then
    begin
      repeat
        LSinkChanged := False;
        for LS := 0 to LSinkModel.StateCount - 1 do
        begin
          if LCanSound[LS] then Continue;
          for LDst := 0 to LSinkModel.StateCount - 1 do
            if LCanSound[LDst] and LSinkModel.StatesCompatible(LS, LDst) then
            begin
              LCanSound[LS] := True;
              LSinkChanged := True;
              Break;
            end;
        end;
      until not LSinkChanged;
      LPrunedCount := 0;
      for LS := 0 to LSinkModel.StateCount - 1 do
        if not LCanSound[LS] then
        begin
          FContinuations[FContextIndex][LS] := 0;
          Inc(LPrunedCount);
        end;
      if LPrunedCount > 0 then
        FHasFiniteContinuation := True;
    end;
  end;
  if Length(FContinuations) > 0 then
  begin
    LSinkModel := WfcMusicVoicesModelAt(FConfig, 0);
    SetLength(LCanSound, LSinkModel.StateCount);
    LSoundCount := 0;
    for LS := 0 to LSinkModel.StateCount - 1 do
    begin
      LTokStr := LSinkModel.ProjectStateToken(LS);
      LCanSound[LS] := (LTokStr <> '') and (LTokStr <> 'rest') and
        (Copy(LTokStr, Max(1, Length(LTokStr) - 1), 2) <> ':0');
      if LCanSound[LS] then Inc(LSoundCount);
    end;
    if (LSoundCount > 0) and (LSoundCount < LSinkModel.StateCount) then
    begin
      repeat
        LSinkChanged := False;
        for LS := 0 to LSinkModel.StateCount - 1 do
        begin
          if LCanSound[LS] then Continue;
          for LDst := 0 to LSinkModel.StateCount - 1 do
            if LCanSound[LDst] and LSinkModel.StatesCompatible(LS, LDst) then
            begin
              LCanSound[LS] := True;
              LSinkChanged := True;
              Break;
            end;
        end;
      until not LSinkChanged;
      LPrunedCount := 0;
      for LS := 0 to LSinkModel.StateCount - 1 do
        if not LCanSound[LS] then
        begin
          FContinuations[0][LS] := 0;
          Inc(LPrunedCount);
        end;
      if LPrunedCount > 0 then
        FHasFiniteContinuation := True;
    end;
  end;
  if LStates * FOptions.SegmentCells > MaximumLayerStateCells then
    raise EAudio.Create('Instrumental lookahead exceeds its explicit state-cell budget');
  FVoiceLookaheadCells := FOptions.SegmentCells;
  if (FForm <> nil) or (Length(FPolicies) > 0) then
  begin
    FVoiceLookaheadCells := Min(MaximumMusicDecisionCells, MaximumLayerStateCells div LStates);
    FVoiceLookaheadCells := (FVoiceLookaheadCells div FOptions.SegmentCells) * FOptions.SegmentCells;
  end
  else if (FOwnedAnchor <> nil) and (LStates > 0) then
  begin
    { Plan 4 cells (two beats) beyond the committed segment so decoupled
      anchor/rhythm/bass/lead states never commit an Order-2 boundary whose
      next step is jointly unsatisfiable. }
    FVoiceLookaheadCells := Max(FOptions.SegmentCells,
      Min(FOptions.SegmentCells + 4,
        Min(MaximumMusicDecisionCells, MaximumLayerStateCells div LStates)));
  end
  else if (FOwnedAnchor = nil) and
    (FHasFiniteContinuation or (FOptions.MaxSingleHarmonySharePercent > 0)) and (LStates > 0) then
  begin
    { Plan up to 2x segment lookahead when a non-quotient model has finite
      end-of-window tails or an active harmony-progression quota. }
    FVoiceLookaheadCells := Min(FOptions.SegmentCells * 2,
      Min(MaximumMusicDecisionCells, MaximumLayerStateCells div LStates));
    FVoiceLookaheadCells := Max(FOptions.SegmentCells,
      (FVoiceLookaheadCells div FOptions.SegmentCells) * FOptions.SegmentCells);
  end;
  FContextLookaheadCells := FVoiceLookaheadCells;
  LStreamConfig := DefaultWfcMusicVoicesStreamConfig(FConfig, AOptions.StepTicks,
    LTicks, AOptions.Seed);
  LStreamConfig.SegmentCellCount := FOptions.SegmentCells;
  LStreamConfig.PrepareProjectedDomains := True;
  LStreamConfig.LookaheadCellCount := FVoiceLookaheadCells;
  LStreamConfig.Search.SolveOptions.MaxBacktracks := AOptions.MaxBacktracks;
  LStreamConfig.Search.MaxPassBacktracks := AOptions.MaxPassBacktracks;
  if FOwnedAnchor <> nil then
  begin
    { Decoupled bass and lead negotiate freely against the chord-rhythm anchor;
      provide headroom for cross-pass backtracking without narrowing domains. }
    LStreamConfig.Search.SolveOptions.MaxBacktracks := Max(AOptions.MaxBacktracks, 512);
    LStreamConfig.Search.MaxPassBacktracks := Max(AOptions.MaxPassBacktracks, 64);
  end;
  FVoices := TInstrumentalFormVoices.Create(LStreamConfig, Self);
  for LProvider := 0 to High(AMasks) do
  begin
    ValidateSequenceTokenConstraints(WfcMusicVoicesModelAt(FConfig, LProvider),
      FTotalCells, AMasks[LProvider]);
    for LConstraint in AMasks[LProvider] do
    begin
      FVoices.IntersectAllowedTokens(LProvider, LConstraint.Position,
        LConstraint.AllowedTokens);
    end;
  end;
  if FHasDensity then
  begin
    SetLength(FDensityProfiles, 2 + Length(APercussion));
    if (AContext <> nil) and (FOwnedAnchor = nil) then
      FDensityProfiles[0] := TInstrumentalDensityProfile.Create(AContext, idkContext,
        Length(ARoles))
    else
      FDensityProfiles[1] := TInstrumentalDensityProfile.Create(FConfig.RhythmModel,
        idkRhythm, Length(ARoles));
    for LIndex := 0 to High(APercussion) do
      FDensityProfiles[LIndex + 2] := TInstrumentalDensityProfile.Create(
        APercussion[LIndex].Model, idkPercussion, 0);
  end;
  SetLength(FDrums, Length(APercussion));
  LBindings := nil;
  SetLength(LBindings, Length(ARoles) + Length(APercussion));
  FGraph := AGraph;
  SetLength(FRoleOrigInst, Length(ARoles));
  SetLength(FRoleOrigBus, Length(ARoles));
  for LIndex := 0 to High(ARoles) do
  begin
    if ARoles[LIndex].IsPercussion then raise EAudio.Create('Pitched role cannot use drum binding');
    LBindings[LIndex].Instrument := ARoles[LIndex].Instrument;
    LBindings[LIndex].Bus := ARoles[LIndex].OutputBus;
    LBindings[LIndex].MaximumTones := 128;
    FRoleOrigInst[LIndex] := ARoles[LIndex].Instrument;
    FRoleOrigBus[LIndex] := ARoles[LIndex].OutputBus;
  end;
  FAppliedBarOrch := -1;
  FCurrentRoleIds[0] := FOptions.OrchestrationConfig.DefaultBassId;
  FCurrentRoleIds[1] := FOptions.OrchestrationConfig.DefaultHarmId;
  FCurrentRoleIds[2] := FOptions.OrchestrationConfig.DefaultLeadId;
  InitPhysicalRoleLedgers(FPhysicalLedgers);
  FPhysicalAnyRole := False;
  InitPhysicalDrumLedger(FPhysicalDrumLedger, FOptions.OrchestrationConfig.DefaultKit);
  FPhysicalDrumLedger.HasCustomRig := FOptions.HasCustomDrumRig;
  FPhysicalDrumLedger.Rig := FOptions.PhysicalDrumRig;
  FPhysicalAnyDrum := False;
  for LIndex := 0 to 2 do
  begin
    FPhysicalAttacks[LIndex] := Default(TPhysicalAttackState);
    if Trim(FOptions.PhysicalRoleIds[LIndex]) <> '' then
      FPhysicalRoleDefaultIds[LIndex] := Trim(FOptions.PhysicalRoleIds[LIndex])
    else if LIndex <= High(ARoles) then
      FPhysicalRoleDefaultIds[LIndex] := ARoles[LIndex].InstrumentId
    else
      FPhysicalRoleDefaultIds[LIndex] := '';
    if FCurrentRoleIds[LIndex] = '' then
      FCurrentRoleIds[LIndex] := FPhysicalRoleDefaultIds[LIndex];
    FPhysicalLedgers[LIndex].DefaultInstrumentId := FCurrentRoleIds[LIndex];
  end;
  if FOptions.OrchestrationConfig.Enabled then FCurrentPercKit := FOptions.OrchestrationConfig.DefaultKit
  else if Length(APercussion) > 0 then FCurrentPercKit := APercussion[0].Settings.Character
  else FCurrentPercKit := pcRichStudio;
  FCurrentHatAuxSlot := 2;
  for LIndex := 0 to High(APercussion) do
  begin
    if (Trim(APercussion[LIndex].Origin) = '') or
      (APercussion[LIndex].HitWeight < 1) or
      (APercussion[LIndex].HitWeight > MaximumLayerPreferenceMultiplier) then
      raise EAudio.Create('Drum stream requires origin and hit weight1..1024');
    ValidateSequenceTokenConstraints(APercussion[LIndex].Model,
      FTotalCells, APercussion[LIndex].Constraints);
    for LConstraint in FDefinitions[LIndex].Constraints do
      FVoices.IntersectAllowedTokens(FDrumModelIndices[LIndex], LConstraint.Position,
        LConstraint.AllowedTokens);
    FDrums[LIndex] := TPercussionInstrument.Create(AGraph.SampleRate, APercussion[LIndex].Settings);
    LBindings[Length(ARoles) + LIndex].Instrument := FDrums[LIndex].Instrument;
    LBindings[Length(ARoles) + LIndex].Bus := APercussion[LIndex].OutputBus;
    LBindings[Length(ARoles) + LIndex].MaximumTones := 1;
    LBindings[Length(ARoles) + LIndex].GateFrames :=
      SampleFramesFromSeconds(APercussion[LIndex].Settings.GateSeconds, AGraph.SampleRate);
    if APercussion[LIndex].Settings.Kind in [pkClosedHat, pkOpenHat, pkRide] then
    begin
      { Closed hi-hat (vel <= 78) chokes active half-open/ride hi-hats, while
        hammered bronze crashes (vel >= 115) ring uninterrupted in an alternate group. }
      LBindings[Length(ARoles) + LIndex].ChokeTriggerMaxVelocity := 78;
      LBindings[Length(ARoles) + LIndex].ChokeExcludeMinVelocity := 115;
    end;
    FOneShotFrames[Length(ARoles) + LIndex] := LBindings[Length(ARoles) + LIndex].GateFrames;
  end;
  LOptions := DefaultInstrumentStreamOptions(AOptions.MusicFrames);
  LOptions.TailFrames := AOptions.TailFrames;
  LOptions.Seed := AOptions.Seed;
  LOptions.VoiceLimit := AOptions.VoiceLimit;
  LOptions.WorkLimit := AOptions.WorkLimit;
  FMusic := TInstrumentMusicStream.Create(LBindings, AGraph, LOptions);
  FDynamicVoices := TCatalogVoiceBank.Create(FMusic.SampleRate, FOptions.PerformanceExpressionVersion);
  FEvolutionActive := False;
  FEvolutionChunkCursor := 0;
  FEvolutionReport := Default(TWfcEvolutionReport);
  if FOptions.EvolutionSteps > 0 then
    RunInitialEvolutionIfNeeded(AProgress);
end;

destructor TInstrumentalMusicStream.Destroy;
var
  I, J: Integer;
  C: TPercussionCharacter;
begin
  FArcGain.Free;
  FMusic.Free;
  FVoices.Free;
  FForm.Free;
  for I := 0 to High(FDrums) do FDrums[I].Free;
  FDynamicVoices.Free;
  for C := Low(TPercussionCharacter) to High(TPercussionCharacter) do
    for J := 0 to 4 do
      FDynamicKitDrums[C, J].Free;
  for I := 0 to High(FDensityProfiles) do FDensityProfiles[I].Free;
  FAnchorGraph.Free;
  FOwnedAnchor.Free;
  FOwnedHarmony.Free;
  FClock.Free;
  inherited Destroy;
end;

function TInstrumentalMusicStream.GetOrCreateDynamicDrum(
  const AKit: TPercussionCharacter; const ASlot: Integer): TPercussionInstrument;
var
  LKind: TPercussionKind;
  LSet: TPercussionSettings;
begin
  if (ASlot < 0) or (ASlot > 4) then Exit(nil);
  if FDynamicKitDrums[AKit, ASlot] <> nil then
    Exit(FDynamicKitDrums[AKit, ASlot]);
  case ASlot of
    0: if Length(FDefinitions) > 0 then LKind := FDefinitions[0].Settings.Kind else LKind := pkKick;
    1: if Length(FDefinitions) > 1 then LKind := FDefinitions[1].Settings.Kind else LKind := pkSnare;
    2: if Length(FDefinitions) > 2 then LKind := FDefinitions[2].Settings.Kind else LKind := pkClosedHat;
    3: LKind := pkCowbell;
  else
    LKind := pkRim;
  end;
  LSet := DefaultPercussionSettings(LKind, FMusic.SampleRate);
  if (ASlot <= 2) and (ASlot <= High(FDefinitions)) then
  begin
    LSet.Gain := FDefinitions[ASlot].Settings.Gain;
    LSet.Pan := FDefinitions[ASlot].Settings.Pan;
  end;
  LSet.Character := AKit;
  FDynamicKitDrums[AKit, ASlot] := TPercussionInstrument.Create(FMusic.SampleRate, LSet);
  Result := FDynamicKitDrums[AKit, ASlot];
end;

procedure TInstrumentalMusicStream.ApplyAdaptiveTimbreForBus(
  const ARole, ATargetBus: Integer; const AInstrumentId: String);
var
  I, LMatch: Integer;
  LEff: TAudioEffect;
  LXfer: TAdaptiveTimbreTransfer;
begin
  if (FGraph = nil) or (Length(FOptions.AdaptiveTimbreVoices) = 0) or
     (ATargetBus < 0) or (ATargetBus >= FGraph.BusCount) or (AInstrumentId = '') then
    Exit;
  if FGraph.BusEffectCount(ATargetBus) <= 0 then Exit;
  LEff := FGraph.BusEffect(ATargetBus, 0);
  if not (LEff is TAdaptiveTimbreEffect) then Exit;

  LMatch := -1;
  for I := 0 to High(FOptions.AdaptiveTimbreVoices) do
    if (FOptions.AdaptiveTimbreVoices[I].RoleIndex = ARole) and
       (FOptions.AdaptiveTimbreVoices[I].InstrumentId = AInstrumentId) and
       FOptions.AdaptiveTimbreVoices[I].Transfer.Valid then
    begin
      LMatch := I;
      Break;
    end;
  if LMatch < 0 then
    for I := 0 to High(FOptions.AdaptiveTimbreVoices) do
      if (FOptions.AdaptiveTimbreVoices[I].InstrumentId = AInstrumentId) and
         FOptions.AdaptiveTimbreVoices[I].Transfer.Valid then
      begin
        LMatch := I;
        Break;
      end;
  if LMatch < 0 then Exit;

  LXfer := FOptions.AdaptiveTimbreVoices[LMatch].Transfer;
  TAdaptiveTimbreEffect(LEff).ApplyTransfer(
    LXfer.Alignment01, LXfer.LowTiltDb,
    LXfer.FormantF1Hz, LXfer.FormantF1Db,
    LXfer.FormantF2Hz, LXfer.FormantF2Db,
    LXfer.HighRollHz, LXfer.OddDrive, LXfer.EvenDrive,
    LXfer.NoiseFuzz, LXfer.NoiseToneHz,
    LXfer.TransientPunch, LXfer.ModQuirk);
end;

procedure TInstrumentalMusicStream.ApplyDynamicOrchestrationForStep(
  const AGlobalBar: Int64; const ABarPlan: TProductionBarPlan;
  const AStepInBar, ADrumBase: Integer; const AFrame: TChordFrame);
var
  LRole, LTargetBus, LDesiredHatSlot: Integer;
  LWantId, LOrigDefId: String;
  LTarget: TInstrument;
  LDynDrum: TPercussionInstrument;
begin
  if FOptions.DisableDynamicVoices or (not FProductionPlan.OrchestrationEnabled) then Exit;

  if FPerformanceOnly then
  begin
    if AGlobalBar <> FAppliedBarOrch then
    begin
      FAppliedBarOrch := AGlobalBar;
      for LRole := 0 to 2 do
      begin
        case LRole of
          0: LWantId := ABarPlan.BassInstId;
          1: LWantId := ABarPlan.HarmInstId;
        else
          LWantId := ABarPlan.LeadInstId;
        end;
        if (LWantId <> '') and (LWantId <> FCurrentRoleIds[LRole]) then
          FCurrentRoleIds[LRole] := LWantId;
      end;
    end;
    Exit;
  end;

  if AGlobalBar <> FAppliedBarOrch then
  begin
    FAppliedBarOrch := AGlobalBar;
    for LRole := 0 to Min(2, High(FRoleOrigInst)) do
    begin
      case LRole of
        0: begin LWantId := ABarPlan.BassInstId; LOrigDefId := FOptions.OrchestrationConfig.DefaultBassId; end;
        1: begin LWantId := ABarPlan.HarmInstId; LOrigDefId := FOptions.OrchestrationConfig.DefaultHarmId; end;
      else
        begin LWantId := ABarPlan.LeadInstId; LOrigDefId := FOptions.OrchestrationConfig.DefaultLeadId; end;
      end;
      if (LWantId <> '') and (LWantId <> FCurrentRoleIds[LRole]) then
      begin
        LTarget := FDynamicVoices.Resolve(LWantId, LOrigDefId, FRoleOrigInst[LRole],
          LRole, FRoleOrigBus[LRole], FOptions.CleanBusOffset, LTargetBus);
        FMusic.SetBindingTarget(LRole, LTarget, LTargetBus);
        ApplyAdaptiveTimbreForBus(LRole, LTargetBus, LWantId);
        FCurrentRoleIds[LRole] := LWantId;
      end;
    end;

    if (Length(FDrums) >= 3) and (ABarPlan.PercKit <> FCurrentPercKit) then
    begin
      for LRole := 0 to 2 do
      begin
        LDynDrum := GetOrCreateDynamicDrum(ABarPlan.PercKit, LRole);
        if LDynDrum <> nil then
          FMusic.SetBindingTarget(ADrumBase + LRole, LDynDrum.Instrument, FDefinitions[LRole].OutputBus);
      end;
      FCurrentPercKit := ABarPlan.PercKit;
      FCurrentHatAuxSlot := 2;
    end;
  end;

  { Per-step zero-click aux percussion routing on Hat/Aux voice (56=Cowbell/Bell, 37=Clave/Woodblock) }
  if (Length(FDrums) >= 3) and (ADrumBase + 2 <= High(AFrame)) then
  begin
    LDesiredHatSlot := 2;
    if (AFrame[ADrumBase + 2].Action = caAttack) and (Length(AFrame[ADrumBase + 2].Tones) > 0) then
    begin
      if AFrame[ADrumBase + 2].Tones[0].Pitch = PercussionKey(pkCowbell) then
        LDesiredHatSlot := 3
      else if AFrame[ADrumBase + 2].Tones[0].Pitch = PercussionKey(pkRim) then
        LDesiredHatSlot := 4;
    end;
    if LDesiredHatSlot <> FCurrentHatAuxSlot then
    begin
      LDynDrum := GetOrCreateDynamicDrum(FCurrentPercKit, LDesiredHatSlot);
      if LDynDrum <> nil then
        FMusic.SetBindingTarget(ADrumBase + 2, LDynDrum.Instrument, FDefinitions[2].OutputBus);
      FCurrentHatAuxSlot := LDesiredHatSlot;
    end;
  end;
end;

procedure TInstrumentalMusicStream.EnsureMacroGraphsForBar(const AGlobalBar: Int64);
var
  LChapterIdx, LChapterBars, I, LPinCount: Integer;
  LStartBar, LRemaining: Int64;
  LChapterSeed: Cardinal;
  LPrevArc: TProductionArcKind;
  LSeamArcTok: String;
  LChapterPins: TProductionBarPins;
  LChapterOrch: TProductionOrchestrationConfig;
  LPhrasePins: TPhrasePins;
  LPhraseOpts: TPhraseGraphOptions;
  LHasOpSeamPin: Boolean;
begin
  if (not FOptions.EnableProductionGraph) or (not FProductionPlan.Enabled) or
    (not FProductionPlan.Solved) or (FProdChapterLen <= 0) then
    Exit;
  if (AGlobalBar >= FProdWindowStartBar) and
    (AGlobalBar < FProdWindowStartBar + Length(FProductionPlan.Bars)) then
    Exit;
  if AGlobalBar < 0 then Exit;
  LChapterIdx := Integer(AGlobalBar div FProdChapterLen);
  if LChapterIdx = FProdChapterIndex then Exit;
  LStartBar := Int64(LChapterIdx) * FProdChapterLen;
  LRemaining := Max(Int64(1), FProdTotalBars - LStartBar);
  LChapterBars := Integer(Min(Int64(FProdChapterLen), LRemaining));
  LChapterSeed := FOptions.Seed xor Mul32Wrap(Cardinal(LChapterIdx), $9E3779B1);

  { Build chapter-relative pins, preserving smooth musical arc seam continuity
    while rotating chapter openings across multi-chapter long-form renders so
    Chapters 1..N never lock permanently onto arc_pulse. }
  LChapterPins := nil;
  LHasOpSeamPin := False;
  for I := 0 to High(FOptions.ProductionPins) do
    if (FOptions.ProductionPins[I].BarIndex = LStartBar) and
       (FOptions.ProductionPins[I].ArcToken <> '') then
    begin
      LHasOpSeamPin := True;
      Break;
    end;
  if (Length(FProductionPlan.Bars) > 0) and (LChapterIdx > 0) and (not LHasOpSeamPin) then
  begin
    LPrevArc := FProductionPlan.Bars[High(FProductionPlan.Bars)].Arc;
    case LPrevArc of
      pakPeak:    LSeamArcTok := 'arc_drop';
      pakDrop:    LSeamArcTok := 'arc_lift';
      pakResolve: LSeamArcTok := 'arc_intro';
      pakIntro:   LSeamArcTok := 'arc_pulse';
      pakLift:    LSeamArcTok := 'arc_peak';
    else
      case (LChapterIdx mod 3) of
        1: LSeamArcTok := 'arc_drop';
        2: LSeamArcTok := 'arc_lift';
      else
        LSeamArcTok := 'arc_pulse';
      end;
    end;
    SetLength(LChapterPins, 1);
    LChapterPins[0].BarIndex := 0;
    LChapterPins[0].ArcToken := LSeamArcTok;
    LChapterPins[0].TextureToken := '';
    LChapterPins[0].FeelToken := '';
    LChapterPins[0].FxToken := '';
  end;
  for I := 0 to High(FOptions.ProductionPins) do
    if (FOptions.ProductionPins[I].BarIndex >= LStartBar) and
       (FOptions.ProductionPins[I].BarIndex < LStartBar + LChapterBars) then
    begin
      LPinCount := Length(LChapterPins);
      SetLength(LChapterPins, LPinCount + 1);
      LChapterPins[LPinCount] := FOptions.ProductionPins[I];
      LChapterPins[LPinCount].BarIndex := Integer(FOptions.ProductionPins[I].BarIndex - LStartBar);
    end;

  if FOptions.OrchestrationConfig.Enabled then
  begin
    LChapterOrch := CopyProductionOrchestrationConfig(FOptions.OrchestrationConfig);
    if Length(FProductionPlan.Bars) > 0 then
    begin
      LChapterOrch.PrevChapterBassId := FProductionPlan.Bars[High(FProductionPlan.Bars)].BassInstId;
      LChapterOrch.PrevChapterHarmId := FProductionPlan.Bars[High(FProductionPlan.Bars)].HarmInstId;
      LChapterOrch.PrevChapterLeadId := FProductionPlan.Bars[High(FProductionPlan.Bars)].LeadInstId;
      LChapterOrch.PrevChapterPercToken := FProductionPlan.Bars[High(FProductionPlan.Bars)].PercToken;
    end;
    FProductionPlan := SolveWfcProductionPlan(
      LChapterBars, FOptions.AcousticProfile, LChapterSeed, LChapterPins,
      FOptions.LearnedProduction, LChapterOrch);
  end
  else
    FProductionPlan := SolveWfcProductionPlan(
      LChapterBars, FOptions.AcousticProfile, LChapterSeed, LChapterPins,
      FOptions.LearnedProduction);
  if FProductionPlan.Solved then
  begin
    { Keep synthetic chapter-seam hints distinct from explicit operator locks so
      Phrase <-> Arrangement bridges can still negotiate bar 0 of chapters >= 1. }
    if (LChapterIdx > 0) and (not LHasOpSeamPin) and (Length(FProductionPlan.Bars) > 0) then
      FProductionPlan.Bars[0].Pinned := False;
    if FOptions.PinFlatTempoMap then
    begin
      for I := 0 to High(FProductionPlan.Bars) do
      begin
        FProductionPlan.Bars[I].TempoScaleStart := 1.0;
        FProductionPlan.Bars[I].TempoScaleEnd := 1.0;
      end;
      FProductionPlan.MinTempoScale := 1.0;
      FProductionPlan.MaxTempoScale := 1.0;
      FProductionPlan.HasTempoVariation := False;
    end;
    LPhrasePins := nil;
    for I := 0 to High(FOptions.PhrasePins) do
      if (FOptions.PhrasePins[I].PhraseIndex >= (LStartBar div 2)) and
         (FOptions.PhrasePins[I].PhraseIndex < ((LStartBar + LChapterBars + 1) div 2)) then
      begin
        LPinCount := Length(LPhrasePins);
        SetLength(LPhrasePins, LPinCount + 1);
        LPhrasePins[LPinCount] := FOptions.PhrasePins[I];
        LPhrasePins[LPinCount].PhraseIndex := Integer(FOptions.PhrasePins[I].PhraseIndex - (LStartBar div 2));
      end;
    LPhraseOpts := DefaultPhraseGraphOptions(LChapterBars, LChapterSeed, FOptions.AcousticProfile, FProductionPlan);
    LPhraseOpts.LearnedMotifs := CopyLearnedMotifBank(FOptions.LearnedMotifs);
    LPhraseOpts.TwoBarPockets := FOptions.LearnedProduction.TwoBarPockets;
    LPhraseOpts.CompleteBackingCells := FTotalCells - LStartBar * 8;
    LPhraseOpts.Pins := LPhrasePins;
    LPhraseOpts.HasVocalTrack := FOptions.HasVocalTrack or (FOptions.VocalMode = vmSplit);
    LPhraseOpts.VocalMotifCount := Length(FOptions.LearnedVocalMotifs.Motifs);
    FPhrasePlan := SolvePhrasePlan(LPhraseOpts);
    EmitRelationshipTrace('initial_production', LChapterIdx, LStartBar);
    CoupleProductionPlanToSolvedPhrase(LChapterBars, LChapterSeed,
      LChapterPins, LChapterOrch, FOptions.OrchestrationConfig.Enabled, LStartBar);
    EmitRelationshipTrace('couple_refine', LChapterIdx, LStartBar);
    FitPhraseBacking(LPhraseOpts, LStartBar, LChapterBars, LChapterSeed,
      LChapterPins, LChapterOrch, FOptions.OrchestrationConfig.Enabled);
    RecordChapterBassKitPockets(LStartBar);
    EmitRelationshipTrace('fit_backing', LChapterIdx, LStartBar);
    PlanMotifReplies(LStartBar);
    EmitRelationshipTrace('plan_motif_replies', LChapterIdx, LStartBar);
    BuildMotifTemplates;
  end;
  FProdWindowStartBar := LStartBar;
  FProdChapterIndex := LChapterIdx;
end;

procedure TInstrumentalMusicStream.EmitRelationshipTrace(const APassName: String;
  const AChapterIndex: Integer; const AFirstBar: Int64);
begin
  if Assigned(FOptions.RelationshipTraceSink) then
    FOptions.RelationshipTraceSink(APassName, AChapterIndex, AFirstBar,
      FProductionPlan, FPhrasePlan, FOptions.LearnedMotifs, FTotalCells,
      FOptions.TempoMicroseconds);
end;

procedure TInstrumentalMusicStream.FitPhraseBacking(var AOptions: TPhraseGraphOptions;
  const AFirstBar: Int64; const AChapterBars: Integer;
  const AChapterSeed: TGraphSeed; const AChapterPins: TProductionBarPins;
  const AChapterOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean);
var
  B, P, K: Integer;
  LFound, LSlotChanged: Boolean;
  LFit: TPhrasePlan;
begin
  if not FOptions.MatchPhraseBacking or FOptions.DisableLearnedGroove or
     not FOptions.LearnedProduction.Valid or
     not FOptions.LearnedProduction.HasLearnedGroove or not FPhrasePlan.Solved or
     not FProductionPlan.Solved or (Length(FProductionPlan.Bars) < 2) or
     (Length(AOptions.ProductionPlan.Bars) <> Length(FProductionPlan.Bars)) then
  begin
    { Even when backing re-solve is disabled, revalidate negotiated reply bundle
      against the final post-refinement production plan using canonical global pins. }
    if FPhrasePlan.Solved and FProductionPlan.Solved then
    begin
      FReplyNegotiation := NegotiatePhraseArrangementReplies(AFirstBar,
        FProductionPlan, FPhrasePlan, FOptions.LearnedMotifs,
        FOptions.LearnedProduction, FOptions.ProductionPins, FOptions.Directions,
        FTotalCells, Cardinal(AChapterSeed));
      RecordChapterReplyDecisions;
    end;
    Exit;
  end;
  LFound := False;
  for P := 0 to High(AOptions.LearnedMotifs.Motifs) do
    with AOptions.LearnedMotifs.Motifs[P] do
      for K := 0 to Min(ExampleCount, MaximumMotifExamples) - 1 do
        if Examples[K].Backing.SplitFrame <> 0 then LFound := True;
  if not LFound then Exit;

  { The first solve supplied the breathing spaces and dynamic requests
    that shaped the band. Keep its bar contexts, seed and operator pins.
    Only the groove indices supplied to the slot weights come from the
    final production solve. Never feed the new motif back into the form. }
  for B := 0 to High(FProductionPlan.Bars) do
    AOptions.ProductionPlan.Bars[B].GroovePatternIndex := FProductionPlan.Bars[B].GroovePatternIndex;
  AOptions.Grooves := FOptions.LearnedProduction.DrumPatterns;
  AOptions.TwoBarPockets := FOptions.LearnedProduction.TwoBarPockets;
  LFit := SolvePhrasePlan(AOptions);
  if not LFit.Solved or (Length(LFit.Phrases) <> Length(FPhrasePlan.Phrases)) then Exit;
  LSlotChanged := False;
  for P := 0 to High(FPhrasePlan.Phrases) do
    with FPhrasePlan.Phrases[P] do
    begin
      if (LFit.Phrases[P].Role <> Role) or (LFit.Phrases[P].Density <> Density) or
         (LFit.Phrases[P].RegisterArc <> RegisterArc) or (LFit.Phrases[P].Cadence <> Cadence) or
         (LFit.Phrases[P].VocalMotifSlot <> VocalMotifSlot) then Exit;
      if LFit.Phrases[P].MotifSlot <> MotifSlot then LSlotChanged := True;
    end;
  FPhrasePlan := LFit;
  { Revalidate Phrase <-> Arrangement reply bridge after backing slot selection }
  FReplyNegotiation := NegotiatePhraseArrangementReplies(AFirstBar,
    FProductionPlan, FPhrasePlan, FOptions.LearnedMotifs,
    FOptions.LearnedProduction, FOptions.ProductionPins, FOptions.Directions,
    FTotalCells, Cardinal(AChapterSeed));
  RecordChapterReplyDecisions;
  if LSlotChanged and (FReplyNegotiation.Status = nsSolved) and
     (Length(FReplyNegotiation.ArcRequests) > 0) then
    CoupleProductionPlanToSolvedPhrase(AChapterBars, AChapterSeed,
      AChapterPins, AChapterOrch, AUseOrch, AFirstBar);
end;

procedure TInstrumentalMusicStream.CoupleProductionPlanToSolvedPhrase(
  const AChapterBars: Integer; const AChapterSeed: TGraphSeed;
  const AChapterPins: TProductionBarPins;
  const AChapterOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean;
  const AFirstBar: Int64);
var
  LBreathFills, LClimaxLifts: array of Boolean;
  P, B: Integer;
  LRefined: TProductionPlan;
  LAny, LAnyRequired: Boolean;
begin
  if (not FProductionPlan.Solved) or (not FPhrasePlan.Enabled) or (not FPhrasePlan.Solved) or
     (AChapterBars <= 0) then
    Exit;
  FReplyNegotiation := NegotiatePhraseArrangementReplies(AFirstBar,
    FProductionPlan, FPhrasePlan, FOptions.LearnedMotifs,
    FOptions.LearnedProduction, FOptions.ProductionPins, FOptions.Directions,
    FTotalCells, Cardinal(AChapterSeed));
  RecordChapterReplyDecisions;
  if FReplyNegotiation.Status = nsInvalidWiring then
    raise EAudio.Create('Invalid relationship bridge wiring: ' + FReplyNegotiation.ConflictDetail)
  else if FReplyNegotiation.Status = nsProvenContradiction then
    raise EAudio.Create('Relationship conflict: ' + FReplyNegotiation.ConflictDetail)
  else if FReplyNegotiation.Status = nsBudgetExhausted then
    raise EAudio.Create('Relationship negotiation reached its search budget: ' + FReplyNegotiation.ConflictDetail);

  SetLength(LBreathFills, AChapterBars);
  SetLength(LClimaxLifts, AChapterBars);
  for B := 0 to AChapterBars - 1 do
  begin
    LBreathFills[B] := False;
    LClimaxLifts[B] := False;
  end;
  LAny := Length(FReplyNegotiation.ArcRequests) > 0;
  LAnyRequired := False;
  for B := 0 to High(FReplyNegotiation.ArcRequests) do
    if FReplyNegotiation.ArcRequests[B].Required then LAnyRequired := True;
  for P := 0 to High(FPhrasePlan.Phrases) do
  begin
    { Band answers solo breaths: put turnaround drum fills on EndBar of breath/tacet phrases }
    if (FPhrasePlan.Phrases[P].Role = prBreath) or (FPhrasePlan.Phrases[P].Density = pcdTacet) then
    begin
      B := FPhrasePlan.Phrases[P].EndBar;
      if (B >= 0) and (B < AChapterBars) then
      begin
        LBreathFills[B] := True;
        LAny := True;
      end;
    end
    else if (FPhrasePlan.Phrases[P].RegisterArc = praClimax) and
            (FPhrasePlan.Phrases[P].Density in [pcdLyricalHook, pcdDrivingPeak]) then
    begin
      for B := FPhrasePlan.Phrases[P].StartBar to Min(AChapterBars - 1, FPhrasePlan.Phrases[P].EndBar) do
        if B >= 0 then
        begin
          LClimaxLifts[B] := True;
          LAny := True;
        end;
    end;
  end;
  if LAny then
  begin
    LRefined := RefineProductionPlanWithPhraseSignals(
      AChapterBars, FOptions.AcousticProfile, AChapterSeed,
      AChapterPins, FOptions.LearnedProduction, AChapterOrch, AUseOrch,
      LBreathFills, LClimaxLifts, FReplyNegotiation.ArcRequests);
    if LRefined.Solved and (Length(LRefined.Bars) = Length(FProductionPlan.Bars)) then
    begin
      { The phrase graph answers the already timed plan. Its drum and texture
        changes must not replace the clock used for cell counts and bar starts. }
      for B := 0 to High(LRefined.Bars) do
      begin
        LRefined.Bars[B].Feel := FProductionPlan.Bars[B].Feel;
        LRefined.Bars[B].FeelToken := FProductionPlan.Bars[B].FeelToken;
        LRefined.Bars[B].TempoScaleStart := FProductionPlan.Bars[B].TempoScaleStart;
        LRefined.Bars[B].TempoScaleEnd := FProductionPlan.Bars[B].TempoScaleEnd;
      end;
      LRefined.FeelSummary := FProductionPlan.FeelSummary;
      LRefined.MinTempoScale := FProductionPlan.MinTempoScale;
      LRefined.MaxTempoScale := FProductionPlan.MaxTempoScale;
      LRefined.HasTempoVariation := FProductionPlan.HasTempoVariation;
      FProductionPlan := LRefined;
    end
    else if LAnyRequired then
      raise EAudio.Create('Required musical relationship could not be satisfied by the macro arrangement');
  end;

  { Apply unlocked phrase density lift ONLY when the negotiated answer bar is
    actually open in the final production plan and the phrase is unlocked. }
  for B := 0 to High(FReplyNegotiation.Decisions) do
    with FReplyNegotiation.Decisions[B] do
      if ReconsiderDensity and (ReplyIntent in [mriPreferLinked, mriRequireLinked]) and
         (PhraseIndex >= 0) and (PhraseIndex <= High(FPhrasePlan.Phrases)) and
         (not FPhrasePlan.Phrases[PhraseIndex].Pinned) and
         (AnswerBar >= 0) and (AnswerBar <= High(FProductionPlan.Bars)) and
         (FProductionPlan.Bars[AnswerBar].Arc <> pakDrop) and
         (FPhrasePlan.Phrases[PhraseIndex].Density = pcdSparseSing) then
      begin
        FPhrasePlan.Phrases[PhraseIndex].Density := pcdLyricalHook;
        FPhrasePlan.Phrases[PhraseIndex].BreathPct := 32;
      end;
end;

procedure TInstrumentalMusicStream.RebuildProductionPlanSummaries;
var
  X: Integer;
  LTex: TProductionTextureKind;
  LSeenTex: array[TProductionTextureKind] of Boolean;
  LPrevArc, LPrevFeel, LPrevFx: String;
  LBarMinS, LBarMaxS: Double;
begin
  if Length(FProductionPlan.Bars) = 0 then Exit;
  FProductionPlan.BarCount := Length(FProductionPlan.Bars);
  FProductionPlan.GraphShape := Format('%dx1 · 4-pass WFC (arc→tex→feel→fx)',
    [FProductionPlan.BarCount]);
  for LTex := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LSeenTex[LTex] := False;
  LPrevArc := '';
  LPrevFeel := '';
  LPrevFx := '';
  FProductionPlan.ArcSummary := '';
  FProductionPlan.TextureSummary := '';
  FProductionPlan.FeelSummary := '';
  FProductionPlan.FxSummary := '';
  FProductionPlan.MinTempoScale := 1.0;
  FProductionPlan.MaxTempoScale := 1.0;
  for X := 0 to High(FProductionPlan.Bars) do
  begin
    LBarMinS := Min(FProductionPlan.Bars[X].TempoScaleStart, FProductionPlan.Bars[X].TempoScaleEnd);
    LBarMaxS := Max(FProductionPlan.Bars[X].TempoScaleStart, FProductionPlan.Bars[X].TempoScaleEnd);
    if X = 0 then
    begin
      FProductionPlan.MinTempoScale := LBarMinS;
      FProductionPlan.MaxTempoScale := LBarMaxS;
    end
    else
    begin
      if LBarMinS < FProductionPlan.MinTempoScale then FProductionPlan.MinTempoScale := LBarMinS;
      if LBarMaxS > FProductionPlan.MaxTempoScale then FProductionPlan.MaxTempoScale := LBarMaxS;
    end;
    if FProductionPlan.Bars[X].ArcToken <> LPrevArc then
    begin
      if FProductionPlan.ArcSummary <> '' then FProductionPlan.ArcSummary := FProductionPlan.ArcSummary + ' -> ';
      FProductionPlan.ArcSummary := FProductionPlan.ArcSummary + Copy(FProductionPlan.Bars[X].ArcToken, 5, 32);
      LPrevArc := FProductionPlan.Bars[X].ArcToken;
    end;
    if not LSeenTex[FProductionPlan.Bars[X].Texture] then
    begin
      LSeenTex[FProductionPlan.Bars[X].Texture] := True;
      if FProductionPlan.TextureSummary <> '' then FProductionPlan.TextureSummary := FProductionPlan.TextureSummary + ', ';
      FProductionPlan.TextureSummary := FProductionPlan.TextureSummary + Copy(FProductionPlan.Bars[X].TextureToken, 5, 32);
    end;
    if FProductionPlan.Bars[X].FeelToken <> LPrevFeel then
    begin
      if FProductionPlan.FeelSummary <> '' then FProductionPlan.FeelSummary := FProductionPlan.FeelSummary + ' -> ';
      FProductionPlan.FeelSummary := FProductionPlan.FeelSummary + Copy(FProductionPlan.Bars[X].FeelToken, 6, 32);
      LPrevFeel := FProductionPlan.Bars[X].FeelToken;
    end;
    if FProductionPlan.Bars[X].FxSpaceToken <> LPrevFx then
    begin
      if FProductionPlan.FxSummary <> '' then FProductionPlan.FxSummary := FProductionPlan.FxSummary + ' -> ';
      FProductionPlan.FxSummary := FProductionPlan.FxSummary + Copy(FProductionPlan.Bars[X].FxSpaceToken, 4, 32);
      LPrevFx := FProductionPlan.Bars[X].FxSpaceToken;
    end;
  end;
  FProductionPlan.HasTempoVariation :=
    (FProductionPlan.MaxTempoScale - FProductionPlan.MinTempoScale) >= 0.015;
end;

procedure TInstrumentalMusicStream.ComputeChapterBarStartFrames(
  const ASampleRate: Integer; const ABaseFrame: Int64);
var
  LSimClock: TIncrementalTempoClock;
  LSimFrames, LCell, LStartCell, LEndCell, LStep: Int64;
  LBarCount, LBar: Integer;
begin
  FBarStartFrames := nil;
  FCompleteBackingCells := 0;
  if (not FProductionPlan.Enabled) or (not FProductionPlan.Solved) or
     (Length(FProductionPlan.Bars) = 0) then
    Exit;
  LStartCell := FProdWindowStartBar * 8;
  LEndCell := Min(FTotalCells, LStartCell + Int64(Length(FProductionPlan.Bars)) * 8);
  if LEndCell <= LStartCell then Exit;
  LBarCount := Max(1, Integer(((LEndCell - LStartCell) + 7) div 8));
  SetLength(FBarStartFrames, LBarCount);
  for LBar := 0 to LBarCount - 1 do
    FBarStartFrames[LBar] := ABaseFrame;
  FSimulatingTempo := True;
  LSimClock := TIncrementalTempoClock.Create(FOptions.TicksPerQuarter, ASampleRate);
  try
    LSimFrames := ABaseFrame;
    LCell := LStartCell;
    while LCell < LEndCell do
    begin
      if LSimFrames >= FOptions.MusicFrames then Break;
      if ((LCell - LStartCell) mod 8) = 0 then
      begin
        LBar := Integer((LCell - LStartCell) div 8);
        if LBar < Length(FBarStartFrames) then
          FBarStartFrames[LBar] := LSimFrames;
      end;
      LStep := LSimClock.Advance(FOptions.StepTicks, TempoMicrosecondsAtCell(LCell));
      if LStep <= FOptions.MusicFrames - LSimFrames then Inc(FCompleteBackingCells);
      LStep := Min(LStep, FOptions.MusicFrames - LSimFrames);
      Inc(LSimFrames, LStep);
      Inc(LCell);
    end;
  finally
    LSimClock.Free;
    FSimulatingTempo := False;
  end;
end;

function TInstrumentalMusicStream.TempoMicrosecondsAtCell(const AAbsCell: Int64): Integer;
var
  LRelBar, LBarIdx, LStepInBar: Integer;
  LBar: TProductionBarPlan;
  LFrac, LScale: Double;
begin
  Result := FOptions.TempoMicroseconds;
  if (not FAllowVariableTempo) or
     (not FProductionPlan.Enabled) or (not FProductionPlan.Solved) or
     (Length(FProductionPlan.Bars) = 0) then
    Exit;
  if (not FSimulatingTempo) and
     (not FProductionPlan.HasTempoVariation) and
     (Abs(FProductionPlan.MinTempoScale - 1.0) < 1e-6) and
     (Abs(FProductionPlan.MaxTempoScale - 1.0) < 1e-6) then
    Exit;
  if not FSimulatingTempo then
    EnsureMacroGraphsForBar(AAbsCell div 8);
  LRelBar := Integer((AAbsCell div 8) - FProdWindowStartBar);
  if LRelBar > High(FProductionPlan.Bars) then
    LScale := FProductionPlan.Bars[High(FProductionPlan.Bars)].TempoScaleEnd
  else
  begin
    LBarIdx := Max(0, LRelBar);
    LStepInBar := Integer(AAbsCell mod 8);
    LBar := FProductionPlan.Bars[LBarIdx];
    if LBar.TempoScaleStart = LBar.TempoScaleEnd then
      LScale := LBar.TempoScaleStart
    else
    begin
      LFrac := ToFloat64(LStepInBar) / 8.0;
      LFrac := 0.5 - 0.5 * Cos(Pi * LFrac);
      LScale := LBar.TempoScaleStart + (LBar.TempoScaleEnd - LBar.TempoScaleStart) * LFrac;
    end;
  end;
  if LScale < 0.55 then LScale := 0.55;
  if LScale > 1.65 then LScale := 1.65;
  Result := Max(1000, Round(ToFloat64(FOptions.TempoMicroseconds) / LScale));
end;

function TInstrumentalMusicStream.SectionDensityOffsetAt(const ACell: Int64): Integer;
var
  LFrac: Int64;
  LBarIdx: Integer;
begin
  if FForm <> nil then
    Exit(FForm.DensityOffsetAt(ACell));
  if FProductionPlan.Enabled and FProductionPlan.Solved and (Length(FProductionPlan.Bars) > 0) then
  begin
    EnsureMacroGraphsForBar(ACell div 8);
    LBarIdx := Min(High(FProductionPlan.Bars), Max(0, Integer((ACell div 8) - FProdWindowStartBar)));
    case FProductionPlan.Bars[LBarIdx].Arc of
      pakIntro:   Exit(-18);
      pakPulse:   Exit(0);
      pakLift:    Exit(12);
      pakPeak:    Exit(22);
      pakDrop:    Exit(-32);
      pakResolve: Exit(-18);
    end;
  end;
  if not FHasAutoArc then Exit(0);
  { Generalized genre-agnostic macro musical arc across long generations:
    Intro -> Verse A -> Chorus B -> Verse A' -> Breakdown -> Peak -> Outro. }
  LFrac := (ACell * 1000) div Max(Int64(1), FTotalCells);
  if LFrac < 120 then Result := -22
  else if LFrac < 320 then Result := -4
  else if LFrac < 520 then Result := 22
  else if LFrac < 640 then Result := 4
  else if LFrac < 760 then Result := -34
  else if LFrac < 920 then Result := 28
  else Result := -24;
end;

function TInstrumentalMusicStream.SectionEnergyOffsetAt(const ACell: Int64): Integer;
var
  LFrac: Int64;
  LBarIdx: Integer;
begin
  if FForm <> nil then
    Exit(FForm.EnergyOffsetAt(ACell));
  if FProductionPlan.Enabled and FProductionPlan.Solved and (Length(FProductionPlan.Bars) > 0) then
  begin
    EnsureMacroGraphsForBar(ACell div 8);
    LBarIdx := Min(High(FProductionPlan.Bars), Max(0, Integer((ACell div 8) - FProdWindowStartBar)));
    case FProductionPlan.Bars[LBarIdx].Arc of
      pakIntro:   Exit(-16);
      pakPulse:   Exit(-2);
      pakLift:    Exit(8);
      pakPeak:    Exit(18);
      pakDrop:    Exit(-22);
      pakResolve: Exit(-12);
    end;
  end;
  if not FHasAutoArc then Exit(0);
  LFrac := (ACell * 1000) div Max(Int64(1), FTotalCells);
  if LFrac < 120 then Result := -14
  else if LFrac < 320 then Result := 0
  else if LFrac < 520 then Result := 14
  else if LFrac < 640 then Result := 4
  else if LFrac < 760 then Result := -18
  else if LFrac < 920 then Result := 20
  else Result := -14;
end;

procedure TInstrumentalMusicStream.BuildAnchorMeta;
var
  I, J: Integer;
  LHarmTok, LChordTok: String;
  LHarmPcs: TWfcMusicPitchClassSet;
  LRhythm: TWfcMusicRhythmFrame;
  LChordFrame: TWfcMusicEnsembleFrame;
  LUniqChords: TWfcModelTokens;
  LFound: Boolean;
  procedure FillVoiceMeta(const AModel: TWfcSequenceModel;
    out AMeta: array of TInstrumentalVoiceTokenMeta);
  var
    VIdx, TIdx: Integer;
    LFrm: TWfcMusicEnsembleFrame;
  begin
    for VIdx := 0 to AModel.PublicTokenCount - 1 do
    begin
      LFrm := DecodeWfcMusicEnsembleFrame(AModel.PublicTokenAt(VIdx));
      AMeta[VIdx].Action := wmcaRest;
      AMeta[VIdx].PitchMask := 0;
      if Length(LFrm.Voices) > 0 then
      begin
        AMeta[VIdx].Action := LFrm.Voices[0].Action;
        for TIdx := 0 to High(LFrm.Voices[0].Tones) do
          AMeta[VIdx].PitchMask := AMeta[VIdx].PitchMask or
            (Cardinal(1) shl (LFrm.Voices[0].Tones[TIdx].Pitch mod 12));
      end;
    end;
  end;
begin
  FAnchorMeta := nil;
  FRhythmTokenMeta := nil;
  FBassTokenMeta := nil;
  FLeadTokenMeta := nil;
  FReachSuccAnchor := nil;
  FReachSuccRhythm := nil;
  FReachSuccBass := nil;
  FReachSuccLead := nil;
  FDistinctChordCount := 0;
  FHasLeadRestAnchor := False;
  if FOwnedAnchor = nil then Exit;
  SetLength(FAnchorMeta, FOwnedAnchor.PublicTokenCount);
  LUniqChords := nil;
  for I := 0 to FOwnedAnchor.PublicTokenCount - 1 do
  begin
    FAnchorMeta[I].Token := FOwnedAnchor.PublicTokenAt(I);
    if not SplitChordRhythmAnchorToken(FAnchorMeta[I].Token, LHarmTok, LChordTok) then
      raise EAudio.Create('Invalid chord-rhythm anchor token metadata');
    LHarmPcs := DecodeWfcMusicPitchClassSet(LHarmTok);
    FAnchorMeta[I].HarmonyMask := 0;
    for J := 0 to High(LHarmPcs.PitchClasses) do
      FAnchorMeta[I].HarmonyMask := FAnchorMeta[I].HarmonyMask or
        (Cardinal(1) shl (LHarmPcs.PitchClasses[J] mod 12));
    LChordFrame := DecodeWfcMusicEnsembleFrame(LChordTok);
    FAnchorMeta[I].ChordAction := wmcaRest;
    if Length(LChordFrame.Voices) > 0 then
      FAnchorMeta[I].ChordAction := LChordFrame.Voices[0].Action;
    if (Length(LChordFrame.Voices) > 0) and (Length(LChordFrame.Voices[0].Tones) > 0) then
      FAnchorMeta[I].ChordKey := EncodeWfcMusicPitchClassSet(
        ProjectWfcMusicEnsembleFrameToPitchClassSet(LChordFrame, 12))
    else
      FAnchorMeta[I].ChordKey := '';
    if FAnchorMeta[I].ChordKey <> '' then
    begin
      LFound := False;
      for J := 0 to High(LUniqChords) do
        if LUniqChords[J] = FAnchorMeta[I].ChordKey then
        begin
          LFound := True;
          Break;
        end;
      if not LFound then
      begin
        SetLength(LUniqChords, Length(LUniqChords) + 1);
        LUniqChords[High(LUniqChords)] := FAnchorMeta[I].ChordKey;
      end;
    end;
  end;
  FDistinctChordCount := Length(LUniqChords);
  SetLength(FRhythmTokenMeta, FConfig.RhythmModel.PublicTokenCount);
  for I := 0 to FConfig.RhythmModel.PublicTokenCount - 1 do
  begin
    LRhythm := DecodeWfcMusicRhythmFrame(FConfig.RhythmModel.PublicTokenAt(I));
    FRhythmTokenMeta[I].BassAction := wmcaRest;
    FRhythmTokenMeta[I].ChordAction := wmcaRest;
    FRhythmTokenMeta[I].LeadAction := wmcaRest;
    if Length(LRhythm.Actions) >= 1 then FRhythmTokenMeta[I].BassAction := LRhythm.Actions[0];
    if Length(LRhythm.Actions) >= 2 then FRhythmTokenMeta[I].ChordAction := LRhythm.Actions[1];
    if Length(LRhythm.Actions) >= 3 then FRhythmTokenMeta[I].LeadAction := LRhythm.Actions[2];
    if FRhythmTokenMeta[I].LeadAction = wmcaRest then FHasLeadRestAnchor := True;
  end;
  if Length(FConfig.Voices) >= 3 then
  begin
    SetLength(FBassTokenMeta, FConfig.Voices[0].Model.PublicTokenCount);
    FillVoiceMeta(FConfig.Voices[0].Model, FBassTokenMeta);
    SetLength(FLeadTokenMeta, FConfig.Voices[2].Model.PublicTokenCount);
    FillVoiceMeta(FConfig.Voices[2].Model, FLeadTokenMeta);
  end;

  { Precompute sparse outgoing Markov successor lists once per stream so
    PruneAnchorByVoiceReachability advances reachability in O(Edges) instead of
    O(States^2) on large bulk-learned multi-chapter styles. }
  SetLength(FReachSuccAnchor, FOwnedAnchor.StateCount);
  for I := 0 to FOwnedAnchor.StateCount - 1 do
  begin
    LFound := False;
    SetLength(FReachSuccAnchor[I], 0);
    for J := 0 to FOwnedAnchor.StateCount - 1 do
      if FOwnedAnchor.StatesCompatible(I, J) then
      begin
        SetLength(FReachSuccAnchor[I], Length(FReachSuccAnchor[I]) + 1);
        FReachSuccAnchor[I][High(FReachSuccAnchor[I])] := J;
      end;
  end;
  SetLength(FReachSuccRhythm, FConfig.RhythmModel.StateCount);
  for I := 0 to FConfig.RhythmModel.StateCount - 1 do
  begin
    SetLength(FReachSuccRhythm[I], 0);
    for J := 0 to FConfig.RhythmModel.StateCount - 1 do
      if FConfig.RhythmModel.StatesCompatible(I, J) then
      begin
        SetLength(FReachSuccRhythm[I], Length(FReachSuccRhythm[I]) + 1);
        FReachSuccRhythm[I][High(FReachSuccRhythm[I])] := J;
      end;
  end;
  if Length(FConfig.Voices) >= 3 then
  begin
    SetLength(FReachSuccBass, FConfig.Voices[0].Model.StateCount);
    for I := 0 to FConfig.Voices[0].Model.StateCount - 1 do
    begin
      SetLength(FReachSuccBass[I], 0);
      for J := 0 to FConfig.Voices[0].Model.StateCount - 1 do
        if FConfig.Voices[0].Model.StatesCompatible(I, J) then
        begin
          SetLength(FReachSuccBass[I], Length(FReachSuccBass[I]) + 1);
          FReachSuccBass[I][High(FReachSuccBass[I])] := J;
        end;
    end;
    SetLength(FReachSuccLead, FConfig.Voices[2].Model.StateCount);
    for I := 0 to FConfig.Voices[2].Model.StateCount - 1 do
    begin
      SetLength(FReachSuccLead[I], 0);
      for J := 0 to FConfig.Voices[2].Model.StateCount - 1 do
        if FConfig.Voices[2].Model.StatesCompatible(I, J) then
        begin
          SetLength(FReachSuccLead[I], Length(FReachSuccLead[I]) + 1);
          FReachSuccLead[I][High(FReachSuccLead[I])] := J;
        end;
    end;
  end;
end;

procedure TInstrumentalMusicStream.InitAnchorGraphCache;
var
  LModelCount, I, S, T, LStateCount, LTokCount: Integer;
  LModel: TWfcSequenceModel;
  LKeys: TGraphValues;
  LSum: Int64;
  LTCounts: array of Integer;

  procedure QuickSortKeys(var AKeys: TGraphValues; var AIdx: array of Integer;
    const ALo, AHi: Integer);
  var
    L, R, LTmpIdx: Integer;
    LPivot, LTmpKey: TGraphValue;
  begin
    L := ALo;
    R := AHi;
    LPivot := AKeys[(ALo + AHi) div 2];
    repeat
      while AKeys[L] < LPivot do Inc(L);
      while AKeys[R] > LPivot do Dec(R);
      if L <= R then
      begin
        LTmpKey := AKeys[L]; AKeys[L] := AKeys[R]; AKeys[R] := LTmpKey;
        LTmpIdx := AIdx[L];  AIdx[L] := AIdx[R];   AIdx[R] := LTmpIdx;
        Inc(L);
        Dec(R);
      end;
    until L > R;
    if ALo < R then QuickSortKeys(AKeys, AIdx, ALo, R);
    if L < AHi then QuickSortKeys(AKeys, AIdx, L, AHi);
  end;
begin
  LModelCount := WfcMusicVoicesModelCount(FConfig);
  SetLength(FAnchorPassKeys, LModelCount);
  SetLength(FAnchorPassBaseWeights, LModelCount);
  SetLength(FAnchorPassBaseWeightSum, LModelCount);
  SetLength(FAnchorPassTokStates, LModelCount);
  SetLength(FAnchorPassKeySorted, LModelCount);
  SetLength(FAnchorPassKeyStateIdx, LModelCount);

  for I := 0 to LModelCount - 1 do
  begin
    LModel := WfcMusicVoicesModelAt(FConfig, I);
    LStateCount := LModel.StateCount;
    LTokCount := LModel.PublicTokenCount;
    LKeys := FAnchorGraph.PassGraph[I].CopyRegisteredValues;
    if Length(LKeys) <> LStateCount then
      raise EAudio.Create('Cached anchor graph pass key count differs from sequence state count');
    FAnchorPassKeys[I] := LKeys;

    SetLength(FAnchorPassBaseWeights[I], LStateCount);
    SetLength(FAnchorPassKeySorted[I], LStateCount);
    SetLength(FAnchorPassKeyStateIdx[I], LStateCount);
    SetLength(LTCounts, LTokCount);
    for T := 0 to LTokCount - 1 do LTCounts[T] := 0;

    LSum := 0;
    for S := 0 to LStateCount - 1 do
    begin
      FAnchorPassBaseWeights[I][S] := LModel.StateObservationCountAt(S);
      Inc(LSum, FAnchorPassBaseWeights[I][S]);
      FAnchorPassKeySorted[I][S] := LKeys[S];
      FAnchorPassKeyStateIdx[I][S] := S;
      T := LModel.StateEmittedTokenIndexAt(S);
      if (T >= 0) and (T < LTokCount) then
        Inc(LTCounts[T]);
    end;
    FAnchorPassBaseWeightSum[I] := LSum;

    SetLength(FAnchorPassTokStates[I], LTokCount);
    for T := 0 to LTokCount - 1 do
    begin
      SetLength(FAnchorPassTokStates[I][T], LTCounts[T]);
      LTCounts[T] := 0;
    end;
    for S := 0 to LStateCount - 1 do
    begin
      T := LModel.StateEmittedTokenIndexAt(S);
      if (T >= 0) and (T < LTokCount) then
      begin
        FAnchorPassTokStates[I][T][LTCounts[T]] := S;
        Inc(LTCounts[T]);
      end;
    end;

    if LStateCount > 1 then
      QuickSortKeys(FAnchorPassKeySorted[I], FAnchorPassKeyStateIdx[I], 0, LStateCount - 1);
  end;
end;

function TInstrumentalMusicStream.LookupAnchorPassState(const APassIdx: Integer;
  const AKey: TGraphValue): Integer;
var
  LLo, LHi, LMid: Integer;
begin
  Result := -1;
  if (APassIdx < 0) or (APassIdx >= Length(FAnchorPassKeySorted)) then Exit;
  LLo := 0;
  LHi := High(FAnchorPassKeySorted[APassIdx]);
  while LLo <= LHi do
  begin
    LMid := LLo + ((LHi - LLo) shr 1);
    if FAnchorPassKeySorted[APassIdx][LMid] = AKey then
      Exit(FAnchorPassKeyStateIdx[APassIdx][LMid])
    else if FAnchorPassKeySorted[APassIdx][LMid] < AKey then
      LLo := LMid + 1
    else
      LHi := LMid - 1;
  end;
end;

procedure TInstrumentalMusicStream.PrepareCachedAnchorGraph(const APlanningCells: Integer;
  const ASeed: TGraphSeed; const ABoundaries: TWfcMusicVoicesBoundaries);
var
  I, S, LModelCount, LFirstCount: Integer;
  LModel: TWfcSequenceModel;
  LFirstValues: TGraphValues;
begin
  if not FAnchorGraphReady then
  begin
    FAnchorGraph := BuildWfcMusicVoicesSegmentGraph(FConfig, APlanningCells, ASeed, ABoundaries);
    InitAnchorGraphCache;
    FAnchorGraphReady := True;
    Exit;
  end;
  FAnchorGraph.SwitchToPass(0);
  FAnchorGraph.Reshape(APlanningCells, 1, 1);
  FAnchorGraph.Seed := ASeed;
  LModelCount := WfcMusicVoicesModelCount(FConfig);
  for I := 0 to LModelCount - 1 do
  begin
    LModel := WfcMusicVoicesModelAt(FConfig, I);
    SetLength(LFirstValues, LModel.StateCount);
    LFirstCount := 0;
    if ABoundaries[I].HasPrevious then
    begin
      for S := 0 to LModel.StateCount - 1 do
        if LModel.StatesCompatible(ABoundaries[I].PreviousState, S) then
        begin
          LFirstValues[LFirstCount] := FAnchorPassKeys[I][S];
          Inc(LFirstCount);
        end;
    end
    else
    begin
      for S := 0 to LModel.StateCount - 1 do
        if LModel.StartCountAt(S) > 0 then
        begin
          LFirstValues[LFirstCount] := FAnchorPassKeys[I][S];
          Inc(LFirstCount);
        end;
    end;
    SetLength(LFirstValues, LFirstCount);
    FAnchorGraph.PassGraph[I].SetAllowedValues(0, 0, 0, LFirstValues);
  end;
end;

procedure TInstrumentalMusicStream.IntersectPassAllowedTokensFast(
  const APassIdx, ACell: Integer; const ATokens: TWfcModelTokens);
var
  LModel: TWfcSequenceModel;
  LPass: TGraph;
  LTokMark, LExistMark: array of Boolean;
  LExisting, LResult: TGraphValues;
  I, T, S, LOut: Integer;
  LHasExisting: Boolean;
begin
  LModel := WfcMusicVoicesModelAt(FConfig, APassIdx);
  LPass := FAnchorGraph.PassGraph[APassIdx];
  SetLength(LTokMark, LModel.PublicTokenCount);
  for T := 0 to High(LTokMark) do LTokMark[T] := False;
  for I := 0 to High(ATokens) do
  begin
    T := LModel.FindPublicToken(ATokens[I]);
    if T < 0 then
      raise EAudio.Create('Unknown sequence public token during fast domain intersection');
    LTokMark[T] := True;
  end;

  LHasExisting := LPass.HasAllowedValues(TGraphCoordinate(ACell), 0, 0);
  if LHasExisting then
  begin
    LExisting := LPass.CopyAllowedValues(TGraphCoordinate(ACell), 0, 0);
    SetLength(LExistMark, LModel.StateCount);
    for S := 0 to High(LExistMark) do LExistMark[S] := False;
    for I := 0 to High(LExisting) do
    begin
      S := LookupAnchorPassState(APassIdx, LExisting[I]);
      if (S >= 0) and (S < Length(LExistMark)) then
        LExistMark[S] := True;
    end;
  end;

  SetLength(LResult, LModel.StateCount);
  LOut := 0;
  for S := 0 to LModel.StateCount - 1 do
  begin
    if LHasExisting and (not LExistMark[S]) then Continue;
    T := LModel.StateEmittedTokenIndexAt(S);
    if (T >= 0) and (T < Length(LTokMark)) and LTokMark[T] then
    begin
      LResult[LOut] := FAnchorPassKeys[APassIdx][S];
      Inc(LOut);
    end;
  end;
  SetLength(LResult, LOut);
  LPass.SetAllowedValues(TGraphCoordinate(ACell), 0, 0, LResult);
end;

procedure TInstrumentalMusicStream.ApplyPassPreferencesFast(const APassIdx: Integer;
  const ARows: TLayerPositionPreferences; const AGlobalPrefs: TLayerTokenPreferences);
var
  LModel: TWfcSequenceModel;
  LPass: TGraph;
  LTokCount, I, J, T, S, LPos, LOut, LGlobalM, LLocalM: Integer;
  LGlobalMult, LLocalMult: array of Integer;
  LChangedToks: array of Integer;
  LAddedMark: array of Boolean;
  LChangedCount: Integer;
  LPreferred: TGraphValueWeights;
  LBase, LWeight, LTotalDelta: Int64;
begin
  if Length(ARows) = 0 then Exit;
  LModel := WfcMusicVoicesModelAt(FConfig, APassIdx);
  LPass := FAnchorGraph.PassGraph[APassIdx];
  LTokCount := LModel.PublicTokenCount;
  SetLength(LGlobalMult, LTokCount);
  SetLength(LLocalMult, LTokCount);
  SetLength(LChangedToks, LTokCount);
  SetLength(LAddedMark, LTokCount);
  for T := 0 to LTokCount - 1 do
  begin
    LGlobalMult[T] := 1;
    LLocalMult[T] := 1;
    LAddedMark[T] := False;
  end;
  for I := 0 to High(AGlobalPrefs) do
  begin
    if AGlobalPrefs[I].Multiplier = 1 then Continue;
    T := LModel.FindPublicToken(AGlobalPrefs[I].Token);
    if T < 0 then
      raise EAudio.Create('Position weight mapping requires a known public token');
    LGlobalMult[T] := AGlobalPrefs[I].Multiplier;
  end;

  for I := 0 to High(ARows) do
  begin
    LPos := ARows[I].Position;
    if (LPos < 0) or (LPos >= Integer(LPass.Dimension.Width)) then
      raise EAudio.Create('Position preference lies outside graph width');
    LChangedCount := 0;
    for J := 0 to High(ARows[I].Preferences) do
    begin
      if ARows[I].Preferences[J].Multiplier = 1 then Continue;
      T := LModel.FindPublicToken(ARows[I].Preferences[J].Token);
      if T < 0 then
        raise EAudio.Create('Position weight mapping requires a known public token');
      if not LAddedMark[T] then
      begin
        LAddedMark[T] := True;
        LChangedToks[LChangedCount] := T;
        Inc(LChangedCount);
      end;
      LLocalMult[T] := ARows[I].Preferences[J].Multiplier;
    end;
    for J := 0 to High(AGlobalPrefs) do
    begin
      if AGlobalPrefs[J].Multiplier = 1 then Continue;
      T := LModel.FindPublicToken(AGlobalPrefs[J].Token);
      if (T >= 0) and (not LAddedMark[T]) and (LGlobalMult[T] > 1) then
      begin
        LAddedMark[T] := True;
        LChangedToks[LChangedCount] := T;
        Inc(LChangedCount);
      end;
    end;

    LOut := 0;
    LTotalDelta := 0;
    SetLength(LPreferred, 0);
    for J := 0 to LChangedCount - 1 do
    begin
      T := LChangedToks[J];
      LGlobalM := LGlobalMult[T];
      LLocalM := LLocalMult[T];
      if (LGlobalM = 1) and (LLocalM = 1) then Continue;
      if Length(FAnchorPassTokStates[APassIdx][T]) = 0 then Continue;
      SetLength(LPreferred, LOut + Length(FAnchorPassTokStates[APassIdx][T]));
      for S in FAnchorPassTokStates[APassIdx][T] do
      begin
        LBase := FAnchorPassBaseWeights[APassIdx][S];
        LWeight := LBase * LGlobalM * LLocalM;
        if LWeight > High(Integer) then
          raise EAudio.Create('Position preferred weight exceeds its signed 32-bit budget');
        LPreferred[LOut] := MakeGraphValueWeight(FAnchorPassKeys[APassIdx][S], Integer(LWeight));
        Inc(LOut);
        Inc(LTotalDelta, LWeight - LBase);
      end;
    end;
    for J := 0 to LChangedCount - 1 do
    begin
      LLocalMult[LChangedToks[J]] := 1;
      LAddedMark[LChangedToks[J]] := False;
    end;
    if FAnchorPassBaseWeightSum[APassIdx] + LTotalDelta > High(Integer) then
      raise EAudio.Create('Position preferred weight sum exceeds its signed 32-bit budget');
    if LOut > 0 then
    begin
      SetLength(LPreferred, LOut);
      LPass.SetCellValueWeights(TGraphCoordinate(LPos), 0, 0, LPreferred);
    end;
  end;
end;

function TInstrumentalMusicStream.CaptureAnchorSolvedFast(
  const ABoundaries: TWfcMusicVoicesBoundaries; const APlanningCells: Integer;
  out AGenerated: TWfcMusicVoicesGenerated; out AFailDetail: String): Boolean;
var
  I, J, LModelCount, LState, LPrevState: Integer;
  LModel: TWfcSequenceModel;
  LPass: TGraph;
begin
  Result := False;
  AFailDetail := '';
  AGenerated := Default(TWfcMusicVoicesGenerated);
  LModelCount := WfcMusicVoicesModelCount(FConfig);
  if (FAnchorGraph = nil) or (FAnchorGraph.TotalPassCount < LModelCount) then
  begin
    AFailDetail := 'cached anchor graph layout differs';
    Exit;
  end;
  SetLength(AGenerated.Layers, LModelCount);
  for I := 0 to LModelCount - 1 do
  begin
    LModel := WfcMusicVoicesModelAt(FConfig, I);
    LPass := FAnchorGraph.PassGraph[I];
    if Integer(LPass.Dimension.Width) <> APlanningCells then
    begin
      AFailDetail := 'cached anchor pass width differs';
      Exit;
    end;
    AGenerated.Layers[I].Boundary := ABoundaries[I];
    SetLength(AGenerated.Layers[I].StateIndices, APlanningCells);
    SetLength(AGenerated.Layers[I].Tokens, APlanningCells);
    LPrevState := -1;
    for J := 0 to APlanningCells - 1 do
    begin
      if LPass[TGraphCoordinate(J), 0, 0].Empty then
      begin
        AFailDetail := 'uncollapsed cell in cached anchor pass ' + IntToStr(I);
        Exit;
      end;
      LState := LookupAnchorPassState(I, LPass[TGraphCoordinate(J), 0, 0].Value);
      if (LState < 0) or (LState >= LModel.StateCount) then
      begin
        AFailDetail := 'unknown state key in cached anchor pass ' + IntToStr(I);
        Exit;
      end;
      if J = 0 then
      begin
        if ABoundaries[I].HasPrevious then
        begin
          if not LModel.StatesCompatible(ABoundaries[I].PreviousState, LState) then
          begin
            AFailDetail := 'first state violates previous frontier in pass ' + IntToStr(I);
            Exit;
          end;
        end
        else if LModel.StartCountAt(LState) <= 0 then
        begin
          AFailDetail := 'first state is not an observed start state in pass ' + IntToStr(I);
          Exit;
        end;
      end
      else if not LModel.StatesCompatible(LPrevState, LState) then
      begin
        AFailDetail := 'adjacent states incompatible in pass ' + IntToStr(I);
        Exit;
      end;
      AGenerated.Layers[I].StateIndices[J] := LState;
      AGenerated.Layers[I].Tokens[J] := LModel.PublicTokenAt(LModel.StateEmittedTokenIndexAt(LState));
      LPrevState := LState;
    end;
  end;
  Result := True;
end;

procedure TInstrumentalMusicStream.PruneAnchorByVoiceReachability(
  const AFirstCell: Int64; const ACellCount: Integer; const AGraph: TGraph);
var
  LAnchorModel, LRhythmModel, LBassModel, LLeadModel: TWfcSequenceModel;
  LAnchorReach, LRhythmReach, LBassReach, LLeadReach: array of Boolean;
  LNextAnchor, LNextRhythm, LNextBass, LNextLead: array of Boolean;
  LAnchorTokOk, LRhythmTokOk, LBassTokOk, LLeadTokOk: array of Boolean;
  LNewAnchorOk, LNewRhythmOk: array of Boolean;
  LCell, S, T, R, B, L, LAllowCount, LLocalHoldRun, LLocalChordRun: Integer;
  LNeeded: Int64;
  LBassOk, LLeadOk, LHasAtt, LHasHold, LHasDiffChord, LHasSameChord: Boolean;
  LAllowed: TWfcModelTokens;
  function ContOk(const AModelIdx, AState: Integer; const ANeeded: Int64): Boolean;
  begin
    if (not FHasFiniteContinuation) or (ANeeded <= 0) or
      (AModelIdx >= Length(FContinuations)) or (AState >= Length(FContinuations[AModelIdx])) then
      Exit(True);
    Result := (FContinuations[AModelIdx][AState] < 0) or
      (FContinuations[AModelIdx][AState] >= ANeeded);
  end;
  procedure InitReach(const AModel: TWfcSequenceModel; const ALastState: Integer;
    var AReach: array of Boolean);
  var Idx: Integer;
  begin
    for Idx := 0 to AModel.StateCount - 1 do
      if (AFirstCell = 0) and (AModel.Boundary <> wmbWrap) then
        AReach[Idx] := AModel.StartCountAt(Idx) > 0
      else if ALastState >= 0 then
        AReach[Idx] := AModel.StatesCompatible(ALastState, Idx)
      else
        AReach[Idx] := True;
  end;
  procedure AdvanceReachFast(const ASucc: array of TIntArray;
    var AReach, ANext: array of Boolean);
  var Cur, K, Dst: Integer;
  begin
    for Dst := 0 to High(ANext) do ANext[Dst] := False;
    for Cur := 0 to High(ASucc) do
    begin
      if not AReach[Cur] then Continue;
      for K := 0 to High(ASucc[Cur]) do
        ANext[ASucc[Cur][K]] := True;
    end;
    for Dst := 0 to High(AReach) do AReach[Dst] := ANext[Dst];
  end;
  function PairSupported(const AAnchorTok, ARhythmTok: Integer): Boolean;
  var BIdx, LIdx: Integer; LBOk, LLOk: Boolean;
  begin
    if FRhythmTokenMeta[ARhythmTok].ChordAction <> FAnchorMeta[AAnchorTok].ChordAction then
      Exit(False);
    LBOk := False;
    for BIdx := 0 to High(LBassTokOk) do
      if LBassTokOk[BIdx] and
        (FBassTokenMeta[BIdx].Action = FRhythmTokenMeta[ARhythmTok].BassAction) and
        ((FBassTokenMeta[BIdx].PitchMask and (not FAnchorMeta[AAnchorTok].HarmonyMask)) = 0) then
      begin
        LBOk := True;
        Break;
      end;
    if not LBOk then Exit(False);
    LLOk := False;
    for LIdx := 0 to High(LLeadTokOk) do
      if LLeadTokOk[LIdx] and
        (FLeadTokenMeta[LIdx].Action = FRhythmTokenMeta[ARhythmTok].LeadAction) and
        ((FLeadTokenMeta[LIdx].PitchMask and (not FAnchorMeta[AAnchorTok].HarmonyMask)) = 0) then
      begin
        LLOk := True;
        Break;
      end;
    Result := LLOk;
  end;
begin
  if (FOwnedAnchor = nil) or (FContextIndex < 0) or (Length(FConfig.Voices) < 3) or
    (Length(FRhythmTokenMeta) = 0) or (Length(FBassTokenMeta) = 0) or
    (Length(FLeadTokenMeta) = 0) then Exit;
  LAnchorModel := FOwnedAnchor;
  LRhythmModel := FConfig.RhythmModel;
  LBassModel := FConfig.Voices[0].Model;
  LLeadModel := FConfig.Voices[2].Model;
  SetLength(LAnchorReach, LAnchorModel.StateCount);
  SetLength(LRhythmReach, LRhythmModel.StateCount);
  SetLength(LBassReach, LBassModel.StateCount);
  SetLength(LLeadReach, LLeadModel.StateCount);
  SetLength(LNextAnchor, LAnchorModel.StateCount);
  SetLength(LNextRhythm, LRhythmModel.StateCount);
  SetLength(LNextBass, LBassModel.StateCount);
  SetLength(LNextLead, LLeadModel.StateCount);
  SetLength(LAnchorTokOk, LAnchorModel.PublicTokenCount);
  SetLength(LRhythmTokOk, LRhythmModel.PublicTokenCount);
  SetLength(LNewAnchorOk, LAnchorModel.PublicTokenCount);
  SetLength(LNewRhythmOk, LRhythmModel.PublicTokenCount);
  SetLength(LBassTokOk, LBassModel.PublicTokenCount);
  SetLength(LLeadTokOk, LLeadModel.PublicTokenCount);
  if FDaCapoRelaxed then
  begin
    InitReach(LAnchorModel, -1, LAnchorReach);
    InitReach(LRhythmModel, -1, LRhythmReach);
    InitReach(LBassModel, -1, LBassReach);
    InitReach(LLeadModel, -1, LLeadReach);
  end
  else
  begin
    InitReach(LAnchorModel, FLastAnchorState, LAnchorReach);
    InitReach(LRhythmModel, FLastRhythmState, LRhythmReach);
    InitReach(LBassModel, FLastBassState, LBassReach);
    InitReach(LLeadModel, FLastLeadState, LLeadReach);
  end;
  LLocalHoldRun := FLastChordHoldRun;
  LLocalChordRun := FLastChordRun;
  for LCell := 0 to ACellCount - 1 do
  begin
    if FDaCapoRelaxed then
      LNeeded := Min(Int64(ACellCount - 1 - LCell), FTotalCells - (AFirstCell + LCell) - 1)
    else
      LNeeded := FTotalCells - (AFirstCell + LCell) - 1;
    for T := 0 to High(LAnchorTokOk) do LAnchorTokOk[T] := False;
    for R := 0 to High(LRhythmTokOk) do LRhythmTokOk[R] := False;
    for B := 0 to High(LBassTokOk) do LBassTokOk[B] := False;
    for L := 0 to High(LLeadTokOk) do LLeadTokOk[L] := False;
    for S := 0 to LAnchorModel.StateCount - 1 do
    begin
      if LAnchorReach[S] and not ContOk(FContextIndex, S, LNeeded) then LAnchorReach[S] := False;
      if LAnchorReach[S] then LAnchorTokOk[LAnchorModel.StateEmittedTokenIndexAt(S)] := True;
    end;
    for S := 0 to LRhythmModel.StateCount - 1 do
    begin
      if LRhythmReach[S] and not ContOk(1, S, LNeeded) then LRhythmReach[S] := False;
      if LRhythmReach[S] then LRhythmTokOk[LRhythmModel.StateEmittedTokenIndexAt(S)] := True;
    end;
    for S := 0 to LBassModel.StateCount - 1 do
    begin
      if LBassReach[S] and not ContOk(2, S, LNeeded) then LBassReach[S] := False;
      if LBassReach[S] then LBassTokOk[LBassModel.StateEmittedTokenIndexAt(S)] := True;
    end;
    for S := 0 to LLeadModel.StateCount - 1 do
    begin
      if LLeadReach[S] and not ContOk(4, S, LNeeded) then LLeadReach[S] := False;
      if LLeadReach[S] then LLeadTokOk[LLeadModel.StateEmittedTokenIndexAt(S)] := True;
    end;
    for T := 0 to High(LNewAnchorOk) do LNewAnchorOk[T] := False;
    for R := 0 to High(LNewRhythmOk) do LNewRhythmOk[R] := False;
    for T := 0 to LAnchorModel.PublicTokenCount - 1 do
    begin
      if not LAnchorTokOk[T] then Continue;
      for R := 0 to LRhythmModel.PublicTokenCount - 1 do
      begin
        if not LRhythmTokOk[R] then Continue;
        if PairSupported(T, R) then
        begin
          LNewAnchorOk[T] := True;
          LNewRhythmOk[R] := True;
        end;
      end;
    end;
    { [v53-OBS-01] Anti-sustain-collapse guard: break multi-bar sustain traps
      at bar downbeats whenever a learned wmcaAttack token is reachable (relaxes
      from 12 cells to 24 cells when FSoftNudgeRelaxed so unlucky seeds still cannot
      collapse to 11 chords across a 10-minute track!). }
    LHasAtt := False;
    LHasHold := False;
    for T := 0 to High(LNewAnchorOk) do
      if LNewAnchorOk[T] then
      begin
        if FAnchorMeta[T].ChordAction = wmcaAttack then LHasAtt := True
        else if FAnchorMeta[T].ChordAction = wmcaHold then LHasHold := True;
      end;
    if ((AFirstCell + LCell) > 0) and (((AFirstCell + LCell) mod 8) = 0) and
       (((not FSoftNudgeRelaxed) and (LLocalHoldRun >= 12)) or (LLocalHoldRun >= 24)) and
       LHasAtt and LHasHold then
    begin
      for T := 0 to High(LNewAnchorOk) do
        if LNewAnchorOk[T] and (FAnchorMeta[T].ChordAction = wmcaHold) then
          LNewAnchorOk[T] := False;
      for R := 0 to High(LNewRhythmOk) do
        if LNewRhythmOk[R] and (FRhythmTokenMeta[R].ChordAction = wmcaHold) then
          LNewRhythmOk[R] := False;
      LLocalHoldRun := 0;
    end
    else if not LHasHold then
      LLocalHoldRun := 0
    else if (not LHasAtt) or (FLastChordHoldRun >= 8) then
      Inc(LLocalHoldRun);

    { [v53-OBS-04] Anti-harmonic-stagnation guard: if the song stayed on the exact
      same chord for >= 6 consecutive bars (48 cells) and a different learned chord
      is genuinely reachable on this bar downbeat, gently step out of the vamp loop. }
    if (not FSoftNudgeRelaxed) and (FLastChordKey <> '') and (FDistinctChordCount >= 2) and
       ((AFirstCell + LCell) > 0) and (((AFirstCell + LCell) mod 8) = 0) and
       (LLocalChordRun >= 48) then
    begin
      LHasDiffChord := False;
      LHasSameChord := False;
      for T := 0 to High(LNewAnchorOk) do
        if LNewAnchorOk[T] and (FAnchorMeta[T].ChordKey <> '') then
        begin
          if FAnchorMeta[T].ChordKey <> FLastChordKey then LHasDiffChord := True
          else LHasSameChord := True;
        end;
      if LHasDiffChord and LHasSameChord then
      begin
        for T := 0 to High(LNewAnchorOk) do
          if LNewAnchorOk[T] and (FAnchorMeta[T].ChordKey = FLastChordKey) then
            LNewAnchorOk[T] := False;
        LLocalChordRun := 0;
      end;
    end
    else
      Inc(LLocalChordRun);

    LAllowCount := 0;
    for T := 0 to High(LNewAnchorOk) do
    begin
      LAnchorTokOk[T] := LNewAnchorOk[T];
      if LAnchorTokOk[T] then Inc(LAllowCount);
    end;
    if LAllowCount = 0 then Exit;
    if LAllowCount < LAnchorModel.PublicTokenCount then
    begin
      SetLength(LAllowed, LAllowCount);
      LAllowCount := 0;
      for T := 0 to High(LAnchorTokOk) do
        if LAnchorTokOk[T] then
        begin
          LAllowed[LAllowCount] := LAnchorModel.PublicTokenAt(T);
          Inc(LAllowCount);
        end;
      if FAnchorGraphReady and (AGraph = FAnchorGraph) then
        IntersectPassAllowedTokensFast(FContextIndex, LCell, LAllowed)
      else
        IntersectSequenceAllowedTokens(LAnchorModel, AGraph.PassGraph[FContextIndex], LCell, LAllowed);
    end;
    LAllowCount := 0;
    for R := 0 to High(LNewRhythmOk) do
    begin
      LRhythmTokOk[R] := LNewRhythmOk[R];
      if LRhythmTokOk[R] then Inc(LAllowCount);
    end;
    if LAllowCount = 0 then Exit;
    if LAllowCount < LRhythmModel.PublicTokenCount then
    begin
      SetLength(LAllowed, LAllowCount);
      LAllowCount := 0;
      for R := 0 to High(LRhythmTokOk) do
        if LRhythmTokOk[R] then
        begin
          LAllowed[LAllowCount] := LRhythmModel.PublicTokenAt(R);
          Inc(LAllowCount);
        end;
      if FAnchorGraphReady and (AGraph = FAnchorGraph) then
        IntersectPassAllowedTokensFast(1, LCell, LAllowed)
      else
        IntersectSequenceAllowedTokens(LRhythmModel, AGraph.PassGraph[1], LCell, LAllowed);
    end;
    // Filter reachable states to those consistent with surviving anchor & rhythm tokens
    for S := 0 to LAnchorModel.StateCount - 1 do
      if LAnchorReach[S] and not LAnchorTokOk[LAnchorModel.StateEmittedTokenIndexAt(S)] then
        LAnchorReach[S] := False;
    for S := 0 to LRhythmModel.StateCount - 1 do
      if LRhythmReach[S] and not LRhythmTokOk[LRhythmModel.StateEmittedTokenIndexAt(S)] then
        LRhythmReach[S] := False;
    for S := 0 to LBassModel.StateCount - 1 do
    begin
      if not LBassReach[S] then Continue;
      B := LBassModel.StateEmittedTokenIndexAt(S);
      LBassOk := False;
      for R := 0 to High(LRhythmTokOk) do
      begin
        if (not LRhythmTokOk[R]) or (FBassTokenMeta[B].Action <> FRhythmTokenMeta[R].BassAction) then Continue;
        for T := 0 to High(LAnchorTokOk) do
          if LAnchorTokOk[T] and
            (FRhythmTokenMeta[R].ChordAction = FAnchorMeta[T].ChordAction) and
            ((FBassTokenMeta[B].PitchMask and (not FAnchorMeta[T].HarmonyMask)) = 0) then
          begin
            LBassOk := True;
            Break;
          end;
        if LBassOk then Break;
      end;
      LBassReach[S] := LBassOk;
    end;
    for S := 0 to LLeadModel.StateCount - 1 do
    begin
      if not LLeadReach[S] then Continue;
      L := LLeadModel.StateEmittedTokenIndexAt(S);
      LLeadOk := False;
      for R := 0 to High(LRhythmTokOk) do
      begin
        if (not LRhythmTokOk[R]) or (FLeadTokenMeta[L].Action <> FRhythmTokenMeta[R].LeadAction) then Continue;
        for T := 0 to High(LAnchorTokOk) do
          if LAnchorTokOk[T] and
            (FRhythmTokenMeta[R].ChordAction = FAnchorMeta[T].ChordAction) and
            ((FLeadTokenMeta[L].PitchMask and (not FAnchorMeta[T].HarmonyMask)) = 0) then
          begin
            LLeadOk := True;
            Break;
          end;
        if LLeadOk then Break;
      end;
      LLeadReach[S] := LLeadOk;
    end;
    if LCell + 1 < ACellCount then
    begin
      AdvanceReachFast(FReachSuccAnchor, LAnchorReach, LNextAnchor);
      AdvanceReachFast(FReachSuccRhythm, LRhythmReach, LNextRhythm);
      AdvanceReachFast(FReachSuccBass, LBassReach, LNextBass);
      AdvanceReachFast(FReachSuccLead, LLeadReach, LNextLead);
    end;
  end;
end;

function TInstrumentalMusicStream.ChordRhythmAnchorRows(const AFirstCell: Int64;
  const ACellCount: Integer; const ADensityRows: TLayerPositionPreferences;
  const AMaxMultiplier: Integer): TLayerPositionPreferences;
var
  LCell, I, J, LRowIdx, LBaseW, LNudge, LCombined, LCount: Integer;
  LGlobalCell, LBarPos: Int64;
  LCellPrefs: TLayerTokenPreferences;
  LIsRecent, LIsBeatRow: Boolean;
  LStates, LOrder, LBudget, LRowCost, LTokCost, LMaxToks, LUsedToks: Int64;
  LAllowedTok: array of Boolean;
  LTokObs: array of Integer;
  LBestIdx, LBestObs, S, LHarmCount, LPc: Integer;
begin
  Result := nil;
  if (FOwnedAnchor = nil) or (AMaxMultiplier < 2) then
  begin
    Result := ADensityRows;
    Exit;
  end;
  if FAnchorGraphReady then
  begin
    { Cached fast preference path runs in O(Cells * ChangedStates) with zero O(S^2)
      preparation work, so large bulk-learned multi-hour styles never bail out! }
    SetLength(LAllowedTok, Length(FAnchorMeta));
    for I := 0 to High(FAnchorMeta) do
      LAllowedTok[I] := True;
  end
  else
  begin
    LStates := FOwnedAnchor.StateCount;
    LOrder := FOwnedAnchor.Order;
    LRowCost := LStates * LStates;
    LTokCost := LRowCost * (LOrder + 1);
    // Reserve generous headroom inside MaximumLayerPreferencePreparationWork
    LBudget := (MaximumLayerPreferencePreparationWork * 3) div 4;
    LMaxToks := (LBudget - Int64(ACellCount) * LRowCost) div Max(Int64(1), LTokCost) - 2;
    if LMaxToks < 2 then
    begin
      Result := nil;
      Exit;
    end;
    SetLength(LAllowedTok, Length(FAnchorMeta));
    SetLength(LTokObs, Length(FAnchorMeta));
    for I := 0 to High(FAnchorMeta) do
    begin
      LAllowedTok[I] := False;
      LTokObs[I] := 0;
    end;
    for S := 0 to FOwnedAnchor.StateCount - 1 do
    begin
      I := FOwnedAnchor.StateEmittedTokenIndexAt(S);
      if (I >= 0) and (I < Length(LTokObs)) then
        Inc(LTokObs[I], FOwnedAnchor.StateObservationCountAt(S));
    end;
    LUsedToks := 0;
    for LRowIdx := 0 to High(ADensityRows) do
      for J := 0 to High(ADensityRows[LRowIdx].Preferences) do
      begin
        I := FOwnedAnchor.FindPublicToken(ADensityRows[LRowIdx].Preferences[J].Token);
        if (I >= 0) and (I < Length(LAllowedTok)) and (not LAllowedTok[I]) then
        begin
          LAllowedTok[I] := True;
          Inc(LUsedToks);
        end;
      end;
    if LUsedToks > LMaxToks then
    begin
      Result := nil;
      Exit;
    end;
    while LUsedToks < LMaxToks do
    begin
      LBestIdx := -1;
      LBestObs := -1;
      for I := 0 to High(FAnchorMeta) do
      begin
        if LAllowedTok[I] then Continue;
        if not ((FAnchorMeta[I].ChordAction = wmcaAttack) and (FAnchorMeta[I].ChordKey <> '')) then
          Continue;
        if LTokObs[I] > LBestObs then
        begin
          LBestObs := LTokObs[I];
          LBestIdx := I;
        end;
      end;
      if LBestIdx < 0 then Break;
      LAllowedTok[LBestIdx] := True;
      Inc(LUsedToks);
    end;
  end;
  for LCell := 0 to ACellCount - 1 do
  begin
    LGlobalCell := AFirstCell + LCell;
    LBarPos := LGlobalCell mod 8;
    LRowIdx := -1;
    for J := 0 to High(ADensityRows) do
      if ADensityRows[J].Position = LCell then
      begin
        LRowIdx := J;
        Break;
      end;
    LIsBeatRow := (LGlobalCell > 0) and (
      (LBarPos = 0) or
      ((LBarPos = 4) and (LCell < 8) and ((FLastChordRun >= 12) or (FLastChordHoldRun >= 16)))
    );
    if (LRowIdx < 0) and (not LIsBeatRow) then Continue;
    LCellPrefs := nil;
    for I := 0 to High(FAnchorMeta) do
    begin
      if not LAllowedTok[I] then Continue;
      LBaseW := 1;
      if LRowIdx >= 0 then
        for J := 0 to High(ADensityRows[LRowIdx].Preferences) do
          if ADensityRows[LRowIdx].Preferences[J].Token = FAnchorMeta[I].Token then
          begin
            LBaseW := ADensityRows[LRowIdx].Preferences[J].Multiplier;
            Break;
          end;
      LNudge := 1;
      if (LGlobalCell > 0) and (FAnchorMeta[I].ChordAction = wmcaAttack) and (FAnchorMeta[I].ChordKey <> '') then
      begin
        LHarmCount := 0;
        for LPc := 0 to 11 do
          if (FAnchorMeta[I].HarmonyMask and (Cardinal(1) shl LPc)) <> 0 then
            Inc(LHarmCount);
        if LBarPos = 0 then
        begin
          if (FDistinctChordCount >= 2) and (FAnchorMeta[I].ChordKey <> FLastChordKey) then
          begin
            LIsRecent := (FDistinctChordCount >= 3) and
              ((FAnchorMeta[I].ChordKey = FRecentChordKeys[1]) or
               (FAnchorMeta[I].ChordKey = FRecentChordKeys[2]));
            if FLastChordRun >= 48 then
            begin
              if LIsRecent then LNudge := 24 else LNudge := 40;
            end
            else if (FLastChordRun >= 24) then
            begin
              if LIsRecent then LNudge := 14 else LNudge := 24;
            end
            else if (LCell >= 8) or (FLastChordRun >= 16) or (FLastChordHoldRun >= 16) then
            begin
              if LIsRecent then LNudge := 8 else LNudge := 14;
            end
            else if (FLastChordRun >= 8) or (FLastChordHoldRun >= 12) then
            begin
              if LIsRecent then LNudge := 5 else LNudge := 10;
            end
            else
            begin
              if LIsRecent then LNudge := 2 else LNudge := 4;
            end;
            { [v53-OBS-04] Do not suppress chord movement on power chords once a vamp
              has already lasted >= 3 bars (24 cells)! }
            if FLastChordRun < 24 then
            begin
              if LHarmCount < 5 then
                LNudge := Min(LNudge, 2)
              else if LHarmCount < 7 then
                LNudge := Min(LNudge, 6);
            end;
          end
          else if FLastChordHoldRun >= 12 then
          begin
            { Re-articulate sustained chords cleanly on bar downbeats so repeating
              harmonies never degenerate into a multi-minute single-hold drone. }
            if FLastChordHoldRun >= 16 then LNudge := 12 else LNudge := 6;
          end;
        end
        else if (LBarPos = 4) and (LCell < 8) and ((FLastChordRun >= 12) or (FLastChordHoldRun >= 16)) then
        begin
          if (FDistinctChordCount >= 2) and (FAnchorMeta[I].ChordKey <> FLastChordKey) then
          begin
            if LHarmCount < 5 then LNudge := 2
            else if LHarmCount < 7 then LNudge := 4
            else LNudge := 8;
          end
          else if FLastChordHoldRun >= 16 then
            LNudge := 5;
        end;
      end;
      if LBaseW > AMaxMultiplier div Max(1, LNudge) then
        LCombined := AMaxMultiplier
      else
        LCombined := LBaseW * LNudge;
      if LCombined > 1 then
      begin
        LCount := Length(LCellPrefs);
        if LCount < MaximumLayerPreferences then
        begin
          SetLength(LCellPrefs, LCount + 1);
          LCellPrefs[LCount] := MakeLayerTokenPreference(FAnchorMeta[I].Token, LCombined);
        end;
      end;
    end;
    if Length(LCellPrefs) > 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := MakeLayerPositionPreference(LCell, LCellPrefs);
    end;
  end;
end;

procedure TInstrumentalMusicStream.RequireIdle;
begin
  if FBusy then raise EAudio.Create('Instrumental stream calls cannot reenter');
end;

function TInstrumentalMusicStream.DensityRows(const AProvider: Integer;
  const AFirstCell: Int64; const ACellCount: Integer;
  const AProgress: TWorkProgressCallback): TLayerPositionPreferences;
var
  LCell: Integer;
  LCount: Integer;
  LOffset: Integer;
  LPreferences: TLayerTokenPreferences;
begin
  Result := nil;
  if not FHasDensity then Exit;
  if (AProvider < 0) or (AProvider >= Length(FDensityProfiles)) or
    (FDensityProfiles[AProvider] = nil) or (ACellCount < 1) or
    (ACellCount > MaximumMusicDecisionCells) then
    raise EAudio.Create('Section density needs its actual bounded provider window');
  for LCell := 0 to ACellCount - 1 do
  begin
    if (LCell mod 32) = 0 then
      ReportWork(AProgress, 'instrumental_density_cells', wuItems, LCell, ACellCount);
    LOffset := SectionDensityOffsetAt(AFirstCell + LCell);
    if LOffset = 0 then Continue;
    LPreferences := TInstrumentalDensityProfile(FDensityProfiles[AProvider]).Preferences(
      LOffset, AProgress);
    if Length(LPreferences) = 0 then Continue;
    LCount := Length(Result);
    SetLength(Result, LCount + 1);
    Result[LCount] := MakeLayerPositionPreference(LCell, LPreferences);
  end;
  ReportWork(AProgress, 'instrumental_density_cells_ready', wuItems, ACellCount, ACellCount);
end;

procedure TInstrumentalMusicStream.ConfigureVoiceDensity(const AStartTick: Int64;
  const ACellCount: Integer; const AGraph: TGraph);
var
  LRows: TLayerPositionPreferences;
  LIndex: Integer;
  LPreferences: TLayerTokenPreferences;
  LDrumPreferences: TLayerTokenPreferences;
  LToken: Integer;
  LOther: Integer;
  LProvider: Integer;
  LFound: Boolean;
  LModel: TWfcSequenceModel;
  LCell, LState, LTokIdx, LAllowCount, LBoost: Integer;
  LFirstCell, LNeeded: Int64;
  LTokOk: array of Boolean;
  LAllowed: TWfcModelTokens;
  LBarRel, LCellInBar: Integer;
  LIsEndingBar, LIsDrumTacetBar, LIsHookClearCell: Boolean;
  LRowPrefs, LHoldPrefs, LRestPrefs, LAnchorPrefs: TLayerTokenPreferences;
  LHasDeadEnd: Boolean;
  LAltToken: String;
  LMaxPolicyMult, LRowBudget, LPolIdx, LScopeIdx, LPrefIdx: Integer;
  LStuckA, LStuckB: String;
  LIsStuckVoice: Boolean;

  procedure MergeCellRowPrefs(var ARows: TLayerPositionPreferences;
    const ACell: Integer; const APrefs: TLayerTokenPreferences;
    const ABudget: Integer);
  var
    LI, LJ, LK, LNewMult: Integer;
    LMatched: Boolean;
  begin
    if (Length(APrefs) = 0) or (ABudget < 2) then Exit;
    for LI := 0 to High(ARows) do
    begin
      if ARows[LI].Position <> ACell then Continue;
      for LJ := 0 to High(APrefs) do
      begin
        LMatched := False;
        for LK := 0 to High(ARows[LI].Preferences) do
        begin
          if ARows[LI].Preferences[LK].Token <> APrefs[LJ].Token then Continue;
          if ARows[LI].Preferences[LK].Multiplier <= ABudget div Max(1, APrefs[LJ].Multiplier) then
            LNewMult := ARows[LI].Preferences[LK].Multiplier * APrefs[LJ].Multiplier
          else
            LNewMult := ABudget;
          ARows[LI].Preferences[LK].Multiplier := Max(1, Min(ABudget, LNewMult));
          LMatched := True;
          Break;
        end;
        if (not LMatched) and (Length(ARows[LI].Preferences) < MaximumLayerPreferences) then
        begin
          SetLength(ARows[LI].Preferences, Length(ARows[LI].Preferences) + 1);
          ARows[LI].Preferences[High(ARows[LI].Preferences)] :=
            MakeLayerTokenPreference(APrefs[LJ].Token, Max(1, Min(ABudget, APrefs[LJ].Multiplier)));
        end;
      end;
      Exit;
    end;
    SetLength(ARows, Length(ARows) + 1);
    ARows[High(ARows)] := MakeLayerPositionPreference(ACell, Copy(APrefs));
  end;
begin
  { prune states whose structural continuation cannot reach the
    requested duration before PrepareProjectedDomains runs, and apply one
    combined soft preference set per provider (including optional harmony
    progression nudges that never narrow valid cross-pass domains). }
  LFirstCell := AStartTick div FOptions.StepTicks;
  if FOwnedAnchor <> nil then
    PruneAnchorByVoiceReachability(LFirstCell, ACellCount, AGraph);
  for LIndex := 0 to WfcMusicVoicesModelCount(FConfig) - 1 do
  begin
    if FHasFiniteContinuation and (LIndex < Length(FContinuations)) then
    begin
      LModel := WfcMusicVoicesModelAt(FConfig, LIndex);
      LHasDeadEnd := False;
      for LState := 0 to High(FContinuations[LIndex]) do
        if FContinuations[LIndex][LState] >= 0 then
        begin
          LHasDeadEnd := True;
          Break;
        end;
      if LHasDeadEnd then
      begin
        SetLength(LTokOk, LModel.PublicTokenCount);
        for LCell := 0 to ACellCount - 1 do
        begin
          if FDaCapoRelaxed then
            LNeeded := Min(Int64(ACellCount - 1 - LCell), FTotalCells - (LFirstCell + LCell) - 1)
          else
            LNeeded := FTotalCells - (LFirstCell + LCell) - 1;
          if LNeeded <= 0 then Break;
          for LTokIdx := 0 to High(LTokOk) do LTokOk[LTokIdx] := False;
          for LState := 0 to LModel.StateCount - 1 do
          begin
            if (FContinuations[LIndex][LState] < 0) or
              (FContinuations[LIndex][LState] >= LNeeded) then
            begin
              LTokIdx := LModel.FindPublicToken(LModel.ProjectStateToken(LState));
              if (LTokIdx >= 0) and (LTokIdx < Length(LTokOk)) then
                LTokOk[LTokIdx] := True;
            end;
          end;
          LAllowCount := 0;
          for LTokIdx := 0 to High(LTokOk) do
            if LTokOk[LTokIdx] then Inc(LAllowCount);
          if LAllowCount < LModel.PublicTokenCount then
          begin
            SetLength(LAllowed, LAllowCount);
            LAllowCount := 0;
            for LTokIdx := 0 to High(LTokOk) do
              if LTokOk[LTokIdx] then
              begin
                LAllowed[LAllowCount] := LModel.PublicTokenAt(LTokIdx);
                Inc(LAllowCount);
              end;
            if FAnchorGraphReady and (AGraph = FAnchorGraph) then
              IntersectPassAllowedTokensFast(LIndex, LCell, LAllowed)
            else
              IntersectSequenceAllowedTokens(LModel, AGraph.PassGraph[LIndex], LCell, LAllowed);
          end;
        end;
      end;
    end;
    LRows := nil;
    if FHasDensity and (FOwnedAnchor = nil) and (LIndex = FContextIndex) then
      LRows := DensityRows(0, AStartTick div FOptions.StepTicks, ACellCount, FVoiceProgress)
    else if FHasDensity and ((FContextIndex < 0) or ((FOwnedAnchor <> nil) and (not FHasAutoArc))) and (LIndex = 1) then
      LRows := DensityRows(1, AStartTick div FOptions.StepTicks, ACellCount, FVoiceProgress);
    LPreferences := Copy(FProviderPreferences[LIndex]);
    LMaxPolicyMult := 1;
    for LPrefIdx := 0 to High(LPreferences) do
      if LPreferences[LPrefIdx].Multiplier > LMaxPolicyMult then
        LMaxPolicyMult := LPreferences[LPrefIdx].Multiplier;
    if Length(FPolicies) > 0 then
    begin
      for LPolIdx := 0 to High(FPolicies) do
        if FPolicies[LPolIdx].Key = FPolicyKeys[LIndex] then
        begin
          for LPrefIdx := 0 to High(FPolicies[LPolIdx].Preferences) do
            if FPolicies[LPolIdx].Preferences[LPrefIdx].Multiplier > 1 then
              LMaxPolicyMult := Min(MaximumLayerPreferenceMultiplier,
                LMaxPolicyMult * FPolicies[LPolIdx].Preferences[LPrefIdx].Multiplier);
          for LScopeIdx := 0 to High(FPolicies[LPolIdx].Scopes) do
            for LPrefIdx := 0 to High(FPolicies[LPolIdx].Scopes[LScopeIdx].Preferences) do
              if FPolicies[LPolIdx].Scopes[LScopeIdx].Preferences[LPrefIdx].Multiplier > 1 then
              begin
                LMaxPolicyMult := Min(MaximumLayerPreferenceMultiplier,
                  LMaxPolicyMult * FPolicies[LPolIdx].Scopes[LScopeIdx].Preferences[LPrefIdx].Multiplier);
                Break;
              end;
        end;
    end;
    LRowBudget := MaximumLayerPreferenceMultiplier div Max(1, LMaxPolicyMult);
    if (FOwnedAnchor <> nil) and (not FSoftNudgeRelaxed) and (LIndex = FContextIndex) then
      LRows := ChordRhythmAnchorRows(LFirstCell, ACellCount, LRows, LRowBudget);
    if (FOwnedAnchor <> nil) and (not FSoftNudgeRelaxed) and
      (FAnchorSegIndex > 0) and
      ((FLastLeadActiveCount <= 1) or (FLastLeadRestRun >= 12)) and
      (LRowBudget >= 2) and (Length(LRows) = 0) and
      ((LIndex = 1) or (LIndex = 4)) then
    begin
      { Lead sparsity recovery: when Graph 1's Lead voice fell into an extended
        rest loop, softly boost learned non-rest Lead attack tokens on beat cells
        (never restricting domains, relaxing cleanly on attempts >= 8). }
      LModel := WfcMusicVoicesModelAt(FConfig, LIndex);
      LBoost := Min(6, LRowBudget);
      LDrumPreferences := nil;
      if (LIndex = 1) and (Length(FRhythmTokenMeta) = LModel.PublicTokenCount) then
      begin
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
          if (FRhythmTokenMeta[LTokIdx].LeadAction = wmcaAttack) and
             (Length(LDrumPreferences) < MaximumLayerPreferences) then
          begin
            SetLength(LDrumPreferences, Length(LDrumPreferences) + 1);
            LDrumPreferences[High(LDrumPreferences)] :=
              MakeLayerTokenPreference(LModel.PublicTokenAt(LTokIdx), LBoost);
          end;
      end
      else if (LIndex = 4) and (Length(FLeadTokenMeta) = LModel.PublicTokenCount) then
      begin
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
          if (FLeadTokenMeta[LTokIdx].Action = wmcaAttack) and
             (Length(LDrumPreferences) < MaximumLayerPreferences) then
          begin
            SetLength(LDrumPreferences, Length(LDrumPreferences) + 1);
            LDrumPreferences[High(LDrumPreferences)] :=
              MakeLayerTokenPreference(LModel.PublicTokenAt(LTokIdx), LBoost);
          end;
      end;
      if Length(LDrumPreferences) > 0 then
      begin
        for LCell := 0 to ACellCount - 1 do
          if (((LFirstCell + LCell) mod 2) = 0) then
          begin
            SetLength(LRows, Length(LRows) + 1);
            LRows[High(LRows)] := MakeLayerPositionPreference(LCell, Copy(LDrumPreferences));
          end;
      end;
      LDrumPreferences := nil;
    end;
    if (FOwnedAnchor <> nil) and (not FSoftNudgeRelaxed) and
      (((LIndex = 2) and FBassStuck) or ((LIndex = 4) and FLeadStuck)) and
      (LRowBudget >= 2) then
    begin
      LIsStuckVoice := True;
      if LIndex = 2 then
      begin
        LStuckA := FStuckBassTokens[0];
        LStuckB := FStuckBassTokens[1];
      end
      else
      begin
        LStuckA := FStuckLeadTokens[0];
        LStuckB := FStuckLeadTokens[1];
      end;
      LModel := WfcMusicVoicesModelAt(FConfig, LIndex);
      if LIsStuckVoice and (LModel.PublicTokenCount >= 4) and
        (FAnchorGraphReady or
         (Int64(LModel.StateCount) * LModel.StateCount * (LModel.Order + 1) *
          (LModel.PublicTokenCount + 1) <= (MaximumLayerPreferencePreparationWork div 2))) then
      begin
        LBoost := Min(4, LRowBudget);
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
        begin
          LAltToken := LModel.PublicTokenAt(LTokIdx);
          if (LAltToken = LStuckA) or (LAltToken = LStuckB) then Continue;
          LFound := False;
          for LProvider := 0 to High(LPreferences) do
          begin
            if LPreferences[LProvider].Token <> LAltToken then Continue;
            if LPreferences[LProvider].Multiplier <= LRowBudget div LBoost then
              LPreferences[LProvider].Multiplier := LPreferences[LProvider].Multiplier * LBoost
            else
              LPreferences[LProvider].Multiplier := LRowBudget;
            LFound := True;
            Break;
          end;
          if not LFound then
          begin
            SetLength(LPreferences, Length(LPreferences) + 1);
            LPreferences[High(LPreferences)] := MakeLayerTokenPreference(LAltToken, LBoost);
          end;
        end;
        if (Length(LRows) = 0) and (Length(LPreferences) > 0) then
          for LCell := 0 to ACellCount - 1 do
            if (((LFirstCell + LCell) mod 2) = 0) then
            begin
              SetLength(LRows, Length(LRows) + 1);
              LRows[High(LRows)] := MakeLayerPositionPreference(LCell, nil);
            end;
      end;
    end;
    if (FOwnedAnchor = nil) and (LIndex = 0) and (FOptions.MaxSingleHarmonySharePercent >= 25) and
      (FOptions.MaxSingleHarmonySharePercent <= 95) and
      (FHeldHarmonyToken <> '') and (FHeldHarmonyStrength > 0) then
    begin
      LModel := WfcMusicVoicesModelAt(FConfig, 0);
      if LModel.PublicTokenCount >= 3 then
      begin
        if FHeldHarmonyStrength >= 2 then LBoost := 8 else LBoost := 4;
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
        begin
          LAltToken := LModel.PublicTokenAt(LTokIdx);
          if LAltToken = FHeldHarmonyToken then Continue;
          LFound := False;
          for LProvider := 0 to High(LPreferences) do
          begin
            if LPreferences[LProvider].Token <> LAltToken then Continue;
            if LPreferences[LProvider].Multiplier <= MaximumLayerPreferenceMultiplier div LBoost then
              LPreferences[LProvider].Multiplier := LPreferences[LProvider].Multiplier * LBoost
            else
              LPreferences[LProvider].Multiplier := MaximumLayerPreferenceMultiplier;
            LFound := True;
            Break;
          end;
          if not LFound then
          begin
            SetLength(LPreferences, Length(LPreferences) + 1);
            LPreferences[High(LPreferences)] := MakeLayerTokenPreference(LAltToken, LBoost);
          end;
        end;
      end;
    end;
    { Fundamental Native Graph 1 WFC Coupling from Solved Production, Phrase & Cadence Passes:
      1) Harmony chord pass (LIndex = 0): cad_turnaround/cad_lift prefer non-anchor
         corpus chords; solved pskOutro ending bar step 0 prefers tonic/anchor chord.
      2) Bass voice pass (LIndex = 2): solved pskOutro ending bar steps 2..7 prefer
         hold/rest so the final downbeat resolves into the release tail.
      3) Harmony voice pass (LIndex = 3): returning hook answers prefer sustained
         hold tokens on off-beats (clearance); pskOutro ending bar steps 1..7 prefer hold/rest.
      4) Lead voice pass (LIndex = 4): pcdTacet prefers rest across ALL 8 cells;
         prBreath prefers rest on even/phrase-tail cells; pskOutro ending bar steps 2..7
         prefer hold/rest.
      All row preferences merge cleanly into LRows via MergeCellRowPrefs so existing
      density/anchor rows never suppress Graph 2/3 coupling! }
    if (not FSoftNudgeRelaxed) and (LRowBudget >= 2) and
       ((FPhrasePlan.Enabled and FPhrasePlan.Solved and (Length(FPhrasePlan.Phrases) > 0)) or
        (FProductionPlan.Enabled and FProductionPlan.Solved and (Length(FProductionPlan.Bars) >= 8))) then
    begin
      if LIndex = 0 then
      begin
        LModel := WfcMusicVoicesModelAt(FConfig, 0);
        if LModel.PublicTokenCount >= 2 then
        begin
          if FHeldHarmonyToken <> '' then LStuckA := FHeldHarmonyToken
          else LStuckA := LModel.PublicTokenAt(0);
          LBoost := Min(3, LRowBudget);
          LRowPrefs := nil;
          if LModel.PublicTokenCount >= 3 then
          begin
            for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
            begin
              LAltToken := LModel.PublicTokenAt(LTokIdx);
              if (LAltToken = LStuckA) or (Length(LRowPrefs) >= MaximumLayerPreferences) then Continue;
              SetLength(LRowPrefs, Length(LRowPrefs) + 1);
              LRowPrefs[High(LRowPrefs)] := MakeLayerTokenPreference(LAltToken, LBoost);
            end;
          end;
          LAnchorPrefs := nil;
          for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
            if LModel.PublicTokenAt(LTokIdx) = LStuckA then
            begin
              SetLength(LAnchorPrefs, 1);
              LAnchorPrefs[0] := MakeLayerTokenPreference(LStuckA, Min(5, LRowBudget));
              Break;
            end;
          for LCell := 0 to ACellCount - 1 do
          begin
            LBarRel := Integer(((LFirstCell + LCell) div 8) - FProdWindowStartBar);
            LCellInBar := Integer((LFirstCell + LCell) mod 8);
            LIsEndingBar := IsProductionEndingBar(FProductionPlan, LBarRel);
            if LIsEndingBar and (LCellInBar = 0) and (Length(LAnchorPrefs) > 0) then
              MergeCellRowPrefs(LRows, LCell, LAnchorPrefs, LRowBudget)
            else if (not LIsEndingBar) and FPhrasePlan.Enabled and FPhrasePlan.Solved and
                    (Length(LRowPrefs) > 0) then
            begin
              LProvider := LBarRel div 2;
              LTokIdx := Integer((LFirstCell + LCell) mod 16);
              if (LProvider >= 0) and (LProvider <= High(FPhrasePlan.Phrases)) and
                 (((FPhrasePlan.Phrases[LProvider].Cadence = pcadTurnaround) and (LTokIdx in [12, 14])) or
                  ((FPhrasePlan.Phrases[LProvider].Cadence = pcadLift) and (LTokIdx = 8))) then
                MergeCellRowPrefs(LRows, LCell, LRowPrefs, LRowBudget);
            end;
          end;
        end;
      end
      else if (LIndex = 2) and (Length(FRoleNames) >= 1) and
              FProductionPlan.Enabled and FProductionPlan.Solved and (Length(FProductionPlan.Bars) >= 8) then
      begin
        LModel := WfcMusicVoicesModelAt(FConfig, 2);
        LBoost := Min(4, LRowBudget);
        LHoldPrefs := nil;
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
        begin
          LAltToken := LModel.PublicTokenAt(LTokIdx);
          if ((LAltToken = 'wme1:1:r') or (Copy(LAltToken, 1, 9) = 'wme1:1:h:')) and
             (Length(LHoldPrefs) < MaximumLayerPreferences) then
          begin
            SetLength(LHoldPrefs, Length(LHoldPrefs) + 1);
            LHoldPrefs[High(LHoldPrefs)] := MakeLayerTokenPreference(LAltToken, LBoost);
          end;
        end;
        if Length(LHoldPrefs) > 0 then
          for LCell := 0 to ACellCount - 1 do
          begin
            LBarRel := Integer(((LFirstCell + LCell) div 8) - FProdWindowStartBar);
            LCellInBar := Integer((LFirstCell + LCell) mod 8);
            if IsProductionEndingBar(FProductionPlan, LBarRel) and (LCellInBar >= 2) then
              MergeCellRowPrefs(LRows, LCell, LHoldPrefs, LRowBudget);
          end;
      end
      else if (LIndex = 3) and (Length(FRoleNames) >= 2) then
      begin
        LModel := WfcMusicVoicesModelAt(FConfig, 3);
        LHoldPrefs := nil;
        LRowPrefs := nil;
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
        begin
          LAltToken := LModel.PublicTokenAt(LTokIdx);
          if (Copy(LAltToken, 1, 9) = 'wme1:1:h:') and (Length(LHoldPrefs) < MaximumLayerPreferences) then
          begin
            SetLength(LHoldPrefs, Length(LHoldPrefs) + 1);
            LHoldPrefs[High(LHoldPrefs)] := MakeLayerTokenPreference(LAltToken, Min(3, LRowBudget));
          end;
          if ((LAltToken = 'wme1:1:r') or (Copy(LAltToken, 1, 9) = 'wme1:1:h:')) and
             (Length(LRowPrefs) < MaximumLayerPreferences) then
          begin
            SetLength(LRowPrefs, Length(LRowPrefs) + 1);
            LRowPrefs[High(LRowPrefs)] := MakeLayerTokenPreference(LAltToken, Min(4, LRowBudget));
          end;
        end;
        for LCell := 0 to ACellCount - 1 do
        begin
          LBarRel := Integer(((LFirstCell + LCell) div 8) - FProdWindowStartBar);
          LCellInBar := Integer((LFirstCell + LCell) mod 8);
          LIsEndingBar := IsProductionEndingBar(FProductionPlan, LBarRel);
          if LIsEndingBar and (LCellInBar >= 1) and (Length(LRowPrefs) > 0) then
            MergeCellRowPrefs(LRows, LCell, LRowPrefs, LRowBudget)
          else if (not LIsEndingBar) and ((LCellInBar and 1) = 1) and
                  (Length(LHoldPrefs) > 0) and FPhrasePlan.Enabled and FPhrasePlan.Solved then
          begin
            LProvider := LBarRel div 2;
            LIsHookClearCell := (LProvider >= 0) and (LProvider <= High(FPhrasePlan.Phrases)) and
              (FPhrasePlan.Phrases[LProvider].PlaysHook or FPhrasePlan.Phrases[LProvider].IsHookReturn) and
              (FPhrasePlan.Phrases[LProvider].Density <> pcdTacet);
            if LIsHookClearCell then
              MergeCellRowPrefs(LRows, LCell, LHoldPrefs, LRowBudget);
          end;
        end;
      end
      else if (LIndex = 4) and (Length(FRoleNames) >= 3) then
      begin
        LModel := WfcMusicVoicesModelAt(FConfig, 4);
        LRestPrefs := nil;
        LRowPrefs := nil;
        LHoldPrefs := nil;
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
        begin
          LAltToken := LModel.PublicTokenAt(LTokIdx);
          if LAltToken = 'wme1:1:r' then
          begin
            SetLength(LRestPrefs, 1);
            LRestPrefs[0] := MakeLayerTokenPreference('wme1:1:r', Min(6, LRowBudget));
            SetLength(LRowPrefs, 1);
            LRowPrefs[0] := MakeLayerTokenPreference('wme1:1:r', Min(3, LRowBudget));
          end;
          if ((LAltToken = 'wme1:1:r') or (Copy(LAltToken, 1, 9) = 'wme1:1:h:')) and
             (Length(LHoldPrefs) < MaximumLayerPreferences) then
          begin
            SetLength(LHoldPrefs, Length(LHoldPrefs) + 1);
            LHoldPrefs[High(LHoldPrefs)] := MakeLayerTokenPreference(LAltToken, Min(4, LRowBudget));
          end;
        end;
        for LCell := 0 to ACellCount - 1 do
        begin
          LBarRel := Integer(((LFirstCell + LCell) div 8) - FProdWindowStartBar);
          LCellInBar := Integer((LFirstCell + LCell) mod 8);
          LIsEndingBar := IsProductionEndingBar(FProductionPlan, LBarRel);
          if LIsEndingBar and (LCellInBar >= 2) and (Length(LHoldPrefs) > 0) then
            MergeCellRowPrefs(LRows, LCell, LHoldPrefs, LRowBudget)
          else if FPhrasePlan.Enabled and FPhrasePlan.Solved then
          begin
            LProvider := LBarRel div 2;
            if (LProvider >= 0) and (LProvider <= High(FPhrasePlan.Phrases)) then
            begin
              if (FPhrasePlan.Phrases[LProvider].Density = pcdTacet) and (Length(LRestPrefs) > 0) then
                MergeCellRowPrefs(LRows, LCell, LRestPrefs, LRowBudget)
              else if (FPhrasePlan.Phrases[LProvider].Role = prBreath) and
                      (((LCellInBar mod 2) = 0) or (LCellInBar >= 6)) and
                      (Length(LRowPrefs) > 0) then
                MergeCellRowPrefs(LRows, LCell, LRowPrefs, LRowBudget);
            end;
          end;
        end;
      end;
    end;
    for LOther := 0 to High(FDefinitions) do
    begin
      if LIndex <> FDrumModelIndices[LOther] then Continue;
      if FHasDensity then
        LRows := DensityRows(LOther + 2, AStartTick div FOptions.StepTicks,
          ACellCount, FVoiceProgress);
      { Graph 2 -> Graph 1 drum tacet & outro ending bar rest coupling }
      if (not FSoftNudgeRelaxed) and FProductionPlan.Enabled and FProductionPlan.Solved and
         (LRowBudget >= 2) then
      begin
        LModel := WfcMusicVoicesModelAt(FConfig, LIndex);
        LRestPrefs := nil;
        for LTokIdx := 0 to LModel.PublicTokenCount - 1 do
          if LModel.PublicTokenAt(LTokIdx) = 'rest' then
          begin
            SetLength(LRestPrefs, 1);
            LRestPrefs[0] := MakeLayerTokenPreference('rest', Min(6, LRowBudget));
            Break;
          end;
        if Length(LRestPrefs) > 0 then
          for LCell := 0 to ACellCount - 1 do
          begin
            LBarRel := Integer(((LFirstCell + LCell) div 8) - FProdWindowStartBar);
            LCellInBar := Integer((LFirstCell + LCell) mod 8);
            LIsEndingBar := IsProductionEndingBar(FProductionPlan, LBarRel);
            LIsDrumTacetBar := (LBarRel >= 0) and (LBarRel <= High(FProductionPlan.Bars)) and
              (FProductionPlan.Bars[LBarRel].DrumPhrase = dprSparse) and
              (FProductionPlan.Bars[LBarRel].GroovePattern = pgkSparse) and
              FOptions.LearnedProduction.Valid and FOptions.LearnedProduction.HasLearnedGroove and
              (FOptions.LearnedProduction.AvgDrumHits <= 0.15);
            if LIsDrumTacetBar or (LIsEndingBar and (LCellInBar >= 1)) then
              MergeCellRowPrefs(LRows, LCell, LRestPrefs, LRowBudget);
          end;
      end;
      LDrumPreferences := PercussionPreferences(FDefinitions[LOther]);
      for LToken := 0 to High(LDrumPreferences) do
      begin
        LFound := False;
        for LProvider := 0 to High(LPreferences) do
        begin
          if LPreferences[LProvider].Token <> LDrumPreferences[LToken].Token then Continue;
          if LPreferences[LProvider].Multiplier > MaximumLayerPreferenceMultiplier div
            LDrumPreferences[LToken].Multiplier then
            raise EAudio.Create('Saved drum preference and hit weight exceed the combined weight budget');
          LPreferences[LProvider].Multiplier := LPreferences[LProvider].Multiplier *
            LDrumPreferences[LToken].Multiplier;
          LFound := True;
        end;
        if not LFound then
        begin
          SetLength(LPreferences, Length(LPreferences) + 1);
          LPreferences[High(LPreferences)] := LDrumPreferences[LToken];
        end;
      end;
    end;
    if Length(FPolicies) > 0 then
    begin
      LRows := InstrumentalPolicyRows(FPolicies, FPolicyKeys[LIndex],
        AStartTick div FOptions.StepTicks, ACellCount, LPreferences, LRows, FVoiceProgress);
      LPreferences := nil;
    end;
    if (Length(LRows) > 0) or (Length(LPreferences) > 0) then
    begin
      if FAnchorGraphReady and (AGraph = FAnchorGraph) then
        ApplyPassPreferencesFast(LIndex, LRows, LPreferences)
      else
        ApplySequencePositionPreferences(WfcMusicVoicesModelAt(FConfig, LIndex),
          AGraph.PassGraph[LIndex], LRows, LPreferences, FVoiceProgress);
    end;
  end;
end;

function TInstrumentalMusicStream.FormProviderIndex(const AKey: String): Integer;
var I: Integer;
begin
  if AKey = 'harmony' then Exit(0);
  if AKey = 'rhythm' then Exit(1);
  for I := 0 to High(FRoleNames) do
    if AKey = FRoleNames[I] then Exit(I + 2);
  for I := 0 to High(FDefinitions) do
    if AKey = FDefinitions[I].Name then Exit(FDrumModelIndices[I]);
  raise EAudio.Create('Retained motif refers to an unknown musical provider');
end;

function TInstrumentalMusicStream.SolveAnchorSegment(const ACellCount, APlanningCells: Integer;
  const AObserver: TWfcSolveObserver; out AReport: TGraphNegotiationReport;
  out AGenerated: TWfcMusicVoicesGenerated; out AFrames: TWfcMusicEnsembleFrames;
  out AFailure: String): Boolean;
var
  LAllConstraints: TWfcMusicVoicesStreamConstraints;
  LBounds: TWfcMusicVoicesBoundaries;
  LGraph: TGraph;
  LPrepared: TGraphPreparedDomains;
  LPrepReport: TGraphDomainPreparationReport;
  LSearch: TGraphNegotiationOptions;
  LCapture: TWfcMusicVoicesValidationReport;
  LBaseSeed, LTrySeed: TGraphSeed;
  LModelCount, LVoiceCount, LAttempt, I, J, K: Integer;
  LLocal: TWfcMusicArrangementWide;
  LFound, LUseCache: Boolean;
  LVoice: TWfcMusicEnsembleFrame;
  LFastCaptureErr: String;
begin
  Result := False;
  AReport := Default(TGraphNegotiationReport);
  AGenerated := Default(TWfcMusicVoicesGenerated);
  AFrames := nil;
  AFailure := '';
  if FVoices.Status = wmasCancelled then
  begin
    AFailure := 'cancelled';
    Exit;
  end;
  LUseCache := not FOptions.DisableAnchorGraphCache;
  LModelCount := WfcMusicVoicesModelCount(FConfig);
  LVoiceCount := Length(FConfig.Voices);
  if Length(FAnchorFrontier) <> LModelCount then
    SetLength(FAnchorFrontier, LModelCount);
  SetLength(LBounds, LModelCount);
  LAllConstraints := FVoices.CopyConstraints;
  LBaseSeed := WfcMusicArrangementSectionSeed(FOptions.Seed, FAnchorSegIndex);
  try
    for LAttempt := 0 to 15 do
    begin
      if FVoices.Status = wmasCancelled then
      begin
        AFailure := 'cancelled';
        Exit;
      end;
      { Attempts 0..11 continue strictly from the previous segment's frontier.
        If a short through-composed recording (e.g. solo classical sonata)
        exhausts its finite non-looping chain, attempts 12..15 perform a clean
        learned-start cadence restart (da capo) using only actual learned states. }
      for I := 0 to LModelCount - 1 do
        if FAnchorHasPrev and (LAttempt < 12) then
          LBounds[I] := MakeWfcSequenceContinuingSegmentBoundary(FAnchorFrontier[I], False)
        else
          LBounds[I] := MakeWfcSequenceInitialSegmentBoundary(False);
      if LAttempt = 0 then
        LTrySeed := LBaseSeed
      else
        LTrySeed := LBaseSeed xor Mul32Wrap(Cardinal(LAttempt), $9E3779B9);
      FSoftNudgeRelaxed := (LAttempt >= 8);
      FDaCapoRelaxed := (LAttempt >= 12);
      if LUseCache then
      begin
        PrepareCachedAnchorGraph(APlanningCells, LTrySeed, LBounds);
        LGraph := FAnchorGraph;
      end
      else
        LGraph := BuildWfcMusicVoicesSegmentGraph(FConfig, APlanningCells, LTrySeed, LBounds);
      try
        for I := 0 to High(LAllConstraints) do
        begin
          LLocal := LAllConstraints[I].Position - FPlannedCells;
          if (LLocal >= 0) and (LLocal < APlanningCells) then
          begin
            if LUseCache then
              IntersectPassAllowedTokensFast(LAllConstraints[I].ModelIndex,
                Integer(LLocal), LAllConstraints[I].AllowedTokens)
            else
              IntersectSequenceAllowedTokens(
                WfcMusicVoicesModelAt(FConfig, LAllConstraints[I].ModelIndex),
                LGraph.PassGraph[LAllConstraints[I].ModelIndex], Integer(LLocal),
                LAllConstraints[I].AllowedTokens);
          end;
        end;
        LGraph.SwitchToPass(WfcMusicVoicesPassLabel(0));
        ConfigureVoiceDensity(FPlannedCells * FOptions.StepTicks, APlanningCells, LGraph);
        if FVoices.Status = wmasCancelled then
        begin
          AFailure := 'cancelled';
          Exit;
        end;
        if not LGraph.PrepareProjectedDomains(LPrepared, LPrepReport, AObserver) then
        begin
          AReport.Status := gnsContradiction;
          AReport.FinalReport.Status := gssContradiction;
          AReport.FinalReport.FailedPassIndex := LPrepReport.FailedPassIndex;
          AFailure := 'projected-domain preparation found a contradiction in pass ' +
            IntToStr(LPrepReport.FailedPassIndex) + ' at cell ' +
            IntToStr(LPrepReport.FailedEntryIndex);
          if FAnchorHasPrev and (LAttempt < 12) then Continue;
          Exit;
        end;
        for I := 0 to High(LPrepared) do
          for J := 0 to High(LPrepared[I].Cells) do
            LGraph.PassGraph[I].SetAllowedValues(TGraphCoordinate(J), 0, 0,
              LPrepared[I].Cells[J]);
        LSearch := DefaultGraphNegotiationOptions;
        LSearch.SolveOptions.MaxBacktracks := Max(FOptions.MaxBacktracks, 512);
        if LAttempt < 12 then
          LSearch.MaxPassBacktracks := Min(Max(FOptions.MaxPassBacktracks, 8), 8)
        else
          LSearch.MaxPassBacktracks := Max(FOptions.MaxPassBacktracks, 32);
        if LGraph.TrySolveNegotiated(LSearch, AReport, AObserver) then
        begin
          if FVoices.Status = wmasCancelled then
          begin
            AFailure := 'cancelled';
            Exit;
          end;
          if LUseCache then
          begin
            if not CaptureAnchorSolvedFast(LBounds, APlanningCells, AGenerated, LFastCaptureErr) then
              raise EAudio.Create('invalid captured voices: ' + LFastCaptureErr);
          end
          else if not CaptureSolvedWfcMusicVoices(FConfig, LGraph, LBounds, AGenerated, LCapture) then
            raise EAudio.Create('invalid captured voices: ' + LCapture.Issue.Detail);
          for I := 0 to High(LAllConstraints) do
          begin
            LLocal := LAllConstraints[I].Position - FPlannedCells;
            if (LLocal < 0) or (LLocal >= APlanningCells) then Continue;
            LFound := False;
            for J := 0 to High(LAllConstraints[I].AllowedTokens) do
              if LAllConstraints[I].AllowedTokens[J] =
                  AGenerated.Layers[LAllConstraints[I].ModelIndex].Tokens[Integer(LLocal)] then
                LFound := True;
            if not LFound then
              raise EAudio.Create('captured token violates a global constraint');
          end;
          for I := 0 to LModelCount - 1 do
          begin
            FAnchorFrontier[I] := AGenerated.Layers[I].StateIndices[ACellCount - 1];
            SetLength(AGenerated.Layers[I].Tokens, ACellCount);
            SetLength(AGenerated.Layers[I].StateIndices, ACellCount);
          end;
          FAnchorHasPrev := True;
          Inc(FAnchorSegIndex);
          SetLength(AFrames, ACellCount);
          for I := 0 to ACellCount - 1 do
          begin
            SetLength(AFrames[I].Voices, LVoiceCount);
            for K := 0 to LVoiceCount - 1 do
            begin
              LVoice := DecodeWfcMusicEnsembleFrame(AGenerated.Layers[K + 2].Tokens[I]);
              AFrames[I].Voices[K] := LVoice.Voices[0];
            end;
          end;
          Result := True;
          Exit;
        end
        else
          AFailure := 'finite segment search failed (status ' +
            IntToStr(Ord(AReport.Status)) + ') at segment ' + IntToStr(FAnchorSegIndex);
      finally
        if not LUseCache then
          LGraph.Free;
      end;
    end;
  finally
    FSoftNudgeRelaxed := False;
    FDaCapoRelaxed := False;
  end;
end;

function TInstrumentalMusicStream.PlanNextSegment(
  const AProgress: TWorkProgressCallback): TInstrumentalPendingSegment;
var
  LBridge: TWfcSolveProgressBridge;
  LVoiceReport: TGraphNegotiationReport;
  LSegment: TWfcMusicVoicesSegment;
  LAnchorGenerated: TWfcMusicVoicesGenerated;
  LAnchorFailure: String;
  LAnchorSolved: Boolean;
  LMasks: TVoiceMasks;
  LMask: TWfcSequenceTokenConstraint;
  LProvider, I, J, LPlanningCells, LWindowCells, LCellCount: Integer;
  LBindCell: Int64;
  LFrames: TWfcMusicEnsembleFrames;
  LDrumCellTokens: TWfcModelTokens;
  LDrumTokens: TInstrumentalTokenStreams;
  LDecisions: TMusicDecisionChunk;
  LFutureRetained: TMusicDecisionProviders;
  LClock: TIncrementalTempoClock;
  LClockState: TTempoClockSnapshot;
  LFrame: TChordFrame;
  LCell, LUsedCells, LStepTempoUs: Integer;
  LFrameCount, LFrameAt, LRemaining, LExtraCells: Int64;
  LKnownProvider: Boolean;
  LHarmonyGen: TWfcGeneratedSequenceSegment;
  LAnchorGen, LRhythmGen, LBassGen, LLeadGen: TWfcGeneratedSequenceSegment;
  LDomToken: String;
  LDomCount, LCurCount, LShareThresh, LEnergyOffset: Integer;
  LAnchorIdx, LLeadActiveInSeg: Integer;
  procedure CheckVoicePingPong(const ATokens: TWfcModelTokens;
    out AStuck: Boolean; var ATop0, ATop1: String);
  var
    U: TWfcModelTokens;
    C: array of Integer;
    Idx, Jdx, Best0, Best1, BestC0, BestC1, NonRest: Integer;
    Found: Boolean;
  begin
    AStuck := False;
    ATop0 := '';
    ATop1 := '';
    if Length(ATokens) < 8 then Exit;
    U := nil;
    C := nil;
    NonRest := 0;
    for Idx := 0 to High(ATokens) do
    begin
      if Pos(':r', ATokens[Idx]) > 0 then Continue;
      Inc(NonRest);
      Found := False;
      for Jdx := 0 to High(U) do
        if U[Jdx] = ATokens[Idx] then
        begin
          Inc(C[Jdx]);
          Found := True;
          Break;
        end;
      if not Found then
      begin
        SetLength(U, Length(U) + 1);
        SetLength(C, Length(C) + 1);
        U[High(U)] := ATokens[Idx];
        C[High(C)] := 1;
      end;
    end;
    if (NonRest < 8) or (Length(U) = 0) then Exit;
    Best0 := -1; BestC0 := 0;
    Best1 := -1; BestC1 := 0;
    for Idx := 0 to High(U) do
    begin
      if C[Idx] > BestC0 then
      begin
        Best1 := Best0; BestC1 := BestC0;
        Best0 := Idx; BestC0 := C[Idx];
      end
      else if C[Idx] > BestC1 then
      begin
        Best1 := Idx; BestC1 := C[Idx];
      end;
    end;
    if (BestC0 + BestC1) * 100 >= NonRest * 75 then
    begin
      AStuck := True;
      if Best0 >= 0 then ATop0 := U[Best0];
      if Best1 >= 0 then ATop1 := U[Best1];
    end;
  end;
  function LayerGenerated(const AModelIdx: Integer): TWfcGeneratedSequenceSegment;
  begin
    if FOwnedAnchor <> nil then
      Result := LAnchorGenerated.Layers[AModelIdx]
    else
      Result := LSegment.CopyGenerated(AModelIdx);
  end;
  procedure KeepProvider(const AKey: String; const AGenerated: TWfcGeneratedSequenceSegment);
  var LAt, LCell: Integer;
  begin
    LAt := Length(LDecisions.Providers);
    SetLength(LDecisions.Providers, LAt + 1);
    LDecisions.Providers[LAt].Key := AKey;
    SetLength(LDecisions.Providers[LAt].Tokens, Length(AGenerated.Tokens));
    SetLength(LDecisions.Providers[LAt].States, Length(AGenerated.StateIndices));
    for LCell := 0 to High(AGenerated.Tokens) do
      LDecisions.Providers[LAt].Tokens[LCell] := AGenerated.Tokens[LCell];
    for LCell := 0 to High(AGenerated.StateIndices) do
      LDecisions.Providers[LAt].States[LCell] := AGenerated.StateIndices[LCell];
  end;
begin
  LDecisions := Default(TMusicDecisionChunk);
  LDecisions.Version := MusicDecisionVersion;
  if FHasExpression then LDecisions.Version := MusicDecisionExpressionVersion;
  LDecisions.FirstCell := FPlannedCells;
  LDecisions.StartFrame := Min(FClock.Snapshot.FrameCount, FOptions.MusicFrames);
  LDecisions.Previous := CopyChordFrame(FPlanningPrevious);
  LCellCount := Min(Int64(FOptions.SegmentCells), FTotalCells - FPlannedCells);
  ReportWork(AProgress, 'instrumental_stream_plan', wuItems, FPlannedCells, FTotalCells);
  LPlanningCells := LCellCount;
  if (Length(FPolicies) > 0) or FHasFiniteContinuation or (FOwnedAnchor <> nil) then
    LPlanningCells := Min(Int64(FVoiceLookaheadCells), FTotalCells - FPlannedCells);
  if FForm <> nil then
    LPlanningCells := FForm.ReadyLookaheadCells(FVoiceLookaheadCells);
  if FForm <> nil then
  begin
    if LPlanningCells < LCellCount then
      raise EAudio.Create('Known future domains do not span the current musical prefix');
    LBindCell := Max(FPlannedCells, FFormBoundCells);
    while LBindCell < FPlannedCells + LPlanningCells do
    begin
      LWindowCells := FForm.WindowCellsAt(LBindCell, FPlannedCells + LPlanningCells - LBindCell);
      if not FForm.TryCopyLocksAt(LBindCell, LWindowCells, LFutureRetained) then
        raise EAudio.Create('Known future motif has no completed source decisions');
      for I := 0 to High(LFutureRetained) do
      begin
        LProvider := FormProviderIndex(LFutureRetained[I].Key);
        for LCell := 0 to LWindowCells - 1 do
          FVoices.IntersectAllowedTokens(LProvider, LBindCell + LCell,
            [LFutureRetained[I].Tokens[LCell]]);
      end;
      Inc(LBindCell, LWindowCells);
    end;
    FFormBoundCells := Max(FFormBoundCells, LBindCell);
  end;
  if Assigned(FDomainProvider) or (Length(FPolicies) > 0) then
  begin
    LBindCell := Max(FPlannedCells, FDomainBoundCells);
    if LBindCell < FPlannedCells + LPlanningCells then
    begin
      LWindowCells := FPlannedCells + LPlanningCells - LBindCell;
      if Length(FPolicies) > 0 then
      begin
        LMasks := InstrumentalPolicyMasks(FPolicies, FPolicyKeys, LBindCell, LWindowCells, AProgress);
        for LProvider := 0 to High(LMasks) do
          for LMask in LMasks[LProvider] do
            FVoices.IntersectAllowedTokens(LProvider, LBindCell + LMask.Position, LMask.AllowedTokens);
      end;
      LMasks := nil;
      if Assigned(FDomainProvider) then LMasks := FDomainProvider(LBindCell, LWindowCells);
      for LProvider := 0 to High(LMasks) do
        for LMask in LMasks[LProvider] do
        begin
          if (LMask.Position < 0) or (LMask.Position >= LWindowCells) then
            raise EAudio.Create('Authored domain lies outside its requested musical window');
          FVoices.IntersectAllowedTokens(LProvider, LBindCell + LMask.Position, LMask.AllowedTokens);
        end;
      FDomainBoundCells := FPlannedCells + LPlanningCells;
    end;
  end;
  LSegment := nil;
  LBridge := nil;
  SetLength(LDrumTokens, Length(FDefinitions));
  try
    FVoiceProgress := AProgress;
    LBridge := TWfcSolveProgressBridge.Create(AProgress);
    if FOwnedAnchor <> nil then
    begin
      LAnchorSolved := SolveAnchorSegment(LCellCount, LPlanningCells, WfcSolveObserver(LBridge),
        LVoiceReport, LAnchorGenerated, LFrames, LAnchorFailure);
      { An exhausted pass budget is not proof of contradiction. At an
        ordinary phrase boundary try a single bar with the same frontier
        and lookahead. No tokens have been committed by a failed attempt.
        Never shorten the horizon for locks, authored domains or forms. }
      if not LAnchorSolved and (LVoiceReport.Status = gnsPassBacktrackLimit) and
         (FVoices.Status <> wmasCancelled) and (LAnchorFailure <> 'cancelled') and
         (FForm = nil) and (Length(FPolicies) = 0) and not Assigned(FDomainProvider) and
         (LCellCount >= 16) and (FPlannedCells mod 8 = 0) and
         (Length(FVoices.CopyConstraints) = 0) then
      begin
        LCellCount := 8;
        LPlanningCells := Min(LPlanningCells, LCellCount + FVoiceLookaheadCells - FOptions.SegmentCells);
        LAnchorSolved := SolveAnchorSegment(LCellCount, LPlanningCells, WfcSolveObserver(LBridge),
          LVoiceReport, LAnchorGenerated, LFrames, LAnchorFailure);
        if not LAnchorSolved then
          LAnchorFailure := 'pass limit at full width, one-bar retry: ' + LAnchorFailure;
      end;
      if not LAnchorSolved then
        raise EAudio.Create('Musical frontier cannot continue at cell ' + IntToStr(FPlannedCells) +
          ', negotiation ' + IntToStr(Ord(LVoiceReport.Status)) + ', pass ' +
          IntToStr(LVoiceReport.FinalReport.FailedPassIndex) + ': ' + LAnchorFailure);
      FLastVoicePlanningCells := LPlanningCells;
    end
    else
    begin
      if FVoices.Next(LSegment, LVoiceReport, LPlanningCells,
          WfcSolveObserver(LBridge)) <> wmaspProduced then
        raise EAudio.Create('Musical frontier cannot continue at cell ' + IntToStr(FPlannedCells) +
          ', negotiation ' + IntToStr(Ord(LVoiceReport.Status)) + ', pass ' +
          IntToStr(LVoiceReport.FinalReport.FailedPassIndex) + ': ' + FVoices.Failure);
      FLastVoicePlanningCells := LSegment.PlanningCellCount;
      LFrames := LSegment.CopyFrames;
    end;
    if FContextIndex >= 0 then
    begin
      LAnchorGen := LayerGenerated(FContextIndex);
      KeepProvider(MusicalContextPassName, LAnchorGen);
      if FOwnedAnchor <> nil then
      begin
        if Length(LAnchorGen.StateIndices) > 0 then
          FLastAnchorState := LAnchorGen.StateIndices[High(LAnchorGen.StateIndices)];
        for I := 0 to High(LAnchorGen.Tokens) do
        begin
          LAnchorIdx := FOwnedAnchor.FindPublicToken(LAnchorGen.Tokens[I]);
          if (LAnchorIdx >= 0) and (LAnchorIdx < Length(FAnchorMeta)) then
          begin
            if FAnchorMeta[LAnchorIdx].ChordAction = wmcaAttack then
              FLastChordHoldRun := 0
            else if FAnchorMeta[LAnchorIdx].ChordAction = wmcaHold then
              Inc(FLastChordHoldRun)
            else
              FLastChordHoldRun := 0;
            if FAnchorMeta[LAnchorIdx].ChordKey <> '' then
            begin
              if FAnchorMeta[LAnchorIdx].ChordKey = FLastChordKey then
                Inc(FLastChordRun)
              else
              begin
                FRecentChordKeys[2] := FRecentChordKeys[1];
                FRecentChordKeys[1] := FRecentChordKeys[0];
                FRecentChordKeys[0] := FAnchorMeta[LAnchorIdx].ChordKey;
                FLastChordKey := FAnchorMeta[LAnchorIdx].ChordKey;
                FLastChordRun := 1;
              end;
            end;
          end;
        end;
      end;
    end;
    LHarmonyGen := LayerGenerated(0);
    KeepProvider('harmony', LHarmonyGen);
    if (FOwnedAnchor = nil) and (FOptions.MaxSingleHarmonySharePercent >= 25) and
      (FOptions.MaxSingleHarmonySharePercent <= 95) and
      (Length(LHarmonyGen.Tokens) > 0) then
    begin
      LDomToken := '';
      LDomCount := 0;
      for I := 0 to High(LHarmonyGen.Tokens) do
      begin
        if LHarmonyGen.Tokens[I] = FLastHarmonyToken then
          Inc(FLastHarmonyRun)
        else
        begin
          FLastHarmonyToken := LHarmonyGen.Tokens[I];
          FLastHarmonyRun := 1;
        end;
        LCurCount := 0;
        for J := 0 to High(LHarmonyGen.Tokens) do
          if LHarmonyGen.Tokens[J] = LHarmonyGen.Tokens[I] then Inc(LCurCount);
        if LCurCount > LDomCount then
        begin
          LDomCount := LCurCount;
          LDomToken := LHarmonyGen.Tokens[I];
        end;
      end;
      LShareThresh := Max(1, (Length(LHarmonyGen.Tokens) * FOptions.MaxSingleHarmonySharePercent) div 100);
      if (FLastHarmonyRun >= Max(12, LShareThresh)) then
      begin
        FHeldHarmonyToken := FLastHarmonyToken;
        FHeldHarmonyStrength := 2;
      end
      else if LDomCount >= LShareThresh then
      begin
        FHeldHarmonyToken := LDomToken;
        FHeldHarmonyStrength := 2;
      end
      else if (FLastHarmonyRun >= 8) then
      begin
        FHeldHarmonyToken := FLastHarmonyToken;
        FHeldHarmonyStrength := 1;
      end
      else if LDomCount * 2 >= Length(LHarmonyGen.Tokens) then
      begin
        FHeldHarmonyToken := LDomToken;
        FHeldHarmonyStrength := 1;
      end
      else
      begin
        FHeldHarmonyToken := '';
        FHeldHarmonyStrength := 0;
      end;
    end;
    LRhythmGen := LayerGenerated(1);
    KeepProvider('rhythm', LRhythmGen);
    if (FOwnedAnchor <> nil) and (Length(LRhythmGen.StateIndices) > 0) then
      FLastRhythmState := LRhythmGen.StateIndices[High(LRhythmGen.StateIndices)];
    for I := 0 to High(FRoleNames) do
    begin
      if (FOwnedAnchor <> nil) and (I = 0) then
      begin
        LBassGen := LayerGenerated(I + 2);
        KeepProvider(FRoleNames[I], LBassGen);
        if Length(LBassGen.StateIndices) > 0 then
          FLastBassState := LBassGen.StateIndices[High(LBassGen.StateIndices)];
        CheckVoicePingPong(LBassGen.Tokens, FBassStuck, FStuckBassTokens[0], FStuckBassTokens[1]);
      end
      else if (FOwnedAnchor <> nil) and (I = 2) then
      begin
        LLeadGen := LayerGenerated(I + 2);
        KeepProvider(FRoleNames[I], LLeadGen);
        if Length(LLeadGen.StateIndices) > 0 then
          FLastLeadState := LLeadGen.StateIndices[High(LLeadGen.StateIndices)];
        LLeadActiveInSeg := 0;
        for J := 0 to High(LLeadGen.Tokens) do
          if Pos(':r', LLeadGen.Tokens[J]) = 0 then
          begin
            Inc(LLeadActiveInSeg);
            FLastLeadRestRun := 0;
          end
          else
            Inc(FLastLeadRestRun);
        FLastLeadActiveCount := LLeadActiveInSeg;
        CheckVoicePingPong(LLeadGen.Tokens, FLeadStuck, FStuckLeadTokens[0], FStuckLeadTokens[1]);
      end
      else
        KeepProvider(FRoleNames[I], LayerGenerated(I + 2));
    end;
    for I := 0 to High(FDefinitions) do
    begin
      LDrumTokens[I] := LayerGenerated(FDrumModelIndices[I]).Tokens;
      KeepProvider(FDefinitions[I].Name, LayerGenerated(FDrumModelIndices[I]));
    end;
    for I := 2 + Length(FRoleNames) to WfcMusicVoicesModelCount(FConfig) - 1 do
    begin
      LKnownProvider := I = FContextIndex;
      for J := 0 to High(FDrumModelIndices) do
        LKnownProvider := LKnownProvider or (I = FDrumModelIndices[J]);
      if not LKnownProvider then
        KeepProvider(WfcMusicVoicesPassLabel(FConfig, I), LayerGenerated(I));
    end;
  finally
    FVoiceProgress := nil;
    LBridge.Free;
    LSegment.Free;
  end;
  ReportWork(AProgress, 'instrumental_stream_voices', wuItems, FPlannedCells, FTotalCells);
  { Retain exact committed cell clocks, including fractional tempo carry and
    the clipped last cell. Planning may lead performance during articulation;
    AdmitCell consumes these same intervals rather than advancing another clock. }
  SetLength(LDecisions.Cells, Length(LFrames));
  LFrameAt := LDecisions.StartFrame;
  LClock := TIncrementalTempoClock.Create(FOptions.TicksPerQuarter, FMusic.SampleRate);
  try
    LClock.Restore(FClock.Snapshot);
    LUsedCells := 0;
    for LCell := 0 to High(LFrames) do
    begin
      if LFrameAt >= FOptions.MusicFrames then Break;
      SetLength(LDrumCellTokens, Length(FDrums));
      for I := 0 to High(FDrums) do
      begin
        LDrumCellTokens[I] := LDrumTokens[I][LCell];
      end;
      LFrame := AppendPercussionDecisions(ProjectWfcChordFrame(LFrames[LCell]),
        LDrumCellTokens, FDefinitions);
      LStepTempoUs := TempoMicrosecondsAtCell(FPlannedCells + LCell);
      LFrameCount := LClock.Advance(FOptions.StepTicks, LStepTempoUs);
      LFrameCount := Min(LFrameCount, FOptions.MusicFrames - LFrameAt);
      if (FPlannedCells + LCell = FTotalCells - 1) and
         (LFrameAt + LFrameCount < FOptions.MusicFrames) then
      begin
        LRemaining := FOptions.MusicFrames - (LFrameAt + LFrameCount);
        if (FOwnedAnchor <> nil) and (LFrameCount > 0) and (LRemaining >= LFrameCount) then
        begin
          { Multi-chapter variable-tempo tracks whose later chapters sped up
            cleanly extend FTotalCells so the stream finishes on MusicFrames. }
          LExtraCells := Max(Int64(1), (LRemaining + LFrameCount - 1) div LFrameCount);
          Inc(FTotalCells, LExtraCells);
          FProdTotalBars := Max(FProdTotalBars, (FTotalCells + 7) div 8);
        end
        else
          Inc(LFrameCount, LRemaining);
      end;
      LDecisions.Cells[LCell].FrameCount := LFrameCount;
      LDecisions.Cells[LCell].Parts := LFrame;
      if FHasExpression then
      begin
        SetLength(LDecisions.Cells[LCell].Expression, Length(LFrame));
        for I := 0 to High(LFrame) do
        begin
          LDecisions.Cells[LCell].Expression[I] := DefaultMusicalExpression;
          if Length(FExpression) > 0 then
          begin
            LDecisions.Cells[LCell].Expression[I] := FExpression[I];
            { A logical prefix has no performed gate yet. Resolve shortened
              attacks only after their actual ending prefix is committed. }
            LDecisions.Cells[LCell].Expression[I].GatePercent := 100;
          end;
          LEnergyOffset := SectionEnergyOffsetAt(FPlannedCells + LCell);
          if LEnergyOffset <> 0 then
          begin
            LDecisions.Cells[LCell].Expression[I].VelocityPercent :=
              Min(200, (LDecisions.Cells[LCell].Expression[I].VelocityPercent *
              MapMusicalAffect(50 + LEnergyOffset,
                50, 50).VelocityPercent + 50) div 100);
          end;
        end;
      end;
      Inc(LFrameAt, LFrameCount);
      Inc(LUsedCells);
    end;
    if LUsedCells < Length(LFrames) then
    begin
      SetLength(LDecisions.Cells, LUsedCells);
      SetLength(LFrames, LUsedCells);
      for I := 0 to High(LDecisions.Providers) do
      begin
        if Length(LDecisions.Providers[I].Tokens) > LUsedCells then
          SetLength(LDecisions.Providers[I].Tokens, LUsedCells);
        if Length(LDecisions.Providers[I].States) > LUsedCells then
          SetLength(LDecisions.Providers[I].States, LUsedCells);
      end;
      FTotalCells := FPlannedCells + LUsedCells;
    end
    else if LFrameAt >= FOptions.MusicFrames then
      FTotalCells := FPlannedCells + LUsedCells;
    LClockState := LClock.Snapshot;
  finally
    LClock.Free;
  end;
  ValidateMusicDecisionChunk(LDecisions, AProgress);
  ReportWork(AProgress, 'instrumental_stream_ready', wuItems,
    FPlannedCells + Length(LFrames), FTotalCells);
  if FForm <> nil then FForm.Append(LDecisions);
  FClock.Restore(LClockState);
  FPlanningPrevious := CopyChordFrame(LDecisions.Cells[High(LDecisions.Cells)].Parts);
  Inc(FPlannedCells, Length(LFrames));
  Result.Frames := LFrames;
  Result.Decisions := LDecisions;
  Inc(FSegments);
end;

procedure TInstrumentalMusicStream.QueueSegment(const AProgress: TWorkProgressCallback);
var
  LNext: TInstrumentalPendingSegment;
  LCount: Integer;
begin
  LCount := Min(Int64(FOptions.SegmentCells), FTotalCells - FPlannedCells);
  if (LCount <= 0) or (LCount > FOptions.ArticulationLookaheadCells - FQueuedCells) then
    raise EAudio.Create('Shortened note has no known end within ' +
      IntToStr(FQueuedCells) + ' committed cells; next prefix exceeds the ' +
      IntToStr(FOptions.ArticulationLookaheadCells) + '-cell articulation bound');
  LNext := PlanNextSegment(AProgress);
  SetLength(FQueue, Length(FQueue) + 1);
  FQueue[High(FQueue)] := LNext;
  Inc(FQueuedCells, Length(LNext.Decisions.Cells));
  FMaximumQueuedCells := Max(FMaximumQueuedCells, FQueuedCells);
end;

procedure TInstrumentalMusicStream.RunInitialEvolutionIfNeeded(const AProgress: TWorkProgressCallback);
var
  LTargetCells, LCollectedCells: Int64;
  LChunks, LArtChunks: TMusicDecisionChunks;
  LNext: TInstrumentalPendingSegment;
  LQueueChunks: TMusicDecisionChunks;
  LResolved: TMusicDecisionChunk;
  LRhythmBars: TRhythmBarSolutions;
  LTemplate, LBarReq: TRhythmBarRequest;
  LEvoReq: TWfcEvolutionRequest;
  LBarCount, B, S, D, I, LDrumBase, LCellIdx, LChunkIdx, LLocalIdx, LRemRaw: Integer;
  LAllowDrums, LIsRockTrack, LAllowCrash, LHasLearnedGroove, LCorpusIsHalfTime, LCanUseToms: Boolean;
  LDrumScale: Double;
  LParts: TChordFrame;
  function FindCellParts(const AGlobalCell: Integer; out AOutParts: TChordFrame): Boolean;
  var
    CI, LOff: Integer;
  begin
    Result := False;
    AOutParts := nil;
    LOff := 0;
    for CI := 0 to High(LChunks) do
    begin
      if (AGlobalCell >= LOff) and (AGlobalCell < LOff + Length(LChunks[CI].Cells)) then
      begin
        AOutParts := LChunks[CI].Cells[AGlobalCell - LOff].Parts;
        Exit(True);
      end;
      Inc(LOff, Length(LChunks[CI].Cells));
    end;
  end;
begin
  if (FOptions.EvolutionSteps <= 0) or (FTotalCells < 4) then Exit;

  { Phase A: Pre-solve initial raw symbolic score (Graph 1 chunks + Graph 4 rhythm
    bars) for the active track/chapter BEFORE articulation and synthesis. Keeping
    chunks un-articulated during WFC evolution prevents edited holes from dropping
    known gate spans; articulation runs immediately after evolution with lookahead. }
  LTargetCells := Min(FTotalCells, Int64(FProdChapterLen) * 8);
  LChunks := nil;
  LCollectedCells := 0;
  while (LCollectedCells < LTargetCells) and (FPlannedCells < FTotalCells) do
  begin
    LNext := PlanNextSegment(AProgress);
    LChunkIdx := Length(LChunks);
    SetLength(LChunks, LChunkIdx + 1);
    LChunks[LChunkIdx] := LNext.Decisions;
    Inc(LCollectedCells, Length(LNext.Decisions.Cells));
  end;
  if Length(LChunks) = 0 then Exit;

  { Build Graph 4 template & initial 2D 8x4 rhythm lattice solutions per bar }
  LAllowDrums := (not FOptions.AcousticProfile.Valid) or (FOptions.AcousticProfile.DrumPresence01 >= 0.20);
  LIsRockTrack := FOptions.AcousticProfile.Valid and (FOptions.AcousticProfile.TimbreFamily = atfRockGuitar);
  LHasLearnedGroove := (not FOptions.DisableLearnedGroove) and
    FOptions.LearnedProduction.Valid and FOptions.LearnedProduction.HasLearnedGroove;
  LCorpusIsHalfTime := LHasLearnedGroove and
    ((FOptions.LearnedProduction.FeelWeights[SL_FEEL_HALFTIME] >= 0.20) or
     (FOptions.LearnedProduction.DrumStepProb[1, 4] >= FOptions.LearnedProduction.DrumStepProb[1, 2]));
  LAllowCrash := LIsRockTrack or (not FOptions.AcousticProfile.Valid) or
    (FOptions.AcousticProfile.CymbalWash01 >= 0.14);
  if FOptions.AcousticProfile.Valid then
    LDrumScale := 0.72 + 0.30 * Max(0.0, Min(1.0,
      0.45 * FOptions.AcousticProfile.Punch01 +
      0.35 * FOptions.AcousticProfile.Grit01 +
      0.20 * FOptions.AcousticProfile.DrumPresence01))
  else
    LDrumScale := 1.0;
  LCanUseToms := (Length(FDefinitions) > 1) and (FDefinitions[1].Settings.Kind = pkSnare);
  LDrumBase := Length(FRoleNames);

  LTemplate := DefaultRhythmBarRequest;
  LTemplate.Seed := Cardinal(FOptions.Seed);
  LTemplate.Profile := FOptions.AcousticProfile;
  LTemplate.Learned := FOptions.LearnedProduction;
  LTemplate.HasLearnedGroove := LHasLearnedGroove;
  LTemplate.CorpusIsHalfTime := LCorpusIsHalfTime;
  LTemplate.AllowBass := Length(FRoleNames) >= 1;
  LTemplate.AllowKick := LAllowDrums and FHasLearnedKick;
  LTemplate.AllowSnare := LAllowDrums and (FHasLearnedSnare or FHasLearnedKick);
  LTemplate.AllowHat := LAllowDrums and (FHasLearnedHat or LIsRockTrack);
  LTemplate.AllowCrash := LAllowCrash;
  LTemplate.AllowToms := LCanUseToms;
  LTemplate.IsRockTrack := LIsRockTrack;
  LTemplate.DrumScale := LDrumScale;

  LRhythmBars := nil;
  LBarCount := Length(FProductionPlan.Bars);
  if FProductionPlan.Enabled and FProductionPlan.Solved and (LBarCount > 0) and
     LAllowDrums and (FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat) then
  begin
    SetLength(LRhythmBars, LBarCount);
    for B := 0 to LBarCount - 1 do
    begin
      LBarReq := LTemplate;
      LBarReq.GlobalBarIndex := FProdWindowStartBar + B;
      LBarReq.BarIndex := B;
      LBarReq.BarPlan := FProductionPlan.Bars[B];
      LBarReq.AuxPerc := FProductionPlan.Bars[B].AuxPerc;
      LBarReq.PrevBarWasFillBig := (B > 0) and (FProductionPlan.Bars[B - 1].DrumPhrase = dprFillBig);
      LBarReq.SectionEntry := (B = 0) or
        (FProductionPlan.Bars[B].Arc <> FProductionPlan.Bars[B - 1].Arc) or
        (FProductionPlan.Bars[B].Feel <> FProductionPlan.Bars[B - 1].Feel) or
        LBarReq.PrevBarWasFillBig;
      for S := 0 to 7 do
      begin
        LCellIdx := B * 8 + S;
        if FindCellParts(LCellIdx, LParts) then
        begin
          if (Length(LParts) >= 1) and (LParts[0].Action = caAttack) then
            LBarReq.Graph1BassVotes[S] := True;
          for D := 0 to Min(2, High(FDrums)) do
            if (LDrumBase + D <= High(LParts)) and (LParts[LDrumBase + D].Action = caAttack) then
              LBarReq.Graph1DrumVotes[D, S] := True;
        end;
      end;
      LRhythmBars[B] := SolveWfcRhythmBar(LBarReq);
    end;
  end;

  { Phase B: Multi-Scale Alternating-Phase Bidirectional WFC Evolution (1..Steps) }
  LEvoReq := DefaultWfcEvolutionRequest;
  LEvoReq.Steps := Min(WfcEvolutionMaxSteps, FOptions.EvolutionSteps);
  LEvoReq.BaseSeed := Cardinal(FOptions.Seed);
  LEvoReq.Config := FEditBaseConfig;
  LEvoReq.RoleNames := FRoleNames;
  LEvoReq.Drums := FDefinitions;
  LEvoReq.ContextModel := FEditContext;
  SetLength(LEvoReq.Controls, Length(FRoleNames));
  for LLocalIdx := 0 to High(LEvoReq.Controls) do
    LEvoReq.Controls[LLocalIdx] := DefaultMusicalPartControl;
  LEvoReq.Policies := FPolicies;
  LEvoReq.Tonic := FOptions.Tonic;
  LEvoReq.TonicBias := FOptions.TonicBias;
  LEvoReq.TicksPerQuarter := FOptions.TicksPerQuarter;
  LEvoReq.StepTicks := FOptions.StepTicks;
  LEvoReq.MaxBacktracks := FOptions.MaxBacktracks;
  LEvoReq.MaxPassBacktracks := FOptions.MaxPassBacktracks;
  LEvoReq.EnableProductionGraph := FProductionPlan.Enabled and FProductionPlan.Solved;
  LEvoReq.AcousticProfile := FOptions.AcousticProfile;
  LEvoReq.LearnedProduction := FOptions.LearnedProduction;
  LEvoReq.CompleteBackingCells := FCompleteBackingCells;
  LEvoReq.MatchPhraseBacking := FOptions.MatchPhraseBacking;
  LEvoReq.LearnedMotifs := FOptions.LearnedMotifs;
  LEvoReq.OrchestrationConfig := CopyProductionOrchestrationConfig(FOptions.OrchestrationConfig);
  LEvoReq.OperatorProductionPins := FOptions.ProductionPins;
  LEvoReq.OperatorPhrasePins := FOptions.PhrasePins;
  LEvoReq.Opening := FOpening;
  LEvoReq.Directions := FOptions.Directions;
  LEvoReq.NegotiatedReplies := FReplyNegotiation;
  LEvoReq.RhythmTemplate := LTemplate;
  LEvoReq.ChapterStartBar := FProdWindowStartBar;
  LEvoReq.PinFinalCell := (LCollectedCells < FTotalCells);
  LEvoReq.HasVocalTrack := FOptions.HasVocalTrack or (FOptions.VocalMode = vmSplit);
  LEvoReq.VocalMotifCount := Length(FOptions.LearnedVocalMotifs.Motifs);

  { Phase B4: preserve pre-evolution recorded pockets as explicit intermediate
    decisions BEFORE evolution modifies FProductionPlan, then reconcile final
    recorded pockets after evolution so 100% of persisted bars match final
    production with fresh post-evolution alternatives and revision reasons. }
  FIntermediatePockets := Copy(FRecordedPockets);
  for I := 0 to High(FIntermediatePockets) do
    FIntermediatePockets[I].Stage := 'pre_evolution';

  RunWfcMultiGraphEvolution(LEvoReq, LChunks, FProductionPlan, FPhrasePlan,
    LRhythmBars, FEvolutionReport, AProgress);
  ReconcileChapterBassKitPocketsAfterEvolution(FProdWindowStartBar);
  EmitRelationshipTrace('evolution_post', FProdChapterIndex, FProdWindowStartBar);

  if (Length(LChunks) > 0) and (Length(LChunks[High(LChunks)].Cells) > 0) then
    FPlanningPrevious := CopyChordFrame(
      LChunks[High(LChunks)].Cells[High(LChunks[High(LChunks)].Cells)].Parts);

  if FHasArticulation then
  begin
    SetLength(LArtChunks, Length(LChunks));
    for LChunkIdx := 0 to High(LChunks) do
    begin
      while True do
      begin
        LRemRaw := Length(LChunks) - LChunkIdx;
        SetLength(LQueueChunks, LRemRaw + Length(FQueue));
        for I := 0 to LRemRaw - 1 do
          LQueueChunks[I] := LChunks[LChunkIdx + I];
        for I := 0 to High(FQueue) do
          LQueueChunks[LRemRaw + I] := FQueue[I].Decisions;
        if TryArticulateMusicDecisions(LQueueChunks, FGatePercents, FOneShotFrames,
          FPlannedCells = FTotalCells, LResolved, AProgress) then Break;
        QueueSegment(AProgress);
      end;
      LArtChunks[LChunkIdx] := LResolved;
    end;
    LChunks := LArtChunks;
  end;

  if FProductionPlan.Enabled and FProductionPlan.Solved then
  begin
    FReplyNegotiation := NegotiatePhraseArrangementReplies(FProdWindowStartBar,
      FProductionPlan, FPhrasePlan, FOptions.LearnedMotifs,
      FOptions.LearnedProduction, FOptions.ProductionPins, FOptions.Directions,
      FTotalCells, Cardinal(FOptions.Seed));
    RecordChapterReplyDecisions;
    if FReplyNegotiation.Status = nsInvalidWiring then
      raise EAudio.Create('Invalid relationship bridge wiring: ' + FReplyNegotiation.ConflictDetail)
    else if FReplyNegotiation.Status = nsProvenContradiction then
      raise EAudio.Create('Relationship conflict: ' + FReplyNegotiation.ConflictDetail)
    else if FReplyNegotiation.Status = nsBudgetExhausted then
      raise EAudio.Create('Relationship negotiation reached its search budget: ' + FReplyNegotiation.ConflictDetail);
    PlanMotifReplies(FProdWindowStartBar);
    EmitRelationshipTrace('evolution_replies', FProdChapterIndex, FProdWindowStartBar);
    BuildMotifTemplates;
  end;

  FEvolutionChunks := LChunks;
  FEvolutionRhythmBars := LRhythmBars;
  FEvolutionChunkCursor := 0;
  FEvolutionActive := True;
end;

procedure TInstrumentalMusicStream.PlanSegment(const AProgress: TWorkProgressCallback);
var
  LNext: TInstrumentalPendingSegment;
  LChunks: TMusicDecisionChunks;
  LResolved, LSinkCopy: TMusicDecisionChunk;
  I: Integer;
begin
  if FEvolutionActive and (FEvolutionChunkCursor <= High(FEvolutionChunks)) then
  begin
    LNext.Decisions := FEvolutionChunks[FEvolutionChunkCursor];
    Inc(FEvolutionChunkCursor);
    SetLength(LNext.Frames, Length(LNext.Decisions.Cells));
    if Assigned(FDecisionSink) then
    begin
      LSinkCopy := CopyMusicDecisionChunk(LNext.Decisions);
      FDecisionSink(LSinkCopy);
    end;
    FFrames := LNext.Frames;
    FDecisions := LNext.Decisions;
    FCell := 0;
    Exit;
  end;
  if FHasArticulation then
  begin
    if Length(FQueue) = 0 then QueueSegment(AProgress);
    while True do
    begin
      SetLength(LChunks, Length(FQueue));
      for I := 0 to High(FQueue) do LChunks[I] := FQueue[I].Decisions;
      if TryArticulateMusicDecisions(LChunks, FGatePercents, FOneShotFrames,
        FPlannedCells = FTotalCells, LResolved, AProgress) then Break;
      QueueSegment(AProgress);
    end;
    LNext := FQueue[0];
    LNext.Decisions := LResolved;
    Dec(FQueuedCells, Length(LResolved.Cells));
    for I := 1 to High(FQueue) do FQueue[I - 1] := FQueue[I];
    SetLength(FQueue, Length(FQueue) - 1);
  end
  else LNext := PlanNextSegment(AProgress);
  if Assigned(FDecisionSink) then
  begin
    LSinkCopy := CopyMusicDecisionChunk(LNext.Decisions);
    FDecisionSink(LSinkCopy);
  end;
  FFrames := LNext.Frames;
  FDecisions := LNext.Decisions;
  FCell := 0;
end;

procedure TInstrumentalMusicStream.PlanMotifReplies(const AFirstBar: Int64);
var
  P, I, B, LSlot, LMaxActive: Integer;
  LAllowed, LLate: THookSteps;
  LSeed: Cardinal;
  LAllowKit: Boolean;
  LNegDec: TReplyNegotiatedDecision;
  LIntent: TMotifReplyIntent;
  LReqEx, LPrefEx: Integer;
  LForbMask: Cardinal;
  LDonorPrefs: TDonorPreferenceWeights;
begin
  { The form, motif slot and production clock are already solved. Narrow
    the backing domain only where this particular phrase can speak.
    Explicit gate lengths own the whole note, including its subdivisions. }
  if not FPhrasePlan.Solved or not FProductionPlan.Solved or
     FHasArticulation or (Length(FRoleNames) < 3) then Exit;
  for P := 0 to High(FPhrasePlan.Phrases) do
    with FPhrasePlan.Phrases[P] do
    begin
      Reply := Default(TMotifReply);
      ThemeLine := Default(TThemeLine);
      HookAnswer := Default(THookAnswer);
      LSeed := HashMix32(Cardinal(FOptions.Seed) xor
        Mul32Wrap(Cardinal(AFirstBar div 2 + P + 1), 2654435761));
      { Only a complete variation may change the answer. A required
        return still owns the placement, head and backing clock. }
      if PlaysHook and (Role = prLearnedVar) and not VocalActive and
         (not FOpening.AutomaticAnswers or not (Pinned or ReturnPinned)) and
         (Density <> pcdTacet) and not FOptions.DisableLearnedGroove and
         (AFirstBar + P * 2 > 0) and (AFirstBar * 8 + P * 16 + FOpening.PhraseEnd <= FTotalCells) then
        HookAnswer := SolveHookAnswer(FOpening, LSeed);
      LSlot := MotifSlot;
      if PlaysHook or VocalActive or (Density = pcdTacet) or
         not (Role in [prLearnedMotif, prLearnedVar]) or
         (LSlot < 0) or (LSlot > High(FOptions.LearnedMotifs.Motifs)) then Continue;
      LAllowed := [];
      LLate := [];
      LMaxActive := 16;
      if Density = pcdSparseSing then LMaxActive := Round(16 * (100 - BreathPct) / 100);
      for I := 0 to 15 do
      begin
        if AFirstBar * 8 + P * 16 + I >= FTotalCells then Break;
        B := P * 2 + I div 8;
        if B > High(FProductionPlan.Bars) then Break;
        if FProductionPlan.Bars[B].Arc = pakDrop then Continue;
        Include(LAllowed, I);
        if (Density = pcdSparseSing) and (I >= 12) then Include(LLate, I);
      end;
      LAllowKit := (Length(FDefinitions) >= 2) and FDefinitions[0].Enabled and
        FDefinitions[1].Enabled and (FDefinitions[0].Settings.Kind = pkKick) and
        (FDefinitions[1].Settings.Kind = pkSnare);
      for I := 0 to High(FOptions.ProductionPins) do
        with FOptions.ProductionPins[I] do
          if (BarIndex >= AFirstBar + P * 2) and (BarIndex < AFirstBar + P * 2 + 2) and
             ((DrumPhraseToken <> '') or (GroovePatternToken <> '') or (PercToken <> '')) then
            LAllowKit := False;
      LIntent := mriAuto;
      LReqEx := -1;
      LPrefEx := -1;
      LForbMask := 0;
      LDonorPrefs := nil;
      if FindNegotiatedReplyForPhrase(FReplyNegotiation, P, LNegDec) then
      begin
        LIntent := LNegDec.ReplyIntent;
        LReqEx := LNegDec.RequiredExampleIndex;
        LPrefEx := LNegDec.PreferredExampleIndex;
        LForbMask := LNegDec.ForbiddenExamplesMask;
        LDonorPrefs := LNegDec.DonorPreferenceWeights;
      end;
      Reply := SolveMotifReply(FOptions.LearnedMotifs.Motifs[LSlot],
        LAllowed, FOptions.Directions.Replies, LSeed, LLate, LMaxActive,
        LAllowKit, LIntent, LReqEx, LPrefEx, LForbMask, LDonorPrefs);
      if Reply.Linked then
        SolveLinkedReplySecondTail(FOptions.LearnedMotifs.Motifs[LSlot],
          FOptions.LearnedMotifs, Reply, LSeed xor $5441494C);
      { A supported theme is one two-bar statement. Keep a stable
        thinning on its returns at the same density. A variation gets
        a separate draw. Keep linked backing replies on their own plan. }
      if (Reply.Offered = []) and (LSlot <= High(Theme)) and
         (Theme[LSlot].SupportSteps > 0) and
         (AFirstBar * 8 + P * 16 + 16 <= FTotalCells) then
      begin
        if Role = prLearnedMotif then
          LSeed := HashMix32(Cardinal(FOptions.Seed) xor
            Mul32Wrap(Cardinal(LSlot + 1), 2654435761));
        ThemeLine := SolveThemeLine(FOptions.LearnedMotifs.Motifs[LSlot],
          Theme[LSlot].Example, Round(16 * (100 - BreathPct) / 100), LSeed);
        { A pinned statement keeps its measured contour. Free returns
          share the slot seed. The answer cannot extend a rest or drop. }
        if not Pinned and ((ThemeLine.Played * [8..15]) <= LAllowed) then
          SolveThemeAnswer(FOptions.LearnedMotifs, LSlot, LSeed, ThemeLine);
      end
      else if (LAllowed = [0..15]) and (Density in [pcdSparseSing, pcdLyricalHook]) then
      begin
        if Reply.Offered = [] then
          ThemeLine := SolvePassageLine(FOptions.LearnedMotifs.Motifs[LSlot],
            Round(16 * (100 - BreathPct) / 100), LSeed)
        else
          ThemeLine := SolveReplyLine(FOptions.LearnedMotifs.Motifs[LSlot], Reply,
            Round(16 * (100 - BreathPct) / 100), LSeed, LLate, FOptions.Directions.Replies);
      end;
      if not FOptions.DisableLearnedGroove and (ThemeLine.Played <> []) then
      begin
        FitThemeRegister(FOptions.LearnedMotifs.Motifs[LSlot], LAllowed, RegisterShift, ThemeLine);
        if Role = prLearnedMotif then
          ThemeLine.Turns := SolveThemeTurns(FOptions.LearnedMotifs.Motifs[LSlot],
            ThemeLine, LAllowed, RegisterShift, LSeed);
      end;
    end;
end;

procedure TInstrumentalMusicStream.BuildMotifTemplates;
const
  { 6 singing 2-bar rhythmic silhouettes (16 eighth-notes: 0=rest, 1=attack, 2=hold)
    with built-in breathing rests so phrases sing and pause like real hooks. }
  CRhythmA: array[0..5, 0..15] of Byte = (
    (1,2,2,1, 2,1,2,0, 1,2,1,2, 2,0,0,0), // Syncopated synthwave vocal hook
    (1,2,0,1, 2,2,0,0, 1,2,1,2, 1,2,0,0), // Dreamy chillwave floating call
    (0,1,2,1, 2,0,1,2, 2,2,0,1, 2,0,0,0), // Pickup offbeat lofi motif
    (1,2,1,2, 0,1,2,2, 0,1,2,1, 2,2,0,0), // Anthemic dotted-quarter sway
    (1,2,2,2, 1,2,0,0, 1,2,2,1, 2,0,0,0), // Wide spacious ambient arc
    (1,1,2,0, 1,2,1,2, 0,1,1,2, 2,0,0,0)  // Driving punchy rock/synth riff
  );
  CRhythmB: array[0..5, 0..15] of Byte = (
    (1,2,1,2, 1,2,2,0, 1,2,2,1, 2,2,0,0), // Soaring chorus lift
    (0,0,1,2, 1,2,2,2, 1,2,1,2, 0,0,0,0), // Late-entry answering contrast
    (1,2,2,1, 2,0,1,2, 1,2,1,2, 2,0,0,0), // Rising syncopated peak
    (1,2,0,1, 1,2,2,0, 1,2,2,2, 0,0,0,0), // Call-echo double step
    (1,2,2,1, 2,2,0,0, 1,2,0,1, 2,2,0,0), // Open lyrical chorus
    (1,1,2,1, 2,0,1,2, 2,0,1,2, 2,0,0,0)  // Energetic cadence hook
  );
  CContours: array[0..5, 0..7] of SmallInt = (
    (0, 1, 2, 1,  2, 3, 2, 0), // Arch up to octave & resolve
    (2, 1, 0, 1,  2, 1, 0, 0), // Melancholic descent & return
    (0, 2, 3, 2,  1, 2, 1, 0), // Wide dreamy leap
    (1, 2, 2, 3,  2, 1, 2, 1), // Floating 3rd-to-octave suspension
    (0, 1, 0, 2,  1, 3, 2, 1), // Wave-like call-response
    (2, 3, 2, 1,  0, 1, 2, 0)  // Anthemic top-down hook
  );
var
  LH, LIdxA, LIdxB, LContA, LContB, S, LNoteIdxA, LNoteIdxB: Integer;
begin
  LH := Integer((Cardinal(FOptions.Seed) xor Cardinal($3C6EF372) xor
    Mul32Wrap(Cardinal(FProdChapterIndex), 2654435761)) and $7FFFFFFF);
  LIdxA := LH mod 6;
  LIdxB := (LIdxA + 1 + ((LH shr 4) mod 5)) mod 6;
  LContA := (LH shr 8) mod 6;
  LContB := (LContA + 1 + ((LH shr 12) mod 5)) mod 6;
  LNoteIdxA := 0;
  LNoteIdxB := 0;
  for S := 0 to 15 do
  begin
    case CRhythmA[LIdxA, S] of
      1:
      begin
        FThemeA[S].Action := msaAttack;
        FThemeA[S].Degree := CContours[LContA, LNoteIdxA and 7];
        FThemeA[S].Accent := 86 + IfThen((S and 3) = 0, 10, IfThen((S and 1) = 0, 4, -4));
        Inc(LNoteIdxA);
      end;
      2:
      begin
        FThemeA[S].Action := msaHold;
        if S > 0 then FThemeA[S].Degree := FThemeA[S - 1].Degree else FThemeA[S].Degree := 0;
        FThemeA[S].Accent := 82;
      end;
    else
      FThemeA[S].Action := msaRest;
      FThemeA[S].Degree := 0;
      FThemeA[S].Accent := 0;
    end;

    case CRhythmB[LIdxB, S] of
      1:
      begin
        FThemeB[S].Action := msaAttack;
        FThemeB[S].Degree := CContours[LContB, LNoteIdxB and 7] + 1;
        FThemeB[S].Accent := 92 + IfThen((S and 3) = 0, 10, IfThen((S and 1) = 0, 4, -4));
        Inc(LNoteIdxB);
      end;
      2:
      begin
        FThemeB[S].Action := msaHold;
        if S > 0 then FThemeB[S].Degree := FThemeB[S - 1].Degree else FThemeB[S].Degree := 1;
        FThemeB[S].Accent := 86;
      end;
    else
      FThemeB[S].Action := msaRest;
      FThemeB[S].Degree := 0;
      FThemeB[S].Accent := 0;
    end;
  end;
end;

procedure TInstrumentalMusicStream.SanitizePerformedFrame(var AFrame: TChordFrame);
var
  V, LInterval, D, K: Integer;
begin
  { Apply the solved entry to all subdivisions before validating holds.
    Keep the underlying musical graph intact for alternate performances. }
  if FEntryPlan.OpeningLevel > 0 then
    for V := 0 to High(AFrame) do
      if ((V = 0) and (FEntryBar < FEntryPlan.FirstBar[erBass])) or
         ((V = 2) and (FEntryBar < FEntryPlan.FirstBar[erLead])) or
         ((V >= Length(FRoleNames)) and (FEntryBar < FEntryPlan.FirstBar[erKit])) then
      begin
        AFrame[V].Action := caRest;
        AFrame[V].Tones := nil;
      end;
  { A queued subdivision must not resurrect an omitted bass. }
  if FBassSpaceRest and (Length(AFrame) > 0) then
  begin
    AFrame[0].Action := caRest;
    AFrame[0].Tones := nil;
  end;
  { Expand only performed lead attacks. A queued drum or chord subdivision
    must sustain both strings, never advance to the next pitch pair. }
  if Length(AFrame) >= 3 then
  begin
    if FPairSounding and (AFrame[2].Action = caHold) and
      (Length(AFrame[2].Tones) = 1) and
      (AFrame[2].Tones[0].Pitch = FLastPerformedFrame[2].Tones[0].Pitch) then
      AFrame[2].Tones := Copy(FLastPerformedFrame[2].Tones)
    else
    begin
      FPairSounding := False;
      if FBackingBreak and (AFrame[2].Action = caAttack) and (FPairAttack < 2) then
      begin
        LInterval := FPairInterval[FPairAttack];
        Inc(FPairAttack);
        if (LInterval > 0) and (Length(AFrame[2].Tones) = 1) and
           (AFrame[2].Tones[0].Pitch + LInterval <= 82) then
        begin
          SetLength(AFrame[2].Tones, 2);
          AFrame[2].Tones[0].Velocity := Max(1, (AFrame[2].Tones[0].Velocity * 75) div 100);
          AFrame[2].Tones[1] := AFrame[2].Tones[0];
          Inc(AFrame[2].Tones[1].Pitch, LInterval);
          FPairSounding := True;
        end;
      end;
    end;
  end;
  if FBackingBreak and (Length(AFrame) >= 3) then
    for V := 0 to 1 do
    begin
      AFrame[V].Action := caRest;
      AFrame[V].Tones := nil;
    end;
  if FBackingBreak and (FReplyKitPercent > 0) and (FReplyKitPercent < 100) then
    for D := Length(FRoleNames) to Min(High(AFrame), Length(FRoleNames) + 1) do
      if AFrame[D].Action = caAttack then
        for K := 0 to High(AFrame[D].Tones) do
          with AFrame[D].Tones[K] do Velocity := Max(1, (Velocity * FReplyKitPercent + 50) div 100);
  SanitizeChordFrameTransition(AFrame, FLastPerformedFrame);
end;

procedure TInstrumentalMusicStream.BuildArpPalette(out APitches: array of Integer;
  out ACount: Integer);
var
  I, J, P, LTmp: Integer;
  LDup: Boolean;
begin
  ACount := 0;
  for I := 0 to High(FLastChordPitches) do
  begin
    P := FLastChordPitches[I];
    while P < 60 do Inc(P, 12);
    while P > 75 do Dec(P, 12);
    LDup := False;
    for J := 0 to ACount - 1 do
      if APitches[J] = P then begin LDup := True; Break; end;
    if (not LDup) and (ACount <= High(APitches)) then
    begin
      APitches[ACount] := P;
      Inc(ACount);
    end;
  end;
  { Sort ascending for musical arpeggio contour }
  for I := 0 to ACount - 2 do
    for J := I + 1 to ACount - 1 do
      if APitches[J] < APitches[I] then
      begin
        LTmp := APitches[I];
        APitches[I] := APitches[J];
        APitches[J] := LTmp;
      end;
  { Add octave shimmer root on top for crisp 4-note synthwave 16th pattern }
  if (ACount >= 1) and (ACount < 4) and (ACount <= High(APitches)) then
  begin
    P := Min(84, APitches[0] + 12);
    LDup := False;
    for J := 0 to ACount - 1 do
      if APitches[J] = P then begin LDup := True; Break; end;
    if not LDup then
    begin
      APitches[ACount] := P;
      Inc(ACount);
    end;
  end;
end;

procedure TInstrumentalMusicStream.BuildScalePalette(out APitches: array of Integer;
  out ACount: Integer);
const
  CMinorBlues: array[0..7] of Integer = (0, 3, 5, 6, 7, 10, 12, 15);
  CMajorRock:  array[0..7] of Integer = (0, 2, 4, 7, 9, 10, 12, 14);
var
  LRootPC, LBaseRoot, I, LP, LRel: Integer;
  LHasMaj3, LHasMin3: Boolean;
begin
  ACount := 0;
  if FLastBassPitch >= 0 then
    LRootPC := ((FLastBassPitch mod 12) + 12) mod 12
  else if Length(FLastChordPitches) > 0 then
    LRootPC := ((FLastChordPitches[0] mod 12) + 12) mod 12
  else
    LRootPC := 4; // E minor fallback

  { Detect whether Graph 1's active harmony explicitly uses a major 3rd }
  LHasMaj3 := False;
  LHasMin3 := False;
  for I := 0 to High(FLastChordPitches) do
  begin
    LRel := (((FLastChordPitches[I] - LRootPC) mod 12) + 12) mod 12;
    if LRel = 4 then LHasMaj3 := True
    else if LRel = 3 then LHasMin3 := True;
  end;

  { Anchor scale root in the singing fretboard register: driven rock/fuzz guitar
    leads sing warmest in MIDI 52..74 (E3-D5) without chiptune upper-fret squeaks;
    clean synths/keys keep full 57..82 span. }
  LBaseRoot := 55 + LRootPC;
  if FOptions.AcousticProfile.Valid and
     ((FOptions.AcousticProfile.TimbreFamily = atfRockGuitar) or
      (FOptions.AcousticProfile.GuitarFuzz01 >= 0.28)) then
  begin
    while LBaseRoot > 62 do Dec(LBaseRoot, 12);
    while LBaseRoot < 50 do Inc(LBaseRoot, 12);
  end
  else
  begin
    LBaseRoot := 60 + LRootPC;
    if LBaseRoot > 67 then Dec(LBaseRoot, 12);
    if LBaseRoot < 57 then Inc(LBaseRoot, 12);
  end;

  for I := 0 to 7 do
  begin
    if I > High(APitches) then Break;
    if LHasMaj3 and (not LHasMin3) then
      LP := LBaseRoot + CMajorRock[I]
    else
      LP := LBaseRoot + CMinorBlues[I];
    if FOptions.AcousticProfile.Valid and
       ((FOptions.AcousticProfile.TimbreFamily = atfRockGuitar) or
        (FOptions.AcousticProfile.GuitarFuzz01 >= 0.28)) then
    begin
      while LP > 75 do Dec(LP, 12);
      while LP < 50 do Inc(LP, 12);
    end
    else
      while LP > 82 do Dec(LP, 12);
    APitches[ACount] := LP;
    Inc(ACount);
  end;
end;

procedure TInstrumentalMusicStream.PlanDrumBar(const AGlobalBar: Int64;
  const ABarIdx: Integer; const ABarPlan: TProductionBarPlan;
  const ADrumBase: Integer; const AAllowDrums, AIsRockTrack, AAllowCrash,
  AHasLearnedGroove, ACorpusIsHalfTime: Boolean; const ADrumScale: Double);
var
  D, S, LDecIdx, LVel, LGhostStep: Integer;
  LBarHash: Cardinal;
  LReq: TRhythmBarRequest;
  LDynContrast, LHat16th, LRelVel, LGhostSum: Double;
  LKeepCore: Boolean;
  LVelocityToken: TRhythmHatToken;
  LPrevBarWasFillBig, LSectionEntry, LCanUseToms: Boolean;

  function ClampByteVel(const AVal, AMinV, AMaxV: Integer): Byte;
  begin
    Result := Byte(Max(AMinV, Min(AMaxV, AVal)));
  end;

  function StepRelVel(const ADrum, AStep: Integer): Double;
  var
    LSpan: Double;
  begin
    LSpan := FMaxDrumStepVel[ADrum] - FMinDrumStepVel[ADrum];
    if LSpan > 0.04 then
      Result := Max(0.0, Min(1.0,
        (FOptions.LearnedProduction.DrumStepVel[ADrum, AStep] - FMinDrumStepVel[ADrum]) / LSpan))
    else if (AStep and 1) = 0 then
      Result := 0.75
    else
      Result := 0.25;
  end;

begin
  FDrumBarCachedIdx := AGlobalBar;
  FLastRhythmBar := Default(TRhythmBarSolution);
  for D := 0 to 2 do
    for S := 0 to 7 do
    begin
      FDrumBarStepVel[D, S] := 0;
      FDrumBarStepPitch[D, S] := 0;
      FDrumBarSubVel[D, S] := 0;
      FDrumBarSubPitch[D, S] := 0;
    end;

  if (not AAllowDrums) or (ABarPlan.DrumDensityPercent <= 0) or
     (not (FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat)) then
    Exit;

  LBarHash := HashMix32(Cardinal(FOptions.Seed) xor
    Mul32Wrap(Cardinal(QWord(AGlobalBar + 1) and $FFFFFFFF), 2654435761) xor Cardinal($9E3779B9));
  if FOptions.AcousticProfile.Valid then
  begin
    LDynContrast := Max(0.0, Min(1.0, FOptions.AcousticProfile.DrumDynContrast01));
    LHat16th := Max(0.0, Min(1.0, FOptions.AcousticProfile.HatSubdiv16th01));
  end
  else
  begin
    LDynContrast := 0.55;
    LHat16th := 0.15;
  end;
  LPrevBarWasFillBig := (ABarIdx > 0) and (FProductionPlan.Bars[ABarIdx - 1].DrumPhrase = dprFillBig);
  LSectionEntry := (ABarIdx = 0) or
    (FProductionPlan.Bars[ABarIdx - 1].Arc <> ABarPlan.Arc) or
    (FProductionPlan.Bars[ABarIdx - 1].Feel <> ABarPlan.Feel) or
    LPrevBarWasFillBig;
  LCanUseToms := (Length(FDefinitions) > 1) and (FDefinitions[1].Settings.Kind = pkSnare);

  { 1. Assemble Graph 4 request from Graph 1 votes, Graph 2 7-pass plan,
       corpus groove probabilities & acoustic profile (zero genre shortcuts) }
  LReq := DefaultRhythmBarRequest;
  LReq.Seed := Cardinal(FOptions.Seed);
  LReq.GlobalBarIndex := AGlobalBar;
  LReq.BarIndex := ABarIdx;
  LReq.BarPlan := ABarPlan;
  LReq.AuxPerc := ABarPlan.AuxPerc;
  LReq.Profile := FOptions.AcousticProfile;
  LReq.Learned := FOptions.LearnedProduction;
  LReq.HasLearnedGroove := AHasLearnedGroove;
  for S := 0 to 7 do
    if AGlobalBar * 8 + S < FOpening.KitEligible then
      LReq.KitRestMask := LReq.KitRestMask or (1 shl S);
  if (ABarPlan.Arc in [pakDrop, pakIntro]) or (ABarPlan.DrumPhrase = dprSparse) or
     (LReq.KitRestMask = 255) then
    LReq.PrevBarSnareMask := 0
  else
    LReq.PrevBarSnareMask := FLastPlayedSnareMask;
  LReq.CorpusIsHalfTime := ACorpusIsHalfTime;
  LReq.PrevBarWasFillBig := LPrevBarWasFillBig;
  LReq.SectionEntry := LSectionEntry;
  LReq.AllowBass := Length(FRoleNames) >= 1;
  LReq.AllowKick := FHasLearnedKick;
  LReq.AllowSnare := FHasLearnedSnare or (FHasLearnedKick and not ABarPlan.MeasuredKitOnly);
  LReq.AllowHat := FHasLearnedHat or (AIsRockTrack and not ABarPlan.MeasuredKitOnly);
  LReq.AllowCrash := AAllowCrash;
  LReq.AllowToms := LCanUseToms;
  LReq.IsRockTrack := AIsRockTrack;
  LReq.DrumScale := ADrumScale;
  if FPhrasePlan.Enabled and FPhrasePlan.Solved and ((ABarIdx div 2) >= 0) and
     ((ABarIdx div 2) <= High(FPhrasePlan.Phrases)) then
  begin
    LReq.IsSoloBreathBar := (ABarIdx = FPhrasePlan.Phrases[ABarIdx div 2].EndBar) and
      ((FPhrasePlan.Phrases[ABarIdx div 2].Role = prBreath) or
       (FPhrasePlan.Phrases[ABarIdx div 2].Density = pcdTacet));
    LReq.IsTurnaroundBar := (ABarIdx = FPhrasePlan.Phrases[ABarIdx div 2].EndBar) and
      (FPhrasePlan.Phrases[ABarIdx div 2].Cadence = pcadTurnaround);
  end;

  for S := 0 to 7 do
  begin
    LDecIdx := Integer((AGlobalBar * 8 + S) - FDecisions.FirstCell);
    if (LDecIdx >= 0) and (LDecIdx < Length(FDecisions.Cells)) then
    begin
      if (Length(FDecisions.Cells[LDecIdx].Parts) >= 1) and
         (FDecisions.Cells[LDecIdx].Parts[0].Action = caAttack) then
        LReq.Graph1BassVotes[S] := True;
      for D := 0 to Min(2, High(FDrums)) do
        if (ADrumBase + D <= High(FDecisions.Cells[LDecIdx].Parts)) and
           (FDecisions.Cells[LDecIdx].Parts[ADrumBase + D].Action = caAttack) then
          LReq.Graph1DrumVotes[D, S] := True;
    end;
  end;

  { 2. Solve Graph 4 — genuine 2D Linked Rhythm-Section WFC Lattice (8x4):
       BassRhythm(Y=0) <-> Kick(Y=1) <-> Snare/Tom(Y=2) <-> Hat/Cymbal(Y=3) }
  if not ABarPlan.MeasuredKitOnly and (LReq.KitRestMask = 0) and FEvolutionActive and (FProdChapterIndex = 0) and
     (ABarIdx >= 0) and (ABarIdx <= High(FEvolutionRhythmBars)) and
     FEvolutionRhythmBars[ABarIdx].Solved then
    FLastRhythmBar := FEvolutionRhythmBars[ABarIdx]
  else
    FLastRhythmBar := SolveWfcRhythmBar(LReq);
  if ((LReq.KitRestMask <> 0) or ABarPlan.MeasuredKitOnly or
      FLastRhythmBar.PatternFill or FLastRhythmBar.PatternDrop) and
     not FLastRhythmBar.Solved then
  begin
    if FLastRhythmBar.SearchStatus = gssBacktrackLimit then
      raise EAudio.CreateFmt('Drum window search reached its limit in bar %d', [AGlobalBar]);
    raise EAudio.CreateFmt('Drum window conflicts with the rhythm lattice in bar %d', [AGlobalBar]);
  end;
  if FLastRhythmBar.Solved then Inc(FRhythmLatticeBarsSolved);
  FLastPlayedSnareMask := 0;
  for S := 0 to 7 do
    if FLastRhythmBar.Snare[S] in [rstBackbeat, rstRim] then
      FLastPlayedSnareMask := FLastPlayedSnareMask or (1 shl S);
  Inc(FRhythmLatticeLimbCollisions, FLastRhythmBar.LimbCollisions);
  Inc(FRhythmLatticeBassLockedHits, FLastRhythmBar.BassKickLockedCount);
  FRhythmLatticeShape := FLastRhythmBar.GraphShape;

  { 3. Realize Graph 4's symbolic 2D tokens into continuous physical MIDI velocities
       and kit articulations (Kick / Snare Ghost-Crack-Rim-Toms / Closed-Ride-Open-Crash).
       StepRelVel supplies the shared step contour. On main strikes restore the
       chosen bar's measured deviation before applying the articulation limits. }
  for S := 0 to 7 do
  begin
    // Kick
    case FLastRhythmBar.Kick[S] of
      rktAccent:
      begin
        LRelVel := StepRelVel(0, S);
        LVel := Round((106.0 + 12.0 * LRelVel) * (0.85 + 0.15 * ADrumScale));
        Inc(LVel, SelectedDrumVelocityOffset(LReq, 0, S));
        FDrumBarStepVel[0, S] := ClampByteVel(LVel, 82, 118);
      end;
      rktAnchor:
      begin
        LRelVel := StepRelVel(0, S);
        LVel := Round((90.0 + 14.0 * LRelVel) * (0.85 + 0.15 * ADrumScale));
        Inc(LVel, SelectedDrumVelocityOffset(LReq, 0, S));
        FDrumBarStepVel[0, S] := ClampByteVel(LVel, 68, 110);
      end;
      rktSoft:
      begin
        LRelVel := StepRelVel(0, S);
        LVel := Round((68.0 + 18.0 * LRelVel * (0.65 + 0.35 * LDynContrast)) * ADrumScale);
        FDrumBarStepVel[0, S] := ClampByteVel(LVel, 58, 92);
      end;
    else ;
    end;

    // Snare & Toms
    case FLastRhythmBar.Snare[S] of
      rstRim:
      begin
        LRelVel := StepRelVel(1, S);
        FDrumBarStepVel[1, S] := ClampByteVel(Round(116.0 + 6.0 * LRelVel), 114, 123);
        FDrumBarStepPitch[1, S] := 0;
      end;
      rstBackbeat:
      begin
        LRelVel := StepRelVel(1, S);
        LVel := Round((94.0 + 14.0 * LRelVel) * (0.85 + 0.15 * ADrumScale));
        Inc(LVel, SelectedDrumVelocityOffset(LReq, 1, S));
        FDrumBarStepVel[1, S] := ClampByteVel(LVel, 84, 110);
        FDrumBarStepPitch[1, S] := 0;
      end;
      rstGhost:
      begin
        LRelVel := StepRelVel(1, S);
        FDrumBarStepVel[1, S] := ClampByteVel(Round(38.0 + 16.0 * LRelVel), 36, 56);
        FDrumBarStepPitch[1, S] := 0;
      end;
      rstTomHi:
      begin
        FDrumBarStepVel[1, S] := ClampByteVel(Round(IfThen((ADrumScale < 0.84) and (ABarPlan.Arc <> pakPeak), 78.0, 92.0) * ADrumScale), 64, 106);
        FDrumBarStepPitch[1, S] := Byte(IfThen(LCanUseToms, 48, 0));
      end;
      rstTomMid:
      begin
        FDrumBarStepVel[1, S] := ClampByteVel(Round(IfThen((ADrumScale < 0.84) and (ABarPlan.Arc <> pakPeak), 82.0, 98.0) * ADrumScale), 68, 110);
        FDrumBarStepPitch[1, S] := Byte(IfThen(LCanUseToms, 45, 0));
      end;
      rstTomFloor:
      begin
        FDrumBarStepVel[1, S] := ClampByteVel(Round(IfThen((ADrumScale < 0.84) and (ABarPlan.Arc <> pakPeak), 86.0, 106.0) * ADrumScale), 70, 118);
        FDrumBarStepPitch[1, S] := Byte(IfThen(LCanUseToms, 41, 0));
      end;
    else ;
    end;

    { The one-shot instrument addresses its zones by velocity at one key.
      The physical performer and its replay read the actual score key.
      Preserve explicitly bound substitute instruments on the top lane. }
    if FOptions.EnablePhysicalDrums and (Length(FDefinitions) > 2) and
       (FDefinitions[2].Settings.Kind = pkClosedHat) then
      case FLastRhythmBar.Hat[S] of
        rhtOpen: FDrumBarStepPitch[2, S] := Byte(PercussionKey(pkOpenHat));
        rhtRide: FDrumBarStepPitch[2, S] := Byte(PercussionKey(pkRide));
        rhtCrash: FDrumBarStepPitch[2, S] := PhysicalCrashNote;
      else ;
      end;
    LVelocityToken := FLastRhythmBar.Hat[S];
    if ((FLastRhythmBar.MeasuredOpenMask and (1 shl S)) <> 0) and
       (FOptions.EnablePhysicalDrums or (Length(FDefinitions) <= 2) or
        (FDefinitions[2].Settings.Kind <> pkClosedHat)) then
      LVelocityToken := rhtClosed;
    case LVelocityToken of
      rhtCrash:
        FDrumBarStepVel[2, S] := 124;
      rhtOpen:
      begin
        LRelVel := StepRelVel(2, S);
        FDrumBarStepVel[2, S] := ClampByteVel(Round(100.0 + 8.0 * LRelVel), 98, 110);
      end;
      rhtRide:
      begin
        LRelVel := StepRelVel(2, S);
        FDrumBarStepVel[2, S] := ClampByteVel(Round(82.0 + 10.0 * LRelVel), 80, 93);
      end;
      rhtClosed:
      begin
        LRelVel := StepRelVel(2, S);
        if (S and 1) = 0 then
          FDrumBarStepVel[2, S] := ClampByteVel(Round(58.0 + 15.0 * LRelVel), 50, 75)
        else
          FDrumBarStepVel[2, S] := ClampByteVel(Round(42.0 + 13.0 * LRelVel), 38, 58);
      end;
      rhtAux:
      begin
        LRelVel := StepRelVel(2, S);
        case ABarPlan.AuxPerc of
          oakCowbell, oakHandBell:
          begin
            FDrumBarStepVel[2, S] := ClampByteVel(Round(96.0 + 14.0 * LRelVel), 88, 112);
            FDrumBarStepPitch[2, S] := Byte(PercussionKey(pkCowbell));
          end;
          oakClave, oakWoodblock:
          begin
            FDrumBarStepVel[2, S] := ClampByteVel(Round(92.0 + 14.0 * LRelVel), 84, 110);
            FDrumBarStepPitch[2, S] := Byte(PercussionKey(pkRim));
          end;
          oakTambourine:
          begin
            FDrumBarStepVel[2, S] := ClampByteVel(Round(94.0 + 12.0 * LRelVel), 86, 108);
            FDrumBarStepPitch[2, S] := 0;
          end;
        else
          begin
            { oakShaker: crisp granular pulse }
            FDrumBarStepVel[2, S] := ClampByteVel(Round(62.0 + 12.0 * LRelVel), 54, 76);
            FDrumBarStepPitch[2, S] := 0;
          end;
        end;
      end;
    else ;
    end;
  end;

  { Graph 4 has resolved the selected strokes. Subdivisions from an
    unrelated fill would change the performance of this source bar. }
  if ABarPlan.MeasuredKitOnly or FLastRhythmBar.PatternFill or FLastRhythmBar.PatternDrop then Exit;

  { 4. Continuous 16th-Note Physical Performance Nuance (ghost drags, 16th closed-hat
       ticks, turnaround 16th roll continuity — strictly respecting Graph 4 limb clearance) }
  LGhostSum := 0.0;
  if AHasLearnedGroove then
    for S := 0 to 7 do LGhostSum := LGhostSum + FOptions.LearnedProduction.DrumGhostProb[1, S];

  LKeepCore := AHasLearnedGroove and not ABarPlan.Pinned and
    SelectedCorePattern(ABarPlan, FOptions.LearnedProduction);
  if LKeepCore or not (ABarPlan.DrumPhrase in [dprFillLight, dprFillBig]) then
  begin
    { Preserve the original subdivision when changing the decay.
      Opening a hat keeps its second stroke. Closing a long accent
      must not invent one. }
    if FHasLearnedHat and (LHat16th >= 0.25) and
       ((ABarPlan.DrumPhrase in [dprPocketB, dprDrive]) or (LHat16th >= 0.48)) then
    begin
      for S := 0 to 7 do
        if ((FLastRhythmBar.Hat[S] = rhtClosed) and
            (FLastRhythmBar.ShortenedFrom[S] = rhtRest)) or
           ((FLastRhythmBar.MeasuredOpenMask and (1 shl S)) <> 0) then
        begin
          if ((LHat16th >= 0.55) and ((S and 1) = 1)) or
             ((LHat16th < 0.55) and (((S = 1) or (S = 5)) and (((LBarHash + Cardinal(S)) and 1) = 0))) then
            FDrumBarSubVel[2, S] := ClampByteVel(40 + Integer((LBarHash shr 8) mod 9), 38, 52);
        end;
    end;

    { The hat has its own subdivision evidence. Do not add invented kick
      pickups, ghost notes or rolls to a selected core pattern. }
    if LKeepCore then
      Exit;
    // Feather-soft 16th snare ghost drag leading into a Graph 4 solved backbeat
    if (FHasLearnedSnare or FHasLearnedKick) and (FLastRhythmBar.SnareMainCount >= 1) and
       (ABarPlan.DrumPhrase in [dprPocketB, dprDrive]) and
       ((LDynContrast >= 0.32) or (LGhostSum >= 0.25)) then
    begin
      if ((LBarHash shr 6) and 1) = 0 then LGhostStep := 1 else LGhostStep := 5;
      if (FLastRhythmBar.Snare[LGhostStep] = rstRest) and
         (FLastRhythmBar.Snare[(LGhostStep + 1) and 7] in [rstBackbeat, rstRim]) then
        FDrumBarSubVel[1, LGhostStep] := ClampByteVel(38 + Integer((LBarHash shr 10) mod 9), 36, 48);
    end;

    // Occasional 16th syncopated kick pickup on high-energy Drive + Peak bars
    if FHasLearnedKick and (ABarPlan.DrumPhrase = dprDrive) and (ABarPlan.Arc = pakPeak) and
       (((LBarHash shr 7) and 1) = 1) and (FLastRhythmBar.Kick[7] = rktRest) then
      FDrumBarSubVel[0, 7] := ClampByteVel(Round(74.0 * ADrumScale), 64, 84);
  end
  else if (ABarPlan.DrumPhrase = dprFillLight) and (FHasLearnedSnare or FHasLearnedKick) then
  begin
    // Crisp Bar-4 16th snare/tom turnaround pickup (strictly where Graph 4 cleared Hat[7])
    FDrumBarSubVel[1, 6] := ClampByteVel(Round(48.0 * (0.85 + 0.15 * ADrumScale)), 38, 56);
    FDrumBarSubPitch[1, 6] := 0;
    if FLastRhythmBar.Hat[7] = rhtRest then
    begin
      if FLastRhythmBar.Snare[7] = rstTomHi then
      begin
        FDrumBarSubVel[1, 7] := ClampByteVel(Round(92.0 * ADrumScale), 78, 106);
        FDrumBarSubPitch[1, 7] := Byte(IfThen(LCanUseToms, 48, 0));
      end
      else
      begin
        FDrumBarSubVel[1, 7] := ClampByteVel(Round(IfThen(ADrumScale < 0.85, 86.0, 102.0) * ADrumScale), 72, 112);
        FDrumBarSubPitch[1, 7] := 0;
      end;
    end;
  end
  else if (ABarPlan.DrumPhrase = dprFillBig) and (FHasLearnedSnare or FHasLearnedKick) then
  begin
    if (ADrumScale < 0.84) and (ABarPlan.Arc <> pakPeak) then
    begin
      // Restrained low-punch Bar-8 turnaround: single subtle floor-tom pickup on step 7
      if FLastRhythmBar.Hat[7] = rhtRest then
      begin
        FDrumBarSubVel[1, 7] := ClampByteVel(Round(92.0 * ADrumScale), 74, 96);
        FDrumBarSubPitch[1, 7] := Byte(IfThen(LCanUseToms, 41, 0));
      end;
    end
    else
    begin
      // 16th descending tom-roll continuity on steps 5..7 where Graph 4 solved toms & cleared hat
      for S := 5 to 7 do
      begin
        if (FLastRhythmBar.Hat[S] <> rhtRest) then Continue;
        case FLastRhythmBar.Snare[S] of
          rstBackbeat:
          begin
            FDrumBarSubVel[1, S] := ClampByteVel(Round(92.0 * ADrumScale), 78, 106);
            FDrumBarSubPitch[1, S] := 0;
          end;
          rstTomHi:
          begin
            FDrumBarSubVel[1, S] := ClampByteVel(Round(86.0 * ADrumScale), 74, 100);
            FDrumBarSubPitch[1, S] := Byte(IfThen(LCanUseToms, 48, 0));
          end;
          rstTomMid:
          begin
            FDrumBarSubVel[1, S] := ClampByteVel(Round(94.0 * ADrumScale), 78, 108);
            FDrumBarSubPitch[1, S] := Byte(IfThen(LCanUseToms, 45, 0));
          end;
          rstTomFloor:
          begin
            FDrumBarSubVel[1, S] := ClampByteVel(Round(108.0 * ADrumScale), 90, 118);
            FDrumBarSubPitch[1, S] := Byte(IfThen(LCanUseToms, 41, 0));
          end;
        else ;
        end;
      end;
    end;
  end;
end;
procedure TInstrumentalMusicStream.AdmitProductionCell(const AProgress: TWorkProgressCallback);
const
  CUpDownSeq: array[0..7] of Integer = (0, 1, 2, 3, 2, 1, 2, 3);
  CFlurryUp0: array[0..2] of Integer = (2, 4, 5);
  CFlurryUp1: array[0..2] of Integer = (3, 5, 6);
  CFlurryDn0: array[0..1] of Integer = (5, 3);
  CFlurryDn1: array[0..1] of Integer = (4, 1);
var
  LFrame, LSubFrame, LSubFrame2: TChordFrame;
  LExpr: TMusicalExpressions;
  LMicro, LSubMicro, LSubMicro2: TMusicMicroTimings;
  LBarPlan: TProductionBarPlan;
  LPhraseCell: TPhraseCellPlan;
  LHasPhrase, LLeadIsRest: Boolean;
  LIsRockTrack, LIsBluesPocket, LIsStrumTrack, LDoSoloSplit16, LIsMajChord: Boolean;
  LIsChamberBar, LIsArpFlowBar, LAllowDrums, LAllowKitFallback: Boolean;
  LHasLearnedGroove, LCorpusIsHalfTime, LAllowCrash, LUseRhythmBacking: Boolean;
  LSubMode: TRhythmSubdivisionMode;
  LMeterNum, LGlobalBeat: Integer;
  LTri01, LSync01, LGal01, LRest01, LMeterGain: Double;
  LIsTripletMode, LIsEvenCell, LDoGallopSplit, LDoSkankSplit, LDoSextuplet: Boolean;
  LSubLen0, LSubLen1, LSubLen2: Int64;
  I, J, K, D, LHits, LBarIdx, LStepInBar, LPhraseIdx, LGlobalPhraseIdx, LStepInPhrase: Integer;
  LArpCount, LArpIdx0, LArpIdx1, LDeg, LPitch, LDrumBase: Integer;
  LScaleCount, LGtrRoot, LNewChordRoot, LRiffRoot, LRiffPitch, LSoloVar: Integer;
  LSoloP0, LSoloP1, LSoloVel0, LSoloVel1, LStrumCount, LSwingFrames, LSubSwingFrames, LRawVel: Integer;
  LMotifIdx, LBaseAnchorRoot: Integer;
  LSwingMs, LStrumStepMs, LDrumScale, LStepMs, LBassP, LKickP, LChordP: Double;
  LBassSustainThresh, LBassDriveThresh, LBassHoldThresh, LKickLockThresh, LKickHoldThresh: Double;
  LChordPrimaryThresh, LChordSecondaryThresh, LChordHoldThresh: Double;
  LChordStep, LReleasePercent: Byte;
  LUseBassTemplate, LUseChordTemplate, LSplitPinned: Boolean;
  LChordAction: TChordAction;
  LChordVelocity, LChordSpreadMS: Integer;
  LChordRatio: Double;
  LJit01, LLay01, LSwing01, LDelayMs: Double;
  LUseCorpusChord, LOddStepIsPrimarySnare, LDoDrumSplit16: Boolean;
  LArpPitches: array[0..7] of Integer;
  LScalePitches: array[0..7] of Integer;
  LChordPool: array[0..3] of Integer;
  LFrames, LFrameAt, LHalf0, LHalf1, LAbsCell: Int64;
  LHash: Cardinal;
  LVel, LHumOffset, LRootPitch, LMaxMicroFrames, LSubPitch, LSubVel, LRawPitch: Integer;
  LDoSplit16, LCanSplit, LWeaveGapArp, LChordChangedMidBar: Boolean;
  LMotifStep: TMotifStep;
  LLearnedMotif: TLearnedMotifItem;
  LSharedStep: TSharedRiffStep;
  LSharedPitch: Integer;
  LSharedLead, LMovingLead, LThemePitch, LSharedLine, LUseThemePitch: Boolean;
  LSharedNote, LThemeRegister, LThemeBase: Integer;
  LLearnedAct, LNextLearnedAct: TLearnedMotifStepAction;
  LBreathCutoff: Integer;
  LIsPhraseEndStep, LPrevMotifRest, LNextMotifRest: Boolean;
  LHarmInstId: String;
  LGritVal: Double;
  LBassPkt, LExtPitch, LExtRoot, LExt3rd, LExtInt: Integer;
  LBassLocks: Byte;
  LHas7thAlready: Boolean;
  LLeadSubMode: Integer;
  LJoinFirst, LJoinLead, LJoinThird: Boolean;
  LTouches: TLeadTouches;
  LDelayedTouch: TLeadTouch;
  LKeepLeadPlan: Boolean;
  LLeadSubOffsetQ, LLeadExprFlags: Byte;
  LReturnLine, LFollowContour, LReply, LKeepLeadTie, LHookAnswer: Boolean;
  LAnswerStep, LAnswerPitch, LRestPart: Integer;
  LNegDec: TReplyNegotiatedDecision;
  LLeadSubP0, LLeadSubP1, LLeadSubP2, LLeadSubV0, LLeadSubV1, LLeadSubV2: Integer;
  LVarHash: Cardinal;
  LNextMotifPitch, LPassPitch: Integer;

  procedure SetDrumHitKey(const ADrumIdx, APitch, AVel: Integer);
  begin
    if (ADrumIdx < 0) or (ADrumIdx > High(FDrums)) then Exit;
    if LDrumBase + ADrumIdx > High(LFrame) then Exit;
    LFrame[LDrumBase + ADrumIdx].Action := caAttack;
    SetLength(LFrame[LDrumBase + ADrumIdx].Tones, 1);
    if APitch > 0 then
      LFrame[LDrumBase + ADrumIdx].Tones[0].Pitch := APitch
    else
      LFrame[LDrumBase + ADrumIdx].Tones[0].Pitch := PercussionKey(FDefinitions[ADrumIdx].Settings.Kind);
    LFrame[LDrumBase + ADrumIdx].Tones[0].Velocity := Max(28, Min(127, AVel));
  end;

  procedure SetDrumHit(const ADrumIdx, AVel: Integer);
  begin
    SetDrumHitKey(ADrumIdx, 0, AVel);
  end;

  procedure ClearDrumHit(const ADrumIdx: Integer);
  begin
    if (ADrumIdx < 0) or (ADrumIdx > High(FDrums)) then Exit;
    if LDrumBase + ADrumIdx > High(LFrame) then Exit;
    LFrame[LDrumBase + ADrumIdx].Action := caRest;
    LFrame[LDrumBase + ADrumIdx].Tones := nil;
  end;

  function HasDrumHit(const ADrumIdx: Integer): Boolean;
  begin
    Result := (ADrumIdx >= 0) and (ADrumIdx <= High(FDrums)) and
              (LDrumBase + ADrumIdx <= High(LFrame)) and
              (LFrame[LDrumBase + ADrumIdx].Action = caAttack);
  end;

  function DegreeToPitch(const ADegree, AShift: Integer): Integer;
  var
    LTotal, LOct, LIdx: Integer;
  begin
    if LArpCount <= 0 then Exit(64);
    LTotal := ADegree + AShift;
    LOct := 0;
    while LTotal < 0 do begin Inc(LTotal, LArpCount); Dec(LOct, 12); end;
    while LTotal >= LArpCount do begin Dec(LTotal, LArpCount); Inc(LOct, 12); end;
    LIdx := LTotal;
    Result := LArpPitches[LIdx] + LOct;
    if LIsRockTrack then
    begin
      while Result < 52 do Inc(Result, 12);
      while Result > 74 do Dec(Result, 12);
    end
    else
    begin
      while Result < 60 do Inc(Result, 12);
      while Result > 81 do Dec(Result, 12);
    end;
  end;

  function ScalePitchAt(const AIdx: Integer): Integer;
  begin
    if LScaleCount <= 0 then Exit(67);
    Result := LScalePitches[Max(0, Min(LScaleCount - 1, AIdx))];
  end;

  { Compare newly sounding chord power inside one selected bar. Two
    measured attacks establish a dynamic contour. A loud source recording
    should not make the generated band louder. }
  function ChordAttackRatio(const APattern: TLearnedDrumPattern; const AStep: Integer): Double;
  var
    I, N: Integer;
    Power: Double;
  begin
    Result := 0;
    if APattern.ChordAttacks[AStep].Level <= 0 then Exit;
    Power := 0;
    N := 0;
    for I := 0 to 7 do
      if (APattern.ChordSteps[I] in [1..127]) and (APattern.ChordAttacks[I].Level > 0) then
      begin
        Power := Power + Sqr(ToFloat64(APattern.ChordAttacks[I].Level));
        Inc(N);
      end;
    if N >= 2 then
      Result := Max(0.50, Min(1.25, APattern.ChordAttacks[AStep].Level / Sqrt(Power / N)));
  end;

  procedure SetPowerChord(const ARoot, AVel: Integer; const AAction: TChordAction;
    const ADyadOnly: Boolean = False);
  var
    LV: Integer;
    LUseDyad: Boolean;
  begin
    LV := Max(36, Min(122, (AVel * LBarPlan.DynamicPercent) div 100));
    LFrame[1].Action := AAction;
    LUseDyad := ADyadOnly or (LBarPlan.Voicing = pvrPalmDyad);
    if LUseDyad then
    begin
      SetLength(LFrame[1].Tones, 2);
      LFrame[1].Tones[0].Pitch := ARoot;
      LFrame[1].Tones[0].Velocity := LV;
      LFrame[1].Tones[1].Pitch := ARoot + 7;
      LFrame[1].Tones[1].Velocity := Max(32, LV - 6);
    end
    else
    begin
      SetLength(LFrame[1].Tones, 3);
      LFrame[1].Tones[0].Pitch := ARoot;
      LFrame[1].Tones[0].Velocity := LV;
      LFrame[1].Tones[1].Pitch := ARoot + 7;
      LFrame[1].Tones[1].Velocity := Max(34, LV - 4);
      LFrame[1].Tones[2].Pitch := ARoot + 12;
      LFrame[1].Tones[2].Velocity := Max(32, LV - 10);
    end;
  end;

  procedure SetBluesChord(const ARoot, AVel: Integer; const AAction: TChordAction;
    const AMajor: Boolean);
  var
    LV, LR: Integer;
  begin
    LR := ARoot;
    if (LBarPlan.Voicing in [pvrPowerStack, pvrPalmDyad]) or
       (FOptions.AcousticProfile.Valid and (FOptions.AcousticProfile.Grit01 >= 0.40)) then
    begin
      { Graph 2 Pass 6 voicing_role / heavy grit discipline: clean low power stack
        (or palm dyad) avoids high-gain 3rd/7th intermodulation mud }
      while LR < 40 do Inc(LR, 12);
      while LR > 51 do Dec(LR, 12);
      LV := Max(36, Min(110, (AVel * LBarPlan.DynamicPercent) div 100));
      LFrame[1].Action := AAction;
      if LBarPlan.Voicing = pvrPalmDyad then
      begin
        SetLength(LFrame[1].Tones, 2);
        LFrame[1].Tones[0].Pitch := LR;
        LFrame[1].Tones[0].Velocity := LV;
        LFrame[1].Tones[1].Pitch := LR + 7;
        LFrame[1].Tones[1].Velocity := Max(34, LV - 4);
      end
      else
      begin
        SetLength(LFrame[1].Tones, 3);
        LFrame[1].Tones[0].Pitch := LR;
        LFrame[1].Tones[0].Velocity := LV;
        LFrame[1].Tones[1].Pitch := LR + 7;
        LFrame[1].Tones[1].Velocity := Max(34, LV - 4);
        LFrame[1].Tones[2].Pitch := LR + 12;
        LFrame[1].Tones[2].Velocity := Max(30, LV - 10);
      end;
      Exit;
    end;
    while LR < 43 do Inc(LR, 12);
    while LR > 54 do Dec(LR, 12);
    LV := Max(34, Min(108, (AVel * LBarPlan.DynamicPercent) div 100));
    LFrame[1].Action := AAction;
    SetLength(LFrame[1].Tones, 4);
    LFrame[1].Tones[0].Pitch := LR;
    LFrame[1].Tones[0].Velocity := LV;
    LFrame[1].Tones[1].Pitch := LR + 7;
    LFrame[1].Tones[1].Velocity := Max(32, LV - 4);
    if AMajor then
    begin
      LFrame[1].Tones[2].Pitch := LR + 12;
      LFrame[1].Tones[2].Velocity := Max(30, LV - 8);
      LFrame[1].Tones[3].Pitch := LR + 16;
      LFrame[1].Tones[3].Velocity := Max(28, LV - 12);
    end
    else
    begin
      { Open psychedelic blues minor-7th voicing (R, 5, b7, m3+oct) }
      LFrame[1].Tones[2].Pitch := LR + 10;
      LFrame[1].Tones[2].Velocity := Max(30, LV - 8);
      LFrame[1].Tones[3].Pitch := LR + 15;
      LFrame[1].Tones[3].Velocity := Max(28, LV - 12);
    end;
  end;

  procedure TriggerVocalBend(const APitch, AVel: Integer);
  begin
    LFrame[2].Action := caAttack;
    SetLength(LFrame[2].Tones, 1);
    LFrame[2].Tones[0].Pitch := APitch;
    LFrame[2].Tones[0].Velocity := Max(116, Min(126, AVel));
    if (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent < 100) then
      LExpr[2].VelocityPercent := 100;
  end;

  procedure TriggerCleanLead(const APitch, AVel: Integer; const AAction: TChordAction);
  begin
    LFrame[2].Action := AAction;
    SetLength(LFrame[2].Tones, 1);
    LFrame[2].Tones[0].Pitch := APitch;
    LFrame[2].Tones[0].Velocity := Max(42, Min(104, AVel));
    if (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent > 100) then
      LExpr[2].VelocityPercent := 100;
  end;

  procedure RetuneSharedPart(const APart, ATarget: Integer; const AAttack: Boolean);
  var
    LShift: Integer;
    LTone: Integer;
  begin
    { Respect rests and keep Graph 1/2 voicing, articulation and dynamics. }
    if (LFrame[APart].Action = caRest) or (Length(LFrame[APart].Tones) = 0) then
      Exit;
    LShift := ATarget - LFrame[APart].Tones[0].Pitch;
    for LTone := 0 to High(LFrame[APart].Tones) do
      if not ((LFrame[APart].Tones[LTone].Pitch + LShift) in [0..127]) then
        Exit;
    for LTone := 0 to High(LFrame[APart].Tones) do
      Inc(LFrame[APart].Tones[LTone].Pitch, LShift);
    if AAttack then
      LFrame[APart].Action := caAttack;
  end;

  procedure BeginHook;
  var
    LMinPitch, LMaxPitch, LShift, LTarget, LDelta, LBest, S, J: Integer;
  begin
    FHookShift := 0;
    FAnswerShift := 0;
    if LAbsCell = 0 then
    begin
      FHookRoot := FSharedRoot;
      FHookRegister := LPhraseCell.RegisterShift;
      Exit;
    end;
    { One transposition from the solved bass root, in the octave nearest
      the solved register. Avoid clipping individual notes of a fast run. }
    LMinPitch := 127;
    LMaxPitch := 0;
    for S := 0 to 15 do
      for J := 0 to 2 do
        if FHookLine[S, J] > 0 then
        begin
          LMinPitch := Min(LMinPitch, FHookLine[S, J]);
          LMaxPitch := Max(LMaxPitch, FHookLine[S, J]);
          if (S in FOpening.PairSteps) and (J <= 1) then
            with FOpening.Contour.Pairs[S][J] do
              LMaxPitch := Max(LMaxPitch, FHookLine[S, J] + Upper - Lower);
        end;
    if LMaxPitch = 0 then Exit;
    LTarget := LPhraseCell.RegisterShift - FHookRegister;
    LDelta := 0;
    if (FHookRoot >= 0) and (FSharedRoot >= 0) then
      LDelta := FSharedRoot - FHookRoot;
    LBest := High(Integer);
    LShift := LDelta - 24;
    while LShift <= LDelta + 24 do
    begin
      if (LMinPitch + LShift >= 40) and (LMaxPitch + LShift <= 82) and
         (Abs(LTarget - LShift) < LBest) then
      begin
        LBest := Abs(LTarget - LShift);
        FHookShift := LShift;
      end;
      Inc(LShift, 12);
    end;
    { The original answer's sounding range, including subdivisions,
      guides the octave of the whole replacement figure. }
    if LPhraseCell.HookAnswer.Choices > 0 then
    begin
      LMinPitch := 127;
      LMaxPitch := 0;
      for S := FOpening.Split to FOpening.PhraseEnd - 1 do
        for J := 0 to 2 do
          if FHookLine[S, J] > 0 then
          begin
            LMinPitch := Min(LMinPitch, FHookLine[S, J]);
            LMaxPitch := Max(LMaxPitch, FHookLine[S, J]);
          end;
      FAnswerShift := HookAnswerShift(LPhraseCell.HookAnswer,
        FHookLine[LPhraseCell.HookAnswer.FirstStep, 0] + FHookShift,
        LMinPitch + FHookShift, LMaxPitch + FHookShift);
    end;
  end;

  procedure SetPairIntervals(const ALine: THookPlan);
  var
    H: Integer;
  begin
    if LStepInPhrase in ALine.PairSteps then
      for H := 0 to 1 do
        with ALine.Contour.Pairs[LStepInPhrase][H] do FPairInterval[H] := Upper - Lower;
  end;

  function FollowFragment(const ALine: THookPlan; const APitch: Integer): Integer;
  var
    LMeasured: Integer;
  begin
    { The first attack sets the transposition of this fragment. Keep shared
      lead / bass agreements and leave the optional clash guard in force.
      A spectral octave switch should not force an isolated register jump. }
    LMeasured := ALine.Contour.Pitch[LStepInPhrase];
    if not FFragmentStarted or LSharedLead then
    begin
      FFragmentShift := APitch - LMeasured;
      FFragmentStarted := True;
      if LSharedLead or (((LLeadExprFlags and CLgfMoving) = 0) and
        not (LStepInPhrase in ALine.PairSteps)) then Exit(APitch);
    end;
    if ((LLeadExprFlags and CLgfMoving) <> 0) or (LStepInPhrase in ALine.PairSteps) then
      Exit(FitMovingContour(ALine, LStepInPhrase, FFragmentShift));
    Result := LMeasured + FFragmentShift;
    while Result < 40 do Inc(Result, 12);
    while Result > 82 do Dec(Result, 12);
    if (FLastLeadPitch >= 0) and ((LLeadExprFlags and CLgfMoving) = 0) then
    begin
      while (Result - FLastLeadPitch > 7) and (Result - 12 >= 40) do Dec(Result, 12);
      while (FLastLeadPitch - Result > 7) and (Result + 12 <= 82) do Inc(Result, 12);
    end;
  end;

  procedure ApplySharedRiff;
  var
    LMoving: Boolean;
    LTone: Integer;
  begin
    if (LSharedStep.Partners = 0) or (FSharedRoot < 0) then
      Exit;
    LSharedPitch := FSharedRoot + LSharedStep.Semitones;
    if LSharedPitch < 28 then
      Inc(LSharedPitch, 12)
    else if LSharedPitch > 49 then
      Dec(LSharedPitch, 12);
    LSharedLead := (LSharedStep.Partners and RiffLead) <> 0;
    if FOptions.DisableLearnedGroove then
      Exit;
    LMoving := (LStepInPhrase = 0) or
      (LLearnedMotif.SharedRiff[LStepInPhrase - 1].Partners = 0) or
      (LLearnedMotif.SharedRiff[LStepInPhrase - 1].Semitones <> LSharedStep.Semitones);
    RetuneSharedPart(0, LSharedPitch, LMoving or (LSharedStep.Attacks <> 0));
    if (LSharedStep.Partners and RiffHarmony) <> 0 then
    begin
      LChordChangedMidBar := LChordChangedMidBar or LMoving or
        ((LSharedStep.Attacks and RiffHarmony) <> 0);
      RetuneSharedPart(1, LSharedPitch + 12, LChordChangedMidBar);
      if (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        SetLength(FLastChordPitches, Length(LFrame[1].Tones));
        for LTone := 0 to High(FLastChordPitches) do
          FLastChordPitches[LTone] := LFrame[1].Tones[LTone].Pitch;
      end;
    end;
  end;

  function SnapPitchToHarmony(const ATarget: Integer; const AStrongBeat: Boolean;
    const ARequireChordTone: Boolean = False): Integer;
  var
    LBest, LBestDist, LD, J, LPC, LCand, LMinP, LMaxP, LMaxSearch: Integer;
  begin
    if LIsRockTrack then
    begin
      LMinP := 50;
      LMaxP := 74;
    end
    else
    begin
      LMinP := 55;
      LMaxP := 84;
    end;
    Result := ATarget;
    while Result > LMaxP do Dec(Result, 12);
    while Result < LMinP do Inc(Result, 12);
    if Length(FLastChordPitches) = 0 then Exit;
    LPC := ((Result mod 12) + 12) mod 12;
    for J := 0 to High(FLastChordPitches) do
      if (((FLastChordPitches[J] mod 12) + 12) mod 12) = LPC then Exit;
    if (not ARequireChordTone) and (not AStrongBeat) then
    begin
      { Guard weak steps against harsh minor-2nd clashes against active chord tones }
      for J := 0 to High(FLastChordPitches) do
      begin
        LD := ((LPC - (((FLastChordPitches[J] mod 12) + 12) mod 12)) + 12) mod 12;
        if (LD = 1) or (LD = 11) then
        begin
          LCand := FLastChordPitches[J];
          while LCand < Result - 6 do Inc(LCand, 12);
          while LCand > Result + 6 do Dec(LCand, 12);
          Exit(Max(LMinP, Min(LMaxP, LCand)));
        end;
      end;
      Exit;
    end;
    if not ARequireChordTone then
      for J := 0 to LScaleCount - 1 do
        if (((LScalePitches[J] mod 12) + 12) mod 12) = LPC then Exit;
    LBest := Result;
    LBestDist := 99;
    if ARequireChordTone then LMaxSearch := 6 else LMaxSearch := 2;
    for J := 0 to High(FLastChordPitches) do
    begin
      LCand := FLastChordPitches[J];
      while LCand < Result - 6 do Inc(LCand, 12);
      while LCand > Result + 6 do Dec(LCand, 12);
      LD := Abs(LCand - Result);
      if (LD <= LMaxSearch) and (LD < LBestDist) then
      begin
        LBestDist := LD;
        LBest := LCand;
      end;
    end;
    Result := Max(LMinP, Min(LMaxP, LBest));
  end;

  function TexturePinned(const ATexture: TProductionTextureKind): Boolean;
  var
    Pin: Integer;
  begin
    { Only the operator's matching texture requests extra strikes.
      Evolution can pin bars internally. A drum or instrument pin alone
      does not request a different backing rhythm. }
    if LBarPlan.Texture = ATexture then
      for Pin := 0 to High(FOptions.ProductionPins) do
        with FOptions.ProductionPins[Pin] do
          if (BarIndex = LAbsCell div 8) and (TextureToken <> '') and
             SameText(TextureToken, LBarPlan.TextureToken) then Exit(True);
    Result := False;
  end;

  function IsBarRock(const AIdx: Integer): Boolean;
  var
    LB: TProductionBarPlan;
  begin
    if (AIdx < 0) or (AIdx > High(FProductionPlan.Bars)) then Exit(False);
    LB := FProductionPlan.Bars[AIdx];
    Result := (LB.GuitarStyle in [pgsPowerRiff, pgsPalmChug, pgsHalfTimeHeavy, pgsBluesComp,
                 pgsTripletRiff, pgsOffbeatChop, pgsGallopChug]) or
              (FOptions.AcousticProfile.Valid and (FOptions.AcousticProfile.TimbreFamily = atfRockGuitar) and
               (not (LB.Texture in [ptkChamberPoly, ptkArpeggioFlow, ptkWarmPocket, ptkArp16Up, ptkArp16UpDown, ptkGatedPulse, ptkChimeEighth])));
  end;

  function TouchVelocity(const AIndex: Integer): Integer;
  begin
    Result := Max(20, Min(127, (LVel * LTouches[AIndex].AccentPercent + 50) div 100));
  end;

  function KeepsApproach(const APitch: Integer): Boolean;
  var
    LPrevious, LPlayed: Integer;
  begin
    Result := False;
    if (LStepInPhrase = 0) or LReply or LSharedLead or
       ((LLearnedMotif.ExprFlags[LStepInPhrase] and CLgfJoinFirst) = 0) or
       (LLearnedMotif.Action[LStepInPhrase - 1] <> lmsAttack) or
       (Length(FLastPerformedFrame) < 3) or (FLastPerformedFrame[2].Action = caRest) or
       (Length(FLastPerformedFrame[2].Tones) <> 1) then Exit;
    { A transposition may keep the last interval across a step boundary.
      A new approach or a missing subdivision must earn its own attack. }
    LPrevious := LLearnedMotif.RelSemitone[LStepInPhrase - 1];
    case LLearnedMotif.SubCount[LStepInPhrase - 1] of
      2: Inc(LPrevious, LLearnedMotif.SubDelta1[LStepInPhrase - 1]);
      3: Inc(LPrevious, LLearnedMotif.SubDelta2[LStepInPhrase - 1]);
    end;
    LPlayed := APitch - FLastPerformedFrame[2].Tones[0].Pitch;
    Result := (Abs(LPlayed) in [1..4]) and
      ((LLearnedMotif.RelSemitone[LStepInPhrase] - LPrevious - LPlayed) mod 12 = 0);
  end;

  procedure BalanceChord(const AParts: TChordFrame; var AExpr: TMusicalExpressions);
  var
    I, LIndex, LPeak, LPower: Integer;
    LBar: Int64;
    LKind: TPhysicalInstrumentKind;
  begin
    { The observed mid-band level belongs to the whole voicing. A
      polyphonic synth sums separate voices at their own velocities.
      Share the strongest accent across the notes, retaining the
      balance within the chord and the musician's expression curve. }
    if (Length(AParts) < 2) or (AParts[1].Action <> caAttack) or
       (Length(AParts[1].Tones) < 2) or FOptions.DisableLearnedGroove or
       FOptions.DisableDynamicVoices or not FProductionPlan.OrchestrationEnabled or
       not FOptions.OrchestrationConfig.DynamicMode or not FOptions.OrchestrationConfig.Corpus.Valid then Exit;
    LBar := FAppliedBarOrch - FProdWindowStartBar;
    if (LBar < 0) or (LBar > High(FProductionPlan.Bars)) or FProductionPlan.Bars[LBar].Pinned then Exit;
    if FOptions.EnablePhysicalStrings and TryMapRecipeIdToPhysicalKind(FCurrentRoleIds[1], LKind) then Exit;
    LIndex := FindOrchestrationVoiceIndex(FOptions.OrchestrationConfig.Corpus, FCurrentRoleIds[1]);
    if (LIndex < 0) or not FOptions.OrchestrationConfig.Corpus.Voices[LIndex].HarmTimbre.Valid or
       FOptions.OrchestrationConfig.Corpus.Voices[LIndex].AuthoredBoost then Exit;
    LPeak := 0;
    LPower := 0;
    for I := 0 to High(AParts[1].Tones) do
    begin
      LPeak := Max(LPeak, AParts[1].Tones[I].Velocity);
      Inc(LPower, Sqr(Integer(AParts[1].Tones[I].Velocity)));
    end;
    if LPower = 0 then Exit;
    AExpr := Copy(AExpr);
    if Length(AExpr) = 0 then
    begin
      SetLength(AExpr, Length(AParts));
      for I := 0 to High(AExpr) do AExpr[I] := DefaultMusicalExpression;
    end;
    if AExpr[1].VelocityPercent <= 0 then AExpr[1].VelocityPercent := 100;
    AExpr[1].VelocityPercent := Max(1, Round(AExpr[1].VelocityPercent * LPeak / Sqrt(LPower)));
  end;

  procedure AdmitSlice(var AParts: TChordFrame; const ACount: Int64;
    const AExpr: TMusicalExpressions; const AGates: TMusicAttackGates;
    const AMicro: TMusicMicroTimings; const ATouch: TLeadTouch; const AJoin: Boolean = False);
  var
    LHead: Int64;
    J: Integer;
    LPlayed: TMusicalExpressions;
  begin
    LHead := FChordReleaseFrame - StreamAdmittedFrames;
    if (LHead > 0) and (LHead < ACount) and (Length(AParts) > 1) and
       (AParts[1].Action <> caRest) then
    begin
      { A chord cutoff must not shorten another part's one-shot gate
        or move a delayed attack into the preceding interval. }
      for J := 0 to High(AParts) do
        if (AParts[J].Action = caAttack) and
          (((J <= High(AExpr)) and (AExpr[J].GatePercent > 0) and (AExpr[J].GatePercent < 100)) or
           ((J <= High(AMicro)) and (AMicro[J].DelayFrames +
             Abs(AMicro[J].StrumStepFrames) * Max(0, Length(AParts[J].Tones) - 1) >= LHead))) then
          LHead := ACount;
      if LHead < ACount then
      begin
        FChordTail.Frame := CopyChordFrame(AParts);
        FChordTail.Expr := Copy(AExpr);
        FChordTail.Frames := ACount - LHead;
        for J := 0 to High(FChordTail.Frame) do
          if (J = 1) or (J >= Length(FRoleNames)) then
          begin
            FChordTail.Frame[J].Action := caRest;
            FChordTail.Frame[J].Tones := nil;
          end
          else if FChordTail.Frame[J].Action = caAttack then
            FChordTail.Frame[J].Action := caHold;
      end;
    end
    else LHead := ACount;
    LPlayed := AExpr;
    BalanceChord(AParts, LPlayed);
    AdmitMusicFrame(AParts, LHead, AProgress, LPlayed, AGates, AMicro, ATouch, AJoin);
  end;

  { Resolve a hold before transition validation. A hold carrying the
    next pitch would otherwise be repaired into an early attack. }
  procedure SustainPlayedPart(const APart: Integer);
  begin
    if (APart >= Length(FLastPerformedFrame)) or (FLastPerformedFrame[APart].Action = caRest) then
    begin
      LFrame[APart].Action := caRest;
      LFrame[APart].Tones := nil;
    end
    else
    begin
      LFrame[APart].Action := caHold;
      LFrame[APart].Tones := Copy(FLastPerformedFrame[APart].Tones);
    end;
  end;

  procedure DelayLeadTouch;
  begin
    LDelayedTouch := LTouches[0];
    LTouches[0] := Default(TLeadTouch);
    LJoinLead := LJoinFirst;
    LJoinFirst := False;
  end;

  { The rhythm chooses the boundary. The phrase chooses the notes. }
  procedure SplitLeadFigure;
  begin
    if LDoSoloSplit16 then
    begin
      LFrame[2].Action := caAttack;
      SetLength(LFrame[2].Tones, 1);
      LFrame[2].Tones[0].Pitch := LSoloP0;
      LFrame[2].Tones[0].Velocity := LSoloVel0;
      LSubFrame[2].Action := caAttack;
      SetLength(LSubFrame[2].Tones, 1);
      LSubFrame[2].Tones[0].Pitch := LSoloP1;
      LSubFrame[2].Tones[0].Velocity := LSoloVel1;
    end
    else if LLeadSubMode = 4 then
    begin
      LFrame[2].Action := caRest;
      LFrame[2].Tones := nil;
      LSubFrame[2].Action := caAttack;
      SetLength(LSubFrame[2].Tones, 1);
      LSubFrame[2].Tones[0].Pitch := LLeadSubP0;
      LSubFrame[2].Tones[0].Velocity := LLeadSubV0;
      DelayLeadTouch;
    end
    else Exit;
    Inc(FSubCellLeadEvents);
  end;

  procedure PushPendingSub(const AFrame: TChordFrame; const AFrames: Int64;
    const AExpr: TMusicalExpressions; const AMicro: TMusicMicroTimings);
  begin
    if (FPendingSubCount >= 3) or (AFrames <= 0) then Exit;
    FPendingSubEvents[FPendingSubCount].Frame := AFrame;
    FPendingSubEvents[FPendingSubCount].Frames := AFrames;
    FPendingSubEvents[FPendingSubCount].Expr := Copy(AExpr);
    FPendingSubEvents[FPendingSubCount].Micro := Copy(AMicro);
    FPendingSubEvents[FPendingSubCount].JoinLead := LJoinLead;
    if (LLeadSubMode in [2, 3]) and (FPendingSubCount + 1 < LLeadSubMode) then
      FPendingSubEvents[FPendingSubCount].LeadTouch := LTouches[FPendingSubCount + 1]
    else if FPendingSubCount = 0 then
      FPendingSubEvents[FPendingSubCount].LeadTouch := LDelayedTouch;
    Inc(FPendingSubCount);
  end;

begin
  { Drain a release before the next subdivision or logical cell. }
  if FChordTail.Frames > 0 then
  begin
    SanitizePerformedFrame(FChordTail.Frame);
    AdmitMusicFrame(FChordTail.Frame, FChordTail.Frames, AProgress, FChordTail.Expr,
      nil, nil, Default(TLeadTouch));
    FChordTail := Default(TPendingSubEvent);
    Exit;
  end;
  { Emit queued sub-events (exact-sum triplet, sextuplet, gallop, skank, or 16th splits) }
  if FPendingSubIdx < FPendingSubCount then
  begin
    LSubFrame := CopyChordFrame(FPendingSubEvents[FPendingSubIdx].Frame);
    if (FChordReleaseFrame > 0) and (StreamAdmittedFrames >= FChordReleaseFrame) and
       (Length(LSubFrame) > 1) then
    begin
      LSubFrame[1].Action := caRest;
      LSubFrame[1].Tones := nil;
    end;
    SanitizePerformedFrame(LSubFrame);
    if (not FPerformanceOnly) and FProductionPlan.OrchestrationEnabled and
       (FCurrentHatAuxSlot <> 2) and (Length(FDrums) >= 3) then
    begin
      FMusic.SetBindingTarget(Length(FRoleNames) + 2,
        GetOrCreateDynamicDrum(FCurrentPercKit, 2).Instrument, FDefinitions[2].OutputBus);
      FCurrentHatAuxSlot := 2;
    end;
    AdmitSlice(LSubFrame, FPendingSubEvents[FPendingSubIdx].Frames,
      FPendingSubEvents[FPendingSubIdx].Expr, nil, FPendingSubEvents[FPendingSubIdx].Micro,
      FPendingSubEvents[FPendingSubIdx].LeadTouch, FPendingSubEvents[FPendingSubIdx].JoinLead);
    FPendingSubEvents[FPendingSubIdx] := Default(TPendingSubEvent);
    Inc(FPendingSubIdx);
    if FPendingSubIdx >= FPendingSubCount then
    begin
      FPendingSubCount := 0;
      FPendingSubIdx := 0;
      Inc(FCell);
    end;
    Exit;
  end;

  if FCell = Length(FFrames) then PlanSegment(AProgress);
  LFrame := CopyChordFrame(FDecisions.Cells[FCell].Parts);
  LExpr := Copy(FDecisions.Cells[FCell].Expression);
  LFrames := FDecisions.Cells[FCell].FrameCount;
  LFrameAt := FDecisions.StartFrame;
  for I := 0 to FCell - 1 do Inc(LFrameAt, FDecisions.Cells[I].FrameCount);
  if LFrameAt <> StreamAdmittedFrames then
    raise EAudio.Create('Decision capture differs from the performed clock');

  LAbsCell := FDecisions.FirstCell + FCell;
  FEntryBar := LAbsCell div 8;
  if not FPerformanceOnly then
    EnsureMacroGraphsForBar(LAbsCell div 8);
  LBarIdx := Min(High(FProductionPlan.Bars), Max(0, Integer((LAbsCell div 8) - FProdWindowStartBar)));
  LStepInBar := Integer(LAbsCell mod 8);
  LBarPlan := FProductionPlan.Bars[LBarIdx];
  if not FPerformanceOnly then
    UpdateArcDynamicTarget(LBarPlan.Arc);

  LIsBluesPocket := (LBarPlan.GuitarStyle = pgsBluesComp);
  LIsChamberBar := (LBarPlan.Texture = ptkChamberPoly);
  LIsArpFlowBar := (LBarPlan.ArpStyle = pasArpeggioFlow);
  LAllowDrums := (not FOptions.AcousticProfile.Valid) or
    (FOptions.AcousticProfile.DrumPresence01 >= 0.20) or
    (LBarPlan.MeasuredKitOnly and not FOptions.DisableLearnedGroove and
     (FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat));
  { Bar-texture-aware rock flag: allows cross-song blended tracks (e.g. 60% Lo-Fi +
    40% Stoner Rock) to switch cleanly between warm pocket bars and rock riff bars,
    while preventing single-bar rock dropouts when surrounding bars are rock! }
  LIsRockTrack := IsBarRock(LBarIdx);
  if (not LIsRockTrack) and
     FOptions.AcousticProfile.Valid and (FOptions.AcousticProfile.TimbreFamily = atfRockGuitar) and
     (not (LBarPlan.Texture in [ptkChamberPoly, ptkArpeggioFlow])) and
     (LBarIdx > 0) and (LBarIdx < High(FProductionPlan.Bars)) and
     IsBarRock(LBarIdx - 1) and IsBarRock(LBarIdx + 1) then
    LIsRockTrack := True;
  LIsStrumTrack := (LBarPlan.GuitarStyle = pgsStrumGroove);
  LHasLearnedGroove := (not FOptions.DisableLearnedGroove) and
    FOptions.LearnedProduction.Valid and FOptions.LearnedProduction.HasLearnedGroove;
  LBassSustainThresh := Max(0.30, FMaxBassStepProb * 0.68);
  LBassDriveThresh := Max(0.20, FMaxBassStepProb * 0.46);
  LBassHoldThresh := Max(0.14, FMaxBassStepProb * 0.30);
  LKickLockThresh := Max(0.28, FMaxDrumStepProb[0] * 0.70);
  LKickHoldThresh := Max(0.14, FMaxDrumStepProb[0] * 0.34);
  if FMaxChordStepProb > 0.04 then
  begin
    LChordPrimaryThresh := Max(0.10, Min(0.60, FMaxChordStepProb * 0.72));
    LChordSecondaryThresh := Max(0.05, Min(0.40, FMaxChordStepProb * 0.45));
    LChordHoldThresh := Max(0.03, Min(0.24, FMaxChordStepProb * 0.24));
  end
  else
  begin
    LChordPrimaryThresh := 0.32;
    LChordSecondaryThresh := 0.22;
    LChordHoldThresh := 0.12;
  end;
  LCorpusIsHalfTime := LHasLearnedGroove and
    ((FOptions.LearnedProduction.FeelWeights[SL_FEEL_HALFTIME] >= 0.20) or
     (FOptions.LearnedProduction.DrumStepProb[1, 4] >= FOptions.LearnedProduction.DrumStepProb[1, 2]));
  LAllowCrash := LIsRockTrack or (not FOptions.AcousticProfile.Valid) or
    (FOptions.AcousticProfile.CymbalWash01 >= 0.14);
  if FOptions.AcousticProfile.Valid then
    LDrumScale := 0.72 + 0.30 * Max(0.0, Min(1.0,
      0.45 * FOptions.AcousticProfile.Punch01 +
      0.35 * FOptions.AcousticProfile.Grit01 +
      0.20 * FOptions.AcousticProfile.DrumPresence01))
  else
    LDrumScale := 1.0;
  LStrumStepMs := 0.0;
  LChordChangedMidBar := False;

  LHasPhrase := FPhrasePlan.Enabled and FPhrasePlan.Solved and (Length(FPhrasePlan.Phrases) > 0);
  if LHasPhrase then
  begin
    LPhraseIdx := Min(High(FPhrasePlan.Phrases), Max(0, LBarIdx div 2));
    LGlobalPhraseIdx := Integer((FProdWindowStartBar + LBarIdx) div 2);
    LPhraseCell := FPhrasePlan.Phrases[LPhraseIdx];
    LStepInPhrase := Integer(LAbsCell mod 16);
  end
  else
  begin
    LPhraseCell := Default(TPhraseCellPlan);
    LPhraseIdx := 0;
    LGlobalPhraseIdx := 0;
    LStepInPhrase := 0;
  end;

  LDrumBase := Length(FRoleNames);

  { The variation's last bar remains free for a new turnaround. }
  if FProductionPlan.Solved and (LBarPlan.SectionMotifSlot in [0, 1]) and
     (LBarPlan.BarInSection in [0..3]) and
     ((LBarPlan.Section in [pskThemeA, pskContrastB]) or
      ((LBarPlan.Section = pskThemeAVar) and (LBarPlan.BarInSection < 3))) then
    FSectionHarmony[LBarPlan.SectionMotifSlot, LBarPlan.BarInSection].Apply(LStepInBar, LFrame);

  { Track Graph 1's active harmony chord & bass root for cross-graph linkage }
  if (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
  begin
    SetLength(FLastChordPitches, Length(LFrame[1].Tones));
    for I := 0 to High(LFrame[1].Tones) do
      FLastChordPitches[I] := LFrame[1].Tones[I].Pitch;
  end;
  if (Length(LFrame) >= 1) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
    FLastBassPitch := LFrame[0].Tones[0].Pitch;

  { A single transposition for both bars, even across segment boundaries. }
  if LStepInPhrase = 0 then
    FSharedRoot := -1;
  if FSharedRoot < 0 then
  begin
    if FLastBassPitch >= 0 then
      FSharedRoot := 32 + (FLastBassPitch + 4) mod 12
    else if Length(FLastChordPitches) > 0 then
      FSharedRoot := 32 + (FLastChordPitches[0] + 4) mod 12;
  end;

  { Solve Graph 4 (2D 8x4 Linked Rhythm-Section WFC Lattice) once per bar BEFORE
    realizing Bass & Drums so Bass-Kick accent locks and Drummer limb clearance
    are shared atomically across both voices! }
  if LAllowDrums and (FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat) and
     ((LAbsCell div 8) <> FDrumBarCachedIdx) then
    PlanDrumBar(LAbsCell div 8, LBarIdx, LBarPlan, LDrumBase, LAllowDrums,
      LIsRockTrack, LAllowCrash, LHasLearnedGroove, LCorpusIsHalfTime, LDrumScale);

  { A locally supported kit in a quiet mix may add percussion to the
    existing arrangement. It supplies no new meter or bass evidence. }
  LUseRhythmBacking := not LBarPlan.MeasuredKitOnly and
    (FDrumBarCachedIdx = (LAbsCell div 8)) and FLastRhythmBar.Solved;
  if LUseRhythmBacking then
  begin
    LSubMode := FLastRhythmBar.SubMode;
    LMeterNum := Max(2, Min(7, FLastRhythmBar.MeterNumerator));
    LTri01 := FLastRhythmBar.TripletFeel01;
    LSync01 := FLastRhythmBar.Syncopation01;
    LGal01 := FLastRhythmBar.GallopFeel01;
    LRest01 := FLastRhythmBar.RhythmicRest01;
  end
  else
  begin
    LMeterNum := Max(2, Min(7, LBarPlan.MeterNumerator));
    LTri01 := LBarPlan.TripletFeel01;
    LSync01 := LBarPlan.Syncopation01;
    LGal01 := LBarPlan.GallopFeel01;
    LRest01 := LBarPlan.RhythmicRest01;
    if (LBarPlan.PulseSubdivision = 6) and (LTri01 >= 0.45) and (LBarPlan.Arc in [pakLift, pakPeak]) then
      LSubMode := rsmSextuplet6
    else if (LBarPlan.Texture = ptkTripletGroove) or (LBarPlan.PulseSubdivision in [3, 6]) or (LTri01 >= 0.44) then
    begin
      if (LSync01 >= 0.36) or (LRest01 >= 0.34) or (LBarPlan.Voicing = pvrOffbeatStab) then
        LSubMode := rsmTripletOffbeat
      else
        LSubMode := rsmTriplet3;
    end
    else if (LBarPlan.Texture = ptkGallopDrive) or ((LGal01 >= 0.44) and (LTri01 < 0.40)) then
      LSubMode := rsmGallop
    else if (LBarPlan.Texture = ptkSyncopatedChop) or (LBarPlan.Voicing = pvrOffbeatStab) or
            ((LSync01 >= 0.56) and (LRest01 >= 0.34)) then
      LSubMode := rsmOffbeatSkank
    else if (LBarPlan.PulseSubdivision = 4) or (LBarPlan.ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]) then
      LSubMode := rsmStraight16
    else
      LSubMode := rsmStraight8;
  end;
  if LStepInBar = 0 then
  begin
    Inc(FRhythmSubModeCounts[LSubMode]);
    FLastSubMode := LSubMode;
    FLastMeterNumerator := LMeterNum;
  end;
  LIsTripletMode := LSubMode in [rsmTriplet3, rsmTripletOffbeat];
  LIsEvenCell := (LStepInBar and 1) = 0;

  { Universal non-4/4 metric accent contour (3/4, 5/4, 6/8, 7/8) }
  LMeterGain := 1.0;
  if LMeterNum <> 4 then
  begin
    LGlobalBeat := Integer((LAbsCell div 2) mod LMeterNum);
    case LMeterNum of
      3: if LGlobalBeat = 0 then LMeterGain := 1.08 else LMeterGain := 0.83;
      5: if LGlobalBeat = 0 then LMeterGain := 1.08 else if LGlobalBeat = 3 then LMeterGain := 0.98 else LMeterGain := 0.82;
      6: if LGlobalBeat = 0 then LMeterGain := 1.08 else if LGlobalBeat = 3 then LMeterGain := 0.97 else LMeterGain := 0.82;
      7: if LGlobalBeat = 0 then LMeterGain := 1.08 else if LGlobalBeat in [2, 4] then LMeterGain := 0.97 else LMeterGain := 0.82;
    else
      if LGlobalBeat = 0 then LMeterGain := 1.06 else LMeterGain := 0.86;
    end;
  end;

  { Read the selected step even on a silent score cell. A measured
    rest is distinct from a missing bass pocket. }
  LBassPkt := -1;
  if LHasLearnedGroove then
    LBassPkt := SelectedBassStep(LBarPlan, FOptions.LearnedProduction, LStepInBar);

  if LStepInBar = 0 then
  begin
    FBassSpace := 0;
    if LHasLearnedGroove and (FEntryBar >= FEntryPlan.FirstBar[erBass]) then
    begin
      LBassLocks := 0;
      if LUseRhythmBacking then
        for I := 0 to 7 do
          if (FLastRhythmBar.Kick[I] in [rktAnchor, rktAccent]) and
             (FLastRhythmBar.Bass[I] in [rbtRoot, rbtAccent]) then
            LBassLocks := LBassLocks or (1 shl I);
      FBassSpace := SolveBassSpace(LBarPlan, FOptions.LearnedProduction,
        HashMix32(Cardinal(FOptions.Seed) xor Mul32Wrap(Cardinal(FEntryBar + 1), $9E3779B9)),
        LBassLocks, FBassSpaceRest);
    end;
  end;
  FBassSpaceRest := (FBassSpace and (1 shl LStepInBar)) <> 0;

  { 1. Cross-graph Bass Articulation (locked to Graph 1 root + Graph 2 metric feel + Graph 4 lock) }
  if (Length(LFrame) >= 1) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
  begin
    LRootPitch := LFrame[0].Tones[0].Pitch;
    if LBassPkt = 0 then
    begin
      LFrame[0].Action := caRest;
      LFrame[0].Tones := nil;
    end
    else if LBassPkt >= 128 then
      LFrame[0].Action := caHold
    else if LBassPkt > 0 then
    begin
      { Phase C3: protect exposed melodic replies (FBackingBreak) from sub-pulse
        bass re-strikes where Graph 1 chose a sustained hold; keep downbeats and
        strong bass accents (>= 100) intact. }
      if FBackingBreak and (LFrame[0].Action = caHold) and
         (LStepInBar > 0) and (LBassPkt < 100) then
        LFrame[0].Action := caHold
      else
      begin
        LFrame[0].Action := caAttack;
        LFrame[0].Tones[0].Velocity := Max(40, Min(118,
          Round(LBassPkt * LBarPlan.DynamicPercent / 100.0)));
      end;
    end
    else if LBarPlan.Feel = pfkBreakdown then
    begin
      { Breakdown sub-anchor: massive ringing root on beat 1 }
      if LStepInBar = 0 then
        LFrame[0].Action := caAttack
      else
        LFrame[0].Action := caHold;
    end
    else if LBarPlan.Feel = pfkHalfTime then
    begin
      if LHasLearnedGroove and LCorpusIsHalfTime then
      begin
        { Universal corpus-learned bass pocket: follow the recording's own aligned
          8-step bass & kick attack probabilities across all styles instead of hardcoded patterns. }
        LBassP := FOptions.LearnedProduction.BassStepProb[LStepInBar];
        LKickP := FOptions.LearnedProduction.DrumStepProb[0, LStepInBar];
        if (LBarPlan.GuitarStyle in [pgsPowerRiff, pgsHalfTimeHeavy]) and
           ((LBarIdx and 1) = 1) and (LStepInBar = 6) and
           ((LBassP >= LBassDriveThresh) or ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= LKickLockThresh))) then
        begin
          LFrame[0].Action := caAttack;
          LFrame[0].Tones[0].Pitch := Max(28, LRootPitch - 2);
          LFrame[0].Tones[0].Velocity := Max(48, Min(114,
            Round(((96 * LBarPlan.DynamicPercent) / 100.0) * (0.78 + 0.22 * Max(LBassP, LKickP)))));
        end
        else if (LStepInBar = 0) or (LBassP >= LBassSustainThresh) or
                ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= LKickLockThresh)) then
        begin
          LFrame[0].Action := caAttack;
          LFrame[0].Tones[0].Velocity := Max(38, Min(116,
            Round(LFrame[0].Tones[0].Velocity * (0.78 + 0.22 * Max(LBassP, LKickP)))));
        end
        else if (LBassP < LBassHoldThresh) and (LKickP < LKickHoldThresh) then
          LFrame[0].Action := caHold;
      end
      else if (LBarPlan.GuitarStyle in [pgsPowerRiff, pgsHalfTimeHeavy]) and ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
      begin
        LFrame[0].Action := caAttack;
        LFrame[0].Tones[0].Pitch := Max(28, LRootPitch - 2);
        LFrame[0].Tones[0].Velocity := Max(52, Min(114, (96 * LBarPlan.DynamicPercent) div 100));
      end
      else if LStepInBar in [0, 4] then
        LFrame[0].Action := caAttack
      else if LStepInBar = 3 then
      begin
        LFrame[0].Action := caAttack;
        LFrame[0].Tones[0].Velocity := Max(42, (LFrame[0].Tones[0].Velocity * 88) div 100);
      end
      else
        LFrame[0].Action := caHold;
    end
    else if LBarPlan.Feel = pfkDoubleTime then
    begin
      { Double-time driving engine: tight 8th-note bass sprint locking with double-time kick
        underneath broad ringing rhythm guitar chords! }
      LFrame[0].Action := caAttack;
      if (LStepInBar and 1) = 1 then
        LFrame[0].Tones[0].Velocity := Max(38, (LFrame[0].Tones[0].Velocity * 82) div 100);
    end
    else if (not LHasLearnedGroove) and (LBarPlan.GuitarStyle = pgsPowerRiff) and ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
    begin
      { Fallback flat-7th turnaround riff lock when no corpus groove matrix is present }
      LFrame[0].Action := caAttack;
      LFrame[0].Tones[0].Pitch := Max(28, LRootPitch - 2);
      LFrame[0].Tones[0].Velocity := Max(52, Min(116, (100 * LBarPlan.DynamicPercent) div 100));
    end
    else if LHasLearnedGroove then
    begin
      { Universal corpus-learned bass pocket across all styles & bass articulations }
      LBassP := FOptions.LearnedProduction.BassStepProb[LStepInBar];
      LKickP := FOptions.LearnedProduction.DrumStepProb[0, LStepInBar];
      case LBarPlan.BassStyle of
        pbsEighthDrive:
        begin
          if (LStepInBar = 0) or (LBassP >= LBassDriveThresh) or
             ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= Max(0.22, FMaxDrumStepProb[0] * 0.55))) then
          begin
            LFrame[0].Action := caAttack;
            LFrame[0].Tones[0].Velocity := Max(36, Min(116,
              Round(LFrame[0].Tones[0].Velocity * (0.76 + 0.24 * Max(LBassP, LKickP)))));
          end
          else
            LFrame[0].Action := caHold;
        end;
        pbsOctavePump:
        begin
          if (LStepInBar = 0) or (LBassP >= LBassDriveThresh) or
             ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= Max(0.22, FMaxDrumStepProb[0] * 0.55))) then
          begin
            LFrame[0].Action := caAttack;
            if (LStepInBar and 1) = 1 then
              LFrame[0].Tones[0].Pitch := Min(62, LRootPitch + 12);
            LFrame[0].Tones[0].Velocity := Max(36, Min(116,
              Round(LFrame[0].Tones[0].Velocity * (0.76 + 0.24 * Max(LBassP, LKickP)))));
          end
          else
            LFrame[0].Action := caHold;
        end;
      else
        if (LBarPlan.GuitarStyle = pgsPowerRiff) and ((LBarIdx and 1) = 1) and
           (LStepInBar = 6) and
           ((LBassP >= LBassDriveThresh) or ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= LKickLockThresh))) then
        begin
          LFrame[0].Action := caAttack;
          LFrame[0].Tones[0].Pitch := Max(28, LRootPitch - 2);
          LFrame[0].Tones[0].Velocity := Max(48, Min(116,
            Round(((100 * LBarPlan.DynamicPercent) / 100.0) * (0.76 + 0.24 * Max(LBassP, LKickP)))));
        end
        else if (LStepInBar = 0) or (LBassP >= LBassSustainThresh) or
                ((FMaxDrumStepProb[0] >= 0.16) and (LKickP >= LKickLockThresh)) then
        begin
          LFrame[0].Action := caAttack;
          LFrame[0].Tones[0].Velocity := Max(36, Min(116,
            Round(LFrame[0].Tones[0].Velocity * (0.76 + 0.24 * Max(LBassP, LKickP)))));
        end
        else if (LBassP < LBassHoldThresh) and (LKickP < LKickHoldThresh) then
          LFrame[0].Action := caHold;
      end;
    end
    else
    begin
      case LBarPlan.BassStyle of
        pbsEighthDrive:
        begin
          LFrame[0].Action := caAttack;
          if (LStepInBar and 1) = 1 then
            LFrame[0].Tones[0].Velocity := Max(36, (LFrame[0].Tones[0].Velocity * 86) div 100);
        end;
        pbsOctavePump:
        begin
          LFrame[0].Action := caAttack;
          if (LStepInBar and 1) = 1 then
          begin
            LFrame[0].Tones[0].Pitch := Min(62, LRootPitch + 12);
            LFrame[0].Tones[0].Velocity := Max(36, (LFrame[0].Tones[0].Velocity * 84) div 100);
          end;
        end;
        pbsSyncopated:
        begin
          if LBarPlan.GuitarStyle = pgsPowerRiff then
          begin
            if LStepInBar in [0, 2, 3, 5, 6] then
              LFrame[0].Action := caAttack;
          end
          else if LStepInBar in [0, 3, 4, 6] then
            LFrame[0].Action := caAttack;
        end;
        pbsTripletLock:
        begin
          if LStepInBar in [0, 1, 3, 4, 5, 7] then
            LFrame[0].Action := caAttack
          else if LSubMode = rsmTripletOffbeat then
            LFrame[0].Action := caRest
          else
            LFrame[0].Action := caHold;
        end;
        pbsGallop:
        begin
          LFrame[0].Action := caAttack;
          if (LStepInBar and 1) = 1 then
            LFrame[0].Tones[0].Velocity := Max(40, (LFrame[0].Tones[0].Velocity * 88) div 100);
        end;
        pbsSustain:
        begin
          { Hold Graph 1 bass phrasing when no learned groove matrix exists }
        end;
      end;
    end;

    { Honor Graph 4's stop-time rest pockets when source audio breathes cleanly }
    if (LBassPkt < 0) and LUseRhythmBacking and
       (LStepInBar > 0) and (FLastRhythmBar.Bass[LStepInBar] = rbtRest) and
       ((LRest01 >= 0.42) or (LSubMode in [rsmTripletOffbeat, rsmOffbeatSkank])) then
    begin
      LFrame[0].Action := caRest;
      LFrame[0].Tones := nil;
    end
    { Honor Graph 4's vertically coupled Bass<->Kick WFC accent lock while preserving
      soft mellow dynamic headroom (never artificially slamming bass velocity) }
    else if (LBassPkt < 0) and LUseRhythmBacking and
       (LBarPlan.Feel <> pfkBreakdown) and (LBarPlan.Arc <> pakDrop) and
       (FLastRhythmBar.Bass[LStepInBar] in [rbtRoot, rbtAccent]) and
       ((FLastRhythmBar.Kick[LStepInBar] = rktAccent) or
        ((FLastRhythmBar.Kick[LStepInBar] = rktAnchor) and (LBarPlan.BassStyle <> pbsSustain))) then
    begin
      LFrame[0].Action := caAttack;
      if FLastRhythmBar.Bass[LStepInBar] = rbtAccent then
        LFrame[0].Tones[0].Velocity := Min(116, (LFrame[0].Tones[0].Velocity * 106) div 100);
    end;
    if (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) and (LMeterNum <> 4) then
      LFrame[0].Tones[0].Velocity := Max(34, Min(120, Round(LFrame[0].Tones[0].Velocity * LMeterGain)));
  end;

  { 2. Bar-Anchored Harmony / Chord Articulation (Universal Learned ChordStepProb + Voicing Priors) }
  LChordP := 0.0;
  LChordStep := 0;
  LChordAction := caHold;
  LChordVelocity := 80;
  LChordSpreadMS := 0;
  LUseCorpusChord := False;
  if LHasLearnedGroove then
  begin
    LChordP := FOptions.LearnedProduction.ChordStepProb[LStepInBar];
    { WFC chose the whole bar. Keep the proposed attacks together on
      ordinary chord voices, leaving counterpoint, broken chords and
      explicit chops alone. A tie across different generated pitches
      becomes a new attack in SanitizeChordFrameTransition. }
    if not LIsChamberBar and not LIsArpFlowBar and (LSubMode <> rsmOffbeatSkank) and
       (LBarPlan.GuitarStyle <> pgsOffbeatChop) and (LBarPlan.Voicing <> pvrOffbeatStab) then
      LChordStep := SelectedChordStep(LBarPlan, FOptions.LearnedProduction, LStepInBar);
    if LChordStep = 255 then
      LChordAction := caRest
    else if LChordStep in [1..127] then
    begin
      LChordAction := caAttack;
      LChordVelocity := LChordStep;
      LChordRatio := ChordAttackRatio(FOptions.LearnedProduction.DrumPatterns[
        LBarPlan.GroovePatternIndex], LStepInBar);
      LChordSpreadMS := FOptions.LearnedProduction.DrumPatterns[
        LBarPlan.GroovePatternIndex].ChordAttacks[LStepInBar].SpreadMS;
      if LChordRatio > 0 then
        LChordVelocity := Min(127, Round(LChordVelocity * LChordRatio))
      else if FMaxChordStepProb > 0 then
        LChordVelocity := Round(LChordVelocity * (0.80 + 0.32 * LChordP / FMaxChordStepProb));
    end;
    LUseCorpusChord := (not (LBarPlan.Arc in [pakIntro, pakDrop])) and
      (LBarPlan.Feel <> pfkBreakdown) and (LBarPlan.Feel <> pfkDoubleTime) and
      ((LBarPlan.Feel <> pfkHalfTime) or LCorpusIsHalfTime);
  end;
  { The clock may subdivide for a different part. Keep measured
    attacks, ties and gaps independent for each backing voice. }
  case LSubMode of
    rsmTripletOffbeat: LSplitPinned := TexturePinned(ptkTripletGroove);
    rsmGallop, rsmReverseGallop: LSplitPinned := TexturePinned(ptkGallopDrive);
  else
    LSplitPinned := False;
  end;
  LUseBassTemplate := (LBassPkt < 0) or LSplitPinned;
  LUseChordTemplate := (LChordStep = 0) or LSplitPinned;
  if LIsRockTrack and (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and
     ((Length(LFrame[1].Tones) > 0) or (FLastBassPitch >= 0)) then
  begin
    { Determine current Graph 1 harmony root & major/minor quality }
    if FLastBassPitch >= 0 then LNewChordRoot := FLastBassPitch
    else LNewChordRoot := LFrame[1].Tones[0].Pitch;
    while LNewChordRoot < 40 do Inc(LNewChordRoot, 12);
    while LNewChordRoot > 51 do Dec(LNewChordRoot, 12);

    LIsMajChord := False;
    for K := 0 to High(FLastChordPitches) do
      if ((FLastChordPitches[K] - LNewChordRoot + 120) mod 12) = 4 then
        LIsMajChord := True;
    for K := 0 to High(FLastChordPitches) do
      if ((FLastChordPitches[K] - LNewChordRoot + 120) mod 12) = 3 then
        LIsMajChord := False;

    { Bar-anchored harmonic stability: lock rhythm guitar root at bar downbeat,
      updating mid-bar (step 4) ONLY when Graph 1 genuinely changes chord! }
    if (LStepInBar = 0) or (FBarAnchorRoot < 0) then
    begin
      FBarAnchorRoot := LNewChordRoot;
      FBarAnchorMajor := LIsMajChord;
    end
    else if (LStepInBar = 4) and (LFrame[1].Action = caAttack) and
            ((LNewChordRoot mod 12) <> (FBarAnchorRoot mod 12)) then
    begin
      FBarAnchorRoot := LNewChordRoot;
      FBarAnchorMajor := LIsMajChord;
      LChordChangedMidBar := True;
    end;
    LGtrRoot := FBarAnchorRoot;

    if (LSubMode = rsmOffbeatSkank) or (LBarPlan.GuitarStyle = pgsOffbeatChop) or
       (LBarPlan.Voicing = pvrOffbeatStab) then
    begin
      { Crisp off-beat chop / skank: clear downbeats so bass & kick shine, crisp upstroke on off-beats }
      if LIsEvenCell then
      begin
        LFrame[1].Action := caRest;
        LFrame[1].Tones := nil;
      end
      else
      begin
        LStrumStepMs := -11.0;
        if LIsRockTrack then
          SetPowerChord(LGtrRoot, Max(74, Min(112, Round(94 * LMeterGain))), caAttack, True)
        else
          SetBluesChord(LGtrRoot, Max(72, Min(108, Round(90 * LMeterGain))), caAttack, FBarAnchorMajor);
      end;
    end
    else if LChordStep = 255 then
    begin
      LFrame[1].Action := caRest;
      LFrame[1].Tones := nil;
    end
    else if LChordStep <> 0 then
    begin
      if LChordChangedMidBar then LChordAction := caAttack;
      if LBarPlan.GuitarStyle = pgsBluesComp then
      begin
        LStrumStepMs := IfThen(LIsEvenCell, 20.0, -15.0);
        SetBluesChord(LGtrRoot, LChordVelocity, LChordAction, FBarAnchorMajor);
      end
      else
      begin
        LStrumStepMs := IfThen(LBarPlan.GuitarStyle = pgsHalfTimeHeavy, 13.0, 9.5);
        SetPowerChord(LGtrRoot, LChordVelocity, LChordAction,
          LBarPlan.GuitarStyle in [pgsPalmChug, pgsGallopChug]);
      end;
    end
    else if LUseCorpusChord and (LBarPlan.GuitarStyle in [pgsBluesComp, pgsPowerRiff, pgsPalmChug, pgsHalfTimeHeavy, pgsTripletRiff, pgsGallopChug]) then
    begin
      { Universal corpus-learned chord articulation: honor source ChordStepProb
        rather than hardcoded guitar riff/chug/blues strumming templates. }
      if LBarPlan.GuitarStyle = pgsBluesComp then
      begin
        if (LStepInBar = 0) or LChordChangedMidBar or (LChordP >= LChordPrimaryThresh) then
        begin
          LVel := Round((74.0 + 24.0 * LChordP));
          SetBluesChord(LGtrRoot, LVel, caAttack, FBarAnchorMajor);
          if (LStepInBar and 1) = 1 then LStrumStepMs := -15.0 else LStrumStepMs := 20.0;
        end
        else if (LChordP >= LChordSecondaryThresh) and (LBarPlan.Arc in [pakLift, pakPeak]) then
        begin
          LVel := Round((62.0 + 20.0 * LChordP));
          SetBluesChord(LGtrRoot, LVel, caAttack, FBarAnchorMajor);
          LStrumStepMs := -14.0;
        end
        else
          SetBluesChord(LGtrRoot, 82, caHold, FBarAnchorMajor);
      end
      else
      begin
        if (LBarPlan.GuitarStyle in [pgsPowerRiff, pgsHalfTimeHeavy]) and
           ((LBarIdx and 1) = 1) and (LStepInBar = 6) and (LChordP >= LChordSecondaryThresh) then
        begin
          LStrumStepMs := 9.0;
          SetPowerChord(Max(38, LGtrRoot - 2), Round(84.0 + 22.0 * LChordP), caAttack, False);
        end
        else if (LStepInBar = 0) or LChordChangedMidBar or (LChordP >= LChordPrimaryThresh) then
        begin
          LStrumStepMs := IfThen(LBarPlan.GuitarStyle = pgsHalfTimeHeavy, 13.0, 9.5);
          { Expressive metric pick dynamics: Beat-1 downstroke slams heaviest (104-118),
            Beat-3/mid-bar hits firmly (92-106), off-beat pickups lighter (78-94) so
            power chords breathe dynamically instead of flat 96/96/96 organ pulses. }
          if LStepInBar = 0 then
            LVel := Round(102.0 + 16.0 * LChordP)
          else if LStepInBar = 4 then
            LVel := Round(90.0 + 16.0 * LChordP)
          else
            LVel := Round(76.0 + 18.0 * LChordP);
          SetPowerChord(LGtrRoot, LVel, caAttack, False);
        end
        else if (LChordP >= LChordSecondaryThresh) and
                ((LBarPlan.GuitarStyle in [pgsPalmChug, pgsGallopChug]) or (LBarPlan.Arc in [pakLift, pakPeak])) then
        begin
          LStrumStepMs := IfThen(LBarPlan.GuitarStyle in [pgsPalmChug, pgsGallopChug], 0.0, 6.0);
          SetPowerChord(LGtrRoot, Round(58.0 + 20.0 * LChordP), caAttack, LBarPlan.GuitarStyle in [pgsPalmChug, pgsGallopChug]);
        end
        else if ((LSubMode = rsmTripletOffbeat) or (LRest01 >= 0.45)) and (LStepInBar in [2, 3, 6, 7]) and (LChordP < LChordSecondaryThresh) then
        begin
          { Stop-time breathing pocket on weak beats between riff clusters }
          LFrame[1].Action := caRest;
          LFrame[1].Tones := nil;
        end
        else
          SetPowerChord(LGtrRoot, 96, caHold, False);
      end;
    end
    else case LBarPlan.GuitarStyle of
      pgsBluesComp:
      begin
        if LBarPlan.Feel = pfkBreakdown then
        begin
          LStrumStepMs := 22.0;
          if LStepInBar = 0 then SetBluesChord(LGtrRoot, 92, caAttack, FBarAnchorMajor)
          else SetBluesChord(LGtrRoot, 82, caHold, FBarAnchorMajor);
        end
        else if LBarPlan.Feel in [pfkHalfTime, pfkDoubleTime] then
        begin
          { Multi-layer stratification: wide half-bar blues chord slabs let half-time
            heavy drums OR double-time sprinting drums/bass breathe with crisp separation! }
          LStrumStepMs := 18.0;
          if LStepInBar = 0 then SetBluesChord(LGtrRoot, 96, caAttack, FBarAnchorMajor)
          else if LStepInBar = 4 then SetBluesChord(LGtrRoot, 90, caAttack, FBarAnchorMajor)
          else SetBluesChord(LGtrRoot, 84, caHold, FBarAnchorMajor);
        end
        else if LStepInBar = 0 then
        begin
          SetBluesChord(LGtrRoot, 94, caAttack, FBarAnchorMajor);
          LStrumStepMs := 22.0; // lush low-to-high blues downstroke
        end
        else if (LStepInBar = 3) and (LBarPlan.Arc in [pakPulse, pakLift, pakPeak]) then
        begin
          SetBluesChord(LGtrRoot, 68, caAttack, FBarAnchorMajor);
          LStrumStepMs := -16.0; // soft syncopated high-to-low upstroke brush
        end
        else if (LStepInBar = 4) and (LChordChangedMidBar or (LBarPlan.Arc = pakPeak)) then
        begin
          SetBluesChord(LGtrRoot, 86, caAttack, FBarAnchorMajor);
          LStrumStepMs := 18.0;
        end
        else if (LStepInBar = 6) and ((LBarIdx and 1) = 1) and (LBarPlan.Arc in [pakLift, pakPeak]) then
        begin
          SetBluesChord(LGtrRoot, 74, caAttack, FBarAnchorMajor);
          LStrumStepMs := 15.0;
        end
        else
          SetBluesChord(LGtrRoot, 82, caHold, FBarAnchorMajor);
      end;
      pgsPowerRiff:
      begin
        if LBarPlan.Feel = pfkBreakdown then
        begin
          LStrumStepMs := 14.0;
          if LStepInBar = 0 then SetPowerChord(LGtrRoot, 102, caAttack, False)
          else SetPowerChord(LGtrRoot, 90, caHold, False);
        end
        else if LBarPlan.Feel = pfkHalfTime then
        begin
          LStrumStepMs := 12.0;
          if LStepInBar = 0 then SetPowerChord(LGtrRoot, 110, caAttack, False)
          else if LStepInBar = 4 then SetPowerChord(LGtrRoot, 104, caAttack, False)
          else SetPowerChord(LGtrRoot, 102, caHold, False);
        end
        else if LBarPlan.Feel = pfkDoubleTime then
        begin
          { Layer contrast: broad ringing power-chord wall over double-time drums & 8th bass }
          LStrumStepMs := 10.0;
          if ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
            SetPowerChord(Max(38, LGtrRoot - 2), 104, caAttack, False)
          else if LStepInBar = 0 then SetPowerChord(LGtrRoot, 110, caAttack, False)
          else if LStepInBar = 4 then SetPowerChord(LGtrRoot, 104, caAttack, False)
          else SetPowerChord(LGtrRoot, 98, caHold, False);
        end
        else
        begin
          LStrumStepMs := 9.0;
          if ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
            SetPowerChord(Max(38, LGtrRoot - 2), 104, caAttack, False)
          else if LStepInBar in [0, 3] then
            SetPowerChord(LGtrRoot, 108, caAttack, False)
          else if LStepInBar in [2, 5, 6] then
            SetPowerChord(LGtrRoot, 94, caAttack, False)
          else if ((LBarIdx and 1) = 1) and (LStepInBar = 7) then
            SetPowerChord(Max(38, LGtrRoot - 2), 96, caHold, False)
          else
            SetPowerChord(LGtrRoot, 96, caHold, False);
        end;
      end;
      pgsPalmChug:
      begin
        if LBarPlan.Feel = pfkBreakdown then
        begin
          LStrumStepMs := 14.0;
          if LStepInBar = 0 then SetPowerChord(LGtrRoot, 102, caAttack, False)
          else SetPowerChord(LGtrRoot, 90, caHold, False);
        end
        else if LBarPlan.Feel in [pfkHalfTime, pfkDoubleTime] then
        begin
          if LStepInBar in [0, 4] then
          begin
            SetPowerChord(LGtrRoot, 108, caAttack, False);
            LStrumStepMs := 10.0;
          end
          else if LStepInBar in [2, 6] then
          begin
            SetPowerChord(LGtrRoot, 72, caAttack, True);
            LStrumStepMs := 0.0;
          end
          else
            SetPowerChord(LGtrRoot, 92, caHold, False);
        end
        else if LStepInBar in [0, 3, 4] then
        begin
          SetPowerChord(LGtrRoot, 108, caAttack, False);
          LStrumStepMs := 6.0;
        end
        else
        begin
          { Tighter palm-muted 2-note dyad chug on off-beats lets amp crunch breathe }
          SetPowerChord(LGtrRoot, 68, caAttack, True);
          LStrumStepMs := 0.0;
        end;
      end;
      pgsHalfTimeHeavy:
      begin
        if LBarPlan.Feel = pfkDoubleTime then
        begin
          { Towering half-bar power-chord anchors underneath double-time drums & 8th bass! }
          LStrumStepMs := 10.0;
          if ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
            SetPowerChord(Max(38, LGtrRoot - 2), 104, caAttack, False)
          else if LStepInBar = 0 then
            SetPowerChord(LGtrRoot, 110, caAttack, False)
          else if LStepInBar = 4 then
            SetPowerChord(LGtrRoot, 104, caAttack, False)
          else
            SetPowerChord(LGtrRoot, 98, caHold, False);
        end
        else if LBarPlan.Feel in [pfkSteady, pfkPush, pfkPullback] then
        begin
          { Straight driving / laid-back stoner riff: unmistakable contrast with half-time slabs! }
          LStrumStepMs := IfThen(LBarPlan.Feel = pfkPullback, 11.0, 9.0);
          if ((LBarIdx and 1) = 1) and (LStepInBar = 6) then
            SetPowerChord(Max(38, LGtrRoot - 2), 104, caAttack, False)
          else if LStepInBar in [0, 3, 4] then
            SetPowerChord(LGtrRoot, 108, caAttack, False)
          else if (LStepInBar = 6) and (LBarPlan.Feel <> pfkPullback) then
            SetPowerChord(LGtrRoot, 96, caAttack, False)
          else
            SetPowerChord(LGtrRoot, 96, caHold, False);
        end
        else if LBarPlan.Feel = pfkBreakdown then
        begin
          { Stop-time sludge breakdown: massive downbeat slab ring }
          LStrumStepMs := 14.0;
          if LStepInBar = 0 then
            SetPowerChord(LGtrRoot, 104, caAttack, False)
          else
            SetPowerChord(LGtrRoot, 92, caHold, False);
        end
        else
        begin
          LStrumStepMs := 12.0;
          if LStepInBar = 0 then
            SetPowerChord(LGtrRoot, 110, caAttack, False)
          else if LStepInBar = 4 then
            SetPowerChord(LGtrRoot, 104, caAttack, False)
          else
            SetPowerChord(LGtrRoot, 104, caHold, False);
        end;
      end;
      pgsTripletRiff:
      begin
        LStrumStepMs := 8.5;
        if LStepInBar in [0, 4] then
          SetPowerChord(LGtrRoot, IfThen(LStepInBar = 0, 112, 104), caAttack, False)
        else if (LStepInBar in [1, 5]) then
          SetPowerChord(LGtrRoot, 98, caAttack, False)
        else if (LStepInBar = 7) and ((LBarIdx and 1) = 1) then
          SetPowerChord(Max(38, LGtrRoot - 2), 96, caAttack, False)
        else if LSubMode = rsmTripletOffbeat then
        begin
          LFrame[1].Action := caRest;
          LFrame[1].Tones := nil;
        end
        else
          SetPowerChord(LGtrRoot, 90, caHold, False);
      end;
      pgsGallopChug:
      begin
        LStrumStepMs := IfThen(LIsEvenCell, 6.0, 0.0);
        if LIsEvenCell then
          SetPowerChord(LGtrRoot, IfThen(LStepInBar = 0, 110, 102), caAttack, False)
        else
          SetPowerChord(LGtrRoot, 76, caAttack, True);
      end;
    else
      { Open warm rock chord ringing on Intro / Drop / Resolve }
      LStrumStepMs := 18.0;
      if (LStepInBar = 0) or ((LStepInBar = 4) and LChordChangedMidBar) then
        SetBluesChord(LGtrRoot, 82, caAttack, FBarAnchorMajor)
      else
        SetBluesChord(LGtrRoot, 80, caHold, FBarAnchorMajor);
    end;
  end
  else if LIsStrumTrack and (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and
          (Length(LFrame[1].Tones) > 0) then
  begin
    { Clean / Indie / Acoustic guitar strumming pattern folded to warm fretboard range (MIDI 48..69) }
    LStrumCount := Min(4, Length(LFrame[1].Tones));
    for I := 0 to LStrumCount - 1 do
    begin
      LPitch := LFrame[1].Tones[I].Pitch;
      while LPitch < 48 do Inc(LPitch, 12);
      while LPitch > 69 do Dec(LPitch, 12);
      LChordPool[I] := LPitch;
    end;
    SetLength(LFrame[1].Tones, LStrumCount);
    if LChordStep = 255 then
    begin
      LFrame[1].Action := caRest;
      LFrame[1].Tones := nil;
      LStrumCount := 0;
    end
    else if LChordStep <> 0 then
    begin
      LFrame[1].Action := LChordAction;
      LStrumStepMs := IfThen(LIsEvenCell, 16.0, -14.0);
      LVel := Max(38, Min(106, (LChordVelocity * LBarPlan.DynamicPercent) div 100));
    end
    else if LUseCorpusChord then
    begin
      if (LStepInBar = 0) or (LChordP >= LChordPrimaryThresh) then
      begin
        LFrame[1].Action := caAttack;
        if (LStepInBar and 1) = 1 then LStrumStepMs := -14.0 else LStrumStepMs := 16.0;
        LVel := Max(38, Min(106, Round(((72.0 + 28.0 * LChordP) * LBarPlan.DynamicPercent) / 100.0)));
      end
      else
      begin
        LFrame[1].Action := caHold;
        LVel := 80;
      end;
    end
    else if LStepInBar in [0, 2, 3, 5, 6] then
    begin
      LFrame[1].Action := caAttack;
      case LStepInBar of
        0: begin LVel := 96; LStrumStepMs := 18.0; end;
        3: begin LVel := 90; LStrumStepMs := 16.0; end;
        2, 5: begin LVel := 80; LStrumStepMs := 15.0; end;
      else
        begin LVel := 68; LStrumStepMs := -14.0; end; // lighter upstroke on step 6
      end;
      LVel := Max(38, Min(106, (LVel * LBarPlan.DynamicPercent) div 100));
    end
    else
    begin
      LFrame[1].Action := caHold;
      LVel := 80;
    end;
    for I := 0 to LStrumCount - 1 do
    begin
      LFrame[1].Tones[I].Pitch := LChordPool[I];
      LFrame[1].Tones[I].Velocity := Max(34, LVel - I * 4);
    end;
    if LStrumCount > 0 then
      SortChordTonesAscending(LFrame[1].Tones);
  end
  else if LIsChamberBar and (Length(LFrame) >= 2) then
  begin
    { Native Chamber / Classical Polyphony: preserve Graph 1's exact learned
      voicings and counterpoint with expressive pp..ff dynamic arcs and gentle
      pianist rolled-chord micro-timing on downbeat 3+ note attacks! }
    for K := 0 to 1 do
      if (LFrame[K].Action <> caRest) then
        for I := 0 to High(LFrame[K].Tones) do
          LFrame[K].Tones[I].Velocity := Max(34, Min(120, (LFrame[K].Tones[I].Velocity * LBarPlan.DynamicPercent) div 100));
    if (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) >= 3) and (LStepInBar in [0, 4]) then
      LStrumStepMs := 9.0;
  end
  else if LIsArpFlowBar and (Length(LFrame) >= 2) and (Length(FLastChordPitches) >= 2) then
  begin
    { Flowing Classical / Nocturne / Chamber Broken-Chord Accompaniment:
      ripples Graph 1's actual chord tones cleanly across the mid register }
    LStrumCount := Min(4, Length(FLastChordPitches));
    for I := 0 to LStrumCount - 1 do
    begin
      LPitch := FLastChordPitches[I];
      while LPitch < 48 do Inc(LPitch, 12);
      while LPitch > 71 do Dec(LPitch, 12);
      LChordPool[I] := LPitch;
    end;
    { Ascending-descending broken-chord ripple (0, 1, 2, 1, 0, 1, 2, 1) }
    case (LStepInBar and 3) of
      0: LPitch := LChordPool[0];
      1: LPitch := LChordPool[Min(1, LStrumCount - 1)];
      2: LPitch := LChordPool[Min(2, LStrumCount - 1)];
    else
      LPitch := LChordPool[Min(1, LStrumCount - 1)];
    end;
    LFrame[1].Action := caAttack;
    SetLength(LFrame[1].Tones, 1);
    LFrame[1].Tones[0].Pitch := LPitch;
    LVel := IfThen((LStepInBar and 3) = 0, 82, 68);
    LFrame[1].Tones[0].Velocity := Max(34, Min(112, (LVel * LBarPlan.DynamicPercent) div 100));
    if (LFrame[0].Action <> caRest) then
      for I := 0 to High(LFrame[0].Tones) do
        LFrame[0].Tones[I].Velocity := Max(34, Min(116, (LFrame[0].Tones[I].Velocity * LBarPlan.DynamicPercent) div 100));
  end
  else if (LBarPlan.ArpStyle = pasGatedPad) and ((LChordStep = 0) or TexturePinned(ptkGatedPulse)) and
          (Length(LFrame) >= 2) and
          (LFrame[1].Action = caHold) and ((LStepInBar and 1) = 0) and
          (Length(LFrame[1].Tones) > 0) then
  begin
    { Rhythmic Gated Chord Pulse (soft quarter-beat re-articulation on synth gated bars) }
    LFrame[1].Action := caAttack;
    for I := 0 to High(LFrame[1].Tones) do
      LFrame[1].Tones[I].Velocity := Max(36, (LFrame[1].Tones[I].Velocity * 84) div 100);
  end
  else if (LChordStep = 255) and (Length(LFrame) >= 2) then
  begin
    LFrame[1].Action := caRest;
    LFrame[1].Tones := nil;
  end
  else if (LChordStep <> 0) and (Length(LFrame) >= 2) and
          (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
  begin
    LFrame[1].Action := LChordAction;
    if LChordAction = caAttack then
      for I := 0 to High(LFrame[1].Tones) do
        LFrame[1].Tones[I].Velocity := Max(34, Min(118,
          (LFrame[1].Tones[I].Velocity * LChordVelocity) div 96));
  end
  else if LUseCorpusChord and (not LIsChamberBar) and (not LIsArpFlowBar) and
          (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and
          (Length(LFrame[1].Tones) > 0) then
  begin
    { Universal learned chord-step pocket for synth / keyboard / pad tracks }
    if (LFrame[1].Action = caHold) and
       ((LChordP >= LChordPrimaryThresh) or ((LStepInBar = 0) and (FPerformedChordHoldRun >= 16))) then
    begin
      LFrame[1].Action := caAttack;
      for I := 0 to High(LFrame[1].Tones) do
        LFrame[1].Tones[I].Velocity := Max(34, Min(116,
          Round(LFrame[1].Tones[I].Velocity * (0.74 + 0.26 * Max(LChordP, 0.25)))));
    end
    else if (LFrame[1].Action = caAttack) and (LStepInBar > 0) and
            (not LChordChangedMidBar) and (LChordP < LChordHoldThresh) then
      LFrame[1].Action := caHold
    else if LFrame[1].Action = caAttack then
      for I := 0 to High(LFrame[1].Tones) do
        LFrame[1].Tones[I].Velocity := Max(34, Min(118,
          Round(LFrame[1].Tones[I].Velocity * (0.82 + 0.18 * LChordP))));
  end;
  if Length(LFrame) >= 2 then
  begin
    { Universal non-rock extended harmony realization (v56 Stage A1): when Graph 2
      selects pvrShellSeventh on a clean/non-rock bar and Harmony has a 3-note triad,
      enrich smoothly with its natural 7th (maj7 on major, min7 on minor) so lush
      extended voicings aren't stripped to bare triads. }
    if (not LIsRockTrack) and (LBarPlan.Voicing = pvrShellSeventh) and
       (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) = 3) and
       ((not FOptions.AcousticProfile.Valid) or (FOptions.AcousticProfile.Grit01 < 0.35)) then
    begin
      LExtRoot := LFrame[1].Tones[0].Pitch;
      if FLastBassPitch >= 0 then
        for I := 0 to 2 do
          if (LFrame[1].Tones[I].Pitch mod 12) = (FLastBassPitch mod 12) then
            LExtRoot := LFrame[1].Tones[I].Pitch;
      LExt3rd := 0;
      LHas7thAlready := False;
      for I := 0 to 2 do
      begin
        LExtInt := ((LFrame[1].Tones[I].Pitch - LExtRoot) mod 12 + 12) mod 12;
        if LExtInt in [3, 4] then LExt3rd := LExtInt;
        if LExtInt in [10, 11] then LHas7thAlready := True;
      end;
      if (not LHas7thAlready) and (LExt3rd in [3, 4]) then
      begin
        LExtPitch := LExtRoot + IfThen(LExt3rd = 4, 11, 10);
        while LExtPitch > 74 do Dec(LExtPitch, 12);
        while LExtPitch < 55 do Inc(LExtPitch, 12);
        SetLength(LFrame[1].Tones, 4);
        LFrame[1].Tones[3].Pitch := LExtPitch;
        LFrame[1].Tones[3].Velocity := Max(34, LFrame[1].Tones[0].Velocity - 10);
        SortChordTonesAscending(LFrame[1].Tones);
      end;
    end;
    { [v53-OBS-01] Universal anti-hold-collapse safety net across ALL track families:
      if Harmony held continuously for >= 2 full bars (16 cells), re-articulate cleanly
      on the bar downbeat so no seed can collapse to a handful of multi-bar drones! }
    if (LFrame[1].Action = caHold) and (Length(LFrame[1].Tones) > 0) and
       (LStepInBar = 0) and (FPerformedChordHoldRun >= 16) then
    begin
      LFrame[1].Action := caAttack;
      for I := 0 to High(LFrame[1].Tones) do
        LFrame[1].Tones[I].Velocity := Max(38, Min(112, (LFrame[1].Tones[I].Velocity * 88) div 100));
    end;
    if LFrame[1].Action = caHold then
      Inc(FPerformedChordHoldRun)
    else
      FPerformedChordHoldRun := 0;
  end;
  if (not LIsRockTrack) and (not LIsStrumTrack) and (not LIsChamberBar) and
     (not LIsArpFlowBar) and FOptions.AcousticProfile.Valid and
     (FOptions.AcousticProfile.AttackSoftness01 >= 0.52) and
     (FOptions.AcousticProfile.Grit01 <= 0.30) and
     (Length(LFrame) >= 2) and (LFrame[1].Action = caAttack) and
     (Length(LFrame[1].Tones) >= 2) then
  begin
    { Continuous acoustic-derived soft keyboard chord roll (purely from AttackSoftness01) }
    LStrumStepMs := 8.0 + FOptions.AcousticProfile.AttackSoftness01 * 9.0;
  end;

  { A missing strike and a closed drum window have different meanings.
    Guard subdivisions too, including when the learned kit is unavailable. }
  if (LAbsCell < FOpening.KitEligible) or
     ((FDrumBarCachedIdx = LAbsCell div 8) and
      ((FLastRhythmBar.KitRestMask and (1 shl LStepInBar)) <> 0)) then
    LAllowDrums := False;
  if (FOpening.KitEligible > 0) and (LAbsCell = FOpening.KitEligible) then
    FPhysicalDrumLedger.EarliestFrame := StreamAdmittedFrames;
  { 3. Universal Density-Conserving Groove Realizer, Multi-Tier Articulation & Limb-Coordinated Fills }
  if not LAllowDrums then
  begin
    for D := 0 to High(FDrums) do ClearDrumHit(D);
  end
  else if FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat then
  begin
    if (LAbsCell div 8) <> FDrumBarCachedIdx then
      PlanDrumBar(LAbsCell div 8, LBarIdx, LBarPlan, LDrumBase, LAllowDrums,
        LIsRockTrack, LAllowCrash, LHasLearnedGroove, LCorpusIsHalfTime, LDrumScale);
    for D := 0 to Min(2, High(FDrums)) do
    begin
      if FDrumBarStepVel[D, LStepInBar] > 0 then
        SetDrumHitKey(D, FDrumBarStepPitch[D, LStepInBar], FDrumBarStepVel[D, LStepInBar])
      else
        ClearDrumHit(D);
    end;
  end;

  { Deterministic tier-preserving micro-humanization across both pcLiveRock & pcRichStudio:
    Snare: 1..64 ghost wire brush | 65..112 center crack | 113..127 rimshot | Tom keys 48/45/41
    Hat:   1..78 tight closed hat | 79..96 ride bow      | 97..114 chokeable open | 115..127 bronze crash }
  if FOptions.AcousticProfile.Valid then
    LJit01 := Max(0.0, Min(1.0, FOptions.AcousticProfile.DrumMicroJitter01))
  else
    LJit01 := 0.35;
  for I := 0 to High(FDrums) do
  begin
    if LDrumBase + I > High(LFrame) then Break;
    if LFrame[LDrumBase + I].Action <> caAttack then Continue;
    if Length(LFrame[LDrumBase + I].Tones) > 0 then
    begin
      LRawVel := LFrame[LDrumBase + I].Tones[0].Velocity;
      LRawPitch := LFrame[LDrumBase + I].Tones[0].Pitch;
      if (I = 2) and (LRawVel >= 115) then
        Continue; // keep section-entry bronze crashes intact
      LHash := Cardinal(FOptions.Seed) xor
        Mul32Wrap(Cardinal(QWord(LAbsCell) and $FFFFFFFF), 2654435761) xor
        Mul32Wrap(Cardinal(I + 1), 4099);
      LHash := HashMix32(LHash);
      LHumOffset := Round((Integer((LHash shr 16) mod 9) - 4) * (0.40 + 0.60 * LJit01));
      LVel := Round(LRawVel * (0.86 + 0.14 * (LBarPlan.DynamicPercent / 100.0))) + LHumOffset;
      if (I = 1) and (LRawPitch <> PercussionKey(FDefinitions[1].Settings.Kind)) then
        LVel := Max(72, Min(122, LVel)) // tom fill hits
      else if (I = 1) and (LRawVel <= 64) then
        LVel := Max(34, Min(58, LVel))  // Tier A: soft ghost wire brush
      else if (I = 1) and (LRawVel <= 112) then
        LVel := Max(78, Min(110, LVel)) // Tier B: center backbeat crack
      else if (I = 1) then
        LVel := Max(114, Min(124, LVel)) // Tier C: rimshot accent
      else if (I = 2) and (LRawVel <= 78) then
        LVel := Max(36, Min(76, LVel))  // Tier A: tight closed hi-hat
      else if (I = 2) and (LRawVel <= 96) then
        LVel := Max(80, Min(95, LVel))  // Tier B1: controlled ride bow
      else if (I = 2) then
        LVel := Max(98, Min(112, LVel)) // Tier B2: chokeable half-open hi-hat
      else
        LVel := Max(52, Min(122, LVel)); // Kick
      LFrame[LDrumBase + I].Tones[0].Velocity := LVel;
    end;
  end;

  { Count performed drum hits after groove locking & fills }
  LHits := 0;
  for I := 0 to High(FDrums) do
    if (LDrumBase + I <= High(LFrame)) and (LFrame[LDrumBase + I].Action = caAttack) then
      Inc(LHits);

  { 4. Graph 3 Melodic Motif, Guitar Solo Flurry & Unison Riff Realization }
  LCanSplit := (not FHasArticulation) and (Length(FDecisions.Cells[FCell].Gates) = 0) and
               (LFrames >= 64) and (Length(LFrame) >= 3);
  LMotifIdx := LPhraseCell.MotifSlot;
  LReply := False;
  LKeepLeadTie := False;
  LHookAnswer := False;
  LAnswerPitch := 0;
  LSharedLead := False;
  LSharedPitch := -1;
  FPairInterval[0] := 0;
  FPairInterval[1] := 0;
  FPairAttack := 0;
  if LHasPhrase and (Length(LFrame) >= 3) and
     (LPhraseCell.Role in [prLearnedMotif, prLearnedVar]) and
     (LMotifIdx >= 0) and (LMotifIdx < Length(FOptions.LearnedMotifs.Motifs)) then
  begin
    if LPhraseCell.PlaysHook then
    begin
      if LStepInPhrase = 0 then BeginHook;
      LLearnedMotif := FOpening.Motif;
      LHookAnswer := (LPhraseCell.HookAnswer.Choices > 0) and
        (LStepInPhrase >= FOpening.Split) and (LStepInPhrase < FOpening.PhraseEnd);
      if LHookAnswer then
      begin
        { Keep the solved rhythm and accompaniment. Take the actual
          pitches, subdivisions and touch from the selected example. }
        LAnswerStep := LPhraseCell.HookAnswer.Start + LStepInPhrase - FOpening.Split;
        with FOptions.LearnedMotifs.Motifs[LPhraseCell.HookAnswer.Slot] do
        begin
          LAnswerPitch := Examples[LPhraseCell.HookAnswer.Example].Lead.Pitch[LAnswerStep] + FAnswerShift;
          LLearnedMotif.Accent[LStepInPhrase] := Accent[LAnswerStep];
          LLearnedMotif.SubCount[LStepInPhrase] := SubCount[LAnswerStep];
          LLearnedMotif.SubDelta1[LStepInPhrase] := SubDelta1[LAnswerStep];
          LLearnedMotif.SubDelta2[LStepInPhrase] := SubDelta2[LAnswerStep];
          LLearnedMotif.ExprFlags[LStepInPhrase] := ExprFlags[LAnswerStep];
          LLearnedMotif.Touches[LStepInPhrase] := ExampleTouches(
            FOptions.LearnedMotifs.Motifs[LPhraseCell.HookAnswer.Slot],
            Examples[LPhraseCell.HookAnswer.Example], LAnswerStep);
          if LStepInPhrase = LPhraseCell.HookAnswer.FirstStep then
            LLearnedMotif.ExprFlags[LStepInPhrase] := ExprFlags[LAnswerStep] and not CLgfJoinFirst;
        end;
      end;
    end
    else
    begin
      LLearnedMotif := FOptions.LearnedMotifs.Motifs[LMotifIdx];
      LReply := LStepInPhrase in LPhraseCell.Reply.BreakSteps;
      if LReply then
      begin
        if (LStepInPhrase = 0) or not ((LStepInPhrase - 1) in LPhraseCell.Reply.BreakSteps) then
        begin
          ApplyMotifReply(LLearnedMotif, LPhraseCell.Reply, FReplyLine);
          { An independently chosen second gap in the same passage
            keeps its own pitches in the key of the first figure. }
          if not (LPhraseCell.Reply.Linked and (LStepInPhrase = LPhraseCell.Reply.Link.Second)) and
             not ((LStepInPhrase >= 8) and CanCarryReplyShift(LLearnedMotif,
               LPhraseCell.ThemeLine, LPhraseCell.Reply, LStepInPhrase)) then
            FFragmentStarted := False;
        end;
        LLearnedMotif := FReplyLine.Motif;
      end
      else if (LPhraseCell.ThemeLine.Played <> []) and
              (LPhraseCell.ThemeLine.Example >= 0) and
              (LPhraseCell.ThemeLine.Example < LLearnedMotif.ExampleCount) then
        LLearnedMotif.Touches[LStepInPhrase] := ExampleTouches(LLearnedMotif,
          LLearnedMotif.Examples[LPhraseCell.ThemeLine.Example], LStepInPhrase);
    end;
    if (LPhraseCell.PlaysHook or (LBarPlan.Arc <> pakDrop)) and (LPhraseCell.Density <> pcdTacet) then
    begin
      LSharedStep := LLearnedMotif.SharedRiff[LStepInPhrase];
      ApplySharedRiff;
    end;
  end
  else
    LMotifIdx := -1;
  BuildArpPalette(LArpPitches, LArpCount);
  BuildScalePalette(LScalePitches, LScaleCount);
  LDoSplit16 := False;
  LWeaveGapArp := False;
  LDoSoloSplit16 := False;
  LLeadSubMode := 0;
  LJoinFirst := False;
  LJoinLead := False;
  LTouches := Default(TLeadTouches);
  LDelayedTouch := Default(TLeadTouch);
  LKeepLeadPlan := (LMotifIdx >= 0) or (LHasPhrase and (LPhraseCell.Role = prNativeFollow));
  LJoinThird := False;
  LLeadSubOffsetQ := 0;
  LLeadExprFlags := 0;
  LLeadSubP0 := 67;
  LLeadSubP1 := 69;
  LLeadSubP2 := 72;
  LLeadSubV0 := 92;
  LLeadSubV1 := 84;
  LLeadSubV2 := 94;
  LSoloP0 := 67;
  LSoloP1 := 69;
  LSoloVel0 := 96;
  LSoloVel1 := 88;

  if LHasPhrase and (Length(LFrame) >= 3) and
     ((LArpCount >= 2) or (LPhraseCell.Role in [prLearnedMotif, prLearnedVar, prNativeFollow, prBluesVocal, prSoloFlurry, prRiffUnison])) then
  begin
    case LPhraseCell.Role of
      prBluesVocal:
      begin
        { Soulful Human-Paced Blues-Psych Vocal Lead Phrasing:
          3-to-5 note statements with deliberate whole-step string bends (vel >= 116),
          delayed-onset vibrato bloom on sustained notes, liquid 16th blues pickup bursts,
          and generous breathing air so chords, bass & drums shine through! }
        LHash := Cardinal(FOptions.Seed) xor Mul32Wrap(Cardinal(LGlobalPhraseIdx + 1), 2654435761);
        LHash := HashMix32(LHash);
        LSoloVar := Integer((LHash shr 16) mod 3);

        case LStepInPhrase of
          0:
          begin
            { Opening soulful whole-step string bend cry! }
            TriggerVocalBend(ScalePitchAt(4 + (LSoloVar and 1)), 120);
          end;
          1, 2:
          begin
            { Sustain the bent note into natural delayed hand vibrato bloom }
            TriggerCleanLead(ScalePitchAt(4 + (LSoloVar and 1)), 96, caHold);
          end;
          3:
          begin
            { Gentle lyrical descending step }
            TriggerCleanLead(ScalePitchAt(3), (90 * LBarPlan.DynamicPercent) div 100, caAttack);
          end;
          4:
          begin
            { Warm blues root / minor-3rd resolution }
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 0, 2, 0)), (86 * LBarPlan.DynamicPercent) div 100, caAttack);
          end;
          5:
          begin
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 0, 2, 0)), 84, caHold);
          end;
          6, 7, 8:
          begin
            { Generous breathing space: let staggered chords, bass & swung kit breathe! }
            LFrame[2].Action := caRest;
            LFrame[2].Tones := nil;
          end;
          9:
          begin
            if (LPhraseCell.Density <> pcdSparseSing) and ((LSoloVar = 1) or (LBarPlan.Arc = pakPeak)) and LCanSplit then
            begin
              { Liquid 16th-note blues-scale turnaround flourish leading into the climax bend }
              LDoSoloSplit16 := True;
              LSoloP0 := ScalePitchAt(2);
              LSoloP1 := ScalePitchAt(4);
              LSoloVel0 := 92;
              LSoloVel1 := 74;
              if (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent > 100) then
                LExpr[2].VelocityPercent := 100;
            end
            else if LPhraseCell.Density <> pcdSparseSing then
              TriggerCleanLead(ScalePitchAt(2), (86 * LBarPlan.DynamicPercent) div 100, caAttack)
            else
            begin
              LFrame[2].Action := caRest;
              LFrame[2].Tones := nil;
            end;
          end;
          10:
          begin
            { Soaring vocal climax bend! }
            TriggerVocalBend(ScalePitchAt(Min(7, 5 + Ord(LSoloVar = 2))), 124);
          end;
          11:
          begin
            TriggerCleanLead(ScalePitchAt(Min(7, 5 + Ord(LSoloVar = 2))), 98, caHold);
          end;
          12:
          begin
            { Tender downward vocal cadence }
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 2, 3, 0)), (86 * LBarPlan.DynamicPercent) div 100, caAttack);
          end;
          13:
          begin
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 2, 3, 0)), 82, caHold);
          end;
        else
          { Steps 14..15: clean breathing tail }
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
        end;
      end;
      prSoloFlurry:
      begin
        { Psychedelic / Classic Rock Electric Guitar Solo:
          Deterministic phrase-level motif variation across a 2-bar (16-step) arc
          combining whole-step vocal string bends, crisp 16th-note pentatonic flurries
          (kept <= 104 vel for razor-clean intonation), and natural breathing rests! }
        LHash := Cardinal(FOptions.Seed) xor Mul32Wrap(Cardinal(LGlobalPhraseIdx + 1), 2654435761);
        LHash := HashMix32(LHash);
        LSoloVar := Integer((LHash shr 16) mod 3); // 0, 1 or 2 lick variation per solo phrase

        case LStepInPhrase of
          0:
          begin
            { Opening howling wail with whole-step vocal blues bend! }
            TriggerVocalBend(ScalePitchAt(4 + (LSoloVar and 1)), 120);
          end;
          1, 2:
          begin
            TriggerCleanLead(ScalePitchAt(4 + (LSoloVar and 1)), 98, caHold);
          end;
          3:
          begin
            { Expressive blues grace pickup }
            TriggerCleanLead(ScalePitchAt(3), (92 * LBarPlan.DynamicPercent) div 100, caAttack);
          end;
          4, 5, 6:
          begin
            { Expressive climbing pentatonic guitar phrase: sustain step 4 cleanly
              and reserve crisp 16th pickup bursts for steps 5..6 (step 5 only at
              fast tempos > 125 BPM so high-BPM rock solos sing instead of chattering). }
            if LStepInPhrase = 4 then
              TriggerCleanLead(ScalePitchAt(3), 90, caHold)
            else if LCanSplit and ((LStepInPhrase = 5) or (TempoMicrosecondsAtCell(LAbsCell) >= 480000)) then
            begin
              LDoSoloSplit16 := True;
              if LSoloVar = 2 then
              begin
                LSoloP0 := ScalePitchAt(Min(7, CFlurryUp1[LStepInPhrase - 4]));
                LSoloP1 := ScalePitchAt(Max(0, CFlurryUp0[LStepInPhrase - 4]));
              end
              else
              begin
                LSoloP0 := ScalePitchAt(Min(7, CFlurryUp0[LStepInPhrase - 4] + (LSoloVar and 1)));
                LSoloP1 := ScalePitchAt(Min(7, CFlurryUp1[LStepInPhrase - 4] + (LSoloVar and 1)));
              end;
              LSoloVel0 := Max(68, Min(100, (94 * LBarPlan.DynamicPercent) div 100));
              LSoloVel1 := Max(56, Min(80, (74 * LBarPlan.DynamicPercent) div 100));
              if (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent > 100) then
                LExpr[2].VelocityPercent := 100;
            end
            else
              TriggerCleanLead(ScalePitchAt(Min(7, CFlurryUp1[LStepInPhrase - 4])), 94, caAttack);
          end;
          7:
          begin
            { Screaming climax whole-step bend — lets Karplus BodyDrive feedback sing! }
            TriggerVocalBend(ScalePitchAt(IfThen(LSoloVar = 1, 7, 6)), 124);
          end;
          8, 9:
          begin
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 1, 7, 6)), 102, caHold);
          end;
          10, 11:
          begin
            { Descending blues turnaround: let step 10 step cleanly, 16th pickup on step 11 }
            if LCanSplit and (LStepInPhrase = 11) then
            begin
              LDoSoloSplit16 := True;
              LSoloP0 := ScalePitchAt(CFlurryDn0[LStepInPhrase - 10] + IfThen(LSoloVar = 2, 1, 0));
              LSoloP1 := ScalePitchAt(CFlurryDn1[LStepInPhrase - 10] + IfThen(LSoloVar = 2, 1, 0));
              LSoloVel0 := Max(64, Min(98, (92 * LBarPlan.DynamicPercent) div 100));
              LSoloVel1 := Max(54, Min(78, (72 * LBarPlan.DynamicPercent) div 100));
              if (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent > 100) then
                LExpr[2].VelocityPercent := 100;
            end
            else
              TriggerCleanLead(ScalePitchAt(CFlurryDn0[LStepInPhrase - 10]), 94, caAttack);
          end;
          12:
          begin
            { Strong resolving guitar sustain landing on root or 5th }
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 0, 0, 4)), (98 * LBarPlan.DynamicPercent) div 100, caAttack);
          end;
          13:
          begin
            TriggerCleanLead(ScalePitchAt(IfThen(LSoloVar = 0, 0, 4)), 96, caHold);
          end;
        else
          { Steps 14..15: clean breathing rest so drums & rhythm wall slam forward }
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
        end;
      end;
      prRiffUnison:
      begin
        { Gutsy mid-register fuzz/crunch unison riff locked one octave above bar-anchored root }
        if FBarAnchorRoot >= 0 then LRiffRoot := FBarAnchorRoot
        else if FLastBassPitch >= 0 then LRiffRoot := FLastBassPitch
        else if LScaleCount > 0 then LRiffRoot := LScalePitches[0] - 12
        else LRiffRoot := 40;
        while LRiffRoot < 52 do Inc(LRiffRoot, 12);
        while LRiffRoot > 63 do Dec(LRiffRoot, 12);

        if (LPhraseCell.Density = pcdSparseSing) and (LStepInPhrase >= 10) then
        begin
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
        end
        else
        begin
          case LStepInPhrase of
            0, 2, 8, 10:
              TriggerCleanLead(LRiffRoot, (100 * LBarPlan.DynamicPercent) div 100, caAttack);
            3:
              { Minor 3rd blues riff stab }
              TriggerCleanLead(LRiffRoot + 3, (96 * LBarPlan.DynamicPercent) div 100, caAttack);
            5:
              { 4th / 5th riff lift }
              TriggerCleanLead(LRiffRoot + 5, (94 * LBarPlan.DynamicPercent) div 100, caAttack);
            6:
              TriggerCleanLead(LRiffRoot + 7, (98 * LBarPlan.DynamicPercent) div 100, caAttack);
            11:
              { Heavy stoner flat-5th / blue note vocal bend turnaround! }
              TriggerVocalBend(LRiffRoot + 6, 118);
            12:
              TriggerCleanLead(LRiffRoot + 3, (94 * LBarPlan.DynamicPercent) div 100, caAttack);
            13:
              TriggerCleanLead(LRiffRoot - 2, (98 * LBarPlan.DynamicPercent) div 100, caAttack);
            1, 4, 7, 9:
            begin
              if LStepInPhrase = 4 then LRiffPitch := LRiffRoot + 3
              else if LStepInPhrase = 7 then LRiffPitch := LRiffRoot + 7
              else LRiffPitch := LRiffRoot;
              TriggerCleanLead(LRiffPitch, 94, caHold);
            end;
          else
            LFrame[2].Action := caRest;
            LFrame[2].Tones := nil;
          end;
        end;
      end;
      prArpCounter:
      begin
        { Graph 3 explicitly hands the spotlight to Graph 2's rhythmic arpeggio }
        LDoSplit16 := LCanSplit and (LBarPlan.ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]);
        if not LDoSplit16 then
        begin
          { 8th-note melodic chord ripple when Graph 2 is in 8th/chime/pocket mode }
          LArpIdx0 := LStepInBar mod LArpCount;
          LFrame[2].Action := caAttack;
          SetLength(LFrame[2].Tones, 1);
          LFrame[2].Tones[0].Pitch := LArpPitches[LArpIdx0];
          LFrame[2].Tones[0].Velocity := Max(42, Min(100, LBarPlan.ArpVelocity - IfThen((LStepInBar and 1) = 1, 8, 0)));
        end;
      end;
      prBreath:
      begin
        if LPhraseCell.Density = pcdTacet then
        begin
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
        end
        else
        begin
          { Preserve Graph 1's solved lead contour through the phrase's active
            speaking span (derived from learned mean phrase length, default 8
            steps) before entering a clean breathing rest, rather than wiping
            logical lead attacks with a canned single-note bloom. }
          if FOptions.LearnedMotifs.Valid and (FOptions.LearnedMotifs.MeanPhraseSteps >= 2.0) then
            LBreathCutoff := Max(6, Min(12, ((Round(FOptions.LearnedMotifs.MeanPhraseSteps) + 1) div 2) * 2))
          else
            LBreathCutoff := 8;
          if LStepInPhrase < LBreathCutoff then
          begin
            if (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
            begin
              for I := 0 to High(LFrame[2].Tones) do
              begin
                LFrame[2].Tones[I].Pitch := SnapPitchToHarmony(LFrame[2].Tones[I].Pitch,
                  (LStepInBar in [0, 4]), (LStepInPhrase = LBreathCutoff - 1));
                LFrame[2].Tones[I].Velocity := Max(36, Min(114,
                  (LFrame[2].Tones[I].Velocity * LBarPlan.DynamicPercent) div 100));
              end;
            end
            else if not FOptions.LearnedMotifs.Valid then
            begin
              { Unlearned fallback when Graph 1 has no lead activity on bar 1 }
              LPitch := SnapPitchToHarmony(DegreeToPitch(2, 0), True, True);
              if LStepInPhrase = 0 then
              begin
                LFrame[2].Action := caAttack;
                SetLength(LFrame[2].Tones, 1);
                LFrame[2].Tones[0].Pitch := LPitch;
                LFrame[2].Tones[0].Velocity := Max(56, Min(96, (82 * LBarPlan.DynamicPercent) div 100));
              end
              else if (LStepInPhrase >= 1) and (LStepInPhrase <= 7) then
              begin
                LFrame[2].Action := caHold;
                SetLength(LFrame[2].Tones, 1);
                LFrame[2].Tones[0].Pitch := LPitch;
                LFrame[2].Tones[0].Velocity := Max(56, Min(96, (82 * LBarPlan.DynamicPercent) div 100));
              end;
            end;
          end
          else
          begin
            LFrame[2].Action := caRest;
            LFrame[2].Tones := nil;
          end;
        end;
      end;
      prNativeFollow:
      begin
        { Preserve Graph 1's native solved melody/counterpoint with dynamic arc scaling
          and [v54-GEN-01] harmonic clash protection on strong beats. }
        if (LFrame[2].Action <> caRest) then
          for I := 0 to High(LFrame[2].Tones) do
          begin
            LFrame[2].Tones[I].Pitch := SnapPitchToHarmony(LFrame[2].Tones[I].Pitch,
              (LStepInBar in [0, 4]), (LStepInPhrase = 15));
            LFrame[2].Tones[I].Velocity := Max(36, Min(122, (LFrame[2].Tones[I].Velocity * LBarPlan.DynamicPercent) div 100));
          end;
      end;
      prLearnedMotif, prLearnedVar:
      begin
        { Data-First Corpus-Mined & Weighted-Blended 2-Bar Motif Performance:
          [v54-GEN-01] Cadence-safe phrase termination using learned phrase lengths
          instead of hard mid-bar step guillotines, plus off-beat orphan blip suppression. }
        if LMotifIdx >= 0 then
        begin
          LLearnedAct := LLearnedMotif.Action[LStepInPhrase];
          if LStepInPhrase in LPhraseCell.Reply.LeadRests then LLearnedAct := lmsRest;
          { A variation can develop the answer. Protect its head. }
          LFollowContour := LReply or (LPhraseCell.PlaysHook and (LAbsCell < 16) and
            (LStepInPhrase in FOpening.Contour.Known));
          if LPhraseCell.PlaysHook and ((LStepInPhrase = 0) or (LStepInPhrase = FOpening.Split)) then
            FFragmentStarted := False;
          LReturnLine := LPhraseCell.PlaysHook and (LAbsCell >= 16) and
            (LHookAnswer or (LPhraseCell.Role = prLearnedMotif) or (LStepInPhrase < FOpening.Split)) and
            (FHookLine[LStepInPhrase, 0] > 0);

          { Compute beat-aligned breath cutoff from learned corpus phrase length (even beat: 8/12/14/16) }
          if FOptions.LearnedMotifs.MeanPhraseSteps >= 2.0 then
            LBreathCutoff := Max(8, Min(16, ((Round(FOptions.LearnedMotifs.MeanPhraseSteps) + 1) div 2) * 2))
          else
            LBreathCutoff := 12;
          if LPhraseCell.Density = pcdTacet then
            LBreathCutoff := 0
          else if LBarPlan.Arc = pakDrop then
            LBreathCutoff := Min(LBreathCutoff, 8)
          else if LPhraseCell.Density = pcdSparseSing then
            LBreathCutoff := Min(LBreathCutoff, 12)
          else if LPhraseCell.Density = pcdDrivingPeak then
            LBreathCutoff := 16;

          { A measured reply in this phrase is stronger evidence than
            the mean length across unrelated phrases in the same bank. }
          if LPhraseCell.ThemeLine.Played <> [] then
          begin
            LBreathCutoff := 16;
            for K := 0 to 15 do
              if not (K in LPhraseCell.ThemeLine.Played) then LLearnedMotif.Action[K] := lmsRest;
            LLearnedAct := LLearnedMotif.Action[LStepInPhrase];
          end;
          if LSharedLead or LReply then
            LBreathCutoff := 16;
          if LPhraseCell.PlaysHook then LBreathCutoff := FOpening.PhraseEnd;
          if LStepInPhrase >= LBreathCutoff then
            LLearnedAct := lmsRest;

          { Suppress isolated 1-step odd-offbeat orphan blips surrounded by rests
            (never suppress steps carrying measured sub-beat runs or off-beat pickups!) }
          if (LPhraseCell.ThemeLine.Played = []) and (not LPhraseCell.PlaysHook) and
             (not LSharedLead) and (LLearnedAct = lmsAttack) and ((LStepInPhrase and 1) = 1) and
             (LLearnedMotif.SubCount[LStepInPhrase] <= 1) and
             (LLearnedMotif.SubOffsetQ[LStepInPhrase] = 0) then
          begin
            LPrevMotifRest := (LStepInPhrase = 0) or (LLearnedMotif.Action[LStepInPhrase - 1] = lmsRest);
            LNextMotifRest := (LStepInPhrase >= LBreathCutoff - 1) or (LStepInPhrase = 15) or
                              (LLearnedMotif.Action[LStepInPhrase + 1] = lmsRest);
            if LPrevMotifRest and LNextMotifRest then
              LLearnedAct := lmsRest;
          end;

          { Determine whether this note ends the phrase (look ahead past any trailing lmsHold
            steps of the same note so a held cadence note snaps its ATTACK pitch cleanly!) }
          K := LStepInPhrase + 1;
          while (K <= 15) and (K < LBreathCutoff) and (LLearnedMotif.Action[K] = lmsHold) do
            Inc(K);
          if (K > 15) or (K >= LBreathCutoff) then
            LNextLearnedAct := lmsRest
          else
            LNextLearnedAct := LLearnedMotif.Action[K];
          LIsPhraseEndStep := (LLearnedAct <> lmsRest) and (LNextLearnedAct = lmsRest);

          if LLearnedAct = lmsRest then
          begin
            LFrame[2].Action := caRest;
            LFrame[2].Tones := nil;
            { A learned rest also applies to the arpeggiator. }
          end
          else
          begin
            if Length(FLastChordPitches) > 0 then LBaseAnchorRoot := 60 + (((FLastChordPitches[0] mod 12) + 12) mod 12)
            else if FLastBassPitch >= 0 then LBaseAnchorRoot := 60 + (((FLastBassPitch mod 12) + 12) mod 12)
            else LBaseAnchorRoot := 60;
            { Continuous octave-closest anchor (eliminates sudden 11-semitone
              mid-phrase register cliffs when bass crosses G/G#). }
            if FLastLeadPitch >= 0 then
            begin
              while (LBaseAnchorRoot - 12 >= 53) and
                    (Abs((LBaseAnchorRoot - 12) - FLastLeadPitch) < Abs(LBaseAnchorRoot - FLastLeadPitch)) do
                Dec(LBaseAnchorRoot, 12);
              while (LBaseAnchorRoot + 12 <= 72) and
                    (Abs((LBaseAnchorRoot + 12) - FLastLeadPitch) < Abs(LBaseAnchorRoot - FLastLeadPitch)) do
                Inc(LBaseAnchorRoot, 12);
            end
            else if LBaseAnchorRoot > 67 then
              Dec(LBaseAnchorRoot, 12);

            LLeadExprFlags := LLearnedMotif.ExprFlags[LStepInPhrase];
            { The two-bar plan owns timing during a backing break.
              FollowFragment still owns its pitch and transposition. }
            LUseThemePitch := (LPhraseCell.ThemeLine.Played <> []) and not LReply;
            LMovingLead := LHookAnswer or ((LLeadExprFlags and CLgfMoving) <> 0) or
              (LUseThemePitch and (FSharedRoot >= 0) and
               (LStepInPhrase in LPhraseCell.ThemeLine.Turns.Steps));
            { Transpose the whole moving line with the WFC phrase. Anchoring
              each passing note to its own chord loses the measured motion. }
            if LMovingLead and (FSharedRoot >= 0) then
              LBaseAnchorRoot := FSharedRoot + 12;
            LPitch := LBaseAnchorRoot + LLearnedMotif.RelSemitone[LStepInPhrase];
            { Apply native WFC Pass 4 solo register arc (reg_low / reg_mid / reg_climb / reg_climax / reg_settle) }
            LThemeRegister := LPhraseCell.RegisterShift;
            if LUseThemePitch and (LPhraseCell.ThemeLine.BassAnchors <> []) then
              LThemeRegister := LPhraseCell.ThemeLine.FittedShift;
            LThemePitch := LUseThemePitch and (FSharedRoot >= 0) and (LStepInPhrase >= 8) and
              (LPhraseCell.ThemeLine.Answer.Count > 0) and (LLearnedAct = lmsAttack) and
              ApplyThemeAnswer(LPhraseCell.ThemeLine.Answer, LStepInPhrase,
                FSharedRoot + 12 + LThemeRegister, LLearnedMotif, LPitch);
            if LThemePitch then LMovingLead := True
            else if LMovingLead and LUseThemePitch then
            begin
              if FSharedRoot >= 0 then
              begin
                LThemeBase := LBaseAnchorRoot + LThemeRegister;
                if FFragmentStarted and (LPhraseCell.Reply.BreakSteps <> []) then
                  LThemeBase := ThemeBaseAfterReply(LLearnedMotif, LPhraseCell.ThemeLine,
                    LPhraseCell.Reply, LStepInPhrase, FFragmentShift, LThemeBase);
                LThemePitch := TryFitThemePitch(LLearnedMotif, LPhraseCell.ThemeLine,
                  LStepInPhrase, LThemeBase, LPitch);
              end;
              if not LThemePitch then
              begin
                LPitch := LBaseAnchorRoot + LLearnedMotif.RelSemitone[LStepInPhrase] + LThemeRegister;
                while LPitch < 40 do Inc(LPitch, 12);
                while LPitch > 82 do Dec(LPitch, 12);
              end;
            end
            else if LPhraseCell.RegisterShift <> 0 then
              LPitch := Max(52, Min(82, LPitch + LPhraseCell.RegisterShift));
            { Enable fluid multi-beat legato chains during reg_climb / reg_climax runs }
            if (LPhraseCell.RegisterArc in [praClimb, praClimax]) and
               (FLastLeadPitch >= 0) and (Abs(LPitch - FLastLeadPitch) in [1..4]) then
              LLeadExprFlags := LLeadExprFlags or CLgfLegato;
            { Promote peak notes in reg_climax to singing electric guitar scoop bends }
            if (LPhraseCell.RegisterArc = praClimax) and (LStepInPhrase in [4, 7, 8, 10]) and
               (LLearnedMotif.Action[LStepInPhrase] = lmsAttack) then
              LLeadExprFlags := LLeadExprFlags or CLgfBend;
            LVarHash := HashMix32(Cardinal(FOptions.Seed) xor
              Mul32Wrap(Cardinal(LGlobalPhraseIdx + 1), 2654435761) xor
              Mul32Wrap(Cardinal(LStepInPhrase + 1), 2246822519));
            if (not LPhraseCell.PlaysHook) and (LPhraseCell.VariationStep >= 0) and
               (LPhraseCell.Role in [prLearnedMotif, prLearnedVar]) and
               (LPhraseCell.ThemeLine.Answer.Count = 0) and
               ((LStepInPhrase >= 8) or (LStepInPhrase = LPhraseCell.VariationStep)) then
            begin
              { Apply Graph 3 deterministic contour-preserving hook composition
                and return variation: keep opening head intact, optionally shift
                second half (step >= 8), and inflect the cadence/answer note
                cleanly inside the motif span. }
              if (LStepInPhrase >= 8) and (LPhraseCell.VariationContourShift <> 0) then
                Inc(LPitch, LPhraseCell.VariationContourShift);
              if (LStepInPhrase = LPhraseCell.VariationStep) and
                 (LPhraseCell.VariationEndingDelta <> 0) then
                Inc(LPitch, LPhraseCell.VariationEndingDelta);
            end
            else if (LPhraseCell.Role = prLearnedVar) and (LStepInPhrase >= 8) and
               (LPhraseCell.ThemeLine.Answer.Count = 0) then
            begin
              if LBarPlan.Arc in [pakLift, pakPeak] then
              begin
                if ((LVarHash shr 16) and 1) = 0 then Inc(LPitch, 2)
                else Inc(LPitch, 3);
              end
              else if LStepInPhrase >= 12 then
                LPitch := LBaseAnchorRoot
              else if ((LVarHash shr 16) and 3) = 1 then
                Dec(LPitch, 2);
            end;
            { Fit a measured pickup and its shared riff before any octave
              adjustment against the previous note. Explicit lines keep
              their own transposition. }
            LSharedLine := not FOptions.DisableLearnedGroove and
              not LPhraseCell.PlaysHook and not LReply and
              (LPhraseCell.ThemeLine.Played = []) and
              TrySharedLeadPitch(LLearnedMotif, LStepInPhrase, FSharedRoot,
                LPhraseCell.RegisterShift, LSharedNote);
            if LSharedLine then
              LPitch := LSharedNote
            else if LSharedLead then
              LPitch := LSharedPitch + 24
            { A rest inserted by the density pass is not a cadence in
              the measured line. Keep its moving attack in the same key. }
            else if LMovingLead and (not LIsPhraseEndStep or LUseThemePitch) then
              LPitch := Max(40, Min(82, LPitch))
            else
              LPitch := SnapPitchToHarmony(LPitch, (LStepInPhrase in [0, 4, 8, 12]), LIsPhraseEndStep);
            if not (LSharedLine or LSharedLead or LThemePitch) and (FLastLeadPitch >= 0) then
            begin
              if (LPitch - FLastLeadPitch > 7) and (LPitch - 12 >= 52) then
                Dec(LPitch, 12)
              else if (FLastLeadPitch - LPitch > 7) and (LPitch + 12 <= 80) then
                Inc(LPitch, 12);
            end;
            if LReply then
            begin
              SetPairIntervals(FReplyLine);
              LPitch := FollowFragment(FReplyLine, LPitch);
            end
            else
            begin
              if LFollowContour or LReturnLine then SetPairIntervals(FOpening);
              if LHookAnswer then
                LPitch := LAnswerPitch
              else if LFollowContour then
                LPitch := FollowFragment(FOpening, LPitch)
              else if LReturnLine and not LSharedLead then
                LPitch := FHookLine[LStepInPhrase, 0] + FHookShift;
            end;
            LVel := Max(40, Min(122, (LLearnedMotif.Accent[LStepInPhrase] * LBarPlan.DynamicPercent) div 100));
            if LLearnedAct = lmsAttack then
            begin
              LTouches := LLearnedMotif.Touches[LStepInPhrase];
              LJoinFirst := KeepsApproach(LPitch);
            end;

            if LLearnedAct = lmsHold then
            begin
              if (LLearnedMotif.Action[LStepInPhrase] = lmsHold) and
                 (LLearnedMotif.SubCount[LStepInPhrase] <= 1) then
                LTouches[0].ToneHz := LLearnedMotif.Touches[LStepInPhrase][0].ToneHz;
              { Follow the actual end of a pair or run across a tie.
                A shared riff has a separate, coordinated pitch. }
              LKeepLeadTie := not LSharedLine and not LSharedLead;
              if LKeepLeadTie then
                SustainPlayedPart(2)
              else
              begin
                LFrame[2].Action := caHold;
                if LIsRockTrack then LVel := Min(106, LVel);
                if LSharedLine then LPitch := LSharedNote
                else LPitch := LSharedPitch + 24;
                SetLength(LFrame[2].Tones, 1);
                LFrame[2].Tones[0].Pitch := LPitch;
                LFrame[2].Tones[0].Velocity := LVel;
              end;
            end
            else if LCanSplit and (LLearnedMotif.SubCount[LStepInPhrase] = 3) and (LFrames >= 48) then
            begin
              { Universal corpus-learned 3-note triplet flurry inside this 8th-note cell }
              LLeadSubMode := 3;
              LJoinLead := (LLearnedMotif.ExprFlags[LStepInPhrase] and (CLgfLegato or CLgfJoinSecond)) <> 0;
              LJoinThird := (LLearnedMotif.ExprFlags[LStepInPhrase] and (CLgfLegato or CLgfJoinThird)) <> 0;
              LLeadSubP0 := LPitch;
              if LMovingLead or LFollowContour then LLeadSubP1 := Max(40, Min(82, LPitch + LLearnedMotif.SubDelta1[LStepInPhrase]))
              else LLeadSubP1 := SnapPitchToHarmony(Max(52, Min(82, LPitch + LLearnedMotif.SubDelta1[LStepInPhrase])), False, False);
              if LMovingLead or LFollowContour then LLeadSubP2 := Max(40, Min(82, LPitch + LLearnedMotif.SubDelta2[LStepInPhrase]))
              else LLeadSubP2 := SnapPitchToHarmony(Max(52, Min(82, LPitch + LLearnedMotif.SubDelta2[LStepInPhrase])), False, LIsPhraseEndStep);
              if LTouches[0].AccentPercent <> 0 then
              begin
                LLeadSubV0 := TouchVelocity(0);
                LLeadSubV1 := TouchVelocity(1);
                LLeadSubV2 := TouchVelocity(2);
              end
              else
              begin
                LLeadSubV0 := Max(54, Min(114, LVel));
                LLeadSubV1 := Max(46, Min(106, (LLeadSubV0 * 84) div 100));
                LLeadSubV2 := Max(52, Min(116, (LLeadSubV0 * 96) div 100));
              end;
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LLeadSubP0;
              LFrame[2].Tones[0].Velocity := LLeadSubV0;
              if Length(LExpr) >= 3 then
                LExpr[2].GatePercent := 100;
            end
            else if LCanSplit and (LLearnedMotif.SubCount[LStepInPhrase] = 2) then
            begin
              { Universal corpus-learned 2-note 16th-note melodic run / hammer-on / slide }
              LLeadSubMode := 2;
              { Only retained evidence can ask the physical player for a
                join. Register and dynamics may independently shape accents. }
              LJoinLead := (LLearnedMotif.ExprFlags[LStepInPhrase] and (CLgfLegato or CLgfJoinSecond)) <> 0;
              LDoSoloSplit16 := True;
              LSoloP0 := LPitch;
              if LMovingLead or LFollowContour then LSoloP1 := Max(40, Min(82, LPitch + LLearnedMotif.SubDelta1[LStepInPhrase]))
              else LSoloP1 := SnapPitchToHarmony(Max(52, Min(82, LPitch + LLearnedMotif.SubDelta1[LStepInPhrase])), False, LIsPhraseEndStep);
              if LTouches[0].AccentPercent <> 0 then
              begin
                LSoloVel0 := TouchVelocity(0);
                LSoloVel1 := TouchVelocity(1);
              end
              else if (LLeadExprFlags and CLgfLegato) <> 0 then
              begin
                LSoloVel0 := Max(56, Min(114, LVel));
                LSoloVel1 := Max(48, Min(104, (LSoloVel0 * 85) div 100));
              end
              else
              begin
                LSoloVel0 := Max(50, Min(104, (LVel * 88) div 100));
                LSoloVel1 := Max(58, Min(118, LVel));
              end;
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LSoloP0;
              LFrame[2].Tones[0].Velocity := LSoloVel0;
              if Length(LExpr) >= 3 then
                LExpr[2].GatePercent := 100;
            end
            else if LCanSplit and (LLearnedMotif.SubOffsetQ[LStepInPhrase] in [1..3]) then
            begin
              { Universal corpus-learned off-beat / delayed pickup entry (+1/3, +1/2, or +2/3 cell) }
              LLeadSubMode := 4;
              LLeadSubOffsetQ := LLearnedMotif.SubOffsetQ[LStepInPhrase];
              LLeadSubP0 := LPitch;
              LLeadSubV0 := Max(54, Min(120, LVel));
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LPitch;
              LFrame[2].Tones[0].Velocity := LLeadSubV0;
              if (Length(LExpr) >= 3) and ((LLeadExprFlags and CLgfStaccato) <> 0) then
                LExpr[2].GatePercent := 58;
            end
            else if LCanSplit and not LReturnLine and not LReply and (LPhraseCell.Role = prLearnedVar) and
                    ((LStepInPhrase < 8) or (LPhraseCell.ThemeLine.Answer.Count = 0)) and
                    (FOptions.LearnedMotifs.SubBeatRunRatio >= 0.08) and
                    (LStepInPhrase < 15) and (LLearnedMotif.Action[LStepInPhrase + 1] = lmsAttack) and
                    (((LVarHash shr 4) and 3) = 0) then
            begin
              { Corpus-justified melodic variation: connect a >= 3 semitone motif leap with
                a fluid 16th passing tone when the learned corpus itself exhibits sub-beat runs }
              LNextMotifPitch := LBaseAnchorRoot + LLearnedMotif.RelSemitone[LStepInPhrase + 1];
              if Abs(LNextMotifPitch - LPitch) >= 3 then
              begin
                if LNextMotifPitch > LPitch then LPassPitch := LPitch + 2
                else LPassPitch := LPitch - 2;
                LPassPitch := SnapPitchToHarmony(Max(52, Min(82, LPassPitch)), False, False);
                if LPassPitch <> LPitch then
                begin
                  LLeadSubMode := 2;
                  LDoSoloSplit16 := True;
                  LSoloP0 := LPitch;
                  LSoloP1 := LPassPitch;
                  LSoloVel0 := Max(56, Min(112, LVel));
                  LSoloVel1 := Max(48, Min(100, (LSoloVel0 * 84) div 100));
                end;
              end;
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LPitch;
              LFrame[2].Tones[0].Velocity := LVel;
            end
            else if LCanSplit and not LReturnLine and not LReply and (LPhraseCell.Role = prLearnedVar) and
                    ((LStepInPhrase < 8) or (LPhraseCell.ThemeLine.Answer.Count = 0)) and
                    (FOptions.LearnedMotifs.OffBeatEntryRatio >= 0.18) and
                    (LStepInPhrase in [0, 8]) and (((LVarHash shr 8) and 3) = 1) then
            begin
              { Corpus-justified off-beat phrase entry anticipation/lag on variation phrases }
              LLeadSubMode := 4;
              LLeadSubOffsetQ := 2;
              LLeadSubP0 := LPitch;
              LLeadSubV0 := Max(56, Min(118, LVel));
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LPitch;
              LFrame[2].Tones[0].Velocity := LLeadSubV0;
            end
            else if ((FOptions.PerformanceExpressionVersion >= 1) and ((LLeadExprFlags and CLgfBend) <> 0)) or
                    ((FOptions.PerformanceExpressionVersion <= 0) and LIsRockTrack and
                     (((LLeadExprFlags and CLgfBend) <> 0) or
                      ((LLearnedMotif.Accent[LStepInPhrase] >= 106) and (LStepInPhrase in [0, 4, 7, 10])))) then
              TriggerVocalBend(LPitch, Max(116, LVel))
            else
            begin
              if LIsRockTrack and (LLearnedMotif.Accent[LStepInPhrase] < 108) then
                LVel := Min(106, LVel);
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LPitch;
              LFrame[2].Tones[0].Velocity := LVel;
              if Length(LExpr) >= 3 then
              begin
                if (LLeadExprFlags and CLgfStaccato) <> 0 then
                  LExpr[2].GatePercent := 55
                else if (LLeadExprFlags and CLgfLegato) <> 0 then
                  LExpr[2].GatePercent := 100;
                if LIsRockTrack and (LVel <= 106) and (LExpr[2].VelocityPercent > 100) then
                  LExpr[2].VelocityPercent := 100;
              end;
            end;
            if LReply and LPhraseCell.Reply.Linked and LPhraseCell.Reply.SecondTailVaried and
               (LStepInPhrase = LPhraseCell.Reply.Link.Second + LPhraseCell.Reply.Link.Span - 1) and
               (LPhraseCell.Reply.SecondTailGatePercent > 0) and (Length(LExpr) >= 3) then
              LExpr[2].GatePercent := LPhraseCell.Reply.SecondTailGatePercent;
            if LPhraseCell.PlaysHook and (LAbsCell < 16) then
            begin
              FHookLine[LStepInPhrase, 0] := LPitch;
              if LLeadSubMode = 3 then
              begin
                FHookLine[LStepInPhrase, 1] := LLeadSubP1;
                FHookLine[LStepInPhrase, 2] := LLeadSubP2;
              end
              else if LLeadSubMode = 2 then
                FHookLine[LStepInPhrase, 1] := LSoloP1;
            end
            else if LReturnLine and not LHookAnswer and (FHookLine[LStepInPhrase, 1] > 0) then
            begin
              if (LLeadSubMode = 3) and (FHookLine[LStepInPhrase, 2] > 0) then
              begin
                LLeadSubP1 := FHookLine[LStepInPhrase, 1] + FHookShift;
                LLeadSubP2 := FHookLine[LStepInPhrase, 2] + FHookShift;
              end
              else if LLeadSubMode = 2 then
                LSoloP1 := FHookLine[LStepInPhrase, 1] + FHookShift;
            end;
          end;
        end
        else if (LFrame[2].Action <> caRest) then
          for I := 0 to High(LFrame[2].Tones) do
            LFrame[2].Tones[I].Velocity := Max(36, Min(120, (LFrame[2].Tones[I].Velocity * LBarPlan.DynamicPercent) div 100));
      end;
      prMotifA, prMotifAVar, prMotifB, prCallResponse:
      begin
        if LPhraseCell.Role = prMotifB then
          LMotifStep := FThemeB[LStepInPhrase]
        else
          LMotifStep := FThemeA[LStepInPhrase];

        { [v54-GEN-01] Beat-aligned breathing space (never chop on odd step 11!) }
        if (LPhraseCell.Density = pcdSparseSing) and (LStepInPhrase >= 12) then
          LMotifStep.Action := msaRest
        else if (LPhraseCell.Role = prCallResponse) and (LStepInPhrase >= 12) then
          LMotifStep.Action := msaRest;

        LLeadIsRest := (LMotifStep.Action = msaRest);
        if LLeadIsRest then
        begin
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
          { In high-drive 16th-arp tracks, weave soft background arp sparkles inside
            the melody's breathing gaps (steps 12..15) for true call-and-response! }
          LWeaveGapArp := LCanSplit and (LStepInPhrase >= 12) and
            (LBarPlan.ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]);
        end
        else
        begin
          LDeg := LMotifStep.Degree;
          LIsPhraseEndStep := (LStepInPhrase = 15) or (LStepInPhrase = 11) or
            ((LStepInPhrase < 15) and (
              ((LPhraseCell.Role = prMotifB) and (FThemeB[LStepInPhrase + 1].Action = msaRest)) or
              ((LPhraseCell.Role <> prMotifB) and (FThemeA[LStepInPhrase + 1].Action = msaRest))
            ));
          if (LPhraseCell.Role = prMotifAVar) and (LStepInPhrase >= 8) then
          begin
            if LBarPlan.Arc in [pakLift, pakPeak] then Inc(LDeg, 1)
            else if LStepInPhrase >= 12 then LDeg := 0; // resolving cadence
          end;
          LPitch := SnapPitchToHarmony(DegreeToPitch(LDeg, LPhraseCell.RegisterShift),
            (LStepInPhrase in [0, 4, 8, 12]), LIsPhraseEndStep);
          if LIsRockTrack then
            LVel := Max(48, Min(104, (LMotifStep.Accent * LBarPlan.DynamicPercent) div 100))
          else
            LVel := Max(48, Min(116, (LMotifStep.Accent * LBarPlan.DynamicPercent) div 100));
          if LMotifStep.Action = msaHold then
          begin
            LFrame[2].Action := caHold;
            SetLength(LFrame[2].Tones, 1);
            LFrame[2].Tones[0].Pitch := LPitch;
            LFrame[2].Tones[0].Velocity := LVel;
          end
          else
          begin
            if LIsRockTrack and (LPhraseCell.Role in [prMotifB, prCallResponse]) and (LStepInPhrase = 0) then
              TriggerVocalBend(LPitch, 118)
            else
            begin
              LFrame[2].Action := caAttack;
              SetLength(LFrame[2].Tones, 1);
              LFrame[2].Tones[0].Pitch := LPitch;
              LFrame[2].Tones[0].Velocity := LVel;
              if LIsRockTrack and (Length(LExpr) >= 3) and (LExpr[2].VelocityPercent > 100) then
                LExpr[2].VelocityPercent := 100;
            end;
          end;
        end;
      end;
    end;
    if (Length(LFrame) >= 3) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
    begin
      FLastLeadPitch := LFrame[2].Tones[0].Pitch;
      { A tie after a subdivided attack continues the final pitch. }
      if (LHookAnswer or (LPhraseCell.ThemeLine.Played <> [])) and (LStepInPhrase < 15) and
         (LLearnedMotif.Action[LStepInPhrase + 1] = lmsHold) then
        case LLeadSubMode of
          2: FLastLeadPitch := LSoloP1;
          3: FLastLeadPitch := LLeadSubP2;
        end;
    end;
  end
  else
    LDoSplit16 := LCanSplit and (LArpCount >= 2) and
                  (LBarPlan.ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]);

  { 4B. Universal Dynamic Band Relief (Solo <-> Backing Breathing Space):
        When Lead is actively phrasing or playing sub-beat runs, give it 3D headroom
        by relaxing redundant weak-offbeat Harmony re-strums into smooth holds and
        softening Harmony slightly (-12%); when Lead rests >= 2 steps, lift Harmony
        back forward so the rhythm section naturally answers the solo's breath. }
  if (Length(LFrame) >= 3) and (LFrame[2].Action = caRest) and (LLeadSubMode = 0) then
    Inc(FLeadRestStreak)
  else
    FLeadRestStreak := 0;

  if LHasPhrase and (Length(LFrame) >= 3) and (Length(LExpr) >= 2) and
     (LPhraseCell.Role in [prLearnedMotif, prLearnedVar, prSoloFlurry, prBluesVocal, prCallResponse]) then
  begin
    if (LFrame[2].Action <> caRest) or (LLeadSubMode > 0) then
    begin
      if LExpr[1].VelocityPercent <= 0 then LExpr[1].VelocityPercent := 100;
      if LPhraseCell.IsHookReturn then
        LExpr[1].VelocityPercent := Max(68, (LExpr[1].VelocityPercent * 82) div 100)
      else
        LExpr[1].VelocityPercent := Max(72, (LExpr[1].VelocityPercent * 88) div 100);
      if (LChordStep = 0) and ((LStepInBar and 1) = 1) and (not LChordChangedMidBar) and
         (LFrame[1].Action = caAttack) and (Length(FLastChordPitches) > 0) and
         (LBarPlan.GuitarStyle <> pgsPalmChug) and (LBarPlan.Voicing <> pvrOffbeatStab) then
        LFrame[1].Action := caHold;
    end
    else if (FLeadRestStreak >= 2) and (LFrame[1].Action <> caRest) then
    begin
      if LExpr[1].VelocityPercent <= 0 then LExpr[1].VelocityPercent := 100;
      LExpr[1].VelocityPercent := Min(112, (LExpr[1].VelocityPercent * 107) div 100);
      if (FOptions.PerformanceExpressionVersion >= 1) and FProductionPlan.Enabled and
         (LBarPlan.Section in [pskBreak, pskContrastB]) and
         (LFrame[0].Action <> caRest) then
      begin
        if LExpr[0].VelocityPercent <= 0 then LExpr[0].VelocityPercent := 100;
        LExpr[0].VelocityPercent := Min(110, (LExpr[0].VelocityPercent * 105) div 100);
      end;
    end;
  end;

  if LPhraseCell.PlaysHook and (LStepInPhrase < FOpening.KitEligible) and (Length(LExpr) >= 2) and
     (FOpening.HarmonyVelocityPercent > 0) and (FOpening.HarmonyVelocityPercent < 100) then
  begin
    if LExpr[1].VelocityPercent <= 0 then LExpr[1].VelocityPercent := 100;
    LExpr[1].VelocityPercent := Max(1, (LExpr[1].VelocityPercent *
      FOpening.HarmonyVelocityPercent) div 100);
  end;

  { 4C. Musical Ending Cadence on Solved Outro Final Bar:
        On steps 2..7 of the final bar of a solved pskOutro (>= 8 bars), hold the
        resolved downbeat chord/bass/lead smoothly into TailFrames and clear late
        percussion bursts so complete songs resolve instead of cutting mid-phrase. }
  if IsProductionEndingBar(FProductionPlan, LBarIdx) and (LStepInBar >= 2) then
  begin
    LDoSplit16 := False;
    LWeaveGapArp := False;
    LDoSoloSplit16 := False;
    LLeadSubMode := 0;
    LAllowDrums := False;
    for K := 0 to Min(2, High(LFrame)) do
      if LFrame[K].Action <> caRest then
        SustainPlayedPart(K);
    for K := 3 to High(LFrame) do
    begin
      LFrame[K].Action := caRest;
      LFrame[K].Tones := nil;
    end;
  end;

  { A production pin can select a kit, feel, voice or texture without
    requiring a note. The chosen break follows the hook on returns only
    while the lead speaks. Production owns performed attacks and their
    gates. SanitizePerformedFrame also enforces it on subdivisions and
    turns a following orphan hold into a fresh attack. }
  FBackingBreak := (FEntryBar >= FEntryPlan.FirstBar[erLead]) and
    (LReply or (LPhraseCell.PlaysHook and (LStepInPhrase in FOpening.BreakSteps))) and
    (Length(LFrame) >= 3) and (LFrame[2].Action <> caRest);

  if (FEntryPlan.OpeningLevel > 0) and
     (FEntryBar < Max(FEntryPlan.FirstBar[erBass], FEntryPlan.FirstBar[erKit])) then
    for K := 0 to Min(2, High(LExpr)) do
    begin
      if LExpr[K].VelocityPercent <= 0 then LExpr[K].VelocityPercent := 100;
      LExpr[K].VelocityPercent := Max(1, (LExpr[K].VelocityPercent *
        FEntryPlan.OpeningLevel + 50) div 100);
    end;

  FReplyKitPercent := 0;
  if FBackingBreak and LReply and LPhraseCell.Reply.KitChoice then
    with LPhraseCell.Reply.Link do
      if ((LStepInPhrase >= First) and (LStepInPhrase < First + Span)) or
         ((LStepInPhrase >= Second) and (LStepInPhrase < Second + Span)) then
        FReplyKitPercent := LPhraseCell.Reply.KitVelocityPercent;

  { Conditional pre-answer rest from Phrase <-> Backing relationship directive:
    applies strictly when the linked answer actually plays (zero side effect if unlinked). }
  if LHasPhrase and LPhraseCell.Reply.Linked and
     FindNegotiatedReplyForPhrase(FReplyNegotiation, LPhraseIdx, LNegDec) and
     LNegDec.RestBeforeAnswerActive and
     (LStepInPhrase >= LPhraseCell.Reply.Link.Second - LNegDec.RestBeforeAnswerSteps) and
     (LStepInPhrase < LPhraseCell.Reply.Link.Second) then
  begin
    LRestPart := -1;
    if LNegDec.RestBeforeAnswerRole = 'bass' then LRestPart := 0
    else if LNegDec.RestBeforeAnswerRole = 'harmony' then LRestPart := 1
    else if LNegDec.RestBeforeAnswerRole = 'lead' then LRestPart := 2
    else if LNegDec.RestBeforeAnswerRole = 'kick' then LRestPart := LDrumBase + 0
    else if LNegDec.RestBeforeAnswerRole = 'snare' then LRestPart := LDrumBase + 1
    else if LNegDec.RestBeforeAnswerRole = 'hat' then LRestPart := LDrumBase + 2;
    if (LRestPart >= 0) and (LRestPart <= High(LFrame)) then
    begin
      LFrame[LRestPart].Action := caRest;
      LFrame[LRestPart].Tones := nil;
    end;
  end;

  { 5. Universal Multi-Instrument Micro-Timing Pocket (Kick / Snare / Hat / Swing / Guitar Strum) }
  SetLength(LMicro, Length(LFrame));
  for K := 0 to High(LMicro) do
  begin
    LMicro[K].DelayFrames := 0;
    LMicro[K].StrumStepFrames := 0;
  end;
  { The main kit events are complete. A melodic split must not add
    drum subdivisions to a quiet, evidence-only bar. }
  if LBarPlan.MeasuredKitOnly then LAllowDrums := False;
  { Subdivision can move a solved strike in time. Only an unlearned
    groove needs the extra authored hits. Measured sixteenths have
    their own evidence below. }
  LAllowKitFallback := LAllowDrums and not LHasLearnedGroove;
  LDoDrumSplit16 := LCanSplit and LAllowDrums and
    (FHasLearnedKick or FHasLearnedSnare or FHasLearnedHat) and
    ((FDrumBarSubVel[0, LStepInBar] > 0) or
     (FDrumBarSubVel[1, LStepInBar] > 0) or
     (FDrumBarSubVel[2, LStepInBar] > 0));
  if LDoSplit16 or LWeaveGapArp or LDoSoloSplit16 or LDoDrumSplit16 or (LLeadSubMode > 0) then
    LMaxMicroFrames := Max(0, Integer((LFrames div 2) div 3))
  else
    LMaxMicroFrames := Max(0, Integer(LFrames div 3));

  { Universal measured physical swing micro-timing (derived directly from
    TAcousticProfile.SwingRatio01; falls back to priors only when unmeasured). }
  LStepMs := (TempoMicrosecondsAtCell(LAbsCell) / 1000.0) * 0.5;
  if FOptions.AcousticProfile.Valid then
  begin
    LSwing01 := Max(0.0, Min(1.0, FOptions.AcousticProfile.SwingRatio01));
    LLay01 := Max(0.0, Min(1.0, FOptions.AcousticProfile.SnareLayback01));
  end
  else
  begin
    LSwing01 := 0.0;
    LLay01 := 0.25;
  end;
  if FOptions.AcousticProfile.Valid and (LSwing01 >= 0.05) then
    LSwingMs := Min(22.0, LStepMs * 0.30 * LSwing01)
  else if LIsBluesPocket then
    LSwingMs := 15.0
  else if LIsStrumTrack or
          ((FOptions.AcousticProfile.Valid) and
           (FOptions.AcousticProfile.TimbreFamily = atfCleanPlucked) and
           (FOptions.AcousticProfile.SubBeatDrive01 < 0.30)) then
    LSwingMs := 11.0
  else if LIsRockTrack and
          ((not FOptions.AcousticProfile.Valid) or (FOptions.AcousticProfile.SubBeatDrive01 < 0.25)) then
    LSwingMs := 10.0
  else if LIsRockTrack and (FOptions.AcousticProfile.SubBeatDrive01 < 0.35) then
    LSwingMs := 6.0
  else
    LSwingMs := 0.0;

  LOddStepIsPrimarySnare := ((LStepInBar and 1) = 1) and LHasLearnedGroove and
    (FOptions.LearnedProduction.DrumStepProb[1, LStepInBar] >= Max(0.45, FMaxDrumStepProb[1] * 0.85));
  LSwingFrames := 0;
  LSubSwingFrames := 0;
  if LSwingMs > 0.0 then
  begin
    { Suppress artificial 8th-note micro-swing whenever exact mathematical triplet or
      sextuplet cell splitting is active — never double-swing a true 1/3 / 2/3 grid! }
    if not ((LCanSplit) and (LSubMode in [rsmTriplet3, rsmTripletOffbeat, rsmSextuplet6])) then
    begin
      LSubSwingFrames := Min(LMaxMicroFrames, Round(StreamSampleRate * (LSwingMs / 1000.0)) div 2);
      if ((LStepInBar and 1) = 1) and (not LOddStepIsPrimarySnare) then
      begin
        LSwingFrames := Min(LMaxMicroFrames, Round(StreamSampleRate * (LSwingMs / 1000.0)));
        for K := 0 to High(LMicro) do
          LMicro[K].DelayFrames := LSwingFrames;
      end;
    end;
  end
  else if (LIsChamberBar or LIsArpFlowBar) and (LStepInBar = 7) and ((LBarIdx and 1) = 1) then
  begin
    { Subtle expressive classical phrase-end rubato breathing (+10ms ritardando) }
    LSwingFrames := Min(LMaxMicroFrames, Round(StreamSampleRate * 0.010));
    LSubSwingFrames := LSwingFrames div 2;
    for K := 0 to High(LMicro) do
      LMicro[K].DelayFrames := LSwingFrames;
  end;

  { Universal data-driven drummer micro-timing pocket (electronic LJit01=0 stays
    sample-tight; live drummers get proportional Kick / Snare layback / Hat hand feel) }
  for D := 0 to Min(2, High(FDrums)) do
  begin
    if (LDrumBase + D > High(LMicro)) or (LDrumBase + D > High(LFrame)) then Break;
    if (LFrame[LDrumBase + D].Action <> caAttack) or (Length(LFrame[LDrumBase + D].Tones) = 0) then Continue;
    LHash := HashMix32(Cardinal(FOptions.Seed) xor
      Mul32Wrap(Cardinal(QWord(LAbsCell) and $FFFFFFFF), 2246822519) xor
      Mul32Wrap(Cardinal(D + 17), 3266489917));
    LDelayMs := 0.0;
    case D of
      0:
      begin
        { Kick: lock Beat 1 tightly with bass ("lock the ONE"), breathe on Beats 2..4 }
        if (LStepInBar = 0) and (LJit01 < 0.30) then
          LDelayMs := 0.0
        else if LStepInBar = 0 then
          LDelayMs := ((LHash shr 16) mod 16) * 0.10 * LJit01
        else if LJit01 > 0.02 then
          LDelayMs := ((LHash shr 16) mod 33) * 0.10 * LJit01;
      end;
      1:
      begin
        LRawVel := LFrame[LDrumBase + 1].Tones[0].Velocity;
        LRawPitch := LFrame[LDrumBase + 1].Tones[0].Pitch;
        if (LRawPitch = PercussionKey(FDefinitions[1].Settings.Kind)) and
           (LRawVel >= 65) and (LStepInBar in [2, 4, 6]) then
        begin
          { Laid-back backbeat pocket continuously driven by SnareLayback01 + SwingRatio01 }
          LDelayMs := Min(16.0, 1.2 * LJit01 + 11.5 * LLay01 + 4.5 * LSwing01) +
            ((LHash shr 16) mod 36) * 0.10 * LJit01;
        end
        else
        begin
          { Ghost wire taps & tom fills stay agile and tight in the pocket }
          LDelayMs := ((LHash shr 16) mod 38) * 0.10 * LJit01;
        end;
      end;
      2:
      begin
        LRawVel := LFrame[LDrumBase + 2].Tones[0].Velocity;
        { An accent shortened by measured decay keeps its original clock. }
        if (LRawVel >= 115) or ((FDrumBarCachedIdx = LAbsCell div 8) and
           (FLastRhythmBar.ShortenedFrom[LStepInBar] = rhtCrash)) then
          LDelayMs := ((LHash shr 16) mod 16) * 0.10 * LJit01
        else
        begin
          { Alternating right/left hand hi-hat lift + organic human micro-jitter }
          LDelayMs := ((LHash shr 16) mod 36) * 0.10 * LJit01;
          if (LStepInBar and 1) = 1 then
            LDelayMs := LDelayMs + (0.8 + 3.0 * LJit01);
        end;
      end;
    end;
    if LDelayMs > 0.0 then
      LMicro[LDrumBase + D].DelayFrames := Min(LMaxMicroFrames,
        LMicro[LDrumBase + D].DelayFrames + Round(StreamSampleRate * (LDelayMs / 1000.0)));
  end;

  if (Length(LFrame) >= 2) and (LFrame[1].Action = caAttack) and
     (Length(LFrame[1].Tones) >= 2) then
  begin
    { The observation spans the chord. Divide across the actual voicing. }
    if LChordSpreadMS <> 0 then
      LStrumStepMs := LChordSpreadMS / (Length(LFrame[1].Tones) - 1);
    LMicro[1].StrumStepFrames := Round(StreamSampleRate * (LStrumStepMs / 1000.0));
  end;

  { Apply non-4/4 metric velocity contour cleanly to harmony, lead & drums }
  if LMeterNum <> 4 then
  begin
    for K := 1 to High(LFrame) do
      if (LFrame[K].Action = caAttack) and (Length(LFrame[K].Tones) > 0) then
        for I := 0 to High(LFrame[K].Tones) do
          LFrame[K].Tones[I].Velocity := Max(30, Min(126, Round(LFrame[K].Tones[I].Velocity * LMeterGain)));
  end;

  { Follow an observed release only while the same selected chord is
    sounding. Never carry a cutoff across a new bar or a generated change. }
  if (LStepInBar = 0) or (LChordStep <> 128) or LChordChangedMidBar or
     (Length(LFrame) < 2) or (LFrame[1].Action <> caHold) then
    FChordReleaseFrame := 0;
  if (LChordStep <> 0) and (LChordStep <> 255) and (Length(LFrame) > 1) and
     (LFrame[1].Action <> caRest) and not FBackingBreak then
  begin
    if FChordReleaseFrame > 0 then
    begin
      LFrame[1].Action := caRest;
      LFrame[1].Tones := nil;
    end
    else
    begin
      LReleasePercent := FOptions.LearnedProduction.DrumPatterns[
        LBarPlan.GroovePatternIndex].ChordReleases[LStepInBar];
      if LReleasePercent in [1..100] then
        FChordReleaseFrame := LFrameAt + Max(Int64(1), (LFrames * LReleasePercent + 50) div 100);
    end;
  end;

  { Universal Harmonic Consonance Guard & Driven-Amp Voicing Discipline:
    Eliminates bass/lead semitone clashes against active harmony chords and prevents
    raw close-voiced high triads from intermodulating inside high-gain fuzz/crunch amps.
    A backing break silences both reference parts, including all subdivisions.
    Snapping the exposed lead to an inaudible chord changes its contour. }
  if FOptions.HarmonicClashGuard and not FBackingBreak then
  begin
    LHarmInstId := '';
    if (not FOptions.DisableDynamicVoices) and FProductionPlan.OrchestrationEnabled and
       (LBarPlan.HarmInstId <> '') then
      LHarmInstId := LBarPlan.HarmInstId
    else if FCurrentRoleIds[1] <> '' then
      LHarmInstId := FCurrentRoleIds[1]
    else
      LHarmInstId := FPhysicalRoleDefaultIds[1];
    if FOptions.AcousticProfile.Valid then
      LGritVal := FOptions.AcousticProfile.Grit01
    else
      LGritVal := 0.0;
    ApplyUniversalHarmonicGuard(LFrame, LStepInBar, LHarmInstId, LGritVal);
    { A changed chord can end a tied note. Retuning a hold
      would turn it into an extra pick during transition validation. }
    if LKeepLeadTie and (LFrame[2].Action = caHold) then
      for K := 0 to High(LFrame[2].Tones) do
        if LFrame[2].Tones[K].Pitch <> FLastPerformedFrame[2].Tones[K].Pitch then
        begin
          LFrame[2].Action := caRest;
          LFrame[2].Tones := nil;
          Break;
        end;
    if (Length(LFrame) >= 1) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
      FLastBassPitch := LFrame[0].Tones[0].Pitch;
    if (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
    begin
      SetLength(FLastChordPitches, Length(LFrame[1].Tones));
      for I := 0 to High(LFrame[1].Tones) do
        FLastChordPitches[I] := LFrame[1].Tones[I].Pitch;
    end;
  end;

  { A proposed tie must never retune an otherwise playable passing note.
    Resolve the attack against the generated harmony first. }
  if LHasLearnedGroove and not FBackingBreak and LUseRhythmBacking and
     (FLastRhythmBar.Bass[LStepInBar] = rbtHold) and
     SelectedBassCarry(LBarPlan, FOptions.LearnedProduction, LStepInBar) then
    TrySustainBass(LFrame, FLastPerformedFrame, FOptions.HarmonicClashGuard);

  { Phase E1 (versioned & switchable): played bass pulse velocity contour +
    pre-mix register separation between bass, harmony, and lead on dense bars. }
  if FOptions.PerformanceExpressionVersion >= 1 then
  begin
    if (Length(LFrame) >= 1) and (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) then
    begin
      if FLastPlayedBassWasAttack and (LStepInBar > 0) and ((LStepInBar and 1) = 1) and
         ((LDrumBase > High(LFrame)) or (LFrame[LDrumBase].Action <> caAttack)) then
        LFrame[0].Tones[0].Velocity := Max(42, (LFrame[0].Tones[0].Velocity * 88) div 100);
      FLastPlayedBassWasAttack := True;
    end
    else
      FLastPlayedBassWasAttack := False;

    if (Length(LFrame) >= 3) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) and
       (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) and (not FBackingBreak) then
    begin
      { Keep chord voices separated above Bass (>= +7 semitones) and avoid
        crowding an active higher Lead melody within <= 2 semitones before mix FX. }
      for I := 0 to High(LFrame[1].Tones) do
      begin
        LPitch := LFrame[1].Tones[I].Pitch;
        if (LPitch < LFrame[0].Tones[0].Pitch + 7) and (LPitch + 12 <= 76) then
        begin
          K := 0;
          for J := 0 to High(LFrame[1].Tones) do
            if (J <> I) and (LFrame[1].Tones[J].Pitch = LPitch + 12) then
              K := 1;
          if K = 0 then
            LFrame[1].Tones[I].Pitch := LPitch + 12;
        end
        else if (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) and
                (LFrame[2].Tones[0].Pitch >= LFrame[0].Tones[0].Pitch + 19) and
                (Abs(LPitch - LFrame[2].Tones[0].Pitch) <= 2) and
                (LPitch - 12 >= LFrame[0].Tones[0].Pitch + 7) then
        begin
          K := 0;
          for J := 0 to High(LFrame[1].Tones) do
            if (J <> I) and (LFrame[1].Tones[J].Pitch = LPitch - 12) then
              K := 1;
          if K = 0 then
            LFrame[1].Tones[I].Pitch := LPitch - 12;
        end;
      end;
      { Preserve strictly increasing chord pitch invariant after octave inversions }
      for I := 0 to High(LFrame[1].Tones) - 1 do
        for J := I + 1 to High(LFrame[1].Tones) do
          if LFrame[1].Tones[J].Pitch < LFrame[1].Tones[I].Pitch then
          begin
            LPitch := LFrame[1].Tones[I].Pitch;
            K := LFrame[1].Tones[I].Velocity;
            LFrame[1].Tones[I].Pitch := LFrame[1].Tones[J].Pitch;
            LFrame[1].Tones[I].Velocity := LFrame[1].Tones[J].Velocity;
            LFrame[1].Tones[J].Pitch := LPitch;
            LFrame[1].Tones[J].Velocity := K;
          end;
    end;
  end;

  { Record dedicated Vocal Track step once per musical cell BEFORE any drum/lead
    sub-event splits (sextuplet/triplet/gallop/16th) so vocal phrasing stays 100%
    continuous regardless of accompaniment subdivisions! }
  if (not FPerformanceOnly) and GetHasVocalTrack then
    RecordVocalStepForCell(LAbsCell, StreamAdmittedFrames, LFrames, LFrame);

  { 6. Universal Exact-Sum Multi-Subdivision Emission Engine (3-slot queue)
       Guarantees sum(SubEventFrames) == LFrames bit-for-bit on every cell:
         - rsmSextuplet6: 3-way split (L/3, L/3, L - 2*(L/3)) = exact 6/beat
         - rsmTriplet3 / rsmTripletOffbeat: Cell A (2/3 L + 1/3 L) & Cell B
           (1/3 L hold + 2/3 L) = mathematically exact 1/3, 1/3, 1/3 beat triplets
         - rsmGallop / rsmReverseGallop: exact 0-1/2-3/4 or 0-1/4-1/2 splits
         - rsmOffbeatSkank: crisp 45% staccato chop + 55% clean caRest release
         - Standard 16th-note splits (arps, solos, drum drags/hats) }
  { A measured pair or pickup already supplies its own subdivision. }
  LDoSextuplet := LCanSplit and (LFrames >= 48) and (LSubMode = rsmSextuplet6) and
    not (LLeadSubMode in [2, 4]) and (LBarPlan.Feel <> pfkBreakdown);
  LDoGallopSplit := LCanSplit and (LBarPlan.Feel <> pfkBreakdown) and (LBarPlan.Arc <> pakDrop) and
    (((LSubMode = rsmGallop) and (not LIsEvenCell)) or
     ((LSubMode = rsmReverseGallop) and LIsEvenCell));
  LDoSkankSplit := LCanSplit and (LSubMode = rsmOffbeatSkank) and (not LIsEvenCell) and
    (Length(LFrame) >= 2) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0);

  if LDoSextuplet or (LCanSplit and (LLeadSubMode = 3) and (LFrames >= 48)) then
  begin
    LSubLen0 := LFrames div 3;
    LSubLen1 := LFrames div 3;
    { Move only the interior lead attacks. Shared kit subdivisions
      must retain the kit's clock, including the remainder frame. }
    if (LLeadSubMode = 3) and not LDoSextuplet and ValidLeadEntries(LTouches, 3) then
    begin
      if LTouches[1].EntryPermille <> 0 then
        LSubLen0 := (LFrames * LTouches[1].EntryPermille + 500) div 1000;
      if LTouches[2].EntryPermille <> 0 then
        LSubLen1 := (LFrames * LTouches[2].EntryPermille + 500) div 1000 - LSubLen0
      else
        LSubLen1 := 2 * (LFrames div 3) - LSubLen0;
    end;
    LSubLen2 := LFrames - LSubLen0 - LSubLen1;

    LSubFrame := CopyChordFrame(LFrame);
    LSubFrame2 := CopyChordFrame(LFrame);
    for I := 0 to Min(LDrumBase - 1, High(LSubFrame)) do
    begin
      if LSubFrame[I].Action = caAttack then LSubFrame[I].Action := caHold;
      if LSubFrame2[I].Action = caAttack then LSubFrame2[I].Action := caHold;
    end;
    for I := LDrumBase to High(LSubFrame) do
    begin
      LSubFrame[I].Action := caRest;  LSubFrame[I].Tones := nil;
      LSubFrame2[I].Action := caRest; LSubFrame2[I].Tones := nil;
    end;
    { Crisp 6-per-beat hat ticks when sextuplet drum mode is active }
    if LDoSextuplet and LAllowKitFallback and (Length(FDrums) >= 3) and (LDrumBase + 2 <= High(LSubFrame)) and
       (LFrame[LDrumBase + 2].Action = caAttack) and (Length(LFrame[LDrumBase + 2].Tones) > 0) then
    begin
      LSubVel := Max(34, (LFrame[LDrumBase + 2].Tones[0].Velocity * 74) div 100);
      LSubPitch := PercussionKey(FDefinitions[2].Settings.Kind);
      LSubFrame[LDrumBase + 2].Action := caAttack;
      SetLength(LSubFrame[LDrumBase + 2].Tones, 1);
      LSubFrame[LDrumBase + 2].Tones[0].Pitch := LSubPitch;
      LSubFrame[LDrumBase + 2].Tones[0].Velocity := LSubVel;
      LSubFrame2[LDrumBase + 2].Action := caAttack;
      SetLength(LSubFrame2[LDrumBase + 2].Tones, 1);
      LSubFrame2[LDrumBase + 2].Tones[0].Pitch := LSubPitch;
      LSubFrame2[LDrumBase + 2].Tones[0].Velocity := Max(38, (LSubVel * 112) div 100);
      Inc(LHits, 2);
    end;
    if (LLeadSubMode = 3) and (Length(LFrame) >= 3) then
    begin
      LFrame[2].Action := caAttack;
      SetLength(LFrame[2].Tones, 1);
      LFrame[2].Tones[0].Pitch := LLeadSubP0;
      LFrame[2].Tones[0].Velocity := LLeadSubV0;
      LSubFrame[2].Action := caAttack;
      SetLength(LSubFrame[2].Tones, 1);
      LSubFrame[2].Tones[0].Pitch := LLeadSubP1;
      LSubFrame[2].Tones[0].Velocity := LLeadSubV1;
      LSubFrame2[2].Action := caAttack;
      SetLength(LSubFrame2[2].Tones, 1);
      LSubFrame2[2].Tones[0].Pitch := LLeadSubP2;
      LSubFrame2[2].Tones[0].Velocity := LLeadSubV2;
      Inc(FSubCellLeadEvents);
    end
    else if not LKeepLeadPlan and (Length(LFrame) >= 3) and (LScaleCount >= 3) and
       (LFrame[2].Action = caAttack) and (Length(LFrame[2].Tones) > 0) then
    begin
      LVel := LFrame[2].Tones[0].Velocity;
      LSubFrame[2].Action := caAttack;
      SetLength(LSubFrame[2].Tones, 1);
      LSubFrame[2].Tones[0].Pitch := LScalePitches[(LStepInBar * 3 + 1) mod LScaleCount];
      LSubFrame[2].Tones[0].Velocity := Max(40, (LVel * 86) div 100);
      LSubFrame2[2].Action := caAttack;
      SetLength(LSubFrame2[2].Tones, 1);
      LSubFrame2[2].Tones[0].Pitch := LScalePitches[(LStepInBar * 3 + 2) mod LScaleCount];
      LSubFrame2[2].Tones[0].Velocity := Max(42, (LVel * 92) div 100);
    end;

    SanitizePerformedFrame(LFrame);
    ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
    AdmitSlice(LFrame, LSubLen0, LExpr, nil, LMicro, LTouches[0], LJoinFirst);
    LSubMicro := nil; LSubMicro2 := nil;
    PushPendingSub(LSubFrame, LSubLen1, LExpr, LSubMicro);
    LJoinLead := LJoinThird;
    PushPendingSub(LSubFrame2, LSubLen2, LExpr, LSubMicro2);
    Inc(FPercussionHits, LHits);
    Exit;
  end
  else if LCanSplit and LIsTripletMode and (LFrames >= 24) and (LBarPlan.Feel <> pfkBreakdown) then
  begin
    { Exact mathematical beat triplets via coupled Cell A + Cell B splitting:
        Cell A (even): Sub0 = 2/3 L (Triplet 0: 0..1/3 beat), Sub1 = 1/3 L (Triplet 1 start: 1/3..1/2 beat)
        Cell B (odd):  Sub0 = 1/3 L (Triplet 1 hold: 1/2..2/3 beat), Sub1 = 2/3 L (Triplet 2: 2/3..1 beat) }
    if LIsEvenCell then
    begin
      LSubLen0 := (LFrames * 2) div 3;
      LSubLen1 := LFrames - LSubLen0;

      LSubFrame := CopyChordFrame(LFrame);
      for I := 0 to Min(LDrumBase - 1, High(LSubFrame)) do
        if LSubFrame[I].Action = caAttack then
          LSubFrame[I].Action := caHold;
      for I := LDrumBase to High(LSubFrame) do
      begin
        LSubFrame[I].Action := caRest;
        LSubFrame[I].Tones := nil;
      end;

      if LSubMode = rsmTripletOffbeat then
      begin
        if (LStepInBar in [0, 4]) and (LBarPlan.Arc <> pakDrop) then
        begin
          { A lighter middle strike on the second triplet. }
          if LUseBassTemplate and (Length(LFrame) >= 1) and (LFrame[0].Action <> caRest) and
             (Length(LFrame[0].Tones) > 0) then
          begin
            LSubFrame[0].Action := caAttack;
            LSubFrame[0].Tones[0].Velocity := Max(42, (LFrame[0].Tones[0].Velocity * 76) div 100);
          end;
          if LUseChordTemplate and (Length(LFrame) >= 2) and (LFrame[1].Action <> caRest) and
             (Length(LFrame[1].Tones) > 0) then
          begin
            LSubFrame[1].Action := caAttack;
            for I := 0 to High(LSubFrame[1].Tones) do
              LSubFrame[1].Tones[I].Velocity := Max(44, (LFrame[1].Tones[I].Velocity * 72) div 100);
          end;
          if LAllowKitFallback and (Length(FDrums) >= 3) and (LDrumBase + 2 <= High(LSubFrame)) and
             (LBarPlan.Arc in [pakPulse, pakLift, pakPeak]) then
          begin
            LSubFrame[LDrumBase + 2].Action := caAttack;
            SetLength(LSubFrame[LDrumBase + 2].Tones, 1);
            LSubFrame[LDrumBase + 2].Tones[0].Pitch := PercussionKey(FDefinitions[2].Settings.Kind);
            LSubFrame[LDrumBase + 2].Tones[0].Velocity := Max(34, Min(78, Round(54 * LDrumScale)));
            Inc(LHits);
          end;
        end
        else if (LStepInBar in [2, 6]) and ((LRest01 >= 0.30) or (LBarPlan.GuitarStyle = pgsTripletRiff)) then
        begin
          { Genuine stop-time breathing gap after Beat 2 / Beat 4 snare crack }
          if LUseChordTemplate and (Length(LSubFrame) >= 2) then
          begin
            LSubFrame[1].Action := caRest;
            LSubFrame[1].Tones := nil;
          end;
          if LUseBassTemplate and (Length(LSubFrame) >= 1) and (LRest01 >= 0.36) then
          begin
            LSubFrame[0].Action := caRest;
            LSubFrame[0].Tones := nil;
          end;
        end;
      end
      else
      begin
        { Flowing 12/8 triplet (rsmTriplet3): soft 1/3 hat/ride pulse on lift/peak + triplet lead fill }
        if LAllowKitFallback and (Length(FDrums) >= 3) and (LDrumBase + 2 <= High(LSubFrame)) and
           (LBarPlan.Arc in [pakLift, pakPeak]) and (LFrame[LDrumBase + 2].Action = caAttack) then
        begin
          LSubFrame[LDrumBase + 2].Action := caAttack;
          SetLength(LSubFrame[LDrumBase + 2].Tones, 1);
          LSubFrame[LDrumBase + 2].Tones[0].Pitch := PercussionKey(FDefinitions[2].Settings.Kind);
          LSubFrame[LDrumBase + 2].Tones[0].Velocity := Max(32, Min(74, Round(50 * LDrumScale)));
          Inc(LHits);
        end;
      end;

      if LLeadSubMode in [2, 4] then
        SplitLeadFigure
      else if not LKeepLeadPlan and (Length(LFrame) >= 3) and
         (LScaleCount >= 3) and (LBarPlan.Arc in [pakLift, pakPeak]) and
         (LFrame[2].Action = caAttack) and (Length(LFrame[2].Tones) > 0) and
         (((LBarIdx + LStepInBar) mod 3) = 0) then
      begin
        LSubFrame[2].Action := caAttack;
        SetLength(LSubFrame[2].Tones, 1);
        LSubFrame[2].Tones[0].Pitch := LScalePitches[(LStepInBar + 1) mod LScaleCount];
        LSubFrame[2].Tones[0].Velocity := Max(42, (LFrame[2].Tones[0].Velocity * 82) div 100);
      end;

      SanitizePerformedFrame(LFrame);
      ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
      AdmitSlice(LFrame, LSubLen0, LExpr, nil, LMicro, LTouches[0], LJoinFirst);
      LSubMicro := nil;
      PushPendingSub(LSubFrame, LSubLen1, LExpr, LSubMicro);
      Inc(FPercussionHits, LHits);
      Exit;
    end
    else
    begin
      { Cell B (odd step 1, 3, 5, 7): Sub0 = 1/3 L holds Triplet 1 cleanly across 1/2 beat;
        Sub1 = 2/3 L fires Triplet 2 right on the exact 2/3 beat pocket! }
      LSubLen0 := LFrames div 3;
      LSubLen1 := LFrames - LSubLen0;

      { Shift any planned odd-step attacks (Bass, Harmony, Lead, Drums) onto exact 2/3 slot }
      LSubFrame := CopyChordFrame(LFrame);
      for I := 0 to Min(LDrumBase - 1, High(LFrame)) do
        if LFrame[I].Action = caAttack then
        begin
          SustainPlayedPart(I);
          if (I = 2) and (LLeadSubMode = 0) then DelayLeadTouch;
        end;
      for I := LDrumBase to High(LFrame) do
      begin
        LFrame[I].Action := caRest;
        LFrame[I].Tones := nil;
      end;

      if LSubMode = rsmTripletOffbeat then
      begin
        if (LStepInBar in [3, 7]) and ((LRest01 >= 0.30) or (LBarPlan.GuitarStyle = pgsTripletRiff)) then
        begin
          { Maintain clean stop-time silence across 1/2..2/3 before firing the 2/3 pickup! }
          if LUseChordTemplate and (Length(LFrame) >= 2) then
          begin
            LFrame[1].Action := caRest;
            LFrame[1].Tones := nil;
          end;
          if LUseBassTemplate and (Length(LFrame) >= 1) and (LRest01 >= 0.36) then
          begin
            LFrame[0].Action := caRest;
            LFrame[0].Tones := nil;
          end;
        end;

        if LBarPlan.Arc <> pakDrop then
        begin
          { Accented 2/3 triplet push ("...duh-DUH!" on steps 1,5 and syncopated pickup on 3,7) }
          if LUseBassTemplate and (Length(LSubFrame) >= 1) and (FLastBassPitch >= 0) and
             ((LStepInBar in [1, 5]) or ((LStepInBar in [3, 7]) and (LBarPlan.Arc in [pakPulse, pakLift, pakPeak]))) then
          begin
            LSubFrame[0].Action := caAttack;
            SetLength(LSubFrame[0].Tones, 1);
            if (LStepInBar = 7) and ((LBarIdx and 1) = 1) then
              LSubFrame[0].Tones[0].Pitch := Max(28, FLastBassPitch - 2)
            else
              LSubFrame[0].Tones[0].Pitch := FLastBassPitch;
            LSubFrame[0].Tones[0].Velocity := Max(56, Min(114,
              Round(IfThen(LStepInBar in [1, 5], 96, 86) * (LBarPlan.DynamicPercent / 100.0) * LMeterGain)));
          end;
          if LUseChordTemplate and (Length(LSubFrame) >= 2) and (FBarAnchorRoot > 0) and
             ((LStepInBar in [1, 5]) or ((LStepInBar = 7) and ((LBarIdx and 1) = 1))) then
          begin
            LSubFrame[1].Action := caAttack;
            if Length(LSubFrame[1].Tones) = 0 then
            begin
              SetLength(LSubFrame[1].Tones, 3);
              LRiffRoot := IfThen((LStepInBar = 7) and ((LBarIdx and 1) = 1), Max(38, FBarAnchorRoot - 2), FBarAnchorRoot);
              LSubFrame[1].Tones[0].Pitch := LRiffRoot;
              LSubFrame[1].Tones[1].Pitch := LRiffRoot + 7;
              LSubFrame[1].Tones[2].Pitch := LRiffRoot + 12;
            end;
            LVel := Max(62, Min(114, Round(IfThen(LStepInBar in [1, 5], 100, 90) * (LBarPlan.DynamicPercent / 100.0) * LMeterGain)));
            for I := 0 to High(LSubFrame[1].Tones) do
              LSubFrame[1].Tones[I].Velocity := Max(52, LVel - I * 4);
          end;
        end;
      end;

      if LLeadSubMode in [2, 4] then SplitLeadFigure;
      if LAllowKitFallback and (Length(FDrums) >= 3) and (LDrumBase + 2 <= High(LSubFrame)) and
         (LSubFrame[LDrumBase + 2].Action <> caAttack) and (LBarPlan.DrumDensityPercent >= 50) then
      begin
        LSubFrame[LDrumBase + 2].Action := caAttack;
        SetLength(LSubFrame[LDrumBase + 2].Tones, 1);
        LSubFrame[LDrumBase + 2].Tones[0].Pitch := PercussionKey(FDefinitions[2].Settings.Kind);
        LSubFrame[LDrumBase + 2].Tones[0].Velocity := Max(42, Min(98, Round(68 * LDrumScale * LMeterGain)));
        Inc(LHits);
      end;
      { Syncopated 2/3 kick pickup on turnaround / off-beat triplet rock bars }
      if (LSubMode = rsmTripletOffbeat) and LAllowKitFallback and (Length(FDrums) >= 1) and
         (LStepInBar in [3, 7]) and (LBarPlan.Arc in [pakPulse, pakLift, pakPeak]) and
         (LSubFrame[LDrumBase].Action <> caAttack) then
      begin
        LSubFrame[LDrumBase].Action := caAttack;
        SetLength(LSubFrame[LDrumBase].Tones, 1);
        LSubFrame[LDrumBase].Tones[0].Pitch := PercussionKey(FDefinitions[0].Settings.Kind);
        LSubFrame[LDrumBase].Tones[0].Velocity := Max(52, Min(108, Round(82 * LDrumScale * LMeterGain)));
        Inc(LHits);
      end;

      SanitizePerformedFrame(LFrame);
      ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
      AdmitSlice(LFrame, LSubLen0, LExpr, nil, nil, LTouches[0], LJoinFirst);
      PushPendingSub(LSubFrame, LSubLen1, LExpr, LMicro);
      Inc(FPercussionHits, LHits);
      Exit;
    end;
  end
  else if LDoGallopSplit then
  begin
    { Exact-sum gallop (0, 1/2, 3/4) or reverse gallop (0, 1/4, 1/2) }
    LHalf0 := LFrames div 2;
    LHalf1 := LFrames - LHalf0;
    LSubFrame := CopyChordFrame(LFrame);
    for I := LDrumBase to High(LSubFrame) do
    begin
      LSubFrame[I].Action := caRest;
      LSubFrame[I].Tones := nil;
    end;
    { A copied attack becomes a tie unless the part needs a second strike. }
    if LUseBassTemplate and (Length(LSubFrame) >= 1) and (LFrame[0].Action <> caRest) and
       (Length(LFrame[0].Tones) > 0) then
    begin
      LSubFrame[0].Action := caAttack;
      LSubFrame[0].Tones[0].Velocity := Max(48, Min(114, (LFrame[0].Tones[0].Velocity * 94) div 100));
    end
    else if (Length(LSubFrame) >= 1) and (LSubFrame[0].Action = caAttack) then
      LSubFrame[0].Action := caHold;
    if LUseChordTemplate and (Length(LSubFrame) >= 2) and (LFrame[1].Action <> caRest) and
       (Length(LFrame[1].Tones) > 0) then
    begin
      LSubFrame[1].Action := caAttack;
      for I := 0 to High(LSubFrame[1].Tones) do
        LSubFrame[1].Tones[I].Velocity := Max(52, Min(112, (LFrame[1].Tones[I].Velocity * 92) div 100));
    end
    else if (Length(LSubFrame) >= 2) and (LSubFrame[1].Action = caAttack) then
      LSubFrame[1].Action := caHold;
    if LAllowKitFallback and (Length(FDrums) >= 1) and (LDrumBase <= High(LSubFrame)) and
       (LBarPlan.DrumDensityPercent >= 50) then
    begin
      LSubFrame[LDrumBase].Action := caAttack;
      SetLength(LSubFrame[LDrumBase].Tones, 1);
      LSubFrame[LDrumBase].Tones[0].Pitch := PercussionKey(FDefinitions[0].Settings.Kind);
      LSubFrame[LDrumBase].Tones[0].Velocity := Max(52, Min(106, Round(78 * LDrumScale)));
      Inc(LHits);
      if (Length(FDrums) >= 3) and (LDrumBase + 2 <= High(LSubFrame)) then
      begin
        LSubFrame[LDrumBase + 2].Action := caAttack;
        SetLength(LSubFrame[LDrumBase + 2].Tones, 1);
        LSubFrame[LDrumBase + 2].Tones[0].Pitch := PercussionKey(FDefinitions[2].Settings.Kind);
        LSubFrame[LDrumBase + 2].Tones[0].Velocity := Max(44, Min(96, Round(66 * LDrumScale)));
        Inc(LHits);
      end;
    end;
    if (Length(LSubFrame) >= 3) and (LSubFrame[2].Action = caAttack) then
      LSubFrame[2].Action := caHold;

    if LLeadSubMode in [2, 4] then SplitLeadFigure;
    SanitizePerformedFrame(LFrame);
    ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
    AdmitSlice(LFrame, LHalf0, LExpr, nil, LMicro, LTouches[0], LJoinFirst);
    LSubMicro := nil;
    PushPendingSub(LSubFrame, LHalf1, LExpr, LSubMicro);
    Inc(FPercussionHits, LHits);
    Exit;
  end
  else if LDoSkankSplit then
  begin
    { Crisp off-beat skank / funk chop: 45% sharp stab + 55% clean caRest release }
    LHalf0 := Max(1, (LFrames * 45) div 100);
    LHalf1 := LFrames - LHalf0;
    LSubFrame := CopyChordFrame(LFrame);
    for I := 0 to Min(LDrumBase - 1, High(LSubFrame)) do
      if LSubFrame[I].Action = caAttack then
        LSubFrame[I].Action := caHold;
    LSubFrame[1].Action := caRest;
    LSubFrame[1].Tones := nil;
    for I := LDrumBase to High(LSubFrame) do
    begin
      LSubFrame[I].Action := caRest;
      LSubFrame[I].Tones := nil;
    end;

    if LLeadSubMode in [2, 4] then SplitLeadFigure;
    SanitizePerformedFrame(LFrame);
    ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
    AdmitSlice(LFrame, LHalf0, LExpr, nil, LMicro, LTouches[0], LJoinFirst);
    LSubMicro := nil;
    PushPendingSub(LSubFrame, LHalf1, LExpr, LSubMicro);
    Inc(FPercussionHits, LHits);
    Exit;
  end
  else if LDoSplit16 or LWeaveGapArp or LDoSoloSplit16 or LDoDrumSplit16 or (LCanSplit and (LLeadSubMode = 4)) then
  begin
    if (LLeadSubMode = 4) and (not LDoSplit16) and (not LWeaveGapArp) and (not LDoSoloSplit16) and (not LDoDrumSplit16) then
    begin
      case LLeadSubOffsetQ of
        1: LHalf0 := Max(16, LFrames div 3);
        3: LHalf0 := Max(16, (LFrames * 2) div 3);
      else
        LHalf0 := LFrames div 2;
      end;
    end
    else if (LLeadSubMode = 2) and LDoSoloSplit16 and not LDoSplit16 and
            not LWeaveGapArp and not LDoDrumSplit16 and
            (LTouches[1].EntryPermille <> 0) and ValidLeadEntries(LTouches, 2) then
    begin
      LHalf0 := (LFrames * LTouches[1].EntryPermille + 500) div 1000;
      LSubSwingFrames := 0;
    end
    else
      LHalf0 := LFrames div 2;
    LHalf1 := LFrames - LHalf0;
    if LDoSoloSplit16 or (LLeadSubMode = 4) then
    begin
      LSubFrame := CopyChordFrame(LFrame);
      if LSubFrame[0].Action = caAttack then LSubFrame[0].Action := caHold;
      if LSubFrame[1].Action = caAttack then LSubFrame[1].Action := caHold;
      SplitLeadFigure;
    end
    else if LDoSplit16 or LWeaveGapArp then
    begin
      if LBarPlan.ArpStyle = pasSixteenthUp then
      begin
        LArpIdx0 := (LStepInBar * 2) mod LArpCount;
        LArpIdx1 := (LStepInBar * 2 + 1) mod LArpCount;
      end
      else
      begin
        LArpIdx0 := CUpDownSeq[(LStepInBar * 2) and 7] mod LArpCount;
        LArpIdx1 := CUpDownSeq[(LStepInBar * 2 + 1) and 7] mod LArpCount;
      end;

      LVel := LBarPlan.ArpVelocity - IfThen(LWeaveGapArp, 16, 0);
      if LWeaveGapArp or (LFrame[2].Action <> caAttack) then
      begin
        LFrame[2].Action := caAttack;
        SetLength(LFrame[2].Tones, 1);
        LFrame[2].Tones[0].Pitch := LArpPitches[LArpIdx0];
        LFrame[2].Tones[0].Velocity := Max(34, Min(108, LVel + IfThen((LStepInBar and 1) = 0, 5, 0)));
      end;

      LSubFrame := CopyChordFrame(LFrame);
      if LSubFrame[0].Action = caAttack then LSubFrame[0].Action := caHold;
      if LSubFrame[1].Action = caAttack then LSubFrame[1].Action := caHold;
      LSubFrame[2].Action := caAttack;
      SetLength(LSubFrame[2].Tones, 1);
      LSubFrame[2].Tones[0].Pitch := LArpPitches[LArpIdx1];
      LSubFrame[2].Tones[0].Velocity := Max(32, Min(104, LVel - 7));
    end
    else
    begin
      { Pure drum 16th-note split (ghost drags, 16th closed-hat ticks, tom turnaround fills):
        keep all pitched voices sustaining cleanly across the 16th-note boundary! }
      LSubFrame := CopyChordFrame(LFrame);
      for I := 0 to Min(LDrumBase - 1, High(LSubFrame)) do
        if LSubFrame[I].Action = caAttack then
          LSubFrame[I].Action := caHold;
    end;

    for I := LDrumBase to High(LSubFrame) do
    begin
      LSubFrame[I].Action := caRest;
      LSubFrame[I].Tones := nil;
    end;
    if LDoDrumSplit16 then
    begin
      for D := 0 to Min(2, High(FDrums)) do
      begin
        LSubVel := FDrumBarSubVel[D, LStepInBar];
        if (LSubVel > 0) and (LDrumBase + D <= High(LSubFrame)) then
        begin
          LSubPitch := FDrumBarSubPitch[D, LStepInBar];
          if LSubPitch <= 0 then
            LSubPitch := PercussionKey(FDefinitions[D].Settings.Kind);
          LSubFrame[LDrumBase + D].Action := caAttack;
          SetLength(LSubFrame[LDrumBase + D].Tones, 1);
          LSubFrame[LDrumBase + D].Tones[0].Pitch := LSubPitch;
          LSubFrame[LDrumBase + D].Tones[0].Velocity := Max(28, Min(127, LSubVel));
          Inc(LHits);
        end;
      end;
    end;

    SanitizePerformedFrame(LFrame);
    ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
    AdmitSlice(LFrame, LHalf0, LExpr, nil, LMicro, LTouches[0], LJoinFirst);
    if (LSubSwingFrames > 0) or (LDoDrumSplit16 and (LJit01 > 0.02)) then
    begin
      SetLength(LSubMicro, Length(LSubFrame));
      for K := 0 to High(LSubMicro) do
      begin
        LSubMicro[K].DelayFrames := LSubSwingFrames;
        LSubMicro[K].StrumStepFrames := 0;
      end;
      if LDoDrumSplit16 and (LJit01 > 0.02) then
        for D := 0 to Min(2, High(FDrums)) do
          if (LDrumBase + D <= High(LSubMicro)) and (FDrumBarSubVel[D, LStepInBar] > 0) then
          begin
            LHash := HashMix32(Cardinal(FOptions.Seed) xor
              Mul32Wrap(Cardinal(QWord(LAbsCell) and $FFFFFFFF), 3266489917) xor
              Mul32Wrap(Cardinal(D + 53), 2246822519));
            LDelayMs := ((LHash shr 16) mod 28) * 0.10 * LJit01;
            LSubMicro[LDrumBase + D].DelayFrames := Min(LMaxMicroFrames,
              LSubMicro[LDrumBase + D].DelayFrames +
              Round(StreamSampleRate * (LDelayMs / 1000.0)));
          end;
    end
    else
      LSubMicro := nil;
    PushPendingSub(LSubFrame, LHalf1, LExpr, LSubMicro);
    Inc(FPercussionHits, LHits);
    Exit; // FCell advances when final pending sub-event completes!
  end
  else if (not LHasPhrase) and (LBarPlan.ArpStyle = pasEighthChime) and (LArpCount >= 2) and
          (Length(LFrame) >= 3) and (LFrame[2].Action = caRest) and
          ((LStepInBar and 1) = 0) then
  begin
    LArpIdx0 := (LStepInBar div 2) mod LArpCount;
    LFrame[2].Action := caAttack;
    SetLength(LFrame[2].Tones, 1);
    LFrame[2].Tones[0].Pitch := LArpPitches[LArpIdx0];
    LFrame[2].Tones[0].Velocity := Max(36, Min(96, LBarPlan.ArpVelocity - 6));
  end;

  SanitizePerformedFrame(LFrame);
  ApplyDynamicOrchestrationForStep(LAbsCell div 8, LBarPlan, LStepInBar, LDrumBase, LFrame);
  AdmitSlice(LFrame, LFrames, LExpr, FDecisions.Cells[FCell].Gates, LMicro, LTouches[0], LJoinFirst);
  Inc(FPercussionHits, LHits);
  Inc(FCell);
end;

procedure TInstrumentalMusicStream.AdmitCell(const AProgress: TWorkProgressCallback);
var
  LFrame: TChordFrame;
  I, LHits: Integer;
  LFrames, LFrameAt: Int64;
begin
  if FProductionPlan.Enabled and FProductionPlan.Solved then
  begin
    AdmitProductionCell(AProgress);
    Exit;
  end;
  if FCell = Length(FFrames) then PlanSegment(AProgress);
  if FOptions.EnablePhysicalStrings or FOptions.EnablePhysicalDrums or FOptions.HarmonicClashGuard or HasAnyDisabledParts then
    LFrame := CopyChordFrame(FDecisions.Cells[FCell].Parts)
  else
    LFrame := FDecisions.Cells[FCell].Parts;
  if FOptions.HarmonicClashGuard then
  begin
    ApplyUniversalHarmonicGuard(LFrame, Integer((FDecisions.FirstCell + FCell) mod 8),
      FPhysicalRoleDefaultIds[1],
      IfThen(FOptions.AcousticProfile.Valid, FOptions.AcousticProfile.Grit01, 0.0));
    SanitizePerformedFrame(LFrame);
  end;
  LHits := 0;
  for I := 0 to High(FDrums) do
  begin
    if LFrame[Length(FRoleNames) + I].Action = caAttack then Inc(LHits);
  end;
  LFrames := FDecisions.Cells[FCell].FrameCount;
  LFrameAt := FDecisions.StartFrame;
  for I := 0 to FCell - 1 do Inc(LFrameAt, FDecisions.Cells[I].FrameCount);
  if LFrameAt <> FMusic.AdmittedFrames then
    raise EAudio.Create('Decision capture differs from the performed clock');
  if GetHasVocalTrack then
    RecordVocalStepForCell(FDecisions.FirstCell + FCell, LFrameAt, LFrames, LFrame);
  AdmitMusicFrame(LFrame, LFrames, AProgress, FDecisions.Cells[FCell].Expression,
    FDecisions.Cells[FCell].Gates, nil, Default(TLeadTouch));
  Inc(FPercussionHits, LHits);
  Inc(FCell);
end;

function TInstrumentalMusicStream.ReadSamples(const AMaximumFrames: Integer;
  out ASamples: TAudioSamples; const AProgress: TWorkProgressCallback): Boolean;
var
  LOutputs: TBusSampleBlocks;
begin
  Result := ReadOutputs(AMaximumFrames, [], ASamples, LOutputs, AProgress);
end;

function TInstrumentalMusicStream.HasAnyDisabledParts: Boolean;
var
  I: Integer;
begin
  for I := 0 to 5 do
    if FOptions.DisabledParts[I] then Exit(True);
  Result := False;
end;

procedure TInstrumentalMusicStream.SetPerformedDecisionSink(const ASink: TMusicDecisionSink);
begin
  RequireIdle;
  FPerformedDecisionSink := ASink;
end;

procedure TInstrumentalMusicStream.AdmitMusicFrame(
  var AFrame: TChordFrame; const AFrames: Int64;
  const AProgress: TWorkProgressCallback;
  const AExpr: TMusicalExpressions; const AGates: TMusicAttackGates;
  const AMicro: TMusicMicroTimings; const ALeadTouch: TLeadTouch;
      const AJoinLead: Boolean);
var
  R: Integer;
  LStartFrame, LDelayFrames: Int64;
  LInstId: String;
  LPosition: TDrumScorePosition;
  LLocalBar: Int64;
  LPhysicalExpr: TMusicalExpression;
  LPhysicalGate: TMusicAttackGate;
  LGates: TMusicAttackGates;
  LPerfChunk: TMusicDecisionChunk;
  LPerfFrame: TChordFrame;
  LPerfExpr: TMusicalExpressions;
  LPerfGates: TMusicAttackGates;
  LExprUse: TMusicalExpressions;
  LP: Integer;
  LDrumHit: TPhysicalDrumHitInput;

  function PlayedExpression(const APart: Integer): TMusicalExpression;
  begin
    Result := DefaultMusicalExpression;
    if APart > High(AExpr) then Exit;
    if AExpr[APart].VelocityPercent > 0 then
      Result.VelocityPercent := Min(200, AExpr[APart].VelocityPercent);
    if AExpr[APart].GatePercent > 0 then
      Result.GatePercent := Max(25, Min(100, AExpr[APart].GatePercent));
  end;

  function PlayedGate(const APart, APercent: Integer): TMusicAttackGate;
  begin
    if AFrame[APart].Action = caHold then
    begin
      Result := Default(TMusicAttackGate);
      if (APart = 2) and (Length(AFrame[APart].Tones) = 1) then
        Result.ToneHz := ALeadTouch.ToneHz;
      Exit;
    end;
    { Production can split an attack. Its one-shot release belongs to
      the performed cell. A retained logical gate spans the entire hold. }
    if not (FProductionPlan.Enabled and FProductionPlan.Solved) and
      (APart <= High(AGates)) and (AGates[APart].Mode <> mgUnspecified) then
      Result := AGates[APart]
    else if APercent < 100 then
      Result := MakeMusicAttackGate(AFrames, APercent, mgOneShot)
    else
      Result := Default(TMusicAttackGate);
    if (APart <= High(AMicro)) and (AFrame[APart].Action = caAttack) then
      Result.Timing := FitAttackTiming(AMicro[APart], Length(AFrame[APart].Tones), AFrames, Result.GateFrames);
    if (APart = 2) and (Length(AFrame[APart].Tones) = 1) and (AFrame[APart].Action = caAttack) then
    begin
      if AJoinLead then Result.JoinPrevious := True;
      if HasMusicTone(ALeadTouch.ToneHz) then Result.ToneHz := ALeadTouch.ToneHz;
      if HasMusicPitchMotion(ALeadTouch.PitchCents) then Result.PitchCents := ALeadTouch.PitchCents;
    end;
  end;

begin
  { Capture exact performed post-production score (before mute/physical silencing)
    so child WAV re-renders replay the exact performed notes with new synth/mix settings! }
  if Assigned(FPerformedDecisionSink) and (AFrames > 0) and (Length(AFrame) > 0) then
  begin
    LPerfFrame := CopyChordFrame(AFrame);
    if Length(FPerformedPrevFrame) <> Length(LPerfFrame) then
    begin
      SetLength(FPerformedPrevFrame, Length(LPerfFrame));
      for LP := 0 to High(FPerformedPrevFrame) do
      begin
        FPerformedPrevFrame[LP].Action := caRest;
        FPerformedPrevFrame[LP].Tones := nil;
      end;
    end;
    LPerfChunk := Default(TMusicDecisionChunk);
    LPerfChunk.Version := MusicDecisionGateVersion;
    LPerfChunk.FirstCell := FPerformedCellCount;
    LPerfChunk.StartFrame := FPerformedFrameCount;
    LPerfChunk.Previous := CopyChordFrame(FPerformedPrevFrame);
    SanitizeChordFrameTransition(LPerfFrame, FPerformedPrevFrame);

    SetLength(LPerfExpr, Length(LPerfFrame));
    SetLength(LPerfGates, Length(LPerfFrame));
    for LP := 0 to High(LPerfFrame) do
    begin
      LPerfExpr[LP] := PlayedExpression(LP);
      LPerfGates[LP] := Default(TMusicAttackGate);
      if LPerfFrame[LP].Action <> caRest then
      begin
        LPerfGates[LP] := PlayedGate(LP, LPerfExpr[LP].GatePercent);
        if (LPerfGates[LP].Timing.DelayFrames <> 0) or (LPerfGates[LP].Timing.StrumStepFrames <> 0) then
          LPerfChunk.Version := MusicDecisionTimingVersion
        else if HasMusicPitchMotion(LPerfGates[LP].PitchCents) then
          LPerfChunk.Version := Max(LPerfChunk.Version, MusicDecisionPitchVersion)
        else if (LPerfFrame[LP].Action = caHold) and HasMusicTone(LPerfGates[LP].ToneHz) then
          LPerfChunk.Version := Max(LPerfChunk.Version, MusicDecisionHeldToneVersion)
        else if HasMusicTone(LPerfGates[LP].ToneHz) then
          LPerfChunk.Version := Max(LPerfChunk.Version, MusicDecisionToneVersion)
        else if LPerfGates[LP].JoinPrevious then
          LPerfChunk.Version := Max(LPerfChunk.Version, MusicDecisionJoinVersion);
      end;
    end;

    SetLength(LPerfChunk.Cells, 1);
    LPerfChunk.Cells[0].Parts := LPerfFrame;
    LPerfChunk.Cells[0].FrameCount := AFrames;
    LPerfChunk.Cells[0].Expression := LPerfExpr;
    LPerfChunk.Cells[0].Gates := LPerfGates;
    FPerformedDecisionSink(LPerfChunk);
    Inc(FPerformedCellCount);
    Inc(FPerformedFrameCount, AFrames);
  end;
  if FPerformanceOnly then Exit;

  if Length(AGates) > 0 then
    LGates := Copy(AGates)
  else
    LGates := nil;

  { Part isolation: cleanly silence disabled parts BEFORE physical-string ledger
    capture and legacy synth admission so isolated parts waste zero CPU. }
  if HasAnyDisabledParts then
  begin
    for R := 0 to Min(5, High(AFrame)) do
      if FOptions.DisabledParts[R] then
      begin
        AFrame[R].Action := caRest;
        AFrame[R].Tones := nil;
        if R <= High(LGates) then LGates[R] := Default(TMusicAttackGate);
      end;
  end;

  { Production-graph performer dynamically re-articulates, sustains, rests and
    sub-splits notes per cell beyond the raw Graph 1 logical note spans, so
    logical Graph 1 gate spans do not match performed transitions. Keep the
    articulated logical journal intact while letting the production performer
    own performed note durations cleanly without stale logical gate conflicts. }
  LExprUse := AExpr;
  if FProductionPlan.Enabled and FProductionPlan.Solved and (Length(AExpr) > 0) then
  begin
    LGates := nil;
    LExprUse := Copy(AExpr);
    for R := 0 to High(LExprUse) do
      LExprUse[R].GatePercent := 100;
  end;

  { A production split invalidates the old gate span. Its performed
    observations still belong to the new attack, including when
    the selected instrument runs through the scheduled synth. }
  if (Length(AFrame) > 2) and (AFrame[2].Action in [caAttack, caHold]) and
     (Length(AFrame[2].Tones) = 1) and
     (HasMusicPitchMotion(ALeadTouch.PitchCents) or HasMusicTone(ALeadTouch.ToneHz)) then
  begin
    if Length(LGates) = 0 then SetLength(LGates, Length(AFrame));
    if (AFrame[2].Action = caAttack) and HasMusicPitchMotion(ALeadTouch.PitchCents) then
      LGates[2].PitchCents := ALeadTouch.PitchCents;
    if HasMusicTone(ALeadTouch.ToneHz) then LGates[2].ToneHz := ALeadTouch.ToneHz;
  end;

  if ((not FOptions.EnablePhysicalStrings) and (not FOptions.EnablePhysicalDrums)) or (AFrames <= 0) then
  begin
    FMusic.AdmitFrame(AFrame, AFrames, AProgress, LExprUse, LGates, AMicro);
    Exit;
  end;

  LStartFrame := FMusic.AdmittedFrames;
  if FOptions.EnablePhysicalStrings then
    for R := 0 to Min(2, High(AFrame)) do
    begin
      LInstId := FCurrentRoleIds[R];
      if LInstId = '' then LInstId := FPhysicalRoleDefaultIds[R];
      LPhysicalExpr := PlayedExpression(R);
      LPhysicalGate := Default(TMusicAttackGate);
      if AFrame[R].Action <> caRest then
        LPhysicalGate := PlayedGate(R, LPhysicalExpr.GatePercent);
      if CapturePhysicalRoleCell(FPhysicalLedgers[R], FPhysicalAttacks[R],
        AFrame[R], LInstId, LStartFrame, AFrames, LPhysicalExpr, LPhysicalGate) then
      begin
        FPhysicalAnyRole := True;
        AFrame[R] := Default(TChordVoice);
        if R <= High(LGates) then LGates[R] := Default(TMusicAttackGate);
      end;
    end;

  if FOptions.EnablePhysicalDrums then
  begin
    LPosition := Default(TDrumScorePosition);
    LPosition.LogicalCell := FDecisions.FirstCell + FCell;
    LPosition.Subdivision := FPendingSubIdx < FPendingSubCount;
    LLocalBar := (LPosition.LogicalCell div 8) - FProdWindowStartBar;
    if FProductionPlan.Solved and (LLocalBar >= 0) and
      (LLocalBar <= High(FProductionPlan.Bars)) then
    begin
      LPosition.Fill := FProductionPlan.Bars[LLocalBar].DrumPhrase in [dprFillLight, dprFillBig];
      LPosition.Peak := FProductionPlan.Bars[LLocalBar].Arc in [pakLift, pakPeak];
    end;
    for R := 3 to Min(5, High(AFrame)) do
    begin
      if (AFrame[R].Action = caAttack) and (Length(AFrame[R].Tones) > 0) then
      begin
        LPhysicalExpr := PlayedExpression(R);
        LPhysicalGate := PlayedGate(R, LPhysicalExpr.GatePercent);
        LDelayFrames := LPhysicalGate.Timing.DelayFrames;
        LDrumHit := ScoredDrumHit(LPosition, LStartFrame + LDelayFrames,
          LStartFrame, R, AFrame[R].Tones[0], LPhysicalExpr.VelocityPercent,
          FCurrentPercKit);
        AppendPhysicalDrumHit(FPhysicalDrumLedger, LDrumHit);
        FPhysicalAnyDrum := True;
        AFrame[R] := Default(TChordVoice);
        if R <= High(LGates) then LGates[R] := Default(TMusicAttackGate);
      end;
    end;
  end;

  FMusic.AdmitFrame(AFrame, AFrames, AProgress, LExprUse, LGates, AMicro);
end;

function TInstrumentalMusicStream.GetCurrentArcGain: Double;
begin
  if Assigned(FArcGain) and FProductionPlan.Enabled and FProductionPlan.Solved then
    Result := FArcGain.Current
  else
    Result := 1.0;
end;

function TInstrumentalMusicStream.GetArcGainTarget: Double;
begin
  if Assigned(FArcGain) and FProductionPlan.Enabled and FProductionPlan.Solved then
    Result := FArcGain.Target
  else
    Result := 1.0;
end;

function TInstrumentalMusicStream.CopyPhysicalRoleLedgers: TPhysicalRoleLedgers;
var
  R: Integer;
begin
  for R := 0 to 2 do
  begin
    Result[R] := FPhysicalLedgers[R];
    if FPhysicalLedgers[R].Count > 0 then
    begin
      Result[R].Notes := Copy(FPhysicalLedgers[R].Notes, 0, FPhysicalLedgers[R].Count);
      Result[R].Count := Length(Result[R].Notes);
    end
    else
    begin
      Result[R].Notes := nil;
      Result[R].Count := 0;
    end;
  end;
end;

function TInstrumentalMusicStream.CopyPhysicalDrumLedger: TPhysicalDrumLedger;
begin
  Result := pythian.phys.drum.render.CopyPhysicalDrumLedger(FPhysicalDrumLedger);
end;

procedure TInstrumentalMusicStream.UpdateArcDynamicTarget(const AArc: TProductionArcKind);
var
  LEffDyn, LDynDepth, LArcDb: Double;
begin
  if (not FProductionPlan.Enabled) or (not FProductionPlan.Solved) or
     (not FOptions.AcousticProfile.Valid) then
  begin
    if Assigned(FArcGain) then FArcGain.SetTarget(1.0);
    Exit;
  end;
  { Scale section loudness contrast smoothly from the source's measured dynamic
    range and cross-window learned dynamic spread, anchored at 0 dB on pakPulse
    so baseline mix calibration stays exact while quiet drops dip up to -4.2 dB
    and climaxes bloom +1.2 dB. }
  LEffDyn := FOptions.AcousticProfile.DynamicRange01;
  if FOptions.LearnedProduction.Valid and (FOptions.LearnedProduction.AvgDynamicSpread * 0.65 > LEffDyn) then
    LEffDyn := FOptions.LearnedProduction.AvgDynamicSpread * 0.65;
  LDynDepth := Max(0.0, Min(1.0, 0.35 + 1.30 * LEffDyn));
  case AArc of
    pakPeak:    LArcDb :=  1.00 * LDynDepth;
    pakLift:    LArcDb :=  0.45 * LDynDepth;
    pakPulse:   LArcDb :=  0.00;
    pakIntro:   LArcDb := -2.00 * LDynDepth;
    pakResolve: LArcDb := -1.85 * LDynDepth;
    pakDrop:    LArcDb := -4.20 * LDynDepth;
  else
    LArcDb := 0.00;
  end;
  if FArcGain = nil then
    FArcGain := TGainSmoother.Create(FGraph.SampleRate, Power(10.0, LArcDb / 20.0),
      ProductionArcSmoothingSeconds)
  else
    FArcGain.SetTarget(Power(10.0, LArcDb / 20.0));
end;

function TInstrumentalMusicStream.ReadOutputs(const AMaximumFrames: Integer;
  const AOutputBuses: array of Integer; out ASamples: TAudioSamples;
  out AOutputs: TBusSampleBlocks; const AProgress: TWorkProgressCallback): Boolean;
begin
  RequireIdle;
  ASamples := nil;
  AOutputs := nil;
  FMusic.ValidatePull(AMaximumFrames, AOutputBuses);
  if FFailed then raise EAudio.Create('Instrumental stream failed; start a new replay');
  if State <> issReady then Exit(False);
  FBusy := True;
  try
    try
      if FMusic.NeedsInput then AdmitCell(AProgress);
      Result := FMusic.ReadOutputs(AMaximumFrames, AOutputBuses, ASamples, AOutputs, AProgress);
      if Result and Assigned(FArcGain) and FProductionPlan.Enabled and FProductionPlan.Solved then
        ApplySmoothedBusGain(FArcGain, ASamples, AOutputs, 0, Length(ASamples) div 2);
    except
      FFailed := True;
      ASamples := nil;
      AOutputs := nil;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

function TInstrumentalMusicStream.GetPosition: Int64;
begin
  Result := FMusic.Position;
end;

function TInstrumentalMusicStream.GetFrameCount: Int64;
begin
  Result := FMusic.FrameCount;
end;

function TInstrumentalMusicStream.GetState: TInstrumentStreamState;
begin
  if FFailed then Result := issFailed else Result := FMusic.State;
end;

function TInstrumentalMusicStream.GetPeakVoices: Integer;
begin
  Result := FMusic.PeakVoices;
end;

function TInstrumentalMusicStream.GetPlannedCells: Int64;
begin
  Result := FPlannedCells;
end;

procedure TInstrumentalMusicStream.Pause;
begin
  RequireIdle;
  FMusic.Pause;
end;

procedure TInstrumentalMusicStream.Resume;
begin
  RequireIdle;
  FMusic.Resume;
end;

procedure TInstrumentalMusicStream.Stop;
begin
  RequireIdle;
  FVoices.Cancel;
  FMusic.Stop;
end;

procedure TInstrumentalMusicStream.IntersectFutureTokens(const AProvider: Integer;
  const ACell: Int64; const ATokens: TWfcModelTokens);
begin
  RequireIdle;
  if State <> issReady then raise EAudio.Create('Only ready musical streams accept future edits');
  if ACell < PlannedCells then
    raise EAudio.Create('Future edits cannot replace already planned musical context');
  FVoices.IntersectAllowedTokens(AProvider, ACell, ATokens);
end;

function TInstrumentalMusicStream.CopyLastFrames: TWfcMusicEnsembleFrames;
var
  I: Integer;
begin
  Result := Copy(FFrames);
  for I := 0 to High(Result) do
    Result[I] := DecodeWfcMusicEnsembleFrame(EncodeWfcMusicEnsembleFrame(FFrames[I]));
end;

function TInstrumentalMusicStream.CopyLastDecisions: TMusicDecisionChunk;
begin
  Result := CopyMusicDecisionChunk(FDecisions);
end;

function TInstrumentalMusicStream.CopyProductionPlan: TProductionPlan;
begin
  Result := pythian.wfc.production.CopyProductionPlan(FProductionPlan);
end;

function TInstrumentalMusicStream.CopyPhrasePlan: TPhrasePlan;
begin
  Result := pythian.wfc.phrase.CopyPhrasePlan(FPhrasePlan);
end;

function TInstrumentalMusicStream.CopyReplyNegotiation: TReplyNegotiationBundle;
begin
  Result := FReplyNegotiation;
  Result.Decisions := Copy(FReplyNegotiation.Decisions);
  Result.ArcRequests := Copy(FReplyNegotiation.ArcRequests);
  Result.Bridges := Copy(FReplyNegotiation.Bridges);
  Result.ConflictingRules := Copy(FReplyNegotiation.ConflictingRules);
end;

procedure TInstrumentalMusicStream.RecordChapterReplyDecisions;
var
  I, J, N: Integer;
  LFound: Boolean;
begin
  for I := 0 to High(FReplyNegotiation.Decisions) do
  begin
    LFound := False;
    for J := 0 to High(FRecordedReplyDecisions) do
      if FRecordedReplyDecisions[J].GlobalPhraseIndex = FReplyNegotiation.Decisions[I].GlobalPhraseIndex then
      begin
        FRecordedReplyDecisions[J] := FReplyNegotiation.Decisions[I];
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      N := Length(FRecordedReplyDecisions);
      SetLength(FRecordedReplyDecisions, N + 1);
      FRecordedReplyDecisions[N] := FReplyNegotiation.Decisions[I];
    end;
  end;
end;

function TInstrumentalMusicStream.CopyRecordedReplyDecisions: TReplyNegotiatedDecisions;
begin
  Result := Copy(FRecordedReplyDecisions);
end;

procedure TInstrumentalMusicStream.RecordChapterBassKitPockets(const AFirstBar: Int64);
var
  B, I, J, N, LGlobalBar, LPrevGroove, LRecIdx, LPinIdx, LPatCount, LSlotRank: Integer;
  LBarPinned, LRequireFill, LAllowUnknown, LFound, LBridgeFree: Boolean;
  LDec: TBassKitPocketDecision;
  LExtraBehs: TMusicalBehaviorSpecList;
  LBundle: TMusicalBehaviorBundle;
  LBarSeed: Cardinal;
  LKind: TProductionGroovePatternKind;
  LBridgeId, LSecName, LBundleErr: String;
  LHasBundle: Boolean;
begin
  if (not FProductionPlan.Solved) or (not FOptions.LearnedProduction.Valid) or
     (not FOptions.LearnedProduction.HasLearnedGroove) or FOptions.DisableLearnedGroove then
    Exit;
  LPatCount := Min(MaximumLearnedDrumPatterns, Length(FOptions.LearnedProduction.DrumPatterns));
  if LPatCount <= 0 then Exit;

  LHasBundle := (Trim(FOptions.Directions.BehaviorBundleText) <> '') and
    DecodeBehaviorBundleText(FOptions.Directions.BehaviorBundleText, LBundle, LBundleErr);

  for B := 0 to High(FProductionPlan.Bars) do
  begin
    LGlobalBar := Integer(AFirstBar + B);
    LRecIdx := FProductionPlan.Bars[B].GroovePatternIndex;
    LPrevGroove := -1;
    if B > 0 then
      LPrevGroove := FProductionPlan.Bars[B - 1].GroovePatternIndex
    else if LGlobalBar > 0 then
      for J := High(FRecordedPockets) downto 0 do
        if FRecordedPockets[J].BarIndex = LGlobalBar - 1 then
        begin
          LPrevGroove := FRecordedPockets[J].ChosenGrooveIndex;
          Break;
        end;

    LBarPinned := False;
    for I := 0 to High(FOptions.ProductionPins) do
      if (FOptions.ProductionPins[I].BarIndex = LGlobalBar) and
         ((Trim(FOptions.ProductionPins[I].GroovePatternToken) <> '') or
          (Trim(FOptions.ProductionPins[I].DrumPhraseToken) <> '')) then
      begin
        LBarPinned := True;
        Break;
      end;

    LRequireFill := FProductionPlan.Bars[B].DrumPhrase in [dprFillLight, dprFillBig];
    LAllowUnknown := (LRecIdx >= 0) and (LRecIdx < LPatCount) and
                     FOptions.LearnedProduction.DrumPatterns[LRecIdx].KitUnknown;
    LBridgeFree := (not FOptions.Directions.DisableRelationshipBridge) and
                   (not LBarPinned) and
                   (LRecIdx >= 0) and (LRecIdx < LPatCount) and
                   (not LAllowUnknown) and
                   (FProductionPlan.Bars[B].Arc <> pakDrop) and
                   (not FProductionPlan.Bars[B].MeasuredKitOnly) and
                   (FProductionPlan.Bars[B].DrumPhrase <> dprSparse);

    if (not LBridgeFree) and (LRecIdx < 0) then
      Continue;

    if LBridgeFree then LPinIdx := -1 else LPinIdx := LRecIdx;
    LBridgeId := Format('br_bass_kit_b%d', [LGlobalBar]);
    LSecName := LowerCase(Trim(FProductionPlan.Bars[B].SectionToken));
    LExtraBehs := nil;
    if LBridgeFree and (LRecIdx >= 0) then
    begin
      SetLength(LExtraBehs, 1);
      LExtraBehs[0] := BehaviorAtom(
        Format('graph2_production_proposal_b%d', [LGlobalBar]),
        Format('Graph 2 WFC production proposal gp_%d', [LRecIdx]),
        mgpPercussion, mepEntryOptions, 'kit', 'gp_' + IntToStr(LRecIdx),
        IfThen(FProductionPlan.UsedGrooveTransitions, 2000, 1400),
        Format('graph2_bar:%d:gp_%d', [LGlobalBar, LRecIdx]),
        roMeasuredSource, '', LBridgeId);
    end;
    if LHasBundle then
      for I := 0 to High(LBundle.Behaviors) do
      begin
        LFound := False;
        for J := 0 to High(LBundle.Behaviors[I].Nodes) do
          if (LBundle.Behaviors[I].Nodes[J].Kind in [bkAtom, bkRequirement]) and
             ((LBundle.Behaviors[I].Nodes[J].TargetGraph in [mgpBass, mgpPercussion]) or
              (Copy(LBundle.Behaviors[I].Nodes[J].BridgeId, 1, 11) = 'br_bass_kit')) then
          begin
            LFound := True;
            Break;
          end;
        if LFound then
        begin
          N := Length(LExtraBehs);
          SetLength(LExtraBehs, N + 1);
          LExtraBehs[N] := LBundle.Behaviors[I];
          LExtraBehs[N].Nodes := Copy(LBundle.Behaviors[I].Nodes);
          for J := 0 to High(LExtraBehs[N].Nodes) do
            if (LExtraBehs[N].Nodes[J].Kind in [bkAtom, bkRequirement]) and
               (LExtraBehs[N].Nodes[J].BridgeId <> '') then
              LExtraBehs[N].Nodes[J].BridgeId := LBridgeId;
        end;
      end;

    LBarSeed := Cardinal(FOptions.Seed) xor Cardinal((LGlobalBar + 1) * 104729);
    LDec := NegotiateBassKitBarPocket(LGlobalBar, LPrevGroove,
      FOptions.LearnedProduction, LRequireFill, LAllowUnknown,
      LPinIdx, LBarSeed, LExtraBehs, LSecName);
    if (LDec.Status = nsSolved) and (LDec.ChosenGrooveIndex >= 0) and
       (LDec.ChosenGrooveIndex < LPatCount) then
    begin
      if LBridgeFree and (LDec.ChosenGrooveIndex <> LRecIdx) then
      begin
        FProductionPlan.Bars[B].GroovePatternIndex := LDec.ChosenGrooveIndex;
        LSlotRank := 0;
        for I := 0 to LDec.ChosenGrooveIndex - 1 do
          if FOptions.LearnedProduction.DrumPatterns[I].IsFill =
             FOptions.LearnedProduction.DrumPatterns[LDec.ChosenGrooveIndex].IsFill then
            Inc(LSlotRank);
        if FOptions.LearnedProduction.DrumPatterns[LDec.ChosenGrooveIndex].IsFill then
          LKind := TProductionGroovePatternKind(Ord(pgkFill0) + Min(7, LSlotRank))
        else
          LKind := TProductionGroovePatternKind(Ord(pgkCore0) + Min(7, LSlotRank));
        FProductionPlan.Bars[B].GroovePattern := LKind;
        FProductionPlan.Bars[B].GroovePatternToken := ProductionGroovePatternToken(LKind);
      end;

      LFound := False;
      for J := 0 to High(FRecordedPockets) do
        if FRecordedPockets[J].BarIndex = LDec.BarIndex then
        begin
          FRecordedPockets[J] := LDec;
          LFound := True;
          Break;
        end;
      if not LFound then
      begin
        N := Length(FRecordedPockets);
        SetLength(FRecordedPockets, N + 1);
        FRecordedPockets[N] := LDec;
      end;
    end;
  end;
end;

function TInstrumentalMusicStream.CopyRecordedPockets: TBassKitPocketDecisions;
begin
  Result := Copy(FRecordedPockets);
end;

function TInstrumentalMusicStream.CopyIntermediatePockets: TBassKitPocketDecisions;
begin
  Result := Copy(FIntermediatePockets);
end;

procedure TInstrumentalMusicStream.ReconcileChapterBassKitPocketsAfterEvolution(const AFirstBar: Int64);
var
  B, I, J, N, LPatCount, LGlobalBar, LFinalIdx, LPriorIdx, LPrevFinal, LPrevPrior: Integer;
  LRequireFill, LAllowUnknown, LFoundPrior, LHasPrior, LChangedSelf, LChangedPrev: Boolean;
  LPriorDec, LDec: TBassKitPocketDecision;
  LNextList: TBassKitPocketDecisions;
  LBarSeed: Cardinal;
  LSecName, LRevPass, LRevReason: String;
  LBundle: TMusicalBehaviorBundle;
  LBundleErr: String;
  LHasBundle: Boolean;
  LExtraBehs: TMusicalBehaviorSpecList;
  LBridgeId: String;
  LFound: Boolean;
begin
  if (not FProductionPlan.Enabled) or (not FProductionPlan.Solved) or
     (not FOptions.LearnedProduction.Valid) or (not FOptions.LearnedProduction.HasLearnedGroove) then
    Exit;
  LPatCount := Min(MaximumLearnedDrumPatterns, Length(FOptions.LearnedProduction.DrumPatterns));
  if LPatCount <= 0 then Exit;

  LHasBundle := False;
  LBundle := Default(TMusicalBehaviorBundle);
  if Trim(FOptions.Directions.BehaviorBundleText) <> '' then
    LHasBundle := DecodeBehaviorBundleText(FOptions.Directions.BehaviorBundleText, LBundle, LBundleErr);

  { Keep any decisions belonging to bars outside this chapter intact }
  LNextList := nil;
  for I := 0 to High(FRecordedPockets) do
    if (FRecordedPockets[I].BarIndex < AFirstBar) or
       (FRecordedPockets[I].BarIndex >= AFirstBar + Length(FProductionPlan.Bars)) then
    begin
      N := Length(LNextList);
      SetLength(LNextList, N + 1);
      LNextList[N] := FRecordedPockets[I];
    end;

  LPrevFinal := -1;
  LPrevPrior := -1;
  if AFirstBar > 0 then
    for J := High(FRecordedPockets) downto 0 do
      if FRecordedPockets[J].BarIndex = AFirstBar - 1 then
      begin
        LPrevFinal := FRecordedPockets[J].ChosenGrooveIndex;
        LPrevPrior := LPrevFinal;
        Break;
      end;

  for B := 0 to High(FProductionPlan.Bars) do
  begin
    LGlobalBar := Integer(AFirstBar) + B;
    LFinalIdx := FProductionPlan.Bars[B].GroovePatternIndex;

    { Look up pre-evolution intermediate pocket for this bar }
    LFoundPrior := False;
    LPriorDec := Default(TBassKitPocketDecision);
    LPriorIdx := -1;
    for J := 0 to High(FIntermediatePockets) do
      if FIntermediatePockets[J].BarIndex = LGlobalBar then
      begin
        LPriorDec := FIntermediatePockets[J];
        LPriorIdx := LPriorDec.ChosenGrooveIndex;
        LFoundPrior := True;
        Break;
      end;
    if not LFoundPrior then
      for J := 0 to High(FRecordedPockets) do
        if FRecordedPockets[J].BarIndex = LGlobalBar then
        begin
          LPriorDec := FRecordedPockets[J];
          LPriorIdx := LPriorDec.ChosenGrooveIndex;
          LFoundPrior := True;
          Break;
        end;

    { If final production has no active groove pattern on this bar (e.g. sparse/drop),
      do NOT emit a stale pocket entry; its pre-evolution choice stays in FIntermediatePockets. }
    if (LFinalIdx < 0) or (LFinalIdx >= LPatCount) then
    begin
      LPrevFinal := -1;
      LPrevPrior := LPriorIdx;
      Continue;
    end;

    LChangedSelf := (not LFoundPrior) or (LPriorIdx <> LFinalIdx);
    LChangedPrev := (LPrevFinal <> LPrevPrior);

    if (not LChangedSelf) and (not LChangedPrev) and LFoundPrior then
    begin
      LDec := LPriorDec;
      LDec.Stage := 'final_runtime';
      LDec.RevisedByPass := '';
      LDec.RevisionReason := '';
      LDec.PriorGrooveIndex := LPriorIdx;
    end
    else
    begin
      LRequireFill := FProductionPlan.Bars[B].DrumPhrase in [dprFillLight, dprFillBig];
      LAllowUnknown := FOptions.LearnedProduction.DrumPatterns[LFinalIdx].KitUnknown;
      LBridgeId := Format('br_bass_kit_b%d', [LGlobalBar]);
      LSecName := LowerCase(Trim(FProductionPlan.Bars[B].SectionToken));
      LExtraBehs := nil;
      if LHasBundle then
        for I := 0 to High(LBundle.Behaviors) do
        begin
          LFound := False;
          for J := 0 to High(LBundle.Behaviors[I].Nodes) do
            if (LBundle.Behaviors[I].Nodes[J].Kind in [bkAtom, bkRequirement]) and
               ((LBundle.Behaviors[I].Nodes[J].TargetGraph in [mgpBass, mgpPercussion]) or
                (Copy(LBundle.Behaviors[I].Nodes[J].BridgeId, 1, 11) = 'br_bass_kit')) then
            begin
              LFound := True;
              Break;
            end;
          if LFound then
          begin
            N := Length(LExtraBehs);
            SetLength(LExtraBehs, N + 1);
            LExtraBehs[N] := LBundle.Behaviors[I];
            LExtraBehs[N].Nodes := Copy(LBundle.Behaviors[I].Nodes);
            for J := 0 to High(LExtraBehs[N].Nodes) do
              if (LExtraBehs[N].Nodes[J].Kind in [bkAtom, bkRequirement]) and
                 (LExtraBehs[N].Nodes[J].BridgeId <> '') then
                LExtraBehs[N].Nodes[J].BridgeId := LBridgeId;
          end;
        end;

      LBarSeed := Cardinal(FOptions.Seed) xor Cardinal((LGlobalBar + 1) * 104729);
      LHasPrior := LFoundPrior and (LPriorIdx >= 0);
      LRevPass := 'evolution_post';
      if LChangedSelf then
      begin
        if LHasPrior then
          LRevReason := Format('Evolution re-solved bar %d groove gp_%d -> gp_%d',
            [LGlobalBar, LPriorIdx, LFinalIdx])
        else
          LRevReason := Format('Evolution activated bar %d groove gp_%d', [LGlobalBar, LFinalIdx]);
      end
      else
        LRevReason := Format('Evolution revised predecessor bar %d groove gp_%d -> gp_%d (re-evaluated alternatives for gp_%d)',
          [LGlobalBar - 1, LPrevPrior, LPrevFinal, LFinalIdx]);

      LDec := ReconcileBassKitBarPocket(LGlobalBar, LPrevFinal, LFinalIdx, LPriorIdx,
        FOptions.LearnedProduction, LRequireFill, LAllowUnknown, LBarSeed,
        LRevPass, LRevReason, LExtraBehs, LSecName);
    end;

    N := Length(LNextList);
    SetLength(LNextList, N + 1);
    LNextList[N] := LDec;

    LPrevFinal := LFinalIdx;
    LPrevPrior := LPriorIdx;
  end;

  FRecordedPockets := LNextList;
end;

function TInstrumentalMusicStream.RelationshipBridgeEnabled: Boolean;
begin
  Result := not FOptions.Directions.DisableRelationshipBridge;
end;

function TInstrumentalMusicStream.CopyEvolutionReport: TWfcEvolutionReport;
begin
  Result := CopyWfcEvolutionReport(FEvolutionReport);
end;

function TInstrumentalMusicStream.GetDominantRhythmSubMode: TRhythmSubdivisionMode;
var
  M: TRhythmSubdivisionMode;
  LBest: Integer;
begin
  Result := FLastSubMode;
  LBest := -1;
  for M := Low(TRhythmSubdivisionMode) to High(TRhythmSubdivisionMode) do
    if FRhythmSubModeCounts[M] > LBest then
    begin
      LBest := FRhythmSubModeCounts[M];
      Result := M;
    end;
end;

function TInstrumentalMusicStream.GetRhythmSubModeSummary: String;
var
  M: TRhythmSubdivisionMode;
begin
  Result := '';
  for M := Low(TRhythmSubdivisionMode) to High(TRhythmSubdivisionMode) do
    if FRhythmSubModeCounts[M] > 0 then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + Format('%s(%d)', [RhythmSubdivisionModeName(M), FRhythmSubModeCounts[M]]);
    end;
  if Result = '' then
    Result := RhythmSubdivisionModeName(FLastSubMode);
end;

function TInstrumentalMusicStream.CopyBarStartFrames: TInt64Array;
var
  LSimClock: TIncrementalTempoClock;
  LSimFrames, LCell, LMaxCells, LStep: Int64;
  LBarCount, LBar: Integer;
begin
  if Length(FBarStartFrames) > 0 then
  begin
    Result := Copy(FBarStartFrames);
    Exit;
  end;
  LMaxCells := Min(FTotalCells, Int64(MaximumProductionBars) * 8);
  LBarCount := Max(1, Integer((LMaxCells + 7) div 8));
  SetLength(Result, LBarCount);
  for LBar := 0 to LBarCount - 1 do
    Result[LBar] := 0;
  LSimClock := TIncrementalTempoClock.Create(FOptions.TicksPerQuarter, FClock.Snapshot.SampleRate);
  try
    LSimFrames := 0;
    LCell := 0;
    while LCell < LMaxCells do
    begin
      if LSimFrames >= FOptions.MusicFrames then Break;
      if (LCell mod 8) = 0 then
      begin
        LBar := Integer(LCell div 8);
        if LBar < Length(Result) then
          Result[LBar] := LSimFrames;
      end;
      LStep := LSimClock.Advance(FOptions.StepTicks, FOptions.TempoMicroseconds);
      LStep := Min(LStep, FOptions.MusicFrames - LSimFrames);
      Inc(LSimFrames, LStep);
      Inc(LCell);
    end;
  finally
    LSimClock.Free;
  end;
end;

function TInstrumentalMusicStream.GetHasVocalTrack: Boolean;
begin
  Result := FOptions.HasVocalTrack or (FOptions.VocalMode = vmSplit);
end;

function TInstrumentalMusicStream.CopyVocalScoreEvents: TVocalScoreEvents;
begin
  Result := Copy(FVocalEvents);
end;

function TInstrumentalMusicStream.CopyVocalScoreMetadata: TVocalScoreMetadata;
var
  LGuide: String;
begin
  Result := DefaultVocalScoreMetadata;
  Result.SampleRate := FClock.Snapshot.SampleRate;
  if FOptions.TempoMicroseconds > 0 then
    Result.TempoBpm := 60000000.0 / FOptions.TempoMicroseconds
  else
    Result.TempoBpm := 120.0;
  Result.KeyRootPc := ((FOptions.Tonic mod 12) + 12) mod 12;
  if Ord(FConfig.HarmonyMode) = 1 then
    Result.KeyMode := 'minor'
  else
    Result.KeyMode := 'major';
  if FLastMeterNumerator = 3 then
    Result.TimeSignature := '3/4'
  else if FLastMeterNumerator = 6 then
    Result.TimeSignature := '6/8'
  else
    Result.TimeSignature := '4/4';
  Result.TotalBars := Max(1, Integer((FTotalCells + 7) div 8));
  Result.DurationMs := Round((ToFloat64(FOptions.MusicFrames) * 1000.0) / Max(1, Result.SampleRate));
  Result.VocalMode := FOptions.VocalMode;
  Result.MonoFallback := FOptions.VocalMonoFallback;
  Result.VocalPresence01 := FOptions.VocalPresence01;
  LGuide := Trim(FOptions.VocalGuideInstrument);
  if (LGuide = '') or (LGuide = 'auto') then LGuide := 'vocal-guide-ooh';
  Result.GuideInstrument := LGuide;
  Result.DonorSummary := FOptions.LearnedVocalMotifs.OriginSummary;
end;

procedure TInstrumentalMusicStream.RecordVocalStepForCell(const AAbsCell: Int64;
  const AStartFrame, AStepFrames: Int64; const AFrame: TChordFrame);
var
  LGlobalBar, LLocalBar, LPhrIdx, LStepInBar, LStepInPhrase: Integer;
  LPhrCell: TPhraseCellPlan;
  LHasPhraseCell, LVocalActive, LIsLegato, LIsBend: Boolean;
  LMotifSlot, LRootPc, LTargetPitch, LVel, LSubCount, LSubDelta1, LSubOff: Integer;
  LAct: TLearnedMotifStepAction;
  LStress: Byte;
  LChordLabel, LSecRole: String;
  LShift, LD, LBestPitch, LBestDist, I, LPc, LIdx: Integer;
  LHalf1, LHalf2, LDelay: Int64;
  LMotif: TLearnedMotifItem;
  procedure EmitVocalNote(const AOnset, ADur: Int64; const APitch, AVel: Integer;
    const ABeat: Double; const AStress: Byte; const ALeg, ABnd: Boolean);
  var
    LE: Integer;
  begin
    if (ADur <= 0) or (APitch < 40) or (APitch > 92) then Exit;
    LE := Length(FVocalEvents);
    SetLength(FVocalEvents, LE + 1);
    FVocalEvents[LE].StartFrame := AOnset;
    FVocalEvents[LE].DurationFrames := ADur;
    FVocalEvents[LE].BarIndex := LGlobalBar;
    FVocalEvents[LE].BeatInBar := ABeat;
    FVocalEvents[LE].MidiPitch := APitch;
    FVocalEvents[LE].Velocity := Max(36, Min(120, AVel));
    FVocalEvents[LE].Stress := AStress;
    FVocalEvents[LE].PhraseId := FVocalPhraseSeq;
    FVocalEvents[LE].SectionRole := LSecRole;
    FVocalEvents[LE].ChordLabel := LChordLabel;
    FVocalEvents[LE].IsLegato := ALeg;
    FVocalEvents[LE].IsBend := ABnd;
    FVocalActiveIdx := LE;
  end;
begin
  if AStepFrames <= 0 then Exit;
  if AAbsCell = 0 then
  begin
    FVocalEvents := nil;
    FVocalActiveIdx := -1;
    FVocalPhraseSeq := 0;
    FVocalLastPhraseIdx := -1;
  end;

  LGlobalBar := Integer(AAbsCell div 8);
  LStepInBar := Integer(AAbsCell mod 8);
  LStepInPhrase := Integer(AAbsCell mod 16);
  LLocalBar := Integer(LGlobalBar - FProdWindowStartBar);
  LHasPhraseCell := False;
  LPhrCell := Default(TPhraseCellPlan);
  if FPhrasePlan.Enabled and FPhrasePlan.Solved and (Length(FPhrasePlan.Phrases) > 0) then
  begin
    LPhrIdx := Max(0, Min(High(FPhrasePlan.Phrases), LLocalBar div 2));
    LPhrCell := FPhrasePlan.Phrases[LPhrIdx];
    LHasPhraseCell := True;
  end;

  if LHasPhraseCell then
  begin
    LVocalActive := LPhrCell.VocalActive;
    LMotifSlot := LPhrCell.VocalMotifSlot;
    LSecRole := LPhrCell.VocalSectionRole;
  end
  else
  begin
    { Deterministic fallback when Graph 3 isn't active: 3 singing phrases, 1 breath phrase }
    LVocalActive := (((LGlobalBar div 2) mod 4) <> 3);
    LMotifSlot := (LGlobalBar div 2) mod Max(1, Length(FOptions.LearnedVocalMotifs.Motifs));
    LSecRole := 'verse';
  end;
  if LSecRole = '' then LSecRole := 'verse';

  { Advance PhraseId cleanly on each 2-bar vocal phrase boundary or after a breath bar }
  if (Int64(LGlobalBar div 2) <> FVocalLastPhraseIdx) then
  begin
    if (FVocalLastPhraseIdx >= 0) and (Length(FVocalEvents) > 0) then
      Inc(FVocalPhraseSeq);
    FVocalLastPhraseIdx := Int64(LGlobalBar div 2);
    FVocalActiveIdx := -1;
  end;

  if not LVocalActive then
  begin
    FVocalActiveIdx := -1;
    Exit;
  end;

  { Anchor singing pitch to current Harmony chord root & chord tones }
  LRootPc := ((FOptions.Tonic mod 12) + 12) mod 12;
  LChordLabel := PitchClassToName(LRootPc);
  if (Length(AFrame) > 1) and (AFrame[1].Action <> caRest) and (Length(AFrame[1].Tones) > 0) then
  begin
    LRootPc := ((AFrame[1].Tones[0].Pitch mod 12) + 12) mod 12;
    LChordLabel := DescribeChordLabel(AFrame[1].Tones);
  end
  else if (Length(AFrame) > 0) and (AFrame[0].Action <> caRest) and (Length(AFrame[0].Tones) > 0) then
  begin
    LRootPc := ((AFrame[0].Tones[0].Pitch mod 12) + 12) mod 12;
    LChordLabel := PitchClassToName(LRootPc);
  end;

  LAct := lmsRest;
  LTargetPitch := 60 + LRootPc;
  LVel := 86;
  LSubCount := 1;
  LSubDelta1 := 0;
  LSubOff := 0;
  LIsLegato := False;
  LIsBend := False;

  if FOptions.LearnedVocalMotifs.Valid and (Length(FOptions.LearnedVocalMotifs.Motifs) > 0) then
  begin
    LIdx := Abs(LMotifSlot) mod Length(FOptions.LearnedVocalMotifs.Motifs);
    LMotif := FOptions.LearnedVocalMotifs.Motifs[LIdx];
    LAct := LMotif.Action[LStepInPhrase];
    LTargetPitch := 60 + LRootPc + LMotif.RelSemitone[LStepInPhrase];
    if LMotif.Accent[LStepInPhrase] > 0 then
      LVel := Max(54, Min(116, LMotif.Accent[LStepInPhrase]))
    else
      LVel := 86;
    LSubCount := LMotif.SubCount[LStepInPhrase];
    LSubDelta1 := LMotif.SubDelta1[LStepInPhrase];
    LSubOff := LMotif.SubOffsetQ[LStepInPhrase];
    LIsLegato := (LMotif.ExprFlags[LStepInPhrase] and CLgfLegato) <> 0;
    LIsBend := (LMotif.ExprFlags[LStepInPhrase] and CLgfBend) <> 0;
  end
  else
  begin
    { Clean chord-anchored singable fallback melody when source had minimal detected vocals }
    case LStepInPhrase of
      0:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc;     LVel := 96; end;
      1:  begin LAct := lmsHold;   LTargetPitch := 60 + LRootPc;     LVel := 92; end;
      2:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 2; LVel := 84; end;
      3:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 4; LVel := 90; end;
      4:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 7; LVel := 98; end;
      5:  begin LAct := lmsHold;   LTargetPitch := 60 + LRootPc + 7; LVel := 94; end;
      6:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 4; LVel := 82; end;
      7:  begin LAct := lmsRest; end;
      8:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 5; LVel := 92; end;
      9:  begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 4; LVel := 86; end;
      10: begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc + 2; LVel := 84; end;
      11: begin LAct := lmsAttack; LTargetPitch := 60 + LRootPc;     LVel := 94; end;
      12: begin LAct := lmsHold;   LTargetPitch := 60 + LRootPc;     LVel := 90; end;
      13: begin LAct := lmsHold;   LTargetPitch := 60 + LRootPc;     LVel := 88; end;
      14, 15: begin LAct := lmsRest; end;
    end;
  end;

  if LAct = lmsRest then
  begin
    FVocalActiveIdx := -1;
    Exit;
  end;

  { Keep vocal melody squarely in natural singing register (E3=52 .. E5=76) }
  while LTargetPitch < 52 do Inc(LTargetPitch, 12);
  while LTargetPitch > 76 do Dec(LTargetPitch, 12);

  { Eliminate harsh semitone clashes against active Harmony chord tones }
  if (Length(AFrame) > 1) and (AFrame[1].Action <> caRest) and (Length(AFrame[1].Tones) > 0) then
  begin
    LShift := 0;
    LBestDist := 99;
    LBestPitch := LTargetPitch;
    for I := 0 to High(AFrame[1].Tones) do
    begin
      LPc := ((AFrame[1].Tones[I].Pitch mod 12) + 12) mod 12;
      LD := (LPc - ((LTargetPitch mod 12) + 12) mod 12 + 12) mod 12;
      if LD > 6 then LD := LD - 12;
      if LD = 0 then begin LBestDist := 0; LBestPitch := LTargetPitch; Break; end;
      if (Abs(LD) = 1) then LShift := 1;
      if Abs(LD) < LBestDist then
      begin
        LBestDist := Abs(LD);
        LBestPitch := LTargetPitch + LD;
      end;
    end;
    if (LBestDist > 0) and (LShift = 1) then
      LTargetPitch := Max(52, Min(76, LBestPitch));
  end;

  if (LAct = lmsHold) and (FVocalActiveIdx >= 0) and (FVocalActiveIdx <= High(FVocalEvents)) and
     (FVocalEvents[FVocalActiveIdx].MidiPitch = LTargetPitch) and
     (FVocalEvents[FVocalActiveIdx].PhraseId = FVocalPhraseSeq) then
  begin
    { Extend sustained vowel continuously into a single held vocal note }
    Inc(FVocalEvents[FVocalActiveIdx].DurationFrames, AStepFrames);
    Exit;
  end;

  if (LStepInBar = 0) or (LVel >= 98) then LStress := 2
  else if (LStepInBar = 4) or (((LStepInBar mod 2) = 0) and (LVel >= 84)) then LStress := 1
  else LStress := 0;

  if (LSubCount >= 2) and (LSubDelta1 <> 0) and (AStepFrames >= 960) then
  begin
    LHalf1 := AStepFrames div 2;
    LHalf2 := AStepFrames - LHalf1;
    EmitVocalNote(AStartFrame, LHalf1, LTargetPitch, LVel, LStepInBar * 0.5, LStress, False, LIsBend);
    EmitVocalNote(AStartFrame + LHalf1, LHalf2, Max(52, Min(76, LTargetPitch + LSubDelta1)),
      Max(48, LVel - 6), LStepInBar * 0.5 + 0.25, 0, True, False);
  end
  else if (LSubOff >= 2) and (AStepFrames >= 960) then
  begin
    LDelay := AStepFrames div 2;
    EmitVocalNote(AStartFrame + LDelay, AStepFrames - LDelay, LTargetPitch, LVel,
      LStepInBar * 0.5 + 0.25, LStress, LIsLegato, LIsBend);
  end
  else
    EmitVocalNote(AStartFrame, AStepFrames, LTargetPitch, LVel, LStepInBar * 0.5, LStress, LIsLegato, LIsBend);
end;

function TInstrumentalMusicStream.StreamAdmittedFrames: Int64;
begin
  if FPerformanceOnly then
    Result := FPerformedFrameCount
  else
    Result := FMusic.AdmittedFrames;
end;

function TInstrumentalMusicStream.StreamSampleRate: Integer;
begin
  if FPerformanceOnly then
    Result := FPerfSampleRate
  else
    Result := FMusic.SampleRate;
end;

constructor TInstrumentalMusicStream.CreatePerformanceOnly(
  const AOptions: TInstrumentalStreamOptions;
  const ASampleRate: Integer; const AProduction: TProductionPlan;
  const APhrase: TPhrasePlan; const ATotalCells: Int64;
  const ADecisionSink: TMusicDecisionSink);
var
  I, J: Integer;
  LMode: TRhythmSubdivisionMode;
begin
  inherited Create;
  FPerformanceOnly := True;
  FPerfSampleRate := Max(8000, ASampleRate);
  FOptions := AOptions;
  if FOptions.DisableLearnedMotifs then
    FOptions.LearnedMotifs := DefaultLearnedMotifBank;
  FProductionPlan := AProduction;
  FPhrasePlan := APhrase;
  FTotalCells := Max(Int64(0), ATotalCells);
  FProdWindowStartBar := 0;
  FProdChapterIndex := 0;
  FProdTotalBars := Max(Int64(1), Int64(Length(FProductionPlan.Bars)));
  FProdChapterLen := Integer(Max(Int64(64), FProdTotalBars));
  FPerformedDecisionSink := ADecisionSink;
  FPerformedCellCount := 0;
  FPerformedFrameCount := 0;
  FPerformedPrevFrame := nil;
  FAppliedBarOrch := -1;
  FCurrentPercKit := pcStandard;
  FCurrentHatAuxSlot := 2;

  SetLength(FRoleNames, 3);
  FRoleNames[0] := 'bass';
  FRoleNames[1] := 'harmony';
  FRoleNames[2] := 'lead';
  for I := 0 to 2 do
  begin
    FCurrentRoleIds[I] := FOptions.PhysicalRoleIds[I];
    FPhysicalRoleDefaultIds[I] := FOptions.PhysicalRoleIds[I];
  end;

  SetLength(FDefinitions, 3);
  for I := 0 to 2 do
  begin
    FDefinitions[I] := Default(TPercussionDefinition);
    FDefinitions[I].Enabled := True;
    case I of
      0: begin FDefinitions[I].Name := 'kick';  FDefinitions[I].Settings := DefaultPercussionSettings(pkKick, FPerfSampleRate); end;
      1: begin FDefinitions[I].Name := 'snare'; FDefinitions[I].Settings := DefaultPercussionSettings(pkSnare, FPerfSampleRate); end;
    else
      begin FDefinitions[I].Name := 'hat';   FDefinitions[I].Settings := DefaultPercussionSettings(pkClosedHat, FPerfSampleRate); end;
    end;
  end;
  SetLength(FDrums, 3);
  FHasLearnedKick := True;
  FHasLearnedSnare := True;
  FHasLearnedHat := True;

  SetLength(FLastPerformedFrame, 6);
  for I := 0 to 5 do
  begin
    FLastPerformedFrame[I].Action := caRest;
    FLastPerformedFrame[I].Tones := nil;
  end;
  FLastBassPitch := -1;
  FLastPlayedBassWasAttack := False;
  FLastPlayedSnareMask := 0;
  FLastLeadPitch := -1;
  FBarAnchorRoot := -1;
  FSharedRoot := -1;
  FBarAnchorMajor := False;
  FLastChordPitches := nil;
  FPendingSubCount := 0;
  FPendingSubIdx := 0;
  FChordReleaseFrame := 0;
  FChordTail := Default(TPendingSubEvent);
  for I := 0 to 2 do
    FPendingSubEvents[I] := Default(TPendingSubEvent);
  for LMode := Low(TRhythmSubdivisionMode) to High(TRhythmSubdivisionMode) do
    FRhythmSubModeCounts[LMode] := 0;
  FLastSubMode := rsmStraight8;
  FLastMeterNumerator := 4;
  FDrumBarCachedIdx := -1;
  FLastRhythmBar := Default(TRhythmBarSolution);

  for I := 0 to 2 do
  begin
    FMaxDrumStepProb[I] := 0.0;
    FMeanDrumStepProb[I] := 0.0;
    FMinDrumStepVel[I] := 1.0;
    FMaxDrumStepVel[I] := 0.0;
    for J := 0 to 7 do
    begin
      FDrumBarStepVel[I, J] := 0;
      FDrumBarStepPitch[I, J] := 0;
      FDrumBarSubVel[I, J] := 0;
      FDrumBarSubPitch[I, J] := 0;
    end;
  end;
  FMaxBassStepProb := 0.0;
  FMaxChordStepProb := 0.0;
  if FOptions.LearnedProduction.Valid and FOptions.LearnedProduction.HasLearnedGroove then
  begin
    for J := 0 to 7 do
    begin
      if FOptions.LearnedProduction.BassStepProb[J] > FMaxBassStepProb then
        FMaxBassStepProb := FOptions.LearnedProduction.BassStepProb[J];
      if FOptions.LearnedProduction.ChordStepProb[J] > FMaxChordStepProb then
        FMaxChordStepProb := FOptions.LearnedProduction.ChordStepProb[J];
      for I := 0 to 2 do
      begin
        FMeanDrumStepProb[I] := FMeanDrumStepProb[I] +
          FOptions.LearnedProduction.DrumStepProb[I, J] * 0.125;
        if FOptions.LearnedProduction.DrumStepProb[I, J] > FMaxDrumStepProb[I] then
          FMaxDrumStepProb[I] := FOptions.LearnedProduction.DrumStepProb[I, J];
        if FOptions.LearnedProduction.DrumStepProb[I, J] > 0.02 then
        begin
          if FOptions.LearnedProduction.DrumStepVel[I, J] < FMinDrumStepVel[I] then
            FMinDrumStepVel[I] := FOptions.LearnedProduction.DrumStepVel[I, J];
          if FOptions.LearnedProduction.DrumStepVel[I, J] > FMaxDrumStepVel[I] then
            FMaxDrumStepVel[I] := FOptions.LearnedProduction.DrumStepVel[I, J];
        end;
      end;
    end;
    for I := 0 to 2 do
      if FMinDrumStepVel[I] > FMaxDrumStepVel[I] then
        FMinDrumStepVel[I] := 0.0;
  end;

  if FOptions.Directions.Enabled or (Length(FOptions.LearnedMotifs.Entrances) > 0) then
  begin
    FOpening := SolveHook(FOptions.LearnedMotifs, FOptions.Directions, FOptions.Seed,
      FOptions.MatchPhraseBacking and not FOptions.DisableLearnedGroove);
    if FOpening.Status <> gnsSolved then FOpening := Default(THookPlan);
  end
  else if FOptions.MatchPhraseBacking and not FOptions.DisableLearnedGroove and
      FOptions.EnableProductionGraph and
      not FOptions.HasVocalTrack and (FOptions.VocalMode <> vmSplit) and
      (Length(FOptions.PhrasePins) = 0) and (Length(FOptions.ProductionPins) = 0) then
  begin
    FOpening := SolveHook(FOptions.LearnedMotifs, FOptions.Directions, FOptions.Seed, True);
    if FOpening.Status <> gnsSolved then FOpening := Default(THookPlan);
  end;
  if FOpening.AutomaticFigure and ((FOpening.Status <> gnsSolved) or
     (FTotalCells < 16 + FOpening.PhraseEnd)) then
    FOpening := Default(THookPlan);

  if (not FOpening.Enabled) and not FOptions.HasVocalTrack and
     (FOptions.VocalMode <> vmSplit) and not FOptions.DisableLearnedGroove and
     not FOptions.DisableLearnedEntries and not FOptions.DisabledParts[1] and
     (Length(FOptions.ProductionPins) = 0) and (Length(FOptions.PhrasePins) = 0) and
     (FProdTotalBars <= Length(FProductionPlan.Bars)) then
    FEntryPlan := SolveEntryPlan(FOptions.LearnedProduction.EntryCues, FProdTotalBars, FOptions.Seed);

  BuildMotifTemplates;
end;

procedure TInstrumentalMusicStream.ReperformLogicalChunk(
  const AChunk: TMusicDecisionChunk; const AProgress: TWorkProgressCallback);
begin
  if (not FPerformanceOnly) or (Length(AChunk.Cells) = 0) then Exit;
  FDecisions := AChunk;
  SetLength(FFrames, Length(AChunk.Cells));
  FCell := 0;
  while (FCell < Length(AChunk.Cells)) or (FPendingSubIdx < FPendingSubCount) or
        (FChordTail.Frames > 0) do
    AdmitProductionCell(AProgress);
end;

procedure ReperformLogicalJournalWithPlans(
  const ALogicalChunks: array of TMusicDecisionChunk;
  const ATotalCells: Int64;
  const ASampleRate: Integer;
  const AOptions: TInstrumentalStreamOptions;
  const AProduction: TProductionPlan;
  const APhrase: TPhrasePlan;
  const ADecisionSink: TMusicDecisionSink;
  const AProgress: TWorkProgressCallback);
var
  LStream: TInstrumentalMusicStream;
  I: Integer;
begin
  if (Length(ALogicalChunks) = 0) or (not Assigned(ADecisionSink)) then Exit;
  LStream := TInstrumentalMusicStream.CreatePerformanceOnly(
    AOptions, ASampleRate, AProduction, APhrase, ATotalCells, ADecisionSink);
  try
    for I := 0 to High(ALogicalChunks) do
      LStream.ReperformLogicalChunk(ALogicalChunks[I], AProgress);
  finally
    LStream.Free;
  end;
end;

end.
