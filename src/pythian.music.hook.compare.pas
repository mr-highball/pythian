(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.hook.compare;

{$mode delphi}{$H+}

interface

type
  THookIntArray = array of Integer;
  THookContourArray = array of ShortInt;

  { Normalized single-voice melodic phrase trace for traceable kinship vs
    exact-copy comparison (intervals, rhythm grid, pitch contour and phrase
    boundaries). Portable and WFC-free for native, Studio and pas2js use. }
  THookPhraseTrace = record
    PhraseIndex: Integer;
    BarStart: Integer;
    BarEnd: Integer;
    GridSteps: Integer;      // e.g. 16 for a 2-bar eighth-note grid
    Steps: THookIntArray;    // attack step positions within [0..GridSteps-1]
    Pitches: THookIntArray;  // MIDI pitches aligned 1:1 with Steps
    Intervals: THookIntArray;
    Contours: THookContourArray; // -1 descending, 0 repeated, +1 ascending
    StartOffset: Integer;    // first attack step (-1 if silent)
    EndOffset: Integer;      // last attack step (-1 if silent)
    Origin: String;          // 'source_motif' | 'performed_lead' | 'operator'
  end;
  THookPhraseTraces = array of THookPhraseTrace;

  THookComparisonKind = (
    hckUnrelated,
    hckSharedMotion,
    hckTransposedCopy,
    hckOctaveCopy,
    hckExactCopy
  );

  THookPairComparison = record
    SourceIndex: Integer;
    GeneratedIndex: Integer;
    GeneratedBarStart: Integer;
    GeneratedBarEnd: Integer;
    SourceAttackCount: Integer;
    GeneratedAttackCount: Integer;
    IntervalSimilarity01: Double;
    RhythmSimilarity01: Double;
    ContourSimilarity01: Double;
    BoundarySimilarity01: Double;
    ExactPitchMatch01: Double;
    KinshipScore01: Double;
    TranspositionSemitones: Integer;
    IsExactCopy: Boolean;
    Kind: THookComparisonKind;
    Summary: String;
  end;
  THookPairComparisons = array of THookPairComparison;

  THookReturnConstraint = record
    PhraseIndex: Integer;
    StartBar: Integer;
    EndBar: Integer;
    SectionToken: String;
    RoleToken: String;
    MotifSlot: Integer;
    IsAutomatic: Boolean;
    IsRequested: Boolean;
    HasNonReturnPin: Boolean;
    Returned: Boolean;
    Varied: Boolean;
    ConstraintSource: String;
    ConstraintReason: String;
    SmallestDomainChange: String;
    VerifiedByReplay: Boolean;
  end;
  THookReturnConstraints = array of THookReturnConstraint;

  THookKinshipReport = record
    SourceMotifCount: Integer;
    GeneratedPhraseCount: Integer;
    BestKinshipScore01: Double;
    MeanKinshipScore01: Double;
    BestPhraseIndex: Integer;
    BestPhraseBarStart: Integer;
    BestPhraseBarEnd: Integer;
    BestSourceMotifIndex: Integer;
    CoverageRatio01: Double;
    SharedMotionCount: Integer;
    ExactCopyCount: Integer;
    OctaveCopyCount: Integer;
    TransposedCopyCount: Integer;
    UnrelatedCount: Integer;
    Comparisons: THookPairComparisons;
  end;

function HookComparisonKindName(const AKind: THookComparisonKind): String;

function BuildHookPhraseTrace(const APhraseIndex, ABarStart, ABarEnd,
  AGridSteps: Integer; const ASteps, APitches: array of Integer;
  const AOrigin: String = ''): THookPhraseTrace;

function CompareHookPhrases(const ASource, AGenerated: THookPhraseTrace;
  const ASourceIndex, AGeneratedIndex: Integer): THookPairComparison;

function EvaluateHookKinshipBatch(const ASources,
  AGenerated: THookPhraseTraces): THookKinshipReport;

function BuildHookReturnConstraint(const APhraseIndex, AStartBar, AEndBar,
  AMotifSlot, APrimaryHookSlot: Integer; const ASectionToken, ARoleToken,
  ADensityToken, ACadenceToken: String; const AIsHookReturn, AIsRequested,
  AHasVariation: Boolean; const AHasNonReturnPin: Boolean = False): THookReturnConstraint;

implementation

uses
  SysUtils,
  Math;

function Clamp01(const AVal: Double): Double;
begin
  if AVal < 0.0 then Result := 0.0
  else if AVal > 1.0 then Result := 1.0
  else Result := AVal;
end;

function SignDir(const ADiff: Integer): ShortInt;
begin
  if ADiff > 0 then Result := 1
  else if ADiff < 0 then Result := -1
  else Result := 0;
end;

function HookComparisonKindName(const AKind: THookComparisonKind): String;
begin
  case AKind of
    hckExactCopy:      Result := 'exact_copy';
    hckOctaveCopy:     Result := 'octave_copy';
    hckTransposedCopy: Result := 'transposed_copy';
    hckSharedMotion:   Result := 'shared_motion';
  else
    Result := 'unrelated';
  end;
end;

function BuildHookPhraseTrace(const APhraseIndex, ABarStart, ABarEnd,
  AGridSteps: Integer; const ASteps, APitches: array of Integer;
  const AOrigin: String): THookPhraseTrace;
var
  LCount, I, LGrid, LS: Integer;
begin
  Result := Default(THookPhraseTrace);
  Result.PhraseIndex := APhraseIndex;
  Result.BarStart := ABarStart;
  Result.BarEnd := ABarEnd;
  LGrid := AGridSteps;
  if LGrid <= 0 then LGrid := 16;
  Result.GridSteps := LGrid;
  Result.Origin := AOrigin;
  Result.StartOffset := -1;
  Result.EndOffset := -1;

  LCount := Length(ASteps);
  if Length(APitches) < LCount then LCount := Length(APitches);
  if LCount <= 0 then Exit;

  SetLength(Result.Steps, LCount);
  SetLength(Result.Pitches, LCount);
  for I := 0 to LCount - 1 do
  begin
    LS := ASteps[I];
    if LS < 0 then LS := 0
    else if LS >= LGrid then LS := LGrid - 1;
    Result.Steps[I] := LS;
    Result.Pitches[I] := APitches[I];
  end;
  Result.StartOffset := Result.Steps[0];
  Result.EndOffset := Result.Steps[LCount - 1];

  if LCount >= 2 then
  begin
    SetLength(Result.Intervals, LCount - 1);
    SetLength(Result.Contours, LCount - 1);
    for I := 0 to LCount - 2 do
    begin
      Result.Intervals[I] := Result.Pitches[I + 1] - Result.Pitches[I];
      Result.Contours[I] := SignDir(Result.Intervals[I]);
    end;
  end;
end;

function LcsIntervalScore(const AA, AB: THookIntArray; const ATol: Integer): Double;
var
  LA, LB, I, J, LMatch: Integer;
  LPrev, LCur: THookIntArray;
begin
  LA := Length(AA);
  LB := Length(AB);
  if (LA = 0) and (LB = 0) then Exit(1.0);
  if (LA = 0) or (LB = 0) then Exit(0.0);
  SetLength(LPrev, LB + 1);
  SetLength(LCur, LB + 1);
  for J := 0 to LB do LPrev[J] := 0;
  for I := 1 to LA do
  begin
    LCur[0] := 0;
    for J := 1 to LB do
    begin
      if Abs(AA[I - 1] - AB[J - 1]) <= ATol then
        LCur[J] := LPrev[J - 1] + 1
      else if LPrev[J] >= LCur[J - 1] then
        LCur[J] := LPrev[J]
      else
        LCur[J] := LCur[J - 1];
    end;
    for J := 0 to LB do LPrev[J] := LCur[J];
  end;
  LMatch := LPrev[LB];
  Result := Clamp01((2.0 * LMatch) / (1.0 * (LA + LB)));
end;

function LcsContourScore(const AA, AB: THookContourArray): Double;
var
  LA, LB, I, J, LMatch: Integer;
  LPrev, LCur: THookIntArray;
begin
  LA := Length(AA);
  LB := Length(AB);
  if (LA = 0) and (LB = 0) then Exit(1.0);
  if (LA = 0) or (LB = 0) then Exit(0.0);
  SetLength(LPrev, LB + 1);
  SetLength(LCur, LB + 1);
  for J := 0 to LB do LPrev[J] := 0;
  for I := 1 to LA do
  begin
    LCur[0] := 0;
    for J := 1 to LB do
    begin
      if AA[I - 1] = AB[J - 1] then
        LCur[J] := LPrev[J - 1] + 1
      else if LPrev[J] >= LCur[J - 1] then
        LCur[J] := LPrev[J]
      else
        LCur[J] := LCur[J - 1];
    end;
    for J := 0 to LB do LPrev[J] := LCur[J];
  end;
  LMatch := LPrev[LB];
  Result := Clamp01((2.0 * LMatch) / (1.0 * (LA + LB)));
end;

function ComputeRhythmScore(const ASource, AGenerated: THookPhraseTrace;
  out AExactStepRatio: Double): Double;
var
  LSrcGrid, LGenGrid: array of Boolean;
  LGrid, I, LExactInter, LNearInter, LUnion, LPos: Integer;
begin
  AExactStepRatio := 0.0;
  if (Length(ASource.Steps) = 0) or (Length(AGenerated.Steps) = 0) then Exit(0.0);
  LGrid := Max(ASource.GridSteps, AGenerated.GridSteps);
  if LGrid <= 0 then LGrid := 16;
  SetLength(LSrcGrid, LGrid);
  SetLength(LGenGrid, LGrid);
  for I := 0 to LGrid - 1 do
  begin
    LSrcGrid[I] := False;
    LGenGrid[I] := False;
  end;
  for I := 0 to High(ASource.Steps) do
  begin
    LPos := Round(((1.0 * ASource.Steps[I]) / (1.0 * Max(1, ASource.GridSteps))) * (1.0 * LGrid));
    if LPos < 0 then LPos := 0 else if LPos >= LGrid then LPos := LGrid - 1;
    LSrcGrid[LPos] := True;
  end;
  for I := 0 to High(AGenerated.Steps) do
  begin
    LPos := Round(((1.0 * AGenerated.Steps[I]) / (1.0 * Max(1, AGenerated.GridSteps))) * (1.0 * LGrid));
    if LPos < 0 then LPos := 0 else if LPos >= LGrid then LPos := LGrid - 1;
    LGenGrid[LPos] := True;
  end;

  LExactInter := 0;
  LNearInter := 0;
  LUnion := 0;
  for I := 0 to LGrid - 1 do
  begin
    if LSrcGrid[I] or LGenGrid[I] then Inc(LUnion);
    if LSrcGrid[I] and LGenGrid[I] then
    begin
      Inc(LExactInter);
      Inc(LNearInter);
    end
    else if LGenGrid[I] and
            (((I > 0) and LSrcGrid[I - 1]) or ((I + 1 < LGrid) and LSrcGrid[I + 1])) then
      Inc(LNearInter);
  end;
  if LUnion <= 0 then Exit(0.0);
  AExactStepRatio := Clamp01((1.0 * LExactInter) / (1.0 * LUnion));
  Result := Clamp01((0.70 * LExactInter + 0.30 * LNearInter) / (1.0 * LUnion));
end;

function ComputeExactPitchAndIntervalMatch(const ASource, AGenerated: THookPhraseTrace;
  out AExactPitchClass01, AExactInterval01: Double;
  out AUniformShift: Boolean; out AShiftSemitones: Integer): Boolean;
var
  LS, LG, LMin, I, LPcMatches, LIntMatches, LFirstShift: Integer;
begin
  AExactPitchClass01 := 0.0;
  AExactInterval01 := 0.0;
  AUniformShift := False;
  AShiftSemitones := 0;
  Result := False;
  LS := Length(ASource.Pitches);
  LG := Length(AGenerated.Pitches);
  if (LS = 0) or (LG = 0) then Exit;
  LMin := Min(LS, LG);

  LPcMatches := 0;
  LFirstShift := AGenerated.Pitches[0] - ASource.Pitches[0];
  AUniformShift := (LS = LG) and (LS >= 3);
  AShiftSemitones := LFirstShift;
  for I := 0 to LMin - 1 do
  begin
    if ((ASource.Pitches[I] mod 12 + 12) mod 12) = ((AGenerated.Pitches[I] mod 12 + 12) mod 12) then
      Inc(LPcMatches);
    if (AGenerated.Pitches[I] - ASource.Pitches[I]) <> LFirstShift then
      AUniformShift := False;
  end;
  AExactPitchClass01 := Clamp01((1.0 * LPcMatches) / (1.0 * Max(LS, LG)));

  if (Length(ASource.Intervals) > 0) and (Length(AGenerated.Intervals) > 0) then
  begin
    LIntMatches := 0;
    for I := 0 to Min(High(ASource.Intervals), High(AGenerated.Intervals)) do
      if ASource.Intervals[I] = AGenerated.Intervals[I] then
        Inc(LIntMatches);
    AExactInterval01 := Clamp01((1.0 * LIntMatches) /
      (1.0 * Max(Length(ASource.Intervals), Length(AGenerated.Intervals))));
  end
  else if (LS = 1) and (LG = 1) then
    AExactInterval01 := 1.0;

  Result := (LS >= 3) and (LG >= 3) and (LS = LG) and
    (AExactInterval01 >= 0.92) and (AUniformShift or (AExactPitchClass01 >= 0.92));
end;

function CompareHookPhrases(const ASource, AGenerated: THookPhraseTrace;
  const ASourceIndex, AGeneratedIndex: Integer): THookPairComparison;
var
  LExactStep01, LExactPc01, LExactInt01, LIntExact, LIntTol: Double;
  LSrcStartFrac, LGenStartFrac, LSrcEndFrac, LGenEndFrac, LStartDiff, LEndDiff: Double;
  LPitchCopy, LUniformShift: Boolean;
  LShiftSemi: Integer;
begin
  Result := Default(THookPairComparison);
  Result.SourceIndex := ASourceIndex;
  Result.GeneratedIndex := AGeneratedIndex;
  Result.GeneratedBarStart := AGenerated.BarStart;
  Result.GeneratedBarEnd := AGenerated.BarEnd;
  Result.SourceAttackCount := Length(ASource.Pitches);
  Result.GeneratedAttackCount := Length(AGenerated.Pitches);

  if (Result.SourceAttackCount = 0) or (Result.GeneratedAttackCount = 0) then
  begin
    Result.Kind := hckUnrelated;
    Result.Summary := 'Silent or empty phrase.';
    Exit;
  end;

  LIntExact := LcsIntervalScore(ASource.Intervals, AGenerated.Intervals, 0);
  LIntTol := LcsIntervalScore(ASource.Intervals, AGenerated.Intervals, 1);
  Result.IntervalSimilarity01 := Clamp01(0.60 * LIntExact + 0.40 * LIntTol);
  Result.RhythmSimilarity01 := ComputeRhythmScore(ASource, AGenerated, LExactStep01);
  Result.ContourSimilarity01 := LcsContourScore(ASource.Contours, AGenerated.Contours);

  LSrcStartFrac := (1.0 * Max(0, ASource.StartOffset)) / (1.0 * Max(1, ASource.GridSteps));
  LGenStartFrac := (1.0 * Max(0, AGenerated.StartOffset)) / (1.0 * Max(1, AGenerated.GridSteps));
  LSrcEndFrac := (1.0 * Max(0, ASource.EndOffset)) / (1.0 * Max(1, ASource.GridSteps));
  LGenEndFrac := (1.0 * Max(0, AGenerated.EndOffset)) / (1.0 * Max(1, AGenerated.GridSteps));
  LStartDiff := Abs(LSrcStartFrac - LGenStartFrac);
  LEndDiff := Abs(LSrcEndFrac - LGenEndFrac);
  Result.BoundarySimilarity01 := Clamp01(1.0 - 0.5 * (LStartDiff + LEndDiff));

  LPitchCopy := ComputeExactPitchAndIntervalMatch(ASource, AGenerated, LExactPc01, LExactInt01,
    LUniformShift, LShiftSemi);
  Result.ExactPitchMatch01 := LExactPc01;
  Result.TranspositionSemitones := LShiftSemi;

  Result.KinshipScore01 := Clamp01(
    0.35 * Result.IntervalSimilarity01 +
    0.30 * Result.RhythmSimilarity01 +
    0.25 * Result.ContourSimilarity01 +
    0.10 * Result.BoundarySimilarity01);

  { Separate verbatim unison copies, octave copies, and transposed exact copies
    from genuine shared-motion variation. }
  if LPitchCopy and (LExactStep01 >= 0.90) then
  begin
    Result.IsExactCopy := True;
    if LUniformShift and (LShiftSemi = 0) then
    begin
      Result.Kind := hckExactCopy;
      Result.Summary := 'Exact unison copy flagged (0-semitone pitch, interval, and step match).';
    end
    else if (LUniformShift and ((LShiftSemi mod 12) = 0)) or ((not LUniformShift) and (LExactPc01 >= 0.92)) then
    begin
      Result.Kind := hckOctaveCopy;
      Result.Summary := Format('Octave-shifted exact copy flagged (%+d semitones; pitch-class, interval, and step match).',
        [LShiftSemi]);
    end
    else
    begin
      Result.Kind := hckTransposedCopy;
      Result.Summary := Format('Transposed exact copy flagged (%+d semitones; exact interval and step match).',
        [LShiftSemi]);
    end;
  end
  else if (Result.GeneratedAttackCount >= 2) and (Result.KinshipScore01 >= 0.45) then
  begin
    Result.IsExactCopy := False;
    Result.Kind := hckSharedMotion;
    Result.Summary := 'Shared melodic/rhythmic motion without exact note copying.';
  end
  else
  begin
    Result.IsExactCopy := False;
    Result.Kind := hckUnrelated;
    Result.Summary := 'Distinct/original contour with low overlap to source motif.';
  end;
end;

function EvaluateHookKinshipBatch(const ASources,
  AGenerated: THookPhraseTraces): THookKinshipReport;
var
  G, S, LOrigSrcIdx, LBestRank, LCandRank: Integer;
  LCand, LBest: THookPairComparison;
  LSum: Double;

  function CopySeverityRank(const AKind: THookComparisonKind): Integer;
  begin
    case AKind of
      hckExactCopy:      Result := 3;
      hckOctaveCopy:     Result := 2;
      hckTransposedCopy: Result := 1;
    else
      Result := 0;
    end;
  end;
begin
  Result := Default(THookKinshipReport);
  Result.BestPhraseIndex := -1;
  Result.BestPhraseBarStart := -1;
  Result.BestPhraseBarEnd := -1;
  Result.BestSourceMotifIndex := -1;
  Result.SourceMotifCount := Length(ASources);
  Result.GeneratedPhraseCount := Length(AGenerated);
  if (Result.SourceMotifCount = 0) or (Result.GeneratedPhraseCount = 0) then Exit;

  SetLength(Result.Comparisons, Result.GeneratedPhraseCount);
  LSum := 0.0;
  for G := 0 to High(AGenerated) do
  begin
    LBest := Default(THookPairComparison);
    LBest.SourceIndex := -1;
    LBest.GeneratedIndex := G;
    LBest.GeneratedBarStart := AGenerated[G].BarStart;
    LBest.GeneratedBarEnd := AGenerated[G].BarEnd;
    LBest.GeneratedAttackCount := Length(AGenerated[G].Pitches);
    LBest.Kind := hckUnrelated;
    LBest.KinshipScore01 := -1.0;

    for S := 0 to High(ASources) do
    begin
      if ASources[S].PhraseIndex >= 0 then LOrigSrcIdx := ASources[S].PhraseIndex
      else LOrigSrcIdx := S;
      LCand := CompareHookPhrases(ASources[S], AGenerated[G], LOrigSrcIdx, G);
      LBestRank := CopySeverityRank(LBest.Kind);
      LCandRank := CopySeverityRank(LCand.Kind);
      if (LCandRank > LBestRank) or
         ((LCandRank = LBestRank) and (LCand.KinshipScore01 > LBest.KinshipScore01)) then
        LBest := LCand;
    end;
    if LBest.KinshipScore01 < 0.0 then LBest.KinshipScore01 := 0.0;
    Result.Comparisons[G] := LBest;
    LSum := LSum + LBest.KinshipScore01;
    if (Result.BestPhraseIndex < 0) or (LBest.KinshipScore01 > Result.BestKinshipScore01) then
    begin
      Result.BestKinshipScore01 := LBest.KinshipScore01;
      Result.BestPhraseIndex := G;
      Result.BestPhraseBarStart := LBest.GeneratedBarStart;
      Result.BestPhraseBarEnd := LBest.GeneratedBarEnd;
      Result.BestSourceMotifIndex := LBest.SourceIndex;
    end;
    case LBest.Kind of
      hckExactCopy:      Inc(Result.ExactCopyCount);
      hckOctaveCopy:     Inc(Result.OctaveCopyCount);
      hckTransposedCopy: Inc(Result.TransposedCopyCount);
      hckSharedMotion:   Inc(Result.SharedMotionCount);
    else
      Inc(Result.UnrelatedCount);
    end;
  end;
  Result.MeanKinshipScore01 := LSum / (1.0 * Result.GeneratedPhraseCount);
  Result.CoverageRatio01 := Clamp01(
    (1.0 * (Result.SharedMotionCount + Result.ExactCopyCount +
            Result.OctaveCopyCount + Result.TransposedCopyCount)) /
    (1.0 * Result.GeneratedPhraseCount));
end;

function BuildHookReturnConstraint(const APhraseIndex, AStartBar, AEndBar,
  AMotifSlot, APrimaryHookSlot: Integer; const ASectionToken, ARoleToken,
  ADensityToken, ACadenceToken: String; const AIsHookReturn, AIsRequested,
  AHasVariation: Boolean; const AHasNonReturnPin: Boolean): THookReturnConstraint;
var
  LSec, LRole, LDens: String;
begin
  Result := Default(THookReturnConstraint);
  Result.PhraseIndex := APhraseIndex;
  Result.StartBar := AStartBar;
  Result.EndBar := AEndBar;
  Result.SectionToken := ASectionToken;
  Result.RoleToken := ARoleToken;
  Result.MotifSlot := AMotifSlot;
  Result.IsRequested := AIsRequested;
  Result.IsAutomatic := not AIsRequested;
  Result.HasNonReturnPin := AHasNonReturnPin;
  Result.Returned := AIsHookReturn;
  Result.Varied := AHasVariation;
  Result.VerifiedByReplay := False;

  LSec := LowerCase(Trim(ASectionToken));
  LRole := LowerCase(Trim(ARoleToken));
  LDens := LowerCase(Trim(ADensityToken));

  if AIsHookReturn then
  begin
    if AIsRequested then
    begin
      Result.ConstraintSource := 'phrase_plan_pin';
      Result.ConstraintReason := 'operator_return_pin_satisfied';
    end
    else if AHasVariation then
    begin
      Result.ConstraintSource := 'wfc_automatic';
      Result.ConstraintReason := 'wfc_automatic_varied_return_selected';
    end
    else
    begin
      Result.ConstraintSource := 'wfc_automatic';
      Result.ConstraintReason := 'wfc_automatic_hook_return_selected';
    end;
    Result.SmallestDomainChange := 'none (return already legal in primary WFC domain)';
  end
  else if (LSec = 'sec_outro') or (LSec = 'outro') then
  begin
    Result.ConstraintSource := 'section_domain';
    Result.ConstraintReason := 'ending_cadence_settle_reserved';
    Result.SmallestDomainChange := Format(
      'extend song by 4 bars or prefer lead bars %d..%d active weight 5 before outro cadence',
      [AStartBar, AEndBar]);
  end
  else if (LSec = 'sec_contrast_b') or (LSec = 'contrast_b') then
  begin
    Result.ConstraintSource := 'section_domain';
    Result.ConstraintReason := 'contrast_section_motif_separation';
    Result.SmallestDomainChange := Format(
      'prefer lead bars %d..%d active weight 6; allow motif_slot %d in contrast_b',
      [AStartBar, AEndBar, Max(0, APrimaryHookSlot)]);
  end
  else if (LRole = 'phr_breath') or (LDens = 'cd_tacet') or (LSec = 'sec_break') then
  begin
    Result.ConstraintSource := 'phrase_role_domain';
    Result.ConstraintReason := 'breathing_rest_or_break_preserved';
    Result.SmallestDomainChange := Format(
      'prefer lead bars %d..%d active weight 5; relax density cd_tacet -> cd_sparse_sing',
      [AStartBar, AEndBar]);
  end
  else if (APhraseIndex = 0) or (LSec = 'sec_intro') or (LSec = 'intro') then
  begin
    Result.ConstraintSource := 'section_domain';
    Result.ConstraintReason := 'opening_statement_before_return';
    Result.SmallestDomainChange := 'none (opening phrase establishes primary hook)';
  end
  else if (ACadenceToken = 'cad_turnaround') or (ACadenceToken = 'cad_lift') then
  begin
    Result.ConstraintSource := 'phrase_role_domain';
    Result.ConstraintReason := 'cadence_transition_held_for_next_section';
    Result.SmallestDomainChange := Format(
      'prefer lead bars %d..%d active weight 6; boost phrase_role phr_learned_var',
      [AStartBar, AEndBar]);
  end
  else
  begin
    Result.ConstraintSource := 'phrase_role_domain';
    Result.ConstraintReason := 'alternative_phrase_role_selected_by_wfc_weights';
    Result.SmallestDomainChange := Format(
      'prefer lead bars %d..%d active weight 6; lock motif_slot %d',
      [AStartBar, AEndBar, Max(0, APrimaryHookSlot)]);
  end;
end;

end.
