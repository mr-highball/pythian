(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.wfc.phrase;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.acoustic.profile,
  pythian.music.proposal,
  pythian.music.directions,
  pythian.wfc.production,
  pythian.wfc.style.learner,
  pythian.wfc.hook,
  pythian.wfc.phrase;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

procedure TestSharedLeadPitch;
var
  M: TLearnedMotifItem;
  I, P: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  M.Examples[0].Lead.Known := [0, 1, 2, 4];
  for I := 0 to 4 do
  begin
    M.Action[I] := lmsAttack;
    M.ExprFlags[I] := CLgfMoving;
    M.Examples[0].Lead.Pitch[I] := 58;
    if I <> 0 then M.SharedRiff[I].Partners := RiffLead;
  end;
  M.SubCount[0] := 2;
  M.SubDelta1[0] := -5;
  M.SharedRiff[1].Semitones := 5;
  M.RelSemitone[2] := -5;
  M.Examples[0].Lead.Pitch[2] := 53;
  M.Action[3] := lmsHold;
  M.SharedRiff[4].Semitones := 5;
  Check(TrySharedLeadPitch(M, 0, 41, -3, P) and (P = 58), 'Lost pickup before shared attack');
  Check(TrySharedLeadPitch(M, 1, 41, -3, P) and (P = 58), 'Pickup and return used different keys');
  Check(TrySharedLeadPitch(M, 2, 41, -3, P) and (P = 53), 'Lost lower anchor');
  Check(TrySharedLeadPitch(M, 3, 41, -3, P) and (P = 53), 'Shared hold switched octave');
  Check(TrySharedLeadPitch(M, 4, 41, 7, P) and (P = 70), 'Ignored WFC register');
  Check(TrySharedLeadPitch(M, 4, 43, -3, P) and (P = 60), 'Ignored solved bass key');
  M.SubDelta1[0] := -11;
  Check(TrySharedLeadPitch(M, 2, 33, -3, P) and (P = 57), 'Low pickup clipped at fretboard edge');
  M.Action[0] := lmsRest;
  Check(not TrySharedLeadPitch(M, 0, 41, 0, P), 'Shared line leaked into a rest');
  Check(TrySharedLeadPitch(M, 2, 33, -3, P) and (P = 45), 'Rest retained pickup constraint');
  M.Examples[0].Lead.Pitch[2] := 54;
  Check(not TrySharedLeadPitch(M, 1, 41, 0, P), 'Incompatible example supplied register');
  M.Examples[0].Lead.Known := [1, 4];
  Check(not TrySharedLeadPitch(M, 1, 41, 0, P), 'One repeated pitch supplied register');
  M.ExampleCount := 0;
  Check(not TrySharedLeadPitch(M, 1, 41, 0, P), 'Invented register in an older style');
end;

procedure TestThemeBassAnchors;
var
  M: TLearnedMotifItem;
  L: TThemeLine;
  I, P: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 2;
  L := Default(TThemeLine);
  L.Played := [2, 4, 5, 8];
  L.BackingAccents := [2, 5, 8];
  for I in [0, 2, 4, 5, 8] do
  begin
    M.Action[I] := lmsAttack;
    M.ExprFlags[I] := CLgfMoving;
    Include(M.Examples[0].Lead.Known, I);
    M.Examples[0].Lead.Pitch[I] := 58;
    M.SharedRiff[I].Partners := RiffHarmony;
  end;
  M.RelSemitone[4] := 10;
  M.Examples[0].Lead.Pitch[4] := 68;
  M.RelSemitone[5] := -2;
  M.Examples[0].Lead.Pitch[5] := 56;
  M.SharedRiff[5].Semitones := -2;
  M.Examples[1].Lead := M.Examples[0].Lead;
  M.Examples[0].Lead.BassMatches := [0, 2, 5, 8];
  FitThemeRegister(M, [0..15], -3, L);
  Check((L.BassAnchors = [2, 5, 8]) and (L.FittedShift = 0),
    'Low register transposed only the lead of a shared line');
  Check(TryFitThemePitch(M, L, 4, 53 + L.FittedShift, P) and (P = 63),
    'Independent passing note lost its octave');
  Check(TryFitThemePitch(M, L, 5, 53 + L.FittedShift, P) and (P = 51),
    'The lower note must meet the moving bass');
  FitThemeRegister(M, [0..15], 7, L);
  Check(L.FittedShift = 12, 'High register stayed in the low octave');
  FitThemeRegister(M, [2, 8], -3, L);
  Check((L.BassAnchors = []) and (L.FittedShift = -3),
    'One stationary pitch or a dropped step established a link');
  L.Example := 1;
  FitThemeRegister(M, [0..15], -3, L);
  Check(L.BassAnchors = [], 'Borrowed bass evidence from another recording');
  L.Example := 0;
  L.Answer.Count := 4;
  FitThemeRegister(M, [0..15], -3, L);
  Check(L.BassAnchors = [2, 5], 'Claimed source evidence for a new answer');
  L.Answer.Count := 0;
  M.SharedRiff[8].Semitones := 1;
  FitThemeRegister(M, [0..15], -3, L);
  Check(L.BassAnchors = [], 'Inconsistent origins overrode the register');
  M.SharedRiff[8].Semitones := 0;
  for I in [2, 5, 8] do Dec(M.SharedRiff[I].Semitones, 2);
  FitThemeRegister(M, [0..15], -3, L);
  Check(L.FittedShift = -2, 'Independent roots were assumed to coincide');
  Exclude(L.Played, 5);
  FitThemeRegister(M, [0..15], -3, L);
  Check(L.BassAnchors = [], 'Thinned step forced the register');
end;

procedure TestThemeTurns;
var
  M: TLearnedMotifItem;
  L: TThemeLine;
  T: TThemeTurns;
  I, P, N: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  L := Default(TThemeLine);
  L.Played := [2, 5, 10..12];
  L.BackingAccents := [2, 5];
  with M.Examples[0].Lead do
  begin
    Known := L.Played;
    BassMatches := L.BackingAccents;
    Pitch[2] := 58;
    Pitch[5] := 56;
    Pitch[10] := 60;
    Pitch[11] := 72;
    Pitch[12] := 60;
  end;
  for I in L.Played do
  begin
    M.Action[I] := lmsAttack;
    M.SharedRiff[I].Partners := RiffHarmony;
    if I < 8 then M.ExprFlags[I] := CLgfMoving
    else
    begin
      M.SharedRiff[I].Semitones := -5;
      M.RelSemitone[I] := 7;
    end;
  end;
  M.RelSemitone[5] := -2;
  M.SharedRiff[5].Semitones := -2;
  M.SubCount[10] := 2;
  M.SubDelta1[10] := -1;
  FitThemeRegister(M, [0..15], -3, L);
  N := 0;
  for I := 1 to 32 do
  begin
    L.Turns := SolveThemeTurns(M, L, [0..15], -3, I * 104729);
    T := SolveThemeTurns(M, L, [0..15], -3, I * 104729);
    Check((T.Steps = [10, 11]) and (T.Options = [11]) and
      (T.Returns = L.Turns.Returns), 'Lost the split attack or changed its octave on replay');
    Check(TryFitThemePitch(M, L, 10, 53, P) and (P = 55), 'Turn left the shared key');
    Check(TryFitThemePitch(M, L, 11, 53, P) and
      (P = 67 - 12 * Ord(11 in T.Returns)), 'Ignored the solved octave');
    if 11 in T.Returns then Inc(N);
  end;
  Check((N > 0) and (N < 32), 'Uncertain octave became a fixed rule');
  Check(TryFitThemePitch(M, L, 10, 38, P) and (P = 52),
    'Ignored a subdivision below the instrument range');
  Check(not TryFitThemePitch(M, L, 12, 53, P), 'Extended a turn into unrelated attacks');
  M.SubCount[11] := 3;
  M.SubDelta2[11] := 1;
  for I := 1 to 16 do
  begin
    T := SolveThemeTurns(M, L, [0..15], 0, I * 131071);
    Check((T.Options = [11, 12]) and (T.Returns <> [11, 12]),
      'An octave return depended on another changed attack');
  end;
  M.SubCount[11] := 1;
  T := SolveThemeTurns(M, L, [0..10], -3, 1);
  Check(T.Steps = [], 'A drop supplied a turn');
  L.Answer.Count := 5;
  T := SolveThemeTurns(M, L, [0..15], -3, 1);
  Check(T.Steps = [], 'An invented answer borrowed an octave');
  L.Answer.Count := 0;
  M.Examples[0].Lead.Pitch[11] := 60;
  T := SolveThemeTurns(M, L, [0..15], -3, 1);
  Check((T.Steps = [10, 11]) and (T.Options = []), 'Invented an uncertain octave');
  M.Examples[0].Lead.Pitch[11] := 61;
  T := SolveThemeTurns(M, L, [0..15], -3, 1);
  Check(T.Steps = [], 'An incompatible pitch supplied a turn');
  M.Examples[0].Lead.Pitch[11] := 72;
  M.SharedRiff[11].Partners := RiffLead;
  T := SolveThemeTurns(M, L, [0..15], -3, 1);
  Check(T.Steps = [], 'Overrode an explicit shared lead');
  M.SharedRiff[11].Partners := RiffHarmony;
  L.BassAnchors := [];
  T := SolveThemeTurns(M, L, [0..15], -3, 1);
  Check(T.Steps = [], 'Guessed a key without a moving bass link');
end;

procedure TestThemeRegister;
var
  M: TLearnedMotifItem;
  L: TThemeLine;
  I, P: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  M.Examples[0].Lead.Known := [0..4];
  L := Default(TThemeLine);
  L.Played := [1..4];
  for I := 0 to 4 do
  begin
    M.Action[I] := lmsAttack;
    M.ExprFlags[I] := CLgfMoving;
    M.Examples[0].Lead.Pitch[I] := 58;
  end;
  { The pitch classes agree at three neighbouring attacks. The
    measured register changes, even after the first note is removed. }
  M.Examples[0].Lead.Pitch[1] := 68;
  M.Examples[0].Lead.Pitch[2] := 56;
  M.Examples[0].Lead.Pitch[3] := 68;
  M.RelSemitone[1] := 10;
  M.RelSemitone[2] := -2;
  M.RelSemitone[3] := -2;
  Check(TryFitThemePitch(M, L, 1, 53, P) and (P = 63), 'Theme octave start');
  Check(TryFitThemePitch(M, L, 2, 53, P) and (P = 51), 'Flattened descending octave');
  Check(TryFitThemePitch(M, L, 3, 53, P) and (P = 63), 'Lost measured return octave');
  Check(not TryFitThemePitch(M, L, 0, 53, P), 'Rest became a note');
  M.SubCount[4] := 2;
  M.SubDelta1[4] := -11;
  Check(TryFitThemePitch(M, L, 1, 46, P) and (P = 68), 'Did not fit final low subdivision');
  Exclude(L.Played, 3);
  Check(TryFitThemePitch(M, L, 1, 46, P) and (P = 56), 'Octave crossed a rest');
  M.SharedRiff[1].Partners := RiffLead;
  Check(not TryFitThemePitch(M, L, 1, 53, P), 'Replaced shared anchor');
  M.RelSemitone[2] := -1;
  Check(not TryFitThemePitch(M, L, 2, 53, P), 'Overrode incompatible motif pitch');
  L.Example := 1;
  Check(not TryFitThemePitch(M, L, 4, 53, P), 'Invented a missing example');
end;

procedure TestThemeAnswer;
var
  B: TLearnedMotifBank;
  L, R: TThemeLine;
  M: TLearnedMotifItem;
  I, Seed, Pitch: Integer;
  Seen: set of 0..127;
  procedure Learn(const Slot: Integer; const Notes: array of Integer);
  var
    J: Integer;
  begin
    with B.Motifs[Slot] do
    begin
      SourceTag := 'recording';
      Weight := 0.1;
      ExampleCount := 1;
      Examples[0].SourceId := 'one';
      for J := 0 to High(Notes) do
      begin
        Action[J] := lmsAttack;
        SubCount[J] := 1;
        ExprFlags[J] := CLgfMoving;
        Include(Examples[0].Lead.Known, J);
        Examples[0].Lead.Pitch[J] := Notes[J];
        RelSemitone[J] := Notes[J] - 60;
      end;
    end;
  end;
begin
  B := DefaultLearnedMotifBank;
  SetLength(B.Motifs, 6);
  Learn(0, [60, 63]);
  with B.Motifs[0] do
  begin
    for I := 8 to 11 do
    begin
      Action[I] := lmsAttack;
      SubCount[I] := 1;
      Include(Examples[0].Lead.Known, I);
      Examples[0].Lead.Pitch[I] := 60;
    end;
    ExprFlags[8] := CLgfMoving;
    Examples[0].Lead.Pitch[9] := 63;
    SubCount[9] := 2;
    SubDelta1[9] := -2;
    Examples[0].Lead.Pitch[10] := 69;
    Examples[0].Lead.Pitch[11] := 67;
  end;
  L := Default(TThemeLine);
  L.Played := [0, 1, 8, 9, 10, 11];
  Learn(1, [60, 62, 64]);
  Learn(2, [62, 64, 65]);
  Learn(3, [64, 65, 67]);
  SolveThemeAnswer(B, 0, 42, L);
  with L.Answer do
  begin
    Check((Count = 5) and (Root = 60) and (JoinAt = 3), 'Missing new overlap');
    Check((Slots[0] = 1) and (Slots[1] = 2) and (Slots[2] = 3), 'Wrong source of a figure');
    Check((Steps[0] = 8) and (Steps[1] = 9) and (Steps[2] = 9) and (Steps[4] = 11),
      'Answer changed its timing');
  end;
  M := B.Motifs[0];
  Check(not ApplyThemeAnswer(L.Answer, 1, 55, M, Pitch), 'Overwrote the opening');
  Check(ApplyThemeAnswer(L.Answer, 9, 55, M, Pitch) and (Pitch = 57) and
    (M.SubDelta1[9] = 2) and (B.Motifs[0].SubDelta1[9] = -2), 'Subdivision or bank changed');
  Check(ApplyThemeAnswer(L.Answer, 11, 82, M, Pitch) and (Pitch = 77), 'Fold whole answer');
  B.Motifs[2].Examples[0].SourceId := 'other';
  SolveThemeAnswer(B, 0, 42, L);
  Check(L.Answer.Count = 0, 'Borrowed an unrelated key');
  B.Motifs[2].Examples[0].SourceId := 'one';
  B.Motifs[0].SharedRiff[10].Partners := RiffLead;
  SolveThemeAnswer(B, 0, 42, L);
  Check(L.Answer.Count = 0, 'Overrode a shared part');
  B.Motifs[0].SharedRiff[10].Partners := 0;
  Learn(4, [65, 67, 69, 70, 72]);
  B.Motifs[4].Examples[0].SourceId := 'other';
  SolveThemeAnswer(B, 0, 42, L);
  Check(L.Answer.Count = 0, 'Transposed quotation reported as a new answer');
  Learn(4, [60, 61, 64]);
  Learn(5, [61, 64, 65]);
  Seen := [];
  for Seed := 1 to 64 do
  begin
    SolveThemeAnswer(B, 0, Seed, L);
    R := L;
    SolveThemeAnswer(B, 0, Seed, R);
    Check((L.Answer.Count = 5) and (L.Answer.Choices[0] = 2), 'Lost answer alternatives');
    Check((L.Answer.Notes[0] = 60) and (L.Answer.Notes[1] in [61, 62]) and
      (L.Answer.Notes[2] = 64) and (L.Answer.Notes[3] = 65) and (L.Answer.Notes[4] = 67),
      'Unobserved figure');
    Include(Seen, L.Answer.Notes[1]);
    for I := 0 to 4 do
      Check(L.Answer.Notes[I] = R.Answer.Notes[I], 'Changed answer on replay');
  end;
  Check(Seen = [61, 62], 'All seeds forced one answer');
  L.Played := [0, 1, 8, 9];
  SolveThemeAnswer(B, 0, 42, L);
  Check(L.Answer.Count = 0, 'Three attacks cannot form a new connection');
  WriteLn('PASS new theme answers, 64 seeds and replay');
end;

procedure TestThemeLine;
var
  M: TLearnedMotifItem;
  A, B: TThemeLine;
  First: THookSteps;
  I, Seed, Count: Integer;
  Changed: Boolean;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  for I := 0 to 15 do
  begin
    if I in [3, 12, 15] then Continue;
    M.Accent[I] := 80;
    if I in [1, 8, 9] then M.Action[I] := lmsHold
    else
    begin
      M.Action[I] := lmsAttack;
      Include(M.Examples[0].Lead.Known, I);
    end;
  end;
  M.SharedRiff[2].Partners := RiffHarmony;
  M.SharedRiff[2].Attacks := RiffHarmony;
  M.SharedRiff[5].Partners := RiffLead;
  M.SubCount[4] := 2;
  M.SubCount[10] := 3;
  M.SubOffsetQ[14] := 2;
  Changed := False;
  First := [];
  for Seed := 1 to 32 do
  begin
    A := SolveThemeLine(M, 0, 7, Seed);
    B := SolveThemeLine(M, 0, 7, Seed);
    Check((A.Budget = 7) and (A.Played = B.Played), 'Theme rhythm replay');
    Check(A.BackingAccents = [2, 5], 'Backing accents lost or invented');
    Check([4, 10] <= A.Played, 'Lost a subdivision despite room in both bars');
    Check(([5, 14] <= A.Played) and (A.Played * [3, 12, 15] = []),
      'Lost a shared note or pickup, or performed a rest');
    Check(((0 in A.Played) = (1 in A.Played)) and
      ((7 in A.Played) = (8 in A.Played)) and ((7 in A.Played) = (9 in A.Played)),
      'WFC cut an attack from its sustain');
    Count := 0;
    for I := 0 to 15 do if I in A.Played then Inc(Count);
    Check(Count = 7, 'Wrong theme occupancy');
    if Seed = 1 then First := A.Played
    else if A.Played <> First then Changed := True;
  end;
  Check(Changed, 'Theme always makes the same selection');
  Check(SolveThemeLine(M, 1, 7, 1).Played = [], 'Invented missing example');
  A := SolveThemeLine(M, 0, 2, 1);
  Check(A.Played = [5, 14], 'A subdivision displaced a shared note or a pickup');
  M.SharedRiff[9].Partners := RiffLead;
  Check(SolveThemeLine(M, 0, 4, 1).Played = [], 'Overrode protected notes to meet density');
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  for I := 0 to 15 do
    if Odd(I) then M.Action[I] := lmsHold else M.Action[I] := lmsAttack;
  for Seed := 1 to 16 do
  begin
    A := SolveThemeLine(M, 0, 7, Seed);
    Count := 0;
    for I := 0 to 15 do if I in A.Played then Inc(Count);
    Check((Count = 6) and (A.Played * [0..7] <> []) and (A.Played * [8..15] <> []),
      'Failed to find a whole-note fit across both bars');
  end;
  for I := 8 to 15 do M.Action[I] := lmsRest;
  Check(SolveThemeLine(M, 0, 7, 1).Played = [], 'Filled an absent answer');
  M.Action[0] := lmsHold;
  M.Action[8] := lmsAttack;
  Check(SolveThemeLine(M, 0, 7, 1).Played = [], 'Orphan opening hold');
  WriteLn('Two-bar theme rhythm, replay, ties and exclusions passed');
end;

procedure TestPassageLine;
var
  M: TLearnedMotifItem;
  A, B: TThemeLine;
  I, N, Seed: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 2;
  { A late pickup, two runs and a long held answer. Neither half
    has to start on a downbeat. }
  for I := 0 to 15 do
    if I in [4, 5, 6, 10, 13, 14, 15] then
    begin
      M.Action[I] := lmsAttack;
      M.Accent[I] := 80;
      Include(M.Examples[I div 8].Lead.Known, I);
    end;
  M.Action[11] := lmsHold;
  M.Action[12] := lmsHold;
  M.SubCount[5] := 3;
  M.SubCount[13] := 2;
  Check(SolvePassageLine(M, 7, 1).Played = [], 'Combined two incomplete observations');
  M.Examples[1].Lead.Known := M.Examples[1].Lead.Known + M.Examples[0].Lead.Known;
  for Seed := 1 to 16 do
  begin
    A := SolvePassageLine(M, 7, Seed);
    B := SolvePassageLine(M, 7, Seed);
    Check(A.SinglePassage and (A.Example = 1) and (A.Played = B.Played), 'Single passage replay');
    Check(([5, 13] <= A.Played) and (A.Played * [0..3, 7..9] = []), 'Lost a run or filled a rest');
    Check(((10 in A.Played) = (11 in A.Played)) and ((10 in A.Played) = (12 in A.Played)),
      'Split a three-step note');
    N := 0;
    for I := 0 to 15 do if I in A.Played then Inc(N);
    Check(N = 7, 'Exceeded or underused sparse density');
  end;
  Check(SolvePassageLine(M, 1, 1).Played = [], 'Invented room for both halves');
  for I := 8 to 15 do M.Action[I] := lmsRest;
  Check(SolvePassageLine(M, 7, 1).Played = [], 'Invented an answer in a silent bar');
end;

procedure TestIncomingRegister;
var
  M: TLearnedMotifItem;
  R, Replay: TMotifReply;
  I, Seed, Low, HighNote: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 1;
  for I := 5 to 6 do
  begin
    M.Action[I] := lmsAttack;
    M.Accent[I] := 84;
    M.SubCount[I] := 1;
    M.ExprFlags[I] := CLgfMoving;
  end;
  with M.Examples[0].Lead do
  begin
    Known := [5, 6];
    BackingBreaks := Known;
    Pitch[5] := 81;
    Pitch[6] := 66;
    Pairs[6][0].Lower := 66;
    Pairs[6][0].Upper := 69;
    Pairs[6][0].Approach := 69;
  end;
  Low := 0;
  HighNote := 0;
  for Seed := 1 to 48 do
  begin
    R := SolveMotifReply(M, [5, 6], rmExplore, Seed);
    Replay := SolveMotifReply(M, [5, 6], rmExplore, Seed);
    Check((R.BreakSteps = Replay.BreakSteps) and (R.OctaveOptions = Replay.OctaveOptions) and
      (R.LowerOctaves = Replay.LowerOctaves), 'Unstable octave solve');
    if R.BreakSteps = [] then
    begin
      Check(R.OctaveOptions = [], 'Octave outside a break');
      Continue;
    end;
    Check((R.OctaveOptions = [5]) and (R.Contour.Pitch[6] = 66) and (R.PairSteps = []),
      'Created a partner or moved the following note');
    if R.LowerOctaves = [5] then
    begin
      Inc(Low);
      Check(R.Contour.Pitch[5] = 69, 'Incorrect lower choice');
    end
    else
    begin
      Inc(HighNote);
      Check(R.Contour.Pitch[5] = 81, 'Lost original high reading');
    end;
    Replay := SolveMotifReply(M, [5, 6], rmSingle, Seed);
    Check((Replay.OctaveOptions = []) and (Replay.Contour.Pitch[5] = 81) and
      (M.Examples[0].Lead.Pitch[5] = 81), 'Changed the source or explicit single mode');
    M.SubCount[5] := 2;
    Check(SolveMotifReply(M, [5, 6], rmExplore, Seed).OctaveOptions = [], 'Moved split entry');
    M.SubCount[5] := 1;
    M.Examples[0].Lead.Pairs[5][1].Lower := 69;
    M.Examples[0].Lead.Pairs[5][1].Upper := 72;
    Check(SolveMotifReply(M, [5, 6], rmExplore, Seed).OctaveOptions = [], 'Moved double stop');
    M.Examples[0].Lead.Pairs[5][1] := Default(TPitchPair);
    M.Examples[0].Lead.Pairs[6][0].Approach := 0;
    Check(SolveMotifReply(M, [5, 6], rmExplore, Seed).OctaveOptions = [], 'Folded an unsupported leap');
    M.Examples[0].Lead.Pairs[6][0].Approach := 69;
  end;
  Check((Low > 0) and (HighNote > 0), 'Unavailable register reading');
  WriteLn('Incoming register lower ', Low, ' original ', HighNote, ' of 48 trials');
end;

procedure TestIndependentLateReply;
var
  M: TLearnedMotifItem;
  Opening: TMotifReply;
  R: TMotifReply;
  Replay: TMotifReply;
  A: TThemeLine;
  B: TThemeLine;
  I: Integer;
  Seed: Integer;
  Selected: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 2;
  for I := 0 to 15 do
    if I in [4..6, 11..13] then
    begin
      M.Action[I] := lmsAttack;
      M.Accent[I] := 80;
      Include(M.Examples[1].Lead.Known, I);
      M.Examples[1].Lead.Pitch[I] := 60 + I;
    end;
  M.Action[7] := lmsHold;
  M.Action[14] := lmsHold;
  M.SubCount[5] := 2;
  M.SubCount[13] := 2;
  M.Examples[1].Lead.BackingBreaks := [4..6, 12, 13];
  M.Examples[0].Lead := M.Examples[1].Lead;
  M.Examples[0].Lead.Pitch[12] := 42;
  Opening := Default(TMotifReply);
  Opening.SourceIndex := 1;
  Opening.BreakSteps := [4..6];
  Opening.Offered := Opening.BreakSteps;
  Opening.Contour.Known := Opening.BreakSteps;
  Opening.Contour.Pitch[4] := 64;
  Selected := 0;
  for Seed := 1 to 32 do
  begin
    R := Opening;
    Replay := Opening;
    A := SolveReplyLine(M, R, 7, Seed, [12..15], rmExplore);
    B := SolveReplyLine(M, Replay, 7, Seed, [12..15], rmSingle);
    Check((A.Played = B.Played) and (R.BreakSteps = Replay.BreakSteps) and
      (A.Example = 1) and (R.SourceIndex = 1), 'Changed source or timing with single-note mode');
    Check((R.Offered = [4..6, 12, 13]) and not R.LinkOffered and not R.Linked and
      not R.KitChoice and (R.LeadRests = []), 'Invented a link, drum contrast or rest');
    Check((R.Contour.Pitch[4] = 64) and (R.BreakSteps <= A.Played),
      'Moved the first figure or exposed an absent attack');
    if 12 in R.BreakSteps then
    begin
      Inc(Selected);
      Check((A.Played = [4..7, 12..14]) and (R.BreakSteps = R.Offered),
        'Split the second group, its tie or the original opening');
      Check((R.Contour.Pitch[12] = 72) and (R.Contour.Pitch[13] = 73),
        'Borrowed pitches from the first example or copied the opening');
    end
    else Check(R.BreakSteps = Opening.BreakSteps, 'Partial late break');
    R := Opening;
    A := SolveReplyLine(M, R, 6, Seed, [12..15], rmExplore);
    Check((R.Offered = Opening.Offered) and (A.Played = [4..7, 13..14]),
      'Late option exceeded the time budget');
  end;
  Check((Selected > 0) and (Selected < 32), 'Late break or playing through is unavailable');
  R := Opening;
  R.BreakSteps := [];
  A := SolveReplyLine(M, R, 7, 1, [12..15], rmThrough);
  Check((R.Offered = Opening.Offered) and (R.BreakSteps = []) and (A.Played <> []),
    'Through override erased the line or introduced a break');
  R := Opening;
  M.SubOffsetQ[12] := 1;
  A := SolveReplyLine(M, R, 7, 1, [12..15], rmExplore);
  Check((R.Offered = Opening.Offered) and (12 in A.Played), 'Ignored pickup timing');
  M.SubOffsetQ[12] := 0;
  Exclude(M.Examples[1].Lead.BackingBreaks, 13);
  A := SolveReplyLine(M, R, 7, 1, [12..15], rmExplore);
  Check(R.Offered = Opening.Offered, 'Borrowed a missing break from another source');
  WriteLn('Independent second break selected ', Selected, ' of 32, through and exclusions passed');
end;

procedure TestPassageAfterBreak;
var
  M: TLearnedMotifItem;
  R: TMotifReply;
  A, B: TThemeLine;
  I, Seed: Integer;
begin
  M := Default(TLearnedMotifItem);
  M.ExampleCount := 2;
  for I := 0 to 15 do
    if I in [4..6, 11..13] then
    begin
      M.Action[I] := lmsAttack;
      M.Accent[I] := 80;
      Include(M.Examples[0].Lead.Known, I);
    end;
  M.Action[7] := lmsHold;
  M.Action[14] := lmsHold;
  M.SubCount[5] := 2;
  M.SubCount[13] := 2;
  M.Examples[0].Lead.BackingBreaks := [4..6];
  M.Examples[1].Lead := M.Examples[0].Lead;
  Exclude(M.Examples[1].Lead.Known, 12);
  R := Default(TMotifReply);
  R.SourceIndex := 1;
  R.Offered := [4..6];
  R.BreakSteps := R.Offered;
  Check(SolveReplyLine(M, R, 7, 1).Played = [], 'Borrowed the missing attack from a different example');
  Include(M.Examples[1].Lead.Known, 12);
  for Seed := 1 to 16 do
  begin
    A := SolveReplyLine(M, R, 7, Seed);
    B := SolveReplyLine(M, R, 7, Seed);
    Check(A.SinglePassage and (A.Example = 1) and (A.Played = B.Played),
      'Lost the selected source or changed its rhythm on replay');
    Check((A.Played = [4..7, 11, 13, 14]) or (A.Played = [4..7, 12..14]),
      'Lost a protected note, split a tie or missed the second subdivision');
  end;
  M.ExprFlags[4] := CLgfMoving;
  M.Examples[1].Lead.Pitch[4] := 60;
  Check(ThemeBaseAfterReply(M, A, R, 2, -8, 48) = 48, 'Stale shift before the break');
  Check(ThemeBaseAfterReply(M, A, R, 13, -8, 48) = 52, 'Lost the exposed transposition');
  Include(A.BassAnchors, 12);
  Check(ThemeBaseAfterReply(M, A, R, 13, -8, 48) = 48, 'Overrode the bass anchor');
  Check(SolveReplyLine(M, R, 4, 1).Played = [], 'The opening left no room for an answer');
  R.LinkOffered := True;
  Check(SolveReplyLine(M, R, 7, 1).Played = [], 'Replaced a linked reply');
  R.LinkOffered := False;
  R.LeadRests := [11];
  Check(SolveReplyLine(M, R, 7, 1).Played = [], 'Overrode a planned rest');
  R.LeadRests := [];
  R.BreakSteps := [];
  R.SourceIndex := -1;
  Check(SolveReplyLine(M, R, 7, 1).Played = [], 'Guessed a through source');
  M.ExampleCount := 1;
  B := SolveReplyLine(M, R, 7, 16);
  Check((B.Played = A.Played) and (B.Example = 0), 'Playing through changed the protected rhythm');
  R.Offered := R.Offered + [11, 12];
  M.Examples[0].Lead.BackingBreaks := R.Offered;
  Check(SolveReplyLine(M, R, 7, 1).Played = [], 'Displaced a second backing reply');
end;

procedure TestRecordedBacking;
var
  O, Control: TPhraseGraphOptions;
  P, Q: TPhrasePlan;
  I, S, Moved, HeardOther: Integer;
  Source: String;

  procedure CheckNoVote(const AWhy: String);
  var
    APlan: TPhrasePlan;
  begin
    APlan := SolvePhrasePlan(O);
    Check(APlan.Solved and (APlan.Phrases[0].Backing[0].Weight = 0), AWhy);
  end;

begin
  Source := StringOfChar('a', 64);
  O := Default(TPhraseGraphOptions);
  O.BarCount := 2;
  O.ProductionPlan.Enabled := True;
  O.ProductionPlan.Solved := True;
  SetLength(O.ProductionPlan.Bars, 2);
  SetLength(O.Grooves, 2);
  for I := 0 to 1 do
  begin
    O.ProductionPlan.Bars[I].Arc := pakPulse;
    O.ProductionPlan.Bars[I].GroovePatternIndex := I;
    with O.Grooves[I] do
    begin
      Example.SourceId := Source;
      Example.SampleRate := 48000;
      Example.FirstFrame := 96000 * I;
      Example.EndFrame := Example.FirstFrame + 96000;
      HasBassPocket := True;
      for S := 0 to 7 do
      begin
        Steps[I, S] := 79;
        BassSteps[S] := 80 + I * 128;
      end;
    end;
  end;
  O.LearnedMotifs := DefaultLearnedMotifBank;
  O.LearnedMotifs.Valid := True;
  SetLength(O.LearnedMotifs.Motifs, 3);
  for I := 0 to 2 do
    with O.LearnedMotifs.Motifs[I] do
    begin
      Weight := 0.3;
      ExampleCount := 1;
      with Examples[0] do
      begin
        SourceId := Source;
        if I = 2 then SourceId := StringOfChar('b', 64);
        SampleRate := 48000;
        FirstFrame := I * 192000;
        EndFrame := FirstFrame + 192000;
        Backing.SplitFrame := FirstFrame + 96000;
        Backing.Known := $FFFF;
        Backing.BassAttack := $00FF;
        Backing.BassHold := $FF00;
        Backing.Kit[0] := $00FF;
        if I <> 1 then Backing.Kit[1] := $FF00;
        for S := 0 to 15 do Action[S] := lmsAttack;
      end;
    end;
  { Two different occurrences support opposite halves. }
  with O.LearnedMotifs.Motifs[1] do
  begin
    ExampleCount := 2;
    Examples[1] := Examples[0];
    Inc(Examples[1].FirstFrame, 384000);
    Inc(Examples[1].EndFrame, 384000);
    Inc(Examples[1].Backing.SplitFrame, 384000);
    Examples[1].Backing.Kit[0] := 0;
    Examples[1].Backing.Kit[1] := $FF00;
  end;
  Control := O;
  Control.Grooves := nil;
  Moved := 0;
  HeardOther := 0;
  for S := 1 to 24 do
  begin
    O.Seed := S;
    Control.Seed := S;
    P := SolvePhrasePlan(O);
    Q := SolvePhrasePlan(Control);
    Check(P.Solved and Q.Solved, 'Two-bar choice failed');
    with P.Phrases[0] do
    begin
      Check((Backing[0].FirstMatches = 8) and (Backing[0].SecondMatches = 8) and
        (Backing[0].Weight > 300) and (Backing[1].Weight > 0) and
        (Backing[0].Weight + Backing[1].Weight = 600), 'Lost support, alternatives or source mass');
      Check((Backing[2].Weight = 0) and (Backing[1].FirstMatches * Backing[1].SecondMatches = 0),
        'Combined multiple takes or occurrences');
      if (MotifSlot = 0) and (Q.Phrases[0].MotifSlot = 1) then Inc(Moved);
      if MotifSlot = 2 then Inc(HeardOther);
      Check(MotifSlot = SolvePhrasePlan(O).Phrases[0].MotifSlot, 'Backing replay changed');
    end;
  end;
  Check((Moved > 0) and (HeardOther > 0), 'WFC did not use the alternative domains');
  O.TotalCells := 15;
  CheckNoVote('Partial phrase borrowed the missing last step');
  O.TotalCells := 16;
  O.CompleteBackingCells := 15;
  CheckNoVote('A clipped final cell is not a whole phrase');
  O.CompleteBackingCells := 16;
  O.Grooves[1].KitUnknown := True;
  CheckNoVote('Unknown kit voted');
  O.Grooves[1].KitUnknown := False;
  O.Grooves[1].Example.SampleRate := 44100;
  CheckNoVote('Mixed source clocks voted');
  O.Grooves[1].Example.SampleRate := 48000;
  O.Grooves[1].Example.SourceId := StringOfChar('b', 64);
  CheckNoVote('Cross-recording join voted');
  O.Grooves[1].Example.SourceId := Source;
  O.Grooves[1].SilentSteps := $FF;
  CheckNoVote('Silent second bar produced votes');
  O.Grooves[1].SilentSteps := 0;
  O.LearnedMotifs.Motifs[0].Examples[0].Backing.BassHold := 0;
  CheckNoVote('One-sided evidence forced a continuation');
end;

procedure TestAutomaticTheme;
var
  O: TPhraseGraphOptions;
  P, Q: TPhrasePlan;
  E: TMotifExample;
  I, S, Repeats, Baseline, Alternatives, Driven, Unweighted: Integer;

  function Returned(const APlan: TPhrasePlan): Boolean;
  begin
    Result := (APlan.Phrases[0].MotifSlot = 0) and (APlan.Phrases[2].MotifSlot = 0);
  end;

  procedure NoPreference(const AWhy: String);
  var
    R, K: Integer;
  begin
    P := SolvePhrasePlan(O);
    Check(P.Solved, AWhy + ' failed to solve');
    for R := 0 to High(P.Phrases) do
      for K := 0 to High(P.Phrases[R].Theme) do
        with P.Phrases[R].Theme[K] do
          Check(Weight = BaseWeight, 'Unexpected theme preference in ' + AWhy);
  end;

begin
  O := Default(TPhraseGraphOptions);
  O.BarCount := 6;
  O.ProductionPlan.Enabled := True;
  O.ProductionPlan.Solved := True;
  SetLength(O.ProductionPlan.Bars, O.BarCount);
  for I := 0 to O.BarCount - 1 do
    with O.ProductionPlan.Bars[I] do
    begin
      Arc := pakPulse;
      if I < 4 then Section := pskThemeA else Section := pskThemeAVar;
      SectionBlockIdx := I div 4;
      BarInSection := I mod 4;
    end;
  O.LearnedMotifs := DefaultLearnedMotifBank;
  O.LearnedMotifs.Valid := True;
  SetLength(O.LearnedMotifs.Motifs, 3);
  for I := 0 to 2 do
    with O.LearnedMotifs.Motifs[I] do
    begin
      SourceTag := 'same display name';
      SharedRiff[0].Partners := RiffLead;
      ExampleCount := 1;
      with Examples[0] do
      begin
        if I < 2 then SourceId := 'one' else SourceId := 'two';
        SampleRate := 48000;
        FirstFrame := I * 192000;
        EndFrame := FirstFrame + 192000;
        Lead.Known := [0..15];
        for S := 0 to 15 do
        begin
          Action[S] := lmsAttack;
          Lead.Pitch[S] := 60 + (S div 2 + I) mod 5;
        end;
      end;
    end;
  with O.LearnedMotifs.Motifs[0].Examples[0].Recurrence do
  begin
    Lag := 2;
    Shift := 5;
    Role := 2;
    Matches := 16;
    LeadMatches := 16;
    FirstFrame := 384000;
    EndFrame := 576000;
  end;
  O.LearnedMotifs.Motifs[0].Weight := 0.20;
  O.LearnedMotifs.Motifs[1].Weight := 0.50;
  O.LearnedMotifs.Motifs[2].Weight := 0.30;
  E := O.LearnedMotifs.Motifs[0].Examples[0];
  SetLength(O.Pins, 3);
  for I := 0 to 2 do
  begin
    O.Pins[I].PhraseIndex := I;
    O.Pins[I].RoleToken := 'phr_learned_motif';
    O.Pins[I].DensityToken := 'cd_lyrical_hook';
  end;
  Repeats := 0;
  Baseline := 0;
  Alternatives := 0;
  for S := 1 to 32 do
  begin
    O.Seed := S;
    O.LearnedMotifs.Motifs[0].Examples[0].Recurrence := Default(TMotifReturn);
    Q := SolvePhrasePlan(O);
    O.LearnedMotifs.Motifs[0].Examples[0] := E;
    P := SolvePhrasePlan(O);
    Check(P.Solved and Q.Solved, 'Theme comparison did not solve');
    if Returned(P) then Inc(Repeats);
    if Returned(Q) then Inc(Baseline);
    for I := 0 to 2 do
      with P.Phrases[I] do
      begin
        Check((Role = prLearnedMotif) and (Density = pcdLyricalHook) and
          not ReturnSuggested and not PlaysHook, 'Altered explicit role or invented a hook');
        Check(ThemeDensity[pcdDrivingPeak].Weight = 0, 'Weighted an operator density pin');
        if I = 1 then
          Check(Theme[0].Weight = Theme[0].BaseWeight, 'Boost outside the section entrance')
        else
        begin
          Check((Theme[0].BaseWeight = 200) and (Theme[0].Weight > 200) and
            (Theme[0].SupportSteps = 16) and (Theme[1].Weight > 0) and
            (Theme[0].Weight + Theme[1].Weight = 700) and
            (Theme[2].Weight = 300), 'Lost donor balance or a playable alternative');
          if MotifSlot <> 0 then Inc(Alternatives);
        end;
        if I > 0 then Check(MotifSlot <> P.Phrases[I - 1].MotifSlot, 'Adjacent clone');
      end;
  end;
  WriteLn('Automatic theme across 32 seeds: ', Baseline, ' -> ', Repeats, ', alternatives ', Alternatives);
  Check((Repeats > Baseline) and (Alternatives > 0), 'Missing soft preference');
  Check((PhraseDensityBudget(pcdSparseSing) = 7) and
    (PhraseDensityBudget(pcdLyricalHook) = 11) and (PhraseDensityBudget(pcdDrivingPeak) = 13),
    'Unexpected phrase budget');
  for I := 0 to 2 do O.Pins[I].DensityToken := '';
  Driven := 0;
  Unweighted := 0;
  for S := 1 to 32 do
  begin
    O.Seed := S;
    O.LearnedMotifs.Motifs[0].Examples[0].Recurrence := Default(TMotifReturn);
    Q := SolvePhrasePlan(O);
    O.LearnedMotifs.Motifs[0].Examples[0] := E;
    P := SolvePhrasePlan(O);
    Check(P.Solved and Q.Solved, 'Density comparison did not solve');
    Check(P.Phrases[1].ThemeDensity[pcdDrivingPeak].Weight = 0, 'Weighted a non-theme');
    for I := 0 to 2 do
      if I <> 1 then
      begin
        if Q.Phrases[I].Density = pcdDrivingPeak then Inc(Unweighted);
        if P.Phrases[I].Density = pcdDrivingPeak then Inc(Driven);
        with P.Phrases[I] do
        begin
          Check((Theme[0].SoundingSteps = 16) and (ThemeDensity[pcdSparseSing].Weight = 0)
            and (ThemeDensity[pcdLyricalHook].Weight = 0), 'Counted unsupported theme time');
          with ThemeDensity[pcdDrivingPeak] do
            Check((BaseWeight > 0) and (Weight > BaseWeight), 'Long line did not favor a full phrase');
        end;
      end;
  end;
  WriteLn('Unpinned density in 64 entrances, driving ', Unweighted, ' -> ', Driven);
  Check((Driven > Unweighted) and (Driven < 64), 'Density must remain a soft preference');

  with O.LearnedMotifs.Motifs[0] do
  begin
    SubCount[2] := 3;
    Action[4] := lmsHold;
    for I := 12 to 15 do Action[I] := lmsRest;
    Examples[0].Lead.Known := [0..3, 5..11];
    Examples[0].Recurrence.LeadMatches := 12;
  end;
  P := SolvePhrasePlan(O);
  with P.Phrases[0] do
    Check((Theme[0].SoundingSteps = 12) and (Theme[0].SupportSteps = 11) and
      (ThemeDensity[pcdLyricalHook].Weight > 0) and (ThemeDensity[pcdDrivingPeak].Weight > 0) and
      (ThemeDensity[pcdSparseSing].Weight = 0), 'Tie, triplet or shared budget miscounted');
  O.LearnedMotifs.Motifs[0].Examples[0].Lead.Known := [0..3, 5..10];
  P := SolvePhrasePlan(O);
  Check((P.Phrases[0].Theme[0].SupportSteps > 0) and (P.Phrases[0].Theme[0].SoundingSteps = 0)
    and (P.Phrases[0].ThemeDensity[pcdDrivingPeak].Weight = 0), 'Partial source changed density');
  with O.LearnedMotifs.Motifs[0] do
  begin
    SubCount[2] := 1;
    for I := 0 to 15 do Action[I] := lmsAttack;
    Examples[0] := E;
  end;
  O.Pins := nil;
  O.TotalCells := 47;
  NoPreference('partial return');
  O.TotalCells := 48;
  O.ProductionPlan.Bars[4].Section := pskContrastB;
  NoPreference('contrast');
  O.ProductionPlan.Bars[4].Section := pskThemeAVar;
  O.ProductionPlan.Bars[5].Arc := pakDrop;
  NoPreference('drop');
  O.ProductionPlan.Bars[5].Arc := pakPulse;
  O.ProductionPlan.Bars[4].DrumPhrase := dprFillBig;
  NoPreference('large fill');
  O.ProductionPlan.Bars[4].DrumPhrase := dprPocketA;
  SetLength(O.Pins, 1);
  O.Pins[0].PhraseIndex := 2;
  O.Pins[0].RoleToken := 'phr_breath';
  NoPreference('breath pin');
  O.Pins[0].DensityToken := 'cd_tacet';
  NoPreference('silence pin');
  O.Pins := nil;
  O.LearnedMotifs.Motifs[0].Examples[0].Recurrence.Lag := 3;
  NoPreference('insufficient gap');
  O.LearnedMotifs.Motifs[0].Examples[0] := E;
  O.LearnedMotifs.Motifs[0].Examples[0].Recurrence.Role := 0;
  O.LearnedMotifs.Motifs[0].Examples[0].Recurrence.LeadMatches := 8;
  NoPreference('weak lead');
  O.LearnedMotifs.Motifs[0].Examples[0] := E;
  O.LearnedMotifs.Motifs[0].Examples[0].Lead.Known := [0, 1];
  NoPreference('pedal note');
  O.LearnedMotifs.Motifs[0].Examples[0].Lead.Known := [];
  NoPreference('missing lead');
  O.LearnedMotifs.Motifs[0].Examples[0] := E;
  O.LearnedMotifs.Motifs[1].Examples[0].SourceId := 'three';
  NoPreference('other recordings only');
  O.LearnedMotifs.Motifs[1].Examples[0].SourceId := 'one';
  O.LearnedMotifs.Motifs[1].SharedRiff := Default(TSharedRiff);
  NoPreference('unrelated slot group');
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
  TestThemeLine;
  TestPassageLine;
  TestPassageAfterBreak;
  TestIncomingRegister;
  TestIndependentLateReply;
  TestSharedLeadPitch;
  TestThemeBassAnchors;
  TestThemeTurns;
  TestThemeRegister;
  TestThemeAnswer;
  TestAutomaticTheme;
  TestRecordedBacking;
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
