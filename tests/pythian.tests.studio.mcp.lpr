(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.studio.mcp;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes,
  SysUtils,
  StrUtils,
  Math,
  SyncObjs,
  fpjson,
  jsonparser,
  fphttpserver,
  pythian.audio,
  pythian.wave,
  pythian.tools.studio.collab,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.mcp.client,
  pythian.tools.studio.mcp.schema,
  pythian.tools.studio.mcp;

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

function MakeTestStereoWavBytes(const ASampleRate, AFrames: Integer;
  const AFreqHz: Double): RawByteString;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LBytes: TAudioBytes;
  I: Integer;
  V: Single;
begin
  SetLength(LSamples, AFrames * 2);
  for I := 0 to AFrames - 1 do
  begin
    V := ToFloat32(0.45 * Sin(2.0 * Pi * AFreqHz * ToFloat64(I) / ToFloat64(ASampleRate)) +
                0.20 * Sin(2.0 * Pi * (AFreqHz * 2.0) * ToFloat64(I) / ToFloat64(ASampleRate)));
    LSamples[I * 2] := V;
    LSamples[I * 2 + 1] := V;
  end;
  LClip := TAudioClip.Create(ASampleRate, 2, LSamples);
  try
    LBytes := EncodeWavePcm16(LClip);
    SetLength(Result, Length(LBytes));
    if Length(LBytes) > 0 then
      Move(LBytes[0], Result[1], Length(LBytes));
  finally
    LClip.Free;
  end;
end;

type
  TMockStudioServer = class;

  TMockServerThread = class(TThread)
  private
    FOwner: TMockStudioServer;
  protected
    procedure Execute; override;
  public
    constructor Create(const AOwner: TMockStudioServer);
  end;

  { Local loopback HTTP Studio mock backed by real pythian.tools.studio.collab
    persistence so TStudioHttpClient + TStudioMcpEngine run full real-wire tests. }
  TMockStudioServer = class
  private
    FServer: TStudioMcpHttpServer;
    FThread: TMockServerThread;
    FLock: TCriticalSection;
    FStopRequested: Boolean;
    FCatalogRoot: String;
    FPort: Word;

    { Configurable mock behaviors & captured requests }
    FNextJobStatus: String;
    FNextMasterStatus: String;
    FTonePreviewMode: String; { 'json' or 'wav' }
    FLastClipXRayBody: String;
    FLastJobWriteBody: String;
    FLastTonePreviewBody: String;
    FSubmittedJobs: TJSONArray;
    FJobStatusMap: TStringList;
    FJobKindMap: TStringList;
    FBigStylePayload: String;

    procedure HandleAcceptIdle(Sender: TObject);
    procedure HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
    function QueryParam(const AQuery, AKey: String): String;
    function BuildHugeJobJson(const AJobId, AKind, AStatus: String): TJSONObject;
    function BuildHugeJobXRayJson(const AJobId: String): TJSONObject;
  public
    constructor Create(const ACatalogRoot: String; const APort: Word);
    destructor Destroy; override;
    procedure Start;
    procedure Stop;

    procedure SetNextJobStatus(const AStatus: String);
    procedure SetNextMasterStatus(const AStatus: String);
    procedure SetTonePreviewMode(const AMode: String);
    procedure SetJobStatus(const AJobId, AKind, AStatus: String);
    function GetLastClipXRayBody: String;
    function GetLastJobWriteBody: String;
    function GetLastTonePreviewBody: String;
    property Port: Word read FPort;
  end;

constructor TMockServerThread.Create(const AOwner: TMockStudioServer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
end;

procedure TMockServerThread.Execute;
begin
  try
    FOwner.FServer.Active := True;
  except
    { clean exit on shutdown }
  end;
end;

constructor TMockStudioServer.Create(const ACatalogRoot: String; const APort: Word);
var
  I: Integer;
  LSb: String;
begin
  inherited Create;
  FCatalogRoot := ACatalogRoot;
  FPort := APort;
  FLock := TCriticalSection.Create;
  FStopRequested := False;
  FNextJobStatus := 'completed';
  FNextMasterStatus := 'completed';
  FTonePreviewMode := 'json';
  FSubmittedJobs := TJSONArray.Create;
  FJobStatusMap := TStringList.Create;
  FJobKindMap := TStringList.Create;

  { Build a ~170 KB dummy style matrix string to test [MCP-09] slimming }
  LSb := '';
  for I := 1 to 1700 do
    LSb := LSb + '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123';
  FBigStylePayload := LSb;

  FServer := TStudioMcpHttpServer.Create(nil);
  FServer.Address := '127.0.0.1';
  FServer.Port := APort;
  FServer.Threaded := False;
  FServer.AcceptIdleTimeout := 50;
  FServer.OnAcceptIdle := HandleAcceptIdle;
  FServer.OnRequest := HandleRequest;
end;

destructor TMockStudioServer.Destroy;
begin
  Stop;
  FServer.Free;
  FJobKindMap.Free;
  FJobStatusMap.Free;
  FSubmittedJobs.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TMockStudioServer.Start;
begin
  FStopRequested := False;
  FThread := TMockServerThread.Create(Self);
  FThread.Start;
  Sleep(120);
end;

procedure TMockStudioServer.Stop;
begin
  FStopRequested := True;
  if FThread <> nil then
  begin
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
end;

procedure TMockStudioServer.HandleAcceptIdle(Sender: TObject);
begin
  if FStopRequested then
    FServer.Active := False;
end;

procedure TMockStudioServer.SetNextJobStatus(const AStatus: String);
begin
  FLock.Acquire;
  try FNextJobStatus := AStatus; finally FLock.Release; end;
end;

procedure TMockStudioServer.SetNextMasterStatus(const AStatus: String);
begin
  FLock.Acquire;
  try FNextMasterStatus := AStatus; finally FLock.Release; end;
end;

procedure TMockStudioServer.SetTonePreviewMode(const AMode: String);
begin
  FLock.Acquire;
  try FTonePreviewMode := AMode; finally FLock.Release; end;
end;

procedure TMockStudioServer.SetJobStatus(const AJobId, AKind, AStatus: String);
begin
  FLock.Acquire;
  try
    FJobStatusMap.Values[AJobId] := AStatus;
    FJobKindMap.Values[AJobId] := AKind;
  finally
    FLock.Release;
  end;
end;

function TMockStudioServer.GetLastClipXRayBody: String;
begin
  FLock.Acquire;
  try Result := FLastClipXRayBody; finally FLock.Release; end;
end;

function TMockStudioServer.GetLastJobWriteBody: String;
begin
  FLock.Acquire;
  try Result := FLastJobWriteBody; finally FLock.Release; end;
end;

function TMockStudioServer.GetLastTonePreviewBody: String;
begin
  FLock.Acquire;
  try Result := FLastTonePreviewBody; finally FLock.Release; end;
end;

function TMockStudioServer.QueryParam(const AQuery, AKey: String): String;
var
  LParts: TStringArray;
  I, Eq: Integer;
  K, V: String;
begin
  Result := '';
  if AQuery = '' then Exit;
  LParts := SplitString(AQuery, '&');
  for I := 0 to High(LParts) do
  begin
    Eq := Pos('=', LParts[I]);
    if Eq > 1 then
    begin
      K := Copy(LParts[I], 1, Eq - 1);
      V := Copy(LParts[I], Eq + 1, Length(LParts[I]));
      if SameText(K, AKey) then Exit(V);
    end;
  end;
end;

function TMockStudioServer.BuildHugeJobJson(const AJobId, AKind, AStatus: String): TJSONObject;
var
  LReq, LStyleSrc, LRes, LWf: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.job.v1');
  Result.Add('job_id', AJobId);
  Result.Add('kind', AKind);
  Result.Add('status', AStatus);
  Result.Add('project_id', 'proj-mock-1');
  Result.Add('stage', IfThen(AStatus = 'running', 'render_chapter_2', IfThen(AStatus = 'failed', 'wfc_solve', 'done')));
  Result.Add('done', Int64(IfThen(AStatus = 'running', 12000000, 28965313)));
  Result.Add('total', Int64(28965313));
  Result.Add('progress_unit', 'frames');
  Result.Add('progress_pass', 3);
  Result.Add('cancel_requested', AStatus = 'cancelled');
  if AStatus = 'failed' then
  begin
    Result.Add('error_code', 'wfc_failed');
    Result.Add('error_message', 'Synthetic unit-test failure detail');
  end;
  LWf := TJSONObject.Create([
    'phase', 3, 'phase_count', 4, 'label', 'Rendering 6-stem audio',
    'chapter_index', 2, 'chapter_count', 5
  ]);
  Result.Add('workflow', LWf);

  LStyleSrc := TJSONObject.Create([
    'id', 'style-stoner-big',
    'name', 'Stoner Rock Bulk Style',
    'sha256', StringOfChar('a', 64),
    'source_job_id', 'music-root-1',
    'huge_transition_matrix', FBigStylePayload
  ]);
  LReq := TJSONObject.Create;
  LReq.Add('job_id', AJobId);
  LReq.Add('kind', AKind);
  LReq.Add('variant_label', 'Custom Fuzz Wall Take');
  LReq.Add('style_source', LStyleSrc);
  Result.Add('request', LReq);

  LRes := TJSONObject.Create;
  if AStatus = 'completed' then
  begin
    LRes.Add('plan_sha256', StringOfChar('f', 64));
    LRes.Add('variant_summary', 'Completed Variant');
  end;
  Result.Add('results', LRes);
end;

function TMockStudioServer.BuildHugeJobXRayJson(const AJobId: String): TJSONObject;
var
  LAdapt, LAc, LBandT, LBeatP, LExt, LWfc, LProd, LPhr, LAux, LMst: TJSONObject;
  LVoices, LParts, LProvs, LRigs, LVec, LBars, LArr: TJSONArray;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.job.xray.v1');
  Result.Add('job_id', AJobId);
  Result.Add('kind', 'instrumental_style');
  Result.Add('status', 'completed');
  Result.Add('tempo_bpm', 118);
  Result.Add('tonic', 0);
  Result.Add('duration_ms', Int64(603444));
  Result.Add('seed', Int64(91307));
  Result.Add('plan_sha256', StringOfChar('c', 64));
  Result.Add('project_id', 'proj-mock-1');
  Result.Add('project_revision', 1);
  Result.Add('project_snapshot_sha256', StringOfChar('d', 64));
  Result.Add('instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'crunch-guitar']));
  Result.Add('levels', TJSONArray.Create([80, 82, 84, 77, 75, 60]));
  Result.Add('player_settings', TJSONObject.Create(['physical_quality', 'draft', 'physical_strings', True]));
  Result.Add('harmonic_clash_guard', True);
  Result.Add('physical_modeling', TJSONObject.Create([
    'enabled', True, 'active', True, 'quality', 'draft', 'sim_rate_hz', 48000,
    'roles', TJSONArray.Create(['bass', 'chords', 'lead'])
  ]));

  { [MCP-14] aux_percussion diagnostics from @inpaint-stream }
  LAux := TJSONObject.Create([
    'configured', 'cowbell',
    'active', True,
    'stem_bus', 'hat',
    'stem_index', 5,
    'active_kinds', TJSONArray.Create(['cowbell']),
    'active_bars', 48,
    'total_bars', 64,
    'hits', 142,
    'cowbell_hits', 142,
    'rim_clave_hits', 0,
    'shaker_tambourine_hits', 0
  ]);
  Result.Add('aux_percussion', LAux);

  { Huge adaptive_timbre with 22 voice_transfers (~22 KB!) }
  LAdapt := TJSONObject.Create;
  LAdapt.Add('enabled', True);
  LAdapt.Add('alignment_pct', 65);
  LAdapt.Add('priority', 'first_stage_pre_fx');
  LAdapt.Add('model', 'A_k*X + beta_k');
  LVoices := TJSONArray.Create;
  for I := 0 to 21 do
  begin
    LVec := TJSONArray.Create;
    for J := 0 to 23 do LVec.Add(0.123456789 * (J + 1));
    LVoices.Add(TJSONObject.Create([
      'instrument_id', 'inst-voice-' + IntToStr(I),
      'role', I mod 3,
      'matrix_a', LVec,
      'beta_vec', TJSONArray.Create([0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2])
    ]));
  end;
  LAdapt.Add('voice_transfers', LVoices);
  LAdapt.Add('parts', TJSONArray.Create([
    TJSONObject.Create(['role', 0, 'instrument_id', 'picked-rock-bass', 'source_band', 'low', 'gain_db', 1.25, 'applied', True, 'raw_weights', TJSONArray.Create([1,2,3,4,5,6,7,8,9,10,11,12])])
  ]));
  Result.Add('adaptive_timbre', LAdapt);

  { Huge acoustic_profile with band_timbres + beat_phase + family_scores (~6 KB!) }
  LAc := TJSONObject.Create([
    'format', 'pythian.acoustic.profile.v1',
    'timbre_family', 'rock_guitar',
    'timbre_family_label', 'Rock / Fuzz Guitar',
    'spectral_centroid_hz', 582,
    'rolloff85_hz', 2410,
    'brightness', 0.412,
    'sub_weight', 0.521,
    'grit', 0.445,
    'guitar_fuzz', 0.338,
    'space_tail', 0.281,
    'stereo_width', 0.514,
    'drum_presence', 0.712,
    'dynamic_range', 0.422,
    'swing_ratio', 0.125,
    'meter_numerator', 4,
    'pulse_subdivision', 8
  ]);
  LBandT := TJSONObject.Create;
  for I := 0 to 3 do
  begin
    LArr := TJSONArray.Create;
    for J := 0 to 12 do LArr.Add(0.111 * (J + 1));
    LBandT.Add('band_' + IntToStr(I), LArr);
  end;
  LAc.Add('band_timbres', LBandT);
  LBeatP := TJSONObject.Create;
  for I := 0 to 3 do
  begin
    LArr := TJSONArray.Create;
    for J := 0 to 11 do LArr.Add(0.0833 * (J + 1));
    LBeatP.Add('phase_' + IntToStr(I), LArr);
  end;
  LAc.Add('beat_phase', LBeatP);
  Result.Add('acoustic_profile', LAc);

  { 3 full tone rigs }
  LRigs := TJSONArray.Create;
  LRigs.Add(TJSONObject.Create(['enabled', True, 'preset_id', 'ampeg_growl', 'preset_label', '8x10 Tube Growl', 'drive_enabled', True, 'drive_amount', 0.42, 'fuzz_amount', 0.1, 'warmth_enabled', True, 'stereo_width', 0.18, 'extra_pad', StringOfChar('x', 400)]));
  LRigs.Add(TJSONObject.Create(['enabled', True, 'preset_id', 'desert_fuzz', 'preset_label', 'Desert Fuzz Wall', 'drive_enabled', True, 'drive_amount', 0.65, 'fuzz_amount', 0.72, 'warmth_enabled', True, 'stereo_width', 0.45, 'extra_pad', StringOfChar('y', 400)]));
  LRigs.Add(TJSONObject.Create(['enabled', False, 'preset_id', 'stock', 'extra_pad', StringOfChar('z', 400)]));
  Result.Add('tone_rigs', LRigs);

  LExt := TJSONObject.Create([
    'health', 'ok',
    'diagnosis', '656 bass (C2-B2), 140 chords (42% held), 186 lead (C4-E5), 1889 drums.',
    'bass_attacks', 656, 'harmony_attacks', 140, 'lead_attacks', 186,
    'chord_hold_pct', 42, 'kick_hits', 788, 'snare_hits', 638, 'hat_hits', 463, 'aux_hits', 142,
    'bass_range', 'C2-B2', 'harmony_range', 'C3-G4', 'lead_range', 'C4-E5'
  ]);
  LExt.Add('source_activity', TJSONObject.Create(['cells', 16, 'unknown', 3, 'silence', 1,
    'periodic', 5, 'spectral', 7, 'kit_windows', 1, 'windows', 2,
    'bass_with_chord', 6, 'bass_in_chord', 4, 'three_voices', 3,
    'drum_candidates', 8, 'kit_eligible_candidates', 2]));
  Result.Add('extraction', LExt);

  LProvs := TJSONArray.Create;
  for I := 0 to 8 do
    LProvs.Add(TJSONObject.Create(['key', 'provider-' + IntToStr(I), 'tokens', 24 + I, 'states', 120 + I * 5, 'health', 'rich', 'samples', TJSONArray.Create(['a', 'b', 'c', 'd'])]));
  LWfc := TJSONObject.Create([
    'provider_count', 9, 'total_tokens', 252, 'total_states', 1260,
    'health', 'ok', 'diagnosis', 'Rich 9-provider WFC graph', 'providers', LProvs
  ]);
  Result.Add('wfc_graph', LWfc);

  LBars := TJSONArray.Create;
  for I := 0 to 63 do LBars.Add(TJSONObject.Create(['bar', I, 'arc', 'arc_pulse', 'texture', 'tex_drive']));
  LBars.Objects[0].Strings['texture'] := 'tex_halftime_heavy';
  LBars.Objects[0].Add('voicing_role', 'voic_power_stack');
  LBars.Objects[0].Add('replaced_voicing', 'voic_offbeat_stab');
  LBars.Objects[2].Strings['texture'] := 'tex_halftime_heavy';
  LBars.Objects[2].Add('voicing_pin_conflict', True);
  LBars.Objects[0].Add('groove_pattern_index', 1);
  LBars.Objects[3].Add('groove_pattern_index', 0);
  Result.Add('learned_style', TJSONObject.Create(['production_corpus', TJSONObject.Create([
    'drum_patterns', TJSONArray.Create([TJSONObject.Create([
      'kit_unknown', True,
      'bass_steps', TJSONArray.Create([100, 210, 75, 0, 0, 0, 0, 0]), 'bass_carry_mask', 4,
      'bass_optional_mask', 2,
      'unknown_steps', 16, 'silent_steps', 32,
      'chord_steps', TJSONArray.Create([128, 91, 128, 128, 0, 0, 0, 0]),
      'chord_releases', TJSONArray.Create([0, 0, 0, 33, 0, 0, 0, 0])]),
      TJSONObject.Create(['bar_source_v1', TJSONObject.Create(['source_id', StringOfChar('b', 64),
        'sample_rate', 48000, 'first_frame', 1440000, 'end_frame', 1584000])])])])]));
  LProd := TJSONObject.Create([
    'learned_from_corpus', True, 'learned_bar_count', 1622,
    'entry_plan', TJSONObject.Create(['pass', 'entry', 'experimental', True, 'bass', 7,
      'lead', 8, 'kit', 7, 'opening_level', 62]),
    'arc_summary', 'intro->pulse->peak->release', 'texture_summary', 'driving->halftime->open',
    'feel_summary', 'steady->push->pullback', 'fx_summary', 'warm_room->gated_hall',
    'bars', LBars
  ]);
  Result.Add('production_graph', LProd);

  LPhr := TJSONObject.Create([
    'learned_from_corpus', True, 'mined_motif_count', 12,
    'phrase_summary', 'motif_a->motif_b->solo'
  ]);
  LPhr.Add('phrases', TJSONArray.Create([
    TJSONObject.Create(['phrase', 0, 'start_bar', 0, 'end_bar', 0]),
    TJSONObject.Create(['phrase', 1, 'start_bar', 2, 'end_bar', 3,
      'role', 'phr_learned_motif', 'density_preferences', TJSONArray.Create([
        TJSONObject.Create(['density', 'cd_driving_peak', 'steps', 13, 'before', 6, 'weight', 55])]),
      'theme_line', TJSONObject.Create([
        'selected_steps', TJSONArray.Create([2, 9, 10, 11]),
        'answer', TJSONObject.Create(['join_at', 3, 'root', 58,
          'steps', TJSONArray.Create([9, 10, 10, 11]), 'pitches', TJSONArray.Create([58, 55, 56, 56]),
          'figures', TJSONArray.Create([
            TJSONObject.Create(['slot', 5, 'example', 0, 'attack', 2, 'choices', 12]),
            TJSONObject.Create(['slot', 0, 'example', 0, 'attack', 3, 'choices', 18])])])])])]));
  LPhr.Add('opening', TJSONObject.Create(['clock', 'eighth_notes', 'figure_candidates', 4,
    'figure_selected', True, 'require_figure', True, 'automatic_figure', True,
    'automatic_answers', True, 'split_step', 14,
    'head', TJSONObject.Create(['source_id', StringOfChar('b', 64), 'sample_rate', 48000,
      'first_frame', 8000, 'end_frame', 248000, 'lead_attacks', TJSONArray.Create([60, 62])]),
    'steps', TJSONArray.Create([
      TJSONObject.Create(['figure_attack', True, 'source_band_accent', True]),
      TJSONObject.Create(['figure_attack', True]),
      TJSONObject.Create(['figure_attack', True]), TJSONObject.Create,
      TJSONObject.Create, TJSONObject.Create, TJSONObject.Create, TJSONObject.Create,
      TJSONObject.Create(['figure_attack', True, 'source_band_accent', True]),
      TJSONObject.Create(['figure_attack', True]),
      TJSONObject.Create(['figure_attack', True])])]));
  LPhr.Objects['opening'].Add('develop_answer', True);
  LPhr.Objects['opening'].Add('backed_answers', 3);
  LPhr.Arrays['phrases'].Add(TJSONObject.Create(['phrase', 2, 'start_bar', 4, 'end_bar', 5,
    'role', 'phr_learned_var', 'plays_hook', True, 'return_pinned', True,
    'hook_answer', TJSONObject.Create(['kind', 'backed', 'choices', 3, 'slot', 3,
      'prior_weight', 17, 'weight', 29, 'motion', -7]),
    'hook_comparison', TJSONObject.Create(['ending', TJSONObject.Create([
      'reference', TJSONArray.Create([65, 58]), 'performed', TJSONArray.Create([62, 55])])])]));
  Result.Add('phrase_graph', LPhr);
  Result.Add('take_seed', 2034);
  Result.Add('lead_pick_clock', 'lead-stroke-frame-v1');
  Result.Add('recipe_instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'crunch-guitar']));
  Result.Add('directions', TJSONObject.Create(['return_bar', 5, 'develop_answer', True]));
  Result.Add('passage_edit', TJSONObject.Create([
    'parent_job_id', 'parent-hook', 'parent_plan_sha256', StringOfChar('c', 64),
    'note_edit', TJSONObject.Create(['seed', 9917, 'start_frame', 477913, 'end_frame', 717777]),
    'edit_report', TJSONObject.Create(['active_passes', TJSONArray.Create(['pitched parts/voice.2'])])]));
  Result.Add('sample_rate', 48000);
  Result.Add('score', TJSONObject.Create(['theme_pitches', TJSONArray.Create([
    TJSONNull.Create, TJSONObject.Create(['anchor_step', 2, 'matching_intervals', 5])]),
    'lead_by_bar', TJSONArray.Create([
    TJSONObject.Create(['attacks', 3, 'join_requests', 1, 'join_entries', TJSONArray.Create([1]),
      'entries', TJSONArray.Create([
      TJSONArray.Create([0, 100]), TJSONArray.Create([3180, 90]), TJSONArray.Create([8400, 108])])])]),
    'played_chord_releases', TJSONArray.Create([TJSONNull.Create, TJSONNull.Create, TJSONNull.Create,
      TJSONArray.Create([0, 0, 0, 67, 0, 0, 0, 0])]),
    'bass_step_masks', TJSONArray.Create([TJSONNull.Create, TJSONNull.Create,
      TJSONArray.Create([1, 2]), TJSONArray.Create([5, 2])]),
    'chord_step_masks', TJSONArray.Create([TJSONArray.Create([0, 0]), TJSONArray.Create([1, 0]),
      TJSONArray.Create([0, 0]), TJSONArray.Create([3, 12])]),
    'drum_step_masks', TJSONArray.Create([
    TJSONArray.Create([0, 0, 0]), TJSONArray.Create([1, 0, 0]),
    TJSONArray.Create([4, 0, 0]), TJSONArray.Create([0, 64, 0])])]));

  { [LIB-07] real rendered mix levels on parts }
  LParts := TJSONArray.Create;
  LParts.Add(TJSONObject.Create(['index', 0, 'name', 'Bass', 'patch', 'picked-rock-bass', 'attacks', 656, 'level', 80, 'mix_gain', 0.80, 'wav_bytes', Int64(115861248)]));
  LParts.Add(TJSONObject.Create(['index', 1, 'name', 'Chords', 'patch', 'fuzz-guitar', 'attacks', 140, 'level', 82, 'mix_gain', 0.82, 'wav_bytes', Int64(115861248)]));
  LParts.Add(TJSONObject.Create(['index', 2, 'name', 'Lead', 'patch', 'crunch-guitar', 'attacks', 186, 'level', 84, 'mix_gain', 0.84, 'wav_bytes', Int64(115861248)]));
  LParts.Add(TJSONObject.Create(['index', 3, 'name', 'Kick', 'patch', 'synth-drum', 'attacks', 788, 'level', 77, 'mix_gain', 0.77, 'wav_bytes', Int64(115861248)]));
  LParts.Add(TJSONObject.Create(['index', 4, 'name', 'Snare', 'patch', 'synth-drum', 'attacks', 638, 'level', 75, 'mix_gain', 0.75, 'wav_bytes', Int64(115861248)]));
  LParts.Add(TJSONObject.Create(['index', 5, 'name', 'Hat', 'patch', 'synth-drum', 'attacks', 463, 'level', 60, 'mix_gain', 0.60, 'wav_bytes', Int64(115861248)]));
  Result.Add('parts', LParts);

  LMst := TJSONObject.Create(['default_master_id', 'mst-001', 'masters', TJSONArray.Create([TJSONObject.Create(['id', 'mst-001'])])]);
  Result.Add('masters', LMst);
end;

procedure TMockStudioServer.HandleRequest(Sender: TObject;
  var ARequest: TFPHTTPConnectionRequest; var AResponse: TFPHTTPConnectionResponse);
var
  LPath, LQuery, LJobId, LSt, LKind: String;
  LBodyData: TJSONData;
  LBody, LResp, LJ, LRow: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LWav: RawByteString;
  LWavStream: TMemoryStream;
begin
  LPath := ARequest.PathInfo;
  LQuery := ARequest.QueryString;
  if (LPath = '') and (Pos('?', ARequest.URI) > 0) then
  begin
    LPath := Copy(ARequest.URI, 1, Pos('?', ARequest.URI) - 1);
    LQuery := Copy(ARequest.URI, Pos('?', ARequest.URI) + 1, Length(ARequest.URI));
  end
  else if LPath = '' then
    LPath := ARequest.URI;

  LBodyData := nil;
  LBody := nil;
  LResp := nil;
  try
  try
    if (SameText(ARequest.Method, 'POST')) and (Trim(ARequest.Content) <> '') then
    begin
      try
        LBodyData := GetJSON(ARequest.Content);
        if (LBodyData <> nil) and (LBodyData.JSONType = jtObject) then
          LBody := TJSONObject(LBodyData);
      except
      end;
    end;

    FLock.Acquire;
    try
      if LPath = '/api/session' then
        LResp := TJSONObject.Create(['token', 'mock-session-token-123'])

      else if LPath = '/api/studio/library-discovery' then
      begin
        LArr := TJSONArray.Create;
        LArr.Add(TJSONObject.Create([
          'entry_id', StringOfChar('1', 64),
          'entry_snapshot_sha256', StringOfChar('e', 64),
          'status', 'available',
          'collection_name', 'stoner-rock',
          'original_name', 'ors0wpcVDcc.wav',
          'title', 'Stoner Mix 5h',
          'sample_rate', 48000,
          'channels', 2,
          'frame_count', Int64(48000 * 600)
        ]));
        LResp := TJSONObject.Create(['revision', 7, 'entries', LArr]);
      end

      else if LPath = '/api/studio/saved-clips' then
        LResp := TJSONObject.Create(['clips', TJSONArray.Create])

      else if LPath = '/api/studio/styles' then
        LResp := TJSONObject.Create(['styles', TJSONArray.Create([
          TJSONObject.Create(['id', 'style-stoner-1', 'name', 'Stoner Rock', 'learned_bar_count', 1622])
        ])])

      else if (LPath = '/api/studio/openmic/references') and (LQuery = 'id=practice') then
        LResp := TJSONObject.Create(['style_references', TJSONArray.Create([
          TJSONObject.Create(['mined_motif_count', 3, 'estimated_phrase',
            TJSONObject.Create(['lead_attacks', TJSONArray.Create([0, 1, 5]),
              'lead_bass_steps', TJSONArray.Create([0, 5])])])])])

      else if LPath = '/api/studio/albums' then
      begin
        if SameText(ARequest.Method, 'POST') and (LBody <> nil) then
          LResp := TJSONObject(LBody.Clone)
        else
          LResp := TJSONObject.Create(['albums', TJSONArray.Create([
            TJSONObject.Create(['id', 'alb-1', 'name', 'Test Album', 'description', '', 'job_ids', TJSONArray.Create])
          ])]);
      end

      else if LPath = '/api/studio/project' then
        LResp := TJSONObject.Create([
          'project_id', IfThen(LBody <> nil, LBody.Get('project_id', 'proj-1'), 'proj-1'),
          'revision', 1,
          'snapshot_sha256', StringOfChar('b', 64)
        ])

      else if LPath = '/api/studio/jobs' then
      begin
        { Return jobs in chronological ASCENDING order (oldest first), matching
          real ListStudioJobs, with non-instrumental refresh/discover jobs mixed in! }
        LArr := TJSONArray.Create;
        for I := 1 to 4 do
        begin
          LJ := TJSONObject.Create([
            'job_id', 'lib-refresh-' + IntToStr(I),
            'kind', IfThen(I mod 2 = 0, 'library_refresh', 'library_discover'),
            'status', 'completed',
            'created_at_ms', Int64(1700000000000 + I * 1000)
          ]);
          LArr.Add(LJ);
        end;
        for I := 1 to 10 do
        begin
          LSt := 'completed';
          if I = 9 then LSt := 'running';
          if I = 10 then LSt := 'failed';
          LJ := TJSONObject.Create([
            'job_id', 'music-track-' + Format('%.2d', [I]),
            'kind', IfThen(I = 6, 'instrumental_reperform', IfThen(I = 7, 'instrumental_regenerate', 'instrumental_style')),
            'status', LSt,
            'stage', IfThen(I = 9, 'render_audio_chapter_3', IfThen(I = 10, 'wfc_solve', 'completed')),
            'done', Int64(IfThen(I = 9, 14482656, 28965313)),
            'total', Int64(28965313),
            'progress_unit', 'frames',
            'workflow', TJSONObject.Create(['phase', 3, 'phase_count', 4, 'label', 'Streaming chapter 3']),
            'created_at_ms', Int64(1796800000000 + I * 10000),
            'duration_ms', Int64(603444),
            'error_message', IfThen(I = 10, 'Synthetic error on track 10', '')
          ]);
          if I = 6 then
            LJ.Add('provenance', TJSONObject.Create([
              'parent_job_id', 'music-track-01',
              'replay_source_job_id', 'music-track-01'
            ]))
          else if I = 7 then
            LJ.Add('provenance', TJSONObject.Create([
              'parent_job_id', 'music-track-06',
              'replay_source_job_id', 'music-track-07'
            ]));
          LArr.Add(LJ);
        end;
        LResp := TJSONObject.Create([
          'worker_available', True, 'worker_slots', 2, 'active_workers', 1,
          'jobs', LArr
        ]);
      end

      else if (LPath = '/api/studio/job') and SameText(ARequest.Method, 'POST') then
      begin
        FLastJobWriteBody := ARequest.Content;
        LJobId := IfThen(LBody <> nil, LBody.Get('job_id', 'job-auto'), 'job-auto');
        LKind := IfThen(LBody <> nil, LBody.Get('kind', 'instrumental_style'), 'instrumental_style');
        if FJobStatusMap.Values[LJobId] = '' then
          FJobStatusMap.Values[LJobId] := FNextJobStatus;
        FJobKindMap.Values[LJobId] := LKind;
        FSubmittedJobs.Add(LJobId);
        LResp := TJSONObject.Create(['job_id', LJobId, 'kind', LKind, 'status', 'queued']);
      end

      else if (LPath = '/api/studio/job') and SameText(ARequest.Method, 'GET') then
      begin
        LJobId := QueryParam(LQuery, 'id');
        LSt := FJobStatusMap.Values[LJobId];
        if LSt = '' then LSt := FNextJobStatus;
        LKind := FJobKindMap.Values[LJobId];
        if LKind = '' then LKind := 'instrumental_style';
        LResp := BuildHugeJobJson(LJobId, LKind, LSt);
      end

      else if LPath = '/api/studio/cancel' then
      begin
        LJobId := IfThen(LBody <> nil, LBody.Get('job_id', ''), '');
        FJobStatusMap.Values[LJobId] := 'cancelled';
        LResp := BuildHugeJobJson(LJobId, 'instrumental_style', 'cancelled');
      end

      else if LPath = '/api/studio/job-xray' then
      begin
        LJobId := QueryParam(LQuery, 'id');
        LResp := BuildHugeJobXRayJson(LJobId);
      end

      else if LPath = '/api/studio/clip-xray' then
      begin
        FLastClipXRayBody := ARequest.Content;
        { Enforce strict validation matching real InspectStudioClipXRay }
        if (LBody = nil) or
           ((Trim(LBody.Get('clip_id', '')) = '') and
            ((LBody.Get('revision', 0) <= 0) or
             (Trim(LBody.Get('entry', '')) = '') or
             (Trim(LBody.Get('snapshot', '')) = ''))) then
        begin
          AResponse.Code := 422;
          AResponse.ContentType := 'application/json; charset=utf-8';
          AResponse.Content := '{"error":"Clip X-Ray requires either clip_id or library revision/entry/snapshot"}';
          Exit;
        end;
        LResp := TJSONObject.Create([
          'title', IfThen(LBody.Get('clip_id', '') <> '', 'Saved Clip ' + LBody.Get('clip_id', ''), 'Stoner Mix 5h'),
          'duration_sec', 30.0,
          'summary', TJSONObject.Create([
            'bpm', 118.5,
            'key', 'C minor',
            'warnings', TJSONArray.Create(['Dense fuzz'])
          ]),
          'acoustic_profile', TJSONObject.Create([
            'timbre_family', 'rock_guitar',
            'spectral_centroid_hz', 620,
            'band_timbres', TJSONObject.Create(['low', TJSONArray.Create([1,2,3,4,5,6,7,8,9,10,11,12,13])]),
            'beat_phase', TJSONObject.Create(['all', TJSONArray.Create([1,2,3,4,5,6,7,8,9,10,11,12])])
          ]),
          'bars', TJSONArray.Create([TJSONObject.Create(['bar', 0]), TJSONObject.Create(['bar', 1])]),
          'drum_patterns', TJSONArray.Create([TJSONObject.Create(['index', 0])])
        ]);
      end

      else if LPath = '/api/studio/tone-preview' then
      begin
        FLastTonePreviewBody := ARequest.Content;
        if FTonePreviewMode = 'wav' then
        begin
          LWav := MakeTestStereoWavBytes(48000, 24000, 440.0);
          LWavStream := TMemoryStream.Create;
          if Length(LWav) > 0 then
            LWavStream.WriteBuffer(LWav[1], Length(LWav));
          LWavStream.Position := 0;
          AResponse.Code := 200;
          AResponse.ContentType := 'audio/wav';
          AResponse.ContentLength := LWavStream.Size;
          AResponse.ContentStream := LWavStream;
          AResponse.FreeContentStream := True;
          Exit;
        end
        else
        begin
          LResp := TJSONObject.Create([
            'ok', True,
            'wav_bytes', 192044,
            'wav_sha256', StringOfChar('9', 64),
            'sample_rate', 48000,
            'channels', 2,
            'duration_sec', 4.5,
            'peak_dbfs', -9.1800003051757812,
            'rms_dbfs', -21.78,
            'crest_factor_db', 12.6,
            'dynamic_range_db', 5.4,
            'clipping_samples', 0,
            'silence_pct', 1.2,
            'dc_offset', 0.0,
            'stereo_correlation', 0.742,
            'stereo_width_pct', 28.4,
            'spectral_centroid_hz', 1245.6,
            'spectral_flatness_01', 0.0912,
            'onset_rate_per_sec', 2.4,
            'band_energy', TJSONObject.Create([
              'sub_20_60_pct', 2.1,
              'bass_60_250_pct', 34.5,
              'lowmid_250_800_pct', 31.2,
              'highmid_800_4k_pct', 28.4,
              'air_4k_20k_pct', 3.8
            ]),
            'flags', TJSONArray.Create(['healthy'])
          ]);
        end;
      end

      else if LPath = '/api/studio/wfc-graph' then
      begin
        LResp := TJSONObject.Create([
          'format', 'pythian.studio.wfc.graph.v1',
          'job_id', QueryParam(LQuery, 'job'),
          'active_role', QueryParam(LQuery, 'role'),
          'active_pass_id', IfThen(QueryParam(LQuery, 'pass') <> '', QueryParam(LQuery, 'pass'), 'graph1.voice.lead'),
          'bar', StrToIntDef(QueryParam(LQuery, 'bar'), -1),
          'cell', StrToIntDef(QueryParam(LQuery, 'cell'), -1),
          'domain_source', 'inferred_neighbor_seam',
          'has_seam_contradiction', False,
          'passes', TJSONArray.Create([
            TJSONObject.Create(['pass_id', 'layer2.production_graph', 'name', 'Production Form', 'layer', 2, 'state_count', 12]),
            TJSONObject.Create(['pass_id', 'layer3.phrase_graph', 'name', 'Phrase Arc', 'layer', 3, 'state_count', 24]),
            TJSONObject.Create(['pass_id', 'graph1.voice.lead', 'name', 'Lead Motifs', 'layer', 1, 'state_count', 48])
          ]),
          'active_constraints', TJSONArray.Create([
            TJSONObject.Create(['origin', 'operator', 'scope', 'bars 5..8', 'text', 'rest lead bars 5..8'])
          ])
        ]);
      end

      else if LPath = '/api/studio/wfc-evaluate' then
      begin
        if (LBody <> nil) and (Pos('CONTRADICT', UpperCase(LBody.Get('wfc_script', ''))) > 0) then
          LResp := TJSONObject.Create([
            'valid', False,
            'has_hard_contradiction', True,
            'rule_count', 2,
            'contradictions', TJSONArray.Create([
              TJSONObject.Create(['message', 'Incompatible rest and pin directives on bars 5..8'])
            ])
          ])
        else
          LResp := TJSONObject.Create([
            'valid', True,
            'has_hard_contradiction', False,
            'rule_count', 1,
            'affected_bars', 4,
            'contradictions', TJSONArray.Create
          ]);
      end

      else if LPath = '/api/studio/wfc-edit' then
      begin
        if LBody <> nil then FLastJobWriteBody := LBody.AsJSON;
        LResp := TJSONObject.Create([
          'job_id', 'music-wfc-edit-01',
          'status', 'queued',
          'parent_job_id', IfThen(LBody <> nil, LBody.Get('parent_job_id', ''), '')
        ]);
      end

      else if LPath = '/api/studio/inpaint-history' then
      begin
        LResp := TJSONObject.Create([
          'job_id', QueryParam(LQuery, 'job'),
          'root_job_id', 'music-track-01',
          'project_id', 'proj-mock-1',
          'project_revision', 1,
          'project_snapshot_sha256', StringOfChar('d', 64),
          'plan_sha256', StringOfChar('c', 64),
          'tonic', 7,
          'tempo_bpm', 118,
          'duration_sec', 6.1,
          'bar_count', 3,
          'inpaint_depth', 2,
          'max_inpaint_depth', 24,
          'music_frames', Int64(28800000),
          'physical_modeling', TJSONObject.Create(['enabled', True, 'active', True, 'quality', 'draft']),
          'bars', TJSONArray.Create([
            TJSONObject.Create(['bar', 0, 'start_frame', Int64(0), 'end_frame', Int64(96000)]),
            TJSONObject.Create(['bar', 1, 'start_frame', Int64(96000), 'end_frame', Int64(192000)]),
            TJSONObject.Create(['bar', 2, 'start_frame', Int64(192000), 'end_frame', Int64(288000)])
          ])
        ]);
      end

      else if LPath = '/api/studio/score-audit' then
        LResp := TJSONObject.Create([
          'format', 'pythian.studio.score.audit.v1',
          'job_id', QueryParam(LQuery, 'job'),
          'total_cells', 2295,
          'bar_count', 287,
          'parts', TJSONObject.Create([
            'lead', TJSONObject.Create([
              'note_count', 320,
              'phrase_count', 64,
              'metric_entropy_01', 0.72,
              'strong_beat_pct', 68.5,
              'one_cell_blip_pct', 8.2,
              'orphan_phrase_pct', 6.3,
              'chord_tone_pct', 78.4,
              'unresolved_phrase_end_pct', 9.4
            ])
          ]),
          'harmony_progression', TJSONObject.Create([
            'distinct_chords', 6,
            'longest_chord_run_bars', 8.0,
            'chord_hold_collapse', False
          ]),
          'flags', TJSONArray.Create(['healthy'])
        ])

      else if LPath = '/api/studio/master' then
      begin
        LResp := TJSONObject.Create([
          'task_id', 'mst-task-1',
          'status', FNextMasterStatus,
          'master_id', IfThen(FNextMasterStatus = 'completed', 'mst-ok-1', ''),
          'error_message', IfThen(FNextMasterStatus = 'failed', 'Master clip error', '')
        ]);
      end

      else if LPath = '/api/studio/master-default' then
        LResp := TJSONObject.Create(['ok', True])

      else if LPath = '/api/studio/wav-pattern-audit' then
        LResp := TJSONObject.Create([
          'format', 'pythian.studio.wav.pattern.audit.v1',
          'job_id', QueryParam(LQuery, 'job'),
          'part', StrToIntDef(QueryParam(LQuery, 'part'), 6),
          'window_req', QueryParam(LQuery, 'window'),
          'timeline_flag', QueryParam(LQuery, 'timeline'),
          'summary', TJSONObject.Create(['duration_sec', 603.44, 'rms_dbfs', -18.57, 'centroid_mean_hz', 939.8]),
          'repetition', TJSONObject.Create(['repetition_score_01', 0.721, 'longest_static_run_sec', 32.0]),
          'artifacts', TJSONObject.Create(['clipping_samples', 0, 'click_count', 0, 'beating_pairs_count', 0]),
          'ending', TJSONObject.Create(['abrupt_cutoff', False, 'verdict', 'smooth_ringout']),
          'flags', TJSONArray.Create(['healthy'])
        ])

      else if LPath = '/api/studio/wav-compare' then
        LResp := TJSONObject.Create([
          'format', 'pythian.studio.wav.compare.v1',
          'job_a', QueryParam(LQuery, 'a'),
          'job_b', QueryParam(LQuery, 'b'),
          'part', StrToIntDef(QueryParam(LQuery, 'part'), 6),
          'master_a', QueryParam(LQuery, 'master_a'),
          'master_b', QueryParam(LQuery, 'master_b'),
          'deltas', TJSONObject.Create(['wav_identical', False, 'rms_db_delta', 2.45, 'centroid_hz_delta', -35.6]),
          'window_deltas', TJSONArray.Create([
            TJSONObject.Create(['t', 0.0, 'd_rms', 2.4, 'd_cent', -35.0, 'd_bass', 1.2, 'd_hi', -1.5, 'd_corr', 0.02])
          ])
        ])

      { Real durable Multi-Collaborator endpoints }
      else if LPath = '/api/studio/collab/status' then
        LResp := GetStudioCollabStatus(FCatalogRoot)
      else if LPath = '/api/studio/collab/config' then
        LResp := SaveStudioCollabConfig(FCatalogRoot, LBody)
      else if LPath = '/api/studio/collab/reviews' then
        LResp := ListStudioCollabReviews(FCatalogRoot,
          QueryParam(LQuery, 'state'), QueryParam(LQuery, 'producer'),
          QueryParam(LQuery, 'reviewer'), QueryParam(LQuery, 'operation'), 50, 0)
      else if LPath = '/api/studio/collab/review' then
        LResp := GetStudioCollabReview(FCatalogRoot,
          QueryParam(LQuery, 'id'), QueryParam(LQuery, 'agent_id'), QueryParam(LQuery, 'role'))
      else if LPath = '/api/studio/collab/submit' then
        LResp := CreateStudioCollabReview(FCatalogRoot,
          LBody.Get('producer_agent_id', 'producer-agent'),
          LBody.Get('operation', 'generate'),
          LBody.Get('title', 'Artifact'),
          TJSONObject(LBody.Find('artifact_summary')),
          TJSONObject(LBody.Find('locked_output')),
          LBody.Get('timeout_minutes', 0.0))
      else if LPath = '/api/studio/collab/pull' then
        LResp := PullStudioCollabPending(FCatalogRoot,
          LBody.Get('agent_id', 'collaborator-agent'),
          LBody.Get('claim', True),
          LBody.Get('operation', ''),
          LBody.Get('review_id', ''))
      else if LPath = '/api/studio/collab/comment' then
        LResp := AddStudioCollabComment(FCatalogRoot, LBody.Get('review_id', ''), LBody)
      else if LPath = '/api/studio/collab/close' then
        LResp := CloseStudioCollabReview(FCatalogRoot, LBody.Get('review_id', ''), LBody)
      else if LPath = '/api/studio/collab/release' then
        LResp := ReleaseStudioCollabLock(FCatalogRoot, LBody.Get('review_id', ''), LBody)
      else
      begin
        AResponse.Code := 404;
        AResponse.ContentType := 'application/json; charset=utf-8';
        AResponse.Content := '{"error":"Unhandled mock route: ' + LPath + '"}';
        Exit;
      end;

      AResponse.Code := 200;
      AResponse.ContentType := 'application/json; charset=utf-8';
      AResponse.Content := LResp.AsJSON;
    finally
      FLock.Release;
    end;
  except
    on E: Exception do
    begin
      AResponse.Code := 422;
      AResponse.ContentType := 'application/json; charset=utf-8';
      LRow := TJSONObject.Create(['error', E.Message]);
      try
        AResponse.Content := LRow.AsJSON;
      finally
        LRow.Free;
      end;
    end;
  end;
  finally
    LResp.Free;
    LBodyData.Free;
  end;
end;

{ Helper to call an MCP tool through real JSON-RPC 2.0 wire HandleJsonRpcText }
function CallMcpTool(const AEngine: TStudioMcpEngine; const AToolName: String;
  const AArgs: TJSONObject; out ARawWire: String; out AIsError: Boolean): TJSONObject;
var
  LReq, LRespObj, LResNode, LArgClone: TJSONObject;
  LParsed, LParsedOut: TJSONData;
  LText: String;
begin
  Result := nil;
  AIsError := False;
  if AArgs <> nil then
    LArgClone := TJSONObject(AArgs.Clone)
  else
    LArgClone := TJSONObject.Create;
  LReq := TJSONObject.Create([
    'jsonrpc', '2.0',
    'id', 1,
    'method', 'tools/call',
    'params', TJSONObject.Create([
      'name', AToolName,
      'arguments', LArgClone
    ])
  ]);
  try
    ARawWire := AEngine.HandleJsonRpcText(LReq.AsJSON);
  finally
    LReq.Free;
  end;
  LParsed := GetJSON(ARawWire);
  try
    if (LParsed = nil) or (LParsed.JSONType <> jtObject) then Exit;
    LRespObj := TJSONObject(LParsed);
    if (LRespObj.Find('result') = nil) or (LRespObj.Find('result').JSONType <> jtObject) then Exit;
    LResNode := LRespObj.Objects['result'];
    AIsError := LResNode.Get('isError', False);
    if (LResNode.Find('content') <> nil) and (LResNode.Find('content').JSONType = jtArray) and
       (LResNode.Arrays['content'].Count > 0) then
    begin
      LText := LResNode.Arrays['content'].Objects[0].Get('text', '');
      LParsedOut := GetJSON(LText);
      if (LParsedOut <> nil) and (LParsedOut.JSONType = jtObject) then
        Result := TJSONObject(LParsedOut)
      else
        LParsedOut.Free;
    end;
  finally
    LParsed.Free;
  end;
end;

procedure RunCompactFloatUnitTests;
var
  LObj: TJSONObject;
  LS: String;
begin
  WriteLn('=== 1. [MCP-06] Compact Fixed-Decimal JSON Float Serializer ===');
  AssertTrue(FormatCompactJsonFloat(-9.1800003051757812) = '-9.18',
    'Formats -9.1800003051757812 -> "-9.18"');
  AssertTrue(FormatCompactJsonFloat(603.44000000000005) = '603.44',
    'Formats 603.44000000000005 -> "603.44"');
  AssertTrue(FormatCompactJsonFloat(0.0) = '0', 'Formats 0.0 -> "0"');
  AssertTrue(FormatCompactJsonFloat(-0.0) = '0', 'Formats -0.0 -> "0"');
  AssertTrue(FormatCompactJsonFloat(15.0) = '15', 'Formats 15.0 -> "15"');
  AssertTrue(FormatCompactJsonFloat(0.30000000000000004) = '0.3', 'Formats 0.30000000000000004 -> "0.3"');
  AssertTrue(FormatCompactJsonFloat(116.300003) = '116.3', '[v53-OBS-03] Snaps Single-tail 116.300003 -> "116.3"');
  AssertTrue(FormatCompactJsonFloat(899.900024) = '899.9', '[v53-OBS-03] Snaps Single-tail 899.900024 -> "899.9"');
  AssertTrue(FormatCompactJsonFloat(0.000123) = '0.000123', '[v53-OBS-03] Preserves genuine small 6-decimal Double 0.000123');

  LObj := TJSONObject.Create([
    'peak_dbfs', -9.1800003051757812,
    'duration_sec', 603.44000000000005,
    'timestamp_ms', Int64(1796809344774),
    'zero', 0.0,
    'ok', True
  ]);
  try
    LS := WriteCompactMcpJSON(LObj);
    AssertTrue(Pos('E+', LS) = 0, 'Compact JSON contains zero E+ scientific notation');
    AssertTrue(Pos('E-', LS) = 0, 'Compact JSON contains zero E- scientific notation');
    AssertTrue(Pos('"-9.18"', LS) = 0, 'Floats remain numeric JSON (not quoted strings)');
    AssertTrue(Pos('-9.18', LS) > 0, 'Contains compact -9.18');
    AssertTrue(Pos('603.44', LS) > 0, 'Contains compact 603.44');
    AssertTrue(Pos('1796809344774', LS) > 0, 'Preserves exact 64-bit integer timestamp');
  finally
    LObj.Free;
  end;
end;

procedure RunEndToEndMcpTests(const AServer: TMockStudioServer; const ACatalogRoot: String);
var
  LProdClient, LCollabClient: TStudioHttpClient;
  LProd, LCollab: TStudioMcpEngine;
  LArgs, LOut, LReqParsed, LRevObj, LStatusObj: TJSONObject;
  LWire, LRid, LLastBody: String;
  LIsErr: Boolean;
  LTools: TJSONArray;
  I: Integer;
  LFoundBatchOrch, LFoundBatchAux, LFoundReperfLevels, LFoundGenWait: Boolean;
  LFoundWavAudit, LFoundWavCompare, LFoundScoreAudit, LFoundRootLineage,
  LFoundVocalExport, LFoundVocalImport: Boolean;
  LToolCount: Integer;
  LFullXRaySize, LCompactXRaySize: Integer;
begin
  LProdClient := TStudioHttpClient.Create('http://127.0.0.1:' + IntToStr(AServer.Port));
  LProd := TStudioMcpEngine.Create(LProdClient, True, 'test-producer', 'producer');
  LCollabClient := TStudioHttpClient.Create('http://127.0.0.1:' + IntToStr(AServer.Port));
  LCollab := TStudioMcpEngine.Create(LCollabClient, True, 'test-collaborator', 'collaborator');
  try
    WriteLn('=== 2. [MCP-01] studio_overview Sorting, Counters & Deduplication ===');
    LOut := CallMcpTool(LProd, 'studio_overview', nil, LWire, LIsErr);
    try
      AssertTrue((not LIsErr) and (LOut <> nil), 'studio_overview succeeds');
      AssertTrue(LOut.Objects['counts'].Get('tracks_completed', -1) = 8,
        '[MCP-01] tracks_completed counts ONLY completed musical tracks (8, excluding 4 library_refresh/discover)');
      AssertTrue(LOut.Arrays['recent_jobs'].Count = 8, 'recent_jobs capped at 8');
      AssertTrue(LOut.Arrays['recent_jobs'].Objects[0].Get('job_id', '') = 'music-track-10',
        '[MCP-01] recent_jobs[0] is newest instrumental track (music-track-10)');
      AssertTrue(LOut.Arrays['recent_jobs'].Objects[1].Get('job_id', '') = 'music-track-09',
        '[MCP-01] recent_jobs[1] is second newest instrumental track (music-track-09)');
      AssertTrue(LOut.Objects['collaborator_mode'].Find('gated_operations') = nil,
        '[MCP-01] collaborator_mode removes duplicated root gated_operations');
      AssertTrue(LOut.Objects['collaborator_mode'].Objects['config'].Find('gated_operations') <> nil,
        '[MCP-01] collaborator_mode.config.gated_operations preserved');
      LFoundRootLineage := False;
      for I := 0 to LOut.Arrays['recent_jobs'].Count - 1 do
        if LOut.Arrays['recent_jobs'].Objects[I].Get('job_id', '') = 'music-track-07' then
          LFoundRootLineage := (LOut.Arrays['recent_jobs'].Objects[I].Get('root_job_id', '') = 'music-track-01');
      AssertTrue(LFoundRootLineage,
        '[v54-OBS-05] studio_overview traces true root_job_id="music-track-01" through reperform+inpaint chain');
    finally
      LOut.Free;
    end;

    WriteLn('=== 3. [MCP-02] studio_clip_xray (entry_snapshot_sha256 + direct clip_id) ===');
    LArgs := TJSONObject.Create(['entry_id', StringOfChar('1', 64), 'start_sec', 10.0, 'end_sec', 40.0]);
    try
      LOut := CallMcpTool(LProd, 'studio_clip_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-02] studio_clip_xray succeeds on {entry_id, start_sec, end_sec}');
        LLastBody := AServer.GetLastClipXRayBody;
        LReqParsed := TJSONObject(GetJSON(LLastBody));
        try
          AssertTrue(LReqParsed.Get('revision', 0) = 7, '[MCP-02] Sends discovery revision=7');
          AssertTrue(LReqParsed.Get('snapshot', '') = StringOfChar('e', 64), '[MCP-02] Reads entry_snapshot_sha256');
          AssertTrue(LReqParsed.Get('start_frame', Int64(-1)) = 480000, '[MCP-02] Converts start_sec=10 -> 480000 frames');
          AssertTrue(LReqParsed.Get('end_frame', Int64(-1)) = 1920000, '[MCP-02] Converts end_sec=40 -> 1920000 frames');
        finally
          LReqParsed.Free;
        end;
        AssertTrue(LOut.Objects['acoustic_profile'].Find('band_timbres') = nil,
          'Compact clip X-Ray trims raw band_timbres arrays');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['session_id', 'practice']);
    try
      LOut := CallMcpTool(LProd, 'openmic_inspect_references', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil) and
          (LOut.Arrays['style_references'].Objects[0].Integers['mined_motif_count'] = 3) and
          (LOut.Arrays['style_references'].Objects[0].Objects['estimated_phrase']
            .Arrays['lead_bass_steps'].Integers[1] = 5),
          'Open Mic reference tool carries the saved bass matches');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['clip_id', 'clip-stoner-riff-01']);
    try
      LOut := CallMcpTool(LProd, 'studio_clip_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-02] studio_clip_xray succeeds with direct clip_id');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastClipXRayBody));
        try
          AssertTrue(LReqParsed.Get('clip_id', '') = 'clip-stoner-riff-01', '[MCP-02] Sends direct clip_id to backend');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 4. [MCP-03], [MCP-14] & [LIB-07] Slim studio_job_xray (<3 KB) + aux_percussion + real levels ===');
    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'detail', 'full']);
    try
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      LFullXRaySize := Length(WriteCompactMcpJSON(LOut));
      LOut.Free;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'phrase', 2]);
    try
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue(not LIsErr and (LOut <> nil) and (LOut.Find('opening') = nil) and
          LOut.Get('return_pinned', False) and (LOut.Objects['hook_answer'].Strings['kind'] = 'backed') and
          (LOut.Objects['hook_answer'].Integers['prior_weight'] = 17) and
          (LOut.Objects['hook_answer'].Integers['weight'] = 29) and
          (LOut.Objects['hook_answer'].Integers['motion'] = -7) and
          (LOut.Objects['hook_comparison'].Objects['ending'].Arrays['performed'].Integers[1] = 55),
          'A returning hook keeps its measured answer and performed contour in compact X-Ray');
        AssertTrue((LOut.Get('take_seed', 0) = 2034) and
          (LOut.Get('lead_pick_clock', '') = 'lead-stroke-frame-v1') and
          (LOut.Arrays['recipe_instruments'].Strings[2] = 'crunch-guitar') and
          (LOut.Objects['directions'].Integers['return_bar'] = 5) and
          (LOut.Objects['passage_edit'].Strings['parent_job_id'] = 'parent-hook') and
          (LOut.Objects['passage_edit'].Objects['note_edit'].Integers['seed'] = 9917) and
          (LOut.Objects['passage_edit'].Objects['edit_report'].Arrays['active_passes'].Strings[0] = 'pitched parts/voice.2'),
          'A compact phrase retains both seeds, edit lineage, lead clock, instruments and directions');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'phrase', 1]);
    try
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil) and (LOut.Get('phrase', -1) = 1)
          and (LOut.Find('opening') = nil)
          and (LOut.Find('theme_line') <> nil) and (LOut.Find('theme_pitches') <> nil)
          and (LOut.Objects['theme_pitches'].Integers['anchor_step'] = 2)
          and (LOut.Arrays['density_preferences'].Objects[0].Integers['weight'] = 55) and
          (LOut.Objects['theme_line'].Arrays['selected_steps'].Integers[1] = 9) and
          (LOut.Objects['theme_line'].Objects['answer'].Integers['join_at'] = 3) and
          (LOut.Objects['theme_line'].Objects['answer'].Arrays['figures'].Objects[1].Integers['choices'] = 18),
          'Phrase X-Ray projects the chosen lead plan');
        AssertTrue((LOut.Find('bars') <> nil) and (LOut.Arrays['bars'].Count = 2) and
          (LOut.Arrays['bars'].Objects[0].Get('bar', -1) = 2) and
          (LOut.Arrays['bars'].Objects[0].Find('lead') = nil) and
          (LOut.Arrays['bars'].Objects[0].Find('chord_steps') = nil) and
          (LOut.Arrays['bars'].Objects[1].Arrays['chord_steps'].Integers[1] = 91) and
          (LOut.Arrays['bars'].Objects[0].Find('played_chord_releases') = nil) and
          (LOut.Arrays['bars'].Objects[1].Arrays['chord_releases'].Integers[3] = 33) and
          (LOut.Arrays['bars'].Objects[1].Arrays['played_chord_releases'].Integers[3] = 67) and
          (LOut.Arrays['bars'].Objects[1].Arrays['chord_step_masks'].Integers[1] = 12) and
          (LOut.Arrays['bars'].Objects[1].Arrays['drum_step_masks'].Integers[1] = 64) and
          (LOut.Get('sample_rate', 0) = 48000) and (Length(WriteCompactMcpJSON(LOut)) < 1024),
          'Phrase X-Ray keeps only the corresponding bars and performed drum steps');
        AssertTrue((LOut.Arrays['bars'].Objects[0].Find('kit_unknown') = nil) and
          LOut.Arrays['bars'].Objects[1].Get('kit_unknown', False),
          'Phrase X-Ray distinguishes the unknown local kit from the played snare');
        AssertTrue((LOut.Arrays['bars'].Objects[0].Find('bass_steps') = nil) and
          (LOut.Arrays['bars'].Objects[0].Arrays['bass_step_masks'].Integers[0] = 1) and
          (LOut.Arrays['bars'].Objects[1].Arrays['bass_step_masks'].Integers[0] = 5) and
          (LOut.Arrays['bars'].Objects[1].Arrays['bass_step_masks'].Integers[1] = 2) and
          (LOut.Arrays['bars'].Objects[1].Arrays['bass_steps'].Integers[1] = 210) and
          (LOut.Arrays['bars'].Objects[1].Arrays['pitch_masks'].Integers[0] = 16) and
          (LOut.Arrays['bars'].Objects[1].Arrays['pitch_masks'].Integers[1] = 32) and
          (LOut.Arrays['bars'].Objects[1].Integers['bass_carry_mask'] = 4) and
          (LOut.Arrays['bars'].Objects[1].Arrays['pitch_masks'].Integers[2] = 2),
          'Phrase X-Ray keeps bass proposals separate from attacks and ties');
        AssertTrue(LOut.Arrays['bars'].Objects[0].Get('voicing_pin_conflict', False)
          and (LOut.Arrays['bars'].Objects[1].Find('voicing_pin_conflict') = nil),
          'Phrase X-Ray reports a conflict only where present');
      finally
        LOut.Free;
      end;
      LArgs.Integers['phrase'] := 0;
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Get('phrase', -1) = 0) and
          (LOut.Find('theme_line') = nil) and (LOut.Find('theme_pitches') = nil) and
          (LOut.Find('density_preferences') = nil) and
          (LOut.Arrays['bars'].Count = 1) and
          (LOut.Arrays['bars'].Objects[0].Objects['lead'].Integers['join_requests'] = 1) and
          (LOut.Arrays['bars'].Objects[0].Objects['lead'].Arrays['join_entries'].Integers[0] = 1) and
          (LOut.Arrays['bars'].Objects[0].Objects['lead'].Arrays['entries'].Arrays[1].Integers[0] = 3180),
          'Phrase X-Ray accepts a single bar without inventing lead choices');
        AssertTrue((LOut.Find('opening') is TJSONObject) and
          LOut.Objects['opening'].Get('require_figure', False) and
          LOut.Objects['opening'].Get('develop_answer', False) and
          LOut.Objects['opening'].Get('automatic_figure', False) and
          LOut.Objects['opening'].Get('automatic_answers', False) and
          (LOut.Objects['opening'].Integers['backed_answers'] = 3) and
          (LOut.Objects['opening'].Arrays['figure_steps'].Count = 6) and
          (LOut.Objects['opening'].Arrays['source_band_accents'].Integers[1] = 8) and
          (LOut.Objects['opening'].Objects['head'].Integers['first_frame'] = 8000) and
          (LOut.Objects['opening'].Objects['head'].Find('lead_attacks') = nil) and
          (LOut.Objects['opening'].Find('steps') = nil),
          'Opening X-Ray keeps the repeat and source accents separate from the played bars');
        AssertTrue((LOut.Arrays['bars'].Objects[0].Objects['bar_source_v1'].Get('first_frame', 0) = 1440000) and
          (LOut.Arrays['bars'].Objects[0].Objects['bar_source_v1'].Get('source_id', '') = StringOfChar('b', 64)),
          'Phrase X-Ray keeps the exact coordinates of the representative bar');
        AssertTrue((LOut.Arrays['bars'].Objects[0].Get('voicing_role', '') = 'voic_power_stack') and
          (LOut.Arrays['bars'].Objects[0].Get('replaced_voicing', '') = 'voic_offbeat_stab') and
          (LOut.Arrays['bars'].Objects[0].Find('voicing_pin_conflict') = nil),
          'Phrase X-Ray reports both voicings without inventing a pin conflict');
      finally
        LOut.Free;
      end;
      LArgs.Integers['phrase'] := 3;
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'Phrase X-Ray rejects an absent phrase');
      LArgs.Floats['phrase'] := 0.5;
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'Phrase X-Ray rejects fractional indices');
      LArgs.Integers['phrase'] := 1;
      LArgs.Add('detail', 'full');
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'Phrase X-Ray never silently returns a full score');
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'detail', 'compact']);
    try
      LOut := CallMcpTool(LProd, 'studio_job_xray', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), 'studio_job_xray detail="compact" succeeds');
        LCompactXRaySize := Length(WriteCompactMcpJSON(LOut));
        AssertTrue((LFullXRaySize > 15000) and (LCompactXRaySize < 3072),
          '[MCP-03] Compact X-Ray trimmed from ' + IntToStr(LFullXRaySize) + ' B to ' +
          IntToStr(LCompactXRaySize) + ' B (< 3 KB!)');
        AssertTrue(LOut.Objects['adaptive_timbre'].Find('voice_transfers') = nil,
          '[MCP-03] Compact X-Ray omits adaptive_timbre.voice_transfers array');
        AssertTrue(LOut.Objects['adaptive_timbre'].Get('voice_transfer_count', 0) = 22,
          '[MCP-03] Compact X-Ray preserves voice_transfer_count=22');
        AssertTrue(LOut.Objects['acoustic_profile'].Find('band_timbres') = nil,
          '[MCP-03] Compact X-Ray omits acoustic_profile.band_timbres');
        AssertTrue(LOut.Objects['acoustic_profile'].Find('beat_phase') = nil,
          '[MCP-03] Compact X-Ray omits acoustic_profile.beat_phase');
        AssertTrue((LOut.Find('wfc_graph') <> nil) and (LOut.Objects['wfc_graph'].Get('provider_count', 0) = 9),
          '[MCP-03] Compact X-Ray projects wfc_graph with 9 providers');
        AssertTrue((LOut.Find('aux_percussion') <> nil) and (LOut.Objects['aux_percussion'].Get('hits', 0) = 142),
          '[MCP-14] Compact X-Ray exposes aux_percussion summary (hits=142)');
        AssertTrue((LOut.Objects['extraction'].Objects['source_activity'].Get('unknown', -1) = 3) and
          (LOut.Objects['extraction'].Objects['source_activity'].Get('kit_eligible_candidates', -1) = 2),
          'Compact X-Ray keeps source coverage and eligible drum proposals separate from score counts');
        AssertTrue(LOut.Objects['production_graph'].Objects['entry_plan'].Integers['lead'] = 8,
          'Compact X-Ray preserves optional WFC entrances');
        AssertTrue(LOut.Objects['extraction'].Get('aux_hits', 0) = 142,
          '[MCP-14] Compact X-Ray exposes extraction.aux_hits=142');
        AssertTrue((LOut.Find('levels') <> nil) and (LOut.Arrays['levels'].Integers[5] = 60),
          '[LIB-07] Compact X-Ray preserves real top-level part levels');
        AssertTrue(LOut.Arrays['parts'].Objects[0].Get('level', 0) = 80,
          '[LIB-07] Compact X-Ray preserves real parts[0].level=80');
        AssertTrue(Pos('E+0', LWire) = 0, '[MCP-06] Zero scientific notation floats on X-Ray wire output');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 5. [MCP-04], [MCP-10] & [MCP-12] Schema + batch_generate + reperform levels ===');
    LTools := BuildStudioMcpToolsList;
    LFoundBatchOrch := False; LFoundBatchAux := False; LFoundReperfLevels := False; LFoundGenWait := False;
    LFoundWavAudit := False; LFoundWavCompare := False; LFoundScoreAudit := False;
    LFoundVocalExport := False; LFoundVocalImport := False;
    LToolCount := LTools.Count;
    try
      for I := 0 to LTools.Count - 1 do
      begin
        if LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('directions') <> nil then
          with LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Objects['directions'] do
            AssertTrue((Arrays['required'].Strings[0] = 'version') and
              (Objects['properties'].Objects['opening'].Strings['type'] = 'boolean') and
              (Objects['properties'].Objects['require_figure'].Strings['type'] = 'boolean') and
              (Objects['properties'].Objects['develop_answer'].Strings['type'] = 'boolean') and
              (LTools.Objects[I].Objects['inputSchema'].Objects['properties'].
                Objects['match_phrase_backing'].Strings['type'] = 'boolean') and
              (Objects['properties'].Objects['replies'].Arrays['enum'].Strings[2] = 'through'),
              'Guitar directions expose the opening switch and reply choices');
        if (LTools.Objects[I].Get('name', '') = 'studio_learn_clip') or
           (LTools.Objects[I].Get('name', '') = 'studio_learn_bulk_style') then
          AssertTrue((LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('directions') <> nil) and
            (LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('base_style_enrichment') <> nil),
            'Learning exposes directions and independent enrichment');
        if LTools.Objects[I].Get('name', '') = 'studio_batch_generate' then
        begin
          LFoundBatchOrch := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('orchestration_mode') <> nil;
          LFoundBatchAux := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('aux_percussion') <> nil;
        end
        else if LTools.Objects[I].Get('name', '') = 'studio_reperform' then
          LFoundReperfLevels := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('levels') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_generate_from_style' then
          LFoundGenWait := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('wait_timeout_sec') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_resolve_multigraph' then
        begin
          with LTools.Objects[I].Objects['inputSchema'].Objects['properties'] do
            AssertTrue((Objects['bar_pins'].Strings['type'] = 'array') and
              (Objects['phrase_pins'].Strings['type'] = 'array') and
              (Objects['phrase_pins'].Objects['items'].Objects['properties'].Find('density') <> nil),
              'Re-solve advertises pin rows and phrase density');
        end
        else if LTools.Objects[I].Get('name', '') = 'studio_wav_pattern_audit' then
          LFoundWavAudit := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('window_sec') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_wav_compare' then
          LFoundWavCompare := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('job_b') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_score_audit' then
          LFoundScoreAudit := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('job_id') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_vocal_score_export' then
          LFoundVocalExport := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('job_id') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_import_vocal_stem' then
          LFoundVocalImport := LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('vocal_wav_path') <> nil
        else if LTools.Objects[I].Get('name', '') = 'studio_style_inspect' then
          AssertTrue(LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('style_id') <> nil,
            '[M5] studio_style_inspect schema exposes style_id')
        else if LTools.Objects[I].Get('name', '') = 'studio_blend_styles' then
          AssertTrue((LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('dimensions') <> nil) and
            (LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('constraints') <> nil),
            '[M5] studio_blend_styles schema exposes dimensions & constraints')
        else if LTools.Objects[I].Get('name', '') = 'studio_wfc_graph_inspect' then
          AssertTrue(LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('job_id') <> nil,
            '[M5] studio_wfc_graph_inspect schema exposes job_id')
        else if LTools.Objects[I].Get('name', '') = 'studio_wfc_edit' then
          AssertTrue((LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('wfc_script') <> nil) and
            (LTools.Objects[I].Objects['inputSchema'].Objects['properties'].Find('evaluate_only') <> nil),
            '[M5] studio_wfc_edit schema exposes wfc_script & evaluate_only');
      end;
    finally
      LTools.Free;
    end;
    AssertTrue(LToolCount = 81, '[M5] MCP tools list exposes 81 tools (got ' + IntToStr(LToolCount) + ')');
    AssertTrue(LFoundVocalExport and LFoundVocalImport,
      '[v61] studio_vocal_score_export & studio_import_vocal_stem schemas registered');
    AssertTrue(StudioMcpServerVersion = '63.4.0', '[v63] MCP server version is 63.4.0');
    AssertTrue(LFoundWavAudit and LFoundWavCompare and LFoundScoreAudit,
      '[v55] studio_wav_pattern_audit, studio_wav_compare & studio_score_audit schemas registered');
    AssertTrue(LFoundBatchOrch and LFoundBatchAux, '[MCP-04] studio_batch_generate schema exposes orchestration_mode & aux_percussion');
    AssertTrue(LFoundReperfLevels, '[MCP-12] studio_reperform schema exposes levels');
    AssertTrue(LFoundGenWait, '[MCP-10] studio_generate_from_style schema exposes wait_timeout_sec');

    LArgs := TJSONObject.Create(['left_style_id', 'style-first', 'right_style_id', 'style-second',
      'mix_percent', 100, 'sound_parent', 0, 'tempo_mode', 'b', 'wait', False,
      'directions', TJSONObject.Create(['version', 1, 'return_bar', 9, 'develop_answer', True])]);
    try
      LOut := CallMcpTool(LProd, 'studio_blend_styles', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), 'Blend command accepts an exact endpoint');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue(DecodeCompositionDirections(LReqParsed.Objects['multi_graph']).DevelopAnswer,
            'A blend can ask for a varied return');
          AssertTrue((LReqParsed.Objects['style_blend'].Strings['tempo_mode'] = 'b') and
            (LReqParsed.Objects['style_blend'].Integers['master_parent'] = 0) and
            (LReqParsed.Objects['style_blend'].Arrays['providers'].Objects[0].Integers['left_weight'] = 0) and
            (LReqParsed.Objects['style_blend'].Arrays['providers'].Objects[8].Integers['right_weight'] = 1),
            'Blend command separates the tempo, musical endpoints and sound choice');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'style_id', 'style-stoner-1', 'count', 2, 'duration_seconds', 60,
      'orchestration_mode', 'dynamic', 'aux_percussion', 'cowbell', 'wait', False,
      'match_phrase_backing', False,
      'directions', TJSONObject.Create(['version', 1, 'return_bar', 9,
        'focus_end_ms', 12000, 'require_figure', True, 'wait_for_guitar', True, 'follow_contour', False,
        'replies', 'single'])
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_batch_generate', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-04] studio_batch_generate submits cleanly');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue(LReqParsed.Objects['multi_graph'].Get('orchestration_mode', '') = 'dynamic',
            '[MCP-04] Client sends orchestration_mode="dynamic" in multi_graph');
          AssertTrue(LReqParsed.Objects['multi_graph'].Get('aux_percussion', '') = 'cowbell',
            '[MCP-04] Client sends aux_percussion="cowbell" in multi_graph');
          ValidateStudioMultiGraphOverrides(LReqParsed.Objects['multi_graph']);
          AssertTrue(not LReqParsed.Objects['multi_graph'].Get('match_phrase_backing', True) and
            DecodeCompositionDirections(LReqParsed.Objects['multi_graph']).RequireFigure,
            'Explicit repeat survives with an independent disabled preference');
          AssertTrue((LReqParsed.Objects['multi_graph'].Objects['directions'].Get('return_bar', 0) = 9) and
            LReqParsed.Objects['multi_graph'].Objects['directions'].Get('wait_for_guitar', False) and
            (LReqParsed.Objects['multi_graph'].Objects['directions'].Get('replies', '') = 'single') and
            not LReqParsed.Objects['multi_graph'].Objects['directions'].Get('follow_contour', True),
            'Batch transport keeps the bar and entrance directions together');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { Exercise the emitted job, including the real settings validator.
      An array sent under the wrong key would otherwise lose all pins. }
    LArgs := TJSONObject.Create(['parent_job_id', 'music-track-01', 'seed', 2026, 'wait', False,
      'bar_pins', TJSONArray.Create([TJSONObject.Create(['bar', 1, 'groove_pattern', 'gp_core_1'])]),
      'phrase_pins', TJSONArray.Create([TJSONObject.Create(['phrase', 0,
        'role', 'phr_learned_motif', 'density', 'cd_lyrical_hook'])])]);
    try
      LOut := CallMcpTool(LProd, 'studio_resolve_multigraph', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Re-solve accepts linked bar and phrase rows');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
      try
        ValidateStudioInstrumentalConfig(LReqParsed.Objects['instrumental']);
        with LReqParsed.Objects['instrumental'] do
        begin
          AssertTrue(Arrays['levels'].Integers[0] = 80, 'Re-solve preserves the saved mix');
          with Objects['multi_graph'] do
          begin
            AssertTrue((Get('physical_quality', '') = 'draft') and Get('physical_strings', False),
              'Re-solve keeps player settings');
            AssertTrue((Find('production_pins') <> nil) and
              (Arrays['production_pins'].Objects[0].Integers['bar'] = 1) and
              (Arrays['production_pins'].Objects[0].Strings['groove_pattern'] = 'gp_core_1'),
              'The job carries the bar groove');
            AssertTrue((Find('phrase_pins') <> nil) and
              (Arrays['phrase_pins'].Objects[0].Integers['phrase'] = 0) and
              (Arrays['phrase_pins'].Objects[0].Strings['role'] = 'phr_learned_motif') and
              (Arrays['phrase_pins'].Objects[0].Strings['density'] = 'cd_lyrical_hook'),
              'The job carries the role and density together');
          end;
        end;
      finally
        LReqParsed.Free;
      end;
    finally
      LArgs.Free;
    end;
    LLastBody := AServer.GetLastJobWriteBody;
    LArgs := TJSONObject.Create(['parent_job_id', 'music-track-01', 'wait', False,
      'bar_pins', TJSONObject.Create(['0', 'pulse'])]);
    try
      LOut := CallMcpTool(LProd, 'studio_resolve_multigraph', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr and (AServer.GetLastJobWriteBody = LLastBody),
        'A malformed pin cannot trigger an unpinned re-solve');
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['parent_job_id', 'music-track-01', 'wait', False,
      'tone_rigs', TJSONArray.Create([TJSONNull.Create, TJSONNull.Create, TJSONNull.Create])]);
    try
      LOut := CallMcpTool(LProd, 'studio_reperform', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Clear inherited pedalboards');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
      try
        AssertTrue((LReqParsed.Find('tone_rigs') is TJSONArray) and
          (LReqParsed.Arrays['tone_rigs'].Count = 3) and
          not LReqParsed.Arrays['tone_rigs'].Objects[2].Get('enabled', True) and
          (LReqParsed.Find('harmonic_clash_guard') = nil),
          'Explicit reset must not inherit or change the clash guard');
      finally
        LReqParsed.Free;
      end;
    finally
      LArgs.Free;
    end;

    { Editing releases alone must not implicitly enable a guard or a player. }
    LArgs := TJSONObject.Create(['parent_job_id', 'music-track-01',
      'note_length_pct', TJSONArray.Create([100, 55, 100]), 'wait', False]);
    try
      LOut := CallMcpTool(LProd, 'studio_reperform', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), 'Note length reperform succeeds');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue((LReqParsed.Find('note_length_pct') is TJSONArray) and
            (LReqParsed.Arrays['note_length_pct'].AsJSON = LArgs.Arrays['note_length_pct'].AsJSON),
            'Per-part lengths reach the server unchanged');
          AssertTrue((LReqParsed.Find('harmonic_clash_guard') = nil) and
            (LReqParsed.Find('physical_strings') = nil) and (LReqParsed.Find('levels') = nil),
            'Note length alone retains guard, engine and mix');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-12] Levels-only reperform + out-of-range rejection }
    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01',
      'levels', TJSONArray.Create([70, 85, 115, 80, 95, 65]),
      'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_reperform', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-12] studio_reperform with levels succeeds');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue((LReqParsed.Find('levels') <> nil) and (LReqParsed.Arrays['levels'].Integers[2] = 115),
            '[MCP-12] Client forwards 6-part levels array to /api/studio/job');
          AssertTrue(LReqParsed.Find('harmonic_clash_guard') = nil,
            '[MCP-12] Levels-only reperform does not force spurious harmonic_clash_guard');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01',
      'levels', TJSONArray.Create([70, 85, 180, 80, 95, 65]),
      'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_reperform', LArgs, LWire, LIsErr);
      AssertTrue(LIsErr, '[MCP-12] Rejects out-of-range level (> 150)');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 6. [MCP-05], [MCP-09] & [MCP-13] Progress in Compact + Slim job_get/job_cancel ===');
    LArgs := TJSONObject.Create(['status', 'active', 'detail', 'compact']);
    try
      LOut := CallMcpTool(LProd, 'studio_jobs_list', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Arrays['jobs'].Count = 1), '[MCP-05] Active jobs filter finds running job');
        AssertTrue(LOut.Arrays['jobs'].Objects[0].Get('stage', '') = 'render_audio_chapter_3',
          '[MCP-05] studio_jobs_list detail="compact" includes stage');
        AssertTrue(LOut.Arrays['jobs'].Objects[0].Get('done', Int64(0)) = 14482656,
          '[MCP-05] studio_jobs_list detail="compact" includes done');
        AssertTrue(LOut.Arrays['jobs'].Objects[0].Get('total', Int64(0)) = 28965313,
          '[MCP-05] studio_jobs_list detail="compact" includes total');
        AssertTrue(LOut.Arrays['jobs'].Objects[0].Find('workflow') <> nil,
          '[MCP-05] studio_jobs_list detail="compact" includes workflow');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    AServer.SetJobStatus('reperf-inflight-1', 'instrumental_reperform', 'running');
    LArgs := TJSONObject.Create(['job_id', 'reperf-inflight-1', 'detail', 'compact']);
    try
      LOut := CallMcpTool(LProd, 'studio_job_get', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Get('stage', '') = 'render_chapter_2'),
          '[MCP-05] studio_job_get detail="compact" includes stage');
        AssertTrue((LOut.Get('done', Int64(0)) = 12000000) and (LOut.Get('total', Int64(0)) = 28965313),
          '[MCP-05] studio_job_get detail="compact" includes done & total');
        AssertTrue(LOut.Find('workflow') <> nil, '[MCP-05] studio_job_get detail="compact" includes workflow');
        AssertTrue(LOut.Get('variant_summary', '') = 'Custom Fuzz Wall Take',
          '[MCP-13] studio_job_get detail="compact" surfaces in-flight request.variant_label');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-09] summary vs full vs include_style_source=true on 170 KB job }
    LArgs := TJSONObject.Create(['job_id', 'reperf-inflight-1', 'detail', 'summary']);
    try
      LOut := CallMcpTool(LProd, 'studio_job_get', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (Length(LWire) < 4096),
          '[MCP-09] studio_job_get detail="summary" omits 170 KB style_source (' + IntToStr(Length(LWire)) + ' B)');
        AssertTrue(LOut.Objects['request'].Objects['style_source'].Get('omitted', False),
          '[MCP-09] detail="summary" marks request.style_source.omitted=true');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'reperf-inflight-1', 'detail', 'full', 'include_style_source', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_job_get', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (Length(LWire) > 160000),
          '[MCP-09] detail="full" + include_style_source=true returns full 170 KB payload');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'reperf-inflight-1']);
    try
      LOut := CallMcpTool(LProd, 'studio_job_cancel', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (Length(WriteCompactMcpJSON(LOut)) < 256),
          '[MCP-09] studio_job_cancel returns compact ack (' + IntToStr(Length(WriteCompactMcpJSON(LOut))) + ' B vs 170 KB!)');
        AssertTrue(LOut.Get('ok', False) and LOut.Get('cancel_requested', False),
          '[MCP-09] studio_job_cancel returns {ok:true, cancel_requested:true}');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 7. [MCP-06] studio_tone_preview Spectral Metrics (JSON Passthrough + WAV Fallback) ===');
    AServer.SetTonePreviewMode('json');
    LArgs := TJSONObject.Create(['role', 1, 'instrument_id', 'fuzz-guitar', 'tone_rig', TJSONObject.Create(['preset', 'desert_fuzz'])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-06] studio_tone_preview JSON passthrough succeeds');
        AssertTrue(Abs(LOut.Get('spectral_centroid_hz', 0.0) - 1245.6) < 0.1,
          '[MCP-06] Passes through spectral_centroid_hz');
        AssertTrue(Abs(LOut.Get('stereo_correlation', 0.0) - 0.742) < 0.001,
          '[MCP-06] Passes through stereo_correlation');
        AssertTrue((LOut.Find('band_energy') <> nil) and (LOut.Objects['band_energy'].Get('highmid_800_4k_pct', 0.0) > 20.0),
          '[MCP-06] Passes through 5-band FFT band_energy');
        AssertTrue((Pos('E+0', LWire) = 0) and (Pos('-9.18', LWire) > 0),
          '[MCP-06] Wire JSON formats -9.1800003051757812 as compact -9.18 (no scientific notation)');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 2, 'instrument_id', 'fuzz-guitar',
      'job_id', 'cue', 'start_frame', Int64(3100000000),
      'tone_rig', TJSONObject.Create(['tone_motion', 0.35, 'pitch_motion', 0.60,
        'attack_dynamics', 0.40, 'pick_dynamics', 0.25, 'pick_separation', 0.6])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Independent motion preview request');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastTonePreviewBody));
      try
        AssertTrue((LReqParsed.Strings['source_mode'] = 'song') and
          (LReqParsed.Int64s['start_frame'] = 3100000000), 'Exact long song cue');
        with LReqParsed.Objects['tone_rig'] do
          AssertTrue(Get('enabled', False) and not Get('tone_enabled', True) and
            (Abs(Get('pitch_motion', -1.0) - 0.60) < 0.0001) and
            (Abs(Get('attack_dynamics', -1.0) - 0.40) < 0.0001) and
            (Abs(Get('pick_separation', -1.0) - 0.6) < 0.0001) and
            (Abs(Get('pick_dynamics', -1.0) - 0.25) < 0.0001) and
            (Abs(Get('tone_motion', -1.0) - 0.35) < 0.0001), 'Motion depth must not switch on amp EQ');
      finally
        LReqParsed.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 0, 'instrument_id', 'picked-rock-bass',
      'tone_rig', TJSONObject.Create(['attack_dynamics', 0.5])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'Lead-only attack dynamics rejects a bass preview');
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 2, 'instrument_id', 'fuzz-guitar',
      'tone_rig', TJSONObject.Create(['attack_dynamics', 1.01])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'MCP rejects out-of-range attack dynamics');
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 2, 'instrument_id', 'fuzz-guitar',
      'tone_rig', TJSONObject.Create(['pick_dynamics', 0.0])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Pick dynamics as the only override');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastTonePreviewBody));
      try
        with LReqParsed.Objects['tone_rig'] do
          AssertTrue(Get('enabled', False) and not Get('drive_enabled', True) and
            not Get('tone_enabled', True) and (Get('pick_dynamics', -1.0) = 0.0) and
            (Get('pitch_motion', -1.0) = 1.0) and (Get('tone_motion', -1.0) = 1.0),
            'Keep zero pick dynamics and the stock pedal and motion settings');
      finally
        LReqParsed.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 0, 'instrument_id', 'picked-rock-bass',
      'tone_rig', TJSONObject.Create(['pick_separation', 0.75])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Pick separation as the only override');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastTonePreviewBody));
      try
        with LReqParsed.Objects['tone_rig'] do
          AssertTrue(Get('enabled', False) and not Get('drive_enabled', True) and
            not Get('tone_enabled', True) and (Get('pick_dynamics', -1.0) = 1.0) and
            (Get('pick_separation', -1.0) = 0.75),
            'Repeated picks preserve the stock pedal and dynamics');
      finally
        LReqParsed.Free;
      end;
      LArgs.Objects['tone_rig'].Floats['pick_separation'] := 1.1;
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(LIsErr, 'Reject out-of-range pick separation');
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['role', 1, 'instrument_id', 'clean-guitar',
      'tone_rig', TJSONObject.Create(['double_track', 0.65])]);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      LOut.Free;
      AssertTrue(not LIsErr, 'Second guitar with the stock amp');
      LReqParsed := TJSONObject(GetJSON(AServer.GetLastTonePreviewBody));
      try
        with LReqParsed.Objects['tone_rig'] do
          AssertTrue(Get('enabled', False) and not Get('drive_enabled', True) and
            not Get('tone_enabled', True) and (Abs(Get('double_track', 0.0) - 0.65) < 0.0001),
            'Second guitar preserves the pedal settings and level');
      finally
        LReqParsed.Free;
      end;
    finally
      LArgs.Free;
    end;

    { Also test WAV fallback mode }
    AServer.SetTonePreviewMode('wav');
    LArgs := TJSONObject.Create(['role', 2, 'instrument_id', 'crunch-guitar']);
    try
      LOut := CallMcpTool(LProd, 'studio_tone_preview', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[MCP-06] studio_tone_preview raw audio/wav fallback succeeds');
        AssertTrue((LOut.Get('spectral_centroid_hz', 0.0) > 350.0) and (LOut.Get('spectral_centroid_hz', 0.0) < 900.0),
          '[MCP-06] WAV fallback computes accurate spectral_centroid_hz for 440+880 Hz tone (' +
          FormatCompactJsonFloat(LOut.Get('spectral_centroid_hz', 0.0)) + ' Hz)');
        AssertTrue(LOut.Get('stereo_correlation', 0.0) > 0.99,
          '[MCP-06] WAV fallback computes accurate stereo_correlation (+1.0 for identical L/R)');
        AssertTrue((LOut.Find('band_energy') <> nil) and
          (LOut.Objects['band_energy'].Get('lowmid_250_800_pct', 0.0) > 50.0),
          '[MCP-06] WAV fallback computes 5-band FFT energy (440 Hz lands in lowmid_250_800_pct)');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 8. [LIB-09] studio_inpaint Canonical 8-Field note_edit ===');
    AServer.SetNextJobStatus('completed');
    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01', 'start_bar', 0, 'end_bar', 1,
      'parts', TJSONArray.Create(['lead']), 'harmony', True, 'tonic_bias', 25,
      'min_pitch', 55, 'max_pitch', 84, 'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[LIB-09] studio_inpaint submits cleanly');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue(LReqParsed.Objects['note_edit'].Count = 8, '[LIB-09] note_edit has exact 8 canonical fields');
          AssertTrue(LReqParsed.Objects['note_edit'].Get('tonic', -1) = 7, '[LIB-09] note_edit includes tonic=7 from history');
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Count = 3,
            '[LIB-09] note_edit.controls.parts has 3 canonical pitched parts');
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Objects[2].Get('minimum_pitch', 0) = 55,
            '[LIB-09] Armed lead part has minimum_pitch=55');
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Objects[0].Get('minimum_pitch', -1) = 0,
            '[LIB-09] Unarmed bass part keeps canonical minimum_pitch=0..127');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 9. [MCP-08], [MCP-07], [MCP-10] & [MCP-11] Multi-Collaborator Mode Protocol ===');
    { Enable Collaborator Mode }
    LArgs := TJSONObject.Create([
      'enabled', True, 'operator_confirmed', True,
      'timeout_minutes', 15.0, 'allow_self_review', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'collab_configure', LArgs, LWire, LIsErr);
      AssertTrue((not LIsErr) and LOut.Get('enabled', False), 'Collaborator Mode enabled');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    { [MCP-08] Failed job MUST NOT open a Collaborator Review Gate! }
    AServer.SetNextJobStatus('failed');
    LArgs := TJSONObject.Create(['style_id', 'style-stoner-1', 'duration_seconds', 32, 'wait', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_generate_from_style', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (not LOut.Get('collab_gated', True)),
          '[MCP-08] Failed generate bypasses Collaborator Review Gate (collab_gated=false)');
        AssertTrue(LOut.Get('collab_gate_skipped_reason', '') = 'failed',
          '[MCP-08] Reports collab_gate_skipped_reason="failed"');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-08] Cancelled job MUST NOT open a Collaborator Review Gate! }
    AServer.SetNextJobStatus('cancelled');
    LArgs := TJSONObject.Create(['parent_job_id', 'music-track-01', 'variant_label', 'Cancelled Take', 'wait', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_reperform', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (not LOut.Get('collab_gated', True)),
          '[MCP-08] Cancelled reperform bypasses Collaborator Review Gate');
        AssertTrue(LOut.Get('collab_gate_skipped_reason', '') = 'cancelled',
          '[MCP-08] Reports collab_gate_skipped_reason="cancelled"');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-08] + [MCP-10] Timed-out active job with configurable wait_timeout_sec=1 MUST NOT lock! }
    AServer.SetNextJobStatus('running');
    LArgs := TJSONObject.Create(['style_id', 'style-stoner-1', 'duration_seconds', 600, 'wait', True, 'wait_timeout_sec', 1]);
    try
      LOut := CallMcpTool(LProd, 'studio_generate_from_style', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('timed_out', False) and (not LOut.Get('collab_gated', True)),
          '[MCP-08/10] Timed-out active render (wait_timeout_sec=1) returns directly without locking');
        AssertTrue(LOut.Get('collab_gate_skipped_reason', '') = 'timed_out',
          '[MCP-08] Reports collab_gate_skipped_reason="timed_out"');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-08] Async wait=false queued job MUST NOT lock! }
    LArgs := TJSONObject.Create(['style_id', 'style-stoner-1', 'duration_seconds', 600, 'wait', False]);
    try
      LOut := CallMcpTool(LProd, 'studio_generate_from_style', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (not LOut.Get('collab_gated', True)) and
          (LOut.Get('collab_gate_skipped_reason', '') = 'queued_async'),
          '[MCP-08] Async wait=false queued job bypasses Collaborator Review Gate');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-08] Failed master MUST NOT lock! }
    AServer.SetNextMasterStatus('failed');
    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'preset', 'streaming_balanced', 'wait', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_master_create', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (not LOut.Get('collab_gated', True)) and
          (LOut.Get('collab_gate_skipped_reason', '') = 'failed'),
          '[MCP-08] Failed studio_master_create bypasses Collaborator Review Gate');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { Confirm ZERO review locks were created by all 5 failed/cancelled/timed-out/async calls! }
    LStatusObj := GetStudioCollabStatus(ACatalogRoot);
    try
      AssertTrue(LStatusObj.Objects['counts'].Get('total', -1) = 0,
        '[MCP-08] Confirmed ZERO review gates created across failed/cancelled/timed-out/async calls');
    finally
      LStatusObj.Free;
    end;

    { [MCP-07] Completed batch_generate creates review gate WITH job_ids + first job_id! }
    AServer.SetNextJobStatus('completed');
    LArgs := TJSONObject.Create(['style_id', 'style-stoner-1', 'count', 2, 'duration_seconds', 32, 'wait', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_batch_generate', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('collab_gated', False),
          '[MCP-08] Completed studio_batch_generate DOES create Collaborator Review Gate');
        LRid := LOut.Get('review_id', '');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LRevObj := GetStudioCollabReview(ACatalogRoot, LRid, 'test-collaborator', 'collaborator');
    try
      AssertTrue((LRevObj.Objects['artifact_summary'].Get('job_id', '') <> '') and
        (LRevObj.Objects['artifact_summary'].Arrays['job_ids'].Count = 2),
        '[MCP-07] studio_batch_generate artifact_summary includes job_id & job_ids (2) for Review Center buttons');
    finally
      LRevObj.Free;
    end;

    { Collaborator pulls, comments, closes -> [MCP-11] collab_await_release deduplication! }
    LArgs := TJSONObject.Create(['review_id', LRid, 'claim', True]);
    try
      LOut := CallMcpTool(LCollab, 'collab_pull_pending', LArgs, LWire, LIsErr);
      AssertTrue((not LIsErr) and LOut.Get('found', False), 'Collaborator pulls batch review');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['review_id', LRid, 'body', 'Tight groove and mono-safe stereo!', 'severity', 'info']);
    try
      LOut := CallMcpTool(LCollab, 'collab_comment', LArgs, LWire, LIsErr);
      AssertTrue((not LIsErr) and (LOut.Get('comment_count', 0) = 1), 'Collaborator posts comment');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'review_id', LRid, 'verdict', 'approved', 'summary', 'Ready for Stage!',
      'suggested_actions', TJSONArray.Create(['Master album'])
    ]);
    try
      LOut := CallMcpTool(LCollab, 'collab_close_review', LArgs, LWire, LIsErr);
      AssertTrue((not LIsErr) and LOut.Get('lock_released', False), 'Collaborator closes review');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['review_id', LRid, 'max_wait_sec', 0]);
    try
      LOut := CallMcpTool(LProd, 'collab_await_release', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('released', False), 'Producer collects released batch review');
        AssertTrue(LOut.Find('verdict') = nil, '[MCP-11] collab_await_release omits duplicate root verdict');
        AssertTrue(LOut.Find('closing_summary') = nil, '[MCP-11] collab_await_release omits duplicate root closing_summary');
        AssertTrue(LOut.Find('suggested_actions') = nil, '[MCP-11] collab_await_release omits duplicate root suggested_actions');
        AssertTrue(LOut.Find('comments') = nil, '[MCP-11] collab_await_release omits duplicate root comments');
        AssertTrue((LOut.Find('review') <> nil) and
          (LOut.Objects['review'].Get('verdict', '') = 'approved') and
          (LOut.Objects['review'].Arrays['comments'].Count = 1),
          '[MCP-11] collab_await_release keeps one canonical review object');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-07] Completed batch_reperform & batch_master artifact_summary job_ids }
    LArgs := TJSONObject.Create([
      'parent_job_ids', TJSONArray.Create(['music-track-01']),
      'variants', TJSONArray.Create([
        TJSONObject.Create(['variant_label', 'Rig 1', 'levels', TJSONArray.Create([80, 82, 95, 78, 76, 62])]),
        TJSONObject.Create(['variant_label', 'Rig 2', 'levels', TJSONArray.Create([75, 80, 100, 78, 76, 65])])
      ]),
      'wait', True
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_batch_reperform', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('collab_gated', False), 'studio_batch_reperform gates on completion');
        LRid := LOut.Get('review_id', '');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LRevObj := GetStudioCollabReview(ACatalogRoot, LRid, 'test-collaborator', 'collaborator');
    try
      AssertTrue((LRevObj.Objects['artifact_summary'].Get('job_id', '') <> '') and
        (LRevObj.Objects['artifact_summary'].Arrays['job_ids'].Count = 2),
        '[MCP-07] studio_batch_reperform artifact_summary includes job_id & job_ids (2)');
    finally
      LRevObj.Free;
    end;

    { [MCP-08] Producer withdraws that batch_reperform review cleanly via collab_withdraw_review! }
    LArgs := TJSONObject.Create(['review_id', LRid, 'reason', 'Superseded by master sweep']);
    try
      LOut := CallMcpTool(LProd, 'collab_withdraw_review', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Get('state', '') = 'withdrawn') and LOut.Get('lock_released', False),
          '[MCP-08] collab_withdraw_review cleanly cancels obsolete lock');
        AssertTrue((LOut.Find('verdict') = nil) and (LOut.Objects['review'].Get('verdict', '') = 'withdrawn'),
          '[MCP-11] collab_withdraw_review returns deduplicated canonical review');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-07] studio_batch_master artifact_summary job_ids }
    AServer.SetNextMasterStatus('completed');
    LArgs := TJSONObject.Create([
      'job_ids', TJSONArray.Create(['music-track-01', 'music-track-02']),
      'preset', 'streaming_balanced'
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_batch_master', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('collab_gated', False), 'studio_batch_master gates on completion');
        LRid := LOut.Get('review_id', '');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LRevObj := GetStudioCollabReview(ACatalogRoot, LRid, 'test-collaborator', 'collaborator');
    try
      AssertTrue((LRevObj.Objects['artifact_summary'].Get('job_id', '') = 'music-track-01') and
        (LRevObj.Objects['artifact_summary'].Arrays['job_ids'].Count = 2),
        '[MCP-07] studio_batch_master artifact_summary includes job_id & job_ids (2)');
    finally
      LRevObj.Free;
    end;

    { [MCP-11] collab_release_lock deduplication }
    LArgs := TJSONObject.Create(['review_id', LRid, 'action', 'force_release', 'reason', 'Unit test release']);
    try
      LOut := CallMcpTool(LProd, 'collab_release_lock', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Get('state', '') = 'force_released'), 'collab_release_lock succeeds');
        AssertTrue((LOut.Find('verdict') = nil) and (LOut.Find('closing_summary') = nil) and
          (LOut.Objects['review'].Get('verdict', '') = 'force_released'),
          '[MCP-11] collab_release_lock omits duplicate root fields');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [MCP-10] studio_wait_jobs(gate_on_complete=true) + collab_submit_review }
    AServer.SetJobStatus('async-long-1', 'instrumental_style', 'completed');
    LArgs := TJSONObject.Create([
      'job_ids', TJSONArray.Create(['async-long-1']),
      'gate_on_complete', True,
      'review_title', 'Long-form 600s Take Complete'
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wait_jobs', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('collab_gated', False) and (LOut.Get('review_id', '') <> ''),
          '[MCP-10] studio_wait_jobs(gate_on_complete=true) opens review gate on completed async job');
        LRid := LOut.Get('review_id', '');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { Withdraw it and test explicit collab_submit_review (accepts completed, rejects failed!) }
    LArgs := TJSONObject.Create(['review_id', LRid, 'reason', 'Cleanup']);
    try
      LOut := CallMcpTool(LProd, 'collab_withdraw_review', LArgs, LWire, LIsErr);
      LOut.Free;
    finally
      LArgs.Free;
    end;

    AServer.SetJobStatus('async-failed-1', 'instrumental_style', 'failed');
    LArgs := TJSONObject.Create(['job_id', 'async-failed-1', 'title', 'Should Reject']);
    try
      LOut := CallMcpTool(LProd, 'collab_submit_review', LArgs, LWire, LIsErr);
      AssertTrue(LIsErr, '[MCP-08/10] collab_submit_review rejects failed/non-completed jobs');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'job_ids', TJSONArray.Create(['async-long-1', 'music-track-01']),
      'title', 'Curated shortlist for review',
      'notes', 'Compare Cand A vs Cand B'
    ]);
    try
      LOut := CallMcpTool(LProd, 'collab_submit_review', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and LOut.Get('collab_gated', False) and (LOut.Get('review_id', '') <> ''),
          '[MCP-10] collab_submit_review cleanly locks completed job(s) for review');
        LRid := LOut.Get('review_id', '');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LRevObj := GetStudioCollabReview(ACatalogRoot, LRid, 'test-collaborator', 'collaborator');
    try
      AssertTrue((LRevObj.Objects['artifact_summary'].Get('job_id', '') = 'async-long-1') and
        (LRevObj.Objects['artifact_summary'].Arrays['job_ids'].Count = 2) and
        (LRevObj.Objects['artifact_summary'].Get('notes', '') = 'Compare Cand A vs Cand B'),
        '[MCP-10/07] collab_submit_review populates job_id, job_ids, and notes in artifact_summary');
    finally
      LRevObj.Free;
    end;

    WriteLn('=== 9. [v54] studio_wav_pattern_audit & studio_wav_compare End-to-End Wire ===');
    LArgs := TJSONObject.Create([
      'job_id', 'music-track-01', 'part', 6, 'window_sec', 20.0, 'include_timeline', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wav_pattern_audit', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[v54] studio_wav_pattern_audit succeeds');
        AssertTrue(LOut.Get('format', '') = 'pythian.studio.wav.pattern.audit.v1',
          '[v54] studio_wav_pattern_audit returns expected format');
        AssertTrue((LOut.Get('window_req', '') = '20') and (LOut.Get('timeline_flag', '') = '0'),
          '[v54] studio_wav_pattern_audit forwards window=20 & timeline=0');
        AssertTrue(Pos('E+0', LWire) = 0, '[v54] Zero scientific notation on wav_pattern_audit wire output');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'job_a', 'music-track-01', 'job_b', 'music-track-02', 'part', 6,
      'master_a', 'mst-a', 'master_b', 'mst-b', 'window_sec', 30.0
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wav_compare', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[v54] studio_wav_compare succeeds');
        AssertTrue((LOut.Get('job_a', '') = 'music-track-01') and (LOut.Get('job_b', '') = 'music-track-02') and
          (LOut.Get('master_a', '') = 'mst-a') and (LOut.Get('master_b', '') = 'mst-b'),
          '[v54] studio_wav_compare forwards job_a, job_b, master_a, master_b');
        AssertTrue(Abs(LOut.Objects['deltas'].Get('rms_db_delta', 0.0) - 2.45) < 0.01,
          '[v54] studio_wav_compare preserves numeric delta payload');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('=== 10. [v55] Score Audit, Compact Inpaint History, Part Pitch Ranges, Guards & Inherit Engine ===');
    { [v54-MCP-01] studio_score_audit }
    LArgs := TJSONObject.Create(['job_id', 'music-track-01']);
    try
      LOut := CallMcpTool(LProd, 'studio_score_audit', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[v54-MCP-01] studio_score_audit succeeds');
        AssertTrue(LOut.Get('format', '') = 'pythian.studio.score.audit.v1',
          '[v54-MCP-01] studio_score_audit returns expected format');
        AssertTrue(LOut.Get('total_cells', 0) = 2295, '[v54-MCP-01] studio_score_audit returns full total_cells');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [v54-OBS-03] studio_inpaint_history compact omits bars[] unless include_bars=true & reads inpaint_depth }
    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'detail', 'compact']);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint_history', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Find('bars') = nil) and LOut.Get('bars_omitted', False),
          '[v54-OBS-03] compact studio_inpaint_history omits bars[] by default');
        AssertTrue((LOut.Get('depth', -1) = 2) and (LOut.Get('remaining_depth', -1) = 22),
          '[v54-OBS-03] compact studio_inpaint_history reads inpaint_depth=2 -> remaining_depth=22');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create(['job_id', 'music-track-01', 'detail', 'compact', 'include_bars', True]);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint_history', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut.Find('bars') <> nil) and (LOut.Arrays['bars'].Count = 3),
          '[v54-OBS-03] compact studio_inpaint_history(include_bars=true) includes bars[]');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    { [v53-OBS-07] rhythm=true rejected cleanly when neither bass nor kick is armed }
    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01', 'start_bar', 0, 'end_bar', 1,
      'parts', TJSONArray.Create(['lead']), 'rhythm', True, 'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint', LArgs, LWire, LIsErr);
      AssertTrue(LIsErr, '[v53-OBS-07] studio_inpaint rejects rhythm=true when bass & kick are both unarmed');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    { [v53-OBS-06] global min_pitch >= 60 rejected when bass is armed }
    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01', 'start_bar', 0, 'end_bar', 1,
      'parts', TJSONArray.Create(['bass', 'lead']), 'min_pitch', 62, 'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint', LArgs, LWire, LIsErr);
      AssertTrue(LIsErr, '[v53-OBS-06] studio_inpaint blocks global min_pitch >= 60 choking armed bass');
      LOut.Free;
    finally
      LArgs.Free;
    end;

    { [v53-OBS-06] + [v54-OBS-01] + [v53-OBS-08] part_pitch_ranges + engine="inherit" preserves draft + 120-char label }
    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01', 'start_bar', 0, 'end_bar', 1,
      'parts', TJSONArray.Create(['bass', 'lead']),
      'part_pitch_ranges', TJSONObject.Create([
        'bass', TJSONObject.Create(['min_pitch', 36, 'max_pitch', 54]),
        'lead', TJSONObject.Create(['min_pitch', 60, 'max_pitch', 79])
      ]),
      'engine', 'inherit',
      'commit_label', StringOfChar('A', 120),
      'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_inpaint', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[v55] studio_inpaint with part_pitch_ranges + inherit + 120-char label succeeds');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Objects[0].Get('minimum_pitch', 0) = 36,
            '[v53-OBS-06] Bass receives independent part_pitch_ranges min_pitch=36');
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Objects[0].Get('maximum_pitch', 0) = 54,
            '[v53-OBS-06] Bass receives independent part_pitch_ranges max_pitch=54');
          AssertTrue(LReqParsed.Objects['note_edit'].Objects['controls'].Arrays['parts'].Objects[2].Get('minimum_pitch', 0) = 60,
            '[v53-OBS-06] Lead receives independent part_pitch_ranges min_pitch=60');
          AssertTrue(LReqParsed.Get('physical_strings', False) and (LReqParsed.Get('physical_quality', '') = 'draft'),
            '[v54-OBS-01] engine="inherit" explicitly preserves parent physical_quality="draft"');
          AssertTrue(Length(LReqParsed.Get('variant_label', '')) = 120,
            '[v53-OBS-08] commit_label preserves >80 chars up to 160 (got ' + IntToStr(Length(LReqParsed.Get('variant_label', ''))) + ')');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    WriteLn('--- [G1/G2] Behavioral MCP WFC graph inspection & WFC edit tests ---');
    LArgs := TJSONObject.Create([
      'job_id', 'music-track-01',
      'role', 'harmony',
      'bar', 4,
      'cell', 32,
      'pass_id', 'layer3.phrase_graph'
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wfc_graph_inspect', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[G1] studio_wfc_graph_inspect succeeds with explicit pass_id');
        AssertTrue(LOut.Get('active_pass_id', '') = 'layer3.phrase_graph',
          '[G1] studio_wfc_graph_inspect forwards &pass=layer3.phrase_graph');
        AssertTrue((LOut.Get('active_role', '') = 'harmony') and (LOut.Get('bar', -1) = 4) and (LOut.Get('cell', -1) = 32),
          '[G1] studio_wfc_graph_inspect forwards role, bar, and cell query params');
        AssertTrue(LOut.Get('domain_source', '') = 'inferred_neighbor_seam',
          '[G1] studio_wfc_graph_inspect preserves domain_source honesty metadata');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01',
      'wfc_script', 'rest lead bars 5..8',
      'evaluate_only', True
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wfc_edit', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[G2] studio_wfc_edit evaluate_only=true succeeds');
        AssertTrue(LOut.Get('evaluate_only', False) and LOut.Get('valid', False) and
          (not LOut.Get('has_hard_contradiction', True)),
          '[G2] studio_wfc_edit evaluate_only returns valid evaluation without queueing');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01',
      'wfc_script', 'CONTRADICT lead bars 5..8',
      'evaluate_only', False,
      'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wfc_edit', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[G2] studio_wfc_edit contradiction returns structured block response');
        AssertTrue((not LOut.Get('applied', True)) and LOut.Get('blocked_by_contradiction', False) and
          LOut.Get('last_valid_audition_preserved', False),
          '[G2] studio_wfc_edit blocks hard contradiction and preserves last valid audition');
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

    LArgs := TJSONObject.Create([
      'parent_job_id', 'music-track-01',
      'wfc_script', 'rest lead bars 5..8',
      'label', 'thin bridge lead',
      'seed', 909,
      'evaluate_only', False,
      'wait', False
    ]);
    try
      LOut := CallMcpTool(LProd, 'studio_wfc_edit', LArgs, LWire, LIsErr);
      try
        AssertTrue((not LIsErr) and (LOut <> nil), '[G2] studio_wfc_edit valid non-waiting submit succeeds');
        AssertTrue(LOut.Get('applied', False) and (LOut.Get('job_id', '') = 'music-wfc-edit-01'),
          '[G2] studio_wfc_edit queues wfc-edit job and returns applied=true');
        LReqParsed := TJSONObject(GetJSON(AServer.GetLastJobWriteBody));
        try
          AssertTrue((LReqParsed.Get('origin', '') = 'mcp') and
            (LReqParsed.Get('wfc_script', '') = 'rest lead bars 5..8') and
            (LReqParsed.Get('label', '') = 'thin bridge lead') and
            (LReqParsed.Get('seed', 0) = 909),
            '[G2] studio_wfc_edit POST payload carries origin=mcp, wfc_script, label, and seed');
        finally
          LReqParsed.Free;
        end;
      finally
        LOut.Free;
      end;
    finally
      LArgs.Free;
    end;

  finally
    LCollab.Free;
    LProd.Free;
  end;
end;

var
  LTempRoot: String;
  LPort: Word;
  LServer: TMockStudioServer;
begin
  LTempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'pythian-mcp-collab-' + IntToStr(GetProcessID) + '-' + IntToStr(GetTickCount64);
  ForceDirectories(LTempRoot);
  LPort := Word(28100 + (GetTickCount64 mod 1000));
  LServer := TMockStudioServer.Create(LTempRoot, LPort);
  try
    RunCompactFloatUnitTests;
    LServer.Start;
    try
      RunEndToEndMcpTests(LServer, LTempRoot);
    finally
      LServer.Stop;
    end;
  finally
    LServer.Free;
    RemoveDirRecursive(LTempRoot);
  end;
  WriteLn('========================================');
  WriteLn('MCP END-TO-END TESTS — PASSED: ', GPassed, '   FAILED: ', GFailed);
  if GFailed > 0 then ExitCode := 1;
end.
