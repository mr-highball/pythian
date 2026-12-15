(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianMilestone5WfcEditTests;

{$mode delphi}
{$H+}

{ Milestone 5 (NS-4_wfc-editing_01) regression suite:
  - G1: Actual WFC graph inspection (passes, dependencies, vocabularies,
        composition_sections, synchronized role lanes, seam-compatible
        domain_before / domain_after / valid_alternatives, origins, and
        performed notes).
  - G2: Portable WFC direction script parse/format roundtrip, soft exceptions
        vs hard locks, targeted regeneration keeping unrelated parts bit-exact,
        bit-identical deterministic replay across repeat runs, wfc_edit_trail
        provenance, and TraceStudioJobSourceActivity on regenerated child take.
  - G3: Impossible contradictory lock pair rejected cleanly with exact
        conflicting rule labels + suggested_relaxation, last valid audition
        preserved bit-identical, and deterministic recovery after relaxing lock. }

uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  wfc_model,
  wfc_sequence,
  wfc_sequence_learn,
  pythian.audio,
  pythian.chord,
  pythian.wave.stream,
  pythian.music.directions,
  pythian.music.decisions,
  pythian.wfc.source.activity,
  pythian.wfc.instrumental.policy,
  pythian.wfc.graph.inspect,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.inpaint,
  pythian.tools.studio.worker,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.source.activity;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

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

procedure WriteSyntheticTrackWav(const APath: String);
const
  CSr = 48000;
  CDurSec = 14;
var
  LStream: TFileStream;
  LHdr: TBytes;
  LTotalFrames, F: Int64;
  LPcm: array of SmallInt;
  LT, LBeat, LStepPhase, LKick, LSnare, LBass, LPad, LLead: Double;
  LStep: Integer;
  LSmp: SmallInt;
begin
  ForceDirectories(ExtractFileDir(APath));
  LTotalFrames := Int64(CSr) * CDurSec;
  SetLength(LPcm, Integer(LTotalFrames * 2));
  for F := 0 to LTotalFrames - 1 do
  begin
    LT := (1.0 * F) / CSr;
    LBeat := LT * 2.0; { 120 BPM }
    LStep := Trunc(LBeat * 2.0) mod 16;
    LStepPhase := Frac(LBeat * 2.0);
    LKick := 0.0;
    if LStep in [0, 4, 8, 12] then
      LKick := 0.34 * Exp(-LStepPhase * 14.0) * Sin(2.0 * Pi * 60.0 * LT);
    LSnare := 0.0;
    if LStep in [4, 12] then
      LSnare := 0.16 * Exp(-LStepPhase * 16.0) * Sin(2.0 * Pi * 200.0 * LT);
    LBass := 0.22 * Exp(-LStepPhase * 4.0) * Sin(2.0 * Pi * (98.0 + 14.0 * (LStep mod 3)) * LT);
    LPad := 0.14 * Sin(2.0 * Pi * 246.94 * LT);
    LLead := 0.0;
    if LStep in [0, 2, 3, 6, 8, 11, 14] then
      LLead := 0.24 * Exp(-LStepPhase * 5.0) * Sin(2.0 * Pi * (329.63 + 55.0 * (LStep mod 5)) * LT);
    LSmp := SmallInt(Round(Max(-0.92, Min(0.92, LKick + LSnare + LBass + LPad + LLead)) * 30000.0));
    LPcm[Integer(F) * 2] := LSmp;
    LPcm[Integer(F) * 2 + 1] := LSmp;
  end;
  LHdr := WavePcm16Header(CSr, 2, LTotalFrames);
  LStream := TFileStream.Create(APath, fmCreate);
  try
    LStream.WriteBuffer(LHdr[0], Length(LHdr));
    LStream.WriteBuffer(LPcm[0], Length(LPcm) * SizeOf(SmallInt));
  finally
    LStream.Free;
  end;
end;

procedure TestG1DomainHonesty;
var
  LModel: TWfcSequenceModel;
  LObs: TWfcSequenceSamples;
  LDeps: TWfcStringArray;
  LDirs: TWfcEditDirectives;
  LInspEmpty, LInspUnavail, LInspValid: TWfcCellInspection;
  I, LS0, LS1, LS2: Integer;
begin
  { Train a strict linear 2-component sequence model: A->B->C and D->E->F
    so Prev=A and Next=F have ZERO valid seam-compatible middle states! }
  SetLength(LObs, 2);
  LObs[0] := MakeWfcSequenceSample(['wme1:1:60', 'wme1:1:62', 'wme1:1:64']);
  LObs[1] := MakeWfcSequenceSample(['wme1:1:70', 'wme1:1:72', 'wme1:1:74']);
  LModel := LearnSequenceModelCorpus(LObs, 2, wmbOpen);
  try
    LS0 := -1; LS1 := -1; LS2 := -1;
    for I := 0 to LModel.StateCount - 1 do
    begin
      if (LS0 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:60') then LS0 := I;
      if (LS1 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:64') then LS1 := I;
      if (LS2 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:74') then LS2 := I;
    end;
    LDeps := nil; LDirs := nil;

    LInspValid := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, LS0, LS1, LDirs);
    Check((LInspValid.DomainSource = 'inferred_neighbor_seam') and (not LInspValid.HasSeamContradiction) and
          (Length(LInspValid.DomainBefore) = 1) and (LInspValid.DomainBefore[0].Token = 'wme1:1:62'),
      'G1 compatible seam neighbors infer exact 1-state domain without widening');

    LInspEmpty := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, LS0, LS2, LDirs);
    Check((LInspEmpty.DomainSource = 'inferred_neighbor_seam') and LInspEmpty.HasSeamContradiction and
          (Length(LInspEmpty.DomainBefore) = 0),
      'G1 empty seam intersection reports has_seam_contradiction=True and domain_before=0 (no silent widen)');

    LInspUnavail := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, -1, -1, LDirs);
    Check((LInspUnavail.DomainSource = 'unavailable') and (not LInspUnavail.HasSeamContradiction) and
          (Length(LInspUnavail.DomainBefore) = 0),
      'G1 missing neighbor states report domain_source=unavailable and domain_before=0 (no silent widen)');
  finally
    LModel.Free;
  end;
end;

procedure TestDirectionScriptCodec;
var
  LScript, LScript2: TWfcEditScript;
  LErr, LFormatted: String;
  LOk: Boolean;
begin
  WriteLn('=== Test 1 (G2): Portable WFC Direction Script Parser & Formatter ===');
  LOk := ParseWfcDirectionScript(
    '// Example WFC direction script'#10 +
    'seed 7777;'#10 +
    'prefer lead bars 2..5 pitch 60..76 weight 6 label "bright_lead";'#10 +
    'lock bass bars 0..3 pitch 36..52 label "low_bass";'#10 +
    'forbid snare bars 4..5 active label "breakdown_tacet";',
    LScript, LErr);
  Check(LOk and (LErr = ''), 'Direction script parses valid multi-clause input: ' + LErr);
  Check(LScript.Seed = 7777, 'Direction script captures seed=7777');
  Check(Length(LScript.Directives) = 3, 'Direction script parses 3 directives');
  Check((LScript.Directives[0].Strength = wcsPrefer) and
        (LScript.Directives[0].Kind = wdkPitchRange) and
        (LScript.Directives[0].StartBar = 2) and (LScript.Directives[0].EndBar = 5) and
        (LScript.Directives[0].MinPitch = 60) and (LScript.Directives[0].MaxPitch = 76) and
        (LScript.Directives[0].Weight = 6) and
        (LScript.Directives[0].LabelText = 'bright_lead'),
    'Directive 0 captures prefer/pitch/bars/weight/label');
  Check((LScript.Directives[1].Strength = wcsLock) and
        (LScript.Directives[1].RoleOrProvider = 'bass'),
    'Directive 1 captures lock bass');
  Check((LScript.Directives[2].Strength = wcsForbid) and
        (LScript.Directives[2].Density = wddActive),
    'Directive 2 captures forbid snare active');

  LFormatted := FormatWfcDirectionScript(LScript);
  LOk := ParseWfcDirectionScript(LFormatted, LScript2, LErr);
  Check(LOk and (Length(LScript2.Directives) = 3) and (LScript2.Seed = 7777),
    'Formatted direction script round-trips cleanly');

  LOk := ParseWfcDirectionScript('lock unknown_instrument bars 0..2 active;', LScript2, LErr);
  Check((not LOk) and (LErr <> ''), 'Parser rejects unknown role with descriptive error');

  LOk := ParseWfcDirectionScript('lock lead bars 5..2 pitch 60..72;', LScript2, LErr);
  Check((not LOk) and (LErr <> ''), 'Parser rejects inverted bar range');
end;

{ Deliberately make the overlay different in every voice so that accidental
  edits cannot hide behind two identical solver choices. }
procedure TestPerformedScope(const ACatalog: String; const AOverlayCells: Integer;
  const AHoldAcrossEnd: Boolean = False);
var
  LBase, LOverlay, LStream: TStream;
  LResult: TJSONObject;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LSpans: TStudioFrameSpans;
  LParts: TStudioInpaintPartFlags;
  LChanged, LStart, LEnd, LFrame: Int64;
  I, P, LExpected: Integer;

  procedure WriteNotes(const AStream: TStream; const ACount, APitch: Integer);
  var
    C: TMusicDecisionChunk;
    W: TMusicDecisionWriter;
    J, K: Integer;
  begin
    C := Default(TMusicDecisionChunk);
    C.Version := MusicDecisionVersion;
    SetLength(C.Previous, 3);
    SetLength(C.Cells, ACount);
    for J := 0 to ACount - 1 do
    begin
      C.Cells[J].FrameCount := 4000 div ACount;
      SetLength(C.Cells[J].Parts, 3);
      for K := 0 to 2 do
      begin
        C.Cells[J].Parts[K].Action := caAttack;
        SetLength(C.Cells[J].Parts[K].Tones, 1);
        C.Cells[J].Parts[K].Tones[0].Pitch := APitch + K;
        C.Cells[J].Parts[K].Tones[0].Velocity := 85;
      end;
    end;
    if AHoldAcrossEnd and (AStream = LBase) then
      C.Cells[3].Parts[0].Action := caHold;
    W := TMusicDecisionWriter.Create(AStream);
    try
      W.Append(C);
      W.Seal;
    finally
      W.Free;
    end;
    AStream.Position := 0;
  end;

begin
  LParts := Default(TStudioInpaintPartFlags);
  LParts[0] := True;
  LParts[2] := True;
  SetLength(LSpans, 2);
  LSpans[0].StartFrame := 2000;
  LSpans[0].EndFrame := 3000;
  LSpans[0].Parts[0] := True;
  LSpans[1].StartFrame := 1000;
  LSpans[1].EndFrame := 2000;
  LSpans[1].Parts[2] := True;
  LBase := TMemoryStream.Create;
  LOverlay := TMemoryStream.Create;
  LResult := nil;
  LStream := nil;
  LReader := nil;
  try
    WriteNotes(LBase, 4, 48);
    WriteNotes(LOverlay, AOverlayCells, 60);
    LResult := SpliceStudioDecisionJournal(ACatalog, 'm5-wfc-base',
      '-scope' + IntToStr(AOverlayCells) + '-' + IntToStr(Ord(AHoldAcrossEnd)),
      LBase, LOverlay, LParts, 1000, 3000, False, False, LChanged, LStart, LEnd,
      nil, nil, False, nil, LSpans);
    LStream := OpenStudioDecisionJournal(ACatalog, LResult);
    LReader := TMusicDecisionReader.Create(LStream);
    LFrame := 0;
    while LReader.TryNext(LChunk) do
      for I := 0 to High(LChunk.Cells) do
      begin
        for P := 0 to 2 do
        begin
          LExpected := 48 + P;
          if ((P = 2) and (LFrame >= 1000) and (LFrame < 2000)) or
             ((P = 0) and (not AHoldAcrossEnd) and (LFrame >= 2000) and (LFrame < 3000)) then
            LExpected := 60 + P;
          if AHoldAcrossEnd and (P = 0) and (LFrame = 3000) then
            Check(LChunk.Cells[I].Parts[P].Action = caHold,
              'G2 a sustained note continuing beyond an edit stays a hold');
          Check((Length(LChunk.Cells[I].Parts[P].Tones) = 1) and
            (LChunk.Cells[I].Parts[P].Tones[0].Pitch = LExpected),
            Format('G2 performed scope at frame %d, part %d, overlay cells %d', [LFrame, P, AOverlayCells]));
        end;
        Inc(LFrame, LChunk.Cells[I].FrameCount);
      end;
    Check(LFrame = 4000, 'G2 performed scope preserves the full clock');
  finally
    LReader.Free;
    LStream.Free;
    LResult.Free;
    LOverlay.Free;
    LBase.Free;
  end;
end;

procedure TestG1G2G3EndToEnd(const ARoot: String);
var
  LCatalog, LLibDir, LWavPath: String;
  LDisc, LEntry, LWrite, LPl, LItem, LClip, LProj: TJSONObject;
  LJobReq, LInst, LMg, LEnq, LBaseJob, LEditJobA, LEditJobB, LRecovJob: TJSONObject;
  LGraphLead, LGraphBass, LGraphL2, LGraphL3, LGraphChild, LSelCell, LEvalReq, LEvalRes, LBuiltReq: TJSONObject;
  LBaseMasterSha, LBasePartSha, LEditPartSha: String;
  LBaseMasterAfter: String;
  LPasses, LLanes, LHardArr, LConfRules, LTestSecs, LBarStarts, LBarEnds: TJSONArray;
  LPassIdsSeen: TStringList;
  LUniquePassIds, LHasL2Pass, LHasL3Pass, LMonoSecs: Boolean;
  LPassIdStr: String;
  LTrace: TSourceActivityReport;
  I, J, LRuleN, LCellIdx: Integer;
  LFoundHigh, LFoundLow, LAllUnrelatedExact, LRejected, LGapExact: Boolean;
  LScriptN, LDecodedN: TWfcEditScript;
  LBigScript, LDecodeErr, LRecovShaA, LRecovShaB: String;
  LDisjJob, LRecovJob2, LRuleReq, LRuleEval, LRuleBuilt, LNoteEditObj: TJSONObject;
  LBaseDecStream, LDisjDecStream: TFileStream;
  LBaseReader, LDisjReader: TMusicDecisionReader;
  LBaseChunk, LDisjChunk: TMusicDecisionChunk;
  LBaseToksLead, LDisjToksLead: array of String;
  LTestPolIn, LTestPolOut: TInstrumentalProviderPolicies;
  LTestParts: array[0..5] of Boolean;
  LTestS, LTestE: Integer;
  LTestHarm, LTestRhy: Boolean;
  LBaseLeadTok: String;
begin
  WriteLn('=== Test 2 (G1/G2/G3): WFC Graph Inspection, Soft/Hard Edits, Contradictions & Recovery ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'library';
  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'wfc' + PathDelim + 'wfc_seed.wav';
  ForceDirectories(LCatalog);
  WriteSyntheticTrackWav(LWavPath);

  LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
  LProj := nil; LBaseJob := nil; LEditJobA := nil; LEditJobB := nil; LRecovJob := nil;
  LGraphLead := nil; LGraphBass := nil; LGraphL2 := nil; LGraphL3 := nil; LGraphChild := nil;
  try
    Check(LDisc.Arrays['entries'].Count >= 1, 'G1 discovered synthetic WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];
    LClip := TJSONObject.Create([
      'start_frame', Int64(0),
      'end_frame', LEntry.Int64s['frame_count'],
      'included', True,
      'classifications', TJSONArray.Create(['synthetic'])]);
    LItem := TJSONObject.Create([
      'kind', 'library',
      'id', LEntry.Strings['entry_id'],
      'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
      'discovery_revision', LDisc.Integers['revision'],
      'title', 'wfc_seed',
      'sample_rate', LEntry.Int64s['sample_rate'],
      'frame_count', LEntry.Int64s['frame_count'],
      'influence', 4,
      'extent', 'clips',
      'clips', TJSONArray.Create([LClip])]);
    LPl := TJSONObject.Create(['format', StudioPlaylistFormat, 'items', TJSONArray.Create([LItem])]);
    LWrite := TJSONObject.Create([
      'format', StudioProjectWriteFormat,
      'project_id', 'm5-wfc-proj',
      'expected_revision', 0,
      'name', 'Milestone 5 WFC Edit Test',
      'style_intent', '',
      'learning_mode', 'instrumental',
      'sources', TJSONArray.Create,
      'playlist', LPl]);
    try
      LProj := SaveStudioProject(LCatalog, LWrite);
    finally
      LWrite.Free;
    end;

    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['analog-bass', 'electric-piano', 'soft-lead']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', 'pythian.studio.job.write.v1',
      'job_id', 'm5-wfc-base',
      'kind', 'instrumental_generate',
      'project_id', LProj.Strings['project_id'],
      'project_revision', LProj.Integers['revision'],
      'project_snapshot_sha256', LProj.Strings['snapshot_sha256'],
      'duration_ms', Int64(12000),
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-base', LLibDir);
    LBaseJob := ReadStudioJob(LCatalog, 'm5-wfc-base');
    Check(LBaseJob.Strings['status'] = 'completed', 'G1 base track completed');
    LBaseMasterSha := LBaseJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];

    { G1: Inspect WFC graph on Lead and Bass }
    LGraphLead := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 2, -1, 'lead');
    LGraphBass := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 0, 0, 'bass');
    Check(LGraphLead.Strings['format'] = StudioWfcGraphFormat, 'G1 graph format matches contract');
    LPasses := LGraphLead.Arrays['passes'];
    LLanes := LGraphLead.Arrays['lanes'];
    Check(LPasses.Count >= 9, 'G1 exposes all Graph 1 + multi-graph passes (>= 9)');
    Check(LLanes.Count >= 8, 'G1 exposes synchronized role lanes');
    Check(LGraphLead.Find('selected_cell') <> nil, 'G1 returns selected_cell inspection');
    Check(LGraphLead.Get('selected_pass_id', '') = 'graph1.voice.lead', 'G1 emits selected_pass_id=graph1.voice.lead');
    Check((LGraphLead.Objects['selected_cell'].Get('domain_source', '') = 'inferred_neighbor_seam') and
          (not LGraphLead.Objects['selected_cell'].Get('has_seam_contradiction', True)),
      'G1 selected_cell exposes honest domain_source and has_seam_contradiction=False');

    LPassIdsSeen := TStringList.Create;
    try
      LUniquePassIds := True; LHasL2Pass := False; LHasL3Pass := False;
      for I := 0 to LPasses.Count - 1 do
      begin
        LPassIdStr := LPasses.Objects[I].Get('pass_id', '');
        if (LPassIdStr = '') or (LPassIdsSeen.IndexOf(LPassIdStr) >= 0) then
          LUniquePassIds := False;
        LPassIdsSeen.Add(LPassIdStr);
        if LPassIdStr = 'layer2.production_graph' then LHasL2Pass := True;
        if LPassIdStr = 'layer3.phrase_graph' then LHasL3Pass := True;
      end;
      Check(LUniquePassIds, 'G1 every pass carries a non-empty unique pass_id');
    finally
      LPassIdsSeen.Free;
    end;
    if LHasL2Pass then
    begin
      LGraphL2 := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 1, -1, 'form', 'layer2.production_graph');
      Check((LGraphL2.Get('selected_pass_id', '') = 'layer2.production_graph') and
            (LGraphL2.Objects['selected_cell'].Get('provider_key', '') = 'layer2.production_graph') and
            (LGraphL2.Objects['selected_cell'].Get('choice_source', '') = 'recorded_collapse') and
            (LGraphL2.Objects['selected_cell'].Get('domain_source', '') = 'unrecorded') and
            (LGraphL2.Objects['selected_cell'].Get('domain_before_count', -1) = 0) and
            (LGraphL2.Objects['selected_cell'].Get('domain_after_count', -1) = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['domain_before'].Count = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['domain_after'].Count = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['valid_alternatives'].Count = 0) and
            (not LGraphL2.Objects['selected_cell'].Get('state_count_recorded', True)) and
            (LGraphL2.Objects['selected_cell'].Get('bar_count', 0) > 0) and
            (LGraphL2.Objects['selected_cell'].Find('catalog_preview') <> nil),
        'G1 Layer 2 separates recorded_collapse winner from unrecorded per-cell domain and reports bar_count + catalog_preview');
    end;
    if LHasL3Pass then
    begin
      LGraphL3 := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 1, -1, 'lead', 'layer3.phrase_graph');
      Check((LGraphL3.Get('selected_pass_id', '') = 'layer3.phrase_graph') and
            (LGraphL3.Objects['selected_cell'].Get('provider_key', '') = 'layer3.phrase_graph') and
            (LGraphL3.Objects['selected_cell'].Get('provider_key', '') <> LGraphLead.Objects['selected_cell'].Get('provider_key', '')) and
            (LGraphL3.Objects['selected_cell'].Get('choice_source', '') = 'recorded_collapse') and
            (LGraphL3.Objects['selected_cell'].Get('domain_source', '') = 'unrecorded') and
            (LGraphL3.Objects['selected_cell'].Get('domain_before_count', -1) = 0) and
            (LGraphL3.Objects['selected_cell'].Get('domain_after_count', -1) = 0) and
            (LGraphL3.Objects['selected_cell'].Arrays['valid_alternatives'].Count = 0) and
            (not LGraphL3.Objects['selected_cell'].Get('state_count_recorded', True)) and
            (LGraphL3.Objects['selected_cell'].Find('catalog_preview') <> nil),
        'G1 Layer 3 separates recorded_collapse winner from unrecorded per-cell domain and reports phrase_count + catalog_preview');
    end;
    LBarStarts := LGraphLead.Arrays['bar_start_secs'];
    LBarEnds := LGraphLead.Arrays['bar_end_secs'];
    LMonoSecs := (LBarStarts.Count >= 4) and (LBarEnds.Count = LBarStarts.Count);
    if LMonoSecs then
      for I := 0 to LBarStarts.Count - 1 do
      begin
        if LBarEnds.Floats[I] < LBarStarts.Floats[I] then LMonoSecs := False;
        if (I > 0) and (LBarStarts.Floats[I] < LBarStarts.Floats[I - 1]) then LMonoSecs := False;
      end;
    Check(LMonoSecs, 'G1 emits monotonic tempo-synced bar_start_secs and bar_end_secs');
    LSelCell := LGraphLead.Objects['selected_cell'];
    Check(LSelCell.Strings['provider_key'] = 'voice:lead', 'G1 lead inspection resolves voice:lead');
    Check(LSelCell.Integers['bar_index'] = 2, 'G1 bar=2 resolves bar_index=2');
    Check(LSelCell.Integers['domain_before_count'] > 0, 'G1 computes real seam-compatible domain_before (> 0)');
    Check(LSelCell.Integers['domain_after_count'] = LSelCell.Integers['domain_before_count'],
      'G1 unconstrained domain_after matches domain_before');
    Check(LSelCell.Arrays['dependencies'].Count >= 2, 'G1 lead pass reports explicit dependencies');
    Check(LSelCell.Strings['chosen_token'] <> '', 'G1 reports chosen WFC token');
    Check(LSelCell.Int64s['cell_end_frame'] > LSelCell.Int64s['cell_start_frame'],
      'G1 reports synchronized frame span for transport alignment');
    Check(LGraphBass.Objects['selected_cell'].Strings['provider_key'] = 'voice:bass',
      'G1 bass inspection resolves voice:bass');

    { G2-a: Soft exception check (preference outside learned pitch range keeps solve valid) }
    LEvalReq := TJSONObject.Create([
      'wfc_script', 'prefer lead bars 2..3 pitch 120..127 weight 8 label "ultra_high_pref";',
      'origin', 'pascal']);
    try
      LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
      try
        Check(LEvalRes.Booleans['valid'], 'G2 soft exception remains valid=true');
        Check(not LEvalRes.Booleans['has_hard_contradiction'], 'G2 soft exception has_hard_contradiction=false');
        Check(LEvalRes.Booleans['has_soft_exceptions'], 'G2 soft exception surfaces has_soft_exceptions=true');
        Check((LEvalRes.Arrays['soft_exceptions'].Count >= 1) and
              (LEvalRes.Arrays['soft_exceptions'].Objects[0].Strings['rule_label'] = 'ultra_high_pref'),
          'G2 soft exception cites exact preference rule label');
      finally
        LEvalRes.Free;
      end;
    finally
      LEvalReq.Free;
    end;

    { G2-b: Targeted WFC direction edit (two identical runs -> bit-identical replay + untouched stems) }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-edit-a',
      'wfc_script', 'prefer lead bars 2..3 active weight 6 label "active_lead_pref";',
      'seed', 7777,
      'origin', 'pascal']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check((LBuiltReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'],
        'G2 valid WFC direction builds canonical instrumental_regenerate payload');
      LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
      LEnq.Free;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-edit-a', LLibDir);
    LEditJobA := ReadStudioJob(LCatalog, 'm5-wfc-edit-a');
    Check(LEditJobA.Strings['status'] = 'completed', 'G2 targeted WFC edit A completed');
    Check(LEditJobA.Objects['results'].Find('wfc_edit_trail') <> nil,
      'G2 emits wfc_edit_trail on results');
    Check(LEditJobA.Objects['results'].Objects['edit_report'].Find('wfc_edit_trail') <> nil,
      'G2 emits wfc_edit_trail on edit_report');

    { Verify deterministic replay on second run with identical seed/script }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-edit-b',
      'wfc_script', 'prefer lead bars 2..3 active weight 6 label "active_lead_pref";',
      'seed', 7777,
      'origin', 'mcp']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
      LEnq.Free;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-edit-b', LLibDir);
    LEditJobB := ReadStudioJob(LCatalog, 'm5-wfc-edit-b');
    Check(LEditJobB.Strings['status'] = 'completed', 'G2 targeted WFC edit B completed');
    Check(LEditJobA.Objects['results'].Objects['decisions'].Strings['sha256'] =
          LEditJobB.Objects['results'].Objects['decisions'].Strings['sha256'],
      'G2 native/pascal and mcp WFC edits produce bit-identical decision journals for same seed');
    Check(LEditJobA.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'] =
          LEditJobB.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'],
      'G2 native/pascal and mcp WFC edits produce bit-identical WAV output for same seed');

    { Verify every unarmed part (0=bass, 1=harmony, 3=kick, 4=snare, 5=hat) is bit-identical to parent }
    LAllUnrelatedExact := True;
    for I := 0 to 5 do
    begin
      if I = 2 then Continue; { Lead was armed }
      LBasePartSha := LBaseJob.Objects['results'].Arrays['parts'].Objects[I].Get('wav_sha256', LBaseJob.Objects['results'].Arrays['parts'].Objects[I].Get('sha256', ''));
      LEditPartSha := LEditJobA.Objects['results'].Arrays['parts'].Objects[I].Get('wav_sha256', LEditJobA.Objects['results'].Arrays['parts'].Objects[I].Get('sha256', ''));
      if LBasePartSha <> LEditPartSha then
      begin
        LAllUnrelatedExact := False;
        WriteLn('  [INFO] Part ', I, ' differed: ', LBasePartSha, ' vs ', LEditPartSha);
      end;
    end;
    Check(LAllUnrelatedExact, 'G2 all 5 unarmed stems remain 100% bit-identical to parent');

    { Verify TraceStudioJobSourceActivity works on regenerated child take (ReadStudioJob fallback) }
    LTrace := TraceStudioJobSourceActivity(LCatalog, 'm5-wfc-edit-a');
    Check(Length(LTrace.Stages) > 0, 'G2 TraceStudioJobSourceActivity traces regenerated child job cleanly');

    { G3: Genuinely impossible hard contradiction -> reject cleanly, preserve parent, recover asymmetrically }
    LCellIdx := 16;
    for I := 16 to 31 do
    begin
      LRuleEval := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', -1, I, 'lead');
      try
        if (LRuleEval.Find('selected_cell') <> nil) and
           (LRuleEval.Objects['selected_cell'].Strings['chosen_human'] <> 'Rest') then
        begin
          LCellIdx := I;
          Break;
        end;
      finally
        LRuleEval.Free;
      end;
    end;
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-impossible',
      'wfc_script', Format('lock lead cells %d..%d active label "high_lock"; lock lead cells %d..%d rest label "low_lock";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check(LBuiltReq = nil, 'G3 impossible lock pair returns nil job request (blocks mutation)');
      Check((LEvalRes <> nil) and (not LEvalRes.Booleans['valid']) and
            LEvalRes.Booleans['has_hard_contradiction'],
        'G3 impossible lock pair reports valid=false & has_hard_contradiction=true');
      LHardArr := LEvalRes.Arrays['hard_contradictions'];
      Check(LHardArr.Count >= 1, 'G3 reports at least one structured hard contradiction');
      LFoundHigh := False;
      LFoundLow := False;
      if LHardArr.Count > 0 then
      begin
        LConfRules := LHardArr.Objects[0].Arrays['conflicting_rules'];
        for I := 0 to LConfRules.Count - 1 do
        begin
          if Pos('high_lock', LConfRules.Strings[I]) > 0 then LFoundHigh := True;
          if Pos('low_lock', LConfRules.Strings[I]) > 0 then LFoundLow := True;
        end;
        Check(LHardArr.Objects[0].Strings['suggested_relaxation'] <> '',
          'G3 contradiction provides actionable suggested_relaxation');
      end;
      Check(LFoundHigh and LFoundLow, 'G3 contradiction cites BOTH high_lock and low_lock');
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;

    { Confirm last valid audition (m5-wfc-base) is untouched }
    FreeAndNil(LBaseJob);
    LBaseJob := ReadStudioJob(LCatalog, 'm5-wfc-base');
    LBaseMasterAfter := LBaseJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    Check(LBaseMasterAfter = LBaseMasterSha, 'G3 last valid audition remains bit-identical after conflict');

    { Deterministic asymmetric recovery: keep high_lock HARD (lock active)
      and relax ONLY its opposing lock (low_lock -> prefer rest); verify recovered audio & deterministic replay. }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-recovered',
      'wfc_script', Format('lock lead cells %d..%d active label "kept_hard_lock"; prefer lead cells %d..%d rest weight 4 label "relaxed_opponent_pref";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check((LBuiltReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'] and
            (not LEvalRes.Booleans['has_hard_contradiction']) and
            (LEvalRes.Integers['effective_rule_count'] = 2),
        'G3 keeping one lock hard and relaxing only its opponent recovers cleanly with 2 rules');
      if LBuiltReq <> nil then
      begin
        LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
        LEnq.Free;
      end;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-recovered', LLibDir);
    LRecovJob := ReadStudioJob(LCatalog, 'm5-wfc-recovered');
    Check(LRecovJob.Strings['status'] = 'completed', 'G3 asymmetric recovered edit completes cleanly');
    LRecovShaA := LRecovJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];

    { Repeat asymmetric recovery -> bit-identical deterministic WAV }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-recovered-rep',
      'wfc_script', Format('lock lead cells %d..%d active label "kept_hard_lock"; prefer lead cells %d..%d rest weight 4 label "relaxed_opponent_pref";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil; LBuiltReq := nil; LRecovJob2 := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      if LBuiltReq <> nil then
      begin
        LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
        LEnq.Free;
      end;
    finally
      LBuiltReq.Free; LEvalRes.Free; LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-recovered-rep', LLibDir);
    LRecovJob2 := ReadStudioJob(LCatalog, 'm5-wfc-recovered-rep');
    try
      LRecovShaB := LRecovJob2.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
      Check((LRecovJob2.Strings['status'] = 'completed') and (LRecovShaA = LRecovShaB),
        'G3 asymmetric recovered edit replays deterministically bit-identical');
    finally
      LRecovJob2.Free;
    end;

    { G2 Scope Validation: unknown section, ambiguous role, out-of-range bars, inclusive end_bar & 1-bar section }
    WriteLn('=== Test 3 (G2 Scope & Single-Source Rules): Strict Ranges, Disjoint Gaps, 1/33/64 Rules ===');
    LRejected := False;
    LEvalReq := TJSONObject.Create(['wfc_script', 'prefer lead section nonexistent active weight 6;']);
    try
      try
        LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
        LEvalRes.Free;
      except
        on EAudio do LRejected := True;
      end;
    finally
      LEvalReq.Free;
    end;
    Check(LRejected, 'G2 rejects unknown section "nonexistent" instead of widening to full song');

    LRejected := False;
    LEvalReq := TJSONObject.Create(['wfc_script', 'prefer lead bars 900..901 active weight 6;']);
    try
      try
        LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
        LEvalRes.Free;
      except
        on EAudio do LRejected := True;
      end;
    finally
      LEvalReq.Free;
    end;
    Check(LRejected, 'G2 rejects out-of-range bars 900..901 instead of clamping to last cell');

    { Verify inclusive section end_bar contract: bars 8..19 -> cells 64..159, 1-bar section -> 8 cells, ambiguous role rejected }
    LTestSecs := TJSONArray.Create([
      TJSONObject.Create(['section_id', 'sec-1-theme_a', 'role', 'theme_a', 'start_bar', 4, 'end_bar', 7]),
      TJSONObject.Create(['section_id', 'sec-2-contrast_b', 'role', 'contrast_b', 'start_bar', 8, 'end_bar', 19]),
      TJSONObject.Create(['section_id', 'sec-3-theme_a_ret', 'role', 'theme_a', 'start_bar', 20, 'end_bar', 23]),
      TJSONObject.Create(['section_id', 'sec-4-onebar', 'role', 'outro', 'start_bar', 24, 'end_bar', 24])
    ]);
    try
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section sec-2-contrast_b active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              (LDecodedN.Directives[0].StartBar = 8) and (LDecodedN.Directives[0].EndBar = 19),
          'G2 inclusive section sec-2-contrast_b resolves exact bars 8..19 (cells 64..159)');
        Check(TryResolveDirectiveCellSpan(LDecodedN.Directives[0], 8, 216, LTestS, LTestE, LDecodeErr) and
              (LTestS = 64) and (LTestE = 159),
          Format('G2 sec-2-contrast_b spans exact cells 64..159 (got %d..%d)', [LTestS, LTestE]));
      finally
        LRuleReq.Free;
      end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead bars 1..2 section sec-2-contrast_b active weight 6;']);
      try
        Check(not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
          (Pos('conflicts', LDecodeErr) > 0), 'G2 refuses mismatched section and bars');
        LRuleReq.Strings['wfc_script'] := 'prefer lead section sec-2-contrast_b bars 8..19 active weight 6;';
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr),
          'G2 accepts previously resolved section bounds');
      finally
        LRuleReq.Free;
      end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section sec-4-onebar active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              TryResolveDirectiveCellSpan(LDecodedN.Directives[0], 8, 216, LTestS, LTestE, LDecodeErr) and
              (LTestS = 192) and (LTestE = 199),
          Format('G2 1-bar section sec-4-onebar spans exact 8 cells 192..199 (got %d..%d)', [LTestS, LTestE]));
      finally
        LRuleReq.Free;
      end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section theme_a active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('Ambiguous', LDecodeErr) > 0) and
              (Pos('sec-1-theme_a', LDecodeErr) > 0) and
              (Pos('sec-3-theme_a_ret', LDecodeErr) > 0),
          'G2 rejects ambiguous section role and lists exact matching section_ids: ' + LDecodeErr);
      finally
        LRuleReq.Free;
      end;
    finally
      LTestSecs.Free;
    end;

    { Verify composition_sections[].kind (actual studio schema key) + strict negative/partial/non-int JSON bounds }
    LTestSecs := TJSONArray.Create([
      TJSONObject.Create(['section_id', 'sec-k-1', 'kind', 'theme_a', 'start_bar', 0, 'end_bar', 3]),
      TJSONObject.Create(['section_id', 'sec-k-2', 'kind', 'contrast_b', 'start_bar', 4, 'end_bar', 7]),
      TJSONObject.Create(['section_id', 'sec-k-3', 'kind', 'theme_a', 'start_bar', 8, 'end_bar', 11])
    ]);
    try
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section contrast_b active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              (LDecodedN.Directives[0].StartBar = 4) and (LDecodedN.Directives[0].EndBar = 7),
          'G2 resolves unique composition_sections[].kind ("contrast_b") to exact bars 4..7');
      finally
        LRuleReq.Free;
      end;
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section theme_a active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('Ambiguous', LDecodeErr) > 0) and
              (Pos('sec-k-1', LDecodeErr) > 0) and (Pos('sec-k-3', LDecodeErr) > 0),
          'G2 rejects ambiguous composition_sections[].kind ("theme_a") with matching IDs');
      finally
        LRuleReq.Free;
      end;
    finally
      LTestSecs.Free;
    end;

    { Strict JSON bound rejection: start_bar=-2/end_bar=-2, partial unset, fractional bound }
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', -2, 'end_bar', -2, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects negative JSON bounds start_bar=-2, end_bar=-2 instead of defaulting to full song');
    finally
      LRuleReq.Free;
    end;
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', -1, 'end_bar', 3, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects partial unset JSON bounds start_bar=-1, end_bar=3');
    finally
      LRuleReq.Free;
    end;
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_cell', 1.5, 'end_cell', 4, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects fractional JSON cell bound start_cell=1.5');
    finally
      LRuleReq.Free;
    end;

    { Verify single-authoritative representation: dual wfc_script + wfc_directives rejected; 1, 33, 64 rules keep exact count }
    LRuleReq := TJSONObject.Create([
      'wfc_script', 'prefer lead bars 1..1 active weight 6;',
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', 1, 'end_bar', 1, 'density', 'active', 'weight', 6])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects ambiguous payload containing both wfc_script and wfc_directives');
    finally
      LRuleReq.Free;
    end;

    for LRuleN in [1, 33, 64] do
    begin
      LBigScript := 'seed 4242;'#10;
      for I := 1 to LRuleN do
        LBigScript := LBigScript + Format('prefer lead bars 1..1 active weight 5 label "r_%d";'#10, [I]);
      LRuleReq := TJSONObject.Create(['wfc_script', LBigScript, 'origin', 'mcp']);
      LRuleEval := nil; LRuleBuilt := nil;
      try
        LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
        Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and (LRuleEval.Integers['effective_rule_count'] = LRuleN),
          Format('G2 %d-rule preview builds cleanly with exact effective_rule_count=%d', [LRuleN, LRuleN]));
        LNoteEditObj := LRuleBuilt.Objects['note_edit'];
        Check((LNoteEditObj.Find('wfc_script') = nil) and
              (LNoteEditObj.Find('wfc_script_display') <> nil) and
              (LNoteEditObj.Arrays['wfc_directives'].Count = LRuleN),
          Format('G2 %d-rule queued note_edit stores only authoritative wfc_directives + display text', [LRuleN]));
        Check(DecodeWfcEditScriptJSON(LNoteEditObj, nil, LScriptN, LDecodeErr) and
              (Length(LScriptN.Directives) = LRuleN) and
              (LScriptN.Seed = 4242) and
              (LScriptN.Directives[0].Origin = 'mcp') and
              (LScriptN.Directives[0].Weight = 5),
          Format('G2 %d-rule worker decode preserves exact count, seed, origin & weight (no doubling)', [LRuleN]));
      finally
        LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
      end;
    end;

    { 65 rules rejected }
    LBigScript := '';
    for I := 1 to 65 do
      LBigScript := LBigScript + Format('prefer lead bars 1..1 active weight 5 label "r_%d";'#10, [I]);
    LRuleReq := TJSONObject.Create(['wfc_script', LBigScript]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects 65-rule script above 64-rule limit');
    finally
      LRuleReq.Free;
    end;

    { G2 Disjoint spans preserve gap cells bit-exact (bars 1..1 and bars 4..4 -> gap bars 2..3 untouched!) }
    LRuleReq := TJSONObject.Create([
      'job_id', 'm5-wfc-disjoint',
      'wfc_script', 'prefer lead bars 1..1 active weight 6 label "early"; prefer lead bars 4..4 active weight 6 label "late";',
      'seed', 7788,
      'origin', 'pascal']);
    LRuleEval := nil; LRuleBuilt := nil; LDisjJob := nil;
    try
      LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
      Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 2) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 15) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 32) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 39),
        'G2 disjoint edits emit 2 exact non-overlapping resolved_spans (8..15 and 32..39)');
      LEnq := EnqueueStudioJob(LCatalog, LRuleBuilt);
      LEnq.Free;
    finally
      LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-disjoint', LLibDir);
    LDisjJob := ReadStudioJob(LCatalog, 'm5-wfc-disjoint');
    try
      Check(LDisjJob.Strings['status'] = 'completed', 'G2 disjoint-span edit completes cleanly');
      { Compare gap cells 16..31 (bars 2..3) in decisions journal -> must be 100% identical }
      LBaseDecStream := OpenStudioDecisionJournal(LCatalog, LBaseJob.Objects['results'].Objects['decisions']);
      LDisjDecStream := OpenStudioDecisionJournal(LCatalog, LDisjJob.Objects['results'].Objects['decisions']);
      try
        LBaseReader := TMusicDecisionReader.Create(LBaseDecStream);
        LDisjReader := TMusicDecisionReader.Create(LDisjDecStream);
        try
          LBaseToksLead := nil; LDisjToksLead := nil;
          while LBaseReader.TryNext(LBaseChunk) do
            for I := 0 to High(LBaseChunk.Cells) do
            begin
              LCellIdx := Length(LBaseToksLead);
              SetLength(LBaseToksLead, LCellIdx + 1);
              if (Length(LBaseChunk.Cells[I].Parts) > 2) and (Length(LBaseChunk.Cells[I].Parts[2].Tones) > 0) then
                LBaseToksLead[LCellIdx] := IntToStr(Ord(LBaseChunk.Cells[I].Parts[2].Action)) + ':' + IntToStr(LBaseChunk.Cells[I].Parts[2].Tones[0].Pitch)
              else
                LBaseToksLead[LCellIdx] := IntToStr(Ord(LBaseChunk.Cells[I].Parts[2].Action));
            end;
          while LDisjReader.TryNext(LDisjChunk) do
            for I := 0 to High(LDisjChunk.Cells) do
            begin
              LCellIdx := Length(LDisjToksLead);
              SetLength(LDisjToksLead, LCellIdx + 1);
              if (Length(LDisjChunk.Cells[I].Parts) > 2) and (Length(LDisjChunk.Cells[I].Parts[2].Tones) > 0) then
                LDisjToksLead[LCellIdx] := IntToStr(Ord(LDisjChunk.Cells[I].Parts[2].Action)) + ':' + IntToStr(LDisjChunk.Cells[I].Parts[2].Tones[0].Pitch)
              else
                LDisjToksLead[LCellIdx] := IntToStr(Ord(LDisjChunk.Cells[I].Parts[2].Action));
            end;
          LGapExact := (Length(LBaseToksLead) = Length(LDisjToksLead)) and (Length(LBaseToksLead) >= 40);
          if LGapExact then
            for I := 16 to 31 do
              if LBaseToksLead[I] <> LDisjToksLead[I] then
              begin
                LGapExact := False;
                Break;
              end;
          Check(LGapExact, 'G2 disjoint edit preserves gap bars 2..3 (cells 16..31) 100% bit-identical');
        finally
          LDisjReader.Free; LBaseReader.Free;
        end;
      finally
        LDisjDecStream.Free; LBaseDecStream.Free;
      end;
      LGraphChild := InspectStudioWfcGraph(LCatalog, 'm5-wfc-disjoint', 1, 8, 'lead', 'graph1:voice:lead');
      Check((LGraphChild.Find('selected_cell') <> nil) and
            (LGraphChild.Objects['selected_cell'].Arrays['active_constraints'].Count >= 1) and
            (LGraphChild.Objects['selected_cell'].Arrays['active_constraints'].Objects[0].Get('label', '') = 'early'),
        'G1 inspecting edited child job surfaces persisted active_constraints instead of empty list');
    finally
      LDisjJob.Free;
    end;

    { G2/C3 Adjacent & Overlapping Multi-Role Spans:
      1) Overlapping Lead [8..23] + Bass [16..31] decomposes into 3 elementary intervals with exact per-span roles.
      2) Adjacent Lead [8..23] + Bass [24..39] executes strictly per-interval so Lead NEVER changes in [24..39]
         and Bass NEVER changes in [8..23]! }
    LRuleReq := TJSONObject.Create([
      'wfc_script', 'prefer lead cells 8..23 active weight 6 label "ov_lead"; prefer bass cells 16..31 active weight 6 label "ov_bass";',
      'seed', 7791,
      'origin', 'pascal']);
    LRuleEval := nil;
    try
      LRuleEval := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LRuleReq);
      Check((LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 3) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 15) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[2]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 16) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 23) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[2]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Integers['start_cell'] = 24) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Integers['end_cell'] = 31) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Arrays['armed_parts'].Booleans[0]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[2].Arrays['armed_parts'].Booleans[2]),
        'G2/C3 overlapping Lead [8..23] + Bass [16..31] decomposes into 3 exact role-scoped elementary intervals');
    finally
      LRuleEval.Free; LRuleReq.Free;
    end;

    LRuleReq := TJSONObject.Create([
      'job_id', 'm5-wfc-adjacent-roles',
      'wfc_script', 'prefer lead cells 8..23 active weight 8 label "adj_lead"; prefer bass cells 24..39 active weight 8 label "adj_bass";',
      'seed', 7792,
      'origin', 'pascal']);
    LRuleEval := nil; LRuleBuilt := nil; LDisjJob := nil;
    try
      LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
      Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 2) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 23) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[2]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 24) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 39) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[0]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[2]),
        'G2/C3 adjacent Lead [8..23] + Bass [24..39] stays split into 2 role-scoped spans (never merged)');
      LEnq := EnqueueStudioJob(LCatalog, LRuleBuilt);
      LEnq.Free;
    finally
      LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-adjacent-roles', LLibDir);
    LDisjJob := ReadStudioJob(LCatalog, 'm5-wfc-adjacent-roles');
    try
      Check(LDisjJob.Strings['status'] = 'completed', 'G2/C3 adjacent multi-role edit completes cleanly');
      TestPerformedScope(LCatalog, 4);
      TestPerformedScope(LCatalog, 8);
      TestPerformedScope(LCatalog, 4, True);
      TestPerformedScope(LCatalog, 8, True);
      LBaseDecStream := OpenStudioDecisionJournal(LCatalog, LBaseJob.Objects['results'].Objects['decisions']);
      LDisjDecStream := OpenStudioDecisionJournal(LCatalog, LDisjJob.Objects['results'].Objects['decisions']);
      try
        LBaseReader := TMusicDecisionReader.Create(LBaseDecStream);
        LDisjReader := TMusicDecisionReader.Create(LDisjDecStream);
        try
          LBaseToksLead := nil; LDisjToksLead := nil;
          LGapExact := True;
          LCellIdx := 0;
          while LBaseReader.TryNext(LBaseChunk) and LDisjReader.TryNext(LDisjChunk) do
          begin
            if Length(LBaseChunk.Cells) <> Length(LDisjChunk.Cells) then
            begin
              LGapExact := False;
              Break;
            end;
            for I := 0 to High(LBaseChunk.Cells) do
            begin
              { Bass (part 0) MUST be identical outside [24..39]; Lead (part 2) MUST be identical outside [8..23];
                Harmony (part 1) & Drums (parts 3..5) MUST be identical everywhere! }
              for J := 0 to Min(High(LBaseChunk.Cells[I].Parts), High(LDisjChunk.Cells[I].Parts)) do
              begin
                if (J = 0) and (LCellIdx >= 24) and (LCellIdx <= 39) then Continue;
                if (J = 2) and (LCellIdx >= 8) and (LCellIdx <= 23) then Continue;
                if (LBaseChunk.Cells[I].Parts[J].Action <> LDisjChunk.Cells[I].Parts[J].Action) or
                   (Length(LBaseChunk.Cells[I].Parts[J].Tones) <> Length(LDisjChunk.Cells[I].Parts[J].Tones)) or
                   ((Length(LBaseChunk.Cells[I].Parts[J].Tones) > 0) and
                    (LBaseChunk.Cells[I].Parts[J].Tones[0].Pitch <> LDisjChunk.Cells[I].Parts[J].Tones[0].Pitch)) then
                begin
                  LGapExact := False;
                  WriteLn(Format('  UNEXPECTED ROLE MUTATION at cell %d part %d', [LCellIdx, J]));
                  Break;
                end;
              end;
              if not LGapExact then Break;
              Inc(LCellIdx);
            end;
            if not LGapExact then Break;
          end;
          Check(LGapExact and (LCellIdx >= 40),
            'G2/C3 adjacent Lead [8..23] + Bass [24..39] leaves Lead untouched in [24..39], Bass untouched in [8..23], and all other roles untouched everywhere');
        finally
          LDisjReader.Free; LBaseReader.Free;
        end;
      finally
        LDisjDecStream.Free; LBaseDecStream.Free;
      end;
    finally
      LDisjJob.Free;
    end;

    { G3 Alias-Safety Probe: unrelated inherited policy survives CompileWfcEditScriptToPolicies even when aliased }
    SetLength(LTestPolIn, 1);
    LTestPolIn[0] := Default(TInstrumentalProviderPolicy);
    LTestPolIn[0].Key := 'bass';
    SetLength(LTestPolIn[0].Scopes, 1);
    LTestPolIn[0].Scopes[0] := Default(TInstrumentalControlScope);
    LTestPolIn[0].Scopes[0].TicksPerQuarter := 480;
    LTestPolIn[0].Scopes[0].StepTicks := 240;
    LTestPolIn[0].Scopes[0].StartTick := 0;
    LTestPolIn[0].Scopes[0].EndTick := 3840;
    LTestPolIn[0].Scopes[0].Origin := 'inherited_bass_lock';
    LTestPolIn[0].Scopes[0].HasDomain := True;
    SetLength(LTestPolIn[0].Scopes[0].AllowedTokens, 1);
    LTestPolIn[0].Scopes[0].AllowedTokens[0] := 'wme1:1:r';
    LBaseLeadTok := LSelCell.Strings['chosen_token'];
    LScriptN := Default(TWfcEditScript);
    LScriptN.Origin := 'operator';
    SetLength(LScriptN.Directives, 0);
    { Test both aliased and separate output variables }
    LTestPolOut := nil;
    CompileWfcEditScriptToPolicies([], [], 480, 240, 8, 48, LScriptN, LTestPolIn, LTestPolOut,
      LTestS, LTestE, LTestParts, LTestHarm, LTestRhy);
    Check((Length(LTestPolOut) = 1) and (LTestPolOut[0].Key = 'bass') and
          (Length(LTestPolOut[0].Scopes) = 1) and (LTestPolOut[0].Scopes[0].Origin = 'inherited_bass_lock'),
      'G3 separate output preserves unrelated inherited hard lock');
    CompileWfcEditScriptToPolicies([], [], 480, 240, 8, 48, LScriptN, LTestPolIn, LTestPolIn,
      LTestS, LTestE, LTestParts, LTestHarm, LTestRhy);
    Check((Length(LTestPolIn) = 1) and (LTestPolIn[0].Key = 'bass') and
          (Length(LTestPolIn[0].Scopes) = 1) and (LTestPolIn[0].Scopes[0].Origin = 'inherited_bass_lock') and
          (LBaseLeadTok <> ''),
      'G3 aliased CompileWfcEditScriptToPolicies also preserves unrelated inherited hard lock');
  finally
    LGraphChild.Free;
    LGraphL3.Free;
    LGraphL2.Free;
    LGraphBass.Free;
    LGraphLead.Free;
    LRecovJob.Free;
    LEditJobB.Free;
    LEditJobA.Free;
    LBaseJob.Free;
    LProj.Free;
    LDisc.Free;
  end;
end;

var
  LRoot: String;
begin
  if ParamCount >= 1 then
    LRoot := ParamStr(1)
  else
    LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_m5_wfcedit_' + IntToStr(Random(999999));
  ForceDirectories(LRoot);

  TestG1DomainHonesty;
  TestDirectionScriptCodec;
  TestG1G2G3EndToEnd(LRoot);

  WriteLn(Format('=== MILESTONE 5 WFC-EDIT SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
