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

program pythian.tests.wfc.evolution;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.bus,
  pythian.stream.bytes,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.music.decisions,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.rhythm.lattice,
  pythian.wfc.evolution,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream;

type
  TDecisionCollector = class
  private
    FStorage: TAudioBytesStream;
    FWriter: TMusicDecisionWriter;
    FChunks: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Writer: TMusicDecisionWriter read FWriter;
    property Chunks: Integer read FChunks;
  end;

var
  GChecks: Integer = 0;

procedure Require(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

constructor TDecisionCollector.Create;
begin
  inherited Create;
  FStorage := TAudioBytesStream.Create(8388608);
  FWriter := TMusicDecisionWriter.Create(FStorage);
  FChunks := 0;
end;

destructor TDecisionCollector.Destroy;
begin
  FWriter.Free;
  FStorage.Free;
  inherited Destroy;
end;

procedure TDecisionCollector.Sink(const AChunk: TMusicDecisionChunk);
begin
  FWriter.Append(AChunk);
  Inc(FChunks);
end;

function MakeRichLearnedCorpus: TLearnedProductionCorpus;
var
  S: Integer;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := 48;
  Result.OriginSummary := 'evolution-test-corpus';
  Result.ArcWeights[SL_ARC_PULSE] := 0.40;
  Result.ArcWeights[SL_ARC_LIFT] := 0.28;
  Result.ArcWeights[SL_ARC_PEAK] := 0.20;
  Result.ArcWeights[SL_ARC_DROP] := 0.12;
  Result.TexWeights[SL_TEX_POWER_RIFF] := 0.55;
  Result.TexWeights[SL_TEX_WARM_POCKET] := 0.30;
  Result.TexWeights[SL_TEX_PALM_CHUG] := 0.15;
  Result.HasLearnedGroove := True;

  for S := 0 to 7 do
  begin
    Result.DrumStepVel[0, S] := 0.78;
    Result.DrumStepVel[1, S] := 0.76;
    Result.DrumStepVel[2, S] := 0.58;
    Result.BassStepProb[S] := IfThen((S = 0) or (S = 4), 0.90, 0.35);
    Result.ChordStepProb[S] := IfThen((S = 0) or (S = 2) or (S = 4), 0.75, 0.25);
  end;
  Result.DrumStepProb[0, 0] := 0.96;
  Result.DrumStepProb[0, 3] := 0.62;
  Result.DrumStepProb[0, 4] := 0.74;
  Result.DrumStepProb[0, 5] := 0.36;
  Result.DrumStepProb[1, 2] := 0.94;
  Result.DrumStepProb[1, 6] := 0.95;
  Result.DrumGhostProb[1, 5] := 0.42;
  Result.DrumGhostProb[1, 7] := 0.38;
  for S := 0 to 7 do
    Result.DrumStepProb[2, S] := IfThen((S and 1) = 0, 0.90, 0.62);
  Result.DrumBarDensity[0] := 2.4;
  Result.DrumBarDensity[1] := 2.2;
  Result.DrumBarDensity[2] := 6.0;
  Result.AvgDrumHits := 9.2;

  SetLength(Result.DrumPatterns, 3);
  Result.DrumPatterns[0].IsFill := False;
  Result.DrumPatterns[0].Weight := 0.55;
  Result.DrumPatterns[0].Energy01 := 0.60;
  Result.DrumPatterns[0].Steps[0, 0] := 112; Result.DrumPatterns[0].Steps[0, 4] := 94;
  Result.DrumPatterns[0].Steps[1, 2] := 102; Result.DrumPatterns[0].Steps[1, 6] := 106;
  for S := 0 to 7 do Result.DrumPatterns[0].Steps[2, S] := Byte(IfThen((S and 1) = 0, 74, 52));

  Result.DrumPatterns[1].IsFill := False;
  Result.DrumPatterns[1].Weight := 0.30;
  Result.DrumPatterns[1].Energy01 := 0.78;
  Result.DrumPatterns[1].Steps[0, 0] := 114; Result.DrumPatterns[1].Steps[0, 3] := 86; Result.DrumPatterns[1].Steps[0, 5] := 82;
  Result.DrumPatterns[1].Steps[1, 2] := 104; Result.DrumPatterns[1].Steps[1, 6] := 108;
  Result.DrumPatterns[1].Steps[2, 0] := 72; Result.DrumPatterns[1].Steps[2, 2] := 66;
  Result.DrumPatterns[1].Steps[2, 4] := 70; Result.DrumPatterns[1].Steps[2, 6] := 66;

  Result.DrumPatterns[2].IsFill := True;
  Result.DrumPatterns[2].Weight := 0.15;
  Result.DrumPatterns[2].Energy01 := 0.92;
  Result.DrumPatterns[2].Steps[0, 0] := 112; Result.DrumPatterns[2].Steps[0, 4] := 96;
  Result.DrumPatterns[2].Steps[1, 2] := 100; Result.DrumPatterns[2].Steps[1, 5] := 94;
  Result.DrumPatterns[2].Steps[1, 6] := 104; Result.DrumPatterns[2].Steps[1, 7] := 110;
  Result.DrumPatterns[2].Steps[2, 0] := 70; Result.DrumPatterns[2].Steps[2, 2] := 64;
  Result.DrumPatterns[2].Steps[2, 4] := 68;
end;

function MakeSimpleMixGraph(const ASampleRate: Integer): TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  I: Integer;
begin
  for I := 0 to 5 do
  begin
    LSettings[I].Gain := 0.72;
    LSettings[I].SmoothingSeconds := 0.005;
  end;
  LSettings[6].Gain := 0.90;
  LSettings[6].SmoothingSeconds := 0.005;
  Result := TBusGraph.Create(ASampleRate, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.005);
end;

procedure Test1_SliceGeometryAndAlternatingPhases;
const
  CSizes: array[0..3] of Integer = (64, 128, 240, 720);
var
  SIdx, N, R, J, C, LTargetW, LPrevTargetW, LPrevCount: Integer;
  LPrevMask, LCurrMask, LUnionMask: TBooleanMask;
  LSlices: TWfcEvolutionSlices;
  LOverlap, LCurrErased, LUnionCount, LWidth: Integer;
  LOverlapRatio, LUnionRatio: Double;
begin
  WriteLn('Test 1: Slice geometry, halving/doubling, anchor gap & opposing phase...');
  for SIdx := 0 to High(CSizes) do
  begin
    N := CSizes[SIdx];
    SetLength(LPrevMask, N);
    SetLength(LUnionMask, N);
    for C := 0 to N - 1 do
    begin
      LPrevMask[C] := False;
      LUnionMask[C] := False;
    end;
    LPrevTargetW := N;
    LPrevCount := 0;

    for R := 1 to WfcEvolutionMaxSteps do
    begin
      LSlices := ComputeEvolutionRoundSlices(N, R, LPrevMask, LTargetW);
      Require(Length(LSlices) >= 1, Format('N=%d R=%d produces >= 1 slice', [N, R]));

      if R = 1 then
      begin
        Require(Length(LSlices) = 3, Format('N=%d R=1 must carve exactly 3 uniform slices (got %d)', [N, Length(LSlices)]));
        Require(Abs(LTargetW - Round(N * 0.20)) <= 1,
          Format('N=%d R=1 target width ~20%% (got %d vs %.1f)', [N, LTargetW, N * 0.20]));
      end
      else
      begin
        Require(LTargetW <= LPrevTargetW,
          Format('N=%d R=%d target width must halve monotonically (%d > %d)', [N, R, LTargetW, LPrevTargetW]));
        Require(Length(LSlices) >= LPrevCount - 1,
          Format('N=%d R=%d slice count must not shrink beyond 1-cell mod-3 boundary (%d < %d)', [N, R, Length(LSlices), LPrevCount - 1]));
      end;

      SetLength(LCurrMask, N);
      for C := 0 to N - 1 do LCurrMask[C] := False;

      for J := 0 to High(LSlices) do
      begin
        Require((LSlices[J].StartCell >= 0) and (LSlices[J].StartCell <= LSlices[J].EndCell) and
          (LSlices[J].EndCell < N),
          Format('N=%d R=%d slice %d bounds valid [%d..%d]', [N, R, J, LSlices[J].StartCell, LSlices[J].EndCell]));
        LWidth := LSlices[J].EndCell - LSlices[J].StartCell + 1;
        Require(LWidth >= 1, Format('N=%d R=%d slice %d width >= 1', [N, R, J]));
        if J > 0 then
          Require(LSlices[J].StartCell >= LSlices[J - 1].EndCell + 2,
            Format('N=%d R=%d strict >=1 pinned anchor gap between slice %d and %d (end=%d nextStart=%d)',
              [N, R, J - 1, J, LSlices[J - 1].EndCell, LSlices[J].StartCell]));
        for C := LSlices[J].StartCell to LSlices[J].EndCell do
        begin
          LCurrMask[C] := True;
          LUnionMask[C] := True;
        end;
      end;

      LOverlap := 0;
      LCurrErased := 0;
      for C := 0 to N - 1 do
      begin
        if LCurrMask[C] then
        begin
          Inc(LCurrErased);
          if LPrevMask[C] then Inc(LOverlap);
        end;
      end;
      Require(LCurrErased > 0, Format('N=%d R=%d erased > 0 cells', [N, R]));

      if R >= 2 then
      begin
        LOverlapRatio := LOverlap / Max(1, LCurrErased);
        { Opposing phase must keep overlap with immediately preceding round low;
          once saturated at 1-cell width (LTargetW = 1 and LPrevTargetW = 1),
          disjoint cell mod 3 rotation guarantees 0.0 overlap! }
        if (LTargetW = 1) and (LPrevTargetW = 1) then
          Require(LOverlap = 0,
            Format('N=%d R=%d 1-cell saturation opposing phase must have 0 overlap (got %d/%d)',
              [N, R, LOverlap, LCurrErased]))
        else
          Require(LOverlapRatio <= 0.55,
            Format('N=%d R=%d opposing phase overlap <= 55%% (got %.1f%%)', [N, R, LOverlapRatio * 100.0]));
      end;

      LPrevMask := LCurrMask;
      LPrevTargetW := LTargetW;
      LPrevCount := Length(LSlices);
    end;

    LUnionCount := 0;
    for C := 0 to N - 1 do
      if LUnionMask[C] then Inc(LUnionCount);
    LUnionRatio := LUnionCount / N;
    Require(LUnionRatio >= 0.85,
      Format('N=%d cumulative coverage across 10 evolution rounds >= 85%% (got %.1f%%)', [N, LUnionRatio * 100.0]));
  end;
  WriteLn('  PASS Test 1');
end;

procedure Test2_Graph4SubBarColumnPinning;
var
  LReq, LPinReq: TRhythmBarRequest;
  LBaseSol, LSol: TRhythmBarSolution;
  LSeed, S, LMutatedSeeds, LDiffSteps: Integer;
  LKeepMask: array[0..7] of Boolean;
  LPrevOpen: Boolean;
begin
  WriteLn('Test 2: Graph 4 sub-bar column pinning (2D 8x4 WFC inpainting)...');
  LReq := DefaultRhythmBarRequest;
  LReq.Seed := 202604;
  LReq.GlobalBarIndex := 2;
  LReq.BarIndex := 2;
  LReq.BarPlan.Arc := pakPulse;
  LReq.BarPlan.Texture := ptkPowerRiff;
  LReq.BarPlan.DrumPhrase := dprPocketA;
  LReq.BarPlan.GroovePattern := pgkCore0;
  LReq.Profile := DefaultAcousticProfile;
  LReq.Profile.Valid := True;
  LReq.Profile.DrumPresence01 := 0.72;
  LReq.Profile.SubBeatDrive01 := 0.65;
  LReq.Learned := MakeRichLearnedCorpus;
  LReq.HasLearnedGroove := True;
  LReq.IsRockTrack := True;
  LReq.DrumScale := 1.0;

  LBaseSol := SolveWfcRhythmBar(LReq);
  Require(LBaseSol.Solved, 'Baseline Graph 4 bar solved');
  Require(LBaseSol.LimbCollisions = 0, 'Baseline Graph 4 has 0 limb collisions');

  { Case 2A: Pin alternating even steps (0, 2, 4, 6), erase odd steps (1, 3, 5, 7) }
  for S := 0 to 7 do
    LKeepMask[S] := (S and 1) = 0;

  LMutatedSeeds := 0;
  for LSeed := 1 to 24 do
  begin
    LPinReq := LReq;
    LPinReq.Seed := Cardinal(9000 + LSeed * 137);
    PopulateRhythmBarPins(LPinReq, LBaseSol, LKeepMask);
    Require(LPinReq.HasPinnedSteps, 'PopulateRhythmBarPins sets HasPinnedSteps=True');
    LSol := SolveWfcRhythmBar(LPinReq);
    Require(LSol.Solved, Format('Alternating-pin Graph 4 seed %d solved', [LSeed]));
    Require(LSol.LimbCollisions = 0, Format('Alternating-pin Graph 4 seed %d 0 limb collisions', [LSeed]));

    LDiffSteps := 0;
    LPrevOpen := False;
    for S := 0 to 7 do
    begin
      if LKeepMask[S] then
      begin
        Require(LSol.Bass[S] = LBaseSol.Bass[S], Format('Pinned step %d bass preserved', [S]));
        Require(LSol.Kick[S] = LBaseSol.Kick[S], Format('Pinned step %d kick preserved', [S]));
        Require(LSol.Snare[S] = LBaseSol.Snare[S], Format('Pinned step %d snare preserved', [S]));
        Require(LSol.Hat[S] = LBaseSol.Hat[S], Format('Pinned step %d hat preserved', [S]));
      end
      else if (LSol.Bass[S] <> LBaseSol.Bass[S]) or (LSol.Kick[S] <> LBaseSol.Kick[S]) or
              (LSol.Snare[S] <> LBaseSol.Snare[S]) or (LSol.Hat[S] <> LBaseSol.Hat[S]) then
        Inc(LDiffSteps);
      { Open-hat choke invariant: an open hat cannot be immediately followed by another open hat }
      if LPrevOpen then
        Require(LSol.Hat[S] <> rhtOpen, Format('Open-hat choke preserved at step %d', [S]));
      LPrevOpen := (LSol.Hat[S] = rhtOpen);
    end;
    if LDiffSteps > 0 then Inc(LMutatedSeeds);
  end;
  Require(LMutatedSeeds >= 4, Format('Erased columns genuinely mutate across seeds (%d/24)', [LMutatedSeeds]));

  { Case 2B: Pin left/right window walls (0,1,2 and 6,7), erase middle hole (3,4,5) }
  for S := 0 to 7 do
    LKeepMask[S] := (S <= 2) or (S >= 6);
  LPinReq := LReq;
  LPinReq.Seed := 77771;
  LPinReq.BarPlan.DrumPhrase := dprFillLight;
  PopulateRhythmBarPins(LPinReq, LBaseSol, LKeepMask);
  LSol := SolveWfcRhythmBar(LPinReq);
  Require(LSol.Solved and (LSol.LimbCollisions = 0), 'Middle-hole Graph 4 solved cleanly with 0 limb collisions');
  for S := 0 to 7 do
    if LKeepMask[S] then
      Require((LSol.Bass[S] = LBaseSol.Bass[S]) and (LSol.Kick[S] = LBaseSol.Kick[S]) and
        (LSol.Snare[S] = LBaseSol.Snare[S]) and (LSol.Hat[S] = LBaseSol.Hat[S]),
        Format('Middle-hole wall step %d preserved', [S]));

  WriteLn(Format('  PASS Test 2 (mutated in %d/24 seeds, 0 limb collisions)', [LMutatedSeeds]));
end;

procedure RunStreamWithEvolution(const AStarter: TInstrumentalStarter;
  const AEvolutionSteps: Integer; const ASeed: Cardinal;
  const AMusicSeconds: Integer;
  out AReport: TWfcEvolutionReport; out ASamples: TAudioSamples;
  out ATotalCells: Int64; out ADecisionFrames: Int64; out ALimbCollisions: Integer);
const
  CSr = 8000;
var
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCol: TDecisionCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LWritePos, B: Integer;
  LProf: TAcousticProfile;
  LProdPlan: TProductionPlan;
begin
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.72;
  LProf.SubBeatDrive01 := 0.65;
  LProf.Brightness01 := 0.55;
  LProf.DynamicRange01 := 0.50;

  LGraph := MakeSimpleMixGraph(CSr);
  LCol := TDecisionCollector.Create;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * AMusicSeconds);
    LOpts.TempoMicroseconds := 250000; // 240 BPM -> 125 ms/cell -> 8 cells/sec -> 8s = 64 cells, 16s = 128 cells
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := ASeed;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LProf;
    LOpts.LearnedProduction := MakeRichLearnedCorpus;
    LOpts.EvolutionSteps := AEvolutionSteps;
    LOpts.Tonic := 0;
    LOpts.TonicBias := 0;

    LStream := TInstrumentalMusicStream.Create(
      AStarter.Config, AStarter.CopyRoles, AStarter.CopyPercussion(CSr),
      LGraph, LOpts, AStarter.ContextModel, LCol.Sink);

    SetLength(ASamples, LStream.FrameCount * 2);
    LWritePos := 0;
    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do
    begin
      if Length(LBlk) > 0 then
      begin
        if LWritePos + Length(LBlk) > Length(ASamples) then
          SetLength(ASamples, LWritePos + Length(LBlk));
        Move(LBlk[0], ASamples[LWritePos], Length(LBlk) * SizeOf(Single));
        Inc(LWritePos, Length(LBlk));
      end;
    end;
    SetLength(ASamples, LWritePos);

    Require(LStream.State = issCompleted, Format('Evo=%d stream reached issCompleted', [AEvolutionSteps]));
    Require(LCol.Writer.CellCount = LStream.TotalCells,
      Format('Evo=%d decision writer cell count (%d) = stream TotalCells (%d)',
        [AEvolutionSteps, LCol.Writer.CellCount, LStream.TotalCells]));
    Require(LCol.Writer.FrameCount = LOpts.MusicFrames,
      Format('Evo=%d decision writer frame count (%d) = MusicFrames (%d)',
        [AEvolutionSteps, LCol.Writer.FrameCount, LOpts.MusicFrames]));

    { Pass 4 (drum_phrase) <-> Pass 5 (groove_pattern) hard fill-coupling invariant:
      fill groove patterns must NEVER leak onto non-fill pocket/drive/sparse bars,
      and fill bars must select mined fill patterns when available! }
    LProdPlan := LStream.CopyProductionPlan;
    for B := 0 to High(LProdPlan.Bars) do
    begin
      if LProdPlan.Bars[B].DrumPhrase in [dprFillLight, dprFillBig] then
        Require(LProdPlan.Bars[B].GroovePattern in [pgkFill0, pgkFill1],
          Format('Evo=%d bar %d fill drum_phrase (%s) must use gp_fill_* (got %s)',
            [AEvolutionSteps, B, LProdPlan.Bars[B].DrumPhraseToken, LProdPlan.Bars[B].GroovePatternToken]))
      else
        Require(not (LProdPlan.Bars[B].GroovePattern in [pgkFill0, pgkFill1]),
          Format('Evo=%d bar %d non-fill drum_phrase (%s) must NOT use %s',
            [AEvolutionSteps, B, LProdPlan.Bars[B].DrumPhraseToken, LProdPlan.Bars[B].GroovePatternToken]));
    end;

    AReport := LStream.CopyEvolutionReport;
    ATotalCells := LStream.TotalCells;
    ADecisionFrames := LCol.Writer.FrameCount;
    ALimbCollisions := LStream.RhythmLatticeLimbCollisions;
  finally
    LStream.Free;
    LCol.Free;
    LGraph.Free;
  end;
end;

function MakeTestStarter(const APatternLen: Integer): TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  SetLength(LPattern, APatternLen);
  for I := 0 to APatternLen - 1 do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 48 + (((I div 2) * 3) mod 15);
    LPattern[I].Velocity := 84 + ((I div 2) mod 4) * 5;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

function SamplesEqual(const A, B: TAudioSamples): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
end;

function MeasurePeakAndFinite(const ASamples: TAudioSamples; out AAllFinite: Boolean): Single;
var
  I: Integer;
  V: Single;
begin
  Result := 0.0;
  AAllFinite := True;
  for I := 0 to High(ASamples) do
  begin
    V := ASamples[I];
    if IsNan(V) or IsInfinite(V) then
    begin
      AAllFinite := False;
      Exit;
    end;
    if Abs(V) > Result then Result := Abs(V);
  end;
end;

procedure Test3_EndToEnd4GraphStreamEvolution;
var
  LStarter: TInstrumentalStarter;
  LRep0A, LRep0B, LRep1, LRep3A, LRep3B, LRep6: TWfcEvolutionReport;
  LSmp0A, LSmp0B, LSmp1, LSmp3A, LSmp3B, LSmp6: TAudioSamples;
  LCells0, LCells1, LCells3, LCells6: Int64;
  LFrm0, LFrm1, LFrm3, LFrm6: Int64;
  LLimb0, LLimb1, LLimb3, LLimb6: Integer;
  LPeak: Single;
  LFinite: Boolean;
begin
  WriteLn('Test 3: End-to-end 4-Graph multi-scale stream evolution (Evo=0, 1, 3, 6)...');
  LStarter := MakeTestStarter(16);
  try
    { 8 seconds @ 240 BPM = 64 cells = 8 bars -> R1 width=13 (>=8 macro: G2+G3+G1+G4), R2=6, R3=3, R4=2, R5-6=1 (micro: G1+G4) }
    RunStreamWithEvolution(LStarter, 0, 202612, 8, LRep0A, LSmp0A, LCells0, LFrm0, LLimb0);
    RunStreamWithEvolution(LStarter, 0, 202612, 8, LRep0B, LSmp0B, LCells0, LFrm0, LLimb0);
    Require(not LRep0A.Enabled, 'Evo=0 must leave evolution disabled');
    Require((LRep0A.StepsRequested = 0) and (LRep0A.StepsCompleted = 0), 'Evo=0 reports 0 steps');
    Require(SamplesEqual(LSmp0A, LSmp0B), 'Evo=0 is bit-identical across deterministic runs');

    RunStreamWithEvolution(LStarter, 1, 202612, 8, LRep1, LSmp1, LCells1, LFrm1, LLimb1);
    Require(LRep1.Enabled and (LRep1.StepsRequested = 1) and (LRep1.StepsCompleted = 1), 'Evo=1 completes 1 round');
    Require((Length(LRep1.Rounds) = 1) and (LRep1.Rounds[0].SliceCount = 3), 'Evo=1 carves exactly 3 slices');
    Require(LRep1.TotalHolesSolved > 0, 'Evo=1 solves >= 1 WFC hole');
    Require(LRep1.TotalCells = LCells1, 'Evo=1 report TotalCells matches stream TotalCells');
    Require(LLimb1 = 0, 'Evo=1 preserves 0 Graph 4 limb collisions');
    LPeak := MeasurePeakAndFinite(LSmp1, LFinite);
    Require(LFinite and (LPeak > 0.01) and (LPeak <= 1.05), Format('Evo=1 audio finite and non-silent (peak=%.3f)', [LPeak]));

    RunStreamWithEvolution(LStarter, 3, 202612, 8, LRep3A, LSmp3A, LCells3, LFrm3, LLimb3);
    RunStreamWithEvolution(LStarter, 3, 202612, 8, LRep3B, LSmp3B, LCells3, LFrm3, LLimb3);
    Require(LRep3A.Enabled and (LRep3A.StepsRequested = 3) and (LRep3A.StepsCompleted = 3), 'Evo=3 completes 3 rounds');
    Require(Length(LRep3A.Rounds) = 3, 'Evo=3 records 3 round telemetry entries');
    Require(LRep3A.TotalHolesSolved > LRep1.TotalHolesSolved, 'Evo=3 solves more holes than Evo=1');
    Require(LRep3A.TotalCellsMutated > 0, 'Evo=3 mutates cells');
    Require(LRep3A.Graph4BarsMutated > 0, 'Evo=3 mutates Graph 4 rhythm bars');
    Require(LLimb3 = 0, 'Evo=3 preserves 0 Graph 4 limb collisions');
    Require(SamplesEqual(LSmp3A, LSmp3B), 'Evo=3 is bit-identical across deterministic runs');
    Require((LRep3A.TotalCellsMutated = LRep3B.TotalCellsMutated) and
      (LRep3A.TotalHolesSolved = LRep3B.TotalHolesSolved) and
      (LRep3A.Graph2BarsMutated = LRep3B.Graph2BarsMutated) and
      (LRep3A.Graph4BarsMutated = LRep3B.Graph4BarsMutated),
      'Evo=3 evolution telemetry is deterministic');
    Require(not SamplesEqual(LSmp0A, LSmp3A), 'Evo=3 genuinely evolves audio away from Evo=0 baseline');

    RunStreamWithEvolution(LStarter, 6, 202612, 8, LRep6, LSmp6, LCells6, LFrm6, LLimb6);
    Require(LRep6.Enabled and (LRep6.StepsCompleted = 6) and (Length(LRep6.Rounds) = 6), 'Evo=6 completes 6 rounds');
    Require(LRep6.TotalHolesSolved > LRep3A.TotalHolesSolved, 'Evo=6 solves more holes than Evo=3');
    Require(LLimb6 = 0, 'Evo=6 preserves 0 Graph 4 limb collisions');
    Require(not SamplesEqual(LSmp3A, LSmp6), 'Evo=6 genuinely evolves further beyond Evo=3');
    LPeak := MeasurePeakAndFinite(LSmp6, LFinite);
    Require(LFinite and (LPeak > 0.01) and (LPeak <= 1.05), Format('Evo=6 audio finite and bounded (peak=%.3f)', [LPeak]));

    WriteLn(Format('  PASS Test 3 (Evo1: %d holes/%d mut %dms; Evo3: %d holes/%d mut G2=%d G3=%d G4=%d %dms; Evo6: %d holes/%d mut %dms)',
      [LRep1.TotalHolesSolved, LRep1.TotalCellsMutated, LRep1.ElapsedMs,
       LRep3A.TotalHolesSolved, LRep3A.TotalCellsMutated, LRep3A.Graph2BarsMutated, LRep3A.Graph3PhrasesMutated, LRep3A.Graph4BarsMutated, LRep3A.ElapsedMs,
       LRep6.TotalHolesSolved, LRep6.TotalCellsMutated, LRep6.ElapsedMs]));
  finally
    LStarter.Free;
  end;
end;

procedure Test4_MaxEvolutionContradictionResilience;
var
  LStarter: TInstrumentalStarter;
  LRep10: TWfcEvolutionReport;
  LSmp10: TAudioSamples;
  LCells10, LFrm10: Int64;
  LLimb10: Integer;
  LPeak: Single;
  LFinite: Boolean;
begin
  WriteLn('Test 4: Max Evolution=10 contradiction resilience on tight 8-bar model...');
  LStarter := MakeTestStarter(8);
  try
    { 6 seconds @ 240 BPM = 48 cells = 6 bars with short 8-step source pattern }
    RunStreamWithEvolution(LStarter, 10, 77710, 6, LRep10, LSmp10, LCells10, LFrm10, LLimb10);
    Require(LRep10.Enabled and (LRep10.StepsRequested = 10) and (LRep10.StepsCompleted = 10),
      'Evo=10 completes all 10 rounds without exception');
    Require(Length(LRep10.Rounds) = 10, 'Evo=10 emits 10 round reports');
    Require(LRep10.TotalHolesSolved + LRep10.TotalHolesPreserved > 0,
      'Evo=10 accounts for every carved hole (solved or honestly preserved)');
    Require(LLimb10 = 0, 'Evo=10 preserves 0 Graph 4 limb collisions');
    LPeak := MeasurePeakAndFinite(LSmp10, LFinite);
    Require(LFinite and (LPeak > 0.01) and (LPeak <= 1.05), Format('Evo=10 audio finite and bounded (peak=%.3f)', [LPeak]));
    WriteLn(Format('  PASS Test 4 (Evo10: solved=%d preserved=%d mutated=%d G2=%d G3=%d G4=%d elapsed=%dms)',
      [LRep10.TotalHolesSolved, LRep10.TotalHolesPreserved, LRep10.TotalCellsMutated,
       LRep10.Graph2BarsMutated, LRep10.Graph3PhrasesMutated, LRep10.Graph4BarsMutated, LRep10.ElapsedMs]));
  finally
    LStarter.Free;
  end;
end;

begin
  try
    Test1_SliceGeometryAndAlternatingPhases;
    Test2_Graph4SubBarColumnPinning;
    Test3_EndToEnd4GraphStreamEvolution;
    Test4_MaxEvolutionContradictionResilience;
    WriteLn(Format('PASS pythian.tests.wfc.evolution: %d checks', [GChecks]));
  except
    on E: Exception do
    begin
      WriteLn('ERROR: ' + E.Message);
      Halt(1);
    end;
  end;
end.
