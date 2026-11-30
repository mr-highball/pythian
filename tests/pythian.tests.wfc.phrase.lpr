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
program pythian.tests.wfc.phrase;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.acoustic.profile,
  pythian.wfc.production,
  pythian.wfc.phrase;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

var
  LProf: TAcousticProfile;
  LProd, LProdPinned: TProductionPlan;
  LPhrA, LPhrB, LPhrPinned: TPhrasePlan;
  LOpts: TPhraseGraphOptions;
  LBarPins: TProductionBarPins;
  LPhrPins: TPhrasePins;
  LBars, P, LChecks: Integer;
begin
  LChecks := 0;
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Brightness01 := 0.35;
  LProf.SubWeight01 := 0.78;
  LProf.SpaceTail01 := 0.72;
  LProf.StereoWidth01 := 0.74;
  LProf.Grit01 := 0.24;
  LProf.Punch01 := 0.42;
  LProf.SubBeatDrive01 := 0.85;
  LProf.BassPulse01 := 0.75;
  LProf.PulseSubdivision := 4;

  // 1. Validate Graph 2 -> Graph 3 linked solving across bar counts 1..32
  for LBars := 1 to 32 do
  begin
    LProd := SolveWfcProductionPlan(LBars, LProf, 2026 + Cardinal(LBars));
    Check(LProd.Solved, 'Graph 2 failed at bars=' + IntToStr(LBars));
    LOpts := DefaultPhraseGraphOptions(LBars, 2026 + Cardinal(LBars), LProf, LProd);
    LPhrA := SolvePhrasePlan(LOpts);
    LPhrB := SolvePhrasePlan(LOpts);
    Check(LPhrA.Solved, 'Graph 3 failed at bars=' + IntToStr(LBars));
    Check(LPhrA.PhraseCount = (LBars + 1) div 2, 'Unexpected phrase count');
    Check(LPhrA.RoleSummary = LPhrB.RoleSummary, 'Graph 3 must be deterministic (roles)');
    Check(LPhrA.DensitySummary = LPhrB.DensitySummary, 'Graph 3 must be deterministic (density)');
    for P := 0 to High(LPhrA.Phrases) do
    begin
      Check(LPhrA.Phrases[P].Role = LPhrB.Phrases[P].Role, 'Deterministic phrase role');
      Check(LPhrA.Phrases[P].Density = LPhrB.Phrases[P].Density, 'Deterministic phrase density');
    end;
    Inc(LChecks);
  end;

  // 2. Validate Graph 2 operator bar pins + Graph 3 operator phrase pins propagate cleanly
  SetLength(LBarPins, 2);
  LBarPins[0].BarIndex := 4;
  LBarPins[0].ArcToken := 'arc_drop';
  LBarPins[0].TextureToken := 'tex_open_wash';
  LBarPins[1].BarIndex := 8;
  LBarPins[1].ArcToken := 'arc_peak';
  LBarPins[1].TextureToken := 'tex_arp16_updown';
  LProdPinned := SolveWfcProductionPlan(16, LProf, 4242, LBarPins);
  Check(LProdPinned.Solved, 'Pinned Graph 2 failed');
  Check(LProdPinned.Bars[4].Arc = pakDrop, 'Bar 4 arc pin not honored');
  Check(LProdPinned.Bars[4].Texture = ptkOpenWash, 'Bar 4 texture pin not honored');
  Check(LProdPinned.Bars[4].Pinned, 'Bar 4 pinned flag missing');
  Check(LProdPinned.Bars[8].Arc = pakPeak, 'Bar 8 arc pin not honored');
  Check(LProdPinned.Bars[8].Texture = ptkArp16UpDown, 'Bar 8 texture pin not honored');
  Check(LProdPinned.Bars[8].FilterCutoffScale > LProdPinned.Bars[4].FilterCutoffScale,
    'Peak cutoff scale must exceed drop cutoff scale');
  Inc(LChecks, 6);

  // Verify Graph 3 cross-links Bar 4 drop -> Phrase 2 breath/call_resp AND honors explicit phrase pin
  LOpts := DefaultPhraseGraphOptions(16, 4242, LProf, LProdPinned);
  SetLength(LPhrPins, 2);
  LPhrPins[0].PhraseIndex := 0;
  LPhrPins[0].RoleToken := 'phr_motif_a';
  LPhrPins[0].DensityToken := 'cd_lyrical_hook';
  LPhrPins[1].PhraseIndex := 4;
  LPhrPins[1].RoleToken := 'phr_motif_b';
  LPhrPins[1].DensityToken := 'cd_driving_peak';
  LOpts.Pins := LPhrPins;
  LPhrPinned := SolvePhrasePlan(LOpts);
  Check(LPhrPinned.Solved, 'Pinned Graph 3 failed');
  Check(LPhrPinned.Phrases[0].Role = prMotifA, 'Phrase 0 role pin not honored');
  Check(LPhrPinned.Phrases[0].Density = pcdLyricalHook, 'Phrase 0 density pin not honored');
  Check(LPhrPinned.Phrases[2].Role in [prBreath, prCallResponse],
    'Graph 2 Bar 4 drop must steer Graph 3 Phrase 2 to breath/call_resp');
  Check(LPhrPinned.Phrases[4].Role = prMotifB, 'Phrase 4 role pin not honored');
  Check(LPhrPinned.Phrases[4].Density = pcdDrivingPeak, 'Phrase 4 density pin not honored');
  Inc(LChecks, 6);

  // 3. Validate Rock Guitar Band unlocks solo_flurry & riff_unison and honors rock pins
  LProf := DefaultAcousticProfile;
  LProf.Valid := True;
  LProf.Brightness01 := 0.64;
  LProf.SubWeight01 := 0.32;
  LProf.SpaceTail01 := 0.50;
  LProf.Grit01 := 0.52;
  LProf.GuitarFuzz01 := 0.56;
  LProf.CymbalWash01 := 0.42;
  LProf.TimbreFamily := atfRockGuitar;
  LProd := SolveWfcProductionPlan(24, LProf, 7777);
  Check(LProd.Solved, 'Rock Graph 2 failed');
  LOpts := DefaultPhraseGraphOptions(24, 7777, LProf, LProd);
  LPhrA := SolvePhrasePlan(LOpts);
  Check(LPhrA.Solved, 'Rock Graph 3 failed');
  Check((Pos('solo_flurry', LPhrA.RoleSummary) > 0) or (Pos('riff_unison', LPhrA.RoleSummary) > 0),
    'Rock Graph 3 must unlock solo_flurry or riff_unison (got: ' + LPhrA.RoleSummary + ')');
  SetLength(LPhrPins, 2);
  LPhrPins[0].PhraseIndex := 1;
  LPhrPins[0].RoleToken := 'phr_riff_unison';
  LPhrPins[0].DensityToken := 'cd_lyrical_hook';
  LPhrPins[1].PhraseIndex := 5;
  LPhrPins[1].RoleToken := 'phr_solo_flurry';
  LPhrPins[1].DensityToken := 'cd_driving_peak';
  LOpts.Pins := LPhrPins;
  LPhrPinned := SolvePhrasePlan(LOpts);
  Check(LPhrPinned.Solved, 'Pinned rock Graph 3 failed');
  Check(LPhrPinned.Phrases[1].Role = prRiffUnison, 'Rock riff_unison pin not honored');
  Check(LPhrPinned.Phrases[5].Role = prSoloFlurry, 'Rock solo_flurry pin not honored');
  Inc(LChecks, 5);

  WriteLn('PASS pythian.tests.wfc.phrase: ', LChecks, ' checks (Graph 2 pins + Graph 3 2-pass phrase WFC incl. rock solo/riff)');
end.
