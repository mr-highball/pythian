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

program pythian.tests.wfc.rhythm;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  wfc,
  pythian.acoustic.profile,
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
  TestUniversalRhythmSubModesAndMeters;
  WriteLn(Format('PASS: pythian.tests.wfc.rhythm (%d checks passed)', [GChecks]));
end.
