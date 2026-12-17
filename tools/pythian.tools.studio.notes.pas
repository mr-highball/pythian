(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.notes;

{$mode delphi}
{$H+}

interface

uses Classes, fpjson, pythian.progress, pythian.wfc.semantic.style,
  pythian.tools.studio.inpaint;

{ native metadata/I/O adapter only. The caller has verified the parent
  plan and opened its exact journal through OpenStudioDecisionJournal. Primary
  codecs, graph editing and decision writer own musical behavior and continuity.
  Borrows metadata/input; returns an owned receipt/report after full success. }
function EditStudioRetainedNotes(const ACatalogRoot, AJobId: String;
  const AMeta, AEdit: TJSONObject; const ASource: TStream;
  const AProgress: TWorkProgressCallback; out ASpans: TStudioFrameSpans;
  const AStyle: TSemanticStyle = nil): TJSONObject;

implementation

uses Types, SysUtils, Math, pythian.audio, pythian.music.decisions,
  pythian.music.directions,
  pythian.wfc.layers, pythian.wfc.percussion, pythian.wfc.instrumental.edit,
  pythian.wfc.instrumental.edit.stream,
  pythian.wfc.instrumental.policy,
  pythian.wfc.instrumental.controls,
  pythian.wfc.musical.context,
  pythian.wfc.graph.inspect,
  pythian.tools.studio.jobs, pythian.tools.studio.decisions,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.instrumental.config,
  pythian.tools.studio.instrumental.settings,
  wfc_model, wfc_sequence, wfc_sequence_text, wfc_sequence_graph,
  wfc_music, wfc_music_sequence, wfc_music_ensemble, wfc_music_voices_graph, wfc_music_ensemble_graph;

type
  TStoredMusicalModels = class
  public
    Models: array of TWfcSequenceModel;
    ModelLabels: TLayerNames;
    Config: TWfcMusicVoicesGraphConfig;
    Names: TLayerNames;
    Drums: TPercussionDefinitions;
    Context: TWfcSequenceModel;
    OwnedHarmony: TWfcSequenceModel;
    OwnedAnchor: TWfcSequenceModel;
    IsChordRhythm: Boolean;
    constructor Create(const AMeta: TJSONObject; const AProgress: TWorkProgressCallback);
    destructor Destroy; override;
  end;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

constructor TStoredMusicalModels.Create(const AMeta: TJSONObject;
  const AProgress: TWorkProgressCallback);
var
  I: Integer;
  J: Integer;
  K: Integer;
  LRole: TJSONObject;
  LConfig: TJSONObject;
  LPair: TJSONObject;
  LRow: TJSONObject;
  LModelText: String;
  LLabels: array[0..8] of String;
  LHasContext: Boolean;
  LModelIndex, LModelCount: Integer;
begin
  inherited Create;
  LHasContext := AMeta.Strings['context_binding'] <> 'none';
  LModelCount := 8 + Ord(LHasContext);
  Need((AMeta.Arrays['roles'].Count = 3) and (AMeta.Arrays['percussion'].Count = 3) and
    (AMeta.Arrays['models'].Count = LModelCount) and
    (AMeta.Arrays['model_labels'].Count = LModelCount) and
    ((AMeta.Strings['context_binding'] = 'all_roles') or
     (AMeta.Strings['context_binding'] = 'chord_rhythm') or not LHasContext),
    'Saved musical graph layout is unsupported');
  SetLength(Models, 9);
  SetLength(ModelLabels, 9);
  SetLength(Names, 3);
  SetLength(Config.Voices, 3);
  SetLength(Drums, 3);
  LLabels[0] := 'harmony';
  LLabels[1] := 'rhythm';
  LLabels[5] := 'musical-context';
  for I := 0 to 2 do
  begin
    LRole := AMeta.Arrays['roles'].Objects[I];
    Names[I] := LRole.Strings['name'];
    LLabels[I + 2] := 'voice:' + Names[I];
    LLabels[I + 6] := 'percussion:' + AMeta.Arrays['percussion'].Objects[I].Strings['name'];
    Config.Voices[I].MinPitch := LRole.Integers['minimum_pitch'];
    Config.Voices[I].MaxPitch := LRole.Integers['maximum_pitch'];
  end;
  for I := 0 to 8 do ModelLabels[I] := LLabels[I];
  LModelText := '';
  for I := 0 to LModelCount - 1 do
  begin
    LModelIndex := I;
    if not LHasContext and (I >= 5) then Inc(LModelIndex);
    Need(AMeta.Arrays['model_labels'].Strings[I] = LLabels[LModelIndex],
      'Saved musical model order differs from its role metadata');
    LModelText := LModelText + IntToStr(Length(AMeta.Arrays['models'].Strings[I])) +
      ':' + AMeta.Arrays['models'].Strings[I];
    ReportWork(AProgress, 'instrumental_edit_models', wuItems, I, LModelCount);
    Models[LModelIndex] := DecodeWfcSequenceText(AMeta.Arrays['models'].Strings[I]);
  end;
  Need(StudioTextHash(LModelText) = AMeta.Strings['model_sha256'],
    'Saved model text differs from its accepted identity');
  Config.HarmonyModel := Models[0];
  Config.RhythmModel := Models[1];
  Context := Models[5];
  LConfig := AMeta.Objects['musical_config'];
  Config.StepsPerOctave := LConfig.Integers['steps_per_octave'];
  Need(LConfig.Integers['harmony_mode'] in [0, 1], 'Saved harmony mode is unsupported');
  Config.HarmonyMode := TWfcMusicEnsembleHarmonyMode(LConfig.Integers['harmony_mode']);
  IsChordRhythm := AMeta.Strings['context_binding'] = 'chord_rhythm';
  if IsChordRhythm then
  begin
    BuildChordRhythmQuotientModels(Models[5], OwnedHarmony, OwnedAnchor, AProgress);
    Config.HarmonyModel := OwnedHarmony;
    Config.HarmonyMode := wmehmAllowed;
    Context := OwnedAnchor;
  end;
  SetLength(Config.PairConstraints, LConfig.Arrays['voice_pairs'].Count);
  for I := 0 to High(Config.PairConstraints) do
  begin
    LPair := LConfig.Arrays['voice_pairs'].Objects[I];
    Config.PairConstraints[I].LowerVoice := LPair.Integers['lower'];
    Config.PairConstraints[I].UpperVoice := LPair.Integers['upper'];
    Config.PairConstraints[I].MinGap := LPair.Integers['min_gap'];
    Config.PairConstraints[I].MaxGap := LPair.Integers['max_gap'];
    Need(LPair.Integers['rest_policy'] in [0, 1], 'Saved rest policy is unsupported');
    Config.PairConstraints[I].RestPolicy := TWfcMusicVoicePairRestPolicy(LPair.Integers['rest_policy']);
  end;
  for I := 0 to 2 do
  begin
    Config.Voices[I].Model := Models[I + 2];
    LRow := AMeta.Arrays['percussion'].Objects[I];
    Drums[I].Name := LRow.Strings['name'];
    Drums[I].Origin := AMeta.Strings['material_origin'];
    Drums[I].Model := Models[I + 6];
    Drums[I].Settings := DecodeStudioPercussionSettings(LRow, StudioInstrumentalRate);
    Drums[I].OutputBus := LRow.Integers['output_bus'];
    Drums[I].Enabled := LRow.Booleans['enabled'];
    Drums[I].HitWeight := LRow.Integers['hit_weight'];
    SetLength(Drums[I].AllowedHitRhythms, LRow.Arrays['allowed_hit_rhythms'].Count);
    for J := 0 to High(Drums[I].AllowedHitRhythms) do
      Drums[I].AllowedHitRhythms[J] := LRow.Arrays['allowed_hit_rhythms'].Strings[J];
    SetLength(Drums[I].Constraints, LRow.Arrays['constraints'].Count);
    for J := 0 to High(Drums[I].Constraints) do
    begin
      Drums[I].Constraints[J].Position := LRow.Arrays['constraints'].Objects[J].Integers['position'];
      SetLength(Drums[I].Constraints[J].AllowedTokens,
        LRow.Arrays['constraints'].Objects[J].Arrays['allowed_tokens'].Count);
      for K := 0 to High(Drums[I].Constraints[J].AllowedTokens) do
        Drums[I].Constraints[J].AllowedTokens[K] :=
          LRow.Arrays['constraints'].Objects[J].Arrays['allowed_tokens'].Strings[K];
    end;
  end;
  ValidateWfcMusicVoicesGraphConfig(Config);
end;

destructor TStoredMusicalModels.Destroy;
var
  I: Integer;
begin
  OwnedAnchor.Free;
  OwnedHarmony.Free;
  for I := 0 to High(Models) do
    Models[I].Free;
  inherited Destroy;
end;

function EditStudioRetainedNotes(const ACatalogRoot, AJobId: String;
  const AMeta, AEdit: TJSONObject; const ASource: TStream;
  const AProgress: TWorkProgressCallback; out ASpans: TStudioFrameSpans;
  const AStyle: TSemanticStyle): TJSONObject;
var
  LModels: TStoredMusicalModels;
  LReader: TMusicDecisionReader;
  LWriter: TStudioDecisionWriter;
  LAfter: TMusicDecisionChunk;
  LEditor: TInstrumentalPassageStream;
  LEdit: TInstrumentalPassageEdit;
  LSupplied: TStudioPassageEdit;
  LReport: TInstrumentalPassageReport;
  LReportJson: TJSONObject;
  LResult: TJSONObject;
  LPasses: TStringList;
  LChanged: Int64;
  LDeclaredCells: Int64;
  LActualStart: Int64;
  LActualEnd: Int64;
  LPolicies, LCompiledPolicies: TInstrumentalProviderPolicies;
  LDefinition: TSemanticStyleDefinition;
  LWfcScript: TWfcEditScript;
  LWfcEval: TWfcEditEvaluation;
  LWfcErr: String;
  LHasWfcDirectives, LWfcEditHarm, LWfcEditRhy: Boolean;
  LWfcStartCell, LWfcEndCell, LScanCells, LCap, LP, LMIdx, LCellPos, LSpanIdx, LLastWindowLim, LMaxWinCells: Integer;
  LWfcParts: array[0..5] of Boolean;
  LScanToks: TWfcCellTokenMatrix;
  LScanStates: TWfcCellStateMatrix;
  LScanStartFrames, LScanFrameCounts: array of Int64;
  LScanFramePos: Int64;
  LScanChunk: TMusicDecisionChunk;
  LScanReader: TMusicDecisionReader;
  LSavedStreamPos: Int64;
  LWfcTrailObj, LWfcConflictObj: TJSONObject;
  LSectionsArr: TJSONArray;
  LPassEdit: TInstrumentalPassageEdit;
  LPassSrc: TStream;
  LTempPrev, LTempNext: TMemoryStream;
  LTempWriter: TMusicDecisionWriter;
  LSpanStartF, LSpanEndF: Int64;
  LAnySpanPart: Boolean;
  I, LRole, LTokIdx, LFitNonRest, LStep, LOldMin, LOldMax: Integer;
  LBoundsRelaxed, LTokenFits, LSkipCellSolve: Boolean;
  LFrameCheck: TWfcMusicEnsembleFrame;
  LToneCheck: TWfcMusicTone;
  LRelaxedNotes: TJSONArray;
  LRelSpanRep: TResolvedRelationshipSpansReport;
  procedure Reject(const ADetail, AMessage: String);
  var
    LFailure: TJSONObject;
  begin
    LFailure := TJSONObject.Create(['first_cell', LEditor.Position,
      'group', LReport.Group, 'detail', ADetail]);
    try
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'note-conflict.json', LFailure);
    finally
      LFailure.Free;
    end;
    raise EAudio.Create(AMessage);
  end;
begin
  Result := nil;
  ASpans := nil;
  LModels := nil;
  LReader := nil;
  LEditor := nil;
  LWriter := nil;
  LWfcTrailObj := nil;
  LWfcConflictObj := nil;
  LRelaxedNotes := nil;
  LTempPrev := nil;
  LTempNext := nil;
  LTempWriter := nil;
  LLastWindowLim := 0;
  LMaxWinCells := 0;
  LHasWfcDirectives := False;
  LSkipCellSolve := False;
  LWfcScript := Default(TWfcEditScript);
  LWfcEval := Default(TWfcEditEvaluation);
  LResult := TJSONObject.Create;
  LPasses := TStringList.Create;
  try
    LSupplied := DecodeStudioPassageEdit(AEdit, AMeta.Objects['decisions'].Int64s['music_frames']);
    LEdit := Default(TInstrumentalPassageEdit);
    LEdit.StartFrame := LSupplied.StartFrame;
    LEdit.EndFrame := LSupplied.EndFrame;
    LEdit.Parts := LSupplied.Parts;
    LEdit.Harmony := LSupplied.Harmony;
    LEdit.Rhythm := LSupplied.Rhythm;
    LEdit.Tonic := LSupplied.Tonic;
    LEdit.TonicBias := LSupplied.TonicBias;
    LEdit.Controls := LSupplied.Controls;
    LEdit.Seed := LSupplied.Seed;
    LEdit.MaxBacktracks := 256;
    LEdit.MaxPassBacktracks := 16;
    LModels := TStoredMusicalModels.Create(AMeta, AProgress);
    LHasWfcDirectives := (AEdit.Find('wfc_script') <> nil) or (AEdit.Find('wfc_directives') <> nil);
    if LHasWfcDirectives then
    begin
      LSectionsArr := nil;
      if (AMeta.Find('composition_sections') <> nil) and
         (AMeta.Find('composition_sections').JSONType = jtArray) then
        LSectionsArr := AMeta.Arrays['composition_sections'];
      Need(DecodeWfcEditScriptJSON(AEdit, LSectionsArr, LWfcScript, LWfcErr), LWfcErr);
    end;
    { [v56 OBS-CW-09] State-coverage guard for narrow part_pitch_ranges:
      if an armed melodic role's requested pitch window leaves fewer than 3
      non-rest learned voice tokens, gently widen the bounds outward (up to
      +/-6 semitones) so WFC never starves the passage into silence!
      Skip automatic widening when explicit WFC direction directives govern bounds. }
    LBoundsRelaxed := False;
    LRelaxedNotes := TJSONArray.Create;
    try
      if not LHasWfcDirectives then
      for LRole := 0 to Min(2, High(LEdit.Controls)) do
      begin
        if (LRole > High(LEdit.Parts)) or (not LEdit.Parts[LRole]) then Continue;
        if (LEdit.Controls[LRole].MinimumPitch = 0) and (LEdit.Controls[LRole].MaximumPitch = 127) then Continue;
        if (LRole > High(LModels.Config.Voices)) or (LModels.Config.Voices[LRole].Model = nil) then Continue;
        LOldMin := LEdit.Controls[LRole].MinimumPitch;
        LOldMax := LEdit.Controls[LRole].MaximumPitch;
        for LStep := 0 to 6 do
        begin
          LFitNonRest := 0;
          for LTokIdx := 0 to LModels.Config.Voices[LRole].Model.PublicTokenCount - 1 do
          begin
            LFrameCheck := DecodeWfcMusicEnsembleFrame(LModels.Config.Voices[LRole].Model.PublicTokenAt(LTokIdx));
            if (Length(LFrameCheck.Voices) <> 1) or (LFrameCheck.Voices[0].Action = wmcaRest) or
               (Length(LFrameCheck.Voices[0].Tones) = 0) then Continue;
            LTokenFits := True;
            for LToneCheck in LFrameCheck.Voices[0].Tones do
              if (LToneCheck.Pitch < LEdit.Controls[LRole].MinimumPitch) or
                 (LToneCheck.Pitch > LEdit.Controls[LRole].MaximumPitch) then
              begin
                LTokenFits := False;
                Break;
              end;
            if LTokenFits then Inc(LFitNonRest);
            if LFitNonRest >= 3 then Break;
          end;
          if LFitNonRest >= 3 then Break;
          if LStep < 6 then
          begin
            if LEdit.Controls[LRole].MinimumPitch > 0 then
              Dec(LEdit.Controls[LRole].MinimumPitch);
            if LEdit.Controls[LRole].MaximumPitch < 127 then
              Inc(LEdit.Controls[LRole].MaximumPitch);
          end;
        end;
        if (LEdit.Controls[LRole].MinimumPitch <> LOldMin) or
           (LEdit.Controls[LRole].MaximumPitch <> LOldMax) then
        begin
          LBoundsRelaxed := True;
          LRelaxedNotes.Add(Format('%s:%d..%d->%d..%d',
            [LModels.Names[LRole], LOldMin, LOldMax,
             LEdit.Controls[LRole].MinimumPitch, LEdit.Controls[LRole].MaximumPitch]));
        end;
      end;
    except
      LRelaxedNotes.Free;
      raise;
    end;
    if AStyle <> nil then
    begin
      LDefinition := AStyle.CopyDefinition(AProgress);
      Need(Length(LDefinition.Providers) = AMeta.Arrays['models'].Count,
        'Saved style policy model inventory differs from the retained score');
      for I := 0 to High(LDefinition.Providers) do
        Need(LDefinition.Providers[I].ModelText = AMeta.Arrays['models'].Strings[I],
          'Saved style policy models differ from the retained score');
      LPolicies := SemanticStylePolicies(LDefinition);
    end;
    LDeclaredCells := AMeta.Objects['decisions'].Int64s['cells'];
    if LDeclaredCells <= 0 then
      LDeclaredCells := AMeta.Int64s['total_cells'];
    if LHasWfcDirectives then
    begin
      LSavedStreamPos := ASource.Position;
      SetLength(LScanToks, Length(LModels.Models));
      SetLength(LScanStates, Length(LModels.Models));
      LCap := Max(64, Min(4096, Integer(LDeclaredCells)));
      SetLength(LScanStartFrames, LCap);
      SetLength(LScanFrameCounts, LCap);
      for I := 0 to High(LModels.Models) do
      begin
        SetLength(LScanToks[I], LCap);
        SetLength(LScanStates[I], LCap);
        for LP := 0 to LCap - 1 do LScanStates[I][LP] := -1;
      end;
      LScanCells := 0;
      LScanFramePos := 0;
      LScanReader := TMusicDecisionReader.Create(ASource);
      try
        while LScanReader.TryNext(LScanChunk) do
        begin
          for LCellPos := 0 to High(LScanChunk.Cells) do
          begin
            if LScanCells >= 4096 then Break;
            if LScanCells >= LCap then
            begin
              LCap := Min(4096, LCap * 2);
              SetLength(LScanStartFrames, LCap);
              SetLength(LScanFrameCounts, LCap);
              for I := 0 to High(LModels.Models) do
              begin
                SetLength(LScanToks[I], LCap);
                SetLength(LScanStates[I], LCap);
              end;
            end;
            LScanStartFrames[LScanCells] := LScanFramePos;
            LScanFrameCounts[LScanCells] := LScanChunk.Cells[LCellPos].FrameCount;
            Inc(LScanFramePos, LScanChunk.Cells[LCellPos].FrameCount);
            for LP := 0 to High(LScanChunk.Providers) do
              for LMIdx := 0 to High(LModels.ModelLabels) do
                if LowerCase(CanonicalWfcPolicyProviderKey(String(LScanChunk.Providers[LP].Key))) =
                   LowerCase(CanonicalWfcPolicyProviderKey(LModels.ModelLabels[LMIdx])) then
                begin
                  if LCellPos <= High(LScanChunk.Providers[LP].Tokens) then
                    LScanToks[LMIdx][LScanCells] := UTF8String(String(LScanChunk.Providers[LP].Tokens[LCellPos]));
                  if LCellPos <= High(LScanChunk.Providers[LP].States) then
                    LScanStates[LMIdx][LScanCells] := LScanChunk.Providers[LP].States[LCellPos]
                  else
                    LScanStates[LMIdx][LScanCells] := -1;
                  Break;
                end;
            Inc(LScanCells);
          end;
          if LScanCells >= 4096 then Break;
        end;
      finally
        LScanReader.Free;
      end;
      ASource.Position := LSavedStreamPos;
      SetLength(LScanStartFrames, LScanCells);
      SetLength(LScanFrameCounts, LScanCells);
      for I := 0 to High(LModels.Models) do
      begin
        SetLength(LScanToks[I], LScanCells);
        SetLength(LScanStates[I], LScanCells);
      end;

      LRelSpanRep := ResolveRelationshipDirectiveSpansChecked(AMeta, LWfcScript,
        8, LScanCells, LModels.Models, LModels.ModelLabels, LScanStates);
      if Length(LRelSpanRep.HardFailures) > 0 then
        raise EAudio.Create(LRelSpanRep.HardFailures[0].Reason);

      LSkipCellSolve := True;
      for I := 0 to High(LWfcScript.Directives) do
        if LWfcScript.Directives[I].Kind <> wdkRelationAnswer then
        begin
          LSkipCellSolve := False;
          Break;
        end;

      if Length(LWfcScript.Directives) > 0 then
      begin
        LWfcEval := EvaluateWfcEditScript(LModels.Models, LModels.ModelLabels,
          LScanToks, LScanStates, 8, LScanCells, LWfcScript, LPolicies);
        if LWfcEval.ScopeError <> '' then
          raise EAudio.Create(LWfcEval.ScopeError);
        if LWfcEval.HasHardContradiction then
        begin
          LWfcConflictObj := EncodeWfcEditEvaluationJSON(LWfcEval, LWfcScript,
            LEdit.StartFrame, LEdit.EndFrame);
          try
            WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
              PathDelim + 'wfc-conflict.json', LWfcConflictObj);
          except
            { Preserve primary conflict error }
          end;
          FreeAndNil(LWfcConflictObj);
          if Length(LWfcEval.HardContradictions) > 0 then
            raise EAudio.Create('WFC constraint contradiction: ' + LWfcEval.HardContradictions[0].Reason)
          else
            raise EAudio.Create('WFC constraint contradiction leaves no valid solution');
        end;

        { Compile into a distinct output variable so inherited LPolicies are never cleared before copying. }
        LCompiledPolicies := nil;
        CompileWfcEditScriptToPolicies(LModels.Models, LModels.ModelLabels,
          AMeta.Integers['ticks_per_quarter'], AMeta.Integers['step_ticks'],
          8, Integer(LDeclaredCells), LWfcScript, LPolicies,
          LCompiledPolicies, LWfcStartCell, LWfcEndCell, LWfcParts, LWfcEditHarm, LWfcEditRhy);
        LPolicies := LCompiledPolicies;
        LWfcTrailObj := EncodeWfcEditEvaluationJSON(LWfcEval, LWfcScript,
          LEdit.StartFrame, LEdit.EndFrame);
      end;
    end;
    if LModels.IsChordRhythm and (Length(LPolicies) > 0) then
      LPolicies := ProjectPoliciesForChordRhythm(LPolicies, LModels.Models[0],
        LModels.Models[5], LModels.OwnedHarmony, LModels.OwnedAnchor,
        LModels.Names, AProgress);
    LWriter := TStudioDecisionWriter.Create(ACatalogRoot, AJobId);
    LPasses.Sorted := True;
    LPasses.Duplicates := dupIgnore;
    LChanged := 0;
    LActualStart := -1;
    LActualEnd := -1;

    if LHasWfcDirectives and LSkipCellSolve then
    begin
      { Relationship-only or no-op conditional script: preserve logical WFC stream
        intact; authoritative Phrase <-> Arrangement relationship edits execute in
        followup against phrase_graph, production_graph and performed_decisions. }
      LReader := TMusicDecisionReader.Create(ASource);
      while LReader.TryNext(LAfter) do
        LWriter.Append(LAfter);
      LResult.Add('decisions', LWriter.Finish(LReader.CellCount, LReader.FrameCount, AProgress));
    end
    else if LHasWfcDirectives and (Length(LWfcEval.ResolvedSpans) >= 1) then
    begin
      { Execute each elementary role-scoped WFC span sequentially so gap cells
        AND unarmed roles on adjacent/overlapping spans remain 100% untouched. }
      LPassSrc := ASource;
      SetLength(ASpans, Length(LWfcEval.ResolvedSpans));
      for LSpanIdx := 0 to High(LWfcEval.ResolvedSpans) do
      begin
        LSpanStartF := LScanStartFrames[LWfcEval.ResolvedSpans[LSpanIdx].StartCell];
        LSpanEndF := LScanStartFrames[LWfcEval.ResolvedSpans[LSpanIdx].EndCell] +
          LScanFrameCounts[LWfcEval.ResolvedSpans[LSpanIdx].EndCell];
        LPassEdit := LEdit;
        LPassEdit.StartFrame := LSpanStartF;
        LPassEdit.EndFrame := LSpanEndF;
        LPassEdit.Harmony := LWfcEval.ResolvedSpans[LSpanIdx].EditHarmony;
        LPassEdit.Rhythm := LWfcEval.ResolvedSpans[LSpanIdx].EditRhythm;
        if not LPassEdit.Harmony then LPassEdit.TonicBias := 0;
        SetLength(LPassEdit.Parts, Length(LEdit.Parts));
        LAnySpanPart := False;
        for I := 0 to High(LPassEdit.Parts) do
        begin
          LPassEdit.Parts[I] := (I <= 5) and
            ((LWfcEval.ResolvedSpans[LSpanIdx].PartMask and Byte(1 shl I)) <> 0);
          if LPassEdit.Parts[I] then LAnySpanPart := True;
        end;
        if Length(LPassEdit.Controls) > 0 then
        begin
          LPassEdit.Controls := Copy(LEdit.Controls);
          for I := 0 to High(LPassEdit.Controls) do
            if (I > High(LPassEdit.Parts)) or (not LPassEdit.Parts[I]) then
            begin
              LPassEdit.Controls[I].MinimumPitch := 0;
              LPassEdit.Controls[I].MaximumPitch := 127;
              LPassEdit.Controls[I].ActivityBias := 0;
            end;
        end;
        if (not LAnySpanPart) and (not LPassEdit.Harmony) and (not LPassEdit.Rhythm) then
        begin
          for I := 0 to High(LPassEdit.Parts) do LPassEdit.Parts[I] := LEdit.Parts[I];
        end;

        { Playback uses the worker's authoritative resolved span scope, even when
          a request omits per-span masks or carries only the combined union. }
        ASpans[LSpanIdx] := Default(TStudioFrameSpan);
        ASpans[LSpanIdx].StartFrame := LPassEdit.StartFrame;
        ASpans[LSpanIdx].EndFrame := LPassEdit.EndFrame;
        ASpans[LSpanIdx].EditHarmony := LPassEdit.Harmony;
        ASpans[LSpanIdx].EditRhythm := LPassEdit.Rhythm;
        for I := 0 to Min(High(LPassEdit.Parts), High(ASpans[LSpanIdx].Parts)) do
          ASpans[LSpanIdx].Parts[I] := LPassEdit.Parts[I];

        LReader := TMusicDecisionReader.Create(LPassSrc);
        LEditor := TInstrumentalPassageStream.Create(LModels.Config, LModels.Names,
          LModels.Drums, LModels.Context, LReader, LDeclaredCells, LPassEdit,
          MaximumMusicDecisionCells, LPolicies, AMeta.Integers['ticks_per_quarter'],
          AMeta.Integers['step_ticks']);
        if LSpanIdx < High(LWfcEval.ResolvedSpans) then
        begin
          LTempNext := TMemoryStream.Create;
          LTempWriter := TMusicDecisionWriter.Create(LTempNext);
        end;
        try
          while LEditor.TryNext(LAfter, LReport, nil) do
          begin
            Inc(LChanged, LReport.ChangedCells);
            if LReport.ActualEndFrame > LReport.ActualStartFrame then
            begin
              if LActualStart < 0 then LActualStart := LReport.ActualStartFrame;
              LActualEnd := LReport.ActualEndFrame;
            end;
            for I := 0 to High(LReport.ActivePasses) do LPasses.Add(LReport.ActivePasses[I]);
            if LTempWriter <> nil then LTempWriter.Append(LAfter)
            else LWriter.Append(LAfter);
            ReportWork(AProgress, 'instrumental_edit_progress', wuItems,
              Int64(LSpanIdx) * LDeclaredCells + LEditor.Position,
              Int64(Length(LWfcEval.ResolvedSpans)) * LDeclaredCells);
          end;
          if LEditor.State <> ipesCompleted then
            Reject(LReport.Detail,
              'Could not complete these changes with the current search. Try a shorter passage or more parts.');
          LLastWindowLim := LEditor.WindowLimit;
          LMaxWinCells := Max(LMaxWinCells, LEditor.MaximumWindowCells);
          Need((LReader.CellCount = AMeta.Objects['decisions'].Int64s['cells']) and
            (LReader.FrameCount = AMeta.Objects['decisions'].Int64s['music_frames']),
            'Saved musical decisions differ from their declared extent');
          if LTempWriter <> nil then
            LTempWriter.Seal;
        except
          on E: EAudio do
          begin
            if Pos('Pitch bounds leave role', E.Message) = 1 then
              Reject(E.Message, 'No learned notes fit that pitch range. Try a wider range.');
            raise;
          end;
        end;
        FreeAndNil(LTempWriter);
        FreeAndNil(LEditor);
        if LSpanIdx < High(LWfcEval.ResolvedSpans) then
        begin
          FreeAndNil(LReader);
          FreeAndNil(LTempPrev);
          LTempPrev := LTempNext;
          LTempNext := nil;
          LTempPrev.Position := 0;
          LPassSrc := LTempPrev;
        end;
      end;
      LResult.Add('decisions', LWriter.Finish(LReader.CellCount, LReader.FrameCount, AProgress));
    end
    else
    begin
      SetLength(ASpans, 1);
      ASpans[0] := Default(TStudioFrameSpan);
      ASpans[0].StartFrame := LEdit.StartFrame;
      ASpans[0].EndFrame := LEdit.EndFrame;
      ASpans[0].EditHarmony := LEdit.Harmony;
      ASpans[0].EditRhythm := LEdit.Rhythm;
      for I := 0 to Min(High(LEdit.Parts), High(ASpans[0].Parts)) do
        ASpans[0].Parts[I] := LEdit.Parts[I];
      LReader := TMusicDecisionReader.Create(ASource);
      LEditor := TInstrumentalPassageStream.Create(LModels.Config, LModels.Names,
        LModels.Drums, LModels.Context, LReader, LDeclaredCells, LEdit,
        MaximumMusicDecisionCells, LPolicies, AMeta.Integers['ticks_per_quarter'],
        AMeta.Integers['step_ticks']);
      try
        while LEditor.TryNext(LAfter, LReport, AProgress) do
        begin
          Inc(LChanged, LReport.ChangedCells);
          if LReport.ActualEndFrame > LReport.ActualStartFrame then
          begin
            if LActualStart < 0 then LActualStart := LReport.ActualStartFrame;
            LActualEnd := LReport.ActualEndFrame;
          end;
          for I := 0 to High(LReport.ActivePasses) do LPasses.Add(LReport.ActivePasses[I]);
          LWriter.Append(LAfter);
          ReportWork(AProgress, 'instrumental_edit_progress', wuItems,
            LEditor.Position, LDeclaredCells);
        end;
        if LEditor.State <> ipesCompleted then
          Reject(LReport.Detail,
            'Could not complete these changes with the current search. Try a shorter passage or more parts.');
      except
        on E: EAudio do
        begin
          if Pos('Pitch bounds leave role', E.Message) = 1 then
            Reject(E.Message, 'No learned notes fit that pitch range. Try a wider range.');
          raise;
        end;
      end;
      LLastWindowLim := LEditor.WindowLimit;
      LMaxWinCells := LEditor.MaximumWindowCells;
      Need((LReader.CellCount = AMeta.Objects['decisions'].Int64s['cells']) and
        (LReader.FrameCount = AMeta.Objects['decisions'].Int64s['music_frames']),
        'Saved musical decisions differ from their declared extent');
      LResult.Add('decisions', LWriter.Finish(LReader.CellCount, LReader.FrameCount, AProgress));
    end;
    LReportJson := TJSONObject.Create(['runtime_version', InstrumentalPassageEditVersion,
      'stream_version', InstrumentalPassageStreamVersion,
      'lookahead_cells', LLastWindowLim,
      'maximum_window_cells', LMaxWinCells,
      'changed_cells', LChanged,
      'requested_start_frame', LEdit.StartFrame, 'requested_end_frame', LEdit.EndFrame,
      'actual_start_frame', LActualStart, 'actual_end_frame', LActualEnd,
      'seam_policy', 'retain_outside_scope; prove_future_accompaniment; publish_prefix']);
    LResult.Add('edit_report', LReportJson);
    LReportJson.Add('active_passes', TJSONArray.Create);
    for I := 0 to LPasses.Count - 1 do
      LReportJson.Arrays['active_passes'].Add(LPasses[I]);
    if LBoundsRelaxed then
    begin
      LReportJson.Add('pitch_bounds_relaxed', True);
      LReportJson.Add('relaxed_pitch_ranges', LRelaxedNotes);
      LRelaxedNotes := nil;
    end
    else
      FreeAndNil(LRelaxedNotes);
    if LWfcTrailObj <> nil then
    begin
      LWfcTrailObj.Add('changed_cells', LChanged);
      LReportJson.Add('wfc_edit_trail', LWfcTrailObj);
      LWfcTrailObj := nil;
    end;
    ReportWork(AProgress, 'instrumental_edit_complete', wuItems, 1, 1);
    Result := LResult;
    LResult := nil;
  finally
    LTempWriter.Free;
    LTempNext.Free;
    LTempPrev.Free;
    LWfcConflictObj.Free;
    LWfcTrailObj.Free;
    LRelaxedNotes.Free;
    LPasses.Free;
    LResult.Free;
    LWriter.Free;
    LEditor.Free;
    LReader.Free;
    LModels.Free;
  end;
end;

end.
