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

program pythian.tests.v53.learner.regression;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  DateUtils,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.hash,
  pythian.stream.bytes,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.music.controls,
  pythian.music.decisions,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.pitch.track,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.evolution,
  pythian.wfc.musical.corpus,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream;

type
  TDecisionCollector = class
  private
    FStorage: TAudioBytesStream;
    FWriter: TMusicDecisionWriter;
    FChunks: Integer;
    FHarmAttacks: Integer;
    FHarmHolds: Integer;
    FLeadAttacks: Integer;
    FLeadRests: Integer;
    FTotalCells: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Writer: TMusicDecisionWriter read FWriter;
    property Chunks: Integer read FChunks;
    property HarmAttacks: Integer read FHarmAttacks;
    property HarmHolds: Integer read FHarmHolds;
    property LeadAttacks: Integer read FLeadAttacks;
    property LeadRests: Integer read FLeadRests;
    property TotalCells: Integer read FTotalCells;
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
  FStorage := TAudioBytesStream.Create(16777216);
  FWriter := TMusicDecisionWriter.Create(FStorage);
  FChunks := 0;
  FHarmAttacks := 0;
  FHarmHolds := 0;
  FLeadAttacks := 0;
  FLeadRests := 0;
  FTotalCells := 0;
end;

destructor TDecisionCollector.Destroy;
begin
  FWriter.Free;
  FStorage.Free;
  inherited Destroy;
end;

procedure TDecisionCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  I: Integer;
begin
  FWriter.Append(AChunk);
  Inc(FChunks);
  for I := 0 to High(AChunk.Cells) do
  begin
    Inc(FTotalCells);
    if Length(AChunk.Cells[I].Parts) >= 2 then
    begin
      if AChunk.Cells[I].Parts[1].Action = caAttack then Inc(FHarmAttacks)
      else if AChunk.Cells[I].Parts[1].Action = caHold then Inc(FHarmHolds);
    end;
    if Length(AChunk.Cells[I].Parts) >= 3 then
    begin
      if AChunk.Cells[I].Parts[2].Action = caAttack then Inc(FLeadAttacks)
      else if AChunk.Cells[I].Parts[2].Action = caRest then Inc(FLeadRests);
    end;
  end;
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
    LPattern[I].Note := 52 + (((I div 2) * 3) mod 15);
    LPattern[I].Velocity := 86 + ((I div 2) mod 4) * 4;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

function MakeLegacyAbsorbingStonerCorpus: TLearnedProductionCorpus;
var
  R, C, S: Integer;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := 1622;
  Result.SourceClipCount := 119;
  Result.OriginSummary := 'legacy-bulk-5h-stoner.wav';
  Result.ArcWeights[SL_ARC_PULSE] := 0.92;
  Result.ArcWeights[SL_ARC_LIFT] := 0.03;
  Result.ArcWeights[SL_ARC_PEAK] := 0.03;
  Result.ArcWeights[SL_ARC_DROP] := 0.01;
  Result.ArcWeights[SL_ARC_INTRO] := 0.005;
  Result.ArcWeights[SL_ARC_RESOLVE] := 0.005;
  for R := 0 to StyleArcCount - 1 do
    for C := 0 to StyleArcCount - 1 do
      if R = C then Result.ArcTrans[R, C] := 0.96 else Result.ArcTrans[R, C] := 0.008;

  // Pathological legacy bulk-learned block-diagonal TexTrans (0.99 self-loops, <0.005 off-diag)
  Result.TexWeights[SL_TEX_TRIPLET_GROOVE] := 0.44;
  Result.TexWeights[SL_TEX_HALFTIME_HEAVY] := 0.34;
  Result.TexWeights[SL_TEX_POWER_RIFF] := 0.16;
  Result.TexWeights[SL_TEX_OPEN_WASH] := 0.06;
  for R := 0 to StyleTexCount - 1 do
    for C := 0 to StyleTexCount - 1 do
    begin
      if (R = C) and (Result.TexWeights[R] > 0.0) then
        Result.TexTrans[R, C] := 0.99
      else if (Result.TexWeights[R] > 0.0) and (Result.TexWeights[C] > 0.0) then
        Result.TexTrans[R, C] := 0.002;
    end;
  // Legacy ArcTexCooccur only observed arc_pulse
  Result.ArcTexCooccur[SL_ARC_PULSE, SL_TEX_TRIPLET_GROOVE] := 0.44;
  Result.ArcTexCooccur[SL_ARC_PULSE, SL_TEX_HALFTIME_HEAVY] := 0.34;
  Result.ArcTexCooccur[SL_ARC_PULSE, SL_TEX_POWER_RIFF] := 0.16;
  Result.ArcTexCooccur[SL_ARC_PULSE, SL_TEX_OPEN_WASH] := 0.06;

  Result.HasLearnedGroove := True;
  for S := 0 to 7 do
  begin
    Result.DrumStepVel[0, S] := 0.78;
    Result.DrumStepVel[1, S] := 0.76;
    Result.DrumStepVel[2, S] := 0.56;
    Result.BassStepProb[S] := IfThen((S = 0) or (S = 4), 0.72, 0.25);
    Result.ChordStepProb[S] := 0.12; // Severely compressed legacy chord probabilities
    Result.DrumStepProb[2, S] := IfThen((S and 1) = 0, 0.85, 0.55);
  end;
  Result.DrumStepProb[0, 0] := 0.92;
  Result.DrumStepProb[0, 4] := 0.70;
  Result.DrumStepProb[1, 2] := 0.88;
  Result.DrumStepProb[1, 6] := 0.90;
  Result.DrumBarDensity[0] := 2.2;
  Result.DrumBarDensity[1] := 2.0;
  Result.DrumBarDensity[2] := 5.6;
  Result.AvgDrumHits := 8.5;
  Result.AvgDynamicSpread := 0.12;
end;

function MakeSyntheticBulkGrid(const ABars, AContourKind: Integer;
  const ASparseHoldMode: Boolean; const AProgressionOffset: Integer = 0): TProposedMusicalGrid;
const
  CProgs: array[0..5, 0..3] of Integer = (
    (0, 5, 7, 0),
    (0, 3, 5, 7),
    (2, 7, 0, 9),
    (4, 9, 2, 7),
    (0, 7, 10, 5),
    (5, 0, 7, 2)
  );
var
  LCells, C, B, S, LRootPc, LLeadPitch, LPIdx: Integer;
  LChordAttack, LLeadActive: Boolean;
begin
  Result := Default(TProposedMusicalGrid);
  Result.Version := MusicalProposalVersion;
  Result.Policy := MusicalProposalPolicy;
  Result.SampleRate := 22050;
  Result.TempoMicroseconds := 250000; // 240 BPM -> 1 bar = 1.000 s (<= 30 s per run)
  Result.RoleNames := ['bass', 'harmony-voice', 'lead'];
  Result.RoleOrigins := ['synth-bass', 'synth-harmony', 'synth-lead'];
  LCells := ABars * 8;
  Result.SourceFrames := Int64(ABars) * Result.SampleRate;
  SetLength(Result.Frames, LCells);
  SetLength(Result.Known, LCells);
  SetLength(Result.PitchOrigins, LCells);
  SetLength(Result.Drums, LCells);
  for C := 0 to LCells - 1 do
  begin
    B := C div 8;
    S := C mod 8;
    LPIdx := (AProgressionOffset + (B div 4)) mod 6;
    if ASparseHoldMode then
      LRootPc := CProgs[LPIdx, (B div 2) mod 4]
    else
      LRootPc := CProgs[LPIdx, B mod 4];
    Result.Known[C] := True;
    Result.PitchOrigins[C] := mppPeriodic;
    SetLength(Result.Frames[C], 3);

    // Bass
    if (S = 0) or (S = 4) or ((AContourKind mod 2 = 1) and (S = 6)) then
      Result.Frames[C][0].Action := caAttack
    else
      Result.Frames[C][0].Action := caHold;
    SetLength(Result.Frames[C][0].Tones, 1);
    Result.Frames[C][0].Tones[0].Pitch := 36 + LRootPc;
    Result.Frames[C][0].Tones[0].Velocity := 92;

    // Harmony: either normal rhythmic re-attacks or pathological 94% hold mode
    if ASparseHoldMode then
      LChordAttack := (C = 0) or ((C mod 16) = 0)
    else
      LChordAttack := (S = 0) or ((S = 4) and ((AContourKind and 1) = 1));
    if LChordAttack then
      Result.Frames[C][1].Action := caAttack
    else
      Result.Frames[C][1].Action := caHold;
    SetLength(Result.Frames[C][1].Tones, 3);
    Result.Frames[C][1].Tones[0].Pitch := 48 + LRootPc;
    Result.Frames[C][1].Tones[0].Velocity := 88;
    Result.Frames[C][1].Tones[1].Pitch := 48 + LRootPc + 3 + (AContourKind mod 2);
    Result.Frames[C][1].Tones[1].Velocity := 88;
    Result.Frames[C][1].Tones[2].Pitch := 48 + LRootPc + 7;
    Result.Frames[C][1].Tones[2].Velocity := 88;

    // Lead: distinct melodic silhouettes per AContourKind (or 85% rest in sparse mode)
    if ASparseHoldMode then
      LLeadActive := ((C mod 16) in [0, 3])
    else
    begin
      case (AContourKind mod 6) of
        0: LLeadActive := S in [0, 2, 4, 6];
        1: LLeadActive := S in [0, 1, 3, 5];
        2: LLeadActive := S in [1, 3, 4, 7];
        3: LLeadActive := S in [0, 3, 5, 6];
        4: LLeadActive := S in [0, 2, 3, 7];
      else
        LLeadActive := S in [0, 1, 4, 5, 6];
      end;
    end;
    if LLeadActive then
    begin
      case (AContourKind mod 6) of
        0: LLeadPitch := 60 + LRootPc + ((S * 2) mod 8);
        1: LLeadPitch := 67 + LRootPc - ((S mod 5) * 2);
        2: LLeadPitch := 63 + LRootPc + ((S * 3) mod 10);
        3: LLeadPitch := 60 + LRootPc + IfThen(S < 4, 7, 3);
        4: LLeadPitch := 62 + LRootPc + ((S * 5) mod 12);
      else
        LLeadPitch := 65 + LRootPc - (S mod 4) * 3;
      end;
      while LLeadPitch < 60 do Inc(LLeadPitch, 12);
      while LLeadPitch > 79 do Dec(LLeadPitch, 12);
      Result.Frames[C][2].Action := caAttack;
      SetLength(Result.Frames[C][2].Tones, 1);
      Result.Frames[C][2].Tones[0].Pitch := LLeadPitch;
      Result.Frames[C][2].Tones[0].Velocity := 96;
    end
    else
    begin
      Result.Frames[C][2].Action := caRest;
      Result.Frames[C][2].Tones := nil;
    end;

    Result.Drums[C][0] := Byte(IfThen((S = 0) or (S = 4), 104, 0));
    Result.Drums[C][1] := Byte(IfThen((S = 2) or (S = 6), 108, 0));
    Result.Drums[C][2] := Byte(IfThen((S and 1) = 0, 74, 52));
  end;
end;

function BuildCorpusFromGrid(const AGrid: TProposedMusicalGrid; const AOrder: Integer): TMusicalCorpus;
var
  LSources: TMusicalCorpusSources;
  LSels: TMusicalCorpusSelections;
  LRuns: TMusicalCorpusRuns;
begin
  SetLength(LSources, 1);
  LSources[0] := Default(TMusicalCorpusSource);
  LSources[0].Sha256 := StringOfChar('b', 64);
  LSources[0].OriginIdentity := '';
  LSources[0].GroupId := 'v53';
  LSources[0].SampleRate := AGrid.SampleRate;
  LSources[0].FrameCount := AGrid.SourceFrames;
  LSources[0].TrainingWeight := 1;

  SetLength(LSels, 1);
  LSels[0] := Default(TMusicalCorpusSelection);
  LSels[0].SourceIndex := 0;
  LSels[0].StartFrame := 0;
  LSels[0].EndFrame := AGrid.SourceFrames;

  SetLength(LRuns, 1);
  LRuns[0] := Default(TMusicalCorpusRun);
  LRuns[0].SourceIndex := 0;
  LRuns[0].StartFrame := 0;
  LRuns[0].Grid := AGrid;

  Result := TMusicalCorpus.Create(LSources, LSels, LRuns, AOrder, 2, 65536);
end;

procedure Test1_LIB01_MultiChapterEvolutionSeam;
const
  CSr = 8000;
  CMusicSec = 132; // 132 bars (> 128 -> FProdChapterLen=64 -> 3 chapters: 64 + 64 + 4 bars)
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LCol1, LCol2, LColArt: TDecisionCollector;
  LOpts: TInstrumentalStreamOptions;
  LProf: TAcousticProfile;
  LStream: TInstrumentalMusicStream;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LRep: TWfcEvolutionReport;
  LSeal1, LSeal2, LSealArt: String;
  LExpr: TMusicalExpressions;
  I: Integer;
begin
  WriteLn('Test 1 [LIB-01]: Multi-chapter EvolutionSteps > 0 boundary sync (132 bars = 3 chapters + Evo=4)...'); Flush(Output);
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.72;
  LProf.SubBeatDrive01 := 0.60;
  LProf.Brightness01 := 0.50;
  LProf.DynamicRange01 := 0.45;

  LStarter := MakeTestStarter(8);
  try
    // Case 1A: Standard non-articulated multi-chapter evolution across Ch0->Ch1->Ch2 seams (Evo=1, Run 1 & Run 2 replay)
    LGraph := MakeSimpleMixGraph(CSr);
    LCol1 := TDecisionCollector.Create;
    LStream := nil;
    try
      LOpts := DefaultInstrumentalStreamOptions(CSr * CMusicSec);
      LOpts.TempoMicroseconds := 250000; // 240 BPM -> 8 cells/sec -> 1 bar/sec
      LOpts.TailFrames := CSr div 4;
      LOpts.Seed := 53001;
      LOpts.EnableProductionGraph := True;
      LOpts.AcousticProfile := LProf;
      LOpts.LearnedProduction := MakeLegacyAbsorbingStonerCorpus;
      LOpts.EvolutionSteps := 1;
      LStream := TInstrumentalMusicStream.Create(
        LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
        LGraph, LOpts, LStarter.ContextModel, LCol1.Sink);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      Require(LStream.State = issCompleted, 'LIB-01 Case 1A reached issCompleted across Ch0->Ch1');
      Require(LStream.CurrentChapterIndex >= 2, Format('LIB-01 Case 1A crossed Ch0->Ch1->Ch2 seams (chapter=%d)', [LStream.CurrentChapterIndex]));
      Require(LCol1.Writer.CellCount = LStream.TotalCells,
        Format('LIB-01 Case 1A decision cells (%d) = stream TotalCells (%d)', [LCol1.Writer.CellCount, LStream.TotalCells]));
      Require(LCol1.Writer.FrameCount = LOpts.MusicFrames,
        Format('LIB-01 Case 1A decision frames (%d) = MusicFrames (%d)', [LCol1.Writer.FrameCount, LOpts.MusicFrames]));
      LRep := LStream.CopyEvolutionReport;
      Require(LRep.Enabled and (LRep.StepsCompleted = 1) and (LRep.TotalHolesSolved > 0),
        Format('LIB-01 Case 1A completed multi-chapter evolution (holes=%d)', [LRep.TotalHolesSolved]));
      LSeal1 := LCol1.Writer.Seal;
    finally
      LStream.Free;
      LCol1.Free;
      LGraph.Free;
    end;

    // Deterministic replay verification
    LGraph := MakeSimpleMixGraph(CSr);
    LCol2 := TDecisionCollector.Create;
    LStream := nil;
    try
      LStream := TInstrumentalMusicStream.Create(
        LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
        LGraph, LOpts, LStarter.ContextModel, LCol2.Sink);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      LSeal2 := LCol2.Writer.Seal;
      Require(LSeal1 = LSeal2, 'LIB-01 Case 1A deterministic replay SHA-256 exact match');
    finally
      LStream.Free;
      LCol2.Free;
      LGraph.Free;
    end;

    // Case 1B: Strict articulated (GatePercent=75 -> FHasArticulation=True, FQueue lookahead,
    // real shortened gates through TMusicStream) across the 512-cell evolution seam (132 bars)!
    LGraph := MakeSimpleMixGraph(CSr);
    LColArt := TDecisionCollector.Create;
    LStream := nil;
    try
      LOpts.EnableProductionGraph := False;
      LOpts.EvolutionSteps := 1;
      LOpts.Seed := 53002;
      SetLength(LExpr, 6);
      for I := 0 to 5 do LExpr[I] := DefaultMusicalExpression;
      LExpr[0].GatePercent := 75;
      LExpr[1].GatePercent := 75;
      LExpr[2].GatePercent := 75;
      LStream := TInstrumentalMusicStream.Create(
        LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
        LGraph, LOpts, LStarter.ContextModel, LColArt.Sink, nil, nil, nil, nil, LExpr);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      Require(LStream.State = issCompleted, 'LIB-01 Case 1B articulated multi-chapter reached issCompleted');
      Require(LColArt.Writer.CellCount = LStream.TotalCells, 'LIB-01 Case 1B articulated cell count exact');
      Require(LColArt.Writer.FrameCount = LOpts.MusicFrames, 'LIB-01 Case 1B articulated frame count exact');
      LRep := LStream.CopyEvolutionReport;
      Require(LRep.Enabled and (LRep.StepsCompleted = 1) and (LRep.TotalHolesSolved > 0),
        'LIB-01 Case 1B articulated evolution solved holes cleanly');
      LSealArt := LColArt.Writer.Seal;
      Require(Length(LSealArt) = 64, 'LIB-01 Case 1B articulated decision journal sealed cleanly');
    finally
      LStream.Free;
      LColArt.Free;
      LGraph.Free;
    end;

    // Case 1C: Full 4-round EvolutionSteps=4 production + articulated stream verification (8 bars)
    LGraph := MakeSimpleMixGraph(CSr);
    LColArt := TDecisionCollector.Create;
    LStream := nil;
    try
      LOpts := DefaultInstrumentalStreamOptions(CSr * 8);
      LOpts.TempoMicroseconds := 250000;
      LOpts.TailFrames := CSr div 4;
      LOpts.Seed := 53004;
      LOpts.EnableProductionGraph := True;
      LOpts.AcousticProfile := LProf;
      LOpts.LearnedProduction := MakeLegacyAbsorbingStonerCorpus;
      LOpts.EvolutionSteps := 4;
      LStream := TInstrumentalMusicStream.Create(
        LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
        LGraph, LOpts, LStarter.ContextModel, LColArt.Sink, nil, nil, nil, nil, LExpr);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      LRep := LStream.CopyEvolutionReport;
      Require((LStream.State = issCompleted) and LRep.Enabled and (LRep.StepsCompleted = 4) and
        (LRep.TotalHolesSolved > 0) and (LColArt.Writer.FrameCount = LOpts.MusicFrames),
        Format('LIB-01 Case 1C articulated Evo=4 completed cleanly (holes=%d)', [LRep.TotalHolesSolved]));
    finally
      LStream.Free;
      LColArt.Free;
      LGraph.Free;
    end;

    WriteLn(Format('  PASS Test 1 [LIB-01] (132-bar 3-ch Evo=1 + replay + articulated 3-ch + Evo=4, seal=%s...)',
      [Copy(LSeal1, 1, 12)]));
  finally
    LStarter.Free;
  end;
end;

procedure Test2_LIB08_BulkDiversityAndLegacyRescue;
const
  CSliceRels: array[0..5] of Double = (0.62, 0.96, 1.00, 1.35, 0.68, 1.30);
  CSr = 8000;
var
  LProfs: array[0..5] of TAcousticProfile;
  LGrids: array[0..5] of TProposedMusicalGrid;
  LProds: array[0..5] of TLearnedProductionCorpus;
  LMotifs: array[0..5] of TLearnedMotifBank;
  LWts: array[0..5] of Double;
  LBlendedProd, LLegacy: TLearnedProductionCorpus;
  LBlendedBank: TLearnedMotifBank;
  LNoTempos: TBarTempoObservations;
  LNoFx: TBarFxObservations;
  I, J, B, Ch, LActiveArcs, LDistinctTex, LDistinctArcs, LDropCnt, LPeakCnt, LPulseCnt: Integer;
  LMaxTexDiag, LMaxOffDiagTex, LSimSum: Double;
  LSimPairs: Integer;
  LSeenTex: array[TProductionTextureKind] of Boolean;
  LSeenArc: array[TProductionArcKind] of Boolean;
  LPlan: TProductionPlan;
  LPins: TProductionBarPins;
  LFlatProf: TAcousticProfile;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LMinGain, LMaxGain, LGainDbRange: Double;
begin
  WriteLn('Test 2 [LIB-08]: Bulk-learned diversity, anti-absorbing Markov & legacy 0.99-diagonal rescue...');
  LNoTempos := nil;
  LNoFx := nil;

  // Case 2A: Fresh multi-slice bulk learning across 6 contrasting slices of one recording
  for I := 0 to 5 do
  begin
    LProfs[I] := DefaultAcousticProfile;
    LProfs[I].Valid := True;
    LProfs[I].DrumPresence01 := 0.52;
    LProfs[I].Grit01 := 0.55;
    LProfs[I].GuitarFuzz01 := 0.54;
    LProfs[I].DynamicRange01 := 0.14;
    LProfs[I].TimbreFamily := atfRockGuitar;
    case (I mod 3) of
      0: begin LProfs[I].TripletFeel01 := 0.62; LProfs[I].PulseSubdivision := 3; end;
      1: begin LProfs[I].TripletFeel01 := 0.18; LProfs[I].PulseSubdivision := 2; LProfs[I].SubBeatDrive01 := 0.15; LProfs[I].SpaceTail01 := 0.62; end;
    else
      begin LProfs[I].TripletFeel01 := 0.15; LProfs[I].PulseSubdivision := 2; LProfs[I].SubBeatDrive01 := 0.48; LProfs[I].Punch01 := 0.62; end;
    end;
    LGrids[I] := MakeSyntheticBulkGrid(16, I, False, I);
    LProds[I] := LearnProductionCorpusFromGrid(LGrids[I], LProfs[I], 'five-hour-album.wav',
      LNoTempos, 500000, LNoFx, CSliceRels[I]);
    LMotifs[I] := LearnMotifBankFromGrid(LGrids[I], LProfs[I], 'five-hour-album.wav');
    LWts[I] := 1.0;
  end;

  LBlendedProd := BlendProductionCorpora(LProds, LWts);
  LBlendedBank := BlendMotifBanks(LMotifs, LWts);
  Require(LBlendedProd.Valid, 'LIB-08 Case 2A blended corpus valid');

  LActiveArcs := 0;
  for I := 0 to StyleArcCount - 1 do
    if LBlendedProd.ArcWeights[I] >= 0.05 then Inc(LActiveArcs);
  Require(LActiveArcs >= 3,
    Format('LIB-08 Case 2A cross-window energy preserves >= 3 active arcs (got %d; pulse=%.2f drop=%.2f peak=%.2f)',
      [LActiveArcs, LBlendedProd.ArcWeights[SL_ARC_PULSE], LBlendedProd.ArcWeights[SL_ARC_DROP], LBlendedProd.ArcWeights[SL_ARC_PEAK]]));
  Require(LBlendedProd.ArcWeights[SL_ARC_PULSE] < 0.80,
    Format('LIB-08 Case 2A arc_pulse no longer swallows 95%% (got %.2f)', [LBlendedProd.ArcWeights[SL_ARC_PULSE]]));

  LMaxTexDiag := 0.0;
  LMaxOffDiagTex := 0.0;
  for I := 0 to StyleTexCount - 1 do
    if LBlendedProd.TexWeights[I] >= 0.05 then
    begin
      if LBlendedProd.TexTrans[I, I] > LMaxTexDiag then
        LMaxTexDiag := LBlendedProd.TexTrans[I, I];
      for J := 0 to StyleTexCount - 1 do
        if (I <> J) and (LBlendedProd.TexTrans[I, J] > LMaxOffDiagTex) then
          LMaxOffDiagTex := LBlendedProd.TexTrans[I, J];
    end;
  Require(LMaxTexDiag <= 0.85,
    Format('LIB-08 Case 2A TexTrans diagonals dampened <= 0.85 (got %.3f)', [LMaxTexDiag]));
  Require(LMaxOffDiagTex >= 0.04,
    Format('LIB-08 Case 2A inter-slice TexTrans off-diagonal >= 0.04 (got %.3f)', [LMaxOffDiagTex]));
  Require(LBlendedProd.AvgDynamicSpread >= 0.25,
    Format('LIB-08 Case 2A cross-window AvgDynamicSpread >= 0.25 (got %.3f)', [LBlendedProd.AvgDynamicSpread]));

  Require(Length(LBlendedBank.Motifs) >= 4,
    Format('LIB-08 Case 2A blended motif bank mines >= 4 diverse motifs (got %d)', [Length(LBlendedBank.Motifs)]));
  LSimSum := 0.0;
  LSimPairs := 0;
  for I := 0 to High(LBlendedBank.Motifs) - 1 do
    for J := I + 1 to High(LBlendedBank.Motifs) do
    begin
      LSimSum := LSimSum + Abs(LBlendedBank.Motifs[I].MeanInterval - LBlendedBank.Motifs[J].MeanInterval);
      Inc(LSimPairs);
    end;
  Require(LSimPairs > 0, 'LIB-08 Case 2A motif diversity pairs checked');

  // Case 2B: Legacy saved style with 0.99 TexTrans diagonals & 0.92 arc_pulse & DynamicRange01=0.14
  LLegacy := MakeLegacyAbsorbingStonerCorpus;
  LFlatProf := DefaultAcousticProfile;
  LFlatProf.Valid := True;
  LFlatProf.DynamicRange01 := 0.14;
  LFlatProf.DrumPresence01 := 0.55;
  LFlatProf.Grit01 := 0.56;
  LFlatProf.GuitarFuzz01 := 0.54;
  LFlatProf.TimbreFamily := atfRockGuitar;

  LPins := nil;
  for Ch := 0 to 2 do
  begin
    if Ch > 0 then
    begin
      SetLength(LPins, 1);
      LPins[0] := Default(TProductionBarPin);
      LPins[0].BarIndex := 0;
      if Ch = 1 then
        LPins[0].ArcToken := 'arc_drop'
      else
        LPins[0].ArcToken := 'arc_lift';
    end;
    LPlan := SolveWfcProductionPlan(64, LFlatProf, Cardinal(9900 + Ch * 173), LPins, LLegacy);
    Require(LPlan.Solved and (Length(LPlan.Bars) = 64), Format('LIB-08 Case 2B legacy chapter %d solved', [Ch]));
    FillChar(LSeenTex, SizeOf(LSeenTex), 0);
    FillChar(LSeenArc, SizeOf(LSeenArc), 0);
    LDropCnt := 0; LPeakCnt := 0; LPulseCnt := 0;
    for B := 0 to 63 do
    begin
      LSeenTex[LPlan.Bars[B].Texture] := True;
      LSeenArc[LPlan.Bars[B].Arc] := True;
      if LPlan.Bars[B].Arc = pakDrop then Inc(LDropCnt)
      else if LPlan.Bars[B].Arc = pakPeak then Inc(LPeakCnt)
      else if LPlan.Bars[B].Arc = pakPulse then Inc(LPulseCnt);
    end;
    LDistinctTex := 0;
    for I := Ord(Low(TProductionTextureKind)) to Ord(High(TProductionTextureKind)) do
      if LSeenTex[TProductionTextureKind(I)] then Inc(LDistinctTex);
    LDistinctArcs := 0;
    for I := Ord(Low(TProductionArcKind)) to Ord(High(TProductionArcKind)) do
      if LSeenArc[TProductionArcKind(I)] then Inc(LDistinctArcs);
    Require(LDistinctTex >= 2,
      Format('LIB-08 Case 2B legacy chapter %d breaks 64/64 1-texture trap (got %d textures: %s)',
        [Ch, LDistinctTex, LPlan.TextureSummary]));
    Require(LDistinctArcs >= 3,
      Format('LIB-08 Case 2B legacy chapter %d has >= 3 arcs (got %d: %s)', [Ch, LDistinctArcs, LPlan.ArcSummary]));
    Require((LDropCnt >= 4) and (LPeakCnt >= 4) and (LPulseCnt <= 52),
      Format('LIB-08 Case 2B legacy chapter %d section contrast (drop=%d peak=%d pulse=%d)',
        [Ch, LDropCnt, LPeakCnt, LPulseCnt]));
    WriteLn(Format('    [2B] ch=%d solved tex=%d arcs=%d drop=%d peak=%d pulse=%d',
      [Ch, LDistinctTex, LDistinctArcs, LDropCnt, LPeakCnt, LPulseCnt])); Flush(Output);
  end;

  // Verify live multi-chapter dynamic arc gain contrast (>= 2.0 dB) on legacy flat profile
  LStarter := MakeTestStarter(8);
  LGraph := MakeSimpleMixGraph(CSr);
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 80);
    LOpts.TempoMicroseconds := 250000;
    LOpts.TailFrames := CSr div 4;
    LOpts.Seed := 53088;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LFlatProf;
    LOpts.LearnedProduction := LLegacy;
    LOpts.LearnedMotifs := LBlendedBank;
    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel);
    LMinGain := 1e9;
    LMaxGain := 0.0;
    while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do
    begin
      if LStream.CurrentArcGain < LMinGain then LMinGain := LStream.CurrentArcGain;
      if LStream.CurrentArcGain > LMaxGain then LMaxGain := LStream.CurrentArcGain;
    end;
    LGainDbRange := 20.0 * Log10(Max(1e-6, LMaxGain) / Max(1e-6, LMinGain));
    Require(LGainDbRange >= 2.0,
      Format('LIB-08 live multi-chapter dynamic arc gain range >= 2.0 dB (got %.2f dB)', [LGainDbRange]));
    WriteLn(Format('  PASS Test 2 [LIB-08] (bulk arcs=%d maxTexDiag=%.2f offDiag=%.2f dynGain=%.2fdB)',
      [LActiveArcs, LMaxTexDiag, LMaxOffDiagTex, LGainDbRange]));
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure Test3_LIB06_HarmonyReattackAndLeadDensity;
const
  CAudioSr = 22050;
  CStreamSr = 8000;
  CMelodyFreqs: array[0..3] of Double = (261.6256, 293.6648, 329.6276, 349.2282); // C4, D4, E4, F4 (all < 390 Hz!)
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  I, LTotalFrames, LCell, LNoteIdx, LLowLeadHits, LExtractHarmAttacks: Integer;
  LT, LLocalT, LBarT, LChordEnv, LLeadEnv, LSig: Double;
  LSparseGrid: TProposedMusicalGrid;
  LCorpus: TMusicalCorpus;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LColLogical, LColPerf: TDecisionCollector;
  LOpts: TInstrumentalStreamOptions;
  LProf: TAcousticProfile;
  LProdCorp: TLearnedProductionCorpus;
  LMotifBank: TLearnedMotifBank;
  LStream: TInstrumentalMusicStream;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LPhrPlan: TPhrasePlan;
  LMutedPhrases: Integer;
begin
  WriteLn('Test 3 [LIB-06]: Harmony re-articulation & C4-F#4 lead density (extraction + legacy WFC)...');

  // Case 3A: Synthesize 4.0 s stereo compressed mix with C4-F4 melody (<390 Hz!) + re-articulated chords
  LTotalFrames := CAudioSr * 4;
  SetLength(LSamples, LTotalFrames * 2);
  for I := 0 to LTotalFrames - 1 do
  begin
    LT := Double(I) / Double(CAudioSr);
    LBarT := LT - Floor(LT / 2.0) * 2.0; // 2-second bar @ 120 BPM
    // Compressed chord pad with rhythmic bar re-articulation (shallow dynamic dip + bright attack)
    LChordEnv := 0.24 + 0.14 * Exp(-LBarT * 5.0);
    // C4..F4 singing lead changing every 0.5 s (half-note) with soft breathing gap
    LNoteIdx := Trunc(LT / 0.5) mod 4;
    LLocalT := LT - Floor(LT / 0.5) * 0.5;
    if LLocalT < 0.42 then
      LLeadEnv := 0.34 * Min(1.0, LLocalT / 0.02)
    else
      LLeadEnv := 0.0;
    LSig :=
      0.16 * Sin(2.0 * Pi * 65.4064 * LT) +                                 // C2 bass
      LChordEnv * (0.35 * Sin(2.0 * Pi * 130.8128 * LT) +                   // C3
                   0.30 * Sin(2.0 * Pi * 195.9977 * LT) +                   // G3
                   0.18 * Exp(-LBarT * 9.0) * Sin(2.0 * Pi * 523.2511 * LT)) + // harmonic strum transient
      LLeadEnv * Sin(2.0 * Pi * CMelodyFreqs[LNoteIdx] * LT);               // C4..F4 lead (<390 Hz!)
    // Soft compression limiter simulating mastered recording
    LSig := Tanh(LSig * 1.45) * 0.65;
    LSamples[I * 2] := LSig;
    LSamples[I * 2 + 1] := LSig;
  end;

  LClip := TAudioClip.Create(CAudioSr, 2, LSamples);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, CAudioSr, LTotalFrames, 500000);
    LLowLeadHits := 0;
    LExtractHarmAttacks := 0;
    for LCell := 0 to High(LGrid.Frames) do
    begin
      if not LGrid.Known[LCell] then Continue;
      if (Length(LGrid.Frames[LCell]) >= 2) and (LGrid.Frames[LCell][1].Action = caAttack) then
        Inc(LExtractHarmAttacks);
      if (Length(LGrid.Frames[LCell]) >= 3) and (LGrid.Frames[LCell][2].Action <> caRest) and
         (Length(LGrid.Frames[LCell][2].Tones) > 0) and
         (LGrid.Frames[LCell][2].Tones[0].Pitch in [60..66]) then
        Inc(LLowLeadHits);
    end;
    Require(LLowLeadHits >= 4,
      Format('LIB-06 Case 3A extraction detects C4-F#4 (<390Hz) lead notes (got %d cells)', [LLowLeadHits]));
    Require(LExtractHarmAttacks >= 2,
      Format('LIB-06 Case 3A extraction re-articulates compressed harmony (got %d attacks)', [LExtractHarmAttacks]));
  finally
    LClip.Free;
  end;

  // Case 3B: Legacy 94%-hold / 85%-lead-rest WFC corpus + low ChordStepProb + high Tacet weight
  LSparseGrid := MakeSyntheticBulkGrid(28, 0, True, 0);
  LCorpus := BuildCorpusFromGrid(LSparseGrid, 2);
  LStarter := MakeTestStarter(16);
  LGraph := MakeSimpleMixGraph(CStreamSr);
  LColLogical := TDecisionCollector.Create;
  LColPerf := TDecisionCollector.Create;
  LStream := nil;
  try
    LProf := DefaultAcousticProfile;
    LProf.Valid := True;
    LProf.DrumPresence01 := 0.55;
    LProf.Grit01 := 0.25;
    LProf.DynamicRange01 := 0.22;
    LProf.TimbreFamily := atfElectronicSynth; // Exercise universal non-rock corpus chord path too!

    LProdCorp := MakeLegacyAbsorbingStonerCorpus;
    LProdCorp.TexWeights[SL_TEX_TRIPLET_GROOVE] := 0.0;
    LProdCorp.TexWeights[SL_TEX_HALFTIME_HEAVY] := 0.0;
    LProdCorp.TexWeights[SL_TEX_POWER_RIFF] := 0.0;
    LProdCorp.TexWeights[SL_TEX_WARM_POCKET] := 0.65;
    LProdCorp.TexWeights[SL_TEX_OPEN_WASH] := 0.35;

    LMotifBank := LearnMotifBankFromGrid(MakeSyntheticBulkGrid(16, 0, False, 0), LProf, 'legacy-sparse');
    // Simulate legacy sparse audio extraction where 72% of phrases looked tacet
    LMotifBank.DensityWeights[SL_DENS_TACET] := 0.72;
    LMotifBank.DensityWeights[SL_DENS_SPARSE_SING] := 0.16;
    LMotifBank.DensityWeights[SL_DENS_LYRICAL_HOOK] := 0.08;
    LMotifBank.DensityWeights[SL_DENS_DRIVING_PEAK] := 0.04;

    LOpts := DefaultInstrumentalStreamOptions(CStreamSr * 32);
    LOpts.TempoMicroseconds := 250000; // 32 bars = 256 cells
    LOpts.TailFrames := CStreamSr div 4;
    LOpts.Seed := 53066;
    LOpts.ContextBinding := icbChordRhythm;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := LProf;
    LOpts.LearnedProduction := LProdCorp;
    LOpts.LearnedMotifs := LMotifBank;

    LStream := TInstrumentalMusicStream.Create(
      LCorpus.Config, LStarter.CopyRoles, LCorpus.CopyPercussion(CStreamSr),
      LGraph, LOpts, LCorpus.ContextModel, LColLogical.Sink);
    LStream.SetPerformedDecisionSink(LColPerf.Sink);
    while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;

    Require(LStream.State = issCompleted, 'LIB-06 Case 3B sparse corpus stream completed');
    Require(LColLogical.HarmAttacks >= 12,
      Format('LIB-06 Case 3B Graph 1 anti-sustain-trap prevents 100%% hold collapse (logical harm attacks=%d / %d cells)',
        [LColLogical.HarmAttacks, LColLogical.TotalCells]));
    Require(LColPerf.HarmAttacks >= 16,
      Format('LIB-06 Case 3B performed harmony re-articulates cleanly (performed harm attacks=%d / %d cells)',
        [LColPerf.HarmAttacks, LColPerf.TotalCells]));
    Require(LColPerf.LeadAttacks >= 16,
      Format('LIB-06 Case 3B lead density recovered despite 72%% legacy tacet weight (performed lead attacks=%d)',
        [LColPerf.LeadAttacks]));

    LPhrPlan := LStream.CopyPhrasePlan;
    LMutedPhrases := 0;
    for I := 0 to High(LPhrPlan.Phrases) do
      if (LPhrPlan.Phrases[I].Role = prBreath) or (LPhrPlan.Phrases[I].Density = pcdTacet) then
        Inc(LMutedPhrases);
    Require(LMutedPhrases * 100 <= Length(LPhrPlan.Phrases) * 60,
      Format('LIB-06 Case 3B Graph 3 muted phrases bounded <= 60%% (got %d/%d)',
        [LMutedPhrases, Length(LPhrPlan.Phrases)]));

    WriteLn(Format('  PASS Test 3 [LIB-06] (extract lowLead=%d harmAtt=%d; WFC logicalHarm=%d perfHarm=%d perfLead=%d mutedPhr=%d/%d)',
      [LLowLeadHits, LExtractHarmAttacks, LColLogical.HarmAttacks, LColPerf.HarmAttacks,
       LColPerf.LeadAttacks, LMutedPhrases, Length(LPhrPlan.Phrases)]));
  finally
    LStream.Free;
    LColPerf.Free;
    LColLogical.Free;
    LGraph.Free;
    LStarter.Free;
    LCorpus.Free;
  end;
end;

procedure Test4_LIB02_CachedAnchorGraphParityAndSpeedup;
const
  CSr = 8000;
var
  LSmallGrid, LBigGrid: TProposedMusicalGrid;
  LCorpus: TMusicalCorpus;
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LColA, LColB: TDecisionCollector;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LBlk, LSmpA, LSmpB: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LSealA, LSealB: String;
  LT0: TDateTime;
  LMsCached, LMsUncached: Int64;
  LPos, I: Integer;
  LSpeedup: Double;
begin
  WriteLn('Test 4 [LIB-02]: Cached Graph 1 reuse bit-exact parity + multi-segment speedup...');

  // Part 4A: Bit-exact replay parity (cached vs uncached) on icbChordRhythm corpus
  LSmallGrid := MakeSyntheticBulkGrid(8, 0, False, 0);
  LCorpus := BuildCorpusFromGrid(LSmallGrid, 2);
  LStarter := MakeTestStarter(16);
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 32);
    LOpts.TempoMicroseconds := 250000; // 32 bars = 256 cells = 16 segments
    LOpts.TailFrames := CSr div 4;
    LOpts.Seed := 53022;
    LOpts.ContextBinding := icbChordRhythm;
    LOpts.EnableProductionGraph := False;

    // Run A: Cached FAnchorGraph
    LGraph := MakeSimpleMixGraph(CSr);
    LColA := TDecisionCollector.Create;
    LStream := nil;
    try
      LOpts.DisableAnchorGraphCache := False;
      LStream := TInstrumentalMusicStream.Create(
        LCorpus.Config, LStarter.CopyRoles, LCorpus.CopyPercussion(CSr),
        LGraph, LOpts, LCorpus.ContextModel, LColA.Sink);
      SetLength(LSmpA, LStream.FrameCount * 2);
      LPos := 0;
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do
      begin
        if Length(LBlk) > 0 then
        begin
          if LPos + Length(LBlk) > Length(LSmpA) then SetLength(LSmpA, LPos + Length(LBlk));
          Move(LBlk[0], LSmpA[LPos], Length(LBlk) * SizeOf(Single));
          Inc(LPos, Length(LBlk));
        end;
      end;
      SetLength(LSmpA, LPos);
      LSealA := LColA.Writer.Seal;
    finally
      LStream.Free;
      LColA.Free;
      LGraph.Free;
    end;

    // Run B: Uncached fresh BuildWfcMusicVoicesSegmentGraph per segment
    LGraph := MakeSimpleMixGraph(CSr);
    LColB := TDecisionCollector.Create;
    LStream := nil;
    try
      LOpts.DisableAnchorGraphCache := True;
      LStream := TInstrumentalMusicStream.Create(
        LCorpus.Config, LStarter.CopyRoles, LCorpus.CopyPercussion(CSr),
        LGraph, LOpts, LCorpus.ContextModel, LColB.Sink);
      SetLength(LSmpB, LStream.FrameCount * 2);
      LPos := 0;
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do
      begin
        if Length(LBlk) > 0 then
        begin
          if LPos + Length(LBlk) > Length(LSmpB) then SetLength(LSmpB, LPos + Length(LBlk));
          Move(LBlk[0], LSmpB[LPos], Length(LBlk) * SizeOf(Single));
          Inc(LPos, Length(LBlk));
        end;
      end;
      SetLength(LSmpB, LPos);
      LSealB := LColB.Writer.Seal;
    finally
      LStream.Free;
      LColB.Free;
      LGraph.Free;
    end;

    Require(LSealA = LSealB,
      Format('LIB-02 bit-exact decision SHA-256 parity (%s vs %s)', [Copy(LSealA, 1, 16), Copy(LSealB, 1, 16)]));
    Require(Length(LSmpA) = Length(LSmpB), 'LIB-02 exact audio sample count parity');
    for I := 0 to High(LSmpA) do
      if LSmpA[I] <> LSmpB[I] then
        Require(False, Format('LIB-02 audio sample %d differs between cached and uncached', [I]));
  finally
    LStarter.Free;
    LCorpus.Free;
  end;

  // Part 4B: Wall-clock speedup benchmark on a larger 24-bar multi-progression corpus across 32 bars (16 segments)
  LBigGrid := MakeSyntheticBulkGrid(24, 2, False, 0);
  LCorpus := BuildCorpusFromGrid(LBigGrid, 2);
  LStarter := MakeTestStarter(8);
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * 32);
    LOpts.TempoMicroseconds := 250000; // 32 bars = 256 cells = 16 segments
    LOpts.TailFrames := CSr div 4;
    LOpts.Seed := 53023;
    LOpts.ContextBinding := icbChordRhythm;
    LOpts.EnableProductionGraph := False;

    LGraph := MakeSimpleMixGraph(CSr);
    LStream := nil;
    try
      LOpts.DisableAnchorGraphCache := False;
      LT0 := Now;
      LStream := TInstrumentalMusicStream.Create(
        LCorpus.Config, LStarter.CopyRoles, LCorpus.CopyPercussion(CSr),
        LGraph, LOpts, LCorpus.ContextModel);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      LMsCached := Max(1, MilliSecondsBetween(Now, LT0));
    finally
      LStream.Free;
      LGraph.Free;
    end;

    LGraph := MakeSimpleMixGraph(CSr);
    LStream := nil;
    try
      LOpts.DisableAnchorGraphCache := True;
      LT0 := Now;
      LStream := TInstrumentalMusicStream.Create(
        LCorpus.Config, LStarter.CopyRoles, LCorpus.CopyPercussion(CSr),
        LGraph, LOpts, LCorpus.ContextModel);
      while LStream.ReadOutputs(2048, [6], LBlk, LTaps) do ;
      LMsUncached := Max(1, MilliSecondsBetween(Now, LT0));
    finally
      LStream.Free;
      LGraph.Free;
    end;

    LSpeedup := Double(LMsUncached) / Double(LMsCached);
    Require(LMsCached < LMsUncached,
      Format('LIB-02 cached Graph 1 must be faster than fresh rebuild (%dms vs %dms)', [LMsCached, LMsUncached]));
    WriteLn(Format('  PASS Test 4 [LIB-02] (bit-exact parity seal=%s...; 16-seg bench: cached=%dms vs uncached=%dms = %.2fx speedup)',
      [Copy(LSealA, 1, 12), LMsCached, LMsUncached, LSpeedup]));
  finally
    LStarter.Free;
    LCorpus.Free;
  end;
end;

begin
  try
    if (ParamCount = 0) or (ParamStr(1) = '1') then begin Test1_LIB01_MultiChapterEvolutionSeam; Flush(Output); end;
    if (ParamCount = 0) or (ParamStr(1) = '2') then begin Test2_LIB08_BulkDiversityAndLegacyRescue; Flush(Output); end;
    if (ParamCount = 0) or (ParamStr(1) = '3') then begin Test3_LIB06_HarmonyReattackAndLeadDensity; Flush(Output); end;
    if (ParamCount = 0) or (ParamStr(1) = '4') then begin Test4_LIB02_CachedAnchorGraphParityAndSpeedup; Flush(Output); end;
    WriteLn(Format('PASS pythian.tests.v53.learner.regression: %d checks', [GChecks]));
  except
    on E: Exception do
    begin
      WriteLn('ERROR: ' + E.Message);
      Halt(1);
    end;
  end;
end.
