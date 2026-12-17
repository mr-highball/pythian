(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.evolution;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  pythian.text,
  pythian.audio,
  pythian.chord,
  pythian.progress,
  pythian.music.controls,
  pythian.music.directions,
  pythian.music.articulation,
  pythian.music.decisions,
  pythian.acoustic.profile,
  pythian.wfc.layers,
  pythian.wfc.percussion,
  pythian.wfc.style.learner,
  pythian.wfc.source.activity,
  pythian.wfc.production,
  pythian.wfc.phrase, pythian.wfc.hook,
  pythian.wfc.relationship.bridge,
  pythian.wfc.rhythm.lattice,
  pythian.wfc.instrumental.policy,
  pythian.wfc.instrumental.edit,
  wfc,
  wfc_sequence,
  wfc_music_voices_graph;

const
  WfcEvolutionVersion = 1;
  WfcEvolutionMaxSteps = 10;

type
  TWfcEvolutionSlice = record
    StartCell: Integer; // 0-based inclusive
    EndCell: Integer;   // 0-based inclusive
  end;
  TWfcEvolutionSlices = array of TWfcEvolutionSlice;

  TWfcEvolutionFirstChange = record
    Detected: Boolean;
    Role: TSourceActivityRole;
    CellIndex: Integer;
    Frame: Int64;
    BeforeState: TRoleEvidenceState;
    AfterState: TRoleEvidenceState;
    BeforePitch: Integer;
    AfterPitch: Integer;
    Reason: String;
  end;

  TWfcEvolutionRoundReport = record
    RoundIndex: Integer;         // 1..10
    SliceCount: Integer;
    TargetWidthCells: Integer;
    ErasedCells: Integer;
    ChangedCells: Integer;
    HolesSolved: Integer;
    HolesPreserved: Integer;
    Graph2BarsChanged: Integer;
    Graph3PhrasesChanged: Integer;
    Graph4BarsChanged: Integer;
    Graph1FallbackCount: Integer;
    Graph1ContradictionCount: Integer;
    Graph2ContradictionCount: Integer;
    Graph3ContradictionCount: Integer;
    Graph4ContradictionCount: Integer;
    GrooveTransPreserved: Boolean;
    BeforeActivity: TSourceActivityStage;
    AfterActivity: TSourceActivityStage;
    FirstChange: TWfcEvolutionFirstChange;
    Slices: TWfcEvolutionSlices;
    RelationshipRevisionNotes: array of String;
  end;
  TWfcEvolutionRoundReports = array of TWfcEvolutionRoundReport;

  TWfcEvolutionReport = record
    Enabled: Boolean;
    StepsRequested: Integer;
    StepsCompleted: Integer;
    TotalCells: Integer;
    TotalCellsMutated: Integer;
    TotalHolesSolved: Integer;
    TotalHolesPreserved: Integer;
    Graph2BarsMutated: Integer;
    Graph3PhrasesMutated: Integer;
    Graph4BarsMutated: Integer;
    TotalGraph1Fallbacks: Integer;
    TotalGraph2Contradictions: Integer;
    TotalGraph3Contradictions: Integer;
    TotalGraph4Contradictions: Integer;
    BaselineActivity: TSourceActivityStage;
    ElapsedMs: Int64;
    Rounds: TWfcEvolutionRoundReports;
  end;

  TRhythmBarSolutions = array of TRhythmBarSolution;
  TBooleanMask = array of Boolean;

  TWfcEvolutionRequest = record
    Steps: Integer;
    BaseSeed: Cardinal;
    Config: TWfcMusicVoicesGraphConfig;
    RoleNames: TLayerNames;
    Drums: TPercussionDefinitions;
    ContextModel: TWfcSequenceModel;
    Controls: TMusicalPartControls;
    Policies: TInstrumentalProviderPolicies;
    Tonic: Integer;
    TonicBias: Integer;
    TicksPerQuarter: Integer;
    StepTicks: Integer;
    MaxBacktracks: Integer;
    MaxPassBacktracks: Integer;
    EnableProductionGraph: Boolean;
    AcousticProfile: TAcousticProfile;
    LearnedProduction: TLearnedProductionCorpus;
    CompleteBackingCells: Int64;
    MatchPhraseBacking: Boolean;
    LearnedMotifs: TLearnedMotifBank;
    OrchestrationConfig: TProductionOrchestrationConfig;
    OperatorProductionPins: TProductionBarPins;
    OperatorPhrasePins: TPhrasePins;
    Opening: THookPlan;
    Directions: TCompositionDirections;
    NegotiatedReplies: TReplyNegotiationBundle;
    { Preserve dedicated Vocal Track call-and-response coupling across Evolution re-solves }
    HasVocalTrack: Boolean;
    VocalMotifCount: Integer;
    RhythmTemplate: TRhythmBarRequest;
    ChapterStartBar: Int64;
    { When True, preserves the final cell of AChunks (and any sustained articulated
      note spanning past the end of AChunks) as an immutable right WFC wall so
      subsequent multi-chapter streaming segments share the exact predecessor
      frame and latent Markov frontier without discontinuity. }
    PinFinalCell: Boolean;
  end;

function DefaultWfcEvolutionRequest: TWfcEvolutionRequest;
function CopyWfcEvolutionReport(const AReport: TWfcEvolutionReport): TWfcEvolutionReport;
function DetectFirstActivityTimelineChange(const ABefore, AAfter: TSourceActivityStage): TWfcEvolutionFirstChange;

{ Computes the deterministic alternating-phase multi-scale slice intervals for
  evolution round ARoundIndex (1..10) over ATotalCells cells:
    - Round 1: 3 uniformly spaced broad slices (~20% of ATotalCells each).
    - Round k >= 2: doubles slice count (3 -> 6 -> 12 -> ...) and halves width
      (~20% -> ~10% -> ~5% -> ... down to a 1-cell resolution floor), selecting
      the opposing phase offset that minimizes overlap with APreviousMask while
      always guaranteeing >= 1 untouched pinned anchor cell between holes. }
function ComputeEvolutionRoundSlices(const ATotalCells, ARoundIndex: Integer;
  const APreviousMask: TBooleanMask;
  out ATargetWidthCells: Integer): TWfcEvolutionSlices;

{ Runs multi-scale alternating-phase bidirectional WFC inpainting across all 4
  linked musical graphs (Graph 2 Production, Graph 3 Linked Phrase, Graph 1
  Symbolic Voices, and Graph 4 2D 8x4 Rhythm Lattice) prior to WAV synthesis.
  Borrowed models are immutable; deterministic for fixed (BaseSeed, Steps). }
procedure RunWfcMultiGraphEvolution(const AReq: TWfcEvolutionRequest;
  var AChunks: TMusicDecisionChunks;
  var AProductionPlan: TProductionPlan;
  var APhrasePlan: TPhrasePlan;
  var ARhythmBars: TRhythmBarSolutions;
  out AReport: TWfcEvolutionReport;
  const AProgress: TWorkProgressCallback = nil);

implementation

uses
  Math,
  DateUtils;

type
  TFlatEvolutionProvider = record
    Key: TScalarText;
    Tokens: TMusicDecisionTokens;
    States: TMusicDecisionStates;
  end;

  TFlatEvolutionScore = record
    Version: Integer;
    FirstCell: Int64;
    StartFrame: Int64;
    InitialPrevious: TChordFrame;
    TotalCells: Integer;
    Cells: TMusicDecisionCells;
    CellStartFrames: array of Int64;
    Providers: array of TFlatEvolutionProvider;
    ChunkSizes: array of Integer;
  end;

function Mul32Wrap(const A, B: Cardinal): Cardinal; inline;
begin
  Result := Cardinal((QWord(A) * QWord(B)) and $FFFFFFFF);
end;

function HashMix32(const AValue: Cardinal): Cardinal;
var
  X: Cardinal;
begin
  X := AValue;
  X := X xor (X shr 16);
  X := Mul32Wrap(X, $7FEB352D);
  X := X xor (X shr 15);
  X := Mul32Wrap(X, $846CA68B);
  X := X xor (X shr 16);
  Result := X;
end;

function DeriveEvolutionSeed(const ABaseSeed: Cardinal;
  const ARound, AItem, ASalt: Integer): TGraphSeed;
var
  H: Cardinal;
begin
  H := HashMix32(
    ABaseSeed xor
    Mul32Wrap(Cardinal(ARound + 1), 2654435761) xor
    Mul32Wrap(Cardinal(AItem + 17), 2246822519) xor
    Mul32Wrap(Cardinal(ASalt + 53), 3266489917));
  Result := TGraphSeed(Max(1, Integer(H and $7FFFFFFF)));
end;

function DefaultWfcEvolutionRequest: TWfcEvolutionRequest;
begin
  Result := Default(TWfcEvolutionRequest);
  Result.Steps := 0;
  Result.BaseSeed := 1;
  Result.TicksPerQuarter := 480;
  Result.StepTicks := 240;
  Result.MaxBacktracks := 1024;
  Result.MaxPassBacktracks := 64;
  Result.AcousticProfile := DefaultAcousticProfile;
  Result.LearnedProduction := DefaultLearnedProductionCorpus;
  Result.RhythmTemplate := DefaultRhythmBarRequest;
end;

function CopyWfcEvolutionReport(const AReport: TWfcEvolutionReport): TWfcEvolutionReport;
var
  I: Integer;
begin
  Result := AReport;
  Result.BaselineActivity.MissingFields := Copy(AReport.BaselineActivity.MissingFields);
  Result.BaselineActivity.Timeline := Copy(AReport.BaselineActivity.Timeline);
  SetLength(Result.Rounds, Length(AReport.Rounds));
  for I := 0 to High(AReport.Rounds) do
  begin
    Result.Rounds[I] := AReport.Rounds[I];
    Result.Rounds[I].Slices := Copy(AReport.Rounds[I].Slices);
    Result.Rounds[I].RelationshipRevisionNotes := Copy(AReport.Rounds[I].RelationshipRevisionNotes);
    Result.Rounds[I].BeforeActivity.MissingFields := Copy(AReport.Rounds[I].BeforeActivity.MissingFields);
    Result.Rounds[I].BeforeActivity.Timeline := Copy(AReport.Rounds[I].BeforeActivity.Timeline);
    Result.Rounds[I].AfterActivity.MissingFields := Copy(AReport.Rounds[I].AfterActivity.MissingFields);
    Result.Rounds[I].AfterActivity.Timeline := Copy(AReport.Rounds[I].AfterActivity.Timeline);
  end;
end;

function BuildCandidateSlices(const ATotalCells, ACount, AWidth: Integer;
  const APhaseFrac: Double): TWfcEvolutionSlices;
var
  LPeriod, LCenter: Double;
  I, LS, LE, LOut: Integer;
begin
  Result := nil;
  if (ATotalCells < 3) or (ACount < 1) or (AWidth < 1) then Exit;
  LPeriod := ToFloat64(ATotalCells) / ToFloat64(ACount);
  SetLength(Result, ACount);
  LOut := 0;
  for I := 0 to ACount - 1 do
  begin
    LCenter := (ToFloat64(I) + APhaseFrac) * LPeriod;
    LS := Round(LCenter - ToFloat64(AWidth) * 0.5);
    LE := LS + AWidth - 1;
    if LS < 0 then
    begin
      LS := 0;
      LE := Min(ATotalCells - 1, AWidth - 1);
    end;
    if LE >= ATotalCells then
    begin
      LE := ATotalCells - 1;
      LS := Max(0, LE - AWidth + 1);
    end;
    if LOut > 0 then
    begin
      // Strictly guarantee >= 1 untouched pinned anchor cell between adjacent holes
      if LS <= Result[LOut - 1].EndCell + 1 then
      begin
        LS := Result[LOut - 1].EndCell + 2;
        if LS > LE then Continue;
      end;
    end;
    if (LS >= 0) and (LE >= LS) and (LE < ATotalCells) then
    begin
      Result[LOut].StartCell := LS;
      Result[LOut].EndCell := LE;
      Inc(LOut);
    end;
  end;
  SetLength(Result, LOut);
end;

function ComputeEvolutionRoundSlices(const ATotalCells, ARoundIndex: Integer;
  const APreviousMask: TBooleanMask;
  out ATargetWidthCells: Integer): TWfcEvolutionSlices;
const
  CInfCost: Int64 = High(Int64) div 2;
  COverlapWeight: Int64 = 100000;
var
  LRnd, LShift, LMinGap, LMaxCount, LCount, LRawCount: Integer;
  LScale, LIdealCenter, LCenter, LPhaseTie: Double;
  K, C, E, S, LOverlap: Integer;
  LMinEnd, LPrevMaxEnd, LBestE, LCurE: Integer;
  LHasPrev: Boolean;
  LPrefixPrev: array of Integer;
  LCost, LPrevRowCost: array of Int64;
  LPrefMin: array of Int64;
  LPrefArg: array of Integer;
  LBack: array of array of Integer;
  LSliceCost, LCandCost, LBestTotal: Int64;
begin
  Result := nil;
  ATargetWidthCells := 0;
  if (ATotalCells < 3) or (ARoundIndex < 1) then Exit;

  LRnd := Min(WfcEvolutionMaxSteps, ARoundIndex);
  LShift := LRnd - 1;
  LScale := Power(2.0, LShift);
  LRawCount := Round(3.0 * LScale);
  ATargetWidthCells := Max(1, Round((0.20 * ToFloat64(ATotalCells)) / LScale));

  // Strictly keep >= 1 untouched pinned anchor cell between every adjacent hole.
  // At 1-cell resolution, capping LMaxCount at N div 3 leaves U >= 2*(N div 3)
  // untouched cells, mathematically guaranteeing >= N div 3 non-adjacent zero-
  // overlap opposing cells on every consecutive 1-cell round!
  LMinGap := 1;
  if ATargetWidthCells = 1 then
    LMaxCount := Max(1, ATotalCells div 3)
  else
  begin
    LMaxCount := Max(1, ATotalCells div (ATargetWidthCells + LMinGap));
    if LRnd >= 2 then
      LMaxCount := Min(LMaxCount, Max(1, Trunc(0.62 * ToFloat64(ATotalCells)) div ATargetWidthCells));
  end;
  LCount := Min(LRawCount, LMaxCount);

  // Round 1: 3 uniformly spaced broad slices (~20% each) centered at 1/6, 3/6, 5/6
  if LRnd = 1 then
  begin
    Result := BuildCandidateSlices(ATotalCells, LCount, ATargetWidthCells, 0.5);
    Exit;
  end;

  // Rounds 2..10: exact O(K * N) 1D DP selecting K non-overlapping slices of
  // width ATargetWidthCells (separated by >= LMinGap untouched anchor cells)
  // that globally minimize overlap with APreviousMask (targeting opposing
  // untouched clip space & seam edges) with rotating uniform-spacing tie-breaking.
  LHasPrev := Length(APreviousMask) = ATotalCells;
  if not LHasPrev then
  begin
    if (LRnd and 1) = 0 then
      Result := BuildCandidateSlices(ATotalCells, LCount, ATargetWidthCells, 0.0)
    else
      Result := BuildCandidateSlices(ATotalCells, LCount, ATargetWidthCells, 0.5);
    Exit;
  end;

  SetLength(LPrefixPrev, ATotalCells + 1);
  LPrefixPrev[0] := 0;
  for C := 0 to ATotalCells - 1 do
    LPrefixPrev[C + 1] := LPrefixPrev[C] + Ord(APreviousMask[C]);

  SetLength(LCost, ATotalCells);
  SetLength(LPrevRowCost, ATotalCells);
  SetLength(LPrefMin, ATotalCells);
  SetLength(LPrefArg, ATotalCells);
  SetLength(LBack, LCount, ATotalCells);
  LPhaseTie := 0.25 + 0.25 * ToFloat64(LRnd mod 3);

  for K := 0 to LCount - 1 do
  begin
    for E := 0 to ATotalCells - 1 do
    begin
      LCost[E] := CInfCost;
      LBack[K, E] := -1;
    end;

    if K > 0 then
    begin
      for E := 0 to ATotalCells - 1 do
      begin
        if E = 0 then
        begin
          LPrefMin[0] := LPrevRowCost[0];
          if LPrevRowCost[0] < CInfCost then LPrefArg[0] := 0 else LPrefArg[0] := -1;
        end
        else if LPrevRowCost[E] < LPrefMin[E - 1] then
        begin
          LPrefMin[E] := LPrevRowCost[E];
          LPrefArg[E] := E;
        end
        else
        begin
          LPrefMin[E] := LPrefMin[E - 1];
          LPrefArg[E] := LPrefArg[E - 1];
        end;
      end;
    end;

    LIdealCenter := ((ToFloat64(K) + LPhaseTie) / ToFloat64(LCount)) * ToFloat64(ATotalCells);
    LMinEnd := (K + 1) * ATargetWidthCells + K * LMinGap - 1;
    for E := LMinEnd to ATotalCells - 1 do
    begin
      S := E - ATargetWidthCells + 1;
      LOverlap := LPrefixPrev[E + 1] - LPrefixPrev[S];
      LCenter := 0.5 * ToFloat64(S + E);
      LSliceCost := Int64(LOverlap) * COverlapWeight +
        Round(Abs(LCenter - LIdealCenter) * 4.0);
      if K = 0 then
      begin
        LCost[E] := LSliceCost;
        LBack[0, E] := -1;
      end
      else
      begin
        LPrevMaxEnd := S - LMinGap - 1;
        if (LPrevMaxEnd >= 0) and (LPrefArg[LPrevMaxEnd] >= 0) and
           (LPrefMin[LPrevMaxEnd] < CInfCost) then
        begin
          LCandCost := LPrefMin[LPrevMaxEnd] + LSliceCost;
          if LCandCost < LCost[E] then
          begin
            LCost[E] := LCandCost;
            LBack[K, E] := LPrefArg[LPrevMaxEnd];
          end;
        end;
      end;
    end;

    for E := 0 to ATotalCells - 1 do
      LPrevRowCost[E] := LCost[E];
  end;

  LBestTotal := CInfCost;
  LBestE := -1;
  for E := 0 to ATotalCells - 1 do
  begin
    if LPrevRowCost[E] < LBestTotal then
    begin
      LBestTotal := LPrevRowCost[E];
      LBestE := E;
    end;
  end;

  if LBestE < 0 then
  begin
    Result := BuildCandidateSlices(ATotalCells, LCount, ATargetWidthCells, 0.0);
    Exit;
  end;

  SetLength(Result, LCount);
  LCurE := LBestE;
  for K := LCount - 1 downto 0 do
  begin
    Result[K].EndCell := LCurE;
    Result[K].StartCell := LCurE - ATargetWidthCells + 1;
    LCurE := LBack[K, LCurE];
  end;
end;

function FlattenChunks(const AChunks: TMusicDecisionChunks): TFlatEvolutionScore;
var
  CI, I, P, LTotal, LOff, LProvCount: Integer;
  LFrameAt: Int64;
begin
  Result := Default(TFlatEvolutionScore);
  if Length(AChunks) = 0 then Exit;
  Result.Version := AChunks[0].Version;
  Result.FirstCell := AChunks[0].FirstCell;
  Result.StartFrame := AChunks[0].StartFrame;
  Result.InitialPrevious := CopyChordFrame(AChunks[0].Previous);
  LProvCount := Length(AChunks[0].Providers);

  SetLength(Result.ChunkSizes, Length(AChunks));
  LTotal := 0;
  for CI := 0 to High(AChunks) do
  begin
    Result.ChunkSizes[CI] := Length(AChunks[CI].Cells);
    Inc(LTotal, Result.ChunkSizes[CI]);
  end;
  Result.TotalCells := LTotal;
  SetLength(Result.Cells, LTotal);
  SetLength(Result.CellStartFrames, LTotal);
  SetLength(Result.Providers, LProvCount);
  for P := 0 to LProvCount - 1 do
  begin
    Result.Providers[P].Key := AChunks[0].Providers[P].Key;
    SetLength(Result.Providers[P].Tokens, LTotal);
    SetLength(Result.Providers[P].States, LTotal);
  end;

  LOff := 0;
  LFrameAt := Result.StartFrame;
  for CI := 0 to High(AChunks) do
  begin
    for I := 0 to High(AChunks[CI].Cells) do
    begin
      Result.Cells[LOff].FrameCount := AChunks[CI].Cells[I].FrameCount;
      Result.Cells[LOff].Parts := CopyChordFrame(AChunks[CI].Cells[I].Parts);
      Result.Cells[LOff].Expression := Copy(AChunks[CI].Cells[I].Expression);
      Result.Cells[LOff].Gates := Copy(AChunks[CI].Cells[I].Gates);
      Result.CellStartFrames[LOff] := LFrameAt;
      Inc(LFrameAt, Result.Cells[LOff].FrameCount);
      for P := 0 to LProvCount - 1 do
      begin
        Result.Providers[P].Tokens[LOff] := AChunks[CI].Providers[P].Tokens[I];
        Result.Providers[P].States[LOff] := AChunks[CI].Providers[P].States[I];
      end;
      Inc(LOff);
    end;
  end;
end;

function ExtractSubChunk(const AFlat: TFlatEvolutionScore;
  const AStartIdx, ALen: Integer): TMusicDecisionChunk;
var
  I, P: Integer;
begin
  Result := Default(TMusicDecisionChunk);
  if (ALen <= 0) or (AStartIdx < 0) or (AStartIdx + ALen > AFlat.TotalCells) then Exit;
  Result.Version := AFlat.Version;
  Result.FirstCell := AFlat.FirstCell + AStartIdx;
  Result.StartFrame := AFlat.CellStartFrames[AStartIdx];
  if AStartIdx = 0 then
    Result.Previous := CopyChordFrame(AFlat.InitialPrevious)
  else
    Result.Previous := CopyChordFrame(AFlat.Cells[AStartIdx - 1].Parts);
  SetLength(Result.Cells, ALen);
  for I := 0 to ALen - 1 do
  begin
    Result.Cells[I].FrameCount := AFlat.Cells[AStartIdx + I].FrameCount;
    Result.Cells[I].Parts := CopyChordFrame(AFlat.Cells[AStartIdx + I].Parts);
    Result.Cells[I].Expression := Copy(AFlat.Cells[AStartIdx + I].Expression);
    Result.Cells[I].Gates := Copy(AFlat.Cells[AStartIdx + I].Gates);
  end;
  SetLength(Result.Providers, Length(AFlat.Providers));
  for P := 0 to High(AFlat.Providers) do
  begin
    Result.Providers[P].Key := AFlat.Providers[P].Key;
    SetLength(Result.Providers[P].Tokens, ALen);
    SetLength(Result.Providers[P].States, ALen);
    for I := 0 to ALen - 1 do
    begin
      Result.Providers[P].Tokens[I] := AFlat.Providers[P].Tokens[AStartIdx + I];
      Result.Providers[P].States[I] := AFlat.Providers[P].States[AStartIdx + I];
    end;
  end;
end;

function RebuildChunks(const AFlat: TFlatEvolutionScore): TMusicDecisionChunks;
var
  CI, LOff, LLen: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AFlat.ChunkSizes));
  LOff := 0;
  for CI := 0 to High(AFlat.ChunkSizes) do
  begin
    LLen := AFlat.ChunkSizes[CI];
    Result[CI] := ExtractSubChunk(AFlat, LOff, LLen);
    Inc(LOff, LLen);
  end;
end;

function CellDiffers(const AFlat: TFlatEvolutionScore; const AIdx: Integer;
  const AAfter: TMusicDecisionChunk; const ALocalIdx: Integer): Boolean;
var
  P: Integer;
begin
  if not SameMusicDecisionFrame(AFlat.Cells[AIdx].Parts, AAfter.Cells[ALocalIdx].Parts) then
    Exit(True);
  for P := 0 to Min(High(AFlat.Providers), High(AAfter.Providers)) do
    if (AFlat.Providers[P].Tokens[AIdx] <> AAfter.Providers[P].Tokens[ALocalIdx]) or
       (AFlat.Providers[P].States[AIdx] <> AAfter.Providers[P].States[ALocalIdx]) then
      Exit(True);
  Result := False;
end;

function ApplySubChunkBack(var AFlat: TFlatEvolutionScore;
  const AStartIdx: Integer; const AAfter: TMusicDecisionChunk): Integer;
var
  I, P, LIdx: Integer;
begin
  Result := 0;
  for I := 0 to High(AAfter.Cells) do
  begin
    LIdx := AStartIdx + I;
    if (LIdx < 0) or (LIdx >= AFlat.TotalCells) then Continue;
    if CellDiffers(AFlat, LIdx, AAfter, I) then Inc(Result);
    AFlat.Cells[LIdx].Parts := CopyChordFrame(AAfter.Cells[I].Parts);
    AFlat.Cells[LIdx].Expression := Copy(AAfter.Cells[I].Expression);
    AFlat.Cells[LIdx].Gates := Copy(AAfter.Cells[I].Gates);
    for P := 0 to Min(High(AFlat.Providers), High(AAfter.Providers)) do
    begin
      AFlat.Providers[P].Tokens[LIdx] := AAfter.Providers[P].Tokens[I];
      AFlat.Providers[P].States[LIdx] := AAfter.Providers[P].States[I];
    end;
  end;
end;

function RhythmBarDiffers(const A, B: TRhythmBarSolution): Boolean;
var
  S: Integer;
begin
  for S := 0 to 7 do
    if (A.Bass[S] <> B.Bass[S]) or
       (A.Kick[S] <> B.Kick[S]) or
       (A.Snare[S] <> B.Snare[S]) or
       (A.Hat[S] <> B.Hat[S]) then
      Exit(True);
  Result := False;
end;

function ProductionBarDiffers(const A, B: TProductionBarPlan): Boolean;
begin
  Result :=
    (A.Arc <> B.Arc) or
    (A.Texture <> B.Texture) or
    (A.FxSpace <> B.FxSpace) or
    (A.DrumPhrase <> B.DrumPhrase) or
    (A.GroovePattern <> B.GroovePattern) or
    (A.Voicing <> B.Voicing) or
    (A.BassInstId <> B.BassInstId) or
    (A.HarmInstId <> B.HarmInstId) or
    (A.LeadInstId <> B.LeadInstId) or
    (A.PercToken <> B.PercToken);
end;

function CountTotalModelStates(const AReq: TWfcEvolutionRequest): Int64;
var
  I: Integer;
begin
  Result := 0;
  if AReq.Config.HarmonyModel <> nil then Inc(Result, AReq.Config.HarmonyModel.StateCount);
  if AReq.Config.RhythmModel <> nil then Inc(Result, AReq.Config.RhythmModel.StateCount);
  for I := 0 to High(AReq.Config.Voices) do
    if AReq.Config.Voices[I].Model <> nil then Inc(Result, AReq.Config.Voices[I].Model.StateCount);
  for I := 0 to High(AReq.Drums) do
    if AReq.Drums[I].Model <> nil then Inc(Result, AReq.Drums[I].Model.StateCount);
  if AReq.ContextModel <> nil then Inc(Result, AReq.ContextModel.StateCount);
  if Result < 1 then Result := 1;
end;

function HasOperatorBarPin(const APins: TProductionBarPins; const ABarIdx: Integer;
  out APin: TProductionBarPin): Boolean;
var
  I: Integer;
begin
  APin := Default(TProductionBarPin);
  for I := 0 to High(APins) do
    if APins[I].BarIndex = ABarIdx then
    begin
      APin := APins[I];
      Exit(True);
    end;
  Result := False;
end;

function HasOperatorPhrasePin(const APins: TPhrasePins; const APhrIdx: Integer;
  out APin: TPhrasePin): Boolean;
var
  I: Integer;
begin
  APin := Default(TPhrasePin);
  for I := 0 to High(APins) do
    if APins[I].PhraseIndex = APhrIdx then
    begin
      APin := APins[I];
      Exit(True);
    end;
  Result := False;
end;

function DetectFirstActivityTimelineChange(const ABefore, AAfter: TSourceActivityStage): TWfcEvolutionFirstChange;
var
  LMinLen, I, LBp, LAp, LBv, LAv: Integer;
  LBeforeOnset, LAfterOnset, LBeforeDur, LAfterDur: Int64;
  R, LLenRole: TSourceActivityRole;
begin
  Result := Default(TWfcEvolutionFirstChange);
  Result.CellIndex := -1;
  Result.BeforePitch := -1;
  Result.AfterPitch := -1;
  if (not ABefore.Available) or (not AAfter.Available) then Exit;
  LMinLen := Min(Length(ABefore.Timeline), Length(AAfter.Timeline));
  for I := 0 to LMinLen - 1 do
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      if Ord(R) <= 2 then
      begin
        LBp := ABefore.Timeline[I].Pitches[Ord(R)];
        LAp := AAfter.Timeline[I].Pitches[Ord(R)];
      end
      else
      begin
        LBp := -1;
        LAp := -1;
      end;
      LBv := ABefore.Timeline[I].Velocities[R];
      LAv := AAfter.Timeline[I].Velocities[R];
      LBeforeOnset := ABefore.Timeline[I].StartFrame + ABefore.Timeline[I].OnsetOffsets[R];
      LAfterOnset := AAfter.Timeline[I].StartFrame + AAfter.Timeline[I].OnsetOffsets[R];
      if ABefore.Timeline[I].GateFrames[R] > 0 then
        LBeforeDur := ABefore.Timeline[I].GateFrames[R]
      else
        LBeforeDur := Max(Int64(0), ABefore.Timeline[I].EndFrame - ABefore.Timeline[I].StartFrame);
      if AAfter.Timeline[I].GateFrames[R] > 0 then
        LAfterDur := AAfter.Timeline[I].GateFrames[R]
      else
        LAfterDur := Max(Int64(0), AAfter.Timeline[I].EndFrame - AAfter.Timeline[I].StartFrame);

      if (ABefore.Timeline[I].States[R] <> AAfter.Timeline[I].States[R]) or
         (LBp <> LAp) or
         (LBeforeOnset <> LAfterOnset) or
         (LBeforeDur <> LAfterDur) or
         (LBv <> LAv) then
      begin
        Result.Detected := True;
        Result.Role := R;
        Result.CellIndex := I;
        Result.Frame := LAfterOnset;
        Result.BeforeState := ABefore.Timeline[I].States[R];
        Result.AfterState := AAfter.Timeline[I].States[R];
        Result.BeforePitch := LBp;
        Result.AfterPitch := LAp;
        if Result.BeforeState <> Result.AfterState then
          Result.Reason := 'state_shifted:' + RoleEvidenceStateKey(Result.BeforeState) +
            '->' + RoleEvidenceStateKey(Result.AfterState)
        else if LBp <> LAp then
          Result.Reason := Format('pitch_shifted:%d->%d', [Result.BeforePitch, Result.AfterPitch])
        else if LBeforeOnset <> LAfterOnset then
          Result.Reason := Format('timing_shifted:%d->%d(delta=%d)',
            [LBeforeOnset, LAfterOnset, LAfterOnset - LBeforeOnset])
        else if LBeforeDur <> LAfterDur then
          Result.Reason := Format('duration_shifted:%d->%d(delta=%d)',
            [LBeforeDur, LAfterDur, LAfterDur - LBeforeDur])
        else
          Result.Reason := Format('velocity_shifted:%d->%d(delta=%d)', [LBv, LAv, LAv - LBv]);
        Exit;
      end;
    end;

  if Length(ABefore.Timeline) <> Length(AAfter.Timeline) then
  begin
    Result.Detected := True;
    Result.CellIndex := LMinLen;
    LLenRole := sarBass;
    if Length(AAfter.Timeline) > Length(ABefore.Timeline) then
    begin
      Result.Frame := AAfter.Timeline[LMinLen].StartFrame;
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
        if AAfter.Timeline[LMinLen].States[R] in [resMeasuredAttack, resMeasuredHold, resWeakUncertain] then
        begin
          LLenRole := R;
          Break;
        end;
      Result.Role := LLenRole;
      Result.BeforeState := resUnknownMissing;
      Result.AfterState := AAfter.Timeline[LMinLen].States[LLenRole];
      if Ord(LLenRole) <= 2 then Result.AfterPitch := AAfter.Timeline[LMinLen].Pitches[Ord(LLenRole)];
      Result.Reason := Format('timeline_extended:%d->%d',
        [Length(ABefore.Timeline), Length(AAfter.Timeline)]);
    end
    else
    begin
      Result.Frame := ABefore.Timeline[LMinLen].StartFrame;
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
        if ABefore.Timeline[LMinLen].States[R] in [resMeasuredAttack, resMeasuredHold, resWeakUncertain] then
        begin
          LLenRole := R;
          Break;
        end;
      Result.Role := LLenRole;
      Result.BeforeState := ABefore.Timeline[LMinLen].States[LLenRole];
      Result.AfterState := resUnknownMissing;
      if Ord(LLenRole) <= 2 then Result.BeforePitch := ABefore.Timeline[LMinLen].Pitches[Ord(LLenRole)];
      Result.Reason := Format('timeline_truncated:%d->%d',
        [Length(ABefore.Timeline), Length(AAfter.Timeline)]);
    end;
  end;
end;

procedure RunWfcMultiGraphEvolution(const AReq: TWfcEvolutionRequest;
  var AChunks: TMusicDecisionChunks;
  var AProductionPlan: TProductionPlan;
  var APhrasePlan: TPhrasePlan;
  var ARhythmBars: TRhythmBarSolutions;
  out AReport: TWfcEvolutionReport;
  const AProgress: TWorkProgressCallback);
var
  LSteps, K, I, C, B, S, LBarCount, LPhrCount: Integer;
  LFlat: TFlatEvolutionScore;
  LPrevMask, LCurMask: TBooleanMask;
  LSlices: TWfcEvolutionSlices;
  LTargetW, LMaxHoleCells: Integer;
  LTotalStates: Int64;
  LT0: TDateTime;
  LRndRep: TWfcEvolutionRoundReport;
  { Graph 2 & Graph 3 evolution locals }
  LProdPins: TProductionBarPins;
  LOpBarPin: TProductionBarPin;
  LPinIdx, LMaskedInBar: Integer;
  LNewProd: TProductionPlan;
  LPhrPins: TPhrasePins;
  LOpPhrPin: TPhrasePin;
  LPhrOpts: TPhraseGraphOptions;
  LNewPhr: TPhrasePlan;
  LPhrTouched: Boolean;
  LBarStart, LBarEnd: Integer;
  { Graph 1 bidirectional hole inpainting locals }
  LWinStart, LChunkEnd, LChangedHere: Integer;
  LBatchLimit, LBatchFirst, LBatchLast, LBatchStart, LBatchEnd, LSliceIdx: Integer;
  LPinFromCell, LOpeningEndCell, LOutSlices, LMaskedInPhr: Integer;
  LChapterEndFrame: Int64;
  LOrigProdSeed, LOrigPhrSeed: TGraphSeed;
  LUsedFallback, LIsOpeningBar, LIsBreathingBar, LPreserveMacro: Boolean;
  { Graph 4 2D 8x4 rhythm lattice locals }
  LRReq: TRhythmBarRequest;
  LRSol: TRhythmBarSolution;
  LStepPinMask: array[0..7] of Boolean;
  LDrumBase, LCellIdx, D: Integer;
  LGlobalBar: Int64;

  function SnapshotFlatActivity(const ADetails: String): TSourceActivityStage;
  var
    LView: TMusicDecisionChunks;
  begin
    LView := RebuildChunks(LFlat);
    Result := AnalyzeDecisionChunksActivity(LView, saskLogicalJournal, 0,
      saoRecordedRuntime, True);
    Result.Details := ADetails;
  end;

  function TrySolveMaskedWindow(const ARoundIdx, AStart, AEnd, AItemTag: Integer;
    const AUseMask: Boolean; const AMaxAttempts: Integer;
    out AChanged: Integer; out AUsedFallback: Boolean): Boolean;
  var
    LWLen, LAtt, LIdx: Integer;
    LSubBefore, LSubAfter, LPrevCellChunk, LNextCellChunk: TMusicDecisionChunk;
    LEdges: TInstrumentalPassageEdges;
    LEdit: TInstrumentalPassageEdit;
    LPassRep: TInstrumentalPassageReport;
  begin
    Result := False;
    AChanged := 0;
    AUsedFallback := False;
    LWLen := AEnd - AStart + 1;
    if LWLen < 1 then Exit;
    LSubBefore := ExtractSubChunk(LFlat, AStart, LWLen);

    LPrevCellChunk := Default(TMusicDecisionChunk);
    if AStart > 0 then
      LPrevCellChunk := ExtractSubChunk(LFlat, AStart - 1, 1);

    LNextCellChunk := Default(TMusicDecisionChunk);
    if AEnd + 1 < LFlat.TotalCells then
      LNextCellChunk := ExtractSubChunk(LFlat, AEnd + 1, 1);

    LEdges := RetainedInstrumentalPassageEdges(LPrevCellChunk, LNextCellChunk);
    LEdges.FollowingCells := LFlat.TotalCells - (AEnd + 1);

    LEdit := Default(TInstrumentalPassageEdit);
    LEdit.StartFrame := LFlat.CellStartFrames[AStart];
    LEdit.EndFrame := LFlat.CellStartFrames[AEnd] + LFlat.Cells[AEnd].FrameCount;
    SetLength(LEdit.Parts, Length(AReq.RoleNames) + Length(AReq.Drums));
    if AUseMask then
    begin
      SetLength(LEdit.CellMask, LWLen);
      for LIdx := 0 to LWLen - 1 do
        LEdit.CellMask[LIdx] := LCurMask[AStart + LIdx];
    end;
    LEdit.Controls := Copy(AReq.Controls);
    LEdit.Tonic := AReq.Tonic;
    LEdit.TonicBias := AReq.TonicBias;
    { Scale backtrack caps smoothly by total learned model state-space so large
      multi-song styles (e.g. 1,500+ states across 5 rounds) finish briskly
      instead of hitting quadratic backtrack storms on contradicted seams. }
    if LTotalStates >= 1200 then
    begin
      LEdit.MaxBacktracks := Min(Max(32, AReq.MaxBacktracks), 56);
      LEdit.MaxPassBacktracks := Min(Max(8, AReq.MaxPassBacktracks), 12);
    end
    else if LTotalStates >= 600 then
    begin
      LEdit.MaxBacktracks := Min(Max(48, AReq.MaxBacktracks), 112);
      LEdit.MaxPassBacktracks := Min(Max(12, AReq.MaxPassBacktracks), 18);
    end
    else
    begin
      LEdit.MaxBacktracks := Min(Max(64, AReq.MaxBacktracks), 256);
      LEdit.MaxPassBacktracks := Min(Max(16, AReq.MaxPassBacktracks), 32);
    end;

    LSubAfter := Default(TMusicDecisionChunk);
    for LAtt := 0 to AMaxAttempts - 1 do
    begin
      if LAtt = 0 then
      begin
        LEdit.Harmony := True;
        LEdit.Rhythm := True;
        for LIdx := 0 to High(LEdit.Parts) do LEdit.Parts[LIdx] := True;
      end
      else
      begin
        LEdit.Harmony := False;
        LEdit.Rhythm := False;
        for LIdx := 0 to High(LEdit.Parts) do
          LEdit.Parts[LIdx] := (LIdx < Length(AReq.RoleNames));
      end;
      LEdit.Seed := DeriveEvolutionSeed(AReq.BaseSeed, ARoundIdx, AItemTag, 10 + LAtt);
      try
        if TryEditInstrumentalPassageChunk(AReq.Config, AReq.RoleNames, AReq.Drums,
          AReq.ContextModel, LSubBefore, LEdges, LEdit, LSubAfter, LPassRep,
          nil, AReq.Policies, AReq.TicksPerQuarter, AReq.StepTicks) then
        begin
          AChanged := ApplySubChunkBack(LFlat, AStart, LSubAfter);
          AUsedFallback := LAtt > 0;
          Exit(True);
        end;
      except
        on E: EAudio do
          Result := False;
      end;
    end;
  end;
begin
  AReport := Default(TWfcEvolutionReport);
  LSteps := Max(0, Min(WfcEvolutionMaxSteps, AReq.Steps));
  if (LSteps <= 0) or (Length(AChunks) = 0) then Exit;

  LT0 := Now;
  LFlat := FlattenChunks(AChunks);
  if LFlat.TotalCells < 4 then Exit;

  AReport.Enabled := True;
  AReport.StepsRequested := LSteps;
  AReport.TotalCells := LFlat.TotalCells;
  AReport.BaselineActivity := SnapshotFlatActivity('pre_evolution_primary_wfc');
  SetLength(AReport.Rounds, LSteps);

  LTotalStates := CountTotalModelStates(AReq);
  LMaxHoleCells := Min(MaximumMusicDecisionCells,
    Max(1, Integer(MaximumLayerStateCells div LTotalStates)));
  LBarCount := Length(AProductionPlan.Bars);
  LPhrCount := Length(APhrasePlan.Phrases);
  LDrumBase := Length(AReq.RoleNames);
  LOpeningEndCell := 0;
  if AReq.Opening.Enabled and (AReq.Opening.Status = gnsSolved) and (AReq.Opening.PhraseEnd > 0) then
    LOpeningEndCell := Min(LFlat.TotalCells, AReq.Opening.PhraseEnd);

  LPinFromCell := LFlat.TotalCells;
  if AReq.PinFinalCell then
  begin
    LPinFromCell := LFlat.TotalCells - 1;
    if LFlat.Version >= MusicDecisionGateVersion then
    begin
      LChapterEndFrame := LFlat.CellStartFrames[LFlat.TotalCells - 1] +
        LFlat.Cells[LFlat.TotalCells - 1].FrameCount;
      for C := LFlat.TotalCells - 1 downto 0 do
        for I := 0 to High(LFlat.Cells[C].Gates) do
          if (LFlat.Cells[C].Gates[I].Mode = mgSustained) and
             (LFlat.CellStartFrames[C] + LFlat.Cells[C].Gates[I].SpanFrames > LChapterEndFrame) and
             (C < LPinFromCell) then
            LPinFromCell := C;
    end;
  end;

  SetLength(LPrevMask, LFlat.TotalCells);
  SetLength(LCurMask, LFlat.TotalCells);
  for I := 0 to LFlat.TotalCells - 1 do
  begin
    LPrevMask[I] := False;
    LCurMask[I] := False;
  end;

  for K := 1 to LSteps do
  begin
    ReportWork(AProgress, 'instrumental_evolve', wuItems, K - 1, LSteps);
    LRndRep := Default(TWfcEvolutionRoundReport);
    LRndRep.RoundIndex := K;
    LRndRep.BeforeActivity := SnapshotFlatActivity(Format('before_round_%d', [K]));
    LRndRep.GrooveTransPreserved := AProductionPlan.UsedGrooveTransitions;

    LSlices := ComputeEvolutionRoundSlices(LFlat.TotalCells, K, LPrevMask, LTargetW);
    if AReq.PinFinalCell or (LOpeningEndCell > 0) then
    begin
      LOutSlices := 0;
      for I := 0 to High(LSlices) do
      begin
        if (LOpeningEndCell > 0) and (LSlices[I].StartCell < LOpeningEndCell) then
          LSlices[I].StartCell := LOpeningEndCell;
        if AReq.PinFinalCell and (LSlices[I].EndCell >= LPinFromCell) then
          LSlices[I].EndCell := LPinFromCell - 1;
        if LSlices[I].EndCell >= LSlices[I].StartCell then
        begin
          LSlices[LOutSlices] := LSlices[I];
          Inc(LOutSlices);
        end;
      end;
      SetLength(LSlices, LOutSlices);
    end;
    LRndRep.SliceCount := Length(LSlices);
    LRndRep.TargetWidthCells := LTargetW;
    LRndRep.Slices := Copy(LSlices);

    for I := 0 to LFlat.TotalCells - 1 do LCurMask[I] := False;
    for I := 0 to High(LSlices) do
      for C := LSlices[I].StartCell to LSlices[I].EndCell do
      begin
        LCurMask[C] := True;
        Inc(LRndRep.ErasedCells);
      end;

    { -----------------------------------------------------------------------
      1. MACRO ROUNDS (TargetWidth >= 8 cells / >= 1 bar):
         Evolve Graph 2 (7-pass Production) & Linked Graph 3 (3-pass Phrase)
         by pinning every untouched bar/phrase and re-solving erased spans.
      ----------------------------------------------------------------------- }
    if AReq.EnableProductionGraph and AProductionPlan.Solved and (LBarCount > 0) and (LTargetW >= 8) then
    begin
      LProdPins := nil;
      for B := 0 to LBarCount - 1 do
      begin
        LMaskedInBar := 0;
        for S := 0 to 7 do
        begin
          LCellIdx := B * 8 + S;
          if (LCellIdx < LFlat.TotalCells) and LCurMask[LCellIdx] then
            Inc(LMaskedInBar);
        end;
        LPinIdx := Length(LProdPins);
        SetLength(LProdPins, LPinIdx + 1);
        LProdPins[LPinIdx] := Default(TProductionBarPin);
        LProdPins[LPinIdx].BarIndex := B;
        // Always pin Pass 2 (Feel) so whole-bar snapped tempo scales stay 100% clock-locked
        // to the Graph 1 cell FrameCounts and dynamic FX bar boundaries!
        LProdPins[LPinIdx].FeelToken := AProductionPlan.Bars[B].FeelToken;

        LIsOpeningBar := (LOpeningEndCell > 0) and (B * 8 < LOpeningEndCell);
        LIsBreathingBar := (AProductionPlan.Bars[B].DrumPhrase = dprSparse) or
          (AProductionPlan.Bars[B].DrumDensityPercent = 0);
        LPreserveMacro := (LSteps = 1) or ((K >= 4) and (LTargetW < 32)) or
          (AProductionPlan.Bars[B].Arc = pakDrop);

        if LIsOpeningBar or (LMaskedInBar < 6) or LIsBreathingBar then
        begin
          // Untouched anchor, locked opening, or breathing/tacet bar: pin all passes
          // so evolution preserves negative space and locked framing cleanly.
          LProdPins[LPinIdx].ArcToken := AProductionPlan.Bars[B].ArcToken;
          LProdPins[LPinIdx].TextureToken := AProductionPlan.Bars[B].TextureToken;
          LProdPins[LPinIdx].FxToken := AProductionPlan.Bars[B].FxSpaceToken;
          LProdPins[LPinIdx].DrumPhraseToken := AProductionPlan.Bars[B].DrumPhraseToken;
          LProdPins[LPinIdx].GroovePatternToken := AProductionPlan.Bars[B].GroovePatternToken;
          LProdPins[LPinIdx].VoicingToken := AProductionPlan.Bars[B].VoicingToken;
          LProdPins[LPinIdx].BassInstId := AProductionPlan.Bars[B].BassInstId;
          LProdPins[LPinIdx].HarmInstId := AProductionPlan.Bars[B].HarmInstId;
          LProdPins[LPinIdx].LeadInstId := AProductionPlan.Bars[B].LeadInstId;
          LProdPins[LPinIdx].PercToken := AProductionPlan.Bars[B].PercToken;
          if HasOperatorBarPin(AReq.OperatorProductionPins, B, LOpBarPin) then
          begin
            if LOpBarPin.ArcToken <> '' then LProdPins[LPinIdx].ArcToken := LOpBarPin.ArcToken;
            if LOpBarPin.TextureToken <> '' then LProdPins[LPinIdx].TextureToken := LOpBarPin.TextureToken;
            if LOpBarPin.FxToken <> '' then LProdPins[LPinIdx].FxToken := LOpBarPin.FxToken;
            if LOpBarPin.DrumPhraseToken <> '' then LProdPins[LPinIdx].DrumPhraseToken := LOpBarPin.DrumPhraseToken;
            if LOpBarPin.GroovePatternToken <> '' then LProdPins[LPinIdx].GroovePatternToken := LOpBarPin.GroovePatternToken;
            if LOpBarPin.VoicingToken <> '' then LProdPins[LPinIdx].VoicingToken := LOpBarPin.VoicingToken;
            if LOpBarPin.BassInstId <> '' then LProdPins[LPinIdx].BassInstId := LOpBarPin.BassInstId;
            if LOpBarPin.HarmInstId <> '' then LProdPins[LPinIdx].HarmInstId := LOpBarPin.HarmInstId;
            if LOpBarPin.LeadInstId <> '' then LProdPins[LPinIdx].LeadInstId := LOpBarPin.LeadInstId;
            if LOpBarPin.PercToken <> '' then LProdPins[LPinIdx].PercToken := LOpBarPin.PercToken;
          end;
        end
        else if LPreserveMacro then
        begin
          // Single-step or fine-scale refinement: lock macro section identity
          // (arc, texture, FX space, voicing & orchestration) so evolution refines
          // drum phrases, groove pockets & phrasing without destabilizing macro feel.
          LProdPins[LPinIdx].ArcToken := AProductionPlan.Bars[B].ArcToken;
          LProdPins[LPinIdx].TextureToken := AProductionPlan.Bars[B].TextureToken;
          LProdPins[LPinIdx].FxToken := AProductionPlan.Bars[B].FxSpaceToken;
          LProdPins[LPinIdx].VoicingToken := AProductionPlan.Bars[B].VoicingToken;
          LProdPins[LPinIdx].BassInstId := AProductionPlan.Bars[B].BassInstId;
          LProdPins[LPinIdx].HarmInstId := AProductionPlan.Bars[B].HarmInstId;
          LProdPins[LPinIdx].LeadInstId := AProductionPlan.Bars[B].LeadInstId;
          LProdPins[LPinIdx].PercToken := AProductionPlan.Bars[B].PercToken;
          if HasOperatorBarPin(AReq.OperatorProductionPins, B, LOpBarPin) then
          begin
            if LOpBarPin.DrumPhraseToken <> '' then LProdPins[LPinIdx].DrumPhraseToken := LOpBarPin.DrumPhraseToken;
            if LOpBarPin.GroovePatternToken <> '' then LProdPins[LPinIdx].GroovePatternToken := LOpBarPin.GroovePatternToken;
          end;
        end
        else if HasOperatorBarPin(AReq.OperatorProductionPins, B, LOpBarPin) then
        begin
          // Preserve any explicit operator pins even inside carved macro slices
          if LOpBarPin.ArcToken <> '' then LProdPins[LPinIdx].ArcToken := LOpBarPin.ArcToken;
          if LOpBarPin.TextureToken <> '' then LProdPins[LPinIdx].TextureToken := LOpBarPin.TextureToken;
          if LOpBarPin.FxToken <> '' then LProdPins[LPinIdx].FxToken := LOpBarPin.FxToken;
          if LOpBarPin.DrumPhraseToken <> '' then LProdPins[LPinIdx].DrumPhraseToken := LOpBarPin.DrumPhraseToken;
          if LOpBarPin.GroovePatternToken <> '' then LProdPins[LPinIdx].GroovePatternToken := LOpBarPin.GroovePatternToken;
          if LOpBarPin.VoicingToken <> '' then LProdPins[LPinIdx].VoicingToken := LOpBarPin.VoicingToken;
          if LOpBarPin.BassInstId <> '' then LProdPins[LPinIdx].BassInstId := LOpBarPin.BassInstId;
          if LOpBarPin.HarmInstId <> '' then LProdPins[LPinIdx].HarmInstId := LOpBarPin.HarmInstId;
          if LOpBarPin.LeadInstId <> '' then LProdPins[LPinIdx].LeadInstId := LOpBarPin.LeadInstId;
          if LOpBarPin.PercToken <> '' then LProdPins[LPinIdx].PercToken := LOpBarPin.PercToken;
        end;
        { Never let macro evolution overwrite an operator-required negotiated reply bar with arc_drop }
        if LProdPins[LPinIdx].ArcToken = '' then
          for I := 0 to High(AReq.NegotiatedReplies.Decisions) do
            if AReq.NegotiatedReplies.Decisions[I].RequiredByOperator and
               ((AReq.NegotiatedReplies.Decisions[I].AnswerBar = B) or
                (AReq.NegotiatedReplies.Decisions[I].CallBar = B)) and
               (AProductionPlan.Bars[B].Arc <> pakDrop) then
            begin
              LProdPins[LPinIdx].ArcToken := AProductionPlan.Bars[B].ArcToken;
              Break;
            end;
      end;

      LOrigProdSeed := AProductionPlan.Seed;
      if AReq.OrchestrationConfig.Enabled then
        LNewProd := SolveWfcProductionPlan(LBarCount, AReq.AcousticProfile,
          Cardinal(DeriveEvolutionSeed(AReq.BaseSeed, K, 0, 2)),
          LProdPins, AReq.LearnedProduction, AReq.OrchestrationConfig)
      else
        LNewProd := SolveWfcProductionPlan(LBarCount, AReq.AcousticProfile,
          Cardinal(DeriveEvolutionSeed(AReq.BaseSeed, K, 0, 2)),
          LProdPins, AReq.LearnedProduction);
      if (not LNewProd.Solved) or (Length(LNewProd.Bars) <> LBarCount) or
         (AProductionPlan.UsedGrooveTransitions and LNewProd.GrooveTransRelaxed) then
      begin
        // Honest contradiction accounting: never silently downgrade valid observed
        // two-bar groove transitions into a relaxed fallback during evolution.
        Inc(LRndRep.Graph2ContradictionCount);
        LRndRep.GrooveTransPreserved := AProductionPlan.UsedGrooveTransitions;
      end
      else
      begin
        { Check whether evolution violated any hard required reply bar or replaced a soft one }
        for I := 0 to High(AReq.NegotiatedReplies.Decisions) do
          with AReq.NegotiatedReplies.Decisions[I] do
            if (AnswerBar >= 0) and (AnswerBar < LBarCount) and
               (AProductionPlan.Bars[AnswerBar].Arc <> pakDrop) and
               (LNewProd.Bars[AnswerBar].Arc = pakDrop) then
            begin
              if RequiredByOperator then
              begin
                Inc(LRndRep.Graph2ContradictionCount);
                LNewProd.Solved := False;
                Break;
              end
              else
              begin
                SetLength(LRndRep.RelationshipRevisionNotes, Length(LRndRep.RelationshipRevisionNotes) + 1);
                LRndRep.RelationshipRevisionNotes[High(LRndRep.RelationshipRevisionNotes)] :=
                  Format('round_%d:bar_%d:soft_reply_replaced_by_arc_drop(%s)', [K, AnswerBar, RelationId]);
              end;
            end;
        if LNewProd.Solved then
        begin
          for B := 0 to LBarCount - 1 do
          begin
            { The solve temporarily fixes the unedited columns. Those
              constraints belong to this round. Only the musician's pins
              should restrict subsequent groove choices and appear in Studio. }
            LNewProd.Bars[B].Pinned := HasOperatorBarPin(AReq.OperatorProductionPins, B, LOpBarPin);
            // Preserve exact snapped bar tempo scales so audio duration remains bit-locked
            LNewProd.Bars[B].TempoScaleStart := AProductionPlan.Bars[B].TempoScaleStart;
            LNewProd.Bars[B].TempoScaleEnd := AProductionPlan.Bars[B].TempoScaleEnd;
            if ProductionBarDiffers(AProductionPlan.Bars[B], LNewProd.Bars[B]) then
              Inc(LRndRep.Graph2BarsChanged);
          end;
          LNewProd.Seed := LOrigProdSeed;
          LNewProd.MinTempoScale := AProductionPlan.MinTempoScale;
          LNewProd.MaxTempoScale := AProductionPlan.MaxTempoScale;
          LNewProd.HasTempoVariation := AProductionPlan.HasTempoVariation;
          AProductionPlan := LNewProd;
          LRndRep.GrooveTransPreserved := AProductionPlan.UsedGrooveTransitions;
        end;
      end;

      { Evolve Linked Graph 3 (3-pass multi-resolution phrase WFC) conditioned on evolved Graph 2 }
      if APhrasePlan.Solved and (LPhrCount > 0) then
      begin
        LOrigPhrSeed := APhrasePlan.Seed;
        LPhrPins := nil;
        for I := 0 to LPhrCount - 1 do
        begin
          LBarStart := APhrasePlan.Phrases[I].StartBar;
          LBarEnd := APhrasePlan.Phrases[I].EndBar;
          LMaskedInPhr := 0;
          for B := LBarStart to LBarEnd do
            for S := 0 to 7 do
            begin
              LCellIdx := B * 8 + S;
              if (LCellIdx < LFlat.TotalCells) and LCurMask[LCellIdx] then
                Inc(LMaskedInPhr);
            end;
          LPhrTouched := (LMaskedInPhr >= 8) and
            ((LOpeningEndCell <= 0) or (LBarStart * 8 >= LOpeningEndCell)) and
            ((not ((APhrasePlan.Phrases[I].Density = pcdTacet) or
                   (APhrasePlan.Phrases[I].Role = prBreath))) or
             (LMaskedInPhr >= 12));
          if not LPhrTouched then
          begin
            LPinIdx := Length(LPhrPins);
            SetLength(LPhrPins, LPinIdx + 1);
            LPhrPins[LPinIdx].PhraseIndex := I;
            LPhrPins[LPinIdx].RoleToken := APhrasePlan.Phrases[I].RoleToken;
            LPhrPins[LPinIdx].DensityToken := APhrasePlan.Phrases[I].DensityToken;
          end
          else if HasOperatorPhrasePin(AReq.OperatorPhrasePins, I, LOpPhrPin) then
          begin
            LPinIdx := Length(LPhrPins);
            SetLength(LPhrPins, LPinIdx + 1);
            LPhrPins[LPinIdx] := LOpPhrPin;
          end;
        end;
        LPhrOpts := DefaultPhraseGraphOptions(LBarCount,
          Cardinal(DeriveEvolutionSeed(AReq.BaseSeed, K, 0, 3)),
          AReq.AcousticProfile, AProductionPlan);
        LPhrOpts.LearnedMotifs := CopyLearnedMotifBank(AReq.LearnedMotifs);
        LPhrOpts.TotalCells := LFlat.TotalCells;
        if AReq.MatchPhraseBacking and AReq.RhythmTemplate.HasLearnedGroove then
        begin
          LPhrOpts.Grooves := AReq.LearnedProduction.DrumPatterns;
          LPhrOpts.TwoBarPockets := AReq.LearnedProduction.TwoBarPockets;
          LPhrOpts.CompleteBackingCells := LFlat.TotalCells;
          if AReq.CompleteBackingCells > 0 then
            LPhrOpts.CompleteBackingCells := Min(Int64(LFlat.TotalCells), AReq.CompleteBackingCells);
        end;
        LPhrOpts.Pins := LPhrPins;
        LPhrOpts.Opening := AReq.Opening;
        LPhrOpts.HasVocalTrack := AReq.HasVocalTrack;
        LPhrOpts.VocalMotifCount := AReq.VocalMotifCount;
        if not LPhrOpts.HasVocalTrack then
          for I := 0 to LPhrCount - 1 do
            if APhrasePlan.Phrases[I].VocalActive or APhrasePlan.Phrases[I].VocalBreathBar then
            begin
              LPhrOpts.HasVocalTrack := True;
              Break;
            end;
        LNewPhr := Default(TPhrasePlan);
        try
          LNewPhr := SolvePhrasePlan(LPhrOpts);
        except
          on E: EArgumentException do
            LNewPhr.Solved := False;
        end;
        if LNewPhr.Solved and (Length(LNewPhr.Phrases) = LPhrCount) then
        begin
          for I := 0 to LPhrCount - 1 do
            if (APhrasePlan.Phrases[I].Role <> LNewPhr.Phrases[I].Role) or
               (APhrasePlan.Phrases[I].Density <> LNewPhr.Phrases[I].Density) then
              Inc(LRndRep.Graph3PhrasesChanged);
          LNewPhr.Seed := LOrigPhrSeed;
          APhrasePlan := LNewPhr;
        end
        else
          Inc(LRndRep.Graph3ContradictionCount);
      end;
    end;

    { -----------------------------------------------------------------------
      2. GRAPH 1 (SYMBOLIC VOICES) BIDIRECTIONAL HOLE INPAINTING:
         Group non-overlapping slices that fit within a bounded <= 32-cell WFC
         window and solve them jointly in one masked TryEditInstrumentalPassageChunk
         call (every untouched anchor cell inside the window stays 100% pinned),
         falling back per-slice only if a multi-hole batch hits a contradiction.
      ----------------------------------------------------------------------- }
    LBatchLimit := Min(LMaxHoleCells, 32);
    LBatchFirst := 0;
    while LBatchFirst <= High(LSlices) do
    begin
      LBatchStart := LSlices[LBatchFirst].StartCell;
      LBatchEnd := LSlices[LBatchFirst].EndCell;
      LBatchLast := LBatchFirst;
      while (LBatchLast + 1 <= High(LSlices)) and
            (LSlices[LBatchLast + 1].EndCell - LBatchStart + 1 <= LBatchLimit) do
      begin
        Inc(LBatchLast);
        LBatchEnd := LSlices[LBatchLast].EndCell;
      end;

      if (LBatchLast > LBatchFirst) and
         TrySolveMaskedWindow(K, LBatchStart, LBatchEnd, LBatchFirst * 13 + LBatchStart,
           True, 1, LChangedHere, LUsedFallback) then
      begin
        Inc(LRndRep.ChangedCells, LChangedHere);
        Inc(LRndRep.HolesSolved, LBatchLast - LBatchFirst + 1);
        if LUsedFallback then
          Inc(LRndRep.Graph1FallbackCount, LBatchLast - LBatchFirst + 1);
      end
      else
      begin
        for LSliceIdx := LBatchFirst to LBatchLast do
        begin
          LWinStart := LSlices[LSliceIdx].StartCell;
          while LWinStart <= LSlices[LSliceIdx].EndCell do
          begin
            LChunkEnd := Min(LSlices[LSliceIdx].EndCell, LWinStart + LMaxHoleCells - 1);
            if TrySolveMaskedWindow(K, LWinStart, LChunkEnd, LSliceIdx * 13 + LWinStart,
                 False, 2, LChangedHere, LUsedFallback) then
            begin
              Inc(LRndRep.ChangedCells, LChangedHere);
              Inc(LRndRep.HolesSolved);
              if LUsedFallback then
                Inc(LRndRep.Graph1FallbackCount);
            end
            else
            begin
              Inc(LRndRep.HolesPreserved);
              Inc(LRndRep.Graph1ContradictionCount);
            end;
            LWinStart := LChunkEnd + 1;
          end;
        end;
      end;
      LBatchFirst := LBatchLast + 1;
    end;

    { -----------------------------------------------------------------------
      3. GRAPH 4 (2D 8x4 RHYTHM-SECTION WFC LATTICE) INPAINTING:
         Full bar re-solve when entire bar lies in a slice; sub-bar column-pinned
         2D WFC inpainting when only a subset of steps X in [0..7] was carved!
      ----------------------------------------------------------------------- }
    if AReq.EnableProductionGraph and (Length(ARhythmBars) > 0) and (LBarCount > 0) then
    begin
      for B := 0 to Min(High(ARhythmBars), LBarCount - 1) do
      begin
        LMaskedInBar := 0;
        for S := 0 to 7 do
        begin
          LCellIdx := B * 8 + S;
          if (LCellIdx < LFlat.TotalCells) and LCurMask[LCellIdx] then
          begin
            LStepPinMask[S] := False;
            Inc(LMaskedInBar);
          end
          else
            LStepPinMask[S] := True;
        end;
        if LMaskedInBar = 0 then Continue;

        LRReq := AReq.RhythmTemplate;
        LGlobalBar := AReq.ChapterStartBar + B;
        LRReq.Seed := Cardinal(DeriveEvolutionSeed(AReq.BaseSeed, K, B, 40));
        LRReq.GlobalBarIndex := LGlobalBar;
        LRReq.BarIndex := B;
        LRReq.BarPlan := AProductionPlan.Bars[B];
        LRReq.AuxPerc := AProductionPlan.Bars[B].AuxPerc;
        LRReq.PrevBarWasFillBig := (B > 0) and (AProductionPlan.Bars[B - 1].DrumPhrase = dprFillBig);
        LRReq.SectionEntry := (B = 0) or (AProductionPlan.Bars[B].Arc <> AProductionPlan.Bars[B - 1].Arc);
        LRReq.PrevBarSnareMask := 0;
        if (B > 0) and (B - 1 <= High(ARhythmBars)) and ARhythmBars[B - 1].Solved and
           not (AProductionPlan.Bars[B].Arc in [pakDrop, pakIntro]) and
           (AProductionPlan.Bars[B].DrumPhrase <> dprSparse) then
          for S := 0 to 7 do
            if ARhythmBars[B - 1].Snare[S] in [rstBackbeat, rstRim] then
              LRReq.PrevBarSnareMask := LRReq.PrevBarSnareMask or (1 shl S);
        LRReq.HasPinnedSteps := False;

        for S := 0 to 7 do
        begin
          LCellIdx := B * 8 + S;
          LRReq.Graph1BassVotes[S] := False;
          for D := 0 to 2 do LRReq.Graph1DrumVotes[D, S] := False;
          if (LCellIdx >= 0) and (LCellIdx < LFlat.TotalCells) then
          begin
            if (Length(LFlat.Cells[LCellIdx].Parts) > 0) and
               (LFlat.Cells[LCellIdx].Parts[0].Action = caAttack) then
              LRReq.Graph1BassVotes[S] := True;
            for D := 0 to 2 do
              if (LDrumBase + D <= High(LFlat.Cells[LCellIdx].Parts)) and
                 (LFlat.Cells[LCellIdx].Parts[LDrumBase + D].Action = caAttack) then
                LRReq.Graph1DrumVotes[D, S] := True;
          end;
        end;

        if LMaskedInBar < 8 then
          PopulateRhythmBarPins(LRReq, ARhythmBars[B], LStepPinMask);

        LRSol := SolveWfcRhythmBar(LRReq);
        if LRSol.Solved then
        begin
          if RhythmBarDiffers(ARhythmBars[B], LRSol) then
            Inc(LRndRep.Graph4BarsChanged);
          ARhythmBars[B] := LRSol;
        end
        else
          Inc(LRndRep.Graph4ContradictionCount);
      end;
    end;

    // Rotate mask for opposing-region computation on Round K+1
    for I := 0 to LFlat.TotalCells - 1 do LPrevMask[I] := LCurMask[I];

    LRndRep.AfterActivity := SnapshotFlatActivity(Format('after_round_%d', [K]));
    LRndRep.FirstChange := DetectFirstActivityTimelineChange(LRndRep.BeforeActivity, LRndRep.AfterActivity);
    AReport.Rounds[K - 1] := LRndRep;
    Inc(AReport.StepsCompleted);
    Inc(AReport.TotalCellsMutated, LRndRep.ChangedCells);
    Inc(AReport.TotalHolesSolved, LRndRep.HolesSolved);
    Inc(AReport.TotalHolesPreserved, LRndRep.HolesPreserved);
    Inc(AReport.Graph2BarsMutated, LRndRep.Graph2BarsChanged);
    Inc(AReport.Graph3PhrasesMutated, LRndRep.Graph3PhrasesChanged);
    Inc(AReport.Graph4BarsMutated, LRndRep.Graph4BarsChanged);
    Inc(AReport.TotalGraph1Fallbacks, LRndRep.Graph1FallbackCount);
    Inc(AReport.TotalGraph2Contradictions, LRndRep.Graph2ContradictionCount);
    Inc(AReport.TotalGraph3Contradictions, LRndRep.Graph3ContradictionCount);
    Inc(AReport.TotalGraph4Contradictions, LRndRep.Graph4ContradictionCount);
  end;

  AChunks := RebuildChunks(LFlat);
  AReport.ElapsedMs := MilliSecondsBetween(Now, LT0);
  ReportWork(AProgress, 'instrumental_evolve', wuItems, LSteps, LSteps);
end;

end.
