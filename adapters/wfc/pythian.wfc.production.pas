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

unit pythian.wfc.production;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  pythian.acoustic.profile,
  pythian.wfc.style.learner;

const
  WfcProductionPlanVersion = 2;
  WfcProductionPassCount = 3;
  WfcProductionCellsPerBar = 8;
  MaximumProductionBars = 256;

type
  TProductionArcKind = (
    pakIntro,
    pakPulse,
    pakLift,
    pakPeak,
    pakDrop,
    pakResolve
  );

  TProductionBassStyle = (
    pbsSustain,
    pbsEighthDrive,
    pbsOctavePump,
    pbsSyncopated
  );

  TProductionArpStyle = (
    pasOff,
    pasEighthChime,
    pasSixteenthUp,
    pasSixteenthUpDown,
    pasGatedPad,
    pasArpeggioFlow
  );

  TProductionGuitarStyle = (
    pgsNone,
    pgsPowerRiff,
    pgsPalmChug,
    pgsStrumGroove,
    pgsHalfTimeHeavy,
    pgsBluesComp
  );

  TProductionTextureKind = (
    ptkOpenWash,
    ptkWarmPocket,
    ptkEighthDrive,
    ptkOctavePump,
    ptkChimeEighth,
    ptkArp16Up,
    ptkArp16UpDown,
    ptkGatedPulse,
    ptkPowerRiff,
    ptkPalmChug,
    ptkStrumGroove,
    ptkHalfTimeHeavy,
    ptkBluesPocket,
    ptkChamberPoly,
    ptkArpeggioFlow
  );

  TProductionTempoFeelKind = (
    pfkSteady,
    pfkHalfTime,
    pfkDoubleTime,
    pfkPullback,
    pfkPush,
    pfkRitard,
    pfkBreakdown
  );

  TProductionBarPin = record
    BarIndex: Integer;
    ArcToken: String;     // '' = unconstrained
    TextureToken: String; // '' = unconstrained
    FeelToken: String;    // '' = unconstrained
  end;
  TProductionBarPins = array of TProductionBarPin;

  TProductionBarPlan = record
    BarIndex: Integer;
    Arc: TProductionArcKind;
    ArcToken: String;
    Texture: TProductionTextureKind;
    TextureToken: String;
    Feel: TProductionTempoFeelKind;
    FeelToken: String;
    TempoScaleStart: Double; // Local tempo multiplier at bar start (e.g. 0.88..1.12)
    TempoScaleEnd: Double;   // Local tempo multiplier at bar end (ramps on ritard)
    BassStyle: TProductionBassStyle;
    ArpStyle: TProductionArpStyle;
    GuitarStyle: TProductionGuitarStyle;
    DynamicPercent: Integer;
    DrumDensityPercent: Integer;
    ArpVelocity: Integer;
    FilterCutoffScale: Double;
    Pinned: Boolean;
  end;
  TProductionBarPlans = array of TProductionBarPlan;

  { Solved bar-level Linked WFC Production, Texture & Tempo-Feel Graph (Graph 2).
    Operates on a coarser bar-level shape (BarCount x 1 across 3 WFC passes:
    'macro_arc' -> 'texture' -> 'tempo_feel') and links directly to Graph 1's
    8th-note solved harmony/bass/chords plus the measured TAcousticProfile at
    performance time. }
  TProductionPlan = record
    Enabled: Boolean;
    Solved: Boolean;
    Version: Integer;
    Seed: TGraphSeed;
    BarCount: Integer;
    PassCount: Integer;
    GraphShape: String;
    Profile: TAcousticProfile;
    Bars: TProductionBarPlans;
    ArcSummary: String;
    TextureSummary: String;
    FeelSummary: String;
    MinTempoScale: Double;
    MaxTempoScale: Double;
    HasTempoVariation: Boolean;
    LearnedFromCorpus: Boolean;
    LearnedBarCount: Integer;
    DonorSummary: String;
    LearnedSummary: String;
  end;

function ProductionArcToken(const AArc: TProductionArcKind): String;
function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
function ProductionFeelToken(const AFeel: TProductionTempoFeelKind): String;
function ProductionBassStyleName(const AStyle: TProductionBassStyle): String;
function ProductionArpStyleName(const AStyle: TProductionArpStyle): String;
function ProductionGuitarStyleName(const AStyle: TProductionGuitarStyle): String;
function TryParseProductionArcToken(const AToken: String; out AArc: TProductionArcKind): Boolean;
function TryParseProductionTextureToken(const AToken: String; out ATexture: TProductionTextureKind): Boolean;
function TryParseProductionFeelToken(const AToken: String; out AFeel: TProductionTempoFeelKind): Boolean;
function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;

{ Solves the 2-pass bar-level WFC production graph deterministically for
  ABarCount bars, shaped by AProfile and optional corpus-learned/blended grammar
  ALearned, seeded from ASeed. Portable native + pas2js. }
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus): TProductionPlan; overload;

implementation

uses
  Math;

const
  CArcTokens: array[TProductionArcKind] of String = (
    'arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'
  );

  CTextureTokens: array[TProductionTextureKind] of String = (
    'tex_open_wash', 'tex_warm_pocket', 'tex_eighth_drive', 'tex_octave_pump',
    'tex_chime_eighth', 'tex_arp16_up', 'tex_arp16_updown', 'tex_gated_pulse',
    'tex_power_riff', 'tex_palm_chug', 'tex_strum_groove', 'tex_halftime_heavy',
    'tex_blues_pocket', 'tex_chamber_poly', 'tex_arpeggio_flow'
  );

  CFeelTokens: array[TProductionTempoFeelKind] of String = (
    'feel_steady', 'feel_halftime', 'feel_doubletime', 'feel_pullback',
    'feel_push', 'feel_ritard', 'feel_breakdown'
  );

function ProductionArcToken(const AArc: TProductionArcKind): String;
begin
  Result := CArcTokens[AArc];
end;

function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
begin
  Result := CTextureTokens[ATexture];
end;

function ProductionFeelToken(const AFeel: TProductionTempoFeelKind): String;
begin
  Result := CFeelTokens[AFeel];
end;

function ProductionBassStyleName(const AStyle: TProductionBassStyle): String;
begin
  case AStyle of
    pbsSustain:     Result := 'sustain';
    pbsEighthDrive: Result := '8th-drive';
    pbsOctavePump:  Result := 'octave-pump';
    pbsSyncopated:  Result := 'syncopated';
  end;
end;

function ProductionArpStyleName(const AStyle: TProductionArpStyle): String;
begin
  case AStyle of
    pasOff:             Result := 'off';
    pasEighthChime:     Result := '8th-chime';
    pasSixteenthUp:     Result := '16th-up';
    pasSixteenthUpDown: Result := '16th-updown';
    pasGatedPad:        Result := 'gated-pad';
    pasArpeggioFlow:    Result := 'arpeggio-flow';
  end;
end;

function ProductionGuitarStyleName(const AStyle: TProductionGuitarStyle): String;
begin
  case AStyle of
    pgsNone:          Result := 'none';
    pgsPowerRiff:     Result := 'power-riff';
    pgsPalmChug:      Result := 'palm-chug';
    pgsStrumGroove:   Result := 'strum-groove';
    pgsHalfTimeHeavy: Result := 'halftime-heavy';
    pgsBluesComp:     Result := 'blues-comp';
  end;
end;

function TryParseProductionArcToken(const AToken: String; out AArc: TProductionArcKind): Boolean;
var
  A: TProductionArcKind;
begin
  for A := Low(TProductionArcKind) to High(TProductionArcKind) do
    if CArcTokens[A] = AToken then
    begin
      AArc := A;
      Exit(True);
    end;
  AArc := pakPulse;
  Result := False;
end;

function TryParseProductionTextureToken(const AToken: String; out ATexture: TProductionTextureKind): Boolean;
var
  T: TProductionTextureKind;
begin
  for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    if CTextureTokens[T] = AToken then
    begin
      ATexture := T;
      Exit(True);
    end;
  ATexture := ptkWarmPocket;
  Result := False;
end;

function TryParseProductionFeelToken(const AToken: String; out AFeel: TProductionTempoFeelKind): Boolean;
var
  F: TProductionTempoFeelKind;
begin
  for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    if CFeelTokens[F] = AToken then
    begin
      AFeel := F;
      Exit(True);
    end;
  AFeel := pfkSteady;
  Result := False;
end;

function ParseArcToken(const AToken: String): TProductionArcKind;
begin
  TryParseProductionArcToken(AToken, Result);
end;

function ParseTextureToken(const AToken: String): TProductionTextureKind;
begin
  TryParseProductionTextureToken(AToken, Result);
end;

function ParseFeelToken(const AToken: String): TProductionTempoFeelKind;
begin
  TryParseProductionFeelToken(AToken, Result);
end;

function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;
begin
  Result := APlan;
  Result.Bars := Copy(APlan.Bars);
end;

procedure PopulateBarParameters(var ABar: TProductionBarPlan;
  const AProfile: TAcousticProfile; const ATempoGain, AMinScale, AMaxScale: Double;
  const AFeelPinned: Boolean);
var
  LGain: Double;
begin
  ABar.ArcToken := CArcTokens[ABar.Arc];
  ABar.TextureToken := CTextureTokens[ABar.Texture];
  ABar.FeelToken := CFeelTokens[ABar.Feel];

  if AFeelPinned then
    LGain := Max(0.85, ATempoGain)
  else
    LGain := ATempoGain;
  case ABar.Feel of
    pfkSteady:
    begin
      ABar.TempoScaleStart := 1.00;
      ABar.TempoScaleEnd := 1.00;
    end;
    pfkHalfTime:
    begin
      ABar.TempoScaleStart := 1.00 - 0.06 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkDoubleTime:
    begin
      ABar.TempoScaleStart := 1.00 + 0.05 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkPullback:
    begin
      ABar.TempoScaleStart := 1.00 - 0.11 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkPush:
    begin
      ABar.TempoScaleStart := 1.00 + 0.09 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
    pfkRitard:
    begin
      ABar.TempoScaleStart := 1.00;
      ABar.TempoScaleEnd := 1.00 - 0.15 * LGain;
    end;
    pfkBreakdown:
    begin
      ABar.TempoScaleStart := 1.00 - 0.08 * LGain;
      ABar.TempoScaleEnd := ABar.TempoScaleStart;
    end;
  end;
  if not AFeelPinned then
  begin
    ABar.TempoScaleStart := Max(AMinScale, Min(AMaxScale, ABar.TempoScaleStart));
    ABar.TempoScaleEnd := Max(AMinScale, Min(AMaxScale, ABar.TempoScaleEnd));
  end
  else
  begin
    ABar.TempoScaleStart := Max(0.76, Min(1.24, ABar.TempoScaleStart));
    ABar.TempoScaleEnd := Max(0.76, Min(1.24, ABar.TempoScaleEnd));
  end;

  case ABar.Arc of
    pakIntro:
    begin
      ABar.DynamicPercent := 78;
      ABar.DrumDensityPercent := 55;
      ABar.ArpVelocity := 66;
      ABar.FilterCutoffScale := 0.72;
    end;
    pakPulse:
    begin
      ABar.DynamicPercent := 95;
      ABar.DrumDensityPercent := 95;
      ABar.ArpVelocity := 76;
      ABar.FilterCutoffScale := 1.00;
    end;
    pakLift:
    begin
      ABar.DynamicPercent := 104;
      ABar.DrumDensityPercent := 100;
      ABar.ArpVelocity := 82;
      ABar.FilterCutoffScale := 1.18;
    end;
    pakPeak:
    begin
      ABar.DynamicPercent := 112;
      ABar.DrumDensityPercent := 105;
      ABar.ArpVelocity := 88;
      ABar.FilterCutoffScale := 1.38;
    end;
    pakDrop:
    begin
      ABar.DynamicPercent := 72;
      ABar.DrumDensityPercent := 35;
      ABar.ArpVelocity := 64;
      ABar.FilterCutoffScale := 0.62;
    end;
    pakResolve:
    begin
      ABar.DynamicPercent := 84;
      ABar.DrumDensityPercent := 65;
      ABar.ArpVelocity := 70;
      ABar.FilterCutoffScale := 0.78;
    end;
  end;

  ABar.GuitarStyle := pgsNone;

  case ABar.Texture of
    ptkOpenWash:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.DrumDensityPercent := Min(ABar.DrumDensityPercent, 60);
    end;
    ptkWarmPocket:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
    end;
    ptkEighthDrive:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasOff;
    end;
    ptkOctavePump:
    begin
      ABar.BassStyle := pbsOctavePump;
      ABar.ArpStyle := pasOff;
    end;
    ptkChimeEighth:
    begin
      if AProfile.Valid and (AProfile.BassPulse01 >= 0.45) then
        ABar.BassStyle := pbsEighthDrive
      else
        ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasEighthChime;
    end;
    ptkArp16Up:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasSixteenthUp;
    end;
    ptkArp16UpDown:
    begin
      if AProfile.Valid and (AProfile.SubWeight01 >= 0.45) then
        ABar.BassStyle := pbsOctavePump
      else
        ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasSixteenthUpDown;
    end;
    ptkGatedPulse:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasGatedPad;
    end;
    ptkPowerRiff:
    begin
      ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsPowerRiff;
    end;
    ptkPalmChug:
    begin
      ABar.BassStyle := pbsEighthDrive;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsPalmChug;
    end;
    ptkStrumGroove:
    begin
      ABar.BassStyle := pbsSyncopated;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsStrumGroove;
    end;
    ptkHalfTimeHeavy:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsHalfTimeHeavy;
    end;
    ptkBluesPocket:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsBluesComp;
    end;
    ptkChamberPoly:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasOff;
      ABar.GuitarStyle := pgsNone;
    end;
    ptkArpeggioFlow:
    begin
      ABar.BassStyle := pbsSustain;
      ABar.ArpStyle := pasArpeggioFlow;
      ABar.GuitarStyle := pgsNone;
    end;
  end;

  { Honor measured physical DrumPresence01 & DynamicRange01: drumless recordings
    get zero drum density, and expressive dynamic corpora expand pp..ff contrast. }
  if AProfile.Valid then
  begin
    if AProfile.DrumPresence01 < 0.20 then
      ABar.DrumDensityPercent := 0
    else if AProfile.DrumPresence01 < 0.32 then
      ABar.DrumDensityPercent := Round(ABar.DrumDensityPercent * (0.45 + AProfile.DrumPresence01));
    if AProfile.DynamicRange01 >= 0.35 then
    begin
      case ABar.Arc of
        pakDrop:    ABar.DynamicPercent := Max(56, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 18.0));
        pakIntro:   ABar.DynamicPercent := Max(64, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 12.0));
        pakResolve: ABar.DynamicPercent := Max(68, ABar.DynamicPercent - Round(AProfile.DynamicRange01 * 10.0));
        pakPeak:    ABar.DynamicPercent := Min(122, ABar.DynamicPercent + Round(AProfile.DynamicRange01 * 10.0));
      end;
    end;
  end;
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, nil, DefaultLearnedProductionCorpus);
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, APins, DefaultLearnedProductionCorpus);
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins;
  const ALearned: TLearnedProductionCorpus): TProductionPlan;
var
  LBars, X, LDropBar, LPeakBar, I: Integer;
  LGraph: TGraph;
  LOpts: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LPass0, LPass1, LPass2: TGraphValues;
  LAllowArp16, LAllowOctave, LAllowDrive, LAllowGated, LAllowChime: Boolean;
  LAllowPowerRiff, LAllowPalmChug, LAllowStrum, LAllowHalfTime, LAllowBluesPocket: Boolean;
  LAllowChamberPoly, LAllowArpFlow: Boolean;
  LIsRock, LIsSpaciousBlues, LIsCleanPluck, LIsAcoustic, LUseCorpus, LUseFeelCorpus: Boolean;
  LArcW: array[TProductionArcKind] of Integer;
  LTexW: array[TProductionTextureKind] of Integer;
  LFeelW: array[TProductionTempoFeelKind] of Integer;
  LAllowedTex, LAllTex, LAllArcs, LAllowedFeels, LAllFeels: TGraphValues;
  LSeenTex: array[TProductionTextureKind] of Boolean;
  LPinArc, LPinTex, LPinFeel: array of String;
  LIsPinned: array of Boolean;
  LArcTmp: TProductionArcKind;
  LTexTmp: TProductionTextureKind;
  LFeelTmp: TProductionTempoFeelKind;
  LPrevArc, LPrevFeel: String;
  LTempoGain, LMinScaleBound, LMaxScaleBound, LBarMinS, LBarMaxS: Double;
  LAttempt: Integer;
  LSolved: Boolean;

  procedure AddTex(var ADst: TGraphValues; const ATok: String);
  var
    K, N: Integer;
  begin
    for K := 0 to High(ADst) do
      if ADst[K] = ATok then Exit;
    N := Length(ADst);
    SetLength(ADst, N + 1);
    ADst[N] := ATok;
  end;

  function LearnedArcNeighbors(const AArc: TProductionArcKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionArcKind;
    LP: Double;
  begin
    Result := nil;
    for Other := Low(TProductionArcKind) to High(TProductionArcKind) do
    begin
      if AOutgoing then LP := ALearned.ArcTrans[Ord(AArc), Ord(Other)]
      else LP := ALearned.ArcTrans[Ord(Other), Ord(AArc)];
      if LP >= 0.03 then
        AddTex(Result, CArcTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedTexArcs(const ATex: TProductionTextureKind): TGraphValues;
  var
    A: TProductionArcKind;
  begin
    Result := nil;
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
      if ALearned.ArcTexCooccur[Ord(A), Ord(ATex)] >= 0.03 then
        AddTex(Result, CArcTokens[A]);
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedTexNeighbors(const ATex: TProductionTextureKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionTextureKind;
    LP: Double;
  begin
    Result := nil;
    for Other := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      if AOutgoing then LP := ALearned.TexTrans[Ord(ATex), Ord(Other)]
      else LP := ALearned.TexTrans[Ord(Other), Ord(ATex)];
      if LP >= 0.03 then
        AddTex(Result, CTextureTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedTex);
  end;

  function LearnedFeelArcs(const AFeel: TProductionTempoFeelKind): TGraphValues;
  var
    A: TProductionArcKind;
  begin
    Result := nil;
    for A := Low(TProductionArcKind) to High(TProductionArcKind) do
      if ALearned.ArcFeelCooccur[Ord(A), Ord(AFeel)] >= 0.03 then
        AddTex(Result, CArcTokens[A]);
    if Length(Result) = 0 then
      Result := Copy(LAllArcs);
  end;

  function LearnedFeelTexs(const AFeel: TProductionTempoFeelKind): TGraphValues;
  var
    T: TProductionTextureKind;
  begin
    Result := nil;
    for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
      if ALearned.TexFeelCooccur[Ord(T), Ord(AFeel)] >= 0.03 then
        AddTex(Result, CTextureTokens[T]);
    if Length(Result) = 0 then
      Result := Copy(LAllowedTex);
  end;

  function LearnedFeelNeighbors(const AFeel: TProductionTempoFeelKind; const AOutgoing: Boolean): TGraphValues;
  var
    Other: TProductionTempoFeelKind;
    LP: Double;
  begin
    Result := nil;
    for Other := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    begin
      if AOutgoing then LP := ALearned.FeelTrans[Ord(AFeel), Ord(Other)]
      else LP := ALearned.FeelTrans[Ord(Other), Ord(AFeel)];
      if LP >= 0.03 then
        AddTex(Result, CFeelTokens[Other]);
    end;
    if Length(Result) = 0 then
      Result := Copy(LAllowedFeels);
  end;

  function BuildGraph(const ARunSeed: TGraphSeed; const AForceMilestones, ARelaxRules: Boolean): TGraph;
  var
    G: TGraph;
    Idx: Integer;
    A: TProductionArcKind;
    T: TProductionTextureKind;
    F: TProductionTempoFeelKind;
  begin
    G := TGraph.Create;
    try
      G.Seed := ARunSeed;
      G.Reshape(LBars, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.SetAxisNames('bar', 'lane', 'depth');

      // =======================================================================
      // PASS 0: MACRO_ARC (Bar-by-bar musical arrangement & dynamic contour)
      // =======================================================================
      G.CurrentPass := 'macro_arc';
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for A := Low(TProductionArcKind) to High(TProductionArcKind) do
          G.AddValue(CArcTokens[A], LArcW[A]).NewRule([gdWest, gdEast], LAllArcs);
      end
      else if LUseCorpus then
      begin
        for A := Low(TProductionArcKind) to High(TProductionArcKind) do
          G.AddValue(CArcTokens[A], LArcW[A])
            .NewRule([gdWest], LearnedArcNeighbors(A, True))
            .NewRule([gdEast], LearnedArcNeighbors(A, False));
      end
      else
      begin
        G.AddValue('arc_intro', LArcW[pakIntro])
          .NewRule([gdWest], ['arc_intro', 'arc_pulse', 'arc_lift'])
          .NewRule([gdEast], ['arc_intro', 'arc_resolve']);
        G.AddValue('arc_pulse', LArcW[pakPulse])
          .NewRule([gdWest], ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve']);
        G.AddValue('arc_lift', LArcW[pakLift])
          .NewRule([gdWest], ['arc_lift', 'arc_peak', 'arc_pulse'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_drop']);
        G.AddValue('arc_peak', LArcW[pakPeak])
          .NewRule([gdWest], ['arc_peak', 'arc_drop', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_lift', 'arc_peak']);
        G.AddValue('arc_drop', LArcW[pakDrop])
          .NewRule([gdWest], ['arc_drop', 'arc_lift', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop']);
        G.AddValue('arc_resolve', LArcW[pakResolve])
          .NewRule([gdWest], ['arc_resolve', 'arc_intro', 'arc_pulse'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop', 'arc_resolve']);
      end;

      for Idx := 0 to LBars - 1 do
        G.SetAllowedValues(Idx, 0, 0, LAllArcs);

      if AForceMilestones and (LBars >= 6) then
      begin
        LDropBar := LBars div 2;
        LPeakBar := Max(LDropBar + 2, (LBars * 3) div 4);
        for Idx := 0 to LBars - 1 do
        begin
          if Idx <= Min(1, (LBars - 1) div 6) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_intro', 'arc_pulse'])
          else if Idx >= LBars - Max(1, Min(2, LBars div 8)) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_resolve'])
          else if (LBars >= 10) and ((Idx = LDropBar) or (Idx = LDropBar + 1)) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_drop'])
          else if (LBars >= 10) and (Idx = LDropBar + 2) and (Idx < LBars - 1) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_lift'])
          else if (LBars >= 12) and (Idx >= LPeakBar) and (Idx < LBars - Max(1, Min(2, LBars div 8))) then
            G.SetAllowedValues(Idx, 0, 0, ['arc_lift', 'arc_peak'])
          else
            G.SetAllowedValues(Idx, 0, 0, ['arc_pulse', 'arc_lift', 'arc_peak']);
        end;
      end;

      // Apply operator Pass 0 bar pins directly as hard WFC domain constraints
      for Idx := 0 to LBars - 1 do
        if LPinArc[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinArc[Idx]]);

      // =======================================================================
      // PASS 1: TEXTURE (Data-First Corpus Grammar or Physical Acoustic Priors)
      // =======================================================================
      G.SwitchToPass('texture');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          G.AddValue(CTextureTokens[T], LTexW[T])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .NewRule([gdEast, gdWest], LAllTex);
      end
      else if LUseCorpus then
      begin
        { Data-First Corpus WFC: cross-pass (macro_arc -> texture) co-occurrence
          and neighbor transitions come directly from the mined / blended corpus! }
        for T := Low(TProductionTextureKind) to High(TProductionTextureKind) do
          G.AddValue(CTextureTokens[T], LTexW[T])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LearnedTexArcs(T))
            .NewRule([gdWest], LearnedTexNeighbors(T, True))
            .NewRule([gdEast], LearnedTexNeighbors(T, False));
      end
      else
      begin
        G.AddValue('tex_open_wash', LTexW[ptkOpenWash])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_warm_pocket', LTexW[ptkWarmPocket])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_eighth_drive', LTexW[ptkEighthDrive])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_octave_pump', LTexW[ptkOctavePump])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_chime_eighth', LTexW[ptkChimeEighth])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_up', LTexW[ptkArp16Up])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_updown', LTexW[ptkArp16UpDown])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_gated_pulse', LTexW[ptkGatedPulse])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_power_riff', LTexW[ptkPowerRiff])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_palm_chug', LTexW[ptkPalmChug])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_strum_groove', LTexW[ptkStrumGroove])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_halftime_heavy', LTexW[ptkHalfTimeHeavy])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_blues_pocket', LTexW[ptkBluesPocket])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_chamber_poly', LTexW[ptkChamberPoly])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arpeggio_flow', LTexW[ptkArpeggioFlow])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinTex[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinTex[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedTex);
      end;

      // =======================================================================
      // PASS 2: TEMPO_FEEL (Coupled Bar-Level Tempo Curve & Metric Feel WFC)
      // =======================================================================
      G.SwitchToPass('tempo_feel');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          G.AddValue(CFeelTokens[F], LFeelW[F])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LAllTex)
            .NewRule([gdEast, gdWest], LAllFeels);
      end
      else if LUseFeelCorpus then
      begin
        for F := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
          G.AddValue(CFeelTokens[F], LFeelW[F])
            .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LearnedFeelArcs(F))
            .RequireFromPassAt('texture', MakeGraphOffset(0, 0, 0), LearnedFeelTexs(F))
            .NewRule([gdWest], LearnedFeelNeighbors(F, True))
            .NewRule([gdEast], LearnedFeelNeighbors(F, False));
      end
      else
      begin
        G.AddValue('feel_steady', LFeelW[pfkSteady])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs)
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_halftime', LFeelW[pfkHalfTime])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdWest], ['feel_halftime', 'feel_steady', 'feel_pullback', 'feel_push', 'feel_breakdown', 'feel_ritard'])
          .NewRule([gdEast], ['feel_halftime', 'feel_steady', 'feel_ritard', 'feel_breakdown', 'feel_pullback', 'feel_push']);
        G.AddValue('feel_doubletime', LFeelW[pfkDoubleTime])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdWest], ['feel_doubletime', 'feel_steady', 'feel_push', 'feel_ritard', 'feel_breakdown'])
          .NewRule([gdEast], ['feel_doubletime', 'feel_steady', 'feel_push', 'feel_halftime']);
        G.AddValue('feel_pullback', LFeelW[pfkPullback])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_intro', 'arc_pulse', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_push', LFeelW[pfkPush])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
        G.AddValue('feel_ritard', LFeelW[pfkRitard])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_drop', 'arc_resolve'])
          .NewRule([gdWest], ['feel_halftime', 'feel_breakdown', 'feel_pullback', 'feel_steady'])
          .NewRule([gdEast], ['feel_steady', 'feel_push', 'feel_doubletime', 'feel_halftime']);
        G.AddValue('feel_breakdown', LFeelW[pfkBreakdown])
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), ['arc_intro', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedFeels);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinFeel[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinFeel[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedFeels);
      end;

      Result := G;
    except
      G.Free;
      raise;
    end;
  end;

begin
  Result := Default(TProductionPlan);
  Result.Version := WfcProductionPlanVersion;
  Result.PassCount := WfcProductionPassCount;
  Result.Profile := AProfile;
  Result.Seed := ASeed xor $50524F44;

  LBars := Max(1, Min(MaximumProductionBars, ABarCount));
  Result.BarCount := LBars;
  Result.GraphShape := Format('%dx1 (%d-pass WFC: macro_arc -> texture -> tempo_feel)',
    [LBars, WfcProductionPassCount]);

  LUseCorpus := ALearned.Valid and (ALearned.SourceBarCount >= 2);
  LUseFeelCorpus := LUseCorpus and ALearned.HasLearnedTempoFeel;
  Result.LearnedFromCorpus := LUseCorpus;
  if LUseCorpus then
  begin
    Result.LearnedBarCount := ALearned.SourceBarCount;
    Result.DonorSummary := ALearned.OriginSummary;
    Result.LearnedSummary := SummarizeLearnedProductionCorpus(ALearned);
  end
  else
  begin
    Result.LearnedBarCount := 0;
    Result.DonorSummary := '';
    Result.LearnedSummary := 'Physical acoustic priors';
  end;

  // Initialize default weights
  LArcW[pakIntro] := 2;
  LArcW[pakPulse] := 6;
  LArcW[pakLift] := 5;
  LArcW[pakPeak] := 6;
  LArcW[pakDrop] := 3;
  LArcW[pakResolve] := 2;
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LTexW[LTexTmp] := 1;
  for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    LFeelW[LFeelTmp] := 1;

  LAllArcs := nil;
  SetLength(LAllArcs, Length(CArcTokens));
  for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
    LAllArcs[Ord(LArcTmp)] := CArcTokens[LArcTmp];

  LAllTex := nil;
  SetLength(LAllTex, Length(CTextureTokens));
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LAllTex[Ord(LTexTmp)] := CTextureTokens[LTexTmp];

  LAllFeels := nil;
  SetLength(LAllFeels, Length(CFeelTokens));
  for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    LAllFeels[Ord(LFeelTmp)] := CFeelTokens[LFeelTmp];

  SetLength(LPinArc, LBars);
  SetLength(LPinTex, LBars);
  SetLength(LPinFeel, LBars);
  SetLength(LIsPinned, LBars);
  for X := 0 to LBars - 1 do
  begin
    LPinArc[X] := '';
    LPinTex[X] := '';
    LPinFeel[X] := '';
    LIsPinned[X] := False;
  end;
  for I := 0 to High(APins) do
  begin
    X := APins[I].BarIndex;
    if (X < 0) or (X >= LBars) then Continue;
    if (APins[I].ArcToken <> '') and TryParseProductionArcToken(APins[I].ArcToken, LArcTmp) then
    begin
      LPinArc[X] := CArcTokens[LArcTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].TextureToken <> '') and TryParseProductionTextureToken(APins[I].TextureToken, LTexTmp) then
    begin
      LPinTex[X] := CTextureTokens[LTexTmp];
      LIsPinned[X] := True;
    end;
    if (APins[I].FeelToken <> '') and TryParseProductionFeelToken(APins[I].FeelToken, LFeelTmp) then
    begin
      LPinFeel[X] := CFeelTokens[LFeelTmp];
      LIsPinned[X] := True;
    end;
  end;

  LAllowedTex := nil;
  LAllowedFeels := nil;

  if LUseCorpus then
  begin
    { Data-First Corpus Mode: Pass 0 arc, Pass 1 texture, and Pass 2 tempo_feel
      domains + weights come directly from the learned/blended corpus.
      Sublinear exponent (0.72) keeps dominant states primary while letting
      genuinely observed secondary feels/textures transition naturally across phrases! }
    for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
      LArcW[LArcTmp] := Max(1, 1 + Round(Power(Max(0.0, ALearned.ArcWeights[Ord(LArcTmp)]), 0.78) * 24.0));
    for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    begin
      LTexW[LTexTmp] := Max(1, Round(Power(Max(0.0, ALearned.TexWeights[Ord(LTexTmp)]), 0.72) * 32.0));
      if ALearned.TexWeights[Ord(LTexTmp)] >= 0.03 then
        AddTex(LAllowedTex, CTextureTokens[LTexTmp]);
    end;
    if Length(LAllowedTex) = 0 then
    begin
      AddTex(LAllowedTex, 'tex_open_wash');
      AddTex(LAllowedTex, 'tex_warm_pocket');
    end;
  end
  else
  begin
    { Fallback Physical Acoustic Priors when no corpus grammar was supplied }
    LIsAcoustic := AProfile.Valid and (AProfile.TimbreFamily in [atfAcousticPiano, atfChamberStrings]);
    LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
    LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50) and
      (AProfile.SubBeatDrive01 < 0.25) and (AProfile.Punch01 < 0.42);
    LIsCleanPluck := AProfile.Valid and (AProfile.TimbreFamily = atfCleanPlucked);
    LAllowPowerRiff := False;
    LAllowPalmChug := False;
    LAllowStrum := False;
    LAllowHalfTime := False;
    LAllowBluesPocket := False;
    LAllowChamberPoly := False;
    LAllowArpFlow := False;
    LAllowArp16 := False;
    LAllowOctave := False;
    LAllowDrive := False;
    LAllowGated := False;
    LAllowChime := False;

    if AProfile.Valid then
    begin
      if LIsAcoustic then
      begin
        LAllowChamberPoly := True;
        LAllowArpFlow := True;
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 4.0);
        LTexW[ptkWarmPocket] := 2;
        LTexW[ptkChamberPoly] := 16 + Round(AProfile.HarmonicPurity01 * 8.0);
        LTexW[ptkArpeggioFlow] := 10 + Round(AProfile.Pluckiness01 * 8.0);
      end
      else if LIsSpaciousBlues then
      begin
        LAllowBluesPocket := True;
        LAllowHalfTime := True;
        LAllowPowerRiff := True;
        LAllowStrum := True;
        LTexW[ptkOpenWash] := 6 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 4;
        LTexW[ptkBluesPocket] := 16 + Round(AProfile.SpaceTail01 * 10.0);
        LTexW[ptkHalfTimeHeavy] := 8 + Round((1.0 - AProfile.Punch01) * 5.0);
        LTexW[ptkPowerRiff] := 4 + Round(AProfile.GuitarFuzz01 * 4.0);
        LTexW[ptkStrumGroove] := 5 + Round(AProfile.Pluckiness01 * 4.0);
      end
      else if LIsRock then
      begin
        LAllowPowerRiff := True;
        LAllowPalmChug := (AProfile.BassPulse01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.25);
        LAllowHalfTime := True;
        LAllowBluesPocket := (AProfile.SpaceTail01 >= 0.42) or (AProfile.SubBeatDrive01 < 0.25);
        LAllowStrum := (AProfile.Pluckiness01 >= 0.30) and (AProfile.GuitarFuzz01 < 0.45);
        LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.SubBeatDrive01 >= 0.25);
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 4.0);
        LTexW[ptkWarmPocket] := 2;
        LTexW[ptkEighthDrive] := 3 + Round(AProfile.BassPulse01 * 5.0);
        LTexW[ptkPowerRiff] := 12 + Round(AProfile.GuitarFuzz01 * 10.0 + AProfile.Grit01 * 4.0);
        LTexW[ptkPalmChug] := 6 + Round(AProfile.BassPulse01 * 8.0 + AProfile.SubBeatDrive01 * 6.0);
        LTexW[ptkStrumGroove] := 4 + Round(AProfile.Pluckiness01 * 6.0);
        LTexW[ptkHalfTimeHeavy] := 10 + Round(AProfile.GuitarFuzz01 * 6.0 + (1.0 - AProfile.SubBeatDrive01) * 6.0);
        LTexW[ptkBluesPocket] := 8 + Round(AProfile.SpaceTail01 * 6.0);
      end
      else if LIsCleanPluck then
      begin
        LAllowStrum := True;
        LAllowDrive := (AProfile.BassPulse01 >= 0.28) or (AProfile.Punch01 >= 0.32);
        LAllowChime := (AProfile.Brightness01 >= 0.16) or (AProfile.SpaceTail01 >= 0.45);
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 7 + Round((1.0 - AProfile.SubBeatDrive01) * 5.0);
        LTexW[ptkEighthDrive] := 3 + Round(AProfile.BassPulse01 * 5.0);
        LTexW[ptkChimeEighth] := 5 + Round(AProfile.Brightness01 * 5.0 + AProfile.SpaceTail01 * 3.0);
        LTexW[ptkStrumGroove] := 10 + Round(AProfile.Pluckiness01 * 10.0);
      end
      else
      begin
        LAllowArp16 := (AProfile.PulseSubdivision = 4) or (AProfile.SubBeatDrive01 >= 0.42);
        LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.Punch01 >= 0.32) or
                       (AProfile.Grit01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.35);
        LAllowOctave := (AProfile.SubWeight01 >= 0.48) and (AProfile.BassPulse01 >= 0.45) and
                        (AProfile.SubBeatDrive01 >= 0.40);
        LAllowGated := (AProfile.SpaceTail01 >= 0.50) and
                       ((AProfile.BassPulse01 >= 0.35) or (AProfile.SubBeatDrive01 >= 0.35));
        LAllowChime := ((AProfile.Brightness01 >= 0.22) or (AProfile.SpaceTail01 >= 0.52)) and
                       ((AProfile.Grit01 < 0.30) or (AProfile.SubBeatDrive01 >= 0.25));
        LTexW[ptkOpenWash] := 4 + Round(AProfile.SpaceTail01 * 5.0);
        LTexW[ptkWarmPocket] := 2 + Round((1.0 - AProfile.SubBeatDrive01) * 9.0);
        LTexW[ptkEighthDrive] := 2 + Round(AProfile.BassPulse01 * 7.0 + AProfile.Grit01 * 7.0);
        LTexW[ptkOctavePump] := 2 + Round(AProfile.SubWeight01 * 5.0 + AProfile.BassPulse01 * 6.0);
        LTexW[ptkChimeEighth] := 1 + Round((1.0 - AProfile.SubBeatDrive01) * (AProfile.SpaceTail01 * 4.0 + AProfile.Brightness01 * 3.0));
        LTexW[ptkArp16Up] := 4 + Round(AProfile.SubBeatDrive01 * 24.0);
        LTexW[ptkArp16UpDown] := 4 + Round(AProfile.SubBeatDrive01 * 22.0);
        LTexW[ptkGatedPulse] := 2 + Round(AProfile.SpaceTail01 * 4.0 + AProfile.BassPulse01 * 3.0);
      end;
    end
    else
    begin
      LAllowDrive := True;
      LAllowChime := True;
      LTexW[ptkOpenWash] := 5;
      LTexW[ptkWarmPocket] := 8;
      LTexW[ptkEighthDrive] := 4;
      LTexW[ptkChimeEighth] := 3;
      LTexW[ptkGatedPulse] := 2;
    end;

    AddTex(LAllowedTex, 'tex_open_wash');
    AddTex(LAllowedTex, 'tex_warm_pocket');
    if LAllowDrive then AddTex(LAllowedTex, 'tex_eighth_drive');
    if LAllowOctave then AddTex(LAllowedTex, 'tex_octave_pump');
    if LAllowChime then AddTex(LAllowedTex, 'tex_chime_eighth');
    if LAllowArp16 then
    begin
      AddTex(LAllowedTex, 'tex_arp16_up');
      AddTex(LAllowedTex, 'tex_arp16_updown');
    end;
    if LAllowGated then AddTex(LAllowedTex, 'tex_gated_pulse');
    if LAllowPowerRiff then AddTex(LAllowedTex, 'tex_power_riff');
    if LAllowPalmChug then AddTex(LAllowedTex, 'tex_palm_chug');
    if LAllowStrum then AddTex(LAllowedTex, 'tex_strum_groove');
    if LAllowHalfTime then AddTex(LAllowedTex, 'tex_halftime_heavy');
    if LAllowBluesPocket then AddTex(LAllowedTex, 'tex_blues_pocket');
    if LAllowChamberPoly then AddTex(LAllowedTex, 'tex_chamber_poly');
    if LAllowArpFlow then AddTex(LAllowedTex, 'tex_arpeggio_flow');
  end;

  for X := 0 to LBars - 1 do
    if LPinTex[X] <> '' then
      AddTex(LAllowedTex, LPinTex[X]);

  // Populate Pass 2 (tempo_feel) weights, allowed domain, and tempo excursion bounds
  if LUseFeelCorpus then
  begin
    for LFeelTmp := Low(TProductionTempoFeelKind) to High(TProductionTempoFeelKind) do
    begin
      LFeelW[LFeelTmp] := Max(1, Round(Power(Max(0.0, ALearned.FeelWeights[Ord(LFeelTmp)]), 0.72) * 32.0));
      if ALearned.FeelWeights[Ord(LFeelTmp)] >= 0.03 then
        AddTex(LAllowedFeels, CFeelTokens[LFeelTmp]);
    end;
    if Length(LAllowedFeels) = 0 then
      AddTex(LAllowedFeels, 'feel_steady');
    if ALearned.TempoSpreadRatio >= 0.025 then
      LTempoGain := Max(0.45, Min(1.35, ALearned.TempoSpreadRatio / 0.065))
    else
      LTempoGain := 0.25;
    LMinScaleBound := Max(0.80, Min(0.96, ALearned.ObservedMinTempoRatio - 0.03));
    LMaxScaleBound := Min(1.20, Max(1.04, ALearned.ObservedMaxTempoRatio + 0.03));
  end
  else
  begin
    LFeelW[pfkSteady] := 14;
    LFeelW[pfkHalfTime] := IfThen(AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar), 10, 4);
    LFeelW[pfkDoubleTime] := IfThen(AProfile.Valid and (AProfile.SubBeatDrive01 >= 0.35), 7, 3);
    LFeelW[pfkPullback] := IfThen(AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfAcousticPiano, atfChamberStrings]), 6, 2);
    LFeelW[pfkPush] := IfThen(AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfCleanPlucked]), 6, 3);
    LFeelW[pfkRitard] := 3;
    LFeelW[pfkBreakdown] := 4;
    AddTex(LAllowedFeels, 'feel_steady');
    AddTex(LAllowedFeels, 'feel_breakdown');
    if AProfile.Valid and (AProfile.TimbreFamily in [atfRockGuitar, atfAcousticPiano, atfChamberStrings, atfCleanPlucked]) then
    begin
      AddTex(LAllowedFeels, 'feel_halftime');
      AddTex(LAllowedFeels, 'feel_pullback');
      AddTex(LAllowedFeels, 'feel_push');
      AddTex(LAllowedFeels, 'feel_ritard');
      if AProfile.TimbreFamily = atfRockGuitar then
        AddTex(LAllowedFeels, 'feel_doubletime');
      LTempoGain := 0.70;
    end
    else
    begin
      if AProfile.Valid and (AProfile.SubBeatDrive01 >= 0.35) then
        AddTex(LAllowedFeels, 'feel_doubletime');
      LTempoGain := 0.25;
    end;
    LMinScaleBound := 0.85;
    LMaxScaleBound := 1.15;
  end;

  for X := 0 to LBars - 1 do
    if LPinFeel[X] <> '' then
      AddTex(LAllowedFeels, LPinFeel[X]);

  LOpts := DefaultGraphSolveOptions;
  LOpts.MaxBacktracks := 2048;

  LSolved := False;
  LPass0 := nil;
  LPass1 := nil;
  LPass2 := nil;
  for LAttempt := 0 to 7 do
  begin
    LGraph := BuildGraph(
      {$IFDEF PAS2JS}
      Cardinal((Int64(Result.Seed) + Int64(LAttempt) * 7919) mod Int64(4294967296)),
      {$ELSE}
      Cardinal((QWord(Result.Seed) + QWord(Cardinal(LAttempt)) * 7919) and $FFFFFFFF),
      {$ENDIF}
      (LAttempt < 3) and (Length(APins) = 0) and (not LUseCorpus), LAttempt >= 4);
    try
      if LGraph.TrySolve(LOpts, LReport) then
      begin
        SetLength(LPass0, LBars);
        SetLength(LPass1, LBars);
        SetLength(LPass2, LBars);
        for X := 0 to LBars - 1 do
        begin
          LPass0[X] := LGraph.PassGraph[0].Entry[X, 0, 0].Value;
          LPass1[X] := LGraph.PassGraph[1].Entry[X, 0, 0].Value;
          LPass2[X] := LGraph.PassGraph[2].Entry[X, 0, 0].Value;
        end;
        LSolved := True;
        Break;
      end;
    finally
      LGraph.Free;
    end;
  end;

  SetLength(Result.Bars, LBars);
  FillChar(LSeenTex, SizeOf(LSeenTex), 0);
  LPrevArc := '';
  LPrevFeel := '';
  Result.ArcSummary := '';
  Result.TextureSummary := '';
  Result.FeelSummary := '';
  Result.MinTempoScale := 1.0;
  Result.MaxTempoScale := 1.0;

  for X := 0 to LBars - 1 do
  begin
    Result.Bars[X].BarIndex := X;
    Result.Bars[X].Pinned := LIsPinned[X];
    if LSolved then
    begin
      Result.Bars[X].Arc := ParseArcToken(LPass0[X]);
      Result.Bars[X].Texture := ParseTextureToken(LPass1[X]);
      Result.Bars[X].Feel := ParseFeelToken(LPass2[X]);
    end
    else
    begin
      if LPinArc[X] <> '' then Result.Bars[X].Arc := ParseArcToken(LPinArc[X])
      else Result.Bars[X].Arc := pakPulse;
      if LPinTex[X] <> '' then Result.Bars[X].Texture := ParseTextureToken(LPinTex[X])
      else Result.Bars[X].Texture := ptkWarmPocket;
      if LPinFeel[X] <> '' then Result.Bars[X].Feel := ParseFeelToken(LPinFeel[X])
      else Result.Bars[X].Feel := pfkSteady;
    end;
    PopulateBarParameters(Result.Bars[X], AProfile, LTempoGain, LMinScaleBound, LMaxScaleBound, LPinFeel[X] <> '');

    LBarMinS := Min(Result.Bars[X].TempoScaleStart, Result.Bars[X].TempoScaleEnd);
    LBarMaxS := Max(Result.Bars[X].TempoScaleStart, Result.Bars[X].TempoScaleEnd);
    if X = 0 then
    begin
      Result.MinTempoScale := LBarMinS;
      Result.MaxTempoScale := LBarMaxS;
    end
    else
    begin
      if LBarMinS < Result.MinTempoScale then Result.MinTempoScale := LBarMinS;
      if LBarMaxS > Result.MaxTempoScale then Result.MaxTempoScale := LBarMaxS;
    end;

    if Result.Bars[X].ArcToken <> LPrevArc then
    begin
      if Result.ArcSummary <> '' then Result.ArcSummary := Result.ArcSummary + ' -> ';
      Result.ArcSummary := Result.ArcSummary + Copy(Result.Bars[X].ArcToken, 5, 32);
      LPrevArc := Result.Bars[X].ArcToken;
    end;
    if not LSeenTex[Result.Bars[X].Texture] then
    begin
      LSeenTex[Result.Bars[X].Texture] := True;
      if Result.TextureSummary <> '' then Result.TextureSummary := Result.TextureSummary + ', ';
      Result.TextureSummary := Result.TextureSummary + Copy(Result.Bars[X].TextureToken, 5, 32);
    end;
    if Result.Bars[X].FeelToken <> LPrevFeel then
    begin
      if Result.FeelSummary <> '' then Result.FeelSummary := Result.FeelSummary + ' -> ';
      Result.FeelSummary := Result.FeelSummary + Copy(Result.Bars[X].FeelToken, 6, 32);
      LPrevFeel := Result.Bars[X].FeelToken;
    end;
  end;

  Result.HasTempoVariation := (Result.MaxTempoScale - Result.MinTempoScale) >= 0.015;
  Result.Solved := LSolved;
  Result.Enabled := True;
end;

end.
