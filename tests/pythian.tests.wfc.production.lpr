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
program pythian.tests.wfc.production;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.acoustic.profile,
  pythian.wfc.production;

procedure Require(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    WriteLn('FAIL: ', AMessage);
    Halt(1);
  end;
end;

var
  PArp, PLofi, PRock: TAcousticProfile;
  PlanArp1, PlanArp2, PlanLofi, PlanRock, PlanShort: TProductionPlan;
  I, LArp16Count, LDropCount, LPeakCount, LLofiArp16, LRockDrive: Integer;
begin
  { 1. Driving 16th-note synthwave profile }
  PArp := DefaultAcousticProfile;
  PArp.Valid := True;
  PArp.Brightness01 := 0.45;
  PArp.SubWeight01 := 0.82;
  PArp.SpaceTail01 := 0.72;
  PArp.StereoWidth01 := 0.72;
  PArp.Grit01 := 0.28;
  PArp.Punch01 := 0.40;
  PArp.SubBeatDrive01 := 0.95;
  PArp.BassPulse01 := 0.90;
  PArp.PulseSubdivision := 4;

  PlanArp1 := SolveWfcProductionPlan(24, PArp, 2026);
  PlanArp2 := SolveWfcProductionPlan(24, PArp, 2026);
  Require(PlanArp1.Solved and PlanArp1.Enabled, '24-bar arp production plan must solve cleanly');
  Require(Length(PlanArp1.Bars) = 24, 'Must solve exact bar count');
  Require(PlanArp1.ArcSummary = PlanArp2.ArcSummary, 'Production WFC solve must be deterministic');
  Require(PlanArp1.TextureSummary = PlanArp2.TextureSummary, 'Production WFC texture must be deterministic');

  LArp16Count := 0;
  LDropCount := 0;
  LPeakCount := 0;
  for I := 0 to High(PlanArp1.Bars) do
  begin
    Require(PlanArp1.Bars[I].Arc = PlanArp2.Bars[I].Arc, 'Per-bar arc replay mismatch');
    Require(PlanArp1.Bars[I].Texture = PlanArp2.Bars[I].Texture, 'Per-bar texture replay mismatch');
    if PlanArp1.Bars[I].ArpStyle in [pasSixteenthUp, pasSixteenthUpDown] then Inc(LArp16Count);
    if PlanArp1.Bars[I].Arc = pakDrop then
    begin
      Inc(LDropCount);
      Require(not (PlanArp1.Bars[I].ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]),
        'Cross-pass WFC constraint must forbid 16th peak arps during atmospheric arc_drop!');
    end;
    if PlanArp1.Bars[I].Arc = pakPeak then Inc(LPeakCount);
  end;
  WriteLn('Arp24 Arc: ', PlanArp1.ArcSummary);
  WriteLn('Arp24 Tex: ', PlanArp1.TextureSummary, ' (arp16 bars=', LArp16Count, ')');
  Require(LArp16Count >= 4, 'Driving 16th-note profile must unlock 16th arpeggio bars');
  Require(LDropCount >= 1, '24-bar plan must include an atmospheric breakdown');
  Require(LPeakCount >= 1, '24-bar plan must include a climax peak');

  { 2. Mellow Lofi profile (must NEVER select 16th synthwave arps!) }
  PLofi := DefaultAcousticProfile;
  PLofi.Valid := True;
  PLofi.Brightness01 := 0.12;
  PLofi.SubWeight01 := 0.10;
  PLofi.SpaceTail01 := 0.65;
  PLofi.Grit01 := 0.20;
  PLofi.Punch01 := 0.35;
  PLofi.SubBeatDrive01 := 0.0;
  PLofi.BassPulse01 := 0.0;
  PLofi.PulseSubdivision := 1;

  PlanLofi := SolveWfcProductionPlan(24, PLofi, 2026);
  Require(PlanLofi.Solved, 'Lofi production plan must solve cleanly');
  LLofiArp16 := 0;
  for I := 0 to High(PlanLofi.Bars) do
    if PlanLofi.Bars[I].ArpStyle in [pasSixteenthUp, pasSixteenthUpDown] then Inc(LLofiArp16);
  WriteLn('Lofi24 Arc: ', PlanLofi.ArcSummary);
  WriteLn('Lofi24 Tex: ', PlanLofi.TextureSummary);
  Require(LLofiArp16 = 0, 'Mellow lofi profile must have 0 16th-note synthwave arp bars');

  { 3. Gritty Stoner-Rock profile (must NEVER select 16th synthwave arps, unlocks guitar riff/chug/halftime) }
  PRock := DefaultAcousticProfile;
  PRock.Valid := True;
  PRock.Brightness01 := 0.62;
  PRock.SubWeight01 := 0.34;
  PRock.SpaceTail01 := 0.50;
  PRock.Grit01 := 0.55;
  PRock.Punch01 := 0.35;
  PRock.Pluckiness01 := 0.25;
  PRock.GuitarFuzz01 := 0.58;
  PRock.CymbalWash01 := 0.44;
  PRock.SubBeatDrive01 := 0.12;
  PRock.BassPulse01 := 0.32;
  PRock.PulseSubdivision := 2;
  PRock.TimbreFamily := atfRockGuitar;

  PlanRock := SolveWfcProductionPlan(24, PRock, 2026);
  Require(PlanRock.Solved, 'Rock production plan must solve cleanly');
  LRockDrive := 0;
  for I := 0 to High(PlanRock.Bars) do
  begin
    Require(not (PlanRock.Bars[I].ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]),
      'Rock profile must not select 16th synthwave arps');
    if PlanRock.Bars[I].GuitarStyle in [pgsPowerRiff, pgsPalmChug, pgsHalfTimeHeavy] then
      Inc(LRockDrive);
  end;
  WriteLn('Rock24 Arc: ', PlanRock.ArcSummary);
  WriteLn('Rock24 Tex: ', PlanRock.TextureSummary, ' (guitar-riff/chug/halftime bars=', LRockDrive, ')');
  Require(LRockDrive >= 6, 'Rock guitar profile must unlock power-riff, palm-chug or halftime-heavy bars');

  { 4. Edge-case bar counts (1..32 bars across multiple seeds) }
  for I := 1 to 32 do
  begin
    PlanShort := SolveWfcProductionPlan(I, PArp, Cardinal(100 + I * 37));
    Require(PlanShort.Solved and (Length(PlanShort.Bars) = I),
      'Production WFC must solve cleanly for bar count ' + IntToStr(I));
  end;

  WriteLn('PASS: pythian.tests.wfc.production (all bar counts 1..32 solved cleanly)');
end.
