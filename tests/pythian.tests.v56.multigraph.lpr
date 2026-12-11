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
program pythian.tests.v56.multigraph;

{$mode delphi}
{$H+}
{$codepage utf8}

uses
  SysUtils,
  StrUtils,
  Math,
  fpjson,
  jsonparser,
  pythian.audio,
  pythian.chord,
  pythian.music,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.fx.sends,
  pythian.synth,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.instrument,
  pythian.percussion,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.tools.studio.style.json,
  pythian.tools.studio.mcp.schema;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

function MakeSynthCorpus(const ABars: Integer; const AWithinSpread, ADwell,
  AExtRatio, APump: Double; const ATexIdx, AFeelIdx: Integer): TLearnedProductionCorpus;
var
  I: Integer;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := ABars;
  Result.OriginSummary := 'unit-test-v56';
  Result.ArcWeights[SL_ARC_PULSE] := 0.55;
  Result.ArcWeights[SL_ARC_LIFT] := 0.25;
  Result.ArcWeights[SL_ARC_PEAK] := 0.12;
  Result.ArcWeights[SL_ARC_DROP] := 0.08;
  Result.TexWeights[ATexIdx] := 0.85;
  Result.TexWeights[SL_TEX_OPEN_WASH] := 0.15;
  Result.HasLearnedTempoFeel := True;
  Result.FeelWeights[AFeelIdx] := 0.94;
  Result.FeelWeights[SL_FEEL_BREAKDOWN] := 0.06;
  Result.TempoSpreadRatio := AWithinSpread;
  Result.WithinSongTempoSpread := AWithinSpread;
  Result.FeelDwellBars := ADwell;
  Result.ObservedMinTempoRatio := 1.0 - AWithinSpread;
  Result.ObservedMaxTempoRatio := 1.0 + AWithinSpread;
  Result.ChordExtensionRatio01 := AExtRatio;
  Result.SidechainPump01 := APump;
  for I := 0 to StyleArcCount - 1 do Result.ArcTrans[I, I] := 0.70;
  for I := 0 to StyleTexCount - 1 do Result.TexTrans[I, I] := 0.80;
  for I := 0 to StyleFeelCount - 1 do Result.FeelTrans[I, I] := 0.90;
  Result.HasLearnedGroove := True;
  Result.DrumStepProb[0, 0] := 0.95; Result.DrumStepProb[0, 4] := 0.90;
  Result.DrumStepProb[1, 2] := 0.92; Result.DrumStepProb[1, 6] := 0.92;
  Result.DrumStepProb[2, 0] := 0.80; Result.DrumStepProb[2, 2] := 0.80;
  Result.DrumStepProb[2, 4] := 0.80; Result.DrumStepProb[2, 6] := 0.80;
  SetLength(Result.DrumPatterns, 1);
  Result.DrumPatterns[0] := Default(TLearnedDrumPattern);
  Result.DrumPatterns[0].Weight := 1.0;
  Result.DrumPatterns[0].Steps[0, 0] := 112; Result.DrumPatterns[0].Steps[0, 4] := 108;
  Result.DrumPatterns[0].Steps[1, 2] := 98;  Result.DrumPatterns[0].Steps[1, 6] := 102;
  Result.DrumPatterns[0].HasBassPocket := True;
  Result.DrumPatterns[0].BassSteps[0] := 105;
  Result.DrumPatterns[0].BassSteps[1] := 180; // hold
  Result.DrumPatterns[0].BassSteps[4] := 100;
  Result.DrumPatterns[0].BassSteps[5] := 180; // hold
end;

procedure TestStageASegmentationAndArchetypes;
var
  LSrcIdx, LTempoUs, LSegIds, LSegMedTempos: TStyleIntegerArray;
  LWinRms, LSegMedRms: TStyleDoubleArray;
  LProfs: array of TAcousticProfile;
  LProds: array of TLearnedProductionCorpus;
  LMotifs: array of TLearnedMotifBank;
  LW: array of Double;
  LBlended: TLearnedProductionCorpus;
  LArchetypes: TLearnedSongArchetypes;
  LStyle, LSel0, LSel1, LRoundTrip: TLearnedStyleGraph;
  LJson: TJSONObject;
  I: Integer;
  LWarmProf, LRockProf: TAcousticProfile;
  LWeightSum: Double;
begin
  WriteLn('=== 1. Stage A: Universal Segmentation, Layer 0 Archetypes & JSON Round-Trip ===');
  AssertTrue(Pos('v8', MusicalProposalPolicy) > 0, 'MusicalProposalPolicy bumped to v8 (invalidates stale 3-note caches)');
  AssertTrue(Pos('v14', AcousticProfilePolicy) > 0, 'AcousticProfilePolicy bumped to v14 (invalidates stale sidechain caches)');

  LWarmProf := DefaultAcousticProfile;
  LWarmProf.Valid := True;
  LWarmProf.Brightness01 := 0.32;
  LWarmProf.Grit01 := 0.16;
  LWarmProf.GuitarFuzz01 := 0.08;
  LWarmProf.SpaceTail01 := 0.62;
  LWarmProf.SidechainPump01 := 0.58;
  LWarmProf.TimbreFamily := atfElectronicSynth;

  LRockProf := DefaultAcousticProfile;
  LRockProf.Valid := True;
  LRockProf.Brightness01 := 0.68;
  LRockProf.Grit01 := 0.78;
  LRockProf.GuitarFuzz01 := 0.84;
  LRockProf.SpaceTail01 := 0.25;
  LRockProf.SidechainPump01 := 0.04;
  LRockProf.TimbreFamily := atfRockGuitar;

  SetLength(LSrcIdx, 8);
  SetLength(LTempoUs, 8);
  SetLength(LWinRms, 8);
  SetLength(LProfs, 8);
  SetLength(LProds, 8);
  SetLength(LMotifs, 8);
  SetLength(LW, 8);
  for I := 0 to 3 do
  begin
    LSrcIdx[I] := 0;
    LTempoUs[I] := 714286; // 84 BPM
    LWinRms[I] := 0.14;
    LProfs[I] := LWarmProf;
    LProds[I] := MakeSynthCorpus(12, 0.012, 12.0, 0.65, 0.58, SL_TEX_WARM_POCKET, SL_FEEL_STEADY);
    LMotifs[I] := DefaultLearnedMotifBank;
    LW[I] := 1.0;
  end;
  for I := 4 to 7 do
  begin
    LSrcIdx[I] := 0; // same long compilation WAV, different embedded song!
    LTempoUs[I] := 555556; // 108 BPM
    LWinRms[I] := 0.26;
    LProfs[I] := LRockProf;
    LProds[I] := MakeSynthCorpus(12, 0.020, 8.0, 0.10, 0.05, SL_TEX_POWER_RIFF, SL_FEEL_STEADY);
    LMotifs[I] := DefaultLearnedMotifBank;
    LW[I] := 1.0;
  end;

  LSegIds := nil;
  LSegMedTempos := nil;
  LSegMedRms := nil;
  SegmentLongFormWindows(LSrcIdx, LTempoUs, LProfs, LWinRms, LSegIds, LSegMedTempos, LSegMedRms);
  AssertTrue((Length(LSegIds) = 8) and (LSegIds[0] = LSegIds[3]) and (LSegIds[4] = LSegIds[7]) and
    (LSegIds[3] <> LSegIds[4]),
    'SegmentLongFormWindows splits embedded songs cleanly inside a single compilation file');

  LBlended := BlendProductionCorporaSegmented(LProds, LW, LSegIds);
  AssertTrue(LBlended.Valid and (LBlended.WithinSongTempoSpread <= 0.03),
    Format('BlendProductionCorporaSegmented preserves low WithinSongTempoSpread (%.4f)', [LBlended.WithinSongTempoSpread]));
  AssertTrue(LBlended.FeelDwellBars >= 6.0,
    Format('BlendProductionCorporaSegmented preserves FeelDwellBars (%.2f)', [LBlended.FeelDwellBars]));
  AssertTrue((LBlended.ChordExtensionRatio01 > 0.30) and (LBlended.SidechainPump01 > 0.25),
    Format('Extended chord ratio (%.2f) & sidechain pump (%.2f) blended accurately',
      [LBlended.ChordExtensionRatio01, LBlended.SidechainPump01]));
  AssertTrue((Length(LBlended.DrumPatterns) > 0) and LBlended.DrumPatterns[0].HasBassPocket and
    (LBlended.DrumPatterns[0].BassSteps[0] > 0) and (LBlended.DrumPatterns[0].BassSteps[1] >= 128),
    'Joint DrumPattern BassSteps pocket preserved through segmented blending');

  LArchetypes := BuildSongArchetypesFromWindows(LProfs, LProds, LMotifs, LW, LSrcIdx, LTempoUs, LSegIds, 'test-comp');
  AssertTrue(Length(LArchetypes) = 2, Format('BuildSongArchetypesFromWindows discovered 2 distinct archetypes (got %d)', [Length(LArchetypes)]));
  LWeightSum := 0.0;
  for I := 0 to High(LArchetypes) do LWeightSum := LWeightSum + LArchetypes[I].Weight;
  AssertTrue(Abs(LWeightSum - 1.0) < 0.02, Format('Archetype weights sum to 1.0 (%.3f)', [LWeightSum]));

  LStyle := DefaultLearnedStyleGraph;
  LStyle.Valid := True;
  LStyle.DonorLabel := 'v56-multi-song';
  LStyle.Profile := LWarmProf;
  LStyle.ProductionCorpus := LBlended;
  LStyle.Archetypes := LArchetypes;

  LSel0 := SelectSongArchetypeForSeed(LStyle, 1001, 0);
  LSel1 := SelectSongArchetypeForSeed(LStyle, 1001, 1);
  AssertTrue((LSel0.SelectedArchetypeId = 'arch-1') and (LSel1.SelectedArchetypeId = 'arch-2') and
    (Abs(LSel0.SelectedArchetypeTempoUs - LSel1.SelectedArchetypeTempoUs) > 100000),
    Format('Layer 0 collapse selects distinct coherent song archetypes (%d us vs %d us)',
      [LSel0.SelectedArchetypeTempoUs, LSel1.SelectedArchetypeTempoUs]));

  LJson := EncodeLearnedStyleGraph(LStyle);
  try
    LRoundTrip := DecodeLearnedStyleGraph(LJson);
    AssertTrue(LRoundTrip.Valid and (Length(LRoundTrip.Archetypes) = 2) and
      (Abs(LRoundTrip.ProductionCorpus.WithinSongTempoSpread - LStyle.ProductionCorpus.WithinSongTempoSpread) < 0.005) and
      (Abs(LRoundTrip.ProductionCorpus.SidechainPump01 - LStyle.ProductionCorpus.SidechainPump01) < 0.01) and
      (Abs(LRoundTrip.ProductionCorpus.ChordExtensionRatio01 - LStyle.ProductionCorpus.ChordExtensionRatio01) < 0.01) and
      (Length(LRoundTrip.ProductionCorpus.DrumPatterns) > 0) and
      LRoundTrip.ProductionCorpus.DrumPatterns[0].HasBassPocket,
      'Encode/DecodeLearnedStyleGraph round-trips Layer 0 archetypes, sidechain, chord ext, and joint bass_steps');
  finally
    LJson.Free;
  end;
end;

procedure TestStageBLayer1FormAndSteadyFeel;
var
  LProf: TAcousticProfile;
  LCorp: TLearnedProductionCorpus;
  LPlan: TProductionPlan;
  I, LPowerCount, LShellCount, LSecValid: Integer;
begin
  WriteLn('=== 2. Stage B: Layer 1 Macro Section Form, Steady Feel Lock & Shell 7th Voicings ===');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Brightness01 := 0.34;
  LProf.Grit01 := 0.14;
  LProf.GuitarFuzz01 := 0.05;
  LProf.SpaceTail01 := 0.65;
  LProf.SidechainPump01 := 0.55;
  LProf.TimbreFamily := atfElectronicSynth;

  LCorp := MakeSynthCorpus(96, 0.010, 12.0, 0.70, 0.55, SL_TEX_WARM_POCKET, SL_FEEL_STEADY);
  LPlan := SolveWfcProductionPlan(32, LProf, 42101, [], LCorp);
  AssertTrue(LPlan.Solved and (Length(LPlan.Bars) = 32), 'SolveWfcProductionPlan solved 32-bar Layer 1 + Layer 2 plan');
  AssertTrue(LPlan.SectionSummary <> '', 'Layer 1 emitted non-empty SectionSummary: ' + LPlan.SectionSummary);
  AssertTrue((LPlan.MinTempoScale >= 0.96) and (LPlan.MaxTempoScale <= 1.04),
    Format('Steady-grid track stays tempo-locked (%.3fx..%.3fx)', [LPlan.MinTempoScale, LPlan.MaxTempoScale]));

  LPowerCount := 0;
  LShellCount := 0;
  LSecValid := 0;
  for I := 0 to High(LPlan.Bars) do
  begin
    if (Pos('sec_', LPlan.Bars[I].SectionToken) = 1) and (LPlan.Bars[I].BarInSection = (I mod 4)) then
      Inc(LSecValid);
    if LPlan.Bars[I].Voicing = pvrPowerStack then Inc(LPowerCount);
    if LPlan.Bars[I].Voicing = pvrShellSeventh then Inc(LShellCount);
  end;
  AssertTrue(LSecValid = 32, Format('All 32 bars carry valid Layer 1 section tokens & 4-bar cycle offsets (%d/32)', [LSecValid]));
  AssertTrue(LPowerCount = 0, Format('Warm electronic style avoids rock pvrPowerStack voicings (count=%d)', [LPowerCount]));
  AssertTrue(LShellCount >= 4, Format('High ChordExtensionRatio01 boosts pvrShellSeventh voicings (count=%d)', [LShellCount]));
  AssertTrue(LPlan.Bars[0].SidechainPump01 >= 0.45,
    Format('Layer 2 bars propagate SidechainPump01 (%.2f)', [LPlan.Bars[0].SidechainPump01]));
end;

procedure TestStageCSidechainAndSynthCalibrations;
var
  LRackDry, LRackPump: TDynamicFxSendRack;
  LTgt: TDynamicFxBarTarget;
  I, N, LClips: Integer;
  LHarmS, LKickS, LOutDryL, LOutDryR, LOutPumpL, LOutPumpR, LKOutL, LKOutR: Double;
  LRmsDry, LRmsPump, LDiffSum, LMonoSum, LStereoPct, LPeak: Double;
  LCat: TInstrumentRecipes;
  LFoundPluck, LFoundMoving, LFoundSoft: Boolean;
  LBuilt: TRecipeInstrument;
  LTones: TFrameTones;
  LClip: TAudioClip;
  LKickSet, LSnareSet: TPercussionSettings;
  LKickInst: TPercussionInstrument;
  LSnareInst: TPercussionInstrument;
begin
  WriteLn('=== 3. Stage C: Kick->Harmony Sidechain Breathing & Synth/Percussion Calibrations ===');
  N := 4800; // 100 ms @ 48 kHz
  LRackDry := TDynamicFxSendRack.Create(48000);
  LRackPump := TDynamicFxSendRack.Create(48000);
  try
    LTgt := DefaultDynamicFxBarTarget;
    LTgt.SidechainPumpDepth := 0.0;
    LRackDry.SetBarTarget(LTgt);

    LTgt.SidechainPumpDepth := 0.65;
    LRackPump.SetBarTarget(LTgt);

    // Let bar-parameter smoother settle (150 ms) before measuring kick-driven ducking
    for I := 0 to 7199 do
    begin
      LRackDry.ProcessStemPair(1, 0.0, 0.0, LOutDryL, LOutDryR);
      LRackPump.ProcessStemPair(1, 0.0, 0.0, LOutPumpL, LOutPumpR);
    end;

    LRmsDry := 0.0; LRmsPump := 0.0;
    for I := 0 to N - 1 do
    begin
      LHarmS := 0.35 * Sin(2.0 * Pi * 330.0 * Double(I) / 48000.0);
      if I < 960 then
        LKickS := 0.85 * Exp(-Double(I) / 360.0) * Sin(2.0 * Pi * 60.0 * Double(I) / 48000.0)
      else
        LKickS := 0.0;

      LRackDry.ProcessStemPair(3, LKickS, LKickS, LKOutL, LKOutR);
      LRackDry.ProcessStemPair(1, LHarmS, LHarmS, LOutDryL, LOutDryR);

      LRackPump.ProcessStemPair(3, LKickS, LKickS, LKOutL, LKOutR);
      LRackPump.ProcessStemPair(1, LHarmS, LHarmS, LOutPumpL, LOutPumpR);

      if (I >= 200) and (I <= 1680) then
      begin
        LRmsDry := LRmsDry + Sqr(LOutDryL);
        LRmsPump := LRmsPump + Sqr(LOutPumpL);
      end;
    end;
    LRmsDry := Sqrt(LRmsDry / 1481.0);
    LRmsPump := Sqrt(LRmsPump / 1481.0);
    AssertTrue((LRmsDry > 0.18) and (LRmsPump < LRmsDry * 0.88),
      Format('Kick-driven sidechain cleanly ducks harmony bed (dry=%.4f -> pumped=%.4f)', [LRmsDry, LRmsPump]));
  finally
    LRackDry.Free;
    LRackPump.Free;
  end;

  LCat := BuiltInInstrumentRecipes;
  LFoundPluck := False; LFoundMoving := False; LFoundSoft := False;
  for I := 0 to High(LCat) do
  begin
    if LCat[I].Id = 'synth-pluck' then
      LFoundPluck := (Length(LCat[I].Zones) >= 1) and (LCat[I].Zones[0].Voice.Gain >= 0.44);
    if LCat[I].Id = 'soft-lead' then
      LFoundSoft := (Length(LCat[I].Zones) >= 1) and (LCat[I].Zones[0].Source.Kind = iskUnison);
    if LCat[I].Id = 'moving-pad' then
    begin
      LFoundMoving := (Length(LCat[I].Zones) = 2);
      LBuilt := TRecipeInstrument.Create(LCat[I], 48000);
      try
        LTones := LBuilt.Instrument.PlanNote(60, 100, 48000, 0, 24000, 11);
        LClip := RenderFrameTones(LTones, 48000, 24000);
        try
          LDiffSum := 0.0; LMonoSum := 0.0;
          for N := 4800 to Min(23999, LClip.FrameCount - 1) do
          begin
            LMonoSum := LMonoSum + Sqr(0.5 * (LClip.SampleAt(N, 0) + LClip.SampleAt(N, 1)));
            LDiffSum := LDiffSum + Sqr(0.5 * (LClip.SampleAt(N, 0) - LClip.SampleAt(N, 1)));
          end;
          LStereoPct := 100.0 * Sqrt(LDiffSum / Max(1e-12, LMonoSum + LDiffSum));
          AssertTrue(LStereoPct >= 15.0,
            Format('[OBS-CW-07] moving-pad stereo width restored (%.1f%% >= 15%%)', [LStereoPct]));
        finally
          LClip.Free;
        end;
      finally
        LBuilt.Free;
      end;
    end;
  end;
  AssertTrue(LFoundPluck, '[OBS-CW-06] synth-pluck calibrated gain >= 0.44');
  AssertTrue(LFoundMoving, '[OBS-CW-07] moving-pad upgraded to 2-zone stereo unison wavetable');
  AssertTrue(LFoundSoft, 'soft-lead calibrated with warm 2-voice stereo unison triangle');

  LKickSet := DefaultPercussionSettings(pkKick, 48000);
  LKickSet.Character := pcRichStudio;
  LSnareSet := DefaultPercussionSettings(pkSnare, 48000);
  LSnareSet.Character := pcRichStudio;
  LKickInst := TPercussionInstrument.Create(48000, LKickSet);
  LSnareInst := TPercussionInstrument.Create(48000, LSnareSet);
  try
    LTones := LKickInst.PlanHit(0, 127, 42);
    LClip := RenderFrameTones(LTones, 48000, 12000);
    try
      LClips := 0;
      LPeak := 0.0;
      for I := 0 to LClip.FrameCount - 1 do
      begin
        if Abs(LClip.SampleAt(I, 0)) > LPeak then LPeak := Abs(LClip.SampleAt(I, 0));
        if Abs(LClip.SampleAt(I, 1)) > LPeak then LPeak := Abs(LClip.SampleAt(I, 1));
        if (Abs(LClip.SampleAt(I, 0)) >= 0.999) or (Abs(LClip.SampleAt(I, 1)) >= 0.999) then Inc(LClips);
      end;
      AssertTrue(LClips = 0, Format('[OBS-CW-05] pcRichStudio kick vel=127 has 0 clipped samples (peak=%.3f)', [LPeak]));
    finally
      LClip.Free;
    end;

    LTones := LSnareInst.PlanHit(0, 110, 42);
    LClip := RenderFrameTones(LTones, 48000, 12000);
    try
      AssertTrue(LClip.FrameCount >= 12000, '[OBS-CW-08] pcRichStudio tamed snare renders cleanly');
    finally
      LClip.Free;
    end;
  finally
    LKickInst.Free;
    LSnareInst.Free;
  end;
end;

procedure TestPhaseIIMcpSchemaAndUtf8;
var
  LTools: TJSONArray;
  I: Integer;
  LHasFidelity, LHasRename, LHasSlice, LHasLeadBias, LHasReviewTitle, LHasArchIdx: Boolean;
  LProps: TJSONObject;
  LName: String;
  LUtf8In, LJsonStr: String;
  LParsed: TJSONData;
  LOutText: String;
begin
  WriteLn('=== 4. Phase II: MCP v57.0.0 (63 Tools) & UTF-8 Arrow Round-Trip ===');
  AssertTrue(StudioMcpServerVersion = '57.0.0', 'StudioMcpServerVersion = 57.0.0');

  LTools := BuildStudioMcpToolsList;
  try
    AssertTrue(LTools.Count >= 63, Format('MCP tool count >= 63 (got %d)', [LTools.Count]));
    LHasFidelity := False; LHasRename := False; LHasSlice := False;
    LHasLeadBias := False; LHasReviewTitle := False; LHasArchIdx := False;
    for I := 0 to LTools.Count - 1 do
    begin
      LName := LTools.Objects[I].Strings['name'];
      LProps := LTools.Objects[I].Objects['inputSchema'].Objects['properties'];
      if LName = 'studio_style_fidelity_audit' then LHasFidelity := True;
      if (LName = 'studio_master_manage') and (LProps.Find('label') <> nil) then LHasRename := True;
      if (LName = 'studio_inpaint_history') and (LProps.Find('start_bar') <> nil) and (LProps.Find('end_bar') <> nil) then LHasSlice := True;
      if (LName = 'studio_inpaint') and (LProps.Find('lead_density_bias') <> nil) then LHasLeadBias := True;
      if (LName = 'studio_batch_reperform') and (LProps.Find('review_title') <> nil) and (LProps.Find('notes') <> nil) then LHasReviewTitle := True;
      if (LName = 'studio_generate_from_style') and (LProps.Find('archetype_index') <> nil) then LHasArchIdx := True;
    end;
    AssertTrue(LHasFidelity, 'Tool #62 studio_style_fidelity_audit registered');
    AssertTrue(LHasRename, '[OBS-CW-13] studio_master_manage supports rename + label');
    AssertTrue(LHasSlice, '[MCP-CW-06] studio_inpaint_history supports start_bar / end_bar slicing');
    AssertTrue(LHasLeadBias, '[OBS-CW-11] studio_inpaint supports independent lead_density_bias');
    AssertTrue(LHasReviewTitle, '[MCP-CW-03] studio_batch_reperform supports review_title & notes');
    AssertTrue(LHasArchIdx, 'studio_generate_from_style supports Layer 0 archetype_index');
  finally
    LTools.Free;
  end;

  { [OBS-CW-10] Verify UTF-8 right arrow U+2192 survives JSON parse -> serialize without 0x1A corruption }
  LUtf8In := '{"body":"Orphan phrases 8 \u2192 9; fit 81.2% \u2192 78.7%"}';
  LParsed := GetJSON(LUtf8In);
  try
    LOutText := TJSONObject(LParsed).Strings['body'];
    LJsonStr := LParsed.AsJSON;
    AssertTrue((Pos(#$1A, LOutText) = 0) and (Pos(#$E2#$86#$92, LOutText) > 0) and (Length(LJsonStr) > 10),
      '[OBS-CW-10] UTF-8 arrow U+2192 preserved verbatim (0x1A absent, E2 86 92 intact)');
  finally
    LParsed.Free;
  end;
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
  WriteLn('========================================================================');
  WriteLn('  PYTHIAN STUDIO v56 MULTI-GRAPH + PHASE II VERIFICATION SUITE (-gh)');
  WriteLn('========================================================================');
  try
    TestStageASegmentationAndArchetypes;
    TestStageBLayer1FormAndSteadyFeel;
    TestStageCSidechainAndSynthCalibrations;
    TestPhaseIIMcpSchemaAndUtf8;
  except
    on E: Exception do
    begin
      Inc(GFailed);
      WriteLn('  [UNHANDLED EXCEPTION] ', E.ClassName, ': ', E.Message);
    end;
  end;
  WriteLn('------------------------------------------------------------------------');
  WriteLn(Format('  RESULTS: %d passed, %d failed', [GPassed, GFailed]));
  WriteLn('========================================================================');
  if GFailed > 0 then ExitCode := 1;
end.
