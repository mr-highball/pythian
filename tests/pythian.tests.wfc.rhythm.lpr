(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.wfc.rhythm;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  wfc,
  pythian.audio, pythian.chord, pythian.music.proposal, pythian.music.backing,
  pythian.acoustic.profile,
  pythian.percussion,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.rhythm.lattice;

var
  GChecks: Integer = 0;

procedure Require(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function MakeTestCorpusWithPatterns(const AIsSparseLofi: Boolean): TLearnedProductionCorpus;
var
  S: Integer;
begin
  Result := DefaultLearnedProductionCorpus;
  Result.Valid := True;
  Result.SourceBarCount := 32;
  Result.OriginSummary := 'test-rhythm-corpus';
  Result.ArcWeights[SL_ARC_PULSE] := 0.45;
  Result.ArcWeights[SL_ARC_LIFT] := 0.25;
  Result.ArcWeights[SL_ARC_PEAK] := 0.20;
  Result.ArcWeights[SL_ARC_DROP] := 0.10;
  Result.TexWeights[SL_TEX_POWER_RIFF] := IfThen(AIsSparseLofi, 0.05, 0.70);
  Result.TexWeights[SL_TEX_WARM_POCKET] := IfThen(AIsSparseLofi, 0.85, 0.20);
  Result.TexWeights[SL_TEX_PALM_CHUG] := IfThen(AIsSparseLofi, 0.00, 0.10);
  Result.HasLearnedGroove := True;

  for S := 0 to 7 do
  begin
    Result.DrumStepVel[0, S] := 0.75;
    Result.DrumStepVel[1, S] := 0.75;
    Result.DrumStepVel[2, S] := 0.55;
    Result.BassStepProb[S] := IfThen((S = 0) or (S = 4), 0.90, 0.20);
  end;

  if AIsSparseLofi then
  begin
    Result.DrumStepProb[0, 0] := 0.95; Result.DrumStepProb[0, 5] := 0.48;
    Result.DrumStepProb[1, 2] := 0.88; Result.DrumStepProb[1, 6] := 0.92;
    Result.DrumStepProb[2, 0] := 0.75; Result.DrumStepProb[2, 2] := 0.70;
    Result.DrumStepProb[2, 4] := 0.72; Result.DrumStepProb[2, 6] := 0.68;
    Result.DrumBarDensity[0] := 1.5;
    Result.DrumBarDensity[1] := 1.8;
    Result.DrumBarDensity[2] := 3.0;
  end
  else
  begin
    Result.DrumStepProb[0, 0] := 0.98; Result.DrumStepProb[0, 3] := 0.68; Result.DrumStepProb[0, 4] := 0.76;
    Result.DrumStepProb[1, 2] := 0.94; Result.DrumStepProb[1, 6] := 0.96;
    Result.DrumGhostProb[1, 5] := 0.42; Result.DrumGhostProb[1, 7] := 0.36;
    for S := 0 to 7 do
      Result.DrumStepProb[2, S] := IfThen((S and 1) = 0, 0.92, 0.65);
    Result.DrumBarDensity[0] := 2.6;
    Result.DrumBarDensity[1] := 2.4;
    Result.DrumBarDensity[2] := 6.4;
  end;

  SetLength(Result.DrumPatterns, 3);
  // Core 0
  Result.DrumPatterns[0].IsFill := False;
  Result.DrumPatterns[0].Weight := 0.60;
  Result.DrumPatterns[0].Energy01 := 0.55;
  Result.DrumPatterns[0].Steps[0, 0] := 112; Result.DrumPatterns[0].Steps[0, 4] := 94;
  Result.DrumPatterns[0].Steps[1, 2] := 102; Result.DrumPatterns[0].Steps[1, 6] := 106;
  Result.DrumPatterns[0].Steps[2, 0] := 70;  Result.DrumPatterns[0].Steps[2, 2] := 64;
  Result.DrumPatterns[0].Steps[2, 4] := 68;  Result.DrumPatterns[0].Steps[2, 6] := 64;
  // Core 1
  Result.DrumPatterns[1].IsFill := False;
  Result.DrumPatterns[1].Weight := 0.30;
  Result.DrumPatterns[1].Energy01 := 0.80;
  Result.DrumPatterns[1].Steps[0, 0] := 114; Result.DrumPatterns[1].Steps[0, 3] := 86; Result.DrumPatterns[1].Steps[0, 4] := 96;
  Result.DrumPatterns[1].Steps[1, 2] := 104; Result.DrumPatterns[1].Steps[1, 6] := 108;
  for S := 0 to 7 do Result.DrumPatterns[1].Steps[2, S] := Byte(IfThen((S and 1) = 0, 74, 52));
  // Fill 0
  Result.DrumPatterns[2].IsFill := True;
  Result.DrumPatterns[2].Weight := 0.10;
  Result.DrumPatterns[2].Energy01 := 0.92;
  Result.DrumPatterns[2].Steps[0, 0] := 112;
  Result.DrumPatterns[2].Steps[1, 2] := 100; Result.DrumPatterns[2].Steps[1, 5] := 96;
  Result.DrumPatterns[2].Steps[1, 6] := 104; Result.DrumPatterns[2].Steps[1, 7] := 110;
end;

procedure TestGraph2SevenPassAndPins;
var
  LProfRock, LProfClean: TAcousticProfile;
  LCorpRock, LCorpLofi: TLearnedProductionCorpus;
  LPlan, LPlanB, LPinned: TProductionPlan;
  LPins: TProductionBarPins;
  LSeed, B, LConsecFills, LFillBigCnt, LPowerVoicCnt, LCleanVoicCnt, LMappedPatCnt: Integer;
begin
  WriteLn('--- Test 1: Graph 2 7-Pass WFC (Passes 4-6: drum_phrase, groove_pattern, voicing_role) ---');
  Require(WfcProductionPassCount = 7, 'Graph 2 must declare 7 WFC passes');

  LProfRock := DefaultAcousticProfile;
  LProfRock.Valid := True;
  LProfRock.TimbreFamily := atfRockGuitar;
  LProfRock.Grit01 := 0.72;
  LProfRock.GuitarFuzz01 := 0.80;
  LProfRock.DrumPresence01 := 0.80;
  LProfRock.SubBeatDrive01 := 0.55;

  LProfClean := DefaultAcousticProfile;
  LProfClean.Valid := True;
  LProfClean.TimbreFamily := atfCleanPlucked;
  LProfClean.Grit01 := 0.12;
  LProfClean.GuitarFuzz01 := 0.04;
  LProfClean.HarmonicPurity01 := 0.85;
  LProfClean.Brightness01 := 0.25;
  LProfClean.DrumPresence01 := 0.55;

  LCorpRock := MakeTestCorpusWithPatterns(False);
  LCorpLofi := MakeTestCorpusWithPatterns(True);

  LConsecFills := 0;
  LFillBigCnt := 0;
  LPowerVoicCnt := 0;
  LMappedPatCnt := 0;
  for LSeed := 100 to 119 do
  begin
    LPlan := SolveWfcProductionPlan(16, LProfRock, Cardinal(LSeed), nil, LCorpRock);
    Require(LPlan.Solved and (LPlan.PassCount = 7) and (Length(LPlan.Bars) = 16),
      '7-pass Graph 2 must solve cleanly for 16 bars');
    Require((LPlan.DrumPhraseSummary <> '') and (LPlan.GroovePatternSummary <> '') and (LPlan.VoicingSummary <> ''),
      'All Pass 4-6 summaries must be non-empty');

    for B := 0 to 15 do
    begin
      if (B > 0) and
         (LPlan.Bars[B - 1].DrumPhrase in [dprFillLight, dprFillBig]) and
         (LPlan.Bars[B].DrumPhrase in [dprFillLight, dprFillBig]) then
        Inc(LConsecFills);
      if LPlan.Bars[B].DrumPhrase = dprFillBig then Inc(LFillBigCnt);
      if LPlan.Bars[B].Voicing in [pvrPowerStack, pvrPalmDyad] then Inc(LPowerVoicCnt);
      if LPlan.Bars[B].GroovePatternIndex >= 0 then Inc(LMappedPatCnt);
    end;
  end;
  WriteLn(Format('  1A 20x16-bar Rock solves: consecFills=%d fillBig=%d power/palmVoic=%d/320 mappedPats=%d/320',
    [LConsecFills, LFillBigCnt, LPowerVoicCnt, LMappedPatCnt]));
  Require(LConsecFills = 0, 'WFC gdWest/gdEast rule must prevent consecutive fill bars');
  Require(LFillBigCnt >= 20, '8-bar turnaround quota must schedule >= 1 drum_fill_big per 16-bar solve');
  Require(LPowerVoicCnt >= 100, 'High-fuzz rock profile must weight voicing_role toward power_stack/palm_dyad');
  Require(LMappedPatCnt >= 200, 'Pass 5 groove_pattern must bind mined corpus DrumPatterns[] indices');

  // Clean warm profile prefers shell_7th / open_triad / arp_ripple over power_stack
  LCleanVoicCnt := 0;
  for LSeed := 200 to 209 do
  begin
    LPlan := SolveWfcProductionPlan(16, LProfClean, Cardinal(LSeed), nil, LCorpLofi);
    Require(LPlan.Solved, 'Clean 7-pass plan must solve');
    for B := 0 to 15 do
      if LPlan.Bars[B].Voicing in [pvrShellSeventh, pvrOpenTriad, pvrArpRipple] then
        Inc(LCleanVoicCnt);
  end;
  WriteLn(Format('  1B 10x16-bar Clean solves: shell/open/arpVoic=%d/160', [LCleanVoicCnt]));
  Require(LCleanVoicCnt >= 110, 'Clean warm profile must favor shell_7th / open_triad / arp_ripple');

  // Deterministic replay
  LPlan := SolveWfcProductionPlan(16, LProfRock, 7777, nil, LCorpRock);
  LPlanB := SolveWfcProductionPlan(16, LProfRock, 7777, nil, LCorpRock);
  for B := 0 to 15 do
  begin
    Require(LPlan.Bars[B].DrumPhrase = LPlanB.Bars[B].DrumPhrase, 'Pass 4 deterministic replay');
    Require(LPlan.Bars[B].GroovePattern = LPlanB.Bars[B].GroovePattern, 'Pass 5 deterministic replay');
    Require(LPlan.Bars[B].Voicing = LPlanB.Bars[B].Voicing, 'Pass 6 deterministic replay');
  end;

  // Explicit operator bar pins on Passes 4, 5, 6
  SetLength(LPins, 3);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 3;
  LPins[0].DrumPhraseToken := 'drum_fill_big';
  LPins[0].GroovePatternToken := 'gp_fill_0';
  LPins[1] := Default(TProductionBarPin);
  LPins[1].BarIndex := 5;
  LPins[1].GroovePatternToken := 'gp_core_1';
  LPins[1].VoicingToken := 'voic_palm_dyad';
  LPins[2] := Default(TProductionBarPin);
  LPins[2].BarIndex := 6;
  LPins[2].VoicingToken := 'voic_pedal_drone';

  LPinned := SolveWfcProductionPlan(12, LProfRock, 9999, LPins, LCorpRock);
  Require(LPinned.Solved, 'Pinned Pass 4-6 Graph 2 must solve');
  Require(LPinned.Bars[3].DrumPhrase = dprFillBig, 'Bar 3 drum_phrase pin honored');
  Require(LPinned.Bars[3].GroovePattern = pgkFill0, 'Bar 3 groove_pattern pin honored');
  Require(LPinned.Bars[3].GroovePatternIndex = 2, 'Bar 3 gp_fill_0 mapped to DrumPatterns[2]');
  Require(LPinned.Bars[5].GroovePattern = pgkCore1, 'Bar 5 gp_core_1 pin honored');
  Require(LPinned.Bars[5].GroovePatternIndex = 1, 'Bar 5 gp_core_1 mapped to DrumPatterns[1]');
  Require(LPinned.Bars[5].Voicing = pvrPalmDyad, 'Bar 5 voicing_role pin honored');
  Require(LPinned.Bars[6].Voicing = pvrPedalDrone, 'Bar 6 voicing_role pin honored');
  // Neighbors of pinned Bar 3 fill must not be fills!
  Require(not (LPinned.Bars[2].DrumPhrase in [dprFillLight, dprFillBig]), 'Bar 2 before pinned fill must not be a fill');
  Require(not (LPinned.Bars[4].DrumPhrase in [dprFillLight, dprFillBig]), 'Bar 4 after pinned fill must not be a fill');
end;

procedure TestGraph2ToGraph3MultiResolutionLinkage;
var
  LProf: TAcousticProfile;
  LProd: TProductionPlan;
  LPins: TProductionBarPins;
  LOpts: TPhraseGraphOptions;
  LPhr: TPhrasePlan;
  LSeed, P, B, LViolDrop, LViolFill: Integer;
  LHasDrop, LHasFillBig: Boolean;
begin
  WriteLn('--- Test 2: Graph 2 <-> Graph 3 Native RequireMappedFromPass Multi-Res Linkage ---');
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.Grit01 := 0.65;
  LProf.DrumPresence01 := 0.75;

  // Pin Bar 4 = arc_drop (Phrase 2) and Bar 7 = drum_fill_big (Phrase 3)
  SetLength(LPins, 2);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 4;
  LPins[0].ArcToken := 'arc_drop';
  LPins[1] := Default(TProductionBarPin);
  LPins[1].BarIndex := 7;
  LPins[1].ArcToken := 'arc_peak';
  LPins[1].DrumPhraseToken := 'drum_fill_big';

  LProd := SolveWfcProductionPlan(16, LProf, 5150, LPins, DefaultLearnedProductionCorpus);
  Require(LProd.Solved, 'Graph 2 with drop + fill_big pins must solve');

  LViolDrop := 0;
  LViolFill := 0;
  for LSeed := 300 to 319 do
  begin
    LOpts := DefaultPhraseGraphOptions(16, Cardinal(LSeed), LProf, LProd);
    LPhr := SolvePhrasePlan(LOpts);
    Require(LPhr.Solved and (Length(LPhr.Phrases) = 8), '3-pass linked Graph 3 must solve 8 phrases');
    Require(Pos('bar_ctx[16@1]', LPhr.GraphShape) > 0, 'GraphShape must reflect pitch-1->pitch-2 multi-res layout');

    for P := 0 to 7 do
    begin
      LHasDrop := False;
      LHasFillBig := False;
      for B := P * 2 to Min(15, P * 2 + 1) do
      begin
        if LProd.Bars[B].Arc = pakDrop then LHasDrop := True;
        if LProd.Bars[B].DrumPhrase = dprFillBig then LHasFillBig := True;
      end;
      if LHasDrop and ((LPhr.Phrases[P].Role in [prSoloFlurry, prMotifB, prArpCounter, prRiffUnison]) or
                       (LPhr.Phrases[P].Density in [pcdDrivingPeak, pcdLyricalHook])) then
        Inc(LViolDrop);
      if LHasFillBig and ((LPhr.Phrases[P].Role = prSoloFlurry) or (LPhr.Phrases[P].Density = pcdDrivingPeak)) then
        Inc(LViolFill);
    end;
  end;
  WriteLn(Format('  2A 20x8-phrase linked solves: dropViol=%d fillBigViol=%d', [LViolDrop, LViolFill]));
  Require(LViolDrop = 0, 'RequireMappedFromPass must forbid flurry/peak density over arc_drop bars');
  Require(LViolFill = 0, 'RequireMappedFromPass must make solo_flurry & driving_peak yield over drum_fill_big');
end;

procedure TestGraph4TwoDimensionalRhythmLattice;
var
  LCorpRock, LCorpLofi: TLearnedProductionCorpus;
  LProfRock, LProfLofi: TAcousticProfile;
  LPlanRock, LPlanLofi: TProductionPlan;
  LReq: TRhythmBarRequest;
  LSol, LSolB: TRhythmBarSolution;
  B, S, LTotalLimbViol, LTotalChokeViol, LTotalTomOrderViol, LTotalBassLockViol: Integer;
  LRockHits, LLofiHits, LTotalToms, LTotalBassLocks, LSolvedBars: Integer;
begin
  WriteLn('--- Test 3: Graph 4 2D Linked Rhythm-Section WFC Lattice (8x4) ---');
  LCorpRock := MakeTestCorpusWithPatterns(False);
  LCorpLofi := MakeTestCorpusWithPatterns(True);

  LProfRock := DefaultAcousticProfile;
  LProfRock.Valid := True;
  LProfRock.TimbreFamily := atfRockGuitar;
  LProfRock.DrumPresence01 := 0.82;
  LProfRock.CymbalWash01 := 0.42;
  LProfRock.DrumDynContrast01 := 0.68;

  LProfLofi := DefaultAcousticProfile;
  LProfLofi.Valid := True;
  LProfLofi.TimbreFamily := atfCleanPlucked;
  LProfLofi.DrumPresence01 := 0.50;
  LProfLofi.CymbalWash01 := 0.12;
  LProfLofi.DrumDynContrast01 := 0.45;

  LPlanRock := SolveWfcProductionPlan(32, LProfRock, 4040, nil, LCorpRock);
  LPlanLofi := SolveWfcProductionPlan(16, LProfLofi, 5050, nil, LCorpLofi);

  LTotalLimbViol := 0;
  LTotalChokeViol := 0;
  LTotalTomOrderViol := 0;
  LTotalBassLockViol := 0;
  LTotalToms := 0;
  LTotalBassLocks := 0;
  LRockHits := 0;
  LSolvedBars := 0;

  for B := 0 to 31 do
  begin
    LReq := DefaultRhythmBarRequest;
    LReq.Seed := 4040;
    LReq.GlobalBarIndex := B;
    LReq.BarIndex := B;
    LReq.BarPlan := LPlanRock.Bars[B];
    LReq.Profile := LProfRock;
    LReq.Learned := LCorpRock;
    LReq.HasLearnedGroove := True;
    LReq.SectionEntry := (B = 0) or ((B mod 8) = 0);
    LReq.IsRockTrack := True;

    LSol := SolveWfcRhythmBar(LReq);
    if LSol.Solved then Inc(LSolvedBars);
    Inc(LTotalLimbViol, LSol.LimbCollisions);
    Inc(LTotalToms, LSol.TomCount);
    Inc(LTotalBassLocks, LSol.BassKickLockedCount);
    Inc(LRockHits, LSol.KickCount + LSol.SnareMainCount + LSol.SnareGhostCount + LSol.TomCount + LSol.HatCount);

    // Verify 0 tom+hat collisions, open-hat <= 1 & physical choke, descending tom contour, bass-kick accent lock
    Require(LSol.OpenHatCount <= 1, Format('Bar %d open hat ceiling <= 1 (got %d)', [B, LSol.OpenHatCount]));
    for S := 0 to 7 do
    begin
      if (LSol.Snare[S] in [rstTomHi, rstTomMid, rstTomFloor]) and (LSol.Hat[S] <> rhtRest) then
        Inc(LTotalLimbViol);
      if (S < 7) and (LSol.Hat[S] = rhtOpen) and (LSol.Hat[S + 1] in [rhtOpen, rhtCrash]) then
        Inc(LTotalChokeViol);
      if (S < 7) and (LSol.Snare[S] = rstTomMid) and (LSol.Snare[S + 1] = rstTomHi) then
        Inc(LTotalTomOrderViol);
      if (S < 7) and (LSol.Snare[S] = rstTomFloor) and (LSol.Snare[S + 1] in [rstTomHi, rstTomMid]) then
        Inc(LTotalTomOrderViol);
      if (LSol.Kick[S] = rktAccent) and (not (LSol.Bass[S] in [rbtRoot, rbtAccent])) then
        Inc(LTotalBassLockViol);
    end;

    // Determinism check on first 4 bars
    if B < 4 then
    begin
      LSolB := SolveWfcRhythmBar(LReq);
      for S := 0 to 7 do
      begin
        Require(LSol.Bass[S] = LSolB.Bass[S], 'Graph 4 Bass determinism');
        Require(LSol.Kick[S] = LSolB.Kick[S], 'Graph 4 Kick determinism');
        Require(LSol.Snare[S] = LSolB.Snare[S], 'Graph 4 Snare determinism');
        Require(LSol.Hat[S] = LSolB.Hat[S], 'Graph 4 Hat determinism');
      end;
    end;
  end;

  // Sparse Lo-Fi density conservation check
  LLofiHits := 0;
  for B := 0 to 15 do
  begin
    LReq := DefaultRhythmBarRequest;
    LReq.Seed := 5050;
    LReq.GlobalBarIndex := B;
    LReq.BarIndex := B;
    LReq.BarPlan := LPlanLofi.Bars[B];
    LReq.Profile := LProfLofi;
    LReq.Learned := LCorpLofi;
    LReq.HasLearnedGroove := True;
    LReq.SectionEntry := (B = 0);
    LReq.IsRockTrack := False;
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.LimbCollisions = 0), 'Lo-fi bar must solve with 0 limb collisions');
    Inc(LLofiHits, LSol.KickCount + LSol.SnareMainCount + LSol.SnareGhostCount + LSol.TomCount + LSol.HatCount);
  end;

  WriteLn(Format('  3A 32-bar Rock Graph 4: solved=%d/32 limbViol=%d chokeViol=%d tomOrderViol=%d bassLockViol=%d toms=%d bassLocks=%d avgHits=%.2f/bar',
    [LSolvedBars, LTotalLimbViol, LTotalChokeViol, LTotalTomOrderViol, LTotalBassLockViol, LTotalToms, LTotalBassLocks, LRockHits / 32.0]));
  WriteLn(Format('  3B 16-bar LoFi Graph 4: avgHits=%.2f/bar (distinctly sparser than Rock %.2f/bar)',
    [LLofiHits / 16.0, LRockHits / 32.0]));

  Require(LSolvedBars = 32, 'All 32 Rock bars must solve via Graph 4 WFC');
  Require(LTotalLimbViol = 0, 'ZERO tom+hat limb collisions permitted');
  Require(LTotalChokeViol = 0, 'ZERO open-hat choke violations permitted');
  Require(LTotalTomOrderViol = 0, 'ZERO ascending tom contour violations permitted');
  Require(LTotalBassLockViol = 0, 'ZERO bass-kick vertical accent lock violations permitted');
  Require(LTotalToms >= 2, 'Big turnaround fills must produce descending toms');
  Require(LTotalBassLocks >= 20, 'Vertical bass-kick WFC coupling must lock kick accents to bass attacks');
  Require((LRockHits / 32.0 >= 7.5) and (LRockHits / 32.0 <= 13.5), 'Rock average hit density conserved naturally');
  Require((LLofiHits / 16.0 >= 3.0) and (LLofiHits / 16.0 < (LRockHits / 32.0) - 2.0),
    'Sparse Lo-Fi hit density must stay distinctly sparser than Rock via universal RequireValueQuota');
end;

procedure TestJointBarSelection;
var
  Grid: TProposedMusicalGrid;
  P, Left, Right, Pooled: TLearnedProductionCorpus;
  I, S, Bar, H, B, Releases: Integer;
  Profile: TAcousticProfile;
  UnknownWeight: Double;
  BarPlan: TProductionBarPlan;
begin
  { Same drums in all four bars. The second changes only the harmony,
    the third only the bass and the last cuts the first chord short. }
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 32);
  SetLength(Grid.Known, 32);
  SetLength(Grid.Drums, 32);
  SetLength(Grid.ChordReleases, 32);
  for I := 0 to 31 do
  begin
    S := I mod 8;
    Bar := I div 8;
    Grid.Known[I] := True;
    if S = 0 then Grid.Drums[I][0] := 118;
    if S = 4 then Grid.Drums[I][0] := 88;
    if S in [2, 6] then Grid.Drums[I][1] := 105;
    SetLength(Grid.Frames[I], 2);
    with Grid.Frames[I][0] do
    begin
      SetLength(Tones, 1);
      Tones[0].Pitch := 45;
      Tones[0].Velocity := 84;
      if (S = 0) or ((Bar = 2) and (S = 3)) then Action := caAttack
      else Action := caHold;
    end;
    with Grid.Frames[I][1] do
    begin
      SetLength(Tones, 2);
      Tones[0].Pitch := 57;
      Tones[0].Velocity := 92;
      Tones[1].Pitch := 64;
      Tones[1].Velocity := 78;
      if (S = 0) or ((Bar = 1) and (S = 3)) then Action := caAttack
      else Action := caHold;
    end;
  end;
  Grid.ChordReleases[31] := 52;
  P := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile, 'joint');
  Require(P.Valid and (P.SourceBarCount = 4) and (Length(P.DrumPatterns) = 4),
    'Identical drum lanes swallowed a chord, bass or release change');
  H := 0;
  B := 0;
  Releases := 0;
  for I := 0 to High(P.DrumPatterns) do
    with P.DrumPatterns[I] do
    begin
      if ChordSteps[3] = 92 then Inc(H);
      if BassSteps[3] = 84 then Inc(B);
      if ChordReleases[7] = 52 then Inc(Releases);
    end;
  Require((H = 1) and (B = 1) and (Releases = 1), 'Lost the position of a measured change');
  Left := CopyLearnedProductionCorpus(P);
  Right := CopyLearnedProductionCorpus(P);
  SetLength(Left.DrumPatterns, 1);
  SetLength(Right.DrumPatterns, 1);
  Right.DrumPatterns[0] := Left.DrumPatterns[0];
  Right.DrumPatterns[0].ChordSteps[0] := 97;
  Pooled := BlendProductionCorpora([Left, Right], [1.0, 1.0]);
  Require(Length(Pooled.DrumPatterns) = 1, 'A small accent change split one rhythm');
  Right.DrumPatterns[0].BassCarryMask := Right.DrumPatterns[0].BassCarryMask xor 2;
  Pooled := BlendProductionCorpora([Left, Right], [1.0, 1.0]);
  Require(Length(Pooled.DrumPatterns) = 2, 'Window pooling lost a bass carry option');
  Right.DrumPatterns[0] := Left.DrumPatterns[0];
  Right.DrumPatterns[0].ChordSteps[0] := 0;
  Pooled := BlendProductionCorpora([Left, Right], [1.0, 1.0]);
  Require(Length(Pooled.DrumPatterns) = 2, 'Unknown chord became a confirmed attack');
  { Six equal analysis windows each start with two high ranked fills.
    The ordinary bars must reach the final core selection as well. }
  Left := CopyLearnedProductionCorpus(P);
  for I := 0 to High(Left.DrumPatterns) do
    Left.DrumPatterns[I].IsFill := I < 2;
  Pooled := BlendProductionCorpora([Left, Left, Left, Left, Left, Left],
    [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]);
  B := 0;
  for I := 0 to High(Pooled.DrumPatterns) do
    if not Pooled.DrumPatterns[I].IsFill then Inc(B);
  Require((Length(Pooled.DrumPatterns) = 4) and (B = 2),
    'High scoring fills hid every ordinary groove in the recording');

  { The same competition also occurs before there is a pool of windows.
    Sixteen bars, with the same kit and eight bass variations in each half.
    Truncating in input order would remove every second chord. }
  SetLength(Grid.Frames, 128);
  SetLength(Grid.Known, 128);
  SetLength(Grid.Drums, 128);
  SetLength(Grid.ChordAttacks, 128);
  Grid.ChordReleases := nil;
  for I := 0 to 127 do
  begin
    Bar := I div 8;
    S := I mod 8;
    Grid.Known[I] := True;
    Grid.Drums[I] := Grid.Drums[S];
    Grid.Frames[I] := Copy(Grid.Frames[S]);
    if (S = 0) or (S = Bar mod 8) then Grid.Frames[I][0].Action := caAttack
    else Grid.Frames[I][0].Action := caHold;
    if (Bar >= 8) and (S = 4) then
    begin
      Grid.Frames[I][1].Action := caAttack;
      Grid.ChordAttacks[I].Level := 140000;
    end;
  end;
  P := LearnProductionCorpusFromGrid(Grid, DefaultAcousticProfile, 'alternatives');
  Require((P.SourceBarCount = 16) and (Length(P.DrumPatterns) = 8),
    'Single window did not retain a full bank');
  H := 0;
  for I := 0 to High(P.DrumPatterns) do
    with P.DrumPatterns[I] do
      if ChordSteps[4] in [1..127] then
      begin
        Inc(H);
        Require(ChordAttacks[4].Level = 140000, 'Lost the later chord accent');
      end;
  Require(H = 4, 'Single window dropped one half of the recording');

  { The same harmony should survive when the analysis cannot support
    the kit. Discarding kit evidence must not imply measured rests. }
  Profile := DefaultAcousticProfile;
  Profile.Valid := True;
  Profile.DrumPresence01 := 0.12;
  Left := LearnProductionCorpusFromGrid(Grid, Profile, 'quiet');
  Require(Length(Left.DrumPatterns) > 0, 'Weak drums erased measured chord attacks');
  Require(not HasObservedKit(Left) and HasObservedKit(P), 'Auto kit needs an observed pattern');
  BarPlan := Default(TProductionBarPlan);
  for I := 0 to High(Left.DrumPatterns) do
    with Left.DrumPatterns[I] do
    begin
      Require((HitCount = 0) and not IsFill and (SilentSteps = 0), 'Kit evidence invented');
      Require(HasBassPocket and (ChordAttacks[4].Level = 140000), 'Lost pitched evidence');
      BarPlan.GroovePatternIndex := I;
      Require(not SelectedCorePattern(BarPlan, Left), 'Bass and chords became a drum template');
      Require((SelectedBassStep(BarPlan, Left, 0) > 0) and
        (SelectedChordStep(BarPlan, Left, 4) = 92), 'WFC lost the pitched bar');
    end;
  Pooled := BlendProductionCorpora([Left, P], [3.0, 1.0]);
  UnknownWeight := 0;
  H := 0;
  for I := 0 to High(Pooled.DrumPatterns) do
    with Pooled.DrumPatterns[I] do
      if HitCount = 0 then
      begin
        Inc(H);
        UnknownWeight := UnknownWeight + Weight;
      end;
  Require((H = 6) and (Abs(UnknownWeight - 0.75) < 1e-6),
    'Unknown percussion took votes from observed kits');
  Grid.ChordAttacks := nil;
  Left := LearnProductionCorpusFromGrid(Grid, Profile, 'unsupported');
  Require(Length(Left.DrumPatterns) = 0, 'Unmeasured placeholders became a groove');
  SetLength(Grid.LowBandLevels, Length(Grid.Frames));
  Grid.LowBandLevels[0] := 87000;
  Grid.SourceId := StringOfChar('a', 64);
  Grid.SourceOffset := 48000;
  Grid.SourceFrames := 1280100;
  Grid.SampleRate := 48000;
  SetLength(Grid.CellOffsets, 129);
  for I := 0 to 128 do Grid.CellOffsets[I] := 80 + 10000 * I;
  Left := LearnProductionCorpusFromGrid(Grid, Profile, 'measured bass');
  Require((Length(Left.DrumPatterns) = 1) and Left.DrumPatterns[0].KitUnknown and
    Left.DrumPatterns[0].HasBassPocket, 'Bass evidence requires no chord attack');
  Pooled := BlendProductionCorpora([Left, Left], [1.0, 1.0]);
  with Pooled.DrumPatterns[0].Example do
    Require((SourceId = Grid.SourceId) and (SampleRate = Grid.SampleRate) and
      (FirstFrame = 48080) and (EndFrame = 128080), 'Lost original recording coordinates');
  Grid.CellOffsets[5] := Grid.CellOffsets[4];
  Left := LearnProductionCorpusFromGrid(Grid, Profile, 'invalid clock');
  Require(Left.DrumPatterns[0].Example.SourceId = '', 'Invented a range from an invalid clock');
end;

procedure TestWindowGrooveCoverage;
var
  Left, Right, Pool: TLearnedProductionCorpus;
  I: Integer;

  procedure CheckPool(const ALeft, ARight, AExpected: Integer);
  var
    J, K, Count: Integer;
    Mass, AttackMass: Double;
    Seen: array[0..7, 0..1] of Boolean;
  begin
    Pool := BlendProductionCorpora([Left, Right], [ALeft, ARight]);
    Require(Length(Pool.DrumPatterns) = 8, 'Window selection discarded regular bars');
    for J := 0 to 7 do
      for K := 0 to 1 do Seen[J, K] := False;
    Count := 0;
    Mass := 0.0;
    AttackMass := 0.0;
    for J := 0 to High(Pool.DrumPatterns) do
      with Pool.DrumPatterns[J] do
      begin
        Mass := Mass + Weight;
        if ChordSteps[4] = 90 then
        begin
          Inc(Count);
          AttackMass := AttackMass + Weight;
          Require((ChordReleases[6] = 50) and (ChordAttacks[4].Level = 120000),
            'Lost the observed chord shape when selecting an example');
        end
        else
          Require((ChordSteps[4] = 128) and (ChordReleases[6] = 0) and
            (ChordAttacks[4].Level = 0), 'Transferred a chord attack into a hold');
        for K := 0 to 7 do
          if BassSteps[K] > 0 then
          begin
            Require(not Seen[K, Ord(ChordSteps[4] = 90)], 'Selected the same bar twice');
            Seen[K, Ord(ChordSteps[4] = 90)] := True;
          end;
      end;
    Require(Abs(Mass - 1.0) < 1e-8, 'Retained groove weights lost normalization');
    Require(Count = AExpected, 'Window ranking lost the observed balance of attacks and holds');
    if (Count > 0) and (Count < 8) then
      Require(Abs(AttackMass - ARight / (ALeft + ARight)) < 1e-8,
        'A second application of the window weights distorted the groove balance');
  end;
begin
  { Eight different bass entrances. Each one occurs with both chord rhythms.
    A small weight difference must not let one window occupy the whole bank. }
  Left := MakeTestCorpusWithPatterns(False);
  SetLength(Left.DrumPatterns, 8);
  for I := 0 to 7 do
  begin
    Left.DrumPatterns[I] := Left.DrumPatterns[0];
    with Left.DrumPatterns[I] do
    begin
      IsFill := False;
      HasBassPocket := True;
      BassSteps[0] := 0;
      BassSteps[I] := 89;
      ChordSteps[0] := 84;
      ChordSteps[4] := 128;
      ChordSteps[5] := 128;
      ChordSteps[6] := 128;
      Weight := 0.125;
    end;
  end;
  Right := CopyLearnedProductionCorpus(Left);
  for I := 0 to 7 do
    with Right.DrumPatterns[I] do
    begin
      ChordSteps[4] := 90;
      ChordAttacks[4].Level := 120000;
      ChordReleases[6] := 50;
    end;
  CheckPool(51, 49, 4);
  CheckPool(25, 75, 6);
  CheckPool(99, 1, 0);
  CheckPool(0, 1, 8);
  Require((Left.DrumPatterns[0].ChordSteps[4] = 128) and
    (Right.DrumPatterns[0].ChordSteps[4] = 90), 'Window selection mutated the inputs');
end;

procedure TestGrooveAnswersAndFillPins;
var
  Corpus: TLearnedProductionCorpus;
  Pins: TProductionBarPins;
  Plan: TProductionPlan;
  Seed, Answers, I: Integer;
begin
  Corpus := MakeTestCorpusWithPatterns(False);
  SetLength(Pins, 2);
  for I := 0 to 1 do
  begin
    Pins[I].BarIndex := I * 2;
    Pins[I].GroovePatternToken := 'gp_core_0';
  end;
  Answers := 0;
  for Seed := 1 to 12 do
  begin
    Plan := SolveWfcProductionPlan(4, DefaultAcousticProfile, Seed, Pins, Corpus);
    Require(Plan.Solved and (Plan.Bars[0].GroovePatternIndex = 0) and
      (Plan.Bars[2].GroovePatternIndex = 0), 'Outside groove pins moved');
    if Plan.Bars[1].GroovePatternIndex = 1 then Inc(Answers);
  end;
  Require(Answers > 0, 'Postprocessing erased every different middle groove');

  { An intro and fill on the same bar require the relaxed arc path.
    Relaxing that edge must not also erase spacing in the drum pass. }
  SetLength(Pins, 1);
  Pins[0] := Default(TProductionBarPin);
  Pins[0].BarIndex := 1;
  Pins[0].ArcToken := 'arc_intro';
  Pins[0].DrumPhraseToken := 'drum_fill_light';
  for Seed := 1 to 8 do
  begin
    Plan := SolveWfcProductionPlan(8, DefaultAcousticProfile, Seed, Pins, Corpus);
    Require(Plan.Solved and (Plan.Bars[1].DrumPhrase = dprFillLight) and
      (Plan.Bars[1].GroovePatternIndex = 2), 'Relaxed solve lost the fill or groove');
    for I := 1 to High(Plan.Bars) do
      Require(not ((Plan.Bars[I-1].DrumPhrase in [dprFillLight, dprFillBig]) and
        (Plan.Bars[I].DrumPhrase in [dprFillLight, dprFillBig])),
        'An unrelated relaxation allowed back-to-back fills');
  end;
  SetLength(Pins, 2);
  Pins[1] := Default(TProductionBarPin);
  Pins[1].BarIndex := 2;
  Pins[1].GroovePatternToken := 'gp_fill_0';
  Plan := SolveWfcProductionPlan(8, DefaultAcousticProfile, 37, Pins, Corpus);
  Require(Plan.Solved and (Plan.Bars[1].GroovePatternIndex = 2) and
    (Plan.Bars[2].GroovePatternIndex = 2) and
    (Plan.Bars[2].DrumPhrase in [dprFillLight, dprFillBig]) and
    not (Plan.Bars[0].DrumPhrase in [dprFillLight, dprFillBig]) and
    not (Plan.Bars[3].DrumPhrase in [dprFillLight, dprFillBig]),
    'A deliberately adjacent groove pin should affect only the requested pair');
end;

procedure TestJointPatternCapacity;
var
  A, B, Child, Next: TLearnedStyleGraph;
  Parents: array[0..1] of TLearnedStyleGraph;
  Plan: TProductionPlan;
  Pins: TProductionBarPins;
  I, FillCount, PatternIndex: Integer;
  Total: Double;
begin
  A := DefaultLearnedStyleGraph;
  A.Valid := True;
  A.ProductionCorpus := MakeTestCorpusWithPatterns(False);
  A.OrchestrationCorpus := MakeAuthoredOrchestrationCorpus('', '', '', pcRichStudio);
  A.OrchestrationCorpus.ArcAuxCooccur[0, 0] := 3;
  A.OrchestrationCorpus.ArcAuxCooccur[0, 1] := 1;
  SetLength(A.ProductionCorpus.DrumPatterns, 4);
  A.ProductionCorpus.DrumPatterns[3] := A.ProductionCorpus.DrumPatterns[2];
  for I := 0 to 3 do
  begin
    A.ProductionCorpus.DrumPatterns[I].HasBassPocket := True;
    A.ProductionCorpus.DrumPatterns[I].BassSteps[0] := 100 + I;
    A.ProductionCorpus.DrumPatterns[I].BassSteps[1] := 104;
    A.ProductionCorpus.DrumPatterns[I].Weight := 0.25;
  end;
  B := CopyLearnedStyleGraph(A);
  for I := 0 to 3 do
  begin
    B.ProductionCorpus.DrumPatterns[I].BassSteps[1] := 60;
    B.ProductionCorpus.DrumPatterns[I].BassCarryMask := 2;
  end;
  Parents[0] := A;
  Parents[1] := B;
  Child := BlendStyleGraphs(Parents, [1.0, 1.0]);
  Require(Child.OrchestrationCorpus.Valid and
    (Abs(Child.OrchestrationCorpus.ArcAuxCooccur[0, 0] - 0.75) < 1e-6),
    'Orchestration row must stay normalized in both runtimes');
  Require(Length(Child.ProductionCorpus.DrumPatterns) = 8, 'Discarded joint fills before reaching capacity');
  Parents[0] := Child;
  Next := BlendStyleGraphs(Parents, [1.0, 1.0]);
  Require(Length(Next.ProductionCorpus.DrumPatterns) = 8, 'Quota removed variants before shared-parent pooling');
  FillCount := 0;
  Total := 0;
  for I := 0 to 7 do
  begin
    if Next.ProductionCorpus.DrumPatterns[I].IsFill then Inc(FillCount);
    if Next.ProductionCorpus.DrumPatterns[I].BassCarryMask = 2 then
      Total := Total + Next.ProductionCorpus.DrumPatterns[I].Weight;
  end;
  Require((FillCount = 4) and (Abs(Total - 0.75) < 1e-6), 'Reblend changed fill coverage or identity weight');
  SetLength(Pins, 1);
  Pins[0].BarIndex := 3;
  Pins[0].DrumPhraseToken := 'drum_fill_big';
  Pins[0].GroovePatternToken := 'gp_fill_3';
  Plan := SolveWfcProductionPlan(12, DefaultAcousticProfile, 9999, Pins, Next.ProductionCorpus);
  Require(Plan.Solved and (Plan.FillPatternCount = 4) and (Plan.CorePatternCount = 4),
    'Pattern options did not reach the solved bar plan');
  PatternIndex := Plan.Bars[3].GroovePatternIndex;
  Require((PatternIndex >= 0) and Next.ProductionCorpus.DrumPatterns[PatternIndex].IsFill and
    (Plan.Bars[3].GroovePattern = pgkFill3), 'Fourth fill pin is not playable');
  for I := 0 to 7 do Next.ProductionCorpus.DrumPatterns[I].IsFill := False;
  Pins[0].DrumPhraseToken := 'drum_pocket_a';
  Pins[0].GroovePatternToken := 'gp_core_7';
  Plan := SolveWfcProductionPlan(12, DefaultAcousticProfile, 9999, Pins, Next.ProductionCorpus);
  Require(Plan.Solved and (Plan.CorePatternCount = 8) and
    (Plan.Bars[3].GroovePatternIndex = 7), 'Eighth core pin is not playable');
end;

procedure TestChordReleases(const Rate, Step: Integer; const ShortHold: Integer = 0);
var
  Cut, HoldFrames: Integer;
  Grid, Other: TProposedMusicalGrid;
  Clip: TAudioClip;
  Samples: TAudioSamples;
  I, Mode: Integer;
  Time, Body, Answer: Double;
begin
  HoldFrames := Step;
  if ShortHold > 0 then HoldFrames := ShortHold;
  Cut := Step + HoldFrames div 3;
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 4);
  SetLength(Grid.Known, 4);
  SetLength(Grid.CellOffsets, 5);
  for I := 0 to 3 do
  begin
    Grid.CellOffsets[I] := I * Step;
    Grid.Known[I] := True;
    SetLength(Grid.Frames[I], 2);
    with Grid.Frames[I][1] do
    begin
      if Odd(I) then Action := caHold else Action := caAttack;
      SetLength(Tones, 2);
      Tones[0].Pitch := 57;
      Tones[1].Pitch := 64;
      Tones[0].Velocity := 96;
      Tones[1].Velocity := 92;
    end;
  end;
  Grid.CellOffsets[4] := 4 * Step;
  SetLength(Samples, 8 * Step);
  for Mode := 0 to 5 do
  begin
    for I := 0 to 4 * Step - 1 do
    begin
      Time := I / Rate;
      Body := 0.22 * Sin(2 * Pi * 220 * Time) + 0.16 * Sin(2 * Pi * 330 * Time);
      Answer := 0;
      if (I >= Cut) and (I < Step + HoldFrames) then
      begin
        Answer := 0.45 * Sin(2 * Pi * 880 * Time);
        if (Mode in [0, 2, 4, 5]) or ((Mode = 3) and (I < Cut + HoldFrames div 6)) then
          Body := 0;
      end;
      if Mode = 5 then
      begin
        Body := Body * 0.1;
        Answer := Answer * 0.1;
      end;
      Samples[2 * I] := Body + Answer;
      Samples[2 * I + 1] := Answer - Body;
    end;
    Grid.Known[1] := Mode <> 2;
    Grid.CellOffsets[2] := Step + HoldFrames;
    if Mode = 4 then
    begin
      { A tie has no attack to measure after a collapsed step. }
      Grid.CellOffsets[2] := Step;
      Grid.Frames[2][1].Action := caHold;
    end
    else Grid.Frames[2][1].Action := caAttack;
    Clip := TAudioClip.Create(Rate, 2, Samples);
    try
      MeasureBackingPerformance(Clip, Grid);
    finally
      Clip.Free;
    end;
    Require(Length(Grid.ChordReleases) = 4, 'Chord release clock');
    for I := 0 to 3 do
      if (I = 1) and (Mode in [0, 5]) then
      begin
        Require(Grid.ChordReleases[I] = 33, 'Lost chord cutoff under a moving answer');
        Other := CopyProposedMusicalGrid(Grid);
        Other.ChordReleases[I] := 0;
        Require(Grid.ChordReleases[I] = 33, 'Shared release evidence between grids');
      end
      else
        Require(Grid.ChordReleases[I] = 0, 'Cut a sustained chord or crossed a missing step');
  end;
end;

procedure TestChordAttack(const Step: Integer);
const
  Rate = 48000;
var
  Samples: TAudioSamples;
  Clip: TAudioClip;
  Grid, CopyGrid: TProposedMusicalGrid;
  Mode, I, LowStart, HighStart, Reference: Integer;
  V: Double;
begin
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 2);
  SetLength(Grid.Known, 2);
  SetLength(Grid.CellOffsets, 3);
  Grid.CellOffsets[1] := Step;
  Grid.CellOffsets[2] := 2 * Step;
  SetLength(Grid.Frames[1], 2);
  SetLength(Grid.Frames[1][1].Tones, 2);
  SetLength(Samples, Step * 4);
  Reference := 0;
  for Mode := 0 to 7 do
  begin
    LowStart := Step;
    HighStart := Step + 1200;
    if Mode = 1 then
    begin
      LowStart := Step + 1200;
      HighStart := Step;
    end;
    if Mode = 2 then HighStart := Step;
    if Mode = 3 then
    begin
      LowStart := 0;
      HighStart := 0;
    end;
    if Mode = 4 then HighStart := Step + 3840;
    Grid.Known[1] := Mode <> 5;
    Grid.Frames[1][1].Action := caAttack;
    if Mode = 6 then Grid.Frames[1][1].Action := caHold;
    for I := 0 to 2 * Step - 1 do
    begin
      V := 0;
      if I >= LowStart then V := 0.19 * Sin(2 * Pi * 220 * I / Rate);
      if I >= HighStart then V := V + 0.19 * Sin(2 * Pi * 660 * I / Rate);
      if Mode = 7 then V := V * 0.5;
      Samples[2 * I] := V;
      Samples[2 * I + 1] := -V;
    end;
    Clip := TAudioClip.Create(Rate, 2, Samples);
    try
      MeasureBackingPerformance(Clip, Grid);
    finally
      Clip.Free;
    end;
    Require((Length(Grid.ChordAttacks) = 2) and (Grid.ChordAttacks[0].Level = 0),
      'Chord attack clock or missing step');
    with Grid.ChordAttacks[1] do
    begin
      if Mode = 0 then Reference := Level;
      if Mode in [3, 5, 6] then Require(Level = 0, 'Invented fresh chord power')
      else Require(Level > 0, 'Lost a measured chord');
      case Mode of
        0, 7: Require(Abs(SpreadMS - 25) <= 5, 'Lost low-first attack');
        1: Require(Abs(SpreadMS + 25) <= 5, 'Lost high-first attack');
      else
        Require(SpreadMS = 0, 'Invented strum on simultaneous, unrelated or missing tones');
      end;
      if Mode = 7 then
        Require(Abs(2 * Level - Reference) <= 2, 'Attack level failed to follow the source');
    end;
    CopyGrid := CopyProposedMusicalGrid(Grid);
    CopyGrid.ChordAttacks[1].Level := 123;
    Require(Grid.ChordAttacks[1].Level <> 123, 'Shared chord attack buffer');
  end;
end;

procedure TestHatEnvelope;
const
  Rate = 48000;
  Step = Rate div 3;
var
  Grid, Other: TProposedMusicalGrid;
  Clip: TAudioClip;
  Samples: TAudioSamples;
  I, Seed, Mode: Integer;
  Time, Envelope, Signal: Double;
  Expected: THatDecay;
begin
  Grid := Default(TProposedMusicalGrid);
  SetLength(Grid.Frames, 2);
  SetLength(Grid.Known, 2);
  SetLength(Grid.Drums, 2);
  SetLength(Grid.CellOffsets, 3);
  Grid.CellOffsets[1] := Step;
  Grid.CellOffsets[2] := 2 * Step;
  Grid.Known[0] := True;
  Grid.Drums[0][2] := 60;
  SetLength(Samples, Step * 4);
  for Mode := 0 to 10 do
  begin
    Seed := 37;
    Grid.Known[1] := Mode <> 5;
    Grid.Drums[1][2] := 72;
    if Mode = 6 then Grid.Drums[1][2] := 0;
    Grid.Drums[1][1] := 0;
    if Mode = 7 then Grid.Drums[1][1] := 105;
    for I := 0 to 2 * Step - 1 do
    begin
      Time := (I - Step) / Rate - 0.030;
      Seed := (Seed * 16807) mod 65521;
      Envelope := 0;
      if Time >= 0 then
        case Mode of
          1: Envelope := Exp(-Time / 0.018);
          2: Envelope := 1;
          3: begin
            Envelope := Exp(-Time / 0.014);
            if Time >= 0.080 then Envelope := Envelope + 0.65 * Exp(-(Time - 0.080) / 0.03);
          end;
        else
          Envelope := Exp(-Time / 0.100);
        end;
      Signal := (Seed / 65521 - 0.5) * Envelope;
      if Mode = 4 then
        Signal := 0.15 * Envelope * (Sin(2 * Pi * 7200 * Time) + Sin(2 * Pi * 11000 * Time));
      if Mode = 8 then Signal := 0.03 * Signal;
      if Mode = 9 then Signal := 0;
      Samples[I * 2] := Signal;
      Samples[I * 2 + 1] := -Signal;
    end;
    if Mode = 10 then Clip := TAudioClip.Create(22050, 2, Samples)
    else Clip := TAudioClip.Create(Rate, 2, Samples);
    try
      Grid.HatDecays := MeasureHatDecays(Clip, Grid);
    finally
      Clip.Free;
    end;
    Expected := hdUnknown;
    if Mode in [0, 8] then Expected := hdRinging;
    if Mode = 1 then Expected := hdShort;
    Require((Length(Grid.HatDecays) = 2) and (Grid.HatDecays[0] = hdUnknown) and
      (Grid.HatDecays[1] = Expected), Format('Top-lane decay mode %d got %d',
      [Mode, Ord(Grid.HatDecays[1])]));
    Other := CopyProposedMusicalGrid(Grid);
    Other.HatDecays[1] := hdUnknown;
    Require(Grid.HatDecays[1] = Expected, 'Hat evidence shared between grids');
  end;
end;

procedure TestRepeatedBassChoices;
var
  Request: TRhythmBarRequest;
  Solution: TRhythmBarSolution;
  I, Holds, Attacks: Integer;
begin
  Request := DefaultRhythmBarRequest;
  Request.HasLearnedGroove := True;
  Request.Learned.Valid := True;
  Request.Learned.HasLearnedGroove := True;
  Request.BarPlan.GroovePatternIndex := 0;
  Require(not SelectedBassCarry(Request.BarPlan, Request.Learned, 3), 'Unknown pocket offered hold');
  SetLength(Request.Learned.DrumPatterns, 1);
  Request.Learned.DrumPatterns[0].HasBassPocket := True;
  for I := 0 to 7 do Request.Learned.DrumPatterns[0].BassSteps[I] := 104;
  Request.Learned.DrumPatterns[0].BassSteps[3] := 62;
  Request.Learned.DrumPatterns[0].BassCarryMask := 8;
  Request.AllowKick := False;
  Holds := 0;
  Attacks := 0;
  for I := 1 to 24 do
  begin
    Request.Seed := I;
    Solution := SolveWfcRhythmBar(Request);
    Require(Solution.Solved, 'Optional sustain blocked the bar');
    Require(Solution.Bass[2] in [rbtRoot, rbtAccent], 'Unmarked attack changed');
    case Solution.Bass[3] of
      rbtHold: Inc(Holds);
      rbtRoot, rbtAccent: Inc(Attacks);
      else Require(False, 'Repeat became silence');
    end;
  end;
  Require((Holds > 0) and (Attacks > 0), 'Repeated pitch did not offer both choices');
  Request.Learned.DrumPatterns[0].BassSteps[2] := 0;
  Require(not SelectedBassCarry(Request.BarPlan, Request.Learned, 3), 'Sustained across silence');
end;

procedure TestSelectedDrumDynamics;
var
  LReq: TRhythmBarRequest;
begin
  LReq := DefaultRhythmBarRequest;
  LReq.HasLearnedGroove := True;
  LReq.Learned.Valid := True;
  LReq.Learned.HasLearnedGroove := True;
  SetLength(LReq.Learned.DrumPatterns, 2);
  LReq.BarPlan.DrumPhrase := dprPocketA;
  LReq.BarPlan.GroovePatternIndex := 0;
  LReq.Learned.DrumStepProb[1, 2] := 0.5;
  LReq.Learned.DrumStepProb[1, 6] := 0.5;
  LReq.Learned.DrumStepVel[1, 2] := 100 / 127;
  LReq.Learned.DrumStepVel[1, 6] := 100 / 127;
  LReq.Learned.DrumPatterns[0].Steps[1, 2] := 92;
  LReq.Learned.DrumPatterns[0].Steps[1, 6] := 108;
  LReq.Learned.DrumPatterns[1].Steps[1, 2] := 108;
  LReq.Learned.DrumPatterns[1].Steps[1, 6] := 92;
  Require((SelectedDrumVelocityOffset(LReq, 1, 2) = -8) and
    (SelectedDrumVelocityOffset(LReq, 1, 6) = 8), 'Rising snare pair');
  LReq.BarPlan.GroovePatternIndex := 1;
  Require((SelectedDrumVelocityOffset(LReq, 1, 2) = 8) and
    (SelectedDrumVelocityOffset(LReq, 1, 6) = -8), 'Falling snare pair at identical step means');
  LReq.Learned.DrumStepProb[0, 2] := 0.25;
  LReq.Learned.DrumStepVel[0, 2] := 105 / 127;
  Require(SelectedDrumVelocityOffset(LReq, 0, 2) = 0, 'No local kick observation');
  LReq.Learned.DrumPatterns[1].Steps[0, 2] := 64;
  Require(SelectedDrumVelocityOffset(LReq, 0, 2) = 0, 'Ghost evidence cannot retune a main attack');
  LReq.Learned.DrumPatterns[1].Steps[0, 2] := 95;
  Require(SelectedDrumVelocityOffset(LReq, 0, 2) = -10, 'Kick uses its own measured contour');
  LReq.Learned.DrumStepVel[0, 2] := 0;
  Require(SelectedDrumVelocityOffset(LReq, 0, 2) = 0, 'Missing aggregate velocity');
  LReq.KitRestMask := 1 shl 2;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Kit rest');
  LReq.KitRestMask := 0;
  LReq.Learned.DrumPatterns[1].SilentSteps := 1 shl 2;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Confirmed silence');
  LReq.Learned.DrumPatterns[1].SilentSteps := 0;
  LReq.HasPinnedSteps := True;
  LReq.PinnedSteps[2] := True;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Step pin');
  LReq.HasPinnedSteps := False;
  LReq.BarPlan.Pinned := True;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Bar pin');
  LReq.BarPlan.Pinned := False;
  LReq.BarPlan.DrumPhrase := dprFillLight;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Planned fill');
  LReq.BarPlan.DrumPhrase := dprPocketA;
  LReq.Learned.DrumPatterns[1].IsFill := True;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Measured fill');
  LReq.BarPlan.GroovePatternIndex := -1;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Unknown pattern');
  LReq.BarPlan.GroovePatternIndex := 0;
  LReq.HasLearnedGroove := False;
  Require(SelectedDrumVelocityOffset(LReq, 1, 2) = 0, 'Learned groove disabled');
end;

procedure TestQuietKit;
var
  Corpus: TLearnedProductionCorpus;
  Profile: TAcousticProfile;
  Plan: TProductionPlan;
  R: TRhythmBarRequest;
  Sol, RepeatSol: TRhythmBarSolution;
  Seen, Skipped, I, S, N: Integer;
  procedure CheckSilent(const AWhy: String);
  begin
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.KickCount + Sol.SnareMainCount + Sol.SnareGhostCount +
      Sol.TomCount + Sol.HatCount = 0), AWhy);
  end;
begin
  Corpus := MakeTestCorpusWithPatterns(True);
  SetLength(Corpus.DrumPatterns, 1);
  Corpus.DrumPatterns[0].HitCount := 8;
  Corpus.DrumPatterns[0].SilentSteps := 1 shl 3;
  Profile := DefaultAcousticProfile;
  Profile.Valid := True;
  Profile.DrumPresence01 := 0.13;
  Plan := SolveWfcProductionPlan(16, Profile, 2026, nil, Corpus);
  Require(Plan.Solved, 'Quiet production plan');
  N := 0;
  for I := 0 to High(Plan.Bars) do
    with Plan.Bars[I] do
    begin
      Require(MeasuredKitOnly = (GroovePatternIndex = 0), 'Wrong quiet pattern eligibility');
      if MeasuredKitOnly then
      begin
        Require(DrumDensityPercent > 0, 'Lost a measured pattern to the global gate');
        Inc(N);
      end
      else Require(DrumDensityPercent = 0, 'Enabled an unmeasured quiet bar');
    end;
  Require(N > 0, 'No selected patterns in quiet production plan');
  Profile.DrumPresence01 := 0.20;
  Plan := SolveWfcProductionPlan(16, Profile, 2026, nil, Corpus);
  for I := 0 to High(Plan.Bars) do
    Require(not Plan.Bars[I].MeasuredKitOnly, 'Changed the normal kit at the threshold');

  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned := Corpus;
  R.BarPlan.MeasuredKitOnly := True;
  R.BarPlan.GroovePatternIndex := 0;
  R.BarPlan.DrumDensityPercent := 55;
  R.BarPlan.DrumPhrase := dprFillBig;
  R.SectionEntry := True;
  R.AllowCrash := True;
  R.AllowToms := True;
  R.KitRestMask := 1;
  Seen := 0;
  Skipped := 0;
  for I := 1 to 32 do
  begin
    R.Seed := I;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.LimbCollisions = 0) and (Sol.KitRestMask = 9),
      'Quiet kit ignored a window, invented silence or used fallback');
    RepeatSol := SolveWfcRhythmBar(R);
    for S := 0 to 7 do
    begin
      Require((Sol.Kick[S] = RepeatSol.Kick[S]) and (Sol.Snare[S] = RepeatSol.Snare[S]) and
        (Sol.Hat[S] = RepeatSol.Hat[S]), 'Quiet kit replay');
      Require((Sol.Kick[S] = rktRest) or ((S = 4) and (Sol.Kick[S] = rktSoft)),
        'Kick displaced or added on a quiet bar');
      Require((Sol.Snare[S] = rstRest) or ((S in [2, 6]) and (Sol.Snare[S] = rstGhost)),
        'Fill overrode measured snare');
      Require((Sol.Hat[S] = rhtRest) or ((S in [2, 4, 6]) and (Sol.Hat[S] = rhtClosed)),
        'Cymbal overrode measured hat');
    end;
    if Sol.Kick[4] = rktRest then Skipped := Skipped or 1 else Seen := Seen or 1;
    if Sol.Snare[2] = rstRest then Skipped := Skipped or 2 else Seen := Seen or 2;
    if Sol.Hat[6] = rhtRest then Skipped := Skipped or 4 else Seen := Seen or 4;
  end;
  Require((Seen = 7) and (Skipped = 7), 'Quiet strike or rest unreachable');
  R.AllowKick := False;
  R.AllowSnare := False;
  R.AllowHat := False;
  CheckSilent('Muted quiet kit');
  R.AllowKick := True;
  R.AllowSnare := True;
  R.AllowHat := True;
  R.BarPlan.GroovePatternIndex := -1;
  CheckSilent('Substitute pattern leaked in');
  R.BarPlan.GroovePatternIndex := 0;
  R.HasLearnedGroove := False;
  CheckSilent('Disabled groove');
  R.HasLearnedGroove := True;
  R.KitRestMask := 255;
  CheckSilent('Locked kit entrance');
  WriteLn('PASS quiet percussion, optional local hits, explicit mutes and replay');
end;

procedure TestLocalSnareCounts;
var
  R: TRhythmBarRequest;
  Sol, Replay: TRhythmBarSolution;
  S, Seed, Fewest, Most, Hits: Integer;
begin
  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned.Valid := True;
  R.Learned.HasLearnedGroove := True;
  R.Learned.DrumBarDensity[1] := 2;
  R.Learned.DrumStepProb[0, 0] := 0.8;
  R.Learned.DrumStepProb[1, 2] := 0.8;
  R.Learned.DrumStepProb[1, 6] := 0.8;
  R.Learned.DrumStepProb[1, 0] := 0.2;
  R.Learned.DrumStepProb[1, 4] := 0.2;
  SetLength(R.Learned.DrumPatterns, 2);
  R.Learned.DrumPatterns[0].Steps[0, 0] := 112;
  R.Learned.DrumPatterns[1].Steps[0, 0] := 112;
  R.Learned.DrumPatterns[1].Steps[1, 4] := 92;
  R.BarPlan.Arc := pakPulse;
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.DrumPhrase := dprPocketA;
  R.BarPlan.DrumDensityPercent := 100;
  R.BarPlan.GroovePattern := pgkCore1;
  R.BarPlan.GroovePatternIndex := 1;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.SnareMainCount = 1),
    'Single snare proposal became the corpus-wide two attacks');
  for S := 0 to 3 do R.Learned.DrumPatterns[1].Steps[1, 2*S] := 104;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.AttemptUsed = 0) and (Sol.SnareMainCount = 4) and
    (Sol.Snare[0] = rstBackbeat), 'Downbeat snare and kick cannot coexist in the learned bar');
  R.KitRestMask := 1 shl 4;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.SnareMainCount = 3) and (Sol.Snare[4] = rstRest),
    'An excluded snare attack migrated to another step');
  R.KitRestMask := 0;
  R.BarPlan.GroovePattern := pgkCore0;
  R.BarPlan.GroovePatternIndex := 0;
  Fewest := 8;
  Most := 0;
  for Seed := 1 to 32 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Replay := SolveWfcRhythmBar(R);
    Require(Sol.Solved and Replay.Solved and (Sol.SnareMainCount <= 2),
      'Unknown snare lane exceeded the measured budget');
    for S := 0 to 7 do
      Require(Sol.Snare[S] = Replay.Snare[S], 'Unknown snare replay changed');
    Fewest := Min(Fewest, Sol.SnareMainCount);
    Most := Max(Most, Sol.SnareMainCount);
  end;
  Require((Fewest < 2) and (Most > 0) and (Fewest < Most),
    'Missing snare evidence forced silence or a fixed beat');
  R.HasPinnedSteps := True;
  R.PinnedSteps[3] := True;
  R.PinnedSnare[3] := rstBackbeat;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.Snare[3] = rstBackbeat), 'A pin must override a missing vote');

  { The corpus and selected bar agree at two positions. The remaining
    six still carry half as much corpus support. Check the preference
    across seeds without prescribing which collapse must move a hit. }
  R.HasPinnedSteps := False;
  R.BarPlan.GroovePattern := pgkCore1;
  R.BarPlan.GroovePatternIndex := 1;
  for S := 0 to 7 do
  begin
    R.Learned.DrumPatterns[1].Steps[1, S] := 0;
    R.Learned.DrumStepProb[1, S] := 0.3;
  end;
  R.Learned.DrumStepProb[1, 2] := 0.6;
  R.Learned.DrumStepProb[1, 6] := 0.6;
  R.Learned.DrumPatterns[1].Steps[1, 2] := 109;
  R.Learned.DrumPatterns[1].Steps[1, 6] := 118;
  Hits := 0;
  for Seed := 1 to 32 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.SnareMainCount = 2), 'Agreement changed the budget');
    for S := 0 to 7 do
      if (S in [2, 6]) and (Sol.Snare[S] in [rstBackbeat, rstRim]) then Inc(Hits);
  end;
  Require((Hits > 48) and (Hits < 64),
    'Agreed snare steps lost priority or became compulsory: ' + IntToStr(Hits));

  { Fifth-Review: Unidentified local snare lane + corroborated Graph 1 snare vote
    preserves corpus-supported backbeat while still honoring SilentSteps and
    keeping sparse/uncorroborated bars free to rest (zero forced quotas). }
  R.HasPinnedSteps := False;
  R.KitRestMask := 0;
  R.BarPlan.GroovePattern := pgkCore0;
  R.BarPlan.GroovePatternIndex := 0;
  for S := 0 to 7 do
  begin
    R.Learned.DrumStepProb[1, S] := 0.04;
    R.Learned.DrumPatterns[0].Steps[1, S] := 0;
    R.Graph1DrumVotes[1, S] := False;
  end;
  R.Learned.DrumStepProb[1, 2] := 0.26;
  R.Learned.DrumBarDensity[1] := 0.74;
  R.Learned.DrumPatterns[0].Steps[0, 0] := 112;
  R.Learned.DrumPatterns[0].Steps[2, 0] := 110;
  R.Learned.DrumPatterns[0].SilentSteps := 0;
  R.Graph1DrumVotes[1, 2] := True;
  Hits := 0;
  for Seed := 1 to 16 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.LimbCollisions = 0), 'Corroborated unresolved-snare bar solved');
    if Sol.Snare[2] <> rstRest then Inc(Hits);
  end;
  Require(Hits >= 8,
    Format('Corroborated Graph-1 snare backbeat must survive unresolved local snare lane (got %d/16)', [Hits]));
  R.Learned.DrumPatterns[0].SilentSteps := 1 shl 2;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.Snare[2] = rstRest),
    'Confirmed SilentSteps must override Graph-1 snare vote cleanly');
  R.Learned.DrumPatterns[0].SilentSteps := 0;
  R.Learned.DrumStepProb[1, 2] := 0.05;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.Snare[2] = rstRest),
    'Sub-threshold corpus snare probability must not fire even with Graph-1 vote');

  { Finding 8b: Unresolved local snare lane where Graph 1 corroborates TWO
    positive-evidence non-silent backbeats (e.g. step 2 = 0.26, step 6 = 0.11,
    corpus DrumBarDensity[1] = 0.74 < 1.35) raises the OPTIONAL ceiling from 1
    to 2 so BOTH corroborated hits can survive while keeping s_rest legal,
    SilentSteps authoritative, and sparse (LMaxProb[1] < 0.16) bars untouched. }
  R.Learned.DrumStepProb[1, 2] := 0.26;
  R.Learned.DrumStepProb[1, 6] := 0.11;
  R.Learned.DrumBarDensity[1] := 0.74;
  R.Learned.DrumPatterns[0].SilentSteps := 0;
  R.Graph1DrumVotes[1, 2] := True;
  R.Graph1DrumVotes[1, 6] := True;
  Hits := 0;
  for Seed := 1 to 16 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.LimbCollisions = 0), 'F8b: 2-hit corroborated unresolved snare solved');
    if (Sol.Snare[2] <> rstRest) and (Sol.Snare[6] <> rstRest) then Inc(Hits);
  end;
  Require(Hits >= 6,
    Format('F8b: Both corroborated backbeats (step 2 + step 6 >= 0.08) survive optional ceiling (got %d/16)', [Hits]));

  R.Learned.DrumPatterns[0].SilentSteps := 1 shl 6;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.Snare[6] = rstRest),
    'F8b: Confirmed SilentSteps on step 6 overrides Graph-1 corroboration cleanly');

  R.Learned.DrumPatterns[0].SilentSteps := 0;
  for S := 0 to 7 do R.Learned.DrumStepProb[1, S] := 0.05;
  Sol := SolveWfcRhythmBar(R);
  Require(Sol.Solved and (Sol.SnareMainCount = 0),
    'F8b: Sparse/drumless corpus (LMaxProb[1] < 0.16) stays cleanly drumless even with Graph-1 votes');
end;

procedure TestPhaseCUnresolvedSnareAndAdjacentContinuity;
var
  R: TRhythmBarRequest;
  Sol: TRhythmBarSolution;
  S, Seed, HitsNoPrev, HitsWithPrev: Integer;
begin
  { Phase C3: When a selected active bar has an unresolved local snare lane
    (Steps[1,0..7] = 0, SilentSteps = 0, KitUnknown = False) and the corpus has
    a recurring snare peak (e.g. step 2 = 0.26, step 6 = 0.13), normalized
    recurring salience keeps the backbeat audible even without Graph-1 votes
    while keeping s_rest legal, honoring SilentSteps/KitRestMask, and leaving
    drumless corpora strictly silent. }
  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned.Valid := True;
  R.Learned.HasLearnedGroove := True;
  R.Learned.DrumBarDensity[1] := 0.74;
  for S := 0 to 7 do
    R.Learned.DrumStepProb[1, S] := 0.02;
  R.Learned.DrumStepProb[1, 2] := 0.26;
  R.Learned.DrumStepProb[1, 6] := 0.13;
  R.Learned.DrumStepProb[0, 0] := 0.80;
  SetLength(R.Learned.DrumPatterns, 1);
  R.Learned.DrumPatterns[0] := Default(TLearnedDrumPattern);
  R.Learned.DrumPatterns[0].KitUnknown := False;
  R.Learned.DrumPatterns[0].Steps[0, 0] := 112;
  R.Learned.DrumPatterns[0].Steps[2, 0] := 105;
  R.Learned.DrumPatterns[0].Steps[2, 4] := 105;
  R.Learned.DrumPatterns[0].SilentSteps := 0;
  R.BarPlan.Arc := pakPulse;
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.DrumPhrase := dprPocketA;
  R.BarPlan.DrumDensityPercent := 100;
  R.BarPlan.GroovePattern := pgkCore0;
  R.BarPlan.GroovePatternIndex := 0;
  R.PrevBarSnareMask := 0;

  HitsNoPrev := 0;
  for Seed := 1 to 32 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.LimbCollisions = 0), 'Phase C3: unresolved snare solved');
    if Sol.Snare[2] <> rstRest then Inc(HitsNoPrev);
  end;
  Require((HitsNoPrev >= 12) and (HitsNoPrev < 32),
    Format('Phase C3: normalized salience keeps recurring backbeat audible while leaving rest legal (%d/32)',
      [HitsNoPrev]));

  R.PrevBarSnareMask := (1 shl 2);
  HitsWithPrev := 0;
  for Seed := 1 to 32 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.LimbCollisions = 0), 'Phase C3: adjacent-bar snare continuity solved');
    if Sol.Snare[2] <> rstRest then Inc(HitsWithPrev);
  end;
  Require(HitsWithPrev >= HitsNoPrev,
    Format('Phase C3: PrevBarSnareMask strengthens adjacent-bar backbeat continuity (%d >= %d)',
      [HitsWithPrev, HitsNoPrev]));

  { Confirmed SilentSteps must strictly override PrevBarSnareMask and corpus salience }
  R.Learned.DrumPatterns[0].SilentSteps := (1 shl 2) or (1 shl 6);
  for Seed := 1 to 8 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.Snare[2] = rstRest) and (Sol.Snare[6] = rstRest),
      'Phase C3: SilentSteps remains strictly silent despite PrevBarSnareMask');
  end;

  { Sparse/drumless corpus must remain strictly silent even if PrevBarSnareMask is nonzero }
  R.Learned.DrumPatterns[0].SilentSteps := 0;
  R.Learned.DrumBarDensity[1] := 0.0;
  for S := 0 to 7 do R.Learned.DrumStepProb[1, S] := 0.0;
  for Seed := 1 to 8 do
  begin
    R.Seed := Seed;
    Sol := SolveWfcRhythmBar(R);
    Require(Sol.Solved and (Sol.SnareMainCount = 0) and (Sol.SnareGhostCount = 0),
      'Phase C3: drumless corpus stays strictly zero snares');
  end;
  WriteLn(Format('PASS unresolved snare salience & adjacent continuity (noPrev=%d/32, withPrev=%d/32)',
    [HitsNoPrev, HitsWithPrev]));
end;

procedure TestSparseCymbalVotes;
var
  LReq: TRhythmBarRequest;
  LSol, Original, Again: TRhythmBarSolution;
  S, K, Opened: Integer;

  procedure CheckSteps(const AExpected: Byte; const AContext: String);
  var
    K: Integer;
  begin
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.LimbCollisions = 0), AContext + ' solve');
    for K := 0 to 7 do
      Require((LSol.Hat[K] <> rhtRest) = ((AExpected and (1 shl K)) <> 0),
        Format('%s step %d', [AContext, K]));
  end;

begin
  LReq := DefaultRhythmBarRequest;
  LReq.HasLearnedGroove := True;
  LReq.Learned.Valid := True;
  LReq.Learned.HasLearnedGroove := True;
  LReq.Learned.SourceBarCount := 64;
  SetLength(LReq.Learned.DrumPatterns, 1);
  LReq.BarPlan.Arc := pakPulse;
  LReq.BarPlan.Feel := pfkSteady;
  LReq.BarPlan.DrumPhrase := dprDrive;
  LReq.BarPlan.DrumDensityPercent := 100;
  LReq.BarPlan.GroovePattern := pgkCore0;
  LReq.BarPlan.GroovePatternIndex := 0;
  LReq.SectionEntry := True;
  LReq.Profile.Valid := True;
  LReq.Profile.CymbalWash01 := 0.8;
  for S := 0 to 7 do
    LReq.Learned.DrumStepProb[2, S] := 4 / 64;
  LReq.Learned.DrumStepProb[2, 2] := 0;
  LReq.Learned.DrumSuggestions[2, 2] := 1;
  CheckSteps(0, 'No local strikes');
  LReq.Graph1DrumVotes[2, 3] := True;
  CheckSteps(1 shl 3, 'One isolated strike');
  for S := 2 to 7 do LReq.Graph1DrumVotes[2, S] := True;
  CheckSteps($F8, 'Burst on measured steps only');
  LReq.KitRestMask := 1 shl 3;
  LReq.Learned.DrumPatterns[0].SilentSteps := 1 shl 6;
  LReq.HasPinnedSteps := True;
  LReq.PinnedSteps[5] := True;
  LReq.PinnedHat[5] := rhtRest;
  LReq.PinnedSteps[1] := True;
  LReq.PinnedHat[1] := rhtRide;
  CheckSteps($92, 'Window, confirmed silence and musician pins');
  Require(LSol.Hat[1] = rhtRide, 'Keep explicit cymbal articulation');
  LReq.HasPinnedSteps := False;
  LReq.KitRestMask := 0;
  LReq.Learned.DrumPatterns[0].SilentSteps := 0;
  LReq.BarPlan.GroovePatternIndex := -1;
  LReq.BarPlan.DrumPhrase := dprFillLight;
  CheckSteps($78, 'Light fill clears final step');
  LReq.BarPlan.DrumPhrase := dprFillBig;
  CheckSteps($18, 'Big fill clears last three steps');
  LReq.BarPlan.DrumPhrase := dprPocketA;
  LReq.AllowHat := False;
  CheckSteps(0, 'Muted lane');
  LReq.AllowHat := True;
  LReq.BarPlan.DrumDensityPercent := 0;
  CheckSteps(0, 'Muted bar');
  LReq.BarPlan.DrumDensityPercent := 100;
  LReq.BarPlan.Arc := pakDrop;
  CheckSteps(0, 'Drop');
  LReq.BarPlan.Arc := pakPulse;
  for S := 0 to 7 do LReq.Learned.DrumStepProb[2, S] := 0;
  CheckSteps(0, 'No measured strikes');
  LReq.BarPlan.Feel := pfkHalfTime;
  CheckSteps(0, 'No measured strikes at half time');
  LReq.BarPlan.Feel := pfkDoubleTime;
  CheckSteps(0, 'No measured strikes at double time');

  { One extra vote at a single position crosses the peak threshold
    without supporting a two-hit budget on every bar. }
  LReq.BarPlan.Feel := pfkSteady;
  LReq.BarPlan.DrumPhrase := dprDrive;
  LReq.Profile.CymbalWash01 := 0.22;
  LReq.Learned.SourceBarCount := 67;
  for S := 0 to 7 do
  begin
    LReq.Graph1DrumVotes[2, S] := False;
    LReq.Learned.DrumStepProb[2, S] := 8 / 67;
  end;
  LReq.Learned.DrumStepProb[2, 2] := 6 / 67;
  LReq.Learned.DrumStepProb[2, 3] := 11 / 67;
  LReq.Learned.DrumBarDensity[2] := 65 / 67;
  CheckSteps(0, 'Sparse lane just above the peak threshold');
  LReq.Graph1DrumVotes[2, 3] := True;
  CheckSteps(1 shl 3, 'One local stroke above the peak threshold');
  LReq.Graph1DrumVotes[2, 4] := True;
  LReq.Graph1DrumVotes[2, 5] := True;
  CheckSteps($38, 'Preserve local run above the peak threshold');

  LReq.BarPlan.GroovePatternIndex := 0;
  for S := 0 to 7 do LReq.Graph1DrumVotes[2, S] := False;
  LReq.Learned.DrumPatterns[0].Steps[2, 5] := 114;
  LReq.Learned.DrumPatterns[0].Steps[2, 7] := 99;
  CheckSteps($A0, 'Selected sparse hats survive an empty Graph 1 lane');
  LReq.Graph1DrumVotes[2, 3] := True;
  LReq.KitRestMask := $A0;
  CheckSteps(0, 'A masked pattern cannot be refilled by a competing vote');
  LReq.KitRestMask := 0;
  LReq.HasPinnedSteps := True;
  LReq.PinnedSteps[1] := False;
  LReq.PinnedSteps[5] := True;
  LReq.PinnedHat[5] := rhtRest;
  LReq.PinnedSteps[7] := True;
  LReq.PinnedHat[7] := rhtOpen;
  CheckSteps($80, 'Pinned rest and open hat consume the whole pattern');
  Require(LSol.Hat[7] = rhtOpen, 'Keep the pinned open hat');
  LReq.PinnedSteps[5] := False;
  LReq.PinnedSteps[7] := False;
  LReq.HasPinnedSteps := False;
  for S := 1 to 16 do
  begin
    LReq.Seed := S;
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.HatCount = 2) and
      (Ord(LSol.Hat[3] = rhtClosed) + Ord(LSol.Hat[5] = rhtClosed) +
      Ord(LSol.Hat[7] = rhtClosed) = 2), 'Competing vote added or displaced an unsupported hit');
  end;
  LReq.Graph1DrumVotes[2, 3] := False;
  LReq.KitRestMask := 1 shl 7;
  CheckSteps($20, 'Protected rest removes one proposed hit');
  LReq.HasPinnedSteps := True;
  LReq.PinnedSteps[1] := True;
  LReq.PinnedHat[1] := rhtRide;
  LReq.PinnedSteps[5] := False;
  CheckSteps($22, 'Include the pinned ride in the new budget');
  LReq.HasPinnedSteps := False;
  LReq.KitRestMask := 0;
  LReq.BarPlan.GroovePatternIndex := -1;
  CheckSteps(0, 'An unselected pattern must not supply a budget');

  { Ambiguity is local to the measured stroke. Geometry, attack counts
    and the decisions of every other player survive the second solve. }
  LReq.BarPlan.GroovePatternIndex := 0;
  Opened := 0;
  for S := 1 to 32 do
  begin
    LReq.Seed := S;
    LReq.Learned.HatRingProb[7] := 0;
    LReq.Learned.HatDecayProb[7] := 4 / 67;
    LReq.Learned.HatDecayProb[5] := 4 / 67;
    Original := SolveWfcRhythmBar(LReq);
    Require(Original.OpenHatCount = 0, 'Short-only evidence opened a hat');
    LReq.Learned.HatRingProb[7] := 2 / 67;
    CheckSteps($A0, 'Articulate original strikes');
    Again := SolveWfcRhythmBar(LReq);
    Require((LSol.Hat[5] = rhtClosed) and (LSol.Hat[7] = Again.Hat[7]) and
      (LSol.MeasuredOpenMask = Ord(LSol.Hat[7] = rhtOpen) * 128), 'Unstable hat articulation');
    Inc(Opened, LSol.OpenHatCount);
    for K := 0 to 7 do
      Require((Original.Kick[K] = LSol.Kick[K]) and (Original.Snare[K] = LSol.Snare[K]) and
        (Original.Bass[K] = LSol.Bass[K]), 'Pedal moved a player');
  end;
  Require((Opened > 0) and (Opened < 32), 'Ambiguous decays should allow both readings');
  LReq.Learned.HatRingProb[5] := 4 / 67;
  LReq.Learned.HatRingProb[7] := 4 / 67;
  for S := 1 to 16 do
  begin
    LReq.Seed := S;
    CheckSteps($A0, 'Competing sustained strokes');
    Require(LSol.OpenHatCount <= 1, 'Exceeded open hat quota');
  end;
  PopulateRhythmBarPins(LReq, LSol, [False, False, False, False, False, True, False, True]);
  Again := SolveWfcRhythmBar(LReq);
  Require(Again.Solved and (LSol.Hat[5] = Again.Hat[5]) and (LSol.Hat[7] = Again.Hat[7]) and
    (LSol.MeasuredOpenMask = Again.MeasuredOpenMask), 'Lost pinned pedal or performance');
  LReq.PinnedHat[5] := rhtOpen;
  LReq.PinnedSteps[7] := False;
  CheckSteps($A0, 'One pinned open stroke');
  Require((LSol.Hat[7] = rhtClosed) and (LSol.OpenHatCount = 1), 'Reused a pinned open slot');
  LReq.HasPinnedSteps := False;
  LReq.KitRestMask := $A0;
  CheckSteps(0, 'Sustain cannot create strikes in a rest');
end;

procedure TestObservedDrop;
var
  R: TRhythmBarRequest;
  A, B: TRhythmBarSolution;
  S, I, Heard, Rested: Integer;
begin
  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned := MakeTestCorpusWithPatterns(False);
  R.BarPlan.Arc := pakDrop;
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.DrumDensityPercent := 34;
  R.BarPlan.DrumPhrase := dprFillLight;
  R.BarPlan.GroovePatternIndex := 2;
  with R.Learned.DrumPatterns[2] do
  begin
    Example.SourceId := '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    Example.SampleRate := 48000;
    Example.FirstFrame := 48000;
    Example.EndFrame := 144000;
    IsFill := True;
    KitUnknown := False;
    SilentSteps := 1 shl 3;
    for S := 0 to 7 do
    begin
      Steps[0, S] := 0;
      Steps[1, S] := 0;
      Steps[2, S] := 0;
    end;
    Steps[0, 1] := 110;
    Steps[0, 3] := 108;
    Steps[1, 4] := 114;
    Steps[2, 5] := 94;
    Steps[2, 7] := 107;
    HitCount := 5;
  end;
  R.KitRestMask := 1 shl 7;
  Heard := 0;
  Rested := 0;
  for I := 1 to 32 do
  begin
    R.Seed := I;
    A := SolveWfcRhythmBar(R);
    B := SolveWfcRhythmBar(R);
    Require(A.Solved and A.PatternDrop and not A.PatternFill and
      (A.LimbCollisions = 0), 'Source drop must resolve on the selected bar');
    for S := 0 to 7 do
    begin
      Require((A.Kick[S] = B.Kick[S]) and (A.Snare[S] = B.Snare[S]) and
        (A.Hat[S] = B.Hat[S]), 'Seeded drop changed across replay');
      Require(((S = 1) or (A.Kick[S] = rktRest)) and
        ((S = 4) or (A.Snare[S] = rstRest)) and
        ((S = 5) or (A.Hat[S] = rhtRest)), 'Drop ignored silence or introduced unsupported hits');
    end;
    if A.Snare[4] <> rstRest then Inc(Heard) else Inc(Rested);
  end;
  Require((Heard > 0) and (Rested > 0), 'WFC must be able to play or rest on a supported stroke');
  R.Learned.DrumPatterns[2].IsFill := False;
  R.BarPlan.DrumPhrase := dprPocketA;
  R.HasPinnedSteps := True;
  R.PinnedSteps[2] := True;
  R.PinnedHat[2] := rhtRide;
  R.PinnedBass[2] := rbtRoot;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and A.PatternDrop and (A.Hat[2] = rhtRide), 'A manual step takes priority');
  R.HasPinnedSteps := False;
  R.KitRestMask := 0;
  R.Learned.DrumPatterns[2].SilentSteps := 255;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and A.PatternDrop and (A.KickCount + A.SnareMainCount +
    A.SnareGhostCount + A.TomCount + A.HatCount = 0), 'Observed silence acquired a downbeat');
  R.Learned.DrumPatterns[2].SilentSteps := 0;
  R.BarPlan.Feel := pfkBreakdown;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and not A.PatternDrop, 'A breakdown keeps its explicit rest policy');
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.Pinned := True;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and not A.PatternDrop, 'A pinned production bar changed');
  R.BarPlan.Pinned := False;
  R.Learned.DrumPatterns[2].KitUnknown := True;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and not A.PatternDrop, 'Pitched-only evidence invented an observed kit');
  R.Learned.DrumPatterns[2].KitUnknown := False;
  R.Learned.DrumPatterns[2].Example := Default(TLearnedBarSource);
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and not A.PatternDrop and (A.KickCount = 1),
    'Unobserved bar lost the existing arrangement fallback');
end;

procedure TestSelectedFill;
var
  R: TRhythmBarRequest;
  A, B: TRhythmBarSolution;
  I, S: Integer;
begin
  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned := MakeTestCorpusWithPatterns(False);
  R.BarPlan.Arc := pakPulse;
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.DrumDensityPercent := 100;
  R.BarPlan.GroovePatternIndex := 2;
  for S := 0 to 7 do R.Learned.DrumPatterns[2].Steps[1, S] := 0;
  R.Learned.DrumPatterns[2].Steps[1, 4] := 110;
  R.BarPlan.DrumPhrase := dprFillBig;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and (A.Snare[4] = rstBackbeat) and
    (A.SnareMainCount + A.TomCount + A.SnareGhostCount = 1),
    'One measured fill reply acquired a stock turnaround');
  R.BarPlan.Arc := pakDrop;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and A.PatternFill and (A.SnareMainCount + A.TomCount + A.SnareGhostCount = 0),
    'A fill must respect a quiet break');
  R.BarPlan.Arc := pakPulse;

  R.Learned.DrumPatterns[2].Steps[1, 1] := 96;
  R.Learned.DrumPatterns[2].Steps[1, 5] := 108;
  R.Learned.DrumPatterns[2].Steps[1, 6] := 102;
  R.Learned.DrumPatterns[2].Steps[1, 3] := 40;
  for I := 1 to 16 do
  begin
    R.Seed := I;
    if Odd(I) then R.BarPlan.DrumPhrase := dprFillLight
    else R.BarPlan.DrumPhrase := dprFillBig;
    A := SolveWfcRhythmBar(R);
    B := SolveWfcRhythmBar(R);
    Require(A.Solved and (A.LimbCollisions = 0) and (A.SnareMainCount + A.TomCount = 4),
      'Keep the measured main fill attacks');
    for S := 0 to 7 do
    begin
      Require(A.Snare[S] = B.Snare[S], 'Fill replay');
      case S of
        1, 4, 5, 6: Require(not (A.Snare[S] in [rstRest, rstGhost]), 'Fill lost an attack');
        3: Require(A.Snare[S] in [rstRest, rstGhost], 'Ghost became a main stroke');
      else
        Require(A.Snare[S] = rstRest, 'Fill gained a stroke');
      end;
    end;
  end;
  R.Learned.DrumPatterns[2].SilentSteps := 1 shl 1;
  R.Learned.DrumPatterns[0].SilentSteps := 1 shl 4;
  R.Learned.DrumPatterns[1].SilentSteps := 1 shl 4;
  R.KitRestMask := 1 shl 6;
  R.AllowToms := False;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and (A.Snare[1] = rstRest) and (A.Snare[6] = rstRest) and
    (A.Snare[4] = rstBackbeat) and (A.Snare[5] = rstBackbeat) and (A.TomCount = 0),
    'Selected fill must own its silences and respect the kit window');
  A.Snare[0] := rstBackbeat;
  A.Snare[4] := rstRest;
  PopulateRhythmBarPins(R, A, [True, False, False, False, True]);
  B := SolveWfcRhythmBar(R);
  Require(B.Solved and (B.Snare[0] = rstBackbeat) and (B.Snare[4] = rstRest) and
    (B.Snare[5] = rstBackbeat) and (B.SnareMainCount = 2), 'Fill moved a locked strike or rest');
  R.HasPinnedSteps := False;
  R.KitRestMask := 0;
  R.BarPlan.Pinned := True;
  R.AllowToms := True;
  A := SolveWfcRhythmBar(R);
  Require(A.Solved and (A.Snare[7] in [rstTomMid, rstTomFloor]), 'Pinned turnaround lost its ending');
end;

procedure TestCymbalDecay;
var
  R: TRhythmBarRequest;
  Original, Short, Mixed, Again: TRhythmBarSolution;
  I, S, Kept: Integer;
begin
  R := DefaultRhythmBarRequest;
  R.HasLearnedGroove := True;
  R.Learned.Valid := True;
  R.Learned.HasLearnedGroove := True;
  R.Learned.SourceBarCount := 64;
  R.Learned.DrumBarDensity[2] := 4;
  for S := 0 to 7 do R.Learned.DrumStepProb[2, S] := 0.5;
  R.BarPlan.Arc := pakPulse;
  R.BarPlan.Feel := pfkSteady;
  R.BarPlan.DrumPhrase := dprPocketA;
  R.BarPlan.DrumDensityPercent := 100;
  R.SectionEntry := True;
  R.AllowHat := True;
  R.AllowCrash := True;
  Kept := 0;
  for I := 1 to 32 do
  begin
    R.Seed := I;
    R.Learned.HatDecayProb[0] := 0;
    R.Learned.HatRingProb[0] := 0;
    Original := SolveWfcRhythmBar(R);
    Require(Original.Solved and (Original.Hat[0] = rhtCrash), 'Unmeasured section accent');
    R.Learned.HatDecayProb[0] := 0.25;
    Short := SolveWfcRhythmBar(R);
    Require(Short.Solved and (Short.Hat[0] = rhtClosed) and (Short.CrashCount = 0) and
      (Short.ShortenedFrom[0] = rhtCrash) and (Short.HatCount = Original.HatCount) and
      (Pos('hat_decay', Short.GraphShape) > 0),
      'A short downbeat acquired a section crash');
    R.Learned.HatRingProb[0] := 0.125;
    Mixed := SolveWfcRhythmBar(R);
    Again := SolveWfcRhythmBar(R);
    Require(Mixed.Solved and (Mixed.Hat[0] in [rhtClosed, rhtCrash]) and
      (Mixed.Hat[0] = Again.Hat[0]) and (Mixed.ShortenedFrom[0] = Again.ShortenedFrom[0]) and
      ((Mixed.ShortenedFrom[0] = rhtCrash) = (Mixed.Hat[0] = rhtClosed)), 'Unstable mixed downbeat');
    if Mixed.Hat[0] = rhtCrash then Inc(Kept);
    for S := 0 to 7 do
    begin
      Require((Original.Kick[S] = Short.Kick[S]) and (Original.Snare[S] = Short.Snare[S]) and
        (Original.Bass[S] = Short.Bass[S]) and (Original.Bass[S] = Mixed.Bass[S]) and
        (Original.Kick[S] = Mixed.Kick[S]) and (Original.Snare[S] = Mixed.Snare[S]),
        'Cymbal decay moved a player');
      if S > 0 then
        Require((Original.Hat[S] = Short.Hat[S]) and (Original.Hat[S] = Mixed.Hat[S]),
          'Downbeat evidence changed another stroke');
    end;
  end;
  Require((Kept > 0) and (Kept < 32), 'Mixed decays need both interpretations');
  R.Learned.HatRingProb[0] := 0.25;
  Again := SolveWfcRhythmBar(R);
  Require(Again.Hat[0] = rhtCrash, 'Keep a ringing accent');
  PopulateRhythmBarPins(R, Short, [True]);
  Again := SolveWfcRhythmBar(R);
  Require(Again.Solved and (Again.Hat[0] = rhtClosed) and (Again.ShortenedFrom[0] = rhtCrash),
    'Locked short stroke lost its original subdivision');
  R.HasPinnedSteps := False;
  R.Learned.HatRingProb[0] := 0;
  R.Learned.HatDecayProb[0] := 0.75;
  Again := SolveWfcRhythmBar(R);
  Require((Again.Hat[0] = rhtCrash) and (Again.ShortenedFrom[0] = rhtRest),
    'Impossible evidence changed the kit');
  R.Learned.HatDecayProb[0] := 0.25;
  PopulateRhythmBarPins(R, Original, [True]);
  Again := SolveWfcRhythmBar(R);
  Require(Again.Solved and (Again.Hat[0] = rhtCrash), 'Retain a locked crash');
  R.HasPinnedSteps := False;
  R.KitRestMask := 1;
  Again := SolveWfcRhythmBar(R);
  Require(Again.Solved and (Again.Hat[0] = rhtRest), 'Decay crossed a wait');
end;

procedure TestUniversalRhythmSubModesAndMeters;
var
  LProf: TAcousticProfile;
  LPlan: TProductionPlan;
  LReq: TRhythmBarRequest;
  LSol: TRhythmBarSolution;
  B, LTriCnt, LGalCnt, LSkankCnt, LWaltzCnt: Integer;
begin
  WriteLn('--- Test 4: Universal Subdivisions (Triplet, Off-Beat Triplet, Gallop, Skank, 3/4 & 5/4) ---');

  { 4A: Off-beat Triplet Groove (12/8 stoner-doom / syncopated triplet) }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.78;
  LProf.GuitarFuzz01 := 0.72;
  LProf.PulseSubdivision := 3;
  LProf.TripletFeel01 := 0.88;
  LProf.Syncopation01 := 0.52;
  LProf.RhythmicRest01 := 0.45;
  LPlan := SolveWfcProductionPlan(16, LProf, 4101);
  Require(LPlan.Solved, 'Triplet Graph 2 plan must solve');
  LTriCnt := 0;
  for B := 0 to 15 do
  begin
    if LPlan.Bars[B].Texture = ptkTripletGroove then Inc(LTriCnt);
    LReq := DefaultRhythmBarRequest;
    LReq.Seed := 4101; LReq.GlobalBarIndex := B; LReq.BarIndex := B;
    LReq.BarPlan := LPlan.Bars[B]; LReq.Profile := LProf; LReq.IsRockTrack := True;
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.LimbCollisions = 0), 'Triplet bar must solve with 0 limb collisions');
    if LPlan.Bars[B].Arc <> pakDrop then
      Require(LSol.SubMode = rsmTripletOffbeat,
        Format('Syncopated triplet bar %d must select rsmTripletOffbeat (got %s)',
          [B, RhythmSubdivisionModeName(LSol.SubMode)]));
  end;
  Require(LTriCnt >= 8, Format('Triplet profile must weight Graph 2 toward tex_triplet_groove (got %d/16)', [LTriCnt]));

  { 4B: Metal Gallop (0, 1/2, 3/4) & Reverse Gallop (0, 1/4, 1/2) }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.80;
  LProf.PulseSubdivision := 4;
  LProf.GallopFeel01 := 0.86;
  LProf.TripletFeel01 := 0.05;
  LProf.HasBeatPhase := True;
  LProf.BeatPhaseProfile[9] := 0.82;
  LProf.BeatPhaseProfile[3] := 0.05;
  LPlan := SolveWfcProductionPlan(16, LProf, 4202);
  Require(LPlan.Solved, 'Gallop Graph 2 plan must solve');
  LGalCnt := 0;
  for B := 0 to 15 do
  begin
    if LPlan.Bars[B].Texture = ptkGallopDrive then Inc(LGalCnt);
    LReq := DefaultRhythmBarRequest;
    LReq.Seed := 4202; LReq.GlobalBarIndex := B; LReq.BarIndex := B;
    LReq.BarPlan := LPlan.Bars[B]; LReq.Profile := LProf; LReq.IsRockTrack := True;
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.LimbCollisions = 0), 'Gallop bar must solve with 0 limb collisions');
    if LPlan.Bars[B].Arc <> pakDrop then
      Require(LSol.SubMode = rsmGallop, 'Forward gallop profile must select rsmGallop');
  end;
  Require(LGalCnt >= 6, Format('Gallop profile must weight Graph 2 toward tex_gallop_drive (got %d/16)', [LGalCnt]));

  // Reverse gallop (1/4 peak > 3/4 peak)
  LProf.BeatPhaseProfile[3] := 0.85;
  LProf.BeatPhaseProfile[9] := 0.10;
  LReq.Profile := LProf;
  LReq.BarPlan := LPlan.Bars[4];
  LSol := SolveWfcRhythmBar(LReq);
  Require(LSol.SubMode = rsmReverseGallop, 'Reverse gallop phase must select rsmReverseGallop');

  { 4C: Off-Beat Skank / Syncopated Chop }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfCleanPlucked;
  LProf.DrumPresence01 := 0.65;
  LProf.PulseSubdivision := 2;
  LProf.Syncopation01 := 0.88;
  LProf.RhythmicRest01 := 0.78;
  LPlan := SolveWfcProductionPlan(16, LProf, 4303);
  Require(LPlan.Solved, 'Skank Graph 2 plan must solve');
  LSkankCnt := 0;
  for B := 0 to 15 do
  begin
    if LPlan.Bars[B].Texture = ptkSyncopatedChop then Inc(LSkankCnt);
    LReq := DefaultRhythmBarRequest;
    LReq.Seed := 4303; LReq.GlobalBarIndex := B; LReq.BarIndex := B;
    LReq.BarPlan := LPlan.Bars[B]; LReq.Profile := LProf;
    LSol := SolveWfcRhythmBar(LReq);
    Require(LSol.Solved and (LSol.LimbCollisions = 0), 'Skank bar must solve with 0 limb collisions');
    if LPlan.Bars[B].Arc <> pakDrop then
      Require(LSol.SubMode = rsmOffbeatSkank, 'Syncopated rest profile must select rsmOffbeatSkank');
  end;
  Require(LSkankCnt >= 4, Format('Skank profile must weight Graph 2 toward tex_syncopated_chop (got %d/16)', [LSkankCnt]));

  { 4D: 3/4 Waltz & 5/4 Odd Meter }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfAcousticPiano;
  LProf.DrumPresence01 := 0.08;
  LProf.MeterNumerator := 3;
  LProf.MeterConfidence01 := 0.92;
  LPlan := SolveWfcProductionPlan(16, LProf, 4404);
  Require(LPlan.Solved, '3/4 Waltz Graph 2 plan must solve');
  LWaltzCnt := 0;
  for B := 0 to 15 do
  begin
    if LPlan.Bars[B].Texture = ptkWaltzSway then Inc(LWaltzCnt);
    Require(LPlan.Bars[B].MeterNumerator = 3, '3/4 meter must propagate onto every bar plan');
  end;
  Require(LWaltzCnt >= 6, Format('3/4 Waltz must weight Graph 2 toward tex_waltz_sway (got %d/16)', [LWaltzCnt]));

  LProf.MeterNumerator := 5;
  LProf.MeterConfidence01 := 0.88;
  LReq := DefaultRhythmBarRequest;
  LReq.Seed := 4405; LReq.BarPlan := LPlan.Bars[2]; LReq.BarPlan.MeterNumerator := 5;
  LReq.Profile := LProf;
  LSol := SolveWfcRhythmBar(LReq);
  Require(LSol.MeterNumerator = 5, '5/4 odd meter must propagate cleanly through Graph 4');
  WriteLn(Format('  4A-4D OK: tripletBars=%d gallopBars=%d skankBars=%d waltzBars=%d',
    [LTriCnt, LGalCnt, LSkankCnt, LWaltzCnt]));
end;

begin
  TestGraph2SevenPassAndPins;
  TestGraph2ToGraph3MultiResolutionLinkage;
  TestGraph4TwoDimensionalRhythmLattice;
  TestQuietKit;
  TestLocalSnareCounts;
  TestPhaseCUnresolvedSnareAndAdjacentContinuity;
  TestChordAttack(14400);
  TestChordAttack(6000);
  TestHatEnvelope;
  TestSparseCymbalVotes;
  TestSelectedFill;
  TestObservedDrop;
  TestCymbalDecay;
  TestSelectedDrumDynamics;
  TestChordReleases(12000, 3600);
  TestChordReleases(44100, 7350);
  TestChordReleases(48000, 6000);
  { A wide attack tied into a short cell needs the same bins throughout. }
  TestChordReleases(48000, 14400, 6000);
  TestRepeatedBassChoices;
  TestJointBarSelection;
  TestWindowGrooveCoverage;
  TestGrooveAnswersAndFillPins;
  TestJointPatternCapacity;
  TestUniversalRhythmSubModesAndMeters;
  WriteLn(Format('PASS: pythian.tests.wfc.rhythm (%d checks passed)', [GChecks]));
end.
