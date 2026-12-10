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

unit pythian.wfc.rhythm.lattice;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production;

const
  WfcRhythmLatticeSteps = 8;
  WfcRhythmLatticeLanes = 4; // Y=0 BassRhythm, Y=1 Kick, Y=2 Snare/Tom, Y=3 Hat/Cymbal

type
  TRhythmBassToken = (
    rbtRest,
    rbtHold,
    rbtRoot,
    rbtAccent
  );

  TRhythmKickToken = (
    rktRest,
    rktSoft,
    rktAnchor,
    rktAccent
  );

  TRhythmSnareToken = (
    rstRest,
    rstGhost,
    rstBackbeat,
    rstRim,
    rstTomHi,
    rstTomMid,
    rstTomFloor
  );

  TRhythmHatToken = (
    rhtRest,
    rhtClosed,
    rhtRide,
    rhtOpen,
    rhtCrash,
    rhtAux
  );

  TRhythmSubdivisionMode = (
    rsmStraight8,
    rsmStraight16,
    rsmTriplet3,
    rsmTripletOffbeat,
    rsmGallop,
    rsmReverseGallop,
    rsmOffbeatSkank,
    rsmSextuplet6
  );

  { Input request for Graph 4 — a genuine 2D Linked Rhythm-Section WFC Lattice
    (Width=8 steps x Height=4 coupled lanes: Bass <-> Kick <-> Snare/Tom <-> Hat).
    All probabilities and mined patterns come universally from Graph 1, Graph 2
    (7-pass production plan), TLearnedProductionCorpus and TAcousticProfile —
    zero genre-hardcoded groove branches. }
  TRhythmBarRequest = record
    Seed: Cardinal;
    GlobalBarIndex: Int64;
    BarIndex: Integer;
    BarPlan: TProductionBarPlan;
    Profile: TAcousticProfile;
    Learned: TLearnedProductionCorpus;
    HasLearnedGroove: Boolean;
    CorpusIsHalfTime: Boolean;
    PrevBarWasFillBig: Boolean;
    SectionEntry: Boolean;
    AllowBass: Boolean;
    AllowKick: Boolean;
    AllowSnare: Boolean;
    AllowHat: Boolean;
    AllowCrash: Boolean;
    AllowToms: Boolean;
    IsRockTrack: Boolean;
    IsSoloBreathBar: Boolean;
    IsTurnaroundBar: Boolean;
    DrumScale: Double;
    AuxPerc: TOrchestrationAuxKind;
    Graph1DrumVotes: array[0..2, 0..7] of Boolean;
    Graph1BassVotes: array[0..7] of Boolean;
    { Optional sub-bar column pins for Multi-Scale WFC Evolution:
      when HasPinnedSteps is True, any step SX with PinnedSteps[SX]=True locks
      all 4 vertical lanes (Bass, Kick, Snare/Tom, Hat) to Pinned*[SX], letting
      vendor/wfc 2D propagation fill only the carved/unpinned columns cleanly. }
    HasPinnedSteps: Boolean;
    PinnedSteps: array[0..7] of Boolean;
    PinnedBass: array[0..7] of TRhythmBassToken;
    PinnedKick: array[0..7] of TRhythmKickToken;
    PinnedSnare: array[0..7] of TRhythmSnareToken;
    PinnedHat: array[0..7] of TRhythmHatToken;
  end;

  TRhythmBarSolution = record
    Solved: Boolean;
    AttemptUsed: Integer;
    Backtracks: Integer;
    GraphShape: String;
    Bass: array[0..7] of TRhythmBassToken;
    Kick: array[0..7] of TRhythmKickToken;
    Snare: array[0..7] of TRhythmSnareToken;
    Hat: array[0..7] of TRhythmHatToken;
    KickCount: Integer;
    SnareMainCount: Integer;
    SnareGhostCount: Integer;
    TomCount: Integer;
    HatCount: Integer;
    OpenHatCount: Integer;
    CrashCount: Integer;
    AuxCount: Integer;
    BassAttackCount: Integer;
    LimbCollisions: Integer;
    BassKickLockedCount: Integer;
    { Universal sub-beat division & meter mode solved from Profile/Corpus/BarPlan }
    SubMode: TRhythmSubdivisionMode;
    MeterNumerator: Integer;
    TripletFeel01: Double;
    Syncopation01: Double;
    GallopFeel01: Double;
    RhythmicRest01: Double;
  end;

function DefaultRhythmBarRequest: TRhythmBarRequest;
procedure PopulateRhythmBarPins(var AReq: TRhythmBarRequest;
  const ASol: TRhythmBarSolution; const APinSteps: array of Boolean);
function RhythmBassTokenName(const AToken: TRhythmBassToken): String;
function RhythmKickTokenName(const AToken: TRhythmKickToken): String;
function RhythmSnareTokenName(const AToken: TRhythmSnareToken): String;
function RhythmHatTokenName(const AToken: TRhythmHatToken): String;
function RhythmSubdivisionModeName(const AMode: TRhythmSubdivisionMode): String;

{ Solves Graph 4 for one 8-step bar across 4 vertically coupled rhythm lanes:
    Y=0: BassRhythm  (b_rest, b_hold, b_root, b_accent)
    Y=1: Kick        (k_rest, k_soft, k_anchor, k_accent)
    Y=2: Snare / Tom (s_rest, s_ghost, s_backbeat, s_rim, s_tom_hi, s_tom_mid, s_tom_floor)
    Y=3: Hat / Cymbal (h_rest, h_closed, h_ride, h_open, h_crash)
  Enforces 2D vertical & horizontal WFC rules (tom-clears-hat limb realism,
  open-hat physical choke, descending tom roll contour, bass-kick accent lock,
  anti-machine-gun snare spacing) + per-cell learned corpus SetCellValueWeights
  + exact per-voice RequireValueQuota density conservation. Portable native + pas2js. }
function SolveWfcRhythmBar(const AReq: TRhythmBarRequest): TRhythmBarSolution;

implementation

uses
  Math;

const
  CBassTokens: array[TRhythmBassToken] of String = (
    'b_rest', 'b_hold', 'b_root', 'b_accent'
  );
  CKickTokens: array[TRhythmKickToken] of String = (
    'k_rest', 'k_soft', 'k_anchor', 'k_accent'
  );
  CSnareTokens: array[TRhythmSnareToken] of String = (
    's_rest', 's_ghost', 's_backbeat', 's_rim',
    's_tom_hi', 's_tom_mid', 's_tom_floor'
  );
  CHatTokens: array[TRhythmHatToken] of String = (
    'h_rest', 'h_closed', 'h_ride', 'h_open', 'h_crash', 'h_aux'
  );

function Clamp01(const AValue: Double): Double;
begin
  if (AValue <= 0.0) or IsNan(AValue) then Result := 0.0
  else if (AValue >= 1.0) or IsInfinite(AValue) then Result := 1.0
  else Result := AValue;
end;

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

function HashMix32(const AValue: Cardinal): Cardinal;
var
  X: Cardinal;
begin
  X := AValue;
  X := X xor (X shr 16);
  X := Mul32Wrap(X, $7FEB352D);
  X := X xor (X shr 15);
  X := Mul32Wrap(X, $846CA68B);
  X := X xor (X shr 16);
  Result := X;
end;

function DefaultRhythmBarRequest: TRhythmBarRequest;
begin
  Result := Default(TRhythmBarRequest);
  Result.Seed := 1;
  Result.Profile := DefaultAcousticProfile;
  Result.Learned := DefaultLearnedProductionCorpus;
  Result.DrumScale := 1.0;
  Result.AllowBass := True;
  Result.AllowKick := True;
  Result.AllowSnare := True;
  Result.AllowHat := True;
  Result.AllowCrash := True;
  Result.AllowToms := True;
end;

procedure PopulateRhythmBarPins(var AReq: TRhythmBarRequest;
  const ASol: TRhythmBarSolution; const APinSteps: array of Boolean);
var
  S: Integer;
  LAny: Boolean;
begin
  LAny := False;
  for S := 0 to 7 do
  begin
    if (S <= High(APinSteps)) and APinSteps[S] then
    begin
      AReq.PinnedSteps[S] := True;
      LAny := True;
    end
    else
      AReq.PinnedSteps[S] := False;
    AReq.PinnedBass[S] := ASol.Bass[S];
    AReq.PinnedKick[S] := ASol.Kick[S];
    AReq.PinnedSnare[S] := ASol.Snare[S];
    AReq.PinnedHat[S] := ASol.Hat[S];
  end;
  AReq.HasPinnedSteps := LAny;
end;

function RhythmBassTokenName(const AToken: TRhythmBassToken): String;
begin
  Result := CBassTokens[AToken];
end;

function RhythmKickTokenName(const AToken: TRhythmKickToken): String;
begin
  Result := CKickTokens[AToken];
end;

function RhythmSnareTokenName(const AToken: TRhythmSnareToken): String;
begin
  Result := CSnareTokens[AToken];
end;

function RhythmHatTokenName(const AToken: TRhythmHatToken): String;
begin
  Result := CHatTokens[AToken];
end;

function RhythmSubdivisionModeName(const AMode: TRhythmSubdivisionMode): String;
begin
  case AMode of
    rsmStraight8:      Result := 'straight-8';
    rsmStraight16:     Result := 'straight-16';
    rsmTriplet3:       Result := 'triplet-3';
    rsmTripletOffbeat: Result := 'triplet-offbeat';
    rsmGallop:         Result := 'gallop';
    rsmReverseGallop:  Result := 'reverse-gallop';
    rsmOffbeatSkank:   Result := 'offbeat-skank';
    rsmSextuplet6:     Result := 'sextuplet-6';
  end;
end;

function ParseBassToken(const AVal: String): TRhythmBassToken;
var
  T: TRhythmBassToken;
begin
  Result := rbtRest;
  for T := Low(TRhythmBassToken) to High(TRhythmBassToken) do
    if CBassTokens[T] = AVal then Exit(T);
end;

function ParseKickToken(const AVal: String): TRhythmKickToken;
var
  T: TRhythmKickToken;
begin
  Result := rktRest;
  for T := Low(TRhythmKickToken) to High(TRhythmKickToken) do
    if CKickTokens[T] = AVal then Exit(T);
end;

function ParseSnareToken(const AVal: String): TRhythmSnareToken;
var
  T: TRhythmSnareToken;
begin
  Result := rstRest;
  for T := Low(TRhythmSnareToken) to High(TRhythmSnareToken) do
    if CSnareTokens[T] = AVal then Exit(T);
end;

function ParseHatToken(const AVal: String): TRhythmHatToken;
var
  T: TRhythmHatToken;
begin
  Result := rhtRest;
  for T := Low(TRhythmHatToken) to High(TRhythmHatToken) do
    if CHatTokens[T] = AVal then Exit(T);
end;

procedure ComputeSolutionMetrics(var ASol: TRhythmBarSolution);
var
  S: Integer;
begin
  ASol.KickCount := 0;
  ASol.SnareMainCount := 0;
  ASol.SnareGhostCount := 0;
  ASol.TomCount := 0;
  ASol.HatCount := 0;
  ASol.OpenHatCount := 0;
  ASol.CrashCount := 0;
  ASol.AuxCount := 0;
  ASol.BassAttackCount := 0;
  ASol.LimbCollisions := 0;
  ASol.BassKickLockedCount := 0;

  for S := 0 to 7 do
  begin
    if ASol.Kick[S] <> rktRest then Inc(ASol.KickCount);
    if ASol.Snare[S] in [rstBackbeat, rstRim] then Inc(ASol.SnareMainCount)
    else if ASol.Snare[S] = rstGhost then Inc(ASol.SnareGhostCount)
    else if ASol.Snare[S] in [rstTomHi, rstTomMid, rstTomFloor] then Inc(ASol.TomCount);
    if ASol.Hat[S] <> rhtRest then Inc(ASol.HatCount);
    if ASol.Hat[S] = rhtOpen then Inc(ASol.OpenHatCount);
    if ASol.Hat[S] = rhtCrash then Inc(ASol.CrashCount);
    if ASol.Hat[S] = rhtAux then Inc(ASol.AuxCount);
    if ASol.Bass[S] in [rbtRoot, rbtAccent] then Inc(ASol.BassAttackCount);

    if (ASol.Snare[S] in [rstTomHi, rstTomMid, rstTomFloor]) and (ASol.Hat[S] <> rhtRest) then
      Inc(ASol.LimbCollisions);
    if (ASol.Kick[S] in [rktAnchor, rktAccent]) and (ASol.Bass[S] in [rbtRoot, rbtAccent]) then
      Inc(ASol.BassKickLockedCount);
  end;
end;

function SolveWfcRhythmBar(const AReq: TRhythmBarRequest): TRhythmBarSolution;
var
  LGraph: TGraph;
  LOpts: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LBarHash, LStepHash: Cardinal;
  S, LAttempt, LPatIdx, LFillPatIdx: Integer;
  LMaxProb, LMeanProb, LMeasDens: array[0..2] of Double;
  LStepScore: array[0..2, 0..7] of Double;
  LBassScore: array[0..7] of Double;
  LTargetKick, LTargetMainSnare, LTargetGhostSnare, LTargetHat: Integer;
  LWantCrash, LWantOpenHat, LWantRide, LWantRim: Boolean;
  LUseCorpusGroove, LIsDrop, LIsSparseIntro, LIsHalfTimeTransform, LIsDoubleTimeTransform: Boolean;
  LIsFillLight, LIsFillBig, LIsFlatCurve, LIsBeat1SnareOutlier: Boolean;
  LSolvedSubMode: TRhythmSubdivisionMode;
  LSolvedRest01: Double;
  LHasCorePat, LHasFillPat, LAllowRimStep: Boolean;
  LDynContrast, LCymWash, LScaleDens, LContrast, LProbScore, LGhostSum, LMaxBassProb: Double;
  LPat, LFillPat: TLearnedDrumPattern;
  LAllBass, LAllKick, LAllSnare, LAllHat: TGraphValues;
  LNonTomSnare, LNonCrashHat, LNonOpenHat, LActiveBass: TGraphValues;
  LCellDom: TGraphValues;
  LCellW: TGraphValueWeights;

  function MakeGV(const AItems: array of String): TGraphValues;
  var
    K: Integer;
  begin
    Result := nil;
    SetLength(Result, Length(AItems));
    for K := 0 to High(AItems) do Result[K] := AItems[K];
  end;

  function ClampW(const AVal: Double; const AMinW: Integer = 1; const AMaxW: Integer = 120): TGraphWeight;
  var
    LW: Integer;
  begin
    if IsNan(AVal) or IsInfinite(AVal) then LW := AMinW
    else LW := Round(AVal);
    if LW < AMinW then LW := AMinW
    else if LW > AMaxW then LW := AMaxW;
    Result := TGraphWeight(LW);
  end;

  procedure PushWeight(var AW: TGraphValueWeights; const AVal: String; const AWeight: TGraphWeight);
  var
    N: Integer;
  begin
    N := Length(AW);
    SetLength(AW, N + 1);
    AW[N] := MakeGraphValueWeight(AVal, AWeight);
  end;

  procedure PrepareTargetsAndScores;
  var
    LD, LS, LI, LCoreCnt, LFillCnt: Integer;
    LBestDist, LDist, LTargetEnergy: Double;
    LMaxB: Double;
  begin
    LMaxProb[0] := 0.0; LMaxProb[1] := 0.0; LMaxProb[2] := 0.0;
    LMeanProb[0] := 0.0; LMeanProb[1] := 0.0; LMeanProb[2] := 0.0;
    LMeasDens[0] := 0.0; LMeasDens[1] := 0.0; LMeasDens[2] := 0.0;

    for LD := 0 to 2 do
    begin
      for LS := 0 to 7 do
      begin
        LStepScore[LD, LS] := 0.0;
        if AReq.HasLearnedGroove then
        begin
          if AReq.Learned.DrumStepProb[LD, LS] > LMaxProb[LD] then
            LMaxProb[LD] := AReq.Learned.DrumStepProb[LD, LS];
          LMeanProb[LD] := LMeanProb[LD] + AReq.Learned.DrumStepProb[LD, LS];
        end;
      end;
      LMeanProb[LD] := LMeanProb[LD] / 8.0;
      if AReq.HasLearnedGroove then
      begin
        LMeasDens[LD] := AReq.Learned.DrumBarDensity[LD];
        if LMeasDens[LD] <= 1e-6 then
          LMeasDens[LD] := LMeanProb[LD] * 8.0;
      end;
    end;

    LMaxB := 0.0;
    for LS := 0 to 7 do
    begin
      LBassScore[LS] := 0.0;
      if AReq.HasLearnedGroove and (AReq.Learned.BassStepProb[LS] > LMaxB) then
        LMaxB := AReq.Learned.BassStepProb[LS];
    end;
    LMaxBassProb := LMaxB;

    if AReq.Profile.Valid then
    begin
      LDynContrast := Clamp01(AReq.Profile.DrumDynContrast01);
      LCymWash := Clamp01(AReq.Profile.CymbalWash01);
    end
    else
    begin
      LDynContrast := 0.55;
      LCymWash := 0.25;
    end;

    LScaleDens := Max(0.35, Min(1.15, AReq.BarPlan.DrumDensityPercent / 100.0));
    LIsDrop := (AReq.BarPlan.Arc = pakDrop) or (AReq.BarPlan.Feel = pfkBreakdown);
    LIsSparseIntro := (AReq.BarPlan.Arc = pakIntro) or
      ((AReq.BarPlan.Arc = pakResolve) and (AReq.BarPlan.DrumPhrase = dprSparse)) or
      ((AReq.BarPlan.GroovePattern = pgkSparse) and (AReq.BarPlan.DrumPhrase = dprSparse));
    LIsFillLight := (AReq.BarPlan.DrumPhrase = dprFillLight) or
      (AReq.IsSoloBreathBar and (not LIsDrop) and (not LIsSparseIntro) and
       (AReq.BarPlan.DrumPhrase <> dprFillBig));
    LIsFillBig := (AReq.BarPlan.DrumPhrase = dprFillBig) or
      (AReq.IsSoloBreathBar and AReq.IsTurnaroundBar and (not LIsDrop) and (not LIsSparseIntro));

    LUseCorpusGroove := AReq.HasLearnedGroove and
      (not LIsDrop) and (not LIsSparseIntro) and
      (AReq.BarPlan.Feel <> pfkDoubleTime) and
      ((AReq.BarPlan.Feel <> pfkHalfTime) or AReq.CorpusIsHalfTime);

    LIsHalfTimeTransform := (not LUseCorpusGroove) and (not LIsDrop) and (not LIsSparseIntro) and
      (AReq.BarPlan.Feel = pfkHalfTime);
    LIsDoubleTimeTransform := (not LUseCorpusGroove) and (not LIsDrop) and (not LIsSparseIntro) and
      (AReq.BarPlan.Feel = pfkDoubleTime);

    // Match mined 1-bar core & fill patterns (preferring Graph 2 Pass 5's solved GroovePatternIndex!)
    LHasCorePat := False;
    LHasFillPat := False;
    LPatIdx := -1;
    LFillPatIdx := -1;
    if AReq.HasLearnedGroove and (Length(AReq.Learned.DrumPatterns) > 0) then
    begin
      if (AReq.BarPlan.GroovePatternIndex >= 0) and
         (AReq.BarPlan.GroovePatternIndex <= High(AReq.Learned.DrumPatterns)) then
      begin
        if AReq.Learned.DrumPatterns[AReq.BarPlan.GroovePatternIndex].IsFill then
        begin
          LFillPatIdx := AReq.BarPlan.GroovePatternIndex;
          LFillPat := AReq.Learned.DrumPatterns[LFillPatIdx];
          LHasFillPat := True;
        end
        else
        begin
          LPatIdx := AReq.BarPlan.GroovePatternIndex;
          LPat := AReq.Learned.DrumPatterns[LPatIdx];
          LHasCorePat := True;
        end;
      end;

      if not LHasCorePat then
      begin
        case AReq.BarPlan.DrumPhrase of
          dprSparse:  LTargetEnergy := 0.35;
          dprPocketA: LTargetEnergy := 0.52;
          dprPocketB: LTargetEnergy := 0.66;
          dprDrive:   LTargetEnergy := 0.86;
        else
          LTargetEnergy := 0.78;
        end;
        LBestDist := 1e9;
        LCoreCnt := 0;
        for LI := 0 to High(AReq.Learned.DrumPatterns) do
          if not AReq.Learned.DrumPatterns[LI].IsFill then
          begin
            Inc(LCoreCnt);
            LDist := Abs(AReq.Learned.DrumPatterns[LI].Energy01 - LTargetEnergy) -
              0.18 * AReq.Learned.DrumPatterns[LI].Weight;
            if LDist < LBestDist then
            begin
              LBestDist := LDist;
              LPatIdx := LI;
            end;
          end;
        if (LCoreCnt >= 2) and (AReq.BarPlan.DrumPhrase = dprPocketB) then
        begin
          for LI := 0 to High(AReq.Learned.DrumPatterns) do
            if (not AReq.Learned.DrumPatterns[LI].IsFill) and (LI <> LPatIdx) then
            begin
              LPatIdx := LI;
              Break;
            end;
        end;
        if LPatIdx >= 0 then
        begin
          LPat := AReq.Learned.DrumPatterns[LPatIdx];
          LHasCorePat := True;
        end;
      end;

      if (not LHasFillPat) and (LIsFillLight or LIsFillBig) then
      begin
        LFillCnt := 0;
        for LI := 0 to High(AReq.Learned.DrumPatterns) do
          if AReq.Learned.DrumPatterns[LI].IsFill then
          begin
            if LFillCnt = 0 then LFillPatIdx := LI;
            Inc(LFillCnt);
          end;
        if LFillPatIdx >= 0 then
        begin
          LFillPat := AReq.Learned.DrumPatterns[LFillPatIdx];
          LHasFillPat := True;
        end;
      end;
    end;

    // Bass step salience (universal corpus BassStepProb + Graph 1 bass votes + Beat 1 anchor)
    for LS := 0 to 7 do
    begin
      if (LMaxBassProb >= 0.08) then
        LBassScore[LS] := 0.70 * (AReq.Learned.BassStepProb[LS] / Max(0.08, LMaxBassProb))
      else if (LS = 0) then
        LBassScore[LS] := 0.92
      else if (LS = 4) then
        LBassScore[LS] := 0.62
      else if (LS in [2, 6]) then
        LBassScore[LS] := 0.34
      else
        LBassScore[LS] := 0.18;
      if AReq.Graph1BassVotes[LS] then
        LBassScore[LS] := LBassScore[LS] + 0.32;
      if LS = 0 then
        LBassScore[LS] := Max(LBassScore[LS], 0.85);
    end;

    // Default hit budgets by mode
    LTargetKick := 0;
    LTargetMainSnare := 0;
    LTargetGhostSnare := 0;
    LTargetHat := 0;
    LWantCrash := False;
    LWantOpenHat := False;
    LWantRide := (AReq.BarPlan.DrumPhrase = dprDrive) and (LCymWash >= 0.30) and AReq.AllowCrash;
    LWantRim := (AReq.BarPlan.Arc = pakPeak) and (AReq.BarPlan.DrumPhrase = dprDrive) and
      (AReq.IsRockTrack or (LCymWash >= 0.25));

    if (AReq.BarPlan.DrumDensityPercent <= 0) or
       (not (AReq.AllowKick or AReq.AllowSnare or AReq.AllowHat)) then
      Exit;

    if LIsDrop then
    begin
      if AReq.AllowKick then
      begin
        LTargetKick := 1;
        LStepScore[0, 0] := 1.00;
      end;
      Exit;
    end;

    if LIsSparseIntro then
    begin
      if AReq.AllowKick and ((not AReq.HasLearnedGroove) or (LMaxProb[0] >= 0.16)) then
      begin
        LTargetKick := 1;
        LStepScore[0, 0] := 1.00;
        if (AReq.BarPlan.Arc = pakResolve) and AReq.HasLearnedGroove and
           (AReq.Learned.DrumStepProb[0, 4] >= LMaxProb[0] * 0.65) then
        begin
          LTargetKick := 2;
          LStepScore[0, 4] := 0.82;
        end;
      end;
      if (AReq.BarPlan.Arc = pakResolve) and (AReq.AllowSnare or AReq.AllowKick) and
         ((not AReq.HasLearnedGroove) or (LMaxProb[1] >= 0.16)) then
      begin
        LTargetMainSnare := 1;
        if AReq.CorpusIsHalfTime then LStepScore[1, 4] := 1.00
        else LStepScore[1, 6] := 1.00;
      end;
      if AReq.AllowHat and ((not AReq.HasLearnedGroove) or (LMaxProb[2] >= 0.16)) then
      begin
        LTargetHat := 4;
        for LS := 0 to 7 do
          if (LS and 1) = 0 then LStepScore[2, LS] := 0.85
          else LStepScore[2, LS] := 0.08;
      end;
      Exit;
    end;

    if LIsHalfTimeTransform then
    begin
      if AReq.AllowKick then
      begin
        LTargetKick := IfThen(AReq.BarPlan.DrumPhrase in [dprDrive, dprPocketB], 3, 2);
        LStepScore[0, 0] := 1.00;
        LStepScore[0, 3] := 0.85;
        LStepScore[0, 6] := IfThen(LTargetKick >= 3, 0.72, 0.25);
      end;
      if AReq.AllowSnare or AReq.AllowKick then
      begin
        LTargetMainSnare := 1;
        LStepScore[1, 4] := 1.00;
        if AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive] then
        begin
          LTargetGhostSnare := 1;
          LStepScore[1, 7] := 0.65;
        end;
      end;
      if AReq.AllowHat or AReq.AllowCrash then
      begin
        LTargetHat := IfThen(AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive], 8, 4);
        for LS := 0 to 7 do
          if (LS and 1) = 0 then LStepScore[2, LS] := 0.90
          else LStepScore[2, LS] := IfThen(LTargetHat > 4, 0.65, 0.12);
        LWantCrash := AReq.AllowCrash and AReq.SectionEntry;
        LWantOpenHat := (AReq.BarPlan.DrumPhrase = dprPocketB) and (LCymWash >= 0.18) and
          (not LIsFillLight) and (not LIsFillBig);
      end;
      Exit;
    end;

    if LIsDoubleTimeTransform then
    begin
      if AReq.AllowKick then
      begin
        LTargetKick := 4;
        LStepScore[0, 0] := 1.00; LStepScore[0, 2] := 0.82;
        LStepScore[0, 4] := 0.94; LStepScore[0, 6] := 0.80;
      end;
      if AReq.AllowSnare or AReq.AllowKick then
      begin
        LTargetMainSnare := 4;
        LStepScore[1, 1] := 0.88; LStepScore[1, 3] := 0.94;
        LStepScore[1, 5] := 0.86; LStepScore[1, 7] := 0.98;
      end;
      if AReq.AllowHat or AReq.AllowCrash then
      begin
        LTargetHat := 8;
        for LS := 0 to 7 do LStepScore[2, LS] := IfThen((LS and 1) = 0, 0.92, 0.72);
        LWantCrash := AReq.AllowCrash and AReq.SectionEntry;
      end;
      Exit;
    end;

    if LUseCorpusGroove then
    begin
      // Universal corpus-learned hit budgets (exact density conservation)
      if (not AReq.AllowKick) or (LMaxProb[0] < 0.16) then
        LTargetKick := 0
      else
      begin
        LTargetKick := Round(Max(1.0, Min(4.0, LMeasDens[0] * LScaleDens)));
        if (LMeasDens[0] >= 4.6) and AReq.Profile.Valid and (AReq.Profile.SubBeatDrive01 >= 0.68) then
          LTargetKick := Min(5, Round(LMeasDens[0] * LScaleDens));
        if (AReq.BarPlan.DrumPhrase = dprDrive) and (LTargetKick < 4) then Inc(LTargetKick);
        if (AReq.BarPlan.DrumPhrase = dprSparse) and (LTargetKick > 2) then Dec(LTargetKick);
      end;

      LGhostSum := 0.0;
      for LS := 0 to 7 do LGhostSum := LGhostSum + AReq.Learned.DrumGhostProb[1, LS];

      if (not (AReq.AllowSnare or AReq.AllowKick)) or (LMaxProb[1] < 0.16) then
      begin
        LTargetMainSnare := 0;
        LTargetGhostSnare := 0;
      end
      else
      begin
        if AReq.CorpusIsHalfTime and (LMeasDens[1] < 2.2) then LTargetMainSnare := 1
        else if LMeasDens[1] < 1.35 then LTargetMainSnare := 1
        else LTargetMainSnare := 2;

        if LGhostSum >= 0.45 then
          LTargetGhostSnare := Min(2, Max(1, Round(LGhostSum * LScaleDens)))
        else if (LDynContrast >= 0.30) and (LMeasDens[1] >= 1.8) and
                (AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive, dprFillLight]) then
          LTargetGhostSnare := 1
        else if (LDynContrast >= 0.55) and (LMeasDens[1] >= 2.2) and
                (AReq.BarPlan.DrumPhrase = dprPocketA) then
          LTargetGhostSnare := 1
        else
          LTargetGhostSnare := 0;
      end;

      if (not AReq.AllowHat) or (LMaxProb[2] < 0.16) then
        LTargetHat := 0
      else
      begin
        LTargetHat := Round(Max(2.0, Min(8.0, LMeasDens[2] * LScaleDens)));
        if (LCymWash >= 0.30) and (LTargetHat < 4) and
           (AReq.BarPlan.Arc in [pakPulse, pakLift, pakPeak]) then
          LTargetHat := 4;
        if (AReq.BarPlan.DrumPhrase = dprDrive) and (LTargetHat < 8) then
          LTargetHat := Min(8, LTargetHat + 1);
        if (AReq.BarPlan.DrumPhrase = dprPocketA) and (LTargetHat > 4) and (LMeasDens[2] <= 5.2) then
          Dec(LTargetHat);
      end;

      LIsBeat1SnareOutlier := (LMeanProb[1] > 0.01) and
        (AReq.Learned.DrumStepProb[1, 0] >= LMeanProb[1] * 1.85) and
        (AReq.Learned.DrumStepProb[1, 0] >= 0.55);

      for LD := 0 to 2 do
      begin
        if ((LD = 0) and (LTargetKick <= 0)) or
           ((LD = 1) and (LTargetMainSnare + LTargetGhostSnare <= 0)) or
           ((LD = 2) and (LTargetHat <= 0)) then Continue;
        LContrast := LMaxProb[LD] / Max(0.01, LMeanProb[LD]);
        LIsFlatCurve := (LContrast < 1.35);
        for LS := 0 to 7 do
        begin
          LProbScore := AReq.Learned.DrumStepProb[LD, LS] / Max(0.05, LMaxProb[LD]);
          if LIsFlatCurve then LStepScore[LD, LS] := 0.52 * LProbScore
          else LStepScore[LD, LS] := 1.00 * LProbScore;

          if LHasCorePat then
          begin
            if LPat.Steps[LD, LS] >= 65 then
              LStepScore[LD, LS] := LStepScore[LD, LS] + IfThen(LIsFlatCurve, 0.56, 0.42)
            else if LPat.Steps[LD, LS] > 0 then
              LStepScore[LD, LS] := LStepScore[LD, LS] + IfThen(LIsFlatCurve, 0.24, 0.16);
          end;
          if LHasFillPat and (LS >= 4) and (LFillPat.Steps[LD, LS] > 0) then
            LStepScore[LD, LS] := LStepScore[LD, LS] + 0.35;
          if AReq.Graph1DrumVotes[LD, LS] then
            LStepScore[LD, LS] := LStepScore[LD, LS] + 0.20;

          LStepHash := HashMix32(LBarHash xor Mul32Wrap(Cardinal(LD * 13 + LS + 1), 2246822519));
          LStepScore[LD, LS] := LStepScore[LD, LS] +
            (Integer((LStepHash shr 16) mod 17) - 8) *
            IfThen(AReq.BarPlan.DrumPhrase = dprPocketB, 0.016, 0.008);

          if LIsFlatCurve then
          begin
            case LD of
              0:
              begin
                if LS = 0 then LStepScore[0, LS] := LStepScore[0, LS] + 0.48
                else if (LS = 4) and (((AReq.BarIndex and 1) = 0) or (AReq.BarPlan.DrumPhrase = dprDrive)) then
                  LStepScore[0, LS] := LStepScore[0, LS] + 0.24
                else if (LS = 3) or ((LS = 5) and (AReq.BarPlan.DrumPhrase = dprPocketB)) then
                  LStepScore[0, LS] := LStepScore[0, LS] + 0.26
                else if (LS = 2) or (LS = 6) then
                  LStepScore[0, LS] := LStepScore[0, LS] -
                    IfThen(AReq.Profile.Valid and (AReq.Profile.SubBeatDrive01 >= 0.72), 0.0, 0.24);
              end;
              1:
              begin
                if AReq.CorpusIsHalfTime then
                begin
                  if LS = 4 then LStepScore[1, LS] := LStepScore[1, LS] + 0.52;
                end
                else
                begin
                  if (LS = 2) or (LS = 6) then LStepScore[1, LS] := LStepScore[1, LS] + 0.48;
                end;
                if (LS = 0) and (not LIsBeat1SnareOutlier) then
                  LStepScore[1, LS] := LStepScore[1, LS] - 0.50;
              end;
              2:
              begin
                if (LS and 1) = 0 then LStepScore[2, LS] := LStepScore[2, LS] + 0.28
                else LStepScore[2, LS] := LStepScore[2, LS] + 0.14;
              end;
            end;
          end
          else if (LD = 1) and (LS = 0) and (not LIsBeat1SnareOutlier) and
                  (AReq.Learned.DrumStepProb[0, 0] >= LMaxProb[0] * 0.45) then
            LStepScore[1, LS] := LStepScore[1, LS] - 0.40;
        end;
      end;

      LWantCrash := AReq.AllowCrash and (LMaxProb[2] >= 0.16) and
        (AReq.SectionEntry or (((AReq.BarIndex mod 8) = 0) and (AReq.BarPlan.Arc in [pakLift, pakPeak])));
      LWantOpenHat := AReq.AllowCrash and (LCymWash >= 0.16) and (LTargetHat >= 4) and
        (not LIsFillLight) and (not LIsFillBig) and
        ((AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive]) or ((AReq.BarIndex and 1) = 1));
    end
    else
    begin
      // Fallback authored/unlearned pocket scores
      if AReq.AllowKick then
      begin
        LTargetKick := IfThen(AReq.BarPlan.Arc in [pakLift, pakPeak], 3, 2);
        LStepScore[0, 0] := 1.00;
        LStepScore[0, 3] := IfThen(AReq.IsRockTrack or (AReq.BarPlan.GuitarStyle = pgsBluesComp), 0.78, 0.36);
        LStepScore[0, 4] := 0.84;
        LStepScore[0, 5] := IfThen((AReq.BarIndex and 1) = 1, 0.68, 0.30);
      end;
      if AReq.AllowSnare or AReq.AllowKick then
      begin
        LTargetMainSnare := 2;
        LStepScore[1, 2] := 0.96;
        LStepScore[1, 6] := 1.00;
        if (AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive]) then
        begin
          LTargetGhostSnare := 1;
          LStepScore[1, 5] := 0.42;
        end;
      end;
      if AReq.AllowHat then
      begin
        LTargetHat := IfThen(AReq.BarPlan.DrumPhrase in [dprDrive, dprPocketB], 8, 4);
        for LS := 0 to 7 do
          LStepScore[2, LS] := IfThen((LS and 1) = 0, 0.90, IfThen(LTargetHat > 4, 0.62, 0.14));
        LWantCrash := AReq.AllowCrash and AReq.SectionEntry;
        LWantOpenHat := AReq.AllowCrash and (LCymWash >= 0.22) and
          (not LIsFillLight) and (not LIsFillBig) and (AReq.BarPlan.DrumPhrase in [dprPocketB, dprDrive]);
      end;
    end;
  end;

  function BuildRhythmGraph(const ARunSeed: TGraphSeed; const AAttemptIdx: Integer): TGraph;
  var
    G: TGraph;
    SX, LMinK, LMaxK, LMinS, LMaxS, LMinG, LMaxG, LMinH, LMaxH, LMaxHatSlots: Integer;
    LUseStrictQuotas, LUseLooseQuotas, LUseBassLock, LUseSnareSpacing, LUseTomsHere: Boolean;
    LGhostW, LKScore, LSScore, LHScore, LBScore: Double;
    LKickOnStep0, LAllowOpenOnStep: Boolean;
  begin
    LUseStrictQuotas := (AAttemptIdx = 0);
    LUseLooseQuotas := (AAttemptIdx = 1);
    LUseBassLock := (AAttemptIdx < 3) and AReq.AllowBass and AReq.AllowKick and (LTargetKick > 0);
    LUseSnareSpacing := (AAttemptIdx < 2) and (not LIsDoubleTimeTransform) and
      (not LIsFillLight) and (not LIsFillBig);
    LUseTomsHere := AReq.AllowToms and (LIsFillBig or (LIsFillLight and (((LBarHash shr 4) and 1) = 1))) and
      (AReq.AllowSnare or AReq.AllowKick) and (AReq.BarPlan.DrumDensityPercent > 0);

    G := TGraph.Create;
    try
      G.Seed := ARunSeed;
      G.Reshape(WfcRhythmLatticeSteps, WfcRhythmLatticeLanes, 1);
      G.SetWrapAxes(False, False, False);
      G.SetAxisNames('step', 'voice', 'depth');
      G.CurrentPass := 'rhythm_2d';
      G.PassMode := gpmOverlay;

      // =====================================================================
      // Y = 0: BASS RHYTHM (coupled vertically with Y = 1 Kick via gdSouth!)
      // =====================================================================
      if LUseBassLock then
      begin
        // b_rest / b_hold forbid k_accent directly above (Y=1), enforcing true bass-kick accent lock
        G.AddValue('b_rest', 6)
          .NewRule([gdWest], MakeGV(['b_rest', 'b_root', 'b_accent']))
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], MakeGV(['k_rest', 'k_soft', 'k_anchor']));
        G.AddValue('b_hold', 8)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], MakeGV(['b_root', 'b_accent', 'b_hold']))
          .NewRule([gdSouth], MakeGV(['k_rest', 'k_soft', 'k_anchor']));
        G.AddValue('b_root', 12)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], LAllKick);
        G.AddValue('b_accent', 10)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], LAllKick);
      end
      else
      begin
        G.AddValue('b_rest', 6)
          .NewRule([gdWest], MakeGV(['b_rest', 'b_root', 'b_accent']))
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], LAllKick);
        G.AddValue('b_hold', 8)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], MakeGV(['b_root', 'b_accent', 'b_hold']))
          .NewRule([gdSouth], LAllKick);
        G.AddValue('b_root', 12)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], LAllKick);
        G.AddValue('b_accent', 10)
          .NewRule([gdWest], LAllBass)
          .NewRule([gdEast], LAllBass)
          .NewRule([gdSouth], LAllKick);
      end;

      // =====================================================================
      // Y = 1: KICK (gdNorth -> Y=0 BassRhythm, gdSouth -> Y=2 Snare/Tom)
      // =====================================================================
      G.AddValue('k_rest', 10)
        .NewRule([gdWest, gdEast], LAllKick)
        .NewRule([gdNorth], LAllBass)
        .NewRule([gdSouth], LAllSnare);
      G.AddValue('k_soft', 6)
        .NewRule([gdWest, gdEast], LAllKick)
        .NewRule([gdNorth], LAllBass)
        .NewRule([gdSouth], LAllSnare);
      if AAttemptIdx < 2 then
        G.AddValue('k_anchor', 10)
          .NewRule([gdWest, gdEast], LAllKick)
          .NewRule([gdNorth], LAllBass)
          .NewRule([gdSouth], MakeGV(['s_rest', 's_backbeat', 's_rim', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
      else
        G.AddValue('k_anchor', 10)
          .NewRule([gdWest, gdEast], LAllKick)
          .NewRule([gdNorth], LAllBass)
          .NewRule([gdSouth], LAllSnare);
      if LUseBassLock then
        G.AddValue('k_accent', 12)
          .NewRule([gdWest, gdEast], LAllKick)
          .NewRule([gdNorth], LActiveBass)
          .NewRule([gdSouth], MakeGV(['s_rest', 's_backbeat', 's_rim', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
      else
        G.AddValue('k_accent', 12)
          .NewRule([gdWest, gdEast], LAllKick)
          .NewRule([gdNorth], LAllBass)
          .NewRule([gdSouth], MakeGV(['s_rest', 's_backbeat', 's_rim', 's_tom_hi', 's_tom_mid', 's_tom_floor']));

      // =====================================================================
      // Y = 2: SNARE / TOM (gdNorth -> Y=1 Kick, gdSouth -> Y=3 Hat/Cymbal)
      //   HARD LIMB REALISM: s_tom_* ALWAYS forces h_rest directly above!
      //   DESCENDING TOM CONTOUR: tom_hi -> tom_mid -> tom_floor!
      // =====================================================================
      G.AddValue('s_rest', 12)
        .NewRule([gdWest, gdEast], LAllSnare)
        .NewRule([gdNorth], LAllKick)
        .NewRule([gdSouth], LAllHat);

      G.AddValue('s_ghost', 6)
        .NewRule([gdWest, gdEast], LAllSnare)
        .NewRule([gdNorth], MakeGV(['k_rest', 'k_soft']))
        .NewRule([gdSouth], LNonCrashHat);

      if LUseSnareSpacing then
      begin
        G.AddValue('s_backbeat', 12)
          .NewRule([gdWest], MakeGV(['s_rest', 's_ghost', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
          .NewRule([gdEast], MakeGV(['s_rest', 's_ghost', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
          .NewRule([gdNorth], LAllKick)
          .NewRule([gdSouth], LAllHat);
        G.AddValue('s_rim', 10)
          .NewRule([gdWest], MakeGV(['s_rest', 's_ghost', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
          .NewRule([gdEast], MakeGV(['s_rest', 's_ghost', 's_tom_hi', 's_tom_mid', 's_tom_floor']))
          .NewRule([gdNorth], LAllKick)
          .NewRule([gdSouth], LNonCrashHat);
      end
      else
      begin
        G.AddValue('s_backbeat', 12)
          .NewRule([gdWest, gdEast], LAllSnare)
          .NewRule([gdNorth], LAllKick)
          .NewRule([gdSouth], LAllHat);
        G.AddValue('s_rim', 10)
          .NewRule([gdWest, gdEast], LAllSnare)
          .NewRule([gdNorth], LAllKick)
          .NewRule([gdSouth], LNonCrashHat);
      end;

      // Two-handed drummer limb realism: toms ALWAYS require h_rest at Y=3!
      G.AddValue('s_tom_hi', 8)
        .NewRule([gdWest], MakeGV(['s_tom_hi', 's_tom_mid', 's_tom_floor', 's_rest']))
        .NewRule([gdEast], MakeGV(['s_rest', 's_ghost', 's_backbeat', 's_rim', 's_tom_hi']))
        .NewRule([gdNorth], LAllKick)
        .NewRule([gdSouth], MakeGV(['h_rest']));

      G.AddValue('s_tom_mid', 8)
        .NewRule([gdWest], MakeGV(['s_tom_mid', 's_tom_floor', 's_rest']))
        .NewRule([gdEast], MakeGV(['s_rest', 's_ghost', 's_backbeat', 's_rim', 's_tom_hi', 's_tom_mid']))
        .NewRule([gdNorth], LAllKick)
        .NewRule([gdSouth], MakeGV(['h_rest']));

      G.AddValue('s_tom_floor', 8)
        .NewRule([gdWest], MakeGV(['s_tom_floor', 's_rest']))
        .NewRule([gdEast], LAllSnare)
        .NewRule([gdNorth], LAllKick)
        .NewRule([gdSouth], MakeGV(['h_rest']));

      // =====================================================================
      // Y = 3: HAT / CYMBAL (gdNorth -> Y=2 Snare/Tom, horizontal choke grammar)
      //   HARD LIMB REALISM: Any active hat/cymbal forbids toms on Y=2!
      //   PHYSICAL HI-HAT CHOKE: h_open MUST be followed by h_closed/h_ride/h_rest!
      // =====================================================================
      G.AddValue('h_rest', 10)
        .NewRule([gdWest, gdEast], LAllHat)
        .NewRule([gdNorth], LAllSnare);

      G.AddValue('h_closed', 14)
        .NewRule([gdWest, gdEast], LAllHat)
        .NewRule([gdNorth], LNonTomSnare);

      G.AddValue('h_ride', 10)
        .NewRule([gdWest, gdEast], LAllHat)
        .NewRule([gdNorth], LNonTomSnare);

      G.AddValue('h_open', 6)
        .NewRule([gdWest], MakeGV(['h_closed', 'h_rest', 'h_ride']))
        .NewRule([gdEast], LNonOpenHat)
        .NewRule([gdNorth], LNonTomSnare);

      G.AddValue('h_crash', 8)
        .NewRule([gdWest], MakeGV(['h_rest', 'h_closed', 'h_ride', 'h_aux']))
        .NewRule([gdEast], MakeGV(['h_rest', 'h_closed', 'h_ride', 'h_aux']))
        .NewRule([gdNorth], MakeGV(['s_rest', 's_backbeat']));

      G.AddValue('h_aux', 10)
        .NewRule([gdWest, gdEast], LAllHat)
        .NewRule([gdNorth], LNonTomSnare);

      // =====================================================================
      // PER-CELL DOMAINS & CORPUS-DRIVEN WEIGHTS (SetAllowedValues + SetCellValueWeights)
      // =====================================================================
      LKickOnStep0 := AReq.AllowKick and (LTargetKick > 0) and
        ((not LUseCorpusGroove) or (AReq.Learned.DrumStepProb[0, 0] >= LMaxProb[0] * 0.45) or (LStepScore[0, 0] >= 0.40));

      for SX := 0 to 7 do
      begin
        if AReq.HasPinnedSteps and AReq.PinnedSteps[SX] then
        begin
          G.SetAllowedValues(SX, 0, 0, MakeGV([CBassTokens[AReq.PinnedBass[SX]]]));
          G.SetAllowedValues(SX, 1, 0, MakeGV([CKickTokens[AReq.PinnedKick[SX]]]));
          G.SetAllowedValues(SX, 2, 0, MakeGV([CSnareTokens[AReq.PinnedSnare[SX]]]));
          G.SetAllowedValues(SX, 3, 0, MakeGV([CHatTokens[AReq.PinnedHat[SX]]]));
          Continue;
        end;

        // --- Y=0: Bass Rhythm ---
        if not AReq.AllowBass then
          G.SetAllowedValues(SX, 0, 0, MakeGV(['b_rest']))
        else
        begin
          if SX = 0 then
            G.SetAllowedValues(SX, 0, 0, MakeGV(['b_root', 'b_accent', 'b_rest']))
          else
            G.SetAllowedValues(SX, 0, 0, LAllBass);
          LBScore := Max(0.0, Min(1.5, LBassScore[SX]));
          LCellW := nil;
          PushWeight(LCellW, 'b_accent', ClampW(4.0 + LBScore * IfThen((SX = 0) or (SX = 4), 38.0, 18.0)));
          PushWeight(LCellW, 'b_root', ClampW(6.0 + LBScore * 34.0));
          if (LSolvedSubMode in [rsmTripletOffbeat, rsmOffbeatSkank]) or (LSolvedRest01 >= 0.42) then
          begin
            { Honor measured stop-time & syncopated breathing pockets instead of continuous sustain }
            PushWeight(LCellW, 'b_hold', ClampW(IfThen(SX = 0, 1.0, Max(2.0, 14.0 - LSolvedRest01 * 12.0 - LBScore * 8.0))));
            PushWeight(LCellW, 'b_rest', ClampW(14.0 + LSolvedRest01 * 24.0 - LBScore * 14.0));
          end
          else
          begin
            PushWeight(LCellW, 'b_hold', ClampW(IfThen(SX = 0, 1.0, 26.0 - LBScore * 16.0)));
            PushWeight(LCellW, 'b_rest', ClampW(16.0 - LBScore * 12.0));
          end;
          G.SetCellValueWeights(SX, 0, 0, LCellW);
        end;

        // --- Y=1: Kick ---
        if (not AReq.AllowKick) or (LTargetKick <= 0) then
          G.SetAllowedValues(SX, 1, 0, MakeGV(['k_rest']))
        else if LIsFillBig and (SX in [5, 6]) and (AAttemptIdx < 2) then
          // Clear kick under descending tom roll steps 5..6 on big turnaround fills
          G.SetAllowedValues(SX, 1, 0, MakeGV(['k_rest']))
        else
        begin
          if (SX = 0) and LKickOnStep0 and (AAttemptIdx < 2) then
          begin
            if LIsDrop or LIsSparseIntro or (AReq.BarPlan.DrumPhrase = dprSparse) then
              G.SetAllowedValues(SX, 1, 0, MakeGV(['k_anchor', 'k_soft']))
            else
              G.SetAllowedValues(SX, 1, 0, MakeGV(['k_accent']));
          end
          else if (SX = 0) or (SX = 4) then
            G.SetAllowedValues(SX, 1, 0, LAllKick)
          else
            G.SetAllowedValues(SX, 1, 0, MakeGV(['k_rest', 'k_soft', 'k_anchor']));

          LKScore := Max(0.0, LStepScore[0, SX]);
          LCellW := nil;
          PushWeight(LCellW, 'k_accent', ClampW(IfThen(SX = 0, 18.0 + LKScore * 64.0, 4.0 + LKScore * 22.0)));
          PushWeight(LCellW, 'k_anchor', ClampW(IfThen((SX = 0) or (SX = 4), 10.0 + LKScore * 52.0, 2.0 + LKScore * 26.0)));
          PushWeight(LCellW, 'k_soft', ClampW(2.0 + LKScore * IfThen((SX <> 0) and (SX <> 4), 48.0, 12.0)));
          PushWeight(LCellW, 'k_rest', ClampW(Max(2.0, 52.0 - LKScore * 46.0)));
          G.SetCellValueWeights(SX, 1, 0, LCellW);
        end;

        // --- Y=2: Snare / Tom ---
        if (not (AReq.AllowSnare or AReq.AllowKick)) or
           ((LTargetMainSnare + LTargetGhostSnare <= 0) and (not LIsFillLight) and (not LIsFillBig)) then
          G.SetAllowedValues(SX, 2, 0, MakeGV(['s_rest']))
        else
        begin
          LAllowRimStep := LWantRim and ((SX = 6) or (AReq.CorpusIsHalfTime and (SX = 4)));
          if LIsFillBig and (SX >= 5) and LUseTomsHere then
          begin
            if (AReq.DrumScale < 0.84) and (AReq.BarPlan.Arc <> pakPeak) then
            begin
              { Tasteful low-intensity pocket turnaround on airy/low-punch tracks }
              if SX = 5 then
                G.SetAllowedValues(SX, 2, 0, MakeGV(['s_rest']))
              else if SX = 6 then
                G.SetAllowedValues(SX, 2, 0, MakeGV(['s_backbeat', 's_rest']))
              else
                G.SetAllowedValues(SX, 2, 0, MakeGV(['s_tom_mid', 's_tom_floor']));
            end
            else if SX = 5 then
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_backbeat', 's_tom_hi', 's_rest']))
            else if SX = 6 then
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_tom_hi', 's_tom_mid', 's_backbeat']))
            else
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_tom_mid', 's_tom_floor']));
          end
          else if LIsFillLight and (SX = 7) then
          begin
            if LUseTomsHere then
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_backbeat', 's_tom_hi']))
            else
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_backbeat']));
          end
          else if (SX = 0) and (not LIsBeat1SnareOutlier) and LKickOnStep0 and (not LIsDoubleTimeTransform) then
            G.SetAllowedValues(SX, 2, 0, MakeGV(['s_rest']))
          else if LUseCorpusGroove and ((LMaxProb[1] / Max(0.01, LMeanProb[1])) >= 1.35) and
                  (AReq.Learned.DrumStepProb[1, SX] < 0.05) and (LStepScore[1, SX] < 0.15) then
          begin
            // Clean non-smeared corpus: never place full backbeat snares on 0%-prob steps
            if (LTargetGhostSnare > 0) and (AReq.Learned.DrumGhostProb[1, SX] >= 0.08) then
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_rest', 's_ghost']))
            else
              G.SetAllowedValues(SX, 2, 0, MakeGV(['s_rest']));
          end
          else
          begin
            if LAllowRimStep then
            begin
              if LTargetGhostSnare > 0 then LCellDom := MakeGV(['s_rest', 's_backbeat', 's_rim', 's_ghost'])
              else LCellDom := MakeGV(['s_rest', 's_backbeat', 's_rim']);
            end
            else if LTargetGhostSnare > 0 then
              LCellDom := MakeGV(['s_rest', 's_backbeat', 's_ghost'])
            else
              LCellDom := MakeGV(['s_rest', 's_backbeat']);
            G.SetAllowedValues(SX, 2, 0, LCellDom);
          end;

          LSScore := Max(0.0, LStepScore[1, SX]);
          if AReq.HasLearnedGroove then
            LGhostW := 0.70 * AReq.Learned.DrumGhostProb[1, SX] + 0.30 * LSScore + IfThen((SX in [1, 3, 5, 7]), 0.18, 0.0)
          else
            LGhostW := IfThen(SX in [1, 3, 5, 7], 0.45, 0.08);
          if LHasCorePat and (LPat.Steps[1, SX] > 0) and (LPat.Steps[1, SX] <= 64) then
            LGhostW := LGhostW + 0.35;

          LCellW := nil;
          PushWeight(LCellW, 's_rim', ClampW(IfThen(LAllowRimStep, 28.0 + LSScore * 58.0, 1.0)));
          PushWeight(LCellW, 's_backbeat', ClampW(2.0 + LSScore * 72.0));
          PushWeight(LCellW, 's_ghost', ClampW(2.0 + LGhostW * 44.0));
          PushWeight(LCellW, 's_tom_hi', ClampW(IfThen(SX = 6, 42.0, IfThen(SX = 5, 22.0, 18.0))));
          PushWeight(LCellW, 's_tom_mid', ClampW(IfThen(SX = 6, 32.0, IfThen(SX = 7, 36.0, 8.0))));
          PushWeight(LCellW, 's_tom_floor', ClampW(IfThen(SX = 7, 56.0, 6.0)));
          PushWeight(LCellW, 's_rest', ClampW(Max(2.0, 56.0 - LSScore * 52.0)));
          G.SetCellValueWeights(SX, 2, 0, LCellW);
        end;

        // --- Y=3: Hat / Cymbal ---
        if (not AReq.AllowHat) and (not LWantCrash) then
          G.SetAllowedValues(SX, 3, 0, MakeGV(['h_rest']))
        else if (LTargetHat <= 0) and (not (LWantCrash and (SX = 0))) then
          G.SetAllowedValues(SX, 3, 0, MakeGV(['h_rest']))
        else if LIsFillBig and (SX >= 5) then
          // Two-handed limb clearance during big turnaround roll
          G.SetAllowedValues(SX, 3, 0, MakeGV(['h_rest']))
        else if LIsFillLight and (SX = 7) then
          G.SetAllowedValues(SX, 3, 0, MakeGV(['h_rest']))
        else if (SX = 0) and LWantCrash then
          G.SetAllowedValues(SX, 3, 0, MakeGV(['h_crash']))
        else
        begin
          LAllowOpenOnStep := LWantOpenHat and ((SX = 7) or (SX = 3));
          if (AReq.AuxPerc <> oakNone) and
             (((AReq.AuxPerc in [oakCowbell, oakClave, oakWoodblock, oakHandBell]) and ((SX and 1) = 0)) or
              ((AReq.AuxPerc in [oakShaker, oakTambourine]) and ((SX and 1) = 1))) then
          begin
            if LWantRide and ((SX and 1) = 0) then
              LCellDom := MakeGV(['h_rest', 'h_ride', 'h_closed', 'h_aux'])
            else if LAllowOpenOnStep then
              LCellDom := MakeGV(['h_rest', 'h_closed', 'h_open', 'h_aux'])
            else
              LCellDom := MakeGV(['h_rest', 'h_closed', 'h_aux']);
          end
          else if LWantRide and ((SX and 1) = 0) then
          begin
            if LAllowOpenOnStep then LCellDom := MakeGV(['h_rest', 'h_ride', 'h_closed', 'h_open'])
            else LCellDom := MakeGV(['h_rest', 'h_ride', 'h_closed']);
          end
          else if LAllowOpenOnStep then
            LCellDom := MakeGV(['h_rest', 'h_closed', 'h_open'])
          else
            LCellDom := MakeGV(['h_rest', 'h_closed']);
          G.SetAllowedValues(SX, 3, 0, LCellDom);

          LHScore := Max(0.0, LStepScore[2, SX]);
          LCellW := nil;
          PushWeight(LCellW, 'h_closed', ClampW(4.0 + LHScore * 66.0));
          PushWeight(LCellW, 'h_ride', ClampW(IfThen(LWantRide and ((SX and 1) = 0), 16.0 + LHScore * 64.0, 2.0)));
          PushWeight(LCellW, 'h_open', ClampW(IfThen(LAllowOpenOnStep, 18.0 + LHScore * 38.0, 1.0)));
          PushWeight(LCellW, 'h_crash', ClampW(IfThen((SX = 0) and LWantCrash, 90.0, 1.0)));
          PushWeight(LCellW, 'h_aux', ClampW(IfThen(AReq.AuxPerc <> oakNone, 28.0 + LHScore * 58.0, 1.0)));
          PushWeight(LCellW, 'h_rest', ClampW(Max(2.0, 48.0 - LHScore * 44.0)));
          G.SetCellValueWeights(SX, 3, 0, LCellW);
        end;
      end;

      // =====================================================================
      // EXACT PER-VOICE DENSITY CONSERVATION QUOTAS (RequireValueQuota)
      // =====================================================================
      // Open hi-hat ceiling ALWAYS <= 1 per bar (eliminates cymbal-clapping monkey wash!)
      G.RequireValueQuota(MakeGraphValueQuotaConstraint('max_open_hat', MakeGV(['h_open']), 0, 1));

      if AReq.HasPinnedSteps then
      begin
        LUseStrictQuotas := False;
        LUseLooseQuotas := (AAttemptIdx = 0);
      end;

      if LUseStrictQuotas or LUseLooseQuotas then
      begin
        // Kick hit quota
        if AReq.AllowKick and (LTargetKick > 0) then
        begin
          LMaxK := IfThen(LIsFillBig, Min(LTargetKick, 4), LTargetKick);
          if LUseStrictQuotas then
          begin
            LMinK := Max(1, LMaxK);
            G.RequireValueQuota(MakeGraphValueQuotaConstraint('kick_hits',
              MakeGV(['k_soft', 'k_anchor', 'k_accent']), LMinK, LMaxK));
          end
          else
          begin
            LMinK := Max(1, LMaxK - 1);
            G.RequireValueQuota(MakeGraphValueQuotaConstraint('kick_hits',
              MakeGV(['k_soft', 'k_anchor', 'k_accent']), LMinK, Min(8, LMaxK + 1)));
          end;
        end;

        // Snare main backbeat + ghost quotas (outside big tom fills where toms replace backbeat steps)
        if (AReq.AllowSnare or AReq.AllowKick) and (not LIsFillBig) then
        begin
          if LTargetMainSnare > 0 then
          begin
            LMinS := IfThen(LUseStrictQuotas, LTargetMainSnare, Max(1, LTargetMainSnare - 1));
            LMaxS := IfThen(LIsFillLight, Min(4, LTargetMainSnare + 1),
              IfThen(LUseStrictQuotas, LTargetMainSnare, Min(4, LTargetMainSnare + 1)));
            G.RequireValueQuota(MakeGraphValueQuotaConstraint('snare_main',
              MakeGV(['s_backbeat', 's_rim']), LMinS, LMaxS));
          end;
          if (not LIsFillLight) and (LTargetGhostSnare > 0) then
          begin
            LMinG := IfThen(LUseStrictQuotas, LTargetGhostSnare, 0);
            LMaxG := LTargetGhostSnare;
            G.RequireValueQuota(MakeGraphValueQuotaConstraint('snare_ghost',
              MakeGV(['s_ghost']), LMinG, LMaxG));
          end;
        end;

        // Hat/Cymbal total density quota (clamped to available non-fill hat slots!)
        if AReq.AllowHat and (LTargetHat > 0) then
        begin
          if LIsFillBig then LMaxHatSlots := 5
          else if LIsFillLight then LMaxHatSlots := 7
          else LMaxHatSlots := 8;
          LMaxH := Min(LTargetHat, LMaxHatSlots);
          if LMaxH > 0 then
          begin
            LMinH := IfThen(LUseStrictQuotas, LMaxH, Max(1, LMaxH - 1));
            G.RequireValueQuota(MakeGraphValueQuotaConstraint('hat_hits',
              MakeGV(['h_closed', 'h_ride', 'h_open', 'h_crash', 'h_aux']),
              LMinH, Min(LMaxHatSlots, IfThen(LUseStrictQuotas, LMaxH, LMaxH + 1))));
          end;
        end;
        if (AReq.AuxPerc <> oakNone) and AReq.AllowHat and (not LIsFillBig) and
           (not AReq.HasPinnedSteps) and (AAttemptIdx = 0) and (LTargetHat >= 2) then
        begin
          G.RequireValueQuota(MakeGraphValueQuotaConstraint('aux_perc_hits',
            MakeGV(['h_aux']), 1, Min(4, LTargetHat)));
        end;
      end;

      Result := G;
    except
      G.Free;
      raise;
    end;
  end;

  procedure ApplySafeFallback;
  var
    SX: Integer;
  begin
    for SX := 0 to 7 do
    begin
      if AReq.HasPinnedSteps and AReq.PinnedSteps[SX] then
      begin
        Result.Bass[SX] := AReq.PinnedBass[SX];
        Result.Kick[SX] := AReq.PinnedKick[SX];
        Result.Snare[SX] := AReq.PinnedSnare[SX];
        Result.Hat[SX] := AReq.PinnedHat[SX];
        Continue;
      end;
      if AReq.AllowBass and ((SX = 0) or (LBassScore[SX] >= 0.55)) then
        Result.Bass[SX] := rbtRoot
      else if AReq.AllowBass and (SX > 0) then
        Result.Bass[SX] := rbtHold
      else
        Result.Bass[SX] := rbtRest;

      if AReq.AllowKick and (LTargetKick > 0) and ((SX = 0) or (LStepScore[0, SX] >= 0.72)) then
      begin
        if SX = 0 then Result.Kick[SX] := rktAccent
        else Result.Kick[SX] := rktSoft;
      end
      else
        Result.Kick[SX] := rktRest;

      if (AReq.AllowSnare or AReq.AllowKick) and (LTargetMainSnare > 0) and
         ((AReq.CorpusIsHalfTime and (SX = 4)) or ((not AReq.CorpusIsHalfTime) and ((SX = 2) or (SX = 6)))) then
        Result.Snare[SX] := rstBackbeat
      else
        Result.Snare[SX] := rstRest;

      if (SX = 0) and LWantCrash then
        Result.Hat[SX] := rhtCrash
      else if AReq.AllowHat and (LTargetHat > 0) and (((SX and 1) = 0) or (LTargetHat >= 6)) then
        Result.Hat[SX] := rhtClosed
      else
        Result.Hat[SX] := rhtRest;
    end;
  end;

  procedure ResolveSubModeAndMeter;
  var
    LSubDiv, LMeter: Integer;
    LTri, LSync, LGal, LRest, LP3, LP9, LMidOff: Double;
    LUsePhase: Boolean;
  begin
    LSubDiv := 2;
    LMeter := 4;
    LTri := 0.0;
    LSync := 0.18;
    LGal := 0.0;
    LRest := 0.15;
    LP3 := 0.0;
    LP9 := 0.0;
    LMidOff := 0.0;
    LUsePhase := False;

    if AReq.Profile.Valid then
    begin
      if AReq.Profile.PulseSubdivision in [1, 2, 3, 4, 6] then
        LSubDiv := AReq.Profile.PulseSubdivision;
      if (AReq.Profile.MeterNumerator in [2..7]) and (AReq.Profile.MeterConfidence01 >= 0.42) then
        LMeter := AReq.Profile.MeterNumerator;
      LTri := Clamp01(AReq.Profile.TripletFeel01);
      LSync := Clamp01(AReq.Profile.Syncopation01);
      LGal := Clamp01(AReq.Profile.GallopFeel01);
      LRest := Clamp01(AReq.Profile.RhythmicRest01);
      if AReq.Profile.HasBeatPhase then
      begin
        LUsePhase := True;
        LP3 := AReq.Profile.BeatPhaseProfile[3];
        LP9 := AReq.Profile.BeatPhaseProfile[9];
        LMidOff := Max(AReq.Profile.BandBeatPhase[1, 7], AReq.Profile.BandBeatPhase[1, 8]);
      end;
    end;

    if AReq.Learned.Valid and AReq.Learned.HasBeatPhase then
    begin
      if not AReq.Profile.Valid then
      begin
        if AReq.Learned.LearnedPulseSubdiv in [1, 2, 3, 4, 6] then
          LSubDiv := AReq.Learned.LearnedPulseSubdiv;
        if (AReq.Learned.LearnedMeterNumerator in [2..7]) and (AReq.Learned.LearnedMeterConfidence01 >= 0.42) then
          LMeter := AReq.Learned.LearnedMeterNumerator;
        LTri := Clamp01(AReq.Learned.LearnedTripletFeel01);
        LSync := Clamp01(AReq.Learned.LearnedSyncopation01);
        LGal := Clamp01(AReq.Learned.LearnedGallopFeel01);
        LRest := Clamp01(AReq.Learned.LearnedRhythmicRest01);
      end
      else
      begin
        LTri := Max(LTri, 0.72 * Clamp01(AReq.Learned.LearnedTripletFeel01));
        LSync := Max(LSync, 0.72 * Clamp01(AReq.Learned.LearnedSyncopation01));
        LGal := Max(LGal, 0.72 * Clamp01(AReq.Learned.LearnedGallopFeel01));
        LRest := Max(LRest, 0.72 * Clamp01(AReq.Learned.LearnedRhythmicRest01));
      end;
      if not LUsePhase then
      begin
        LP3 := AReq.Learned.BeatPhaseProb[1, 3];
        LP9 := AReq.Learned.BeatPhaseProb[1, 9];
        LMidOff := Max(AReq.Learned.BeatPhaseProb[1, 7], AReq.Learned.BeatPhaseProb[1, 8]);
      end;
    end;

    { Also respect per-bar Graph 2 production overrides }
    if AReq.BarPlan.PulseSubdivision in [1, 2, 3, 4, 6] then
      if (AReq.BarPlan.Texture = ptkTripletGroove) or (not AReq.Profile.Valid) then
        LSubDiv := AReq.BarPlan.PulseSubdivision;
    if AReq.BarPlan.MeterNumerator in [2..7] then
      if (AReq.BarPlan.Texture = ptkWaltzSway) or ((LMeter = 4) and (AReq.BarPlan.MeterNumerator <> 4)) then
        LMeter := AReq.BarPlan.MeterNumerator;
    LTri := Max(LTri, Clamp01(AReq.BarPlan.TripletFeel01));
    LSync := Max(LSync, Clamp01(AReq.BarPlan.Syncopation01));
    LGal := Max(LGal, Clamp01(AReq.BarPlan.GallopFeel01));
    LRest := Max(LRest, Clamp01(AReq.BarPlan.RhythmicRest01));

    Result.MeterNumerator := LMeter;
    Result.TripletFeel01 := LTri;
    Result.Syncopation01 := LSync;
    Result.GallopFeel01 := LGal;
    Result.RhythmicRest01 := LRest;

    { Universal subdivision mode classification (purely from measured rhythm DNA + bar texture) }
    if (AReq.BarPlan.Arc = pakDrop) or (AReq.BarPlan.Texture = ptkOpenWash) then
    begin
      if (LSubDiv in [3, 6]) or (LTri >= 0.45) then
        Result.SubMode := rsmTriplet3
      else
        Result.SubMode := rsmStraight8;
    end
    else if (LSubDiv = 6) and (LTri >= 0.45) and (AReq.BarPlan.Arc in [pakLift, pakPeak]) then
      Result.SubMode := rsmSextuplet6
    else if (AReq.BarPlan.Texture = ptkTripletGroove) or (LSubDiv in [3, 6]) or (LTri >= 0.44) or
            ((LTri >= 0.36) and AReq.Profile.Valid and
             ((AReq.Profile.SextupletCoherence >= 0.45) or (LMidOff >= 0.35))) or
            ((LTri >= 0.17) and AReq.Profile.Valid and
             (AReq.Profile.SwingRatio01 >= 0.22) and (AReq.Profile.SextupletCoherence >= 0.45)) then
    begin
      if (LSync >= 0.36) or (LRest >= 0.34) or (LMidOff >= 0.65) or
         (AReq.BarPlan.Voicing = pvrOffbeatStab) then
        Result.SubMode := rsmTripletOffbeat
      else
        Result.SubMode := rsmTriplet3;
    end
    else if (AReq.BarPlan.Texture = ptkGallopDrive) or ((LGal >= 0.44) and (LTri < 0.40)) then
    begin
      if (LP3 > LP9 * 1.25) and (LP3 >= 0.35) then
        Result.SubMode := rsmReverseGallop
      else
        Result.SubMode := rsmGallop;
    end
    else if (AReq.BarPlan.Texture = ptkSyncopatedChop) or
            ((AReq.BarPlan.Voicing = pvrOffbeatStab) and (LRest >= 0.30)) or
            ((LSync >= 0.58) and (LRest >= 0.36)) then
      Result.SubMode := rsmOffbeatSkank
    else if (LSubDiv = 4) or (AReq.BarPlan.ArpStyle in [pasSixteenthUp, pasSixteenthUpDown]) or
            (AReq.Profile.Valid and
             (((AReq.Profile.HatSubdiv16th01 >= 0.48) and
               ((AReq.Profile.SubBeatDrive01 >= 0.14) or
                (AReq.Profile.SixteenthCoherence >= 2.2) or
                ((AReq.Profile.HatSubdiv16th01 >= 0.65) and (AReq.Profile.CymbalWash01 < 0.22)))) or
              ((AReq.Profile.HatSubdiv16th01 >= 0.34) and (LSync >= 0.32)))) then
      Result.SubMode := rsmStraight16
    else
      Result.SubMode := rsmStraight8;
    LSolvedSubMode := Result.SubMode;
    LSolvedRest01 := Result.RhythmicRest01;
  end;

begin
  Result := Default(TRhythmBarSolution);
  Result.GraphShape := '8x4 (2D WFC: bass<->kick<->snare/tom<->hat)';
  Result.AttemptUsed := -1;
  ResolveSubModeAndMeter;

  LBarHash := HashMix32(AReq.Seed xor
    Mul32Wrap(Cardinal(QWord(AReq.GlobalBarIndex + 1) and $FFFFFFFF), 2654435761) xor Cardinal($9E3779B9));

  LAllBass := MakeGV(CBassTokens);
  LActiveBass := MakeGV(['b_root', 'b_accent']);
  LAllKick := MakeGV(CKickTokens);
  LAllSnare := MakeGV(CSnareTokens);
  LNonTomSnare := MakeGV(['s_rest', 's_ghost', 's_backbeat', 's_rim']);
  LAllHat := MakeGV(CHatTokens);
  LNonCrashHat := MakeGV(['h_rest', 'h_closed', 'h_ride', 'h_open', 'h_aux']);
  LNonOpenHat := MakeGV(['h_rest', 'h_closed', 'h_ride', 'h_crash', 'h_aux']);

  PrepareTargetsAndScores;

  LOpts := DefaultGraphSolveOptions;
  LOpts.MaxBacktracks := 512;

  for LAttempt := 0 to 3 do
  begin
    LGraph := BuildRhythmGraph(
      TGraphSeed(Max(1, Integer((LBarHash xor Mul32Wrap(Cardinal(LAttempt + 1), 2246822519)) and $7FFFFFFF))),
      LAttempt);
    try
      if LGraph.TrySolve(LOpts, LReport) then
      begin
        for S := 0 to 7 do
        begin
          Result.Bass[S] := ParseBassToken(LGraph.PassGraph[0].Entry[S, 0, 0].Value);
          Result.Kick[S] := ParseKickToken(LGraph.PassGraph[0].Entry[S, 1, 0].Value);
          Result.Snare[S] := ParseSnareToken(LGraph.PassGraph[0].Entry[S, 2, 0].Value);
          Result.Hat[S] := ParseHatToken(LGraph.PassGraph[0].Entry[S, 3, 0].Value);
        end;
        Result.Solved := True;
        Result.AttemptUsed := LAttempt;
        if Length(LReport.Passes) > 0 then
          Result.Backtracks := LReport.Passes[0].Backtracks;
        Break;
      end;
    finally
      LGraph.Free;
    end;
  end;

  if not Result.Solved then
    ApplySafeFallback;

  ComputeSolutionMetrics(Result);
end;

end.
