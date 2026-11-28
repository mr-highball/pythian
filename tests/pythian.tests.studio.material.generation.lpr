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

program pythian_tests_studio_material_generation;
{$mode delphi}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, fpjson,
  pythian.audio, pythian.wave.read, pythian.tools.studio.material,
  pythian.tools.studio.capture, pythian.tools.studio.projects,
  pythian.tools.studio.jobs, pythian.tools.studio.worker,
  pythian.tools.listen.catalog, pythian.tests.studio.material.support;
var
  Checks: Integer;
procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(Checks);
  if not ACondition then raise EAudio.Create(AMessage);
end;
function InstrumentalConfig: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('tempo_bpm', 120);
  Result.Add('tonic', 0);
  Result.Add('cells', 16);
  Result.Add('instruments', TJSONArray.Create(['saw','triangle','square']));
  Result.Add('levels', TJSONArray.Create([100,100,100,100,100,100]));
end;

function Generation(const AProject: TJSONObject; const AId: String): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', StudioJobWriteFormat);
  Result.Add('job_id', AId);
  Result.Add('kind', 'instrumental_generate');
  Result.Add('project_id', AProject.Strings['project_id']);
  Result.Add('project_revision', AProject.Integers['revision']);
  Result.Add('project_snapshot_sha256', AProject.Strings['snapshot_sha256']);
  Result.Add('seeds', TJSONArray.Create([731]));
  if AProject.Find('instrumental') <> nil then
    Result.Add('instrumental', AProject.Objects['instrumental'].Clone)
  else Result.Add('instrumental', InstrumentalConfig);
end;
procedure Run(const ARoot: String);
var
  LWrite, LReply, LMaterial, LProject, LRequest, LJob, LResult, LQueue, LRow: TJSONObject;
  LStream: TFileStream;
  LWave: TWaveFrameReader;
  LSourceHash, LHash, LFirstAudio, LFirstModel: String;
  LFixedModel, LFixedAudio, LSoundAudio, LOtherStem: String;
  I, J, LJobsBefore: Integer;
begin
  Check(not DirectoryExists(ARoot), 'Use a fresh isolated root');
  Check(ForceDirectories(ARoot), 'Create synthetic catalog');
  AnalyzeAuthoredStudioCapture(ARoot);
  LWrite := TJSONObject.Create;
  LMaterial := nil; LProject := nil; LRequest := nil;
  try
    LWrite.Add('capture_id', 'musical-input');
    LWrite.Add('collection_name', 'Authored control');
    LWrite.Add('title', 'Authored stereo control');
    LReply := SaveStudioCapture(ARoot, 'save-input', ARoot + '-library', LWrite);
    try LSourceHash := LReply.Strings['source_sha256']; finally LReply.Free end;
    LWrite.Clear;
    LWrite.Add('format', StudioJobWriteFormat);
    LWrite.Add('job_id', 'selected-analysis');
    LWrite.Add('kind', 'inspect_source');
    LWrite.Add('source_sha256', LSourceHash);
    LWrite.Add('start_frame', 8000);
    LWrite.Add('end_frame', 24000);
    LReply := EnqueueStudioJob(ARoot, LWrite); LReply.Free;
    Check(RunStudioWorker(ARoot, 'selected-analysis', ARoot + '-library'), 'Actual ordinary range analysis completes');
    LMaterial := ProposeStudioMaterial(ARoot, 'selected-analysis', 120, 0);
    LMaterial.Integers['part'] := 2;
    LMaterial.Strings['pitch_decision'] := 'accepted';
    LWrite.Clear;
    LWrite.Add('format', StudioProjectWriteFormat);
    LWrite.Add('project_id', 'musical-input');
    LWrite.Add('expected_revision', 0);
    LWrite.Add('name', 'Musical input control');
    LWrite.Add('style_intent', '');
    LWrite.Add('learning_mode', 'instrumental');
    LWrite.Add('sources', TJSONArray.Create);
    LWrite.Add('musical_material', LMaterial.Clone);
    LWrite.Add('instrumental', InstrumentalConfig);
    for I := 1 to 5 do
    begin
      if I > 1 then LWrite.Integers['expected_revision'] := I - 1;
      if I = 2 then
      begin
        LWrite.Integers['expected_revision'] := 1;
        LWrite.Objects['musical_material'].Strings['pitch_decision'] := 'corrected';
        for J := 0 to LWrite.Objects['musical_material'].Arrays['pattern'].Count - 1 do
        begin
          LRow := LWrite.Objects['musical_material'].Arrays['pattern'].Objects[J];
          if LRow.Strings['kind'] = 'pitch' then LRow.Integers['note'] := LRow.Integers['note'] + 1;
        end;
      end;
      if I = 3 then
      begin
        Check(LWrite.Objects['musical_material'].Objects['sound'].Booleans['available'],
          'Actual selected range has a sound proposal');
        LWrite.Objects['musical_material'].Objects['sound'].Integers['part'] := 2;
        LWrite.Objects['musical_material'].Objects['sound'].Strings['decision'] := 'accepted';
      end;
      if I = 4 then
      begin
        LWrite.Objects['musical_material'].Objects['sound'].Strings['decision'] := 'corrected';
        LWrite.Objects['musical_material'].Objects['sound'].Integers['cutoff_hz'] := 100;
        LWrite.Objects['musical_material'].Objects['sound'].Integers['sustain_percent'] := 10;
      end;
      if I = 5 then
      begin
        LWrite.Objects['musical_material'].Objects['sound'].Strings['decision'] := 'bypassed';
        LWrite.Objects['musical_material'].Objects['sound'].Integers['part'] := -1;
      end;
      FreeAndNil(LProject);
      LReply := ListStudioJobs(ARoot);
      try LJobsBefore := LReply.Arrays['jobs'].Count finally LReply.Free end;
      LProject := SaveStudioProject(ARoot, LWrite);
      Check((LProject.Find('instrumental') <> nil) and
        (LProject.Find('musical_material') <> nil),
        'Current experiment settings and recording choices must coexist in one snapshot');
      if I = 1 then
      begin
        LReply := ListStudioProjects(ARoot);
        try
          Check((LReply.Strings['format'] = StudioProjectsFormat) and
            LReply.Arrays['projects'].Objects[0].Booleans['musical_experiment'] and
            (LReply.Arrays['projects'].Objects[0].Find('authored_experiment') = nil),
            'Recording-derived experiments must not be advertised as authored-only');
        finally LReply.Free end;
      end;
      LReply := ListStudioJobs(ARoot);
      try
        Check(LReply.Arrays['jobs'].Count = LJobsBefore,
          'Saving current experiment recording choices silently queues work');
      finally LReply.Free end;
      FreeAndNil(LRequest);
      LRequest := Generation(LProject, 'musical-generation-' + IntToStr(I));
      LReply := PrepareStudioJob(ARoot, LRequest);
      try
        Check(LReply.Integers['source_count'] = 1, 'Preflight reports the bounded reference source');
        Check(LReply.Int64s['unique_source_bytes_to_verify'] = 0, 'No gigabyte source rehash claimed');
        Check(LReply.Int64s['reference_frames_to_read'] = 16000, 'Exact selected original range to read');
      finally LReply.Free end;
      LReply := EnqueueStudioJob(ARoot, LRequest); LReply.Free;
      Check(RunStudioWorker(ARoot, LRequest.Strings['job_id'], ARoot + '-library'), 'Actual recipe job completes');
      LJob := ReadStudioJob(ARoot, LRequest.Strings['job_id']);
      try
        Check(LJob.Strings['status'] = 'completed', 'Native terminal success');
        LResult := LJob.Objects['results'];
        Check(LResult.Arrays['parts'].Count = 6, 'Actual six-part synthesis');
        Check(LResult.Arrays['graph'].Objects[0].Strings['name'] = 'musical-context', 'Paired context is actually used');
        Check((LResult.Arrays['graph'].Objects[0].Integers['transaction'] = 0) and
          (LResult.Arrays['graph'].Objects[LResult.Arrays['graph'].Count-1].Integers['transaction'] = 0),
          'Context, pitched roles and drums share one transaction');
        Check(LResult.Objects['musical_material'].AsJSON = LProject.Objects['musical_material'].AsJSON,
          'Actual applied choices retain the immutable project recipe');
        Check((LResult.Objects['original_reference'].Int64s['start_frame'] = 8000) and
          (LResult.Objects['original_reference'].Int64s['end_frame'] = 24000), 'Nonzero original source clock retained');
        Check(LResult.Objects['original_reference'].Strings['source_sha256'] = LSourceHash, 'Original full-source receipt retained');
        LHash := LResult.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
        if I = 1 then
        begin
          LFirstAudio := LHash;
          LFirstModel := LResult.Strings['model_sha256'];
        end
        else if I = 2 then
        begin
          Check(LHash <> LFirstAudio, 'Corrected notes change the actual synthesized audio');
          Check(LResult.Strings['model_sha256'] <> LFirstModel, 'Corrected notes change real provider models');
          LFixedAudio := LHash;
          LFixedModel := LResult.Strings['model_sha256'];
          LOtherStem := LResult.Arrays['parts'].Objects[0].Strings['wav_sha256'];
        end;
        if I >= 3 then
        begin
          Check(LResult.Strings['model_sha256'] = LFixedModel,
            'Sound-only choices leave musical model vocabularies unchanged');
          Check(LResult.Arrays['parts'].Objects[0].Strings['wav_sha256'] = LOtherStem,
            'Sound changes leave the other independently synthesized part byte-identical');
          if I < 5 then
          begin
            Check(LResult.Objects['applied_sound'].AsJSON =
              LProject.Objects['musical_material'].Objects['sound'].AsJSON, 'Actual applied sound is retained');
            Check(LHash <> LFixedAudio, 'Sound controls change the actual six-part synthesized mix');
            if I = 3 then LSoundAudio := LHash
            else Check(LHash <> LSoundAudio, 'Correcting only sound changes actual audio with fixed notes and seed');
          end
          else
          begin
            Check(LResult.Find('applied_sound') = nil, 'Bypassed sound is not claimed applied');
            Check(LHash = LFixedAudio, 'Bypassing sound restores the exact preceding instrument performance');
          end;
        end;
        LStream := OpenStudioInstrumentalAudio(ARoot, LRequest.Strings['job_id'], 7, LHash);
        try
          LWave := TWaveFrameReader.Create(LStream);
          try
            Check((LWave.FrameCount = 16000) and (LWave.SampleRate = 8000) and (LWave.Channels = 2),
              'Original reference is the exact bounded source selection');
            Check(LHash <> LSourceHash, 'Excerpt identity is distinct from the full source identity');
          finally LWave.Free end;
        finally LStream.Free end;
      finally LJob.Free end;
    end;
    LQueue := ReadListeningQueue(ARoot);
    try
      Check(LQueue.Arrays['items'].Count = 5, 'All explicit generations publish feedback');
      for I := 0 to 4 do
      begin
        LRow := LQueue.Arrays['items'].Objects[I];
        Check((LRow.Strings['kind'] = 'pair') and (LRow.Arrays['assets'].Count = 2),
          'Generated and Original reference enter one ordinary listening request');
      end;
    finally LQueue.Free end;
  finally
    LRequest.Free; LProject.Free; LMaterial.Free; LWrite.Free;
  end;
end;
procedure RunManualMelody(const ARoot: String);
const
  CNotes: array[0..7] of Integer = (60, 62, 64, 67, 64, 62, 60, 55);
var
  LWrite: TJSONObject;
  LMaterial: TJSONObject;
  LProject: TJSONObject;
  LRequest: TJSONObject;
  LJob: TJSONObject;
  LResult: TJSONObject;
  LRow: TJSONObject;
  I: Integer;
begin
  LWrite := TJSONObject.Create;
  LMaterial := DefaultStudioMaterial;
  LProject := nil;
  LRequest := nil;
  try
    LMaterial.Integers['tempo_bpm'] := 98;
    LMaterial.Integers['tonic'] := 9;
    LMaterial.Strings['mode'] := 'natural_minor';
    LMaterial.Integers['part'] := 2;
    LMaterial.Strings['pitch_decision'] := 'manual';
    for I := 0 to 7 do
    begin
      LRow := TJSONObject.Create;
      LMaterial.Arrays['pattern'].Add(LRow);
      LRow.Add('kind', 'pitch');
      LRow.Add('note', CNotes[I]);
      LRow.Add('velocity', 80);
      LRow.Add('attack', True);
    end;
    LWrite.Add('format', StudioProjectWriteFormat);
    LWrite.Add('project_id', 'manual-melody');
    LWrite.Add('expected_revision', 0);
    LWrite.Add('name', 'Manual A-minor melody');
    LWrite.Add('style_intent', '');
    LWrite.Add('learning_mode', 'instrumental');
    LWrite.Add('sources', TJSONArray.Create);
    LWrite.Add('musical_material', LMaterial.Clone);
    LProject := SaveStudioProject(ARoot, LWrite);
    LRequest := Generation(LProject, 'manual-melody-generation');
    LRequest.Objects['instrumental'].Integers['tempo_bpm'] := 98;
    LRequest.Objects['instrumental'].Integers['tonic'] := 9;
    LRequest.Objects['instrumental'].Add('mode', 'natural_minor');
    LJob := EnqueueStudioJob(ARoot, LRequest);
    LJob.Free;
    Check(RunStudioWorker(ARoot, 'manual-melody-generation', ARoot + '-library'),
      'Discovered manual melody completes through the ordinary worker');
    LJob := ReadStudioJob(ARoot, 'manual-melody-generation');
    try
      Check(LJob.Strings['status'] = 'completed', 'Manual melody job completed');
      LResult := LJob.Objects['results'];
      Check(LResult.Arrays['parts'].Count = 6, 'Manual melody is actually synthesized as six parts');
      Check(LResult.Strings['context_role'] = 'lead', 'Job exposes explicit driven role');
      Check(LResult.Arrays['graph'].Objects[0].Strings['binding'] = 'driven_role',
        'Context binds harmony, rhythm and the explicitly selected lead');
      Check(LResult.Strings['runtime'] = 'bounded_instrumental_stream',
        'Manual melody uses the same primary stream without binding other pitched parts');
      Check(LResult.Find('original_reference') = nil, 'Manual input cannot invent an Original reference');
      Check((LResult.Objects['settings'].Integers['tempo_bpm'] = 98) and
        (LResult.Objects['settings'].Strings['mode'] = 'natural_minor'), 'Actual minor clock retained');
    finally
      LJob.Free;
    end;
  finally
    LRequest.Free;
    LProject.Free;
    LMaterial.Free;
    LWrite.Free;
  end;
end;
begin
  try
    Check(ParamCount = 1, 'Usage: material generation FRESH_ROOT');
    Run(ExpandFileName(ParamStr(1)));
    RunManualMelody(ExpandFileName(ParamStr(1)));
    WriteLn('PASS Studio musical generation: ', Checks, ' checks');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      DumpExceptionBackTrace(StdErr);
      ExitCode := 1;
    end;
  end;
end.
