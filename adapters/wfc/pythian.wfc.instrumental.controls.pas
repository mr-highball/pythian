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

unit pythian.wfc.instrumental.controls;

{$mode delphi}
{$H+}

interface

uses
  pythian.music.controls,
  pythian.progress,
  pythian.wfc.voices,
  pythian.wfc.layers,
  pythian.wfc.providers,
  pythian.wfc.instrumental.policy,
  wfc_model,
  wfc_sequence,
  wfc_music_ensemble,
  wfc_music_voices_graph;

type
  TInstrumentalGraphControls = record
    Masks: TVoiceMasks;
    Preferences: TVoicePreferences;
  end;
  TInstrumentalContextProjections = array of TWfcModelTokens;
  TInstrumentalContextControls = record
    Projections: TInstrumentalContextProjections;
    Preferences: TLayerTokenPreferences;
    HasDomain: Boolean;
    AllowedTokens: TWfcModelTokens;
  end;

{ Compile portable musical controls against the actual supplied vocabularies.
  Hard pitch bounds intersect existing masks at every cell. Soft role activity
  biases act on upstream joint rhythm choices, before those actions pin voices;
  tonic bias acts on harmonic pitch-class sets. Joint weights remain bounded.
  Existing guide masks remain authoritative. No learning, solving or mutation.
  Empty intersections reject with the role/cell rather than relaxing a bound.
  These preferences are a complete new vector, not a merge with other preferences. }
function CompileInstrumentalControls(const AConfig: TWfcMusicVoicesGraphConfig;
  const ACellCount, ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
  const ABaseMasks: TVoiceMasks;
  const AProgress: TWorkProgressCallback = nil): TInstrumentalGraphControls;
{ One primary rhythm-action bridge for finite controls and positioned form
  preferences. Only public vocabulary is inspected; no graph/learning occurs. }
function RhythmActivityWeight(const ARhythm: TWfcMusicRhythmFrame;
  const AParts: TMusicalPartControls): Integer;
function SequenceActivityPreferences(const AModel: TWfcSequenceModel;
  const AKind: TStyleProviderVocabulary; const AParts: TMusicalPartControls;
  const AProgress: TWorkProgressCallback = nil): TLayerTokenPreferences;
{ ACompiled is a one-cell musical control recipe, without a source guide. This
  is the shared upstream context projection used by passage editing and saved
  controls; provider observations/models are never changed. }
function ProjectInstrumentalContextControls(const AContext: TWfcSequenceModel;
  const ARoleCount: Integer; const ACompiled: TInstrumentalGraphControls;
  const AProgress: TWorkProgressCallback = nil): TInstrumentalContextControls;
function CompileInstrumentalScopedControls(const AConfig: TWfcMusicVoicesGraphConfig;
  const ARoleNames: TLayerNames; const AContext: TWfcSequenceModel;
  const AStartTick, AEndTick: Int64; const ATicksPerQuarter, AStepTicks,
  ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
  const AOrigin: String; const AProgress: TWorkProgressCallback = nil): TInstrumentalProviderPolicies;
function ProjectPoliciesForChordRhythm(const APolicies: TInstrumentalProviderPolicies;
  const AOrigHarmony, AOrigContext, AQuotientHarmony, AQuotientAnchor: TWfcSequenceModel;
  const ARoleNames: TLayerNames;
  const AProgress: TWorkProgressCallback = nil): TInstrumentalProviderPolicies;

implementation

uses
  SysUtils,
  pythian.audio,
  pythian.wfc.musical.context,
  wfc_music,
  wfc_music_sequence;

function RhythmActivityWeight(const ARhythm: TWfcMusicRhythmFrame;
  const AParts: TMusicalPartControls): Integer;
var
  LAttacks: array of Boolean;
  LIndex: Integer;
begin
  if Length(ARhythm.Actions) <> Length(AParts) then
    raise EAudio.Create('Activity controls require the actual joint rhythm role order');
  SetLength(LAttacks, Length(AParts));
  for LIndex := 0 to High(LAttacks) do
    LAttacks[LIndex] := ARhythm.Actions[LIndex] = wmcaAttack;
  Result := MusicalActivityWeight(AParts, LAttacks);
end;

function SequenceActivityPreferences(const AModel: TWfcSequenceModel;
  const AKind: TStyleProviderVocabulary; const AParts: TMusicalPartControls;
  const AProgress: TWorkProgressCallback): TLayerTokenPreferences;
var
  LParts: TMusicalPartControls;
  LCandidate: TLayerTokenPreferences;
  LChoice: TStyleProviderChoice;
  LToken: String;
  LWeight: Integer;
  LIndex: Integer;
  LCount: Integer;
begin
  if (AModel = nil) or not (AKind in [spvRhythm, spvMusicalContext]) or
    (Length(AParts) < 1) or (Length(AParts) > MaximumMusicalControlParts) then
    raise EAudio.Create('Activity preferences need a rhythm/context model and ordered parts');
  LParts := Copy(AParts);
  for LIndex := 0 to High(LParts) do ValidateMusicalPartControl(LParts[LIndex]);
  LCandidate := nil;
  for LIndex := 0 to AModel.PublicTokenCount - 1 do
  begin
    if (LIndex mod 32) = 0 then
      ReportWork(AProgress, 'musical_activity_tokens', wuItems, LIndex, AModel.PublicTokenCount);
    LToken := AModel.PublicTokenAt(LIndex);
    if (AKind = spvMusicalContext) and IsChordRhythmAnchorToken(LToken) then
      Continue
    else
    begin
      LChoice := DecodeStyleProviderChoice(AKind, LToken);
      LWeight := RhythmActivityWeight(LChoice.Rhythm, LParts);
    end;
    if LWeight = 1 then Continue;
    LCount := Length(LCandidate);
    if LCount >= MaximumLayerPreferences then
      raise EAudio.Create('Activity preferences exceed the public token preference budget');
    SetLength(LCandidate, LCount + 1);
    LCandidate[LCount] := MakeLayerTokenPreference(LToken, LWeight);
  end;
  ReportWork(AProgress, 'musical_activity_preferences_ready', wuItems, 1, 1);
  Result := LCandidate;
end;

function CopyMasks(const ASource: TVoiceMasks;
  const AProgress: TWorkProgressCallback): TVoiceMasks;
var
  LProvider: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ASource));
  for LProvider := 0 to High(ASource) do
  begin
    Result[LProvider] := CopyVoiceTokenConstraints(ASource[LProvider], AProgress, LProvider + 1);
  end;
end;

function Contains(const ATokens: TWfcModelTokens; const AToken: String): Boolean;
var
  LToken: String;
begin
  Result := False;
  for LToken in ATokens do
  begin
    if LToken = AToken then Exit(True);
  end;
end;

function CompileInstrumentalControls(const AConfig: TWfcMusicVoicesGraphConfig;
  const ACellCount, ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
  const ABaseMasks: TVoiceMasks;
  const AProgress: TWorkProgressCallback): TInstrumentalGraphControls;
var
  LProvider: Integer;
  LRole: Integer;
  LCell: Integer;
  LToken: Integer;
  LMask: Integer;
  LIndex: Integer;
  LWeight: Integer;
  LCount: Integer;
  LAllowed: TWfcModelTokens;
  LIntersection: TWfcModelTokens;
  LModel: TWfcSequenceModel;
  LFrame: TWfcMusicEnsembleFrame;
  LRhythm: TWfcMusicRhythmFrame;
  LHarmony: TWfcMusicPitchClassSet;
  LTone: TWfcMusicTone;
  LChoice: String;
  LKeep: Boolean;
  LHasTonic: Boolean;
  LRange: Boolean;
  LHasMasks: Boolean;
  LHasPreferences: Boolean;
begin
  Result := Default(TInstrumentalGraphControls);
  if (AConfig.StepsPerOctave <> 12) or
    (Length(AParts) <> Length(AConfig.Voices)) or (Length(AParts) < 1) or
    (Length(AParts) > 6) or (ACellCount < 1) or (ACellCount > MaximumLayerCells) or
    (ACellCount <> Trunc(ACellCount)) or (ATonic < 0) or (ATonic > 11) or
    (ATonic <> Trunc(ATonic)) or ((Length(ABaseMasks) <> 0) and
    (Length(ABaseMasks) <> Length(AParts) + 2)) then
  begin
    raise EAudio.Create('Musical graph controls require matching twelve-step roles and bounded cells');
  end;
  MusicalBiasWeight(ATonicBias, True);
  for LRole := 0 to High(AParts) do
  begin
    ValidateMusicalPartControl(AParts[LRole]);
  end;
  Result.Masks := CopyMasks(ABaseMasks, AProgress);
  SetLength(Result.Masks, Length(AParts) + 2);
  SetLength(Result.Preferences, Length(AParts) + 2);
  for LProvider := 0 to High(Result.Masks) do
  begin
    LModel := WfcMusicVoicesModelAt(AConfig, LProvider);
    if LModel = nil then raise EAudio.Create('Musical controls require actual provider models');
    if Int64(LModel.PublicTokenCount) * ACellCount > MaximumLayerStateCells then
    begin
      raise EAudio.Create('Musical controls exceed the token/cell preparation budget');
    end;
    ValidateSequenceTokenConstraints(LModel, ACellCount, Result.Masks[LProvider]);
    LAllowed := nil;
    LRole := LProvider - 2;
    LRange := False;
    if LRole >= 0 then
    begin
      LRange := (AParts[LRole].MinimumPitch <> 0) or
        (AParts[LRole].MaximumPitch <> 127);
    end;
    for LToken := 0 to LModel.PublicTokenCount - 1 do
    begin
      if (LToken mod 32) = 0 then
      begin
        ReportWork(AProgress, 'musical_control_tokens', wuItems,
          LToken, LModel.PublicTokenCount, LProvider + 1);
      end;
      LChoice := LModel.PublicTokenAt(LToken);
      LWeight := 1;
      LKeep := True;
      if LProvider = 0 then
      begin
        LHarmony := DecodeWfcMusicPitchClassSet(LChoice);
        LHasTonic := False;
        for LIndex := 0 to High(LHarmony.PitchClasses) do
        begin
          LHasTonic := LHasTonic or (LHarmony.PitchClasses[LIndex] = ATonic);
        end;
        LWeight := MusicalBiasWeight(ATonicBias, LHasTonic);
      end
      else if LProvider = 1 then
      begin
        LRhythm := DecodeWfcMusicRhythmFrame(LChoice);
        LWeight := RhythmActivityWeight(LRhythm, AParts);
      end
      else if LRole >= 0 then
      begin
        LFrame := DecodeWfcMusicEnsembleFrame(LChoice);
        if Length(LFrame.Voices) <> 1 then
        begin
          raise EAudio.Create('A musical role control requires single-role tokens');
        end;
        for LTone in LFrame.Voices[0].Tones do
        begin
          LKeep := LKeep and (LTone.Pitch >= AParts[LRole].MinimumPitch) and
            (LTone.Pitch <= AParts[LRole].MaximumPitch);
        end;
      end;
      if LKeep then
      begin
        LCount := Length(LAllowed);
        SetLength(LAllowed, LCount + 1);
        LAllowed[LCount] := LChoice;
      end;
      if LWeight > 1 then
      begin
        LCount := Length(Result.Preferences[LProvider]);
        if LCount >= MaximumLayerPreferences then
        begin
          raise EAudio.Create('Musical preferences exceed the actual token preference budget');
        end;
        SetLength(Result.Preferences[LProvider], LCount + 1);
        Result.Preferences[LProvider][LCount] := MakeLayerTokenPreference(LChoice, LWeight);
      end;
    end;
    if not LRange then Continue;
    if Length(LAllowed) = 0 then
    begin
      raise EAudio.CreateFmt('Pitch bounds leave role %d with no available choices', [LRole + 1]);
    end;
    for LCell := 0 to ACellCount - 1 do
    begin
      if (LCell mod 32) = 0 then
      begin
        ReportWork(AProgress, 'musical_control_cells', wuItems,
          LCell, ACellCount, LProvider + 1);
      end;
      LMask := -1;
      for LIndex := 0 to High(Result.Masks[LProvider]) do
      begin
        if Result.Masks[LProvider][LIndex].Position = LCell then LMask := LIndex;
      end;
      LIntersection := nil;
      for LChoice in LAllowed do
      begin
        if (LMask < 0) or
          Contains(Result.Masks[LProvider][LMask].AllowedTokens, LChoice) then
        begin
          LCount := Length(LIntersection);
          SetLength(LIntersection, LCount + 1);
          LIntersection[LCount] := LChoice;
        end;
      end;
      if Length(LIntersection) = 0 then
      begin
        raise EAudio.CreateFmt('Pitch bounds conflict with role %d cell %d', [LRole + 1, LCell]);
      end;
      if LMask < 0 then
      begin
        LMask := Length(Result.Masks[LProvider]);
        SetLength(Result.Masks[LProvider], LMask + 1);
        Result.Masks[LProvider][LMask].Position := LCell;
      end;
      Result.Masks[LProvider][LMask].AllowedTokens := LIntersection;
    end;
  end;
  LHasMasks := False;
  LHasPreferences := False;
  for LProvider := 0 to High(Result.Masks) do
  begin
    LHasMasks := LHasMasks or (Length(Result.Masks[LProvider]) > 0);
    LHasPreferences := LHasPreferences or (Length(Result.Preferences[LProvider]) > 0);
  end;
  if not LHasMasks then Result.Masks := nil;
  if not LHasPreferences then Result.Preferences := nil;
  ReportWork(AProgress, 'musical_controls_ready', wuItems, 1, 1);
end;

function ProjectInstrumentalContextControls(const AContext: TWfcSequenceModel;
  const ARoleCount: Integer; const ACompiled: TInstrumentalGraphControls;
  const AProgress: TWorkProgressCallback): TInstrumentalContextControls;
var T, P: Integer; LMask: TWfcSequenceTokenConstraint; LPreference: TLayerTokenPreference;
  LMasks: TVoiceMasks; LKeep, LIsAnchor: Boolean; LWeight: Integer;
begin
  Result := Default(TInstrumentalContextControls);
  if AContext = nil then Exit;
  LIsAnchor := IsChordRhythmAnchorModel(AContext);
  for P := 0 to High(ACompiled.Masks) do
  begin
    if LIsAnchor and not (P in [0, 3]) then Continue;
    Result.HasDomain := Result.HasDomain or (Length(ACompiled.Masks[P]) > 0);
  end;
  SetLength(Result.Projections, AContext.PublicTokenCount);
  for T := 0 to AContext.PublicTokenCount - 1 do
  begin
    if (T mod 32) = 0 then
      ReportWork(AProgress, 'musical_context_controls', wuItems, T, AContext.PublicTokenCount);
    if LIsAnchor then
      LMasks := BindChordRhythmAnchorTokens([AContext.PublicTokenAt(T)], ARoleCount, nil)
    else
      LMasks := BindMusicalContextTokens([AContext.PublicTokenAt(T)], ARoleCount, nil, True);
    SetLength(Result.Projections[T], ARoleCount + 2);
    LKeep := True; LWeight := 1;
    for P := 0 to ARoleCount + 1 do
    begin
      if Length(LMasks[P]) = 0 then
      begin
        Result.Projections[T][P] := '';
        Continue;
      end;
      Result.Projections[T][P] := LMasks[P][0].AllowedTokens[0];
      if P < Length(ACompiled.Masks) then for LMask in ACompiled.Masks[P] do
      begin
        if LMask.Position <> 0 then
          raise EAudio.Create('Context control projection requires a one-cell recipe');
        LKeep := LKeep and Contains(LMask.AllowedTokens, Result.Projections[T][P]);
      end;
      if P < Length(ACompiled.Preferences) then for LPreference in ACompiled.Preferences[P] do
        if LPreference.Token = Result.Projections[T][P] then
        begin
          if LWeight > MaximumLayerPreferenceMultiplier div LPreference.Multiplier then
            raise EAudio.Create('Combined musical context preference exceeds its bound');
          LWeight := LWeight * LPreference.Multiplier;
        end;
    end;
    if LKeep and Result.HasDomain then
    begin
      SetLength(Result.AllowedTokens, Length(Result.AllowedTokens) + 1);
      Result.AllowedTokens[High(Result.AllowedTokens)] := AContext.PublicTokenAt(T);
    end;
    if LWeight > 1 then
    begin
      SetLength(Result.Preferences, Length(Result.Preferences) + 1);
      Result.Preferences[High(Result.Preferences)] := MakeLayerTokenPreference(AContext.PublicTokenAt(T), LWeight);
    end;
  end;
  if Result.HasDomain and (Length(Result.AllowedTokens) = 0) then
    raise EAudio.Create('Pitch bounds leave no supported musical context');
end;

function CompileInstrumentalScopedControls(const AConfig: TWfcMusicVoicesGraphConfig;
  const ARoleNames: TLayerNames; const AContext: TWfcSequenceModel;
  const AStartTick, AEndTick: Int64; const ATicksPerQuarter, AStepTicks,
  ATonic, ATonicBias: Integer; const AParts: TMusicalPartControls;
  const AOrigin: String; const AProgress: TWorkProgressCallback): TInstrumentalProviderPolicies;
var LCompiled: TInstrumentalGraphControls; LContext: TInstrumentalContextControls;
  P: Integer; LKey: String; LAllowed: TWfcModelTokens; LPreferences: TLayerTokenPreferences;
  procedure Add(const AKey: String; const AHasDomain: Boolean;
    const ATokens: TWfcModelTokens; const APreferences: TLayerTokenPreferences);
  var N: Integer;
  begin
    if not AHasDomain and (Length(APreferences) = 0) then Exit;
    N := Length(Result); SetLength(Result, N + 1); Result[N].Key := AKey;
    SetLength(Result[N].Scopes, 1);
    with Result[N].Scopes[0] do
    begin
      StartTick := AStartTick; EndTick := AEndTick;
      TicksPerQuarter := ATicksPerQuarter; StepTicks := AStepTicks; Origin := AOrigin;
      HasDomain := AHasDomain; AllowedTokens := Copy(ATokens); Preferences := Copy(APreferences);
    end;
  end;
begin
  Result := nil;
  if Length(ARoleNames) <> Length(AConfig.Voices) then
    raise EAudio.Create('Scoped controls require the actual role order');
  LCompiled := CompileInstrumentalControls(AConfig, 1, ATonic, ATonicBias, AParts, nil, AProgress);
  for P := 0 to Length(ARoleNames) + 1 do
  begin
    LKey := 'harmony';
    if P = 1 then LKey := 'rhythm';
    if P >= 2 then LKey := ARoleNames[P - 2];
    LAllowed := nil; LPreferences := nil;
    if (P < Length(LCompiled.Masks)) and (Length(LCompiled.Masks[P]) > 0) then
      LAllowed := LCompiled.Masks[P][0].AllowedTokens;
    if P < Length(LCompiled.Preferences) then LPreferences := LCompiled.Preferences[P];
    Add(LKey, Length(LAllowed) > 0, LAllowed, LPreferences);
  end;
  LContext := ProjectInstrumentalContextControls(AContext, Length(ARoleNames), LCompiled, AProgress);
  Add(MusicalContextPassName, LContext.HasDomain, LContext.AllowedTokens, LContext.Preferences);
end;

function ProjectPoliciesForChordRhythm(const APolicies: TInstrumentalProviderPolicies;
  const AOrigHarmony, AOrigContext, AQuotientHarmony, AQuotientAnchor: TWfcSequenceModel;
  const ARoleNames: TLayerNames;
  const AProgress: TWorkProgressCallback): TInstrumentalProviderPolicies;
var
  LRes: TInstrumentalProviderPolicies;
  LOrigCtxTok, LOrigHarmTok, LQuotHarmTok, LQuotAnchorTok: TWfcModelTokens;
  LOrigHarmSize: array of Integer;
  LAnchorHarm, LAnchorChord: TWfcModelTokens;
  LChoice: TStyleProviderChoice;
  LFrame: TWfcMusicEnsembleFrame;
  LChordStr, LPartTok, LTmpH, LTmpC: String;
  I, J, K, P, S, LHarmIdx, LChordIdx, LCtxIdx: Integer;
  LRemappedScopes: TInstrumentalControlScopes;
  LScope: TInstrumentalControlScope;
  LSubScopes: array[0..2] of TInstrumentalControlScope;
  LHasSub: array[0..2] of Boolean;
  LMatchedAny, LKeep: Boolean;
  LWeight, LSubWeight: Integer;
  function FindPolicy(const AKey: String): Integer;
  var Idx: Integer;
  begin
    for Idx := 0 to High(LRes) do
      if LRes[Idx].Key = AKey then Exit(Idx);
    Result := -1;
  end;
  function PrefWeight(const APrefs: TLayerTokenPreferences; const AToken: String): Integer;
  var Idx: Integer;
  begin
    for Idx := 0 to High(APrefs) do
      if APrefs[Idx].Token = AToken then Exit(APrefs[Idx].Multiplier);
    Result := 1;
  end;
  function RemapHarmAllowed(const AOrig: TWfcModelTokens): TWfcModelTokens;
  var QIdx, CIdx: Integer; QH: String; LFound: Boolean;
  begin
    Result := nil;
    for QIdx := 0 to AQuotientHarmony.PublicTokenCount - 1 do
    begin
      QH := AQuotientHarmony.PublicTokenAt(QIdx);
      LFound := Contains(AOrig, QH);
      if not LFound then
        for CIdx := 0 to High(LOrigCtxTok) do
          if (LQuotHarmTok[CIdx] = QH) and Contains(AOrig, LOrigHarmTok[CIdx]) then
          begin
            LFound := True;
            Break;
          end;
      if LFound then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := QH;
      end;
    end;
  end;
  function RemapHarmPrefs(const AOrig: TLayerTokenPreferences): TLayerTokenPreferences;
  var QIdx, CIdx, LBestSize, LBestWeight, LW: Integer; QH: String;
  begin
    Result := nil;
    if Length(AOrig) = 0 then Exit;
    for QIdx := 0 to AQuotientHarmony.PublicTokenCount - 1 do
    begin
      QH := AQuotientHarmony.PublicTokenAt(QIdx);
      if (AOrigHarmony <> nil) and (AOrigHarmony.FindPublicToken(QH) >= 0) then
        LW := PrefWeight(AOrig, QH)
      else
      begin
        LBestSize := High(Integer);
        LBestWeight := 1;
        for CIdx := 0 to High(LOrigCtxTok) do
          if (LQuotHarmTok[CIdx] = QH) and (LOrigHarmSize[CIdx] < LBestSize) then
          begin
            LBestSize := LOrigHarmSize[CIdx];
            LBestWeight := PrefWeight(AOrig, LOrigHarmTok[CIdx]);
          end;
        LW := LBestWeight;
      end;
      if LW > 1 then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := MakeLayerTokenPreference(QH, LW);
      end;
    end;
  end;
  function RemapCtxAllowed(const AOrig: TWfcModelTokens): TWfcModelTokens;
  var QIdx, CIdx: Integer; QA: String;
  begin
    Result := nil;
    for QIdx := 0 to AQuotientAnchor.PublicTokenCount - 1 do
    begin
      QA := AQuotientAnchor.PublicTokenAt(QIdx);
      if Contains(AOrig, QA) then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := QA;
        Continue;
      end;
      for CIdx := 0 to High(LOrigCtxTok) do
        if (LQuotAnchorTok[CIdx] = QA) and Contains(AOrig, LOrigCtxTok[CIdx]) then
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)] := QA;
          Break;
        end;
    end;
  end;
  function RemapCtxPrefs(const AOrig: TLayerTokenPreferences): TLayerTokenPreferences;
  var QIdx, CIdx, LW, LMaxW: Integer; QA: String;
  begin
    Result := nil;
    if Length(AOrig) = 0 then Exit;
    for QIdx := 0 to AQuotientAnchor.PublicTokenCount - 1 do
    begin
      QA := AQuotientAnchor.PublicTokenAt(QIdx);
      LMaxW := PrefWeight(AOrig, QA);
      for CIdx := 0 to High(LOrigCtxTok) do
        if LQuotAnchorTok[CIdx] = QA then
        begin
          LW := PrefWeight(AOrig, LOrigCtxTok[CIdx]);
          if LW > LMaxW then LMaxW := LW;
        end;
      if LMaxW > 1 then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := MakeLayerTokenPreference(QA, LMaxW);
      end;
    end;
  end;
  function MatchingScope(const APolicyIdx: Integer; const ARef: TInstrumentalControlScope;
    out AFound: TInstrumentalControlScope): Boolean;
  var Idx: Integer;
  begin
    Result := False;
    if APolicyIdx < 0 then Exit;
    for Idx := 0 to High(LRes[APolicyIdx].Scopes) do
      if (LRes[APolicyIdx].Scopes[Idx].StartTick = ARef.StartTick) and
        (LRes[APolicyIdx].Scopes[Idx].EndTick = ARef.EndTick) and
        (LRes[APolicyIdx].Scopes[Idx].Origin = ARef.Origin) then
      begin
        AFound := LRes[APolicyIdx].Scopes[Idx];
        Exit(True);
      end;
  end;
begin
  LRes := CopyInstrumentalPolicies(APolicies);
  if (Length(LRes) = 0) or (AOrigContext = nil) or
    (AQuotientHarmony = nil) or (AQuotientAnchor = nil) then
  begin
    Result := LRes;
    Exit;
  end;
  SetLength(LAnchorHarm, AQuotientAnchor.PublicTokenCount);
  SetLength(LAnchorChord, AQuotientAnchor.PublicTokenCount);
  for I := 0 to AQuotientAnchor.PublicTokenCount - 1 do
  begin
    if not SplitChordRhythmAnchorToken(AQuotientAnchor.PublicTokenAt(I),
      LTmpH, LTmpC) then
      raise EAudio.Create('Invalid quotient anchor token during policy projection');
    LAnchorHarm[I] := LTmpH;
    LAnchorChord[I] := LTmpC;
  end;
  SetLength(LOrigCtxTok, AOrigContext.PublicTokenCount);
  SetLength(LOrigHarmTok, AOrigContext.PublicTokenCount);
  SetLength(LOrigHarmSize, AOrigContext.PublicTokenCount);
  SetLength(LQuotHarmTok, AOrigContext.PublicTokenCount);
  SetLength(LQuotAnchorTok, AOrigContext.PublicTokenCount);
  for I := 0 to AOrigContext.PublicTokenCount - 1 do
  begin
    if (I mod 32) = 0 then
      ReportWork(AProgress, 'musical_policy_quotient', wuItems, I, AOrigContext.PublicTokenCount);
    LOrigCtxTok[I] := AOrigContext.PublicTokenAt(I);
    LChoice := DecodeStyleProviderChoice(spvMusicalContext, LOrigCtxTok[I]);
    LOrigHarmTok[I] := EncodeWfcMusicPitchClassSet(LChoice.Harmony);
    LOrigHarmSize[I] := Length(LChoice.Harmony.PitchClasses);
    SetLength(LFrame.Voices, 1);
    LFrame.Voices[0] := LChoice.Context.Frame.Voices[1];
    LChordStr := EncodeWfcMusicEnsembleFrame(LFrame);
    for J := 0 to AQuotientAnchor.PublicTokenCount - 1 do
      if LAnchorChord[J] = LChordStr then
      begin
        LQuotHarmTok[I] := LAnchorHarm[J];
        LQuotAnchorTok[I] := AQuotientAnchor.PublicTokenAt(J);
        Break;
      end;
  end;
  LHarmIdx := FindPolicy('harmony');
  if LHarmIdx >= 0 then
  begin
    for I := 0 to High(LRes[LHarmIdx].Constraints) do
      LRes[LHarmIdx].Constraints[I].AllowedTokens :=
        RemapHarmAllowed(LRes[LHarmIdx].Constraints[I].AllowedTokens);
    LRes[LHarmIdx].Preferences := RemapHarmPrefs(LRes[LHarmIdx].Preferences);
    LRemappedScopes := nil;
    for S := 0 to High(LRes[LHarmIdx].Scopes) do
    begin
      LScope := LRes[LHarmIdx].Scopes[S];
      if LScope.HasDomain then
        LScope.AllowedTokens := RemapHarmAllowed(LScope.AllowedTokens);
      LScope.Preferences := RemapHarmPrefs(LScope.Preferences);
      if LScope.HasDomain or (Length(LScope.Preferences) > 0) then
      begin
        SetLength(LRemappedScopes, Length(LRemappedScopes) + 1);
        LRemappedScopes[High(LRemappedScopes)] := LScope;
      end;
    end;
    LRes[LHarmIdx].Scopes := LRemappedScopes;
  end;
  LChordIdx := -1;
  if Length(ARoleNames) >= 2 then
    LChordIdx := FindPolicy(ARoleNames[1]);
  LCtxIdx := FindPolicy(MusicalContextPassName);
  if LCtxIdx >= 0 then
  begin
    for I := 0 to High(LRes[LCtxIdx].Constraints) do
      LRes[LCtxIdx].Constraints[I].AllowedTokens :=
        RemapCtxAllowed(LRes[LCtxIdx].Constraints[I].AllowedTokens);
    LRes[LCtxIdx].Preferences := RemapCtxPrefs(LRes[LCtxIdx].Preferences);
    LRemappedScopes := nil;
    for S := 0 to High(LRes[LCtxIdx].Scopes) do
    begin
      LScope := LRes[LCtxIdx].Scopes[S];
      LHasSub[0] := MatchingScope(LHarmIdx, LScope, LSubScopes[0]);
      LHasSub[1] := False;
      LHasSub[2] := MatchingScope(LChordIdx, LScope, LSubScopes[2]);
      LMatchedAny := LHasSub[0] or LHasSub[2];
      if LMatchedAny then
      begin
        LScope.HasDomain := (LHasSub[0] and LSubScopes[0].HasDomain) or
          (LHasSub[2] and LSubScopes[2].HasDomain);
        LScope.AllowedTokens := nil;
        LScope.Preferences := nil;
        for J := 0 to AQuotientAnchor.PublicTokenCount - 1 do
        begin
          LKeep := True;
          LWeight := 1;
          for K := 0 to 2 do
          begin
            if not LHasSub[K] then Continue;
            if K = 0 then LPartTok := LAnchorHarm[J]
            else LPartTok := LAnchorChord[J];
            if LSubScopes[K].HasDomain then
              LKeep := LKeep and Contains(LSubScopes[K].AllowedTokens, LPartTok);
            LSubWeight := PrefWeight(LSubScopes[K].Preferences, LPartTok);
            if LSubWeight > 1 then
            begin
              if LWeight <= MaximumLayerPreferenceMultiplier div LSubWeight then
                LWeight := LWeight * LSubWeight
              else
                LWeight := MaximumLayerPreferenceMultiplier;
            end;
          end;
          if LScope.HasDomain and LKeep then
          begin
            SetLength(LScope.AllowedTokens, Length(LScope.AllowedTokens) + 1);
            LScope.AllowedTokens[High(LScope.AllowedTokens)] := AQuotientAnchor.PublicTokenAt(J);
          end;
          if LWeight > 1 then
          begin
            SetLength(LScope.Preferences, Length(LScope.Preferences) + 1);
            LScope.Preferences[High(LScope.Preferences)] :=
              MakeLayerTokenPreference(AQuotientAnchor.PublicTokenAt(J), LWeight);
          end;
        end;
      end
      else
      begin
        if LScope.HasDomain then
          LScope.AllowedTokens := RemapCtxAllowed(LScope.AllowedTokens);
        LScope.Preferences := RemapCtxPrefs(LScope.Preferences);
      end;
      if LScope.HasDomain or (Length(LScope.Preferences) > 0) then
      begin
        SetLength(LRemappedScopes, Length(LRemappedScopes) + 1);
        LRemappedScopes[High(LRemappedScopes)] := LScope;
      end;
    end;
    LRes[LCtxIdx].Scopes := LRemappedScopes;
  end;
  // Remove any provider entry whose scopes, constraints and preferences all became empty
  P := 0;
  for I := 0 to High(LRes) do
    if (Length(LRes[I].Constraints) > 0) or (Length(LRes[I].Preferences) > 0) or
      (Length(LRes[I].Scopes) > 0) then
    begin
      if P <> I then LRes[P] := LRes[I];
      Inc(P);
    end;
  SetLength(LRes, P);
  Result := LRes;
end;

end.
