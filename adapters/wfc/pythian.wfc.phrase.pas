(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.phrase;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  pythian.acoustic.profile,
  pythian.wfc.style.learner, pythian.wfc.hook,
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
    Grooves: TLearnedDrumPatterns;
    TwoBarPockets: TLearnedTwoBarPockets;
    CompleteBackingCells: Int64; // excludes a clipped last cell when the clock is known
    Pins: TPhrasePins;
    Opening: THookPlan;
    TotalCells: Int64;          // 0 = use the declared number of complete bars
    { Optional dedicated Vocal Track call-and-response coupling }
    HasVocalTrack: Boolean;
    VocalMotifCount: Integer;
  end;

  TBackingPreference = record
    BaseWeight, Weight, Example, FirstMatches, SecondMatches: Integer;
  end;
  TBackingPreferences = array[0..MaximumLearnedMotifs - 1] of TBackingPreference;

  TThemePreference = record
    BaseWeight, Weight: Integer;
    Example, SupportSteps, SoundingSteps: Integer;
  end;
  TThemeDensityWeight = record
    BaseWeight, Weight: Integer;
  end;
  TThemeDensity = array[pcdSparseSing..pcdDrivingPeak] of TThemeDensityWeight;
  TThemePreferences = array[0..MaximumLearnedMotifs - 1] of TThemePreference;

  TPhraseCellPlan = record
    PhraseIndex: Integer;
    PlaysHook: Boolean;
    HookAnswer: THookAnswer;
    Reply: TMotifReply;
    Theme: TThemePreferences;
    Backing: TBackingPreferences;
    BackingFirst, BackingSecond: Integer;
    ThemeDensity: TThemeDensity;
    ThemeLine: TThemeLine;
    ReturnSuggested, ReturnPinned: Boolean;
    ReturnWeight: Integer;      // actual WFC slot weight when suggested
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
    { Macro section linkage & returning-hook provenance }
    SectionToken: String;
    IsHookReturn: Boolean;
    VariationContourShift: Integer;
    VariationEndingDelta: Integer;
    VariationStep: Integer;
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
    Fallback: Boolean;
    SearchStatus: TGraphSolveStatus;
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
    PrimaryHookSlot: Integer;
    ContrastHookSlot: Integer;
    PrimaryHookOrigin: String;       // 'composed_from_style' | 'source_opening' | 'limited_vocabulary' | 'none'
    PrimaryHookContourShift: Integer;
    PrimaryHookEndingDelta: Integer;
    PrimaryHookVarStep: Integer;
    Phrases: TPhraseCellPlans;
  end;

function DefaultPhraseGraphOptions(const ABarCount: Integer; const ASeed: Cardinal;
  const AProfile: TAcousticProfile;
  const AProductionPlan: TProductionPlan): TPhraseGraphOptions;
function PhraseRoleTokenName(const ARole: TPhraseRoleKind): String;
function PhraseDensityTokenName(const ADensity: TPhraseContourDensity): String;
function PhraseDensityBudget(const ADensity: TPhraseContourDensity): Integer;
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

function PhraseBreathPercent(const ADensity: TPhraseContourDensity): Integer;
begin
  case ADensity of
    pcdTacet:       Result := 90;
    pcdSparseSing:  Result := 55;
    pcdLyricalHook: Result := 32;
  else
    Result := 16;
  end;
end;

function PhraseDensityBudget(const ADensity: TPhraseContourDensity): Integer;
begin
  Result := Round(16 * (100 - PhraseBreathPercent(ADensity)) / 100);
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

  ACell.BreathPct := PhraseBreathPercent(LDens);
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
  LLinked, LIndependent: TGraphValues;
  LLinkedShare, LPhase: Double;
  LReturnAt, LSlotMass, LThemeASlot, LContrastBSlot, LBestW, LSecBestW: Integer;
  LReturnW: array of Integer;
  LHasSectionForm, LIsReturnPhrase, LIsExitPhrase, LIsFinalPhrase, LIsPenultPhrase: Boolean;
  LSecKind: TProductionSectionKind;
  LVarShift, LVarDelta, LVarStep, LReturnOrd: Integer;
  LPrimShift, LPrimDelta, LPrimStep: Integer;
  LPrimOrigin: String;
  LCandSlots, LCandWeights: array[0..MaximumLearnedMotifs - 1] of Integer;
  LCandCount, LCandTotalW, LFloorW, LDrawW: Integer;
  LSlotWeights, LSlotGroup: array[0..MaximumLearnedMotifs - 1] of Integer;
  LThemes: array of TThemePreferences;
  LBacking: array of TBackingPreferences;
  LThemeDensity: array of TThemeDensity;
  LThemeGain, LThemeMass, LMaxSounding: Integer;
  LCompleteCells: Int64;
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

  procedure GroupMotifSlots;
  var
    K, S: Integer;
    LPaired: Boolean;
    LWeight, LTotal: Double;
  begin
    { Stratify by the mass of the retained motifs. The ratio of individual
      bass changes measures something different from whole phrases. }
    LLinked := MakeGV(['m_none']);
    LIndependent := MakeGV(['m_none']);
    LLinkedShare := 0;
    LTotal := 0;
    for K := 0 to LMotifCount - 1 do
    begin
      LPaired := False;
      for S := 0 to High(AOptions.LearnedMotifs.Motifs[K].SharedRiff) do
        if AOptions.LearnedMotifs.Motifs[K].SharedRiff[S].Partners <> 0 then
        begin
          LPaired := True;
          Break;
        end;
      LWeight := Max(0.0, AOptions.LearnedMotifs.Motifs[K].Weight);
      LTotal := LTotal + LWeight;
      LSlotWeights[K] := Max(1, Round(1000.0 * Min(1.0, LWeight)));
      LSlotGroup[K] := IfThen(LPaired, 1, 2);
      if LPaired then
      begin
        SetLength(LLinked, Length(LLinked) + 1);
        LLinked[High(LLinked)] := LActiveMotifs[K];
        LLinkedShare := LLinkedShare + LWeight;
      end
      else
      begin
        SetLength(LIndependent, Length(LIndependent) + 1);
        LIndependent[High(LIndependent)] := LActiveMotifs[K];
      end;
    end;
    if LTotal > 0 then
      LLinkedShare := LLinkedShare / LTotal;
    LPhase := Mul32Wrap(Result.Seed, 2654435761) / 4294967296.0;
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

  function PhraseSectionKind(const APhrase: Integer): TProductionSectionKind;
  var
    LB: Integer;
  begin
    Result := pskThemeA;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    LB := Max(0, Min(High(AOptions.ProductionPlan.Bars), APhrase * 2));
    Result := AOptions.ProductionPlan.Bars[LB].Section;
  end;

  function PhraseIsSectionEntry(const APhrase: Integer): Boolean;
  var
    LB: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    LB := APhrase * 2;
    if LB > High(AOptions.ProductionPlan.Bars) then Exit;
    Result := (AOptions.ProductionPlan.Bars[LB].BarInSection = 0);
  end;

  function PhraseIsSectionExit(const APhrase: Integer): Boolean;
  var
    LB1: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (not AOptions.ProductionPlan.Solved) or
       (Length(AOptions.ProductionPlan.Bars) = 0) then Exit;
    LB1 := Min(High(AOptions.ProductionPlan.Bars), APhrase * 2 + 1);
    if LB1 + 1 > High(AOptions.ProductionPlan.Bars) then Exit;
    Result := AOptions.ProductionPlan.Bars[LB1 + 1].Section <> AOptions.ProductionPlan.Bars[LB1].Section;
  end;

  function PhraseIsHookReturn(const APhrase: Integer): Boolean;
  var
    LB, K: Integer;
  begin
    Result := False;
    if (not AOptions.ProductionPlan.Enabled) or (not AOptions.ProductionPlan.Solved) or
       (Length(AOptions.ProductionPlan.Bars) < 12) then Exit;
    LB := APhrase * 2;
    if LB > High(AOptions.ProductionPlan.Bars) then Exit;
    if not (AOptions.ProductionPlan.Bars[LB].Section in [pskThemeA, pskThemeAVar]) then Exit;
    for K := 0 to LB - 1 do
      if AOptions.ProductionPlan.Bars[K].Section in [pskContrastB, pskBreak] then
        Exit(True);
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

  function SlotGroup(const APhrase: Integer): Integer;
  begin
    if (LAttempt >= 2) or (LLinkedShare <= 0) or (LLinkedShare >= 1) then Exit(0);
    if Trunc(LPhase + (APhrase + 1) * LLinkedShare) > Trunc(LPhase + APhrase * LLinkedShare) then
      Exit(1);
    Result := 2;
  end;

  function ThemeEntry(const APhrase: Integer): Boolean;
  var
    B: Integer;
  begin
    B := APhrase * 2;
    Result := False;
    if (B + 1 >= Length(AOptions.ProductionPlan.Bars)) or
       (Int64(APhrase + 1) * 16 > LCompleteCells) or
       (LPinDens[APhrase] = 'cd_tacet') or
       ((LPinRole[APhrase] <> '') and (LPinRole[APhrase] <> 'phr_learned_motif') and
        (LPinRole[APhrase] <> 'phr_learned_var')) or
       PhraseHasArc(APhrase, pakDrop) or PhraseHasFillBig(APhrase) then Exit;
    with AOptions.ProductionPlan.Bars[B] do
      Result := (BarInSection = 0) and (Section in [pskThemeA, pskThemeAVar]);
  end;

  { Count sounding time rather than note events. A run of three attacks
    fits one step. Each hold consumes another step. Do not estimate a
    length from a partial example or from an orphaned hold. }
  function ObservedSteps(const ASlot, AExample: Integer): Integer;
  var
    K: Integer;
    LSound: Boolean;
  begin
    Result := 0;
    LSound := False;
    with AOptions.LearnedMotifs.Motifs[ASlot] do
      for K := 0 to 15 do
      begin
        if (K in Examples[AExample].Lead.Known) <> (Action[K] = lmsAttack) then Exit(0);
        case Action[K] of
          lmsAttack: LSound := True;
          lmsRest: LSound := False;
          lmsHold: if not LSound then Exit(0);
        end;
        if LSound then Inc(Result);
      end;
  end;

  { Match the bass and the kit together, on both sides of the bar line.
    Only positive joint events vote. A held bass under a snare belongs
    to a different pocket from a fresh bass attack under that snare. }
  procedure BackingVotes(const APattern: TLearnedDrumPattern;
    const ABacking: TMotifBacking; const AOffset: Integer; out ACount: Integer);
  var
    S, D: Integer;
    Bit: Word;
  begin
    ACount := 0;
    for S := 0 to 7 do
    begin
      Bit := Word(1 shl (S + AOffset));
      if ((APattern.SilentSteps and (1 shl S)) <> 0) or
         ((ABacking.Known and Bit) = 0) or ((ABacking.Silent and Bit) <> 0) then Continue;
      case APattern.BassSteps[S] of
        1..127: if (ABacking.BassAttack and Bit) = 0 then Continue;
        128..254: if (ABacking.BassHold and Bit) = 0 then Continue;
      else
        Continue;
      end;
      for D := 0 to 2 do
        if (APattern.Steps[D, S] > 0) and ((ABacking.Kit[D] and Bit) <> 0) then
        begin
          Inc(ACount);
          Break;
        end;
    end;
  end;

  procedure PrepareBacking(const AIndex: Integer);
  var
    First, Second, K, E, A, B, Best, Group, PIdx, LPocketBonus, LMatchPocket: Integer;
    Mass, Weighted, Running, Prev, Next: Int64;
    Row: TBackingPreferences;
    LScores: array[0..MaximumLearnedMotifs - 1] of Integer;
    Item: TLearnedMotifItem;
    Origin: TLearnedBarSource;
    Compatible, LHasPocketCue, LExpectContrast, LHasContrast: Boolean;

    function PatternIndex(const ABar: Integer): Integer;
    var
      N: Integer;
    begin
      Result := -1;
      if ABar >= Length(AOptions.ProductionPlan.Bars) then Exit;
      N := AOptions.ProductionPlan.Bars[ABar].GroovePatternIndex;
      if (N < 0) or (N >= Length(AOptions.Grooves)) then Exit;
      with AOptions.Grooves[N] do
        if not KitUnknown and HasBassPocket and ValidLearnedBarSource(Example) then
          Result := N;
    end;

    function MotifHasSecondBarContrast(const AMotif: TLearnedMotifItem): Boolean;
    var
      S, LA, LB, LSumA, LSumB, LMaxDelta: Integer;
      LMeanA, LMeanB: Double;
    begin
      LA := 0; LB := 0; LSumA := 0; LSumB := 0; LMaxDelta := 0;
      for S := 0 to 7 do
      begin
        if AMotif.Action[S] = lmsAttack then
        begin
          Inc(LA);
          Inc(LSumA, AMotif.RelSemitone[S]);
        end;
        if AMotif.Action[S + 8] = lmsAttack then
        begin
          Inc(LB);
          Inc(LSumB, AMotif.RelSemitone[S + 8]);
        end;
        if (AMotif.Action[S] = lmsAttack) and (AMotif.Action[S + 8] = lmsAttack) then
          if Abs(AMotif.RelSemitone[S + 8] - AMotif.RelSemitone[S]) > LMaxDelta then
            LMaxDelta := Abs(AMotif.RelSemitone[S + 8] - AMotif.RelSemitone[S]);
      end;
      if (LA = 0) and (LB = 0) then Exit(False);
      if (LA = 0) <> (LB = 0) then Exit(True);
      LMeanA := (1.0 * LSumA) / (1.0 * LA);
      LMeanB := (1.0 * LSumB) / (1.0 * LB);
      Result := (Abs(LMeanB - LMeanA) >= 2.0) or (LMaxDelta >= 3) or (Abs(LB - LA) >= 2);
    end;

  begin
    if (Length(AOptions.Grooves) = 0) or (LAttempt >= 4) or (LMotifCount < 2) or
       (Int64(AIndex + 1) * 16 > LCompleteCells) or LIsPinned[AIndex] or
       ((AOptions.CompleteBackingCells > 0) and
        (Int64(AIndex + 1) * 16 > AOptions.CompleteBackingCells)) or
       not AOptions.ProductionPlan.Solved or not AOptions.ProductionPlan.Enabled then Exit;
    First := PatternIndex(AIndex * 2);
    Second := PatternIndex(AIndex * 2 + 1);
    if (First < 0) or (Second < 0) then Exit;
    Origin := AOptions.Grooves[First].Example;
    if (AOptions.Grooves[Second].Example.SourceId <> Origin.SourceId) or
       (AOptions.Grooves[Second].Example.SampleRate <> Origin.SampleRate) then Exit;

    { Couple learned two-bar harmonic/energy pockets into melodic answer preference }
    LHasPocketCue := False;
    LExpectContrast := False;
    LMatchPocket := -1;
    for PIdx := 0 to High(AOptions.TwoBarPockets) do
    begin
      if (DrumPatternSimilarity(AOptions.TwoBarPockets[PIdx].BarA, AOptions.Grooves[First]) >= 0.72) and
         (DrumPatternSimilarity(AOptions.TwoBarPockets[PIdx].BarB, AOptions.Grooves[Second]) >= 0.72) then
      begin
        LMatchPocket := PIdx;
        Break;
      end;
    end;
    if LMatchPocket >= 0 then
    begin
      if AOptions.TwoBarPockets[LMatchPocket].ChordMovementKnown then
      begin
        LHasPocketCue := True;
        LExpectContrast := AOptions.TwoBarPockets[LMatchPocket].ChordMoved or
          (Abs(Integer(AOptions.TwoBarPockets[LMatchPocket].LeadActiveB) -
               Integer(AOptions.TwoBarPockets[LMatchPocket].LeadActiveA)) >= 2);
      end
      else if Abs(Integer(AOptions.TwoBarPockets[LMatchPocket].LeadActiveB) -
                  Integer(AOptions.TwoBarPockets[LMatchPocket].LeadActiveA)) >= 2 then
      begin
        LHasPocketCue := True;
        LExpectContrast := True;
      end;
    end;

    Row := Default(TBackingPreferences);
    FillChar(LScores, SizeOf(LScores), 0);
    Mass := 0;
    Weighted := 0;
    Group := SlotGroup(AIndex);
    for K := 0 to LMotifCount - 1 do
    begin
      if (Group <> 0) and (LSlotGroup[K] <> Group) then Continue;
      Item := AOptions.LearnedMotifs.Motifs[K];
      if (Item.Weight <= 0) then Continue;
      Best := -1;
      Compatible := True;
      if (Item.ExampleCount >= 1) and (Item.ExampleCount <= MaximumMotifExamples) then
      begin
        for E := 0 to Item.ExampleCount - 1 do
          with Item.Examples[E] do
          begin
            if (SourceId <> Origin.SourceId) or (SampleRate <> Origin.SampleRate) then
            begin
              Compatible := False;
              Break;
            end;
            if (Backing.SplitFrame = 0) or not ValidMotifBacking(Item.Examples[E]) or
               ((Backing.Known and 255) = 0) or ((Backing.Known shr 8) = 0) then Continue;
            BackingVotes(AOptions.Grooves[First], Backing, 0, A);
            BackingVotes(AOptions.Grooves[Second], Backing, 8, B);
            { Count cross-bar combinations from one occurrence. Never
              combine the best first half with a different second half. }
            if A * B <= Best then Continue;
            Best := A * B;
            Row[K].Example := E;
            Row[K].FirstMatches := A;
            Row[K].SecondMatches := B;
          end;
      end;
      if not Compatible then Continue;
      LPocketBonus := 0;
      if LHasPocketCue then
      begin
        LHasContrast := MotifHasSecondBarContrast(Item);
        if LHasContrast = LExpectContrast then
          LPocketBonus := 6;
      end;
      if (Best < 0) and (not LHasPocketCue) then Continue;
      if Best < 0 then Best := 0;
      LScores[K] := Best + LPocketBonus;
      Row[K].BaseWeight := LSlotWeights[K];
      if (AIndex < Length(LThemes)) and (LThemes[AIndex][K].Weight > 0) then
        Row[K].BaseWeight := LThemes[AIndex][K].Weight;
      Inc(Mass, Row[K].BaseWeight - 1);
      Inc(Weighted, (Row[K].BaseWeight - 1) * (1 + LScores[K]));
    end;
    if Weighted <= Mass then Exit;
    { Condition only this recording's share of this WFC domain. Keep
      every candidate positive, including with only one-sided evidence. }
    Prev := 0;
    Running := 0;
    for K := 0 to LMotifCount - 1 do
      with Row[K] do
        if BaseWeight > 0 then
        begin
          Inc(Running, (BaseWeight - 1) * (1 + LScores[K]));
          Next := (Running * Mass + Weighted div 2) div Weighted;
          Weight := 1 + Integer(Next - Prev);
          Prev := Next;
        end;
    LBacking[AIndex] := Row;
  end;

  procedure PrepareThemes;
  var
    First, Last: array[0..2] of Integer;
    Group, Index, K, J, E, Steps, Distinct, Pitch, Distance, Support: Integer;
    Seen: set of 0..11;
    Row: TThemePreferences;
    Eligible: array[0..MaximumLearnedMotifs - 1] of Boolean;
    Donor: array[0..MaximumLearnedMotifs - 1] of String;
    Mass, Weighted, Running, Prev, Next: Int64;

    procedure BalanceDonor(const ASlot: Integer);
    var
      N: Integer;
      function Sibling: Boolean;
      begin
        Result := Eligible[N] and (Donor[N] = Donor[ASlot]) and
          (AOptions.LearnedMotifs.Motifs[N].SourceTag = AOptions.LearnedMotifs.Motifs[ASlot].SourceTag);
      end;
    begin
      { One original observation plus evidence of a repeat. Keep one
        ticket per alternative and distribute the rest proportionally.
        Cumulative rounding conserves this donor's exact domain mass. }
      Mass := 0;
      Weighted := 0;
      for N := ASlot to LMotifCount - 1 do
        if Sibling then
          with Row[N] do
          begin
            Inc(Mass, BaseWeight - 1);
            Inc(Weighted, (BaseWeight - 1) * (1 + SupportSteps));
          end;
      Prev := 0;
      Running := 0;
      for N := ASlot to LMotifCount - 1 do
        if Sibling then
        begin
          Eligible[N] := False;
          if Weighted <= Mass then Continue;
          with Row[N] do
          begin
            Inc(Running, (BaseWeight - 1) * (1 + SupportSteps));
            Next := (Running * Mass + Weighted div 2) div Weighted;
            Weight := 1 + Integer(Next - Prev);
            Prev := Next;
          end;
        end;
    end;

  begin
    LThemes := nil;
    if AOptions.Opening.Enabled or (LMotifCount < 2) or (LAttempt >= 4) or
       not AOptions.ProductionPlan.Enabled or not AOptions.ProductionPlan.Solved then Exit;
    for Group := 0 to 2 do
    begin
      First[Group] := LPhraseCount;
      Last[Group] := -1;
    end;
    for Index := 0 to LPhraseCount - 1 do
      if ThemeEntry(Index) then
      begin
        Group := SlotGroup(Index);
        First[Group] := Min(First[Group], Index);
        Last[Group] := Index;
      end;
    { Do not draw weight from a different recording, even for two
      recordings bearing the same label. Leave mixed examples alone. }
    for K := 0 to LMotifCount - 1 do
      with AOptions.LearnedMotifs.Motifs[K] do
      begin
        Donor[K] := '';
        if (Weight <= 0) or (ExampleCount < 1) or (ExampleCount > MaximumMotifExamples) then Continue;
        Donor[K] := Examples[0].SourceId;
        for E := 1 to ExampleCount - 1 do
          if Examples[E].SourceId <> Donor[K] then Donor[K] := '';
      end;
    SetLength(LThemes, LPhraseCount);
    for Index := 0 to LPhraseCount - 1 do
    begin
      if not ThemeEntry(Index) then Continue;
      Group := SlotGroup(Index);
      { Use the measured gap as a minimum, not a copied arrangement.
        The paired entries must be in the same active WFC domain. }
      Distance := Max(Index - First[Group], Last[Group] - Index);
      if Distance < 2 then Continue;
      Row := Default(TThemePreferences);
      for K := 0 to LMotifCount - 1 do
      begin
        Eligible[K] := (Donor[K] <> '') and ((Group = 0) or (Group = LSlotGroup[K]));
        if not Eligible[K] then Continue;
        Row[K].BaseWeight := LSlotWeights[K];
        Row[K].Weight := LSlotWeights[K];
        for E := 0 to AOptions.LearnedMotifs.Motifs[K].ExampleCount - 1 do
          with AOptions.LearnedMotifs.Motifs[K].Examples[E] do
          begin
            if (Recurrence.Lag < 1) or (Recurrence.Lag > Distance) or
               (Recurrence.LeadMatches <= 8) or (Recurrence.LeadMatches > 16) then Continue;
            Seen := [];
            Distinct := 0;
            Steps := 0;
            for J := 0 to 15 do
              if J in Lead.Known then
              begin
                Pitch := Lead.Pitch[J] mod 12;
                Inc(Steps);
                if not (Pitch in Seen) then Inc(Distinct);
                Include(Seen, Pitch);
              end;
            { LeadMatches includes holds. Limit its influence to the
              number of actual source attacks with a moving contour. }
            Support := Min(Steps, Recurrence.LeadMatches);
            if (Distinct < 3) or (Support <= Row[K].SupportSteps) then Continue;
            Row[K].SupportSteps := Support;
            Row[K].SoundingSteps := ObservedSteps(K, E);
            Row[K].Example := E;
          end;
      end;
      for K := 0 to LMotifCount - 1 do
        if Eligible[K] then BalanceDonor(K);
      LThemes[Index] := Row;
    end;
  end;

  { Density collapses before the motif slot. Vote with the eligible
    distribution, never the subsequently drawn slot. Each recurring
    attack supports the nearest time budget, shared linearly between
    adjacent budgets. The existing donor-balanced weights scale the
    vote. A single candidate must not speak for the whole bank. }
  procedure ApplyThemeDensity(const AIndex: Integer);
  var
    D: TPhraseContourDensity;
    LMass, K, LowSteps, MidSteps, HighSteps, Span, N: Integer;
    LVotes: array[pcdSparseSing..pcdDrivingPeak] of Integer;
    LSupport: Integer;
  begin
    if (AIndex >= Length(LThemes)) or (LPinDens[AIndex] <> '') or
       AOptions.HasVocalTrack then Exit;
    LowSteps := PhraseDensityBudget(pcdSparseSing);
    MidSteps := PhraseDensityBudget(pcdLyricalHook);
    HighSteps := PhraseDensityBudget(pcdDrivingPeak);
    Span := (MidSteps - LowSteps) * (HighSteps - MidSteps);
    LMass := 0;
    for D := Low(LVotes) to High(LVotes) do LVotes[D] := 0;
    for K := 0 to LMotifCount - 1 do
      with LThemes[AIndex][K] do
      begin
        Inc(LMass, Weight);
        if SoundingSteps = 0 then Continue;
        N := Max(LowSteps, Min(SoundingSteps, HighSteps));
        if N <= MidSteps then
        begin
          LSupport := Weight * SupportSteps * (HighSteps - MidSteps);
          Inc(LVotes[pcdSparseSing], LSupport * (MidSteps - N));
          Inc(LVotes[pcdLyricalHook], LSupport * (N - LowSteps));
        end
        else
        begin
          LSupport := Weight * SupportSteps * (MidSteps - LowSteps);
          Inc(LVotes[pcdLyricalHook], LSupport * (HighSteps - N));
          Inc(LVotes[pcdDrivingPeak], LSupport * (N - MidSteps));
        end;
      end;
    if LMass = 0 then Exit;
    LMass := LMass * Span;
    SetLength(LCellW, 0);
    for D := Low(LVotes) to High(LVotes) do
      if LVotes[D] > 0 then
        with LThemeDensity[AIndex][D] do
        begin
          case D of
            pcdSparseSing: BaseWeight := LWSparse;
            pcdLyricalHook: BaseWeight := LWLyric;
            pcdDrivingPeak: BaseWeight := LWDrive;
          end;
          Weight := BaseWeight + (BaseWeight * LVotes[D] + LMass div 2) div LMass;
          if Weight = BaseWeight then Continue;
          SetLength(LCellW, Length(LCellW) + 1);
          LCellW[High(LCellW)] := MakeGraphValueWeight(PhraseDensityTokenName(D), Weight);
        end;
    if Length(LCellW) > 0 then LGraph.SetCellValueWeights(AIndex, 0, 0, LCellW);
  end;

  function CanSuggestReturn(const APhrase: Integer): Boolean;
  var
    LBar, LLag: Integer;
  begin
    Result := False;
    if not AOptions.Opening.Enabled or (AOptions.Opening.ReturnBar <> 0) then Exit;
    LLag := AOptions.Opening.HeadExample.Recurrence.Lag;
    if (LLag <= 0) or (APhrase < 2) or (APhrase mod LLag <> 0) or
       (APhrase * 16 + AOptions.Opening.PhraseEnd > LCompleteCells) or
       (LPinDens[APhrase] = 'cd_tacet') or
       ((LPinRole[APhrase] <> '') and (LPinRole[APhrase] <> 'phr_learned_motif') and
        (LPinRole[APhrase] <> 'phr_learned_var')) or PhraseHasArc(APhrase, pakDrop) then Exit;
    LBar := APhrase * 2;
    if not AOptions.ProductionPlan.Solved or (LBar >= Length(AOptions.ProductionPlan.Bars)) then Exit;
    with AOptions.ProductionPlan.Bars[LBar] do
      Result := (BarInSection = 0) and (SectionBlockIdx > 0) and (Section in [pskThemeA, pskThemeAVar]);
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

  LCompleteCells := AOptions.TotalCells;
  if LCompleteCells <= 0 then LCompleteCells := Int64(LBarCount) * 8;
  LReturnAt := -1;
  SetLength(LReturnW, LPhraseCount);
  if AOptions.Opening.Enabled then
  begin
    if (AOptions.Opening.Status <> gnsSolved) or
       ((LPinRole[0] <> '') and (LPinRole[0] <> 'phr_learned_motif')) or
       (LPinDens[0] = 'cd_tacet') then
      raise EArgumentException.Create('Opening guitar conflicts with phrase 0 role or silence lock');
    LPinRole[0] := 'phr_learned_motif';
    if LPinDens[0] = '' then LPinDens[0] := 'cd_lyrical_hook';
    if AOptions.Opening.ReturnBar > 0 then
    begin
      LReturnAt := (AOptions.Opening.ReturnBar - 1) div 2;
      if (LReturnAt <= 0) or (AOptions.Opening.ReturnBar mod 2 = 0) or
         (LReturnAt >= LPhraseCount) or
         (Int64(LReturnAt) * 16 + AOptions.Opening.PhraseEnd > LCompleteCells) then
        raise EArgumentException.Create('Hook return must fit a complete phrase in this chapter');
      if ((LPinRole[LReturnAt] <> '') and (LPinRole[LReturnAt] <> 'phr_learned_motif') and
          (LPinRole[LReturnAt] <> 'phr_learned_var')) or (LPinDens[LReturnAt] = 'cd_tacet') then
        raise EArgumentException.CreateFmt('Hook return at bar %d conflicts with role or silence lock',
          [AOptions.Opening.ReturnBar]);
      { A placement pin alone leaves the ending open. An explicit role
        still owns the choice between a replay and a variation. }
      if LPinRole[LReturnAt] = '' then
      begin
        if AOptions.Opening.DevelopAnswer and (Length(AOptions.Opening.Answers) > 0) then
          LPinRole[LReturnAt] := 'phr_learned_var'
        else LPinRole[LReturnAt] := 'phr_learned_motif';
      end;
      if LPinDens[LReturnAt] = '' then LPinDens[LReturnAt] := 'cd_lyrical_hook';
      LIsPinned[LReturnAt] := True;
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
    LWRiff := 1;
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
  GroupMotifSlots;
  LHasSectionForm := AOptions.ProductionPlan.Enabled and AOptions.ProductionPlan.Solved and
    (Length(AOptions.ProductionPlan.Bars) >= 12);
  LThemeASlot := -1;
  LContrastBSlot := -1;
  LPrimShift := 0;
  LPrimDelta := 0;
  LPrimStep := -1;
  LPrimOrigin := 'none';
  if LMotifCount > 0 then
  begin
    if AOptions.Opening.Enabled then
    begin
      LThemeASlot := AOptions.Opening.Head;
      LPrimOrigin := 'source_opening';
    end
    else
    begin
      LBestW := -1;
      for M := 0 to LMotifCount - 1 do
        if LSlotWeights[M] > LBestW then
        begin
          LBestW := LSlotWeights[M];
          LThemeASlot := M;
        end;
      if (LMotifCount >= 2) and (LBestW > 0) then
      begin
        { Seeded weighted draw over well-supported learned motifs so distinct
          seeds naturally compose around distinct hooks from the same musician
          without hardcoding any seed or genre rule. }
        LCandCount := 0;
        LCandTotalW := 0;
        LFloorW := Max(1, (LBestW * 35) div 100);
        for M := 0 to LMotifCount - 1 do
          if LSlotWeights[M] >= LFloorW then
          begin
            LCandSlots[LCandCount] := M;
            LCandWeights[LCandCount] := LSlotWeights[M];
            Inc(LCandTotalW, LSlotWeights[M]);
            Inc(LCandCount);
          end;
        while LCandCount < Min(3, LMotifCount) do
        begin
          LSecBestW := -1;
          LMIdx := -1;
          for M := 0 to LMotifCount - 1 do
          begin
            if LSlotWeights[M] <= 0 then Continue;
            LPinHit := False;
            for M2 := 0 to LCandCount - 1 do
              if LCandSlots[M2] = M then begin LPinHit := True; Break; end;
            if (not LPinHit) and (LSlotWeights[M] > LSecBestW) then
            begin
              LSecBestW := LSlotWeights[M];
              LMIdx := M;
            end;
          end;
          if LMIdx < 0 then Break;
          LCandSlots[LCandCount] := LMIdx;
          LCandWeights[LCandCount] := Max(1, LSecBestW);
          Inc(LCandTotalW, LCandWeights[LCandCount]);
          Inc(LCandCount);
        end;
        if (LCandCount >= 2) and (LCandTotalW > 0) then
        begin
          LDrawW := Integer(Mul32Wrap(Result.Seed xor $7F4A7C15, 2654435761) mod Cardinal(LCandTotalW));
          for M2 := 0 to LCandCount - 1 do
          begin
            if LDrawW < LCandWeights[M2] then
            begin
              LThemeASlot := LCandSlots[M2];
              Break;
            end;
            Dec(LDrawW, LCandWeights[M2]);
          end;
        end;
      end;
      { Phase F3+F7: compose a take-specific primary hook variation checked via
        CompareHookPhrases to avoid exact/transposed source copies when legal
        alternatives exist, or honestly report limited_vocabulary. }
      if (LThemeASlot >= 0) and (LThemeASlot < Length(AOptions.LearnedMotifs.Motifs)) then
        TryComposeOriginalHookVariation(AOptions.LearnedMotifs.Motifs[LThemeASlot],
          Result.Seed, LPrimShift, LPrimDelta, LPrimStep, LPrimOrigin);
    end;
    if LMotifCount >= 2 then
    begin
      { Choose a distinct contrasting motif for Contrast B sections, breaking
        near-ties deterministically from Result.Seed so different seeds explore
        contrasting source ideas while keeping LContrastBSlot <> LThemeASlot. }
      LSecBestW := -1;
      for M := 0 to LMotifCount - 1 do
      begin
        if M = LThemeASlot then Continue;
        LMW := LSlotWeights[M] +
          Integer(Mul32Wrap(Result.Seed xor Cardinal(M * 1664525 + 1013904223), 2654435761) mod 180);
        if LMW > LSecBestW then
        begin
          LSecBestW := LMW;
          LContrastBSlot := M;
        end;
      end;
    end;
  end;
  Result.PrimaryHookSlot := LThemeASlot;
  Result.ContrastHookSlot := LContrastBSlot;
  Result.PrimaryHookOrigin := LPrimOrigin;
  Result.PrimaryHookContourShift := LPrimShift;
  Result.PrimaryHookEndingDelta := LPrimDelta;
  Result.PrimaryHookVarStep := LPrimStep;
  if AOptions.Opening.Enabled and ((AOptions.Opening.Head < 0) or
     (AOptions.Opening.Head >= LMotifCount)) then
    raise EArgumentException.Create('Opening motif is missing from the phrase graph');
  LSlotMass := 0;
  for M := 0 to LMotifCount - 1 do
    if M <> AOptions.Opening.Head then
      Inc(LSlotMass, LSlotWeights[M]);
  for P := 0 to LPhraseCount - 1 do
    if CanSuggestReturn(P) then
      with AOptions.Opening.HeadExample.Recurrence do
        LReturnW[P] := Max(1, (LSlotMass * Matches) div Max(1, 16 - Matches));

  LSolved := False;
  SetLength(Result.Phrases, LPhraseCount);

  for LAttempt := 0 to 7 do
  begin
    LTrySeed := TGraphSeed(Max(1, Integer((Result.Seed xor Mul32Wrap(Cardinal(LAttempt), 2654435761)) and $7FFFFFFF)));
    PrepareThemes;
    LBacking := nil;
    SetLength(LBacking, LPhraseCount);
    LThemeDensity := nil;
    SetLength(LThemeDensity, Length(LThemes));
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
        else if LHasLearnedMotifs then
        begin
          { Compare source ideas in the slot pass. Keep authored phrases
            available by explicit pin, even during a relaxed solve. }
          if LHasDrop then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_native_follow'])
          else if LHasPeak then
            LGraph.SetAllowedValues(P, 0, 0,
              ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow'])
          else
            LGraph.SetAllowedValues(P, 0, 0,
              ['phr_learned_motif', 'phr_learned_var', 'phr_native_follow', 'phr_breath']);
        end
        else if LAttempt >= 4 then
          LGraph.SetAllowedValues(P, 0, 0, LAllRoles)
        else if LIsAcoustic then
        begin
          if LHasDrop then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_native_follow', 'phr_call_resp'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_native_follow', 'phr_motif_a', 'phr_motif_a_var', 'phr_call_resp', 'phr_breath']);
        end
        else if LHasDrop then
        begin
          if LIsSpaciousBlues then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_blues_vocal', 'phr_call_resp'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_call_resp']);
        end
        else if LIsSpaciousBlues then
        begin
          if (P = 0) and LHasIntro then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_blues_vocal', 'phr_call_resp'])
          else if LHasPeak then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_blues_vocal', 'phr_solo_flurry', 'phr_motif_b'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_blues_vocal', 'phr_call_resp', 'phr_solo_flurry', 'phr_breath', 'phr_motif_a']);
        end
        else if LIsRock then
        begin
          if (P = 0) and LHasIntro then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_breath', 'phr_riff_unison', 'phr_call_resp'])
          else if LHasPeak then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_solo_flurry', 'phr_blues_vocal', 'phr_motif_b', 'phr_riff_unison', 'phr_breath'])
          else if LHasGuitar then
            LGraph.SetAllowedValues(P, 0, 0, ['phr_riff_unison', 'phr_blues_vocal', 'phr_solo_flurry', 'phr_breath', 'phr_motif_a', 'phr_call_resp'])
          else
            LGraph.SetAllowedValues(P, 0, 0, ['phr_riff_unison', 'phr_blues_vocal', 'phr_motif_a', 'phr_call_resp', 'phr_breath']);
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

        { At a supported section boundary the phrase role and slot must
          agree to play the generated hook. Both choices remain open. }
        LThemeGain := 0;
        LThemeMass := 0;
        LMaxSounding := 0;
        if (P < Length(LThemes)) and (LPinRole[P] = '') then
          for M := 0 to LMotifCount - 1 do
            with LThemes[P][M] do
            begin
              Inc(LThemeMass, BaseWeight);
              if Weight > BaseWeight then
              begin
                Inc(LThemeGain, Weight - BaseWeight);
                if SoundingSteps > LMaxSounding then LMaxSounding := SoundingSteps;
              end;
            end;
        if LThemeGain > 0 then
        begin
          { When a section boundary has strong measured theme support (high
            sounding occupancy in an active corpus), downweight phr_breath while
            keeping it open for explicit pins, drops, outros, and sparse corpora. }
          if (not LHasDrop) and (PhraseSectionKind(P) <> pskOutro) and
             (LMaxSounding >= 8) and (AOptions.LearnedMotifs.MeanBreathSteps < 6.0) then
          begin
            SetLength(LCellW, 3);
            LCellW[0] := MakeGraphValueWeight('phr_learned_motif', LWLearned + LWLearned * LThemeGain div LThemeMass);
            LCellW[1] := MakeGraphValueWeight('phr_learned_var', LWLearnedVar + LWLearnedVar * LThemeGain div LThemeMass);
            LCellW[2] := MakeGraphValueWeight('phr_breath', Max(1, LWBreath div 6));
          end
          else
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('phr_learned_motif', LWLearned + LWLearned * LThemeGain div LThemeMass);
            LCellW[1] := MakeGraphValueWeight('phr_learned_var', LWLearnedVar + LWLearnedVar * LThemeGain div LThemeMass);
          end;
          LGraph.SetCellValueWeights(P, 0, 0, LCellW);
        end
        else if (LReturnW[P] > 0) and (LPinRole[P] = '') then
        begin
          SetLength(LCellW, 2);
          with AOptions.Opening.HeadExample.Recurrence do
          begin
            LCellW[0] := MakeGraphValueWeight('phr_learned_motif', Max(1, LWLearned * Matches));
            LCellW[1] := MakeGraphValueWeight('phr_learned_var', Max(1, LWLearnedVar * Matches));
          end;
          LGraph.SetCellValueWeights(P, 0, 0, LCellW);
        end
        else if (LAttempt < 4) and (LPinRole[P] = '') and LHasSectionForm and
                PhraseIsHookReturn(P) and (not LHasDrop) then
        begin
          { Returning Theme A section after Contrast B/Break carries explicit
            returning-hook variation (phr_learned_var / phr_motif_a_var). }
          SetLength(LCellW, 2);
          if LHasLearnedMotifs then
          begin
            LCellW[0] := MakeGraphValueWeight('phr_learned_var', Max(28, LWLearnedVar * 4));
            LCellW[1] := MakeGraphValueWeight('phr_learned_motif', Max(10, LWLearned));
          end
          else
          begin
            LCellW[0] := MakeGraphValueWeight('phr_motif_a_var', Max(24, LWAVar * 4));
            LCellW[1] := MakeGraphValueWeight('phr_motif_a', Max(10, LWA * 2));
          end;
          LGraph.SetCellValueWeights(P, 0, 0, LCellW);
        end
        else if (LAttempt < 4) and (LPinRole[P] = '') and LHasSectionForm and
                (PhraseSectionKind(P) = pskOutro) and (P = LPhraseCount - 1) and
                (LPhraseCount >= 4) then
        begin
          SetLength(LCellW, 2);
          LCellW[0] := MakeGraphValueWeight('phr_breath', Max(16, LWBreath * 3));
          if LHasLearnedMotifs then
            LCellW[1] := MakeGraphValueWeight('phr_learned_var', Max(8, LWLearnedVar))
          else
            LCellW[1] := MakeGraphValueWeight('phr_motif_a_var', Max(8, LWAVar));
          LGraph.SetCellValueWeights(P, 0, 0, LCellW);
        end
        else if (LAttempt < 4) and (LPinRole[P] = '') and LHasFillBig then
        begin
          SetLength(LCellW, 2);
          LCellW[0] := MakeGraphValueWeight('phr_breath', Max(12, LWBreath * 4));
          if LHasLearnedMotifs then
            LCellW[1] := MakeGraphValueWeight('phr_native_follow', LWNative)
          else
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
        ApplyThemeDensity(P);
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
            LMW := LSlotWeights[M];
            if (LMotifCount >= 3) and not ((LReturnAt = 1) and (M = AOptions.Opening.Head)) then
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
          { Short takes can miss all shared motion in a mixed bank. Spread
            the two domains over the phrase lattice with a seeded offset.
            WFC still chooses slots and permits silence. Relax the split first
            if it conflicts with a pin or a no-repeat rule. }
          if AOptions.Opening.Enabled and ((P = 0) or (P = LReturnAt)) then
            LGraph.SetAllowedValues(P, 0, 0, [LActiveMotifs[AOptions.Opening.Head]])
          else if LReturnW[P] > 0 then
          begin
            LGraph.SetAllowedValues(P, 0, 0, LAllMotifs);
            SetLength(LCellW, 1);
            LCellW[0] := MakeGraphValueWeight(LActiveMotifs[AOptions.Opening.Head], LReturnW[P]);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end
          else
          begin
            LSecKind := PhraseSectionKind(P);
            if (LAttempt < 4) and LHasSectionForm and PhraseIsSectionEntry(P) and
               (((LSecKind in [pskThemeA, pskThemeAVar]) and (LThemeASlot >= 0)) or
                ((LSecKind = pskContrastB) and (LContrastBSlot >= 0))) then
            begin
              { Anchor section-entry phrase to the section's learned motif identity
                via native WFC AC-3 propagation (preserving 'm_none' for tacet/breath)
                so the preceding phrase never collides with the incoming section hook;
                relaxes to weighted LAllMotifs on LAttempt >= 2 if needed. }
              if LAttempt < 2 then
              begin
                if LSecKind in [pskThemeA, pskThemeAVar] then
                  LGraph.SetAllowedValues(P, 0, 0, [LActiveMotifs[LThemeASlot], 'm_none'])
                else
                  LGraph.SetAllowedValues(P, 0, 0, [LActiveMotifs[LContrastBSlot], 'm_none']);
              end
              else
                LGraph.SetAllowedValues(P, 0, 0, LAllMotifs);
              PrepareBacking(P);
              SetLength(LCellW, 0);
              for M := 0 to LMotifCount - 1 do
              begin
                LMW := LBacking[P][M].Weight;
                if (LMW = 0) and (P < Length(LThemes)) then LMW := LThemes[P][M].Weight;
                if LMW <= 0 then LMW := LSlotWeights[M];
                if (LSecKind in [pskThemeA, pskThemeAVar]) and (M = LThemeASlot) then
                  LMW := Max(4000, LMW * 4)
                else if (LSecKind = pskContrastB) and (M = LContrastBSlot) then
                  LMW := Max(4000, LMW * 4)
                else if (LSecKind = pskContrastB) and (M = LThemeASlot) then
                  LMW := Max(1, LMW div 3);
                if (LMW <= 0) or (LMW = LSlotWeights[M]) then Continue;
                SetLength(LCellW, Length(LCellW) + 1);
                LCellW[High(LCellW)] := MakeGraphValueWeight(LActiveMotifs[M], LMW);
              end;
              if Length(LCellW) > 0 then LGraph.SetCellValueWeights(P, 0, 0, LCellW);
            end
            else
            begin
              case SlotGroup(P) of
                1: LGraph.SetAllowedValues(P, 0, 0, LLinked);
                2: LGraph.SetAllowedValues(P, 0, 0, LIndependent);
              else
                if LAttempt < 4 then LGraph.SetAllowedValues(P, 0, 0, LAllMotifs)
                else LGraph.SetAllowedValues(P, 0, 0, LActiveMotifs);
              end;
              PrepareBacking(P);
              SetLength(LCellW, 0);
              for M := 0 to LMotifCount - 1 do
              begin
                LMW := LBacking[P][M].Weight;
                if (LMW = 0) and (P < Length(LThemes)) then LMW := LThemes[P][M].Weight;
                if (LMW <= 0) or (LMW = LSlotWeights[M]) then Continue;
                SetLength(LCellW, Length(LCellW) + 1);
                LCellW[High(LCellW)] := MakeGraphValueWeight(LActiveMotifs[M], LMW);
              end;
              if Length(LCellW) > 0 then LGraph.SetCellValueWeights(P, 0, 0, LCellW);
            end;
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
          if LHasSectionForm then
          begin
            { Phase F4: connect solved macro_section decisions to register_arc
              WFC cell weights while preserving all legal register options. }
            case PhraseSectionKind(P) of
              pskIntro:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('reg_low', 14);
                LCellW[1] := MakeGraphValueWeight('reg_mid', 12);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
              pskThemeA:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('reg_mid', 14);
                LCellW[1] := MakeGraphValueWeight('reg_climb', 10);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
              pskContrastB:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('reg_climb', 14);
                LCellW[1] := MakeGraphValueWeight('reg_climax', 16);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
              pskBreak:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('reg_low', 14);
                LCellW[1] := MakeGraphValueWeight('reg_settle', 14);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
              pskThemeAVar:
              begin
                SetLength(LCellW, 3);
                LCellW[0] := MakeGraphValueWeight('reg_climb', 12);
                LCellW[1] := MakeGraphValueWeight('reg_climax', 14);
                LCellW[2] := MakeGraphValueWeight('reg_mid', 10);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
              pskOutro:
              begin
                SetLength(LCellW, 2);
                LCellW[0] := MakeGraphValueWeight('reg_settle', 16);
                LCellW[1] := MakeGraphValueWeight('reg_low', 12);
                LGraph.SetCellValueWeights(P, 0, 0, LCellW);
              end;
            end;
          end
          else if P = 0 then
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
          LIsFinalPhrase := (P = LPhraseCount - 1);
          LIsPenultPhrase := (LPhraseCount >= 3) and (P = LPhraseCount - 2);
          LIsExitPhrase := PhraseIsSectionExit(P);
          if (P = 0) then
          begin
            SetLength(LCellW, 1);
            LCellW[0] := MakeGraphValueWeight('cad_anchor', 14);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end
          else if LIsFinalPhrase and (LPhraseCount >= 3) then
          begin
            { Complete compositions resolve harmonically onto cad_anchor at the
              ending instead of looping back via cad_turnaround! }
            if (LAttempt < 2) and LHasSectionForm and (PhraseSectionKind(P) = pskOutro) then
              LGraph.SetAllowedValues(P, 0, 0, ['cad_anchor'])
            else
            begin
              SetLength(LCellW, 2);
              LCellW[0] := MakeGraphValueWeight('cad_anchor', 28);
              LCellW[1] := MakeGraphValueWeight('cad_move', 4);
              LGraph.SetCellValueWeights(P, 0, 0, LCellW);
            end;
          end
          else if LIsPenultPhrase or LIsExitPhrase or ((P mod 4) = 3) then
          begin
            SetLength(LCellW, 2);
            LCellW[0] := MakeGraphValueWeight('cad_turnaround', 18);
            LCellW[1] := MakeGraphValueWeight('cad_lift', 10);
            LGraph.SetCellValueWeights(P, 0, 0, LCellW);
          end;
        end;
      end;

      LSolveOpts := DefaultGraphSolveOptions;
      LSolveOpts.MaxBacktracks := 320;
      if LGraph.TrySolve(LSolveOpts, LReport) then
      begin
        LReturnOrd := 0;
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
          if P < Length(LThemes) then
          begin
            Result.Phrases[P].Theme := LThemes[P];
            Result.Phrases[P].ThemeDensity := LThemeDensity[P];
          end;
          if B1 < Length(AOptions.ProductionPlan.Bars) then
          begin
            Result.Phrases[P].Backing := LBacking[P];
            Result.Phrases[P].BackingFirst := AOptions.ProductionPlan.Bars[B0].GroovePatternIndex;
            Result.Phrases[P].BackingSecond := AOptions.ProductionPlan.Bars[B1].GroovePatternIndex;
          end;
          if AOptions.ProductionPlan.Enabled and (B0 < Length(AOptions.ProductionPlan.Bars)) then
            Result.Phrases[P].SectionToken := AOptions.ProductionPlan.Bars[B0].SectionToken
          else
            Result.Phrases[P].SectionToken := '';
          Result.Phrases[P].ReturnWeight := LReturnW[P];
          Result.Phrases[P].ReturnSuggested := LReturnW[P] > 0;
          Result.Phrases[P].ReturnPinned := LReturnAt = P;
          Result.Phrases[P].PlaysHook := AOptions.Opening.Enabled and
            ((P = 0) or ((AOptions.Opening.ReturnBar <> -1) and
             (P * 16 + AOptions.Opening.PhraseEnd <= LCompleteCells))) and
            (Result.Phrases[P].Role in [prLearnedMotif, prLearnedVar]) and
            (Result.Phrases[P].MotifSlot = AOptions.Opening.Head) and
            (Result.Phrases[P].Density <> pcdTacet);
          LIsReturnPhrase := (Result.Phrases[P].PlaysHook and (P > 0)) or
            (LHasSectionForm and PhraseIsHookReturn(P) and
             (Result.Phrases[P].Density <> pcdTacet) and
             (((LThemeASlot >= 0) and (Result.Phrases[P].MotifSlot = LThemeASlot)) or
              (Result.Phrases[P].Role in [prLearnedVar, prMotifAVar])));
          Result.Phrases[P].IsHookReturn := LIsReturnPhrase;
          Result.Phrases[P].VariationContourShift := 0;
          Result.Phrases[P].VariationEndingDelta := 0;
          Result.Phrases[P].VariationStep := -1;
          if LIsReturnPhrase and (Result.Phrases[P].Role in [prLearnedVar, prMotifAVar]) and
             (Result.Phrases[P].MotifSlot >= 0) and
             (Result.Phrases[P].MotifSlot < Length(AOptions.LearnedMotifs.Motifs)) then
          begin
            Inc(LReturnOrd);
            if TryBuildMotifVariationStep(AOptions.LearnedMotifs.Motifs[Result.Phrases[P].MotifSlot],
              Result.Seed xor Cardinal(P * 7919), LReturnOrd, LVarShift, LVarDelta, LVarStep) then
            begin
              { When an automatic take composed its own primary hook, ensure the
                returning phrase develops FROM that hook with a distinct cadence
                rather than snapping back to the raw source ending. }
              if (not AOptions.Opening.Enabled) and (LPrimStep >= 0) and
                 (Result.Phrases[P].MotifSlot = LThemeASlot) and
                 (LVarShift = LPrimShift) and (LVarDelta = LPrimDelta) then
              begin
                if LVarDelta > 0 then LVarDelta := -LVarDelta
                else if LVarDelta < 0 then LVarDelta := -LVarDelta
                else LVarDelta := 2;
              end;
              Result.Phrases[P].VariationContourShift := LVarShift;
              Result.Phrases[P].VariationEndingDelta := LVarDelta;
              Result.Phrases[P].VariationStep := LVarStep;
            end;
          end
          else if (not AOptions.Opening.Enabled) and (not Result.Phrases[P].PlaysHook) and
                  (LPrimStep >= 0) and (Result.Phrases[P].MotifSlot = LThemeASlot) and
                  (Result.Phrases[P].Role in [prLearnedMotif, prLearnedVar]) and
                  (Result.Phrases[P].Density <> pcdTacet) then
          begin
            { Carry this take's composed original primary hook identity across
              initial Theme A statements so the song establishes and repeats its
              own hook instead of cloning the raw source motif verbatim. }
            Result.Phrases[P].VariationContourShift := LPrimShift;
            Result.Phrases[P].VariationEndingDelta := LPrimDelta;
            Result.Phrases[P].VariationStep := LPrimStep;
          end;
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
      else if LHasLearnedMotifs then LRoleTok := 'phr_native_follow'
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
    Result.Fallback := True;
  end;

  Result.SearchStatus := LReport.Status;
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
