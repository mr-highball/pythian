(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.style.learner;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  pythian.chord,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.instrument.recipe,
  pythian.percussion,
  pythian.instrument.fingerprint,
  pythian.wfc.entrance, pythian.acoustic.profile;

const
  StyleLearnerPolicy = 'pure-pascal-wfc-corpus-style-v1';
  StyleLearnerVersion = 1;

  StyleArcCount = 6;
  StyleTexCount = 19;
  StyleFeelCount = 7;
  StyleFxCount = 7;
  StyleRoleCount = 12;
  StyleDensCount = 4;
  MaximumLearnedMotifs = 12;
  MaximumMotifExamples = 8;
  MaximumReturnLag = 8; { complete, non-overlapping two-bar phrases }
  RiffHarmony = 1;
  RiffLead = 2;
  MaximumLearnedDrumPatterns = 8;
  MaximumLearnedTwoBarPockets = 16;
  MaximumOrchestrationVoices = 24;
  OrchestrationKitCount = 7;
  OrchestrationAuxCount = 7;
  OrchestrationCorpusVersion = 1;

  { Canonical ordinal indices matching TProductionArcKind }
  SL_ARC_INTRO = 0;
  SL_ARC_PULSE = 1;
  SL_ARC_LIFT = 2;
  SL_ARC_PEAK = 3;
  SL_ARC_DROP = 4;
  SL_ARC_RESOLVE = 5;

  { Canonical ordinal indices matching TProductionTextureKind }
  SL_TEX_OPEN_WASH = 0;
  SL_TEX_WARM_POCKET = 1;
  SL_TEX_EIGHTH_DRIVE = 2;
  SL_TEX_OCTAVE_PUMP = 3;
  SL_TEX_CHIME_EIGHTH = 4;
  SL_TEX_ARP16_UP = 5;
  SL_TEX_ARP16_UPDOWN = 6;
  SL_TEX_GATED_PULSE = 7;
  SL_TEX_POWER_RIFF = 8;
  SL_TEX_PALM_CHUG = 9;
  SL_TEX_STRUM_GROOVE = 10;
  SL_TEX_HALFTIME_HEAVY = 11;
  SL_TEX_BLUES_POCKET = 12;
  SL_TEX_CHAMBER_POLY = 13;
  SL_TEX_ARPEGGIO_FLOW = 14;
  SL_TEX_TRIPLET_GROOVE = 15;
  SL_TEX_SYNCOPATED_CHOP = 16;
  SL_TEX_GALLOP_DRIVE = 17;
  SL_TEX_WALTZ_SWAY = 18;

  { Canonical ordinal indices matching TProductionTempoFeelKind (Graph 2 Pass 2) }
  SL_FEEL_STEADY = 0;
  SL_FEEL_HALFTIME = 1;
  SL_FEEL_DOUBLETIME = 2;
  SL_FEEL_PULLBACK = 3;
  SL_FEEL_PUSH = 4;
  SL_FEEL_RITARD = 5;
  SL_FEEL_BREAKDOWN = 6;

  { Canonical ordinal indices matching TProductionFxSpaceKind (Graph 2 Pass 3) }
  SL_FX_DRY_INTIMATE = 0;
  SL_FX_WARM_ROOM = 1;
  SL_FX_KEY_BLOOM = 2;
  SL_FX_DUB_ECHO = 3;
  SL_FX_WIDE_CHORUS = 4;
  SL_FX_CAVERN_WASH = 5;
  SL_FX_GATED_HALL = 6;

  { Canonical ordinal indices matching TPhraseRoleKind }
  SL_ROLE_MOTIF_A = 0;
  SL_ROLE_MOTIF_A_VAR = 1;
  SL_ROLE_MOTIF_B = 2;
  SL_ROLE_CALL_RESP = 3;
  SL_ROLE_ARP_COUNTER = 4;
  SL_ROLE_BREATH = 5;
  SL_ROLE_SOLO_FLURRY = 6;
  SL_ROLE_RIFF_UNISON = 7;
  SL_ROLE_BLUES_VOCAL = 8;
  SL_ROLE_LEARNED_MOTIF = 9;
  SL_ROLE_LEARNED_VAR = 10;
  SL_ROLE_NATIVE_FOLLOW = 11;

  { Canonical ordinal indices matching TPhraseContourDensity }
  SL_DENS_TACET = 0;
  SL_DENS_SPARSE_SING = 1;
  SL_DENS_LYRICAL_HOOK = 2;
  SL_DENS_DRIVING_PEAK = 3;

type
  { Eight aligned chord proposals. Zero is unknown, 1..127 is a proposed
    attack velocity and 128 a tie. Positive silence lives in SilentSteps.
    Pitch and voicing still belong to the generated score. }
  TLearnedChordSteps = array[0..7] of Byte;

  { Real 1-bar (8-step) drum, bass and harmony pattern mined directly
    from the source recording's cleanest high-contrast bars (Kick=0, Snare=1, Hat=2).
    BassSteps[0..7]: 0 = rest, 1..127 = attack vel, 128..254 = sustained hold (vel+128). }
  { The representative that supplied the notes. Other, similar bars may
    contribute weight without changing the representative's source. }
  TLearnedBarSource = record
    SourceId: String;
    SampleRate: Integer;
    FirstFrame, EndFrame: Int64;
  end;

  TLearnedDrumPattern = record
    Example: TLearnedBarSource;
    KitUnknown: Boolean; // pitched evidence only, no local drum or rest proposals
    Steps: array[0..2, 0..7] of Byte; // 0 = no hit identified, 1..127 = velocity
    { Phase D2/D4: Per-step ternary percussion evidence (Ord(TDrumStepEvidence):
      0=unknown, 1=confirmed_rest, 2=ambiguous_candidate, 3=confirmed_attack),
      confidence (0..100), and signed local transient offset in ms (-250..+250). }
    StepEvidence: array[0..2, 0..7] of Byte;
    StepConfidence: array[0..2, 0..7] of Byte;
    StepOffsetMs: array[0..2, 0..7] of SmallInt;
    SilentSteps: Byte; // bit S = positive evidence of silence across the mix
    UnknownSteps: Byte; // no pitch proposal for the cell, distinct from a bass rest
    BassSteps: array[0..7] of Byte;   // Joint Beat-1-aligned bass attack/hold pocket
    HasBassPocket: Boolean;
    ChordSteps: TLearnedChordSteps;
    ChordRestMask: Byte; // bit S = measured harmony rest (caRest), distinct from unknown (0) and SilentSteps
    ChordAttacks: array[0..7] of TChordAttack;  { inseparable from this bar's voicing rhythm }
    ChordReleases: array[0..7] of Byte; // 0 unknown, 1..100 percent into this step
    { Bit S adds a sustain alternative to a quieter repeated attack. }
    BassCarryMask: Byte;
    { Weak low-band support at the retained source step. An attack
      can rest and its weak continuations can stay quiet. }
    BassOptionalMask: Byte;
    IsFill: Boolean;
    Energy01: Double;
    Weight: Double;
    HitCount: Byte;
  end;
  { Phase D5/D6: Measured compositional, harmonic, bass-hold and micro-timing
    tendencies captured directly across source bars and transitions. Consumed
    by Phase F macro-section and phrase WFC passes without genre rules. }
  TLearnedFormTendencies = record
    Valid: Boolean;
    ObservedBars: Integer;
    ObservedTransitions: Integer;
    OpeningSparsity01: Double;     { 0..1 relative sparsity of opening quarter vs body }
    ContrastCadenceBars: Double;   { mean bar run length before arc/texture change }
    DynamicSpread01: Double;       { normalized bar energy spread }
    DropRate01: Double;            { fraction of bars with drop/intro breathing space }
    LiftRate01: Double;            { fraction of bars rising into lift/peak energy }
    ChordChangeRate01: Double;     { fraction of adjacent chord-known bars that change harmony }
    BassHoldRatio01: Double;       { fraction of sounding bass steps held vs re-attacked }
    BassKitOffsetMs: Double;       { mean measured local transient offset in ms across confirmed kit hits }
  end;

  TLearnedDrumPatterns = array of TLearnedDrumPattern;

  { Contiguous two-bar joint rhythm/bass/chord/dynamic/lead pocket captured
    directly from consecutive bars of one source recording BEFORE candidate
    pattern merging or sorting. Strict coordinates prove real adjacency:
    FirstFrame < SplitFrame < EndFrame on a single SourceId and SampleRate. }
  TLearnedTwoBarPocket = record
    SourceId: String;
    SampleRate: Integer;
    FirstFrame: Int64;
    SplitFrame: Int64;
    EndFrame: Int64;
    BarA: TLearnedDrumPattern;
    BarB: TLearnedDrumPattern;
    FromGrooveIdx: SmallInt;
    ToGrooveIdx: SmallInt;
    ChordMoved: Boolean;
    ChordMovementKnown: Boolean;
    LeadActiveA: Byte;
    LeadActiveB: Byte;
    EnergyDelta: Double;
    Weight: Double;
  end;
  TLearnedTwoBarPockets = array of TLearnedTwoBarPocket;

  { Evidence counts are separate from musical weights. For saved styles a
    positive share of the same source window can arrive through both parents.
    Empty arrays mean the aggregate has no complete window history. }
  TLearnedWindowCount = record
    Id: String;
    Observations: Integer;
  end;
  TLearnedWindowCounts = array of TLearnedWindowCount;

  TLearnedProductionCorpus = record
    Valid: Boolean;
    Version: Integer;
    Policy: String;
    SourceBarCount: Integer;
    SourceClipCount: Integer;
    WindowCounts: TLearnedWindowCounts;
    OriginSummary: String;
    ArcWeights: array[0..StyleArcCount - 1] of Double;
    ArcTrans: array[0..StyleArcCount - 1, 0..StyleArcCount - 1] of Double;
    TexWeights: array[0..StyleTexCount - 1] of Double;
    ArcTexCooccur: array[0..StyleArcCount - 1, 0..StyleTexCount - 1] of Double;
    TexTrans: array[0..StyleTexCount - 1, 0..StyleTexCount - 1] of Double;
    AvgBassAttacks: Double;
    AvgChordAttacks: Double;
    AvgChordPolyphony: Double;
    AvgLeadAttacks: Double;
    AvgDrumHits: Double;
    AvgDynamicSpread: Double;
    { Learned per-bar tempo/feel grammar (Graph 2 Pass 2: tempo_feel) }
    HasLearnedTempoFeel: Boolean;
    FeelWeights: array[0..StyleFeelCount - 1] of Double;
    FeelTrans: array[0..StyleFeelCount - 1, 0..StyleFeelCount - 1] of Double;
    ArcFeelCooccur: array[0..StyleArcCount - 1, 0..StyleFeelCount - 1] of Double;
    TexFeelCooccur: array[0..StyleTexCount - 1, 0..StyleFeelCount - 1] of Double;
    TempoSpreadRatio: Double;
    WithinSongTempoSpread: Double; // True intra-song tempo drift (excludes cross-song compilation jumps)
    FeelDwellBars: Double;         // Mean consecutive bars holding the same feel before changing
    ObservedMinTempoRatio: Double;
    ObservedMaxTempoRatio: Double;
    { Universal chord-extension richness & rhythmic sidechain pump measured from source }
    ChordExtensionRatio01: Double; // Fraction of active chord bars containing 4+ tone extended harmony
    SidechainPump01: Double;       // Kick-to-midband rhythmic ducking depth (0..1)
    { Universal downbeat-aligned 8-step rhythmic groove matrix learned directly
      from source bars (Kick=0, Snare=1, Hat=2, Bass, Chord) — zero genre hardcoding }
    HasLearnedGroove: Boolean;
    EntryCues: TEntryCues;
    { Optional fraction of valid bars with a readable cell at each step.
      Older corpora retain their original full-window weighting. }
    HasStepCoverage: Boolean;
    StepCoverage: array[0..7] of Double;
    DrumStepProb: array[0..2, 0..7] of Double;
    DrumSuggestions: array[0..2, 0..7] of Double; // soft donor evidence, separate from measured hits
    DrumStepVel: array[0..2, 0..7] of Double;
    { Per valid bar at each step. Ringing is a subset of measured decays.
      Keep both masses through blends so an unknown contributes neither. }
    HatDecayProb, HatRingProb: array[0..7] of Double;
    BassStepProb: array[0..7] of Double;
    ChordStepProb: array[0..7] of Double;
    DrumGhostProb: array[0..2, 0..7] of Double;
    DrumBarDensity: array[0..2] of Double;
    DrumPatterns: TLearnedDrumPatterns;
    { Adjacent two-bar joint pocket relationships captured before pattern
      merging/sorting, with source coordinates and mapped groove transitions. }
    HasTwoBarPockets: Boolean;
    HasGrooveTrans: Boolean;
    GrooveTrans: array[0..MaximumLearnedDrumPatterns - 1,
                       0..MaximumLearnedDrumPatterns - 1] of Double;
    TwoBarPockets: TLearnedTwoBarPockets;
    { Learned per-bar spatial & FX atmosphere grammar (Graph 2 Pass 3: fx_space) }
    HasLearnedFxSpace: Boolean;
    FxWeights: array[0..StyleFxCount - 1] of Double;
    FxTrans: array[0..StyleFxCount - 1, 0..StyleFxCount - 1] of Double;
    ArcFxCooccur: array[0..StyleArcCount - 1, 0..StyleFxCount - 1] of Double;
    TexFxCooccur: array[0..StyleTexCount - 1, 0..StyleFxCount - 1] of Double;
    ObservedEchoBeatRatio: Double;
    ObservedKeyBloom01: Double;
    ObservedModDepth01: Double;
    { Universal sub-beat phase & meter corpus (12-slot beat phase per band +
      triplet/syncopation/gallop/stop-time rest/meter learned from audio DSP) }
    HasBeatPhase: Boolean;
    BeatPhaseProb: array[0..2, 0..11] of Double;
    LearnedPulseSubdiv: Integer;
    LearnedTripletFeel01: Double;
    LearnedSyncopation01: Double;
    LearnedGallopFeel01: Double;
    LearnedRhythmicRest01: Double;
    LearnedMeterNumerator: Integer;
    LearnedMeterConfidence01: Double;
    { Phase D5/D6: Measured compositional & articulation tendencies for Phase F WFC }
    FormTendencies: TLearnedFormTendencies;
  end;

  TLearnedMotifStepAction = (lmsRest, lmsAttack, lmsHold);

  { Experimental pitch-class agreement in the proposed grid. Zero partners
    leaves all voices independent. Offsets share one anchor across both bars. }
  TSharedRiffStep = record
    Partners: Byte;
    Attacks: Byte;
    Semitones: ShortInt;
  end;
  TSharedRiff = array[0..15] of TSharedRiffStep;

  TMotifReturn = record
    Lag, Role, Shift, Matches, LeadMatches: Integer;
    FirstFrame, EndFrame: Int64;  { same source clock as parent, Lag=0 means unobserved }
  end;

  TLeadStepSet = set of 0..15;

  TLeadContour = record
    { Lead attack estimates from one example, before chord-relative encoding.
      A missing estimate supplies no interval constraint. }
    Known: TLeadStepSet;
    BackingBreaks: TLeadStepSet;  { subset of observed lead attacks }
    BassMatches: TLeadStepSet;    { lead attack matches the sounding bass pitch class }
    Pairs: array[0..15] of TPitchPairCell;
    Pitch: array[0..15] of Byte;
  end;

  { A performance belongs to one occurrence. Its rhythm and relative
    intervals describe where the touches fit, never a second score. }
  TExampleTouchStep = record
    Action: TLearnedMotifStepAction;
    SubCount, SubOffsetQ: Byte;
    SubDelta1, SubDelta2: ShortInt;
    Touches: TLeadTouches;
  end;
  TExampleTouchSteps = array of TExampleTouchStep;

  { An observation from this exact two-bar occurrence, before pooling.
    The split is on the original recording clock. A zero bit outside
    Known is missing evidence. Silent requires positive silence evidence. }
  TMotifBacking = record
    SplitFrame: Int64;
    Known, Silent, BassAttack, BassHold: Word;
    Kit: array[0..2] of Word;
  end;

  TMotifExample = record
    Backing: TMotifBacking;
    TouchSteps: TExampleTouchSteps;  { absent on older banks, otherwise 16 steps }
    Recurrence: TMotifReturn;
    ReplyLink: TReplyLink;
    ReplyLowPercent: Integer;  { low-band RMS relative to surrounding hits, zero when unavailable }
    Lead: TLeadContour;
    SourceId: String;
    SampleRate: Integer;
    FirstFrame: Int64;
    EndFrame: Int64;
  end;

  TLearnedMotifItem = record
    ExampleCount: Integer;
    Examples: array[0..MaximumMotifExamples - 1] of TMotifExample;
    SharedRiff: TSharedRiff;
    Action: array[0..15] of TLearnedMotifStepAction;
    RelSemitone: array[0..15] of SmallInt;
    Accent: array[0..15] of Byte;
    SubCount: array[0..15] of Byte;
    SubOffsetQ: array[0..15] of Byte;
    SubDelta1: array[0..15] of ShortInt;
    SubDelta2: array[0..15] of ShortInt;
    Touches: array[0..15] of TLeadTouches;
    ExprFlags: array[0..15] of Byte;
    ActiveSteps: Byte;
    RestSteps: Byte;
    DistinctPitches: Byte;
    MeanInterval: Double;
    Weight: Double;
    SourceTag: String;
  end;
  TLearnedMotifItems = array of TLearnedMotifItem;

  TKeptEntrance = record
    JobId: String;
    EndStep: Integer;
    Locked: Boolean;
  end;
  TKeptEntrances = array of TKeptEntrance;

  TLearnedMotifBank = record
    Entrances: TKeptEntrances;
    Valid: Boolean;
    Version: Integer;
    Policy: String;
    SourcePhraseCount: Integer;
    WindowCounts: TLearnedWindowCounts;
    OriginSummary: String;
    Motifs: TLearnedMotifItems;
    RoleWeights: array[0..StyleRoleCount - 1] of Double;
    RoleTrans: array[0..StyleRoleCount - 1, 0..StyleRoleCount - 1] of Double;
    DensityWeights: array[0..StyleDensCount - 1] of Double;
    { [v54-LRN-02] Corpus-learned lead phrasing & negative-space statistics }
    MeanPhraseSteps: Double;
    MeanBreathSteps: Double;
    StrongBeatOnsetRatio: Double;
    CadenceToneRatio: Double;
    { [v59] Corpus-learned sub-beat runs, off-beat entries & dynamic contour }
    SubBeatRunRatio: Double;
    OffBeatEntryRatio: Double;
    DynamicContourSpan: Double;
    { [v62] Universal Bass<->Harmony/Lead moving unison riff coupling (0..1) }
    UnisonRiffRatio01: Double;
  end;

  TOrchestrationAuxKind = (
    oakNone,
    oakCowbell,
    oakClave,
    oakShaker,
    oakTambourine,
    oakHandBell,
    oakWoodblock
  );

  TOrchestrationVoiceEntry = record
    InstrumentId: String;
    ObservedWeight: Double;
    AuthoredBoost: Boolean;
    { Class-conditional measured source band timbres ("theirs" accumulated ONLY
      from windows where this instrument matched Bass/Harmony/Lead). Scales
      cleanly to multi-track / multi-hour compilations without beige-mean blur. }
    BassTimbre: TTimbreVector;
    HarmTimbre: TTimbreVector;
    LeadTimbre: TTimbreVector;
  end;
  TOrchestrationVoiceEntries = array of TOrchestrationVoiceEntry;
  TOrchestrationKitRow = array[0..OrchestrationKitCount - 1] of Double;
  TOrchestrationAuxRow = array[0..OrchestrationAuxCount - 1] of Double;

  { Learned & blendable multi-instrument orchestration corpus mined from
    single clips, multi-hour recordings, or saved/blended styles. Captures:
      - Active catalog voice pool (up to 24 instruments from the 104-instrument catalog)
      - Per-role unigram priors (Bass, Harmony, Lead, 7 Percussion Kits, 7 Aux Perc)
      - Simultaneous vertical neighbor co-occurrences (Bass<->Harm, Harm<->Lead,
        Harm<->Kit, Arc<->Lead, Arc/Tex<->Aux)
      - Temporal horizontal section transitions (Bass/Harm/Lead/Kit/Aux) }
  TLearnedOrchestrationCorpus = record
    Valid: Boolean;
    Version: Integer;
    SourceWindowCount: Integer;
    WindowCounts: TLearnedWindowCounts;
    OriginSummary: String;
    Voices: TOrchestrationVoiceEntries;
    BassWeights: array of Double;
    HarmWeights: array of Double;
    LeadWeights: array of Double;
    KitWeights: TOrchestrationKitRow;
    AuxWeights: TOrchestrationAuxRow;
    BassHarmCooccur: array of Double; // N x N flattened [B * N + H]
    HarmLeadCooccur: array of Double; // N x N flattened [H * N + L]
    HarmKitCooccur: array of Double;  // N x 7 flattened [H * 7 + K]
    ArcLeadCooccur: array of Double;  // 6 x N flattened [Arc * N + L]
    ArcAuxCooccur: array[0..StyleArcCount - 1] of TOrchestrationAuxRow;
    TexAuxCooccur: array[0..StyleTexCount - 1] of TOrchestrationAuxRow;
    BassTrans: array of Double;       // N x N flattened
    HarmTrans: array of Double;       // N x N flattened
    LeadTrans: array of Double;       // N x N flattened
    KitTrans: array[0..OrchestrationKitCount - 1] of TOrchestrationKitRow;
    AuxTrans: array[0..OrchestrationAuxCount - 1] of TOrchestrationAuxRow;
  end;

  { Layer 0: Coherent Song Archetype / Sub-Style cluster learned by universally
    segmenting long-form multi-song audio at tempo/timbre/source boundaries so
    distinct songs in a multi-hour recording never blur into one flat transition soup. }
  TLearnedSongArchetype = record
    ArchetypeId: String;
    LabelText: String;
    Weight: Double;
    SegmentCount: Integer;
    BarCount: Integer;
    MedianTempoUs: Integer;
    WithinSongTempoSpread: Double;
    Profile: TAcousticProfile;
    ProductionCorpus: TLearnedProductionCorpus;
    MotifBank: TLearnedMotifBank;
    OrchestrationCorpus: TLearnedOrchestrationCorpus;
  end;
  TLearnedSongArchetypes = array of TLearnedSongArchetype;

  TStyleIntegerArray = array of Integer;
  TStyleDoubleArray = array of Double;

  { Unified learned style package combining Layer 0 Song Archetypes, physical
    acoustics (Timbre), learned Graph 2 bar-level arrangement grammar (ProductionCorpus),
    learned Graph 3 2-bar melodic motif & phrasing grammar (MotifBank), and
    learned Graph 2 multi-instrument orchestration corpus (OrchestrationCorpus). }
  TLearnedStyleGraph = record
    Valid: Boolean;
    DonorLabel: String;
    Profile: TAcousticProfile;
    ProductionCorpus: TLearnedProductionCorpus;
    MotifBank: TLearnedMotifBank;
    OrchestrationCorpus: TLearnedOrchestrationCorpus;
    Archetypes: TLearnedSongArchetypes;
    SelectedArchetypeId: String;
    SelectedArchetypeTempoUs: Integer;
    { Experimental stereo Mid/Side Vocal Separation & dedicated Vocal Track motif bank }
    VocalMode: TVocalSeparationMode;
    HasVocalTrack: Boolean;
    VocalMonoFallback: Boolean;
    VocalPresence01: Double;
    VocalMotifBank: TLearnedMotifBank;
  end;

const
  MaximumSongArchetypes = 6;
  MaximumLearnedWindowCounts = 8192;

function SingleWindowCount(const AId: String; const ACount: Integer): TLearnedWindowCounts;

function DefaultLearnedProductionCorpus: TLearnedProductionCorpus;
function ValidLearnedBarSource(const ASource: TLearnedBarSource): Boolean;
function DrumPatternSimilarity(const A, B: TLearnedDrumPattern): Double;
function ValidAdjacentBarSources(const AFirst, ASecond: TLearnedBarSource): Boolean;
function ValidLearnedTwoBarPocket(const APocket: TLearnedTwoBarPocket): Boolean;
function SameTwoBarPocketSpan(const A, B: TLearnedTwoBarPocket): Boolean;
function TryBuildTwoBarPocketFromPatterns(const ABarA, ABarB: TLearnedDrumPattern;
  const AChordMoved, AChordMovementKnown: Boolean;
  const ALeadActiveA, ALeadActiveB: Byte;
  out APocket: TLearnedTwoBarPocket): Boolean;
procedure RebuildGrooveTransitionsFromPockets(var ACorpus: TLearnedProductionCorpus);
function ValidMotifBacking(const AExample: TMotifExample): Boolean;
function HasObservedKit(const ACorpus: TLearnedProductionCorpus): Boolean;
function DefaultLearnedMotifBank: TLearnedMotifBank;
function DefaultLearnedOrchestrationCorpus: TLearnedOrchestrationCorpus;
function DefaultLearnedSongArchetype: TLearnedSongArchetype;
function DefaultLearnedStyleGraph: TLearnedStyleGraph;
procedure EnrichDrumPossibilities(var ATarget: TLearnedProductionCorpus;
  const ADonor: TLearnedProductionCorpus; const APercent: Integer);
function CopyLearnedProductionCorpus(const ASource: TLearnedProductionCorpus): TLearnedProductionCorpus;
function ExampleTouches(const AItem: TLearnedMotifItem; const AExample: TMotifExample;
  const AStep: Integer): TLeadTouches;
function AddMotifExample(var AItem: TLearnedMotifItem; const AExample: TMotifExample): Boolean;
procedure KeepEntrance(var ABank: TLearnedMotifBank; const AEntry: TKeptEntrance);
function CopyLearnedMotifBank(const ASource: TLearnedMotifBank): TLearnedMotifBank;
function CopyLearnedOrchestrationCorpus(const ASource: TLearnedOrchestrationCorpus): TLearnedOrchestrationCorpus;
function CopyLearnedSongArchetype(const ASource: TLearnedSongArchetype): TLearnedSongArchetype;
function CopyLearnedStyleGraph(const ASource: TLearnedStyleGraph): TLearnedStyleGraph;

function OrchestrationAuxKey(const AKind: TOrchestrationAuxKind): String;
function OrchestrationAuxLabel(const AKind: TOrchestrationAuxKind): String;
function TryParseOrchestrationAux(const AKey: String; out AKind: TOrchestrationAuxKind): Boolean;
function OrchestrationPercToken(const AKit: TPercussionCharacter; const AAux: TOrchestrationAuxKind): String;
function TryParseOrchestrationPercToken(const AToken: String;
  out AKit: TPercussionCharacter; out AAux: TOrchestrationAuxKind): Boolean;
function FindOrchestrationVoiceIndex(const ACorpus: TLearnedOrchestrationCorpus;
  const AInstrumentId: String): Integer;
function ResolveOrchestrationVoiceTimbre(const ACorpus: TLearnedOrchestrationCorpus;
  const AInstrumentId: String; const ARoleIdx: Integer;
  const AFallbackProfile: TAcousticProfile; out AIsConditional: Boolean): TTimbreVector;
procedure ScoreAuxPercussionFromProfile(const AProfile: TAcousticProfile;
  out AProbs: array of Double);
function MakeAuthoredOrchestrationCorpus(const ABassId, AHarmId, ALeadId: String;
  const AKit: TPercussionCharacter;
  const AAux: TOrchestrationAuxKind = oakNone;
  const AOrigin: String = ''): TLearnedOrchestrationCorpus;
function LearnOrchestrationCorpusFromWindows(
  const AProfiles: array of TAcousticProfile;
  const AProductions: array of TLearnedProductionCorpus;
  const AWeights: array of Double;
  const ASourceIndices: array of Integer;
  const AOrigin: String = ''): TLearnedOrchestrationCorpus;
function BlendOrchestrationCorpora(
  const ACorpora: array of TLearnedOrchestrationCorpus;
  const AWeights: array of Double): TLearnedOrchestrationCorpus;
function SummarizeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): String;

function StyleArcTokenAt(const AIndex: Integer): String;
function StyleTexTokenAt(const AIndex: Integer): String;
function StyleFeelTokenAt(const AIndex: Integer): String;
function StyleFxTokenAt(const AIndex: Integer): String;
function StyleRoleTokenAt(const AIndex: Integer): String;
function StyleDensTokenAt(const AIndex: Integer): String;
function FindStyleArcIndex(const AToken: String): Integer;
function FindStyleTexIndex(const AToken: String): Integer;
function FindStyleFeelIndex(const AToken: String): Integer;
function FindStyleFxIndex(const AToken: String): Integer;
function FindStyleRoleIndex(const AToken: String): Integer;
function FindStyleDensIndex(const AToken: String): Integer;

function ProductionKitEligible(const AProfile: TAcousticProfile): Boolean;

{ Computes the universal circular 8-step downbeat shift (0..7) for an extracted
  musical grid by jointly scoring Beat-1 kick/chord/bass anchor, standard 2&4 or
  half-time Beat-3 snare anchor, even-vs-odd metric hierarchy, and anti-phase
  snare penalties across valid bars. Returns 0 when fewer than 2 valid bars or flat. }
function ComputeMusicalGridDownbeatShift(const AGrid: TProposedMusicalGrid;
  const AAllowDrums: Boolean = True): Integer;

{ Mines bar-by-bar Graph 2 macro_arc, texture, tempo_feel & fx_space distributions
  and Markov transition matrices directly from an extracted TProposedMusicalGrid,
  its measured TAcousticProfile, and optional per-bar tempo & FX observations. }
function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String = ''): TLearnedProductionCorpus; overload;
function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer = 0): TLearnedProductionCorpus; overload;
function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer;
  const ABarFx: TBarFxObservations;
  const AWindowRelEnergy: Double = 1.0): TLearnedProductionCorpus; overload;

{ Mines real 2-bar (16-step) chord-relative melodic motifs, phrase-role
  distributions and contour-density statistics directly from a TProposedMusicalGrid.
  Pure Pascal, deterministic, zero ML. }
function LearnMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String = ''): TLearnedMotifBank;
{ Mines a dedicated Vocal motif & phrasing bank from AGrid.VocalCells when
  VocalMode = vmSplit, anchored to active Harmony chord roots while preserving
  vocal breath gaps, dynamics, and sub-beat melisma gestures. }
function LearnVocalMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String = ''): TLearnedMotifBank;

{ Exact weighted multi-corpus blending for Graph 2 (ProductionCorpus), Graph 3
  (MotifBank), and full StyleGraph packages. Supports arbitrary 2..N style donors
  with operator-controlled weights (e.g. 60% Lo-Fi + 40% Stoner Rock). }
function BlendProductionCorpora(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double): TLearnedProductionCorpus;
function BlendProductionCorporaSegmented(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double;
  const ASegmentIds: array of Integer): TLearnedProductionCorpus;
procedure SegmentLongFormWindows(
  const ASourceIndices: array of Integer;
  const AWindowTempoUs: array of Integer;
  const AWindowProfiles: array of TAcousticProfile;
  const AWindowRms: array of Double;
  out ASegmentIds: TStyleIntegerArray;
  out ASegMedianTempoUs: TStyleIntegerArray;
  out ASegMedianRms: TStyleDoubleArray);
function BuildSongArchetypesFromWindows(
  const AProfiles: array of TAcousticProfile;
  const AProductions: array of TLearnedProductionCorpus;
  const AMotifs: array of TLearnedMotifBank;
  const AWeights: array of Double;
  const ASourceIndices: array of Integer;
  const AWindowTempoUs: array of Integer;
  const ASegmentIds: array of Integer;
  const AOriginSummary: String): TLearnedSongArchetypes;
function SelectSongArchetypeForSeed(const AStyle: TLearnedStyleGraph;
  const ASeed: Cardinal; const AExplicitIndex: Integer = -1): TLearnedStyleGraph;
function BlendMotifBanks(const ABanks: array of TLearnedMotifBank;
  const AWeights: array of Double): TLearnedMotifBank;
function BlendStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double;
  const ABlendAcoustics: Boolean = True): TLearnedStyleGraph;
function BlendStyleGraphsDimensional(const ALeft, ARight: TLearnedStyleGraph;
  const ARhythmLeft, ARhythmRight, AMelodyLeft, AMelodyRight,
  AInstLeft, AInstRight, ASoundLeft, ASoundRight, AFormLeft, AFormRight: Double;
  const ABlendAcoustics: Boolean = True;
  const ARhythmDonorScale: Double = 1.0;
  const AMelodyDonorScale: Double = 1.0;
  const ARhythmPrimary: Integer = -1;
  const AMelodyPrimary: Integer = -1): TLearnedStyleGraph;
procedure InheritBlendedLayers(var AArchetype: TLearnedSongArchetype;
  const ABlend: TLearnedStyleGraph);

{ Human-readable ASCII summaries for Graph X-Ray transparency. }
function SummarizeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): String;
function SummarizeLearnedMotifBank(const ABank: TLearnedMotifBank): String;
function SummarizeMotifItem(const AItem: TLearnedMotifItem): String;

implementation

uses
  pythian.audio,
  Math;

const
  CStyleArcTokens: array[0..StyleArcCount - 1] of String = (
    'arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'
  );
  CStyleTexTokens: array[0..StyleTexCount - 1] of String = (
    'tex_open_wash', 'tex_warm_pocket', 'tex_eighth_drive', 'tex_octave_pump',
    'tex_chime_eighth', 'tex_arp16_up', 'tex_arp16_updown', 'tex_gated_pulse',
    'tex_power_riff', 'tex_palm_chug', 'tex_strum_groove', 'tex_halftime_heavy',
    'tex_blues_pocket', 'tex_chamber_poly', 'tex_arpeggio_flow',
    'tex_triplet_groove', 'tex_syncopated_chop', 'tex_gallop_drive', 'tex_waltz_sway'
  );
  CStyleFeelTokens: array[0..StyleFeelCount - 1] of String = (
    'feel_steady', 'feel_halftime', 'feel_doubletime', 'feel_pullback',
    'feel_push', 'feel_ritard', 'feel_breakdown'
  );
  CStyleFxTokens: array[0..StyleFxCount - 1] of String = (
    'fx_dry_intimate', 'fx_warm_room', 'fx_key_bloom', 'fx_dub_echo',
    'fx_wide_chorus', 'fx_cavern_wash', 'fx_gated_hall'
  );
  CStyleRoleTokens: array[0..StyleRoleCount - 1] of String = (
    'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b',
    'phr_call_resp', 'phr_arp_counter', 'phr_breath',
    'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal',
    'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'
  );
  CStyleDensTokens: array[0..StyleDensCount - 1] of String = (
    'cd_tacet', 'cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'
  );

function Clamp01(const AValue: Double): Double;
begin
  if (AValue <= 0.0) or IsNan(AValue) then Result := 0.0
  else if (AValue >= 1.0) or IsInfinite(AValue) then Result := 1.0
  else Result := AValue;
end;

function ValidLearnedBarSource(const ASource: TLearnedBarSource): Boolean;
var
  I: Integer;
begin
  with ASource do
  begin
    Result := (Length(SourceId) = 64) and (SampleRate >= 8000) and (SampleRate <= 192000) and
      (FirstFrame >= 0) and (FirstFrame < EndFrame) and (EndFrame <= 9007199254740991) and
      (EndFrame - FirstFrame <= Int64(SampleRate) * MusicalObservationSeconds);
    if not Result then Exit;
    for I := 1 to 64 do
      if not (SourceId[I] in ['0'..'9', 'a'..'f']) then Exit(False);
  end;
end;

function ObservedBarSource(const AGrid: TProposedMusicalGrid;
  const AStart: Integer): TLearnedBarSource;
var
  I: Integer;
begin
  Result := Default(TLearnedBarSource);
  if (AGrid.SourceId = '') or (AGrid.SourceOffset < 0) or
     (AGrid.SourceFrames <= 0) or (AGrid.SourceOffset > 9007199254740991 - AGrid.SourceFrames) or
     (AStart < 0) or (AStart + 8 >= Length(AGrid.CellOffsets)) then Exit;
  if (AGrid.CellOffsets[AStart] < 0) or
     (AGrid.CellOffsets[AStart + 8] > AGrid.SourceFrames) then Exit;
  for I := AStart to AStart + 7 do
    if AGrid.CellOffsets[I] >= AGrid.CellOffsets[I + 1] then Exit;
  Result.SourceId := AGrid.SourceId;
  Result.SampleRate := AGrid.SampleRate;
  Result.FirstFrame := AGrid.SourceOffset + AGrid.CellOffsets[AStart];
  Result.EndFrame := AGrid.SourceOffset + AGrid.CellOffsets[AStart + 8];
  if not ValidLearnedBarSource(Result) then Result := Default(TLearnedBarSource);
end;

function ValidAdjacentBarSources(const AFirst, ASecond: TLearnedBarSource): Boolean;
begin
  Result := ValidLearnedBarSource(AFirst) and ValidLearnedBarSource(ASecond) and
    (AFirst.SourceId = ASecond.SourceId) and
    (AFirst.SampleRate = ASecond.SampleRate) and
    (AFirst.EndFrame = ASecond.FirstFrame) and
    (ASecond.EndFrame - AFirst.FirstFrame <= Int64(AFirst.SampleRate) * MusicalObservationSeconds);
end;

function ValidLearnedTwoBarPocket(const APocket: TLearnedTwoBarPocket): Boolean;
begin
  Result := ValidAdjacentBarSources(APocket.BarA.Example, APocket.BarB.Example) and
    (APocket.SourceId = APocket.BarA.Example.SourceId) and
    (APocket.SampleRate = APocket.BarA.Example.SampleRate) and
    (APocket.FirstFrame = APocket.BarA.Example.FirstFrame) and
    (APocket.SplitFrame = APocket.BarA.Example.EndFrame) and
    (APocket.SplitFrame = APocket.BarB.Example.FirstFrame) and
    (APocket.EndFrame = APocket.BarB.Example.EndFrame) and
    (APocket.FirstFrame < APocket.SplitFrame) and
    (APocket.SplitFrame < APocket.EndFrame) and
    (APocket.LeadActiveA <= 8) and (APocket.LeadActiveB <= 8) and
    (not IsNan(APocket.Weight)) and (not IsInfinite(APocket.Weight)) and
    (APocket.Weight > 0.0) and
    (not IsNan(APocket.EnergyDelta)) and (not IsInfinite(APocket.EnergyDelta)) and
    (APocket.EnergyDelta >= -1.0001) and (APocket.EnergyDelta <= 1.0001);
end;

function SameTwoBarPocketSpan(const A, B: TLearnedTwoBarPocket): Boolean;
begin
  { Duplicate ancestry occurs when two pockets capture the same bar-boundary
    transition seam on the same recording clock (SplitFrame match or identical
    [FirstFrame..EndFrame] span). Consecutive sliding transitions [0..2] and
    [1..3] share one bar but have distinct SplitFrame seams and remain distinct. }
  Result := (A.SourceId <> '') and (A.SourceId = B.SourceId) and
    (A.SampleRate = B.SampleRate) and
    ((A.SplitFrame = B.SplitFrame) or
     ((A.FirstFrame = B.FirstFrame) and (A.EndFrame = B.EndFrame)));
end;

function TryBuildTwoBarPocketFromPatterns(const ABarA, ABarB: TLearnedDrumPattern;
  const AChordMoved, AChordMovementKnown: Boolean;
  const ALeadActiveA, ALeadActiveB: Byte;
  out APocket: TLearnedTwoBarPocket): Boolean;
begin
  APocket := Default(TLearnedTwoBarPocket);
  if not ValidAdjacentBarSources(ABarA.Example, ABarB.Example) then
    Exit(False);
  APocket.SourceId := ABarA.Example.SourceId;
  APocket.SampleRate := ABarA.Example.SampleRate;
  APocket.FirstFrame := ABarA.Example.FirstFrame;
  APocket.SplitFrame := ABarA.Example.EndFrame;
  APocket.EndFrame := ABarB.Example.EndFrame;
  APocket.BarA := ABarA;
  APocket.BarB := ABarB;
  APocket.FromGrooveIdx := -1;
  APocket.ToGrooveIdx := -1;
  APocket.ChordMoved := AChordMovementKnown and AChordMoved;
  APocket.ChordMovementKnown := AChordMovementKnown;
  APocket.LeadActiveA := Byte(Min(8, Integer(ALeadActiveA)));
  APocket.LeadActiveB := Byte(Min(8, Integer(ALeadActiveB)));
  APocket.EnergyDelta := Max(-1.0, Min(1.0, ABarB.Energy01 - ABarA.Energy01));
  APocket.Weight := Max(0.01, Sqrt(Max(0.01, ABarA.Weight) * Max(0.01, ABarB.Weight)));
  Result := ValidLearnedTwoBarPocket(APocket);
end;

function ValidMotifBacking(const AExample: TMotifExample): Boolean;
var
  LSource: TLearnedBarSource;
  LEvents: Word;
begin
  Result := False;
  with AExample.Backing do
  begin
    LEvents := BassAttack or BassHold or Kit[0] or Kit[1] or Kit[2];
    if SplitFrame = 0 then Exit((Known or Silent or LEvents) = 0);
    if (Known = 0) or ((BassAttack and BassHold) <> 0) or
       ((Silent and LEvents) <> 0) or (((LEvents or Silent) and Known) <> (LEvents or Silent)) then Exit;
    LSource.SourceId := AExample.SourceId;
    LSource.SampleRate := AExample.SampleRate;
    LSource.FirstFrame := AExample.FirstFrame;
    LSource.EndFrame := SplitFrame;
    if not ValidLearnedBarSource(LSource) or (SplitFrame - LSource.FirstFrame < 8) then Exit;
    LSource.FirstFrame := SplitFrame;
    LSource.EndFrame := AExample.EndFrame;
    Result := ValidLearnedBarSource(LSource) and (LSource.EndFrame - SplitFrame >= 8);
  end;
end;

procedure ObserveMotifBacking(const AGrid: TProposedMusicalGrid;
  const AStart: Integer; var AExample: TMotifExample);
var
  LFirst, LSecond: TLearnedBarSource;
  LCell, S, D: Integer;
  LBit: Word;
  LSilent, LBass: Boolean;
begin
  if (Length(AGrid.Drums) <> Length(AGrid.Frames)) or
     (Length(AGrid.Known) <> Length(AGrid.Frames)) then Exit;
  LFirst := ObservedBarSource(AGrid, AStart);
  LSecond := ObservedBarSource(AGrid, AStart + 8);
  if (LFirst.SourceId = '') or (LSecond.SourceId = '') or
     (LFirst.EndFrame <> LSecond.FirstFrame) then Exit;
  with AExample.Backing do
  begin
    SplitFrame := LFirst.EndFrame;
    for S := 0 to 15 do
    begin
      LCell := AStart + S;
      if not AGrid.Known[LCell] or (Length(AGrid.Frames[LCell]) = 0) then Continue;
      LBit := Word(1 shl S);
      LSilent := (LCell < Length(AGrid.PitchOrigins)) and (AGrid.PitchOrigins[LCell] = mppSilence);
      LBass := (AGrid.Frames[LCell][0].Action <> caRest) and
        (Length(AGrid.Frames[LCell][0].Tones) > 0);
      if LSilent then
      begin
        if LBass or (AGrid.Drums[LCell][0] > 0) or (AGrid.Drums[LCell][1] > 0) or
           (AGrid.Drums[LCell][2] > 0) then Continue;
        Silent := Silent or LBit;
      end;
      Known := Known or LBit;
      if LBass then
        case AGrid.Frames[LCell][0].Action of
          caAttack: BassAttack := BassAttack or LBit;
          caHold: BassHold := BassHold or LBit;
        end;
      for D := 0 to 2 do
        if AGrid.Drums[LCell][D] > 0 then Kit[D] := Kit[D] or LBit;
    end;
  end;
  if not ValidMotifBacking(AExample) then AExample.Backing := Default(TMotifBacking);
end;

function HasObservedKit(const ACorpus: TLearnedProductionCorpus): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ACorpus.DrumPatterns) do
    if not ACorpus.DrumPatterns[I].KitUnknown and (ACorpus.DrumPatterns[I].HitCount > 0) then
      Exit(True);
  Result := False;
end;

function DefaultLearnedProductionCorpus: TLearnedProductionCorpus;
begin
  Result := Default(TLearnedProductionCorpus);
  Result.Valid := False;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.ObservedMinTempoRatio := 1.0;
  Result.ObservedMaxTempoRatio := 1.0;
  Result.WithinSongTempoSpread := 0.0;
  Result.FeelDwellBars := 4.0;
  Result.ChordExtensionRatio01 := 0.0;
  Result.SidechainPump01 := 0.0;
  Result.HasLearnedFxSpace := False;
  Result.ObservedEchoBeatRatio := 0.75;
  Result.ObservedKeyBloom01 := 0.0;
  Result.ObservedModDepth01 := 0.0;
  Result.HasBeatPhase := False;
  Result.LearnedPulseSubdiv := 2;
  Result.LearnedTripletFeel01 := 0.0;
  Result.LearnedSyncopation01 := 0.18;
  Result.LearnedGallopFeel01 := 0.0;
  Result.LearnedRhythmicRest01 := 0.15;
  Result.LearnedMeterNumerator := 4;
  Result.LearnedMeterConfidence01 := 0.0;
  Result.DrumPatterns := nil;
  Result.HasTwoBarPockets := False;
  Result.HasGrooveTrans := False;
  Result.TwoBarPockets := nil;
end;

function DefaultLearnedMotifBank: TLearnedMotifBank;
begin
  Result := Default(TLearnedMotifBank);
  Result.Valid := False;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.Motifs := nil;
end;

function DefaultLearnedOrchestrationCorpus: TLearnedOrchestrationCorpus;
begin
  Result := Default(TLearnedOrchestrationCorpus);
  Result.Valid := False;
  Result.Version := OrchestrationCorpusVersion;
  Result.SourceWindowCount := 0;
  Result.Voices := nil;
  Result.BassWeights := nil;
  Result.HarmWeights := nil;
  Result.LeadWeights := nil;
  Result.BassHarmCooccur := nil;
  Result.HarmLeadCooccur := nil;
  Result.HarmKitCooccur := nil;
  Result.ArcLeadCooccur := nil;
  Result.BassTrans := nil;
  Result.HarmTrans := nil;
  Result.LeadTrans := nil;
  Result.KitWeights[Ord(pcRichStudio)] := 1.0;
  Result.AuxWeights[Ord(oakNone)] := 1.0;
end;

function DefaultLearnedSongArchetype: TLearnedSongArchetype;
begin
  Result := Default(TLearnedSongArchetype);
  Result.Weight := 1.0;
  Result.MedianTempoUs := 500000;
  Result.Profile := DefaultAcousticProfile;
  Result.ProductionCorpus := DefaultLearnedProductionCorpus;
  Result.MotifBank := DefaultLearnedMotifBank;
  Result.OrchestrationCorpus := DefaultLearnedOrchestrationCorpus;
end;

function DefaultLearnedStyleGraph: TLearnedStyleGraph;
begin
  Result := Default(TLearnedStyleGraph);
  Result.Valid := False;
  Result.Profile := DefaultAcousticProfile;
  Result.ProductionCorpus := DefaultLearnedProductionCorpus;
  Result.MotifBank := DefaultLearnedMotifBank;
  Result.OrchestrationCorpus := DefaultLearnedOrchestrationCorpus;
  Result.Archetypes := nil;
  Result.SelectedArchetypeId := '';
  Result.SelectedArchetypeTempoUs := 0;
  Result.VocalMode := vmInclude;
  Result.HasVocalTrack := False;
  Result.VocalMonoFallback := False;
  Result.VocalPresence01 := 0.0;
  Result.VocalMotifBank := DefaultLearnedMotifBank;
end;

function CopyLearnedSongArchetype(const ASource: TLearnedSongArchetype): TLearnedSongArchetype;
begin
  Result := ASource;
  Result.ProductionCorpus := CopyLearnedProductionCorpus(ASource.ProductionCorpus);
  Result.MotifBank := CopyLearnedMotifBank(ASource.MotifBank);
  Result.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(ASource.OrchestrationCorpus);
end;

procedure EnrichDrumPossibilities(var ATarget: TLearnedProductionCorpus;
  const ADonor: TLearnedProductionCorpus; const APercent: Integer);
var
  D, S: Integer;
begin
  if (APercent < 0) or (APercent > 100) then
    raise ERangeError.Create('Drum enrichment needs a percentage from 0 to 100');
  if (APercent = 0) or not ATarget.HasLearnedGroove or not ADonor.HasLearnedGroove then Exit;
  for D := 0 to 2 do
    for S := 0 to 7 do
      ATarget.DrumSuggestions[D, S] := Max(ATarget.DrumSuggestions[D, S],
        ADonor.DrumStepProb[D, S] * APercent / 100.0);
end;

function CopyLearnedProductionCorpus(const ASource: TLearnedProductionCorpus): TLearnedProductionCorpus;
begin
  Result := ASource;
  Result.WindowCounts := Copy(ASource.WindowCounts);
  Result.DrumPatterns := Copy(ASource.DrumPatterns);
  Result.TwoBarPockets := Copy(ASource.TwoBarPockets);
end;

procedure KeepEntrance(var ABank: TLearnedMotifBank; const AEntry: TKeptEntrance);
var
  I: Integer;
begin
  if (AEntry.JobId = '') or (Length(AEntry.JobId) > 128) or
     (AEntry.EndStep < 2) or (AEntry.EndStep > 16) then
    raise EArgumentException.Create('Invalid saved entrance origin or step');
  for I := 0 to High(ABank.Entrances) do
    if ABank.Entrances[I].JobId = AEntry.JobId then
    begin
      if ABank.Entrances[I].EndStep <> AEntry.EndStep then
        raise EArgumentException.Create('Inconsistent entrance for the same take');
      if AEntry.Locked and not ABank.Entrances[I].Locked then
      begin
        ABank.Entrances := Copy(ABank.Entrances);
        ABank.Entrances[I].Locked := True;
      end;
      Exit;
    end;
  if Length(ABank.Entrances) >= 64 then
    raise EArgumentException.Create('Style already has 64 saved entrances');
  SetLength(ABank.Entrances, Length(ABank.Entrances) + 1);
  ABank.Entrances[High(ABank.Entrances)] := AEntry;
end;

procedure DetachTouchSteps(var AItem: TLearnedMotifItem);
var
  I: Integer;
begin
  for I := 0 to AItem.ExampleCount - 1 do
    AItem.Examples[I].TouchSteps := Copy(AItem.Examples[I].TouchSteps);
end;

function CopyLearnedMotifBank(const ASource: TLearnedMotifBank): TLearnedMotifBank;
var
  I: Integer;
begin
  Result := ASource;
  Result.WindowCounts := Copy(ASource.WindowCounts);
  Result.Entrances := Copy(ASource.Entrances);
  Result.Motifs := Copy(ASource.Motifs);
  for I := 0 to High(Result.Motifs) do DetachTouchSteps(Result.Motifs[I]);
end;

function CopyLearnedOrchestrationCorpus(const ASource: TLearnedOrchestrationCorpus): TLearnedOrchestrationCorpus;
begin
  Result := ASource;
  Result.WindowCounts := Copy(ASource.WindowCounts);
  Result.Voices := Copy(ASource.Voices);
  Result.BassWeights := Copy(ASource.BassWeights);
  Result.HarmWeights := Copy(ASource.HarmWeights);
  Result.LeadWeights := Copy(ASource.LeadWeights);
  Result.BassHarmCooccur := Copy(ASource.BassHarmCooccur);
  Result.HarmLeadCooccur := Copy(ASource.HarmLeadCooccur);
  Result.HarmKitCooccur := Copy(ASource.HarmKitCooccur);
  Result.ArcLeadCooccur := Copy(ASource.ArcLeadCooccur);
  Result.BassTrans := Copy(ASource.BassTrans);
  Result.HarmTrans := Copy(ASource.HarmTrans);
  Result.LeadTrans := Copy(ASource.LeadTrans);
end;

function CopyLearnedStyleGraph(const ASource: TLearnedStyleGraph): TLearnedStyleGraph;
var
  I: Integer;
begin
  Result := ASource;
  Result.ProductionCorpus := CopyLearnedProductionCorpus(ASource.ProductionCorpus);
  Result.MotifBank := CopyLearnedMotifBank(ASource.MotifBank);
  Result.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(ASource.OrchestrationCorpus);
  Result.VocalMotifBank := CopyLearnedMotifBank(ASource.VocalMotifBank);
  SetLength(Result.Archetypes, Length(ASource.Archetypes));
  for I := 0 to High(ASource.Archetypes) do
    Result.Archetypes[I] := CopyLearnedSongArchetype(ASource.Archetypes[I]);
end;

function StyleArcTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleArcCount) then
    Result := CStyleArcTokens[AIndex]
  else
    Result := CStyleArcTokens[SL_ARC_PULSE];
end;

function StyleTexTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleTexCount) then
    Result := CStyleTexTokens[AIndex]
  else
    Result := CStyleTexTokens[SL_TEX_WARM_POCKET];
end;

function StyleFeelTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleFeelCount) then
    Result := CStyleFeelTokens[AIndex]
  else
    Result := CStyleFeelTokens[SL_FEEL_STEADY];
end;

function StyleFxTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleFxCount) then
    Result := CStyleFxTokens[AIndex]
  else
    Result := CStyleFxTokens[SL_FX_WARM_ROOM];
end;

function StyleRoleTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleRoleCount) then
    Result := CStyleRoleTokens[AIndex]
  else
    Result := CStyleRoleTokens[SL_ROLE_MOTIF_A];
end;

function StyleDensTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleDensCount) then
    Result := CStyleDensTokens[AIndex]
  else
    Result := CStyleDensTokens[SL_DENS_LYRICAL_HOOK];
end;

function FindStyleArcIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleArcCount - 1 do
    if CStyleArcTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleTexIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleTexCount - 1 do
    if CStyleTexTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleFeelIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleFeelCount - 1 do
    if CStyleFeelTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleFxIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleFxCount - 1 do
    if CStyleFxTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleRoleIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleRoleCount - 1 do
    if CStyleRoleTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleDensIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleDensCount - 1 do
    if CStyleDensTokens[I] = AToken then Exit(I);
  Result := -1;
end;

procedure NormalizeVector(var AVec: array of Double);
var
  I: Integer;
  LSum: Double;
begin
  LSum := 0.0;
  for I := 0 to High(AVec) do
  begin
    if (AVec[I] < 0.0) or IsNan(AVec[I]) or IsInfinite(AVec[I]) then
      AVec[I] := 0.0;
    LSum := LSum + AVec[I];
  end;
  if LSum > 1e-9 then
    for I := 0 to High(AVec) do
      AVec[I] := AVec[I] / LSum;
end;

function MedianDouble(const AValues: array of Double; const ACount: Integer): Double;
var
  LTmp: array of Double;
  I, J: Integer;
  LV: Double;
begin
  if ACount <= 0 then Exit(0.0);
  SetLength(LTmp, ACount);
  for I := 0 to ACount - 1 do LTmp[I] := AValues[I];
  for I := 1 to ACount - 1 do
  begin
    LV := LTmp[I];
    J := I - 1;
    while (J >= 0) and (LTmp[J] > LV) do
    begin
      LTmp[J + 1] := LTmp[J];
      Dec(J);
    end;
    LTmp[J + 1] := LV;
  end;
  if (ACount and 1) = 1 then
    Result := LTmp[ACount div 2]
  else
    Result := 0.5 * (LTmp[(ACount div 2) - 1] + LTmp[ACount div 2]);
end;

function ProductionKitEligible(const AProfile: TAcousticProfile): Boolean;
begin
  Result := (not AProfile.Valid) or (AProfile.DrumPresence01 >= 0.20);
end;

function ComputeMusicalGridDownbeatShift(const AGrid: TProposedMusicalGrid;
  const AAllowDrums: Boolean): Integer;
var
  LTotalCells, LBarCount, LValidBars, B, S, P, C, I, LKnownCells: Integer;
  LBarEnergy: Double;
  LFrame: TChordFrame;
  LPrevChordMask, LCurChordMask: Cardinal;
  LKickVelSum, LSnareVelSum, LHatVelSum: array[0..7] of Double;
  LChordChangeSum, LBassAtkSum: array[0..7] of Double;
  LKickVel, LSnareVel, LHatVel, LChordRate, LBassRate, LMetricEnergy: array[0..7] of Double;
  LBarValid: array of Boolean;
  LEvenEnergy, LOddEnergy, LBackbeat, LHalfSnare, LScore, LBestScore, LWorstScore: Double;
  LBestShift: Integer;
begin
  Result := 0;
  LTotalCells := Length(AGrid.Frames);
  LBarCount := LTotalCells div 8;
  if LBarCount < 2 then Exit(0);

  SetLength(LBarValid, LBarCount);
  LValidBars := 0;
  for B := 0 to LBarCount - 1 do
  begin
    LKnownCells := 0;
    LBarEnergy := 0.0;
    for S := 0 to 7 do
    begin
      C := B * 8 + S;
      if (C < Length(AGrid.Known)) and AGrid.Known[C] then
        Inc(LKnownCells);
      LFrame := AGrid.Frames[C];
      if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[0].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[0].Action = caAttack, 1.15, 0.45);
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[1].Tones[0].Velocity / 127.0) *
          Min(3.0, Length(LFrame[1].Tones) * 0.65) *
          IfThen(LFrame[1].Action = caAttack, 1.10, 0.45);
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[2].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[2].Action = caAttack, 1.35, 0.50);
      if AAllowDrums and (C < Length(AGrid.Drums)) then
        for I := 0 to 2 do
          if AGrid.Drums[C][I] > 0 then
            LBarEnergy := LBarEnergy + 0.40 * (AGrid.Drums[C][I] / 127.0);
    end;
    LBarValid[B] := (LKnownCells >= 3) or (LBarEnergy > 0.20);
    if LBarValid[B] then Inc(LValidBars);
  end;

  if LValidBars < 2 then Exit(0);

  for P := 0 to 7 do
  begin
    LKickVelSum[P] := 0.0;
    LSnareVelSum[P] := 0.0;
    LHatVelSum[P] := 0.0;
    LChordChangeSum[P] := 0.0;
    LBassAtkSum[P] := 0.0;
  end;

  LPrevChordMask := 0;
  for B := 0 to LBarCount - 1 do
  begin
    for P := 0 to 7 do
    begin
      C := B * 8 + P;
      LFrame := AGrid.Frames[C];
      LCurChordMask := 0;
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        for I := 0 to High(LFrame[1].Tones) do
          LCurChordMask := LCurChordMask or (Cardinal(1) shl (((LFrame[1].Tones[I].Pitch mod 12) + 12) mod 12));
      end;

      if LBarValid[B] then
      begin
        if (Length(LFrame) > 0) and (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) then
          LBassAtkSum[P] := LBassAtkSum[P] + 1.0;

        if (LCurChordMask <> 0) and (LPrevChordMask <> 0) and (LCurChordMask <> LPrevChordMask) then
          LChordChangeSum[P] := LChordChangeSum[P] + 1.0
        else if (Length(LFrame) > 1) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) then
        begin
          if LPrevChordMask = 0 then
            LChordChangeSum[P] := LChordChangeSum[P] + 0.85
          else
            LChordChangeSum[P] := LChordChangeSum[P] + 0.65;
        end;

        if AAllowDrums and (C < Length(AGrid.Drums)) then
        begin
          if AGrid.Drums[C][0] > 0 then
            LKickVelSum[P] := LKickVelSum[P] + (AGrid.Drums[C][0] / 127.0);
          if AGrid.Drums[C][1] > 0 then
            LSnareVelSum[P] := LSnareVelSum[P] + (AGrid.Drums[C][1] / 127.0);
          if AGrid.Drums[C][2] > 0 then
            LHatVelSum[P] := LHatVelSum[P] + (AGrid.Drums[C][2] / 127.0);
        end;
      end;

      if LCurChordMask <> 0 then
        LPrevChordMask := LCurChordMask;
    end;
  end;

  for P := 0 to 7 do
  begin
    LKickVel[P] := LKickVelSum[P] / LValidBars;
    LSnareVel[P] := LSnareVelSum[P] / LValidBars;
    LHatVel[P] := LHatVelSum[P] / LValidBars;
    LChordRate[P] := LChordChangeSum[P] / LValidBars;
    LBassRate[P] := LBassAtkSum[P] / LValidBars;
    if AAllowDrums then
      LMetricEnergy[P] := LKickVel[P] + LChordRate[P] + 0.40 * LHatVel[P]
    else
      LMetricEnergy[P] := LChordRate[P] + 0.40 * LBassRate[P];
  end;

  LBestShift := 0;
  LBestScore := -1e18;
  LWorstScore := 1e18;
  for S := 0 to 7 do
  begin
    LEvenEnergy := 0.25 * (
      LMetricEnergy[S] +
      LMetricEnergy[(S + 2) mod 8] +
      LMetricEnergy[(S + 4) mod 8] +
      LMetricEnergy[(S + 6) mod 8]);
    LOddEnergy := 0.25 * (
      LMetricEnergy[(S + 1) mod 8] +
      LMetricEnergy[(S + 3) mod 8] +
      LMetricEnergy[(S + 5) mod 8] +
      LMetricEnergy[(S + 7) mod 8]);

    LScore :=
      LKickVel[S] * 1.15 +
      LChordRate[S] * 1.10 +
      LBassRate[S] * 0.45 +
      0.35 * (LEvenEnergy - LOddEnergy);

    if AAllowDrums then
    begin
      LBackbeat := (LSnareVel[(S + 2) mod 8] + LSnareVel[(S + 6) mod 8]) * 0.95;
      LHalfSnare := LSnareVel[(S + 4) mod 8] * 1.55;
      LScore := LScore + Max(LBackbeat, LHalfSnare);
      LScore := LScore - 0.85 * LSnareVel[S] - 0.45 * (
        LSnareVel[(S + 1) mod 8] +
        LSnareVel[(S + 3) mod 8] +
        LSnareVel[(S + 5) mod 8] +
        LSnareVel[(S + 7) mod 8]);
    end;

    if LScore > LBestScore + 1e-9 then
    begin
      LBestScore := LScore;
      LBestShift := S;
    end;
    if LScore < LWorstScore then
      LWorstScore := LScore;
  end;

  if (LBestScore - LWorstScore) <= 1e-6 then
    Exit(0);
  Result := LBestShift;
end;

function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String): TLearnedProductionCorpus;
begin
  Result := LearnProductionCorpusFromGrid(AGrid, AProfile, AOrigin, nil, 0, nil);
end;

function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer): TLearnedProductionCorpus;
begin
  Result := LearnProductionCorpusFromGrid(AGrid, AProfile, AOrigin, ABarTempos, AReferenceTempoUs, nil);
end;

function DrumPatternSimilarity(const A, B: TLearnedDrumPattern): Double;
const
  CBandWeight: array[0..2] of Double = (1.40, 1.30, 0.80);
var
  D, S: Integer;
  LScore, LTotal, LW: Double;
  LA, LB: Byte;

  function ActionKind(const AStep: Byte): Integer;
  begin
    if AStep = 0 then Result := 0
    else if AStep < 128 then Result := 1
    else Result := 2;
  end;

begin
  { The selected bar plays all three parts. Two identical drum lanes
    can accompany opposite chord rhythms. Keep attacks, ties, releases
    and available bass carries distinct both when mining one recording
    and when pooling its analysis windows. Levels may vary between
    performances of the same rhythm. }
  if (A.UnknownSteps <> B.UnknownSteps) or
     (A.KitUnknown <> B.KitUnknown) or (A.SilentSteps <> B.SilentSteps) or
     (A.ChordRestMask <> B.ChordRestMask) or
     (A.HasBassPocket <> B.HasBassPocket) then Exit(0.0);
  if A.HasBassPocket and (A.BassCarryMask <> B.BassCarryMask) then Exit(0.0);
  { Keep silent/drum-tacet bars (0 hits) and genuine sparse breathing bars
    (1..2 hits) strictly distinct from denser groove bars (>= 3 hits) so
    empty-slot agreement cannot silently merge breathing negative space into
    an active beat pattern during mining or pooling. }
  if not A.KitUnknown then
  begin
    LA := 0;
    LB := 0;
    for D := 0 to 2 do
      for S := 0 to 7 do
      begin
        if A.Steps[D, S] > 0 then Inc(LA);
        if B.Steps[D, S] > 0 then Inc(LB);
      end;
    if ((LA = 0) <> (LB = 0)) or ((LA <= 2) <> (LB <= 2)) then Exit(0.0);
  end;
  for S := 0 to 7 do
    if (ActionKind(A.ChordSteps[S]) <> ActionKind(B.ChordSteps[S])) or
       ((A.ChordReleases[S] > 0) <> (B.ChordReleases[S] > 0)) or
       (A.HasBassPocket and (ActionKind(A.BassSteps[S]) <> ActionKind(B.BassSteps[S]))) then
      Exit(0.0);
  LScore := 0.0;
  LTotal := 0.0;
  for D := 0 to 2 do
  begin
    LW := CBandWeight[D];
    for S := 0 to 7 do
    begin
      LA := A.Steps[D, S];
      LB := B.Steps[D, S];
      LTotal := LTotal + LW;
      if (LA = 0) and (LB = 0) then
        LScore := LScore + LW
      else if (LA > 0) and (LB > 0) then
      begin
        if ((LA <= 64) and (LB <= 64)) or ((LA >= 65) and (LB >= 65)) then
          LScore := LScore + LW
        else
          LScore := LScore + LW * 0.58;
      end;
    end;
  end;
  if LTotal > 1e-9 then
    Result := LScore / LTotal
  else
    Result := 0.0;
end;

procedure RebuildGrooveTransitionsFromPockets(var ACorpus: TLearnedProductionCorpus);
var
  I, J, R, C, LPatCount: Integer;
  LFromIdx, LToIdx: SmallInt;
  LRowSum: Double;
  LHasAny: Boolean;
  function MatchPattern(const ABar: TLearnedDrumPattern): SmallInt;
  var
    P: Integer;
    LSim, LBest: Double;
  begin
    Result := -1;
    LBest := 0.72;
    for P := 0 to LPatCount - 1 do
    begin
      if ACorpus.DrumPatterns[P].IsFill <> ABar.IsFill then Continue;
      LSim := DrumPatternSimilarity(ACorpus.DrumPatterns[P], ABar);
      if LSim >= LBest then
      begin
        LBest := LSim;
        Result := SmallInt(P);
      end;
    end;
  end;
begin
  for R := 0 to MaximumLearnedDrumPatterns - 1 do
    for C := 0 to MaximumLearnedDrumPatterns - 1 do
      ACorpus.GrooveTrans[R, C] := 0.0;
  ACorpus.HasGrooveTrans := False;
  LPatCount := Min(MaximumLearnedDrumPatterns, Length(ACorpus.DrumPatterns));

  { Filter out any invalid pocket defensively while mapping valid pockets }
  J := 0;
  LHasAny := False;
  for I := 0 to High(ACorpus.TwoBarPockets) do
  begin
    if not ValidLearnedTwoBarPocket(ACorpus.TwoBarPockets[I]) then Continue;
    LFromIdx := MatchPattern(ACorpus.TwoBarPockets[I].BarA);
    LToIdx := MatchPattern(ACorpus.TwoBarPockets[I].BarB);
    ACorpus.TwoBarPockets[I].FromGrooveIdx := LFromIdx;
    ACorpus.TwoBarPockets[I].ToGrooveIdx := LToIdx;
    if (LFromIdx >= 0) and (LToIdx >= 0) then
    begin
      ACorpus.GrooveTrans[LFromIdx, LToIdx] :=
        ACorpus.GrooveTrans[LFromIdx, LToIdx] + Max(0.01, ACorpus.TwoBarPockets[I].Weight);
      LHasAny := True;
    end;
    if J <> I then
      ACorpus.TwoBarPockets[J] := ACorpus.TwoBarPockets[I];
    Inc(J);
  end;
  SetLength(ACorpus.TwoBarPockets, J);
  ACorpus.HasTwoBarPockets := J > 0;

  if LHasAny then
  begin
    for R := 0 to MaximumLearnedDrumPatterns - 1 do
    begin
      LRowSum := 0.0;
      for C := 0 to MaximumLearnedDrumPatterns - 1 do
        LRowSum := LRowSum + ACorpus.GrooveTrans[R, C];
      if LRowSum > 1e-9 then
        for C := 0 to MaximumLearnedDrumPatterns - 1 do
          ACorpus.GrooveTrans[R, C] := ACorpus.GrooveTrans[R, C] / LRowSum;
    end;
    ACorpus.HasGrooveTrans := True;
  end;
end;

{ Compress whole observed bars, both inside one analysis window and
  when pooling windows. Each lane votes on the location of its events
  and on how many occurred in a bar. A hold, an unobserved step and a
  measured silence are distinct. }
function RepresentativeGrooves(const APool: TLearnedDrumPatterns;
  const AStyleParents: Boolean): TLearnedDrumPatterns;
const
  BarTotal = 8;
type
  TEvent = (geKick, geSnare, geHat, geBassAttack, geBassHold, geCarry,
    geChordAttack, geChordHold, geChordRest, geRelease, geSilence);
  TShape = array[0..BarTotal, TEvent] of Byte;
  TCounts = array[0..BarTotal, TEvent] of Double;
var
  LShapes: array of TShape;
  LKept: array of Boolean;
  LIndices: array[0..MaximumLearnedDrumPatterns - 1] of Integer;
  LWeights: array[0..MaximumLearnedDrumPatterns - 1] of Double;
  I, J, S, LFillCount, LCount, LCoreSlots, LUnknownSlots, LMinUnknown, LMaxUnknown: Integer;
  LCoreCount: array[Boolean] of Integer;
  LCoreMass: array[Boolean] of Double;
  E: TEvent;
  LTotal: Double;
  LSwap: TLearnedDrumPattern;

  procedure AddBar(var ASum: TCounts; const ABar: TShape; const AWeight: Double);
  var
    Step: Integer;
    Kind: TEvent;
  begin
    for Step := 0 to BarTotal do
      for Kind := Low(TEvent) to High(TEvent) do
        ASum[Step, Kind] := ASum[Step, Kind] + AWeight * ABar[Step, Kind];
  end;

  procedure SelectBars(const AFill, AUnknown: Boolean; const ALimit: Integer);
  var
    LRate, LCounts: TCounts;
    LMass, LBest, LError: Double;
    K, N, Step, LBestIndex, LAvailable: Integer;
    Kind: TEvent;
  begin
    if ALimit <= 0 then Exit;
    LRate := Default(TCounts);
    LCounts := Default(TCounts);
    LMass := 0.0;
    LAvailable := 0;
    for N := 0 to High(APool) do
      if (APool[N].IsFill = AFill) and (APool[N].KitUnknown = AUnknown) then
      begin
        Inc(LAvailable);
        LMass := LMass + APool[N].Weight;
        AddBar(LRate, LShapes[N], APool[N].Weight);
      end;
    if LAvailable <= ALimit then
    begin
      for N := 0 to High(APool) do
        if (APool[N].IsFill = AFill) and (APool[N].KitUnknown = AUnknown) then LKept[N] := True;
      Exit;
    end;
    for Step := 0 to BarTotal do
      for Kind := Low(TEvent) to High(TEvent) do
        LRate[Step, Kind] := LRate[Step, Kind] / LMass;
    { At slot K, choose the bar that brings the running counts closest
      to K bars of the pool. The supplied rank breaks exact ties. }
    for K := 1 to ALimit do
    begin
      LBestIndex := -1;
      LBest := 0.0;
      for N := 0 to High(APool) do
        if not LKept[N] and (APool[N].IsFill = AFill) and (APool[N].KitUnknown = AUnknown) then
        begin
          LError := 0.0;
          for Step := 0 to BarTotal do
            for Kind := Low(TEvent) to High(TEvent) do
              LError := LError + Sqr(LCounts[Step, Kind] + LShapes[N][Step, Kind] -
                K * LRate[Step, Kind]);
          if (LBestIndex < 0) or (LError < LBest - 1e-9) then
          begin
            LBestIndex := N;
            LBest := LError;
          end;
        end;
      LKept[LBestIndex] := True;
      AddBar(LCounts, LShapes[LBestIndex], 1.0);
    end;
  end;

  procedure AssignWeight(const AIndex: Integer);
  var
    N, Step, LDistance, LBest, LTies: Integer;
    Kind: TEvent;
    LNearest: array[0..MaximumLearnedDrumPatterns - 1] of Integer;
  begin
    { Count each observation once. Share the weight of a dropped bar
      among its nearest retained rhythms without copying any notes. }
    LBest := MaxInt;
    LTies := 0;
    for N := 0 to LCount - 1 do
      if (APool[LIndices[N]].IsFill = APool[AIndex].IsFill) and
         (APool[LIndices[N]].KitUnknown = APool[AIndex].KitUnknown) then
      begin
        LDistance := 0;
        for Step := 0 to BarTotal do
          for Kind := Low(TEvent) to High(TEvent) do
            Inc(LDistance, Sqr(Integer(LShapes[LIndices[N]][Step, Kind]) - LShapes[AIndex][Step, Kind]));
        if LDistance < LBest then
        begin
          LBest := LDistance;
          LTies := 0;
        end;
        if LDistance = LBest then
        begin
          LNearest[LTies] := N;
          Inc(LTies);
        end;
      end;
    for N := 0 to LTies - 1 do
      LWeights[LNearest[N]] := LWeights[LNearest[N]] + APool[AIndex].Weight / LTies;
  end;

begin
  Result := nil;
  SetLength(LKept, Length(APool));
  if AStyleParents then
  begin
    { A saved style has already reduced its windows. Preserve explicit
      influence ranking and the full capacity for shared variants. }
    for I := 0 to Min(MaximumLearnedDrumPatterns, Length(APool)) - 1 do LKept[I] := True;
  end
  else
  begin
    SetLength(LShapes, Length(APool));
    LFillCount := 0;
    LCoreCount[False] := 0;
    LCoreCount[True] := 0;
    LCoreMass[False] := 0;
    LCoreMass[True] := 0;
    for I := 0 to High(APool) do
      with APool[I] do
      begin
        if IsFill then Inc(LFillCount)
        else
        begin
          Inc(LCoreCount[KitUnknown]);
          LCoreMass[KitUnknown] := LCoreMass[KitUnknown] + Weight;
        end;
        for S := 0 to 7 do
        begin
          LShapes[I][S, geKick] := Ord(Steps[0, S] > 0);
          LShapes[I][S, geSnare] := Ord(Steps[1, S] > 0);
          LShapes[I][S, geHat] := Ord(Steps[2, S] > 0);
          LShapes[I][S, geBassAttack] := Ord(HasBassPocket and (BassSteps[S] in [1..127]));
          LShapes[I][S, geBassHold] := Ord(HasBassPocket and (BassSteps[S] >= 128));
          LShapes[I][S, geCarry] := Ord(HasBassPocket and ((BassCarryMask and (1 shl S)) <> 0));
          LShapes[I][S, geChordAttack] := Ord(ChordSteps[S] in [1..127]);
          LShapes[I][S, geChordHold] := Ord(ChordSteps[S] = 128);
          LShapes[I][S, geChordRest] := Ord((ChordRestMask and (1 shl S)) <> 0);
          LShapes[I][S, geRelease] := Ord(ChordReleases[S] > 0);
          LShapes[I][S, geSilence] := Ord((SilentSteps and (1 shl S)) <> 0);
          for E := Low(TEvent) to High(TEvent) do
            Inc(LShapes[I][BarTotal, E], LShapes[I][S, E]);
        end;
      end;
    LFillCount := Min(2, LFillCount);
    SelectBars(True, False, LFillCount);
    { Quiet windows vote on pitched phrasing without adding zeroes to the
      kit target. Keep each present group and give unused places back. }
    LCoreSlots := Min(MaximumLearnedDrumPatterns - LFillCount, LCoreCount[False] + LCoreCount[True]);
    LUnknownSlots := Round(LCoreSlots * LCoreMass[True] / Max(1e-9, LCoreMass[True] + LCoreMass[False]));
    LMinUnknown := Max(Ord(LCoreCount[True] > 0), LCoreSlots - LCoreCount[False]);
    LMaxUnknown := Min(LCoreCount[True], LCoreSlots - Ord(LCoreCount[False] > 0));
    LUnknownSlots := Max(LMinUnknown, Min(LMaxUnknown, LUnknownSlots));
    SelectBars(False, True, LUnknownSlots);
    SelectBars(False, False, LCoreSlots - LUnknownSlots);
  end;
  LCount := 0;
  for I := 0 to High(APool) do
    if LKept[I] then
    begin
      LIndices[LCount] := I;
      LWeights[LCount] := 0.0;
      Inc(LCount);
    end;
  if not AStyleParents then
    for I := 0 to High(APool) do
      if not LKept[I] then AssignWeight(I);
  SetLength(Result, LCount);
  LTotal := 0;
  for I := 0 to LCount - 1 do
  begin
    Result[I] := APool[LIndices[I]];
    Result[I].Weight := Result[I].Weight + LWeights[I];
    LTotal := LTotal + Result[I].Weight;
  end;
  for I := 0 to LCount - 2 do
    for J := I + 1 to LCount - 1 do
      if Result[J].Weight > Result[I].Weight then
      begin
        LSwap := Result[I];
        Result[I] := Result[J];
        Result[J] := LSwap;
      end;
  if LTotal > 0 then
    for I := 0 to High(Result) do
      Result[I].Weight := Result[I].Weight / LTotal;
end;

function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer;
  const ABarFx: TBarFxObservations;
  const AWindowRelEnergy: Double): TLearnedProductionCorpus;
type
  TBarStats = record
    Valid: Boolean;
    KnownCells: Integer;
    BassAttacks: Integer;
    BassOctaveJumps: Integer;
    ChordAttacks: Integer;
    ChordActiveCells: Integer;
    ChordPolySum: Integer;
    LeadAttacks: Integer;
    LeadActiveCells: Integer;
    DrumHits: Integer;
    DrumVelBar: array[0..2, 0..7] of Byte;
    BassStepBar: array[0..7] of Byte;
    BassCarryMask: Byte;
    HasBassBar: Boolean;
    ChordSteps: TLearnedChordSteps;
    ChordRestMask: Byte;
    ChordMask: Word;
    ChordKnown: Boolean;
    BarPattern: TLearnedDrumPattern;
    HasBarPattern: Boolean;
    HasExtChord: Boolean;
    SnareBackbeatHits: Integer;
    SnareHalfHits: Integer;
    Energy: Double;
    ArcIdx: Integer;
    TexIdx: Integer;
    FeelIdx: Integer;
    FxIdx: Integer;
    HasFx: Boolean;
    TempoRatio: Double;
  end;
  TCandidateDrumPattern = record
    Pattern: TLearnedDrumPattern;
    Score: Double;
  end;
var
  LTotalCells, LBarCount, B, C, S, I, J, K, LPrevBassPitch, LCurBassPitch: Integer;
  LBars: array of TBarStats;
  LEnergies: array of Double;
  LValidBars, LPrevArc, LPrevTex, LPrevFeel, LPrevFx: Integer;
  LTempoObsCount, LTempoBarIdx, LFxObsCount, LFxBarIdx: Integer;
  LMedEnergy, LMinEnergy, LMaxEnergy, LSpread, LDropThresh, LPeakThresh: Double;
  LPolyMean, LRatio, LPrevRatio, LWindowScale, LCrossScale: Double;
  LAllowDrums, LIsAcoustic, LIsRock, LIsSpaciousBlues, LIsCleanPluck, LIsAmbient: Boolean;
  LTrustTempoObs: Boolean;
  LFrame: TChordFrame;
  LSumBass, LSumChord, LSumPoly, LSumLead, LSumDrums: Double;
  LExtChordBars, LChordBarsActive, LFeelRunCount, LFeelRunCur: Integer;
  LWinRatio, LBarTempoR, LPrevTempoR, LHalfR, LDblR, LConf: Double;
  LMinTempoR, LMaxTempoR, LSumTempoR, LSumTempoSq, LMeanTempoR, LVarTempoR: Double;
  LRowSum: Double;
  A, T, F, X, A2, T2, F2, X2, D, LDownbeatShift: Integer;
  LStepDrumCnt: array[0..2, 0..7] of Double;
  LStepDrumVel: array[0..2, 0..7] of Double;
  LStepDrumGhostCnt: array[0..2, 0..7] of Double;
  LBarDrumDensitySum: array[0..2] of Double;
  LStepBassCnt, LStepChordCnt: array[0..7] of Double;
  LStepCount: array[0..7] of Integer;
  LReadCount: Integer;
  LCandPats: array of TCandidateDrumPattern;
  LPat: TLearnedDrumPattern;
  LTmpPat: TCandidateDrumPattern;
  LPatPool: TLearnedDrumPatterns;
  LPocketPool: TLearnedTwoBarPockets;
  LPocket, LTmpPocket: TLearnedTwoBarPocket;
  LPocketDup: Boolean;
  LPatScore, LKnownKitDrumSum, LKnownKitDrumAvg: Double;
  LKnownKitBarCount: Integer;
  LPatMinVel, LPatMaxVel, LLateHits, LLateSnareHits: Integer;
  LPatMerged, LNextDiffSection, LHasPitchedEvidence: Boolean;
  LProfFuzz, LProfGrit, LProfBloom, LProfEcho, LProfSpace, LProfMidW: Double;
  LProfMod, LProfDrums, LProfPunch, LCleanSpaceFactor: Double;
  LMeanWet, LMeanBloom, LMeanEcho, LMeanMod, LMeanSnHall, LMeanGrit: Double;
  LFormOpenSum, LFormBodySum, LFormOffsetSum: Double;
  LFormOpenCnt, LFormBodyCnt, LFormDropCnt, LFormLiftCnt, LFormTransCnt, LFormRunCnt: Integer;
  LFormChordPairs, LFormChordMoves, LFormBassAtks, LFormBassHolds, LFormOffsetCnt: Integer;
  LBarFx: TBarFxObservation;
  LWetC, LBloomC, LModC, LEchoB, LSnHallB, LGritB: Double;
  LDeltaWet, LDeltaBloom, LDeltaEcho, LDeltaMod, LDeltaSnHall, LDeltaGrit: Double;
  LChordAct, LHighEnergy, LBestFxScore: Double;
  LFxScore: array[0..StyleFxCount - 1] of Double;
  LBestFx: Integer;
  function HasPitchObservation(const ACell: Integer): Boolean;
  begin
    Result := (Length(AGrid.Known) = 0) or
      ((ACell < Length(AGrid.Known)) and AGrid.Known[ACell]);
  end;
  procedure LearnBassExpression(var ABar: TBarStats; const AStart: Integer);
  var
    K, P, N, LPeak, LReference, LValue, LVelocity: Integer;
    LLevel: array[0..7] of Integer;
  begin
    { Experimental mixed low-band evidence only affects performance.
      One isolated kick cannot define the reference level for the bar. }
    if not ABar.HasBassBar or (Length(AGrid.LowBandLevels) <> LTotalCells) then Exit;
    N := 0;
    LPeak := 0;
    LReference := 0;
    for K := 0 to 7 do
    begin
      P := AStart + K;
      LLevel[K] := 0;
      if (ABar.BassStepBar[K] = 0) or (P >= Length(AGrid.Known)) or
        not AGrid.Known[P] or ((P < Length(AGrid.BackingBreaks)) and
        AGrid.BackingBreaks[P]) then Continue;
      LValue := AGrid.LowBandLevels[P];
      if (LValue <= 0) or (LValue > 1000000) then Continue;
      LLevel[K] := LValue;
      if ABar.BassStepBar[K] >= 128 then Continue;
      Inc(N);
      LReference := Max(LReference, Min(LPeak, LValue));
      LPeak := Max(LPeak, LValue);
    end;
    if (N < 3) or (LReference <= 0) then Exit;
    for K := 0 to 7 do
    begin
      LValue := LLevel[K];
      if (LValue = 0) or (ABar.BassStepBar[K] >= 128) then Continue;
      LVelocity := ABar.BassStepBar[K];
      ABar.BassStepBar[K] := Byte(Max(1, Min(127, Round(LVelocity *
        Max(0.40, Min(1.14, LValue / LReference))))));
      { Below -2 dB, with no clear rise from the previous sounding cell,
        a repeated pitch may be decay. The rhythm graph resolves it. }
      P := AStart + K;
      if (K > 0) and (LValue < 0.79 * LReference) and
        (LValue <= 1.12 * LLevel[K - 1]) and
        (AGrid.Frames[P][0].Tones[0].Pitch = AGrid.Frames[P - 1][0].Tones[0].Pitch) then
        ABar.BassCarryMask := ABar.BassCarryMask or (1 shl K);
    end;
  end;
begin
  Result := DefaultLearnedProductionCorpus;
  LTotalCells := Length(AGrid.Frames);
  if LTotalCells < 8 then Exit;

  if (AReferenceTempoUs > 0) and (AGrid.TempoMicroseconds > 0) then
    LWinRatio := Max(0.78, Min(1.22, ToFloat64(AReferenceTempoUs) / ToFloat64(AGrid.TempoMicroseconds)))
  else
    LWinRatio := 1.0;

  LAllowDrums := ProductionKitEligible(AProfile);
  LIsAcoustic := AProfile.Valid and
    ((AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]) or
     ((AProfile.HarmonicPurity01 >= 0.72) and (AProfile.DrumPresence01 < 0.22)));
  LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50) and
    (AProfile.SubBeatDrive01 < 0.25) and (AProfile.Punch01 < 0.42);
  LIsCleanPluck := AProfile.Valid and (AProfile.TimbreFamily = atfCleanPlucked);
  LIsAmbient := AProfile.Valid and (AProfile.TimbreFamily = atfAmbientWash);

  { Align bar iteration natively into Beat-1 coordinates upfront so snare
    backbeat/half-time counts, DrumStepProb, BassStepProb, and ChordStepProb
    all share one universal metric frame across clips & windows. }
  LDownbeatShift := ComputeMusicalGridDownbeatShift(AGrid, LAllowDrums);
  LBarCount := (LTotalCells - LDownbeatShift) div 8;
  if LBarCount < 1 then
  begin
    LDownbeatShift := 0;
    LBarCount := LTotalCells div 8;
  end;
  if LBarCount < 1 then Exit;

  SetLength(LBars, LBarCount);
  SetLength(LEnergies, LBarCount);
  LValidBars := 0;
  LMinEnergy := 1e9;
  LMaxEnergy := 0.0;
  for D := 0 to 2 do
    LBarDrumDensitySum[D] := 0.0;
  for S := 0 to 7 do
  begin
    LStepCount[S] := 0;
    LStepBassCnt[S] := 0.0;
    LStepChordCnt[S] := 0.0;
    for D := 0 to 2 do
    begin
      LStepDrumCnt[D, S] := 0.0;
      LStepDrumVel[D, S] := 0.0;
      LStepDrumGhostCnt[D, S] := 0.0;
    end;
  end;

  for B := 0 to LBarCount - 1 do
  begin
    LBars[B] := Default(TBarStats);
    LPrevBassPitch := -1;
    for S := 0 to 7 do
    begin
      C := LDownbeatShift + B * 8 + S;
      if (C < Length(AGrid.Known)) and AGrid.Known[C] then
        Inc(LBars[B].KnownCells);
      if HasPitchObservation(C) then LFrame := AGrid.Frames[C]
      else
      begin
        LFrame := nil;
        LPrevBassPitch := -1;
      end;
      // Role 0: Bass
      if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
      begin
        LCurBassPitch := LFrame[0].Tones[0].Pitch;
        if LFrame[0].Action = caAttack then
        begin
          Inc(LBars[B].BassAttacks);
          if (LPrevBassPitch >= 0) and (Abs(LCurBassPitch - LPrevBassPitch) >= 10) then
            Inc(LBars[B].BassOctaveJumps);
        end;
        LPrevBassPitch := LCurBassPitch;
        LBars[B].Energy := LBars[B].Energy + (LFrame[0].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[0].Action = caAttack, 1.15, 0.45);
      end;
      // Role 1: Harmony / Chords
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        Inc(LBars[B].ChordActiveCells);
        Inc(LBars[B].ChordPolySum, Length(LFrame[1].Tones));
        LBars[B].ChordKnown := True;
        for I := 0 to High(LFrame[1].Tones) do
          LBars[B].ChordMask := LBars[B].ChordMask or Word(1 shl (LFrame[1].Tones[I].Pitch mod 12));
        if Length(LFrame[1].Tones) >= 4 then
          LBars[B].HasExtChord := True;
        if LFrame[1].Action = caAttack then
          Inc(LBars[B].ChordAttacks);
        LBars[B].Energy := LBars[B].Energy +
          (LFrame[1].Tones[0].Velocity / 127.0) * Min(3.0, Length(LFrame[1].Tones) * 0.65) *
          IfThen(LFrame[1].Action = caAttack, 1.10, 0.45);
      end;
      // Role 2: Lead
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
      begin
        Inc(LBars[B].LeadActiveCells);
        if LFrame[2].Action = caAttack then
          Inc(LBars[B].LeadAttacks);
        LBars[B].Energy := LBars[B].Energy +
          (LFrame[2].Tones[0].Velocity / 127.0) * IfThen(LFrame[2].Action = caAttack, 1.35, 0.50);
      end;
      // Drums (gated by physical DrumPresence01 so solo piano hammers never count as drums!)
      if LAllowDrums and (C < Length(AGrid.Drums)) then
      begin
        for I := 0 to 2 do
          if AGrid.Drums[C][I] > 0 then
          begin
            Inc(LBars[B].DrumHits);
            if I = 1 then
            begin
              if (S = 2) or (S = 6) then Inc(LBars[B].SnareBackbeatHits)
              else if S = 4 then Inc(LBars[B].SnareHalfHits);
            end;
            LBars[B].Energy := LBars[B].Energy + 0.40 * (AGrid.Drums[C][I] / 127.0);
          end;
      end;
    end;

    if (LBars[B].KnownCells >= 3) or (LBars[B].Energy > 0.20) then
    begin
      LBars[B].Valid := True;
      LEnergies[LValidBars] := LBars[B].Energy;
      Inc(LValidBars);
      if LBars[B].Energy < LMinEnergy then LMinEnergy := LBars[B].Energy;
      if LBars[B].Energy > LMaxEnergy then LMaxEnergy := LBars[B].Energy;
      { Accumulate universal 8-step Beat-1-aligned groove counts across valid bars }
      for S := 0 to 7 do
      begin
        C := LDownbeatShift + B * 8 + S;
        if HasPitchObservation(C) then
        begin
          Inc(LStepCount[S]);
          LFrame := AGrid.Frames[C];
        end
        else LFrame := nil;
        if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
        begin
          LBars[B].HasBassBar := True;
          if LFrame[0].Action = caAttack then
          begin
            LStepBassCnt[S] := LStepBassCnt[S] + 1.0;
            LBars[B].BassStepBar[S] := Byte(Max(1, Min(127, LFrame[0].Tones[0].Velocity)));
          end
          else
            LBars[B].BassStepBar[S] := Byte(128 + Max(1, Min(126, LFrame[0].Tones[0].Velocity)));
        end;
        if (Length(LFrame) > 1) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) then
          LStepChordCnt[S] := LStepChordCnt[S] + 1.0;
        if (C < Length(AGrid.Known)) and AGrid.Known[C] and
           (Length(LFrame) > 1) and
           ((C >= Length(AGrid.PitchOrigins)) or (AGrid.PitchOrigins[C] <> mppSilence)) then
        begin
          if LFrame[1].Action = caRest then
            LBars[B].ChordRestMask := LBars[B].ChordRestMask or (1 shl S)
          else if Length(LFrame[1].Tones) > 0 then
            case LFrame[1].Action of
              caHold: LBars[B].ChordSteps[S] := 128;
              caAttack:
                for I := 0 to High(LFrame[1].Tones) do
                  LBars[B].ChordSteps[S] := Max(LBars[B].ChordSteps[S],
                    Min(127, LFrame[1].Tones[I].Velocity));
            end;
        end;
        if LAllowDrums and (C < Length(AGrid.Drums)) then
          for D := 0 to 2 do
            if AGrid.Drums[C][D] > 0 then
            begin
              LStepDrumCnt[D, S] := LStepDrumCnt[D, S] + 1.0;
              if (D = 2) and (Length(AGrid.HatDecays) = LTotalCells) and
                 (AGrid.HatDecays[C] <> hdUnknown) and
                 (C < Length(AGrid.Known)) and AGrid.Known[C] then
              begin
                Result.HatDecayProb[S] := Result.HatDecayProb[S] + 1;
                if AGrid.HatDecays[C] = hdRinging then
                  Result.HatRingProb[S] := Result.HatRingProb[S] + 1;
              end;
              LStepDrumVel[D, S] := LStepDrumVel[D, S] + AGrid.Drums[C][D] / 127.0;
              if AGrid.Drums[C][D] <= 64 then
                LStepDrumGhostCnt[D, S] := LStepDrumGhostCnt[D, S] + 1.0;
              LBarDrumDensitySum[D] := LBarDrumDensitySum[D] + 1.0;
              LBars[B].DrumVelBar[D, S] := Byte(Min(127, AGrid.Drums[C][D]));
            end;
      end;
      LearnBassExpression(LBars[B], LDownbeatShift + B * 8);
    end;
  end;

  if LValidBars < 1 then Exit;

  LWindowScale := Max(0.45, Min(1.65, AWindowRelEnergy));
  if IsNan(LWindowScale) or IsInfinite(LWindowScale) then LWindowScale := 1.0;
  if Abs(LWindowScale - 1.0) >= 0.04 then
    LCrossScale := LWindowScale
  else
    LCrossScale := 1.0;

  LMedEnergy := Max(0.5, MedianDouble(LEnergies, LValidBars));
  LSpread := Max((LMaxEnergy - LMinEnergy) / Max(0.5, LMedEnergy),
    Abs(LWindowScale - 1.0) * 1.4);
  if (LValidBars >= 4) and (LSpread >= 0.22) then
  begin
    LDropThresh := Min(0.84, Max(0.72, 1.0 - Max(0.16, LSpread * 0.34)));
    LPeakThresh := Max(1.14, Min(1.24, 1.0 + Max(0.14, LSpread * 0.32)));
  end
  else
  begin
    LDropThresh := 0.72;
    LPeakThresh := 1.24;
  end;
  LSumBass := 0.0;
  LSumChord := 0.0;
  LSumPoly := 0.0;
  LSumLead := 0.0;
  LSumDrums := 0.0;
  LPrevArc := -1;
  LPrevTex := -1;
  LPrevFeel := -1;
  LPrevFx := -1;
  LPrevRatio := 1.0;
  LPrevTempoR := 0.0;
  LExtChordBars := 0;
  LChordBarsActive := 0;
  LFeelRunCount := 0;
  LFeelRunCur := 0;
  LTempoObsCount := 0;
  LMinTempoR := 1.0;
  LMaxTempoR := 1.0;
  LSumTempoR := 0.0;
  LSumTempoSq := 0.0;

  { Pre-pass over valid Bar-FX observations to compute universal clip means for
    bar-relative contrast scoring alongside absolute physical thresholds. }
  LFxObsCount := 0;
  LMeanWet := 0.0;
  LMeanBloom := 0.0;
  LMeanEcho := 0.0;
  LMeanMod := 0.0;
  LMeanSnHall := 0.0;
  LMeanGrit := 0.0;
  if Length(ABarFx) > 0 then
  begin
    for B := 0 to LBarCount - 1 do
    begin
      if not LBars[B].Valid then Continue;
      LFxBarIdx := B + Ord((LDownbeatShift >= 5) and (B + 1 <= High(ABarFx)));
      if (LFxBarIdx <= High(ABarFx)) and (ABarFx[LFxBarIdx].Confidence >= 0.15) then
      begin
        LBarFx := ABarFx[LFxBarIdx];
        LMeanWet := LMeanWet + Clamp01(LBarFx.WetTail01);
        LMeanBloom := LMeanBloom + Clamp01(LBarFx.KeyBloom01);
        LMeanEcho := LMeanEcho + Clamp01(LBarFx.EchoReturn01);
        LMeanMod := LMeanMod + Clamp01(LBarFx.StereoMod01);
        LMeanSnHall := LMeanSnHall + Clamp01(LBarFx.SnareHall01);
        LMeanGrit := LMeanGrit + Clamp01(LBarFx.Grit01);
        Inc(LFxObsCount);
      end;
    end;
    if LFxObsCount > 0 then
    begin
      LMeanWet := LMeanWet / LFxObsCount;
      LMeanBloom := LMeanBloom / LFxObsCount;
      LMeanEcho := LMeanEcho / LFxObsCount;
      LMeanMod := LMeanMod / LFxObsCount;
      LMeanSnHall := LMeanSnHall / LFxObsCount;
      LMeanGrit := LMeanGrit / LFxObsCount;
    end;
  end;

  if AProfile.Valid then
  begin
    LProfFuzz := Clamp01(AProfile.GuitarFuzz01);
    LProfGrit := Clamp01(AProfile.Grit01);
    LProfBloom := Clamp01(AProfile.KeyDownBloom01);
    LProfEcho := Clamp01(AProfile.EchoStrength01);
    LProfSpace := Clamp01(Max(AProfile.SpaceTail01, AProfile.MidSpaceTail01));
    LProfMidW := Clamp01(AProfile.MidStereoWidth01);
    LProfMod := Clamp01(AProfile.ModulationDepth01);
    LProfDrums := Clamp01(AProfile.DrumPresence01);
    LProfPunch := Clamp01(AProfile.Punch01);
  end
  else
  begin
    LProfFuzz := 0.0;
    LProfGrit := LMeanGrit;
    LProfBloom := LMeanBloom;
    LProfEcho := LMeanEcho;
    LProfSpace := LMeanWet;
    LProfMidW := LMeanMod;
    LProfMod := LMeanMod;
    LProfDrums := 0.45;
    LProfPunch := 0.45;
  end;
  { Physical fuzz/distortion-wall guard: sustained distortion inflates raw mid-band
    envelope tails without true clean reverb space. }
  LCleanSpaceFactor := Clamp01(1.0 - Max(LProfFuzz * 1.65, Max(0.0, LProfGrit - 0.38) * 1.45));

  for B := 0 to LBarCount - 1 do
  begin
    if not LBars[B].Valid then Continue;
    LRatio := (LBars[B].Energy / LMedEnergy) * LCrossScale;
    if LBars[B].ChordActiveCells > 0 then
      LPolyMean := LBars[B].ChordPolySum / LBars[B].ChordActiveCells
    else
      LPolyMean := 0.0;

    // 1) Classify observed bar-level Macro Arc directly from clip-relative dynamic contour
    if (B = 0) and (LRatio < 0.94) then
      LBars[B].ArcIdx := SL_ARC_INTRO
    else if (B = LBarCount - 1) and (LRatio < 0.98) then
      LBars[B].ArcIdx := SL_ARC_RESOLVE
    else if LRatio < LDropThresh then
      LBars[B].ArcIdx := SL_ARC_DROP
    else if LRatio >= LPeakThresh then
      LBars[B].ArcIdx := SL_ARC_PEAK
    else if (LPrevArc >= 0) and (LRatio > LPrevRatio * 1.09) and (LRatio >= 0.92) then
      LBars[B].ArcIdx := SL_ARC_LIFT
    else
      LBars[B].ArcIdx := SL_ARC_PULSE;

    // 2) Classify observed bar-level Texture directly from measured note behavior + physical acoustics
    if AProfile.Valid and (AProfile.MeterNumerator in [3, 5, 6, 7]) and
       (AProfile.MeterConfidence01 >= 0.45) and
       (LBars[B].ArcIdx <> SL_ARC_DROP) and (LRatio >= 0.72) then
    begin
      if (AProfile.MeterNumerator = 6) and (AProfile.TripletFeel01 >= 0.45) and
         ((LBars[B].ArcIdx in [SL_ARC_PEAK, SL_ARC_LIFT]) or (LBars[B].BassAttacks >= 4)) then
        LBars[B].TexIdx := SL_TEX_TRIPLET_GROOVE
      else
        LBars[B].TexIdx := SL_TEX_WALTZ_SWAY;
    end
    else if AProfile.Valid and ((AProfile.PulseSubdivision in [3, 6]) or (AProfile.TripletFeel01 >= 0.48)) and
            (LBars[B].ArcIdx <> SL_ARC_DROP) and (LRatio >= 0.72) and
            ((LBars[B].BassAttacks >= 2) or (LBars[B].ChordAttacks >= 2) or (LBars[B].DrumHits >= 3)) then
    begin
      if (LBars[B].ArcIdx = SL_ARC_INTRO) and (LRatio < 0.85) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else
        LBars[B].TexIdx := SL_TEX_TRIPLET_GROOVE;
    end
    else if AProfile.Valid and (AProfile.GallopFeel01 >= 0.46) and (AProfile.TripletFeel01 < 0.40) and
            (LBars[B].ArcIdx <> SL_ARC_DROP) and (LRatio >= 0.74) and
            ((LBars[B].BassAttacks >= 2) or (LBars[B].ChordAttacks >= 2) or (LBars[B].DrumHits >= 3)) then
    begin
      LBars[B].TexIdx := SL_TEX_GALLOP_DRIVE;
    end
    else if AProfile.Valid and (AProfile.Syncopation01 >= 0.58) and
            (AProfile.RhythmicRest01 >= 0.36) and
            ((LProfFuzz < 0.45) or (AProfile.RhythmicRest01 >= 0.52)) and
            (LBars[B].ArcIdx <> SL_ARC_DROP) and (LRatio >= 0.72) then
    begin
      LBars[B].TexIdx := SL_TEX_SYNCOPATED_CHOP;
    end
    else if LIsAcoustic then
    begin
      if (LBars[B].ChordAttacks + LBars[B].LeadAttacks >= 7) and (LPolyMean <= 2.35) then
        LBars[B].TexIdx := SL_TEX_ARPEGGIO_FLOW
      else if (LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO]) and (LBars[B].ChordAttacks <= 1) and (LBars[B].LeadAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else
        LBars[B].TexIdx := SL_TEX_CHAMBER_POLY;
    end
    else if LIsSpaciousBlues then
    begin
      if (LBars[B].ArcIdx = SL_ARC_DROP) or (LRatio < 0.78) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else if (LBars[B].ArcIdx = SL_ARC_PEAK) and (LBars[B].ChordAttacks >= 3) then
        LBars[B].TexIdx := SL_TEX_POWER_RIFF
      else if (LBars[B].ChordActiveCells >= 5) and (LBars[B].ChordAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_HALFTIME_HEAVY
      else
        LBars[B].TexIdx := SL_TEX_BLUES_POCKET;
    end
    else if LIsRock then
    begin
      if (LBars[B].ArcIdx = SL_ARC_DROP) and (LRatio < 0.72) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else if (LBars[B].BassAttacks >= 5) and (LBars[B].ChordAttacks >= 4) and
              ((AProfile.BassPulse01 >= 0.28) or (AProfile.SubBeatDrive01 >= 0.22)) then
        LBars[B].TexIdx := SL_TEX_PALM_CHUG
      else if (LBars[B].ChordActiveCells >= 5) and (LBars[B].ChordAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_HALFTIME_HEAVY
      else if (LBars[B].BassAttacks >= 3) or (LBars[B].ChordAttacks >= 3) then
        LBars[B].TexIdx := SL_TEX_POWER_RIFF
      else
        LBars[B].TexIdx := SL_TEX_BLUES_POCKET;
    end
    else if LIsCleanPluck then
    begin
      if LBars[B].ChordAttacks >= 3 then
        LBars[B].TexIdx := SL_TEX_STRUM_GROOVE
      else if (LBars[B].LeadAttacks >= 4) and (AProfile.Brightness01 >= 0.16) then
        LBars[B].TexIdx := SL_TEX_CHIME_EIGHTH
      else if LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO] then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else
        LBars[B].TexIdx := SL_TEX_WARM_POCKET;
    end
    else if LIsAmbient then
    begin
      if LBars[B].LeadAttacks >= 5 then
        LBars[B].TexIdx := SL_TEX_ARPEGGIO_FLOW
      else if LRatio >= 1.10 then
        LBars[B].TexIdx := SL_TEX_WARM_POCKET
      else
        LBars[B].TexIdx := SL_TEX_OPEN_WASH;
    end
    else
    begin
      // Electronic / Synth / Lo-Fi beat continuum driven by observed bass/chord/lead motion.
      // Gate 16th-note arp classification on genuine articulated pluck/transient pulse
      // rather than soft sustained whole-bar pads with low-end sub-beat sidechain drive.
      if AProfile.Valid and
         ((AProfile.PulseSubdivision >= 4) or (AProfile.SubBeatDrive01 >= 0.52) or
          ((AProfile.SixteenthCoherence >= 10.0) and (AProfile.SubBeatDrive01 >= 0.42))) and
         not ((AProfile.AttackSoftness01 > 0.68) and (AProfile.Pluckiness01 < 0.22) and
              (AProfile.HatSubdiv16th01 < 0.12) and (LBars[B].ChordAttacks <= 2)) then
      begin
        if (LBars[B].ArcIdx = SL_ARC_DROP) and (LRatio < 0.75) then
          LBars[B].TexIdx := SL_TEX_OPEN_WASH
        else if (LBars[B].ArcIdx = SL_ARC_PEAK) and (LBars[B].LeadAttacks >= 4) then
          LBars[B].TexIdx := SL_TEX_ARP16_UPDOWN
        else if (LBars[B].LeadAttacks >= 3) or (LRatio >= 1.05) then
          LBars[B].TexIdx := SL_TEX_ARP16_UP
        else if LBars[B].BassOctaveJumps >= 2 then
          LBars[B].TexIdx := SL_TEX_OCTAVE_PUMP
        else if (LBars[B].BassAttacks >= 5) and
                ((not AProfile.Valid) or (AProfile.BassPulse01 >= 0.24) or
                 (AProfile.SubBeatDrive01 >= 0.28) or (AProfile.BassEighthCoherence >= 3.5)) then
          LBars[B].TexIdx := SL_TEX_EIGHTH_DRIVE
        else
          LBars[B].TexIdx := SL_TEX_GATED_PULSE;
      end
      else
      begin
        if (LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO]) or (LRatio < 0.78) or
           (AProfile.Valid and (AProfile.AttackSoftness01 >= 0.75) and
            (AProfile.SpaceTail01 >= 0.65) and (LBars[B].ChordAttacks <= 2) and
            (LBars[B].DrumHits <= 4)) then
          LBars[B].TexIdx := SL_TEX_OPEN_WASH
        else if LBars[B].BassOctaveJumps >= 2 then
          LBars[B].TexIdx := SL_TEX_OCTAVE_PUMP
        else if (LBars[B].BassAttacks >= 5) and
                ((not AProfile.Valid) or (AProfile.BassPulse01 >= 0.24) or
                 (AProfile.SubBeatDrive01 >= 0.28) or (AProfile.BassEighthCoherence >= 3.5)) then
          LBars[B].TexIdx := SL_TEX_EIGHTH_DRIVE
        else if (LBars[B].LeadAttacks >= 4) and (AProfile.Brightness01 >= 0.20) then
          LBars[B].TexIdx := SL_TEX_CHIME_EIGHTH
        else
          LBars[B].TexIdx := SL_TEX_WARM_POCKET;
      end;
    end;

    // 3) Classify observed bar-level Tempo & Metric Feel directly from physical
    //    audio per-bar tempo/pulse observations + bar drum/chord cadence
    LHalfR := 0.0;
    LDblR := 0.0;
    LConf := 0.0;
    LBarTempoR := 1.0;
    LTrustTempoObs := False;
    LTempoBarIdx := B + Ord((LDownbeatShift >= 5) and (B + 1 <= High(ABarTempos)));
    if (LTempoBarIdx <= High(ABarTempos)) and (ABarTempos[LTempoBarIdx].Confidence >= 0.10) then
    begin
      LHalfR := ABarTempos[LTempoBarIdx].HalfTimeRatio;
      LDblR := ABarTempos[LTempoBarIdx].DoubleTimeRatio;
      LConf := ABarTempos[LTempoBarIdx].Confidence;
      { Guard tempo-ratio accumulation & feel classification against low-confidence
        octave/subharmonic window outliers while still capturing genuine high-confidence
        multi-tempo sections. }
      if (LConf >= 0.16) and
         (((LWinRatio >= 0.88) and (LWinRatio <= 1.14)) or (LConf >= 0.35)) then
      begin
        LTrustTempoObs := True;
        LBarTempoR := Max(0.78, Min(1.22, LWinRatio * ABarTempos[LTempoBarIdx].TempoRatio));
        if LTempoObsCount = 0 then
        begin
          LMinTempoR := LBarTempoR;
          LMaxTempoR := LBarTempoR;
        end
        else
        begin
          if LBarTempoR < LMinTempoR then LMinTempoR := LBarTempoR;
          if LBarTempoR > LMaxTempoR then LMaxTempoR := LBarTempoR;
        end;
        LSumTempoR := LSumTempoR + LBarTempoR;
        LSumTempoSq := LSumTempoSq + LBarTempoR * LBarTempoR;
        Inc(LTempoObsCount);
      end;
    end;
    LBars[B].TempoRatio := LBarTempoR;

    if (LBars[B].ArcIdx = SL_ARC_DROP) or ((LRatio < 0.72) and (LBars[B].DrumHits <= 3)) then
      LBars[B].FeelIdx := SL_FEEL_BREAKDOWN
    else if (LHalfR >= 0.54) and (LDblR < 0.48) then
      LBars[B].FeelIdx := SL_FEEL_HALFTIME
    else if ((B >= LBarCount - 2) or (LBars[B].ArcIdx in [SL_ARC_RESOLVE, SL_ARC_DROP])) and
            ((LBarTempoR <= 0.960) or ((LPrevTempoR > 0.0) and (LBarTempoR <= LPrevTempoR - 0.070))) then
      LBars[B].FeelIdx := SL_FEEL_RITARD
    else if LBarTempoR <= 0.935 then
      LBars[B].FeelIdx := SL_FEEL_PULLBACK
    else if (LDblR >= 0.54) or ((LBars[B].DrumHits >= 12) and (LBars[B].BassAttacks >= 5) and (LBarTempoR >= 1.01)) then
      LBars[B].FeelIdx := SL_FEEL_DOUBLETIME
    else if LBarTempoR >= 1.055 then
      LBars[B].FeelIdx := SL_FEEL_PUSH
    else if ((LBars[B].SnareHalfHits > 0) and (LBars[B].SnareBackbeatHits = 0)) or
            ((LBars[B].TexIdx = SL_TEX_HALFTIME_HEAVY) and
             ((LHalfR >= 0.46) or ((LConf < 0.10) and (LBars[B].ChordAttacks <= 2) and (LBars[B].DrumHits <= 7)))) then
      LBars[B].FeelIdx := SL_FEEL_HALFTIME
    else
      LBars[B].FeelIdx := SL_FEEL_STEADY;

    // 4) Classify observed bar-level Spatial & FX Atmosphere (Graph 2 Pass 3)
    //    purely from physical per-bar stereo/FX measurements + acoustic profile.
    LBars[B].HasFx := False;
    LBars[B].FxIdx := SL_FX_WARM_ROOM;
    if LFxObsCount >= 2 then
    begin
      LFxBarIdx := B + Ord((LDownbeatShift >= 5) and (B + 1 <= High(ABarFx)));
      if (LFxBarIdx <= High(ABarFx)) and (ABarFx[LFxBarIdx].Confidence >= 0.15) then
      begin
        LBarFx := ABarFx[LFxBarIdx];
        LWetC := Clamp01(LBarFx.WetTail01) * LCleanSpaceFactor;
        LBloomC := Clamp01(LBarFx.KeyBloom01) * LCleanSpaceFactor;
        LModC := Clamp01(LBarFx.StereoMod01) * LCleanSpaceFactor;
        LEchoB := Clamp01(LBarFx.EchoReturn01);
        LSnHallB := Clamp01(LBarFx.SnareHall01);
        LGritB := Clamp01(LBarFx.Grit01);

        LDeltaWet := (Clamp01(LBarFx.WetTail01) - LMeanWet) * LCleanSpaceFactor;
        LDeltaBloom := (Clamp01(LBarFx.KeyBloom01) - LMeanBloom) * LCleanSpaceFactor;
        LDeltaEcho := LEchoB - LMeanEcho;
        LDeltaMod := (Clamp01(LBarFx.StereoMod01) - LMeanMod) * LCleanSpaceFactor;
        LDeltaSnHall := LSnHallB - LMeanSnHall;
        LDeltaGrit := LGritB - LMeanGrit;

        LChordAct := Min(1.0, LBars[B].ChordActiveCells / 6.0);
        LHighEnergy := Clamp01((LRatio - 0.85) / 0.45);

        // SL_FX_KEY_BLOOM: clean post-attack stereo swell & blooming chords/keys
        LFxScore[SL_FX_KEY_BLOOM] :=
          0.52 * LBloomC +
          0.42 * (LProfBloom * LCleanSpaceFactor) +
          0.14 * LWetC +
          0.12 * LChordAct * LCleanSpaceFactor +
          0.85 * Max(-0.18, LDeltaBloom);
        if LBars[B].ArcIdx in [SL_ARC_PULSE, SL_ARC_LIFT] then
          LFxScore[SL_FX_KEY_BLOOM] := LFxScore[SL_FX_KEY_BLOOM] + 0.05 * LCleanSpaceFactor;
        if (LBloomC < 0.16) and (LProfBloom * LCleanSpaceFactor < 0.22) then
          LFxScore[SL_FX_KEY_BLOOM] := LFxScore[SL_FX_KEY_BLOOM] * 0.45;

        // SL_FX_DUB_ECHO: prominent tempo-synced mid/side echo returns
        LFxScore[SL_FX_DUB_ECHO] :=
          0.62 * LEchoB +
          0.38 * LProfEcho +
          0.10 * IfThen(LEchoB >= 0.32, 1.0, 0.0) +
          0.95 * Max(-0.18, LDeltaEcho);
        if (LEchoB < 0.24) and (LProfEcho < 0.25) then
          LFxScore[SL_FX_DUB_ECHO] := LFxScore[SL_FX_DUB_ECHO] * 0.40;

        // SL_FX_WIDE_CHORUS: clean stereo modulation / chorus / phaser width
        LFxScore[SL_FX_WIDE_CHORUS] :=
          0.50 * LModC +
          0.28 * (LProfMidW * LCleanSpaceFactor) +
          0.30 * (LProfMod * (0.25 + 0.75 * LCleanSpaceFactor)) +
          0.85 * Max(-0.18, LDeltaMod);
        if (LModC < 0.22) and (LProfMod * LCleanSpaceFactor < 0.25) then
          LFxScore[SL_FX_WIDE_CHORUS] := LFxScore[SL_FX_WIDE_CHORUS] * 0.45;

        // SL_FX_CAVERN_WASH: deep clean spatial tail, especially on drops/intros/drumless bars
        LFxScore[SL_FX_CAVERN_WASH] :=
          0.48 * LWetC +
          0.30 * (LProfSpace * LCleanSpaceFactor) +
          0.55 * Max(-0.15, LDeltaWet) -
          0.14 * LHighEnergy * IfThen(LProfDrums >= 0.30, 1.0, 0.0);
        if LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO, SL_ARC_RESOLVE] then
          LFxScore[SL_FX_CAVERN_WASH] := LFxScore[SL_FX_CAVERN_WASH] + 0.18 * LCleanSpaceFactor;
        if LProfDrums < 0.25 then
          LFxScore[SL_FX_CAVERN_WASH] := LFxScore[SL_FX_CAVERN_WASH] + 0.16 * LCleanSpaceFactor;
        if LWetC < 0.45 then
          LFxScore[SL_FX_CAVERN_WASH] := LFxScore[SL_FX_CAVERN_WASH] * 0.45;

        // SL_FX_GATED_HALL: percussive snare hall + punch/grit/fuzz energy
        if (LProfDrums >= 0.35) or (LBars[B].DrumHits >= 4) then
        begin
          LFxScore[SL_FX_GATED_HALL] :=
            0.38 * LSnHallB +
            0.24 * (1.0 - LCleanSpaceFactor) +
            0.20 * Max(LGritB, LProfGrit) +
            0.14 * LHighEnergy +
            0.10 * LProfPunch +
            0.75 * Max(-0.15, LDeltaSnHall) +
            0.45 * Max(-0.12, LDeltaGrit);
          if LBars[B].ArcIdx in [SL_ARC_PEAK, SL_ARC_LIFT] then
            LFxScore[SL_FX_GATED_HALL] := LFxScore[SL_FX_GATED_HALL] + 0.12;
          if LSnHallB < 0.22 then
            LFxScore[SL_FX_GATED_HALL] := LFxScore[SL_FX_GATED_HALL] * 0.55;
        end
        else
          LFxScore[SL_FX_GATED_HALL] := 0.05;

        // SL_FX_DRY_INTIMATE: tight low-wash / low-echo / dry bars
        LFxScore[SL_FX_DRY_INTIMATE] :=
          0.30 * (1.0 - LWetC) +
          0.18 * (1.0 - Max(LEchoB, LProfEcho)) +
          0.14 * (1.0 - LBloomC) +
          0.24 * (1.0 - LSnHallB) -
          0.12 * Clamp01(LBarFx.WetTail01) * (1.0 - LCleanSpaceFactor) +
          0.50 * Max(-0.15, -LDeltaWet) +
          0.55 * Max(-0.15, -LDeltaSnHall);
        if (LWetC >= 0.55) or (LEchoB >= 0.45) then
          LFxScore[SL_FX_DRY_INTIMATE] := LFxScore[SL_FX_DRY_INTIMATE] * 0.45;

        // SL_FX_WARM_ROOM: balanced room foundation when no extreme FX state dominates
        LFxScore[SL_FX_WARM_ROOM] :=
          0.42 +
          0.20 * Max(0.0, 1.0 - Abs(LWetC - 0.35) * 1.4) +
          0.12 * Max(0.0, 1.0 - Abs(LSnHallB - 0.45) * 1.4) -
          0.18 * Max(0.0, LEchoB - 0.38) -
          0.18 * Max(0.0, LBloomC - 0.36) -
          0.18 * Max(0.0, LWetC - 0.68);

        LBestFx := SL_FX_WARM_ROOM;
        LBestFxScore := LFxScore[SL_FX_WARM_ROOM];
        for X := 0 to StyleFxCount - 1 do
          if LFxScore[X] > LBestFxScore + 1e-9 then
          begin
            LBestFxScore := LFxScore[X];
            LBestFx := X;
          end;
        LBars[B].FxIdx := LBestFx;
        LBars[B].HasFx := True;
      end;
    end;

    // Accumulate corpus counts
    A := LBars[B].ArcIdx;
    T := LBars[B].TexIdx;
    F := LBars[B].FeelIdx;
    Result.ArcWeights[A] := Result.ArcWeights[A] + 1.0;
    Result.TexWeights[T] := Result.TexWeights[T] + 1.0;
    Result.FeelWeights[F] := Result.FeelWeights[F] + 1.0;
    Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] + 1.0;
    Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] + 1.0;
    Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] + 1.0;
    if LPrevArc >= 0 then
      Result.ArcTrans[LPrevArc, A] := Result.ArcTrans[LPrevArc, A] + 1.0;
    if LPrevTex >= 0 then
      Result.TexTrans[LPrevTex, T] := Result.TexTrans[LPrevTex, T] + 1.0;
    if LPrevFeel >= 0 then
      Result.FeelTrans[LPrevFeel, F] := Result.FeelTrans[LPrevFeel, F] + 1.0;
    if (LPrevFeel < 0) or (F <> LPrevFeel) then
    begin
      Inc(LFeelRunCount);
      LFeelRunCur := 1;
    end
    else
      Inc(LFeelRunCur);
    if LBars[B].ChordActiveCells > 0 then
    begin
      Inc(LChordBarsActive);
      if LBars[B].HasExtChord then Inc(LExtChordBars);
    end;
    if LBars[B].HasFx then
    begin
      X := LBars[B].FxIdx;
      Result.FxWeights[X] := Result.FxWeights[X] + 1.0;
      Result.ArcFxCooccur[A, X] := Result.ArcFxCooccur[A, X] + 1.0;
      Result.TexFxCooccur[T, X] := Result.TexFxCooccur[T, X] + 1.0;
      if LPrevFx >= 0 then
        Result.FxTrans[LPrevFx, X] := Result.FxTrans[LPrevFx, X] + 1.0;
      LPrevFx := X;
    end;

    LSumBass := LSumBass + LBars[B].BassAttacks;
    LSumChord := LSumChord + LBars[B].ChordAttacks;
    LSumPoly := LSumPoly + LPolyMean;
    LSumLead := LSumLead + LBars[B].LeadAttacks;
    LSumDrums := LSumDrums + LBars[B].DrumHits;

    LPrevArc := A;
    LPrevTex := T;
    LPrevFeel := F;
    LPrevRatio := LRatio;
    if LTrustTempoObs then LPrevTempoR := LBarTempoR;
  end;

  // Normalize probability distributions
  NormalizeVector(Result.ArcWeights);
  NormalizeVector(Result.TexWeights);
  NormalizeVector(Result.FeelWeights);
  for A := 0 to StyleArcCount - 1 do
  begin
    LRowSum := 0.0;
    for A2 := 0 to StyleArcCount - 1 do LRowSum := LRowSum + Result.ArcTrans[A, A2];
    if LRowSum > 1e-9 then
      for A2 := 0 to StyleArcCount - 1 do Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] / LRowSum;

    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.ArcTexCooccur[A, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.ArcTexCooccur[A, T2] := Result.ArcTexCooccur[A, T2] / LRowSum;

    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.ArcFeelCooccur[A, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.ArcFeelCooccur[A, F2] := Result.ArcFeelCooccur[A, F2] / LRowSum;
  end;
  for T := 0 to StyleTexCount - 1 do
  begin
    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.TexTrans[T, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.TexTrans[T, T2] := Result.TexTrans[T, T2] / LRowSum;

    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.TexFeelCooccur[T, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.TexFeelCooccur[T, F2] := Result.TexFeelCooccur[T, F2] / LRowSum;
  end;
  for F := 0 to StyleFeelCount - 1 do
  begin
    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.FeelTrans[F, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] / LRowSum;
  end;

  if LFxObsCount >= 2 then
  begin
    NormalizeVector(Result.FxWeights);
    for A := 0 to StyleArcCount - 1 do
    begin
      LRowSum := 0.0;
      for X2 := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.ArcFxCooccur[A, X2];
      if LRowSum > 1e-9 then
        for X2 := 0 to StyleFxCount - 1 do Result.ArcFxCooccur[A, X2] := Result.ArcFxCooccur[A, X2] / LRowSum;
    end;
    for T := 0 to StyleTexCount - 1 do
    begin
      LRowSum := 0.0;
      for X2 := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.TexFxCooccur[T, X2];
      if LRowSum > 1e-9 then
        for X2 := 0 to StyleFxCount - 1 do Result.TexFxCooccur[T, X2] := Result.TexFxCooccur[T, X2] / LRowSum;
    end;
    for X := 0 to StyleFxCount - 1 do
    begin
      LRowSum := 0.0;
      for X2 := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.FxTrans[X, X2];
      if LRowSum > 1e-9 then
        for X2 := 0 to StyleFxCount - 1 do Result.FxTrans[X, X2] := Result.FxTrans[X, X2] / LRowSum;
    end;
    if AProfile.Valid and (AProfile.EchoDelayBeatRatio > 0.1) then
      Result.ObservedEchoBeatRatio := AProfile.EchoDelayBeatRatio
    else
      Result.ObservedEchoBeatRatio := 0.75;
    if AProfile.Valid then
    begin
      Result.ObservedKeyBloom01 := Clamp01(AProfile.KeyDownBloom01);
      Result.ObservedModDepth01 := Clamp01(AProfile.ModulationDepth01);
    end
    else
    begin
      Result.ObservedKeyBloom01 := Clamp01(LMeanBloom);
      Result.ObservedModDepth01 := Clamp01(LMeanMod);
    end;
    Result.HasLearnedFxSpace := True;
  end
  else
  begin
    Result.HasLearnedFxSpace := False;
    Result.ObservedEchoBeatRatio := 0.75;
    Result.ObservedKeyBloom01 := 0.0;
    Result.ObservedModDepth01 := 0.0;
  end;

  Result.HasLearnedTempoFeel := True;
  if LTempoObsCount >= 2 then
  begin
    LMeanTempoR := LSumTempoR / LTempoObsCount;
    LVarTempoR := Max(0.0, (LSumTempoSq / LTempoObsCount) - LMeanTempoR * LMeanTempoR);
    Result.TempoSpreadRatio := Min(0.22, Max(Sqrt(LVarTempoR), 0.5 * (LMaxTempoR - LMinTempoR)));
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LMinTempoR));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LMaxTempoR));
  end
  else
  begin
    Result.TempoSpreadRatio := 0.0;
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LMinTempoR));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LMaxTempoR));
  end;
  Result.WithinSongTempoSpread := Result.TempoSpreadRatio;
  if LFeelRunCount > 0 then
    Result.FeelDwellBars := Max(1.0, ToFloat64(LValidBars) / ToFloat64(LFeelRunCount))
  else
    Result.FeelDwellBars := Max(1.0, ToFloat64(LValidBars));
  if LChordBarsActive > 0 then
    Result.ChordExtensionRatio01 := Clamp01(ToFloat64(LExtChordBars) / ToFloat64(LChordBarsActive))
  else
    Result.ChordExtensionRatio01 := 0.0;
  if AProfile.Valid then
    Result.SidechainPump01 := Clamp01(AProfile.SidechainPump01)
  else
    Result.SidechainPump01 := 0.0;

  Result.Valid := True;
  Result.SourceBarCount := LValidBars;
  Result.SourceClipCount := 1;
  Result.OriginSummary := Trim(AOrigin);
  if Result.OriginSummary = '' then Result.OriginSummary := 'corpus-recording';
  Result.AvgBassAttacks := LSumBass / LValidBars;
  Result.AvgChordAttacks := LSumChord / LValidBars;
  Result.AvgChordPolyphony := LSumPoly / LValidBars;
  Result.AvgLeadAttacks := LSumLead / LValidBars;
  Result.AvgDrumHits := LSumDrums / LValidBars;
  if LMedEnergy > 1e-6 then
    Result.AvgDynamicSpread := Min(1.0, Max((LMaxEnergy - LMinEnergy) / (LMedEnergy * 1.5), Abs(LWindowScale - 1.0)))
  else
    Result.AvgDynamicSpread := Min(1.0, Abs(LWindowScale - 1.0));

  { Bars were already iterated natively from LDownbeatShift in Beat-1 coordinates,
    so the 8-step bass/chord/drum groove profile needs direct normalization only. }
  for D := 0 to 2 do
    Result.DrumBarDensity[D] := LBarDrumDensitySum[D] / LValidBars;
  for S := 0 to 7 do
  begin
    { Missing pitch evidence is neutral for bass and chord attacks. A
      measured silence is a negative vote. Drum evidence is independent
      of the pitch mask and keeps its own full-bar denominator. }
    Result.StepCoverage[S] := LStepCount[S] / LValidBars;
    if LStepCount[S] <> LValidBars then Result.HasStepCoverage := True;
    LReadCount := Max(1, LStepCount[S]);
    Result.BassStepProb[S] := Min(1.0, LStepBassCnt[S] / LReadCount);
    Result.ChordStepProb[S] := Min(1.0, LStepChordCnt[S] / LReadCount);
    Result.HatDecayProb[S] := Result.HatDecayProb[S] / LValidBars;
    Result.HatRingProb[S] := Result.HatRingProb[S] / LValidBars;
    for D := 0 to 2 do
    begin
      Result.DrumStepProb[D, S] := Min(1.0, LStepDrumCnt[D, S] / LValidBars);
      Result.DrumGhostProb[D, S] := Min(1.0, LStepDrumGhostCnt[D, S] / LValidBars);
      if LStepDrumCnt[D, S] > 0.0 then
        Result.DrumStepVel[D, S] := Min(1.0, LStepDrumVel[D, S] / LStepDrumCnt[D, S])
      else
        Result.DrumStepVel[D, S] := 0.0;
    end;
  end;

  { Mine complete bars, including genuine sparse/breathing bars (0..2 drum hits)
    so negative space is retained instead of inflating drum density during pooling.
    Up to two fills can accompany the regular grooves. }
  LCandPats := nil;
  LKnownKitDrumSum := 0.0;
  LKnownKitBarCount := 0;
  if LAllowDrums then
    for B := 0 to LBarCount - 1 do
      if LBars[B].Valid then
      begin
        LKnownKitDrumSum := LKnownKitDrumSum + LBars[B].DrumHits;
        Inc(LKnownKitBarCount);
      end;
  if LKnownKitBarCount > 0 then
    LKnownKitDrumAvg := Max(Result.AvgDrumHits, LKnownKitDrumSum / LKnownKitBarCount)
  else
    LKnownKitDrumAvg := Result.AvgDrumHits;
  if (Result.AvgDrumHits >= 0.5) or not LAllowDrums then
  begin
    for B := 0 to LBarCount - 1 do
    begin
      if not LBars[B].Valid then Continue;
      LPat := Default(TLearnedDrumPattern);
      LPat.KitUnknown := not LAllowDrums;
      LHasPitchedEvidence := False;
      for S := 0 to 7 do
      begin
        C := LDownbeatShift + B * 8 + S;
        if not HasPitchObservation(C) then
        begin
          LPat.UnknownSteps := LPat.UnknownSteps or (1 shl S);
          Continue;
        end;
        if (LBars[B].ChordSteps[S] in [1..127]) and (Length(AGrid.ChordAttacks) = LTotalCells) and
           (AGrid.ChordAttacks[C].Level > 0) and (AGrid.ChordAttacks[C].Level <= 1000000) and
           (AGrid.ChordAttacks[C].SpreadMS >= -40) and (AGrid.ChordAttacks[C].SpreadMS <= 40) then
        begin
          LPat.ChordAttacks[S] := AGrid.ChordAttacks[C];
          LHasPitchedEvidence := True;
        end;
        if LBars[B].HasBassBar and (LBars[B].BassStepBar[S] > 0) and
           (Length(AGrid.WeakLowBand) = LTotalCells) and AGrid.WeakLowBand[C] and
           (C < Length(AGrid.Known)) and AGrid.Known[C] and
           ((C >= Length(AGrid.BackingBreaks)) or not AGrid.BackingBreaks[C]) and
           (LPat.KitUnknown or (LBars[B].DrumVelBar[0, S] = 0)) then
          LPat.BassOptionalMask := LPat.BassOptionalMask or (1 shl S);
        if LPat.KitUnknown and (LBars[B].BassStepBar[S] in [1..127]) and
           (Length(AGrid.LowBandLevels) = LTotalCells) and (AGrid.LowBandLevels[C] > 0) and
           (AGrid.LowBandLevels[C] <= 1000000) and (C < Length(AGrid.Known)) and AGrid.Known[C] and
           ((C >= Length(AGrid.BackingBreaks)) or not AGrid.BackingBreaks[C]) then
          LHasPitchedEvidence := True;
        if (LBars[B].ChordSteps[S] <> 0) and (Length(AGrid.ChordReleases) = LTotalCells) and
           (AGrid.ChordReleases[C] <= 100) then
          LPat.ChordReleases[S] := AGrid.ChordReleases[C];
        if not LPat.KitUnknown and (C < Length(AGrid.PitchOrigins)) and
          (AGrid.PitchOrigins[C] = mppSilence) and (LBars[B].DrumVelBar[0, S] = 0) and (LBars[B].DrumVelBar[1, S] = 0) and
          (LBars[B].DrumVelBar[2, S] = 0) then
          LPat.SilentSteps := LPat.SilentSteps or (1 shl S);
        if ((LBars[B].ChordRestMask and (1 shl S)) <> 0) and
           (LBars[B].ChordSteps[S] = 0) and
           (((LPat.UnknownSteps or LPat.SilentSteps) and (1 shl S)) = 0) then
        begin
          LPat.ChordRestMask := LPat.ChordRestMask or (1 shl S);
          if LPat.KitUnknown then LHasPitchedEvidence := True;
        end;
      end;
      if LPat.KitUnknown and not LHasPitchedEvidence then Continue;
      LPat.Example := ObservedBarSource(AGrid, LDownbeatShift + B * 8);
      LPat.ChordSteps := LBars[B].ChordSteps;
      LPat.HasBassPocket := LBars[B].HasBassBar;
      LPat.BassCarryMask := LBars[B].BassCarryMask;
      for S := 0 to 7 do
        LPat.BassSteps[S] := LBars[B].BassStepBar[S];
      LPat.HitCount := Byte(Min(255, LBars[B].DrumHits));
      if LMaxEnergy > 1e-6 then
        LPat.Energy01 := Clamp01(LBars[B].Energy / LMaxEnergy)
      else
        LPat.Energy01 := 0.5;
      LPat.Weight := 1.0;

      LPatScore := 1.0;
      if not LPat.KitUnknown then
      begin
        LPatMinVel := 127;
        LPatMaxVel := 0;
        LLateHits := 0;
        LLateSnareHits := 0;
        for D := 0 to 2 do
          for S := 0 to 7 do
          begin
            LPat.Steps[D, S] := LBars[B].DrumVelBar[D, S];
            C := LDownbeatShift + B * 8 + S;
            if (C >= 0) and (C < Length(AGrid.DrumEvidence)) then
            begin
              LPat.StepEvidence[D, S] := Byte(Ord(AGrid.DrumEvidence[C][D]));
              if C < Length(AGrid.DrumConfidence01) then
                LPat.StepConfidence[D, S] := AGrid.DrumConfidence01[C][D];
              if C < Length(AGrid.DrumOffsetsMs) then
                LPat.StepOffsetMs[D, S] := AGrid.DrumOffsetsMs[C][D];
            end
            else if LPat.Steps[D, S] > 0 then
            begin
              LPat.StepEvidence[D, S] := Byte(Ord(dseConfirmedAttack));
              LPat.StepConfidence[D, S] := 80;
            end
            else if (LPat.SilentSteps and (1 shl S)) <> 0 then
            begin
              LPat.StepEvidence[D, S] := Byte(Ord(dseConfirmedRest));
              LPat.StepConfidence[D, S] := 100;
            end;
            if LPat.Steps[D, S] > 0 then
            begin
              if LPat.Steps[D, S] < LPatMinVel then LPatMinVel := LPat.Steps[D, S];
              if LPat.Steps[D, S] > LPatMaxVel then LPatMaxVel := LPat.Steps[D, S];
              if (S >= 5) and (D <= 1) then Inc(LLateHits);
              if (S >= 4) and (D = 1) then Inc(LLateSnareHits);
            end;
          end;
        LNextDiffSection := (B + 1 < LBarCount) and LBars[B + 1].Valid and
          ((LBars[B + 1].ArcIdx <> LBars[B].ArcIdx) or (LBars[B + 1].FeelIdx <> LBars[B].FeelIdx));
        LPat.IsFill :=
          ((((B + 1) mod 4 = 0) or LNextDiffSection) and
           ((LBars[B].DrumHits >= Round(LKnownKitDrumAvg * 1.15)) or (LLateHits >= 3))) or
          ((LLateSnareHits >= 2) and (LBars[B].DrumHits >= Round(LKnownKitDrumAvg * 1.30)));

        { Score bar pattern cleanliness & musicality (reward crisp rhythm & velocity contrast,
          retain genuine sparse/breathing bars fairly, and penalize smeared wall-of-20+ bars). }
        if (LBars[B].DrumHits >= 4) and (LBars[B].DrumHits <= 14) then
          LPatScore := LPatScore + 2.2
        else if (LBars[B].DrumHits >= 1) and (LBars[B].DrumHits <= 3) then
          LPatScore := LPatScore + 1.6
        else if LBars[B].DrumHits = 0 then
          LPatScore := LPatScore + 1.2
        else if LBars[B].DrumHits <= 16 then
          LPatScore := LPatScore + 1.0
        else
          LPatScore := LPatScore - 1.5;
        if LPatMaxVel - LPatMinVel >= 25 then
          LPatScore := LPatScore + 1.4
        else if LPatMaxVel - LPatMinVel >= 12 then
          LPatScore := LPatScore + 0.6;
        if (LPat.Steps[0, 0] > 0) or (LPat.Steps[0, 4] > 0) then
          LPatScore := LPatScore + 1.1;
        if (LPat.Steps[1, 2] > 0) or (LPat.Steps[1, 6] > 0) or (LPat.Steps[1, 4] > 0) then
          LPatScore := LPatScore + 1.1;
        if (LPat.Steps[1, 0] >= 80) and (LPat.Steps[0, 0] >= 80) then
          LPatScore := LPatScore - 0.8;
        if LPat.IsFill then
          LPatScore := LPatScore + Min(1.8, LLateHits * 0.55);
        if LPatScore < 0.25 then
          LPatScore := 0.25;
      end;

      { Capture raw pre-merge bar pattern with original source coordinates
        so contiguous two-bar pockets are preserved before merging or sorting. }
      LBars[B].BarPattern := LPat;
      LBars[B].HasBarPattern := True;

      LPatMerged := False;
      for I := 0 to High(LCandPats) do
      begin
        if (LCandPats[I].Pattern.IsFill = LPat.IsFill) and
           (DrumPatternSimilarity(LCandPats[I].Pattern, LPat) >= 0.84) then
        begin
          LCandPats[I].Pattern.Weight := LCandPats[I].Pattern.Weight + 1.0;
          if LPatScore > LCandPats[I].Score then
          begin
            LPat.Weight := LCandPats[I].Pattern.Weight;
            LCandPats[I].Pattern := LPat;
            LCandPats[I].Score := LPatScore;
          end;
          LPatMerged := True;
          Break;
        end;
      end;
      if not LPatMerged then
      begin
        K := Length(LCandPats);
        SetLength(LCandPats, K + 1);
        LCandPats[K].Pattern := LPat;
        LCandPats[K].Score := LPatScore;
      end;
    end;

    for I := 0 to High(LCandPats) - 1 do
      for J := I + 1 to High(LCandPats) do
        if (LCandPats[J].Score * Sqrt(LCandPats[J].Pattern.Weight)) >
           (LCandPats[I].Score * Sqrt(LCandPats[I].Pattern.Weight)) then
        begin
          LTmpPat := LCandPats[I];
          LCandPats[I] := LCandPats[J];
          LCandPats[J] := LTmpPat;
        end;

    SetLength(LPatPool, Length(LCandPats));
    for I := 0 to High(LCandPats) do
    begin
      LPatPool[I] := LCandPats[I].Pattern;
      LPatPool[I].Weight := LCandPats[I].Score * Sqrt(LCandPats[I].Pattern.Weight);
    end;
    Result.DrumPatterns := RepresentativeGrooves(LPatPool, False);

    { Capture contiguous two-bar joint pockets from consecutive valid bars of
      this recording before discarding raw bars. Invalid, gapped, reversed or
      missing-source pairs are strictly rejected by TryBuildTwoBarPocketFromPatterns. }
    LPocketPool := nil;
    for B := 0 to LBarCount - 2 do
    begin
      if not (LBars[B].Valid and LBars[B + 1].Valid and
              LBars[B].HasBarPattern and LBars[B + 1].HasBarPattern) then Continue;
      if not TryBuildTwoBarPocketFromPatterns(
        LBars[B].BarPattern, LBars[B + 1].BarPattern,
        LBars[B].ChordKnown and LBars[B + 1].ChordKnown and (LBars[B].ChordMask <> LBars[B + 1].ChordMask),
        LBars[B].ChordKnown and LBars[B + 1].ChordKnown,
        Byte(Min(8, LBars[B].LeadActiveCells)),
        Byte(Min(8, LBars[B + 1].LeadActiveCells)),
        LPocket) then Continue;
      LPocketDup := False;
      for I := 0 to High(LPocketPool) do
        if SameTwoBarPocketSpan(LPocketPool[I], LPocket) then
        begin
          LPocketDup := True;
          Break;
        end;
      if not LPocketDup then
      begin
        K := Length(LPocketPool);
        SetLength(LPocketPool, K + 1);
        LPocketPool[K] := LPocket;
      end;
    end;
    if Length(LPocketPool) > 0 then
    begin
      { Retain observed-kit two-bar pockets ahead of kit_unknown pockets so
        unresolved drum windows never evict measured active Bass<->Kit pockets. }
      for I := 0 to High(LPocketPool) - 1 do
        for J := I + 1 to High(LPocketPool) do
          if ((not (LPocketPool[J].BarA.KitUnknown or LPocketPool[J].BarB.KitUnknown)) and
              (LPocketPool[I].BarA.KitUnknown or LPocketPool[I].BarB.KitUnknown)) or
             (((LPocketPool[J].BarA.KitUnknown or LPocketPool[J].BarB.KitUnknown) =
               (LPocketPool[I].BarA.KitUnknown or LPocketPool[I].BarB.KitUnknown)) and
              ((LPocketPool[J].Weight > LPocketPool[I].Weight) or
               ((Abs(LPocketPool[J].Weight - LPocketPool[I].Weight) <= 1e-12) and
                (LPocketPool[J].FirstFrame < LPocketPool[I].FirstFrame)))) then
          begin
            LTmpPocket := LPocketPool[I];
            LPocketPool[I] := LPocketPool[J];
            LPocketPool[J] := LTmpPocket;
          end;
      { Compute GrooveTrans over ALL observed valid pockets BEFORE truncating
        the retained exemplar list to MaximumLearnedTwoBarPockets. }
      Result.TwoBarPockets := LPocketPool;
      RebuildGrooveTransitionsFromPockets(Result);
      if Length(Result.TwoBarPockets) > MaximumLearnedTwoBarPockets then
        SetLength(Result.TwoBarPockets, MaximumLearnedTwoBarPockets);
    end;
  end;
  Result.HasLearnedGroove := True;

  { Persist measured universal 12-slot sub-beat phase & meter DNA into corpus }
  if AProfile.Valid then
  begin
    Result.LearnedPulseSubdiv := AProfile.PulseSubdivision;
    if not (Result.LearnedPulseSubdiv in [1, 2, 3, 4, 6]) then
      Result.LearnedPulseSubdiv := 2;
    Result.LearnedTripletFeel01 := Clamp01(AProfile.TripletFeel01);
    Result.LearnedSyncopation01 := Clamp01(AProfile.Syncopation01);
    Result.LearnedGallopFeel01 := Clamp01(AProfile.GallopFeel01);
    Result.LearnedRhythmicRest01 := Clamp01(AProfile.RhythmicRest01);
    Result.LearnedMeterNumerator := Max(2, Min(7, AProfile.MeterNumerator));
    Result.LearnedMeterConfidence01 := Clamp01(AProfile.MeterConfidence01);
    Result.HasBeatPhase := AProfile.HasBeatPhase;
    if AProfile.HasBeatPhase then
      for D := 0 to 2 do
        for K := 0 to 11 do
          Result.BeatPhaseProb[D, K] := Clamp01(AProfile.BandBeatPhase[D, K]);
  end;

  { Phase D5/D6: Measure source compositional, harmonic, bass-hold & timing tendencies }
  LFormOpenSum := 0.0; LFormBodySum := 0.0; LFormOffsetSum := 0.0;
  LFormOpenCnt := 0; LFormBodyCnt := 0; LFormDropCnt := 0; LFormLiftCnt := 0;
  LFormTransCnt := 0; LFormRunCnt := 1;
  LFormChordPairs := 0; LFormChordMoves := 0;
  LFormBassAtks := 0; LFormBassHolds := 0; LFormOffsetCnt := 0;
  LPrevArc := -1; LPrevTex := -1;
  for B := 0 to LBarCount - 1 do
  begin
    if not LBars[B].Valid then Continue;
    if B < Max(1, LBarCount div 4) then
    begin
      LFormOpenSum := LFormOpenSum + LBars[B].Energy;
      Inc(LFormOpenCnt);
    end
    else
    begin
      LFormBodySum := LFormBodySum + LBars[B].Energy;
      Inc(LFormBodyCnt);
    end;
    if LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO] then Inc(LFormDropCnt);
    if LBars[B].ArcIdx in [SL_ARC_LIFT, SL_ARC_PEAK] then Inc(LFormLiftCnt);
    if LPrevArc >= 0 then
    begin
      Inc(LFormTransCnt);
      if (LBars[B].ArcIdx <> LPrevArc) or (LBars[B].TexIdx <> LPrevTex) then
        Inc(LFormRunCnt);
    end;
    if (B > 0) and LBars[B - 1].Valid and LBars[B - 1].ChordKnown and LBars[B].ChordKnown then
    begin
      Inc(LFormChordPairs);
      if LBars[B - 1].ChordMask <> LBars[B].ChordMask then
        Inc(LFormChordMoves);
    end;
    for S := 0 to 7 do
    begin
      if (LBars[B].BassStepBar[S] >= 1) and (LBars[B].BassStepBar[S] <= 127) then
        Inc(LFormBassAtks)
      else if LBars[B].BassStepBar[S] >= 128 then
        Inc(LFormBassHolds);
      C := LDownbeatShift + B * 8 + S;
      if (C >= 0) and (C < Length(AGrid.DrumOffsetsMs)) and (C < Length(AGrid.Drums)) then
        for D := 0 to 2 do
          if AGrid.Drums[C][D] > 0 then
          begin
            LFormOffsetSum := LFormOffsetSum + AGrid.DrumOffsetsMs[C][D];
            Inc(LFormOffsetCnt);
          end;
    end;
    LPrevArc := LBars[B].ArcIdx;
    LPrevTex := LBars[B].TexIdx;
  end;
  Result.FormTendencies := Default(TLearnedFormTendencies);
  if LValidBars >= 2 then
  begin
    Result.FormTendencies.Valid := True;
    Result.FormTendencies.ObservedBars := LValidBars;
    Result.FormTendencies.ObservedTransitions := LFormTransCnt;
    if (LFormOpenCnt > 0) and (LFormBodyCnt > 0) and ((LFormBodySum / LFormBodyCnt) > 1e-6) then
      Result.FormTendencies.OpeningSparsity01 := Clamp01(1.0 - (LFormOpenSum / LFormOpenCnt) / (LFormBodySum / LFormBodyCnt))
    else
      Result.FormTendencies.OpeningSparsity01 := 0.0;
    Result.FormTendencies.ContrastCadenceBars := Max(1.0, Min(16.0, ToFloat64(LValidBars) / Max(1, LFormRunCnt)));
    Result.FormTendencies.DynamicSpread01 := Clamp01(Result.AvgDynamicSpread);
    Result.FormTendencies.DropRate01 := Clamp01(ToFloat64(LFormDropCnt) / LValidBars);
    Result.FormTendencies.LiftRate01 := Clamp01(ToFloat64(LFormLiftCnt) / LValidBars);
    if LFormChordPairs > 0 then
      Result.FormTendencies.ChordChangeRate01 := Clamp01(ToFloat64(LFormChordMoves) / LFormChordPairs);
    if (LFormBassAtks + LFormBassHolds) > 0 then
      Result.FormTendencies.BassHoldRatio01 := Clamp01(ToFloat64(LFormBassHolds) / (LFormBassAtks + LFormBassHolds));
    if LFormOffsetCnt > 0 then
      Result.FormTendencies.BassKitOffsetMs := Max(-250.0, Min(250.0, LFormOffsetSum / LFormOffsetCnt));
  end;
end;

function SharedPartners(const AFrame: TChordFrame; out ABass: Integer): Byte;
var
  LRole: Integer;
  LTone: Integer;
begin
  Result := 0;
  ABass := -1;
  if (Length(AFrame) = 0) or (AFrame[0].Action = caRest) or
     (Length(AFrame[0].Tones) = 0) then
    Exit;
  ABass := AFrame[0].Tones[0].Pitch mod 12;
  for LRole := 1 to Min(2, High(AFrame)) do
  begin
    if (AFrame[LRole].Action = caRest) or (Length(AFrame[LRole].Tones) = 0) then
      Continue;
    LTone := 0;
    if LRole = 2 then
      LTone := High(AFrame[LRole].Tones);
    if (AFrame[LRole].Tones[LTone].Pitch mod 12) = ABass then
      Result := Result or LRole;
  end;
end;

{ Count a move only when the same partner agrees at both ends. A stationary
  chord under a walking bass must not become a series of unison events. }
function MeasureSharedMotion(const AGrid: TProposedMusicalGrid): Double;
var
  LCell: Integer;
  LBass: Integer;
  LPrevious: Integer;
  LPartners: Byte;
  LPreviousPartners: Byte;
  LMoves: Integer;
  LShared: Integer;
begin
  Result := 0;
  LPrevious := -1;
  LPreviousPartners := 0;
  LMoves := 0;
  LShared := 0;
  for LCell := 0 to High(AGrid.Frames) do
  begin
    LPartners := SharedPartners(AGrid.Frames[LCell], LBass);
    if (LBass >= 0) and (LPrevious >= 0) and (LBass <> LPrevious) then
    begin
      Inc(LMoves);
      if (LPartners and LPreviousPartners) <> 0 then
        Inc(LShared);
    end;
    LPrevious := LBass;
    LPreviousPartners := LPartners;
  end;
  if LMoves >= 2 then
    Result := LShared / LMoves;
end;

function MineSharedRiff(const AGrid: TProposedMusicalGrid; const AStart: Integer;
  out ARiff: TSharedRiff): Boolean;
var
  LBass: array[0..15] of Integer;
  LPartners: array[0..15] of Byte;
  LMoves: array[1..2] of Integer;
  LRole: Integer;
  LStep: Integer;
  LFirst: Integer;
  LLast: Integer;
  LPrevious: Integer;
  LOffset: Integer;
  LFrame: TChordFrame;
begin
  ARiff := Default(TSharedRiff);
  LMoves[1] := 0;
  LMoves[2] := 0;
  for LStep := 0 to 15 do
  begin
    LFrame := AGrid.Frames[AStart + LStep];
    LPartners[LStep] := SharedPartners(LFrame, LBass[LStep]);
    if (LStep = 0) or (LBass[LStep] = LBass[LStep - 1]) then
      Continue;
    for LRole := 1 to 2 do
      if (LPartners[LStep] and LPartners[LStep - 1] and LRole) <> 0 then
        Inc(LMoves[LRole]);
  end;
  Result := (LMoves[1] >= 2) or (LMoves[2] >= 2);
  if not Result then
    Exit;

  { Include repeated attacks and sustains touching a confirmed change, but
    exclude isolated coincidences and never carry a link across a rest. }
  for LRole := 1 to 2 do
  begin
    if LMoves[LRole] < 2 then
      Continue;
    LFirst := 0;
    while LFirst <= 15 do
    begin
      if (LPartners[LFirst] and LRole) = 0 then
      begin
        Inc(LFirst);
        Continue;
      end;
      LLast := LFirst;
      while (LLast < 15) and ((LPartners[LLast + 1] and LRole) <> 0) do
        Inc(LLast);
      for LStep := LFirst + 1 to LLast do
        if LBass[LStep] <> LBass[LFirst] then
        begin
          while LFirst <= LLast do
          begin
            ARiff[LFirst].Partners := ARiff[LFirst].Partners or LRole;
            LFrame := AGrid.Frames[AStart + LFirst];
            if (LFrame[0].Action = caAttack) and (LFrame[LRole].Action = caAttack) then
              ARiff[LFirst].Attacks := ARiff[LFirst].Attacks or LRole;
            Inc(LFirst);
          end;
          Break;
        end;
      LFirst := LLast + 1;
    end;
  end;

  { Proposals only resolve pitch classes. Unwrap the shortest successive
    intervals across B/C, keeping the contour within one octave of its origin. }
  LPrevious := -1;
  LOffset := 0;
  for LStep := 0 to 15 do
    if ARiff[LStep].Partners <> 0 then
    begin
      if LPrevious >= 0 then
        LOffset := LOffset + (LBass[LStep] - LPrevious + 17) mod 12 - 5;
      if LOffset > 11 then
        Dec(LOffset, 12)
      else if LOffset < -11 then
        Inc(LOffset, 12);
      ARiff[LStep].Semitones := LOffset;
      LPrevious := LBass[LStep];
    end;
end;

{ Look for the same moving line under one transposition, before either
  window can be discarded or its pitches re-anchored to changing chords.
  A repeating bass alone is not evidence of a returning lead. }
function MeasureMotifReturn(const AGrid: TProposedMusicalGrid;
  const AStart: Integer): TMotifReturn;
var
  LLag, LNext, S, R, D, LRole, LBest, LPrevious, LChanges, LNotes: Integer;
  LHere, LThere: array[0..2, 0..15] of Integer;
  LHits: array[0..2, 0..11] of Integer;
  LClasses: set of 0..11;

  function NoteAt(const ACell, ARole: Integer): Integer;
  begin
    Result := -1;
    if (ACell >= Length(AGrid.Frames)) or (ARole >= Length(AGrid.Frames[ACell])) or
       ((Length(AGrid.Known) > 0) and ((ACell >= Length(AGrid.Known)) or not AGrid.Known[ACell])) then Exit;
    with AGrid.Frames[ACell][ARole] do
      if (Action <> caRest) and (Length(Tones) > 0) then Result := Tones[0].Pitch mod 12;
  end;

begin
  Result := Default(TMotifReturn);
  LBest := 0;
  for LLag := 1 to MaximumReturnLag do
  begin
    LNext := AStart + LLag * 16;
    if (LNext + 16 > Length(AGrid.Frames)) or (LNext + 16 >= Length(AGrid.CellOffsets)) then Break;
    for R := 0 to 2 do
    begin
      for D := 0 to 11 do LHits[R, D] := 0;
      for S := 0 to 15 do
      begin
        LHere[R, S] := NoteAt(AStart + S, R);
        LThere[R, S] := NoteAt(LNext + S, R);
        if (LHere[R, S] >= 0) and (LThere[R, S] >= 0) then
          Inc(LHits[R, (LThere[R, S] + 12 - LHere[R, S]) mod 12]);
      end;
    end;
    for D := 0 to 11 do
    begin
      if LHits[2, D] < 4 then Continue;
      for LRole := 2 downto 0 do
      begin
        if LHits[LRole, D] < 9 then Continue;
        LClasses := [];
        LPrevious := -1;
        LChanges := 0;
        for S := 0 to 15 do
          if (LHere[LRole, S] >= 0) and
             ((LHere[LRole, S] + D) mod 12 = LThere[LRole, S]) then
          begin
            Include(LClasses, LHere[LRole, S]);
            if (LPrevious >= 0) and (LPrevious <> LHere[LRole, S]) then Inc(LChanges);
            LPrevious := LHere[LRole, S];
          end;
        LNotes := 0;
        for S := 0 to 11 do if S in LClasses then Inc(LNotes);
        if (LChanges < 2) or (LNotes < 3) or (LHits[LRole, D] + LHits[2, D] <= LBest) then Continue;
        LBest := LHits[LRole, D] + LHits[2, D];
        Result.Lag := LLag;
        Result.Role := LRole;
        Result.Shift := D;
        Result.Matches := LHits[LRole, D];
        Result.LeadMatches := LHits[2, D];
        Result.FirstFrame := AGrid.SourceOffset + AGrid.CellOffsets[LNext];
        Result.EndFrame := AGrid.SourceOffset + AGrid.CellOffsets[LNext + 16];
      end;
    end;
  end;
end;

function MotifSimilarity(const A, B: TLearnedMotifItem): Double;
var
  S, LRhythmMatch, LPitchPairs: Integer;
  LPitchDiffSum: Double;
begin
  LRhythmMatch := 0;
  LPitchPairs := 0;
  LPitchDiffSum := 0.0;
  for S := 0 to 15 do
  begin
    { Never fold a different shared contour into a similar lead line. }
    if (A.SharedRiff[S].Partners <> B.SharedRiff[S].Partners) or
       (A.SharedRiff[S].Attacks <> B.SharedRiff[S].Attacks) or
       (A.SharedRiff[S].Semitones <> B.SharedRiff[S].Semitones) then
      Exit(0);
    if A.Action[S] = B.Action[S] then Inc(LRhythmMatch);
    if (A.Action[S] <> lmsRest) and (B.Action[S] <> lmsRest) then
    begin
      Inc(LPitchPairs);
      LPitchDiffSum := LPitchDiffSum + Abs(A.RelSemitone[S] - B.RelSemitone[S]);
    end;
  end;
  if LPitchPairs > 0 then
    Result := 0.55 * (LRhythmMatch / 16.0) + 0.45 * Max(0.0, 1.0 - (LPitchDiffSum / LPitchPairs) / 5.0)
  else
    Result := LRhythmMatch / 16.0;
end;

function SupportsReplyLink(const ALead: TLeadContour; const ALink: TReplyLink;
  const AFrames: Int64): Boolean;
var
  S: Integer;
begin
  Result := False;
  if not ValidReplyLink(ALink, 16, AFrames) then Exit;
  for S := 0 to ALink.Span - 1 do
    if not ((ALink.First + S) in ALead.BackingBreaks) or
       not ((ALink.Second + S) in ALead.BackingBreaks) then Exit;
  Result := True;
end;

function ExampleTouches(const AItem: TLearnedMotifItem; const AExample: TMotifExample;
  const AStep: Integer): TLeadTouches;
begin
  Result := Default(TLeadTouches);
  if (AStep < 0) or (AStep > 15) or (AItem.Action[AStep] = lmsRest) then Exit;
  if Length(AExample.TouchSteps) = 0 then
  begin
    { Older banks recorded only the representative. It cannot identify
      a second occurrence's timing. }
    if AItem.ExampleCount <= 1 then Result := AItem.Touches[AStep];
    Exit;
  end;
  if Length(AExample.TouchSteps) <> 16 then Exit;
  with AExample.TouchSteps[AStep] do
    if (Action = AItem.Action[AStep]) and (SubCount = AItem.SubCount[AStep]) and
       (SubOffsetQ = AItem.SubOffsetQ[AStep]) and
       ((SubCount < 2) or (SubDelta1 = AItem.SubDelta1[AStep])) and
       ((SubCount < 3) or (SubDelta2 = AItem.SubDelta2[AStep])) then
      Result := Touches;
end;

function AddMotifExample(var AItem: TLearnedMotifItem; const AExample: TMotifExample): Boolean;
var
  I: Integer;
begin
  Result := False;
  if not ValidMotifBacking(AExample) then Exit;
  if not (Length(AExample.TouchSteps) in [0, 16]) then Exit;
  if (AExample.SourceId = '') or (AExample.SampleRate <= 0) or
    (AExample.FirstFrame < 0) or (AExample.EndFrame <= AExample.FirstFrame) or
    (AItem.ExampleCount >= MaximumMotifExamples) then Exit;
  for I := 0 to 15 do
    if (I in AExample.Lead.Known) and (AExample.Lead.Pitch[I] > 127) then Exit;
  if not (AExample.Lead.BackingBreaks <= AExample.Lead.Known) or
     not (AExample.Lead.BassMatches <= AExample.Lead.Known) then Exit;
  if (AExample.ReplyLowPercent < 0) or (AExample.ReplyLowPercent > 50) or
     ((AExample.ReplyLowPercent > 0) and ((AExample.ReplyLink.Span = 0) or
       (AExample.ReplyLink.First < 1) or
       (AExample.ReplyLink.Second + AExample.ReplyLink.Span >= 16))) then Exit;
  if (AExample.ReplyLink.Span <> 0) and not SupportsReplyLink(AExample.Lead,
    AExample.ReplyLink, AExample.EndFrame - AExample.FirstFrame) then Exit;
  for I := 0 to 15 do
    if not ValidPitchPairCell(AExample.Lead.Pairs[I], I in AExample.Lead.BackingBreaks) or
      ((AExample.Lead.Pairs[I][0].Approach <> 0) and
       ((I = 0) or not ((I - 1) in AExample.Lead.BackingBreaks))) then Exit;
  with AExample.Recurrence do
    if (Lag <> 0) and ((Lag < 1) or (Lag > MaximumReturnLag) or
       (Role < 0) or (Role > 2) or (Shift < 0) or (Shift > 11) or
       (Matches < 9) or (Matches > 16) or (LeadMatches < 4) or (LeadMatches > 16) or
       ((Role = 2) and (Matches <> LeadMatches)) or
       (FirstFrame < AExample.EndFrame) or (EndFrame <= FirstFrame)) then Exit;
  for I := 0 to AItem.ExampleCount - 1 do
    if (AItem.Examples[I].SourceId = AExample.SourceId) and
      (AItem.Examples[I].SampleRate = AExample.SampleRate) and
      (AItem.Examples[I].FirstFrame = AExample.FirstFrame) and
      (AItem.Examples[I].EndFrame = AExample.EndFrame) then Exit;
  AItem.Examples[AItem.ExampleCount] := AExample;
  Inc(AItem.ExampleCount);
  Result := True;
end;

procedure MergeMotifExamples(var ATarget: TLearnedMotifItem; const ASource: TLearnedMotifItem);
var
  I: Integer;
begin
  for I := 0 to ASource.ExampleCount - 1 do
    AddMotifExample(ATarget, ASource.Examples[I]);
end;

function ReplyLowPercent(const AGrid: TProposedMusicalGrid; const AStart: Integer;
  const ALink: TReplyLink): Integer;
var
  I, J, LAt, LCount, LBefore: Integer;
  LBody, LBreak, LRatio, LLevel: Double;
begin
  { A missing hit is not silence. Require a measured contrast in *both*
    breaks, with local kick or snare proposals on both sides. A positive
    proposal under either answer rules out the softer interpretation. }
  Result := 0;
  if (ALink.Span < 2) or (ALink.First < 1) or
     (ALink.Second + ALink.Span >= 16) or
     (Length(AGrid.LowBandLevels) <> Length(AGrid.Frames)) or
     (Length(AGrid.Known) <> Length(AGrid.Frames)) or
     (Length(AGrid.Drums) <> Length(AGrid.Frames)) then Exit;
  LRatio := 0;
  for I := 0 to 1 do
  begin
    if I = 0 then LAt := ALink.First else LAt := ALink.Second;
    LBefore := Max(0, LAt - ALink.Span);
    if I = 1 then LBefore := Max(LBefore, ALink.First + ALink.Span);
    LBody := 0;
    LBreak := 0;
    LCount := 0;
    for J := LBefore to LAt + ALink.Span do
    begin
      if not AGrid.Known[AStart + J] then Exit;
      LLevel := AGrid.LowBandLevels[AStart + J];
      if (J >= LAt) and (J < LAt + ALink.Span) then
      begin
        if (AGrid.Drums[AStart + J][0] > 0) or (AGrid.Drums[AStart + J][1] > 0) then Exit;
        LBreak := LBreak + Sqr(LLevel);
      end
      else if (AGrid.Drums[AStart + J][0] > 0) or (AGrid.Drums[AStart + J][1] > 0) then
      begin
        if (J > LAt) and (LCount = 0) then Exit;
        Inc(LCount);
        LBody := LBody + Sqr(LLevel);
      end
      else if J > LAt then Exit;
    end;
    if (LBody <= 0) or (LBreak <= 0) then Exit;
    { Apply the shallower contrast to both answers. }
    LRatio := Max(LRatio, Sqrt(LBreak * LCount / (LBody * ALink.Span)));
  end;
  if LRatio < 0.5 then Result := Max(1, Round(100 * LRatio));
end;

{ A return may agree in the bass while the lead is mostly unrelated.
  Count actual upper-voice attacks at the measured shift, excluding holds
  and unknown cells. Require a moving line and majority lead support. }
function RepeatedLeadAttacks(const AGrid: TProposedMusicalGrid;
  const AStart: Integer; const AExample: TMotifExample): Integer;
var
  S, C, LPitch, LClasses: Integer;
  LSeen: set of 0..11;
begin
  Result := 0;
  if (AExample.Recurrence.Lag = 0) or (AExample.Recurrence.LeadMatches <= 8) then Exit;
  LSeen := [];
  LClasses := 0;
  for S := 0 to 15 do
    if S in AExample.Lead.Known then
    begin
      C := AStart + AExample.Recurrence.Lag * 16 + S;
      if (C >= Length(AGrid.Frames)) or (Length(AGrid.Frames[C]) < 3) then Continue;
      if (Length(AGrid.Known) > 0) and
        ((C >= Length(AGrid.Known)) or not AGrid.Known[C]) then Continue;
      LPitch := AExample.Lead.Pitch[S] mod 12;
      with AGrid.Frames[C][2] do
        if (Action = caAttack) and (Length(Tones) > 0) and
           ((LPitch + AExample.Recurrence.Shift) mod 12 = Tones[High(Tones)].Pitch mod 12) then
        begin
          Inc(Result);
          if not (LPitch in LSeen) then
          begin
            Include(LSeen, LPitch);
            Inc(LClasses);
          end;
        end;
    end;
  if LClasses < 3 then Result := 0;
end;

function MineMotifBank(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const AInstrumental: Boolean): TLearnedMotifBank;
type
  TCandidateMotif = record
    Item: TLearnedMotifItem;
    Score: Double;
    RepeatedAttacks: Integer;
  end;
var
  LTotalCells, LStart, S, C, I, J, K, LRootPC, LAnchorMidi: Integer;
  LLink: TReplyLink;
  LUseSopranoFallback: Boolean;
  LLeadCountInWin, LPrevPitch, LIntervalCount, LDistinctCount, LAttackSteps, LHoldSteps: Integer;
  LPitch, LVel, LRel, LCurRole, LPrevRole, LDensIdx: Integer;
  LIntervalSum, LScore, LRowSum, LWeightSum: Double;
  LFrame: TChordFrame;
  LCand: TLearnedMotifItem;
  LExample: TMotifExample;
  LCands: array of TCandidateMotif;
  LSeenPC: array[-12..24] of Boolean;
  LMerged: Boolean;
  LMaxKeep: Integer;
  LTmp: TCandidateMotif;
  LTag: String;
  LIsAcoustic, LIsRock, LIsSpaciousBlues, LAllowDrums: Boolean;
  LMinA, LMaxA, LMinP, LMaxP, LSpanP, LShaped: Integer;
  { [v54-LRN-01/02] Universal contiguity, metric-anchor, cadence & phrase-space trackers }
  LFirstActive, LLastActive, LRunCount, LCurRun, LMaxRun, LOneStepBlips, LCurRestRun: Integer;
  LCadPC: Integer;
  LCadStable, LCadHeld, LLeftRest2, LRightRest2: Boolean;
  LPhraseRunSum, LBreathRunSum, LDynSpanSum: Double;
  LPhraseRunTotal, LBreathRunTotal, LTotalWinStarts, LStrongStartTotal, LCadStableTotal: Integer;
  LHasGestures: Boolean;
  LMovingAnchor: Integer;
  LSubRunStepTotal, LActiveLeadStepTotal, LOffBeatWinTotal, LDynSpanCount, LCandSubRuns: Integer;
  LHasSharedRiff: Boolean;
  LSharedSteps, LSharedMoves, LBassPC: Integer;
begin
  Result := DefaultLearnedMotifBank;
  LTotalCells := Length(AGrid.Frames);
  if LTotalCells < 16 then Exit;
  LHasGestures := (Length(AGrid.LeadGestures) = LTotalCells);

  LTag := Trim(AOrigin);
  if LTag = '' then LTag := 'corpus-recording';
  LAllowDrums := ProductionKitEligible(AProfile);
  LIsAcoustic := AProfile.Valid and (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]);
  LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50);

  SetLength(LCands, 0);
  LRootPC := 0;
  LPrevRole := -1;
  LPhraseRunSum := 0.0;
  LBreathRunSum := 0.0;
  LPhraseRunTotal := 0;
  LBreathRunTotal := 0;
  LTotalWinStarts := 0;
  LStrongStartTotal := 0;
  LCadStableTotal := 0;
  LSubRunStepTotal := 0;
  LActiveLeadStepTotal := 0;
  LOffBeatWinTotal := 0;
  LDynSpanSum := 0.0;
  LDynSpanCount := 0;

  // Slide downbeat-aligned 2-bar (16-step) windows with hop = 8 cells
  LStart := ComputeMusicalGridDownbeatShift(AGrid, LAllowDrums);
  if LTotalCells - LStart < 16 then
    LStart := 0;
  while LStart + 16 <= LTotalCells do
  begin
    // Check if Role 2 (Lead) has notes in this 16-step window. Only fall back to
    // the soprano (top) voice of Harmony on drumless solo-acoustic pieces (piano/strings);
    // on banded/electronic mixes, sparse/absent Lead is genuine breathing space (tacet)!
    LLeadCountInWin := 0;
    for S := 0 to 15 do
    begin
      LFrame := AGrid.Frames[LStart + S];
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
        Inc(LLeadCountInWin);
    end;
    LUseSopranoFallback := (LLeadCountInWin < 2) and LIsAcoustic and (not LAllowDrums);

    LCand := Default(TLearnedMotifItem);
    LCand.SourceTag := LTag;
    LExample := Default(TMotifExample);
    if (LStart + 16 < Length(AGrid.CellOffsets)) and (AGrid.SourceId <> '') then
    begin
      if AInstrumental then
      begin
        LExample.Recurrence := MeasureMotifReturn(AGrid, LStart);
        if not LUseSopranoFallback then
          for S := 0 to 15 do
          begin
            C := LStart + S;
            if (Length(AGrid.Known) > 0) and
               ((C >= Length(AGrid.Known)) or not AGrid.Known[C]) then Continue;
            if Length(AGrid.Frames[C]) < 3 then Continue;
            with AGrid.Frames[C][2] do
              if (Action = caAttack) and (Length(Tones) > 0) then
              begin
                Include(LExample.Lead.Known, S);
                if (SharedPartners(AGrid.Frames[C], LBassPC) and RiffLead) <> 0 then
                  Include(LExample.Lead.BassMatches, S);
                if (Length(AGrid.BackingBreaks) = LTotalCells) and AGrid.BackingBreaks[C] then
                begin
                  Include(LExample.Lead.BackingBreaks, S);
                  if Length(AGrid.LeadPairs) = LTotalCells then
                  begin
                    LExample.Lead.Pairs[S] := AGrid.LeadPairs[C];
                    if (S = 0) or not ((S - 1) in LExample.Lead.BackingBreaks) then
                      LExample.Lead.Pairs[S][0].Approach := 0;
                  end;
                end;
                LExample.Lead.Pitch[S] := Tones[High(Tones)].Pitch;
              end;
          end;
      end;
      LExample.SourceId := AGrid.SourceId;
      LExample.SampleRate := AGrid.SampleRate;
      LExample.FirstFrame := AGrid.SourceOffset + AGrid.CellOffsets[LStart];
      LExample.EndFrame := AGrid.SourceOffset + AGrid.CellOffsets[LStart + 16];
      if AInstrumental and LAllowDrums then ObserveMotifBacking(AGrid, LStart, LExample);
      if AInstrumental and (Length(AGrid.ReplyLinks) = LTotalCells) then
        for S := 0 to 15 do
        begin
          LLink := AGrid.ReplyLinks[LStart + S];
          if (LLink.First <> LStart + S) or
             (LLink.Similarity1000 <= LExample.ReplyLink.Similarity1000) then Continue;
          Dec(LLink.First, LStart);
          Dec(LLink.Second, LStart);
          if SupportsReplyLink(LExample.Lead, LLink, LExample.EndFrame - LExample.FirstFrame) then
            LExample.ReplyLink := LLink;
        end;
      LExample.ReplyLowPercent := ReplyLowPercent(AGrid, LStart, LExample.ReplyLink);
    end;
    LHasSharedRiff := AInstrumental and MineSharedRiff(AGrid, LStart, LCand.SharedRiff);

    { A moving harmonic series can drive the chord estimate itself. Measure
      those intervals against one anchor, or each change becomes unison. }
    LMovingAnchor := -1;
    for S := 0 to 15 do
    begin
      C := LStart + S;
      LFrame := AGrid.Frames[C];

      // Anchor chord root pitch class to active Harmony chord root (Role 1) when attacked,
      // falling back to Bass (Role 0) on bar downbeats (S=0,8) or when Harmony rests so
      // mid-bar Bass fifths/passing tones do not scramble Lead's chord-relative motif contour!
      if (Length(LFrame) > 1) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) then
        LRootPC := LFrame[1].Tones[0].Pitch mod 12
      else if (Length(LFrame) > 0) and (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) and
              ((S = 0) or (S = 8) or (Length(LFrame) <= 1) or (LFrame[1].Action = caRest)) then
        LRootPC := LFrame[0].Tones[0].Pitch mod 12;

      LPitch := -1;
      LVel := 76;
      LCand.Action[S] := lmsRest;
      if (not LUseSopranoFallback) and (Length(LFrame) > 2) and
         (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
      begin
        LPitch := LFrame[2].Tones[High(LFrame[2].Tones)].Pitch;
        LVel := LFrame[2].Tones[High(LFrame[2].Tones)].Velocity;
        if LFrame[2].Action = caAttack then LCand.Action[S] := lmsAttack
        else LCand.Action[S] := lmsHold;
      end
      else if LUseSopranoFallback and (Length(LFrame) > 1) and
              (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        LPitch := LFrame[1].Tones[High(LFrame[1].Tones)].Pitch;
        LVel := LFrame[1].Tones[High(LFrame[1].Tones)].Velocity;
        if LFrame[1].Action = caAttack then LCand.Action[S] := lmsAttack
        else LCand.Action[S] := lmsHold;
      end;

      if (S = 0) and (LCand.Action[S] = lmsHold) then
        LCand.Action[S] := lmsAttack;
      if (S > 0) and (LCand.Action[S] = lmsHold) and (LCand.Action[S - 1] = lmsRest) then
        LCand.Action[S] := lmsAttack;

      if (LCand.Action[S] <> lmsRest) and (LPitch >= 0) then
      begin
        LAnchorMidi := 60 + LRootPC;
        if LHasGestures and not LUseSopranoFallback and
           ((AGrid.LeadGestures[C].ExprFlags and CLgfMoving) <> 0) then
        begin
          if LMovingAnchor < 0 then LMovingAnchor := LPitch;
          LAnchorMidi := LMovingAnchor;
        end;
        LRel := LPitch - LAnchorMidi;
        while LRel > 14 do Dec(LRel, 12);
        while LRel < -5 do Inc(LRel, 12);
        if LRel < -12 then LRel := -12
        else if LRel > 24 then LRel := 24;
        LCand.RelSemitone[S] := LRel;
        if (not LUseSopranoFallback) and LHasGestures then
        begin
          LCand.SubCount[S] := AGrid.LeadGestures[C].SubCount;
          LCand.SubOffsetQ[S] := AGrid.LeadGestures[C].SubOffsetQ;
          LCand.SubDelta1[S] := AGrid.LeadGestures[C].SubDelta1;
          LCand.SubDelta2[S] := AGrid.LeadGestures[C].SubDelta2;
          LCand.Touches[S] := AGrid.LeadGestures[C].Touches;
          LCand.ExprFlags[S] := AGrid.LeadGestures[C].ExprFlags;
          if (Length(AGrid.LeadConnections) = LTotalCells) and
             (LCand.Action[S] = lmsAttack) then
          begin
            LCand.ExprFlags[S] := LCand.ExprFlags[S] or
              (AGrid.LeadConnections[C] and (CLgfJoinSecond or CLgfJoinThird));
            if (S > 0) and (LCand.Action[S - 1] = lmsAttack) then
              LCand.ExprFlags[S] := LCand.ExprFlags[S] or (AGrid.LeadConnections[C] and CLgfJoinFirst);
          end;
          if (LVel = 96) and (AGrid.LeadGestures[C].VelRatio01 > 0.05) then
            LVel := Max(48, Min(122, Round(86.0 * AGrid.LeadGestures[C].VelRatio01)));
          if (LCand.ExprFlags[S] and CLgfBend) <> 0 then
            LVel := Max(LVel, 108);
        end;
        LCand.Accent[S] := Byte(Max(36, Min(126, LVel)));
      end
      else
      begin
        LCand.Action[S] := lmsRest;
        LCand.RelSemitone[S] := 0;
        LCand.Accent[S] := 0;
        LCand.SubCount[S] := 0;
        LCand.SubOffsetQ[S] := 0;
        LCand.SubDelta1[S] := 0;
        LCand.SubDelta2[S] := 0;
        LCand.ExprFlags[S] := 0;
      end;
    end;

    { [v54-LRN-01] Suppress low-confidence isolated 1-step pitch-tracker blips surrounded
      by >= 2 rest steps on both sides (preserves genuine loud stabs >= 92, all contiguous
      phrase notes, and measured sub-beat runs / off-beat pickups!). }
    for S := 0 to 15 do
    begin
      if (LCand.Action[S] = lmsAttack) and (LCand.Accent[S] < 92) and
         (LCand.SubCount[S] <= 1) and (LCand.SubOffsetQ[S] = 0) then
      begin
        LLeftRest2 := ((S = 0) or (LCand.Action[S - 1] = lmsRest)) and
                      ((S <= 1) or (LCand.Action[S - 2] = lmsRest));
        LRightRest2 := ((S = 15) or (LCand.Action[S + 1] = lmsRest)) and
                       ((S >= 14) or (LCand.Action[S + 2] = lmsRest));
        if LLeftRest2 and LRightRest2 then
        begin
          LCand.Action[S] := lmsRest;
          LCand.RelSemitone[S] := 0;
          LCand.Accent[S] := 0;
          LCand.SubCount[S] := 0;
          LCand.SubOffsetQ[S] := 0;
          LCand.SubDelta1[S] := 0;
          LCand.SubDelta2[S] := 0;
          LCand.Touches[S] := Default(TLeadTouches);
          LCand.ExprFlags[S] := 0;
        end;
      end;
    end;

    if LExample.SourceId <> '' then
    begin
      { Capture after cleaning. A missing step in a measured passage is
        silent evidence, never permission to borrow from another take. }
      if AInstrumental and LHasGestures then
      begin
        SetLength(LExample.TouchSteps, 16);
        for S := 0 to 15 do
        begin
          C := LStart + S;
          if LUseSopranoFallback or (LCand.Action[S] = lmsRest) or
             (LCand.SubCount[S] = 0) or ((Length(AGrid.Known) > 0) and
             ((C >= Length(AGrid.Known)) or not AGrid.Known[C])) then Continue;
          with LExample.TouchSteps[S] do
          begin
            { A playable motif restarts a hold cut by the window or a
              gap. Keep the recorded gesture tied to the actual event.
              A generated restart must not become evidence of a pick. }
            if AGrid.Frames[C][2].Action = caHold then Action := lmsHold
            else Action := lmsAttack;
            SubCount := LCand.SubCount[S];
            SubOffsetQ := LCand.SubOffsetQ[S];
            SubDelta1 := LCand.SubDelta1[S];
            SubDelta2 := LCand.SubDelta2[S];
            Touches := LCand.Touches[S];
          end;
        end;
      end;
      AddMotifExample(LCand, LExample);
    end;

    { Pass 2: Compute exact post-cleanup melodic, contiguity, metric & cadence stats }
    for I := -12 to 24 do LSeenPC[I] := False;
    LPrevPitch := -999;
    LIntervalSum := 0.0;
    LIntervalCount := 0;
    LDistinctCount := 0;
    LAttackSteps := 0;
    LHoldSteps := 0;
    LCand.ActiveSteps := 0;
    LCand.RestSteps := 0;
    LFirstActive := -1;
    LLastActive := -1;
    LRunCount := 0;
    LCurRun := 0;
    LMaxRun := 0;
    LOneStepBlips := 0;
    LCurRestRun := 0;
    LCandSubRuns := 0;

    for S := 0 to 15 do
    begin
      if (S > 0) and (LCand.Action[S] = lmsHold) and (LCand.Action[S - 1] = lmsRest) then
        LCand.Action[S] := lmsAttack;

      if LCand.Action[S] <> lmsRest then
      begin
        Inc(LActiveLeadStepTotal);
        if LCand.SubCount[S] >= 2 then
        begin
          Inc(LCandSubRuns);
          Inc(LSubRunStepTotal);
        end;
        if LCurRestRun > 0 then
        begin
          if LFirstActive >= 0 then
          begin
            LBreathRunSum := LBreathRunSum + LCurRestRun;
            Inc(LBreathRunTotal);
          end;
          LCurRestRun := 0;
        end;
        if LCurRun = 0 then Inc(LRunCount);
        Inc(LCurRun);
        if LCurRun > LMaxRun then LMaxRun := LCurRun;
        if LFirstActive < 0 then LFirstActive := S;
        LLastActive := S;

        LRel := LCand.RelSemitone[S];
        Inc(LCand.ActiveSteps);
        if LCand.Action[S] = lmsAttack then
          Inc(LAttackSteps)
        else
          Inc(LHoldSteps);
        if not LSeenPC[LRel] then
        begin
          LSeenPC[LRel] := True;
          Inc(LDistinctCount);
        end;
        if (LCand.Action[S] = lmsAttack) and (LPrevPitch > -900) then
        begin
          LIntervalSum := LIntervalSum + Abs(LRel - LPrevPitch);
          Inc(LIntervalCount);
        end;
        LPrevPitch := LRel;
      end
      else
      begin
        if LCurRun > 0 then
        begin
          if LCurRun = 1 then Inc(LOneStepBlips);
          LPhraseRunSum := LPhraseRunSum + LCurRun;
          Inc(LPhraseRunTotal);
          LCurRun := 0;
        end;
        Inc(LCurRestRun);
        Inc(LCand.RestSteps);
      end;
    end;
    if LCurRun > 0 then
    begin
      if LCurRun = 1 then Inc(LOneStepBlips);
      LPhraseRunSum := LPhraseRunSum + LCurRun;
      Inc(LPhraseRunTotal);
    end;
    if (LCurRestRun > 0) and (LFirstActive >= 0) then
    begin
      LBreathRunSum := LBreathRunSum + LCurRestRun;
      Inc(LBreathRunTotal);
    end;

    LCadStable := False;
    LCadHeld := False;
    if (LFirstActive >= 0) and (LLastActive >= 0) then
    begin
      Inc(LTotalWinStarts);
      if (LFirstActive in [0, 4, 7, 8, 12, 15]) and (LCand.SubOffsetQ[LFirstActive] = 0) then
        Inc(LStrongStartTotal)
      else
        Inc(LOffBeatWinTotal);
      LCadPC := ((LCand.RelSemitone[LLastActive] mod 12) + 12) mod 12;
      LCadStable := LCadPC in [0, 3, 4, 7];
      LCadHeld := (LCand.Action[LLastActive] = lmsHold);
      if LCadStable then
        Inc(LCadStableTotal);
    end;

    LCand.DistinctPitches := Byte(LDistinctCount);
    if LIntervalCount > 0 then
      LCand.MeanInterval := LIntervalSum / LIntervalCount
    else
      LCand.MeanInterval := 0.0;

    { When audio-extracted canonical velocity quantization collapsed all motif
      accents to a flat value (e.g. every step = 96), restore expressive phrase
      contouring (metric downbeat emphasis, melodic peak lift, softer pickups)
      without overwriting genuine MIDI/source velocity variance! }
    LMinA := 127; LMaxA := 0;
    LMinP := 999; LMaxP := -999;
    for S := 0 to 15 do
      if LCand.Action[S] = lmsAttack then
      begin
        if LCand.Accent[S] < LMinA then LMinA := LCand.Accent[S];
        if LCand.Accent[S] > LMaxA then LMaxA := LCand.Accent[S];
        if LCand.RelSemitone[S] < LMinP then LMinP := LCand.RelSemitone[S];
        if LCand.RelSemitone[S] > LMaxP then LMaxP := LCand.RelSemitone[S];
      end;
    if (LAttackSteps >= 2) and (LMaxA > LMinA) then
    begin
      LDynSpanSum := LDynSpanSum + Min(1.0, ToFloat64(LMaxA - LMinA) / 56.0);
      Inc(LDynSpanCount);
    end;
    if (LAttackSteps >= 2) and (LMaxA - LMinA <= 4) then
    begin
      LSpanP := Max(1, LMaxP - LMinP);
      for S := 0 to 15 do
        if LCand.Action[S] <> lmsRest then
        begin
          LShaped := Integer(LCand.Accent[S]);
          // Metric pocket weight: strong phrase/bar downbeats, softer off-beats
          if (S = 0) or (S = 8) then Inc(LShaped, 10)
          else if (S = 4) or (S = 12) then Inc(LShaped, 3)
          else if (S and 1) = 1 then Dec(LShaped, 14)
          else Dec(LShaped, 5);
          // Natural melodic contour swell toward the phrase's highest pitch
          if LMaxP > LMinP then
            Inc(LShaped, Round(((LCand.RelSemitone[S] - LMinP) / ToFloat64(LSpanP) - 0.5) * 14.0));
          // Gentle taper on trailing pickup steps
          if S >= 13 then Dec(LShaped, 8);
          LCand.Accent[S] := Byte(Max(52, Min(118, LShaped)));
        end;
    end;

    // Observe phrase density & role statistics on every 2-bar window
    // Classify density from fresh note attacks (not held sustain tails!) so dreamy
    // sustained Rhodes/lo-fi melodies stay lyrical/sparse instead of driving_peak.
    Inc(Result.SourcePhraseCount);
    if (LCand.ActiveSteps <= 2) or (LAttackSteps <= 1) then
      LDensIdx := SL_DENS_TACET
    else if LAttackSteps <= 5 then
      LDensIdx := SL_DENS_SPARSE_SING
    else if LAttackSteps <= 9 then
      LDensIdx := SL_DENS_LYRICAL_HOOK
    else
      LDensIdx := SL_DENS_DRIVING_PEAK;
    Result.DensityWeights[LDensIdx] := Result.DensityWeights[LDensIdx] + 1.0;

    if LHasSharedRiff then
      LCurRole := SL_ROLE_LEARNED_MOTIF
    else if LCand.ActiveSteps <= 2 then
      LCurRole := SL_ROLE_BREATH
    else if (LDistinctCount >= 3) and (LCand.ActiveSteps >= 4) then
    begin
      if (Result.SourcePhraseCount mod 3) = 0 then
        LCurRole := SL_ROLE_LEARNED_VAR
      else
        LCurRole := SL_ROLE_LEARNED_MOTIF;
    end
    else if LIsAcoustic then
      LCurRole := SL_ROLE_NATIVE_FOLLOW
    else if LIsSpaciousBlues then
      LCurRole := SL_ROLE_BLUES_VOCAL
    else if LIsRock then
      LCurRole := SL_ROLE_RIFF_UNISON
    else
      LCurRole := SL_ROLE_CALL_RESP;

    Result.RoleWeights[LCurRole] := Result.RoleWeights[LCurRole] + 1.0;
    if LPrevRole >= 0 then
      Result.RoleTrans[LPrevRole, LCurRole] := Result.RoleTrans[LPrevRole, LCurRole] + 1.0;
    LPrevRole := LCurRole;

    // Score candidate motif singability, metric anchoring, contiguity & cadential closure
    if LHasSharedRiff or
       ((LCand.ActiveSteps >= 3) and (LDistinctCount >= 2) and (LMaxRun >= 2)) then
    begin
      LScore := 1.0;
      // Reward melodic pitch variety
      LScore := LScore + Min(5.0, LDistinctCount * 0.95);
      // Reward sustained lyrical notes (holds)
      if LHoldSteps >= 2 then
        LScore := LScore + 1.6
      else if LHoldSteps >= 1 then
        LScore := LScore + 0.6;
      // Reward natural musical breathing (3..10 rest steps out of 16)
      if (LCand.RestSteps >= 3) and (LCand.RestSteps <= 10) then
        LScore := LScore + 2.4
      else if LCand.RestSteps >= 1 then
        LScore := LScore + 1.0;
      // [v54-LRN-01 / v59] Reward clear phrase starts & genuine sub-beat runs/pickups
      if LFirstActive in [0, 8] then
        LScore := LScore + 2.0
      else if LFirstActive in [4, 7, 12, 15] then
        LScore := LScore + 1.3
      else if (LFirstActive >= 0) and ((LCand.SubOffsetQ[LFirstActive] > 0) or (LCand.SubCount[LFirstActive] >= 2)) then
        LScore := LScore + 1.0
      else if LFirstActive in [3, 6, 11, 14] then
        LScore := LScore + 0.2
      else
        LScore := LScore - 1.2;
      if LCandSubRuns >= 1 then
        LScore := LScore + 0.85 * Min(3, LCandSubRuns);
      // [v54-LRN-01] Reward contiguous melodic phrases & penalize fragmented 1-step confetti
      if (LMaxRun >= 4) and (LRunCount <= 2) then
        LScore := LScore + 2.0
      else if LMaxRun >= 3 then
        LScore := LScore + 0.8;
      if LRunCount >= 3 then
        LScore := LScore - 1.6 * ToFloat64(LRunCount - 2);
      if LOneStepBlips >= 1 then
        LScore := LScore - 1.1 * ToFloat64(LOneStepBlips);
      // [v54-LRN-01] Reward cadentially resolved phrase endings (chord-tone & held sustain)
      if LCadStable and LCadHeld then
        LScore := LScore + 2.0
      else if LCadStable then
        LScore := LScore + 1.0
      else if not LCadHeld then
        LScore := LScore - 1.5;
      // Reward singable / idiomatic stepwise melodic intervals (1.0..4.5 semitones average)
      if (LCand.MeanInterval >= 1.0) and (LCand.MeanInterval <= 4.5) then
        LScore := LScore + 2.2
      else if (LCand.MeanInterval >= 0.8) and (LCand.MeanInterval <= 5.5) then
        LScore := LScore + 1.0;
      // Penalize hyperactive chord-hopping chatter & wide jagged leaps
      if LAttackSteps >= 11 then
        LScore := LScore - 2.8;
      if LCand.MeanInterval > 5.5 then
        LScore := LScore - 2.0;
      if not LUseSopranoFallback then
        LScore := LScore + 0.8;
      { A moving bass/harmony phrase may have very little independent
        soprano motion. Score its own contiguous evidence on the same
        sixteen-step scale so a missing lead cannot erase the hook. }
      if LHasSharedRiff then
      begin
        LSharedSteps := 0;
        LSharedMoves := 0;
        for S := 0 to 15 do
          if LCand.SharedRiff[S].Partners <> 0 then
          begin
            Inc(LSharedSteps);
            if (S > 0) and
              ((LCand.SharedRiff[S].Partners and LCand.SharedRiff[S - 1].Partners) <> 0) and
              (LCand.SharedRiff[S].Semitones <> LCand.SharedRiff[S - 1].Semitones) then
              Inc(LSharedMoves);
          end;
        LScore := Max(LScore, LSharedSteps + Min(5, LSharedMoves));
      end;
      if LScore < 0.25 then
        LScore := 0.25;

      LCand.Weight := 1.0;
      LMerged := False;
      for I := 0 to High(LCands) do
      begin
        if MotifSimilarity(LCands[I].Item, LCand) >= 0.84 then
        begin
          LCands[I].Item.Weight := LCands[I].Item.Weight + 1.0;
          MergeMotifExamples(LCands[I].Item, LCand);
          if LScore > LCands[I].Score then
            LCands[I].Score := LScore;
          LMerged := True;
          Break;
        end;
      end;
      if not LMerged then
      begin
        K := Length(LCands);
        SetLength(LCands, K + 1);
        LCands[K].Item := LCand;
        LCands[K].Score := LScore;
        if AInstrumental and (LCand.ExampleCount > 0) then
          LCands[K].RepeatedAttacks := RepeatedLeadAttacks(AGrid, LStart, LCand.Examples[0]);
      end;
    end;

    Inc(LStart, 8);
  end;

  if Result.SourcePhraseCount < 1 then Exit;

  { A varied return contributes only the fraction of the 16 steps with
    corroborated attacks. Already merged repetitions have full observations. }
  for I := 0 to High(LCands) do
    if LCands[I].Item.Weight = 1.0 then
      LCands[I].Item.Weight := 1.0 + LCands[I].RepeatedAttacks / 16.0;

  // Sort candidates by (Score * Sqrt(Weight)) descending
  for I := 0 to High(LCands) - 1 do
    for J := I + 1 to High(LCands) do
      if (LCands[J].Score * Sqrt(LCands[J].Item.Weight)) >
         (LCands[I].Score * Sqrt(LCands[I].Item.Weight)) then
      begin
        LTmp := LCands[I];
        LCands[I] := LCands[J];
        LCands[J] := LTmp;
      end;

  LMaxKeep := Min(8, Length(LCands));
  SetLength(Result.Motifs, LMaxKeep);
  LWeightSum := 0.0;
  for I := 0 to LMaxKeep - 1 do
  begin
    Result.Motifs[I] := LCands[I].Item;
    Result.Motifs[I].Weight := LCands[I].Score * Sqrt(LCands[I].Item.Weight);
    LWeightSum := LWeightSum + Result.Motifs[I].Weight;
  end;
  if LWeightSum > 1e-9 then
    for I := 0 to LMaxKeep - 1 do
      Result.Motifs[I].Weight := Result.Motifs[I].Weight / LWeightSum;

  // Normalize role & density distributions
  NormalizeVector(Result.RoleWeights);
  NormalizeVector(Result.DensityWeights);
  for I := 0 to StyleRoleCount - 1 do
  begin
    LRowSum := 0.0;
    for J := 0 to StyleRoleCount - 1 do LRowSum := LRowSum + Result.RoleTrans[I, J];
    if LRowSum > 1e-9 then
      for J := 0 to StyleRoleCount - 1 do Result.RoleTrans[I, J] := Result.RoleTrans[I, J] / LRowSum;
  end;

  if LPhraseRunTotal > 0 then
    Result.MeanPhraseSteps := Max(2.0, Min(16.0, LPhraseRunSum / ToFloat64(LPhraseRunTotal)));
  if LBreathRunTotal > 0 then
    Result.MeanBreathSteps := Max(1.0, Min(16.0, LBreathRunSum / ToFloat64(LBreathRunTotal)));
  if LTotalWinStarts > 0 then
  begin
    Result.StrongBeatOnsetRatio := Max(0.0, Min(1.0, ToFloat64(LStrongStartTotal) / ToFloat64(LTotalWinStarts)));
    Result.CadenceToneRatio := Max(0.0, Min(1.0, ToFloat64(LCadStableTotal) / ToFloat64(LTotalWinStarts)));
    Result.OffBeatEntryRatio := Max(0.0, Min(1.0, ToFloat64(LOffBeatWinTotal) / ToFloat64(LTotalWinStarts)));
  end;
  if LActiveLeadStepTotal > 0 then
    Result.SubBeatRunRatio := Max(0.0, Min(1.0, ToFloat64(LSubRunStepTotal) / ToFloat64(LActiveLeadStepTotal)));
  if LDynSpanCount > 0 then
    Result.DynamicContourSpan := Max(0.0, Min(1.0, LDynSpanSum / ToFloat64(LDynSpanCount)));

  if AInstrumental then
    Result.UnisonRiffRatio01 := MeasureSharedMotion(AGrid);

  Result.Valid := (Length(Result.Motifs) > 0) or (Result.SourcePhraseCount >= 2);
  Result.OriginSummary := LTag;
end;

function LearnMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String): TLearnedMotifBank;
begin
  Result := MineMotifBank(AGrid, AProfile, AOrigin, True);
end;

function LearnVocalMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String): TLearnedMotifBank;
var
  LVoxGrid: TProposedMusicalGrid;
  I, LActiveCnt: Integer;
begin
  Result := DefaultLearnedMotifBank;
  if (Length(AGrid.VocalCells) < 16) or (Length(AGrid.VocalCells) <> Length(AGrid.Frames)) then Exit;
  LActiveCnt := 0;
  for I := 0 to High(AGrid.VocalCells) do
    if (AGrid.VocalCells[I].Action <> caRest) and (AGrid.VocalCells[I].Pitch >= 45) then
      Inc(LActiveCnt);
  if LActiveCnt < 2 then Exit;

  LVoxGrid := CopyProposedMusicalGrid(AGrid);
  LVoxGrid.LeadConnections := nil;
  SetLength(LVoxGrid.LeadGestures, Length(AGrid.VocalCells));
  for I := 0 to High(AGrid.VocalCells) do
  begin
    LVoxGrid.LeadGestures[I] := AGrid.VocalCells[I].Gesture;
    if Length(LVoxGrid.Frames[I]) < 3 then
      SetLength(LVoxGrid.Frames[I], 3);
    if (AGrid.VocalCells[I].Action <> caRest) and (AGrid.VocalCells[I].Pitch >= 45) then
    begin
      LVoxGrid.Frames[I][2].Action := AGrid.VocalCells[I].Action;
      SetLength(LVoxGrid.Frames[I][2].Tones, 1);
      LVoxGrid.Frames[I][2].Tones[0].Pitch := AGrid.VocalCells[I].Pitch;
      LVoxGrid.Frames[I][2].Tones[0].Velocity := Max(36, Min(122, AGrid.VocalCells[I].Velocity));
      LVoxGrid.Known[I] := True;
    end
    else
    begin
      LVoxGrid.Frames[I][2].Action := caRest;
      LVoxGrid.Frames[I][2].Tones := nil;
    end;
  end;
  if Trim(AOrigin) <> '' then
    Result := MineMotifBank(LVoxGrid, AProfile, Trim(AOrigin) + ' [vocal]', False)
  else
    Result := MineMotifBank(LVoxGrid, AProfile, 'vocal-track', False);
  Result.Policy := 'wfc-vocal-motif-bank-v1';
end;

function FormatBlendedOrigin(const ALabels: array of String;
  const AWeights: array of Double): String;
var
  LNames: array of String;
  LWts: array of Double;
  I, J, K: Integer;
  LLabel: String;
  LW, LSum: Double;
  LFound: Boolean;
begin
  Result := '';
  LNames := nil;
  LWts := nil;
  LSum := 0.0;
  for I := 0 to High(ALabels) do
  begin
    LLabel := Trim(ALabels[I]);
    if LLabel = '' then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSum := LSum + LW;
    LFound := False;
    for J := 0 to High(LNames) do
      if LNames[J] = LLabel then
      begin
        LWts[J] := LWts[J] + LW;
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      K := Length(LNames);
      SetLength(LNames, K + 1);
      SetLength(LWts, K + 1);
      LNames[K] := LLabel;
      LWts[K] := LW;
    end;
  end;
  if (Length(LNames) = 0) or (LSum <= 1e-9) then Exit;
  if Length(LNames) = 1 then Exit(LNames[0]);
  for I := 0 to High(LNames) do
  begin
    if I > 0 then Result := Result + ' + ';
    Result := Result + Format('%d%% %s', [Round((LWts[I] / LSum) * 100.0), LNames[I]]);
  end;
end;

function BlendProductionCorpora(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double): TLearnedProductionCorpus;
begin
  Result := BlendProductionCorporaSegmented(ACorpora, AWeights, []);
end;

function SingleWindowCount(const AId: String; const ACount: Integer): TLearnedWindowCounts;
begin
  Result := nil;
  if (AId = '') or (ACount <= 0) then Exit;
  SetLength(Result, 1);
  Result[0].Id := AId;
  Result[0].Observations := ACount;
end;

{ Both inputs are sorted and unique. Preserve the ordinary aggregate for
  legacy parents and for competing analyses of the same window. Neither
  gives us a defensible distinct count. Never change a parent's rows. }
procedure UnionWindows(var ADest: TLearnedWindowCounts;
  const AIncoming: TLearnedWindowCounts; const AFirst: Boolean);
var
  Rows: TLearnedWindowCounts;
  I, J, N: Integer;
begin
  if AFirst then
  begin
    ADest := Copy(AIncoming);
    Exit;
  end;
  if (Length(ADest) = 0) or (Length(AIncoming) = 0) then
  begin
    ADest := nil;
    Exit;
  end;
  I := 0;
  J := 0;
  N := 0;
  SetLength(Rows, Length(ADest) + Length(AIncoming));
  while (I < Length(ADest)) or (J < Length(AIncoming)) do
  begin
    if (J >= Length(AIncoming)) or
       ((I < Length(ADest)) and (ADest[I].Id < AIncoming[J].Id)) then
    begin
      Rows[N] := ADest[I];
      Inc(I);
    end
    else
    begin
      if (I < Length(ADest)) and (ADest[I].Id = AIncoming[J].Id) then
      begin
        if ADest[I].Observations <> AIncoming[J].Observations then
        begin
          ADest := nil;
          Exit;
        end;
        Inc(I);
      end;
      Rows[N] := AIncoming[J];
      Inc(J);
    end;
    Inc(N);
    if N > MaximumLearnedWindowCounts then
    begin
      ADest := nil;
      Exit;
    end;
  end;
  SetLength(Rows, N);
  ADest := Rows;
end;

function CountObservations(const ARows: TLearnedWindowCounts): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(ARows) do Inc(Result, ARows[I].Observations);
end;

function PoolProductionCorpora(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double; const ASegmentIds: array of Integer;
  const AStyleParents: Boolean): TLearnedProductionCorpus;
const
  CEchoTaps: array[0..3] of Double = (0.50, 0.75, 1.00, 1.50);
var
  I, J, A, A2, T, T2, F, F2, X, X2, D, S, K, LBestTap, LCount, LIdx: Integer;
  LW, LSumW, LFeelSumW, LGrooveSumW, LFxSumW, LPhaseSumW, LRowSum, LBestDist, LDist, LR, LBestVote: Double;
  LDrumVelWeight: array[0..2, 0..7] of Double;
  LObservedWeight, LStepScale: Double;
  LEchoTapVotes: array[0..3] of Double;
  LSubVotes: array[1..6] of Double;
  LMeterVotes: array[2..7] of Double;
  LPIdx, LBestSub, LBestMet: Integer;
  LLabels: array of String;
  LWts: array of Double;
  LDensitySum, LDonorDens, LDonorPatWeightSum: Double;
  LPatPool: TLearnedDrumPatterns;
  LPatItem, LPatTmp: TLearnedDrumPattern;
  LPocketPool: TLearnedTwoBarPockets;
  LPocketItem, LPocketTmp: TLearnedTwoBarPocket;
  LPocketDup: Boolean;
  LDonorPocketW: Double;
  LPatQuota: Integer;
  LPatMerged, LSameSeg: Boolean;
  LPrevValidIdx, LActiveStates: Integer;
  LSeamW, LSeamScale, LAvgSliceBars, LDiagCap, LDampMix, LSliceSpreadSum: Double;
  LMinSliceActive, LMaxSliceActive, LSliceActive: Double;
  LWithinSpreadSum, LFeelDwellSum, LChordExtSum, LPumpSum: Double;
  LFormSumW: Double;
  function MayMerge(const Left, Right: TLearnedDrumPattern): Boolean;
  var
    Step: Integer;
  begin
    { Neighbouring windows still elect representative drum bars. Saved
      styles have already done that reduction. Their bass and harmony choices
      must agree before pooling weight behind one representative. }
    if Left.UnknownSteps <> Right.UnknownSteps then Exit(False);
    if not AStyleParents then Exit(True);
    if (Left.SilentSteps <> Right.SilentSteps) or
       (Left.ChordRestMask <> Right.ChordRestMask) or
       (Left.HasBassPocket <> Right.HasBassPocket) then Exit(False);
    for Step := 0 to 7 do
      if (Left.ChordSteps[Step] <> Right.ChordSteps[Step]) or
         (Left.ChordAttacks[Step].Level <> Right.ChordAttacks[Step].Level) or
         (Left.ChordAttacks[Step].SpreadMS <> Right.ChordAttacks[Step].SpreadMS) or
         (Left.ChordReleases[Step] <> Right.ChordReleases[Step]) then Exit(False);
    if not Left.HasBassPocket then Exit(True);
    if (Left.BassCarryMask <> Right.BassCarryMask) or
       (Left.BassOptionalMask <> Right.BassOptionalMask) then Exit(False);
    for Step := 0 to 7 do
      if Left.BassSteps[Step] <> Right.BassSteps[Step] then Exit(False);
    Result := True;
  end;
begin
  Result := DefaultLearnedProductionCorpus;
  LSumW := 0.0;
  LFeelSumW := 0.0;
  LGrooveSumW := 0.0;
  LFxSumW := 0.0;
  LPhaseSumW := 0.0;
  LFormSumW := 0.0;
  LWithinSpreadSum := 0.0;
  LFeelDwellSum := 0.0;
  LChordExtSum := 0.0;
  LPumpSum := 0.0;
  for K := 0 to 3 do LEchoTapVotes[K] := 0.0;
  for K := 1 to 6 do LSubVotes[K] := 0.0;
  for K := 2 to 7 do LMeterVotes[K] := 0.0;
  for D := 0 to 2 do
    for S := 0 to 7 do
      LDrumVelWeight[D, S] := 0.0;
  LPatPool := nil;
  LPocketPool := nil;
  LCount := 0;
  for I := 0 to High(ACorpora) do
  begin
    if not ACorpora[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSumW := LSumW + LW;
    if ACorpora[I].HasLearnedTempoFeel then
      LFeelSumW := LFeelSumW + LW;
    if ACorpora[I].HasLearnedGroove then
      LGrooveSumW := LGrooveSumW + LW;
    if ACorpora[I].HasLearnedFxSpace then
      LFxSumW := LFxSumW + LW;
    if ACorpora[I].HasBeatPhase then
      LPhaseSumW := LPhaseSumW + LW;
    Inc(LCount);
  end;
  if (LCount = 0) or (LSumW <= 1e-9) then Exit;

  SetLength(LLabels, LCount);
  SetLength(LWts, LCount);
  LPatPool := nil;
  Result.ObservedMinTempoRatio := 1.0;
  Result.ObservedMaxTempoRatio := 1.0;
  Result.WithinSongTempoSpread := 0.0;
  Result.FeelDwellBars := 4.0;
  Result.ChordExtensionRatio01 := 0.0;
  Result.SidechainPump01 := 0.0;
  LIdx := 0;
  for I := 0 to High(ACorpora) do
  begin
    if not ACorpora[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LW := LW / LSumW;

    PoolEntryCues(Result.EntryCues, ACorpora[I].EntryCues, LW);
    UnionWindows(Result.WindowCounts, ACorpora[I].WindowCounts, LIdx = 0);
    Result.SourceBarCount := Result.SourceBarCount + ACorpora[I].SourceBarCount;
    Result.SourceClipCount := Result.SourceClipCount + Max(1, ACorpora[I].SourceClipCount);
    LLabels[LIdx] := ACorpora[I].OriginSummary;
    LWts[LIdx] := LW;
    Inc(LIdx);

    for A := 0 to StyleArcCount - 1 do
    begin
      Result.ArcWeights[A] := Result.ArcWeights[A] + LW * ACorpora[I].ArcWeights[A];
      for A2 := 0 to StyleArcCount - 1 do
        Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] + LW * ACorpora[I].ArcTrans[A, A2];
      for T := 0 to StyleTexCount - 1 do
        Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] + LW * ACorpora[I].ArcTexCooccur[A, T];
    end;
    for T := 0 to StyleTexCount - 1 do
    begin
      Result.TexWeights[T] := Result.TexWeights[T] + LW * ACorpora[I].TexWeights[T];
      for T2 := 0 to StyleTexCount - 1 do
        Result.TexTrans[T, T2] := Result.TexTrans[T, T2] + LW * ACorpora[I].TexTrans[T, T2];
    end;
    if ACorpora[I].HasLearnedTempoFeel and (LFeelSumW > 1e-9) then
    begin
      for F := 0 to StyleFeelCount - 1 do
      begin
        Result.FeelWeights[F] := Result.FeelWeights[F] + LW * ACorpora[I].FeelWeights[F];
        for F2 := 0 to StyleFeelCount - 1 do
          Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] + LW * ACorpora[I].FeelTrans[F, F2];
      end;
      for A := 0 to StyleArcCount - 1 do
        for F := 0 to StyleFeelCount - 1 do
          Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] + LW * ACorpora[I].ArcFeelCooccur[A, F];
      for T := 0 to StyleTexCount - 1 do
        for F := 0 to StyleFeelCount - 1 do
          Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] + LW * ACorpora[I].TexFeelCooccur[T, F];
      Result.TempoSpreadRatio := Result.TempoSpreadRatio + LW * ACorpora[I].TempoSpreadRatio;
      LWithinSpreadSum := LWithinSpreadSum + LW * ACorpora[I].WithinSongTempoSpread;
      LFeelDwellSum := LFeelDwellSum + LW * Max(1.0, ACorpora[I].FeelDwellBars);
      if ACorpora[I].ObservedMinTempoRatio < Result.ObservedMinTempoRatio then
        Result.ObservedMinTempoRatio := ACorpora[I].ObservedMinTempoRatio;
      if ACorpora[I].ObservedMaxTempoRatio > Result.ObservedMaxTempoRatio then
        Result.ObservedMaxTempoRatio := ACorpora[I].ObservedMaxTempoRatio;
    end;
    LChordExtSum := LChordExtSum + LW * Clamp01(ACorpora[I].ChordExtensionRatio01);
    LPumpSum := LPumpSum + LW * Clamp01(ACorpora[I].SidechainPump01);
    if ACorpora[I].HasLearnedFxSpace and (LFxSumW > 1e-9) then
    begin
      for X := 0 to StyleFxCount - 1 do
      begin
        Result.FxWeights[X] := Result.FxWeights[X] + LW * ACorpora[I].FxWeights[X];
        for X2 := 0 to StyleFxCount - 1 do
          Result.FxTrans[X, X2] := Result.FxTrans[X, X2] + LW * ACorpora[I].FxTrans[X, X2];
      end;
      for A := 0 to StyleArcCount - 1 do
        for X := 0 to StyleFxCount - 1 do
          Result.ArcFxCooccur[A, X] := Result.ArcFxCooccur[A, X] + LW * ACorpora[I].ArcFxCooccur[A, X];
      for T := 0 to StyleTexCount - 1 do
        for X := 0 to StyleFxCount - 1 do
          Result.TexFxCooccur[T, X] := Result.TexFxCooccur[T, X] + LW * ACorpora[I].TexFxCooccur[T, X];
      Result.ObservedKeyBloom01 := Result.ObservedKeyBloom01 + LW * Clamp01(ACorpora[I].ObservedKeyBloom01);
      Result.ObservedModDepth01 := Result.ObservedModDepth01 + LW * Clamp01(ACorpora[I].ObservedModDepth01);
      LR := ACorpora[I].ObservedEchoBeatRatio;
      if (LR <= 0.1) or IsNan(LR) or IsInfinite(LR) then LR := 0.75;
      LBestTap := 1;
      LBestDist := 1e9;
      for K := 0 to 3 do
      begin
        LDist := Abs(LR - CEchoTaps[K]);
        if LDist < LBestDist then
        begin
          LBestDist := LDist;
          LBestTap := K;
        end;
      end;
      LEchoTapVotes[LBestTap] := LEchoTapVotes[LBestTap] + LW * (0.35 + Clamp01(ACorpora[I].FxWeights[SL_FX_DUB_ECHO]));
    end;
    if ACorpora[I].HasLearnedGroove and (LGrooveSumW > 1e-9) then
    begin
      LDensitySum := ACorpora[I].DrumBarDensity[0] + ACorpora[I].DrumBarDensity[1] + ACorpora[I].DrumBarDensity[2];
      for D := 0 to 2 do
      begin
        if LDensitySum > 1e-6 then
          LDonorDens := ACorpora[I].DrumBarDensity[D]
        else
        begin
          LDonorDens := 0.0;
          for S := 0 to 7 do
            LDonorDens := LDonorDens + ACorpora[I].DrumStepProb[D, S];
        end;
        Result.DrumBarDensity[D] := Result.DrumBarDensity[D] + LW * LDonorDens;
      end;
      for S := 0 to 7 do
      begin
        LObservedWeight := LW;
        if ACorpora[I].HasStepCoverage then
        begin
          Result.HasStepCoverage := True;
          LObservedWeight := LW * ACorpora[I].StepCoverage[S];
        end;
        Result.StepCoverage[S] := Result.StepCoverage[S] + LObservedWeight;
        Result.BassStepProb[S] := Result.BassStepProb[S] + LObservedWeight * ACorpora[I].BassStepProb[S];
        Result.ChordStepProb[S] := Result.ChordStepProb[S] + LObservedWeight * ACorpora[I].ChordStepProb[S];
        Result.HatDecayProb[S] := Result.HatDecayProb[S] + LW * ACorpora[I].HatDecayProb[S];
        Result.HatRingProb[S] := Result.HatRingProb[S] + LW * ACorpora[I].HatRingProb[S];
        for D := 0 to 2 do
        begin
          Result.DrumSuggestions[D, S] := Result.DrumSuggestions[D, S] + LW * ACorpora[I].DrumSuggestions[D, S];
          Result.DrumStepProb[D, S] := Result.DrumStepProb[D, S] + LW * ACorpora[I].DrumStepProb[D, S];
          Result.DrumGhostProb[D, S] := Result.DrumGhostProb[D, S] + LW * ACorpora[I].DrumGhostProb[D, S];
          Result.DrumStepVel[D, S] := Result.DrumStepVel[D, S] + LW * ACorpora[I].DrumStepProb[D, S] * ACorpora[I].DrumStepVel[D, S];
          LDrumVelWeight[D, S] := LDrumVelWeight[D, S] + LW * ACorpora[I].DrumStepProb[D, S];
        end;
      end;
      if Length(ACorpora[I].DrumPatterns) > 0 then
      begin
        { Weight the whole window before reserving core and fill slots.
          A short prefix can contain only fills even when every window
          has regular bars. Parent styles also pool shared ancestors
          before the final eight-pattern limit. }
        LPatQuota := Min(Length(ACorpora[I].DrumPatterns), MaximumLearnedDrumPatterns);
        LDonorPatWeightSum := 0.0;
        for J := 0 to LPatQuota - 1 do
          LDonorPatWeightSum := LDonorPatWeightSum + Max(0.01, ACorpora[I].DrumPatterns[J].Weight);
        for J := 0 to LPatQuota - 1 do
        begin
          LPatItem := ACorpora[I].DrumPatterns[J];
          LPatItem.Weight := LW * (Max(0.01, LPatItem.Weight) / Max(1e-6, LDonorPatWeightSum));
          LPatMerged := False;
          for K := 0 to High(LPatPool) do
          begin
            if (LPatPool[K].IsFill = LPatItem.IsFill) and MayMerge(LPatPool[K], LPatItem) and
               (DrumPatternSimilarity(LPatPool[K], LPatItem) >= 0.88) then
            begin
              LPatPool[K].Weight := LPatPool[K].Weight + LPatItem.Weight;
              LPatMerged := True;
              Break;
            end;
          end;
          if not LPatMerged then
          begin
            K := Length(LPatPool);
            SetLength(LPatPool, K + 1);
            LPatPool[K] := LPatItem;
          end;
        end;
      end;
      { Pool already-proven contiguous two-bar pockets strictly by source
        coordinates. Never synthesize cross-donor or cross-window seams, and
        block duplicate ancestry (overlapping spans on the same SourceId). }
      if Length(ACorpora[I].TwoBarPockets) > 0 then
      begin
        LDonorPocketW := 0.0;
        for J := 0 to High(ACorpora[I].TwoBarPockets) do
          if ValidLearnedTwoBarPocket(ACorpora[I].TwoBarPockets[J]) then
            LDonorPocketW := LDonorPocketW + Max(0.01, ACorpora[I].TwoBarPockets[J].Weight);
        if LDonorPocketW > 1e-9 then
          for J := 0 to High(ACorpora[I].TwoBarPockets) do
          begin
            if not ValidLearnedTwoBarPocket(ACorpora[I].TwoBarPockets[J]) then Continue;
            LPocketItem := ACorpora[I].TwoBarPockets[J];
            LPocketItem.Weight := LW * (Max(0.01, LPocketItem.Weight) / LDonorPocketW);
            LPocketDup := False;
            for K := 0 to High(LPocketPool) do
              if SameTwoBarPocketSpan(LPocketPool[K], LPocketItem) then
              begin
                { Duplicate ancestry from overlapping windows or shared parents
                  must never double-count weight or duplicate the relationship. }
                if LPocketItem.Weight > LPocketPool[K].Weight then
                  LPocketPool[K].Weight := LPocketItem.Weight;
                LPocketDup := True;
                Break;
              end;
            if not LPocketDup then
            begin
              K := Length(LPocketPool);
              SetLength(LPocketPool, K + 1);
              LPocketPool[K] := LPocketItem;
            end;
          end;
      end;
    end;
    Result.AvgBassAttacks := Result.AvgBassAttacks + LW * ACorpora[I].AvgBassAttacks;
    Result.AvgChordAttacks := Result.AvgChordAttacks + LW * ACorpora[I].AvgChordAttacks;
    Result.AvgChordPolyphony := Result.AvgChordPolyphony + LW * ACorpora[I].AvgChordPolyphony;
    Result.AvgLeadAttacks := Result.AvgLeadAttacks + LW * ACorpora[I].AvgLeadAttacks;
    Result.AvgDrumHits := Result.AvgDrumHits + LW * ACorpora[I].AvgDrumHits;
    Result.AvgDynamicSpread := Result.AvgDynamicSpread + LW * ACorpora[I].AvgDynamicSpread;
    if ACorpora[I].HasBeatPhase and (LPhaseSumW > 1e-9) then
    begin
      for D := 0 to 2 do
        for LPIdx := 0 to 11 do
          Result.BeatPhaseProb[D, LPIdx] := Result.BeatPhaseProb[D, LPIdx] + LW * Clamp01(ACorpora[I].BeatPhaseProb[D, LPIdx]);
      Result.LearnedTripletFeel01 := Result.LearnedTripletFeel01 + LW * Clamp01(ACorpora[I].LearnedTripletFeel01);
      Result.LearnedSyncopation01 := Result.LearnedSyncopation01 + LW * Clamp01(ACorpora[I].LearnedSyncopation01);
      Result.LearnedGallopFeel01 := Result.LearnedGallopFeel01 + LW * Clamp01(ACorpora[I].LearnedGallopFeel01);
      Result.LearnedRhythmicRest01 := Result.LearnedRhythmicRest01 + LW * Clamp01(ACorpora[I].LearnedRhythmicRest01);
      Result.LearnedMeterConfidence01 := Result.LearnedMeterConfidence01 + LW * Clamp01(ACorpora[I].LearnedMeterConfidence01);
      if ACorpora[I].LearnedPulseSubdiv in [1, 2, 3, 4, 6] then
        LSubVotes[ACorpora[I].LearnedPulseSubdiv] := LSubVotes[ACorpora[I].LearnedPulseSubdiv] + LW
      else
        LSubVotes[2] := LSubVotes[2] + LW;
      K := Max(2, Min(7, ACorpora[I].LearnedMeterNumerator));
      LMeterVotes[K] := LMeterVotes[K] + LW * (0.35 + Clamp01(ACorpora[I].LearnedMeterConfidence01));
    end;
    if ACorpora[I].FormTendencies.Valid then
    begin
      LFormSumW := LFormSumW + LW;
      Inc(Result.FormTendencies.ObservedBars, ACorpora[I].FormTendencies.ObservedBars);
      Inc(Result.FormTendencies.ObservedTransitions, ACorpora[I].FormTendencies.ObservedTransitions);
      Result.FormTendencies.OpeningSparsity01 := Result.FormTendencies.OpeningSparsity01 +
        LW * Clamp01(ACorpora[I].FormTendencies.OpeningSparsity01);
      Result.FormTendencies.ContrastCadenceBars := Result.FormTendencies.ContrastCadenceBars +
        LW * Max(1.0, Min(16.0, ACorpora[I].FormTendencies.ContrastCadenceBars));
      Result.FormTendencies.DynamicSpread01 := Result.FormTendencies.DynamicSpread01 +
        LW * Clamp01(ACorpora[I].FormTendencies.DynamicSpread01);
      Result.FormTendencies.DropRate01 := Result.FormTendencies.DropRate01 +
        LW * Clamp01(ACorpora[I].FormTendencies.DropRate01);
      Result.FormTendencies.LiftRate01 := Result.FormTendencies.LiftRate01 +
        LW * Clamp01(ACorpora[I].FormTendencies.LiftRate01);
      Result.FormTendencies.ChordChangeRate01 := Result.FormTendencies.ChordChangeRate01 +
        LW * Clamp01(ACorpora[I].FormTendencies.ChordChangeRate01);
      Result.FormTendencies.BassHoldRatio01 := Result.FormTendencies.BassHoldRatio01 +
        LW * Clamp01(ACorpora[I].FormTendencies.BassHoldRatio01);
      Result.FormTendencies.BassKitOffsetMs := Result.FormTendencies.BassKitOffsetMs +
        LW * Max(-250.0, Min(250.0, ACorpora[I].FormTendencies.BassKitOffsetMs));
    end;
  end;

  NormalizeVector(Result.ArcWeights);
  NormalizeVector(Result.TexWeights);

  { Universal multi-slice / multi-window inter-slice Markov transition synthesis:
    When learning from >= 2 sequential windows/clips (e.g. a 5-hour recording
    split into 30 s windows), each slice only observes intra-window bar pairs.
    Adding empirical boundary transitions between consecutive slices (proportional
    to 1 / AvgSliceBars) and gently damping absorbing >0.80 diagonals across
    actually-observed states prevents block-diagonal 1-texture / 1-arc collapse
    while preserving 100% pure single-state behavior when only 1 state exists. }
  if LCount >= 2 then
  begin
    LAvgSliceBars := Max(4.0, ToFloat64(Result.SourceBarCount) / ToFloat64(LCount));
    LSeamW := Max(0.06, Min(0.18, 1.25 / LAvgSliceBars));
    LSeamScale := LSeamW / Max(1, LCount - 1);
    LPrevValidIdx := -1;
    LMinSliceActive := 1e9;
    LMaxSliceActive := 0.0;
    LSliceSpreadSum := 0.0;
    for I := 0 to High(ACorpora) do
    begin
      if not ACorpora[I].Valid then Continue;
      if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
      if LW <= 0.0 then Continue;
      LSliceActive := ACorpora[I].ArcWeights[SL_ARC_PEAK] * 1.35 +
        ACorpora[I].ArcWeights[SL_ARC_LIFT] * 1.15 +
        ACorpora[I].ArcWeights[SL_ARC_PULSE] * 1.00 +
        ACorpora[I].ArcWeights[SL_ARC_INTRO] * 0.72 +
        ACorpora[I].ArcWeights[SL_ARC_RESOLVE] * 0.75 +
        ACorpora[I].ArcWeights[SL_ARC_DROP] * 0.55;
      if LSliceActive < LMinSliceActive then LMinSliceActive := LSliceActive;
      if LSliceActive > LMaxSliceActive then LMaxSliceActive := LSliceActive;
      if LPrevValidIdx >= 0 then
      begin
        LSameSeg := (Length(ASegmentIds) = 0) or
          ((LPrevValidIdx <= High(ASegmentIds)) and (I <= High(ASegmentIds)) and
           (ASegmentIds[LPrevValidIdx] = ASegmentIds[I]));
        if LSameSeg then
        begin
          for A := 0 to StyleArcCount - 1 do
            for A2 := 0 to StyleArcCount - 1 do
              Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] +
                LSeamScale * ACorpora[LPrevValidIdx].ArcWeights[A] * ACorpora[I].ArcWeights[A2];
          for T := 0 to StyleTexCount - 1 do
            for T2 := 0 to StyleTexCount - 1 do
              Result.TexTrans[T, T2] := Result.TexTrans[T, T2] +
                LSeamScale * ACorpora[LPrevValidIdx].TexWeights[T] * ACorpora[I].TexWeights[T2];
          if (LFeelSumW > 1e-9) and ACorpora[LPrevValidIdx].HasLearnedTempoFeel and ACorpora[I].HasLearnedTempoFeel then
            for F := 0 to StyleFeelCount - 1 do
              for F2 := 0 to StyleFeelCount - 1 do
                Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] +
                  LSeamScale * ACorpora[LPrevValidIdx].FeelWeights[F] * ACorpora[I].FeelWeights[F2];
          if (LFxSumW > 1e-9) and ACorpora[LPrevValidIdx].HasLearnedFxSpace and ACorpora[I].HasLearnedFxSpace then
            for X := 0 to StyleFxCount - 1 do
              for X2 := 0 to StyleFxCount - 1 do
                Result.FxTrans[X, X2] := Result.FxTrans[X, X2] +
                  LSeamScale * ACorpora[LPrevValidIdx].FxWeights[X] * ACorpora[I].FxWeights[X2];
        end;
      end;
      LPrevValidIdx := I;
    end;
    if LMaxSliceActive > LMinSliceActive then
    begin
      LSliceSpreadSum := Min(1.0, (LMaxSliceActive - LMinSliceActive) * 1.15);
      if LSliceSpreadSum > Result.AvgDynamicSpread then
        Result.AvgDynamicSpread := LSliceSpreadSum;
    end;
  end;

  if LFeelSumW > 1e-9 then
  begin
    Result.HasLearnedTempoFeel := True;
    NormalizeVector(Result.FeelWeights);
    if LFeelSumW < LSumW then
    begin
      Result.TempoSpreadRatio := Result.TempoSpreadRatio * (LSumW / LFeelSumW);
      Result.WithinSongTempoSpread := LWithinSpreadSum * (LSumW / LFeelSumW);
      Result.FeelDwellBars := Max(1.0, LFeelDwellSum * (LSumW / LFeelSumW));
    end
    else
    begin
      Result.WithinSongTempoSpread := LWithinSpreadSum;
      Result.FeelDwellBars := Max(1.0, LFeelDwellSum);
    end;
  end;
  Result.ChordExtensionRatio01 := Clamp01(LChordExtSum);
  Result.SidechainPump01 := Clamp01(LPumpSum);
  if LFxSumW > 1e-9 then
  begin
    Result.HasLearnedFxSpace := True;
    NormalizeVector(Result.FxWeights);
    if LFxSumW < LSumW then
    begin
      Result.ObservedKeyBloom01 := Clamp01(Result.ObservedKeyBloom01 * (LSumW / LFxSumW));
      Result.ObservedModDepth01 := Clamp01(Result.ObservedModDepth01 * (LSumW / LFxSumW));
    end
    else
    begin
      Result.ObservedKeyBloom01 := Clamp01(Result.ObservedKeyBloom01);
      Result.ObservedModDepth01 := Clamp01(Result.ObservedModDepth01);
    end;
    LBestTap := 1;
    LBestVote := -1.0;
    for K := 0 to 3 do
      if LEchoTapVotes[K] > LBestVote then
      begin
        LBestVote := LEchoTapVotes[K];
        LBestTap := K;
      end;
    Result.ObservedEchoBeatRatio := CEchoTaps[LBestTap];
  end;
  for A := 0 to StyleArcCount - 1 do
  begin
    LRowSum := 0.0;
    for A2 := 0 to StyleArcCount - 1 do LRowSum := LRowSum + Result.ArcTrans[A, A2];
    if LRowSum > 1e-9 then
      for A2 := 0 to StyleArcCount - 1 do Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] / LRowSum;

    LRowSum := 0.0;
    for T := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.ArcTexCooccur[A, T];
    if LRowSum > 1e-9 then
      for T := 0 to StyleTexCount - 1 do Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] / LRowSum;

    if Result.HasLearnedTempoFeel then
    begin
      LRowSum := 0.0;
      for F := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.ArcFeelCooccur[A, F];
      if LRowSum > 1e-9 then
        for F := 0 to StyleFeelCount - 1 do Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] / LRowSum;
    end;

    if Result.HasLearnedFxSpace then
    begin
      LRowSum := 0.0;
      for X := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.ArcFxCooccur[A, X];
      if LRowSum > 1e-9 then
        for X := 0 to StyleFxCount - 1 do Result.ArcFxCooccur[A, X] := Result.ArcFxCooccur[A, X] / LRowSum;
    end;
  end;
  for T := 0 to StyleTexCount - 1 do
  begin
    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.TexTrans[T, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.TexTrans[T, T2] := Result.TexTrans[T, T2] / LRowSum;

    if Result.HasLearnedTempoFeel then
    begin
      LRowSum := 0.0;
      for F := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.TexFeelCooccur[T, F];
      if LRowSum > 1e-9 then
        for F := 0 to StyleFeelCount - 1 do Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] / LRowSum;
    end;

    if Result.HasLearnedFxSpace then
    begin
      LRowSum := 0.0;
      for X := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.TexFxCooccur[T, X];
      if LRowSum > 1e-9 then
        for X := 0 to StyleFxCount - 1 do Result.TexFxCooccur[T, X] := Result.TexFxCooccur[T, X] / LRowSum;
    end;
  end;
  if Result.HasLearnedTempoFeel then
    for F := 0 to StyleFeelCount - 1 do
    begin
      LRowSum := 0.0;
      for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.FeelTrans[F, F2];
      if LRowSum > 1e-9 then
        for F2 := 0 to StyleFeelCount - 1 do Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] / LRowSum;
    end;
  if Result.HasLearnedFxSpace then
    for X := 0 to StyleFxCount - 1 do
    begin
      LRowSum := 0.0;
      for X2 := 0 to StyleFxCount - 1 do LRowSum := LRowSum + Result.FxTrans[X, X2];
      if LRowSum > 1e-9 then
        for X2 := 0 to StyleFxCount - 1 do Result.FxTrans[X, X2] := Result.FxTrans[X, X2] / LRowSum;
    end;

  { Anti-absorbing diagonal damping for multi-slice blended corpora: when >= 2
    distinct states have genuine learned weight (>= 0.04) yet a state's self-loop
    exceeds 0.80, mix a small share of the learned marginal distribution so the
    Markov chain remains ergodic across all learned sections/textures without
    inventing any unobserved state. }
  if LCount >= 2 then
  begin
    LDiagCap := 0.80;
    LActiveStates := 0;
    for A := 0 to StyleArcCount - 1 do
      if Result.ArcWeights[A] >= 0.04 then Inc(LActiveStates);
    if LActiveStates >= 2 then
      for A := 0 to StyleArcCount - 1 do
        if (Result.ArcWeights[A] >= 0.02) and (Result.ArcTrans[A, A] > LDiagCap) then
        begin
          LDampMix := Min(0.28, (Result.ArcTrans[A, A] - LDiagCap) * 1.35 + 0.08);
          LRowSum := 0.0;
          for A2 := 0 to StyleArcCount - 1 do
          begin
            Result.ArcTrans[A, A2] := (1.0 - LDampMix) * Result.ArcTrans[A, A2] +
              LDampMix * Result.ArcWeights[A2];
            LRowSum := LRowSum + Result.ArcTrans[A, A2];
          end;
          if LRowSum > 1e-9 then
            for A2 := 0 to StyleArcCount - 1 do
              Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] / LRowSum;
        end;

    LActiveStates := 0;
    for T := 0 to StyleTexCount - 1 do
      if Result.TexWeights[T] >= 0.04 then Inc(LActiveStates);
    if LActiveStates >= 2 then
      for T := 0 to StyleTexCount - 1 do
        if (Result.TexWeights[T] >= 0.02) and (Result.TexTrans[T, T] > LDiagCap) then
        begin
          LDampMix := Min(0.28, (Result.TexTrans[T, T] - LDiagCap) * 1.35 + 0.08);
          LRowSum := 0.0;
          for T2 := 0 to StyleTexCount - 1 do
          begin
            Result.TexTrans[T, T2] := (1.0 - LDampMix) * Result.TexTrans[T, T2] +
              LDampMix * Result.TexWeights[T2];
            LRowSum := LRowSum + Result.TexTrans[T, T2];
          end;
          if LRowSum > 1e-9 then
            for T2 := 0 to StyleTexCount - 1 do
              Result.TexTrans[T, T2] := Result.TexTrans[T, T2] / LRowSum;
        end;

    if Result.HasLearnedTempoFeel then
    begin
      LActiveStates := 0;
      for F := 0 to StyleFeelCount - 1 do
        if Result.FeelWeights[F] >= 0.04 then Inc(LActiveStates);
      if LActiveStates >= 2 then
        for F := 0 to StyleFeelCount - 1 do
          if (Result.FeelWeights[F] >= 0.02) and (Result.FeelTrans[F, F] > LDiagCap) then
          begin
            LDampMix := Min(0.25, (Result.FeelTrans[F, F] - LDiagCap) * 1.25 + 0.06);
            LRowSum := 0.0;
            for F2 := 0 to StyleFeelCount - 1 do
            begin
              Result.FeelTrans[F, F2] := (1.0 - LDampMix) * Result.FeelTrans[F, F2] +
                LDampMix * Result.FeelWeights[F2];
              LRowSum := LRowSum + Result.FeelTrans[F, F2];
            end;
            if LRowSum > 1e-9 then
              for F2 := 0 to StyleFeelCount - 1 do
                Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] / LRowSum;
          end;
    end;

    if Result.HasLearnedFxSpace then
    begin
      LActiveStates := 0;
      for X := 0 to StyleFxCount - 1 do
        if Result.FxWeights[X] >= 0.04 then Inc(LActiveStates);
      if LActiveStates >= 2 then
        for X := 0 to StyleFxCount - 1 do
          if (Result.FxWeights[X] >= 0.02) and (Result.FxTrans[X, X] > LDiagCap) then
          begin
            LDampMix := Min(0.25, (Result.FxTrans[X, X] - LDiagCap) * 1.25 + 0.06);
            LRowSum := 0.0;
            for X2 := 0 to StyleFxCount - 1 do
            begin
              Result.FxTrans[X, X2] := (1.0 - LDampMix) * Result.FxTrans[X, X2] +
                LDampMix * Result.FxWeights[X2];
              LRowSum := LRowSum + Result.FxTrans[X, X2];
            end;
            if LRowSum > 1e-9 then
              for X2 := 0 to StyleFxCount - 1 do
                Result.FxTrans[X, X2] := Result.FxTrans[X, X2] / LRowSum;
          end;
    end;
  end;
  if LGrooveSumW > 1e-9 then
  begin
    Result.HasLearnedGroove := True;
    LRowSum := LSumW / LGrooveSumW;
    for D := 0 to 2 do
      Result.DrumBarDensity[D] := Min(8.0, Max(0.0, Result.DrumBarDensity[D] * LRowSum));
    for S := 0 to 7 do
    begin
      LStepScale := LRowSum;
      if Result.HasStepCoverage then
      begin
        if Result.StepCoverage[S] > 0 then LStepScale := 1.0 / Result.StepCoverage[S]
        else LStepScale := 0.0;
        Result.StepCoverage[S] := Clamp01(Result.StepCoverage[S] * LRowSum);
      end;
      Result.BassStepProb[S] := Min(1.0, Result.BassStepProb[S] * LStepScale);
      Result.ChordStepProb[S] := Min(1.0, Result.ChordStepProb[S] * LStepScale);
      Result.HatDecayProb[S] := Min(1.0, Result.HatDecayProb[S] * LRowSum);
      Result.HatRingProb[S] := Min(Result.HatDecayProb[S], Result.HatRingProb[S] * LRowSum);
      for D := 0 to 2 do
      begin
        Result.DrumSuggestions[D, S] := Min(1.0, Result.DrumSuggestions[D, S] * LRowSum);
        Result.DrumStepProb[D, S] := Min(1.0, Result.DrumStepProb[D, S] * LRowSum);
        Result.DrumGhostProb[D, S] := Min(1.0, Result.DrumGhostProb[D, S] * LRowSum);
        if LDrumVelWeight[D, S] > 1e-9 then
          Result.DrumStepVel[D, S] := Min(1.0, Result.DrumStepVel[D, S] / LDrumVelWeight[D, S])
        else
          Result.DrumStepVel[D, S] := 0.0;
      end;
    end;
    if Length(LPatPool) > 0 then
    begin
      for I := 0 to High(LPatPool) - 1 do
        for J := I + 1 to High(LPatPool) do
          if LPatPool[J].Weight > LPatPool[I].Weight then
          begin
            LPatTmp := LPatPool[I];
            LPatPool[I] := LPatPool[J];
            LPatPool[J] := LPatTmp;
          end;
      Result.DrumPatterns := RepresentativeGrooves(LPatPool, AStyleParents);
    end;
    if Length(LPocketPool) > 0 then
    begin
      { Never let kit_unknown pockets from sparse/drumless slices evict measured
        active-kit two-bar pockets during multi-window/multi-parent blending. }
      for I := 0 to High(LPocketPool) - 1 do
        for J := I + 1 to High(LPocketPool) do
          if ((not (LPocketPool[J].BarA.KitUnknown or LPocketPool[J].BarB.KitUnknown)) and
              (LPocketPool[I].BarA.KitUnknown or LPocketPool[I].BarB.KitUnknown)) or
             (((LPocketPool[J].BarA.KitUnknown or LPocketPool[J].BarB.KitUnknown) =
               (LPocketPool[I].BarA.KitUnknown or LPocketPool[I].BarB.KitUnknown)) and
              ((LPocketPool[J].Weight > LPocketPool[I].Weight) or
               ((Abs(LPocketPool[J].Weight - LPocketPool[I].Weight) <= 1e-12) and
                ((LPocketPool[J].SourceId < LPocketPool[I].SourceId) or
                 ((LPocketPool[J].SourceId = LPocketPool[I].SourceId) and
                  (LPocketPool[J].FirstFrame < LPocketPool[I].FirstFrame)))))) then
          begin
            LPocketTmp := LPocketPool[I];
            LPocketPool[I] := LPocketPool[J];
            LPocketPool[J] := LPocketTmp;
          end;
      Result.TwoBarPockets := LPocketPool;
      RebuildGrooveTransitionsFromPockets(Result);
      if Length(Result.TwoBarPockets) > MaximumLearnedTwoBarPockets then
        SetLength(Result.TwoBarPockets, MaximumLearnedTwoBarPockets);
    end;
  end;

  if LPhaseSumW > 1e-9 then
  begin
    Result.HasBeatPhase := True;
    LRowSum := LSumW / LPhaseSumW;
    for D := 0 to 2 do
      for LPIdx := 0 to 11 do
        Result.BeatPhaseProb[D, LPIdx] := Clamp01(Result.BeatPhaseProb[D, LPIdx] * LRowSum);
    Result.LearnedTripletFeel01 := Clamp01(Result.LearnedTripletFeel01 * LRowSum);
    Result.LearnedSyncopation01 := Clamp01(Result.LearnedSyncopation01 * LRowSum);
    Result.LearnedGallopFeel01 := Clamp01(Result.LearnedGallopFeel01 * LRowSum);
    Result.LearnedRhythmicRest01 := Clamp01(Result.LearnedRhythmicRest01 * LRowSum);
    Result.LearnedMeterConfidence01 := Clamp01(Result.LearnedMeterConfidence01 * LRowSum);
    LBestSub := 2; LBestVote := -1.0;
    for K := 1 to 6 do
      if (K in [1, 2, 3, 4, 6]) and (LSubVotes[K] > LBestVote) then
      begin
        LBestVote := LSubVotes[K];
        LBestSub := K;
      end;
    Result.LearnedPulseSubdiv := LBestSub;
    LBestMet := 4; LBestVote := -1.0;
    for K := 2 to 7 do
      if LMeterVotes[K] > LBestVote then
      begin
        LBestVote := LMeterVotes[K];
        LBestMet := K;
      end;
    Result.LearnedMeterNumerator := LBestMet;
  end;

  if LFormSumW > 1e-9 then
  begin
    Result.FormTendencies.Valid := True;
    Result.FormTendencies.OpeningSparsity01 := Clamp01(Result.FormTendencies.OpeningSparsity01 / LFormSumW);
    Result.FormTendencies.ContrastCadenceBars := Max(1.0, Min(16.0, Result.FormTendencies.ContrastCadenceBars / LFormSumW));
    Result.FormTendencies.DynamicSpread01 := Clamp01(Result.FormTendencies.DynamicSpread01 / LFormSumW);
    Result.FormTendencies.DropRate01 := Clamp01(Result.FormTendencies.DropRate01 / LFormSumW);
    Result.FormTendencies.LiftRate01 := Clamp01(Result.FormTendencies.LiftRate01 / LFormSumW);
    Result.FormTendencies.ChordChangeRate01 := Clamp01(Result.FormTendencies.ChordChangeRate01 / LFormSumW);
    Result.FormTendencies.BassHoldRatio01 := Clamp01(Result.FormTendencies.BassHoldRatio01 / LFormSumW);
    Result.FormTendencies.BassKitOffsetMs := Max(-250.0, Min(250.0, Result.FormTendencies.BassKitOffsetMs / LFormSumW));
  end;

  if Length(Result.WindowCounts) > 0 then
  begin
    Result.SourceBarCount := CountObservations(Result.WindowCounts);
    Result.SourceClipCount := Length(Result.WindowCounts);
  end;
  Result.Valid := True;
  Result.OriginSummary := FormatBlendedOrigin(LLabels, LWts);
end;

function BlendProductionCorporaSegmented(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double;
  const ASegmentIds: array of Integer): TLearnedProductionCorpus;
begin
  Result := PoolProductionCorpora(ACorpora, AWeights, ASegmentIds, False);
end;

function BlendMotifBanks(const ABanks: array of TLearnedMotifBank;
  const AWeights: array of Double): TLearnedMotifBank;
var
  I, J, K, R, R2, D, LCount, LIdx, LQuota, LKeep: Integer;
  LW, LSumW, LRowSum, LDonorWeightSum, LFinalWeightSum: Double;
  LPhraseWSum, LBreathWSum, LStrongWSum, LCadWSum, LSubRunWSum, LOffBeatWSum, LDynSpanWSum: Double;
  LPool: TLearnedMotifItems;
  LTmp: TLearnedMotifItem;
  LLabels: array of String;
  LWts: array of Double;
  LExpand, LSkipped, LTagSeen, LDiverse: Boolean;
  LPicked: array of Boolean;
  LPickCount: Integer;
  LRetained: array[0..MaximumLearnedMotifs - 1] of Double;

  function DonorLimit(const AIndex: Integer; const AShare: Double): Integer;
  begin
    Result := Min(Length(ABanks[AIndex].Motifs), MaximumLearnedMotifs);
    if not LExpand then
      Result := Min(Result, Max(2, Round(AShare * MaximumLearnedMotifs) + 1));
  end;

  procedure CollectDonor(const I: Integer; const LW: Double);
  var
    LItem: TLearnedMotifItem;
    LQuota, J, K: Integer;
    LDonorWeightSum: Double;
    LMerged: Boolean;
  begin
    LQuota := DonorLimit(I, LW);
    if LQuota < Length(ABanks[I].Motifs) then LSkipped := True;
    LDonorWeightSum := 0.0;
    for J := 0 to LQuota - 1 do
      LDonorWeightSum := LDonorWeightSum + Max(0.01, ABanks[I].Motifs[J].Weight);

    for J := 0 to LQuota - 1 do
    begin
      LItem := ABanks[I].Motifs[J];
      LItem.Weight := LW * (Max(0.01, LItem.Weight) / Max(1e-6, LDonorWeightSum));
      LMerged := False;
      for K := 0 to High(LPool) do
      begin
        if (LPool[K].SourceTag = LItem.SourceTag) and (MotifSimilarity(LPool[K], LItem) >= 0.90) then
        begin
          LPool[K].Weight := LPool[K].Weight + LItem.Weight;
          MergeMotifExamples(LPool[K], LItem);
          LMerged := True;
          Break;
        end;
      end;
      if not LMerged then
      begin
        K := Length(LPool);
        SetLength(LPool, K + 1);
        LPool[K] := LItem;
      end;
    end;
  end;

begin
  Result := DefaultLearnedMotifBank;
  LExpand := False;
  LSkipped := False;
  LSumW := 0.0;
  LCount := 0;
  for I := 0 to High(ABanks) do
  begin
    if not ABanks[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSumW := LSumW + LW;
    Inc(LCount);
  end;
  if (LCount = 0) or (LSumW <= 1e-9) then Exit;

  LPool := nil;
  SetLength(LLabels, LCount);
  SetLength(LWts, LCount);
  LPhraseWSum := 0.0;
  LBreathWSum := 0.0;
  LStrongWSum := 0.0;
  LCadWSum := 0.0;
  LSubRunWSum := 0.0;
  LOffBeatWSum := 0.0;
  LDynSpanWSum := 0.0;
  LIdx := 0;
  for I := 0 to High(ABanks) do
  begin
    if not ABanks[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LW := LW / LSumW;

    for J := 0 to High(ABanks[I].Entrances) do
      KeepEntrance(Result, ABanks[I].Entrances[J]);
    UnionWindows(Result.WindowCounts, ABanks[I].WindowCounts, LIdx = 0);
    Result.SourcePhraseCount := Result.SourcePhraseCount + ABanks[I].SourcePhraseCount;
    { A donor with no shared motion still contributes its full blend weight. }
    Result.UnisonRiffRatio01 := Result.UnisonRiffRatio01 +
      LW * Clamp01(ABanks[I].UnisonRiffRatio01);
    if ABanks[I].MeanPhraseSteps > 0.0 then
    begin
      Result.MeanPhraseSteps := Result.MeanPhraseSteps + LW * ABanks[I].MeanPhraseSteps;
      LPhraseWSum := LPhraseWSum + LW;
    end;
    if ABanks[I].MeanBreathSteps > 0.0 then
    begin
      Result.MeanBreathSteps := Result.MeanBreathSteps + LW * ABanks[I].MeanBreathSteps;
      LBreathWSum := LBreathWSum + LW;
    end;
    if ABanks[I].StrongBeatOnsetRatio > 0.0 then
    begin
      Result.StrongBeatOnsetRatio := Result.StrongBeatOnsetRatio + LW * ABanks[I].StrongBeatOnsetRatio;
      LStrongWSum := LStrongWSum + LW;
    end;
    if ABanks[I].CadenceToneRatio > 0.0 then
    begin
      Result.CadenceToneRatio := Result.CadenceToneRatio + LW * ABanks[I].CadenceToneRatio;
      LCadWSum := LCadWSum + LW;
    end;
    if ABanks[I].SubBeatRunRatio > 0.0 then
    begin
      Result.SubBeatRunRatio := Result.SubBeatRunRatio + LW * ABanks[I].SubBeatRunRatio;
      LSubRunWSum := LSubRunWSum + LW;
    end;
    if ABanks[I].OffBeatEntryRatio > 0.0 then
    begin
      Result.OffBeatEntryRatio := Result.OffBeatEntryRatio + LW * ABanks[I].OffBeatEntryRatio;
      LOffBeatWSum := LOffBeatWSum + LW;
    end;
    if ABanks[I].DynamicContourSpan > 0.0 then
    begin
      Result.DynamicContourSpan := Result.DynamicContourSpan + LW * ABanks[I].DynamicContourSpan;
      LDynSpanWSum := LDynSpanWSum + LW;
    end;
    LLabels[LIdx] := ABanks[I].OriginSummary;
    LWts[LIdx] := LW;
    Inc(LIdx);

    for R := 0 to StyleRoleCount - 1 do
    begin
      Result.RoleWeights[R] := Result.RoleWeights[R] + LW * ABanks[I].RoleWeights[R];
      for R2 := 0 to StyleRoleCount - 1 do
        Result.RoleTrans[R, R2] := Result.RoleTrans[R, R2] + LW * ABanks[I].RoleTrans[R, R2];
    end;
    for D := 0 to StyleDensCount - 1 do
      Result.DensityWeights[D] := Result.DensityWeights[D] + LW * ABanks[I].DensityWeights[D];

    CollectDonor(I, LW);
  end;

  { Parents can share several top motifs, particularly after a reblend.
    If their quotas leave empty slots, reconsider all bounded candidates.
    Recompute the shares from scratch, without merging statistics or kept
    entrances a second time. Use the same domain when redistributing mass. }
  if LSkipped and (Length(LPool) < MaximumLearnedMotifs) then
  begin
    LPool := nil;
    LExpand := True;
    for I := 0 to High(ABanks) do
    begin
      if not ABanks[I].Valid then Continue;
      if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
      if LW > 0.0 then CollectDonor(I, LW / LSumW);
    end;
  end;

  // Sort pooled motifs by weight descending and cap at MaximumLearnedMotifs (12)
  if LPhraseWSum > 1e-9 then Result.MeanPhraseSteps := Result.MeanPhraseSteps / LPhraseWSum;
  if LBreathWSum > 1e-9 then Result.MeanBreathSteps := Result.MeanBreathSteps / LBreathWSum;
  if LStrongWSum > 1e-9 then Result.StrongBeatOnsetRatio := Result.StrongBeatOnsetRatio / LStrongWSum;
  if LCadWSum > 1e-9 then Result.CadenceToneRatio := Result.CadenceToneRatio / LCadWSum;
  if LSubRunWSum > 1e-9 then Result.SubBeatRunRatio := Result.SubBeatRunRatio / LSubRunWSum;
  if LOffBeatWSum > 1e-9 then Result.OffBeatEntryRatio := Result.OffBeatEntryRatio / LOffBeatWSum;
  if LDynSpanWSum > 1e-9 then Result.DynamicContourSpan := Result.DynamicContourSpan / LDynSpanWSum;
  for I := 0 to High(LPool) - 1 do
    for J := I + 1 to High(LPool) do
      if LPool[J].Weight > LPool[I].Weight then
      begin
        LTmp := LPool[I];
        LPool[I] := LPool[J];
        LPool[J] := LTmp;
      end;

  LKeep := Min(MaximumLearnedMotifs, Length(LPool));
  SetLength(Result.Motifs, LKeep);
  SetLength(LPicked, Length(LPool));
  for I := 0 to High(LPicked) do LPicked[I] := False;
  LPickCount := 0;

  { Pass 1: Guarantee representation from every distinct active donor SourceTag }
  for I := 0 to High(LPool) do
  begin
    if LPickCount >= LKeep then Break;
    LTagSeen := False;
    for J := 0 to LPickCount - 1 do
      if Result.Motifs[J].SourceTag = LPool[I].SourceTag then
      begin
        LTagSeen := True;
        Break;
      end;
    if not LTagSeen then
    begin
      Result.Motifs[LPickCount] := LPool[I];
      LPicked[I] := True;
      Inc(LPickCount);
    end;
  end;

  { Pass 2: Diversity-aware selection across multi-slice pools so all 12 mined
    slots capture genuinely distinct melodic hooks rather than near-duplicates. }
  for I := 0 to High(LPool) do
  begin
    if LPickCount >= LKeep then Break;
    if LPicked[I] then Continue;
    LDiverse := True;
    for J := 0 to LPickCount - 1 do
      if MotifSimilarity(Result.Motifs[J], LPool[I]) >= 0.72 then
      begin
        LDiverse := False;
        Break;
      end;
    if LDiverse then
    begin
      Result.Motifs[LPickCount] := LPool[I];
      LPicked[I] := True;
      Inc(LPickCount);
    end;
  end;

  { Pass 3: Fill any remaining slots in descending weight order }
  for I := 0 to High(LPool) do
  begin
    if LPickCount >= LKeep then Break;
    if LPicked[I] then Continue;
    Result.Motifs[LPickCount] := LPool[I];
    LPicked[I] := True;
    Inc(LPickCount);
  end;

  { Pruning can remove more slots from one donor than another. Distribute
    each represented donor's requested share over just its retained motifs.
    Count by input bank because two parents may share a source label. }
  if LKeep < Length(LPool) then
  begin
    for K := 0 to LKeep - 1 do Result.Motifs[K].Weight := 0.0;
    for I := 0 to High(ABanks) do
    begin
      if not ABanks[I].Valid then Continue;
      if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
      if LW <= 0.0 then Continue;
      LW := LW / LSumW;
      LQuota := DonorLimit(I, LW);
      LDonorWeightSum := 0.0;
      for K := 0 to LKeep - 1 do LRetained[K] := 0.0;
      for J := 0 to LQuota - 1 do
        for K := 0 to LKeep - 1 do
          if (ABanks[I].Motifs[J].SourceTag = Result.Motifs[K].SourceTag) and
            (MotifSimilarity(ABanks[I].Motifs[J], Result.Motifs[K]) >= 0.90) then
          begin
            LRetained[K] := LRetained[K] + Max(0.01, ABanks[I].Motifs[J].Weight);
            LDonorWeightSum := LDonorWeightSum + Max(0.01, ABanks[I].Motifs[J].Weight);
            Break;
          end;
      if LDonorWeightSum > 0.0 then
        for K := 0 to LKeep - 1 do
          Result.Motifs[K].Weight := Result.Motifs[K].Weight +
            LW * LRetained[K] / LDonorWeightSum;
    end;
  end;
  LFinalWeightSum := 0.0;
  for I := 0 to LKeep - 1 do
    LFinalWeightSum := LFinalWeightSum + Result.Motifs[I].Weight;
  if LFinalWeightSum > 1e-9 then
    for I := 0 to LKeep - 1 do
      Result.Motifs[I].Weight := Result.Motifs[I].Weight / LFinalWeightSum;

  NormalizeVector(Result.RoleWeights);
  NormalizeVector(Result.DensityWeights);
  for R := 0 to StyleRoleCount - 1 do
  begin
    LRowSum := 0.0;
    for R2 := 0 to StyleRoleCount - 1 do LRowSum := LRowSum + Result.RoleTrans[R, R2];
    if LRowSum > 1e-9 then
      for R2 := 0 to StyleRoleCount - 1 do Result.RoleTrans[R, R2] := Result.RoleTrans[R, R2] / LRowSum;
  end;

  for I := 0 to High(Result.Motifs) do DetachTouchSteps(Result.Motifs[I]);
  if Length(Result.WindowCounts) > 0 then
    Result.SourcePhraseCount := CountObservations(Result.WindowCounts);
  Result.Valid := (Length(Result.Motifs) > 0) or (Result.SourcePhraseCount >= 2);
  Result.OriginSummary := FormatBlendedOrigin(LLabels, LWts);
end;

function OrchestrationAuxKey(const AKind: TOrchestrationAuxKind): String;
begin
  case AKind of
    oakNone:       Result := 'none';
    oakCowbell:    Result := 'cowbell';
    oakClave:      Result := 'clave';
    oakShaker:     Result := 'shaker';
    oakTambourine: Result := 'tambourine';
    oakHandBell:   Result := 'hand_bell';
    oakWoodblock:  Result := 'woodblock';
  else
    Result := 'none';
  end;
end;

function OrchestrationAuxLabel(const AKind: TOrchestrationAuxKind): String;
begin
  case AKind of
    oakNone:       Result := 'None';
    oakCowbell:    Result := 'Cowbell / Agogo';
    oakClave:      Result := 'Wood Clave';
    oakShaker:     Result := 'Shaker / Maraca';
    oakTambourine: Result := 'Tambourine';
    oakHandBell:   Result := 'Hand Bell / Triangle';
    oakWoodblock:  Result := 'Woodblock';
  else
    Result := 'None';
  end;
end;

function TryParseOrchestrationAux(const AKey: String; out AKind: TOrchestrationAuxKind): Boolean;
var
  LK: String;
  A: TOrchestrationAuxKind;
begin
  LK := LowerCase(Trim(AKey));
  for A := Low(TOrchestrationAuxKind) to High(TOrchestrationAuxKind) do
    if OrchestrationAuxKey(A) = LK then
    begin
      AKind := A;
      Exit(True);
    end;
  AKind := oakNone;
  Result := False;
end;

function OrchestrationPercToken(const AKit: TPercussionCharacter; const AAux: TOrchestrationAuxKind): String;
begin
  Result := 'kit_' + PercussionCharacterKey(AKit) + '+' + OrchestrationAuxKey(AAux);
end;

function TryParseOrchestrationPercToken(const AToken: String;
  out AKit: TPercussionCharacter; out AAux: TOrchestrationAuxKind): Boolean;
var
  LT, LKitPart, LAuxPart: String;
  LPlus: Integer;
begin
  AKit := pcRichStudio;
  AAux := oakNone;
  LT := LowerCase(Trim(AToken));
  if Pos('kit_', LT) = 1 then Delete(LT, 1, 4);
  LPlus := Pos('+', LT);
  if LPlus > 0 then
  begin
    LKitPart := Copy(LT, 1, LPlus - 1);
    LAuxPart := Copy(LT, LPlus + 1, Length(LT));
  end
  else
  begin
    LKitPart := LT;
    LAuxPart := 'none';
  end;
  Result := TryParsePercussionCharacter(LKitPart, AKit) and
    TryParseOrchestrationAux(LAuxPart, AAux);
end;

function FindOrchestrationVoiceIndex(const ACorpus: TLearnedOrchestrationCorpus;
  const AInstrumentId: String): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ACorpus.Voices) do
    if ACorpus.Voices[I].InstrumentId = AInstrumentId then
      Exit(I);
  Result := -1;
end;

procedure NormalizeFlatRows(var AMat: array of Double; const ARows, ACols: Integer);
var
  R, C: Integer;
  LSum: Double;
begin
  if (ARows <= 0) or (ACols <= 0) then Exit;
  for R := 0 to ARows - 1 do
  begin
    LSum := 0.0;
    for C := 0 to ACols - 1 do
      LSum := LSum + Max(0.0, AMat[R * ACols + C]);
    if LSum > 1e-12 then
      for C := 0 to ACols - 1 do
        AMat[R * ACols + C] := Max(0.0, AMat[R * ACols + C]) / LSum;
  end;
end;

type
  TOrchestrationTimbreAccum = record
    WeightSum: Double;
    Centroid01: Double;
    Spread01: Double;
    Flatness01: Double;
    OddHarmonic01: Double;
    HighHarmRoll01: Double;
    FormantF101: Double;
    FormantF201: Double;
    Inharmonicity01: Double;
    AttackSharp01: Double;
    SustainRatio01: Double;
    ModDepth01: Double;
    Grit01: Double;
    EnergyRms: Double;
  end;

procedure AccumulateTimbre(var AAcc: TOrchestrationTimbreAccum;
  const AVec: TTimbreVector; const AWeight: Double);
begin
  if (not AVec.Valid) or (AWeight <= 1e-12) or IsNan(AWeight) or IsInfinite(AWeight) then Exit;
  AAcc.WeightSum := AAcc.WeightSum + AWeight;
  AAcc.Centroid01 := AAcc.Centroid01 + AVec.Centroid01 * AWeight;
  AAcc.Spread01 := AAcc.Spread01 + AVec.Spread01 * AWeight;
  AAcc.Flatness01 := AAcc.Flatness01 + AVec.Flatness01 * AWeight;
  AAcc.OddHarmonic01 := AAcc.OddHarmonic01 + AVec.OddHarmonic01 * AWeight;
  AAcc.HighHarmRoll01 := AAcc.HighHarmRoll01 + AVec.HighHarmRoll01 * AWeight;
  AAcc.FormantF101 := AAcc.FormantF101 + AVec.FormantF101 * AWeight;
  AAcc.FormantF201 := AAcc.FormantF201 + AVec.FormantF201 * AWeight;
  AAcc.Inharmonicity01 := AAcc.Inharmonicity01 + AVec.Inharmonicity01 * AWeight;
  AAcc.AttackSharp01 := AAcc.AttackSharp01 + AVec.AttackSharp01 * AWeight;
  AAcc.SustainRatio01 := AAcc.SustainRatio01 + AVec.SustainRatio01 * AWeight;
  AAcc.ModDepth01 := AAcc.ModDepth01 + AVec.ModDepth01 * AWeight;
  AAcc.Grit01 := AAcc.Grit01 + AVec.Grit01 * AWeight;
  AAcc.EnergyRms := AAcc.EnergyRms + AVec.EnergyRms * AWeight;
end;

function FinalizeTimbreAccum(const AAcc: TOrchestrationTimbreAccum): TTimbreVector;
begin
  Result := DefaultTimbreVector;
  if AAcc.WeightSum <= 1e-12 then Exit;
  Result.Valid := True;
  Result.Centroid01 := AAcc.Centroid01 / AAcc.WeightSum;
  Result.Spread01 := AAcc.Spread01 / AAcc.WeightSum;
  Result.Flatness01 := AAcc.Flatness01 / AAcc.WeightSum;
  Result.OddHarmonic01 := AAcc.OddHarmonic01 / AAcc.WeightSum;
  Result.HighHarmRoll01 := AAcc.HighHarmRoll01 / AAcc.WeightSum;
  Result.FormantF101 := AAcc.FormantF101 / AAcc.WeightSum;
  Result.FormantF201 := AAcc.FormantF201 / AAcc.WeightSum;
  Result.Inharmonicity01 := AAcc.Inharmonicity01 / AAcc.WeightSum;
  Result.AttackSharp01 := AAcc.AttackSharp01 / AAcc.WeightSum;
  Result.SustainRatio01 := AAcc.SustainRatio01 / AAcc.WeightSum;
  Result.ModDepth01 := AAcc.ModDepth01 / AAcc.WeightSum;
  Result.Grit01 := AAcc.Grit01 / AAcc.WeightSum;
  Result.EnergyRms := AAcc.EnergyRms / AAcc.WeightSum;
  ValidateTimbreVector(Result);
end;

function ResolveOrchestrationVoiceTimbre(const ACorpus: TLearnedOrchestrationCorpus;
  const AInstrumentId: String; const ARoleIdx: Integer;
  const AFallbackProfile: TAcousticProfile; out AIsConditional: Boolean): TTimbreVector;
var
  LIdx: Integer;
begin
  Result := DefaultTimbreVector;
  AIsConditional := False;
  if ACorpus.Valid and (Trim(AInstrumentId) <> '') then
  begin
    LIdx := FindOrchestrationVoiceIndex(ACorpus, Trim(AInstrumentId));
    if LIdx >= 0 then
    begin
      case ARoleIdx of
        0: if ACorpus.Voices[LIdx].BassTimbre.Valid then
           begin
             Result := ACorpus.Voices[LIdx].BassTimbre;
             AIsConditional := True;
             Exit;
           end;
        1: if ACorpus.Voices[LIdx].HarmTimbre.Valid then
           begin
             Result := ACorpus.Voices[LIdx].HarmTimbre;
             AIsConditional := True;
             Exit;
           end;
      else
        if ACorpus.Voices[LIdx].LeadTimbre.Valid then
        begin
          Result := ACorpus.Voices[LIdx].LeadTimbre;
          AIsConditional := True;
          Exit;
        end;
      end;
    end;
  end;
  if AFallbackProfile.Valid and AFallbackProfile.HasBandTimbres then
  begin
    case ARoleIdx of
      0: Result := AFallbackProfile.LowBand;
      1: Result := AFallbackProfile.MidBand;
    else
      Result := AFallbackProfile.HighBand;
    end;
  end;
end;

procedure AllocOrchestrationMatrices(var ACorpus: TLearnedOrchestrationCorpus; const AN: Integer);
var
  I: Integer;
begin
  SetLength(ACorpus.Voices, AN);
  for I := 0 to AN - 1 do
  begin
    ACorpus.Voices[I] := Default(TOrchestrationVoiceEntry);
    ACorpus.Voices[I].BassTimbre := DefaultTimbreVector;
    ACorpus.Voices[I].HarmTimbre := DefaultTimbreVector;
    ACorpus.Voices[I].LeadTimbre := DefaultTimbreVector;
  end;
  SetLength(ACorpus.BassWeights, AN);
  SetLength(ACorpus.HarmWeights, AN);
  SetLength(ACorpus.LeadWeights, AN);
  SetLength(ACorpus.BassHarmCooccur, AN * AN);
  SetLength(ACorpus.HarmLeadCooccur, AN * AN);
  SetLength(ACorpus.HarmKitCooccur, AN * OrchestrationKitCount);
  SetLength(ACorpus.ArcLeadCooccur, StyleArcCount * AN);
  SetLength(ACorpus.BassTrans, AN * AN);
  SetLength(ACorpus.HarmTrans, AN * AN);
  SetLength(ACorpus.LeadTrans, AN * AN);
end;

procedure ScoreAuxPercussionFromProfile(const AProfile: TAcousticProfile;
  out AProbs: array of Double);
var
  I: Integer;
  LSum, LMet, LWood, LShk, LJng, LDr: Double;
begin
  for I := 0 to High(AProbs) do AProbs[I] := 0.0;
  if Length(AProbs) < OrchestrationAuxCount then Exit;
  if (not AProfile.Valid) or (not AProfile.PercAux.Valid) then
  begin
    AProbs[Ord(oakNone)] := 1.0;
    Exit;
  end;
  LDr := AProfile.DrumPresence01;
  if LDr < 0.14 then
  begin
    AProbs[Ord(oakNone)] := 0.96;
    if AProfile.PercAux.Jingle01 > 0.30 then AProbs[Ord(oakHandBell)] := 0.04
    else AProbs[Ord(oakNone)] := 1.0;
    Exit;
  end;
  { Universal broadband spillover suppression: heavy cymbal wash and fuzzed
    guitar harmonics leak narrowband energy into metallic/wood detector bins,
    so raise detection floors proportionally to CymbalWash01 + GuitarFuzz01/Grit01.
    [v53-OBS-02] Calibrated so genuine rock/funk/Latin cowbell, shaker, woodblock
    & tambourine accents pass into Graph 2 auto aux_percussion without false triggers. }
  LMet := Max(0.0, AProfile.PercAux.Metallic01 -
    (0.18 + 0.20 * Clamp01(AProfile.CymbalWash01) + 0.14 * Clamp01(AProfile.GuitarFuzz01))) * 2.4;
  LWood := Max(0.0, AProfile.PercAux.WoodClick01 -
    (0.18 + 0.14 * Clamp01(AProfile.Grit01) + 0.12 * Clamp01(AProfile.CymbalWash01))) * 2.2;
  LShk := Max(0.0, AProfile.PercAux.Shaker01 -
    (0.20 + 0.14 * Clamp01(AProfile.CymbalWash01))) * 2.1;
  LJng := Max(0.0, AProfile.PercAux.Jingle01 -
    (0.18 + 0.16 * Clamp01(AProfile.CymbalWash01))) * 2.1;

  { Separate cowbell/agogo (<1050 Hz metallic body) vs bright hand-bell/triangle }
  if AProfile.PercAux.MetallicHz < 1050.0 then
  begin
    AProbs[Ord(oakCowbell)] := LMet * 0.82;
    AProbs[Ord(oakHandBell)] := LMet * 0.18 + LJng * 0.35;
  end
  else
  begin
    AProbs[Ord(oakCowbell)] := LMet * 0.28;
    AProbs[Ord(oakHandBell)] := LMet * 0.72 + LJng * 0.45;
  end;
  AProbs[Ord(oakClave)] := LWood * 0.62;
  AProbs[Ord(oakWoodblock)] := LWood * 0.38;
  AProbs[Ord(oakShaker)] := LShk;
  AProbs[Ord(oakTambourine)] := LJng * 0.65;

  { Always keep realistic oakNone headroom so aux percussion breathes across song arcs }
  LSum := 0.0;
  for I := 1 to OrchestrationAuxCount - 1 do
    LSum := LSum + AProbs[I];
  AProbs[Ord(oakNone)] := Max(0.45, 0.92 - LSum * 0.65);
  LSum := LSum + AProbs[Ord(oakNone)];
  if LSum > 1e-12 then
    for I := 0 to OrchestrationAuxCount - 1 do
      AProbs[I] := AProbs[I] / LSum
  else
    AProbs[Ord(oakNone)] := 1.0;
end;

function MakeAuthoredOrchestrationCorpus(const ABassId, AHarmId, ALeadId: String;
  const AKit: TPercussionCharacter;
  const AAux: TOrchestrationAuxKind;
  const AOrigin: String): TLearnedOrchestrationCorpus;
var
  LIds: array[0..2] of String;
  LUnique: array of String;
  LMap: array[0..2] of Integer;
  I, J, N, LB, LH, LL, LArc, LTex, K: Integer;
  LFound: Boolean;
begin
  Result := DefaultLearnedOrchestrationCorpus;
  LIds[0] := Trim(ABassId);
  LIds[1] := Trim(AHarmId);
  LIds[2] := Trim(ALeadId);
  if LIds[0] = '' then LIds[0] := 'sub-bass';
  if LIds[1] = '' then LIds[1] := 'electric-piano';
  if LIds[2] = '' then LIds[2] := 'soft-lead';

  LUnique := nil;
  for I := 0 to 2 do
  begin
    LFound := False;
    for J := 0 to High(LUnique) do
      if LUnique[J] = LIds[I] then
      begin
        LMap[I] := J;
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      LMap[I] := Length(LUnique);
      SetLength(LUnique, LMap[I] + 1);
      LUnique[LMap[I]] := LIds[I];
    end;
  end;

  N := Length(LUnique);
  AllocOrchestrationMatrices(Result, N);
  for I := 0 to N - 1 do
  begin
    Result.Voices[I].InstrumentId := LUnique[I];
    Result.Voices[I].ObservedWeight := 1.0 / ToFloat64(N);
    Result.Voices[I].AuthoredBoost := True;
  end;
  LB := LMap[0]; LH := LMap[1]; LL := LMap[2];
  Result.BassWeights[LB] := 1.0;
  Result.HarmWeights[LH] := 1.0;
  Result.LeadWeights[LL] := 1.0;
  for K := 0 to OrchestrationKitCount - 1 do Result.KitWeights[K] := 0.0;
  Result.KitWeights[Ord(AKit)] := 1.0;
  for K := 0 to OrchestrationAuxCount - 1 do Result.AuxWeights[K] := 0.0;
  if AAux = oakNone then
    Result.AuxWeights[Ord(oakNone)] := 1.0
  else
  begin
    Result.AuxWeights[Ord(oakNone)] := 0.55;
    Result.AuxWeights[Ord(AAux)] := 0.45;
  end;

  Result.BassHarmCooccur[LB * N + LH] := 1.0;
  Result.HarmLeadCooccur[LH * N + LL] := 1.0;
  Result.HarmKitCooccur[LH * OrchestrationKitCount + Ord(AKit)] := 1.0;
  for LArc := 0 to StyleArcCount - 1 do
  begin
    Result.ArcLeadCooccur[LArc * N + LL] := 1.0;
    if AAux = oakNone then
      Result.ArcAuxCooccur[LArc, Ord(oakNone)] := 1.0
    else if LArc in [SL_ARC_PEAK, SL_ARC_LIFT] then
    begin
      Result.ArcAuxCooccur[LArc, Ord(AAux)] := 0.72;
      Result.ArcAuxCooccur[LArc, Ord(oakNone)] := 0.28;
    end
    else if LArc = SL_ARC_PULSE then
    begin
      Result.ArcAuxCooccur[LArc, Ord(AAux)] := 0.35;
      Result.ArcAuxCooccur[LArc, Ord(oakNone)] := 0.65;
    end
    else
    begin
      Result.ArcAuxCooccur[LArc, Ord(AAux)] := 0.08;
      Result.ArcAuxCooccur[LArc, Ord(oakNone)] := 0.92;
    end;
  end;
  for LTex := 0 to StyleTexCount - 1 do
  begin
    if AAux = oakNone then
      Result.TexAuxCooccur[LTex, Ord(oakNone)] := 1.0
    else
    begin
      Result.TexAuxCooccur[LTex, Ord(oakNone)] := 0.55;
      Result.TexAuxCooccur[LTex, Ord(AAux)] := 0.45;
    end;
  end;
  Result.BassTrans[LB * N + LB] := 1.0;
  Result.HarmTrans[LH * N + LH] := 1.0;
  Result.LeadTrans[LL * N + LL] := 1.0;
  Result.KitTrans[Ord(AKit), Ord(AKit)] := 1.0;
  if AAux = oakNone then
    Result.AuxTrans[Ord(oakNone), Ord(oakNone)] := 1.0
  else
  begin
    Result.AuxTrans[Ord(oakNone), Ord(oakNone)] := 0.78;
    Result.AuxTrans[Ord(oakNone), Ord(AAux)] := 0.22;
    Result.AuxTrans[Ord(AAux), Ord(AAux)] := 0.74;
    Result.AuxTrans[Ord(AAux), Ord(oakNone)] := 0.26;
  end;
  Result.Valid := True;
  Result.SourceWindowCount := 1;
  Result.OriginSummary := AOrigin;
end;

function LearnOrchestrationCorpusFromWindows(
  const AProfiles: array of TAcousticProfile;
  const AProductions: array of TLearnedProductionCorpus;
  const AWeights: array of Double;
  const ASourceIndices: array of Integer;
  const AOrigin: String): TLearnedOrchestrationCorpus;
type
  TWinScore = record
    Valid: Boolean;
    Weight: Double;
    SourceIdx: Integer;
    BassM: TInstrumentMatches;
    HarmM: TInstrumentMatches;
    LeadM: TInstrumentMatches;
    KitM: TPercussionKitMatches;
    AuxP: array[0..OrchestrationAuxCount - 1] of Double;
    HasProd: Boolean;
    ArcW: array[0..StyleArcCount - 1] of Double;
    TexW: array[0..StyleTexCount - 1] of Double;
  end;
var
  LWins: array of TWinScore;
  LCandIds: array of String;
  LCandMass: array of Double;
  LBassAcc, LHarmAcc, LLeadAcc: array of TOrchestrationTimbreAccum;
  M, W, I, J, N, LTopB, LTopH, LTopL, LIdx1, LIdx2, LArc, LTex, K, K2, A1, A2: Integer;
  LW, LTotW, LP, LP2, LSum: Double;
  LValidWins: Integer;
  LTmpId: String;
  LTmpM: Double;

  procedure WeightWindowChoice(var AMatches: TInstrumentMatches);
  var
    LChoice: Integer;
  begin
    { Balance the best match in this window with its full set of candidate
      scores. Otherwise four near-ties in a stationary recording look like
      four equally frequent instrument changes to the transition learner. }
    if Length(AMatches) = 0 then Exit;
    for LChoice := 0 to High(AMatches) do
      AMatches[LChoice].Probability := AMatches[LChoice].Probability * 0.5;
    AMatches[0].Probability := AMatches[0].Probability + 0.5;
  end;

  procedure AddCandMass(const AId: String; const AMass: Double);
  var
    X: Integer;
  begin
    if (AId = '') or (AMass <= 0.0) then Exit;
    for X := 0 to High(LCandIds) do
      if LCandIds[X] = AId then
      begin
        LCandMass[X] := LCandMass[X] + AMass;
        Exit;
      end;
    X := Length(LCandIds);
    SetLength(LCandIds, X + 1);
    SetLength(LCandMass, X + 1);
    LCandIds[X] := AId;
    LCandMass[X] := AMass;
  end;

  function FallbackMatch(const AId: String): TInstrumentMatches;
  begin
    SetLength(Result, 1);
    Result[0] := Default(TInstrumentMatch);
    Result[0].InstrumentId := AId;
    Result[0].Probability := 1.0;
  end;
begin
  Result := DefaultLearnedOrchestrationCorpus;
  M := Length(AProfiles);
  if M = 0 then Exit;
  SetLength(LWins, M);
  LCandIds := nil;
  LCandMass := nil;
  LValidWins := 0;
  LTotW := 0.0;

  for W := 0 to M - 1 do
  begin
    LWins[W] := Default(TWinScore);
    if not AProfiles[W].Valid then Continue;
    if W <= High(AWeights) then LW := Max(0.0, AWeights[W]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LWins[W].Valid := True;
    LWins[W].Weight := LW;
    if W <= High(ASourceIndices) then LWins[W].SourceIdx := ASourceIndices[W]
    else LWins[W].SourceIdx := 0;

    if AProfiles[W].HasBandTimbres then
    begin
      LWins[W].BassM := ScoreCatalogInstrumentsForContext(AProfiles[W].LowBand,
        AcousticProfileToMixContext(AProfiles[W]), irBass, 4, 0.22);
      LWins[W].HarmM := ScoreCatalogInstrumentsForContext(AProfiles[W].MidBand,
        AcousticProfileToMixContext(AProfiles[W]), irHarmony, 4, 0.22);
      LWins[W].LeadM := ScoreCatalogInstrumentsForContext(AProfiles[W].HighBand,
        AcousticProfileToMixContext(AProfiles[W]), irLead, 4, 0.22);
      WeightWindowChoice(LWins[W].BassM);
      WeightWindowChoice(LWins[W].HarmM);
      WeightWindowChoice(LWins[W].LeadM);
      LWins[W].KitM := ScorePercussionKitsForContext(AProfiles[W].PercBand,
        AProfiles[W].PercAux, AcousticProfileToMixContext(AProfiles[W]), 0.26);
    end;
    { Graceful fallback for legacy profiles without band timbres }
    if Length(LWins[W].BassM) = 0 then
    begin
      case AProfiles[W].TimbreFamily of
        atfAcousticPiano: LWins[W].BassM := FallbackMatch('grand-piano');
        atfChamberStrings: LWins[W].BassM := FallbackMatch('cello-bass');
        atfRockGuitar: LWins[W].BassM := FallbackMatch('picked-rock-bass');
      else
        LWins[W].BassM := FallbackMatch('sub-bass');
      end;
    end;
    if Length(LWins[W].HarmM) = 0 then
    begin
      case AProfiles[W].TimbreFamily of
        atfAcousticPiano: LWins[W].HarmM := FallbackMatch('grand-piano');
        atfChamberStrings: LWins[W].HarmM := FallbackMatch('bowed-strings');
        atfRockGuitar: LWins[W].HarmM := FallbackMatch('crunch-guitar');
        atfCleanPlucked: LWins[W].HarmM := FallbackMatch('clean-guitar');
      else
        LWins[W].HarmM := FallbackMatch('unison-pad');
      end;
    end;
    if Length(LWins[W].LeadM) = 0 then
    begin
      case AProfiles[W].TimbreFamily of
        atfAcousticPiano: LWins[W].LeadM := FallbackMatch('grand-piano');
        atfChamberStrings: LWins[W].LeadM := FallbackMatch('solo-violin');
        atfRockGuitar: LWins[W].LeadM := FallbackMatch('fuzz-guitar');
        atfCleanPlucked: LWins[W].LeadM := FallbackMatch('clean-guitar');
      else
        LWins[W].LeadM := FallbackMatch('soft-lead');
      end;
    end;
    if Length(LWins[W].KitM) = 0 then
    begin
      SetLength(LWins[W].KitM, 1);
      if AProfiles[W].TimbreFamily = atfRockGuitar then
        LWins[W].KitM[0].Character := pcLiveRock
      else if AProfiles[W].TimbreFamily = atfChamberStrings then
        LWins[W].KitM[0].Character := pcOrchestral
      else
        LWins[W].KitM[0].Character := pcRichStudio;
      LWins[W].KitM[0].Key := PercussionCharacterKey(LWins[W].KitM[0].Character);
      LWins[W].KitM[0].Probability := 1.0;
    end;

    ScoreAuxPercussionFromProfile(AProfiles[W], LWins[W].AuxP);

    if (W <= High(AProductions)) and AProductions[W].Valid then
    begin
      LWins[W].HasProd := True;
      for LArc := 0 to StyleArcCount - 1 do
        LWins[W].ArcW[LArc] := AProductions[W].ArcWeights[LArc];
      for LTex := 0 to StyleTexCount - 1 do
        LWins[W].TexW[LTex] := AProductions[W].TexWeights[LTex];
    end
    else
    begin
      for LArc := 0 to StyleArcCount - 1 do LWins[W].ArcW[LArc] := 1.0 / StyleArcCount;
      for LTex := 0 to StyleTexCount - 1 do LWins[W].TexW[LTex] := 1.0 / StyleTexCount;
    end;

    for I := 0 to High(LWins[W].BassM) do AddCandMass(LWins[W].BassM[I].InstrumentId, LW * LWins[W].BassM[I].Probability);
    for I := 0 to High(LWins[W].HarmM) do AddCandMass(LWins[W].HarmM[I].InstrumentId, LW * LWins[W].HarmM[I].Probability);
    for I := 0 to High(LWins[W].LeadM) do AddCandMass(LWins[W].LeadM[I].InstrumentId, LW * LWins[W].LeadM[I].Probability);
    if (W <= High(AProductions)) and (Length(AProductions[W].WindowCounts) = 1) then
      UnionWindows(Result.WindowCounts,
        SingleWindowCount(AProductions[W].WindowCounts[0].Id, 1), LValidWins = 0)
    else
      Result.WindowCounts := nil;
    Inc(LValidWins);
    LTotW := LTotW + LW;
  end;

  if (LValidWins = 0) or (Length(LCandIds) = 0) then Exit;

  { Sort candidates descending by observed mass and cap to MaximumOrchestrationVoices (24) }
  for I := 0 to High(LCandIds) - 1 do
    for J := I + 1 to High(LCandIds) do
      if (LCandMass[J] > LCandMass[I]) or
         ((Abs(LCandMass[J] - LCandMass[I]) <= 1e-12) and (LCandIds[J] < LCandIds[I])) then
      begin
        LTmpId := LCandIds[I]; LCandIds[I] := LCandIds[J]; LCandIds[J] := LTmpId;
        LTmpM := LCandMass[I]; LCandMass[I] := LCandMass[J]; LCandMass[J] := LTmpM;
      end;

  N := Min(MaximumOrchestrationVoices, Length(LCandIds));
  AllocOrchestrationMatrices(Result, N);
  LSum := 0.0;
  for I := 0 to N - 1 do LSum := LSum + LCandMass[I];
  for I := 0 to N - 1 do
  begin
    Result.Voices[I].InstrumentId := LCandIds[I];
    if LSum > 1e-12 then Result.Voices[I].ObservedWeight := LCandMass[I] / LSum
    else Result.Voices[I].ObservedWeight := 1.0 / ToFloat64(N);
    Result.Voices[I].AuthoredBoost := False;
  end;
  for K := 0 to OrchestrationKitCount - 1 do Result.KitWeights[K] := 0.0;
  for A1 := 0 to OrchestrationAuxCount - 1 do Result.AuxWeights[A1] := 0.0;
  SetLength(LBassAcc, N);
  SetLength(LHarmAcc, N);
  SetLength(LLeadAcc, N);
  for I := 0 to N - 1 do
  begin
    LBassAcc[I] := Default(TOrchestrationTimbreAccum);
    LHarmAcc[I] := Default(TOrchestrationTimbreAccum);
    LLeadAcc[I] := Default(TOrchestrationTimbreAccum);
  end;

  { Accumulate unigrams, simultaneous vertical co-occurrences, sequential transitions,
    and O(N) streaming per-instrument class-conditional 12D band timbres }
  for W := 0 to M - 1 do
  begin
    if not LWins[W].Valid then Continue;
    LW := LWins[W].Weight;

    for LTopB := 0 to High(LWins[W].BassM) do
    begin
      LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W].BassM[LTopB].InstrumentId);
      if LIdx1 < 0 then Continue;
      LP := LWins[W].BassM[LTopB].Probability;
      Result.BassWeights[LIdx1] := Result.BassWeights[LIdx1] + LW * LP;
      if AProfiles[W].HasBandTimbres and AProfiles[W].LowBand.Valid and
         ((LTopB = 0) or (LP >= 0.14)) then
        AccumulateTimbre(LBassAcc[LIdx1], AProfiles[W].LowBand, LW * LP * LP);
      { Self-continuity prior so instruments hold steady across phrases }
      Result.BassTrans[LIdx1 * N + LIdx1] := Result.BassTrans[LIdx1 * N + LIdx1] + LW * LP * 0.80;
      for LTopH := 0 to High(LWins[W].HarmM) do
      begin
        LIdx2 := FindOrchestrationVoiceIndex(Result, LWins[W].HarmM[LTopH].InstrumentId);
        if LIdx2 < 0 then Continue;
        Result.BassHarmCooccur[LIdx1 * N + LIdx2] :=
          Result.BassHarmCooccur[LIdx1 * N + LIdx2] + LW * LP * LWins[W].HarmM[LTopH].Probability;
      end;
    end;

    for LTopH := 0 to High(LWins[W].HarmM) do
    begin
      LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W].HarmM[LTopH].InstrumentId);
      if LIdx1 < 0 then Continue;
      LP := LWins[W].HarmM[LTopH].Probability;
      Result.HarmWeights[LIdx1] := Result.HarmWeights[LIdx1] + LW * LP;
      if AProfiles[W].HasBandTimbres and AProfiles[W].MidBand.Valid and
         ((LTopH = 0) or (LP >= 0.14)) then
        AccumulateTimbre(LHarmAcc[LIdx1], AProfiles[W].MidBand, LW * LP * LP);
      Result.HarmTrans[LIdx1 * N + LIdx1] := Result.HarmTrans[LIdx1 * N + LIdx1] + LW * LP * 0.72;
      for LTopL := 0 to High(LWins[W].LeadM) do
      begin
        LIdx2 := FindOrchestrationVoiceIndex(Result, LWins[W].LeadM[LTopL].InstrumentId);
        if LIdx2 < 0 then Continue;
        Result.HarmLeadCooccur[LIdx1 * N + LIdx2] :=
          Result.HarmLeadCooccur[LIdx1 * N + LIdx2] + LW * LP * LWins[W].LeadM[LTopL].Probability;
      end;
      for K := 0 to High(LWins[W].KitM) do
      begin
        K2 := Ord(LWins[W].KitM[K].Character);
        Result.HarmKitCooccur[LIdx1 * OrchestrationKitCount + K2] :=
          Result.HarmKitCooccur[LIdx1 * OrchestrationKitCount + K2] + LW * LP * LWins[W].KitM[K].Probability;
      end;
    end;

    for LTopL := 0 to High(LWins[W].LeadM) do
    begin
      LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W].LeadM[LTopL].InstrumentId);
      if LIdx1 < 0 then Continue;
      LP := LWins[W].LeadM[LTopL].Probability;
      Result.LeadWeights[LIdx1] := Result.LeadWeights[LIdx1] + LW * LP;
      if AProfiles[W].HasBandTimbres and AProfiles[W].HighBand.Valid and
         ((LTopL = 0) or (LP >= 0.14)) then
        AccumulateTimbre(LLeadAcc[LIdx1], AProfiles[W].HighBand, LW * LP * LP);
      Result.LeadTrans[LIdx1 * N + LIdx1] := Result.LeadTrans[LIdx1 * N + LIdx1] + LW * LP * 0.68;
      for LArc := 0 to StyleArcCount - 1 do
        Result.ArcLeadCooccur[LArc * N + LIdx1] :=
          Result.ArcLeadCooccur[LArc * N + LIdx1] + LW * LWins[W].ArcW[LArc] * LP;
    end;

    for K := 0 to High(LWins[W].KitM) do
    begin
      K2 := Ord(LWins[W].KitM[K].Character);
      LP := LWins[W].KitM[K].Probability;
      Result.KitWeights[K2] := Result.KitWeights[K2] + LW * LP;
      Result.KitTrans[K2, K2] := Result.KitTrans[K2, K2] + LW * LP * 0.82;
    end;

    for A1 := 0 to OrchestrationAuxCount - 1 do
    begin
      LP := LWins[W].AuxP[A1];
      Result.AuxWeights[A1] := Result.AuxWeights[A1] + LW * LP;
      Result.AuxTrans[A1, A1] := Result.AuxTrans[A1, A1] + LW * LP * 0.65;
      for LArc := 0 to StyleArcCount - 1 do
        Result.ArcAuxCooccur[LArc, A1] := Result.ArcAuxCooccur[LArc, A1] + LW * LWins[W].ArcW[LArc] * LP;
      for LTex := 0 to StyleTexCount - 1 do
        Result.TexAuxCooccur[LTex, A1] := Result.TexAuxCooccur[LTex, A1] + LW * LWins[W].TexW[LTex] * LP;
    end;

    { Sequential temporal transitions between consecutive windows of the same recording }
    if (W > 0) and LWins[W - 1].Valid and (LWins[W - 1].SourceIdx = LWins[W].SourceIdx) then
    begin
      LP2 := Min(LWins[W - 1].Weight, LW);
      for I := 0 to High(LWins[W - 1].BassM) do
      begin
        LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W - 1].BassM[I].InstrumentId);
        if LIdx1 < 0 then Continue;
        for J := 0 to High(LWins[W].BassM) do
        begin
          LIdx2 := FindOrchestrationVoiceIndex(Result, LWins[W].BassM[J].InstrumentId);
          if LIdx2 < 0 then Continue;
          Result.BassTrans[LIdx1 * N + LIdx2] := Result.BassTrans[LIdx1 * N + LIdx2] +
            LP2 * LWins[W - 1].BassM[I].Probability * LWins[W].BassM[J].Probability * 0.35;
        end;
      end;
      for I := 0 to High(LWins[W - 1].HarmM) do
      begin
        LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W - 1].HarmM[I].InstrumentId);
        if LIdx1 < 0 then Continue;
        for J := 0 to High(LWins[W].HarmM) do
        begin
          LIdx2 := FindOrchestrationVoiceIndex(Result, LWins[W].HarmM[J].InstrumentId);
          if LIdx2 < 0 then Continue;
          Result.HarmTrans[LIdx1 * N + LIdx2] := Result.HarmTrans[LIdx1 * N + LIdx2] +
            LP2 * LWins[W - 1].HarmM[I].Probability * LWins[W].HarmM[J].Probability * 0.45;
        end;
      end;
      for I := 0 to High(LWins[W - 1].LeadM) do
      begin
        LIdx1 := FindOrchestrationVoiceIndex(Result, LWins[W - 1].LeadM[I].InstrumentId);
        if LIdx1 < 0 then Continue;
        for J := 0 to High(LWins[W].LeadM) do
        begin
          LIdx2 := FindOrchestrationVoiceIndex(Result, LWins[W].LeadM[J].InstrumentId);
          if LIdx2 < 0 then Continue;
          Result.LeadTrans[LIdx1 * N + LIdx2] := Result.LeadTrans[LIdx1 * N + LIdx2] +
            LP2 * LWins[W - 1].LeadM[I].Probability * LWins[W].LeadM[J].Probability * 0.55;
        end;
      end;
      for K := 0 to High(LWins[W - 1].KitM) do
        for K2 := 0 to High(LWins[W].KitM) do
          Result.KitTrans[Ord(LWins[W - 1].KitM[K].Character), Ord(LWins[W].KitM[K2].Character)] :=
            Result.KitTrans[Ord(LWins[W - 1].KitM[K].Character), Ord(LWins[W].KitM[K2].Character)] +
            LP2 * LWins[W - 1].KitM[K].Probability * LWins[W].KitM[K2].Probability * 0.30;
      for A1 := 0 to OrchestrationAuxCount - 1 do
        for A2 := 0 to OrchestrationAuxCount - 1 do
          Result.AuxTrans[A1, A2] := Result.AuxTrans[A1, A2] +
            LP2 * LWins[W - 1].AuxP[A1] * LWins[W].AuxP[A2] * 0.45;
    end;
  end;

  for I := 0 to N - 1 do
  begin
    Result.Voices[I].BassTimbre := FinalizeTimbreAccum(LBassAcc[I]);
    Result.Voices[I].HarmTimbre := FinalizeTimbreAccum(LHarmAcc[I]);
    Result.Voices[I].LeadTimbre := FinalizeTimbreAccum(LLeadAcc[I]);
  end;

  NormalizeVector(Result.BassWeights);
  NormalizeVector(Result.HarmWeights);
  NormalizeVector(Result.LeadWeights);
  NormalizeVector(Result.KitWeights);
  NormalizeVector(Result.AuxWeights);
  NormalizeFlatRows(Result.BassHarmCooccur, N, N);
  NormalizeFlatRows(Result.HarmLeadCooccur, N, N);
  NormalizeFlatRows(Result.HarmKitCooccur, N, OrchestrationKitCount);
  NormalizeFlatRows(Result.ArcLeadCooccur, StyleArcCount, N);
  NormalizeFlatRows(Result.BassTrans, N, N);
  NormalizeFlatRows(Result.HarmTrans, N, N);
  NormalizeFlatRows(Result.LeadTrans, N, N);
  for LArc := 0 to StyleArcCount - 1 do NormalizeVector(Result.ArcAuxCooccur[LArc]);
  for LTex := 0 to StyleTexCount - 1 do NormalizeVector(Result.TexAuxCooccur[LTex]);
  for K := 0 to OrchestrationKitCount - 1 do NormalizeVector(Result.KitTrans[K]);
  for A1 := 0 to OrchestrationAuxCount - 1 do NormalizeVector(Result.AuxTrans[A1]);

  Result.Valid := (N > 0) and (LValidWins > 0);
  if Length(Result.WindowCounts) > 0 then
    Result.SourceWindowCount := Length(Result.WindowCounts)
  else
    Result.SourceWindowCount := LValidWins;
  Result.OriginSummary := AOrigin;
end;

function BlendOrchestrationCorpora(
  const ACorpora: array of TLearnedOrchestrationCorpus;
  const AWeights: array of Double): TLearnedOrchestrationCorpus;
var
  LCandIds: array of String;
  LCandMass: array of Double;
  LCandAuth: array of Boolean;
  LMap: array of array of Integer;
  LLabels: array of String;
  LWts: array of Double;
  LBassAcc, LHarmAcc, LLeadAcc: array of TOrchestrationTimbreAccum;
  C, C2, I, J, N, M, U1, U2, LArc, LTex, K, K2, A1, A2: Integer;
  LW, LTotW, LSum: Double;
  LTmpId: String;
  LTmpM: Double;
  LTmpA: Boolean;

  procedure AddPool(const AId: String; const AMass: Double; const AAuth: Boolean);
  var
    X: Integer;
  begin
    if (AId = '') or (AMass <= 0.0) then Exit;
    for X := 0 to High(LCandIds) do
      if LCandIds[X] = AId then
      begin
        LCandMass[X] := LCandMass[X] + AMass;
        if AAuth then LCandAuth[X] := True;
        Exit;
      end;
    X := Length(LCandIds);
    SetLength(LCandIds, X + 1);
    SetLength(LCandMass, X + 1);
    SetLength(LCandAuth, X + 1);
    LCandIds[X] := AId;
    LCandMass[X] := AMass;
    LCandAuth[X] := AAuth;
  end;
begin
  Result := DefaultLearnedOrchestrationCorpus;
  M := Length(ACorpora);
  if M = 0 then Exit;
  LCandIds := nil;
  LCandMass := nil;
  LCandAuth := nil;
  LLabels := nil;
  LWts := nil;
  LTotW := 0.0;

  for C := 0 to M - 1 do
  begin
    if (not ACorpora[C].Valid) or (Length(ACorpora[C].Voices) = 0) then Continue;
    if C <= High(AWeights) then LW := Max(0.0, AWeights[C]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LTotW := LTotW + LW;
    I := Length(LLabels);
    SetLength(LLabels, I + 1);
    SetLength(LWts, I + 1);
    LLabels[I] := ACorpora[C].OriginSummary;
    LWts[I] := LW;
    for J := 0 to High(ACorpora[C].Voices) do
      AddPool(ACorpora[C].Voices[J].InstrumentId,
        LW * Max(0.05, ACorpora[C].Voices[J].ObservedWeight +
          0.5 * (ACorpora[C].BassWeights[J] + ACorpora[C].HarmWeights[J] + ACorpora[C].LeadWeights[J])),
        ACorpora[C].Voices[J].AuthoredBoost);
  end;

  if (LTotW <= 1e-12) or (Length(LCandIds) = 0) then Exit;

  for I := 0 to High(LCandIds) - 1 do
    for J := I + 1 to High(LCandIds) do
      if (LCandMass[J] > LCandMass[I]) or
         ((Abs(LCandMass[J] - LCandMass[I]) <= 1e-12) and (LCandIds[J] < LCandIds[I])) then
      begin
        LTmpId := LCandIds[I]; LCandIds[I] := LCandIds[J]; LCandIds[J] := LTmpId;
        LTmpM := LCandMass[I]; LCandMass[I] := LCandMass[J]; LCandMass[J] := LTmpM;
        LTmpA := LCandAuth[I]; LCandAuth[I] := LCandAuth[J]; LCandAuth[J] := LTmpA;
      end;

  N := Min(MaximumOrchestrationVoices, Length(LCandIds));
  AllocOrchestrationMatrices(Result, N);
  LSum := 0.0;
  for I := 0 to N - 1 do LSum := LSum + LCandMass[I];
  for I := 0 to N - 1 do
  begin
    Result.Voices[I].InstrumentId := LCandIds[I];
    if LSum > 1e-12 then Result.Voices[I].ObservedWeight := LCandMass[I] / LSum
    else Result.Voices[I].ObservedWeight := 1.0 / ToFloat64(N);
    Result.Voices[I].AuthoredBoost := LCandAuth[I];
  end;
  for K := 0 to OrchestrationKitCount - 1 do Result.KitWeights[K] := 0.0;
  for A1 := 0 to OrchestrationAuxCount - 1 do Result.AuxWeights[A1] := 0.0;
  SetLength(LBassAcc, N);
  SetLength(LHarmAcc, N);
  SetLength(LLeadAcc, N);
  for I := 0 to N - 1 do
  begin
    LBassAcc[I] := Default(TOrchestrationTimbreAccum);
    LHarmAcc[I] := Default(TOrchestrationTimbreAccum);
    LLeadAcc[I] := Default(TOrchestrationTimbreAccum);
  end;

  SetLength(LMap, M);
  for C := 0 to M - 1 do
  begin
    if (not ACorpora[C].Valid) or (Length(ACorpora[C].Voices) = 0) then Continue;
    if C <= High(AWeights) then LW := Max(0.0, AWeights[C]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LW := LW / LTotW;
    UnionWindows(Result.WindowCounts, ACorpora[C].WindowCounts, Result.SourceWindowCount = 0);
    Result.SourceWindowCount := Result.SourceWindowCount + ACorpora[C].SourceWindowCount;
    SetLength(LMap[C], Length(ACorpora[C].Voices));
    for I := 0 to High(ACorpora[C].Voices) do
      LMap[C][I] := FindOrchestrationVoiceIndex(Result, ACorpora[C].Voices[I].InstrumentId);

    for I := 0 to High(ACorpora[C].Voices) do
    begin
      U1 := LMap[C][I];
      if U1 < 0 then Continue;
      Result.BassWeights[U1] := Result.BassWeights[U1] + LW * ACorpora[C].BassWeights[I];
      Result.HarmWeights[U1] := Result.HarmWeights[U1] + LW * ACorpora[C].HarmWeights[I];
      Result.LeadWeights[U1] := Result.LeadWeights[U1] + LW * ACorpora[C].LeadWeights[I];
      if ACorpora[C].Voices[I].BassTimbre.Valid then
        AccumulateTimbre(LBassAcc[U1], ACorpora[C].Voices[I].BassTimbre,
          LW * Max(1e-4, ACorpora[C].BassWeights[I]));
      if ACorpora[C].Voices[I].HarmTimbre.Valid then
        AccumulateTimbre(LHarmAcc[U1], ACorpora[C].Voices[I].HarmTimbre,
          LW * Max(1e-4, ACorpora[C].HarmWeights[I]));
      if ACorpora[C].Voices[I].LeadTimbre.Valid then
        AccumulateTimbre(LLeadAcc[U1], ACorpora[C].Voices[I].LeadTimbre,
          LW * Max(1e-4, ACorpora[C].LeadWeights[I]));
      for J := 0 to High(ACorpora[C].Voices) do
      begin
        U2 := LMap[C][J];
        if U2 < 0 then Continue;
        Result.BassHarmCooccur[U1 * N + U2] := Result.BassHarmCooccur[U1 * N + U2] +
          LW * ACorpora[C].BassWeights[I] * ACorpora[C].BassHarmCooccur[I * Length(ACorpora[C].Voices) + J];
        Result.HarmLeadCooccur[U1 * N + U2] := Result.HarmLeadCooccur[U1 * N + U2] +
          LW * ACorpora[C].HarmWeights[I] * ACorpora[C].HarmLeadCooccur[I * Length(ACorpora[C].Voices) + J];
        Result.BassTrans[U1 * N + U2] := Result.BassTrans[U1 * N + U2] +
          LW * ACorpora[C].BassWeights[I] * ACorpora[C].BassTrans[I * Length(ACorpora[C].Voices) + J];
        Result.HarmTrans[U1 * N + U2] := Result.HarmTrans[U1 * N + U2] +
          LW * ACorpora[C].HarmWeights[I] * ACorpora[C].HarmTrans[I * Length(ACorpora[C].Voices) + J];
        Result.LeadTrans[U1 * N + U2] := Result.LeadTrans[U1 * N + U2] +
          LW * ACorpora[C].LeadWeights[I] * ACorpora[C].LeadTrans[I * Length(ACorpora[C].Voices) + J];
      end;
      for K := 0 to OrchestrationKitCount - 1 do
        Result.HarmKitCooccur[U1 * OrchestrationKitCount + K] :=
          Result.HarmKitCooccur[U1 * OrchestrationKitCount + K] +
          LW * ACorpora[C].HarmWeights[I] * ACorpora[C].HarmKitCooccur[I * OrchestrationKitCount + K];
      for LArc := 0 to StyleArcCount - 1 do
        Result.ArcLeadCooccur[LArc * N + U1] := Result.ArcLeadCooccur[LArc * N + U1] +
          LW * ACorpora[C].ArcLeadCooccur[LArc * Length(ACorpora[C].Voices) + I];
    end;
    for K := 0 to OrchestrationKitCount - 1 do
    begin
      Result.KitWeights[K] := Result.KitWeights[K] + LW * ACorpora[C].KitWeights[K];
      for K2 := 0 to OrchestrationKitCount - 1 do
        Result.KitTrans[K, K2] := Result.KitTrans[K, K2] +
          LW * ACorpora[C].KitWeights[K] * ACorpora[C].KitTrans[K, K2];
    end;
    for A1 := 0 to OrchestrationAuxCount - 1 do
    begin
      Result.AuxWeights[A1] := Result.AuxWeights[A1] + LW * ACorpora[C].AuxWeights[A1];
      for A2 := 0 to OrchestrationAuxCount - 1 do
        Result.AuxTrans[A1, A2] := Result.AuxTrans[A1, A2] +
          LW * ACorpora[C].AuxWeights[A1] * ACorpora[C].AuxTrans[A1, A2];
      for LArc := 0 to StyleArcCount - 1 do
        Result.ArcAuxCooccur[LArc, A1] := Result.ArcAuxCooccur[LArc, A1] + LW * ACorpora[C].ArcAuxCooccur[LArc, A1];
      for LTex := 0 to StyleTexCount - 1 do
        Result.TexAuxCooccur[LTex, A1] := Result.TexAuxCooccur[LTex, A1] + LW * ACorpora[C].TexAuxCooccur[LTex, A1];
    end;
  end;

  for I := 0 to N - 1 do
  begin
    Result.Voices[I].BassTimbre := FinalizeTimbreAccum(LBassAcc[I]);
    Result.Voices[I].HarmTimbre := FinalizeTimbreAccum(LHarmAcc[I]);
    Result.Voices[I].LeadTimbre := FinalizeTimbreAccum(LLeadAcc[I]);
  end;

  { Add gentle cross-donor section-handoff transition bridges (keeps simultaneous
    vertical co-occurrences strictly intact: Jazz Guitar stays paired with Flute,
    Crunch Guitar stays paired with Fuzz/Cowbell — while allowing sections to
    transition between Donor A and Donor B cleanly!) }
  if Length(LLabels) >= 2 then
  begin
    for I := 0 to N - 1 do
      for J := 0 to N - 1 do
      begin
        if I = J then Continue;
        if (Result.BassWeights[I] > 0.02) and (Result.BassWeights[J] > 0.02) then
          Result.BassTrans[I * N + J] := Result.BassTrans[I * N + J] + 0.08 * Result.BassWeights[I] * Result.BassWeights[J];
        if (Result.HarmWeights[I] > 0.02) and (Result.HarmWeights[J] > 0.02) then
          Result.HarmTrans[I * N + J] := Result.HarmTrans[I * N + J] + 0.14 * Result.HarmWeights[I] * Result.HarmWeights[J];
        if (Result.LeadWeights[I] > 0.02) and (Result.LeadWeights[J] > 0.02) then
          Result.LeadTrans[I * N + J] := Result.LeadTrans[I * N + J] + 0.18 * Result.LeadWeights[I] * Result.LeadWeights[J];
      end;
    for K := 0 to OrchestrationKitCount - 1 do
      for K2 := 0 to OrchestrationKitCount - 1 do
        if (K <> K2) and (Result.KitWeights[K] > 0.02) and (Result.KitWeights[K2] > 0.02) then
          Result.KitTrans[K, K2] := Result.KitTrans[K, K2] + 0.12 * Result.KitWeights[K] * Result.KitWeights[K2];
    for A1 := 0 to OrchestrationAuxCount - 1 do
      for A2 := 0 to OrchestrationAuxCount - 1 do
        if (A1 <> A2) and (Result.AuxWeights[A1] > 0.02) and (Result.AuxWeights[A2] > 0.02) then
          Result.AuxTrans[A1, A2] := Result.AuxTrans[A1, A2] + 0.18 * Result.AuxWeights[A1] * Result.AuxWeights[A2];
  end;

  for I := 0 to N - 1 do
  begin
    Result.Voices[I].BassTimbre := FinalizeTimbreAccum(LBassAcc[I]);
    Result.Voices[I].HarmTimbre := FinalizeTimbreAccum(LHarmAcc[I]);
    Result.Voices[I].LeadTimbre := FinalizeTimbreAccum(LLeadAcc[I]);
  end;

  NormalizeVector(Result.BassWeights);
  NormalizeVector(Result.HarmWeights);
  NormalizeVector(Result.LeadWeights);
  NormalizeVector(Result.KitWeights);
  NormalizeVector(Result.AuxWeights);
  NormalizeFlatRows(Result.BassHarmCooccur, N, N);
  NormalizeFlatRows(Result.HarmLeadCooccur, N, N);
  NormalizeFlatRows(Result.HarmKitCooccur, N, OrchestrationKitCount);
  NormalizeFlatRows(Result.ArcLeadCooccur, StyleArcCount, N);
  NormalizeFlatRows(Result.BassTrans, N, N);
  NormalizeFlatRows(Result.HarmTrans, N, N);
  NormalizeFlatRows(Result.LeadTrans, N, N);
  for LArc := 0 to StyleArcCount - 1 do NormalizeVector(Result.ArcAuxCooccur[LArc]);
  for LTex := 0 to StyleTexCount - 1 do NormalizeVector(Result.TexAuxCooccur[LTex]);
  for K := 0 to OrchestrationKitCount - 1 do NormalizeVector(Result.KitTrans[K]);
  for A1 := 0 to OrchestrationAuxCount - 1 do NormalizeVector(Result.AuxTrans[A1]);

  if Length(Result.WindowCounts) > 0 then
    Result.SourceWindowCount := Length(Result.WindowCounts);
  Result.Valid := (N > 0);
  Result.OriginSummary := FormatBlendedOrigin(LLabels, LWts);
end;

function SummarizeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): String;
var
  I, J, N, LBestH, LBestL, LBestK, LBestA: Integer;
  LBestPairVal: Double;
  LPairStr: String;
begin
  if (not ACorpus.Valid) or (Length(ACorpus.Voices) = 0) then
    Exit('Static instrumentation (no orchestration graph)');
  N := Length(ACorpus.Voices);
  LBestH := -1; LBestL := -1; LBestPairVal := -1.0;
  for I := 0 to N - 1 do
    if ACorpus.HarmWeights[I] >= 0.05 then
      for J := 0 to N - 1 do
        if (ACorpus.LeadWeights[J] >= 0.05) and
           (ACorpus.HarmWeights[I] * ACorpus.HarmLeadCooccur[I * N + J] > LBestPairVal) then
        begin
          LBestPairVal := ACorpus.HarmWeights[I] * ACorpus.HarmLeadCooccur[I * N + J];
          LBestH := I;
          LBestL := J;
        end;
  LBestK := 0;
  for I := 1 to OrchestrationKitCount - 1 do
    if ACorpus.KitWeights[I] > ACorpus.KitWeights[LBestK] then LBestK := I;
  LBestA := 0;
  for I := 1 to OrchestrationAuxCount - 1 do
    if ACorpus.AuxWeights[I] > ACorpus.AuxWeights[LBestA] then LBestA := I;
  if (LBestH >= 0) and (LBestL >= 0) then
    LPairStr := ACorpus.Voices[LBestH].InstrumentId + ' <-> ' + ACorpus.Voices[LBestL].InstrumentId
  else
    LPairStr := ACorpus.Voices[0].InstrumentId;
  Result := Format('Orchestration Graph (%d voices, %d windows: %s | kit %s | aux %s)',
    [N, ACorpus.SourceWindowCount, LPairStr,
     PercussionCharacterKey(TPercussionCharacter(LBestK)),
     OrchestrationAuxKey(TOrchestrationAuxKind(LBestA))]);
end;

procedure InheritBlendedLayers(var AArchetype: TLearnedSongArchetype;
  const ABlend: TLearnedStyleGraph);
begin
  { A song still supplies its tempo and identity. Empty local layers inherit
    the explicit blend on selection, including after a save and reload. }
  if ABlend.ProductionCorpus.Valid then
    AArchetype.ProductionCorpus := DefaultLearnedProductionCorpus;
  if ABlend.MotifBank.Valid and (Length(ABlend.MotifBank.Motifs) > 0) then
    AArchetype.MotifBank := DefaultLearnedMotifBank;
  if ABlend.OrchestrationCorpus.Valid then
    AArchetype.OrchestrationCorpus := DefaultLearnedOrchestrationCorpus;
  if ABlend.Profile.Valid then
    AArchetype.Profile := DefaultAcousticProfile;
end;

function BlendStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double;
  const ABlendAcoustics: Boolean): TLearnedStyleGraph;
var
  I, N, LJ, LK, LOutIdx: Integer;
  LDonors: Integer;
  LCorpora: array of TLearnedProductionCorpus;
  LBanks: array of TLearnedMotifBank;
  LOrchs: array of TLearnedOrchestrationCorpus;
  LProfiles: array of TAcousticProfile;
  LW: array of Double;
  LArcOut: TLearnedSongArchetypes;
  LSumW, LDonorW: Double;
  LTmp: TLearnedSongArchetype;
begin
  Result := DefaultLearnedStyleGraph;
  N := Length(AStyles);
  if N = 0 then Exit;
  SetLength(LCorpora, N);
  SetLength(LBanks, N);
  SetLength(LOrchs, N);
  SetLength(LProfiles, N);
  SetLength(LW, N);
  LDonors := 0;
  for I := 0 to N - 1 do
  begin
    LCorpora[I] := AStyles[I].ProductionCorpus;
    LBanks[I] := AStyles[I].MotifBank;
    LOrchs[I] := AStyles[I].OrchestrationCorpus;
    LProfiles[I] := AStyles[I].Profile;
    if I <= High(AWeights) then LW[I] := AWeights[I] else LW[I] := 1.0;
    if (LW[I] > 0) and (LCorpora[I].Valid or LBanks[I].Valid or LOrchs[I].Valid or
       (ABlendAcoustics and LProfiles[I].Valid)) then
      Inc(LDonors);
  end;
  Result.ProductionCorpus := PoolProductionCorpora(LCorpora, LW, [], True);
  Result.MotifBank := BlendMotifBanks(LBanks, LW);
  Result.OrchestrationCorpus := BlendOrchestrationCorpora(LOrchs, LW);
  if ABlendAcoustics then
    Result.Profile := BlendAcousticProfiles(LProfiles, LW);
  // Preserve weighted Layer 0 Song Archetypes across blended styles
  LArcOut := nil;
  LSumW := 0.0;
  for I := 0 to N - 1 do
    if (Length(AStyles[I].Archetypes) > 0) and (LW[I] > 0.0) then
      LSumW := LSumW + LW[I];
  if LSumW > 1e-9 then
  begin
    for I := 0 to N - 1 do
    begin
      if (Length(AStyles[I].Archetypes) = 0) or (LW[I] <= 0.0) then Continue;
      LDonorW := LW[I] / LSumW;
      for LJ := 0 to High(AStyles[I].Archetypes) do
      begin
        LOutIdx := Length(LArcOut);
        SetLength(LArcOut, LOutIdx + 1);
        LArcOut[LOutIdx] := CopyLearnedSongArchetype(AStyles[I].Archetypes[LJ]);
        if LDonors > 1 then
          InheritBlendedLayers(LArcOut[LOutIdx], Result);
        LArcOut[LOutIdx].Weight := Max(0.01, LArcOut[LOutIdx].Weight) * LDonorW;
      end;
    end;
    for I := 0 to High(LArcOut) - 1 do
      for LJ := I + 1 to High(LArcOut) do
        if LArcOut[LJ].Weight > LArcOut[I].Weight then
        begin
          LTmp := LArcOut[I];
          LArcOut[I] := LArcOut[LJ];
          LArcOut[LJ] := LTmp;
        end;
    if Length(LArcOut) > MaximumSongArchetypes then
      SetLength(LArcOut, MaximumSongArchetypes);
    LSumW := 0.0;
    for LK := 0 to High(LArcOut) do LSumW := LSumW + LArcOut[LK].Weight;
    for LK := 0 to High(LArcOut) do
    begin
      if LSumW > 1e-9 then LArcOut[LK].Weight := LArcOut[LK].Weight / LSumW;
      LArcOut[LK].ArchetypeId := 'arch-' + IntToStr(LK + 1);
    end;
    Result.Archetypes := LArcOut;
  end;
  Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
    Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
  if Result.ProductionCorpus.OriginSummary <> '' then
    Result.DonorLabel := Result.ProductionCorpus.OriginSummary
  else if Result.OrchestrationCorpus.OriginSummary <> '' then
    Result.DonorLabel := Result.OrchestrationCorpus.OriginSummary
  else
    Result.DonorLabel := Result.MotifBank.OriginSummary;
end;

function BlendStyleGraphsDimensional(const ALeft, ARight: TLearnedStyleGraph;
  const ARhythmLeft, ARhythmRight, AMelodyLeft, AMelodyRight,
  AInstLeft, AInstRight, ASoundLeft, ASoundRight, AFormLeft, AFormRight: Double;
  const ABlendAcoustics: Boolean;
  const ARhythmDonorScale: Double;
  const AMelodyDonorScale: Double;
  const ARhythmPrimary: Integer;
  const AMelodyPrimary: Integer): TLearnedStyleGraph;
var
  LArcOut: TLearnedSongArchetypes;
  LStyles: array[0..1] of TLearnedStyleGraph;
  LFormW: array[0..1] of Double;
  LSumW, LDonorW, LScaleR, LScaleM: Double;
  I, LJ, LK, LOutIdx, LDonors, LKeepCnt: Integer;
  LTmp: TLearnedSongArchetype;
  LInL, LInR, LIsDonorOnly: Boolean;
  LKeptPats: array of TLearnedDrumPattern;
  LKeptMotifs: array of TLearnedMotifItem;

  function DrumPatternSigMatch(const AA, AB: TLearnedDrumPattern): Boolean;
  var
    D, S: Integer;
  begin
    if (AA.Example.SourceId <> '') and (AA.Example.SourceId = AB.Example.SourceId) and
       (AA.Example.FirstFrame = AB.Example.FirstFrame) and (AA.Example.EndFrame = AB.Example.EndFrame) then
      Exit(True);
    for D := 0 to 2 do
      for S := 0 to 7 do
        if (AA.Steps[D, S] > 0) <> (AB.Steps[D, S] > 0) then
          Exit(False);
    Result := True;
  end;

  function PatternInCorpus(const APat: TLearnedDrumPattern; const ACorp: TLearnedProductionCorpus): Boolean;
  var
    Idx: Integer;
  begin
    for Idx := 0 to High(ACorp.DrumPatterns) do
      if DrumPatternSigMatch(APat, ACorp.DrumPatterns[Idx]) then
        Exit(True);
    Result := False;
  end;

  function MotifSigMatch(const AA, AB: TLearnedMotifItem): Boolean;
  var
    S: Integer;
  begin
    if AA.ActiveSteps <> AB.ActiveSteps then Exit(False);
    for S := 0 to 15 do
      if (AA.Action[S] <> AB.Action[S]) or
         ((AA.Action[S] = lmsAttack) and (AA.RelSemitone[S] <> AB.RelSemitone[S])) then
        Exit(False);
    Result := True;
  end;

  function MotifInBank(const AMotif: TLearnedMotifItem; const ABank: TLearnedMotifBank): Boolean;
  var
    Idx: Integer;
  begin
    for Idx := 0 to High(ABank.Motifs) do
      if MotifSigMatch(AMotif, ABank.Motifs[Idx]) then
        Exit(True);
    Result := False;
  end;

  procedure ApplyDonorScaleToBins(var AOut: array of Double;
    const ALeftBins, ARightBins: array of Double;
    const APrimary: Integer; const AScale: Double);
  var
    Idx: Integer;
    LHasL, LHasR, LDonorBin: Boolean;
    LSum, LBackup: array of Double;
    LTot: Double;
  begin
    SetLength(LBackup, Length(AOut));
    for Idx := 0 to High(AOut) do LBackup[Idx] := AOut[Idx];
    LTot := 0.0;
    for Idx := 0 to High(AOut) do
    begin
      LHasL := (Idx <= High(ALeftBins)) and (ALeftBins[Idx] > 1e-6);
      LHasR := (Idx <= High(ARightBins)) and (ARightBins[Idx] > 1e-6);
      if APrimary = 0 then LDonorBin := LHasR and (not LHasL)
      else if APrimary = 1 then LDonorBin := LHasL and (not LHasR)
      else LDonorBin := LHasL xor LHasR;
      if LDonorBin then
        AOut[Idx] := AOut[Idx] * AScale;
      LTot := LTot + AOut[Idx];
    end;
    if LTot <= 1e-9 then
      for Idx := 0 to High(AOut) do AOut[Idx] := LBackup[Idx]
    else
      for Idx := 0 to High(AOut) do AOut[Idx] := AOut[Idx] / LTot;
    LSum := nil;
    if Length(LSum) > 0 then ;
  end;
begin
  Result := DefaultLearnedStyleGraph;
  LStyles[0] := ALeft;
  LStyles[1] := ARight;
  LFormW[0] := Max(0.0, AFormLeft);
  LFormW[1] := Max(0.0, AFormRight);
  if (LFormW[0] <= 0.0) and (LFormW[1] <= 0.0) then LFormW[0] := 1.0;
  LScaleR := Max(0.0, Min(1.0, ARhythmDonorScale));
  LScaleM := Max(0.0, Min(1.0, AMelodyDonorScale));

  if (ARhythmLeft > 0.0) and (ARhythmRight > 0.0) then
  begin
    Result.ProductionCorpus := PoolProductionCorpora(
      [ALeft.ProductionCorpus, ARight.ProductionCorpus], [ARhythmLeft, ARhythmRight], [], True);
    if LScaleR < 0.999 then
    begin
      ApplyDonorScaleToBins(Result.ProductionCorpus.ArcWeights,
        ALeft.ProductionCorpus.ArcWeights, ARight.ProductionCorpus.ArcWeights, ARhythmPrimary, LScaleR);
      ApplyDonorScaleToBins(Result.ProductionCorpus.TexWeights,
        ALeft.ProductionCorpus.TexWeights, ARight.ProductionCorpus.TexWeights, ARhythmPrimary, LScaleR);
      ApplyDonorScaleToBins(Result.ProductionCorpus.FeelWeights,
        ALeft.ProductionCorpus.FeelWeights, ARight.ProductionCorpus.FeelWeights, ARhythmPrimary, LScaleR);
      if Length(Result.ProductionCorpus.DrumPatterns) > 1 then
      begin
        LKeepCnt := 0;
        SetLength(LKeptPats, Length(Result.ProductionCorpus.DrumPatterns));
        for I := 0 to High(Result.ProductionCorpus.DrumPatterns) do
        begin
          LInL := PatternInCorpus(Result.ProductionCorpus.DrumPatterns[I], ALeft.ProductionCorpus);
          LInR := PatternInCorpus(Result.ProductionCorpus.DrumPatterns[I], ARight.ProductionCorpus);
          if ARhythmPrimary = 0 then LIsDonorOnly := LInR and (not LInL)
          else if ARhythmPrimary = 1 then LIsDonorOnly := LInL and (not LInR)
          else LIsDonorOnly := LInL xor LInR;
          if LIsDonorOnly then
          begin
            if LScaleR <= 1e-6 then Continue;
            Result.ProductionCorpus.DrumPatterns[I].Weight :=
              Result.ProductionCorpus.DrumPatterns[I].Weight * LScaleR;
          end;
          LKeptPats[LKeepCnt] := Result.ProductionCorpus.DrumPatterns[I];
          Inc(LKeepCnt);
        end;
        if LKeepCnt > 0 then
        begin
          SetLength(LKeptPats, LKeepCnt);
          Result.ProductionCorpus.DrumPatterns := LKeptPats;
          RebuildGrooveTransitionsFromPockets(Result.ProductionCorpus);
        end;
      end;
    end;
  end
  else if ARhythmRight > 0.0 then
    Result.ProductionCorpus := CopyLearnedProductionCorpus(ARight.ProductionCorpus)
  else
    Result.ProductionCorpus := CopyLearnedProductionCorpus(ALeft.ProductionCorpus);

  if (AMelodyLeft > 0.0) and (AMelodyRight > 0.0) then
  begin
    Result.MotifBank := BlendMotifBanks([ALeft.MotifBank, ARight.MotifBank], [AMelodyLeft, AMelodyRight]);
    if (LScaleM < 0.999) and (Length(Result.MotifBank.Motifs) > 1) then
    begin
      LKeepCnt := 0;
      SetLength(LKeptMotifs, Length(Result.MotifBank.Motifs));
      for I := 0 to High(Result.MotifBank.Motifs) do
      begin
        LInL := MotifInBank(Result.MotifBank.Motifs[I], ALeft.MotifBank);
        LInR := MotifInBank(Result.MotifBank.Motifs[I], ARight.MotifBank);
        if AMelodyPrimary = 0 then LIsDonorOnly := LInR and (not LInL)
        else if AMelodyPrimary = 1 then LIsDonorOnly := LInL and (not LInR)
        else LIsDonorOnly := LInL xor LInR;
        if LIsDonorOnly then
        begin
          if LScaleM <= 1e-6 then Continue;
          Result.MotifBank.Motifs[I].Weight := Result.MotifBank.Motifs[I].Weight * LScaleM;
        end;
        LKeptMotifs[LKeepCnt] := Result.MotifBank.Motifs[I];
        Inc(LKeepCnt);
      end;
      if LKeepCnt > 0 then
      begin
        SetLength(LKeptMotifs, LKeepCnt);
        Result.MotifBank.Motifs := LKeptMotifs;
      end;
    end;
  end
  else if AMelodyRight > 0.0 then
    Result.MotifBank := CopyLearnedMotifBank(ARight.MotifBank)
  else
    Result.MotifBank := CopyLearnedMotifBank(ALeft.MotifBank);

  if (AInstLeft > 0.0) and (AInstRight > 0.0) then
    Result.OrchestrationCorpus := BlendOrchestrationCorpora(
      [ALeft.OrchestrationCorpus, ARight.OrchestrationCorpus], [AInstLeft, AInstRight])
  else if AInstRight > 0.0 then
    Result.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(ARight.OrchestrationCorpus)
  else
    Result.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(ALeft.OrchestrationCorpus);

  if ABlendAcoustics then
  begin
    if (ASoundLeft > 0.0) and (ASoundRight > 0.0) then
      Result.Profile := BlendAcousticProfiles([ALeft.Profile, ARight.Profile], [ASoundLeft, ASoundRight])
    else if ASoundRight > 0.0 then
      Result.Profile := ARight.Profile
    else
      Result.Profile := ALeft.Profile;
  end;

  LDonors := Ord((ARhythmLeft > 0.0) or (AMelodyLeft > 0.0) or (AInstLeft > 0.0) or (ASoundLeft > 0.0)) +
             Ord((ARhythmRight > 0.0) or (AMelodyRight > 0.0) or (AInstRight > 0.0) or (ASoundRight > 0.0));

  LArcOut := nil;
  LSumW := 0.0;
  for I := 0 to 1 do
    if (Length(LStyles[I].Archetypes) > 0) and (LFormW[I] > 0.0) then
      LSumW := LSumW + LFormW[I];
  if LSumW > 1e-9 then
  begin
    for I := 0 to 1 do
    begin
      if (Length(LStyles[I].Archetypes) = 0) or (LFormW[I] <= 0.0) then Continue;
      LDonorW := LFormW[I] / LSumW;
      for LJ := 0 to High(LStyles[I].Archetypes) do
      begin
        LOutIdx := Length(LArcOut);
        SetLength(LArcOut, LOutIdx + 1);
        LArcOut[LOutIdx] := CopyLearnedSongArchetype(LStyles[I].Archetypes[LJ]);
        if LDonors > 1 then
          InheritBlendedLayers(LArcOut[LOutIdx], Result);
        LArcOut[LOutIdx].Weight := Max(0.01, LArcOut[LOutIdx].Weight) * LDonorW;
      end;
    end;
    for I := 0 to High(LArcOut) - 1 do
      for LJ := I + 1 to High(LArcOut) do
        if LArcOut[LJ].Weight > LArcOut[I].Weight then
        begin
          LTmp := LArcOut[I];
          LArcOut[I] := LArcOut[LJ];
          LArcOut[LJ] := LTmp;
        end;
    if Length(LArcOut) > MaximumSongArchetypes then
      SetLength(LArcOut, MaximumSongArchetypes);
    LSumW := 0.0;
    for LK := 0 to High(LArcOut) do LSumW := LSumW + LArcOut[LK].Weight;
    for LK := 0 to High(LArcOut) do
    begin
      if LSumW > 1e-9 then LArcOut[LK].Weight := LArcOut[LK].Weight / LSumW;
      LArcOut[LK].ArchetypeId := 'arch-' + IntToStr(LK + 1);
    end;
    Result.Archetypes := LArcOut;
  end;
  Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
    Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
  if Result.ProductionCorpus.OriginSummary <> '' then
    Result.DonorLabel := Result.ProductionCorpus.OriginSummary
  else if Result.OrchestrationCorpus.OriginSummary <> '' then
    Result.DonorLabel := Result.OrchestrationCorpus.OriginSummary
  else
    Result.DonorLabel := Result.MotifBank.OriginSummary;
end;

function SummarizeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): String;
var
  T, LTop1, LTop2, F, LF1, LF2, X, LX1, LX2: Integer;
  LFeelStr, LFxStr: String;
begin
  if not ACorpus.Valid then Exit('Heuristic priors (no corpus grammar)');
  LTop1 := 0;
  LTop2 := -1;
  for T := 1 to StyleTexCount - 1 do
    if ACorpus.TexWeights[T] > ACorpus.TexWeights[LTop1] then LTop1 := T;
  for T := 0 to StyleTexCount - 1 do
    if (T <> LTop1) and (ACorpus.TexWeights[T] > 0.05) and
       ((LTop2 < 0) or (ACorpus.TexWeights[T] > ACorpus.TexWeights[LTop2])) then
      LTop2 := T;
  LFeelStr := '';
  if ACorpus.HasLearnedTempoFeel then
  begin
    LF1 := 0;
    LF2 := -1;
    for F := 1 to StyleFeelCount - 1 do
      if ACorpus.FeelWeights[F] > ACorpus.FeelWeights[LF1] then LF1 := F;
    for F := 0 to StyleFeelCount - 1 do
      if (F <> LF1) and (ACorpus.FeelWeights[F] >= 0.08) and
         ((LF2 < 0) or (ACorpus.FeelWeights[F] > ACorpus.FeelWeights[LF2])) then
        LF2 := F;
    if LF2 >= 0 then
      LFeelStr := Format(' | feel %s %d%%/%s %d%%',
        [Copy(CStyleFeelTokens[LF1], 6, 24), Round(ACorpus.FeelWeights[LF1] * 100),
         Copy(CStyleFeelTokens[LF2], 6, 24), Round(ACorpus.FeelWeights[LF2] * 100)])
    else
      LFeelStr := Format(' | feel %s %d%%',
        [Copy(CStyleFeelTokens[LF1], 6, 24), Round(ACorpus.FeelWeights[LF1] * 100)]);
    if ACorpus.TempoSpreadRatio >= 0.025 then
      LFeelStr := LFeelStr + Format(' (tempo %.2fx..%.2fx)',
        [ACorpus.ObservedMinTempoRatio, ACorpus.ObservedMaxTempoRatio]);
  end;
  LFxStr := '';
  if ACorpus.HasLearnedFxSpace then
  begin
    LX1 := 0;
    LX2 := -1;
    for X := 1 to StyleFxCount - 1 do
      if ACorpus.FxWeights[X] > ACorpus.FxWeights[LX1] then LX1 := X;
    for X := 0 to StyleFxCount - 1 do
      if (X <> LX1) and (ACorpus.FxWeights[X] >= 0.08) and
         ((LX2 < 0) or (ACorpus.FxWeights[X] > ACorpus.FxWeights[LX2])) then
        LX2 := X;
    if LX2 >= 0 then
      LFxStr := Format(' | fx %s %d%%/%s %d%%',
        [Copy(CStyleFxTokens[LX1], 4, 24), Round(ACorpus.FxWeights[LX1] * 100),
         Copy(CStyleFxTokens[LX2], 4, 24), Round(ACorpus.FxWeights[LX2] * 100)])
    else
      LFxStr := Format(' | fx %s %d%%',
        [Copy(CStyleFxTokens[LX1], 4, 24), Round(ACorpus.FxWeights[LX1] * 100)]);
  end;
  if LTop2 >= 0 then
    Result := Format('Corpus-Learned (%d bars: %s %d%%, %s %d%%%s%s) - %s',
      [ACorpus.SourceBarCount,
       Copy(CStyleTexTokens[LTop1], 5, 32), Round(ACorpus.TexWeights[LTop1] * 100),
       Copy(CStyleTexTokens[LTop2], 5, 32), Round(ACorpus.TexWeights[LTop2] * 100),
       LFeelStr, LFxStr, ACorpus.OriginSummary])
  else
    Result := Format('Corpus-Learned (%d bars: %s %d%%%s%s) - %s',
      [ACorpus.SourceBarCount,
       Copy(CStyleTexTokens[LTop1], 5, 32), Round(ACorpus.TexWeights[LTop1] * 100),
       LFeelStr, LFxStr, ACorpus.OriginSummary]);
end;

function SummarizeLearnedMotifBank(const ABank: TLearnedMotifBank): String;
begin
  if not ABank.Valid then Exit('Heuristic phrase templates');
  Result := Format('Corpus-Learned (%d motifs from %d phrases) - %s',
    [Length(ABank.Motifs), ABank.SourcePhraseCount, ABank.OriginSummary]);
end;

function SummarizeMotifItem(const AItem: TLearnedMotifItem): String;
var
  S: Integer;
  LSym: String;
  LShared: String;
  LHasShared: Boolean;
begin
  Result := '';
  LShared := '';
  LHasShared := False;
  for S := 0 to 15 do
  begin
    if S = 8 then
      LShared := LShared + ' |';
    if AItem.SharedRiff[S].Partners = 0 then
      LShared := LShared + ' .'
    else
    begin
      LHasShared := True;
      LShared := LShared + ' ' + IntToStr(AItem.SharedRiff[S].Semitones);
      if (AItem.SharedRiff[S].Partners and RiffHarmony) <> 0 then
        LShared := LShared + 'H';
      if (AItem.SharedRiff[S].Partners and RiffLead) <> 0 then
        LShared := LShared + 'L';
    end;
    if S = 8 then Result := Result + '|';
    case AItem.Action[S] of
      lmsRest: LSym := '.';
      lmsHold: LSym := '-';
    else
      if AItem.RelSemitone[S] >= 0 then
        LSym := '+' + IntToStr(AItem.RelSemitone[S])
      else
        LSym := IntToStr(AItem.RelSemitone[S]);
    end;
    if (S > 0) and (S <> 8) then Result := Result + ' ';
    Result := Result + LSym;
  end;
  Result := Format('[%d%% %s] %s', [Round(AItem.Weight * 100), AItem.SourceTag, Result]);
  if LHasShared then
    Result := Result + ' / Experimental bass (H harmony, L lead)' + LShared;
end;

function AcousticProfileDistance(const A, B: TAcousticProfile): Double;
var
  LSumSq: Double;
begin
  if (not A.Valid) or (not B.Valid) then Exit(0.0);
  LSumSq :=
    Sqr(A.Brightness01 - B.Brightness01) * 1.15 +
    Sqr(A.Grit01 - B.Grit01) * 1.40 +
    Sqr(A.GuitarFuzz01 - B.GuitarFuzz01) * 1.50 +
    Sqr(A.SubWeight01 - B.SubWeight01) * 1.00 +
    Sqr(A.DrumPresence01 - B.DrumPresence01) * 1.35 +
    Sqr(A.SpaceTail01 - B.SpaceTail01) * 0.90 +
    Sqr(A.SwingRatio01 - B.SwingRatio01) * 1.10 +
    Sqr(A.SidechainPump01 - B.SidechainPump01) * 0.85;
  Result := Sqrt(LSumSq / 8.85);
end;

procedure SortIntSlice(var A: array of Integer; const N: Integer);
var
  I, J, T: Integer;
begin
  for I := 0 to N - 2 do
    for J := I + 1 to N - 1 do
      if A[J] < A[I] then
      begin
        T := A[I]; A[I] := A[J]; A[J] := T;
      end;
end;

procedure SortDblSlice(var A: array of Double; const N: Integer);
var
  I, J: Integer;
  T: Double;
begin
  for I := 0 to N - 2 do
    for J := I + 1 to N - 1 do
      if A[J] < A[I] then
      begin
        T := A[I]; A[I] := A[J]; A[J] := T;
      end;
end;

procedure SegmentLongFormWindows(
  const ASourceIndices: array of Integer;
  const AWindowTempoUs: array of Integer;
  const AWindowProfiles: array of TAcousticProfile;
  const AWindowRms: array of Double;
  out ASegmentIds: TStyleIntegerArray;
  out ASegMedianTempoUs: TStyleIntegerArray;
  out ASegMedianRms: TStyleDoubleArray);
var
  N, I, J, LSegCount, LSegId, LTempoCnt, LRmsCnt: Integer;
  LNewSeg: Boolean;
  LPrevTempo, LCurTempo: Double;
  LDist: Double;
  LTempoBuf: array of Integer;
  LRmsBuf: array of Double;
begin
  ASegmentIds := nil;
  ASegMedianTempoUs := nil;
  ASegMedianRms := nil;
  N := Length(AWindowTempoUs);
  if N = 0 then Exit;
  SetLength(ASegmentIds, N);
  LSegCount := 1;
  ASegmentIds[0] := 0;
  for I := 1 to N - 1 do
  begin
    LNewSeg := False;
    if (I <= High(ASourceIndices)) and (ASourceIndices[I] <> ASourceIndices[I - 1]) then
      LNewSeg := True;
    if not LNewSeg then
    begin
      LPrevTempo := AWindowTempoUs[I - 1];
      LCurTempo := AWindowTempoUs[I];
      if (LPrevTempo > 100000.0) and (LCurTempo > 100000.0) then
      begin
        if Abs(LCurTempo - LPrevTempo) / Max(LPrevTempo, LCurTempo) > 0.055 then
          LNewSeg := True;
      end;
    end;
    if (not LNewSeg) and (I <= High(AWindowProfiles)) and
       AWindowProfiles[I].Valid and AWindowProfiles[I - 1].Valid then
    begin
      LDist := AcousticProfileDistance(AWindowProfiles[I - 1], AWindowProfiles[I]);
      if (AWindowProfiles[I].TimbreFamily <> AWindowProfiles[I - 1].TimbreFamily) and (LDist >= 0.24) then
        LNewSeg := True
      else if LDist >= 0.38 then
        LNewSeg := True;
    end;
    if LNewSeg then
      Inc(LSegCount);
    ASegmentIds[I] := LSegCount - 1;
  end;

  SetLength(ASegMedianTempoUs, LSegCount);
  SetLength(ASegMedianRms, LSegCount);
  SetLength(LTempoBuf, N);
  SetLength(LRmsBuf, N);
  for LSegId := 0 to LSegCount - 1 do
  begin
    LTempoCnt := 0;
    LRmsCnt := 0;
    for J := 0 to N - 1 do
    begin
      if ASegmentIds[J] <> LSegId then Continue;
      if AWindowTempoUs[J] > 100000 then
      begin
        LTempoBuf[LTempoCnt] := AWindowTempoUs[J];
        Inc(LTempoCnt);
      end;
      if (J <= High(AWindowRms)) and (AWindowRms[J] > 1e-6) then
      begin
        LRmsBuf[LRmsCnt] := AWindowRms[J];
        Inc(LRmsCnt);
      end;
    end;
    if LTempoCnt > 0 then
    begin
      SortIntSlice(LTempoBuf, LTempoCnt);
      if (LTempoCnt and 1) = 1 then
        ASegMedianTempoUs[LSegId] := LTempoBuf[LTempoCnt div 2]
      else
        ASegMedianTempoUs[LSegId] := (LTempoBuf[(LTempoCnt div 2) - 1] + LTempoBuf[LTempoCnt div 2]) div 2;
    end
    else
      ASegMedianTempoUs[LSegId] := 500000;
    if LRmsCnt > 0 then
    begin
      SortDblSlice(LRmsBuf, LRmsCnt);
      if (LRmsCnt and 1) = 1 then
        ASegMedianRms[LSegId] := LRmsBuf[LRmsCnt div 2]
      else
        ASegMedianRms[LSegId] := 0.5 * (LRmsBuf[(LRmsCnt div 2) - 1] + LRmsBuf[LRmsCnt div 2]);
    end
    else
      ASegMedianRms[LSegId] := 0.0;
  end;
end;

function BuildSongArchetypesFromWindows(
  const AProfiles: array of TAcousticProfile;
  const AProductions: array of TLearnedProductionCorpus;
  const AMotifs: array of TLearnedMotifBank;
  const AWeights: array of Double;
  const ASourceIndices: array of Integer;
  const AWindowTempoUs: array of Integer;
  const ASegmentIds: array of Integer;
  const AOriginSummary: String): TLearnedSongArchetypes;
type
  TSegSummary = record
    SegId: Integer;
    Weight: Double;
    BarCount: Integer;
    MedianTempoUs: Integer;
    Profile: TAcousticProfile;
    ChordExt01: Double;
    ClusterIdx: Integer;
  end;
  TClusterSeed = record
    MedianTempoUs: Integer;
    Profile: TAcousticProfile;
    ChordExt01: Double;
    Weight: Double;
    SegCount: Integer;
  end;
var
  N, I, J, K, LMaxSeg, LSegCount, LClusterCount, LBestCl, LWinCnt, LTopTex, LTopFeel: Integer;
  LSegs: array of TSegSummary;
  LClusters: array[0..MaximumSongArchetypes - 1] of TClusterSeed;
  LSegProfs: TAcousticProfiles;
  LSegW: array of Double;
  LTempoBuf: array of Integer;
  LTempoCnt, LBestBpm: Integer;
  LDist, LBestDist, LTempoDiff, LTotalW, LW, LBpm: Double;
  LClProfs: TAcousticProfiles;
  LClProds: array of TLearnedProductionCorpus;
  LClMotifs: array of TLearnedMotifBank;
  LClW: array of Double;
  LClSrcs, LClSegIds: array of Integer;
  LArchTmp: TLearnedSongArchetype;
  LFactLabel: String;
begin
  Result := nil;
  N := Length(AProductions);
  if N = 0 then Exit;
  LMaxSeg := 0;
  for I := 0 to High(ASegmentIds) do
    if ASegmentIds[I] > LMaxSeg then LMaxSeg := ASegmentIds[I];
  LSegCount := LMaxSeg + 1;
  SetLength(LSegs, LSegCount);
  SetLength(LTempoBuf, N);
  for I := 0 to LSegCount - 1 do
  begin
    LSegs[I] := Default(TSegSummary);
    LSegs[I].SegId := I;
    LSegs[I].ClusterIdx := -1;
    LWinCnt := 0;
    LTempoCnt := 0;
    for J := 0 to N - 1 do
    begin
      if (J <= High(ASegmentIds)) and (ASegmentIds[J] <> I) then Continue;
      Inc(LWinCnt);
    end;
    if LWinCnt = 0 then Continue;
    SetLength(LSegProfs, LWinCnt);
    SetLength(LSegW, LWinCnt);
    K := 0;
    for J := 0 to N - 1 do
    begin
      if (J <= High(ASegmentIds)) and (ASegmentIds[J] <> I) then Continue;
      if J <= High(AWeights) then LW := Max(0.01, AWeights[J]) else LW := 1.0;
      LSegs[I].Weight := LSegs[I].Weight + LW;
      LSegs[I].BarCount := LSegs[I].BarCount + AProductions[J].SourceBarCount;
      LSegs[I].ChordExt01 := LSegs[I].ChordExt01 + LW * Clamp01(AProductions[J].ChordExtensionRatio01);
      if J <= High(AProfiles) then LSegProfs[K] := AProfiles[J] else LSegProfs[K] := DefaultAcousticProfile;
      LSegW[K] := LW;
      if (J <= High(AWindowTempoUs)) and (AWindowTempoUs[J] > 100000) then
      begin
        LTempoBuf[LTempoCnt] := AWindowTempoUs[J];
        Inc(LTempoCnt);
      end;
      Inc(K);
    end;
    if LSegs[I].Weight > 1e-9 then
      LSegs[I].ChordExt01 := Clamp01(LSegs[I].ChordExt01 / LSegs[I].Weight);
    LSegs[I].Profile := BlendAcousticProfiles(LSegProfs, LSegW);
    if LTempoCnt > 0 then
    begin
      SortIntSlice(LTempoBuf, LTempoCnt);
      LSegs[I].MedianTempoUs := LTempoBuf[LTempoCnt div 2];
    end
    else
      LSegs[I].MedianTempoUs := 500000;
  end;

  LClusterCount := 0;
  for I := 0 to LSegCount - 1 do
  begin
    if LSegs[I].Weight <= 0.0 then Continue;
    LBestCl := -1;
    LBestDist := 1e9;
    for K := 0 to LClusterCount - 1 do
    begin
      LTempoDiff := Abs(Ln(Max(100000.0, ToFloat64(LSegs[I].MedianTempoUs)) /
                           Max(100000.0, ToFloat64(LClusters[K].MedianTempoUs)))) / 0.12;
      LDist := 0.55 * AcousticProfileDistance(LSegs[I].Profile, LClusters[K].Profile) +
               0.35 * Min(1.5, LTempoDiff) +
               0.10 * Abs(LSegs[I].ChordExt01 - LClusters[K].ChordExt01);
      if LDist < LBestDist then
      begin
        LBestDist := LDist;
        LBestCl := K;
      end;
    end;
    if (LBestCl >= 0) and ((LBestDist <= 0.36) or (LClusterCount >= MaximumSongArchetypes)) then
    begin
      LSegs[I].ClusterIdx := LBestCl;
      LClusters[LBestCl].Weight := LClusters[LBestCl].Weight + LSegs[I].Weight;
      Inc(LClusters[LBestCl].SegCount);
    end
    else
    begin
      LBestCl := LClusterCount;
      Inc(LClusterCount);
      LClusters[LBestCl].MedianTempoUs := LSegs[I].MedianTempoUs;
      LClusters[LBestCl].Profile := LSegs[I].Profile;
      LClusters[LBestCl].ChordExt01 := LSegs[I].ChordExt01;
      LClusters[LBestCl].Weight := LSegs[I].Weight;
      LClusters[LBestCl].SegCount := 1;
      LSegs[I].ClusterIdx := LBestCl;
    end;
  end;

  if LClusterCount = 0 then Exit;
  SetLength(Result, LClusterCount);
  LTotalW := 0.0;
  for K := 0 to LClusterCount - 1 do
    LTotalW := LTotalW + LClusters[K].Weight;

  for K := 0 to LClusterCount - 1 do
  begin
    Result[K] := DefaultLearnedSongArchetype;
    LWinCnt := 0;
    for J := 0 to N - 1 do
    begin
      I := 0;
      if J <= High(ASegmentIds) then I := ASegmentIds[J];
      if (I >= 0) and (I < LSegCount) and (LSegs[I].ClusterIdx = K) then
        Inc(LWinCnt);
    end;
    if LWinCnt = 0 then Continue;
    SetLength(LClProfs, LWinCnt);
    SetLength(LClProds, LWinCnt);
    SetLength(LClMotifs, LWinCnt);
    SetLength(LClW, LWinCnt);
    SetLength(LClSrcs, LWinCnt);
    SetLength(LClSegIds, LWinCnt);
    LTempoCnt := 0;
    LWinCnt := 0;
    for J := 0 to N - 1 do
    begin
      I := 0;
      if J <= High(ASegmentIds) then I := ASegmentIds[J];
      if (I < 0) or (I >= LSegCount) or (LSegs[I].ClusterIdx <> K) then Continue;
      if J <= High(AProfiles) then LClProfs[LWinCnt] := AProfiles[J] else LClProfs[LWinCnt] := DefaultAcousticProfile;
      LClProds[LWinCnt] := AProductions[J];
      if J <= High(AMotifs) then LClMotifs[LWinCnt] := AMotifs[J] else LClMotifs[LWinCnt] := DefaultLearnedMotifBank;
      if J <= High(AWeights) then LClW[LWinCnt] := Max(0.01, AWeights[J]) else LClW[LWinCnt] := 1.0;
      if J <= High(ASourceIndices) then LClSrcs[LWinCnt] := ASourceIndices[J] else LClSrcs[LWinCnt] := 0;
      LClSegIds[LWinCnt] := I;
      if (J <= High(AWindowTempoUs)) and (AWindowTempoUs[J] > 100000) then
      begin
        LTempoBuf[LTempoCnt] := AWindowTempoUs[J];
        Inc(LTempoCnt);
      end;
      Inc(LWinCnt);
    end;
    Result[K].Profile := BlendAcousticProfiles(LClProfs, LClW);
    Result[K].ProductionCorpus := BlendProductionCorporaSegmented(LClProds, LClW, LClSegIds);
    Result[K].MotifBank := BlendMotifBanks(LClMotifs, LClW);
    Result[K].OrchestrationCorpus := LearnOrchestrationCorpusFromWindows(
      LClProfs, LClProds, LClW, LClSrcs, AOriginSummary);
    Result[K].SegmentCount := LClusters[K].SegCount;
    Result[K].BarCount := Result[K].ProductionCorpus.SourceBarCount;
    Result[K].WithinSongTempoSpread := Result[K].ProductionCorpus.WithinSongTempoSpread;
    if LTotalW > 1e-9 then
      Result[K].Weight := LClusters[K].Weight / LTotalW
    else
      Result[K].Weight := 1.0 / LClusterCount;
    if LTempoCnt > 0 then
    begin
      SortIntSlice(LTempoBuf, LTempoCnt);
      Result[K].MedianTempoUs := LTempoBuf[LTempoCnt div 2];
    end
    else
      Result[K].MedianTempoUs := LClusters[K].MedianTempoUs;

    LBpm := 60000000.0 / Max(100000.0, ToFloat64(Result[K].MedianTempoUs));
    LBestBpm := Round(LBpm);
    LTopTex := 0;
    for I := 1 to StyleTexCount - 1 do
      if Result[K].ProductionCorpus.TexWeights[I] > Result[K].ProductionCorpus.TexWeights[LTopTex] then
        LTopTex := I;
    LTopFeel := 0;
    for I := 1 to StyleFeelCount - 1 do
      if Result[K].ProductionCorpus.FeelWeights[I] > Result[K].ProductionCorpus.FeelWeights[LTopFeel] then
        LTopFeel := I;
    LFactLabel := Format('%d BPM %s | %s',
      [LBestBpm, Copy(CStyleFeelTokens[LTopFeel], 6, 24), Copy(CStyleTexTokens[LTopTex], 5, 24)]);
    if Result[K].ProductionCorpus.ChordExtensionRatio01 >= 0.25 then
      LFactLabel := LFactLabel + ' | ext-chords';
    Result[K].LabelText := LFactLabel;
  end;

  for I := 0 to High(Result) - 1 do
    for J := I + 1 to High(Result) do
      if Result[J].Weight > Result[I].Weight then
      begin
        LArchTmp := Result[I];
        Result[I] := Result[J];
        Result[J] := LArchTmp;
      end;
  for I := 0 to High(Result) do
    Result[I].ArchetypeId := 'arch-' + IntToStr(I + 1);
end;

function SelectSongArchetypeForSeed(const AStyle: TLearnedStyleGraph;
  const ASeed: Cardinal; const AExplicitIndex: Integer): TLearnedStyleGraph;
var
  N, I, LChosen: Integer;
  LSumW, LU, LAcc: Double;
  LH: Cardinal;
begin
  Result := CopyLearnedStyleGraph(AStyle);
  N := Length(AStyle.Archetypes);
  if (not AStyle.Valid) or (N = 0) then Exit;

  if (AExplicitIndex >= 0) and (AExplicitIndex < N) then
    LChosen := AExplicitIndex
  else if N = 1 then
    LChosen := 0
  else
  begin
    LSumW := 0.0;
    for I := 0 to N - 1 do
      LSumW := LSumW + Max(0.01, AStyle.Archetypes[I].Weight);
    LH := ASeed xor $9E3779B9;
    LH := (LH xor (LH shr 16)) * $85EBCA6B;
    LH := (LH xor (LH shr 13)) * $C2B2AE35;
    LH := LH xor (LH shr 16);
    LU := (ToFloat64(LH and $00FFFFFF) / ToFloat64($01000000)) * LSumW;
    LAcc := 0.0;
    LChosen := 0;
    for I := 0 to N - 1 do
    begin
      LAcc := LAcc + Max(0.01, AStyle.Archetypes[I].Weight);
      if LU <= LAcc then
      begin
        LChosen := I;
        Break;
      end;
    end;
  end;

  if AStyle.Archetypes[LChosen].Profile.Valid then
    Result.Profile := AStyle.Archetypes[LChosen].Profile;
  if AStyle.Archetypes[LChosen].ProductionCorpus.Valid then
    Result.ProductionCorpus := CopyLearnedProductionCorpus(AStyle.Archetypes[LChosen].ProductionCorpus);
  if AStyle.Archetypes[LChosen].MotifBank.Valid and (Length(AStyle.Archetypes[LChosen].MotifBank.Motifs) > 0) then
    Result.MotifBank := CopyLearnedMotifBank(AStyle.Archetypes[LChosen].MotifBank);
  if AStyle.Archetypes[LChosen].OrchestrationCorpus.Valid then
    Result.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(AStyle.Archetypes[LChosen].OrchestrationCorpus);
  Result.MotifBank.Entrances := Copy(AStyle.MotifBank.Entrances);
  Result.ProductionCorpus.DrumSuggestions := AStyle.ProductionCorpus.DrumSuggestions;
  Result.ProductionCorpus.EntryCues := AStyle.ProductionCorpus.EntryCues;
  Result.SelectedArchetypeId := AStyle.Archetypes[LChosen].ArchetypeId;
  Result.SelectedArchetypeTempoUs := AStyle.Archetypes[LChosen].MedianTempoUs;
end;

end.
