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

unit pythian.wfc.musical.context;

{$mode delphi}
{$H+}

interface

uses pythian.progress, pythian.wfc.layers, pythian.wfc.learning, pythian.wfc.providers,
  pythian.wfc.voices, wfc, wfc_model, wfc_sequence, wfc_sequence_graph,
  wfc_music_voices_graph;

const
  MusicalContextPassName = 'musical-context';
  ChordRhythmAnchorPrefix = 'ca1:';

type
  { One actual WFC context pass retains synchronized symbolic role histories.
    H/R and the explicitly selected role constrain the next conditional graph.
    Other role pitches are not pinned; their named graphs remain independently solved.
    No cross-group backtracking is claimed. }
  TMusicalContextPlan = class
  private
    FSession: TLearnedLayerSession;
    FAccepted: TLayerSequences;
    FMasks: TWfcSequenceTokenConstraints;
    FPreferences: TLayerTokenPreferences;
    FOptions: TVoiceSessionOptions;
    FRoleNames: TLayerNames;
    FDrivenRole: Integer;
  public
    constructor Create(const AModel: TWfcSequenceModel;
      const ARoleNames: TLayerNames; const AOptions: TVoiceSessionOptions;
      const AMasks: TVoiceMasks; const APreferences: TVoicePreferences;
      const AProgress: TWorkProgressCallback = nil);
    destructor Destroy; override;
    function TryGenerate(out AReport: TGraphNegotiationReport;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    function CopyGraph: TLayerGraphPasses;
    function CopyTokens: TWfcModelTokens;
    function CopyStates: TWfcSequenceStateIndices;
    function CopyModel: TWfcSequenceModel;
    function CopyProvider: TStyleProviderDescription;
    function CopyConstraints: TWfcSequenceTokenConstraints;
    function CopyPreferences: TLayerTokenPreferences;
    function BindMasks(const AMasks: TVoiceMasks): TVoiceMasks;
    property DrivenRole: Integer read FDrivenRole;
  end;

{ Shared context-to-musical-domain projection for finite and frontier consumers.
  Returns detached masks; no solve, source inference or caller mutation. }
function BindMusicalContextTokens(const ATokens: TWfcModelTokens;
  const ARoleCount: Integer; const AMasks: TVoiceMasks;
  const AAllRoles: Boolean = False;
  const AProgress: TWorkProgressCallback = nil): TVoiceMasks;

{ Big Boss: declare this musical provider in the primary negotiated voice graph.
  The source and H/R/selected roles then share one future window and frontier.
  Reuses BindMusicalContextTokens for musical semantics; WFC owns composition,
  solving and independent proof. Models remain borrowed and immutable. }
function ComposeMusicalContextGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AContext: TWfcSequenceModel; const AAllRoles: Boolean = False;
  const AProgress: TWorkProgressCallback = nil): TWfcMusicVoicesGraphConfig;

{ Generalized chord-rhythm quotient helpers.
  Collapses the Cartesian (bass x chord x lead) musical-context model into an
  exact state-lumped quotient over (chord-scale harmony, joint rhythm, chord
  voicing) with zero invented transitions. Bass and lead stay harmonically
  grounded via wmehmAllowed while recombining freely across the full WFC graph. }
function IsChordRhythmAnchorToken(const AToken: String): Boolean;
function IsChordRhythmAnchorModel(const AModel: TWfcSequenceModel): Boolean;
function SplitChordRhythmAnchorToken(const AToken: String;
  out AHarmony, AChordVoice: String): Boolean;
procedure BuildChordRhythmQuotientModels(const AContext: TWfcSequenceModel;
  out AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback = nil);
function BindChordRhythmAnchorTokens(const ATokens: TWfcModelTokens;
  const ARoleCount: Integer; const AMasks: TVoiceMasks;
  const AProgress: TWorkProgressCallback = nil): TVoiceMasks;
function AttachChordRhythmAnchorGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback = nil): TWfcMusicVoicesGraphConfig;
function ComposeChordRhythmGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AContext: TWfcSequenceModel;
  out AOwnedHarmony, AOwnedAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback = nil): TWfcMusicVoicesGraphConfig;
function ComposeChordRhythmGraphWithModels(const AConfig: TWfcMusicVoicesGraphConfig;
  const AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback = nil): TWfcMusicVoicesGraphConfig;
procedure BuildChordRhythmQuotientModelsFromSamples(
  const ASamples: TWeightedSequenceSamples; const AOrder, AMaximumObservations: Integer;
  out AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback = nil);

implementation

uses Classes, SysUtils, pythian.audio, wfc_music_sequence, wfc_music_ensemble, wfc_music_ensemble_graph;

function TokenAllowed(const AMasks: TVoiceMasks; const AProvider, ACell: Integer;
  const AToken: String): Boolean;
var
  LMask: TWfcSequenceTokenConstraint;
  LAlternative: String;
  LFound: Boolean;
begin
  Result := True;
  if AProvider >= Length(AMasks) then Exit;
  for LMask in AMasks[AProvider] do
  begin
    if LMask.Position <> ACell then Continue;
    LFound := False;
    for LAlternative in LMask.AllowedTokens do
      if LAlternative = AToken then LFound := True;
    if not LFound then Exit(False);
  end;
end;

function ContextVoiceToken(const AChoice: TStyleProviderChoice; const ARole: Integer): String;
var
  LFrame: TWfcMusicEnsembleFrame;
begin
  LFrame.Voices := nil;
  SetLength(LFrame.Voices, 1);
  LFrame.Voices[0] := AChoice.Context.Frame.Voices[ARole];
  Result := EncodeWfcMusicEnsembleFrame(LFrame);
end;

function DrivenVoiceToken(const AChoice: TStyleProviderChoice): String;
begin
  Result := '';
  if AChoice.Context.DrivenRole >= 0 then
    Result := ContextVoiceToken(AChoice, AChoice.Context.DrivenRole);
end;

constructor TMusicalContextPlan.Create(const AModel: TWfcSequenceModel;
  const ARoleNames: TLayerNames; const AOptions: TVoiceSessionOptions;
  const AMasks: TVoiceMasks; const APreferences: TVoicePreferences;
  const AProgress: TWorkProgressCallback);
var
  LLayers: TLearnedLayers;
  LOptions: TLayerGenerationOptions;
  LContext: String;
  LHarmony: String;
  LRhythm: String;
  LTokens: TWfcModelTokens;
  LHarmonies: TWfcModelTokens;
  LRhythms: TWfcModelTokens;
  LDrivenTokens: TWfcModelTokens;
  LChoice: TStyleProviderChoice;
  LCell, LIndex, LProvider, LCount: Integer;
  LTargetProvider: Integer;
  LLastProvider: Integer;
  LTargetToken: String;
  LWeight: Int64;
  LPreference: TLayerTokenPreference;
begin
  inherited Create;
  FDrivenRole := -1;
  if (AModel = nil) or (Length(ARoleNames) < 1) or (Length(ARoleNames) > 6) then
    raise EAudio.Create('Musical context requires a model and ordered roles');
  if (AOptions.CellCount < 1) or (AOptions.CellCount > MaximumLayerCells) or
    (Int64(AModel.StateCount) * AOptions.CellCount > MaximumLayerStateCells) or
    ((Length(AMasks) <> 0) and (Length(AMasks) <> Length(ARoleNames) + 2)) or
    ((Length(APreferences) <> 0) and (Length(APreferences) <> Length(ARoleNames) + 2)) then
    raise EAudio.Create('Musical context exceeds its cell/state or role-control bounds');
  FOptions := AOptions;
  FRoleNames := Copy(ARoleNames);
  SetLength(LHarmonies, AModel.PublicTokenCount);
  SetLength(LRhythms, AModel.PublicTokenCount);
  SetLength(LDrivenTokens, AModel.PublicTokenCount);
  if AModel.PublicTokenCount < 1 then
    raise EAudio.Create('Musical context has no symbolic vocabulary');
  for LIndex := 0 to AModel.PublicTokenCount - 1 do
  begin
    LContext := AModel.PublicTokenAt(LIndex);
    LChoice := DecodeStyleProviderChoice(spvMusicalContext, LContext);
    if LIndex = 0 then FDrivenRole := LChoice.Context.DrivenRole;
    if LChoice.Context.DrivenRole <> FDrivenRole then
      raise EAudio.Create('Musical context cannot mix driven-role assignments');
    LHarmony := EncodeWfcMusicPitchClassSet(LChoice.Harmony);
    LRhythm := EncodeWfcMusicRhythmFrame(LChoice.Rhythm);
    LHarmonies[LIndex] := LHarmony;
    LRhythms[LIndex] := LRhythm;
    LDrivenTokens[LIndex] := DrivenVoiceToken(LChoice);
    if (LChoice.Harmony.StepsPerOctave <> 12) or
      (Length(LChoice.Rhythm.Actions) <> Length(ARoleNames)) then
      raise EAudio.Create('Joint context must use the same twelve-step pitch domain and ordered roles');
  end;
  SetLength(FMasks, AOptions.CellCount);
  for LCell := 0 to AOptions.CellCount - 1 do
  begin
    ReportWork(AProgress, 'context_prepare_masks', wuItems, LCell, AOptions.CellCount);
    LTokens := nil;
    for LIndex := 0 to AModel.PublicTokenCount - 1 do
    begin
      LContext := AModel.PublicTokenAt(LIndex);
      LHarmony := LHarmonies[LIndex];
      LRhythm := LRhythms[LIndex];
      if TokenAllowed(AMasks, 0, LCell, LHarmony) and
        TokenAllowed(AMasks, 1, LCell, LRhythm) and
        ((FDrivenRole < 0) or TokenAllowed(AMasks, FDrivenRole + 2, LCell,
          LDrivenTokens[LIndex])) then
      begin
        LCount := Length(LTokens);
        SetLength(LTokens, LCount + 1);
        LTokens[LCount] := LContext;
      end;
    end;
    FMasks[LCell] := MakeWfcSequenceTokenConstraint(LCell, LTokens);
  end;
  for LIndex := 0 to AModel.PublicTokenCount - 1 do
  begin
    LContext := AModel.PublicTokenAt(LIndex);
    LHarmony := LHarmonies[LIndex];
    LRhythm := LRhythms[LIndex];
    LWeight := 1;
    LLastProvider := 1;
    if FDrivenRole >= 0 then LLastProvider := 2;
    for LProvider := 0 to LLastProvider do
    begin
      LTargetProvider := LProvider;
      if LProvider = 2 then LTargetProvider := FDrivenRole + 2;
      case LProvider of
        0: LTargetToken := LHarmony;
        1: LTargetToken := LRhythm;
      else LTargetToken := LDrivenTokens[LIndex];
      end;
      if LTargetProvider < Length(APreferences) then
        for LPreference in APreferences[LTargetProvider] do
          if LPreference.Token = LTargetToken then
          begin
            if (LPreference.Multiplier < 1) or
              (LWeight > MaximumLayerPreferenceMultiplier div LPreference.Multiplier) then
              raise EAudio.Create('Combined context preferences exceed their exact weight bound');
            LWeight := LWeight * LPreference.Multiplier;
          end;
    end;
    if LWeight > 1 then
    begin
      LCount := Length(FPreferences);
      SetLength(FPreferences, LCount + 1);
      FPreferences[LCount].Token := LContext;
      FPreferences[LCount].Multiplier := LWeight;
    end;
  end;
  SetLength(LLayers, 1);
  LLayers[0].Model := AModel;
  LLayers[0].Constraints := FMasks;
  LLayers[0].Preferences := FPreferences;
  LOptions := DefaultLayerGenerationOptions;
  LOptions.CellCount := AOptions.CellCount;
  LOptions.Seed := AOptions.Seed xor Cardinal($434F4E54);
  LOptions.Extent := wsePrefix;
  if AOptions.RequireObservedEnd then LOptions.Extent := wseWhole;
  LOptions.MaxBacktracks := AOptions.MaxBacktracks;
  LOptions.MaxPassBacktracks := AOptions.MaxPassBacktracks;
  FSession := TLearnedLayerSession.Create(LLayers, nil, [MusicalContextPassName],
    LOptions, AProgress);
end;

destructor TMusicalContextPlan.Destroy;
begin
  FSession.Free;
  inherited Destroy;
end;

function TMusicalContextPlan.TryGenerate(out AReport: TGraphNegotiationReport;
  const AProgress: TWorkProgressCallback): Boolean;
var
  LFrames: TWfcMusicEnsembleFrames;
  LIndex: Integer;
begin
  Result := FSession.TryGenerate(FAccepted, AReport, AProgress);
  if not Result then Exit;
  SetLength(LFrames, Length(FAccepted[0].Tokens));
  for LIndex := 0 to High(LFrames) do
  begin
    ReportWork(AProgress, 'context_validate_witness', wuItems, LIndex, Length(LFrames));
    LFrames[LIndex] := DecodeMusicalContextToken(FAccepted[0].Tokens[LIndex]).Frame;
  end;
  ValidateWfcMusicEnsembleFrames(LFrames);
  ReportWork(AProgress, 'context_validate_witness', wuItems, Length(LFrames), Length(LFrames));
end;

function TMusicalContextPlan.CopyGraph: TLayerGraphPasses;
begin
  Result := FSession.CopyGraph;
end;

function TMusicalContextPlan.CopyTokens: TWfcModelTokens;
begin
  Result := Copy(FAccepted[0].Tokens);
end;

function TMusicalContextPlan.CopyStates: TWfcSequenceStateIndices;
begin
  Result := Copy(FAccepted[0].StateIndices);
end;

function TMusicalContextPlan.CopyModel: TWfcSequenceModel;
begin
  Result := FSession.CopyModel(MusicalContextPassName);
end;

function TMusicalContextPlan.CopyProvider: TStyleProviderDescription;
var
  LModel: TWfcSequenceModel;
begin
  Result := Default(TStyleProviderDescription);
  Result.Name := MusicalContextPassName;
  Result.Vocabulary := spvMusicalContext;
  Result.PitchIdentity := spiAbsoluteMidi;
  Result.MinimumPitch := 0;
  Result.MaximumPitch := 127;
  Result.TicksPerQuarter := FOptions.TicksPerQuarter;
  Result.StepTicks := FOptions.StepTicks;
  Result.Timing := sptUniform;
  Result.Scope := MakeLayerScope(FOptions.CellCount, wsePrefix);
  if FOptions.RequireObservedEnd then Result.Scope.Extent := wseWhole;
  Result.RoleOrder := Copy(FRoleNames);
  if FDrivenRole >= 0 then Result.RoleId := FRoleNames[FDrivenRole];
  Result.Preferences := CopyPreferences;
  LModel := CopyModel;
  try
    Result.Choices := CopyStyleProviderChoices(LModel, spvMusicalContext);
  finally
    LModel.Free;
  end;
end;

function TMusicalContextPlan.CopyConstraints: TWfcSequenceTokenConstraints;
var I: Integer;
begin
  Result := Copy(FMasks);
  for I := 0 to High(Result) do
    Result[I].AllowedTokens := Copy(FMasks[I].AllowedTokens);
end;

function TMusicalContextPlan.CopyPreferences: TLayerTokenPreferences;
begin
  Result := Copy(FPreferences);
end;

function TMusicalContextPlan.BindMasks(const AMasks: TVoiceMasks): TVoiceMasks;
begin
  Result := BindMusicalContextTokens(FAccepted[0].Tokens, Length(FRoleNames), AMasks);
end;

function BindMusicalContextTokens(const ATokens: TWfcModelTokens;
  const ARoleCount: Integer; const AMasks: TVoiceMasks;
  const AAllRoles: Boolean; const AProgress: TWorkProgressCallback): TVoiceMasks;
var
  LProvider, LMask, LCell, LTargetProvider, LLastProvider, LAt: Integer;
  LHarmony, LRhythm, LTargetToken: String;
  LChoice: TStyleProviderChoice;
  LRows: TVoiceMasks;
  LPositions: array of array of Integer;
  function IntersectRow(const AProvider, APosition: Integer;
    const AAllowed: TWfcModelTokens): Integer;
  var I, J, N: Integer; LKeep: TWfcModelTokens; LFound: Boolean;
  begin
    if (APosition < 0) or (APosition >= Length(ATokens)) then
      raise EAudio.Create('Context input domain lies outside its musical cells');
    Result := LPositions[AProvider][APosition] - 1;
    if Result < 0 then
    begin
      Result := Length(LRows[AProvider]);
      SetLength(LRows[AProvider], Result + 1);
      LRows[AProvider][Result] := MakeWfcSequenceTokenConstraint(APosition, Copy(AAllowed));
      LPositions[AProvider][APosition] := Result + 1;
    end
    else
    begin
      LKeep := nil;
      for I := 0 to High(LRows[AProvider][Result].AllowedTokens) do
      begin
        LFound := False;
        for J := 0 to High(AAllowed) do
          LFound := LFound or (LRows[AProvider][Result].AllowedTokens[I] = AAllowed[J]);
        if not LFound then Continue;
        N := Length(LKeep);
        SetLength(LKeep, N + 1);
        LKeep[N] := LRows[AProvider][Result].AllowedTokens[I];
      end;
      LRows[AProvider][Result].AllowedTokens := LKeep;
    end;
  end;
begin
  if (ARoleCount < 1) or (ARoleCount > 6) or (Length(ATokens) < 1) or
    ((Length(AMasks) <> 0) and (Length(AMasks) <> ARoleCount + 2)) then
    raise EAudio.Create('Context tokens require matching ordered musical domains');
  SetLength(LRows, ARoleCount + 2);
  SetLength(LPositions, ARoleCount + 2);
  for LProvider := 0 to High(LRows) do SetLength(LPositions[LProvider], Length(ATokens));
  for LProvider := 0 to High(AMasks) do
    for LMask := 0 to High(AMasks[LProvider]) do
      IntersectRow(LProvider, AMasks[LProvider][LMask].Position,
        AMasks[LProvider][LMask].AllowedTokens);
  for LCell := 0 to High(ATokens) do
  begin
    if LCell mod 32 = 0 then
      ReportWork(AProgress, 'context_project_tokens', wuItems, LCell, Length(ATokens));
    LChoice := DecodeStyleProviderChoice(spvMusicalContext, ATokens[LCell]);
    if (LChoice.Harmony.StepsPerOctave <> 12) or
      (Length(LChoice.Rhythm.Actions) <> ARoleCount) or
      (Length(LChoice.Context.Frame.Voices) <> ARoleCount) or
      (LChoice.Context.DrivenRole >= ARoleCount) then
      raise EAudio.Create('Context token differs from its musical role domains');
    LHarmony := EncodeWfcMusicPitchClassSet(LChoice.Harmony);
    LRhythm := EncodeWfcMusicRhythmFrame(LChoice.Rhythm);
    LLastProvider := 1;
    if LChoice.Context.DrivenRole >= 0 then LLastProvider := 2;
    if AAllRoles then LLastProvider := ARoleCount + 1;
    for LProvider := 0 to LLastProvider do
    begin
      LTargetProvider := LProvider;
      if not AAllRoles and (LProvider = 2) then
        LTargetProvider := LChoice.Context.DrivenRole + 2;
      case LProvider of
        0: LTargetToken := LHarmony;
        1: LTargetToken := LRhythm;
      else
        if AAllRoles then LTargetToken := ContextVoiceToken(LChoice, LProvider - 2)
        else LTargetToken := DrivenVoiceToken(LChoice);
      end;
      { Indexed positional intersections keep full guides canonical, retain AND
        semantics and avoid rescanning all earlier cells of a large vocabulary. }
      LAt := IntersectRow(LTargetProvider, LCell, [LTargetToken]);
      if Length(LRows[LTargetProvider][LAt].AllowedTokens) = 0 then
        raise EAudio.Create('Context conflicts with an existing musical domain');
    end;
  end;
  ReportWork(AProgress, 'context_project_tokens', wuItems, Length(ATokens), Length(ATokens));
  Result := LRows;
end;
function ComposeMusicalContextGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AContext: TWfcSequenceModel; const AAllRoles: Boolean;
  const AProgress: TWorkProgressCallback): TWfcMusicVoicesGraphConfig;
var
  LCandidate: TWfcMusicVoicesGraphConfig;
  LTokens: TWfcModelTokens;
  LAllowed: TWfcModelTokens;
  LProjection: TVoiceMasks;
  LTarget: TWfcSequenceModel;
  LRule: TWfcSequenceProjectionRules;
  LSourceIndex: Integer;
  LProvider: Integer;
  LToken: Integer;
  LContext: Integer;
  LCount: Integer;
  LAt: Integer;
  LTotal: Int64;
  LDone: Int64;
begin
  ValidateWfcMusicVoicesGraphConfig(AConfig);
  if (AContext = nil) or (AContext.PublicTokenCount < 1) then
    raise EAudio.Create('Musical composition needs a context vocabulary');
  LTotal := 0;
  for LProvider := 0 to Length(AConfig.Voices) + 1 do
    Inc(LTotal, WfcMusicVoicesModelAt(AConfig, LProvider).PublicTokenCount);
  if AContext.PublicTokenCount > MaximumLayerProjectionWork div LTotal then
    raise EAudio.Create('Musical context composition exceeds its projection work bound');
  SetLength(LTokens, AContext.PublicTokenCount);
  for LContext := 0 to High(LTokens) do
    LTokens[LContext] := AContext.PublicTokenAt(LContext);
  LProjection := BindMusicalContextTokens(LTokens, Length(AConfig.Voices), nil, AAllRoles, AProgress);
  LTotal := 0;
  for LProvider := 0 to High(LProjection) do
    if Length(LProjection[LProvider]) > 0 then
    begin
      if Length(LProjection[LProvider]) <> Length(LTokens) then
        raise EAudio.Create('Musical context cannot mix driven-role assignments');
      Inc(LTotal, WfcMusicVoicesModelAt(AConfig, LProvider).PublicTokenCount);
    end;
  LTotal := LTotal * Length(LTokens);
  if LTotal > MaximumLayerProjectionWork then
    raise EAudio.Create('Musical context composition exceeds its projection work bound');
  LDone := 0;
  ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
  LCandidate := CopyWfcMusicVoicesGraphConfig(AConfig);
  LSourceIndex := WfcMusicVoicesModelCount(LCandidate);
  LAt := Length(LCandidate.Auxiliary);
  SetLength(LCandidate.Auxiliary, LAt + 1);
  LCandidate.Auxiliary[LAt].Name := MusicalContextPassName;
  LCandidate.Auxiliary[LAt].Model := AContext;
  for LProvider := 0 to High(LProjection) do
  begin
    if Length(LProjection[LProvider]) = 0 then Continue;
    LTarget := WfcMusicVoicesModelAt(LCandidate, LProvider);
    LRule := nil;
    SetLength(LRule, LTarget.PublicTokenCount);
    for LToken := 0 to LTarget.PublicTokenCount - 1 do
    begin
      LAllowed := nil;
      for LContext := 0 to High(LTokens) do
      begin
        if LDone mod 256 = 0 then
          ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
        if LProjection[LProvider][LContext].AllowedTokens[0] = LTarget.PublicTokenAt(LToken) then
        begin
          LCount := Length(LAllowed);
          SetLength(LAllowed, LCount + 1);
          LAllowed[LCount] := LTokens[LContext];
        end;
        Inc(LDone);
      end;
      LRule[LToken] := MakeWfcSequenceProjectionRule(LTarget.PublicTokenAt(LToken), LAllowed);
    end;
    LAt := Length(LCandidate.Projections);
    SetLength(LCandidate.Projections, LAt + 1);
    LCandidate.Projections[LAt].SourceModelIndex := LSourceIndex;
    LCandidate.Projections[LAt].TargetModelIndex := LProvider;
    LCandidate.Projections[LAt].Rules := LRule;
  end;
  ValidateWfcMusicVoicesGraphConfig(LCandidate);
  ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
  Result := LCandidate;
end;

function IsChordRhythmAnchorToken(const AToken: String): Boolean;
begin
  Result := (Length(AToken) > Length(ChordRhythmAnchorPrefix)) and
    (Copy(AToken, 1, Length(ChordRhythmAnchorPrefix)) = ChordRhythmAnchorPrefix);
end;

function IsChordRhythmAnchorModel(const AModel: TWfcSequenceModel): Boolean;
begin
  Result := (AModel <> nil) and (AModel.PublicTokenCount > 0) and
    IsChordRhythmAnchorToken(AModel.PublicTokenAt(0));
end;

function SplitChordRhythmAnchorToken(const AToken: String;
  out AHarmony, AChordVoice: String): Boolean;
var
  LBody: String;
  LSep: Integer;
begin
  AHarmony := '';
  AChordVoice := '';
  Result := False;
  if not IsChordRhythmAnchorToken(AToken) then Exit;
  LBody := Copy(AToken, Length(ChordRhythmAnchorPrefix) + 1, Length(AToken));
  LSep := Pos('|', LBody);
  if LSep <= 1 then Exit;
  AHarmony := Copy(LBody, 1, LSep - 1);
  AChordVoice := Copy(LBody, LSep + 1, Length(LBody));
  Result := (AHarmony <> '') and (AChordVoice <> '');
end;

function BuildLumpedSequenceModel(const ASource: TWfcSequenceModel;
  const ATokenMap: TWfcModelTokens): TWfcSequenceModel;
var
  LPubTokens: TWfcModelTokens;
  LOrigToNew: array of Integer;
  LStates: TWfcSequenceStates;
  LStateCounts: TWfcModelIntegerArray;
  LStartCounts: TWfcModelIntegerArray;
  LEndCounts: TWfcModelIntegerArray;
  LHist: TWfcSequenceHistory;
  LHistItem: TWfcSequenceHistoryItem;
  I, J, K, LFound, LEmit, LHistLen, LStateCount: Integer;
  LSame: Boolean;
begin
  if (ASource = nil) or (Length(ATokenMap) <> ASource.PublicTokenCount) or
    (ASource.PublicTokenCount < 1) or (ASource.StateCount < 1) then
    raise EAudio.Create('Quotient sequence model requires matching source tokens');
  LPubTokens := nil;
  SetLength(LOrigToNew, ASource.PublicTokenCount);
  for I := 0 to ASource.PublicTokenCount - 1 do
  begin
    LFound := -1;
    for J := 0 to High(LPubTokens) do
      if LPubTokens[J] = ATokenMap[I] then
      begin
        LFound := J;
        Break;
      end;
    if LFound < 0 then
    begin
      LFound := Length(LPubTokens);
      SetLength(LPubTokens, LFound + 1);
      LPubTokens[LFound] := ATokenMap[I];
    end;
    LOrigToNew[I] := LFound;
  end;
  LHistLen := ASource.HistorySize;
  LStates := nil;
  LStateCounts := nil;
  LStartCounts := nil;
  LEndCounts := nil;
  LStateCount := 0;
  for I := 0 to ASource.StateCount - 1 do
  begin
    SetLength(LHist, LHistLen);
    for J := 0 to LHistLen - 1 do
    begin
      LHistItem := ASource.HistoryItemAt(I, J);
      if LHistItem.Kind = wshBos then
        LHist[J] := MakeWfcSequenceBosHistoryItem
      else
        LHist[J] := MakeWfcSequenceTokenHistoryItem(LOrigToNew[LHistItem.TokenIndex]);
    end;
    LEmit := LOrigToNew[ASource.StateEmittedTokenIndexAt(I)];
    LFound := -1;
    for K := 0 to LStateCount - 1 do
    begin
      if LStates[K].EmittedTokenIndex <> LEmit then Continue;
      LSame := True;
      for J := 0 to LHistLen - 1 do
        if (LStates[K].History[J].Kind <> LHist[J].Kind) or
          (LStates[K].History[J].TokenIndex <> LHist[J].TokenIndex) then
        begin
          LSame := False;
          Break;
        end;
      if LSame then
      begin
        LFound := K;
        Break;
      end;
    end;
    if LFound >= 0 then
    begin
      Inc(LStateCounts[LFound], ASource.StateObservationCountAt(I));
      Inc(LStartCounts[LFound], ASource.StartCountAt(I));
      Inc(LEndCounts[LFound], ASource.EndCountAt(I));
    end
    else
    begin
      SetLength(LStates, LStateCount + 1);
      SetLength(LStateCounts, LStateCount + 1);
      SetLength(LStartCounts, LStateCount + 1);
      SetLength(LEndCounts, LStateCount + 1);
      LStates[LStateCount] := MakeWfcSequenceState(LHist, LEmit);
      LStateCounts[LStateCount] := ASource.StateObservationCountAt(I);
      LStartCounts[LStateCount] := ASource.StartCountAt(I);
      LEndCounts[LStateCount] := ASource.EndCountAt(I);
      Inc(LStateCount);
    end;
  end;
  Result := TWfcSequenceModel.Create(ASource.Order, ASource.CopySampleLengths,
    LPubTokens, LStates, LStateCounts, LStartCounts, LEndCounts, ASource.Boundary);
end;

procedure BuildChordRhythmQuotientModels(const AContext: TWfcSequenceModel;
  out AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback);
var
  I, J, K, LGroup, LCount: Integer;
  LChoice: TStyleProviderChoice;
  LRhythmToks, LChordToks, LHarmToks, LAnchorToks: TWfcModelTokens;
  LChordFrame: TWfcMusicEnsembleFrame;
  LPitchKey: String;
  LGroupKeys: TWfcModelTokens;
  LGroupMasks: array of Cardinal;
  LTokenGroup: array of Integer;
  LGroupHarm: TWfcModelTokens;
  LPcs: TWfcMusicPitchClassSet;
begin
  AHarmony := nil;
  AAnchor := nil;
  if (AContext = nil) or (AContext.PublicTokenCount < 1) then
    raise EAudio.Create('Chord-rhythm quotient requires a non-empty musical context model');
  SetLength(LRhythmToks, AContext.PublicTokenCount);
  SetLength(LChordToks, AContext.PublicTokenCount);
  SetLength(LTokenGroup, AContext.PublicTokenCount);
  LGroupKeys := nil;
  LGroupMasks := nil;
  for I := 0 to AContext.PublicTokenCount - 1 do
  begin
    if (I mod 32) = 0 then
      ReportWork(AProgress, 'context_quotient_decode', wuItems, I, AContext.PublicTokenCount);
    LChoice := DecodeStyleProviderChoice(spvMusicalContext, AContext.PublicTokenAt(I));
    if (LChoice.Harmony.StepsPerOctave <> 12) or (Length(LChoice.Context.Frame.Voices) < 3) then
      raise EAudio.Create('Chord-rhythm quotient requires a 12-step three-voice musical context');
    LRhythmToks[I] := EncodeWfcMusicRhythmFrame(LChoice.Rhythm);
    LChordToks[I] := ContextVoiceToken(LChoice, 1);
    SetLength(LChordFrame.Voices, 1);
    LChordFrame.Voices[0] := LChoice.Context.Frame.Voices[1];
    if Length(LChordFrame.Voices[0].Tones) = 0 then
      LPitchKey := 'rest'
    else
      LPitchKey := EncodeWfcMusicPitchClassSet(
        ProjectWfcMusicEnsembleFrameToPitchClassSet(LChordFrame, 12));
    LGroup := -1;
    for J := 0 to High(LGroupKeys) do
      if LGroupKeys[J] = LPitchKey then
      begin
        LGroup := J;
        Break;
      end;
    if LGroup < 0 then
    begin
      LGroup := Length(LGroupKeys);
      SetLength(LGroupKeys, LGroup + 1);
      SetLength(LGroupMasks, LGroup + 1);
      LGroupKeys[LGroup] := LPitchKey;
      LGroupMasks[LGroup] := 0;
    end;
    for K := 0 to High(LChoice.Harmony.PitchClasses) do
      LGroupMasks[LGroup] := LGroupMasks[LGroup] or (Cardinal(1) shl LChoice.Harmony.PitchClasses[K]);
    LTokenGroup[I] := LGroup;
  end;
  SetLength(LGroupHarm, Length(LGroupKeys));
  for J := 0 to High(LGroupKeys) do
  begin
    LPcs.StepsPerOctave := 12;
    LPcs.PitchClasses := nil;
    LCount := 0;
    for K := 0 to 11 do
      if (LGroupMasks[J] and (Cardinal(1) shl K)) <> 0 then
      begin
        SetLength(LPcs.PitchClasses, LCount + 1);
        LPcs.PitchClasses[LCount] := K;
        Inc(LCount);
      end;
    LGroupHarm[J] := EncodeWfcMusicPitchClassSet(LPcs);
  end;
  SetLength(LHarmToks, AContext.PublicTokenCount);
  SetLength(LAnchorToks, AContext.PublicTokenCount);
  for I := 0 to AContext.PublicTokenCount - 1 do
  begin
    LHarmToks[I] := LGroupHarm[LTokenGroup[I]];
    LAnchorToks[I] := ChordRhythmAnchorPrefix + LHarmToks[I] + '|' + LChordToks[I];
  end;
  try
    AHarmony := BuildLumpedSequenceModel(AContext, LHarmToks);
    AAnchor := BuildLumpedSequenceModel(AContext, LAnchorToks);
  except
    FreeAndNil(AHarmony);
    FreeAndNil(AAnchor);
    raise;
  end;
  ReportWork(AProgress, 'context_quotient_decode', wuItems,
    AContext.PublicTokenCount, AContext.PublicTokenCount);
end;

function BindChordRhythmAnchorTokens(const ATokens: TWfcModelTokens;
  const ARoleCount: Integer; const AMasks: TVoiceMasks;
  const AProgress: TWorkProgressCallback): TVoiceMasks;
var
  LProvider, LMask, LCell, LAt: Integer;
  LHarmony, LChordVoice: String;
  LRows: TVoiceMasks;
  LPositions: array of array of Integer;
  function IntersectRow(const AProvider, APosition: Integer;
    const AAllowed: TWfcModelTokens): Integer;
  var I, J, N: Integer; LKeep: TWfcModelTokens; LFound: Boolean;
  begin
    if (APosition < 0) or (APosition >= Length(ATokens)) then
      raise EAudio.Create('Anchor input domain lies outside its musical cells');
    Result := LPositions[AProvider][APosition] - 1;
    if Result < 0 then
    begin
      Result := Length(LRows[AProvider]);
      SetLength(LRows[AProvider], Result + 1);
      LRows[AProvider][Result] := MakeWfcSequenceTokenConstraint(APosition, Copy(AAllowed));
      LPositions[AProvider][APosition] := Result + 1;
    end
    else
    begin
      LKeep := nil;
      for I := 0 to High(LRows[AProvider][Result].AllowedTokens) do
      begin
        LFound := False;
        for J := 0 to High(AAllowed) do
          LFound := LFound or (LRows[AProvider][Result].AllowedTokens[I] = AAllowed[J]);
        if not LFound then Continue;
        N := Length(LKeep);
        SetLength(LKeep, N + 1);
        LKeep[N] := LRows[AProvider][Result].AllowedTokens[I];
      end;
      LRows[AProvider][Result].AllowedTokens := LKeep;
    end;
  end;
begin
  if (ARoleCount < 3) or (ARoleCount > 6) or (Length(ATokens) < 1) or
    ((Length(AMasks) <> 0) and (Length(AMasks) <> ARoleCount + 2)) then
    raise EAudio.Create('Chord-rhythm anchor tokens require three or more ordered musical roles');
  SetLength(LRows, ARoleCount + 2);
  SetLength(LPositions, ARoleCount + 2);
  for LProvider := 0 to High(LRows) do SetLength(LPositions[LProvider], Length(ATokens));
  for LProvider := 0 to High(AMasks) do
    for LMask := 0 to High(AMasks[LProvider]) do
      IntersectRow(LProvider, AMasks[LProvider][LMask].Position,
        AMasks[LProvider][LMask].AllowedTokens);
  for LCell := 0 to High(ATokens) do
  begin
    if (LCell mod 32) = 0 then
      ReportWork(AProgress, 'context_project_tokens', wuItems, LCell, Length(ATokens));
    if not SplitChordRhythmAnchorToken(ATokens[LCell], LHarmony, LChordVoice) then
      raise EAudio.Create('Invalid chord-rhythm anchor token');
    LAt := IntersectRow(0, LCell, [LHarmony]);
    if Length(LRows[0][LAt].AllowedTokens) = 0 then
      raise EAudio.Create('Chord-rhythm anchor conflicts with harmony domain');
    LAt := IntersectRow(3, LCell, [LChordVoice]);
    if Length(LRows[3][LAt].AllowedTokens) = 0 then
      raise EAudio.Create('Chord-rhythm anchor conflicts with chord-voice domain');
  end;
  ReportWork(AProgress, 'context_project_tokens', wuItems, Length(ATokens), Length(ATokens));
  Result := LRows;
end;

function AttachChordRhythmAnchorGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback): TWfcMusicVoicesGraphConfig;
var
  LCandidate: TWfcMusicVoicesGraphConfig;
  LTokens: TWfcModelTokens;
  LAllowed: TWfcModelTokens;
  LProjection: TVoiceMasks;
  LTarget: TWfcSequenceModel;
  LRule: TWfcSequenceProjectionRules;
  LAnchorChordAct: array of TWfcMusicCellAction;
  LRhythmFrm: TWfcMusicRhythmFrame;
  LHarmStr, LChordStr: String;
  LSourceIndex: Integer;
  LProvider, LToken, LContext, LCount, LAt: Integer;
  LTotal, LDone: Int64;
begin
  ValidateWfcMusicVoicesGraphConfig(AConfig);
  if (AAnchor = nil) or not IsChordRhythmAnchorModel(AAnchor) or
    (Length(AConfig.Voices) < 3) then
    raise EAudio.Create('Chord-rhythm graph attachment requires a chord-rhythm anchor model and three roles');
  LCandidate := CopyWfcMusicVoicesGraphConfig(AConfig);
  SetLength(LTokens, AAnchor.PublicTokenCount);
  SetLength(LAnchorChordAct, AAnchor.PublicTokenCount);
  for LContext := 0 to High(LTokens) do
  begin
    LTokens[LContext] := AAnchor.PublicTokenAt(LContext);
    if not SplitChordRhythmAnchorToken(LTokens[LContext], LHarmStr, LChordStr) then
      raise EAudio.Create('Invalid chord-rhythm anchor token');
    LAnchorChordAct[LContext] := DecodeWfcMusicEnsembleFrame(LChordStr).Voices[0].Action;
  end;
  LProjection := BindChordRhythmAnchorTokens(LTokens, Length(LCandidate.Voices), nil, AProgress);
  LTotal := WfcMusicVoicesModelAt(LCandidate, 1).PublicTokenCount;
  for LProvider := 0 to High(LProjection) do
    if Length(LProjection[LProvider]) > 0 then
      Inc(LTotal, WfcMusicVoicesModelAt(LCandidate, LProvider).PublicTokenCount);
  LTotal := LTotal * Length(LTokens);
  if LTotal > MaximumLayerProjectionWork then
    raise EAudio.Create('Chord-rhythm anchor composition exceeds its projection work bound');
  LDone := 0;
  ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
  LSourceIndex := WfcMusicVoicesModelCount(LCandidate);
  LAt := Length(LCandidate.Auxiliary);
  SetLength(LCandidate.Auxiliary, LAt + 1);
  LCandidate.Auxiliary[LAt].Name := MusicalContextPassName;
  LCandidate.Auxiliary[LAt].Model := AAnchor;
  for LProvider := 0 to High(LProjection) do
  begin
    if Length(LProjection[LProvider]) = 0 then Continue;
    LTarget := WfcMusicVoicesModelAt(LCandidate, LProvider);
    LRule := nil;
    SetLength(LRule, LTarget.PublicTokenCount);
    for LToken := 0 to LTarget.PublicTokenCount - 1 do
    begin
      LAllowed := nil;
      for LContext := 0 to High(LTokens) do
      begin
        if (LDone mod 256) = 0 then
          ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
        if LProjection[LProvider][LContext].AllowedTokens[0] = LTarget.PublicTokenAt(LToken) then
        begin
          LCount := Length(LAllowed);
          SetLength(LAllowed, LCount + 1);
          LAllowed[LCount] := LTokens[LContext];
        end;
        Inc(LDone);
      end;
      LRule[LToken] := MakeWfcSequenceProjectionRule(LTarget.PublicTokenAt(LToken), LAllowed);
    end;
    LAt := Length(LCandidate.Projections);
    SetLength(LCandidate.Projections, LAt + 1);
    LCandidate.Projections[LAt].SourceModelIndex := LSourceIndex;
    LCandidate.Projections[LAt].TargetModelIndex := LProvider;
    LCandidate.Projections[LAt].Rules := LRule;
  end;
  // Many-to-1 chord-action projection onto rhythm (1): keeps chord attacks/holds
  // synchronized while leaving bass/lead rhythm actions free for Pass 1 negotiation.
  LTarget := WfcMusicVoicesModelAt(LCandidate, 1);
  LRule := nil;
  SetLength(LRule, LTarget.PublicTokenCount);
  for LToken := 0 to LTarget.PublicTokenCount - 1 do
  begin
    LRhythmFrm := DecodeWfcMusicRhythmFrame(LTarget.PublicTokenAt(LToken));
    LAllowed := nil;
    for LContext := 0 to High(LTokens) do
    begin
      if (LDone mod 256) = 0 then
        ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
      if (Length(LRhythmFrm.Actions) >= 2) and
        (LRhythmFrm.Actions[1] = LAnchorChordAct[LContext]) then
      begin
        LCount := Length(LAllowed);
        SetLength(LAllowed, LCount + 1);
        LAllowed[LCount] := LTokens[LContext];
      end;
      Inc(LDone);
    end;
    LRule[LToken] := MakeWfcSequenceProjectionRule(LTarget.PublicTokenAt(LToken), LAllowed);
  end;
  LAt := Length(LCandidate.Projections);
  SetLength(LCandidate.Projections, LAt + 1);
  LCandidate.Projections[LAt].SourceModelIndex := LSourceIndex;
  LCandidate.Projections[LAt].TargetModelIndex := 1;
  LCandidate.Projections[LAt].Rules := LRule;
  ValidateWfcMusicVoicesGraphConfig(LCandidate);
  ReportWork(AProgress, 'context_compose_projection', wuItems, LDone, LTotal);
  Result := LCandidate;
end;

function ComposeChordRhythmGraphWithModels(const AConfig: TWfcMusicVoicesGraphConfig;
  const AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback): TWfcMusicVoicesGraphConfig;
var
  LCandidate: TWfcMusicVoicesGraphConfig;
begin
  ValidateWfcMusicVoicesGraphConfig(AConfig);
  if (AHarmony = nil) or (AAnchor = nil) or (Length(AConfig.Voices) < 3) then
    raise EAudio.Create('Chord-rhythm composition requires harmony, anchor and three pitched roles');
  LCandidate := CopyWfcMusicVoicesGraphConfig(AConfig);
  LCandidate.HarmonyModel := AHarmony;
  LCandidate.HarmonyMode := wmehmAllowed;
  Result := AttachChordRhythmAnchorGraph(LCandidate, AAnchor, AProgress);
end;

procedure BuildChordRhythmQuotientModelsFromSamples(
  const ASamples: TWeightedSequenceSamples; const AOrder, AMaximumObservations: Integer;
  out AHarmony, AAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback);
var
  LUniq: TStringList;
  LRun, K, I, J, LGroup, LCount, LTokIdx: Integer;
  LChoice: TStyleProviderChoice;
  LChordToks, LHarmToks, LAnchorToks: TWfcModelTokens;
  LChordFrame: TWfcMusicEnsembleFrame;
  LPitchKey: String;
  LGroupKeys, LGroupHarm: TWfcModelTokens;
  LGroupMasks: array of Cardinal;
  LTokenGroup: array of Integer;
  LPcs: TWfcMusicPitchClassSet;
  LHarmSamples, LAnchorSamples: TWeightedSequenceSamples;
  LActiveRuns: Integer;
begin
  AHarmony := nil;
  AAnchor := nil;
  LUniq := TStringList.Create;
  try
    LUniq.Sorted := True;
    LUniq.Duplicates := dupIgnore;
    LUniq.CaseSensitive := True;
    LActiveRuns := 0;
    for LRun := 0 to High(ASamples) do
    begin
      if (ASamples[LRun].Weight <= 0) or (Length(ASamples[LRun].Tokens) = 0) then Continue;
      Inc(LActiveRuns);
      for K := 0 to High(ASamples[LRun].Tokens) do
        LUniq.Add(ASamples[LRun].Tokens[K]);
    end;
    if (LActiveRuns < 1) or (LUniq.Count < 1) then
      raise EAudio.Create('Chord-rhythm quotient requires non-empty weighted context samples');
    SetLength(LChordToks, LUniq.Count);
    SetLength(LTokenGroup, LUniq.Count);
    LGroupKeys := nil;
    LGroupMasks := nil;
    for I := 0 to LUniq.Count - 1 do
    begin
      if (I mod 32) = 0 then
        ReportWork(AProgress, 'context_quotient_decode', wuItems, I, LUniq.Count);
      LChoice := DecodeStyleProviderChoice(spvMusicalContext, LUniq[I]);
      if (LChoice.Harmony.StepsPerOctave <> 12) or (Length(LChoice.Context.Frame.Voices) < 3) then
        raise EAudio.Create('Chord-rhythm quotient requires a 12-step three-voice musical context');
      LChordToks[I] := ContextVoiceToken(LChoice, 1);
      SetLength(LChordFrame.Voices, 1);
      LChordFrame.Voices[0] := LChoice.Context.Frame.Voices[1];
      if Length(LChordFrame.Voices[0].Tones) = 0 then
        LPitchKey := 'rest'
      else
        LPitchKey := EncodeWfcMusicPitchClassSet(
          ProjectWfcMusicEnsembleFrameToPitchClassSet(LChordFrame, 12));
      LGroup := -1;
      for J := 0 to High(LGroupKeys) do
        if LGroupKeys[J] = LPitchKey then
        begin
          LGroup := J;
          Break;
        end;
      if LGroup < 0 then
      begin
        LGroup := Length(LGroupKeys);
        SetLength(LGroupKeys, LGroup + 1);
        SetLength(LGroupMasks, LGroup + 1);
        LGroupKeys[LGroup] := LPitchKey;
        LGroupMasks[LGroup] := 0;
      end;
      for K := 0 to High(LChoice.Harmony.PitchClasses) do
        LGroupMasks[LGroup] := LGroupMasks[LGroup] or (Cardinal(1) shl LChoice.Harmony.PitchClasses[K]);
      LTokenGroup[I] := LGroup;
    end;
    SetLength(LGroupHarm, Length(LGroupKeys));
    for J := 0 to High(LGroupKeys) do
    begin
      LPcs.StepsPerOctave := 12;
      LPcs.PitchClasses := nil;
      LCount := 0;
      for K := 0 to 11 do
        if (LGroupMasks[J] and (Cardinal(1) shl K)) <> 0 then
        begin
          SetLength(LPcs.PitchClasses, LCount + 1);
          LPcs.PitchClasses[LCount] := K;
          Inc(LCount);
        end;
      LGroupHarm[J] := EncodeWfcMusicPitchClassSet(LPcs);
    end;
    SetLength(LHarmToks, LUniq.Count);
    SetLength(LAnchorToks, LUniq.Count);
    for I := 0 to LUniq.Count - 1 do
    begin
      LHarmToks[I] := LGroupHarm[LTokenGroup[I]];
      LAnchorToks[I] := ChordRhythmAnchorPrefix + LHarmToks[I] + '|' + LChordToks[I];
    end;
    SetLength(LHarmSamples, Length(ASamples));
    SetLength(LAnchorSamples, Length(ASamples));
    for LRun := 0 to High(ASamples) do
    begin
      LHarmSamples[LRun].Weight := ASamples[LRun].Weight;
      LAnchorSamples[LRun].Weight := ASamples[LRun].Weight;
      if (ASamples[LRun].Weight <= 0) or (Length(ASamples[LRun].Tokens) = 0) then Continue;
      SetLength(LHarmSamples[LRun].Tokens, Length(ASamples[LRun].Tokens));
      SetLength(LAnchorSamples[LRun].Tokens, Length(ASamples[LRun].Tokens));
      for K := 0 to High(ASamples[LRun].Tokens) do
      begin
        LTokIdx := LUniq.IndexOf(ASamples[LRun].Tokens[K]);
        if LTokIdx < 0 then
          raise EAudio.Create('Context quotient sample token lookup failed');
        LHarmSamples[LRun].Tokens[K] := LHarmToks[LTokIdx];
        LAnchorSamples[LRun].Tokens[K] := LAnchorToks[LTokIdx];
      end;
    end;
    try
      AHarmony := LearnWeightedSequenceModel(LHarmSamples, AOrder, AMaximumObservations, AProgress);
      AAnchor := LearnWeightedSequenceModel(LAnchorSamples, AOrder, AMaximumObservations, AProgress);
    except
      FreeAndNil(AHarmony);
      FreeAndNil(AAnchor);
      raise;
    end;
    ReportWork(AProgress, 'context_quotient_decode', wuItems, LUniq.Count, LUniq.Count);
  finally
    LUniq.Free;
  end;
end;

function ComposeChordRhythmGraph(const AConfig: TWfcMusicVoicesGraphConfig;
  const AContext: TWfcSequenceModel;
  out AOwnedHarmony, AOwnedAnchor: TWfcSequenceModel;
  const AProgress: TWorkProgressCallback): TWfcMusicVoicesGraphConfig;
var
  LCandidate: TWfcMusicVoicesGraphConfig;
begin
  AOwnedHarmony := nil;
  AOwnedAnchor := nil;
  ValidateWfcMusicVoicesGraphConfig(AConfig);
  if Length(AConfig.Voices) < 3 then
    raise EAudio.Create('Chord-rhythm composition requires at least three pitched roles');
  BuildChordRhythmQuotientModels(AContext, AOwnedHarmony, AOwnedAnchor, AProgress);
  try
    LCandidate := CopyWfcMusicVoicesGraphConfig(AConfig);
    LCandidate.HarmonyModel := AOwnedHarmony;
    LCandidate.HarmonyMode := wmehmAllowed;
    Result := AttachChordRhythmAnchorGraph(LCandidate, AOwnedAnchor, AProgress);
  except
    FreeAndNil(AOwnedHarmony);
    FreeAndNil(AOwnedAnchor);
    raise;
  end;
end;

end.
