(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.v60.native.wfc;

{$mode delphi}
{$H+}

uses
  SysUtils, Math,
  pythian.audio, pythian.acoustic.profile, pythian.music.observations,
  pythian.music.proposal, pythian.wfc.style.learner,
  pythian.wfc.production, pythian.wfc.phrase, pythian.wfc.rhythm.lattice,
  pythian.phys.types, pythian.phys.performer.fretted;

var
  GPassCount: Integer = 0;
  GFailCount: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassCount)
  else
  begin
    Inc(GFailCount);
    WriteLn('FAIL: ', AMsg);
  end;
end;

procedure TestSixPassNativePhraseWfc;
var
  LProf: TAcousticProfile;
  LProd: TProductionPlan;
  LPhrOpts: TPhraseGraphOptions;
  LPhr: TPhrasePlan;
  I, LSameAdj, LDistinctMotifs, LDistinctRegs, LTurnCount: Integer;
  LSeenM: array[0..11] of Boolean;
  LSeenR: array[TPhraseRegisterArc] of Boolean;
  LR: TPhraseRegisterArc;
begin
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.60;
  LProf.DrumDynContrast01 := 0.85;
  LProf.SpaceTail01 := 0.58;
  LProf.MidSpaceTail01 := 0.72;
  LProf.SwingRatio01 := 0.25;
  LProf.SextupletCoherence := 0.55;
  LProf.TripletFeel01 := 0.19;

  LProd := SolveWfcProductionPlan(16, LProf, 2026);
  AssertTrue(LProd.Solved and (Length(LProd.Bars) = 16), '16-bar ProductionPlan solves');

  LPhrOpts := DefaultPhraseGraphOptions(16, 2026, LProf, LProd);
  LPhrOpts.LearnedMotifs.Valid := True;
  LPhrOpts.LearnedMotifs.MeanBreathSteps := 2.4;
  LPhrOpts.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_MOTIF] := 0.55;
  LPhrOpts.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_VAR] := 0.30;
  LPhrOpts.LearnedMotifs.RoleWeights[SL_ROLE_BREATH] := 0.15;
  SetLength(LPhrOpts.LearnedMotifs.Motifs, 6);
  for I := 0 to 5 do
  begin
    LPhrOpts.LearnedMotifs.Motifs[I] := Default(TLearnedMotifItem);
    LPhrOpts.LearnedMotifs.Motifs[I].Weight := 1.0 / 6.0;
    LPhrOpts.LearnedMotifs.Motifs[I].ActiveSteps := 8;
    LPhrOpts.LearnedMotifs.Motifs[I].DistinctPitches := 4;
  end;

  LPhr := SolvePhrasePlan(LPhrOpts);
  AssertTrue(LPhr.Solved and (Length(LPhr.Phrases) = 8), '6-pass PhrasePlan solves for 8 phrases');
  AssertTrue(Pos('motif_slot', LPhr.GraphShape) > 0, 'GraphShape reports motif_slot pass');
  AssertTrue(Pos('register_arc', LPhr.GraphShape) > 0, 'GraphShape reports register_arc pass');
  AssertTrue(Pos('harmonic_cadence', LPhr.GraphShape) > 0, 'GraphShape reports harmonic_cadence pass');

  for I := 0 to 11 do LSeenM[I] := False;
  for LR := Low(TPhraseRegisterArc) to High(TPhraseRegisterArc) do LSeenR[LR] := False;
  LSameAdj := 0;
  LTurnCount := 0;
  for I := 0 to High(LPhr.Phrases) do
  begin
    if (LPhr.Phrases[I].MotifSlot >= 0) and (LPhr.Phrases[I].MotifSlot <= 11) then
      LSeenM[LPhr.Phrases[I].MotifSlot] := True;
    if (I > 0) and (LPhr.Phrases[I].MotifSlot >= 0) and
       (LPhr.Phrases[I].MotifSlot = LPhr.Phrases[I - 1].MotifSlot) then
      Inc(LSameAdj);
    LSeenR[LPhr.Phrases[I].RegisterArc] := True;
    if LPhr.Phrases[I].Cadence = pcadTurnaround then
      Inc(LTurnCount);
  end;
  LDistinctMotifs := 0;
  for I := 0 to 11 do if LSeenM[I] then Inc(LDistinctMotifs);
  LDistinctRegs := 0;
  for LR := Low(TPhraseRegisterArc) to High(TPhraseRegisterArc) do if LSeenR[LR] then Inc(LDistinctRegs);

  AssertTrue(LSameAdj = 0, 'Anti-clone motif_slot pass forbids identical back-to-back motifs (sameAdj=' + IntToStr(LSameAdj) + ')');
  AssertTrue(LDistinctMotifs >= 3, 'Solo chains >= 3 distinct mined motifs across 16 bars (got=' + IntToStr(LDistinctMotifs) + ')');
  AssertTrue(LDistinctRegs >= 3, 'Register_arc pass produces genuine solo melodic climb/resolution (got=' + IntToStr(LDistinctRegs) + ')');
  AssertTrue(LTurnCount >= 1, 'Harmonic_cadence pass schedules >= 1 turnaround across 16 bars (got=' + IntToStr(LTurnCount) + ')');
end;

procedure TestCoupledProductionAndRhythmBreath;
var
  LProf: TAcousticProfile;
  LLearned: TLearnedProductionCorpus;
  LProd, LRefined: TProductionPlan;
  LOpPins: TProductionBarPins;
  LBreath, LClimax: array of Boolean;
  LArcs: array[TProductionArcKind] of Boolean;
  LA: TProductionArcKind;
  I, LArcCnt: Integer;
  LRhyReq: TRhythmBarRequest;
  LRhySol: TRhythmBarSolution;
  LNoOrch: TProductionOrchestrationConfig;
begin
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.60;
  LProf.DrumDynContrast01 := 0.90;
  LProf.SwingRatio01 := 0.25;
  LProf.SextupletCoherence := 0.55;
  LProf.TripletFeel01 := 0.19;
  LProf.Syncopation01 := 0.22;

  LLearned := DefaultLearnedProductionCorpus;
  LLearned.Valid := True;
  LLearned.SourceBarCount := 16;
  LLearned.ArcWeights[SL_ARC_PULSE] := 1.0;
  LLearned.TexWeights[SL_TEX_HALFTIME_HEAVY] := 0.7;
  LLearned.TexWeights[SL_TEX_WARM_POCKET] := 0.3;

  LProd := SolveWfcProductionPlan(16, LProf, 2026, nil, LLearned);
  AssertTrue(LProd.Solved, '16-bar corpus-anchored preview solves');
  for LA := Low(TProductionArcKind) to High(TProductionArcKind) do LArcs[LA] := False;
  for I := 0 to High(LProd.Bars) do LArcs[LProd.Bars[I].Arc] := True;
  LArcCnt := 0;
  for LA := Low(TProductionArcKind) to High(TProductionArcKind) do if LArcs[LA] then Inc(LArcCnt);
  AssertTrue(LArcCnt >= 2, '16-bar preview with high dynamic contrast achieves >= 2 distinct arcs (got=' + IntToStr(LArcCnt) + ')');

  { Test RefineProductionPlanWithPhraseSignals: breath bar -> fill, climax -> lift, operator pin respected! }
  SetLength(LBreath, 16);
  SetLength(LClimax, 16);
  for I := 0 to 15 do begin LBreath[I] := False; LClimax[I] := False; end;
  LBreath[3] := True;
  LBreath[7] := True;
  LClimax[10] := True;
  SetLength(LOpPins, 1);
  LOpPins[0] := Default(TProductionBarPin);
  LOpPins[0].BarIndex := 3;
  LOpPins[0].DrumPhraseToken := ProductionDrumPhraseToken(dprPocketA); { explicit operator pin must NOT be overridden! }
  LNoOrch := Default(TProductionOrchestrationConfig);

  LRefined := RefineProductionPlanWithPhraseSignals(16, LProf, 2026, LOpPins, LLearned, LNoOrch, False, LBreath, LClimax);
  AssertTrue(LRefined.Solved, 'Coupled RefineProductionPlanWithPhraseSignals solves cleanly');
  AssertTrue(LRefined.Bars[3].DrumPhrase = dprPocketA, 'Operator pin on bar 3 strictly preserved');
  AssertTrue(LRefined.Bars[3].Pinned and not LRefined.Bars[7].Pinned and not LRefined.Bars[10].Pinned,
    'Phrase requests must not reach the rhythm solver as operator locks');
  AssertTrue(LRefined.Bars[7].DrumPhrase in [dprFillLight, dprFillBig], 'Unpinned breath bar 7 natively receives turnaround drum fill');
  AssertTrue(LRefined.Bars[10].Arc = pakLift, 'Unpinned climax bar 10 natively receives arc_lift');

  { Graph 4 Rhythm Lattice unlocks triplet/swing sway on SwingRatio=0.25 + SextupletCoh=0.55 + TripletFeel=0.19 }
  LRhyReq := DefaultRhythmBarRequest;
  LRhyReq.BarIndex := 7;
  LRhyReq.Seed := 77;
  LRhyReq.Profile := LProf;
  LRhyReq.BarPlan := LRefined.Bars[7];
  LRhyReq.AllowKick := True;
  LRhyReq.AllowSnare := True;
  LRhyReq.AllowHat := True;
  LRhyReq.AllowToms := True;
  LRhyReq.IsRockTrack := True;
  LRhyReq.IsSoloBreathBar := True;
  LRhyReq.IsTurnaroundBar := True;
  LRhySol := SolveWfcRhythmBar(LRhyReq);
  AssertTrue(LRhySol.Solved, 'Graph 4 rhythm lattice solves on solo breath turnaround bar');
  AssertTrue(LRhySol.SubMode in [rsmTriplet3, rsmTripletOffbeat],
    'Graph 4 unlocks swung/triplet pocket on measured blues sway (mode=' + RhythmSubdivisionModeName(LRhySol.SubMode) + ')');
end;

procedure TestSingingGuitarLegatoBendsAndVibrato;
var
  LProf: TPhysicalRigProfile;
  LPlanner: TFrettedPerformerPlanner;
  LNotes: TMusicalNoteRequests;
  LEvs: TStringGestureEvents;
  I, LLegatoCnt, LMaxLegChain, LCurChain, LBendCnt, LVibCnt: Integer;
begin
  LProf := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtStudio);
  LPlanner := TFrettedPerformerPlanner.Create(LProf, 48000, 12345);
  try
    { 6-note contiguous legato run + 4 expressive sustained climaxes }
    SetLength(LNotes, 10);
    for I := 0 to 5 do
    begin
      LNotes[I] := Default(TMusicalNoteRequest);
      LNotes[I].StartFrame := I * 6000; { 125 ms fast 16th run }
      LNotes[I].EndFrame := (I + 1) * 6000;
      LNotes[I].MidiNote := 62 + (I mod 3) * 2; { contiguous stepwise D4-E4-F#4... }
      LNotes[I].Velocity01 := 0.70;
      LNotes[I].Staccato01 := 0.0;
      LNotes[I].Expressive01 := 0.60;
      LNotes[I].ChordGroupId := -1;
    end;
    for I := 6 to 9 do
    begin
      LNotes[I] := Default(TMusicalNoteRequest);
      LNotes[I].StartFrame := 36000 + (I - 6) * 32000; { 0.62 s sustained singing bends }
      LNotes[I].EndFrame := LNotes[I].StartFrame + 30000;
      LNotes[I].MidiNote := 69 + (I - 6) * 2;
      LNotes[I].Velocity01 := 0.92;
      LNotes[I].Staccato01 := 0.0;
      LNotes[I].Expressive01 := 0.92;
      LNotes[I].ChordGroupId := -1;
    end;
    LEvs := LPlanner.PlanGestures(LNotes);
    LLegatoCnt := 0; LMaxLegChain := 0; LCurChain := 0; LBendCnt := 0; LVibCnt := 0;
    for I := 0 to High(LEvs) do
    begin
      if LEvs[I].Articulation in [saHammerOn, saPullOff, saSlideLegato] then
      begin
        Inc(LLegatoCnt);
        Inc(LCurChain);
        if LCurChain > LMaxLegChain then LMaxLegChain := LCurChain;
      end
      else
        LCurChain := 0;
      if LEvs[I].TargetBendSemitones >= 1.0 then Inc(LBendCnt);
      if LEvs[I].VibratoDepthCents >= 12.0 then Inc(LVibCnt);
    end;
    AssertTrue(LLegatoCnt >= 2, 'Fretted performer produces multi-note legato articulation (cnt=' + IntToStr(LLegatoCnt) + ')');
    AssertTrue(LBendCnt >= 1, 'Fretted performer reliably fires singing 1..2st scoop bends (cnt=' + IntToStr(LBendCnt) + ')');
    AssertTrue(LVibCnt >= 3, 'Fretted performer applies authentic 13..21c electric guitar vibrato (cnt=' + IntToStr(LVibCnt) + ')');
  finally
    LPlanner.Free;
  end;
end;

procedure TestHalfTimeFoldSafety;
var
  LSamps: TAudioSamples;
  LClip: TAudioClip;
  LProf: TAcousticProfile;
  LTempoUs, I: Integer;
  T, BeatPos, Env: Double;
  LFolded: Boolean;
begin
  { Driving 128 BPM 4-on-the-floor beat MUST NOT falsely fold 2:1 }
  SetLength(LSamps, 48000 * 6 * 2);
  for I := 0 to 48000 * 6 - 1 do
  begin
    T := I / 48000.0;
    BeatPos := Frac(T * (128.0 / 60.0));
    Env := Exp(-BeatPos * 18.0);
    LSamps[I * 2] := ToFloat32(0.75 * Env * Sin(2.0 * Pi * (55.0 + 90.0 * Exp(-BeatPos * 45.0)) * BeatPos) +
                            0.25 * Exp(-Frac(BeatPos * 4.0) * 28.0) * Sin(2.0 * Pi * 6000.0 * T));
    LSamps[I * 2 + 1] := LSamps[I * 2];
  end;
  LClip := TAudioClip.Create(48000, 2, LSamps);
  try
    LTempoUs := Round(60000000.0 / 128.0);
    LProf := MeasureAcousticProfile(LClip, LTempoUs);
    LFolded := ResolveHarmonicTempoFold(LClip, nil, nil, LTempoUs, LProf);
    AssertTrue((not LFolded) and (Abs(60000000.0 / LTempoUs - 128.0) < 2.0),
      'Driving 128 BPM 4-on-the-floor beat stays locked at 128 BPM');
  finally
    LClip.Free;
  end;
end;

procedure TestProposalUnpitchedNeighborSafety;
var
  LSamps: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  I, LCell, LUnknownCnt, LKnownCnt: Integer;
  T, LNoise: Double;
  LSeed: Cardinal;
begin
  { Wide-band 48 kHz clip mixing silence, chord + non-chord spectral lead blips,
    and flat broadband white-noise cells (LMaximum/LTotal < 0.12 -> Known=False,
    Frames[cell]=nil) to ensure Pass 2.5 never dereferences nil neighbor frames. }
  SetLength(LSamps, 48000 * 6 * 2);
  LSeed := 2463534242;
  for I := 0 to 48000 * 6 - 1 do
  begin
    T := I / 48000.0;
    LCell := Trunc(T * 4.0); { 250 ms cells @ 120 BPM eighth notes }
    LSeed := LSeed xor (LSeed shl 13);
    LSeed := LSeed xor (LSeed shr 17);
    LSeed := LSeed xor (LSeed shl 5);
    LNoise := ((LSeed and $FFFF) / 32767.5) - 1.0;
    if (LCell mod 4) = 0 then
      LSamps[I * 2] := 0.0 { silence cell }
    else if (LCell mod 4) = 1 then
      { Pitched chord (C4+E4+G4) + non-chord lead blip (F#5) flanked by silence & noise }
      LSamps[I * 2] := ToFloat32(
        0.25 * Sin(2.0 * Pi * 130.81 * T) +
        0.22 * Sin(2.0 * Pi * 261.63 * T) +
        0.18 * Sin(2.0 * Pi * 329.63 * T) +
        0.18 * Sin(2.0 * Pi * 392.00 * T) +
        0.26 * Sin(2.0 * Pi * 739.99 * T))
    else
      { Flat broadband ambient noise -> unpitched cell (Known=False, Frames=nil) }
      LSamps[I * 2] := ToFloat32(0.28 * LNoise);
    LSamps[I * 2 + 1] := LSamps[I * 2];
  end;
  LClip := TAudioClip.Create(48000, 2, LSamps);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, 48000, LClip.FrameCount, 500000);
    LKnownCnt := 0;
    LUnknownCnt := 0;
    for I := 0 to High(LGrid.Known) do
      if LGrid.Known[I] then Inc(LKnownCnt) else Inc(LUnknownCnt);
    AssertTrue(Length(LGrid.Frames) >= 16, 'Proposal grid produced cells across mixed pitched/unpitched clip');
    AssertTrue(LKnownCnt > 0, 'Proposal grid retained pitched/silent known cells');
    AssertTrue(LUnknownCnt > 0, 'Regression exercise actually triggered unpitched (Known=False/nil) neighbor cells');
  finally
    LClip.Free;
  end;
end;

begin
  try
    TestSixPassNativePhraseWfc;
    TestCoupledProductionAndRhythmBreath;
    TestSingingGuitarLegatoBendsAndVibrato;
    TestHalfTimeFoldSafety;
    TestProposalUnpitchedNeighborSafety;
    WriteLn(Format('v60 native multi-pass WFC tests: %d passed, %d failed', [GPassCount, GFailCount]));
    if GFailCount > 0 then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
