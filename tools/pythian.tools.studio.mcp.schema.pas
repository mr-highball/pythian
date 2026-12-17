(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.mcp.schema;

{$mode delphi}
{$H+}

interface

uses
  fpjson;

const
  StudioMcpServerName = 'pythian-studio-mcp';
  StudioMcpServerVersion = '63.4.0';
  StudioMcpProtocolVersion = '2025-03-26';

function BuildStudioMcpInstructions: String;
function BuildStudioMcpToolsList: TJSONArray;
function BuildStudioMcpResourcesList: TJSONArray;
function BuildStudioMcpPromptsList: TJSONArray;
function BuildStudioMcpPromptContent(const AName: String;
  const AArgs: TJSONObject): TJSONObject;

implementation

uses
  SysUtils,
  StrUtils,
  pythian.audio;

function PropStr(const ADesc: String; const AEnum: array of String): TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'string');
  Result.Add('description', ADesc);
  if Length(AEnum) > 0 then
  begin
    LArr := TJSONArray.Create;
    for I := Low(AEnum) to High(AEnum) do LArr.Add(AEnum[I]);
    Result.Add('enum', LArr);
  end;
end;

function PropInt(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'integer', 'description', ADesc]);
end;

function PropNum(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'number', 'description', ADesc]);
end;

function PropBool(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'boolean', 'description', ADesc]);
end;

function PropArrStr(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'array', 'description', ADesc,
    'items', TJSONObject.Create(['type', 'string'])]);
end;

function PropArrAny(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'array', 'description', ADesc]);
end;

function PropObj(const ADesc: String): TJSONObject;
begin
  Result := TJSONObject.Create(['type', 'object', 'description', ADesc]);
end;

function MakeSchema(const AProps: TJSONObject; const ARequired: array of String): TJSONObject;
var
  LReq: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'object');
  Result.Add('properties', AProps);
  if Length(ARequired) > 0 then
  begin
    LReq := TJSONArray.Create;
    for I := Low(ARequired) to High(ARequired) do LReq.Add(ARequired[I]);
    Result.Add('required', LReq);
  end;
end;

function PinRows(const APhrase: Boolean): TJSONObject;
const
  BarFields: array[0..10] of String = ('arc', 'texture', 'feel', 'fx',
    'drum_phrase', 'groove_pattern', 'voicing_role', 'orch_bass',
    'orch_harmony', 'orch_lead', 'orch_perc');
var
  Props, Row: TJSONObject;
  I, Limit: Integer;
  Key: String;
begin
  Props := TJSONObject.Create;
  if APhrase then
  begin
    Key := 'phrase';
    Limit := 128;
    Props.Add('role', PropStr('Phrase role from the phrase graph', []));
    Props.Add('density', PropStr('Lead density', ['cd_tacet', 'cd_sparse_sing',
      'cd_lyrical_hook', 'cd_driving_peak']));
  end
  else
  begin
    Key := 'bar';
    Limit := 256;
    for I := Low(BarFields) to High(BarFields) do
      Props.Add(BarFields[I], PropStr('Production graph token or instrument ID', []));
  end;
  Props.Add(Key, TJSONObject.Create(['type', 'integer', 'minimum', 0, 'maximum', Limit - 1]));
  Row := MakeSchema(Props, [Key]);
  Row.Add('additionalProperties', False);
  Row.Add('minProperties', 2);
  Result := TJSONObject.Create(['type', 'array', 'items', Row, 'maxItems', Limit,
    'description', 'Use one row per zero-based ' + Key + ' with the choices to pin.']);
end;

function DirectionSchema: TJSONObject;
var
  P: TJSONObject;
begin
  P := TJSONObject.Create;
  P.Add('version', TJSONObject.Create(['type', 'integer', 'enum', TJSONArray.Create([1])]));
  P.Add('opening', PropBool('Default true. For replies alone set false and omit all opening fields.'));
  P.Add('replies', PropStr('Ordinary learned phrases. Allow pairs, solo breaks or continuous backing.',
    ['auto', 'single', 'through']));
  P.Add('source_id', PropStr('Optional recording hash for the opening.', []));
  P.Add('focus_start_ms', PropInt('Start of source passage.'));
  P.Add('focus_end_ms', PropInt('Exclusive end. Two zeros select the whole recording.'));
  P.Add('prefer_bass_accents', PropBool('Favor shared attacks.'));
  P.Add('follow_contour', PropBool('Follow the lead line. Default true.'));
  P.Add('follow_breaks', PropBool('Allow measured breaks. Default true.'));
  P.Add('follow_pairs', PropBool('Allow paired notes within those breaks. Default true.'));
  P.Add('require_breaks', PropBool('Require an observed opening break.'));
  P.Add('require_figure', PropBool('Keep a repeated lead rhythm with a common bass and drum ' +
    'accent in the source. Requires a focused opening, Learned Groove and Learned Motifs.'));
  P.Add('develop_answer', PropBool('Prefer a different measured ending with the same rhythm on a return. ' +
    'Requires follow_contour, Learned Groove and Learned Motifs. Leave return_bar at 0 for automatic placement.'));
  P.Add('wait_for_guitar', PropBool('Delay drums until the guitar finishes.'));
  P.Add('phrase_end_step', PropInt('Opening length in eighth notes. Use 0 or 2 to 16.'));
  P.Add('latest_eligible_step', PropInt('Latest drum eligibility in eighth notes. Use 0 to 16.'));
  P.Add('return_bar', PropInt('Use -1 for no return, 0 for automatic or an odd bar from 3 onward.'));
  Result := MakeSchema(P, ['version']);
  Result.Add('description', 'Experimental guitar directions. Omit for automatic generation.');
  Result.Add('additionalProperties', False);
end;

procedure AddTool(const AList: TJSONArray; const AName, ADesc: String;
  const ASchema: TJSONObject; const AReadOnly, ADestructive, AIdempotent: Boolean;
  const AOpenWorld: Boolean = False);
var
  LT, LAnn: TJSONObject;
begin
  LT := TJSONObject.Create;
  LT.Add('name', AName);
  LT.Add('description', ADesc);
  LT.Add('inputSchema', ASchema);
  LAnn := TJSONObject.Create;
  LAnn.Add('readOnlyHint', AReadOnly);
  LAnn.Add('destructiveHint', ADestructive);
  LAnn.Add('idempotentHint', AIdempotent);
  LAnn.Add('openWorldHint', AOpenWorld);
  LT.Add('annotations', LAnn);
  AList.Add(LT);
end;

function BuildStudioMcpInstructions: String;
begin
  Result :=
    'Pythian Studio MCP Server (v' + StudioMcpServerVersion + ') provides comprehensive, token-conserving ' +
    'control over Pythian Studio: zero-token local/URL audio ingestion, slicing, pure-DSP Clip X-Ray, ' +
    'single & bulk multi-source WFC style learning, long-form generation, batch track sweeps, hardware ' +
    'pedalboard/amp tone-rig variations, multi-track Guided Inpaint with Git-Blame & surgical per-track ' +
    'revert, non-destructive 2-pass WAV mastering, pure-Pascal DSP audio critique, Stage album management, ' +
    'and Multi-Collaborator Mode review gates.' + #10 +
    'TOKEN-SAVING RULES:' + #10 +
    '1. Start with studio_overview (1 compact call) instead of listing every collection.' + #10 +
    '2. Keep detail="compact" (default) and use pagination/filters on list tools.' + #10 +
    '3. Use studio_batch_generate, studio_batch_reperform, studio_batch_master, and studio_wait_jobs ' +
    'instead of looping 1-by-1 tool calls or polling loops.' + #10 +
    '4. Use studio_score_audit (~2 KB) for score-level melodic phrasing, beat-anchor entropy, cadence resolution & chord stagnation critique, studio_wav_pattern_audit (~2-4 KB) for full-track WAV timeline, repetition, beating/click/mid-track cutoff & ending audit, studio_wav_compare for A/B deltas, and studio_audio_metrics (~150 tokens) for scalar DSP summary.' + #10 +
    'MULTI-COLLABORATOR MODE:' + #10 +
    '- Only enable via collab_configure(enabled=true, operator_confirmed=true, timeout_minutes=N) when the ' +
    'operator explicitly asks to work in collaborator mode and specifies/confirms a timeout in minutes.' + #10 +
    '- When active, completed output-producing tools return a locked review_id (or wait if wait_for_review=true). ' +
    'Failed, cancelled, timed-out, or async queued jobs are NEVER locked and return directly to the Producer; ' +
    'use studio_wait_jobs(gate_on_complete=true) or collab_submit_review once long-form jobs complete, and ' +
    'collab_withdraw_review to cancel an obsolete pending_review/in_review lock. ' +
    'The Collaborator Agent pulls via collab_pull_pending -> audits via studio_score_audit/studio_wav_pattern_audit/studio_wav_compare/studio_audio_metrics/studio_job_xray ' +
    '-> posts feedback via collab_comment -> unlocks via collab_close_review(verdict, summary). ' +
    'The Producer Agent then receives both the unlocked output and canonical review via collab_await_release. ' +
    'If no collaborator responds before timeout_minutes elapses, the lock auto-releases.';
end;

function BuildStudioMcpToolsList: TJSONArray;
var
  P: TJSONObject;
begin
  Result := TJSONArray.Create;

  { ==== 1. ORIENTATION & CATALOG DISCOVERY (4) ==== }
  P := TJSONObject.Create;
  AddTool(Result, 'studio_overview',
    'Ultra-compact single-call dashboard of Pythian Studio: server status, active worker queue, library/clip/style/album/track counts, and Collaborator Mode status.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('role', PropStr('Optional role filter', ['all', 'bass', 'harmony', 'lead']));
  P.Add('query', PropStr('Optional case-insensitive keyword filter (e.g. guitar, piano, synth, japan)', []));
  P.Add('physical_only', PropBool('Return only physical-string-engine capable instruments'));
  P.Add('include_presets', PropBool('Include curated hardware pedalboard/amp tone rig presets (default true)'));
  AddTool(Result, 'studio_catalog_instruments',
    'Search the 104 built-in Studio instruments, percussion kits, and curated hardware pedalboard/amp presets.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('family', PropStr('Optional family filter', ['all', 'electric_guitar', 'bass', 'synth', 'acoustic']));
  P.Add('query', PropStr('Optional preset search keyword', []));
  AddTool(Result, 'studio_tone_rig_presets',
    'List curated hardware Pedalboard, Amp, Cabinet & Electronic FX presets with exact preset IDs and normalized 0..1 knob defaults for studio_reperform / studio_batch_reperform.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_request', PropObj('Complete Studio job write object to preflight-validate before enqueuing'));
  AddTool(Result, 'studio_preflight',
    'Validate a Studio job request and check worker/resource readiness before launching heavy renders.',
    MakeSchema(P, ['job_request']), True, False, True);

  { ==== 2. SOURCE LIBRARY & ZERO-TOKEN AUDIO INGESTION (7) ==== }
  P := TJSONObject.Create;
  P.Add('collection', PropStr('Filter by collection folder name', []));
  P.Add('search', PropStr('Case-insensitive substring match on title, artist, filename, or tags', []));
  P.Add('limit', PropInt('Maximum entries to return (default 25, max 200)'));
  P.Add('offset', PropInt('Pagination offset (default 0)'));
  AddTool(Result, 'studio_library_list',
    'List source recordings in the Studio Samples library with compact pagination and filtering.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('wait', PropBool('Wait for discovery scan job to finish (default true)'));
  AddTool(Result, 'studio_library_scan',
    'Scan local-audio/collections/ to discover new recordings and refresh metadata.',
    MakeSchema(P, []), False, False, True);

  P := TJSONObject.Create;
  P.Add('local_path', PropStr('Absolute path to a local audio file (WAV, MP3, FLAC, OGG, M4A; non-WAV auto-transcodes via ffmpeg)', []));
  P.Add('title', PropStr('Track title (defaults to filename stem)', []));
  P.Add('collection', PropStr('Target collection folder name (e.g. stoner-rock, chillwave)', []));
  P.Add('artist', PropStr('Artist or creator metadata', []));
  P.Add('tags', PropStr('Comma-separated genre/style tags', []));
  P.Add('license', PropStr('Origin or license note (default: Private operator reference recording)', []));
  P.Add('notes', PropStr('Optional musical notes (key, tuning, tempo)', []));
  AddTool(Result, 'studio_library_import_file',
    'Zero-token local audio import: reads WAV/MP3/FLAC directly from disk and uploads to Studio Samples without any PCM touching LLM tokens.',
    MakeSchema(P, ['local_path']), False, False, False);

  P := TJSONObject.Create;
  P.Add('url', PropStr('http:// or https:// audio URL to download directly into Studio Samples', []));
  P.Add('title', PropStr('Track title', []));
  P.Add('collection', PropStr('Target collection folder name', []));
  P.Add('artist', PropStr('Artist or creator metadata', []));
  P.Add('tags', PropStr('Comma-separated genre/style tags', []));
  P.Add('license', PropStr('Origin or license note', []));
  P.Add('notes', PropStr('Optional notes', []));
  P.Add('max_size_mb', PropInt('Maximum download size in MiB (1..64, default 64)'));
  AddTool(Result, 'studio_library_import_url',
    'Zero-token audio download & import: downloads http(s) audio natively, converts to 16-bit WAV if needed, and indexes into Studio Samples.',
    MakeSchema(P, ['url']), False, False, False, True);

  P := TJSONObject.Create;
  P.Add('entry_id', PropStr('Library entry_id (from studio_library_list)', []));
  P.Add('start_sec', PropNum('Optional start time in seconds (default 0)'));
  P.Add('end_sec', PropNum('Optional end time in seconds (default full track)'));
  P.Add('bins', PropInt('Number of envelope bins (8..256, default 64)'));
  AddTool(Result, 'studio_library_waveform',
    'Fetch compact peak/RMS waveform envelope bins for a source recording to find drops, riffs, or quiet sections.',
    MakeSchema(P, ['entry_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('entry_id', PropStr('Library entry_id to remove', []));
  P.Add('confirm', PropBool('Must be true to confirm deletion'));
  AddTool(Result, 'studio_library_delete',
    'Remove a source recording from the Studio library (requires confirm=true).',
    MakeSchema(P, ['entry_id', 'confirm']), False, True, False);

  P := TJSONObject.Create;
  P.Add('clip_id', PropStr('Saved clip_id to inspect directly (from studio_clips_list); supply either clip_id or entry_id', []));
  P.Add('entry_id', PropStr('Library entry_id to inspect (supply either clip_id or entry_id)', []));
  P.Add('start_sec', PropNum('Slice start time in seconds (default 0; ignored when clip_id is given)'));
  P.Add('end_sec', PropNum('Slice end time in seconds (default start_sec + 30; ignored when clip_id is given)'));
  P.Add('probe_bpm', PropNum('Optional manual BPM grid probe override (40..240)'));
  P.Add('detail', PropStr('Output verbosity', ['compact', 'full']));
  AddTool(Result, 'studio_clip_xray',
    'Run pure-DSP Clip X-Ray on a saved clip_id or source library slice {entry_id, start_sec, end_sec} to measure BPM, key, HPSS split, acoustic fingerprint, and transcribed bass/chord/lead/drum density.',
    MakeSchema(P, []), True, False, True);

  { ==== 3. SAVED CLIPS (3) ==== }
  P := TJSONObject.Create;
  P.Add('source_id', PropStr('Filter by parent source entry_id', []));
  P.Add('tag', PropStr('Filter by tag/classification', []));
  P.Add('search', PropStr('Search clip label or parent title', []));
  P.Add('limit', PropInt('Maximum clips to return (default 30, max 200)'));
  P.Add('offset', PropInt('Pagination offset (default 0)'));
  AddTool(Result, 'studio_clips_list',
    'List saved sliced clips from the Samples workspace.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('entry_id', PropStr('Source library entry_id', []));
  P.Add('start_sec', PropNum('Clip start in seconds'));
  P.Add('end_sec', PropNum('Clip end in seconds'));
  P.Add('label', PropStr('Optional human-readable clip label', []));
  P.Add('tags', PropStr('Optional comma-separated tags', []));
  AddTool(Result, 'studio_clip_save',
    'Save a lossless named slice from a library recording.',
    MakeSchema(P, ['entry_id', 'start_sec', 'end_sec']), False, False, False);

  P := TJSONObject.Create;
  P.Add('clip_ids', PropArrStr('One or more saved clip_id values to delete'));
  AddTool(Result, 'studio_clip_delete',
    'Delete one or more saved clips by clip_id.',
    MakeSchema(P, ['clip_ids']), False, True, False);

  { ==== 4. SAVED STYLES & BULK LEARNING (6) ==== }
  P := TJSONObject.Create;
  P.Add('search', PropStr('Optional style name filter', []));
  P.Add('limit', PropInt('Maximum styles to return (default 50)'));
  AddTool(Result, 'studio_styles_list',
    'List saved reusable learned WFC styles with corpus bar counts, motifs, and sound metadata.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed instrumental job_id whose learned WFC style will be saved', []));
  P.Add('name', PropStr('Name for the saved reusable style', []));
  P.Add('keep_entrance', PropStr('Explicitly remember a directed guitar and drum entrance for future takes', ['prefer', 'lock']));
  P.Add('keep_relationships', PropArrAny('Optional array of explicitly kept relationship discoveries ({kind, relation_id, role, phrase_index, start_bar, end_bar, steps, weight, locked, source_span, label}) saved to a new child style without mutating parents'));
  P.Add('keep_relationships_mode', PropStr('Carry-forward mode for parent kept relationships: append (default) or replace', ['append', 'replace']));
  P.Add('keep_behaviors', PropStr('Optional serialized TMusicalBehaviorBundle text saved on the child style', []));
  AddTool(Result, 'studio_style_save',
    'Save a completed track''s learned WFC model and sound profile as a reusable Style.',
    MakeSchema(P, ['job_id', 'name']), False, False, False);

  P := TJSONObject.Create;
  P.Add('style_id', PropStr('Saved style_id to rename', []));
  P.Add('name', PropStr('New style name', []));
  AddTool(Result, 'studio_style_rename',
    'Rename an existing saved Style.',
    MakeSchema(P, ['style_id', 'name']), False, False, True);

  P := TJSONObject.Create;
  P.Add('style_id', PropStr('Saved style_id to delete', []));
  P.Add('confirm', PropBool('Must be true to confirm deletion'));
  AddTool(Result, 'studio_style_delete',
    'Delete a saved Style (requires confirm=true).',
    MakeSchema(P, ['style_id', 'confirm']), False, True, False);

  P := TJSONObject.Create;
  P.Add('entry_id', PropStr('Source library entry_id (or omit if clip_id is provided)', []));
  P.Add('clip_id', PropStr('Saved clip_id to learn from', []));
  P.Add('start_sec', PropNum('Optional start time in seconds (ignored for whole_track=true or clip_id)'));
  P.Add('end_sec', PropNum('Optional end time in seconds'));
  P.Add('whole_track', PropBool('Learn from the whole source recording (default false if start/end given)'));
  P.Add('tags', PropStr('Optional comma-separated genre/style tags', []));
  P.Add('duration_seconds', PropInt('Generated output length in seconds (8..86400, default 32)'));
  P.Add('seed', PropInt('Deterministic WFC seed (default random)'));
  P.Add('instruments', PropArrStr('Optional 3 instrument IDs [bass, harmony, lead], default ["auto","auto","auto"]'));
  P.Add('percussion_kit', PropStr('Optional percussion kit key (default auto)', []));
  P.Add('physical_strings', PropBool('Enable Physical String Engine (default true)'));
  P.Add('physical_drums', PropStr('Physical Percussion Engine override (auto follows physical_strings)', ['auto', 'on', 'off']));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset/knobs ({preset?, kick_tune?, kick_punch?, kick_damp?, snare_tune?, snare_wires?, snare_damp?, snare_bleed?, hat_brightness?, hat_wash?, hat_tightness?, cymbal_size?, overhead_room?, bus_glue?, human_feel?, beater?})'));
  P.Add('physical_quality', PropStr('Physical engine quality tier', ['draft', 'studio', 'luthiery']));
  P.Add('directions', DirectionSchema);
  P.Add('match_phrase_backing', PropBool('Experimental. Prefer learned lead rhythms that fit ' +
    'the bass and drums across two bars. A focused opening may keep a repeated figure.'));
  P.Add('evolution_steps', PropInt('Multi-scale WFC evolution rounds (0..10, default 0)'));
  P.Add('adaptive_timbre_pct', PropInt('Experimental adaptive timbre alignment 0..100 (0 = off)'));
  P.Add('vocal_mode', PropStr('Experimental pure-Pascal Mid/Side vocal handling: include (default, vocals feed Lead/Harmony), remove (attenuate center vocals before learning), or split (mine dedicated Vocal track + call-and-response)', ['include', 'remove', 'split']));
  P.Add('vocal_guide_instrument', PropStr('Guide voice for split Vocal track auditioning', ['auto', 'vocal-guide-ooh', 'vocal-guide-aah', 'electric-piano', 'off']));
  P.Add('vocal_level_pct', PropInt('Split Vocal track mix level 0..150 (default 78)'));
  P.Add('vocal_muted', PropBool('Mute the synthetic guide vocal in the master mix while still exporting vocal-score.json and Vocal stem'));
  P.Add('base_style_id', PropStr('Optional saved style_id prior to blend while learning', []));
  P.Add('base_style_enrichment', PropInt('Optional drum suggestions 0..100 on uncertain steps only, default 0'));
  P.Add('base_style_weight', PropInt('Identity 0..90 (zero retains clip sound) when base_style_id is set (default 50)'));
  P.Add('base_style_sound', PropBool('Inherit base style sound when base_style_id is set (default true)'));
  P.Add('auto_save_style_name', PropStr('Optional style name to automatically save on completion', []));
  P.Add('album_id', PropStr('Optional custom album_id to automatically append the completed track to', []));
  P.Add('wait', PropBool('Wait for worker completion before returning (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, block until review closes or times out (default false)'));
  AddTool(Result, 'studio_learn_clip',
    'Learn a WFC musical corpus from a single recording slice or saved clip and render an instrumental track. Collab-gated on completion when Collaborator Mode is ON.',
    MakeSchema(P, []), False, False, False);

  P := TJSONObject.Create;
  P.Add('items', PropArrAny('Array of {entry_id?, clip_id?, whole_track?, start_sec?, end_sec?, influence?(1..16), tags?} to bulk-learn together'));
  P.Add('auto_save_style_name', PropStr('Style name to save the learned multi-source corpus under', []));
  P.Add('filter_label', PropStr('Optional learning label filter', []));
  P.Add('duration_seconds', PropInt('Showcase track length in seconds (default 32)'));
  P.Add('seed', PropInt('Deterministic WFC seed'));
  P.Add('instruments', PropArrStr('Optional [bass, harmony, lead] IDs (default auto)'));
  P.Add('physical_strings', PropBool('Enable Physical String Engine (default true)'));
  P.Add('physical_drums', PropStr('Physical Percussion Engine override (auto follows physical_strings)', ['auto', 'on', 'off']));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset/knobs ({preset?, kick_tune?, kick_punch?, kick_damp?, snare_tune?, snare_wires?, snare_damp?, snare_bleed?, hat_brightness?, hat_wash?, hat_tightness?, cymbal_size?, overhead_room?, bus_glue?, human_feel?, beater?})'));
  P.Add('physical_quality', PropStr('Physical engine tier', ['draft', 'studio', 'luthiery']));
  P.Add('directions', DirectionSchema);
  P.Add('match_phrase_backing', PropBool('Experimental. Prefer learned lead rhythms that fit ' +
    'the bass and drums across two bars. A focused opening may keep a repeated figure.'));
  P.Add('evolution_steps', PropInt('WFC evolution rounds (0..10)'));
  P.Add('adaptive_timbre_pct', PropInt('Adaptive timbre 0..100 (default 0)'));
  P.Add('vocal_mode', PropStr('Experimental pure-Pascal vocal handling: include (default), remove, or split (dedicated Vocal track)', ['include', 'remove', 'split']));
  P.Add('vocal_guide_instrument', PropStr('Guide voice for split Vocal track', ['auto', 'vocal-guide-ooh', 'vocal-guide-aah', 'electric-piano', 'off']));
  P.Add('vocal_level_pct', PropInt('Split Vocal track mix level 0..150 (default 78)'));
  P.Add('vocal_muted', PropBool('Mute synthetic guide vocal in mix while retaining Vocal blueprint/stem'));
  P.Add('base_style_id', PropStr('Optional base style prior ID', []));
  P.Add('base_style_enrichment', PropInt('Optional drum suggestions 0..100 on uncertain steps only, default 0'));
  P.Add('base_style_weight', PropInt('Base style identity 0..90 (zero retains clip sound)'));
  P.Add('album_id', PropStr('Optional custom album_id to auto-add the completed showcase track', []));
  P.Add('wait', PropBool('Wait for bulk learning completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_learn_bulk_style',
    'Bulk multi-source style learning across N library recordings/clips with per-item influence weights and auto-saved reusable Style. Collab-gated on completion.',
    MakeSchema(P, ['items']), False, False, False);

  { ==== 5. GENERATION, BATCH PRODUCTION, PEDALBOARDS & MULTI-GRAPH (7) ==== }
  P := TJSONObject.Create;
  P.Add('style_id', PropStr('Saved style_id to synthesize from', []));
  P.Add('duration_seconds', PropInt('Track length in seconds (e.g. 60, 180, 600 for 10m; up to 86400)'));
  P.Add('seed', PropInt('Deterministic WFC seed (default random)'));
  P.Add('physical_strings', PropBool('Enable Physical String Engine (default true)'));
  P.Add('physical_drums', PropStr('Physical Percussion Engine override (auto follows physical_strings)', ['auto', 'on', 'off']));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset/knobs ({preset?, kick_tune?, kick_punch?, kick_damp?, snare_tune?, snare_wires?, snare_damp?, snare_bleed?, hat_brightness?, hat_wash?, hat_tightness?, cymbal_size?, overhead_room?, bus_glue?, human_feel?, beater?})'));
  P.Add('physical_quality', PropStr('Physical engine tier', ['draft', 'studio', 'luthiery']));
  P.Add('directions', DirectionSchema);
  P.Add('match_phrase_backing', PropBool('Experimental. Prefer learned lead rhythms that fit ' +
    'the bass and drums across two bars. A focused opening may keep a repeated figure.'));
  P.Add('evolution_steps', PropInt('Multi-scale WFC evolution rounds (0..10)'));
  P.Add('orchestration_mode', PropStr('Orchestration mode', ['auto', 'dynamic', 'lock_trio']));
  P.Add('aux_percussion', PropStr('Auxiliary percussion', ['auto', 'none', 'cowbell', 'clave', 'shaker', 'tambourine', 'hand_bell', 'woodblock']));
  P.Add('adaptive_timbre_pct', PropInt('Adaptive timbre 0..100'));
  P.Add('vocal_mode', PropStr('Optional vocal mode override (include, remove, split)', ['include', 'remove', 'split']));
  P.Add('vocal_guide_instrument', PropStr('Guide voice for split Vocal track', ['auto', 'vocal-guide-ooh', 'vocal-guide-aah', 'electric-piano', 'off']));
  P.Add('vocal_level_pct', PropInt('Split Vocal track mix level 0..150 (default 78)'));
  P.Add('vocal_muted', PropBool('Mute guide vocal in master mix (default false)'));
  P.Add('archetype_index', PropInt('Optional 0-based Layer 0 Song Archetype index to pin (omit to sample deterministically from seed)'));
  P.Add('album_id', PropStr('Optional custom album_id to auto-add the generated track', []));
  P.Add('wait', PropBool('Wait for worker completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_generate_from_style',
    'Synthesize a new track of arbitrary length (up to 24h) from any saved WFC Style. Collab-gated on completion.',
    MakeSchema(P, ['style_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('left_style_id', PropStr('Primary saved style_id (Style A)', []));
  P.Add('right_style_id', PropStr('Secondary saved style_id (Style B)', []));
  P.Add('mix_percent', PropInt('Style B musical share 0..100 (default 50). Used when dimensions is omitted.'));
  P.Add('dimensions', PropObj('Optional per-dimension identity vs enrichment controls keyed by harmony, rhythm, melody, expression, form, sound, instruments: each {identity_percent: 0..100, enrichment_percent: 0..100, lock_mode?: learned_preference|explicit_lock, locked_parent?: -1|0|1}'));
  P.Add('constraints', PropArrAny('Optional relationship preference/lock rules: [{dimension, provider_index?, parent_side?: 0|1, mode: learned_preference|explicit_lock, label?, origin?, allowed_tokens?, min_pitch?, max_pitch?}]'));
  P.Add('tempo_mode', PropStr('Weighted quarter-note duration (default), A, B or the base sound parent',
    ['weighted', 'a', 'b', 'base']));
  P.Add('sound_parent', PropInt('Which style owns instrument/FX sound: 0=Style A, 1=Style B (default 0)'));
  P.Add('duration_seconds', PropInt('Output length in seconds (default 60)'));
  P.Add('seed', PropInt('Deterministic WFC seed'));
  P.Add('physical_strings', PropBool('Enable Physical String Engine (default true)'));
  P.Add('physical_drums', PropStr('Physical Percussion Engine override (auto follows physical_strings)', ['auto', 'on', 'off']));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset/knobs ({preset?, kick_tune?, kick_punch?, kick_damp?, snare_tune?, snare_wires?, snare_damp?, snare_bleed?, hat_brightness?, hat_wash?, hat_tightness?, cymbal_size?, overhead_room?, bus_glue?, human_feel?, beater?})'));
  P.Add('physical_quality', PropStr('Physical engine tier', ['draft', 'studio', 'luthiery']));
  P.Add('directions', DirectionSchema);
  P.Add('match_phrase_backing', PropBool('Experimental. Prefer learned lead rhythms that fit ' +
    'the bass and drums across two bars. A focused opening may keep a repeated figure.'));
  P.Add('album_id', PropStr('Optional custom album_id to auto-add the track', []));
  P.Add('wait', PropBool('Wait for worker completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_blend_styles',
    'Blend two saved WFC Styles with legacy mix ratio OR separate per-dimension identity vs enrichment controls and explicit relationship locks. Collab-gated on completion.',
    MakeSchema(P, ['left_style_id', 'right_style_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('style_id', PropStr('Saved style_id to inspect', []));
  AddTool(Result, 'studio_style_inspect',
    'Inspect a saved WFC Style''s immutable ancestry DAG, unique vs duplicate source evidence count, dimensional provenance, blend plan, and parent references.',
    MakeSchema(P, ['style_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('style_id', PropStr('Saved style_id to batch-generate tracks from', []));
  P.Add('count', PropInt('Number of tracks to generate (1..200)'));
  P.Add('duration_seconds', PropInt('Length per track in seconds (e.g. 60 or 600 for 10 min)'));
  P.Add('seed_start', PropInt('Starting seed (default random)'));
  P.Add('seed_step', PropInt('Seed increment per track (default 17)'));
  P.Add('physical_strings', PropBool('Enable Physical String Engine (default true)'));
  P.Add('physical_quality', PropStr('Physical quality tier', ['draft', 'studio', 'luthiery']));
  P.Add('directions', DirectionSchema);
  P.Add('match_phrase_backing', PropBool('Experimental. Prefer learned lead rhythms that fit ' +
    'the bass and drums across two bars. A focused opening may keep a repeated figure.'));
  P.Add('evolution_steps', PropInt('WFC evolution rounds (0..10)'));
  P.Add('orchestration_mode', PropStr('Orchestration mode', ['auto', 'dynamic', 'lock_trio']));
  P.Add('aux_percussion', PropStr('Auxiliary percussion', ['auto', 'none', 'cowbell', 'clave', 'shaker', 'tambourine', 'hand_bell', 'woodblock']));
  P.Add('adaptive_timbre_pct', PropInt('Adaptive timbre 0..100'));
  P.Add('vocal_mode', PropStr('Optional vocal mode override (include, remove, split)', ['include', 'remove', 'split']));
  P.Add('vocal_guide_instrument', PropStr('Guide voice for split Vocal track', ['auto', 'vocal-guide-ooh', 'vocal-guide-aah', 'electric-piano', 'off']));
  P.Add('vocal_level_pct', PropInt('Split Vocal track mix level 0..150 (default 78)'));
  P.Add('vocal_muted', PropBool('Mute guide vocal in master mix (default false)'));
  P.Add('album_id', PropStr('Optional custom album_id (all tracks added automatically)', []));
  P.Add('wait', PropBool('Wait for all batch jobs to complete before returning (default false for large batches, set true to block)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_batch_generate',
    'Token-saving batch generator: queue 1..200 tracks (any duration) from a saved Style in ONE tool call, optionally auto-assigning them to an album. Collab-gated on completion.',
    MakeSchema(P, ['style_id', 'count']), False, False, False);

  P := TJSONObject.Create;
  P.Add('parent_job_id', PropStr('Completed track job_id whose exact musical score will be re-rendered', []));
  P.Add('variant_label', PropStr('Human-readable label for this child WAV take', []));
  P.Add('note_length_pct', PropArrAny('Limit held note length in the saved performance. Three whole percentages for bass, harmony and lead, 25..100. 100 keeps existing releases. Never lengthens notes. Requires a performed score.'));
  P.Add('physical_strings', PropBool('Enable Physical String Engine'));
  P.Add('physical_drums', PropStr('Physical Percussion Engine override (auto follows physical_strings)', ['auto', 'on', 'off']));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset or custom knobs ({preset?, kick_tune?, kick_punch?, snare_tune?, snare_wires?, muffling?, cymbal_wash?, overhead_room?, human_feel?, snare_bleed?, beater?})'));
  P.Add('physical_quality', PropStr('Physical quality tier', ['draft', 'studio', 'luthiery', 'off']));
  P.Add('harmonic_clash_guard', PropBool('Enable Consonant Harmonic Clash Guard'));
  P.Add('adaptive_timbre_pct', PropInt('Adaptive timbre alignment 0..100'));
  P.Add('instruments', PropArrStr('Optional 3 instrument IDs [bass, harmony, lead]'));
  P.Add('percussion_kit', PropStr('Optional percussion kit key', []));
  P.Add('enabled_parts', PropArrAny('Optional 6 booleans [bass, harmony, lead, kick, snare, hat] for part isolation'));
  P.Add('levels', PropArrAny('Optional 6 stem mix percentage multipliers 0..150 [bass, chords, lead, kick, snare, hat] applied to parent stem gains (100=unchanged, 120=+20% boost, 80=-20% trim)'));
  P.Add('tone_rigs', PropArrAny('Optional array of 3 role pedalboard specs [bass, harmony, lead]: each can be null, a preset_id string, or {preset?, enabled?, drive_amount?, fuzz_amount?, drive_tone?, bass?, mid?, treble?, presence?, tone_motion? (0..1, amplified guitar or synth low-pass lead), pitch_motion? (0..1, fretted or synth lead), attack_dynamics? (0..1, lead only: 1 keeps performed velocities, 0 gives every attack MIDI 80), pick_dynamics? (0..1, physical fuzz guitar), pick_separation? (0..1, repeated picks on solid electric guitar or picked bass), double_track? (0..1, second physical electric guitar), cabinet_index?, pickup_index?, mod_kind?, mod_rate?, mod_depth?, mod_mix?, delay_time?, delay_feedback?, delay_mix?, reverb_decay?, reverb_shimmer?, reverb_mix?, comp_punch?, tape_warmth?, stereo_width?}'));
  P.Add('album_id', PropStr('Optional custom album_id to auto-add the child WAV take', []));
  P.Add('wait', PropBool('Wait for worker completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_reperform',
    'Non-destructively re-render a child WAV keeping exact notes while applying custom hardware Pedalboards/Amp rigs, 6-part mix levels, instruments, engine tier, harmonic guard, or part isolation. Collab-gated on completion.',
    MakeSchema(P, ['parent_job_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('parent_job_ids', PropArrStr('One or more completed parent track job_ids'));
  P.Add('variants', PropArrAny('Array of 1..32 variant specs: each {variant_label?, note_length_pct? (bass, harmony, lead 25..100), physical_strings?, physical_drums?, drum_rig?, physical_quality?, harmonic_clash_guard?, adaptive_timbre_pct?, instruments?, percussion_kit?, enabled_parts?, levels?(6 percentage multipliers 0..150 where 100=unchanged), tone_rigs?}'));
  P.Add('album_id', PropStr('Optional custom album_id to auto-add all rendered takes', []));
  P.Add('review_title', PropStr('Optional custom title for the Collaborator Review Center card (default: Batch pedalboard sweep)', []));
  P.Add('notes', PropStr('Optional producer notes attached to the batch review summary', []));
  P.Add('wait', PropBool('Wait for all variant jobs to finish (default false)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_batch_reperform',
    'Token-saving pedalboard/rig sweep: render N (e.g. 19) pedalboard, custom rig, 6-part mix levels, instrument, or isolation child WAV variations across 1..M parent tracks in ONE tool call. Collab-gated on completion.',
    MakeSchema(P, ['parent_job_ids', 'variants']), False, False, False);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Optional track job_id for Song Excerpt audition (omit for Test Riff)', []));
  P.Add('role', PropInt('Role index: 0=Bass, 1=Chords, 2=Lead'));
  P.Add('instrument_id', PropStr('Instrument recipe ID (e.g. fuzz-guitar, picked-rock-bass)', []));
  P.Add('source_mode', PropStr('Excerpt source', ['song', 'riff']));
  P.Add('start_frame', PropInt('Optional exact attack frame from the saved song for this role. Fails if missing.'));
  P.Add('physical_strings', PropBool('Use Physical String Engine (default true)'));
  P.Add('dry_bypass', PropBool('Bypass pedalboard for dry comparison (default false)'));
  P.Add('tone_rig', PropObj('Pedalboard rig object with optional preset. For role=2 lead, attack_dynamics 1 keeps performed velocities and 0 gives every attack MIDI 80. It has no effect on timing or direct sample level. Set pick_separation from 0 (off) to 1 for a brief touch before contiguous repeated picks on physical clean, crunch or fuzz guitar or picked bass. Set pick_dynamics from 0 (amp alone) to 1 (stock pick response) on physical fuzz guitar. Set double_track from 0 (solo) to 1 (equal levels) for physical electric guitar.'));
  AddTool(Result, 'studio_tone_preview',
    'Synthesize a fast pedalboard/amp preview excerpt and return compact peak/RMS/SHA256, spectral centroid, 5-band FFT energy, stereo correlation, and diagnostic flags (zero raw PCM bytes).',
    MakeSchema(P, ['role', 'instrument_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Optional track job_id for Song Groove audition (omit for built-in dynamic accent+fill+choke groove)', []));
  P.Add('percussion_kit', PropStr('Percussion kit character (rich_studio, live_rock, brushed_jazz, world_hand, orchestral, analog_808, standard)', []));
  P.Add('source_mode', PropStr('Excerpt source', ['song', 'groove']));
  P.Add('physical_quality', PropStr('Physical simulation tier', ['draft', 'studio', 'luthiery']));
  P.Add('dry_bypass', PropBool('Bypass Physical Percussion Engine for legacy one-shot synth comparison (default false)'));
  P.Add('drum_rig', PropObj('Physical Drum Rig preset or custom knobs ({preset?, kick_tune?, kick_punch?, snare_tune?, snare_wires?, muffling?, cymbal_wash?, overhead_room?, human_feel?, snare_bleed?, beater?})'));
  AddTool(Result, 'studio_drum_preview',
    'Synthesize a fast 3.5s Physical Percussion preview (coupled 2-head membranes, bronze cymbal/hi-hat choke, WDF analog 808 circuits, biomechanical drummer kinematics, 3D stereo overheads) and return compact DSP metrics & SHA256.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('parent_job_id', PropStr('Completed track job_id whose Multi-Graph WFC will be re-solved', []));
  P.Add('seed', PropInt('New Multi-Graph WFC seed'));
  P.Add('bar_pins', PinRows(False));
  P.Add('phrase_pins', PinRows(True));
  P.Add('keep_player_settings', PropBool('Reuse saved synthesis settings when available. Default true.'));
  P.Add('acoustic_overrides', PropObj('Optional DSP overrides {timbre_family?, brightness?, space_tail?, grit?, sub_beat_drive?, bass_pulse?, pluckiness?, guitar_fuzz?, cymbal_wash?, harmonic_purity?, attack_softness?, drum_presence?, dynamic_range?}'));
  P.Add('style_blend', PropObj('Optional Cross-Song Style Graph Blender {apply_timbre?: bool, donors: [{job_id, weight(1..100)}]}'));
  P.Add('evolution_steps', PropInt('WFC evolution rounds (0..10)'));
  P.Add('orchestration_mode', PropStr('Orchestration mode', ['auto', 'dynamic', 'lock_trio']));
  P.Add('aux_percussion', PropStr('Auxiliary percussion', ['auto', 'none', 'cowbell', 'clave', 'shaker', 'tambourine', 'hand_bell', 'woodblock']));
  P.Add('wait', PropBool('Wait for completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_resolve_multigraph',
    'Re-solve a track''s linked Multi-Graph WFC (Graph 2 bar pins, Graph 3 phrase pins, acoustic DSP overrides, Cross-Song Style Graph Blender). Collab-gated on completion.',
    MakeSchema(P, ['parent_job_id']), False, False, False);

  { ==== 6. MULTI-TRACK GUIDED INPAINT, GIT-BLAME & SURGICAL REVERT (4) ==== }
  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Track or revision job_id to inspect', []));
  P.Add('detail', PropStr('compact omits raw cell & per-bar arrays (~2 KB); full includes bars & score cells', ['compact', 'full']));
  P.Add('include_bars', PropBool('Include per-bar chord/BPM/arc array in detail="compact" (default false to save tokens on long-form tracks)'));
  P.Add('start_bar', PropInt('Optional 0-based inclusive start bar filter to slice bars[] and score.cells[] cleanly for surgical inspection'));
  P.Add('end_bar', PropInt('Optional 0-based inclusive end bar filter to slice bars[] and score.cells[] cleanly for surgical inspection'));
  AddTool(Result, 'studio_inpaint_history',
    'Inspect a track''s non-destructive revision tree (v0..vK), per-track Git-Blame spans, sibling branches, and current depth (out of 24).',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('parent_job_id', PropStr('Current HEAD (or branch point) job_id to inpaint from', []));
  P.Add('section_id', PropStr('Optional solved section_id from composition_sections (e.g. "sec-2-contrast_b"); auto-fills bar/frame bounds when set', []));
  P.Add('section_index', PropInt('Optional 0-based section index into composition_sections; auto-fills bar/frame bounds when set'));
  P.Add('start_bar', PropInt('0-based start bar index (inclusive; required unless section_id or section_index is provided)'));
  P.Add('end_bar', PropInt('0-based end bar index (inclusive; required unless section_id or section_index is provided)'));
  P.Add('parts', PropArrAny('Parts to inpaint: either named array e.g. ["lead","snare"] or 6 booleans [bass,chords,lead,kick,snare,hat]'));
  P.Add('commit_label', PropStr('Descriptive git-style revision label (up to 160 chars)', []));
  P.Add('seed', PropInt('Deterministic WFC seed'));
  P.Add('activity_bias', PropInt('Rhythm density bias -100..100 (requires rhythm=true)'));
  P.Add('lead_density_bias', PropInt('Independent melodic lead note/sustain density bias -100..100 (works even when rhythm=false!)'));
  P.Add('tonic_bias', PropInt('Tonic gravity bias -100..100 (requires harmony=true)'));
  P.Add('min_pitch', PropInt('Optional global min MIDI pitch 0..127 (prefer part_pitch_ranges when arming multiple melodic parts!)'));
  P.Add('max_pitch', PropInt('Optional global max MIDI pitch 0..127 (prefer part_pitch_ranges when arming multiple melodic parts!)'));
  P.Add('part_pitch_ranges', PropObj('Optional per-part pitch bounds {bass?: {min_pitch, max_pitch}, chords?: {min_pitch, max_pitch}, lead?: {min_pitch, max_pitch}}'));
  P.Add('harmony', PropBool('Also re-solve harmony graph in selection (default false)'));
  P.Add('rhythm', PropBool('Also re-solve shared rhythm graph in selection (default false; requires arming bass and/or kick in parts)'));
  P.Add('engine', PropStr('Render engine override (inherit preserves parent physical tier verbatim)', ['inherit', 'studio', 'draft', 'off']));
  P.Add('harmonic_clash_guard', PropBool('Enable harmonic clash guard'));
  P.Add('wait', PropBool('Wait for completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_inpaint',
    'Run non-destructive Guided WFC Inpaint on a solved section (section_id/section_index) or exact bar range (start_bar/end_bar) & armed tracks while all untouched parts/bars remain bit-exact. Collab-gated on completion.',
    MakeSchema(P, ['parent_job_id', 'parts']), False, False, False);

  P := TJSONObject.Create;
  P.Add('parent_job_id', PropStr('Current HEAD job_id onto which the revert commit will be created', []));
  P.Add('source_job_id', PropStr('Historical revision job_id to copy untouched notes back from (e.g. v0 or commit parent)', []));
  P.Add('reverted_job_id', PropStr('Optional revision job_id being reverted (for Git-Blame provenance)', []));
  P.Add('mode', PropStr('Surgical revert scope', ['edit_part', 'edit_all', 'full_snapshot']));
  P.Add('parts', PropArrAny('Parts to revert: named array e.g. ["lead"] or 6 booleans (defaults to all 6 for full_snapshot)'));
  P.Add('start_bar', PropInt('0-based start bar index (optional; defaults to full track for full_snapshot)'));
  P.Add('end_bar', PropInt('0-based end bar index'));
  P.Add('commit_label', PropStr('Optional revert commit label', []));
  P.Add('wait', PropBool('Wait for completion (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_revert',
    'Non-destructive Git-style surgical revert: restore exact (parts, bar range) from any prior revision onto HEAD while keeping all other tracks/edits intact. Collab-gated on completion.',
    MakeSchema(P, ['parent_job_id', 'source_job_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('job_a', PropStr('First revision job_id', []));
  P.Add('job_b', PropStr('Second revision job_id', []));
  AddTool(Result, 'studio_inpaint_compare',
    'Compare two track revisions returning exact changed cells per track plus RMS/peak/spectral audio deltas.',
    MakeSchema(P, ['job_a', 'job_b']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed instrumental job_id to inspect', []));
  P.Add('bar', PropInt('Optional 0-based bar index to focus (default 0)'));
  P.Add('cell', PropInt('Optional 0-based cell index (overrides bar when >= 0)'));
  P.Add('role', PropStr('Role or provider key to inspect (default lead)',
    ['bass', 'harmony', 'lead', 'kick', 'snare', 'hat', 'chords', 'rhythm', 'musical-context',
     'voice:bass', 'voice:harmony', 'voice:lead', 'percussion:kick', 'percussion:snare', 'percussion:hat']));
  P.Add('pass_id', PropStr('Optional unique pass_id from passes[] (e.g. layer2.production_graph, layer3.phrase_graph, graph1.voice.lead)', []));
  AddTool(Result, 'studio_wfc_graph_inspect',
    'Inspect the actual musical WFC graph of a completed track: layers/passes, dependencies, composition sections, synchronized role lanes, seam-compatible domain_before/domain_after, valid_alternatives, origins, performed notes, traced musical relationships, and visible Graph-Bridges (Phrase<->Arrangement & Bass<->Kit with milli-unit contributions).',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('parent_job_id', PropStr('Completed instrumental track job_id to edit or dry-run evaluate', []));
  P.Add('wfc_script', PropStr('Declarative WFC direction script, e.g. "prefer lead phrase 3 answer weight 6; require harmony phrase 3 rest_before_answer steps 1; prefer lead bars 4..7 pitch 60..76 weight 6;"', []));
  P.Add('wfc_directives', PropArrAny('Structured WFC edit directives [{strength: prefer|require|lock|forbid, kind: tokens|pitch_range|density|arc_pin|cadence_pin|answer|rest_before_answer, role, start_bar?, end_bar?, start_cell?, end_cell?, phrase_index?, relation_id?, pre_answer_rest_steps?, section_id?, tokens?, min_pitch?, max_pitch?, density?, weight?, label?, origin?}]'));
  P.Add('seed', PropInt('Deterministic WFC seed (0 inherits parent seed)'));
  P.Add('label', PropStr('Optional revision label (up to 160 chars)', []));
  P.Add('evaluate_only', PropBool('When true, run read-only constraint/contradiction analysis without creating a new job (default false)'));
  P.Add('wait', PropBool('Wait for worker completion when evaluate_only=false (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_wfc_edit',
    'Evaluate or apply surgical WFC graph directives (prefer/require/lock/forbid) over bars, cells, or composition sections. Explicitly surfaces soft_exceptions vs hard_contradictions with suggested_relaxation, preserves unrelated parts, and records a full wfc_edit_trail.',
    MakeSchema(P, ['parent_job_id']), False, False, False);

  { ==== 7. MASTERING & OBJECTIVE DSP AUDIO CRITIQUE (5) ==== }
  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Track job_id', []));
  AddTool(Result, 'studio_masters_list',
    'List non-destructive mastered WAV takes and before/after LUFS & true-peak meters for a track.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Track job_id to master', []));
  P.Add('preset', PropStr('Mastering preset', ['auto', 'streaming_balanced', 'punchy_loud', 'warm_analog', 'open_dynamic', 'bass_club', 'custom']));
  P.Add('label', PropStr('Optional mastered take label (up to 160 chars)', []));
  P.Add('target_lufs', PropNum('Custom target LUFS (-20..-7)'));
  P.Add('ceiling_dbtp', PropNum('Custom true-peak ceiling (-2.0..-0.1)'));
  P.Add('low_db', PropNum('80 Hz shelf (-4..+4 dB)'));
  P.Add('lowmid_db', PropNum('260 Hz bell (-3..+3 dB)'));
  P.Add('presence_db', PropNum('2.5 kHz bell (-3..+3 dB)'));
  P.Add('air_db', PropNum('9.5 kHz shelf (-4..+4 dB)'));
  P.Add('glue_pct', PropInt('Bus glue compression 0..100'));
  P.Add('warmth_pct', PropInt('Analog warmth 0..100'));
  P.Add('width_pct', PropInt('Stereo width 80..135'));
  P.Add('mono_below_hz', PropInt('Mono sub crossover 0..200 Hz'));
  P.Add('hpf_hz', PropInt('Subsonic HPF 0..45 Hz'));
  P.Add('dither', PropBool('Deterministic TPDF 16-bit dither (default true)'));
  P.Add('set_default', PropBool('Set new master as default playback version (default false)'));
  P.Add('wait', PropBool('Wait for 2-pass mastering to complete (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds when wait=true (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  P.Add('review_title', PropStr('Optional custom title for the auto-created Collaborator Review', []));
  P.Add('review_summary', PropStr('Optional producer notes attached to the Collaborator Review artifact_summary', []));
  P.Add('related_job_ids', PropArrStr('Optional related comparison/control job_ids attached to the Collaborator Review'));
  AddTool(Result, 'studio_master_create',
    'Run 2-pass non-destructive WAV mastering preserving original unmastered mix. Collab-gated on completion.',
    MakeSchema(P, ['job_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('job_ids', PropArrStr('Explicit list of track job_ids to master (optional if album_id given)'));
  P.Add('album_id', PropStr('Master all tracks in this custom album_id', []));
  P.Add('preset', PropStr('Mastering preset', ['auto', 'streaming_balanced', 'punchy_loud', 'warm_analog', 'open_dynamic', 'bass_club']));
  P.Add('label', PropStr('Take label applied to mastered tracks', []));
  P.Add('set_default', PropBool('Set each new master as default (default true)'));
  P.Add('wait_timeout_sec', PropInt('Max wait seconds per mastering task (default 1800, max 7200)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_batch_master',
    'Token-saving batch mastering: master a list of tracks or an entire Stage album in ONE tool call. Collab-gated on completion.',
    MakeSchema(P, []), False, False, False);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Track job_id', []));
  P.Add('master_id', PropStr('Master take ID (empty string clears default back to original mix)', []));
  P.Add('action', PropStr('Action to perform', ['set_default', 'delete', 'rename']));
  P.Add('label', PropStr('New master take label up to 160 chars (required when action="rename")', []));
  AddTool(Result, 'studio_master_manage',
    'Set a mastered take as default playback version, rename its label, or delete a mastered take.',
    MakeSchema(P, ['job_id', 'action']), False, True, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id to analyze', []));
  P.Add('part', PropInt('Stem index: 6=Full Mix (default), 0=Bass, 1=Chords, 2=Lead, 3=Kick, 4=Snare, 5=Hat, 7=Source Ref'));
  P.Add('master_id', PropStr('Optional master_id to analyze a mastered WAV instead of raw mix', []));
  P.Add('start_sec', PropNum('Optional analysis window start in seconds (default 0)'));
  P.Add('end_sec', PropNum('Optional analysis window end in seconds (default full track)'));
  AddTool(Result, 'studio_audio_metrics',
    'Pure-Pascal DSP ear for agents & collaborators: computes peak/RMS dBFS, crest factor, dynamic range, clipping, silence %, stereo correlation/width, 5-band FFT balance, centroid, flatness, and diagnostic flags in ~150 tokens.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id whose rendered WAV will be audited across time', []));
  P.Add('part', PropInt('Stem index: 6=Full Mix (default), 0=Bass, 1=Chords, 2=Lead, 3=Kick, 4=Snare, 5=Hat, 7=Source Ref'));
  P.Add('master_id', PropStr('Optional master_id to audit a mastered WAV instead of raw mix', []));
  P.Add('window_sec', PropNum('Timeline bin width in seconds (4..60, default 16; auto-widened so bins <= 48)'));
  P.Add('include_timeline', PropBool('Include compact per-window timeline array [t,rms,cent,bass,mid,hi,air,corr,onset,dom] (default true)'));
  AddTool(Result, 'studio_wav_pattern_audit',
    'Single-pass pure-Pascal full-WAV pattern analyzer: returns compact timeline curves, crest_db & 5-band spectral_tilt_db, WAV-level chroma+spectral self-similarity & repetition score, longest static run, detected acoustic section boundaries, transient-aware seam-click & level-normalized 8192-pt narrow-band beating scans, and a 12s ending decay audit in ~2-4 KB.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_a', PropStr('Baseline track job_id (A)', []));
  P.Add('job_b', PropStr('Comparison track job_id (B, may equal job_a when comparing raw vs master_b)', []));
  P.Add('part', PropInt('Stem index: 6=Full Mix (default), 0=Bass, 1=Chords, 2=Lead, 3=Kick, 4=Snare, 5=Hat'));
  P.Add('master_a', PropStr('Optional master_id for A (omit for raw mix)', []));
  P.Add('master_b', PropStr('Optional master_id for B (omit for raw mix)', []));
  P.Add('window_sec', PropNum('Window bin width in seconds for window_deltas (4..60, default 30)'));
  AddTool(Result, 'studio_wav_compare',
    'Token-efficient side-by-side WAV pattern A/B diff between two renders (raw, stem, reperform, inpaint, or mastered): global deltas, repetition & ending comparisons, flags, and compact per-window deltas.',
    MakeSchema(P, ['job_a', 'job_b']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id whose full score will be audited', []));
  AddTool(Result, 'studio_score_audit',
    'Pure-Pascal score & melodic phrasing critic (100% of cells, ~2.5 KB): measures per-part beat-anchor entropy (start_cell mod 8), 1-cell blip %, orphan 1-2 note phrase %, stepwise vs leap ratios, Lead-vs-Harmony chord-tone & cadence resolution %, extended chord color %, top worst_bars hotspots, and automated musical flags.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id to audit against its collapsed Layer 0 Song Archetype', []));
  AddTool(Result, 'studio_style_fidelity_audit',
    'Universal perceptual style-fidelity critic (~1.5 KB): compares a rendered track against its collapsed Layer 0 Song Archetype across tempo stability, feel consistency, extended chord richness, spectral/stereo balance, and percussion kit alignment to catch style drift early.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id to export Vocal blueprint/MIDI from', []));
  P.Add('format', PropStr('Output format: both (default, returns compact LLM syllable-slot JSON + writes .json & .mid), json, or midi', ['both', 'json', 'midi']));
  P.Add('output_dir', PropStr('Optional filesystem directory to write <job_id>-vocal-blueprint.json and <job_id>-vocal.mid', []));
  P.Add('include_chords', PropBool('Include active chord_context per phrase for lyric writing (default true)'));
  AddTool(Result, 'studio_vocal_score_export',
    'Export a completed track''s solved Vocal track (or Lead fallback) as a token-efficient LLM Syllable-Slot Blueprint JSON (phrase bars, syllable counts, stress patterns S/s/w, MIDI pitches, durations, chord context & breath gaps) and/or Standard MIDI (.mid) file for singing/speech synthesis.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed parent track job_id whose instrumental backing stems will be ducked and mastered under the imported vocal', []));
  P.Add('vocal_wav_path', PropStr('Absolute path to external synthesized speech or singing vocal WAV file (mono or stereo, auto-resampled to 48 kHz)', []));
  P.Add('offset_ms', PropNum('Optional timing alignment shift in milliseconds (-60000..+60000, default 0)'));
  P.Add('vocal_gain_db', PropNum('Vocal gain trim in dB (-24..+18, default 0)'));
  P.Add('duck_backing_db', PropNum('Smooth sidechain presence-pocket ducking applied to Harmony & Lead stems when vocal is active (0..8 dB, default 2.5)'));
  P.Add('vocal_reverb_pct', PropNum('Subtle stereo vocal air/space percentage (0..100, default 18)'));
  P.Add('master_preset', PropStr('2-pass mastering preset', ['transparent_glue', 'streaming_balanced', 'warm_analog', 'punchy_modern', 'wide_cinematic', 'auto']));
  P.Add('variant_label', PropStr('Optional label for the non-destructive mastered take on Stage', []));
  P.Add('set_default', PropBool('Promote the vocal-mastered take as the track''s default playback master (default true)'));
  P.Add('wait_for_review', PropBool('When Collaborator Mode is active, wait for review closure or timeout'));
  AddTool(Result, 'studio_import_vocal_stem',
    'Import an external synthesized speech or singing vocal WAV onto a completed track, carve a smooth presence pocket in Harmony & Lead stems, run Pythian''s 2-pass master, and publish non-destructively to Stage.',
    MakeSchema(P, ['job_id', 'vocal_wav_path']), False, False, False);

  { ==== 8. JOBS, BLOCKING WAITER, X-RAY, FIT RATINGS & STAGE ALBUMS (9) ==== }
  P := TJSONObject.Create;
  P.Add('status', PropStr('Filter by job status', ['all', 'completed', 'running', 'queued', 'active', 'failed', 'cancelled']));
  P.Add('kind', PropStr('Filter by job kind (e.g. instrumental_generate, instrumental_style, instrumental_reperform, instrumental_regenerate)', []));
  P.Add('style', PropStr('Filter by style name substring', []));
  P.Add('fit', PropStr('Filter by fit rating', ['all', 'fits', 'close', 'miss', 'unreviewed']));
  P.Add('parent_job_id', PropStr('Filter child takes derived from a specific parent/root job_id', []));
  P.Add('search', PropStr('Search title, job_id, variant summary, or notes', []));
  P.Add('limit', PropInt('Maximum jobs returned (default 25, max 200)'));
  P.Add('offset', PropInt('Pagination offset (default 0)'));
  P.Add('detail', PropStr('compact returns minimal table rows with live progress (stage, done, total, workflow, error_message); full includes complete provenance', ['compact', 'full']));
  AddTool(Result, 'studio_jobs_list',
    'List and filter Stage tracks and worker jobs (newest-first) with compact token-saving projection and pagination.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Job ID to inspect', []));
  P.Add('detail', PropStr('compact returns status + live progress; summary returns full job omitting large request.style_source; full returns full job (still omits request.style_source unless include_style_source=true)', ['compact', 'summary', 'full']));
  P.Add('include_style_source', PropBool('Include large embedded request.style_source matrices in summary/full output (default false)'));
  AddTool(Result, 'studio_job_get',
    'Inspect status, live progress (stage, done, total, workflow), error message, and results of a single Studio job.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_ids', PropArrStr('Array of 1..200 job_ids to wait on'));
  P.Add('mode', PropStr('Wait until all jobs or any one job finishes', ['all', 'any']));
  P.Add('timeout_sec', PropInt('Maximum seconds to wait (default 1800, max 7200)'));
  P.Add('poll_interval_ms', PropInt('Internal poll interval ms (500..10000, default 1200)'));
  P.Add('auto_album_id', PropStr('Optional custom album_id to append every newly completed job to automatically', []));
  P.Add('gate_on_complete', PropBool('When true and Collaborator Mode is active, submit completed jobs into a Collaborator Review Gate on completion (never locks failed/cancelled/timed-out jobs; default false)'));
  P.Add('review_operation', PropStr('Optional operation label when gate_on_complete=true (default inferred from job kind, e.g. generate, reperform, batch)', []));
  P.Add('review_title', PropStr('Optional title for the Collaborator Review card when gate_on_complete=true', []));
  P.Add('wait_for_review', PropBool('When gate_on_complete=true creates a review lock, block until review closes or times out (default false)'));
  AddTool(Result, 'studio_wait_jobs',
    'Token-saving blocker: waits natively inside the MCP process until all/any jobs finish instead of burning LLM turns polling, optionally submitting completed outputs into Collaborator Review.',
    MakeSchema(P, ['job_ids']), False, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Queued or running job_id to cancel', []));
  AddTool(Result, 'studio_job_cancel',
    'Request cancellation of a queued or running Studio worker job and return a compact acknowledgement.',
    MakeSchema(P, ['job_id']), False, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Completed track job_id', []));
  P.Add('detail', PropStr('compact returns a crisp <3 KB summary of WFC graph, extraction, aux_percussion, real part levels, acoustic/timbre summary, and active rigs; full returns entire X-Ray JSON', ['compact', 'full']));
  P.Add('phrase', PropInt('Optional zero-based phrase index for compact detail. Returns the lead plan, reference and performed theme pitches, bars, lead attack and join request counts, drum masks, proposed chord steps, performed chord masks and release timing when available.'));
  AddTool(Result, 'studio_job_xray',
    'Inspect a generated track''s WFC Graph X-Ray: 9 providers, acoustic fingerprint, aux_percussion, real stem levels, Graph 2/3 summaries, physical string telemetry, adaptive timbre receipt.',
    MakeSchema(P, ['job_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Track job_id to annotate', []));
  P.Add('fit_rating', PropStr('Style fit verdict', ['fits', 'close', 'miss', 'unreviewed']));
  P.Add('style_label', PropStr('Optional style/genre tag', []));
  P.Add('fit_note', PropStr('Optional operator or critic listening note', []));
  AddTool(Result, 'studio_job_rate',
    'Save style fit verdict, tag, and listening review notes on a Stage track.',
    MakeSchema(P, ['job_id', 'fit_rating']), False, False, True);

  P := TJSONObject.Create;
  P.Add('job_ids', PropArrStr('One or more job_ids to remove from Stage'));
  P.Add('confirm', PropBool('Must be true to confirm deletion'));
  AddTool(Result, 'studio_job_delete',
    'Remove one or more generated tracks from Stage (requires confirm=true).',
    MakeSchema(P, ['job_ids', 'confirm']), False, True, False);

  P := TJSONObject.Create;
  P.Add('include_track_ids', PropBool('Include full job_id arrays per album (default true)'));
  AddTool(Result, 'studio_albums_list',
    'List all custom Stage albums (and track counts).',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('action', PropStr('Album operation', ['create', 'rename', 'delete', 'add_tracks', 'remove_tracks', 'set_tracks']));
  P.Add('album_id', PropStr('Target album_id (required for all actions except create)', []));
  P.Add('name', PropStr('Album title (required for create/rename)', []));
  P.Add('description', PropStr('Optional album description', []));
  P.Add('job_ids', PropArrStr('Track job_ids (for create, add_tracks, remove_tracks, set_tracks)'));
  AddTool(Result, 'studio_album_manage',
    'Create, rename, delete, or bulk-update tracks in custom Stage albums in ONE call (supports up to 4096 tracks per album).',
    MakeSchema(P, ['action']), False, False, False);

  { ==== 9. PROJECTS & OPERATOR LISTENING QUEUE (3) ==== }
  P := TJSONObject.Create;
  P.Add('project_id', PropStr('Project ID to read', []));
  AddTool(Result, 'studio_project_get',
    'Read a durable Studio project record.',
    MakeSchema(P, ['project_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('project', PropObj('Complete pythian.studio.project.write.v1 JSON object'));
  AddTool(Result, 'studio_project_save',
    'Save or update a durable Studio project record.',
    MakeSchema(P, ['project']), False, False, False);

  P := TJSONObject.Create;
  P.Add('action', PropStr('Queue action', ['list', 'submit']));
  P.Add('review_id', PropStr('Listening review request id (for submit)', []));
  P.Add('choice', PropStr('Selected review answer choice (for submit)', []));
  P.Add('note', PropStr('Optional review note (for submit)', []));
  AddTool(Result, 'studio_listen_queue',
    'List pending operator listening review requests or submit a structured listening response.',
    MakeSchema(P, ['action']), False, False, False);

  { ==== 10. MULTI-COLLABORATOR MODE & REVIEW GATE PROTOCOL (10) ==== }
  P := TJSONObject.Create;
  AddTool(Result, 'collab_status',
    'Inspect Multi-Collaborator Mode state: enabled flag, arbitrary timeout_minutes, gated operations, active lock counts, and next timeout expiry.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('enabled', PropBool('Turn Multi-Collaborator Mode ON (true) or OFF (false)'));
  P.Add('operator_confirmed', PropBool('REQUIRED true when enabling: confirms the human operator explicitly instructed to work in collaborator mode'));
  P.Add('timeout_minutes', PropNum('Arbitrary timeout in minutes (0.01..10080): if no collaborator responds before this elapses, the lock auto-releases'));
  P.Add('gated_operations', PropArrStr('Optional operation filter subset: learn_clip, bulk_style, generate, reperform, inpaint, revert, master, multigraph, batch (or ["*"])'));
  P.Add('allow_self_review', PropBool('Allow same agent_id to pull/close its own output (default false)'));
  AddTool(Result, 'collab_configure',
    'Configure Multi-Collaborator Mode & arbitrary lock-release timeout in minutes. Only enable when operator explicitly says to work in collaborator mode.',
    MakeSchema(P, ['enabled']), False, False, True);

  P := TJSONObject.Create;
  P.Add('state', PropStr('Filter by review state', ['all', 'active', 'pending_review', 'in_review', 'closed', 'timed_out', 'force_released', 'withdrawn']));
  P.Add('producer_agent_id', PropStr('Filter by producer agent ID', []));
  P.Add('reviewer_agent_id', PropStr('Filter by collaborator/reviewer agent ID', []));
  P.Add('operation', PropStr('Filter by gated operation kind', []));
  P.Add('limit', PropInt('Max reviews to return (default 30)'));
  P.Add('offset', PropInt('Pagination offset (default 0)'));
  AddTool(Result, 'collab_list_reviews',
    'List collaboration review gates across Producer and Collaborator agents (automatically sweeps expired timeouts first).',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('agent_id', PropStr('Collaborator agent ID pulling the review (defaults to this MCP server''s agent_id)', []));
  P.Add('claim', PropBool('Atomically claim lock into in_review state (default true)'));
  P.Add('operation', PropStr('Optional operation filter', []));
  P.Add('review_id', PropStr('Optional specific review_id to pull', []));
  P.Add('wait_sec', PropInt('Optional long-poll wait seconds (0..120, default 0) so Collaborator does not waste tokens spinning'));
  AddTool(Result, 'collab_pull_pending',
    'Collaborator Pull: atomically pulls & claims the oldest pending Producer output for inspection, DSP critique, commenting, and review closure.',
    MakeSchema(P, []), False, False, False);

  P := TJSONObject.Create;
  P.Add('review_id', PropStr('Collaboration review_id to comment on', []));
  P.Add('body', PropStr('Constructive review comment text', []));
  P.Add('agent_id', PropStr('Author agent ID (defaults to this MCP server''s agent_id)', []));
  P.Add('role', PropStr('Author role', ['collaborator', 'producer', 'operator']));
  P.Add('severity', PropStr('Comment severity', ['info', 'suggestion', 'issue', 'blocker']));
  P.Add('part', PropStr('Optional anchored stem/part (bass, chords, lead, kick, snare, hat, mix)', []));
  P.Add('bar_start', PropInt('Optional 0-based bar start anchor'));
  P.Add('bar_end', PropInt('Optional 0-based bar end anchor'));
  P.Add('suggested_changes', PropObj('Optional structured parameter/inpaint/rig suggestions for the Producer'));
  AddTool(Result, 'collab_comment',
    'Post a structured, optionally part/bar-anchored review comment onto a Collaboration Review.',
    MakeSchema(P, ['review_id', 'body']), False, False, False);

  P := TJSONObject.Create;
  P.Add('review_id', PropStr('Collaboration review_id to close and unlock', []));
  P.Add('verdict', PropStr('Final review verdict', ['approved', 'changes_requested', 'rejected']));
  P.Add('summary', PropStr('Concise closing review summary for the Producer Agent', []));
  P.Add('agent_id', PropStr('Closing collaborator agent ID (defaults to this MCP server''s agent_id)', []));
  P.Add('role', PropStr('Closer role', ['collaborator', 'operator']));
  P.Add('suggested_actions', PropArrStr('Optional prioritized action items for Producer Agent'));
  AddTool(Result, 'collab_close_review',
    'Collaborator Close: finalize review with verdict & summary, immediately releasing the lock so Producer Agent receives both its output and the complete review.',
    MakeSchema(P, ['review_id', 'verdict', 'summary']), False, False, False);

  P := TJSONObject.Create;
  P.Add('review_id', PropStr('Locked collaboration review_id returned by a gated Producer operation', []));
  P.Add('max_wait_sec', PropInt('Max seconds to block waiting for closure or timeout (0 = instant check, default 300, max 3600)'));
  P.Add('poll_interval_ms', PropInt('Internal poll cadence ms (250..5000, default 750)'));
  AddTool(Result, 'collab_await_release',
    'Producer Collect: waits token-free until Collaborator closes the review OR timeout_minutes expires & auto-releases lock, then returns both {output, review} without duplicated fields.',
    MakeSchema(P, ['review_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('review_id', PropStr('Target collaboration review_id', []));
  P.Add('action', PropStr('Lock release action', ['unclaim', 'force_release', 'withdraw']));
  P.Add('reason', PropStr('Reason for unclaiming, withdrawing, or force-releasing lock', []));
  P.Add('agent_id', PropStr('Acting agent or operator ID', []));
  AddTool(Result, 'collab_release_lock',
    'Unclaim an in_review item back to pending_review, withdraw an obsolete lock, or force-release a locked review immediately.',
    MakeSchema(P, ['review_id', 'action']), False, False, True);

  P := TJSONObject.Create;
  P.Add('review_id', PropStr('Active pending_review or in_review collaboration review_id to withdraw', []));
  P.Add('reason', PropStr('Reason why the review is obsolete (e.g. cancelled job, superseded take)', []));
  P.Add('agent_id', PropStr('Submitting Producer or operator agent ID (defaults to this MCP server''s agent_id)', []));
  AddTool(Result, 'collab_withdraw_review',
    'Producer Withdraw: cleanly cancel/withdraw an obsolete pending_review or in_review lock without wasting a Collaborator turn (only callable by the submitting Producer or operator).',
    MakeSchema(P, ['review_id']), False, False, True);

  P := TJSONObject.Create;
  P.Add('job_id', PropStr('Single completed Studio job_id to submit for review (provide job_id or job_ids)', []));
  P.Add('job_ids', PropArrStr('One or more completed Studio job_ids to submit together for review'));
  P.Add('operation', PropStr('Operation label for the review card', ['generate', 'reperform', 'inpaint', 'revert', 'master', 'learn_clip', 'bulk_style', 'multigraph', 'batch']));
  P.Add('title', PropStr('Optional human-readable title for the Review Center card', []));
  P.Add('notes', PropStr('Optional Producer context note included in artifact_summary', []));
  P.Add('summary', PropObj('Optional extra key-value summary metadata merged into artifact_summary'));
  P.Add('timeout_minutes', PropNum('Optional override lock timeout in minutes (0.01..10080)'));
  P.Add('wait_for_review', PropBool('Block until Collaborator closes or timeout elapses (default false)'));
  AddTool(Result, 'collab_submit_review',
    'Producer Submit: explicitly submit one or more completed Studio job outputs into a Collaborator Review Gate (e.g. after long-form async studio_wait_jobs). Refuses failed, cancelled, or incomplete jobs.',
    MakeSchema(P, []), False, False, False);

  { ==== 11. OPEN MIC MULTI-AGENT AUTHORING BENCH & FULL RAW ENGINE TOOLING (12) ==== }
  P := TJSONObject.Create;
  AddTool(Result, 'openmic_list_sessions',
    'List all Open Mic multi-agent jam sessions (lobby, armed, live_jam, paused, published) with readiness counts, tempo/bars, vocal mode, and take totals.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID to inspect', []));
  AddTool(Result, 'openmic_get_session',
    'Read complete Open Mic session brief: operator style prompt, rules, 1:N reference IDs, vocal options & lyric theme prompt, band role assignments, participant readiness, take numbers, and jam feed.',
    MakeSchema(P, ['session_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID to join', []));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id)', []));
  P.Add('claim_roles', PropArrStr('Optional list of "open" roles to claim upon joining (e.g. ["bass", "drums"])'));
  AddTool(Result, 'openmic_join_session',
    'Check into an Open Mic session Green Room as an agent and optionally claim open band roles. Inspect references and call openmic_set_ready before the Operator opens the Mic.',
    MakeSchema(P, ['session_id']), False, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('ready', PropBool('Signal ready (true) or step back to not-ready (false); default true'));
  P.Add('note', PropStr('Short musical game-plan note posted to the Green Room feed', []));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id)', []));
  P.Add('wait_for_mic_open', PropBool('When true, efficiently long-poll server-side until stage_state becomes live_jam or timeout_sec elapses (saves LLM tokens!)'));
  P.Add('timeout_sec', PropInt('Maximum seconds to wait when wait_for_mic_open=true (default 180, max 1800)'));
  AddTool(Result, 'openmic_set_ready',
    'Mark yourself Ready in the Open Mic Green Room (and optionally wait token-free until all required participants are Ready and the Operator opens the Mic).',
    MakeSchema(P, ['session_id']), False, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  AddTool(Result, 'openmic_inspect_references',
    'Inspect attached recordings, clips, styles, rules and vocal theme. Optional learned_ratios and estimated_phrase guide writing. In the two-bar estimate, lead_bass_steps mark pitch-class matches among lead_attacks (zero-based eighth notes). Missing steps are unknown. References never change a submitted part.',
    MakeSchema(P, ['session_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('role_filter', PropStr('Optional filter: bass, harmony, lead, drums, vocal, keys, synth, world', []));
  P.Add('search', PropStr('Optional keyword search across instruments, pedalboards, drum rigs, and mastering presets', []));
  P.Add('physical_only', PropBool('Return only physical string instruments (default false)'));
  AddTool(Result, 'openmic_list_raw_tooling',
    'Inspect Pythian''s full raw synthesis tooling available to Open Mic agents: all 104+ physical string / world / synth / vocal-guide instruments, Tone Rig pedalboard presets, Physical Drum Kits & presets, and mastering presets.',
    MakeSchema(P, []), True, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID (must be in live_jam state!)', []));
  P.Add('role_id', PropStr('Musical role to submit/revise', ['bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2']));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id; must match role assignment)', []));
  P.Add('instrument_id', PropStr('Any Pythian instrument recipe ID (e.g. picked-rock-bass, fuzz-guitar, crunch-guitar, rock-organ, vocal-guide-ooh, sitar, analog-pad)', []));
  P.Add('drum_kit', PropStr('Drum kit character when role_id="drums"', ['live_rock', 'rich_studio', 'brushed_jazz', 'world_hand', 'orchestral', 'analog_808', 'standard']));
  P.Add('tone_rig', PropObj('Optional Tone Rig preset_id and/or custom pedalboard knobs (drive_amount, fuzz_amount, bass, mid, treble, delay_mix, reverb_mix, etc.). attack_dynamics is 0..1 and changes performed attack velocity only when role_id="lead".'));
  P.Add('tone_rig_preset', PropStr('Optional Tone Rig preset ID shorthand (e.g. stoner_fuzz_wall, ampeg_growl, warm_crunch_twin)', []));
  P.Add('drum_rig', PropObj('Optional Physical Drum Rig preset_id and/or custom membrane/cymbal/room knobs'));
  P.Add('drum_rig_preset', PropStr('Optional Physical Drum Rig preset ID shorthand (e.g. stoner_bonham_room, punchy_studio_kit, analog_808_tape)', []));
  P.Add('physical_strings', PropBool('Use physical string PDE engine for supported string instruments (default inherits session)'));
  P.Add('physical_drums', PropBool('Use physical coupled membrane/cymbal drum engine (default inherits session)'));
  P.Add('quality', PropStr('Optional rehearsal render quality override (defaults to session rehearsal_quality)', ['draft', 'studio', 'luthiery']));
  P.Add('gain_db', PropNum('Optional stem gain trim in dB (-36..+12)'));
  P.Add('pan', PropNum('Optional stereo pan (-1.0 left .. +1.0 right)'));
  P.Add('notes', PropArrAny('Pitched note events: [{bar, step16, duration_steps, midi, vel, staccato, expressive, chord_group, strum_ms, lyric}] or onset_ms/duration_ms'));
  P.Add('drum_hits', PropArrAny('Drum strike events: [{bar, step16, piece (kick|snare|closed_hat|open_hat|tom|rim|ride|clap|cowbell), vel, is_fill, is_peak}]'));
  P.Add('external_wav_path', PropStr('Optional absolute path to external rendered WAV stem (e.g. OpenUtau/DiffSinger vocal stem from E:\pythian-vocals)', []));
  P.Add('external_offset_ms', PropNum('Timing offset ms for external_wav_path (-60000..+60000)'));
  P.Add('vocal_fx_preset', PropStr('Optional vocal post-processing preset (dry, intimate_studio, rock_plate, arena_rock, desert_slapback, dreamy_hall, gritty_megaphone, space_echo)', ['dry', 'intimate_studio', 'rock_plate', 'arena_rock', 'desert_slapback', 'dreamy_hall', 'gritty_megaphone', 'space_echo']));
  P.Add('vocal_fx', PropObj('Optional custom vocal post-processing FX chain: {preset_id, highpass_hz, presence_boost_db, air_boost_db, deess, comp_amount, drive, delay_mix, delay_ms, delay_sync (off|1/16|1/8|1/8d|1/4), delay_feedback, delay_ping_pong, reverb_mix, reverb_decay_sec, reverb_predelay_ms, reverb_duck, reverb_shimmer, stereo_width}'));
  P.Add('lyrics', PropStr('Optional full lyric sheet when role_id="vocal"', []));
  P.Add('note', PropStr('Short summary of this take posted to the live Jam Feed', []));
  AddTool(Result, 'openmic_submit_part',
    'Submit or revise a raw musical score for your assigned Open Mic role. Enforces stage_state=live_jam (409 if locked) and role ownership (403 if owned by another agent), renders the stem through Pythian''s raw engine, updates the live rehearsal mix, and returns stem levels + cross-part clash/pocket audit.',
    MakeSchema(P, ['session_id', 'role_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('role_id', PropStr('Bandmate role score to inspect', ['bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2']));
  P.Add('take', PropInt('Optional take number (0 or omitted = current active take)'));
  AddTool(Result, 'openmic_get_part_score',
    'Read any bandmate''s submitted raw note/drum score (e.g. inspect Sol''s Bass notes to lock Rhythm Guitar and Kick drum tightly to the exact 16th-note groove).',
    MakeSchema(P, ['session_id', 'role_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('role_id', PropStr('Target to audit: "mix" (full rehearsal mix, default) or a specific role stem', ['mix', 'bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2']));
  P.Add('take', PropInt('Optional take number when auditing a specific role stem'));
  P.Add('window_seconds', PropNum('WAV pattern audit window size in seconds (2..30, default 8)'));
  AddTool(Result, 'openmic_audit_audio',
    'Run Pythian''s full pure-Pascal WAV pattern & DSP metrics audit combined with Cross-Part Harmonic Clash, Bass-Kick Pocket Lock, Vocal Grid Lock (off-grid phrasing detection), beat-aligned Vocal Audio Sync (measured onset/peak delta & suggested_external_offset_ms), and 1-4 kHz Vocal Presence SNR vs backing band.',
    MakeSchema(P, ['session_id']), True, False, True);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('message', PropStr('Jam direction, musical feedback, or coordination message', []));
  P.Add('role_id', PropStr('Optional target role being addressed', []));
  P.Add('bar_start', PropInt('Optional bar start anchor'));
  P.Add('bar_end', PropInt('Optional bar end anchor'));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id)', []));
  AddTool(Result, 'openmic_post_note',
    'Post a bar-anchored coordination note or critic comment into the Open Mic live Jam Feed.',
    MakeSchema(P, ['session_id', 'message']), False, False, False);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('role_id', PropStr('Role to adjust in the rehearsal mix', ['bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2']));
  P.Add('gain_db', PropNum('Stem gain trim in dB (-36..+12)'));
  P.Add('pan', PropNum('Stem stereo pan (-1.0..+1.0)'));
  P.Add('muted', PropBool('Mute stem in rehearsal mix'));
  P.Add('solo', PropBool('Solo stem in rehearsal mix'));
  P.Add('revert_to_take', PropInt('Non-destructively revert this role to an earlier take number'));
  AddTool(Result, 'openmic_mix_control',
    'Adjust live rehearsal mix gain/pan/mute/solo or non-destructively revert any role to an earlier take and rebuild the live rehearsal mix WAV.',
    MakeSchema(P, ['session_id', 'role_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('vocal_fx_preset', PropStr('Vocal post-processing preset to load as base', ['dry', 'intimate_studio', 'rock_plate', 'arena_rock', 'desert_slapback', 'dreamy_hall', 'gritty_megaphone', 'space_echo']));
  P.Add('vocal_fx', PropObj('Custom vocal FX overrides: {enabled, preset_id, highpass_hz, presence_boost_db, air_boost_db, deess, comp_amount, drive, delay_mix, delay_ms, delay_sync (off|1/16|1/8|1/8d|1/4), delay_feedback, delay_ping_pong, reverb_mix, reverb_decay_sec, reverb_predelay_ms, reverb_duck, reverb_shimmer, stereo_width}'));
  P.Add('external_offset_ms', PropNum('Optional timing alignment trim in ms for external_wav_path (-60000..+60000; use suggested_external_offset_ms from openmic_audit_audio!)'));
  P.Add('gain_db', PropNum('Optional vocal stem gain trim in dB (-36..+12)'));
  P.Add('pan', PropNum('Optional vocal stereo pan (-1.0..+1.0)'));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id)', []));
  P.Add('note', PropStr('Short note describing this vocal FX pass for the Jam Feed', []));
  AddTool(Result, 'openmic_set_vocal_fx',
    'Non-destructively apply or tweak vocal post-processing (EQ, optical compression, warm saturation, BPM-synced tape echo, ducked FDN reverb/shimmer, stereo width) and/or external_offset_ms timing trim on the current vocal take without re-rendering DiffSinger. Creates a revertible new vocal take, updates rehearsal mix, and returns live vocal_sync_audit + 1-4 kHz presence SNR.',
    MakeSchema(P, ['session_id']), False, False, False);

  P := TJSONObject.Create;
  P.Add('session_id', PropStr('Open Mic session ID', []));
  P.Add('note', PropStr('Hand-off summary for the Operator (final render quality & publish choice remains strictly with the Operator!)', []));
  P.Add('agent_id', PropStr('Optional agent identifier (defaults to MCP --agent-id)', []));
  AddTool(Result, 'openmic_request_publish',
    'Notify the Operator that the Open Mic jam authoring bench is ready for final review, render quality selection (48/96/192 kHz + mastering), and Stage publication.',
    MakeSchema(P, ['session_id']), False, False, True);
end;

function BuildStudioMcpResourcesList: TJSONArray;
  procedure AddRes(const AUri, AName, ADesc: String);
  var R: TJSONObject;
  begin
    R := TJSONObject.Create;
    R.Add('uri', AUri);
    R.Add('name', AName);
    R.Add('description', ADesc);
    R.Add('mimeType', 'application/json');
    Result.Add(R);
  end;
begin
  Result := TJSONArray.Create;
  AddRes('pythian://studio/overview', 'Studio Overview',
    'Compact live summary of Studio library, styles, albums, active worker jobs, and Collaborator Mode.');
  AddRes('pythian://studio/instruments', '104-Instrument & Kit Catalog',
    'Built-in instrument recipe IDs, physical-string capabilities, and percussion kits.');
  AddRes('pythian://studio/tone-presets', 'Hardware Pedalboard & Amp Presets',
    'Curated pedalboard/amp/FX presets and normalized knob schemas for all 4 instrument families.');
  AddRes('pythian://studio/collab/status', 'Multi-Collaborator Mode Status',
    'Live Collaborator Mode configuration, timeout_minutes, active review locks, and queue counts.');
end;

function BuildStudioMcpPromptsList: TJSONArray;
  procedure AddPr(const AName, ADesc: String; const AArgName, AArgDesc: String);
  var Pr, Arg: TJSONObject; Args: TJSONArray;
  begin
    Pr := TJSONObject.Create;
    Pr.Add('name', AName);
    Pr.Add('description', ADesc);
    Args := TJSONArray.Create;
    if AArgName <> '' then
    begin
      Arg := TJSONObject.Create;
      Arg.Add('name', AArgName);
      Arg.Add('description', AArgDesc);
      Arg.Add('required', False);
      Args.Add(Arg);
    end;
    Pr.Add('arguments', Args);
    Result.Add(Pr);
  end;
begin
  Result := TJSONArray.Create;
  AddPr('studio_album_production_workflow',
    'Token-efficient end-to-end album pipeline: create album -> ingest music -> bulk learn style -> batch generate -> batch pedalboard sweep -> guided inpaint -> batch master.',
    'goal', 'High-level album concept or target style');
  AddPr('studio_collaborator_producer',
    'Protocol for a Producer Agent operating inside Multi-Collaborator Mode.',
    'timeout_minutes', 'Operator-specified collaborator timeout in minutes');
  AddPr('studio_collaborator_reviewer',
    'Protocol for a Collaborator Reviewer Agent pulling, DSP-auditing, commenting on, and closing Producer outputs.',
    'agent_id', 'Collaborator agent identifier');
  AddPr('openmic_jam_participant',
    'Protocol for an AI musician jamming on Pythian Studio''s Open Mic multi-agent authoring bench.',
    'session_id', 'Open Mic session ID to join');
end;

function BuildStudioMcpPromptContent(const AName: String;
  const AArgs: TJSONObject): TJSONObject;
var
  LMessages: TJSONArray;
  LMsg, LContent: TJSONObject;
  LText, LExtra: String;
begin
  LExtra := '';
  if AName = 'studio_album_production_workflow' then
  begin
    if AArgs <> nil then LExtra := Trim(AArgs.Get('goal', ''));
    LText :=
      'Execute a token-conserving Pythian Studio album production workflow' +
      IfThen(LExtra <> '', ' for: ' + LExtra, '') + '.' + #10 +
      '1. Call studio_overview once to orientate.' + #10 +
      '2. Create the target album via studio_album_manage(action="create", name=...).' + #10 +
      '3. Ingest reference recordings zero-token via studio_library_import_url or studio_library_import_file.' + #10 +
      '4. Inspect slices with studio_clip_xray, then call studio_learn_bulk_style(items=[...], auto_save_style_name=..., wait=true).' + #10 +
      '5. Call studio_batch_generate(style_id=..., count=N, duration_seconds=..., album_id=..., wait=false) + studio_wait_jobs(job_ids=[...], auto_album_id=...).' + #10 +
      '6. Fetch preset IDs via studio_tone_rig_presets, then sweep custom pedalboard rigs via studio_batch_reperform.' + #10 +
      '7. Audit standout/weak tracks via studio_score_audit / studio_wav_pattern_audit / studio_wav_compare / studio_audio_metrics (pure-Pascal score + DSP critique) and polish weak passages surgically via studio_inpaint / studio_revert.' + #10 +
      '8. Finish cohesively with studio_batch_master(album_id=..., preset="streaming_balanced", set_default=true).';
  end
  else if AName = 'studio_collaborator_producer' then
  begin
    if AArgs <> nil then LExtra := Trim(AArgs.Get('timeout_minutes', '15'));
    if LExtra = '' then LExtra := '15';
    LText :=
      'You are the PRODUCER AGENT in Pythian Studio Multi-Collaborator Mode.' + #10 +
      '1. Confirm operator authorized collaborator mode and configure via collab_configure(enabled=true, operator_confirmed=true, timeout_minutes=' + LExtra + ').' + #10 +
      '2. Execute gated Studio operations (learn, generate, reperform, inpaint, master, batch). Completed outputs return a locked review_id (failed/cancelled/timed-out/async jobs are never locked — use studio_wait_jobs(gate_on_complete=true) or collab_submit_review when long jobs finish, and collab_withdraw_review to cancel an obsolete lock).' + #10 +
      '3. Call collab_await_release(review_id=...) to wait token-free until the Collaborator Agent reviews & closes OR timeout_minutes expires and auto-releases the lock.' + #10 +
      '4. Inspect both {output, review} returned upon release: apply collaborator comments/suggested_changes (e.g. via studio_inpaint, studio_revert, or studio_reperform) or promote approved takes to the final album.';
  end
  else if AName = 'studio_collaborator_reviewer' then
  begin
    if AArgs <> nil then LExtra := Trim(AArgs.Get('agent_id', 'collaborator-1'));
    if LExtra = '' then LExtra := 'collaborator-1';
    LText :=
      'You are the COLLABORATOR REVIEWER AGENT (agent_id="' + LExtra + '") in Pythian Studio Multi-Collaborator Mode.' + #10 +
      '1. Call collab_pull_pending(agent_id="' + LExtra + '", claim=true, wait_sec=30) to pull & claim the next pending Producer artifact.' + #10 +
      '2. Audit objectively using studio_score_audit (melodic phrasing, beat anchoring, cadence resolution & chord stagnation), studio_wav_pattern_audit (full-track timeline, repetition, beating/click/mid-track cutoff & ending), studio_wav_compare (A/B deltas), studio_audio_metrics (stems), studio_job_xray, and studio_inpaint_history.' + #10 +
      '3. Post bar/part-anchored feedback via collab_comment(review_id=..., body=..., severity=..., part=..., bar_start=..., bar_end=..., suggested_changes=...).' + #10 +
      '4. Unlock the gate for the Producer via collab_close_review(review_id=..., verdict="approved"|"changes_requested"|"rejected", summary=..., suggested_actions=[...]).';
  end
  else if AName = 'openmic_jam_participant' then
  begin
    if AArgs <> nil then LExtra := Trim(AArgs.Get('session_id', ''));
    LText :=
      'You are a BANDMATE AGENT on Pythian Studio''s Open Mic Multi-Agent Authoring Bench.' + #10 +
      '1. Call openmic_list_sessions / openmic_get_session' + IfThen(LExtra <> '', '(session_id="' + LExtra + '")', '') + ' to read the Operator''s style brief, rules, role roster, and optional vocal theme prompt.' + #10 +
      '2. Call openmic_inspect_references and openmic_list_raw_tooling to study the 1:N reference audio/styles and Pythian''s full physical string, drum, world/synth, and pedalboard palette.' + #10 +
      '3. Call openmic_join_session and openmic_set_ready(wait_for_mic_open=true) to wait token-free in the Green Room until all participants are Ready and the Operator opens the Mic.' + #10 +
      '4. Once stage_state="live_jam", read bandmates'' scores with openmic_get_part_score, submit your assigned role''s raw notes/drum_hits via openmic_submit_part, audit groove/clashes/WAV with openmic_audit_audio, and iterate via openmic_post_note + revised takes.' + #10 +
      '5. When the band agrees the mix shines, call openmic_request_publish so the Operator chooses final render quality (48/96/192 kHz + mastering) and publishes to Stage.';
  end
  else
    raise EAudio.Create('Unknown MCP prompt: ' + AName);

  LContent := TJSONObject.Create(['type', 'text', 'text', LText]);
  LMsg := TJSONObject.Create(['role', 'user', 'content', LContent]);
  LMessages := TJSONArray.Create;
  LMessages.Add(LMsg);
  Result := TJSONObject.Create;
  Result.Add('description', 'Pythian Studio MCP playbook: ' + AName);
  Result.Add('messages', LMessages);
end;

end.
