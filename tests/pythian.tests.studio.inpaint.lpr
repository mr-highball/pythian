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
program StudioInpaintConsumer;
{$mode delphi}
{$H+}
uses {$ifdef unix}cthreads,{$endif} Classes, SysUtils, fpjson,
  pythian.audio, pythian.music.decisions,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.projects, pythian.tools.studio.jobs,
  pythian.tools.studio.worker, pythian.tools.studio.decisions,
  pythian.tools.studio.inpaint;

var GChecks: Integer;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not AValue then raise EAudio.Create(AMessage);
end;

function MakeSection(const AName: String; const ACells: Integer): TJSONObject;
begin
  Result := TJSONObject.Create(['section', AName, 'name', AName, 'cells', ACells,
    'repeat_from', -1, 'keep', TJSONArray.Create, 'energy', 50]);
end;

function MakePartsArray(const P0, P1, P2, P3, P4, P5: Boolean): TJSONArray;
begin
  Result := TJSONArray.Create;
  Result.Add(P0); Result.Add(P1); Result.Add(P2);
  Result.Add(P3); Result.Add(P4); Result.Add(P5);
end;

function MakeControls(const P0, P1, P2: Boolean; const AAct0: Integer = 0; const AAct2: Integer = 0): TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
  LRow: TJSONObject;
begin
  LArr := TJSONArray.Create;
  for I := 0 to 2 do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('minimum_pitch', 0);
    LRow.Add('maximum_pitch', 127);
    if I = 0 then LRow.Add('activity_bias', AAct0)
    else if I = 2 then LRow.Add('activity_bias', AAct2)
    else LRow.Add('activity_bias', 0);
    LRow.Add('velocity_percent', 100);
    LRow.Add('gate_percent', 100);
    LArr.Add(LRow);
  end;
  Result := TJSONObject.Create;
  Result.Add('guide', False);
  Result.Add('tonic_bias', 0);
  Result.Add('parts', LArr);
  if not (P0 or P1 or P2) then ;
end;

function PartHasBlameRev(const AHist: TJSONObject; const APart, ARev: Integer): Boolean;
var
  LSpans: TJSONArray;
  I: Integer;
begin
  Result := False;
  LSpans := AHist.Arrays['parts'].Objects[APart].Arrays['blame_spans'];
  for I := 0 to LSpans.Count - 1 do
    if LSpans.Objects[I].Integers['rev_index'] = ARev then
      Exit(True);
end;

function ReadPartSignature(const ARoot, AJobId: String; const APart: Integer): String;
var
  LJob: TJSONObject;
  LFile: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  C, T: Integer;
  SB: String;
begin
  Result := '';
  LJob := ReadStudioJob(ARoot, AJobId);
  LFile := nil;
  LReader := nil;
  try
    LFile := OpenStudioDecisionJournal(ARoot, LJob.Objects['results'].Objects['decisions']);
    LReader := TMusicDecisionReader.Create(LFile);
    SB := '';
    while LReader.TryNext(LChunk) do
      for C := 0 to High(LChunk.Cells) do
      begin
        if APart <= High(LChunk.Cells[C].Parts) then
        begin
          SB := SB + IntToStr(Ord(LChunk.Cells[C].Parts[APart].Action)) + ':';
          for T := 0 to High(LChunk.Cells[C].Parts[APart].Tones) do
            SB := SB + IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Pitch) + ',' +
              IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Velocity) + ';';
          SB := SB + '|';
        end;
      end;
    Result := SB;
  finally
    LReader.Free;
    LFile.Free;
    LJob.Free;
  end;
end;

procedure RunInpaintSuite(const ARoot: String);
var
  LWrite, LProject, LSettings, LReq, LJob, LHist, LEdit, LMeta, LRev, LBadReq: TJSONObject;
  LForm: TJSONArray;
  LRaised: Boolean;
  LRootPlan, LV1Plan, LV2Plan, LSnapSha: String;
  LV0Lead, LV1Lead, LV3Lead, LV0Bass, LV2Bass, LV3Bass: String;
begin
  LWrite := nil; LProject := nil; LReq := nil; LJob := nil; LHist := nil; LBadReq := nil;
  try
    { 1. Create a deterministic 3-bar (24 cells, 144000 frames @ 24 kHz) root track }
    ForceDirectories(ARoot);
    LForm := TJSONArray.Create;
    LForm.Add(MakeSection('verse', 8));
    LForm.Add(MakeSection('chorus', 8));
    LForm.Add(MakeSection('outro', 8));
    LSettings := TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0, 'cells', 24,
      'instruments', TJSONArray.Create(['saw', 'triangle', 'square']),
      'levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]), 'form', LForm]);

    LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat,
      'project_id', 'inpaint-proj', 'expected_revision', 0, 'name', 'Guided Inpaint Proof',
      'style_intent', '', 'learning_mode', 'instrumental', 'sources', TJSONArray.Create,
      'instrumental', LSettings]);
    LProject := SaveStudioProject(ARoot, LWrite);
    LSnapSha := LProject.Strings['snapshot_sha256'];

    LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'inpaint-root', 'kind', 'instrumental_generate',
      'project_id', 'inpaint-proj', 'project_revision', 1,
      'project_snapshot_sha256', LSnapSha,
      'seeds', TJSONArray.Create([731]),
      'instrumental', LSettings.Clone]);
    LJob := EnqueueStudioJob(ARoot, LReq);
    FreeAndNil(LJob);
    FreeAndNil(LReq);
    Check(RunStudioWorker(ARoot, 'inpaint-root', ARoot + '-absent-library'),
      'Root instrumental track completes');
    LJob := ReadStudioJob(ARoot, 'inpaint-root');
    Check(LJob.Strings['status'] = 'completed', 'Root status is completed');
    LRootPlan := LJob.Objects['results'].Strings['plan_sha256'];
    FreeAndNil(LJob);

    { 2. Inspect v0 inpaint-history }
    LHist := BuildStudioInpaintHistory(ARoot, 'inpaint-root');
    Check(LHist.Integers['inpaint_depth'] = 0, 'Root depth is 0');
    Check(LHist.Integers['max_inpaint_depth'] = MaxStudioInpaintDepth, 'Max depth matches constant');
    Check(LHist.Arrays['commits'].Count = 1, 'Root has 1 commit (v0)');
    Check(LHist.Objects['score'].Arrays['cells'].Count = 24, 'Decoded 24 score cells');
    Check(LHist.Arrays['parts'].Count = 6, 'History exposes all 6 parts');
    Check(PartHasBlameRev(LHist, 2, 0), 'Lead starts blamed to v0');
    Check(not PartHasBlameRev(LHist, 2, 1), 'No v1 blame yet');
    FreeAndNil(LHist);

    LV0Lead := ReadPartSignature(ARoot, 'inpaint-root', 2);
    LV0Bass := ReadPartSignature(ARoot, 'inpaint-root', 0);

    { 3. Guided Inpaint v1: Re-imagine Lead ONLY across Bars 2-3 [96000..288000) @ 48 kHz }
    LEdit := TJSONObject.Create;
    LEdit.Add('start_frame', Int64(96000));
    LEdit.Add('end_frame', Int64(288000));
    LEdit.Add('parts', MakePartsArray(False, False, True, False, False, False));
    LEdit.Add('harmony', False);
    LEdit.Add('rhythm', False);
    LEdit.Add('tonic', 0);
    LEdit.Add('seed', Int64(17));
    LEdit.Add('controls', MakeControls(False, False, True, 0, 0));
    LMeta := TJSONObject.Create(['label', 'New Lead Hook', 'start_bar', 1, 'end_bar', 2, 'mode', 'guided_inpaint']);
    LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'inpaint-v1-lead', 'kind', 'instrumental_regenerate',
      'project_id', 'inpaint-proj', 'project_revision', 1,
      'project_snapshot_sha256', LSnapSha,
      'parent_job_id', 'inpaint-root', 'parent_plan_sha256', LRootPlan,
      'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'New Lead Hook']);
    LJob := EnqueueStudioJob(ARoot, LReq);
    FreeAndNil(LJob);
    FreeAndNil(LReq);
    Check(RunStudioWorker(ARoot, 'inpaint-v1-lead', ARoot + '-absent-library'),
      'Guided Inpaint v1 worker succeeds');
    LJob := ReadStudioJob(ARoot, 'inpaint-v1-lead');
    Check(LJob.Strings['status'] = 'completed', 'v1 completed');
    Check(LJob.Objects['results'].Strings['runtime'] = 'retained_instrumental_graph_edit',
      'v1 records graph edit runtime');
    Check(LJob.Objects['results'].Objects['inpaint_op'].Strings['op_kind'] = 'inpaint',
      'v1 records inpaint_op');
    LV1Plan := LJob.Objects['results'].Strings['plan_sha256'];
    FreeAndNil(LJob);

    LV1Lead := ReadPartSignature(ARoot, 'inpaint-v1-lead', 2);
    Check(LV1Lead <> LV0Lead, 'v1 Lead notes actually changed');
    Check(ReadPartSignature(ARoot, 'inpaint-v1-lead', 0) = LV0Bass,
      'v1 kept Bass bit-exact');

    LHist := BuildStudioInpaintHistory(ARoot, 'inpaint-v1-lead');
    Check(LHist.Integers['inpaint_depth'] = 1, 'v1 depth is 1');
    Check(LHist.Arrays['commits'].Count = 2, 'v1 history has v0 and v1');
    Check(PartHasBlameRev(LHist, 2, 1), 'Git Blame attributes changed Lead cells to v1');
    Check(not PartHasBlameRev(LHist, 0, 1), 'Git Blame keeps untouched Bass attributed to v0');
    FreeAndNil(LHist);

    { 4. Guided Inpaint v2: Re-imagine Bass ONLY across Bars 1-2 [0..192000) on top of v1 }
    LEdit := TJSONObject.Create;
    LEdit.Add('start_frame', Int64(0));
    LEdit.Add('end_frame', Int64(192000));
    LEdit.Add('parts', MakePartsArray(True, False, False, False, False, False));
    LEdit.Add('harmony', False);
    LEdit.Add('rhythm', False);
    LEdit.Add('tonic', 0);
    LEdit.Add('seed', Int64(4421));
    LEdit.Add('controls', MakeControls(True, False, False, 0, 0));
    LMeta := TJSONObject.Create(['label', 'Heavier Bassline', 'start_bar', 0, 'end_bar', 1, 'mode', 'guided_inpaint']);
    LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'inpaint-v2-bass', 'kind', 'instrumental_regenerate',
      'project_id', 'inpaint-proj', 'project_revision', 1,
      'project_snapshot_sha256', LSnapSha,
      'parent_job_id', 'inpaint-v1-lead', 'parent_plan_sha256', LV1Plan,
      'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'Heavier Bassline']);
    LJob := EnqueueStudioJob(ARoot, LReq);
    FreeAndNil(LJob);
    FreeAndNil(LReq);
    Check(RunStudioWorker(ARoot, 'inpaint-v2-bass', ARoot + '-absent-library'),
      'Guided Inpaint v2 worker succeeds');
    LJob := ReadStudioJob(ARoot, 'inpaint-v2-bass');
    Check(LJob.Strings['status'] = 'completed', 'v2 completed');
    LV2Plan := LJob.Objects['results'].Strings['plan_sha256'];
    FreeAndNil(LJob);

    LV2Bass := ReadPartSignature(ARoot, 'inpaint-v2-bass', 0);
    Check(LV2Bass <> LV0Bass, 'v2 Bass notes actually changed');
    Check(ReadPartSignature(ARoot, 'inpaint-v2-bass', 2) = LV1Lead,
      'v2 preserved v1 Lead bit-exact');

    LHist := BuildStudioInpaintHistory(ARoot, 'inpaint-v2-bass');
    Check(LHist.Integers['inpaint_depth'] = 2, 'v2 depth is 2');
    Check(LHist.Arrays['commits'].Count = 3, 'v2 history has v0, v1, v2');
    Check(PartHasBlameRev(LHist, 2, 1), 'v2 Git Blame still blames Lead edits to v1');
    Check(PartHasBlameRev(LHist, 0, 2), 'v2 Git Blame blames Bass edits to v2');
    FreeAndNil(LHist);

    { 5. Surgical Per-Track Non-Destructive Revert v3:
         Revert ONLY v1 Lead edit back to inpaint-root while KEEPING v2 Bass intact! }
    LRev := TJSONObject.Create;
    LRev.Add('source_job_id', 'inpaint-root');
    LRev.Add('reverted_job_id', 'inpaint-v1-lead');
    LRev.Add('mode', 'edit_part');
    LRev.Add('start_frame', Int64(96000));
    LRev.Add('end_frame', Int64(288000));
    LRev.Add('parts', MakePartsArray(False, False, True, False, False, False));
    LMeta := TJSONObject.Create(['label', 'Revert Lead from v1', 'start_bar', 1, 'end_bar', 2, 'mode', 'edit_part']);
    LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'inpaint-v3-revert-lead', 'kind', 'instrumental_regenerate',
      'project_id', 'inpaint-proj', 'project_revision', 1,
      'project_snapshot_sha256', LSnapSha,
      'parent_job_id', 'inpaint-v2-bass', 'parent_plan_sha256', LV2Plan,
      'revert_edit', LRev, 'inpaint_meta', LMeta, 'variant_label', 'Revert Lead from v1']);
    LJob := EnqueueStudioJob(ARoot, LReq);
    FreeAndNil(LJob);
    FreeAndNil(LReq);
    Check(RunStudioWorker(ARoot, 'inpaint-v3-revert-lead', ARoot + '-absent-library'),
      'Surgical per-track Revert v3 worker succeeds');
    LJob := ReadStudioJob(ARoot, 'inpaint-v3-revert-lead');
    Check(LJob.Strings['status'] = 'completed', 'v3 revert completed');
    Check(LJob.Objects['results'].Strings['runtime'] = 'retained_instrumental_git_revert',
      'v3 records git revert runtime');
    Check(LJob.Objects['results'].Objects['inpaint_op'].Strings['op_kind'] = 'revert',
      'v3 records revert inpaint_op');
    FreeAndNil(LJob);

    LV3Lead := ReadPartSignature(ARoot, 'inpaint-v3-revert-lead', 2);
    LV3Bass := ReadPartSignature(ARoot, 'inpaint-v3-revert-lead', 0);
    Check(LV3Lead = LV0Lead, 'Surgical revert restored Lead 100% bit-exact to v0!');
    Check(LV3Bass = LV2Bass, 'Surgical revert preserved v2 Bass 100% untouched!');
    Check(ReadPartSignature(ARoot, 'inpaint-v1-lead', 2) = LV1Lead,
      'Non-destructive guarantee: historical v1 Lead remains immutable');

    LHist := BuildStudioInpaintHistory(ARoot, 'inpaint-v3-revert-lead');
    Check(LHist.Integers['inpaint_depth'] = 3, 'v3 depth is 3');
    Check(LHist.Arrays['commits'].Count = 4, 'v3 history contains v0, v1, v2, v3');
    Check(PartHasBlameRev(LHist, 0, 2), 'Bass still blamed to v2 after Lead revert');
    Check(PartHasBlameRev(LHist, 2, 3), 'Reverted Lead cells blamed to revert commit v3');
    FreeAndNil(LHist);

    { 6. Boundary validation: mutually exclusive note_edit + revert_edit must reject }
    LBadReq := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'inpaint-bad', 'kind', 'instrumental_regenerate',
      'project_id', 'inpaint-proj', 'project_revision', 1,
      'project_snapshot_sha256', LSnapSha,
      'parent_job_id', 'inpaint-v2-bass', 'parent_plan_sha256', LV2Plan,
      'note_edit', TJSONObject.Create, 'revert_edit', TJSONObject.Create]);
    LRaised := False;
    try
      LJob := EnqueueStudioJob(ARoot, LBadReq);
      FreeAndNil(LJob);
    except
      on E: EAudio do LRaised := True;
    end;
    Check(LRaised, 'Simultaneous note_edit and revert_edit is rejected at admission');
    FreeAndNil(LBadReq);
  finally
    LBadReq.Free;
    LHist.Free;
    LJob.Free;
    LReq.Free;
    LProject.Free;
    LWrite.Free;
  end;
end;

begin
  try
    if ParamCount <> 1 then
      raise EAudio.Create('Usage: StudioInpaintConsumer FRESH_ROOT');
    RunInpaintSuite(ExpandFileName(ParamStr(1)));
    WriteLn('PASS ', GChecks, ' Guided Inpaint, Git-Blame & Surgical Revert checks');
  except
    on E: Exception do
    begin
      WriteLn('FAIL: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
