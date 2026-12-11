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
program pythian.tests.v63.openmic;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.hash,
  pythian.openmic.score,
  pythian.tools.studio.collab,
  pythian.tools.studio.jobs,
  pythian.tools.studio.openmic;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACond: Boolean; const AName: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', AName);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AName);
  end;
end;

procedure RemoveDirRecursive(const ADir: String);
var
  LRec: TSearchRec;
  LPath: String;
begin
  if not DirectoryExists(ADir) then Exit;
  if FindFirst(ADir + PathDelim + '*', faAnyFile, LRec) = 0 then
  begin
    try
      repeat
        if (LRec.Name = '.') or (LRec.Name = '..') then Continue;
        LPath := ADir + PathDelim + LRec.Name;
        if (LRec.Attr and faDirectory) <> 0 then
          RemoveDirRecursive(LPath)
        else
          DeleteFile(LPath);
      until FindNext(LRec) <> 0;
    finally
      SysUtils.FindClose(LRec);
    end;
  end;
  RemoveDir(ADir);
end;

function MakeNoteObj(const ABar: Integer; const AStep, ADur: Double;
  const AMidi, AVel: Integer; const AStacc: Double = 0.0;
  const AExpr: Double = 0.0; const AChordGrp: Integer = -1;
  const ALyric: String = ''): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('bar', ABar);
  Result.Add('step16', AStep);
  Result.Add('duration_steps', ADur);
  Result.Add('midi', AMidi);
  Result.Add('vel', AVel);
  if AStacc > 0 then Result.Add('staccato', AStacc);
  if AExpr > 0 then Result.Add('expressive', AExpr);
  if AChordGrp >= 0 then Result.Add('chord_group', AChordGrp);
  if ALyric <> '' then Result.Add('lyric', ALyric);
end;

function MakeDrumObj(const ABar: Integer; const AStep: Double;
  const APiece: String; const AVel: Integer;
  const AIsFill: Boolean = False): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('bar', ABar);
  Result.Add('step16', AStep);
  Result.Add('piece', APiece);
  Result.Add('vel', AVel);
  if AIsFill then Result.Add('is_fill', True);
end;

procedure RunOpenMicSuite;
var
  LRoot, LSessId, LJobId, LHash: String;
  LBody, LSess, LResp, LScore, LAudit, LPub, LJob, LCollabBody: TJSONObject;
  LRoles, LNotes, LHits, LRules: TJSONArray;
  LThrownLocked, LThrownForbid: Boolean;
  B: Integer;
  LStream: TStream;
begin
  WriteLn('=== v63 Open Mic Multi-Agent Authoring Bench & Raw Engine Suite ===');
  LRoot := 'E:\CodexWork\pythian\tests\v63_openmic_cat';
  RemoveDirRecursive(LRoot);
  ForceDirectories(LRoot + PathDelim + 'studio');

  try
    { 1. Operator creates Open Mic session with rules, vocal prompt, and role roster }
    LBody := TJSONObject.Create;
    try
      LBody.Add('title', 'Fuzz Mountain Open Mic QA');
      LBody.Add('style_prompt', 'Heavy 84 BPM F-minor desert stoner rock riff jam');
      LBody.Add('key', 'F minor');
      LBody.Add('tempo_bpm', 84.0);
      LBody.Add('total_bars', 4);
      LBody.Add('tail_seconds', 1.5);
      LBody.Add('rehearsal_quality', 'draft');
      LBody.Add('publish_quality', 'draft');
      LBody.Add('master_preset', 'warm_analog');
      LBody.Add('vocal_mode', 'guide_only');
      LBody.Add('vocal_writer_agent_id', 'sol');
      LBody.Add('vocal_theme_prompt', 'Desert riders under a crimson moon');
      LRules := TJSONArray.Create(['Lock bass and kick on bar downbeats', 'Zero minor-2nd clashes']);
      LBody.Add('rules', LRules);
      LRoles := TJSONArray.Create;
      LRoles.Add(TJSONObject.Create(['role_id', 'bass', 'assigned_agent_id', 'sol', 'required', True]));
      LRoles.Add(TJSONObject.Create(['role_id', 'harmony', 'assigned_agent_id', 'antigravity', 'required', True]));
      LRoles.Add(TJSONObject.Create(['role_id', 'lead', 'assigned_agent_id', 'antigravity', 'required', True]));
      LRoles.Add(TJSONObject.Create(['role_id', 'drums', 'assigned_agent_id', 'antigravity', 'required', True]));
      LRoles.Add(TJSONObject.Create(['role_id', 'vocal', 'assigned_agent_id', 'sol', 'required', True]));
      LBody.Add('roles', LRoles);
      LSess := CreateOpenMicSession(LRoot, LBody);
      try
        LSessId := LSess.Get('session_id', '');
        Check(LSessId <> '', 'Session created with durable ID');
        Check(LSess.Get('stage_state', '') = 'lobby', 'Initial stage_state is lobby');
        Check(LSess.Get('vocal_mode', '') = 'guide_only', 'Vocal mode preserved');
        Check(LSess.Get('vocal_theme_prompt', '') = 'Desert riders under a crimson moon',
          'Vocal theme prompt preserved');
      finally
        LSess.Free;
      end;
    finally
      LBody.Free;
    end;

    { 2. Gate Enforcement: Submitting a part in lobby MUST raise EOpenMicStageLocked }
    LThrownLocked := False;
    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'sol', 'role_id', 'bass']);
    try
      try
        LResp := SubmitOpenMicPart(LRoot, LBody);
        LResp.Free;
      except
        on E: EOpenMicStageLocked do LThrownLocked := True;
      end;
    finally
      LBody.Free;
    end;
    Check(LThrownLocked, 'SubmitOpenMicPart blocked (409) while in lobby');

    { 3. Gate Enforcement: Opening Mic before Collab Mode + Ready MUST fail }
    LThrownLocked := False;
    LBody := TJSONObject.Create(['session_id', LSessId, 'open', True]);
    try
      try
        LResp := SetOpenMicStageMic(LRoot, LBody);
        LResp.Free;
      except
        on E: EOpenMicStageLocked do LThrownLocked := True;
      end;
    finally
      LBody.Free;
    end;
    Check(LThrownLocked, 'Open Mic blocked (409) before Collab Mode and participant Ready');

    { 4. Enable Collab Mode + both agents join & mark Ready -> stage_state becomes armed }
    LCollabBody := TJSONObject.Create(['enabled', True, 'operator_confirmed', True, 'timeout_minutes', 30]);
    try
      LResp := SaveStudioCollabConfig(LRoot, LCollabBody);
      LResp.Free;
    finally
      LCollabBody.Free;
    end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'sol']);
    try LResp := JoinOpenMicSession(LRoot, LBody); LResp.Free; finally LBody.Free; end;
    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'antigravity']);
    try LResp := JoinOpenMicSession(LRoot, LBody); LResp.Free; finally LBody.Free; end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'sol', 'ready', True, 'note', 'Bass & lyrics ready']);
    try
      LResp := SetOpenMicParticipantReady(LRoot, LBody);
      Check(LResp.Get('stage_state', '') = 'lobby', 'Still lobby with only 1/2 agents ready');
      LResp.Free;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'antigravity', 'ready', True, 'note', 'Guitars & kit armed']);
    try
      LResp := SetOpenMicParticipantReady(LRoot, LBody);
      Check(LResp.Get('stage_state', '') = 'armed', 'Auto-transitions to armed when 2/2 required agents ready');
      Check(LResp.Objects['readiness'].Get('can_open_mic', False), 'Readiness reports can_open_mic=true');
      LResp.Free;
    finally
      LBody.Free;
    end;

    { 5. Operator flips OPEN MIC switch -> stage_state = live_jam }
    LBody := TJSONObject.Create(['session_id', LSessId, 'open', True]);
    try
      LResp := SetOpenMicStageMic(LRoot, LBody);
      Check(LResp.Get('stage_state', '') = 'live_jam', 'Operator flipped Open Mic -> live_jam');
      LResp.Free;
    finally
      LBody.Free;
    end;

    { 6. Role Ownership Enforcement: sol cannot overwrite antigravity's lead role (403) }
    LThrownForbid := False;
    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'sol', 'role_id', 'lead']);
    try
      try
        LResp := SubmitOpenMicPart(LRoot, LBody);
        LResp.Free;
      except
        on E: EOpenMicForbidden do LThrownForbid := True;
      end;
    finally
      LBody.Free;
    end;
    Check(LThrownForbid, 'Role ownership enforced: sol rejected (403) on antigravity lead role');

    { 7. Sol submits Bass Take #1 (physical picked-rock-bass + ampeg_growl) & Vocal Guide Take #1 }
    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'sol');
      LBody.Add('role_id', 'bass');
      LBody.Add('instrument_id', 'picked-rock-bass');
      LBody.Add('tone_rig_preset', 'ampeg_growl');
      LNotes := TJSONArray.Create;
      for B := 1 to 4 do
      begin
        LNotes.Add(MakeNoteObj(B, 0, 3, 29, 114, 0.1));   { F1 }
        LNotes.Add(MakeNoteObj(B, 4, 2, 32, 102, 0.3));   { Ab1 }
        LNotes.Add(MakeNoteObj(B, 8, 3, 34, 110, 0.1));   { Bb1 }
        LNotes.Add(MakeNoteObj(B, 12, 2, 36, 100, 0.4));  { C2 }
      end;
      LBody.Add('notes', LNotes);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 1, 'Sol Bass Take #1 rendered');
        Check(LResp.Get('peak_dbfs', -120.0) > -35.0, 'Sol Bass physical stem has strong audible signal');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'sol');
      LBody.Add('role_id', 'vocal');
      LBody.Add('instrument_id', 'vocal-guide-ooh');
      LBody.Add('lyrics', 'Crimson moon over the ridge tonight');
      LNotes := TJSONArray.Create;
      LNotes.Add(MakeNoteObj(2, 0, 4, 65, 96, 0.0, 0.3, -1, 'Crim-'));
      LNotes.Add(MakeNoteObj(2, 4, 4, 68, 98, 0.0, 0.4, -1, 'son'));
      LNotes.Add(MakeNoteObj(3, 0, 6, 70, 102, 0.0, 0.5, -1, 'moon'));
      LBody.Add('notes', LNotes);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 1, 'Sol Vocal Guide Take #1 rendered');
        Check(Pos('vocal_guide', LResp.Get('engine_used', '')) > 0, 'Vocal used vocal_guide recipe engine');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    { 8. Antigravity reads Sol's Bass score & submits Rhythm Fuzz Guitar + Physical Drums locked to Sol! }
    LScore := GetOpenMicPartScore(LRoot, LSessId, 'bass', 0);
    try
      Check(LScore.Arrays['notes'].Count = 16, 'Antigravity inspected Sol Bass score (16 notes)');
    finally
      LScore.Free;
    end;

    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'antigravity');
      LBody.Add('role_id', 'harmony');
      LBody.Add('instrument_id', 'fuzz-guitar');
      LBody.Add('tone_rig_preset', 'stoner_fuzz_wall');
      LNotes := TJSONArray.Create;
      for B := 1 to 4 do
      begin
        LNotes.Add(MakeNoteObj(B, 0, 3, 41, 112, 0.0, 0.0, B * 10 + 1)); { F2 }
        LNotes.Add(MakeNoteObj(B, 0, 3, 48, 108, 0.0, 0.0, B * 10 + 1)); { C3 }
        LNotes.Add(MakeNoteObj(B, 8, 4, 46, 108, 0.1, 0.0, B * 10 + 2)); { Bb2 }
        LNotes.Add(MakeNoteObj(B, 8, 4, 53, 104, 0.1, 0.0, B * 10 + 2)); { F3 }
      end;
      LBody.Add('notes', LNotes);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 1, 'Antigravity Harmony Fuzz Guitar Take #1 rendered');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'antigravity');
      LBody.Add('role_id', 'drums');
      LBody.Add('drum_kit', 'live_rock');
      LBody.Add('drum_rig_preset', 'stoner_bonham_room');
      LHits := TJSONArray.Create;
      for B := 1 to 4 do
      begin
        LHits.Add(MakeDrumObj(B, 0, 'kick', 118));
        LHits.Add(MakeDrumObj(B, 4, 'snare', 112));
        LHits.Add(MakeDrumObj(B, 8, 'kick', 114));
        LHits.Add(MakeDrumObj(B, 12, 'snare', 116, B = 4));
        LHits.Add(MakeDrumObj(B, 0, 'closed_hat', 86));
        LHits.Add(MakeDrumObj(B, 2, 'closed_hat', 74));
        LHits.Add(MakeDrumObj(B, 6, 'closed_hat', 76));
        LHits.Add(MakeDrumObj(B, 10, 'open_hat', 88));
      end;
      LBody.Add('drum_hits', LHits);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 1, 'Antigravity Physical Drums Take #1 rendered');
        Check(Pos('physical_drums', LResp.Get('engine_used', '')) > 0, 'Drums rendered through Physical Percussion Engine');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    { 9. Full Pure-Pascal WAV Pattern + Cross-Part Pocket Audit + Real WAV SHA-256 Stream Check }
    LStream := OpenOpenMicAudioStream(LRoot, LSessId, 'mix', 0, LHash);
    try
      Check(LHash = Sha256Stream(LStream, LStream.Size),
        'OpenOpenMicAudioStream returns true on-disk WAV SHA-256 (fixes HTTP 422)');
    finally
      LStream.Free;
    end;
    LBody := TJSONObject.Create(['session_id', LSessId, 'role_id', 'mix']);
    try
      LAudit := AuditOpenMicSessionAudio(LRoot, LBody);
      try
        Check(LAudit.Get('audio_available', False), 'Rehearsal mix WAV available for audit');
        Check(LAudit.Objects['cross_part_audit'].Get('bass_kick_lock_pct', 0.0) >= 90.0,
          'Cross-part audit confirms Bass-Kick pocket lock >= 90%');
        Check(LAudit.Objects['cross_part_audit'].Get('harmonic_clash_count', 99) = 0,
          'Cross-part audit confirms 0 harmonic minor-2nd clashes');
        Check(LAudit.Objects['audio_metrics'].Get('peak_dbfs', -120.0) > -25.0,
          'Rehearsal mix WAV metrics confirm strong non-silent peak');
      finally
        LAudit.Free;
      end;
    finally
      LBody.Free;
    end;

    { 10. Non-destructive Take #2 + Revert to Take #1 }
    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'sol');
      LBody.Add('role_id', 'bass');
      LBody.Add('instrument_id', 'picked-rock-bass');
      LNotes := TJSONArray.Create;
      LNotes.Add(MakeNoteObj(1, 0, 8, 29, 108));
      LBody.Add('notes', LNotes);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      Check(LResp.Get('take', 0) = 2, 'Sol submitted Bass Take #2');
      LResp.Free;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'role_id', 'bass', 'revert_to_take', 1]);
    try
      LResp := UpdateOpenMicMixControl(LRoot, LBody);
      Check(LResp.Arrays['roles'].Objects[0].Get('current_take', 0) = 1,
        'Non-destructive take revert restored Bass Take #1 cleanly');
      LResp.Free;
    finally
      LBody.Free;
    end;

    { 10b. v63.3 Vocal Voice Profile + Off-Grid Sync Audit + Non-Destructive Vocal FX Chain }
    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('vocal_mode', 'guide_only');
      LBody.Add('vocal_writer_agent_id', 'sol');
      LBody.Add('vocal_voice_profile', 'male_baritone_deep');
      LBody.Add('vocal_voice_notes', 'Deep gritty desert baritone with warm plate reverb');
      LResp := UpdateOpenMicSession(LRoot, LBody);
      try
        Check(LResp.Get('vocal_voice_profile', '') = 'male_baritone_deep',
          'Session stores structured vocal_voice_profile');
        Check(LResp.Objects['vocal_voice_guidance'].Get('recommended_midi_min', 0) = 45,
          'Enriched session provides exact baritone MIDI register guidance');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    { Submit intentionally off-grid vocal take (mimicking 0.75/5.75/10.25) to verify off-grid audit catches it! }
    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'sol');
      LBody.Add('role_id', 'vocal');
      LBody.Add('instrument_id', 'vocal-guide-ooh');
      LNotes := TJSONArray.Create;
      LNotes.Add(MakeNoteObj(1, 0.75, 4, 53, 108));
      LNotes.Add(MakeNoteObj(1, 5.75, 4, 55, 102));
      LNotes.Add(MakeNoteObj(1, 10.25, 4, 58, 108));
      LNotes.Add(MakeNoteObj(2, 0.75, 4, 53, 108));
      LBody.Add('notes', LNotes);
      LResp := SubmitOpenMicPart(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 2, 'Sol submitted Vocal Take #2 (off-grid test)');
        Check(LResp.Objects['cross_part_audit'].Get('vocal_off_grid_count', 0) >= 3,
          'Cross-part audit catches off-grid 0.75/5.75/10.25 vocal phrasing');
        Check(LResp.Objects['cross_part_audit'].Get('vocal_grid_lock_pct', 100.0) < 50.0,
          'Off-grid vocal scores low vocal_grid_lock_pct');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    { Apply non-destructive Vocal Post-Processing FX (rock_plate + dotted-8th delay + reverb) }
    LBody := TJSONObject.Create;
    try
      LBody.Add('session_id', LSessId);
      LBody.Add('agent_id', 'sol');
      LBody.Add('vocal_fx_preset', 'rock_plate');
      LBody.Add('vocal_fx', TJSONObject.Create(['reverb_mix', 0.30, 'delay_sync', '1/8d', 'delay_mix', 0.18]));
      LBody.Add('note', 'Add ducked rock plate reverb + dotted-8th echo');
      LResp := SetOpenMicVocalFx(LRoot, LBody);
      try
        Check(LResp.Get('take', 0) = 3, 'SetOpenMicVocalFx created non-destructive Vocal Take #3');
        Check(LResp.Objects['vocal_fx'].Get('preset_id', '') = 'rock_plate', 'Vocal FX stored preset_id=rock_plate');
        Check(LResp.Objects['vocal_fx'].Get('delay_sync', '') = '1/8d', 'Vocal FX applied custom delay_sync=1/8d');
        Check(LResp.Objects['vocal_sync_audit'].Get('available', False),
          'SetOpenMicVocalFx returns live beat-aligned vocal_sync_audit');
      finally
        LResp.Free;
      end;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'role_id', 'mix']);
    try
      LAudit := AuditOpenMicSessionAudio(LRoot, LBody);
      try
        Check((LAudit.Find('vocal_sync_audit') <> nil) and
          LAudit.Objects['vocal_sync_audit'].Get('available', False),
          'AuditOpenMicSessionAudio includes live vocal_sync_audit + 1-4 kHz presence SNR');
      finally
        LAudit.Free;
      end;
    finally
      LBody.Free;
    end;

    { 11. Agent requests publish -> Operator chooses Final Render & Publish to Stage }
    LBody := TJSONObject.Create(['session_id', LSessId, 'agent_id', 'antigravity', 'note', 'Ready for final master!']);
    try
      LResp := RequestOpenMicPublish(LRoot, LBody);
      Check(LResp.Get('publish_requested_by', '') = 'antigravity',
        'Agent request_publish logged without bypassing Operator control');
      Check(LResp.Get('stage_state', '') = 'live_jam',
        'Stage remains live_jam until Operator initiates final publish');
      LResp.Free;
    finally
      LBody.Free;
    end;

    LBody := TJSONObject.Create(['session_id', LSessId, 'publish_quality', 'draft', 'master_preset', 'warm_analog']);
    try
      LPub := PublishOpenMicSessionToStage(LRoot, LBody);
      try
        LJobId := LPub.Get('job_id', '');
        Check(LJobId <> '', 'Operator Final Render & Publish created Stage job: ' + LJobId);
        Check(LPub.Get('has_vocal_track', False), 'Published Stage job carries Vocal track');
        Check(LPub.Get('true_peak_dbtp', 10.0) <= -0.1, '2-pass Master true peak <= -0.1 dBTP');
      finally
        LPub.Free;
      end;
    finally
      LBody.Free;
    end;

    { Verify published job is a 100% authentic Stage catalog job with mix + stems + vocal! }
    LJob := ReadStudioJob(LRoot, LJobId);
    try
      Check(LJob.Get('status', '') = 'completed', 'ReadStudioJob validates published Open Mic Stage job');
    finally
      LJob.Free;
    end;
    LStream := OpenStudioInstrumentalAudio(LRoot, LJobId, 6, LHash);
    try
      Check(LStream.Size > 100000, 'OpenStudioInstrumentalAudio streams published Stage master WAV');
    finally
      LStream.Free;
    end;
    LStream := OpenStudioInstrumentalAudio(LRoot, LJobId, 8, LHash);
    try
      Check(LStream.Size > 100000, 'OpenStudioInstrumentalAudio streams published Stage Vocal stem (part=8)');
    finally
      LStream.Free;
    end;
  finally
    RemoveDirRecursive(LRoot);
  end;
end;

begin
  try
    RunOpenMicSuite;
    WriteLn(Format('=== SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
    if GFailed > 0 then Halt(1);
  except
    on E: Exception do
    begin
      WriteLn('FATAL: ', E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.
