(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.groove.trace;

{$mode delphi}
{$H+}

{ Phase C1 / Review 8 (R8-01): Read-only pure-Pascal groove event-provenance tracer.
  Traces Bass, Kick, Snare, and Hat across:
    1) Learned source DrumPatterns[] (with exact source frame coordinates)
    2) Graph 1 logical decision journal
    3) Graph 2 production plan vs recorded Bass <-> Kit pocket decisions
       (distinguishing Graph 2 proposal, pocket-bridge overrides, and evolution revisions)
    4) Performed decision journal

  Enforces strict 1-to-1 matching per performed attack across four ordered passes:
    Pass 1: Exact / in-step same-part matches take strict precedence across all steps.
    Pass 2: Unambiguous 1-to-1 same-part bar displacements; competing proximity stays
            explicitly uncertain (gedAmbiguous, performed_frame = -1).
    Pass 3: Kit piece substitution only from remaining unmatched performed hits of
            another kit piece (never borrowing a coincident hit that matched its own part).
    Pass 4: Remaining unmatched planned hits -> suppressed; remaining unmatched performed
            hits -> introduced; totals reconciled against both full journals.
  Strictly read-only; never modifies any job, style, or recording. }

interface

uses
  SysUtils, Classes, Math, fpjson,
  pythian.audio,
  pythian.chord,
  pythian.music.decisions,
  pythian.wfc.style.learner,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.style.json;

const
  GrooveTraceFormat = 'pythian.studio.groove.trace.v2';

type
  TGrooveEventDisposition = (
    gedRetained,
    gedDisplaced,
    gedSuppressed,
    gedSubstituted,
    gedIntroduced,
    gedAmbiguous
  );

  TGrooveFlatEvent = record
    PartIdx: Integer;
    Frame: Int64;
    Action: TChordAction;
    Matched: Boolean;
  end;
  TGrooveFlatEvents = array of TGrooveFlatEvent;

  TGrooveEventTrace = record
    BarIndex: Integer;
    StepInBar: Integer;
    PartIndex: Integer;      { 0=bass, 3=kick, 4=snare, 5=hat }
    PartName: String;
    PlannedAction: String;
    PerformedAction: String;
    PlannedFrame: Int64;     { -1 for introduced events with no planned attack }
    PerformedFrame: Int64;   { >=0 for retained/displaced/substituted/introduced; -1 for suppressed/ambiguous }
    OffsetMs: Double;
    PatternIndex: Integer;
    PatternVelocity: Integer; { -1 if unknown/unmapped }
    PatternKitUnknown: Boolean;
    PatternSourceSpan: String;
    Disposition: TGrooveEventDisposition;
    ResponsibleStage: String;
    Detail: String;
  end;
  TGrooveEventTraces = array of TGrooveEventTrace;

  TGrooveBarTrace = record
    BarIndex: Integer;
    StartFrame: Int64;
    EndFrame: Int64;
    Arc: String;
    Feel: String;
    DrumPhrase: String;
    SectionToken: String;
    DrumDensityPct: Integer;
    MeasuredKitOnly: Boolean;
    FinalGrooveIndex: Integer;
    Graph2ProposalIndex: Integer;
    PriorGrooveIndex: Integer;
    PocketBridgeOverrode: Boolean;
    EvolutionRevised: Boolean;
    PatternWeight: Double;
    PatternKitUnknown: Boolean;
    PatternIsFill: Boolean;
    PatternSourceSpan: String;
    PatternKickHits: Integer;
    PatternSnareHits: Integer;
    PatternHatHits: Integer;
    PatternBassAttacks: Integer;
    PlannedAttacks: array[0..5] of Integer;
    PerformedAttacks: array[0..5] of Integer;
    RetainedCount: array[0..5] of Integer;
    DisplacedCount: array[0..5] of Integer;
    SuppressedCount: array[0..5] of Integer;
    SubstitutedCount: array[0..5] of Integer;
    SubstitutedTargetCount: array[0..5] of Integer;
    IntroducedCount: array[0..5] of Integer;
    AmbiguousCount: array[0..5] of Integer;
    AmbiguousPerformedCount: array[0..5] of Integer;
  end;
  TGrooveBarTraces = array of TGrooveBarTrace;

  TGrooveStageCount = record
    PartName: String;
    Disposition: TGrooveEventDisposition;
    ResponsibleStage: String;
    Count: Integer;
  end;
  TGrooveStageCounts = array of TGrooveStageCount;

  TGrooveTraceReport = record
    JobId: String;
    SampleRate: Integer;
    TempoBpm: Double;
    BarCount: Integer;
    LearnedPatternCount: Integer;
    PatternSummaries: array of String;
    Bars: TGrooveBarTraces;
    Events: TGrooveEventTraces;
    StageSummary: TGrooveStageCounts;
    TotalPlanned: array[0..5] of Integer;
    TotalPerformed: array[0..5] of Integer;
    JournalPlannedTotal: array[0..5] of Integer;
    JournalPerformedTotal: array[0..5] of Integer;
    TotalRetained: array[0..5] of Integer;
    TotalDisplaced: array[0..5] of Integer;
    TotalSuppressed: array[0..5] of Integer;
    TotalSubstituted: array[0..5] of Integer;
    TotalSubstitutedTarget: array[0..5] of Integer;
    TotalIntroduced: array[0..5] of Integer;
    TotalAmbiguous: array[0..5] of Integer;
    TotalAmbiguousPerformed: array[0..5] of Integer;
    TotalsReconciled: Boolean;
    UniquePerformedDestinations: Boolean;
    PocketOverrideBars: Integer;
    EvolutionRevisedBars: Integer;
    KitUnknownBars: Integer;
    ZeroSnarePatternBars: Integer;
  end;

function GrooveDispositionName(const AD: TGrooveEventDisposition): String;
function TraceGrooveFromFlatEvents(const AJobId: String;
  const ASampleRate: Integer; const ATempoBpm: Double;
  const AKitEligStep: Integer; const ACorp: TLearnedProductionCorpus;
  const ABars: TGrooveBarTraces;
  const ACellStarts, ACellEnds: array of Int64; const ACellCount: Integer;
  const ALogAttacks, APerfAttacks: TGrooveFlatEvents): TGrooveTraceReport;
function TraceStudioJobGroove(const ACatalogRoot, AJobId: String): TGrooveTraceReport;
function EncodeGrooveTraceJSON(const ARep: TGrooveTraceReport): TJSONObject;
function FormatGrooveTraceText(const ARep: TGrooveTraceReport;
  const AVerboseEvents: Boolean = False): String;

implementation

const
  CTraceParts: array[0..3] of Integer = (0, 3, 4, 5);
  CPartNames: array[0..5] of String = ('bass', 'harmony', 'lead', 'kick', 'snare', 'hat');

type
  TCandidateEdge = record
    PlanIdx: Integer;
    PerfIdx: Integer;
    Dist: Int64;
  end;
  TCandidateEdges = array of TCandidateEdge;

function IsTracedPart(const AP: Integer): Boolean; inline;
begin
  Result := (AP = 0) or (AP = 3) or (AP = 4) or (AP = 5);
end;

function GrooveDispositionName(const AD: TGrooveEventDisposition): String;
begin
  case AD of
    gedRetained:    Result := 'retained';
    gedDisplaced:   Result := 'displaced';
    gedSuppressed:  Result := 'suppressed';
    gedSubstituted: Result := 'substituted';
    gedIntroduced:  Result := 'introduced';
    gedAmbiguous:   Result := 'ambiguous';
  else
    Result := 'unknown';
  end;
end;

procedure ReadJournalAttackCells(const ACatalogRoot: String; const ADecObj: TJSONObject;
  out ACellStarts, ACellEnds: array of Int64; const AMaxCells: Integer;
  out ACellCount: Integer; out AAttacks: TGrooveFlatEvents);
var
  LS: TFileStream;
  LR: TMusicDecisionReader;
  LCh: TMusicDecisionChunk;
  I, P, N: Integer;
  LF: Int64;
begin
  ACellCount := 0;
  AAttacks := nil;
  if ADecObj = nil then Exit;
  LS := OpenStudioDecisionJournal(ACatalogRoot, ADecObj, nil);
  try
    LR := TMusicDecisionReader.Create(LS);
    try
      while LR.TryNext(LCh) do
      begin
        LF := LCh.StartFrame;
        for I := 0 to High(LCh.Cells) do
        begin
          if ACellCount < AMaxCells then
          begin
            ACellStarts[ACellCount] := LF;
            ACellEnds[ACellCount] := LF + LCh.Cells[I].FrameCount;
          end;
          Inc(ACellCount);
          for P := 0 to Min(5, High(LCh.Cells[I].Parts)) do
            if LCh.Cells[I].Parts[P].Action = caAttack then
            begin
              N := Length(AAttacks);
              SetLength(AAttacks, N + 1);
              AAttacks[N].PartIdx := P;
              AAttacks[N].Frame := LF;
              AAttacks[N].Action := caAttack;
              AAttacks[N].Matched := False;
            end;
          LF := LF + LCh.Cells[I].FrameCount;
        end;
      end;
    finally
      LR.Free;
    end;
  finally
    LS.Free;
  end;
end;

function PatternSourceSpanText(const APat: TLearnedDrumPattern): String;
begin
  if (APat.Example.SourceId <> '') and (APat.Example.EndFrame > APat.Example.FirstFrame) then
    Result := Format('%s@%d:%d..%d',
      [Copy(APat.Example.SourceId, 1, 12), APat.Example.SampleRate,
       APat.Example.FirstFrame, APat.Example.EndFrame])
  else
    Result := '';
end;

function FormatStepVec(const ASteps: array of Byte): String;
var
  S: Integer;
begin
  Result := '';
  for S := 0 to High(ASteps) do
  begin
    if S > 0 then Result := Result + ',';
    Result := Result + IntToStr(ASteps[S]);
  end;
end;

procedure IncStageSummary(var ASum: TGrooveStageCounts;
  const APartName: String; const ADisp: TGrooveEventDisposition; const AStage: String);
var
  I, N: Integer;
begin
  for I := 0 to High(ASum) do
    if (ASum[I].PartName = APartName) and (ASum[I].Disposition = ADisp) and
       (ASum[I].ResponsibleStage = AStage) then
    begin
      Inc(ASum[I].Count);
      Exit;
    end;
  N := Length(ASum);
  SetLength(ASum, N + 1);
  ASum[N].PartName := APartName;
  ASum[N].Disposition := ADisp;
  ASum[N].ResponsibleStage := AStage;
  ASum[N].Count := 1;
end;

procedure SortEdgesByDist(var AEdges: TCandidateEdges);
var
  I, J: Integer;
  LTmp: TCandidateEdge;
begin
  for I := 1 to High(AEdges) do
  begin
    LTmp := AEdges[I];
    J := I - 1;
    while (J >= 0) and
          ((AEdges[J].Dist > LTmp.Dist) or
           ((AEdges[J].Dist = LTmp.Dist) and (AEdges[J].PlanIdx > LTmp.PlanIdx)) or
           ((AEdges[J].Dist = LTmp.Dist) and (AEdges[J].PlanIdx = LTmp.PlanIdx) and
            (AEdges[J].PerfIdx > LTmp.PerfIdx))) do
    begin
      AEdges[J + 1] := AEdges[J];
      Dec(J);
    end;
    AEdges[J + 1] := LTmp;
  end;
end;

procedure LocateFrameCell(const AFrame: Int64;
  const ACellStarts, ACellEnds: array of Int64; const ACellCount, ABarCount: Integer;
  const ABars: TGrooveBarTraces; out ABarIdx, AStepIdx: Integer);
var
  C, B: Integer;
begin
  ABarIdx := -1;
  AStepIdx := -1;
  for C := 0 to ACellCount - 1 do
    if (AFrame >= ACellStarts[C]) and (AFrame < ACellEnds[C]) then
    begin
      ABarIdx := C div 8;
      AStepIdx := C mod 8;
      if ABarIdx >= ABarCount then
        ABarIdx := ABarCount - 1;
      Exit;
    end;
  for B := 0 to ABarCount - 1 do
    if (ABars[B].EndFrame > ABars[B].StartFrame) and
       (AFrame >= ABars[B].StartFrame) and (AFrame < ABars[B].EndFrame) then
    begin
      ABarIdx := B;
      AStepIdx := Min(7, Max(0, Integer(((AFrame - ABars[B].StartFrame) * 8) div
        Max(Int64(1), ABars[B].EndFrame - ABars[B].StartFrame))));
      Exit;
    end;
  if (ABarCount > 0) and (AFrame >= ABars[ABarCount - 1].EndFrame) and (ABars[ABarCount - 1].EndFrame > 0) then
  begin
    ABarIdx := ABarCount - 1;
    AStepIdx := 7;
  end;
end;

function PatternVelForPartStep(const AHasPat: Boolean; const APat: TLearnedDrumPattern;
  const AP, AStep: Integer): Integer;
begin
  Result := -1;
  if (not AHasPat) or (AStep < 0) or (AStep > 7) then Exit;
  if AP = 0 then Result := APat.BassSteps[AStep]
  else if AP = 3 then Result := APat.Steps[0, AStep]
  else if AP = 4 then Result := APat.Steps[1, AStep]
  else if AP = 5 then Result := APat.Steps[2, AStep];
end;

function TraceGrooveFromFlatEvents(const AJobId: String;
  const ASampleRate: Integer; const ATempoBpm: Double;
  const AKitEligStep: Integer; const ACorp: TLearnedProductionCorpus;
  const ABars: TGrooveBarTraces;
  const ACellStarts, ACellEnds: array of Int64; const ACellCount: Integer;
  const ALogAttacks, APerfAttacks: TGrooveFlatEvents): TGrooveTraceReport;
var
  B, S, P, PI, I, J, K, EIdx, N, LGp, LPatVel, LSubPart: Integer;
  LBarStartF, LBarEndF, LStepTolF, LBarTolF, LDist, LCompDist: Int64;
  LPlanBar, LPlanStep, LPerfBar, LPerfStep: array of Integer;
  LPlanMatched, LPlanAmbig: array of Boolean;
  LPerfMatched, LPerfAmbig: array of Boolean;
  LPerfUseCount: array of Integer;
  LEdges: TCandidateEdges;
  LEv: TGrooveEventTrace;
  LP: TLearnedDrumPattern;
  LHasPat, LCompPlan, LCompPerf, LAllRec, LUniqueDest: Boolean;
  LStage, LDet, LCandFrames: String;
  LOtherPlanCount, LOtherPerfCount, LGlobalStep: Integer;

  procedure AddEvent(const ABar, AStep, APart: Integer;
    const APlanAct, APerfAct: String; const APlanF, APerfF: Int64;
    const ADisp: TGrooveEventDisposition; const AStage, ADet: String);
  var
    LGpLoc, LVelLoc, LIdx: Integer;
    LHasPatLoc: Boolean;
    LPLoc: TLearnedDrumPattern;
  begin
    LEv := Default(TGrooveEventTrace);
    LEv.BarIndex := ABar;
    LEv.StepInBar := AStep;
    LEv.PartIndex := APart;
    LEv.PartName := CPartNames[APart];
    LEv.PlannedAction := APlanAct;
    LEv.PerformedAction := APerfAct;
    LEv.PlannedFrame := APlanF;
    LEv.PerformedFrame := APerfF;
    if (APlanF >= 0) and (APerfF >= 0) and (Result.SampleRate > 0) then
      LEv.OffsetMs := 1000.0 * (APerfF - APlanF) / Result.SampleRate
    else
      LEv.OffsetMs := 0.0;
    LGpLoc := -1;
    if (ABar >= 0) and (ABar < Length(Result.Bars)) then
      LGpLoc := Result.Bars[ABar].FinalGrooveIndex;
    LHasPatLoc := (LGpLoc >= 0) and (LGpLoc < Length(ACorp.DrumPatterns));
    if LHasPatLoc then
    begin
      LPLoc := ACorp.DrumPatterns[LGpLoc];
      LVelLoc := PatternVelForPartStep(True, LPLoc, APart, AStep);
      LEv.PatternKitUnknown := LPLoc.KitUnknown;
      LEv.PatternSourceSpan := Result.Bars[ABar].PatternSourceSpan;
    end
    else
    begin
      LVelLoc := -1;
      LEv.PatternKitUnknown := False;
      LEv.PatternSourceSpan := '';
    end;
    LEv.PatternIndex := LGpLoc;
    LEv.PatternVelocity := LVelLoc;
    LEv.Disposition := ADisp;
    LEv.ResponsibleStage := AStage;
    LEv.Detail := ADet;

    LIdx := Length(Result.Events);
    SetLength(Result.Events, LIdx + 1);
    Result.Events[LIdx] := LEv;
    IncStageSummary(Result.StageSummary, LEv.PartName, ADisp, AStage);
  end;

  procedure SortEventsCanonically;
  var
    II, JJ: Integer;
    LT: TGrooveEventTrace;
    LF1, LF2: Int64;
  begin
    for II := 1 to High(Result.Events) do
    begin
      LT := Result.Events[II];
      LF2 := LT.PlannedFrame;
      if LF2 < 0 then LF2 := LT.PerformedFrame;
      JJ := II - 1;
      while JJ >= 0 do
      begin
        LF1 := Result.Events[JJ].PlannedFrame;
        if LF1 < 0 then LF1 := Result.Events[JJ].PerformedFrame;
        if (Result.Events[JJ].BarIndex > LT.BarIndex) or
           ((Result.Events[JJ].BarIndex = LT.BarIndex) and (LF1 > LF2)) or
           ((Result.Events[JJ].BarIndex = LT.BarIndex) and (LF1 = LF2) and
            (Result.Events[JJ].PartIndex > LT.PartIndex)) then
        begin
          Result.Events[JJ + 1] := Result.Events[JJ];
          Dec(JJ);
        end
        else
          Break;
      end;
      Result.Events[JJ + 1] := LT;
    end;
  end;

begin
  Result := Default(TGrooveTraceReport);
  Result.JobId := AJobId;
  Result.SampleRate := Max(8000, ASampleRate);
  Result.TempoBpm := Max(30.0, ATempoBpm);
  Result.BarCount := Length(ABars);
  Result.Bars := Copy(ABars);
  Result.LearnedPatternCount := Length(ACorp.DrumPatterns);

  SetLength(Result.PatternSummaries, Result.LearnedPatternCount);
  for I := 0 to Result.LearnedPatternCount - 1 do
  begin
    LP := ACorp.DrumPatterns[I];
    K := 0; N := 0; J := 0; LPatVel := 0;
    for S := 0 to 7 do
    begin
      if LP.Steps[0, S] > 0 then Inc(K);
      if LP.Steps[1, S] > 0 then Inc(N);
      if LP.Steps[2, S] > 0 then Inc(J);
      if (LP.BassSteps[S] >= 1) and (LP.BassSteps[S] <= 127) then Inc(LPatVel);
    end;
    Result.PatternSummaries[I] := Format(
      'gp%d: w=%.3f fill=%s kit_unk=%s K(%d)=[%s] S(%d)=[%s] H(%d)=[%s] B(%d)=[%s] src=%s',
      [I, LP.Weight, BoolToStr(LP.IsFill, True), BoolToStr(LP.KitUnknown, True),
       K, FormatStepVec(LP.Steps[0]),
       N, FormatStepVec(LP.Steps[1]),
       J, FormatStepVec(LP.Steps[2]),
       LPatVel, FormatStepVec(LP.BassSteps),
       PatternSourceSpanText(LP)]);
  end;

  for B := 0 to Result.BarCount - 1 do
  begin
    if Result.Bars[B].PocketBridgeOverrode then Inc(Result.PocketOverrideBars);
    if Result.Bars[B].EvolutionRevised then Inc(Result.EvolutionRevisedBars);
    if Result.Bars[B].PatternKitUnknown then Inc(Result.KitUnknownBars);
    if (Result.Bars[B].FinalGrooveIndex >= 0) and
       (not Result.Bars[B].PatternKitUnknown) and
       (Result.Bars[B].PatternSnareHits = 0) then
      Inc(Result.ZeroSnarePatternBars);
    for P := 0 to 5 do
    begin
      Result.Bars[B].PlannedAttacks[P] := 0;
      Result.Bars[B].PerformedAttacks[P] := 0;
      Result.Bars[B].RetainedCount[P] := 0;
      Result.Bars[B].DisplacedCount[P] := 0;
      Result.Bars[B].SuppressedCount[P] := 0;
      Result.Bars[B].SubstitutedCount[P] := 0;
      Result.Bars[B].SubstitutedTargetCount[P] := 0;
      Result.Bars[B].IntroducedCount[P] := 0;
      Result.Bars[B].AmbiguousCount[P] := 0;
      Result.Bars[B].AmbiguousPerformedCount[P] := 0;
    end;
  end;

  SetLength(LPlanBar, Length(ALogAttacks));
  SetLength(LPlanStep, Length(ALogAttacks));
  SetLength(LPlanMatched, Length(ALogAttacks));
  SetLength(LPlanAmbig, Length(ALogAttacks));
  for I := 0 to High(ALogAttacks) do
  begin
    LPlanMatched[I] := False;
    LPlanAmbig[I] := False;
    LocateFrameCell(ALogAttacks[I].Frame, ACellStarts, ACellEnds, ACellCount,
      Result.BarCount, Result.Bars, LPlanBar[I], LPlanStep[I]);
    if IsTracedPart(ALogAttacks[I].PartIdx) then
    begin
      Inc(Result.JournalPlannedTotal[ALogAttacks[I].PartIdx]);
      Inc(Result.TotalPlanned[ALogAttacks[I].PartIdx]);
      if (LPlanBar[I] >= 0) and (LPlanBar[I] < Result.BarCount) then
        Inc(Result.Bars[LPlanBar[I]].PlannedAttacks[ALogAttacks[I].PartIdx]);
    end;
  end;

  SetLength(LPerfBar, Length(APerfAttacks));
  SetLength(LPerfStep, Length(APerfAttacks));
  SetLength(LPerfMatched, Length(APerfAttacks));
  SetLength(LPerfAmbig, Length(APerfAttacks));
  SetLength(LPerfUseCount, Length(APerfAttacks));
  for J := 0 to High(APerfAttacks) do
  begin
    LPerfMatched[J] := False;
    LPerfAmbig[J] := False;
    LPerfUseCount[J] := 0;
    LocateFrameCell(APerfAttacks[J].Frame, ACellStarts, ACellEnds, ACellCount,
      Result.BarCount, Result.Bars, LPerfBar[J], LPerfStep[J]);
    if IsTracedPart(APerfAttacks[J].PartIdx) then
    begin
      Inc(Result.JournalPerformedTotal[APerfAttacks[J].PartIdx]);
      Inc(Result.TotalPerformed[APerfAttacks[J].PartIdx]);
      if (LPerfBar[J] >= 0) and (LPerfBar[J] < Result.BarCount) then
        Inc(Result.Bars[LPerfBar[J]].PerformedAttacks[APerfAttacks[J].PartIdx]);
    end;
  end;

  LStepTolF := Round(0.050 * Result.SampleRate);

  { =========================================================================
    PASS 1: Exact / in-step same-part matches take strict precedence globally
    across all bars, steps, and traced parts (<= LStepTolF = 50 ms).
    ========================================================================= }
  for PI := 0 to High(CTraceParts) do
  begin
    P := CTraceParts[PI];
    LEdges := nil;
    for I := 0 to High(ALogAttacks) do
    begin
      if ALogAttacks[I].PartIdx <> P then Continue;
      for J := 0 to High(APerfAttacks) do
      begin
        if APerfAttacks[J].PartIdx <> P then Continue;
        LDist := Abs(APerfAttacks[J].Frame - ALogAttacks[I].Frame);
        if LDist <= LStepTolF then
        begin
          N := Length(LEdges);
          SetLength(LEdges, N + 1);
          LEdges[N].PlanIdx := I;
          LEdges[N].PerfIdx := J;
          LEdges[N].Dist := LDist;
        end;
      end;
    end;
    SortEdgesByDist(LEdges);

    for EIdx := 0 to High(LEdges) do
    begin
      I := LEdges[EIdx].PlanIdx;
      J := LEdges[EIdx].PerfIdx;
      if LPlanMatched[I] or LPerfMatched[J] then Continue;
      { Do not break an exact-distance tie silently; leave exact ties for Pass 2 ambiguity }
      LCompPlan := False;
      LCompPerf := False;
      for K := EIdx + 1 to High(LEdges) do
      begin
        if LEdges[K].Dist > LEdges[EIdx].Dist then Break;
        if (LEdges[K].PerfIdx = J) and (not LPlanMatched[LEdges[K].PlanIdx]) then
          LCompPlan := True;
        if (LEdges[K].PlanIdx = I) and (not LPerfMatched[LEdges[K].PerfIdx]) then
          LCompPerf := True;
      end;
      if LCompPlan or LCompPerf then Continue;

      LPlanMatched[I] := True;
      LPerfMatched[J] := True;
      Inc(LPerfUseCount[J]);
      B := LPlanBar[I];
      S := LPlanStep[I];
      if (B >= 0) and (B < Result.BarCount) then
        Inc(Result.Bars[B].RetainedCount[P]);
      Inc(Result.TotalRetained[P]);
      AddEvent(B, S, P, 'attack', 'attack', ALogAttacks[I].Frame, APerfAttacks[J].Frame,
        gedRetained, 'retained_exact',
        Format('Planned and performed at bar %d step %d (delta=%.1f ms)',
          [B, S, 1000.0 * (APerfAttacks[J].Frame - ALogAttacks[I].Frame) / Result.SampleRate]));
    end;
  end;

  { =========================================================================
    PASS 2: Unambiguous 1-to-1 same-part displacements within the same bar,
    plus explicit uncertainty (gedAmbiguous) when competing planned or
    performed hits overlap within bar displacement tolerance.
    ========================================================================= }
  for B := 0 to Result.BarCount - 1 do
  begin
    LBarStartF := Result.Bars[B].StartFrame;
    LBarEndF := Result.Bars[B].EndFrame;
    LBarTolF := Max(LStepTolF * 2, (LBarEndF - LBarStartF) div 4);

    for PI := 0 to High(CTraceParts) do
    begin
      P := CTraceParts[PI];
      LEdges := nil;
      for I := 0 to High(ALogAttacks) do
      begin
        if (ALogAttacks[I].PartIdx <> P) or LPlanMatched[I] or LPlanAmbig[I] or (LPlanBar[I] <> B) then
          Continue;
        for J := 0 to High(APerfAttacks) do
        begin
          if (APerfAttacks[J].PartIdx <> P) or LPerfMatched[J] or LPerfAmbig[J] then
            Continue;
          if (LBarEndF > LBarStartF) and
             ((APerfAttacks[J].Frame < LBarStartF) or (APerfAttacks[J].Frame >= LBarEndF)) then
            Continue;
          LDist := Abs(APerfAttacks[J].Frame - ALogAttacks[I].Frame);
          if LDist <= LBarTolF then
          begin
            N := Length(LEdges);
            SetLength(LEdges, N + 1);
            LEdges[N].PlanIdx := I;
            LEdges[N].PerfIdx := J;
            LEdges[N].Dist := LDist;
          end;
        end;
      end;
      SortEdgesByDist(LEdges);

      for EIdx := 0 to High(LEdges) do
      begin
        I := LEdges[EIdx].PlanIdx;
        J := LEdges[EIdx].PerfIdx;
        LDist := LEdges[EIdx].Dist;
        if LPlanMatched[I] or LPlanAmbig[I] or LPerfMatched[J] or LPerfAmbig[J] then Continue;

        { Check competing unmatched planned hits targeting performed hit J }
        LOtherPlanCount := 0;
        LCompPlan := False;
        for K := 0 to High(LEdges) do
          if (K <> EIdx) and (LEdges[K].PerfIdx = J) and
             (not LPlanMatched[LEdges[K].PlanIdx]) and (not LPlanAmbig[LEdges[K].PlanIdx]) then
          begin
            LCompDist := LEdges[K].Dist;
            { Count how many unmatched performed candidates that competing planned hit has }
            LOtherPerfCount := 0;
            for N := 0 to High(LEdges) do
              if (LEdges[N].PlanIdx = LEdges[K].PlanIdx) and
                 (not LPerfMatched[LEdges[N].PerfIdx]) and (not LPerfAmbig[LEdges[N].PerfIdx]) then
                Inc(LOtherPerfCount);
            if (LOtherPerfCount <= 1) or
               (LCompDist <= Max(LDist * 2, LDist + LStepTolF * 2)) then
            begin
              LCompPlan := True;
              Inc(LOtherPlanCount);
            end;
          end;

        { Check competing unmatched performed hits reachable from planned hit I }
        LCompPerf := False;
        LCandFrames := IntToStr(APerfAttacks[J].Frame);
        for K := 0 to High(LEdges) do
          if (K <> EIdx) and (LEdges[K].PlanIdx = I) and
             (not LPerfMatched[LEdges[K].PerfIdx]) and (not LPerfAmbig[LEdges[K].PerfIdx]) then
          begin
            LCompDist := LEdges[K].Dist;
            if LCompDist <= Max(LDist * 2, LDist + LStepTolF * 2) then
            begin
              LCompPerf := True;
              LCandFrames := LCandFrames + ',' + IntToStr(APerfAttacks[LEdges[K].PerfIdx].Frame);
            end;
          end;

        if LCompPlan then
        begin
          { Mark all competing planned hits for performed hit J explicitly ambiguous }
          LPerfAmbig[J] := True;
          Inc(Result.Bars[B].AmbiguousPerformedCount[P]);
          Inc(Result.TotalAmbiguousPerformed[P]);
          for K := 0 to High(LEdges) do
            if (LEdges[K].PerfIdx = J) and
               (not LPlanMatched[LEdges[K].PlanIdx]) and (not LPlanAmbig[LEdges[K].PlanIdx]) then
            begin
              LPlanAmbig[LEdges[K].PlanIdx] := True;
              Inc(Result.Bars[B].AmbiguousCount[P]);
              Inc(Result.TotalAmbiguous[P]);
              AddEvent(B, LPlanStep[LEdges[K].PlanIdx], P, 'attack', 'ambiguous',
                ALogAttacks[LEdges[K].PlanIdx].Frame, -1, gedAmbiguous, 'ambiguous_proximity',
                Format('Competes with %d other planned %s hit(s) in bar %d for performed frame %d',
                  [LOtherPlanCount, CPartNames[P], B, APerfAttacks[J].Frame]));
            end;
          Continue;
        end;

        if LCompPerf then
        begin
          LPlanAmbig[I] := True;
          Inc(Result.Bars[B].AmbiguousCount[P]);
          Inc(Result.TotalAmbiguous[P]);
          for K := 0 to High(LEdges) do
            if (LEdges[K].PlanIdx = I) and
               (not LPerfMatched[LEdges[K].PerfIdx]) and (not LPerfAmbig[LEdges[K].PerfIdx]) and
               (LEdges[K].Dist <= Max(LDist * 2, LDist + LStepTolF * 2)) then
            begin
              LPerfAmbig[LEdges[K].PerfIdx] := True;
              Inc(Result.Bars[B].AmbiguousPerformedCount[P]);
              Inc(Result.TotalAmbiguousPerformed[P]);
            end;
          AddEvent(B, LPlanStep[I], P, 'attack', 'ambiguous',
            ALogAttacks[I].Frame, -1, gedAmbiguous, 'ambiguous_proximity',
            Format('Planned %s at frame %d has competing performed destinations [%s] in bar %d',
              [CPartNames[P], ALogAttacks[I].Frame, LCandFrames, B]));
          Continue;
        end;

        { Unambiguous 1-to-1 displacement: reserve destination and record both coordinates }
        LPlanMatched[I] := True;
        LPerfMatched[J] := True;
        Inc(LPerfUseCount[J]);
        Inc(Result.Bars[B].DisplacedCount[P]);
        Inc(Result.TotalDisplaced[P]);
        if Result.Bars[B].EvolutionRevised then
          LStage := 'evolution_revised_bar_displacement'
        else if Result.Bars[B].PocketBridgeOverrode then
          LStage := 'pocket_bridge_override_bar_displacement'
        else
          LStage := 'unexplained_displacement_in_decision_record';
        AddEvent(B, LPlanStep[I], P, 'attack', 'attack',
          ALogAttacks[I].Frame, APerfAttacks[J].Frame, gedDisplaced, LStage,
          Format('Planned bar %d step %d (frame %d) moved by %.1f ms to frame %d',
            [B, LPlanStep[I], ALogAttacks[I].Frame,
             1000.0 * (APerfAttacks[J].Frame - ALogAttacks[I].Frame) / Result.SampleRate,
             APerfAttacks[J].Frame]));
      end;
    end;
  end;

  { =========================================================================
    PASS 3: Kit piece substitution ONLY from remaining UNMATCHED performed
    hits of another kit piece (Q in [3,4,5], Q <> P) within LStepTolF.
    A coincident kit hit that already matched its own planned hit in Pass 1/2
    is strictly ineligible.
    ========================================================================= }
  LEdges := nil;
  for I := 0 to High(ALogAttacks) do
  begin
    P := ALogAttacks[I].PartIdx;
    if (not (P in [3, 4, 5])) or LPlanMatched[I] or LPlanAmbig[I] then Continue;
    for J := 0 to High(APerfAttacks) do
    begin
      if (not (APerfAttacks[J].PartIdx in [3, 4, 5])) or
         (APerfAttacks[J].PartIdx = P) or LPerfMatched[J] or LPerfAmbig[J] then
        Continue;
      LDist := Abs(APerfAttacks[J].Frame - ALogAttacks[I].Frame);
      if LDist <= LStepTolF then
      begin
        N := Length(LEdges);
        SetLength(LEdges, N + 1);
        LEdges[N].PlanIdx := I;
        LEdges[N].PerfIdx := J;
        LEdges[N].Dist := LDist;
      end;
    end;
  end;
  SortEdgesByDist(LEdges);

  for EIdx := 0 to High(LEdges) do
  begin
    I := LEdges[EIdx].PlanIdx;
    J := LEdges[EIdx].PerfIdx;
    if LPlanMatched[I] or LPlanAmbig[I] or LPerfMatched[J] or LPerfAmbig[J] then Continue;
    P := ALogAttacks[I].PartIdx;
    LSubPart := APerfAttacks[J].PartIdx;
    B := LPlanBar[I];
    S := LPlanStep[I];

    LPlanMatched[I] := True;
    LPerfMatched[J] := True;
    Inc(LPerfUseCount[J]);
    if (B >= 0) and (B < Result.BarCount) then
    begin
      Inc(Result.Bars[B].SubstitutedCount[P]);
      Inc(Result.Bars[B].SubstitutedTargetCount[LSubPart]);
    end;
    Inc(Result.TotalSubstituted[P]);
    Inc(Result.TotalSubstitutedTarget[LSubPart]);

    LGp := -1;
    if (B >= 0) and (B < Result.BarCount) then LGp := Result.Bars[B].FinalGrooveIndex;
    LHasPat := (LGp >= 0) and (LGp < Length(ACorp.DrumPatterns));
    if (P = 4) and LHasPat and (not ACorp.DrumPatterns[LGp].KitUnknown) and
       (B >= 0) and (B < Result.BarCount) and (Result.Bars[B].PatternSnareHits = 0) then
    begin
      if Result.Bars[B].PocketBridgeOverrode then
        LStage := 'pocket_bridge_override_zero_snare_pattern'
      else if Result.Bars[B].EvolutionRevised then
        LStage := 'evolution_zero_snare_pattern'
      else
        LStage := 'pattern_zero_snare_optional';
    end
    else
      LStage := 'unexplained_kit_substitution_in_decision_record';

    AddEvent(B, S, P, 'attack', 'attack:' + CPartNames[LSubPart],
      ALogAttacks[I].Frame, APerfAttacks[J].Frame, gedSubstituted, LStage,
      Format('Planned %s (frame %d) replaced at bar %d step %d by unmatched performed %s (frame %d, gp=%d)',
        [CPartNames[P], ALogAttacks[I].Frame, B, S, CPartNames[LSubPart], APerfAttacks[J].Frame, LGp]));
  end;

  { =========================================================================
    PASS 4: Remaining unmatched planned hits -> suppressed; remaining
    unmatched performed hits -> introduced. Causal stage reported ONLY when
    directly backed by the decision/production record.
    ========================================================================= }
  for I := 0 to High(ALogAttacks) do
  begin
    P := ALogAttacks[I].PartIdx;
    if (not IsTracedPart(P)) or LPlanMatched[I] or LPlanAmbig[I] then Continue;
    B := LPlanBar[I];
    S := LPlanStep[I];
    LGp := -1;
    if (B >= 0) and (B < Result.BarCount) then LGp := Result.Bars[B].FinalGrooveIndex;
    LHasPat := (LGp >= 0) and (LGp < Length(ACorp.DrumPatterns));
    if LHasPat then LP := ACorp.DrumPatterns[LGp] else LP := Default(TLearnedDrumPattern);
    LPatVel := PatternVelForPartStep(LHasPat, LP, P, S);
    if (B >= 0) and (S >= 0) then LGlobalStep := B * 8 + S else LGlobalStep := -1;

    if (P in [3, 4, 5]) and (LGlobalStep >= 0) and (LGlobalStep < AKitEligStep) then
      LStage := 'kit_rest_mask_opening'
    else if (P in [3, 4, 5]) and (B >= 0) and (B < Result.BarCount) and (Result.Bars[B].DrumDensityPct <= 0) then
      LStage := 'drum_density_zero'
    else if (P in [3, 4, 5]) and (B >= 0) and (B < Result.BarCount) and (Result.Bars[B].Arc = 'arc_drop') then
      LStage := 'drop_arc_suppression'
    else if (P in [3, 4, 5]) and (B >= 0) and (B < Result.BarCount) and (Result.Bars[B].Arc = 'arc_intro') then
      LStage := 'sparse_intro_suppression'
    else if (P = 4) and LHasPat and (not LP.KitUnknown) and (B >= 0) and (B < Result.BarCount) and
            (Result.Bars[B].PatternSnareHits = 0) then
    begin
      if Result.Bars[B].PocketBridgeOverrode then
        LStage := 'pocket_bridge_override_zero_snare_pattern'
      else if Result.Bars[B].EvolutionRevised then
        LStage := 'evolution_zero_snare_pattern'
      else
        LStage := 'pattern_zero_snare_optional';
    end
    else if (P = 4) and LHasPat and (not LP.KitUnknown) and (LPatVel = 0) then
      LStage := 'pattern_step_rest_snare'
    else if (P = 0) and LHasPat and (LPatVel = 0) then
      LStage := 'pattern_bass_rest_step'
    else if (P = 0) and LHasPat and (LPatVel >= 128) then
      LStage := 'pattern_bass_hold_step'
    else
      LStage := 'unexplained_suppression_in_decision_record';

    if (B >= 0) and (B < Result.BarCount) then
    begin
      Inc(Result.Bars[B].SuppressedCount[P]);
      LDet := Format('Planned %s suppressed at bar %d step %d (frame %d, gp=%d patVel=%d arc=%s dp=%s)',
        [CPartNames[P], B, S, ALogAttacks[I].Frame, LGp, LPatVel, Result.Bars[B].Arc, Result.Bars[B].DrumPhrase]);
    end
    else
      LDet := Format('Planned %s suppressed outside indexed bars (frame %d)',
        [CPartNames[P], ALogAttacks[I].Frame]);
    Inc(Result.TotalSuppressed[P]);
    AddEvent(B, S, P, 'attack', 'rest_or_hold', ALogAttacks[I].Frame, -1, gedSuppressed, LStage, LDet);
  end;

  for J := 0 to High(APerfAttacks) do
  begin
    P := APerfAttacks[J].PartIdx;
    if (not IsTracedPart(P)) or LPerfMatched[J] or LPerfAmbig[J] then Continue;
    B := LPerfBar[J];
    S := LPerfStep[J];
    LGp := -1;
    if (B >= 0) and (B < Result.BarCount) then LGp := Result.Bars[B].FinalGrooveIndex;
    LHasPat := (LGp >= 0) and (LGp < Length(ACorp.DrumPatterns));
    if LHasPat then LP := ACorp.DrumPatterns[LGp] else LP := Default(TLearnedDrumPattern);
    LPatVel := PatternVelForPartStep(LHasPat, LP, P, S);

    if (P = 0) and LHasPat and (LPatVel >= 1) and (LPatVel <= 127) then
    begin
      if (B >= 0) and (B < Result.BarCount) and Result.Bars[B].PocketBridgeOverrode then
        LStage := 'pocket_bridge_override_dense_bass_step'
      else if (B >= 0) and (B < Result.BarCount) and Result.Bars[B].EvolutionRevised then
        LStage := 'evolution_dense_bass_step'
      else
        LStage := 'pattern_bass_attack_step';
    end
    else if (P in [3, 4, 5]) and LHasPat and (not LP.KitUnknown) and (LPatVel > 0) then
      LStage := 'pattern_drum_template_step'
    else if (P in [3, 4, 5]) and LHasPat and LP.KitUnknown then
      LStage := 'kit_unknown_pooled_corpus_step'
    else
      LStage := 'unexplained_introduction_in_decision_record';

    if (B >= 0) and (B < Result.BarCount) then
    begin
      Inc(Result.Bars[B].IntroducedCount[P]);
      LDet := Format('Performed %s introduced at bar %d step %d (frame %d, gp=%d patVel=%d arc=%s)',
        [CPartNames[P], B, S, APerfAttacks[J].Frame, LGp, LPatVel, Result.Bars[B].Arc]);
    end
    else
      LDet := Format('Performed %s introduced outside indexed bars (frame %d)',
        [CPartNames[P], APerfAttacks[J].Frame]);
    Inc(Result.TotalIntroduced[P]);
    Inc(LPerfUseCount[J]);
    AddEvent(B, S, P, 'rest_or_hold', 'attack', -1, APerfAttacks[J].Frame, gedIntroduced, LStage, LDet);
  end;

  SortEventsCanonically;

  { Strict accounting & uniqueness verification against both full journals }
  LUniqueDest := True;
  for J := 0 to High(APerfAttacks) do
    if LPerfUseCount[J] > 1 then
      LUniqueDest := False;
  Result.UniquePerformedDestinations := LUniqueDest;

  LAllRec := LUniqueDest;
  for PI := 0 to High(CTraceParts) do
  begin
    P := CTraceParts[PI];
    if (Result.TotalRetained[P] + Result.TotalDisplaced[P] + Result.TotalSubstituted[P] +
        Result.TotalSuppressed[P] + Result.TotalAmbiguous[P]) <> Result.JournalPlannedTotal[P] then
      LAllRec := False;
    if (Result.TotalRetained[P] + Result.TotalDisplaced[P] + Result.TotalSubstitutedTarget[P] +
        Result.TotalIntroduced[P] + Result.TotalAmbiguousPerformed[P]) <> Result.JournalPerformedTotal[P] then
      LAllRec := False;
  end;
  Result.TotalsReconciled := LAllRec;
end;

function TraceStudioJobGroove(const ACatalogRoot, AJobId: String): TGrooveTraceReport;
var
  LJob, LRes, LProdObj, LBObj, LPktObj, LContObj, LOpenObj: TJSONObject;
  LBarsArr, LPocketsArr, LContribsArr: TJSONArray;
  LCorp: TLearnedProductionCorpus;
  LLogStarts, LLogEnds: array of Int64;
  LPerfStarts, LPerfEnds: array of Int64;
  LLogAttacks, LPerfAttacks: TGrooveFlatEvents;
  LLogCells, LPerfCells, B, S, I, J, LGp, LKitEligStep, LSampleRate: Integer;
  LTempoBpm: Double;
  LBars: TGrooveBarTraces;
  LP: TLearnedDrumPattern;
  LEvId: String;
  LHasPat: Boolean;
begin
  Result := Default(TGrooveTraceReport);
  Result.JobId := AJobId;
  LSampleRate := 48000;
  LTempoBpm := 100.0;

  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    if (LJob = nil) or (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
      raise EAudio.Create('Job "' + AJobId + '" has no completed results');
    LRes := LJob.Objects['results'];
    if (LRes.Find('output_resources') <> nil) and (LRes.Find('output_resources').JSONType = jtObject) then
      LSampleRate := Max(8000, LRes.Objects['output_resources'].Get('sample_rate', 48000));
    if (LRes.Find('settings') <> nil) and (LRes.Find('settings').JSONType = jtObject) then
      LTempoBpm := Max(30.0, LRes.Objects['settings'].Get('tempo_bpm', 100.0));

    LCorp := DefaultLearnedProductionCorpus;
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style').JSONType = jtObject) and
       (LRes.Objects['learned_style'].Find('production_corpus') <> nil) then
      LCorp := DecodeLearnedProductionCorpus(LRes.Objects['learned_style'].Find('production_corpus'));

    LKitEligStep := 0;
    if (LRes.Find('phrase_graph') <> nil) and (LRes.Find('phrase_graph').JSONType = jtObject) and
       (LRes.Objects['phrase_graph'].Find('opening') <> nil) and
       (LRes.Objects['phrase_graph'].Find('opening').JSONType = jtObject) then
    begin
      LOpenObj := LRes.Objects['phrase_graph'].Objects['opening'];
      LKitEligStep := Max(0, LOpenObj.Get('kit_eligible_step', 0));
    end;

    SetLength(LLogStarts, 65536);
    SetLength(LLogEnds, 65536);
    SetLength(LPerfStarts, 65536);
    SetLength(LPerfEnds, 65536);
    if (LRes.Find('decisions') <> nil) and (LRes.Find('decisions').JSONType = jtObject) then
      ReadJournalAttackCells(ACatalogRoot, LRes.Objects['decisions'],
        LLogStarts, LLogEnds, Length(LLogStarts), LLogCells, LLogAttacks)
    else
      LLogCells := 0;
    if (LRes.Find('performed_decisions') <> nil) and (LRes.Find('performed_decisions').JSONType = jtObject) then
      ReadJournalAttackCells(ACatalogRoot, LRes.Objects['performed_decisions'],
        LPerfStarts, LPerfEnds, Length(LPerfStarts), LPerfCells, LPerfAttacks)
    else
    begin
      LPerfCells := LLogCells;
      LPerfAttacks := Copy(LLogAttacks);
    end;

    LProdObj := nil;
    if (LRes.Find('production_graph') <> nil) and (LRes.Find('production_graph').JSONType = jtObject) then
      LProdObj := LRes.Objects['production_graph'];
    LBarsArr := nil;
    if (LProdObj <> nil) and (LProdObj.Find('bars') <> nil) and (LProdObj.Find('bars').JSONType = jtArray) then
      LBarsArr := LProdObj.Arrays['bars'];
    LPocketsArr := nil;
    if (LRes.Find('recorded_pockets') <> nil) and (LRes.Find('recorded_pockets').JSONType = jtArray) then
      LPocketsArr := LRes.Arrays['recorded_pockets'];

    if LBarsArr <> nil then
      SetLength(LBars, LBarsArr.Count)
    else
      SetLength(LBars, (LLogCells + 7) div 8);

    for B := 0 to High(LBars) do
    begin
      LBars[B] := Default(TGrooveBarTrace);
      LBars[B].BarIndex := B;
      LBars[B].FinalGrooveIndex := -1;
      LBars[B].Graph2ProposalIndex := -1;
      LBars[B].PriorGrooveIndex := -1;
      LBars[B].DrumDensityPct := 100;

      if (LBarsArr <> nil) and (B < LBarsArr.Count) and (LBarsArr[B].JSONType = jtObject) then
      begin
        LBObj := LBarsArr.Objects[B];
        LBars[B].Arc := LBObj.Get('arc', '');
        LBars[B].Feel := LBObj.Get('feel', '');
        LBars[B].DrumPhrase := LBObj.Get('drum_phrase', '');
        LBars[B].SectionToken := LBObj.Get('section', '');
        LBars[B].DrumDensityPct := LBObj.Get('drum_density_pct',
          LBObj.Get('drum_density', 100));
        LBars[B].MeasuredKitOnly := LBObj.Get('measured_kit_only', False);
        LBars[B].FinalGrooveIndex := LBObj.Get('groove_pattern_index', -1);
      end;

      LPktObj := nil;
      if LPocketsArr <> nil then
        for I := 0 to LPocketsArr.Count - 1 do
          if (LPocketsArr[I].JSONType = jtObject) and
             (LPocketsArr.Objects[I].Get('bar_index', -1) = B) then
          begin
            LPktObj := LPocketsArr.Objects[I];
            Break;
          end;
      if LPktObj <> nil then
      begin
        LBars[B].PriorGrooveIndex := LPktObj.Get('prior_groove_index', -1);
        LBars[B].EvolutionRevised := (LPktObj.Get('revised_by_pass', '') = 'evolution_post') and
          (LBars[B].PriorGrooveIndex >= 0) and
          (LBars[B].PriorGrooveIndex <> LBars[B].FinalGrooveIndex);
        if (LPktObj.Find('contributions') <> nil) and (LPktObj.Find('contributions').JSONType = jtArray) then
        begin
          LContribsArr := LPktObj.Arrays['contributions'];
          for I := 0 to LContribsArr.Count - 1 do
            if LContribsArr[I].JSONType = jtObject then
            begin
              LContObj := LContribsArr.Objects[I];
              if Pos('graph2_production_proposal', LContObj.Get('behavior_id', '')) = 1 then
              begin
                LEvId := LContObj.Get('evidence_id', '');
                J := LastDelimiter('_', LEvId);
                if J > 0 then
                  LBars[B].Graph2ProposalIndex := StrToIntDef(Copy(LEvId, J + 1, 8), -1);
              end;
            end;
        end;
        if (LBars[B].Graph2ProposalIndex < 0) and (LPktObj.Find('alternatives') <> nil) and
           (LPktObj.Find('alternatives').JSONType = jtArray) then
        begin
          if (not LBars[B].EvolutionRevised) and
             (not LPktObj.Get('was_pinned', False)) and
             (LPktObj.Arrays['alternatives'].Count > 1) then
            LBars[B].PocketBridgeOverrode := True;
        end;
        if (LBars[B].Graph2ProposalIndex >= 0) and
           (LBars[B].Graph2ProposalIndex <> LBars[B].FinalGrooveIndex) and
           (not LBars[B].EvolutionRevised) then
          LBars[B].PocketBridgeOverrode := True;
      end;

      LGp := LBars[B].FinalGrooveIndex;
      LHasPat := (LGp >= 0) and (LGp < Length(LCorp.DrumPatterns));
      if LHasPat then
      begin
        LP := LCorp.DrumPatterns[LGp];
        LBars[B].PatternWeight := LP.Weight;
        LBars[B].PatternKitUnknown := LP.KitUnknown;
        LBars[B].PatternIsFill := LP.IsFill;
        LBars[B].PatternSourceSpan := PatternSourceSpanText(LP);
        for S := 0 to 7 do
        begin
          if LP.Steps[0, S] > 0 then Inc(LBars[B].PatternKickHits);
          if LP.Steps[1, S] > 0 then Inc(LBars[B].PatternSnareHits);
          if LP.Steps[2, S] > 0 then Inc(LBars[B].PatternHatHits);
          if (LP.BassSteps[S] >= 1) and (LP.BassSteps[S] <= 127) then Inc(LBars[B].PatternBassAttacks);
        end;
      end;

      if B * 8 < LLogCells then
      begin
        LBars[B].StartFrame := LLogStarts[B * 8];
        LBars[B].EndFrame := LLogEnds[Min(LLogCells - 1, B * 8 + 7)];
      end
      else
      begin
        LBars[B].StartFrame := 0;
        LBars[B].EndFrame := 0;
      end;
    end;

    Result := TraceGrooveFromFlatEvents(AJobId, LSampleRate, LTempoBpm, LKitEligStep,
      LCorp, LBars, LLogStarts, LLogEnds, LLogCells, LLogAttacks, LPerfAttacks);
  finally
    LJob.Free;
  end;
end;

function EncodeGrooveTraceJSON(const ARep: TGrooveTraceReport): TJSONObject;
var
  LPats, LBars, LStages, LEvents: TJSONArray;
  LObj, LPartTotals: TJSONObject;
  I, PI, P: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', GrooveTraceFormat);
  Result.Add('job_id', ARep.JobId);
  Result.Add('sample_rate', ARep.SampleRate);
  Result.Add('tempo_bpm', ARep.TempoBpm);
  Result.Add('bar_count', ARep.BarCount);
  Result.Add('learned_pattern_count', ARep.LearnedPatternCount);
  Result.Add('totals_reconciled', ARep.TotalsReconciled);
  Result.Add('unique_performed_destinations', ARep.UniquePerformedDestinations);
  Result.Add('pocket_override_bars', ARep.PocketOverrideBars);
  Result.Add('evolution_revised_bars', ARep.EvolutionRevisedBars);
  Result.Add('kit_unknown_bars', ARep.KitUnknownBars);
  Result.Add('zero_snare_pattern_bars', ARep.ZeroSnarePatternBars);

  LPats := TJSONArray.Create;
  for I := 0 to High(ARep.PatternSummaries) do
    LPats.Add(ARep.PatternSummaries[I]);
  Result.Add('learned_patterns', LPats);

  LPartTotals := TJSONObject.Create;
  for PI := 0 to High(CTraceParts) do
  begin
    P := CTraceParts[PI];
    LPartTotals.Add(CPartNames[P], TJSONObject.Create([
      'planned', ARep.TotalPlanned[P],
      'performed', ARep.TotalPerformed[P],
      'journal_planned', ARep.JournalPlannedTotal[P],
      'journal_performed', ARep.JournalPerformedTotal[P],
      'retained', ARep.TotalRetained[P],
      'displaced', ARep.TotalDisplaced[P],
      'suppressed', ARep.TotalSuppressed[P],
      'substituted', ARep.TotalSubstituted[P],
      'substituted_target', ARep.TotalSubstitutedTarget[P],
      'introduced', ARep.TotalIntroduced[P],
      'ambiguous', ARep.TotalAmbiguous[P],
      'ambiguous_performed', ARep.TotalAmbiguousPerformed[P]]));
  end;
  Result.Add('part_totals', LPartTotals);

  LStages := TJSONArray.Create;
  for I := 0 to High(ARep.StageSummary) do
    LStages.Add(TJSONObject.Create([
      'part', ARep.StageSummary[I].PartName,
      'disposition', GrooveDispositionName(ARep.StageSummary[I].Disposition),
      'stage', ARep.StageSummary[I].ResponsibleStage,
      'count', ARep.StageSummary[I].Count]));
  Result.Add('stage_summary', LStages);

  LBars := TJSONArray.Create;
  for I := 0 to High(ARep.Bars) do
  begin
    LObj := TJSONObject.Create([
      'bar', ARep.Bars[I].BarIndex,
      'start_frame', ARep.Bars[I].StartFrame,
      'end_frame', ARep.Bars[I].EndFrame,
      'arc', ARep.Bars[I].Arc,
      'feel', ARep.Bars[I].Feel,
      'drum_phrase', ARep.Bars[I].DrumPhrase,
      'section', ARep.Bars[I].SectionToken,
      'drum_density_pct', ARep.Bars[I].DrumDensityPct,
      'measured_kit_only', ARep.Bars[I].MeasuredKitOnly,
      'final_groove_index', ARep.Bars[I].FinalGrooveIndex,
      'graph2_proposal_index', ARep.Bars[I].Graph2ProposalIndex,
      'prior_groove_index', ARep.Bars[I].PriorGrooveIndex,
      'pocket_bridge_overrode', ARep.Bars[I].PocketBridgeOverrode,
      'evolution_revised', ARep.Bars[I].EvolutionRevised,
      'pattern_kit_unknown', ARep.Bars[I].PatternKitUnknown,
      'pattern_is_fill', ARep.Bars[I].PatternIsFill,
      'pattern_source_span', ARep.Bars[I].PatternSourceSpan,
      'pattern_snare_hits', ARep.Bars[I].PatternSnareHits,
      'pattern_bass_attacks', ARep.Bars[I].PatternBassAttacks,
      'snare_planned', ARep.Bars[I].PlannedAttacks[4],
      'snare_performed', ARep.Bars[I].PerformedAttacks[4],
      'bass_planned', ARep.Bars[I].PlannedAttacks[0],
      'bass_performed', ARep.Bars[I].PerformedAttacks[0],
      'kick_planned', ARep.Bars[I].PlannedAttacks[3],
      'kick_performed', ARep.Bars[I].PerformedAttacks[3],
      'hat_planned', ARep.Bars[I].PlannedAttacks[5],
      'hat_performed', ARep.Bars[I].PerformedAttacks[5]]);
    LBars.Add(LObj);
  end;
  Result.Add('bars', LBars);

  LEvents := TJSONArray.Create;
  for I := 0 to High(ARep.Events) do
    LEvents.Add(TJSONObject.Create([
      'bar', ARep.Events[I].BarIndex,
      'step', ARep.Events[I].StepInBar,
      'part', ARep.Events[I].PartName,
      'planned_action', ARep.Events[I].PlannedAction,
      'performed_action', ARep.Events[I].PerformedAction,
      'planned_frame', ARep.Events[I].PlannedFrame,
      'performed_frame', ARep.Events[I].PerformedFrame,
      'offset_ms', ARep.Events[I].OffsetMs,
      'pattern_index', ARep.Events[I].PatternIndex,
      'pattern_vel', ARep.Events[I].PatternVelocity,
      'pattern_kit_unknown', ARep.Events[I].PatternKitUnknown,
      'pattern_source_span', ARep.Events[I].PatternSourceSpan,
      'disposition', GrooveDispositionName(ARep.Events[I].Disposition),
      'stage', ARep.Events[I].ResponsibleStage,
      'detail', ARep.Events[I].Detail]));
  Result.Add('events', LEvents);
end;

function FormatGrooveTraceText(const ARep: TGrooveTraceReport;
  const AVerboseEvents: Boolean): String;
var
  SL: TStringList;
  I, PI, P: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add(Format('Groove Event-Provenance Trace: %s (bars=%d, sr=%d, bpm=%.1f, reconciled=%s, unique_dest=%s)',
      [ARep.JobId, ARep.BarCount, ARep.SampleRate, ARep.TempoBpm,
       BoolToStr(ARep.TotalsReconciled, True), BoolToStr(ARep.UniquePerformedDestinations, True)]));
    SL.Add(Format('  Bars summary: pocket_overrides=%d, evo_revised=%d, kit_unknown=%d, zero_snare_patterns=%d',
      [ARep.PocketOverrideBars, ARep.EvolutionRevisedBars, ARep.KitUnknownBars, ARep.ZeroSnarePatternBars]));
    SL.Add('--- Learned DrumPatterns ---');
    for I := 0 to High(ARep.PatternSummaries) do
      SL.Add('  ' + ARep.PatternSummaries[I]);
    SL.Add('--- Part Dispositions (Planned -> Performed) ---');
    SL.Add('  Part   | Plan | Play | Ret | Disp | Supp | Sub | SubT | Intro | Amb | AmbP');
    for PI := 0 to High(CTraceParts) do
    begin
      P := CTraceParts[PI];
      SL.Add(Format('  %-6s | %4d | %4d | %3d | %4d | %4d | %3d | %4d | %5d | %3d | %4d',
        [CPartNames[P], ARep.TotalPlanned[P], ARep.TotalPerformed[P],
         ARep.TotalRetained[P], ARep.TotalDisplaced[P], ARep.TotalSuppressed[P],
         ARep.TotalSubstituted[P], ARep.TotalSubstitutedTarget[P],
         ARep.TotalIntroduced[P], ARep.TotalAmbiguous[P], ARep.TotalAmbiguousPerformed[P]]));
    end;
    SL.Add('--- Responsible Stages ---');
    for I := 0 to High(ARep.StageSummary) do
      if ARep.StageSummary[I].Disposition <> gedRetained then
        SL.Add(Format('  %-6s %-11s %-48s : %d',
          [ARep.StageSummary[I].PartName,
           GrooveDispositionName(ARep.StageSummary[I].Disposition),
           ARep.StageSummary[I].ResponsibleStage,
           ARep.StageSummary[I].Count]));
    SL.Add('--- Bar-by-Bar Groove & Snare/Bass Correspondence ---');
    SL.Add('  Bar | gp  | ovr | unk | patS | patB | S(pl->pf) | B(pl->pf) | K(pl->pf) | arc      | drum_phrase');
    for I := 0 to High(ARep.Bars) do
      SL.Add(Format('  %3d | %3d |  %s  |  %s  | %4d | %4d | %2d -> %2d  | %2d -> %2d  | %2d -> %2d  | %-8s | %s',
        [ARep.Bars[I].BarIndex, ARep.Bars[I].FinalGrooveIndex,
         BoolToStr(ARep.Bars[I].PocketBridgeOverrode, 'Y', '.'),
         BoolToStr(ARep.Bars[I].PatternKitUnknown, 'Y', '.'),
         ARep.Bars[I].PatternSnareHits, ARep.Bars[I].PatternBassAttacks,
         ARep.Bars[I].PlannedAttacks[4], ARep.Bars[I].PerformedAttacks[4],
         ARep.Bars[I].PlannedAttacks[0], ARep.Bars[I].PerformedAttacks[0],
         ARep.Bars[I].PlannedAttacks[3], ARep.Bars[I].PerformedAttacks[3],
         ARep.Bars[I].Arc, ARep.Bars[I].DrumPhrase]));
    if AVerboseEvents then
    begin
      SL.Add('--- Non-Retained Events ---');
      for I := 0 to High(ARep.Events) do
        if ARep.Events[I].Disposition <> gedRetained then
          SL.Add(Format('  b%02d.s%d %-5s %-11s pl=%7d pf=%7d %-44s | %s',
            [ARep.Events[I].BarIndex, ARep.Events[I].StepInBar,
             ARep.Events[I].PartName, GrooveDispositionName(ARep.Events[I].Disposition),
             ARep.Events[I].PlannedFrame, ARep.Events[I].PerformedFrame,
             ARep.Events[I].ResponsibleStage, ARep.Events[I].Detail]));
    end;
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

end.
