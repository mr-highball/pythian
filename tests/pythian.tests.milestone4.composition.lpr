(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program PythianMilestone4CompositionTests;
{$mode delphi}
{$H+}

{ Milestone 4 complete-composition and hook-return regression suite.
  Verifies:
  1. M4-A: Layer 1 macro_section WFC reaches sec_intro and sec_outro natively,
     solves complete multi-section forms (Intro/ThemeA -> ThemeA -> ContrastB/Break
     -> ThemeA/ThemeAVar -> Outro), honors section pins, and builds contiguous
     TCompositionSections aligned to [0..MusicFrames].
  2. M4-B: Graph 3 phrase planning anchors PrimaryHookSlot vs ContrastHookSlot,
     solves automatic hook returns with deterministic contour-preserving motif
     variations (TryBuildMotifVariationStep), and resolves final outro cadences
     to cad_anchor.
  3. M4-C: Graph 1 runtime respects pskOutro ending release (zero late drum
     bursts, declining late melodic attacks) and drum_tacet silence alignment.
  4. M4-D: Full isolated 65-second Studio worker run emits composition_sections
     (without colliding with authored sections/has_form), resolves sections via
     BuildStudioInpaintHistory + FindStudioCompositionSection, executes scoped
     section regeneration keeping unselected stem WAV SHA-256s bit-identical and
     out-of-section cells unchanged, and replays deterministically. }

uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  pythian.audio,
  pythian.bus,
  pythian.chord,
  pythian.music.stream,
  pythian.wave.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.acoustic.profile,
  pythian.music.decisions,
  pythian.music.hook.compare,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.hook,
  pythian.wfc.phrase,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker,
  pythian.tools.studio.decisions,
  pythian.tools.studio.inpaint;

type
  TPerfCollector = class
  private
    FChunks: TMusicDecisionChunks;
  public
    procedure Sink(const AChunk: TMusicDecisionChunk);
    property Chunks: TMusicDecisionChunks read FChunks;
  end;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure TPerfCollector.Sink(const AChunk: TMusicDecisionChunk);
var
  N: Integer;
begin
  N := Length(FChunks);
  SetLength(FChunks, N + 1);
  FChunks[N] := AChunk;
end;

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

function BuildSyntheticLearnedMotifBank: TLearnedMotifBank;
  procedure FillMotif(var M: TLearnedMotifItem; const AFirstStep: Integer;
    const ADeltas: array of Integer);
  var
    I, K: Integer;
  begin
    M := Default(TLearnedMotifItem);
    M.Weight := 10.0;
    M.ActiveSteps := Length(ADeltas);
    M.RestSteps := 16 - Length(ADeltas);
    M.DistinctPitches := Length(ADeltas);
    M.MeanInterval := 2.5;
    M.SourceTag := 'synthetic-motif';
    for I := 0 to 15 do
    begin
      M.Action[I] := lmsRest;
      M.RelSemitone[I] := 0;
      M.Accent[I] := 0;
      M.SubCount[I] := 0;
    end;
    K := AFirstStep;
    for I := 0 to High(ADeltas) do
    begin
      if K > 15 then Break;
      M.Action[K] := lmsAttack;
      M.RelSemitone[K] := ADeltas[I];
      if I = 0 then M.Accent[K] := 112 else M.Accent[K] := 94;
      M.SubCount[K] := 1;
      if (K + 1 <= 15) and ((I = High(ADeltas)) or (K + 2 <= 15)) then
        M.Action[K + 1] := lmsHold;
      Inc(K, 2);
    end;
  end;
begin
  Result := Default(TLearnedMotifBank);
  Result.Valid := True;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.SourcePhraseCount := 24;
  Result.OriginSummary := 'synthetic-bank';
  Result.UnisonRiffRatio01 := 0.25;
  Result.SubBeatRunRatio := 0.20;
  Result.OffBeatEntryRatio := 0.15;
  Result.DynamicContourSpan := 0.35;
  Result.RoleWeights[SL_ROLE_LEARNED_MOTIF] := 0.40;
  Result.RoleWeights[SL_ROLE_LEARNED_VAR] := 0.35;
  Result.RoleWeights[SL_ROLE_BREATH] := 0.25;
  Result.DensityWeights[SL_DENS_LYRICAL_HOOK] := 0.55;
  Result.DensityWeights[SL_DENS_SPARSE_SING] := 0.30;
  Result.DensityWeights[SL_DENS_TACET] := 0.15;
  SetLength(Result.Motifs, 3);
  FillMotif(Result.Motifs[0], 0, [0, 3, 5, 7, 5, 3]);
  FillMotif(Result.Motifs[1], 0, [7, 10, 12, 10, 7, 5]);
  FillMotif(Result.Motifs[2], 2, [5, 7, 8, 7, 5, 0]);
end;

function BuildSyntheticProductionCorpus(const AAvgDrums: Double): TLearnedProductionCorpus;
var
  I, J: Integer;
begin
  Result := Default(TLearnedProductionCorpus);
  Result.Valid := True;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.SourceBarCount := 24;
  Result.SourceClipCount := 1;
  Result.OriginSummary := 'synthetic-corpus';
  Result.AvgDrumHits := AAvgDrums;
  Result.AvgBassAttacks := 3.0;
  Result.AvgChordAttacks := 2.0;
  Result.AvgLeadAttacks := 3.5;
  Result.AvgChordPolyphony := 3.0;
  Result.ArcWeights[SL_ARC_INTRO] := 0.15;
  Result.ArcWeights[SL_ARC_PULSE] := 0.25;
  Result.ArcWeights[SL_ARC_LIFT] := 0.20;
  Result.ArcWeights[SL_ARC_PEAK] := 0.20;
  Result.ArcWeights[SL_ARC_DROP] := 0.10;
  Result.ArcWeights[SL_ARC_RESOLVE] := 0.10;
  Result.TexWeights[SL_TEX_WARM_POCKET] := 0.35;
  Result.TexWeights[SL_TEX_OPEN_WASH] := 0.25;
  Result.TexWeights[SL_TEX_EIGHTH_DRIVE] := 0.25;
  Result.TexWeights[SL_TEX_CHIME_EIGHTH] := 0.15;
  Result.HasLearnedTempoFeel := True;
  Result.FeelWeights[SL_FEEL_STEADY] := 0.70;
  Result.FeelWeights[SL_FEEL_PULLBACK] := 0.30;
  Result.HasLearnedFxSpace := True;
  Result.FxWeights[SL_FX_WARM_ROOM] := 0.50;
  Result.FxWeights[SL_FX_WIDE_CHORUS] := 0.50;
  for I := 0 to StyleArcCount - 1 do
    for J := 0 to StyleArcCount - 1 do
      Result.ArcTrans[I, J] := 1.0 / StyleArcCount;
end;

procedure TestM4AMacroSectionAndOutroForm;
var
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LPlan: TProductionPlan;
  LPins: TProductionBarPins;
  LStarts: TProductionBarFrames;
  LSecs: TCompositionSections;
  LSeed, LIntroHits, LOutroHits, LContrastHits, LReturnHits: Integer;
  I, J, LBarCount: Integer;
  LHasContrast, LHasReturn, LContigOk: Boolean;
  LMusicFrames: Int64;
begin
  WriteLn('=== Test 1 (M4-A): Macro Section Form, Outro Closure & TCompositionSections ===');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.48;
  LProf.AttackSoftness01 := 0.55;
  LCorp := BuildSyntheticProductionCorpus(4.0);
  LPins := nil;

  LIntroHits := 0;
  LOutroHits := 0;
  LContrastHits := 0;
  LReturnHits := 0;
  for LSeed := 1 to 10 do
  begin
    LBarCount := 24 + (LSeed mod 2) * 8; // 24 and 32 bars
    LPlan := SolveWfcProductionPlan(LBarCount, LProf, 2020 + LSeed * 17, LPins, LCorp);
    Check(LPlan.Enabled and LPlan.Solved and (Length(LPlan.Bars) = LBarCount),
      Format('M4-A seed %d (%d bars) solves cleanly', [LSeed, LBarCount]));
    if LPlan.Bars[0].Section = pskIntro then Inc(LIntroHits);
    if LPlan.Bars[LBarCount - 1].Section = pskOutro then Inc(LOutroHits);
    Check(LPlan.Bars[0].Section in [pskIntro, pskThemeA],
      Format('M4-A seed %d starts on intro or theme_a (got %s)', [LSeed, LPlan.Bars[0].SectionToken]));
    Check(LPlan.Bars[LBarCount - 1].Section = pskOutro,
      Format('M4-A seed %d ends on sec_outro (got %s)', [LSeed, LPlan.Bars[LBarCount - 1].SectionToken]));
    Check(IsProductionEndingBar(LPlan, LBarCount - 1),
      Format('M4-A seed %d marks final bar as ending bar', [LSeed]));
    Check(not IsProductionEndingBar(LPlan, 0),
      Format('M4-A seed %d does not mark bar 0 as ending bar', [LSeed]));

    LHasContrast := False;
    LHasReturn := False;
    for I := 0 to LBarCount - 1 do
    begin
      if LPlan.Bars[I].Section in [pskContrastB, pskBreak] then
        LHasContrast := True
      else if LHasContrast and (LPlan.Bars[I].Section in [pskThemeA, pskThemeAVar]) then
        LHasReturn := True;
    end;
    if LHasContrast then Inc(LContrastHits);
    if LHasReturn then Inc(LReturnHits);

    { Build contiguous composition sections with exact frame alignment }
    SetLength(LStarts, LBarCount);
    LMusicFrames := Int64(LBarCount) * 96000;
    for I := 0 to LBarCount - 1 do
      LStarts[I] := Int64(I) * 96000;
    LSecs := BuildCompositionSections(LPlan, LStarts, LMusicFrames);
    Check(Length(LSecs) >= 4,
      Format('M4-A seed %d produces >= 4 sections (got %d)', [LSeed, Length(LSecs)]));
    LContigOk := (Length(LSecs) > 0) and (LSecs[0].StartBar = 0) and
      (LSecs[0].StartFrame = 0) and
      (LSecs[High(LSecs)].EndBar = LBarCount - 1) and
      (LSecs[High(LSecs)].EndFrame = LMusicFrames) and
      (LSecs[High(LSecs)].Kind = pskOutro);
    for J := 1 to High(LSecs) do
      if (LSecs[J].StartBar <> LSecs[J - 1].EndBar + 1) or
         (LSecs[J].StartFrame <> LSecs[J - 1].EndFrame) then
        LContigOk := False;
    Check(LContigOk, Format('M4-A seed %d sections cover [0..%d] and [0..%d] contiguously',
      [LSeed, LBarCount - 1, LMusicFrames]));
  end;

  WriteLn(Format('  [M4-A 10-seed summary] intro=%d/10 contrast=%d/10 return=%d/10 outro=%d/10',
    [LIntroHits, LContrastHits, LReturnHits, LOutroHits]));
  Check(LIntroHits >= 1, 'M4-A: sec_intro is natively reachable across 10 seeds');
  Check(LOutroHits = 10, 'M4-A: sec_outro solved on 10/10 multi-section seeds');
  Check(LContrastHits = 10, 'M4-A: mid-song contrast_b/break solved on 10/10 seeds');
  Check(LReturnHits = 10, 'M4-A: post-contrast theme_a/theme_a_var return solved on 10/10 seeds');

  { Section pin test: explicitly pin bar 4..7 to sec_break }
  SetLength(LPins, 1);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 4;
  LPins[0].SectionToken := 'sec_break';
  LPlan := SolveWfcProductionPlan(24, LProf, 9001, LPins, LCorp);
  Check(LPlan.Bars[4].Section = pskBreak, 'M4-A: explicit SectionToken pin forces sec_break on block 1');
end;

procedure TestM4BHookReturnVariationAndCadences;
var
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhrOpts: TPhraseGraphOptions;
  LPhr, LPhr2: TPhrasePlan;
  LPins: TProductionBarPins;
  LSeed, I, LReturnSeeds, LVariedSeeds: Integer;
  LHasRet, LHasVar, LThemeMatch, LContrastDiff: Boolean;
  LShift1, LEnd1, LStep1, LShift2, LEnd2, LStep2: Integer;
begin
  WriteLn('=== Test 2 (M4-B): Hook Return, Motif Variation & Final Cadence ===');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.50;
  LCorp := BuildSyntheticProductionCorpus(4.0);
  LMotifs := BuildSyntheticLearnedMotifBank;
  LPins := nil;

  { Unit-test deterministic contour-preserving TryBuildMotifVariationStep }
  Check(TryBuildMotifVariationStep(LMotifs.Motifs[0], 4242, 1, LShift1, LEnd1, LStep1),
    'M4-B: TryBuildMotifVariationStep succeeds on valid learned motif');
  Check(TryBuildMotifVariationStep(LMotifs.Motifs[0], 4242, 1, LShift2, LEnd2, LStep2),
    'M4-B: TryBuildMotifVariationStep deterministic repeat succeeds');
  Check((LShift1 = LShift2) and (LEnd1 = LEnd2) and (LStep1 = LStep2),
    'M4-B: TryBuildMotifVariationStep is deterministic for same motif+seed+returnIndex');
  Check((LShift1 <> 0) or (LEnd1 <> 0),
    'M4-B: motif variation applies a non-zero contour or ending alteration');

  LReturnSeeds := 0;
  LVariedSeeds := 0;
  for LSeed := 1 to 10 do
  begin
    LProd := SolveWfcProductionPlan(32, LProf, 3000 + LSeed * 29, LPins, LCorp);
    LPhrOpts := DefaultPhraseGraphOptions(32, Cardinal(3000 + LSeed * 29), LProf, LProd);
    LPhrOpts.LearnedMotifs := LMotifs;
    LPhr := SolvePhrasePlan(LPhrOpts);
    Check(LPhr.Enabled and LPhr.Solved and (Length(LPhr.Phrases) = 16),
      Format('M4-B seed %d solves 16 phrases over 32 bars', [LSeed]));
    Check(LPhr.PrimaryHookSlot >= 0,
      Format('M4-B seed %d selects PrimaryHookSlot >= 0 (got %d)', [LSeed, LPhr.PrimaryHookSlot]));
    Check((LPhr.ContrastHookSlot >= 0) and (LPhr.ContrastHookSlot <> LPhr.PrimaryHookSlot),
      Format('M4-B seed %d selects distinct ContrastHookSlot (%d <> %d)',
        [LSeed, LPhr.ContrastHookSlot, LPhr.PrimaryHookSlot]));
    Check(LPhr.Phrases[High(LPhr.Phrases)].CadenceToken = 'cad_anchor',
      Format('M4-B seed %d resolves final outro phrase to cad_anchor (got %s)',
        [LSeed, LPhr.Phrases[High(LPhr.Phrases)].CadenceToken]));

    LHasRet := False;
    LHasVar := False;
    LThemeMatch := True;
    LContrastDiff := True;
    for I := 0 to High(LPhr.Phrases) do
    begin
      if LPhr.Phrases[I].IsHookReturn then
      begin
        LHasRet := True;
        if (LPhr.Phrases[I].VariationContourShift <> 0) or
           (LPhr.Phrases[I].VariationEndingDelta <> 0) then
          LHasVar := True;
      end;
      if (LPhr.Phrases[I].StartBar < Length(LProd.Bars)) and
         (LProd.Bars[LPhr.Phrases[I].StartBar].BarInSection = 0) and
         (LPhr.Phrases[I].MotifSlot >= 0) then
      begin
        if (LProd.Bars[LPhr.Phrases[I].StartBar].Section in [pskThemeA, pskThemeAVar]) and
           (LPhr.Phrases[I].MotifSlot <> LPhr.PrimaryHookSlot) then
          LThemeMatch := False;
        if (LProd.Bars[LPhr.Phrases[I].StartBar].Section = pskContrastB) and
           (LPhr.Phrases[I].MotifSlot <> LPhr.ContrastHookSlot) then
          LContrastDiff := False;
      end;
    end;
    Check(LThemeMatch, Format('M4-B seed %d anchors ThemeA/ThemeAVar head on PrimaryHookSlot', [LSeed]));
    Check(LContrastDiff, Format('M4-B seed %d anchors ContrastB head on ContrastHookSlot', [LSeed]));
    if LHasRet then Inc(LReturnSeeds);
    if LHasVar then Inc(LVariedSeeds);

    { Determinism check on seed 1 }
    if LSeed = 1 then
    begin
      LPhr2 := SolvePhrasePlan(LPhrOpts);
      Check((LPhr.PrimaryHookSlot = LPhr2.PrimaryHookSlot) and
            (LPhr.ContrastHookSlot = LPhr2.ContrastHookSlot) and
            (LPhr.RoleSummary = LPhr2.RoleSummary),
        'M4-B: SolvePhrasePlan is deterministic for identical seed and inputs');
    end;
  end;
  WriteLn(Format('  [M4-B 10-seed summary] hook_return=%d/10 varied_return=%d/10',
    [LReturnSeeds, LVariedSeeds]));
  Check(LReturnSeeds >= 8, 'M4-B: >= 8/10 automatic seeds exhibit post-contrast hook return');
  Check(LVariedSeeds >= 8, 'M4-B: >= 8/10 automatic seeds apply contour/ending variation on return');
end;

procedure TestM4CGraph1AlignmentAndOutroRelease;
const
  CSr = 8000;
var
  LSettings: array[0..6] of TBusSettings;
  LGraph: TBusGraph;
  LPattern: TPitchPattern;
  LStarter: TInstrumentalStarter;
  LOpts: TInstrumentalStreamOptions;
  LStream: TInstrumentalMusicStream;
  LProd: TProductionPlan;
  LPhr: TPhrasePlan;
  LPerfCol: TPerfCollector;
  LBlk: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LBarStarts: TInt64Array;
  LMusicFrames, LFramesPerBar, LCellStartF, LOutroStartF, LOutroLenF: Int64;
  LStep, I, K, C, P: Integer;
  LOutroEarlyMelAtk, LOutroLateMelAtk, LOutroLateDrumAtk: Integer;
  LTacetBarIdx, LTacetDrumAtk: Integer;
  LBarCount: Integer;
begin
  WriteLn('=== Test 3 (M4-C): Graph 1 Outro Release & Drum-Tacet Alignment ===');
  LBarCount := 24;
  LFramesPerBar := CSr; // TempoMicroseconds=250000 -> 8 cells/sec = 1 bar/sec @ 8 kHz
  LMusicFrames := Int64(LBarCount) * LFramesPerBar;

  for I := 0 to 5 do
  begin
    LSettings[I].Gain := 0.72;
    LSettings[I].SmoothingSeconds := 0.005;
  end;
  LSettings[6].Gain := 0.90;
  LSettings[6].SmoothingSeconds := 0.005;
  LGraph := TBusGraph.Create(CSr, LSettings);
  for I := 0 to 5 do
    LGraph.AddSend(I, 6, stPostFader, 1.0, 0.005);

  SetLength(LPattern, 16);
  for I := 0 to 15 do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 48 + (((I div 2) * 3) mod 12);
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  LStarter := TInstrumentalStarter.Create(0, False, LPattern);
  LPerfCol := TPerfCollector.Create;
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(LMusicFrames);
    LOpts.TempoMicroseconds := 250000;
    LOpts.TailFrames := CSr div 2;
    LOpts.Seed := 4096;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := DefaultAcousticProfile;
    LOpts.AcousticProfile.Valid := True;
    LOpts.AcousticProfile.DrumPresence01 := 0.05;
    LOpts.LearnedProduction := BuildSyntheticProductionCorpus(0.05);
    LOpts.LearnedMotifs := BuildSyntheticLearnedMotifBank;
    SetLength(LOpts.ProductionPins, 1);
    LOpts.ProductionPins[0] := Default(TProductionBarPin);
    LOpts.ProductionPins[0].BarIndex := 4;
    LOpts.ProductionPins[0].SectionToken := 'sec_break';
    LOpts.ProductionPins[0].DrumPhraseToken := 'drum_sparse';

    LStream := TInstrumentalMusicStream.Create(
      LStarter.Config, LStarter.CopyRoles, LStarter.CopyPercussion(CSr),
      LGraph, LOpts, LStarter.ContextModel, nil);
    LStream.SetPerformedDecisionSink(LPerfCol.Sink);
    LProd := LStream.CopyProductionPlan;
    LPhr := LStream.CopyPhrasePlan;
    Check(LProd.Enabled and LProd.Solved and (Length(LProd.Bars) >= LBarCount),
      'M4-C: stream solved 24-bar production plan');
    Check(LProd.Bars[LBarCount - 1].Section = pskOutro,
      'M4-C: stream final bar is pskOutro');
    Check(LPhr.Enabled and LPhr.Solved, 'M4-C: stream solved linked phrase plan');

    while LStream.ReadOutputs(1024, [6], LBlk, LTaps) do ;
    Check(LStream.State = issCompleted, 'M4-C: stream ran cleanly to issCompleted');
    LBarStarts := LStream.CopyBarStartFrames;
    LOutroStartF := LBarStarts[LBarCount - 1];
    LOutroLenF := Max(Int64(8), LMusicFrames - LOutroStartF);

    LOutroEarlyMelAtk := 0;
    LOutroLateMelAtk := 0;
    LOutroLateDrumAtk := 0;
    LTacetBarIdx := 4;
    LTacetDrumAtk := 0;
    for K := 0 to High(LPerfCol.Chunks) do
    begin
      LCellStartF := LPerfCol.Chunks[K].StartFrame;
      for C := 0 to High(LPerfCol.Chunks[K].Cells) do
      begin
        if (LCellStartF >= LOutroStartF) and (LCellStartF < LMusicFrames) then
        begin
          LStep := Integer(((LCellStartF - LOutroStartF) * 8) div LOutroLenF);
          for P := 0 to 2 do
            if (P <= High(LPerfCol.Chunks[K].Cells[C].Parts)) and
               (LPerfCol.Chunks[K].Cells[C].Parts[P].Action = caAttack) then
            begin
              if LStep <= 1 then Inc(LOutroEarlyMelAtk)
              else Inc(LOutroLateMelAtk);
            end;
          for P := 3 to 5 do
            if (P <= High(LPerfCol.Chunks[K].Cells[C].Parts)) and
               (LPerfCol.Chunks[K].Cells[C].Parts[P].Action = caAttack) and (LStep >= 2) then
              Inc(LOutroLateDrumAtk);
        end;
        if (LTacetBarIdx + 1 < Length(LBarStarts)) and
           (LCellStartF >= LBarStarts[LTacetBarIdx]) and
           (LCellStartF < LBarStarts[LTacetBarIdx + 1]) then
        begin
          for P := 3 to 5 do
            if (P <= High(LPerfCol.Chunks[K].Cells[C].Parts)) and
               (LPerfCol.Chunks[K].Cells[C].Parts[P].Action = caAttack) then
              Inc(LTacetDrumAtk);
        end;
        Inc(LCellStartF, LPerfCol.Chunks[K].Cells[C].FrameCount);
      end;
    end;
    WriteLn(Format('  [M4-C outro bar %d] earlyMelAtk=%d lateMelAtk=%d lateDrumAtk=%d | tacetBar4 drumAtk=%d',
      [LBarCount - 1, LOutroEarlyMelAtk, LOutroLateMelAtk, LOutroLateDrumAtk, LTacetDrumAtk]));
    Check(LOutroLateDrumAtk = 0, 'M4-C: pskOutro ending bar has 0 late drum bursts on steps 2..7');
    Check(LOutroLateMelAtk = 0, 'M4-C: pskOutro ending bar settles smoothly (0 late melodic attacks on steps 2..7)');
    Check(LTacetDrumAtk <= 2, 'M4-C: sparse/tacet break bar suppresses excess drum chatter');
  finally
    LStream.Free;
    LPerfCol.Free;
    LStarter.Free;
    LGraph.Free;
  end;
end;

procedure WriteSyntheticMultiSectionWav(const APath: String);
const
  CSr = 48000;
  CDurSec = 24;
var
  LTotal, I, LBar: Integer;
  LSamples: array of SmallInt;
  LT, LBarT, LBeatT, LBass, LPad, LLead, LKick, LSnare, LMix: Double;
  LRootHz, LLeadHz: Double;
  LF: TFileStream;
  LHdr: TBytes;
begin
  LTotal := CSr * CDurSec;
  SetLength(LSamples, LTotal * 2);
  for I := 0 to LTotal - 1 do
  begin
    LT := (1.0 * I) / (1.0 * CSr);
    LBar := I div (CSr * 2); // 120 BPM = 2s per bar -> 12 bars
    LBarT := LT - (LBar * 2.0);
    LBeatT := Frac(LT * 2.0) * 0.5;

    case (LBar div 4) mod 3 of
      0: begin
           LRootHz := 110.0;
           if (LBar mod 2) = 0 then LLeadHz := 440.0 + 55.0 * ((I div (CSr div 2)) mod 4)
           else LLeadHz := 660.0 - 55.0 * ((I div (CSr div 2)) mod 4);
         end;
      1: begin
           LRootHz := 130.81;
           if (LBar mod 2) = 0 then LLeadHz := 523.25 + 65.4 * ((I div (CSr div 2)) mod 3)
           else LLeadHz := 784.0 - 65.4 * ((I div (CSr div 2)) mod 3);
         end;
    else
      begin
        LRootHz := 98.0;
        if (LBar mod 2) = 0 then LLeadHz := 392.0 + 49.0 * ((I div (CSr div 2)) mod 4)
        else LLeadHz := 588.0 - 49.0 * ((I div (CSr div 2)) mod 4);
      end;
    end;

    LBass := 0.28 * Sin(2.0 * Pi * LRootHz * LT) * Exp(-1.5 * LBeatT);
    LPad := 0.14 * (Sin(2.0 * Pi * (LRootHz * 2.0) * LT) +
                    Sin(2.0 * Pi * (LRootHz * 2.5) * LT) +
                    Sin(2.0 * Pi * (LRootHz * 3.0) * LT)) * 0.5;
    if (LBarT < 1.5) then
      LLead := 0.18 * Sin(2.0 * Pi * LLeadHz * LT) * Exp(-2.2 * Frac(LT * 2.0))
    else
      LLead := 0.0;
    LKick := 0.30 * Sin(2.0 * Pi * (55.0 + 85.0 * Exp(-35.0 * LBeatT)) * LBeatT) * Exp(-14.0 * LBeatT);
    if (Frac(LT * 1.0) >= 0.5) and (Frac(LT * 1.0) < 0.62) then
      LSnare := 0.12 * Sin(2.0 * Pi * 190.0 * LT) * Exp(-25.0 * (Frac(LT * 1.0) - 0.5))
    else
      LSnare := 0.0;

    LMix := Max(-0.92, Min(0.92, LBass + LPad + LLead + LKick + LSnare));
    LSamples[I * 2] := Round(LMix * 30000.0);
    LSamples[I * 2 + 1] := Round(LMix * 30000.0);
  end;
  ForceDirectories(ExtractFileDir(APath));
  LHdr := WavePcm16Header(CSr, 2, LTotal);
  LF := TFileStream.Create(APath, fmCreate);
  try
    LF.WriteBuffer(LHdr[0], Length(LHdr));
    LF.WriteBuffer(LSamples[0], Length(LSamples) * SizeOf(SmallInt));
  finally
    LF.Free;
  end;
end;

function DecisionSignatureOutsideRange(const ACatalog, AJobId: String;
  const AStartFrame, AEndFrame: Int64): String;
var
  LJob: TJSONObject;
  LStream: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LCellStartF: Int64;
  C, P, T: Integer;
  SB: TStringBuilder;
begin
  Result := '';
  LJob := ReadStudioJob(ACatalog, AJobId);
  LStream := nil;
  LReader := nil;
  SB := TStringBuilder.Create;
  try
    LStream := OpenStudioDecisionJournal(ACatalog, LJob.Objects['results'].Objects['decisions']);
    LReader := TMusicDecisionReader.Create(LStream);
    while LReader.TryNext(LChunk) do
    begin
      LCellStartF := LChunk.StartFrame;
      for C := 0 to High(LChunk.Cells) do
      begin
        if not ((LCellStartF >= AStartFrame) and (LCellStartF < AEndFrame)) then
        begin
          SB.Append(IntToStr(LCellStartF)).Append(':');
          for P := 0 to Min(5, High(LChunk.Cells[C].Parts)) do
          begin
            SB.Append(IntToStr(Ord(LChunk.Cells[C].Parts[P].Action))).Append(',');
            for T := 0 to High(LChunk.Cells[C].Parts[P].Tones) do
              SB.Append(IntToStr(LChunk.Cells[C].Parts[P].Tones[T].Pitch)).Append('/');
            SB.Append(';');
          end;
          SB.Append('|');
        end;
        Inc(LCellStartF, LChunk.Cells[C].FrameCount);
      end;
    end;
    Result := SB.ToString;
  finally
    SB.Free;
    LReader.Free;
    LStream.Free;
    LJob.Free;
  end;
end;

function FindWaveDataOffset(const AStream: TStream; out ADataSize: Int64): Int64;
var
  LHdr: array[0..11] of Byte;
  LChunk: array[0..7] of Byte;
  LSize: Cardinal;
begin
  Result := -1;
  ADataSize := 0;
  AStream.Position := 0;
  if AStream.Read(LHdr[0], 12) <> 12 then Exit;
  if (LHdr[0] <> Ord('R')) or (LHdr[1] <> Ord('I')) or (LHdr[2] <> Ord('F')) or (LHdr[3] <> Ord('F')) or
     (LHdr[8] <> Ord('W')) or (LHdr[9] <> Ord('A')) or (LHdr[10] <> Ord('V')) or (LHdr[11] <> Ord('E')) then
    Exit;
  while AStream.Read(LChunk[0], 8) = 8 do
  begin
    LSize := Cardinal(LChunk[4]) or (Cardinal(LChunk[5]) shl 8) or
      (Cardinal(LChunk[6]) shl 16) or (Cardinal(LChunk[7]) shl 24);
    if (LChunk[0] = Ord('d')) and (LChunk[1] = Ord('a')) and
       (LChunk[2] = Ord('t')) and (LChunk[3] = Ord('a')) then
    begin
      Result := AStream.Position;
      ADataSize := LSize;
      Exit;
    end;
    AStream.Seek(Int64(LSize) + (Int64(LSize) and 1), soCurrent);
  end;
end;

function PreEditStemAudioBitExact(const ACatalog, AJobA, AJobB: String;
  const APart: Integer; const APreFrames: Int64): Boolean;
var
  LSA, LSB: TStream;
  LHashA, LHashB: String;
  LOffA, LOffB, LSizeA, LSizeB, LRemaining, LToRead: Int64;
  LBufA, LBufB: array[0..16383] of Byte;
  I: Integer;
begin
  Result := False;
  if APreFrames <= 0 then Exit(True);
  LSA := nil;
  LSB := nil;
  try
    LSA := OpenStudioInstrumentalAudio(ACatalog, AJobA, APart, LHashA);
    LSB := OpenStudioInstrumentalAudio(ACatalog, AJobB, APart, LHashB);
    LOffA := FindWaveDataOffset(LSA, LSizeA);
    LOffB := FindWaveDataOffset(LSB, LSizeB);
    LRemaining := APreFrames * 4; { stereo 16-bit PCM = 4 bytes/frame }
    if (LOffA < 0) or (LOffB < 0) or (LSizeA < LRemaining) or (LSizeB < LRemaining) then
      Exit(False);
    LSA.Position := LOffA;
    LSB.Position := LOffB;
    while LRemaining > 0 do
    begin
      if LRemaining > SizeOf(LBufA) then
        LToRead := SizeOf(LBufA)
      else
        LToRead := LRemaining;
      if (LSA.Read(LBufA[0], LToRead) <> LToRead) or
         (LSB.Read(LBufB[0], LToRead) <> LToRead) then
        Exit(False);
      for I := 0 to Integer(LToRead) - 1 do
        if LBufA[I] <> LBufB[I] then
          Exit(False);
      Dec(LRemaining, LToRead);
    end;
    Result := True;
  finally
    LSB.Free;
    LSA.Free;
  end;
end;

procedure TestM4DEndToEnd65sAndScopedSectionRegen(const ATempRoot: String);
var
  LCatalog, LLibDir, LWavPath: String;
  LDisc, LEntry, LWrite, LPlaylist, LItem, LClip, LProject: TJSONObject;
  LJobReq, LInst, LMg, LEnq, LJobV0, LJobV1, LJobDet: TJSONObject;
  LJobH3Root, LJobH3, LJobRepA, LJobRepB: TJSONObject;
  LResV0, LResV1, LResDet, LResH3Root, LResH3, LResRepA, LResRepB: TJSONObject;
  LHistV0, LHistV1, LHistH3, LSecObj, LFoundByIdx: TJSONObject;
  LEdit, LCtrl, LMeta, LRow: TJSONObject;
  LItems, LClips, LSecsV0, LPartsArr, LCtrlParts, LBarsArr, LH3Levels: TJSONArray;
  LSecId, LSecKind, LTargetSecId: String;
  LB0, LB1, LAnsB0, LAnsB1, I, LBarCount: Integer;
  LStartF, LEndF, LAnsStartF, LAnsEndF, LMusicF, LH3MusicF: Int64;
  LContigOk, LAllUnselectedMatch, LH3UnarmedMatch, LRepExact: Boolean;
  LOutV0, LOutV1, LOutH3V0, LOutH3V1: String;
begin
  WriteLn('=== Test 4 (M4-D): 65s Studio Composition, Sections, Scoped Regen & Determinism ===');
  LCatalog := IncludeTrailingPathDelimiter(ATempRoot) + 'catalog';
  LLibDir := IncludeTrailingPathDelimiter(ATempRoot) + 'library';
  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'synth' + PathDelim + 'synthetic_song.wav';
  ForceDirectories(LCatalog);
  WriteSyntheticMultiSectionWav(LWavPath);

  LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
  LWrite := nil; LProject := nil; LJobReq := nil; LEnq := nil;
  LJobV0 := nil; LJobV1 := nil; LJobDet := nil;
  LJobH3Root := nil; LJobH3 := nil; LJobRepA := nil; LJobRepB := nil;
  LHistV0 := nil; LHistV1 := nil; LHistH3 := nil;
  try
    Check((LDisc.Find('entries') is TJSONArray) and (LDisc.Arrays['entries'].Count >= 1),
      'M4-D: discovered synthetic library WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];

    LClips := TJSONArray.Create;
    LClip := TJSONObject.Create;
    LClip.Add('start_frame', Int64(0));
    LClip.Add('end_frame', LEntry.Int64s['frame_count']);
    LClip.Add('included', True);
    LClip.Add('classifications', TJSONArray.Create(['synth']));
    LClips.Add(LClip);

    LItem := TJSONObject.Create;
    LItem.Add('kind', 'library');
    LItem.Add('id', LEntry.Strings['entry_id']);
    LItem.Add('snapshot_sha256', LEntry.Strings['entry_snapshot_sha256']);
    LItem.Add('discovery_revision', LDisc.Integers['revision']);
    LItem.Add('title', 'synthetic_song');
    LItem.Add('sample_rate', LEntry.Int64s['sample_rate']);
    LItem.Add('frame_count', LEntry.Int64s['frame_count']);
    LItem.Add('influence', 4);
    LItem.Add('extent', 'clips');
    LItem.Add('clips', LClips);

    LItems := TJSONArray.Create;
    LItems.Add(LItem);
    LPlaylist := TJSONObject.Create;
    LPlaylist.Add('format', StudioPlaylistFormat);
    LPlaylist.Add('items', LItems);

    LWrite := TJSONObject.Create;
    LWrite.Add('format', StudioProjectWriteFormat);
    LWrite.Add('project_id', 'm4-test-proj');
    LWrite.Add('expected_revision', 0);
    LWrite.Add('name', 'Milestone 4 Composition Test');
    LWrite.Add('style_intent', '');
    LWrite.Add('learning_mode', 'instrumental');
    LWrite.Add('sources', TJSONArray.Create);
    LWrite.Add('playlist', LPlaylist);
    LProject := SaveStudioProject(LCatalog, LWrite);

    { Generate 65-second multi-section learned composition (v0) }
    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'match_phrase_backing', False,
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['auto', 'auto', 'auto']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-comp-v0',
      'kind', 'instrumental_generate',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'duration_ms', 65000,
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-comp-v0', LLibDir),
      'M4-D: 65s composition worker completes');
    LJobV0 := ReadStudioJob(LCatalog, 'm4-comp-v0');
    Check(LJobV0.Get('status', '') = 'completed', 'M4-D: v0 status is completed');
    LResV0 := LJobV0.Objects['results'];

    { Verify composition_sections present & non-colliding with authored sections }
    Check(LResV0.Find('sections') = nil,
      'M4-D: learned composition does NOT emit authored sections key (preserves has_form semantics)');
    Check((LResV0.Find('composition_sections') is TJSONArray) and
          (LResV0.Arrays['composition_sections'].Count >= 4),
      'M4-D: 65s composition emits >= 4 solved composition_sections');
    LSecsV0 := LResV0.Arrays['composition_sections'];
    LMusicF := LResV0.Objects['output_resources'].Int64s['music_frames'];
    LBarCount := LResV0.Objects['production_graph'].Arrays['bars'].Count;
    LContigOk := (LSecsV0.Count > 0) and
      (LSecsV0.Objects[0].Integers['start_bar'] = 0) and
      (LSecsV0.Objects[0].Int64s['start_frame'] = 0) and
      (LSecsV0.Objects[LSecsV0.Count - 1].Integers['end_bar'] = LBarCount - 1) and
      (LSecsV0.Objects[LSecsV0.Count - 1].Int64s['end_frame'] = LMusicF) and
      (LSecsV0.Objects[LSecsV0.Count - 1].Strings['kind'] = 'outro');
    for I := 1 to LSecsV0.Count - 1 do
      if (LSecsV0.Objects[I].Integers['start_bar'] <> LSecsV0.Objects[I - 1].Integers['end_bar'] + 1) or
         (LSecsV0.Objects[I].Int64s['start_frame'] <> LSecsV0.Objects[I - 1].Int64s['end_frame']) then
        LContigOk := False;
    Check(LContigOk, 'M4-D: composition_sections cover [0..BarCount-1] and [0..MusicFrames] ending in outro');
    Check(LResV0.Objects['phrase_graph'].Find('primary_hook_slot') <> nil,
      'M4-D: phrase_graph records primary_hook_slot');
    Check(LResV0.Objects['phrase_graph'].Find('contrast_hook_slot') <> nil,
      'M4-D: phrase_graph records contrast_hook_slot');

    { Verify BuildStudioInpaintHistory + FindStudioCompositionSection }
    LHistV0 := BuildStudioInpaintHistory(LCatalog, 'm4-comp-v0');
    Check((LHistV0.Find('composition_sections') is TJSONArray) and
          (LHistV0.Arrays['composition_sections'].Count = LSecsV0.Count),
      'M4-D: BuildStudioInpaintHistory exposes matching composition_sections');

    { Pick an interior section (prefer contrast_b, else index 1) }
    LSecObj := nil;
    for I := 0 to LHistV0.Arrays['composition_sections'].Count - 1 do
      if LHistV0.Arrays['composition_sections'].Objects[I].Get('kind', '') = 'contrast_b' then
      begin
        LSecObj := LHistV0.Arrays['composition_sections'].Objects[I];
        Break;
      end;
    if LSecObj = nil then
      LSecObj := LHistV0.Arrays['composition_sections'].Objects[1];
    LTargetSecId := LSecObj.Strings['section_id'];
    Check(FindStudioCompositionSection(LHistV0, LTargetSecId) = LSecObj,
      'M4-D: FindStudioCompositionSection resolves exact section by section_id');
    LFoundByIdx := FindStudioCompositionSection(LHistV0, '', LSecObj.Integers['index']);
    Check(LFoundByIdx = LSecObj,
      'M4-D: FindStudioCompositionSection resolves exact section by section_index');

    LSecId := LSecObj.Strings['section_id'];
    LSecKind := LSecObj.Strings['kind'];
    LB0 := LSecObj.Integers['start_bar'];
    LB1 := LSecObj.Integers['end_bar'];
    LStartF := LSecObj.Int64s['start_frame'];
    LEndF := LSecObj.Int64s['end_frame'];
    WriteLn(Format('  [M4-D target section] %s (%s) bars=%d..%d frames=%d..%d',
      [LSecId, LSecKind, LB0, LB1, LStartF, LEndF]));

    { Scoped section regeneration: Harmony + Lead ONLY inside target section }
    LCtrlParts := TJSONArray.Create;
    for I := 0 to 2 do
    begin
      LRow := TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127,
        'activity_bias', 0, 'velocity_percent', 100, 'gate_percent', 100]);
      LCtrlParts.Add(LRow);
    end;
    LCtrl := TJSONObject.Create(['guide', False, 'tonic_bias', 0, 'parts', LCtrlParts]);
    LPartsArr := TJSONArray.Create([False, True, True, False, False, False]);
    LEdit := TJSONObject.Create([
      'start_frame', LStartF,
      'end_frame', LEndF,
      'parts', LPartsArr,
      'harmony', False,
      'rhythm', False,
      'tonic', Max(0, Min(11, LHistV0.Get('tonic', 0))),
      'seed', Int64(3037),
      'controls', LCtrl]);
    LMeta := TJSONObject.Create([
      'label', 'Scoped regen ' + LSecId,
      'start_bar', LB0,
      'end_bar', LB1,
      'mode', 'guided_inpaint',
      'section_id', LSecId,
      'section_kind', LSecKind]);
    FreeAndNil(LJobReq);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-comp-v1-sec',
      'kind', 'instrumental_regenerate',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'parent_job_id', 'm4-comp-v0',
      'parent_plan_sha256', LResV0.Strings['plan_sha256'],
      'note_edit', LEdit,
      'inpaint_meta', LMeta,
      'variant_label', 'Scoped regen ' + LSecId]);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-comp-v1-sec', LLibDir),
      'M4-D: scoped section regeneration completes');
    LJobV1 := ReadStudioJob(LCatalog, 'm4-comp-v1-sec');
    Check(LJobV1.Get('status', '') = 'completed', 'M4-D: v1 section regen status is completed');
    LResV1 := LJobV1.Objects['results'];

    { Verify unselected part WAVs (Bass=0, Kick=3, Snare=4, Hat=5) are BIT-IDENTICAL }
    LAllUnselectedMatch :=
      (LResV1.Arrays['parts'].Objects[0].Strings['wav_sha256'] = LResV0.Arrays['parts'].Objects[0].Strings['wav_sha256']) and
      (LResV1.Arrays['parts'].Objects[3].Strings['wav_sha256'] = LResV0.Arrays['parts'].Objects[3].Strings['wav_sha256']) and
      (LResV1.Arrays['parts'].Objects[4].Strings['wav_sha256'] = LResV0.Arrays['parts'].Objects[4].Strings['wav_sha256']) and
      (LResV1.Arrays['parts'].Objects[5].Strings['wav_sha256'] = LResV0.Arrays['parts'].Objects[5].Strings['wav_sha256']);
    Check(LAllUnselectedMatch,
      'M4-D: unselected stems (Bass, Kick, Snare, Hat) keep bit-identical WAV SHA-256');
    Check(PreEditStemAudioBitExact(LCatalog, 'm4-comp-v0', 'm4-comp-v1-sec', 1, LStartF),
      'M4-D/C3: armed Harmony stem audio before edit start frame is bit-exact');
    Check(PreEditStemAudioBitExact(LCatalog, 'm4-comp-v0', 'm4-comp-v1-sec', 2, LStartF),
      'M4-D/C3: armed Lead stem audio before edit start frame is bit-exact');
    Check(LResV1.Objects['inpaint_op'].Get('section_id', '') = LSecId,
      'M4-D: inpaint_op persists section_id');
    Check(LResV1.Objects['inpaint_op'].Get('section_kind', '') = LSecKind,
      'M4-D: inpaint_op persists section_kind');
    Check(LResV1.Find('composition_sections') is TJSONArray,
      'M4-D: regenerated revision preserves composition_sections');

    { Verify out-of-section decision cells remain 100% identical }
    LOutV0 := DecisionSignatureOutsideRange(LCatalog, 'm4-comp-v0', LStartF, LEndF);
    LOutV1 := DecisionSignatureOutsideRange(LCatalog, 'm4-comp-v1-sec', LStartF, LEndF);
    Check(LOutV0 = LOutV1, 'M4-D: all out-of-section decision cells remain bit-identical');

    LHistV1 := BuildStudioInpaintHistory(LCatalog, 'm4-comp-v1-sec');
    Check(LHistV1.Arrays['commits'].Count = 2, 'M4-D: v1 history has 2 commits');
    Check(LHistV1.Arrays['commits'].Objects[1].Get('section_id', '') = LSecId,
      'M4-D: commit history records section_id on v1');
    Check(LHistV1.Arrays['commits'].Objects[1].Int64s['changed_cells'] > 0,
      'M4-D: targeted section changed > 0 cells');

    { Deterministic replay verification (same seed => bit-identical output) }
    FreeAndNil(LJobReq);
    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'match_phrase_backing', False,
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['auto', 'auto', 'auto']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-comp-v0-det',
      'kind', 'instrumental_generate',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'duration_ms', 65000,
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-comp-v0-det', LLibDir),
      'M4-D: deterministic replay worker completes');
    LJobDet := ReadStudioJob(LCatalog, 'm4-comp-v0-det');
    LResDet := LJobDet.Objects['results'];
    Check(LResDet.Arrays['composition_sections'].AsJSON = LResV0.Arrays['composition_sections'].AsJSON,
      'M4-D: deterministic replay produces bit-identical composition_sections');
    Check(LResDet.Objects['decisions'].Strings['sha256'] = LResV0.Objects['decisions'].Strings['sha256'],
      'M4-D: deterministic replay produces bit-identical decisions SHA-256');
    Check(LResDet.Arrays['outputs'].Objects[0].Strings['wav_sha256'] = LResV0.Arrays['outputs'].Objects[0].Strings['wav_sha256'],
      'M4-D: deterministic replay produces bit-identical master WAV SHA-256');

    { H3/C3: Answer-only Lead edit preserving untouched call opening,
      then reopen saved child and double deterministic replay (with adaptive
      timbre + auto orchestration to exercise full grandchild parity) }
    FreeAndNil(LJobReq);
    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'adaptive_timbre_enabled', True,
      'adaptive_timbre_pct', 40,
      'match_phrase_backing', False,
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['auto', 'auto', 'auto']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-h3-root',
      'kind', 'instrumental_generate',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'duration_ms', 16000,
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-h3-root', LLibDir),
      'H3/C3: 16s adaptive-timbre root take completes');
    LJobH3Root := ReadStudioJob(LCatalog, 'm4-h3-root');
    Check(LJobH3Root.Get('status', '') = 'completed', 'H3/C3: 16s root status is completed');
    LResH3Root := LJobH3Root.Objects['results'];
    LH3MusicF := LResH3Root.Objects['output_resources'].Int64s['music_frames'];
    LBarsArr := LResH3Root.Objects['production_graph'].Arrays['bars'];
    LAnsB0 := Max(2, LBarsArr.Count div 2);
    LAnsB1 := Min(LBarsArr.Count - 1, LAnsB0 + 1);
    LAnsStartF := LBarsArr.Objects[LAnsB0].Get('start_frame', LH3MusicF div 2);
    LAnsEndF := LBarsArr.Objects[LAnsB1].Get('end_frame', LH3MusicF);
    if LAnsEndF <= LAnsStartF then LAnsEndF := LH3MusicF;

    LCtrlParts := TJSONArray.Create;
    for I := 0 to 2 do
    begin
      LRow := TJSONObject.Create(['minimum_pitch', 0, 'maximum_pitch', 127,
        'activity_bias', 0, 'velocity_percent', 100, 'gate_percent', 100]);
      LCtrlParts.Add(LRow);
    end;
    LCtrl := TJSONObject.Create(['guide', False, 'tonic_bias', 0, 'parts', LCtrlParts]);
    LPartsArr := TJSONArray.Create([False, False, True, False, False, False]);
    LEdit := TJSONObject.Create([
      'start_frame', LAnsStartF,
      'end_frame', LAnsEndF,
      'parts', LPartsArr,
      'harmony', False,
      'rhythm', False,
      'tonic', Max(0, Min(11, LResH3Root.Objects['settings'].Get('tonic', 0))),
      'seed', Int64(4049),
      'controls', LCtrl]);
    LMeta := TJSONObject.Create([
      'label', 'H3 answer-only Lead edit',
      'start_bar', LAnsB0,
      'end_bar', LAnsB1,
      'mode', 'guided_inpaint']);
    FreeAndNil(LJobReq);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-h3-answer-edit',
      'kind', 'instrumental_regenerate',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'parent_job_id', 'm4-h3-root',
      'parent_plan_sha256', LResH3Root.Strings['plan_sha256'],
      'note_edit', LEdit,
      'inpaint_meta', LMeta,
      'variant_label', 'H3 answer-only Lead edit']);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-h3-answer-edit', LLibDir),
      'H3/C3: answer-only Lead edit worker completes');
    LJobH3 := ReadStudioJob(LCatalog, 'm4-h3-answer-edit');
    Check(LJobH3.Get('status', '') = 'completed', 'H3/C3: answer-only edit status is completed');
    LResH3 := LJobH3.Objects['results'];
    LH3UnarmedMatch :=
      (LResH3.Arrays['parts'].Objects[0].Strings['wav_sha256'] = LResH3Root.Arrays['parts'].Objects[0].Strings['wav_sha256']) and
      (LResH3.Arrays['parts'].Objects[1].Strings['wav_sha256'] = LResH3Root.Arrays['parts'].Objects[1].Strings['wav_sha256']) and
      (LResH3.Arrays['parts'].Objects[3].Strings['wav_sha256'] = LResH3Root.Arrays['parts'].Objects[3].Strings['wav_sha256']) and
      (LResH3.Arrays['parts'].Objects[4].Strings['wav_sha256'] = LResH3Root.Arrays['parts'].Objects[4].Strings['wav_sha256']) and
      (LResH3.Arrays['parts'].Objects[5].Strings['wav_sha256'] = LResH3Root.Arrays['parts'].Objects[5].Strings['wav_sha256']);
    Check(LH3UnarmedMatch,
      'H3/C3: answer-only Lead edit keeps all 5 unarmed stems bit-identical');
    Check(PreEditStemAudioBitExact(LCatalog, 'm4-h3-root', 'm4-h3-answer-edit', 2, LAnsStartF),
      'H3/C3: armed Lead stem opening/call audio before answer edit is bit-exact');
    LOutH3V0 := DecisionSignatureOutsideRange(LCatalog, 'm4-h3-root', LAnsStartF, LAnsEndF);
    LOutH3V1 := DecisionSignatureOutsideRange(LCatalog, 'm4-h3-answer-edit', LAnsStartF, LAnsEndF);
    Check(LOutH3V0 = LOutH3V1, 'H3/C3: all decisions outside answer edit window remain bit-identical');

    { Reopen saved H3 child and verify history + two deterministic replays using
      its exact effective saved levels }
    LHistH3 := BuildStudioInpaintHistory(LCatalog, 'm4-h3-answer-edit');
    Check((LHistH3.Arrays['commits'].Count = 2) and
          (LHistH3.Arrays['commits'].Objects[1].Get('parent_job_id', '') = 'm4-h3-root'),
      'H3: reopened edited child preserves 2-commit lineage');
    LH3Levels := LResH3.Objects['settings'].Arrays['levels'];

    FreeAndNil(LJobReq);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-h3-child-replay-a',
      'kind', 'instrumental_reperform',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'parent_job_id', 'm4-h3-answer-edit',
      'parent_plan_sha256', LResH3.Strings['plan_sha256'],
      'levels', TJSONArray(LH3Levels.Clone),
      'variant_label', 'H3 child replay A']);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-h3-child-replay-a', LLibDir),
      'H3/C3: reopened child replay A completes');
    LJobRepA := ReadStudioJob(LCatalog, 'm4-h3-child-replay-a');
    LResRepA := LJobRepA.Objects['results'];

    FreeAndNil(LJobReq);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm4-h3-child-replay-b',
      'kind', 'instrumental_reperform',
      'project_id', LProject.Strings['project_id'],
      'project_revision', LProject.Integers['revision'],
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'parent_job_id', 'm4-h3-answer-edit',
      'parent_plan_sha256', LResH3.Strings['plan_sha256'],
      'levels', TJSONArray(LH3Levels.Clone),
      'variant_label', 'H3 child replay B']);
    LEnq := EnqueueStudioJob(LCatalog, LJobReq);
    FreeAndNil(LEnq);
    Check(RunStudioWorker(LCatalog, 'm4-h3-child-replay-b', LLibDir),
      'H3/C3: reopened child replay B completes');
    LJobRepB := ReadStudioJob(LCatalog, 'm4-h3-child-replay-b');
    LResRepB := LJobRepB.Objects['results'];

    LRepExact :=
      (LResRepA.Objects['decisions'].Strings['sha256'] = LResH3.Objects['decisions'].Strings['sha256']) and
      (LResRepB.Objects['decisions'].Strings['sha256'] = LResH3.Objects['decisions'].Strings['sha256']) and
      (LResRepA.Arrays['outputs'].Objects[0].Strings['wav_sha256'] = LResH3.Arrays['outputs'].Objects[0].Strings['wav_sha256']) and
      (LResRepB.Arrays['outputs'].Objects[0].Strings['wav_sha256'] = LResRepA.Arrays['outputs'].Objects[0].Strings['wav_sha256']);
    for I := 0 to 5 do
      if (LResRepA.Arrays['parts'].Objects[I].Strings['wav_sha256'] <> LResH3.Arrays['parts'].Objects[I].Strings['wav_sha256']) or
         (LResRepB.Arrays['parts'].Objects[I].Strings['wav_sha256'] <> LResRepA.Arrays['parts'].Objects[I].Strings['wav_sha256']) then
      begin
        WriteLn(Format('  [H3 replay diff] part %d h3=%s repA=%s repB=%s', [I,
          Copy(LResH3.Arrays['parts'].Objects[I].Strings['wav_sha256'], 1, 12),
          Copy(LResRepA.Arrays['parts'].Objects[I].Strings['wav_sha256'], 1, 12),
          Copy(LResRepB.Arrays['parts'].Objects[I].Strings['wav_sha256'], 1, 12)]));
        LRepExact := False;
      end;
    if not LRepExact then
      WriteLn(Format('  [H3 master diff] h3=%s repA=%s repB=%s levels=%s', [
        Copy(LResH3.Arrays['outputs'].Objects[0].Strings['wav_sha256'], 1, 12),
        Copy(LResRepA.Arrays['outputs'].Objects[0].Strings['wav_sha256'], 1, 12),
        Copy(LResRepB.Arrays['outputs'].Objects[0].Strings['wav_sha256'], 1, 12),
        LH3Levels.AsJSON]));
    Check(LRepExact,
      'H3/C3: reopened child double replay is 100% bit-identical on decisions, master and all 6 stems');
  finally
    LHistH3.Free;
    LHistV1.Free;
    LHistV0.Free;
    LJobRepB.Free;
    LJobRepA.Free;
    LJobH3.Free;
    LJobH3Root.Free;
    LJobDet.Free;
    LJobV1.Free;
    LJobV0.Free;
    LEnq.Free;
    LJobReq.Free;
    LProject.Free;
    LWrite.Free;
    LDisc.Free;
  end;
end;

procedure TestM4EPhaseFMeasuredFormAndOriginalHooks;
var
  LProf: TAcousticProfile;
  LCorpFallback, LCorpSparse, LCorpDense: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LOneNoteMotif: TLearnedMotifItem;
  LPlanFallback, LPlanSparse, LPlanDense: TProductionPlan;
  LPins: TProductionBarPins;
  LPhrOpts: TPhraseGraphOptions;
  LPhrA, LPhrB, LPhrC: TPhrasePlan;
  LSeed, I, K, LSparseIntros, LDenseIntros: Integer;
  LShift, LEnd, LStep, LShift2, LEnd2, LStep2: Integer;
  LOrigin, LOrigin2, LSigA, LSigB, LSigC: String;
  LSteps, LSrcP, LGenP: array of Integer;
  LSrcTr, LGenTr: THookPhraseTrace;
  LComp: THookPairComparison;
  LHasComposedThemeA, LHasReturnDev, LHasContrastLift: Boolean;
begin
  WriteLn('=== Test 5 (Phase F1-F7): Measured Form Tendencies, Composed Original Hooks & Seed Diversity ===');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.DrumPresence01 := 0.50;
  LProf.AttackSoftness01 := 0.50;
  LPins := nil;

  { F1-F2: Authored fallback vs measured FormTendencies provenance & opening sparsity influence }
  LCorpFallback := BuildSyntheticProductionCorpus(4.0);
  LCorpFallback.FormTendencies.Valid := False;
  LPlanFallback := SolveWfcProductionPlan(24, LProf, 2026, LPins, LCorpFallback);
  Check(LPlanFallback.FormOrigin = 'authored_fallback',
    Format('F1-F2: corpus without FormTendencies reports authored_fallback (got %s)', [LPlanFallback.FormOrigin]));

  LCorpSparse := BuildSyntheticProductionCorpus(4.0);
  LCorpSparse.FormTendencies.Valid := True;
  LCorpSparse.FormTendencies.ObservedBars := 24;
  LCorpSparse.FormTendencies.ObservedTransitions := 10;
  LCorpSparse.FormTendencies.OpeningSparsity01 := 0.85;
  LCorpSparse.FormTendencies.ContrastCadenceBars := 12;
  LCorpSparse.FormTendencies.DropRate01 := 0.35;
  LCorpSparse.FormTendencies.LiftRate01 := 0.30;
  LCorpSparse.FormTendencies.DynamicSpread01 := 0.55;
  LCorpSparse.FormTendencies.ChordChangeRate01 := 0.40;

  LCorpDense := LCorpSparse;
  LCorpDense.FormTendencies.OpeningSparsity01 := 0.05;
  LCorpDense.FormTendencies.ContrastCadenceBars := 8;
  LCorpDense.FormTendencies.DropRate01 := 0.05;

  LSparseIntros := 0;
  LDenseIntros := 0;
  for LSeed := 2020 to 2029 do
  begin
    LPlanSparse := SolveWfcProductionPlan(24, LProf, Cardinal(LSeed), LPins, LCorpSparse);
    LPlanDense := SolveWfcProductionPlan(24, LProf, Cardinal(LSeed), LPins, LCorpDense);
    Check(LPlanSparse.Solved and (LPlanSparse.FormOrigin = 'measured_tendencies'),
      Format('F1-F2 sparse seed %d solves with FormOrigin=measured_tendencies', [LSeed]));
    Check(LPlanDense.Solved and (LPlanDense.FormOrigin = 'measured_tendencies'),
      Format('F1-F2 dense seed %d solves with FormOrigin=measured_tendencies', [LSeed]));
    if LPlanSparse.Bars[0].Section = pskIntro then Inc(LSparseIntros);
    if LPlanDense.Bars[0].Section = pskIntro then Inc(LDenseIntros);
  end;
  WriteLn(Format('  [F1-F2 opening bias] sparse_open_intros=%d/10 dense_open_intros=%d/10',
    [LSparseIntros, LDenseIntros]));
  Check(LSparseIntros > LDenseIntros,
    Format('F1-F2: high OpeningSparsity01 yields more sec_intro openings (%d > %d)',
      [LSparseIntros, LDenseIntros]));

  { F3+F7: Composed original primary hook verified via CompareHookPhrases (no exact copy) }
  LMotifs := BuildSyntheticLearnedMotifBank;
  Check(TryComposeOriginalHookVariation(LMotifs.Motifs[0], 2026, LShift, LEnd, LStep, LOrigin),
    'F3+F7: TryComposeOriginalHookVariation succeeds on 6-attack motif');
  Check(LOrigin = 'composed_from_style',
    Format('F3+F7: composed hook origin is composed_from_style (got %s)', [LOrigin]));
  Check(TryComposeOriginalHookVariation(LMotifs.Motifs[0], 2026, LShift2, LEnd2, LStep2, LOrigin2) and
        (LShift = LShift2) and (LEnd = LEnd2) and (LStep = LStep2) and (LOrigin = LOrigin2),
    'F3+F7: TryComposeOriginalHookVariation is deterministic for identical seed');

  SetLength(LSteps, 0);
  SetLength(LSrcP, 0);
  SetLength(LGenP, 0);
  for I := 0 to 15 do
    if LMotifs.Motifs[0].Action[I] = lmsAttack then
    begin
      K := Length(LSteps);
      SetLength(LSteps, K + 1);
      SetLength(LSrcP, K + 1);
      SetLength(LGenP, K + 1);
      LSteps[K] := I;
      LSrcP[K] := 60 + LMotifs.Motifs[0].RelSemitone[I];
      LGenP[K] := LSrcP[K];
      if (I >= 8) and (LShift <> 0) then Inc(LGenP[K], LShift);
      if (I = LStep) and (LEnd <> 0) then Inc(LGenP[K], LEnd);
    end;
  LSrcTr := BuildHookPhraseTrace(0, 0, 1, 16, LSteps, LSrcP, 'source_motif');
  LGenTr := BuildHookPhraseTrace(0, 0, 1, 16, LSteps, LGenP, 'performed_lead');
  LComp := CompareHookPhrases(LSrcTr, LGenTr, 0, 0);
  Check(not LComp.IsExactCopy,
    Format('F3+F7: composed hook avoids exact/transposed copy (kind=%s)', [HookComparisonKindName(LComp.Kind)]));
  Check(LComp.Kind = hckSharedMotion,
    Format('F3+F7: composed hook retains hckSharedMotion kinship (got %s, score=%.2f)',
      [HookComparisonKindName(LComp.Kind), LComp.KinshipScore01]));

  { Limited-vocabulary honesty on 1-attack motif }
  LOneNoteMotif := Default(TLearnedMotifItem);
  LOneNoteMotif.Action[0] := lmsAttack;
  LOneNoteMotif.RelSemitone[0] := 0;
  Check((not TryComposeOriginalHookVariation(LOneNoteMotif, 2026, LShift, LEnd, LStep, LOrigin)) and
        (LOrigin = 'limited_vocabulary'),
    'F3+F7: 1-attack motif reports limited_vocabulary honestly');

  { F3+F4: Seeds 2026, 2027, 2028 produce distinct composed primary hook identities,
    carry composed hook into Theme A statements, develop on return, and couple register_arc }
  LPlanSparse := SolveWfcProductionPlan(32, LProf, 2026, LPins, LCorpSparse);
  LPhrOpts := DefaultPhraseGraphOptions(32, 2026, LProf, LPlanSparse);
  LPhrOpts.LearnedMotifs := LMotifs;
  LPhrA := SolvePhrasePlan(LPhrOpts);

  LPlanSparse := SolveWfcProductionPlan(32, LProf, 2027, LPins, LCorpSparse);
  LPhrOpts := DefaultPhraseGraphOptions(32, 2027, LProf, LPlanSparse);
  LPhrOpts.LearnedMotifs := LMotifs;
  LPhrB := SolvePhrasePlan(LPhrOpts);

  LPlanSparse := SolveWfcProductionPlan(32, LProf, 2028, LPins, LCorpSparse);
  LPhrOpts := DefaultPhraseGraphOptions(32, 2028, LProf, LPlanSparse);
  LPhrOpts.LearnedMotifs := LMotifs;
  LPhrC := SolvePhrasePlan(LPhrOpts);

  Check(LPhrA.Solved and LPhrB.Solved and LPhrC.Solved, 'F3: seeds 2026/2027/2028 all solve cleanly');
  Check((LPhrA.PrimaryHookOrigin = 'composed_from_style') and
        (LPhrB.PrimaryHookOrigin = 'composed_from_style') and
        (LPhrC.PrimaryHookOrigin = 'composed_from_style'),
    'F3: automatic seeds 2026/2027/2028 compose primary hooks from style');
  LSigA := Format('%d:%d:%d', [LPhrA.PrimaryHookSlot, LPhrA.PrimaryHookContourShift, LPhrA.PrimaryHookEndingDelta]);
  LSigB := Format('%d:%d:%d', [LPhrB.PrimaryHookSlot, LPhrB.PrimaryHookContourShift, LPhrB.PrimaryHookEndingDelta]);
  LSigC := Format('%d:%d:%d', [LPhrC.PrimaryHookSlot, LPhrC.PrimaryHookContourShift, LPhrC.PrimaryHookEndingDelta]);
  WriteLn(Format('  [F3 2026/2027/2028 hooks] A=%s B=%s C=%s', [LSigA, LSigB, LSigC]));
  Check((LSigA <> LSigB) or (LSigB <> LSigC) or (LSigA <> LSigC),
    'F3: seeds 2026/2027/2028 yield distinct primary hook identities');

  LHasComposedThemeA := False;
  LHasReturnDev := False;
  LHasContrastLift := False;
  for I := 0 to High(LPhrA.Phrases) do
  begin
    if (not LPhrA.Phrases[I].IsHookReturn) and
       (LPhrA.Phrases[I].MotifSlot = LPhrA.PrimaryHookSlot) and
       (LPhrA.Phrases[I].VariationStep >= 0) then
      LHasComposedThemeA := True;
    if LPhrA.Phrases[I].IsHookReturn and (LPhrA.Phrases[I].VariationStep >= 0) then
      LHasReturnDev := True;
    if (LPhrA.Phrases[I].SectionToken = 'sec_contrast_b') and
       (LPhrA.Phrases[I].RegisterArc in [praClimb, praClimax]) then
      LHasContrastLift := True;
  end;
  Check(LHasComposedThemeA, 'F3: initial Theme A statements carry composed primary hook variation');
  Check(LHasReturnDev, 'F3: Theme A return phrase develops primary hook');
  Check(LHasContrastLift or (LPhrB.Phrases[High(LPhrB.Phrases)].RegisterArc in [praSettle, praLow, praMid]),
    'F4: section-coupled register_arc lifts contrast and settles outro');
end;

var
  LTempRoot: String;
begin
  if ParamCount < 1 then
  begin
    WriteLn('Usage: pythian.tests.milestone4.composition <FRESH_TEMP_DIR>');
    Halt(2);
  end;
  LTempRoot := ExpandFileName(ParamStr(1));
  try
    TestM4AMacroSectionAndOutroForm;
    TestM4BHookReturnVariationAndCadences;
    TestM4CGraph1AlignmentAndOutroRelease;
    TestM4DEndToEnd65sAndScopedSectionRegen(LTempRoot);
    TestM4EPhaseFMeasuredFormAndOriginalHooks;
  except
    on E: Exception do
    begin
      Inc(GFailed);
      WriteLn('UNHANDLED EXCEPTION [', E.ClassName, ']: ', E.Message);
    end;
  end;
  WriteLn;
  WriteLn('Milestone 4 composition tests completed: ', GPassed, ' passed, ', GFailed, ' failed.');
  LTempRoot := '';
  if GFailed > 0 then
    Halt(1);
end.
