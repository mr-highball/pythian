(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.relationships;

{$mode delphi}
{$H+}

{ Portable musical relationship and opportunity trace contracts (native + pas2js).
  Strictly independent of WFC, browser APIs, audio devices and filesystems.
  Keeps source coordinates strictly separate from generated song coordinates so
  one source relation can be traced across passes, chapters, evolution and
  performance without altering any musical decision or RNG stream. }

interface

uses
  SysUtils,
  Math,
  pythian.music.proposal;

const
  MusicalRelationshipTraceVersion = 1;

type
  TMusicalRelationKind = (
    mrkCallAnswer,
    mrkBassKitAccent,
    mrkPhraseEndEntry
  );

  TRelationshipOrigin = (
    roMeasuredSource,
    roLearnedCorpus,
    roOperatorDirection,
    roChildDiscovery,
    roPriorFallback
  );

  TRelationshipOutcomeKind = (
    rokUnavailableEvidence,
    rokUnchosenOption,
    rokArrangementConflict,
    rokDroppedInPerformance,
    rokObscuredInMix,
    rokPlayedLinked,
    rokPlannedLinkedUnverified,
    rokPlayedIndependent
  );

  TRelationshipStringArray = array of String;
  TRelationshipIntArray = array of Integer;

  { Compact source-anchored relation identity reusing TReplyLink.
    Source coordinates belong strictly to the recording; generated locations
    live exclusively on TRelationshipOccurrenceId. }
  TSourceRelationRef = record
    RelationId: String;
    Kind: TMusicalRelationKind;
    SourceId: String;
    SampleRate: Integer;
    FirstFrame: Int64;
    EndFrame: Int64;
    MotifSlot: Integer;
    ExampleIndex: Integer;
    RoleName: String;
    Link: TReplyLink;
    ReplyLowRmsPct: Integer;
    KnownEvidence: TRelationshipStringArray;
    MissingEvidence: TRelationshipStringArray;
    Origin: TRelationshipOrigin;
  end;

  { Stable occurrence identity for one opportunity inside a generated piece. }
  TRelationshipOccurrenceId = record
    OccurrenceId: String;
    ChapterIndex: Integer;
    PhraseIndex: Integer;
    StartBar: Integer;
    EndBar: Integer;
    MotifSlot: Integer;
  end;

  { Read-only pass snapshot recording legal alternatives, choice, and any exclusion. }
  TRelationshipPassSnapshot = record
    PassName: String;
    CandidateDomain: TRelationshipStringArray;
    ChosenOption: String;
    Excluded: Boolean;
    ExclusionReason: String;
    EarlierDecisionHint: String;
    FirstAffectedPart: String;
    FirstAffectedStep: Integer;
  end;
  TRelationshipPassSnapshots = array of TRelationshipPassSnapshot;

  { Full cross-pass trace of one musical relationship opportunity. }
  TRelationshipTraceEntry = record
    SourceRef: TSourceRelationRef;
    Occurrence: TRelationshipOccurrenceId;
    Outcome: TRelationshipOutcomeKind;
    FirstExcludingPass: String;
    StillLegalBeforeExclusion: TRelationshipStringArray;
    EarlierDecisionThatCouldChange: String;
    LinkOffered: Boolean;
    LinkChosen: Boolean;
    SecondTailVaried: Boolean;
    SecondTailKind: String;
    SecondTailPitchDelta: Integer;
    KitVelocityPct: Integer;
    CallAuditionStartSec: Double;
    CallAuditionEndSec: Double;
    AnswerAuditionStartSec: Double;
    AnswerAuditionEndSec: Double;
    CallPerformedAttacks: Integer;
    AnswerPerformedAttacks: Integer;
    CallPerformedPitches: TRelationshipIntArray;
    AnswerPerformedPitches: TRelationshipIntArray;
    HasMixAudit: Boolean;
    DryAnswerRmsDb: Double;
    MixAnswerRmsDb: Double;
    AnswerObscurationMarginDb: Double;
    Snapshots: TRelationshipPassSnapshots;
    MissingFields: TRelationshipStringArray;
  end;
  TRelationshipTraceEntries = array of TRelationshipTraceEntry;

  TRelationshipTraceReport = record
    Version: Integer;
    SubjectId: String;
    TraceSource: String;
    TempoBpm: Double;
    SupportedOpportunities: Integer;
    LinkedChoices: Integer;
    IndependentChoices: Integer;
    ArrangementConflicts: Integer;
    DroppedInPerformance: Integer;
    ObscuredInMix: Integer;
    PlayedLinked: Integer;
    PlannedLinkedUnverified: Integer;
    UnavailableEvidence: Integer;
    Entries: TRelationshipTraceEntries;
    MissingFields: TRelationshipStringArray;
  end;

function MusicalRelationKindName(const AKind: TMusicalRelationKind): String;
function RelationshipOriginName(const AOrigin: TRelationshipOrigin): String;
function RelationshipOutcomeName(const AOutcome: TRelationshipOutcomeKind): String;

function MakeSourceRelationId(const AKind: TMusicalRelationKind;
  const ASourceId: String; const ASampleRate: Integer;
  const AFirstFrame, AEndFrame: Int64; const AFirstStep, ASecondStep, ASpan: Integer): String;
function MakeRelationshipOccurrenceId(const AChapterIndex, APhraseIndex,
  AStartBar, AEndBar, AMotifSlot: Integer; const ARelationId: String): String;

function EmptyRelationshipTraceReport(const ASubjectId: String;
  const ATempoBpm: Double = 0.0): TRelationshipTraceReport;
procedure AddRelationshipString(var AList: TRelationshipStringArray; const AValue: String);
procedure AppendRelationshipSnapshot(var AEntry: TRelationshipTraceEntry;
  const ASnap: TRelationshipPassSnapshot);
procedure FinalizeRelationshipTraceReport(var AReport: TRelationshipTraceReport);
function FormatRelationshipTraceText(const AReport: TRelationshipTraceReport): String;

implementation

function MusicalRelationKindName(const AKind: TMusicalRelationKind): String;
begin
  case AKind of
    mrkCallAnswer:     Result := 'call_answer';
    mrkBassKitAccent:  Result := 'bass_kit_accent';
    mrkPhraseEndEntry: Result := 'phrase_end_entry';
  else
    Result := 'call_answer';
  end;
end;

function RelationshipOriginName(const AOrigin: TRelationshipOrigin): String;
begin
  case AOrigin of
    roMeasuredSource:    Result := 'measured_source';
    roLearnedCorpus:     Result := 'learned_corpus';
    roOperatorDirection: Result := 'operator_direction';
    roChildDiscovery:    Result := 'child_discovery';
    roPriorFallback:     Result := 'prior_fallback';
  else
    Result := 'measured_source';
  end;
end;

function RelationshipOutcomeName(const AOutcome: TRelationshipOutcomeKind): String;
begin
  case AOutcome of
    rokUnavailableEvidence:  Result := 'unavailable_evidence';
    rokUnchosenOption:       Result := 'unchosen_option';
    rokArrangementConflict:  Result := 'arrangement_conflict';
    rokDroppedInPerformance: Result := 'dropped_in_performance';
    rokObscuredInMix:           Result := 'obscured_in_mix';
    rokPlayedLinked:            Result := 'played_linked';
    rokPlannedLinkedUnverified: Result := 'planned_linked_unverified';
    rokPlayedIndependent:       Result := 'played_independent';
  else
    Result := 'unavailable_evidence';
  end;
end;

function MakeSourceRelationId(const AKind: TMusicalRelationKind;
  const ASourceId: String; const ASampleRate: Integer;
  const AFirstFrame, AEndFrame: Int64; const AFirstStep, ASecondStep, ASpan: Integer): String;
var
  LSrcTag: String;
begin
  LSrcTag := Trim(ASourceId);
  if Length(LSrcTag) > 16 then
    LSrcTag := Copy(LSrcTag, 1, 16);
  if LSrcTag = '' then
    LSrcTag := 'unknown';
  Result := Format('%s:%s@%d:%d..%d:s%d->%d+%d',
    [MusicalRelationKindName(AKind), LSrcTag, ASampleRate,
     AFirstFrame, AEndFrame, AFirstStep, ASecondStep, ASpan]);
end;

function MakeRelationshipOccurrenceId(const AChapterIndex, APhraseIndex,
  AStartBar, AEndBar, AMotifSlot: Integer; const ARelationId: String): String;
begin
  Result := Format('ch%d:phr%d:b%d..%d:slot%d:%s',
    [AChapterIndex, APhraseIndex, AStartBar, AEndBar, AMotifSlot, ARelationId]);
end;

function EmptyRelationshipTraceReport(const ASubjectId: String;
  const ATempoBpm: Double): TRelationshipTraceReport;
begin
  Result := Default(TRelationshipTraceReport);
  Result.Version := MusicalRelationshipTraceVersion;
  Result.SubjectId := ASubjectId;
  Result.TraceSource := 'live_pass_trace';
  Result.TempoBpm := ATempoBpm;
end;

procedure AddRelationshipString(var AList: TRelationshipStringArray; const AValue: String);
var
  I, N: Integer;
  LV: String;
begin
  LV := Trim(AValue);
  if LV = '' then Exit;
  for I := 0 to High(AList) do
    if AList[I] = LV then Exit;
  N := Length(AList);
  SetLength(AList, N + 1);
  AList[N] := LV;
end;

procedure AppendRelationshipSnapshot(var AEntry: TRelationshipTraceEntry;
  const ASnap: TRelationshipPassSnapshot);
var
  N: Integer;
begin
  N := Length(AEntry.Snapshots);
  SetLength(AEntry.Snapshots, N + 1);
  AEntry.Snapshots[N] := ASnap;
end;

procedure FinalizeRelationshipTraceReport(var AReport: TRelationshipTraceReport);
var
  I: Integer;
begin
  AReport.SupportedOpportunities := 0;
  AReport.LinkedChoices := 0;
  AReport.IndependentChoices := 0;
  AReport.ArrangementConflicts := 0;
  AReport.DroppedInPerformance := 0;
  AReport.ObscuredInMix := 0;
  AReport.PlayedLinked := 0;
  AReport.PlannedLinkedUnverified := 0;
  AReport.UnavailableEvidence := 0;
  for I := 0 to High(AReport.Entries) do
  begin
    if AReport.Entries[I].Outcome <> rokUnavailableEvidence then
      Inc(AReport.SupportedOpportunities);
    if AReport.Entries[I].LinkChosen then
      Inc(AReport.LinkedChoices);
    case AReport.Entries[I].Outcome of
      rokUnavailableEvidence:     Inc(AReport.UnavailableEvidence);
      rokArrangementConflict:     Inc(AReport.ArrangementConflicts);
      rokDroppedInPerformance:    Inc(AReport.DroppedInPerformance);
      rokObscuredInMix:           Inc(AReport.ObscuredInMix);
      rokPlayedLinked:            Inc(AReport.PlayedLinked);
      rokPlannedLinkedUnverified: Inc(AReport.PlannedLinkedUnverified);
      rokPlayedIndependent, rokUnchosenOption: Inc(AReport.IndependentChoices);
    end;
  end;
end;

function JoinStrings(const AList: TRelationshipStringArray): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AList) do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + AList[I];
  end;
end;

function JoinInts(const AList: TRelationshipIntArray): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AList) do
  begin
    if I > 0 then Result := Result + '/';
    Result := Result + IntToStr(AList[I]);
  end;
end;

function FormatRelationshipTraceText(const AReport: TRelationshipTraceReport): String;
var
  I, J: Integer;
  E: TRelationshipTraceEntry;
  S: TRelationshipPassSnapshot;
begin
  Result := Format(
    '=== Relationship Opportunity Trace: %s (v%d, source=%s, bpm=%.1f) ===' + LineEnding +
    'Summary: supported=%d linked=%d played_linked=%d planned_unverified=%d independent=%d arrangement_conflict=%d dropped_perf=%d obscured_mix=%d unavailable=%d' + LineEnding,
    [AReport.SubjectId, AReport.Version, AReport.TraceSource, AReport.TempoBpm,
     AReport.SupportedOpportunities, AReport.LinkedChoices, AReport.PlayedLinked,
     AReport.PlannedLinkedUnverified, AReport.IndependentChoices,
     AReport.ArrangementConflicts, AReport.DroppedInPerformance,
     AReport.ObscuredInMix, AReport.UnavailableEvidence]);
  if Length(AReport.MissingFields) > 0 then
    Result := Result + 'Missing fields: ' + JoinStrings(AReport.MissingFields) + LineEnding;
  for I := 0 to High(AReport.Entries) do
  begin
    E := AReport.Entries[I];
    Result := Result + LineEnding + Format(
      '[%d] %s | outcome=%s | origin=%s' + LineEnding +
      '    source=%s [%d..%d) @%dHz slot=%d ex=%d link=%d->%d(span=%d,sim=%d)' + LineEnding +
      '    audition: call=%.2f..%.2fs (atk=%d pitches=[%s]) | answer=%.2f..%.2fs (atk=%d pitches=[%s])' + LineEnding,
      [I, E.Occurrence.OccurrenceId, RelationshipOutcomeName(E.Outcome),
       RelationshipOriginName(E.SourceRef.Origin),
       E.SourceRef.SourceId, E.SourceRef.FirstFrame, E.SourceRef.EndFrame,
       E.SourceRef.SampleRate, E.SourceRef.MotifSlot, E.SourceRef.ExampleIndex,
       E.SourceRef.Link.First, E.SourceRef.Link.Second, E.SourceRef.Link.Span,
       E.SourceRef.Link.Similarity1000,
       E.CallAuditionStartSec, E.CallAuditionEndSec, E.CallPerformedAttacks, JoinInts(E.CallPerformedPitches),
       E.AnswerAuditionStartSec, E.AnswerAuditionEndSec, E.AnswerPerformedAttacks, JoinInts(E.AnswerPerformedPitches)]);
    if E.LinkChosen then
    begin
      if E.SecondTailPitchDelta > 0 then
        Result := Result + Format('    reply: linked=True tail_varied=%s kind=%s pitch_delta=+%d kit_vel_pct=%d' + LineEnding,
          [BoolToStr(E.SecondTailVaried, True), E.SecondTailKind, E.SecondTailPitchDelta, E.KitVelocityPct])
      else
        Result := Result + Format('    reply: linked=True tail_varied=%s kind=%s pitch_delta=%d kit_vel_pct=%d' + LineEnding,
          [BoolToStr(E.SecondTailVaried, True), E.SecondTailKind, E.SecondTailPitchDelta, E.KitVelocityPct]);
    end;
    if E.FirstExcludingPass <> '' then
      Result := Result + Format('    excluded_at=%s | still_legal_before=[%s] | earlier_decision=%s' + LineEnding,
        [E.FirstExcludingPass, JoinStrings(E.StillLegalBeforeExclusion), E.EarlierDecisionThatCouldChange]);
    if E.HasMixAudit then
      Result := Result + Format('    mix_audit: dry_answer=%.1f dB | mix_answer=%.1f dB | margin=%.1f dB' + LineEnding,
        [E.DryAnswerRmsDb, E.MixAnswerRmsDb, E.AnswerObscurationMarginDb]);
    for J := 0 to High(E.Snapshots) do
    begin
      S := E.Snapshots[J];
      Result := Result + Format('    pass[%s]: domain=[%s] chosen=%s excluded=%s',
        [S.PassName, JoinStrings(S.CandidateDomain), S.ChosenOption, BoolToStr(S.Excluded, True)]);
      if S.ExclusionReason <> '' then
        Result := Result + ' reason=' + S.ExclusionReason;
      if S.EarlierDecisionHint <> '' then
        Result := Result + ' hint=' + S.EarlierDecisionHint;
      Result := Result + LineEnding;
    end;
  end;
end;

end.
