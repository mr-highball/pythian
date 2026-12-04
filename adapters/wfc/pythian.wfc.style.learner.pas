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

unit pythian.wfc.style.learner;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  pythian.chord,
  pythian.music.proposal,
  pythian.acoustic.profile;

const
  StyleLearnerPolicy = 'pure-pascal-wfc-corpus-style-v1';
  StyleLearnerVersion = 1;

  StyleArcCount = 6;
  StyleTexCount = 15;
  StyleFeelCount = 7;
  StyleRoleCount = 12;
  StyleDensCount = 4;
  MaximumLearnedMotifs = 12;

  { Canonical ordinal indices matching TProductionArcKind }
  SL_ARC_INTRO = 0;
  SL_ARC_PULSE = 1;
  SL_ARC_LIFT = 2;
  SL_ARC_PEAK = 3;
  SL_ARC_DROP = 4;
  SL_ARC_RESOLVE = 5;

  { Canonical ordinal indices matching TProductionTextureKind }
  SL_TEX_OPEN_WASH = 0;
  SL_TEX_WARM_POCKET = 1;
  SL_TEX_EIGHTH_DRIVE = 2;
  SL_TEX_OCTAVE_PUMP = 3;
  SL_TEX_CHIME_EIGHTH = 4;
  SL_TEX_ARP16_UP = 5;
  SL_TEX_ARP16_UPDOWN = 6;
  SL_TEX_GATED_PULSE = 7;
  SL_TEX_POWER_RIFF = 8;
  SL_TEX_PALM_CHUG = 9;
  SL_TEX_STRUM_GROOVE = 10;
  SL_TEX_HALFTIME_HEAVY = 11;
  SL_TEX_BLUES_POCKET = 12;
  SL_TEX_CHAMBER_POLY = 13;
  SL_TEX_ARPEGGIO_FLOW = 14;

  { Canonical ordinal indices matching TProductionTempoFeelKind (Graph 2 Pass 2) }
  SL_FEEL_STEADY = 0;
  SL_FEEL_HALFTIME = 1;
  SL_FEEL_DOUBLETIME = 2;
  SL_FEEL_PULLBACK = 3;
  SL_FEEL_PUSH = 4;
  SL_FEEL_RITARD = 5;
  SL_FEEL_BREAKDOWN = 6;

  { Canonical ordinal indices matching TPhraseRoleKind }
  SL_ROLE_MOTIF_A = 0;
  SL_ROLE_MOTIF_A_VAR = 1;
  SL_ROLE_MOTIF_B = 2;
  SL_ROLE_CALL_RESP = 3;
  SL_ROLE_ARP_COUNTER = 4;
  SL_ROLE_BREATH = 5;
  SL_ROLE_SOLO_FLURRY = 6;
  SL_ROLE_RIFF_UNISON = 7;
  SL_ROLE_BLUES_VOCAL = 8;
  SL_ROLE_LEARNED_MOTIF = 9;
  SL_ROLE_LEARNED_VAR = 10;
  SL_ROLE_NATIVE_FOLLOW = 11;

  { Canonical ordinal indices matching TPhraseContourDensity }
  SL_DENS_TACET = 0;
  SL_DENS_SPARSE_SING = 1;
  SL_DENS_LYRICAL_HOOK = 2;
  SL_DENS_DRIVING_PEAK = 3;

type
  TLearnedProductionCorpus = record
    Valid: Boolean;
    Version: Integer;
    Policy: String;
    SourceBarCount: Integer;
    SourceClipCount: Integer;
    OriginSummary: String;
    ArcWeights: array[0..StyleArcCount - 1] of Double;
    ArcTrans: array[0..StyleArcCount - 1, 0..StyleArcCount - 1] of Double;
    TexWeights: array[0..StyleTexCount - 1] of Double;
    ArcTexCooccur: array[0..StyleArcCount - 1, 0..StyleTexCount - 1] of Double;
    TexTrans: array[0..StyleTexCount - 1, 0..StyleTexCount - 1] of Double;
    AvgBassAttacks: Double;
    AvgChordAttacks: Double;
    AvgChordPolyphony: Double;
    AvgLeadAttacks: Double;
    AvgDrumHits: Double;
    AvgDynamicSpread: Double;
    { Learned per-bar tempo/feel grammar (Graph 2 Pass 2: tempo_feel) }
    HasLearnedTempoFeel: Boolean;
    FeelWeights: array[0..StyleFeelCount - 1] of Double;
    FeelTrans: array[0..StyleFeelCount - 1, 0..StyleFeelCount - 1] of Double;
    ArcFeelCooccur: array[0..StyleArcCount - 1, 0..StyleFeelCount - 1] of Double;
    TexFeelCooccur: array[0..StyleTexCount - 1, 0..StyleFeelCount - 1] of Double;
    TempoSpreadRatio: Double;
    ObservedMinTempoRatio: Double;
    ObservedMaxTempoRatio: Double;
    { Universal downbeat-aligned 8-step rhythmic groove matrix learned directly
      from source bars (Kick=0, Snare=1, Hat=2, Bass, Chord) — zero genre hardcoding }
    HasLearnedGroove: Boolean;
    DrumStepProb: array[0..2, 0..7] of Double;
    DrumStepVel: array[0..2, 0..7] of Double;
    BassStepProb: array[0..7] of Double;
    ChordStepProb: array[0..7] of Double;
  end;

  TLearnedMotifStepAction = (lmsRest, lmsAttack, lmsHold);

  TLearnedMotifItem = record
    Action: array[0..15] of TLearnedMotifStepAction;
    RelSemitone: array[0..15] of SmallInt;
    Accent: array[0..15] of Byte;
    ActiveSteps: Byte;
    RestSteps: Byte;
    DistinctPitches: Byte;
    MeanInterval: Double;
    Weight: Double;
    SourceTag: String;
  end;
  TLearnedMotifItems = array of TLearnedMotifItem;

  TLearnedMotifBank = record
    Valid: Boolean;
    Version: Integer;
    Policy: String;
    SourcePhraseCount: Integer;
    OriginSummary: String;
    Motifs: TLearnedMotifItems;
    RoleWeights: array[0..StyleRoleCount - 1] of Double;
    RoleTrans: array[0..StyleRoleCount - 1, 0..StyleRoleCount - 1] of Double;
    DensityWeights: array[0..StyleDensCount - 1] of Double;
  end;

  { Unified learned style package combining physical acoustics (Timbre),
    learned Graph 2 bar-level arrangement grammar (ProductionCorpus), and
    learned Graph 3 2-bar melodic motif & phrasing grammar (MotifBank). }
  TLearnedStyleGraph = record
    Valid: Boolean;
    DonorLabel: String;
    Profile: TAcousticProfile;
    ProductionCorpus: TLearnedProductionCorpus;
    MotifBank: TLearnedMotifBank;
  end;

function DefaultLearnedProductionCorpus: TLearnedProductionCorpus;
function DefaultLearnedMotifBank: TLearnedMotifBank;
function DefaultLearnedStyleGraph: TLearnedStyleGraph;
function CopyLearnedProductionCorpus(const ASource: TLearnedProductionCorpus): TLearnedProductionCorpus;
function CopyLearnedMotifBank(const ASource: TLearnedMotifBank): TLearnedMotifBank;
function CopyLearnedStyleGraph(const ASource: TLearnedStyleGraph): TLearnedStyleGraph;

function StyleArcTokenAt(const AIndex: Integer): String;
function StyleTexTokenAt(const AIndex: Integer): String;
function StyleFeelTokenAt(const AIndex: Integer): String;
function StyleRoleTokenAt(const AIndex: Integer): String;
function StyleDensTokenAt(const AIndex: Integer): String;
function FindStyleArcIndex(const AToken: String): Integer;
function FindStyleTexIndex(const AToken: String): Integer;
function FindStyleFeelIndex(const AToken: String): Integer;
function FindStyleRoleIndex(const AToken: String): Integer;
function FindStyleDensIndex(const AToken: String): Integer;

{ Computes the universal circular 8-step downbeat shift (0..7) for an extracted
  musical grid by jointly scoring Beat-1 kick/chord/bass anchor, standard 2&4 or
  half-time Beat-3 snare anchor, even-vs-odd metric hierarchy, and anti-phase
  snare penalties across valid bars. Returns 0 when fewer than 2 valid bars or flat. }
function ComputeMusicalGridDownbeatShift(const AGrid: TProposedMusicalGrid;
  const AAllowDrums: Boolean = True): Integer;

{ Mines bar-by-bar Graph 2 macro_arc, texture & tempo_feel distributions and
  Markov transition matrices directly from an extracted TProposedMusicalGrid,
  its measured TAcousticProfile, and optional per-bar audio tempo observations. }
function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String = ''): TLearnedProductionCorpus; overload;
function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer = 0): TLearnedProductionCorpus; overload;

{ Mines real 2-bar (16-step) chord-relative melodic motifs, phrase-role
  distributions and contour-density statistics directly from a TProposedMusicalGrid.
  Pure Pascal, deterministic, zero ML. }
function LearnMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String = ''): TLearnedMotifBank;

{ Exact weighted multi-corpus blending for Graph 2 (ProductionCorpus), Graph 3
  (MotifBank), and full StyleGraph packages. Supports arbitrary 2..N style donors
  with operator-controlled weights (e.g. 60% Lo-Fi + 40% Stoner Rock). }
function BlendProductionCorpora(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double): TLearnedProductionCorpus;
function BlendMotifBanks(const ABanks: array of TLearnedMotifBank;
  const AWeights: array of Double): TLearnedMotifBank;
function BlendStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double;
  const ABlendAcoustics: Boolean = True): TLearnedStyleGraph;

{ Human-readable ASCII summaries for Graph X-Ray transparency. }
function SummarizeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): String;
function SummarizeLearnedMotifBank(const ABank: TLearnedMotifBank): String;
function SummarizeMotifItem(const AItem: TLearnedMotifItem): String;

implementation

uses
  Math;

const
  CStyleArcTokens: array[0..StyleArcCount - 1] of String = (
    'arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'
  );
  CStyleTexTokens: array[0..StyleTexCount - 1] of String = (
    'tex_open_wash', 'tex_warm_pocket', 'tex_eighth_drive', 'tex_octave_pump',
    'tex_chime_eighth', 'tex_arp16_up', 'tex_arp16_updown', 'tex_gated_pulse',
    'tex_power_riff', 'tex_palm_chug', 'tex_strum_groove', 'tex_halftime_heavy',
    'tex_blues_pocket', 'tex_chamber_poly', 'tex_arpeggio_flow'
  );
  CStyleFeelTokens: array[0..StyleFeelCount - 1] of String = (
    'feel_steady', 'feel_halftime', 'feel_doubletime', 'feel_pullback',
    'feel_push', 'feel_ritard', 'feel_breakdown'
  );
  CStyleRoleTokens: array[0..StyleRoleCount - 1] of String = (
    'phr_motif_a', 'phr_motif_a_var', 'phr_motif_b',
    'phr_call_resp', 'phr_arp_counter', 'phr_breath',
    'phr_solo_flurry', 'phr_riff_unison', 'phr_blues_vocal',
    'phr_learned_motif', 'phr_learned_var', 'phr_native_follow'
  );
  CStyleDensTokens: array[0..StyleDensCount - 1] of String = (
    'cd_tacet', 'cd_sparse_sing', 'cd_lyrical_hook', 'cd_driving_peak'
  );

function DefaultLearnedProductionCorpus: TLearnedProductionCorpus;
begin
  Result := Default(TLearnedProductionCorpus);
  Result.Valid := False;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.ObservedMinTempoRatio := 1.0;
  Result.ObservedMaxTempoRatio := 1.0;
end;

function DefaultLearnedMotifBank: TLearnedMotifBank;
begin
  Result := Default(TLearnedMotifBank);
  Result.Valid := False;
  Result.Version := StyleLearnerVersion;
  Result.Policy := StyleLearnerPolicy;
  Result.Motifs := nil;
end;

function DefaultLearnedStyleGraph: TLearnedStyleGraph;
begin
  Result := Default(TLearnedStyleGraph);
  Result.Valid := False;
  Result.Profile := DefaultAcousticProfile;
  Result.ProductionCorpus := DefaultLearnedProductionCorpus;
  Result.MotifBank := DefaultLearnedMotifBank;
end;

function CopyLearnedProductionCorpus(const ASource: TLearnedProductionCorpus): TLearnedProductionCorpus;
begin
  Result := ASource;
end;

function CopyLearnedMotifBank(const ASource: TLearnedMotifBank): TLearnedMotifBank;
begin
  Result := ASource;
  Result.Motifs := Copy(ASource.Motifs);
end;

function CopyLearnedStyleGraph(const ASource: TLearnedStyleGraph): TLearnedStyleGraph;
begin
  Result := ASource;
  Result.ProductionCorpus := CopyLearnedProductionCorpus(ASource.ProductionCorpus);
  Result.MotifBank := CopyLearnedMotifBank(ASource.MotifBank);
end;

function StyleArcTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleArcCount) then
    Result := CStyleArcTokens[AIndex]
  else
    Result := CStyleArcTokens[SL_ARC_PULSE];
end;

function StyleTexTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleTexCount) then
    Result := CStyleTexTokens[AIndex]
  else
    Result := CStyleTexTokens[SL_TEX_WARM_POCKET];
end;

function StyleFeelTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleFeelCount) then
    Result := CStyleFeelTokens[AIndex]
  else
    Result := CStyleFeelTokens[SL_FEEL_STEADY];
end;

function StyleRoleTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleRoleCount) then
    Result := CStyleRoleTokens[AIndex]
  else
    Result := CStyleRoleTokens[SL_ROLE_MOTIF_A];
end;

function StyleDensTokenAt(const AIndex: Integer): String;
begin
  if (AIndex >= 0) and (AIndex < StyleDensCount) then
    Result := CStyleDensTokens[AIndex]
  else
    Result := CStyleDensTokens[SL_DENS_LYRICAL_HOOK];
end;

function FindStyleArcIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleArcCount - 1 do
    if CStyleArcTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleTexIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleTexCount - 1 do
    if CStyleTexTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleFeelIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleFeelCount - 1 do
    if CStyleFeelTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleRoleIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleRoleCount - 1 do
    if CStyleRoleTokens[I] = AToken then Exit(I);
  Result := -1;
end;

function FindStyleDensIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 0 to StyleDensCount - 1 do
    if CStyleDensTokens[I] = AToken then Exit(I);
  Result := -1;
end;

procedure NormalizeVector(var AVec: array of Double);
var
  I: Integer;
  LSum: Double;
begin
  LSum := 0.0;
  for I := 0 to High(AVec) do
  begin
    if (AVec[I] < 0.0) or IsNan(AVec[I]) or IsInfinite(AVec[I]) then
      AVec[I] := 0.0;
    LSum := LSum + AVec[I];
  end;
  if LSum > 1e-9 then
    for I := 0 to High(AVec) do
      AVec[I] := AVec[I] / LSum;
end;

function MedianDouble(const AValues: array of Double; const ACount: Integer): Double;
var
  LTmp: array of Double;
  I, J: Integer;
  LV: Double;
begin
  if ACount <= 0 then Exit(0.0);
  SetLength(LTmp, ACount);
  for I := 0 to ACount - 1 do LTmp[I] := AValues[I];
  for I := 1 to ACount - 1 do
  begin
    LV := LTmp[I];
    J := I - 1;
    while (J >= 0) and (LTmp[J] > LV) do
    begin
      LTmp[J + 1] := LTmp[J];
      Dec(J);
    end;
    LTmp[J + 1] := LV;
  end;
  if (ACount and 1) = 1 then
    Result := LTmp[ACount div 2]
  else
    Result := 0.5 * (LTmp[(ACount div 2) - 1] + LTmp[ACount div 2]);
end;

function ComputeMusicalGridDownbeatShift(const AGrid: TProposedMusicalGrid;
  const AAllowDrums: Boolean): Integer;
var
  LTotalCells, LBarCount, LValidBars, B, S, P, C, I, LKnownCells: Integer;
  LBarEnergy: Double;
  LFrame: TChordFrame;
  LPrevChordMask, LCurChordMask: Cardinal;
  LKickVelSum, LSnareVelSum, LHatVelSum: array[0..7] of Double;
  LChordChangeSum, LBassAtkSum: array[0..7] of Double;
  LKickVel, LSnareVel, LHatVel, LChordRate, LBassRate, LMetricEnergy: array[0..7] of Double;
  LBarValid: array of Boolean;
  LEvenEnergy, LOddEnergy, LBackbeat, LHalfSnare, LScore, LBestScore, LWorstScore: Double;
  LBestShift: Integer;
begin
  Result := 0;
  LTotalCells := Length(AGrid.Frames);
  LBarCount := LTotalCells div 8;
  if LBarCount < 2 then Exit(0);

  SetLength(LBarValid, LBarCount);
  LValidBars := 0;
  for B := 0 to LBarCount - 1 do
  begin
    LKnownCells := 0;
    LBarEnergy := 0.0;
    for S := 0 to 7 do
    begin
      C := B * 8 + S;
      if (C < Length(AGrid.Known)) and AGrid.Known[C] then
        Inc(LKnownCells);
      LFrame := AGrid.Frames[C];
      if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[0].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[0].Action = caAttack, 1.15, 0.45);
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[1].Tones[0].Velocity / 127.0) *
          Min(3.0, Length(LFrame[1].Tones) * 0.65) *
          IfThen(LFrame[1].Action = caAttack, 1.10, 0.45);
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
        LBarEnergy := LBarEnergy + (LFrame[2].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[2].Action = caAttack, 1.35, 0.50);
      if AAllowDrums and (C < Length(AGrid.Drums)) then
        for I := 0 to 2 do
          if AGrid.Drums[C][I] > 0 then
            LBarEnergy := LBarEnergy + 0.40 * (AGrid.Drums[C][I] / 127.0);
    end;
    LBarValid[B] := (LKnownCells >= 3) or (LBarEnergy > 0.20);
    if LBarValid[B] then Inc(LValidBars);
  end;

  if LValidBars < 2 then Exit(0);

  for P := 0 to 7 do
  begin
    LKickVelSum[P] := 0.0;
    LSnareVelSum[P] := 0.0;
    LHatVelSum[P] := 0.0;
    LChordChangeSum[P] := 0.0;
    LBassAtkSum[P] := 0.0;
  end;

  LPrevChordMask := 0;
  for B := 0 to LBarCount - 1 do
  begin
    for P := 0 to 7 do
    begin
      C := B * 8 + P;
      LFrame := AGrid.Frames[C];
      LCurChordMask := 0;
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        for I := 0 to High(LFrame[1].Tones) do
          LCurChordMask := LCurChordMask or (Cardinal(1) shl (((LFrame[1].Tones[I].Pitch mod 12) + 12) mod 12));
      end;

      if LBarValid[B] then
      begin
        if (Length(LFrame) > 0) and (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) then
          LBassAtkSum[P] := LBassAtkSum[P] + 1.0;

        if (LCurChordMask <> 0) and (LPrevChordMask <> 0) and (LCurChordMask <> LPrevChordMask) then
          LChordChangeSum[P] := LChordChangeSum[P] + 1.0
        else if (Length(LFrame) > 1) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) then
        begin
          if LPrevChordMask = 0 then
            LChordChangeSum[P] := LChordChangeSum[P] + 0.85
          else
            LChordChangeSum[P] := LChordChangeSum[P] + 0.65;
        end;

        if AAllowDrums and (C < Length(AGrid.Drums)) then
        begin
          if AGrid.Drums[C][0] > 0 then
            LKickVelSum[P] := LKickVelSum[P] + (AGrid.Drums[C][0] / 127.0);
          if AGrid.Drums[C][1] > 0 then
            LSnareVelSum[P] := LSnareVelSum[P] + (AGrid.Drums[C][1] / 127.0);
          if AGrid.Drums[C][2] > 0 then
            LHatVelSum[P] := LHatVelSum[P] + (AGrid.Drums[C][2] / 127.0);
        end;
      end;

      if LCurChordMask <> 0 then
        LPrevChordMask := LCurChordMask;
    end;
  end;

  for P := 0 to 7 do
  begin
    LKickVel[P] := LKickVelSum[P] / LValidBars;
    LSnareVel[P] := LSnareVelSum[P] / LValidBars;
    LHatVel[P] := LHatVelSum[P] / LValidBars;
    LChordRate[P] := LChordChangeSum[P] / LValidBars;
    LBassRate[P] := LBassAtkSum[P] / LValidBars;
    if AAllowDrums then
      LMetricEnergy[P] := LKickVel[P] + LChordRate[P] + 0.40 * LHatVel[P]
    else
      LMetricEnergy[P] := LChordRate[P] + 0.40 * LBassRate[P];
  end;

  LBestShift := 0;
  LBestScore := -1e18;
  LWorstScore := 1e18;
  for S := 0 to 7 do
  begin
    LEvenEnergy := 0.25 * (
      LMetricEnergy[S] +
      LMetricEnergy[(S + 2) mod 8] +
      LMetricEnergy[(S + 4) mod 8] +
      LMetricEnergy[(S + 6) mod 8]);
    LOddEnergy := 0.25 * (
      LMetricEnergy[(S + 1) mod 8] +
      LMetricEnergy[(S + 3) mod 8] +
      LMetricEnergy[(S + 5) mod 8] +
      LMetricEnergy[(S + 7) mod 8]);

    LScore :=
      LKickVel[S] * 1.15 +
      LChordRate[S] * 1.10 +
      LBassRate[S] * 0.45 +
      0.35 * (LEvenEnergy - LOddEnergy);

    if AAllowDrums then
    begin
      LBackbeat := (LSnareVel[(S + 2) mod 8] + LSnareVel[(S + 6) mod 8]) * 0.95;
      LHalfSnare := LSnareVel[(S + 4) mod 8] * 1.55;
      LScore := LScore + Max(LBackbeat, LHalfSnare);
      LScore := LScore - 0.85 * LSnareVel[S] - 0.45 * (
        LSnareVel[(S + 1) mod 8] +
        LSnareVel[(S + 3) mod 8] +
        LSnareVel[(S + 5) mod 8] +
        LSnareVel[(S + 7) mod 8]);
    end;

    if LScore > LBestScore + 1e-9 then
    begin
      LBestScore := LScore;
      LBestShift := S;
    end;
    if LScore < LWorstScore then
      LWorstScore := LScore;
  end;

  if (LBestScore - LWorstScore) <= 1e-6 then
    Exit(0);
  Result := LBestShift;
end;

function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String): TLearnedProductionCorpus;
begin
  Result := LearnProductionCorpusFromGrid(AGrid, AProfile, AOrigin, nil, 0);
end;

function LearnProductionCorpusFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String;
  const ABarTempos: TBarTempoObservations;
  const AReferenceTempoUs: Integer): TLearnedProductionCorpus;
type
  TBarStats = record
    Valid: Boolean;
    KnownCells: Integer;
    BassAttacks: Integer;
    BassOctaveJumps: Integer;
    ChordAttacks: Integer;
    ChordActiveCells: Integer;
    ChordPolySum: Integer;
    LeadAttacks: Integer;
    LeadActiveCells: Integer;
    DrumHits: Integer;
    SnareBackbeatHits: Integer;
    SnareHalfHits: Integer;
    Energy: Double;
    ArcIdx: Integer;
    TexIdx: Integer;
    FeelIdx: Integer;
    TempoRatio: Double;
  end;
var
  LTotalCells, LBarCount, B, C, S, I, LPrevBassPitch, LCurBassPitch: Integer;
  LBars: array of TBarStats;
  LEnergies: array of Double;
  LValidBars, LPrevArc, LPrevTex, LPrevFeel, LTempoObsCount, LTempoBarIdx: Integer;
  LMedEnergy, LMinEnergy, LMaxEnergy, LPolyMean, LRatio, LPrevRatio: Double;
  LAllowDrums, LIsAcoustic, LIsRock, LIsSpaciousBlues, LIsCleanPluck, LIsAmbient: Boolean;
  LTrustTempoObs: Boolean;
  LFrame: TChordFrame;
  LSumBass, LSumChord, LSumPoly, LSumLead, LSumDrums: Double;
  LWinRatio, LBarTempoR, LPrevTempoR, LHalfR, LDblR, LConf: Double;
  LMinTempoR, LMaxTempoR, LSumTempoR, LSumTempoSq, LMeanTempoR, LVarTempoR: Double;
  LRowSum: Double;
  A, T, F, A2, T2, F2, D, LDownbeatShift: Integer;
  LStepDrumCnt: array[0..2, 0..7] of Double;
  LStepDrumVel: array[0..2, 0..7] of Double;
  LStepBassCnt, LStepChordCnt: array[0..7] of Double;
begin
  Result := DefaultLearnedProductionCorpus;
  LTotalCells := Length(AGrid.Frames);
  if LTotalCells < 8 then Exit;

  if (AReferenceTempoUs > 0) and (AGrid.TempoMicroseconds > 0) then
    LWinRatio := Max(0.78, Min(1.22, Double(AReferenceTempoUs) / Double(AGrid.TempoMicroseconds)))
  else
    LWinRatio := 1.0;

  LAllowDrums := (not AProfile.Valid) or (AProfile.DrumPresence01 >= 0.20);
  LIsAcoustic := AProfile.Valid and
    ((AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]) or
     ((AProfile.HarmonicPurity01 >= 0.72) and (AProfile.DrumPresence01 < 0.22)));
  LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50) and
    (AProfile.SubBeatDrive01 < 0.25) and (AProfile.Punch01 < 0.42);
  LIsCleanPluck := AProfile.Valid and (AProfile.TimbreFamily = atfCleanPlucked);
  LIsAmbient := AProfile.Valid and (AProfile.TimbreFamily = atfAmbientWash);

  { Align bar iteration natively into Beat-1 coordinates upfront so snare
    backbeat/half-time counts, DrumStepProb, BassStepProb, and ChordStepProb
    all share one universal metric frame across clips & windows. }
  LDownbeatShift := ComputeMusicalGridDownbeatShift(AGrid, LAllowDrums);
  LBarCount := (LTotalCells - LDownbeatShift) div 8;
  if LBarCount < 1 then
  begin
    LDownbeatShift := 0;
    LBarCount := LTotalCells div 8;
  end;
  if LBarCount < 1 then Exit;

  SetLength(LBars, LBarCount);
  SetLength(LEnergies, LBarCount);
  LValidBars := 0;
  LMinEnergy := 1e9;
  LMaxEnergy := 0.0;
  for S := 0 to 7 do
  begin
    LStepBassCnt[S] := 0.0;
    LStepChordCnt[S] := 0.0;
    for D := 0 to 2 do
    begin
      LStepDrumCnt[D, S] := 0.0;
      LStepDrumVel[D, S] := 0.0;
    end;
  end;

  for B := 0 to LBarCount - 1 do
  begin
    LBars[B] := Default(TBarStats);
    LPrevBassPitch := -1;
    for S := 0 to 7 do
    begin
      C := LDownbeatShift + B * 8 + S;
      if (C < Length(AGrid.Known)) and AGrid.Known[C] then
        Inc(LBars[B].KnownCells);
      LFrame := AGrid.Frames[C];
      // Role 0: Bass
      if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
      begin
        LCurBassPitch := LFrame[0].Tones[0].Pitch;
        if LFrame[0].Action = caAttack then
        begin
          Inc(LBars[B].BassAttacks);
          if (LPrevBassPitch >= 0) and (Abs(LCurBassPitch - LPrevBassPitch) >= 10) then
            Inc(LBars[B].BassOctaveJumps);
        end;
        LPrevBassPitch := LCurBassPitch;
        LBars[B].Energy := LBars[B].Energy + (LFrame[0].Tones[0].Velocity / 127.0) *
          IfThen(LFrame[0].Action = caAttack, 1.15, 0.45);
      end;
      // Role 1: Harmony / Chords
      if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        Inc(LBars[B].ChordActiveCells);
        Inc(LBars[B].ChordPolySum, Length(LFrame[1].Tones));
        if LFrame[1].Action = caAttack then
          Inc(LBars[B].ChordAttacks);
        LBars[B].Energy := LBars[B].Energy +
          (LFrame[1].Tones[0].Velocity / 127.0) * Min(3.0, Length(LFrame[1].Tones) * 0.65) *
          IfThen(LFrame[1].Action = caAttack, 1.10, 0.45);
      end;
      // Role 2: Lead
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
      begin
        Inc(LBars[B].LeadActiveCells);
        if LFrame[2].Action = caAttack then
          Inc(LBars[B].LeadAttacks);
        LBars[B].Energy := LBars[B].Energy +
          (LFrame[2].Tones[0].Velocity / 127.0) * IfThen(LFrame[2].Action = caAttack, 1.35, 0.50);
      end;
      // Drums (gated by physical DrumPresence01 so solo piano hammers never count as drums!)
      if LAllowDrums and (C < Length(AGrid.Drums)) then
      begin
        for I := 0 to 2 do
          if AGrid.Drums[C][I] > 0 then
          begin
            Inc(LBars[B].DrumHits);
            if I = 1 then
            begin
              if (S = 2) or (S = 6) then Inc(LBars[B].SnareBackbeatHits)
              else if S = 4 then Inc(LBars[B].SnareHalfHits);
            end;
            LBars[B].Energy := LBars[B].Energy + 0.40 * (AGrid.Drums[C][I] / 127.0);
          end;
      end;
    end;

    if (LBars[B].KnownCells >= 3) or (LBars[B].Energy > 0.20) then
    begin
      LBars[B].Valid := True;
      LEnergies[LValidBars] := LBars[B].Energy;
      Inc(LValidBars);
      if LBars[B].Energy < LMinEnergy then LMinEnergy := LBars[B].Energy;
      if LBars[B].Energy > LMaxEnergy then LMaxEnergy := LBars[B].Energy;
      { Accumulate universal 8-step Beat-1-aligned groove counts across valid bars }
      for S := 0 to 7 do
      begin
        C := LDownbeatShift + B * 8 + S;
        LFrame := AGrid.Frames[C];
        if (Length(LFrame) > 0) and (LFrame[0].Action = caAttack) and (Length(LFrame[0].Tones) > 0) then
          LStepBassCnt[S] := LStepBassCnt[S] + 1.0;
        if (Length(LFrame) > 1) and (LFrame[1].Action = caAttack) and (Length(LFrame[1].Tones) > 0) then
          LStepChordCnt[S] := LStepChordCnt[S] + 1.0;
        if LAllowDrums and (C < Length(AGrid.Drums)) then
          for D := 0 to 2 do
            if AGrid.Drums[C][D] > 0 then
            begin
              LStepDrumCnt[D, S] := LStepDrumCnt[D, S] + 1.0;
              LStepDrumVel[D, S] := LStepDrumVel[D, S] + AGrid.Drums[C][D] / 127.0;
            end;
      end;
    end;
  end;

  if LValidBars < 1 then Exit;

  LMedEnergy := Max(0.5, MedianDouble(LEnergies, LValidBars));
  LSumBass := 0.0;
  LSumChord := 0.0;
  LSumPoly := 0.0;
  LSumLead := 0.0;
  LSumDrums := 0.0;
  LPrevArc := -1;
  LPrevTex := -1;
  LPrevFeel := -1;
  LPrevRatio := 1.0;
  LPrevTempoR := 0.0;
  LTempoObsCount := 0;
  LMinTempoR := 1.0;
  LMaxTempoR := 1.0;
  LSumTempoR := 0.0;
  LSumTempoSq := 0.0;

  for B := 0 to LBarCount - 1 do
  begin
    if not LBars[B].Valid then Continue;
    LRatio := LBars[B].Energy / LMedEnergy;
    if LBars[B].ChordActiveCells > 0 then
      LPolyMean := LBars[B].ChordPolySum / LBars[B].ChordActiveCells
    else
      LPolyMean := 0.0;

    // 1) Classify observed bar-level Macro Arc directly from clip-relative dynamic contour
    if (B = 0) and (LRatio < 0.94) then
      LBars[B].ArcIdx := SL_ARC_INTRO
    else if (B = LBarCount - 1) and (LRatio < 0.98) then
      LBars[B].ArcIdx := SL_ARC_RESOLVE
    else if LRatio < 0.72 then
      LBars[B].ArcIdx := SL_ARC_DROP
    else if LRatio >= 1.24 then
      LBars[B].ArcIdx := SL_ARC_PEAK
    else if (LPrevArc >= 0) and (LRatio > LPrevRatio * 1.12) and (LRatio >= 0.94) then
      LBars[B].ArcIdx := SL_ARC_LIFT
    else
      LBars[B].ArcIdx := SL_ARC_PULSE;

    // 2) Classify observed bar-level Texture directly from measured note behavior + physical acoustics
    if LIsAcoustic then
    begin
      if (LBars[B].ChordAttacks + LBars[B].LeadAttacks >= 7) and (LPolyMean <= 2.35) then
        LBars[B].TexIdx := SL_TEX_ARPEGGIO_FLOW
      else if (LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO]) and (LBars[B].ChordAttacks <= 1) and (LBars[B].LeadAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else
        LBars[B].TexIdx := SL_TEX_CHAMBER_POLY;
    end
    else if LIsSpaciousBlues then
    begin
      if (LBars[B].ArcIdx = SL_ARC_DROP) or (LRatio < 0.78) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else if (LBars[B].ArcIdx = SL_ARC_PEAK) and (LBars[B].ChordAttacks >= 3) then
        LBars[B].TexIdx := SL_TEX_POWER_RIFF
      else if (LBars[B].ChordActiveCells >= 5) and (LBars[B].ChordAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_HALFTIME_HEAVY
      else
        LBars[B].TexIdx := SL_TEX_BLUES_POCKET;
    end
    else if LIsRock then
    begin
      if (LBars[B].ArcIdx = SL_ARC_DROP) and (LRatio < 0.72) then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else if (LBars[B].BassAttacks >= 5) and (LBars[B].ChordAttacks >= 4) and
              ((AProfile.BassPulse01 >= 0.28) or (AProfile.SubBeatDrive01 >= 0.22)) then
        LBars[B].TexIdx := SL_TEX_PALM_CHUG
      else if (LBars[B].ChordActiveCells >= 5) and (LBars[B].ChordAttacks <= 2) then
        LBars[B].TexIdx := SL_TEX_HALFTIME_HEAVY
      else if (LBars[B].BassAttacks >= 3) or (LBars[B].ChordAttacks >= 3) then
        LBars[B].TexIdx := SL_TEX_POWER_RIFF
      else
        LBars[B].TexIdx := SL_TEX_BLUES_POCKET;
    end
    else if LIsCleanPluck then
    begin
      if LBars[B].ChordAttacks >= 3 then
        LBars[B].TexIdx := SL_TEX_STRUM_GROOVE
      else if (LBars[B].LeadAttacks >= 4) and (AProfile.Brightness01 >= 0.16) then
        LBars[B].TexIdx := SL_TEX_CHIME_EIGHTH
      else if LBars[B].ArcIdx in [SL_ARC_DROP, SL_ARC_INTRO] then
        LBars[B].TexIdx := SL_TEX_OPEN_WASH
      else
        LBars[B].TexIdx := SL_TEX_WARM_POCKET;
    end
    else if LIsAmbient then
    begin
      if LBars[B].LeadAttacks >= 5 then
        LBars[B].TexIdx := SL_TEX_ARPEGGIO_FLOW
      else if LRatio >= 1.10 then
        LBars[B].TexIdx := SL_TEX_WARM_POCKET
      else
        LBars[B].TexIdx := SL_TEX_OPEN_WASH;
    end
    else
    begin
      // Electronic / Synth / Lo-Fi beat continuum driven by observed bass/chord/lead motion
      // Gate 16th-note arp classification on genuine 16th-note pulse (not 8th-note lo-fi groove!)
      if AProfile.Valid and
         ((AProfile.PulseSubdivision >= 4) or (AProfile.SubBeatDrive01 >= 0.52) or
          ((AProfile.SixteenthCoherence >= 10.0) and (AProfile.SubBeatDrive01 >= 0.42))) then
      begin
        if (LBars[B].ArcIdx = SL_ARC_DROP) and (LRatio < 0.75) then
          LBars[B].TexIdx := SL_TEX_OPEN_WASH
        else if (LBars[B].ArcIdx = SL_ARC_PEAK) and (LBars[B].LeadAttacks >= 4) then
          LBars[B].TexIdx := SL_TEX_ARP16_UPDOWN
        else if (LBars[B].LeadAttacks >= 3) or (LRatio >= 1.05) then
          LBars[B].TexIdx := SL_TEX_ARP16_UP
        else if LBars[B].BassOctaveJumps >= 2 then
          LBars[B].TexIdx := SL_TEX_OCTAVE_PUMP
        else if (LBars[B].BassAttacks >= 5) and
                ((not AProfile.Valid) or (AProfile.BassPulse01 >= 0.24) or
                 (AProfile.SubBeatDrive01 >= 0.28) or (AProfile.BassEighthCoherence >= 3.5)) then
          LBars[B].TexIdx := SL_TEX_EIGHTH_DRIVE
        else
          LBars[B].TexIdx := SL_TEX_GATED_PULSE;
      end
      else
      begin
        if (LBars[B].ArcIdx = SL_ARC_DROP) or (LRatio < 0.74) then
          LBars[B].TexIdx := SL_TEX_OPEN_WASH
        else if LBars[B].BassOctaveJumps >= 2 then
          LBars[B].TexIdx := SL_TEX_OCTAVE_PUMP
        else if (LBars[B].BassAttacks >= 5) and
                ((not AProfile.Valid) or (AProfile.BassPulse01 >= 0.24) or
                 (AProfile.SubBeatDrive01 >= 0.28) or (AProfile.BassEighthCoherence >= 3.5)) then
          LBars[B].TexIdx := SL_TEX_EIGHTH_DRIVE
        else if (LBars[B].LeadAttacks >= 4) and (AProfile.Brightness01 >= 0.20) then
          LBars[B].TexIdx := SL_TEX_CHIME_EIGHTH
        else
          LBars[B].TexIdx := SL_TEX_WARM_POCKET;
      end;
    end;

    // 3) Classify observed bar-level Tempo & Metric Feel directly from physical
    //    audio per-bar tempo/pulse observations + bar drum/chord cadence
    LHalfR := 0.0;
    LDblR := 0.0;
    LConf := 0.0;
    LBarTempoR := 1.0;
    LTrustTempoObs := False;
    LTempoBarIdx := B + Ord((LDownbeatShift >= 5) and (B + 1 <= High(ABarTempos)));
    if (LTempoBarIdx <= High(ABarTempos)) and (ABarTempos[LTempoBarIdx].Confidence >= 0.10) then
    begin
      LHalfR := ABarTempos[LTempoBarIdx].HalfTimeRatio;
      LDblR := ABarTempos[LTempoBarIdx].DoubleTimeRatio;
      LConf := ABarTempos[LTempoBarIdx].Confidence;
      { Guard tempo-ratio accumulation & feel classification against low-confidence
        octave/subharmonic window outliers while still capturing genuine high-confidence
        multi-tempo sections. }
      if (LConf >= 0.16) and
         (((LWinRatio >= 0.88) and (LWinRatio <= 1.14)) or (LConf >= 0.35)) then
      begin
        LTrustTempoObs := True;
        LBarTempoR := Max(0.78, Min(1.22, LWinRatio * ABarTempos[LTempoBarIdx].TempoRatio));
        if LTempoObsCount = 0 then
        begin
          LMinTempoR := LBarTempoR;
          LMaxTempoR := LBarTempoR;
        end
        else
        begin
          if LBarTempoR < LMinTempoR then LMinTempoR := LBarTempoR;
          if LBarTempoR > LMaxTempoR then LMaxTempoR := LBarTempoR;
        end;
        LSumTempoR := LSumTempoR + LBarTempoR;
        LSumTempoSq := LSumTempoSq + LBarTempoR * LBarTempoR;
        Inc(LTempoObsCount);
      end;
    end;
    LBars[B].TempoRatio := LBarTempoR;

    if (LBars[B].ArcIdx = SL_ARC_DROP) or ((LRatio < 0.72) and (LBars[B].DrumHits <= 3)) then
      LBars[B].FeelIdx := SL_FEEL_BREAKDOWN
    else if (LHalfR >= 0.54) and (LDblR < 0.48) then
      LBars[B].FeelIdx := SL_FEEL_HALFTIME
    else if ((B >= LBarCount - 2) or (LBars[B].ArcIdx in [SL_ARC_RESOLVE, SL_ARC_DROP])) and
            ((LBarTempoR <= 0.960) or ((LPrevTempoR > 0.0) and (LBarTempoR <= LPrevTempoR - 0.070))) then
      LBars[B].FeelIdx := SL_FEEL_RITARD
    else if LBarTempoR <= 0.935 then
      LBars[B].FeelIdx := SL_FEEL_PULLBACK
    else if (LDblR >= 0.54) or ((LBars[B].DrumHits >= 12) and (LBars[B].BassAttacks >= 5) and (LBarTempoR >= 1.01)) then
      LBars[B].FeelIdx := SL_FEEL_DOUBLETIME
    else if LBarTempoR >= 1.055 then
      LBars[B].FeelIdx := SL_FEEL_PUSH
    else if ((LBars[B].SnareHalfHits > 0) and (LBars[B].SnareBackbeatHits = 0)) or
            ((LBars[B].TexIdx = SL_TEX_HALFTIME_HEAVY) and
             ((LHalfR >= 0.46) or ((LConf < 0.10) and (LBars[B].ChordAttacks <= 2) and (LBars[B].DrumHits <= 7)))) then
      LBars[B].FeelIdx := SL_FEEL_HALFTIME
    else
      LBars[B].FeelIdx := SL_FEEL_STEADY;

    // Accumulate corpus counts
    A := LBars[B].ArcIdx;
    T := LBars[B].TexIdx;
    F := LBars[B].FeelIdx;
    Result.ArcWeights[A] := Result.ArcWeights[A] + 1.0;
    Result.TexWeights[T] := Result.TexWeights[T] + 1.0;
    Result.FeelWeights[F] := Result.FeelWeights[F] + 1.0;
    Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] + 1.0;
    Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] + 1.0;
    Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] + 1.0;
    if LPrevArc >= 0 then
      Result.ArcTrans[LPrevArc, A] := Result.ArcTrans[LPrevArc, A] + 1.0;
    if LPrevTex >= 0 then
      Result.TexTrans[LPrevTex, T] := Result.TexTrans[LPrevTex, T] + 1.0;
    if LPrevFeel >= 0 then
      Result.FeelTrans[LPrevFeel, F] := Result.FeelTrans[LPrevFeel, F] + 1.0;

    LSumBass := LSumBass + LBars[B].BassAttacks;
    LSumChord := LSumChord + LBars[B].ChordAttacks;
    LSumPoly := LSumPoly + LPolyMean;
    LSumLead := LSumLead + LBars[B].LeadAttacks;
    LSumDrums := LSumDrums + LBars[B].DrumHits;

    LPrevArc := A;
    LPrevTex := T;
    LPrevFeel := F;
    LPrevRatio := LRatio;
    if LTrustTempoObs then LPrevTempoR := LBarTempoR;
  end;

  // Normalize probability distributions
  NormalizeVector(Result.ArcWeights);
  NormalizeVector(Result.TexWeights);
  NormalizeVector(Result.FeelWeights);
  for A := 0 to StyleArcCount - 1 do
  begin
    LRowSum := 0.0;
    for A2 := 0 to StyleArcCount - 1 do LRowSum := LRowSum + Result.ArcTrans[A, A2];
    if LRowSum > 1e-9 then
      for A2 := 0 to StyleArcCount - 1 do Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] / LRowSum;

    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.ArcTexCooccur[A, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.ArcTexCooccur[A, T2] := Result.ArcTexCooccur[A, T2] / LRowSum;

    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.ArcFeelCooccur[A, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.ArcFeelCooccur[A, F2] := Result.ArcFeelCooccur[A, F2] / LRowSum;
  end;
  for T := 0 to StyleTexCount - 1 do
  begin
    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.TexTrans[T, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.TexTrans[T, T2] := Result.TexTrans[T, T2] / LRowSum;

    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.TexFeelCooccur[T, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.TexFeelCooccur[T, F2] := Result.TexFeelCooccur[T, F2] / LRowSum;
  end;
  for F := 0 to StyleFeelCount - 1 do
  begin
    LRowSum := 0.0;
    for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.FeelTrans[F, F2];
    if LRowSum > 1e-9 then
      for F2 := 0 to StyleFeelCount - 1 do Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] / LRowSum;
  end;

  Result.HasLearnedTempoFeel := True;
  if LTempoObsCount >= 2 then
  begin
    LMeanTempoR := LSumTempoR / LTempoObsCount;
    LVarTempoR := Max(0.0, (LSumTempoSq / LTempoObsCount) - LMeanTempoR * LMeanTempoR);
    Result.TempoSpreadRatio := Min(0.22, Max(Sqrt(LVarTempoR), 0.5 * (LMaxTempoR - LMinTempoR)));
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LMinTempoR));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LMaxTempoR));
  end
  else
  begin
    Result.TempoSpreadRatio := 0.0;
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LMinTempoR));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LMaxTempoR));
  end;

  Result.Valid := True;
  Result.SourceBarCount := LValidBars;
  Result.SourceClipCount := 1;
  Result.OriginSummary := Trim(AOrigin);
  if Result.OriginSummary = '' then Result.OriginSummary := 'corpus-recording';
  Result.AvgBassAttacks := LSumBass / LValidBars;
  Result.AvgChordAttacks := LSumChord / LValidBars;
  Result.AvgChordPolyphony := LSumPoly / LValidBars;
  Result.AvgLeadAttacks := LSumLead / LValidBars;
  Result.AvgDrumHits := LSumDrums / LValidBars;
  if LMedEnergy > 1e-6 then
    Result.AvgDynamicSpread := Min(1.0, (LMaxEnergy - LMinEnergy) / (LMedEnergy * 1.5))
  else
    Result.AvgDynamicSpread := 0.0;

  { Bars were already iterated natively from LDownbeatShift in Beat-1 coordinates,
    so the 8-step bass/chord/drum groove profile needs direct normalization only. }
  for S := 0 to 7 do
  begin
    Result.BassStepProb[S] := Min(1.0, LStepBassCnt[S] / LValidBars);
    Result.ChordStepProb[S] := Min(1.0, LStepChordCnt[S] / LValidBars);
    for D := 0 to 2 do
    begin
      Result.DrumStepProb[D, S] := Min(1.0, LStepDrumCnt[D, S] / LValidBars);
      if LStepDrumCnt[D, S] > 0.0 then
        Result.DrumStepVel[D, S] := Min(1.0, LStepDrumVel[D, S] / LStepDrumCnt[D, S])
      else
        Result.DrumStepVel[D, S] := 0.0;
    end;
  end;
  Result.HasLearnedGroove := True;
end;

function MotifSimilarity(const A, B: TLearnedMotifItem): Double;
var
  S, LRhythmMatch, LPitchPairs: Integer;
  LPitchDiffSum: Double;
begin
  LRhythmMatch := 0;
  LPitchPairs := 0;
  LPitchDiffSum := 0.0;
  for S := 0 to 15 do
  begin
    if A.Action[S] = B.Action[S] then Inc(LRhythmMatch);
    if (A.Action[S] <> lmsRest) and (B.Action[S] <> lmsRest) then
    begin
      Inc(LPitchPairs);
      LPitchDiffSum := LPitchDiffSum + Abs(A.RelSemitone[S] - B.RelSemitone[S]);
    end;
  end;
  if LPitchPairs > 0 then
    Result := 0.55 * (LRhythmMatch / 16.0) + 0.45 * Max(0.0, 1.0 - (LPitchDiffSum / LPitchPairs) / 5.0)
  else
    Result := LRhythmMatch / 16.0;
end;

function LearnMotifBankFromGrid(const AGrid: TProposedMusicalGrid;
  const AProfile: TAcousticProfile; const AOrigin: String): TLearnedMotifBank;
type
  TCandidateMotif = record
    Item: TLearnedMotifItem;
    Score: Double;
  end;
var
  LTotalCells, LStart, S, C, I, J, K, LRootPC, LAnchorMidi: Integer;
  LUseSopranoFallback: Boolean;
  LLeadCountInWin, LPrevPitch, LIntervalCount, LDistinctCount, LAttackSteps, LHoldSteps: Integer;
  LPitch, LVel, LRel, LCurRole, LPrevRole, LDensIdx: Integer;
  LIntervalSum, LScore, LRowSum, LWeightSum: Double;
  LFrame: TChordFrame;
  LCand: TLearnedMotifItem;
  LCands: array of TCandidateMotif;
  LSeenPC: array[-12..24] of Boolean;
  LMerged: Boolean;
  LMaxKeep: Integer;
  LTmp: TCandidateMotif;
  LTag: String;
  LIsAcoustic, LIsRock, LIsSpaciousBlues, LAllowDrums: Boolean;
begin
  Result := DefaultLearnedMotifBank;
  LTotalCells := Length(AGrid.Frames);
  if LTotalCells < 16 then Exit;

  LTag := Trim(AOrigin);
  if LTag = '' then LTag := 'corpus-recording';
  LAllowDrums := (not AProfile.Valid) or (AProfile.DrumPresence01 >= 0.20);
  LIsAcoustic := AProfile.Valid and (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]);
  LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50);

  SetLength(LCands, 0);
  LRootPC := 0;
  LPrevRole := -1;

  // Slide downbeat-aligned 2-bar (16-step) windows with hop = 8 cells
  LStart := ComputeMusicalGridDownbeatShift(AGrid, LAllowDrums);
  if LTotalCells - LStart < 16 then
    LStart := 0;
  while LStart + 16 <= LTotalCells do
  begin
    // Check if Role 2 (Lead) has notes in this 16-step window; if sparse (e.g. solo piano),
    // fall back cleanly to the soprano (top) voice of Role 1 Harmony!
    LLeadCountInWin := 0;
    for S := 0 to 15 do
    begin
      LFrame := AGrid.Frames[LStart + S];
      if (Length(LFrame) > 2) and (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
        Inc(LLeadCountInWin);
    end;
    LUseSopranoFallback := (LLeadCountInWin < 2);

    LCand := Default(TLearnedMotifItem);
    LCand.SourceTag := LTag;
    for I := -12 to 24 do LSeenPC[I] := False;
    LPrevPitch := -999;
    LIntervalSum := 0.0;
    LIntervalCount := 0;
    LDistinctCount := 0;
    LAttackSteps := 0;
    LHoldSteps := 0;

    for S := 0 to 15 do
    begin
      C := LStart + S;
      LFrame := AGrid.Frames[C];

      // Track current chord root pitch class from Bass (Role 0) or lowest Harmony tone (Role 1)
      if (Length(LFrame) > 0) and (LFrame[0].Action <> caRest) and (Length(LFrame[0].Tones) > 0) then
        LRootPC := LFrame[0].Tones[0].Pitch mod 12
      else if (Length(LFrame) > 1) and (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
        LRootPC := LFrame[1].Tones[0].Pitch mod 12;

      LPitch := -1;
      LVel := 76;
      LCand.Action[S] := lmsRest;
      if (not LUseSopranoFallback) and (Length(LFrame) > 2) and
         (LFrame[2].Action <> caRest) and (Length(LFrame[2].Tones) > 0) then
      begin
        LPitch := LFrame[2].Tones[High(LFrame[2].Tones)].Pitch;
        LVel := LFrame[2].Tones[High(LFrame[2].Tones)].Velocity;
        if LFrame[2].Action = caAttack then LCand.Action[S] := lmsAttack
        else LCand.Action[S] := lmsHold;
      end
      else if LUseSopranoFallback and (Length(LFrame) > 1) and
              (LFrame[1].Action <> caRest) and (Length(LFrame[1].Tones) > 0) then
      begin
        LPitch := LFrame[1].Tones[High(LFrame[1].Tones)].Pitch;
        LVel := LFrame[1].Tones[High(LFrame[1].Tones)].Velocity;
        if LFrame[1].Action = caAttack then LCand.Action[S] := lmsAttack
        else LCand.Action[S] := lmsHold;
      end;

      if (S = 0) and (LCand.Action[S] = lmsHold) then
        LCand.Action[S] := lmsAttack;
      if (S > 0) and (LCand.Action[S] = lmsHold) and (LCand.Action[S - 1] = lmsRest) then
        LCand.Action[S] := lmsAttack;

      if (LCand.Action[S] <> lmsRest) and (LPitch >= 0) then
      begin
        LAnchorMidi := 60 + LRootPC;
        LRel := LPitch - LAnchorMidi;
        while LRel > 14 do Dec(LRel, 12);
        while LRel < -5 do Inc(LRel, 12);
        if LRel < -12 then LRel := -12
        else if LRel > 24 then LRel := 24;
        LCand.RelSemitone[S] := LRel;
        LCand.Accent[S] := Byte(Max(36, Min(126, LVel)));
        Inc(LCand.ActiveSteps);
        if LCand.Action[S] = lmsAttack then
          Inc(LAttackSteps)
        else if LCand.Action[S] = lmsHold then
          Inc(LHoldSteps);
        if not LSeenPC[LRel] then
        begin
          LSeenPC[LRel] := True;
          Inc(LDistinctCount);
        end;
        if (LCand.Action[S] = lmsAttack) and (LPrevPitch > -900) then
        begin
          LIntervalSum := LIntervalSum + Abs(LRel - LPrevPitch);
          Inc(LIntervalCount);
        end;
        LPrevPitch := LRel;
      end
      else
      begin
        LCand.Action[S] := lmsRest;
        LCand.RelSemitone[S] := 0;
        LCand.Accent[S] := 0;
        Inc(LCand.RestSteps);
      end;
    end;

    LCand.DistinctPitches := Byte(LDistinctCount);
    if LIntervalCount > 0 then
      LCand.MeanInterval := LIntervalSum / LIntervalCount
    else
      LCand.MeanInterval := 0.0;

    // Observe phrase density & role statistics on every 2-bar window
    // Classify density from fresh note attacks (not held sustain tails!) so dreamy
    // sustained Rhodes/lo-fi melodies stay lyrical/sparse instead of driving_peak.
    Inc(Result.SourcePhraseCount);
    if (LCand.ActiveSteps <= 2) or (LAttackSteps <= 1) then
      LDensIdx := SL_DENS_TACET
    else if LAttackSteps <= 5 then
      LDensIdx := SL_DENS_SPARSE_SING
    else if LAttackSteps <= 9 then
      LDensIdx := SL_DENS_LYRICAL_HOOK
    else
      LDensIdx := SL_DENS_DRIVING_PEAK;
    Result.DensityWeights[LDensIdx] := Result.DensityWeights[LDensIdx] + 1.0;

    if LCand.ActiveSteps <= 2 then
      LCurRole := SL_ROLE_BREATH
    else if (LDistinctCount >= 3) and (LCand.ActiveSteps >= 4) then
    begin
      if (Result.SourcePhraseCount mod 3) = 0 then
        LCurRole := SL_ROLE_LEARNED_VAR
      else
        LCurRole := SL_ROLE_LEARNED_MOTIF;
    end
    else if LIsAcoustic then
      LCurRole := SL_ROLE_NATIVE_FOLLOW
    else if LIsSpaciousBlues then
      LCurRole := SL_ROLE_BLUES_VOCAL
    else if LIsRock then
      LCurRole := SL_ROLE_RIFF_UNISON
    else
      LCurRole := SL_ROLE_CALL_RESP;

    Result.RoleWeights[LCurRole] := Result.RoleWeights[LCurRole] + 1.0;
    if LPrevRole >= 0 then
      Result.RoleTrans[LPrevRole, LCurRole] := Result.RoleTrans[LPrevRole, LCurRole] + 1.0;
    LPrevRole := LCurRole;

    // Score candidate motif singability & richness, deduplicating into bank
    if (LCand.ActiveSteps >= 3) and (LDistinctCount >= 2) then
    begin
      LScore := 1.0;
      // Reward melodic pitch variety
      LScore := LScore + Min(5.0, LDistinctCount * 0.95);
      // Reward sustained lyrical notes (holds)
      if LHoldSteps >= 2 then
        LScore := LScore + 1.6
      else if LHoldSteps >= 1 then
        LScore := LScore + 0.6;
      // Reward natural musical breathing (3..10 rest steps out of 16)
      if (LCand.RestSteps >= 3) and (LCand.RestSteps <= 10) then
        LScore := LScore + 2.4
      else if LCand.RestSteps >= 1 then
        LScore := LScore + 1.0;
      // Reward singable / idiomatic melodic intervals (1.2..5.5 semitones average)
      if (LCand.MeanInterval >= 1.2) and (LCand.MeanInterval <= 5.5) then
        LScore := LScore + 2.0
      else if (LCand.MeanInterval >= 1.0) and (LCand.MeanInterval <= 6.5) then
        LScore := LScore + 0.8;
      // Penalize hyperactive chord-hopping chatter & wide harmonic-bleed leaps
      if LAttackSteps >= 11 then
        LScore := LScore - 2.8;
      if LCand.MeanInterval > 6.5 then
        LScore := LScore - 1.8;
      if not LUseSopranoFallback then
        LScore := LScore + 0.8;
      if LScore < 0.25 then
        LScore := 0.25;

      LCand.Weight := 1.0;
      LMerged := False;
      for I := 0 to High(LCands) do
      begin
        if MotifSimilarity(LCands[I].Item, LCand) >= 0.84 then
        begin
          LCands[I].Item.Weight := LCands[I].Item.Weight + 1.0;
          if LScore > LCands[I].Score then
            LCands[I].Score := LScore;
          LMerged := True;
          Break;
        end;
      end;
      if not LMerged then
      begin
        K := Length(LCands);
        SetLength(LCands, K + 1);
        LCands[K].Item := LCand;
        LCands[K].Score := LScore;
      end;
    end;

    Inc(LStart, 8);
  end;

  if Result.SourcePhraseCount < 1 then Exit;

  // Sort candidates by (Score * Sqrt(Weight)) descending
  for I := 0 to High(LCands) - 1 do
    for J := I + 1 to High(LCands) do
      if (LCands[J].Score * Sqrt(LCands[J].Item.Weight)) >
         (LCands[I].Score * Sqrt(LCands[I].Item.Weight)) then
      begin
        LTmp := LCands[I];
        LCands[I] := LCands[J];
        LCands[J] := LTmp;
      end;

  LMaxKeep := Min(8, Length(LCands));
  SetLength(Result.Motifs, LMaxKeep);
  LWeightSum := 0.0;
  for I := 0 to LMaxKeep - 1 do
  begin
    Result.Motifs[I] := LCands[I].Item;
    Result.Motifs[I].Weight := LCands[I].Score * Sqrt(LCands[I].Item.Weight);
    LWeightSum := LWeightSum + Result.Motifs[I].Weight;
  end;
  if LWeightSum > 1e-9 then
    for I := 0 to LMaxKeep - 1 do
      Result.Motifs[I].Weight := Result.Motifs[I].Weight / LWeightSum;

  // Normalize role & density distributions
  NormalizeVector(Result.RoleWeights);
  NormalizeVector(Result.DensityWeights);
  for I := 0 to StyleRoleCount - 1 do
  begin
    LRowSum := 0.0;
    for J := 0 to StyleRoleCount - 1 do LRowSum := LRowSum + Result.RoleTrans[I, J];
    if LRowSum > 1e-9 then
      for J := 0 to StyleRoleCount - 1 do Result.RoleTrans[I, J] := Result.RoleTrans[I, J] / LRowSum;
  end;

  Result.Valid := (Length(Result.Motifs) > 0) or (Result.SourcePhraseCount >= 2);
  Result.OriginSummary := LTag;
end;

function FormatBlendedOrigin(const ALabels: array of String;
  const AWeights: array of Double): String;
var
  LNames: array of String;
  LWts: array of Double;
  I, J, K: Integer;
  LLabel: String;
  LW, LSum: Double;
  LFound: Boolean;
begin
  Result := '';
  LNames := nil;
  LWts := nil;
  LSum := 0.0;
  for I := 0 to High(ALabels) do
  begin
    LLabel := Trim(ALabels[I]);
    if LLabel = '' then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSum := LSum + LW;
    LFound := False;
    for J := 0 to High(LNames) do
      if LNames[J] = LLabel then
      begin
        LWts[J] := LWts[J] + LW;
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      K := Length(LNames);
      SetLength(LNames, K + 1);
      SetLength(LWts, K + 1);
      LNames[K] := LLabel;
      LWts[K] := LW;
    end;
  end;
  if (Length(LNames) = 0) or (LSum <= 1e-9) then Exit;
  if Length(LNames) = 1 then Exit(LNames[0]);
  for I := 0 to High(LNames) do
  begin
    if I > 0 then Result := Result + ' + ';
    Result := Result + Format('%d%% %s', [Round((LWts[I] / LSum) * 100.0), LNames[I]]);
  end;
end;

function BlendProductionCorpora(const ACorpora: array of TLearnedProductionCorpus;
  const AWeights: array of Double): TLearnedProductionCorpus;
var
  I, A, A2, T, T2, F, F2, D, S, LCount, LIdx: Integer;
  LW, LSumW, LFeelSumW, LGrooveSumW, LRowSum: Double;
  LDrumVelWeight: array[0..2, 0..7] of Double;
  LLabels: array of String;
  LWts: array of Double;
begin
  Result := DefaultLearnedProductionCorpus;
  LSumW := 0.0;
  LFeelSumW := 0.0;
  LGrooveSumW := 0.0;
  for D := 0 to 2 do
    for S := 0 to 7 do
      LDrumVelWeight[D, S] := 0.0;
  LCount := 0;
  for I := 0 to High(ACorpora) do
  begin
    if not ACorpora[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSumW := LSumW + LW;
    if ACorpora[I].HasLearnedTempoFeel then
      LFeelSumW := LFeelSumW + LW;
    if ACorpora[I].HasLearnedGroove then
      LGrooveSumW := LGrooveSumW + LW;
    Inc(LCount);
  end;
  if (LCount = 0) or (LSumW <= 1e-9) then Exit;

  SetLength(LLabels, LCount);
  SetLength(LWts, LCount);
  Result.ObservedMinTempoRatio := 1.0;
  Result.ObservedMaxTempoRatio := 1.0;
  LIdx := 0;
  for I := 0 to High(ACorpora) do
  begin
    if not ACorpora[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LW := LW / LSumW;

    Result.SourceBarCount := Result.SourceBarCount + ACorpora[I].SourceBarCount;
    Result.SourceClipCount := Result.SourceClipCount + Max(1, ACorpora[I].SourceClipCount);
    LLabels[LIdx] := ACorpora[I].OriginSummary;
    LWts[LIdx] := LW;
    Inc(LIdx);

    for A := 0 to StyleArcCount - 1 do
    begin
      Result.ArcWeights[A] := Result.ArcWeights[A] + LW * ACorpora[I].ArcWeights[A];
      for A2 := 0 to StyleArcCount - 1 do
        Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] + LW * ACorpora[I].ArcTrans[A, A2];
      for T := 0 to StyleTexCount - 1 do
        Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] + LW * ACorpora[I].ArcTexCooccur[A, T];
    end;
    for T := 0 to StyleTexCount - 1 do
    begin
      Result.TexWeights[T] := Result.TexWeights[T] + LW * ACorpora[I].TexWeights[T];
      for T2 := 0 to StyleTexCount - 1 do
        Result.TexTrans[T, T2] := Result.TexTrans[T, T2] + LW * ACorpora[I].TexTrans[T, T2];
    end;
    if ACorpora[I].HasLearnedTempoFeel and (LFeelSumW > 1e-9) then
    begin
      for F := 0 to StyleFeelCount - 1 do
      begin
        Result.FeelWeights[F] := Result.FeelWeights[F] + LW * ACorpora[I].FeelWeights[F];
        for F2 := 0 to StyleFeelCount - 1 do
          Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] + LW * ACorpora[I].FeelTrans[F, F2];
      end;
      for A := 0 to StyleArcCount - 1 do
        for F := 0 to StyleFeelCount - 1 do
          Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] + LW * ACorpora[I].ArcFeelCooccur[A, F];
      for T := 0 to StyleTexCount - 1 do
        for F := 0 to StyleFeelCount - 1 do
          Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] + LW * ACorpora[I].TexFeelCooccur[T, F];
      Result.TempoSpreadRatio := Result.TempoSpreadRatio + LW * ACorpora[I].TempoSpreadRatio;
      if ACorpora[I].ObservedMinTempoRatio < Result.ObservedMinTempoRatio then
        Result.ObservedMinTempoRatio := ACorpora[I].ObservedMinTempoRatio;
      if ACorpora[I].ObservedMaxTempoRatio > Result.ObservedMaxTempoRatio then
        Result.ObservedMaxTempoRatio := ACorpora[I].ObservedMaxTempoRatio;
    end;
    if ACorpora[I].HasLearnedGroove and (LGrooveSumW > 1e-9) then
    begin
      for S := 0 to 7 do
      begin
        Result.BassStepProb[S] := Result.BassStepProb[S] + LW * ACorpora[I].BassStepProb[S];
        Result.ChordStepProb[S] := Result.ChordStepProb[S] + LW * ACorpora[I].ChordStepProb[S];
        for D := 0 to 2 do
        begin
          Result.DrumStepProb[D, S] := Result.DrumStepProb[D, S] + LW * ACorpora[I].DrumStepProb[D, S];
          Result.DrumStepVel[D, S] := Result.DrumStepVel[D, S] + LW * ACorpora[I].DrumStepProb[D, S] * ACorpora[I].DrumStepVel[D, S];
          LDrumVelWeight[D, S] := LDrumVelWeight[D, S] + LW * ACorpora[I].DrumStepProb[D, S];
        end;
      end;
    end;
    Result.AvgBassAttacks := Result.AvgBassAttacks + LW * ACorpora[I].AvgBassAttacks;
    Result.AvgChordAttacks := Result.AvgChordAttacks + LW * ACorpora[I].AvgChordAttacks;
    Result.AvgChordPolyphony := Result.AvgChordPolyphony + LW * ACorpora[I].AvgChordPolyphony;
    Result.AvgLeadAttacks := Result.AvgLeadAttacks + LW * ACorpora[I].AvgLeadAttacks;
    Result.AvgDrumHits := Result.AvgDrumHits + LW * ACorpora[I].AvgDrumHits;
    Result.AvgDynamicSpread := Result.AvgDynamicSpread + LW * ACorpora[I].AvgDynamicSpread;
  end;

  NormalizeVector(Result.ArcWeights);
  NormalizeVector(Result.TexWeights);
  if LFeelSumW > 1e-9 then
  begin
    Result.HasLearnedTempoFeel := True;
    NormalizeVector(Result.FeelWeights);
    if LFeelSumW < LSumW then
      Result.TempoSpreadRatio := Result.TempoSpreadRatio * (LSumW / LFeelSumW);
  end;
  for A := 0 to StyleArcCount - 1 do
  begin
    LRowSum := 0.0;
    for A2 := 0 to StyleArcCount - 1 do LRowSum := LRowSum + Result.ArcTrans[A, A2];
    if LRowSum > 1e-9 then
      for A2 := 0 to StyleArcCount - 1 do Result.ArcTrans[A, A2] := Result.ArcTrans[A, A2] / LRowSum;

    LRowSum := 0.0;
    for T := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.ArcTexCooccur[A, T];
    if LRowSum > 1e-9 then
      for T := 0 to StyleTexCount - 1 do Result.ArcTexCooccur[A, T] := Result.ArcTexCooccur[A, T] / LRowSum;

    if Result.HasLearnedTempoFeel then
    begin
      LRowSum := 0.0;
      for F := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.ArcFeelCooccur[A, F];
      if LRowSum > 1e-9 then
        for F := 0 to StyleFeelCount - 1 do Result.ArcFeelCooccur[A, F] := Result.ArcFeelCooccur[A, F] / LRowSum;
    end;
  end;
  for T := 0 to StyleTexCount - 1 do
  begin
    LRowSum := 0.0;
    for T2 := 0 to StyleTexCount - 1 do LRowSum := LRowSum + Result.TexTrans[T, T2];
    if LRowSum > 1e-9 then
      for T2 := 0 to StyleTexCount - 1 do Result.TexTrans[T, T2] := Result.TexTrans[T, T2] / LRowSum;

    if Result.HasLearnedTempoFeel then
    begin
      LRowSum := 0.0;
      for F := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.TexFeelCooccur[T, F];
      if LRowSum > 1e-9 then
        for F := 0 to StyleFeelCount - 1 do Result.TexFeelCooccur[T, F] := Result.TexFeelCooccur[T, F] / LRowSum;
    end;
  end;
  if Result.HasLearnedTempoFeel then
    for F := 0 to StyleFeelCount - 1 do
    begin
      LRowSum := 0.0;
      for F2 := 0 to StyleFeelCount - 1 do LRowSum := LRowSum + Result.FeelTrans[F, F2];
      if LRowSum > 1e-9 then
        for F2 := 0 to StyleFeelCount - 1 do Result.FeelTrans[F, F2] := Result.FeelTrans[F, F2] / LRowSum;
    end;
  if LGrooveSumW > 1e-9 then
  begin
    Result.HasLearnedGroove := True;
    LRowSum := LSumW / LGrooveSumW;
    for S := 0 to 7 do
    begin
      Result.BassStepProb[S] := Min(1.0, Result.BassStepProb[S] * LRowSum);
      Result.ChordStepProb[S] := Min(1.0, Result.ChordStepProb[S] * LRowSum);
      for D := 0 to 2 do
      begin
        Result.DrumStepProb[D, S] := Min(1.0, Result.DrumStepProb[D, S] * LRowSum);
        if LDrumVelWeight[D, S] > 1e-9 then
          Result.DrumStepVel[D, S] := Min(1.0, Result.DrumStepVel[D, S] / LDrumVelWeight[D, S])
        else
          Result.DrumStepVel[D, S] := 0.0;
      end;
    end;
  end;

  Result.Valid := True;
  Result.OriginSummary := FormatBlendedOrigin(LLabels, LWts);
end;

function BlendMotifBanks(const ABanks: array of TLearnedMotifBank;
  const AWeights: array of Double): TLearnedMotifBank;
var
  I, J, K, R, R2, D, LCount, LIdx, LQuota, LKeep: Integer;
  LW, LSumW, LRowSum, LDonorWeightSum, LFinalWeightSum: Double;
  LPool: TLearnedMotifItems;
  LItem, LTmp: TLearnedMotifItem;
  LLabels: array of String;
  LWts: array of Double;
  LMerged: Boolean;
begin
  Result := DefaultLearnedMotifBank;
  LSumW := 0.0;
  LCount := 0;
  for I := 0 to High(ABanks) do
  begin
    if not ABanks[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LSumW := LSumW + LW;
    Inc(LCount);
  end;
  if (LCount = 0) or (LSumW <= 1e-9) then Exit;

  LPool := nil;
  SetLength(LLabels, LCount);
  SetLength(LWts, LCount);
  LIdx := 0;
  for I := 0 to High(ABanks) do
  begin
    if not ABanks[I].Valid then Continue;
    if I <= High(AWeights) then LW := Max(0.0, AWeights[I]) else LW := 1.0;
    if LW <= 0.0 then Continue;
    LW := LW / LSumW;

    Result.SourcePhraseCount := Result.SourcePhraseCount + ABanks[I].SourcePhraseCount;
    LLabels[LIdx] := ABanks[I].OriginSummary;
    LWts[LIdx] := LW;
    Inc(LIdx);

    for R := 0 to StyleRoleCount - 1 do
    begin
      Result.RoleWeights[R] := Result.RoleWeights[R] + LW * ABanks[I].RoleWeights[R];
      for R2 := 0 to StyleRoleCount - 1 do
        Result.RoleTrans[R, R2] := Result.RoleTrans[R, R2] + LW * ABanks[I].RoleTrans[R, R2];
    end;
    for D := 0 to StyleDensCount - 1 do
      Result.DensityWeights[D] := Result.DensityWeights[D] + LW * ABanks[I].DensityWeights[D];

    // Proportionally pull top motifs from every active donor so blends preserve BOTH donors!
    LQuota := Min(Length(ABanks[I].Motifs), Max(2, Round(LW * MaximumLearnedMotifs) + 1));
    LDonorWeightSum := 0.0;
    for J := 0 to LQuota - 1 do
      LDonorWeightSum := LDonorWeightSum + Max(0.01, ABanks[I].Motifs[J].Weight);

    for J := 0 to LQuota - 1 do
    begin
      LItem := ABanks[I].Motifs[J];
      LItem.Weight := LW * (Max(0.01, LItem.Weight) / Max(1e-6, LDonorWeightSum));
      LMerged := False;
      for K := 0 to High(LPool) do
      begin
        if (LPool[K].SourceTag = LItem.SourceTag) and (MotifSimilarity(LPool[K], LItem) >= 0.90) then
        begin
          LPool[K].Weight := LPool[K].Weight + LItem.Weight;
          LMerged := True;
          Break;
        end;
      end;
      if not LMerged then
      begin
        K := Length(LPool);
        SetLength(LPool, K + 1);
        LPool[K] := LItem;
      end;
    end;
  end;

  // Sort pooled motifs by weight descending and cap at MaximumLearnedMotifs (12)
  for I := 0 to High(LPool) - 1 do
    for J := I + 1 to High(LPool) do
      if LPool[J].Weight > LPool[I].Weight then
      begin
        LTmp := LPool[I];
        LPool[I] := LPool[J];
        LPool[J] := LTmp;
      end;

  LKeep := Min(MaximumLearnedMotifs, Length(LPool));
  SetLength(Result.Motifs, LKeep);
  LFinalWeightSum := 0.0;
  for I := 0 to LKeep - 1 do
  begin
    Result.Motifs[I] := LPool[I];
    LFinalWeightSum := LFinalWeightSum + Result.Motifs[I].Weight;
  end;
  if LFinalWeightSum > 1e-9 then
    for I := 0 to LKeep - 1 do
      Result.Motifs[I].Weight := Result.Motifs[I].Weight / LFinalWeightSum;

  NormalizeVector(Result.RoleWeights);
  NormalizeVector(Result.DensityWeights);
  for R := 0 to StyleRoleCount - 1 do
  begin
    LRowSum := 0.0;
    for R2 := 0 to StyleRoleCount - 1 do LRowSum := LRowSum + Result.RoleTrans[R, R2];
    if LRowSum > 1e-9 then
      for R2 := 0 to StyleRoleCount - 1 do Result.RoleTrans[R, R2] := Result.RoleTrans[R, R2] / LRowSum;
  end;

  Result.Valid := (Length(Result.Motifs) > 0) or (Result.SourcePhraseCount >= 2);
  Result.OriginSummary := FormatBlendedOrigin(LLabels, LWts);
end;

function BlendStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double;
  const ABlendAcoustics: Boolean): TLearnedStyleGraph;
var
  I, N: Integer;
  LCorpora: array of TLearnedProductionCorpus;
  LBanks: array of TLearnedMotifBank;
  LProfiles: array of TAcousticProfile;
  LW: array of Double;
begin
  Result := DefaultLearnedStyleGraph;
  N := Length(AStyles);
  if N = 0 then Exit;
  SetLength(LCorpora, N);
  SetLength(LBanks, N);
  SetLength(LProfiles, N);
  SetLength(LW, N);
  for I := 0 to N - 1 do
  begin
    LCorpora[I] := AStyles[I].ProductionCorpus;
    LBanks[I] := AStyles[I].MotifBank;
    LProfiles[I] := AStyles[I].Profile;
    if I <= High(AWeights) then LW[I] := AWeights[I] else LW[I] := 1.0;
  end;
  Result.ProductionCorpus := BlendProductionCorpora(LCorpora, LW);
  Result.MotifBank := BlendMotifBanks(LBanks, LW);
  if ABlendAcoustics then
    Result.Profile := BlendAcousticProfiles(LProfiles, LW);
  Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or Result.Profile.Valid;
  if Result.ProductionCorpus.OriginSummary <> '' then
    Result.DonorLabel := Result.ProductionCorpus.OriginSummary
  else
    Result.DonorLabel := Result.MotifBank.OriginSummary;
end;

function SummarizeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): String;
var
  T, LTop1, LTop2, F, LF1, LF2: Integer;
  LFeelStr: String;
begin
  if not ACorpus.Valid then Exit('Heuristic priors (no corpus grammar)');
  LTop1 := 0;
  LTop2 := -1;
  for T := 1 to StyleTexCount - 1 do
    if ACorpus.TexWeights[T] > ACorpus.TexWeights[LTop1] then LTop1 := T;
  for T := 0 to StyleTexCount - 1 do
    if (T <> LTop1) and (ACorpus.TexWeights[T] > 0.05) and
       ((LTop2 < 0) or (ACorpus.TexWeights[T] > ACorpus.TexWeights[LTop2])) then
      LTop2 := T;
  LFeelStr := '';
  if ACorpus.HasLearnedTempoFeel then
  begin
    LF1 := 0;
    LF2 := -1;
    for F := 1 to StyleFeelCount - 1 do
      if ACorpus.FeelWeights[F] > ACorpus.FeelWeights[LF1] then LF1 := F;
    for F := 0 to StyleFeelCount - 1 do
      if (F <> LF1) and (ACorpus.FeelWeights[F] >= 0.08) and
         ((LF2 < 0) or (ACorpus.FeelWeights[F] > ACorpus.FeelWeights[LF2])) then
        LF2 := F;
    if LF2 >= 0 then
      LFeelStr := Format(' | feel %s %d%%/%s %d%%',
        [Copy(CStyleFeelTokens[LF1], 6, 24), Round(ACorpus.FeelWeights[LF1] * 100),
         Copy(CStyleFeelTokens[LF2], 6, 24), Round(ACorpus.FeelWeights[LF2] * 100)])
    else
      LFeelStr := Format(' | feel %s %d%%',
        [Copy(CStyleFeelTokens[LF1], 6, 24), Round(ACorpus.FeelWeights[LF1] * 100)]);
    if ACorpus.TempoSpreadRatio >= 0.025 then
      LFeelStr := LFeelStr + Format(' (tempo %.2fx..%.2fx)',
        [ACorpus.ObservedMinTempoRatio, ACorpus.ObservedMaxTempoRatio]);
  end;
  if LTop2 >= 0 then
    Result := Format('Corpus-Learned (%d bars: %s %d%%, %s %d%%%s) - %s',
      [ACorpus.SourceBarCount,
       Copy(CStyleTexTokens[LTop1], 5, 32), Round(ACorpus.TexWeights[LTop1] * 100),
       Copy(CStyleTexTokens[LTop2], 5, 32), Round(ACorpus.TexWeights[LTop2] * 100),
       LFeelStr, ACorpus.OriginSummary])
  else
    Result := Format('Corpus-Learned (%d bars: %s %d%%%s) - %s',
      [ACorpus.SourceBarCount,
       Copy(CStyleTexTokens[LTop1], 5, 32), Round(ACorpus.TexWeights[LTop1] * 100),
       LFeelStr, ACorpus.OriginSummary]);
end;

function SummarizeLearnedMotifBank(const ABank: TLearnedMotifBank): String;
begin
  if not ABank.Valid then Exit('Heuristic phrase templates');
  Result := Format('Corpus-Learned (%d motifs from %d phrases) - %s',
    [Length(ABank.Motifs), ABank.SourcePhraseCount, ABank.OriginSummary]);
end;

function SummarizeMotifItem(const AItem: TLearnedMotifItem): String;
var
  S: Integer;
  LSym: String;
begin
  Result := '';
  for S := 0 to 15 do
  begin
    if S = 8 then Result := Result + '|';
    case AItem.Action[S] of
      lmsRest: LSym := '.';
      lmsHold: LSym := '-';
    else
      if AItem.RelSemitone[S] >= 0 then
        LSym := '+' + IntToStr(AItem.RelSemitone[S])
      else
        LSym := IntToStr(AItem.RelSemitone[S]);
    end;
    if (S > 0) and (S <> 8) then Result := Result + ' ';
    Result := Result + LSym;
  end;
  Result := Format('[%d%% %s] %s', [Round(AItem.Weight * 100), AItem.SourceTag, Result]);
end;

end.
