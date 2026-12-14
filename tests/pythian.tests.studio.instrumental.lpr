(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program StudioInstrumentalConformance;
{$mode delphi}
{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, fpjson, jsonparser,
  pythian.bus, pythian.dynamics, pythian.mix.recipe, pythian.acoustic.profile,
  pythian.instrument.fingerprint, pythian.effects.catalog, pythian.effects.rack,
  pythian.wfc.production, pythian.tools.studio.instrumental.output,
  pythian.audio, pythian.chord, pythian.wave.read, pythian.tone.rig, pythian.tools.studio.tone,
  pythian.music.decisions, pythian.phys.drum.score,
  pythian.tools.studio.decisions, pythian.tools.studio.drum.clock,
  pythian.tools.studio.projects, pythian.tools.studio.sounds,
  pythian.tools.studio.adaptive,
  pythian.tools.studio.jobs, pythian.tools.studio.worker, pythian.tools.listen.catalog,
  pythian.tools.listen.assets;
type
  TInstrumentalCancelWorker = class(TThread)
  public
    Catalog: String;
    Succeeded: Boolean;
    Failure: String;
    procedure Execute; override;
  end;

procedure TInstrumentalCancelWorker.Execute;
begin
  try
    Succeeded := RunStudioWorker(Catalog, 'live-cancelled', Catalog + '-absent-library');
  except
    on E: Exception do Failure := E.ClassName + ': ' + E.Message;
  end;
end;

var GChecks: Integer;
procedure Check(ACondition: Boolean; const AMessage: String);
begin Inc(GChecks); if not ACondition then raise Exception.Create(AMessage) end;
function Config: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('tempo_bpm', 120); Result.Add('tonic', 0); Result.Add('cells', 16);
  Result.Add('instruments', TJSONArray.Create(['saw','triangle','square']));
  Result.Add('levels', TJSONArray.Create([100,100,100,100,100,100]));
end;
procedure CheckSavedDrumClock(const ARoot: String);
var
  LWriter: TStudioDecisionWriter;
  LClock: TStudioDrumClock;
  LChunk: TMusicDecisionChunk;
  LMeta, LReceipt: TJSONObject;
  LBars: TJSONArray;
  LPos: TDrumScorePosition;
  I, J: Integer;
  LTime, LBoundary: Int64;
  LRejected: Boolean;
begin
  { The bar boundary falls inside the second chunk. Each logical eighth
    has a different length. Performed subdivisions are intentionally uneven. }
  LWriter := TStudioDecisionWriter.Create(ARoot, 'drum-clock');
  LTime := 0;
  LBoundary := 0;
  LReceipt := nil;
  LMeta := nil;
  LClock := nil;
  try
    for J := 0 to 1 do
    begin
      LChunk := Default(TMusicDecisionChunk);
      LChunk.Version := MusicDecisionVersion;
      LChunk.FirstCell := J * 5;
      LChunk.StartFrame := LTime;
      SetLength(LChunk.Previous, 1);
      SetLength(LChunk.Cells, 5);
      for I := 0 to 4 do
      begin
        if (J * 5 + I) = 8 then LBoundary := LTime;
        SetLength(LChunk.Cells[I].Parts, 1);
        LChunk.Cells[I].FrameCount := 701 + 27 * (5 * J + I);
        Inc(LTime, LChunk.Cells[I].FrameCount);
      end;
      LWriter.Append(LChunk);
    end;
    LReceipt := LWriter.Finish(10, LTime);
    LBars := TJSONArray.Create;
    LMeta := TJSONObject.Create(['production_graph', TJSONObject.Create(['bars', LBars])]);
    LBars.Add(TJSONObject.Create(['bar', 0, 'arc', 'arc_intro']));
    LBars.Add(TJSONObject.Create(['bar', 1, 'arc', 'arc_lift', 'drum_phrase', 'drum_fill_light']));
    LClock := TStudioDrumClock.Create(ARoot, LReceipt, LMeta);
    Check(LClock.SeedIndex(311, 3) = 3, 'Legacy score lost its original seed index');
    FreeAndNil(LClock);
    LMeta.Add('drum_seed_clock', DrumFrameSeedClock);
    LClock := TStudioDrumClock.Create(ARoot, LReceipt, LMeta);
    Check((LClock.SeedIndex(311, 3) = 311) and (LClock.SeedIndex(311, 19) = 311),
      'Extra subdivisions moved an unchanged drum strike');
    LPos := LClock.PositionAt(311);
    Check((LPos.LogicalCell = 0) and LPos.Subdivision and not LPos.Peak,
      'Offbeat must stay in its parent cell');
    LPos := LClock.PositionAt(LBoundary - 1);
    Check((LPos.LogicalCell = 7) and LPos.Subdivision and not LPos.Fill,
      'Last sub-hit crossed a logical bar');
    LPos := LClock.PositionAt(LBoundary);
    Check((LPos.LogicalCell = 8) and not LPos.Subdivision and LPos.Peak and LPos.Fill,
      'Saved tempo change lost the next bar accent');
    LPos := LClock.PositionAt(LBoundary);
    Check(not LPos.Subdivision, 'Simultaneous drum parts advanced the clock');
    LRejected := False;
    try LClock.PositionAt(LTime) except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Drum attack outside the retained score');
    FreeAndNil(LClock);
    LMeta.Strings['drum_seed_clock'] := 'other';
    LRejected := False;
    try
      LClock := TStudioDrumClock.Create(ARoot, LReceipt, LMeta);
    except
      on E: EAudio do LRejected := True;
    end;
    Check(LRejected, 'Unknown drum seed clock silently used an old rule');
  finally
    LClock.Free;
    LMeta.Free;
    LReceipt.Free;
    LWriter.Free;
  end;
end;

procedure CheckSavedExperiment(const ARoot: String);
var
  LWrite, LProject, LRead, LSettings, LRequest, LPrepared, LJob: TJSONObject;
  LRejected: Boolean;
  LSnapshot, LBeforeHash: String;
begin
  LSettings := Config;
  LSettings.Integers['tempo_bpm'] := 80;
  LSettings.Integers['tonic'] := 5;
  LSettings.Integers['cells'] := 8;
  LSettings.Add('mode', 'natural_minor');
  LSettings.Add('controls', TJSONObject.Create(['guide', True, 'tonic_bias', 0,
    'parts', TJSONArray.Create([
      TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127, 'activity_bias', 0,
        'velocity_percent', 130, 'gate_percent', 75]),
      TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127, 'activity_bias', 0,
        'velocity_percent', 130, 'gate_percent', 75]),
      TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127, 'activity_bias', 0,
        'velocity_percent', 130, 'gate_percent', 75])])]));
  LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat,
    'project_id', 'saved-experiment', 'expected_revision', 0,
    'name', 'Authored experiment', 'style_intent', '', 'learning_mode', 'instrumental',
    'sources', TJSONArray.Create, 'instrumental', LSettings]);
  LProject := nil; LRequest := nil;
  try
    LProject := SaveStudioProject(ARoot, LWrite);
    LSnapshot := LProject.Strings['snapshot_sha256'];
    Check(LProject.Arrays['sources'].Count = 0, 'Saved experiment stays source-free');
    Check(LProject.Objects['instrumental'].Integers['tempo_bpm'] = 80, 'Saved experiment binds tempo');
    LRead := SaveStudioProject(ARoot, LWrite);
    try
      Check(LRead.Integers['revision'] = 1, 'Identical experiment save reconciles without a new revision');
      Check(LRead.Strings['snapshot_sha256'] = LSnapshot, 'Identical experiment save keeps its snapshot');
    finally LRead.Free end;
    LRead := ReadStudioProject(ARoot, 'saved-experiment');
    try
      Check(LRead.Objects['instrumental'].AsJSON = LProject.Objects['instrumental'].AsJSON,
        'Native reopen retains every actual setting');
    finally LRead.Free end;
    LRequest := TJSONObject.Create(['format', StudioJobWriteFormat,
      'job_id', 'saved-experiment-run', 'kind', 'instrumental_generate',
      'project_id', 'saved-experiment', 'project_revision', 1,
      'project_snapshot_sha256', LSnapshot, 'seeds', TJSONArray.Create([731]),
      'instrumental', LSettings.Clone]);
    LPrepared := PrepareStudioJob(ARoot, LRequest);
    try
      Check(LPrepared.Int64s['unique_source_bytes_to_verify'] = 0, 'Saved experiment does not scan recordings');
    finally LPrepared.Free end;
    LRequest.Objects['instrumental'].Integers['tempo_bpm'] := 81;
    LRejected := False;
    try LPrepared := PrepareStudioJob(ARoot, LRequest); LPrepared.Free
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Generation refuses unsaved settings');
    LRequest.Objects['instrumental'].Integers['tempo_bpm'] := 80;
    LJob := EnqueueStudioJob(ARoot, LRequest); LJob.Free;
    Check(RunStudioWorker(ARoot, 'saved-experiment-run', ARoot + '-absent-library'),
      'Saved authored controls perform actual instrumental output');
    LJob := ReadStudioJob(ARoot, 'saved-experiment-run');
    try
      Check(LJob.Strings['status'] = 'completed', 'Saved experiment completes');
      Check(LJob.Objects['results'].Objects['settings'].Integers['tempo_bpm'] = 80,
        'Performed tempo matches the saved experiment');
      Check(LJob.Objects['results'].Objects['settings'].Integers['tonic'] = 5,
        'Performed key matches the saved experiment');
      Check(LJob.Objects['results'].Objects['settings'].Strings['mode'] = 'natural_minor',
        'Performed scale matches the saved experiment');
      Check(LJob.Objects['results'].Objects['settings'].Objects['controls'].Arrays['parts'].
        Objects[0].Integers['velocity_percent'] = 130, 'Mapped note strength reaches native performance');
      Check(LJob.Objects['results'].Objects['settings'].Objects['controls'].Arrays['parts'].
        Objects[2].Integers['gate_percent'] = 75, 'Saved articulation reaches native performance');
      Check(LJob.Objects['results'].Arrays['parts'].Count = 6, 'Saved experiment publishes six actual parts');
      LBeforeHash := LJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    finally LJob.Free end;
    LWrite.Integers['expected_revision'] := 1;
    LSettings.Integers['tempo_bpm'] := 100;
    LRead := SaveStudioProject(ARoot, LWrite);
    try LSnapshot := LRead.Strings['snapshot_sha256'] finally LRead.Free end;
    LRequest.Integers['project_revision'] := 2;
    LRequest.Strings['project_snapshot_sha256'] := LSnapshot;
    LRequest.Delete('instrumental'); LRequest.Add('instrumental', LSettings.Clone);
    LRequest.Strings['job_id'] := 'saved-experiment-after';
    LRequest.Add('parent_job_id', 'saved-experiment-run');
    LJob := EnqueueStudioJob(ARoot, LRequest);
    try Check(LJob.Strings['parent_job_id'] = 'saved-experiment-run', 'Queued experiment retains its earlier version')
    finally LJob.Free end;
    LJob := EnqueueStudioJob(ARoot, LRequest);
    try Check(LJob.Booleans['already_queued'], 'Comparison request retries reconcile exactly')
    finally LJob.Free end;
    Check(RunStudioWorker(ARoot, 'saved-experiment-after', ARoot + '-absent-library'),
      'Changed authored settings perform another native version');
    LJob := ReadStudioJob(ARoot, 'saved-experiment-after');
    try
      Check(LJob.Strings['status'] = 'completed', 'Changed experiment completes');
      Check(LJob.Objects['results'].Objects['before'].Strings['job_id'] = 'saved-experiment-run',
        'Before points to the actual earlier performance');
      Check(LJob.Objects['results'].Objects['before'].Strings['wav_sha256'] = LBeforeHash,
        'Before retains its exact audio receipt');
      Check(LJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'] <> LBeforeHash,
        'Changed tempo changes actual audio');
    finally LJob.Free end;
    LWrite.Integers['expected_revision'] := 2;
    LSettings.Add('unknown', True);
    LRejected := False;
    try LRead := SaveStudioProject(ARoot, LWrite); LRead.Free
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Unsupported settings cannot enter an accepted snapshot');
    LRead := ReadStudioProject(ARoot, 'saved-experiment');
    try Check(LRead.Strings['snapshot_sha256'] = LSnapshot, 'Rejected edit preserves the accepted experiment')
    finally LRead.Free end;
  finally
    LRequest.Free; LProject.Free; LWrite.Free;
  end;
end;

procedure CheckAuthoredStream(const ARoot: String; const AJob, ARequest: TJSONObject);
const
  Names: array[0..5] of String = ('Bass', 'Harmony', 'Lead', 'Kick', 'Snare', 'Hat');
var
  LResult, LInfo, LReceipt, LResources, LAsset: TJSONObject;
  LReader: TMusicDecisionReader;
  LFile: TStream;
  LChunk: TMusicDecisionChunk;
  LWave: TWaveFrameReader;
  LHash: String;
  I, LChunks: Integer;
begin
  LResult := AJob.Objects['results'];
  LInfo := LResult.Objects['stream'];
  LReceipt := LResult.Objects['decisions'];
  LResources := LResult.Objects['output_resources'];
  Check((LResult.Strings['request_sha256'] = AJob.Strings['request_sha256']) and
    (LResult.Strings['project_snapshot_sha256'] = ARequest.Strings['project_snapshot_sha256']) and
    (LResult.Objects['settings'].Arrays['levels'].AsJSON =
      ARequest.Objects['instrumental'].Arrays['levels'].AsJSON),
    'Authored stream retains the selected project, request and six levels');
  Check((LInfo.Int64s['frame_count'] = LResources.Int64s['frame_count']) and
    (LInfo.Int64s['frame_count'] = LReceipt.Int64s['music_frames'] + LResources.Int64s['tail_frames']) and
    (LInfo.Integers['maximum_queued_cells'] >= 0) and
    (LInfo.Integers['maximum_queued_cells'] <= LInfo.Integers['articulation_lookahead_cells']) and
    (LInfo.Integers['maximum_queued_cells'] <= LInfo.Int64s['total_cells']),
    'Authored playback retains the bounded articulation queue and exact tail');
  LFile := OpenStudioDecisionJournal(ARoot, LReceipt);
  LReader := nil;
  try
    LReader := TMusicDecisionReader.Create(LFile);
    LChunks := 0;
    while LReader.TryNext(LChunk) do
    begin
      Inc(LChunks);
      Check(Length(LChunk.Cells) <= LInfo.Integers['lookahead_cells'],
        'Logical score chunks respect the declared segment bound');
    end;
    Check((LChunks = LInfo.Int64s['planned_segments']) and
      (LReader.FrameCount = LReceipt.Int64s['music_frames']) and
      (LReader.CellCount = LInfo.Int64s['total_cells']),
      'Authored journal covers every planned segment on the actual music clock');
  finally
    LReader.Free;
    LFile.Free;
  end;
  for I := 0 to 5 do
  begin
    LAsset := LResult.Arrays['parts'].Objects[I];
    LFile := OpenStudioInstrumentalAudio(ARoot, AJob.Strings['job_id'], I, LHash);
    LWave := nil;
    try
      LWave := TWaveFrameReader.Create(LFile);
      Check((LAsset.Integers['part_index'] = I) and (LAsset.Strings['name'] = Names[I]) and
        (LHash = LAsset.Strings['wav_sha256']) and
        (LWave.FrameCount = LInfo.Int64s['frame_count']) and
        (LWave.SampleRate = LResources.Integers['sample_rate']) and
        (LWave.Channels = LResources.Integers['channels']),
        'Published ' + Names[I] + ' opens on the authored master clock');
    finally
      LWave.Free;
      LFile.Free;
    end;
  end;
end;

procedure CheckToneCue(const ARoot: String; const AResult: TJSONObject);
var
  LStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LBody: TJSONObject;
  LWav: TAudioBytes;
  I, J: Integer;
  LAt: Int64;
  LRejected: Boolean;
begin
  { The authored smoke job has a single journal. }
  LStream := OpenStudioDecisionJournal(ARoot, AResult.Objects['decisions']);
  LReader := nil;
  LBody := nil;
  try
    LReader := TMusicDecisionReader.Create(LStream);
    LChunk := Default(TMusicDecisionChunk);
    LAt := 0;
    while LReader.TryNext(LChunk, nil) do
      for I := 0 to High(LChunk.Cells) do
      begin
        if LAt > 0 then
          for J := 0 to High(LChunk.Cells[I].Parts) do
            if LChunk.Cells[I].Parts[J].Action = caAttack then
            begin
              LBody := TJSONObject.Create(['role', J, 'instrument_id', 'sine',
                'job_id', 'instrumental-1', 'physical_strings', False,
                'source_mode', 'song', 'start_frame', LAt]);
              RenderStudioTonePreviewWav(ARoot, LBody, LWav);
              Check(Length(LWav) > 44, 'Saved attack opens a song preview');
              LBody.Int64s['start_frame'] := LAt + 1;
              LRejected := False;
              try
                RenderStudioTonePreviewWav(ARoot, LBody, LWav);
              except
                on E: EAudio do LRejected := Pos('No saved attack', E.Message) > 0;
              end;
              Check(LRejected, 'Off-by-one cue must never play a different note or riff');
              Exit;
            end;
        Inc(LAt, LChunk.Cells[I].FrameCount);
      end;
    Check(False, 'Expected a later attack in the Studio fixture');
  finally
    LBody.Free;
    LReader.Free;
    LStream.Free;
  end;
end;

procedure CheckPickSeparationCodec;
var
  LRigs, LDecoded: TRoleToneRigs;
  LArr: TJSONArray;

  procedure CheckRejected;
  var
    LRejected: Boolean;
  begin
    LRejected := False;
    try
      ValidateStudioToneRigs(LArr);
    except
      on E: EAudio do LRejected := Pos('pick_separation', E.Message) > 0;
    end;
    Check(LRejected, 'Reject invalid pick separation');
  end;

begin
  InitRoleToneRigs(LRigs);
  LRigs[0].Enabled := True;
  LRigs[0].PickSeparation := 0.625;
  LArr := EncodeRoleToneRigs(LRigs);
  try
    ValidateStudioToneRigs(LArr);
    DecodeRoleToneRigs(LArr, LDecoded);
    Check(IsRoleToneRigActive(LDecoded[0]) and (LDecoded[0].PickSeparation = 0.625) and
      (LDecoded[0].PickDynamics = 1.0) and not LDecoded[0].ToneEnabled and
      not LDecoded[0].DriveEnabled, 'Pick separation survives on its own');
    Check((LArr.Objects[2].Find('pick_separation') = nil) and
      (LDecoded[2].PickSeparation = 0.0) and not IsRoleToneRigActive(LDecoded[2]),
      'Stock rig keeps its original wire format and has no pick contact');
    LArr.Objects[2].Floats['pick_separation'] := -0.1;
    CheckRejected;
    LArr.Objects[2].Floats['pick_separation'] := 1.01;
    CheckRejected;
    LArr.Objects[2].Delete('pick_separation');
    LArr.Objects[2].Add('pick_separation', True);
    CheckRejected;
  finally
    LArr.Free;
  end;
end;

procedure CheckPickDynamicsCodec;
var
  LRigs, LDecoded: TRoleToneRigs;
  LArr: TJSONArray;
  LRejected: Boolean;
begin
  InitRoleToneRigs(LRigs);
  LRigs[2].Enabled := True;
  LRigs[2].PickDynamics := 0.0;
  LArr := EncodeRoleToneRigs(LRigs);
  try
    ValidateStudioToneRigs(LArr);
    DecodeRoleToneRigs(LArr, LDecoded);
    Check(IsRoleToneRigActive(LDecoded[2]) and (LDecoded[2].PickDynamics = 0.0) and
      (LDecoded[2].AttackDynamics = 1.0) and
      not LDecoded[2].DriveEnabled and not LDecoded[2].ToneEnabled,
      'Pick dynamics alone preserves the zero override');
    LArr.Objects[2].Delete('pick_dynamics');
    DecodeRoleToneRigs(LArr, LDecoded);
    Check((LDecoded[2].PickDynamics = 1.0) and not IsRoleToneRigActive(LDecoded[2]),
      'An earlier stock rig uses the default pick response');
    LArr.Objects[2].Add('pick_dynamics', 1.01);
    LRejected := False;
    try
      ValidateStudioToneRigs(LArr);
    except
      on E: EAudio do LRejected := Pos('pick_dynamics', E.Message) > 0;
    end;
    Check(LRejected, 'Reject out-of-range pick dynamics');
    LArr.Objects[2].Delete('pick_dynamics');
    LArr.Objects[2].Floats['attack_dynamics'] := 0.0;
    ValidateStudioToneRigs(LArr);
    DecodeRoleToneRigs(LArr, LDecoded);
    Check((LDecoded[2].AttackDynamics = 0.0) and IsRoleToneRigActive(LDecoded[2]),
      'Lead attack dynamics zero did not survive');
    LArr.Objects[2].Delete('attack_dynamics');
    LArr.Objects[0].Floats['attack_dynamics'] := 0.5;
    LRejected := False;
    try
      ValidateStudioToneRigs(LArr);
    except
      on E: EAudio do LRejected := Pos('lead attacks only', E.Message) > 0;
    end;
    Check(LRejected, 'Bass silently accepted lead-only attack dynamics');
    LArr.Objects[0].Floats['attack_dynamics'] := 1.0;
    LArr.Objects[2].Floats['attack_dynamics'] := -0.01;
    LRejected := False;
    try
      ValidateStudioToneRigs(LArr);
    except
      on E: EAudio do LRejected := Pos('attack_dynamics', E.Message) > 0;
    end;
    Check(LRejected, 'Reject out-of-range attack dynamics');
    LArr.Objects[2].Delete('attack_dynamics');
    DecodeRoleToneRigs(LArr, LDecoded);
    Check(LDecoded[2].AttackDynamics = 1.0,
      'Legacy rig did not retain full attack dynamics');
    LArr.Objects[2].Delete('double_track');
    DecodeRoleToneRigs(LArr, LDecoded);
    Check(LDecoded[2].DoubleTrack = 0, 'Legacy rig stays solo');
    LArr.Objects[2].Add('double_track', -0.1);
    LRejected := False;
    try
      ValidateStudioToneRigs(LArr);
    except
      on E: EAudio do LRejected := Pos('double_track', E.Message) > 0;
    end;
    Check(LRejected, 'Reject negative doubling level');
  finally
    LArr.Free;
  end;
end;

procedure CheckAdaptiveReplayPrecision;
const
  CRate = 48000;
  CRoles: array[0..1] of String = ('bass', 'harmony-voice');
  CInstruments: array[0..1] of String = ('analog-bass', 'unison-pad');
  CBands: array[0..1] of String = ('low', 'mid');
var
  X: array[0..1] of TAdaptiveTimbreTransfer;
  OriginalFx, ReplayFx, ChangedFx, BypassFx, LegacyFx: TCatalogEffectRecipes;
  Receipt, Parsed, Legacy: TJSONObject;
  Def: TEffectDefinition;
  Text: String;
  Role, P, Pct, ChangedPct: Integer;
  BaseValue, ChangedValue: Double;
begin
  Pct := 65;
  ChangedPct := 35;
  for Role := 0 to 1 do
  begin
    X[Role] := DefaultAdaptiveTimbreTransfer;
    with X[Role] do
    begin
      Valid := True;
      Alignment01 := Pct / 100.0;
      VectorDistance := 0.317264913 + Role * 0.021731;
      LowTiltDb := -0.254817329 + Role * 0.87912631;
      FormantF1Hz := 315.482719 + Role * 62.739114;
      FormantF1Db := 0.304827191 + Role * 0.517291;
      FormantF2Hz := 1800.37191 - Role * 562.12671;
      FormantF2Db := 0.92736191 - Role * 2.048173;
      HighRollHz := 4966.38171 + Role * 3329.2471;
      OddDrive := 0.477318291 - Role * 0.181278;
      EvenDrive := 0.459271839 - Role * 0.205191;
      NoiseFuzz := 0.232817391 - Role * 0.068271;
      NoiseToneHz := 2060.38171 - Role * 102.17381;
      TransientPunch := -0.20038171 - Role * 0.014731;
      ModQuirk := 0.064271839 - Role * 0.014173;
    end;
    Receipt := BuildAdaptJson(CRoles[Role], CInstruments[Role], CBands[Role],
      X[Role], True);
    try
      Text := Receipt.AsJSON;
      Parsed := TJSONObject(GetJSON(Text));
      try
        OriginalFx := nil;
        ReplayFx := nil;
        PrependAdaptiveFx(OriginalFx, X[Role], CRate);
        PrependReplayAdaptiveFx(ReplayFx, Parsed, Pct, Pct, CRate);
        Check((Length(OriginalFx) = 1) and (Length(ReplayFx) = 1),
          'Adaptive replay did not install both role effects');
        Def := EffectDefinition(ceAdaptiveTimbre);
        for P := 0 to High(Def.Parameters) do
          Check(OriginalFx[0].Settings.Values[P] = ReplayFx[0].Settings.Values[P],
            'Adaptive replay changed ' + CRoles[Role] + ' ' + Def.Parameters[P].Key);

        ChangedFx := nil;
        PrependReplayAdaptiveFx(ChangedFx, Parsed, ChangedPct, Pct, CRate);
        Check(Length(ChangedFx) = 1, 'Changed adaptive alignment lost the effect');
        for P := 0 to High(Def.Parameters) do
          if Def.Parameters[P].Key = 'low_tilt_db' then
          begin
            BaseValue := ReplayFx[0].Settings.Values[P];
            ChangedValue := ChangedFx[0].Settings.Values[P];
            Check(Abs(ChangedValue - BaseValue * (ToFloat64(ChangedPct) / Pct)) < 1e-12,
              'Changed alignment did not scale adaptive strength');
          end;

        BypassFx := nil;
        PrependReplayAdaptiveFx(BypassFx, Parsed, 0, Pct, CRate);
        Check(Length(BypassFx) = 0, 'Zero replay alignment installed adaptive DSP');
        BypassFx := nil;
        X[Role].Alignment01 := 0.0;
        PrependAdaptiveFx(BypassFx, X[Role], CRate);
        Check(Length(BypassFx) = 0, 'Zero source alignment installed adaptive DSP');

        Legacy := TJSONObject(Parsed.Clone);
        try
          Legacy.Floats['low_tilt_db'] := Round(X[Role].LowTiltDb * 100) / 100;
          Legacy.Integers['formant1_hz'] := Round(X[Role].FormantF1Hz);
          Legacy.Floats['odd_drive'] := Round(X[Role].OddDrive * 1000) / 1000;
          LegacyFx := nil;
          PrependReplayAdaptiveFx(LegacyFx, Legacy, Pct, Pct, CRate);
          Check((Length(LegacyFx) = 1) and
            (LegacyFx[0].Settings.Values[0] = Pct / 100.0),
            'Legacy rounded adaptive receipt is unreadable');
        finally
          Legacy.Free;
        end;
      finally
        Parsed.Free;
      end;
    finally
      Receipt.Free;
    end;
  end;
end;

procedure CheckToneRigCodecAndPreview(const ARoot: String);
var
  LP: TToneRigPreset;
  LRigs, LDecoded: TRoleToneRigs;
  LArr: TJSONArray;
  LBody, LRigObj: TJSONObject;
  LWav: TAudioBytes;
begin
  InitRoleToneRigs(LRigs);
  Check(FindToneRigPreset(trfElectricGuitar, 'shoegaze_shimmer', LP), 'Find shoegaze_shimmer preset');
  LRigs[1] := LP.Rig;
  LRigs[1].DoubleTrack := 0.65;
  Check(FindToneRigPreset(trfSynthElectronic, 'acid_autofilter', LP), 'Find acid_autofilter preset');
  LRigs[2] := LP.Rig;

  LArr := EncodeRoleToneRigs(LRigs);
  try
    ValidateStudioToneRigs(LArr);
    DecodeRoleToneRigs(LArr, LDecoded);
    Check(not IsRoleToneRigActive(LDecoded[0]), 'Decoded role 0 stays bypassed');
    Check(LDecoded[1].Enabled and (LDecoded[1].PresetId = 'shoegaze_shimmer') and
      LDecoded[1].ReverbEnabled and (Abs(LDecoded[1].ReverbShimmer - LRigs[1].ReverbShimmer) < 1e-4),
      'Decoded guitar tone rig preserves fields');
    Check(LDecoded[2].Enabled and (LDecoded[2].ModKind = tmkAutoFilter),
      'Decoded synth tone rig preserves modulation kind');
    Check((Abs(LDecoded[1].DoubleTrack - 0.65) < 1e-5) and
      (Pos('second guitar 65%', StudioToneRigsSummary(LDecoded)) > 0), 'Second guitar level round trip');
    Check(Pos('Shoegaze Shimmer', StudioToneRigsSummary(LDecoded)) > 0,
      'Tone rig summary reports active preset label');
  finally
    LArr.Free;
  end;

  LBody := TJSONObject.Create;
  try
    LBody.Add('role', 1);
    LBody.Add('instrument_id', 'unison-pad');
    LBody.Add('physical_strings', False);
    LBody.Add('source_mode', 'riff');
    LBody.Add('dry_bypass', False);
    LRigObj := EncodeRoleToneRig(LRigs[2]);
    LBody.Add('tone_rig', LRigObj);
    RenderStudioTonePreviewWav(ARoot, LBody, LWav);
    Check((Length(LWav) > 44) and (LWav[0] = Ord('R')) and (LWav[1] = Ord('I')) and
      (LWav[2] = Ord('F')) and (LWav[3] = Ord('F')),
      'Live tone preview produces valid RIFF WAV bytes');
  finally
    LBody.Free;
  end;
end;

procedure CheckProductionPlayback(const ARoot: String);
const
  CFrames = 36000;
  CRate = 48000;
  CChange = 6137;
var
  LPlan: TProductionPlan;
  LProfile: TAcousticProfile;
  LMeta, LFirst, LAgain, LData: TJSONObject;
  LLevels: TJSONArray;
  LMix: TStemMixRecipe;
  LOutput: TStudioInstrumentalOutput;
  LGain: TGainSmoother;
  LMaster: TAudioSamples;
  LParts: TBusSampleBlocks;
  I: Integer;
  LRejected: Boolean;
  LPlayed: Single;

  function Render(const AReplay: Boolean): TJSONObject;
  var
    LEndGain: Single;
    I, J: Integer;
  begin
    SetLength(LMaster, CFrames * 2);
    SetLength(LParts, 6);
    for I := 0 to 5 do SetLength(LParts[I], CFrames * 2);
    for J := 0 to High(LMaster) do
    begin
      LMaster[J] := 0;
      for I := 0 to 5 do
      begin
        LParts[I][J] := 0.04 * Sin((J div 2) * (I + 1) * 0.0123 + J mod 2 * 0.3);
        LMaster[J] := LMaster[J] + LParts[I][J];
      end;
    end;
    if AReplay then
    begin
      Check(LOutput.RestoreProductionPlayback(LMeta, LProfile, CFrames), 'Restore production mix');
      LEndGain := LOutput.ApplyReplayArc(LMaster, LParts);
      Check((LEndGain = LPlayed) and (LEndGain < 0.9), 'Replay physical level crosses target inside block');
    end
    else
    begin
      LOutput.ConfigureDynamicMix(LPlan, LProfile, CFrames div 2, [0, 14037], 537123);
      LOutput.RecordArcTarget(0, 1.05);
      LOutput.RecordArcTarget(110, 1.05);
      LOutput.RecordArcTarget(CChange, 0.74);
      ApplySmoothedBusGain(LGain, LMaster, LParts, 0, CChange);
      LGain.SetTarget(0.74);
      ApplySmoothedBusGain(LGain, LMaster, LParts, CChange, CFrames - CChange);
      LPlayed := ToFloat32(LGain.Current);
    end;
    LOutput.Append(LMaster, LParts);
    Result := LOutput.Finish;
  end;

begin
  LProfile := DefaultAcousticProfile;
  LProfile.Valid := True;
  LProfile.Brightness01 := 0.386127419;
  LPlan := Default(TProductionPlan);
  LPlan.Enabled := True;
  LPlan.Solved := True;
  LPlan.Profile := LProfile;
  LPlan.BarCount := 2;
  SetLength(LPlan.Bars, 2);
  for I := 0 to 1 do
  begin
    LPlan.Bars[I].FilterCutoffScale := 0.73 + I * 0.51;
    LPlan.Bars[I].StereoWidth := 1.16;
    LPlan.Bars[I].TempoScaleStart := 0.972643;
    LPlan.Bars[I].FxWetScale01 := 0.815;
    LPlan.Bars[I].EchoSend01 := 0.4;
    LPlan.Bars[I].BloomSend01 := I * 0.432156723;
    LPlan.Bars[I].DrumHallSend01 := 0.586121;
    LPlan.Bars[I].SidechainPump01 := 0.24 - I * 0.17;
  end;
  LMix := DefaultStemMixRecipe(6);
  LLevels := TJSONArray.Create([100, 100, 100, 100, 100, 100]);
  LMeta := TJSONObject.Create;
  LFirst := nil;
  LAgain := nil;
  LOutput := nil;
  LGain := TGainSmoother.Create(CRate, 1.05, ProductionArcSmoothingSeconds);
  try
    LOutput := TStudioInstrumentalOutput.Create(ARoot, 'mix-source', CRate, CFrames, LLevels, 912, LMix);
    LFirst := Render(False);
    LOutput.SaveProductionPlayback(LMeta);
    FreeAndNil(LOutput);
    LMeta.Add('acoustic_profile', EncodeStudioAcousticProfile(LProfile, True));
    WriteStudioJSONNew(ARoot + PathDelim + 'mix-clock.json', LMeta);
    FreeAndNil(LMeta);
    LMeta := ReadStudioJSON(ARoot + PathDelim + 'mix-clock.json');
    LProfile := DecodeStudioAcousticProfile(LMeta.Find('acoustic_profile'));
    Check(Abs(LProfile.Brightness01 - 0.386127419) < 1E-12, 'Stored timbre retains rendering precision');
    LMeta.Add('isolation', TJSONObject.Create(['harmonic_clash_guard', True]));
    LMeta.Add('performed_decisions', TJSONObject.Create(['sha256', StringOfChar('a', 64)]));
    LMeta.Add('decisions', TJSONObject.Create(['sha256', StringOfChar('b', 64)]));
    Check(StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['performed_decisions']),
      'A performed score already contains the production harmony correction');
    Check(not StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['decisions']),
      'A logical journal retains the requested harmony correction');
    LMeta.Add('inpaint_op', TJSONObject.Create);
    Check(not StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['performed_decisions']),
      'An older edited score retains its original full guard on replay');
    LMeta.Objects['inpaint_op'].Add('performed_lead_guard', True);
    Check(StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['performed_decisions']) and
      not StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['decisions']),
      'Only the guarded performance skips a duplicate whole-song correction');
    LMeta.Objects['isolation'].Booleans['harmonic_clash_guard'] := False;
    Check(not StudioJournalHasHarmonicGuard(LMeta, LMeta.Objects['performed_decisions']),
      'A newly enabled harmony correction can still apply');
    LData := LMeta.Objects['production_playback'];
    Check((LData.Arrays['bars'].Count = 2) and (LData.Arrays['bars'].Objects[1].Int64s['frame'] = 14037)
      and (LData.Arrays['arc'].Count = 2), 'Save actual bar switches and distinct arc targets');
    LOutput := TStudioInstrumentalOutput.Create(ARoot, 'mix-playback', CRate, CFrames, LLevels, 912, LMix);
    Check(not LOutput.RestoreProductionPlayback(LFirst, LProfile, CFrames), 'Old plans have no playback record');
    LRejected := False;
    try LOutput.RestoreProductionPlayback(LMeta, LProfile, CFrames + 1)
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Reject a mismatched playback clock');
    LData.Arrays['arc'].Objects[1].Int64s['frame'] := 0;
    LRejected := False;
    try LOutput.RestoreProductionPlayback(LMeta, LProfile, CFrames)
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Reject out-of-order playback targets');
    LData.Arrays['arc'].Objects[1].Int64s['frame'] := CChange;
    LAgain := Render(True);
    Check(LFirst.AsJSON = LAgain.AsJSON, 'Restored mix matches all six WAVs and master');
  finally
    LOutput.Free;
    LGain.Free;
    LFirst.Free;
    LAgain.Free;
    LMeta.Free;
    LLevels.Free;
  end;
end;

procedure CheckDrumMix(const ARoot: String; const AProject: TJSONObject);
var
  LBody, LDesign, LJob, LResults: TJSONObject;
  LId, LParentId, LPlan, LScore, LMaster, LFirst: String;
  LParts: array[0..5] of String;
  I, J: Integer;

  function KickPeak: Double;
  var
    LStream: TStream;
    LWave: TWaveFrameReader;
    LClip: TAudioClip;
    LHash: String;
    K: Integer;
  begin
    Result := 0;
    LStream := OpenStudioInstrumentalAudio(ARoot, LId, 3, LHash);
    try
      LWave := TWaveFrameReader.Create(LStream);
      try
        LClip := LWave.ReadClip(0, Integer(LWave.FrameCount));
        try
          for K := 0 to LClip.FrameCount - 1 do
          begin
            if Abs(LClip.SampleAt(K, 0)) > Result then Result := Abs(LClip.SampleAt(K, 0));
            if Abs(LClip.SampleAt(K, 1)) > Result then Result := Abs(LClip.SampleAt(K, 1));
          end;
        finally LClip.Free end;
      finally LWave.Free end;
    finally LStream.Free end;
  end;

begin
  LParentId := '';
  LPlan := '';
  LMaster := '';
  for J := 0 to 5 do LParts[J] := '';
  LDesign := StudioStyleDefaultSoundDesign('', 'picked-rock-bass', 'fuzz-guitar',
    'clean-guitar', 48000);
  try
    Check(LDesign <> nil, 'Test instrument mix');
    for I := 0 to 2 do
    begin
      LId := 'drum-channel-' + IntToStr(I);
      LDesign.Objects['mix'].Arrays['parts'].Objects[3].Floats['gain'] := Ord(I = 1);
      LBody := TJSONObject.Create(['format', StudioJobWriteFormat,
        'job_id', LId, 'project_id', AProject.Strings['project_id'],
        'project_revision', AProject.Integers['revision'],
        'project_snapshot_sha256', AProject.Strings['snapshot_sha256']]);
      try
        if I = 0 then
        begin
          LBody.Add('kind', 'instrumental_generate');
          LBody.Add('seeds', TJSONArray.Create([731]));
          LBody.Add('instrumental', TJSONObject.Create([
            'tempo_bpm', 120, 'tonic', 0, 'cells', 16,
            'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
            'levels', TJSONArray.Create([80, 80, 80, 75, 85, 70]),
            'multi_graph', TJSONObject.Create(['physical_strings', False,
              'physical_quality', 'draft', 'physical_drums', True]),
            'sound_design', LDesign.Clone]));
        end
        else
        begin
          LBody.Add('kind', 'instrumental_reperform');
          LBody.Add('parent_job_id', LParentId);
          LBody.Add('parent_plan_sha256', LPlan);
          LBody.Add('sound_design', LDesign.Clone);
        end;
        LJob := EnqueueStudioJob(ARoot, LBody);
        LJob.Free;
      finally LBody.Free end;
      Check(RunStudioWorker(ARoot, LId, ARoot + '-absent-library'), 'Run physical mix worker');
      LJob := ReadStudioJob(ARoot, LId);
      try
        Check(LJob.Strings['status'] = 'completed', 'Physical kit channel job completed');
        LResults := LJob.Objects['results'];
        Check(LResults.Objects['physical_modeling'].Objects['drums'].Booleans['active'],
          'Actual physical kit reached output');
        if I = 1 then Check(KickPeak > 0.01, 'Raising the channel fader reveals the kick')
        else Check(KickPeak = 0, 'Kick fader mutes both output channels');
        if I = 0 then
        begin
          LScore := LResults.Objects['decisions'].Strings['sha256'];
          LFirst := LResults.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
        end
        else
        begin
          Check(LScore = LResults.Objects['decisions'].Strings['sha256'], 'Kit mix retains score');
          Check(LMaster <> LResults.Arrays['outputs'].Objects[0].Strings['wav_sha256'],
            'Kick fader reaches the master');
          for J := 0 to 5 do
            Check((LParts[J] <> LResults.Arrays['parts'].Objects[J].Strings['wav_sha256']) =
              (J = 3), 'Only the kick changes on a kit fader edit, part ' + IntToStr(J));
        end;
        LMaster := LResults.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
        LParentId := LId;
        LPlan := LResults.Strings['plan_sha256'];
        for J := 0 to 5 do LParts[J] := LResults.Arrays['parts'].Objects[J].Strings['wav_sha256'];
      finally LJob.Free end;
    end;
    Check(LFirst = LMaster, 'Restoring the kick fader reproduces the generated mix');
  finally LDesign.Free end;
end;

procedure Run(const ARoot: String; const ASmoke: Boolean);
var
  LWrite, LProject, LRequest, LJob, LPrepared, LQueue, LAsset: TJSONObject;
  LHash, LFirstHash, LFirstModel: String; LStream: TStream; LWave: TWaveFrameReader;
  I, LRenderCount: Integer; LRejected: Boolean;
  LCancelWorker: TInstrumentalCancelWorker;
  LStarted: QWord;
  LReady: Boolean;
begin
  Check(ForceDirectories(ARoot), 'Create isolated root');
  LWrite := TJSONObject.Create;
  LProject := nil; LRequest := nil;
  try
    LWrite.Add('format', StudioProjectWriteFormat);
    LWrite.Add('project_id', 'instruments');
    LWrite.Add('expected_revision', 0);
    LWrite.Add('name', 'Instrumental fixture');
    LWrite.Add('style_intent', '');
    LWrite.Add('learning_mode', 'instrumental');
    LWrite.Add('sources', TJSONArray.Create);
    LProject := SaveStudioProject(ARoot, LWrite);
    Check(LProject.Arrays['sources'].Count = 0, 'Empty authored project saves');
    LRequest := TJSONObject.Create;
    LRequest.Add('format', StudioJobWriteFormat);
    LRequest.Add('kind', 'instrumental_generate');
    LRequest.Add('job_id', 'instrumental-1');
    LRequest.Add('project_id', LProject.Strings['project_id']);
    LRequest.Add('project_revision', LProject.Integers['revision']);
    LRequest.Add('project_snapshot_sha256', LProject.Strings['snapshot_sha256']);
    LRequest.Add('seeds', TJSONArray.Create([731]));
    LRequest.Add('instrumental', Config);
    LPrepared := PrepareStudioJob(ARoot, LRequest);
    try
      Check(LPrepared.Strings['learning_mode'] = 'instrumental', 'Preflight describes instrumental path');
      Check(LPrepared.Int64s['unique_source_bytes_to_verify'] = 0, 'No source verification is claimed');
    finally LPrepared.Free end;
    LRenderCount := 5;
    if ASmoke then LRenderCount := 1;
    for I := 1 to LRenderCount do
    begin
      LRequest.Strings['job_id'] := 'instrumental-' + IntToStr(I);
      if I = 3 then LRequest.Objects['instrumental'].Integers['tonic'] := 5;
      if I = 4 then
      begin
        LRequest.Objects['instrumental'].Integers['tonic'] := 0;
        LRequest.Objects['instrumental'].Arrays['instruments'].Strings[2] := 'sine';
      end;
      if I = 5 then
      begin
        LRequest.Objects['instrumental'].Arrays['instruments'].Strings[2] := 'square';
        LRequest.Objects['instrumental'].Add('controls', TJSONObject.Create([
          'guide', True, 'tonic_bias', 0, 'parts', TJSONArray.Create([
            TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127,
              'activity_bias', 0, 'velocity_percent', 100, 'gate_percent', 100]),
            TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127,
              'activity_bias', 0, 'velocity_percent', 100, 'gate_percent', 100]),
            TJSONObject.Create(['minimum_pitch', 72, 'maximum_pitch', 84,
              'activity_bias', 0, 'velocity_percent', 50, 'gate_percent', 100])
          ])]));
      end;
      LJob := EnqueueStudioJob(ARoot, LRequest); LJob.Free;
      Check(RunStudioWorker(ARoot, LRequest.Strings['job_id'], ARoot + '-absent-library'),
        'Ordinary durable worker completes without recordings');
      LJob := ReadStudioJob(ARoot, LRequest.Strings['job_id']);
      try
        Check(LJob.Strings['status'] = 'completed', 'Worker terminal success');
        Check(LJob.Integers['event_revision'] < 200, 'Detailed WFC callbacks use bounded durable publication');
        Check(LJob.Objects['results'].Arrays['parts'].Count = 6, 'Six playable stems');
        CheckAuthoredStream(ARoot, LJob, LRequest);
        Check((LJob.Objects['results'].Strings['runtime'] = 'bounded_instrumental_stream') and
          (LJob.Objects['results'].Arrays['graph'].Objects[0].Integers['providers'] = 8) and
          (LJob.Objects['results'].Objects['decisions'].Int64s['cells'] = 16),
          'Ordinary short jobs use the shared eight-provider stream and actual decision clock');
        Check(LJob.Objects['results'].Arrays['sources'].Count = 0, 'No used source audio invented');
        LHash := LJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
        Check(LJob.Objects['results'].Get('drum_seed_clock', '') = DrumFrameSeedClock,
          'Studio must preserve the drum seed clock for previews');
        Check(LJob.Objects['results'].Arrays['outputs'].Objects[0].Get('storage', '') = 'listening',
          'Job output uses canonical listening store');
        Check(FileExists(ListeningAssetPath(ARoot, LHash)) and
          not FileExists(StudioJobDirectory(ARoot, LRequest.Strings['job_id']) + PathDelim + 'part-6.wav'),
          'Generated mix exists once, without per-job WAV copy');
        if I = 1 then
        begin
          CheckToneCue(ARoot, LJob.Objects['results']);
          LFirstHash := LHash;
          LFirstModel := LJob.Objects['results'].Strings['model_sha256'];
        end
        else if I = 2 then Check(LHash = LFirstHash, 'Unchanged settings replay exact audio')
        else Check(LHash <> LFirstHash, 'Key/instrument control changes actual synthesized WAV');
        if I = 4 then Check(LJob.Objects['results'].Strings['model_sha256'] = LFirstModel,
          'Instrument change performs the same authored musical models');
        if I = 5 then
        begin
          Check(LJob.Objects['results'].Strings['model_sha256'] = LFirstModel,
            'Musical generation controls do not change the model vocabulary');
          Check(LJob.Objects['results'].Objects['settings'].Objects['controls'].
            Arrays['parts'].Objects[2].Integers['velocity_percent'] = 50,
            'Completed result retains actual performed controls');
          Check(LJob.Objects['results'].Objects['settings'].Objects['controls'].
            Arrays['parts'].Objects[2].Integers['minimum_pitch'] = 72,
            'Hard pitch control is retained in replay settings');
        end;
        LStream := OpenStudioInstrumentalAudio(ARoot, LRequest.Strings['job_id'], 6, LHash);
        try
          LWave := TWaveFrameReader.Create(LStream);
          try
            Check((LWave.FrameCount > 96000) and (LWave.Channels = 2), 'Bounded playable mix');
          finally LWave.Free end;
        finally LStream.Free end;
      finally LJob.Free end;
    end;
    LQueue := ReadListeningQueue(ARoot);
    try
      Check(LQueue.Arrays['items'].Count = LRenderCount, 'All successful jobs enter existing listening queue');
      LAsset := LQueue.Arrays['items'].Objects[0].Arrays['assets'].Objects[0];
      Check(LAsset.Objects['provenance'].Find('source_sha256') = nil, 'Authored feedback has no fictitious WAV');
      Check(Length(LAsset.Objects['provenance'].Strings['material_sha256']) = 64,
        'Feedback preserves authored material identity');
      LPrepared := ResolveListeningAsset(ARoot, LQueue.Arrays['items'].Objects[0].Strings['id'],
        LAsset.Strings['id']);
      try
        Check(LPrepared.Strings['path'] = ListeningAssetPath(ARoot, LAsset.Strings['sha256']),
          'Review and job use the same canonical bytes');
      finally LPrepared.Free; end;
    finally LQueue.Free end;
    LRequest.Strings['job_id'] := 'invalid';
    LRequest.Objects['instrumental'].Integers['cells'] := 257;
    LRejected := False;
    try
      LPrepared := PrepareStudioJob(ARoot, LRequest); LPrepared.Free;
    except on E: EAudio do LRejected := True end;
    Check(LRejected, 'Unsupported finite length rejects, no truncation');
    LRequest.Objects['instrumental'].Integers['cells'] := 16;
    LRequest.Strings['job_id'] := 'cancelled';
    LJob := EnqueueStudioJob(ARoot, LRequest); LJob.Free;
    LJob := CancelStudioJob(ARoot, 'cancelled');
    try Check(LJob.Strings['status'] = 'cancelled', 'Queued instrumental cancellation persists')
    finally LJob.Free end;
    LRequest.Strings['job_id'] := 'live-cancelled';
    LJob := EnqueueStudioJob(ARoot, LRequest); LJob.Free;
    LCancelWorker := TInstrumentalCancelWorker.Create(True);
    try
      LCancelWorker.Catalog := ARoot;
      LCancelWorker.Start;
      LStarted := GetTickCount64;
      LReady := False;
      repeat
        LJob := ReadStudioJob(ARoot, 'live-cancelled');
        try
          LReady := (LJob.Strings['status'] = 'running') and
            (LJob.Strings['stage'] <> 'preflight');
        finally LJob.Free end;
        if not LReady then Sleep(10);
      until LReady or LCancelWorker.Finished or (GetTickCount64 - LStarted > 60000);
      LJob := CancelStudioJob(ARoot, 'live-cancelled');
      try Check(LJob.Booleans['cancel_requested'], 'Live cancellation request persists')
      finally LJob.Free end;
      LCancelWorker.WaitFor;
      Check(LReady, 'Cancellation exercises actual instrumental progress');
      Check(not LCancelWorker.Succeeded and (LCancelWorker.Failure = ''),
        'Worker handles cancellation despite suppressed progress publications');
      LJob := ReadStudioJob(ARoot, 'live-cancelled');
      try Check(LJob.Strings['status'] = 'cancelled', 'Live instrumental terminal cancellation')
      finally LJob.Free end;
    finally
      LCancelWorker.Free;
    end;
    CheckSavedDrumClock(ARoot);
    CheckSavedExperiment(ARoot);
    if not ASmoke then CheckDrumMix(ARoot, LProject);
    CheckProductionPlayback(ARoot);
    CheckPickSeparationCodec;
    CheckPickDynamicsCodec;
    CheckAdaptiveReplayPrecision;
    CheckToneRigCodecAndPreview(ARoot);
    if ASmoke then WriteLn('Studio instrumental smoke: ', GChecks,
      ' checks; one durable source-free job, six stems, lineage and actual cancellation')
    else WriteLn('Studio instrumental: ', GChecks,
      ' checks; durable source-free jobs, replay, key change, six stems and authored review lineage');
  finally LRequest.Free; LProject.Free; LWrite.Free end;
end;
begin
  try
    if (ParamCount = 2) and (ParamStr(1) = '--smoke') then Run(ParamStr(2), True)
    else if ParamCount = 1 then Run(ParamStr(1), False)
    else raise Exception.Create('Usage: fixture [--smoke] FRESH_ROOT');
  except on E: Exception do begin WriteLn(StdErr, E.ClassName, ': ', E.Message); ExitCode:=1 end end;
end.
