{
  SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
  Copyright (c) 2026 Pythian Contributors

  FPC 3.2.2 checked regression tests for NS-3_evolution-parity_01:
  zero-pass baseline parity, sparse & pulsed controls under evolution,
  opening/operator-pin/tacet lock preservation, learned two-bar groove
  transition preservation, per-round role activity telemetry, deterministic
  replay, and honest contradiction/fallback accounting.
}
program pythian.tests.evolution.parity;

{$mode delphi}{$H+}

uses
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.stream.bytes,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.music.decisions,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.source.activity,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.hook,
  wfc,
  pythian.wfc.rhythm.lattice,
  pythian.wfc.evolution,
  pythian.wfc.layers,
  pythian.wfc.instrumental,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream;

const
  CSr = 8000;
  CSourceHex = 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';

type
  TChunkCollector = class
  private
    FChunks: TMusicDecisionChunks;
  public
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Chunks: TMusicDecisionChunks read FChunks;
  end;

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
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

procedure TChunkCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  N: Integer;
begin
  N := Length(FChunks);
  SetLength(FChunks, N + 1);
  FChunks[N] := AChunk;
end;

function MakeMixGraph: TBusGraph;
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
  Result := TBusGraph.Create(CSr, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.005);
end;

function MakeStarter(const ASparse: Boolean): TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  SetLength(LPattern, 16);
  for I := 0 to 15 do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    if ASparse then
    begin
      if (I mod 8) = 0 then
      begin
        LPattern[I].Kind := pskPitch;
        LPattern[I].Note := 48 + ((I div 8) * 5);
        LPattern[I].Velocity := 72;
        LPattern[I].Attack := True;
      end
      else
      begin
        LPattern[I].Kind := pskPitch;
        LPattern[I].Note := 48 + ((I div 8) * 5);
        LPattern[I].Velocity := 72;
        LPattern[I].Attack := False;
      end;
    end
    else
    begin
      LPattern[I].Kind := pskPitch;
      LPattern[I].Note := 48 + (((I div 2) * 3) mod 12);
      LPattern[I].Velocity := 88;
      LPattern[I].Attack := (I mod 2) = 0;
    end;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

function MakeSparseProfile: TAcousticProfile;
begin
  Result := DefaultAcousticProfile;
  Result.Valid := True;
  Result.TimbreFamily := atfAmbientWash;
  Result.DrumPresence01 := 0.05;
  Result.AttackSoftness01 := 0.85;
  Result.Pluckiness01 := 0.08;
  Result.Brightness01 := 0.18;
  Result.SpaceTail01 := 0.72;
  Result.SubBeatDrive01 := 0.10;
end;

function MakeSparseCorpus: TLearnedProductionCorpus;
var
  LPat: TLearnedDrumPattern;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := 16;
  Result.OriginSummary := 'sparse-sustained-control';
  Result.ArcWeights[SL_ARC_PULSE] := 0.55;
  Result.ArcWeights[SL_ARC_DROP] := 0.45;
  Result.TexWeights[SL_TEX_OPEN_WASH] := 1.0;
  Result.HasLearnedGroove := True;
  Result.AvgDrumHits := 0.0;
  LPat := Default(TLearnedDrumPattern);
  LPat.KitUnknown := True;
  LPat.HasBassPocket := True;
  LPat.BassSteps[0] := 76;
  LPat.ChordSteps[0] := 80;
  LPat.Weight := 1.0;
  LPat.Energy01 := 0.40;
  SetLength(Result.DrumPatterns, 1);
  Result.DrumPatterns[0] := LPat;
end;

function MakePulsedAlternatingProfile: TAcousticProfile;
begin
  Result := DefaultAcousticProfile;
  Result.Valid := True;
  Result.TimbreFamily := atfElectronicSynth;
  Result.DrumPresence01 := 0.70;
  Result.AttackSoftness01 := 0.35;
  Result.Pluckiness01 := 0.30;
  Result.Brightness01 := 0.32;
  Result.SubWeight01 := 0.62;
  Result.SubBeatDrive01 := 0.55;
  Result.Punch01 := 0.58;
end;

function MakePulsedAlternatingCorpus: TLearnedProductionCorpus;
var
  S: Integer;
  LA, LB: TLearnedDrumPattern;
  LP1, LP2: TLearnedTwoBarPocket;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := 32;
  Result.OriginSummary := 'pulsed-alt-2bar-control';
  Result.ArcWeights[SL_ARC_PULSE] := 0.65;
  Result.ArcWeights[SL_ARC_LIFT] := 0.35;
  Result.TexWeights[SL_TEX_WARM_POCKET] := 1.0;
  Result.HasLearnedGroove := True;
  for S := 0 to 7 do
  begin
    Result.DrumStepVel[0, S] := 0.78;
    Result.DrumStepVel[1, S] := 0.75;
    Result.DrumStepVel[2, S] := 0.55;
    Result.BassStepProb[S] := IfThen((S = 0) or (S = 4), 0.90, 0.15);
    Result.ChordStepProb[S] := IfThen(S = 0, 0.85, 0.10);
  end;
  Result.DrumStepProb[0, 0] := 0.95; Result.DrumStepProb[0, 4] := 0.50; Result.DrumStepProb[0, 6] := 0.50;
  Result.DrumStepProb[1, 2] := 0.50; Result.DrumStepProb[1, 4] := 0.50; Result.DrumStepProb[1, 6] := 0.50;
  Result.DrumStepProb[2, 0] := 0.50; Result.DrumStepProb[2, 2] := 0.50;
  Result.DrumBarDensity[0] := 2.0;
  Result.DrumBarDensity[1] := 1.5;
  Result.DrumBarDensity[2] := 3.5;
  Result.AvgDrumHits := 7.0;

  LA := Default(TLearnedDrumPattern);
  LA.Example.SourceId := CSourceHex;
  LA.Example.SampleRate := 48000;
  LA.Example.FirstFrame := 0;
  LA.Example.EndFrame := 192000;
  LA.HasBassPocket := True;
  LA.BassSteps[0] := 98; LA.BassSteps[4] := 94;
  LA.ChordSteps[0] := 86;
  LA.Steps[0, 0] := 112; LA.Steps[0, 4] := 102;
  LA.Steps[1, 2] := 100; LA.Steps[1, 6] := 104;
  LA.Steps[2, 0] := 70; LA.Steps[2, 2] := 68; LA.Steps[2, 6] := 66;
  LA.HitCount := 7;
  LA.Energy01 := 0.62;
  LA.Weight := 1.0;

  LB := Default(TLearnedDrumPattern);
  LB.Example.SourceId := CSourceHex;
  LB.Example.SampleRate := 48000;
  LB.Example.FirstFrame := 192000;
  LB.Example.EndFrame := 384000;
  LB.HasBassPocket := True;
  LB.BassSteps[0] := 92; LB.BassSteps[6] := 88;
  LB.ChordSteps[0] := 82; LB.ChordSteps[4] := 78;
  LB.Steps[0, 0] := 104; LB.Steps[0, 6] := 96;
  LB.Steps[1, 4] := 98;
  LB.Steps[2, 1] := 64; LB.Steps[2, 3] := 64; LB.Steps[2, 5] := 64; LB.Steps[2, 7] := 64;
  LB.HitCount := 7;
  LB.Energy01 := 0.58;
  LB.Weight := 1.0;

  SetLength(Result.DrumPatterns, 2);
  Result.DrumPatterns[0] := LA;
  Result.DrumPatterns[1] := LB;

  TryBuildTwoBarPocketFromPatterns(LA, LB, True, True, 2, 1, LP1);
  // Build B -> A continuation on consecutive frames [192000..576000]
  LA.Example.FirstFrame := 384000;
  LA.Example.EndFrame := 576000;
  TryBuildTwoBarPocketFromPatterns(LB, LA, True, True, 1, 2, LP2);
  SetLength(Result.TwoBarPockets, 2);
  Result.TwoBarPockets[0] := LP1;
  Result.TwoBarPockets[1] := LP2;
  RebuildGrooveTransitionsFromPockets(Result);
end;

procedure RunStream(const AStarter: TInstrumentalStarter;
  const AProfile: TAcousticProfile; const ACorpus: TLearnedProductionCorpus;
  const APins: TProductionBarPins; const AEvoSteps: Integer; const ASeed: Cardinal;
  const AMusicSec: Integer; out ASamples: TAudioSamples;
  out AProdPlan: TProductionPlan; out APhrPlan: TPhrasePlan;
  out AReport: TWfcEvolutionReport; out AChunks: TMusicDecisionChunks;
  const AIncludeDrums: Boolean = True);
var
  LGraph: TBusGraph;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LCol: TChunkCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LWritePos: Integer;
begin
  ASamples := nil;
  AChunks := nil;
  LGraph := MakeMixGraph;
  LCol := TChunkCollector.Create;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(CSr * AMusicSec);
    LOpts.TempoMicroseconds := 250000; // 8 cells/sec -> 8s = 64 cells = 8 bars, 12s = 96 cells = 12 bars
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := ASeed;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := AProfile;
    LOpts.LearnedProduction := ACorpus;
    LOpts.ProductionPins := Copy(APins);
    LOpts.EvolutionSteps := AEvoSteps;

    if AIncludeDrums then
      LStream := TInstrumentalMusicStream.Create(
        AStarter.Config, AStarter.CopyRoles, AStarter.CopyPercussion(CSr),
        LGraph, LOpts, AStarter.ContextModel, LCol.Sink)
    else
      LStream := TInstrumentalMusicStream.Create(
        AStarter.Config, AStarter.CopyRoles, nil,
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

    AProdPlan := LStream.CopyProductionPlan;
    APhrPlan := LStream.CopyPhrasePlan;
    AReport := LStream.CopyEvolutionReport;
    AChunks := LCol.Chunks;
  finally
    LStream.Free;
    LCol.Free;
    LGraph.Free;
  end;
end;

function SamplesEqual(const A, B: TAudioSamples): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then Exit(False);
end;

function ChunksEqual(const A, B: TMusicDecisionChunks): Boolean;
var
  I, J: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then Exit;
  for I := 0 to High(A) do
  begin
    if Length(A[I].Cells) <> Length(B[I].Cells) then Exit(False);
    for J := 0 to High(A[I].Cells) do
      if not SameMusicDecisionFrame(A[I].Cells[J].Parts, B[I].Cells[J].Parts) then
        Exit(False);
  end;
end;

function StageAccountingExact(const AStage: TSourceActivityStage): Boolean;
var
  R: TSourceActivityRole;
  LSum: Int64;
begin
  Result := AStage.Available;
  if not Result then Exit;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LSum := AStage.Roles[R].AttackCells +
            AStage.Roles[R].HoldCells +
            AStage.Roles[R].RestCells +
            AStage.Roles[R].WeakUncertainCells +
            AStage.Roles[R].UnknownMissingCells +
            AStage.Roles[R].UnrecordedCells;
    if LSum <> AStage.CellCount then Exit(False);
  end;
end;

procedure Test1_ZeroPassBaselineParity;
var
  LStarter: TInstrumentalStarter;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LSmpA, LSmpB: TAudioSamples;
  LProdA, LProdB: TProductionPlan;
  LPhrA, LPhrB: TPhrasePlan;
  LRepA, LRepB: TWfcEvolutionReport;
  LChkA, LChkB: TMusicDecisionChunks;
begin
  WriteLn('Test 1: Zero-pass (Evo=0) baseline parity & determinism...');
  LStarter := MakeStarter(False);
  try
    LProf := MakePulsedAlternatingProfile;
    LCorpus := MakePulsedAlternatingCorpus;
    RunStream(LStarter, LProf, LCorpus, nil, 0, 2026, 8, LSmpA, LProdA, LPhrA, LRepA, LChkA);
    RunStream(LStarter, LProf, LCorpus, nil, 0, 2026, 8, LSmpB, LProdB, LPhrB, LRepB, LChkB);
    Check(not LRepA.Enabled, 'Evo=0 leaves evolution disabled');
    Check((LRepA.StepsRequested = 0) and (LRepA.StepsCompleted = 0), 'Evo=0 reports 0 steps');
    Check(SamplesEqual(LSmpA, LSmpB), 'Evo=0 renders bit-identical audio across runs');
    Check(ChunksEqual(LChkA, LChkB), 'Evo=0 emits bit-identical logical decisions across runs');
    Check(LProdA.UsedGrooveTransitions, 'Evo=0 primary WFC enforces learned 2-bar groove transitions');
  finally
    LStarter.Free;
  end;
end;

procedure Test2_SparseControlAndLocksUnderEvolution;
var
  LStarter: TInstrumentalStarter;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LPins: TProductionBarPins;
  LSmp0, LSmp1: TAudioSamples;
  LProd0, LProd1: TProductionPlan;
  LPhr0, LPhr1: TPhrasePlan;
  LRep0, LRep1: TWfcEvolutionReport;
  LChk0, LChk1: TMusicDecisionChunks;
  B, LMacroDiffs: Integer;
  LStageObj: TJSONObject;
begin
  WriteLn('Test 2: Sparse sustained control + pin/macro/rest preservation under Evo=1...');
  LStarter := MakeStarter(True);
  try
    LProf := MakeSparseProfile;
    LCorpus := MakeSparseCorpus;
    SetLength(LPins, 1);
    LPins[0] := Default(TProductionBarPin);
    LPins[0].BarIndex := 4;
    LPins[0].ArcToken := 'arc_drop';
    LPins[0].TextureToken := 'tex_open_wash';

    RunStream(LStarter, LProf, LCorpus, LPins, 0, 2026, 8, LSmp0, LProd0, LPhr0, LRep0, LChk0, False);
    RunStream(LStarter, LProf, LCorpus, LPins, 1, 2026, 8, LSmp1, LProd1, LPhr1, LRep1, LChk1, False);
    WriteLn(Format('  [Test2 timing] Evo1 elapsed=%dms holes=%d/%d G2=%d G3=%d',
      [LRep1.ElapsedMs, LRep1.TotalHolesSolved, LRep1.TotalHolesPreserved,
       LRep1.Graph2BarsMutated, LRep1.Graph3PhrasesMutated]));

    Check(LRep1.Enabled and (LRep1.StepsCompleted = 1), 'sparse Evo=1 completes 1 round');
    Check(StageAccountingExact(LRep1.BaselineActivity), 'BaselineActivity has exact role accounting');
    Check((Length(LRep1.Rounds) = 1) and
          StageAccountingExact(LRep1.Rounds[0].BeforeActivity) and
          StageAccountingExact(LRep1.Rounds[0].AfterActivity),
      'Round 1 BeforeActivity & AfterActivity have exact role accounting');

    // Operator pin & seed lineage preserved
    Check((LProd1.Bars[4].Arc = pakDrop) and (LProd1.Bars[4].Texture = ptkOpenWash) and LProd1.Bars[4].Pinned,
      'Evo=1 preserves explicit operator bar pin on Bar 4');
    Check(LProd1.Seed = LProd0.Seed, 'Evo=1 preserves original Graph 2 seed lineage');
    Check(LPhr1.Seed = LPhr0.Seed, 'Evo=1 preserves original Graph 3 seed lineage');

    // Single-step evolution preserves macro Arc & Texture identity across bars
    LMacroDiffs := 0;
    for B := 0 to Min(High(LProd0.Bars), High(LProd1.Bars)) do
      if (LProd0.Bars[B].Arc <> LProd1.Bars[B].Arc) or
         (LProd0.Bars[B].Texture <> LProd1.Bars[B].Texture) then
        Inc(LMacroDiffs);
    Check(LMacroDiffs = 0, 'Evo=1 locks macro Arc and Texture identity across all bars');

    // Drumless sparse control keeps zero phantom drum attacks through evolution
    Check(LRep1.Rounds[0].AfterActivity.Roles[sarKick].AttackCells = 0,
      'sparse drumless Evo=1 injects 0 phantom kick attacks');
    Check(LRep1.Rounds[0].AfterActivity.Roles[sarSnare].AttackCells = 0,
      'sparse drumless Evo=1 injects 0 phantom snare attacks');

    // JSON stage telemetry encodes cleanly
    LStageObj := EncodeSourceActivityStageJSON(LRep1.BaselineActivity);
    try
      Check((LStageObj.Find('roles') <> nil) and (LStageObj.Booleans['available']),
        'BaselineActivity encodes to valid JSON stage');
    finally
      LStageObj.Free;
    end;
  finally
    LStarter.Free;
  end;
end;

procedure Test3_PulsedGrooveTransitionsAndContradictionHonesty;
var
  LStarter: TInstrumentalStarter;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LSmp0, LSmp1, LSmp2A, LSmp2B: TAudioSamples;
  LProd0, LProd1, LProd2A, LProd2B, LProdContra: TProductionPlan;
  LPhr0, LPhr1, LPhr2A, LPhr2B, LPhrContra: TPhrasePlan;
  LRep0, LRep1, LRep2A, LRep2B, LRepContra: TWfcEvolutionReport;
  LChk0, LChk1, LChk2A, LChk2B, LChkContra: TMusicDecisionChunks;
  LEvoReq: TWfcEvolutionRequest;
  LRhythm: TRhythmBarSolutions;
  LRoles: TInstrumentalRoles;
  LRoleNames: TLayerNames;
  X, LViolations, LCheckedPairs, LA, LB: Integer;
begin
  WriteLn('Test 3: Pulsed 2-bar groove preservation, opening lock, determinism & contradiction honesty...');
  LStarter := MakeStarter(False);
  try
    LProf := MakePulsedAlternatingProfile;
    LCorpus := MakePulsedAlternatingCorpus;

    RunStream(LStarter, LProf, LCorpus, nil, 0, 2026, 8, LSmp0, LProd0, LPhr0, LRep0, LChk0);
    RunStream(LStarter, LProf, LCorpus, nil, 1, 2026, 8, LSmp1, LProd1, LPhr1, LRep1, LChk1);
    WriteLn(Format('  [Test3 Evo1] elapsed=%dms holes=%d/%d G2=%d G2contra=%d',
      [LRep1.ElapsedMs, LRep1.TotalHolesSolved, LRep1.TotalHolesPreserved,
       LRep1.Graph2BarsMutated, LRep1.TotalGraph2Contradictions]));

    Check(LProd0.UsedGrooveTransitions, 'pulsed Evo=0 enforces learned 2-bar GrooveTrans');
    Check(LProd1.UsedGrooveTransitions and (not LProd1.GrooveTransRelaxed),
      'pulsed Evo=1 keeps learned 2-bar GrooveTrans strictly enforced');
    Check(LRep1.Rounds[0].GrooveTransPreserved, 'Round 1 reports GrooveTransPreserved=True');
    Check(LRep1.TotalGraph2Contradictions = 0, 'pulsed Evo=1 has 0 Graph 2 contradictions');

    LCheckedPairs := 0;
    LViolations := 0;
    for X := 0 to LProd1.BarCount - 2 do
    begin
      LA := LProd1.Bars[X].GroovePatternIndex;
      LB := LProd1.Bars[X + 1].GroovePatternIndex;
      if (LA >= 0) and (LB >= 0) then
      begin
        Inc(LCheckedPairs);
        if LCorpus.GrooveTrans[LA, LB] <= 1e-6 then
          Inc(LViolations);
      end;
    end;
    Check((LCheckedPairs >= 5) and (LViolations = 0),
      'all active adjacent groove pairs after Evo=1 strictly obey GrooveTrans');

    // Deterministic replay for Evo=2
    RunStream(LStarter, LProf, LCorpus, nil, 2, 2026, 8, LSmp2A, LProd2A, LPhr2A, LRep2A, LChk2A);
    RunStream(LStarter, LProf, LCorpus, nil, 2, 2026, 8, LSmp2B, LProd2B, LPhr2B, LRep2B, LChk2B);
    WriteLn(Format('  [Test3 Evo2] elapsed=%dms/%dms holes=%d',
      [LRep2A.ElapsedMs, LRep2B.ElapsedMs, LRep2A.TotalHolesSolved]));
    Check(SamplesEqual(LSmp2A, LSmp2B), 'Evo=2 renders bit-identical audio on deterministic replay');
    Check(ChunksEqual(LChk2A, LChk2B), 'Evo=2 produces bit-identical decisions on deterministic replay');
    Check((LRep2A.StepsCompleted = 2) and (LRep2A.TotalCellsMutated = LRep2B.TotalCellsMutated),
      'Evo=2 reports identical mutation counts on deterministic replay');

    // Direct RunWfcMultiGraphEvolution check: Opening lock protection + contradiction honesty
    LProdContra := LProd0;
    LProdContra.Bars := Copy(LProd0.Bars);
    LPhrContra := LPhr0;
    LPhrContra.Phrases := Copy(LPhr0.Phrases);
    LChkContra := Copy(LChk0);
    LRhythm := nil;

    LEvoReq := DefaultWfcEvolutionRequest;
    LEvoReq.Steps := 1;
    LEvoReq.BaseSeed := 2026;
    LEvoReq.Config := LStarter.Config;
    LRoles := LStarter.CopyRoles;
    SetLength(LRoleNames, Length(LRoles));
    for X := 0 to High(LRoles) do
      LRoleNames[X] := LRoles[X].Name;
    LEvoReq.RoleNames := LRoleNames;
    LEvoReq.Drums := LStarter.CopyPercussion(CSr);
    LEvoReq.ContextModel := LStarter.ContextModel;
    SetLength(LEvoReq.Controls, Length(LEvoReq.RoleNames));
    LEvoReq.EnableProductionGraph := True;
    LEvoReq.AcousticProfile := LProf;
    LEvoReq.LearnedProduction := LCorpus;
    // Lock opening bars 0..1 (cells 0..15) with a valid solved opening hook
    LEvoReq.Opening.Enabled := True;
    LEvoReq.Opening.Status := gnsSolved;
    LEvoReq.Opening.PhraseEnd := 16;
    if Length(LPhrContra.Phrases) > 0 then
    begin
      LPhrContra.Phrases[0].Role := prLearnedMotif;
      LPhrContra.Phrases[0].RoleToken := 'phr_learned_motif';
      LPhrContra.Phrases[0].Density := pcdLyricalHook;
      LPhrContra.Phrases[0].DensityToken := 'cd_lyrical_hook';
    end;
    // Deliberately inject contradictory operator pins on Bars 5 & 6 (both gp_core_0 when 0->0 is forbidden!)
    SetLength(LEvoReq.OperatorProductionPins, 2);
    LEvoReq.OperatorProductionPins[0] := Default(TProductionBarPin);
    LEvoReq.OperatorProductionPins[0].BarIndex := 5;
    LEvoReq.OperatorProductionPins[0].GroovePatternToken := 'gp_core_0';
    LEvoReq.OperatorProductionPins[1] := Default(TProductionBarPin);
    LEvoReq.OperatorProductionPins[1].BarIndex := 6;
    LEvoReq.OperatorProductionPins[1].GroovePatternToken := 'gp_core_0';

    RunWfcMultiGraphEvolution(LEvoReq, LChkContra, LProdContra, LPhrContra, LRhythm, LRepContra);
    Check(LRepContra.TotalGraph2Contradictions >= 1,
      'contradictory GrooveTrans pin is honestly reported in TotalGraph2Contradictions');
    Check(LProdContra.UsedGrooveTransitions and (not LProdContra.GrooveTransRelaxed),
      'prior valid GrooveTrans production plan is preserved rather than silently downgraded');
    Check((LProdContra.Bars[0].GroovePattern = LProd0.Bars[0].GroovePattern) and
          (LProdContra.Bars[1].GroovePattern = LProd0.Bars[1].GroovePattern),
      'Opening bars 0..1 remain strictly protected across evolution');
    // Confirm opening cells 0..15 were never erased by any slice
    Check((Length(LRepContra.Rounds) = 1) and
          ((Length(LRepContra.Rounds[0].Slices) = 0) or
           (LRepContra.Rounds[0].Slices[0].StartCell >= 16)),
      'evolution slices strictly exclude Opening cells 0..15');
  finally
    LStarter.Free;
  end;
end;

procedure Test4_CountPreservingShiftDetectionAndRoundTimelines;
var
  LBefore, LAfter: TSourceActivityStage;
  LFirst: TWfcEvolutionFirstChange;
  LStarter: TInstrumentalStarter;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  LSmp: TAudioSamples;
  LProd: TProductionPlan;
  LPhr: TPhrasePlan;
  LRep: TWfcEvolutionReport;
  LChk: TMusicDecisionChunks;
  I: Integer;
  R: TSourceActivityRole;
begin
  WriteLn('Test 4: Count-preserving shifted attack detection & per-round evolution timelines...');
  { Construct two 16-cell activity stages with IDENTICAL aggregate counts (1 kick attack, 15 rests)
    but kick shifted from cell 2 to cell 3 -> aggregate counts miss it, DetectFirstActivityTimelineChange catches it! }
  LBefore := EmptySourceActivityStage(saskLogicalJournal, saoSyntheticFixture);
  LBefore.Available := True; LBefore.CellCount := 16; LBefore.SampleRate := CSr;
  SetLength(LBefore.Timeline, 16);
  LAfter := EmptySourceActivityStage(saskLogicalJournal, saoSyntheticFixture);
  LAfter.Available := True; LAfter.CellCount := 16; LAfter.SampleRate := CSr;
  SetLength(LAfter.Timeline, 16);
  for I := 0 to 15 do
  begin
    LBefore.Timeline[I] := Default(TRoleCellActivity);
    LBefore.Timeline[I].CellIndex := I;
    LBefore.Timeline[I].StartFrame := Int64(I) * 12000;
    LBefore.Timeline[I].EndFrame := Int64(I + 1) * 12000;
    LAfter.Timeline[I] := LBefore.Timeline[I];
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      LBefore.Timeline[I].States[R] := resMeasuredRest;
      LAfter.Timeline[I].States[R] := resMeasuredRest;
    end;
  end;
  LBefore.Timeline[2].States[sarKick] := resMeasuredAttack;
  LAfter.Timeline[3].States[sarKick] := resMeasuredAttack;
  LBefore.Roles[sarKick].AttackCells := 1; LBefore.Roles[sarKick].RestCells := 15;
  LAfter.Roles[sarKick].AttackCells := 1; LAfter.Roles[sarKick].RestCells := 15;

  LFirst := DetectFirstActivityTimelineChange(LBefore, LAfter);
  Check(LFirst.Detected and (LFirst.Role = sarKick) and (LFirst.CellIndex = 2) and
        (LFirst.Frame = 24000) and (LFirst.BeforeState = resMeasuredAttack) and
        (LFirst.AfterState = resMeasuredRest),
    'DetectFirstActivityTimelineChange catches count-preserving shifted attack at exact cell/frame');

  { Same-cell 240-frame onset shift, velocity-only delta, duration/gate-only delta, and appended cell }
  LAfter.Timeline[2].States[sarKick] := resMeasuredAttack;
  LAfter.Timeline[3].States[sarKick] := resMeasuredRest;
  LBefore.Timeline[2].Velocities[sarKick] := 96;
  LAfter.Timeline[2].Velocities[sarKick] := 96;
  LBefore.Timeline[2].OnsetOffsets[sarKick] := 0;
  LAfter.Timeline[2].OnsetOffsets[sarKick] := 240;
  LFirst := DetectFirstActivityTimelineChange(LBefore, LAfter);
  Check(LFirst.Detected and (LFirst.Role = sarKick) and (LFirst.CellIndex = 2) and
        (LFirst.Frame = 24240) and (Pos('timing_shifted', LFirst.Reason) = 1),
    'DetectFirstActivityTimelineChange catches same-cell 240-frame onset shift at exact frame 24240');

  LAfter.Timeline[2].OnsetOffsets[sarKick] := 0;
  LBefore.Timeline[2].GateFrames[sarKick] := 6000;
  LAfter.Timeline[2].GateFrames[sarKick] := 3600;
  LFirst := DetectFirstActivityTimelineChange(LBefore, LAfter);
  Check(LFirst.Detected and (LFirst.Role = sarKick) and (LFirst.CellIndex = 2) and
        (Pos('duration_shifted', LFirst.Reason) = 1),
    'DetectFirstActivityTimelineChange catches duration/gate-only shift at exact cell');

  LAfter.Timeline[2].GateFrames[sarKick] := 6000;
  LAfter.Timeline[2].Velocities[sarKick] := 118;
  LFirst := DetectFirstActivityTimelineChange(LBefore, LAfter);
  Check(LFirst.Detected and (LFirst.Role = sarKick) and (LFirst.CellIndex = 2) and
        (Pos('velocity_shifted', LFirst.Reason) = 1),
    'DetectFirstActivityTimelineChange catches velocity-only change (96->118) at exact cell');

  LAfter.Timeline[2].Velocities[sarKick] := 96;
  SetLength(LAfter.Timeline, 17);
  LAfter.Timeline[16] := LAfter.Timeline[15];
  LAfter.Timeline[16].CellIndex := 16;
  LAfter.Timeline[16].StartFrame := Int64(16) * 12000;
  LAfter.Timeline[16].EndFrame := Int64(17) * 12000;
  LAfter.Timeline[16].States[sarLead] := resMeasuredAttack;
  LAfter.Timeline[16].Pitches[2] := 72;
  LFirst := DetectFirstActivityTimelineChange(LBefore, LAfter);
  Check(LFirst.Detected and (LFirst.CellIndex = 16) and (LFirst.Role = sarLead) and
        (LFirst.Frame = Int64(16) * 12000) and (Pos('timeline_extended', LFirst.Reason) = 1),
    'DetectFirstActivityTimelineChange catches appended trailing cell at index 16');

  { Confirm live Evo=1 records full cell timelines on baseline, before_activity, after_activity }
  LStarter := MakeStarter(False);
  try
    LProf := MakePulsedAlternatingProfile;
    LCorpus := MakePulsedAlternatingCorpus;
    RunStream(LStarter, LProf, LCorpus, nil, 1, 2026, 8, LSmp, LProd, LPhr, LRep, LChk);
    Check(Length(LRep.BaselineActivity.Timeline) > 0, 'Evo=1 BaselineActivity records cell-level timeline');
    Check((Length(LRep.Rounds) = 1) and
          (Length(LRep.Rounds[0].BeforeActivity.Timeline) > 0) and
          (Length(LRep.Rounds[0].AfterActivity.Timeline) > 0),
      'Evo=1 Round 1 records full before_activity and after_activity cell timelines');
    if LRep.TotalCellsMutated > 0 then
      Check(LRep.Rounds[0].FirstChange.Detected and (LRep.Rounds[0].FirstChange.CellIndex >= 0),
        'Evo=1 populates first_change trace whenever cells mutate');
  finally
    LStarter.Free;
  end;
end;

begin
  WriteLn('=== Pythian Evolution Parity Tests (NS-3_evolution-parity_01) ===');
  Test1_ZeroPassBaselineParity;
  Test2_SparseControlAndLocksUnderEvolution;
  Test3_PulsedGrooveTransitionsAndContradictionHonesty;
  Test4_CountPreservingShiftDetectionAndRoundTimelines;
  WriteLn(Format('Evolution-parity tests completed: %d passed, %d failed.', [GPassed, GFailed]));
  if GFailed > 0 then
    ExitCode := 1;
end.
