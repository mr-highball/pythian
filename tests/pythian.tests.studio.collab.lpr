(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.studio.collab;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.text,
  pythian.tools.json,
  pythian.wave,
  pythian.tools.studio.collab,
  pythian.tools.studio.metrics,
  pythian.tools.studio.mcp.schema;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

procedure RemoveDirRecursive(const ADir: String);
var
  SR: TSearchRec;
  LBase: String;
begin
  if not DirectoryExists(ADir) then Exit;
  LBase := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(LBase + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then
        RemoveDirRecursive(LBase + SR.Name)
      else
        SysUtils.DeleteFile(LBase + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(ADir);
end;

procedure CheckStoredReviews;
var
  LLegacy, LExpected, LModern: RawByteString;
  LResult: TJSONData;
  LFailed: Boolean;

  procedure Reject(const ABytes: RawByteString; const AMessage: String);
  begin
    LFailed := False;
    try
      ParseStoredReviewJSON(ABytes).Free;
    except
      on E: Exception do LFailed := True;
    end;
    AssertTrue(LFailed, AMessage);
  end;

begin
  { Both the musical symbol and the Japanese character include bytes
    that would be mangled by a global Windows code-page conversion. }
  LModern := ScalarText($1D157) + ScalarText($65E5) + ScalarText($2014);
  LLegacy := '{"reviews":[{"title":"' + LModern + #$97 + 'bass' + #$85 + '"}]}';
  LExpected := LModern + ScalarText($2014) + 'bass' + ScalarText($2026);
  LResult := ParseStoredReviewJSON(LLegacy);
  try
    AssertTrue(RawByteString(TJSONObject(LResult).Arrays['reviews'].Objects[0].Strings['title']) =
      LExpected, 'Legacy punctuation decoded once alongside valid multi-byte text');
    LModern := WriteNativeJSON(LResult, 1024);
  finally
    LResult.Free;
  end;
  LResult := ParseStoredReviewJSON(LModern);
  try
    AssertTrue(WriteNativeJSON(LResult, 1024) = LModern,
      'Already-canonical reviews remain byte stable');
  finally
    LResult.Free;
  end;
  LFailed := False;
  try
    ParseNativeJSON(LLegacy).Free;
  except
    on E: ETextValidation do LFailed := True;
  end;
  AssertTrue(LFailed, 'New submissions still require canonical UTF-8');
  Reject('{"title":"x' + #$97#$E2#$82 + '"}', 'Reject incomplete UTF-8 after legacy text');
  Reject('{"title":"x' + #$FF + '"}', 'Reject unsupported invalid bytes');
  Reject('{"title":"x' + #$97 + '\uD800"}', 'Reject invalid escapes in migrated text');
end;

procedure RunCollabTests(const ARoot: String);
var
  LCfg, LStatus, LSum, LOut, LGate, LProdView, LPullSelf, LPullRev: TJSONObject;
  LCmtReq, LCmtRes, LCloseReq, LCloseRes, LListRes, LRelReq, LRelRes, LWithReq, LWithRes: TJSONObject;
  LRid, LRid2, LRid3, LRid4: String;
  LBlocked: Boolean;
begin
  WriteLn('=== 1. Multi-Collaborator Mode & Review Gate Engine ===');

  { Default config is OFF }
  LStatus := GetStudioCollabStatus(ARoot);
  try
    AssertTrue(not LStatus.Get('enabled', True), 'Collab mode defaults to OFF');
    AssertTrue(Abs(LStatus.Get('timeout_minutes', 0.0) - 15.0) < 0.01, 'Default timeout is 15 minutes');
    AssertTrue(LStatus.Find('gated_operations') = nil, '[MCP-01] Status omits duplicated root gated_operations');
    AssertTrue((LStatus.Find('config') <> nil) and (LStatus.Objects['config'].Find('gated_operations') <> nil),
      '[MCP-01] Status retains canonical config.gated_operations');
    AssertTrue(not IsStudioCollabGated(ARoot, 'generate'), 'Gated check returns False when OFF');
  finally
    LStatus.Free;
  end;

  { Enable with operator config }
  LCfg := TJSONObject.Create([
    'enabled', True,
    'timeout_minutes', 10.5,
    'allow_self_review', False,
    'updated_by', 'operator-test'
  ]);
  try
    LStatus := SaveStudioCollabConfig(ARoot, LCfg);
    try
      AssertTrue(LStatus.Get('enabled', False), 'Collab mode turns ON');
      AssertTrue(Abs(LStatus.Get('timeout_minutes', 0.0) - 10.5) < 0.01, 'Arbitrary fractional timeout 10.5m persisted');
      AssertTrue(IsStudioCollabGated(ARoot, 'generate'), 'generate is gated when ON');
      AssertTrue(IsStudioCollabGated(ARoot, 'inpaint'), 'inpaint is gated when ON');
    finally
      LStatus.Free;
    end;
  finally
    LCfg.Free;
  end;

  { Producer submits locked artifact }
  LSum := TJSONObject.Create(['job_id', 'music-demo-001', 'duration_seconds', 60]);
  LOut := TJSONObject.Create(['job_id', 'music-demo-001', 'status', 'completed', 'secret_payload', 'hold-until-reviewed']);
  try
    LGate := CreateStudioCollabReview(ARoot, 'producer-alpha', 'generate',
      'Stoner Rock Take #1', LSum, LOut, 0.0);
  finally
    LSum.Free;
    LOut.Free;
  end;
  try
    LRid := LGate.Get('review_id', '');
    AssertTrue(LRid <> '', 'Created durable review gate ID: ' + LRid);
    AssertTrue(LGate.Get('state', '') = 'pending_review', 'New gate enters pending_review');
    AssertTrue(not LGate.Get('lock_released', True), 'New gate lock_released is False');
  finally
    LGate.Free;
  end;

  { Producer cannot see locked output before release }
  LProdView := GetStudioCollabReview(ARoot, LRid, 'producer-alpha', 'producer');
  try
    AssertTrue(not LProdView.Get('lock_released', True), 'Producer sees lock_released=False while pending');
    AssertTrue(LProdView.Find('output') = nil, 'Producer does NOT receive locked output before release');
  finally
    LProdView.Free;
  end;

  { Anti-self-review guard prevents producer-alpha from claiming its own artifact }
  LPullSelf := PullStudioCollabPending(ARoot, 'producer-alpha', True, '', '');
  try
    AssertTrue(not LPullSelf.Get('found', True), 'Anti-self-review guard blocks producer from pulling own review');
  finally
    LPullSelf.Free;
  end;

  { Collaborator pulls and atomically claims }
  LPullRev := PullStudioCollabPending(ARoot, 'collab-critic', True, '', '');
  try
    AssertTrue(LPullRev.Get('found', False), 'Collaborator pulls pending review');
    AssertTrue(LPullRev.Get('state', '') = 'in_review', 'Claimed review moves to in_review');
    AssertTrue(LPullRev.Get('claimed_by', '') = 'collab-critic', 'Reviewer recorded as collab-critic');
    AssertTrue(LPullRev.Find('output_preview') <> nil, 'Collaborator receives output_preview to audit');
  finally
    LPullRev.Free;
  end;

  { Collaborator posts anchored comment }
  LCmtReq := TJSONObject.Create([
    'agent_id', 'collab-critic',
    'role', 'collaborator',
    'severity', 'suggestion',
    'part', 'lead',
    'bar_start', 4,
    'bar_end', 7,
    'body', 'Lead guitar buzzes slightly in bars 5-8; try warm_fuzz preset or inpaint.'
  ]);
  try
    LCmtRes := AddStudioCollabComment(ARoot, LRid, LCmtReq);
    try
      AssertTrue(LCmtRes.Get('comment_count', 0) = 1, 'Comment persisted (count=1)');
    finally
      LCmtRes.Free;
    end;
  finally
    LCmtReq.Free;
  end;

  { Collaborator closes review & unlocks for producer }
  LCloseReq := TJSONObject.Create([
    'agent_id', 'collab-critic',
    'role', 'collaborator',
    'verdict', 'changes_requested',
    'summary', 'Great groove; polish lead bars 5-8.',
    'suggested_actions', TJSONArray.Create(['Inpaint lead bars 5-8', 'Try fuzz_vintage pedalboard'])
  ]);
  try
    LCloseRes := CloseStudioCollabReview(ARoot, LRid, LCloseReq);
    try
      AssertTrue(LCloseRes.Get('state', '') = 'closed', 'Review closed cleanly');
      AssertTrue(LCloseRes.Get('lock_released', False), 'Lock released immediately upon close');
      AssertTrue(LCloseRes.Find('verdict') = nil, '[MCP-11] Close response omits duplicate root verdict');
      AssertTrue(LCloseRes.Find('closing_summary') = nil, '[MCP-11] Close response omits duplicate root closing_summary');
      AssertTrue(LCloseRes.Objects['review'].Get('verdict', '') = 'changes_requested', 'Canonical review.verdict persisted');
    finally
      LCloseRes.Free;
    end;
  finally
    LCloseReq.Free;
  end;

  { Producer now receives BOTH unlocked output AND complete review }
  LProdView := GetStudioCollabReview(ARoot, LRid, 'producer-alpha', 'producer');
  try
    AssertTrue(LProdView.Get('lock_released', False), 'Producer sees lock_released=True after close');
    AssertTrue((LProdView.Find('output') <> nil) and
      (LProdView.Objects['output'].Get('secret_payload', '') = 'hold-until-reviewed'),
      'Producer receives exact unlocked output');
    AssertTrue(LProdView.Find('verdict') = nil, '[MCP-11] Producer view omits duplicate root verdict');
    AssertTrue(LProdView.Find('closing_summary') = nil, '[MCP-11] Producer view omits duplicate root closing_summary');
    AssertTrue(LProdView.Find('comments') = nil, '[MCP-11] Producer view omits duplicate root comments');
    AssertTrue(LProdView.Find('review') <> nil, 'Producer receives structured review object');
    AssertTrue(LProdView.Objects['review'].Get('verdict', '') = 'changes_requested', 'Producer receives canonical review.verdict');
    AssertTrue(LProdView.Objects['review'].Arrays['comments'].Count = 1, 'Producer receives collaborator comments');
    AssertTrue(LProdView.Objects['review'].Arrays['suggested_actions'].Count = 2, 'Producer receives suggested_actions');
  finally
    LProdView.Free;
  end;

  { Real arbitrary short-timeout auto-release test (0.02 min = 1.2s) }
  LCfg := TJSONObject.Create(['enabled', True, 'timeout_minutes', 0.02, 'updated_by', 'operator-timeout-test']);
  try
    LStatus := SaveStudioCollabConfig(ARoot, LCfg);
    LStatus.Free;
  finally
    LCfg.Free;
  end;

  LSum := TJSONObject.Create(['job_id', 'music-timeout-002']);
  LOut := TJSONObject.Create(['job_id', 'music-timeout-002', 'recovered_after_timeout', True]);
  try
    LGate := CreateStudioCollabReview(ARoot, 'producer-alpha', 'reperform',
      'Timeout Auto-Release Test', LSum, LOut, 0.0);
    LRid2 := LGate.Get('review_id', '');
    LGate.Free;
  finally
    LSum.Free;
    LOut.Free;
  end;

  WriteLn('  (waiting 1450 ms for 0.02-minute timeout expiration with no collaborator...)');
  Sleep(1450);
  LProdView := GetStudioCollabReview(ARoot, LRid2, 'producer-alpha', 'producer');
  try
    AssertTrue(LProdView.Get('state', '') = 'timed_out', 'Expired lock auto-transitions to timed_out');
    AssertTrue(LProdView.Get('lock_released', False), 'Expired lock sets lock_released=True');
    AssertTrue((LProdView.Find('output') <> nil) and
      LProdView.Objects['output'].Get('recovered_after_timeout', False),
      'Producer automatically recovers output when no collaborator responds in time');
  finally
    LProdView.Free;
  end;

  { Unclaim + Force-Release test }
  LSum := TJSONObject.Create(['job_id', 'music-rel-003']);
  LOut := TJSONObject.Create(['job_id', 'music-rel-003']);
  try
    LGate := CreateStudioCollabReview(ARoot, 'producer-alpha', 'master',
      'Unclaim & Force-Release Test', LSum, LOut, 10.0);
    LRid3 := LGate.Get('review_id', '');
    LGate.Free;
  finally
    LSum.Free;
    LOut.Free;
  end;
  LPullRev := PullStudioCollabPending(ARoot, 'collab-critic', True, '', LRid3);
  LPullRev.Free;

  LRelReq := TJSONObject.Create(['action', 'unclaim', 'agent_id', 'collab-critic', 'reason', 'Busy']);
  try
    LRelRes := ReleaseStudioCollabLock(ARoot, LRid3, LRelReq);
    try
      AssertTrue(LRelRes.Get('state', '') = 'pending_review', 'Unclaim returns lock to pending_review');
      AssertTrue(not LRelRes.Get('lock_released', True), 'Unclaim keeps lock held');
    finally
      LRelRes.Free;
    end;
  finally
    LRelReq.Free;
  end;

  LRelReq := TJSONObject.Create(['action', 'force_release', 'agent_id', 'operator', 'reason', 'Operator override']);
  try
    LRelRes := ReleaseStudioCollabLock(ARoot, LRid3, LRelReq);
    try
      AssertTrue(LRelRes.Get('state', '') = 'force_released', 'Force-release sets state=force_released');
      AssertTrue(LRelRes.Get('lock_released', False), 'Force-release unlocks output');
      AssertTrue(LRelRes.Find('verdict') = nil, '[MCP-11] Force-release omits duplicate root verdict');
      AssertTrue(LRelRes.Objects['review'].Get('verdict', '') = 'force_released', '[MCP-11] Force-release canonical review.verdict');
    finally
      LRelRes.Free;
    end;
  finally
    LRelReq.Free;
  end;

  { [MCP-08] Producer Withdraw test (authorized producer vs unauthorized collaborator) }
  LSum := TJSONObject.Create(['job_id', 'music-with-004']);
  LOut := TJSONObject.Create(['job_id', 'music-with-004', 'obsolete', True]);
  try
    LGate := CreateStudioCollabReview(ARoot, 'producer-alpha', 'generate',
      'Obsolete Take To Withdraw', LSum, LOut, 10.0);
    LRid4 := LGate.Get('review_id', '');
    LGate.Free;
  finally
    LSum.Free;
    LOut.Free;
  end;
  LPullRev := PullStudioCollabPending(ARoot, 'collab-critic', True, '', LRid4);
  LPullRev.Free;

  LBlocked := False;
  LWithReq := TJSONObject.Create(['agent_id', 'collab-critic', 'role', 'collaborator', 'reason', 'Unauthorized attempt']);
  try
    try
      LWithRes := WithdrawStudioCollabReview(ARoot, LRid4, LWithReq);
      LWithRes.Free;
    except
      on E: EAudio do LBlocked := True;
    end;
  finally
    LWithReq.Free;
  end;
  AssertTrue(LBlocked, '[MCP-08] Non-owner collaborator cannot withdraw producer review');

  LWithReq := TJSONObject.Create(['agent_id', 'producer-alpha', 'role', 'producer', 'reason', 'Superseded by newer take']);
  try
    LWithRes := WithdrawStudioCollabReview(ARoot, LRid4, LWithReq);
    try
      AssertTrue(LWithRes.Get('state', '') = 'withdrawn', '[MCP-08] Producer withdraws active in_review lock -> state=withdrawn');
      AssertTrue(LWithRes.Get('lock_released', False), '[MCP-08] Withdrawn lock sets lock_released=True');
      AssertTrue(LWithRes.Find('verdict') = nil, '[MCP-11] Withdrawn view omits duplicate root verdict');
      AssertTrue(LWithRes.Objects['review'].Get('verdict', '') = 'withdrawn', '[MCP-08] Withdrawn canonical review.verdict');
    finally
      LWithRes.Free;
    end;
  finally
    LWithReq.Free;
  end;

  LStatus := GetStudioCollabStatus(ARoot);
  try
    AssertTrue(LStatus.Objects['counts'].Get('withdrawn', 0) = 1, '[MCP-08] Status counts.withdrawn tracks withdrawn reviews');
  finally
    LStatus.Free;
  end;

  LListRes := ListStudioCollabReviews(ARoot, 'all', '', '', '', 20, 0);
  try
    AssertTrue(LListRes.Get('total', 0) = 4, 'ListStudioCollabReviews reports all 4 persisted reviews');
  finally
    LListRes.Free;
  end;
end;

procedure RunMetricsAndSchemaTests;
var
  LCat, LPr: TJSONObject;
  LTools, LRes, LPrompts: TJSONArray;
  LSeen: TStringList;
  I: Integer;
  LName: String;
  LDups: Boolean;
begin
  WriteLn('=== 2. Instrument & Pedalboard Catalog + MCP Schema Registry ===');
  LCat := BuildStudioInstrumentsAndRigsCatalog('', '', False);
  try
    AssertTrue(LCat.Get('instrument_count', 0) >= 100,
      'Instrument catalog exports >= 100 built-in instruments (' + IntToStr(LCat.Get('instrument_count', 0)) + ')');
    AssertTrue(LCat.Arrays['percussion_kits'].Count >= 7,
      'Percussion kits exported (' + IntToStr(LCat.Arrays['percussion_kits'].Count) + ')');
    AssertTrue(LCat.Arrays['tone_rig_presets'].Count >= 20,
      'Curated hardware pedalboard/amp presets exported (' + IntToStr(LCat.Arrays['tone_rig_presets'].Count) + ')');
  finally
    LCat.Free;
  end;

  LTools := BuildStudioMcpToolsList;
  LSeen := TStringList.Create;
  LSeen.Sorted := True;
  LDups := False;
  try
    AssertTrue(LTools.Count = 81, 'MCP schema registers exactly 81 comprehensive Studio tools');
    for I := 0 to LTools.Count - 1 do
    begin
      LName := LTools.Objects[I].Get('name', '');
      if LSeen.IndexOf(LName) >= 0 then LDups := True
      else LSeen.Add(LName);
    end;
    AssertTrue(not LDups, 'All 81 MCP tool names are strictly unique');
    AssertTrue(LSeen.IndexOf('studio_style_fidelity_audit') >= 0, '[v56] Schema registers studio_style_fidelity_audit');
    AssertTrue(LSeen.IndexOf('studio_style_inspect') >= 0, '[M5] Schema registers studio_style_inspect');
    AssertTrue(LSeen.IndexOf('studio_wfc_graph_inspect') >= 0, '[M5] Schema registers studio_wfc_graph_inspect');
    AssertTrue(LSeen.IndexOf('studio_wfc_edit') >= 0, '[M5] Schema registers studio_wfc_edit');
    AssertTrue(LSeen.IndexOf('collab_withdraw_review') >= 0, '[MCP-08] Schema registers collab_withdraw_review');
    AssertTrue(LSeen.IndexOf('collab_submit_review') >= 0, '[MCP-10] Schema registers collab_submit_review');
    AssertTrue(LSeen.IndexOf('studio_wav_pattern_audit') >= 0, '[v54] Schema registers studio_wav_pattern_audit');
    AssertTrue(LSeen.IndexOf('studio_wav_compare') >= 0, '[v54] Schema registers studio_wav_compare');
    AssertTrue(LSeen.IndexOf('studio_score_audit') >= 0, '[v55] Schema registers studio_score_audit');
  finally
    LSeen.Free;
    LTools.Free;
  end;

  LRes := BuildStudioMcpResourcesList;
  try
    AssertTrue(LRes.Count = 4, 'MCP schema registers 4 live JSON resources');
  finally
    LRes.Free;
  end;

  LPrompts := BuildStudioMcpPromptsList;
  try
    AssertTrue(LPrompts.Count = 4, 'MCP schema registers 4 workflow prompts');
    for I := 0 to LPrompts.Count - 1 do
    begin
      LName := LPrompts.Objects[I].Strings['name'];
      LPr := BuildStudioMcpPromptContent(LName, nil);
      try
        AssertTrue(LPr.Arrays['messages'].Count = 1, 'Prompt renders cleanly: ' + LName);
      finally
        LPr.Free;
      end;
    end;
  finally
    LPrompts.Free;
  end;
end;

var
  LTempRoot: String;
begin
  LTempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'pythian-collab-' + IntToStr(GetProcessID) + '-' + IntToStr(GetTickCount64);
  ForceDirectories(LTempRoot);
  try
    CheckStoredReviews;
    RunCollabTests(LTempRoot);
    RunMetricsAndSchemaTests;
  finally
    RemoveDirRecursive(LTempRoot);
  end;
  WriteLn('========================================');
  WriteLn('PASSED: ', GPassed, '   FAILED: ', GFailed);
  if GFailed > 0 then ExitCode := 1;
end.
