(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian_tests_style_pair;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  fpjson,
  pythian.audio,
  pythian.hash,
  pythian.tools.json,
  pythian.tools.studio.jobs,
  pythian.tools.studio.style.pair;

var
  GPassed, GFailed: Integer;

procedure Check(const ACond: Boolean; const ALabel: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', ALabel);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', ALabel);
  end;
end;

function ParseObj(const ASrc: String): TJSONObject;
var
  LD: TJSONData;
begin
  LD := ParseNativeJSON(ASrc);
  if not (LD is TJSONObject) then
  begin
    LD.Free;
    raise EAudio.Create('Expected JSON object');
  end;
  Result := TJSONObject(LD);
end;

function MakeBaseRequest(const AJobId, AProjId, AExtraMg: String;
  const AReordered: Boolean = False; const ASeed: Integer = 2026;
  const AClipEnd: Int64 = 5760000; const AWeight: Integer = 4;
  const ALevels: String = '[86,82,74,86,80,56]';
  const AInsts: String = '["auto","auto","auto"]'): TJSONObject;
var
  LMgPart, LText: String;
begin
  if AExtraMg <> '' then LMgPart := ',"multi_graph":' + AExtraMg else LMgPart := '';
  if not AReordered then
    LText := Format(
      '{"format":"pythian.studio.job.write.v1","job_id":"%s","kind":"instrumental_generate",' +
      '"project_id":"%s","project_revision":1,"duration_ms":60000,"seeds":[%d],' +
      '"instrumental":{"tempo_bpm":116,"tonic":0,"cells":16,"instruments":%s,"levels":%s%s},' +
      '"project_snapshot":{"format":"pythian.studio.project.v1","project_id":"%s","revision":1,' +
      '"playlist":{"format":"pythian.studio.playlist.v1","items":[{"kind":"library",' +
      '"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",' +
      '"snapshot_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",' +
      '"sample_rate":48000,"frame_count":10000000,"influence":%d,"extent":"clips",' +
      '"classifications":["synth"],"clips":[{"start_frame":0,"end_frame":%d,"included":true}]}]}}}',
      [AJobId, AProjId, ASeed, AInsts, ALevels, LMgPart, AProjId, AWeight, AClipEnd])
  else
    LText := Format(
      '{"seeds":[%d],"duration_ms":60000,"kind":"instrumental_generate","job_id":"%s",' +
      '"format":"pythian.studio.job.write.v1","project_id":"%s","project_revision":9,' +
      '"project_snapshot":{"revision":9,"project_id":"%s","format":"pythian.studio.project.v1",' +
      '"playlist":{"items":[{"extent":"clips","influence":%d,"frame_count":10000000,"sample_rate":48000,' +
      '"clips":[{"included":true,"end_frame":%d,"start_frame":0}],"classifications":["SYNTH"],' +
      '"snapshot_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",' +
      '"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","kind":"library"}],' +
      '"format":"pythian.studio.playlist.v1"}},' +
      '"instrumental":{"levels":%s,"instruments":%s,"cells":16,"tonic":0,"tempo_bpm":116%s}}',
      [ASeed, AJobId, AProjId, AProjId, AWeight, AClipEnd, ALevels, AInsts, LMgPart]);
  Result := ParseObj(LText);
end;

function MakeBaseResult(const AModelSha, APlanSha, AWavSha: String;
  const AEvoSteps: Integer; const APhysOn: Boolean = True;
  const AQuality: String = 'studio'; const AKit: String = 'analog_808'): TJSONObject;
var
  LEvoJson, LPhysBool, LText: String;
begin
  if APhysOn then LPhysBool := 'true' else LPhysBool := 'false';
  if AEvoSteps > 0 then
    LEvoJson := Format(',"evolution":{"steps_requested":%d,"steps_completed":%d,' +
      '"total_cells":200,"total_cells_mutated":80,"graph2_bars_mutated":10,' +
      '"graph3_phrases_mutated":5,"graph4_bars_mutated":10}', [AEvoSteps, AEvoSteps])
  else
    LEvoJson := '';
  LText := Format(
    '{"model_sha256":"%s","plan_sha256":"%s","material_sha256":"%s",' +
    '"style_candidate":{"sha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"},' +
    '"settings":{"tempo_bpm":100,"instruments":["analog-bass","synth-pad","synth-lead"],"levels":[85,62,77,73,71,56]},' +
    '"physical_modeling":{"enabled":%s,"quality":"%s","sim_rate_hz":96000,' +
    '"drums":{"enabled":%s,"engine_mode":"wdf_analog_circuit","kit":"%s","sim_rate_hz":96000}},' +
    '"decisions":{"sha256":"%s"},"performed_decisions":{"sha256":"%s"},' +
    '"production_graph":{"seed":1001},"phrase_graph":{"seed":2002},' +
    '"outputs":[{"wav_sha256":"%s"}]%s}',
    [AModelSha, APlanSha, APlanSha, LPhysBool, AQuality, LPhysBool, AKit,
     APlanSha, APlanSha, AWavSha, LEvoJson]);
  Result := ParseObj(LText);
end;

function MakeBaseStream(const AGuard: Boolean = True): TJSONObject;
var
  LG: String;
begin
  if AGuard then LG := 'true' else LG := 'false';
  Result := ParseObj(
    '{"isolation":{"harmonic_clash_guard":' + LG +
    ',"disable_learned_groove":false,"disable_learned_motifs":false,' +
    '"disable_dynamic_voices":false,"match_phrase_backing":false}}');
end;

procedure ExpectReject(const ALeftReq, ARightReq: TJSONObject; const ALabel: String);
var
  LRejected: Boolean;
begin
  LRejected := False;
  try
    CompareStudioStyleTakeJSON(ALeftReq, nil, nil, ARightReq, nil, nil);
  except
    on EAudio do LRejected := True;
  end;
  Check(LRejected, ALabel);
end;

function FileSha(const APath: String): String;
var
  LFs: TFileStream;
begin
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    Result := Sha256Stream(LFs, LFs.Size);
  finally
    LFs.Free;
  end;
end;

procedure RunSuite;
var
  LLReq, LRReq, LLRes, LRRes, LLStr, LRStr, LJson: TJSONObject;
  LComp: TStylePairComparison;
  LRoot, LDirA, LDirB, LH1, LH2, LH3, LH4: String;
begin
  WriteLn('=== NS-3_style-pair_01 Comparator Regression Suite ===');

  { 1. Equal inputs with reordered keys, different job/project IDs, different output hashes }
  LLReq := MakeBaseRequest('job-alpha', 'proj-1', '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False);
  LRReq := MakeBaseRequest('job-beta', 'proj-99', '{"physical_quality":"studio","physical_drums":true,"physical_strings":true,"evolution_steps":0}', True);
  LLRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'aaaa', 'wav-left', 0);
  LRRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'bbbb', 'wav-right', 0);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.Valid and LComp.ControlsMatch, 'Reordered keys + different IDs + different output hashes match controls');
    Check(LComp.TreatmentDiffCount = 0, 'Equal pair reports zero treatment diffs');
    Check(LComp.ConfoundCount = 0, 'Equal pair reports zero control confounds');
    Check(LComp.ResultDiffCount >= 2, 'Output/plan hash differences are tracked strictly as results');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 2. Clean synthetic evolution-only pair (differs ONLY in evolution_steps 0 vs 1) }
  LLReq := MakeBaseRequest('job-e0', 'proj-e0', '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False);
  LRReq := MakeBaseRequest('job-e1', 'proj-e1', '{"evolution_steps":1,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False);
  LLRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'plan0', 'wav0', 0);
  LRRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'plan1', 'wav1', 1);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.IsCleanTreatmentPair, 'Synthetic evolution-only pair recognized as clean treatment pair');
    Check((LComp.TreatmentDiffCount = 2) and (LComp.ConfoundCount = 0) and (LComp.UnknownDefaultCount = 0),
      'Evolution-only pair isolates requested+effective evolution with 0 confounds and 0 unknowns');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 3. Confounded pair mirroring omitted multi_graph vs explicit evolution + physical overrides }
  LLReq := MakeBaseRequest('job-def', 'proj-def', '', False);
  LRReq := MakeBaseRequest('job-evo-phys', 'proj-ep', '{"evolution_steps":1,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False);
  LLRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'planA', 'wavA', 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'planB', 'wavB', 1, True, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(not LComp.IsCleanTreatmentPair, 'Confounded request pair is NOT reported as clean treatment pair');
    Check(LComp.ConfoundCount = 3, 'Detects all 3 requested rendering confounds (physical_strings, physical_drums, physical_quality)');
    Check(LComp.EffectiveConfoundCount = 0, 'Distinguishes effective runtime physical parity (0 effective confounds) from request confounds');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 4. Unknown defaults when stream/result metadata is missing }
  LLReq := MakeBaseRequest('job-u1', 'proj-u1', '', False);
  LRReq := MakeBaseRequest('job-u2', 'proj-u2', '', False);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, nil, nil, LRReq, nil, nil);
    Check(LComp.HasUnknownDefaults and (not LComp.ControlsMatch),
      'Missing result/stream metadata surfaces unknown defaults instead of claiming equality');
  finally
    LRReq.Free; LLReq.Free;
  end;

  { 5. Detect changed clip window, weight, seed, levels, instruments, and physical kit }
  LLReq := MakeBaseRequest('j1', 'p1', '', False, 2026, 5760000, 4, '[86,82,74,86,80,56]', '["auto","auto","auto"]');
  LRReq := MakeBaseRequest('j2', 'p2', '', False, 9999, 4800000, 8, '[80,82,74,86,80,56]', '["analog-bass","auto","auto"]');
  LLRes := MakeBaseResult('1111', 'p1', 'w1', 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult('2222', 'p2', 'w2', 0, False, 'draft', 'live_rock');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(False);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.ConfoundCount >= 9, 'Detects changed clip span, weight, seed, levels, instruments, model, physical kit/quality and guard');
    LJson := EncodeStylePairComparisonJSON(LComp);
    try
      Check(LJson.Get('format', '') = 'pythian.studio.style.pair.v1', 'Encodes canonical JSON receipt');
      Check(Pos('CONFOUNDED', FormatStylePairComparisonText(LComp)) > 0, 'Formats readable diagnostic report');
    finally
      LJson.Free;
    end;
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 6. Reject malformed/incomplete identities }
  LLReq := MakeBaseRequest('j-ok', 'p-ok', '');
  LRReq := ParseObj('{"format":"pythian.studio.job.write.v1","kind":"instrumental_generate","duration_ms":60000,"seeds":[1],"instrumental":{}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects missing playlist/style_source identity');
  finally
    LRReq.Free; LLReq.Free;
  end;

  LLReq := MakeBaseRequest('j-ok', 'p-ok', '');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_generate","duration_ms":60000,"seeds":[1],' +
    '"instrumental":{"levels":[80,80,80,80,80,80],"multi_graph":{"physical_quality":"bogus"}},' +
    '"project_snapshot":{"playlist":{"items":[{"kind":"library","id":"id1","snapshot_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","sample_rate":48000,"frame_count":48000,"influence":1,"extent":"whole"}]}}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects invalid physical_quality enum');
  finally
    LRReq.Free; LLReq.Free;
  end;

  { 6b. Strict snapshot_sha256, non-empty included clip span, and valid style_source identity }
  LLReq := MakeBaseRequest('j-ok', 'p-ok', '');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_generate","duration_ms":60000,"seeds":[1],' +
    '"instrumental":{"levels":[80,80,80,80,80,80]},' +
    '"project_snapshot":{"playlist":{"items":[{"kind":"library","id":"id1","snapshot_sha256":"not-a-sha","sample_rate":48000,"frame_count":48000,"influence":1,"extent":"whole"}]}}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects missing/invalid 64-hex playlist snapshot_sha256');
  finally
    LRReq.Free; LLReq.Free;
  end;

  LLReq := MakeBaseRequest('j-ok', 'p-ok', '');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_generate","duration_ms":60000,"seeds":[1],' +
    '"instrumental":{"levels":[80,80,80,80,80,80]},' +
    '"project_snapshot":{"playlist":{"items":[{"kind":"library","id":"id1","snapshot_sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","sample_rate":48000,"frame_count":48000,"influence":1,"extent":"clips","clips":[{"start_frame":0,"end_frame":48000,"included":false}]}]}}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects extent=clips with zero included=true spans');
  finally
    LRReq.Free; LLReq.Free;
  end;

  LLReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_style","duration_ms":60000,"seeds":[1],' +
    '"style_source":{"id":"style-1","sha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"}}');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_style","duration_ms":60000,"seeds":[1],' +
    '"style_source":{"id":"","sha256":"short"}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects empty style_source.id or malformed 64-hex style_source.sha256');
  finally
    LRReq.Free; LLReq.Free;
  end;

  LLReq := MakeBaseRequest('j-ok', 'p-ok', '');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_generate","duration_ms":60000,"seeds":[1],' +
    '"instrumental":{"levels":[80,80,80,80,80,80]},' +
    '"project_snapshot":{"playlist":{"items":[{"kind":"library","id":"id1","sample_rate":48000,"frame_count":48000,"influence":1,"extent":"clips","clips":[{"start_frame":2000,"end_frame":1000,"included":true}]}]}}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects inverted clip frame span (end <= start)');
  finally
    LRReq.Free; LLReq.Free;
  end;

  { 7. On-disk read-only job folder immutability check }
  LRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'pythian-style-pair-ro-test';
  ForceDirectories(LRoot);
  LDirA := StudioJobDirectory(LRoot, 'pair-ro-a');
  LDirB := StudioJobDirectory(LRoot, 'pair-ro-b');
  ForceDirectories(LDirA);
  ForceDirectories(LDirB);
  LLReq := MakeBaseRequest('pair-ro-a', 'p-a', '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}');
  LRReq := MakeBaseRequest('pair-ro-b', 'p-b', '{"evolution_steps":1,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}');
  LLRes := MakeBaseResult('1111', 'pA', 'wA', 0);
  LRRes := MakeBaseResult('1111', 'pB', 'wB', 1);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    ReplaceStudioJSON(LDirA + PathDelim + 'request.json', LLReq);
    ReplaceStudioJSON(LDirA + PathDelim + 'result.json', LLRes);
    ReplaceStudioJSON(LDirA + PathDelim + 'instrumental-stream-completed.json', LLStr);
    ReplaceStudioJSON(LDirB + PathDelim + 'request.json', LRReq);
    ReplaceStudioJSON(LDirB + PathDelim + 'result.json', LRRes);
    ReplaceStudioJSON(LDirB + PathDelim + 'instrumental-stream-completed.json', LRStr);
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  LH1 := FileSha(LDirA + PathDelim + 'request.json');
  LH2 := FileSha(LDirA + PathDelim + 'result.json');
  LH3 := FileSha(LDirB + PathDelim + 'request.json');
  LH4 := FileSha(LDirB + PathDelim + 'result.json');

  LComp := CompareStudioStyleTakeJobs(LRoot, 'pair-ro-a', 'pair-ro-b');
  Check(LComp.IsCleanTreatmentPair, 'CompareStudioStyleTakeJobs reads job folders and verifies clean treatment pair');
  Check((FileSha(LDirA + PathDelim + 'request.json') = LH1) and
        (FileSha(LDirA + PathDelim + 'result.json') = LH2) and
        (FileSha(LDirB + PathDelim + 'request.json') = LH3) and
        (FileSha(LDirB + PathDelim + 'result.json') = LH4),
        'Read-only comparison leaves both job directories bit-identical');

  { 8. Saved-style (instrumental_style) clean treatment pair with top-level multi_graph }
  LLReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"st-a","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_source":{"id":"style-x","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","settings":{"tempo_bpm":112,"tonic":0,"cells":16,"instruments":["auto","auto","auto"],"levels":[86,82,74,86,80,56]}},' +
    '"multi_graph":{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"st-b","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_source":{"id":"style-x","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","settings":{"tempo_bpm":112,"tonic":0,"cells":16,"instruments":["auto","auto","auto"],"levels":[86,82,74,86,80,56]}},' +
    '"multi_graph":{"evolution_steps":1,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LLRes := MakeBaseResult('aaaa', 'pA', 'wA', 0, False, 'studio', 'analog_808');
  LRRes := MakeBaseResult('aaaa', 'pB', 'wB', 1, False, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.IsCleanTreatmentPair and (LComp.ConfoundCount = 0) and (LComp.UnknownDefaultCount = 0),
      'Saved-style (instrumental_style) pair with top-level multi_graph verifies clean treatment parity');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 9. Direct-blend instrumental_style pair (style_source.kind="blend", id="", parents[], top-level style_blend) }
  LLReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"bl-a","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_blend":{"right_style_id":"style-b","groove_weight":0.5,"enrichment":50},' +
    '"style_source":{"id":"","kind":"blend","sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",' +
    '"parents":[{"id":"style-a","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},' +
    '{"id":"style-b","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}],' +
    '"settings":{"tempo_bpm":100,"tonic":0,"cells":16,"instruments":["auto","auto","auto"],"levels":[86,82,74,86,80,56]}},' +
    '"multi_graph":{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"bl-b","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_blend":{"right_style_id":"style-b","groove_weight":0.5,"enrichment":50},' +
    '"style_source":{"id":"","kind":"blend","sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",' +
    '"parents":[{"id":"style-a","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},' +
    '{"id":"style-b","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}],' +
    '"settings":{"tempo_bpm":100,"tonic":0,"cells":16,"instruments":["auto","auto","auto"],"levels":[86,82,74,86,80,56]}},' +
    '"multi_graph":{"evolution_steps":1,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LLRes := MakeBaseResult('dddd', 'pA', 'wA', 0, False, 'studio', 'analog_808');
  LRRes := MakeBaseResult('dddd', 'pB', 'wB', 1, False, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.IsCleanTreatmentPair and (LComp.ConfoundCount = 0) and (LComp.UnknownDefaultCount = 0),
      'Direct-blend instrumental_style pair (kind=blend, id="", parents[], top-level style_blend) validates cleanly');
    { Changing top-level style_blend must be caught as a confound! }
    LRReq.Objects['style_blend'].Floats['groove_weight'] := 0.75;
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check((not LComp.IsCleanTreatmentPair) and (LComp.ConfoundCount >= 1),
      'Direct-blend pair flags changed top-level style_blend ratio as confound');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { Direct-blend with missing/malformed parent sha256 rejected cleanly }
  LLReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_style","duration_ms":60000,"seeds":[1],' +
    '"style_source":{"id":"","kind":"blend","sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",' +
    '"parents":[{"id":"style-a","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},' +
    '{"id":"style-b","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}}');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","kind":"instrumental_style","duration_ms":60000,"seeds":[1],' +
    '"style_source":{"id":"","kind":"blend","sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",' +
    '"parents":[{"id":"style-a","sha256":"short"},{"id":"style-b","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}}');
  try
    ExpectReject(LLReq, LRReq, 'Rejects direct-blend style_source with malformed parent sha256');
  finally
    LRReq.Free; LLReq.Free;
  end;

  WriteLn(Format('=== SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end;

begin
  try
    RunSuite;
  except
    on E: Exception do
    begin
      WriteLn('FATAL: ', E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.
