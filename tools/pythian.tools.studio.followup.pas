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
unit pythian.tools.studio.followup;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.tools.studio.instrumental.publication;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;

implementation

uses Classes, SysUtils, pythian.audio, pythian.bus, pythian.time,
  pythian.instrument, pythian.instrument.recipe, pythian.percussion, pythian.music.sound,
  pythian.music.stream, pythian.music.replay,
  pythian.tools.studio.jobs, pythian.tools.studio.decisions, pythian.tools.studio.notes,
  pythian.tools.studio.instrumental.config, pythian.tools.studio.instrumental.output,
  pythian.tools.studio.sounds, pythian.tools.json,
  pythian.tools.studio.style.candidate, pythian.tools.studio.styles,
  pythian.wfc.semantic.style;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then raise EAudio.Create(AMessage);
end;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LParent, LRoot, LMeta, LSettings, LReplayMeta, LStored, LResult: TJSONObject;
  LParentResult, LRootResult, LDecisions, LRow: TJSONObject;
  LNoteChanges: TJSONObject;
  LResources: TJSONObject;
  LRecipeJSON: TJSONObject;
  LRecipeRows: TJSONArray;
  LActualRecipes: TInstrumentRecipes;
  LStyleCandidate: TJSONObject;
  LRetainedStyle: TSemanticStyle;
  LFile: TFileStream;
  LOutput: TStudioInstrumentalOutput;
  LReplay: TMusicDecisionReplay;
  LBindings: TInstrumentStreamBindings;
  LOptions: TInstrumentStreamOptions;
  LInstruments: array[0..2] of TRecipeInstrument;
  LDrums: array[0..2] of TPercussionInstrument;
  LSound: TMusicalSound;
  LDrumSettings: TPercussionSettings;
  LOverrideKit: TPercussionCharacter;
  LHasOverrideKit: Boolean;
  LKitKey: String;
  LMaster: TAudioSamples;
  LStems: TBusSampleBlocks;
  LRootId, LRootPlan, LPlanHash: String;
  LHasSound: Boolean;
  LNoteEdit: Boolean;
  LNotesChanged: Boolean;
  LReplayRate: Integer;
  I: Integer;
begin
  Result := nil;
  LParent := nil;
  LRoot := nil;
  LMeta := nil;
  LSettings := nil;
  LReplayMeta := nil;
  LStored := nil;
  LResult := nil;
  LNoteChanges := nil;
  LResources := nil;
  LFile := nil;
  LOutput := nil;
  LReplay := nil;
  LRetainedStyle := nil;
  FillChar(LInstruments, SizeOf(LInstruments), 0);
  FillChar(LDrums, SizeOf(LDrums), 0);
  try
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    LNoteEdit := ARequest.Strings['kind'] = 'instrumental_regenerate';
    LNotesChanged := False;
    LParent := ReadStudioInstrumentalParent(ACatalogRoot, ARequest);
    LParentResult := LParent.Objects['results'];
    LRootId := ARequest.Strings['replay_source_job_id'];
    LRootPlan := ARequest.Strings['replay_source_plan_sha256'];
    LRoot := ReadStudioJob(ACatalogRoot, LRootId);
    Need(((LRoot.Strings['kind'] = 'instrumental_generate') or
      (LRoot.Strings['kind'] = 'instrumental_style') or
      (LRoot.Strings['kind'] = 'instrumental_regenerate')) and
      (LRoot.Strings['status'] = 'completed'), 'Saved note source is unavailable');
    LRootResult := LRoot.Objects['results'];
    Need((LRootResult.Strings['plan_sha256'] = LRootPlan) and
      (LRootResult.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved notes differ from the previous track');
    LMeta := ReadStudioJSON(StudioJobDirectory(ACatalogRoot, LRootId) +
      PathDelim + 'instrumental-stream-completed.json');
    Need((LMeta.Strings['format'] = 'pythian.studio.instrumental.stream.v1') and
      (StudioTextHash(LMeta.AsJSON) = LRootPlan), 'Saved musical plan differs from its completed track');
    Need((LMeta.Arrays['roles'].Count = 3) and (LMeta.Arrays['percussion'].Count = 3),
      'This editor requires the three pitched parts and three drum parts');
    Need((LMeta.Strings['model_sha256'] = LParentResult.Strings['model_sha256']) and
      (LMeta.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved model or notes differ from the previous track');
    { Saved decision journals store exact per-cell FrameCount at the parent job's
      sample rate. Replay and edit at the parent's recorded clock (48 kHz for new
      jobs, 24 kHz for legacy jobs) so tempo and pitch stay 1:1 exact. }
    LReplayRate := LParentResult.Arrays['outputs'].Objects[0].Integers['sample_rate'];
    Need(IsSupportedStudioInstrumentalRate(LReplayRate),
      'Saved track sample clock is unsupported');
    LSettings := StudioFollowupSoundSettings(LParentResult.Objects['settings'],
      ARequest, LReplayRate);
    LDecisions := LParentResult.Objects['decisions'];
    AdmitStudioInstrumentalOutputFrames(ACatalogRoot, LDecisions.Int64s['music_frames'],
      StudioSoundTailFrames(LSettings, LReplayRate), LReplayRate);
    LFile := OpenStudioDecisionJournal(ACatalogRoot, LDecisions, AProgress);
    ReportWork(AProgress, 'instrumental_plan_begin', wuItems, 0, 1);
    if LNoteEdit then
    begin
      if (LParentResult.Find('style_candidate') <> nil) and
        (LParentResult.Objects['style_candidate'].Get('status', '') = 'ready') then
        LRetainedStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
          LParentResult.Objects['style_candidate'].Strings['sha256'], AProgress), nil, nil, AProgress);
      LNoteChanges := EditStudioRetainedNotes(ACatalogRoot, AJobId, LMeta,
        ARequest.Objects['note_edit'], LFile, AProgress, LRetainedStyle);
      FreeAndNil(LFile);
      LDecisions := LNoteChanges.Objects['decisions'];
      LFile := OpenStudioDecisionJournal(ACatalogRoot, LDecisions, AProgress);
      LNotesChanged := LNoteChanges.Objects['edit_report'].Int64s['changed_cells'] > 0;
      LMeta.Delete('decisions');
      LMeta.Add('decisions', LDecisions.Clone);
      LMeta.Delete('settings');
      LMeta.Add('settings', LSettings.Clone);
      LMeta.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
      LMeta.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
      LMeta.Booleans['learning_performed'] := False;
      LMeta.Delete('note_edit');
      LMeta.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      LMeta.Delete('edit_report');
      LMeta.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);
    end;
    LSound := Default(TMusicalSound);
    LHasSound := LMeta.Find('applied_sound') <> nil;
    if LHasSound then
    begin
      LSound.CutoffHz := LMeta.Objects['applied_sound'].Integers['cutoff_hz'];
      LSound.SustainPercent := LMeta.Objects['applied_sound'].Integers['sustain_percent'];
    end;
    LHasOverrideKit := False;
    LOverrideKit := pcStandard;
    if (ARequest.Find('percussion_kit') <> nil) and (ARequest.Find('percussion_kit').JSONType = jtString) then
    begin
      LKitKey := LowerCase(Trim(ARequest.Strings['percussion_kit']));
      if (LKitKey <> '') and (LKitKey <> 'auto') and TryParsePercussionCharacter(LKitKey, LOverrideKit) then
        LHasOverrideKit := True;
    end;
    SetLength(LBindings, 6);
    for I := 0 to 2 do
    begin
      Need((LSettings.Find('sound_design') <> nil) or
        (LMeta.Get('instrument_template', '') = 'primary-synth-v1'),
        'Choose full instrument recipes for this saved track');
      LInstruments[I] := CreateStudioRecipeInstrument(StudioPlaylistInstrumentZones,
        LSettings.Arrays['instruments'].Strings[I], LSound,
        LHasSound and ((LMeta.Objects['applied_sound'].Find('part') = nil) or
          (LMeta.Objects['applied_sound'].Integers['part'] < 0) or
          (LMeta.Objects['applied_sound'].Integers['part'] = I)), LReplayRate,
        LSettings, I);
      LBindings[I].Instrument := LInstruments[I].Instrument;
      LRecipeJSON := EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe);
      if LMeta.Arrays['roles'].Objects[I].Find('instrument_recipe') <> nil then
      begin
        LMeta.Arrays['roles'].Objects[I].Delete('instrument_recipe');
      end;
      if LSettings.Find('sound_design') <> nil then
      begin
        LMeta.Arrays['roles'].Objects[I].Strings['instrument_id'] := 'operator-patch-v1-' +
          HashNativeText(WriteNativeJSON(LRecipeJSON, 262144));
      end;
      LMeta.Arrays['roles'].Objects[I].Add('instrument_recipe', LRecipeJSON);
      LBindings[I].Bus := LMeta.Arrays['roles'].Objects[I].Integers['output_bus'];
      LBindings[I].MaximumTones := 128;
      LRow := LMeta.Arrays['percussion'].Objects[I];
      LDrumSettings := DecodeStudioPercussionSettings(LRow, LReplayRate);
      if LHasOverrideKit then
      begin
        LDrumSettings.Character := LOverrideKit;
        if LRow.Find('character') <> nil then
          LRow.Integers['character'] := Ord(LOverrideKit)
        else
          LRow.Add('character', Ord(LOverrideKit));
      end;
      LDrums[I] := TPercussionInstrument.Create(LReplayRate, LDrumSettings);
      LBindings[I + 3].Instrument := LDrums[I].Instrument;
      LBindings[I + 3].Bus := LRow.Integers['output_bus'];
      LBindings[I + 3].MaximumTones := 1;
      LBindings[I + 3].GateFrames :=
        SampleFramesFromSeconds(LDrumSettings.GateSeconds, LReplayRate);
    end;
    LOptions := DefaultInstrumentStreamOptions(LDecisions.Int64s['music_frames']);
    LResources := StudioInstrumentalOutputEstimateFrames(LOptions.MusicFrames,
      StudioSoundTailFrames(LSettings, LReplayRate), LReplayRate);
    LOptions.TailFrames := LResources.Int64s['tail_frames'];
    LOptions.Seed := LMeta.Int64s['seed'];
    LOptions.VoiceLimit := LMeta.Integers['voice_limit'];
    LOptions.WorkLimit := LMeta.Integers['work_limit'];
    LOutput := TStudioInstrumentalOutput.Create(ACatalogRoot, AJobId,
      LReplayRate, LResources.Int64s['frame_count'],
      LSettings.Arrays['levels'], LOptions.Seed,
      StudioSoundMix(LSettings, LReplayRate));
    LReplay := TMusicDecisionReplay.Create(LFile, LBindings, LOutput.Graph, LOptions);
    ReportWork(AProgress, 'instrumental_render', wuFrames, 0,
      LResources.Int64s['frame_count']);
    while LReplay.ReadOutputs(2048, StudioInstrumentalStemBuses, LMaster, LStems, AProgress) do
    begin
      if Assigned(ACheck) then ACheck;
      LOutput.Append(LMaster, LStems);
      ReportWork(AProgress, 'instrumental_render', wuFrames, LReplay.Position,
        LResources.Int64s['frame_count']);
    end;
    Need((LReplay.State = issCompleted) and (LReplay.CellCount = LDecisions.Int64s['cells']),
      'Saved notes did not complete on their declared cell clock');
    ReportWork(AProgress, 'instrumental_save', wuItems, 0, 1);
    LStored := LOutput.Finish(AProgress);
    if LNoteEdit then
    begin
      LMeta.Int64s['frame_count'] := LResources.Int64s['frame_count'];
      LMeta.Int64s['tail_frames'] := LResources.Int64s['tail_frames'];
      if (LSettings.Find('sound_design') <> nil) and (LMeta.Find('applied_sound') <> nil) then
      begin
        LMeta.Delete('applied_sound');
      end;
      LPlanHash := StudioTextHash(LMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-stream-completed.json', LMeta);
      LRootId := AJobId;
      LRootPlan := LPlanHash;
    end
    else
    begin
      LReplayMeta := TJSONObject.Create(['format', 'pythian.studio.reperformance.v1',
        'parent_job_id', ARequest.Strings['parent_job_id'],
        'parent_plan_sha256', ARequest.Strings['parent_plan_sha256'],
        'replay_source_job_id', LRootId, 'replay_source_plan_sha256', LRootPlan,
        'model_sha256', LParentResult.Strings['model_sha256'],
        'seed', Int64(LOptions.Seed), 'learning_performed', False, 'notes_changed', False,
        'math_target', {$I %FPCTARGETCPU%} + '-' + {$I %FPCTARGETOS%} + '/FPC' + {$I %FPCVERSION%}]);
      LReplayMeta.Add('settings', LSettings.Clone);
      if (ARequest.Find('orchestration_mode') <> nil) and (ARequest.Find('orchestration_mode').JSONType = jtString) then
        LReplayMeta.Add('orchestration_mode', ARequest.Strings['orchestration_mode']);
      if (ARequest.Find('aux_percussion') <> nil) and (ARequest.Find('aux_percussion').JSONType = jtString) then
        LReplayMeta.Add('aux_percussion', ARequest.Strings['aux_percussion']);
      LRecipeRows := TJSONArray.Create;
      LReplayMeta.Add('instrument_recipes', LRecipeRows);
      for I := 0 to 2 do
      begin
        LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
      end;
      LReplayMeta.Add('decisions', LDecisions.Clone);
      LReplayMeta.Add('output_resources', LResources.Clone);
      LPlanHash := StudioTextHash(LReplayMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-reperformance.json', LReplayMeta);
    end;
    LResult := TJSONObject(LParentResult.Clone);
    if LResult.Find('style_candidate') <> nil then
    begin
      if LNoteEdit then
      begin
        LStyleCandidate := RetainStudioPassageStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], ARequest.Objects['note_edit'],
          LMeta, LNoteChanges.Objects['edit_report'], LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, ACheck, AProgress);
      end
      else
      begin
        SetLength(LActualRecipes, 3);
        for I := 0 to 2 do LActualRecipes[I] := LInstruments[I].CopyRecipe;
        LStyleCandidate := RetainStudioSoundStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], LActualRecipes,
          LOutput.CopyMixRecipe, LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, LMeta, ACheck, AProgress);
      end;
      LResult.Delete('style_candidate');
      LResult.Add('style_candidate', LStyleCandidate);
    end;
    for I := LResult.Count - 1 downto 0 do
      if Pos('|' + LResult.Names[I] + '|',
        '|outputs|parts|settings|stream|before|decisions|note_edit|edit_report|output_resources|instrument_recipes|sound_design_origin|') > 0 then LResult.Delete(I);
    LResult.Add('outputs', LStored.Arrays['outputs'].Clone);
    LResult.Add('parts', LStored.Arrays['parts'].Clone);
    LResult.Add('settings', LSettings.Clone);
    LResult.Add('decisions', LDecisions.Clone);
    LRecipeRows := TJSONArray.Create;
    LResult.Add('instrument_recipes', LRecipeRows);
    for I := 0 to 2 do
    begin
      LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
    end;
    LResult.Add('output_resources', LResources.Clone);
    if LSettings.Find('sound_design') <> nil then
    begin
      if LResult.Find('applied_sound') <> nil then
      begin
        LResult.Delete('applied_sound');
      end;
      LResult.Strings['sound_design_origin'] := 'operator_selected';
    end;
    LResult.Strings['runtime'] := 'retained_instrumental_score_replay';
    if LNoteEdit then
    begin
      LResult.Strings['runtime'] := 'retained_instrumental_graph_edit';
      LResult.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      LResult.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);
    end;
    LResult.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
    LResult.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
    LResult.Strings['replay_source_job_id'] := LRootId;
    LResult.Strings['replay_source_plan_sha256'] := LRootPlan;
    LResult.Strings['plan_sha256'] := LPlanHash;
    LResult.Strings['request_sha256'] := ARequest.Strings['request_sha256'];
    LResult.Booleans['learning_performed'] := False;
    LResult.Booleans['notes_changed'] := LNotesChanged;
    LResult.Add('before', TJSONObject.Create(['job_id', ARequest.Strings['parent_job_id'],
      'plan_sha256', ARequest.Strings['parent_plan_sha256'],
      'wav_sha256', LParentResult.Arrays['outputs'].Objects[0].Strings['wav_sha256']]));
    if Assigned(ACheck) then ACheck;
    { The durable job publishes this explicit Before/After result. Do not create
      another generic source-style listening question for a sound-only edit. }
    Result := LResult;
    LResult := nil;
  finally
    LRetainedStyle.Free;
    LReplay.Free;
    LOutput.Free;
    LFile.Free;
    for I := 0 to 2 do
    begin
      LInstruments[I].Free;
      LDrums[I].Free;
    end;
    LResult.Free;
    LNoteChanges.Free;
    LResources.Free;
    LStored.Free;
    LReplayMeta.Free;
    LSettings.Free;
    LMeta.Free;
    LRoot.Free;
    LParent.Free;
  end;
end;

end.
