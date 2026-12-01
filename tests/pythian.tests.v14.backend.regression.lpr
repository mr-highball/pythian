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
program V14BackendRegression;
{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.bus,
  pythian.echo,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.album.art,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.studio.jobs,
  pythian.tools.studio.xray;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function MakeGraph(const ARate: Integer): TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  LEcho: TEchoSettings;
  I: Integer;
begin
  for I := 0 to 6 do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 0.22;
  end;
  LSettings[6].Gain := 1.0;
  Result := TBusGraph.Create(ARate, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.0);
  LEcho := DefaultEchoSettings(ARate);
  LEcho.DelayFrames := 211;
  Result.AddEffect(6, TEchoEffect.Create(ARate, LEcho));
end;

function MakeStarter: TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  LPattern := nil;
  SetLength(LPattern, 8);
  for I := 0 to High(LPattern) do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 57 + (I div 2) * 2;
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

function MakeMotifBank: TLearnedMotifBank;
var
  M, S: Integer;
begin
  Result := DefaultLearnedMotifBank;
  Result.Valid := True;
  Result.SourcePhraseCount := 12;
  Result.OriginSummary := 'v14-regression-motifs';
  SetLength(Result.Motifs, 3);
  for M := 0 to 2 do
  begin
    Result.Motifs[M] := Default(TLearnedMotifItem);
    Result.Motifs[M].Weight := 1.0 + M * 0.25;
    Result.Motifs[M].SourceTag := 'motif-' + IntToStr(M);
    Result.Motifs[M].ActiveSteps := 8;
    Result.Motifs[M].RestSteps := 8;
    Result.Motifs[M].DistinctPitches := 4;
    Result.Motifs[M].MeanInterval := 2.5;
    for S := 0 to 15 do
    begin
      if (S mod 2) = 0 then
      begin
        Result.Motifs[M].Action[S] := lmsAttack;
        Result.Motifs[M].RelSemitone[S] := ((S div 2) + M * 2) mod 12;
        Result.Motifs[M].Accent[S] := 90;
      end
      else
      begin
        Result.Motifs[M].Action[S] := lmsHold;
        Result.Motifs[M].RelSemitone[S] := ((S div 2) + M * 2) mod 12;
        Result.Motifs[M].Accent[S] := 72;
      end;
    end;
  end;
  for M := 0 to StyleRoleCount - 1 do
    Result.RoleWeights[M] := 1.0;
  Result.RoleWeights[SL_ROLE_LEARNED_MOTIF] := 4.0;
  Result.RoleWeights[SL_ROLE_BLUES_VOCAL] := 3.0;
  Result.RoleWeights[SL_ROLE_SOLO_FLURRY] := 3.0;
  for M := 0 to StyleDensCount - 1 do
    Result.DensityWeights[M] := 1.0;
end;

procedure TestProductionGraphOverflowSafe;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOpts: TInstrumentalStreamOptions;
  LBlock: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LPeak: Double;
  LPass, I: Integer;
  LFramesTotal: Int64;
begin
  { Pass 0: Rock guitar profile (triggers rock-kit drum humanizer + learned motifs +
            macro chapter >= 1 boundary > 64 bars + seed 2026)
    Pass 1: Electronic synth profile + near-max UI seed (2147483000) }
  for LPass := 0 to 1 do
  begin
    LStarter := MakeStarter;
    LGraph := MakeGraph(8000);
    LStream := nil;
    try
      { Fast 8 kHz stream with TempoMicroseconds=150000 => ~600 frames/cell,
        ~560 cells (~70 bars) so EnsureMacroGraphsForBar crosses the 64-bar chapter boundary! }
      LOpts := DefaultInstrumentalStreamOptions(340000);
      LOpts.TempoMicroseconds := 150000;
      LOpts.StepTicks := 240;
      LOpts.TicksPerQuarter := 480;
      LOpts.TailFrames := 400;
      LOpts.SegmentCells := 16;
      LOpts.EnableProductionGraph := True;
      LOpts.AcousticProfile := DefaultAcousticProfile;
      LOpts.AcousticProfile.Valid := True;
      if LPass = 0 then
      begin
        LOpts.Seed := 2026;
        LOpts.AcousticProfile.TimbreFamily := atfRockGuitar;
        LOpts.AcousticProfile.Grit01 := 0.55;
        LOpts.AcousticProfile.Punch01 := 0.72;
        LOpts.AcousticProfile.SpaceTail01 := 0.35;
      end
      else
      begin
        LOpts.Seed := 2147483000;
        LOpts.AcousticProfile.TimbreFamily := atfElectronicSynth;
        LOpts.AcousticProfile.Grit01 := 0.20;
        LOpts.AcousticProfile.Punch01 := 0.50;
        LOpts.AcousticProfile.SpaceTail01 := 0.65;
      end;
      LOpts.LearnedMotifs := MakeMotifBank;

      LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
        LStarter.CopyPercussion(8000), LGraph, LOpts, LStarter.ContextModel);
      LBlock := nil;
      LTaps := nil;
      LPeak := 0.0;
      LFramesTotal := 0;
      while LStream.ReadOutputs(2048, [6], LBlock, LTaps) do
      begin
        Inc(LFramesTotal, Length(LBlock) div 2);
        for I := 0 to High(LBlock) do
        begin
          Check(not IsNan(LBlock[I]) and not IsInfinite(LBlock[I]),
            'Production stream produced finite PCM');
          if Abs(LBlock[I]) > LPeak then LPeak := Abs(LBlock[I]);
        end;
      end;
      Check(LStream.State = issCompleted, 'Production stream completed without EIntOverflow');
      Check(LFramesTotal = LStream.FrameCount, 'Production stream rendered exact frame count');
      Check(LStream.PlannedCells >= 520, 'Multi-chapter stream spanned > 64 bars (512+ cells)');
      Check(LPeak > 0.001, 'Production stream produced audible signal');
    finally
      LStream.Free;
      LGraph.Free;
      LStarter.Free;
    end;
  end;
end;

procedure TestAlbumArtAndMacroSolversOverflowSafe;
var
  LCfg: TWfcAlbumArtConfig;
  LArt: TWfcAlbumArtResult;
  LProf: TAcousticProfile;
  LProdRes: TProductionPlan;
  LPhraseOpts: TPhraseGraphOptions;
  LPhraseRes: TPhrasePlan;
  I: Integer;
begin
  for I := 0 to 3 do
  begin
    LCfg := DefaultWfcAlbumArtConfig('rock/track-v14-' + IntToStr(I), 'rock', 'track', I * 997, 'reg');
    LArt := GenerateWfcAlbumArt(LCfg);
    Check(LArt.Solved and (Length(LArt.Svg) > 200), 'Album art solved under -Co -Cr');
  end;

  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProdRes := SolveWfcProductionPlan(32, LProf, 2147483000);
  Check(LProdRes.Solved and (Length(LProdRes.Bars) = 32), 'Production graph solved with high seed');

  LPhraseOpts := DefaultPhraseGraphOptions(32, 2147483000, LProf, LProdRes);
  LPhraseRes := SolvePhrasePlan(LPhraseOpts);
  Check(LPhraseRes.Solved and (Length(LPhraseRes.Phrases) = 16), 'Phrase graph solved with high seed');
end;

procedure TestFailureSanitizationAndPathRedaction;
var
  S, LLong: String;
  I: Integer;
begin
  S := SanitizeStudioFailureText('EIntOverflow', 'Arithmetic overflow');
  Check((Pos('EIntOverflow', S) > 0) and (Pos('Arithmetic overflow', S) > 0),
    'Arithmetic overflow yields clear actionable math message');
  Check(Pos(LegacyGenericStudioFailureMessage, S) = 0,
    'Never returns opaque legacy generic message');

  S := SanitizeStudioFailureLine('EIntOverflow: Arithmetic overflow');
  Check((Pos('EIntOverflow', S) > 0) and (Pos('Arithmetic overflow', S) > 0),
    'SanitizeStudioFailureLine parses exception class prefix');

  S := SanitizeStudioFailureText('EFOpenError',
    'Unable to open file "D:\Docs\GitHub\pythian-operator-phone-20260930\catalog\studio\jobs\x\secret.wav"');
  Check((Pos('D:\', S) = 0) and (Pos('pythian-operator-phone', S) = 0) and (Pos('catalog', S) = 0),
    'Redacts quoted Windows host path');
  Check(Pos('"secret.wav"', S) > 0, 'Preserves safe filename leaf for quoted Windows path');

  S := SanitizeStudioFailureText('EInOutError',
    'Cannot write E:/CodexWork/pythian/runs/stage/mix.wav.');
  Check((Pos('E:/', S) = 0) and (Pos('CodexWork', S) = 0) and (Pos('mix.wav.', S) > 0),
    'Redacts unquoted forward-slash Windows drive path');

  S := SanitizeStudioFailureText('EFOpenError',
    'Missing \\fileserver01\private\music\take.flac');
  Check((Pos('fileserver01', S) = 0) and (Pos('private', S) = 0) and (Pos('take.flac', S) > 0),
    'Redacts UNC host path');

  S := SanitizeStudioFailureText('EFOpenError',
    'Failed opening /home/operator/music/rock/clip.wav: permission denied');
  Check((Pos('/home/', S) = 0) and (Pos('operator', S) = 0) and (Pos('clip.wav', S) > 0),
    'Redacts Unix absolute host path');

  S := SanitizeStudioFailureText('EAudio',
    'This saved style needs the Studio three-voice/three-drum layout at 24 kHz');
  Check(S = 'This saved style needs the Studio three-voice/three-drum layout at 24 kHz',
    'Preserves non-path slash prose verbatim');

  LLong := '';
  for I := 1 to 40 do LLong := LLong + '0123456789';
  S := SanitizeStudioFailureText('EAudio', LLong);
  Check((Length(S) <= 256) and (Copy(S, Length(S) - 2, 3) = '...'),
    'Clamps overly long error text to 256 chars with ellipsis');
end;

procedure WriteJobFixture(const ACatalogRoot, AJobId, AKind, AStatus, AErrMsg: String;
  const AReqExtra, AResObj: TJSONObject; const AFailureTxt: String;
  const AWriteStaleSummary: Boolean; const ATimestampAge: LongInt);
var
  LDir, LReqPath, LEvtPath, LSumPath, LFailPath: String;
  LReq, LEvt, LSum: TJSONObject;
  LHash: String;
  LStream: TFileStream;
  LTxt: RawByteString;
begin
  LDir := StudioJobDirectory(ACatalogRoot, AJobId);
  Check(ForceDirectories(LDir), 'Create job fixture directory');
  LReq := TJSONObject.Create;
  try
    LReq.Add('format', StudioJobWriteFormat);
    LReq.Add('job_id', AJobId);
    LReq.Add('kind', AKind);
    LReq.Add('project_id', 'proj-reg');
    LReq.Add('project_revision', 1);
    LReq.Add('project_snapshot_sha256', StringOfChar('a', 64));
    if AReqExtra <> nil then
    begin
      if AReqExtra.Find('duration_ms') <> nil then
        LReq.Add('duration_ms', AReqExtra.Int64s['duration_ms']);
    end;
    LReq.Add('worker_seconds', StudioJobRuntimeSeconds(AKind));
    LHash := StudioTextHash(LReq.AsJSON);
    LReq.Add('request_sha256', LHash);
    LReqPath := LDir + PathDelim + 'request.json';
    WriteStudioJSONNew(LReqPath, LReq);
    FileSetDate(LReqPath, ATimestampAge);
  finally
    LReq.Free;
  end;

  LEvt := TJSONObject.Create;
  try
    LEvt.Add('format', StudioJobFormat);
    LEvt.Add('job_id', AJobId);
    LEvt.Add('kind', AKind);
    LEvt.Add('request_sha256', LHash);
    LEvt.Add('event_revision', 2);
    LEvt.Add('status', AStatus);
    LEvt.Add('stage', AStatus);
    LEvt.Add('done', 1);
    LEvt.Add('total', 1);
    LEvt.Add('cancel_requested', False);
    if AResObj <> nil then
      LEvt.Add('results', AResObj.Clone)
    else
      LEvt.Add('results', TJSONObject.Create);
    if AStatus = 'failed' then
      LEvt.Add('error_code', 'worker_failure')
    else
      LEvt.Add('error_code', '');
    LEvt.Add('error_message', AErrMsg);
    LEvt.Add('project_id', 'proj-reg');
    LEvtPath := LDir + PathDelim + '00000002.event.json';
    WriteStudioJSONNew(LEvtPath, LEvt);

    if AWriteStaleSummary then
    begin
      { Simulate pre-v14 summary.json lacking duration_ms and created_at_ms }
      LSum := TJSONObject(LEvt.Clone);
      try
        LSum.Delete('results');
        LSum.Add('completed_render_count', 0);
        LSum.Add('maximum_worker_seconds', MaximumStudioSessionSeconds);
        LSumPath := LDir + PathDelim + 'summary.json';
        ReplaceStudioJSON(LSumPath, LSum);
      finally
        LSum.Free;
      end;
    end;
  finally
    LEvt.Free;
  end;

  if AFailureTxt <> '' then
  begin
    LFailPath := LDir + PathDelim + 'failure.txt';
    LStream := TFileStream.Create(LFailPath, fmCreate);
    try
      LTxt := RawByteString(AFailureTxt);
      LStream.WriteBuffer(LTxt[1], Length(LTxt));
    finally
      LStream.Free;
    end;
  end;
end;

procedure TestJobSummaryDurationOrderingAndLegacyErrorEnrichment(const ATempRoot: String);
var
  LRes, LOut, LCache, LOldProv, LReport, LRow, LXRay: TJSONObject;
  LOuts: TJSONArray;
  LJobs: TJSONArray;
  LBaseDate: TDateTime;
  LDir, LEvtBefore, LEvtAfter: String;
  LF: TStringList;
begin
  LBaseDate := EncodeDate(2026, 11, 30) + EncodeTime(12, 0, 0, 0);

  { 1. Oldest job (alphabetically LAST: z-job-first): completed instrumental job with
       EXACT output frame_count = 822504 @ 24000 Hz (~34271 ms) and NO request.duration_ms,
       plus a stale pre-v14 summary.json AND stale provenance-cache.json missing duration_ms! }
  LRes := TJSONObject.Create;
  try
    LOuts := TJSONArray.Create;
    LOut := TJSONObject.Create;
    LOut.Add('frame_count', Int64(822504));
    LOut.Add('sample_rate', 24000);
    LOut.Add('wav_sha256', StringOfChar('b', 64));
    LOut.Add('wav_bytes', Int64(822504 * 4 + 44));
    LOuts.Add(LOut);
    LRes.Add('outputs', LOuts);
    WriteJobFixture(ATempRoot, 'z-job-first', 'instrumental_generate', 'completed', '',
      nil, LRes, '', True, DateTimeToFileDate(LBaseDate));
  finally
    LRes.Free;
  end;
  { Write a stale provenance-cache.json lacking duration_ms }
  LDir := StudioJobDirectory(ATempRoot, 'z-job-first');
  LCache := TJSONObject.Create;
  try
    LOldProv := TJSONObject.Create;
    LOldProv.Add('format', 'pythian.studio.job.provenance.v1');
    LOldProv.Add('job_id', 'z-job-first');
    LOldProv.Add('duration_sec', 0);
    LCache.Add('format', 'pythian.studio.provenance.cache.v1');
    LCache.Add('cache_status', 'completed');
    LCache.Add('cache_rev', 2);
    LCache.Add('cache_meta_ms', Int64(0));
    LCache.Add('provenance', LOldProv);
    ReplaceStudioJSON(LDir + PathDelim + 'provenance-cache.json', LCache);
  finally
    LCache.Free;
  end;

  { 2. Middle job (alphabetically FIRST: a-job-second): non-instrumental library_prepare }
  WriteJobFixture(ATempRoot, 'a-job-second', 'library_prepare', 'completed', '',
    nil, nil, '', True, DateTimeToFileDate(LBaseDate + (60.0 / 86400.0)));

  { 3. Newest job (alphabetically MIDDLE: m-job-third): historical failed job with
       LegacyGenericStudioFailureMessage in event.json + EIntOverflow in failure.txt }
  WriteJobFixture(ATempRoot, 'm-job-third', 'instrumental_generate', 'failed',
    LegacyGenericStudioFailureMessage, nil, nil,
    'EIntOverflow: Arithmetic overflow', True,
    DateTimeToFileDate(LBaseDate + (120.0 / 86400.0)));

  LF := TStringList.Create;
  try
    LF.LoadFromFile(StudioJobDirectory(ATempRoot, 'm-job-third') + PathDelim + '00000002.event.json');
    LEvtBefore := LF.Text;
  finally
    LF.Free;
  end;

  LReport := ListStudioJobs(ATempRoot);
  try
    EnrichStudioJobsWithProvenance(ATempRoot, LReport);
    LJobs := LReport.Arrays['jobs'];
    Check(LJobs.Count = 3, 'All 3 fixture jobs listed');

    { Verify chronological ascending order (oldest -> newest) regardless of job_id prefix! }
    Check(LJobs.Objects[0].Strings['job_id'] = 'z-job-first', 'Job 0 is oldest chronologically');
    Check(LJobs.Objects[1].Strings['job_id'] = 'a-job-second', 'Job 1 is middle chronologically');
    Check(LJobs.Objects[2].Strings['job_id'] = 'm-job-third', 'Job 2 is newest chronologically');

    { Verify created_at_ms > 0 on ALL job kinds including non-instrumental library_prepare }
    Check(LJobs.Objects[0].Get('created_at_ms', Int64(0)) > 0, 'Completed instrumental job has created_at_ms');
    Check(LJobs.Objects[1].Get('created_at_ms', Int64(0)) > 0, 'Non-instrumental job has created_at_ms');
    Check(LJobs.Objects[2].Get('created_at_ms', Int64(0)) > 0, 'Failed job has created_at_ms');
    Check(LJobs.Objects[0].Get('created_at_ms', Int64(0)) < LJobs.Objects[1].Get('created_at_ms', Int64(0)),
      'Timestamps strictly increasing 0 < 1');
    Check(LJobs.Objects[1].Get('created_at_ms', Int64(0)) < LJobs.Objects[2].Get('created_at_ms', Int64(0)),
      'Timestamps strictly increasing 1 < 2');

    { Verify completed instrumental job backfilled exact duration_ms both top-level and in provenance }
    LRow := LJobs.Objects[0];
    Check(LRow.Get('duration_ms', Int64(0)) = 34271,
      'Completed instrumental job top-level duration_ms = 34271 (got ' +
      IntToStr(LRow.Get('duration_ms', Int64(0))) + ')');
    Check((LRow.Find('provenance') <> nil) and
      (LRow.Objects['provenance'].Get('duration_ms', Int64(0)) = 34271) and
      (LRow.Objects['provenance'].Get('duration_sec', Int64(0)) = 34),
      'Provenance cache regenerated with duration_ms=34271 and duration_sec=34');

    { Verify legacy failed job got actionable error_message without mutating immutable event.json }
    LRow := LJobs.Objects[2];
    Check((Pos('EIntOverflow', LRow.Get('error_message', '')) > 0) and
      (Pos(LegacyGenericStudioFailureMessage, LRow.Get('error_message', '')) = 0),
      'Failed job listing enriched with actionable failure.txt detail');
  finally
    LReport.Free;
  end;

  { Verify X-Ray also surfaces enriched failure detail }
  LXRay := ReadStudioJobXRay(ATempRoot, 'm-job-third');
  try
    Check((Pos('EIntOverflow', LXRay.Get('error_message', '')) > 0) and
      (Pos('EIntOverflow', LXRay.Objects['extraction'].Get('diagnosis', '')) > 0) and
      (Pos('EIntOverflow', LXRay.Objects['wfc_graph'].Get('diagnosis', '')) > 0),
      'ReadStudioJobXRay surfaces enriched actionable failure message');
  finally
    LXRay.Free;
  end;

  { Verify X-Ray duration_ms on completed job without request.duration_ms }
  LXRay := ReadStudioJobXRay(ATempRoot, 'z-job-first');
  try
    Check(LXRay.Get('duration_ms', Int64(0)) = 34271,
      'ReadStudioJobXRay computes duration_ms=34271 from outputs[0]');
  finally
    LXRay.Free;
  end;

  { Confirm immutable event receipt was NOT touched }
  LF := TStringList.Create;
  try
    LF.LoadFromFile(StudioJobDirectory(ATempRoot, 'm-job-third') + PathDelim + '00000002.event.json');
    LEvtAfter := LF.Text;
    Check(LEvtBefore = LEvtAfter, 'Immutable event receipt remained untouched');
  finally
    LF.Free;
  end;
end;

var
  LTempRoot: String;
  LGuid: TGUID;
begin
  CreateGUID(LGuid);
  if ParamCount >= 1 then
    LTempRoot := ExcludeTrailingPathDelimiter(ParamStr(1))
  else
    LTempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
      'pythian-v14-reg-' + IntToStr(GetTickCount64);
  Check(ForceDirectories(LTempRoot), 'Create temp catalog root');

  TestProductionGraphOverflowSafe;
  TestAlbumArtAndMacroSolversOverflowSafe;
  TestFailureSanitizationAndPathRedaction;
  TestJobSummaryDurationOrderingAndLegacyErrorEnrichment(LTempRoot);

  WriteLn('v14 backend regression passed (', GChecks, ' checks)');
end.
