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
program PythianStudioRecycleTests;

{$mode delphi}
{$H+}

uses
  SysUtils, Classes, fpjson,
  pythian.tools.studio.jobs;

var
  GPassed, GFailed: Integer;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

procedure WriteText(const APath, AText: String);
var
  LStream: TFileStream;
  LBytes: RawByteString;
begin
  ForceDirectories(ExtractFileDir(APath));
  LBytes := UTF8Encode(AText);
  LStream := TFileStream.Create(APath, fmCreate);
  try
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[1], Length(LBytes));
  finally
    LStream.Free;
  end;
end;

procedure SeedJob(const ARoot, AJobId, AKind, AStatus: String;
  const ACreatedMs: Int64; const ARemoved: Boolean; const AParentId: String = '');
var
  LDir: String;
  LSum, LMeta: TJSONObject;
begin
  LDir := ARoot + PathDelim + 'studio' + PathDelim + 'jobs' + PathDelim + AJobId;
  ForceDirectories(LDir);
  LSum := TJSONObject.Create;
  try
    LSum.Add('format', StudioJobFormat);
    LSum.Add('job_id', AJobId);
    LSum.Add('kind', AKind);
    LSum.Add('status', AStatus);
    LSum.Add('stage', AStatus);
    LSum.Add('created_at_ms', ACreatedMs);
    if AParentId <> '' then
      LSum.Add('parent_job_id', AParentId);
    WriteText(LDir + PathDelim + 'summary.json', LSum.AsJSON);
  finally
    LSum.Free;
  end;
  if ARemoved then
  begin
    LMeta := TJSONObject.Create;
    try
      LMeta.Add('format', 'pythian.studio.job.meta.v1');
      LMeta.Add('job_id', AJobId);
      LMeta.Add('removed', True);
      WriteText(LDir + PathDelim + 'operator-meta.json', LMeta.AsJSON);
    finally
      LMeta.Free;
    end;
  end;
end;

procedure RunSuite(const ARoot: String);
var
  LRecycled: Integer;
  LJobsDir, LTrashDir: String;
begin
  LJobsDir := ARoot + PathDelim + 'studio' + PathDelim + 'jobs';
  LTrashDir := ARoot + PathDelim + 'studio' + PathDelim + 'trash';

  { Seed 10 jobs spanning every protection & priority tier }
  SeedJob(ARoot, 'job-01-active',  'instrumental_generate', 'running',   1000, False);
  SeedJob(ARoot, 'job-02-queued',  'instrumental_generate', 'queued',    1100, False);
  SeedJob(ARoot, 'job-03-album',   'instrumental_generate', 'completed', 1200, False);
  SeedJob(ARoot, 'job-04-parent',  'instrumental_generate', 'completed', 1300, False);
  SeedJob(ARoot, 'job-05-child',   'instrumental_reperform','completed', 1400, False, 'job-04-parent');
  SeedJob(ARoot, 'job-06-oldcomp', 'instrumental_generate', 'completed', 1500, False);
  SeedJob(ARoot, 'job-07-newcomp', 'instrumental_generate', 'completed', 1900, False);
  SeedJob(ARoot, 'job-08-failed',  'instrumental_generate', 'failed',    1600, False);
  SeedJob(ARoot, 'job-09-util',    'library_refresh',       'completed', 1700, False);
  SeedJob(ARoot, 'job-10-removed', 'instrumental_generate', 'completed', 1800, True);

  { Protect job-03-album inside studio/albums.json }
  WriteText(ARoot + PathDelim + 'studio' + PathDelim + 'albums.json',
    '{"format":"pythian.studio.albums.v1","albums":[{"id":"alb-1","name":"Keep","job_ids":["job-03-album"]}]}');

  { Below cap -> recycles 0 }
  LRecycled := RecycleOldestStudioJobs(ARoot, 11, 10);
  Check(LRecycled = 0, 'Below cap recycles 0 jobs');

  { At cap=10 with 10% -> recycles 1 job -> MUST pick Tier 0 (job-10-removed) first! }
  LRecycled := RecycleOldestStudioJobs(ARoot, 10, 10);
  Check(LRecycled = 1, '10% of 10 recycles 1 job');
  Check(not DirectoryExists(LJobsDir + PathDelim + 'job-10-removed'), 'Tier 0 removed job moved out of jobs/');
  Check(DirectoryExists(LTrashDir + PathDelim + 'job-10-removed'), 'Tier 0 removed job moved into studio/trash/');

  { Next 30% of cap=9 -> recycles 2 jobs -> MUST pick Tier 1 (job-08-failed oldest, then job-09-util) }
  LRecycled := RecycleOldestStudioJobs(ARoot, 9, 25);
  Check(LRecycled = 2, '25% of 9 recycles 2 Tier 1 jobs');
  Check(DirectoryExists(LTrashDir + PathDelim + 'job-08-failed'), 'Tier 1 failed job moved to trash');
  Check(DirectoryExists(LTrashDir + PathDelim + 'job-09-util'), 'Tier 1 utility job moved to trash');

  { Next 20% of cap=7 -> recycles 1 job -> MUST pick oldest ungrouped completed (job-05-child, 1400ms) ahead of album/parent/active! }
  LRecycled := RecycleOldestStudioJobs(ARoot, 7, 20);
  Check(LRecycled = 1, 'Recycles oldest ungrouped completed job');
  Check(DirectoryExists(LTrashDir + PathDelim + 'job-05-child'), 'Tier 2 oldest ungrouped completed moved to trash');

  { Active running, queued, album-protected, and parent jobs all survived untouched! }
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-01-active'), 'Running job never recycled');
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-02-queued'), 'Queued job never recycled');
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-03-album'), 'Album-grouped job protected ahead of ungrouped');
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-04-parent'), 'Parent job protected ahead of ungrouped');

  { Even an aggressive 90% recycle NEVER touches running or queued jobs! }
  LRecycled := RecycleOldestStudioJobs(ARoot, 6, 90);
  Check(LRecycled = 4, 'Only the 4 remaining terminal jobs recycled, never active ones');
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-01-active'), 'Running job survives 90% sweep');
  Check(DirectoryExists(LJobsDir + PathDelim + 'job-02-queued'), 'Queued job survives 90% sweep');
end;

var
  LRoot: String;
begin
  GPassed := 0;
  GFailed := 0;
  if ParamCount >= 1 then
    LRoot := ExpandFileName(ParamStr(1))
  else
    LRoot := 'E:\CodexWork\pythian\tests\v61_gh\recycle_test_root';
  RunSuite(LRoot);
  WriteLn(Format('Studio job 10%% recycle tests: %d passed, %d failed', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
