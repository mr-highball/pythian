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
unit pythian.wfc.phrase;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production;

type
  TPhraseRoleKind = (
    prMotifA,
    prMotifAVar,
    prMotifB,
    prCallResponse,
    prArpCounter,
    prBreath,
    prSoloFlurry,
    prRiffUnison,
    prBluesVocal,
    prLearnedMotif,
    prLearnedVar,
    prNativeFollow
  );

  TPhraseContourDensity = (
    pcdTacet,
    pcdSparseSing,
    pcdLyricalHook,
    pcdDrivingPeak
  );

  TPhraseRegisterArc = (
    praLow,
    praMid,
    praClimb,
    praClimax,
    praSettle
  );

  TPhraseCadenceKind = (
    pcadAnchor,
    pcadMove,
    pcadLift,
    pcadTurnaround
  );

  TPhrasePin = record
    PhraseIndex: Integer;
    RoleToken: String;    // '' = unconstrained
    DensityToken: String; // '' = unconstrained
  end;
  TPhrasePins = array of TPhrasePin;

  TPhraseGraphOptions = record
    BarCount: Integer;
    Seed: Cardinal;
    AcousticProfile: TAcousticProfile;
    ProductionPlan: TProductionPlan;
    LearnedMotifs: TLearnedMotifBank;
    Pins: TPhrasePins;
    { Optional dedicated Vocal Track call-and-response coupling }
    HasVocalTrack: Boolean;
    VocalMotifCount: Integer;
  end;

  TPhraseCellPlan = record
    PhraseIndex: Integer;
    StartBar: Integer;
    EndBar: Integer;
    Role: TPhraseRoleKind;
    RoleToken: String;
    Density: TPhraseContourDensity;
    DensityToken: String;
    MotifSlot: Integer;          // -1 = none/breath, 0..11 = WFC-selected mined motif index
    RegisterArc: TPhraseRegisterArc;
    RegisterToken: String;
    Cadence: TPhraseCadenceKind;
    CadenceToken: String;
    RegisterShift: Integer; // -12..+12 semitone suggestion (-3, 0, +4, +7/+12)
    BreathPct: Integer;     // 0..100 target breathing rest share
    Pinned: Boolean;
    { Dedicated Vocal Track phrase plan (active when VocalMode = vmSplit) }
    VocalActive: Boolean;
    VocalBreathBar: Boolean;
    VocalMotifSlot: Integer;
    VocalSectionRole: String;
  end;
  TPhraseCellPlans = array of TPhraseCellPlan;

  TPhrasePlan = record
    Enabled: Boolean;
    Solved: Boolean;
    PhraseCount: Integer;
    BarCount: Integer;
    Seed: Cardinal;
    GraphShape: String;
    RoleSummary: String;
    DensitySummary: String;
    LearnedFromCorpus: Boolean;
    MinedMotifCount: Integer;
    DonorSummary: String;
    LearnedSummary: String;
    Phrases: TPhraseCellPlans;
  end;

function DefaultPhraseGraphOptions(const ABarCount: Integer; const ASeed: Cardinal;
  const AProfile: TAcousticProfile;
  const AProductionPlan: TProductionPlan): TPhraseGraphOptions;
function PhraseRoleTokenName(const ARole: TPhraseRoleKind): String;
function PhraseDensityTokenName(const ADensity: TPhraseContourDensity): String;
function PhraseRegisterTokenName(const AReg: TPhraseRegisterArc): String;
function PhraseCadenceTokenName(const ACad: TPhraseCadenceKind): String;
function ParsePhraseRoleToken(const AToken: String; out ARole: TPhraseRoleKind): Boolean;
function ParsePhraseDensityToken(const AToken: String; out ADensity: TPhraseContourDensity): Boolean;
function ParsePhraseRegisterToken(const AToken: String; out AReg: TPhraseRegisterArc): Boolean;
function ParsePhraseCadenceToken(const AToken: String; out ACad: TPhraseCadenceKind): Boolean;

{ Solves Graph 3 — a genuine 2-pass multi-graph WFC lattice of shape
  PhraseCount x 1 (each cell = 2 musical bars, linked directly to Graph 2's
  BarCount x 1 production arcs & textures and Graph 1's harmony):
    Pass 0 ('phrase_role'):     phr_motif_a, phr_motif_a_var, phr_motif_b,
                                phr_call_resp, phr_arp_counter, phr_breath
    Pass 1 ('contour_density'): cd_tacet, cd_sparse_sing, cd_lyrical_hook,
                                cd_driving_peak
  Deterministic, pure Pascal, zero ML. }
function SolvePhrasePlan(const AOptions: TPhraseGraphOptions): TPhrasePlan;
function CopyPhrasePlan(const APlan: TPhrasePlan): TPhrasePlan;

implementation

uses
  Math,
  wfc_lattice;

const
  CBarCtxTokens: array[0..4] of String = (
    'ctx_groove', 'ctx_peak', 'ctx_drop', 'ctx_intro', 'ctx_fill_big'
  );
  CRoleTokens: array[0..11] of String = (
    'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b',
    'phr_call_resp', 'phr_arp_counter', 'phr_breath',
    'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal',
    'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'
  );
  CDensityTokens: array[0..3] of String = (
    'cd_tacet', 'cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'
  );
  CRegisterTokens: array[0..4] of String = (
    'reg_low', 'reg_mid', 'reg_climb', 'reg_climax', 'reg_settle'
  );
  CCadenceTokens: array[0..3] of String = (
    'cad_anchor', 'cad_move', 'cad_lift', 'cad_turnaround'
  );

function Mul32Wrap(const A, B: Cardinal): Cardinal; inline;
{$IFDEF PAS2JS}
var
  ALo, AHi, BLo, BHi, LLow, LMid: Double;
begin
  ALo := A and $FFFF;
  AHi := (A shr 16) and $FFFF;
  BLo := B and $FFFF;
  BHi := (B shr 16) and $FFFF;
  LLow := ALo * BLo;
  LMid := (ALo * BHi) + (AHi * BLo);
  LLow := LLow + (LMid - Trunc(LMid / 65536.0) * 65536.0) * 65536.0;
  Result := Cardinal(Trunc(LLow - Trunc(LLow / 4294967296.0) * 4294967296.0));
end;
{$ELSE}
begin
  Result := Cardinal((QWord(A) * QWord(B)) and $FFFFFFFF);
end;
{$ENDIF}

function DefaultPhraseGraphOptions(const ABarCount: Integer; const ASeed: Cardinal;
  const AProfile: TAcousticProfile;
  const AProductionPlan: TProductionPlan): TPhraseGraphOptions;
begin
  Result := Default(TPhraseGraphOptions);
  Result.BarCount := Max(1, ABarCount);
  Result.Seed := ASeed;
  Result.AcousticProfile := AProfile;
  Result.ProductionPlan := CopyProductionPlan(AProductionPlan);
  Result.LearnedMotifs := DefaultLearnedMotifBank;
  Result.Pins := nil;
  Result.HasVocalTrack := False;
  Result.VocalMotifCount := 0;
end;

function PhraseRoleTokenName(const ARole: TPhraseRoleKind): String;
begin
  case ARole of
    prMotifA:       Result := 'phr_motif_a';
    prMotifAVar:    Result := 'phr_motif_a_var';
    prMotifB:       Result := 'phr_motif_b';
    prCallResponse: Result := 'phr_call_resp';
    prArpCounter:   Result := 'phr_arp_counter';
    prSoloFlurry:   Result := 'phr_solo_flurry';
    prRiffUnison:   Result := 'phr_riff_unison';
    prBluesVocal:   Result := 'phr_blues_vocal';
    prLearnedMotif: Result := 'phr_learned_motif';
    prLearnedVar:   Result := 'phr_learned_var';
    prNativeFollow: Result := 'phr_native_follow';
  else
    Result := 'phr_breath';
  end;
end;

function PhraseDensityTokenName(const ADensity: TPhraseContourDensity): String;
begin
  case ADensity of
    pcdTacet:       Result := 'cd_tacet';
    pcdSparseSing:  Result := 'cd_sparse_sing';
    pcdLyricalHook: Result := 'cd_lyrical_hook';
  else
    Result := 'cd_driving_peak';
  end;
end;

function PhraseRegisterTokenName(const AReg: TPhraseRegisterArc): String;
begin
  case AReg of
    praLow:    Result := 'reg_low';
    praMid:    Result := 'reg_mid';
    praClimb:  Result := 'reg_climb';
    praClimax: Result := 'reg_climax';
  else
    Result := 'reg_settle';
  end;
end;

function PhraseCadenceTokenName(const ACad: TPhraseCadenceKind): String;
begin
  case ACad of
    pcadAnchor:     Result := 'cad_anchor';
    pcadMove:       Result := 'cad_move';
    pcadLift:       Result := 'cad_lift';
  else
    Result := 'cad_turnaround';
  end;
end;

function ParsePhraseRoleToken(const AToken: String; out ARole: TPhraseRoleKind): Boolean;
begin
  Result := True;
  if AToken = 'phr_motif_a' then ARole := prMotifA
  else if AToken = 'phr_motif_a_var' then ARole := prMotifAVar
  else if AToken = 'phr_motif_b' then ARole := prMotifB
  else if AToken = 'phr_call_resp' then ARole := prCallResponse
  else if AToken = 'phr_arp_counter' then ARole := prArpCounter
  else if AToken = 'phr_breath' then ARole := prBreath
  else if AToken = 'phr_solo_flurry' then ARole := prSoloFlurry
  else if AToken = 'phr_riff_unison' then ARole := prRiffUnison
  else if AToken = 'phr_blues_vocal' then ARole := prBluesVocal
  else if AToken = 'phr_learned_motif' then ARole := prLearnedMotif
  else if AToken = 'phr_learned_var' then ARole := prLearnedVar
  else if AToken = 'phr_native_follow' then ARole := prNativeFollow
  else
  begin
    ARole := prMotifA;
    Result := False;
  end;
end;

function ParsePhraseDensityToken(const AToken: String; out ADensity: TPhraseContourDensity): Boolean;
begin
  Result := True;
  if AToken = 'cd_tacet' then ADensity := pcdTacet
  else if AToken = 'cd_sparse_sing' then ADensity := pcdSparseSing
  else if AToken = 'cd_lyrical_hook' then ADensity := pcdLyricalHook
  else if AToken = 'cd_driving_peak' then ADensity := pcdDrivingPeak
  else
  begin
    ADensity := pcdLyricalHook;
    Result := False;
  end;
end;

function ParsePhraseRegisterToken(const AToken: String; out AReg: TPhraseRegisterArc): Boolean;
begin
  Result := True;
  if AToken = 'reg_low' then AReg := praLow
  else if AToken = 'reg_mid' then AReg := praMid
  else if AToken = 'reg_climb' then AReg := praClimb
  else if AToken = 'reg_climax' then AReg := praClimax
  else if AToken = 'reg_settle' then AReg := praSettle
  else
  begin
    AReg := praMid;
    Result := False;
  end;
end;

function ParsePhraseCadenceToken(const AToken: String; out ACad: TPhraseCadenceKind): Boolean;
begin
  Result := True;
  if AToken = 'cad_anchor' then ACad := pcadAnchor
  else if AToken = 'cad_move' then ACad := pcadMove
  else if AToken = 'cad_lift' then ACad := pcadLift
  else if AToken = 'cad_turnaround' then ACad := pcadTurnaround
  else
  begin
    ACad := pcadAnchor;
    Result := False;
  end;
end;

function CopyPhrasePlan(const APlan: TPhrasePlan): TPhrasePlan;
begin
  Result := APlan;
  Result.Phrases := Copy(APlan.Phrases);
end;

procedure PopulatePhraseCell(var ACell: TPhraseCellPlan;
  const APhraseIdx, AStartBar, AEndBar: Integer;
  const ARoleTok, ADensTok: String; const APinned: Boolean;
  const AMotifTok: String = 'm_none';
  const ARegTok: String = 'reg_mid';
  const ACadTok: String = 'cad_anchor');
var
  LRole: TPhraseRoleKind;
  LDens: TPhraseContourDensity;
  LReg: TPhraseRegisterArc;
  LCad: TPhraseCadenceKind;
  LSlot: Integer;
begin
  ACell := Default(TPhraseCellPlan);
  ACell.PhraseIndex := APhraseIdx;
  ACell.StartBar := AStartBar;
  ACell.EndBar := AEndBar;
  ACell.Pinned := APinned;
  if not ParsePhraseRoleToken(ARoleTok, LRole) then LRole := prMotifA;
  if not ParsePhraseDensityToken(ADensTok, LDens) then LDens := pcdLyricalHook;
  if not ParsePhraseRegisterToken(ARegTok, LReg) then LReg := praMid;
  if not ParsePhraseCadenceToken(ACadTok, LCad) then LCad := pcadAnchor;
  ACell.Role := LRole;
  ACell.RoleToken := PhraseRoleTokenName(LRole);
  ACell.Density := LDens;
  ACell.DensityToken := PhraseDensityTokenName(LDens);
  ACell.RegisterArc := LReg;
  ACell.RegisterToken := PhraseRegisterTokenName(LReg);
  ACell.Cadence := LCad;
  ACell.CadenceToken := PhraseCadenceTokenName(LCad);
  LSlot := -1;
  if (Copy(AMotifTok, 1, 2) = 'm_') and (AMotifTok <> 'm_none') then
    LSlot := StrToIntDef(Copy(AMotifTok, 3, Length(AMotifTok)), -1);
  ACell.MotifSlot := LSlot;

  case LReg of
    praLow:    ACell.RegisterShift := -3;
    praMid:    ACell.RegisterShift := 0;
    praClimb:  ACell.RegisterShift := 4;
    praClimax: ACell.RegisterShift := 7;
  else
    ACell.RegisterShift := 0;
  end;
  if (LReg = praMid) and (LRole in [prMotifB, prSoloFlurry]) then
    ACell.RegisterShift := 2;

  case LDens of
    pcdTacet:       ACell.BreathPct := 90;
    pcdSparseSing:  ACell.BreathPct := 55;
    pcdLyricalHook: ACell.BreathPct := 32;
  else
    ACell.BreathPct := 16;
  end;
end;

function SolvePhrasePlan(const AOptions: TPhraseGraphOptions): TPhrasePlan;
var
  LPhraseCount, LBarCount, LCtxBarCount, P, B, B0, B1, LAttempt, I: Integer;
  LGraph: TGraph;
  LSolveOpts: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LTrySeed: TGraphSeed;
  LLayouts: TWfcLatticeLayouts;
  LCellW: TGraphValueWeights;
  LSolved, LHasDrop, LHasPeak, LHasIntro, LHasArp, LHasGuitar, LHasFillBig, LPinHit: Boolean;
  LHasAnyArpDrive, LIsRock, LIsSpaciousBlues, LIsAcoustic, LHasLearnedMotifs: Boolean;
  LWA, LWAVar, LWB, LWCall, LWArp, LWBreath, LWSolo, LWRiff, LWBluesVocal: Integer;
  LWLearned, LWLearnedVar, LWNative: Integer;
  LWTacet, LWSparse, LWLyric, LWDrive: Integer;
  LRoleTok, LDensTok, LMotifTok, LRegTok, LCadTok, LPrevTok, LUniqueDens, LBarCtxTok: String;
  LAllRoles, LAllDens, LAllBarCtx, LAllMotifs, LActiveMotifs, LAllRegs, LAllCads, LOtherMotifs: TGraphValues;
  LMotifCount, M, M2, LMIdx, LMW: Integer;
  LPinRole, LPinDens: array of String;
  LIsPinned: array of Boolean;
  LRoleTmp: TPhraseRoleKind;
  LDensTmp: TPhraseContourDensity;

  function MakeGV(const AItems: array of String): TGraphValues;
  var
    K: Integer;
  begin
    Result := nil;
    SetLength(Result, Length(AItems));
    for K := 0 to High(AItems) do Result[K] := AItems[K];
  end;

  procedure AddRulePair(const AFrom: String; const AWeight: Integer;
    const ANextAllowed: array of String; const APrevAllowed: array of String;
    const AForbidDrop: Boolean = False; const AForbidFillBig: Boolean = False);
  var
    LRG: TGraphRuleGroup;
  begin
    LRG := LGraph.AddValue(AFrom, Max(1, AWeight))
      .NewRule([gdWest], MakeGV(ANextAllowed))
      .NewRule([gdEast], MakeGV(APrevAllowed));
    if AForbidDrop then
      LRG.RequireMappedFromPass('bar_context',
        MakeGraphPassCountQuery(MakeGraphPassCellQuery(['ctx_drop']), 0, 0));
    if AForbidFillBig then
      LRG.RequireMappedFromPass('bar_context',
        MakeGraphPassCountQuery(MakeGraphPassCellQuery(['ctx_fill_big']), 0, 0));
  end;

  procedure AddDensValue(const AName: String; const AWeight: Integer;
    const AReqRoles: array of String; const ANeighbors: array of String;
    const AForbidDrop: Boolean = False; const AForbidFillBig: Boolean = False);
  var
    LRG: TGraphRuleGroup;
  begin
    LRG := LGraph.AddValue(AName, Max(1, AWeight))
      .RequireFromPassAt('phrase_role', MakeGraphOffset(0, 0, 0), MakeGV(AReqRoles))
      .NewRule([gdWest], MakeGV(ANeighbors))
      .NewRule([gdEast], MakeGV(ANeighbors));
    if AForbidDrop then
      LRG.RequireMappedFromPass('bar_context',
        MakeGraphPassCountQuery(MakeGraphPassCellQuery(['ctx_drop']), 0, 0));
    if AForbidFillBig then
      LRG.RequireMappedFromPass('bar_context',
        MakeGraphPassCountQuery(MakeGraphPassCellQuery(['ctx_fill_big']), 0, 0));
  end;

  function BarContextTokenForBar(const ABarIndex: Integer): String;
  var
    LB: Integer;
    LBar: TProductionBarPlan;
  begin
    Result := 'ctx_groove';
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    LB := Max(0, Min(High(AOptions.ProductionPlan.Bars), ABarIndex));
    LBar := AOptions.ProductionPlan.Bars[LB];
    if LBar.Arc = pakDrop then Result := 'ctx_drop'
    else if LBar.DrumPhrase = dprFillBig then Result := 'ctx_fill_big'
    else if LBar.Arc = pakPeak then Result := 'ctx_peak'
    else if LBar.Arc = pakIntro then Result := 'ctx_intro'
    else Result := 'ctx_groove';
  end;

  function PhraseHasArc(const APhrase: Integer; const AArc: TProductionArcKind): Boolean;
  var
    LB: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    for LB := APhrase * 2 to Min(High(AOptions.ProductionPlan.Bars), APhrase * 2 + 1) do
      if AOptions.ProductionPlan.Bars[LB].Arc = AArc then Exit(True);
  end;

  function PhraseHasFillBig(const APhrase: Integer): Boolean;
  var
    LB: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    for LB := APhrase * 2 to Min(High(AOptions.ProductionPlan.Bars), APhrase * 2 + 1) do
      if AOptions.ProductionPlan.Bars[LB].DrumPhrase = dprFillBig then Exit(True);
  end;

  function PhraseHasArpTexture(const APhrase: Integer): Boolean;
  var
    LB: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    for LB := APhrase * 2 to Min(High(AOptions.ProductionPlan.Bars), APhrase * 2 + 1) do
      if AOptions.ProductionPlan.Bars[LB].ArpStyle in [pasSixteenthUp, pasSixteenthUpDown] then
        Exit(True);
  end;

  function PhraseHasGuitarTexture(const APhrase: Integer): Boolean;
  var
    LB: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    for LB := APhrase * 2 to Min(High(AOptions.ProductionPlan.Bars), APhrase * 2 + 1) do
      if AOptions.ProductionPlan.Bars[LB].GuitarStyle in [pgsPowerRiff, pgsPalmChug, pgsHalfTimeHeavy, pgsBluesComp, pgsTripletRiff, pgsOffbeatChop, pgsGallopChug] then
        Exit(True);
  end;

begin
  Result := Default(TPhrasePlan);
  LBarCount := Max(1, AOptions.BarCount);
  LPhraseCount := Max(1, (LBarCount + 1) div 2);
  LCtxBarCount := LPhraseCount * 2;
  Result.Enabled := True;
  Result.BarCount := LBarCount;
  Result.PhraseCount := LPhraseCount;
  Result.Seed := AOptions.Seed xor Cardinal($5B8C2F17);
  Result.GraphShape := Format('%dx1 (6-pass linked WFC: bar_ctx[%d@1] -> phrase_role[%d@2] -> contour_density[%d@2] -> motif_slot[%d@2] -> register_arc[%d@2] -> harmonic_cadence[%d@2])',
    [LPhraseCount, LCtxBarCount, LPhraseCount, LPhraseCount, LPhraseCount, LPhraseCount, LPhraseCount]);

  SetLength(LPinRole, LPhraseCount);
  SetLength(LPinDens, LPhraseCount);
  SetLength(LIsPinned, LPhraseCount);
  for P := 0 to LPhraseCount - 1 do
  begin
    LPinRole[P] := '';
    LPinDens[P] := '';
    LIsPinned[P] := False;
  end;
  for I := 0 to High(AOptions.Pins) do
  begin
    P := AOptions.Pins[I].PhraseIndex;
    if (P < 0) or (P >= LPhraseCount) then Continue;
    if (AOptions.Pins[I].RoleToken <> '') and ParsePhraseRoleToken(AOptions.Pins[I].RoleToken, LRoleTmp) then
    begin
      LPinRole[P] := PhraseRoleTokenName(LRoleTmp);
      LIsPinned[P] := True;
    end;
    if (AOptions.Pins[I].DensityToken <> '') and ParsePhraseDensityToken(AOptions.Pins[I].DensityToken, LDensTmp) then
    begin
      LPinDens[P] := PhraseDensityTokenName(LDensTmp);
      LIsPinned[P] := True;
    end;
  end;

  LIsAcoustic := AOptions.AcousticProfile.Valid and
    (AOptions.AcousticProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]);
  LIsRock := AOptions.AcousticProfile.Valid and
    (AOptions.AcousticProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and
    (AOptions.AcousticProfile.Grit01 < 0.40) and
    (AOptions.AcousticProfile.SpaceTail01 >= 0.50) and
    (AOptions.AcousticProfile.SubBeatDrive01 < 0.25) and
    (AOptions.AcousticProfile.Punch01 < 0.42);
  LHasAnyArpDrive := AOptions.AcousticProfile.Valid and (not LIsRock) and (not LIsAcoustic) and
    ((AOptions.AcousticProfile.SubBeatDrive01 >= 0.45) or (AOptions.AcousticProfile.PulseSubdivision >= 4));
  LHasLearnedMotifs := AOptions.LearnedMotifs.Valid and (Length(AOptions.LearnedMotifs.Motifs) > 0);

  Result.LearnedFromCorpus := LHasLearnedMotifs;
  if LHasLearnedMotifs then
  begin
    Result.MinedMotifCount := Length(AOptions.LearnedMotifs.Motifs);
    Result.DonorSummary := AOptions.LearnedMotifs.OriginSummary;
    Result.LearnedSummary := SummarizeLearnedMotifBank(AOptions.LearnedMotifs);
  end
  else
  begin
    Result.MinedMotifCount := 0;
    Result.DonorSummary := '';
    Result.LearnedSummary := 'Heuristic phrase templates';
  end;

  // Acoustic-profile + corpus-mined phrase & density priors.
  // Universal learner first: when corpus-mined motifs are present, never let
  // authored heuristic templates compete with or whip-saw learned phrases!
  if LHasLearnedMotifs then
  begin
    LWA := 1;
    LWAVar := 1;
    LWB := 1;
    LWCall := IfThen(AOptions.LearnedMotifs.MeanBreathSteps >= 1.8, 5, 2);
    LWArp := IfThen(LHasAnyArpDrive, 3, 1);
  end
  else
  begin
    LWA := IfThen(LIsAcoustic, 3, IfThen(LIsSpaciousBlues, 3, IfThen(LIsRock, 3, 5)));
    LWAVar := IfThen(LIsAcoustic, 3, IfThen(LIsSpaciousBlues, 3, IfThen(LIsRock, 3, 5)));
    LWB := IfThen(LIsAcoustic, 2, 3);
    LWCall := IfThen(LIsSpaciousBlues, 7, 5);
    LWArp := IfThen(LHasAnyArpDrive, 5, 1);
  end;
  LWBreath := IfThen(LIsSpaciousBlues, 9,
    IfThen(LHasLearnedMotifs,
      Min(12, 4 + IfThen(AOptions.LearnedMotifs.MeanBreathSteps >= 1.8, 3, 0) +
      Round(Min(0.45, AOptions.LearnedMotifs.DensityWeights[SL_DENS_TACET]) * 8.0) +
      IfThen(AOptions.AcousticProfile.Valid,
        Round((1.0 - AOptions.AcousticProfile.SubBeatDrive01) * 2.0 +
          AOptions.AcousticProfile.SpaceTail01 * 2.0), 1)),
      IfThen(AOptions.AcousticProfile.Valid and (AOptions.AcousticProfile.SpaceTail01 >= 0.55), 7, 5)));
  if LHasLearnedMotifs then
  begin
    LWSolo := 1;
    LWRiff := IfThen(LIsRock, 2, 1) + Round(Min(1.0, Max(0.0, AOptions.LearnedMotifs.UnisonRiffRatio01)) * 14.0);
    LWBluesVocal := IfThen(LIsSpaciousBlues, 3, 1);
  end
  else
  begin
    LWSolo := IfThen(LIsAcoustic, 1, IfThen(LIsSpaciousBlues, 7, IfThen(LIsRock, 8, 1)));
    LWRiff := IfThen(LIsAcoustic, 1, IfThen(LIsSpaciousBlues, 2, IfThen(LIsRock, 9, 1)));
    LWBluesVocal := IfThen(LIsAcoustic, 1, IfThen(LIsSpaciousBlues, 14, IfThen(LIsRock, 8, 1)));
  end;
  LWLearned := IfThen(LHasLearnedMotifs, 22 + Round(AOptions.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_MOTIF] * 16.0), 1);
  LWLearnedVar := IfThen(LHasLearnedMotifs, 14 + Round(AOptions.LearnedMotifs.RoleWeights[SL_ROLE_LEARNED_VAR] * 12.0), 1);
  LWNative := IfThen(LIsAcoustic, 10, IfThen(LHasLearnedMotifs, 6 + Round(AOptions.LearnedMotifs.RoleWeights[SL_ROLE_NATIVE_FOLLOW] * 8.0), 2));

  if LHasLearnedMotifs then
  begin
    { Keep breathing space faithful to measured corpus rest density without
      muting continuous riff-driven recordings! }
    if AOptions.AcousticProfile.Valid and (AOptions.AcousticProfile.RhythmicRest01 < 0.08) and
       (AOptions.LearnedMotifs.DensityWeights[SL_DENS_TACET] < 0.14) then
      LWTacet := 1
    else
      LWTacet := Min(5, Max(2, 1 + Round(Min(0.40, AOptions.LearnedMotifs.DensityWeights[SL_DENS_TACET]) * 7.0)));
    LWSparse := Max(5, 4 + IfThen(AOptions.LearnedMotifs.MeanBreathSteps >= 1.8, 3, 0) +
      Round(AOptions.LearnedMotifs.DensityWeights[SL_DENS_SPARSE_SING] * 10.0));
    LWLyric := Max(6, 5 + Round(AOptions.LearnedMotifs.DensityWeights[SL_DENS_LYRICAL_HOOK] * 10.0));
    LWDrive := Max(3, 3 + Round(AOptions.LearnedMotifs.DensityWeights[SL_DENS_DRIVING_PEAK] * 8.0) +
      Round(Min(1.0, Max(0.0, AOptions.LearnedMotifs.UnisonRiffRatio01)) * 6.0));
  end
  else
  begin
    LWTacet := 3;
    LWSparse := IfThen(AOptions.AcousticProfile.Valid and (AOptions.AcousticProfile.SpaceTail01 >= 0.60), 5, 3);
    LWLyric := 6;
    LWDrive := IfThen(LHasAnyArpDrive or LIsRock or (AOptions.AcousticProfile.Valid and (AOptions.AcousticProfile.Grit01 >= 0.35)), 6, 3);
  end;

  LAllBarCtx := MakeGV(CBarCtxTokens);
  LAllRoles := MakeGV(CRoleTokens);
  LAllDens := MakeGV(CDensityTokens);
  LAllRegs := MakeGV(CRegisterTokens);
  LAllCads := MakeGV(CCadenceTokens);
  if LHasLearnedMotifs then
    LMotifCount := Min(12, Length(AOptions.LearnedMotifs.Motifs))
  else
    LMotifCount := 0;
  SetLength(LAllMotifs, 1 + LMotifCount);
  LAllMotifs[0] := 'm_none';
  SetLength(LActiveMotifs, LMotifCount);
  for M := 0 to LMotifCount - 1 do
  begin
    LAllMotifs[1 + M] := 'm_' + IntToStr(M);
    LActiveMotifs[M] := 'm_' + IntToStr(M);
  end;

  LSolved := False;
  SetLength(Result.Phrases, LPhraseCount);

  for LAttempt := 0 to 7 do
  begin
    LTrySeed := TGraphSeed(Max(1, Integer((Result.Seed xor Mul32Wrap(Cardinal(LAttempt), 2654435761)) and $7FFFFFFF)));
    LGraph := TGraph.Create;
    try
      LGraph.Seed := LTrySeed;
      LGraph.CurrentPass := 'bar_context';
      LGraph.PassMode := gpmOverlay;
      LGraph.SwitchToPass('phrase_role');
      LGraph.PassMode := gpmOverlay;
      LGraph.SwitchToPass('contour_density');
      LGraph.PassMode := gpmOverlay;
      LGraph.SwitchToPass('motif_slot');
      LGraph.PassMode := gpmOverlay;
      LGraph.SwitchToPass('register_arc');
      LGraph.PassMode := gpmOverlay;
      LGraph.SwitchToPass('harmonic_cadence');
      LGraph.PassMode := gpmOverlay;

      // Multi-resolution native WFC lattice linkage (6 coupled passes):
      //   Pass 0 ('bar_context'):      LCtxBarCount x 1 @ pitch (1,1,1) [from Graph 2 bars]
      //   Pass 1 ('phrase_role'):      LPhraseCount x 1 @ pitch (2,1,1) [2 bars / phrase]
      //   Pass 2 ('contour_density'):  LPhraseCount x 1 @ pitch (2,1,1)
      //   Pass 3 ('motif_slot'):       LPhraseCount x 1 @ pitch (2,1,1) [anti-clone corpus motifs]
      //   Pass 4 ('register_arc'):     LPhraseCount x 1 @ pitch (2,1,1) [solo register narrative]
      //   Pass 5 ('harmonic_cadence'): LPhraseCount x 1 @ pitch (2,1,1) [turnaround cadence motion]
      SetLength(LLayouts, 6);
      LLayouts[0] := MakeWfcLatticeLayout(LCtxBarCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(1, 1, 1), False);
      LLayouts[1] := MakeWfcLatticeLayout(LPhraseCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(2, 1, 1), False);
      LLayouts[2] := MakeWfcLatticeLayout(LPhraseCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(2, 1, 1), False);
      LLayouts[3] := MakeWfcLatticeLayout(LPhraseCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(2, 1, 1), False);
      LLayouts[4] := MakeWfcLatticeLayout(LPhraseCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(2, 1, 1), False);
      LLayouts[5] := MakeWfcLatticeLayout(LPhraseCount, 1, 1,
        MakeWfcLatticeVector(0, 0, 0), MakeWfcLatticeVector(2, 1, 1), False);
      LGraph.ConfigurePassLayouts(LLayouts);

      // =====================================================================
      // PASS 0: BAR_CONTEXT (Imported Graph 2 bar-level arc & drum fill state)
      // =====================================================================
      LGraph.SwitchToPass('bar_context');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('bar', 'y', 'z');
      for I := 0 to High(CBarCtxTokens) do
        LGraph.AddValue(CBarCtxTokens[I], 1).NewRule([gdWest, gdEast], LAllBarCtx);
      for B := 0 to LCtxBarCount - 1 do
      begin
        LBarCtxTok := BarContextTokenForBar(B);
        LGraph.SetAllowedValues(B, 0, 0, [LBarCtxTok]);
      end;

      // =====================================================================
      // PASS 1: PHRASE_ROLE (Motif Recurrence, Rock Riff/Solo & Breathing Form)
      // =====================================================================
      LGraph.SwitchToPass('phrase_role');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('phrase', 'y', 'z');

      if LAttempt < 4 then
      begin
        // Musical form grammar + declarative cross-resolution WFC constraints to Graph 2's bar_context:
        // - Peak/flurry/riff/arp roles declaratively forbid overlapping ctx_drop bars
        // - phr_solo_flurry declaratively yields over ctx_fill_big drum turnaround bars
        AddRulePair('phr_motif_a', LWA,
          ['phr_motif_a_var', 'phr_call_resp', 'phr_motif_b', 'phr_arp_counter', 'phr_breath', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_breath', 'phr_call_resp', 'phr_motif_b', 'phr_arp_counter', 'phr_motif_a_var', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow']);
        AddRulePair('phr_motif_a_var', LWAVar,
          ['phr_motif_b', 'phr_call_resp', 'phr_arp_counter', 'phr_breath', 'phr_motif_a', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_motif_a', 'phr_call_resp', 'phr_motif_b', 'phr_arp_counter', 'phr_breath', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow']);
        AddRulePair('phr_motif_b', LWB,
          ['phr_motif_a_var', 'phr_call_resp', 'phr_breath', 'phr_arp_counter', 'phr_motif_a', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_motif_a', 'phr_motif_a_var', 'phr_call_resp', 'phr_arp_counter', 'phr_breath', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          True, False);
        AddRulePair('phr_call_resp', LWCall,
          ['phr_motif_a_var', 'phr_motif_b', 'phr_arp_counter', 'phr_breath', 'phr_motif_a', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_arp_counter', 'phr_breath', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow']);
        AddRulePair('phr_arp_counter', LWArp,
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_breath', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_breath', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          True, False);
        AddRulePair('phr_breath', LWBreath,
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow']);
        AddRulePair('phr_solo_flurry', LWSolo,
          ['phr_riff_unison', 'phr_blues_vocal', 'phr_call_resp', 'phr_breath', 'phr_motif_b', 'phr_motif_a', 'phr_motif_a_var', 'phr_solo_flurry', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_riff_unison', 'phr_blues_vocal', 'phr_call_resp', 'phr_breath', 'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_solo_flurry', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          True, True);
        AddRulePair('phr_riff_unison', LWRiff,
          ['phr_solo_flurry', 'phr_blues_vocal', 'phr_call_resp', 'phr_motif_a_var', 'phr_motif_b', 'phr_breath', 'phr_motif_a', 'phr_riff_unison', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_breath', 'phr_blues_vocal', 'phr_call_resp', 'phr_solo_flurry', 'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_riff_unison', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          True, False);
        AddRulePair('phr_blues_vocal', LWBluesVocal,
          ['phr_blues_vocal', 'phr_solo_flurry', 'phr_call_resp', 'phr_breath', 'phr_motif_b', 'phr_motif_a', 'phr_riff_unison', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          ['phr_blues_vocal', 'phr_breath', 'phr_call_resp', 'phr_solo_flurry', 'phr_motif_a', 'phr_motif_b', 'phr_riff_unison', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow']);
        AddRulePair('phr_learned_motif', LWLearned,
          ['phr_learned_var', 'phr_learned_motif', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison', 'phr_motif_a_var', 'phr_motif_b'],
          ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison', 'phr_motif_a', 'phr_motif_b']);
        AddRulePair('phr_learned_var', LWLearnedVar,
          ['phr_learned_motif', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison', 'phr_motif_b', 'phr_learned_var'],
          ['phr_learned_motif', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_riff_unison', 'phr_motif_a', 'phr_learned_var']);
        AddRulePair('phr_native_follow', LWNative,
          ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_motif_a', 'phr_motif_a_var', 'phr_blues_vocal'],
          ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_call_resp', 'phr_breath', 'phr_motif_a', 'phr_motif_a_var', 'phr_blues_vocal']);
      end
      else if LAttempt < 6 then
      begin
        // Stage-1 relaxed fallback: loosen horizontal neighbors while PRESERVING vertical
        // cross-resolution drop & drum_fill_big constraints and never injecting unlearned arps!
        for I := 0 to High(CRoleTokens) do
        begin
          if (CRoleTokens[I] = 'phr_arp_counter') and (not LHasAnyArpDrive) and
             ((not AOptions.AcousticProfile.Valid) or (AOptions.AcousticProfile.Pluckiness01 < 0.32)) then
            Continue;
          AddRulePair(CRoleTokens[I], 3, CRoleTokens, CRoleTokens,
            (CRoleTokens[I] = 'phr_motif_b') or (CRoleTokens[I] = 'phr_arp_counter') or
            (CRoleTokens[I] = 'phr_solo_flurry') or (CRoleTokens[I] = 'phr_riff_unison'),
            (CRoleTokens[I] = 'phr_solo_flurry'));
        end;
      end
      else
      begin
        // Last-resort fallback for contradictory operator pins
        for I := 0 to High(CRoleTokens) do
          AddRulePair(CRoleTokens[I], 3, CRoleTokens, CRoleTokens);
      end;

      // Per-phrase stylistic domain narrowing + drum_fill_big breathing boost
      for P := 0 to LPhraseCount - 1 do
      begin
        LHasDrop := PhraseHasArc(P, pakDrop);
        LHasPeak := PhraseHasArc(P, pakPeak);
        LHasIntro := PhraseHasArc(P, pakIntro);
        LHasArp := PhraseHasArpTexture(P);
        LHasGuitar := PhraseHasGuitarTexture(P);
        LHasFillBig := PhraseHasFillBig(P);

        if LPinRole[P] <> '' then
          LGraph.SetAllowedValues(P, 0, 0, [LPinRole[P]])
        else if LAttempt >= 4 then
          LGraph.SetAllowedValues(P, 0, 0, LAllRoles)
        else if LIsAcoustic then
        begin
          { Acoustic Piano / Chamber Strings: pure corpus-mined motifs & native
            Graph 1 counterpoint/melody phrasing - zero synthetic rock/EDM clichés! }
          if LHasDrop then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_native_follow', 'phr_call_resp'])
          else if LHasLearnedMotifs then
          begin
            if LHasPeak then
              LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_var', 'phr_learned_motif', 'phr_native_follow'])
            else
              LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_call_resp', 'phr_breath']);
          end
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_native_follow', 'phr_motif_a', 'phr_motif_a_var', 'phr_call_resp', 'phr_breath']);
        end
        else if LHasDrop then
        begin
          // Breakdown bars always breathe or answer gently
          if LIsSpaciousBlues then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_blues_vocal', 'phr_call_resp'])
          else if LHasLearnedMotifs then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_call_resp', 'phr_native_follow'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_call_resp']);
        end
        else if LIsSpaciousBlues then
        begin
          if (P = 0) and LHasIntro then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_blues_vocal', 'phr_call_resp'])
          else if LHasPeak then
          begin
            if LHasLearnedMotifs then
              LGraph.SetAllowedValues(P, 0, 0, ['phr_blues_vocal', 'phr_learned_var', 'phr_solo_flurry', 'phr_learned_motif'])
            else
              LGraph.SetAllowedValues(P, 0, 0, ['phr_blues_vocal', 'phr_solo_flurry', 'phr_motif_b']);
          end
          else if LHasLearnedMotifs then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_motif', 'phr_blues_vocal', 'phr_learned_var', 'phr_call_resp', 'phr_solo_flurry', 'phr_breath'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_blues_vocal', 'phr_call_resp', 'phr_solo_flurry', 'phr_breath', 'phr_motif_a']);
        end
        else if LIsRock then
        begin
          if (P = 0) and LHasIntro then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_learned_motif', 'phr_riff_unison', 'phr_call_resp'])
          else if LHasPeak then
          begin
            if LHasLearnedMotifs then
              LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_var', 'phr_learned_motif', 'phr_blues_vocal', 'phr_riff_unison', 'phr_solo_flurry', 'phr_breath'])
            else
              LGraph.SetAllowedValues(P, 0, 0, ['phr_solo_flurry', 'phr_blues_vocal', 'phr_motif_b', 'phr_riff_unison', 'phr_breath']);
          end
          else if LHasLearnedMotifs then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_motif', 'phr_learned_var', 'phr_breath', 'phr_native_follow', 'phr_riff_unison', 'phr_blues_vocal', 'phr_call_resp'])
          else if LHasGuitar then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_riff_unison', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_breath', 'phr_motif_a', 'phr_call_resp'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_riff_unison', 'phr_blues_vocal', 'phr_motif_a', 'phr_call_resp', 'phr_breath']);
        end
        else if LHasLearnedMotifs then
        begin
          { Corpus-Learned General / Blended Styles: perform real mined motifs &
            variations alongside call-response & breathing across any genre! }
          if (P = 0) and LHasIntro then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_learned_motif', 'phr_native_follow', 'phr_call_resp'])
          else if LHasPeak then
          begin
            if LHasArp then
              LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_var', 'phr_learned_motif', 'phr_arp_counter', 'phr_motif_b'])
            else
              LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_var', 'phr_learned_motif', 'phr_motif_b']);
          end
          else if LHasArp then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_motif', 'phr_learned_var', 'phr_arp_counter', 'phr_call_resp', 'phr_native_follow'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_call_resp', 'phr_breath']);
        end
        else if (P = 0) and LHasIntro then
          LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_motif_a', 'phr_call_resp'])
        else if (P = 0) and (LPhraseCount >= 3) then
        begin
          if LHasArp and LHasAnyArpDrive then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a', 'phr_arp_counter'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a', 'phr_call_resp']);
        end
        else if LHasPeak then
        begin
          if LHasArp then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a_var', 'phr_motif_b', 'phr_arp_counter'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a_var', 'phr_motif_b']);
        end
        else if LHasArp then
          LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_arp_counter'])
        else
          LGraph.SetAllowedValues(P, 0, 0, ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_breath']);

        // Encourage musical breathing/call-response when Graph 2 schedules a big drum fill
        if (LAttempt < 4) and (LPinRole[P] = '') and LHasFillBig then
        begin
          SetLength(LCellW, 2);
          LCellW[0] := MakeGraphValueWeight('phr_breath', Max(12, LWBreath * 4));
          LCellW[1] := MakeGraphValueWeight('phr_call_resp', Max(10, LWCall * 2));
          LGraph.SetCellValueWeights(P, 0, 0, LCellW);
        end;
      end;

      // =====================================================================
      // PASS 2: CONTOUR_DENSITY (Cross-pass constrained on phrase_role & bar_context!)
      // =====================================================================
      LGraph.SwitchToPass('contour_density');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('phrase', 'y', 'z');

      if LAttempt < 4 then
      begin
        AddDensValue('cd_tacet', LWTacet,
          ['phr_breath'],
          CDensityTokens);
        AddDensValue('cd_sparse_sing', LWSparse,
          ['phr_breath', 'phr_call_resp', 'phr_motif_a', 'phr_motif_a_var', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          CDensityTokens);
        AddDensValue('cd_lyrical_hook', LWLyric,
          ['phr_motif_a', 'phr_motif_a_var', 'phr_motif_b', 'phr_call_resp', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          CDensityTokens, True, False);
        AddDensValue('cd_driving_peak', LWDrive,
          ['phr_motif_a_var', 'phr_motif_b', 'phr_arp_counter', 'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal', 'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'],
          CDensityTokens, True, True);
      end
      else if LAttempt < 6 then
      begin
        { Even in relaxed fallback, never attach cd_tacet (90% silence!) to active solo/motif/riff roles! }
        AddDensValue('cd_tacet', LWTacet, ['phr_breath', 'phr_call_resp'], CDensityTokens);
        AddDensValue('cd_sparse_sing', LWSparse, CRoleTokens, CDensityTokens);
        AddDensValue('cd_lyrical_hook', LWLyric, CRoleTokens, CDensityTokens, True, False);
        AddDensValue('cd_driving_peak', LWDrive, CRoleTokens, CDensityTokens, True, True);
      end
      else
      begin
        for I := 0 to High(CDensityTokens) do
          AddDensValue(CDensityTokens[I], 3, CRoleTokens, CDensityTokens);
      end;

      for P := 0 to LPhraseCount - 1 do
      begin
        if LPinDens[P] <> '' then
          LGraph.SetAllowedValues(P, 0, 0, [LPinDens[P]])
        else if (LAttempt < 4) and PhraseHasArc(P, pakDrop) then
          LGraph.SetAllowedValues(P, 0, 0, ['cd_tacet', 'cd_sparse_sing'])
        else if (LAttempt < 4) and PhraseHasArc(P, pakPeak) then
          LGraph.SetAllowedValues(P, 0, 0, ['cd_lyrical_hook', 'cd_driving_peak'])
        else
          LGraph.SetAllowedValues(P, 0, 0, LAllDens);
      end;

      // =====================================================================
      // PASS 3: MOTIF_SLOT (Native Anti-Clone Corpus Motif Evolution!)
      // =====================================================================
      LGraph.SwitchToPass('motif_slot');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('phrase', 'y', 'z');

      if LMotifCount = 0 then
      begin
        LGraph.AddValue('m_none', 4).NewRule([gdWest, gdEast], ['m_none']);
        for P := 0 to LPhraseCount - 1 do
          LGraph.SetAllowedValues(P, 0, 0, ['m_none']);
      end
      else
      begin
        if LAttempt < 4 then
        begin
          LGraph.AddValue('m_none', 4)
            .RequireFromPassAt('contour_density', MakeGraphOffset(0, 0, 0), ['cd_tacet'])
            .NewRule([gdWest, gdEast], LAllMotifs);
          for M := 0 to LMotifCount - 1 do
          begin
            LMW := Max(2, Min(24, Round(Sqrt(Max(0.01, AOptions.LearnedMotifs.Motifs[M].Weight)) * 18.0)));
            if LMotifCount >= 3 then
            begin
              { Native WFC anti-cloning: forbid identical m_i -> m_i back-to-back! }
              SetLength(LOtherMotifs, LMotifCount);
              LOtherMotifs[0] := 'm_none';
              LMIdx := 1;
              for M2 := 0 to LMotifCount - 1 do
                if M2 <> M then
                begin
                  LOtherMotifs[LMIdx] := 'm_' + IntToStr(M2);
                  Inc(LMIdx);
                end;
              LGraph.AddValue('m_' + IntToStr(M), LMW)
                .RequireFromPassAt('contour_density', MakeGraphOffset(0, 0, 0),
                  ['cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'])
                .NewRule([gdWest], LOtherMotifs)
                .NewRule([gdEast], LOtherMotifs);
            end
            else
              LGraph.AddValue('m_' + IntToStr(M), LMW)
                .RequireFromPassAt('contour_density', MakeGraphOffset(0, 0, 0),
                  ['cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'])
                .NewRule([gdWest, gdEast], LAllMotifs);
          end;
        end
        else
        begin
          for M := 0 to High(LAllMotifs) do
            LGraph.AddValue(LAllMotifs[M], 3).NewRule([gdWest, gdEast], LAllMotifs);
        end;
        for P := 0 to LPhraseCount - 1 do
        begin
          LGraph.SetAllowedValues(P, 0, 0, LAllMotifs);
          { Gently rotate motif spotlight across phrase indices so even after a
            breath bar, solos evolve through distinct mined motifs instead of cloning m_0! }
          if (LAttempt < 4) and (LMotifCount >= 3) then
          begin
            SetLength(LCellW, 2);
            M := (P + Integer(Result.Seed mod Cardinal(LMotifCount))) mod LMotifCount;
            M2 := (M + 1) mod LMotifCount;
            LCellW[0] := MakeGraphValueWeight('m_' + IntToStr(M), 14);
            LCellW[1] := MakeGraphValueWeight('m_' + IntToStr(M2), 9);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end;
        end;
      end;

      // =====================================================================
      // PASS 4: REGISTER_ARC (Native Solo Melodic Narrative Climb & Resolution!)
      // =====================================================================
      LGraph.SwitchToPass('register_arc');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('phrase', 'y', 'z');

      if LAttempt < 4 then
      begin
        LGraph.AddValue('reg_low', 5)
          .NewRule([gdWest], ['reg_mid', 'reg_climb', 'reg_settle'])
          .NewRule([gdEast], ['reg_mid', 'reg_settle', 'reg_climax']);
        LGraph.AddValue('reg_mid', 7)
          .NewRule([gdWest], ['reg_climb', 'reg_low', 'reg_settle', 'reg_mid'])
          .NewRule([gdEast], ['reg_low', 'reg_mid', 'reg_settle', 'reg_climb', 'reg_climax']);
        LGraph.AddValue('reg_climb', 7)
          .RequireFromPassAt('contour_density', MakeGraphOffset(0, 0, 0),
            ['cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'])
          .NewRule([gdWest], ['reg_climax', 'reg_mid', 'reg_settle'])
          .NewRule([gdEast], ['reg_low', 'reg_mid', 'reg_settle']);
        LGraph.AddValue('reg_climax', 6)
          .RequireFromPassAt('contour_density', MakeGraphOffset(0, 0, 0),
            ['cd_lyrical_hook', 'cd_driving_peak'])
          .NewRule([gdWest], ['reg_settle', 'reg_mid', 'reg_low'])
          .NewRule([gdEast], ['reg_climb', 'reg_mid']);
        LGraph.AddValue('reg_settle', 6)
          .NewRule([gdWest], ['reg_low', 'reg_mid', 'reg_climb'])
          .NewRule([gdEast], ['reg_climax', 'reg_climb', 'reg_mid', 'reg_low']);
      end
      else
      begin
        for I := 0 to High(CRegisterTokens) do
          LGraph.AddValue(CRegisterTokens[I], 3).NewRule([gdWest, gdEast], LAllRegs);
      end;

      for P := 0 to LPhraseCount - 1 do
      begin
        LGraph.SetAllowedValues(P, 0, 0, LAllRegs);
        if (LAttempt < 4) and (LPhraseCount >= 4) then
        begin
          if P = 0 then
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('reg_low', 12);
            LCellW[1] := MakeGraphValueWeight('reg_mid', 10);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end
          else if P = LPhraseCount - 1 then
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('reg_settle', 14);
            LCellW[1] := MakeGraphValueWeight('reg_mid', 8);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end
          else if (P >= (LPhraseCount div 2)) and (P < LPhraseCount - 1) then
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('reg_climb', 12);
            LCellW[1] := MakeGraphValueWeight('reg_climax', 14);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end;
        end;
      end;

      // =====================================================================
      // PASS 5: HARMONIC_CADENCE (Native Anti-Drone Turnaround Motion!)
      // =====================================================================
      LGraph.SwitchToPass('harmonic_cadence');
      LGraph.PassMode := gpmOverlay;
      LGraph.SetAxisNames('phrase', 'y', 'z');

      if LAttempt < 4 then
      begin
        LGraph.AddValue('cad_anchor', 7)
          .NewRule([gdWest], ['cad_move', 'cad_lift', 'cad_turnaround'])
          .NewRule([gdEast], ['cad_turnaround', 'cad_move', 'cad_lift']);
        LGraph.AddValue('cad_move', 7)
          .NewRule([gdWest], ['cad_lift', 'cad_turnaround', 'cad_anchor'])
          .NewRule([gdEast], ['cad_anchor', 'cad_turnaround', 'cad_lift']);
        LGraph.AddValue('cad_lift', 6)
          .NewRule([gdWest], ['cad_turnaround', 'cad_move', 'cad_anchor'])
          .NewRule([gdEast], ['cad_anchor', 'cad_move']);
        LGraph.AddValue('cad_turnaround', 6)
          .NewRule([gdWest], ['cad_anchor', 'cad_move'])
          .NewRule([gdEast], ['cad_move', 'cad_lift', 'cad_anchor']);
      end
      else
      begin
        for I := 0 to High(CCadenceTokens) do
          LGraph.AddValue(CCadenceTokens[I], 3).NewRule([gdWest, gdEast], LAllCads);
      end;

      for P := 0 to LPhraseCount - 1 do
      begin
        LGraph.SetAllowedValues(P, 0, 0, LAllCads);
        if LAttempt < 4 then
        begin
          if (P = 0) then
          begin
            SetLength(LCellW, 1);
            LCellW[0] := MakeGraphValueWeight('cad_anchor', 14);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end
          else if ((P mod 4) = 3) or (P = LPhraseCount - 1) then
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('cad_turnaround', 18);
            LCellW[1] := MakeGraphValueWeight('cad_lift', 8);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end;
        end;
      end;

      LSolveOpts := DefaultGraphSolveOptions;
      LSolveOpts.MaxBacktracks := 320;
      if LGraph.TrySolve(LSolveOpts, LReport) then
      begin
        for P := 0 to LPhraseCount - 1 do
        begin
          B0 := P * 2;
          B1 := Min(LBarCount - 1, P * 2 + 1);
          LRoleTok := LGraph.PassGraph[1].Entry[P, 0, 0].Value;
          LDensTok := LGraph.PassGraph[2].Entry[P, 0, 0].Value;
          LMotifTok := LGraph.PassGraph[3].Entry[P, 0, 0].Value;
          LRegTok := LGraph.PassGraph[4].Entry[P, 0, 0].Value;
          LCadTok := LGraph.PassGraph[5].Entry[P, 0, 0].Value;
          LPinHit := LIsPinned[P];
          PopulatePhraseCell(Result.Phrases[P], P, B0, B1, LRoleTok, LDensTok, LPinHit,
            LMotifTok, LRegTok, LCadTok);
        end;
        LSolved := True;
        Break;
      end;
    finally
      LGraph.Free;
    end;
  end;

  if not LSolved then
  begin
    // Safe deterministic musical form fallback
    for P := 0 to LPhraseCount - 1 do
    begin
      B0 := P * 2;
      B1 := Min(LBarCount - 1, P * 2 + 1);
      if LPinRole[P] <> '' then LRoleTok := LPinRole[P]
      else if PhraseHasArc(P, pakDrop) then LRoleTok := 'phr_breath'
      else if (P mod 4) = 0 then LRoleTok := 'phr_motif_a'
      else if (P mod 4) = 1 then LRoleTok := 'phr_motif_a_var'
      else if (P mod 4) = 2 then LRoleTok := 'phr_motif_b'
      else LRoleTok := 'phr_call_resp';

      if LPinDens[P] <> '' then LDensTok := LPinDens[P]
      else if LRoleTok = 'phr_breath' then LDensTok := 'cd_tacet'
      else if PhraseHasArc(P, pakPeak) then LDensTok := 'cd_driving_peak'
      else LDensTok := 'cd_lyrical_hook';

      PopulatePhraseCell(Result.Phrases[P], P, B0, B1, LRoleTok, LDensTok, LIsPinned[P]);
    end;
    LSolved := True;
  end;

  Result.Solved := LSolved;

  { Native Vocal Track <-> Lead Guitar/Synth Call-and-Response Coupling:
    When HasVocalTrack is enabled, schedule authentic vocal lyric phrases
    (2-3 phrases followed by a breathing instrumental break), select non-cloning
    VocalMotifSlots deterministically, and yield Lead density when Vocal sings
    while stepping Lead forward to answer in Vocal breath bars! }
  if AOptions.HasVocalTrack and (LPhraseCount > 0) then
  begin
    I := Max(1, AOptions.VocalMotifCount);
    for P := 0 to LPhraseCount - 1 do
    begin
      { Intro bar (on tracks >= 6 phrases) or every 4th phrase drop gives Vocal a natural breath }
      if PhraseHasArc(P, pakPeak) then
        Result.Phrases[P].VocalSectionRole := 'chorus'
      else if PhraseHasArc(P, pakDrop) then
        Result.Phrases[P].VocalSectionRole := 'bridge'
      else if (P = LPhraseCount - 1) and (LPhraseCount >= 4) then
        Result.Phrases[P].VocalSectionRole := 'outro'
      else
        Result.Phrases[P].VocalSectionRole := 'verse';

      if ((LPhraseCount >= 6) and (P = 0) and PhraseHasArc(P, pakIntro)) or
         ((P > 0) and (((P mod 4) = 3) or (PhraseHasArc(P, pakDrop) and ((P mod 2) = 1)))) then
      begin
        Result.Phrases[P].VocalActive := False;
        Result.Phrases[P].VocalBreathBar := True;
        Result.Phrases[P].VocalMotifSlot := -1;
        { Instrumental Lead answers inside the Vocal breath bar unless explicitly pinned! }
        if not Result.Phrases[P].Pinned then
        begin
          if Result.Phrases[P].Role = prBreath then
          begin
            if AOptions.LearnedMotifs.Valid and (Length(AOptions.LearnedMotifs.Motifs) > 0) then
            begin
              Result.Phrases[P].Role := prLearnedMotif;
              Result.Phrases[P].RoleToken := 'phr_learned_motif';
            end
            else
            begin
              Result.Phrases[P].Role := prCallResponse;
              Result.Phrases[P].RoleToken := 'phr_call_resp';
            end;
          end;
          if Result.Phrases[P].Density = pcdTacet then
          begin
            Result.Phrases[P].Density := pcdLyricalHook;
            Result.Phrases[P].DensityToken := 'cd_lyrical_hook';
            Result.Phrases[P].BreathPct := 28;
          end;
        end;
      end
      else
      begin
        Result.Phrases[P].VocalActive := True;
        Result.Phrases[P].VocalBreathBar := False;
        { Deterministic non-cloning vocal motif slot progression }
        Result.Phrases[P].VocalMotifSlot :=
          Integer((Cardinal((QWord(P + 1) * QWord(2654435761)) and $FFFFFFFF) xor AOptions.Seed) mod Cardinal(I));
        if (P > 0) and Result.Phrases[P - 1].VocalActive and (I > 1) and
           (Result.Phrases[P].VocalMotifSlot = Result.Phrases[P - 1].VocalMotifSlot) then
          Result.Phrases[P].VocalMotifSlot := (Result.Phrases[P].VocalMotifSlot + 1) mod I;
        { While Vocal sings, yield Lead density into sparse supportive pocket unless pinned! }
        if not Result.Phrases[P].Pinned then
        begin
          if Result.Phrases[P].Density = pcdDrivingPeak then
          begin
            Result.Phrases[P].Density := pcdSparseSing;
            Result.Phrases[P].DensityToken := 'cd_sparse_sing';
            Result.Phrases[P].BreathPct := Max(Result.Phrases[P].BreathPct, 48);
          end
          else if Result.Phrases[P].Density = pcdLyricalHook then
          begin
            Result.Phrases[P].Density := pcdSparseSing;
            Result.Phrases[P].DensityToken := 'cd_sparse_sing';
            Result.Phrases[P].BreathPct := Max(Result.Phrases[P].BreathPct, 52);
          end;
        end;
      end;
    end;
  end;

  Result.RoleSummary := '';
  LPrevTok := '';
  LUniqueDens := '|';
  Result.DensitySummary := '';
  for P := 0 to LPhraseCount - 1 do
  begin
    LRoleTok := StringReplace(Result.Phrases[P].RoleToken, 'phr_', '', []);
    if LRoleTok <> LPrevTok then
    begin
      if Result.RoleSummary <> '' then Result.RoleSummary := Result.RoleSummary + ' -> ';
      Result.RoleSummary := Result.RoleSummary + LRoleTok;
      LPrevTok := LRoleTok;
    end;
    LDensTok := StringReplace(Result.Phrases[P].DensityToken, 'cd_', '', []);
    if Pos('|' + LDensTok + '|', LUniqueDens) = 0 then
    begin
      LUniqueDens := LUniqueDens + LDensTok + '|';
      if Result.DensitySummary <> '' then Result.DensitySummary := Result.DensitySummary + ', ';
      Result.DensitySummary := Result.DensitySummary + LDensTok;
    end;
  end;
end;

end.
