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
program StudioLongFormInpaintRegression;
{$mode delphi}
{$H+}
uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  pythian.audio, pythian.wave, pythian.chord, pythian.music.decisions,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.styles,
  pythian.tools.studio.sounds,
  pythian.tools.studio.worker,
  pythian.tools.studio.decisions,
  pythian.tools.studio.xray,
  pythian.tools.studio.inpaint;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise EAudio.Create('FAIL: ' + AMsg);
end;

function MakeGrooveWav(const ASampleRate, ASeconds: Integer; const ABpm: Double): TAudioClip;
var
  N, I, LBarIdx, LStep: Integer;
  LStepSec, T, LBarSec, LRel, LKickEnv, LSnareEnv, LHatEnv, LMidiF: Double;
  LFuzz, LBass, LK, LS, LH, LNoise, LPrev1, LPrev2, LHp: Double;
  LRng: Cardinal;
  LData: TAudioSamples;
begin
  N := ASampleRate * ASeconds;
  SetLength(LData, N * 2);
  LStepSec := 30.0 / ABpm;
  LBarSec := LStepSec * 8.0;
  LRng := $2468ACE1;
  LPrev1 := 0.0;
  LPrev2 := 0.0;
  for I := 0 to N - 1 do
  begin
    T := I / ASampleRate;
    LBarIdx := Trunc(T / LBarSec);
    LStep := Min(7, Trunc((T - LBarIdx * LBarSec) / LStepSec));
    LRel := (T - LBarIdx * LBarSec) - LStep * LStepSec;

    LRng := Cardinal((QWord(LRng) * 1664525 + 1013904223) and $FFFFFFFF);
    LNoise := (Integer(LRng shr 16) / 32768.0) - 1.0;
    LHp := 0.35 * (LNoise - 2.0 * LPrev1 + LPrev2);
    LPrev2 := LPrev1;
    LPrev1 := LNoise;

    case LBarIdx mod 4 of
      0: LMidiF := 82.41;
      1: LMidiF := 98.00;
      2: LMidiF := 110.00;
    else LMidiF := 73.42;
    end;
    LFuzz := Sin(2.0 * Pi * LMidiF * T) + 0.8 * Sin(2.0 * Pi * LMidiF * 1.498 * T) +
      0.5 * Sin(2.0 * Pi * LMidiF * 2.0 * T);
    LFuzz := (LFuzz * 3.5) / (1.0 + Abs(LFuzz * 3.5)) * 0.32;
    LBass := 0.25 * Sin(2.0 * Pi * (LMidiF * 0.5) * T);

    LK := 0.0;
    if (LStep in [0, 3, 4]) and (LRel >= 0.0) and (LRel < 0.13) then
    begin
      LKickEnv := Exp(-LRel * 26.0);
      LK := 0.55 * LKickEnv * Sin(2.0 * Pi * (52.0 + 88.0 * Exp(-LRel * 40.0)) * LRel);
    end;
    LS := 0.0;
    if (LStep in [2, 6]) and (LRel >= 0.0) and (LRel < 0.14) then
    begin
      LSnareEnv := Exp(-LRel * 28.0);
      LS := 0.56 * LSnareEnv * (0.45 * Sin(2.0 * Pi * 205.0 * LRel) + 0.55 * LNoise);
    end;
    LH := 0.0;
    if (LRel >= 0.0) and (LRel < 0.04) then
    begin
      LHatEnv := Exp(-LRel * 72.0);
      LH := 0.24 * LHatEnv * LHp;
    end;
    LData[I * 2]     := Max(-0.96, Min(0.96, LFuzz + LBass + LK + LS + LH));
    LData[I * 2 + 1] := Max(-0.96, Min(0.96, LFuzz * 0.94 + LBass + LK + LS * 0.98 + LH * 1.04));
  end;
  Result := TAudioClip.Create(ASampleRate, 2, LData);
end;

function MakePartsArray(const P0, P1, P2, P3, P4, P5: Boolean): TJSONArray;
begin
  Result := TJSONArray.Create;
  Result.Add(P0); Result.Add(P1); Result.Add(P2);
  Result.Add(P3); Result.Add(P4); Result.Add(P5);
end;

function PartHasBlameRev(const AHist: TJSONObject; const APart, ARev: Integer): Boolean;
var
  LSpans: TJSONArray;
  I: Integer;
begin
  Result := False;
  LSpans := AHist.Arrays['parts'].Objects[APart].Arrays['blame_spans'];
  for I := 0 to LSpans.Count - 1 do
    if LSpans.Objects[I].Integers['rev_index'] = ARev then
      Exit(True);
end;

function ReadPartSignature(const ARoot, AJobId: String; const APart: Integer): String;
var
  LJob: TJSONObject;
  LFile: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  C, T: Integer;
  SB: TStringList;
begin
  Result := '';
  LJob := ReadStudioJob(ARoot, AJobId);
  LFile := nil;
  LReader := nil;
  SB := TStringList.Create;
  try
    LFile := OpenStudioDecisionJournal(ARoot, LJob.Objects['results'].Objects['decisions']);
    LReader := TMusicDecisionReader.Create(LFile);
    while LReader.TryNext(LChunk) do
      for C := 0 to High(LChunk.Cells) do
        if APart <= High(LChunk.Cells[C].Parts) then
        begin
          if LChunk.Cells[C].Parts[APart].Action <> caRest then
          begin
            for T := 0 to High(LChunk.Cells[C].Parts[APart].Tones) do
              SB.Add(IntToStr(LChunk.FirstCell + C) + ':' +
                IntToStr(Ord(LChunk.Cells[C].Parts[APart].Action)) + ':' +
                IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Pitch) + ',' +
                IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Velocity));
          end;
        end;
    Result := SB.Text;
  finally
    SB.Free;
    LReader.Free;
    LFile.Free;
    LJob.Free;
  end;
end;

procedure RunSuite(const ARoot: String);
var
  LCatalog, LLibrary, LWavPath, LSnapSha, LStyleId: String;
  LLongPlan, LV1Plan, LV2Plan, LPhysPlan: String;
  LV0Lead, LV1Lead, LV3Lead, LV0Bass, LV2Bass, LV3Bass: String;
  LClip: TAudioClip;
  LDisc, LEntry, LWrite, LPlaylist, LItem, LProject: TJSONObject;
  LReq, LJob, LStyleWrite, LStyleRec, LXRay, LHist, LProv: TJSONObject;
  LEdit, LCtrls, LMeta, LRev, LMg, LEst600: TJSONObject;
  LSpans, LBars, LPartsArr: TJSONArray;
  LLastSpan, LFirstSpan, LBarStartObj, LBarEndObj, LAuxObj, LPhysObj: TJSONObject;
  LPassEdit: TStudioPassageEdit;
  LWriter0, LWriterOv: TStudioDecisionWriter;
  LChunk: TMusicDecisionChunk;
  LRec0, LRec1, LEv0, LEv1, LReq0, LReq1, LProd600: TJSONObject;
  LBaseStream, LOverStream: TFileStream;
  LSpliceChg, LSpliceS, LSpliceE: Int64;
  LSpliceParts: TStudioInpaintPartFlags;
  LCellIdx, LChunkIdx, LP: Integer;
  LStartF, LEndF, LMusicFrames, LTotalCells: Int64;
  LBarCount, I, LExpectedLv: Integer;
  LSoundDesign, LMixObj, LMixPart: TJSONObject;
  LOldCwd: String;
  LTruncArr: TJSONArray;
  LCustomGains: array[0..5] of Double;
  LReperfLevels: array[0..5] of Integer;
  LPrev0, LPrevOv: TChordFrame;
begin
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibrary := IncludeTrailingPathDelimiter(ARoot) + 'library';
  ForceDirectories(LCatalog);
  ForceDirectories(IncludeTrailingPathDelimiter(ARoot) + 'inbox');
  ForceDirectories(IncludeTrailingPathDelimiter(LLibrary) + 'collections' + PathDelim + 'rock-test');
  LOldCwd := GetCurrentDir;
  SetCurrentDir(ARoot);
  try

  { === 0. [LIB-05] 600s Physical Modeling Frame Threshold Check === }
  WriteLn('--- 0. [LIB-05] 600s + tail physical threshold check ---');
  LEst600 := StudioInstrumentalOutputEstimateFrames(Int64(600) * 48000, 165313, 48000);
  try
    Check(LEst600.Int64s['frame_count'] = 28965313, '600s + 165313 tail = 28,965,313 frames');
    Check(not LEst600.Booleans['master_only'], '600s music_frames must NOT be master_only');
    Check(LEst600.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames,
      '[LIB-05] 600s + tail frames must fit inside StudioMasterOnlyThresholdFrames');
  finally
    LEst600.Free;
  end;

  { === 1. Create synthetic rock groove source & learn a Saved Style === }
  WriteLn('--- 1. Synthesize 12s rock groove WAV, learn playlist & save style ---');
  LWavPath := IncludeTrailingPathDelimiter(LLibrary) + 'collections' + PathDelim +
    'rock-test' + PathDelim + 'stoner_groove.wav';
  LClip := MakeGrooveWav(48000, 12, 120.0);
  try
    SaveWavePcm16(LWavPath, LClip);
  finally
    LClip.Free;
  end;

  LDisc := DiscoverStudioLibrary(LCatalog, LLibrary);
  try
    Check(LDisc.Arrays['entries'].Count = 1, 'Discovered synthetic rock WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];

    LPlaylist := TJSONObject.Create;
    LPlaylist.Add('format', StudioPlaylistFormat);
    LItem := TJSONObject.Create;
    LItem.Add('kind', 'library');
    LItem.Add('id', LEntry.Strings['entry_id']);
    LItem.Add('snapshot_sha256', LEntry.Strings['entry_snapshot_sha256']);
    LItem.Add('discovery_revision', LDisc.Integers['revision']);
    LItem.Add('title', LEntry.Strings['original_name']);
    LItem.Add('sample_rate', LEntry.Int64s['sample_rate']);
    LItem.Add('frame_count', LEntry.Int64s['frame_count']);
    LItem.Add('influence', 5);
    LItem.Add('extent', 'whole');
    LItem.Add('clips', TJSONArray.Create);
    LPlaylist.Add('items', TJSONArray.Create([LItem]));

    LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat,
      'project_id', 'longform-proj', 'expected_revision', 0,
      'name', 'LongForm Stoner Proof', 'style_intent', 'stoner rock fuzz guitar',
      'learning_mode', 'instrumental', 'sources', TJSONArray.Create,
      'playlist', LPlaylist]);
    try
      LProject := SaveStudioProject(LCatalog, LWrite);
      try
        LSnapSha := LProject.Strings['snapshot_sha256'];
      finally
        LProject.Free;
      end;
    finally
      LWrite.Free;
    end;
  finally
    LDisc.Free;
  end;

  { Learn & generate a 10s seed track with physical_strings=draft, custom sound_design mix gains,
    and aux_percussion=cowbell to verify [LIB-05], [LIB-07], [MCP-14], [MCP-12], [MCP-13] }
  WriteLn('--- 2. [LIB-05]/[LIB-07]/[MCP-14] Seed track: draft physical strings + real mix gains + cowbell aux ---');
  LSoundDesign := StudioStyleDefaultSoundDesign('stoner rock', 'picked-rock-bass', 'fuzz-guitar', 'clean-guitar', 48000);
  Check(LSoundDesign <> nil, 'Built-in stoner rock sound_design created');
  LCustomGains[0] := 0.88; LCustomGains[1] := 0.72; LCustomGains[2] := 0.91;
  LCustomGains[3] := 0.85; LCustomGains[4] := 0.78; LCustomGains[5] := 0.62;
  LMixObj := LSoundDesign.Objects['mix'];
  for I := 0 to 5 do
  begin
    LMixPart := LMixObj.Arrays['parts'].Objects[I];
    LMixPart.Floats['gain'] := LCustomGains[I];
  end;

  LMg := TJSONObject.Create;
  LMg.Add('physical_strings', True);
  LMg.Add('physical_quality', 'draft');
  LMg.Add('orchestration_mode', 'lock_trio');
  LMg.Add('aux_percussion', 'cowbell');

  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-seed-phys', 'kind', 'instrumental_generate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'duration_ms', Int64(10000),
    'seeds', TJSONArray.Create([707]),
    'instrumental', TJSONObject.Create([
      'tempo_bpm', 120, 'tonic', 4, 'cells', 40,
      'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
      'levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]),
      'multi_graph', LMg,
      'sound_design', LSoundDesign])]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-seed-phys', LLibrary), 'Seed physical-string job completes');

  LJob := ReadStudioJob(LCatalog, 'lf-seed-phys');
  try
    Check(LJob.Strings['status'] = 'completed', 'Seed job status completed');
    LPhysPlan := LJob.Objects['results'].Strings['plan_sha256'];
  finally
    LJob.Free;
  end;

  LXRay := ReadStudioJobXRay(LCatalog, 'lf-seed-phys');
  try
    { [LIB-05] Physical modeling active=true + roles populated }
    LPhysObj := LXRay.Objects['physical_modeling'];
    Check(LPhysObj <> nil, '[LIB-05] physical_modeling object present in X-Ray');
    Check(LPhysObj.Booleans['enabled'], '[LIB-05] physical_modeling.enabled = true');
    Check(LPhysObj.Booleans['active'], '[LIB-05] physical_modeling.active = true on draft render');
    Check(LPhysObj.Strings['quality'] = 'draft', '[LIB-05] physical_modeling.quality = draft');
    Check(LPhysObj.Integers['sim_rate_hz'] = 48000, '[LIB-05] physical_modeling.sim_rate_hz = 48000');
    Check(LPhysObj.Arrays['roles'].Count >= 1, '[LIB-05] physical_modeling.roles populated');
    WriteLn('  [LIB-05] OK: active=true quality=draft roles=', LPhysObj.Arrays['roles'].Count);

    { [LIB-07] Real rendered mix levels instead of flat 100 }
    Check(LXRay.Arrays['levels'].Count = 6, '[LIB-07] X-Ray top-level levels has 6 entries');
    for I := 0 to 5 do
    begin
      LExpectedLv := Round(LCustomGains[I] * 100.0);
      Check(LXRay.Arrays['levels'].Integers[I] = LExpectedLv,
        Format('[LIB-07] X-Ray levels[%d] = %d (got %d)', [I, LExpectedLv, LXRay.Arrays['levels'].Integers[I]]));
      Check(LXRay.Arrays['parts'].Objects[I].Integers['level'] = LExpectedLv,
        Format('[LIB-07] X-Ray parts[%d].level = %d', [I, LExpectedLv]));
    end;
    WriteLn('  [LIB-07] OK: real X-Ray levels = [88, 72, 91, 85, 78, 62]');

    { [MCP-14] aux_percussion diagnostics }
    LAuxObj := LXRay.Objects['aux_percussion'];
    Check(LAuxObj <> nil, '[MCP-14] aux_percussion object present in X-Ray');
    Check(LAuxObj.Strings['configured'] = 'cowbell', '[MCP-14] aux_percussion.configured = cowbell');
    Check(LAuxObj.Booleans['active'], '[MCP-14] aux_percussion.active = true');
    Check(LAuxObj.Strings['stem_bus'] = 'hat', '[MCP-14] aux_percussion.stem_bus = hat');
    Check(LAuxObj.Integers['stem_index'] = 5, '[MCP-14] aux_percussion.stem_index = 5');
    Check(LAuxObj.Integers['active_bars'] > 0, '[MCP-14] aux_percussion.active_bars > 0');
    Check(LAuxObj.Integers['hits'] > 0, '[MCP-14] aux_percussion.hits > 0');
    Check(LAuxObj.Integers['cowbell_hits'] > 0, '[MCP-14] aux_percussion.cowbell_hits > 0');
    Check(LXRay.Objects['extraction'].Integers['aux_hits'] = LAuxObj.Integers['hits'],
      '[MCP-14] extraction.aux_hits matches aux_percussion.hits');
    WriteLn('  [MCP-14] OK: aux_percussion hits=', LAuxObj.Integers['hits'],
      ' cowbell=', LAuxObj.Integers['cowbell_hits'],
      ' active_bars=', LAuxObj.Integers['active_bars'], '/', LAuxObj.Integers['total_bars']);
  finally
    LXRay.Free;
  end;

  { === 3. [MCP-12] & [MCP-13] instrumental_reperform with boosted levels (>100%) + immediate variant_label === }
  WriteLn('--- 3. [MCP-12]/[MCP-13] Reperform with boosted levels (0..150) & immediate variant_label ---');
  LReperfLevels[0] := 135; LReperfLevels[1] := 85; LReperfLevels[2] := 145;
  LReperfLevels[3] := 115; LReperfLevels[4] := 125; LReperfLevels[5] := 70;
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-reperf-levels', 'kind', 'instrumental_reperform',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-seed-phys', 'parent_plan_sha256', LPhysPlan,
    'levels', TJSONArray.Create([135, 85, 145, 115, 125, 70]),
    'variant_label', 'Hot Lead Mix Check']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;

  { [MCP-13] Check provenance & X-Ray IMMEDIATELY while job is still queued! }
  LProv := ReadStudioJobProvenance(LCatalog, 'lf-reperf-levels');
  try
    Check(LProv.Strings['variant_summary'] = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform provenance.variant_summary must expose custom variant_label immediately (got: ' +
      LProv.Strings['variant_summary'] + ')');
  finally
    LProv.Free;
  end;
  LXRay := ReadStudioJobXRay(LCatalog, 'lf-reperf-levels');
  try
    Check(LXRay.Strings['status'] = 'queued', '[MCP-13] Reperform is still queued');
    Check(LXRay.Get('variant_summary', '') = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform X-Ray variant_summary must expose custom variant_label immediately');
    Check(LXRay.Objects['provenance'].Strings['variant_summary'] = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform X-Ray provenance.variant_summary matches variant_label');
  finally
    LXRay.Free;
  end;
  WriteLn('  [MCP-13] OK: queued reperform provenance.variant_summary = "Hot Lead Mix Check"');

  { Run reperform worker with boosted levels (gain * level/100 > 1.0 on parts 0, 2, 3, 4!) }
  Check(RunStudioWorker(LCatalog, 'lf-reperf-levels', LLibrary),
    '[MCP-12] Reperform with boosted levels (>100%) completes cleanly without ValidateStemMixRecipe crash');
  LXRay := ReadStudioJobXRay(LCatalog, 'lf-reperf-levels');
  try
    Check(LXRay.Strings['status'] = 'completed', '[MCP-12] Reperform status completed');
    for I := 0 to 5 do
    begin
      LExpectedLv := Round(LCustomGains[I] * Double(LReperfLevels[I]));
      Check(LXRay.Arrays['levels'].Integers[I] = LExpectedLv,
        Format('[MCP-12]/[LIB-07] Reperformed X-Ray levels[%d] = %d (got %d)',
          [I, LExpectedLv, LXRay.Arrays['levels'].Integers[I]]));
    end;
    WriteLn('  [MCP-12] OK: boosted levels [135,85,145,115,125,70] rendered cleanly & reflected in X-Ray');
  finally
    LXRay.Free;
  end;

  { === 3b. [LIB-03]/[LIB-09] Exact 600s (28,800,000f, 300 bars, 2400 cells > 2048) blame_spans,
            past-2048 splice/history, 24h Int64 DecodeStudioPassageEdit & legacy 64-bar fallback === }
  WriteLn('--- 3b. [LIB-03]/[LIB-09] Exact 600s (2400 cells, 300 bars) blame_spans, past-2048 splice & legacy 64-bar fallback ---');
  { Verify DecodeStudioPassageEdit handles 600s AND 24-hour (>High(Integer)) Int64 frames
    with compact 6-field MCP payload (no tonic, no controls) AND compact MCP controls }
  LEdit := TJSONObject.Create;
  try
    LEdit.Add('start_frame', Int64(2500000000));
    LEdit.Add('end_frame', Int64(2600000000));
    LEdit.Add('parts', MakePartsArray(False, False, True, False, False, False));
    LEdit.Add('harmony', False);
    LEdit.Add('rhythm', False);
    LEdit.Add('seed', Int64(1234));
    LPassEdit := DecodeStudioPassageEdit(LEdit, Int64(24) * 3600 * 48000);
    Check((LPassEdit.StartFrame = Int64(2500000000)) and (LPassEdit.EndFrame = Int64(2600000000)) and
      (LPassEdit.Tonic = 0) and (Length(LPassEdit.Controls) = 3),
      '[LIB-09] DecodeStudioPassageEdit accepts >High(Integer) Int64 frames & 6-field MCP payload');
  finally
    LEdit.Free;
  end;

  { Build exact 600.000s (28,800,000 frames @ 48 kHz = 2400 cells x 12000 frames = 300 bars @ 120 BPM)
    root job (lf-600s-v0) + spliced inpaint child (lf-600s-v1) touching Lead at Bars 260..265 (cells 2080..2127 > 2048!) }
  LWriter0 := TStudioDecisionWriter.Create(LCatalog, 'lf-600s-v0');
  LWriterOv := TStudioDecisionWriter.Create(LCatalog, 'lf-600s-ov');
  SetLength(LPrev0, 6);
  SetLength(LPrevOv, 6);
  for LP := 0 to 5 do
  begin
    LPrev0[LP].Action := caRest; LPrev0[LP].Tones := nil;
    LPrevOv[LP].Action := caRest; LPrevOv[LP].Tones := nil;
  end;
  try
    for LChunkIdx := 0 to 149 do { 150 chunks x 16 cells = 2400 cells }
    begin
      LChunk := Default(TMusicDecisionChunk);
      LChunk.Version := MusicDecisionVersion;
      LChunk.FirstCell := LChunkIdx * 16;
      LChunk.StartFrame := Int64(LChunkIdx) * 16 * 12000;
      LChunk.Previous := CopyChordFrame(LPrev0);
      SetLength(LChunk.Cells, 16);
      for LCellIdx := 0 to 15 do
      begin
        LChunk.Cells[LCellIdx].FrameCount := 12000; { 0.25s = 8th note @ 120 BPM }
        SetLength(LChunk.Cells[LCellIdx].Parts, 6);
        for LP := 0 to 5 do
        begin
          LChunk.Cells[LCellIdx].Parts[LP].Action := caRest;
          LChunk.Cells[LCellIdx].Parts[LP].Tones := nil;
        end;
        { Bass steady attack/hold with velocity 92 on v0 }
        if (LCellIdx mod 2) = 0 then
          LChunk.Cells[LCellIdx].Parts[0].Action := caAttack
        else
          LChunk.Cells[LCellIdx].Parts[0].Action := caHold;
        SetLength(LChunk.Cells[LCellIdx].Parts[0].Tones, 1);
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Pitch := 40;
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Velocity := 92;
        { Lead pitch 64 on v0 }
        LChunk.Cells[LCellIdx].Parts[2].Action := caAttack;
        SetLength(LChunk.Cells[LCellIdx].Parts[2].Tones, 1);
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Pitch := 64;
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Velocity := 100;
      end;
      LWriter0.Append(LChunk);
      LPrev0 := CopyChordFrame(LChunk.Cells[15].Parts);

      { Overlay changes Lead to pitch 67 (and different bass velocity 104 to prove velocity-hold seam fix!) }
      LChunk.Previous := CopyChordFrame(LPrevOv);
      for LCellIdx := 0 to 15 do
      begin
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Velocity := 104;
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Pitch := 67;
      end;
      LWriterOv.Append(LChunk);
      LPrevOv := CopyChordFrame(LChunk.Cells[15].Parts);
    end;
    LRec0 := LWriter0.Finish(2400, Int64(28800000));
    LRec1 := LWriterOv.Finish(2400, Int64(28800000));
  finally
    LWriterOv.Free;
    LWriter0.Free;
  end;

  LBaseStream := OpenStudioDecisionJournal(LCatalog, LRec0);
  LOverStream := OpenStudioDecisionJournal(LCatalog, LRec1);
  try
    for LP := 0 to 5 do LSpliceParts[LP] := (LP = 2); { Lead only }
    FreeAndNil(LRec1);
    { Splice Bars 260..265 (cells 2080..2127 = frames 24,960,000..25,536,000, strictly PAST cell 2048!) }
    LRec1 := SpliceStudioDecisionJournal(LCatalog, 'lf-600s-v1', '',
      LBaseStream, LOverStream, LSpliceParts, Int64(2080) * 12000, Int64(2128) * 12000,
      False, False, LSpliceChg, LSpliceS, LSpliceE);
    Check(LSpliceChg = 48, Format('[LIB-09] 600s splice changed exact 48 cells past 2048 (got %d)', [LSpliceChg]));
  finally
    LOverStream.Free;
    LBaseStream.Free;
  end;

  { Persist legacy 64-bar Chapter-0-only 600s job (lf-600s-v0) + child inpaint (lf-600s-v1) }
  LTruncArr := TJSONArray.Create;
  for I := 0 to 63 do
    LTruncArr.Add(TJSONObject.Create(['bar', I, 'arc', 'arc_pulse', 'texture', 'tex_full', 'feel', 'feel_steady', 'fx', 'fx_clean']));
  LProd600 := TJSONObject.Create(['enabled', True, 'solved', True, 'bar_count', 64, 'bars', LTruncArr]);

  LReq0 := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'lf-600s-v0',
    'kind', 'instrumental_style', 'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha, 'duration_ms', Int64(600000)]);
  LReq0.Add('request_sha256', StudioTextHash(LReq0.AsJSON));
  LEv0 := TJSONObject.Create(['format', StudioJobFormat, 'job_id', 'lf-600s-v0',
    'kind', 'instrumental_style', 'status', 'completed', 'stage', 'done',
    'done', Int64(1), 'total', Int64(1), 'cancel_requested', False,
    'event_revision', 1, 'request_sha256', LReq0.Strings['request_sha256'],
    'project_id', 'longform-proj',
    'results', TJSONObject.Create([
      'plan_sha256', StringOfChar('a', 64),
      'decisions', LRec0.Clone,
      'outputs', TJSONArray.Create([TJSONObject.Create(['sample_rate', 48000])]),
      'settings', TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0,
        'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
        'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])]),
      'production_graph', LProd600.Clone])]);

  LReq1 := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'lf-600s-v1',
    'kind', 'instrumental_regenerate', 'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha, 'parent_job_id', 'lf-600s-v0',
    'variant_label', 'Bars 260-265 Lead']);
  LReq1.Add('request_sha256', StudioTextHash(LReq1.AsJSON));
  LEv1 := TJSONObject.Create(['format', StudioJobFormat, 'job_id', 'lf-600s-v1',
    'kind', 'instrumental_regenerate', 'status', 'completed', 'stage', 'done',
    'done', Int64(1), 'total', Int64(1), 'cancel_requested', False,
    'event_revision', 1, 'request_sha256', LReq1.Strings['request_sha256'],
    'project_id', 'longform-proj',
    'results', TJSONObject.Create([
      'plan_sha256', StringOfChar('b', 64),
      'parent_job_id', 'lf-600s-v0',
      'decisions', LRec1.Clone,
      'outputs', TJSONArray.Create([TJSONObject.Create(['sample_rate', 48000])]),
      'settings', TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0,
        'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
        'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])]),
      'production_graph', LProd600.Clone,
      'inpaint_op', TJSONObject.Create([
        'op_kind', 'inpaint', 'label', 'Bars 260-265 Lead',
        'start_frame', Int64(2080) * 12000, 'end_frame', Int64(2128) * 12000,
        'start_bar', 260, 'end_bar', 265, 'seed', Int64(7777),
        'harmony', False, 'rhythm', False,
        'parts', MakePartsArray(False, False, True, False, False, False)])])]);
  try
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v0') + PathDelim + 'request.json', LReq0);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v0') + PathDelim + '00000001.event.json', LEv0);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v1') + PathDelim + 'request.json', LReq1);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v1') + PathDelim + '00000001.event.json', LEv1);
  finally
    LEv1.Free; LReq1.Free; LEv0.Free; LReq0.Free; LProd600.Free; LRec1.Free; LRec0.Free;
  end;

  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-600s-v1');
  try
    Check(LHist.Integers['bar_count'] = 300,
      Format('[LIB-03] 600s legacy 64-bar track MUST compute true 300 musical bars (got %d)', [LHist.Integers['bar_count']]));
    Check(Abs((LHist.Arrays['bars'].Objects[0].Floats['end_sec'] -
               LHist.Arrays['bars'].Objects[0].Floats['start_sec']) - 2.0) < 0.01,
      '[LIB-03] 600s bar duration must be 2.0s @ 120 BPM (NOT 9.375s coarse macro-bar!)');
    Check(LHist.Integers['total_cells'] = 2400, '[LIB-03] 600s total_cells = 2400');
    Check(LHist.Integers['preview_cells'] = 2048, '[LIB-03] 600s preview_cells stays bounded at 2048');
    LSpans := LHist.Arrays['parts'].Objects[0].Arrays['blame_spans'];
    LLastSpan := LSpans.Objects[LSpans.Count - 1];
    Check((LSpans.Count = 1) and (LLastSpan.Integers['end_cell'] = 2399) and
      (LLastSpan.Int64s['end_frame'] = Int64(28800000)) and
      (Abs(LLastSpan.Floats['end_sec'] - 600.0) < 0.01) and
      (LLastSpan.Integers['end_bar'] = 299),
      Format('[LIB-03] 600s Bass blame_spans must span 0..2399 / 600.0s / bar 299 (got cell=%d sec=%.2f bar=%d)',
        [LLastSpan.Integers['end_cell'], LLastSpan.Floats['end_sec'], LLastSpan.Integers['end_bar']]));
    LSpans := LHist.Arrays['parts'].Objects[2].Arrays['blame_spans'];
    Check(LSpans.Count = 3,
      Format('[LIB-03] 600s Lead blame_spans must have 3 spans [v0, v1(bars 260-265), v0] (got %d)', [LSpans.Count]));
    Check((LSpans.Objects[1].Integers['rev_index'] = 1) and
      (LSpans.Objects[1].Integers['start_cell'] = 2080) and
      (LSpans.Objects[1].Integers['end_cell'] = 2127) and
      (LSpans.Objects[1].Integers['start_bar'] = 260) and
      (LSpans.Objects[1].Integers['end_bar'] = 265),
      '[LIB-03] 600s Lead blame_spans accurately attributes Bars 260-265 (cells 2080..2127 > 2048) to v1!');
    Check((LSpans.Objects[2].Integers['end_cell'] = 2399) and (LSpans.Objects[2].Integers['end_bar'] = 299),
      '[LIB-03] 600s Lead final span reaches end_cell=2399, end_bar=299');
    WriteLn('  [LIB-03] Exact 600s OK: bars=300 (2.0s/bar) total_cells=2400 blame_end_cell=2399 end_sec=600.0 end_bar=299 v1_span=2080..2127');
  finally
    LHist.Free;
  end;

  { === 4. Fast multi-chapter (>64 bars -> 72 bars, 2 chapters!) saved-style track + inpaint + revert === }
  WriteLn('--- 4. [LIB-03]/[LIB-09] Multi-chapter 72-bar (2 chapters) saved-style track + inpaint + revert ---');
  { Learn a lightweight dry-synth style from the same playlist so 2-chapter streaming &
    3 inpaint/revert replays run quickly even under Win64 -gh heaptrc! }
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-seed-fast', 'kind', 'instrumental_generate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'duration_ms', Int64(10000),
    'seeds', TJSONArray.Create([708]),
    'instrumental', TJSONObject.Create([
      'tempo_bpm', 120, 'tonic', 4, 'cells', 40,
      'instruments', TJSONArray.Create(['saw', 'triangle', 'square']),
      'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])])]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-seed-fast', LLibrary), 'Fast seed style job completes');

  LStyleWrite := TJSONObject.Create(['format', 'pythian.studio.style.write.v1',
    'job_id', 'lf-seed-fast', 'name', 'LongForm Fast Style']);
  try
    LStyleRec := SaveStudioStyle(LCatalog, LStyleWrite);
    try
      LStyleId := LStyleRec.Strings['id'];
      Check(LStyleId <> '', 'Saved style id returned');
    finally
      LStyleRec.Free;
    end;
  finally
    LStyleWrite.Free;
  end;

  LJob := ReadStudioJob(LCatalog, 'lf-seed-fast');
  try
    I := LJob.Objects['results'].Objects['settings'].Get('tempo_bpm', 120);
  finally
    LJob.Free;
  end;
  { Compute exact duration_ms for 72 bars (2 chapters: Chapter 0 bars 0..63, Chapter 1 bars 64..71!) }
  LStartF := Round(72.0 * (240000.0 / Double(Max(60, I))));
  if LStartF > 600000 then LStartF := 600000;
  WriteLn('  Generating multi-chapter instrumental_style: tempo=', I, ' BPM, duration_ms=', LStartF);

  LMg := TJSONObject.Create;
  LMg.Add('physical_strings', False);
  LMg.Add('orchestration_mode', 'lock_trio');
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-multichapter', 'kind', 'instrumental_style',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'style_id', LStyleId,
    'duration_ms', LStartF,
    'seeds', TJSONArray.Create([1337]),
    'multi_graph', LMg]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-multichapter', LLibrary),
    '[LIB-03] Multi-chapter streaming instrumental_style job completes');

  LJob := ReadStudioJob(LCatalog, 'lf-multichapter');
  try
    Check(LJob.Strings['status'] = 'completed', 'Multi-chapter status completed');
    LLongPlan := LJob.Objects['results'].Strings['plan_sha256'];
    LMusicFrames := LJob.Objects['results'].Objects['decisions'].Int64s['music_frames'];
    LTotalCells := LJob.Objects['results'].Objects['decisions'].Int64s['cells'];
    Check(LTotalCells > 512,
      Format('[LIB-03] Multi-chapter persisted decision cells (%d) must exceed Chapter 0 (> 512)', [LTotalCells]));
    Check(LJob.Objects['results'].Objects['production_graph'].Integers['chapter_count'] >= 2,
      '[LIB-03] Multi-chapter production_graph stitched >= 2 chapters');
    Check(LJob.Objects['results'].Objects['production_graph'].Arrays['bars'].Count > 64,
      Format('[LIB-03] Stitched production_graph.bars count (%d) must cover all chapters (> 64!)',
        [LJob.Objects['results'].Objects['production_graph'].Arrays['bars'].Count]));
  finally
    LJob.Free;
  end;

  { Verify [LIB-03] BuildStudioInpaintHistory bar scaling & full-track blame_spans! }
  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-multichapter');
  try
    LBarCount := LHist.Integers['bar_count'];
    LBars := LHist.Arrays['bars'];
    Check(LBarCount > 64,
      Format('[LIB-03] inpaint_history bar_count (%d) must reflect true multi-chapter bars (> 64!)', [LBarCount]));
    Check(LBars.Count = LBarCount, '[LIB-03] bars array length matches bar_count');
    Check(LBars.Objects[0].Int64s['start_frame'] = 0, '[LIB-03] bar 0 starts at frame 0');
    Check(LBars.Objects[LBarCount - 1].Int64s['end_frame'] = LMusicFrames,
      '[LIB-03] final bar ends at exact music_frames');
    Check((LBars.Objects[0].Floats['end_sec'] - LBars.Objects[0].Floats['start_sec']) < 4.5,
      '[LIB-03] musical bar duration must be ~2s (never coarse macro-bar!)');

    LPartsArr := LHist.Arrays['parts'];
    for I := 0 to 5 do
    begin
      LSpans := LPartsArr.Objects[I].Arrays['blame_spans'];
      Check(LSpans.Count >= 1, '[LIB-03] part has >= 1 blame_span');
      LFirstSpan := LSpans.Objects[0];
      LLastSpan := LSpans.Objects[LSpans.Count - 1];
      Check(LFirstSpan.Integers['start_cell'] = 0, '[LIB-03] blame_spans starts at cell 0');
      Check(LLastSpan.Integers['end_cell'] = LHist.Integers['total_cells'] - 1,
        Format('[LIB-03] blame_spans end_cell (%d) must reach full total_cells-1 (%d)',
          [LLastSpan.Integers['end_cell'], LHist.Integers['total_cells'] - 1]));
      Check(LLastSpan.Int64s['end_frame'] = LMusicFrames,
        '[LIB-03] blame_spans end_frame must cover exact full music_frames');
      Check(LLastSpan.Integers['end_bar'] = LBarCount - 1,
        Format('[LIB-03] blame_spans end_bar (%d) must reach last bar (%d)',
          [LLastSpan.Integers['end_bar'], LBarCount - 1]));
    end;
    WriteLn('  [LIB-03] OK: multi-chapter history bars=', LBarCount,
      ' total_cells=', LHist.Integers['total_cells'],
      ' blame_end_cell=', LLastSpan.Integers['end_cell'],
      ' blame_end_bar=', LLastSpan.Integers['end_bar']);

    LBarStartObj := LBars.Objects[20];
    LBarEndObj := LBars.Objects[27];
    LStartF := LBarStartObj.Int64s['start_frame'];
    LEndF := LBarEndObj.Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  LV0Lead := ReadPartSignature(LCatalog, 'lf-multichapter', 2);
  LV0Bass := ReadPartSignature(LCatalog, 'lf-multichapter', 0);

  { === 5. [LIB-09] Guided Inpaint v1 with 6-field MCP payload (NO tonic, NO controls!) on Bars 20..27 === }
  WriteLn('--- 5. [LIB-09] Guided Inpaint v1 (compact 6-field MCP note_edit) on Bars 20..27 ---');
  LEdit := TJSONObject.Create;
  LEdit.Add('start_frame', LStartF);
  LEdit.Add('end_frame', LEndF);
  LEdit.Add('parts', MakePartsArray(False, False, True, False, False, False));
  LEdit.Add('harmony', False);
  LEdit.Add('rhythm', False);
  LEdit.Add('seed', Int64(9001));
  LMeta := TJSONObject.Create(['label', 'Bars 20-27 Lead Solo', 'start_bar', 20, 'end_bar', 27, 'mode', 'guided_inpaint']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-inpaint-v1', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-multichapter', 'parent_plan_sha256', LLongPlan,
    'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'Bars 20-27 Lead Solo']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-inpaint-v1', LLibrary),
    '[LIB-09] Multi-chapter Guided Inpaint v1 (6-field MCP note_edit) completes cleanly');

  LJob := ReadStudioJob(LCatalog, 'lf-inpaint-v1');
  try
    Check(LJob.Strings['status'] = 'completed', '[LIB-09] v1 status completed');
    LV1Plan := LJob.Objects['results'].Strings['plan_sha256'];
  finally
    LJob.Free;
  end;

  LV1Lead := ReadPartSignature(LCatalog, 'lf-inpaint-v1', 2);
  Check(ReadPartSignature(LCatalog, 'lf-inpaint-v1', 0) = LV0Bass,
    '[LIB-09] v1 kept Bass bit-exact across entire multi-chapter track');
  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-inpaint-v1');
  try
    Check(LHist.Integers['inpaint_depth'] = 1, '[LIB-09] v1 depth = 1');
    Check(PartHasBlameRev(LHist, 2, 1), '[LIB-09] v1 Lead blamed to rev 1');
    Check(not PartHasBlameRev(LHist, 0, 1), '[LIB-09] v1 Bass untouched (v0)');
    { Grab late-track bar range PAST cell 2048 for v2! }
    LBarCount := LHist.Integers['bar_count'];
    LBars := LHist.Arrays['bars'];
    LStartF := LBars.Objects[LBarCount - 8].Int64s['start_frame'];
    LEndF := LBars.Objects[LBarCount - 5].Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  { === 6. [LIB-09]/[LIB-03] Guided Inpaint v2 (compact MCP controls) in Chapter 1 on Bass === }
  WriteLn('--- 6. [LIB-09]/[LIB-03] Guided Inpaint v2 (compact controls) in Chapter 1 (Bars 65..68) ---');
  LCtrls := TJSONObject.Create;
  LCtrls.Add('activity_bias', 0);
  LCtrls.Add('parts', TJSONArray.Create([
    TJSONObject.Create(['part', 0, 'min_pitch', 28, 'max_pitch', 64])]));
  LEdit := TJSONObject.Create;
  LEdit.Add('start_frame', LStartF);
  LEdit.Add('end_frame', LEndF);
  LEdit.Add('parts', MakePartsArray(True, False, False, False, False, False));
  LEdit.Add('harmony', False);
  LEdit.Add('rhythm', False);
  LEdit.Add('seed', Int64(4242));
  LEdit.Add('controls', LCtrls);
  LMeta := TJSONObject.Create(['label', 'Late Bass Outro', 'start_bar', LBarCount - 8, 'end_bar', LBarCount - 5, 'mode', 'guided_inpaint']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-inpaint-v2', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-inpaint-v1', 'parent_plan_sha256', LV1Plan,
    'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'Late Bass Outro']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-inpaint-v2', LLibrary),
    '[LIB-09] Second-generation multi-chapter inpaint in Chapter 1 completes cleanly');

  LJob := ReadStudioJob(LCatalog, 'lf-inpaint-v2');
  try
    Check(LJob.Strings['status'] = 'completed', '[LIB-09] v2 status completed');
    LV2Plan := LJob.Objects['results'].Strings['plan_sha256'];
  finally
    LJob.Free;
  end;

  LV2Bass := ReadPartSignature(LCatalog, 'lf-inpaint-v2', 0);
  Check(ReadPartSignature(LCatalog, 'lf-inpaint-v2', 2) = LV1Lead,
    '[LIB-09] v2 preserved v1 Lead bit-exact');

  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-inpaint-v2');
  try
    Check(LHist.Integers['inpaint_depth'] = 2, '[LIB-09] v2 depth = 2');
    Check(PartHasBlameRev(LHist, 2, 1), '[LIB-03] v2 still blames Lead bars 20-27 to v1');
    Check(PartHasBlameRev(LHist, 0, 2),
      '[LIB-03] Full-track blame_spans captures Bass edit v2 in Chapter 1!');
    { Re-read bars 20..27 frame bounds for surgical revert v3 }
    LBars := LHist.Arrays['bars'];
    LStartF := LBars.Objects[20].Int64s['start_frame'];
    LEndF := LBars.Objects[27].Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  { === 7. [LIB-09] Non-Destructive Surgical Revert v3 on Multi-Chapter Track === }
  WriteLn('--- 7. [LIB-09] Surgical Revert v3 restoring Bars 20-27 Lead while keeping v2 Bass ---');
  LRev := TJSONObject.Create;
  LRev.Add('source_job_id', 'lf-multichapter');
  LRev.Add('reverted_job_id', 'lf-inpaint-v1');
  LRev.Add('mode', 'edit_part');
  LRev.Add('start_frame', LStartF);
  LRev.Add('end_frame', LEndF);
  LRev.Add('parts', MakePartsArray(False, False, True, False, False, False));
  LMeta := TJSONObject.Create(['label', 'Revert Bars 20-27 Lead', 'start_bar', 20, 'end_bar', 27, 'mode', 'edit_part']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-revert-v3', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-inpaint-v2', 'parent_plan_sha256', LV2Plan,
    'revert_edit', LRev, 'inpaint_meta', LMeta, 'variant_label', 'Revert Bars 20-27 Lead']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-revert-v3', LLibrary),
    '[LIB-09] Multi-chapter surgical revert v3 completes cleanly');

  LV3Lead := ReadPartSignature(LCatalog, 'lf-revert-v3', 2);
  LV3Bass := ReadPartSignature(LCatalog, 'lf-revert-v3', 0);
  Check(LV3Lead = LV0Lead, '[LIB-09] Revert restored Lead 100% bit-exact to root v0');
  Check(LV3Bass = LV2Bass, '[LIB-09] Revert preserved late-track v2 Bass 100% untouched');

  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-revert-v3');
  try
    Check(LHist.Integers['inpaint_depth'] = 3, '[LIB-09] v3 depth = 3');
    Check(PartHasBlameRev(LHist, 0, 2), '[LIB-03] Bass late-track blame v2 survives revert');
    Check(PartHasBlameRev(LHist, 2, 3), '[LIB-03] Reverted Lead bars 20-27 blamed to v3');
  finally
    LHist.Free;
  end;

  finally
    SetCurrentDir(LOldCwd);
  end;
end;

begin
  try
    if ParamCount <> 1 then
      raise EAudio.Create('Usage: StudioLongFormInpaintRegression FRESH_ROOT');
    RunSuite(ExpandFileName(ParamStr(1)));
    WriteLn('PASS ', GChecks, ' Long-Form 600s Inpaint, Blame-Span, Physical-String & X-Ray checks');
  except
    on E: Exception do
    begin
      WriteLn('FAIL: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
