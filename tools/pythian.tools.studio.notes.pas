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
unit pythian.tools.studio.notes;

{$mode delphi}
{$H+}

interface

uses Classes, fpjson, pythian.progress, pythian.wfc.semantic.style;

{ Big Boss: native metadata/I/O adapter only. The caller has verified the parent
  plan and opened its exact journal through OpenStudioDecisionJournal. Primary
  codecs, graph editing and decision writer own musical behavior and continuity.
  Borrows metadata/input; returns an owned receipt/report after full success. }
function EditStudioRetainedNotes(const ACatalogRoot, AJobId: String;
  const AMeta, AEdit: TJSONObject; const ASource: TStream;
  const AProgress: TWorkProgressCallback; const AStyle: TSemanticStyle = nil): TJSONObject;

implementation

uses SysUtils, Math, pythian.audio, pythian.music.decisions,
  pythian.wfc.layers, pythian.wfc.percussion, pythian.wfc.instrumental.edit,
  pythian.wfc.instrumental.edit.stream,
  pythian.wfc.instrumental.policy,
  pythian.wfc.instrumental.controls,
  pythian.wfc.musical.context,
  pythian.tools.studio.jobs, pythian.tools.studio.decisions,
  pythian.tools.studio.instrumental.config,
  pythian.tools.studio.instrumental.settings,
  wfc_sequence, wfc_sequence_text, wfc_sequence_graph,
  wfc_music, wfc_music_sequence, wfc_music_ensemble, wfc_music_voices_graph, wfc_music_ensemble_graph;

type
  TStoredMusicalModels = class
  public
    Models: array of TWfcSequenceModel;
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
  const AProgress: TWorkProgressCallback; const AStyle: TSemanticStyle): TJSONObject;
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
  LPolicies: TInstrumentalProviderPolicies;
  LDefinition: TSemanticStyleDefinition;
  I, LRole, LTokIdx, LFitNonRest, LStep, LOldMin, LOldMax: Integer;
  LBoundsRelaxed, LTokenFits: Boolean;
  LFrameCheck: TWfcMusicEnsembleFrame;
  LToneCheck: TWfcMusicTone;
  LRelaxedNotes: TJSONArray;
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
  LModels := nil;
  LReader := nil;
  LEditor := nil;
  LWriter := nil;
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
    { [v56 OBS-CW-09] State-coverage guard for narrow part_pitch_ranges:
      if an armed melodic role's requested pitch window leaves fewer than 3
      non-rest learned voice tokens, gently widen the bounds outward (up to
      +/-6 semitones) so WFC never starves the passage into silence! }
    LBoundsRelaxed := False;
    LRelaxedNotes := TJSONArray.Create;
    try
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
      if LModels.IsChordRhythm and (Length(LPolicies) > 0) then
        LPolicies := ProjectPoliciesForChordRhythm(LPolicies, LModels.Models[0],
          LModels.Models[5], LModels.OwnedHarmony, LModels.OwnedAnchor,
          LModels.Names, AProgress);
    end;
    LReader := TMusicDecisionReader.Create(ASource);
    LWriter := TStudioDecisionWriter.Create(ACatalogRoot, AJobId);
    LPasses.Sorted := True;
    LPasses.Duplicates := dupIgnore;
    LChanged := 0;
    LActualStart := -1;
    LActualEnd := -1;
    LDeclaredCells := AMeta.Objects['decisions'].Int64s['cells'];
    if LDeclaredCells <= 0 then
      LDeclaredCells := AMeta.Int64s['total_cells'];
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
    Need((LReader.CellCount = AMeta.Objects['decisions'].Int64s['cells']) and
      (LReader.FrameCount = AMeta.Objects['decisions'].Int64s['music_frames']),
      'Saved musical decisions differ from their declared extent');
    LResult.Add('decisions', LWriter.Finish(LReader.CellCount, LReader.FrameCount, AProgress));
    LReportJson := TJSONObject.Create(['runtime_version', InstrumentalPassageEditVersion,
      'stream_version', InstrumentalPassageStreamVersion,
      'lookahead_cells', LEditor.WindowLimit,
      'maximum_window_cells', LEditor.MaximumWindowCells,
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
    ReportWork(AProgress, 'instrumental_edit_complete', wuItems, 1, 1);
    Result := LResult;
    LResult := nil;
  finally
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
