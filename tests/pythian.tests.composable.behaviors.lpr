(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.tests.composable.behaviors;

{$mode delphi}
{$H+}

{ Checked Win64 FPC 3.2.2 regression suite for Stage R2:
  Composable Purpose-Driven WFC Behaviors & Visible Bridges.
  Proves the 2-entrance kick/bass/phrase fixture, reversible backtracking,
  budget exhaustion vs proven contradiction, and all 7 mandatory invariants. }

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.wfc.behavior.negotiate;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

function CandidateScore(const ARes: TNegotiationResult;
  const AVarId, ACandKey: String): Int64;
var
  T: TVariableDecisionTrace;
  I: Integer;
begin
  Result := -999999;
  if not FindNegotiatedTrace(ARes, AVarId, T) then Exit;
  for I := 0 to High(T.FinalEvaluation.Candidates) do
    if T.FinalEvaluation.Candidates[I].CandidateKey = ACandKey then
      Exit(T.FinalEvaluation.Candidates[I].TotalScoreMilli);
end;

procedure TestTwoEntranceKickFixture;
var
  LVars: TGraphVariableSnapshots;
  LBridges: TMusicalBridgeSpecs;
  LSpaceBeh, LPickupBeh, LPickup2x, LComboAB, LComboBA, LHardLock, LMovedPickup: TMusicalBehaviorSpec;
  LBehs: TMusicalBehaviorSpecList;
  LCtx: TBehaviorEvalContext;
  LRes, LResBA: TNegotiationResult;
  LChoice, LChoiceBA: String;
  S, LEarlyCnt, LLateCnt: Integer;
begin
  WriteLn('=== Test 1: 2-Entrance Kick / Bass / Phrase Fixture (Exact Milli-Unit Arithmetic) ===');
  LCtx := Default(TBehaviorEvalContext);
  LCtx.SectionName := 'chorus';
  LCtx.BarIndex := 8;
  LCtx.PhraseIndex := 4;

  SetLength(LVars, 3);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_space', 4000)], True, 'open_space');
  LVars[1] := MakeVariableSnapshot('bass_pickup', mgpBass, mepPickupOptions, 'bass',
    [MakeCandidateSpec('pickup_early', 4000)], True, 'pickup_early');
  LVars[2] := MakeVariableSnapshot('kick_entry', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('early', 4000), MakeCandidateSpec('late', 4000)], False, '');

  SetLength(LBridges, 2);
  LBridges[0] := MakeBridgeSpec('br_phrase_kick', 'Phrase Space -> Kick Entry',
    mgpPhrase, mepEndingOptions, 'lead', mgpPercussion, mepEntryOptions, 'kick', roMeasuredSource, True);
  LBridges[1] := MakeBridgeSpec('br_bass_kick', 'Bass Pickup -> Kick Entry',
    mgpBass, mepPickupOptions, 'bass', mgpPercussion, mepEntryOptions, 'kick', roMeasuredSource, True);

  { 1a. Local 4/4 tie varies across seeds via TGraph }
  LEarlyCnt := 0;
  LLateCnt := 0;
  LBehs := nil;
  for S := 1 to 30 do
  begin
    LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(Cardinal(S * 97)));
    Check(LRes.Status = nsSolved, Format('Tie solve seed=%d succeeds', [S]));
    if FindNegotiatedChoice(LRes, 'kick_entry', LChoice) then
    begin
      if LChoice = 'early' then Inc(LEarlyCnt)
      else if LChoice = 'late' then Inc(LLateCnt);
    end;
  end;
  Check((LEarlyCnt > 0) and (LLateCnt > 0),
    Format('Local 4/4 tie explores both early (%d) and late (%d) across seeds', [LEarlyCnt, LLateCnt]));

  { Behaviors: Space (+3 -> late), Bass pickup (+2 -> early) }
  LSpaceBeh := BehaviorAtom('beh_space_late', 'Pause after lead favors late kick',
    mgpPercussion, mepEntryOptions, 'kick', 'late', 3000, 'obs_phrase_space',
    roMeasuredSource, 'src:b0..1', 'br_phrase_kick',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');

  LPickupBeh := BehaviorAtom('beh_pickup_early', 'Early bass pickup favors early kick',
    mgpPercussion, mepEntryOptions, 'kick', 'early', 2000, 'obs_bass_pickup',
    roMeasuredSource, 'src:b2..3', 'br_bass_kick',
    True, mgpBass, mepPickupOptions, 'bass', 'pickup_early');

  { 1b. Space alone: late=7000 vs early=4000 across 20 seeds }
  SetLength(LBehs, 1); LBehs[0] := LSpaceBeh;
  for S := 1 to 20 do
  begin
    LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(Cardinal(S * 131)));
    Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'late'),
      Format('Space alone -> late wins seed=%d', [S]));
  end;
  Check((CandidateScore(LRes, 'kick_entry', 'late') = 7000) and
        (CandidateScore(LRes, 'kick_entry', 'early') = 4000),
    'Space alone scores exact 7000 vs 4000');

  { 1c. Pickup alone: early=6000 vs late=4000 across 20 seeds }
  LBehs[0] := LPickupBeh;
  for S := 1 to 20 do
  begin
    LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(Cardinal(S * 131)));
    Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'early'),
      Format('Pickup alone -> early wins seed=%d', [S]));
  end;
  Check((CandidateScore(LRes, 'kick_entry', 'early') = 6000) and
        (CandidateScore(LRes, 'kick_entry', 'late') = 4000),
    'Pickup alone scores exact 6000 vs 4000');

  { 1d. Combined (both orders): late=7000 vs early=6000 }
  LComboAB := BehaviorCombine('combo_ab', 'Space + Pickup', [LSpaceBeh, LPickupBeh]);
  LComboBA := BehaviorCombine('combo_ba', 'Pickup + Space', [LPickupBeh, LSpaceBeh]);
  LBehs[0] := LComboAB;
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  LBehs[0] := LComboBA;
  LResBA := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'late'),
    'Combined A+B favors late (7000 vs 6000)');
  Check(FindNegotiatedChoice(LResBA, 'kick_entry', LChoiceBA) and (LChoiceBA = LChoice),
    'Reversing registration order (B+A) preserves exact choice');
  Check((CandidateScore(LRes, 'kick_entry', 'late') = 7000) and
        (CandidateScore(LRes, 'kick_entry', 'early') = 6000) and
        (CandidateScore(LResBA, 'kick_entry', 'late') = 7000) and
        (CandidateScore(LResBA, 'kick_entry', 'early') = 6000),
    'Combined scores exact 7000 vs 6000 in both registration orders');

  { 1e. Doubled Bass influence (2.0x = 2000 milli): early=8000 vs late=7000 }
  LPickup2x := BehaviorWithStrength('pickup_2x', LPickupBeh, 2000);
  LBehs[0] := BehaviorCombine('combo_2x', 'Space + 2x Pickup', [LSpaceBeh, LPickup2x]);
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'early'),
    'Doubled bass pickup tips decision to early (8000 vs 7000)');
  Check((CandidateScore(LRes, 'kick_entry', 'early') = 8000) and
        (CandidateScore(LRes, 'kick_entry', 'late') = 7000),
    'Doubled bass scores exact 8000 vs 7000');

  { 1f. Hard requirement "wait until lead finishes" overrides 2x bass strength }
  LHardLock := BehaviorRequirement('req_wait_lead', 'Wait until lead finishes',
    rkForbidCandidate, mgpPercussion, mepEntryOptions, 'kick', 'early',
    'Lead phrase must complete before kick enters', roOperatorDirection, 'br_phrase_kick');
  SetLength(LBehs, 2);
  LBehs[0] := BehaviorCombine('combo_2x_locked', 'Space + 2x Pickup', [LSpaceBeh, LPickup2x]);
  LBehs[1] := LHardLock;
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'late'),
    'Hard lock wait_until_lead_finishes overrides 2x bass influence -> late');

  { 1g. Moved pickup into pause: both favor late -> late=9000 vs early=4000 }
  LVars[1] := MakeVariableSnapshot('bass_pickup', mgpBass, mepPickupOptions, 'bass',
    [MakeCandidateSpec('pickup_in_pause', 4000)], True, 'pickup_in_pause');
  LMovedPickup := BehaviorAtom('beh_pickup_pause', 'Bass pickup in pause favors late kick',
    mgpPercussion, mepEntryOptions, 'kick', 'late', 2000, 'obs_bass_pickup_moved',
    roMeasuredSource, 'src:b4..5', 'br_bass_kick',
    True, mgpBass, mepPickupOptions, 'bass', 'pickup_in_pause');
  SetLength(LBehs, 1);
  LBehs[0] := BehaviorCombine('combo_agree', 'Space + Moved Pickup', [LSpaceBeh, LMovedPickup]);
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'late'),
    'Moved pickup aligns with space -> late wins');
  Check((CandidateScore(LRes, 'kick_entry', 'late') = 9000) and
        (CandidateScore(LRes, 'kick_entry', 'early') = 4000),
    'Aligned behaviors score exact 9000 vs 4000');
end;

procedure TestBacktrackingAndBudgetDistinction;
var
  LVars: TGraphVariableSnapshots;
  LBridges: TMusicalBridgeSpecs;
  LBehs: TMusicalBehaviorSpecList;
  LCtx: TBehaviorEvalContext;
  LRes, LResBudget, LResContra: TNegotiationResult;
  LChoiceA, LChoiceB, LChoiceC, LChoiceD: String;
  LOpts: TNegotiationOptions;
begin
  WriteLn('=== Test 2: Reversible Backtracking, Ghost-Support Cleanup & Budget Distinction ===');
  LCtx := Default(TBehaviorEvalContext);
  (* Construct a 3-way triangle (A, B, C) + dependent D:
    A has [x (8000), y (7000)]; B has [b1, b2]; C has [c1, c2]; D watches A=x (+3000 on d_bad).
    Bridge rules:
      A-B: (x, b2) forbidden -> A=x forces B=b1
      A-C: (x, c2) forbidden -> A=x forces C=c1
      B-C: (b1, c1) FORBIDDEN!
    Notice: at root, every single value in A, B, C has pairwise support on every edge:
      A=x has B=b1 and C=c1; B=b1 has A=x and C=c2; C=c1 has A=x and B=b2!
    So pairwise AC-3 CANNOT prune A=x upfront. Search MUST try A=x (score 8000) FIRST,
    propagate B=b1 and C=c1, hit the B-C contradiction (b1,c1 forbidden), cleanly ROLL BACK
    A=x (and remove any ghost support A=x gave to D!), and solve with A=y (score 7000)! *)
  SetLength(LVars, 4);
  LVars[0] := MakeVariableSnapshot('var_a', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('x', 8000), MakeCandidateSpec('y', 7000)]);
  LVars[1] := MakeVariableSnapshot('var_b', mgpBass, mepPickupOptions, 'bass',
    [MakeCandidateSpec('b1', 4000), MakeCandidateSpec('b2', 4000)]);
  LVars[2] := MakeVariableSnapshot('var_c', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('c1', 4000), MakeCandidateSpec('c2', 4000)]);
  LVars[3] := MakeVariableSnapshot('var_d', mgpArrangement, mepArcOptions, 'arr',
    [MakeCandidateSpec('d_follow_x', 4000), MakeCandidateSpec('d_safe', 5000)]);

  SetLength(LBridges, 4);
  LBridges[0] := MakeBridgeSpec('br_ab', 'A-B', mgpPhrase, mepEndingOptions, 'lead',
    mgpBass, mepPickupOptions, 'bass');
  AddBridgePairRule(LBridges[0], 'r_ab_no_xb2', 'x', 'b2', False, 'x forbids b2');

  LBridges[1] := MakeBridgeSpec('br_ac', 'A-C', mgpPhrase, mepEndingOptions, 'lead',
    mgpPercussion, mepEntryOptions, 'kick');
  AddBridgePairRule(LBridges[1], 'r_ac_no_xc2', 'x', 'c2', False, 'x forbids c2');

  LBridges[2] := MakeBridgeSpec('br_bc', 'B-C', mgpBass, mepPickupOptions, 'bass',
    mgpPercussion, mepEntryOptions, 'kick');
  AddBridgePairRule(LBridges[2], 'r_bc_no_b1c1', 'b1', 'c1', False, 'b1 and c1 clash');

  LBridges[3] := MakeBridgeSpec('br_ad', 'A-D', mgpPhrase, mepEndingOptions, 'lead',
    mgpArrangement, mepArcOptions, 'arr');

  SetLength(LBehs, 1);
  LBehs[0] := BehaviorAtom('beh_x_boosts_d', 'A=x boosts d_follow_x',
    mgpArrangement, mepArcOptions, 'arr', 'd_follow_x', 3000, 'obs_ad',
    roMeasuredSource, '', 'br_ad',
    True, mgpPhrase, mepEndingOptions, 'lead', 'x');

  LOpts := DefaultNegotiationOptions(2026, 64);
  LOpts.BidirectionalSoftSupport := False; { keep A=x=8000, A=y=7000 clean }
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, LOpts);
  Check(LRes.Status = nsSolved, 'Triangle backtrack fixture solves cleanly');
  Check(LRes.BacktrackCount >= 1, Format('BacktrackCount >= 1 (got %d)', [LRes.BacktrackCount]));
  Check(FindNegotiatedChoice(LRes, 'var_a', LChoiceA) and (LChoiceA = 'y'),
    'Search rolled back infeasible local winner x (8000) and recovered legal y (7000)');
  Check(FindNegotiatedChoice(LRes, 'var_b', LChoiceB) and
        FindNegotiatedChoice(LRes, 'var_c', LChoiceC) and
        not ((LChoiceB = 'b1') and (LChoiceC = 'c1')),
    'Solved assignment honors B-C compatibility');
  Check(FindNegotiatedChoice(LRes, 'var_d', LChoiceD) and (LChoiceD = 'd_safe'),
    'Rolling back A=x cleared ghost support on D so d_safe (5000) beats d_follow_x (4000)');
  Check(CandidateScore(LRes, 'var_d', 'd_follow_x') = 4000,
    'D final score for d_follow_x is exact 4000 (zero leftover ghost support)');

  { Budget exhaustion: MaxSearchSteps=1 MUST return nsBudgetExhausted (NOT contradiction!) }
  LOpts.MaxSearchSteps := 1;
  LResBudget := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, LOpts);
  Check(LResBudget.Status = nsBudgetExhausted,
    Format('MaxSearchSteps=1 returns nsBudgetExhausted (got %s)', [NegotiationStatusName(LResBudget.Status)]));

  { True proven contradiction: pin var_a='x' }
  LVars[0].Pinned := True;
  LVars[0].PinnedCandidateKey := 'x';
  LOpts.MaxSearchSteps := 64;
  LResContra := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, LOpts);
  Check(LResContra.Status = nsProvenContradiction,
    Format('Pinned infeasible var_a=x returns nsProvenContradiction (got %s)', [NegotiationStatusName(LResContra.Status)]));
  Check((Length(LResContra.ConflictingVariables) > 0) and (Length(LResContra.ConflictingRuleIds) > 0),
    'Proven contradiction names conflicting variables and rules');
end;

procedure TestAllSevenInvariants;
var
  LVars, LSynthVars: TGraphVariableSnapshots;
  LBridges, LSynthBridges, LBadBridges: TMusicalBridgeSpecs;
  LSpace, LCombo, LMuted, LScoped, LHistBeh, LRebound, LBadRebind,
  LRevA, LRevB, LDup1, LDup2, LDist2, LCondReq: TMusicalBehaviorSpec;
  LBehs: TMusicalBehaviorSpecList;
  LCtx, LOtherCtx: TBehaviorEvalContext;
  LRes1, LRes2, LRes3: TNegotiationResult;
  LChoice, LChoice2, LChoiceHarm, LErr, LSerialized: String;
  LBundle, LDecoded: TMusicalBehaviorBundle;
  T: TVariableDecisionTrace;
  LDedupFound: Boolean;
  I, S: Integer;
begin
  WriteLn('=== Test 3: All 7 Composable Behavior & Visible Bridge Invariants ===');
  LCtx := Default(TBehaviorEvalContext);
  LCtx.SectionName := 'chorus';
  LCtx.BarIndex := 8;
  LCtx.PhraseIndex := 4;

  { Invariant 1: Mute, Scoped, WhenHistory }
  SetLength(LVars, 3);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_space', 4000)], True, 'open_space');
  LVars[1] := MakeVariableSnapshot('kick_entry', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('early', 4500), MakeCandidateSpec('late', 4000)]);
  LVars[2] := MakeVariableSnapshot('harmony_voicing', mgpHarmony, mepPhraseInput, 'harmony',
    [MakeCandidateSpec('open_fifth', 6000), MakeCandidateSpec('closed_triad', 4000)]);

  SetLength(LBridges, 1);
  LBridges[0] := MakeBridgeSpec('br_pk', 'Phrase -> Kick', mgpPhrase, mepEndingOptions, 'lead',
    mgpPercussion, mepEntryOptions, 'kick');

  LSpace := BehaviorAtom('b_space', 'Space favors late', mgpPercussion, mepEntryOptions, 'kick', 'late',
    3000, 'ev_space', roMeasuredSource, 'src:0..1', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');

  { Muted soft -> early (4500) wins; unmuted -> late (7000) wins }
  LMuted := BehaviorMuted('b_space_muted', LSpace, False);
  SetLength(LBehs, 1); LBehs[0] := LMuted;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes1, 'kick_entry', LChoice) and (LChoice = 'early') and
        (CandidateScore(LRes1, 'kick_entry', 'late') = 4000),
    'Inv1: Muting soft behavior contributes 0 delta');

  { Scoped to chorus only }
  LScoped := BehaviorDuring('b_chorus_only', LSpace, ScopeSection('chorus'));
  LBehs[0] := LScoped;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  LOtherCtx := LCtx;
  LOtherCtx.SectionName := 'verse';
  LRes2 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LOtherCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes1, 'kick_entry', LChoice) and (LChoice = 'late') and
        FindNegotiatedChoice(LRes2, 'kick_entry', LChoice2) and (LChoice2 = 'early'),
    'Inv1: Scoped behavior applies in chorus and is silent in verse');

  { WhenHistory activates only after plan history records hook_played }
  LHistBeh := BehaviorWhenHistory('b_after_hook', LSpace, 'hook_played', 1);
  LBehs[0] := LHistBeh;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  RecordPlanHistory(LCtx.History, 'hook_played', 2, 1);
  LRes2 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes1, 'kick_entry', LChoice) and (LChoice = 'early') and
        FindNegotiatedChoice(LRes2, 'kick_entry', LChoice2) and (LChoice2 = 'late'),
    'Inv1: BehaviorWhenHistory activates strictly from replayable plan history');

  { Invariant 2: Rebind same behavior combo to LeadSynth + reject incompatible ports }
  LRebound := RebindBehaviorTarget(LSpace, mgpPercussion, mgpLeadSynth, mepEntryOptions, 'synth_lead', LErr);
  Check(LErr = '', 'Inv2: Valid rebind percussion -> lead_synth succeeds');
  SetLength(LSynthVars, 2);
  LSynthVars[0] := LVars[0];
  LSynthVars[1] := MakeVariableSnapshot('synth_entry', mgpLeadSynth, mepEntryOptions, 'synth_lead',
    [MakeCandidateSpec('early', 4500), MakeCandidateSpec('late', 4000)]);
  SetLength(LSynthBridges, 1);
  LSynthBridges[0] := MakeBridgeSpec('br_pk', 'Phrase -> LeadSynth', mgpPhrase, mepEndingOptions, 'lead',
    mgpLeadSynth, mepEntryOptions, 'synth_lead');
  LBehs[0] := LRebound;
  LRes1 := SolveNegotiatedGraphs(LSynthVars, LSynthBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes1.Status = nsSolved) and FindNegotiatedChoice(LRes1, 'synth_entry', LChoice) and (LChoice = 'late'),
    'Inv2: Rebound behavior drives mgpLeadSynth entrance cleanly');

  { Incompatible bridge port validation }
  SetLength(LBadBridges, 1);
  LBadBridges[0] := MakeBridgeSpec('br_bad', 'Invalid Pickup->Arc', mgpBass, mepPickupOptions, 'bass',
    mgpArrangement, mepArcOptions, 'arr');
  Check(not ValidateBridgeSpec(LBadBridges[0], LErr) and (LErr <> ''),
    'Inv2: Incompatible bridge ports fail validation explicitly');
  LRes2 := SolveNegotiatedGraphs(LSynthVars, LBadBridges, nil, LCtx, DefaultNegotiationOptions(2026));
  Check(LRes2.Status = nsInvalidWiring, 'Inv2: Solver rejects incompatible bridge with nsInvalidWiring');
  LBadRebind := RebindBehaviorTarget(
    BehaviorAtom('b_pick', '', mgpPercussion, mepEntryOptions, 'kick', 'early', 2000, 'ev_p',
      roMeasuredSource, '', '', True, mgpBass, mepPickupOptions, 'bass', 'p'),
    mgpPercussion, mgpArrangement, mepArcOptions, 'arr', LErr);
  Check((LErr <> '') and (Length(LBadRebind.Nodes) = 0),
    'Inv2: Rebinding to incompatible port fails explicitly with error');

  { Invariant 3: Disconnecting bridge leaves graphs standalone & unrelated Harmony untouched }
  LBridges[0].Enabled := False;
  LBehs[0] := LSpace;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes1.Status = nsSolved) and
        FindNegotiatedChoice(LRes1, 'kick_entry', LChoice) and (LChoice = 'early') and
        FindNegotiatedChoice(LRes1, 'harmony_voicing', LChoiceHarm) and (LChoiceHarm = 'open_fifth'),
    'Inv3: Disabled bridge disconnects cross-graph influence while leaving standalone & unrelated Harmony intact');
  LBridges[0].Enabled := True;

  { Invariant 4: Bi-directional reverse influence (pinning kick shifts unlocked phrase!) }
  SetLength(LVars, 2);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_space', 4000), MakeCandidateSpec('closed_end', 4000)]);
  LVars[1] := MakeVariableSnapshot('kick_entry', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('early', 4000), MakeCandidateSpec('late', 4000)], True, 'late');
  LRevA := BehaviorAtom('b_open_late', '', mgpPercussion, mepEntryOptions, 'kick', 'late',
    3000, 'ev_open_late', roMeasuredSource, '', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');
  LRevB := BehaviorAtom('b_closed_early', '', mgpPercussion, mepEntryOptions, 'kick', 'early',
    2000, 'ev_closed_early', roMeasuredSource, '', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'closed_end');
  SetLength(LBehs, 2);
  LBehs[0] := LRevA;
  LBehs[1] := LRevB;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes1, 'phrase_end', LChoice) and (LChoice = 'open_space'),
    'Inv4: Pinning kick=late pulls unlocked phrase to open_space (7000 vs 4000)');
  LVars[1].PinnedCandidateKey := 'early';
  LRes2 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes2, 'phrase_end', LChoice2) and (LChoice2 = 'closed_end'),
    'Inv4: Pinning kick=early pulls unlocked phrase to closed_end (6000 vs 4000)');

  { Conditional requirement test (rkConditionalRequireCandidate):
    if answer=linked -> require pre_rest=rest; if answer=through -> pre_rest stays free! }
  SetLength(LVars, 2);
  LVars[0] := MakeVariableSnapshot('reply_choice', mgpPhrase, mepReturnWindow, 'lead',
    [MakeCandidateSpec('linked', 4000), MakeCandidateSpec('through', 4000)], True, 'through');
  LVars[1] := MakeVariableSnapshot('pre_answer_rest', mgpHarmony, mepSpaceInput, 'harmony',
    [MakeCandidateSpec('rest', 4000), MakeCandidateSpec('play', 6000)]);
  LCondReq := BehaviorRequirement('req_cond_rest', 'Rest before answer when linked',
    rkConditionalRequireCandidate, mgpHarmony, mepSpaceInput, 'harmony', 'rest',
    'Conditional rest before linked answer', roOperatorDirection, '',
    True, mgpPhrase, mepReturnWindow, 'lead', 'linked');
  SetLength(LBehs, 1); LBehs[0] := LCondReq;
  LRes1 := SolveNegotiatedGraphs(LVars, nil, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes1, 'pre_answer_rest', LChoice) and (LChoice = 'play'),
    'Conditional requirement leaves pre_answer_rest free (play) when reply=through');
  LVars[0].PinnedCandidateKey := 'linked';
  LRes2 := SolveNegotiatedGraphs(LVars, nil, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(FindNegotiatedChoice(LRes2, 'pre_answer_rest', LChoice2) and (LChoice2 = 'rest'),
    'Conditional requirement enforces pre_answer_rest=rest when reply=linked');

  { Invariant 5: Loop & shared-ancestor deduplication + distinct observations add }
  SetLength(LVars, 2);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_space', 4000)], True, 'open_space');
  LVars[1] := MakeVariableSnapshot('kick_entry', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('early', 4000), MakeCandidateSpec('late', 4000)]);
  LDup1 := BehaviorAtom('b_ancestor_a', 'Shared ancestor route A', mgpPercussion, mepEntryOptions, 'kick', 'late',
    3000, 'obs_same_source_bar', roChildDiscovery, 'src:b1', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');
  LDup2 := BehaviorAtom('b_ancestor_b', 'Shared ancestor route B', mgpPercussion, mepEntryOptions, 'kick', 'late',
    3000, 'obs_same_source_bar', roChildDiscovery, 'src:b1', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');
  LDist2 := BehaviorAtom('b_distinct', 'Independent second recording observation', mgpPercussion, mepEntryOptions, 'kick', 'late',
    1500, 'obs_different_source_bar', roMeasuredSource, 'src:b9', 'br_pk',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');
  LCombo := BehaviorCombine('combo_shared_and_distinct', 'Nested shared + distinct',
    [BehaviorCombine('sub_shared', '', [LDup1, LDup2]), LDist2]);
  SetLength(LBehs, 1); LBehs[0] := LCombo;
  LRes1 := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(CandidateScore(LRes1, 'kick_entry', 'late') = 8500,
    Format('Inv5: Shared obs counted ONCE (+3000) + distinct obs adds (+1500) = 8500 (got %d)',
      [CandidateScore(LRes1, 'kick_entry', 'late')]));
  LDedupFound := False;
  if FindNegotiatedTrace(LRes1, 'kick_entry', T) then
    for I := 0 to High(T.FinalEvaluation.Candidates) do
      if T.FinalEvaluation.Candidates[I].CandidateKey = 'late' then
        for S := 0 to High(T.FinalEvaluation.Candidates[I].Contributions) do
          if T.FinalEvaluation.Candidates[I].Contributions[S].WasDeduplicated then
            LDedupFound := True;
  Check(LDedupFound, 'Inv5: Explanation log explicitly marks deduplicated shared observation');

  { Invariant 7: Versioned Save / Reopen round-trip parity }
  LBundle := Default(TMusicalBehaviorBundle);
  LBundle.Version := MusicalBehaviorFormatVersion;
  LBundle.BundleId := 'child-style-bundle-v1';
  LBundle.Bridges := LBridges;
  SetLength(LBundle.Behaviors, 2);
  LBundle.Behaviors[0] := LCombo;
  LBundle.Behaviors[1] := BehaviorDuring('scoped_hist', LHistBeh, ScopeBars(0, 16));
  LSerialized := EncodeBehaviorBundleText(LBundle);
  Check(DecodeBehaviorBundleText(LSerialized, LDecoded, LErr) and (LErr = ''),
    'Inv7: EncodeBehaviorBundleText -> DecodeBehaviorBundleText round-trips cleanly (' + LErr + ')');
  Check((Length(LDecoded.Bridges) = Length(LBundle.Bridges)) and
        (Length(LDecoded.Behaviors) = Length(LBundle.Behaviors)),
    'Inv7: Decoded bundle preserves exact bridge and behavior counts');
  LRes2 := SolveNegotiatedGraphs(LVars, LBundle.Bridges, LBundle.Behaviors, LCtx, DefaultNegotiationOptions(2026));
  LRes3 := SolveNegotiatedGraphs(LVars, LDecoded.Bridges, LDecoded.Behaviors, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes2.Status = LRes3.Status) and
        (CandidateScore(LRes2, 'kick_entry', 'late') = CandidateScore(LRes3, 'kick_entry', 'late')) and
        (CandidateScore(LRes2, 'kick_entry', 'early') = CandidateScore(LRes3, 'kick_entry', 'early')),
    'Inv7: Reopened bundle solves identically to in-memory bundle');
end;

procedure TestFinding4WiringAndOperatorLocks;
var
  LVars: TGraphVariableSnapshots;
  LBridges, LTypoBridges: TMusicalBridgeSpecs;
  LBehs: TMusicalBehaviorSpecList;
  LSpace, LPickup, LPickup2x, LWaitReq, LBadEndpoint: TMusicalBehaviorSpec;
  LBundle, LDecoded: TMusicalBehaviorBundle;
  LCtx: TBehaviorEvalContext;
  LRes, LResPin, LResSer: TNegotiationResult;
  LChoice, LText, LErr: String;
begin
  WriteLn('=== Test 4 (Finding 4): Strict Wiring Validation & Muted-Bridge Operator Lock Preservation ===');
  LCtx := Default(TBehaviorEvalContext);
  LCtx.SectionName := 'chorus';
  LCtx.BarIndex := 4;
  LCtx.PhraseIndex := 2;

  SetLength(LVars, 3);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_space', 4000)], True, 'open_space');
  LVars[1] := MakeVariableSnapshot('bass_pickup', mgpBass, mepPickupOptions, 'bass',
    [MakeCandidateSpec('pickup_hit', 4000)], True, 'pickup_hit');
  LVars[2] := MakeVariableSnapshot('kick_entry', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('early', 4000), MakeCandidateSpec('late', 4000)]);

  SetLength(LBridges, 2);
  LBridges[0] := MakeBridgeSpec('br_phrase_kick', 'Phrase -> Kick',
    mgpPhrase, mepEndingOptions, 'lead', mgpPercussion, mepEntryOptions, 'kick');
  LBridges[1] := MakeBridgeSpec('br_bass_kick', 'Bass -> Kick',
    mgpBass, mepPickupOptions, 'bass', mgpPercussion, mepEntryOptions, 'kick');

  LSpace := BehaviorAtom('beh_wait_space', 'Drummer waits after lead phrase',
    mgpPercussion, mepEntryOptions, 'kick', 'late',
    2500, 'obs_phrase_space_b4', roMeasuredSource, 'recA:b4', 'br_phrase_kick',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');
  LPickup := BehaviorAtom('beh_answer_pickup', 'Drummer answers bass pickup early',
    mgpPercussion, mepEntryOptions, 'kick', 'early',
    2000, 'obs_bass_pickup_b4', roMeasuredSource, 'recB:b4', 'br_bass_kick',
    True, mgpBass, mepPickupOptions, 'bass', 'pickup_hit');
  LPickup2x := BehaviorWithStrength('beh_answer_pickup_2x', LPickup, 2000);
  LWaitReq := BehaviorRequirement('req_wait_for_lead', 'Operator requires waiting for lead',
    rkForbidPair, mgpPercussion, mepEntryOptions, 'kick', 'early',
    'Operator locked drummer to wait until lead finishes', roOperatorDirection, 'br_phrase_kick',
    True, mgpPhrase, mepEndingOptions, 'lead', 'open_space');

  SetLength(LBehs, 3);
  LBehs[0] := LSpace;
  LBehs[1] := LPickup2x;
  LBehs[2] := LWaitReq;

  { 4a. Rename br_phrase_kick -> br_typo: MUST fail with nsInvalidWiring (both unlocked and pinned early)! }
  LTypoBridges := Copy(LBridges);
  LTypoBridges[0].BridgeId := 'br_typo';
  LRes := SolveNegotiatedGraphs(LVars, LTypoBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LRes.Status = nsInvalidWiring,
    'F4a: Dangling BridgeId br_phrase_kick -> br_typo returns nsInvalidWiring (never solved)');
  Check((Length(LRes.ConflictingRuleIds) >= 1) and (LRes.ConflictingRuleIds[0] = 'br_phrase_kick'),
    'F4a: nsInvalidWiring names the exact dangling bridge ID');

  LVars[2].Pinned := True;
  LVars[2].PinnedCandidateKey := 'early';
  LResPin := SolveNegotiatedGraphs(LVars, LTypoBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LResPin.Status = nsInvalidWiring,
    'F4a: Pinned early with typo bridge returns nsInvalidWiring (never silently drops lock to solved)');
  LVars[2].Pinned := False;
  LVars[2].PinnedCandidateKey := '';

  { 4b. Mismatched endpoint binding returns nsInvalidWiring }
  LBadEndpoint := BehaviorAtom('beh_bad_ep', 'Wrong endpoint on br_phrase_kick',
    mgpBass, mepPickupOptions, 'bass', 'pickup_hit', 1000, 'ev_bad', roMeasuredSource, '', 'br_phrase_kick');
  LRes := SolveNegotiatedGraphs(LVars, LBridges, [LBadEndpoint], LCtx, DefaultNegotiationOptions(2026));
  Check(LRes.Status = nsInvalidWiring,
    'F4b: Behavior targeting non-bridge endpoint returns nsInvalidWiring');

  { 4c. Disabling br_phrase_kick mutes soft evidence ONLY while hard operator lock survives! }
  LBridges[0].Enabled := False;
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'kick_entry', LChoice) and (LChoice = 'late'),
    'F4c: Disabling bridge mutes soft evidence but preserves operator hard wait lock (late wins)');
  Check(CandidateScore(LRes, 'kick_entry', 'late') = 4000,
    'F4c: Disabled bridge contributes 0 soft delta to late (4000 base only)');

  LVars[2].Pinned := True;
  LVars[2].PinnedCandidateKey := 'early';
  LResPin := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LResPin.Status = nsProvenContradiction,
    'F4c: Pinning early while bridge is muted still reports nsProvenContradiction against operator wait lock');

  { 4d. Serialization round-trip preserves exact muted-bridge operator lock & typo wiring failure }
  LBundle := Default(TMusicalBehaviorBundle);
  LBundle.Version := MusicalBehaviorFormatVersion;
  LBundle.BundleId := 'f4-muted-bridge-lock';
  LBundle.Bridges := LBridges;
  LBundle.Behaviors := LBehs;
  LText := EncodeBehaviorBundleText(LBundle);
  Check(DecodeBehaviorBundleText(LText, LDecoded, LErr) and (LErr = ''),
    'F4d: Muted-bridge + operator-lock bundle round-trips through text codec');
  LResSer := SolveNegotiatedGraphs(LVars, LDecoded.Bridges, LDecoded.Behaviors, LCtx, DefaultNegotiationOptions(2026));
  Check(LResSer.Status = nsProvenContradiction,
    'F4d: Deserialized muted-bridge bundle still enforces hard operator lock contradiction');
  LVars[2].Pinned := False;
  LVars[2].PinnedCandidateKey := '';
  LResSer := SolveNegotiatedGraphs(LVars, LDecoded.Bridges, LDecoded.Behaviors, LCtx, DefaultNegotiationOptions(2026));
  Check((LResSer.Status = nsSolved) and FindNegotiatedChoice(LResSer, 'kick_entry', LChoice) and (LChoice = 'late'),
    'F4d: Deserialized muted-bridge bundle still enforces wait lock cleanly when unlocked');
end;

procedure TestFinding6ThreeGraphMixedAlternativeProof;
var
  LVars, LHarmVars: TGraphVariableSnapshots;
  LBridges, LHarmBridges: TMusicalBridgeSpecs;
  LBehs, LBehsStrong, LBehsMuted, LHarmBehs: TMusicalBehaviorSpecList;
  LPhrBeh, LBassBeh, LKitBeh, LHarmRebound: TMusicalBehaviorSpec;
  LBundle, LDecoded: TMusicalBehaviorBundle;
  LCtx: TBehaviorEvalContext;
  LRes, LResSeed, LResReopen: TNegotiationResult;
  T: TVariableDecisionTrace;
  CP, CB, CK, LText, LErr: String;
  S, LTieA, LTieB: Integer;
  LAllMatch: Boolean;
begin
  WriteLn('=== Test 5 (Finding 6): 3-Graph Bounded Proof (Mixed Alternative, Strength/Mute/Rebind, Seed Sweep) ===');
  LCtx := Default(TBehaviorEvalContext);
  LCtx.SectionName := 'theme_a';
  LCtx.BarIndex := 6;
  LCtx.PhraseIndex := 3;

  { Three purpose-driven graphs: Phrase <-> Bass <-> Percussion.
    Local favorites (open_ending, pickup_lead, crash_on_one) are individually pairwise compatible
    on their first edge, yet FAIL ONLY IN 3-WAY COMBINATION:
      Bridge 1 (Phrase<->Bass): forbids (open_ending, rest_pickup)
      Bridge 2 (Bass<->Kit):    forbids (pickup_lead, crash_on_one)
      Bridge 3 (Phrase<->Kit):  forbids (open_ending, soft_fill)
    So choosing Phrase=open_ending forces Bass=pickup_lead, which forces Kit=soft_fill,
    which contradicts Bridge 3! WFC must backtrack and recover the mixed legal alternative
    (tight_ending, rest_pickup, crash_on_one) or (tight_ending, pickup_lead, soft_fill). }
  SetLength(LVars, 3);
  LVars[0] := MakeVariableSnapshot('phrase_end', mgpPhrase, mepEndingOptions, 'lead',
    [MakeCandidateSpec('open_ending', 6000), MakeCandidateSpec('tight_ending', 5000)]);
  LVars[1] := MakeVariableSnapshot('bass_pickup', mgpBass, mepPickupOptions, 'bass',
    [MakeCandidateSpec('pickup_lead', 5500), MakeCandidateSpec('rest_pickup', 5000)]);
  LVars[2] := MakeVariableSnapshot('kit_entrance', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('crash_on_one', 5800), MakeCandidateSpec('soft_fill', 5000)]);

  SetLength(LBridges, 3);
  LBridges[0] := MakeBridgeSpec('br_pb', 'Phrase <-> Bass',
    mgpPhrase, mepEndingOptions, 'lead', mgpBass, mepPickupOptions, 'bass');
  AddBridgePairRule(LBridges[0], 'rule_pb_open_needs_pickup', 'open_ending', 'rest_pickup', False,
    'Open phrase ending expects a bass pickup rather than rest_pickup', roMeasuredSource);

  LBridges[1] := MakeBridgeSpec('br_bk', 'Bass <-> Kit',
    mgpBass, mepPickupOptions, 'bass', mgpPercussion, mepEntryOptions, 'kick');
  AddBridgePairRule(LBridges[1], 'rule_bk_pickup_no_crash', 'pickup_lead', 'crash_on_one', False,
    'Bass pickup clashes with immediate crash_on_one', roMeasuredSource);

  LBridges[2] := MakeBridgeSpec('br_pk3', 'Phrase <-> Kit',
    mgpPhrase, mepEndingOptions, 'lead', mgpPercussion, mepEntryOptions, 'kick');
  AddBridgePairRule(LBridges[2], 'rule_pk_open_no_soft', 'open_ending', 'soft_fill', False,
    'Open phrase ending needs full crash_on_one rather than soft_fill', roMeasuredSource);

  LPhrBeh := BehaviorAtom('beh_p_open', 'Source favors open ending',
    mgpPhrase, mepEndingOptions, 'lead', 'open_ending', 2500, 'obs_p3_open', roMeasuredSource, 'src:b6', 'br_pb');
  LBassBeh := BehaviorAtom('beh_b_rest', 'Source bass rests for crash',
    mgpBass, mepPickupOptions, 'bass', 'rest_pickup', 1200, 'obs_b6_rest', roMeasuredSource, 'src:b6', 'br_bk',
    True, mgpPercussion, mepEntryOptions, 'kick', 'crash_on_one');
  LKitBeh := BehaviorAtom('beh_k_crash', 'Source favors crash_on_one',
    mgpPercussion, mepEntryOptions, 'kick', 'crash_on_one', 900, 'obs_k7_crash', roMeasuredSource, 'src:b7', 'br_pk3');

  SetLength(LBehs, 3);
  LBehs[0] := LPhrBeh;
  LBehs[1] := LBassBeh;
  LBehs[2] := LKitBeh;

  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LRes.Status = nsSolved, 'F6: 3-graph combination solves via WFC recovery');
  Check(LRes.JointTGraphSolves > 0, 'F6: Real multi-cell TGraph exercised during 3-graph negotiation');
  Check(FindNegotiatedChoice(LRes, 'phrase_end', CP) and (CP = 'tight_ending') and
        FindNegotiatedChoice(LRes, 'bass_pickup', CB) and (CB = 'rest_pickup') and
        FindNegotiatedChoice(LRes, 'kit_entrance', CK) and (CK = 'crash_on_one'),
    Format('F6: WFC recovers supported mixed alternative (got %s / %s / %s)', [CP, CB, CK]));
  Check(FindNegotiatedTrace(LRes, 'phrase_end', T) and (Length(T.RejectedAlternatives) >= 1) and
        (T.RejectedAlternatives[0] = 'open_ending') and (Length(T.RetryReasons) >= 1),
    'F6: Decision trace records rejected local favorite open_ending and exact retry reason');

  { 32-seed sweep: clear winner survives every seed }
  LAllMatch := True;
  for S := 1 to 32 do
  begin
    LResSeed := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(Cardinal(S * 97)));
    if (LResSeed.Status <> nsSolved) or
       (not FindNegotiatedChoice(LResSeed, 'phrase_end', CP)) or (CP <> 'tight_ending') or
       (not FindNegotiatedChoice(LResSeed, 'bass_pickup', CB)) or (CB <> 'rest_pickup') or
       (not FindNegotiatedChoice(LResSeed, 'kit_entrance', CK)) or (CK <> 'crash_on_one') then
    begin
      LAllMatch := False;
      Break;
    end;
  end;
  Check(LAllMatch, 'F6: Clear 3-graph winner survives all 32 seeds identically');

  { Strength mutation + Mute + Rebind + Serialize/Reopen/Replay }
  SetLength(LBehsStrong, 3);
  LBehsStrong[0] := LPhrBeh;
  LBehsStrong[1] := BehaviorWithStrength('beh_b_rest_muted', LBassBeh, 0);
  LBehsStrong[2] := BehaviorMuted('beh_k_crash_muted', LKitBeh, False);
  SetLength(LBehsMuted, 3);
  LBehsMuted[0] := LPhrBeh;
  LBehsMuted[1] := BehaviorMuted('beh_b_muted', LBassBeh, False);
  LBehsMuted[2] := BehaviorMuted('beh_k_muted', LKitBeh, False);
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehsMuted, LCtx, DefaultNegotiationOptions(2026));
  Check((LRes.Status = nsSolved) and FindNegotiatedChoice(LRes, 'phrase_end', CP) and (CP = 'tight_ending'),
    'F6: Muting soft behaviors preserves hard 3-graph bridge legality');

  { Rebind Bass behavior to compatible mgpHarmony space_input role and round-trip bundle }
  LHarmRebound := RebindBehaviorTarget(LBassBeh, mgpBass, mgpHarmony, mepSpaceInput, 'harmony', LErr);
  Check(LErr = '', 'F6: Rebinding bass behavior to compatible mgpHarmony.mepSpaceInput succeeds (' + LErr + ')');
  SetLength(LHarmVars, 2);
  LHarmVars[0] := MakeVariableSnapshot('harm_space', mgpHarmony, mepSpaceInput, 'harmony',
    [MakeCandidateSpec('pickup_lead', 5000), MakeCandidateSpec('rest_pickup', 5000)]);
  LHarmVars[1] := MakeVariableSnapshot('kit_entrance', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('crash_on_one', 5000)], True, 'crash_on_one');
  SetLength(LHarmBridges, 1);
  LHarmBridges[0] := MakeBridgeSpec('br_bk', 'Harmony <-> Kit',
    mgpHarmony, mepSpaceInput, 'harmony', mgpPercussion, mepEntryOptions, 'kick');
  SetLength(LHarmBehs, 1);
  LHarmBehs[0] := LHarmRebound;

  LBundle := Default(TMusicalBehaviorBundle);
  LBundle.Version := MusicalBehaviorFormatVersion;
  LBundle.BundleId := 'f6-rebound-3graph';
  LBundle.Bridges := LHarmBridges;
  LBundle.Behaviors := LHarmBehs;
  LText := EncodeBehaviorBundleText(LBundle);
  Check(DecodeBehaviorBundleText(LText, LDecoded, LErr) and (LErr = ''),
    'F6: Rebound bundle serializes and reopens cleanly');
  LResReopen := SolveNegotiatedGraphs(LHarmVars, LDecoded.Bridges, LDecoded.Behaviors, LCtx, DefaultNegotiationOptions(2026));
  Check((LResReopen.Status = nsSolved) and FindNegotiatedChoice(LResReopen, 'harm_space', CB) and (CB = 'rest_pickup'),
    'F6: Reopened rebound bundle drives mgpHarmony cleanly');

  { Genuine exact tie varies across seeds }
  SetLength(LVars, 1);
  LVars[0] := MakeVariableSnapshot('tie_var', mgpPercussion, mepEntryOptions, 'kick',
    [MakeCandidateSpec('opt_a', 5000), MakeCandidateSpec('opt_b', 5000)]);
  LTieA := 0; LTieB := 0;
  for S := 1 to 32 do
  begin
    LResSeed := SolveNegotiatedGraphs(LVars, nil, nil, LCtx, DefaultNegotiationOptions(Cardinal(S * 131)));
    if FindNegotiatedChoice(LResSeed, 'tie_var', CK) then
    begin
      if CK = 'opt_a' then Inc(LTieA) else if CK = 'opt_b' then Inc(LTieB);
    end;
  end;
  Check((LTieA > 0) and (LTieB > 0),
    Format('F6: Genuine exact tie varies cleanly across seeds (a=%d, b=%d)', [LTieA, LTieB]));
end;

procedure TestFinding6JointTGraphWitnessAndScale;
var
  LVars: TGraphVariableSnapshots;
  LBridges: TMusicalBridgeSpecs;
  LBehs: TMusicalBehaviorSpecList;
  LCtx: TBehaviorEvalContext;
  LRes, LResBud, LResImp: TNegotiationResult;
  I: Integer;
  LVal: String;
  LAllWitnessMatch, LAllUsedTG: Boolean;
  LOpts: TNegotiationOptions;
begin
  { 10-variable connected chain (> 8 variables): locally attractive 'a' on v0
    clashes with v9 pinned to 'b' across 9 adjacent bridges; real multi-cell
    TGraph must participate, recover 'b' across all 10 variables, and retain
    the connected witness matching every decision. }
  SetLength(LVars, 10);
  for I := 0 to 9 do
  begin
    if I = 9 then
      LVars[I] := MakeVariableSnapshot('v' + IntToStr(I), mgpPercussion, mepEntryOptions, 'r' + IntToStr(I),
        [MakeCandidateSpec('a', 5000), MakeCandidateSpec('b', 5000)], True, 'b')
    else
      LVars[I] := MakeVariableSnapshot('v' + IntToStr(I), mgpPercussion, mepEntryOptions, 'r' + IntToStr(I),
        [MakeCandidateSpec('a', 5000), MakeCandidateSpec('b', 5000)]);
  end;

  SetLength(LBridges, 9);
  for I := 0 to 8 do
  begin
    LBridges[I] := MakeBridgeSpec('br_chain_' + IntToStr(I), 'Chain link ' + IntToStr(I),
      mgpPercussion, mepEntryOptions, 'r' + IntToStr(I),
      mgpPercussion, mepEntryOptions, 'r' + IntToStr(I + 1));
    AddBridgePairRule(LBridges[I], 'rule_chain_ab_' + IntToStr(I), 'a', 'b', False,
      'Chain parity forbids a->b', roMeasuredSource);
    AddBridgePairRule(LBridges[I], 'rule_chain_ba_' + IntToStr(I), 'b', 'a', False,
      'Chain parity forbids b->a', roMeasuredSource);
  end;

  SetLength(LBehs, 1);
  LBehs[0] := BehaviorAtom('beh_v0_a', 'Local preference favors a on v0',
    mgpPercussion, mepEntryOptions, 'r0', 'a', 2400, 'obs_v0_a', roMeasuredSource, 'src:c0', 'br_chain_0');

  LCtx := Default(TBehaviorEvalContext);
  LCtx.BarIndex := 0;
  LRes := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LRes.Status = nsSolved, 'F6-6th: 10-variable connected chain (>8 vars) solves cleanly');
  Check(LRes.JointTGraphSolves > 0, 'F6-6th: 10-variable chain exercises real multi-cell TGraph');
  Check(Length(LRes.JointTGraphWitness) = 10,
    Format('F6-6th: JointTGraphWitness retains all 10 connected variable assignments (got %d)',
      [Length(LRes.JointTGraphWitness)]));
  LAllWitnessMatch := (Length(LRes.JointTGraphWitness) = 10);
  LAllUsedTG := (Length(LRes.Decisions) = 10);
  for I := 0 to 9 do
  begin
    if (not FindNegotiatedChoice(LRes, 'v' + IntToStr(I), LVal)) or (LVal <> 'b') or
       (I > High(LRes.JointTGraphWitness)) or (LRes.JointTGraphWitness[I] <> ('v' + IntToStr(I) + '=b')) then
      LAllWitnessMatch := False;
    if (I > High(LRes.Decisions)) or (not LRes.Decisions[I].UsedJointTGraph) then
      LAllUsedTG := False;
  end;
  Check(LAllWitnessMatch, 'F6-6th: Retained JointTGraphWitness agrees 1:1 with all 10 negotiated decisions');
  Check(LAllUsedTG, 'F6-6th: UsedJointTGraph recorded true for all 10 variables (>8 ceiling)');

  { Separate search-limit exhaustion from proven contradiction }
  LOpts := DefaultNegotiationOptions(2026, 2);
  LResBud := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, LOpts);
  Check(LResBud.Status = nsBudgetExhausted,
    'F6-6th: Tight search budget on 10-var chain reports nsBudgetExhausted (not nsProvenContradiction)');

  LVars[0].Pinned := True;
  LVars[0].PinnedCandidateKey := 'a';
  LResImp := SolveNegotiatedGraphs(LVars, LBridges, LBehs, LCtx, DefaultNegotiationOptions(2026));
  Check(LResImp.Status = nsProvenContradiction,
    'F6-6th: Opposing pins on 10-var chain report nsProvenContradiction separately from budget limit');
end;

begin
  TestTwoEntranceKickFixture;
  TestBacktrackingAndBudgetDistinction;
  TestAllSevenInvariants;
  TestFinding4WiringAndOperatorLocks;
  TestFinding6ThreeGraphMixedAlternativeProof;
  TestFinding6JointTGraphWitnessAndScale;
  WriteLn(Format('Stage R2 Composable Behaviors Summary: %d passed, %d failed', [GPassed, GFailed]));
  {$IFDEF PAS2JS}
  if GFailed > 0 then
    raise Exception.Create(Format('Composable behaviors failed: %d', [GFailed]));
  {$ELSE}
  if GFailed > 0 then ExitCode := 1;
  {$ENDIF}
end.
