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

program pythian.tests.instrument.fingerprint;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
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
begin
  LFps := BuiltInInstrumentFingerprints;
  Check(Length(LFps) = 104, 'Fingerprints should cover all 104 built-in catalog instruments');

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
    Format('Expected 100%% self-retrieval across all 104 instruments (%d/%d)', [LTop1Hits, LTotalRoleTests]));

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

  WriteLn('Instrument fingerprint & full-catalog classifier checks=', GChecks,
    ' instruments=', Length(LFps), ' kits=', Length(LKits));
end;

begin
  RunChecks;
end.
