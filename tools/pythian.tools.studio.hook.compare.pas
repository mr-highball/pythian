(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.hook.compare;

{$mode delphi}{$H+}

interface

uses
  fpjson,
  pythian.music.hook.compare;

const
  StudioHookCompareFormat = 'pythian.studio.hook.compare.v1';

{ Builds H2 per-phrase hook/return constraint reasons and suggested domain
  changes strictly from per-phrase solved pins/domains (never a song-wide
  boolean shortcut). ARequestedReturnBar is optional 0-based bar (-1 = none). }
function BuildHookReturnConstraintsJSON(const APhrasesArr: TJSONArray;
  const APrimaryHookSlot: Integer;
  const ARequestedReturnBar: Integer = -1): TJSONArray;

{ Read-only H1/H2 Studio comparator: loads source motif fragments and performed
  Lead phrases for a completed Studio job, compares relative intervals, rhythm,
  contour and phrase boundaries, flags exact copying separately from shared
  motion, and reports H2 return constraints and smallest domain changes. }
function CompareStudioJobHooks(const ACatalogRoot, AJobId: String): TJSONObject;

implementation

uses
  SysUtils,
  Classes,
  Math,
  pythian.audio,
  pythian.chord,
  pythian.music.decisions,
  pythian.tools.json,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions;

function BuildHookReturnConstraintsJSON(const APhrasesArr: TJSONArray;
  const APrimaryHookSlot: Integer;
  const ARequestedReturnBar: Integer): TJSONArray;
var
  I, LPhrIdx, LB0, LB1, LSlot: Integer;
  LPhrObj, LRow: TJSONObject;
  LSec, LRole, LDens, LCad: String;
  LIsRet, LIsReq, LHasVar, LHasNonRetPin: Boolean;
  LC: THookReturnConstraint;
begin
  Result := TJSONArray.Create;
  if APhrasesArr = nil then Exit;
  for I := 0 to APhrasesArr.Count - 1 do
  begin
    if APhrasesArr[I].JSONType <> jtObject then Continue;
    LPhrObj := APhrasesArr.Objects[I];
    LPhrIdx := LPhrObj.Get('phrase', I);
    LB0 := LPhrObj.Get('start_bar', LPhrIdx * 2);
    LB1 := LPhrObj.Get('end_bar', LB0 + 1);
    LSlot := LPhrObj.Get('motif_slot', -1);
    LSec := LPhrObj.Get('section', '');
    LRole := LPhrObj.Get('role', '');
    LDens := LPhrObj.Get('density', '');
    LCad := LPhrObj.Get('harmonic_cadence', '');
    { Attribute hook return strictly from the solver's recorded is_hook_return flag
      (never guess from role="phr_learned_var"), and attribute requested return strictly
      from return_pinned or an explicit requested return bar landing in [LB0..LB1].
      Keep generic non-return phrase pins distinct in has_non_return_pin! }
    LIsRet := LPhrObj.Get('is_hook_return', False);
    LIsReq := LPhrObj.Get('return_pinned', False) or
      ((ARequestedReturnBar >= LB0) and (ARequestedReturnBar <= LB1));
    LHasNonRetPin := LPhrObj.Get('pinned', False) and (not LPhrObj.Get('return_pinned', False));
    LHasVar := (LPhrObj.Get('variation_contour_shift', 0) <> 0) or
      (LPhrObj.Get('variation_ending_delta', 0) <> 0) or
      (LPhrObj.Get('variation_step', -1) >= 0) or
      (LRole = 'phr_learned_var') or
      (LRole = 'phr_motif_a_var');
    LC := BuildHookReturnConstraint(LPhrIdx, LB0, LB1, LSlot, APrimaryHookSlot,
      LSec, LRole, LDens, LCad, LIsRet, LIsReq, LHasVar, LHasNonRetPin);
    LRow := TJSONObject.Create;
    LRow.Add('phrase', LC.PhraseIndex);
    LRow.Add('start_bar', LC.StartBar);
    LRow.Add('end_bar', LC.EndBar);
    LRow.Add('section', LC.SectionToken);
    LRow.Add('role', LC.RoleToken);
    LRow.Add('motif_slot', LC.MotifSlot);
    LRow.Add('automatic', LC.IsAutomatic);
    LRow.Add('requested', LC.IsRequested);
    LRow.Add('has_non_return_pin', LC.HasNonReturnPin);
    LRow.Add('returned', LC.Returned);
    LRow.Add('varied', LC.Varied);
    LRow.Add('constraint_source', LC.ConstraintSource);
    LRow.Add('constraint_reason', LC.ConstraintReason);
    LRow.Add('smallest_domain_change', LC.SmallestDomainChange);
    LRow.Add('suggested_domain_change', LC.SmallestDomainChange);
    LRow.Add('verified_by_replay', LC.VerifiedByReplay);
    Result.Add(LRow);
  end;
end;

function ExtractSourceMotifsFromResults(const AResObj: TJSONObject;
  const ATonicMidi: Integer): THookPhraseTraces;
var
  LStyleObj, LBankObj, LMotifObj: TJSONObject;
  LMotifsArr, LActs, LRel: TJSONArray;
  I, S, LCount, LActVal, LSem: Integer;
  LSteps, LPitches: array of Integer;
begin
  Result := nil;
  if AResObj = nil then Exit;
  if (AResObj.Find('learned_style') = nil) or
     (AResObj.Find('learned_style').JSONType <> jtObject) then Exit;
  LStyleObj := AResObj.Objects['learned_style'];
  if (LStyleObj.Find('motif_bank') = nil) or
     (LStyleObj.Find('motif_bank').JSONType <> jtObject) then Exit;
  LBankObj := LStyleObj.Objects['motif_bank'];
  if (LBankObj.Find('motifs') = nil) or
     (LBankObj.Find('motifs').JSONType <> jtArray) then Exit;
  LMotifsArr := LBankObj.Arrays['motifs'];
  for I := 0 to LMotifsArr.Count - 1 do
  begin
    if LMotifsArr[I].JSONType <> jtObject then Continue;
    LMotifObj := LMotifsArr.Objects[I];
    if (LMotifObj.Find('actions') = nil) or (LMotifObj.Find('actions').JSONType <> jtArray) or
       (LMotifObj.Find('rel_semitones') = nil) or (LMotifObj.Find('rel_semitones').JSONType <> jtArray) then
      Continue;
    LActs := LMotifObj.Arrays['actions'];
    LRel := LMotifObj.Arrays['rel_semitones'];
    LCount := 0;
    SetLength(LSteps, LActs.Count);
    SetLength(LPitches, LActs.Count);
    for S := 0 to Min(LActs.Count, LRel.Count) - 1 do
    begin
      LActVal := LActs.Integers[S];
      if LActVal = 1 then
      begin
        LSem := LRel.Integers[S];
        LSteps[LCount] := S;
        LPitches[LCount] := ATonicMidi + LSem;
        Inc(LCount);
      end;
    end;
    SetLength(LSteps, LCount);
    SetLength(LPitches, LCount);
    if LCount > 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := BuildHookPhraseTrace(I, 0, 1, Max(16, LActs.Count),
        LSteps, LPitches, 'source_motif');
    end;
  end;
end;

function ExtractPerformedLeadPhrases(const ACatalogRoot: String;
  const AResObj: TJSONObject; const ABarCount: Integer): THookPhraseTraces;
type
  TLeadAttack = record
    FramePos: Int64;
    Pitch: Integer;
  end;
var
  LReceipt: TJSONObject;
  LStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LAttacks: array of TLeadAttack;
  LAttCount, LPhraseCount, PIdx, I, LStartBar, LEndBar, LStep, LCount: Integer;
  LFramePos, LMusicFrames, LStartF, LEndF: Int64;
  LBarsArr: TJSONArray;
  LBarStarts: array of Int64;
  LSteps, LPitches: array of Integer;
begin
  Result := nil;
  if AResObj = nil then Exit;
  if (AResObj.Find('performed_decisions') <> nil) and
     (AResObj.Find('performed_decisions').JSONType = jtObject) then
    LReceipt := AResObj.Objects['performed_decisions']
  else if (AResObj.Find('decisions') <> nil) and
          (AResObj.Find('decisions').JSONType = jtObject) then
    LReceipt := AResObj.Objects['decisions']
  else
    Exit;

  LMusicFrames := LReceipt.Get('music_frames', Int64(0));
  LAttacks := nil;
  LAttCount := 0;
  LStream := OpenStudioDecisionJournal(ACatalogRoot, LReceipt);
  try
    LReader := TMusicDecisionReader.Create(LStream);
    try
      LFramePos := 0;
      while LReader.TryNext(LChunk) do
      begin
        for I := 0 to High(LChunk.Cells) do
        begin
          if (Length(LChunk.Cells[I].Parts) > 2) and
             (LChunk.Cells[I].Parts[2].Action = caAttack) and
             (Length(LChunk.Cells[I].Parts[2].Tones) > 0) then
          begin
            if LAttCount >= Length(LAttacks) then
              SetLength(LAttacks, Max(64, Length(LAttacks) * 2));
            LAttacks[LAttCount].FramePos := LFramePos;
            LAttacks[LAttCount].Pitch := LChunk.Cells[I].Parts[2].Tones[0].Pitch;
            Inc(LAttCount);
          end;
          Inc(LFramePos, LChunk.Cells[I].FrameCount);
        end;
      end;
      if LMusicFrames <= 0 then LMusicFrames := LFramePos;
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;
  if (LAttCount = 0) or (LMusicFrames <= 0) then Exit;

  LBarsArr := nil;
  if (AResObj.Find('production_graph') <> nil) and
     (AResObj.Find('production_graph').JSONType = jtObject) and
     (AResObj.Objects['production_graph'].Find('bars') <> nil) and
     (AResObj.Objects['production_graph'].Find('bars').JSONType = jtArray) then
    LBarsArr := AResObj.Objects['production_graph'].Arrays['bars'];

  if (LBarsArr <> nil) and (LBarsArr.Count > 0) then
  begin
    SetLength(LBarStarts, LBarsArr.Count + 1);
    for I := 0 to LBarsArr.Count - 1 do
      LBarStarts[I] := LBarsArr.Objects[I].Get('start_frame',
        (Int64(I) * LMusicFrames) div LBarsArr.Count);
    LBarStarts[LBarsArr.Count] := LMusicFrames;
  end
  else
  begin
    I := Max(2, ABarCount);
    SetLength(LBarStarts, I + 1);
    for PIdx := 0 to I do
      LBarStarts[PIdx] := (Int64(PIdx) * LMusicFrames) div I;
  end;

  LPhraseCount := (Length(LBarStarts) - 1 + 1) div 2;
  SetLength(Result, LPhraseCount);
  for PIdx := 0 to LPhraseCount - 1 do
  begin
    LStartBar := PIdx * 2;
    LEndBar := Min(Length(LBarStarts) - 2, LStartBar + 1);
    LStartF := LBarStarts[LStartBar];
    LEndF := LBarStarts[LEndBar + 1];
    if LEndF <= LStartF then LEndF := LStartF + 1;

    LCount := 0;
    SetLength(LSteps, 32);
    SetLength(LPitches, 32);
    for I := 0 to LAttCount - 1 do
    begin
      if (LAttacks[I].FramePos >= LStartF) and (LAttacks[I].FramePos < LEndF) then
      begin
        if LCount >= Length(LSteps) then
        begin
          SetLength(LSteps, Length(LSteps) * 2);
          SetLength(LPitches, Length(LPitches) * 2);
        end;
        LStep := Round(((1.0 * (LAttacks[I].FramePos - LStartF)) / (1.0 * (LEndF - LStartF))) * 16.0);
        if LStep < 0 then LStep := 0 else if LStep > 15 then LStep := 15;
        LSteps[LCount] := LStep;
        LPitches[LCount] := LAttacks[I].Pitch;
        Inc(LCount);
      end;
    end;
    SetLength(LSteps, LCount);
    SetLength(LPitches, LCount);
    Result[PIdx] := BuildHookPhraseTrace(PIdx, LStartBar, LEndBar, 16,
      LSteps, LPitches, 'performed_lead');
  end;
end;

function CompareStudioJobHooks(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LJob, LParentJob, LRes, LParentRes, LStreamJson, LRow: TJSONObject;
  LPhrasesArr, LCompsArr, LRetArr: TJSONArray;
  LSources, LGenerated: THookPhraseTraces;
  LReport: THookKinshipReport;
  LTonic, LBarCount, LPrimarySlot, LReqRetBar, I: Integer;
  LParentId, LMetaPath: String;
  LReqObj, LMgObj, LDirsObj: TJSONObject;
begin
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  LParentJob := nil;
  LStreamJson := nil;
  try
    if (LJob.Get('status', '') <> 'completed') or
       (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
      raise EAudio.Create('Hook comparison requires a completed Studio instrumental job');
    LRes := LJob.Objects['results'];

    LTonic := 60;
    if (LRes.Find('settings') <> nil) and (LRes.Find('settings').JSONType = jtObject) then
      LTonic := 60 + (LRes.Objects['settings'].Get('tonic', 0) mod 12);

    LSources := ExtractSourceMotifsFromResults(LRes, LTonic);
    if Length(LSources) = 0 then
    begin
      LMetaPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'instrumental-stream.json';
      if FileExists(LMetaPath) then
      begin
        LStreamJson := ReadStudioJSON(LMetaPath);
        LSources := ExtractSourceMotifsFromResults(LStreamJson, LTonic);
      end;
    end;
    if Length(LSources) = 0 then
    begin
      LParentId := '';
      if (LJob.Find('request') <> nil) and (LJob.Find('request').JSONType = jtObject) then
        LParentId := LJob.Objects['request'].Get('parent_job_id', '');
      if LParentId <> '' then
      begin
        try
          LParentJob := ReadStudioJob(ACatalogRoot, LParentId);
          if (LParentJob.Find('results') <> nil) and (LParentJob.Find('results').JSONType = jtObject) then
          begin
            LParentRes := LParentJob.Objects['results'];
            LSources := ExtractSourceMotifsFromResults(LParentRes, LTonic);
          end;
        except
          LSources := nil;
        end;
      end;
    end;

    LBarCount := 16;
    LPhrasesArr := nil;
    LPrimarySlot := 0;
    if (LRes.Find('phrase_graph') <> nil) and (LRes.Find('phrase_graph').JSONType = jtObject) then
    begin
      LBarCount := Max(2, LRes.Objects['phrase_graph'].Get('bar_count', 16));
      LPrimarySlot := LRes.Objects['phrase_graph'].Get('primary_hook_slot', 0);
      if (LRes.Objects['phrase_graph'].Find('phrases') <> nil) and
         (LRes.Objects['phrase_graph'].Find('phrases').JSONType = jtArray) then
        LPhrasesArr := LRes.Objects['phrase_graph'].Arrays['phrases'];
    end;

    LReqRetBar := -1;
    if (LJob.Find('request') <> nil) and (LJob.Find('request').JSONType = jtObject) then
    begin
      LReqObj := LJob.Objects['request'];
      LDirsObj := nil;
      if (LReqObj.Find('directions') <> nil) and (LReqObj.Find('directions').JSONType = jtObject) then
        LDirsObj := LReqObj.Objects['directions']
      else if (LReqObj.Find('multi_graph') <> nil) and (LReqObj.Find('multi_graph').JSONType = jtObject) then
      begin
        LMgObj := LReqObj.Objects['multi_graph'];
        if (LMgObj.Find('directions') <> nil) and (LMgObj.Find('directions').JSONType = jtObject) then
          LDirsObj := LMgObj.Objects['directions'];
      end
      else if (LReqObj.Find('instrumental') <> nil) and (LReqObj.Find('instrumental').JSONType = jtObject) and
              (LReqObj.Objects['instrumental'].Find('multi_graph') <> nil) and
              (LReqObj.Objects['instrumental'].Find('multi_graph').JSONType = jtObject) then
      begin
        LMgObj := LReqObj.Objects['instrumental'].Objects['multi_graph'];
        if (LMgObj.Find('directions') <> nil) and (LMgObj.Find('directions').JSONType = jtObject) then
          LDirsObj := LMgObj.Objects['directions'];
      end;
      if (LDirsObj <> nil) and (LDirsObj.Get('return_bar', 0) > 0) then
        LReqRetBar := LDirsObj.Get('return_bar', 0) - 1;
    end;

    LGenerated := ExtractPerformedLeadPhrases(ACatalogRoot, LRes, LBarCount);
    LReport := EvaluateHookKinshipBatch(LSources, LGenerated);

    if (LRes.Find('hook_return_constraints') <> nil) and
       (LRes.Find('hook_return_constraints').JSONType = jtArray) then
      LRetArr := TJSONArray(LRes.Arrays['hook_return_constraints'].Clone)
    else
      LRetArr := BuildHookReturnConstraintsJSON(LPhrasesArr, LPrimarySlot, LReqRetBar);

    LCompsArr := TJSONArray.Create;
    for I := 0 to High(LReport.Comparisons) do
    begin
      LRow := TJSONObject.Create;
      LRow.Add('generated_phrase', LReport.Comparisons[I].GeneratedIndex);
      LRow.Add('start_bar', LReport.Comparisons[I].GeneratedBarStart);
      LRow.Add('end_bar', LReport.Comparisons[I].GeneratedBarEnd);
      LRow.Add('best_source_motif', LReport.Comparisons[I].SourceIndex);
      LRow.Add('source_attacks', LReport.Comparisons[I].SourceAttackCount);
      LRow.Add('generated_attacks', LReport.Comparisons[I].GeneratedAttackCount);
      LRow.Add('interval_similarity_01', Round(LReport.Comparisons[I].IntervalSimilarity01 * 1000.0) / 1000.0);
      LRow.Add('rhythm_similarity_01', Round(LReport.Comparisons[I].RhythmSimilarity01 * 1000.0) / 1000.0);
      LRow.Add('contour_similarity_01', Round(LReport.Comparisons[I].ContourSimilarity01 * 1000.0) / 1000.0);
      LRow.Add('boundary_similarity_01', Round(LReport.Comparisons[I].BoundarySimilarity01 * 1000.0) / 1000.0);
      LRow.Add('exact_pitch_match_01', Round(LReport.Comparisons[I].ExactPitchMatch01 * 1000.0) / 1000.0);
      LRow.Add('kinship_score_01', Round(LReport.Comparisons[I].KinshipScore01 * 1000.0) / 1000.0);
      LRow.Add('transposition_semitones', LReport.Comparisons[I].TranspositionSemitones);
      LRow.Add('is_exact_copy', LReport.Comparisons[I].IsExactCopy);
      LRow.Add('kind', HookComparisonKindName(LReport.Comparisons[I].Kind));
      LRow.Add('summary', LReport.Comparisons[I].Summary);
      LCompsArr.Add(LRow);
    end;

    Result := TJSONObject.Create;
    Result.Add('format', StudioHookCompareFormat);
    Result.Add('job_id', AJobId);
    Result.Add('plan_sha256', LRes.Get('plan_sha256', ''));
    Result.Add('source_motif_count', LReport.SourceMotifCount);
    Result.Add('generated_phrase_count', LReport.GeneratedPhraseCount);
    Result.Add('best_kinship_01', Round(LReport.BestKinshipScore01 * 1000.0) / 1000.0);
    Result.Add('mean_kinship_01', Round(LReport.MeanKinshipScore01 * 1000.0) / 1000.0);
    Result.Add('best_phrase_index', LReport.BestPhraseIndex);
    Result.Add('best_phrase_bar_start', LReport.BestPhraseBarStart);
    Result.Add('best_phrase_bar_end', LReport.BestPhraseBarEnd);
    Result.Add('best_source_motif', LReport.BestSourceMotifIndex);
    Result.Add('coverage_01', Round(LReport.CoverageRatio01 * 1000.0) / 1000.0);
    Result.Add('shared_motion_count', LReport.SharedMotionCount);
    Result.Add('exact_copy_count', LReport.ExactCopyCount);
    Result.Add('octave_copy_count', LReport.OctaveCopyCount);
    Result.Add('transposed_copy_count', LReport.TransposedCopyCount);
    Result.Add('unrelated_count', LReport.UnrelatedCount);
    Result.Add('exact_copy_flagged', (LReport.ExactCopyCount + LReport.OctaveCopyCount + LReport.TransposedCopyCount) > 0);
    Result.Add('comparisons', LCompsArr);
    Result.Add('return_constraints', LRetArr);
  finally
    LStreamJson.Free;
    LParentJob.Free;
    LJob.Free;
  end;
end;

end.
