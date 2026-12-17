(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.hook.kinship;

{$mode delphi}
{$H+}

{ Checked verification for:
  - NS-5_song-hook_01 Slices H1 & H2: source vs generated hook kinship
    (intervals, rhythm, contour, phrase boundaries) flagging exact copying
    separately from shared motion, plus H2 automatic/requested return
    constraint reasons and smallest domain changes.
  - NS-5_complete-composition_01 Slices C1 & C3: enriched section timeline
    (entrances, transition_in/out, tension_01, motif_development,
    planned_ending) and scoped transition edit with retained clocks/lineage. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, Math, fpjson,
  pythian.audio,
  pythian.wave,
  pythian.music.hook.compare,
  pythian.music.directions,
  pythian.music.proposal,
  pythian.wfc.style.learner,
  pythian.wfc.hook,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker,
  pythian.tools.studio.xray,
  pythian.tools.studio.hook.compare,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.instrumental.output;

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
    WriteLn('FAIL: ', AMsg);
  end;
end;

procedure TestH1KinshipVsExactCopy;
var
  LSrc, LExact, LOctCopy, LTransCopy, LShared, LUnrel: THookPhraseTrace;
  LCExact, LCOct, LCTrans, LCShared, LCUnrel: THookPairComparison;
  LSrcs, LGens: THookPhraseTraces;
  LRep: THookKinshipReport;
begin
  WriteLn('=== Test 1 (H1): Hook Kinship (Exact vs Octave vs Transposed vs Shared Motion) ===');
  LSrc := BuildHookPhraseTrace(3, 0, 1, 16,
    [0, 2, 4, 6, 8, 12],
    [60, 62, 65, 67, 65, 60], 'source_motif'); { original motif index = 3 (simulates skipped empty motifs 0..2) }
  LExact := BuildHookPhraseTrace(0, 0, 1, 16,
    [0, 2, 4, 6, 8, 12],
    [60, 62, 65, 67, 65, 60], 'performed_lead');
  LOctCopy := BuildHookPhraseTrace(1, 2, 3, 16,
    [0, 2, 4, 6, 8, 12],
    [72, 74, 77, 79, 77, 72], 'performed_lead');
  { Exact transposition (+5 semitones, identical intervals and exact step timing) }
  LTransCopy := BuildHookPhraseTrace(2, 4, 5, 16,
    [0, 2, 4, 6, 8, 12],
    [65, 67, 70, 72, 70, 65], 'performed_lead');
  { Musician-like variation: transposed up a 4th, varied final answer pitch + slight syncopation }
  LShared := BuildHookPhraseTrace(3, 6, 7, 16,
    [0, 2, 4, 7, 8, 12],
    [65, 67, 70, 72, 70, 63], 'performed_lead');
  { Completely contrasting sparse descending figure on late steps }
  LUnrel := BuildHookPhraseTrace(4, 8, 9, 16,
    [5, 9, 14],
    [75, 68, 61], 'performed_lead');

  LCExact := CompareHookPhrases(LSrc, LExact, 3, 0);
  Check(LCExact.IsExactCopy, 'H1 flags verbatim unison copy as IsExactCopy=True');
  Check((LCExact.Kind = hckExactCopy) and (LCExact.TranspositionSemitones = 0),
    'H1 categorizes 0-semitone verbatim copy as hckExactCopy');
  Check(LCExact.ExactPitchMatch01 >= 0.99, 'H1 verbatim copy exact pitch match ~1.0');

  LCOct := CompareHookPhrases(LSrc, LOctCopy, 3, 1);
  Check(LCOct.IsExactCopy, 'H1 flags octave-transposed verbatim copy as IsExactCopy=True');
  Check((LCOct.Kind = hckOctaveCopy) and (LCOct.TranspositionSemitones = 12),
    'H1 separates +12 octave copy as hckOctaveCopy (distinct from 0-semitone exact_copy)');

  LCTrans := CompareHookPhrases(LSrc, LTransCopy, 3, 2);
  Check(LCTrans.IsExactCopy, 'H1 flags exact non-octave transposition as IsExactCopy=True');
  Check((LCTrans.Kind = hckTransposedCopy) and (LCTrans.TranspositionSemitones = 5),
    'H1 separates +5 exact transposition as hckTransposedCopy');

  LCShared := CompareHookPhrases(LSrc, LShared, 3, 3);
  Check(not LCShared.IsExactCopy, 'H1 does NOT flag varied motif as exact/octave/transposed copy');
  Check(LCShared.Kind = hckSharedMotion, 'H1 categorizes varied motif as hckSharedMotion');
  Check(LCShared.IntervalSimilarity01 >= 0.65, Format('H1 shared motion interval sim >= 0.65 (%.3f)', [LCShared.IntervalSimilarity01]));
  Check(LCShared.ContourSimilarity01 >= 0.80, Format('H1 shared motion contour sim >= 0.80 (%.3f)', [LCShared.ContourSimilarity01]));
  Check(LCShared.RhythmSimilarity01 >= 0.60, Format('H1 shared motion rhythm sim >= 0.60 (%.3f)', [LCShared.RhythmSimilarity01]));
  Check(LCShared.KinshipScore01 >= 0.65, Format('H1 shared motion composite kinship >= 0.65 (%.3f)', [LCShared.KinshipScore01]));

  LCUnrel := CompareHookPhrases(LSrc, LUnrel, 3, 4);
  Check(not LCUnrel.IsExactCopy, 'H1 unrelated phrase is not exact copy');
  Check(LCUnrel.Kind = hckUnrelated, 'H1 unrelated phrase categorized as hckUnrelated');
  Check(LCUnrel.KinshipScore01 < 0.45, Format('H1 unrelated composite kinship < 0.45 (%.3f)', [LCUnrel.KinshipScore01]));

  SetLength(LSrcs, 1); LSrcs[0] := LSrc;
  SetLength(LGens, 5);
  LGens[0] := LExact;
  LGens[1] := LOctCopy;
  LGens[2] := LTransCopy;
  LGens[3] := LShared;
  LGens[4] := LUnrel;
  LRep := EvaluateHookKinshipBatch(LSrcs, LGens);
  Check(LRep.SourceMotifCount = 1, 'H1 batch reports 1 source motif');
  Check(LRep.GeneratedPhraseCount = 5, 'H1 batch reports 5 generated phrases');
  Check(LRep.ExactCopyCount = 1, Format('H1 batch isolates unison exact_copy (%d)', [LRep.ExactCopyCount]));
  Check(LRep.OctaveCopyCount = 1, Format('H1 batch isolates octave_copy (%d)', [LRep.OctaveCopyCount]));
  Check(LRep.TransposedCopyCount = 1, Format('H1 batch isolates transposed_copy (%d)', [LRep.TransposedCopyCount]));
  Check(LRep.SharedMotionCount = 1, Format('H1 batch counts shared_motion separately (%d)', [LRep.SharedMotionCount]));
  Check(LRep.UnrelatedCount = 1, Format('H1 batch counts unrelated separately (%d)', [LRep.UnrelatedCount]));
  Check((LRep.BestSourceMotifIndex = 3) and (LRep.Comparisons[3].SourceIndex = 3),
    'H1 preserves original source motif index (#3) when earlier empty motifs were skipped');
  Check((LRep.BestPhraseIndex = 0) and (LRep.CoverageRatio01 >= 0.79) and (LRep.CoverageRatio01 <= 0.81),
    Format('H1 reports best phrase index and coverage ratio (cov=%.2f)', [LRep.CoverageRatio01]));
end;

procedure TestH2ReturnConstraints;
var
  CAuto, CReq, CContrast, CBreath, COutro: THookReturnConstraint;
  LPhrArr, LOutArr: TJSONArray;
begin
  WriteLn('=== Test 2 (H2): Automatic vs Requested Return Constraints & Per-Phrase Attribution ===');
  CAuto := BuildHookReturnConstraint(4, 8, 9, 2, 2, 'sec_theme_a_var',
    'phr_learned_var', 'cd_lyrical_hook', 'cad_anchor', True, False, True);
  Check(CAuto.IsAutomatic and (not CAuto.IsRequested) and CAuto.Returned and CAuto.Varied,
    'H2 automatic varied return flags accurate');
  Check((CAuto.ConstraintReason = 'wfc_automatic_varied_return_selected') and
        (CAuto.ConstraintSource = 'wfc_automatic') and (not CAuto.VerifiedByReplay),
    'H2 automatic varied return reason, source and verified_by_replay=false recorded');
  Check(Pos('none', CAuto.SmallestDomainChange) = 1,
    'H2 satisfied return needs no domain change');

  CReq := BuildHookReturnConstraint(4, 8, 9, 2, 2, 'sec_theme_a',
    'phr_learned_motif', 'cd_lyrical_hook', 'cad_anchor', True, True, False);
  Check(CReq.IsRequested and (not CReq.IsAutomatic) and CReq.Returned and
        (CReq.ConstraintSource = 'phrase_plan_pin'),
    'H2 operator-requested return flags and source accurate');
  Check(CReq.ConstraintReason = 'operator_return_pin_satisfied',
    'H2 requested return reason recorded');

  { Per-phrase attribution check: requesting return at bar 8 (phrase 4) must NOT mark
    unpinned phrase 2 (bars 4..5) as requested=true }
  LPhrArr := TJSONArray.Create;
  try
    LPhrArr.Add(TJSONObject.Create([
      'phrase', 2, 'start_bar', 4, 'end_bar', 5, 'motif_slot', 1,
      'section', 'sec_contrast_b', 'role', 'phr_learned_motif',
      'density', 'cd_lyrical_hook', 'harmonic_cadence', 'cad_lift',
      'is_hook_return', False, 'return_pinned', False, 'pinned', False]));
    LPhrArr.Add(TJSONObject.Create([
      'phrase', 4, 'start_bar', 8, 'end_bar', 9, 'motif_slot', 2,
      'section', 'sec_theme_a_var', 'role', 'phr_learned_var',
      'density', 'cd_lyrical_hook', 'harmonic_cadence', 'cad_anchor',
      'is_hook_return', True, 'return_pinned', True, 'pinned', False]));
    LOutArr := BuildHookReturnConstraintsJSON(LPhrArr, 2, 8);
    try
      Check(LOutArr.Count = 2, 'H2 per-phrase JSON produces 2 entries');
      Check((not LOutArr.Objects[0].Booleans['requested']) and LOutArr.Objects[0].Booleans['automatic'] and
            (not LOutArr.Objects[0].Booleans['verified_by_replay']) and
            (LOutArr.Objects[0].Get('suggested_domain_change', '') <> ''),
        'H2 unpinned phrase 2 remains automatic=true, requested=false, verified_by_replay=false');
      Check(LOutArr.Objects[1].Booleans['requested'] and (not LOutArr.Objects[1].Booleans['automatic']),
        'H2 pinned phrase 4 accurately marked requested=true, automatic=false');
    finally
      LOutArr.Free;
    end;
  finally
    LPhrArr.Free;
  end;

  CContrast := BuildHookReturnConstraint(2, 4, 5, 5, 2, 'sec_contrast_b',
    'phr_learned_motif', 'cd_lyrical_hook', 'cad_lift', False, False, False);
  Check((not CContrast.Returned) and (CContrast.ConstraintReason = 'contrast_section_motif_separation'),
    'H2 contrast separation reason recorded');
  Check(Pos('motif_slot 2', CContrast.SmallestDomainChange) > 0,
    'H2 contrast non-return specifies smallest domain change referencing primary hook slot');

  CBreath := BuildHookReturnConstraint(3, 6, 7, -1, 2, 'sec_break',
    'phr_breath', 'cd_tacet', 'cad_move', False, False, False);
  Check(CBreath.ConstraintReason = 'breathing_rest_or_break_preserved',
    'H2 breathing rest constraint reason recorded');
  Check(Pos('cd_tacet', CBreath.SmallestDomainChange) > 0,
    'H2 breathing rest specifies smallest density relaxation');

  COutro := BuildHookReturnConstraint(8, 16, 17, -1, 2, 'sec_outro',
    'phr_breath', 'cd_sparse_sing', 'cad_anchor', False, False, False);
  Check(COutro.ConstraintReason = 'ending_cadence_settle_reserved',
    'H2 outro settle constraint reason recorded');
  Check(Length(COutro.SmallestDomainChange) > 10,
    'H2 outro specifies concrete smallest domain change');
end;

procedure WriteSyntheticRockWav(const APath: String);
var
  LClip: TAudioClip;
  LSamples: TAudioSamples;
  LRate, LFrames, I, LStep, LStepLen, LPosInStep: Integer;
  LT, LEnv, LBass, LHarm, LLead, LDrum, LNoise, LSig: Double;
  LRng: Cardinal;
begin
  LRate := 44100;
  LFrames := LRate * 16;
  SetLength(LSamples, LFrames * 2);
  LStepLen := LRate div 4; { 120 BPM 8th notes }
  LRng := $71A2B3C4;
  for I := 0 to LFrames - 1 do
  begin
    LT := (1.0 * I) / (1.0 * LRate);
    LStep := I div LStepLen;
    LPosInStep := I mod LStepLen;
    LEnv := Exp((-(1.0 * LPosInStep) / (1.0 * LStepLen)) * 3.8);
    if (LStep mod 4) = 0 then LBass := 0.28 * Sin(2.0 * Pi * 82.41 * LT) * LEnv
    else if (LStep mod 4) = 2 then LBass := 0.24 * Sin(2.0 * Pi * 98.0 * LT) * LEnv
    else LBass := 0.0;
    LHarm := 0.14 * (Sin(2.0 * Pi * 164.81 * LT) + 0.7 * Sin(2.0 * Pi * 246.94 * LT)) * (0.4 + 0.6 * LEnv);
    if ((LStep mod 8) in [0, 2, 4, 6]) then
    begin
      case (LStep mod 8) of
        0: LLead := 0.22 * Sin(2.0 * Pi * 329.63 * LT) * LEnv;
        2: LLead := 0.22 * Sin(2.0 * Pi * 392.00 * LT) * LEnv;
        4: LLead := 0.22 * Sin(2.0 * Pi * 440.00 * LT) * LEnv;
      else
        LLead := 0.22 * Sin(2.0 * Pi * 392.00 * LT) * LEnv;
      end;
    end
    else
      LLead := 0.0;
    LRng := Cardinal((QWord(LRng) * QWord(1664525) + QWord(1013904223)) and QWord($FFFFFFFF));
    LNoise := ((1.0 * (LRng and $FFFF)) / 32768.0) - 1.0;
    LDrum := 0.0;
    if ((LStep mod 4) = 0) and (LPosInStep < 3200) then
      LDrum := 0.34 * Sin(2.0 * Pi * (115.0 - 65.0 * (1.0 * LPosInStep) / 3200.0) * ((1.0 * LPosInStep) / LRate)) * Exp(-(1.0 * LPosInStep) / 900.0)
    else if ((LStep mod 4) = 2) and (LPosInStep < 3600) then
      LDrum := 0.26 * LNoise * Exp(-(1.0 * LPosInStep) / 700.0);
    LSig := EnsureRange(LBass + LHarm + LLead + LDrum, -0.92, 0.92);
    LSamples[I * 2] := LSig;
    LSamples[I * 2 + 1] := LSig;
  end;
  LClip := TAudioClip.Create(LRate, 2, LSamples);
  try
    SaveWavePcm16(APath, LClip);
  finally
    LClip.Free;
  end;
end;

procedure TestC1C3AndStudioHookCompare(const ARoot: String);
var
  LCatalog, LLibDir, LWavPath, LTargetSecId: String;
  LDisc, LEntry, LWrite, LPl, LItem, LClipObj, LProj, LMg, LInst, LJobReq, LEnq: TJSONObject;
  LBaseJob, LBaseRes, LXRay, LHookRep, LEvalReq, LEvalRes, LEditReq, LChildJob, LChildRes, LReloadProj: TJSONObject;
  LSecs, LRetArr, LEntrArr, LStrictPhrases, LStrictRet: TJSONArray;
  LSecObj: TJSONObject;
  I, LTargetBar: Integer;
  LHasPlannedOutro, LHasTension, LHasEntrances, LHasDev: Boolean;
begin
  WriteLn('=== Test 3 (H1/H2/C1/C3): Studio Section Timeline, Hook Kinship & Scoped Transition Edit ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'cat';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'lib';
  ForceDirectories(LCatalog);
  ForceDirectories(IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test');
  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test' + PathDelim + 'synth_hook_c1.wav';
  WriteSyntheticRockWav(LWavPath);

  LDisc := nil; LProj := nil; LBaseJob := nil; LXRay := nil;
  LHookRep := nil; LChildJob := nil; LReloadProj := nil;
  try
    LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
    LEntry := LDisc.Arrays['entries'].Objects[0];
    LClipObj := TJSONObject.Create([
      'start_frame', Int64(0),
      'end_frame', LEntry.Int64s['frame_count'],
      'included', True,
      'classifications', TJSONArray.Create(['rock'])]);
    LItem := TJSONObject.Create([
      'kind', 'library',
      'id', LEntry.Strings['entry_id'],
      'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
      'discovery_revision', LDisc.Integers['revision'],
      'title', 'synth_hook_c1',
      'sample_rate', LEntry.Int64s['sample_rate'],
      'frame_count', LEntry.Int64s['frame_count'],
      'influence', 4,
      'extent', 'clips',
      'clips', TJSONArray.Create([LClipObj])]);
    LPl := TJSONObject.Create([
      'format', StudioPlaylistFormat,
      'items', TJSONArray.Create([LItem])]);
    LWrite := TJSONObject.Create([
      'format', StudioProjectWriteFormat,
      'project_id', 'h1c1-proj',
      'expected_revision', 0,
      'name', 'H1C1 Test',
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
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['picked-rock-bass', 'crunch-guitar', 'fuzz-guitar']),
      'levels', TJSONArray.Create([86, 82, 78, 86, 82, 60]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'h1c1-base',
      'kind', 'instrumental_generate',
      'project_id', LProj.Strings['project_id'],
      'project_revision', LProj.Integers['revision'],
      'project_snapshot_sha256', LProj.Strings['snapshot_sha256'],
      'duration_ms', Int64(40000),
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'h1c1-base', LLibDir);
    LBaseJob := ReadStudioJob(LCatalog, 'h1c1-base');
    Check(LBaseJob.Strings['status'] = 'completed', 'C1/H1 base 40s job completed');
    LBaseRes := LBaseJob.Objects['results'];

    { C1: Enriched section timeline fields }
    Check((LBaseRes.Find('composition_sections') <> nil) and
      (LBaseRes.Arrays['composition_sections'].Count >= 3),
      'C1 base job exports >= 3 composition sections');
    LSecs := LBaseRes.Arrays['composition_sections'];
    LHasPlannedOutro := False;
    LHasTension := True;
    LHasEntrances := True;
    LHasDev := True;
    LTargetBar := 4;
    LTargetSecId := '';
    for I := 0 to LSecs.Count - 1 do
    begin
      LSecObj := LSecs.Objects[I];
      if LSecObj.Get('planned_ending', False) then LHasPlannedOutro := True;
      if (LSecObj.Find('tension_01') = nil) or (LSecObj.Floats['tension_01'] < 0.0) or (LSecObj.Floats['tension_01'] > 1.0) then
        LHasTension := False;
      if (LSecObj.Find('entrances') = nil) or (LSecObj.Find('entrances').JSONType <> jtArray) then
        LHasEntrances := False
      else
      begin
        LEntrArr := LSecObj.Arrays['entrances'];
        if LEntrArr.Count = 0 then LHasEntrances := False;
      end;
      if (LSecObj.Get('motif_development', '') = '') or
         (LSecObj.Get('transition_in', '') = '') or
         (LSecObj.Get('transition_out', '') = '') then
        LHasDev := False;
      if (I = 1) then
      begin
        LTargetBar := LSecObj.Integers['start_bar'];
        LTargetSecId := LSecObj.Strings['section_id'];
      end;
    end;
    Check(LHasPlannedOutro, 'C1 composition_sections marks planned_ending=true on final outro');
    Check(LHasTension, 'C1 every section exports normalized tension_01 in [0..1]');
    Check(LHasEntrances, 'C1 every section exports active part entrances[]');
    Check(LHasDev, 'C1 every section exports motif_development, transition_in and transition_out');

    { H2: Persisted hook_return_constraints }
    Check((LBaseRes.Find('hook_return_constraints') <> nil) and
      (LBaseRes.Arrays['hook_return_constraints'].Count > 0),
      'H2 base job persists hook_return_constraints[]');
    LRetArr := LBaseRes.Arrays['hook_return_constraints'];
    Check((LRetArr.Objects[0].Get('constraint_reason', '') <> '') and
      (LRetArr.Objects[0].Get('smallest_domain_change', '') <> ''),
      'H2 return constraint entries include reason and smallest_domain_change');

    { H1/H2 Strict Return Attribution: phr_learned_var with is_hook_return=false and generic pinned=true
      MUST NOT be misclassified as returned or operator_return_pin_satisfied! }
    LStrictPhrases := TJSONArray.Create([
      TJSONObject.Create([
        'phrase', 2, 'start_bar', 4, 'end_bar', 5, 'motif_slot', 1,
        'section', 'sec_theme_a', 'role', 'phr_learned_var',
        'density', 'cd_balanced', 'harmonic_cadence', 'cad_half',
        'is_hook_return', False, 'return_pinned', False, 'pinned', True]),
      TJSONObject.Create([
        'phrase', 3, 'start_bar', 6, 'end_bar', 7, 'motif_slot', 0,
        'section', 'sec_return', 'role', 'phr_learned_var',
        'density', 'cd_lyrical_hook', 'harmonic_cadence', 'cad_auth',
        'is_hook_return', True, 'return_pinned', True, 'pinned', True])]);
    try
      LStrictRet := BuildHookReturnConstraintsJSON(LStrictPhrases, 0, -1);
      try
        Check((LStrictRet.Count = 2) and
              (not LStrictRet.Objects[0].Get('returned', True)) and
              (not LStrictRet.Objects[0].Get('requested', True)) and
              (LStrictRet.Objects[0].Get('has_non_return_pin', False)) and
              (LStrictRet.Objects[0].Get('constraint_reason', '') <> 'operator_return_pin_satisfied'),
          'H1/H2 strict attribution: phr_learned_var with is_hook_return=false + generic pinned=true is NOT credited as returned or operator_return_pin_satisfied');
        Check((LStrictRet.Objects[1].Get('returned', False)) and
              (LStrictRet.Objects[1].Get('requested', False)) and
              (not LStrictRet.Objects[1].Get('has_non_return_pin', True)) and
              (LStrictRet.Objects[1].Get('constraint_reason', '') = 'operator_return_pin_satisfied'),
          'H1/H2 strict attribution: explicit is_hook_return=true + return_pinned=true reports operator_return_pin_satisfied');
      finally
        LStrictRet.Free;
      end;
    finally
      LStrictPhrases.Free;
    end;

    { H1: Read-only Studio hook comparator }
    LHookRep := CompareStudioJobHooks(LCatalog, 'h1c1-base');
    Check(LHookRep.Strings['format'] = StudioHookCompareFormat, 'H1 CompareStudioJobHooks format valid');
    Check(LHookRep.Integers['source_motif_count'] > 0, 'H1 comparator loaded source motifs from learned_style');
    Check(LHookRep.Integers['generated_phrase_count'] > 0, 'H1 comparator extracted performed Lead phrases');
    Check(LHookRep.Arrays['comparisons'].Count = LHookRep.Integers['generated_phrase_count'],
      'H1 comparator scored every generated phrase');
    Check(LHookRep.Arrays['return_constraints'].Count > 0, 'H1/H2 comparator includes return_constraints');

    { X-Ray exposure }
    LXRay := ReadStudioJobXRay(LCatalog, 'h1c1-base');
    Check(LXRay.Find('hook_kinship') <> nil, 'Studio X-Ray exposes hook_kinship');
    Check(LXRay.Find('hook_return_constraints') <> nil, 'Studio X-Ray exposes hook_return_constraints');
    Check(LXRay.Find('composition_sections') <> nil, 'Studio X-Ray exposes enriched composition_sections');

    { C3: Change one transition boundary bar via WFC edit, reopen saved project + child take }
    LEvalReq := TJSONObject.Create([
      'job_id', 'h1c1-trans-edit',
      'wfc_script', Format('prefer lead bars %d..%d active weight 6 label "c3_transition_push";', [LTargetBar, LTargetBar + 1]),
      'seed', 3039,
      'origin', 'operator']);
    LEvalRes := nil;
    LEditReq := nil;
    try
      LEditReq := BuildStudioWfcEditJobRequest(LCatalog, 'h1c1-base', LEvalReq, LEvalRes);
      Check((LEditReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'],
        Format('C3 transition edit at %s (bars %d..%d) valid', [LTargetSecId, LTargetBar, LTargetBar + 1]));
      LEnq := EnqueueStudioJob(LCatalog, LEditReq);
      LEnq.Free;
    finally
      LEditReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'h1c1-trans-edit', LLibDir);
    LChildJob := ReadStudioJob(LCatalog, 'h1c1-trans-edit');
    Check(LChildJob.Strings['status'] = 'completed', 'C3 transition edit completed');
    LChildRes := LChildJob.Objects['results'];
    Check(LChildRes.Arrays['composition_sections'].Count = LSecs.Count,
      'C3 reopened child retains exact composition_sections count');
    Check(LChildRes.Find('hook_return_constraints') <> nil,
      'C3 reopened child retains hook_return_constraints');
    Check(LChildRes.Get('physical_arc_clock', '') = PhysicalArcFrameClock,
      'C3 reopened child retains physical_arc_clock=frame_arc_v1');
    Check(LChildRes.Get('drum_seed_clock', '') = LBaseRes.Get('drum_seed_clock', ''),
      'C3 reopened child retains drum_seed_clock');
    Check(LChildRes.Get('lead_pick_clock', '') = LBaseRes.Get('lead_pick_clock', ''),
      'C3 reopened child retains lead_pick_clock');
    Check(LChildJob.Objects['request'].Get('parent_job_id', '') = 'h1c1-base',
      'C3 reopened child retains parent_job_id lineage');

    LReloadProj := ReadStudioProject(LCatalog, 'h1c1-proj');
    Check(LReloadProj.Strings['snapshot_sha256'] = LProj.Strings['snapshot_sha256'],
      'C3 reopened saved project retains exact snapshot_sha256');
  finally
    LReloadProj.Free;
    LChildJob.Free;
    LHookRep.Free;
    LXRay.Free;
    LBaseJob.Free;
    LProj.Free;
    LDisc.Free;
  end;
end;

procedure TestLinkedReplySecondTailVariation;
var
  LMotif, LNoAlt: TLearnedMotifItem;
  LBank, LNoAltBank: TLearnedMotifBank;
  LBaseReply, LVarA, LVarB, LNoneReply: TMotifReply;
  LPlanBase, LPlanVar: THookPlan;
  I, LSeed, LIntervalHits, LAccentHits, LLengthHits: Integer;
begin
  WriteLn('=== Test 4: Universal Linked-Reply Second Tail Variation (SolveLinkedReplySecondTail) ===');
  LMotif := Default(TLearnedMotifItem);
  LMotif.Weight := 1.0;
  LMotif.ActiveSteps := 8;
  LMotif.ExampleCount := 1;
  LMotif.Examples[0] := Default(TMotifExample);
  LMotif.Examples[0].FirstFrame := 0;
  LMotif.Examples[0].EndFrame := 384000;
  LMotif.Examples[0].Lead.Known := [4, 5, 6, 12, 13, 14];
  LMotif.Examples[0].Lead.BackingBreaks := [4, 5, 6, 12, 13, 14];
  LMotif.Examples[0].Lead.Pitch[4] := 69;
  LMotif.Examples[0].Lead.Pitch[5] := 65;
  LMotif.Examples[0].Lead.Pitch[6] := 64;
  LMotif.Examples[0].Lead.Pitch[12] := 69;
  LMotif.Examples[0].Lead.Pitch[13] := 65;
  LMotif.Examples[0].Lead.Pitch[14] := 69; { +5 semitone learned destination tail! }
  LMotif.Examples[0].ReplyLink.First := 4;
  LMotif.Examples[0].ReplyLink.Second := 12;
  LMotif.Examples[0].ReplyLink.Span := 3;
  LMotif.Examples[0].ReplyLink.LagFrames := 192000;
  LMotif.Examples[0].ReplyLink.Similarity1000 := 980;
  for I := 0 to 15 do
  begin
    LMotif.Action[I] := lmsRest;
    LMotif.Accent[I] := 88;
  end;
  for I := 4 to 6 do LMotif.Action[I] := lmsAttack;
  for I := 12 to 14 do LMotif.Action[I] := lmsAttack;
  LMotif.Action[15] := lmsHold; { destination tail has a learned sustained hold }
  LMotif.Accent[6] := 84;
  LMotif.Accent[14] := 104; { destination tail has a learned accent lift }

  LBank := DefaultLearnedMotifBank;
  LBank.Valid := True;
  SetLength(LBank.Motifs, 1);
  LBank.Motifs[0] := LMotif;

  LBaseReply := Default(TMotifReply);
  for LSeed := 2026 to 2090 do
  begin
    LBaseReply := SolveMotifReply(LMotif, [0..15], rmExplore, Cardinal(LSeed));
    if LBaseReply.Linked then Break;
  end;
  Check(LBaseReply.Linked and (LBaseReply.Link.First = 4) and (LBaseReply.Link.Second = 12) and (LBaseReply.Link.Span = 3),
    'linked reply base solved cleanly with span 3');
  Check((LBaseReply.Contour.Pitch[14] = LBaseReply.Contour.Pitch[6]),
    'SolveMotifReply itself preserves exact base copy for low-level contract compatibility');

  LVarA := LBaseReply;
  SolveLinkedReplySecondTail(LMotif, LBank, LVarA, 2026);
  LVarB := LBaseReply;
  SolveLinkedReplySecondTail(LMotif, LBank, LVarB, 2026);

  Check(LVarA.SecondTailVaried, 'SolveLinkedReplySecondTail varies final step when learned alternatives exist');
  Check((LVarA.SecondTailKind = LVarB.SecondTailKind) and
        (LVarA.SecondTailPitchDelta = LVarB.SecondTailPitchDelta) and
        (LVarA.SecondTailAccentPercent = LVarB.SecondTailAccentPercent) and
        (LVarA.SecondTailGatePercent = LVarB.SecondTailGatePercent),
    'SolveLinkedReplySecondTail is deterministic for fixed seed');
  Check((LVarA.Contour.Pitch[4] = LBaseReply.Contour.Pitch[4]) and
        (LVarA.Contour.Pitch[5] = LBaseReply.Contour.Pitch[5]) and
        (LVarA.Contour.Pitch[6] = LBaseReply.Contour.Pitch[6]),
    'Reply #1 steps 4..6 remain bit-identical');
  Check((LVarA.Contour.Pitch[12] = LBaseReply.Contour.Pitch[12]) and
        (LVarA.Contour.Pitch[13] = LBaseReply.Contour.Pitch[13]),
    'Reply #2 head steps 12..13 remain bit-identical');

  ApplyMotifReply(LMotif, LBaseReply, LPlanBase);
  ApplyMotifReply(LMotif, LVarA, LPlanVar);
  Check((LPlanVar.Contour.Pitch[14] <> LPlanBase.Contour.Pitch[14]) or
        (LPlanVar.Motif.Accent[14] <> LPlanBase.Motif.Accent[14]) or
        (LPlanVar.Motif.ExprFlags[14] <> LPlanBase.Motif.ExprFlags[14]),
    'ApplyMotifReply reflects second-reply tail variation on final step 14');

  LIntervalHits := 0;
  LAccentHits := 0;
  LLengthHits := 0;
  for LSeed := 1001 to 1048 do
  begin
    LVarB := LBaseReply;
    SolveLinkedReplySecondTail(LMotif, LBank, LVarB, Cardinal(LSeed));
    if LVarB.SecondTailKind = 'interval' then Inc(LIntervalHits)
    else if LVarB.SecondTailKind = 'accent' then Inc(LAccentHits)
    else if LVarB.SecondTailKind = 'length' then Inc(LLengthHits);
  end;
  Check((LIntervalHits > 0) and ((LAccentHits > 0) or (LLengthHits > 0)),
    Format('WFC tail selector explores multiple learned alternatives across seeds (int=%d acc=%d len=%d)',
      [LIntervalHits, LAccentHits, LLengthHits]));

  { Negative control: zero learned differences between first and second reply tails }
  LNoAlt := LMotif;
  LNoAlt.Examples[0].Lead.Pitch[14] := 64; { identical to step 6 }
  LNoAlt.Action[15] := lmsRest;            { identical to step 7 }
  LNoAlt.Accent[14] := 84;                 { identical to step 6 }
  LNoAltBank := DefaultLearnedMotifBank;
  LNoAltBank.Valid := True;
  SetLength(LNoAltBank.Motifs, 1);
  LNoAltBank.Motifs[0] := LNoAlt;
  LNoneReply := Default(TMotifReply);
  for LSeed := 2026 to 2090 do
  begin
    LNoneReply := SolveMotifReply(LNoAlt, [0..15], rmExplore, Cardinal(LSeed));
    if LNoneReply.Linked then Break;
  end;
  Check(LNoneReply.Linked, 'No-alternative negative control solved a linked reply');
  SolveLinkedReplySecondTail(LNoAlt, LNoAltBank, LNoneReply, 2026);
  Check(not LNoneReply.SecondTailVaried,
    'SolveLinkedReplySecondTail leaves SecondTailVaried=False when no learned alternative exists');
  Check(LNoneReply.Contour.Pitch[14] = LNoneReply.Contour.Pitch[6],
    'No-alternative negative control preserves exact pitch without inventing variation');
end;

var
  LRoot: String;
begin
  if ParamCount >= 1 then LRoot := ParamStr(1)
  else
  begin
    Randomize;
    LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_h1c1_' +
      IntToStr(GetProcessID) + '_' + IntToStr(Random(999999));
  end;
  ForceDirectories(LRoot);

  TestH1KinshipVsExactCopy;
  TestH2ReturnConstraints;
  TestC1C3AndStudioHookCompare(LRoot);
  TestLinkedReplySecondTailVariation;

  WriteLn(Format('=== HOOK KINSHIP & SECTION TIMELINE (H1/H2/C1/C3) SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
