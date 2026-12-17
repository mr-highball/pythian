{
  SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
  Copyright (c) 2026 Pythian Contributors

  FPC 3.2.2 checked regression tests for NS-3_joint-pocket_01:
  adjacent two-bar joint pocket capture, strict provenance & counterexample
  rejection, pooling/JSON round-trip/duplicate-ancestry protection, and
  primary WFC groove transition enforcement vs relaxation.
}
program pythian.tests.joint.pocket;

{$mode delphi}{$H+}

uses
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.chord,
  pythian.music.proposal,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.pocket.bridge,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.tools.studio.style.json,
  pythian.tools.studio.groove.trace;

const
  CSourceA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  CSourceB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  CSampleRate = 48000;
  CCellFrames = 24000; // 0.5 s per 8th cell -> 192000 frames (4 s) per bar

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

function MakeAcousticProfile(const ADrums: Boolean): TAcousticProfile;
begin
  Result := DefaultAcousticProfile;
  Result.Valid := True;
  Result.TimbreFamily := atfElectronicSynth;
  Result.Brightness01 := 0.28;
  Result.SubWeight01 := 0.58;
  Result.Grit01 := 0.14;
  Result.Punch01 := 0.50;
  Result.SpaceTail01 := 0.45;
  Result.AttackSoftness01 := 0.45;
  Result.Pluckiness01 := 0.25;
  if ADrums then
    Result.DrumPresence01 := 0.65
  else
    Result.DrumPresence01 := 0.05;
end;

function MakeTone(const APitch, AVel: Integer): TChordTone;
begin
  Result := Default(TChordTone);
  Result.Pitch := APitch;
  Result.Velocity := AVel;
end;

function MakeAlternatingGrid(const ASourceId: String; const AStartFrame: Int64;
  const ABars: Integer; const ACycleLen: Integer = 2): TProposedMusicalGrid;
var
  LCells, B, S, C, LKind: Integer;
  LFrame: TChordFrame;
begin
  Result := Default(TProposedMusicalGrid);
  LCells := ABars * 8;
  Result.SourceId := ASourceId;
  Result.SourceOffset := AStartFrame;
  Result.SourceFrames := Int64(LCells) * CCellFrames;
  Result.SampleRate := CSampleRate;
  Result.TempoMicroseconds := 1000000;
  Result.Policy := MusicalProposalPolicy;
  SetLength(Result.Frames, LCells);
  SetLength(Result.Drums, LCells);
  SetLength(Result.Known, LCells);
  SetLength(Result.PitchOrigins, LCells);
  SetLength(Result.CellOffsets, LCells + 1);
  SetLength(Result.ChordAttacks, LCells);
  SetLength(Result.LowBandLevels, LCells);

  for C := 0 to LCells do
    Result.CellOffsets[C] := Int64(C) * CCellFrames;

  for B := 0 to ABars - 1 do
  begin
    LKind := B mod ACycleLen;
    for S := 0 to 7 do
    begin
      C := B * 8 + S;
      Result.Known[C] := True;
      Result.PitchOrigins[C] := mppPeriodic;
      SetLength(LFrame, 3);

      // Bass: distinct rhythm per cycle kind
      LFrame[0].Action := caHold;
      SetLength(LFrame[0].Tones, 1);
      if LKind = 0 then
      begin
        LFrame[0].Tones[0] := MakeTone(36, 100);
        if (S = 0) or (S = 3) or (S = 4) then LFrame[0].Action := caAttack;
        Result.LowBandLevels[C] := 450000;
      end
      else if LKind = 1 then
      begin
        LFrame[0].Tones[0] := MakeTone(41, 90);
        if (S = 0) or (S = 6) then LFrame[0].Action := caAttack;
        Result.LowBandLevels[C] := 350000;
      end
      else
      begin
        LFrame[0].Tones[0] := MakeTone(43, 108);
        if (S = 0) or (S = 2) or (S = 5) then LFrame[0].Action := caAttack;
        Result.LowBandLevels[C] := 500000;
      end;

      // Harmony: chord changes across cycle kinds -> ChordMoved = True
      SetLength(LFrame[1].Tones, 3);
      if LKind = 0 then
      begin
        LFrame[1].Tones[0] := MakeTone(48, 92);
        LFrame[1].Tones[1] := MakeTone(52, 88);
        LFrame[1].Tones[2] := MakeTone(55, 84);
        if S = 0 then LFrame[1].Action := caAttack else LFrame[1].Action := caHold;
      end
      else if LKind = 1 then
      begin
        LFrame[1].Tones[0] := MakeTone(53, 80);
        LFrame[1].Tones[1] := MakeTone(57, 76);
        LFrame[1].Tones[2] := MakeTone(60, 74);
        if (S = 0) or (S = 4) then LFrame[1].Action := caAttack else LFrame[1].Action := caHold;
      end
      else
      begin
        LFrame[1].Tones[0] := MakeTone(55, 96);
        LFrame[1].Tones[1] := MakeTone(59, 92);
        LFrame[1].Tones[2] := MakeTone(62, 90);
        if (S = 0) or (S = 2) or (S = 6) then LFrame[1].Action := caAttack else LFrame[1].Action := caHold;
      end;
      if LFrame[1].Action = caAttack then
        Result.ChordAttacks[C].Level := 400000;

      // Lead: distinct activity per cycle kind
      if (LKind = 0) and (S in [0, 2, 4, 6]) then
      begin
        LFrame[2].Action := caAttack;
        SetLength(LFrame[2].Tones, 1);
        LFrame[2].Tones[0] := MakeTone(72, 96);
      end
      else if (LKind = 1) and (S = 4) then
      begin
        LFrame[2].Action := caAttack;
        SetLength(LFrame[2].Tones, 1);
        LFrame[2].Tones[0] := MakeTone(69, 82);
      end
      else if (LKind = 2) and (S in [1, 5]) then
      begin
        LFrame[2].Action := caAttack;
        SetLength(LFrame[2].Tones, 1);
        LFrame[2].Tones[0] := MakeTone(74, 98);
      end
      else
      begin
        LFrame[2].Action := caRest;
        LFrame[2].Tones := nil;
      end;

      Result.Frames[C] := LFrame;

      // Drums: distinct 1-bar grooves per cycle kind
      Result.Drums[C][0] := 0;
      Result.Drums[C][1] := 0;
      Result.Drums[C][2] := 0;
      if LKind = 0 then
      begin
        if (S = 0) or (S = 4) then Result.Drums[C][0] := 112;
        if (S = 2) or (S = 6) then Result.Drums[C][1] := 104;
        if (S in [0, 2, 6]) then Result.Drums[C][2] := 74;
      end
      else if LKind = 1 then
      begin
        if (S = 0) or (S = 6) then Result.Drums[C][0] := 98;
        if (S = 4) then Result.Drums[C][1] := 96;
        if (S in [1, 3, 5, 7]) then Result.Drums[C][2] := 64;
      end
      else
      begin
        if (S = 0) or (S = 3) or (S = 5) then Result.Drums[C][0] := 106;
        if (S = 2) or (S = 6) then Result.Drums[C][1] := 102;
        if (S in [0, 4]) then Result.Drums[C][2] := 72;
      end;
    end;
  end;
end;

function MakeSimpleBarPattern(const ASourceId: String;
  const AFirstFrame, AEndFrame: Int64; const AKickStep, ASnareStep: Integer;
  const AKnownKit: Boolean = True): TLearnedDrumPattern;
begin
  Result := Default(TLearnedDrumPattern);
  Result.Example.SourceId := ASourceId;
  Result.Example.SampleRate := CSampleRate;
  Result.Example.FirstFrame := AFirstFrame;
  Result.Example.EndFrame := AEndFrame;
  Result.KitUnknown := not AKnownKit;
  Result.HasBassPocket := True;
  Result.BassSteps[0] := 96;
  Result.ChordSteps[0] := 90;
  Result.Energy01 := 0.60;
  Result.Weight := 1.0;
  if AKnownKit then
  begin
    if AKickStep in [0..7] then
    begin
      Result.Steps[0, AKickStep] := 110;
      Inc(Result.HitCount);
    end;
    if ASnareStep in [0..7] then
    begin
      Result.Steps[1, ASnareStep] := 100;
      Inc(Result.HitCount);
    end;
  end;
end;

procedure TestPreMergeCaptureAndCoordinates;
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus: TLearnedProductionCorpus;
  I: Integer;
  LAllValid, LHasChordMove, LHasLeadContrast, LHasEnergyContrast: Boolean;
begin
  WriteLn('Test 1: Pre-merge two-bar pocket capture and exact coordinates...');
  LProf := MakeAcousticProfile(True);
  LGrid := MakeAlternatingGrid(CSourceA, 96000, 8, 2);
  LCorpus := LearnProductionCorpusFromGrid(LGrid, LProf, 'synth-alt-ab');

  Check(LCorpus.Valid, 'corpus valid');
  Check(Length(LCorpus.DrumPatterns) = 2, 'alternating grid mines 2 distinct core drum patterns');
  Check(LCorpus.HasTwoBarPockets, 'HasTwoBarPockets true');
  Check(Length(LCorpus.TwoBarPockets) = 7, '8 contiguous bars produce 7 adjacent two-bar pockets');
  Check(LCorpus.HasGrooveTrans, 'HasGrooveTrans true');

  LAllValid := True;
  LHasChordMove := False;
  LHasLeadContrast := False;
  LHasEnergyContrast := False;
  for I := 0 to High(LCorpus.TwoBarPockets) do
  begin
    if not ValidLearnedTwoBarPocket(LCorpus.TwoBarPockets[I]) then
      LAllValid := False;
    if LCorpus.TwoBarPockets[I].SourceId <> CSourceA then
      LAllValid := False;
    if (LCorpus.TwoBarPockets[I].EndFrame - LCorpus.TwoBarPockets[I].SplitFrame) <> Int64(8) * CCellFrames then
      LAllValid := False;
    if LCorpus.TwoBarPockets[I].ChordMovementKnown and LCorpus.TwoBarPockets[I].ChordMoved then
      LHasChordMove := True;
    if LCorpus.TwoBarPockets[I].LeadActiveA <> LCorpus.TwoBarPockets[I].LeadActiveB then
      LHasLeadContrast := True;
    if Abs(LCorpus.TwoBarPockets[I].EnergyDelta) > 0.01 then
      LHasEnergyContrast := True;
  end;
  Check(LAllValid, 'every captured pocket has valid contiguous recording coordinates');
  Check(LHasChordMove, 'chord movement captured across adjacent bars');
  Check(LHasLeadContrast, 'lead activity contrast captured across adjacent bars');
  Check(LHasEnergyContrast, 'dynamic energy delta captured across adjacent bars');
  Check((LCorpus.GrooveTrans[0, 1] > 0.99) and (LCorpus.GrooveTrans[1, 0] > 0.99),
    'strict A->B and B->A transition probabilities learned');
  Check((LCorpus.GrooveTrans[0, 0] < 1e-6) and (LCorpus.GrooveTrans[1, 1] < 1e-6),
    'unobserved A->A and B->B self-transitions stay strictly zero');
end;

procedure TestCounterexamplesAndDuplicateAncestry;
var
  LA, LB, LDiffSrc, LGap, LRev, LMissingSrc: TLearnedDrumPattern;
  LPocket: TLearnedTwoBarPocket;
  LGrid1, LGrid2, LGridDup: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LC1, LC2, LC1Dup, LBlended, LCrossBlended: TLearnedProductionCorpus;
  LOneBarA, LOneBarB: TProposedMusicalGrid;
  LC1BarA, LC1BarB: TLearnedProductionCorpus;
begin
  WriteLn('Test 2: Counterexamples (diff source, gap, reversed, cross-donor, duplicate ancestry)...');
  LA := MakeSimpleBarPattern(CSourceA, 0, 192000, 0, 2);
  LB := MakeSimpleBarPattern(CSourceA, 192000, 384000, 0, 4);
  LDiffSrc := MakeSimpleBarPattern(CSourceB, 192000, 384000, 0, 4);
  LGap := MakeSimpleBarPattern(CSourceA, 240000, 432000, 0, 4);
  LRev := MakeSimpleBarPattern(CSourceA, 0, 192000, 0, 4);
  LMissingSrc := MakeSimpleBarPattern('', 192000, 384000, 0, 4);

  Check(TryBuildTwoBarPocketFromPatterns(LA, LB, True, True, 4, 1, LPocket),
    'valid contiguous same-source pair accepted');
  Check(not TryBuildTwoBarPocketFromPatterns(LA, LDiffSrc, True, True, 4, 1, LPocket),
    'different SourceId rejected');
  Check(not TryBuildTwoBarPocketFromPatterns(LA, LGap, True, True, 4, 1, LPocket),
    'disjoint frame gap rejected');
  Check(not TryBuildTwoBarPocketFromPatterns(LB, LRev, True, True, 4, 1, LPocket),
    'reversed bar order rejected');
  Check(not TryBuildTwoBarPocketFromPatterns(LA, LMissingSrc, True, True, 4, 1, LPocket),
    'missing source coordinate rejected');

  // Cross-donor 1-bar windows must NEVER fabricate a seam pocket
  LProf := MakeAcousticProfile(True);
  LOneBarA := MakeAlternatingGrid(CSourceA, 0, 1, 2);
  LOneBarB := MakeAlternatingGrid(CSourceB, 192000, 1, 2);
  LC1BarA := LearnProductionCorpusFromGrid(LOneBarA, LProf, 'one-a');
  LC1BarB := LearnProductionCorpusFromGrid(LOneBarB, LProf, 'one-b');
  LCrossBlended := BlendProductionCorpora([LC1BarA, LC1BarB], [0.5, 0.5]);
  Check(not LCrossBlended.HasTwoBarPockets, 'cross-donor single bars never fabricate a pocket');
  Check(not LCrossBlended.HasGrooveTrans, 'cross-donor single bars have no groove transitions');

  // Duplicate ancestry: same recording span arriving through two parent corpora
  LGrid1 := MakeAlternatingGrid(CSourceA, 0, 4, 2);
  LGridDup := MakeAlternatingGrid(CSourceA, 0, 4, 2); // exact same span on CSourceA!
  LGrid2 := MakeAlternatingGrid(CSourceB, 0, 4, 2);   // distinct recording CSourceB
  LC1 := LearnProductionCorpusFromGrid(LGrid1, LProf, 'parent-1');
  LC1Dup := LearnProductionCorpusFromGrid(LGridDup, LProf, 'parent-1-dup');
  LC2 := LearnProductionCorpusFromGrid(LGrid2, LProf, 'parent-2');

  Check(Length(LC1.TwoBarPockets) = 3, '4-bar window produces 3 pockets');
  LBlended := BlendProductionCorpora([LC1, LC1Dup], [0.5, 0.5]);
  Check(Length(LBlended.TwoBarPockets) = 3,
    'duplicate ancestry deduplicates identical source spans (3, not 6)');
  LBlended := BlendProductionCorpora([LC1, LC2], [0.5, 0.5]);
  Check(Length(LBlended.TwoBarPockets) = 6,
    'distinct recordings preserve all 6 non-overlapping two-bar pockets');
end;

procedure TestJsonRoundTripAndValidation;
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus, LDecoded, LReblended: TLearnedProductionCorpus;
  LObj, LBadObj: TJSONObject;
  LPocketsArr: TJSONArray;
  LRaised: Boolean;
begin
  WriteLn('Test 3: JSON round-trip, coordinate preservation, and invalid JSON rejection...');
  LProf := MakeAcousticProfile(True);
  LGrid := MakeAlternatingGrid(CSourceA, 48000, 6, 2);
  LCorpus := LearnProductionCorpusFromGrid(LGrid, LProf, 'json-rt');

  LObj := EncodeLearnedProductionCorpus(LCorpus);
  try
    LDecoded := DecodeLearnedProductionCorpus(LObj);
    Check(LDecoded.HasTwoBarPockets, 'decoded HasTwoBarPockets true');
    Check(Length(LDecoded.TwoBarPockets) = Length(LCorpus.TwoBarPockets),
      'decoded pocket count matches original');
    Check(LDecoded.HasGrooveTrans, 'decoded HasGrooveTrans true');
    Check(LDecoded.TwoBarPockets[0].SourceId = CSourceA, 'decoded SourceId preserved');
    Check(LDecoded.TwoBarPockets[0].FirstFrame = LCorpus.TwoBarPockets[0].FirstFrame,
      'decoded FirstFrame preserved');
    Check(LDecoded.TwoBarPockets[0].SplitFrame = LCorpus.TwoBarPockets[0].SplitFrame,
      'decoded SplitFrame preserved');
    Check(LDecoded.TwoBarPockets[0].EndFrame = LCorpus.TwoBarPockets[0].EndFrame,
      'decoded EndFrame preserved');
    Check(LDecoded.TwoBarPockets[0].ChordMoved = LCorpus.TwoBarPockets[0].ChordMoved,
      'decoded ChordMoved preserved');
    Check((LDecoded.GrooveTrans[0, 1] > 0.99) and (LDecoded.GrooveTrans[1, 0] > 0.99),
      'decoded GrooveTrans preserved');

    // Reblending decoded corpus with itself must still block duplicate ancestry
    LReblended := BlendProductionCorpora([LDecoded, LDecoded], [0.5, 0.5]);
    Check(Length(LReblended.TwoBarPockets) = Length(LDecoded.TwoBarPockets),
      'reblend of saved style blocks duplicate ancestry');

    // Corrupt split_frame to inject a gap and confirm decoder rejects it
    LBadObj := TJSONObject(LObj.Clone);
    try
      LPocketsArr := LBadObj.Arrays['two_bar_pockets_v1'];
      LPocketsArr.Objects[0].Int64s['split_frame'] := LPocketsArr.Objects[0].Int64s['first_frame'] + 1000;
      LRaised := False;
      try
        DecodeLearnedProductionCorpus(LBadObj);
      except
        on E: EAudio do LRaised := True;
      end;
      Check(LRaised, 'decoder rejects corrupted split_frame / broken adjacency');
    finally
      LBadObj.Free;
    end;
  finally
    LObj.Free;
  end;
end;

procedure TestPrimaryWfcEnforcementVsDisabledAndRestDistinction;
var
  LGrid2, LGrid3: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LCorpus2, LCorpus2NoTrans, LCorpus3: TLearnedProductionCorpus;
  LPlanOn, LPlanOff, LPlan3, LPlanContra: TProductionPlan;
  LPins: TProductionBarPins;
  X, LCheckedPairs, LViolations, LOffSelfLoops, LSeed: Integer;
  LA, LB: Integer;
  LSilentPat, LUnknownPat: TLearnedDrumPattern;
  LPocketSilent, LPocketUnk: TLearnedTwoBarPocket;
begin
  WriteLn('Test 4: Primary WFC enforcement (2-bar alt, 3-bar asymmetric cycle, off vs on, contradiction)...');
  LProf := MakeAcousticProfile(True);

  // 4a. Alternating 2-bar A<->B pocket: enabled vs disabled on identical seed
  LGrid2 := MakeAlternatingGrid(CSourceA, 0, 8, 2);
  LCorpus2 := LearnProductionCorpusFromGrid(LGrid2, LProf, 'wfc-alt2');
  LCorpus2NoTrans := CopyLearnedProductionCorpus(LCorpus2);
  LCorpus2NoTrans.HasGrooveTrans := False;

  LPlanOn := SolveWfcProductionPlan(16, LProf, 2026, nil, LCorpus2);
  Check(LPlanOn.Solved, '2-bar alternating WFC plan solves');
  Check(LPlanOn.UsedGrooveTransitions, '2-bar plan used groove transitions strictly');
  Check(not LPlanOn.GrooveTransRelaxed, '2-bar plan did not relax transitions');

  LCheckedPairs := 0;
  LViolations := 0;
  for X := 0 to LPlanOn.BarCount - 2 do
  begin
    LA := LPlanOn.Bars[X].GroovePatternIndex;
    LB := LPlanOn.Bars[X + 1].GroovePatternIndex;
    if (LA >= 0) and (LB >= 0) then
    begin
      Inc(LCheckedPairs);
      if LCorpus2.GrooveTrans[LA, LB] <= 1e-6 then
        Inc(LViolations);
    end;
  end;
  Check(LCheckedPairs >= 10, 'at least 10 active adjacent core bar pairs evaluated');
  Check(LViolations = 0, 'zero unobserved adjacent transitions when HasGrooveTrans enabled');

  // Verify disabling HasGrooveTrans on the same corpus allows self-loops across seeds
  LOffSelfLoops := 0;
  for LSeed := 2020 to 2025 do
  begin
    LPlanOff := SolveWfcProductionPlan(16, LProf, Cardinal(LSeed), nil, LCorpus2NoTrans);
    for X := 0 to LPlanOff.BarCount - 2 do
      if (LPlanOff.Bars[X].GroovePatternIndex >= 0) and
         (LPlanOff.Bars[X].GroovePatternIndex = LPlanOff.Bars[X + 1].GroovePatternIndex) then
        Inc(LOffSelfLoops);
  end;
  Check(not LPlanOff.UsedGrooveTransitions, 'disabled corpus reports UsedGrooveTransitions=False');
  Check(LOffSelfLoops > 0, 'disabling GrooveTrans permits unobserved self-loops (proving WFC constraint effect)');

  // 4b. Asymmetric 3-bar cycle (0 -> 1 -> 2 -> 0) proves gdWest/gdEast directionality is exact!
  LGrid3 := MakeAlternatingGrid(CSourceB, 0, 9, 3);
  LCorpus3 := LearnProductionCorpusFromGrid(LGrid3, LProf, 'wfc-cyc3');
  Check(Length(LCorpus3.DrumPatterns) = 3, '3-bar cycle mines 3 distinct core patterns');
  Check(LCorpus3.HasGrooveTrans, '3-bar cycle has GrooveTrans');
  LPlan3 := SolveWfcProductionPlan(12, LProf, 2026, nil, LCorpus3);
  Check(LPlan3.Solved and LPlan3.UsedGrooveTransitions and (not LPlan3.GrooveTransRelaxed),
    'asymmetric 3-bar cycle solves strictly with GrooveTrans');
  LCheckedPairs := 0;
  LViolations := 0;
  for X := 0 to LPlan3.BarCount - 2 do
  begin
    LA := LPlan3.Bars[X].GroovePatternIndex;
    LB := LPlan3.Bars[X + 1].GroovePatternIndex;
    if (LA >= 0) and (LB >= 0) then
    begin
      Inc(LCheckedPairs);
      if LCorpus3.GrooveTrans[LA, LB] <= 1e-6 then
        Inc(LViolations);
    end;
  end;
  Check(LCheckedPairs >= 6, 'asymmetric 3-bar cycle checked >= 6 adjacent pairs');
  Check(LViolations = 0, 'asymmetric 3-bar cycle obeys exact directed order (0 violations -> gdWest/gdEast exact)');

  // 4c. Contradictory pin: force Bar 2 = gp_core_0 and Bar 3 = gp_core_0 when 0->0 is unobserved
  SetLength(LPins, 2);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 2;
  LPins[0].GroovePatternToken := 'gp_core_0';
  LPins[1] := Default(TProductionBarPin);
  LPins[1].BarIndex := 3;
  LPins[1].GroovePatternToken := 'gp_core_0';
  LPlanContra := SolveWfcProductionPlan(8, LProf, 2026, LPins, LCorpus2);
  Check(LPlanContra.Solved, 'contradictory pin still produces solved fallback plan');
  Check(LPlanContra.GrooveTransRelaxed and (not LPlanContra.UsedGrooveTransitions),
    'contradictory pin honestly reports GrooveTransRelaxed=True');
  Check((LPlanContra.Bars[2].GroovePatternToken = 'gp_core_0') and
        (LPlanContra.Bars[3].GroovePatternToken = 'gp_core_0'),
    'explicit operator pins honored on contradiction fallback');

  // 4d. Measured silence vs unavailable observation preserved separately in two-bar pockets
  LSilentPat := MakeSimpleBarPattern(CSourceA, 0, 192000, -1, -1, True);
  LSilentPat.SilentSteps := 255;
  LSilentPat.HasBassPocket := False;
  LSilentPat.BassSteps[0] := 0;
  LSilentPat.ChordSteps[0] := 0;
  LUnknownPat := MakeSimpleBarPattern(CSourceA, 192000, 384000, -1, -1, False);
  LUnknownPat.UnknownSteps := 255;
  LUnknownPat.HasBassPocket := False;
  LUnknownPat.BassSteps[0] := 0;
  LUnknownPat.ChordSteps[0] := 0;
  Check(TryBuildTwoBarPocketFromPatterns(LSilentPat, LUnknownPat, False, False, 0, 0, LPocketSilent),
    'measured-silent -> kit-unknown pocket accepted with distinct epistemic masks');
  Check((LPocketSilent.BarA.SilentSteps = 255) and (not LPocketSilent.BarA.KitUnknown) and
        (LPocketSilent.BarB.KitUnknown) and (LPocketSilent.BarB.UnknownSteps = 255) and
        (not LPocketSilent.ChordMovementKnown),
    'measured silence vs unavailable observation remain strictly distinct in pocket');
  // Confirm they never falsely match each other via DrumPatternSimilarity
  Check(DrumPatternSimilarity(LSilentPat, LUnknownPat) < 1e-6,
    'measured silent bar and kit-unknown bar never merge (similarity = 0)');
  LPocketUnk := LPocketSilent;
  Check(ValidLearnedTwoBarPocket(LPocketUnk), 'copied pocket remains valid');
end;

procedure TestWeightedTransitionsAtEqualMarginalsAndPhraseCoupling;
var
  LProf: TAcousticProfile;
  LGrid: TProposedMusicalGrid;
  LBaseCorp, LCorp91, LCorp19: TLearnedProductionCorpus;
  LPlan91, LPlan19: TProductionPlan;
  LSeed, X, LA, LB: Integer;
  LAlt91, LTot91, LAlt19, LTot19: Integer;
  LRate91, LRate19: Double;
  LPhrOptsMove, LPhrOptsFlat: TPhraseGraphOptions;
  LPhrMove, LPhrFlat: TPhrasePlan;
  LMotifs: TLearnedMotifBank;
  LContrastMove, LContrastFlat, P: Integer;
begin
  WriteLn('Test 5: Weighted WFC groove transitions (9:1 vs 1:9 at equal marginals) & TwoBarPockets phrase coupling...');
  LProf := MakeAcousticProfile(True);
  LGrid := MakeAlternatingGrid(CSourceA, 0, 8, 2);
  LBaseCorp := LearnProductionCorpusFromGrid(LGrid, LProf, 'weighted-pair');
  Check(Length(LBaseCorp.DrumPatterns) = 2, 'weighted test starts with 2 distinct core patterns');

  { Force IDENTICAL 50/50 marginal weights on both patterns }
  LBaseCorp.DrumPatterns[0].Weight := 1.0;
  LBaseCorp.DrumPatterns[1].Weight := 1.0;

  LCorp91 := CopyLearnedProductionCorpus(LBaseCorp);
  LCorp91.HasGrooveTrans := True;
  LCorp91.GrooveTrans[0, 0] := 0.10; LCorp91.GrooveTrans[0, 1] := 0.90;
  LCorp91.GrooveTrans[1, 0] := 0.90; LCorp91.GrooveTrans[1, 1] := 0.10;

  LCorp19 := CopyLearnedProductionCorpus(LBaseCorp);
  LCorp19.HasGrooveTrans := True;
  LCorp19.GrooveTrans[0, 0] := 0.90; LCorp19.GrooveTrans[0, 1] := 0.10;
  LCorp19.GrooveTrans[1, 0] := 0.10; LCorp19.GrooveTrans[1, 1] := 0.90;

  LAlt91 := 0; LTot91 := 0;
  LAlt19 := 0; LTot19 := 0;
  for LSeed := 2020 to 2035 do
  begin
    LPlan91 := SolveWfcProductionPlan(16, LProf, Cardinal(LSeed), nil, LCorp91);
    LPlan19 := SolveWfcProductionPlan(16, LProf, Cardinal(LSeed), nil, LCorp19);
    for X := 0 to LPlan91.BarCount - 2 do
    begin
      LA := LPlan91.Bars[X].GroovePatternIndex;
      LB := LPlan91.Bars[X + 1].GroovePatternIndex;
      if (LA >= 0) and (LB >= 0) then
      begin
        Inc(LTot91);
        if LA <> LB then Inc(LAlt91);
      end;
    end;
    for X := 0 to LPlan19.BarCount - 2 do
    begin
      LA := LPlan19.Bars[X].GroovePatternIndex;
      LB := LPlan19.Bars[X + 1].GroovePatternIndex;
      if (LA >= 0) and (LB >= 0) then
      begin
        Inc(LTot19);
        if LA <> LB then Inc(LAlt19);
      end;
    end;
  end;
  LRate91 := (1.0 * LAlt91) / Max(1, LTot91);
  LRate19 := (1.0 * LAlt19) / Max(1, LTot19);
  WriteLn(Format('  [9:1 vs 1:9 at 50/50 marginals] altRate91=%.3f (%d/%d) vs altRate19=%.3f (%d/%d)',
    [LRate91, LAlt91, LTot91, LRate19, LAlt19, LTot19]));
  Check((LTot91 >= 100) and (LTot19 >= 100), 'evaluated >= 100 adjacent transitions per condition');
  Check((LRate91 > 0.72) and (LRate19 < 0.28) and ((LRate91 - LRate19) > 0.45),
    'primary WFC directly weights 9:1 vs 1:9 conditional groove transitions at identical marginals');

  { Test TwoBarPockets coupling into SolvePhrasePlan melodic answer selection }
  LMotifs := DefaultLearnedMotifBank;
  LMotifs.Valid := True;
  SetLength(LMotifs.Motifs, 2);
  { Motif 0: steady flat motif across both bars (zero 2nd-bar contrast) }
  LMotifs.Motifs[0] := Default(TLearnedMotifItem);
  LMotifs.Motifs[0].Weight := 1.0;
  LMotifs.Motifs[0].ActiveSteps := 8;
  for X := 0 to 15 do
    if (X mod 2) = 0 then
    begin
      LMotifs.Motifs[0].Action[X] := lmsAttack;
      LMotifs.Motifs[0].RelSemitone[X] := 0;
    end
    else
      LMotifs.Motifs[0].Action[X] := lmsRest;
  { Motif 1: strong 2nd-bar melodic answer contrast (+7 semitones in bar 2) }
  LMotifs.Motifs[1] := Default(TLearnedMotifItem);
  LMotifs.Motifs[1].Weight := 1.0;
  LMotifs.Motifs[1].ActiveSteps := 8;
  for X := 0 to 15 do
    if (X mod 2) = 0 then
    begin
      LMotifs.Motifs[1].Action[X] := lmsAttack;
      if X < 8 then LMotifs.Motifs[1].RelSemitone[X] := 0
      else LMotifs.Motifs[1].RelSemitone[X] := 7;
    end
    else
      LMotifs.Motifs[1].Action[X] := lmsRest;

  LPlan91 := SolveWfcProductionPlan(8, LProf, 2026, nil, LCorp91);
  for X := 0 to LPlan91.BarCount - 1 do
    LPlan91.Bars[X].GroovePatternIndex := X mod 2;

  LContrastMove := 0;
  LContrastFlat := 0;
  for LSeed := 3001 to 3024 do
  begin
    LPhrOptsMove := DefaultPhraseGraphOptions(8, Cardinal(LSeed), LProf, LPlan91);
    LPhrOptsMove.LearnedMotifs := CopyLearnedMotifBank(LMotifs);
    LPhrOptsMove.Grooves := LBaseCorp.DrumPatterns;
    LPhrOptsMove.TwoBarPockets := Copy(LBaseCorp.TwoBarPockets);
    for P := 0 to High(LPhrOptsMove.TwoBarPockets) do
    begin
      LPhrOptsMove.TwoBarPockets[P].ChordMovementKnown := True;
      LPhrOptsMove.TwoBarPockets[P].ChordMoved := True;
      LPhrOptsMove.TwoBarPockets[P].LeadActiveA := 2;
      LPhrOptsMove.TwoBarPockets[P].LeadActiveB := 6;
    end;
    LPhrMove := SolvePhrasePlan(LPhrOptsMove);
    for P := 0 to High(LPhrMove.Phrases) do
      if LPhrMove.Phrases[P].MotifSlot = 1 then Inc(LContrastMove);

    LPhrOptsFlat := DefaultPhraseGraphOptions(8, Cardinal(LSeed), LProf, LPlan91);
    LPhrOptsFlat.LearnedMotifs := CopyLearnedMotifBank(LMotifs);
    LPhrOptsFlat.Grooves := LBaseCorp.DrumPatterns;
    LPhrOptsFlat.TwoBarPockets := Copy(LBaseCorp.TwoBarPockets);
    for P := 0 to High(LPhrOptsFlat.TwoBarPockets) do
    begin
      LPhrOptsFlat.TwoBarPockets[P].ChordMovementKnown := True;
      LPhrOptsFlat.TwoBarPockets[P].ChordMoved := False;
      LPhrOptsFlat.TwoBarPockets[P].LeadActiveA := 4;
      LPhrOptsFlat.TwoBarPockets[P].LeadActiveB := 4;
    end;
    LPhrFlat := SolvePhrasePlan(LPhrOptsFlat);
    for P := 0 to High(LPhrFlat.Phrases) do
      if LPhrFlat.Phrases[P].MotifSlot = 1 then Inc(LContrastFlat);
  end;
  WriteLn(Format('  [TwoBarPockets -> Phrase coupling] contrastMotif(ChordMoved=True)=%d vs (ChordMoved=False)=%d',
    [LContrastMove, LContrastFlat]));
  Check(LContrastMove > LContrastFlat,
    'TwoBarPockets ChordMoved/LeadContrast shifts SolvePhrasePlan melodic answer choice');
end;

procedure TestObservedKitCoreBlocksUnknownBreakdownOnActiveBars;
var
  LMixed, LMixedNoTrans, LDrumless: TLearnedProductionCorpus;
  LProfDrums, LProfSilent: TAcousticProfile;
  LPlan: TProductionPlan;
  LPinBar0: TProductionBarPins;
  LSeed, X, LActiveBars, LUnknownOnActive, LSparseUnknownHits, LDrumlessUnknownHits: Integer;
  LPinActiveUnpinned, LPinUnknownLeak, LPinBar0Honored: Integer;
  LPhrOpts: TPhraseGraphOptions;
  LPhr: TPhrasePlan;
  LMotifs: TLearnedMotifBank;
  LBreathOpeningHits, LNonBreathOpeningHits: Integer;
begin
  WriteLn('Test 6: Observed-kit grooves block KitUnknown breakdown bars on active drum_phrase bars + active theme occupancy');
  LProfDrums := MakeAcousticProfile(True);
  LProfSilent := MakeAcousticProfile(False);

  { Mixed corpus: pat0 = observed-kit active groove (weight 0.30, HitCount=8),
    pat1 = drumless ambient breakdown bar (KitUnknown=True, HitCount=0, heavier weight 0.70!) }
  LMixed := DefaultLearnedProductionCorpus;
  LMixed.Valid := True;
  LMixed.HasLearnedGroove := True;
  LMixed.SourceBarCount := 24;
  LMixed.ArcWeights[Ord(pakPulse)] := 0.50;
  LMixed.ArcWeights[Ord(pakLift)] := 0.30;
  LMixed.ArcWeights[Ord(pakDrop)] := 0.20;
  LMixed.TexWeights[0] := 0.60;
  LMixed.TexWeights[1] := 0.40;
  SetLength(LMixed.DrumPatterns, 2);
  LMixed.DrumPatterns[0] := Default(TLearnedDrumPattern);
  LMixed.DrumPatterns[0].KitUnknown := False;
  LMixed.DrumPatterns[0].Weight := 0.30;
  LMixed.DrumPatterns[0].HitCount := 8;
  LMixed.DrumPatterns[0].Steps[0, 0] := 110;
  LMixed.DrumPatterns[0].Steps[0, 4] := 108;
  LMixed.DrumPatterns[0].Steps[1, 2] := 105;
  LMixed.DrumPatterns[0].Steps[1, 6] := 105;
  LMixed.DrumPatterns[0].Steps[2, 0] := 80;
  LMixed.DrumPatterns[0].Steps[2, 2] := 80;
  LMixed.DrumPatterns[0].Steps[2, 4] := 80;
  LMixed.DrumPatterns[0].Steps[2, 6] := 80;
  LMixed.DrumPatterns[0].HasBassPocket := True;
  LMixed.DrumPatterns[0].BassSteps[0] := 100;
  LMixed.DrumPatterns[0].BassSteps[3] := 95;
  LMixed.DrumPatterns[0].BassSteps[4] := 100;

  LMixed.DrumPatterns[1] := Default(TLearnedDrumPattern);
  LMixed.DrumPatterns[1].KitUnknown := True;
  LMixed.DrumPatterns[1].Weight := 0.70; { heavier than active groove to stress-test WFC! }
  LMixed.DrumPatterns[1].HitCount := 0;
  LMixed.DrumPatterns[1].HasBassPocket := True;
  LMixed.DrumPatterns[1].BassSteps[0] := 90;
  for X := 1 to 7 do LMixed.DrumPatterns[1].BassSteps[X] := 128;

  LMixed.HasGrooveTrans := True;
  LMixed.GrooveTrans[0, 0] := 0.60;
  LMixed.GrooveTrans[0, 1] := 0.40;
  LMixed.GrooveTrans[1, 1] := 0.80;
  LMixed.GrooveTrans[1, 0] := 0.20;

  LActiveBars := 0;
  LUnknownOnActive := 0;
  LSparseUnknownHits := 0;
  for LSeed := 2026 to 2041 do
  begin
    LPlan := SolveWfcProductionPlan(8, LProfDrums, Cardinal(LSeed), nil, LMixed);
    Check(LPlan.Solved, Format('mixed corpus seed=%d solved', [LSeed]));
    for X := 0 to LPlan.BarCount - 1 do
    begin
      if LPlan.Bars[X].DrumPhrase in [dprPocketA, dprPocketB, dprDrive] then
      begin
        Inc(LActiveBars);
        if (LPlan.Bars[X].GroovePatternIndex >= 0) and
           (LPlan.Bars[X].GroovePatternIndex <= High(LMixed.DrumPatterns)) and
           LMixed.DrumPatterns[LPlan.Bars[X].GroovePatternIndex].KitUnknown then
          Inc(LUnknownOnActive);
      end
      else if (LPlan.Bars[X].DrumPhrase = dprSparse) and (LPlan.Bars[X].GroovePatternIndex = 1) then
        Inc(LSparseUnknownHits);
    end;
  end;
  WriteLn(Format('  [Mixed observed+unknown kit] activeBars=%d unknownOnActive=%d sparseUnknownHits=%d',
    [LActiveBars, LUnknownOnActive, LSparseUnknownHits]));
  Check(LActiveBars > 0, 'mixed corpus produced active drum_phrase bars');
  Check(LUnknownOnActive = 0,
    'KitUnknown breakdown pattern never hijacks active drum_pocket/drum_drive bars when observed-kit grooves exist');

  { Fourth-review P3/G2 single-pin isolation: pinning ONLY bar 0 to drum_pocket_a + gp_core_1
    MUST honor bar 0 locally while leaking 0 KitUnknown hits onto unpinned active bars across
    BOTH transition-weighted AND non-transition solves (seeds 2026..2041)! }
  SetLength(LPinBar0, 1);
  LPinBar0[0] := Default(TProductionBarPin);
  LPinBar0[0].BarIndex := 0;
  LPinBar0[0].DrumPhraseToken := 'drum_pocket_a';
  LPinBar0[0].GroovePatternToken := 'gp_core_1';

  LPinActiveUnpinned := 0;
  LPinUnknownLeak := 0;
  LPinBar0Honored := 0;
  for LSeed := 2026 to 2041 do
  begin
    LPlan := SolveWfcProductionPlan(8, LProfDrums, Cardinal(LSeed), LPinBar0, LMixed);
    Check(LPlan.Solved, Format('single-pin weighted seed=%d solved', [LSeed]));
    if (LPlan.Bars[0].DrumPhrase = dprPocketA) and (LPlan.Bars[0].GroovePattern = pgkCore1) then
      Inc(LPinBar0Honored);
    for X := 1 to LPlan.BarCount - 1 do
      if LPlan.Bars[X].DrumPhrase in [dprPocketA, dprPocketB, dprDrive] then
      begin
        Inc(LPinActiveUnpinned);
        if (LPlan.Bars[X].GroovePatternIndex >= 0) and
           (LPlan.Bars[X].GroovePatternIndex <= High(LMixed.DrumPatterns)) and
           LMixed.DrumPatterns[LPlan.Bars[X].GroovePatternIndex].KitUnknown then
          Inc(LPinUnknownLeak);
      end;
  end;
  WriteLn(Format('  [Single-pin weighted bar0] bar0Honored=%d/16 unpinnedActive=%d leak=%d',
    [LPinBar0Honored, LPinActiveUnpinned, LPinUnknownLeak]));
  Check(LPinBar0Honored = 16, 'single-pin weighted: bar 0 honors explicit drum_pocket_a + gp_core_1 across all 16 seeds');
  Check((LPinActiveUnpinned > 0) and (LPinUnknownLeak = 0),
    'single-pin weighted: 0 unpinned active bars take KitUnknown pattern gp_core_1');

  LMixedNoTrans := CopyLearnedProductionCorpus(LMixed);
  LMixedNoTrans.HasGrooveTrans := False;
  LPinActiveUnpinned := 0;
  LPinUnknownLeak := 0;
  LPinBar0Honored := 0;
  for LSeed := 2026 to 2041 do
  begin
    LPlan := SolveWfcProductionPlan(8, LProfDrums, Cardinal(LSeed), LPinBar0, LMixedNoTrans);
    Check(LPlan.Solved, Format('single-pin normal seed=%d solved', [LSeed]));
    if (LPlan.Bars[0].DrumPhrase = dprPocketA) and (LPlan.Bars[0].GroovePattern = pgkCore1) then
      Inc(LPinBar0Honored);
    for X := 1 to LPlan.BarCount - 1 do
      if LPlan.Bars[X].DrumPhrase in [dprPocketA, dprPocketB, dprDrive] then
      begin
        Inc(LPinActiveUnpinned);
        if (LPlan.Bars[X].GroovePatternIndex >= 0) and
           (LPlan.Bars[X].GroovePatternIndex <= High(LMixedNoTrans.DrumPatterns)) and
           LMixedNoTrans.DrumPatterns[LPlan.Bars[X].GroovePatternIndex].KitUnknown then
          Inc(LPinUnknownLeak);
      end;
  end;
  WriteLn(Format('  [Single-pin normal bar0] bar0Honored=%d/16 unpinnedActive=%d leak=%d',
    [LPinBar0Honored, LPinActiveUnpinned, LPinUnknownLeak]));
  Check(LPinBar0Honored = 16, 'single-pin normal: bar 0 honors explicit drum_pocket_a + gp_core_1 across all 16 seeds');
  Check((LPinActiveUnpinned > 0) and (LPinUnknownLeak = 0),
    'single-pin normal: 0 unpinned active bars take KitUnknown pattern gp_core_1');

  { Drumless corpus (e.g. Lo-Fi) must still use KitUnknown patterns cleanly without regressions }
  LDrumless := CopyLearnedProductionCorpus(LMixed);
  SetLength(LDrumless.DrumPatterns, 1);
  LDrumless.DrumPatterns[0] := LMixed.DrumPatterns[1];
  LDrumless.DrumPatterns[0].Weight := 1.0;
  LDrumless.HasGrooveTrans := False;
  LDrumlessUnknownHits := 0;
  LPlan := SolveWfcProductionPlan(8, LProfSilent, 2026, nil, LDrumless);
  Check(LPlan.Solved, 'drumless KitUnknown-only corpus still solves cleanly');
  for X := 0 to LPlan.BarCount - 1 do
    if LPlan.Bars[X].GroovePatternIndex = 0 then Inc(LDrumlessUnknownHits);
  Check(LDrumlessUnknownHits > 0, 'drumless KitUnknown-only corpus preserves its KitUnknown groove patterns');

  { High-sounding supported theme in an active corpus suppresses phr_breath on opening theme entry }
  LMotifs := DefaultLearnedMotifBank;
  LMotifs.Valid := True;
  LMotifs.MeanPhraseSteps := 12.0;
  LMotifs.MeanBreathSteps := 2.0;
  SetLength(LMotifs.Motifs, 2);
  for X := 0 to 1 do
  begin
    LMotifs.Motifs[X] := Default(TLearnedMotifItem);
    LMotifs.Motifs[X].Weight := 1.0;
    LMotifs.Motifs[X].ActiveSteps := 12;
    LMotifs.Motifs[X].ExampleCount := 1;
    LMotifs.Motifs[X].Examples[0].SourceId := CSourceA;
    LMotifs.Motifs[X].Examples[0].FirstFrame := 0;
    LMotifs.Motifs[X].Examples[0].EndFrame := 384000;
  end;
  for X := 0 to 11 do
  begin
    LMotifs.Motifs[0].Action[X] := lmsAttack;
    LMotifs.Motifs[0].RelSemitone[X] := (X mod 4) * 2;
    LMotifs.Motifs[0].Examples[0].Lead.Known := LMotifs.Motifs[0].Examples[0].Lead.Known + [X];
    LMotifs.Motifs[0].Examples[0].Lead.Pitch[X] := 60 + (X mod 4) * 2;
    LMotifs.Motifs[1].Action[X] := lmsAttack;
    LMotifs.Motifs[1].RelSemitone[X] := 5 + (X mod 3) * 2;
    LMotifs.Motifs[1].Examples[0].Lead.Known := LMotifs.Motifs[1].Examples[0].Lead.Known + [X];
    LMotifs.Motifs[1].Examples[0].Lead.Pitch[X] := 65 + (X mod 3) * 2;
  end;
  LPlan := SolveWfcProductionPlan(8, LProfDrums, 2026, nil, LMixed);
  LBreathOpeningHits := 0;
  LNonBreathOpeningHits := 0;
  for LSeed := 4001 to 4020 do
  begin
    LPhrOpts := DefaultPhraseGraphOptions(8, Cardinal(LSeed), LProfDrums, LPlan);
    LPhrOpts.LearnedMotifs := CopyLearnedMotifBank(LMotifs);
    LPhr := SolvePhrasePlan(LPhrOpts);
    if LPhr.Solved and (Length(LPhr.Phrases) > 0) then
    begin
      if LPhr.Phrases[0].Role = prBreath then Inc(LBreathOpeningHits)
      else Inc(LNonBreathOpeningHits);
    end;
  end;
  Check(LNonBreathOpeningHits >= 15,
    Format('active corpus opening phrases prefer active roles over phr_breath (%d/20 active, %d breath)',
      [LNonBreathOpeningHits, LBreathOpeningHits]));
end;

procedure TestPhaseCPocketAlignmentRatioVsChatter;
var
  LCorp: TLearnedProductionCorpus;
  LBalanced, LChatter: TLearnedDrumPattern;
  LDec: TBassKitPocketDecision;
  LBeh: TMusicalBehaviorSpecList;
  S: Integer;
  LAlignBalanced, LAlignChatter: Double;
begin
  WriteLn('Test 7: Phase C3 normalized Bass<->Kit alignment ratio prevents dense chatter pocket override...');
  { Balanced pocket: 3 crisp bass attacks aligned with 3 kick/snare hits -> Jaccard 3/3 = 1.0 }
  LBalanced := Default(TLearnedDrumPattern);
  LBalanced.Weight := 0.40;
  LBalanced.HitCount := 6;
  LBalanced.HasBassPocket := True;
  LBalanced.Steps[0, 0] := 112; LBalanced.BassSteps[0] := 104;
  LBalanced.Steps[1, 2] := 108; LBalanced.BassSteps[2] := 100;
  LBalanced.Steps[0, 4] := 110; LBalanced.BassSteps[4] := 102;

  { Dense chatter bar: 7 bass attacks, only 4 overlap kick/snare -> Jaccard 4/7 = 0.571 }
  LChatter := Default(TLearnedDrumPattern);
  LChatter.Weight := 0.10;
  LChatter.HitCount := 8;
  LChatter.HasBassPocket := True;
  for S := 0 to 6 do LChatter.BassSteps[S] := 98;
  LChatter.Steps[0, 0] := 112;
  LChatter.Steps[1, 2] := 108;
  LChatter.Steps[0, 4] := 110;
  LChatter.Steps[1, 6] := 106;

  LAlignBalanced := MeasurePatternBassKitAlignment01(LBalanced);
  LAlignChatter := MeasurePatternBassKitAlignment01(LChatter);
  Check((Abs(LAlignBalanced - 1.0) < 1e-6) and (LAlignChatter < 0.60),
    Format('Jaccard alignment favors balanced pocket (%.3f) over dense chatter (%.3f)',
      [LAlignBalanced, LAlignChatter]));

  LCorp := DefaultLearnedProductionCorpus;
  LCorp.Valid := True;
  LCorp.HasLearnedGroove := True;
  SetLength(LCorp.DrumPatterns, 2);
  LCorp.DrumPatterns[0] := LBalanced;
  LCorp.DrumPatterns[1] := LChatter;
  LCorp.HasGrooveTrans := True;
  LCorp.GrooveTrans[0, 0] := 0.70;
  LCorp.GrooveTrans[0, 1] := 0.30;
  LCorp.GrooveTrans[1, 0] := 0.70;
  LCorp.GrooveTrans[1, 1] := 0.30;

  { Supply Graph-2 production proposal favoring gp0 (balanced pocket) }
  SetLength(LBeh, 1);
  LBeh[0] := BehaviorAtom(
    'graph2_production_proposal_b1',
    'Graph 2 production plan proposed gp_0',
    mgpPercussion, mepEntryOptions, 'kit', 'gp_0',
    2000, 'graph2_proposal:1:0', roMeasuredSource, '', 'br_bass_kit_b1');

  LDec := NegotiateBassKitBarPocket(1, 0, LCorp, False, False, -1, 2026, LBeh, 'theme_a');
  Check((LDec.ChosenGrooveIndex = 0),
    Format('Pocket bridge preserves Graph-2 balanced pocket gp0 over dense chatter gp1 (chose gp%d)',
      [LDec.ChosenGrooveIndex]));
end;

procedure TestR801GrooveTraceUniqueMatchingAndReconciliation;
var
  LCorp: TLearnedProductionCorpus;
  LBars: TGrooveBarTraces;
  LStarts, LEnds: array[0..7] of Int64;
  LLog, LPerf: TGrooveFlatEvents;
  LRep: TGrooveTraceReport;
  LJson: TJSONObject;
  S, I: Integer;
  LBadPairedFrame: Boolean;
  const CStepF = 15709; { ~327.27 ms at 48 kHz, matching Take-A bar 0 }

  procedure InitSingleBar(const ABarArc: String = 'arc_main');
  var
    K: Integer;
  begin
    LCorp := DefaultLearnedProductionCorpus;
    SetLength(LBars, 1);
    LBars[0] := Default(TGrooveBarTrace);
    LBars[0].BarIndex := 0;
    LBars[0].StartFrame := 0;
    LBars[0].EndFrame := CStepF * 8;
    LBars[0].Arc := ABarArc;
    LBars[0].DrumDensityPct := 100;
    LBars[0].FinalGrooveIndex := -1;
    for K := 0 to 7 do
    begin
      LStarts[K] := K * CStepF;
      LEnds[K] := (K + 1) * CStepF;
    end;
    LLog := nil;
    LPerf := nil;
  end;

  procedure PushEvt(var AArr: TGrooveFlatEvents; const APart: Integer; const AFrame: Int64);
  var
    N: Integer;
  begin
    N := Length(AArr);
    SetLength(AArr, N + 1);
    AArr[N].PartIdx := APart;
    AArr[N].Frame := AFrame;
    AArr[N].Action := caAttack;
    AArr[N].Matched := False;
  end;

begin
  WriteLn('Test 8: R8-01 1-to-1 groove trace matching, explicit ambiguity, kit coincidence, and journal reconciliation...');

  { 8a. Adjacent hits (Take-A bar 0 hi-hat regression): step 1 & 3 dropped, step 2 & 4 retained.
        Exact matches must take precedence so step 1 is suppressed (never displaced onto step 2's hit). }
  InitSingleBar;
  PushEvt(LLog, 5, 1 * CStepF);
  PushEvt(LLog, 5, 2 * CStepF);
  PushEvt(LLog, 5, 3 * CStepF);
  PushEvt(LLog, 5, 4 * CStepF);
  PushEvt(LPerf, 5, 2 * CStepF);
  PushEvt(LPerf, 5, 4 * CStepF);
  LRep := TraceGrooveFromFlatEvents('r8-01-adj', 48000, 91.7, 0, LCorp, LBars, LStarts, LEnds, 8, LLog, LPerf);
  Check(LRep.TotalsReconciled and LRep.UniquePerformedDestinations,
    '8a: adjacent hi-hat trace reconciles totals and keeps unique destinations');
  Check((LRep.TotalRetained[5] = 2) and (LRep.TotalSuppressed[5] = 2) and (LRep.TotalDisplaced[5] = 0),
    Format('8a: exact step precedence yields retained=2, suppressed=2, displaced=0 (got ret=%d supp=%d disp=%d)',
      [LRep.TotalRetained[5], LRep.TotalSuppressed[5], LRep.TotalDisplaced[5]]));
  Check((LRep.Events[0].Disposition = gedSuppressed) and (LRep.Events[0].PerformedFrame = -1) and
        (LRep.Events[0].ResponsibleStage = 'unexplained_suppression_in_decision_record'),
    '8a: unsupported suppression reports honest unexplained stage');
  Check((LRep.Events[1].Disposition = gedRetained) and (LRep.Events[1].PlannedFrame = 2 * CStepF) and
        (LRep.Events[1].PerformedFrame = 2 * CStepF),
    '8a: step 2 retained with both planned and performed frames');

  { 8b. Two competing planned hits near one performed hit -> explicitly gedAmbiguous }
  InitSingleBar;
  PushEvt(LLog, 5, 1 * CStepF);
  PushEvt(LLog, 5, 3 * CStepF);
  PushEvt(LPerf, 5, 2 * CStepF);
  LRep := TraceGrooveFromFlatEvents('r8-01-amb', 48000, 91.7, 0, LCorp, LBars, LStarts, LEnds, 8, LLog, LPerf);
  Check(LRep.TotalsReconciled and LRep.UniquePerformedDestinations,
    '8b: competing planned hits reconcile totals');
  Check((LRep.TotalAmbiguous[5] = 2) and (LRep.TotalAmbiguousPerformed[5] = 1) and
        (LRep.TotalDisplaced[5] = 0) and (LRep.TotalIntroduced[5] = 0),
    Format('8b: competing planned hits stay explicitly ambiguous (amb=%d ambP=%d disp=%d intro=%d)',
      [LRep.TotalAmbiguous[5], LRep.TotalAmbiguousPerformed[5], LRep.TotalDisplaced[5], LRep.TotalIntroduced[5]]));
  Check((Length(LRep.Events) = 2) and (LRep.Events[0].Disposition = gedAmbiguous) and
        (LRep.Events[0].PerformedFrame = -1) and (LRep.Events[0].ResponsibleStage = 'ambiguous_proximity'),
    '8b: ambiguous events record performed_frame=-1 and ambiguous_proximity stage');

  { 8c. Simultaneous kit pieces: kick+snare planned at step 2; only kick performed -> snare suppressed, NOT substituted by kick }
  InitSingleBar;
  PushEvt(LLog, 3, 2 * CStepF);
  PushEvt(LLog, 4, 2 * CStepF);
  PushEvt(LPerf, 3, 2 * CStepF);
  LRep := TraceGrooveFromFlatEvents('r8-01-coinc', 48000, 91.7, 0, LCorp, LBars, LStarts, LEnds, 8, LLog, LPerf);
  Check(LRep.TotalsReconciled and LRep.UniquePerformedDestinations,
    '8c: simultaneous kit pieces reconcile totals');
  Check((LRep.TotalRetained[3] = 1) and (LRep.TotalSuppressed[4] = 1) and (LRep.TotalSubstituted[4] = 0),
    Format('8c: coincident kick matched to itself cannot substitute dropped snare (Kret=%d Ssupp=%d Ssub=%d)',
      [LRep.TotalRetained[3], LRep.TotalSuppressed[4], LRep.TotalSubstituted[4]]));

  { 8d. Genuine displacement: planned snare at step 2, performed snare +125 ms (+6000 frames) }
  InitSingleBar;
  PushEvt(LLog, 4, 2 * CStepF);
  PushEvt(LPerf, 4, 2 * CStepF + 6000);
  LRep := TraceGrooveFromFlatEvents('r8-01-disp', 48000, 91.7, 0, LCorp, LBars, LStarts, LEnds, 8, LLog, LPerf);
  Check(LRep.TotalsReconciled and LRep.UniquePerformedDestinations,
    '8d: genuine displacement reconciles totals');
  Check((LRep.TotalDisplaced[4] = 1) and (Length(LRep.Events) = 1) and
        (LRep.Events[0].Disposition = gedDisplaced) and
        (LRep.Events[0].PlannedFrame = 2 * CStepF) and
        (LRep.Events[0].PerformedFrame = 2 * CStepF + 6000) and
        (Abs(LRep.Events[0].OffsetMs - 125.0) < 0.1),
    Format('8d: genuine displacement preserves both coordinates and +125 ms offset (pf=%d off=%.2f)',
      [LRep.Events[0].PerformedFrame, LRep.Events[0].OffsetMs]));

  { 8e. Genuine unmatched kit substitution: planned snare dropped, unplanned hat hits at same step }
  InitSingleBar;
  PushEvt(LLog, 4, 2 * CStepF);
  PushEvt(LPerf, 5, 2 * CStepF);
  LRep := TraceGrooveFromFlatEvents('r8-01-sub', 48000, 91.7, 0, LCorp, LBars, LStarts, LEnds, 8, LLog, LPerf);
  Check(LRep.TotalsReconciled and LRep.UniquePerformedDestinations,
    '8e: unmatched kit substitution reconciles totals');
  Check((LRep.TotalSubstituted[4] = 1) and (LRep.TotalSubstitutedTarget[5] = 1) and (LRep.TotalIntroduced[5] = 0),
    Format('8e: substitution consumes unmatched hat once without double-counting introduced (Ssub=%d HsubT=%d Hintro=%d)',
      [LRep.TotalSubstituted[4], LRep.TotalSubstitutedTarget[5], LRep.TotalIntroduced[5]]));
  Check((Length(LRep.Events) = 1) and (LRep.Events[0].PlannedFrame = 2 * CStepF) and
        (LRep.Events[0].PerformedFrame = 2 * CStepF) and (LRep.Events[0].PerformedAction = 'attack:hat'),
    '8e: substituted event retains both coordinates and target kit name');

  { 8f. Verify JSON serialization invariants }
  LBadPairedFrame := False;
  for I := 0 to High(LRep.Events) do
    if (LRep.Events[I].Disposition in [gedRetained, gedDisplaced, gedSubstituted]) and
       ((LRep.Events[I].PlannedFrame < 0) or (LRep.Events[I].PerformedFrame < 0)) then
      LBadPairedFrame := True;
  Check(not LBadPairedFrame, '8f: all confirmed pairings carry two valid frame coordinates');
  LJson := EncodeGrooveTraceJSON(LRep);
  try
    Check(LJson.Get('totals_reconciled', False) and LJson.Get('unique_performed_destinations', False),
      '8f: JSON encodes reconciliation and uniqueness flags');
  finally
    LJson.Free;
  end;
  S := Length(LRep.Events);
  Check(S = 1, '8f: canonical event list length verified');
end;

begin
  WriteLn('=== Pythian Joint Two-Bar Pocket Tests (NS-3_joint-pocket_01) ===');
  TestPreMergeCaptureAndCoordinates;
  TestCounterexamplesAndDuplicateAncestry;
  TestJsonRoundTripAndValidation;
  TestPrimaryWfcEnforcementVsDisabledAndRestDistinction;
  TestWeightedTransitionsAtEqualMarginalsAndPhraseCoupling;
  TestObservedKitCoreBlocksUnknownBreakdownOnActiveBars;
  TestPhaseCPocketAlignmentRatioVsChatter;
  TestR801GrooveTraceUniqueMatchingAndReconciliation;
  WriteLn(Format('Joint-pocket tests completed: %d passed, %d failed.', [GPassed, GFailed]));
  if GFailed > 0 then
    ExitCode := 1;
end.
