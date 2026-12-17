(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.semantic.style;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio, pythian.time, pythian.progress, pythian.wfc.layers, pythian.wfc.provider.contracts,
  pythian.wfc.provider.codecs,
  pythian.wfc.voices, pythian.wfc.instrument, wfc_model, wfc_sequence,
  wfc_music_voices_graph, wfc_music_ensemble_graph,
  pythian.instrument.recipe, pythian.mix.recipe, pythian.bus,
  pythian.music.form, pythian.music.controls, pythian.music.decisions, pythian.music.blend,
  pythian.wfc.percussion, pythian.wfc.instrumental.stream,
  pythian.wfc.musical.corpus, pythian.music.selection,
  pythian.wfc.instrumental.policy, pythian.wfc.semantic.archive;

const
  MaximumSemanticStyleBytes = 32 * 1024 * 1024;
  MaximumSemanticStyleSources = 128;
  MaximumSemanticStyleRuns = 4096;
  MaximumSemanticStyleObservations = 262144;
  MaximumSemanticStyleLearningWork = 512 * 1024 * 1024;
  MaximumSemanticStyleProviders = 15;

type
  TSemanticSplit = (ssUnassigned, ssTraining, ssValidation, ssTest);
  TSemanticExposure = (seVocabulary, seTraining, seCalibration, seEvaluation);
  TSemanticExposures = set of TSemanticExposure;
  TSemanticSource = record
    Sha256: String;
    GroupId: String;
    Split: TSemanticSplit;
    Exposure: TSemanticExposures;
    SampleRate: Integer;
    FrameCount: Int64;
    ExternalRequirement: String;
    { Direct mapping of this prepared asset to a contiguous original interval.
      PreparationEvidence retains the caller's transformation/audit record. }
    OriginSha256: String;
    { Actual immutable parent metadata identity when the full parent payload was
      not hashed. It may also accompany a known content hash. Never substitute
      this metadata identity into OriginSha256. Geometry remains original time. }
    OriginMetadataIdentity: String;
    OriginSampleRate: Integer;
    OriginFrameCount: Int64;
    OriginStartFrame: Int64;
    OriginEndFrame: Int64;
    PreparationEvidence: TAudioBytes;
    PreparationSha256: String;
  end;
  TSemanticSources = array of TSemanticSource;
  TSemanticProvider = record
    Contract: TProviderContract;
    ModelText: String;
    ExtractionPolicy: String;
    VocabularySha256: String;
    VocabularyAncestor: String;
    Preferences: TLayerTokenPreferences;
    Constraints: TWfcSequenceTokenConstraints;
    Scopes: TInstrumentalControlScopes;
  end;
  TSemanticProviders = array of TSemanticProvider;
  TSemanticRun = record
    SourceIndex: Integer;
    Identity: String;
    ProposalPolicy: String;
    RoleOrigins: TLayerNames;
    StartFrame: Int64;
    EndFrame: Int64;
    { Exactly the uncovered frames since this source's preceding run, or zero
      for its first run. Runs never concatenate across a gap or source. }
    GapBeforeFrames: Int64;
    TicksPerQuarter: Integer;
    { Preserve the original quantizer's fractional sample phase at a cropped
      contribution. Token grids remain relative to this observed run. }
    ClockStartTick: Integer;
    ClockRounding: TFrameRounding;
    TempoChanges: TTempoChanges;
    TimeGrids: TLayerTimeGrids;
    Tokens: array of TWfcModelTokens;
    Weights: array of Integer;
    ProviderEvidence: array of String;
  end;
  TSemanticRuns = array of TSemanticRun;
  TSemanticSound = record
    RoleId: String;
    Timbre: TAudioBytes;
    Envelope: TAudioBytes;
  end;
  TSemanticSounds = array of TSemanticSound;
  TSemanticVoiceRange = record
    MinimumPitch: Integer;
    MaximumPitch: Integer;
  end;
  TSemanticInstrumentalRecipe = record
    Enabled: Boolean;
    LabelText: String;
    Origin: String;
    SampleRate: Integer;
    Options: TInstrumentalStreamOptions;
    Instruments: TInstrumentRecipes;
    Mix: TStemMixRecipe;
    Percussion: TPercussionDefinitions;
    Expression: TMusicalExpressions;
    Form: TMusicForm;
  end;
  TSemanticCorpusEvidence = record
    { Empty revision means no single-corpus claim. Blends retain complete actual
      receipts in their parents rather than inventing a combined coverage. }
    RevisionIdentity: String;
    Sources: TMusicalCorpusSources;
    Selections: TMusicalCorpusSelections;
    Coverage: TMusicalCorpusCoverages;
    RoleNames: TLayerNames;
    ProviderNames: TLayerNames;
    Contributions: TMusicalCorpusContributions;
  end;
  TSemanticStyleDefinition = record
    Providers: TSemanticProviders;
    Sources: TSemanticSources;
    Runs: TSemanticRuns;
    Projections: TLayerProjections;
    NamedVoices: Boolean;
    HarmonyMode: TWfcMusicEnsembleHarmonyMode;
    VoiceRanges: array of TSemanticVoiceRange;
    VoicePairs: TWfcMusicVoicePairConstraints;
    Sounds: TSemanticSounds;
    { Actual provider order: harmony, rhythm, pitched roles, joint context,
      percussion. Models stay in Providers; this contains no borrowed objects. }
    Instrumental: TSemanticInstrumentalRecipe;
    Corpus: TSemanticCorpusEvidence;
  end;
  TSemanticRepeatPolicy = (srpMaximum, srpAddExplicit);
  TSemanticSoundRepeatPolicy = (ssrpReject, ssrpAddExact);
  TSemanticBlendProvider = TMusicBlendProvider;
  TSemanticBlendSound = record
    RoleId: String;
    LeftTimbreWeight: Integer;
    RightTimbreWeight: Integer;
    LeftEnvelopeWeight: Integer;
    RightEnvelopeWeight: Integer;
    RepeatPolicy: TSemanticSoundRepeatPolicy;
  end;
  TSemanticBlendPart = TMusicBlendPart;
  TSemanticBlendInstrumental = record
    Enabled: Boolean;
    LabelText: String;
    { Explicit parent choices: no averaging of oscillator algorithms or effects.
      The base supplies clocks/search/pair policy; provider ControlParent supplies
      pitch bounds and token locks/preferences. Form must fit the chosen clock. }
    BaseParent: Integer;
    TempoMode: TMusicBlendTempo;
    MasterParent: Integer;
    FormParent: Integer;
    { Explicitly combine the register bounds of positive musical parents.
      Token locks remain authoritative. False retains ControlParent's bounds. }
    UnionPitchRanges: Boolean;
    OverrideContextBinding: Boolean;
    ContextBinding: TInstrumentalContextBinding;
    Parts: array of TSemanticBlendPart;
  end;
  TSemanticBlendRecipe = record
    Providers: array of TSemanticBlendProvider;
    Sounds: array of TSemanticBlendSound;
    RepeatPolicy: TSemanticRepeatPolicy;
    Instrumental: TSemanticBlendInstrumental;
  end;

  { Owns every model, instrument bank, the default mixer and the ordinary stream.
    An explicitly supplied mixer remains borrowed. The source style/caller
    records may be freed immediately. Stream is borrowed; keep this owner alive
    until the last pull and never free Stream separately. }
  TSemanticInstrumentalStream = class
  private
    FLayers: TLearnedLayers;
    FBanks: array of TRecipeInstrument;
    FGraph: TBusGraph;
    FOwnsGraph: Boolean;
    FStream: TInstrumentalMusicStream;
    constructor Create(const ADefinition: TSemanticStyleDefinition;
      const AOptions: TInstrumentalStreamOptions;
      const ADecisionSink: TMusicDecisionSink; const AGraph: TBusGraph;
      const AProgress: TWorkProgressCallback);
  public
    destructor Destroy; override;
    property Stream: TInstrumentalMusicStream read FStream;
  end;

  TSemanticAncestryNode = record
    Identity: String;
    Kind: Integer;
    KindName: String;
    ParentLeft: String;
    ParentRight: String;
  end;
  TSemanticAncestryNodes = array of TSemanticAncestryNode;
  TSemanticAncestryReport = record
    Identity: String;
    Depth: Integer;
    ArchiveNodeCount: Integer;
    UniqueSourceCount: Integer;
    DuplicateSourceCount: Integer;
    RunCount: Integer;
    ProviderCount: Integer;
    ArchivePayloadBytes: Int64;
    Nodes: TSemanticAncestryNodes;
  end;

  { Immutable, self-contained models/evidence. ExternalRequirement identifies
    source bytes required to repeat measurement, never an automatic file lookup.
    Current encoding only; all returned records/bytes/sessions are detached. }
  TSemanticStyle = class
  private
    FDefinition: TSemanticStyleDefinition;
    FBytes: TAudioBytes;
    FIdentity: String;
    FDepth: Integer;
    FNodeCount: Integer;
    FInheritedJoints: Boolean;
    FKind: Integer;
    FArchive: TSemanticArchive;
    FRecipe: TSemanticBlendRecipe;
    function GetArchivePayloadBytes: Int64;
    procedure Finish(const ADefinition: TSemanticStyleDefinition; const AParent, AOther: TSemanticStyle;
      const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
      const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork);
  public
    destructor Destroy; override;
    constructor CreateSource(const ADefinition: TSemanticStyleDefinition;
      const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil;
      const AWork: TSemanticArchiveWork = nil);
    { Only preferences/constraints may change in this derivation. Models, source
      contributions and observed relationships retain their frozen ancestry. }
    constructor CreateDerived(const AParent: TSemanticStyle;
      const ADefinition: TSemanticStyleDefinition;
      const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil;
      const AWork: TSemanticArchiveWork = nil);
    { Changes only the performed instrument/mix/expression/form/options recipe.
      Models, observations, schema and provider policy remain frozen. Retains
      the complete parent; a score audition is never new training evidence. }
    constructor CreateInstrumentalVariant(const AParent: TSemanticStyle;
      const ARecipe: TSemanticInstrumentalRecipe;
      const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil;
      const AWork: TSemanticArchiveWork = nil);
    constructor CreateBlend(const ALeft, ARight: TSemanticStyle;
      const ARecipe: TSemanticBlendRecipe;
      const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil;
      const AWork: TSemanticArchiveWork = nil);
    function CopyBlendRecipe: TSemanticBlendRecipe;
    function BlendTempoMode: TMusicBlendTempo;
    function CopyParent(const ASide: Integer; const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil): TSemanticStyle;
    function CopyDefinition(const AProgress: TWorkProgressCallback = nil): TSemanticStyleDefinition;
    function InspectAncestry: TSemanticAncestryReport;
    function DeriveMusicalControls(const AStartTick, AEndTick: Int64;
      const ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
      const AOrigin: String; const AProgress: TWorkProgressCallback = nil): TSemanticStyle;
    function Encode(const AProgress: TWorkProgressCallback = nil): TAudioBytes;
    function CreateSession(const ASeed: Integer; const ARegistry: TProviderCodecRegistry = nil;
      const AAdmission: TProviderCodecAdmission = nil;
      const AProgress: TWorkProgressCallback = nil): TCompatibleProviderSession;
    function CreateVoiceSession(const ASeed: Integer;
      const AProgress: TWorkProgressCallback = nil): TNamedVoiceSession;
    function CreateInstrument(const ARoleId: String; const AZones: TStyleInstrumentZones;
      const ASampleRate: Integer): TStyleInstrument;
    function CreateInstrumentalStream(
      const AProgress: TWorkProgressCallback = nil): TSemanticInstrumentalStream; overload;
    { Performance controls do not change this immutable style or its learned
      evidence. The provider clock/form constraints still apply. A supplied
      mixer is borrowed until the returned owner is freed; nil creates the saved
      mix. Keep the sink target alive through the last pull; callbacks are
      synchronous and never serialized. }
    function CreateInstrumentalStream(const AOptions: TInstrumentalStreamOptions;
      const ADecisionSink: TMusicDecisionSink = nil; const AGraph: TBusGraph = nil;
      const AProgress: TWorkProgressCallback = nil): TSemanticInstrumentalStream; overload;
    property Identity: String read FIdentity;
    property Depth: Integer read FDepth;
    property NodeCount: Integer read FNodeCount;
    { Unique retained archive payload bytes, excluding headers/current decoded state. }
    property ArchivePayloadBytes: Int64 read GetArchivePayloadBytes;
  end;

{ Detached model-free layout for inspection/adapters. Use the owning factory
  for generation; it binds the actual immutable models through this layout. }
function SemanticStyleVoiceLayout(const ADefinition: TSemanticStyleDefinition): TWfcMusicVoicesGraphConfig;
function SemanticStylePolicies(const ADefinition: TSemanticStyleDefinition): TInstrumentalProviderPolicies;
function SemanticVocabularyIdentity(const AModelText: String; const AContract: TProviderContract;
  const AProgress: TWorkProgressCallback = nil): String;
function SemanticPreparationIdentity(const ASource: TSemanticSource;
  const AProgress: TWorkProgressCallback = nil): String;
procedure SemanticRunOriginRange(const ASource: TSemanticSource; const ARun: TSemanticRun;
  out AStartFrame, AEndFrame: Int64);
function DecodeSemanticStyle(const ABytes: TAudioBytes; const ARegistry: TProviderCodecRegistry = nil;
  const AAdmission: TProviderCodecAdmission = nil;
  const AProgress: TWorkProgressCallback = nil): TSemanticStyle;

implementation

uses
  Classes, SysUtils, pythian.hash, pythian.binary, pythian.stream.bytes,
  pythian.sound.recipe.codec, pythian.percussion, pythian.wfc.instrumental,
  pythian.text, pythian.wfc.providers, wfc,
  pythian.wfc.style, pythian.wfc.context.profile, pythian.wfc.context.archive,
  pythian.wfc.context, pythian.wfc.learning, wfc_sequence_learn, wfc_sequence_text,
  wfc_music_ensemble, wfc_music_sequence, pythian.music.pattern,
  pythian.wfc.musical.context, pythian.wfc.instrumental.controls;

type
  TOriginPosition = record
    Frame: Int64;
    Fraction: Int64;
    Divisor: Int64;
  end;
  TStyleTokenTable = record
    Values: TWfcModelTokens;
    Sorted: array of Integer;
    ByteCount: Integer;
  end;
  TStyleIO = pythian.wfc.semantic.archive.TStyleIO;

procedure CodecBindingIO(const AIO: TStyleIO; var ABinding: TProviderCodecBinding);
begin
  ABinding.Identity := AIO.Text(ABinding.Identity);
  ABinding.Version := AIO.N(ABinding.Version);
  ABinding.Configuration := AIO.Blob(ABinding.Configuration, MaximumProviderCodecConfigurationBytes);
  ABinding.Units := AIO.Text(ABinding.Units);
  ABinding.UnknownMeaning := AIO.Text(ABinding.UnknownMeaning);
  ABinding.ClockMeaning := AIO.Text(ABinding.ClockMeaning);
end;

procedure ContractIO(const AIO: TStyleIO; var AContract: TProviderContract);
var
  LIndex: Integer;
begin
  AContract.Name := AIO.Text(AContract.Name);
  AContract.Vocabulary := TStyleProviderVocabulary(AIO.Count(Ord(AContract.Vocabulary), Ord(High(TStyleProviderVocabulary))));
  CodecBindingIO(AIO, AContract.CodecBinding);
  AContract.RoleId := AIO.Text(AContract.RoleId);
  SetLength(AContract.RoleOrder, AIO.Count(Length(AContract.RoleOrder), 6));
  for LIndex := 0 to High(AContract.RoleOrder) do
  begin
    AContract.RoleOrder[LIndex] := AIO.Text(AContract.RoleOrder[LIndex]);
  end;
  AContract.PitchBasis := TProviderPitchBasis(AIO.Count(Ord(AContract.PitchBasis), Ord(High(TProviderPitchBasis))));
  AContract.KeyReference := AIO.Text(AContract.KeyReference);
  AContract.PaletteIdentity := AIO.Text(AContract.PaletteIdentity);
  AContract.MusicalDomain := AIO.Text(AContract.MusicalDomain);
  AContract.TicksPerQuarter := AIO.N(AContract.TicksPerQuarter);
  AContract.Scope.CellCount := AIO.N(AContract.Scope.CellCount);
  AContract.Scope.Extent := TWfcSequenceExtent(AIO.Count(Ord(AContract.Scope.Extent), Ord(High(TWfcSequenceExtent))));
  AContract.TimeGrid.OriginTick := AIO.N(AContract.TimeGrid.OriginTick);
  AContract.TimeGrid.TicksPerCell := AIO.N(AContract.TimeGrid.TicksPerCell);
  SetLength(AContract.TimeGrid.Boundaries, AIO.Count(Length(AContract.TimeGrid.Boundaries), 1025));
  for LIndex := 0 to High(AContract.TimeGrid.Boundaries) do
  begin
    AContract.TimeGrid.Boundaries[LIndex] := AIO.N(AContract.TimeGrid.Boundaries[LIndex]);
  end;
  AContract.UnknownPolicy := AIO.Text(AContract.UnknownPolicy);
  AContract.Source.SourceSha256 := AIO.Text(AContract.Source.SourceSha256);
  AContract.Source.MeasurementIdentity := AIO.Text(AContract.Source.MeasurementIdentity);
  AContract.Source.ConversionIdentity := AIO.Text(AContract.Source.ConversionIdentity);
  AContract.Source.SampleRate := AIO.N(AContract.Source.SampleRate);
  AContract.Source.SourceFrames := AIO.N(AContract.Source.SourceFrames);
  AContract.Source.FrameOffset := AIO.N(AContract.Source.FrameOffset);
  AContract.Source.SourceTicksPerQuarter := AIO.N(AContract.Source.SourceTicksPerQuarter);
  AContract.Source.SourceLengthTicks := AIO.N(AContract.Source.SourceLengthTicks);
  AContract.Source.SourceStartTick := AIO.N(AContract.Source.SourceStartTick);
  SetLength(AContract.Source.TempoChanges, AIO.Count(Length(AContract.Source.TempoChanges), 4096));
  for LIndex := 0 to High(AContract.Source.TempoChanges) do
  begin
    AContract.Source.TempoChanges[LIndex].Tick := AIO.N(AContract.Source.TempoChanges[LIndex].Tick);
    AContract.Source.TempoChanges[LIndex].MicrosecondsPerQuarter := AIO.N(AContract.Source.TempoChanges[LIndex].MicrosecondsPerQuarter);
  end;
  SetLength(AContract.Source.OriginalTicks, AIO.Count(Length(AContract.Source.OriginalTicks), 1025));
  for LIndex := 0 to High(AContract.Source.OriginalTicks) do
  begin
    AContract.Source.OriginalTicks[LIndex] := AIO.N(AContract.Source.OriginalTicks[LIndex]);
  end;
  SetLength(AContract.Source.OriginalFrames, AIO.Count(Length(AContract.Source.OriginalFrames), 1025));
  for LIndex := 0 to High(AContract.Source.OriginalFrames) do
  begin
    AContract.Source.OriginalFrames[LIndex] := AIO.N(AContract.Source.OriginalFrames[LIndex]);
  end;
end;

procedure InstrumentalIO(const AIO: TStyleIO; var ARecipe: TSemanticInstrumentalRecipe);
var
  I: Integer;
  J: Integer;
  K: Integer;
  LBytes: TAudioBytes;
begin
  ARecipe.Enabled := AIO.Count(Ord(ARecipe.Enabled), 1) <> 0;
  if not ARecipe.Enabled then Exit;
  ARecipe.LabelText := AIO.Text(ARecipe.LabelText);
  ARecipe.Origin := AIO.Text(ARecipe.Origin);
  ARecipe.SampleRate := AIO.N(ARecipe.SampleRate);
  with ARecipe.Options do
  begin
    MusicFrames := AIO.Q(MusicFrames);
    TailFrames := AIO.Q(TailFrames);
    TicksPerQuarter := AIO.N(TicksPerQuarter);
    StepTicks := AIO.N(StepTicks);
    TempoMicroseconds := AIO.N(TempoMicroseconds);
    SegmentCells := AIO.N(SegmentCells);
    Seed := AIO.U(Seed);
    MaxBacktracks := AIO.N(MaxBacktracks);
    MaxPassBacktracks := AIO.N(MaxPassBacktracks);
    VoiceLimit := AIO.N(VoiceLimit);
    WorkLimit := AIO.N(WorkLimit);
    ContextBinding := TInstrumentalContextBinding(AIO.Count(Ord(ContextBinding),
      Ord(High(TInstrumentalContextBinding))));
  end;
  SetLength(ARecipe.Instruments, AIO.Count(Length(ARecipe.Instruments), 6));
  for I := 0 to High(ARecipe.Instruments) do
  begin
    LBytes := nil;
    if not AIO.Reading then LBytes := EncodeInstrumentRecipe(ARecipe.Instruments[I], AIO.Progress);
    LBytes := AIO.Blob(LBytes, MaximumSoundRecipeBytes);
    if AIO.Reading then ARecipe.Instruments[I] := DecodeInstrumentRecipe(LBytes, AIO.Progress);
  end;
  LBytes := nil;
  if not AIO.Reading then LBytes := EncodeStemMixRecipe(ARecipe.Mix,
    ARecipe.SampleRate, AIO.Progress);
  LBytes := AIO.Blob(LBytes, MaximumSoundRecipeBytes);
  if AIO.Reading then ARecipe.Mix := DecodeStemMixRecipe(LBytes,
    ARecipe.SampleRate, AIO.Progress);
  SetLength(ARecipe.Percussion, AIO.Count(Length(ARecipe.Percussion), 6));
  for I := 0 to High(ARecipe.Percussion) do
  begin
    with ARecipe.Percussion[I] do
    begin
      if not AIO.Reading and (Model <> nil) then
        raise EAudio.Create('Saved drum recipe borrows a model; models belong in Providers');
      Name := AIO.Text(Name);
      Origin := AIO.Text(Origin);
      Settings.Kind := TPercussionKind(AIO.Count(Ord(Settings.Kind), Ord(High(TPercussionKind))));
      Settings.Gain := AIO.R(Settings.Gain);
      Settings.Pan := AIO.R(Settings.Pan);
      Settings.GateSeconds := AIO.R(Settings.GateSeconds);
      Settings.ReleaseSeconds := AIO.R(Settings.ReleaseSeconds);
      Settings.ToneHz := AIO.R(Settings.ToneHz);
      Settings.CutoffHz := AIO.R(Settings.CutoffHz);
      OutputBus := AIO.N(OutputBus);
      Enabled := AIO.Count(Ord(Enabled), 1) <> 0;
      HitWeight := AIO.N(HitWeight);
      SetLength(AllowedHitRhythms, AIO.Count(Length(AllowedHitRhythms), 4096));
      for J := 0 to High(AllowedHitRhythms) do
        AllowedHitRhythms[J] := AIO.Text(AllowedHitRhythms[J]);
      SetLength(Constraints, AIO.Count(Length(Constraints), 1024));
      for J := 0 to High(Constraints) do
      begin
        Constraints[J].Position := AIO.N(Constraints[J].Position);
        SetLength(Constraints[J].AllowedTokens,
          AIO.Count(Length(Constraints[J].AllowedTokens), 4096));
        for K := 0 to High(Constraints[J].AllowedTokens) do
          Constraints[J].AllowedTokens[K] := AIO.Text(Constraints[J].AllowedTokens[K]);
      end;
    end;
  end;
  SetLength(ARecipe.Expression, AIO.Count(Length(ARecipe.Expression), 12));
  for I := 0 to High(ARecipe.Expression) do
  begin
    ARecipe.Expression[I].VelocityPercent := AIO.N(ARecipe.Expression[I].VelocityPercent);
    ARecipe.Expression[I].GatePercent := AIO.N(ARecipe.Expression[I].GatePercent);
  end;
  SetLength(ARecipe.Form, AIO.Count(Length(ARecipe.Form), MaximumMusicFormPhrases));
  for I := 0 to High(ARecipe.Form) do
  begin
    ARecipe.Form[I].Section := AIO.Text(String(ARecipe.Form[I].Section));
    ARecipe.Form[I].Name := AIO.Text(String(ARecipe.Form[I].Name));
    ARecipe.Form[I].Cells := AIO.N(ARecipe.Form[I].Cells);
    ARecipe.Form[I].RepeatFrom := AIO.N(ARecipe.Form[I].RepeatFrom);
    ARecipe.Form[I].EnergyOffset := AIO.N(ARecipe.Form[I].EnergyOffset);
    ARecipe.Form[I].DensityOffset := AIO.N(ARecipe.Form[I].DensityOffset);
    SetLength(ARecipe.Form[I].Keep, AIO.Count(Length(ARecipe.Form[I].Keep), 15));
    for J := 0 to High(ARecipe.Form[I].Keep) do
      ARecipe.Form[I].Keep[J] := AIO.Text(String(ARecipe.Form[I].Keep[J]));
  end;
end;

function StyleTokenIndex(var ATable: TStyleTokenTable; const AToken: String;
  const AInsert: Boolean): Integer;
var
  LLow: Integer;
  LHigh: Integer;
  LMiddle: Integer;
  I: Integer;
  LBytes: TAudioBytes;
begin
  LLow := 0;
  LHigh := Length(ATable.Sorted);
  while LLow < LHigh do
  begin
    LMiddle := LLow + (LHigh - LLow) div 2;
    if ATable.Values[ATable.Sorted[LMiddle]] < AToken then LLow := LMiddle + 1
    else LHigh := LMiddle;
  end;
  if (LLow < Length(ATable.Sorted)) and
    (ATable.Values[ATable.Sorted[LLow]] = AToken) then Exit(ATable.Sorted[LLow]);
  Result := -1;
  if not AInsert then Exit;
  if Length(ATable.Values) >= 8192 then
    raise EAudio.Create('Retained semantic token dictionary exceeds 8192 meanings');
  LBytes := EncodeUTF8Text(AToken, 1048576, False, True);
  if ATable.ByteCount > MaximumSemanticStyleBytes - Length(LBytes) - 4 then
    raise EAudio.Create('Retained semantic token dictionary exceeds the archive byte budget');
  Inc(ATable.ByteCount, Length(LBytes) + 4);
  Result := Length(ATable.Values);
  SetLength(ATable.Values, Result + 1);
  ATable.Values[Result] := AToken;
  SetLength(ATable.Sorted, Result + 1);
  for I := Result downto LLow + 1 do ATable.Sorted[I] := ATable.Sorted[I - 1];
  ATable.Sorted[LLow] := Result;
end;

procedure CorpusEvidenceIO(const AIO: TStyleIO; var AEvidence: TSemanticCorpusEvidence);
var
  I: Integer;
  procedure Labels(var ALabels: TMusicClassifications);
  var
    J: Integer;
  begin
    SetLength(ALabels, AIO.Count(Length(ALabels), MaximumMusicClassifications));
    for J := 0 to High(ALabels) do
    begin
      ALabels[J] := AIO.Text(String(ALabels[J]), MaximumMusicClassificationBytes);
      ValidateMusicClassification(ALabels[J]);
    end;
  end;
begin
  AEvidence.RevisionIdentity := AIO.Text(AEvidence.RevisionIdentity);
  SetLength(AEvidence.Sources, AIO.Count(Length(AEvidence.Sources), MaximumMusicalCorpusSources));
  for I := 0 to High(AEvidence.Sources) do
    with AEvidence.Sources[I] do
    begin
      Sha256 := AIO.Text(Sha256);
      OriginIdentity := AIO.Text(OriginIdentity);
      GroupId := AIO.Text(GroupId);
      SampleRate := AIO.N(SampleRate);
      FrameCount := AIO.Q(FrameCount);
      TrainingWeight := AIO.Count(TrainingWeight, 16);
      Labels(Classifications);
    end;
  SetLength(AEvidence.Selections, AIO.Count(Length(AEvidence.Selections), MaximumMusicalCorpusSelections));
  for I := 0 to High(AEvidence.Selections) do
    with AEvidence.Selections[I] do
    begin
      SourceIndex := AIO.N(SourceIndex);
      StartFrame := AIO.Q(StartFrame);
      EndFrame := AIO.Q(EndFrame);
      Labels(Classifications);
    end;
  SetLength(AEvidence.Coverage, AIO.Count(Length(AEvidence.Coverage), MaximumMusicalCorpusSources));
  for I := 0 to High(AEvidence.Coverage) do
    with AEvidence.Coverage[I] do
    begin
      IncludedFrames := AIO.Q(IncludedFrames);
      ExcludedFrames := AIO.Q(ExcludedFrames);
      ProcessedFrames := AIO.Q(ProcessedFrames);
      ModelUsedFrames := AIO.Q(ModelUsedFrames);
      ProposedFrames := AIO.Q(ProposedFrames);
      BudgetOmittedFrames := AIO.Q(BudgetOmittedFrames);
      UnmodeledFrames := AIO.Q(UnmodeledFrames);
      ModelCells := AIO.N(ModelCells);
      WeightedCells := AIO.N(WeightedCells);
      Samples := AIO.N(Samples);
      WeightedSamples := AIO.N(WeightedSamples);
    end;
  SetLength(AEvidence.RoleNames, AIO.Count(Length(AEvidence.RoleNames), 6));
  for I := 0 to High(AEvidence.RoleNames) do AEvidence.RoleNames[I] := AIO.Text(AEvidence.RoleNames[I]);
  SetLength(AEvidence.ProviderNames, AIO.Count(Length(AEvidence.ProviderNames), MaximumSemanticStyleProviders));
  for I := 0 to High(AEvidence.ProviderNames) do AEvidence.ProviderNames[I] := AIO.Text(AEvidence.ProviderNames[I]);
  SetLength(AEvidence.Contributions,
    AIO.Count(Length(AEvidence.Contributions), MaximumSemanticStyleRuns));
  for I := 0 to High(AEvidence.Contributions) do
    with AEvidence.Contributions[I] do
    begin
      Identity := AIO.Text(Identity);
      SourceIndex := AIO.N(SourceIndex);
      RunIndex := AIO.N(RunIndex);
      FirstCell := AIO.N(FirstCell);
      CellCount := AIO.N(CellCount);
      StartFrame := AIO.Q(StartFrame);
      EndFrame := AIO.Q(EndFrame);
      TrainingWeight := AIO.Count(TrainingWeight, 16);
    end;
end;

procedure Require(const ACondition: Boolean; const AMessage: String); forward;

function DefinitionHasScopes(const ADefinition: TSemanticStyleDefinition): Boolean;
var P: Integer;
begin
  for P := 0 to High(ADefinition.Providers) do
    if Length(ADefinition.Providers[P].Scopes) > 0 then Exit(True);
  Result := False;
end;

procedure ScopeIO(const AIO: TStyleIO; var AScopes: TInstrumentalControlScopes);
var I, J: Integer;
begin
  SetLength(AScopes, AIO.Count(Length(AScopes), MaximumInstrumentalControlScopes));
  for I := 0 to High(AScopes) do with AScopes[I] do
  begin
    StartTick := AIO.Q(StartTick); EndTick := AIO.Q(EndTick);
    TicksPerQuarter := AIO.N(TicksPerQuarter); StepTicks := AIO.N(StepTicks);
    Origin := AIO.Text(Origin, 4096);
    HasDomain := AIO.Count(Ord(HasDomain), 1) <> 0;
    SetLength(AllowedTokens, AIO.Count(Length(AllowedTokens), MaximumLayerPositionValues));
    for J := 0 to High(AllowedTokens) do AllowedTokens[J] := AIO.Text(AllowedTokens[J]);
    SetLength(Preferences, AIO.Count(Length(Preferences), MaximumLayerPreferences));
    for J := 0 to High(Preferences) do
    begin
      Preferences[J].Token := AIO.Text(Preferences[J].Token);
      Preferences[J].Multiplier := AIO.N(Preferences[J].Multiplier);
    end;
  end;
end;

procedure DefinitionIO(const AIO: TStyleIO; var ADefinition: TSemanticStyleDefinition);
var
  LIndex: Integer;
  LItem: Integer;
  LCell: Integer;
  LExposure: TSemanticExposure;
  LFlags: Integer;
  LTables: array of TStyleTokenTable;
  LToken: String;
  LTokenIndex: Integer;
  LCount: Integer;
  LVisited: Integer;
begin
  SetLength(ADefinition.Providers, AIO.Count(Length(ADefinition.Providers), MaximumSemanticStyleProviders));
  for LIndex := 0 to High(ADefinition.Providers) do
  begin
    AIO.MarkSection;
    ContractIO(AIO, ADefinition.Providers[LIndex].Contract);
    AIO.MarkSection;
    ADefinition.Providers[LIndex].ModelText := AIO.Text(ADefinition.Providers[LIndex].ModelText,
      16 * 1024 * 1024);
    AIO.MarkSection;
    ADefinition.Providers[LIndex].ExtractionPolicy := AIO.Text(ADefinition.Providers[LIndex].ExtractionPolicy);
    ADefinition.Providers[LIndex].VocabularySha256 := AIO.Text(ADefinition.Providers[LIndex].VocabularySha256);
    ADefinition.Providers[LIndex].VocabularyAncestor := AIO.Text(ADefinition.Providers[LIndex].VocabularyAncestor);
    SetLength(ADefinition.Providers[LIndex].Preferences, AIO.Count(Length(ADefinition.Providers[LIndex].Preferences), 1024));
    for LItem := 0 to High(ADefinition.Providers[LIndex].Preferences) do
    begin
      ADefinition.Providers[LIndex].Preferences[LItem].Token := AIO.Text(ADefinition.Providers[LIndex].Preferences[LItem].Token);
      ADefinition.Providers[LIndex].Preferences[LItem].Multiplier := AIO.N(ADefinition.Providers[LIndex].Preferences[LItem].Multiplier);
    end;
    SetLength(ADefinition.Providers[LIndex].Constraints, AIO.Count(Length(ADefinition.Providers[LIndex].Constraints), 1024));
    for LItem := 0 to High(ADefinition.Providers[LIndex].Constraints) do
    begin
      ADefinition.Providers[LIndex].Constraints[LItem].Position := AIO.N(ADefinition.Providers[LIndex].Constraints[LItem].Position);
      SetLength(ADefinition.Providers[LIndex].Constraints[LItem].AllowedTokens, AIO.Count(Length(ADefinition.Providers[LIndex].Constraints[LItem].AllowedTokens), 4096));
      for LCell := 0 to High(ADefinition.Providers[LIndex].Constraints[LItem].AllowedTokens) do
      begin
        ADefinition.Providers[LIndex].Constraints[LItem].AllowedTokens[LCell] := AIO.Text(ADefinition.Providers[LIndex].Constraints[LItem].AllowedTokens[LCell]);
      end;
    end;
  end;
  AIO.MarkSection;
  { only encounter-order values are serialized. The host's lexical
    ordering is an internal lookup index, so UTF-8/UTF-16 ordering differences
    cannot alter the archive. Zero-weight parent observations remain retained. }
  SetLength(LTables, Length(ADefinition.Providers));
  LVisited := 0;
  if not AIO.Reading then
    for LIndex := 0 to High(ADefinition.Runs) do
      for LItem := 0 to High(ADefinition.Runs[LIndex].Tokens) do
      begin
        if LItem >= Length(LTables) then raise EAudio.Create('Retained run has an absent provider');
        Inc(LVisited, Length(ADefinition.Runs[LIndex].Tokens[LItem]));
        if LVisited > MaximumSemanticStyleObservations * Length(LTables) then
          raise EAudio.Create('Retained semantic observations exceed the archive capacity');
        for LCell := 0 to High(ADefinition.Runs[LIndex].Tokens[LItem]) do
        begin
          if LCell mod 256 = 0 then
            ReportWork(AIO.Progress, 'semantic_archive_dictionary', wuItems, LVisited, 0);
          StyleTokenIndex(LTables[LItem], ADefinition.Runs[LIndex].Tokens[LItem][LCell], True);
        end;
      end;
  for LItem := 0 to High(LTables) do
  begin
    LCount := AIO.Count(Length(LTables[LItem].Values), 8192);
    for LCell := 0 to LCount - 1 do
    begin
      LToken := '';
      if not AIO.Reading then LToken := LTables[LItem].Values[LCell];
      LToken := AIO.Text(LToken);
      if AIO.Reading and (StyleTokenIndex(LTables[LItem], LToken, True) <> LCell) then
        raise EAudio.Create('Semantic token dictionary repeats a meaning');
    end;
  end;
  AIO.MarkSection;
  SetLength(ADefinition.Sources, AIO.Count(Length(ADefinition.Sources), MaximumSemanticStyleSources));
  for LIndex := 0 to High(ADefinition.Sources) do
  begin
    AIO.MarkSection;
    ADefinition.Sources[LIndex].Sha256 := AIO.Text(ADefinition.Sources[LIndex].Sha256);
    ADefinition.Sources[LIndex].GroupId := AIO.Text(ADefinition.Sources[LIndex].GroupId);
    ADefinition.Sources[LIndex].Split := TSemanticSplit(AIO.Count(Ord(ADefinition.Sources[LIndex].Split), 3));
    LFlags := 0;
    for LExposure in ADefinition.Sources[LIndex].Exposure do
    begin
      LFlags := LFlags or (1 shl Ord(LExposure));
    end;
    LFlags := AIO.Count(LFlags, 15);
    ADefinition.Sources[LIndex].Exposure := [];
    for LExposure := Low(TSemanticExposure) to High(TSemanticExposure) do
    begin
      if LFlags and (1 shl Ord(LExposure)) <> 0 then
      begin
        Include(ADefinition.Sources[LIndex].Exposure, LExposure);
      end;
    end;
    ADefinition.Sources[LIndex].SampleRate := AIO.N(ADefinition.Sources[LIndex].SampleRate);
    ADefinition.Sources[LIndex].FrameCount := AIO.Q(ADefinition.Sources[LIndex].FrameCount);
    ADefinition.Sources[LIndex].ExternalRequirement := AIO.Text(ADefinition.Sources[LIndex].ExternalRequirement);
    ADefinition.Sources[LIndex].OriginSha256 := AIO.Text(ADefinition.Sources[LIndex].OriginSha256);
    ADefinition.Sources[LIndex].OriginMetadataIdentity := AIO.Text(ADefinition.Sources[LIndex].OriginMetadataIdentity);
    ADefinition.Sources[LIndex].OriginSampleRate := AIO.N(ADefinition.Sources[LIndex].OriginSampleRate);
    ADefinition.Sources[LIndex].OriginFrameCount := AIO.Q(ADefinition.Sources[LIndex].OriginFrameCount);
    ADefinition.Sources[LIndex].OriginStartFrame := AIO.Q(ADefinition.Sources[LIndex].OriginStartFrame);
    ADefinition.Sources[LIndex].OriginEndFrame := AIO.Q(ADefinition.Sources[LIndex].OriginEndFrame);
    AIO.MarkSection;
    ADefinition.Sources[LIndex].PreparationEvidence := AIO.Blob(ADefinition.Sources[LIndex].PreparationEvidence);
    AIO.MarkSection;
    ADefinition.Sources[LIndex].PreparationSha256 := AIO.Text(ADefinition.Sources[LIndex].PreparationSha256);
  end;
  AIO.MarkSection;
  SetLength(ADefinition.Runs, AIO.Count(Length(ADefinition.Runs), MaximumSemanticStyleRuns));
  for LIndex := 0 to High(ADefinition.Runs) do
  begin
    AIO.MarkSection;
    ADefinition.Runs[LIndex].SourceIndex := AIO.N(ADefinition.Runs[LIndex].SourceIndex);
    AIO.MarkSection;
    ADefinition.Runs[LIndex].Identity := AIO.Text(ADefinition.Runs[LIndex].Identity);
    ADefinition.Runs[LIndex].ProposalPolicy := AIO.Text(ADefinition.Runs[LIndex].ProposalPolicy);
    SetLength(ADefinition.Runs[LIndex].RoleOrigins,
      AIO.Count(Length(ADefinition.Runs[LIndex].RoleOrigins), 6));
    for LItem := 0 to High(ADefinition.Runs[LIndex].RoleOrigins) do
      ADefinition.Runs[LIndex].RoleOrigins[LItem] := AIO.Text(ADefinition.Runs[LIndex].RoleOrigins[LItem]);
    ADefinition.Runs[LIndex].StartFrame := AIO.Q(ADefinition.Runs[LIndex].StartFrame);
    ADefinition.Runs[LIndex].EndFrame := AIO.Q(ADefinition.Runs[LIndex].EndFrame);
    ADefinition.Runs[LIndex].GapBeforeFrames := AIO.Q(ADefinition.Runs[LIndex].GapBeforeFrames);
    ADefinition.Runs[LIndex].TicksPerQuarter := AIO.N(ADefinition.Runs[LIndex].TicksPerQuarter);
    ADefinition.Runs[LIndex].ClockStartTick := AIO.N(ADefinition.Runs[LIndex].ClockStartTick);
    ADefinition.Runs[LIndex].ClockRounding := TFrameRounding(AIO.Count(
      Ord(ADefinition.Runs[LIndex].ClockRounding), Ord(High(TFrameRounding))));
    SetLength(ADefinition.Runs[LIndex].TempoChanges, AIO.Count(Length(ADefinition.Runs[LIndex].TempoChanges), 4096));
    for LItem := 0 to High(ADefinition.Runs[LIndex].TempoChanges) do
    begin
      ADefinition.Runs[LIndex].TempoChanges[LItem].Tick := AIO.N(ADefinition.Runs[LIndex].TempoChanges[LItem].Tick);
      ADefinition.Runs[LIndex].TempoChanges[LItem].MicrosecondsPerQuarter := AIO.N(ADefinition.Runs[LIndex].TempoChanges[LItem].MicrosecondsPerQuarter);
    end;
    SetLength(ADefinition.Runs[LIndex].TimeGrids, AIO.Count(Length(ADefinition.Runs[LIndex].TimeGrids), MaximumSemanticStyleProviders));
    for LItem := 0 to High(ADefinition.Runs[LIndex].TimeGrids) do
    begin
      ADefinition.Runs[LIndex].TimeGrids[LItem].OriginTick := AIO.N(ADefinition.Runs[LIndex].TimeGrids[LItem].OriginTick);
      ADefinition.Runs[LIndex].TimeGrids[LItem].TicksPerCell := AIO.N(ADefinition.Runs[LIndex].TimeGrids[LItem].TicksPerCell);
      SetLength(ADefinition.Runs[LIndex].TimeGrids[LItem].Boundaries, AIO.Count(Length(ADefinition.Runs[LIndex].TimeGrids[LItem].Boundaries), 1025));
      for LCell := 0 to High(ADefinition.Runs[LIndex].TimeGrids[LItem].Boundaries) do
      begin
        ADefinition.Runs[LIndex].TimeGrids[LItem].Boundaries[LCell] := AIO.N(ADefinition.Runs[LIndex].TimeGrids[LItem].Boundaries[LCell]);
      end;
    end;
    SetLength(ADefinition.Runs[LIndex].Tokens, AIO.Count(Length(ADefinition.Runs[LIndex].Tokens), MaximumSemanticStyleProviders));
    AIO.MarkSection;
    SetLength(ADefinition.Runs[LIndex].Weights, AIO.Count(Length(ADefinition.Runs[LIndex].Weights), MaximumSemanticStyleProviders));
    SetLength(ADefinition.Runs[LIndex].ProviderEvidence,
      AIO.Count(Length(ADefinition.Runs[LIndex].ProviderEvidence), MaximumSemanticStyleProviders));
    for LItem := 0 to High(ADefinition.Runs[LIndex].ProviderEvidence) do
    begin
      ADefinition.Runs[LIndex].ProviderEvidence[LItem] :=
        AIO.Text(ADefinition.Runs[LIndex].ProviderEvidence[LItem]);
    end;
    for LItem := 0 to High(ADefinition.Runs[LIndex].Weights) do
    begin
      ADefinition.Runs[LIndex].Weights[LItem] := AIO.Count(ADefinition.Runs[LIndex].Weights[LItem], 64);
    end;
    AIO.MarkSection;
    for LItem := 0 to High(ADefinition.Runs[LIndex].Tokens) do
    begin
      AIO.MarkSection;
      SetLength(ADefinition.Runs[LIndex].Tokens[LItem], AIO.Count(
        Length(ADefinition.Runs[LIndex].Tokens[LItem]), MaximumSemanticStyleObservations));
      if LItem >= Length(LTables) then raise EAudio.Create('Observed run has an absent provider');
      for LCell := 0 to High(ADefinition.Runs[LIndex].Tokens[LItem]) do
      begin
        LTokenIndex := 0;
        if not AIO.Reading then
          LTokenIndex := StyleTokenIndex(LTables[LItem], ADefinition.Runs[LIndex].Tokens[LItem][LCell], False);
        LTokenIndex := AIO.Count(LTokenIndex, Length(LTables[LItem].Values) - 1);
        ADefinition.Runs[LIndex].Tokens[LItem][LCell] := LTables[LItem].Values[LTokenIndex];
      end;
    end;
  end;
  AIO.MarkSection;
  SetLength(ADefinition.Projections, AIO.Count(Length(ADefinition.Projections), 64));
  for LIndex := 0 to High(ADefinition.Projections) do
  begin
    ADefinition.Projections[LIndex].Provider := AIO.N(ADefinition.Projections[LIndex].Provider);
    ADefinition.Projections[LIndex].Consumer := AIO.N(ADefinition.Projections[LIndex].Consumer);
    ADefinition.Projections[LIndex].TimeMapping := TLayerTimeMapping(AIO.Count(Ord(ADefinition.Projections[LIndex].TimeMapping), 2));
    SetLength(ADefinition.Projections[LIndex].Rules, AIO.Count(Length(ADefinition.Projections[LIndex].Rules), 4096));
    for LItem := 0 to High(ADefinition.Projections[LIndex].Rules) do
    begin
      ADefinition.Projections[LIndex].Rules[LItem].TargetToken := AIO.Text(ADefinition.Projections[LIndex].Rules[LItem].TargetToken);
      SetLength(ADefinition.Projections[LIndex].Rules[LItem].SourceTokens, AIO.Count(Length(ADefinition.Projections[LIndex].Rules[LItem].SourceTokens), 4096));
      for LCell := 0 to High(ADefinition.Projections[LIndex].Rules[LItem].SourceTokens) do
      begin
        ADefinition.Projections[LIndex].Rules[LItem].SourceTokens[LCell] := AIO.Text(ADefinition.Projections[LIndex].Rules[LItem].SourceTokens[LCell]);
      end;
    end;
  end;
  ADefinition.NamedVoices := AIO.Count(Ord(ADefinition.NamedVoices), 1) <> 0;
  ADefinition.HarmonyMode := TWfcMusicEnsembleHarmonyMode(AIO.Count(Ord(ADefinition.HarmonyMode), 1));
  SetLength(ADefinition.VoiceRanges, AIO.Count(Length(ADefinition.VoiceRanges), 6));
  for LIndex := 0 to High(ADefinition.VoiceRanges) do
  begin
    ADefinition.VoiceRanges[LIndex].MinimumPitch := AIO.N(ADefinition.VoiceRanges[LIndex].MinimumPitch);
    ADefinition.VoiceRanges[LIndex].MaximumPitch := AIO.N(ADefinition.VoiceRanges[LIndex].MaximumPitch);
  end;
  SetLength(ADefinition.VoicePairs, AIO.Count(Length(ADefinition.VoicePairs), 15));
  for LIndex := 0 to High(ADefinition.VoicePairs) do
  begin
    ADefinition.VoicePairs[LIndex].LowerVoice := AIO.N(ADefinition.VoicePairs[LIndex].LowerVoice);
    ADefinition.VoicePairs[LIndex].UpperVoice := AIO.N(ADefinition.VoicePairs[LIndex].UpperVoice);
    ADefinition.VoicePairs[LIndex].MinGap := AIO.N(ADefinition.VoicePairs[LIndex].MinGap);
    ADefinition.VoicePairs[LIndex].MaxGap := AIO.N(ADefinition.VoicePairs[LIndex].MaxGap);
    ADefinition.VoicePairs[LIndex].RestPolicy := TWfcMusicVoicePairRestPolicy(AIO.Count(Ord(ADefinition.VoicePairs[LIndex].RestPolicy), 1));
  end;
  SetLength(ADefinition.Sounds, AIO.Count(Length(ADefinition.Sounds), 6));
  for LIndex := 0 to High(ADefinition.Sounds) do
  begin
    ADefinition.Sounds[LIndex].RoleId := AIO.Text(ADefinition.Sounds[LIndex].RoleId);
    ADefinition.Sounds[LIndex].Timbre := AIO.Blob(ADefinition.Sounds[LIndex].Timbre);
    ADefinition.Sounds[LIndex].Envelope := AIO.Blob(ADefinition.Sounds[LIndex].Envelope);
  end;
  AIO.MarkSection;
  InstrumentalIO(AIO, ADefinition.Instrumental);
  AIO.MarkSection;
  CorpusEvidenceIO(AIO, ADefinition.Corpus);
  AIO.MarkSection;
  { Optional canonical extension: existing unscoped definition bytes/identities
    remain exact. The outer V6 header declares actual scoped control content. }
  if (not AIO.Reading and DefinitionHasScopes(ADefinition)) or
    (AIO.Reading and (AIO.Position < AIO.Size)) then
  begin
    Require(AIO.Text('pythian.instrumental.scopes.v1') = 'pythian.instrumental.scopes.v1',
      'Unsupported instrumental scope extension');
    Require(AIO.Count(Length(ADefinition.Providers), MaximumSemanticStyleProviders) =
      Length(ADefinition.Providers), 'Scope extension provider layout differs');
    for LIndex := 0 to High(ADefinition.Providers) do
      ScopeIO(AIO, ADefinition.Providers[LIndex].Scopes);
  end;
end;

function DefinitionBytes(const ADefinition: TSemanticStyleDefinition;
  const AProgress: TWorkProgressCallback = nil): TAudioBytes;
var
  LIO: TStyleIO;
  LDefinition: TSemanticStyleDefinition;
begin
  LDefinition := ADefinition;
  LIO := TStyleIO.Create(nil, False, AProgress);
  try
    DefinitionIO(LIO, LDefinition);
    Result := LIO.Bytes;
  finally
    LIO.Free;
  end;
end;

function DefinitionSections(const ADefinition: TSemanticStyleDefinition;
  const AProgress: TWorkProgressCallback): TSemanticByteSections;
var LIO: TStyleIO; LDefinition: TSemanticStyleDefinition;
begin
  LDefinition := ADefinition;
  LIO := TStyleIO.Create(nil, False, AProgress, True);
  try
    DefinitionIO(LIO, LDefinition);
    Result := LIO.Sections;
  finally LIO.Free end;
end;

function ReadDefinition(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback = nil): TSemanticStyleDefinition;
var
  LIO: TStyleIO;
begin
  Result := Default(TSemanticStyleDefinition);
  LIO := TStyleIO.Create(ABytes, True, AProgress);
  try
    DefinitionIO(LIO, Result);
    LIO.EndOfInput;
  finally
    LIO.Free;
  end;
end;

procedure BlendRecipeIO(const AIO: TStyleIO; var ARecipe: TSemanticBlendRecipe;
  const AInstrumental: Boolean = False);
var
  LIndex: Integer;
begin
  ARecipe.RepeatPolicy := TSemanticRepeatPolicy(AIO.Count(Ord(ARecipe.RepeatPolicy), 1));
  SetLength(ARecipe.Providers, AIO.Count(Length(ARecipe.Providers), MaximumSemanticStyleProviders));
  for LIndex := 0 to High(ARecipe.Providers) do
  begin
    ARecipe.Providers[LIndex].LeftWeight := AIO.Count(ARecipe.Providers[LIndex].LeftWeight, MaximumMusicBlendWeight);
    ARecipe.Providers[LIndex].RightWeight := AIO.Count(ARecipe.Providers[LIndex].RightWeight, MaximumMusicBlendWeight);
    ARecipe.Providers[LIndex].ControlParent := AIO.Count(ARecipe.Providers[LIndex].ControlParent, 1);
  end;
  SetLength(ARecipe.Sounds, AIO.Count(Length(ARecipe.Sounds), 6));
  for LIndex := 0 to High(ARecipe.Sounds) do
  begin
    ARecipe.Sounds[LIndex].RoleId := AIO.Text(ARecipe.Sounds[LIndex].RoleId);
    ARecipe.Sounds[LIndex].LeftTimbreWeight := AIO.Count(ARecipe.Sounds[LIndex].LeftTimbreWeight, 64);
    ARecipe.Sounds[LIndex].RightTimbreWeight := AIO.Count(ARecipe.Sounds[LIndex].RightTimbreWeight, 64);
    ARecipe.Sounds[LIndex].LeftEnvelopeWeight := AIO.Count(ARecipe.Sounds[LIndex].LeftEnvelopeWeight, 64);
    ARecipe.Sounds[LIndex].RightEnvelopeWeight := AIO.Count(ARecipe.Sounds[LIndex].RightEnvelopeWeight, 64);
    ARecipe.Sounds[LIndex].RepeatPolicy := TSemanticSoundRepeatPolicy(
      AIO.Count(Ord(ARecipe.Sounds[LIndex].RepeatPolicy), 1));
  end;
  ARecipe.Instrumental.Enabled := AInstrumental;
  if AInstrumental then
  begin
    ARecipe.Instrumental.LabelText := AIO.Text(ARecipe.Instrumental.LabelText);
    ARecipe.Instrumental.BaseParent := AIO.Count(ARecipe.Instrumental.BaseParent, 1);
    ARecipe.Instrumental.MasterParent := AIO.Count(ARecipe.Instrumental.MasterParent, 1);
    ARecipe.Instrumental.FormParent := AIO.Count(ARecipe.Instrumental.FormParent, 1);
    ARecipe.Instrumental.UnionPitchRanges :=
      AIO.Count(Ord(ARecipe.Instrumental.UnionPitchRanges), 1) <> 0;
    ARecipe.Instrumental.OverrideContextBinding :=
      AIO.Count(Ord(ARecipe.Instrumental.OverrideContextBinding), 1) <> 0;
    ARecipe.Instrumental.ContextBinding := TInstrumentalContextBinding(AIO.Count(
      Ord(ARecipe.Instrumental.ContextBinding), Ord(High(TInstrumentalContextBinding))));
    SetLength(ARecipe.Instrumental.Parts,
      AIO.Count(Length(ARecipe.Instrumental.Parts), 12));
    for LIndex := 0 to High(ARecipe.Instrumental.Parts) do
    begin
      ARecipe.Instrumental.Parts[LIndex].InstrumentParent :=
        AIO.Count(ARecipe.Instrumental.Parts[LIndex].InstrumentParent, 1);
      ARecipe.Instrumental.Parts[LIndex].EffectsParent :=
        AIO.Count(ARecipe.Instrumental.Parts[LIndex].EffectsParent, 1);
      ARecipe.Instrumental.Parts[LIndex].ExpressionParent :=
        AIO.Count(ARecipe.Instrumental.Parts[LIndex].ExpressionParent, 1);
    end;
    { Preserve the original bytes and identities of every base-clock recipe.
      Only an explicit clock selection carries the tagged extension. }
    if AIO.Reading then ARecipe.Instrumental.TempoMode := mbtBase;
    if (AIO.Reading and (AIO.Position < AIO.Size)) or
       (ARecipe.Instrumental.TempoMode <> mbtBase) then
    begin
      Require(AIO.Text('quarter-period.v1', 32) = 'quarter-period.v1', 'Invalid blend tempo tag');
      ARecipe.Instrumental.TempoMode := TMusicBlendTempo(AIO.Count(
        Ord(ARecipe.Instrumental.TempoMode), Ord(High(TMusicBlendTempo))));
      Require(ARecipe.Instrumental.TempoMode <> mbtBase, 'Redundant blend tempo choice');
    end;
  end;
end;

function CloneRecipe(const ARecipe: TSemanticBlendRecipe): TSemanticBlendRecipe;
var
  LWrite: TStyleIO;
  LRead: TStyleIO;
  LInput: TSemanticBlendRecipe;
begin
  LInput := ARecipe;
  LInput.Providers := Copy(ARecipe.Providers);
  LInput.Sounds := Copy(ARecipe.Sounds);
  LInput.Instrumental.Parts := Copy(ARecipe.Instrumental.Parts);
  LWrite := TStyleIO.Create(nil, False);
  try
    BlendRecipeIO(LWrite, LInput, ARecipe.Instrumental.Enabled);
    LRead := TStyleIO.Create(LWrite.Bytes, True);
    try
      Result := Default(TSemanticBlendRecipe);
      BlendRecipeIO(LRead, Result, ARecipe.Instrumental.Enabled);
    finally
      LRead.Free;
    end;
  finally
    LWrite.Free;
  end;
end;

function SemanticVocabularyIdentity(const AModelText: String; const AContract: TProviderContract;
  const AProgress: TWorkProgressCallback): String;
var
  LModel: TWfcSequenceModel;
  LIO: TStyleIO;
  LIndex: Integer;
  LBinding: TProviderCodecBinding;
begin
  if AContract.Vocabulary = spvCaller then
  begin
    ValidateProviderCodecBindingData(AContract.CodecBinding);
    if AContract.UnknownPolicy <> AContract.CodecBinding.UnknownMeaning then
    begin
      raise EAudio.Create('Caller vocabulary digest requires matching declared unknown meaning');
    end;
  end
  else if not EmptyProviderCodecBinding(AContract.CodecBinding) then
  begin
    raise EAudio.Create('Built-in vocabulary digest cannot ignore a caller binding');
  end;
  LModel := DecodeWfcSequenceText(AModelText);
  LIO := nil;
  try
    LIO := TStyleIO.Create(nil, False, AProgress);
    LIO.Text('pythian.provider.vocabulary.v2');
    LIO.N(Ord(AContract.Vocabulary));
    LIO.Text(AContract.UnknownPolicy);
    LBinding := CopyProviderCodecBinding(AContract.CodecBinding);
    CodecBindingIO(LIO, LBinding);
    ReportWork(AProgress, 'semantic_vocabulary_tokens', wuItems, 0, LModel.PublicTokenCount);
    for LIndex := 0 to LModel.PublicTokenCount - 1 do
    begin
      LIO.Text(LModel.PublicTokenAt(LIndex));
      if (LIndex + 1) mod 256 = 0 then
      begin
        ReportWork(AProgress, 'semantic_vocabulary_tokens', wuItems, LIndex + 1,
          LModel.PublicTokenCount);
      end;
    end;
    ReportWork(AProgress, 'semantic_vocabulary_tokens', wuItems,
      LModel.PublicTokenCount, LModel.PublicTokenCount);
    Result := Sha256Bytes(LIO.Bytes, AProgress);
  finally
    LIO.Free;
    LModel.Free;
  end;
end;

procedure Require(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

procedure CheckIdentity(const AValue: String);
var
  LIndex: Integer;
begin
  Require(Length(AValue) = 64, 'Semantic identity requires SHA256');
  for LIndex := 1 to Length(AValue) do
  begin
    Require(AValue[LIndex] in ['0'..'9', 'a'..'f'], 'Semantic identity is not canonical SHA256');
  end;
end;

function SameOrigin(const ALeft, ARight: TSemanticSource): Boolean;
begin
  if (ALeft.OriginSha256 <> '') and (ARight.OriginSha256 <> '') then
    Result := ALeft.OriginSha256 = ARight.OriginSha256
  else
    Result := (ALeft.OriginMetadataIdentity <> '') and
      (ALeft.OriginMetadataIdentity = ARight.OriginMetadataIdentity);
end;

function PossiblySameOrigin(const ALeft, ARight: TSemanticSource): Boolean;
begin
  Result := SameOrigin(ALeft, ARight) or
    ((ALeft.GroupId = ARight.GroupId) and
      ((ALeft.OriginSha256 = '') or (ARight.OriginSha256 = '')));
end;

procedure ValidateOriginGeometry(const ASource: TSemanticSource);
begin
  RequireExactTimingCounter(ASource.FrameCount, 'Semantic prepared frames');
  RequireExactTimingCounter(ASource.OriginFrameCount, 'Semantic original frames');
  RequireExactTimingCounter(ASource.OriginStartFrame, 'Semantic original start');
  RequireExactTimingCounter(ASource.OriginEndFrame, 'Semantic original end');
  CheckIdentity(ASource.Sha256);
  Require((ASource.OriginSha256 <> '') or (ASource.OriginMetadataIdentity <> ''),
    'Semantic preparation needs actual parent content or immutable metadata identity');
  if ASource.OriginSha256 <> '' then CheckIdentity(ASource.OriginSha256);
  if ASource.OriginMetadataIdentity <> '' then CheckIdentity(ASource.OriginMetadataIdentity);
  ValidateAudioFormat(ASource.SampleRate, 1);
  ValidateAudioFormat(ASource.OriginSampleRate, 1);
  Require((ASource.FrameCount > 0) and (ASource.OriginFrameCount > 0) and
    (ASource.OriginStartFrame >= 0) and
    (ASource.OriginEndFrame > ASource.OriginStartFrame) and
    (ASource.OriginEndFrame <= ASource.OriginFrameCount),
    'Semantic preparation origin interval or clock is invalid');
  Require((Length(ASource.PreparationEvidence) > 0) and
    (Length(ASource.PreparationEvidence) <= 65536),
    'Semantic preparation requires bounded retained evidence');
  if ASource.Sha256 = ASource.OriginSha256 then
  begin
    Require((ASource.SampleRate = ASource.OriginSampleRate) and
      (ASource.FrameCount = ASource.OriginFrameCount) and
      (ASource.OriginStartFrame = 0) and
      (ASource.OriginEndFrame = ASource.OriginFrameCount),
      'Original source must retain its identity clock and full interval');
  end;
end;

function SemanticPreparationIdentity(const ASource: TSemanticSource;
  const AProgress: TWorkProgressCallback): String;
var
  LIO: TStyleIO;
begin
  ValidateOriginGeometry(ASource);
  LIO := TStyleIO.Create(nil, False, AProgress);
  try
    LIO.Text('pythian.semantic.preparation.v2');
    LIO.Text(ASource.Sha256);
    LIO.N(ASource.SampleRate);
    LIO.Q(ASource.FrameCount);
    LIO.Text(ASource.OriginSha256);
    LIO.Text(ASource.OriginMetadataIdentity);
    LIO.N(ASource.OriginSampleRate);
    LIO.Q(ASource.OriginFrameCount);
    LIO.Q(ASource.OriginStartFrame);
    LIO.Q(ASource.OriginEndFrame);
    LIO.Blob(ASource.PreparationEvidence);
    Result := Sha256Bytes(LIO.Bytes, AProgress);
  finally
    LIO.Free;
  end;
end;

procedure ValidatePreparation(const ASource: TSemanticSource;
  const AProgress: TWorkProgressCallback = nil);
begin
  CheckIdentity(ASource.PreparationSha256);
  Require(ASource.PreparationSha256 = SemanticPreparationIdentity(ASource, AProgress),
    'Semantic preparation evidence or mapped source binding differs');
end;

function MapOriginPosition(const ASource: TSemanticSource; const AFrame: Int64): TOriginPosition;
var
  LSpan: Int64;
  LWhole: Int64;
begin
  LSpan := ASource.OriginEndFrame - ASource.OriginStartFrame;
  DivideTimingProduct(LSpan, AFrame, ASource.FrameCount, LWhole, Result.Fraction);
  Result.Frame := ASource.OriginStartFrame + LWhole;
  Result.Divisor := ASource.FrameCount;
end;

function MapOriginFrame(const ASource: TSemanticSource; const AFrame: Int64;
  const ARoundUp: Boolean): Int64;
var
  LPosition: TOriginPosition;
begin
  LPosition := MapOriginPosition(ASource, AFrame);
  Result := LPosition.Frame;
  if ARoundUp and (LPosition.Fraction <> 0) then
  begin
    Inc(Result);
  end;
end;

function OriginBefore(const ALeft, ARight: TOriginPosition): Boolean;
begin
  if ALeft.Frame <> ARight.Frame then
  begin
    Result := ALeft.Frame < ARight.Frame;
  end
  else
  begin
    Result := CompareTimingFractions(ALeft.Fraction, ALeft.Divisor,
      ARight.Fraction, ARight.Divisor) < 0;
  end;
end;

procedure SemanticRunOriginRange(const ASource: TSemanticSource; const ARun: TSemanticRun;
  out AStartFrame, AEndFrame: Int64);
begin
  ValidatePreparation(ASource);
  Require((ARun.StartFrame >= 0) and (ARun.EndFrame > ARun.StartFrame) and
    (ARun.EndFrame <= ASource.FrameCount), 'Observed run cannot map outside its source');
  AStartFrame := MapOriginFrame(ASource, ARun.StartFrame, False);
  AEndFrame := MapOriginFrame(ASource, ARun.EndFrame, True);
end;

function LoadLayers(const ADefinition: TSemanticStyleDefinition;
  const AProgress: TWorkProgressCallback = nil): TLearnedLayers;
var
  LIndex: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ADefinition.Providers));
  try
    ReportWork(AProgress, 'semantic_load_providers', wuItems, 0, Length(Result));
    for LIndex := 0 to High(Result) do
    begin
      ReportWork(AProgress, 'semantic_load_providers', wuItems, LIndex, Length(Result));
      Result[LIndex].Model := DecodeWfcSequenceText(ADefinition.Providers[LIndex].ModelText);
      Result[LIndex].Constraints := ADefinition.Providers[LIndex].Constraints;
      Result[LIndex].Preferences := ADefinition.Providers[LIndex].Preferences;
    end;
    ReportWork(AProgress, 'semantic_load_providers', wuItems, Length(Result), Length(Result));
  except
    for LIndex := 0 to High(Result) do
    begin
      Result[LIndex].Model.Free;
    end;
    raise;
  end;
end;

procedure FreeLayers(const ALayers: TLearnedLayers);
var
  LIndex: Integer;
begin
  for LIndex := 0 to High(ALayers) do
  begin
    ALayers[LIndex].Model.Free;
  end;
end;

function Contracts(const ADefinition: TSemanticStyleDefinition): TProviderContracts;
var
  LIndex: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ADefinition.Providers));
  for LIndex := 0 to High(Result) do
  begin
    Result[LIndex] := CopyProviderContract(ADefinition.Providers[LIndex].Contract);
  end;
end;

function SemanticStyleVoiceLayout(const ADefinition: TSemanticStyleDefinition): TWfcMusicVoicesGraphConfig;
var
  LIndex: Integer;
begin
  Result := Default(TWfcMusicVoicesGraphConfig);
  Require(ADefinition.NamedVoices and (Length(ADefinition.Providers) >= 3) and
    (Length(ADefinition.VoiceRanges) >= 1), 'Semantic named voice layout is incomplete');
  if ADefinition.Instrumental.Enabled then
  begin
    Require(Length(ADefinition.Providers) = 3 + Length(ADefinition.VoiceRanges) +
      Length(ADefinition.Instrumental.Percussion),
      'Instrumental style requires harmony/rhythm/roles/context/drums in that order');
  end
  else
  begin
    Require(Length(ADefinition.VoiceRanges) = Length(ADefinition.Providers) - 2,
      'Semantic named voice layout is incomplete');
  end;
  Require(Length(ADefinition.Projections) = 0, 'Named voice dependencies are defined by its actual config');
  Require((ADefinition.Providers[0].Contract.Vocabulary = spvHarmony) and
    (ADefinition.Providers[1].Contract.Vocabulary = spvRhythm),
    'Named voice schema requires built-in harmony/rhythm codecs');
  Result.StepsPerOctave := 12;
  Result.HarmonyMode := ADefinition.HarmonyMode;
  Result.PairConstraints := Copy(ADefinition.VoicePairs);
  SetLength(Result.Voices, Length(ADefinition.VoiceRanges));
  for LIndex := 0 to High(Result.Voices) do
  begin
    Require(ADefinition.Providers[LIndex + 2].Contract.Vocabulary = spvVoice,
      'Named voice schema requires built-in voice codecs; caller traits use generic layers');
    Result.Voices[LIndex].MinPitch := ADefinition.VoiceRanges[LIndex].MinimumPitch;
    Result.Voices[LIndex].MaxPitch := ADefinition.VoiceRanges[LIndex].MaximumPitch;
  end;
end;

function VoiceConfig(const ADefinition: TSemanticStyleDefinition;
  const ALayers: TLearnedLayers): TWfcMusicVoicesGraphConfig;
var I: Integer;
begin
  Require(Length(ALayers) = Length(ADefinition.Providers), 'Semantic model inventory differs');
  Result := SemanticStyleVoiceLayout(ADefinition);
  Result.HarmonyModel := ALayers[0].Model;
  Result.RhythmModel := ALayers[1].Model;
  for I := 0 to High(Result.Voices) do Result.Voices[I].Model := ALayers[I + 2].Model;
end;

function SemanticStylePolicies(const ADefinition: TSemanticStyleDefinition): TInstrumentalProviderPolicies;
var P: Integer;
begin
  Result := nil;
  Require(ADefinition.Instrumental.Enabled, 'Instrumental policy requires its actual binding');
  SetLength(Result, Length(ADefinition.Providers));
  for P := 0 to High(Result) do
  begin
    Result[P].Key := ADefinition.Providers[P].Contract.Name;
    if ADefinition.Providers[P].Contract.Vocabulary = spvVoice then
      Result[P].Key := ADefinition.Providers[P].Contract.RoleId;
    if ADefinition.Providers[P].Contract.Vocabulary = spvMusicalContext then
      Result[P].Key := MusicalContextPassName;
    Result[P].Constraints := CopyVoiceTokenConstraints(ADefinition.Providers[P].Constraints);
    Result[P].Preferences := Copy(ADefinition.Providers[P].Preferences);
    Result[P].Scopes := CopyInstrumentalScopes(ADefinition.Providers[P].Scopes);
  end;
end;

constructor TSemanticInstrumentalStream.Create(const ADefinition: TSemanticStyleDefinition;
  const AOptions: TInstrumentalStreamOptions;
  const ADecisionSink: TMusicDecisionSink; const AGraph: TBusGraph;
  const AProgress: TWorkProgressCallback);
var
  LConfig: TWfcMusicVoicesGraphConfig;
  LRecipe: TSemanticInstrumentalRecipe;
  LRoles: TInstrumentalRoles;
  LDrums: TPercussionDefinitions;
  LMasks: TVoiceMasks;
  LPreferences: TVoicePreferences;
  LContextIndex: Integer;
  LPolicies: TInstrumentalProviderPolicies;
  LHarmonyInstId, LLeadInstId: String;
  LContextSamples: TWeightedSequenceSamples;
  LPreHarmony, LPreAnchor: TWfcSequenceModel;
  LHasControls: Boolean;
  I: Integer;
begin
  inherited Create;
  Require(ADefinition.Instrumental.Enabled, 'Style has no instrumental binding');
  LRecipe := ADefinition.Instrumental;
  LRecipe.Options := AOptions;
  Require((Length(LRecipe.LabelText) > 0) and (Length(LRecipe.LabelText) <= 1024) and
    (Length(LRecipe.Origin) > 0), 'Instrumental style requires a caller label and actual material origin');
  if AGraph <> nil then
    Require(AGraph.SampleRate = LRecipe.SampleRate,
      'Caller mixer sample rate differs from the saved instrumental style');
  FLayers := LoadLayers(ADefinition, AProgress);
  LConfig := VoiceConfig(ADefinition, FLayers);
  LContextIndex := 2 + Length(LConfig.Voices);
  Require(ADefinition.Providers[LContextIndex].Contract.Vocabulary = spvMusicalContext,
    'Instrumental context slot requires the musical-context codec');
  Require(Length(LRecipe.Instruments) = Length(LConfig.Voices),
    'Instrumental recipes must match the actual pitched role count');
  Require(Length(LRecipe.Mix.Parts) = Length(LConfig.Voices) + Length(LRecipe.Percussion),
    'Instrumental mix must include every pitched and drum part');
  Require(LRecipe.Options.TailFrames >= SampleFramesFromSeconds(LRecipe.Mix.TailSeconds,
    LRecipe.SampleRate, frCeiling), 'Instrumental stream tail is shorter than its saved mix tail');
  Require((LRecipe.Options.TicksPerQuarter = ADefinition.Providers[0].Contract.TicksPerQuarter) and
    (LRecipe.Options.StepTicks = ADefinition.Providers[0].Contract.TimeGrid.TicksPerCell),
    'Instrumental performance clock differs from the provider schema');
  FOwnsGraph := AGraph = nil;
  FGraph := AGraph;
  if FOwnsGraph then FGraph := CreateStemMixGraph(LRecipe.Mix, LRecipe.SampleRate);
  SetLength(FBanks, Length(LRecipe.Instruments));
  SetLength(LRoles, Length(FBanks));
  for I := 0 to High(FBanks) do
  begin
    Require((Length(ADefinition.Providers[1].Contract.RoleOrder) = Length(FBanks)) and
      (Length(ADefinition.Providers[LContextIndex].Contract.RoleOrder) = Length(FBanks)) and
      (ADefinition.Providers[1].Contract.RoleOrder[I] =
        ADefinition.Providers[I + 2].Contract.RoleId) and
      (ADefinition.Providers[LContextIndex].Contract.RoleOrder[I] =
        ADefinition.Providers[I + 2].Contract.RoleId),
      'Instrumental rhythm/context role order differs from the pitched bindings');
    ReportWork(AProgress, 'semantic_instrumental_parts', wuItems, I, Length(FBanks));
    FBanks[I] := TRecipeInstrument.Create(LRecipe.Instruments[I], LRecipe.SampleRate);
    LRoles[I].Name := ADefinition.Providers[I + 2].Contract.RoleId;
    LRoles[I].InstrumentId := String(LRecipe.Instruments[I].Id);
    LRoles[I].Instrument := FBanks[I].Instrument;
    LRoles[I].OutputBus := I;
  end;
  LDrums := CopyPercussionDefinitions(LRecipe.Percussion);
  for I := 0 to High(LDrums) do
  begin
    Require(ADefinition.Providers[LContextIndex + 1 + I].Contract.Vocabulary = spvPercussion,
      'Instrumental drum slot requires the percussion codec');
    Require((LDrums[I].OutputBus = Length(LRoles) + I) and
      (LDrums[I].Name = ADefinition.Providers[LContextIndex + 1 + I].Contract.Name),
      'Instrumental drum name or output bus differs from its provider/part order');
    LDrums[I].Model := FLayers[LContextIndex + 1 + I].Model;
  end;
  if AOptions.OrchestrationConfig.Enabled and (Length(LDrums) = 3) then
  begin
    if AOptions.OrchestrationConfig.DefaultKit <> LDrums[0].Settings.Character then
    begin
      LHarmonyInstId := '';
      LLeadInstId := '';
      if Length(LRecipe.Instruments) > 1 then LHarmonyInstId := String(LRecipe.Instruments[1].Id);
      if Length(LRecipe.Instruments) > 2 then LLeadInstId := String(LRecipe.Instruments[2].Id);
      ApplyAdaptivePercussionProfile(LDrums, LRecipe.Options.AcousticProfile,
        LRecipe.SampleRate, LHarmonyInstId, LLeadInstId,
        PercussionCharacterKey(AOptions.OrchestrationConfig.DefaultKit));
    end;
  end
  else if LRecipe.Options.EnableProductionGraph and LRecipe.Options.AcousticProfile.Valid and
    (Length(LDrums) = 3) and (LDrums[0].Settings.Character = pcStandard) then
  begin
    LHarmonyInstId := '';
    LLeadInstId := '';
    if Length(LRecipe.Instruments) > 1 then LHarmonyInstId := String(LRecipe.Instruments[1].Id);
    if Length(LRecipe.Instruments) > 2 then LLeadInstId := String(LRecipe.Instruments[2].Id);
    ApplyAdaptivePercussionProfile(LDrums, LRecipe.Options.AcousticProfile,
      LRecipe.SampleRate, LHarmonyInstId, LLeadInstId);
  end;
  SetLength(LMasks, Length(FLayers));
  SetLength(LPreferences, Length(FLayers));
  for I := 0 to High(FLayers) do
  begin
    LMasks[I] := FLayers[I].Constraints;
    LPreferences[I] := FLayers[I].Preferences;
  end;
  LPolicies := nil;
  LHasControls := DefinitionHasScopes(ADefinition);
  if (not LHasControls) and (LRecipe.Options.ContextBinding = icbChordRhythm) then
    for I := 0 to High(ADefinition.Providers) do
      if (Length(ADefinition.Providers[I].Constraints) > 0) or
         (Length(ADefinition.Providers[I].Preferences) > 0) then
      begin
        LHasControls := True;
        Break;
      end;
  if LHasControls then
  begin
    LPolicies := SemanticStylePolicies(ADefinition);
    LMasks := nil; LPreferences := nil;
  end;
  { If a dense blended corpus stepped the 5-way Cartesian musical-context model
    down to Order 1 while harmony/voices remain Order >= 2, project the retained
    weighted context runs into the smaller (harmony, chord-voice) quotient BEFORE
    Order-2 Markov learning so both AOwnedHarmony and AOwnedAnchor stay at full
    Order 2 with zero state overflow and 100% cross-pass consistency! }
  LPreHarmony := nil;
  LPreAnchor := nil;
  if (LRecipe.Options.ContextBinding = icbChordRhythm) and (Length(LRoles) >= 3) and
    (FLayers[LContextIndex].Model.Order < LConfig.HarmonyModel.Order) and
    (Length(ADefinition.Runs) > 0) then
  begin
    SetLength(LContextSamples, Length(ADefinition.Runs));
    for I := 0 to High(ADefinition.Runs) do
    begin
      LContextSamples[I].Tokens := ADefinition.Runs[I].Tokens[LContextIndex];
      LContextSamples[I].Weight := ADefinition.Runs[I].Weights[LContextIndex];
    end;
    BuildChordRhythmQuotientModelsFromSamples(LContextSamples, LConfig.HarmonyModel.Order,
      MaximumSemanticStyleObservations, LPreHarmony, LPreAnchor, AProgress);
  end;
  try
    FStream := TInstrumentalMusicStream.Create(LConfig, LRoles, LDrums, FGraph,
      LRecipe.Options, FLayers[LContextIndex].Model, ADecisionSink, LRecipe.Form, nil,
      LMasks, LPreferences, LRecipe.Expression, LPolicies, AProgress,
      LPreHarmony, LPreAnchor);
    LPreHarmony := nil;
    LPreAnchor := nil;
  except
    LPreAnchor.Free;
    LPreHarmony.Free;
    raise;
  end;
  ReportWork(AProgress, 'semantic_instrumental_ready', wuItems, 1, 1);
end;

destructor TSemanticInstrumentalStream.Destroy;
var I: Integer;
begin
  FStream.Free;
  if FOwnsGraph then FGraph.Free;
  for I := 0 to High(FBanks) do
  begin
    FBanks[I].Free;
  end;
  FreeLayers(FLayers);
  inherited Destroy;
end;

function TSemanticStyle.CreateInstrumentalStream(
  const AProgress: TWorkProgressCallback): TSemanticInstrumentalStream;
begin
  Result := TSemanticInstrumentalStream.Create(FDefinition,
    FDefinition.Instrumental.Options, nil, nil, AProgress);
end;

function TSemanticStyle.CreateInstrumentalStream(const AOptions: TInstrumentalStreamOptions;
  const ADecisionSink: TMusicDecisionSink; const AGraph: TBusGraph;
  const AProgress: TWorkProgressCallback): TSemanticInstrumentalStream;
begin
  Result := TSemanticInstrumentalStream.Create(FDefinition, AOptions,
    ADecisionSink, AGraph, AProgress);
end;

function TSemanticStyle.CreateSession(const ASeed: Integer;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback): TCompatibleProviderSession;
var
  LLayers: TLearnedLayers;
  LOptions: TLayerGenerationOptions;
begin
  Require(not FDefinition.NamedVoices, 'Named semantic graph requires CreateVoiceSession');
  ReportWork(AProgress, 'semantic_prepare_session', wuItems, 0, 2);
  LLayers := LoadLayers(FDefinition, AProgress);
  try
    LOptions := DefaultLayerGenerationOptions;
    LOptions.Seed := ASeed;
    ReportWork(AProgress, 'semantic_prepare_session', wuItems, 1, 2);
    Result := TCompatibleProviderSession.Create(LLayers, FDefinition.Projections,
      Contracts(FDefinition), LOptions, ARegistry, AAdmission, AProgress);
    try
      ReportWork(AProgress, 'semantic_prepare_session', wuItems, 2, 2);
    except
      Result.Free;
      raise;
    end;
  finally
    FreeLayers(LLayers);
  end;
end;

function TSemanticStyle.CreateVoiceSession(const ASeed: Integer;
  const AProgress: TWorkProgressCallback): TNamedVoiceSession;
var
  LLayers: TLearnedLayers;
  LConfig: TWfcMusicVoicesGraphConfig;
  LNames: TLayerNames;
  LOptions: TVoiceSessionOptions;
  LIndex: Integer;
  LSession: TNamedVoiceSession;
begin
  Require(not FDefinition.Instrumental.Enabled,
    'Complete instrumental style requires CreateInstrumentalStream');
  ReportWork(AProgress, 'semantic_prepare_voice_session', wuItems, 0, 2);
  LLayers := LoadLayers(FDefinition, AProgress);
  try
    LConfig := VoiceConfig(FDefinition, LLayers);
    SetLength(LNames, Length(LConfig.Voices));
    for LIndex := 0 to High(LNames) do
    begin
      LNames[LIndex] := FDefinition.Providers[LIndex + 2].Contract.RoleId;
    end;
    LOptions := DefaultVoiceSessionOptions;
    LOptions.Seed := ASeed;
    LOptions.CellCount := FDefinition.Providers[0].Contract.Scope.CellCount;
    LOptions.TicksPerQuarter := FDefinition.Providers[0].Contract.TicksPerQuarter;
    LOptions.StepTicks := FDefinition.Providers[0].Contract.TimeGrid.TicksPerCell;
    LOptions.RequireObservedEnd := FDefinition.Providers[0].Contract.Scope.Extent = wseWhole;
    ReportWork(AProgress, 'semantic_prepare_voice_session', wuItems, 1, 2);
    LSession := TNamedVoiceSession.Create(LConfig, LNames, LOptions, Contracts(FDefinition));
    try
      for LIndex := 0 to High(LLayers) do
      begin
        LSession.SetConstraints(LSession.ProviderName(LIndex), LLayers[LIndex].Constraints);
        LSession.SetPreferences(LSession.ProviderName(LIndex), LLayers[LIndex].Preferences);
      end;
      ReportWork(AProgress, 'semantic_prepare_voice_session', wuItems, 2, 2);
      Result := LSession;
    except
      LSession.Free;
      raise;
    end;
  finally
    FreeLayers(LLayers);
  end;
end;

function RunBoundary(const ARun: TSemanticRun; const AProvider, ACell: Integer): Integer;
var
  LValue: Int64;
begin
  if Length(ARun.TimeGrids[AProvider].Boundaries) > 0 then
  begin
    Result := ARun.TimeGrids[AProvider].Boundaries[ACell];
  end
  else
  begin
    LValue := Int64(ARun.TimeGrids[AProvider].OriginTick) +
      Int64(ACell) * ARun.TimeGrids[AProvider].TicksPerCell;
    Require((LValue >= 0) and (LValue <= High(Integer)), 'Observed run boundary overflows tick domain');
    Result := Integer(LValue);
  end;
end;

procedure ValidateRunClock(const ARun: TSemanticRun; const ASource: TSemanticSource;
  const AProgress: TWorkProgressCallback; var AVisited: Int64);
var
  LProvider: Integer;
  LCell: Integer;
  LMaximum: Integer;
  LClock: TTempoMap;
begin
  Require(Length(ARun.TimeGrids) = Length(ARun.Tokens), 'Observed run requires an explicit grid per provider');
  LMaximum := 0;
  for LProvider := 0 to High(ARun.Tokens) do
  begin
    if Length(ARun.Tokens[LProvider]) = 0 then
    begin
      Require((ARun.TimeGrids[LProvider].OriginTick = 0) and
        (ARun.TimeGrids[LProvider].TicksPerCell = 0) and
        (Length(ARun.TimeGrids[LProvider].Boundaries) = 0), 'Absent observed provider must omit its grid');
      Continue;
    end;
    if Length(ARun.TimeGrids[LProvider].Boundaries) = 0 then
    begin
      Require((ARun.TimeGrids[LProvider].OriginTick >= 0) and
        (ARun.TimeGrids[LProvider].TicksPerCell > 0), 'Observed uniform grid is invalid');
    end
    else
    begin
      Require((Length(ARun.TimeGrids[LProvider].Boundaries) = Length(ARun.Tokens[LProvider]) + 1) and
        (ARun.TimeGrids[LProvider].OriginTick = 0) and (ARun.TimeGrids[LProvider].TicksPerCell = 0),
        'Observed partition geometry is invalid');
    end;
    for LCell := 0 to High(ARun.Tokens[LProvider]) do
    begin
      Require((RunBoundary(ARun, LProvider, LCell) >= 0) and
        (RunBoundary(ARun, LProvider, LCell + 1) > RunBoundary(ARun, LProvider, LCell)),
        'Observed provider boundaries must strictly increase');
      Inc(AVisited);
      if AVisited mod 256 = 0 then
      begin
        ReportWork(AProgress, 'semantic_validate_clock_cells', wuItems, AVisited, 0);
      end;
    end;
    if RunBoundary(ARun, LProvider, Length(ARun.Tokens[LProvider])) > LMaximum then
    begin
      LMaximum := RunBoundary(ARun, LProvider, Length(ARun.Tokens[LProvider]));
    end;
  end;
  Require((ARun.ClockStartTick >= 0) and
    (ARun.ClockStartTick <= High(Integer) - LMaximum), 'Observed clock origin exceeds the tick budget');
  LClock := TTempoMap.Create(ARun.TicksPerQuarter,
    ARun.ClockStartTick + LMaximum, ARun.TempoChanges);
  try
    Require(LClock.FrameAtTick(ARun.ClockStartTick + LMaximum, ASource.SampleRate,
      ARun.ClockRounding) - LClock.FrameAtTick(ARun.ClockStartTick, ASource.SampleRate,
      ARun.ClockRounding) = ARun.EndFrame - ARun.StartFrame,
      'Observed PPQ/tempo clock does not reproduce its original source-frame extent');
  finally
    LClock.Free;
  end;
end;

procedure ValidateMappedRun(const ADefinition: TSemanticStyleDefinition;
  const ALayers: TLearnedLayers; const ARun: TSemanticRun;
  const AProgress: TWorkProgressCallback; var AVisited: Int64);
var
  LSubset: TLearnedLayers;
  LNames: TLayerNames;
  LIndices: array of Integer;
  LMaps: TLayerProjections;
  LOptions: TLayerGenerationOptions;
  LIndex: Integer;
  LNew: Integer;
  LCell: Integer;
  LMap: TLayerProjection;
  LSession: TLearnedLayerSession;
  LGenerated: TLayerSequences;
  LReport: TGraphNegotiationReport;
begin
  LSubset := nil;
  LMaps := nil;
  LOptions := DefaultLayerGenerationOptions;
  SetLength(LIndices, Length(ALayers));
  for LIndex := 0 to High(ALayers) do
  begin
    LIndices[LIndex] := -1;
    if Length(ARun.Tokens[LIndex]) = 0 then
    begin
      Continue;
    end;
    LNew := Length(LSubset);
    LIndices[LIndex] := LNew;
    SetLength(LSubset, LNew + 1);
    SetLength(LNames, LNew + 1);
    SetLength(LOptions.Scopes, LNew + 1);
    SetLength(LOptions.TimeGrids, LNew + 1);
    LNames[LNew] := ADefinition.Providers[LIndex].Contract.Name;
    LSubset[LNew].Model := ALayers[LIndex].Model;
    LOptions.Scopes[LNew] := MakeLayerScope(Length(ARun.Tokens[LIndex]), wseWhole);
    LOptions.TimeGrids[LNew] := ARun.TimeGrids[LIndex];
    SetLength(LSubset[LNew].Constraints, Length(ARun.Tokens[LIndex]));
    for LCell := 0 to High(ARun.Tokens[LIndex]) do
    begin
      LSubset[LNew].Constraints[LCell] := MakeWfcSequenceTokenConstraint(LCell, [ARun.Tokens[LIndex][LCell]]);
      Inc(AVisited);
      if AVisited mod 256 = 0 then
      begin
        ReportWork(AProgress, 'semantic_prepare_constraints', wuItems, AVisited, 0);
      end;
    end;
  end;
  for LMap in ADefinition.Projections do
  begin
    Require((LIndices[LMap.Provider] < 0) = (LIndices[LMap.Consumer] < 0),
      'Observed joint provider pair must be present or absent together');
    if LIndices[LMap.Provider] < 0 then
    begin
      Continue;
    end;
    Require(ARun.Weights[LMap.Provider] = ARun.Weights[LMap.Consumer], 'Observed mapped contributions must remain paired');
    LNew := Length(LMaps);
    SetLength(LMaps, LNew + 1);
    LMaps[LNew] := LMap;
    LMaps[LNew].Provider := LIndices[LMap.Provider];
    LMaps[LNew].Consumer := LIndices[LMap.Consumer];
  end;
  LSession := TLearnedLayerSession.Create(LSubset, LMaps, LNames, LOptions);
  try
    Require(LSession.TryGenerate(LGenerated, LReport), 'Observed run violates actual mapped projection/coverage relationships');
  finally
    LSession.Free;
  end;
end;

function ObservedPair(const ARun: TSemanticRun; const AProjection: TLayerProjection;
  const ASource, ATarget: String; const AProgress: TWorkProgressCallback;
  var AVisited: Int64): Boolean;
var
  LProviderCell: Integer;
  LConsumerCell: Integer;
  LMapped: Boolean;
begin
  Result := False;
  for LConsumerCell := 0 to High(ARun.Tokens[AProjection.Consumer]) do
  begin
    for LProviderCell := 0 to High(ARun.Tokens[AProjection.Provider]) do
    begin
      Inc(AVisited);
      if AVisited mod 4096 = 0 then
        ReportWork(AProgress, 'semantic_validate_pairs', wuItems, AVisited, 0);
      case AProjection.TimeMapping of
        ltmCellIndex: LMapped := LProviderCell = LConsumerCell;
        ltmStartTick: LMapped :=
          (RunBoundary(ARun, AProjection.Provider, LProviderCell) <= RunBoundary(ARun, AProjection.Consumer, LConsumerCell)) and
          (RunBoundary(ARun, AProjection.Provider, LProviderCell + 1) > RunBoundary(ARun, AProjection.Consumer, LConsumerCell));
      else
        LMapped := (RunBoundary(ARun, AProjection.Provider, LProviderCell) < RunBoundary(ARun, AProjection.Consumer, LConsumerCell + 1)) and
          (RunBoundary(ARun, AProjection.Provider, LProviderCell + 1) > RunBoundary(ARun, AProjection.Consumer, LConsumerCell));
      end;
      if LMapped and (ARun.Tokens[AProjection.Provider][LProviderCell] = ASource) and
        (ARun.Tokens[AProjection.Consumer][LConsumerCell] = ATarget) then
      begin
        Exit(True);
      end;
    end;
  end;
end;

procedure ValidateContextSources(const AContext: TContextProfile;
  const ASources: TSemanticSources; const ADepth: Integer;
  const AProgress: TWorkProgressCallback);
var
  LDimension: TContextDimension;
  LBundle: TContextLearningBundle;
  LEvidence: TContextEvidenceArray;
  LSource: Integer;
  LOther: Integer;
  LFound: Boolean;
  LParent: TContextProfile;
begin
  Require(ADepth <= 8, 'Embedded context ancestry exceeds exposure audit bound');
  for LDimension := Low(TContextDimension) to High(TContextDimension) do
  begin
    LBundle := AContext.CopyBundle(LDimension);
    try
      LEvidence := LBundle.CopyEvidence;
      ReportWork(AProgress, 'semantic_embedded_context_sources', wuItems,
        0, Length(LEvidence), ADepth);
      for LSource := 0 to High(LEvidence) do
      begin
        LFound := False;
        for LOther := 0 to High(ASources) do
        begin
          if LEvidence[LSource].SourceSha256 = ASources[LOther].Sha256 then
          begin
            LFound := (ASources[LOther].Split = ssTraining) and
              ([seTraining, seVocabulary] <= ASources[LOther].Exposure);
          end;
        end;
        Require(LFound, 'Embedded context selection or ancestry lacks source/exposure binding');
        ReportWork(AProgress, 'semantic_embedded_context_sources', wuItems,
          LSource + 1, Length(LEvidence), ADepth);
      end;
    finally
      LBundle.Free;
    end;
    if AContext.IsSelection then
    begin
      LParent := AContext.CopyParent(LDimension);
      try
        ValidateContextSources(LParent, ASources, ADepth + 1, AProgress);
      finally
        LParent.Free;
      end;
    end;
  end;
end;

procedure ValidateSoundAncestry(const ASound: TWaveStyleProfile;
  const ASources: TSemanticSources; const ADepth: Integer;
  const AProgress: TWorkProgressCallback);
var
  LSource: Integer;
  LOther: Integer;
  LSide: Integer;
  LFound: Boolean;
  LContext: TContextProfile;
  LParent: TWaveStyleProfile;
begin
  Require(ADepth <= 8, 'Embedded sound ancestry exceeds exposure audit bound');
  ReportWork(AProgress, 'semantic_embedded_sound_sources', wuItems,
    0, ASound.SourceCount, ADepth);
  for LSource := 0 to ASound.SourceCount - 1 do
  begin
    LFound := False;
    for LOther := 0 to High(ASources) do
    begin
      if ASound.EvidenceAt(LSource).Source.Sha256 = ASources[LOther].Sha256 then
      begin
        LFound := (ASources[LOther].Split = ssTraining) and
          ([seTraining, seVocabulary] <= ASources[LOther].Exposure) and
          (ASources[LOther].SampleRate = ASound.EvidenceAt(LSource).Source.SampleRate) and
          (ASources[LOther].FrameCount = ASound.EvidenceAt(LSource).Source.FrameCount);
      end;
    end;
    Require(LFound, 'Embedded sound contribution or ancestry lacks source/exposure binding');
    ReportWork(AProgress, 'semantic_embedded_sound_sources', wuItems,
      LSource + 1, ASound.SourceCount, ADepth);
  end;
  LContext := ASound.CopyContext;
  try
    ValidateContextSources(LContext, ASources, 1, AProgress);
  finally
    LContext.Free;
  end;
  for LSide := 0 to 1 do
  begin
    ReportWork(AProgress, 'semantic_embedded_sound_parents', wuItems, LSide, 2, ADepth);
    LParent := ASound.CopyParent(LSide);
    if LParent <> nil then
    begin
      try
        ValidateSoundAncestry(LParent, ASources, ADepth + 1, AProgress);
      finally
        LParent.Free;
      end;
    end;
  end;
  ReportWork(AProgress, 'semantic_embedded_sound_parents', wuItems, 2, 2, ADepth);
end;

function SemanticGcd(const ALeft, ARight: Int64): Int64;
var
  LLeft: Int64;
  LRight: Int64;
  LRemainder: Int64;
begin
  LLeft := ALeft;
  LRight := ARight;
  while LRight <> 0 do
  begin
    LRemainder := LLeft mod LRight;
    LLeft := LRight;
    LRight := LRemainder;
  end;
  Result := LLeft;
end;

procedure WriteOriginPosition(const AIO: TStyleIO; const APosition: TOriginPosition);
var
  LGcd: Int64;
begin
  LGcd := SemanticGcd(APosition.Fraction, APosition.Divisor);
  AIO.Q(APosition.Frame);
  AIO.Q(APosition.Fraction div LGcd);
  AIO.Q(APosition.Divisor div LGcd);
end;

function RunEvidenceIdentity(const ADefinition: TSemanticStyleDefinition;
  const ARunIndex, AProvider: Integer;
  const AProgress: TWorkProgressCallback): String;
var
  LRun: TSemanticRun;
  LSource: TSemanticSource;
  LIO: TStyleIO;
  LClock: TTempoMap;
  LCell: Integer;
  LMaximum: Integer;
  LFrame: Int64;
begin
  LRun := ADefinition.Runs[ARunIndex];
  if Length(LRun.Tokens[AProvider]) = 0 then
  begin
    Exit('');
  end;
  LSource := ADefinition.Sources[LRun.SourceIndex];
  LIO := TStyleIO.Create(nil, False, AProgress);
  LClock := nil;
  try
    LIO.Text('semantic.original.provider.evidence.v2');
    if LSource.OriginSha256 <> '' then
    begin
      LIO.Text('content-sha256');
      LIO.Text(LSource.OriginSha256);
    end
    else
    begin
      LIO.Text('metadata-snapshot');
      LIO.Text(LSource.OriginMetadataIdentity);
    end;
    LIO.Text(ADefinition.Providers[AProvider].ExtractionPolicy);
    LIO.Text(ADefinition.Providers[AProvider].VocabularySha256);
    LIO.N(LSource.SampleRate);
    LIO.N(LRun.TicksPerQuarter);
    LIO.N(LRun.ClockStartTick);
    LIO.N(Ord(LRun.ClockRounding));
    LIO.N(Length(LRun.TempoChanges));
    for LCell := 0 to High(LRun.TempoChanges) do
    begin
      LIO.N(LRun.TempoChanges[LCell].Tick);
      LIO.N(LRun.TempoChanges[LCell].MicrosecondsPerQuarter);
    end;
    LIO.N(LRun.TimeGrids[AProvider].OriginTick);
    LIO.N(LRun.TimeGrids[AProvider].TicksPerCell);
    LIO.N(Length(LRun.TimeGrids[AProvider].Boundaries));
    for LCell := 0 to High(LRun.TimeGrids[AProvider].Boundaries) do
    begin
      LIO.N(LRun.TimeGrids[AProvider].Boundaries[LCell]);
    end;
    WriteOriginPosition(LIO, MapOriginPosition(LSource, LRun.StartFrame));
    WriteOriginPosition(LIO, MapOriginPosition(LSource, LRun.EndFrame));
    LMaximum := 0;
    for LCell := 0 to High(LRun.Tokens) do
    begin
      if (Length(LRun.Tokens[LCell]) > 0) and
        (RunBoundary(LRun, LCell, Length(LRun.Tokens[LCell])) > LMaximum) then
      begin
        LMaximum := RunBoundary(LRun, LCell, Length(LRun.Tokens[LCell]));
      end;
    end;
    LClock := TTempoMap.Create(LRun.TicksPerQuarter,
      LRun.ClockStartTick + LMaximum, LRun.TempoChanges);
    for LCell := 0 to Length(LRun.Tokens[AProvider]) do
    begin
      LFrame := Int64(LRun.StartFrame) + LClock.FrameAtTick(LRun.ClockStartTick +
        RunBoundary(LRun, AProvider, LCell), LSource.SampleRate, LRun.ClockRounding) -
        LClock.FrameAtTick(LRun.ClockStartTick, LSource.SampleRate, LRun.ClockRounding);
      Require((LFrame >= LRun.StartFrame) and (LFrame <= LRun.EndFrame),
        'Provider evidence boundary exceeds original run');
      WriteOriginPosition(LIO, MapOriginPosition(LSource, LFrame));
      if LCell < Length(LRun.Tokens[AProvider]) then
      begin
        LIO.Text(LRun.Tokens[AProvider][LCell]);
      end;
    end;
    Result := Sha256Bytes(LIO.Bytes, AProgress);
  finally
    LClock.Free;
    LIO.Free;
  end;
end;

procedure ValidateInstrumentalDefinition(const ADefinition: TSemanticStyleDefinition;
  const ALayers: TLearnedLayers; const AInheritedJoints: Boolean;
  const AProgress: TWorkProgressCallback; const ACheckObservations: Boolean = True);
var
  LOwner: TSemanticInstrumentalStream;
  LContext: TMusicalContextCell;
  LSingle: TWfcMusicEnsembleFrame;
  LRows: TLayerPositionPreferences;
  LRun: TSemanticRun;
  LContextIndex: Integer;
  LProvider: Integer;
  LCell: Integer;
  LRole: Integer;
  LCount: Integer;
begin
  Require(Length(ADefinition.Sounds) = 0,
    'Instrumental styles use primary recipes rather than legacy measured-sound slots');
  LContextIndex := 2 + Length(ADefinition.VoiceRanges);
  for LProvider := 0 to High(ALayers) do
  begin
    Require((ADefinition.Providers[LProvider].Contract.TicksPerQuarter =
      ADefinition.Instrumental.Options.TicksPerQuarter) and
      (ADefinition.Providers[LProvider].Contract.TimeGrid.TicksPerCell =
      ADefinition.Instrumental.Options.StepTicks) and
      (ADefinition.Providers[LProvider].Contract.TimeGrid.OriginTick = 0) and
      (Length(ADefinition.Providers[LProvider].Contract.TimeGrid.Boundaries) = 0),
      'Instrumental providers require the same explicit uniform cell clock');
    if Length(ALayers[LProvider].Preferences) > 0 then
    begin
      SetLength(LRows, 1);
      LRows[0] := MakeLayerPositionPreference(0, ALayers[LProvider].Preferences);
      ValidateSequencePositionPreferences(ALayers[LProvider].Model, 1, LRows, AProgress);
    end;
  end;
  LOwner := TSemanticInstrumentalStream.Create(ADefinition,
    ADefinition.Instrumental.Options, nil, nil, AProgress);
  LOwner.Free;
  if not ACheckObservations then Exit;
  { Original rows are declared observations, including Experimental proposals.
    Verify their actual context/voice/drum relationships without a benchmark gate
    or rendering source PCM during persistence. }
  for LRun in ADefinition.Runs do
  begin
    LCount := Length(LRun.Tokens[0]);
    Require(LCount > 0, 'Instrumental observed run requires complete joint rows');
    for LProvider := 0 to High(ALayers) do
    begin
      Require((Length(LRun.Tokens[LProvider]) = LCount) and
        (AInheritedJoints or (LRun.Weights[LProvider] = LRun.Weights[0])),
        'Instrumental source observation loses joint rows or training weight');
      for LCell := 0 to LCount do
      begin
        Require(RunBoundary(LRun, LProvider, LCell) = RunBoundary(LRun, 0, LCell),
          'Instrumental observed provider rows have different timing');
      end;
    end;
    for LCell := 0 to LCount - 1 do
    begin
      ReportWork(AProgress, 'semantic_instrumental_observations', wuItems, LCell, LCount);
      LContext := DecodeMusicalContextToken(LRun.Tokens[LContextIndex][LCell]);
      Require(EncodeWfcMusicPitchClassSet(ProjectWfcMusicEnsembleFrameToPitchClassSet(
        LContext.Frame, 12)) = LRun.Tokens[0][LCell],
        'Observed musical context differs from its harmony row');
      Require(EncodeWfcMusicRhythmFrame(ProjectWfcMusicEnsembleFrameToRhythm(
        LContext.Frame)) = LRun.Tokens[1][LCell],
        'Observed musical context differs from its rhythm row');
      Require(Length(LContext.Frame.Voices) = Length(ADefinition.VoiceRanges),
        'Observed musical context has the wrong role count');
      SetLength(LSingle.Voices, 1);
      for LRole := 0 to High(ADefinition.VoiceRanges) do
      begin
        LSingle.Voices[0] := LContext.Frame.Voices[LRole];
        Require(EncodeWfcMusicEnsembleFrame(LSingle) = LRun.Tokens[LRole + 2][LCell],
          'Observed musical context differs from its pitched role row');
      end;
      for LProvider := LContextIndex + 1 to High(ALayers) do
      begin
        PercussionVelocity(LRun.Tokens[LProvider][LCell]);
      end;
    end;
  end;
end;

procedure ValidateCorpusEvidence(const ADefinition: TSemanticStyleDefinition;
  const AInherited: Boolean; const AProgress: TWorkProgressCallback);
var
  LEvidence: TSemanticCorpusEvidence;
  LUsed: TMusicalCorpusCoverages;
  LVocabularies: TMusicalProviderVocabularies;
  LContribution: TMusicalCorpusContribution;
  LSource: Integer;
  I: Integer;
  J: Integer;
begin
  LEvidence := ADefinition.Corpus;
  if LEvidence.RevisionIdentity = '' then
  begin
    Require((Length(LEvidence.Sources) = 0) and (Length(LEvidence.Selections) = 0) and
      (Length(LEvidence.Coverage) = 0) and (Length(LEvidence.Contributions) = 0) and
      (Length(LEvidence.RoleNames) = 0) and (Length(LEvidence.ProviderNames) = 0),
      'Corpus context requires its actual revision identity');
    Exit;
  end;
  CheckIdentity(LEvidence.RevisionIdentity);
  Require(ADefinition.Instrumental.Enabled and not AInherited and
    (Length(LEvidence.Sources) = Length(ADefinition.Sources)) and
    (Length(LEvidence.Coverage) = Length(LEvidence.Sources)) and
    (Length(LEvidence.Contributions) = Length(ADefinition.Runs)) and
    (Length(LEvidence.RoleNames) = Length(ADefinition.VoiceRanges)) and
    (Length(LEvidence.ProviderNames) = Length(ADefinition.Providers)),
    'Corpus context differs from its complete instrumental source snapshot');
  SetLength(LUsed, Length(LEvidence.Sources));
  for I := 0 to High(LEvidence.Sources) do
    with LEvidence.Sources[I] do
    begin
      Require((Sha256 = ADefinition.Sources[I].Sha256) and
        (GroupId = ADefinition.Sources[I].GroupId) and
        (SampleRate = ADefinition.Sources[I].SampleRate) and
        (FrameCount = ADefinition.Sources[I].FrameCount) and
        (TrainingWeight >= 1) and (TrainingWeight <= 16),
        'Corpus source context changes actual geometry or teaching influence');
      if OriginIdentity <> '' then
        Require(Pos(OriginIdentity, String(DecodeUTF8Text(
          ADefinition.Sources[I].PreparationEvidence, 65536, True, True))) > 0,
          'Corpus source context loses the independent excerpt origin');
    end;
  for I := 0 to High(LEvidence.RoleNames) do
    Require(LEvidence.RoleNames[I] = ADefinition.Providers[I + 2].Contract.RoleId,
      'Corpus context changes the actual ordered musical roles');
  for I := 0 to High(LEvidence.Selections) do
    with LEvidence.Selections[I] do
    begin
      Require((SourceIndex >= 0) and (SourceIndex < Length(LEvidence.Sources)),
        'Corpus selection has an absent parent source');
      Require((StartFrame >= 0) and (EndFrame > StartFrame) and
        (EndFrame <= LEvidence.Sources[SourceIndex].FrameCount),
        'Corpus selection is outside its actual source clock');
      for J := 0 to I - 1 do
        Require((LEvidence.Selections[J].SourceIndex <> SourceIndex) or
          (LEvidence.Selections[J].StartFrame >= EndFrame) or
          (StartFrame >= LEvidence.Selections[J].EndFrame),
          'Corpus selected context overlaps its own teaching interval');
      Inc(LUsed[SourceIndex].IncludedFrames, EndFrame - StartFrame);
    end;
  for I := 0 to High(LEvidence.Contributions) do
  begin
    ReportWork(AProgress, 'semantic_corpus_contributions', wuItems, I, Length(LEvidence.Contributions));
    LContribution := LEvidence.Contributions[I];
    LSource := LContribution.SourceIndex;
    Require((LSource >= 0) and (LSource < Length(LEvidence.Sources)) and
      (LContribution.RunIndex >= 0) and (LContribution.RunIndex < MaximumMusicalCorpusRuns) and
      (LContribution.FirstCell >= 0), 'Corpus contribution has an absent source/proposal run');
    Require((LContribution.Identity = ADefinition.Runs[I].Identity) and
      (LSource = ADefinition.Runs[I].SourceIndex) and
      (LContribution.StartFrame = ADefinition.Runs[I].StartFrame) and
      (LContribution.EndFrame = ADefinition.Runs[I].EndFrame) and
      (LContribution.CellCount = Length(ADefinition.Runs[I].Tokens[0])) and
      (Int64(LContribution.FirstCell) * PitchPatternStepTicks = ADefinition.Runs[I].ClockStartTick) and
      (LContribution.TrainingWeight = LEvidence.Sources[LSource].TrainingWeight) and
      (LContribution.TrainingWeight = ADefinition.Runs[I].Weights[0]),
      'Corpus contribution differs from its admitted sample/weight/clock');
    Inc(LUsed[LSource].ModelUsedFrames, LContribution.EndFrame - LContribution.StartFrame);
    Inc(LUsed[LSource].ModelCells, LContribution.CellCount);
    Inc(LUsed[LSource].WeightedCells, LContribution.CellCount * LContribution.TrainingWeight);
    Inc(LUsed[LSource].Samples);
    Inc(LUsed[LSource].WeightedSamples, LContribution.TrainingWeight);
  end;
  for I := 0 to High(LEvidence.Coverage) do
    with LEvidence.Coverage[I] do
    begin
      Require((IncludedFrames = LUsed[I].IncludedFrames) and
        (ExcludedFrames = LEvidence.Sources[I].FrameCount - IncludedFrames) and
        (ProcessedFrames <= IncludedFrames) and (ProcessedFrames >= ModelUsedFrames) and
        (ProposedFrames <= ProcessedFrames) and (ProposedFrames >= ModelUsedFrames) and
        (BudgetOmittedFrames = ProposedFrames - ModelUsedFrames) and
        (UnmodeledFrames = ProcessedFrames - ModelUsedFrames) and
        (ModelUsedFrames = LUsed[I].ModelUsedFrames) and
        (ModelCells = LUsed[I].ModelCells) and (WeightedCells = LUsed[I].WeightedCells) and
        (Samples = LUsed[I].Samples) and (WeightedSamples = LUsed[I].WeightedSamples),
        'Corpus coverage contradicts selected, processed or actual model-used material');
    end;
  SetLength(LVocabularies, Length(ADefinition.Providers));
  for I := 0 to High(LVocabularies) do
  begin
    LVocabularies[I].Key := LEvidence.ProviderNames[I];
    LVocabularies[I].ModelSha256 := Sha256Bytes(EncodeUTF8Text(
      ADefinition.Providers[I].ModelText, 16 * 1024 * 1024), AProgress);
  end;
  Require(MusicalCorpusRevisionIdentity(LVocabularies, LEvidence.Contributions) =
    LEvidence.RevisionIdentity, 'Corpus revision differs from actual models and admitted observations');
end;

procedure ValidateDefinition(const AStyle: TSemanticStyle;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const ASharedWork: TWorkBudget;
  const AReplayModels: Boolean);
var
  LDefinition: TSemanticStyleDefinition;
  LLayers: TLearnedLayers;
  LModel: TWfcSequenceModel;
  LSamples: TWeightedSequenceSamples;
  LSource: Integer;
  LRun: Integer;
  LProvider: Integer;
  LOther: Integer;
  LCount: Integer;
  LCell: Integer;
  LRule: Integer;
  LAlternative: Integer;
  LProjection: TLayerProjection;
  LFound: Boolean;
  LTotal: Int64;
  LPreviousEnds: array of Int64;
  LGap: Int64;
  LOriginStarts: array of TOriginPosition;
  LOriginEnds: array of TOriginPosition;
  LOtherSource: Integer;
  LGrid: TCompatibleProviderSession;
  LVoices: TNamedVoiceSession;
  LSound: TWaveStyleProfile;
  LSoundBytes: TAudioBytes;
  LSide: Integer;
  LContract: TProviderContract;
  LConfig: TWfcMusicVoicesGraphConfig;
  LOptions: TVoiceSessionOptions;
  LNames: TLayerNames;
  LMask: TWfcSequenceTokenConstraints;
  LGenerated: TWfcMusicVoicesGenerated;
  LReport: TGraphNegotiationReport;
  LProof: TWfcMusicVoicesValidationReport;
  LVisited: Int64;
  LClockVisited: Int64;
  LConstraintVisited: Int64;
  LRetainedEvidence: Boolean;
begin
  LVisited := 0;
  LClockVisited := 0;
  LConstraintVisited := 0;
  ReportWork(AProgress, 'semantic_validate_clock_cells', wuItems, 0, 0);
  ReportWork(AProgress, 'semantic_prepare_constraints', wuItems, 0, 0);
  LDefinition := AStyle.FDefinition;
  Require(not DefinitionHasScopes(LDefinition) or LDefinition.Instrumental.Enabled,
    'Scoped instrumental policy requires an instrumental style');
  Require((Length(LDefinition.Providers) > 0) and (Length(LDefinition.Sources) > 0) and
    (Length(LDefinition.Runs) > 0), 'Semantic style requires providers, sources and observed runs');
  SetLength(LPreviousEnds, Length(LDefinition.Sources));
  SetLength(LOriginStarts, Length(LDefinition.Runs));
  SetLength(LOriginEnds, Length(LDefinition.Runs));
  ReportWork(AProgress, 'semantic_validate_sources', wuItems, 0, Length(LDefinition.Sources));
  for LSource := 0 to High(LDefinition.Sources) do
  begin
    ReportWork(AProgress, 'semantic_validate_sources', wuItems, LSource, Length(LDefinition.Sources));
    LPreviousEnds[LSource] := -1;
    CheckIdentity(LDefinition.Sources[LSource].Sha256);
    Require((Length(LDefinition.Sources[LSource].GroupId) in [1..255]) and
      (Length(LDefinition.Sources[LSource].ExternalRequirement) in [1..255]) and
      (LDefinition.Sources[LSource].FrameCount > 0), 'Semantic source requires group, geometry and external requirement');
    ValidateAudioFormat(LDefinition.Sources[LSource].SampleRate, 1);
    ValidatePreparation(LDefinition.Sources[LSource], AProgress);
    Require(not ((LDefinition.Sources[LSource].Split in [ssValidation, ssTest]) and
      (LDefinition.Sources[LSource].Exposure * [seTraining, seVocabulary] <> [])),
      'Held-out source cannot contribute training or frozen vocabulary');
    for LOther := 0 to LSource - 1 do
    begin
      Require((LDefinition.Sources[LOther].Sha256 <> LDefinition.Sources[LSource].Sha256) or
        (LDefinition.Sources[LOther].PreparationSha256 <> LDefinition.Sources[LSource].PreparationSha256),
        'Duplicate semantic prepared-source identity');
      Require((LDefinition.Sources[LOther].GroupId <> LDefinition.Sources[LSource].GroupId) or
        ((LDefinition.Sources[LOther].Split = LDefinition.Sources[LSource].Split) and
        (LDefinition.Sources[LOther].Exposure = LDefinition.Sources[LSource].Exposure)),
        'Recording group crosses declared split or hides exposure');
      if (LDefinition.Sources[LSource].OriginMetadataIdentity <> '') and
        (LDefinition.Sources[LSource].OriginMetadataIdentity =
          LDefinition.Sources[LOther].OriginMetadataIdentity) and
        (LDefinition.Sources[LSource].OriginSha256 <> '') and
        (LDefinition.Sources[LOther].OriginSha256 <> '') then
        Require(LDefinition.Sources[LSource].OriginSha256 =
          LDefinition.Sources[LOther].OriginSha256,
          'The same immutable parent metadata claims conflicting content hashes');
      if SameOrigin(LDefinition.Sources[LOther], LDefinition.Sources[LSource]) then
      begin
        Require((LDefinition.Sources[LOther].GroupId = LDefinition.Sources[LSource].GroupId) and
          (LDefinition.Sources[LOther].OriginSampleRate = LDefinition.Sources[LSource].OriginSampleRate) and
          (LDefinition.Sources[LOther].OriginFrameCount = LDefinition.Sources[LSource].OriginFrameCount),
          'Original recording identity has conflicting group or geometry');
      end;
    end;
  end;
  ReportWork(AProgress, 'semantic_validate_sources', wuItems, Length(LDefinition.Sources), Length(LDefinition.Sources));
  for LSource := 0 to High(LDefinition.Sources) do
  begin
    for LOther := 0 to High(LDefinition.Sources) do
    begin
      if LDefinition.Sources[LSource].OriginSha256 = LDefinition.Sources[LOther].Sha256 then
      begin
        Require((LDefinition.Sources[LOther].OriginSha256 = LDefinition.Sources[LOther].Sha256) and
          (LDefinition.Sources[LSource].GroupId = LDefinition.Sources[LOther].GroupId) and
          (LDefinition.Sources[LSource].OriginSampleRate = LDefinition.Sources[LOther].SampleRate) and
          (LDefinition.Sources[LSource].OriginFrameCount = LDefinition.Sources[LOther].FrameCount),
          'Preparation must map directly to the declared original recording');
      end;
    end;
  end;
  ReportWork(AProgress, 'semantic_validate_runs', wuItems, 0, Length(LDefinition.Runs));
  for LRun := 0 to High(LDefinition.Runs) do
  begin
    ReportWork(AProgress, 'semantic_validate_runs', wuItems, LRun, Length(LDefinition.Runs));
    LSource := LDefinition.Runs[LRun].SourceIndex;
    Require((LSource >= 0) and (LSource < Length(LDefinition.Sources)), 'Run source index is absent');
    Require((Length(LDefinition.Runs[LRun].Identity) in [1..255]) and
      (LDefinition.Runs[LRun].StartFrame >= 0) and
      (LDefinition.Runs[LRun].EndFrame > LDefinition.Runs[LRun].StartFrame) and
      (LDefinition.Runs[LRun].EndFrame <= LDefinition.Sources[LSource].FrameCount),
      'Observed run identity or source interval is invalid');
    for LOther := 0 to LRun - 1 do
    begin
      Require(LDefinition.Runs[LOther].Identity <> LDefinition.Runs[LRun].Identity, 'Duplicate run identity');
    end;
    if LPreviousEnds[LSource] < 0 then
    begin
      Require(LDefinition.Runs[LRun].GapBeforeFrames = 0, 'First run cannot claim a preceding run gap');
    end
    else if AStyle.FInheritedJoints then
    begin
      LGap := LDefinition.Runs[LRun].StartFrame - LPreviousEnds[LSource];
      if LGap < 0 then
      begin
        LGap := 0;
      end;
      Require(LDefinition.Runs[LRun].GapBeforeFrames = LGap,
        'Marginal run must retain its independent source-gap declaration');
    end
    else
    begin
      Require((LDefinition.Runs[LRun].StartFrame >= LPreviousEnds[LSource]) and
        (LDefinition.Runs[LRun].GapBeforeFrames = LDefinition.Runs[LRun].StartFrame - LPreviousEnds[LSource]),
        'Run overlaps or loses its independent gap boundary');
    end;
    if LDefinition.Runs[LRun].EndFrame > LPreviousEnds[LSource] then
    begin
      LPreviousEnds[LSource] := LDefinition.Runs[LRun].EndFrame;
    end;
    LOriginStarts[LRun] := MapOriginPosition(LDefinition.Sources[LSource],
      LDefinition.Runs[LRun].StartFrame);
    LOriginEnds[LRun] := MapOriginPosition(LDefinition.Sources[LSource],
      LDefinition.Runs[LRun].EndFrame);
    Require((Length(LDefinition.Runs[LRun].Tokens) = Length(LDefinition.Providers)) and
      (Length(LDefinition.Runs[LRun].Weights) = Length(LDefinition.Providers)),
      'Observed run must explicitly include or omit every provider');
    for LProvider := 0 to High(LDefinition.Providers) do
    begin
      Require(((Length(LDefinition.Runs[LRun].Tokens[LProvider]) = 0) =
        (LDefinition.Runs[LRun].Weights[LProvider] = 0)) or
        (AStyle.FInheritedJoints and (LDefinition.Runs[LRun].Weights[LProvider] = 0)),
        'Absent run dimension needs zero contribution');
      if LDefinition.Runs[LRun].Weights[LProvider] > 0 then
      begin
        Require((LDefinition.Sources[LSource].Split = ssTraining) and
          ([seTraining, seVocabulary] <= LDefinition.Sources[LSource].Exposure),
          'Contributing run lacks explicit training/vocabulary exposure');
      end;
    end;
    ValidateRunClock(LDefinition.Runs[LRun], LDefinition.Sources[LSource],
      AProgress, LClockVisited);
    LRetainedEvidence := Length(LDefinition.Runs[LRun].ProviderEvidence) > 0;
    if not AStyle.FInheritedJoints and not LRetainedEvidence then
    begin
      SetLength(LDefinition.Runs[LRun].ProviderEvidence, Length(LDefinition.Providers));
      for LProvider := 0 to High(LDefinition.Providers) do
      begin
        LDefinition.Runs[LRun].ProviderEvidence[LProvider] :=
          RunEvidenceIdentity(LDefinition, LRun, LProvider, AProgress);
      end;
    end;
    Require(Length(LDefinition.Runs[LRun].ProviderEvidence) = Length(LDefinition.Providers),
      'Run requires retained provider evidence identities');
    for LProvider := 0 to High(LDefinition.Providers) do
    begin
      if not AStyle.FInheritedJoints and LRetainedEvidence then
      begin
        Require(LDefinition.Runs[LRun].ProviderEvidence[LProvider] =
          RunEvidenceIdentity(LDefinition, LRun, LProvider, AProgress),
          'Run provider evidence identity changed');
      end;
    end;
  end;
  if not ((AStyle.FKind in [2, 3]) and (AStyle.FRecipe.RepeatPolicy = srpAddExplicit)) then
  for LRun := 0 to High(LDefinition.Runs) do
  begin
    LSource := LDefinition.Runs[LRun].SourceIndex;
    for LOther := 0 to LRun - 1 do
    begin
      LOtherSource := LDefinition.Runs[LOther].SourceIndex;
      if not PossiblySameOrigin(LDefinition.Sources[LSource],
        LDefinition.Sources[LOtherSource]) or
        not OriginBefore(LOriginStarts[LRun], LOriginEnds[LOther]) or
        not OriginBefore(LOriginStarts[LOther], LOriginEnds[LRun]) then
      begin
        Continue;
      end;
      for LProvider := 0 to High(LDefinition.Providers) do
      begin
        Require((LDefinition.Runs[LRun].Weights[LProvider] = 0) or
          (LDefinition.Runs[LOther].Weights[LProvider] = 0),
          'Overlapping original material contributes twice to a provider; use explicit run weights');
      end;
    end;
  end;
  ReportWork(AProgress, 'semantic_validate_runs', wuItems, Length(LDefinition.Runs), Length(LDefinition.Runs));
  ReportWork(AProgress, 'semantic_validate_clock_cells', wuItems,
    LClockVisited, LClockVisited);
  ValidateCorpusEvidence(LDefinition, AStyle.FInheritedJoints, AProgress);
  LLayers := LoadLayers(LDefinition, AProgress);
  try
    ReportWork(AProgress, 'semantic_validate_providers', wuItems, 0, Length(LLayers));
    for LProvider := 0 to High(LLayers) do
    begin
      ReportWork(AProgress, 'semantic_validate_providers', wuItems, LProvider, Length(LLayers));
      LContract := LDefinition.Providers[LProvider].Contract;
      ValidateProviderContract(LLayers[LProvider].Model, LContract, ARegistry, AAdmission, AProgress);
      Require((Length(LDefinition.Providers[LProvider].ExtractionPolicy) > 0) and
        (Length(LDefinition.Providers[LProvider].ExtractionPolicy) <= 4096), 'Provider extraction policy is required');
      Require(LDefinition.Providers[LProvider].VocabularySha256 =
        SemanticVocabularyIdentity(LDefinition.Providers[LProvider].ModelText, LContract,
          AProgress), 'Frozen provider vocabulary identity differs');
      if LContract.Source.SourceSha256 <> '' then
      begin
        LFound := False;
        for LSource := 0 to High(LDefinition.Sources) do
        begin
          if LDefinition.Sources[LSource].Sha256 = LContract.Source.SourceSha256 then
          begin
            LFound := (LDefinition.Sources[LSource].SampleRate = LContract.Source.SampleRate) and
              (LDefinition.Sources[LSource].FrameCount = LContract.Source.SourceFrames);
          end;
        end;
        Require(LFound, 'Provider source clock is not bound to the source ledger');
      end;
      if AReplayModels then
      begin
      SetLength(LSamples, Length(LDefinition.Runs));
      for LRun := 0 to High(LDefinition.Runs) do
      begin
        LSamples[LRun].Tokens := LDefinition.Runs[LRun].Tokens[LProvider];
        LSamples[LRun].Weight := LDefinition.Runs[LRun].Weights[LProvider];
      end;
      LModel := LearnWeightedSequenceModel(LSamples, LLayers[LProvider].Model.Order,
        MaximumSemanticStyleObservations, AProgress, MaximumSemanticStyleLearningWork, ASharedWork);
      try
        Require(EncodeWfcSequenceText(LModel) = LDefinition.Providers[LProvider].ModelText,
          'Saved model does not replay exact source/run contributions');
      finally
        LModel.Free;
      end;
      end;
    end;
    ReportWork(AProgress, 'semantic_validate_providers', wuItems, Length(LLayers), Length(LLayers));
    if LDefinition.Instrumental.Enabled then
    begin
      ValidateInstrumentalDefinition(LDefinition, LLayers, AStyle.FInheritedJoints, AProgress);
    end
    else if LDefinition.NamedVoices then
    begin
      LVoices := AStyle.CreateVoiceSession(731, AProgress);
      LVoices.Free;
      LConfig := VoiceConfig(LDefinition, LLayers);
      SetLength(LNames, Length(LConfig.Voices));
      for LProvider := 0 to High(LNames) do
      begin
        LNames[LProvider] := LDefinition.Providers[LProvider + 2].Contract.RoleId;
      end;
      if not AStyle.FInheritedJoints then
      begin
        for LRun := 0 to High(LDefinition.Runs) do
        begin
          LCount := Length(LDefinition.Runs[LRun].Tokens[0]);
          Require(LCount > 0, 'Named voice observation requires joint harmony/rhythm/role rows');
          LOptions := DefaultVoiceSessionOptions;
          LOptions.CellCount := LCount;
          LOptions.RequireObservedEnd := True;
          LVoices := TNamedVoiceSession.Create(LConfig, LNames, LOptions);
          try
            for LProvider := 0 to Length(LConfig.Voices) + 1 do
            begin
              Require(Length(LDefinition.Runs[LRun].Tokens[LProvider]) = LCount,
                'Named observed joint rows cannot be reconstructed from marginal runs');
              Require(LDefinition.Runs[LRun].Weights[LProvider] = LDefinition.Runs[LRun].Weights[0],
                'Named observed joint rows require matching contribution weights');
              SetLength(LMask, LCount);
              for LCell := 0 to LCount - 1 do
              begin
                Require((RunBoundary(LDefinition.Runs[LRun], LProvider, LCell) =
                  RunBoundary(LDefinition.Runs[LRun], 0, LCell)) and
                  (RunBoundary(LDefinition.Runs[LRun], LProvider, LCell + 1) =
                  RunBoundary(LDefinition.Runs[LRun], 0, LCell + 1)),
                  'Named observed joint rows require aligned timing');
                LMask[LCell] := MakeWfcSequenceTokenConstraint(LCell,
                  [LDefinition.Runs[LRun].Tokens[LProvider][LCell]]);
                Inc(LConstraintVisited);
                if LConstraintVisited mod 256 = 0 then
                begin
                  ReportWork(AProgress, 'semantic_prepare_constraints', wuItems,
                    LConstraintVisited, 0);
                end;
              end;
              LVoices.SetConstraints(LVoices.ProviderName(LProvider), LMask);
            end;
            Require(LVoices.TryGenerate(LGenerated, LReport, LProof),
              'Observed joint run violates retained named harmony/rhythm/role relationships');
          finally
            LVoices.Free;
          end;
        end;
      end;
    end
    else
    begin
      Require((Length(LDefinition.VoiceRanges) = 0) and (Length(LDefinition.VoicePairs) = 0),
        'Generic style cannot silently ignore named voice constraints');
      LGrid := AStyle.CreateSession(731, ARegistry, AAdmission, AProgress);
      LGrid.Free;
      if not AStyle.FInheritedJoints then
      begin
        for LRun := 0 to High(LDefinition.Runs) do
        begin
          ValidateMappedRun(LDefinition, LLayers, LDefinition.Runs[LRun],
            AProgress, LConstraintVisited);
        end;
        LTotal := 0;
        for LProjection in LDefinition.Projections do
        begin
          for LRule := 0 to High(LProjection.Rules) do
          begin
            for LAlternative := 0 to High(LProjection.Rules[LRule].SourceTokens) do
            begin
              LFound := False;
              for LRun := 0 to High(LDefinition.Runs) do
              begin
                Inc(LTotal, Int64(Length(LDefinition.Runs[LRun].Tokens[LProjection.Provider])) *
                  Length(LDefinition.Runs[LRun].Tokens[LProjection.Consumer]));
                Require(LTotal <= 16777216, 'Mapped co-observation audit exceeds work budget');
                if ObservedPair(LDefinition.Runs[LRun], LProjection,
                  LProjection.Rules[LRule].SourceTokens[LAlternative], LProjection.Rules[LRule].TargetToken,
                  AProgress, LVisited) then
                begin
                  LFound := True;
                end;
              end;
              Require(LFound, 'Projection alternative has no retained co-observed run row');
            end;
          end;
        end;
      end;
    end;
  finally
    FreeLayers(LLayers);
  end;
  ReportWork(AProgress, 'semantic_validate_pairs', wuItems, LVisited, LVisited);
  ReportWork(AProgress, 'semantic_prepare_constraints', wuItems,
    LConstraintVisited, LConstraintVisited);
  for LProvider := 0 to High(LDefinition.Sounds) do
  begin
    LFound := False;
    for LOther := 0 to High(LDefinition.Providers) do
    begin
      if (LDefinition.Providers[LOther].Contract.Vocabulary = spvVoice) and
        (LDefinition.Providers[LOther].Contract.RoleId = LDefinition.Sounds[LProvider].RoleId) then
      begin
        LFound := True;
      end;
    end;
    Require(LFound, 'Sound binding requires a declared semantic voice role');
    for LOther := 0 to LProvider - 1 do
    begin
      Require(LDefinition.Sounds[LOther].RoleId <> LDefinition.Sounds[LProvider].RoleId, 'Duplicate sound role');
    end;
    Require((Length(LDefinition.Sounds[LProvider].Timbre) > 0) or
      (Length(LDefinition.Sounds[LProvider].Envelope) > 0), 'Empty sound binding must be omitted');
    for LSide := 0 to 1 do
    begin
      if LSide = 0 then
      begin
        LSoundBytes := LDefinition.Sounds[LProvider].Timbre;
      end
      else
      begin
        LSoundBytes := LDefinition.Sounds[LProvider].Envelope;
      end;
      if Length(LSoundBytes) = 0 then
      begin
        Continue;
      end;
      LSound := DecodeWaveStyle(LSoundBytes);
      try
        Require(((LSide = 0) and LSound.HasTimbre) or ((LSide = 1) and LSound.HasEnvelope),
          'Embedded sound profile lacks requested capability');
        ValidateSoundAncestry(LSound, LDefinition.Sources, 1, AProgress);
      finally
        LSound.Free;
      end;
    end;
  end;
end;


{ Called only after a constructor has proved that all source/model/schema fields
  are frozen against a fully validated parent. Registry admission and changed
  policy/recipe execution still run on this target; observations are immutable. }
procedure ValidateEditedDefinition(const AStyle: TSemanticStyle;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback);
var LLayers: TLearnedLayers; I: Integer; LGrid: TCompatibleProviderSession;
  LVoices: TNamedVoiceSession;
begin
  LLayers := LoadLayers(AStyle.FDefinition, AProgress);
  try
    for I := 0 to High(LLayers) do
      ValidateProviderContract(LLayers[I].Model, AStyle.FDefinition.Providers[I].Contract,
        ARegistry, AAdmission, AProgress);
    if AStyle.FDefinition.Instrumental.Enabled then
      ValidateInstrumentalDefinition(AStyle.FDefinition, LLayers,
        AStyle.FInheritedJoints, AProgress, False)
    else if AStyle.FDefinition.NamedVoices then
    begin
      LVoices := AStyle.CreateVoiceSession(731, AProgress); LVoices.Free;
    end
    else
    begin
      Require(not DefinitionHasScopes(AStyle.FDefinition),
        'Scoped instrumental policy requires an instrumental style');
      LGrid := AStyle.CreateSession(731, ARegistry, AAdmission, AProgress); LGrid.Free;
    end;
  finally FreeLayers(LLayers) end;
end;

function TSemanticStyle.GetArchivePayloadBytes: Int64;
begin
  Result := FArchive.PayloadBytes;
end;

destructor TSemanticStyle.Destroy;
begin
  FArchive.Free;
  inherited Destroy;
end;

procedure TSemanticStyle.Finish(const ADefinition: TSemanticStyleDefinition;
  const AParent, AOther: TSemanticStyle; const ARegistry: TProviderCodecRegistry;
  const AAdmission: TProviderCodecAdmission; const AProgress: TWorkProgressCallback;
  const AWork: TSemanticArchiveWork);
var LIO: TStyleIO; LAdmission: TProviderCodecAdmission; LOwned: Boolean;
  LWork: TSemanticArchiveWork; LWorkOwned: Boolean; LNode: TSemanticArchiveNode;
  LLeft, LRight: TSemanticArchive;
begin
  LWork := AWork; LWorkOwned := LWork = nil;
  if LWorkOwned then LWork := TSemanticArchiveWork.Create;
  LAdmission := nil; LOwned := False;
  try
    LAdmission := BorrowProviderCodecAdmission(ARegistry, AAdmission, LOwned);
    FDefinition := ReadDefinition(DefinitionBytes(ADefinition, AProgress), AProgress);
    if FKind in [1, 4] then
    begin
      Require((AParent <> nil) and (AOther = nil), 'Frozen edit requires its validated parent');
      ValidateEditedDefinition(Self, ARegistry, LAdmission, AProgress);
      { Constructors have proved frozen equality before reaching this boundary.
        Share these read-only records; caller-owned records remain detached. }
      FDefinition.Sources := AParent.FDefinition.Sources;
      FDefinition.Runs := AParent.FDefinition.Runs;
      FDefinition.Corpus := AParent.FDefinition.Corpus;
    end
    else
      ValidateDefinition(Self, ARegistry, LAdmission, AProgress, LWork.Budget, FKind = 0);
    LLeft := nil; LRight := nil;
    if AParent <> nil then LLeft := AParent.FArchive;
    if AOther <> nil then LRight := AOther.FArchive;
    LNode := Default(TSemanticArchiveNode); LNode.Format := 7; LNode.Kind := FKind;
    if AParent <> nil then LNode.Parent := AParent.Identity;
    if AOther <> nil then LNode.OtherParent := AOther.Identity;
    LIO := TStyleIO.Create(nil, False, AProgress);
    try
      BlendRecipeIO(LIO, FRecipe, FKind = 3); LNode.Recipe := LIO.Bytes;
    finally LIO.Free end;
    LNode.Definition := DefinitionSections(FDefinition, AProgress);
    FArchive := TSemanticArchive.Create(LLeft, LRight, LNode, LWork, AProgress);
    FBytes := FArchive.Encode(FArchive.Count - 1, LWork, AProgress);
    FIdentity := Sha256Bytes(FBytes, AProgress);
    FArchive.SealRoot(FIdentity); FNodeCount := FArchive.Count;
  finally
    if LOwned then LAdmission.Free;
    if LWorkOwned then LWork.Free;
  end;
end;

constructor TSemanticStyle.CreateSource(const ADefinition: TSemanticStyleDefinition;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork);
var
  LProvider: Integer;
  LRun: Integer;
  LDefinition: TSemanticStyleDefinition;
begin
  inherited Create;
  for LProvider := 0 to High(ADefinition.Providers) do
  begin
    Require(ADefinition.Providers[LProvider].VocabularyAncestor = '',
      'Source style must establish its own frozen vocabulary ancestry');
  end;
  FDepth := 1;
  FNodeCount := 1;
  LDefinition := ReadDefinition(DefinitionBytes(ADefinition, AProgress), AProgress);
  for LRun := 0 to High(LDefinition.Runs) do
  begin
    { A source establishes these identities from its evidence. Loading still
      demands exact canonical re-encoding, so an altered archived ID rejects. }
    LDefinition.Runs[LRun].ProviderEvidence := nil;
  end;
  Finish(LDefinition, nil, nil, ARegistry, AAdmission, AProgress, AWork);
end;

constructor TSemanticStyle.CreateDerived(const AParent: TSemanticStyle;
  const ADefinition: TSemanticStyleDefinition;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork);
var
  LBaseline: TSemanticStyleDefinition;
  LCandidate: TSemanticStyleDefinition;
  LIndex: Integer;
begin
  inherited Create;
  Require(AParent <> nil, 'Semantic derivation requires its complete parent');
  LBaseline := AParent.CopyDefinition(AProgress);
  LCandidate := ReadDefinition(DefinitionBytes(ADefinition, AProgress), AProgress);
  Require(Length(LCandidate.Providers) = Length(LBaseline.Providers), 'Derived provider inventory differs');
  for LIndex := 0 to High(LCandidate.Providers) do
  begin
    LBaseline.Providers[LIndex].Preferences := nil;
    LBaseline.Providers[LIndex].Constraints := nil;
    LBaseline.Providers[LIndex].Scopes := nil;
    LBaseline.Providers[LIndex].VocabularyAncestor := '';
    LCandidate.Providers[LIndex].Preferences := nil;
    LCandidate.Providers[LIndex].Constraints := nil;
    LCandidate.Providers[LIndex].Scopes := nil;
    LCandidate.Providers[LIndex].VocabularyAncestor := '';
  end;
  Require(Sha256Bytes(DefinitionBytes(LBaseline, AProgress), AProgress) = Sha256Bytes(DefinitionBytes(LCandidate, AProgress), AProgress),
    'Preference/lock derivation cannot rewrite evidence, models, vocabulary, sound or dependencies');
  LCandidate := ReadDefinition(DefinitionBytes(ADefinition, AProgress), AProgress);
  for LIndex := 0 to High(LCandidate.Providers) do
  begin
    LCandidate.Providers[LIndex].VocabularyAncestor := AParent.Identity;
  end;
  FDepth := AParent.Depth + 1;
  FNodeCount := AParent.NodeCount + 1;
  FInheritedJoints := AParent.FInheritedJoints;
  FKind := 1;
  Finish(LCandidate, AParent, nil, ARegistry, AAdmission, AProgress, AWork);
end;

constructor TSemanticStyle.CreateInstrumentalVariant(const AParent: TSemanticStyle;
  const ARecipe: TSemanticInstrumentalRecipe;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork);
var LDefinition: TSemanticStyleDefinition; I: Integer;
begin
  inherited Create;
  Require(AParent <> nil, 'Instrumental variant requires its complete parent');
  LDefinition := AParent.CopyDefinition(AProgress);
  Require(LDefinition.Instrumental.Enabled and ARecipe.Enabled,
    'Instrumental variant requires an existing instrumental style and enabled recipe');
  LDefinition.Instrumental := ARecipe;
  for I := 0 to High(LDefinition.Providers) do
    LDefinition.Providers[I].VocabularyAncestor := AParent.Identity;
  FDepth := AParent.Depth + 1;
  FNodeCount := AParent.NodeCount + 1;
  FInheritedJoints := AParent.FInheritedJoints;
  FKind := 4;
  Finish(LDefinition, AParent, nil, ARegistry, AAdmission, AProgress, AWork);
end;

function TSemanticStyle.DeriveMusicalControls(const AStartTick, AEndTick: Int64;
  const ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
  const AOrigin: String; const AProgress: TWorkProgressCallback): TSemanticStyle;
var LDefinition: TSemanticStyleDefinition; LLayers: TLearnedLayers;
  LConfig: TWfcMusicVoicesGraphConfig; LNames: TLayerNames;
  LPolicies, LNew: TInstrumentalProviderPolicies; P, I, J, N: Integer;
begin
  Result := nil;
  LDefinition := CopyDefinition(AProgress);
  Require(LDefinition.Instrumental.Enabled, 'Musical control derivation requires an instrumental style');
  LPolicies := SemanticStylePolicies(LDefinition);
  LLayers := LoadLayers(LDefinition, AProgress);
  try
    LConfig := VoiceConfig(LDefinition, LLayers);
    SetLength(LNames, Length(LConfig.Voices));
    for P := 0 to High(LNames) do LNames[P] := LDefinition.Providers[P + 2].Contract.RoleId;
    LNew := CompileInstrumentalScopedControls(LConfig, LNames,
      LLayers[2 + Length(LNames)].Model, AStartTick, AEndTick,
      LDefinition.Instrumental.Options.TicksPerQuarter,
      LDefinition.Instrumental.Options.StepTicks, ATonic, ATonicBias, AParts, AOrigin, AProgress);
    for P := 0 to High(LNew) do
    begin
      I := 0;
      while (I < Length(LPolicies)) and (LPolicies[I].Key <> LNew[P].Key) do Inc(I);
      Require(I < Length(LPolicies), 'Scoped control provider differs from the saved style');
      N := Length(LDefinition.Providers[I].Scopes);
      SetLength(LDefinition.Providers[I].Scopes, N + Length(LNew[P].Scopes));
      for J := 0 to High(LNew[P].Scopes) do
        LDefinition.Providers[I].Scopes[N + J] := LNew[P].Scopes[J];
    end;
    Result := TSemanticStyle.CreateDerived(Self, LDefinition, nil, nil, AProgress);
  finally FreeLayers(LLayers) end;
end;

function ActivePolicyIdentity(const ADefinition: TSemanticStyleDefinition): String;
var
  LPolicy: TSemanticStyleDefinition;
begin
  LPolicy := ReadDefinition(DefinitionBytes(ADefinition));
  LPolicy.Providers := nil;
  LPolicy.Sources := nil;
  LPolicy.Runs := nil;
  LPolicy.Corpus := Default(TSemanticCorpusEvidence);
  LPolicy.Sounds := nil;
  if LPolicy.Instrumental.Enabled then
  begin
    { The blend explicitly selects the new performance/range/pair policy.
      Actual provider codecs, ordered roles and clocks are checked separately. }
    LPolicy.Instrumental := Default(TSemanticInstrumentalRecipe);
    LPolicy.VoiceRanges := nil;
    LPolicy.VoicePairs := nil;
    LPolicy.HarmonyMode := wmehmExact;
  end;
  Result := Sha256Bytes(DefinitionBytes(LPolicy));
end;

function SourceIdentity(const ASource: TSemanticSource): String;
var
  LDefinition: TSemanticStyleDefinition;
begin
  LDefinition := Default(TSemanticStyleDefinition);
  SetLength(LDefinition.Sources, 1);
  LDefinition.Sources[0] := ASource;
  Result := Sha256Bytes(DefinitionBytes(LDefinition));
end;

function SameOriginPosition(const ALeft, ARight: TOriginPosition): Boolean;
begin
  Result := not OriginBefore(ALeft, ARight) and not OriginBefore(ARight, ALeft);
end;

procedure CanonicalContributions(var ADefinition: TSemanticStyleDefinition;
  const APolicy: TSemanticRepeatPolicy; const AAllowBoundedScale: Boolean = False);
var
  LRun: Integer;
  LOther: Integer;
  LProvider: Integer;
  LGcd: Integer;
  LCount: Integer;
  LTotal: Int64;
  LActive: Boolean;
  LStarts: array of TOriginPosition;
  LEnds: array of TOriginPosition;
  LPrevious: array of Int64;
  LSource: Integer;
  LOtherSource: Integer;
  LOrigWeights: array of Integer;
  LMaxWeight, LActiveRuns: Integer;
  LSumWeight, LSumObs, LMinObs: Int64;
  LLo, LHi, LMid, LBestNum, LCandMax, LCandSumW, LCandSumObs, LCandW: Int64;
begin
  SetLength(LStarts, Length(ADefinition.Runs));
  SetLength(LEnds, Length(ADefinition.Runs));
  for LRun := 0 to High(ADefinition.Runs) do
  begin
    LSource := ADefinition.Runs[LRun].SourceIndex;
    LStarts[LRun] := MapOriginPosition(ADefinition.Sources[LSource], ADefinition.Runs[LRun].StartFrame);
    LEnds[LRun] := MapOriginPosition(ADefinition.Sources[LSource], ADefinition.Runs[LRun].EndFrame);
  end;
  for LProvider := 0 to High(ADefinition.Providers) do
  begin
    for LRun := 0 to High(ADefinition.Runs) do
    begin
      if ADefinition.Runs[LRun].Weights[LProvider] = 0 then
      begin
        Continue;
      end;
      LSource := ADefinition.Runs[LRun].SourceIndex;
      for LOther := 0 to LRun - 1 do
      begin
        LOtherSource := ADefinition.Runs[LOther].SourceIndex;
        if (ADefinition.Runs[LOther].Weights[LProvider] = 0) or
          not PossiblySameOrigin(ADefinition.Sources[LSource], ADefinition.Sources[LOtherSource]) or
          not OriginBefore(LStarts[LRun], LEnds[LOther]) or
          not OriginBefore(LStarts[LOther], LEnds[LRun]) then
        begin
          Continue;
        end;
        Require(SameOrigin(ADefinition.Sources[LSource], ADefinition.Sources[LOtherSource]),
          'Overlapping metadata-only parent origins remain unresolved; choose one contribution or supply the actual parent binding');
        if not (SameOriginPosition(LStarts[LRun], LStarts[LOther]) and
          SameOriginPosition(LEnds[LRun], LEnds[LOther]) and
          (ADefinition.Runs[LRun].ProviderEvidence[LProvider] =
          ADefinition.Runs[LOther].ProviderEvidence[LProvider])) then
        begin
          if APolicy = srpAddExplicit then
          begin
            { Operator explicitly requested additive emphasis (e.g. a whole-track
              saved style prior combined with a focused sub-clip from the same
              source recording). Keep both weighted runs with exact original bounds. }
            Continue;
          end;
          Require(False,
            'Overlapping provider evidence has partial intervals, different annotations or clocks');
        end;
        if APolicy = srpAddExplicit then
        begin
          LTotal := Int64(ADefinition.Runs[LOther].Weights[LProvider]) +
            ADefinition.Runs[LRun].Weights[LProvider];
          Require(LTotal <= High(Integer), 'Explicit repeated contribution exceeds integer bound');
          ADefinition.Runs[LOther].Weights[LProvider] := Integer(LTotal);
        end
        else if ADefinition.Runs[LRun].Weights[LProvider] > ADefinition.Runs[LOther].Weights[LProvider] then
        begin
          ADefinition.Runs[LOther].Weights[LProvider] := ADefinition.Runs[LRun].Weights[LProvider];
        end;
        ADefinition.Runs[LRun].Weights[LProvider] := 0;
        Break;
      end;
    end;
    LGcd := 0;
    for LRun := 0 to High(ADefinition.Runs) do
    begin
      LGcd := SemanticGcd(LGcd, ADefinition.Runs[LRun].Weights[LProvider]);
    end;
    Require(LGcd > 0, 'Every active semantic provider needs a positive selected contribution');
    LMaxWeight := 0;
    LSumWeight := 0;
    LSumObs := 0;
    LActiveRuns := 0;
    LMinObs := 0;
    for LRun := 0 to High(ADefinition.Runs) do
    begin
      ADefinition.Runs[LRun].Weights[LProvider] := ADefinition.Runs[LRun].Weights[LProvider] div LGcd;
      if ADefinition.Runs[LRun].Weights[LProvider] > 0 then
      begin
        if ADefinition.Runs[LRun].Weights[LProvider] > LMaxWeight then
          LMaxWeight := ADefinition.Runs[LRun].Weights[LProvider];
        Inc(LSumWeight, ADefinition.Runs[LRun].Weights[LProvider]);
        Inc(LSumObs, Int64(Length(ADefinition.Runs[LRun].Tokens[LProvider])) *
          ADefinition.Runs[LRun].Weights[LProvider]);
        Inc(LActiveRuns);
        Inc(LMinObs, Length(ADefinition.Runs[LRun].Tokens[LProvider]));
      end;
    end;
    if AAllowBoundedScale and
      ((LMaxWeight > 64) or (LSumWeight > WFC_SEQUENCE_MAX_SAMPLE_COUNT) or
       (LSumObs > MaximumSemanticStyleObservations)) and
      (LActiveRuns <= WFC_SEQUENCE_MAX_SAMPLE_COUNT) and
      (LMinObs <= MaximumSemanticStyleObservations) then
    begin
      { Pure-integer binary search finds the exact highest rational scale in
        0..1048576 that fits within the companion 64-per-run, 4096-sample, and
        262144-observation bounds while keeping every active run >= 1 and
        leaving already-bounded blends bit-for-bit untouched. }
      SetLength(LOrigWeights, Length(ADefinition.Runs));
      for LRun := 0 to High(ADefinition.Runs) do
        LOrigWeights[LRun] := ADefinition.Runs[LRun].Weights[LProvider];
      LLo := 0;
      LHi := 1048576;
      LBestNum := 0;
      while LLo <= LHi do
      begin
        LMid := LLo + ((LHi - LLo) shr 1);
        LCandMax := 0;
        LCandSumW := 0;
        LCandSumObs := 0;
        for LRun := 0 to High(LOrigWeights) do
        begin
          if LOrigWeights[LRun] <= 0 then Continue;
          LCandW := (Int64(LOrigWeights[LRun]) * LMid) div 1048576;
          if LCandW < 1 then LCandW := 1;
          if LCandW > LCandMax then LCandMax := LCandW;
          Inc(LCandSumW, LCandW);
          Inc(LCandSumObs, Int64(Length(ADefinition.Runs[LRun].Tokens[LProvider])) * LCandW);
        end;
        if (LCandMax <= 64) and (LCandSumW <= WFC_SEQUENCE_MAX_SAMPLE_COUNT) and
           (LCandSumObs <= MaximumSemanticStyleObservations) then
        begin
          LBestNum := LMid;
          LLo := LMid + 1;
        end
        else
          LHi := LMid - 1;
      end;
      LGcd := 0;
      for LRun := 0 to High(LOrigWeights) do
      begin
        if LOrigWeights[LRun] <= 0 then
          ADefinition.Runs[LRun].Weights[LProvider] := 0
        else
        begin
          LCandW := (Int64(LOrigWeights[LRun]) * LBestNum) div 1048576;
          if LCandW < 1 then LCandW := 1;
          ADefinition.Runs[LRun].Weights[LProvider] := Integer(LCandW);
          LGcd := SemanticGcd(LGcd, Integer(LCandW));
        end;
      end;
      if LGcd > 1 then
        for LRun := 0 to High(ADefinition.Runs) do
          ADefinition.Runs[LRun].Weights[LProvider] :=
            ADefinition.Runs[LRun].Weights[LProvider] div LGcd;
    end;
    for LRun := 0 to High(ADefinition.Runs) do
    begin
      Require(ADefinition.Runs[LRun].Weights[LProvider] <= 64,
        'Normalized semantic contribution exceeds 64; choose a bounded ratio');
    end;
  end;
  LCount := 0;
  for LRun := 0 to High(ADefinition.Runs) do
  begin
    LActive := False;
    for LProvider := 0 to High(ADefinition.Providers) do
    begin
      LActive := LActive or (ADefinition.Runs[LRun].Weights[LProvider] > 0);
    end;
    if LActive then
    begin
      ADefinition.Runs[LCount] := ADefinition.Runs[LRun];
      Inc(LCount);
    end;
  end;
  Require(LCount <= MaximumSemanticStyleRuns, 'Blend exceeds canonical independent run bound');
  SetLength(ADefinition.Runs, LCount);
  SetLength(LPrevious, Length(ADefinition.Sources));
  for LSource := 0 to High(LPrevious) do
  begin
    LPrevious[LSource] := -1;
  end;
  for LRun := 0 to High(ADefinition.Runs) do
  begin
    LSource := ADefinition.Runs[LRun].SourceIndex;
    ADefinition.Runs[LRun].Identity := 'blend.run.' + IntToStr(LRun);
    ADefinition.Runs[LRun].GapBeforeFrames := 0;
    if (LPrevious[LSource] >= 0) and (ADefinition.Runs[LRun].StartFrame > LPrevious[LSource]) then
    begin
      ADefinition.Runs[LRun].GapBeforeFrames := ADefinition.Runs[LRun].StartFrame - LPrevious[LSource];
    end;
    if ADefinition.Runs[LRun].EndFrame > LPrevious[LSource] then
    begin
      LPrevious[LSource] := ADefinition.Runs[LRun].EndFrame;
    end;
  end;
end;


function SameProviderContributions(const ADefinition, AParent: TSemanticStyleDefinition;
  const AProvider: Integer): Boolean;
var I, J: Integer;
begin
  { Evidence IDs bind the exact ordered tokens and original clock, not a label
    or a source pathname. Only validated parents reach this private memo key. }
  I := 0; J := 0;
  while True do
  begin
    while (I < Length(ADefinition.Runs)) and
      (ADefinition.Runs[I].Weights[AProvider] = 0) do Inc(I);
    while (J < Length(AParent.Runs)) and
      (AParent.Runs[J].Weights[AProvider] = 0) do Inc(J);
    if (I = Length(ADefinition.Runs)) or (J = Length(AParent.Runs)) then
      Exit((I = Length(ADefinition.Runs)) and (J = Length(AParent.Runs)));
    if (ADefinition.Runs[I].Weights[AProvider] <> AParent.Runs[J].Weights[AProvider]) or
      (ADefinition.Runs[I].ProviderEvidence[AProvider] <>
       AParent.Runs[J].ProviderEvidence[AProvider]) then Exit(False);
    Inc(I); Inc(J);
  end;
end;

procedure RelearnBlend(var ADefinition: TSemanticStyleDefinition;
  const ALeft, ARight: TSemanticStyleDefinition;
  const AProgress: TWorkProgressCallback; const AUnionVocabulary: Boolean;
  const ASharedWork: TWorkBudget);
var
  LProvider: Integer;
  LRun: Integer;
  LTotal: Int64;
  LOriginal: TWfcSequenceModel;
  LModel: TWfcSequenceModel;
  LSamples: TWeightedSequenceSamples;
  LReuse: Integer;
  LTargetOrder: Integer;
  LMemo: TWfcSequenceModel;
  LText: String;
begin
  ReportWork(AProgress, 'semantic_relearn_providers', wuItems, 0, Length(ADefinition.Providers));
  for LProvider := 0 to High(ADefinition.Providers) do
  begin
    ReportWork(AProgress, 'semantic_relearn_providers', wuItems, LProvider, Length(ADefinition.Providers));
    LOriginal := DecodeWfcSequenceText(ADefinition.Providers[LProvider].ModelText);
    LModel := nil;
    try
      SetLength(LSamples, Length(ADefinition.Runs));
      LTotal := 0;
      for LRun := 0 to High(ADefinition.Runs) do
      begin
        Inc(LTotal, Int64(Length(ADefinition.Runs[LRun].Tokens[LProvider])) *
          ADefinition.Runs[LRun].Weights[LProvider]);
        Require(LTotal <= MaximumSemanticStyleObservations,
          'Blend replay exceeds its declared weighted-observation capacity');
        LSamples[LRun].Tokens := ADefinition.Runs[LRun].Tokens[LProvider];
        LSamples[LRun].Weight := ADefinition.Runs[LRun].Weights[LProvider];
      end;
      LReuse := -1;
      if SameProviderContributions(ADefinition, ALeft, LProvider) then LReuse := 0
      else if SameProviderContributions(ADefinition, ARight, LProvider) then LReuse := 1;
      if LReuse >= 0 then
      begin
        if LReuse = 0 then LText := ALeft.Providers[LProvider].ModelText
        else LText := ARight.Providers[LProvider].ModelText;
        LMemo := DecodeWfcSequenceText(LText);
        try
          if LMemo.Order <> LOriginal.Order then LReuse := -1;
        finally LMemo.Free end;
      end;
      if LReuse >= 0 then
      begin
        ADefinition.Providers[LProvider].ModelText := LText;
        ReportWork(AProgress, 'semantic_reuse_provider', wuItems, LProvider + 1,
          Length(ADefinition.Providers));
      end
      else
      begin
        LTargetOrder := LOriginal.Order;
        while True do
        begin
          try
            LModel := LearnWeightedSequenceModel(LSamples, LTargetOrder,
              MaximumSemanticStyleObservations, AProgress, MaximumSemanticStyleLearningWork, ASharedWork);
            Break;
          except
            on E: EWfcSequence do
            begin
              { When combining rich instrumental styles pushes a dense context
                provider past WFC_SEQUENCE_MAX_STATE_COUNT (1024), step down
                that provider's Markov order (e.g. 2 -> 1) while keeping voice
                providers at Order >= 2 so hold-continuation history stays valid. }
              if AUnionVocabulary and (LTargetOrder > 1) and
                (ADefinition.Providers[LProvider].Contract.Vocabulary <> spvVoice) and
                (Pos('state count exceeds', E.Message) > 0) then
              begin
                FreeAndNil(LModel);
                Dec(LTargetOrder);
              end
              else
                raise;
            end;
          end;
        end;
        ADefinition.Providers[LProvider].ModelText := EncodeWfcSequenceText(LModel);
      end;
      if AUnionVocabulary then
      begin
        ADefinition.Providers[LProvider].VocabularySha256 := SemanticVocabularyIdentity(
          ADefinition.Providers[LProvider].ModelText,
          ADefinition.Providers[LProvider].Contract, AProgress);
        { Both complete parent archives retain the contributing vocabularies.
          A union is not an unchanged frozen vocabulary from one parent. }
        ADefinition.Providers[LProvider].VocabularyAncestor := '';
      end
      else
      begin
        Require(SemanticVocabularyIdentity(ADefinition.Providers[LProvider].ModelText,
          ADefinition.Providers[LProvider].Contract, AProgress) =
          ADefinition.Providers[LProvider].VocabularySha256,
          'Blend changes frozen ordered vocabulary; rebuild vocabulary explicitly');
      end;
    finally
      LModel.Free;
      LOriginal.Free;
    end;
  end;
  ReportWork(AProgress, 'semantic_relearn_providers', wuItems, Length(ADefinition.Providers), Length(ADefinition.Providers));
end;

function SoundBytes(const ADefinition: TSemanticStyleDefinition;
  const ARole: String; const AEnvelope: Boolean): TAudioBytes;
var
  LIndex: Integer;
begin
  Result := nil;
  for LIndex := 0 to High(ADefinition.Sounds) do
  begin
    if ADefinition.Sounds[LIndex].RoleId = ARole then
    begin
      if AEnvelope then
      begin
        Result := Copy(ADefinition.Sounds[LIndex].Envelope);
      end
      else
      begin
        Result := Copy(ADefinition.Sounds[LIndex].Timbre);
      end;
      Exit;
    end;
  end;
end;

function FindSoundSource(const ASources: TSemanticSources; const AHash: String): Integer;
begin
  for Result := 0 to High(ASources) do
  begin
    if ASources[Result].Sha256 = AHash then
    begin
      Exit;
    end;
  end;
  raise EAudio.Create('Sound contribution is absent from retained semantic ledger');
end;

function MixSound(const ALeftBytes, ARightBytes: TAudioBytes;
  const ALeftWeight, ARightWeight: Integer; const AEnvelope: Boolean;
  const APolicy: TSemanticSoundRepeatPolicy; const ASources: TSemanticSources): TAudioBytes;
var
  LLeft: TWaveStyleProfile;
  LRight: TWaveStyleProfile;
  LBlend: TWaveStyleProfile;
  LFirst: Integer;
  LSecond: Integer;
  LSource: Integer;
  LOther: Integer;
  LFirstWeight: Integer;
  LSecondWeight: Integer;
  LTimbreLeft: Integer;
  LTimbreRight: Integer;
  LEnvelopeLeft: Integer;
  LEnvelopeRight: Integer;
begin
  Result := nil;
  if ALeftWeight + ARightWeight = 0 then
  begin
    Exit;
  end;
  Require((ALeftWeight = 0) or (Length(ALeftBytes) > 0), 'Selected left sound capability is absent');
  Require((ARightWeight = 0) or (Length(ARightBytes) > 0), 'Selected right sound capability is absent');
  if ARightWeight = 0 then
  begin
    Exit(Copy(ALeftBytes));
  end;
  if ALeftWeight = 0 then
  begin
    Exit(Copy(ARightBytes));
  end;
  LLeft := DecodeWaveStyle(ALeftBytes);
  LRight := nil;
  LBlend := nil;
  try
    LRight := DecodeWaveStyle(ARightBytes);
    for LFirst := 0 to LLeft.SourceCount - 1 do
    begin
      if AEnvelope then
      begin
        LFirstWeight := LLeft.EnvelopeWeightAt(LFirst);
      end
      else
      begin
        LFirstWeight := LLeft.TimbreWeightAt(LFirst);
      end;
      if LFirstWeight = 0 then
      begin
        Continue;
      end;
      LSource := FindSoundSource(ASources, LLeft.EvidenceAt(LFirst).Source.Sha256);
      for LSecond := 0 to LRight.SourceCount - 1 do
      begin
        if AEnvelope then
        begin
          LSecondWeight := LRight.EnvelopeWeightAt(LSecond);
        end
        else
        begin
          LSecondWeight := LRight.TimbreWeightAt(LSecond);
        end;
        if LSecondWeight = 0 then
        begin
          Continue;
        end;
        LOther := FindSoundSource(ASources, LRight.EvidenceAt(LSecond).Source.Sha256);
        if PossiblySameOrigin(ASources[LSource], ASources[LOther]) and
          (ASources[LSource].OriginStartFrame < ASources[LOther].OriginEndFrame) and
          (ASources[LOther].OriginStartFrame < ASources[LSource].OriginEndFrame) then
        begin
          Require((APolicy = ssrpAddExact) and (ASources[LSource].Sha256 = ASources[LOther].Sha256),
            'Repeated sound evidence needs explicit addition of exact source evidence; derivative overlap rejects');
        end;
      end;
    end;
    LTimbreLeft := 0;
    LTimbreRight := 0;
    LEnvelopeLeft := 0;
    LEnvelopeRight := 0;
    if AEnvelope then
    begin
      LEnvelopeLeft := ALeftWeight;
      LEnvelopeRight := ARightWeight;
    end
    else
    begin
      LTimbreLeft := ALeftWeight;
      LTimbreRight := ARightWeight;
    end;
    { The sound profile's required ancillary rhythm/context remains an explicit
      left selection. It is not imported into the semantic musical providers. }
    LBlend := TWaveStyleProfile.CreateBlendLayers(LLeft, LRight, 0, 0, 1, 0,
      0, 0, LTimbreLeft, LTimbreRight, LEnvelopeLeft, LEnvelopeRight);
    Result := LBlend.Encode;
  finally
    LBlend.Free;
    LRight.Free;
    LLeft.Free;
  end;
end;

procedure BindInstrumentalBlend(var ADefinition: TSemanticStyleDefinition;
  const ALeft, ARight: TSemanticStyleDefinition; const ARecipe: TSemanticBlendRecipe);
var
  LParents: array[0..1] of TSemanticStyleDefinition;
  LPitched: Integer;
  LDrums: Integer;
  LSide: Integer;
  LControl: Integer;
  LProvider: Integer;
  LTails: array[0..1] of Int64;
  I: Integer;
begin
  LParents[0] := ALeft;
  LParents[1] := ARight;
  LPitched := Length(ADefinition.VoiceRanges);
  LDrums := Length(ADefinition.Instrumental.Percussion);
  Require((Length(ARecipe.Instrumental.Parts) = LPitched + LDrums) and
    (Length(ARecipe.Sounds) = 0),
    'Instrumental blend needs one explicit sound/effect/expression choice per part');
  for I := 0 to 1 do
  begin
    LTails[I] := LParents[I].Instrumental.Options.TailFrames;
    if LParents[I].Instrumental.SampleRate <> ADefinition.Instrumental.SampleRate then
    begin
      LTails[I] := SampleFramesFromSeconds(LTails[I] /
        LParents[I].Instrumental.SampleRate, ADefinition.Instrumental.SampleRate, frCeiling);
    end;
  end;
  ADefinition.Instrumental.Options.TailFrames := MusicBlendSoundTailFrames(
    ARecipe.Instrumental.BaseParent, ARecipe.Instrumental.MasterParent,
    ARecipe.Instrumental.Parts, LTails[0], LTails[1]);
  ADefinition.Instrumental.Options.TempoMicroseconds := MusicBlendTempo(
    ARecipe.Instrumental.TempoMode, ARecipe.Instrumental.BaseParent, ARecipe.Providers,
    ALeft.Instrumental.Options.TempoMicroseconds, ARight.Instrumental.Options.TempoMicroseconds);
  ADefinition.Instrumental.LabelText := ARecipe.Instrumental.LabelText;
  ADefinition.Instrumental.Origin :=
    'Experimental selective instrumental blend; actual source and operator origins remain in both parents';
  ADefinition.Instrumental.Mix := CopyStemMixRecipe(
    LParents[ARecipe.Instrumental.MasterParent].Instrumental.Mix);
  ADefinition.Instrumental.Form := CopyMusicForm(
    LParents[ARecipe.Instrumental.FormParent].Instrumental.Form);
  if (ARecipe.Instrumental.TempoMode <> mbtBase) and
     (Length(ADefinition.Instrumental.Form) > 0) then
    with ADefinition.Instrumental do
      Options.MusicFrames := MusicFormFrames(Form, Options.TicksPerQuarter,
        Options.StepTicks, Options.TempoMicroseconds, SampleRate);
  if ARecipe.Instrumental.OverrideContextBinding then
  begin
    ADefinition.Instrumental.Options.ContextBinding := ARecipe.Instrumental.ContextBinding;
  end;
  SetLength(ADefinition.Instrumental.Expression, LPitched + LDrums);
  for I := 0 to LPitched + LDrums - 1 do
  begin
    LSide := ARecipe.Instrumental.Parts[I].InstrumentParent;
    if I < LPitched then
    begin
      ADefinition.Instrumental.Instruments[I] := CopyInstrumentRecipe(
        LParents[LSide].Instrumental.Instruments[I]);
      LControl := ARecipe.Providers[I + 2].ControlParent;
      ADefinition.VoiceRanges[I] := LParents[LControl].VoiceRanges[I];
      if ARecipe.Instrumental.UnionPitchRanges then
      begin
        if ARecipe.Providers[I + 2].LeftWeight = 0 then
        begin
          ADefinition.VoiceRanges[I] := ARight.VoiceRanges[I];
        end
        else if ARecipe.Providers[I + 2].RightWeight = 0 then
        begin
          ADefinition.VoiceRanges[I] := ALeft.VoiceRanges[I];
        end
        else
        begin
          if ARight.VoiceRanges[I].MinimumPitch < ADefinition.VoiceRanges[I].MinimumPitch then
          begin
            ADefinition.VoiceRanges[I].MinimumPitch := ARight.VoiceRanges[I].MinimumPitch;
          end;
          if ALeft.VoiceRanges[I].MinimumPitch < ADefinition.VoiceRanges[I].MinimumPitch then
          begin
            ADefinition.VoiceRanges[I].MinimumPitch := ALeft.VoiceRanges[I].MinimumPitch;
          end;
          if ARight.VoiceRanges[I].MaximumPitch > ADefinition.VoiceRanges[I].MaximumPitch then
          begin
            ADefinition.VoiceRanges[I].MaximumPitch := ARight.VoiceRanges[I].MaximumPitch;
          end;
          if ALeft.VoiceRanges[I].MaximumPitch > ADefinition.VoiceRanges[I].MaximumPitch then
          begin
            ADefinition.VoiceRanges[I].MaximumPitch := ALeft.VoiceRanges[I].MaximumPitch;
          end;
        end;
      end;
    end
    else
    begin
      LProvider := I + 3;
      LControl := ARecipe.Providers[LProvider].ControlParent;
      ADefinition.Instrumental.Percussion[I - LPitched] :=
        LParents[LControl].Instrumental.Percussion[I - LPitched];
      ADefinition.Instrumental.Percussion[I - LPitched].Settings :=
        LParents[LSide].Instrumental.Percussion[I - LPitched].Settings;
      ADefinition.Instrumental.Percussion[I - LPitched].Origin :=
        LParents[LSide].Instrumental.Percussion[I - LPitched].Origin;
    end;
    LSide := ARecipe.Instrumental.Parts[I].EffectsParent;
    ADefinition.Instrumental.Mix.Parts[I] := LParents[LSide].Instrumental.Mix.Parts[I];
    LSide := ARecipe.Instrumental.Parts[I].ExpressionParent;
    ADefinition.Instrumental.Expression[I] := DefaultMusicalExpression;
    if Length(LParents[LSide].Instrumental.Expression) > 0 then
    begin
      ADefinition.Instrumental.Expression[I] := LParents[LSide].Instrumental.Expression[I];
    end;
  end;
end;

constructor TSemanticStyle.CreateBlend(const ALeft, ARight: TSemanticStyle;
  const ARecipe: TSemanticBlendRecipe;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork);
var
  LParents: array[0..1] of TSemanticStyle;
  LDefinitions: array[0..1] of TSemanticStyleDefinition;
  LDefinition: TSemanticStyleDefinition;
  LModels: array[0..1] of TWfcSequenceModel;
  LSourceMaps: array[0..1] of array of Integer;
  LSide: Integer;
  LSource: Integer;
  LOther: Integer;
  LFound: Integer;
  LRun: Integer;
  LProvider: Integer;
  LCount: Integer;
  LWeight: Integer;
  LWide: Int64;
  LSound: TSemanticSound;
  LInstrumental: Boolean;
  LContracts: array[0..1] of TProviderContract;
  LBase: Integer;
  LBuildWork: TSemanticArchiveWork;
begin
  inherited Create;
  LBuildWork := AWork;
  if LBuildWork = nil then LBuildWork := TSemanticArchiveWork.Create;
  try
  Require((ALeft <> nil) and (ARight <> nil), 'Semantic blend requires two complete parents');
  LInstrumental := ALeft.FDefinition.Instrumental.Enabled or ARight.FDefinition.Instrumental.Enabled;
  Require(not LInstrumental or (ALeft.FDefinition.Instrumental.Enabled and
    ARight.FDefinition.Instrumental.Enabled and ARecipe.Instrumental.Enabled),
    'Instrumental blend requires two complete instrumental parents and explicit sound/expression choices');
  Require(LInstrumental or (not ARecipe.Instrumental.Enabled and
    (Length(ARecipe.Instrumental.Parts) = 0) and (ARecipe.Instrumental.LabelText = '')),
    'Instrumental sound choices require instrumental parents');
  FDepth := ALeft.Depth;
  if ARight.Depth > FDepth then
  begin
    FDepth := ARight.Depth;
  end;
  Inc(FDepth);
  FRecipe := CloneRecipe(ARecipe);
  FKind := 2;
  if LInstrumental then
  begin
    FKind := 3;
  end;
  FInheritedJoints := True;
  LParents[0] := ALeft;
  LParents[1] := ARight;
  LDefinitions[0] := ALeft.CopyDefinition(AProgress);
  LDefinitions[1] := ARight.CopyDefinition(AProgress);
  Require((Length(LDefinitions[0].Providers) = Length(LDefinitions[1].Providers)) and
    (Length(FRecipe.Providers) = Length(LDefinitions[0].Providers)),
    'Blend needs compatible complete provider inventories and an explicit recipe per provider');
  Require(ActivePolicyIdentity(LDefinitions[0]) = ActivePolicyIdentity(LDefinitions[1]),
    'Active dependency policies differ; choose an explicitly rebuilt graph before blending');
  LBase := 0;
  if LInstrumental then
  begin
    LBase := FRecipe.Instrumental.BaseParent;
    Require((Length(LDefinitions[0].VoiceRanges) = Length(LDefinitions[1].VoiceRanges)) and
      (Length(LDefinitions[0].Instrumental.Percussion) = Length(LDefinitions[1].Instrumental.Percussion)),
      'Instrumental blend changes the pitched/drum role layout');
  end;
  LDefinition := LParents[LBase].CopyDefinition(AProgress);
  if LInstrumental then
  begin
    BindInstrumentalBlend(LDefinition, LDefinitions[0], LDefinitions[1], FRecipe);
  end;
  LDefinition.Sources := nil;
  LDefinition.Runs := nil;
  LDefinition.Sounds := nil;
  LDefinition.Corpus := Default(TSemanticCorpusEvidence);
  ReportWork(AProgress, 'semantic_blend_providers', wuItems, 0, Length(LDefinition.Providers));
  for LProvider := 0 to High(LDefinition.Providers) do
  begin
    ReportWork(AProgress, 'semantic_blend_providers', wuItems, LProvider, Length(LDefinition.Providers));
    LContracts[0] := CopyProviderContract(LDefinitions[0].Providers[LProvider].Contract);
    LContracts[1] := CopyProviderContract(LDefinitions[1].Providers[LProvider].Contract);
    if LInstrumental then
    begin
      for LSide := 0 to 1 do
      begin
        Require(LContracts[LSide].Vocabulary in
          [spvHarmony, spvRhythm, spvVoice, spvMusicalContext, spvPercussion],
          'Instrumental blend requires canonical musical provider codecs');
        { Source run scopes and descriptive provenance domains are not token
          meaning. The explicit base selects output scope; parent ledgers keep
          their complete original clocks, labels and observations. }
        LContracts[LSide].Scope := LDefinitions[LBase].Providers[LProvider].Contract.Scope;
        LContracts[LSide].MusicalDomain := 'pythian.instrumental.symbolic.v1';
      end;
    end;
    RequireCompatibleProvider(LContracts[0], LContracts[1]);
    if not LInstrumental then
    begin
      Require(LDefinitions[0].Providers[LProvider].VocabularySha256 =
        LDefinitions[1].Providers[LProvider].VocabularySha256,
        'Blend requires identical frozen ordered provider vocabularies');
    end;
    Require(FRecipe.Providers[LProvider].LeftWeight + FRecipe.Providers[LProvider].RightWeight > 0,
      'Every semantic provider needs an explicit positive selected parent');
    LModels[0] := DecodeWfcSequenceText(LDefinitions[0].Providers[LProvider].ModelText);
    LModels[1] := nil;
    try
      LModels[1] := DecodeWfcSequenceText(LDefinitions[1].Providers[LProvider].ModelText);
      if not LInstrumental then
        Require(LModels[0].Order = LModels[1].Order, 'Blend model history orders differ');
    finally
      LModels[1].Free;
      LModels[0].Free;
    end;
    LSide := 0;
    if FRecipe.Providers[LProvider].LeftWeight = 0 then
    begin
      LSide := 1;
    end;
    LDefinition.Providers[LProvider] := LDefinitions[LSide].Providers[LProvider];
    if LInstrumental then
    begin
      LDefinition.Providers[LProvider].Contract.Scope := LContracts[LSide].Scope;
      LDefinition.Providers[LProvider].Contract.MusicalDomain := LContracts[LSide].MusicalDomain;
    end;
    LDefinition.Providers[LProvider].VocabularyAncestor := LParents[LSide].Identity;
    LSide := FRecipe.Providers[LProvider].ControlParent;
    LDefinition.Providers[LProvider].Preferences := LDefinitions[LSide].Providers[LProvider].Preferences;
    LDefinition.Providers[LProvider].Constraints := LDefinitions[LSide].Providers[LProvider].Constraints;
    LDefinition.Providers[LProvider].Scopes :=
      CopyInstrumentalScopes(LDefinitions[LSide].Providers[LProvider].Scopes);
    if (FRecipe.Providers[LProvider].LeftWeight > 0) and
      (FRecipe.Providers[LProvider].RightWeight > 0) then
    begin
      LDefinition.Providers[LProvider].ExtractionPolicy :=
        'Actual weighted replay; original extraction policies retained in parent provider evidence';
    end;
  end;
  ReportWork(AProgress, 'semantic_blend_providers', wuItems, Length(LDefinition.Providers), Length(LDefinition.Providers));
  for LSide := 0 to 1 do
  begin
    ReportWork(AProgress, 'semantic_blend_sources', wuItems, 0, Length(LDefinitions[LSide].Sources), LSide);
    SetLength(LSourceMaps[LSide], Length(LDefinitions[LSide].Sources));
    for LSource := 0 to High(LDefinitions[LSide].Sources) do
    begin
      ReportWork(AProgress, 'semantic_blend_sources', wuItems, LSource, Length(LDefinitions[LSide].Sources), LSide);
      LFound := -1;
      for LOther := 0 to High(LDefinition.Sources) do
      begin
        if (LDefinition.Sources[LOther].Sha256 = LDefinitions[LSide].Sources[LSource].Sha256) and
          (LDefinition.Sources[LOther].PreparationSha256 =
            LDefinitions[LSide].Sources[LSource].PreparationSha256) then
        begin
          Require(SourceIdentity(LDefinition.Sources[LOther]) =
            SourceIdentity(LDefinitions[LSide].Sources[LSource]), 'Shared source declarations conflict');
          LFound := LOther;
          Break;
        end;
      end;
      if LFound < 0 then
      begin
        LFound := Length(LDefinition.Sources);
        Require(LFound < MaximumSemanticStyleSources, 'Blend exceeds retained exposure ledger bound');
        SetLength(LDefinition.Sources, LFound + 1);
        LDefinition.Sources[LFound] := LDefinitions[LSide].Sources[LSource];
        if LInstrumental and (FRecipe.RepeatPolicy = srpAddExplicit) then
        begin
          for LOther := 0 to LFound - 1 do
          begin
            if SameOrigin(LDefinition.Sources[LOther], LDefinition.Sources[LFound]) and
              (LDefinition.Sources[LOther].OriginSampleRate = LDefinition.Sources[LFound].OriginSampleRate) and
              (LDefinition.Sources[LOther].OriginFrameCount = LDefinition.Sources[LFound].OriginFrameCount) and
              (LDefinition.Sources[LOther].Split = LDefinition.Sources[LFound].Split) and
              (LDefinition.Sources[LOther].Exposure = LDefinition.Sources[LFound].Exposure) then
            begin
              { Unify local source_group aliases (e.g. whole-track vs saved-clip
                metadata labels) when both refer to the exact same physical parent. }
              LDefinition.Sources[LFound].GroupId := LDefinition.Sources[LOther].GroupId;
              Break;
            end;
          end;
        end;
      end;
      LSourceMaps[LSide][LSource] := LFound;
    end;
    ReportWork(AProgress, 'semantic_blend_sources', wuItems, Length(LDefinitions[LSide].Sources), Length(LDefinitions[LSide].Sources), LSide);
    ReportWork(AProgress, 'semantic_blend_runs', wuItems, 0, Length(LDefinitions[LSide].Runs), LSide);
    for LRun := 0 to High(LDefinitions[LSide].Runs) do
    begin
      ReportWork(AProgress, 'semantic_blend_runs', wuItems, LRun, Length(LDefinitions[LSide].Runs), LSide);
      LCount := Length(LDefinition.Runs);
      SetLength(LDefinition.Runs, LCount + 1);
      LDefinition.Runs[LCount] := LDefinitions[LSide].Runs[LRun];
      LDefinition.Runs[LCount].SourceIndex := LSourceMaps[LSide][LDefinition.Runs[LCount].SourceIndex];
      LDefinition.Runs[LCount].Weights := Copy(LDefinitions[LSide].Runs[LRun].Weights);
      for LProvider := 0 to High(LDefinition.Providers) do
      begin
        if LSide = 0 then
        begin
          LWeight := FRecipe.Providers[LProvider].LeftWeight;
        end
        else
        begin
          LWeight := FRecipe.Providers[LProvider].RightWeight;
        end;
        LWide := Int64(LDefinition.Runs[LCount].Weights[LProvider]) * LWeight;
        Require(LWide <= High(Integer), 'Semantic blend multiplication exceeds integer bound');
        LDefinition.Runs[LCount].Weights[LProvider] := Integer(LWide);
      end;
    end;
    ReportWork(AProgress, 'semantic_blend_runs', wuItems, Length(LDefinitions[LSide].Runs), Length(LDefinitions[LSide].Runs), LSide);
  end;
  CanonicalContributions(LDefinition, FRecipe.RepeatPolicy, LInstrumental);
  RelearnBlend(LDefinition, LDefinitions[0], LDefinitions[1], AProgress, LInstrumental, LBuildWork.Budget);
  for LSource := 0 to High(FRecipe.Sounds) do
  begin
    LSound := Default(TSemanticSound);
    LSound.RoleId := FRecipe.Sounds[LSource].RoleId;
    LSound.Timbre := MixSound(SoundBytes(LDefinitions[0], LSound.RoleId, False),
      SoundBytes(LDefinitions[1], LSound.RoleId, False),
      FRecipe.Sounds[LSource].LeftTimbreWeight, FRecipe.Sounds[LSource].RightTimbreWeight,
      False, FRecipe.Sounds[LSource].RepeatPolicy, LDefinition.Sources);
    LSound.Envelope := MixSound(SoundBytes(LDefinitions[0], LSound.RoleId, True),
      SoundBytes(LDefinitions[1], LSound.RoleId, True),
      FRecipe.Sounds[LSource].LeftEnvelopeWeight, FRecipe.Sounds[LSource].RightEnvelopeWeight,
      True, FRecipe.Sounds[LSource].RepeatPolicy, LDefinition.Sources);
    Require((Length(LSound.Timbre) > 0) or (Length(LSound.Envelope) > 0),
      'Omitted sound role should have no recipe entry');
    LCount := Length(LDefinition.Sounds);
    SetLength(LDefinition.Sounds, LCount + 1);
    LDefinition.Sounds[LCount] := LSound;
  end;
  Finish(LDefinition, ALeft, ARight, ARegistry, AAdmission, AProgress, LBuildWork);
  finally if LBuildWork <> AWork then LBuildWork.Free end;
end;

function TSemanticStyle.BlendTempoMode: TMusicBlendTempo;
begin
  Result := mbtBase;
  if FKind = 3 then Result := FRecipe.Instrumental.TempoMode;
end;

function TSemanticStyle.CopyBlendRecipe: TSemanticBlendRecipe;
begin
  Require(FKind in [2, 3], 'Only a semantic blend has a blend recipe');
  Result := CloneRecipe(FRecipe);
end;

function TSemanticStyle.CopyParent(const ASide: Integer;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback): TSemanticStyle;
var LIdentity: String; I: Integer; LWork: TSemanticArchiveWork;
begin
  Require(ASide in [0, 1], 'Semantic parent side must be zero or one');
  Result := nil;
  LIdentity := FArchive.ParentIdentity(ASide);
  if LIdentity = '' then Exit;
  LWork := TSemanticArchiveWork.Create;
  try
    for I := 0 to FArchive.Count - 1 do if FArchive.Identity(I) = LIdentity then
      Exit(DecodeSemanticStyle(FArchive.Encode(I, LWork, AProgress),
        ARegistry, AAdmission, AProgress));
    raise EAudio.Create('Saved semantic parent is missing from its closed ancestry');
  finally LWork.Free end;
end;

function TSemanticStyle.CopyDefinition(const AProgress: TWorkProgressCallback): TSemanticStyleDefinition;
begin
  Result := ReadDefinition(DefinitionBytes(FDefinition, AProgress), AProgress);
end;

function SemanticArchiveKindName(const AKind: Integer): String;
begin
  case AKind of
    0: Result := 'source';
    1: Result := 'derived';
    2, 3: Result := 'blend';
    4: Result := 'instrumental_variant';
  else
    Result := 'unknown';
  end;
end;

function TSemanticStyle.InspectAncestry: TSemanticAncestryReport;
var
  I, J, LNodeCount: Integer;
  LSeen: array of String;
  LDup: Boolean;
  LHdr: TSemanticArchiveNode;
begin
  Result := Default(TSemanticAncestryReport);
  Result.Identity := FIdentity;
  Result.Depth := FDepth;
  Result.ArchiveNodeCount := FNodeCount;
  Result.RunCount := Length(FDefinition.Runs);
  Result.ProviderCount := Length(FDefinition.Providers);
  Result.ArchivePayloadBytes := GetArchivePayloadBytes;

  LSeen := nil;
  for I := 0 to High(FDefinition.Sources) do
  begin
    LDup := False;
    for J := 0 to High(LSeen) do
      if LSeen[J] = FDefinition.Sources[I].Sha256 then
      begin
        LDup := True;
        Break;
      end;
    if LDup then
      Inc(Result.DuplicateSourceCount)
    else
    begin
      J := Length(LSeen);
      SetLength(LSeen, J + 1);
      LSeen[J] := FDefinition.Sources[I].Sha256;
      Inc(Result.UniqueSourceCount);
    end;
  end;

  if FArchive <> nil then
  begin
    LNodeCount := FArchive.Count;
    Result.ArchiveNodeCount := LNodeCount;
    SetLength(Result.Nodes, LNodeCount);
    for I := 0 to LNodeCount - 1 do
    begin
      LHdr := FArchive.NodeHeader(I);
      Result.Nodes[I].Identity := LHdr.Identity;
      Result.Nodes[I].Kind := LHdr.Kind;
      Result.Nodes[I].KindName := SemanticArchiveKindName(LHdr.Kind);
      Result.Nodes[I].ParentLeft := LHdr.Parent;
      Result.Nodes[I].ParentRight := LHdr.OtherParent;
    end;
  end;
end;

function TSemanticStyle.Encode(const AProgress: TWorkProgressCallback): TAudioBytes;
var
  LOffset: Integer;
  LBlock: Integer;
  LStream: TAudioBytesReadStream;
begin
  Result := nil;
  SetLength(Result, Length(FBytes));
  ReportWork(AProgress, 'semantic_archive_copy', wuBytes, 0, Length(FBytes));
  LStream := TAudioBytesReadStream.Create(FBytes);
  try
    LOffset := 0;
    while LOffset < Length(FBytes) do
    begin
      LBlock := Length(FBytes) - LOffset;
      if LBlock > 65536 then
      begin
        LBlock := 65536;
      end;
      ReadStreamBytesExact(LStream, Result, LOffset, LBlock);
      Inc(LOffset, LBlock);
      ReportWork(AProgress, 'semantic_archive_copy', wuBytes, LOffset, Length(FBytes));
    end;
  finally
    LStream.Free;
  end;
end;

function DecodeSharedStyle(const ABytes: TAudioBytes;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback; const AWork: TSemanticArchiveWork): TSemanticStyle;
var LNodes: TSemanticArchiveNodes; LStyles: array of TSemanticStyle;
  LArchive: TSemanticArchive;
  LDefinition: TSemanticStyleDefinition; LDefinitionBytes: TAudioBytes;
  LRecipe: TSemanticBlendRecipe; LIO: TStyleIO; I, J, K: Integer;
  LUses: array of Integer;
  procedure ReleaseParent(const AIdentity: String);
  var N: Integer;
  begin
    if AIdentity = '' then Exit;
    for N := 0 to I - 1 do if LNodes[N].Identity = AIdentity then
    begin
      Dec(LUses[N]);
      if LUses[N] = 0 then FreeAndNil(LStyles[N]);
      Exit;
    end;
  end;
  function Parent(const AIdentity: String): TSemanticStyle;
  var N: Integer;
  begin
    Result := nil;
    if AIdentity = '' then Exit;
    for N := 0 to I - 1 do if (LNodes[N].Identity = AIdentity) and
      (LStyles[N] <> nil) then Exit(LStyles[N]);
    raise EAudio.Create('Semantic parent identity was not validated before its child');
  end;
begin
  Result := nil;
  LArchive := TSemanticArchive.CreateEncoded(ABytes, AWork, AProgress);
  SetLength(LNodes, LArchive.Count);
  for I := 0 to High(LNodes) do LNodes[I] := LArchive.NodeHeader(I);
  SetLength(LStyles, Length(LNodes)); SetLength(LUses, Length(LNodes));
  for I := 0 to High(LNodes) do for K := 0 to I - 1 do
  begin
    if LNodes[I].Parent = LNodes[K].Identity then Inc(LUses[K]);
    if LNodes[I].OtherParent = LNodes[K].Identity then Inc(LUses[K]);
  end;
  try
    for I := 0 to High(LNodes) do
    begin
      ReportWork(AProgress, 'semantic_ancestry_node', wuItems, I, Length(LNodes));
      LDefinitionBytes := LArchive.DefinitionBytes(I, AProgress);
      LDefinition := ReadDefinition(LDefinitionBytes, AProgress);
      LRecipe := Default(TSemanticBlendRecipe);
      LIO := TStyleIO.Create(LArchive.RecipeBytes(I), True, AProgress);
      try
        BlendRecipeIO(LIO, LRecipe, LNodes[I].Kind = 3); LIO.EndOfInput;
      finally LIO.Free end;
      case LNodes[I].Kind of
        0: LStyles[I] := TSemanticStyle.CreateSource(LDefinition, ARegistry, AAdmission, AProgress, AWork);
        1: LStyles[I] := TSemanticStyle.CreateDerived(Parent(LNodes[I].Parent), LDefinition,
             ARegistry, AAdmission, AProgress, AWork);
        4: LStyles[I] := TSemanticStyle.CreateInstrumentalVariant(Parent(LNodes[I].Parent),
             LDefinition.Instrumental, ARegistry, AAdmission, AProgress, AWork);
        2, 3: LStyles[I] := TSemanticStyle.CreateBlend(Parent(LNodes[I].Parent),
             Parent(LNodes[I].OtherParent), LRecipe, ARegistry, AAdmission, AProgress, AWork);
      else raise EAudio.Create('Unsupported semantic ancestry kind') end;
      Require(Sha256Bytes(DefinitionBytes(LStyles[I].FDefinition, AProgress), AProgress) =
        Sha256Bytes(LDefinitionBytes, AProgress), 'Semantic ancestry cannot rewrite its canonical model/evidence recipe');
      Require(LNodes[I].Format = 7, 'Unsupported legacy semantic archive node format; only v7 is supported');
      Require(LStyles[I].Identity = LNodes[I].Identity,
        'Semantic ancestor digest differs from its complete validated parents and recipe');
      ReleaseParent(LNodes[I].Parent); ReleaseParent(LNodes[I].OtherParent);
    end;
    ReportWork(AProgress, 'semantic_ancestry_node', wuItems, Length(LNodes), Length(LNodes));
    Result := LStyles[High(LStyles)]; LStyles[High(LStyles)] := nil;
    Result.FArchive.Free; Result.FArchive := LArchive; LArchive := nil;
  finally
    LArchive.Free;
    for J := 0 to High(LStyles) do LStyles[J].Free;
  end;
end;

function DecodeSemanticStyle(const ABytes: TAudioBytes;
  const ARegistry: TProviderCodecRegistry; const AAdmission: TProviderCodecAdmission;
  const AProgress: TWorkProgressCallback): TSemanticStyle;
var
  LAdmission: TProviderCodecAdmission;
  LOwned: Boolean;
  LIO: TStyleIO;
  LFormat: String;
  LWork: TSemanticArchiveWork;
begin
  Result := nil;
  LWork := TSemanticArchiveWork.Create;
  LAdmission := nil; LOwned := False;
  try
    LAdmission := BorrowProviderCodecAdmission(ARegistry, AAdmission, LOwned);
    LIO := TStyleIO.Create(ABytes, True, AProgress);
    try LFormat := LIO.Text finally LIO.Free end;
    Require(LFormat = 'pythian.semantic.style.v7',
      'Unsupported semantic format; only pythian.semantic.style.v7 is supported');
    Result := DecodeSharedStyle(ABytes, ARegistry, LAdmission, AProgress, LWork);
  finally
    if LOwned then
    begin
      LAdmission.Free;
    end;
    LWork.Free;
  end;
end;

function TSemanticStyle.CreateInstrument(const ARoleId: String;
  const AZones: TStyleInstrumentZones; const ASampleRate: Integer): TStyleInstrument;
var
  LIndex: Integer;
  LZone: Integer;
  LZones: TStyleInstrumentZones;
  LTimbre: TWaveStyleProfile;
  LEnvelope: TWaveStyleProfile;
begin
  for LIndex := 0 to High(FDefinition.Sounds) do
  begin
    if FDefinition.Sounds[LIndex].RoleId <> ARoleId then
    begin
      Continue;
    end;
    LTimbre := nil;
    LEnvelope := nil;
    try
      if Length(FDefinition.Sounds[LIndex].Timbre) > 0 then
      begin
        LTimbre := DecodeWaveStyle(FDefinition.Sounds[LIndex].Timbre);
      end;
      if Length(FDefinition.Sounds[LIndex].Envelope) > 0 then
      begin
        LEnvelope := DecodeWaveStyle(FDefinition.Sounds[LIndex].Envelope);
      end;
      LZones := Copy(AZones);
      for LZone := 0 to High(LZones) do
      begin
        Require((LZones[LZone].Timbre = nil) and (LZones[LZone].Envelope = nil),
          'Explicit semantic sound binding cannot silently override supplied profile selections');
        LZones[LZone].Timbre := LTimbre;
        LZones[LZone].Envelope := LEnvelope;
      end;
      Result := TStyleInstrument.Create(LZones, ASampleRate);
      Exit;
    finally
      LTimbre.Free;
      LEnvelope.Free;
    end;
  end;
  raise EAudio.Create('Semantic style has no saved sound binding for role');
end;

end.
