(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.hook;

{$mode delphi}
{$H+}

interface

uses wfc, pythian.music.directions, pythian.music.proposal, pythian.wfc.style.learner;

type
  { Two focused candidates survive the global ranking for this request.
    These are references to learned proposals, never a hard selection. }
  TPassageSelection = record
    Focus: TSourcePassage;
    Candidates: array[0..1] of TLearnedMotifItem;
    Rank: array[0..1] of Double;
  end;
  PPassageSelection = ^TPassageSelection;

  THookSteps = set of 0..15;

  TThemeAnswer = record
    Count, Root, JoinAt: Integer;
    Steps, Notes: array[0..23] of Byte;
    Slots, Examples, Offsets: array[0..21] of Byte;
    Choices: array[0..21] of Integer;
  end;

  TThemeTurns = record
    Steps, Options, Returns: THookSteps;
  end;

  TThemeLine = record
    Turns: TThemeTurns;
    Answer: TThemeAnswer;
    Example, Budget: Integer;
    SinglePassage: Boolean;
    Played, BackingAccents, BassAnchors: THookSteps;
    FittedShift: Integer;
  end;

  TMotifReply = record
    SourceIndex: Integer;
    LinkOffered, Linked: Boolean;
    KitChoice: Boolean;
    KitVelocityPercent: Integer;  { zero when no contrast choice was made }
    LeadRests: THookSteps;
    Link: TReplyLink;
    Offered, BreakSteps, PairEvidence, PairSteps: THookSteps;
    OctaveOptions, LowerOctaves: THookSteps;
    Contour: TLeadContour;
    SecondTailVaried: Boolean;
    SecondTailKind: String;       { '', 'interval', 'accent', 'length' }
    SecondTailPitchDelta: Integer;
    SecondTailAccentPercent: Integer;
    SecondTailGatePercent: Integer;
  end;

  THookAnswer = record
    Slot, Example, Start: Integer;
    FirstStep, FirstPitch, LowPitch, HighPitch: Integer;
    Choices, Weight: Integer;  { zero choices until selected for a variation }
    PriorWeight, Motion: Integer;  { backed choice prior and measured interval change }
    BackedReturn: Boolean;     { keeps the solved accompaniment under the answer }
  end;
  THookAnswers = array of THookAnswer;

  THookPlan = record
    Answers: THookAnswers;
    DevelopAnswer: Boolean;
    AutomaticFigure, AutomaticAnswers: Boolean;
    Enabled: Boolean;
    Status: TGraphNegotiationStatus;
    Detail: String;
    Head, Answer, Split, AnswerStart: Integer;
    PhraseEnd, KitEligible, CandidateCount, PairCount: Integer;
    FocusMatches, BassLinks, ClosestDifferences: Integer;
    ExchangeCandidates, ExchangeGroups, ExchangeWeight: Integer;
    ExchangeSelected: Boolean;
    ExchangeSteps: THookSteps;
    FigureCandidates: Integer;
    FigureWeight: Integer;
    FigureSelected: Boolean;
    RequireFigure: Boolean;
    FigureSteps: THookSteps;
    FigureAnchors: THookSteps;
    EndingCounts: array[0..16] of Integer;
    KeptCount: Integer;
    InheritedLock: Boolean;
    HeadExample, AnswerExample: TMotifExample;
    FollowContour, FollowBreaks, RequireBreaks, FollowPairs: Boolean;
    PairEvidence, PairSteps: THookSteps;
    BreakEvidence, BreakSteps: THookSteps;
    Contour: TLeadContour;
    FocusFactor, HarmonyVelocityPercent: Integer;
    ReturnBar: Integer;
    Motif: TLearnedMotifItem;
  end;

function SolveHookAnswer(const APlan: THookPlan; const ASeed: Cardinal): THookAnswer;
function HookAnswerShift(const A: THookAnswer; const AAnchor, ALow, AHigh: Integer): Integer;

type
  TMotifReplyExampleEligibility = record
    HasRawLink: Boolean;
    Runs: THookSteps;
    RunCount: Integer;
    RunGroups: Integer;
    CanLink: Boolean;
    CanLinkUnconstrained: Boolean;
    BlockedByAllowed: Boolean;
    BlockedByBudget: Boolean;
    LeadRests: THookSteps;
  end;

  TMotifReplyEligibility = record
    ExampleCount: Integer;
    Offered: THookSteps;
    AnyCanLink: Boolean;
    AnyCanLinkUnconstrained: Boolean;
    Examples: array[0..MaximumMotifExamples - 1] of TMotifReplyExampleEligibility;
  end;

  TMotifReplyIntent = (
    mriAuto,
    mriPreferLinked,
    mriRequireLinked,
    mriForbidLinked,
    mriMuteBridge
  );
  TDonorPreferenceWeights = array of Integer;

{ Pure read-only query exposing per-example motif reply eligibility under
  AAllowed/ALate/AMaxActive alongside unconstrained source eligibility so
  tracers and negotiation bridges share the exact predicate used by
  SolveMotifReply without drawing RNG or mutating state. }
function QueryMotifReplyEligibility(const AMotif: TLearnedMotifItem;
  const AAllowed: THookSteps; const ALate: THookSteps = [];
  const AMaxActive: Integer = 16): TMotifReplyEligibility;

function SolveMotifReply(const AMotif: TLearnedMotifItem;
  const AAllowed: THookSteps; const AMode: TReplyMode; const ASeed: Cardinal;
  const ALate: THookSteps = []; const AMaxActive: Integer = 16;
  const AAllowKitContrast: Boolean = True;
  const AReplyIntent: TMotifReplyIntent = mriAuto;
  const ARequiredExampleIndex: Integer = -1;
  const APreferredExampleIndex: Integer = -1;
  const AForbiddenExamplesMask: Cardinal = 0;
  const ADonorPreferenceWeights: TDonorPreferenceWeights = nil): TMotifReply;
{ Universal WFC second-reply tail variation: when a linked reply repeats a
  figure, allow the second reply's final step to choose a varied landing
  (interval, accent, or length) strictly from measured learned alternatives,
  keeping Reply #1 and Reply #2's head intact. Leaves SecondTailVaried=False
  when no learned alternative exists. }
procedure SolveLinkedReplySecondTail(const AMotif: TLearnedMotifItem;
  const ABank: TLearnedMotifBank; var AReply: TMotifReply; const ASeed: Cardinal);
procedure ApplyMotifReply(const AMotif: TLearnedMotifItem; const AReply: TMotifReply;
  out APlan: THookPlan);

function SolveThemeLine(const AMotif: TLearnedMotifItem; const AExample,
  ABudget: Integer; const ASeed: Cardinal): TThemeLine;

function SolvePassageLine(const AMotif: TLearnedMotifItem; const ABudget: Integer;
  const ASeed: Cardinal): TThemeLine;
function SolveReplyLine(const AMotif: TLearnedMotifItem; var AReply: TMotifReply;
  const ABudget: Integer; const ASeed: Cardinal; const ALate: THookSteps = [];
  const AMode: TReplyMode = rmExplore): TThemeLine;

procedure FitThemeRegister(const AMotif: TLearnedMotifItem; const AAllowed: THookSteps;
  const ARegister: Integer; var ALine: TThemeLine);
function SolveThemeTurns(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AAllowed: THookSteps; const ARegister: Integer; const ASeed: Cardinal): TThemeTurns;

procedure SolveThemeAnswer(const ABank: TLearnedMotifBank; const ASlot: Integer;
  const ASeed: Cardinal; var ALine: TThemeLine);
function ApplyThemeAnswer(const AAnswer: TThemeAnswer; const AStep, ABase: Integer;
  var AMotif: TLearnedMotifItem; out APitch: Integer): Boolean;

{ A moving pickup and the following shared riff can use a common octave. }
function TrySharedLeadPitch(const AMotif: TLearnedMotifItem; const AStep,
  ABase, ARegister: Integer; out APitch: Integer): Boolean;

{ Return the transposed primary pitch, preserving a moving run when it fits. }
function FitMovingContour(const APlan: THookPlan; const AStep, AShift: Integer): Integer;
function CanCarryReplyShift(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AReply: TMotifReply; const AStep: Integer): Boolean;
function ThemeBaseAfterReply(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AReply: TMotifReply; const AStep, AShift, ABase: Integer): Integer;
function TryFitThemePitch(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AStep, ABase: Integer; out APitch: Integer): Boolean;
procedure ConsiderPassage(var ASelection: TPassageSelection; const ABank: TLearnedMotifBank);
{ Apply only to a detached generation bank. Preserve the source share. }
procedure ReservePassage(const ASelection: TPassageSelection; var ABank: TLearnedMotifBank);

function SolveHook(const ABank: TLearnedMotifBank;
  const AGuide: TCompositionDirections; const ASeed: Cardinal;
  const AMatchPhraseBacking: Boolean = False): THookPlan;

{ Deterministic, contour-preserving variation recipe for automatic returning
  hooks (phr_learned_var) derived strictly from the motif's measured active
  steps and interval span. Zero hardcoded genre riffs. }
function TryBuildMotifVariationStep(const AMotif: TLearnedMotifItem;
  const ASeed: Cardinal; const AReturnIndex: Integer;
  out AContourShift: Integer; out AEndingDelta: Integer;
  out AVarStep: Integer): Boolean;

{ Compose an original take-level primary hook variation from a learned style
  motif and check it via CompareHookPhrases against the source motif so the
  new song develops its own recognizable hook (hckSharedMotion, not exact or
  transposed copy) whenever legal alternatives exist, or honestly reports
  'limited_vocabulary' when the motif has insufficient active attacks. }
function TryComposeOriginalHookVariation(const AMotif: TLearnedMotifItem;
  const ASeed: Cardinal; out AContourShift: Integer;
  out AEndingDelta: Integer; out AVarStep: Integer;
  out AOrigin: String): Boolean;

implementation

uses SysUtils, Math, wfc_lattice, pythian.audio, pythian.music.hook.compare;

type
  TCandidate = record
    Head, Answer, Split, Start, Stop, Weight, Links, Differences: Integer;
    Breaks: THookSteps;
    BreakCount: Integer;
    KeepsExchange: Boolean;
    KeepsFigure: Boolean;
  end;

function SolveLeadRhythm(const AMotif: TLearnedMotifItem; const AExample,
  ABudget: Integer; const ASeed: Cardinal; const ARequired: THookSteps): TThemeLine;
type
  TLengths = array[0..15] of Cardinal;  { bit N means N active steps fit }
var
  LGraph: TGraph;
  LReport: TGraphSolveReport;
  LLengths, LNext: TLengths;
  I, J, LEnd, LPart, LMask, LCount, LWeight: Integer;
  LRequired, LAccents, LRuns: THookSteps;
  LRunBars: Integer;
  LPossible: Cardinal;
  LToken: String;
  LWeights: TGraphValueWeights;
begin
  Result := Default(TThemeLine);
  if (AExample < 0) or (AExample >= AMotif.ExampleCount) or
     (ABudget < 2) or (ABudget > 16) then Exit;
  { Find a feasible length before collapsing. A whole attack and all
    of its holds cost their actual span, even across the bar line.
    The low two mask bits track which bars contain an attack. The
    next two indicate which bars retain a measured subdivision. }
  LRequired := ARequired;
  LAccents := [];
  LRuns := [];
  LRunBars := 0;
  LLengths := Default(TLengths);
  LLengths[0] := 1;
  I := 0;
  while I < 16 do
  begin
    if AMotif.Action[I] = lmsRest then
    begin
      Inc(I);
      Continue;
    end;
    if AMotif.Action[I] <> lmsAttack then Exit;
    LEnd := I + 1;
    while (LEnd < 16) and (AMotif.Action[LEnd] = lmsHold) do Inc(LEnd);
    for J := I to LEnd - 1 do
      if (AMotif.SharedRiff[J].Partners and RiffLead) <> 0 then Include(LRequired, I);
    if AMotif.SubOffsetQ[I] <> 0 then Include(LRequired, I);
    if I in AMotif.Examples[AExample].Lead.Known then
      with AMotif.SharedRiff[I] do
        if (Partners <> 0) and ((Attacks <> 0) or (I = 0) or
           (AMotif.SharedRiff[I - 1].Partners = 0) or
           (AMotif.SharedRiff[I - 1].Semitones <> Semitones)) then Include(LAccents, I);
    LPart := 1 shl (I div 8);
    if (I in AMotif.Examples[AExample].Lead.Known) and (AMotif.SubCount[I] > 1) then
    begin
      Include(LRuns, I);
      LRunBars := LRunBars or LPart;
      LPart := LPart or (LPart shl 2);
    end;
    if I in LRequired then LNext := Default(TLengths) else LNext := LLengths;
    for LMask := 0 to High(LLengths) do
      LNext[LMask or LPart] := LNext[LMask or LPart] or (LLengths[LMask] shl (LEnd - I));
    LLengths := LNext;
    I := LEnd;
  end;
  LPossible := LLengths[3] or LLengths[7] or LLengths[11] or LLengths[15];
  LCount := ABudget;
  while (LCount > 0) and ((LPossible and (1 shl LCount)) = 0) do Dec(LCount);
  if LCount = 0 then Exit;
  { Keep the subdivision in each bar that had it when the same budget
    fits. Never displace a protected pickup or a shared note to do so. }
  if (LLengths[3 or (LRunBars shl 2)] and (1 shl LCount)) = 0 then LRunBars := 0;

  LGraph := TGraph.Create;
  try
    LGraph.Seed := Max(1, Integer(ASeed and $7fffffff));
    LGraph.Reshape(16, 1, 1);
    LGraph.SetWrapAxes(False, False, False);
    LGraph.SetAxisNames('step', 'y', 'z');
    { The WFC direction names the assigned neighbour. A west neighbour
      controls what may follow it, an east neighbour what precedes it. }
    LGraph.AddValue('head', 1).NewRule([gdWest], ['head', 'answer', 'attack', 'rest', 'hold']);
    LGraph.AddValue('answer', 1).NewRule([gdWest], ['answer', 'attack', 'rest', 'hold']);
    LGraph.AddValue('attack', 1).NewRule([gdWest], ['head', 'answer', 'attack', 'rest', 'hold']);
    LGraph.AddValue('hold', 1).NewRule([gdWest], ['head', 'answer', 'attack', 'rest', 'hold'])
      .NewRule([gdEast], ['head', 'answer', 'attack', 'hold']);
    LGraph.AddValue('rest', 1).NewRule([gdWest], ['head', 'answer', 'attack', 'rest', 'release']);
    LGraph.AddValue('release', 1).NewRule([gdWest], ['head', 'answer', 'attack', 'rest', 'release'])
      .NewRule([gdEast], ['rest', 'release']);
    SetLength(LWeights, 2);
    for I := 0 to 15 do
      case AMotif.Action[I] of
        lmsRest: LGraph.SetAllowedValues(I, 0, 0, ['rest']);
        lmsHold: LGraph.SetAllowedValues(I, 0, 0, ['hold', 'release']);
        lmsAttack:
          begin
            if ((LRunBars and (1 shl (I div 8))) <> 0) and not (I in LRuns) then LToken := 'attack'
            else if I < 8 then LToken := 'head' else LToken := 'answer';
            if I in LRequired then
              LGraph.SetAllowedValues(I, 0, 0, [LToken])
            else
            begin
              LGraph.SetAllowedValues(I, 0, 0, [LToken, 'rest']);
              { Backing changes and measured runs each add one vote.
                The chosen example never supplies new notes. }
              LWeight := Max(1, AMotif.Accent[I]);
              if I in AMotif.Examples[AExample].Lead.Known then
                LWeight := LWeight * (1 + Ord(I in LAccents) + Ord(AMotif.SubCount[I] > 1));
              LWeights[0] := MakeGraphValueWeight(LToken, LWeight);
              LWeights[1] := MakeGraphValueWeight('rest', 128);
              LGraph.SetCellValueWeights(I, 0, 0, LWeights);
            end;
          end;
      end;
    LGraph.RequireValueQuota(MakeGraphValueQuotaConstraint('first_bar', ['head'], 1, 8));
    LGraph.RequireValueQuota(MakeGraphValueQuotaConstraint('second_bar', ['answer'], 1, 8));
    LGraph.RequireValueQuota(MakeGraphValueQuotaConstraint('active_steps',
      ['head', 'answer', 'attack', 'hold'], LCount, LCount));
    if not LGraph.TrySolve(DefaultGraphSolveOptions, LReport) then
      raise EAudio.Create('Theme lead cannot fit the two-bar attack and hold constraints');
    Result.Example := AExample;
    Result.Budget := ABudget;
    Result.BackingAccents := LAccents;
    for I := 0 to 15 do
    begin
      LToken := LGraph.Entry[I, 0, 0].Value;
      if (LToken <> 'rest') and (LToken <> 'release') then Include(Result.Played, I);
    end;
  finally
    LGraph.Free;
  end;
end;

function SolveThemeLine(const AMotif: TLearnedMotifItem; const AExample,
  ABudget: Integer; const ASeed: Cardinal): TThemeLine;
begin
  Result := SolveLeadRhythm(AMotif, AExample, ABudget, ASeed, []);
end;

function ThemeRoot(const AMotif: TLearnedMotifItem; const ALead: TLeadContour): Integer;
var
  I: Integer;
begin
  for I in ALead.Known do
    if (AMotif.ExprFlags[I] and CLgfMoving) <> 0 then
      Exit(ALead.Pitch[I] - AMotif.RelSemitone[I]);
  Result := -1;
end;

function SolveThemeTurns(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AAllowed: THookSteps; const ARegister: Integer; const ASeed: Cardinal): TThemeTurns;
var
  LLead: TLeadContour;
  LRoot, I, LDelta, LLast: Integer;
  LEligible: THookSteps;
  LGraph: TGraph;
  LReport: TGraphSolveReport;
  LWeights: TGraphValueWeights;
begin
  Result := Default(TThemeTurns);
  if (ALine.BassAnchors = []) or (ALine.Example < 0) or
     (ALine.Example >= AMotif.ExampleCount) then Exit;
  LLead := AMotif.Examples[ALine.Example].Lead;
  LRoot := ThemeRoot(AMotif, LLead);
  if LRoot < 0 then Exit;
  { A stationary part of the same line uses chord-relative intervals.
    Translate both reference frames into the bass key before comparing.
    Never carry evidence across a rest, drop or replacement answer. }
  LEligible := [];
  for I in AAllowed * ALine.Played * LLead.Known do
    if (AMotif.Action[I] = lmsAttack) and ((AMotif.ExprFlags[I] and CLgfMoving) = 0) and
       (AMotif.SharedRiff[I].Partners = RiffHarmony) and ((I < 8) or (ALine.Answer.Count = 0)) and
       ((LLead.Pitch[I] - LRoot + ALine.FittedShift - AMotif.SharedRiff[I].Semitones -
         AMotif.RelSemitone[I]) mod 12 = 0) then Include(LEligible, I);
  for I := 1 to 15 do
    if (I in LEligible) and (I - 1 in LEligible) and (AMotif.SubCount[I - 1] >= 2) and
       (AMotif.SharedRiff[I].Semitones = AMotif.SharedRiff[I - 1].Semitones) then
    begin
      Include(Result.Steps, I - 1);
      Include(Result.Steps, I);
      LDelta := Integer(LLead.Pitch[I]) - LLead.Pitch[I - 1];
      if Abs(LDelta) <> 12 then Continue;
      LLast := AMotif.SubDelta1[I - 1];
      if AMotif.SubCount[I - 1] = 3 then LLast := AMotif.SubDelta2[I - 1];
      if Abs(LLast) < Abs(LDelta - LLast) then Include(Result.Options, I);
    end;
  if Result.Options = [] then Exit;

  { The same pitch class an octave away can also be a return after
    the subdivision. A return requires the original preceding attack.
    The register direction contributes one vote to the nearer reading. }
  LGraph := TGraph.Create;
  try
    LGraph.Seed := Max(1, Integer(ASeed and $7fffffff));
    LGraph.Reshape(16, 1, 1);
    LGraph.SetWrapAxes(False, False, False);
    LGraph.SetAxisNames('step', 'y', 'z');
    LGraph.AddValue('observed', 1).NewRule([gdWest, gdEast], ['observed', 'return']);
    LGraph.AddValue('return', 1).NewRule([gdWest, gdEast], ['observed']);
    SetLength(LWeights, 2);
    for I := 0 to 15 do
      if I in Result.Options then
      begin
        LDelta := Integer(LLead.Pitch[I]) - LLead.Pitch[I - 1];
        LWeights[0] := MakeGraphValueWeight('observed', 1 + Ord(ARegister * LDelta > 0));
        LWeights[1] := MakeGraphValueWeight('return', 1 + Ord(ARegister * LDelta < 0));
        LGraph.SetCellValueWeights(I, 0, 0, LWeights);
      end
      else LGraph.SetAllowedValues(I, 0, 0, ['observed']);
    if not LGraph.TrySolve(DefaultGraphSolveOptions, LReport) then
      raise EAudio.Create('Theme octave choices conflict with their preceding attacks');
    for I in Result.Options do
      if LGraph.Entry[I, 0, 0].Value = 'return' then Include(Result.Returns, I);
  finally
    LGraph.Free;
  end;
end;

procedure FitThemeRegister(const AMotif: TLearnedMotifItem; const AAllowed: THookSteps;
  const ARegister: Integer; var ALine: TThemeLine);
var
  LSteps: THookSteps;
  LRoot, LFirst, LShift, LDelta, I: Integer;
  LMoving: Boolean;
begin
  ALine.Turns := Default(TThemeTurns);
  ALine.BassAnchors := [];
  ALine.FittedShift := ARegister;
  if (ALine.Example < 0) or (ALine.Example >= AMotif.ExampleCount) or
     (ALine.Played = []) then Exit;
  LSteps := [];
  LRoot := ThemeRoot(AMotif, AMotif.Examples[ALine.Example].Lead);
  LFirst := -1;
  LShift := 0;
  LMoving := False;
  { A register arc is a height preference. When the same example
    carries a moving bass and guitar together, choose the closest
    octave that preserves their relationship. A coincidence on a
    single stationary pitch cannot establish this link. }
  with AMotif.Examples[ALine.Example].Lead do
    for I := 0 to 15 do
    begin
      if not (I in Known) or ((AMotif.ExprFlags[I] and CLgfMoving) = 0) then Continue;
      if not ((I in BassMatches) and (I in ALine.Played) and (I in AAllowed) and
         (I in ALine.BackingAccents)) or (AMotif.Action[I] <> lmsAttack) or
         (AMotif.SharedRiff[I].Partners <> RiffHarmony) or
         ((Pitch[I] - LRoot - AMotif.RelSemitone[I]) mod 12 <> 0) or
         ((I >= 8) and (ALine.Answer.Count > 0)) then Continue;
      LDelta := AMotif.SharedRiff[I].Semitones - AMotif.RelSemitone[I];
      if LFirst < 0 then
      begin
        LFirst := Pitch[I] mod 12;
        LShift := LDelta;
      end
      else if (LDelta - LShift) mod 12 <> 0 then Exit
      else if (Pitch[I] mod 12) <> LFirst then LMoving := True;
      Include(LSteps, I);
    end;
  if not LMoving then Exit;
  while LShift < ARegister - 6 do Inc(LShift, 12);
  while LShift > ARegister + 6 do Dec(LShift, 12);
  ALine.BassAnchors := LSteps;
  ALine.FittedShift := LShift;
end;

function SolveObservedLine(const AMotif: TLearnedMotifItem; const ABudget: Integer;
  const ASeed: Cardinal; const AExample: Integer; const ARequired: THookSteps): TThemeLine;
var
  Attacks: THookSteps;
  I, E: Integer;
begin
  Result := Default(TThemeLine);
  { A full two-bar statement is evidence for its own shape, even if
    nothing like it recurred. Do not stitch partial donors together. }
  Attacks := [];
  for I := 0 to 15 do
    if AMotif.Action[I] = lmsAttack then Include(Attacks, I);
  if (Attacks * [0..7] = []) or (Attacks * [8..15] = []) or
     not (ARequired <= Attacks) then Exit;
  for E := 0 to AMotif.ExampleCount - 1 do
    if ((AExample = -1) or (AExample = E)) and
       (Attacks <= AMotif.Examples[E].Lead.Known) then
    begin
      Result := SolveLeadRhythm(AMotif, E, ABudget, ASeed, ARequired);
      Result.SinglePassage := Result.Played <> [];
      Exit;
    end;
end;

function SolvePassageLine(const AMotif: TLearnedMotifItem; const ABudget: Integer;
  const ASeed: Cardinal): TThemeLine;
begin
  Result := SolveObservedLine(AMotif, ABudget, ASeed, -1, []);
end;

procedure PlanLateReply(const AMotif: TLearnedMotifItem; const ALate: THookSteps;
  const AMode: TReplyMode; const ABudget: Integer; const ASeed: Cardinal;
  var AReply: TMotifReply; var ALine: TThemeLine);
var
  LSource: Integer;
  I: Integer;
  LLate: TMotifReply;
  LBound: TLearnedMotifItem;
  LLine: TThemeLine;
begin
  { A sparse cutoff excludes late answers until the complete lead
    rhythm is known. Only reopen it for the chosen example and
    backing break. Never replace a link, a trade or a through choice. }
  if (ALate = []) or (AMode = rmThrough) or (AReply.BreakSteps = []) or
     (ALine.Played = []) or not (ALate <= [8..15]) then Exit;
  LSource := ALine.Example;
  if (AMotif.Examples[LSource].Lead.BackingBreaks * ALate = []) or
     (AMotif.Examples[LSource].ReplyLink.Span <> 0) then Exit;
  LBound := AMotif;
  LBound.Examples[0] := AMotif.Examples[LSource];
  LBound.ExampleCount := 1;
  LLate := SolveMotifReply(LBound, ALate, AMode, ASeed);
  if LLate.Offered = [] then Exit;
  { Require both complete groups and their ties inside the same
    budget before exposing the alternative. }
  LLine := SolveObservedLine(AMotif, ABudget, ASeed, LSource,
    AReply.BreakSteps + LLate.Offered);
  if LLine.Played = [] then Exit;
  AReply.Offered := AReply.Offered + LLate.Offered;
  if LLate.BreakSteps = [] then Exit;
  ALine := LLine;
  AReply.BreakSteps := AReply.BreakSteps + LLate.BreakSteps;
  AReply.PairEvidence := AReply.PairEvidence + LLate.PairEvidence;
  AReply.PairSteps := AReply.PairSteps + LLate.PairSteps;
  AReply.OctaveOptions := AReply.OctaveOptions + LLate.OctaveOptions;
  AReply.LowerOctaves := AReply.LowerOctaves + LLate.LowerOctaves;
  AReply.Contour.Known := AReply.Contour.Known + LLate.Contour.Known;
  for I := 0 to 15 do
    if I in LLate.Contour.Known then
    begin
      AReply.Contour.Pitch[I] := LLate.Contour.Pitch[I];
      AReply.Contour.Pairs[I] := LLate.Contour.Pairs[I];
    end;
end;

function SolveReplyLine(const AMotif: TLearnedMotifItem; var AReply: TMotifReply;
  const ABudget: Integer; const ASeed: Cardinal; const ALate: THookSteps;
  const AMode: TReplyMode): TThemeLine;
var
  E: Integer;
  LRequired: THookSteps;
begin
  Result := Default(TThemeLine);
  { A backing break in the first bar protects those attacks. It
    says nothing about silence in the second bar. A linked reply
    already has its own budget and may have traded away a note. }
  if AReply.LinkOffered or AReply.Linked or (AReply.LeadRests <> []) then Exit;
  E := AReply.SourceIndex;
  LRequired := AReply.BreakSteps;
  if LRequired = [] then
  begin
    { Through changes the backing. Keep the exposed figure in the
      rhythm if its source is unambiguous, without creating a break. }
    if (E = -1) and (AMotif.ExampleCount = 1) then E := 0;
    if (E < 0) or (E >= AMotif.ExampleCount) then Exit;
    LRequired := AReply.Offered * AMotif.Examples[E].Lead.BackingBreaks;
  end;
  if (E < 0) or (E >= AMotif.ExampleCount) or (LRequired = []) or
     not (LRequired <= [0..7]) or
     not (LRequired <= AMotif.Examples[E].Lead.BackingBreaks) then Exit;
  Result := SolveObservedLine(AMotif, ABudget, ASeed, E, LRequired);
  PlanLateReply(AMotif, ALate, AMode, ABudget, ASeed, AReply, Result);
end;

procedure SolveThemeAnswer(const ABank: TLearnedMotifBank; const ASlot: Integer;
  const ASeed: Cardinal; var ALine: TThemeLine);
type
  { Two states of each observed figure. A path starts in the first
    and can reach the second only through a new interval sequence. }
  TFigure = record
    A, B, C, Slot, Example, First, Votes: Integer;
  end;
  TIndices = array of Integer;
  TState = record
    At: set of 0..21;
    Next: TIndices;
    Token: String;
  end;
var
  LFigures: array of TFigure;
  LStates: array of TState;
  LHeard: array of Integer;
  LAnswer: TThemeAnswer;
  LSource: TMotifExample;
  LRoot, LEntry, LEnd, LBacking, LLast, LPos, I, J, K, E, S, D, LAt, LIndex: Integer;
  LGraph: TGraph;
  LReport: TGraphSolveReport;
  LNext, LPrev, LDomain: TGraphValues;
  LAny: Boolean;

  function Shape(const A, B, C, D: Integer): Integer;
  begin
    { Three signed semitone intervals. A transposition is still a quote. }
    Result := ((B - A + 127) * 255 + C - B + 127) * 255 + D - C + 127;
  end;

  procedure Collect(const AIndex, AExample: Integer);
  var
    U, N, Prev, Gap, Run, Offset: Integer;
    P: array[0..2] of Integer;
    LMoving: Boolean;
    LDonor: Boolean;

    procedure Push(const APitch: Integer);
    var
      F: Integer;
    begin
      Inc(Offset);
      if (APitch < 1) or (APitch > 127) then
      begin
        N := 0;
        Run := 0;
        Exit;
      end;
      if N >= 3 then
      begin
        SetLength(LHeard, Length(LHeard) + 1);
        LHeard[High(LHeard)] := Shape(P[0], P[1], P[2], APitch);
      end;
      P[0] := P[1];
      P[1] := P[2];
      P[2] := APitch;
      Inc(N);
      if LMoving and LDonor and (Abs(APitch - LEntry) <= 12) then Inc(Run)
      else Run := 0;
      if (Run < 3) or ((P[0] = P[1]) and (P[1] = P[2])) then Exit;
      for F := 0 to High(LFigures) do
        with LFigures[F] do
          if (P[0] = A) and (P[1] = B) and (P[2] = C) then
          begin
            Inc(Votes);
            Exit;
          end;
      SetLength(LFigures, Length(LFigures) + 1);
      with LFigures[High(LFigures)] do
      begin
        A := P[0];
        B := P[1];
        C := P[2];
        Votes := 1;
        Slot := AIndex;
        Example := AExample;
        First := Offset - 2;
      end;
    end;

  begin
    N := 0;
    Run := 0;
    Gap := 0;
    Offset := -1;
    P[0] := 0;
    P[1] := 0;
    P[2] := 0;
    with ABank.Motifs[AIndex] do
    begin
      { Pitch estimates from another song need a key relationship before
        they can vote here. They still count when checking for quotations. }
      LDonor := (SourceTag = ABank.Motifs[ASlot].SourceTag) and
        (Examples[AExample].SourceId = LSource.SourceId);
      for U := 0 to 15 do
      begin
        if Action[U] = lmsRest then
        begin
          Inc(Gap);
          if Gap > 1 then Run := 0;
          Continue;
        end;
        if Action[U] = lmsHold then Continue;
        Gap := 0;
        LMoving := (ExprFlags[U] and CLgfMoving) <> 0;
        if U in Examples[AExample].Lead.Known then Prev := Examples[AExample].Lead.Pitch[U]
        else Prev := -1;
        Push(Prev);
        if SubCount[U] >= 2 then
          if Prev > 0 then Push(Prev + SubDelta1[U]) else Push(-1);
        if SubCount[U] = 3 then
          if Prev > 0 then Push(Prev + SubDelta2[U]) else Push(-1);
      end;
    end;
  end;

  function Familiar(const AShape: Integer): Boolean;
  var
    L: Integer;
  begin
    for L := 0 to High(LHeard) do if LHeard[L] = AShape then Exit(True);
    Result := False;
  end;

  procedure AddEdge(const AFrom, ATo: Integer);
  begin
    with LStates[AFrom] do
    begin
      SetLength(Next, Length(Next) + 1);
      Next[High(Next)] := ATo;
    end;
  end;

  procedure Append(var AValues: TGraphValues; const AIndex: Integer);
  begin
    SetLength(AValues, Length(AValues) + 1);
    AValues[High(AValues)] := LStates[AIndex].Token;
  end;

begin
  ALine.Answer := Default(TThemeAnswer);
  if (ASlot < 0) or (ASlot > High(ABank.Motifs)) or (ALine.Played = []) then Exit;
  LAnswer := Default(TThemeAnswer);
  LRoot := -1;
  LEntry := -1;
  LEnd := -1;
  LBacking := -1;
  with ABank.Motifs[ASlot] do
  begin
    if (ALine.Example < 0) or (ALine.Example >= ExampleCount) or
       (ExampleCount > MaximumMotifExamples) then Exit;
    LSource := Examples[ALine.Example];
    if LSource.SourceId = '' then Exit;
    for I := 0 to 15 do
    begin
      if (LRoot < 0) and (I in LSource.Lead.Known) and ((ExprFlags[I] and CLgfMoving) <> 0) then
        LRoot := LSource.Lead.Pitch[I] - RelSemitone[I];
      if (I < 8) or not (I in ALine.Played) then Continue;
      if (SharedRiff[I].Partners and RiffLead) <> 0 then Exit;
      if Action[I] <> lmsAttack then Continue;
      if not (I in LSource.Lead.Known) or (SubCount[I] > 3) then Exit;
      LEnd := LSource.Lead.Pitch[I];
      if LEntry < 0 then
      begin
        if (LRoot < 0) or ((ExprFlags[I] and CLgfMoving) = 0) or
           ((LEnd - LRoot - RelSemitone[I]) mod 12 <> 0) then Exit;
        LEntry := LEnd;
      end;
      LBacking := -1;
      if (SharedRiff[I].Partners and RiffHarmony) <> 0 then
        LBacking := LRoot + SharedRiff[I].Semitones;
      if SubCount[I] = 2 then Inc(LEnd, SubDelta1[I])
      else if SubCount[I] = 3 then Inc(LEnd, SubDelta2[I]);
      for J := 1 to Max(1, Integer(SubCount[I])) do
      begin
        LAnswer.Steps[LAnswer.Count] := I;
        Inc(LAnswer.Count);
      end;
    end;
  end;
  if LAnswer.Count < 4 then Exit;
  LAnswer.Root := LRoot;
  LLast := LAnswer.Count - 3;
  for I := 0 to High(ABank.Motifs) do
    for E := 0 to Min(ABank.Motifs[I].ExampleCount, MaximumMotifExamples) - 1 do Collect(I, E);
  if Length(LFigures) < 2 then Exit;
  SetLength(LStates, 2 * Length(LFigures));
  for I := 0 to High(LFigures) do
    with LFigures[I] do
    begin
      if A = LEntry then Include(LStates[2 * I].At, 0);
      for J := 0 to High(LFigures) do
        if (B = LFigures[J].A) and (C = LFigures[J].B) then
        begin
          D := LFigures[J].C;
          if (A = C) and (B = D) then Continue;
          AddEdge(2 * I, 2 * J + Ord(not Familiar(Shape(A, B, C, D))));
          AddEdge(2 * I + 1, 2 * J + 1);
        end;
    end;

  { Propagate from the first attack, then from the measured landing
    or the accompanying harmony. Only complete paths enter WFC. }
  for LPos := 0 to LLast - 1 do
    for I := 0 to High(LStates) do
      if LPos in LStates[I].At then
        for J in LStates[I].Next do Include(LStates[J].At, LPos + 1);
  LAny := False;
  for I := 0 to High(LStates) do
    if LLast in LStates[I].At then
    begin
      D := LFigures[I div 2].C;
      if not Odd(I) or (((D - LEnd) mod 12 <> 0) and
         ((LBacking < 0) or ((D - LBacking) mod 12 <> 0))) then
        Exclude(LStates[I].At, LLast)
      else LAny := True;
    end;
  if not LAny then Exit;
  for LPos := LLast - 1 downto 0 do
    for I := 0 to High(LStates) do
      if LPos in LStates[I].At then
      begin
        LAny := False;
        for J in LStates[I].Next do
          if LPos + 1 in LStates[J].At then
          begin
            LAny := True;
            Break;
          end;
        if not LAny then Exclude(LStates[I].At, LPos);
      end;

  LGraph := TGraph.Create;
  try
    LGraph.Seed := Max(1, Integer(ASeed and $7fffffff));
    LGraph.Reshape(LLast + 1, 1, 1);
    LGraph.SetWrapAxes(False, False, False);
    LGraph.SetAxisNames('three_attacks', 'y', 'z');
    for I := 0 to High(LStates) do
      if LStates[I].At <> [] then LStates[I].Token := 'f' + IntToStr(I);
    for I := 0 to High(LStates) do
      if LStates[I].At <> [] then
      begin
        LNext := nil;
        LPrev := nil;
        for J in LStates[I].Next do if LStates[J].At <> [] then Append(LNext, J);
        for J := 0 to High(LStates) do
          if LStates[J].At <> [] then
            for K in LStates[J].Next do if K = I then Append(LPrev, J);
        with LGraph.AddValue(LStates[I].Token, LFigures[I div 2].Votes) do
        begin
          if Length(LNext) > 0 then NewRule([gdWest], LNext);
          if Length(LPrev) > 0 then NewRule([gdEast], LPrev);
        end;
      end;
    for LPos := 0 to LLast do
    begin
      LDomain := nil;
      for I := 0 to High(LStates) do if LPos in LStates[I].At then Append(LDomain, I);
      LGraph.SetAllowedValues(LPos, 0, 0, LDomain);
      LAnswer.Choices[LPos] := Length(LDomain);
    end;
    if not LGraph.TrySolve(DefaultGraphSolveOptions, LReport) then
      raise EAudio.Create('Theme answer cannot connect the observed figures');
    for LPos := 0 to LLast do
    begin
      S := StrToInt(Copy(LGraph.Entry[LPos, 0, 0].Value, 2, MaxInt));
      LIndex := S div 2;
      with LFigures[LIndex] do
      begin
        if LPos = 0 then
        begin
          LAnswer.Notes[0] := A;
          LAnswer.Notes[1] := B;
        end
        else if (LAnswer.Notes[LPos] <> A) or (LAnswer.Notes[LPos + 1] <> B) then
          raise EAudio.Create('Inconsistent overlap in the theme answer');
        LAt := LPos + 2;
        LAnswer.Notes[LAt] := C;
        LAnswer.Slots[LPos] := Slot;
        LAnswer.Examples[LPos] := Example;
        LAnswer.Offsets[LPos] := First;
        if (LAnswer.JoinAt = 0) and Odd(S) then LAnswer.JoinAt := LAt;
      end;
    end;
    ALine.Answer := LAnswer;
  finally
    LGraph.Free;
  end;
end;

function ApplyThemeAnswer(const AAnswer: TThemeAnswer; const AStep, ABase: Integer;
  var AMotif: TLearnedMotifItem; out APitch: Integer): Boolean;
var
  I, K, LMin, LMax, LShift: Integer;
begin
  Result := False;
  if (AAnswer.Count = 0) or (AStep < 8) or (AStep > 15) then Exit;
  I := 0;
  while (I < AAnswer.Count) and (AAnswer.Steps[I] <> AStep) do Inc(I);
  if I >= AAnswer.Count then Exit;
  LMin := 127;
  LMax := 0;
  for K := 0 to AAnswer.Count - 1 do
  begin
    LMin := Min(LMin, AAnswer.Notes[K]);
    LMax := Max(LMax, AAnswer.Notes[K]);
  end;
  LShift := ABase - AAnswer.Root;
  while LMin + LShift < 40 do Inc(LShift, 12);
  while LMax + LShift > 82 do Dec(LShift, 12);
  APitch := AAnswer.Notes[I] + LShift;
  { The stream owns this scratch motif. Retain the measured start
    times, velocity, touch and subdivision counts on the new line. }
  if AMotif.SubCount[AStep] >= 2 then
    AMotif.SubDelta1[AStep] := Integer(AAnswer.Notes[I + 1]) - AAnswer.Notes[I];
  if AMotif.SubCount[AStep] = 3 then
    AMotif.SubDelta2[AStep] := Integer(AAnswer.Notes[I + 2]) - AAnswer.Notes[I];
  Result := True;
end;

function TrySharedLeadPitch(const AMotif: TLearnedMotifItem; const AStep,
  ABase, ARegister: Integer; out APitch: Integer): Boolean;
var
  LFirst, LLast, LStart, LOffset, LMin, LMax, LRoot, LBest, LCost: Integer;
  I, J, P, LReference, LCount: Integer;
  LSteps: array[0..15] of Integer;

  function Shared(const S: Integer): Boolean;
  begin
    Result := (AMotif.Action[S] <> lmsRest) and
      ((AMotif.SharedRiff[S].Partners and RiffLead) <> 0);
  end;

  function Moving(const S: Integer): Boolean;
  begin
    Result := (AMotif.Action[S] = lmsAttack) and
      ((AMotif.ExprFlags[S] and CLgfMoving) <> 0);
  end;

  procedure IncludePitch(const AValue: Integer);
  begin
    LMin := Min(LMin, AValue);
    LMax := Max(LMax, AValue);
  end;

  function ReferenceCost(const ALead: TLeadContour): Integer;
  var
    S, LSource, LMeasured: Integer;
    LChanged: Boolean;
  begin
    Result := -1;
    if not (LFirst in ALead.Known) then Exit;
    LSource := ALead.Pitch[LFirst] - LSteps[LFirst];
    LChanged := False;
    Result := 0;
    for S := LFirst to LLast do
      if Moving(S) and (S in ALead.Known) then
      begin
        LMeasured := ALead.Pitch[S] - LSteps[S];
        if (LMeasured - LSource) mod 12 <> 0 then Exit(-1);
        if LSteps[S] <> LSteps[LFirst] then LChanged := True;
        Inc(Result, Abs(LMeasured + ARegister - LRoot));
      end;
    if not LChanged then Result := -1;
  end;

begin
  Result := False;
  if (ABase < 0) or (AMotif.ExampleCount = 0) or not (AStep in [0..15]) then Exit;
  LFirst := AStep;
  while (LFirst < 16) and not Shared(LFirst) and Moving(LFirst) do Inc(LFirst);
  if (LFirst > 15) or not Shared(LFirst) then Exit;
  while (LFirst > 0) and Shared(LFirst - 1) do Dec(LFirst);
  LLast := LFirst;
  while (LLast < 15) and Shared(LLast + 1) do Inc(LLast);
  LStart := LFirst;
  while (LStart > 0) and not Shared(LStart - 1) and Moving(LStart - 1) do Dec(LStart);

  { The moving melody and shared bass have independent origins. Recover
    their offset at a shared attack before interpreting the pickup. }
  if not Moving(LFirst) then Exit;
  LOffset := AMotif.SharedRiff[LFirst].Semitones - AMotif.RelSemitone[LFirst];
  LMin := High(Integer);
  LMax := Low(Integer);
  for I := LStart to LLast do
  begin
    P := AMotif.RelSemitone[I] + LOffset;
    if I >= LFirst then
    begin
      if Moving(I) and ((P - AMotif.SharedRiff[I].Semitones) mod 12 <> 0) then Exit;
      P := AMotif.SharedRiff[I].Semitones;
    end;
    LSteps[I] := P;
    IncludePitch(P);
    if AMotif.SubCount[I] >= 2 then IncludePitch(P + AMotif.SubDelta1[I]);
    if AMotif.SubCount[I] = 3 then IncludePitch(P + AMotif.SubDelta2[I]);
  end;

  { Each example needs two different shared attacks in the same key.
    The observed register is a preference, never an independent fold
    for each note. Incompatible or absent examples get no vote. }
  LBest := High(Integer);
  LRoot := ABase + 12;
  while LRoot + LMin < 40 do Inc(LRoot, 12);
  while LRoot + LMax <= 82 do
  begin
    LCost := 0;
    LCount := 0;
    for J := 0 to AMotif.ExampleCount - 1 do
    begin
      LReference := ReferenceCost(AMotif.Examples[J].Lead);
      if LReference < 0 then Continue;
      Inc(LCost, LReference);
      Inc(LCount);
    end;
    if (LCount > 0) and (LCost < LBest) then
    begin
      LBest := LCost;
      APitch := LRoot + LSteps[AStep];
      Result := True;
    end;
    Inc(LRoot, 12);
  end;
end;

function FitRunPitch(const AMotif: TLearnedMotifItem; const AContour: TLeadContour;
  const APairs, ATurns: THookSteps; const ASplit, AStep, AShift: Integer): Integer;
var
  LFirst, LLast, I, LMin, LMax: Integer;

  function Connected(const AIndex: Integer): Boolean;
  begin
    Result := (AIndex in AContour.Known) and
      (((AMotif.ExprFlags[AIndex] and CLgfMoving) <> 0) or (AIndex in APairs) or (AIndex in ATurns)) and
      ((AIndex in ATurns) = (AStep in ATurns)) and
      ((AIndex in APairs) = (AStep in APairs)) and
      ((AMotif.SharedRiff[AIndex].Partners and RiffLead) = 0);
  end;

  procedure IncludePitch(const AValue: Integer);
  begin
    LMin := Min(LMin, AValue);
    LMax := Max(LMax, AValue);
  end;

  procedure IncludeStep(const AIndex: Integer);
  var
    LPitch: Integer;
  begin
    LPitch := AContour.Pitch[AIndex];
    IncludePitch(LPitch);
    if AIndex in APairs then
    begin
      with AContour.Pairs[AIndex][0] do IncludePitch(LPitch + Upper - Lower);
      with AContour.Pairs[AIndex][1] do
        if Lower <> 0 then IncludePitch(LPitch + AMotif.SubDelta1[AIndex] + Upper - Lower);
    end;
    if AMotif.SubCount[AIndex] >= 2 then IncludePitch(LPitch + AMotif.SubDelta1[AIndex]);
    if AMotif.SubCount[AIndex] = 3 then IncludePitch(LPitch + AMotif.SubDelta2[AIndex]);
  end;

  function Fold(const AMin, AMax: Integer): Integer;
  begin
    Result := AShift;
    if AStep in APairs then
    begin
      { The two fundamental series give an absolute register. Use the
        fragment's key change in the nearest octave to that observation. }
      while Result > 6 do Dec(Result, 12);
      while Result < -6 do Inc(Result, 12);
    end;
    while AMin + Result < 40 do Inc(Result, 12);
    while AMax + Result > 82 do Dec(Result, 12);
  end;
begin
  { A measured split attack can end on the next cell's first pitch.
    Fold their whole run by the same octave so that this repeated pitch
    cannot jump at the cell edge. Gaps, joins and shared anchors end it. }
  LFirst := AStep;
  LLast := AStep;
  if Connected(AStep) then
  begin
    while (LFirst > 0) and (LFirst <> ASplit) and Connected(LFirst - 1) do Dec(LFirst);
    while (LLast < 15) and (LLast + 1 <> ASplit) and Connected(LLast + 1) do Inc(LLast);
  end;
  LMin := 255;
  LMax := -128;
  for I := LFirst to LLast do IncludeStep(I);
  Result := Fold(LMin, LMax);
  if LMin + Result < 40 then
  begin
    { No single octave fits. Keep this attack and its subdivisions together. }
    LMin := 255;
    LMax := -128;
    IncludeStep(AStep);
    Result := Fold(LMin, LMax);
  end;
  Inc(Result, AContour.Pitch[AStep]);
end;

function FitMovingContour(const APlan: THookPlan; const AStep, AShift: Integer): Integer;
begin
  Result := FitRunPitch(APlan.Motif, APlan.Contour, APlan.PairSteps, [], APlan.Split, AStep, AShift);
end;

function CanCarryReplyShift(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AReply: TMotifReply; const AStep: Integer): Boolean;
begin
  Result := ALine.SinglePassage and (ALine.BassAnchors = []) and
    (ALine.Example = AReply.SourceIndex) and (ALine.Example >= 0) and
    (ALine.Example < AMotif.ExampleCount) and (AStep in [1..15]) and
    (AReply.BreakSteps * [0..AStep - 1] <> []);
end;

function ThemeBaseAfterReply(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AReply: TMotifReply; const AStep, AShift, ABase: Integer): Integer;
var
  LRoot: Integer;
begin
  Result := ABase;
  { The exposed figure already chose a transposition. Use it for the
    rest of the same example unless the bass supplied its own anchor.
    A shift from an earlier phrase cannot affect this one's pickup. }
  if not CanCarryReplyShift(AMotif, ALine, AReply, AStep) then Exit;
  LRoot := ThemeRoot(AMotif, AMotif.Examples[ALine.Example].Lead);
  if LRoot >= 0 then Result := LRoot + AShift;
end;

function TryFitThemePitch(const AMotif: TLearnedMotifItem; const ALine: TThemeLine;
  const AStep, ABase: Integer; out APitch: Integer): Boolean;
var
  LContour: TLeadContour;
  LRoot, I: Integer;
begin
  Result := False;
  if (ALine.Example < 0) or (ALine.Example >= AMotif.ExampleCount) or
     not (AStep in ALine.Played) then Exit;
  LContour := AMotif.Examples[ALine.Example].Lead;
  { The stored intervals can be octave folded. Use the measured register
    only for attacks that still agree with the solved motif in pitch class.
    Anchor before thinning so a rest cannot transpose the answer. }
  LRoot := ThemeRoot(AMotif, LContour);
  if LRoot < 0 then Exit;
  for I := 0 to 15 do
    if I in LContour.Known then
    begin
      if I in ALine.Turns.Steps then
      begin
        if I in ALine.Turns.Returns then LContour.Pitch[I] := LContour.Pitch[I - 1];
        Continue;
      end;
      if ((AMotif.ExprFlags[I] and CLgfMoving) = 0) or
         not (I in ALine.Played) or ((AMotif.SharedRiff[I].Partners and RiffLead) <> 0) or
         ((LContour.Pitch[I] - LRoot - AMotif.RelSemitone[I]) mod 12 <> 0) then
        Exclude(LContour.Known, I);
    end;
  if not (AStep in LContour.Known) then Exit;
  APitch := FitRunPitch(AMotif, LContour, [], ALine.Turns.Steps, -1, AStep, ABase - LRoot);
  Result := True;
end;

function SelectExample(const AItem: TLearnedMotifItem; const AFocus: TSourcePassage;
  out AExample: TMotifExample; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  AExample := Default(TMotifExample);
  AIndex := 0;
  for I := 0 to AItem.ExampleCount - 1 do
  begin
    if I = 0 then AExample := AItem.Examples[I];
    if (AFocus.EndMs > 0) and
       ((AFocus.SourceId = '') or (AItem.Examples[I].SourceId = AFocus.SourceId)) and
       (AItem.Examples[I].FirstFrame < (Int64(AFocus.EndMs) * AItem.Examples[I].SampleRate + 999) div 1000) and
       (AItem.Examples[I].EndFrame > Int64(AFocus.StartMs) * AItem.Examples[I].SampleRate div 1000) then
    begin
      AExample := AItem.Examples[I];
      AIndex := I;
      Exit(True);
    end;
  end;
end;

function ExampleFor(const AItem: TLearnedMotifItem; const AFocus: TSourcePassage;
  out AExample: TMotifExample): Boolean;
var
  LIndex: Integer;
begin
  Result := SelectExample(AItem, AFocus, AExample, LIndex);
end;

procedure ConsiderPassage(var ASelection: TPassageSelection; const ABank: TLearnedMotifBank);
var
  I, J, K, LAttacks: Integer;
  LExample: TMotifExample;
  LOverlap, LDuration: Int64;
  LScore: Double;
begin
  if (ASelection.Focus.EndMs <= 0) or not ABank.Valid then Exit;
  for I := 0 to High(ABank.Motifs) do
  begin
    if not ExampleFor(ABank.Motifs[I], ASelection.Focus, LExample) then Continue;
    LDuration := LExample.EndFrame - LExample.FirstFrame;
    if (LDuration <= 0) or (LExample.SampleRate <= 0) then Continue;
    LOverlap := Min(LExample.EndFrame, (Int64(ASelection.Focus.EndMs) * LExample.SampleRate + 999) div 1000) -
      Max(LExample.FirstFrame, Int64(ASelection.Focus.StartMs) * LExample.SampleRate div 1000);
    LAttacks := 0;
    for K := 0 to 15 do
      if ABank.Motifs[I].Action[K] = lmsAttack then Inc(LAttacks);
    if LAttacks = 0 then Continue;
    LScore := LOverlap / LDuration * ABank.Motifs[I].Weight;
    for J := 0 to High(ASelection.Candidates) do
      if LScore > ASelection.Rank[J] then
      begin
        for K := High(ASelection.Candidates) downto J + 1 do
        begin
          ASelection.Candidates[K] := ASelection.Candidates[K-1];
          ASelection.Rank[K] := ASelection.Rank[K-1];
        end;
        ASelection.Candidates[J] := ABank.Motifs[I];
        ASelection.Rank[J] := LScore;
        Break;
      end;
  end;
end;

procedure ReservePassage(const ASelection: TPassageSelection; var ABank: TLearnedMotifBank);
var
  I, J, K, LSlot: Integer;
  LExample, LExisting: TMotifExample;
  LWeight: Double;
  LFound, LSameSource: Boolean;
begin
  if (ASelection.Focus.EndMs <= 0) or not ABank.Valid then Exit;
  for I := 0 to High(ASelection.Candidates) do
  begin
    if ASelection.Rank[I] <= 0 then Break;
    if not ExampleFor(ASelection.Candidates[I], ASelection.Focus, LExample) then Continue;
    LFound := False;
    LSlot := -1;
    for J := 0 to High(ABank.Motifs) do
    begin
      LSameSource := False;
      for K := 0 to ABank.Motifs[J].ExampleCount - 1 do
      begin
        if ABank.Motifs[J].Examples[K].SourceId = LExample.SourceId then LSameSource := True;
        if (ABank.Motifs[J].Examples[K].SourceId = LExample.SourceId) and
           (ABank.Motifs[J].Examples[K].FirstFrame = LExample.FirstFrame) and
           (ABank.Motifs[J].Examples[K].EndFrame = LExample.EndFrame) then
          LFound := True;
      end;
      if LSameSource and (ABank.Motifs[J].SourceTag = ASelection.Candidates[I].SourceTag) and
         not ExampleFor(ABank.Motifs[J], ASelection.Focus, LExisting) and
         ((LSlot < 0) or (ABank.Motifs[J].Weight < ABank.Motifs[LSlot].Weight)) then
        LSlot := J;
    end;
    if LFound or (LSlot < 0) then Continue;
    LWeight := ABank.Motifs[LSlot].Weight;
    ABank.Motifs[LSlot] := ASelection.Candidates[I];
    ABank.Motifs[LSlot].Weight := LWeight;
  end;
end;

function Assemble(const ABank: TLearnedMotifBank; const C: TCandidate): TLearnedMotifItem;
var
  I, J: Integer;
  LPart: ^TLearnedMotifItem;
begin
  Result := Default(TLearnedMotifItem);
  Result.SourceTag := 'generated';
  Result.Weight := 1;
  for I := 0 to C.Stop - 1 do
  begin
    if I < C.Split then
    begin
      LPart := @ABank.Motifs[C.Head];
      J := I;
    end
    else
    begin
      LPart := @ABank.Motifs[C.Answer];
      J := C.Start + I - C.Split;
    end;
    Result.Action[I] := LPart^.Action[J];
    Result.RelSemitone[I] := LPart^.RelSemitone[J];
    Result.SharedRiff[I] := LPart^.SharedRiff[J];
    Result.Accent[I] := LPart^.Accent[J];
    Result.SubCount[I] := LPart^.SubCount[J];
    Result.SubOffsetQ[I] := LPart^.SubOffsetQ[J];
    Result.SubDelta1[I] := LPart^.SubDelta1[J];
    Result.SubDelta2[I] := LPart^.SubDelta2[J];
    Result.ExprFlags[I] := LPart^.ExprFlags[J];
    if Result.Action[I] <> lmsRest then Inc(Result.ActiveSteps);
  end;
  Result.RestSteps := 16 - Result.ActiveSteps;
end;

procedure SelectContour(var APlan: THookPlan);
  procedure IncludeFragment(const ASource: TLeadContour; const AFrom, AStart, AStop: Integer);
  var
    I, J, LCount: Integer;
    LSteps: TLeadContour;
  begin
    LSteps := Default(TLeadContour);
    LCount := 0;
    for I := AStart to AStop - 1 do
    begin
      J := AFrom + I - AStart;
      if not (J in ASource.Known) or (APlan.Motif.Action[I] <> lmsAttack) then Continue;
      Include(LSteps.Known, I);
      LSteps.Pitch[I] := ASource.Pitch[J];
      Inc(LCount);
    end;
    if LCount < 2 then Exit;
    for I := AStart to AStop - 1 do
      if I in LSteps.Known then
      begin
        Include(APlan.Contour.Known, I);
        APlan.Contour.Pitch[I] := LSteps.Pitch[I];
        APlan.Contour.Pairs[I] := ASource.Pairs[AFrom + I - AStart];
      end;
  end;
begin
  if not APlan.FollowContour then Exit;
  IncludeFragment(APlan.HeadExample.Lead, 0, 0, APlan.Split);
  IncludeFragment(APlan.AnswerExample.Lead, APlan.AnswerStart, APlan.Split, APlan.PhraseEnd);
end;

procedure ApplyPairTiming(var APlan: THookPlan; const I: Integer);
var
  Q: Integer;
begin
  Q := APlan.Contour.Pairs[I][1].Lower;
  if Q = 0 then Q := APlan.Contour.Pairs[I][0].ResolveTo;
  if Q = 0 then Exit;
  { A newly split note or octave-displaced second attack has no
    measured two-note performance for this interval. }
  if (APlan.Motif.SubCount[I] <> 2) or
     (APlan.Motif.SubDelta1[I] <> Q - APlan.Contour.Pitch[I]) then
    APlan.Motif.Touches[I] := Default(TLeadTouches);
  APlan.Motif.SubCount[I] := 2;
  APlan.Motif.SubDelta1[I] := Q - APlan.Contour.Pitch[I];
end;

procedure ResolveLeadPairs(var APlan: THookPlan; const ASeed: Cardinal);
var
  G: TGraph;
  LReport: TGraphSolveReport;
  LBase: array[0..15] of Integer;
  LFirst, LLast, LCount, I, H, J, P, Q: Integer;
  LSupported: THookSteps;
  function Position(const AStep: Integer): Integer;
  begin
    { No continuity constraint across a splice between donors. }
    Result := AStep + Ord(AStep >= APlan.Split);
  end;
begin
  { Condition a small voicing lattice on the actual break and contour
    solution. It must never reroll the chosen fragments or the kit entry.
    Leave pickups and triplets on their own observed clock. }
  if not APlan.FollowContour or (APlan.BreakSteps = []) then Exit;
  LSupported := [];
  for I := 0 to APlan.PhraseEnd - 1 do
  begin
    if not (I in APlan.BreakSteps * APlan.Contour.Known) or
       (APlan.Motif.SubCount[I] > 2) or (APlan.Motif.SubOffsetQ[I] <> 0) then Continue;
    P := APlan.Contour.Pairs[I][0].Lower;
    Q := APlan.Contour.Pairs[I][1].Lower;
    { A verified single attack after the pair shares the same timing and
      compatibility checks as a new pair. The solo choice stays untouched. }
    if Q = 0 then Q := APlan.Contour.Pairs[I][0].ResolveTo;
    if (P = 0) and (Q = 0) then Continue;
    { The primary observation must agree with the lower part to within
      octaves. A missing first half can retain a single observed note.
      Never split a held pitch just because two spectra became clearer. }
    if P <> 0 then
    begin
      if P mod 12 <> APlan.Contour.Pitch[I] mod 12 then Continue;
    end
    else
    begin
      P := APlan.Contour.Pitch[I];
      while P - Q > 6 do Dec(P, 12);
      while Q - P > 6 do Inc(P, 12);
      if (P < 1) or (P > 127) or (P = Q) or
        (P = APlan.Contour.Pairs[I][1].Upper) then Continue;
    end;
    if (Q <> 0) and (Abs(P - Q) > 12) then Continue;
    if (APlan.Motif.SubCount[I] = 2) and (Q <> 0) and
      ((P + APlan.Motif.SubDelta1[I] - Q) mod 12 <> 0) then Continue;
    LBase[I] := P;
    Include(LSupported, I);
  end;
  { Require at least two corroborated observations in the same reply.
    Isolated candidates remain visible in the source example. }
  I := 0;
  while I < APlan.PhraseEnd do
  begin
    if not (I in LSupported) then
    begin
      Inc(I);
      Continue;
    end;
    LFirst := I;
    LCount := 0;
    repeat
      for H := 0 to 1 do
        if APlan.Contour.Pairs[I][H].Lower <> 0 then Inc(LCount);
      Inc(I);
    until (I = APlan.PhraseEnd) or (I = APlan.Split) or not (I in LSupported);
    LLast := I - 1;
    if LCount >= 2 then
      for J := LFirst to LLast do Include(APlan.PairEvidence, J);
  end;
  if not APlan.FollowPairs or (APlan.PairEvidence = []) then Exit;
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer(ASeed and $7fffffff));
    G.Reshape(17, 1, 1);
    G.SetWrapAxes(False, False, False);
    G.AddValue('outside', 1).NewRule([gdWest, gdEast], ['outside', 'single', 'paired']);
    G.AddValue('single', 1).NewRule([gdWest, gdEast], ['outside', 'single']);
    G.AddValue('paired', 2).NewRule([gdWest, gdEast], ['outside', 'paired']);
    G.SetAllowedValues(APlan.Split, 0, 0, ['outside']);
    for I := 0 to 15 do
      if I in APlan.PairEvidence then G.SetAllowedValues(Position(I), 0, 0, ['single', 'paired'])
      else G.SetAllowedValues(Position(I), 0, 0, ['outside']);
    if not G.TrySolve(DefaultGraphSolveOptions, LReport) then
    begin
      if LReport.Status = gssBacktrackLimit then
      begin
        APlan.Status := gnsSolverBacktrackLimit;
        APlan.Detail := 'Lead voicing reached its backtrack limit';
      end
      else
      begin
        APlan.Status := gnsContradiction;
        APlan.Detail := 'Lead voicing could not resolve the selected break';
      end;
      Exit;
    end;
    for I := 0 to 15 do
      if G.Entry[Position(I), 0, 0].Value = 'paired' then
      begin
        Include(APlan.PairSteps, I);
        APlan.Contour.Pitch[I] := LBase[I];
        ApplyPairTiming(APlan, I);
      end;
  finally
    G.Free;
  end;
end;

function CanLinkReply(const AMotif: TLearnedMotifItem; const AExample: TMotifExample;
  const AAllowed, ALate, ARuns: THookSteps; const AMaxActive: Integer;
  out ALeadRests: THookSteps): Boolean;
var
  I, J, LActive, LStart: Integer;
  LProtected: Boolean;
begin
  Result := False;
  ALeadRests := [];
  with AExample.ReplyLink do
  begin
    if (Span = 0) or not ValidReplyLink(AExample.ReplyLink, 16,
      AExample.EndFrame - AExample.FirstFrame) then Exit;
    for I := 0 to Span - 1 do
      if not ((First + I) in ARuns) or
         not ((Second + I) in AAllowed * AExample.Lead.BackingBreaks * AExample.Lead.Known) or
         (AMotif.Action[Second + I] <> lmsAttack) or
         (AMotif.SubOffsetQ[Second + I] <> 0) then Exit;
    { The first gesture must have ended. Other replies between these two
      attacks have their own anchor and cannot share this link. }
    for I := First + Span to Second - 1 do
      if I in ARuns then Exit;
    if ALate <> [] then
    begin
      { Spend the phrase's activity budget where the
        example placed its attacks, keeping all hard exclusions intact. }
      LActive := 0;
      for I := 0 to 15 do
        if ((I in AAllowed - ALate) or ((I >= Second) and (I < Second + Span))) and
           (AMotif.Action[I] <> lmsRest) then Inc(LActive);
      if LActive > AMaxActive then
      begin
        { A linked answer can trade one earlier lead group for a later
          one. Never cut a held note in half or disturb a coupled lead,
          pickup, backing break or passage with no space between groups. }
        I := 0;
        while I < First do
        begin
          if AMotif.Action[I] = lmsRest then
          begin
            Inc(I);
            Continue;
          end;
          LStart := I;
          LProtected := False;
          while (I < First) and (AMotif.Action[I] <> lmsRest) do
          begin
            if not (I in AAllowed - ALate) or (I in AExample.Lead.BackingBreaks) or
               (AMotif.SubOffsetQ[I] <> 0) or ((AMotif.SharedRiff[I].Partners and RiffLead) <> 0) then
              LProtected := True;
            Inc(I);
          end;
          if not LProtected and (I < First) and (AMotif.Action[LStart] = lmsAttack) and
             (I - LStart >= LActive - AMaxActive) then
          begin
            for J := LStart to I - 1 do Include(ALeadRests, J);
            Break;
          end;
        end;
        if ALeadRests = [] then Exit;
      end;
    end;
  end;
  Result := True;
end;

function ChooseReplyReading(const ASpan, AWeight, ATotal: Integer;
  const AKeep, AChange: String; const ASeed: Cardinal): Boolean;
var
  G: TGraph;
  R: TGraphSolveReport;
  I: Integer;
begin
  { Choose one reading of the second break across its whole span. No
    cell can splice an independent pickup into a carried subdivision. }
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer(ASeed and $7fffffff));
    G.Reshape(ASpan, 1, 1);
    G.SetWrapAxes(False, False, False);
    G.AddValue(AKeep, Max(1, ATotal - AWeight)).NewRule([gdWest, gdEast], [AKeep]);
    G.AddValue(AChange, AWeight).NewRule([gdWest, gdEast], [AChange]);
    for I := 0 to ASpan - 1 do G.SetAllowedValues(I, 0, 0, [AKeep, AChange]);
    if not G.TrySolve(DefaultGraphSolveOptions, R) then
    begin
      if R.Status = gssBacktrackLimit then
        raise EAudio.Create('Reply link reached its backtrack limit');
      raise EAudio.Create('Conflicting reply readings');
    end;
    Result := G.Entry[0, 0, 0].Value = AChange;
  finally
    G.Free;
  end;
end;

procedure SolveReplyApproaches(const AMotif: TLearnedMotifItem;
  const ASeed: Cardinal; var AReply: TMotifReply);
var
  I, J, P: Integer;
begin
  { Keep a confirmed pair, a split attack and the pickup clock intact.
    A member of the next pair can explain an octave-high estimate if
    both preceding windows independently supported that member. }
  for J := 1 to 15 do
  begin
    I := J - 1;
    if not ([I, J] <= AReply.BreakSteps) or
      not ([I, J] <= AReply.Contour.Known) or
      (I in AReply.PairEvidence) or (AMotif.SubCount[I] > 1) or
      (AMotif.SubOffsetQ[I] <> 0) or ((AMotif.ExprFlags[I] and CLgfMoving) = 0) or
      (AReply.Contour.Pairs[I][0].Lower <> 0) or
      (AReply.Contour.Pairs[I][1].Lower <> 0) then Continue;
    with AReply.Contour.Pairs[J][0] do
    begin
      P := Approach;
      if (P = 0) or (Integer(AReply.Contour.Pitch[I]) <> P + 12) or
        not (((P = Upper) and (AReply.Contour.Pitch[J] = Lower)) or
             ((P = Lower) and (AReply.Contour.Pitch[J] = Upper))) then Continue;
    end;
    Include(AReply.OctaveOptions, I);
    { Two supporting windows against the primary pitch proposal. }
    if ChooseReplyReading(2, 2, 3, 'original', 'lower', ASeed xor Cardinal(I + 1)) then
    begin
      Include(AReply.LowerOctaves, I);
      AReply.Contour.Pitch[I] := P;
    end;
  end;
end;

{ An exposed figure needs adjacent, on-time attacks in one observation.
  Isolated hits and delayed pickups still have their ordinary readings. }
function ObservedRuns(const AMotif: TLearnedMotifItem; const ALead: TLeadContour;
  const AAllowed: THookSteps; out ACount, AGroups: Integer): THookSteps;
var
  J, K, LFirst: Integer;
  LSteps: THookSteps;
begin
  Result := [];
  ACount := 0;
  AGroups := 0;
  LSteps := AAllowed * ALead.Known * ALead.BackingBreaks;
  J := 0;
  while J <= 15 do
  begin
    LFirst := J;
    while (J <= 15) and (J in LSteps) and (AMotif.Action[J] = lmsAttack) and
          (AMotif.SubOffsetQ[J] = 0) do Inc(J);
    if J - LFirst >= 2 then
    begin
      for K := LFirst to J - 1 do Include(Result, K);
      Inc(ACount, J - LFirst);
      Inc(AGroups);
    end;
    Inc(J);
  end;
end;

function QueryMotifReplyEligibility(const AMotif: TLearnedMotifItem;
  const AAllowed: THookSteps; const ALate: THookSteps;
  const AMaxActive: Integer): TMotifReplyEligibility;
var
  I, K, LUnconCount, LUnconGroups: Integer;
  LFullAllowed, LUnconRuns, LNoLateRests, LDummyRests: THookSteps;
  LCanNoLate: Boolean;
begin
  Result := Default(TMotifReplyEligibility);
  Result.ExampleCount := AMotif.ExampleCount;
  if AMotif.ExampleCount <= 0 then Exit;
  LFullAllowed := [0..15];
  for I := 0 to AMotif.ExampleCount - 1 do
  begin
    with AMotif.Examples[I].ReplyLink do
      Result.Examples[I].HasRawLink := (Span > 0) and
        ValidReplyLink(AMotif.Examples[I].ReplyLink, 16,
          AMotif.Examples[I].EndFrame - AMotif.Examples[I].FirstFrame);

    LUnconRuns := ObservedRuns(AMotif, AMotif.Examples[I].Lead, LFullAllowed,
      LUnconCount, LUnconGroups);
    Result.Examples[I].CanLinkUnconstrained := CanLinkReply(AMotif,
      AMotif.Examples[I], LFullAllowed, [], LUnconRuns, 16, LDummyRests);
    if Result.Examples[I].CanLinkUnconstrained then
      Result.AnyCanLinkUnconstrained := True;

    if AAllowed <> [] then
    begin
      Result.Examples[I].Runs := ObservedRuns(AMotif, AMotif.Examples[I].Lead,
        AAllowed - ALate, Result.Examples[I].RunCount, Result.Examples[I].RunGroups);
      Result.Offered := Result.Offered + Result.Examples[I].Runs;
      Result.Examples[I].CanLink := CanLinkReply(AMotif, AMotif.Examples[I],
        AAllowed, ALate, Result.Examples[I].Runs, AMaxActive,
        Result.Examples[I].LeadRests);
      if Result.Examples[I].CanLink then
      begin
        Result.AnyCanLink := True;
        with AMotif.Examples[I].ReplyLink do
          for K := Second to Second + Span - 1 do Include(Result.Offered, K);
      end
      else if Result.Examples[I].CanLinkUnconstrained then
      begin
        LCanNoLate := CanLinkReply(AMotif, AMotif.Examples[I], AAllowed, [],
          ObservedRuns(AMotif, AMotif.Examples[I].Lead, AAllowed,
            LUnconCount, LUnconGroups), 16, LNoLateRests);
        if LCanNoLate then
          Result.Examples[I].BlockedByBudget := True
        else
          Result.Examples[I].BlockedByAllowed := True;
      end;
    end
    else if Result.Examples[I].CanLinkUnconstrained then
      Result.Examples[I].BlockedByAllowed := True;
  end;
end;

function SolveMotifReply(const AMotif: TLearnedMotifItem;
  const AAllowed: THookSteps; const AMode: TReplyMode; const ASeed: Cardinal;
  const ALate: THookSteps; const AMaxActive: Integer;
  const AAllowKitContrast: Boolean;
  const AReplyIntent: TMotifReplyIntent;
  const ARequiredExampleIndex: Integer;
  const APreferredExampleIndex: Integer;
  const AForbiddenExamplesMask: Cardinal;
  const ADonorPreferenceWeights: TDonorPreferenceWeights): TMotifReply;
var
  G: TGraph;
  R: TGraphSolveReport;
  Names, Options, LLinkedNames, LLinkedBreaks, LNonForbNames, LNonForbOpts: TGraphValues;
  LTierNames, LTierBreaks: TGraphValues;
  LElig: TMotifReplyEligibility;
  Runs: array[0..MaximumMotifExamples - 1] of THookSteps;
  Counts: array[0..MaximumMotifExamples - 1] of Integer;
  LPrefW: array[0..MaximumMotifExamples - 1] of Integer;
  LDonorScore: array[0..MaximumMotifExamples - 1] of Int64;
  LTierScores: array[0..MaximumMotifExamples - 1] of Int64;
  CanLink: array[0..MaximumMotifExamples - 1] of Boolean;
  LForbidden: array[0..MaximumMotifExamples - 1] of Boolean;
  Rests: array[0..MaximumMotifExamples - 1] of THookSteps;
  Plan: THookPlan;
  I, J, K, N, LSource, LLinkCount, LWeight, LNameWeight, LTierCount, T: Integer;
  LHasAnyPref, LSolved: Boolean;
  LTmpScore: Int64;
begin
  Result := Default(TMotifReply);
  Result.SourceIndex := -1;
  if (AAllowed = []) or (AMotif.ExampleCount = 0) then
  begin
    if (AReplyIntent = mriRequireLinked) or (ARequiredExampleIndex >= 0) then
      raise EAudio.Create('Required motif reply conflicts with arrangement exclusions');
    Exit;
  end;
  { A reply is one observed performance of this slot. Never assemble
    a sustained break by taking isolated attacks from different donors. }
  LElig := QueryMotifReplyEligibility(AMotif, AAllowed, ALate, AMaxActive);
  Result.Offered := LElig.Offered;
  LLinkCount := 0;
  LHasAnyPref := False;
  for I := 0 to AMotif.ExampleCount - 1 do
  begin
    LForbidden[I] := (I < 32) and ((AForbiddenExamplesMask and (Cardinal(1) shl I)) <> 0);
    Runs[I] := LElig.Examples[I].Runs;
    Counts[I] := LElig.Examples[I].RunCount;
    CanLink[I] := LElig.Examples[I].CanLink and (not LForbidden[I]);
    Rests[I] := LElig.Examples[I].LeadRests;
    if Length(ADonorPreferenceWeights) > 0 then
    begin
      if I < Length(ADonorPreferenceWeights) then
        LPrefW[I] := Max(0, ADonorPreferenceWeights[I])
      else
        LPrefW[I] := 0;
    end
    else if (APreferredExampleIndex = I) then
      LPrefW[I] := 6
    else
      LPrefW[I] := 0;
    if CanLink[I] then
    begin
      Inc(LLinkCount);
      if LPrefW[I] > 0 then LHasAnyPref := True;
    end;
    LDonorScore[I] := Int64(LPrefW[I]) * 10000 +
      Int64(AMotif.Examples[I].ReplyLink.Similarity1000) * 2 +
      Int64(Max(1, Counts[I]));
  end;
  if ARequiredExampleIndex >= 0 then
  begin
    if (ARequiredExampleIndex >= AMotif.ExampleCount) or
       LForbidden[ARequiredExampleIndex] or
       (not CanLink[ARequiredExampleIndex]) or (Counts[ARequiredExampleIndex] <= 0) or
       (AMode = rmThrough) then
      raise EAudio.Create('Required motif reply donor is unavailable, forbidden, or cannot link under current arrangement');
  end;
  if (AReplyIntent = mriRequireLinked) and ((LLinkCount = 0) or (AMode = rmThrough)) then
    raise EAudio.Create('Required motif reply has no legal non-forbidden linked donor under current arrangement');
  if (Result.Offered = []) or (AMode = rmThrough) then Exit;
  { Bind the example and its backing on two neighboring cells. Each
    example permits continuous playing. A break requires its own source
    and gets one vote per corroborating attack, just as in the opening.
    When explicit per-donor preferences are present, try strictly descending
    canonical support tiers first and backtrack to weaker legal donors if needed,
    keeping preferences optional and using the seed only within equal tiers. }
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer(ASeed and $7fffffff));
    G.Reshape(2, 1, 1);
    G.SetWrapAxes(False, False, False);
    SetLength(Names, AMotif.ExampleCount);
    SetLength(Options, AMotif.ExampleCount + 1);
    Options[0] := 'through';
    N := 1;
    LLinkedNames := nil;
    LLinkedBreaks := nil;
    LNonForbNames := nil;
    SetLength(LNonForbOpts, 1);
    LNonForbOpts[0] := 'through';
    for I := 0 to AMotif.ExampleCount - 1 do
    begin
      Names[I] := 'source' + IntToStr(I);
      if not LForbidden[I] then
      begin
        K := Length(LNonForbNames);
        SetLength(LNonForbNames, K + 1);
        LNonForbNames[K] := Names[I];
      end;
      if Counts[I] = 0 then
        G.AddValue(Names[I], 1).NewRule([gdEast], [Options[0]])
      else
      begin
        Options[N] := 'break' + IntToStr(I);
        LWeight := Max(1, Counts[I]);
        LNameWeight := 1;
        if (ARequiredExampleIndex < 0) and (AReplyIntent in [mriPreferLinked, mriRequireLinked]) and
           CanLink[I] and (LPrefW[I] > 0) then
        begin
          LWeight := Min(1000000, LWeight + LPrefW[I] * 16);
          LNameWeight := Min(1000000, 1 + LPrefW[I] * 16);
        end;
        G.AddValue(Names[I], LNameWeight).NewRule([gdEast], [Options[0], Options[N]]);
        G.AddValue(Options[N], LWeight).NewRule([gdWest], [Names[I]]);
        if not LForbidden[I] then
        begin
          K := Length(LNonForbOpts);
          SetLength(LNonForbOpts, K + 1);
          LNonForbOpts[K] := Options[N];
        end;
        if CanLink[I] then
        begin
          K := Length(LLinkedNames);
          SetLength(LLinkedNames, K + 1);
          SetLength(LLinkedBreaks, K + 1);
          LLinkedNames[K] := Names[I];
          LLinkedBreaks[K] := Options[N];
        end;
        Inc(N);
      end;
    end;
    SetLength(Options, N);
    G.AddValue(Options[0], 1).NewRule([gdWest], Names);
    LSolved := False;
    if ARequiredExampleIndex >= 0 then
    begin
      G.SetAllowedValues(0, 0, 0, [Names[ARequiredExampleIndex]]);
      G.SetAllowedValues(1, 0, 0, ['break' + IntToStr(ARequiredExampleIndex)]);
      LSolved := G.TrySolve(DefaultGraphSolveOptions, R);
    end
    else if (AReplyIntent in [mriPreferLinked, mriRequireLinked]) and (Length(LLinkedNames) > 0) then
    begin
      if LHasAnyPref then
      begin
        { Collect unique descending support tiers across all legal linked donors. }
        LTierCount := 0;
        for I := 0 to AMotif.ExampleCount - 1 do
          if CanLink[I] and (Counts[I] > 0) then
          begin
            K := -1;
            for J := 0 to LTierCount - 1 do
              if LTierScores[J] = LDonorScore[I] then begin K := J; Break; end;
            if K < 0 then
            begin
              LTierScores[LTierCount] := LDonorScore[I];
              Inc(LTierCount);
            end;
          end;
        for I := 0 to LTierCount - 2 do
          for J := I + 1 to LTierCount - 1 do
            if LTierScores[J] > LTierScores[I] then
            begin
              LTmpScore := LTierScores[I];
              LTierScores[I] := LTierScores[J];
              LTierScores[J] := LTmpScore;
            end;
        for T := 0 to LTierCount - 1 do
        begin
          LTierNames := nil;
          LTierBreaks := nil;
          for I := 0 to AMotif.ExampleCount - 1 do
            if CanLink[I] and (Counts[I] > 0) and (LDonorScore[I] = LTierScores[T]) then
            begin
              K := Length(LTierNames);
              SetLength(LTierNames, K + 1);
              SetLength(LTierBreaks, K + 1);
              LTierNames[K] := Names[I];
              LTierBreaks[K] := 'break' + IntToStr(I);
            end;
          if Length(LTierNames) > 0 then
          begin
            G.SetAllowedValues(0, 0, 0, LTierNames);
            G.SetAllowedValues(1, 0, 0, LTierBreaks);
            if G.TrySolve(DefaultGraphSolveOptions, R) then
            begin
              LSolved := True;
              Break;
            end;
          end;
        end;
      end;
      if not LSolved then
      begin
        G.SetAllowedValues(0, 0, 0, LLinkedNames);
        G.SetAllowedValues(1, 0, 0, LLinkedBreaks);
        LSolved := G.TrySolve(DefaultGraphSolveOptions, R);
      end;
    end
    else if (AForbiddenExamplesMask <> 0) and (Length(LNonForbNames) > 0) then
    begin
      G.SetAllowedValues(0, 0, 0, LNonForbNames);
      G.SetAllowedValues(1, 0, 0, LNonForbOpts);
      LSolved := G.TrySolve(DefaultGraphSolveOptions, R);
    end
    else if (AForbiddenExamplesMask <> 0) then
    begin
      G.SetAllowedValues(0, 0, 0, Names);
      G.SetAllowedValues(1, 0, 0, ['through']);
      LSolved := G.TrySolve(DefaultGraphSolveOptions, R);
    end
    else
    begin
      G.SetAllowedValues(0, 0, 0, Names);
      G.SetAllowedValues(1, 0, 0, Options);
      LSolved := G.TrySolve(DefaultGraphSolveOptions, R);
    end;
    if not LSolved then
    begin
      if R.Status = gssBacktrackLimit then
        raise EAudio.Create('Motif reply reached its backtrack limit');
      raise EAudio.Create('Motif sources and backing choices conflict');
    end;
    LSource := StrToInt(Copy(G.Entry[0, 0, 0].Value, 7, 8));
    Result.SourceIndex := LSource;
    if G.Entry[1, 0, 0].Value = 'through' then Exit;
  finally
    G.Free;
  end;
  Plan := Default(THookPlan);
  Plan.Status := gnsSolved;
  Plan.Motif := AMotif;
  Plan.HeadExample := AMotif.Examples[LSource];
  Plan.Split := 16;
  Plan.PhraseEnd := 16;
  Plan.FollowContour := True;
  Plan.FollowPairs := AMode = rmExplore;
  Plan.BreakSteps := Runs[LSource];
  SelectContour(Plan);
  Plan.Contour.Known := Plan.Contour.Known * Plan.BreakSteps;
  ResolveLeadPairs(Plan, ASeed);
  if Plan.Status <> gnsSolved then raise EAudio.Create(Plan.Detail);
  Result.BreakSteps := Plan.BreakSteps;
  Result.PairEvidence := Plan.PairEvidence;
  Result.PairSteps := Plan.PairSteps;
  Result.Contour := Plan.Contour;
  Result.LinkOffered := CanLink[LSource];
  if not Result.LinkOffered then
  begin
    if AReplyIntent = mriRequireLinked then
      raise EAudio.Create('Required motif reply donor does not support a linked answer');
    if AMode = rmExplore then SolveReplyApproaches(AMotif, ASeed, Result);
    Exit;
  end;
  Result.Link := Plan.HeadExample.ReplyLink;
  case AReplyIntent of
    mriPreferLinked,
    mriRequireLinked:
      Result.Linked := True;
    mriForbidLinked,
    mriMuteBridge:
      Result.Linked := False;
  else
    Result.Linked := ChooseReplyReading(Result.Link.Span, Result.Link.Similarity1000,
      1000, 'local', 'linked', ASeed);
  end;
  if not Result.Linked then Exit;
  { One decision across both answers. Preserve every onset. Only the
    low drum voices are candidates for following low-band dynamics. }
  if AAllowKitContrast and (Plan.HeadExample.ReplyLowPercent in [1..50]) then
  begin
    Result.KitChoice := True;
    Result.KitVelocityPercent := 100;
    if ChooseReplyReading(2, 100 - Plan.HeadExample.ReplyLowPercent, 100,
      'keep', 'soften', ASeed xor $4B4954) then
      Result.KitVelocityPercent := Plan.HeadExample.ReplyLowPercent;
  end;
  Result.LeadRests := Rests[LSource];
  with Result.Link do
    for K := 0 to Span - 1 do
    begin
      I := First + K;
      J := Second + K;
      Include(Result.BreakSteps, J);
      Include(Result.Contour.Known, J);
      Result.Contour.Pitch[J] := Plan.Contour.Pitch[I];
      Result.Contour.Pairs[J] := Plan.Contour.Pairs[I];
      Exclude(Result.PairSteps, J);
      if I in Plan.PairSteps then Include(Result.PairSteps, J);
    end;
end;

procedure SolveLinkedReplySecondTail(const AMotif: TLearnedMotifItem;
  const ABank: TLearnedMotifBank; var AReply: TMotifReply; const ASeed: Cardinal);
type
  TTailCandidate = record
    Token, Kind: String;
    PitchDelta, AccentPct, GatePct, Weight: Integer;
  end;
var
  LFirstTail, LSecondTail, LP1, LP2, LDelta, LPct, LGate, E, M, LCandCount, K, LChosenIdx: Integer;
  LCands: array[0..7] of TTailCandidate;
  LEx: TMotifExample;
  LT1, LT2: TLeadTouches;
  LHold1, LHold2: Boolean;
  G: TGraph;
  R: TGraphSolveReport;
  LToks: TGraphValues;
  LVal: String;

  function HasCandidate(const AKind: String; const ADelta, AAccent, AGate: Integer): Boolean;
  var
    J: Integer;
  begin
    Result := False;
    for J := 0 to LCandCount - 1 do
      if (LCands[J].Kind = AKind) and (LCands[J].PitchDelta = ADelta) and
         (LCands[J].AccentPct = AAccent) and (LCands[J].GatePct = AGate) then
        Exit(True);
  end;

  procedure AddCandidate(const AKind: String; const ADelta, AAccent, AGate, AWeight: Integer);
  begin
    if (LCandCount > High(LCands)) or (AWeight <= 0) then Exit;
    if HasCandidate(AKind, ADelta, AAccent, AGate) then Exit;
    LCands[LCandCount].Token := AKind + '_' + IntToStr(LCandCount);
    LCands[LCandCount].Kind := AKind;
    LCands[LCandCount].PitchDelta := ADelta;
    LCands[LCandCount].AccentPct := AAccent;
    LCands[LCandCount].GatePct := AGate;
    LCands[LCandCount].Weight := AWeight;
    Inc(LCandCount);
  end;

  function FoldCadenceDelta(const ADiff: Integer): Integer;
  begin
    Result := ADiff;
    while Result > 7 do Dec(Result, 12);
    while Result < -7 do Inc(Result, 12);
  end;

  function LastTouchAccent(const AT: TLeadTouches): Integer;
  var
    J: Integer;
  begin
    Result := 0;
    for J := High(AT) downto 0 do
      if AT[J].AccentPercent > 0 then Exit(AT[J].AccentPercent);
  end;

begin
  AReply.SecondTailVaried := False;
  AReply.SecondTailKind := '';
  AReply.SecondTailPitchDelta := 0;
  AReply.SecondTailAccentPercent := 0;
  AReply.SecondTailGatePercent := 0;
  if (not AReply.Linked) or (AReply.Link.Span < 2) then Exit;
  if (AReply.SourceIndex < 0) or (AReply.SourceIndex >= AMotif.ExampleCount) then Exit;

  LFirstTail := AReply.Link.First + AReply.Link.Span - 1;
  LSecondTail := AReply.Link.Second + AReply.Link.Span - 1;
  if (LFirstTail < 0) or (LFirstTail > 15) or (LSecondTail < 0) or (LSecondTail > 15) then Exit;
  if not (LSecondTail in AReply.BreakSteps) or not (LSecondTail in AReply.Contour.Known) then Exit;

  LCandCount := 0;
  LEx := AMotif.Examples[AReply.SourceIndex];

  { 1. Measured interval contrast from the source example's own second reply,
       paired voice alternatives, destination sub-step motion, or sibling examples. }
  if (LFirstTail in LEx.Lead.Known) and (LSecondTail in LEx.Lead.Known) and
     (LEx.Lead.Pitch[LFirstTail] > 0) and (LEx.Lead.Pitch[LSecondTail] > 0) then
  begin
    LDelta := FoldCadenceDelta(Integer(LEx.Lead.Pitch[LSecondTail]) - Integer(LEx.Lead.Pitch[LFirstTail]));
    if (LDelta <> 0) and (Abs(LDelta) <= 7) then
      AddCandidate('interval', LDelta, 0, 0, 4);
  end;

  with AReply.Contour.Pairs[LFirstTail][0] do
    if (Upper > 0) and (Lower > 0) and (Upper <> Lower) then
    begin
      if (ResolveTo > 0) and (ResolveTo = Upper) then
        LDelta := FoldCadenceDelta(Integer(Lower) - Integer(Upper))
      else
        LDelta := FoldCadenceDelta(Integer(Upper) - Integer(Lower));
      if (LDelta <> 0) and (Abs(LDelta) <= 7) then
        AddCandidate('interval', LDelta, 0, 0, 3);
    end;

  if (AMotif.SubCount[LSecondTail] >= 2) and
     (AMotif.SubDelta1[LSecondTail] <> AMotif.SubDelta1[LFirstTail]) and
     (AMotif.SubDelta1[LSecondTail] <> 0) and (Abs(AMotif.SubDelta1[LSecondTail]) <= 7) then
    AddCandidate('interval', AMotif.SubDelta1[LSecondTail], 0, 0, 3);

  for E := 0 to AMotif.ExampleCount - 1 do
  begin
    if E = AReply.SourceIndex then Continue;
    if (LFirstTail in AMotif.Examples[E].Lead.Known) and
       (LSecondTail in AMotif.Examples[E].Lead.Known) and
       (AMotif.Examples[E].Lead.Pitch[LFirstTail] > 0) and
       (AMotif.Examples[E].Lead.Pitch[LSecondTail] > 0) then
    begin
      LDelta := FoldCadenceDelta(Integer(AMotif.Examples[E].Lead.Pitch[LSecondTail]) -
        Integer(AMotif.Examples[E].Lead.Pitch[LFirstTail]));
      if (LDelta <> 0) and (Abs(LDelta) <= 7) then
        AddCandidate('interval', LDelta, 0, 0, 2);
    end;
  end;

  for M := 0 to High(ABank.Motifs) do
    for E := 0 to ABank.Motifs[M].ExampleCount - 1 do
      if (LFirstTail in ABank.Motifs[M].Examples[E].Lead.Known) and
         (LSecondTail in ABank.Motifs[M].Examples[E].Lead.Known) and
         (ABank.Motifs[M].Examples[E].Lead.Pitch[LFirstTail] > 0) and
         (ABank.Motifs[M].Examples[E].Lead.Pitch[LSecondTail] > 0) then
      begin
        LDelta := FoldCadenceDelta(Integer(ABank.Motifs[M].Examples[E].Lead.Pitch[LSecondTail]) -
          Integer(ABank.Motifs[M].Examples[E].Lead.Pitch[LFirstTail]));
        if (LDelta <> 0) and (Abs(LDelta) <= 7) then
          AddCandidate('interval', LDelta, 0, 0, 2);
      end;

  { 2. Measured accent contrast between destination tail and source tail }
  if (AMotif.Accent[LFirstTail] > 0) and (AMotif.Accent[LSecondTail] > 0) and
     (Abs(AMotif.Accent[LSecondTail] - AMotif.Accent[LFirstTail]) >= 6) then
  begin
    LPct := Max(68, Min(124, Round(100.0 * AMotif.Accent[LSecondTail] / AMotif.Accent[LFirstTail])));
    if Abs(LPct - 100) >= 8 then
      AddCandidate('accent', 0, LPct, 0, 3);
  end;
  LT1 := ExampleTouches(AMotif, LEx, LFirstTail);
  LT2 := ExampleTouches(AMotif, LEx, LSecondTail);
  LP1 := LastTouchAccent(LT1);
  LP2 := LastTouchAccent(LT2);
  if (LP1 > 0) and (LP2 > 0) and (Abs(LP2 - LP1) >= 10) then
  begin
    LPct := Max(68, Min(124, Round(100.0 * LP2 / LP1)));
    if Abs(LPct - 100) >= 8 then
      AddCandidate('accent', 0, LPct, 0, 3);
  end;

  { 3. Measured length/articulation contrast between destination tail and source tail }
  LHold1 := (LFirstTail < 15) and (AMotif.Action[LFirstTail + 1] = lmsHold);
  LHold2 := (LSecondTail < 15) and (AMotif.Action[LSecondTail + 1] = lmsHold);
  if LHold1 <> LHold2 then
  begin
    if LHold2 then LGate := 100 else LGate := 62;
    AddCandidate('length', 0, 0, LGate, 3);
  end
  else if (AMotif.SubCount[LSecondTail] <> AMotif.SubCount[LFirstTail]) or
          ((AMotif.ExprFlags[LSecondTail] and CLgfStaccato) <> (AMotif.ExprFlags[LFirstTail] and CLgfStaccato)) then
  begin
    if ((AMotif.ExprFlags[LSecondTail] and CLgfStaccato) <> 0) or
       (AMotif.SubCount[LSecondTail] > AMotif.SubCount[LFirstTail]) then
      LGate := 64
    else
      LGate := 100;
    AddCandidate('length', 0, 0, LGate, 2);
  end;

  if LCandCount = 0 then Exit;

  { Solve the second-reply tail variation with a 1-cell WFC graph over the
    strictly learned alternatives. }
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer((ASeed xor $5441494C) and $7fffffff));
    G.Reshape(1, 1, 1);
    G.SetWrapAxes(False, False, False);
    SetLength(LToks, LCandCount);
    for K := 0 to LCandCount - 1 do
    begin
      LToks[K] := LCands[K].Token;
      G.AddValue(LCands[K].Token, LCands[K].Weight);
    end;
    G.SetAllowedValues(0, 0, 0, LToks);
    if not G.TrySolve(DefaultGraphSolveOptions, R) then Exit;
    LVal := G.Entry[0, 0, 0].Value;
  finally
    G.Free;
  end;

  LChosenIdx := -1;
  for K := 0 to LCandCount - 1 do
    if LCands[K].Token = LVal then
    begin
      LChosenIdx := K;
      Break;
    end;
  if LChosenIdx < 0 then Exit;

  AReply.SecondTailVaried := True;
  AReply.SecondTailKind := LCands[LChosenIdx].Kind;
  AReply.SecondTailPitchDelta := LCands[LChosenIdx].PitchDelta;
  AReply.SecondTailAccentPercent := LCands[LChosenIdx].AccentPct;
  AReply.SecondTailGatePercent := LCands[LChosenIdx].GatePct;

  if AReply.SecondTailKind = 'interval' then
  begin
    if LSecondTail in AReply.PairSteps then
    begin
      { Vary the final sounded pitch of the paired tail step while keeping
        Reply #1 and Reply #2's head completely intact. }
      if AReply.Contour.Pairs[LSecondTail][1].Lower > 0 then
      begin
        LP2 := Max(40, Min(88, Integer(AReply.Contour.Pairs[LSecondTail][1].Lower) + AReply.SecondTailPitchDelta));
        if LP2 = AReply.Contour.Pairs[LSecondTail][1].Lower then
          LP2 := Max(40, Min(88, Integer(AReply.Contour.Pairs[LSecondTail][1].Lower) - Sign(AReply.SecondTailPitchDelta)));
        AReply.Contour.Pairs[LSecondTail][1].Lower := LP2;
      end
      else if AReply.Contour.Pairs[LSecondTail][0].ResolveTo > 0 then
      begin
        LP2 := Max(40, Min(88, Integer(AReply.Contour.Pairs[LSecondTail][0].ResolveTo) + AReply.SecondTailPitchDelta));
        if LP2 = AReply.Contour.Pairs[LSecondTail][0].ResolveTo then
          LP2 := Max(40, Min(88, Integer(AReply.Contour.Pairs[LSecondTail][0].ResolveTo) - Sign(AReply.SecondTailPitchDelta)));
        AReply.Contour.Pairs[LSecondTail][0].ResolveTo := LP2;
      end
      else if (AReply.Contour.Pairs[LSecondTail][0].Lower > 0) and
              (AReply.Contour.Pairs[LSecondTail][0].Upper > AReply.Contour.Pairs[LSecondTail][0].Lower) then
      begin
        { Simultaneous paired dyad tail: vary the upper harmony voice while
          preserving the primary bass/anchor pitch of the linked reply. }
        LP1 := AReply.Contour.Pairs[LSecondTail][0].Lower;
        LP2 := Max(LP1 + 1, Min(LP1 + 12, Integer(AReply.Contour.Pairs[LSecondTail][0].Upper) + AReply.SecondTailPitchDelta));
        if LP2 = AReply.Contour.Pairs[LSecondTail][0].Upper then
          LP2 := Max(LP1 + 1, Min(LP1 + 12, Integer(AReply.Contour.Pairs[LSecondTail][0].Upper) - Sign(AReply.SecondTailPitchDelta)));
        AReply.Contour.Pairs[LSecondTail][0].Upper := LP2;
      end
      else
      begin
        LP2 := Max(40, Min(88, Integer(AReply.Contour.Pitch[LSecondTail]) + AReply.SecondTailPitchDelta));
        AReply.Contour.Pitch[LSecondTail] := LP2;
      end;
    end
    else if AMotif.SubCount[LFirstTail] <= 1 then
    begin
      LP2 := Max(40, Min(88, Integer(AReply.Contour.Pitch[LSecondTail]) + AReply.SecondTailPitchDelta));
      AReply.Contour.Pitch[LSecondTail] := LP2;
    end;
    { Sub-beat (SubCount >= 2, non-paired) final note delta is applied in ApplyMotifReply. }
  end;
end;

procedure ApplyMotifReply(const AMotif: TLearnedMotifItem; const AReply: TMotifReply;
  out APlan: THookPlan);
var
  I, J, K, LLastTouch: Integer;
begin
  APlan := Default(THookPlan);
  APlan.Motif := AMotif;
  APlan.Split := 16;
  APlan.PhraseEnd := 16;
  APlan.Contour := AReply.Contour;
  APlan.BreakSteps := AReply.BreakSteps;
  APlan.PairSteps := AReply.PairSteps;
  for I := 0 to 15 do
    if I in AReply.BreakSteps then
    begin
      APlan.Motif.SharedRiff[I] := Default(TSharedRiffStep);
      J := I;
      if AReply.Linked and (I >= AReply.Link.Second) and
        (I < AReply.Link.Second + AReply.Link.Span) then
      begin
        { Carry the selected figure, leaving the local accent intact. }
        J := I - AReply.Link.Second + AReply.Link.First;
        APlan.Motif.SubCount[I] := AMotif.SubCount[J];
        APlan.Motif.SubDelta1[I] := AMotif.SubDelta1[J];
        APlan.Motif.SubDelta2[I] := AMotif.SubDelta2[J];
        APlan.Motif.ExprFlags[I] := AMotif.ExprFlags[J];
      end;
      { Repeat the figure's inner attacks at the destination's base velocity. }
      if (AReply.SourceIndex >= 0) and (AReply.SourceIndex < AMotif.ExampleCount) then
        APlan.Motif.Touches[I] := ExampleTouches(AMotif, AMotif.Examples[AReply.SourceIndex], J)
      else
        APlan.Motif.Touches[I] := AMotif.Touches[J];
      if I in AReply.PairSteps then ApplyPairTiming(APlan, I);
      if AReply.Linked and AReply.SecondTailVaried and
         (I = AReply.Link.Second + AReply.Link.Span - 1) then
      begin
        if (AReply.SecondTailKind = 'interval') and (not (I in AReply.PairSteps)) then
        begin
          if APlan.Motif.SubCount[I] >= 3 then
            APlan.Motif.SubDelta2[I] := Max(-12, Min(12, APlan.Motif.SubDelta2[I] + AReply.SecondTailPitchDelta))
          else if APlan.Motif.SubCount[I] = 2 then
            APlan.Motif.SubDelta1[I] := Max(-12, Min(12, APlan.Motif.SubDelta1[I] + AReply.SecondTailPitchDelta));
        end
        else if (AReply.SecondTailKind = 'accent') and (AReply.SecondTailAccentPercent > 0) then
        begin
          APlan.Motif.Accent[I] := Max(40, Min(124,
            (APlan.Motif.Accent[I] * AReply.SecondTailAccentPercent + 50) div 100));
          LLastTouch := -1;
          for K := High(APlan.Motif.Touches[I]) downto 0 do
            if APlan.Motif.Touches[I][K].AccentPercent > 0 then
            begin
              LLastTouch := K;
              Break;
            end;
          if LLastTouch >= 0 then
            APlan.Motif.Touches[I][LLastTouch].AccentPercent := Max(45, Min(135,
              (APlan.Motif.Touches[I][LLastTouch].AccentPercent * AReply.SecondTailAccentPercent + 50) div 100));
        end
        else if (AReply.SecondTailKind = 'length') and (AReply.SecondTailGatePercent > 0) then
        begin
          if AReply.SecondTailGatePercent <= 75 then
            APlan.Motif.ExprFlags[I] := (APlan.Motif.ExprFlags[I] and not CLgfLegato) or CLgfStaccato
          else
            APlan.Motif.ExprFlags[I] := (APlan.Motif.ExprFlags[I] and not CLgfStaccato) or CLgfLegato;
        end;
      end;
    end;
end;

function Pitch(const AItem: TLearnedMotifItem; const I: Integer): Integer;
begin
  if (AItem.SharedRiff[I].Partners and RiffLead) <> 0 then
    Result := AItem.SharedRiff[I].Semitones
  else
    Result := AItem.RelSemitone[I];
end;

{ Compare in musical time. Ignore absolute key, accents and the trailing
  silence, so neither a transposition nor a shorter cut counts as new. }
function Differences(const A, B: TLearnedMotifItem; const AStop: Integer): Integer;
var
  I, LDelta, LShift: Integer;
  LFound: Boolean;
begin
  Result := 0;
  LFound := False;
  LShift := 0;
  for I := 0 to AStop - 1 do
    if A.Action[I] <> B.Action[I] then Inc(Result)
    else if A.Action[I] = lmsAttack then
    begin
      LDelta := Pitch(A, I) - Pitch(B, I);
      if not LFound then LShift := LDelta;
      LFound := True;
      if (LDelta <> LShift) or (A.SubCount[I] <> B.SubCount[I]) or
         (A.SubDelta1[I] <> B.SubDelta1[I]) or (A.SubDelta2[I] <> B.SubDelta2[I]) then
        Inc(Result);
    end;
end;

{ Compare a fragment in musical time. Neither another source window
  nor a change of key or octave alone earns a different answer. }
function SameHookAnswer(const ABank: TLearnedMotifBank; const A, B: THookAnswer;
  const ALength: Integer): Boolean;
var
  I, J, K, P, Q: Integer;
  L, R: ^TLearnedMotifItem;
begin
  Result := False;
  L := @ABank.Motifs[A.Slot];
  R := @ABank.Motifs[B.Slot];
  for I := 0 to ALength - 1 do
  begin
    J := A.Start + I;
    K := B.Start + I;
    if L^.Action[J] <> lmsAttack then Continue;
    P := L^.Examples[A.Example].Lead.Pitch[J] - A.FirstPitch;
    Q := R^.Examples[B.Example].Lead.Pitch[K] - B.FirstPitch;
    if ((P - Q) mod 12 <> 0) or (Max(1, L^.SubCount[J]) <> Max(1, R^.SubCount[K])) or
       ((L^.SubCount[J] >= 2) and ((L^.SubDelta1[J] - R^.SubDelta1[K]) mod 12 <> 0)) or
       ((L^.SubCount[J] = 3) and ((L^.SubDelta2[J] - R^.SubDelta2[K]) mod 12 <> 0)) then Exit;
  end;
  Result := True;
end;

{ Backed answers share rests, attack times and subdivisions. Compare
  consecutive measured pitches on those edges. Only movement which
  differs from the opening contributes to the preference. }
function AnswerMotion(const ABank: TLearnedMotifBank; const A, B: THookAnswer;
  const ALength: Integer): Integer;
var
  L, R: ^TLearnedMotifItem;
  I, J, K, P, Q, LPrev, RPrev: Integer;
  LFirst: Boolean;

  procedure AddPitch(const LPitch, RPitch: Integer);
  var
    LDelta, RDelta: Integer;
  begin
    if not LFirst then
    begin
      LDelta := LPitch - LPrev;
      RDelta := RPitch - RPrev;
      Inc(Result, Min(Abs(RDelta), Abs(RDelta - LDelta)));
    end;
    LFirst := False;
    LPrev := LPitch;
    RPrev := RPitch;
  end;

begin
  Result := 0;
  LFirst := True;
  L := @ABank.Motifs[A.Slot];
  R := @ABank.Motifs[B.Slot];
  for I := 0 to ALength - 1 do
  begin
    J := A.Start + I;
    K := B.Start + I;
    if L^.Action[J] <> lmsAttack then Continue;
    P := L^.Examples[A.Example].Lead.Pitch[J];
    Q := R^.Examples[B.Example].Lead.Pitch[K];
    AddPitch(P, Q);
    if L^.SubCount[J] >= 2 then AddPitch(P + L^.SubDelta1[J], Q + R^.SubDelta1[K]);
    if L^.SubCount[J] = 3 then AddPitch(P + L^.SubDelta2[J], Q + R^.SubDelta2[K]);
  end;
end;

procedure CollectHookAnswers(const ABank: TLearnedMotifBank; const AChoices: array of TCandidate;
  const ACount: Integer; const AExamples: array of Integer; var APlan: THookPlan);
var
  Original, Candidate: THookAnswer;
  I, J, N, LLength, LMost, LLeast: Integer;
  LBacked: Boolean;
  function Describe(const ASlot, AStart: Integer; out A: THookAnswer): Boolean;
  var
    S, K, P, LNotes: Integer;
    procedure IncludeNote(const APitch: Integer);
    begin
      A.LowPitch := Min(A.LowPitch, APitch);
      A.HighPitch := Max(A.HighPitch, APitch);
    end;
  begin
    Result := False;
    A := Default(THookAnswer);
    A.BackedReturn := LBacked;
    A.Slot := ASlot;
    A.Start := AStart;
    A.Example := AExamples[ASlot];
    A.LowPitch := 127;
    LNotes := 0;
    with ABank.Motifs[ASlot] do
    begin
      if (A.Example < 0) or (A.Example >= ExampleCount) then Exit;
      for S := APlan.Split to APlan.PhraseEnd - 1 do
      begin
        K := AStart + S - APlan.Split;
        if (Action[K] <> APlan.Motif.Action[S]) or (SubOffsetQ[K] <> APlan.Motif.SubOffsetQ[S]) then Exit;
        if Action[K] <> lmsAttack then Continue;
        if (S in APlan.PairSteps) or not (K in Examples[A.Example].Lead.Known) then Exit;
        if LBacked then
        begin
          { Keep the performed clock, including the number of subdivisions.
            A shared lead already belongs to the band's pitch decision. }
          if (Max(1, SubCount[K]) <> Max(1, APlan.Motif.SubCount[S])) or
             ((APlan.Motif.SharedRiff[S].Partners and RiffLead) <> 0) then Exit;
        end
        else if not (S in APlan.BreakSteps) or (SubOffsetQ[K] <> 0) then Exit;
        P := Examples[A.Example].Lead.Pitch[K];
        if LNotes = 0 then
        begin
          A.FirstStep := S;
          A.FirstPitch := P;
        end;
        Inc(LNotes);
        IncludeNote(P);
        if SubCount[K] >= 2 then IncludeNote(P + SubDelta1[K]);
        if SubCount[K] = 3 then IncludeNote(P + SubDelta2[K]);
      end;
    end;
    { Leave at least an octave of legal transpositions so every future
      bass root has a fit without clipping any individual attack. }
    Result := (LNotes >= 2) and (A.HighPitch - A.LowPitch <= 82 - 40 - 11);
  end;
begin
  { A selected exchange continues to use its exposed answer domain.
    Otherwise a musician can invite a second measured pitch path over
    the same backing. This never adds choices to the opening solve. }
  if not APlan.FollowContour then Exit;
  LBacked := not APlan.ExchangeSelected;
  if LBacked and (not (APlan.DevelopAnswer or APlan.AutomaticFigure) or
     APlan.InheritedLock) then Exit;
  if not Describe(APlan.Answer, APlan.AnswerStart, Original) then Exit;
  LLength := APlan.PhraseEnd - APlan.Split;
  for I := 0 to ACount - 1 do
    with AChoices[I] do
    begin
      if (Head <> APlan.Head) or (Split <> APlan.Split) or (Stop <> APlan.PhraseEnd) then Continue;
      if LBacked then
      begin
        if (APlan.BreakSteps <> []) and (Breaks <> APlan.BreakSteps) then Continue;
      end
      else if (Breaks <> APlan.BreakSteps) or not KeepsExchange then Continue;
      if not Describe(Answer, Start, Candidate) or
         SameHookAnswer(ABank, Original, Candidate, LLength) then Continue;
      Candidate.Weight := Weight;
      N := Length(APlan.Answers);
      J := 0;
      while (J < N) and not SameHookAnswer(ABank, Candidate, APlan.Answers[J], LLength) do Inc(J);
      if J = N then SetLength(APlan.Answers, N + 1)
      else if APlan.Answers[J].Weight >= Candidate.Weight then Continue;
      APlan.Answers[J] := Candidate;
    end;
  if not LBacked or (Length(APlan.Answers) = 0) then Exit;
  APlan.AutomaticAnswers := APlan.AutomaticFigure;
  LLeast := High(Integer);
  LMost := 0;
  for I := 0 to High(APlan.Answers) do
    with APlan.Answers[I] do
    begin
      PriorWeight := Weight;
      Motion := AnswerMotion(ABank, Original, APlan.Answers[I], LLength);
      LLeast := Min(LLeast, Motion);
      LMost := Max(LMost, Motion);
    end;
  { Retain every prior and at most double it. Equal motion does not
    change the draw, including a domain of repeated notes. }
  if LMost > LLeast then
    for I := 0 to High(APlan.Answers) do
      with APlan.Answers[I] do
        Weight := PriorWeight + (Int64(PriorWeight) * Motion) div LMost;
end;

function SolveHookAnswer(const APlan: THookPlan; const ASeed: Cardinal): THookAnswer;
var
  G: TGraph;
  R: TGraphSolveReport;
  Names: TGraphValues;
  I: Integer;
begin
  Result := Default(THookAnswer);
  if Length(APlan.Answers) = 0 then Exit;
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer(ASeed and $7fffffff));
    G.Reshape(1, 1, 1);
    SetLength(Names, Length(APlan.Answers));
    for I := 0 to High(Names) do
    begin
      Names[I] := 'a' + IntToStr(I);
      G.AddValue(Names[I], APlan.Answers[I].Weight);
    end;
    G.SetAllowedValues(0, 0, 0, Names);
    if not G.TrySolve(DefaultGraphSolveOptions, R) then
      raise EAudio.Create('WFC could not select a measured hook answer');
    I := StrToInt(Copy(G.Entry[0, 0, 0].Value, 2, 8));
    Result := APlan.Answers[I];
    Result.Choices := Length(Names);
  finally
    G.Free;
  end;
end;

function HookAnswerShift(const A: THookAnswer; const AAnchor, ALow, AHigh: Integer): Integer;
var
  LShift, LBest, LCost: Integer;
begin
  LShift := AAnchor - A.FirstPitch;
  while A.LowPitch + LShift >= 52 do Dec(LShift, 12);
  while A.LowPitch + LShift < 40 do Inc(LShift, 12);
  if A.HighPitch + LShift > 82 then raise EAudio.Create('Hook answer exceeds lead register');
  Result := LShift;
  LBest := High(Integer);
  while A.HighPitch + LShift <= 82 do
  begin
    LCost := Abs(A.LowPitch + A.HighPitch + 2 * LShift - ALow - AHigh);
    if LCost < LBest then
    begin
      LBest := LCost;
      Result := LShift;
    end;
    Inc(LShift, 12);
  end;
end;

type
  TBarFigure = record
    Steps: THookSteps;
    Anchors: THookSteps;
    First: Integer;
    Last: Integer;
    Attacks: Integer;
  end;

{ Look for the same rhythm and signed pitch intervals in both bars of
  one example. A repeated lead note by itself is ambiguous. Require
  movement and a joint bass and drum attack at the same place, with
  the same drum voice. Never join evidence across donors or gaps. }
function MeasureBarFigure(const AItem: TLearnedMotifItem;
  const AExample: TMotifExample): TBarFigure;
var
  LRun: TBarFigure;
  I, J, D, LShift, LMotion: Integer;
  LBoth: Word;
begin
  Result := Default(TBarFigure);
  if (AExample.Backing.SplitFrame = 0) or not ValidMotifBacking(AExample) then Exit;
  LRun := Default(TBarFigure);
  LShift := 0;
  LMotion := 0;
  for I := 0 to 7 do
  begin
    J := I + 8;
    LBoth := (1 shl I) or (1 shl J);
    if (AItem.Action[I] <> AItem.Action[J]) or
       ((AExample.Backing.Known and LBoth) <> LBoth) then
    begin
      LRun := Default(TBarFigure);
      Continue;
    end;
    if AItem.Action[I] <> lmsAttack then Continue;
    if not ((I in AExample.Lead.Known) and (J in AExample.Lead.Known)) then
    begin
      LRun := Default(TBarFigure);
      Continue;
    end;
    if (LRun.Attacks = 0) or
       (AExample.Lead.Pitch[J] - AExample.Lead.Pitch[I] <> LShift) then
    begin
      LRun := Default(TBarFigure);
      LRun.First := I;
      LShift := AExample.Lead.Pitch[J] - AExample.Lead.Pitch[I];
      LMotion := 0;
    end;
    LRun.Last := I;
    Inc(LRun.Attacks);
    Include(LRun.Steps, I);
    Include(LRun.Steps, J);
    if AExample.Lead.Pitch[I] <> AExample.Lead.Pitch[LRun.First] then Inc(LMotion);
    with AExample.Backing do
      if (BassAttack and LBoth) = LBoth then
        for D := 0 to High(Kit) do
          if (Kit[D] and LBoth) = LBoth then
          begin
            Include(LRun.Anchors, I);
            Include(LRun.Anchors, J);
            Break;
          end;
    if (LRun.Attacks >= 3) and (LMotion > 0) and (LRun.Anchors <> []) and
       (LRun.Attacks > Result.Attacks) then Result := LRun;
  end;
end;

{ Keep the repeated attack, hold and rest pattern on the eighth-note
  grid. A different answer can change pitches, pickups and subdivisions.
  A verbatim second bar or a simple transposition is not a new answer. }
function CarriesBarFigure(const AFigure: TBarFigure; const AHead, ALine: TLearnedMotifItem;
  const AChoice: TCandidate): Boolean;
var
  I, J, LShift: Integer;
begin
  Result := False;
  if (AFigure.Attacks = 0) or (AChoice.Split <= AFigure.First) or
     (AChoice.Split > AFigure.Last + 8) or (AChoice.Stop <= AFigure.Last + 8) then Exit;
  for I := AFigure.First to AFigure.Last do
    if (ALine.Action[I] <> AHead.Action[I]) or
       (ALine.Action[I + 8] <> AHead.Action[I]) then Exit;
  LShift := Pitch(ALine, AFigure.First + 8) - Pitch(ALine, AFigure.First);
  for I := 0 to 7 do
  begin
    J := I + 8;
    if ALine.Action[I] <> ALine.Action[J] then Exit(True);
    if ALine.Action[I] <> lmsAttack then Continue;
    if (Pitch(ALine, J) - Pitch(ALine, I) <> LShift) or
       (Max(1, ALine.SubCount[I]) <> Max(1, ALine.SubCount[J])) or
       (ALine.SubOffsetQ[I] <> ALine.SubOffsetQ[J]) or
       ((ALine.SubCount[I] >= 2) and (ALine.SubDelta1[I] <> ALine.SubDelta1[J])) or
       ((ALine.SubCount[I] >= 3) and (ALine.SubDelta2[I] <> ALine.SubDelta2[J])) then
      Exit(True);
  end;
end;

function SolveHook(const ABank: TLearnedMotifBank;
  const AGuide: TCompositionDirections; const ASeed: Cardinal;
  const AMatchPhraseBacking: Boolean): THookPlan;
var
  LFigures: array[0..MaximumLearnedMotifs - 1] of TBarFigure;
  G: TGraph;
  LOptions: TGraphNegotiationOptions;
  LReport: TGraphNegotiationReport;
  LLayouts: TWfcLatticeLayouts;
  LChoices: array of TCandidate;
  LNames, LTimes, LSupports: TGraphValues;
  LFocus: array of Boolean;
  LExamples: array of TMotifExample;
  C: TCandidate;
  M: TLearnedMotifItem;
  I, J, K, H, A, S, T, N, LCount, LEnd, LLatest, LMin, LMax: Integer;
  LHeadAttack, LAnswerAttack: Boolean;
  LMeasuredRepeat: Boolean;
  LMatch, LBestMatch, LWindowWeight, LMovingSteps: Integer;
  LGuide: TCompositionDirections;
  LOptional, LOfferBreaks: Boolean;
  LRunSteps: array[0..MaximumLearnedMotifs - 1] of THookSteps;
  LGroups, LExampleIndex: array[0..MaximumLearnedMotifs - 1] of Integer;
  LStrongest, LAttacks: Integer;

  function ObservedBreaks(const AChoice: TCandidate): THookSteps;
  var
    LStep, LSourceStep: Integer;
  begin
    Result := [];
    for LStep := 0 to AChoice.Stop - 1 do
    begin
      if M.Action[LStep] <> lmsAttack then Continue;
      if LStep < AChoice.Split then
      begin
        if LStep in LExamples[AChoice.Head].Lead.BackingBreaks then Include(Result, LStep);
      end
      else
      begin
        LSourceStep := AChoice.Start + LStep - AChoice.Split;
        if LSourceStep in LExamples[AChoice.Answer].Lead.BackingBreaks then Include(Result, LStep);
      end;
    end;
  end;
  function KeepsExchange(const AChoice: TCandidate): Boolean;
  var
    LRequired: THookSteps;
    LFirst, LLast, LStep: Integer;
  begin
    Result := False;
    if LGroups[AChoice.Head] < 2 then Exit;
    LRequired := LRunSteps[AChoice.Head];
    { Both fragments must supply a whole run. The answer can change
      notes and subdivisions, but must bring its own released backing
      at the observed places. No splice through a run. }
    if not (LRequired <= AChoice.Breaks) or
       ([AChoice.Split - 1, AChoice.Split] <= LRequired) then Exit;
    LFirst := 0;
    while not (LFirst in LRequired) do Inc(LFirst);
    LLast := 15;
    while not (LLast in LRequired) do Dec(LLast);
    if (LFirst >= AChoice.Split) or (LLast < AChoice.Split) then Exit;
    for LStep := LFirst to LLast do
      if LStep in LRequired then
      begin
        if M.SubOffsetQ[LStep] <> 0 then Exit;
      end
      else if LStep in AChoice.Breaks then Exit;
    Result := True;
  end;
begin
  Result := Default(THookPlan);
  LGuide := AGuide;
  Result.KeptCount := Length(ABank.Entrances);
  Result.RequireFigure := LGuide.RequireFigure;
  Result.DevelopAnswer := LGuide.DevelopAnswer;
  Result.AutomaticFigure := AMatchPhraseBacking and not LGuide.Enabled and
    not LGuide.RequireFigure and not LGuide.DevelopAnswer and (Result.KeptCount = 0) and
    ABank.Valid and (Length(ABank.Motifs) > 0);
  Result.Enabled := LGuide.Enabled or LGuide.RequireFigure or LGuide.DevelopAnswer or
    Result.AutomaticFigure or (Result.KeptCount > 0);
  if not Result.Enabled then Exit;
  Result.Status := gnsContradiction;
  if (LGuide.RequireFigure or LGuide.DevelopAnswer) and not LGuide.Enabled then
  begin
    Result.Detail := DirectionError(LGuide);
    Exit;
  end;
  LOptional := not LGuide.Enabled;
  if LOptional then LGuide := DefaultCompositionDirections;
  for I := 0 to High(ABank.Entrances) do
    if ABank.Entrances[I].Locked then
    begin
      if (AGuide.Enabled and not LGuide.WaitForGuitar) or
         ((LGuide.PhraseEndStep > 0) and (LGuide.PhraseEndStep <> ABank.Entrances[I].EndStep)) then
      begin
        Result.Detail := Format('Opening conflicts with the saved guitar and drum lock at step %d from take %s',
          [ABank.Entrances[I].EndStep, ABank.Entrances[I].JobId]);
        Exit;
      end;
      Result.InheritedLock := True;
      LOptional := False;
      LGuide.PhraseEndStep := ABank.Entrances[I].EndStep;
      LGuide.WaitForGuitar := True;
    end;
  Result.ReturnBar := LGuide.ReturnBar;
  Result.Detail := DirectionError(LGuide);
  if Result.Detail <> '' then Exit;
  LCount := Min(MaximumLearnedMotifs, Length(ABank.Motifs));
  if not ABank.Valid or (LCount = 0) then
  begin
    Result.Detail := 'Opening guitar needs learned attacks. Choose another passage or use automatic generation.';
    Exit;
  end;
  LLatest := 16;
  if LGuide.LatestEligibleStep > 0 then LLatest := LGuide.LatestEligibleStep;
  if LGuide.WaitForGuitar and (LGuide.PhraseEndStep > LLatest) then
  begin
    Result.Detail := Format('Opening guitar ends at step %d but drums must be eligible by step %d',
      [LGuide.PhraseEndStep, LLatest]);
    Exit;
  end;
  LStrongest := 0;
  LMeasuredRepeat := False;
  SetLength(LFocus, LCount);
  SetLength(LExamples, LCount);
  for I := 0 to LCount - 1 do
  begin
    LFocus[I] := SelectExample(ABank.Motifs[I], LGuide.GuitarFocus, LExamples[I], LExampleIndex[I]);
    if LFocus[I] then Inc(Result.FocusMatches);
    LGroups[I] := 0;
    LFigures[I] := Default(TBarFigure);
    if Result.AutomaticFigure or ((AMatchPhraseBacking or LGuide.RequireFigure) and LFocus[I]) then
    begin
      LFigures[I] := MeasureBarFigure(ABank.Motifs[I], LExamples[I]);
      if LFigures[I].Attacks > 0 then LMeasuredRepeat := True;
    end;
    if LFocus[I] and LGuide.FollowBreaks then
      LRunSteps[I] := ObservedRuns(ABank.Motifs[I], LExamples[I].Lead, [0..15], LAttacks, LGroups[I]);
  end;
  if Result.AutomaticFigure and not LMeasuredRepeat then Exit(Default(THookPlan));
  { An individual matching motif competes with all the other slots. Scale
    both halves by the size of that pool so the answer stays in focus too.
    Keep every legal candidate in the WFC domain. }
  Result.FocusFactor := 1;
  if Result.FocusMatches > 0 then
    Result.FocusFactor := Max(2, (2 * LCount) div Result.FocusMatches);
  { Finite beat-aligned fragments. Carry the entire gesture including
    expression, shared parts and subdivisions across each legal join. }
  LOfferBreaks := False;
  SetLength(LChoices, LCount * LCount * 7 * 8);
  N := 0;
  for H := 0 to LCount - 1 do
    for A := 0 to LCount - 1 do
      for S := 1 to 7 do
        for T := 0 to 7 do
        begin
          C.Head := H;
          C.Answer := A;
          C.Split := S * 2;
          C.Start := T * 2;
          if (H = A) and (S = T) then Continue;
          if (ABank.Motifs[A].Action[C.Start] = lmsHold) or
             (ABank.Motifs[H].Action[0] = lmsHold) then Continue;
          LEnd := Min(16, C.Split + 16 - C.Start);
          if LGuide.PhraseEndStep > 0 then
          begin
            if LEnd < LGuide.PhraseEndStep then Continue;
            LEnd := LGuide.PhraseEndStep;
          end;
          if LEnd <= C.Split then Continue;
          while (LEnd > C.Split) and
            (ABank.Motifs[A].Action[C.Start + LEnd - C.Split - 1] = lmsRest) do Dec(LEnd);
          if (LEnd <= C.Split) or ((LGuide.PhraseEndStep > 0) and
             (LEnd <> LGuide.PhraseEndStep)) then Continue;
          if LGuide.WaitForGuitar and (LEnd > LLatest) then Continue;
          C.Stop := LEnd;
          M := Assemble(ABank, C);
          C.Links := 0;
          LHeadAttack := False;
          LAnswerAttack := False;
          for I := 0 to LEnd - 1 do
            if M.Action[I] = lmsAttack then
            begin
              if I < C.Split then LHeadAttack := True else LAnswerAttack := True;
              if (M.SharedRiff[I].Partners and RiffLead) <> 0 then Inc(C.Links);
            end;
          if not (LHeadAttack and LAnswerAttack) then Continue;
          C.Differences := LEnd;
          for J := 0 to LCount - 1 do
          begin
            C.Differences := Min(C.Differences, Differences(M, ABank.Motifs[J], LEnd));
            if C.Differences < 2 then Break;
          end;
          if C.Differences < 2 then Continue;
          C.Weight := Max(1, Round(100 * Min(1.0, ABank.Motifs[H].Weight) *
            Min(1.0, ABank.Motifs[A].Weight)));
          { Match the focus's rhythm and articulation across the entire
            answer. A short token from the focus cannot stand in for it. }
          if Result.FocusMatches > 0 then
          begin
            LBestMatch := 0;
            for J := 0 to LCount - 1 do
              if LFocus[J] then
              begin
                LMatch := 0;
                for I := 0 to LEnd - 1 do
                  if M.Action[I] = ABank.Motifs[J].Action[I] then
                  begin
                    Inc(LMatch);
                    if (M.Action[I] = lmsAttack) and
                       (M.SubCount[I] = ABank.Motifs[J].SubCount[I]) then
                      Inc(LMatch, 2);
                  end;
                LBestMatch := Max(LBestMatch, LMatch);
              end;
            C.Weight := C.Weight * (1 + Sqr(LBestMatch div 4));
            if LFocus[H] then C.Weight := C.Weight * Result.FocusFactor;
            if LFocus[A] then C.Weight := C.Weight * Result.FocusFactor;
          end;
          if LGuide.PreferBassAccents then
            C.Weight := C.Weight + (C.Weight * C.Links * 3) div LEnd;
          for I := 0 to High(ABank.Entrances) do
            if ABank.Entrances[I].EndStep = C.Stop then
            begin
              C.Weight := C.Weight * 3;
              Break;
            end;
          C.Breaks := ObservedBreaks(C);
          C.BreakCount := 0;
          for I := 0 to C.Stop - 1 do
            if I in C.Breaks then Inc(C.BreakCount);
          { Project the hard requirement before sampling guitar and drum
            windows. Otherwise the last pass can exhaust its backtrack
            budget visiting openings that never had a supported break. }
          if LGuide.RequireBreaks and (C.BreakCount = 0) then Continue;
          C.KeepsFigure := CarriesBarFigure(LFigures[H], ABank.Motifs[H], M, C);
          { Apply mandatory relationships together, before optional
            exchange votes or ending counts see the candidate. }
          if LGuide.RequireFigure and not C.KeepsFigure then Continue;
          if LGuide.FollowBreaks and (C.BreakCount > 0) then LOfferBreaks := True;
          C.KeepsExchange := KeepsExchange(C);
          if C.KeepsExchange then
          begin
            Inc(Result.ExchangeCandidates);
            LStrongest := Max(LStrongest, LGroups[H]);
          end;
          Inc(Result.EndingCounts[C.Stop]);
          LChoices[N] := C;
          Inc(N);
        end;
  Result.CandidateCount := N;
  if N = 0 then
  begin
    if Result.AutomaticFigure then Exit(Default(THookPlan));
    if LOptional then Result.Enabled := False;
    if LGuide.RequireFigure then
    begin
      if Result.FocusMatches = 0 then
        Result.Detail := 'No learned phrase overlaps this focus. Choose a wider passage.'
      else if not LMeasuredRepeat then
        Result.Detail := 'No repeated two-bar rhythm with pitch movement and a common bass ' +
          'and drum accent was measured here. Try another passage.'
      else if LGuide.RequireBreaks then
        Result.Detail := 'No new answer fits the repeated rhythm, required break and opening limits.'
      else
        Result.Detail := 'The repeated rhythm has no new answer within these opening limits. ' +
          'Try another ending or widen the focus.';
    end
    else if LGuide.RequireBreaks then
      Result.Detail := 'No observed break under a lead attack fits this opening. Widen the focus or let WFC choose.'
    else
      Result.Detail := Format('No distinct guitar answer fits steps 0..%d and the drum window. Try a wider passage or unlock the end.', [LLatest]);
    Exit;
  end;
  { Offer a musical relationship once, regardless of how many splices
    happen to spell it. One vote per supported group against one free
    reading. Only project after checking novelty, locks and both clocks.
    Free retains every original option including playing through. }
  if Result.ExchangeCandidates > 0 then
  begin
    Result.ExchangeWeight := LStrongest;
    Result.ExchangeSelected := ChooseReplyReading(1, LStrongest, LStrongest + 1,
      'free', 'exchange', ASeed);
    if Result.ExchangeSelected then
    begin
      K := 0;
      for I := 0 to N - 1 do
        if LChoices[I].KeepsExchange then
        begin
          LChoices[K] := LChoices[I];
          Inc(K);
        end;
      N := K;
    end;
  end;
  { The existing exchange takes precedence. Offer only compatible
    figures, once per reading regardless of the number of splices.
    Each recurring interval gets one vote against a free reading. }
  for I := 0 to N - 1 do
    if LChoices[I].KeepsFigure then
    begin
      Inc(Result.FigureCandidates);
      Result.FigureWeight := Max(Result.FigureWeight, LFigures[LChoices[I].Head].Attacks - 1);
    end;
  if Result.FigureCandidates > 0 then
  begin
    if LGuide.RequireFigure then
      Result.FigureSelected := True
    else
      Result.FigureSelected := ChooseReplyReading(1, Result.FigureWeight,
        Result.FigureWeight + 1, 'free', 'figure', ASeed);
    if Result.FigureSelected and not LGuide.RequireFigure then
    begin
      K := 0;
      for I := 0 to N - 1 do
        if LChoices[I].KeepsFigure then
        begin
          LChoices[K] := LChoices[I];
          Inc(K);
        end;
      N := K;
    end;
  end;
  { An undirected opening can keep the ordinary arrangement. It must
    never manufacture a drum entrance or impose a time focus. }
  if Result.AutomaticFigure and not Result.FigureSelected then Exit(Default(THookPlan));
  { Project both domains before negotiation. The drum pass can leave
    additional space. Eligibility is never a compulsory drum strike. }
  LMin := 16;
  LMax := 0;
  for I := 0 to N - 1 do
  begin
    LMin := Min(LMin, LChoices[I].Stop);
    LMax := Max(LMax, LChoices[I].Stop);
  end;
  if not LGuide.WaitForGuitar then
  begin
    LMin := 0;
    if not LOptional or Result.AutomaticFigure then LMax := 0;
  end;
  G := TGraph.Create;
  try
    G.Seed := Max(1, Integer(ASeed and $7fffffff));
    G.CurrentPass := 'guitar';
    G.PassMode := gpmOverlay;
    G.SwitchToPass('drum_window');
    G.PassMode := gpmOverlay;
    if LOfferBreaks then
    begin
      G.SwitchToPass('backing');
      G.PassMode := gpmOverlay;
    end;
    SetLength(LLayouts, 2 + Ord(LOfferBreaks));
    LLayouts[0] := MakeWfcLatticeLayout(1, 1, 1, MakeWfcLatticeVector(0, 0, 0),
      MakeWfcLatticeVector(1, 1, 1), False);
    LLayouts[1] := LLayouts[0];
    if LOfferBreaks then LLayouts[2] := LLayouts[0];
    G.ConfigurePassLayouts(LLayouts);
    G.SwitchToPass('guitar');
    SetLength(LNames, N);
    for I := 0 to N - 1 do
    begin
      LNames[I] := 'g' + IntToStr(I);
      G.AddValue(LNames[I], LChoices[I].Weight);
    end;
    G.SetAllowedValues(0, 0, 0, LNames);
    G.SwitchToPass('drum_window');
    SetLength(LTimes, LMax - LMin + 1);
    K := 0;
    for J := LMin to LMax do
    begin
      SetLength(LSupports, N);
      T := 0;
      for I := 0 to N - 1 do
        if (J = 0) or (LChoices[I].Stop = J) then
        begin
          LSupports[T] := LNames[I];
          Inc(T);
        end;
      if T = 0 then Continue;
      Inc(Result.PairCount, T);
      SetLength(LSupports, T);
      LTimes[K] := 'd' + IntToStr(J);
      LWindowWeight := 1;
      if LOptional and (J > 0) then LWindowWeight := 3;
      G.AddValue(LTimes[K], LWindowWeight).RequireFromPassAt('guitar',
        MakeGraphOffset(0, 0, 0), LSupports);
      Inc(K);
    end;
    SetLength(LTimes, K);
    G.SetAllowedValues(0, 0, 0, LTimes);
    if LOfferBreaks then
    begin
      { A playing bass remains possible. The alternative is the exact set
        of measured replies carried by the chosen pair of fragments.
        Each additional supported attack reinforces that reading. }
      G.SwitchToPass('backing');
      LTimes := nil;
      if not LGuide.RequireBreaks and not Result.ExchangeSelected then
      begin
        SetLength(LTimes, 1);
        LTimes[0] := 'through';
        G.AddValue(LTimes[0], 1);
      end;
      for J := 1 to 16 do
      begin
        T := 0;
        SetLength(LSupports, N);
        for I := 0 to N - 1 do
          if LChoices[I].BreakCount = J then
          begin
            LSupports[T] := LNames[I];
            Inc(T);
          end;
        if T = 0 then Continue;
        SetLength(LSupports, T);
        K := Length(LTimes);
        SetLength(LTimes, K + 1);
        LTimes[K] := 'breaks' + IntToStr(J);
        G.AddValue(LTimes[K], J).RequireFromPassAt('guitar',
          MakeGraphOffset(0, 0, 0), LSupports);
      end;
      G.SetAllowedValues(0, 0, 0, LTimes);
    end;
    LOptions := DefaultGraphNegotiationOptions;
    LOptions.SolveOptions.MaxBacktracks := 256;
    LOptions.MaxPassBacktracks := 8;
    if not G.TrySolveNegotiated(LOptions, LReport) then
    begin
      Result.Status := LReport.Status;
      if Result.Status = gnsContradiction then
        Result.Detail := 'Opening guitar and drum windows conflict'
      else
        Result.Detail := 'Opening guitar and drum search reached its backtrack limit';
      Exit;
    end;
    Result.Status := gnsSolved;
    I := StrToInt(Copy(G.PassGraph[0].Entry[0, 0, 0].Value, 2, 8));
    C := LChoices[I];
    if Result.ExchangeSelected then
    begin
      Result.ExchangeGroups := LGroups[C.Head];
      Result.ExchangeSteps := LRunSteps[C.Head];
    end;
    if Result.FigureSelected then
    begin
      Result.FigureSteps := LFigures[C.Head].Steps;
      Result.FigureAnchors := LFigures[C.Head].Anchors;
    end;
    Result.KitEligible := StrToInt(Copy(G.PassGraph[1].Entry[0, 0, 0].Value, 2, 8));
    Result.Motif := Assemble(ABank, C);
    { For an explicitly directed guitar entrance, thin the strum in
      proportion to the observed moving line. Keep all parts audible. }
    Result.HarmonyVelocityPercent := 100;
    if AGuide.Enabled and AGuide.WaitForGuitar and (LFocus[C.Head] or LFocus[C.Answer]) then
    begin
      LMovingSteps := 0;
      for J := 0 to C.Stop - 1 do
        if (Result.Motif.ExprFlags[J] and CLgfMoving) <> 0 then Inc(LMovingSteps);
      Result.HarmonyVelocityPercent := 100 - Min(55, (100 * LMovingSteps) div C.Stop);
    end;
    Result.Head := C.Head;
    Result.Answer := C.Answer;
    Result.HeadExample := LExamples[C.Head];
    Result.AnswerExample := LExamples[C.Answer];
    Result.Split := C.Split;
    Result.AnswerStart := C.Start;
    Result.PhraseEnd := C.Stop;
    { Bind only the solved fragments. The preceding attack at the splice
      did not come from the answer, even if its interval happens to fit. }
    for I := 0 to C.Split - 1 do
      Result.Motif.Touches[I] := ExampleTouches(ABank.Motifs[C.Head], Result.HeadExample, I);
    for I := C.Split to C.Stop - 1 do
    begin
      J := C.Start + I - C.Split;
      Result.Motif.Touches[I] := ExampleTouches(ABank.Motifs[C.Answer], Result.AnswerExample, J);
    end;
    Result.Motif.ExprFlags[C.Split] := Result.Motif.ExprFlags[C.Split] and not CLgfJoinFirst;
    Result.FollowContour := LGuide.FollowContour;
    SelectContour(Result);
    Result.BassLinks := C.Links;
    Result.FollowBreaks := LGuide.FollowBreaks;
    Result.RequireBreaks := LGuide.RequireBreaks;
    Result.BreakEvidence := C.Breaks;
    if LOfferBreaks and (G.PassGraph[2].Entry[0, 0, 0].Value <> 'through') then
    begin
      Result.BreakSteps := C.Breaks;
      for I := 0 to 15 do
        if I in Result.BreakSteps then
        begin
          if (Result.Motif.SharedRiff[I].Partners and RiffLead) <> 0 then Dec(Result.BassLinks);
          Result.Motif.SharedRiff[I] := Default(TSharedRiffStep);
        end;
    end;
    Result.FollowPairs := LGuide.FollowPairs;
    ResolveLeadPairs(Result, ASeed);
    CollectHookAnswers(ABank, LChoices, N, LExampleIndex, Result);
    Result.ClosestDifferences := C.Differences;
  finally
    G.Free;
  end;
end;

function TryBuildMotifVariationStep(const AMotif: TLearnedMotifItem;
  const ASeed: Cardinal; const AReturnIndex: Integer;
  out AContourShift: Integer; out AEndingDelta: Integer;
  out AVarStep: Integer): Boolean;
var
  LAttacks: array[0..15] of Integer;
  LCount, I, LMinStep, LMaxStep, LSpan, LLastStep, LPrevStep: Integer;
  LHash: Cardinal;
begin
  Result := False;
  AContourShift := 0;
  AEndingDelta := 0;
  AVarStep := -1;
  LCount := 0;
  LMinStep := 127;
  LMaxStep := -127;
  for I := 0 to 15 do
    if AMotif.Action[I] = lmsAttack then
    begin
      LAttacks[LCount] := I;
      Inc(LCount);
      if AMotif.RelSemitone[I] < LMinStep then LMinStep := AMotif.RelSemitone[I];
      if AMotif.RelSemitone[I] > LMaxStep then LMaxStep := AMotif.RelSemitone[I];
    end;
  if LCount < 2 then Exit;
  LSpan := Max(2, LMaxStep - LMinStep);
  LLastStep := LAttacks[LCount - 1];
  LPrevStep := LAttacks[LCount - 2];
  LHash := (ASeed xor Cardinal(AReturnIndex * 2654435761)) and $7FFFFFFF;

  { Pick a non-zero scale-step ending inflection bounded by the motif's own
    measured interval span (2..5 semitones, preserving melodic identity while
    giving returning phrases an audible answer/cadence variation). }
  case LHash mod 4 of
    0: AEndingDelta := IfThen(AMotif.RelSemitone[LLastStep] >= AMotif.RelSemitone[LPrevStep], -2, 2);
    1: AEndingDelta := IfThen(AMotif.RelSemitone[LLastStep] > 0, -Min(4, LSpan), Min(3, LSpan));
    2: AEndingDelta := IfThen(AMotif.RelSemitone[LLastStep] <= 0, 2, -3);
  else
    AEndingDelta := IfThen((AReturnIndex mod 2) = 1, 2, -2);
  end;
  if AEndingDelta = 0 then AEndingDelta := 2;

  { Keep the head anchored while optionally lifting/settling the second half
    by a modest measured step when the motif has >= 4 attacks. }
  if (LCount >= 4) and (((LHash shr 3) mod 3) = 0) then
    AContourShift := IfThen(AEndingDelta > 0, 2, -2)
  else
    AContourShift := 0;

  AVarStep := LLastStep;
  Result := True;
end;

function TryComposeOriginalHookVariation(const AMotif: TLearnedMotifItem;
  const ASeed: Cardinal; out AContourShift: Integer;
  out AEndingDelta: Integer; out AVarStep: Integer;
  out AOrigin: String): Boolean;
const
  CCandShifts: array[0..5] of Integer = (2, -2, 3, -3, 0, 0);
  CCandEnds:   array[0..5] of Integer = (-2, 2, -3, 3, 2, -3);
var
  LSteps, LSrcPitches, LGenPitches: array of Integer;
  LCount, I, C, LCandIdx, LStep, LMinStep, LMaxStep, LSpan, LLastStep: Integer;
  LShift, LEnd, LBestShift, LBestEnd, LShiftIdx: Integer;
  LSrcTrace, LGenTrace: THookPhraseTrace;
  LComp: THookPairComparison;
  LBestScore: Double;
  LFoundShared, LFoundNonCopy: Boolean;
  LHash: Cardinal;
begin
  Result := False;
  AContourShift := 0;
  AEndingDelta := 0;
  AVarStep := -1;
  AOrigin := 'limited_vocabulary';

  LCount := 0;
  LMinStep := 127;
  LMaxStep := -127;
  for I := 0 to 15 do
    if AMotif.Action[I] = lmsAttack then
    begin
      Inc(LCount);
      if AMotif.RelSemitone[I] < LMinStep then LMinStep := AMotif.RelSemitone[I];
      if AMotif.RelSemitone[I] > LMaxStep then LMaxStep := AMotif.RelSemitone[I];
    end;
  if LCount < 2 then Exit;

  SetLength(LSteps, LCount);
  SetLength(LSrcPitches, LCount);
  SetLength(LGenPitches, LCount);
  C := 0;
  for I := 0 to 15 do
    if AMotif.Action[I] = lmsAttack then
    begin
      LSteps[C] := I;
      LSrcPitches[C] := 60 + AMotif.RelSemitone[I];
      Inc(C);
    end;
  LLastStep := LSteps[LCount - 1];
  LSpan := Max(2, Min(5, LMaxStep - LMinStep));
  LSrcTrace := BuildHookPhraseTrace(0, 0, 1, 16, LSteps, LSrcPitches, 'source_motif');

  { Deterministic seed rotation across candidate contour/ending inflections so
    different seeds explore distinct legal hooks while preserving the source's
    rhythmic grid and idiom. }
  LHash := (ASeed xor Cardinal($517CC1B7)) and $7FFFFFFF;
  LShiftIdx := Integer(LHash mod 6);
  LBestScore := -1.0;
  LBestShift := 0;
  LBestEnd := 0;
  LFoundShared := False;
  LFoundNonCopy := False;

  for C := 0 to 5 do
  begin
    LCandIdx := (LShiftIdx + C) mod 6;
    LShift := CCandShifts[LCandIdx];
    LEnd := CCandEnds[LCandIdx];
    { Keep contour shifts bounded by the motif's own measured interval span }
    if LShift > LSpan then LShift := LSpan
    else if LShift < -LSpan then LShift := -LSpan;
    if LEnd > LSpan then LEnd := LSpan
    else if LEnd < -LSpan then LEnd := -LSpan;
    { When all attacks sit before step 8, a step>=8 contour shift would have no
      effect; apply the ending inflection directly instead. }
    if (LSteps[LCount - 1] < 8) then LShift := 0;

    for I := 0 to LCount - 1 do
    begin
      LStep := LSteps[I];
      LGenPitches[I] := LSrcPitches[I];
      if (LStep >= 8) and (LShift <> 0) then
        Inc(LGenPitches[I], LShift);
      if (LStep = LLastStep) and (LEnd <> 0) then
        Inc(LGenPitches[I], LEnd);
    end;
    LGenTrace := BuildHookPhraseTrace(0, 0, 1, 16, LSteps, LGenPitches, 'performed_lead');
    LComp := CompareHookPhrases(LSrcTrace, LGenTrace, 0, 0);

    if (not LComp.IsExactCopy) and (LComp.Kind = hckSharedMotion) then
    begin
      if (not LFoundShared) or (LComp.KinshipScore01 > LBestScore + 0.02) then
      begin
        LFoundShared := True;
        LFoundNonCopy := True;
        LBestScore := LComp.KinshipScore01;
        LBestShift := LShift;
        LBestEnd := LEnd;
      end;
    end
    else if (not LFoundShared) and (not LComp.IsExactCopy) then
    begin
      if (not LFoundNonCopy) or (LComp.KinshipScore01 > LBestScore) then
      begin
        LFoundNonCopy := True;
        LBestScore := LComp.KinshipScore01;
        LBestShift := LShift;
        LBestEnd := LEnd;
      end;
    end;
  end;

  if LFoundNonCopy then
  begin
    AContourShift := LBestShift;
    AEndingDelta := LBestEnd;
    AVarStep := LLastStep;
    AOrigin := 'composed_from_style';
    Result := True;
  end
  else
  begin
    { Motif has too few distinct intervals (e.g., 2-note figure where any turn
      still classifies as an exact/unrelated edge); fall back honestly to
      TryBuildMotifVariationStep while keeping origin honest as limited_vocabulary. }
    if TryBuildMotifVariationStep(AMotif, ASeed, 0, AContourShift, AEndingDelta, AVarStep) then
      Result := True;
  end;
end;

end.
