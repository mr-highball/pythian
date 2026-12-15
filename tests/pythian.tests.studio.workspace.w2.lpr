(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.studio.workspace.w2;

{$mode delphi}
{$H+}

{ Checked verification for NS-6_studio-workspace_01 Slice W2:
  Exercises queued, failed, stopped (cancelled) and completed states across
  authored, proposal (single clip), playlist (multi-clip) and retained-score
  (reperform) jobs, verifying retry identity, idempotency/conflict rejection,
  event_revision monotonicity, 6-part clock/frame alignment and bounded
  4096-byte audio streaming SHA-256 parity. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, Math, fpjson,
  pythian.audio,
  pythian.wave,
  pythian.hash,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('FAIL: ', AMsg);
  end;
end;

procedure WriteSynthClipWav(const APath: String; const AFreqHz: Double; const ASeconds: Integer);
var
  LClip: TAudioClip;
  LSamples: TAudioSamples;
  LRate, LFrames, I, LStep, LStepLen, LPos: Integer;
  LT, LEnv, LSig: Double;
begin
  LRate := 44100;
  LFrames := LRate * ASeconds;
  SetLength(LSamples, LFrames * 2);
  LStepLen := LRate div 4;
  for I := 0 to LFrames - 1 do
  begin
    LT := (1.0 * I) / (1.0 * LRate);
    LStep := I div LStepLen;
    LPos := I mod LStepLen;
    LEnv := Exp((-(1.0 * LPos) / (1.0 * LStepLen)) * 3.5);
    LSig := 0.28 * Sin(2.0 * Pi * AFreqHz * LT) * LEnv +
            0.20 * Sin(2.0 * Pi * (AFreqHz * 2.0) * LT) * (0.5 + 0.5 * LEnv);
    if ((LStep mod 2) = 0) and (LPos < 2500) then
      LSig := LSig + 0.22 * Sin(2.0 * Pi * 95.0 * ((1.0 * LPos) / LRate)) * Exp(-(1.0 * LPos) / 700.0);
    LSig := EnsureRange(LSig, -0.9, 0.9);
    LSamples[I * 2] := LSig;
    LSamples[I * 2 + 1] := LSig;
  end;
  LClip := TAudioClip.Create(LRate, 2, LSamples);
  try
    SaveWavePcm16(APath, LClip);
  finally
    LClip.Free;
  end;
end;

function StreamAllBoundedAndHash(const AStream: TStream; out ATotalBytes: Int64;
  out AHeapDeltaBytes: PtrUInt): String;
var
  LBuf: array[0..4095] of Byte;
  LHasher: TSha256Hasher;
  LRead: Integer;
  LHeapBefore, LHeapAfter: TFPCHeapStatus;
begin
  ATotalBytes := 0;
  LHeapBefore := GetFPCHeapStatus;
  LHasher := TSha256Hasher.Create;
  try
    repeat
      LRead := AStream.Read(LBuf[0], SizeOf(LBuf));
      if LRead > 0 then
      begin
        LHasher.Update(LBuf, 0, LRead);
        Inc(ATotalBytes, LRead);
      end;
    until LRead <= 0;
    Result := LHasher.Finish;
  finally
    LHasher.Free;
  end;
  LHeapAfter := GetFPCHeapStatus;
  if LHeapAfter.CurrHeapUsed > LHeapBefore.CurrHeapUsed then
    AHeapDeltaBytes := LHeapAfter.CurrHeapUsed - LHeapBefore.CurrHeapUsed
  else
    AHeapDeltaBytes := 0;
end;

procedure VerifyCompletedSixPartAndBoundedStream(const ACatalog, AJobId, ALabel: String);
var
  LJob, LRes, LOut0, LPartObj: TJSONObject;
  LParts: TJSONArray;
  LMixFrames, LPartFrames, LBytesRead: Int64;
  LMixRate, LPartRate, I: Integer;
  LStream: TStream;
  LExpectedHash, LActualHash: String;
  LHeapDelta, LMaxHeapDelta: PtrUInt;
  LAllAligned, LAllStreamed: Boolean;
begin
  LJob := ReadStudioJob(ACatalog, AJobId);
  try
    Check(LJob.Strings['status'] = 'completed', ALabel + ': status=completed');
    LRes := LJob.Objects['results'];
    LOut0 := LRes.Arrays['outputs'].Objects[0];
    LMixFrames := LOut0.Int64s['frame_count'];
    LMixRate := LOut0.Integers['sample_rate'];
    Check((LMixFrames > 0) and (LMixRate = 48000),
      Format('%s: mix has valid 48k clock (%d frames)', [ALabel, LMixFrames]));

    LParts := LRes.Arrays['parts'];
    Check(LParts.Count = 6, Format('%s: exposes all 6 synchronized stems (%d)', [ALabel, LParts.Count]));

    LAllAligned := True;
    LAllStreamed := True;
    LMaxHeapDelta := 0;
    { OpenStudioInstrumentalAudio uses 6 for mix, 0..5 for parts }
    LStream := OpenStudioInstrumentalAudio(ACatalog, AJobId, 6, LExpectedHash);
    try
      LActualHash := StreamAllBoundedAndHash(LStream, LBytesRead, LHeapDelta);
      if LHeapDelta > LMaxHeapDelta then LMaxHeapDelta := LHeapDelta;
      if (LActualHash <> LExpectedHash) or (LActualHash <> LOut0.Strings['wav_sha256']) or
         (LBytesRead <> LOut0.Int64s['wav_bytes']) then
        LAllStreamed := False;
    finally
      LStream.Free;
    end;

    for I := 0 to 5 do
    begin
      LPartObj := LParts.Objects[I];
      LPartFrames := LPartObj.Int64s['frame_count'];
      LPartRate := LPartObj.Integers['sample_rate'];
      if (LPartFrames <> LMixFrames) or (LPartRate <> LMixRate) then
        LAllAligned := False;
      LStream := OpenStudioInstrumentalAudio(ACatalog, AJobId, I, LExpectedHash);
      try
        LActualHash := StreamAllBoundedAndHash(LStream, LBytesRead, LHeapDelta);
        if LHeapDelta > LMaxHeapDelta then LMaxHeapDelta := LHeapDelta;
        if (LActualHash <> LExpectedHash) or (LActualHash <> LPartObj.Strings['wav_sha256']) or
           (LBytesRead <> LPartObj.Int64s['wav_bytes']) then
          LAllStreamed := False;
      finally
        LStream.Free;
      end;
    end;
    Check(LAllAligned, ALabel + ': 6/6 stems match mix frame_count and sample_rate exactly');
    Check(LAllStreamed, ALabel + ': mix + 6/6 stems stream in bounded 4096-byte chunks with exact incremental SHA-256');
    Check(LMaxHeapDelta <= 65536, Format('%s: incremental 4096-byte streaming keeps bounded heap delta (%d <= 65536 B)', [ALabel, LMaxHeapDelta]));
  finally
    LJob.Free;
  end;
end;

function MakeProject(const ACatalog, AProjId, AName: String;
  const ADisc: TJSONObject; const AClipCount: Integer): TJSONObject;
var
  LWrite, LPl, LItem, LClipObj, LEntry: TJSONObject;
  LEntries, LItems, LClips: TJSONArray;
  I: Integer;
begin
  LEntries := ADisc.Arrays['entries'];
  LWrite := TJSONObject.Create([
    'format', StudioProjectWriteFormat,
    'project_id', AProjId,
    'expected_revision', 0,
    'name', AName,
    'style_intent', '',
    'learning_mode', 'instrumental',
    'sources', TJSONArray.Create]);
  if AClipCount > 0 then
  begin
    LItems := TJSONArray.Create;
    for I := 0 to Min(AClipCount, LEntries.Count) - 1 do
    begin
      LEntry := LEntries.Objects[I];
      LClipObj := TJSONObject.Create([
        'start_frame', Int64(0),
        'end_frame', LEntry.Int64s['frame_count'],
        'included', True,
        'classifications', TJSONArray.Create(['rock'])]);
      LClips := TJSONArray.Create([LClipObj]);
      LItem := TJSONObject.Create([
        'kind', 'library',
        'id', LEntry.Strings['entry_id'],
        'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
        'discovery_revision', ADisc.Integers['revision'],
        'title', 'w2_clip_' + IntToStr(I),
        'sample_rate', LEntry.Int64s['sample_rate'],
        'frame_count', LEntry.Int64s['frame_count'],
        'influence', 4,
        'extent', 'clips',
        'clips', LClips]);
      LItems.Add(LItem);
    end;
    LPl := TJSONObject.Create(['format', StudioPlaylistFormat, 'items', LItems]);
    LWrite.Add('playlist', LPl);
  end;
  try
    Result := SaveStudioProject(ACatalog, LWrite);
  finally
    LWrite.Free;
  end;
end;

function MakeGenerateReq(const AJobId: String; const AProj: TJSONObject;
  const ASeed: Integer; const ADurationMs: Int64 = 6000): TJSONObject;
var
  LMg, LInst: TJSONObject;
begin
  LMg := TJSONObject.Create([
    'evolution_steps', 0,
    'physical_strings', False,
    'physical_drums', 'off',
    'harmonic_clash_guard', True]);
  LInst := TJSONObject.Create([
    'tempo_bpm', 118,
    'tonic', 0,
    'cells', 16,
    'instruments', TJSONArray.Create(['picked-rock-bass', 'crunch-guitar', 'fuzz-guitar']),
    'levels', TJSONArray.Create([86, 82, 78, 86, 82, 60]),
    'multi_graph', LMg]);
  Result := TJSONObject.Create([
    'format', StudioJobWriteFormat,
    'job_id', AJobId,
    'kind', 'instrumental_generate',
    'project_id', AProj.Strings['project_id'],
    'project_revision', AProj.Integers['revision'],
    'project_snapshot_sha256', AProj.Strings['snapshot_sha256'],
    'seeds', TJSONArray.Create([ASeed]),
    'instrumental', LInst]);
  if ADurationMs > 0 then
    Result.Add('duration_ms', ADurationMs);
end;

procedure RunW2Suite(const ARoot: String);
var
  LCatalog, LLibDir, LFailWavPath: String;
  LDisc, LDiscFail: TJSONObject;
  LEntries: TJSONArray;
  LProjAuth, LProjProp, LProjPl, LProjFail: TJSONObject;
  LReq, LEnq, LEnqDup, LJobQ, LJobDone, LJobCan, LJobFail, LList, LRow: TJSONObject;
  LReperfReq, LBaseJob, LBaseRes: TJSONObject;
  LRevQueued, LRevDone, I: Integer;
  LConflictRaised, LWorkerOk: Boolean;
  LSeenAuth, LSeenProp, LSeenPl, LSeenRet, LSeenCan, LSeenFail: Boolean;
begin
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'cat';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'lib';
  ForceDirectories(LCatalog);
  ForceDirectories(IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test');

  WriteSynthClipWav(IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test' + PathDelim + 'clip_a.wav', 110.0, 8);
  WriteSynthClipWav(IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test' + PathDelim + 'clip_b.wav', 146.83, 8);
  LFailWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test' + PathDelim + 'clip_c_fail.wav';

  LDisc := nil; LDiscFail := nil; LProjAuth := nil; LProjProp := nil; LProjPl := nil; LProjFail := nil;
  try
    LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
    LEntries := LDisc.Arrays['entries'];
    Check(LEntries.Count = 2, 'W2 discovered 2 synthetic source clips');

    LProjAuth := MakeProject(LCatalog, 'w2-proj-auth', 'W2 Authored', LDisc, 0);
    LProjProp := MakeProject(LCatalog, 'w2-proj-prop', 'W2 Proposal', LDisc, 1);
    LProjPl   := MakeProject(LCatalog, 'w2-proj-pl',   'W2 Playlist', LDisc, 2);

    WriteLn('=== 1. Queued + Idempotent Retry + Conflict Rejection + Authored Completion ===');
    LReq := MakeGenerateReq('w2-job-authored', LProjAuth, 2026, 0);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      try
        Check(LEnq.Strings['status'] = 'queued', 'W2 enqueue starts in queued state');
        LRevQueued := LEnq.Integers['event_revision'];
      finally
        LEnq.Free;
      end;

      { Identical retry on same job_id must be idempotent }
      LEnqDup := EnqueueStudioJob(LCatalog, LReq);
      try
        Check(LEnqDup.Strings['job_id'] = 'w2-job-authored', 'W2 identical retry is idempotent');
      finally
        LEnqDup.Free;
      end;

      { Mutated payload on same job_id must be rejected (retry identity guard) }
      LReq.Arrays['seeds'].Integers[0] := 9999;
      LConflictRaised := False;
      try
        LEnqDup := EnqueueStudioJob(LCatalog, LReq);
        LEnqDup.Free;
      except
        on E: Exception do LConflictRaised := True;
      end;
      Check(LConflictRaised, 'W2 conflicting payload at existing job_id is rejected');
    finally
      LReq.Free;
    end;

    LJobQ := ReadStudioJob(LCatalog, 'w2-job-authored');
    try
      Check((LJobQ.Strings['status'] = 'queued') and (Length(LJobQ.Strings['request_sha256']) = 64),
        'W2 queued job exposes status=queued and 64-hex request_sha256');
    finally
      LJobQ.Free;
    end;

    LWorkerOk := RunStudioWorker(LCatalog, 'w2-job-authored', LLibDir);
    Check(LWorkerOk, 'W2 authored worker succeeded');
    LJobDone := ReadStudioJob(LCatalog, 'w2-job-authored');
    try
      LRevDone := LJobDone.Integers['event_revision'];
      Check(LRevDone > LRevQueued, Format('W2 event_revision monotonic (%d > %d)', [LRevDone, LRevQueued]));
    finally
      LJobDone.Free;
    end;
    VerifyCompletedSixPartAndBoundedStream(LCatalog, 'w2-job-authored', 'W2 Authored');

    WriteLn('=== 2. Proposal (Single-Clip) & Playlist (Multi-Clip) Jobs ===');
    LReq := MakeGenerateReq('w2-job-proposal', LProjProp, 2027);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    Check(RunStudioWorker(LCatalog, 'w2-job-proposal', LLibDir), 'W2 proposal worker succeeded');
    VerifyCompletedSixPartAndBoundedStream(LCatalog, 'w2-job-proposal', 'W2 Proposal');

    LReq := MakeGenerateReq('w2-job-playlist', LProjPl, 2028);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    Check(RunStudioWorker(LCatalog, 'w2-job-playlist', LLibDir), 'W2 playlist worker succeeded');
    VerifyCompletedSixPartAndBoundedStream(LCatalog, 'w2-job-playlist', 'W2 Playlist');

    WriteLn('=== 3. Retained-Score (Reperform) Job & Lineage ===');
    LBaseJob := ReadStudioJob(LCatalog, 'w2-job-proposal');
    try
      LBaseRes := LBaseJob.Objects['results'];
      LReperfReq := TJSONObject.Create([
        'format', StudioJobWriteFormat,
        'job_id', 'w2-job-retained',
        'kind', 'instrumental_reperform',
        'project_id', LProjProp.Strings['project_id'],
        'project_revision', LProjProp.Integers['revision'],
        'project_snapshot_sha256', LProjProp.Strings['snapshot_sha256'],
        'parent_job_id', 'w2-job-proposal',
        'parent_plan_sha256', LBaseRes.Strings['plan_sha256'],
        'variant_label', 'W2 Retained Replay']);
      try
        LEnq := EnqueueStudioJob(LCatalog, LReperfReq);
        LEnq.Free;
      finally
        LReperfReq.Free;
      end;
    finally
      LBaseJob.Free;
    end;
    Check(RunStudioWorker(LCatalog, 'w2-job-retained', LLibDir), 'W2 retained-score worker succeeded');
    VerifyCompletedSixPartAndBoundedStream(LCatalog, 'w2-job-retained', 'W2 Retained-Score');

    WriteLn('=== 4. Stopped (Cancelled) Job State ===');
    LReq := MakeGenerateReq('w2-job-cancelled', LProjProp, 2029);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    LJobCan := CancelStudioJob(LCatalog, 'w2-job-cancelled');
    try
      Check(LJobCan.Strings['status'] = 'cancelled', 'W2 CancelStudioJob transitions queued -> cancelled');
      Check(StudioJobCancelled(LCatalog, 'w2-job-cancelled'), 'W2 StudioJobCancelled returns True');
    finally
      LJobCan.Free;
    end;
    { Running worker on a cancelled job must refuse claim and keep cancelled state }
    LConflictRaised := False;
    try
      RunStudioWorker(LCatalog, 'w2-job-cancelled', LLibDir);
    except
      on E: Exception do LConflictRaised := True;
    end;
    Check(LConflictRaised, 'W2 worker refuses to claim a cancelled job');
    LJobCan := ReadStudioJob(LCatalog, 'w2-job-cancelled');
    try
      Check(LJobCan.Strings['status'] = 'cancelled', 'W2 cancelled job stays cancelled after worker invocation');
    finally
      LJobCan.Free;
    end;

    WriteLn('=== 4b. Running-Cancelled State & Stale-Event / Terminal Guard ===');
    LReq := MakeGenerateReq('w2-job-running-cancel', LProjProp, 2031);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    LJobCan := ClaimStudioJob(LCatalog, 'w2-job-running-cancel', 0);
    try
      Check(LJobCan.Strings['job_id'] = 'w2-job-running-cancel', 'W2 ClaimStudioJob returns claimed request');
    finally
      LJobCan.Free;
    end;
    LJobCan := ReadStudioJob(LCatalog, 'w2-job-running-cancel');
    try
      Check(LJobCan.Strings['status'] = 'running', 'W2 ClaimStudioJob transitions queued -> running');
    finally
      LJobCan.Free;
    end;
    AdvanceStudioJob(LCatalog, 'w2-job-running-cancel', 'running', 'instrumental_render', 1, 4);
    LJobCan := CancelStudioJob(LCatalog, 'w2-job-running-cancel');
    try
      Check(LJobCan.Get('cancel_requested', False) or (LJobCan.Strings['status'] = 'cancelled'),
        'W2 CancelStudioJob on running job marks cancel_requested/cancelled');
      Check(StudioJobCancelled(LCatalog, 'w2-job-running-cancel'),
        'W2 StudioJobCancelled reports True for mid-run cancelled job');
    finally
      LJobCan.Free;
    end;
    { Cancelled running job must refuse transition to completed }
    LConflictRaised := False;
    try
      AdvanceStudioJob(LCatalog, 'w2-job-running-cancel', 'completed', 'done', 4, 4);
    except
      on E: Exception do LConflictRaised := True;
    end;
    Check(LConflictRaised, 'W2 mid-run cancelled job refuses stale completed transition');
    AdvanceStudioJob(LCatalog, 'w2-job-running-cancel', 'cancelled', 'cancelled', 1, 4);
    ReleaseStudioWorker(LCatalog, False, 0);
    LJobCan := ReadStudioJob(LCatalog, 'w2-job-running-cancel');
    try
      Check((LJobCan.Strings['status'] = 'cancelled') and (LJobCan.Integers['event_revision'] >= 3),
        'W2 running-cancelled job settles cleanly at terminal cancelled state with monotonic revisions');
    finally
      LJobCan.Free;
    end;
    LConflictRaised := False;
    try
      LJobCan := ClaimStudioJob(LCatalog, 'w2-job-authored', 0);
      LJobCan.Free;
    except
      on E: Exception do LConflictRaised := True;
    end;
    Check(LConflictRaised, 'W2 terminal completed job rejects stale re-claim');
    LJobDone := ReadStudioJob(LCatalog, 'w2-job-authored');
    try
      Check((LJobDone.Strings['status'] = 'completed') and (LJobDone.Integers['event_revision'] = LRevDone),
        'W2 terminal completed job preserves status and event_revision untouched');
    finally
      LJobDone.Free;
    end;

    WriteLn('=== 5. Failed Job State & Retry Identity ===');
    { Create a fresh uncached recording, discover & snapshot it, then temporarily move
      it aside before the worker runs so audio read fails genuinely; then restore the
      exact same file (preserving timestamp & snapshot) for the fresh retry. }
    WriteSynthClipWav(LFailWavPath, 196.0, 8);
    LDiscFail := DiscoverStudioLibrary(LCatalog, LLibDir);
    LProjFail := MakeProject(LCatalog, 'w2-proj-fail', 'W2 Fail Test', LDiscFail, 3);
    RenameFile(LFailWavPath, LFailWavPath + '.bak');

    LReq := MakeGenerateReq('w2-job-failed', LProjFail, 2030);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    LWorkerOk := RunStudioWorker(LCatalog, 'w2-job-failed', LLibDir);
    Check(not LWorkerOk, 'W2 missing-source worker returns False cleanly');
    LJobFail := ReadStudioJob(LCatalog, 'w2-job-failed');
    try
      Check(LJobFail.Strings['status'] = 'failed', 'W2 failed job records status=failed');
      Check(Trim(LJobFail.Get('error_message', '')) <> '', 'W2 failed job exposes non-empty sanitized error_message');
    finally
      LJobFail.Free;
    end;

    { Restore exact original file and retry with a fresh job_id }
    RenameFile(LFailWavPath + '.bak', LFailWavPath);
    LReq := MakeGenerateReq('w2-job-failed-retry', LProjFail, 2030);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReq);
      LEnq.Free;
    finally
      LReq.Free;
    end;
    Check(RunStudioWorker(LCatalog, 'w2-job-failed-retry', LLibDir), 'W2 fresh retry job_id succeeds');
    LJobFail := ReadStudioJob(LCatalog, 'w2-job-failed');
    try
      Check(LJobFail.Strings['status'] = 'failed', 'W2 retry never overwrites original failed job');
    finally
      LJobFail.Free;
    end;

    WriteLn('=== 6. Authoritative Job Listing Integrity ===');
    LList := ListStudioJobs(LCatalog);
    try
      Check(LList.Strings['format'] = StudioJobsFormat, 'W2 listing format is pythian.studio.jobs.v1');
      Check(LList.Integers['count'] = LList.Arrays['jobs'].Count, 'W2 listing count matches jobs array length');
      LSeenAuth := False; LSeenProp := False; LSeenPl := False;
      LSeenRet := False; LSeenCan := False; LSeenFail := False;
      for I := 0 to LList.Arrays['jobs'].Count - 1 do
      begin
        LRow := LList.Arrays['jobs'].Objects[I];
        if LRow.Strings['job_id'] = 'w2-job-authored' then LSeenAuth := LRow.Strings['status'] = 'completed';
        if LRow.Strings['job_id'] = 'w2-job-proposal' then LSeenProp := LRow.Strings['status'] = 'completed';
        if LRow.Strings['job_id'] = 'w2-job-playlist' then LSeenPl := LRow.Strings['status'] = 'completed';
        if LRow.Strings['job_id'] = 'w2-job-retained' then LSeenRet := LRow.Strings['status'] = 'completed';
        if LRow.Strings['job_id'] = 'w2-job-cancelled' then LSeenCan := LRow.Strings['status'] = 'cancelled';
        if LRow.Strings['job_id'] = 'w2-job-failed' then LSeenFail := LRow.Strings['status'] = 'failed';
      end;
      Check(LSeenAuth and LSeenProp and LSeenPl and LSeenRet and LSeenCan and LSeenFail,
        'W2 authoritative listing reports all 4 job kinds and terminal states cleanly');
    finally
      LList.Free;
    end;
  finally
    LProjFail.Free;
    LDiscFail.Free;
    LProjPl.Free;
    LProjProp.Free;
    LProjAuth.Free;
    LDisc.Free;
  end;
end;

var
  LRoot: String;
begin
  if ParamCount >= 1 then LRoot := ParamStr(1)
  else LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_w2_' + IntToStr(Random(999999));
  ForceDirectories(LRoot);

  RunW2Suite(LRoot);
  WriteLn(Format('=== STUDIO WORKSPACE W2 SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
