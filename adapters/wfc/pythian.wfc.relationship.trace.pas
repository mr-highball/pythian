(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.relationship.trace;

{$mode delphi}
{$H+}

{ Read-only WFC musical relationship opportunity tracer (Stage R1).
  Reuses QueryMotifReplyEligibility in pythian.wfc.hook, TReplyLink in
  pythian.music.proposal, TMotifExample / TLearnedTwoBarPocket in
  pythian.wfc.style.learner, and portable trace types in
  pythian.music.relationships.

  Zero-diff guarantee: tracing performs zero RNG draws, zero solver mutations,
  and leaves all decisions and rendered audio bytes bit-identical. }

interface

uses
  SysUtils,
  Math,
  fpjson,
  pythian.music.proposal,
  pythian.music.relationships,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook;

type
  TRelationshipLiveTraceSink = procedure(const APassName: String;
    const AChapterIndex: Integer; const AFirstBar: Int64;
    const AProd: TProductionPlan; const APhrase: TPhrasePlan;
    const AMotifs: TLearnedMotifBank; const ATotalCells: Int64;
    const ATempoMicroseconds: Integer) of object;

{ Traces all supported call->answer reply opportunities for a live chapter
  production + phrase plan snapshot without mutating any state or RNG. }
procedure TraceLiveChapterReplyOpportunities(
  const APassName: String;
  const AChapterIndex: Integer;
  const AFirstBar: Int64;
  const AProd: TProductionPlan;
  const APhrase: TPhrasePlan;
  const AMotifs: TLearnedMotifBank;
  const ATotalCells: Int64;
  const ATempoMicroseconds: Integer;
  var AReport: TRelationshipTraceReport;
  const APhraseFilter: Integer = -1);

{ Canonical JSON encoding of TRelationshipTraceReport shared by CLI, Studio and MCP. }
function EncodeRelationshipTraceReportJSON(const AReport: TRelationshipTraceReport): TJSONObject;

implementation

function FindOrCreateEntry(var AReport: TRelationshipTraceReport;
  const AOccId: String): Integer;
var
  I, N: Integer;
begin
  for I := 0 to High(AReport.Entries) do
    if AReport.Entries[I].Occurrence.OccurrenceId = AOccId then
      Exit(I);
  N := Length(AReport.Entries);
  SetLength(AReport.Entries, N + 1);
  AReport.Entries[N] := Default(TRelationshipTraceEntry);
  Result := N;
end;

procedure TraceLiveChapterReplyOpportunities(
  const APassName: String;
  const AChapterIndex: Integer;
  const AFirstBar: Int64;
  const AProd: TProductionPlan;
  const APhrase: TPhrasePlan;
  const AMotifs: TLearnedMotifBank;
  const ATotalCells: Int64;
  const ATempoMicroseconds: Integer;
  var AReport: TRelationshipTraceReport;
  const APhraseFilter: Integer);
var
  P, I, B, LSlot, LExIdx, LMaxActive, LEntryIdx, LCallBar, LAnsBar: Integer;
  LAllowed, LLate: THookSteps;
  LElig: TMotifReplyEligibility;
  LRef: TSourceRelationRef;
  LOcc: TRelationshipOccurrenceId;
  LSnap: TRelationshipPassSnapshot;
  LStepSec, LBarStartSec: Double;
  LCallInDrop, LAnsInDrop: Boolean;
begin
  if (not APhrase.Solved) or (not AProd.Solved) then Exit;
  if ATempoMicroseconds > 0 then
    LStepSec := (ATempoMicroseconds / 1000000.0) * 0.5
  else
    LStepSec := 0.30;
  if (AReport.TempoBpm <= 0.0) and (ATempoMicroseconds > 0) then
    AReport.TempoBpm := 60000000.0 / ATempoMicroseconds;

  for P := 0 to High(APhrase.Phrases) do
  begin
    if (APhraseFilter >= 0) and (P <> APhraseFilter) then Continue;
    with APhrase.Phrases[P] do
    begin
      LSlot := MotifSlot;
      if PlaysHook or VocalActive or (Density = pcdTacet) or
         not (Role in [prLearnedMotif, prLearnedVar]) or
         (LSlot < 0) or (LSlot > High(AMotifs.Motifs)) then Continue;

      LAllowed := [];
      LLate := [];
      LMaxActive := 16;
      if Density = pcdSparseSing then
        LMaxActive := Round(16 * (100 - BreathPct) / 100);
      for I := 0 to 15 do
      begin
        if AFirstBar * 8 + P * 16 + I >= ATotalCells then Break;
        B := P * 2 + I div 8;
        if B > High(AProd.Bars) then Break;
        if AProd.Bars[B].Arc = pakDrop then
          Continue;
        Include(LAllowed, I);
        if (Density = pcdSparseSing) and (I >= 12) then Include(LLate, I);
      end;

      LElig := QueryMotifReplyEligibility(AMotifs.Motifs[LSlot], LAllowed, LLate, LMaxActive);
      for LExIdx := 0 to LElig.ExampleCount - 1 do
      begin
        if not LElig.Examples[LExIdx].HasRawLink then Continue;
        LRef := Default(TSourceRelationRef);
        LRef.Kind := mrkCallAnswer;
        LRef.SourceId := AMotifs.Motifs[LSlot].Examples[LExIdx].SourceId;
        LRef.SampleRate := AMotifs.Motifs[LSlot].Examples[LExIdx].SampleRate;
        LRef.FirstFrame := AMotifs.Motifs[LSlot].Examples[LExIdx].FirstFrame;
        LRef.EndFrame := AMotifs.Motifs[LSlot].Examples[LExIdx].EndFrame;
        LRef.MotifSlot := LSlot;
        LRef.ExampleIndex := LExIdx;
        LRef.RoleName := 'lead';
        LRef.Link := AMotifs.Motifs[LSlot].Examples[LExIdx].ReplyLink;
        LRef.ReplyLowRmsPct := AMotifs.Motifs[LSlot].Examples[LExIdx].ReplyLowPercent;
        LRef.Origin := roMeasuredSource;
        LRef.RelationId := MakeSourceRelationId(mrkCallAnswer, LRef.SourceId,
          LRef.SampleRate, LRef.FirstFrame, LRef.EndFrame,
          LRef.Link.First, LRef.Link.Second, LRef.Link.Span);
        AddRelationshipString(LRef.KnownEvidence, 'reply_link');
        if AMotifs.Motifs[LSlot].Examples[LExIdx].Lead.BackingBreaks <> [] then
          AddRelationshipString(LRef.KnownEvidence, 'backing_breaks');
        if LRef.ReplyLowRmsPct > 0 then
          AddRelationshipString(LRef.KnownEvidence, 'reply_low_rms_pct')
        else
          AddRelationshipString(LRef.MissingEvidence, 'reply_low_rms_pct');

        LOcc := Default(TRelationshipOccurrenceId);
        LOcc.ChapterIndex := AChapterIndex;
        LOcc.PhraseIndex := P;
        LOcc.StartBar := Integer(AFirstBar) + StartBar;
        LOcc.EndBar := Integer(AFirstBar) + EndBar;
        LOcc.MotifSlot := LSlot;
        LOcc.OccurrenceId := MakeRelationshipOccurrenceId(
          AChapterIndex, P, LOcc.StartBar, LOcc.EndBar, LSlot, LRef.RelationId);

        LEntryIdx := FindOrCreateEntry(AReport, LOcc.OccurrenceId);
        AReport.Entries[LEntryIdx].SourceRef := LRef;
        AReport.Entries[LEntryIdx].Occurrence := LOcc;

        LBarStartSec := (AFirstBar + P * 2) * 8.0 * LStepSec;
        AReport.Entries[LEntryIdx].CallAuditionStartSec := LBarStartSec + LRef.Link.First * LStepSec;
        AReport.Entries[LEntryIdx].CallAuditionEndSec := LBarStartSec + (LRef.Link.First + LRef.Link.Span) * LStepSec;
        AReport.Entries[LEntryIdx].AnswerAuditionStartSec := LBarStartSec + LRef.Link.Second * LStepSec;
        AReport.Entries[LEntryIdx].AnswerAuditionEndSec := LBarStartSec + (LRef.Link.Second + LRef.Link.Span) * LStepSec;

        LSnap := Default(TRelationshipPassSnapshot);
        LSnap.PassName := APassName;
        LSnap.FirstAffectedPart := 'lead';
        LSnap.FirstAffectedStep := LRef.Link.Second;

        LCallBar := P * 2 + (LRef.Link.First div 8);
        LAnsBar := P * 2 + (LRef.Link.Second div 8);
        LCallInDrop := (LCallBar >= 0) and (LCallBar <= High(AProd.Bars)) and (AProd.Bars[LCallBar].Arc = pakDrop);
        LAnsInDrop := (LAnsBar >= 0) and (LAnsBar <= High(AProd.Bars)) and (AProd.Bars[LAnsBar].Arc = pakDrop);

        if LElig.Examples[LExIdx].CanLink then
        begin
          AddRelationshipString(LSnap.CandidateDomain, 'linked');
          AddRelationshipString(LSnap.CandidateDomain, 'independent');
          AddRelationshipString(LSnap.CandidateDomain, 'through');
          LSnap.Excluded := False;
          if Reply.Linked and (Reply.SourceIndex = LExIdx) then
          begin
            LSnap.ChosenOption := 'linked';
            AReport.Entries[LEntryIdx].LinkOffered := True;
            AReport.Entries[LEntryIdx].LinkChosen := True;
            AReport.Entries[LEntryIdx].SecondTailVaried := Reply.SecondTailVaried;
            AReport.Entries[LEntryIdx].SecondTailKind := Reply.SecondTailKind;
            AReport.Entries[LEntryIdx].SecondTailPitchDelta := Reply.SecondTailPitchDelta;
            AReport.Entries[LEntryIdx].KitVelocityPct := Reply.KitVelocityPercent;
            AReport.Entries[LEntryIdx].Outcome := rokPlayedLinked;
          end
          else if Reply.LinkOffered and (Reply.SourceIndex = LExIdx) then
          begin
            LSnap.ChosenOption := 'independent';
            AReport.Entries[LEntryIdx].LinkOffered := True;
            AReport.Entries[LEntryIdx].Outcome := rokPlayedIndependent;
          end
          else if Reply.SourceIndex >= 0 then
          begin
            LSnap.ChosenOption := 'other_example_or_through';
            AReport.Entries[LEntryIdx].Outcome := rokUnchosenOption;
          end
          else
          begin
            LSnap.ChosenOption := 'pending';
            AReport.Entries[LEntryIdx].Outcome := rokUnchosenOption;
          end;
        end
        else
        begin
          if LElig.Examples[LExIdx].RunCount > 0 then
            AddRelationshipString(LSnap.CandidateDomain, 'independent');
          AddRelationshipString(LSnap.CandidateDomain, 'through');
          LSnap.Excluded := True;
          LSnap.ChosenOption := 'no_offer';
          if LAnsInDrop or LCallInDrop then
          begin
            if LAnsInDrop then
            begin
              LSnap.ExclusionReason := Format('bar_%d_arc_drop_excludes_answer_steps_%d..%d',
                [Integer(AFirstBar) + LAnsBar, LRef.Link.Second, LRef.Link.Second + LRef.Link.Span - 1]);
              if AProd.Bars[LAnsBar].Pinned then
                LSnap.EarlierDecisionHint := Format('production.bar[%d].arc=arc_drop (operator_pinned; must stand)',
                  [Integer(AFirstBar) + LAnsBar])
              else
                LSnap.EarlierDecisionHint := Format('production.bar[%d].arc=arc_drop (unlocked; reconsiderable before PlanMotifReplies)',
                  [Integer(AFirstBar) + LAnsBar]);
            end
            else
            begin
              LSnap.ExclusionReason := Format('bar_%d_arc_drop_excludes_call_steps_%d..%d',
                [Integer(AFirstBar) + LCallBar, LRef.Link.First, LRef.Link.First + LRef.Link.Span - 1]);
              LSnap.EarlierDecisionHint := Format('production.bar[%d].arc=arc_drop (pinned=%s)',
                [Integer(AFirstBar) + LCallBar, BoolToStr(AProd.Bars[LCallBar].Pinned, True)]);
            end;
            AReport.Entries[LEntryIdx].Outcome := rokArrangementConflict;
          end
          else if LElig.Examples[LExIdx].BlockedByBudget then
          begin
            LSnap.ExclusionReason := Format('phrase_activity_budget_max_%d_excludes_linked_answer', [LMaxActive]);
            LSnap.EarlierDecisionHint := Format('phrase[%d].density=%d_breath=%d', [P, Ord(Density), BreathPct]);
            AReport.Entries[LEntryIdx].Outcome := rokArrangementConflict;
          end
          else
          begin
            LSnap.ExclusionReason := 'example_steps_unsupported_by_source_evidence';
            AReport.Entries[LEntryIdx].Outcome := rokUnavailableEvidence;
          end;

          if AReport.Entries[LEntryIdx].FirstExcludingPass = '' then
          begin
            AReport.Entries[LEntryIdx].FirstExcludingPass := APassName;
            if LElig.Examples[LExIdx].CanLinkUnconstrained then
            begin
              AddRelationshipString(AReport.Entries[LEntryIdx].StillLegalBeforeExclusion, 'linked');
              AddRelationshipString(AReport.Entries[LEntryIdx].StillLegalBeforeExclusion, 'independent');
              AddRelationshipString(AReport.Entries[LEntryIdx].StillLegalBeforeExclusion, 'through');
            end;
            AReport.Entries[LEntryIdx].EarlierDecisionThatCouldChange := LSnap.EarlierDecisionHint;
          end;
        end;
        AppendRelationshipSnapshot(AReport.Entries[LEntryIdx], LSnap);
      end;
    end;
  end;
  FinalizeRelationshipTraceReport(AReport);
end;

function StrArrayToJSON(const AList: TRelationshipStringArray): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AList) do
    Result.Add(AList[I]);
end;

function IntArrayToJSON(const AList: TRelationshipIntArray): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AList) do
    Result.Add(AList[I]);
end;

function EncodeRelationshipTraceReportJSON(const AReport: TRelationshipTraceReport): TJSONObject;
var
  LEntries, LSnaps: TJSONArray;
  LEObj, LSrcObj, LOccObj, LLinkObj, LSnapObj: TJSONObject;
  I, J: Integer;
  E: TRelationshipTraceEntry;
  S: TRelationshipPassSnapshot;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.music.relationship.trace.v1');
  Result.Add('version', AReport.Version);
  Result.Add('subject_id', AReport.SubjectId);
  Result.Add('trace_source', AReport.TraceSource);
  Result.Add('tempo_bpm', AReport.TempoBpm);
  Result.Add('supported_opportunities', AReport.SupportedOpportunities);
  Result.Add('linked_choices', AReport.LinkedChoices);
  Result.Add('played_linked', AReport.PlayedLinked);
  Result.Add('planned_linked_unverified', AReport.PlannedLinkedUnverified);
  Result.Add('independent_choices', AReport.IndependentChoices);
  Result.Add('arrangement_conflicts', AReport.ArrangementConflicts);
  Result.Add('dropped_in_performance', AReport.DroppedInPerformance);
  Result.Add('obscured_in_mix', AReport.ObscuredInMix);
  Result.Add('unavailable_evidence', AReport.UnavailableEvidence);
  Result.Add('missing_fields', StrArrayToJSON(AReport.MissingFields));

  LEntries := TJSONArray.Create;
  for I := 0 to High(AReport.Entries) do
  begin
    E := AReport.Entries[I];
    LEObj := TJSONObject.Create;
    LSrcObj := TJSONObject.Create;
    LSrcObj.Add('relation_id', E.SourceRef.RelationId);
    LSrcObj.Add('kind', MusicalRelationKindName(E.SourceRef.Kind));
    LSrcObj.Add('source_id', E.SourceRef.SourceId);
    LSrcObj.Add('sample_rate', E.SourceRef.SampleRate);
    LSrcObj.Add('first_frame', E.SourceRef.FirstFrame);
    LSrcObj.Add('end_frame', E.SourceRef.EndFrame);
    LSrcObj.Add('motif_slot', E.SourceRef.MotifSlot);
    LSrcObj.Add('example_index', E.SourceRef.ExampleIndex);
    LSrcObj.Add('role', E.SourceRef.RoleName);
    LSrcObj.Add('origin', RelationshipOriginName(E.SourceRef.Origin));
    LSrcObj.Add('reply_low_rms_pct', E.SourceRef.ReplyLowRmsPct);
    LLinkObj := TJSONObject.Create;
    LLinkObj.Add('first_step', E.SourceRef.Link.First);
    LLinkObj.Add('second_step', E.SourceRef.Link.Second);
    LLinkObj.Add('span', E.SourceRef.Link.Span);
    LLinkObj.Add('similarity_1000', E.SourceRef.Link.Similarity1000);
    LLinkObj.Add('lag_frames', E.SourceRef.Link.LagFrames);
    LSrcObj.Add('reply_link', LLinkObj);
    LSrcObj.Add('known_evidence', StrArrayToJSON(E.SourceRef.KnownEvidence));
    LSrcObj.Add('missing_evidence', StrArrayToJSON(E.SourceRef.MissingEvidence));
    LEObj.Add('source_relation', LSrcObj);

    LOccObj := TJSONObject.Create;
    LOccObj.Add('occurrence_id', E.Occurrence.OccurrenceId);
    LOccObj.Add('chapter_index', E.Occurrence.ChapterIndex);
    LOccObj.Add('phrase_index', E.Occurrence.PhraseIndex);
    LOccObj.Add('start_bar', E.Occurrence.StartBar);
    LOccObj.Add('end_bar', E.Occurrence.EndBar);
    LOccObj.Add('motif_slot', E.Occurrence.MotifSlot);
    LEObj.Add('occurrence', LOccObj);

    LEObj.Add('outcome', RelationshipOutcomeName(E.Outcome));
    LEObj.Add('first_excluding_pass', E.FirstExcludingPass);
    LEObj.Add('still_legal_before_exclusion', StrArrayToJSON(E.StillLegalBeforeExclusion));
    LEObj.Add('earlier_decision_that_could_change', E.EarlierDecisionThatCouldChange);
    LEObj.Add('link_offered', E.LinkOffered);
    LEObj.Add('link_chosen', E.LinkChosen);
    LEObj.Add('second_tail_varied', E.SecondTailVaried);
    LEObj.Add('second_tail_kind', E.SecondTailKind);
    LEObj.Add('second_tail_pitch_delta', E.SecondTailPitchDelta);
    LEObj.Add('kit_velocity_pct', E.KitVelocityPct);
    LEObj.Add('call_audition_start_sec', E.CallAuditionStartSec);
    LEObj.Add('call_audition_end_sec', E.CallAuditionEndSec);
    LEObj.Add('answer_audition_start_sec', E.AnswerAuditionStartSec);
    LEObj.Add('answer_audition_end_sec', E.AnswerAuditionEndSec);
    LEObj.Add('call_performed_attacks', E.CallPerformedAttacks);
    LEObj.Add('answer_performed_attacks', E.AnswerPerformedAttacks);
    LEObj.Add('call_performed_pitches', IntArrayToJSON(E.CallPerformedPitches));
    LEObj.Add('answer_performed_pitches', IntArrayToJSON(E.AnswerPerformedPitches));
    LEObj.Add('has_mix_audit', E.HasMixAudit);
    LEObj.Add('dry_answer_rms_db', E.DryAnswerRmsDb);
    LEObj.Add('mix_answer_rms_db', E.MixAnswerRmsDb);
    LEObj.Add('answer_obscuration_margin_db', E.AnswerObscurationMarginDb);
    LEObj.Add('missing_fields', StrArrayToJSON(E.MissingFields));

    LSnaps := TJSONArray.Create;
    for J := 0 to High(E.Snapshots) do
    begin
      S := E.Snapshots[J];
      LSnapObj := TJSONObject.Create;
      LSnapObj.Add('pass_name', S.PassName);
      LSnapObj.Add('candidate_domain', StrArrayToJSON(S.CandidateDomain));
      LSnapObj.Add('chosen_option', S.ChosenOption);
      LSnapObj.Add('excluded', S.Excluded);
      LSnapObj.Add('exclusion_reason', S.ExclusionReason);
      LSnapObj.Add('earlier_decision_hint', S.EarlierDecisionHint);
      LSnapObj.Add('first_affected_part', S.FirstAffectedPart);
      LSnapObj.Add('first_affected_step', S.FirstAffectedStep);
      LSnaps.Add(LSnapObj);
    end;
    LEObj.Add('snapshots', LSnaps);
    LEntries.Add(LEObj);
  end;
  Result.Add('entries', LEntries);
end;

end.
