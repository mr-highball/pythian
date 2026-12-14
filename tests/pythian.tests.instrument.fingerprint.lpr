(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.instrument.fingerprint;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.envelope,
  pythian.synth,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.percussion,
  pythian.instrument.fingerprint;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

procedure CheckEnvelopeFit;
var
  LReference: TTimbreVector;
  LObserved: TTimbreVector;
  LBase: TAdsr;
  LFit: TAdsr;
begin
  LBase.AttackSeconds := 0.14;
  LBase.DecaySeconds := 0.40;
  LBase.SustainLevel := 0.72;
  LBase.ReleaseSeconds := 0.45;
  LReference := DefaultTimbreVector;
  LReference.Valid := True;
  LReference.EnergyRms := 0.04;
  LReference.AttackSharp01 := 0.25;
  LReference.SustainRatio01 := 1.0;
  LObserved := LReference;
  Check(not FitInstrumentEnvelope(LObserved, LReference, LBase, LFit) and
    (LFit.SustainLevel = LBase.SustainLevel), 'Matched sustain must stay intact');
  LObserved.AttackSharp01 := 0.5;
  Check(not FitInstrumentEnvelope(LObserved, LReference, LBase, LFit),
    'Fast attack alone must not remove sustain');
  LObserved.SustainRatio01 := 0.6;
  Check(FitInstrumentEnvelope(LObserved, LReference, LBase, LFit) and
    (Abs(LFit.AttackSeconds - 0.105) < 1e-7) and (Abs(LFit.DecaySeconds - 0.24) < 1e-7) and
    (Abs(LFit.SustainLevel - 0.432) < 1e-7) and (Abs(LFit.ReleaseSeconds - 0.27) < 1e-7),
    'Match rise and relative retention on a measured attack');
  LObserved.SustainRatio01 := 0;
  Check(FitInstrumentEnvelope(LObserved, LReference, LBase, LFit) and
    (LFit.SustainLevel = LBase.SustainLevel * 0.5), 'One weak body must not silence a chord');
  LObserved.AttackSharp01 := LReference.AttackSharp01;
  Check(not FitInstrumentEnvelope(LObserved, LReference, LBase, LFit),
    'Weaker body without a quicker rise must keep the original envelope');
  LObserved.AttackSharp01 := 0.9;
  LObserved.EnergyRms := 0;
  Check(not FitInstrumentEnvelope(LObserved, LReference, LBase, LFit),
    'No evidence in a silent band');
end;

procedure RunChecks;
var
  LFps: TInstrumentFingerprints;
  LKits: TPercussionKitFingerprints;
  LMatches: TInstrumentMatches;
  LKitMatches: TPercussionKitMatches;
  LRole: TInstrumentRole;
  I, LTop1Hits, LTotalRoleTests: Integer;
  LProbSum: Double;
  LCowbellInst: TPercussionInstrument;
  LSettings: TPercussionSettings;
  LCowTones: TFrameTones;
  LRe: TInstrumentFingerprint;
  LTwoBand: array of Double;
  LLowVec, LHighVec, LPercVec: TTimbreVector;
  LPercAux: TPercussionAuxSignature;
  LRockCtx, LSynthCtx: TFullMixAcousticContext;
  LSec, LEnv: Double;
begin
  LFps := BuiltInInstrumentFingerprints;
  Check(Length(LFps) = Length(BuiltInInstrumentRecipes), 'Fingerprints must cover every catalog instrument');

  LTop1Hits := 0;
  LTotalRoleTests := 0;
  for I := 0 to High(LFps) do
  begin
    Check(LFps[I].Vector.Valid, 'Valid timbre vector for ' + LFps[I].Id);
    Check(LFps[I].Vector.EnergyRms > 1e-4, 'Audible RMS for ' + LFps[I].Id);
    Check((LFps[I].Vector.Centroid01 >= 0.0) and (LFps[I].Vector.Centroid01 <= 1.0), 'Bounded centroid for ' + LFps[I].Id);

    { Self-retrieval check: feeding an instrument's own measured vector back into
      ScoreCatalogInstrumentsForBand for any of its roles must rank itself #1! }
    for LRole := Low(TInstrumentRole) to High(TInstrumentRole) do
    begin
      if not (LRole in LFps[I].Roles) then Continue;
      Inc(LTotalRoleTests);
      LMatches := ScoreCatalogInstrumentsForBand(LFps[I].Vector, LRole, 5, 0.22);
      Check(Length(LMatches) >= 1, 'Role query returned candidates for ' + LFps[I].Id);
      if LMatches[0].InstrumentId = LFps[I].Id then
        Inc(LTop1Hits);
      Check(LMatches[0].Distance <= 1e-9, 'Zero self-distance for ' + LFps[I].Id);
    end;
  end;
  Check(LTop1Hits = LTotalRoleTests,
    Format('Expected 100%% self-retrieval across all catalog instruments (%d/%d)', [LTop1Hits, LTotalRoleTests]));

  { Determinism check: re-measuring didgeridoo and cowbell produces identical vector }
  LRe := MeasureInstrumentRecipeFingerprint(FindInstrumentRecipe(BuiltInInstrumentRecipes, 'didgeridoo'));
  LMatches := ScoreCatalogInstrumentsForBand(LRe.Vector, irBass, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].InstrumentId = 'didgeridoo') and (LMatches[0].Distance < 1e-9),
    'Deterministic re-measure of didgeridoo matches exact cached fingerprint');

  LRe := MeasureInstrumentRecipeFingerprint(FindInstrumentRecipe(BuiltInInstrumentRecipes, 'cowbell'));
  LMatches := ScoreCatalogInstrumentsForBand(LRe.Vector, irPercussive, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].InstrumentId = 'cowbell') and (LMatches[0].Distance < 1e-9),
    'Deterministic re-measure of cowbell matches exact cached fingerprint');

  { All 7 percussion kits fingerprinted & self-retrieved cleanly }
  LKits := BuiltInPercussionKitFingerprints;
  Check(Length(LKits) = 7, 'All 7 percussion kits fingerprinted');
  for I := 0 to High(LKits) do
  begin
    Check(LKits[I].Vector.Valid, 'Valid kit vector for ' + LKits[I].Key);
    Check(LKits[I].Aux.Valid, 'Valid kit aux signature for ' + LKits[I].Key);
    LKitMatches := ScorePercussionKitsForBand(LKits[I].Vector, LKits[I].Aux, 0.25);
    Check(Length(LKitMatches) = 7, 'Kit scorer returns all 7 kits');
    Check(LKitMatches[0].Character = LKits[I].Character,
      'Self-retrieval ranked ' + LKits[I].Key + ' #1 (got ' + LKitMatches[0].Key + ')');
    LProbSum := 0.0;
    for LTop1Hits := 0 to High(LKitMatches) do
      LProbSum := LProbSum + LKitMatches[LTop1Hits].Probability;
    Check(Abs(LProbSum - 1.0) < 1e-6, 'Kit probabilities normalize to 1.0');
  end;

  { Verify pkCowbell works across all 7 characters }
  for I := Ord(Low(TPercussionCharacter)) to Ord(High(TPercussionCharacter)) do
  begin
    LSettings := DefaultPercussionSettings(pkCowbell, 48000);
    LSettings.Character := TPercussionCharacter(I);
    LCowbellInst := TPercussionInstrument.Create(48000, LSettings);
    try
      LCowTones := LCowbellInst.PlanHit(0, 108, 731 + Cardinal(I));
      Check(Length(LCowTones) = 3, 'pkCowbell has 3 synthesis layers for ' + PercussionCharacterKey(TPercussionCharacter(I)));
    finally
      LCowbellInst.Free;
    end;
  end;

  { Band-limited envelope independence: steady 90 Hz drone + staccato 1400 Hz plucks
    must produce distinct LowBand vs HighBand SustainRatio01 and EnergyRms! }
  SetLength(LTwoBand, FingerprintSampleRate * 2);
  for I := 0 to High(LTwoBand) do
  begin
    LSec := ToFloat64(I) / ToFloat64(FingerprintSampleRate);
    LEnv := Exp(-Frac(LSec * 3.0) * 18.0);
    LTwoBand[I] := 0.35 * Sin(2.0 * Pi * 90.0 * LSec) +
      0.22 * LEnv * Sin(2.0 * Pi * 1400.0 * LSec);
  end;
  LLowVec := ExtractTimbreVectorFromMono(LTwoBand, FingerprintSampleRate, 38.0, 900.0);
  LHighVec := ExtractTimbreVectorFromMono(LTwoBand, FingerprintSampleRate, 240.0, 8500.0);
  Check(LLowVec.Valid and LHighVec.Valid, 'Two-band synthetic clip produces valid vectors');
  Check(Abs(LLowVec.SustainRatio01 - LHighVec.SustainRatio01) > 0.15,
    'In-band Parseval RMS produces distinct LowBand vs HighBand sustain envelopes');
  Check(Abs(LLowVec.EnergyRms - LHighVec.EnergyRms) > 0.05,
    'In-band Parseval RMS separates LowBand vs HighBand energy');

  { Full-mix physical context: saturated rock/fuzz band selects driven guitars/bass
    and live_rock kit rather than acoustic piano/choir/erhu/orchestral }
  LRockCtx := DefaultFullMixAcousticContext;
  LRockCtx.Valid := True;
  LRockCtx.Grit01 := 0.38;
  LRockCtx.GuitarFuzz01 := 0.24;
  LRockCtx.HarmonicPurity01 := 0.18;
  LRockCtx.AttackSoftness01 := 0.78;
  LRockCtx.Pluckiness01 := 0.12;
  LRockCtx.SpaceTail01 := 0.68;
  LRockCtx.DynamicRange01 := 0.10;
  LRockCtx.SubWeight01 := 0.45;
  LRockCtx.Brightness01 := 0.42;
  LRockCtx.DrumPresence01 := 0.52;
  LRockCtx.CymbalWash01 := 0.30;

  LLowVec := DefaultTimbreVector;
  LLowVec.Valid := True; LLowVec.Centroid01 := 0.36; LLowVec.Spread01 := 0.30;
  LLowVec.Flatness01 := 0.68; LLowVec.OddHarmonic01 := 0.76; LLowVec.HighHarmRoll01 := 0.22;
  LLowVec.FormantF101 := 0.20; LLowVec.FormantF201 := 0.43; LLowVec.Inharmonicity01 := 0.36;
  LLowVec.AttackSharp01 := 0.56; LLowVec.SustainRatio01 := 0.84; LLowVec.ModDepth01 := 0.06;
  LLowVec.Grit01 := 0.24; LLowVec.EnergyRms := 0.18;
  LMatches := ScoreCatalogInstrumentsForContext(LLowVec, LRockCtx, irBass, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].InstrumentId = 'picked-rock-bass'),
    'Driven rock mix selects picked-rock-bass #1 (got ' + LMatches[0].InstrumentId + ')');

  LHighVec := DefaultTimbreVector;
  LHighVec.Valid := True; LHighVec.Centroid01 := 0.50; LHighVec.Spread01 := 0.36;
  LHighVec.Flatness01 := 0.72; LHighVec.OddHarmonic01 := 0.84; LHighVec.HighHarmRoll01 := 0.28;
  LHighVec.FormantF101 := 0.26; LHighVec.FormantF201 := 0.27; LHighVec.Inharmonicity01 := 0.44;
  LHighVec.AttackSharp01 := 0.58; LHighVec.SustainRatio01 := 0.84; LHighVec.ModDepth01 := 0.05;
  LHighVec.Grit01 := 0.34; LHighVec.EnergyRms := 0.14;
  LMatches := ScoreCatalogInstrumentsForContext(LHighVec, LRockCtx, irHarmony, 3, 0.22);
  Check((Length(LMatches) >= 1) and
    ((LMatches[0].InstrumentId = 'crunch-guitar') or (LMatches[0].InstrumentId = 'fuzz-guitar')),
    'Driven rock mix selects driven guitar for Harmony (got ' + LMatches[0].InstrumentId + ')');
  LMatches := ScoreCatalogInstrumentsForContext(LHighVec, LRockCtx, irLead, 3, 0.22);
  Check((Length(LMatches) >= 1) and
    ((LMatches[0].InstrumentId = 'fuzz-guitar') or (LMatches[0].InstrumentId = 'crunch-guitar')),
    'Driven rock mix selects driven guitar for Lead (got ' + LMatches[0].InstrumentId + ')');

  LPercVec := DefaultTimbreVector;
  LPercVec.Valid := True; LPercVec.Centroid01 := 0.76; LPercVec.Spread01 := 0.82;
  LPercVec.Flatness01 := 0.74; LPercVec.HighHarmRoll01 := 0.28; LPercVec.FormantF101 := 0.16;
  LPercVec.FormantF201 := 0.30; LPercVec.Inharmonicity01 := 0.42; LPercVec.AttackSharp01 := 0.52;
  LPercVec.SustainRatio01 := 0.72; LPercVec.Grit01 := 0.54; LPercVec.EnergyRms := 0.07;
  LPercAux := DefaultPercussionAuxSignature;
  LPercAux.Valid := True; LPercAux.LowPunch01 := 0.72; LPercAux.Metallic01 := 0.20;
  LPercAux.WoodClick01 := 0.14; LPercAux.BrushAir01 := 0.0;
  LKitMatches := ScorePercussionKitsForContext(LPercVec, LPercAux, LRockCtx, 0.26);
  Check((Length(LKitMatches) >= 1) and (LKitMatches[0].Character = pcLiveRock),
    'Driven rock percussive stem selects live_rock kit #1 (got ' + LKitMatches[0].Key + ')');

  { Electronic sub-heavy synth context prefers electronic pads/808 over acoustic choir/sho }
  LSynthCtx := DefaultFullMixAcousticContext;
  LSynthCtx.Valid := True;
  LSynthCtx.Grit01 := 0.18;
  LSynthCtx.GuitarFuzz01 := 0.03;
  LSynthCtx.HarmonicPurity01 := 0.45;
  LSynthCtx.AttackSoftness01 := 0.65;
  LSynthCtx.Pluckiness01 := 0.18;
  LSynthCtx.SpaceTail01 := 0.62;
  LSynthCtx.DynamicRange01 := 0.25;
  LSynthCtx.SubWeight01 := 0.78;
  LSynthCtx.Brightness01 := 0.42;
  LSynthCtx.DrumPresence01 := 0.48;
  LSynthCtx.CymbalWash01 := 0.04;
  LHighVec.Grit01 := 0.22; LHighVec.FormantF101 := 0.36; LHighVec.FormantF201 := 0.09;
  LMatches := ScoreCatalogInstrumentsForContext(LHighVec, LSynthCtx, irHarmony, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].InstrumentId <> 'sho') and (LMatches[0].InstrumentId <> 'choir-aah'),
    'Electronic sub-heavy synth mix avoids acoustic sho/choir false positives (got ' + LMatches[0].InstrumentId + ')');

  { Warm tape-saturated sub-heavy synthwave/chillwave (moderate Grit01=0.34,
    SubWeight01=0.72, SubBeatDrive01=0.64, low GuitarFuzz01=0.11) must stay
    electronic/synth and NEVER misclassify into driven rock guitars or live_rock kit. }
  LSynthCtx.Grit01 := 0.34;
  LSynthCtx.GuitarFuzz01 := 0.11;
  LSynthCtx.HarmonicPurity01 := 0.35;
  LSynthCtx.AttackSoftness01 := 0.89;
  LSynthCtx.Pluckiness01 := 0.09;
  LSynthCtx.SpaceTail01 := 0.73;
  LSynthCtx.DynamicRange01 := 0.11;
  LSynthCtx.SubWeight01 := 0.72;
  LSynthCtx.Brightness01 := 0.47;
  LSynthCtx.DrumPresence01 := 0.72;
  LSynthCtx.CymbalWash01 := 0.26;
  LSynthCtx.SubBeatDrive01 := 0.64;
  LMatches := ScoreCatalogInstrumentsForContext(LLowVec, LSynthCtx, irBass, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].MixClass <> imcElectricDriven),
    'Sub-heavy warm synth mix bass rejects driven rock bass (got ' + LMatches[0].InstrumentId + ')');
  LMatches := ScoreCatalogInstrumentsForContext(LHighVec, LSynthCtx, irHarmony, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].MixClass <> imcElectricDriven),
    'Sub-heavy warm synth mix harmony rejects driven rock guitar (got ' + LMatches[0].InstrumentId + ')');
  LMatches := ScoreCatalogInstrumentsForContext(LHighVec, LSynthCtx, irLead, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].MixClass <> imcElectricDriven),
    'Sub-heavy warm synth mix lead rejects driven rock guitar (got ' + LMatches[0].InstrumentId + ')');
  LKitMatches := ScorePercussionKitsForContext(LPercVec, LPercAux, LSynthCtx, 0.26);
  Check((Length(LKitMatches) >= 1) and (LKitMatches[0].Character <> pcLiveRock),
    'Sub-heavy warm synth mix drums reject live_rock kit (got ' + LKitMatches[0].Key + ')');

  { v44: Clean sub-heavy electronic mix (SubWeight=0.81, low drive) with crisp
    clap/rim clicks must reject acoustic world_hand bongos and prefer analog_808;
    full-band electronic bass must prefer dedicated icBass over acid-lead. }
  LSynthCtx.Grit01 := 0.21;
  LSynthCtx.GuitarFuzz01 := 0.05;
  LSynthCtx.SubWeight01 := 0.81;
  LSynthCtx.HarmonicPurity01 := 0.56;
  LSynthCtx.DrumPresence01 := 0.55;
  LSynthCtx.CymbalWash01 := 0.06;
  LPercAux.WoodClick01 := 0.34;
  LPercAux.Shaker01 := 0.22;
  LPercAux.LowPunch01 := 0.78;
  LKitMatches := ScorePercussionKitsForContext(LPercVec, LPercAux, LSynthCtx, 0.26);
  Check((Length(LKitMatches) >= 1) and (LKitMatches[0].Character <> pcWorldHand),
    'Sub-heavy electronic mix with clap clicks must reject world_hand kit (got ' + LKitMatches[0].Key + ')');
  LMatches := ScoreCatalogInstrumentsForContext(LLowVec, LSynthCtx, irBass, 3, 0.22);
  Check((Length(LMatches) >= 1) and (LMatches[0].Category = icBass) and (LMatches[0].InstrumentId <> 'acid-lead'),
    'Full-band electronic bass must prefer dedicated icBass over acid-lead (got ' + LMatches[0].InstrumentId + ')');

  WriteLn('Instrument fingerprint & full-catalog classifier checks=', GChecks,
    ' instruments=', Length(LFps), ' kits=', Length(LKits));
end;

begin
  CheckEnvelopeFit;
  RunChecks;
end.
