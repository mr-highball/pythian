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
program pythian_tests_wfc_orchestration;

{$mode delphi}{$H+}

uses
  SysUtils, Math, Classes, fpjson,
  pythian.audio, pythian.bus, pythian.wave,
  pythian.instrument, pythian.instrument.recipe, pythian.instrument.catalog,
  pythian.instrument.fingerprint, pythian.percussion,
  pythian.effects.catalog, pythian.effects.rack, pythian.mix.recipe, pythian.engine,
  pythian.acoustic.profile, pythian.music.form, pythian.music.stream,
  pythian.wfc.style.learner, pythian.wfc.production,
  pythian.wfc.phrase, pythian.wfc.rhythm.lattice,
  pythian.wfc.evolution, pythian.wfc.instrumental,
  pythian.wfc.instrumental.starter, pythian.wfc.instrumental.stream,
  pythian.wfc.percussion,
  pythian.tools.studio.sounds, pythian.tools.studio.style.json;

var
  GChecks: Integer = 0;
  GAuditDir: String = '';

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function RenderSectionClip(const ABassId, AHarmId, ALeadId: String;
  const AKit: TPercussionCharacter; const AIncludeCowbell: Boolean;
  const ASampleRate: Integer; const ASeed: Cardinal): TAudioClip;
var
  LEng: TPythianSynthEngine;
  LCat: TInstrumentRecipes;
  I: Integer;
  T: Double;
begin
  LCat := BuiltInInstrumentRecipes;
  LEng := TPythianSynthEngine.Create(ASampleRate, 3, ASeed, 48);
  try
    LEng.LoadRecipe(0, FindInstrumentRecipe(LCat, ABassId));
    LEng.LoadRecipe(1, FindInstrumentRecipe(LCat, AHarmId));
    LEng.LoadRecipe(2, FindInstrumentRecipe(LCat, ALeadId));
    LEng.SetDrumCharacter(AKit);
    { 4 bars at 120 BPM = 8.0 seconds }
    for I := 0 to 15 do
    begin
      T := I * 0.5;
      if (I mod 4) = 0 then
      begin
        LEng.ScheduleNote(0, 40 + ((I div 4) mod 2) * 5, 108, T, 0.90);
        LEng.ScheduleNote(1, 55, 92, T, 0.85);
        LEng.ScheduleNote(1, 59, 88, T + 0.01, 0.85);
        LEng.ScheduleNote(1, 64, 90, T + 0.02, 0.85);
      end
      else if (I mod 2) = 0 then
        LEng.ScheduleNote(0, 43, 98, T, 0.45);
      LEng.ScheduleNote(2, 67 + ((I * 3) mod 7), 100, T + 0.05, 0.36);
      if (I mod 2) = 0 then
        LEng.ScheduleDrum(pkKick, 114, T)
      else
        LEng.ScheduleDrum(pkSnare, 108, T);
      LEng.ScheduleDrum(pkClosedHat, 82, T + 0.25);
      if AIncludeCowbell then
        LEng.ScheduleDrum(pkCowbell, 118, T);
    end;
    Result := LEng.RenderClip(8.4);
  finally
    LEng.Free;
  end;
end;

procedure TestA_MiningAndRoundTrip;
var
  LClipA, LClipB: TAudioClip;
  LProfA, LProfB: TAcousticProfile;
  LProdA, LProdB: TLearnedProductionCorpus;
  LCorp, LDec: TLearnedOrchestrationCorpus;
  LAuxA, LAuxB: array[0..OrchestrationAuxCount - 1] of Double;
  LJson, LVObj: TJSONObject;
  I, LCondCount: Integer;
  LSumHL: Double;
  LResVec: TTimbreVector;
  LIsCond: Boolean;
begin
  WriteLn('--- Part A: 2-Section Mining, Aux Cowbell Detection & .pysg JSON Round-Trip ---');
  LClipA := RenderSectionClip('upright-bass', 'jazz-guitar', 'concert-flute', pcBrushedJazz, False, 48000, 101);
  LClipB := RenderSectionClip('picked-rock-bass', 'crunch-guitar', 'fuzz-guitar', pcLiveRock, True, 48000, 202);
  try
    LProfA := MeasureAcousticProfile(LClipA, 500000);
    LProfB := MeasureAcousticProfile(LClipB, 500000);
    Check(LProfA.Valid and LProfA.HasBandTimbres, 'Section A should produce valid 4-band timbre profile');
    Check(LProfB.Valid and LProfB.HasBandTimbres, 'Section B should produce valid 4-band timbre profile');
    Check(LProfB.PercAux.Metallic01 > LProfA.PercAux.Metallic01,
      Format('Cowbell section Metallic01 (%.3f) should exceed brushed jazz section (%.3f)',
        [LProfB.PercAux.Metallic01, LProfA.PercAux.Metallic01]));

    ScoreAuxPercussionFromProfile(LProfA, LAuxA);
    ScoreAuxPercussionFromProfile(LProfB, LAuxB);
    WriteLn(Format('  Aux scores: Jazz Metallic=%.3f (cowbell=%.3f) | Rock+Cowbell Metallic=%.3f (cowbell=%.3f)',
      [LProfA.PercAux.Metallic01, LAuxA[Ord(oakCowbell)],
       LProfB.PercAux.Metallic01, LAuxB[Ord(oakCowbell)]]));
    Check(LAuxB[Ord(oakCowbell)] > LAuxA[Ord(oakCowbell)],
      'Cowbell probability should be higher on cowbell section than brushed jazz section');

    LProdA := DefaultLearnedProductionCorpus;
    LProdB := DefaultLearnedProductionCorpus;
    LCorp := LearnOrchestrationCorpusFromWindows(
      [LProfA, LProfB], [LProdA, LProdB], [1.0, 1.0], [0, 0], 'Two-Section Audit');
    Check(LCorp.Valid, 'Mined orchestration corpus must be valid');
    Check(Length(LCorp.Voices) >= 3, 'Mined corpus should retain >= 3 voices, got ' + IntToStr(Length(LCorp.Voices)));
    Check(LCorp.SourceWindowCount = 2, 'SourceWindowCount should be 2');
    LSumHL := 0.0;
    for I := 0 to High(LCorp.HarmLeadCooccur) do
      LSumHL := LSumHL + LCorp.HarmLeadCooccur[I];
    Check(LSumHL > 0.9, 'HarmLeadCooccur should carry probability mass');
    WriteLn('  Mined corpus summary: ' + SummarizeLearnedOrchestrationCorpus(LCorp));

    LJson := EncodeLearnedOrchestrationCorpus(LCorp);
    try
      LDec := DecodeLearnedOrchestrationCorpus(LJson);
      { Strip optional *_timbre arrays to verify legacy v10 backward compatibility }
      for I := 0 to LJson.Arrays['voices'].Count - 1 do
      begin
        LVObj := LJson.Arrays['voices'].Objects[I];
        if LVObj.Find('bass_timbre') <> nil then LVObj.Delete('bass_timbre');
        if LVObj.Find('harm_timbre') <> nil then LVObj.Delete('harm_timbre');
        if LVObj.Find('lead_timbre') <> nil then LVObj.Delete('lead_timbre');
      end;
      LResVec := ResolveOrchestrationVoiceTimbre(DecodeLearnedOrchestrationCorpus(LJson),
        LCorp.Voices[0].InstrumentId, 1, LProfA, LIsCond);
      Check((not LIsCond) and LResVec.Valid,
        'Legacy orchestration JSON without voice timbres must fall back cleanly to global band timbre');
    finally
      LJson.Free;
    end;
    Check(LDec.Valid and (Length(LDec.Voices) = Length(LCorp.Voices)),
      'Decoded orchestration corpus voice count mismatch');
    Check(Length(LDec.HarmLeadCooccur) = Length(LCorp.HarmLeadCooccur),
      'Decoded HarmLeadCooccur length mismatch');
    LCondCount := 0;
    for I := 0 to High(LCorp.Voices) do
    begin
      Check(LDec.Voices[I].InstrumentId = LCorp.Voices[I].InstrumentId,
        'Decoded voice ID mismatch at ' + IntToStr(I));
      Check(Abs(LDec.Voices[I].ObservedWeight - LCorp.Voices[I].ObservedWeight) < 1e-4,
        'Decoded voice weight mismatch at ' + IntToStr(I));
      if LCorp.Voices[I].BassTimbre.Valid then
      begin
        Inc(LCondCount);
        Check(LDec.Voices[I].BassTimbre.Valid and
          (Abs(LDec.Voices[I].BassTimbre.Grit01 - LCorp.Voices[I].BassTimbre.Grit01) < 0.002),
          'Decoded BassTimbre mismatch at ' + IntToStr(I));
      end;
      if LCorp.Voices[I].HarmTimbre.Valid then
      begin
        Inc(LCondCount);
        Check(LDec.Voices[I].HarmTimbre.Valid and
          (Abs(LDec.Voices[I].HarmTimbre.Grit01 - LCorp.Voices[I].HarmTimbre.Grit01) < 0.002),
          'Decoded HarmTimbre mismatch at ' + IntToStr(I));
      end;
      if LCorp.Voices[I].LeadTimbre.Valid then
      begin
        Inc(LCondCount);
        Check(LDec.Voices[I].LeadTimbre.Valid and
          (Abs(LDec.Voices[I].LeadTimbre.Grit01 - LCorp.Voices[I].LeadTimbre.Grit01) < 0.002),
          'Decoded LeadTimbre mismatch at ' + IntToStr(I));
      end;
    end;
    Check(LCondCount >= 3, 'Mined orchestration corpus must populate class-conditional voice timbres');
    for I := 0 to OrchestrationAuxCount - 1 do
      Check(Abs(LDec.AuxWeights[I] - LCorp.AuxWeights[I]) < 1e-4,
        'Decoded aux weight mismatch');
  finally
    LClipA.Free;
    LClipB.Free;
  end;
  WriteLn('  OK: Part A passed.');
end;

function MakeBlendedJazzRockStyle: TLearnedStyleGraph;
var
  LJazz, LRock: TLearnedStyleGraph;
  LIdx: Integer;
  LVClean, LVRock: TTimbreVector;
begin
  LVClean := DefaultTimbreVector;
  LVClean.Valid := True;
  LVClean.Centroid01 := 0.36;
  LVClean.Grit01 := 0.10;
  LVClean.Flatness01 := 0.14;
  LVClean.OddHarmonic01 := 0.25;

  LVRock := DefaultTimbreVector;
  LVRock.Valid := True;
  LVRock.Centroid01 := 0.62;
  LVRock.Grit01 := 0.84;
  LVRock.Flatness01 := 0.58;
  LVRock.OddHarmonic01 := 0.78;

  LJazz := DefaultLearnedStyleGraph;
  LJazz.Valid := True;
  LJazz.DonorLabel := 'Jazz Flute Quartet';
  LJazz.Profile := DefaultAcousticProfile;
  LJazz.Profile.Valid := True;
  LJazz.Profile.Brightness01 := 0.56;
  LJazz.Profile.Grit01 := 0.14;
  LJazz.Profile.SpaceTail01 := 0.52;
  LJazz.OrchestrationCorpus := MakeAuthoredOrchestrationCorpus(
    'upright-bass', 'jazz-guitar', 'concert-flute', pcBrushedJazz, oakNone, 'Jazz Flute Quartet');
  LIdx := FindOrchestrationVoiceIndex(LJazz.OrchestrationCorpus, 'jazz-guitar');
  if LIdx >= 0 then LJazz.OrchestrationCorpus.Voices[LIdx].HarmTimbre := LVClean;
  LIdx := FindOrchestrationVoiceIndex(LJazz.OrchestrationCorpus, 'concert-flute');
  if LIdx >= 0 then LJazz.OrchestrationCorpus.Voices[LIdx].LeadTimbre := LVClean;

  LRock := DefaultLearnedStyleGraph;
  LRock.Valid := True;
  LRock.DonorLabel := 'Rock + Cowbell';
  LRock.Profile := DefaultAcousticProfile;
  LRock.Profile.Valid := True;
  LRock.Profile.Brightness01 := 0.64;
  LRock.Profile.Grit01 := 0.72;
  LRock.Profile.GuitarFuzz01 := 0.68;
  LRock.Profile.SpaceTail01 := 0.34;
  LRock.OrchestrationCorpus := MakeAuthoredOrchestrationCorpus(
    'picked-rock-bass', 'crunch-guitar', 'fuzz-guitar', pcLiveRock, oakCowbell, 'Rock + Cowbell');
  LIdx := FindOrchestrationVoiceIndex(LRock.OrchestrationCorpus, 'crunch-guitar');
  if LIdx >= 0 then LRock.OrchestrationCorpus.Voices[LIdx].HarmTimbre := LVRock;
  LIdx := FindOrchestrationVoiceIndex(LRock.OrchestrationCorpus, 'fuzz-guitar');
  if LIdx >= 0 then LRock.OrchestrationCorpus.Voices[LIdx].LeadTimbre := LVRock;

  Result := BlendStyleGraphs([LJazz, LRock], [0.5, 0.5], True);
end;

procedure TestB_BlendNeighborPreservation;
var
  LBlended: TLearnedStyleGraph;
  C: TLearnedOrchestrationCorpus;
  N, IJazzGtr, IFlute, ICrunch, IFuzz: Integer;
  WJazzFlute, WJazzFuzz, WRockFuzz, WRockFlute: Double;
  WJazzKit, WJazzRockKit, WRockKit, WRockJazzKit: Double;
  LTJazz, LTRock: TTimbreVector;
  LIsCondJ, LIsCondR: Boolean;
begin
  WriteLn('--- Part B: Neighbor-Preserving Style Blending (Jazz Guitar+Flute x Rock+Cowbell) ---');
  LBlended := MakeBlendedJazzRockStyle;
  C := LBlended.OrchestrationCorpus;
  Check(C.Valid, 'Blended orchestration corpus must be valid');
  N := Length(C.Voices);
  Check(N >= 6, 'Blended Jazz+Rock corpus must contain all 6 distinct voices, got ' + IntToStr(N));

  IJazzGtr := FindOrchestrationVoiceIndex(C, 'jazz-guitar');
  IFlute := FindOrchestrationVoiceIndex(C, 'concert-flute');
  ICrunch := FindOrchestrationVoiceIndex(C, 'crunch-guitar');
  IFuzz := FindOrchestrationVoiceIndex(C, 'fuzz-guitar');
  Check((IJazzGtr >= 0) and (IFlute >= 0) and (ICrunch >= 0) and (IFuzz >= 0),
    'All 4 signature harmony/lead voices must exist in blended corpus');

  WJazzFlute := C.HarmLeadCooccur[IJazzGtr * N + IFlute];
  WJazzFuzz := C.HarmLeadCooccur[IJazzGtr * N + IFuzz];
  WRockFuzz := C.HarmLeadCooccur[ICrunch * N + IFuzz];
  WRockFlute := C.HarmLeadCooccur[ICrunch * N + IFlute];
  WriteLn(Format('  Harm<->Lead co-occur: jazz-gtr<->flute=%.3f vs jazz-gtr<->fuzz=%.3f | crunch<->fuzz=%.3f vs crunch<->flute=%.3f',
    [WJazzFlute, WJazzFuzz, WRockFuzz, WRockFlute]));
  Check(WJazzFlute > WJazzFuzz * 2.0, 'Blend must preserve jazz-guitar <-> concert-flute neighbor pair');
  Check(WRockFuzz > WRockFlute * 2.0, 'Blend must preserve crunch-guitar <-> fuzz-guitar neighbor pair');

  WJazzKit := C.HarmKitCooccur[IJazzGtr * OrchestrationKitCount + Ord(pcBrushedJazz)];
  WJazzRockKit := C.HarmKitCooccur[IJazzGtr * OrchestrationKitCount + Ord(pcLiveRock)];
  WRockKit := C.HarmKitCooccur[ICrunch * OrchestrationKitCount + Ord(pcLiveRock)];
  WRockJazzKit := C.HarmKitCooccur[ICrunch * OrchestrationKitCount + Ord(pcBrushedJazz)];
  Check(WJazzKit > WJazzRockKit * 2.0, 'Blend must preserve jazz-guitar <-> brushed_jazz kit affinity');
  Check(WRockKit > WRockJazzKit * 2.0, 'Blend must preserve crunch-guitar <-> live_rock kit affinity');
  Check(C.AuxWeights[Ord(oakCowbell)] > 0.15,
    Format('Blended corpus must retain cowbell aux mass (got %.3f)', [C.AuxWeights[Ord(oakCowbell)]]));
  { Class-conditional anti-blurring: jazz-guitar must stay clean (0.10 grit) while
    crunch-guitar keeps heavy rock grit (0.84) inside the same 50/50 blended style! }
  LTJazz := ResolveOrchestrationVoiceTimbre(C, 'jazz-guitar', 1, LBlended.Profile, LIsCondJ);
  LTRock := ResolveOrchestrationVoiceTimbre(C, 'crunch-guitar', 1, LBlended.Profile, LIsCondR);
  WriteLn(Format('  Class-conditional grit: jazz-guitar=%.2f (cond=%s) vs crunch-guitar=%.2f (cond=%s)',
    [LTJazz.Grit01, BoolToStr(LIsCondJ, True), LTRock.Grit01, BoolToStr(LIsCondR, True)]));
  Check(LIsCondJ and LIsCondR and (LTJazz.Grit01 < 0.20) and (LTRock.Grit01 > 0.70),
    'Class-conditional voice timbres must NOT blur into a beige mean on multi-style blends');
  WriteLn('  OK: Part B passed.');
end;

procedure TestC_11PassGraph2_AndRhythmAux;
var
  LBlended: TLearnedStyleGraph;
  LOrchCfg, LLockCfg: TProductionOrchestrationConfig;
  LPins: TProductionBarPins;
  LPlan, LPlan2, LLockedPlan: TProductionPlan;
  LRReq: TRhythmBarRequest;
  LRSol: TRhythmBarSolution;
  I, LUniqueLeads, LUniqueKits, LCowbellBars: Integer;
  LLeadsSeen: TStringList;
  LKitsSeen: set of TPercussionCharacter;
begin
  WriteLn('--- Part C: 11-Pass Linked Graph 2, Bar Pins & Graph 4 rhtAux ---');
  LBlended := MakeBlendedJazzRockStyle;
  LOrchCfg := DefaultProductionOrchestrationConfig;
  LOrchCfg.Enabled := True;
  LOrchCfg.DynamicMode := True;
  LOrchCfg.Corpus := CopyLearnedOrchestrationCorpus(LBlended.OrchestrationCorpus);
  LOrchCfg.DefaultBassId := 'upright-bass';
  LOrchCfg.DefaultHarmId := 'jazz-guitar';
  LOrchCfg.DefaultLeadId := 'concert-flute';
  LOrchCfg.DefaultKit := pcBrushedJazz;
  LOrchCfg.DefaultAux := oakCowbell;

  SetLength(LPins, 2);
  LPins[0] := Default(TProductionBarPin);
  LPins[0].BarIndex := 0;
  LPins[0].BassInstId := 'upright-bass';
  LPins[0].HarmInstId := 'jazz-guitar';
  LPins[0].LeadInstId := 'concert-flute';
  LPins[0].PercToken := OrchestrationPercToken(pcBrushedJazz, oakNone);

  LPins[1] := Default(TProductionBarPin);
  LPins[1].BarIndex := 8;
  LPins[1].BassInstId := 'picked-rock-bass';
  LPins[1].HarmInstId := 'crunch-guitar';
  LPins[1].LeadInstId := 'fuzz-guitar';
  LPins[1].PercToken := OrchestrationPercToken(pcLiveRock, oakCowbell);

  LPlan := SolveWfcProductionPlan(16, LBlended.Profile, 4242, LPins,
    DefaultLearnedProductionCorpus, LOrchCfg);
  LPlan2 := SolveWfcProductionPlan(16, LBlended.Profile, 4242, LPins,
    DefaultLearnedProductionCorpus, LOrchCfg);

  Check(LPlan.Enabled and LPlan.Solved, '11-pass Graph 2 plan must solve');
  Check(LPlan.PassCount = WfcProductionOrchestratedPassCount,
    'Expected 11 passes, got ' + IntToStr(LPlan.PassCount));
  Check(LPlan.OrchestrationEnabled, 'OrchestrationEnabled must be True');
  Check((LPlan.Bars[0].BassInstId = 'upright-bass') and
        (LPlan.Bars[0].HarmInstId = 'jazz-guitar') and
        (LPlan.Bars[0].LeadInstId = 'concert-flute') and
        (LPlan.Bars[0].PercKit = pcBrushedJazz) and
        (LPlan.Bars[0].AuxPerc = oakNone),
    'Bar 0 orchestration pins were not respected');
  Check((LPlan.Bars[8].BassInstId = 'picked-rock-bass') and
        (LPlan.Bars[8].HarmInstId = 'crunch-guitar') and
        (LPlan.Bars[8].LeadInstId = 'fuzz-guitar') and
        (LPlan.Bars[8].PercKit = pcLiveRock) and
        (LPlan.Bars[8].AuxPerc = oakCowbell),
    'Bar 8 orchestration pins were not respected');

  LLeadsSeen := TStringList.Create;
  try
    LLeadsSeen.Sorted := True;
    LLeadsSeen.Duplicates := dupIgnore;
    LKitsSeen := [];
    LCowbellBars := 0;
    for I := 0 to High(LPlan.Bars) do
    begin
      Check(LPlan.Bars[I].LeadInstId = LPlan2.Bars[I].LeadInstId, '11-pass Graph 2 must be deterministic');
      Check(LPlan.Bars[I].PercToken = LPlan2.Bars[I].PercToken, '11-pass PercToken must be deterministic');
      LLeadsSeen.Add(LPlan.Bars[I].LeadInstId);
      Include(LKitsSeen, LPlan.Bars[I].PercKit);
      if LPlan.Bars[I].AuxPerc = oakCowbell then Inc(LCowbellBars);
    end;
    LUniqueLeads := LLeadsSeen.Count;
  finally
    LLeadsSeen.Free;
  end;
  LUniqueKits := 0;
  for I := Ord(Low(TPercussionCharacter)) to Ord(High(TPercussionCharacter)) do
    if TPercussionCharacter(I) in LKitsSeen then Inc(LUniqueKits);
  WriteLn(Format('  11-Pass Plan: %d unique leads, %d unique kits, %d cowbell bars | %s',
    [LUniqueLeads, LUniqueKits, LCowbellBars, LPlan.OrchestrationVoicesSummary]));
  Check(LUniqueLeads >= 2, 'Dynamic blended solve should use >= 2 distinct lead instruments');
  Check(LUniqueKits >= 2, 'Dynamic blended solve should use >= 2 distinct percussion kits');
  Check(LCowbellBars >= 1, 'Dynamic blended solve should include cowbell bar(s)');

  { Verify lock_trio mode locks all bars to the default trio }
  LLockCfg := CopyProductionOrchestrationConfig(LOrchCfg);
  LLockCfg.DynamicMode := False;
  LLockedPlan := SolveWfcProductionPlan(8, LBlended.Profile, 4242, nil,
    DefaultLearnedProductionCorpus, LLockCfg);
  for I := 0 to High(LLockedPlan.Bars) do
  begin
    Check((LLockedPlan.Bars[I].BassInstId = 'upright-bass') and
          (LLockedPlan.Bars[I].HarmInstId = 'jazz-guitar') and
          (LLockedPlan.Bars[I].LeadInstId = 'concert-flute') and
          (LLockedPlan.Bars[I].PercKit = pcBrushedJazz),
      'Lock-trio mode must lock every bar to default trio');
  end;

  { Graph 4 2D Rhythm Lattice with AuxPerc = oakCowbell }
  LRReq := Default(TRhythmBarRequest);
  LRReq.Seed := 777;
  LRReq.BarIndex := 8;
  LRReq.GlobalBarIndex := 8;
  LRReq.BarPlan := LPlan.Bars[8];
  LRReq.Profile := LBlended.Profile;
  LRReq.AllowBass := True;
  LRReq.AllowKick := True;
  LRReq.AllowSnare := True;
  LRReq.AllowHat := True;
  LRReq.AllowCrash := True;
  LRReq.AllowToms := True;
  LRReq.DrumScale := 1.0;
  LRReq.AuxPerc := oakCowbell;
  LRSol := SolveWfcRhythmBar(LRReq);
  Check(LRSol.Solved, 'Graph 4 with oakCowbell must solve');
  Check(LRSol.AuxCount > 0, 'Graph 4 with oakCowbell must emit AuxCount > 0, got ' + IntToStr(LRSol.AuxCount));
  Check(LRSol.LimbCollisions = 0, 'Graph 4 must maintain 0 limb collisions');
  WriteLn(Format('  Graph 4 AuxPerc: AuxCount=%d Kick=%d SnareMain=%d Hat=%d LimbCollisions=%d',
    [LRSol.AuxCount, LRSol.KickCount, LRSol.SnareMainCount, LRSol.HatCount, LRSol.LimbCollisions]));
  WriteLn('  OK: Part C passed.');
end;

procedure TestD_48kDynamicStreamEvolutionAndDualBusAudit;
const
  CRate = 48000;
  CBars = 12;
var
  LBlended: TLearnedStyleGraph;
  LStarter: TInstrumentalStarter;
  LRoles: TInstrumentalRoles;
  LDrums: TPercussionDefinitions;
  LRecipeInsts: array[0..2] of TRecipeInstrument;
  LCat: TInstrumentRecipes;
  LMix: TStemMixRecipe;
  LCleanParts: TPartMixRecipes;
  LGraph, LGraph2: TBusGraph;
  LCleanOff, LStemOff, LMasterBus: Integer;
  LStemBuses: array[0..5] of Integer;
  LOpt: TInstrumentalStreamOptions;
  LPins: TProductionBarPins;
  LStream, LStream2: TInstrumentalMusicStream;
  LMaster, LMaster2, LAllPCM: TAudioSamples;
  LStems, LStems2: TBusSampleBlocks;
  LEvoRep: TWfcEvolutionReport;
  LFinalPlan: TProductionPlan;
  I, B, LFrameCount, LAt, LBarFrames: Integer;
  LPeak, LSumSq, LRmsDb, LMaxJumpInt, LMaxJumpBnd, LJump: Double;
  LSec0Rms, LSec1Rms, LSec2Rms: Double;
  LOutPath: String;
  LClipOut: TAudioClip;
begin
  WriteLn('--- Part D: 48 kHz Dynamic Multi-Instrument Stream + 3-Round Evolution + Dual-Class Mix Audit ---');
  LBlended := MakeBlendedJazzRockStyle;
  LCat := BuiltInInstrumentRecipes;
  LStarter := TInstrumentalStarter.Create(0, True, nil, 2);
  LGraph := nil;
  LGraph2 := nil;
  LStream := nil;
  LStream2 := nil;
  FillChar(LRecipeInsts, SizeOf(LRecipeInsts), 0);
  try
    LRoles := LStarter.CopyRoles;
    LDrums := LStarter.CopyPercussion(CRate);
    LRecipeInsts[0] := TRecipeInstrument.Create(FindInstrumentRecipe(LCat, 'picked-rock-bass'), CRate);
    LRecipeInsts[1] := TRecipeInstrument.Create(FindInstrumentRecipe(LCat, 'crunch-guitar'), CRate);
    LRecipeInsts[2] := TRecipeInstrument.Create(FindInstrumentRecipe(LCat, 'fuzz-guitar'), CRate);
    for I := 0 to 2 do
    begin
      LRoles[I].Instrument := LRecipeInsts[I].Instrument;
      LRoles[I].OutputBus := I;
      LDrums[I].OutputBus := 3 + I;
    end;

    LMix := DefaultStemMixRecipe(6);
    SetLength(LMix.Parts[1].Effects, 1);
    LMix.Parts[1].Effects[0] := DefaultEffectRecipe(ceDrive);
    SetLength(LMix.Parts[2].Effects, 1);
    LMix.Parts[2].Effects[0] := DefaultEffectRecipe(ceDrive);
    SetLength(LMix.MasterEffects, 1);
    LMix.MasterEffects[0] := DefaultEffectRecipe(ceLimiter);
    LCleanParts := StudioCleanCompanionParts(LBlended.Profile, CRate);

    LGraph := CreateDualClassStemMixGraph(LMix, LCleanParts, CRate, LCleanOff, LStemOff, LMasterBus);
    LGraph2 := CreateDualClassStemMixGraph(LMix, LCleanParts, CRate, LCleanOff, LStemOff, LMasterBus);
    Check((LCleanOff = 6) and (LStemOff = 9) and (LMasterBus = 15),
      Format('Expected Dual-Class offsets (6,9,15), got (%d,%d,%d)', [LCleanOff, LStemOff, LMasterBus]));
    for I := 0 to 5 do LStemBuses[I] := LStemOff + I;

    { Pin 3 clean 4-bar sections: Bars 0..3 Jazz+Flute (Clean Bus), Bars 4..7 Rock+Cowbell (Driven Bus), Bars 8..11 Jazz+Flute }
    SetLength(LPins, CBars);
    for B := 0 to CBars - 1 do
    begin
      LPins[B] := Default(TProductionBarPin);
      LPins[B].BarIndex := B;
      if (B >= 4) and (B <= 7) then
      begin
        LPins[B].ArcToken := 'arc_peak';
        LPins[B].BassInstId := 'picked-rock-bass';
        LPins[B].HarmInstId := 'crunch-guitar';
        LPins[B].LeadInstId := 'fuzz-guitar';
        LPins[B].PercToken := OrchestrationPercToken(pcLiveRock, oakCowbell);
      end
      else
      begin
        LPins[B].ArcToken := 'arc_pulse';
        LPins[B].BassInstId := 'upright-bass';
        LPins[B].HarmInstId := 'jazz-guitar';
        LPins[B].LeadInstId := 'concert-flute';
        LPins[B].PercToken := OrchestrationPercToken(pcBrushedJazz, oakNone);
      end;
    end;

    LBarFrames := CRate * 2; // 120 BPM => 2.0s per bar
    LOpt := DefaultInstrumentalStreamOptions(Int64(CBars) * LBarFrames);
    LOpt.TailFrames := CRate;
    LOpt.TempoMicroseconds := 500000;
    LOpt.Seed := 5555;
    LOpt.EnableProductionGraph := True;
    LOpt.EvolutionSteps := 3;
    LOpt.AcousticProfile := LBlended.Profile;
    LOpt.ProductionPins := LPins;
    LOpt.CleanBusOffset := LCleanOff;
    LOpt.OrchestrationConfig.Enabled := True;
    LOpt.OrchestrationConfig.DynamicMode := True;
    LOpt.OrchestrationConfig.Corpus := CopyLearnedOrchestrationCorpus(LBlended.OrchestrationCorpus);
    LOpt.OrchestrationConfig.DefaultBassId := 'upright-bass';
    LOpt.OrchestrationConfig.DefaultHarmId := 'jazz-guitar';
    LOpt.OrchestrationConfig.DefaultLeadId := 'concert-flute';
    LOpt.OrchestrationConfig.DefaultKit := pcBrushedJazz;
    LOpt.OrchestrationConfig.DefaultAux := oakCowbell;

    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LRoles, LDrums, LGraph, LOpt, LStarter.ContextModel);
    LStream2 := TInstrumentalMusicStream.Create(LStarter.Config, LRoles, LDrums, LGraph2, LOpt, LStarter.ContextModel);

    LEvoRep := LStream.CopyEvolutionReport;
    LFinalPlan := LStream.CopyProductionPlan;
    Check(LEvoRep.Enabled and (LEvoRep.StepsCompleted = 3),
      'Integrated stream WFC evolution should complete 3 rounds');
    Check((LFinalPlan.Bars[0].LeadInstId = 'concert-flute') and
          (LFinalPlan.Bars[4].LeadInstId = 'fuzz-guitar') and
          (LFinalPlan.Bars[4].AuxPerc = oakCowbell) and
          (LFinalPlan.Bars[8].LeadInstId = 'concert-flute'),
      'Evolved stream plan must preserve section orchestration pins');
    WriteLn(Format('  Integrated 3-Round Evolution: mutated=%d/%d cells, G4 bars=%d',
      [LEvoRep.TotalCellsMutated, LEvoRep.TotalCells, LEvoRep.Graph4BarsMutated]));

    SetLength(LAllPCM, 0);
    LFrameCount := 0;
    while LStream.ReadOutputs(2048, LStemBuses, LMaster, LStems) do
    begin
      Check(LStream2.ReadOutputs(2048, LStemBuses, LMaster2, LStems2),
        'Determinism replay stream ended early');
      Check(Length(LMaster) = Length(LMaster2), 'Determinism chunk length mismatch');
      for I := 0 to High(LMaster) do
      begin
        Check(not IsNan(LMaster[I]) and not IsInfinite(LMaster[I]), 'NaN/Inf in dynamic stream PCM');
        Check(Abs(LMaster[I] - LMaster2[I]) <= 1e-12, 'Dynamic stream is not bit-deterministic');
      end;
      LAt := Length(LAllPCM);
      SetLength(LAllPCM, LAt + Length(LMaster));
      Move(LMaster[0], LAllPCM[LAt], Length(LMaster) * SizeOf(Single));
      Inc(LFrameCount, Length(LMaster) div 2);
    end;
    Check(not LStream2.ReadOutputs(2048, LStemBuses, LMaster2, LStems2),
      'Determinism replay stream outlived primary stream');
    Check(LStream.State = issCompleted, 'Dynamic stream did not reach issCompleted');

    { Audio quality & zero-click transition audit }
    LPeak := 0.0;
    LSumSq := 0.0;
    LMaxJumpInt := 0.0;
    LMaxJumpBnd := 0.0;
    LSec0Rms := 0.0; LSec1Rms := 0.0; LSec2Rms := 0.0;
    for I := 0 to LFrameCount - 1 do
    begin
      LPeak := Max(LPeak, Max(Abs(LAllPCM[I * 2]), Abs(LAllPCM[I * 2 + 1])));
      LSumSq := LSumSq + 0.5 * (Sqr(LAllPCM[I * 2]) + Sqr(LAllPCM[I * 2 + 1]));
      if I < 4 * LBarFrames then
        LSec0Rms := LSec0Rms + 0.5 * (Sqr(LAllPCM[I * 2]) + Sqr(LAllPCM[I * 2 + 1]))
      else if I < 8 * LBarFrames then
        LSec1Rms := LSec1Rms + 0.5 * (Sqr(LAllPCM[I * 2]) + Sqr(LAllPCM[I * 2 + 1]))
      else if I < 12 * LBarFrames then
        LSec2Rms := LSec2Rms + 0.5 * (Sqr(LAllPCM[I * 2]) + Sqr(LAllPCM[I * 2 + 1]));
      if I > 0 then
      begin
        LJump := Max(Abs(LAllPCM[I * 2] - LAllPCM[(I - 1) * 2]),
                     Abs(LAllPCM[I * 2 + 1] - LAllPCM[(I - 1) * 2 + 1]));
        if (Abs(I - 4 * LBarFrames) <= 128) or (Abs(I - 8 * LBarFrames) <= 128) then
          LMaxJumpBnd := Max(LMaxJumpBnd, LJump)
        else
          LMaxJumpInt := Max(LMaxJumpInt, LJump);
      end;
    end;
    LRmsDb := 20.0 * Log10(Max(1e-9, Sqrt(LSumSq / Max(1, LFrameCount))));
    LSec0Rms := 20.0 * Log10(Max(1e-9, Sqrt(LSec0Rms / (4 * LBarFrames))));
    LSec1Rms := 20.0 * Log10(Max(1e-9, Sqrt(LSec1Rms / (4 * LBarFrames))));
    LSec2Rms := 20.0 * Log10(Max(1e-9, Sqrt(LSec2Rms / (4 * LBarFrames))));
    WriteLn(Format('  48kHz Blended Stream: frames=%d peak=%.4f RMS=%.1fdB | SecA(Jazz)=%.1fdB SecB(Rock+CBL)=%.1fdB SecC(Jazz)=%.1fdB',
      [LFrameCount, LPeak, LRmsDb, LSec0Rms, LSec1Rms, LSec2Rms]));
    WriteLn(Format('  Handoff Click Check: BoundaryMaxJump=%.4f vs InteriorMaxJump=%.4f',
      [LMaxJumpBnd, LMaxJumpInt]));
    Check((LPeak > 0.05) and (LPeak <= 0.99), 'Peak out of healthy audio range: ' + FloatToStr(LPeak));
    Check((LRmsDb > -32.0) and (LRmsDb < -5.0), 'RMS out of healthy audio range: ' + FloatToStr(LRmsDb));
    Check(LMaxJumpBnd <= Max(0.35, LMaxJumpInt * 1.15),
      Format('Click spike detected across dynamic instrument/bus boundary: %.4f vs interior %.4f',
        [LMaxJumpBnd, LMaxJumpInt]));
    Check((LSec0Rms > -36.0) and (LSec1Rms > -36.0) and (LSec2Rms > -36.0),
      'All three orchestrated sections must produce clear audio');

    if GAuditDir <> '' then
    begin
      ForceDirectories(GAuditDir);
      LOutPath := IncludeTrailingPathDelimiter(GAuditDir) + 'jazz_rock_cowbell_48k.wav';
      LClipOut := TAudioClip.Create(CRate, 2, LAllPCM);
      try
        SaveWavePcm16(LOutPath, LClipOut);
      finally
        LClipOut.Free;
      end;
      WriteLn('  Wrote 48 kHz audit WAV: ' + LOutPath);
    end;
  finally
    LStream2.Free;
    LStream.Free;
    LGraph2.Free;
    LGraph.Free;
    for I := 0 to 2 do LRecipeInsts[I].Free;
    LStarter.Free;
  end;
  WriteLn('  OK: Part D passed.');
end;

procedure TestE_SoloCatalogClassificationAudit;
const
  CSolos: array[0..6] of String = (
    'concert-flute', 'tenor-sax', 'grand-piano', 'sitar',
    'didgeridoo', 'fuzz-guitar', 'jaw-harp'
  );
  CRoles: array[0..6] of TInstrumentRole = (
    irLead, irLead, irHarmony, irLead,
    irBass, irLead, irLead
  );
  CMidi: array[0..6] of Integer = (
    72, 62, 60, 64,
    38, 64, 57
  );
var
  LCat: TInstrumentRecipes;
  LEng: TPythianSynthEngine;
  LClip: TAudioClip;
  LMono: array of Double;
  LVec: TTimbreVector;
  LMatches: TInstrumentMatches;
  I, J, K, LTop1Hits, LTop3Hits: Integer;
  LProbSum: Double;
  LInTop3: Boolean;
begin
  WriteLn('--- Part E: Solo Round-Trip 104-Catalog Auto Classification Audit ---');
  LCat := BuiltInInstrumentRecipes;
  LTop1Hits := 0;
  LTop3Hits := 0;
  for I := 0 to High(CSolos) do
  begin
    LEng := TPythianSynthEngine.Create(48000, 1, 3001 + Cardinal(I) * 17, 16);
    try
      LEng.LoadRecipe(0, FindInstrumentRecipe(LCat, CSolos[I]));
      LEng.ScheduleNote(0, CMidi[I], 110, 0.05, 0.80);
      LEng.ScheduleNote(0, CMidi[I] + 4, 106, 0.95, 0.75);
      LClip := LEng.RenderClip(2.0);
      try
        SetLength(LMono, LClip.FrameCount);
        for K := 0 to LClip.FrameCount - 1 do
          LMono[K] := 0.5 * (LClip.SampleAt(K, 0) + LClip.SampleAt(K, 1));
        LVec := ExtractTimbreVectorFromMono(LMono, 48000);
        Check(LVec.Valid, 'Solo timbre vector must be valid for ' + CSolos[I]);
        LMatches := ScoreCatalogInstrumentsForBand(LVec, CRoles[I], 5, 0.22);
        Check(Length(LMatches) >= 3, 'Expected >= 3 matches for ' + CSolos[I]);
        LProbSum := 0.0;
        LInTop3 := False;
        for J := 0 to High(LMatches) do
        begin
          LProbSum := LProbSum + LMatches[J].Probability;
          if (J < 3) and (LMatches[J].InstrumentId = CSolos[I]) then
            LInTop3 := True;
        end;
        Check(Abs(LProbSum - 1.0) < 0.02, 'Top-K probabilities must normalize to 1.0');
        if LMatches[0].InstrumentId = CSolos[I] then Inc(LTop1Hits);
        if LInTop3 then Inc(LTop3Hits);
        WriteLn(Format('  Solo %-15s -> #1=%-18s (%.0f%%) #2=%-18s (%.0f%%) #3=%-18s (%.0f%%)',
          [CSolos[I],
           LMatches[0].InstrumentId, LMatches[0].Probability * 100,
           LMatches[1].InstrumentId, LMatches[1].Probability * 100,
           LMatches[2].InstrumentId, LMatches[2].Probability * 100]));
      finally
        LClip.Free;
      end;
    finally
      LEng.Free;
    end;
  end;
  WriteLn(Format('  Solo Retrieval Summary: Top-1=%d/7, Top-3=%d/7', [LTop1Hits, LTop3Hits]));
  Check(LTop3Hits >= 5, 'Expected >= 5/7 solo instruments in Top-3 universal DSP retrieval, got ' + IntToStr(LTop3Hits));
  WriteLn('  OK: Part E passed.');
end;

var
  I: Integer;
begin
  for I := 1 to ParamCount do
    if (ParamStr(I) = '--audit-dir') and (I < ParamCount) then
      GAuditDir := ParamStr(I + 1);
  TestA_MiningAndRoundTrip;
  TestB_BlendNeighborPreservation;
  TestC_11PassGraph2_AndRhythmAux;
  TestD_48kDynamicStreamEvolutionAndDualBusAudit;
  TestE_SoloCatalogClassificationAudit;
  WriteLn(Format('PASS: pythian.tests.wfc.orchestration (%d checks passed)', [GChecks]));
end.
