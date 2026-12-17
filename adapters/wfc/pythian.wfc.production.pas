(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.production;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.wfc.style.learner;

const
  WfcProductionPlanVersion = 5;
  WfcProductionPassCount = 7;
  WfcProductionOrchestratedPassCount = 11;
  WfcProductionCellsPerBar = 8;
  ProductionArcSmoothingSeconds = 0.180;
  MaximumProductionBars = 256;

type
  TProductionSectionKind = (
    pskIntro,
    pskThemeA,
    pskThemeAVar,
    pskContrastB,
    pskBreak,
    pskOutro
  );

  TProductionArcKind = (
    pakIntro,
    pakPulse,
    pakLift,
    pakPeak,
    pakDrop,
    pakResolve
  );

  TProductionBassStyle = (
    pbsSustain,
    pbsEighthDrive,
    pbsOctavePump,
    pbsSyncopated,
    pbsTripletLock,
    pbsGallop
  );

  TProductionArpStyle = (
    pasOff,
    pasEighthChime,
    pasSixteenthUp,
    pasSixteenthUpDown,
    pasGatedPad,
    pasArpeggioFlow
  );

  TProductionGuitarStyle = (
    pgsNone,
    pgsPowerRiff,
    pgsPalmChug,
    pgsStrumGroove,
    pgsHalfTimeHeavy,
    pgsBluesComp,
    pgsTripletRiff,
    pgsOffbeatChop,
    pgsGallopChug
  );

  TProductionTextureKind = (
    ptkOpenWash,
    ptkWarmPocket,
    ptkEighthDrive,
    ptkOctavePump,
    ptkChimeEighth,
    ptkArp16Up,
    ptkArp16UpDown,
    ptkGatedPulse,
    ptkPowerRiff,
    ptkPalmChug,
    ptkStrumGroove,
    ptkHalfTimeHeavy,
    ptkBluesPocket,
    ptkChamberPoly,
    ptkArpeggioFlow,
    ptkTripletGroove,
    ptkSyncopatedChop,
    ptkGallopDrive,
    ptkWaltzSway
  );

  TProductionTempoFeelKind = (
    pfkSteady,
    pfkHalfTime,
    pfkDoubleTime,
    pfkPullback,
    pfkPush,
    pfkRitard,
    pfkBreakdown
  );

  TProductionFxSpaceKind = (
    pfxDryIntimate,
    pfxWarmRoom,
    pfxKeyBloom,
    pfxDubEcho,
    pfxWideChorus,
    pfxCavernWash,
    pfxGatedHall
  );

  TProductionDrumPhraseRole = (
    dprSparse,
    dprPocketA,
    dprPocketB,
    dprDrive,
    dprFillLight,
    dprFillBig
  );

  TProductionGroovePatternKind = (
    pgkAuto,
    pgkSparse,
    pgkCore0,
    pgkCore1,
    pgkCore2,
    pgkCore3,
    pgkCore4,
    pgkCore5,
    pgkCore6,
    pgkCore7,
    pgkFill0,
    pgkFill1,
    pgkFill2,
    pgkFill3,
    pgkFill4,
    pgkFill5,
    pgkFill6,
    pgkFill7
  );

  TProductionVoicingRole = (
    pvrOpenTriad,
    pvrPowerStack,
    pvrPalmDyad,
    pvrShellSeventh,
    pvrArpRipple,
    pvrPedalDrone,
    pvrOffbeatStab
  );

  TProductionBarPin = record
    BarIndex: Integer;
    { Layer 1: Macro Section / Form Graph (4-bar phrase blocks) collapsed ABOVE Layer 2 }
    Section: TProductionSectionKind;
    SectionToken: String;
    SectionBlockIdx: Integer;
    BarInSection: Integer;      // 0..3 inside 4-bar section block
    SectionMotifSlot: Integer;  // 0=ThemeA, 1=ContrastB, -1=Intro/Break/Outro
    ArcToken: String;           // '' = unconstrained
    TextureToken: String;       // '' = unconstrained
    FeelToken: String;          // '' = unconstrained
    FxToken: String;            // '' = unconstrained
    DrumPhraseToken: String;    // '' = unconstrained
    GroovePatternToken: String; // '' = unconstrained
    VoicingToken: String;       // '' = unconstrained
    BassInstId: String;         // '' = unconstrained (Pass 7: orch_bass)
    HarmInstId: String;         // '' = unconstrained (Pass 8: orch_harmony)
    LeadInstId: String;         // '' = unconstrained (Pass 9: orch_lead)
    PercToken: String;          // '' = unconstrained (Pass 10: orch_perc 'kit_<k>+<aux>')
  end;
  TProductionBarPins = array of TProductionBarPin;

  TProductionOrchestrationConfig = record
    Enabled: Boolean;
    DynamicMode: Boolean;
    Corpus: TLearnedOrchestrationCorpus;
    DefaultBassId: String;
    DefaultHarmId: String;
    DefaultLeadId: String;
    DefaultKit: TPercussionCharacter;
    ForceKit: Boolean;
    DefaultAux: TOrchestrationAuxKind;
    ForceAux: Boolean;
    PrevChapterBassId: String;
    PrevChapterHarmId: String;
    PrevChapterLeadId: String;
    PrevChapterPercToken: String;
  end;

  TProductionBarPlan = record
    BarIndex: Integer;
    Arc: TProductionArcKind;
    { Layer 1: Macro Section / Form Graph (4-bar phrase blocks) collapsed ABOVE Layer 2 }
    Section: TProductionSectionKind;
    SectionToken: String;
    SectionBlockIdx: Integer;
    BarInSection: Integer;      // 0..3 inside 4-bar section block
    SectionMotifSlot: Integer;  // 0=ThemeA, 1=ContrastB, -1=Intro/Break/Outro
    ArcToken: String;
    Texture: TProductionTextureKind;
    TextureToken: String;
    Feel: TProductionTempoFeelKind;
    FeelToken: String;
    FxSpace: TProductionFxSpaceKind;
    FxSpaceToken: String;
    TempoScaleStart: Double; // Local tempo multiplier at bar start (e.g. 0.88..1.12)
    TempoScaleEnd: Double;   // Local tempo multiplier at bar end (ramps on ritard)
    BassStyle: TProductionBassStyle;
    ArpStyle: TProductionArpStyle;
    GuitarStyle: TProductionGuitarStyle;
    DynamicPercent: Integer;
    DrumDensityPercent: Integer;
    MeasuredKitOnly: Boolean;  { weak overall presence, locally supported strikes }
    DrumPhrase: TProductionDrumPhraseRole;
    DrumPhraseToken: String;
    GroovePattern: TProductionGroovePatternKind;
    GroovePatternToken: String;
    GroovePatternIndex: Integer; // -1 = auto/unlearned, 0..7 = learned DrumPatterns[] index
    Voicing: TProductionVoicingRole;
    VoicingToken: String;
    DisplacedVoicingToken: String; { nonempty when WFC resolved a stale choice }
    VoicingPinConflict: Boolean;
    { Passes 7..10: Per-bar collapsed WFC orchestration & percussion variety }
    BassInstId: String;
    HarmInstId: String;
    LeadInstId: String;
    PercKit: TPercussionCharacter;
    AuxPerc: TOrchestrationAuxKind;
    PercToken: String;
    ArpVelocity: Integer;
    FilterCutoffScale: Double;
    BloomSend01: Double;
    EchoSend01: Double;
    ChorusSend01: Double;
    PhaserSend01: Double;
    DrumHallSend01: Double;
    BloomDuck01: Double;
    BloomShimmer01: Double;
    SnareGate01: Double;
    StereoWidth: Double;
    FxWetScale01: Double;
    SidechainPump01: Double; { Universal kick-driven rhythmic ducking depth (0..1) }
    { Universal rhythmic subdivision & meter DNA propagated from DSP/corpus }
    PulseSubdivision: Integer;
    MeterNumerator: Integer;
    TripletFeel01: Double;
    Syncopation01: Double;
    GallopFeel01: Double;
    RhythmicRest01: Double;
    Pinned: Boolean;
  end;
  TProductionBarPlans = array of TProductionBarPlan;

  TProductionArcKindArray = array of TProductionArcKind;
  { Sparse compatible bar-arc proposal negotiated across a Phrase <-> Arrangement
    visible bridge (Stage R3). Never overrides explicit operator bar pins. }
  TProductionReplyArcRequest = record
    BarIndex: Integer;
    PhraseIndex: Integer;
    PreferredArc: TProductionArcKind;
    AllowedArcs: TProductionArcKindArray;
    Required: Boolean;
    RelationId: String;
    Reason: String;
  end;
  TProductionReplyArcRequests = array of TProductionReplyArcRequest;

  { Solved bar-level Linked WFC Production, Texture, Tempo-Feel & FX-Space Graph
    (Graph 2). Operates on a coarser bar-level shape (BarCount x 1 across 4 WFC
    passes: 'macro_arc' -> 'texture' -> 'tempo_feel' -> 'fx_space') and links
    directly to Graph 1's 8th-note solved harmony/bass/chords plus the measured
    TAcousticProfile at performance time. }
  TProductionBarFrames = array of Int64;

  { Solved contiguous macro song section summary on the master clock.
    Portable native + pas2js. }
  TCompositionSection = record
    Index: Integer;
    SectionId: String;
    Kind: TProductionSectionKind;
    Token: String;
    LabelName: String;
    StartBar: Integer;
    EndBar: Integer;
    StartFrame: Int64;
    EndFrame: Int64;
    MotifSlot: Integer;
    ArcSummary: String;
    TransitionKind: String;
    TransitionOut: String;
    Tension01: Double;
    MotifDevelopment: String;
    HasHookReturn: Boolean;
    PlannedEnding: Boolean;
  end;
  TCompositionSections = array of TCompositionSection;

  TProductionPlan = record
    Enabled: Boolean;
    Solved: Boolean;
    Version: Integer;
    Seed: TGraphSeed;
    BarCount: Integer;
    PassCount: Integer;
    GraphShape: String;
    Profile: TAcousticProfile;
    Bars: TProductionBarPlans;
    ArchetypeId: String;
    ArchetypeLabel: String;
    SectionSummary: String;
    ArcSummary: String;
    TextureSummary: String;
    FeelSummary: String;
    FxSummary: String;
    DrumPhraseSummary: String;
    GroovePatternSummary: String;
    CorePatternCount, FillPatternCount: Integer;
    VoicingSummary: String;
    MinTempoScale: Double;
    MaxTempoScale: Double;
    HasTempoVariation: Boolean;
    LearnedFromCorpus: Boolean;
    LearnedBarCount: Integer;
    DonorSummary: String;
    LearnedSummary: String;
    OrchestrationEnabled: Boolean;
    OrchestrationSummary: String;
    OrchestrationVoicesSummary: String;
    UsedGrooveTransitions: Boolean;
    GrooveTransRelaxed: Boolean;
    RelaxedRulesUsed: Boolean;
    FormOrigin: String;            // 'measured_tendencies' | 'authored_fallback'
    FormTendenciesSummary: String;
  end;

function DefaultProductionOrchestrationConfig: TProductionOrchestrationConfig;
function CopyProductionOrchestrationConfig(const ASrc: TProductionOrchestrationConfig): TProductionOrchestrationConfig;

function ProductionSectionToken(const ASec: TProductionSectionKind): String;
function ProductionArcToken(const AArc: TProductionArcKind): String;
function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
function ProductionFeelToken(const AFeel: TProductionTempoFeelKind): String;
function ProductionFxSpaceToken(const AFx: TProductionFxSpaceKind): String;
function ProductionDrumPhraseToken(const ARole: TProductionDrumPhraseRole): String;
function ProductionGroovePatternToken(const APat: TProductionGroovePatternKind): String;
function ProductionVoicingToken(const AVoic: TProductionVoicingRole): String;
function ProductionVoicingFits(const AVoicing: TProductionVoicingRole;
  const AArc: TProductionArcKind; const ATexture: TProductionTextureKind): Boolean;
function ProductionBassStyleName(const AStyle: TProductionBassStyle): String;
function ProductionArpStyleName(const AStyle: TProductionArpStyle): String;
function ProductionGuitarStyleName(const AStyle: TProductionGuitarStyle): String;
function TryParseProductionSectionToken(const AToken: String; out ASec: TProductionSectionKind): Boolean;
function TryParseProductionArcToken(const AToken: String; out AArc: TProductionArcKind): Boolean;
function TryParseProductionTextureToken(const AToken: String; out ATexture: TProductionTextureKind): Boolean;
function TryParseProductionFeelToken(const AToken: String; out AFeel: TProductionTempoFeelKind): Boolean;
function TryParseProductionFxSpaceToken(const AToken: String; out AFx: TProductionFxSpaceKind): Boolean;
function TryParseProductionDrumPhraseToken(const AToken: String; out ARole: TProductionDrumPhraseRole): Boolean;
function TryParseProductionGroovePatternToken(const AToken: String; out APat: TProductionGroovePatternKind): Boolean;
function TryParseProductionVoicingToken(const AToken: String; out AVoic: TProductionVoicingRole): Boolean;
function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;
function IsProductionEndingBar(const APlan: TProductionPlan; const ABarIndex: Integer): Boolean;
function IsProductionSectionTransitionBar(const APlan: TProductionPlan; const ABarIndex: Integer): Boolean;
function BuildCompositionSections(const APlan: TProductionPlan;
  const ABarStartFrames: TProductionBarFrames;
  const AMusicFrames: Int64): TCompositionSections;

{ Solves the 2-pass bar-level WFC production graph deterministically for
  ABarCount bars, shaped by AProfile and optional corpus-learned/blended grammar
  ALearned, seeded from ASeed. Portable native + pas2js. }
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus;
  const AOrch: TProductionOrchestrationConfig): TProductionPlan; overload;
{ Fundamental coupled WFC pass helper: feeds Graph 3 Phrase WFC's solved
  breath-fill and climax-lift bars back into Graph 2's native WFC pins (without
  ever overriding explicit operator pins) so drums, arcs & voicings answer
  the solo natively on the very first generation. }
function RefineProductionPlanWithPhraseSignals(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const AOperatorPins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus;
  const AOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean;
  const ABreathFillBars, AClimaxLiftBars: array of Boolean;
  const AReplyArcRequests: TProductionReplyArcRequests = nil): TProductionPlan;

implementation

uses
  pythian.audio,
  Math,
  pythian.instrument.recipe,
  pythian.instrument.catalog;

const
  CSectionTokens: array[TProductionSectionKind] of String = (
    'sec_intro', 'sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break', 'sec_outro'
  );

  CArcTokens: array[TProductionArcKind] of String = (
    'arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'
  );

  CTextureTokens: array[TProductionTextureKind] of String = (
    'tex_open_wash', 'tex_warm_pocket', 'tex_eighth_drive', 'tex_octave_pump',
    'tex_chime_eighth', 'tex_arp16_up', 'tex_arp16_updown', 'tex_gated_pulse',
    'tex_power_riff', 'tex_palm_chug', 'tex_strum_groove', 'tex_halftime_heavy',
    'tex_blues_pocket', 'tex_chamber_poly', 'tex_arpeggio_flow',
    'tex_triplet_groove', 'tex_syncopated_chop', 'tex_gallop_drive', 'tex_waltz_sway'
  );

  CFeelTokens: array[TProductionTempoFeelKind] of String = (
    'feel_steady', 'feel_halftime', 'feel_doubletime', 'feel_pullback',
    'feel_push', 'feel_ritard', 'feel_breakdown'
  );

  CFxSpaceTokens: array[TProductionFxSpaceKind] of String = (
    'fx_dry_intimate', 'fx_warm_room', 'fx_key_bloom', 'fx_dub_echo',
    'fx_wide_chorus', 'fx_cavern_wash', 'fx_gated_hall'
  );

  CDrumPhraseTokens: array[TProductionDrumPhraseRole] of String = (
    'drum_sparse', 'drum_pocket_a', 'drum_pocket_b', 'drum_drive',
    'drum_fill_light', 'drum_fill_big'
  );

  CGroovePatternTokens: array[TProductionGroovePatternKind] of String = (
    'gp_auto', 'gp_sparse',
    'gp_core_0', 'gp_core_1', 'gp_core_2', 'gp_core_3', 'gp_core_4', 'gp_core_5',
    'gp_core_6', 'gp_core_7',
    'gp_fill_0', 'gp_fill_1', 'gp_fill_2', 'gp_fill_3',
    'gp_fill_4', 'gp_fill_5', 'gp_fill_6', 'gp_fill_7'
  );

  CVoicingTokens: array[TProductionVoicingRole] of String = (
    'voic_open_triad', 'voic_power_stack', 'voic_palm_dyad',
    'voic_shell_7th', 'voic_arp_ripple', 'voic_pedal_drone', 'voic_offbeat_stab'
  );

type
  TVoicingDomain = record
    Arcs: set of TProductionArcKind;
    Textures: set of TProductionTextureKind;
  end;

const
  { Pass 6 and the final voicing check must use exactly the same domains. }
  VoicingDomains: array[TProductionVoicingRole] of TVoicingDomain = (
    (Arcs: [pakIntro..pakResolve]; Textures: [ptkOpenWash..ptkWaltzSway]),
    (Arcs: [pakPulse, pakLift, pakPeak, pakResolve];
     Textures: [ptkPowerRiff, ptkPalmChug, ptkHalfTimeHeavy, ptkEighthDrive,
       ptkOctavePump, ptkStrumGroove, ptkBluesPocket, ptkWarmPocket,
       ptkTripletGroove, ptkGallopDrive]),
    (Arcs: [pakPulse, pakLift, pakPeak];
     Textures: [ptkPalmChug, ptkPowerRiff, ptkEighthDrive, ptkHalfTimeHeavy,
       ptkGatedPulse, ptkTripletGroove, ptkGallopDrive]),
    (Arcs: [pakIntro..pakResolve];
     Textures: [ptkWarmPocket, ptkOpenWash, ptkBluesPocket, ptkStrumGroove,
       ptkChamberPoly, ptkChimeEighth, ptkArpeggioFlow, ptkTripletGroove,
       ptkSyncopatedChop, ptkWaltzSway]),
    (Arcs: [pakIntro, pakPulse, pakLift, pakPeak, pakResolve];
     Textures: [ptkArpeggioFlow, ptkArp16Up, ptkArp16UpDown, ptkChimeEighth,
       ptkChamberPoly, ptkOpenWash, ptkWarmPocket, ptkStrumGroove, ptkWaltzSway]),
    (Arcs: [pakIntro, pakDrop, pakResolve, pakPulse, pakLift];
     Textures: [ptkOpenWash, ptkHalfTimeHeavy, ptkBluesPocket, ptkWarmPocket,
       ptkPowerRiff, ptkGatedPulse, ptkTripletGroove, ptkWaltzSway]),
    (Arcs: [pakIntro, pakPulse, pakLift, pakPeak, pakResolve];
     Textures: [ptkSyncopatedChop, ptkTripletGroove, ptkStrumGroove,
       ptkBluesPocket, ptkWarmPocket, ptkPowerRiff])
  );

function ProductionVoicingFits(const AVoicing: TProductionVoicingRole;
  const AArc: TProductionArcKind; const ATexture: TProductionTextureKind): Boolean;
begin
  Result := (AArc in VoicingDomains[AVoicing].Arcs) and
    (ATexture in VoicingDomains[AVoicing].Textures);
end;

function DefaultProductionOrchestrationConfig: TProductionOrchestrationConfig;
begin
  Result := Default(TProductionOrchestrationConfig);
  Result.Enabled := False;
  Result.DynamicMode := False;
  Result.Corpus := DefaultLearnedOrchestrationCorpus;
  Result.DefaultBassId := 'sub-bass';
  Result.DefaultHarmId := 'electric-piano';
  Result.DefaultLeadId := 'soft-lead';
  Result.DefaultKit := pcRichStudio;
  Result.DefaultAux := oakNone;
  Result.ForceAux := False;
end;

function CopyProductionOrchestrationConfig(const ASrc: TProductionOrchestrationConfig): TProductionOrchestrationConfig;
begin
  Result := ASrc;
  Result.Corpus := CopyLearnedOrchestrationCorpus(ASrc.Corpus);
end;

function Clamp01(const AValue: Double): Double;
begin
  if (AValue <= 0.0) or IsNan(AValue) then Result := 0.0
  else if (AValue >= 1.0) or IsInfinite(AValue) then Result := 1.0
  else Result := AValue;
end;

function ProductionSectionToken(const ASec: TProductionSectionKind): String;
begin
  Result := CSectionTokens[ASec];
end;

function TryParseProductionSectionToken(const AToken: String; out ASec: TProductionSectionKind): Boolean;
var
  S: TProductionSectionKind;
  LNorm: String;
begin
  LNorm := LowerCase(Trim(AToken));
  for S := Low(TProductionSectionKind) to High(TProductionSectionKind) do
    if LNorm = CSectionTokens[S] then
    begin
      ASec := S;
      Exit(True);
    end;
  ASec := pskThemeA;
  Result := False;
end;

function ProductionArcToken(const AArc: TProductionArcKind): String;
begin
  Result := CArcTokens[AArc];
end;

function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
begin
  Result := CTextureTokens[ATexture];
end;

function ProductionFeelToken(const AFeel: TProductionTempoFeelKind): String;
begin
  Result := CFeelTokens[AFeel];
end;

function ProductionFxSpaceToken(const AFx: TProductionFxSpaceKind): String;
begin
  Result := CFxSpaceTokens[AFx];
end;

function ProductionDrumPhraseToken(const ARole: TProductionDrumPhraseRole): String;
begin
  Result := CDrumPhraseTokens[ARole];
end;

function ProductionGroovePatternToken(const APat: TProductionGroovePatternKind): String;
begin
  Result := CGroovePatternTokens[APat];
end;

function ProductionVoicingToken(const AVoic: TProductionVoicingRole): String;
begin
  Result := CVoicingTokens[AVoic];
end;

function ProductionBassStyleName(const AStyle: TProductionBassStyle): String;
begin
  case AStyle of
    pbsSustain:     Result := 'sustain';
    pbsEighthDrive: Result := '8th-drive';
    pbsOctavePump:  Result := 'octave-pump';
    pbsSyncopated:  Result := 'syncopated';
    pbsTripletLock: Result := 'triplet-lock';
    pbsGallop:      Result := 'gallop';
  end;
end;

function ProductionArpStyleName(const AStyle: TProductionArpStyle): String;
begin
  case AStyle of
    pasOff:             Result := 'off';
    pasEighthChime:     Result := '8th-chime';
    pasSixteenthUp:     Result := '16th-up';
    pasSixteenthUpDown: Result := '16th-updown';
    pasGatedPad:        Result := 'gated-pad';
    pasArpeggioFlow:    Result := 'arpeggio-flow';
  end;
end;

function ProductionGuitarStyleName(const AStyle: TProductionGuitarStyle): String;
begin
  case AStyle of
    pgsNone:          Result := 'none';
    pgsPowerRiff:     Result := 'power-riff';
    pgsPalmChug:      Result := 'palm-chug';
    pgsStrumGroove:   Result := 'strum-groove';
    pgsHalfTimeHeavy: Result := 'halftime-heavy';
    pgsBluesComp:     Result := 'blues-comp';
    pgsTripletRiff:   Result := 'triplet-riff';
    pgsOffbeatChop:   Result := 'offbeat-chop';
    pgsGallopChug:    Result := 'gallop-chug';
  end;
end;

function TryParseProductionArcToken(const AToken: String; out AArc: TProductionArcKind): Boolean;
var
  A: TProductionArcKind;
begin
  for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    if CArcTokens[A] = AToken then
    begin
      AArc := A;
      Exit(True);
    end;
  AArc := pakPulse;
  Result := False;
end;

function TryParseProductionTextureToken(const AToken: String; out ATexture: TProductionTextureKind): Boolean;
var
  T: TProductionTextureKind;
begin
  for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    if CTextureTokens[T] = AToken then
    begin
      ATexture := T;
      Exit(True);
    end;
  ATexture := ptkWarmPocket;
  Result := False;
end;

function TryParseProductionFeelToken(const AToken: String; out AFeel: TProductionTempoFeelKind): Boolean;
var
  F: TProductionTempoFeelKind;
begin
  for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    if CFeelTokens[F] = AToken then
    begin
      AFeel := F;
      Exit(True);
    end;
  AFeel := pfkSteady;
  Result := False;
end;

function TryParseProductionFxSpaceToken(const AToken: String; out AFx: TProductionFxSpaceKind): Boolean;
var
  X: TProductionFxSpaceKind;
begin
  for X := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
    if CFxSpaceTokens[X] = AToken then
    begin
      AFx := X;
      Exit(True);
    end;
  AFx := pfxWarmRoom;
  Result := False;
end;

function TryParseProductionDrumPhraseToken(const AToken: String;
  out ARole: TProductionDrumPhraseRole): Boolean;
var
  R: TProductionDrumPhraseRole;
begin
  for R := Low(TProductionDrumPhraseRole) to High(TProductionDrumPhraseRole) do
    if CDrumPhraseTokens[R] = AToken then
    begin
      ARole := R;
      Exit(True);
    end;
  ARole := dprPocketA;
  Result := False;
end;

function TryParseProductionGroovePatternToken(const AToken: String;
  out APat: TProductionGroovePatternKind): Boolean;
var
  P: TProductionGroovePatternKind;
begin
  for P := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
    if CGroovePatternTokens[P] = AToken then
    begin
      APat := P;
      Exit(True);
    end;
  APat := pgkAuto;
  Result := False;
end;

function TryParseProductionVoicingToken(const AToken: String;
  out AVoic: TProductionVoicingRole): Boolean;
var
  V: TProductionVoicingRole;
begin
  for V := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
    if CVoicingTokens[V] = AToken then
    begin
      AVoic := V;
      Exit(True);
    end;
  AVoic := pvrOpenTriad;
  Result := False;
end;

function ParseArcToken(const AToken: String): TProductionArcKind;
begin
  TryParseProductionArcToken(AToken, Result);
end;

function ParseTextureToken(const AToken: String): TProductionTextureKind;
begin
  TryParseProductionTextureToken(AToken, Result);
end;

function ParseFeelToken(const AToken: String): TProductionTempoFeelKind;
begin
  TryParseProductionFeelToken(AToken, Result);
end;

function ParseFxSpaceToken(const AToken: String): TProductionFxSpaceKind;
begin
  TryParseProductionFxSpaceToken(AToken, Result);
end;

function ParseDrumPhraseToken(const AToken: String): TProductionDrumPhraseRole;
begin
  TryParseProductionDrumPhraseToken(AToken, Result);
end;

function ParseGroovePatternToken(const AToken: String): TProductionGroovePatternKind;
begin
  TryParseProductionGroovePatternToken(AToken, Result);
end;

function ParseVoicingToken(const AToken: String): TProductionVoicingRole;
begin
  TryParseProductionVoicingToken(AToken, Result);
end;

function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;
begin
  Result := APlan;
  Result.Bars := Copy(APlan.Bars);
end;

procedure PopulateBarParameters(var ABar: TProductionBarPlan;
  const AProfile: TAcousticProfile; const ATempoGain, AMinScale, AMaxScale,
  APrevTempoScaleEnd: Double; const AFeelPinned: Boolean);
var
  LGain, LStart: Double;
begin
  ABar.ArcToken := CArcTokens[ABar.Arc];
  ABar.TextureToken := CTextureTokens[ABar.Texture];
  ABar.FeelToken := CFeelTokens[ABar.Feel];

  if AFeelPinned then
    LGain := Max(0.95, ATempoGain)
  else
    LGain := ATempoGain;
  { Separate master clock from metric layer feel: half-time and double-time
    keep a tight human pulse (+/-3..3.5%) while drums, bass, rhythm guitar, and
    lead carry contrasting rhythmic subdivisions. }
  case ABar.Feel of
    pfkSteady:
    begin
      ABar.TempoScaleStart := 1.00;
      ABar.TempoScaleEnd := 1.00;
    end;
    pfkHalfTime:
    begin
      ABar.TempoScaleStart := 1.00 - 0.030 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkDoubleTime:
    begin
      ABar.TempoScaleStart := 1.00 + 0.035 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkPullback:
    begin
      ABar.TempoScaleStart := 1.00 - 0.065 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkPush:
    begin
      ABar.TempoScaleStart := 1.00 + 0.060 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkRitard:
    begin
      { Begin ritardando seamlessly from the previous bar's exact ending tempo }
      LStart := APrevTempoScaleEnd;
      if (LStart < 0.75) or (LStart > 1.25) then LStart := 1.00;
      ABar.TempoScaleStart := LStart;
      if AFeelPinned then
        ABar.TempoScaleEnd := Min(LStart - 0.095 * LGain, 1.00 - 0.130 * LGain)
      else
        ABar.TempoScaleEnd := Min(LStart - 0.060 * LGain, 1.00 - 0.075 * LGain);
    end;
    pfkBreakdown:
    begin
      ABar.TempoScaleStart := 1.00 - 0.035 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
  end;
  if not AFeelPinned then
  begin
    ABar.TempoScaleStart := Max(AMinScale, Min(AMaxScale, ABar.TempoScaleStart));
    ABar.TempoScaleEnd := Max(AMinScale, Min(AMaxScale, ABar.TempoScaleEnd));
    if (ABar.Feel = pfkRitard) and (ABar.TempoScaleEnd > ABar.TempoScaleStart - 0.03) then
      ABar.TempoScaleEnd := Max(0.84, ABar.TempoScaleStart - 0.045);
  end
  else
  begin
    ABar.TempoScaleStart := Max(0.80, Min(1.20, ABar.TempoScaleStart));
    ABar.TempoScaleEnd := Max(0.80, Min(1.20, ABar.TempoScaleEnd));
    if (ABar.Feel = pfkRitard) and (ABar.TempoScaleEnd > ABar.TempoScaleStart - 0.04) then
      ABar.TempoScaleEnd := Max(0.78, ABar.TempoScaleStart - 0.08);
  end;

  case ABar.Arc of
    pakIntro:
    begin
      ABar.DynamicPercent := 74;
      ABar.DrumDensityPercent := 55;
      ABar.ArpVelocity := 64;
      ABar.FilterCutoffScale := 0.72;
    end;
    pakPulse:
    begin
      ABar.DynamicPercent := 90;
      ABar.DrumDensityPercent := 92;
      ABar.ArpVelocity := 74;
      ABar.FilterCutoffScale := 0.98;
    end;
    pakLift:
    begin
      ABar.DynamicPercent := 100;
      ABar.DrumDensityPercent := 100;
      ABar.ArpVelocity := 82;
      ABar.FilterCutoffScale := 1.16;
    end;
    pakPeak:
    begin
      ABar.DynamicPercent := 112;
      ABar.DrumDensityPercent := 106;
      ABar.ArpVelocity := 90;
      ABar.FilterCutoffScale := 1.38;
    end;
    pakDrop:
    begin
      ABar.DynamicPercent := 68;
      ABar.DrumDensityPercent := 34;
      ABar.ArpVelocity := 60;
      ABar.FilterCutoffScale := 0.62;
    end;
    pakResolve:
    begin
      ABar.DynamicPercent := 80;
      ABar.DrumDensityPercent := 64;
      ABar.ArpVelocity := 68;
      ABar.FilterCutoffScale := 0.78;
    end;
  end;

  ABar.GuitarStyle := pgsNone;

  case ABar.Texture of
    ptkOpenWash:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.DrumDensityPercent := Min(ABar.DrumDensityPercent, 60);
    end;
    ptkWarmPocket:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
    end;
    ptkEighthDrive:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasOff;
    end;
    ptkOctavePump:
    begin
      ABar.BassStyle := pbsOctavePump;
      ABar.ArpStyle := pasOff;
    end;
    ptkChimeEighth:
    begin
      if AProfile.Valid and (AProfile.BassPulse01 >= 0.45) then
        ABar.BassStyle := pbsEighthDrive
      else
        ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasEighthChime;
    end;
    ptkArp16Up:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasSixteenthUp;
    end;
    ptkArp16UpDown:
    begin
      if AProfile.Valid and (AProfile.SubWeight01 >= 0.45) then
        ABar.BassStyle := pbsOctavePump
      else
        ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasSixteenthUpDown;
    end;
    ptkGatedPulse:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasGatedPad;
    end;
    ptkPowerRiff:
    begin
      ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsPowerRiff;
    end;
    ptkPalmChug:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsPalmChug;
    end;
    ptkStrumGroove:
    begin
      ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsStrumGroove;
    end;
    ptkHalfTimeHeavy:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsHalfTimeHeavy;
    end;
    ptkBluesPocket:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsBluesComp;
    end;
    ptkChamberPoly:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsNone;
    end;
    ptkArpeggioFlow:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasArpeggioFlow;
      ABar.GuitarStyle := pgsNone;
    end;
    ptkTripletGroove:
    begin
      ABar.BassStyle := pbsTripletLock;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsTripletRiff;
    end;
    ptkSyncopatedChop:
    begin
      ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsOffbeatChop;
    end;
    ptkGallopDrive:
    begin
      ABar.BassStyle := pbsGallop;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsGallopChug;
    end;
    ptkWaltzSway:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      if AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfCleanPlucked]) then
        ABar.GuitarStyle := pgsStrumGroove
      else
        ABar.GuitarStyle := pgsNone;
    end;
  end;

  { Propagate measured universal rhythmic subdivision & meter DNA }
  ABar.PulseSubdivision := 2;
  ABar.MeterNumerator := 4;
  ABar.TripletFeel01 := 0.0;
  ABar.Syncopation01 := 0.18;
  ABar.GallopFeel01 := 0.0;
  ABar.RhythmicRest01 := 0.15;
  if AProfile.Valid then
  begin
    if AProfile.PulseSubdivision in [1, 2, 3, 4, 6] then
      ABar.PulseSubdivision := AProfile.PulseSubdivision;
    ABar.MeterNumerator := Max(2, Min(7, AProfile.MeterNumerator));
    ABar.TripletFeel01 := Clamp01(AProfile.TripletFeel01);
    ABar.Syncopation01 := Clamp01(AProfile.Syncopation01);
    ABar.GallopFeel01 := Clamp01(AProfile.GallopFeel01);
    ABar.RhythmicRest01 := Clamp01(AProfile.RhythmicRest01);
  end;
  if ABar.Texture = ptkTripletGroove then
  begin
    if not (ABar.PulseSubdivision in [3, 6]) then ABar.PulseSubdivision := 3;
    ABar.TripletFeel01 := Max(ABar.TripletFeel01, 0.72);
  end
  else if ABar.Texture = ptkGallopDrive then
  begin
    ABar.GallopFeel01 := Max(ABar.GallopFeel01, 0.72);
  end
  else if ABar.Texture = ptkSyncopatedChop then
  begin
    ABar.Syncopation01 := Max(ABar.Syncopation01, 0.68);
    ABar.RhythmicRest01 := Max(ABar.RhythmicRest01, 0.55);
  end
  else if (ABar.Texture = ptkWaltzSway) and (ABar.MeterNumerator = 4) then
  begin
    ABar.MeterNumerator := 3;
  end;

  { A quiet average can include individual windows that passed the
    learner's percussion checks. Only the selected pattern may supply
    hits in such a bar. Without one the drumless policy still applies. }
  if AProfile.Valid then
  begin
    if (AProfile.DrumPresence01 < 0.20) and not ABar.MeasuredKitOnly then
      ABar.DrumDensityPercent := 0
    else if AProfile.DrumPresence01 < 0.32 then
      ABar.DrumDensityPercent := Round(ABar.DrumDensityPercent * (0.45 + AProfile.DrumPresence01));
    if AProfile.DynamicRange01 >= 0.35 then
    begin
      case ABar.Arc of
        pakDrop:    ABar.DynamicPercent := Max(56, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 18.0));
        pakIntro:   ABar.DynamicPercent := Max(64, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 12.0));
        pakResolve: ABar.DynamicPercent := Max(68, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 10.0));
        pakPeak:    ABar.DynamicPercent := Min(122, ABar.DynamicPercent + Round(AProfile.DynamicRange01 * 10.0));
        pakPulse, pakLift: ;
      end;
    end;
  end;
end;

procedure PopulateBarFxSendParameters(var ABar: TProductionBarPlan;
  const AProfile: TAcousticProfile);
var
  LBloom, LEcho, LChorus, LPhaser, LDrumHall: Double;
  LDuck, LShimmer, LSnareGate, LWidth, LWetScale: Double;
  LClean, LSpace, LProfWidth, LDrumGate: Double;
begin
  ABar.FxSpaceToken := CFxSpaceTokens[ABar.FxSpace];

  case ABar.FxSpace of
    pfxDryIntimate:
    begin
      LBloom := 0.06;
      LEcho := 0.04;
      LChorus := 0.05;
      LPhaser := 0.00;
      LDrumHall := 0.08;
      LDuck := 0.35;
      LShimmer := 0.00;
      LSnareGate := 0.80;
      LWidth := 0.88;
      LWetScale := 0.38;
    end;
    pfxWarmRoom:
    begin
      LBloom := 0.22;
      LEcho := 0.12;
      LChorus := 0.16;
      LPhaser := 0.04;
      LDrumHall := 0.24;
      LDuck := 0.42;
      LShimmer := 0.06;
      LSnareGate := 0.65;
      LWidth := 1.02;
      LWetScale := 0.62;
    end;
    pfxKeyBloom:
    begin
      LBloom := 0.68;
      LEcho := 0.24;
      LChorus := 0.28;
      LPhaser := 0.10;
      LDrumHall := 0.28;
      LDuck := 0.62;
      LShimmer := 0.30;
      LSnareGate := 0.55;
      LWidth := 1.24;
      LWetScale := 0.88;
    end;
    pfxDubEcho:
    begin
      LBloom := 0.34;
      LEcho := 0.72;
      LChorus := 0.20;
      LPhaser := 0.14;
      LDrumHall := 0.26;
      LDuck := 0.52;
      LShimmer := 0.14;
      LSnareGate := 0.62;
      LWidth := 1.18;
      LWetScale := 0.86;
    end;
    pfxWideChorus:
    begin
      LBloom := 0.36;
      LEcho := 0.22;
      LChorus := 0.70;
      LPhaser := 0.34;
      LDrumHall := 0.24;
      LDuck := 0.46;
      LShimmer := 0.18;
      LSnareGate := 0.58;
      LWidth := 1.38;
      LWetScale := 0.84;
    end;
    pfxCavernWash:
    begin
      LBloom := 0.84;
      LEcho := 0.42;
      LChorus := 0.34;
      LPhaser := 0.16;
      LDrumHall := 0.48;
      LDuck := 0.34;
      LShimmer := 0.42;
      LSnareGate := 0.30;
      LWidth := 1.32;
      LWetScale := 0.96;
    end;
    pfxGatedHall:
    begin
      LBloom := 0.14;
      LEcho := 0.10;
      LChorus := 0.10;
      LPhaser := 0.05;
      LDrumHall := 0.68;
      LDuck := 0.55;
      LShimmer := 0.04;
      LSnareGate := 0.86;
      LWidth := 1.06;
      LWetScale := 0.74;
    end;
  end;

  { Smooth musical contour scaling by Pass 0 macro_arc }
  case ABar.Arc of
    pakIntro:
    begin
      LBloom := LBloom * 1.12;
      LDrumHall := LDrumHall * 0.82;
      LWetScale := LWetScale * 1.06;
    end;
    pakPulse: ;
    pakLift:
    begin
      LEcho := LEcho * 1.10;
      LChorus := LChorus * 1.08;
      LWidth := LWidth + 0.04;
    end;
    pakPeak:
    begin
      LDrumHall := LDrumHall * 1.16;
      LChorus := LChorus * 1.10;
      LWidth := LWidth + 0.06;
      LWetScale := LWetScale * 1.05;
    end;
    pakDrop:
    begin
      LBloom := LBloom * 1.22;
      LEcho := LEcho * 1.15;
      LDrumHall := LDrumHall * 0.60;
      LShimmer := LShimmer + 0.08;
      LWetScale := LWetScale * 1.08;
    end;
    pakResolve:
    begin
      LBloom := LBloom * 1.16;
      LEcho := LEcho * 1.08;
      LDrumHall := LDrumHall * 0.75;
      LWetScale := LWetScale * 1.04;
    end;
  end;

  { Continuous scaling from measured physical acoustics }
  if AProfile.Valid then
  begin
    LClean := Clamp01(1.0 - Max(Clamp01(AProfile.GuitarFuzz01) * 1.65,
      Max(0.0, Clamp01(AProfile.Grit01) - 0.38) * 1.45));
    LSpace := Clamp01(Max(AProfile.SpaceTail01, AProfile.MidSpaceTail01));
    LBloom := LBloom * (0.65 + 0.55 * Clamp01(AProfile.KeyDownBloom01) + 0.20 * LSpace);
    if (LClean < 0.45) and (not (ABar.FxSpace in [pfxKeyBloom, pfxCavernWash])) then
    begin
      LBloom := LBloom * (0.45 + 0.55 * LClean);
      LShimmer := LShimmer * LClean;
    end;
    LEcho := LEcho * (0.62 + 0.68 * Clamp01(AProfile.EchoStrength01));
    LChorus := LChorus * (0.62 + 0.65 * Clamp01(AProfile.ModulationDepth01));
    LPhaser := LPhaser * (0.60 + 0.70 * Clamp01(AProfile.ModulationDepth01));
    LProfWidth := 0.78 + 0.68 * Clamp01(Max(AProfile.MidStereoWidth01, AProfile.StereoWidth01 * 0.75));
    LWidth := 0.65 * LWidth + 0.35 * LProfWidth;
    if AProfile.DrumPresence01 < 0.20 then
      LDrumHall := 0.0
    else if AProfile.DrumPresence01 < 0.35 then
    begin
      LDrumGate := Clamp01((AProfile.DrumPresence01 - 0.18) / 0.17);
      LDrumHall := LDrumHall * LDrumGate;
    end;
  end;

  ABar.BloomSend01 := Clamp01(LBloom);
  ABar.EchoSend01 := Clamp01(LEcho);
  ABar.ChorusSend01 := Clamp01(LChorus);
  ABar.PhaserSend01 := Clamp01(LPhaser);
  ABar.DrumHallSend01 := Clamp01(LDrumHall);
  ABar.BloomDuck01 := Clamp01(LDuck);
  ABar.BloomShimmer01 := Clamp01(LShimmer);
  ABar.SnareGate01 := Clamp01(LSnareGate);
  ABar.StereoWidth := Max(0.50, Min(1.60, LWidth));
  ABar.FxWetScale01 := Clamp01(LWetScale);
end;

procedure AssignBarDrumPhraseRoles(var ABars: TProductionBarPlans);
var
  X, N: Integer;
  LRole: TProductionDrumPhraseRole;
  LNextEntersPeak, LNextFeelChanges, LNextLeavesQuiet, LIsLastBar: Boolean;
begin
  N := Length(ABars);
  for X := 0 to N - 1 do
  begin
    if ABars[X].DrumDensityPercent <= 0 then
    begin
      LRole := dprSparse;
    end
    else
    begin
      LIsLastBar := (X = N - 1);
      LNextEntersPeak := (X + 1 < N) and (ABars[X + 1].Arc = pakPeak) and
        (ABars[X].Arc <> pakPeak) and (ABars[X + 1].DrumDensityPercent > 0);
      LNextFeelChanges := (X + 1 < N) and (ABars[X + 1].Feel <> ABars[X].Feel) and
        (ABars[X + 1].Feel <> pfkBreakdown) and (ABars[X + 1].Feel <> pfkRitard) and
        (ABars[X + 1].DrumDensityPercent > 0);
      LNextLeavesQuiet := (X + 1 < N) and (ABars[X].Arc in [pakIntro, pakDrop]) and
        (ABars[X + 1].Arc in [pakPulse, pakLift, pakPeak]) and
        (ABars[X + 1].DrumDensityPercent > 0);

      if (ABars[X].Arc in [pakIntro, pakDrop, pakResolve]) or
         (ABars[X].Feel in [pfkBreakdown, pfkRitard]) then
      begin
        if LNextEntersPeak and (ABars[X].DrumDensityPercent >= 35) then
          LRole := dprFillBig
        else if LNextLeavesQuiet and (ABars[X].DrumDensityPercent >= 35) then
          LRole := dprFillLight
        else
          LRole := dprSparse;
      end
      else
      begin
        if (not LIsLastBar) and
           (LNextEntersPeak or LNextFeelChanges or
            (((X + 1) mod 8 = 0) and (not (ABars[X + 1].Arc in [pakResolve, pakDrop])))) then
          LRole := dprFillBig
        else if (not LIsLastBar) and (((X + 1) mod 4 = 0) and (ABars[X + 1].Arc <> pakDrop)) then
          LRole := dprFillLight
        else if (X mod 4) = 1 then
          LRole := dprPocketB
        else if (ABars[X].Arc = pakPeak) or (ABars[X].Feel = pfkDoubleTime) then
          LRole := dprDrive
        else if (ABars[X].Arc = pakLift) and ((X mod 4) = 2) then
          LRole := dprDrive
        else
          LRole := dprPocketA;
      end;
    end;
    ABars[X].DrumPhrase := LRole;
    ABars[X].DrumPhraseToken := CDrumPhraseTokens[LRole];
  end;
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, nil, DefaultLearnedProductionCorpus);
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, APins, DefaultLearnedProductionCorpus);
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus): TProductionPlan;
var
  LBars, X, LDropBar, LPeakBar, I: Integer;
  LGraph: TGraph;
  LOpts: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LPass0, LPass1, LPass2, LPass3, LPass4, LPass5, LPass6: TGraphValues;
  LAllowArp16, LAllowOctave, LAllowDrive, LAllowGated, LAllowChime: Boolean;
  LAllowPowerRiff, LAllowPalmChug, LAllowStrum, LAllowHalfTime, LAllowBluesPocket: Boolean;
  LAllowChamberPoly, LAllowArpFlow: Boolean;
  LAllowTriplet, LAllowSyncChop, LAllowGallop, LAllowWaltz: Boolean;
  LIsRock, LIsSpaciousBlues, LIsCleanPluck, LIsAcoustic: Boolean;
  LUseCorpus, LUsePatterns, LUseFeelCorpus, LUseFxCorpus, LHasMidIntroPin, LHasNonSeamPins: Boolean;
  LArcW: array[TProductionArcKind] of Integer;
  LTexW: array[TProductionTextureKind] of Integer;
  LFeelW: array[TProductionTempoFeelKind] of Integer;
  LFxW: array[TProductionFxSpaceKind] of Integer;
  LDrumW: array[TProductionDrumPhraseRole] of Integer;
  LGrooveW: array[TProductionGroovePatternKind] of Integer;
  LVoicW: array[TProductionVoicingRole] of Integer;
  LBeforeVoicingSolve: TGraphValues;
  LVoicArcs, LVoicTextures: array[TProductionVoicingRole] of TGraphValues;
  LCorePatMap, LFillPatMap: array[0..MaximumLearnedDrumPatterns - 1] of Integer;
  LCorePatCount, LFillPatCount: Integer;
  LAllowedTex, LAllTex, LAllArcs, LCorpusArcs: TGraphValues;
  LAllowedFeels, LAllFeels, LNonRitardFeels: TGraphValues;
  LSectionBlocks: array of TProductionSectionKind;
  LSectionCount: Integer;
  LWithinSpread, LPumpBase: Double;
  LPrevSec: String;
  LAllowedFx, LAllFx: TGraphValues;
  LAllDrums, LNonFillDrums, LAllGrooves, LAllowedGrooves, LNonFillGrooves, LAllVoic: TGraphValues;
  LSeenTex: array[TProductionTextureKind] of Boolean;
  LPinArc, LPinTex, LPinFeel, LPinFx, LPinDrum, LPinGroove, LPinVoic, LPinSection: array of String;
  LIsPinned: array of Boolean;
  LSecTmp: TProductionSectionKind;
  LIsSectionExit: Boolean;
  LSecSolveOk: Boolean;
  LArcTmp, LDomArc: TProductionArcKind;
  LTexTmp, LDomTex: TProductionTextureKind;
  LFeelTmp, LDomFeel: TProductionTempoFeelKind;
  LFxTmp, LDomFx: TProductionFxSpaceKind;
  LDrumTmp: TProductionDrumPhraseRole;
  LGrooveTmp: TProductionGroovePatternKind;
  LVoicTmp: TProductionVoicingRole;
  LPrevArc, LPrevFeel, LPrevFx, LPrevDrum, LPrevGroove, LPrevVoic: String;
  LTempoGain, LMinScaleBound, LMaxScaleBound, LBarMinS, LBarMaxS, LPrevEndScale: Double;
  LDomW, LMinFeelThresh, LActiveArcShare, LDomArcW, LDomTexW, LDomFxW, LMinFxThresh: Double;
  LCleanSpace, LSpace, LMidW: Double;
  LAttempt: Integer;
  LSolved, LAllowFinalRitard, LHasMeasuredForm: Boolean;
  LSecIntroW, LSecThemeAW, LSecThemeAVarW, LSecContrastBW, LSecBreakW, LSecOutroW: Integer;
  LContrastBlock: Integer;
  LSecCellW: TGraphValueWeights;

  procedure AddTex(var ADst: TGraphValues; const ATok: String);
  var
    K, N: Integer;
  begin
    for K := 0 to High(ADst) do
      if ADst[K] = ATok then Exit;
    N := Length(ADst);
    SetLength(ADst, N + 1);
    ADst[N] := ATok;
  end;

  function HasTex(const ASrc: TGraphValues; const ATok: String): Boolean;
  var
    K: Integer;
  begin
    for K := 0 to High(ASrc) do
      if ASrc[K] = ATok then Exit(True);
    Result := False;
  end;

  function IsWhiplashFeelPair(const AFrom, ATo: TProductionTempoFeelKind): Boolean;
  begin
    Result :=
      ((AFrom in [pfkPullback, pfkBreakdown]) and (ATo in [pfkPush, pfkDoubleTime])) or
      ((AFrom in [pfkPush, pfkDoubleTime]) and (ATo in [pfkPullback, pfkBreakdown]));
  end;

  function LearnedArcNeighbors(const AArc: TProductionArcKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionArcKind;
    LP, LTransMass: Double;
  begin
    Result := nil;
    LTransMass := 0.0;
    for Other := Low(TProductionArcKind) to High(TProductionArcKind) do
      LTransMass := LTransMass + ALearned.ArcTrans[Ord(AArc), Ord(Other)] +
        ALearned.ArcTrans[Ord(Other), Ord(AArc)];

    for Other := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      { Never allow non-intro bars to transition forward into arc_intro (nor
        allow arc_intro to follow a non-intro bar) unless an explicit mid-song
        operator intro pin demands it. }
      if (not LHasMidIntroPin) then
      begin
        if AOutgoing and (AArc <> pakIntro) and (Other = pakIntro) then Continue;
        if (not AOutgoing) and (AArc = pakIntro) and (Other <> pakIntro) then Continue;
      end;
      { When a corpus specifies arc weights without populating ArcTrans for
        this state, allow transitions among all active corpus arcs cleanly. }
      if LTransMass < 1e-6 then
      begin
        if HasTex(LCorpusArcs, CArcTokens[Other]) then
          AddTex(Result, CArcTokens[Other]);
        Continue;
      end;
      { Allow every section arc to sustain cleanly across consecutive bars }
      if Other = AArc then
      begin
        AddTex(Result, CArcTokens[Other]);
        Continue;
      end;
      { Bidirectional hub connection with LDomArc eliminates absorbing traps }
      if (AArc = LDomArc) or (Other = LDomArc) then
      begin
        AddTex(Result, CArcTokens[Other]);
        Continue;
      end;
      { Allow canonical section progression pairs (drop->lift->peak->resolve) so
        multi-section macro phrasing never deadlocks when sparse ArcTrans omits them }
      if (AOutgoing and
          (((AArc = pakDrop) and (Other = pakLift)) or
           ((AArc = pakLift) and (Other = pakPeak)) or
           ((AArc = pakPeak) and (Other = pakResolve)))) or
         ((not AOutgoing) and
          (((AArc = pakLift) and (Other = pakDrop)) or
           ((AArc = pakPeak) and (Other = pakLift)) or
           ((AArc = pakResolve) and (Other = pakPeak)))) then
      begin
        AddTex(Result, CArcTokens[Other]);
        Continue;
      end;
      if AOutgoing then
        LP := Max(ALearned.ArcTrans[Ord(AArc), Ord(Other)],
                  0.5 * ALearned.ArcTrans[Ord(Other), Ord(AArc)])
      else
        LP := Max(ALearned.ArcTrans[Ord(Other), Ord(AArc)],
                  0.5 * ALearned.ArcTrans[Ord(AArc), Ord(Other)]);
      if LP >= 0.04 then
        AddTex(Result, CArcTokens[Other]);
    end;
    if Length(Result) = 0 then
    begin
      if (not AOutgoing) and (AArc = pakIntro) and (not LHasMidIntroPin) then
        AddTex(Result, CArcTokens[pakIntro])
      else
        AddTex(Result, CArcTokens[LDomArc]);
    end;
  end;

  function LearnedTexArcs(const ATex: TProductionTextureKind): TGraphValues;
  var
    A: TProductionArcKind;
    Other: TProductionTextureKind;
    LRowHasAny: Boolean;
  begin
    Result := nil;
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if ALearned.ArcTexCooccur[Ord(A), Ord(ATex)] >= 0.03 then
        AddTex(Result, CArcTokens[A])
      else if (ATex = LDomTex) or
              (HasTex(LAllowedTex, CTextureTokens[ATex]) and (ALearned.TexWeights[Ord(ATex)] >= 0.08)) then
      begin
        { Bridge un-observed section arcs (e.g. arc_drop/arc_peak on legacy
          window-normalized bulk corpora) cleanly via active learned textures. }
        LRowHasAny := False;
        for Other := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if HasTex(LAllowedTex, CTextureTokens[Other]) and
             (ALearned.ArcTexCooccur[Ord(A), Ord(Other)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if not LRowHasAny then
          AddTex(Result, CArcTokens[A]);
      end;
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedTexNeighbors(const ATex: TProductionTextureKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionTextureKind;
    LP, LTransMass: Double;
  begin
    Result := nil;
    LTransMass := 0.0;
    for Other := Low(TProductionTextureKind) to High(TProductionTextureKind) do
      LTransMass := LTransMass + ALearned.TexTrans[Ord(ATex), Ord(Other)] +
        ALearned.TexTrans[Ord(Other), Ord(ATex)];
    if LTransMass < 1e-6 then
      Exit(Copy(LAllowedTex));

    for Other := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      if not HasTex(LAllowedTex, CTextureTokens[Other]) then Continue;
      { Bidirectional hub connection with LDomTex (parallel to LearnedArcNeighbors,
        LearnedFeelNeighbors and LearnedFxNeighbors) eliminates absorbing 1-texture
        traps on legacy or bulk-learned corpora whose within-window TexTrans
        diagonals approach 1.0! }
      if (Other = ATex) or (ATex = LDomTex) or (Other = LDomTex) then
      begin
        AddTex(Result, CTextureTokens[Other]);
        Continue;
      end;
      if AOutgoing then
        LP := Max(ALearned.TexTrans[Ord(ATex), Ord(Other)],
                  0.5 * ALearned.TexTrans[Ord(Other), Ord(ATex)])
      else
        LP := Max(ALearned.TexTrans[Ord(Other), Ord(ATex)],
                  0.5 * ALearned.TexTrans[Ord(ATex), Ord(Other)]);
      if LP >= 0.03 then
        AddTex(Result, CTextureTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedTex);
  end;

  function LearnedFeelArcs(const AFeel: TProductionTempoFeelKind): TGraphValues;
  var
    A: TProductionArcKind;
    Other: TProductionTempoFeelKind;
    LRowHasAny: Boolean;
  begin
    Result := nil;
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if ALearned.ArcFeelCooccur[Ord(A), Ord(AFeel)] >= 0.03 then
        AddTex(Result, CArcTokens[A])
      else if AFeel = LDomFeel then
      begin
        LRowHasAny := False;
        for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          if HasTex(LAllowedFeels, CFeelTokens[Other]) and
             (ALearned.ArcFeelCooccur[Ord(A), Ord(Other)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if not LRowHasAny then
          AddTex(Result, CArcTokens[A]);
      end;
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedFeelTexs(const AFeel: TProductionTempoFeelKind): TGraphValues;
  var
    T: TProductionTextureKind;
    Other: TProductionTempoFeelKind;
    LRowHasAny: Boolean;
  begin
    Result := nil;
    for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      if ALearned.TexFeelCooccur[Ord(T), Ord(AFeel)] >= 0.03 then
        AddTex(Result, CTextureTokens[T])
      else if (AFeel = LDomFeel) and HasTex(LAllowedTex, CTextureTokens[T]) then
      begin
        LRowHasAny := False;
        for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          if HasTex(LAllowedFeels, CFeelTokens[Other]) and
             (ALearned.TexFeelCooccur[Ord(T), Ord(Other)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if not LRowHasAny then
          AddTex(Result, CTextureTokens[T]);
      end;
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedTex);
  end;

  function LearnedFeelNeighbors(const AFeel: TProductionTempoFeelKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionTempoFeelKind;
    LP: Double;
  begin
    Result := nil;
    for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    begin
      if IsWhiplashFeelPair(AFeel, Other) then Continue;
      if (AFeel = LDomFeel) or (Other = LDomFeel) then
      begin
        AddTex(Result, CFeelTokens[Other]);
        Continue;
      end;
      if AOutgoing then
        LP := Max(ALearned.FeelTrans[Ord(AFeel), Ord(Other)],
                  0.5 * ALearned.FeelTrans[Ord(Other), Ord(AFeel)])
      else
        LP := Max(ALearned.FeelTrans[Ord(Other), Ord(AFeel)],
                  0.5 * ALearned.FeelTrans[Ord(AFeel), Ord(Other)]);
      if LP >= 0.04 then
        AddTex(Result, CFeelTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedFeels);
  end;

  function LearnedFxArcs(const AFx: TProductionFxSpaceKind): TGraphValues;
  var
    A: TProductionArcKind;
    Other: TProductionFxSpaceKind;
    LRowHasAny: Boolean;
  begin
    Result := nil;
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if ALearned.ArcFxCooccur[Ord(A), Ord(AFx)] >= 0.03 then
        AddTex(Result, CArcTokens[A])
      else if AFx = LDomFx then
      begin
        LRowHasAny := False;
        for Other := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
          if HasTex(LAllowedFx, CFxSpaceTokens[Other]) and
             (ALearned.ArcFxCooccur[Ord(A), Ord(Other)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if not LRowHasAny then
          AddTex(Result, CArcTokens[A]);
      end;
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedFxTexs(const AFx: TProductionFxSpaceKind): TGraphValues;
  var
    T: TProductionTextureKind;
    Other: TProductionFxSpaceKind;
    LRowHasAny: Boolean;
  begin
    Result := nil;
    for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      if ALearned.TexFxCooccur[Ord(T), Ord(AFx)] >= 0.03 then
        AddTex(Result, CTextureTokens[T])
      else if AFx = LDomFx then
      begin
        LRowHasAny := False;
        for Other := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
          if HasTex(LAllowedFx, CFxSpaceTokens[Other]) and
             (ALearned.TexFxCooccur[Ord(T), Ord(Other)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if not LRowHasAny then
          AddTex(Result, CTextureTokens[T]);
      end;
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedTex);
  end;

  function LearnedFxNeighbors(const AFx: TProductionFxSpaceKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionFxSpaceKind;
    LP, LTransMass: Double;
  begin
    Result := nil;
    LTransMass := 0.0;
    for Other := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
      LTransMass := LTransMass + ALearned.FxTrans[Ord(AFx), Ord(Other)] +
        ALearned.FxTrans[Ord(Other), Ord(AFx)];
    if LTransMass < 1e-6 then
      Exit(Copy(LAllowedFx));

    for Other := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
    begin
      if (Other = AFx) or (AFx = LDomFx) or (Other = LDomFx) then
      begin
        AddTex(Result, CFxSpaceTokens[Other]);
        Continue;
      end;
      if AOutgoing then
        LP := Max(ALearned.FxTrans[Ord(AFx), Ord(Other)],
                  0.5 * ALearned.FxTrans[Ord(Other), Ord(AFx)])
      else
        LP := Max(ALearned.FxTrans[Ord(Other), Ord(AFx)],
                  0.5 * ALearned.FxTrans[Ord(AFx), Ord(Other)]);
      if LP >= 0.04 then
        AddTex(Result, CFxSpaceTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedFx);
  end;

  procedure SolveSectionLockedFeels;
  var
    LSecLen, LSecCount, LSecIdx, X0, X1, LX, LSecTry, LDistinctFeels, LStrongFeelCount, K: Integer;
    LSecGraph: TGraph;
    LSecRep: TGraphSolveReport;
    LSecFeels, LFallbackFeels, LSecAllowed, LNeighbors, LEastNeighbors: TGraphValues;
    F, Other: TProductionTempoFeelKind;
    LUseTrans, LForbidAllSelf, LRelax, LSecSolved, LCompat, LNeedVariety, LHasFallback, LSeenF: Boolean;
    LScore, LP: Double;
    LArcK: TProductionArcKind;
    LTexK: TProductionTextureKind;
  begin
    if (not LSolved) or (LBars < 1) then Exit;
    if LBars >= 24 then LSecLen := 8
    else if LBars >= 8 then LSecLen := 4
    else if LBars >= 4 then LSecLen := 2
    else LSecLen := 1;
    LSecCount := (LBars + LSecLen - 1) div LSecLen;
    LSecSolved := False;
    LHasFallback := False;
    LSecFeels := nil;
    LFallbackFeels := nil;
    LStrongFeelCount := 0;
    if LUseFeelCorpus then
      for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
        if (F <> pfkRitard) and HasTex(LNonRitardFeels, CFeelTokens[F]) and
           (ALearned.FeelWeights[Ord(F)] >= 0.22) then
          Inc(LStrongFeelCount);
    LWithinSpread := ALearned.WithinSongTempoSpread;
    if (LWithinSpread <= 1e-6) and (ALearned.TempoSpreadRatio > 0.0) and (ALearned.SourceClipCount <= 1) then
      LWithinSpread := ALearned.TempoSpreadRatio;
    LNeedVariety := LUseFeelCorpus and (LWithinSpread >= 0.12) and
      (ALearned.FeelDwellBars < 12.0) and
      (LSecCount >= 2) and (LStrongFeelCount >= 2);

    for LSecTry := 0 to 3 do
    begin
      LRelax := (LSecTry >= 3);
      if LSecTry = 0 then
      begin
        LUseTrans := LUseFeelCorpus;
        LForbidAllSelf := False;
      end
      else if LSecTry = 1 then
      begin
        if LHasFallback then
        begin
          { Natural solve collapsed to 1 single feel despite corpus tempo spread >= 5.5%
            and >= 2 strong feels: retry with self-transitions disallowed while keeping
            corpus transition grammar. }
          LUseTrans := LUseFeelCorpus;
          LForbidAllSelf := True;
        end
        else
        begin
          LUseTrans := False;
          LForbidAllSelf := False;
        end;
      end
      else if LSecTry = 2 then
      begin
        LUseTrans := False;
        LForbidAllSelf := LNeedVariety;
      end
      else
      begin
        LUseTrans := False;
        LForbidAllSelf := False;
      end;

      LSecGraph := TGraph.Create;
      try
        LSecGraph.Seed :=
          {$IFDEF PAS2JS}
          Cardinal((Int64(Result.Seed xor $4645454C) + Int64(LSecTry) * 4099) mod Int64(4294967296));
          {$ELSE}
          Cardinal((QWord(Result.Seed xor $4645454C) + QWord(Cardinal(LSecTry)) * 4099) and $FFFFFFFF);
          {$ENDIF}
        LSecGraph.Reshape(LSecCount, 1, 1);
        LSecGraph.SetWrapAxes(False, False, False);
        LSecGraph.SetAxisNames('section', 'lane', 'depth');
        LSecGraph.CurrentPass := 'section_feel';
        LSecGraph.PassMode := gpmOverlay;

        for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
        begin
          if F = pfkRitard then Continue;
          if not HasTex(LNonRitardFeels, CFeelTokens[F]) then Continue;
          if LRelax then
          begin
            LNeighbors := Copy(LNonRitardFeels);
            LSecGraph.AddValue(CFeelTokens[F], LFeelW[F])
              .NewRule([gdWest, gdEast], LNeighbors);
          end
          else
          begin
            LNeighbors := nil;
            for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
            begin
              if Other = pfkRitard then Continue;
              if not HasTex(LNonRitardFeels, CFeelTokens[Other]) then Continue;
              if IsWhiplashFeelPair(F, Other) then Continue;
              if (Other = F) and
                 (LForbidAllSelf or (LUseFeelCorpus and (F <> LDomFeel) and (ALearned.FeelTrans[Ord(F), Ord(F)] < 0.25))) then
                Continue;
              if LUseTrans and (F <> LDomFeel) and (Other <> LDomFeel) then
              begin
                LP := Max(ALearned.FeelTrans[Ord(F), Ord(Other)],
                          0.5 * ALearned.FeelTrans[Ord(Other), Ord(F)]);
                if LP < 0.04 then Continue;
              end;
              AddTex(LNeighbors, CFeelTokens[Other]);
            end;
            if Length(LNeighbors) = 0 then
            begin
              for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
              begin
                if (Other = pfkRitard) or (not HasTex(LNonRitardFeels, CFeelTokens[Other])) then Continue;
                if not IsWhiplashFeelPair(F, Other) then
                  AddTex(LNeighbors, CFeelTokens[Other]);
              end;
            end;
            if Length(LNeighbors) = 0 then LNeighbors := Copy(LNonRitardFeels);

            LEastNeighbors := nil;
            for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
            begin
              if Other = pfkRitard then Continue;
              if not HasTex(LNonRitardFeels, CFeelTokens[Other]) then Continue;
              if IsWhiplashFeelPair(Other, F) then Continue;
              if (Other = F) and
                 (LForbidAllSelf or (LUseFeelCorpus and (F <> LDomFeel) and (ALearned.FeelTrans[Ord(F), Ord(F)] < 0.25))) then
                Continue;
              if LUseTrans and (Other <> LDomFeel) and (F <> LDomFeel) then
              begin
                LP := Max(ALearned.FeelTrans[Ord(Other), Ord(F)],
                          0.5 * ALearned.FeelTrans[Ord(F), Ord(Other)]);
                if LP < 0.04 then Continue;
              end;
              AddTex(LEastNeighbors, CFeelTokens[Other]);
            end;
            if Length(LEastNeighbors) = 0 then
            begin
              for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
              begin
                if (Other = pfkRitard) or (not HasTex(LNonRitardFeels, CFeelTokens[Other])) then Continue;
                if not IsWhiplashFeelPair(Other, F) then
                  AddTex(LEastNeighbors, CFeelTokens[Other]);
              end;
            end;
            if Length(LEastNeighbors) = 0 then LEastNeighbors := Copy(LNonRitardFeels);
            LSecGraph.AddValue(CFeelTokens[F], LFeelW[F])
              .NewRule([gdWest], LNeighbors)
              .NewRule([gdEast], LEastNeighbors);
          end;
        end;

        for LSecIdx := 0 to LSecCount - 1 do
        begin
          X0 := LSecIdx * LSecLen;
          X1 := Min(LBars - 1, X0 + LSecLen - 1);
          LSecAllowed := nil;
          if not LRelax then
          begin
            for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
            begin
              if (F = pfkRitard) or (not HasTex(LNonRitardFeels, CFeelTokens[F])) then Continue;
              LCompat := False;
              if LUseFeelCorpus then
              begin
                LScore := 0.0;
                for LX := X0 to X1 do
                begin
                  LArcK := ParseArcToken(LPass0[LX]);
                  LTexK := ParseTextureToken(LPass1[LX]);
                  LScore := LScore + ALearned.ArcFeelCooccur[Ord(LArcK), Ord(F)] +
                    ALearned.TexFeelCooccur[Ord(LTexK), Ord(F)];
                end;
                LCompat := (LScore >= 0.03 * (X1 - X0 + 1));
              end
              else
              begin
                { Priors compatibility across the 4-bar section }
                LCompat := True;
                if F = pfkDoubleTime then
                begin
                  LCompat := False;
                  for LX := X0 to X1 do
                    if ParseArcToken(LPass0[LX]) in [pakPulse, pakLift, pakPeak] then LCompat := True;
                end
                else if F = pfkBreakdown then
                begin
                  LCompat := False;
                  for LX := X0 to X1 do
                    if ParseArcToken(LPass0[LX]) in [pakIntro, pakDrop, pakResolve] then LCompat := True;
                end;
              end;
              if LCompat then
                AddTex(LSecAllowed, CFeelTokens[F]);
            end;
          end;
          if Length(LSecAllowed) = 0 then
            LSecAllowed := Copy(LNonRitardFeels);
          LSecGraph.SetAllowedValues(LSecIdx, 0, 0, LSecAllowed);
        end;

        if LSecGraph.TrySolve(LOpts, LSecRep) then
        begin
          SetLength(LSecFeels, LSecCount);
          LDistinctFeels := 0;
          for LSecIdx := 0 to LSecCount - 1 do
          begin
            LSecFeels[LSecIdx] := LSecGraph.PassGraph[0].Entry[LSecIdx, 0, 0].Value;
            LSeenF := False;
            for K := 0 to LSecIdx - 1 do
              if LSecFeels[K] = LSecFeels[LSecIdx] then
              begin
                LSeenF := True;
                Break;
              end;
            if not LSeenF then Inc(LDistinctFeels);
          end;
          if (not LNeedVariety) or (LDistinctFeels >= 2) or LRelax then
          begin
            LSecSolved := True;
            Break;
          end
          else if not LHasFallback then
          begin
            LFallbackFeels := Copy(LSecFeels);
            LHasFallback := True;
          end;
        end;
      finally
        LSecGraph.Free;
      end;
    end;

    if (not LSecSolved) and LHasFallback then
    begin
      LSecFeels := LFallbackFeels;
      LSecSolved := True;
    end;

    if LSecSolved then
    begin
      for LSecIdx := 0 to LSecCount - 1 do
      begin
        X0 := LSecIdx * LSecLen;
        X1 := Min(LBars - 1, X0 + LSecLen - 1);
        for LX := X0 to X1 do
          LPass2[LX] := LSecFeels[LSecIdx];
      end;
    end
    else
    begin
      { Fallback if section graph failed: sanitize any mid-song ritard }
      for LX := 0 to LBars - 1 do
        if (LX < LBars - 1) and (LPass2[LX] = 'feel_ritard') then
          LPass2[LX] := LNonRitardFeels[0];
    end;

    { Optional natural cadential ritardando ONLY on the final bar }
    if (LBars >= 8) and (LPinFeel[LBars - 1] = '') and LAllowFinalRitard and
       ((ParseArcToken(LPass0[LBars - 1]) = pakResolve) or
        (LUseFeelCorpus and (ALearned.FeelWeights[SL_FEEL_RITARD] >= 0.06))) then
      LPass2[LBars - 1] := 'feel_ritard';

    { Re-apply explicit operator per-bar feel pins unconditionally }
    for LX := 0 to LBars - 1 do
      if LPinFeel[LX] <> '' then
        LPass2[LX] := LPinFeel[LX];
  end;

  { A relaxed solve or a later change to the arc or texture can leave
    unpinned voicings outside their original domains. Keep every valid
    choice. Each uninterrupted run with one context and one displaced
    voicing gets a single WFC decision so the riff stays together. }
  function ResolveVoicingRuns: Boolean;
  var
    G: TGraph;
    Runs: array of Integer;
    LX, N: Integer;
    V: TProductionVoicingRole;
    Allowed: TGraphValues;
    Report: TGraphSolveReport;
  begin
    Result := True;
    SetLength(Runs, LBars);
    N := 0;
    for LX := 0 to LBars - 1 do
    begin
      Runs[LX] := -1;
      if (LPinVoic[LX] <> '') or ProductionVoicingFits(ParseVoicingToken(LPass6[LX]),
         ParseArcToken(LPass0[LX]), ParseTextureToken(LPass1[LX])) then Continue;
      if (LX = 0) or (Runs[LX-1] < 0) or (LPass0[LX] <> LPass0[LX-1]) or
         (LPass1[LX] <> LPass1[LX-1]) or (LPass6[LX] <> LPass6[LX-1]) then Inc(N);
      Runs[LX] := N - 1;
    end;
    if N = 0 then Exit;
    G := TGraph.Create;
    try
      G.Seed := ASeed xor $564F4943;
      G.Reshape(N, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.CurrentPass := 'voicing_role';
      G.PassMode := gpmOverlay;
      for V := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
        G.AddValue(CVoicingTokens[V], LVoicW[V]).NewRule([gdEast, gdWest], LAllVoic);
      for LX := 0 to LBars - 1 do
      begin
        if (Runs[LX] < 0) or ((LX > 0) and (Runs[LX] = Runs[LX-1])) then Continue;
        Allowed := nil;
        for V := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
          if ProductionVoicingFits(V, ParseArcToken(LPass0[LX]), ParseTextureToken(LPass1[LX])) then
            AddTex(Allowed, CVoicingTokens[V]);
        if Length(Allowed) = 0 then Exit(False);
        G.SetAllowedValues(Runs[LX], 0, 0, Allowed);
      end;
      if not G.TrySolve(LOpts, Report) then Exit(False);
      SetLength(LBeforeVoicingSolve, LBars);
      for LX := 0 to LBars - 1 do
        if Runs[LX] >= 0 then
        begin
          LBeforeVoicingSolve[LX] := LPass6[LX];
          LPass6[LX] := G.PassGraph[0].Entry[Runs[LX], 0, 0].Value;
        end;
    finally
      G.Free;
    end;
  end;

  procedure SmoothUnpinnedArcAndTextureIslands;
  var
    LPassIdx, LX, LPeakCount, LLeftRun, LRightRun, LK, LDropRun: Integer;
    LP0, LP1, LJ, LCnt, LBestCnt: Integer;
    LBestTok: String;
    LLeftOk, LRightOk, LChanged, LHasSpecialOrPin: Boolean;
    function FxCompatibleWithArc(const AFx, AArc: String): Boolean;
    begin
      Result := True;
      if (AFx = 'fx_gated_hall') and
         ((AArc = 'arc_intro') or (AArc = 'arc_drop') or (AArc = 'arc_resolve')) then
        Exit(False);
      if (AFx = 'fx_cavern_wash') and (AArc = 'arc_peak') then
        Exit(False);
      if (AFx = 'fx_dry_intimate') and (AArc = 'arc_peak') then
        Exit(False);
      if (AFx = 'fx_dub_echo') and (AArc = 'arc_intro') then
        Exit(False);
      if (AFx = 'fx_wide_chorus') and (AArc = 'arc_drop') then
        Exit(False);
    end;
    function TexCompatibleWithArc(const ATex, AArc: String): Boolean;
    var
      LArcK: TProductionArcKind;
      LTexK, LOtherT: TProductionTextureKind;
      LRowHasAny: Boolean;
    begin
      Result := True;
      if AArc = 'arc_drop' then
      begin
        if (ATex = 'tex_arp16_up') or (ATex = 'tex_arp16_updown') or
           (ATex = 'tex_eighth_drive') or (ATex = 'tex_octave_pump') or
           (ATex = 'tex_gated_pulse') then
          Exit(False);
      end;
      if LUseCorpus then
      begin
        LArcK := ParseArcToken(AArc);
        LTexK := ParseTextureToken(ATex);
        if ALearned.ArcTexCooccur[Ord(LArcK), Ord(LTexK)] >= 0.03 then
          Exit(True);
        LRowHasAny := False;
        for LOtherT := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if HasTex(LAllowedTex, CTextureTokens[LOtherT]) and
             (ALearned.ArcTexCooccur[Ord(LArcK), Ord(LOtherT)] >= 0.03) then
          begin
            LRowHasAny := True;
            Break;
          end;
        if LRowHasAny then
          Exit(False);
      end
      else if (ATex = 'tex_open_wash') and
              ((AArc = 'arc_pulse') or (AArc = 'arc_lift') or (AArc = 'arc_peak')) then
        Exit(False);
    end;
    function PickCompatibleTexForArc(const AIdx: Integer; const AArc: String): String;
    var
      LT: TProductionTextureKind;
      LBestW: Integer;
    begin
      if (AIdx > 0) and TexCompatibleWithArc(LPass1[AIdx - 1], AArc) then
        Exit(LPass1[AIdx - 1]);
      if (AIdx + 1 < LBars) and TexCompatibleWithArc(LPass1[AIdx + 1], AArc) then
        Exit(LPass1[AIdx + 1]);
      Result := LPass1[AIdx];
      LBestW := -1;
      for LT := Low(TProductionTextureKind) to High(TProductionTextureKind) do
        if HasTex(LAllowedTex, CTextureTokens[LT]) and
           TexCompatibleWithArc(CTextureTokens[LT], AArc) and
           (LTexW[LT] > LBestW) then
        begin
          LBestW := LTexW[LT];
          Result := CTextureTokens[LT];
        end;
    end;
    function TexRunLength(const AIdx: Integer): Integer;
    var
      LJ: Integer;
    begin
      Result := 1;
      LJ := AIdx - 1;
      while (LJ >= 0) and (LPass1[LJ] = LPass1[AIdx]) do
      begin
        Inc(Result);
        Dec(LJ);
      end;
      LJ := AIdx + 1;
      while (LJ < LBars) and (LPass1[LJ] = LPass1[AIdx]) do
      begin
        Inc(Result);
        Inc(LJ);
      end;
    end;
  begin
    if (not LSolved) or (LBars < 3) then Exit;

    { Step 1: Smooth isolated 1-bar unpinned non-milestone arc islands
      (preserve intro, drop, resolve, pinned bars, and at least one peak).
      Never collapse an active bar between two drops into a 3-bar drop run
      when drops do not dominate the corpus. }
    LPeakCount := 0;
    for LX := 0 to LBars - 1 do
      if LPass0[LX] = 'arc_peak' then Inc(LPeakCount);
    for LX := 1 to LBars - 2 do
    begin
      if LPinArc[LX] <> '' then Continue;
      if (LPass0[LX] = 'arc_drop') or (LPass0[LX] = 'arc_intro') or
         (LPass0[LX] = 'arc_resolve') then
        Continue;
      if (LPass0[LX - 1] = LPass0[LX + 1]) and (LPass0[LX] <> LPass0[LX - 1]) then
      begin
        if (LPass0[LX - 1] = 'arc_drop') and
           ((not LUseCorpus) or (ALearned.ArcWeights[SL_ARC_DROP] < 0.45)) then
          Continue;
        if (LPass0[LX] = 'arc_peak') and (LPeakCount <= 1) then Continue;
        if LPass0[LX] = 'arc_peak' then Dec(LPeakCount);
        if LPass0[LX - 1] = 'arc_peak' then Inc(LPeakCount);
        LPass0[LX] := LPass0[LX - 1];
      end;
    end;

    { Step 1b: Cap consecutive unpinned arc_drop runs proportionally to song length
      (2 bars on short clips, 3 bars on medium clips, up to 4 bars for a true verse
      breakdown on >= 24-bar songs) whenever drops do not dominate the corpus. }
    if (not LUseCorpus) or (ALearned.ArcWeights[SL_ARC_DROP] < 0.45) then
    begin
      LDropRun := 0;
      for LX := 0 to LBars - 1 do
      begin
        if LPass0[LX] = 'arc_drop' then
        begin
          Inc(LDropRun);
          if (LDropRun > IfThen(LBars >= 24, 4, IfThen(LBars >= 12, 3, 2))) and (LPinArc[LX] = '') then
          begin
            LPass0[LX] := CArcTokens[LDomArc];
            if (LPinTex[LX] = '') and (not TexCompatibleWithArc(LPass1[LX], LPass0[LX])) then
              LPass1[LX] := PickCompatibleTexForArc(LX, LPass0[LX]);
            LDropRun := 0;
          end;
        end
        else
          LDropRun := 0;
      end;
    end;

    { Step 2: Eliminate isolated 1-bar unpinned texture flips (both A-B-A sandwiches,
      A-B-C heterogeneous singletons, and edge singletons) without blocking on
      Pass 0 arc equality while preserving cross-pass arc_drop safety and pins. }
    for LPassIdx := 0 to 2 do
    begin
      LChanged := False;
      for LX := 1 to LBars - 2 do
      begin
        if LPinTex[LX] <> '' then Continue;
        if (LPass1[LX - 1] = LPass1[LX + 1]) and (LPass1[LX] <> LPass1[LX - 1]) then
        begin
          if TexCompatibleWithArc(LPass1[LX - 1], LPass0[LX]) then
          begin
            LPass1[LX] := LPass1[LX - 1];
            LChanged := True;
          end;
        end
        else if (LPass1[LX] <> LPass1[LX - 1]) and (LPass1[LX] <> LPass1[LX + 1]) then
        begin
          LLeftOk := TexCompatibleWithArc(LPass1[LX - 1], LPass0[LX]);
          LRightOk := TexCompatibleWithArc(LPass1[LX + 1], LPass0[LX]);
          if LLeftOk and LRightOk then
          begin
            LLeftRun := TexRunLength(LX - 1);
            LRightRun := TexRunLength(LX + 1);
            if LRightRun > LLeftRun then
              LPass1[LX] := LPass1[LX + 1]
            else if LLeftRun > LRightRun then
              LPass1[LX] := LPass1[LX - 1]
            else if (LPass0[LX] = LPass0[LX + 1]) and (LPass0[LX] <> LPass0[LX - 1]) then
              LPass1[LX] := LPass1[LX + 1]
            else
              LPass1[LX] := LPass1[LX - 1];
            LChanged := True;
          end
          else if LLeftOk then
          begin
            LPass1[LX] := LPass1[LX - 1];
            LChanged := True;
          end
          else if LRightOk then
          begin
            LPass1[LX] := LPass1[LX + 1];
            LChanged := True;
          end;
        end;
      end;
      if (LPinTex[0] = '') and (LPass1[0] <> LPass1[1]) and
         TexCompatibleWithArc(LPass1[1], LPass0[0]) then
      begin
        LPass1[0] := LPass1[1];
        LChanged := True;
      end;
      LK := LBars - 1;
      if (LPinTex[LK] = '') and (LPass1[LK] <> LPass1[LK - 1]) and
         TexCompatibleWithArc(LPass1[LK - 1], LPass0[LK]) then
      begin
        LPass1[LK] := LPass1[LK - 1];
        LChanged := True;
      end;
      if not LChanged then Break;
    end;

    { Step 3: Smooth isolated 1-bar unpinned A-B-A fx_space and
      voicing_role flips plus 4-bar phrase inertia on longer tracks (>= 8 bars)
      while strictly preserving explicit operator pins, cross-pass rules, and
      drum fill patterns. }
    if Length(LPass3) = LBars then
    begin
      for LX := 1 to LBars - 2 do
      begin
        if LPinFx[LX] <> '' then Continue;
        if (LPass3[LX - 1] = LPass3[LX + 1]) and (LPass3[LX] <> LPass3[LX - 1]) and
           FxCompatibleWithArc(LPass3[LX - 1], LPass0[LX]) then
          LPass3[LX] := LPass3[LX - 1];
      end;
      if LBars >= 8 then
      begin
        LP0 := 0;
        while LP0 < LBars do
        begin
          LP1 := Min(LBars - 1, LP0 + 3);
          LHasSpecialOrPin := False;
          for LX := LP0 to LP1 do
            if (LPinFx[LX] <> '') or (LPass0[LX] = 'arc_drop') or
               (LPass0[LX] = 'arc_intro') or (LPass0[LX] = 'arc_resolve') then
            begin
              LHasSpecialOrPin := True;
              Break;
            end;
          if not LHasSpecialOrPin then
          begin
            LBestTok := '';
            LBestCnt := -1;
            for LX := LP0 to LP1 do
            begin
              LCnt := 0;
              for LJ := LP0 to LP1 do
                if LPass3[LJ] = LPass3[LX] then Inc(LCnt);
              if (LP0 > 0) and (LPass3[LX] = LPass3[LP0 - 1]) then Inc(LCnt);
              if LCnt > LBestCnt then
              begin
                LBestCnt := LCnt;
                LBestTok := LPass3[LX];
              end;
            end;
            if LBestTok <> '' then
              for LX := LP0 to LP1 do
                if FxCompatibleWithArc(LBestTok, LPass0[LX]) then
                  LPass3[LX] := LBestTok;
          end;
          Inc(LP0, 4);
        end;
      end;
    end;
    if Length(LPass5) = LBars then
    begin
      { Guarantee Pass 4 (drum_phrase) <-> Pass 5 (groove_pattern) fill alignment
        for every unpinned bar even if a tight pinned solve fell back to relaxed rules. }
      for LX := 0 to LBars - 1 do
      begin
        if LPinGroove[LX] <> '' then Continue;
        if (Length(LPass4) = LBars) and
           ((LPass4[LX] = 'drum_fill_light') or (LPass4[LX] = 'drum_fill_big')) then
        begin
          if (LFillPatCount > 0) and not (ParseGroovePatternToken(LPass5[LX]) in [pgkFill0..pgkFill7]) then
          begin
            if (LPass4[LX] = 'drum_fill_big') and (LFillPatCount >= 2) then
              LPass5[LX] := 'gp_fill_1'
            else
              LPass5[LX] := 'gp_fill_0';
          end;
        end
        else if (ParseGroovePatternToken(LPass5[LX]) in [pgkFill0..pgkFill7]) then
        begin
          if LCorePatCount > 0 then
            LPass5[LX] := 'gp_core_0'
          else
            LPass5[LX] := 'gp_auto';
        end;
      end;
      { A learned B between two A bars can be a bass or chord answer.
        Preserve the actual groove collapse, including sparse choices. }
      if not LUsePatterns then
        for LX := 1 to LBars - 2 do
        begin
          if LPinGroove[LX] <> '' then Continue;
          if (Length(LPass4) = LBars) and
             ((LPass4[LX] = 'drum_fill_light') or (LPass4[LX] = 'drum_fill_big')) then
            Continue;
          if (LPass5[LX - 1] = LPass5[LX + 1]) and (LPass5[LX] <> LPass5[LX - 1]) and
             not (ParseGroovePatternToken(LPass5[LX - 1]) in [pgkFill0..pgkFill7]) then
            LPass5[LX] := LPass5[LX - 1];
        end;
    end;
    if Length(LPass6) = LBars then
    begin
      for LX := 1 to LBars - 2 do
      begin
        if LPinVoic[LX] <> '' then Continue;
        if (LPass6[LX - 1] = LPass6[LX + 1]) and (LPass6[LX] <> LPass6[LX - 1]) then
          LPass6[LX] := LPass6[LX - 1];
      end;
      { Lock isolated single-bar unpinned voicing flips into coherent >= 2-bar
        riffs whenever a bar stays inside the same macro_arc & texture section. }
      for LX := 1 to LBars - 1 do
      begin
        if LPinVoic[LX] <> '' then Continue;
        if (LPass0[LX] = LPass0[LX - 1]) and (LPass1[LX] = LPass1[LX - 1]) and
           (LPass6[LX] <> LPass6[LX - 1]) and
           ((LX = LBars - 1) or (LPass6[LX] <> LPass6[LX + 1])) then
          LPass6[LX] := LPass6[LX - 1];
      end;
      if (LBars >= 2) and (LPinVoic[0] = '') and
         (LPass0[0] = LPass0[1]) and (LPass1[0] = LPass1[1]) and
         (LPass6[0] <> LPass6[1]) then
        LPass6[0] := LPass6[1];
      { Phrase-level 4-bar voicing inertia on >= 8-bar songs: keeps guitar/keys
        riff voicings locked across 4-bar sections while honoring every pin &
        cross-pass arc/texture compatibility constraint. }
      if LBars >= 8 then
      begin
        LP0 := 0;
        while LP0 < LBars do
        begin
          LP1 := Min(LBars - 1, LP0 + 3);
          LHasSpecialOrPin := False;
          for LX := LP0 to LP1 do
            if LPinVoic[LX] <> '' then
            begin
              LHasSpecialOrPin := True;
              Break;
            end;
          if not LHasSpecialOrPin then
          begin
            LBestTok := '';
            LBestCnt := -1;
            for LX := LP0 to LP1 do
            begin
              LCnt := 0;
              for LJ := LP0 to LP1 do
                if LPass6[LJ] = LPass6[LX] then Inc(LCnt);
              if (LP0 > 0) and (LPass6[LX] = LPass6[LP0 - 1]) then Inc(LCnt);
              if LCnt > LBestCnt then
              begin
                LBestCnt := LCnt;
                LBestTok := LPass6[LX];
              end;
            end;
            if LBestTok <> '' then
              for LX := LP0 to LP1 do
                if ProductionVoicingFits(ParseVoicingToken(LBestTok),
                   ParseArcToken(LPass0[LX]), ParseTextureToken(LPass1[LX])) then
                  LPass6[LX] := LBestTok;
          end;
          Inc(LP0, 4);
        end;
      end;
    end;
  end;

  function ResolveGroovePatternIndex(const APat: TProductionGroovePatternKind): Integer;
  begin
    Result := -1;
    case APat of
      pgkCore0..pgkCore7:
        if (Ord(APat) - Ord(pgkCore0)) < LCorePatCount then
          Result := LCorePatMap[Ord(APat) - Ord(pgkCore0)];
      pgkFill0..pgkFill7:
        if (Ord(APat) - Ord(pgkFill0)) < LFillPatCount then
          Result := LFillPatMap[Ord(APat) - Ord(pgkFill0)];
    else
      Result := -1;
    end;
  end;

  function GroovePairToken(const APrev, ACur: TProductionGroovePatternKind): String;
  begin
    Result := 'gp_tr:' + IntToStr(Ord(APrev)) + '__' + IntToStr(Ord(ACur));
  end;

  function GroovePinToken(const ABar: Integer; const ACur: TProductionGroovePatternKind): String;
  begin
    Result := 'gp_pin:' + IntToStr(ABar) + '__' + IntToStr(Ord(ACur));
  end;

  function DecodeGrooveTransitionToken(const AToken: String): String;
  var
    LPos, LOrd: Integer;
  begin
    if (Pos('gp_tr:', AToken) = 1) or (Pos('gp_pin:', AToken) = 1) then
    begin
      LPos := Pos('__', AToken);
      if LPos > 6 then
      begin
        LOrd := StrToIntDef(Copy(AToken, LPos + 2, Length(AToken)), -1);
        if (LOrd >= Ord(Low(TProductionGroovePatternKind))) and
           (LOrd <= Ord(High(TProductionGroovePatternKind))) then
          Exit(CGroovePatternTokens[TProductionGroovePatternKind(LOrd)]);
      end;
    end;
    Result := AToken;
  end;

  function LearnedGrooveNeighbors(const AGP: TProductionGroovePatternKind;
    const AOutgoing, ANonFillOnly: Boolean): TGraphValues;
  var
    LThisIdx, LOtherIdx, R, C: Integer;
    Other: TProductionGroovePatternKind;
    LThisMass, LOtherMass, LFillMass: Double;
    LIsFillTarget: Boolean;
  begin
    Result := nil;
    if (not LUseCorpus) or (not ALearned.HasGrooveTrans) then
    begin
      if ANonFillOnly then Exit(Copy(LNonFillGrooves))
      else Exit(Copy(LAllowedGrooves));
    end;
    LThisIdx := ResolveGroovePatternIndex(AGP);
    if (LThisIdx < 0) or (LThisIdx >= MaximumLearnedDrumPatterns) then
    begin
      if ANonFillOnly then Exit(Copy(LNonFillGrooves))
      else Exit(Copy(LAllowedGrooves));
    end;
    LThisMass := 0.0;
    LFillMass := 0.0;
    for Other := pgkCore0 to pgkFill7 do
    begin
      if not HasTex(LAllowedGrooves, CGroovePatternTokens[Other]) then Continue;
      LOtherIdx := ResolveGroovePatternIndex(Other);
      if (LOtherIdx < 0) or (LOtherIdx >= MaximumLearnedDrumPatterns) then Continue;
      if AOutgoing then
      begin
        LThisMass := LThisMass + ALearned.GrooveTrans[LThisIdx, LOtherIdx];
        if Other in [pgkFill0..pgkFill7] then
          LFillMass := LFillMass + ALearned.GrooveTrans[LThisIdx, LOtherIdx];
      end
      else
      begin
        LThisMass := LThisMass + ALearned.GrooveTrans[LOtherIdx, LThisIdx];
        if Other in [pgkFill0..pgkFill7] then
          LFillMass := LFillMass + ALearned.GrooveTrans[LOtherIdx, LThisIdx];
      end;
    end;
    for Other := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
    begin
      if not HasTex(LAllowedGrooves, CGroovePatternTokens[Other]) then Continue;
      LIsFillTarget := Other in [pgkFill0..pgkFill7];
      if ANonFillOnly and LIsFillTarget then Continue;
      if (Other = pgkSparse) or (Other = pgkAuto) then
      begin
        AddTex(Result, CGroovePatternTokens[Other]);
        Continue;
      end;
      LOtherIdx := ResolveGroovePatternIndex(Other);
      if (LOtherIdx < 0) or (LOtherIdx >= MaximumLearnedDrumPatterns) then Continue;
      if LThisMass <= 1e-6 then
      begin
        { Unobserved side: connect cleanly without overriding observed support on Other }
        LOtherMass := 0.0;
        for R := 0 to MaximumLearnedDrumPatterns - 1 do
          if AOutgoing then
            LOtherMass := LOtherMass + ALearned.GrooveTrans[R, LOtherIdx]
          else
            LOtherMass := LOtherMass + ALearned.GrooveTrans[LOtherIdx, R];
        if (LOtherMass <= 1e-6) or (Other = AGP) then
          AddTex(Result, CGroovePatternTokens[Other]);
      end
      else if AOutgoing then
      begin
        if (ALearned.GrooveTrans[LThisIdx, LOtherIdx] > 1e-6) or
           (LIsFillTarget and (LFillMass <= 1e-6) and (AGP in [pgkCore0..pgkCore7])) then
          AddTex(Result, CGroovePatternTokens[Other]);
      end
      else
      begin
        if (ALearned.GrooveTrans[LOtherIdx, LThisIdx] > 1e-6) or
           (LIsFillTarget and (LFillMass <= 1e-6) and (AGP in [pgkCore0..pgkCore7])) then
          AddTex(Result, CGroovePatternTokens[Other]);
      end;
    end;
    if Length(Result) = 0 then
    begin
      if LThisMass <= 1e-6 then
      begin
        if ANonFillOnly then Result := Copy(LNonFillGrooves)
        else Result := Copy(LAllowedGrooves);
      end
      else
        AddTex(Result, CGroovePatternTokens[AGP]);
    end;
    C := Length(Result);
    if C = 0 then
      Result := Copy(LAllowedGrooves);
  end;

  function BuildGraph(const ARunSeed: TGraphSeed; const AForceMilestones, AForceCorpusForm, ARelaxRules, ARelaxGroove: Boolean): TGraph;
  var
    G: TGraph;
    Idx, K: Integer;
    A: TProductionArcKind;
    T: TProductionTextureKind;
    F: TProductionTempoFeelKind;
    FX: TProductionFxSpaceKind;
    DR: TProductionDrumPhraseRole;
    GP: TProductionGroovePatternKind;
    VR: TProductionVoicingRole;
    LBaseArcs, LBarArcs, LCoreDrumReqs, LBarDrums, LNonDomTex, LBlockTexPool: TGraphValues;
    LCellW: TGraphValueWeights;
    LIntroMaxBar, LResolveMinBar, LUnpinnedTurn4, LUnpinnedTurn8: Integer;
    LDropLen, LPeakLen, LSeedShift, LSecSlot, LTargetTexIdx: Integer;
    LPinnedBigFills, LPinnedLightFills: Integer;
    LAllowResolveAnywhere, LIsTurnaround4, LIsTurnaround8, LAdjPinnedFill, LHasFillPinConflict: Boolean;
    LForcedPair, LUseWeightedPairs, LHasObservedKitCore: Boolean;
    LPrevGP, LCurGP, LNextGP: TProductionGroovePatternKind;
    LPIdx, LCIdx, LPairW, LPinBar: Integer;
    LOutMass, LInMass, LFillOutMass: array[TProductionGroovePatternKind] of Double;
    LPairGrooves, LAllPlusPairs, LEastAllow, LWestAllow, LPinSet, LPinOverrideToks, LPinOverrideAll, LNeighborAllow: TGraphValues;

    function IsUnknownKitPattern(const AGP: TProductionGroovePatternKind): Boolean;
    var
      LIdx: Integer;
    begin
      Result := False;
      if not LUsePatterns then Exit;
      LIdx := ResolveGroovePatternIndex(AGP);
      if (LIdx >= 0) and (LIdx <= High(ALearned.DrumPatterns)) then
        Result := ALearned.DrumPatterns[LIdx].KitUnknown;
    end;

    function CoreDrumReqsFor(const AGP: TProductionGroovePatternKind): TGraphValues;
    begin
      { Universal WFC cross-pass constraint: when the corpus contains observed-kit
        active grooves alongside drumless KitUnknown breakdown bars, keep those
        KitUnknown breakdown patterns strictly scoped to drum_sparse bars globally.
        Any explicit bar-level pin of a KitUnknown pattern onto an active drum phrase
        is isolated strictly to that coordinate via a bar-local pin token! }
      if LHasObservedKitCore and IsUnknownKitPattern(AGP) then
        Result := ['drum_sparse']
      else
        Result := LCoreDrumReqs;
    end;

    procedure AppendPinOverrides(var AList: TGraphValues);
    var
      K: Integer;
    begin
      for K := 0 to High(LPinOverrideAll) do
        AddTex(AList, LPinOverrideAll[K]);
    end;

    function PinnedFill(const X: Integer): Boolean;
    begin
      if (X < 0) or (X >= LBars) then Exit(False);
      if LPinDrum[X] <> '' then
        Result := (LPinDrum[X] = 'drum_fill_light') or (LPinDrum[X] = 'drum_fill_big')
      else
        Result := ParseGroovePatternToken(LPinGroove[X]) in [pgkFill0..pgkFill7];
    end;

  begin
    G := TGraph.Create;
    try
      G.Seed := ARunSeed;
      G.Reshape(LBars, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.SetAxisNames('bar', 'lane', 'depth');

      // =======================================================================
      // PASS 0: MACRO_ARC (Bar-by-bar musical arrangement & dynamic contour)
      // =======================================================================
      G.CurrentPass := 'macro_arc';
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for A := Low(TProductionArcKind) to High(TProductionArcKind) do
          G.AddValue(CArcTokens[A], LArcW[A]).NewRule([gdWest, gdEast], LAllArcs);
      end
      else if LUseCorpus then
      begin
        for A := Low(TProductionArcKind) to High(TProductionArcKind) do
          G.AddValue(CArcTokens[A], LArcW[A])
            .NewRule([gdWest], LearnedArcNeighbors(A, True))
            .NewRule([gdEast], LearnedArcNeighbors(A, False));
      end
      else
      begin
        G.AddValue('arc_intro', LArcW[pakIntro])
          .NewRule([gdWest], ['arc_intro', 'arc_pulse', 'arc_lift'])
          .NewRule([gdEast], ['arc_intro', 'arc_resolve']);
        G.AddValue('arc_pulse', LArcW[pakPulse])
          .NewRule([gdWest], ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve']);
        G.AddValue('arc_lift', LArcW[pakLift])
          .NewRule([gdWest], ['arc_lift', 'arc_peak', 'arc_pulse'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_drop']);
        G.AddValue('arc_peak', LArcW[pakPeak])
          .NewRule([gdWest], ['arc_peak', 'arc_drop', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_lift', 'arc_peak']);
        G.AddValue('arc_drop', LArcW[pakDrop])
          .NewRule([gdWest], ['arc_drop', 'arc_lift', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop']);
        G.AddValue('arc_resolve', LArcW[pakResolve])
          .NewRule([gdWest], ['arc_resolve', 'arc_intro', 'arc_pulse'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop', 'arc_resolve']);
      end;

      { Structural bar-domain hygiene on unpinned bars (even in corpus mode):
        restrict arc_intro to opening bars and arc_resolve to closing bars
        unless the corpus itself is overwhelmingly resolving. }
      if LUseCorpus and (not ARelaxRules) then
        LBaseArcs := LCorpusArcs
      else
        LBaseArcs := LAllArcs;
      LIntroMaxBar := Min(1, LBars div 6);
      LResolveMinBar := LBars - Max(2, LBars div 5);
      LAllowResolveAnywhere := LUseCorpus and (ALearned.ArcWeights[SL_ARC_RESOLVE] >= 0.45);
      for Idx := 0 to LBars - 1 do
      begin
        LBarArcs := nil;
        for K := 0 to High(LBaseArcs) do
        begin
          if (LBaseArcs[K] = 'arc_intro') and (Idx > LIntroMaxBar) then Continue;
          if (LBaseArcs[K] = 'arc_resolve') and (Idx < LResolveMinBar) and (not LAllowResolveAnywhere) then Continue;
          AddTex(LBarArcs, LBaseArcs[K]);
        end;
        if Length(LBarArcs) = 0 then
          AddTex(LBarArcs, CArcTokens[LDomArc]);
        G.SetAllowedValues(Idx, 0, 0, LBarArcs);
      end;

      if AForceMilestones and (LBars >= 6) then
      begin
        LDropBar := LBars div 2;
        LPeakBar := Max(LDropBar + 2, (LBars * 3) div 4);
        for Idx := 0 to LBars - 1 do
        begin
          if Idx <= Min(1, (LBars - 1) div 6) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_intro', 'arc_pulse'])
          else if Idx >= LBars - Max(1, Min(2, LBars div 8)) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_resolve'])
          else if (LBars >= 10) and ((Idx = LDropBar) or (Idx = LDropBar + 1)) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_drop'])
          else if (LBars >= 10) and (Idx = LDropBar + 2) and (Idx < LBars - 1) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_lift'])
          else if (LBars >= 12) and (Idx >= LPeakBar) and (Idx < LBars - Max(1, Min(2, LBars div 8))) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_lift', 'arc_peak'])
          else
            G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_lift', 'arc_peak']);
        end;
      end
      else if AForceCorpusForm and (LBars >= 16) and (Length(LSectionBlocks) >= 4) then
      begin
        { Top-down Layer 1 (Macro Section / Form) -> Layer 2 (Bar Arc) guidance:
          align each 4-bar section block with its collapsed form role using only
          arcs present in LCorpusArcs; Attempt >= 3 relaxes cleanly if needed. }
        for Idx := 0 to LBars - 1 do
        begin
          if LPinArc[Idx] <> '' then Continue;
          if (Idx div 4) > High(LSectionBlocks) then Continue;
          case LSectionBlocks[Idx div 4] of
            pskIntro:
              if HasTex(LCorpusArcs, 'arc_intro') then
                G.SetAllowedValues(Idx, 0, 0, ['arc_intro', 'arc_pulse']);
            pskThemeA, pskThemeAVar:
              if HasTex(LCorpusArcs, 'arc_pulse') then
                G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_lift']);
            pskContrastB:
              if HasTex(LCorpusArcs, 'arc_peak') and HasTex(LCorpusArcs, 'arc_lift') then
                G.SetAllowedValues(Idx, 0, 0, ['arc_lift', 'arc_peak', 'arc_pulse'])
              else if HasTex(LCorpusArcs, 'arc_peak') then
                G.SetAllowedValues(Idx, 0, 0, ['arc_peak', 'arc_pulse']);
            pskBreak:
              if HasTex(LCorpusArcs, 'arc_drop') then
                G.SetAllowedValues(Idx, 0, 0, ['arc_drop', 'arc_pulse']);
            pskOutro:
              if (Idx >= LBars - 2) then
              begin
                if HasTex(LCorpusArcs, 'arc_resolve') then
                  G.SetAllowedValues(Idx, 0, 0, ['arc_resolve', 'arc_pulse'])
                else if HasTex(LCorpusArcs, 'arc_drop') and HasTex(LCorpusArcs, 'arc_pulse') then
                  G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_drop'])
                else if HasTex(LCorpusArcs, 'arc_pulse') then
                  G.SetAllowedValues(Idx, 0, 0, ['arc_pulse']);
              end;
          end;
        end;
      end;

      // Apply operator Pass 0 bar pins directly as hard WFC domain constraints
      for Idx := 0 to LBars - 1 do
        if LPinArc[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinArc[Idx]]);

      // =======================================================================
      // PASS 1: TEXTURE (Data-First Corpus Grammar or Physical Acoustic Priors)
      // =======================================================================
      G.SwitchToPass('texture');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          G.AddValue(CTextureTokens[T], LTexW[T])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .NewRule([gdEast, gdWest], LAllTex);
      end
      else if LUseCorpus then
      begin
        { Data-First Corpus WFC: cross-pass (macro_arc -> texture) co-occurrence
          and neighbor transitions come directly from the mined / blended corpus! }
        for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          G.AddValue(CTextureTokens[T], LTexW[T])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LearnedTexArcs(T))
            .NewRule([gdWest], LearnedTexNeighbors(T, True))
            .NewRule([gdEast], LearnedTexNeighbors(T, False));
      end
      else
      begin
        G.AddValue('tex_open_wash', LTexW[ptkOpenWash])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_warm_pocket', LTexW[ptkWarmPocket])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_eighth_drive', LTexW[ptkEighthDrive])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_octave_pump', LTexW[ptkOctavePump])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_chime_eighth', LTexW[ptkChimeEighth])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_up', LTexW[ptkArp16Up])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_updown', LTexW[ptkArp16UpDown])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_gated_pulse', LTexW[ptkGatedPulse])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_power_riff', LTexW[ptkPowerRiff])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_palm_chug', LTexW[ptkPalmChug])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_strum_groove', LTexW[ptkStrumGroove])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_halftime_heavy', LTexW[ptkHalfTimeHeavy])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_blues_pocket', LTexW[ptkBluesPocket])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_chamber_poly', LTexW[ptkChamberPoly])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arpeggio_flow', LTexW[ptkArpeggioFlow])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_triplet_groove', LTexW[ptkTripletGroove])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_syncopated_chop', LTexW[ptkSyncopatedChop])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_gallop_drive', LTexW[ptkGallopDrive])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_waltz_sway', LTexW[ptkWaltzSway])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinTex[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinTex[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedTex);
      end;

      { Universal learned multi-texture diversity on full chapters: when a learned
        corpus genuinely contains >= 2 significant textures (weight >= 0.05), use
        a native WFC cardinality quota + coherent 8-bar section weighting (on
        attempts 0..2 via AForceCorpusForm) so 64-bar chapters traverse real
        learned texture contrast instead of locking 64/64 bars onto 1 texture. }
      if LUseCorpus and AForceCorpusForm and (not ARelaxRules) and (LBars >= 24) and
         (Length(LAllowedTex) >= 2) then
      begin
        LNonDomTex := nil;
        LBlockTexPool := nil;
        AddTex(LBlockTexPool, CTextureTokens[LDomTex]);
        for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if (T <> LDomTex) and HasTex(LAllowedTex, CTextureTokens[T]) and
             (ALearned.TexWeights[Ord(T)] >= 0.05) then
          begin
            AddTex(LNonDomTex, CTextureTokens[T]);
            AddTex(LBlockTexPool, CTextureTokens[T]);
          end;
        if Length(LNonDomTex) >= 1 then
        begin
          G.RequireValueQuota(MakeGraphValueQuotaConstraint('learned_tex_variety',
            LNonDomTex, Max(4, LBars div 5), LBars));
          for Idx := 0 to LBars - 1 do
          begin
            if LPinTex[Idx] <> '' then Continue;
            LSecSlot := ((Idx div 8) + Integer((ARunSeed shr 3) mod Cardinal(Length(LBlockTexPool)))) mod Length(LBlockTexPool);
            if LSecSlot > 0 then
            begin
              LTargetTexIdx := Ord(ParseTextureToken(LBlockTexPool[LSecSlot]));
              SetLength(LCellW, 2);
              LCellW[0] := MakeGraphValueWeight(LBlockTexPool[LSecSlot],
                Max(18, LTexW[TProductionTextureKind(LTargetTexIdx)] * 4));
              LCellW[1] := MakeGraphValueWeight(CTextureTokens[LDomTex],
                Max(4, LTexW[LDomTex]));
              G.SetCellValueWeights(Idx, 0, 0, LCellW);
            end;
          end;
        end;
      end;

      // =======================================================================
      // PASS 2: TEMPO_FEEL (Coupled Bar-Level Tempo Curve & Metric Feel WFC)
      // =======================================================================
      G.SwitchToPass('tempo_feel');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          G.AddValue(CFeelTokens[F], LFeelW[F])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LAllTex)
            .NewRule([gdEast, gdWest], LAllFeels);
      end
      else if LUseFeelCorpus then
      begin
        for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          G.AddValue(CFeelTokens[F], LFeelW[F])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LearnedFeelArcs(F))
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LearnedFeelTexs(F))
            .NewRule([gdWest], LearnedFeelNeighbors(F, True))
            .NewRule([gdEast], LearnedFeelNeighbors(F, False));
      end
      else
      begin
        G.AddValue('feel_steady', LFeelW[pfkSteady])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_halftime', LFeelW[pfkHalfTime])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdWest], ['feel_halftime', 'feel_steady', 'feel_pullback', 'feel_push', 'feel_breakdown', 'feel_ritard'])
          .NewRule([gdEast], ['feel_halftime', 'feel_steady', 'feel_ritard', 'feel_breakdown', 'feel_pullback', 'feel_push']);
        G.AddValue('feel_doubletime', LFeelW[pfkDoubleTime])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdWest], ['feel_doubletime', 'feel_steady', 'feel_push', 'feel_ritard', 'feel_breakdown'])
          .NewRule([gdEast], ['feel_doubletime', 'feel_steady', 'feel_push', 'feel_halftime']);
        G.AddValue('feel_pullback', LFeelW[pfkPullback])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_intro', 'arc_pulse', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_push', LFeelW[pfkPush])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_ritard', LFeelW[pfkRitard])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_drop', 'arc_resolve'])
          .NewRule([gdWest], ['feel_halftime', 'feel_breakdown', 'feel_pullback', 'feel_steady'])
          .NewRule([gdEast], ['feel_steady', 'feel_push', 'feel_doubletime', 'feel_halftime']);
        G.AddValue('feel_breakdown', LFeelW[pfkBreakdown])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_intro', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinFeel[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinFeel[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedFeels);
      end;

      // =======================================================================
      // PASS 3: FX_SPACE (Coupled Bar-Level Spatial & FX Atmosphere WFC)
      // =======================================================================
      G.SwitchToPass('fx_space');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for FX := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
          G.AddValue(CFxSpaceTokens[FX], LFxW[FX])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LAllTex)
            .NewRule([gdEast, gdWest], LAllFx);
      end
      else if LUseFxCorpus then
      begin
        for FX := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
          G.AddValue(CFxSpaceTokens[FX], LFxW[FX])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LearnedFxArcs(FX))
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LearnedFxTexs(FX))
            .NewRule([gdWest], LearnedFxNeighbors(FX, True))
            .NewRule([gdEast], LearnedFxNeighbors(FX, False));
      end
      else
      begin
        G.AddValue('fx_dry_intimate', LFxW[pfxDryIntimate])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_warm_room', LFxW[pfxWarmRoom])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_key_bloom', LFxW[pfxKeyBloom])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_dub_echo', LFxW[pfxDubEcho])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_wide_chorus', LFxW[pfxWideChorus])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_cavern_wash', LFxW[pfxCavernWash])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_drop', 'arc_resolve', 'arc_pulse'])
          .NewRule([gdEast, gdWest], LAllowedFx);
        G.AddValue('fx_gated_hall', LFxW[pfxGatedHall])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedFx);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinFx[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinFx[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedFx);
      end;

      // =======================================================================
      // PASS 4: DRUM_PHRASE (Bar-level drummer phrasing, fills & fill spacing)
      // =======================================================================
      G.SwitchToPass('drum_phrase');
      G.PassMode := gpmOverlay;

      { Relaxing an arc or texture should not put two fills in a row
        around a phrase pin. Only an explicitly adjacent pair requires
        relaxing that edge. In that case keep the ordinary domains on
        all unpinned bars, including the neighbors of the pair. }
      LForcedPair := False;
      for Idx := 1 to LBars - 1 do
        if PinnedFill(Idx - 1) and PinnedFill(Idx) then LForcedPair := True;
      if ARelaxRules then
      begin
        for DR := Low(TProductionDrumPhraseRole) to High(TProductionDrumPhraseRole) do
        begin
          if (DR in [dprFillLight, dprFillBig]) and not LForcedPair then
            LBarDrums := LNonFillDrums
          else
            LBarDrums := LAllDrums;
          G.AddValue(CDrumPhraseTokens[DR], LDrumW[DR])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .NewRule([gdEast, gdWest], LBarDrums);
        end;
      end
      else
      begin
        G.AddValue('drum_sparse', LDrumW[dprSparse])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_drop', 'arc_resolve', 'arc_pulse'])
          .NewRule([gdWest, gdEast], LAllDrums);

        G.AddValue('drum_pocket_a', LDrumW[dprPocketA])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
          .NewRule([gdWest, gdEast], LAllDrums);

        G.AddValue('drum_pocket_b', LDrumW[dprPocketB])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdWest, gdEast], LAllDrums);

        G.AddValue('drum_drive', LDrumW[dprDrive])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdWest, gdEast], LAllDrums);

        // Hard WFC no-consecutive-fills spacing constraint (gdWest = next bar, gdEast = prev bar)
        G.AddValue('drum_fill_light', LDrumW[dprFillLight])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdWest], LNonFillDrums)
          .NewRule([gdEast], LNonFillDrums);

        G.AddValue('drum_fill_big', LDrumW[dprFillBig])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop'])
          .NewRule([gdWest], LNonFillDrums)
          .NewRule([gdEast], LNonFillDrums);
      end;

      LUnpinnedTurn4 := 0;
      LUnpinnedTurn8 := 0;
      LPinnedBigFills := 0;
      LPinnedLightFills := 0;
      for Idx := 0 to LBars - 1 do
      begin
        if LPinDrum[Idx] = 'drum_fill_big' then Inc(LPinnedBigFills)
        else if LPinDrum[Idx] = 'drum_fill_light' then Inc(LPinnedLightFills);
      end;
      for Idx := 0 to LBars - 1 do
      begin
        if LPinDrum[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinDrum[Idx]])
        else if PinnedFill(Idx) then
          G.SetAllowedValues(Idx, 0, 0, ['drum_fill_light', 'drum_fill_big'])
        else if (LPinGroove[Idx] <> '') and (LFillPatCount > 0) and
                (ParseGroovePatternToken(LPinGroove[Idx]) in [pgkCore0..pgkCore7]) then
          G.SetAllowedValues(Idx, 0, 0, LNonFillDrums)
        else if ARelaxRules and not LForcedPair then
          G.SetAllowedValues(Idx, 0, 0, LAllDrums)
        else
        begin
          LAdjPinnedFill := PinnedFill(Idx - 1) or PinnedFill(Idx + 1);
          LIsSectionExit := (Idx + 1 < LBars) and
            ((Idx div 4) <= High(LSectionBlocks)) and
            (((Idx + 1) div 4) <= High(LSectionBlocks)) and
            (LSectionBlocks[Idx div 4] <> LSectionBlocks[(Idx + 1) div 4]);
          LIsTurnaround8 := (not LAdjPinnedFill) and (LBars >= 8) and (((Idx + 1) mod 8) = 0) and (Idx < LBars - 1);
          LIsTurnaround4 := (not LAdjPinnedFill) and (LBars >= 4) and (((Idx + 1) mod 4) = 0) and (Idx < LBars - 1);
          if (Idx = LBars - 1) and ((Idx div 4) <= High(LSectionBlocks)) and
             (LSectionBlocks[Idx div 4] = pskOutro) then
          begin
            { Final bar of a solved Outro settles cleanly instead of driving a new fill. }
            LBarDrums := Copy(LNonFillDrums);
            G.SetAllowedValues(Idx, 0, 0, LBarDrums);
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('drum_sparse', Max(20, LDrumW[dprSparse] * 5));
            LCellW[1] := MakeGraphValueWeight('drum_pocket_a', Max(4, LDrumW[dprPocketA]));
            G.SetCellValueWeights(Idx, 0, 0, LCellW);
          end
          else if LIsTurnaround8 or (LIsSectionExit and (not LAdjPinnedFill) and
                  (LSectionBlocks[(Idx + 1) div 4] in [pskContrastB, pskThemeAVar])) then
          begin
            Inc(LUnpinnedTurn8);
            Inc(LUnpinnedTurn4);
            G.SetAllowedValues(Idx, 0, 0, LAllDrums);
            SetLength(LCellW, 3);
            LCellW[0] := MakeGraphValueWeight('drum_fill_big', Max(16, LDrumW[dprFillBig] * 7));
            LCellW[1] := MakeGraphValueWeight('drum_fill_light', Max(8, LDrumW[dprFillLight] * 2));
            LCellW[2] := MakeGraphValueWeight('drum_drive', Max(4, LDrumW[dprDrive]));
            G.SetCellValueWeights(Idx, 0, 0, LCellW);
          end
          else if LIsTurnaround4 or (LIsSectionExit and (not LAdjPinnedFill)) then
          begin
            Inc(LUnpinnedTurn4);
            G.SetAllowedValues(Idx, 0, 0, LAllDrums);
            SetLength(LCellW, 3);
            LCellW[0] := MakeGraphValueWeight('drum_fill_light', Max(16, LDrumW[dprFillLight] * 5));
            LCellW[1] := MakeGraphValueWeight('drum_fill_big', Max(5, LDrumW[dprFillBig] * 2));
            LCellW[2] := MakeGraphValueWeight('drum_pocket_b', Max(6, LDrumW[dprPocketB]));
            G.SetCellValueWeights(Idx, 0, 0, LCellW);
          end
          else
          begin
            LBarDrums := Copy(LNonFillDrums);
            G.SetAllowedValues(Idx, 0, 0, LBarDrums);
            if ((Idx mod 4) = 0) and (Idx > 0) then
            begin
              SetLength(LCellW, 2);
              LCellW[0] := MakeGraphValueWeight('drum_pocket_a', Max(16, LDrumW[dprPocketA] * 2));
              LCellW[1] := MakeGraphValueWeight('drum_drive', Max(10, LDrumW[dprDrive] + 4));
              G.SetCellValueWeights(Idx, 0, 0, LCellW);
            end
            else if ((Idx mod 2) = 1) then
            begin
              SetLength(LCellW, 2);
              LCellW[0] := MakeGraphValueWeight('drum_pocket_b', Max(14, LDrumW[dprPocketB] * 2));
              LCellW[1] := MakeGraphValueWeight('drum_pocket_a', Max(8, LDrumW[dprPocketA]));
              G.SetCellValueWeights(Idx, 0, 0, LCellW);
            end;
          end;
        end;
      end;

      // Native WFC cardinality quota: guarantee musical 4-bar / 8-bar drum phrase
      // turnarounds on non-drumless >= 8-bar arrangements while respecting pins
      if (not ARelaxRules) and ((not AProfile.Valid) or (AProfile.DrumPresence01 >= 0.25)) then
      begin
        if (LUnpinnedTurn8 >= 1) and (LPinnedBigFills = 0) then
          G.RequireValueQuota(MakeGraphValueQuotaConstraint('turnaround_fill_big',
            ['drum_fill_big'], 1, Max(1, LBars div 4)));
        if (LUnpinnedTurn4 >= 2) and (LPinnedLightFills = 0) then
          G.RequireValueQuota(MakeGraphValueQuotaConstraint('turnaround_fill_light',
            ['drum_fill_light'], 1, Max(1, LBars div 3)));
      end;

      // =======================================================================
      // PASS 5: GROOVE_PATTERN (Mined corpus 1-bar drum pattern selector WFC)
      // =======================================================================
      G.SwitchToPass('groove_pattern');
      G.PassMode := gpmOverlay;

      LHasFillPinConflict := False;
      for Idx := 0 to LBars - 1 do
        if (LPinDrum[Idx] <> '') and (LPinGroove[Idx] <> '') then
          if ((LPinDrum[Idx] = 'drum_fill_light') or (LPinDrum[Idx] = 'drum_fill_big')) <>
             ((ParseGroovePatternToken(LPinGroove[Idx]) in [pgkFill0..pgkFill7])) then
            LHasFillPinConflict := True;

      LUseWeightedPairs := False;
      LPairGrooves := nil;
      LAllPlusPairs := nil;
      SetLength(LPinOverrideToks, LBars);
      for Idx := 0 to LBars - 1 do LPinOverrideToks[Idx] := '';
      LPinOverrideAll := nil;
      if ARelaxGroove then
      begin
        for GP := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
        begin
          if (not LHasFillPinConflict) and (GP in [pgkFill0..pgkFill7]) then
            G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0),
                ['drum_fill_light', 'drum_fill_big'])
              .NewRule([gdEast, gdWest], LAllGrooves)
          else if (not LHasFillPinConflict) and (LFillPatCount > 0) and
                  (GP in [pgkCore0..pgkCore7, pgkSparse, pgkAuto]) then
            G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LNonFillDrums)
              .NewRule([gdEast, gdWest], LAllGrooves)
          else
            G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LAllDrums)
              .NewRule([gdEast, gdWest], LAllGrooves);
        end;
      end
      else
      begin
        if LFillPatCount > 0 then
          LCoreDrumReqs := ['drum_pocket_a', 'drum_pocket_b', 'drum_drive', 'drum_sparse']
        else
          LCoreDrumReqs := Copy(LAllDrums);

        LHasObservedKitCore := False;
        if LUsePatterns then
          for GP := pgkCore0 to pgkCore7 do
          begin
            LPIdx := ResolveGroovePatternIndex(GP);
            if (LPIdx >= 0) and (LPIdx <= High(ALearned.DrumPatterns)) and
               (not ALearned.DrumPatterns[LPIdx].KitUnknown) and
               (ALearned.DrumPatterns[LPIdx].HitCount > 0) then
            begin
              LHasObservedKitCore := True;
              Break;
            end;
          end;

        if LHasObservedKitCore then
          for Idx := 0 to LBars - 1 do
            if (LPinGroove[Idx] <> '') and (LPinDrum[Idx] <> '') and (LPinDrum[Idx] <> 'drum_sparse') then
            begin
              LCurGP := ParseGroovePatternToken(LPinGroove[Idx]);
              if (LCurGP in [pgkCore0..pgkCore7]) and IsUnknownKitPattern(LCurGP) then
              begin
                LPinOverrideToks[Idx] := GroovePinToken(Idx, LCurGP);
                AddTex(LPinOverrideAll, LPinOverrideToks[Idx]);
              end;
            end;

        { When learned 2-bar groove transition probabilities are available, lift Pass 5
          into conditional-weighted WFC transition states gp_tr:<prev>__<cur> so exact
          conditional ratios (e.g. 9:1 vs 1:9 at identical marginals) directly weight
          the WFC collapse instead of collapsing transitions into a binary support mask. }
        LUseWeightedPairs := False;
        LPairGrooves := nil;
        if LUseCorpus and ALearned.HasGrooveTrans then
        begin
          for GP := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
          begin
            LOutMass[GP] := 0.0;
            LInMass[GP] := 0.0;
            LFillOutMass[GP] := 0.0;
          end;
          for LPrevGP := pgkCore0 to pgkFill7 do
          begin
            if not HasTex(LAllowedGrooves, CGroovePatternTokens[LPrevGP]) then Continue;
            LPIdx := ResolveGroovePatternIndex(LPrevGP);
            if (LPIdx < 0) or (LPIdx >= MaximumLearnedDrumPatterns) then Continue;
            for LCurGP := pgkCore0 to pgkFill7 do
            begin
              if not HasTex(LAllowedGrooves, CGroovePatternTokens[LCurGP]) then Continue;
              if (LPrevGP in [pgkFill0..pgkFill7]) and (LCurGP in [pgkFill0..pgkFill7]) then Continue;
              LCIdx := ResolveGroovePatternIndex(LCurGP);
              if (LCIdx < 0) or (LCIdx >= MaximumLearnedDrumPatterns) then Continue;
              if ALearned.GrooveTrans[LPIdx, LCIdx] > 1e-6 then
              begin
                LOutMass[LPrevGP] := LOutMass[LPrevGP] + ALearned.GrooveTrans[LPIdx, LCIdx];
                LInMass[LCurGP] := LInMass[LCurGP] + ALearned.GrooveTrans[LPIdx, LCIdx];
                if LCurGP in [pgkFill0..pgkFill7] then
                  LFillOutMass[LPrevGP] := LFillOutMass[LPrevGP] + ALearned.GrooveTrans[LPIdx, LCIdx];
                AddTex(LPairGrooves, GroovePairToken(LPrevGP, LCurGP));
              end;
            end;
          end;
          LUseWeightedPairs := Length(LPairGrooves) > 0;
        end;

        if LUseWeightedPairs then
        begin
          LAllPlusPairs := Copy(LAllowedGrooves);
          for Idx := 0 to High(LPairGrooves) do AddTex(LAllPlusPairs, LPairGrooves[Idx]);

          LEastAllow := Copy(LAllPlusPairs); AppendPinOverrides(LEastAllow);
          LWestAllow := Copy(LAllowedGrooves); AppendPinOverrides(LWestAllow);
          if HasTex(LAllowedGrooves, 'gp_auto') then
            G.AddValue('gp_auto', LGrooveW[pgkAuto])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LAllDrums)
              .NewRule([gdEast], LEastAllow)
              .NewRule([gdWest], LWestAllow)
          else
            G.AddValue('gp_auto', LGrooveW[pgkAuto])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LAllDrums);

          G.AddValue('gp_sparse', LGrooveW[pgkSparse])
            .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), ['drum_sparse'])
            .NewRule([gdEast], LEastAllow)
            .NewRule([gdWest], LWestAllow);

          { Register base tokens (used at Bar 0 and after sparse/auto/unobserved predecessors) }
          for GP := pgkCore0 to pgkFill7 do
          begin
            if HasTex(LAllowedGrooves, CGroovePatternTokens[GP]) then
            begin
              LEastAllow := nil;
              LWestAllow := nil;
              if HasTex(LAllowedGrooves, 'gp_sparse') then
              begin
                AddTex(LEastAllow, 'gp_sparse');
                AddTex(LWestAllow, 'gp_sparse');
              end;
              if HasTex(LAllowedGrooves, 'gp_auto') then
              begin
                AddTex(LEastAllow, 'gp_auto');
                AddTex(LWestAllow, 'gp_auto');
              end;
              { Base token GP can follow unobserved-outgoing patterns or (for fills with no observed fill transitions) core patterns }
              for LPrevGP := pgkCore0 to pgkFill7 do
              begin
                if not HasTex(LAllowedGrooves, CGroovePatternTokens[LPrevGP]) then Continue;
                if (GP in [pgkFill0..pgkFill7]) and (LPrevGP in [pgkFill0..pgkFill7]) then Continue;
                if (LOutMass[LPrevGP] <= 1e-6) and ((LInMass[GP] <= 1e-6) or (LPrevGP = GP)) then
                begin
                  AddTex(LEastAllow, CGroovePatternTokens[LPrevGP]);
                  for LNextGP := pgkCore0 to pgkFill7 do
                    if HasTex(LPairGrooves, GroovePairToken(LNextGP, LPrevGP)) then
                      AddTex(LEastAllow, GroovePairToken(LNextGP, LPrevGP));
                end
                else if (GP in [pgkFill0..pgkFill7]) and (LPrevGP in [pgkCore0..pgkCore7]) and
                        (LFillOutMass[LPrevGP] <= 1e-6) then
                begin
                  AddTex(LEastAllow, CGroovePatternTokens[LPrevGP]);
                  for LNextGP := pgkCore0 to pgkFill7 do
                    if HasTex(LPairGrooves, GroovePairToken(LNextGP, LPrevGP)) then
                      AddTex(LEastAllow, GroovePairToken(LNextGP, LPrevGP));
                end;
              end;
              { Base token GP outgoing to X+1: conditional pair states gp_tr:GP__* }
              for LNextGP := pgkCore0 to pgkFill7 do
              begin
                if not HasTex(LAllowedGrooves, CGroovePatternTokens[LNextGP]) then Continue;
                if (GP in [pgkFill0..pgkFill7]) and (LNextGP in [pgkFill0..pgkFill7]) then Continue;
                if HasTex(LPairGrooves, GroovePairToken(GP, LNextGP)) then
                  AddTex(LWestAllow, GroovePairToken(GP, LNextGP))
                else if (LOutMass[GP] <= 1e-6) and ((LInMass[LNextGP] <= 1e-6) or (LNextGP = GP)) then
                  AddTex(LWestAllow, CGroovePatternTokens[LNextGP])
                else if (GP in [pgkCore0..pgkCore7]) and (LNextGP in [pgkFill0..pgkFill7]) and
                        (LFillOutMass[GP] <= 1e-6) then
                  AddTex(LWestAllow, CGroovePatternTokens[LNextGP]);
              end;
              if Length(LEastAllow) = 0 then AddTex(LEastAllow, 'gp_sparse');
              if Length(LWestAllow) = 0 then AddTex(LWestAllow, CGroovePatternTokens[GP]);
              AppendPinOverrides(LEastAllow);
              AppendPinOverrides(LWestAllow);
              if GP in [pgkCore0..pgkCore7] then
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(GP))
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow)
              else
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), ['drum_fill_light', 'drum_fill_big'])
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow);
            end
            else
            begin
              if GP in [pgkCore0..pgkCore7] then
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(GP))
              else
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), ['drum_fill_light', 'drum_fill_big']);
            end;
          end;

          { Register conditional transition pair states gp_tr:<prev>__<cur> with exact WFC weights }
          for LPrevGP := pgkCore0 to pgkFill7 do
          begin
            if not HasTex(LAllowedGrooves, CGroovePatternTokens[LPrevGP]) then Continue;
            LPIdx := ResolveGroovePatternIndex(LPrevGP);
            if (LPIdx < 0) or (LPIdx >= MaximumLearnedDrumPatterns) or (LOutMass[LPrevGP] <= 1e-6) then Continue;
            for LCurGP := pgkCore0 to pgkFill7 do
            begin
              if not HasTex(LPairGrooves, GroovePairToken(LPrevGP, LCurGP)) then Continue;
              LCIdx := ResolveGroovePatternIndex(LCurGP);
              LPairW := Max(1, Round((ALearned.GrooveTrans[LPIdx, LCIdx] / LOutMass[LPrevGP]) * 100.0));
              { gdEast (prev bar X-1) MUST end in LPrevGP }
              LEastAllow := [CGroovePatternTokens[LPrevGP]];
              for LNextGP := pgkCore0 to pgkFill7 do
                if HasTex(LPairGrooves, GroovePairToken(LNextGP, LPrevGP)) then
                  AddTex(LEastAllow, GroovePairToken(LNextGP, LPrevGP));
              { gdWest (next bar X+1) MUST transition out of LCurGP }
              LWestAllow := nil;
              if HasTex(LAllowedGrooves, 'gp_sparse') then AddTex(LWestAllow, 'gp_sparse');
              if HasTex(LAllowedGrooves, 'gp_auto') then AddTex(LWestAllow, 'gp_auto');
              for LNextGP := pgkCore0 to pgkFill7 do
              begin
                if not HasTex(LAllowedGrooves, CGroovePatternTokens[LNextGP]) then Continue;
                if (LCurGP in [pgkFill0..pgkFill7]) and (LNextGP in [pgkFill0..pgkFill7]) then Continue;
                if HasTex(LPairGrooves, GroovePairToken(LCurGP, LNextGP)) then
                  AddTex(LWestAllow, GroovePairToken(LCurGP, LNextGP))
                else if (LOutMass[LCurGP] <= 1e-6) and ((LInMass[LNextGP] <= 1e-6) or (LNextGP = LCurGP)) then
                  AddTex(LWestAllow, CGroovePatternTokens[LNextGP])
                else if (LCurGP in [pgkCore0..pgkCore7]) and (LNextGP in [pgkFill0..pgkFill7]) and
                        (LFillOutMass[LCurGP] <= 1e-6) then
                  AddTex(LWestAllow, CGroovePatternTokens[LNextGP]);
              end;
              if Length(LWestAllow) = 0 then AddTex(LWestAllow, CGroovePatternTokens[LCurGP]);
              AppendPinOverrides(LEastAllow);
              AppendPinOverrides(LWestAllow);
              if LCurGP in [pgkCore0..pgkCore7] then
                G.AddValue(GroovePairToken(LPrevGP, LCurGP), LPairW)
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(LCurGP))
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow)
              else
                G.AddValue(GroovePairToken(LPrevGP, LCurGP), LPairW)
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), ['drum_fill_light', 'drum_fill_big'])
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow);
            end;
          end;
        end
        else
        begin
          LNeighborAllow := Copy(LAllowedGrooves);
          AppendPinOverrides(LNeighborAllow);
          if HasTex(LAllowedGrooves, 'gp_auto') then
            G.AddValue('gp_auto', LGrooveW[pgkAuto])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LAllDrums)
              .NewRule([gdEast, gdWest], LNeighborAllow)
          else
            G.AddValue('gp_auto', LGrooveW[pgkAuto])
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), LAllDrums);

          G.AddValue('gp_sparse', LGrooveW[pgkSparse])
            .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0),
              ['drum_sparse'])
            .NewRule([gdEast, gdWest], LNeighborAllow);

          for GP := pgkCore0 to pgkCore7 do
            if HasTex(LAllowedGrooves, CGroovePatternTokens[GP]) then
            begin
              if LUseCorpus and ALearned.HasGrooveTrans then
              begin
                LWestAllow := LearnedGrooveNeighbors(GP, True, False);
                LEastAllow := LearnedGrooveNeighbors(GP, False, False);
                AppendPinOverrides(LWestAllow);
                AppendPinOverrides(LEastAllow);
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(GP))
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow);
              end
              else
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(GP))
                  .NewRule([gdEast, gdWest], LNeighborAllow);
            end
            else
              G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), CoreDrumReqsFor(GP));

          for GP := pgkFill0 to pgkFill7 do
            if HasTex(LAllowedGrooves, CGroovePatternTokens[GP]) then
            begin
              if LUseCorpus and ALearned.HasGrooveTrans then
              begin
                LWestAllow := LearnedGrooveNeighbors(GP, True, True);
                LEastAllow := LearnedGrooveNeighbors(GP, False, True);
                AppendPinOverrides(LWestAllow);
                AppendPinOverrides(LEastAllow);
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0),
                    ['drum_fill_light', 'drum_fill_big'])
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LEastAllow);
              end
              else
              begin
                LWestAllow := Copy(LNonFillGrooves);
                AppendPinOverrides(LWestAllow);
                G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                  .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0),
                    ['drum_fill_light', 'drum_fill_big'])
                  .NewRule([gdWest], LWestAllow)
                  .NewRule([gdEast], LWestAllow);
              end;
            end
            else
              G.AddValue(CGroovePatternTokens[GP], LGrooveW[GP])
                .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0),
                  ['drum_fill_light', 'drum_fill_big']);
        end;

        { Register bar-local override tokens strictly for explicit active-drum + KitUnknown
          pins. They are never added to LAllowedGrooves or LAllPlusPairs, so no unpinned bar
          can ever adopt them! }
        for LPinBar := 0 to LBars - 1 do
          if LPinOverrideToks[LPinBar] <> '' then
          begin
            LCurGP := ParseGroovePatternToken(LPinGroove[LPinBar]);
            if LUseWeightedPairs then
            begin
              LNeighborAllow := Copy(LAllPlusPairs);
              AppendPinOverrides(LNeighborAllow);
            end
            else
            begin
              LNeighborAllow := Copy(LAllowedGrooves);
              AppendPinOverrides(LNeighborAllow);
            end;
            G.AddValue(LPinOverrideToks[LPinBar], Max(1, LGrooveW[LCurGP]))
              .RequireFromPassAt('drum_phrase', MakeGraphOffset(0, 0, 0), [LPinDrum[LPinBar]])
              .NewRule([gdWest], LNeighborAllow)
              .NewRule([gdEast], LNeighborAllow);
          end;
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinOverrideToks[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinOverrideToks[Idx]])
        else if LPinGroove[Idx] <> '' then
        begin
          if LUseWeightedPairs and (Idx > 0) and
             (ParseGroovePatternToken(LPinGroove[Idx]) in [pgkCore0..pgkFill7]) then
          begin
            LCurGP := ParseGroovePatternToken(LPinGroove[Idx]);
            LPinSet := [LPinGroove[Idx]];
            for LPrevGP := pgkCore0 to pgkFill7 do
              if HasTex(LPairGrooves, GroovePairToken(LPrevGP, LCurGP)) then
                AddTex(LPinSet, GroovePairToken(LPrevGP, LCurGP));
            G.SetAllowedValues(Idx, 0, 0, LPinSet);
          end
          else
            G.SetAllowedValues(Idx, 0, 0, [LPinGroove[Idx]]);
        end
        else if LUseWeightedPairs and (Idx > 0) then
          G.SetAllowedValues(Idx, 0, 0, LAllPlusPairs)
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedGrooves);
      end;

      // =======================================================================
      // PASS 6: VOICING_ROLE (Harmony/Guitar/Keyboard voicing discipline WFC)
      // =======================================================================
      G.SwitchToPass('voicing_role');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for VR := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
          G.AddValue(CVoicingTokens[VR], LVoicW[VR])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .NewRule([gdEast, gdWest], LAllVoic);
      end
      else
      begin
        G.AddValue('voic_open_triad', LVoicW[pvrOpenTriad])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
          .NewRule([gdEast, gdWest], LAllVoic);
        for VR := pvrPowerStack to High(TProductionVoicingRole) do
          G.AddValue(CVoicingTokens[VR], LVoicW[VR])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LVoicArcs[VR])
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LVoicTextures[VR])
            .NewRule([gdEast, gdWest], LAllVoic);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinVoic[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinVoic[Idx]])
        else
        begin
          G.SetAllowedValues(Idx, 0, 0, LAllVoic);
          if (not ARelaxRules) and (LSectionCount >= 4) and ((Idx div 4) <= High(LSectionBlocks)) then
          begin
            case LSectionBlocks[Idx div 4] of
              pskIntro:
              begin
                SetLength(LCellW, 3);
                LCellW[0] := MakeGraphValueWeight('voic_open_triad', Max(12, LVoicW[pvrOpenTriad] + 8));
                LCellW[1] := MakeGraphValueWeight('voic_pedal_drone', Max(8, LVoicW[pvrPedalDrone] + 6));
                LCellW[2] := MakeGraphValueWeight('voic_arp_ripple', Max(6, LVoicW[pvrArpRipple] + 4));
                G.SetCellValueWeights(Idx, 0, 0, LCellW);
              end;
              pskContrastB:
              begin
                SetLength(LCellW, 3);
                LCellW[0] := MakeGraphValueWeight('voic_shell_7th', Max(12, LVoicW[pvrShellSeventh] + 8));
                LCellW[1] := MakeGraphValueWeight('voic_arp_ripple', Max(10, LVoicW[pvrArpRipple] + 8));
                LCellW[2] := MakeGraphValueWeight('voic_offbeat_stab', Max(8, LVoicW[pvrOffbeatStab] + 6));
                G.SetCellValueWeights(Idx, 0, 0, LCellW);
              end;
              pskBreak:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('voic_open_triad', Max(14, LVoicW[pvrOpenTriad] + 10));
                LCellW[1] := MakeGraphValueWeight('voic_pedal_drone', Max(10, LVoicW[pvrPedalDrone] + 8));
                G.SetCellValueWeights(Idx, 0, 0, LCellW);
              end;
              pskThemeAVar:
              begin
                SetLength(LCellW, 3);
                LCellW[0] := MakeGraphValueWeight('voic_power_stack', Max(10, LVoicW[pvrPowerStack] + 6));
                LCellW[1] := MakeGraphValueWeight('voic_shell_7th', Max(10, LVoicW[pvrShellSeventh] + 6));
                LCellW[2] := MakeGraphValueWeight('voic_arp_ripple', Max(8, LVoicW[pvrArpRipple] + 6));
                G.SetCellValueWeights(Idx, 0, 0, LCellW);
              end;
              pskOutro:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('voic_open_triad', Max(14, LVoicW[pvrOpenTriad] + 10));
                LCellW[1] := MakeGraphValueWeight('voic_pedal_drone', Max(10, LVoicW[pvrPedalDrone] + 8));
                G.SetCellValueWeights(Idx, 0, 0, LCellW);
              end;
            end;
          end;
        end;
      end;

      Result := G;
    except
      G.Free;
      raise;
    end;
  end;

begin
  Result := Default(TProductionPlan);
  Result.Version := WfcProductionPlanVersion;
  Result.PassCount := WfcProductionPassCount;
  Result.Profile := AProfile;
  Result.Seed := ASeed xor $50524F44;

  LBars := Max(1, Min(MaximumProductionBars, ABarCount));
  Result.BarCount := LBars;
  Result.GraphShape := Format('%dx1 · 7-pass WFC (arc→tex→feel→fx→drum→pat→voic)', [LBars]);

  LUseCorpus := ALearned.Valid and (ALearned.SourceBarCount >= 2);
  { A single complete bar can supply a groove even when there are no
    inter-bar transitions from which to estimate form. }
  LUsePatterns := ALearned.Valid and (ALearned.SourceBarCount > 0) and
    ALearned.HasLearnedGroove and (Length(ALearned.DrumPatterns) > 0);
  { The voicing pass runs on both paths. Keep the family prior confined
    to fallback so a learned run uses measured grit and fuzz. }
  LIsRock := (not LUseCorpus) and AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LUseFeelCorpus := LUseCorpus and ALearned.HasLearnedTempoFeel;
  LUseFxCorpus := LUseCorpus and ALearned.HasLearnedFxSpace;
  Result.LearnedFromCorpus := LUseCorpus or LUsePatterns;
  if Result.LearnedFromCorpus then
  begin
    Result.LearnedBarCount := ALearned.SourceBarCount;
    Result.DonorSummary := ALearned.OriginSummary;
    Result.LearnedSummary := SummarizeLearnedProductionCorpus(ALearned);
    if not LUseCorpus then Result.LearnedSummary := 'One observed groove bar, form uses priors';
  end
  else
  begin
    Result.LearnedBarCount := 0;
    Result.DonorSummary := '';
    Result.LearnedSummary := 'Physical acoustic priors';
  end;

  // Initialize default weights
  LArcW[pakIntro] := 2;
  LArcW[pakPulse] := 6;
  LArcW[pakLift] := 5;
  LArcW[pakPeak] := 6;
  LArcW[pakDrop] := 3;
  LArcW[pakResolve] := 2;
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LTexW[LTexTmp] := 1;
  for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    LFeelW[LFeelTmp] := 1;
  for LFxTmp := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
    LFxW[LFxTmp] := 1;
  for LDrumTmp := Low(TProductionDrumPhraseRole) to High(TProductionDrumPhraseRole) do
    LDrumW[LDrumTmp] := 2;
  for LGrooveTmp := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
    LGrooveW[LGrooveTmp] := 1;
  for LVoicTmp := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
    LVoicW[LVoicTmp] := 2;

  LAllArcs := nil;
  SetLength(LAllArcs, Length(CArcTokens));
  for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
    LAllArcs[Ord(LArcTmp)] := CArcTokens[LArcTmp];

  LAllTex := nil;
  SetLength(LAllTex, Length(CTextureTokens));
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LAllTex[Ord(LTexTmp)] := CTextureTokens[LTexTmp];

  LAllFeels := nil;
  SetLength(LAllFeels, Length(CFeelTokens));
  for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    LAllFeels[Ord(LFeelTmp)] := CFeelTokens[LFeelTmp];

  LAllFx := nil;
  SetLength(LAllFx, Length(CFxSpaceTokens));
  for LFxTmp := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
    LAllFx[Ord(LFxTmp)] := CFxSpaceTokens[LFxTmp];

  LAllDrums := nil;
  SetLength(LAllDrums, Length(CDrumPhraseTokens));
  for LDrumTmp := Low(TProductionDrumPhraseRole) to High(TProductionDrumPhraseRole) do
    LAllDrums[Ord(LDrumTmp)] := CDrumPhraseTokens[LDrumTmp];

  LNonFillDrums := nil;
  AddTex(LNonFillDrums, 'drum_sparse');
  AddTex(LNonFillDrums, 'drum_pocket_a');
  AddTex(LNonFillDrums, 'drum_pocket_b');
  AddTex(LNonFillDrums, 'drum_drive');

  LAllGrooves := nil;
  SetLength(LAllGrooves, Length(CGroovePatternTokens));
  for LGrooveTmp := Low(TProductionGroovePatternKind) to High(TProductionGroovePatternKind) do
    LAllGrooves[Ord(LGrooveTmp)] := CGroovePatternTokens[LGrooveTmp];

  LAllVoic := nil;
  SetLength(LAllVoic, Length(CVoicingTokens));
  for LVoicTmp := Low(TProductionVoicingRole) to High(TProductionVoicingRole) do
  begin
    LAllVoic[Ord(LVoicTmp)] := CVoicingTokens[LVoicTmp];
    for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
      if LArcTmp in VoicingDomains[LVoicTmp].Arcs then
        AddTex(LVoicArcs[LVoicTmp], CArcTokens[LArcTmp]);
    for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
      if LTexTmp in VoicingDomains[LVoicTmp].Textures then
        AddTex(LVoicTextures[LVoicTmp], CTextureTokens[LTexTmp]);
  end;

  SetLength(LPinArc, LBars);
  SetLength(LPinTex, LBars);
  SetLength(LPinFeel, LBars);
  SetLength(LPinFx, LBars);
  SetLength(LPinDrum, LBars);
  SetLength(LPinGroove, LBars);
  SetLength(LPinVoic, LBars);
  SetLength(LPinSection, Max(1, (LBars + 3) div 4));
  SetLength(LIsPinned, LBars);
  for X := 0 to High(LPinSection) do
    LPinSection[X] := '';
  for X := 0 to LBars - 1 do
  begin
    LPinArc[X] := '';
    LPinTex[X] := '';
    LPinFeel[X] := '';
    LPinFx[X] := '';
    LPinDrum[X] := '';
    LPinGroove[X] := '';
    LPinVoic[X] := '';
    LIsPinned[X] := False;
  end;
  LHasMidIntroPin := False;
  LHasNonSeamPins := False;
  for I := 0 to High(APins) do
  begin
    X := APins[I].BarIndex;
    if (X < 0) or (X >= LBars) then Continue;
    if X > 0 then LHasNonSeamPins := True;
    if (APins[I].ArcToken <> '') and TryParseProductionArcToken(APins[I].ArcToken, LArcTmp) then
    begin
      LPinArc[X] := CArcTokens[LArcTmp];
      LIsPinned[X] := True;
      if (LArcTmp = pakIntro) and (X > Min(1, LBars div 6)) then
        LHasMidIntroPin := True;
    end;
    if (APins[I].TextureToken <> '') and TryParseProductionTextureToken(APins[I].TextureToken, LTexTmp) then
    begin
      LPinTex[X] := CTextureTokens[LTexTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].FeelToken <> '') and TryParseProductionFeelToken(APins[I].FeelToken, LFeelTmp) then
    begin
      LPinFeel[X] := CFeelTokens[LFeelTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].FxToken <> '') and TryParseProductionFxSpaceToken(APins[I].FxToken, LFxTmp) then
    begin
      LPinFx[X] := CFxSpaceTokens[LFxTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].DrumPhraseToken <> '') and TryParseProductionDrumPhraseToken(APins[I].DrumPhraseToken, LDrumTmp) then
    begin
      LPinDrum[X] := CDrumPhraseTokens[LDrumTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].GroovePatternToken <> '') and TryParseProductionGroovePatternToken(APins[I].GroovePatternToken, LGrooveTmp) then
    begin
      LPinGroove[X] := CGroovePatternTokens[LGrooveTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].VoicingToken <> '') and TryParseProductionVoicingToken(APins[I].VoicingToken, LVoicTmp) then
    begin
      LPinVoic[X] := CVoicingTokens[LVoicTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].SectionToken <> '') and TryParseProductionSectionToken(APins[I].SectionToken, LSecTmp) then
    begin
      if (X div 4) <= High(LPinSection) then
        LPinSection[X div 4] := CSectionTokens[LSecTmp];
      LIsPinned[X] := True;
    end;
  end;

  LAllowedTex := nil;
  LAllowedFeels := nil;
  LAllowedFx := nil;
  LCorpusArcs := nil;
  LDomArc := pakPulse;
  LActiveArcShare := 0.70;

  if LUseCorpus then
  begin
    { Determine dominant arc hub LDomArc: when active groove share >= 0.48,
      anchor on the strongest active groove state (pulse/lift/peak) so minority
      drops/intros can never hijack a steady groove corpus. }
    LActiveArcShare := ALearned.ArcWeights[SL_ARC_PULSE] +
      ALearned.ArcWeights[SL_ARC_LIFT] + ALearned.ArcWeights[SL_ARC_PEAK];
    LDomArcW := -1.0;
    if LActiveArcShare >= 0.48 then
    begin
      for LArcTmp := pakPulse to pakPeak do
        if ALearned.ArcWeights[Ord(LArcTmp)] > LDomArcW then
        begin
          LDomArcW := ALearned.ArcWeights[Ord(LArcTmp)];
          LDomArc := LArcTmp;
        end;
      { Universal measured rhythm/meter texture activation across ALL timbre families }
      if (AProfile.PulseSubdivision in [3, 6]) or (AProfile.TripletFeel01 >= 0.44) then
      begin
        LAllowTriplet := True;
        LTexW[ptkTripletGroove] := 14 + Round(Clamp01(AProfile.TripletFeel01) * 18.0);
      end;
      if (AProfile.GallopFeel01 >= 0.44) and (AProfile.TripletFeel01 < 0.40) then
      begin
        LAllowGallop := True;
        LTexW[ptkGallopDrive] := 12 + Round(Clamp01(AProfile.GallopFeel01) * 16.0);
      end;
      if (AProfile.Syncopation01 >= 0.58) and (AProfile.RhythmicRest01 >= 0.36) and
         ((AProfile.GuitarFuzz01 < 0.45) or (AProfile.RhythmicRest01 >= 0.52)) then
      begin
        LAllowSyncChop := True;
        LTexW[ptkSyncopatedChop] := 10 + Round(Clamp01(AProfile.Syncopation01) * 14.0 + Clamp01(AProfile.RhythmicRest01) * 6.0);
      end;
      if (AProfile.MeterNumerator in [3, 5, 6, 7]) and (AProfile.MeterConfidence01 >= 0.45) then
      begin
        LAllowWaltz := True;
        LTexW[ptkWaltzSway] := 14 + Round(Clamp01(AProfile.MeterConfidence01) * 14.0);
      end;
    end
    else
    begin
      for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
        if ALearned.ArcWeights[Ord(LArcTmp)] > LDomArcW then
        begin
          LDomArcW := ALearned.ArcWeights[Ord(LArcTmp)];
          LDomArc := LArcTmp;
        end;
    end;

    { Data-First Corpus Mode: dominance-faithful Pass 0 arc weights parallel to
      Pass 2 LFeelW, plus Pass 1 texture domains + weights from learned corpus. }
    for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if (LActiveArcShare >= 0.48) and (LArcTmp in [pakPulse, pakLift, pakPeak]) then
        LArcW[LArcTmp] := Max(1, Round(Power(Max(0.0, ALearned.ArcWeights[Ord(LArcTmp)]), 0.95) * 48.0))
      else if (LActiveArcShare >= 0.48) and (ALearned.ArcWeights[Ord(LArcTmp)] < 0.35) then
        LArcW[LArcTmp] := Max(1, Round(Power(Max(0.0, ALearned.ArcWeights[Ord(LArcTmp)]), 1.05) * 32.0))
      else
        LArcW[LArcTmp] := Max(1, Round(Power(Max(0.0, ALearned.ArcWeights[Ord(LArcTmp)]), 0.95) * 44.0));
      if (LArcTmp = LDomArc) or (ALearned.ArcWeights[Ord(LArcTmp)] >= 0.02) then
        AddTex(LCorpusArcs, CArcTokens[LArcTmp]);
    end;
    if Length(LCorpusArcs) = 0 then
      AddTex(LCorpusArcs, CArcTokens[LDomArc]);
    { On full multi-minute chapters (>= 32 bars), keep natural section-contrast
      arcs (drop, lift, peak, resolve) reachable in LCorpusArcs even on compressed
      or legacy window-normalized bulk styles so 64-bar chapters never freeze flat
      in 64/64 arc_pulse. On 16..31 bar previews with real source dynamic contrast,
      allow a gentle 2-part arc movement (lift/drop); < 16 bar loops stay literal. }
    if LBars >= 32 then
    begin
      AddTex(LCorpusArcs, 'arc_drop');
      AddTex(LCorpusArcs, 'arc_lift');
      AddTex(LCorpusArcs, 'arc_peak');
      AddTex(LCorpusArcs, 'arc_resolve');
      LArcW[pakDrop] := Max(LArcW[pakDrop], 4);
      LArcW[pakLift] := Max(LArcW[pakLift], 5);
      LArcW[pakPeak] := Max(LArcW[pakPeak], 6);
      LArcW[pakResolve] := Max(LArcW[pakResolve], 3);
    end
    else if (LBars >= 16) and AProfile.Valid and
            ((AProfile.DrumDynContrast01 >= 0.45) or (AProfile.DynamicRange01 >= 0.12)) then
    begin
      AddTex(LCorpusArcs, 'arc_lift');
      AddTex(LCorpusArcs, 'arc_drop');
      LArcW[pakLift] := Max(LArcW[pakLift], Max(8, LArcW[LDomArc] div 3));
      LArcW[pakDrop] := Max(LArcW[pakDrop], Max(6, LArcW[LDomArc] div 4));
    end;
    for X := 0 to LBars - 1 do
      if LPinArc[X] <> '' then
        AddTex(LCorpusArcs, LPinArc[X]);

    for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      LTexW[LTexTmp] := Max(1, Round(Power(Max(0.0, ALearned.TexWeights[Ord(LTexTmp)]), 0.72) * 32.0));
      if ALearned.TexWeights[Ord(LTexTmp)] >= 0.03 then
        AddTex(LAllowedTex, CTextureTokens[LTexTmp]);
    end;
    if Length(LAllowedTex) = 0 then
    begin
      AddTex(LAllowedTex, 'tex_open_wash');
      AddTex(LAllowedTex, 'tex_warm_pocket');
    end;
  end
  else
  begin
    { Fallback Physical Acoustic Priors when no corpus grammar was supplied }
    LIsAcoustic := AProfile.Valid and (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]);
    LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50) and
      (AProfile.SubBeatDrive01 < 0.25) and (AProfile.Punch01 < 0.42);
    LIsCleanPluck := AProfile.Valid and (AProfile.TimbreFamily = atfCleanPlucked);
    LAllowPowerRiff := False;
    LAllowPalmChug := False;
    LAllowStrum := False;
    LAllowHalfTime := False;
    LAllowBluesPocket := False;
    LAllowChamberPoly := False;
    LAllowArpFlow := False;
    LAllowTriplet := False;
    LAllowSyncChop := False;
    LAllowGallop := False;
    LAllowWaltz := False;
    LAllowArp16 := False;
    LAllowOctave := False;
    LAllowDrive := False;
    LAllowGated := False;
    LAllowChime := False;

    if AProfile.Valid then
    begin
      if LIsAcoustic then
      begin
        LAllowChamberPoly := True;
        LAllowArpFlow := True;
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 4.0);
        LTexW[ptkWarmPocket] := 2;
        LTexW[ptkChamberPoly] := 16 + Round(AProfile.HarmonicPurity01 * 8.0);
        LTexW[ptkArpeggioFlow] := 10 + Round(AProfile.Pluckiness01 * 8.0);
      end
      else if LIsSpaciousBlues then
      begin
        LAllowBluesPocket := True;
        LAllowHalfTime := True;
        LAllowPowerRiff := True;
        LAllowStrum := True;
        LTexW[ptkOpenWash] := 6 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 4;
        LTexW[ptkBluesPocket] := 16 + Round(AProfile.SpaceTail01 * 10.0);
        LTexW[ptkHalfTimeHeavy] := 8 + Round((1.0 - AProfile.Punch01) * 5.0);
        LTexW[ptkPowerRiff] := 4 + Round(AProfile.GuitarFuzz01 * 4.0);
        LTexW[ptkStrumGroove] := 5 + Round(AProfile.Pluckiness01 * 4.0);
      end
      else if LIsRock then
      begin
        LAllowPowerRiff := True;
        LAllowPalmChug := (AProfile.BassPulse01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.25);
        LAllowHalfTime := True;
        LAllowBluesPocket := (AProfile.SpaceTail01 >= 0.42) or (AProfile.SubBeatDrive01 < 0.25);
        LAllowStrum := (AProfile.Pluckiness01 >= 0.30) and (AProfile.GuitarFuzz01 < 0.45);
        LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.SubBeatDrive01 >= 0.25);
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 4.0);
        LTexW[ptkWarmPocket] := 2;
        LTexW[ptkEighthDrive] := 3 + Round(AProfile.BassPulse01 * 5.0);
        LTexW[ptkPowerRiff] := 12 + Round(AProfile.GuitarFuzz01 * 10.0 + AProfile.Grit01 * 4.0);
        LTexW[ptkPalmChug] := 6 + Round(AProfile.BassPulse01 * 8.0 + AProfile.SubBeatDrive01 * 6.0);
        LTexW[ptkStrumGroove] := 4 + Round(AProfile.Pluckiness01 * 6.0);
        LTexW[ptkHalfTimeHeavy] := 10 + Round(AProfile.GuitarFuzz01 * 6.0 + (1.0 - AProfile.SubBeatDrive01) * 6.0);
        LTexW[ptkBluesPocket] := 8 + Round(AProfile.SpaceTail01 * 6.0);
      end
      else if LIsCleanPluck then
      begin
        LAllowStrum := True;
        LAllowDrive := (AProfile.BassPulse01 >= 0.28) or (AProfile.Punch01 >= 0.32);
        LAllowChime := (AProfile.Brightness01 >= 0.16) or (AProfile.SpaceTail01 >= 0.45);
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 7 + Round((1.0 - AProfile.SubBeatDrive01) * 5.0);
        LTexW[ptkEighthDrive] := 3 + Round(AProfile.BassPulse01 * 5.0);
        LTexW[ptkChimeEighth] := 5 + Round(AProfile.Brightness01 * 5.0 + AProfile.SpaceTail01 * 3.0);
        LTexW[ptkStrumGroove] := 10 + Round(AProfile.Pluckiness01 * 10.0);
      end
      else
      begin
        LAllowArp16 := (AProfile.PulseSubdivision >= 4) or (AProfile.SubBeatDrive01 >= 0.52) or
                       ((AProfile.SixteenthCoherence >= 10.0) and (AProfile.SubBeatDrive01 >= 0.42));
        LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.Punch01 >= 0.32) or
                       (AProfile.Grit01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.35);
        LAllowOctave := (AProfile.SubWeight01 >= 0.48) and (AProfile.BassPulse01 >= 0.45) and
                        (AProfile.SubBeatDrive01 >= 0.40);
        LAllowGated := (AProfile.SpaceTail01 >= 0.50) and
                       ((AProfile.BassPulse01 >= 0.35) or (AProfile.SubBeatDrive01 >= 0.35));
        LAllowChime := ((AProfile.Brightness01 >= 0.22) or (AProfile.SpaceTail01 >= 0.52)) and
                       ((AProfile.Grit01 < 0.30) or (AProfile.SubBeatDrive01 >= 0.25));
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 2 + Round((1.0 - AProfile.SubBeatDrive01) * 9.0);
        LTexW[ptkEighthDrive] := 2 + Round(AProfile.BassPulse01 * 7.0 + AProfile.Grit01 * 7.0);
        LTexW[ptkOctavePump] := 2 + Round(AProfile.SubWeight01 * 5.0 + AProfile.BassPulse01 * 6.0);
        LTexW[ptkChimeEighth] := 1 + Round((1.0 - AProfile.SubBeatDrive01) * (AProfile.SpaceTail01 * 4.0 + AProfile.Brightness01 * 3.0));
        LTexW[ptkArp16Up] := 4 + Round(AProfile.SubBeatDrive01 * 24.0);
        LTexW[ptkArp16UpDown] := 4 + Round(AProfile.SubBeatDrive01 * 22.0);
        LTexW[ptkGatedPulse] := 2 + Round(AProfile.SpaceTail01 * 4.0 + AProfile.BassPulse01 * 3.0);
      end;
      { Universal measured rhythm/meter texture activation across ALL timbre families:
        when strong triplet, gallop, syncopated chop, or non-4/4 meter is physically
        measured, let that rhythmic backbone form coherent multi-bar sections rather
        than being outvoted by 4/4 straight textures during island smoothing. }
      if (AProfile.PulseSubdivision in [3, 6]) or (AProfile.TripletFeel01 >= 0.44) then
      begin
        LAllowTriplet := True;
        for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if not (LTexTmp in [ptkOpenWash, ptkTripletGroove, ptkWaltzSway]) then
            LTexW[LTexTmp] := Max(1, Round(LTexW[LTexTmp] * 0.35));
        LTexW[ptkTripletGroove] := 32 + Round(Clamp01(AProfile.TripletFeel01) * 36.0);
      end;
      if (AProfile.GallopFeel01 >= 0.44) and (AProfile.TripletFeel01 < 0.40) then
      begin
        LAllowGallop := True;
        for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if not (LTexTmp in [ptkOpenWash, ptkGallopDrive]) then
            LTexW[LTexTmp] := Max(1, Round(LTexW[LTexTmp] * 0.40));
        LTexW[ptkGallopDrive] := 28 + Round(Clamp01(AProfile.GallopFeel01) * 34.0);
      end;
      if (AProfile.Syncopation01 >= 0.58) and (AProfile.RhythmicRest01 >= 0.36) and
         ((AProfile.GuitarFuzz01 < 0.45) or (AProfile.RhythmicRest01 >= 0.52)) then
      begin
        LAllowSyncChop := True;
        for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if not (LTexTmp in [ptkOpenWash, ptkSyncopatedChop, ptkTripletGroove]) then
            LTexW[LTexTmp] := Max(1, Round(LTexW[LTexTmp] * 0.45));
        LTexW[ptkSyncopatedChop] := 26 + Round(Clamp01(AProfile.Syncopation01) * 28.0 + Clamp01(AProfile.RhythmicRest01) * 12.0);
      end;
      if (AProfile.MeterNumerator in [3, 5, 6, 7]) and (AProfile.MeterConfidence01 >= 0.45) then
      begin
        LAllowWaltz := True;
        for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          if not (LTexTmp in [ptkOpenWash, ptkWaltzSway, ptkTripletGroove]) then
            LTexW[LTexTmp] := Max(1, Round(LTexW[LTexTmp] * 0.35));
        LTexW[ptkWaltzSway] := 30 + Round(Clamp01(AProfile.MeterConfidence01) * 34.0);
      end;
    end
    else
    begin
      LAllowDrive := True;
      LAllowChime := True;
      LTexW[ptkOpenWash] := 5;
      LTexW[ptkWarmPocket] := 8;
      LTexW[ptkEighthDrive] := 4;
      LTexW[ptkChimeEighth] := 3;
      LTexW[ptkGatedPulse] := 2;
    end;

    AddTex(LAllowedTex, 'tex_open_wash');
    AddTex(LAllowedTex, 'tex_warm_pocket');
    if LAllowDrive then AddTex(LAllowedTex, 'tex_eighth_drive');
    if LAllowOctave then AddTex(LAllowedTex, 'tex_octave_pump');
    if LAllowChime then AddTex(LAllowedTex, 'tex_chime_eighth');
    if LAllowArp16 then
    begin
      AddTex(LAllowedTex, 'tex_arp16_up');
      AddTex(LAllowedTex, 'tex_arp16_updown');
    end;
    if LAllowGated then AddTex(LAllowedTex, 'tex_gated_pulse');
    if LAllowPowerRiff then AddTex(LAllowedTex, 'tex_power_riff');
    if LAllowPalmChug then AddTex(LAllowedTex, 'tex_palm_chug');
    if LAllowStrum then AddTex(LAllowedTex, 'tex_strum_groove');
    if LAllowHalfTime then AddTex(LAllowedTex, 'tex_halftime_heavy');
    if LAllowBluesPocket then AddTex(LAllowedTex, 'tex_blues_pocket');
    if LAllowChamberPoly then AddTex(LAllowedTex, 'tex_chamber_poly');
    if LAllowArpFlow then AddTex(LAllowedTex, 'tex_arpeggio_flow');
    if LAllowTriplet then AddTex(LAllowedTex, 'tex_triplet_groove');
    if LAllowSyncChop then AddTex(LAllowedTex, 'tex_syncopated_chop');
    if LAllowGallop then AddTex(LAllowedTex, 'tex_gallop_drive');
    if LAllowWaltz then AddTex(LAllowedTex, 'tex_waltz_sway');
  end;

  for X := 0 to LBars - 1 do
    if LPinTex[X] <> '' then
      AddTex(LAllowedTex, LPinTex[X]);

  { Identify dominant allowed texture hub LDomTex so LearnedTexNeighbors &
    LearnedTexArcs prevent absorbing 1-texture lock-in across chapters. }
  LDomTex := ptkWarmPocket;
  LDomTexW := -1.0;
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    if HasTex(LAllowedTex, CTextureTokens[LTexTmp]) then
    begin
      if LUseCorpus then
      begin
        if ALearned.TexWeights[Ord(LTexTmp)] > LDomTexW then
        begin
          LDomTexW := ALearned.TexWeights[Ord(LTexTmp)];
          LDomTex := LTexTmp;
        end;
      end
      else if ToFloat64(LTexW[LTexTmp]) > LDomTexW then
      begin
        LDomTexW := ToFloat64(LTexW[LTexTmp]);
        LDomTex := LTexTmp;
      end;
    end;

  // Populate Pass 2 (tempo_feel) weights, allowed domain, and tight human tempo bounds
  LDomFeel := pfkSteady;
  LDomW := 0.0;
  if LUseFeelCorpus then
  begin
    LDomW := -1.0;
    for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    begin
      if LFeelTmp = pfkRitard then Continue;
      if ALearned.FeelWeights[Ord(LFeelTmp)] > LDomW then
      begin
        LDomW := ALearned.FeelWeights[Ord(LFeelTmp)];
        LDomFeel := LFeelTmp;
      end;
    end;
    if LDomW < 0.0 then LDomW := 0.0;
    if ALearned.Valid and ALearned.HasLearnedTempoFeel then
    begin
      LWithinSpread := ALearned.WithinSongTempoSpread;
      if (LWithinSpread <= 1e-6) and (ALearned.TempoSpreadRatio > 0.0) and (ALearned.SourceClipCount <= 1) then
        LWithinSpread := ALearned.TempoSpreadRatio;
    end
    else
      LWithinSpread := 0.0;
    if (LDomFeel = pfkSteady) and (LDomW >= 0.55) and (LWithinSpread < 0.024) then
      LMinFeelThresh := 0.24
    else
      LMinFeelThresh := IfThen(LDomW >= 0.50, 0.12, 0.08);
    for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    begin
      LFeelW[LFeelTmp] := Max(1, Round(Power(Max(0.0, ALearned.FeelWeights[Ord(LFeelTmp)]), 0.95) * 40.0));
      if (LFeelTmp = LDomFeel) and (ALearned.FeelDwellBars >= 4.0) then
        LFeelW[LFeelTmp] := Round(LFeelW[LFeelTmp] * Min(2.0, 1.0 + ALearned.FeelDwellBars / 16.0));
      if LFeelTmp = pfkRitard then
      begin
        if ALearned.FeelWeights[Ord(LFeelTmp)] >= 0.06 then
          AddTex(LAllowedFeels, CFeelTokens[LFeelTmp]);
      end
      else if (LFeelTmp = LDomFeel) or (ALearned.FeelWeights[Ord(LFeelTmp)] >= LMinFeelThresh) then
        AddTex(LAllowedFeels, CFeelTokens[LFeelTmp]);
    end;
    if Length(LAllowedFeels) = 0 then
      AddTex(LAllowedFeels, CFeelTokens[LDomFeel]);
    if (LDomFeel = pfkSteady) and (LDomW >= 0.55) and (LWithinSpread < 0.024) then
    begin
      LTempoGain := 0.12;
      LMinScaleBound := 0.985;
      LMaxScaleBound := 1.015;
    end
    else if LWithinSpread >= 0.025 then
    begin
      LTempoGain := Max(0.45, Min(1.00, LWithinSpread / 0.075));
      LMinScaleBound := Max(0.89, Min(0.96, ALearned.ObservedMinTempoRatio));
      LMaxScaleBound := Min(1.09, Max(1.04, ALearned.ObservedMaxTempoRatio));
    end
    else
    begin
      LTempoGain := 0.22;
      LMinScaleBound := Max(0.94, Min(0.98, ALearned.ObservedMinTempoRatio));
      LMaxScaleBound := Min(1.06, Max(1.02, ALearned.ObservedMaxTempoRatio));
    end;
  end
  else
  begin
    LFeelW[pfkSteady] := 14;
    LFeelW[pfkHalfTime] := IfThen(AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar), 10, 4);
    LFeelW[pfkDoubleTime] := IfThen(AProfile.Valid and (AProfile.SubBeatDrive01 >= 0.35), 7, 3);
    LFeelW[pfkPullback] := IfThen(AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfAcousticPiano, atfChamberStrings]), 6, 2);
    LFeelW[pfkPush] := IfThen(AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfCleanPlucked]), 6, 3);
    LFeelW[pfkRitard] := 3;
    LFeelW[pfkBreakdown] := 4;
    AddTex(LAllowedFeels, 'feel_steady');
    AddTex(LAllowedFeels, 'feel_breakdown');
    if AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfAcousticPiano, atfChamberStrings, atfCleanPlucked]) then
    begin
      AddTex(LAllowedFeels, 'feel_halftime');
      AddTex(LAllowedFeels, 'feel_pullback');
      AddTex(LAllowedFeels, 'feel_push');
      AddTex(LAllowedFeels, 'feel_ritard');
      if AProfile.TimbreFamily = atfRockGuitar then
        AddTex(LAllowedFeels, 'feel_doubletime');
      LTempoGain := 0.65;
    end
    else
    begin
      if AProfile.Valid and (AProfile.SubBeatDrive01 >= 0.35) then
        AddTex(LAllowedFeels, 'feel_doubletime');
      LTempoGain := 0.25;
    end;
    LMinScaleBound := 0.90;
    LMaxScaleBound := 1.09;
  end;

  LAllowFinalRitard := HasTex(LAllowedFeels, 'feel_ritard');
  LNonRitardFeels := nil;
  for I := 0 to High(LAllowedFeels) do
    if LAllowedFeels[I] <> 'feel_ritard' then
      AddTex(LNonRitardFeels, LAllowedFeels[I]);
  if Length(LNonRitardFeels) = 0 then
    AddTex(LNonRitardFeels, 'feel_steady');

  for X := 0 to LBars - 1 do
    if LPinFeel[X] <> '' then
      AddTex(LAllowedFeels, LPinFeel[X]);

  // Populate Pass 3 (fx_space) weights, allowed domain, and dominant hub LDomFx
  LDomFx := pfxWarmRoom;
  if LUseFxCorpus then
  begin
    LDomFxW := -1.0;
    for LFxTmp := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
      if ALearned.FxWeights[Ord(LFxTmp)] > LDomFxW then
      begin
        LDomFxW := ALearned.FxWeights[Ord(LFxTmp)];
        LDomFx := LFxTmp;
      end;
    if LDomFxW < 0.0 then LDomFxW := 0.0;
    LMinFxThresh := IfThen(LDomFxW >= 0.50, 0.10, 0.06);
    for LFxTmp := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
    begin
      LFxW[LFxTmp] := Max(1, Round(Power(Max(0.0, ALearned.FxWeights[Ord(LFxTmp)]), 0.85) * 40.0));
      if (LFxTmp = LDomFx) or (ALearned.FxWeights[Ord(LFxTmp)] >= LMinFxThresh) then
        AddTex(LAllowedFx, CFxSpaceTokens[LFxTmp]);
    end;
    if Length(LAllowedFx) = 0 then
      AddTex(LAllowedFx, CFxSpaceTokens[LDomFx]);
  end
  else if AProfile.Valid then
  begin
    { Universal physical acoustic prior fallback (legacy .pysg or unlearned corpus) }
    LCleanSpace := Clamp01(1.0 - Max(Clamp01(AProfile.GuitarFuzz01) * 1.65,
      Max(0.0, Clamp01(AProfile.Grit01) - 0.38) * 1.45));
    LSpace := Clamp01(Max(AProfile.SpaceTail01, AProfile.MidSpaceTail01));
    LMidW := Clamp01(Max(AProfile.MidStereoWidth01, AProfile.StereoWidth01 * 0.75));

    LFxW[pfxKeyBloom] := 1 + Round((Clamp01(AProfile.KeyDownBloom01) * 28.0 + LSpace * 8.0) * LCleanSpace);
    LFxW[pfxDubEcho] := 1 + Round(Clamp01(AProfile.EchoStrength01) * 32.0 * (0.40 + 0.60 * LCleanSpace));
    LFxW[pfxWideChorus] := 1 + Round((Clamp01(AProfile.ModulationDepth01) * 24.0 + LMidW * 12.0) * LCleanSpace);
    LFxW[pfxCavernWash] := 1 + Round((LSpace * 22.0 + IfThen(AProfile.DrumPresence01 < 0.25, 10.0, 0.0)) * LCleanSpace);
    if AProfile.DrumPresence01 >= 0.30 then
      LFxW[pfxGatedHall] := 1 + Round((1.0 - LCleanSpace) * 20.0 + Clamp01(AProfile.DrumPresence01) * 12.0 + Clamp01(AProfile.Punch01) * 6.0)
    else
      LFxW[pfxGatedHall] := 1;
    LFxW[pfxDryIntimate] := 1 + Round((1.0 - LSpace * LCleanSpace) * 18.0 + (1.0 - Clamp01(AProfile.EchoStrength01)) * 6.0);
    LFxW[pfxWarmRoom] := 6 + Round(Max(0.0, 1.0 - Abs(LSpace * LCleanSpace - 0.40) * 1.2) * 12.0);

    AddTex(LAllowedFx, 'fx_warm_room');
    if (LSpace * LCleanSpace < 0.42) or (LCleanSpace < 0.45) then
      AddTex(LAllowedFx, 'fx_dry_intimate');
    if (AProfile.KeyDownBloom01 * LCleanSpace >= 0.18) or
       ((LSpace * LCleanSpace >= 0.50) and (AProfile.Grit01 < 0.36)) then
      AddTex(LAllowedFx, 'fx_key_bloom');
    if AProfile.EchoStrength01 >= 0.22 then
      AddTex(LAllowedFx, 'fx_dub_echo');
    if (AProfile.ModulationDepth01 * LCleanSpace >= 0.20) or
       ((LMidW * LCleanSpace >= 0.52) and (AProfile.Grit01 < 0.38)) then
      AddTex(LAllowedFx, 'fx_wide_chorus');
    if LSpace * LCleanSpace >= 0.55 then
      AddTex(LAllowedFx, 'fx_cavern_wash');
    if (AProfile.DrumPresence01 >= 0.35) and
       ((LCleanSpace < 0.55) or ((AProfile.Punch01 >= 0.52) and (AProfile.Grit01 >= 0.35))) then
      AddTex(LAllowedFx, 'fx_gated_hall');

    LDomFxW := -1.0;
    for LFxTmp := Low(TProductionFxSpaceKind) to High(TProductionFxSpaceKind) do
      if HasTex(LAllowedFx, CFxSpaceTokens[LFxTmp]) and (LFxW[LFxTmp] > LDomFxW) then
      begin
        LDomFxW := LFxW[LFxTmp];
        LDomFx := LFxTmp;
      end;
  end
  else
  begin
    LFxW[pfxDryIntimate] := 8;
    LFxW[pfxWarmRoom] := 16;
    LFxW[pfxKeyBloom] := 6;
    LFxW[pfxDubEcho] := 3;
    LFxW[pfxWideChorus] := 6;
    LFxW[pfxCavernWash] := 4;
    LFxW[pfxGatedHall] := 3;
    AddTex(LAllowedFx, 'fx_dry_intimate');
    AddTex(LAllowedFx, 'fx_warm_room');
    AddTex(LAllowedFx, 'fx_key_bloom');
    AddTex(LAllowedFx, 'fx_wide_chorus');
    AddTex(LAllowedFx, 'fx_cavern_wash');
    LDomFx := pfxWarmRoom;
  end;

  for X := 0 to LBars - 1 do
    if LPinFx[X] <> '' then
      AddTex(LAllowedFx, LPinFx[X]);

  // Populate Pass 4 (drum_phrase) weights from profile + learned drum presence
  if AProfile.Valid and (AProfile.DrumPresence01 < 0.20) then
  begin
    LDrumW[dprSparse] := 24;
    LDrumW[dprPocketA] := 8;
    LDrumW[dprPocketB] := 5;
    LDrumW[dprDrive] := 2;
    LDrumW[dprFillLight] := 2;
    LDrumW[dprFillBig] := 1;
  end
  else
  begin
    LDrumW[dprSparse] := 6;
    LDrumW[dprPocketA] := 18;
    LDrumW[dprPocketB] := 14;
    LDrumW[dprDrive] := 10 + Round(Clamp01(AProfile.SubBeatDrive01) * 8.0);
    LDrumW[dprFillLight] := 6;
    LDrumW[dprFillBig] := 4;
  end;

  // Populate Pass 5 (groove_pattern) domain & weights from mined ALearned.DrumPatterns
  LCorePatCount := 0;
  LFillPatCount := 0;
  for I := 0 to High(LCorePatMap) do
  begin
    LCorePatMap[I] := -1;
    LFillPatMap[I] := -1;
  end;
  LAllowedGrooves := nil;
  LNonFillGrooves := nil;

  if LUsePatterns then
  begin
    for I := 0 to High(ALearned.DrumPatterns) do
    begin
      if ALearned.DrumPatterns[I].IsFill then
      begin
        if LFillPatCount < MaximumLearnedDrumPatterns then
        begin
          LFillPatMap[LFillPatCount] := I;
          LGrooveW[TProductionGroovePatternKind(Ord(pgkFill0) + LFillPatCount)] :=
            Max(4, Round(Max(0.10, ALearned.DrumPatterns[I].Weight) * 32.0));
          Inc(LFillPatCount);
        end;
      end
      else
      begin
        if LCorePatCount < MaximumLearnedDrumPatterns then
        begin
          LCorePatMap[LCorePatCount] := I;
          LGrooveW[TProductionGroovePatternKind(Ord(pgkCore0) + LCorePatCount)] :=
            Max(4, Round(Max(0.10, ALearned.DrumPatterns[I].Weight) * 44.0));
          Inc(LCorePatCount);
        end;
      end;
    end;
  end;

  LGrooveW[pgkSparse] := 6;
  AddTex(LAllowedGrooves, 'gp_sparse');
  AddTex(LNonFillGrooves, 'gp_sparse');
  if LCorePatCount > 0 then
  begin
    for I := 0 to LCorePatCount - 1 do
    begin
      AddTex(LAllowedGrooves, CGroovePatternTokens[TProductionGroovePatternKind(Ord(pgkCore0) + I)]);
      AddTex(LNonFillGrooves, CGroovePatternTokens[TProductionGroovePatternKind(Ord(pgkCore0) + I)]);
    end;
  end
  else
  begin
    LGrooveW[pgkAuto] := 20;
    AddTex(LAllowedGrooves, 'gp_auto');
    AddTex(LNonFillGrooves, 'gp_auto');
  end;
  for I := 0 to LFillPatCount - 1 do
    AddTex(LAllowedGrooves, CGroovePatternTokens[TProductionGroovePatternKind(Ord(pgkFill0) + I)]);

  for X := 0 to LBars - 1 do
    if LPinGroove[X] <> '' then
    begin
      AddTex(LAllowedGrooves, LPinGroove[X]);
      if not (ParseGroovePatternToken(LPinGroove[X]) in [pgkFill0..pgkFill7]) then
        AddTex(LNonFillGrooves, LPinGroove[X]);
    end;

  // Populate Pass 6 (voicing_role) weights universally from grit/fuzz/pluck/space/polyphony
  if AProfile.Valid then
  begin
    LCleanSpace := Clamp01(1.0 - Max(Clamp01(AProfile.GuitarFuzz01) * 1.65,
      Max(0.0, Clamp01(AProfile.Grit01) - 0.30) * 1.55));
    LSpace := Clamp01(Max(AProfile.SpaceTail01, AProfile.MidSpaceTail01));
    LVoicW[pvrOpenTriad] := 3 + Round(LCleanSpace * 15.0 + Clamp01(AProfile.HarmonicPurity01) * 6.0);
    if LIsRock or (AProfile.GuitarFuzz01 >= 0.24) or (AProfile.Grit01 >= 0.42) then
    begin
      LVoicW[pvrPowerStack] := 2 + Round((1.0 - LCleanSpace) * 32.0 + Clamp01(AProfile.GuitarFuzz01) * 14.0);
      LVoicW[pvrPalmDyad] := 2 + Round((1.0 - LCleanSpace) * 16.0 + Clamp01(AProfile.SubBeatDrive01) * 10.0);
    end
    else
    begin
      LVoicW[pvrPowerStack] := 1;
      LVoicW[pvrPalmDyad] := 1;
    end;
    LVoicW[pvrShellSeventh] := 2 + Round(LCleanSpace * (19.0 * (0.45 + 0.55 * (1.0 - Clamp01(AProfile.Brightness01))) +
      Clamp01(ALearned.ChordExtensionRatio01) * 26.0));
    LVoicW[pvrArpRipple] := 1 + Round(LCleanSpace *
      (Clamp01(AProfile.Pluckiness01) * 16.0 +
       Clamp01(AProfile.SubBeatDrive01) * 8.0 *
       (1.0 - Clamp01((AProfile.AttackSoftness01 - 0.62) / 0.25))));
    LVoicW[pvrPedalDrone] := 3 + Round(LSpace * 14.0 + Clamp01(AProfile.GuitarFuzz01) * 12.0);
    if (AProfile.RhythmicRest01 >= 0.34) and (AProfile.Syncopation01 >= 0.45) then
      LVoicW[pvrOffbeatStab] := 2 + Round(Clamp01(AProfile.Syncopation01) * 14.0 + Clamp01(AProfile.RhythmicRest01) * 14.0)
    else
      LVoicW[pvrOffbeatStab] := 1;
  end
  else
  begin
    LVoicW[pvrOpenTriad] := 14;
    LVoicW[pvrPowerStack] := 6;
    LVoicW[pvrPalmDyad] := 4;
    LVoicW[pvrShellSeventh] := 10;
    LVoicW[pvrArpRipple] := 8;
    LVoicW[pvrPedalDrone] := 6;
    LVoicW[pvrOffbeatStab] := 3;
  end;

  LOpts := DefaultGraphSolveOptions;
  LOpts.MaxBacktracks := 2048;

  { Layer 1: Solve coarse Macro Section / Form WFC Graph (4-bar phrase blocks)
    ABOVE Layer 2 so complete songs maintain explicit Opening -> Theme A ->
    Contrast B / Break -> Theme A Return -> Outro form with correct vendor/wfc
    directionality (gdWest = next block X+1, gdEast = previous block X-1).
    Phase F1-F2: feed measured ALearned.FormTendencies into section weights and
    flexible contrast placement before collapse, retiring rigid interior locks
    when measured form evidence is present and labeling fallbacks honestly. }
  LHasMeasuredForm := LUseCorpus and ALearned.FormTendencies.Valid and
    (ALearned.FormTendencies.ObservedBars >= 8);
  if LHasMeasuredForm then
  begin
    Result.FormOrigin := 'measured_tendencies';
    Result.FormTendenciesSummary := Format(
      'bars=%d trans=%d open_sparse=%.2f cadence=%.1f drop=%.2f lift=%.2f spread=%.2f chord_chg=%.2f',
      [ALearned.FormTendencies.ObservedBars,
       ALearned.FormTendencies.ObservedTransitions,
       ALearned.FormTendencies.OpeningSparsity01,
       ALearned.FormTendencies.ContrastCadenceBars,
       ALearned.FormTendencies.DropRate01,
       ALearned.FormTendencies.LiftRate01,
       ALearned.FormTendencies.DynamicSpread01,
       ALearned.FormTendencies.ChordChangeRate01]);
  end
  else
  begin
    Result.FormOrigin := 'authored_fallback';
    Result.FormTendenciesSummary := 'none (authored fallback)';
  end;

  LSectionCount := Max(1, (LBars + 3) div 4);
  SetLength(LSectionBlocks, LSectionCount);
  for X := 0 to LSectionCount - 1 do
    LSectionBlocks[X] := pskThemeA;
  if LSectionCount >= 2 then
  begin
    if LHasMeasuredForm then
    begin
      if ALearned.FormTendencies.OpeningSparsity01 >= 0.40 then
        LSecIntroW := 14 + Round(Clamp01(ALearned.FormTendencies.OpeningSparsity01) * 28.0)
      else
        LSecIntroW := Max(5, 16 - Round((0.40 - Clamp01(ALearned.FormTendencies.OpeningSparsity01)) * 24.0));
      LSecThemeAW := 26;
      LSecThemeAVarW := 18 + Round(Clamp01(ALearned.FormTendencies.ChordChangeRate01) * 14.0);
      LSecContrastBW := 18 + Round(Clamp01(ALearned.FormTendencies.DynamicSpread01) * 16.0 +
        Clamp01(ALearned.FormTendencies.LiftRate01) * 12.0);
      if LSectionCount >= 5 then
        LSecBreakW := Max(6, 8 + Round(Clamp01(ALearned.FormTendencies.DropRate01) * 24.0))
      else
        LSecBreakW := Max(4, 4 + Round(Clamp01(ALearned.FormTendencies.DropRate01) * 12.0));
      LSecOutroW := 16;
    end
    else
    begin
      LSecIntroW := IfThen(LSectionCount >= 4, 18, 8);
      LSecThemeAW := 26;
      LSecThemeAVarW := 22;
      LSecContrastBW := 24;
      LSecBreakW := IfThen(LSectionCount >= 5, 12, 5);
      LSecOutroW := 16;
    end;

    LSecSolveOk := False;
    for LAttempt := 0 to 1 do
    begin
      LGraph := TGraph.Create;
      try
        LGraph.Seed := ASeed xor Cardinal($51EC0001 + LAttempt * 97);
        LGraph.Reshape(LSectionCount, 1, 1);
        LGraph.SetWrapAxes(False, False, False);
        LGraph.CurrentPass := 'macro_section';
        LGraph.PassMode := gpmOverlay;
        { vendor/wfc 1D semantics: gdWest = allowed NEXT block, gdEast = allowed PREV block }
        LGraph.AddValue('sec_intro', LSecIntroW)
          .NewRule([gdWest], ['sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b'])
          .NewRule([gdEast], ['sec_intro']);
        LGraph.AddValue('sec_theme_a', LSecThemeAW)
          .NewRule([gdWest], ['sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break', 'sec_outro'])
          .NewRule([gdEast], ['sec_intro', 'sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break']);
        LGraph.AddValue('sec_theme_a_var', LSecThemeAVarW)
          .NewRule([gdWest], ['sec_contrast_b', 'sec_break', 'sec_theme_a', 'sec_outro'])
          .NewRule([gdEast], ['sec_intro', 'sec_theme_a', 'sec_contrast_b', 'sec_break']);
        LGraph.AddValue('sec_contrast_b', LSecContrastBW)
          .NewRule([gdWest], ['sec_contrast_b', 'sec_theme_a', 'sec_theme_a_var', 'sec_break', 'sec_outro'])
          .NewRule([gdEast], ['sec_intro', 'sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break']);
        LGraph.AddValue('sec_break', LSecBreakW)
          .NewRule([gdWest], ['sec_contrast_b', 'sec_theme_a', 'sec_theme_a_var', 'sec_outro'])
          .NewRule([gdEast], ['sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b']);
        LGraph.AddValue('sec_outro', LSecOutroW)
          .NewRule([gdWest], ['sec_outro'])
          .NewRule([gdEast], ['sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break', 'sec_outro']);

        if (LAttempt = 0) and (LSectionCount >= 4) then
        begin
          { Keep interior blocks free of premature sec_outro }
          for X := 1 to LSectionCount - 2 do
            LGraph.SetAllowedValues(X, 0, 0,
              ['sec_theme_a', 'sec_theme_a_var', 'sec_contrast_b', 'sec_break']);
          LGraph.SetAllowedValues(0, 0, 0, ['sec_intro', 'sec_theme_a']);
          if LHasMeasuredForm then
          begin
            { Feed measured opening sparsity into block 0 WFC cell weights while
              leaving both sec_intro and sec_theme_a legal. }
            SetLength(LSecCellW, 2);
            if ALearned.FormTendencies.OpeningSparsity01 >= 0.50 then
            begin
              LSecCellW[0] := MakeGraphValueWeight('sec_intro',
                28 + Round(Clamp01(ALearned.FormTendencies.OpeningSparsity01) * 24.0));
              LSecCellW[1] := MakeGraphValueWeight('sec_theme_a', 8);
            end
            else if ALearned.FormTendencies.OpeningSparsity01 < 0.25 then
            begin
              LSecCellW[0] := MakeGraphValueWeight('sec_intro', 8);
              LSecCellW[1] := MakeGraphValueWeight('sec_theme_a', 30);
            end
            else
            begin
              LSecCellW[0] := MakeGraphValueWeight('sec_intro', LSecIntroW);
              LSecCellW[1] := MakeGraphValueWeight('sec_theme_a', LSecThemeAW);
            end;
            LGraph.SetCellValueWeights(0, 0, 0, LSecCellW);

            { Retire rigid X=1 and fixed midpoint locks: let measured contrast
              cadence & seed choose where contrast lands while preserving a
              statement before contrast and a Theme A return before outro. }
            LGraph.SetAllowedValues(1, 0, 0, ['sec_theme_a', 'sec_theme_a_var']);
            if LSectionCount = 4 then
              LGraph.SetAllowedValues(2, 0, 0, ['sec_contrast_b', 'sec_theme_a_var', 'sec_break'])
            else
            begin
              LContrastBlock := Max(2, Min(LSectionCount - 3,
                Round(Max(4, ALearned.FormTendencies.ContrastCadenceBars) / 4.0)));
              if LSectionCount >= 6 then
                LContrastBlock := Max(2, Min(LSectionCount - 3,
                  LContrastBlock + (Integer((ASeed shr 2) mod 3) - 1)));
              LGraph.SetAllowedValues(LContrastBlock, 0, 0, ['sec_contrast_b', 'sec_break']);
              SetLength(LSecCellW, 2);
              LSecCellW[0] := MakeGraphValueWeight('sec_contrast_b', LSecContrastBW);
              LSecCellW[1] := MakeGraphValueWeight('sec_break', LSecBreakW);
              LGraph.SetCellValueWeights(LContrastBlock, 0, 0, LSecCellW);
              LGraph.SetAllowedValues(LSectionCount - 2, 0, 0, ['sec_theme_a_var', 'sec_theme_a']);
            end;
          end
          else
          begin
            LGraph.SetAllowedValues(1, 0, 0, ['sec_theme_a']);
            if LSectionCount = 4 then
              LGraph.SetAllowedValues(2, 0, 0, ['sec_contrast_b', 'sec_theme_a_var', 'sec_break'])
            else
            begin
              LGraph.SetAllowedValues(LSectionCount div 2, 0, 0, ['sec_contrast_b', 'sec_break']);
              LGraph.SetAllowedValues(LSectionCount - 2, 0, 0, ['sec_theme_a_var', 'sec_theme_a']);
            end;
          end;
          LGraph.SetAllowedValues(LSectionCount - 1, 0, 0, ['sec_outro']);
        end
        else if (LAttempt = 0) and (LSectionCount = 2) then
        begin
          { Short 8-bar excerpts hold a direct two-part Theme A statement/variation
            rather than spending half the excerpt in an intro or outro unless pinned. }
          LGraph.SetAllowedValues(0, 0, 0, ['sec_theme_a']);
          LGraph.SetAllowedValues(1, 0, 0, ['sec_theme_a', 'sec_theme_a_var']);
        end
        else if (LAttempt = 0) and (LSectionCount = 3) then
        begin
          LGraph.SetAllowedValues(0, 0, 0, ['sec_intro', 'sec_theme_a']);
          LGraph.SetAllowedValues(2, 0, 0, ['sec_outro', 'sec_theme_a_var', 'sec_contrast_b']);
        end;

        { Explicit operator/evolution section pins override default milestones }
        for X := 0 to LSectionCount - 1 do
          if (X <= High(LPinSection)) and (LPinSection[X] <> '') then
            LGraph.SetAllowedValues(X, 0, 0, [LPinSection[X]]);

        if LGraph.TrySolve(LOpts, LReport) then
        begin
          for X := 0 to LSectionCount - 1 do
            TryParseProductionSectionToken(LGraph.PassGraph[0].Entry[X, 0, 0].Value, LSectionBlocks[X]);
          LSecSolveOk := True;
          Break;
        end;
      finally
        LGraph.Free;
      end;
    end;
    if not LSecSolveOk then
      for X := 0 to LSectionCount - 1 do
        if (X <= High(LPinSection)) and (LPinSection[X] <> '') then
          TryParseProductionSectionToken(LPinSection[X], LSectionBlocks[X]);
  end;

  LSolved := False;
  LPass0 := nil;
  LPass1 := nil;
  LPass2 := nil;
  LPass3 := nil;
  LPass4 := nil;
  LPass5 := nil;
  LPass6 := nil;
  for LAttempt := 0 to 7 do
  begin
    LGraph := BuildGraph(
      {$IFDEF PAS2JS}
      Cardinal((Int64(Result.Seed) + Int64(LAttempt) * 7919) mod Int64(4294967296)),
      {$ELSE}
      Cardinal((QWord(Result.Seed) + QWord(Cardinal(LAttempt)) * 7919) and $FFFFFFFF),
      {$ENDIF}
      (LAttempt < 3) and (not LHasNonSeamPins) and (not LUseCorpus),
      (LAttempt < 3) and (not LHasNonSeamPins) and LUseCorpus,
      LAttempt >= 4,
      (LAttempt >= 6) or ((LAttempt >= 4) and (not (LUseCorpus and ALearned.HasGrooveTrans))));
    try
      if LGraph.TrySolve(LOpts, LReport) then
      begin
        SetLength(LPass0, LBars);
        SetLength(LPass1, LBars);
        SetLength(LPass2, LBars);
        SetLength(LPass3, LBars);
        SetLength(LPass4, LBars);
        SetLength(LPass5, LBars);
        SetLength(LPass6, LBars);
        for X := 0 to LBars - 1 do
        begin
          LPass0[X] := LGraph.PassGraph[0].Entry[X, 0, 0].Value;
          LPass1[X] := LGraph.PassGraph[1].Entry[X, 0, 0].Value;
          LPass2[X] := LGraph.PassGraph[2].Entry[X, 0, 0].Value;
          LPass3[X] := LGraph.PassGraph[3].Entry[X, 0, 0].Value;
          LPass4[X] := LGraph.PassGraph[4].Entry[X, 0, 0].Value;
          LPass5[X] := DecodeGrooveTransitionToken(LGraph.PassGraph[5].Entry[X, 0, 0].Value);
          LPass6[X] := LGraph.PassGraph[6].Entry[X, 0, 0].Value;
        end;
        LSolved := True;
        Result.RelaxedRulesUsed := (LAttempt >= 4);
        Break;
      end;
    finally
      LGraph.Free;
    end;
  end;

  { Smooth isolated single-bar unpinned arc, texture, fx_space and voicing
    islands while preserving cross-pass arc_drop safety and explicit bar pins. }
  if LSolved and (LBars >= 3) then
    SmoothUnpinnedArcAndTextureIslands;
  if LSolved then LSolved := ResolveVoicingRuns;

  { Lock unpinned tempo feels into coherent 4-bar musical sections (eliminating
    drunk 1-bar tempo whiplash and mid-song ritards) while preserving exact pins. }
  if LSolved then
    SolveSectionLockedFeels;

  SetLength(Result.Bars, LBars);
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LSeenTex[LTexTmp] := False;
  LPrevArc := '';
  LPrevFeel := '';
  LPrevFx := '';
  LPrevDrum := '';
  LPrevGroove := '';
  LPrevVoic := '';
  LPrevEndScale := 1.0;
  Result.ArcSummary := '';
  Result.TextureSummary := '';
  Result.SectionSummary := '';
  Result.FeelSummary := '';
  Result.FxSummary := '';
  Result.DrumPhraseSummary := '';
  Result.GroovePatternSummary := '';
  Result.CorePatternCount := LCorePatCount;
  Result.FillPatternCount := LFillPatCount;
  Result.UsedGrooveTransitions := LSolved and LUseCorpus and ALearned.HasGrooveTrans and (LAttempt < 6);
  Result.GrooveTransRelaxed := LSolved and LUseCorpus and ALearned.HasGrooveTrans and (LAttempt >= 6);
  Result.VoicingSummary := '';
  Result.MinTempoScale := 1.0;
  Result.MaxTempoScale := 1.0;
  LPrevSec := '';
  if AProfile.Valid then
    LPumpBase := Max(Clamp01(AProfile.SidechainPump01), Clamp01(ALearned.SidechainPump01))
  else
    LPumpBase := Clamp01(ALearned.SidechainPump01);

  for X := 0 to LBars - 1 do
  begin
    Result.Bars[X].BarIndex := X;
    Result.Bars[X].SectionBlockIdx := X div 4;
    Result.Bars[X].BarInSection := X mod 4;
    if Result.Bars[X].SectionBlockIdx <= High(LSectionBlocks) then
      Result.Bars[X].Section := LSectionBlocks[Result.Bars[X].SectionBlockIdx]
    else
      Result.Bars[X].Section := pskThemeA;
    Result.Bars[X].SectionToken := CSectionTokens[Result.Bars[X].Section];
    case Result.Bars[X].Section of
      pskThemeA, pskThemeAVar: Result.Bars[X].SectionMotifSlot := 0;
      pskContrastB: Result.Bars[X].SectionMotifSlot := 1;
    else
      Result.Bars[X].SectionMotifSlot := -1;
    end;
    Result.Bars[X].Pinned := LIsPinned[X];
    if LSolved then
    begin
      Result.Bars[X].Arc := ParseArcToken(LPass0[X]);
      Result.Bars[X].Texture := ParseTextureToken(LPass1[X]);
      Result.Bars[X].Feel := ParseFeelToken(LPass2[X]);
      Result.Bars[X].FxSpace := ParseFxSpaceToken(LPass3[X]);
      Result.Bars[X].DrumPhrase := ParseDrumPhraseToken(LPass4[X]);
      Result.Bars[X].GroovePattern := ParseGroovePatternToken(LPass5[X]);
      Result.Bars[X].Voicing := ParseVoicingToken(LPass6[X]);
    end
    else
    begin
      if LPinArc[X] <> '' then Result.Bars[X].Arc := ParseArcToken(LPinArc[X])
      else Result.Bars[X].Arc := LDomArc;
      if LPinTex[X] <> '' then Result.Bars[X].Texture := ParseTextureToken(LPinTex[X])
      else Result.Bars[X].Texture := ptkWarmPocket;
      if LPinFeel[X] <> '' then Result.Bars[X].Feel := ParseFeelToken(LPinFeel[X])
      else Result.Bars[X].Feel := pfkSteady;
      if LPinFx[X] <> '' then Result.Bars[X].FxSpace := ParseFxSpaceToken(LPinFx[X])
      else Result.Bars[X].FxSpace := LDomFx;
      if LPinDrum[X] <> '' then Result.Bars[X].DrumPhrase := ParseDrumPhraseToken(LPinDrum[X])
      else Result.Bars[X].DrumPhrase := dprPocketA;
      if LPinGroove[X] <> '' then Result.Bars[X].GroovePattern := ParseGroovePatternToken(LPinGroove[X])
      else if LCorePatCount > 0 then Result.Bars[X].GroovePattern := pgkCore0
      else Result.Bars[X].GroovePattern := pgkAuto;
      if LPinVoic[X] <> '' then Result.Bars[X].Voicing := ParseVoicingToken(LPinVoic[X])
      else Result.Bars[X].Voicing := pvrOpenTriad;
    end;
    Result.Bars[X].DrumPhraseToken := CDrumPhraseTokens[Result.Bars[X].DrumPhrase];
    Result.Bars[X].GroovePatternToken := CGroovePatternTokens[Result.Bars[X].GroovePattern];
    Result.Bars[X].GroovePatternIndex := ResolveGroovePatternIndex(Result.Bars[X].GroovePattern);
    Result.Bars[X].VoicingToken := CVoicingTokens[Result.Bars[X].Voicing];
    if X < Length(LBeforeVoicingSolve) then
      Result.Bars[X].DisplacedVoicingToken := LBeforeVoicingSolve[X];
    Result.Bars[X].VoicingPinConflict := (LPinVoic[X] <> '') and
      not ProductionVoicingFits(Result.Bars[X].Voicing, Result.Bars[X].Arc, Result.Bars[X].Texture);
    with Result.Bars[X] do
      MeasuredKitOnly := AProfile.Valid and (AProfile.DrumPresence01 < 0.20) and
        ALearned.Valid and ALearned.HasLearnedGroove and (GroovePatternIndex >= 0) and
        (GroovePatternIndex < Length(ALearned.DrumPatterns)) and
        (ALearned.DrumPatterns[GroovePatternIndex].HitCount > 0);
    PopulateBarParameters(Result.Bars[X], AProfile, LTempoGain, LMinScaleBound,
      LMaxScaleBound, LPrevEndScale, LPinFeel[X] <> '');
    { Also incorporate blended corpus rhythm/meter DNA when a saved style prior supplies it }
    if ALearned.Valid and ALearned.HasBeatPhase then
    begin
      if not AProfile.Valid then
      begin
        Result.Bars[X].PulseSubdivision := ALearned.LearnedPulseSubdiv;
        Result.Bars[X].MeterNumerator := Max(2, Min(7, ALearned.LearnedMeterNumerator));
        Result.Bars[X].TripletFeel01 := Clamp01(ALearned.LearnedTripletFeel01);
        Result.Bars[X].Syncopation01 := Clamp01(ALearned.LearnedSyncopation01);
        Result.Bars[X].GallopFeel01 := Clamp01(ALearned.LearnedGallopFeel01);
        Result.Bars[X].RhythmicRest01 := Clamp01(ALearned.LearnedRhythmicRest01);
      end
      else
      begin
        Result.Bars[X].TripletFeel01 := Max(Result.Bars[X].TripletFeel01, 0.70 * Clamp01(ALearned.LearnedTripletFeel01));
        Result.Bars[X].Syncopation01 := Max(Result.Bars[X].Syncopation01, 0.70 * Clamp01(ALearned.LearnedSyncopation01));
        Result.Bars[X].GallopFeel01 := Max(Result.Bars[X].GallopFeel01, 0.70 * Clamp01(ALearned.LearnedGallopFeel01));
        Result.Bars[X].RhythmicRest01 := Max(Result.Bars[X].RhythmicRest01, 0.70 * Clamp01(ALearned.LearnedRhythmicRest01));
      end;
    end;
    PopulateBarFxSendParameters(Result.Bars[X], AProfile);
    if Result.Bars[X].Arc in [pakIntro, pakDrop, pakResolve] then
      Result.Bars[X].SidechainPump01 := LPumpBase * 0.25
    else
      Result.Bars[X].SidechainPump01 := LPumpBase;
    LPrevEndScale := Result.Bars[X].TempoScaleEnd;
  end;

  { Fallback deterministic phrase-aware drum role assignment ONLY if WFC failed to solve. }
  if not LSolved then
    AssignBarDrumPhraseRoles(Result.Bars);

  { Smooth pre-boundary tempo transition ramps: keep bars 0..2 of a feel section
    rock-solid in pocket, and glide the turnaround bar Bar[X-1] smoothly into a
    differing unpinned feel section Bar[X] so beat 1 never hits an instant BPM cliff. }
  for X := 1 to LBars - 1 do
  begin
    if (LPinFeel[X - 1] <> '') or (LPinFeel[X] <> '') then Continue;
    if (Result.Bars[X - 1].Feel = pfkRitard) or (Result.Bars[X].Feel = pfkRitard) then Continue;
    if Abs(Result.Bars[X].TempoScaleStart - Result.Bars[X - 1].TempoScaleEnd) > 0.004 then
      Result.Bars[X - 1].TempoScaleEnd := Result.Bars[X].TempoScaleStart;
  end;

  for X := 0 to LBars - 1 do
  begin
    LBarMinS := Min(Result.Bars[X].TempoScaleStart, Result.Bars[X].TempoScaleEnd);
    LBarMaxS := Max(Result.Bars[X].TempoScaleStart, Result.Bars[X].TempoScaleEnd);
    if X = 0 then
    begin
      Result.MinTempoScale := LBarMinS;
      Result.MaxTempoScale := LBarMaxS;
    end
    else
    begin
      if LBarMinS < Result.MinTempoScale then Result.MinTempoScale := LBarMinS;
      if LBarMaxS > Result.MaxTempoScale then Result.MaxTempoScale := LBarMaxS;
    end;

    if Result.Bars[X].SectionToken <> LPrevSec then
    begin
      if Result.SectionSummary <> '' then Result.SectionSummary := Result.SectionSummary + ' -> ';
      Result.SectionSummary := Result.SectionSummary + Copy(Result.Bars[X].SectionToken, 5, 32);
      LPrevSec := Result.Bars[X].SectionToken;
    end;
    if Result.Bars[X].ArcToken <> LPrevArc then
    begin
      if Result.ArcSummary <> '' then Result.ArcSummary := Result.ArcSummary + ' -> ';
      Result.ArcSummary := Result.ArcSummary + Copy(Result.Bars[X].ArcToken, 5, 32);
      LPrevArc := Result.Bars[X].ArcToken;
    end;
    if not LSeenTex[Result.Bars[X].Texture] then
    begin
      LSeenTex[Result.Bars[X].Texture] := True;
      if Result.TextureSummary <> '' then Result.TextureSummary := Result.TextureSummary + ', ';
      Result.TextureSummary := Result.TextureSummary + Copy(Result.Bars[X].TextureToken, 5, 32);
    end;
    if Result.Bars[X].FeelToken <> LPrevFeel then
    begin
      if Result.FeelSummary <> '' then Result.FeelSummary := Result.FeelSummary + ' -> ';
      Result.FeelSummary := Result.FeelSummary + Copy(Result.Bars[X].FeelToken, 6, 32);
      LPrevFeel := Result.Bars[X].FeelToken;
    end;
    if Result.Bars[X].FxSpaceToken <> LPrevFx then
    begin
      if Result.FxSummary <> '' then Result.FxSummary := Result.FxSummary + ' -> ';
      Result.FxSummary := Result.FxSummary + Copy(Result.Bars[X].FxSpaceToken, 4, 32);
      LPrevFx := Result.Bars[X].FxSpaceToken;
    end;
    if Result.Bars[X].DrumPhraseToken <> LPrevDrum then
    begin
      if Result.DrumPhraseSummary <> '' then Result.DrumPhraseSummary := Result.DrumPhraseSummary + ' -> ';
      Result.DrumPhraseSummary := Result.DrumPhraseSummary + Copy(Result.Bars[X].DrumPhraseToken, 6, 32);
      LPrevDrum := Result.Bars[X].DrumPhraseToken;
    end;
    if Result.Bars[X].GroovePatternToken <> LPrevGroove then
    begin
      if Result.GroovePatternSummary <> '' then Result.GroovePatternSummary := Result.GroovePatternSummary + ' -> ';
      Result.GroovePatternSummary := Result.GroovePatternSummary + Copy(Result.Bars[X].GroovePatternToken, 4, 32);
      LPrevGroove := Result.Bars[X].GroovePatternToken;
    end;
    if Result.Bars[X].VoicingToken <> LPrevVoic then
    begin
      if Result.VoicingSummary <> '' then Result.VoicingSummary := Result.VoicingSummary + ' -> ';
      Result.VoicingSummary := Result.VoicingSummary + Copy(Result.Bars[X].VoicingToken, 6, 32);
      LPrevVoic := Result.Bars[X].VoicingToken;
    end;
  end;

  Result.HasTempoVariation := (Result.MaxTempoScale - Result.MinTempoScale) >= 0.015;
  Result.Solved := LSolved;
  Result.Enabled := True;
end;

procedure SolveLinkedOrchestrationPasses(var APlan: TProductionPlan;
  const APins: TProductionBarPins;
  const AOrch: TProductionOrchestrationConfig);
var
  LBars, LUnitBars, LUnits, U, X, X0, X1, I, J, K, A, N, LAttempt: Integer;
  LPinBass, LPinHarm, LPinLead, LPinPerc: array of String;
  LDefBass, LDefHarm, LDefLead, LDefPerc: String;
  LBassPool, LHarmPool, LLeadPool, LPercPool: TGraphValues;
  LBassW, LHarmW, LLeadW, LPercW: array of Integer;
  LCompat, LNeighbors, LPrevNeighbors: TGraphValues;
  LCellW: TGraphValueWeights;
  G: TGraph;
  LOpts: TGraphSolveOptions;
  LRep: TGraphSolveReport;
  LUnitBass, LUnitHarm, LUnitLead, LUnitPerc: array of String;
  LSolvedOrch, LRelax, LHasIntraPin: Boolean;
  LKit: TPercussionCharacter;
  LAux: TOrchestrationAuxKind;
  LScore, LVal: Double;
  LVIdx1, LVIdx2: Integer;
  LPrevB, LPrevH, LPrevL, LPrevP: String;
  LSeenVoices: TGraphValues;
  LMaxBassW, LMaxHarmW, LMaxLeadW, LMaxKitW: Double;
  LBassFloor, LHarmFloor, LLeadFloor, LKitFloor: Double;
  LTargetUnit: Integer;
  LDrive01, LSynthMix01, LFuzzAbove, LGritAbove, LSubSynthDamp: Double;
  LFilterCleanForRock, LFilterRockForSynth: Boolean;
  LCatRecipes: TInstrumentRecipes;

  function VoiceMixClass(const AId: String): TInstrumentMixClass;
  var
    Z: Integer;
  begin
    Result := imcElectricClean;
    for Z := 0 to High(LCatRecipes) do
      if LCatRecipes[Z].Id = AId then
        Exit(LCatRecipes[Z].MixClass);
  end;

  function HasVal(const AList: TGraphValues; const AItem: String): Boolean;
  var
    Z: Integer;
  begin
    for Z := 0 to High(AList) do
      if AList[Z] = AItem then Exit(True);
    Result := False;
  end;

  procedure PushVal(var AList: TGraphValues; const AItem: String);
  var
    Z: Integer;
  begin
    if (AItem = '') or HasVal(AList, AItem) then Exit;
    Z := Length(AList);
    SetLength(AList, Z + 1);
    AList[Z] := AItem;
  end;

  procedure PushCW(var AW: TGraphValueWeights; const AVal: String; const AWeight: Integer);
  var
    Z: Integer;
  begin
    Z := Length(AW);
    SetLength(AW, Z + 1);
    AW[Z].Value := AVal;
    AW[Z].Weight := Max(1, Min(200, AWeight));
  end;

  function SafeVoiceIndex(const AId: String): Integer;
  begin
    if AOrch.Corpus.Valid then
      Result := FindOrchestrationVoiceIndex(AOrch.Corpus, AId)
    else
      Result := -1;
  end;
begin
  LBars := Length(APlan.Bars);
  if LBars <= 0 then Exit;

  LDefBass := Trim(AOrch.DefaultBassId);
  if LDefBass = '' then LDefBass := 'sub-bass';
  LDefHarm := Trim(AOrch.DefaultHarmId);
  if LDefHarm = '' then LDefHarm := 'electric-piano';
  LDefLead := Trim(AOrch.DefaultLeadId);
  if LDefLead = '' then LDefLead := 'soft-lead';
  LDefPerc := OrchestrationPercToken(AOrch.DefaultKit, AOrch.DefaultAux);

  SetLength(LPinBass, LBars);
  SetLength(LPinHarm, LBars);
  SetLength(LPinLead, LBars);
  SetLength(LPinPerc, LBars);
  for X := 0 to LBars - 1 do
  begin
    LPinBass[X] := '';
    LPinHarm[X] := '';
    LPinLead[X] := '';
    LPinPerc[X] := '';
  end;
  for I := 0 to High(APins) do
  begin
    X := APins[I].BarIndex;
    if (X < 0) or (X >= LBars) then Continue;
    if Trim(APins[I].BassInstId) <> '' then LPinBass[X] := Trim(APins[I].BassInstId);
    if Trim(APins[I].HarmInstId) <> '' then LPinHarm[X] := Trim(APins[I].HarmInstId);
    if Trim(APins[I].LeadInstId) <> '' then LPinLead[X] := Trim(APins[I].LeadInstId);
    if Trim(APins[I].PercToken) <> '' then LPinPerc[X] := Trim(APins[I].PercToken);
  end;

  { Locked single-trio mode (or no orchestration corpus): populate bars deterministically
    while still honoring any explicit bar-level pins! }
  if (not AOrch.DynamicMode) or (not AOrch.Corpus.Valid) or (Length(AOrch.Corpus.Voices) = 0) then
  begin
    LSeenVoices := nil;
    for X := 0 to LBars - 1 do
    begin
      if LPinBass[X] <> '' then APlan.Bars[X].BassInstId := LPinBass[X] else APlan.Bars[X].BassInstId := LDefBass;
      if LPinHarm[X] <> '' then APlan.Bars[X].HarmInstId := LPinHarm[X] else APlan.Bars[X].HarmInstId := LDefHarm;
      if LPinLead[X] <> '' then APlan.Bars[X].LeadInstId := LPinLead[X] else APlan.Bars[X].LeadInstId := LDefLead;
      if LPinPerc[X] <> '' then APlan.Bars[X].PercToken := LPinPerc[X] else APlan.Bars[X].PercToken := LDefPerc;
      if not TryParseOrchestrationPercToken(APlan.Bars[X].PercToken, APlan.Bars[X].PercKit, APlan.Bars[X].AuxPerc) then
      begin
        APlan.Bars[X].PercKit := AOrch.DefaultKit;
        APlan.Bars[X].AuxPerc := AOrch.DefaultAux;
        APlan.Bars[X].PercToken := LDefPerc;
      end;
      if (LPinBass[X] <> '') or (LPinHarm[X] <> '') or (LPinLead[X] <> '') or (LPinPerc[X] <> '') then
        APlan.Bars[X].Pinned := True;
      PushVal(LSeenVoices, APlan.Bars[X].BassInstId);
      PushVal(LSeenVoices, APlan.Bars[X].HarmInstId);
      PushVal(LSeenVoices, APlan.Bars[X].LeadInstId);
    end;
    APlan.PassCount := WfcProductionOrchestratedPassCount;
    APlan.GraphShape := Format('%dx1 (11-pass WFC: arc->tex->feel->fx->drum->groove->voic + orch_bass->harm->lead->perc)', [LBars]);
    APlan.OrchestrationEnabled := True;
    APlan.OrchestrationSummary := Format('Locked trio: %s / %s / %s (%s)',
      [LDefBass, LDefHarm, LDefLead, LDefPerc]);
    APlan.OrchestrationVoicesSummary := '';
    for I := 0 to High(LSeenVoices) do
    begin
      if I > 0 then APlan.OrchestrationVoicesSummary := APlan.OrchestrationVoicesSummary + ', ';
      APlan.OrchestrationVoicesSummary := APlan.OrchestrationVoicesSummary + LSeenVoices[I];
    end;
    Exit;
  end;

  { Build active candidate pools for Passes 7..10 from TLearnedOrchestrationCorpus }
  N := Length(AOrch.Corpus.Voices);
  LBassPool := nil;
  LHarmPool := nil;
  LLeadPool := nil;
  LPercPool := nil;

  { Universal band cohesion: peak-relative admission keeps a single recording's
    real band identity stable (no 3.5% outlier bass/guitar/kit thrashing) while
    multi-style blends (e.g. 50/50 Rock + Lo-Fi) naturally admit both core bands
    and transition smoothly across 8-bar sections! }
  LMaxBassW := 0.0; LMaxHarmW := 0.0; LMaxLeadW := 0.0; LMaxKitW := 0.0;
  for I := 0 to N - 1 do
  begin
    if AOrch.Corpus.BassWeights[I] > LMaxBassW then LMaxBassW := AOrch.Corpus.BassWeights[I];
    if AOrch.Corpus.HarmWeights[I] > LMaxHarmW then LMaxHarmW := AOrch.Corpus.HarmWeights[I];
    if AOrch.Corpus.LeadWeights[I] > LMaxLeadW then LMaxLeadW := AOrch.Corpus.LeadWeights[I];
  end;
  for K := 0 to OrchestrationKitCount - 1 do
    if AOrch.Corpus.KitWeights[K] > LMaxKitW then LMaxKitW := AOrch.Corpus.KitWeights[K];

  LBassFloor := Max(0.14, LMaxBassW * 0.45);
  LHarmFloor := Max(0.12, LMaxHarmW * 0.40);
  LLeadFloor := Max(0.10, LMaxLeadW * 0.34);
  LKitFloor  := Max(0.16, LMaxKitW * 0.48);

  LDrive01 := 0.0;
  LSynthMix01 := 0.0;
  LFilterCleanForRock := False;
  LFilterRockForSynth := False;
  LCatRecipes := nil;
  if APlan.Profile.Valid then
  begin
    LFuzzAbove := Clamp01((APlan.Profile.GuitarFuzz01 - 0.04) / 0.16);
    LGritAbove := Clamp01((APlan.Profile.Grit01 - 0.16) / 0.26);
    LSubSynthDamp := Clamp01(1.0 -
      Clamp01((APlan.Profile.SubWeight01 - 0.50) / 0.22) * 0.85 *
      Clamp01((0.20 - APlan.Profile.GuitarFuzz01) / 0.09) -
      Clamp01((APlan.Profile.SubBeatDrive01 - 0.30) / 0.32) * 0.55 *
      Clamp01((0.22 - APlan.Profile.GuitarFuzz01) / 0.10));
    LDrive01 := Clamp01((0.62 * LFuzzAbove + 0.38 * LGritAbove) * LSubSynthDamp);
    LSynthMix01 := Clamp01(
      0.52 * Clamp01((APlan.Profile.SubWeight01 - 0.42) / 0.30) +
      0.34 * Clamp01((APlan.Profile.SubBeatDrive01 - 0.18) / 0.42) +
      0.14 * Clamp01((0.58 - APlan.Profile.HarmonicPurity01) / 0.35)) *
      Clamp01(1.0 - LDrive01 * 1.15);
    LFilterCleanForRock := (LDrive01 >= 0.55) and (APlan.Profile.Pluckiness01 < 0.35);
    LFilterRockForSynth := (LDrive01 < 0.22) and (APlan.Profile.GuitarFuzz01 < 0.16) and
      (LSynthMix01 >= 0.50);
    if LFilterCleanForRock or LFilterRockForSynth then
      LCatRecipes := BuiltInInstrumentRecipes;
  end;

  for I := 0 to N - 1 do
  begin
    if AOrch.Corpus.BassWeights[I] >= LBassFloor then
    begin
      if LFilterRockForSynth and (Length(LCatRecipes) > 0) and
         (VoiceMixClass(AOrch.Corpus.Voices[I].InstrumentId) = imcElectricDriven) then
        { Skip driven rock bass artifacts on sub-heavy electronic synth mixes }
      else
        PushVal(LBassPool, AOrch.Corpus.Voices[I].InstrumentId);
    end;
    if AOrch.Corpus.HarmWeights[I] >= LHarmFloor then
    begin
      if LFilterCleanForRock and (Length(LCatRecipes) > 0) and
         (VoiceMixClass(AOrch.Corpus.Voices[I].InstrumentId) in [imcAcousticNatural, imcElectricClean]) and
         (AOrch.Corpus.HarmWeights[I] < LMaxHarmW * 0.80) then
        { Skip low-weight acoustic/clean-bus artifacts on heavily driven electric mixes }
      else if LFilterRockForSynth and (Length(LCatRecipes) > 0) and
         (VoiceMixClass(AOrch.Corpus.Voices[I].InstrumentId) = imcElectricDriven) then
        { Skip driven rock guitar artifacts on sub-heavy electronic synth mixes }
      else
        PushVal(LHarmPool, AOrch.Corpus.Voices[I].InstrumentId);
    end;
    if AOrch.Corpus.LeadWeights[I] >= LLeadFloor then
    begin
      if LFilterCleanForRock and (Length(LCatRecipes) > 0) and
         (VoiceMixClass(AOrch.Corpus.Voices[I].InstrumentId) in [imcAcousticNatural, imcElectricClean]) and
         (AOrch.Corpus.LeadWeights[I] < LMaxLeadW * 0.80) then
        { Skip low-weight acoustic/clean-bus artifacts on heavily driven electric mixes }
      else if LFilterRockForSynth and (Length(LCatRecipes) > 0) and
         (VoiceMixClass(AOrch.Corpus.Voices[I].InstrumentId) = imcElectricDriven) then
        { Skip driven rock guitar artifacts on sub-heavy electronic synth mixes }
      else
        PushVal(LLeadPool, AOrch.Corpus.Voices[I].InstrumentId);
    end;
  end;
  if Length(LBassPool) = 0 then PushVal(LBassPool, LDefBass);
  if Length(LHarmPool) = 0 then PushVal(LHarmPool, LDefHarm);
  if Length(LLeadPool) = 0 then PushVal(LLeadPool, LDefLead);

  if AOrch.ForceKit then
  begin
    if AOrch.ForceAux then
      PushVal(LPercPool, OrchestrationPercToken(AOrch.DefaultKit, AOrch.DefaultAux))
    else
      for A := 0 to OrchestrationAuxCount - 1 do
        if (A = Ord(oakNone)) or (AOrch.Corpus.AuxWeights[A] >= 0.06) then
          PushVal(LPercPool, OrchestrationPercToken(AOrch.DefaultKit, TOrchestrationAuxKind(A)));
  end
  else
    for K := 0 to OrchestrationKitCount - 1 do
    begin
      if AOrch.Corpus.KitWeights[K] < LKitFloor then Continue;
      if AOrch.ForceAux then
        PushVal(LPercPool, OrchestrationPercToken(TPercussionCharacter(K), AOrch.DefaultAux))
      else
        for A := 0 to OrchestrationAuxCount - 1 do
          if (A = Ord(oakNone)) or (AOrch.Corpus.AuxWeights[A] >= 0.06) then
            PushVal(LPercPool, OrchestrationPercToken(TPercussionCharacter(K), TOrchestrationAuxKind(A)));
    end;
  if Length(LPercPool) = 0 then PushVal(LPercPool, LDefPerc);

  { Always admit explicitly pinned tokens & previous-chapter boundary tokens }
  for X := 0 to LBars - 1 do
  begin
    if LPinBass[X] <> '' then PushVal(LBassPool, LPinBass[X]);
    if LPinHarm[X] <> '' then PushVal(LHarmPool, LPinHarm[X]);
    if LPinLead[X] <> '' then PushVal(LLeadPool, LPinLead[X]);
    if LPinPerc[X] <> '' then PushVal(LPercPool, LPinPerc[X]);
  end;

  { Convex dominance-faithful weights so primary band voices anchor the track }
  SetLength(LBassW, Length(LBassPool));
  for I := 0 to High(LBassPool) do
  begin
    LVIdx1 := SafeVoiceIndex(LBassPool[I]);
    if (LVIdx1 >= 0) and (LMaxBassW > 1e-6) then
      LBassW[I] := Max(2, Round(Power(Max(0.0, AOrch.Corpus.BassWeights[LVIdx1]) / LMaxBassW, 1.65) * 90.0))
    else LBassW[I] := 6;
  end;
  SetLength(LHarmW, Length(LHarmPool));
  for I := 0 to High(LHarmPool) do
  begin
    LVIdx1 := SafeVoiceIndex(LHarmPool[I]);
    if (LVIdx1 >= 0) and (LMaxHarmW > 1e-6) then
      LHarmW[I] := Max(2, Round(Power(Max(0.0, AOrch.Corpus.HarmWeights[LVIdx1]) / LMaxHarmW, 1.65) * 90.0))
    else LHarmW[I] := 6;
  end;
  SetLength(LLeadW, Length(LLeadPool));
  for I := 0 to High(LLeadPool) do
  begin
    LVIdx1 := SafeVoiceIndex(LLeadPool[I]);
    if (LVIdx1 >= 0) and (LMaxLeadW > 1e-6) then
      LLeadW[I] := Max(2, Round(Power(Max(0.0, AOrch.Corpus.LeadWeights[LVIdx1]) / LMaxLeadW, 1.45) * 90.0))
    else LLeadW[I] := 6;
  end;
  SetLength(LPercW, Length(LPercPool));
  for I := 0 to High(LPercPool) do
  begin
    if TryParseOrchestrationPercToken(LPercPool[I], LKit, LAux) then
    begin
      LScore := Power(Max(0.05, AOrch.Corpus.KitWeights[Ord(LKit)]) / Max(0.05, LMaxKitW), 1.65) *
        Max(0.08, AOrch.Corpus.AuxWeights[Ord(LAux)]);
      LPercW[I] := Max(2, Round(LScore * 96.0));
    end
    else
      LPercW[I] := 6;
  end;

  { Section-coherent anti-jitter resolution: use 8-bar sections on tracks >= 16
    bars (4-bar on shorter tracks) unless distinct pins split inside a section }
  if LBars >= 16 then LTargetUnit := 8 else LTargetUnit := 4;
  LHasIntraPin := False;
  for U := 0 to ((LBars + LTargetUnit - 1) div LTargetUnit) - 1 do
  begin
    X0 := U * LTargetUnit;
    X1 := Min(LBars - 1, X0 + LTargetUnit - 1);
    LPrevB := ''; LPrevH := ''; LPrevL := ''; LPrevP := '';
    for X := X0 to X1 do
    begin
      if (LPinBass[X] <> '') then begin if (LPrevB <> '') and (LPrevB <> LPinBass[X]) then LHasIntraPin := True; LPrevB := LPinBass[X]; end;
      if (LPinHarm[X] <> '') then begin if (LPrevH <> '') and (LPrevH <> LPinHarm[X]) then LHasIntraPin := True; LPrevH := LPinHarm[X]; end;
      if (LPinLead[X] <> '') then begin if (LPrevL <> '') and (LPrevL <> LPinLead[X]) then LHasIntraPin := True; LPrevL := LPinLead[X]; end;
      if (LPinPerc[X] <> '') then begin if (LPrevP <> '') and (LPrevP <> LPinPerc[X]) then LHasIntraPin := True; LPrevP := LPinPerc[X]; end;
    end;
  end;
  if LHasIntraPin then
  begin
    LUnitBars := 1;
    LUnits := LBars;
  end
  else
  begin
    LUnitBars := LTargetUnit;
    LUnits := (LBars + LTargetUnit - 1) div LTargetUnit;
  end;

  LOpts := DefaultGraphSolveOptions;
  LOpts.MaxBacktracks := 1024;
  LSolvedOrch := False;
  LUnitBass := nil;
  LUnitHarm := nil;
  LUnitLead := nil;
  LUnitPerc := nil;

  for LAttempt := 0 to 5 do
  begin
    LRelax := (LAttempt >= 3);
    G := TGraph.Create;
    try
      G.Seed :=
        {$IFDEF PAS2JS}
        Cardinal((Int64(APlan.Seed) + 19319 + Int64(LAttempt) * 4099) mod Int64(4294967296));
        {$ELSE}
        Cardinal((QWord(APlan.Seed) + 19319 + QWord(Cardinal(LAttempt)) * 4099) and $FFFFFFFF);
        {$ENDIF}
      G.Reshape(LUnits, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.SetAxisNames('section', 'lane', 'depth');
      { ---- PASS 7 (0): orch_bass ---- }
      G.CurrentPass := 'orch_bass';
      G.PassMode := gpmOverlay;
      for I := 0 to High(LBassPool) do
      begin
        LNeighbors := nil;
        LPrevNeighbors := nil;
        LVIdx1 := SafeVoiceIndex(LBassPool[I]);
        if LRelax or (LVIdx1 < 0) then
        begin
          LNeighbors := Copy(LBassPool);
          LPrevNeighbors := Copy(LBassPool);
        end
        else
        begin
          for J := 0 to High(LBassPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LBassPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.BassTrans[LVIdx1 * N + LVIdx2] >= 0.015) then
              PushVal(LNeighbors, LBassPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.BassTrans[LVIdx2 * N + LVIdx1] >= 0.015) then
              PushVal(LPrevNeighbors, LBassPool[J]);
          end;
          if Length(LNeighbors) = 0 then LNeighbors := Copy(LBassPool);
          if Length(LPrevNeighbors) = 0 then LPrevNeighbors := Copy(LBassPool);
        end;
        G.AddValue(LBassPool[I], LBassW[I])
          .NewRule([gdWest], LNeighbors)
          .NewRule([gdEast], LPrevNeighbors);
      end;
      for U := 0 to LUnits - 1 do
      begin
        X0 := U * LUnitBars;
        X1 := Min(LBars - 1, X0 + LUnitBars - 1);
        LPrevB := '';
        for X := X0 to X1 do if LPinBass[X] <> '' then begin LPrevB := LPinBass[X]; Break; end;
        if LPrevB <> '' then
          G.SetAllowedValues(U, 0, 0, [LPrevB])
        else
        begin
          G.SetAllowedValues(U, 0, 0, LBassPool);
          if (U = 0) and (AOrch.PrevChapterBassId <> '') and HasVal(LBassPool, AOrch.PrevChapterBassId) then
          begin
            LCellW := nil;
            for I := 0 to High(LBassPool) do
              if LBassPool[I] = AOrch.PrevChapterBassId then PushCW(LCellW, LBassPool[I], LBassW[I] * 3)
              else PushCW(LCellW, LBassPool[I], LBassW[I]);
            G.SetCellValueWeights(U, 0, 0, LCellW);
          end;
        end;
      end;

      { ---- PASS 8 (1): orch_harmony (linked to orch_bass via BassHarmCooccur!) ---- }
      G.SwitchToPass('orch_harmony');
      G.PassMode := gpmOverlay;
      for I := 0 to High(LHarmPool) do
      begin
        LVIdx1 := SafeVoiceIndex(LHarmPool[I]);
        LCompat := nil;
        if (not LRelax) and (LVIdx1 >= 0) then
        begin
          for J := 0 to High(LBassPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LBassPool[J]);
            if (LVIdx2 < 0) or (AOrch.Corpus.BassHarmCooccur[LVIdx2 * N + LVIdx1] >= 0.08) then
              PushVal(LCompat, LBassPool[J]);
          end;
        end;
        if Length(LCompat) = 0 then LCompat := Copy(LBassPool);

        LNeighbors := nil;
        LPrevNeighbors := nil;
        if LRelax or (LVIdx1 < 0) then
        begin
          LNeighbors := Copy(LHarmPool);
          LPrevNeighbors := Copy(LHarmPool);
        end
        else
        begin
          for J := 0 to High(LHarmPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LHarmPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.HarmTrans[LVIdx1 * N + LVIdx2] >= 0.015) then
              PushVal(LNeighbors, LHarmPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.HarmTrans[LVIdx2 * N + LVIdx1] >= 0.015) then
              PushVal(LPrevNeighbors, LHarmPool[J]);
          end;
          if Length(LNeighbors) = 0 then LNeighbors := Copy(LHarmPool);
          if Length(LPrevNeighbors) = 0 then LPrevNeighbors := Copy(LHarmPool);
        end;
        G.AddValue(LHarmPool[I], LHarmW[I])
          .RequireFromPassAt('orch_bass', MakeGraphOffset(0, 0, 0), LCompat)
          .NewRule([gdWest], LNeighbors)
          .NewRule([gdEast], LPrevNeighbors);
      end;
      for U := 0 to LUnits - 1 do
      begin
        X0 := U * LUnitBars;
        X1 := Min(LBars - 1, X0 + LUnitBars - 1);
        LPrevH := '';
        for X := X0 to X1 do if LPinHarm[X] <> '' then begin LPrevH := LPinHarm[X]; Break; end;
        if LPrevH <> '' then
          G.SetAllowedValues(U, 0, 0, [LPrevH])
        else
          G.SetAllowedValues(U, 0, 0, LHarmPool);
      end;

      { ---- PASS 9 (2): orch_lead (linked to orch_harmony via HarmLeadCooccur + Arc!) ---- }
      G.SwitchToPass('orch_lead');
      G.PassMode := gpmOverlay;
      for I := 0 to High(LLeadPool) do
      begin
        LVIdx1 := SafeVoiceIndex(LLeadPool[I]);
        LCompat := nil;
        if (not LRelax) and (LVIdx1 >= 0) then
        begin
          for J := 0 to High(LHarmPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LHarmPool[J]);
            if (LVIdx2 < 0) or (AOrch.Corpus.HarmLeadCooccur[LVIdx2 * N + LVIdx1] >= 0.08) then
              PushVal(LCompat, LHarmPool[J]);
          end;
        end;
        if Length(LCompat) = 0 then LCompat := Copy(LHarmPool);

        LNeighbors := nil;
        LPrevNeighbors := nil;
        if LRelax or (LVIdx1 < 0) then
        begin
          LNeighbors := Copy(LLeadPool);
          LPrevNeighbors := Copy(LLeadPool);
        end
        else
        begin
          for J := 0 to High(LLeadPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LLeadPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.LeadTrans[LVIdx1 * N + LVIdx2] >= 0.015) then
              PushVal(LNeighbors, LLeadPool[J]);
            if (I = J) or (LVIdx2 < 0) or (AOrch.Corpus.LeadTrans[LVIdx2 * N + LVIdx1] >= 0.015) then
              PushVal(LPrevNeighbors, LLeadPool[J]);
          end;
          if Length(LNeighbors) = 0 then LNeighbors := Copy(LLeadPool);
          if Length(LPrevNeighbors) = 0 then LPrevNeighbors := Copy(LLeadPool);
        end;
        G.AddValue(LLeadPool[I], LLeadW[I])
          .RequireFromPassAt('orch_harmony', MakeGraphOffset(0, 0, 0), LCompat)
          .NewRule([gdWest], LNeighbors)
          .NewRule([gdEast], LPrevNeighbors);
      end;
      for U := 0 to LUnits - 1 do
      begin
        X0 := U * LUnitBars;
        X1 := Min(LBars - 1, X0 + LUnitBars - 1);
        LPrevL := '';
        for X := X0 to X1 do if LPinLead[X] <> '' then begin LPrevL := LPinLead[X]; Break; end;
        if LPrevL <> '' then
          G.SetAllowedValues(U, 0, 0, [LPrevL])
        else
        begin
          G.SetAllowedValues(U, 0, 0, LLeadPool);
          LCellW := nil;
          for I := 0 to High(LLeadPool) do
          begin
            LVIdx1 := SafeVoiceIndex(LLeadPool[I]);
            LScore := ToFloat64(LLeadW[I]);
            if LVIdx1 >= 0 then
            begin
              LVal := AOrch.Corpus.ArcLeadCooccur[Ord(APlan.Bars[X0].Arc) * N + LVIdx1];
              LScore := LScore * (0.45 + 1.8 * LVal);
            end;
            PushCW(LCellW, LLeadPool[I], Round(LScore));
          end;
          G.SetCellValueWeights(U, 0, 0, LCellW);
        end;
      end;

      { ---- PASS 10 (3): orch_perc (linked to orch_harmony + macro_arc + texture!) ---- }
      G.SwitchToPass('orch_perc');
      G.PassMode := gpmOverlay;
      for I := 0 to High(LPercPool) do
      begin
        if not TryParseOrchestrationPercToken(LPercPool[I], LKit, LAux) then
        begin
          LKit := AOrch.DefaultKit;
          LAux := oakNone;
        end;
        LCompat := nil;
        if not LRelax then
        begin
          for J := 0 to High(LHarmPool) do
          begin
            LVIdx2 := SafeVoiceIndex(LHarmPool[J]);
            if (LVIdx2 < 0) or (AOrch.Corpus.HarmKitCooccur[LVIdx2 * OrchestrationKitCount + Ord(LKit)] >= 0.08) then
              PushVal(LCompat, LHarmPool[J]);
          end;
        end;
        if Length(LCompat) = 0 then LCompat := Copy(LHarmPool);
        G.AddValue(LPercPool[I], LPercW[I])
          .RequireFromPassAt('orch_harmony', MakeGraphOffset(0, 0, 0), LCompat)
          .NewRule([gdWest, gdEast], LPercPool);
      end;
      for U := 0 to LUnits - 1 do
      begin
        X0 := U * LUnitBars;
        X1 := Min(LBars - 1, X0 + LUnitBars - 1);
        LPrevP := '';
        for X := X0 to X1 do if LPinPerc[X] <> '' then begin LPrevP := LPinPerc[X]; Break; end;
        if LPrevP <> '' then
          G.SetAllowedValues(U, 0, 0, [LPrevP])
        else
        begin
          G.SetAllowedValues(U, 0, 0, LPercPool);
          LCellW := nil;
          for I := 0 to High(LPercPool) do
          begin
            LScore := ToFloat64(LPercW[I]);
            if TryParseOrchestrationPercToken(LPercPool[I], LKit, LAux) then
            begin
              LVal := 0.55 * AOrch.Corpus.ArcAuxCooccur[Ord(APlan.Bars[X0].Arc), Ord(LAux)] +
                0.45 * AOrch.Corpus.TexAuxCooccur[Ord(APlan.Bars[X0].Texture), Ord(LAux)];
              if (LAux <> oakNone) and (APlan.Bars[X0].Arc in [pakPeak, pakLift]) then
                LVal := LVal * 1.45
              else if (LAux <> oakNone) and (APlan.Bars[X0].Arc in [pakIntro, pakDrop]) then
                LVal := LVal * 0.40;
              LScore := LScore * (0.30 + 2.2 * LVal);
            end;
            PushCW(LCellW, LPercPool[I], Round(LScore));
          end;
          G.SetCellValueWeights(U, 0, 0, LCellW);
        end;
      end;

      if G.TrySolve(LOpts, LRep) then
      begin
        SetLength(LUnitBass, LUnits);
        SetLength(LUnitHarm, LUnits);
        SetLength(LUnitLead, LUnits);
        SetLength(LUnitPerc, LUnits);
        for U := 0 to LUnits - 1 do
        begin
          LUnitBass[U] := G.PassGraph[0].Entry[U, 0, 0].Value;
          LUnitHarm[U] := G.PassGraph[1].Entry[U, 0, 0].Value;
          LUnitLead[U] := G.PassGraph[2].Entry[U, 0, 0].Value;
          LUnitPerc[U] := G.PassGraph[3].Entry[U, 0, 0].Value;
        end;
        LSolvedOrch := True;
        Break;
      end;
    finally
      G.Free;
    end;
  end;

  { Map solved phrase/bar orchestration units back onto APlan.Bars[] }
  LSeenVoices := nil;
  APlan.OrchestrationSummary := '';
  LPrevH := '';
  LPrevL := '';
  for X := 0 to LBars - 1 do
  begin
    U := Min(LUnits - 1, X div LUnitBars);
    if LSolvedOrch then
    begin
      APlan.Bars[X].BassInstId := LUnitBass[U];
      APlan.Bars[X].HarmInstId := LUnitHarm[U];
      APlan.Bars[X].LeadInstId := LUnitLead[U];
      APlan.Bars[X].PercToken := LUnitPerc[U];
    end
    else
    begin
      APlan.Bars[X].BassInstId := LBassPool[0];
      APlan.Bars[X].HarmInstId := LHarmPool[0];
      APlan.Bars[X].LeadInstId := LLeadPool[0];
      APlan.Bars[X].PercToken := LPercPool[0];
    end;
    if LPinBass[X] <> '' then begin APlan.Bars[X].BassInstId := LPinBass[X]; APlan.Bars[X].Pinned := True; end;
    if LPinHarm[X] <> '' then begin APlan.Bars[X].HarmInstId := LPinHarm[X]; APlan.Bars[X].Pinned := True; end;
    if LPinLead[X] <> '' then begin APlan.Bars[X].LeadInstId := LPinLead[X]; APlan.Bars[X].Pinned := True; end;
    if LPinPerc[X] <> '' then begin APlan.Bars[X].PercToken := LPinPerc[X]; APlan.Bars[X].Pinned := True; end;

    if not TryParseOrchestrationPercToken(APlan.Bars[X].PercToken, APlan.Bars[X].PercKit, APlan.Bars[X].AuxPerc) then
    begin
      APlan.Bars[X].PercKit := AOrch.DefaultKit;
      APlan.Bars[X].AuxPerc := AOrch.DefaultAux;
      APlan.Bars[X].PercToken := LDefPerc;
    end;

    PushVal(LSeenVoices, APlan.Bars[X].BassInstId);
    PushVal(LSeenVoices, APlan.Bars[X].HarmInstId);
    PushVal(LSeenVoices, APlan.Bars[X].LeadInstId);
    if (APlan.Bars[X].HarmInstId <> LPrevH) or (APlan.Bars[X].LeadInstId <> LPrevL) then
    begin
      if APlan.OrchestrationSummary <> '' then
        APlan.OrchestrationSummary := APlan.OrchestrationSummary + ' -> ';
      APlan.OrchestrationSummary := APlan.OrchestrationSummary +
        APlan.Bars[X].HarmInstId + '+' + APlan.Bars[X].LeadInstId;
      if APlan.Bars[X].AuxPerc <> oakNone then
        APlan.OrchestrationSummary := APlan.OrchestrationSummary + '+' + OrchestrationAuxKey(APlan.Bars[X].AuxPerc);
      LPrevH := APlan.Bars[X].HarmInstId;
      LPrevL := APlan.Bars[X].LeadInstId;
    end;
  end;

  APlan.PassCount := WfcProductionOrchestratedPassCount;
  APlan.GraphShape := Format('%dx1 (11-pass WFC: arc->tex->feel->fx->drum->groove->voic + orch_bass->harm->lead->perc)', [LBars]);
  APlan.OrchestrationEnabled := True;
  APlan.OrchestrationVoicesSummary := '';
  for I := 0 to High(LSeenVoices) do
  begin
    if I > 0 then APlan.OrchestrationVoicesSummary := APlan.OrchestrationVoicesSummary + ', ';
    APlan.OrchestrationVoicesSummary := APlan.OrchestrationVoicesSummary + LSeenVoices[I];
  end;
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus;
  const AOrch: TProductionOrchestrationConfig): TProductionPlan; overload;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, APins, ALearned);
  if AOrch.Enabled then
    SolveLinkedOrchestrationPasses(Result, APins, AOrch);
end;

function RefineProductionPlanWithPhraseSignals(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const AOperatorPins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus;
  const AOrch: TProductionOrchestrationConfig; const AUseOrch: Boolean;
  const ABreathFillBars, AClimaxLiftBars: array of Boolean;
  const AReplyArcRequests: TProductionReplyArcRequests): TProductionPlan;
const
  MaxMixedCombos = 12;
  MaxComboVisits = 256;
type
  TArcChoices = array of TProductionArcKind;
var
  LMerged, LTryPins: TProductionBarPins;
  LHasOp, LHasReplyReq: array of Boolean;
  I, B, LIdx, LBars: Integer;
  LPin: TProductionBarPin;
  LAnyAdded, LDup: Boolean;
  LActiveBars, LActivePinIdx, LChoiceIdx, LSuffixMax: array of Integer;
  LChoices: array of TArcChoices;
  LActiveCount, LCost, LMaxCost, LAttempts, LVisits, RIdx, CIdx, MIdx: Integer;
  LArc: TProductionArcKind;
  LCandPlan: TProductionPlan;

  function TryComboAtCost(const AVarPos, ARemCost: Integer): Boolean;
  var
    ValIdx, PPos, LMinVal, LMaxVal: Integer;
  begin
    Result := False;
    Inc(LVisits);
    if (LAttempts >= MaxMixedCombos) or (LVisits > MaxComboVisits) then Exit;
    if AVarPos >= LActiveCount then
    begin
      if ARemCost <> 0 then Exit;
      Inc(LAttempts);
      LTryPins := Copy(LMerged);
      for PPos := 0 to LActiveCount - 1 do
        LTryPins[LActivePinIdx[PPos]].ArcToken :=
          ProductionArcToken(LChoices[PPos][LChoiceIdx[PPos]]);
      if AUseOrch then
        LCandPlan := SolveWfcProductionPlan(LBars, AProfile, ASeed, LTryPins, ALearned, AOrch)
      else
        LCandPlan := SolveWfcProductionPlan(LBars, AProfile, ASeed, LTryPins, ALearned);
      Result := LCandPlan.Solved and (not LCandPlan.RelaxedRulesUsed);
      Exit;
    end;
    if ARemCost > LSuffixMax[AVarPos] then Exit;
    if AVarPos + 1 < LActiveCount then
      LMinVal := Max(0, ARemCost - LSuffixMax[AVarPos + 1])
    else
      LMinVal := ARemCost;
    LMaxVal := Min(High(LChoices[AVarPos]), ARemCost);
    for ValIdx := LMinVal to LMaxVal do
    begin
      LChoiceIdx[AVarPos] := ValIdx;
      if TryComboAtCost(AVarPos + 1, ARemCost - ValIdx) then
        Exit(True);
      if (LAttempts >= MaxMixedCombos) or (LVisits > MaxComboVisits) then Exit(False);
    end;
  end;
begin
  LBars := Max(1, ABarCount);
  LMerged := Copy(AOperatorPins);
  SetLength(LHasOp, LBars);
  SetLength(LHasReplyReq, LBars);
  for B := 0 to LBars - 1 do
  begin
    LHasOp[B] := False;
    LHasReplyReq[B] := False;
  end;
  for I := 0 to High(AOperatorPins) do
    if (AOperatorPins[I].BarIndex >= 0) and (AOperatorPins[I].BarIndex < LBars) then
      LHasOp[AOperatorPins[I].BarIndex] := True;

  LAnyAdded := False;
  { Apply sparse negotiated Phrase <-> Arrangement reply-arc compatibility requests
    first (only on bars with no explicit operator pin). }
  for I := 0 to High(AReplyArcRequests) do
  begin
    B := AReplyArcRequests[I].BarIndex;
    if (B < 0) or (B >= LBars) or LHasOp[B] or LHasReplyReq[B] then Continue;
    LPin := Default(TProductionBarPin);
    LPin.BarIndex := B;
    LPin.ArcToken := ProductionArcToken(AReplyArcRequests[I].PreferredArc);
    LIdx := Length(LMerged);
    SetLength(LMerged, LIdx + 1);
    LMerged[LIdx] := LPin;
    LHasReplyReq[B] := True;
    LAnyAdded := True;
  end;

  for B := 0 to LBars - 1 do
  begin
    if LHasOp[B] or LHasReplyReq[B] then Continue;
    if (B <= High(ABreathFillBars)) and ABreathFillBars[B] then
    begin
      LPin := Default(TProductionBarPin);
      LPin.BarIndex := B;
      if (B = LBars - 1) or (((B + 1) mod 8) = 0) then
        LPin.DrumPhraseToken := ProductionDrumPhraseToken(dprFillBig)
      else
        LPin.DrumPhraseToken := ProductionDrumPhraseToken(dprFillLight);
      LIdx := Length(LMerged);
      SetLength(LMerged, LIdx + 1);
      LMerged[LIdx] := LPin;
      LAnyAdded := True;
    end
    else if (B <= High(AClimaxLiftBars)) and AClimaxLiftBars[B] then
    begin
      LPin := Default(TProductionBarPin);
      LPin.BarIndex := B;
      LPin.ArcToken := ProductionArcToken(pakLift);
      LIdx := Length(LMerged);
      SetLength(LMerged, LIdx + 1);
      LMerged[LIdx] := LPin;
      LAnyAdded := True;
    end;
  end;

  if not LAnyAdded then
  begin
    if AUseOrch then
      Result := SolveWfcProductionPlan(LBars, AProfile, ASeed, AOperatorPins, ALearned, AOrch)
    else
      Result := SolveWfcProductionPlan(LBars, AProfile, ASeed, AOperatorPins, ALearned);
    Exit;
  end;

  if AUseOrch then
    Result := SolveWfcProductionPlan(LBars, AProfile, ASeed, LMerged, ALearned, AOrch)
  else
    Result := SolveWfcProductionPlan(LBars, AProfile, ASeed, LMerged, ALearned);

  { If a preferred reply arc collided with neighboring macro transitions (failing
    or falling back to relaxed rules), search independent per-bar legal alternatives
    in ascending deviation-cost order (bounded to 27 combinations) rather than
    forcing every bar to the same index K. }
  if ((not Result.Solved) or Result.RelaxedRulesUsed) and (Length(AReplyArcRequests) > 0) then
  begin
    LActiveCount := 0;
    LActiveBars := nil;
    LActivePinIdx := nil;
    LChoices := nil;
    for I := 0 to High(AReplyArcRequests) do
    begin
      B := AReplyArcRequests[I].BarIndex;
      if (B < 0) or (B >= LBars) or LHasOp[B] then Continue;
      LIdx := -1;
      for RIdx := 0 to High(LMerged) do
        if LMerged[RIdx].BarIndex = B then begin LIdx := RIdx; Break; end;
      if LIdx < 0 then Continue;
      { Skip duplicate bar entries }
      LDup := False;
      for RIdx := 0 to LActiveCount - 1 do
        if LActiveBars[RIdx] = B then begin LDup := True; Break; end;
      if LDup then Continue;
      SetLength(LActiveBars, LActiveCount + 1);
      SetLength(LActivePinIdx, LActiveCount + 1);
      SetLength(LChoices, LActiveCount + 1);
      LActiveBars[LActiveCount] := B;
      LActivePinIdx[LActiveCount] := LIdx;
      { Deduplicate candidate arcs preserving preference order }
      LChoices[LActiveCount] := nil;
      for CIdx := 0 to High(AReplyArcRequests[I].AllowedArcs) do
      begin
        LArc := AReplyArcRequests[I].AllowedArcs[CIdx];
        LDup := False;
        for MIdx := 0 to High(LChoices[LActiveCount]) do
          if LChoices[LActiveCount][MIdx] = LArc then begin LDup := True; Break; end;
        if not LDup then
        begin
          MIdx := Length(LChoices[LActiveCount]);
          SetLength(LChoices[LActiveCount], MIdx + 1);
          LChoices[LActiveCount][MIdx] := LArc;
        end;
      end;
      if Length(LChoices[LActiveCount]) = 0 then
      begin
        SetLength(LChoices[LActiveCount], 1);
        LChoices[LActiveCount][0] := AReplyArcRequests[I].PreferredArc;
      end;
      Inc(LActiveCount);
    end;

    if LActiveCount > 0 then
    begin
      SetLength(LChoiceIdx, LActiveCount);
      SetLength(LSuffixMax, LActiveCount);
      LSuffixMax[LActiveCount - 1] := High(LChoices[LActiveCount - 1]);
      for RIdx := LActiveCount - 2 downto 0 do
        LSuffixMax[RIdx] := LSuffixMax[RIdx + 1] + High(LChoices[RIdx]);
      LMaxCost := Min(4, LSuffixMax[0]);
      LAttempts := 0;
      LVisits := 0;
      for LCost := 1 to LMaxCost do
      begin
        if (LAttempts >= MaxMixedCombos) or (LVisits > MaxComboVisits) then Break;
        if TryComboAtCost(0, LCost) then
        begin
          Result := LCandPlan;
          Break;
        end;
      end;
    end;
  end;

  { Phrase requests constrain this solve only. Carrying them forward
    as operator locks would disable the selected groove in Graph 4. }
  for B := 0 to High(Result.Bars) do
    if not LHasOp[B] then Result.Bars[B].Pinned := False;
end;

function IsProductionEndingBar(const APlan: TProductionPlan;
  const ABarIndex: Integer): Boolean;
begin
  Result := APlan.Enabled and APlan.Solved and (Length(APlan.Bars) >= 8) and
    (ABarIndex = High(APlan.Bars)) and (APlan.Bars[ABarIndex].Section = pskOutro);
end;

function IsProductionSectionTransitionBar(const APlan: TProductionPlan;
  const ABarIndex: Integer): Boolean;
begin
  Result := APlan.Enabled and APlan.Solved and (ABarIndex >= 0) and
    (ABarIndex + 1 <= High(APlan.Bars)) and
    (APlan.Bars[ABarIndex].Section <> APlan.Bars[ABarIndex + 1].Section);
end;

function ProductionSectionLabelName(const ASec: TProductionSectionKind): String;
begin
  case ASec of
    pskIntro:     Result := 'intro';
    pskThemeA:    Result := 'theme_a';
    pskThemeAVar: Result := 'theme_a_var';
    pskContrastB: Result := 'contrast_b';
    pskBreak:     Result := 'break';
    pskOutro:     Result := 'outro';
  else
    Result := 'theme_a';
  end;
end;

function ArcTokenTension01(const AToken: String): Double;
var
  LT: String;
begin
  LT := LowerCase(Trim(AToken));
  if Pos('arc_', LT) = 1 then Delete(LT, 1, 4);
  if (LT = 'peak') or (LT = 'climax') then Result := 0.95
  else if (LT = 'lift') or (LT = 'build') then Result := 0.72
  else if (LT = 'pulse') or (LT = 'steady') then Result := 0.50
  else if (LT = 'intro') then Result := 0.35
  else if (LT = 'settle') or (LT = 'outro') then Result := 0.25
  else if (LT = 'drop') or (LT = 'break') then Result := 0.18
  else Result := 0.50;
end;

function BuildCompositionSections(const APlan: TProductionPlan;
  const ABarStartFrames: TProductionBarFrames;
  const AMusicFrames: Int64): TCompositionSections;
var
  LBars, I, J, LSecIdx, LSecBars: Integer;
  LKind: TProductionSectionKind;
  LSeenContrast: Boolean;
  LRec: TCompositionSection;
  LArcSum, LPrevArc, LArcShort: String;
  LTensionSum: Double;
  LStartF, LEndF: Int64;
begin
  Result := nil;
  LBars := Length(APlan.Bars);
  if (not APlan.Enabled) or (LBars <= 0) then Exit;

  LSeenContrast := False;
  LSecIdx := 0;
  I := 0;
  while I < LBars do
  begin
    LKind := APlan.Bars[I].Section;
    J := I;
    LArcSum := '';
    LPrevArc := '';
    LTensionSum := 0.0;
    LSecBars := 0;
    while (J < LBars) and (APlan.Bars[J].Section = LKind) do
    begin
      LArcShort := APlan.Bars[J].ArcToken;
      LTensionSum := LTensionSum + ArcTokenTension01(LArcShort);
      Inc(LSecBars);
      if Pos('arc_', LArcShort) = 1 then Delete(LArcShort, 1, 4);
      if (LArcShort <> '') and (LArcShort <> LPrevArc) then
      begin
        if LArcSum <> '' then LArcSum := LArcSum + ' -> ';
        LArcSum := LArcSum + LArcShort;
        LPrevArc := LArcShort;
      end;
      Inc(J);
    end;
    Dec(J);

    LRec := Default(TCompositionSection);
    LRec.Index := LSecIdx;
    LRec.Kind := LKind;
    LRec.Token := ProductionSectionToken(LKind);
    LRec.LabelName := ProductionSectionLabelName(LKind);
    LRec.SectionId := Format('sec-%d-%s', [LSecIdx, LRec.LabelName]);
    LRec.StartBar := I;
    LRec.EndBar := J;
    LRec.MotifSlot := APlan.Bars[I].SectionMotifSlot;
    LRec.ArcSummary := LArcSum;
    if LSecBars > 0 then
      LRec.Tension01 := Round((LTensionSum / (1.0 * LSecBars)) * 1000.0) / 1000.0
    else
      LRec.Tension01 := 0.5;

    if (I < Length(ABarStartFrames)) and (ABarStartFrames[I] >= 0) then
      LStartF := ABarStartFrames[I]
    else if AMusicFrames > 0 then
      LStartF := (Int64(I) * AMusicFrames) div LBars
    else
      LStartF := 0;

    if J = LBars - 1 then
      LEndF := AMusicFrames
    else if (J + 1 < Length(ABarStartFrames)) and (ABarStartFrames[J + 1] > LStartF) then
      LEndF := ABarStartFrames[J + 1]
    else if AMusicFrames > 0 then
      LEndF := (Int64(J + 1) * AMusicFrames) div LBars
    else
      LEndF := LStartF;
    if (AMusicFrames > 0) and (LEndF > AMusicFrames) then LEndF := AMusicFrames;
    if LEndF < LStartF then LEndF := LStartF;
    LRec.StartFrame := LStartF;
    LRec.EndFrame := LEndF;

    LRec.HasHookReturn := LSeenContrast and (LKind in [pskThemeA, pskThemeAVar]);
    LRec.PlannedEnding := (J = LBars - 1) and (LKind = pskOutro);
    if LSecIdx = 0 then
      LRec.TransitionKind := 'opening'
    else if LRec.PlannedEnding then
      LRec.TransitionKind := 'ending_cadence'
    else if LKind = pskBreak then
      LRec.TransitionKind := 'drop_into'
    else if LRec.HasHookReturn then
      LRec.TransitionKind := 'return_into'
    else if (I > 0) and (APlan.Bars[I - 1].DrumPhrase in [dprFillLight, dprFillBig]) then
      LRec.TransitionKind := 'fill_into'
    else
      LRec.TransitionKind := 'continue';

    if LRec.PlannedEnding then
      LRec.TransitionOut := 'planned_ending'
    else if J = LBars - 1 then
      LRec.TransitionOut := 'end'
    else if APlan.Bars[J].DrumPhrase in [dprFillLight, dprFillBig] then
      LRec.TransitionOut := 'fill_out'
    else if APlan.Bars[J + 1].Section = pskBreak then
      LRec.TransitionOut := 'drop_out'
    else if APlan.Bars[J + 1].Section = pskOutro then
      LRec.TransitionOut := 'settle_into_outro'
    else if LSeenContrast and (APlan.Bars[J + 1].Section in [pskThemeA, pskThemeAVar]) then
      LRec.TransitionOut := 'return_prepare'
    else
      LRec.TransitionOut := 'continue';

    if LKind = pskIntro then
      LRec.MotifDevelopment := 'opening'
    else if LKind = pskOutro then
      LRec.MotifDevelopment := 'settle'
    else if LKind = pskBreak then
      LRec.MotifDevelopment := 'break'
    else if LKind = pskContrastB then
      LRec.MotifDevelopment := 'contrast'
    else if LRec.HasHookReturn then
    begin
      if LKind = pskThemeAVar then LRec.MotifDevelopment := 'return_varied'
      else LRec.MotifDevelopment := 'return_literal';
    end
    else if LKind = pskThemeAVar then
      LRec.MotifDevelopment := 'develop'
    else
      LRec.MotifDevelopment := 'introduce';

    if LKind in [pskContrastB, pskBreak] then
      LSeenContrast := True;

    SetLength(Result, LSecIdx + 1);
    Result[LSecIdx] := LRec;
    Inc(LSecIdx);
    I := J + 1;
  end;
end;

end.
