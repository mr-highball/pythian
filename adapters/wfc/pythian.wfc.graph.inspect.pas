(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.graph.inspect;

{$mode delphi}
{$H+}

interface

uses
  Types,
  wfc_model,
  wfc_sequence,
  pythian.music.directions,
  pythian.wfc.layers,
  pythian.wfc.instrumental.policy;

type
  TWfcGraphPassInfo = record
    Index: Integer;
    Name: String;
    ProviderKey: String;
    Dimension: String;
    LayerLevel: Integer;
    Role: String;
    VocabularySize: Integer;
    StateCount: Integer;
    DomainSource: String;         // 'inferred_neighbor_seam' | 'recorded_collapse' | 'unavailable'
    HasSeamContradiction: Boolean;
    Dependencies: TWfcStringArray;
    Origin: String;
  end;
  TWfcGraphPassInfos = array of TWfcGraphPassInfo;

  TWfcTokenOption = record
    Token: String;
    HumanLabel: String;
    ObservationWeight: Integer;
    IsChosen: Boolean;
    IsAllowedAfter: Boolean;
    PreferenceMultiplier: Integer;
    IsRest: Boolean;
  end;
  TWfcTokenOptions = array of TWfcTokenOption;

  TWfcActiveConstraintInfo = record
    RuleLabel: String;
    Strength: TWfcConstraintStrength;
    Origin: String;
    Summary: String;
    MatchedTokens: Integer;
  end;
  TWfcActiveConstraintInfos = array of TWfcActiveConstraintInfo;

  TWfcCellInspection = record
    CellIndex: Integer;
    BarIndex: Integer;
    StepInBar: Integer;
    ProviderIndex: Integer;
    ProviderKey: String;
    PassName: String;
    Dimension: String;
    Origin: String;
    ChosenToken: String;
    ChosenHuman: String;
    ChosenStateIndex: Integer;
    PrevStateIndex: Integer;
    NextStateIndex: Integer;
    VocabularySize: Integer;
    StateCount: Integer;
    DomainSource: String;         // 'inferred_neighbor_seam' | 'recorded_collapse' | 'unavailable'
    HasSeamContradiction: Boolean;
    Dependencies: TWfcStringArray;
    DomainBefore: TWfcTokenOptions;
    DomainAfter: TWfcTokenOptions;
    ValidAlternatives: TWfcTokenOptions;
    ActiveConstraints: TWfcActiveConstraintInfos;
  end;
  TWfcCellInspections = array of TWfcCellInspection;

  TWfcSoftException = record
    CellIndex: Integer;
    BarIndex: Integer;
    ProviderKey: String;
    PassName: String;
    RuleLabel: String;
    Origin: String;
    Reason: String;
    RemainingAlternatives: Integer;
  end;
  TWfcSoftExceptions = array of TWfcSoftException;

  TWfcHardContradiction = record
    CellIndex: Integer;
    BarIndex: Integer;
    ProviderKey: String;
    PassName: String;
    ConflictingRules: TWfcStringArray;
    ConflictingOrigins: TWfcStringArray;
    DomainBeforeCount: Integer;
    Reason: String;
    SuggestedRelaxation: String;
  end;
  TWfcHardContradictions = array of TWfcHardContradiction;

  TWfcCellSpan = record
    StartCell: Integer;
    EndCell: Integer;
    PartMask: Byte;        // bits 0..5 for Bass, Harmony, Lead, Kick, Snare, Hat
    EditHarmony: Boolean;
    EditRhythm: Boolean;
  end;
  TWfcCellSpans = array of TWfcCellSpan;

  TWfcEditEvaluation = record
    Valid: Boolean;
    ScopeError: String;
    HasHardContradiction: Boolean;
    HasSoftExceptions: Boolean;
    SoftExceptions: TWfcSoftExceptions;
    HardContradictions: TWfcHardContradictions;
    ResolvedStartCell: Integer;
    ResolvedEndCell: Integer;
    ResolvedSpans: TWfcCellSpans;
    ArmedParts: array[0..5] of Boolean;
    EditHarmony: Boolean;
    EditRhythm: Boolean;
    AffectedProviders: TWfcStringArray;
    PreviewCells: TWfcCellInspections;
  end;

  TWfcCellStateMatrix = array of TIntegerDynArray;
  TWfcCellTokenMatrix = array of TWfcModelTokens;

function CanonicalWfcPolicyProviderKey(const ALabel: String): String;
function HumanizeWfcProviderToken(const AProviderKey, AToken: String): String;
function IsWfcTokenRest(const AProviderKey, AToken: String): Boolean;
function MatchWfcDirectiveToken(const AProviderKey, AToken: String;
  const ADir: TWfcEditDirective): Boolean;
function ResolveWfcProviderIndices(const ARoleOrProvider: String;
  const AModelLabels: array of String): TIntegerDynArray;
function DescribeWfcGraphPasses(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const AHasContext, AIsChordRhythm: Boolean;
  const AOrigin: String): TWfcGraphPassInfos;

function InspectWfcGraphCell(const AModel: TWfcSequenceModel;
  const AProviderIndex: Integer;
  const AProviderKey, APassName, ADimension, AOrigin: String;
  const ADependencies: array of String;
  const ACellIndex, AStepsPerBar, ATotalCells: Integer;
  const AChosenToken: String;
  const AChosenState, APrevState, ANextState: Integer;
  const ADirectives: array of TWfcEditDirective;
  const AInteriorCoSolved: Boolean = False): TWfcCellInspection;

function EvaluateWfcEditScript(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ACellTokens: TWfcCellTokenMatrix;
  const ACellStates: TWfcCellStateMatrix;
  const AStepsPerBar, ATotalCells: Integer;
  const AScript: TWfcEditScript;
  const AExistingPolicies: TInstrumentalProviderPolicies = nil): TWfcEditEvaluation;

function TryResolveDirectiveCellSpan(const ADir: TWfcEditDirective;
  const AStepsPerBar, ATotalCells: Integer; out AStartCell, AEndCell: Integer;
  out AError: String): Boolean;

procedure CompileWfcEditScriptToPolicies(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ATicksPerQuarter, AStepTicks, AStepsPerBar, ATotalCells: Integer;
  const AScript: TWfcEditScript;
  const ABasePolicies: TInstrumentalProviderPolicies;
  var AOutPolicies: TInstrumentalProviderPolicies;
  out AStartCell, AEndCell: Integer;
  out AArmedParts: array of Boolean;
  out AEditHarmony, AEditRhythm: Boolean);

implementation

uses
  SysUtils,
  Math,
  wfc_music,
  wfc_music_sequence,
  wfc_music_ensemble,
  pythian.audio;

const
  CNoteNames: array[0..11] of String = (
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  );

function MidiPitchLabel(const APitch: Integer): String;
var
  LPc, LOct: Integer;
begin
  if (APitch < 0) or (APitch > 127) then Exit(IntToStr(APitch));
  LPc := APitch mod 12;
  LOct := (APitch div 12) - 1;
  Result := CNoteNames[LPc] + IntToStr(LOct);
end;

function IsVoiceProvider(const AKey: String): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  Result := (Copy(S, 1, 6) = 'voice:') or (S = 'bass') or (S = 'lead');
end;

function IsPercProvider(const AKey: String): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AKey));
  Result := (Copy(S, 1, 11) = 'percussion:') or (S = 'kick') or (S = 'snare') or (S = 'hat');
end;

function CanonicalWfcPolicyProviderKey(const ALabel: String): String;
var
  S: String;
begin
  S := Trim(ALabel);
  if LowerCase(Copy(S, 1, 6)) = 'voice:' then
    Result := Copy(S, 7, MaxInt)
  else if LowerCase(Copy(S, 1, 11)) = 'percussion:' then
    Result := Copy(S, 12, MaxInt)
  else
    Result := S;
end;

function HumanizeWfcProviderToken(const AProviderKey, AToken: String): String;
var
  LFrame: TWfcMusicEnsembleFrame;
  I: Integer;
  S: String;
begin
  S := Trim(AToken);
  if S = '' then Exit('(empty)');
  if IsVoiceProvider(AProviderKey) then
  begin
    try
      LFrame := DecodeWfcMusicEnsembleFrame(UTF8String(S));
      if Length(LFrame.Voices) = 1 then
      begin
        case LFrame.Voices[0].Action of
          wmcaRest: Exit('Rest');
          wmcaHold: Exit('Hold');
          wmcaAttack:
          begin
            if Length(LFrame.Voices[0].Tones) = 0 then Exit('Attack');
            Result := '';
            for I := 0 to High(LFrame.Voices[0].Tones) do
            begin
              if I > 0 then Result := Result + '+';
              Result := Result + MidiPitchLabel(LFrame.Voices[0].Tones[I].Pitch);
            end;
            Exit;
          end;
        end;
      end;
    except
      { Fall back to literal token if non-standard voice encoding }
    end;
  end
  else if IsPercProvider(AProviderKey) then
  begin
    if (S = '0') or (LowerCase(S) = 'r') or (LowerCase(S) = 'rest') or (S = '.') then
      Exit('Rest');
    if (S = '1') or (LowerCase(S) = 'x') or (LowerCase(S) = 'hit') then
      Exit('Hit');
  end;
  Result := S;
end;

function IsWfcTokenRest(const AProviderKey, AToken: String): Boolean;
var
  LFrame: TWfcMusicEnsembleFrame;
  S: String;
begin
  S := LowerCase(Trim(AToken));
  if (S = '') or (S = 'r') or (S = 'rest') or (S = '.') or (S = '-') then
    Exit(True);
  if IsVoiceProvider(AProviderKey) then
  begin
    try
      LFrame := DecodeWfcMusicEnsembleFrame(UTF8String(AToken));
      if Length(LFrame.Voices) = 1 then
        Exit(LFrame.Voices[0].Action = wmcaRest);
    except
      Exit(False);
    end;
  end
  else if IsPercProvider(AProviderKey) then
    Exit((S = '0') or (S = 'r') or (S = 'rest') or (S = '.'));
  if S = '0' then Exit(True);
  Result := False;
end;

function IsWfcTokenHold(const AProviderKey, AToken: String): Boolean;
var
  LFrame: TWfcMusicEnsembleFrame;
begin
  Result := False;
  if not IsVoiceProvider(AProviderKey) then Exit;
  try
    LFrame := DecodeWfcMusicEnsembleFrame(UTF8String(AToken));
    if Length(LFrame.Voices) = 1 then
      Result := LFrame.Voices[0].Action = wmcaHold;
  except
    Result := False;
  end;
end;

function MatchWfcDirectiveToken(const AProviderKey, AToken: String;
  const ADir: TWfcEditDirective): Boolean;
var
  LFrame: TWfcMusicEnsembleFrame;
  I: Integer;
  LHuman, LTokLow, LHumLow, LWant: String;
begin
  Result := False;
  case ADir.Kind of
    wdkTokens, wdkArcPin, wdkCadencePin:
    begin
      LHuman := HumanizeWfcProviderToken(AProviderKey, AToken);
      LTokLow := LowerCase(Trim(AToken));
      LHumLow := LowerCase(Trim(LHuman));
      for I := 0 to High(ADir.Tokens) do
      begin
        LWant := LowerCase(Trim(ADir.Tokens[I]));
        if (AToken = ADir.Tokens[I]) or (LTokLow = LWant) or (LHumLow = LWant) then
          Exit(True);
      end;
    end;
    wdkPitchRange:
    begin
      if not IsVoiceProvider(AProviderKey) then Exit(False);
      try
        LFrame := DecodeWfcMusicEnsembleFrame(UTF8String(AToken));
        if (Length(LFrame.Voices) <> 1) or (LFrame.Voices[0].Action <> wmcaAttack) or
           (Length(LFrame.Voices[0].Tones) = 0) then
          Exit(False);
        for I := 0 to High(LFrame.Voices[0].Tones) do
          if (LFrame.Voices[0].Tones[I].Pitch < ADir.MinPitch) or
             (LFrame.Voices[0].Tones[I].Pitch > ADir.MaxPitch) then
            Exit(False);
        Exit(True);
      except
        Exit(False);
      end;
    end;
    wdkDensity:
    begin
      case ADir.Density of
        wddRest:   Exit(IsWfcTokenRest(AProviderKey, AToken));
        wddActive: Exit(not IsWfcTokenRest(AProviderKey, AToken));
        wddSparse: Exit(IsWfcTokenRest(AProviderKey, AToken) or IsWfcTokenHold(AProviderKey, AToken));
        wddAny:    Exit(True);
      end;
    end;
    wdkRelationAnswer:
      { Phrase <-> Arrangement relationship bridge directive; evaluated via
        NegotiatePhraseArrangementReplies rather than Graph-1 cell activity. }
      Exit(True);
    wdkRestBeforeAnswer:
      Exit(IsWfcTokenRest(AProviderKey, AToken));
  end;
end;

function ResolveWfcProviderIndices(const ARoleOrProvider: String;
  const AModelLabels: array of String): TIntegerDynArray;
var
  S, LLbl: String;
  I, N: Integer;
  procedure AddIdx(const AIdx: Integer);
  var
    K: Integer;
  begin
    if (AIdx < 0) or (AIdx > High(AModelLabels)) then Exit;
    for K := 0 to High(Result) do
      if Result[K] = AIdx then Exit;
    N := Length(Result);
    SetLength(Result, N + 1);
    Result[N] := AIdx;
  end;
begin
  Result := nil;
  S := LowerCase(Trim(ARoleOrProvider));
  if S = '' then Exit;

  { Friendly role aliases map cleanly to the canonical 9-provider Studio graph:
    0=harmony (chords), 1=rhythm, 2=voice:bass, 3=voice:harmony, 4=voice:lead,
    5=musical-context, 6=percussion:kick, 7=percussion:snare, 8=percussion:hat }
  if S = 'all' then
  begin
    for I := 0 to High(AModelLabels) do
    begin
      LLbl := LowerCase(AModelLabels[I]);
      if (Copy(LLbl, 1, 6) = 'voice:') or (Copy(LLbl, 1, 11) = 'percussion:') then
        AddIdx(I);
    end;
    Exit;
  end;
  if (S = 'chords') or (S = 'chord') or (S = 'harmony_chord') or (S = 'harmony_graph') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'harmony' then AddIdx(I);
    Exit;
  end;
  if (S = 'bass') or (S = 'voice:bass') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'voice:bass' then AddIdx(I);
    Exit;
  end;
  if (S = 'harmony') or (S = 'voice:harmony') or (S = 'voice:harmony-voice') or (S = 'harmony-voice') then
  begin
    for I := 0 to High(AModelLabels) do
      if (LowerCase(AModelLabels[I]) = 'voice:harmony') or
         (LowerCase(AModelLabels[I]) = 'voice:harmony-voice') then AddIdx(I);
    if Length(Result) = 0 then
      for I := 0 to High(AModelLabels) do
        if LowerCase(AModelLabels[I]) = 'harmony' then AddIdx(I);
    Exit;
  end;
  if (S = 'lead') or (S = 'voice:lead') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'voice:lead' then AddIdx(I);
    Exit;
  end;
  if (S = 'kick') or (S = 'percussion:kick') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'percussion:kick' then AddIdx(I);
    Exit;
  end;
  if (S = 'snare') or (S = 'percussion:snare') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'percussion:snare' then AddIdx(I);
    Exit;
  end;
  if (S = 'hat') or (S = 'percussion:hat') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'percussion:hat' then AddIdx(I);
    Exit;
  end;
  if (S = 'context') or (S = 'musical-context') then
  begin
    for I := 0 to High(AModelLabels) do
      if LowerCase(AModelLabels[I]) = 'musical-context' then AddIdx(I);
    Exit;
  end;
  for I := 0 to High(AModelLabels) do
    if LowerCase(AModelLabels[I]) = S then AddIdx(I);
end;

function PassMetaForLabel(const ALabel: String; const AHasContext, AIsChordRhythm: Boolean;
  out APassName, ADimension, ARole: String; out ADeps: TWfcStringArray): Boolean;
var
  S: String;
  procedure AddDep(const D: String);
  var N: Integer;
  begin
    N := Length(ADeps);
    SetLength(ADeps, N + 1);
    ADeps[N] := D;
  end;
begin
  Result := True;
  ADeps := nil;
  S := LowerCase(Trim(ALabel));
  if S = 'harmony' then
  begin
    APassName := 'Harmony Progression';
    ADimension := 'harmony';
    ARole := 'chords';
    if AIsChordRhythm then AddDep('musical-context');
  end
  else if S = 'rhythm' then
  begin
    APassName := 'Rhythm Grid';
    ADimension := 'rhythm';
    ARole := 'rhythm';
  end
  else if S = 'musical-context' then
  begin
    APassName := 'Joint Musical Context';
    ADimension := 'harmony';
    ARole := 'musical-context';
    AddDep('harmony');
    AddDep('rhythm');
  end
  else if S = 'voice:bass' then
  begin
    APassName := 'Bass Voice';
    ADimension := 'rhythm';
    ARole := 'bass';
    AddDep('harmony');
    AddDep('rhythm');
    if AHasContext then AddDep('musical-context');
  end
  else if (S = 'voice:harmony') or (S = 'voice:harmony-voice') then
  begin
    APassName := 'Harmony Voice';
    ADimension := 'harmony';
    ARole := 'harmony';
    AddDep('harmony');
    AddDep('rhythm');
    AddDep('voice:bass');
    if AHasContext then AddDep('musical-context');
  end
  else if S = 'voice:lead' then
  begin
    APassName := 'Lead Voice';
    ADimension := 'melody';
    ARole := 'lead';
    AddDep('harmony');
    AddDep('rhythm');
    AddDep('voice:bass');
    AddDep('voice:harmony');
    if AHasContext then AddDep('musical-context');
  end
  else if S = 'percussion:kick' then
  begin
    APassName := 'Kick Drum';
    ADimension := 'rhythm';
    ARole := 'kick';
    AddDep('rhythm');
    AddDep('voice:bass');
  end
  else if S = 'percussion:snare' then
  begin
    APassName := 'Snare Drum';
    ADimension := 'rhythm';
    ARole := 'snare';
    AddDep('rhythm');
    AddDep('percussion:kick');
  end
  else if S = 'percussion:hat' then
  begin
    APassName := 'Hi-Hat / Ride';
    ADimension := 'rhythm';
    ARole := 'hat';
    AddDep('rhythm');
    AddDep('percussion:kick');
    AddDep('percussion:snare');
  end
  else
  begin
    APassName := ALabel;
    ADimension := 'harmony';
    ARole := ALabel;
  end;
end;

function DescribeWfcGraphPasses(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const AHasContext, AIsChordRhythm: Boolean;
  const AOrigin: String): TWfcGraphPassInfos;
var
  I, LCount: Integer;
  LName, LDim, LRole: String;
  LDeps: TWfcStringArray;
begin
  Result := nil;
  LCount := Min(Length(AModels), Length(AModelLabels));
  SetLength(Result, LCount);
  for I := 0 to LCount - 1 do
  begin
    Result[I] := Default(TWfcGraphPassInfo);
    Result[I].Index := I;
    Result[I].ProviderKey := AModelLabels[I];
    PassMetaForLabel(AModelLabels[I], AHasContext, AIsChordRhythm, LName, LDim, LRole, LDeps);
    Result[I].Name := LName;
    Result[I].Dimension := LDim;
    Result[I].Role := LRole;
    Result[I].LayerLevel := 1;
    Result[I].Dependencies := LDeps;
    Result[I].Origin := AOrigin;
    if AModels[I] <> nil then
    begin
      Result[I].VocabularySize := AModels[I].PublicTokenCount;
      Result[I].StateCount := AModels[I].StateCount;
    end;
  end;
end;

function TryResolveDirectiveCellSpan(const ADir: TWfcEditDirective;
  const AStepsPerBar, ATotalCells: Integer; out AStartCell, AEndCell: Integer;
  out AError: String): Boolean;
var
  LStepBar, LLastBar: Integer;
begin
  AStartCell := -1;
  AEndCell := -1;
  AError := '';
  if ATotalCells <= 0 then
  begin
    AError := 'Target job contains no WFC cells';
    Exit(False);
  end;
  LStepBar := Max(1, AStepsPerBar);
  if (ADir.StartBar < -1) or (ADir.EndBar < -1) then
  begin
    AError := Format('Bar range %d..%d cannot be negative', [ADir.StartBar, ADir.EndBar]);
    Exit(False);
  end;
  if (ADir.StartCell < -1) or (ADir.EndCell < -1) then
  begin
    AError := Format('Cell range %d..%d cannot be negative', [ADir.StartCell, ADir.EndCell]);
    Exit(False);
  end;
  if (ADir.StartCell = -1) <> (ADir.EndCell = -1) then
  begin
    AError := Format('Cell range %d..%d requires both start_cell and end_cell',
      [ADir.StartCell, ADir.EndCell]);
    Exit(False);
  end;
  if (ADir.StartBar = -1) <> (ADir.EndBar = -1) then
  begin
    AError := Format('Bar range %d..%d requires both start_bar and end_bar',
      [ADir.StartBar, ADir.EndBar]);
    Exit(False);
  end;
  if (ADir.StartBar >= 0) and (ADir.StartCell >= 0) then
  begin
    AError := 'Directive cannot specify both bar range and cell range';
    Exit(False);
  end;
  if (Trim(ADir.SectionId) <> '') and (ADir.StartBar = -1) and (ADir.StartCell = -1) then
  begin
    AError := 'Unresolved section "' + Trim(ADir.SectionId) + '"';
    Exit(False);
  end;
  if (ADir.StartCell >= 0) then
  begin
    if (ADir.EndCell < ADir.StartCell) or
       (ADir.StartCell >= ATotalCells) or (ADir.EndCell >= ATotalCells) then
    begin
      AError := Format('Cell range %d..%d is outside song bounds 0..%d',
        [ADir.StartCell, ADir.EndCell, ATotalCells - 1]);
      Exit(False);
    end;
    AStartCell := ADir.StartCell;
    AEndCell := ADir.EndCell;
    Exit(True);
  end;
  if (ADir.StartBar >= 0) then
  begin
    LLastBar := (ATotalCells - 1) div LStepBar;
    if (ADir.EndBar < ADir.StartBar) or
       (ADir.StartBar > LLastBar) or (ADir.EndBar > LLastBar) then
    begin
      AError := Format('Bar range %d..%d is outside song bounds 0..%d',
        [ADir.StartBar, ADir.EndBar, LLastBar]);
      Exit(False);
    end;
    AStartCell := ADir.StartBar * LStepBar;
    AEndCell := Min(ATotalCells - 1, (ADir.EndBar + 1) * LStepBar - 1);
    Exit(True);
  end;
  if (ADir.PhraseIndex >= 0) and (ADir.StartBar < 0) and (ADir.StartCell < 0) then
  begin
    LLastBar := (ATotalCells - 1) div LStepBar;
    if ADir.PhraseIndex * 2 > LLastBar then
    begin
      AError := Format('Phrase %d (bar %d) is outside song bounds 0..%d',
        [ADir.PhraseIndex, ADir.PhraseIndex * 2, LLastBar]);
      Exit(False);
    end;
    AStartCell := ADir.PhraseIndex * 2 * LStepBar;
    AEndCell := Min(ATotalCells - 1, (ADir.PhraseIndex * 2 + 2) * LStepBar - 1);
    Exit(True);
  end;
  { Full-song scope ONLY when no bar, cell, phrase, or section scope was specified (-1 sentinel) }
  AStartCell := 0;
  AEndCell := ATotalCells - 1;
  Result := True;
end;

procedure ResolveDirectiveCellSpan(const ADir: TWfcEditDirective;
  const AStepsPerBar, ATotalCells: Integer; out AStartCell, AEndCell: Integer);
var
  LErr: String;
begin
  if not TryResolveDirectiveCellSpan(ADir, AStepsPerBar, ATotalCells, AStartCell, AEndCell, LErr) then
    raise EAudio.Create(LErr);
end;

procedure BuildElementaryCellSpans(const ARawSpans: TWfcCellSpans; out ASpans: TWfcCellSpans);
var
  LCuts, LUnique: array of Integer;
  I, J, K, N, LTmp, LElemS, LElemE: Integer;
  LCovered, LHarm, LRhy: Boolean;
  LMask: Byte;
begin
  ASpans := nil;
  if Length(ARawSpans) = 0 then Exit;
  SetLength(LCuts, Length(ARawSpans) * 2);
  N := 0;
  for I := 0 to High(ARawSpans) do
  begin
    if (ARawSpans[I].StartCell < 0) or (ARawSpans[I].EndCell < ARawSpans[I].StartCell) then Continue;
    LCuts[N] := ARawSpans[I].StartCell;
    Inc(N);
    LCuts[N] := ARawSpans[I].EndCell + 1;
    Inc(N);
  end;
  SetLength(LCuts, N);
  if N < 2 then Exit;
  for I := 0 to N - 2 do
    for J := I + 1 to N - 1 do
      if LCuts[J] < LCuts[I] then
      begin
        LTmp := LCuts[I];
        LCuts[I] := LCuts[J];
        LCuts[J] := LTmp;
      end;
  SetLength(LUnique, N);
  K := 0;
  for I := 0 to N - 1 do
    if (K = 0) or (LCuts[I] <> LUnique[K - 1]) then
    begin
      LUnique[K] := LCuts[I];
      Inc(K);
    end;
  SetLength(LUnique, K);

  for I := 0 to K - 2 do
  begin
    LElemS := LUnique[I];
    LElemE := LUnique[I + 1] - 1;
    if LElemE < LElemS then Continue;
    LCovered := False;
    LMask := 0;
    LHarm := False;
    LRhy := False;
    for J := 0 to High(ARawSpans) do
    begin
      if (ARawSpans[J].StartCell <= LElemS) and (ARawSpans[J].EndCell >= LElemE) then
      begin
        LCovered := True;
        LMask := LMask or ARawSpans[J].PartMask;
        LHarm := LHarm or ARawSpans[J].EditHarmony;
        LRhy := LRhy or ARawSpans[J].EditRhythm;
      end;
    end;
    if not LCovered then Continue;
    if (Length(ASpans) > 0) and
       (ASpans[High(ASpans)].EndCell + 1 = LElemS) and
       (ASpans[High(ASpans)].PartMask = LMask) and
       (ASpans[High(ASpans)].EditHarmony = LHarm) and
       (ASpans[High(ASpans)].EditRhythm = LRhy) then
      ASpans[High(ASpans)].EndCell := LElemE
    else
    begin
      J := Length(ASpans);
      SetLength(ASpans, J + 1);
      ASpans[J].StartCell := LElemS;
      ASpans[J].EndCell := LElemE;
      ASpans[J].PartMask := LMask;
      ASpans[J].EditHarmony := LHarm;
      ASpans[J].EditRhythm := LRhy;
    end;
  end;
end;

function DirectiveAppliesToCell(const ADir: TWfcEditDirective;
  const ACellIndex, AStepsPerBar, ATotalCells: Integer): Boolean;
var
  LS, LE: Integer;
  LErr: String;
begin
  if not TryResolveDirectiveCellSpan(ADir, AStepsPerBar, ATotalCells, LS, LE, LErr) then
    Exit(False);
  Result := (ACellIndex >= LS) and (ACellIndex <= LE);
end;

function SummarizeDirective(const ADir: TWfcEditDirective): String;
var
  J: Integer;
  S: String;
begin
  S := WfcConstraintStrengthName(ADir.Strength) + ' ' + ADir.RoleOrProvider;
  case ADir.Kind of
    wdkPitchRange: S := S + ' pitch ' + IntToStr(ADir.MinPitch) + '..' + IntToStr(ADir.MaxPitch);
    wdkDensity:    S := S + ' ' + WfcDensityDirectiveName(ADir.Density);
    wdkTokens, wdkArcPin, wdkCadencePin:
    begin
      S := S + ' ' + WfcDirectiveKindName(ADir.Kind) + '=';
      for J := 0 to Min(3, High(ADir.Tokens)) do
      begin
        if J > 0 then S := S + ',';
        S := S + ADir.Tokens[J];
      end;
      if Length(ADir.Tokens) > 4 then S := S + '...';
    end;
  end;
  Result := S;
end;

function InspectWfcGraphCell(const AModel: TWfcSequenceModel;
  const AProviderIndex: Integer;
  const AProviderKey, APassName, ADimension, AOrigin: String;
  const ADependencies: array of String;
  const ACellIndex, AStepsPerBar, ATotalCells: Integer;
  const AChosenToken: String;
  const AChosenState, APrevState, ANextState: Integer;
  const ADirectives: array of TWfcEditDirective;
  const AInteriorCoSolved: Boolean): TWfcCellInspection;
var
  LStepBar, S, I, J, N, LTokIdx, LMatched: Integer;
  LWeights: array of Integer;
  LTokAllowed: array of Boolean;
  LPrefMult: array of Integer;
  LValidPrev, LValidNext, LAnyLegal, LMatches, LHasPrev, LHasNext, LHasSeam: Boolean;
  LTokStr: String;
  LOpt, LTmp: TWfcTokenOption;
  LActive: TWfcActiveConstraintInfo;
begin
  Result := Default(TWfcCellInspection);
  LStepBar := Max(1, AStepsPerBar);
  Result.CellIndex := ACellIndex;
  Result.BarIndex := ACellIndex div LStepBar;
  Result.StepInBar := ACellIndex mod LStepBar;
  Result.ProviderIndex := AProviderIndex;
  Result.ProviderKey := AProviderKey;
  Result.PassName := APassName;
  Result.Dimension := ADimension;
  Result.Origin := AOrigin;
  Result.ChosenToken := AChosenToken;
  Result.ChosenHuman := HumanizeWfcProviderToken(AProviderKey, AChosenToken);
  Result.ChosenStateIndex := AChosenState;
  Result.PrevStateIndex := APrevState;
  Result.NextStateIndex := ANextState;
  SetLength(Result.Dependencies, Length(ADependencies));
  for I := 0 to High(ADependencies) do
    Result.Dependencies[I] := ADependencies[I];

  if AModel = nil then Exit;
  Result.VocabularySize := AModel.PublicTokenCount;
  Result.StateCount := AModel.StateCount;
  if AModel.PublicTokenCount <= 0 then Exit;

  SetLength(LWeights, AModel.PublicTokenCount);
  SetLength(LTokAllowed, AModel.PublicTokenCount);
  SetLength(LPrefMult, AModel.PublicTokenCount);
  for I := 0 to AModel.PublicTokenCount - 1 do
  begin
    LWeights[I] := 0;
    LTokAllowed[I] := False;
    LPrefMult[I] := 1;
  end;

  { Compute mathematically exact seam-compatible states from TWfcSequenceModel.
    Never silently widen an empty seam intersection or missing neighbor states
    into the full vocabulary; surface domain_source and has_seam_contradiction honestly. }
  LHasPrev := (APrevState >= 0) and (APrevState < AModel.StateCount);
  LHasNext := (ANextState >= 0) and (ANextState < AModel.StateCount);
  LHasSeam := LHasPrev or LHasNext or (ACellIndex = 0) or AInteriorCoSolved;
  LAnyLegal := False;
  Result.HasSeamContradiction := False;
  if not LHasSeam then
    Result.DomainSource := 'unavailable'
  else
  begin
    if AInteriorCoSolved and (not LHasPrev) and (not LHasNext) then
      Result.DomainSource := 'co_solved_span_vocabulary'
    else
      Result.DomainSource := 'inferred_neighbor_seam';
    for S := 0 to AModel.StateCount - 1 do
    begin
      LValidPrev := True;
      LValidNext := True;
      if LHasPrev then
        LValidPrev := AModel.StatesCompatible(APrevState, S)
      else if ACellIndex = 0 then
        LValidPrev := (AModel.StartCountAt(S) > 0) or (AModel.StateObservationCountAt(S) > 0)
      else if AInteriorCoSolved then
        LValidPrev := AModel.StateObservationCountAt(S) > 0;
      if LHasNext then
        LValidNext := AModel.StatesCompatible(S, ANextState);
      if LValidPrev and LValidNext then
      begin
        LTokIdx := AModel.StateEmittedTokenIndexAt(S);
        if (LTokIdx >= 0) and (LTokIdx < AModel.PublicTokenCount) then
        begin
          Inc(LWeights[LTokIdx], Max(1, AModel.StateObservationCountAt(S)));
          LTokAllowed[LTokIdx] := True;
          LAnyLegal := True;
        end;
      end;
    end;
    if not LAnyLegal then
      Result.HasSeamContradiction := True;
  end;

  { Populate DomainBefore }
  for I := 0 to AModel.PublicTokenCount - 1 do
    if LTokAllowed[I] then
    begin
      LTokStr := String(AModel.PublicTokenAt(I));
      LOpt := Default(TWfcTokenOption);
      LOpt.Token := LTokStr;
      LOpt.HumanLabel := HumanizeWfcProviderToken(AProviderKey, LTokStr);
      LOpt.ObservationWeight := LWeights[I];
      LOpt.IsChosen := (LTokStr = AChosenToken);
      LOpt.IsAllowedAfter := True;
      LOpt.PreferenceMultiplier := 1;
      LOpt.IsRest := IsWfcTokenRest(AProviderKey, LTokStr);
      N := Length(Result.DomainBefore);
      SetLength(Result.DomainBefore, N + 1);
      Result.DomainBefore[N] := LOpt;
    end;

  { Apply active cell-level directives at this cell (skip Phrase<->Arrangement
    wdkRelationAnswer directives and neutral seam_release wddAny spans). }
  for I := 0 to High(ADirectives) do
  begin
    if ADirectives[I].Kind = wdkRelationAnswer then Continue;
    if (ADirectives[I].Kind = wdkDensity) and (ADirectives[I].Density = wddAny) then Continue;
    if not DirectiveAppliesToCell(ADirectives[I], ACellIndex, LStepBar, ATotalCells) then Continue;
    LMatched := 0;
    for J := 0 to AModel.PublicTokenCount - 1 do
    begin
      if not LTokAllowed[J] then Continue;
      LTokStr := String(AModel.PublicTokenAt(J));
      LMatches := MatchWfcDirectiveToken(AProviderKey, LTokStr, ADirectives[I]);
      case ADirectives[I].Strength of
        wcsPrefer:
          if LMatches then
          begin
            Inc(LMatched);
            LPrefMult[J] := Min(64, LPrefMult[J] * Max(2, ADirectives[I].Weight));
          end;
        wcsLock, wcsRequire:
          if LMatches then Inc(LMatched)
          else LTokAllowed[J] := False;
        wcsForbid:
          if LMatches then LTokAllowed[J] := False
          else Inc(LMatched);
        wcsMute:
          Inc(LMatched);
      end;
    end;
    LActive := Default(TWfcActiveConstraintInfo);
    LActive.RuleLabel := ADirectives[I].LabelText;
    LActive.Strength := ADirectives[I].Strength;
    LActive.Origin := ADirectives[I].Origin;
    LActive.Summary := SummarizeDirective(ADirectives[I]);
    LActive.MatchedTokens := LMatched;
    N := Length(Result.ActiveConstraints);
    SetLength(Result.ActiveConstraints, N + 1);
    Result.ActiveConstraints[N] := LActive;
  end;

  { Update DomainBefore IsAllowedAfter/PreferenceMultiplier and build DomainAfter & ValidAlternatives }
  for I := 0 to High(Result.DomainBefore) do
  begin
    LTokIdx := AModel.FindPublicToken(UTF8String(Result.DomainBefore[I].Token));
    if (LTokIdx >= 0) and (LTokIdx < AModel.PublicTokenCount) then
    begin
      Result.DomainBefore[I].IsAllowedAfter := LTokAllowed[LTokIdx];
      Result.DomainBefore[I].PreferenceMultiplier := LPrefMult[LTokIdx];
    end;
    if Result.DomainBefore[I].IsAllowedAfter then
    begin
      N := Length(Result.DomainAfter);
      SetLength(Result.DomainAfter, N + 1);
      Result.DomainAfter[N] := Result.DomainBefore[I];
      if not Result.DomainBefore[I].IsChosen then
      begin
        N := Length(Result.ValidAlternatives);
        SetLength(Result.ValidAlternatives, N + 1);
        Result.ValidAlternatives[N] := Result.DomainBefore[I];
      end;
    end;
  end;

  { Sort DomainBefore, DomainAfter, ValidAlternatives by effective weight descending }
  for I := 0 to High(Result.ValidAlternatives) - 1 do
    for J := I + 1 to High(Result.ValidAlternatives) do
      if (Result.ValidAlternatives[J].ObservationWeight * Result.ValidAlternatives[J].PreferenceMultiplier) >
         (Result.ValidAlternatives[I].ObservationWeight * Result.ValidAlternatives[I].PreferenceMultiplier) then
      begin
        LTmp := Result.ValidAlternatives[I];
        Result.ValidAlternatives[I] := Result.ValidAlternatives[J];
        Result.ValidAlternatives[J] := LTmp;
      end;
end;

procedure AppendUniqueStr(var AArr: TWfcStringArray; const AValue: String);
var
  I, N: Integer;
begin
  if AValue = '' then Exit;
  for I := 0 to High(AArr) do
    if AArr[I] = AValue then Exit;
  N := Length(AArr);
  SetLength(AArr, N + 1);
  AArr[N] := AValue;
end;

function EvaluateWfcEditScript(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ACellTokens: TWfcCellTokenMatrix;
  const ACellStates: TWfcCellStateMatrix;
  const AStepsPerBar, ATotalCells: Integer;
  const AScript: TWfcEditScript;
  const AExistingPolicies: TInstrumentalProviderPolicies): TWfcEditEvaluation;
var
  LStepBar, I, J, P, C, N, LS, LE, LProvIdx, LCell: Integer;
  LProvs: TIntegerDynArray;
  LProvDirs: array of TWfcEditDirectives;
  LPassInfos: TWfcGraphPassInfos;
  LInsp: TWfcCellInspection;
  LChTok: String;
  LChSt, LPrSt, LNxSt: Integer;
  LContrad: TWfcHardContradiction;
  LSoft: TWfcSoftException;
  LFirstHardByProv: array of Boolean;
  LSoftSeen: TWfcStringArray;
  LSoftKey, LLastHardRule: String;
  LAlreadySoft: Boolean;
  LHasSpan: Boolean;
  K, LSpanIdx: Integer;
  LScopeErr: String;
  LRawSpans: TWfcCellSpans;
  LDirSpan: TWfcCellSpan;
begin
  Result := Default(TWfcEditEvaluation);
  Result.Valid := True;
  LStepBar := Max(1, AStepsPerBar);
  LHasSpan := False;
  LRawSpans := nil;
  Result.ResolvedStartCell := -1;
  Result.ResolvedEndCell := -1;

  LPassInfos := DescribeWfcGraphPasses(AModels, AModelLabels,
    Length(AModels) > 5, False, 'measured');
  SetLength(LProvDirs, Length(AModels));
  SetLength(LFirstHardByProv, Length(AModels));
  for P := 0 to High(AModels) do
  begin
    LProvDirs[P] := nil;
    LFirstHardByProv[P] := False;
  end;

  { Map every directive onto its target providers and track armed parts + elementary role-scoped spans }
  for I := 0 to High(AScript.Directives) do
  begin
    if not TryResolveDirectiveCellSpan(AScript.Directives[I], LStepBar, ATotalCells, LS, LE, LScopeErr) then
    begin
      Result.Valid := False;
      Result.ScopeError := LScopeErr;
      Result.HasHardContradiction := True;
      LContrad := Default(TWfcHardContradiction);
      LContrad.CellIndex := -1;
      LContrad.BarIndex := -1;
      LContrad.ProviderKey := AScript.Directives[I].RoleOrProvider;
      LContrad.PassName := AScript.Directives[I].RoleOrProvider;
      LContrad.Reason := LScopeErr;
      LContrad.SuggestedRelaxation := 'Specify a valid section, bar range or cell range within the song bounds';
      AppendUniqueStr(LContrad.ConflictingRules, AScript.Directives[I].LabelText);
      AppendUniqueStr(LContrad.ConflictingOrigins, AScript.Directives[I].Origin);
      N := Length(Result.HardContradictions);
      SetLength(Result.HardContradictions, N + 1);
      Result.HardContradictions[N] := LContrad;
      Exit;
    end;
    if not LHasSpan then
    begin
      Result.ResolvedStartCell := LS;
      Result.ResolvedEndCell := LE;
      LHasSpan := True;
    end
    else
    begin
      if LS < Result.ResolvedStartCell then Result.ResolvedStartCell := LS;
      if LE > Result.ResolvedEndCell then Result.ResolvedEndCell := LE;
    end;

    LDirSpan := Default(TWfcCellSpan);
    LDirSpan.StartCell := LS;
    LDirSpan.EndCell := LE;

    LProvs := ResolveWfcProviderIndices(AScript.Directives[I].RoleOrProvider, AModelLabels);
    for J := 0 to High(LProvs) do
    begin
      LProvIdx := LProvs[J];
      if (LProvIdx < 0) or (LProvIdx > High(AModels)) then Continue;
      N := Length(LProvDirs[LProvIdx]);
      SetLength(LProvDirs[LProvIdx], N + 1);
      LProvDirs[LProvIdx][N] := AScript.Directives[I];
      AppendUniqueStr(Result.AffectedProviders, AModelLabels[LProvIdx]);

      if LProvIdx = 0 then
      begin
        Result.EditHarmony := True;
        LDirSpan.EditHarmony := True;
      end
      else if LProvIdx = 1 then
      begin
        Result.EditRhythm := True;
        LDirSpan.EditRhythm := True;
      end
      else if (LProvIdx >= 2) and (LProvIdx <= 4) then
      begin
        Result.ArmedParts[LProvIdx - 2] := True;
        LDirSpan.PartMask := LDirSpan.PartMask or Byte(1 shl (LProvIdx - 2));
      end
      else if (LProvIdx >= 6) and (LProvIdx <= 8) then
      begin
        Result.ArmedParts[LProvIdx - 3] := True;
        LDirSpan.PartMask := LDirSpan.PartMask or Byte(1 shl (LProvIdx - 3));
      end;
    end;
    N := Length(LRawSpans);
    SetLength(LRawSpans, N + 1);
    LRawSpans[N] := LDirSpan;
  end;
  BuildElementaryCellSpans(LRawSpans, Result.ResolvedSpans);

  { Also include any existing style hard scopes for honest conflict detection }
  for I := 0 to High(AExistingPolicies) do
  begin
    LProvs := ResolveWfcProviderIndices(AExistingPolicies[I].Key, AModelLabels);
    for J := 0 to High(LProvs) do
    begin
      LProvIdx := LProvs[J];
      if (LProvIdx < 0) or (LProvIdx > High(AModels)) then Continue;
      if Length(LProvDirs[LProvIdx]) = 0 then Continue;
      for K := 0 to High(AExistingPolicies[I].Scopes) do
      begin
        if not AExistingPolicies[I].Scopes[K].HasDomain then Continue;
        N := Length(LProvDirs[LProvIdx]);
        SetLength(LProvDirs[LProvIdx], N + 1);
        LProvDirs[LProvIdx][N] := DefaultWfcEditDirective;
        LProvDirs[LProvIdx][N].Strength := wcsLock;
        LProvDirs[LProvIdx][N].Kind := wdkTokens;
        LProvDirs[LProvIdx][N].RoleOrProvider := AModelLabels[LProvIdx];
        LProvDirs[LProvIdx][N].StartCell := Max(0, Min(ATotalCells - 1,
          Integer(AExistingPolicies[I].Scopes[K].StartTick div Max(1, AExistingPolicies[I].Scopes[K].StepTicks))));
        if (AExistingPolicies[I].Scopes[K].StartTick = 0) and (AExistingPolicies[I].Scopes[K].EndTick = 0) then
          LProvDirs[LProvIdx][N].EndCell := ATotalCells - 1
        else
          LProvDirs[LProvIdx][N].EndCell := Max(LProvDirs[LProvIdx][N].StartCell, Min(ATotalCells - 1,
            Integer((AExistingPolicies[I].Scopes[K].EndTick div Max(1, AExistingPolicies[I].Scopes[K].StepTicks)) - 1)));
        LProvDirs[LProvIdx][N].Origin := AExistingPolicies[I].Scopes[K].Origin;
        LProvDirs[LProvIdx][N].LabelText := 'style_lock:' + AExistingPolicies[I].Scopes[K].Origin;
        SetLength(LProvDirs[LProvIdx][N].Tokens, Length(AExistingPolicies[I].Scopes[K].AllowedTokens));
        for C := 0 to High(AExistingPolicies[I].Scopes[K].AllowedTokens) do
          LProvDirs[LProvIdx][N].Tokens[C] := String(AExistingPolicies[I].Scopes[K].AllowedTokens[C]);
      end;
    end;
  end;

  LSoftSeen := nil;
  { Evaluate every affected provider across ONLY its targeted disjoint spans.
    Interior cells of a co-solved multi-cell span are not frozen to their old
    pre-edit adjacent states (only outer span boundaries constrain seams),
    matching TInstrumentalPassageStream's true WFC solver boundary semantics. }
  for LProvIdx := 0 to High(AModels) do
  begin
    if (AModels[LProvIdx] = nil) or (Length(LProvDirs[LProvIdx]) = 0) then Continue;
    for LSpanIdx := 0 to High(Result.ResolvedSpans) do
    for LCell := Result.ResolvedSpans[LSpanIdx].StartCell to Result.ResolvedSpans[LSpanIdx].EndCell do
    begin
      LChTok := '';
      LChSt := -1;
      LPrSt := -1;
      LNxSt := -1;
      if (LProvIdx <= High(ACellTokens)) and (LCell <= High(ACellTokens[LProvIdx])) then
        LChTok := String(ACellTokens[LProvIdx][LCell]);
      if (LProvIdx <= High(ACellStates)) then
      begin
        if LCell <= High(ACellStates[LProvIdx]) then LChSt := ACellStates[LProvIdx][LCell];
        if (LCell = Result.ResolvedSpans[LSpanIdx].StartCell) and
           (LCell > 0) and (LCell - 1 <= High(ACellStates[LProvIdx])) then
          LPrSt := ACellStates[LProvIdx][LCell - 1];
        if (LCell = Result.ResolvedSpans[LSpanIdx].EndCell) and
           (LCell + 1 <= High(ACellStates[LProvIdx])) then
          LNxSt := ACellStates[LProvIdx][LCell + 1];
      end;

      LInsp := InspectWfcGraphCell(AModels[LProvIdx], LProvIdx,
        LPassInfos[LProvIdx].ProviderKey, LPassInfos[LProvIdx].Name,
        LPassInfos[LProvIdx].Dimension, LPassInfos[LProvIdx].Origin,
        LPassInfos[LProvIdx].Dependencies,
        LCell, LStepBar, ATotalCells,
        LChTok, LChSt, LPrSt, LNxSt, LProvDirs[LProvIdx],
        (Result.ResolvedSpans[LSpanIdx].EndCell > Result.ResolvedSpans[LSpanIdx].StartCell));

      if Length(LInsp.ActiveConstraints) = 0 then Continue;

      { Capture bounded preview cells for operator inspection }
      if Length(Result.PreviewCells) < 16 then
      begin
        N := Length(Result.PreviewCells);
        SetLength(Result.PreviewCells, N + 1);
        Result.PreviewCells[N] := LInsp;
      end;

      { Check for hard contradiction: DomainAfter is empty while DomainBefore was non-empty }
      if (Length(LInsp.DomainAfter) = 0) and (not LFirstHardByProv[LProvIdx]) then
      begin
        LContrad := Default(TWfcHardContradiction);
        LContrad.CellIndex := LCell;
        LContrad.BarIndex := LCell div LStepBar;
        LContrad.ProviderKey := LInsp.ProviderKey;
        LContrad.PassName := LInsp.PassName;
        LContrad.DomainBeforeCount := Length(LInsp.DomainBefore);
        LLastHardRule := '';
        for K := 0 to High(LInsp.ActiveConstraints) do
          if LInsp.ActiveConstraints[K].Strength in [wcsLock, wcsRequire, wcsForbid] then
          begin
            AppendUniqueStr(LContrad.ConflictingRules,
              LInsp.ActiveConstraints[K].RuleLabel + ' (' + LInsp.ActiveConstraints[K].Summary + ')');
            AppendUniqueStr(LContrad.ConflictingOrigins, LInsp.ActiveConstraints[K].Origin);
            LLastHardRule := LInsp.ActiveConstraints[K].RuleLabel;
          end;
        if Length(LContrad.ConflictingRules) >= 2 then
          LContrad.Reason := Format(
            'Hard constraints on %s at bar %d (cell %d) leave 0 legal WFC tokens (had %d before constraints): %s vs %s',
            [LInsp.PassName, LContrad.BarIndex, LCell, LContrad.DomainBeforeCount,
             LContrad.ConflictingRules[0], LContrad.ConflictingRules[High(LContrad.ConflictingRules)]])
        else if Length(LContrad.ConflictingRules) = 1 then
          LContrad.Reason := Format(
            'Hard constraint "%s" on %s at bar %d (cell %d) matches 0 seam-compatible tokens (out of %d legal states)',
            [LContrad.ConflictingRules[0], LInsp.PassName, LContrad.BarIndex, LCell, LContrad.DomainBeforeCount])
        else
          LContrad.Reason := Format(
            'No legal WFC states remain on %s at bar %d (cell %d)',
            [LInsp.PassName, LContrad.BarIndex, LCell]);

        if LLastHardRule <> '' then
          LContrad.SuggestedRelaxation := 'Remove or downgrade "' + LLastHardRule +
            '" from lock/require/forbid to prefer so WFC can resolve valid alternatives'
        else
          LContrad.SuggestedRelaxation := 'Relax one hard lock to prefer or widen the target pitch/token range';

        N := Length(Result.HardContradictions);
        SetLength(Result.HardContradictions, N + 1);
        Result.HardContradictions[N] := LContrad;
        Result.HasHardContradiction := True;
        Result.Valid := False;
        LFirstHardByProv[LProvIdx] := True;
      end
      else if Length(LInsp.DomainAfter) > 0 then
      begin
        { Check soft exceptions: a wcsPrefer rule matched 0 legal tokens while valid alternatives remain }
        for K := 0 to High(LInsp.ActiveConstraints) do
          if (LInsp.ActiveConstraints[K].Strength = wcsPrefer) and
             (LInsp.ActiveConstraints[K].MatchedTokens = 0) then
          begin
            LSoftKey := LInsp.ProviderKey + '|' + LInsp.ActiveConstraints[K].RuleLabel;
            LAlreadySoft := False;
            for C := 0 to High(LSoftSeen) do
              if LSoftSeen[C] = LSoftKey then begin LAlreadySoft := True; Break; end;
            if not LAlreadySoft then
            begin
              AppendUniqueStr(LSoftSeen, LSoftKey);
              LSoft := Default(TWfcSoftException);
              LSoft.CellIndex := LCell;
              LSoft.BarIndex := LCell div LStepBar;
              LSoft.ProviderKey := LInsp.ProviderKey;
              LSoft.PassName := LInsp.PassName;
              LSoft.RuleLabel := LInsp.ActiveConstraints[K].RuleLabel;
              LSoft.Origin := LInsp.ActiveConstraints[K].Origin;
              LSoft.RemainingAlternatives := Length(LInsp.DomainAfter);
              LSoft.Reason := Format(
                'Soft preference "%s" (%s) matched 0 legal tokens on %s at bar %d; %d valid WFC choices remain unaffected',
                [LSoft.RuleLabel, LInsp.ActiveConstraints[K].Summary,
                 LInsp.PassName, LSoft.BarIndex, LSoft.RemainingAlternatives]);
              N := Length(Result.SoftExceptions);
              SetLength(Result.SoftExceptions, N + 1);
              Result.SoftExceptions[N] := LSoft;
              Result.HasSoftExceptions := True;
            end;
          end;
      end;
    end;
  end;
end;

procedure CompileWfcEditScriptToPolicies(const AModels: array of TWfcSequenceModel;
  const AModelLabels: array of String;
  const ATicksPerQuarter, AStepTicks, AStepsPerBar, ATotalCells: Integer;
  const AScript: TWfcEditScript;
  const ABasePolicies: TInstrumentalProviderPolicies;
  var AOutPolicies: TInstrumentalProviderPolicies;
  out AStartCell, AEndCell: Integer;
  out AArmedParts: array of Boolean;
  out AEditHarmony, AEditRhythm: Boolean);
var
  I, J, K, T, N, LProvIdx, LS, LE, LPolIdx: Integer;
  LStepBar: Integer;
  LProvs: TIntegerDynArray;
  LDir: TWfcEditDirective;
  LScope: TInstrumentalControlScope;
  LTokStr: String;
  LMatch, LHasSpan: Boolean;
  LWorking: TInstrumentalProviderPolicies;
  function FindOrAddPolicy(const AKey: String): Integer;
  var
    M: Integer;
  begin
    for M := 0 to High(LWorking) do
      if LWorking[M].Key = AKey then Exit(M);
    M := Length(LWorking);
    SetLength(LWorking, M + 1);
    LWorking[M] := Default(TInstrumentalProviderPolicy);
    LWorking[M].Key := AKey;
    Result := M;
  end;
begin
  { Copy ABasePolicies into a separate local array first so even an aliased
    var argument preserves every inherited policy intact on FPC 3.2.2. }
  LWorking := CopyInstrumentalPolicies(ABasePolicies);
  LStepBar := Max(1, AStepsPerBar);
  AStartCell := -1;
  AEndCell := -1;
  AEditHarmony := False;
  AEditRhythm := False;
  for I := 0 to High(AArmedParts) do AArmedParts[I] := False;
  LHasSpan := False;

  for I := 0 to High(AScript.Directives) do
  begin
    LDir := AScript.Directives[I];
    ResolveDirectiveCellSpan(LDir, LStepBar, ATotalCells, LS, LE);
    if not LHasSpan then
    begin
      AStartCell := LS;
      AEndCell := LE;
      LHasSpan := True;
    end
    else
    begin
      if LS < AStartCell then AStartCell := LS;
      if LE > AEndCell then AEndCell := LE;
    end;

    LProvs := ResolveWfcProviderIndices(LDir.RoleOrProvider, AModelLabels);
    for J := 0 to High(LProvs) do
    begin
      LProvIdx := LProvs[J];
      if (LProvIdx < 0) or (LProvIdx > High(AModels)) or (AModels[LProvIdx] = nil) then Continue;
      if LProvIdx = 0 then AEditHarmony := True
      else if LProvIdx = 1 then AEditRhythm := True
      else if (LProvIdx >= 2) and (LProvIdx <= 4) and (LProvIdx - 2 <= High(AArmedParts)) then
        AArmedParts[LProvIdx - 2] := True
      else if (LProvIdx >= 6) and (LProvIdx <= 8) and (LProvIdx - 3 <= High(AArmedParts)) then
        AArmedParts[LProvIdx - 3] := True;

      { Relationship-answer directives operate at the Phrase <-> Arrangement
        bridge layer, wcsMute mutes soft evidence without constraining cell tokens,
        and neutral wddAny seam-release spans only widen the co-solved window. }
      if (LDir.Kind = wdkRelationAnswer) or (LDir.Strength = wcsMute) or
         ((LDir.Kind = wdkDensity) and (LDir.Density = wddAny)) then
        Continue;

      LScope := Default(TInstrumentalControlScope);
      LScope.TicksPerQuarter := Max(1, ATicksPerQuarter);
      LScope.StepTicks := Max(1, AStepTicks);
      LScope.StartTick := Int64(LS) * LScope.StepTicks;
      LScope.EndTick := Int64(LE + 1) * LScope.StepTicks;
      LScope.Origin := LDir.Origin;
      if LScope.Origin = '' then LScope.Origin := 'wfc_direction';
      if LDir.LabelText <> '' then
        LScope.Origin := LScope.Origin + ':' + LDir.LabelText;

      if LDir.Strength = wcsPrefer then
      begin
        LScope.HasDomain := False;
        for T := 0 to AModels[LProvIdx].PublicTokenCount - 1 do
        begin
          LTokStr := String(AModels[LProvIdx].PublicTokenAt(T));
          if MatchWfcDirectiveToken(AModelLabels[LProvIdx], LTokStr, LDir) then
          begin
            N := Length(LScope.Preferences);
            if N < MaximumLayerPreferences then
            begin
              SetLength(LScope.Preferences, N + 1);
              LScope.Preferences[N] := MakeLayerTokenPreference(LTokStr, Max(2, Min(64, LDir.Weight)));
            end;
          end;
        end;
        if Length(LScope.Preferences) = 0 then Continue;
      end
      else
      begin
        LScope.HasDomain := True;
        for T := 0 to AModels[LProvIdx].PublicTokenCount - 1 do
        begin
          LTokStr := String(AModels[LProvIdx].PublicTokenAt(T));
          LMatch := MatchWfcDirectiveToken(AModelLabels[LProvIdx], LTokStr, LDir);
          if ((LDir.Strength in [wcsLock, wcsRequire]) and LMatch) or
             ((LDir.Strength = wcsForbid) and (not LMatch)) then
          begin
            N := Length(LScope.AllowedTokens);
            SetLength(LScope.AllowedTokens, N + 1);
            LScope.AllowedTokens[N] := AModels[LProvIdx].PublicTokenAt(T);
          end;
        end;
        if Length(LScope.AllowedTokens) = 0 then
          raise EAudio.Create('WFC direction "' + LDir.LabelText + '" leaves 0 legal tokens for ' + AModelLabels[LProvIdx]);
      end;

      LPolIdx := FindOrAddPolicy(CanonicalWfcPolicyProviderKey(AModelLabels[LProvIdx]));
      K := Length(LWorking[LPolIdx].Scopes);
      if K >= MaximumInstrumentalControlScopes then
        raise EAudio.Create('Exceeded maximum WFC control scopes on ' + AModelLabels[LProvIdx]);
      SetLength(LWorking[LPolIdx].Scopes, K + 1);
      LWorking[LPolIdx].Scopes[K] := LScope;
    end;
  end;
  AOutPolicies := LWorking;
end;

end.
