(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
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
  if not ACondition then raise Exception.Create('FAIL: ' + AMessage);
end;

procedure CheckVoicings(const APlan: TProductionPlan; const APinnedBar: Integer);
var
  I: Integer;
  Old: TProductionVoicingRole;
begin
  for I := 0 to High(APlan.Bars) do
    with APlan.Bars[I] do
    begin
      if I = APinnedBar then
      begin
        Require((Voicing = pvrOffbeatStab) and (Texture = ptkHalfTimeHeavy) and
          VoicingPinConflict and (DisplacedVoicingToken = ''), 'Changed or hid the explicit voicing conflict');
        Continue;
      end;
      Require(ProductionVoicingFits(Voicing, Arc, Texture) and not VoicingPinConflict,
        'Unpinned voicing outside its domain at bar ' + IntToStr(I));
      if DisplacedVoicingToken = '' then Continue;
      Require(TryParseProductionVoicingToken(DisplacedVoicingToken, Old) and
        not ProductionVoicingFits(Old, Arc, Texture), 'Replaced a valid choice');
    end;
end;

procedure CheckVoicingRetry(const AProfile: TAcousticProfile);
var
  A, B: TProductionPlan;
  Pins: TProductionBarPins;
  I, Changes: Integer;
begin
  SetLength(Pins, 8);
  for I := 0 to High(Pins) do
  begin
    Pins[I].BarIndex := I;
    Pins[I].ArcToken := 'arc_pulse';
    Pins[I].TextureToken := 'tex_halftime_heavy';
  end;
  Pins[0].VoicingToken := 'voic_offbeat_stab';
  Pins[7].VoicingToken := 'voic_power_stack';
  A := SolveWfcProductionPlan(8, AProfile, 2026, Pins);
  B := SolveWfcProductionPlan(8, AProfile, 2026, Pins);
  Require(A.Solved and B.Solved, 'Relaxed production solve failed');
  CheckVoicings(A, 0);
  Require(A.Bars[7].Voicing = pvrPowerStack, 'Compatible pin changed');
  Changes := 0;
  for I := 0 to High(A.Bars) do
  begin
    Require((A.Bars[I].Voicing = B.Bars[I].Voicing) and
      (A.Bars[I].DisplacedVoicingToken = B.Bars[I].DisplacedVoicingToken),
      'Replaying the voicing solve changed the result');
    if A.Bars[I].DisplacedVoicingToken = '' then Continue;
    Inc(Changes);
    if (I > 0) and (A.Bars[I].DisplacedVoicingToken = A.Bars[I-1].DisplacedVoicingToken) then
      Require(A.Bars[I].Voicing = A.Bars[I-1].Voicing, 'Split one voicing run');
  end;
  WriteLn('Reconsidered ', Changes, ' unpinned voicings');
  Require(Changes > 0, 'Retry fixture missed the final voicing solve');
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

  CheckVoicings(PlanArp1, -1);
  CheckVoicings(PlanLofi, -1);
  CheckVoicings(PlanRock, -1);
  CheckVoicingRetry(PRock);

  { 4. Edge-case bar counts (1..32 bars across multiple seeds) }
  for I := 1 to 32 do
  begin
    PlanShort := SolveWfcProductionPlan(I, PArp, Cardinal(100 + I * 37));
    CheckVoicings(PlanShort, -1);
    Require(PlanShort.Solved and (Length(PlanShort.Bars) = I),
      'Production WFC must solve cleanly for bar count ' + IntToStr(I));
  end;

  WriteLn('PASS: pythian.tests.wfc.production (all bar counts 1..32 solved cleanly)');
end.
