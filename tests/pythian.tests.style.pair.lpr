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
  pythian.chord,
  pythian.hash,
  pythian.time,
  pythian.music.decisions,
  pythian.music.context,
  pythian.wfc.context,
  pythian.wfc.layers,
  pythian.wfc.provider.contracts,
  pythian.wfc.providers,
  pythian.wfc.semantic.style,
  wfc_model,
  wfc_sequence,
  wfc_sequence_learn,
  wfc_sequence_text,
  wfc_text_codec,
  pythian.tools.json,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.style.pair,
  pythian.tools.studio.groove.trace,
  pythian.tools.studio.listening.manifest,
  pythian.tools.listen.assets;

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
    '"production_graph":{"seed":1001,"bars":[{"bar":0,"bar_bpm":100,"tempo_scale_start":1.0,"tempo_scale_end":1.0,"orch_bass":"analog-bass","orch_harmony":"synth-pad","orch_lead":"synth-lead","perc_kit":"%s","aux_perc":"none"}]},"phrase_graph":{"seed":2002},' +
    '"sources":[{"source_sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","sample_rate":48000,"start_frame":0,"end_frame":1440000}],' +
    '"outputs":[{"wav_sha256":"%s"}]%s}',
    [AModelSha, APlanSha, APlanSha, LPhysBool, AQuality, LPhysBool, AKit,
     APlanSha, APlanSha, AKit, AWavSha, LEvoJson]);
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

procedure WriteSyntheticDecisionStream(const AStream: TStream;
  const ASnareCells, ABassCells: array of Integer; const ACellFrames: Int64 = 14400);
var
  LWriter: TMusicDecisionWriter;
  LChunk: TMusicDecisionChunk;
  I, J, K: Integer;
  LIsSnare, LIsBass: Boolean;
begin
  LWriter := TMusicDecisionWriter.Create(AStream);
  try
    LChunk := Default(TMusicDecisionChunk);
    LChunk.Version := MusicDecisionVersion;
    LChunk.FirstCell := 0;
    LChunk.StartFrame := 0;
    SetLength(LChunk.Previous, 6);
    for K := 0 to 5 do
    begin
      LChunk.Previous[K].Action := caRest;
      LChunk.Previous[K].Tones := nil;
    end;
    SetLength(LChunk.Cells, 64);
    for I := 0 to 63 do
    begin
      LChunk.Cells[I].FrameCount := ACellFrames;
      SetLength(LChunk.Cells[I].Parts, 6);
      for K := 0 to 5 do
      begin
        LChunk.Cells[I].Parts[K].Action := caRest;
        LChunk.Cells[I].Parts[K].Tones := nil;
      end;
      LIsBass := False;
      for J := 0 to High(ABassCells) do if ABassCells[J] = I then LIsBass := True;
      LIsSnare := False;
      for J := 0 to High(ASnareCells) do if ASnareCells[J] = I then LIsSnare := True;
      if LIsBass then
      begin
        LChunk.Cells[I].Parts[0].Action := caAttack;
        SetLength(LChunk.Cells[I].Parts[0].Tones, 1);
        LChunk.Cells[I].Parts[0].Tones[0].Pitch := 36;
        LChunk.Cells[I].Parts[0].Tones[0].Velocity := 96;
      end;
      if LIsSnare then
      begin
        LChunk.Cells[I].Parts[4].Action := caAttack;
        SetLength(LChunk.Cells[I].Parts[4].Tones, 1);
        LChunk.Cells[I].Parts[4].Tones[0].Pitch := 38;
        LChunk.Cells[I].Parts[4].Tones[0].Velocity := 105;
      end;
    end;
    LWriter.Append(LChunk);
    LWriter.Seal;
  finally
    LWriter.Free;
  end;
  AStream.Position := 0;
end;

procedure TestR802AndR806ManifestAndNegativeControls;
var
  LManRoot, LManPkg, LManCat, LAssetDir, LStyleDir: String;
  LMastA, LMastB, LMastLofi, LExpA, LExpB, LRefSha, LScA, LScB, LScLofi, LStemSha: String;
  LPerfA, LPerfB, LPerfLofi, LLoudPath, LExcerptPath: String;
  LSpecs: TListeningTakeSpecs;
  LManObj, LBadMan, LLoudObj, LRecA, LRecB, LRecLofi: TJSONObject;
  LManRep: TListeningManifestReport;
  LDecW: TStudioDecisionWriter;
  LCh: TMusicDecisionChunk;

  function WriteFakeAsset(const ADir, AContent, AExt: String): String;
  var
    LMs: TMemoryStream;
    LRaw: RawByteString;
    LOut: String;
    LFs: TFileStream;
  begin
    LRaw := RawByteString(AContent);
    LMs := TMemoryStream.Create;
    try
      if Length(LRaw) > 0 then LMs.WriteBuffer(LRaw[1], Length(LRaw));
      LMs.Position := 0;
      Result := Sha256Stream(LMs, LMs.Size);
    finally
      LMs.Free;
    end;
    ForceDirectories(ADir);
    LOut := ADir + PathDelim + Result + AExt;
    LFs := TFileStream.Create(LOut, fmCreate);
    try
      if Length(LRaw) > 0 then LFs.WriteBuffer(LRaw[1], Length(LRaw));
    finally
      LFs.Free;
    end;
  end;

  procedure WriteFakeJob(const ACat, AJobId, AModelSha, AScSha, AMasterSha: String;
    const APerfRec: TJSONObject; const ARefSha, ASrcSha: String;
    const ASeed: Integer; const AWinEnd: Int64; const AStemShas: array of String);
  var
    LJDir, LReqHash: String;
    LReqO, LResO, LEvO, LPartsO: TJSONObject;
    LPartsArr: TJSONArray;
    LK: Integer;
  begin
    LJDir := StudioJobDirectory(ACat, AJobId);
    ForceDirectories(LJDir);
    LReqO := MakeBaseRequest(AJobId, 'proj-' + AJobId, '{"evolution_steps":0}', False, ASeed, AWinEnd);
    try
      LReqHash := StudioTextHash(LReqO.AsJSON);
      LReqO.Add('request_sha256', LReqHash);
      ReplaceStudioJSON(LJDir + PathDelim + 'request.json', LReqO);
    finally
      LReqO.Free;
    end;
    LResO := ParseObj(Format(
      '{"model_sha256":"%s","style_candidate":{"status":"ready","sha256":"%s"},' +
      '"outputs":[{"wav_sha256":"%s","seed":%d}],' +
      '"sources":[{"source_sha256":"%s","title":"test.wav","sample_rate":48000,' +
      '"original_start_frame":197664000,"original_end_frame":199104000,' +
      '"parent":{"parent_id":"p1","parent_snapshot_sha256":"s1","start_frame":197664000,"end_frame":%d}}],' +
      '"original_reference":{"wav_sha256":"%s","sample_rate":48000,"original_start_frame":197664000,"original_end_frame":199104000}}',
      [AModelSha, AScSha, AMasterSha, ASeed, ASrcSha, AWinEnd, ARefSha]));
    try
      LPartsArr := TJSONArray.Create;
      for LK := 0 to 5 do
      begin
        LPartsO := TJSONObject.Create(['part_index', LK, 'wav_sha256', AStemShas[LK]]);
        LPartsArr.Add(LPartsO);
      end;
      LResO.Add('parts', LPartsArr);
      LResO.Add('performed_decisions', TJSONObject(APerfRec.Clone));
      ReplaceStudioJSON(LJDir + PathDelim + 'result.json', LResO);
      LEvO := TJSONObject.Create;
      try
        LEvO.Add('format', StudioJobFormat);
        LEvO.Add('job_id', AJobId);
        LEvO.Add('event_revision', 1);
        LEvO.Add('request_sha256', LReqHash);
        LEvO.Add('status', 'completed');
        LEvO.Add('results', TJSONObject(LResO.Clone));
        ReplaceStudioJSON(LJDir + PathDelim + '00000001.event.json', LEvO);
      finally
        LEvO.Free;
      end;
    finally
      LResO.Free;
    end;
  end;

begin
  WriteLn('  [R8-02/R8-06] Pure-Pascal listening manifest builder, verifier & lofi-sparse substitution negative control...');
  LManRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'pythian_r802_' + IntToStr(GetTickCount64);
  LManCat := LManRoot + PathDelim + 'cat';
  LManPkg := LManRoot + PathDelim + 'pkg';
  LAssetDir := ListeningAssetDirectory(LManCat);
  LStyleDir := IncludeTrailingPathDelimiter(LAssetDir) + 'styles';
  ForceDirectories(LManPkg + PathDelim + '01-songs');
  ForceDirectories(LManPkg + PathDelim + '02-reference-and-stems');

  LMastA := WriteFakeAsset(LAssetDir, 'WAV-MASTER-TAKE-A-2026', '.wav');
  LMastB := WriteFakeAsset(LAssetDir, 'WAV-MASTER-TAKE-B-2027', '.wav');
  LMastLofi := WriteFakeAsset(LAssetDir, 'WAV-MASTER-LOFI-OLD', '.wav');
  LScA := WriteFakeAsset(LStyleDir, 'PYSG-A', '.pysg');
  LScB := WriteFakeAsset(LStyleDir, 'PYSG-B', '.pysg');
  LScLofi := WriteFakeAsset(LStyleDir, 'PYSG-LOFI', '.pysg');
  LRefSha := WriteFakeAsset(LAssetDir, 'WAV-REF-EXCERPT-30S', '.wav');

  LRecA := nil; LRecB := nil; LRecLofi := nil;
  try
    LDecW := TStudioDecisionWriter.Create(LManCat, 'cw-2026', 'perf');
    try
      LCh := Default(TMusicDecisionChunk);
      LCh.Version := MusicDecisionVersion; LCh.FirstCell := 0; LCh.StartFrame := 0;
      SetLength(LCh.Previous, 6); SetLength(LCh.Cells, 1); LCh.Cells[0].FrameCount := 14400; SetLength(LCh.Cells[0].Parts, 6);
      LDecW.Append(LCh);
      LRecA := LDecW.Finish(1, 14400);
      LPerfA := LRecA.Strings['sha256'];
    finally LDecW.Free; end;
    LDecW := TStudioDecisionWriter.Create(LManCat, 'cw-2027', 'perf');
    try
      LCh := Default(TMusicDecisionChunk);
      LCh.Version := MusicDecisionVersion; LCh.FirstCell := 0; LCh.StartFrame := 0;
      SetLength(LCh.Previous, 6); SetLength(LCh.Cells, 1); LCh.Cells[0].FrameCount := 14401; SetLength(LCh.Cells[0].Parts, 6);
      LDecW.Append(LCh);
      LRecB := LDecW.Finish(1, 14401);
      LPerfB := LRecB.Strings['sha256'];
    finally LDecW.Free; end;
    LDecW := TStudioDecisionWriter.Create(LManCat, 'lofi-old', 'perf');
    try
      LCh := Default(TMusicDecisionChunk);
      LCh.Version := MusicDecisionVersion; LCh.FirstCell := 0; LCh.StartFrame := 0;
      SetLength(LCh.Previous, 6); SetLength(LCh.Cells, 1); LCh.Cells[0].FrameCount := 14402; SetLength(LCh.Cells[0].Parts, 6);
      LDecW.Append(LCh);
      LRecLofi := LDecW.Finish(1, 14402);
      LPerfLofi := LRecLofi.Strings['sha256'];
    finally LDecW.Free; end;

    LStemSha := WriteFakeAsset(LAssetDir, 'STEM-A', '.wav');
    WriteFakeJob(LManCat, 'cw-2026', '46effba500000000000000000000000000000000000000000000000000000001',
      LScA, LMastA, LRecA, LRefSha, 'src-cw', 2026, 203424000,
      [LStemSha, LStemSha, LStemSha, LStemSha, LStemSha, LStemSha]);
    LStemSha := WriteFakeAsset(LAssetDir, 'STEM-B', '.wav');
    WriteFakeJob(LManCat, 'cw-2027', '46effba500000000000000000000000000000000000000000000000000000001',
      LScB, LMastB, LRecB, LRefSha, 'src-cw', 2027, 203424000,
      [LStemSha, LStemSha, LStemSha, LStemSha, LStemSha, LStemSha]);
    LStemSha := WriteFakeAsset(LAssetDir, 'STEM-LOFI', '.wav');
    WriteFakeJob(LManCat, 'lofi-old', 'bdfe069400000000000000000000000000000000000000000000000000000002',
      LScLofi, LMastLofi, LRecLofi, LRefSha, 'src-lofi', 2026, 2880000,
      [LStemSha, LStemSha, LStemSha, LStemSha, LStemSha, LStemSha]);
  finally
    LRecLofi.Free; LRecB.Free; LRecA.Free;
  end;

  LExpA := WriteFakeAsset(LManPkg + PathDelim + '01-songs', 'EXPORT-TAKE-A', '.tmp');
  RenameFile(LManPkg + PathDelim + '01-songs' + PathDelim + LExpA + '.tmp',
             LManPkg + PathDelim + '01-songs' + PathDelim + 'Take-A.wav');
  LExpB := WriteFakeAsset(LManPkg + PathDelim + '01-songs', 'EXPORT-TAKE-B', '.tmp');
  RenameFile(LManPkg + PathDelim + '01-songs' + PathDelim + LExpB + '.tmp',
             LManPkg + PathDelim + '01-songs' + PathDelim + 'Take-B.wav');
  LExcerptPath := LManPkg + PathDelim + '02-reference-and-stems' + PathDelim + 'source-reference-clip.wav';
  with TFileStream.Create(LExcerptPath, fmCreate) do
  try WriteBuffer(RawByteString('WAV-REF-EXCERPT-30S')[1], 19); finally Free; end;

  LLoudPath := LManPkg + PathDelim + '01-songs' + PathDelim + 'loudness-receipt.json';
  LLoudObj := ParseObj(Format(
    '{"format":"pythian.audition.loudness_receipt.v1","within_tolerance":true,"files":[' +
    '{"file":"Take-A.wav","in_rms_db":-12.1,"gain_db":-3.9,"out_rms_db":-16.0,"out_peak_db":-4.9,"out_sha256":"%s"},' +
    '{"file":"Take-B.wav","in_rms_db":-12.2,"gain_db":-3.8,"out_rms_db":-16.0,"out_peak_db":-4.8,"out_sha256":"%s"}]}',
    [LExpA, LExpB]));
  try ReplaceStudioJSON(LLoudPath, LLoudObj); finally LLoudObj.Free; end;

  SetLength(LSpecs, 2);
  LSpecs[0].LabelName := 'Take-A'; LSpecs[0].JobId := 'cw-2026'; LSpecs[0].ExportFile := 'Take-A.wav';
  LSpecs[1].LabelName := 'Take-B'; LSpecs[1].JobId := 'cw-2027'; LSpecs[1].ExportFile := 'Take-B.wav';

  LManObj := BuildListeningPackageManifest(LManCat, LManPkg, LLoudPath,
    '02-reference-and-stems/source-reference-clip.wav', 'test/manifest',
    '1111111', '2222222', '3333333', LSpecs);
  try
    LManRep := VerifyListeningPackageManifest(LManObj, LManCat, LManPkg, LLoudPath);
    Check(LManRep.Valid and (LManRep.FailedCount = 0),
      'R8-02/R8-06: built manifest passes full cryptographic verification (source, seed, model, master, journal, 6 stems, loudness, excerpt)');

    { Negative control (exact R8-02 defect): substitute old lo-fi hashes into Take-B while keeping label Take-B & seed 2027 }
    LBadMan := TJSONObject(LManObj.Clone);
    try
      LBadMan.Arrays['takes'].Objects[1].Strings['model_sha256'] := 'bdfe069400000000000000000000000000000000000000000000000000000002';
      LBadMan.Arrays['takes'].Objects[1].Strings['master_wav_sha256'] := LMastLofi;
      LBadMan.Arrays['takes'].Objects[1].Strings['performed_decisions_sha256'] := LPerfLofi;
      LManRep := VerifyListeningPackageManifest(LBadMan, LManCat, LManPkg, LLoudPath);
      Check((not LManRep.Valid) and (LManRep.FailedCount >= 3),
        Format('R8-02 negative control: substituting old lo-fi receipt into Take-B fails verification (%d failures)', [LManRep.FailedCount]));
    finally
      LBadMan.Free;
    end;

    { Negative control 2: tamper exported level-matched WAV against loudness-receipt.json }
    LBadMan := TJSONObject(LManObj.Clone);
    try
      LBadMan.Arrays['takes'].Objects[0].Objects['level_matched_export'].Strings['wav_sha256'] :=
        'deadbeef00000000000000000000000000000000000000000000000000000000';
      LManRep := VerifyListeningPackageManifest(LBadMan, LManCat, LManPkg, LLoudPath);
      Check(not LManRep.Valid, 'R8-02 negative control: mismatched level-matched export fails loudness verification');
    finally
      LBadMan.Free;
    end;
  finally
    LManObj.Free;
  end;
end;

procedure TestR805StyleCandidateProvenanceVsMusicalDiff;
var
  LDef1, LDef2, LDef3: TSemanticStyleDefinition;
  LS1, LS2, LS3: TSemanticStyle;
  LB1, LB2, LB3: TAudioBytes;
  LDiffProv, LDiffMus: TStyleCandidateDiffReport;
  LRoot, LStyleDir, LP1, LP2, LP3: String;
  LReq0, LReq1, LRes0, LRes1, LRes2, LStr0, LStr1: TJSONObject;
  LCompProv, LCompMus: TStylePairComparison;

  function MakeBytes(const AStr: String): TAudioBytes;
  var
    LRaw: RawByteString;
  begin
    LRaw := UTF8Encode(AStr);
    SetLength(Result, Length(LRaw));
    if Length(LRaw) > 0 then Move(LRaw[1], Result[0], Length(LRaw));
  end;

  function MakeFixtureDef(const ADiscRev: Integer; const AClipId: String;
    const AMusicalWeight: Integer): TSemanticStyleDefinition;
  var
    LSamples: TWfcSequenceSamples;
    LModel: TWfcSequenceModel;
    I: Integer;
  begin
    Result := Default(TSemanticStyleDefinition);
    SetLength(Result.Providers, 1);
    Result.Providers[0] := Default(TSemanticProvider);
    Result.Providers[0].Contract.Name := 'tempo';
    Result.Providers[0].Contract.Vocabulary := spvTempo;
    Result.Providers[0].Contract.MusicalDomain := 'r8-05-fixture';
    Result.Providers[0].Contract.TicksPerQuarter := 480;
    Result.Providers[0].Contract.Scope := MakeLayerScope(2, wseWhole);
    Result.Providers[0].Contract.TimeGrid := MakeLayerTimeGrid(0, 240);
    Result.Providers[0].Contract.UnknownPolicy := ProviderUnknownPolicy(spvTempo);
    Result.Providers[0].ExtractionPolicy := 'r8-05-synthetic';

    SetLength(Result.Sources, 1);
    Result.Sources[0] := Default(TSemanticSource);
    Result.Sources[0].Sha256 := StringOfChar('a', 64);
    Result.Sources[0].GroupId := 'r8-05-group';
    Result.Sources[0].Split := ssTraining;
    Result.Sources[0].Exposure := [seTraining, seVocabulary];
    Result.Sources[0].SampleRate := 48000;
    Result.Sources[0].FrameCount := 48000;
    Result.Sources[0].ExternalRequirement := 'r8-05';
    Result.Sources[0].OriginSha256 := Result.Sources[0].Sha256;
    Result.Sources[0].OriginMetadataIdentity := StudioTextHash('disc:' + IntToStr(ADiscRev));
    Result.Sources[0].OriginSampleRate := 48000;
    Result.Sources[0].OriginFrameCount := 48000;
    Result.Sources[0].OriginEndFrame := 48000;
    Result.Sources[0].PreparationEvidence := MakeBytes(Format(
      '{"clip_receipt":{"clip_id":"%s","recipe":{"discovery_revision":%d}}}', [AClipId, ADiscRev]));
    Result.Sources[0].PreparationSha256 := SemanticPreparationIdentity(Result.Sources[0]);

    SetLength(Result.Runs, 2);
    for I := 0 to 1 do
    begin
      Result.Runs[I].Identity := 'run-' + IntToStr(I);
      Result.Runs[I].SourceIndex := 0;
      Result.Runs[I].StartFrame := I * 24000;
      Result.Runs[I].EndFrame := (I + 1) * 24000;
      Result.Runs[I].TicksPerQuarter := 480;
      Result.Runs[I].TempoChanges := [MakeTempoChange(0, 500000)];
      SetLength(Result.Runs[I].TimeGrids, 1);
      Result.Runs[I].TimeGrids[0] := MakeLayerTimeGrid(0, 240);
      SetLength(Result.Runs[I].Weights, 1);
      if I = 0 then Result.Runs[I].Weights[0] := AMusicalWeight
      else Result.Runs[I].Weights[0] := 1;
      SetLength(Result.Runs[I].Tokens, 1);
      if I = 0 then
        Result.Runs[I].Tokens[0] := [TempoContextToken(500000), TempoContextToken(500000)]
      else
        Result.Runs[I].Tokens[0] := [TempoContextToken(600000), TempoContextToken(600000)];
    end;
    SetLength(LSamples, AMusicalWeight + 1);
    for I := 0 to AMusicalWeight - 1 do
      LSamples[I] := MakeWfcSequenceSample(Result.Runs[0].Tokens[0]);
    LSamples[AMusicalWeight] := MakeWfcSequenceSample(Result.Runs[1].Tokens[0]);
    LModel := LearnSequenceModelCorpus(LSamples, 1);
    try
      Result.Providers[0].ModelText := EncodeWfcSequenceText(LModel);
      Result.Providers[0].VocabularySha256 := SemanticVocabularyIdentity(
        Result.Providers[0].ModelText, Result.Providers[0].Contract);
    finally
      LModel.Free;
    end;
  end;

  procedure WriteBytes(const APath: String; const ABytes: TAudioBytes);
  var
    LFs: TFileStream;
  begin
    ForceDirectories(ExtractFileDir(APath));
    LFs := TFileStream.Create(APath, fmCreate);
    try
      if Length(ABytes) > 0 then LFs.WriteBuffer(ABytes[0], Length(ABytes));
    finally
      LFs.Free;
    end;
  end;

begin
  WriteLn('  [R8-05] .pysg musical-payload vs provenance-only diff + real musical edit negative control...');
  LDef1 := MakeFixtureDef(1, '89e05f6e00000000000000000000000000000000000000000000000000000001', 1);
  LDef2 := MakeFixtureDef(5, 'dc7ed22800000000000000000000000000000000000000000000000000000005', 1);
  LDef3 := MakeFixtureDef(1, '89e05f6e00000000000000000000000000000000000000000000000000000001', 3);

  LS1 := nil; LS2 := nil; LS3 := nil;
  try
    LS1 := TSemanticStyle.CreateSource(LDef1);
    LS2 := TSemanticStyle.CreateSource(LDef2);
    LS3 := TSemanticStyle.CreateSource(LDef3);
    LB1 := LS1.Encode;
    LB2 := LS2.Encode;
    LB3 := LS3.Encode;

    LDiffProv := CompareStyleCandidateBytes(LB1, LB2, 'disc1', 'disc5');
    Check(LDiffProv.Valid and (not LDiffProv.RawEqual) and LDiffProv.MusicalPayloadEqual and
          (LDiffProv.DiffScope = 'provenance_only') and
          (Pos('discovery_revision: 1 vs 5', LDiffProv.ProvenanceDiffs) > 0),
      'R8-05: discovery_revision-only .pysg diff preserves raw hashes, proves identical musical payload, names discovery_revision');

    LDiffMus := CompareStyleCandidateBytes(LB1, LB3, 'w1', 'w3');
    Check(LDiffMus.Valid and (not LDiffMus.RawEqual) and (not LDiffMus.MusicalPayloadEqual) and
          (LDiffMus.DiffScope = 'musical_payload'),
      'R8-05 negative control: real musical weight change is classified as musical_payload');

    { Verify CompareStudioStyleTakeDirs integrates both outcomes cleanly }
    LRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'pythian_r805_' + IntToStr(GetTickCount64);
    LStyleDir := IncludeTrailingPathDelimiter(ListeningAssetDirectory(LRoot)) + 'styles';
    LP1 := LStyleDir + PathDelim + LDiffProv.LeftRawSha256 + '.pysg';
    LP2 := LStyleDir + PathDelim + LDiffProv.RightRawSha256 + '.pysg';
    LP3 := LStyleDir + PathDelim + LDiffMus.RightRawSha256 + '.pysg';
    WriteBytes(LP1, LB1);
    WriteBytes(LP2, LB2);
    WriteBytes(LP3, LB3);

    LReq0 := MakeBaseRequest('e0', 'p0', '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}');
    LReq1 := MakeBaseRequest('e1', 'p1', '{"evolution_steps":1,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}');
    LRes0 := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'p0', 'w0', 0);
    LRes1 := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'p1', 'w1', 1);
    LRes2 := MakeBaseResult('1111111111111111111111111111111111111111111111111111111111111111', 'p2', 'w2', 1);
    LStr0 := MakeBaseStream(True);
    LStr1 := MakeBaseStream(True);
    try
      LRes0.Objects['style_candidate'].Strings['sha256'] := LDiffProv.LeftRawSha256;
      LRes1.Objects['style_candidate'].Strings['sha256'] := LDiffProv.RightRawSha256;
      LRes2.Objects['style_candidate'].Strings['sha256'] := LDiffMus.RightRawSha256;

      ForceDirectories(StudioJobDirectory(LRoot, 'e0'));
      ForceDirectories(StudioJobDirectory(LRoot, 'e1-prov'));
      ForceDirectories(StudioJobDirectory(LRoot, 'e1-mus'));
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e0') + PathDelim + 'request.json', LReq0);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e0') + PathDelim + 'result.json', LRes0);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e0') + PathDelim + 'instrumental-stream-completed.json', LStr0);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-prov') + PathDelim + 'request.json', LReq1);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-prov') + PathDelim + 'result.json', LRes1);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-prov') + PathDelim + 'instrumental-stream-completed.json', LStr1);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-mus') + PathDelim + 'request.json', LReq1);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-mus') + PathDelim + 'result.json', LRes2);
      ReplaceStudioJSON(StudioJobDirectory(LRoot, 'e1-mus') + PathDelim + 'instrumental-stream-completed.json', LStr1);

      LCompProv := CompareStudioStyleTakeDirs(LRoot, 'e0', LRoot, 'e1-prov', 'evolution');
      Check(LCompProv.Valid and LCompProv.IsCleanTreatmentPair and (LCompProv.ConfoundCount = 0),
        'R8-05: CompareStudioStyleTakeDirs resolves provenance-only .pysg diff cleanly while preserving raw hashes');

      LCompMus := CompareStudioStyleTakeDirs(LRoot, 'e0', LRoot, 'e1-mus', 'evolution');
      Check(LCompMus.Valid and (not LCompMus.IsCleanTreatmentPair) and (LCompMus.ConfoundCount >= 2),
        'R8-05 negative control: CompareStudioStyleTakeDirs flags real musical .pysg change as hard confound');
    finally
      LStr1.Free; LStr0.Free; LRes2.Free; LRes1.Free; LRes0.Free; LReq1.Free; LReq0.Free;
    end;
  finally
    LS3.Free; LS2.Free; LS1.Free;
  end;
end;

procedure RunSuite;
var
  LLReq, LRReq, LLRes, LRRes, LLStr, LRStr, LJson: TJSONObject;
  LComp: TStylePairComparison;
  LOnset: TJournalRevisionOnsetComparison;
  LMS1, LMS2, LMS3, LMS4: TMemoryStream;
  LRoot, LDirA, LDirB, LH1, LH2, LH3, LH4: String;
  LTrace: TGrooveTraceReport;
  LTraceRoot, LTraceJobDir, LTraceText: String;
  LDecW: TStudioDecisionWriter;
  LCh: TMusicDecisionChunk;
  LLogRec, LPerfRec, LTraceRes, LTraceEv: TJSONObject;
  CI, PI: Integer;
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

  { 10. Actual bar clocks & actual voice routes confound detection despite identical saved settings! }
  LLReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"rig-a","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_source":{"id":"style-x","kind":"saved","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",' +
    '"settings":{"tempo_bpm":100,"tonic":0,"cells":16,"instruments":["analog-bass","moving-pad","glass-pad"],"levels":[100,100,100,100,100,100]}},' +
    '"multi_graph":{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LRReq := ParseObj(
    '{"format":"pythian.studio.job.write.v1","job_id":"rig-b","kind":"instrumental_style",' +
    '"duration_ms":60000,"seeds":[2026],' +
    '"style_source":{"id":"style-x","kind":"saved","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",' +
    '"settings":{"tempo_bpm":100,"tonic":0,"cells":16,"instruments":["analog-bass","moving-pad","glass-pad"],"levels":[100,100,100,100,100,100]}},' +
    '"multi_graph":{"evolution_steps":1,"physical_strings":false,"physical_drums":"off","physical_quality":"studio"}}');
  LLRes := MakeBaseResult('aaaa', 'pA', 'wA', 0, False, 'studio', 'analog_808');
  LRRes := MakeBaseResult('aaaa', 'pB', 'wB', 1, False, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LLRes.Delete('production_graph');
    LLRes.Add('production_graph', ParseObj(
      '{"seed":111,"bars":[' +
      '{"bar":0,"bar_bpm":98,"tempo_scale_start":0.977,"tempo_scale_end":0.977,"orch_bass":"analog-bass","orch_harmony":"choir-aah","orch_lead":"choir-aah","perc_kit":"analog_808","aux_perc":"none"},' +
      '{"bar":1,"bar_bpm":95,"tempo_scale_start":0.950,"tempo_scale_end":0.950,"orch_bass":"analog-bass","orch_harmony":"choir-aah","orch_lead":"choir-aah","perc_kit":"analog_808","aux_perc":"none"}]}'));
    LRRes.Delete('production_graph');
    LRRes.Add('production_graph', ParseObj(
      '{"seed":111,"bars":[' +
      '{"bar":0,"bar_bpm":100,"tempo_scale_start":1.000,"tempo_scale_end":1.000,"orch_bass":"analog-bass","orch_harmony":"crunch-guitar","orch_lead":"crunch-guitar","perc_kit":"live_rock","aux_perc":"none"},' +
      '{"bar":1,"bar_bpm":100,"tempo_scale_start":1.000,"tempo_scale_end":1.000,"orch_bass":"analog-bass","orch_harmony":"crunch-guitar","orch_lead":"crunch-guitar","perc_kit":"live_rock","aux_perc":"none"}]}'));
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check((not LComp.IsCleanTreatmentPair) and (LComp.EffectiveConfoundCount >= 2),
      'Identical saved settings with differing actual bar_clocks and voice_routes flagged as effective confounds');
    { Matching flat bar clocks and locked voice routes pass cleanly }
    LRRes.Delete('production_graph');
    LRRes.Add('production_graph', TJSONObject(LLRes.Objects['production_graph'].Clone));
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check(LComp.IsCleanTreatmentPair and (LComp.ConfoundCount = 0) and (LComp.EffectiveConfoundCount = 0),
      'Identical actual bar_clocks and actual_voice_routes verify clean fixed-rig parity');
    { Fourth-review B3: Symmetric omission of production_graph.bars MUST withhold clean fixed-rig verdict }
    LLRes.Delete('production_graph');
    LLRes.Add('production_graph', ParseObj('{"seed":111}'));
    LRRes.Delete('production_graph');
    LRRes.Add('production_graph', ParseObj('{"seed":111}'));
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check((not LComp.IsCleanTreatmentPair) and (LComp.UnknownDefaultCount >= 2) and (LComp.ConfoundCount = 0),
      'Symmetric omission of production_graph.bars marks effective clock/route parity unknown (not clean)');
    (* Symmetric malformed [{}] bars MUST also withhold clean fixed-rig verdict *)
    LLRes.Delete('production_graph');
    LLRes.Add('production_graph', ParseObj('{"seed":111,"bars":[{}]}'));
    LRRes.Delete('production_graph');
    LRRes.Add('production_graph', ParseObj('{"seed":111,"bars":[{}]}'));
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check((not LComp.IsCleanTreatmentPair) and (LComp.UnknownDefaultCount >= 2) and (LComp.ConfoundCount = 0),
      'Symmetric malformed [{}] production_graph.bars marks effective clock/route parity unknown (not clean)');
    { Partial malformed second bar also withholds clean fixed-rig verdict }
    LLRes.Delete('production_graph');
    LLRes.Add('production_graph', ParseObj(
      '{"seed":111,"bars":[' +
      '{"bar":0,"bar_bpm":100,"tempo_scale_start":1.0,"tempo_scale_end":1.0,"orch_bass":"analog-bass","orch_harmony":"choir-aah","orch_lead":"choir-aah","perc_kit":"analog_808","aux_perc":"none"},' +
      '{"bar":1,"bar_bpm":100}]}'));
    LRRes.Delete('production_graph');
    LRRes.Add('production_graph', TJSONObject(LLRes.Objects['production_graph'].Clone));
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr);
    Check((not LComp.IsCleanTreatmentPair) and (LComp.UnknownDefaultCount >= 2),
      'Incomplete bar fields in production_graph.bars withhold verified fixed-rig parity');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 9. Fifth-Review --treatment bridge & --treatment seed clean pair isolation }
  LLReq := MakeBaseRequest('job-br-off', 'proj-b',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"disable_relationship_bridge":true}}', False, 2026);
  LRReq := MakeBaseRequest('job-br-on', 'proj-b',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"disable_relationship_bridge":false}}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLRes.Add('relationship_bridge_enabled', False);
  LRRes.Add('relationship_bridge_enabled', True);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'bridge');
    Check(LComp.IsCleanTreatmentPair and (LComp.TreatmentName = 'relationship_bridge') and
          (LComp.TreatmentDiffCount = 2) and (LComp.ConfoundCount = 0) and (LComp.UnknownDefaultCount = 0),
      'Fifth-review --treatment bridge isolates symmetric directions + effective bridge state cleanly');
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'evolution');
    Check((not LComp.IsCleanTreatmentPair) and (LComp.ConfoundCount >= 2),
      'Default evolution treatment still flags bridge toggle as a non-treatment control confound');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  LLReq := MakeBaseRequest('job-seed-a', 'proj-s',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False, 2026);
  LRReq := MakeBaseRequest('job-seed-b', 'proj-s',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False, 2034);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'seed');
    Check(LComp.IsCleanTreatmentPair and (LComp.TreatmentName = 'seed') and
          (LComp.TreatmentDiffCount = 1) and (LComp.ConfoundCount = 0) and (LComp.UnknownDefaultCount = 0),
      'Fifth-review --treatment seed isolates requested.seeds cleanly when fixed rig matches');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 10. Sixth-Review Finding 7 negative controls for --treatment bridge }
  { 10a: Both bridges ON, only directions.replies changes ('auto' -> 'through') -> CONFOUNDED! }
  LLReq := MakeBaseRequest('job-br-neg1-a', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"replies":"auto","disable_relationship_bridge":false}}', False, 2026);
  LRReq := MakeBaseRequest('job-br-neg1-b', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"replies":"through","disable_relationship_bridge":false}}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLRes.Add('relationship_bridge_enabled', True);
  LRRes.Add('relationship_bridge_enabled', True);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'bridge');
    Check((not LComp.IsCleanTreatmentPair) and (LComp.TreatmentDiffCount = 0) and (LComp.ConfoundCount >= 1),
      'Finding 7 neg1: Changing only directions.replies while both bridges stay ON is confounded (not clean bridge pair)');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 10b: Real bridge toggle PLUS unrelated directions.replies change -> CONFOUNDED! }
  LLReq := MakeBaseRequest('job-br-neg2-a', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"replies":"auto","disable_relationship_bridge":false}}', False, 2026);
  LRReq := MakeBaseRequest('job-br-neg2-b', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"version":1,"opening":false,"replies":"through","disable_relationship_bridge":true}}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLRes.Add('relationship_bridge_enabled', True);
  LRRes.Add('relationship_bridge_enabled', False);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'bridge');
    Check((not LComp.IsCleanTreatmentPair) and (LComp.ConfoundCount >= 1),
      'Finding 7 neg2: Real bridge toggle plus unrelated directions.replies mutation is flagged as confounded');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 10c: Requested bridge switch toggled, BUT effective bridge state stayed identical -> NOT CLEAN! }
  LLReq := MakeBaseRequest('job-br-neg3-a', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"disable_relationship_bridge":false}}', False, 2026);
  LRReq := MakeBaseRequest('job-br-neg3-b', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"disable_relationship_bridge":true}}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLRes.Add('relationship_bridge_enabled', True);
  LRRes.Add('relationship_bridge_enabled', True);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'bridge');
    Check(not LComp.IsCleanTreatmentPair,
      'Finding 7 neg3: Bridge pair where effective.relationship_bridge_enabled did not change is not clean');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 10d: Omitted directions (default bridge ON) vs disable_relationship_bridge=true (no extra keys) -> CLEAN! }
  LLReq := MakeBaseRequest('job-br-pos-a', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False, 2026);
  LRReq := MakeBaseRequest('job-br-pos-b', 'proj-b7',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio","directions":{"disable_relationship_bridge":true}}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, True, 'studio', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, True, 'studio', 'analog_808');
  LLRes.Add('relationship_bridge_enabled', True);
  LRRes.Add('relationship_bridge_enabled', False);
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'bridge');
    Check(LComp.IsCleanTreatmentPair and (LComp.TreatmentDiffCount = 2) and (LComp.ConfoundCount = 0),
      'Finding 7 pos: Omitted directions vs disable_relationship_bridge=true with matching other={} is clean');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 11. Phase A4: revision & physical treatment modes + deliberate effective mismatches }
  LLReq := MakeBaseRequest('job-rev-a', 'proj-rev',
    '{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"draft"}', False, 2026);
  LRReq := MakeBaseRequest('job-rev-b', 'proj-rev',
    '{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"draft"}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, False, 'draft', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH4, LH4, 0, False, 'draft', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check(LComp.IsCleanTreatmentPair and LComp.ControlsMatch and LComp.EffectiveControlsMatch and
          (LComp.ConfoundCount = 0) and (LComp.ResultDiffCount >= 2),
      'A4 revision mode: identical requested & effective controls with result diff reports clean revision pair');

    { Mutate effective kit ONLY }
    LRRes.Objects['production_graph'].Arrays['bars'].Objects[0].Strings['perc_kit'] := 'live_rock';
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.percussion_kit');
    LRRes.Objects['production_graph'].Arrays['bars'].Objects[0].Strings['perc_kit'] := 'analog_808';

    { Mutate effective instrument ONLY }
    LRRes.Objects['settings'].Arrays['instruments'].Strings[0] := 'picked-rock-bass';
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.instruments');
    LRRes.Objects['settings'].Arrays['instruments'].Strings[0] := 'analog-bass';

    { Mutate effective tempo ONLY }
    LRRes.Objects['settings'].Integers['tempo_bpm'] := 112;
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.tempo_bpm');
    LRRes.Objects['settings'].Integers['tempo_bpm'] := 100;

    { Mutate effective source span ONLY }
    LRRes.Arrays['sources'].Objects[0].Int64s['end_frame'] := 1920000;
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.source_identity');
    LRRes.Arrays['sources'].Objects[0].Int64s['end_frame'] := 1440000;

    { Mutate effective model hash ONLY }
    LRRes.Strings['model_sha256'] := LH4;
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.model_sha256');
    LRRes.Strings['model_sha256'] := LH1;

    { Mutate effective physical rendering ONLY }
    LRRes.Objects['physical_modeling'].Booleans['enabled'] := True;
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'revision');
    Check((not LComp.EffectiveControlsMatch) and (LComp.EffectiveConfoundCount >= 1),
      'A4 effective mismatch: detects changed effective.physical_strings');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 11b: Clean physical treatment pair (only physical flags differ) }
  LLReq := MakeBaseRequest('job-phys-off', 'proj-phys',
    '{"evolution_steps":0,"physical_strings":false,"physical_drums":"off","physical_quality":"draft"}', False, 2026);
  LRReq := MakeBaseRequest('job-phys-on', 'proj-phys',
    '{"evolution_steps":0,"physical_strings":true,"physical_drums":"on","physical_quality":"studio"}', False, 2026);
  LLRes := MakeBaseResult(LH1, LH2, LH3, 0, False, 'draft', 'analog_808');
  LRRes := MakeBaseResult(LH1, LH2, LH4, 0, True, 'studio', 'analog_808');
  LLStr := MakeBaseStream(True);
  LRStr := MakeBaseStream(True);
  try
    LComp := CompareStudioStyleTakeJSON(LLReq, LLRes, LLStr, LRReq, LRRes, LRStr, 'physical');
    Check(LComp.IsCleanTreatmentPair and (LComp.TreatmentDiffCount = 6) and (LComp.ConfoundCount = 0),
      'A4 physical mode: isolated physical_strings+drums+quality toggle reports clean physical pair');
  finally
    LRStr.Free; LLStr.Free; LRRes.Free; LLRes.Free; LRReq.Free; LLReq.Free;
  end;

  { 12. Phase A5: Logical-vs-performed journal onset correspondence helper }
  LMS1 := TMemoryStream.Create;
  LMS2 := TMemoryStream.Create;
  LMS3 := TMemoryStream.Create;
  LMS4 := TMemoryStream.Create;
  try
    { Identical logical plan (6 snares, 6 bass); Left keeps 5 snares / 6 bass, Right drops to 2 snares / adds 10 bass }
    WriteSyntheticDecisionStream(LMS1, [2, 6, 10, 14, 18, 50], [0, 4, 8, 12, 16, 48]);
    WriteSyntheticDecisionStream(LMS2, [2, 6, 10, 14, 50], [0, 4, 8, 12, 16, 48]);
    WriteSyntheticDecisionStream(LMS3, [2, 6, 10, 14, 18, 50], [0, 4, 8, 12, 16, 48]);
    WriteSyntheticDecisionStream(LMS4, [10, 50], [0, 2, 4, 6, 8, 10, 12, 14, 16, 48]);
    LOnset := CompareDecisionJournalStreams(LMS1, LMS2, LMS3, LMS4, 'main-sim', 'branch-sim', 48000, 14.0, 50.0);
    Check(LOnset.Valid and
          (LOnset.Parts[4].LeftPlanWhole = 6) and (LOnset.Parts[4].RightPlanWhole = 6) and
          (LOnset.Parts[4].LeftPlayedWhole = 5) and (LOnset.Parts[4].RightPlayedWhole = 2) and
          (LOnset.Parts[4].LeftPlayedWindow = 4) and (LOnset.Parts[4].RightPlayedWindow = 1) and
          (LOnset.Parts[0].LeftPlayedWhole = 6) and (LOnset.Parts[0].RightPlayedWhole = 10) and
          (LOnset.Parts[4].LeftVsRightPlayedMatched = 2),
      'A5 journal onset probe detects dropped snares and extra bass on identical logical plans');
    LJson := EncodeJournalOnsetComparisonJSON(LOnset);
    try
      Check((LJson.Get('format', '') = 'pythian.studio.journal.onsets.v1') and
            (Pos('Snare plan 6->6 | played 5->2', FormatJournalOnsetComparisonText(LOnset)) > 0),
        'A5 journal onset probe encodes canonical JSON and readable text summary');
    finally
      LJson.Free;
    end;
  finally
    LMS4.Free; LMS3.Free; LMS2.Free; LMS1.Free;
  end;

  { 13. Phase C1: Groove event-provenance tracer (retained, displaced, suppressed, substituted, introduced + pocket override) }
  LTraceRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'pythian-groove-trace-' + IntToStr(GetTickCount64);
  ForceDirectories(LTraceRoot);
  LTraceJobDir := StudioJobDirectory(LTraceRoot, 'gt-job-1');
  ForceDirectories(LTraceJobDir);
  LLogRec := nil;
  LPerfRec := nil;
  LTraceRes := nil;
  LTraceEv := nil;
  try
    { Write logical journal: 1 bar = 8 cells x 14400 frames = 115200 frames (100 BPM) }
    LDecW := TStudioDecisionWriter.Create(LTraceRoot, 'gt-job-1', 'log');
    try
      LCh := Default(TMusicDecisionChunk);
      LCh.Version := MusicDecisionVersion;
      LCh.FirstCell := 0;
      LCh.StartFrame := 0;
      SetLength(LCh.Previous, 6);
      for PI := 0 to 5 do LCh.Previous[PI].Action := caRest;
      SetLength(LCh.Cells, 8);
      for CI := 0 to 7 do
      begin
        LCh.Cells[CI].FrameCount := 14400;
        SetLength(LCh.Cells[CI].Parts, 6);
        for PI := 0 to 5 do LCh.Cells[CI].Parts[PI].Action := caRest;
        if CI in [0, 4] then
        begin
          LCh.Cells[CI].Parts[0].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[0].Tones, 1);
          LCh.Cells[CI].Parts[0].Tones[0].Pitch := 36;
          LCh.Cells[CI].Parts[0].Tones[0].Velocity := 100;
        end;
        if CI in [0, 4] then
        begin
          LCh.Cells[CI].Parts[3].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[3].Tones, 1);
          LCh.Cells[CI].Parts[3].Tones[0].Pitch := 36;
          LCh.Cells[CI].Parts[3].Tones[0].Velocity := 110;
        end;
        if CI in [2, 6] then
        begin
          LCh.Cells[CI].Parts[4].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[4].Tones, 1);
          LCh.Cells[CI].Parts[4].Tones[0].Pitch := 38;
          LCh.Cells[CI].Parts[4].Tones[0].Velocity := 105;
        end;
        if CI in [0, 4] then
        begin
          LCh.Cells[CI].Parts[5].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[5].Tones, 1);
          LCh.Cells[CI].Parts[5].Tones[0].Pitch := 42;
          LCh.Cells[CI].Parts[5].Tones[0].Velocity := 90;
        end;
      end;
      LDecW.Append(LCh);
      LLogRec := LDecW.Finish(8, 8 * 14400);
    finally
      LDecW.Free;
    end;

    { Write performed journal: Bass retained(0,4)+introduced(1), Kick retained(0)+displaced(4->5),
      Snare suppressed(2)+substituted-by-hat(6), Hat retained(0,4,6) }
    LDecW := TStudioDecisionWriter.Create(LTraceRoot, 'gt-job-1', 'perf');
    try
      LCh := Default(TMusicDecisionChunk);
      LCh.Version := MusicDecisionVersion;
      LCh.FirstCell := 0;
      LCh.StartFrame := 0;
      SetLength(LCh.Previous, 6);
      for PI := 0 to 5 do LCh.Previous[PI].Action := caRest;
      SetLength(LCh.Cells, 8);
      for CI := 0 to 7 do
      begin
        LCh.Cells[CI].FrameCount := 14400;
        SetLength(LCh.Cells[CI].Parts, 6);
        for PI := 0 to 5 do LCh.Cells[CI].Parts[PI].Action := caRest;
        if CI in [0, 1, 4] then
        begin
          LCh.Cells[CI].Parts[0].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[0].Tones, 1);
          LCh.Cells[CI].Parts[0].Tones[0].Pitch := 36;
          LCh.Cells[CI].Parts[0].Tones[0].Velocity := 100;
        end;
        if CI in [0, 5] then
        begin
          LCh.Cells[CI].Parts[3].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[3].Tones, 1);
          LCh.Cells[CI].Parts[3].Tones[0].Pitch := 36;
          LCh.Cells[CI].Parts[3].Tones[0].Velocity := 110;
        end;
        if CI in [0, 4, 6] then
        begin
          LCh.Cells[CI].Parts[5].Action := caAttack;
          SetLength(LCh.Cells[CI].Parts[5].Tones, 1);
          LCh.Cells[CI].Parts[5].Tones[0].Pitch := 42;
          LCh.Cells[CI].Parts[5].Tones[0].Velocity := 90;
        end;
      end;
      LDecW.Append(LCh);
      LPerfRec := LDecW.Finish(8, 8 * 14400);
    finally
      LDecW.Free;
    end;

    LTraceRes := ParseObj(
      '{"output_resources":{"sample_rate":48000},"settings":{"tempo_bpm":100},' +
      '"learned_style":{"production_corpus":{"valid":true,"has_learned_groove":true,"drum_patterns":[' +
      '{"weight":0.6,"is_fill":false,"kit_unknown":false,"hit_count":6,"steps":[[110,0,0,0,108,0,0,0],[0,0,105,0,0,0,105,0],[90,0,0,0,90,0,90,0]],"bass_steps":[100,0,0,0,100,0,0,0]},' +
      '{"weight":0.4,"is_fill":false,"kit_unknown":false,"hit_count":4,"steps":[[110,0,0,0,0,108,0,0],[0,0,0,0,0,0,0,0],[90,0,0,0,90,0,90,0]],"bass_steps":[100,90,0,0,100,0,0,0]}]}},' +
      '"production_graph":{"bars":[{"bar":0,"arc":"arc_pulse","feel":"feel_steady","drum_phrase":"drum_pocket_a","section":"sec_theme_a","drum_density_pct":100,"measured_kit_only":false,"groove_pattern_index":1}]},' +
      '"recorded_pockets":[{"bar_index":0,"chosen_groove_index":1,"stage":"final_runtime","revised_by_pass":"","prior_groove_index":-1,' +
      '"contributions":[{"behavior_id":"graph2_production_proposal_b0","evidence_id":"graph2_proposal_0"}]}]}');
    LTraceRes.Add('decisions', TJSONObject(LLogRec.Clone));
    LTraceRes.Add('performed_decisions', TJSONObject(LPerfRec.Clone));

    LLReq := MakeBaseRequest('gt-job-1', 'proj-gt', '');
    try
      LH4 := StudioTextHash(LLReq.AsJSON);
      LLReq.Add('request_sha256', LH4);
      ReplaceStudioJSON(LTraceJobDir + PathDelim + 'request.json', LLReq);
    finally
      LLReq.Free;
    end;
    LTraceEv := TJSONObject.Create;
    LTraceEv.Add('format', StudioJobFormat);
    LTraceEv.Add('job_id', 'gt-job-1');
    LTraceEv.Add('event_revision', 1);
    LTraceEv.Add('request_sha256', LH4);
    LTraceEv.Add('status', 'completed');
    LTraceEv.Add('results', TJSONObject(LTraceRes.Clone));
    ReplaceStudioJSON(LTraceJobDir + PathDelim + '00000001.event.json', LTraceEv);

    LTrace := TraceStudioJobGroove(LTraceRoot, 'gt-job-1');
    Check((LTrace.BarCount = 1) and (LTrace.PocketOverrideBars = 1) and (LTrace.ZeroSnarePatternBars = 1),
      'Phase C1 tracer detects pocket override and zero-snare pattern on bar 0');
    Check((LTrace.TotalRetained[0] = 2) and (LTrace.TotalIntroduced[0] = 1),
      'Phase C1 tracer classifies Bass retained=2 and introduced=1');
    Check((LTrace.TotalRetained[3] = 1) and (LTrace.TotalDisplaced[3] = 1),
      'Phase C1 tracer classifies Kick retained=1 and displaced=1');
    Check((LTrace.TotalSuppressed[4] = 1) and (LTrace.TotalSubstituted[4] = 1) and
          (LTrace.TotalSubstitutedTarget[5] = 1) and (LTrace.TotalIntroduced[5] = 0) and
          LTrace.TotalsReconciled and LTrace.UniquePerformedDestinations,
      'Phase C1 + R8-01 tracer classifies Snare suppressed=1 (step 2), substituted=1 (step 6 by unmatched hat), zero double-count');
    LJson := EncodeGrooveTraceJSON(LTrace);
    try
      LTraceText := FormatGrooveTraceText(LTrace, True);
      Check((LJson.Get('format', '') = GrooveTraceFormat) and
            (Pos('pocket_bridge_override_zero_snare_pattern', LTraceText) > 0),
        'Phase C1 tracer encodes canonical JSON and attributes pocket-override zero-snare stage');
    finally
      LJson.Free;
    end;
  finally
    LTraceEv.Free;
    LTraceRes.Free;
    LPerfRec.Free;
    LLogRec.Free;
  end;

  TestR802AndR806ManifestAndNegativeControls;
  TestR805StyleCandidateProvenanceVsMusicalDiff;

  WriteLn(Format('=== SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then ExitCode := 1;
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
