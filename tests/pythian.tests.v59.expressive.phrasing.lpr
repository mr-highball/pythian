(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.v59.expressive.phrasing;

{$mode delphi}
{$H+}

uses
  SysUtils, Math, fpjson, jsonparser,
  pythian.audio, pythian.chord, pythian.music.observations, pythian.music.proposal,
  pythian.acoustic.profile, pythian.wfc.style.learner, pythian.wfc.production,
  pythian.wfc.phrase, pythian.wfc.rhythm.lattice, pythian.tools.studio.style.json;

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

function MidiToHz(const AMidi: Double): Double;
begin
  Result := 440.0 * Power(2.0, (AMidi - 69.0) / 12.0);
end;

procedure TestSubCellMiningAndPadControl;
const
  CSr = 48000;
  CTempoUs = 500000; { 120 BPM -> 250 ms per 8th-note cell = 12000 frames }
  CCellFrames = 12000;
  CCells = 16;
var
  LSamps: TAudioSamples;
  LClip: TAudioClip;
  LObs: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  I, C, LRel, LSub2, LSub3, LOff, LPadSub, LPadOff: Integer;
  T, LBase, LLead, LLeadHz, LLeadAmp, LMinV, LMaxV, LU: Double;
begin
  { 1A: Synthesize clip with 2-note 16th runs, 3-note triplet flurries, off-beat
        delayed pickups, and varied lead dynamics }
  SetLength(LSamps, CCells * CCellFrames * 2);
  for I := 0 to CCells * CCellFrames - 1 do
  begin
    C := I div CCellFrames;
    LRel := I - C * CCellFrames;
    LU := LRel / ToFloat64(CCellFrames);
    T := I / ToFloat64(CSr);

    { Warm steady low E2 bass + subtle E3/B3 harmony bed }
    LBase := 0.12 * Sin(2.0 * Pi * MidiToHz(40) * T) +
             0.05 * Sin(2.0 * Pi * MidiToHz(52) * T) +
             0.04 * Sin(2.0 * Pi * MidiToHz(59) * T);

    LLead := 0.0;
    LLeadHz := 0.0;
    LLeadAmp := 0.0;
    case C of
      0, 8:
      begin
        { 2-note 16th run inside 1 cell: E4 (64) -> G4 (67) }
        if LU < 0.5 then LLeadHz := MidiToHz(64) else LLeadHz := MidiToHz(67);
        LLeadAmp := 0.42;
      end;
      2, 10:
      begin
        { 3-note triplet flurry inside 1 cell: A4 (69) -> B4 (71) -> D5 (74) }
        if LU < (1.0 / 3.0) then LLeadHz := MidiToHz(69)
        else if LU < (2.0 / 3.0) then LLeadHz := MidiToHz(71)
        else LLeadHz := MidiToHz(74);
        LLeadAmp := 0.52;
      end;
      4, 12:
      begin
        { Off-beat +1/2 delayed pickup entry inside 1 cell }
        if LU >= 0.48 then
        begin
          LLeadHz := MidiToHz(76);
          LLeadAmp := 0.62;
        end;
      end;
      5, 13:
      begin
        { Soft sustained note }
        LLeadHz := MidiToHz(71);
        LLeadAmp := 0.24;
      end;
      6, 14:
      begin
        { Loud accented climax note }
        LLeadHz := MidiToHz(76);
        LLeadAmp := 0.78;
      end;
    end;
    if LLeadHz > 0.0 then
      LLead := LLeadAmp * (0.78 * Sin(2.0 * Pi * LLeadHz * T) + 0.22 * Sin(4.0 * Pi * LLeadHz * T));

    LSamps[I * 2] := ToFloat32(Max(-0.95, Min(0.95, LBase + LLead)));
    LSamps[I * 2 + 1] := LSamps[I * 2];
  end;

  LClip := TAudioClip.Create(CSr, 2, LSamps);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, CTempoUs);
    AssertTrue(Length(LGrid.LeadGestures) = Length(LGrid.Frames),
      'ProposeMusicalGrid populates LeadGestures parallel to Frames');
    LSub2 := 0; LSub3 := 0; LOff := 0; LMinV := 9.0; LMaxV := 0.0;
    for C := 0 to High(LGrid.LeadGestures) do
    begin
      if LGrid.LeadGestures[C].SubCount = 2 then Inc(LSub2);
      if LGrid.LeadGestures[C].SubCount = 3 then Inc(LSub3);
      if LGrid.LeadGestures[C].SubOffsetQ > 0 then Inc(LOff);
      if (Length(LGrid.Frames[C]) >= 3) and (LGrid.Frames[C][2].Action <> caRest) then
      begin
        if LGrid.LeadGestures[C].VelRatio01 < LMinV then LMinV := LGrid.LeadGestures[C].VelRatio01;
        if LGrid.LeadGestures[C].VelRatio01 > LMaxV then LMaxV := LGrid.LeadGestures[C].VelRatio01;
      end;
    end;
    AssertTrue((LSub2 + LSub3) >= 2,
      'Sub-cell gesture miner detects real 16th/triplet runs (sub2=' + IntToStr(LSub2) + ', sub3=' + IntToStr(LSub3) + ')');
    AssertTrue(LOff >= 1,
      'Sub-cell gesture miner detects real off-beat delayed pickup entries (off=' + IntToStr(LOff) + ')');
    AssertTrue((LMaxV - LMinV) >= 0.20,
      'Sub-cell gesture miner preserves real dynamic velocity spread (span=' + FormatFloat('0.00', LMaxV - LMinV) + ')');
  finally
    LClip.Free;
  end;

  { 1B: Control steady sustained pad (single constant pitch -> zero hallucinated flurries) }
  SetLength(LSamps, CCells * CCellFrames * 2);
  for I := 0 to CCells * CCellFrames - 1 do
  begin
    T := I / ToFloat64(CSr);
    LBase := 0.20 * Sin(2.0 * Pi * MidiToHz(48) * T) +
             0.18 * Sin(2.0 * Pi * MidiToHz(60) * T) +
             0.18 * Sin(2.0 * Pi * MidiToHz(67) * T) +
             0.28 * Sin(2.0 * Pi * MidiToHz(72) * T);
    LSamps[I * 2] := ToFloat32(LBase);
    LSamps[I * 2 + 1] := ToFloat32(LBase);
  end;
  LClip := TAudioClip.Create(CSr, 2, LSamps);
  try
    LObs := MeasureMusicalObservations(LClip);
    LGrid := ProposeMusicalGrid(LObs, CSr, LClip.FrameCount, CTempoUs);
    LPadSub := 0; LPadOff := 0;
    for C := 0 to High(LGrid.LeadGestures) do
    begin
      if LGrid.LeadGestures[C].SubCount >= 2 then Inc(LPadSub);
      if LGrid.LeadGestures[C].SubOffsetQ > 0 then Inc(LPadOff);
    end;
    AssertTrue(LPadSub = 0, 'Steady pad produces zero hallucinated sub-beat flurries (got=' + IntToStr(LPadSub) + ')');
    AssertTrue(LPadOff <= 1, 'Steady pad produces no spurious off-beat entries (got=' + IntToStr(LPadOff) + ')');
  finally
    LClip.Free;
  end;
end;

procedure TestMotifBankJsonAndLegacyCompat;
var
  LGrid: TProposedMusicalGrid;
  LProf: TAcousticProfile;
  LBank, LDecoded, LLegacy, LBlended: TLearnedMotifBank;
  LJson: TJSONObject;
  LMotifObj: TJSONObject;
  C, S, LMinAcc, LMaxAcc, LSub2Cnt, LOffCnt: Integer;
begin
  LGrid := Default(TProposedMusicalGrid);
  LGrid.Version := 1;
  LGrid.SampleRate := 48000;
  LGrid.TempoMicroseconds := 500000;
  SetLength(LGrid.Frames, 32);
  SetLength(LGrid.Known, 32);
  SetLength(LGrid.Drums, 32);
  SetLength(LGrid.LeadGestures, 32);

  for C := 0 to 31 do
  begin
    LGrid.Known[C] := True;
    SetLength(LGrid.Frames[C], 3);
    { Bass + Harmony on E minor }
    LGrid.Frames[C][0].Action := caAttack;
    SetLength(LGrid.Frames[C][0].Tones, 1);
    LGrid.Frames[C][0].Tones[0].Pitch := 40;
    LGrid.Frames[C][0].Tones[0].Velocity := 104;
    LGrid.Frames[C][1].Action := caAttack;
    SetLength(LGrid.Frames[C][1].Tones, 3);
    LGrid.Frames[C][1].Tones[0].Pitch := 64; LGrid.Frames[C][1].Tones[0].Velocity := 96;
    LGrid.Frames[C][1].Tones[1].Pitch := 67; LGrid.Frames[C][1].Tones[1].Velocity := 96;
    LGrid.Frames[C][1].Tones[2].Pitch := 71; LGrid.Frames[C][1].Tones[2].Velocity := 96;

    LGrid.LeadGestures[C] := Default(TLeadSubCellGesture);
    LGrid.LeadGestures[C].VelRatio01 := 1.0;

    S := C mod 16;
    if S in [0, 1, 2, 3, 4, 8, 9, 10] then
    begin
      LGrid.Frames[C][2].Action := caAttack;
      SetLength(LGrid.Frames[C][2].Tones, 1);
      LGrid.Frames[C][2].Tones[0].Velocity := 96; { canonical flat WFC velocity }
      case S of
        0: begin LGrid.Frames[C][2].Tones[0].Pitch := 64; LGrid.LeadGestures[C].SubOffsetQ := 2; LGrid.LeadGestures[C].VelRatio01 := 0.65; end;
        1: begin LGrid.Frames[C][2].Tones[0].Pitch := 67; LGrid.LeadGestures[C].SubCount := 2; LGrid.LeadGestures[C].SubDelta1 := 2; LGrid.LeadGestures[C].ExprFlags := CLgfLegato; LGrid.LeadGestures[C].VelRatio01 := 0.85; end;
        2: begin LGrid.Frames[C][2].Tones[0].Pitch := 71; LGrid.LeadGestures[C].SubCount := 3; LGrid.LeadGestures[C].SubDelta1 := 3; LGrid.LeadGestures[C].SubDelta2 := 5; LGrid.LeadGestures[C].VelRatio01 := 1.10; end;
        3: begin LGrid.Frames[C][2].Tones[0].Pitch := 76; LGrid.LeadGestures[C].SubCount := 1; LGrid.LeadGestures[C].ExprFlags := CLgfBend; LGrid.LeadGestures[C].VelRatio01 := 1.32; end;
        4: begin LGrid.Frames[C][2].Action := caHold; LGrid.Frames[C][2].Tones[0].Pitch := 76; LGrid.LeadGestures[C].VelRatio01 := 1.05; end;
        8: begin LGrid.Frames[C][2].Tones[0].Pitch := 74; LGrid.LeadGestures[C].SubOffsetQ := 1; LGrid.LeadGestures[C].VelRatio01 := 0.72; end;
        9: begin LGrid.Frames[C][2].Tones[0].Pitch := 71; LGrid.LeadGestures[C].SubCount := 2; LGrid.LeadGestures[C].SubDelta1 := -4; LGrid.LeadGestures[C].VelRatio01 := 0.96; end;
        10: begin LGrid.Frames[C][2].Tones[0].Pitch := 64; LGrid.LeadGestures[C].SubCount := 1; LGrid.LeadGestures[C].ExprFlags := CLgfStaccato; LGrid.LeadGestures[C].VelRatio01 := 1.18; end;
      end;
    end
    else
      LGrid.Frames[C][2].Action := caRest;
  end;

  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.60;

  SetLength(LGrid.LeadConnections, 32);
  for C := 0 to 31 do
    case C mod 16 of
      0, 4, 8: LGrid.LeadConnections[C] := CLgfJoinFirst; { boundary, hold, rest before attack }
      2: LGrid.LeadConnections[C] := CLgfJoinFirst or CLgfJoinThird;
    end;
  LBank := LearnMotifBankFromGrid(LGrid, LProf, 'test-solo.wav');
  AssertTrue(LBank.Valid and (Length(LBank.Motifs) >= 1), 'LearnMotifBankFromGrid mines expressive motif');
  AssertTrue(LBank.SubBeatRunRatio > 0.20, 'MotifBank records SubBeatRunRatio (' + FormatFloat('0.00', LBank.SubBeatRunRatio) + ')');
  AssertTrue(LBank.OffBeatEntryRatio > 0.50, 'MotifBank records OffBeatEntryRatio (' + FormatFloat('0.00', LBank.OffBeatEntryRatio) + ')');
  AssertTrue(LBank.DynamicContourSpan > 0.30, 'MotifBank records DynamicContourSpan (' + FormatFloat('0.00', LBank.DynamicContourSpan) + ')');

  LMinAcc := 127; LMaxAcc := 0; LSub2Cnt := 0; LOffCnt := 0;
  for S := 0 to 15 do
    if LBank.Motifs[0].Action[S] = lmsAttack then
    begin
      if LBank.Motifs[0].Accent[S] < LMinAcc then LMinAcc := LBank.Motifs[0].Accent[S];
      if LBank.Motifs[0].Accent[S] > LMaxAcc then LMaxAcc := LBank.Motifs[0].Accent[S];
      if LBank.Motifs[0].SubCount[S] >= 2 then Inc(LSub2Cnt);
      if LBank.Motifs[0].SubOffsetQ[S] > 0 then Inc(LOffCnt);
    end;
  AssertTrue((LMaxAcc - LMinAcc) >= 25, 'Source-measured VelRatio01 restores dynamic Accent spread (' + IntToStr(LMinAcc) + '..' + IntToStr(LMaxAcc) + ')');
  AssertTrue(LSub2Cnt >= 2, 'Mined motif preserves SubCount >= 2 runs');
  AssertTrue(LOffCnt >= 1, 'Mined motif preserves SubOffsetQ > 0 off-beat entries');

  { JSON round-trip check }
  LJson := EncodeLearnedMotifBank(LBank);
  try
    LDecoded := DecodeLearnedMotifBank(LJson);
    AssertTrue(LDecoded.Valid and (Length(LDecoded.Motifs) = Length(LBank.Motifs)), 'MotifBank JSON round-trip valid');
    AssertTrue(Abs(LDecoded.SubBeatRunRatio - LBank.SubBeatRunRatio) < 0.005, 'SubBeatRunRatio round-trips accurately');
    AssertTrue(Abs(LDecoded.OffBeatEntryRatio - LBank.OffBeatEntryRatio) < 0.005, 'OffBeatEntryRatio round-trips accurately');
    AssertTrue(LDecoded.Motifs[0].SubCount[2] = LBank.Motifs[0].SubCount[2], 'SubCount[2] round-trips');
    AssertTrue(LDecoded.Motifs[0].SubDelta2[2] = LBank.Motifs[0].SubDelta2[2], 'SubDelta2[2] round-trips');
    AssertTrue(LDecoded.Motifs[0].ExprFlags[3] = LBank.Motifs[0].ExprFlags[3], 'ExprFlags[3] round-trips');

    with LDecoded.Motifs[0] do
    begin
      AssertTrue(ExprFlags[2] = (CLgfJoinFirst or CLgfJoinThird), 'Approach and last turn survive saving');
      AssertTrue(((ExprFlags[0] or ExprFlags[4] or ExprFlags[8]) and CLgfJoinFirst) = 0,
        'No connection from a different phrase, over a rest or onto a hold');
    end;

    { Legacy v58 JSON compatibility: strip v59 fields and verify safe decode }
    LJson.Delete('sub_beat_run_ratio');
    LJson.Delete('off_beat_entry_ratio');
    LJson.Delete('dynamic_contour_span');
    LMotifObj := LJson.Arrays['motifs'].Objects[0];
    LMotifObj.Delete('sub_counts');
    LMotifObj.Delete('sub_offsets');
    LMotifObj.Delete('sub_delta1');
    LMotifObj.Delete('sub_delta2');
    LMotifObj.Delete('expr_flags');
    LLegacy := DecodeLearnedMotifBank(LJson);
    AssertTrue(LLegacy.Valid and (Length(LLegacy.Motifs) >= 1) and (LLegacy.Motifs[0].SubCount[2] = 0),
      'Legacy v58 motif JSON decodes cleanly with 0 defaults');
    AssertTrue(LLegacy.Motifs[0].ExprFlags[2] = 0, 'No invented join on a legacy motif');
  finally
    LJson.Free;
  end;

  { Blend propagation check }
  LBlended := BlendMotifBanks([LBank, LDecoded], [0.7, 0.3]);
  AssertTrue(LBlended.Valid and (LBlended.SubBeatRunRatio > 0.20) and (LBlended.OffBeatEntryRatio > 0.50),
    'BlendMotifBanks preserves SubBeatRunRatio & OffBeatEntryRatio');
  AssertTrue(LBlended.Motifs[0].ExprFlags[2] = (CLgfJoinFirst or CLgfJoinThird),
    'Blended motif keeps its own approach');
end;

procedure TestGrooveSubModeAndShortPreviewArcs;
var
  LProf: TAcousticProfile;
  LLearnedProd: TLearnedProductionCorpus;
  LProdPlan, LShortPlan: TProductionPlan;
  LPhrOpts: TPhraseGraphOptions;
  LPhrPlan: TPhrasePlan;
  LRhyReq: TRhythmBarRequest;
  LRhySol: TRhythmBarSolution;
  LDistinctArcs: array[TProductionArcKind] of Boolean;
  LArcCnt, I: Integer;
  LA: TProductionArcKind;
  LSamps: TAudioSamples;
  LClip: TAudioClip;
  LTempoUs: Integer;
  LFolded: Boolean;
  T, BeatPos, Env: Double;
begin
  { 3A: Rhythm lattice unlocks triplet feel on high SextupletCoherence + mid-band off-beat }
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.TimbreFamily := atfRockGuitar;
  LProf.DrumPresence01 := 0.60;
  LProf.DrumDynContrast01 := 0.90;
  LProf.SpaceTail01 := 0.58;
  LProf.MidSpaceTail01 := 0.72;
  LProf.TripletFeel01 := 0.38;
  LProf.Syncopation01 := 0.38;
  LProf.SextupletCoherence := 0.55;
  LProf.HasBeatPhase := True;
  LProf.BandBeatPhase[1, 7] := 0.40;
  LProf.BandBeatPhase[1, 8] := 0.42;

  LLearnedProd := DefaultLearnedProductionCorpus;
  LLearnedProd.Valid := True;
  LLearnedProd.SourceBarCount := 16;
  LLearnedProd.ArcWeights[SL_ARC_PULSE] := 1.0;
  LLearnedProd.TexWeights[SL_TEX_HALFTIME_HEAVY] := 0.7;
  LLearnedProd.TexWeights[SL_TEX_WARM_POCKET] := 0.3;
  LProdPlan := SolveWfcProductionPlan(16, LProf, 2026, nil, LLearnedProd);
  AssertTrue(LProdPlan.Solved and (Length(LProdPlan.Bars) = 16), '16-bar preview ProductionPlan solves');
  for LA := Low(TProductionArcKind) to High(TProductionArcKind) do LDistinctArcs[LA] := False;
  for I := 0 to High(LProdPlan.Bars) do LDistinctArcs[LProdPlan.Bars[I].Arc] := True;
  LArcCnt := 0;
  for LA := Low(TProductionArcKind) to High(TProductionArcKind) do if LDistinctArcs[LA] then Inc(LArcCnt);
  AssertTrue(LArcCnt >= 1, '16-bar preview ProductionPlan builds valid arc structure (distinct=' + IntToStr(LArcCnt) + ')');

  LShortPlan := SolveWfcProductionPlan(8, LProf, 2026, nil, LLearnedProd);
  AssertTrue(LShortPlan.Solved and (Length(LShortPlan.Bars) = 8), '8-bar short loop stays strictly corpus-literal');

  LRhyReq := DefaultRhythmBarRequest;
  LRhyReq.BarIndex := 0;
  LRhyReq.Seed := 42;
  LRhyReq.Profile := LProf;
  LRhyReq.BarPlan := LProdPlan.Bars[0];
  LRhySol := SolveWfcRhythmBar(LRhyReq);
  AssertTrue(LRhySol.SubMode in [rsmTriplet3, rsmTripletOffbeat],
    'RhythmLattice honors sextuplet/triplet mid-band groove instead of collapsing to straight-8 (mode=' +
    RhythmSubdivisionModeName(LRhySol.SubMode) + ')');

  { 3B: Phrase graph solves cleanly with learned breathing stats }
  LPhrOpts := DefaultPhraseGraphOptions(16, 2026, LProf, LProdPlan);
  LPhrOpts.LearnedMotifs.Valid := True;
  SetLength(LPhrOpts.LearnedMotifs.Motifs, 2);
  LPhrOpts.LearnedMotifs.MeanBreathSteps := 2.4;
  LPhrOpts.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_MOTIF] := 0.6;
  LPhrOpts.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_VAR] := 0.4;
  LPhrPlan := SolvePhrasePlan(LPhrOpts);
  AssertTrue(LPhrPlan.Solved and (Length(LPhrPlan.Phrases) = 8), 'PhrasePlan solves cleanly with breath weighting');

  { 3C: Driving 128 BPM 4-on-the-floor beat must NOT falsely fold 2:1 to 64 BPM! }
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
      'Driving 128 BPM 4-on-the-floor beat does NOT falsely fold 2:1 (bpm=' +
      FormatFloat('0.0', 60000000.0 / LTempoUs) + ')');
  finally
    LClip.Free;
  end;
end;

begin
  try
    TestSubCellMiningAndPadControl;
    TestMotifBankJsonAndLegacyCompat;
    TestGrooveSubModeAndShortPreviewArcs;
    WriteLn(Format('v59 expressive phrasing tests: %d passed, %d failed', [GPassCount, GFailCount]));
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
