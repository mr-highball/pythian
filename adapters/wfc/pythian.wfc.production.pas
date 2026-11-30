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
  pythian.acoustic.profile;

const
  WfcProductionPlanVersion = 1;
  WfcProductionPassCount = 2;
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
    pasGatedPad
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
    ptkBluesPocket
  );

  TProductionBarPin = record
    BarIndex: Integer;
    ArcToken: String;     // '' = unconstrained
    TextureToken: String; // '' = unconstrained
  end;
  TProductionBarPins = array of TProductionBarPin;

  TProductionBarPlan = record
    BarIndex: Integer;
    Arc: TProductionArcKind;
    ArcToken: String;
    Texture: TProductionTextureKind;
    TextureToken: String;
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

  { Solved bar-level Linked WFC Production & Sub-Beat Texture Graph (Graph 2).
    Operates on a coarser bar-level shape (BarCount x 1 across 2 WFC passes:
    'macro_arc' -> 'texture') and links directly to Graph 1's 8th-note solved
    harmony/bass/chords plus the measured TAcousticProfile at performance time. }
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
  end;

function ProductionArcToken(const AArc: TProductionArcKind): String;
function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
function ProductionBassStyleName(const AStyle: TProductionBassStyle): String;
function ProductionArpStyleName(const AStyle: TProductionArpStyle): String;
function ProductionGuitarStyleName(const AStyle: TProductionGuitarStyle): String;
function TryParseProductionArcToken(const AToken: String; out AArc: TProductionArcKind): Boolean;
function TryParseProductionTextureToken(const AToken: String; out ATexture: TProductionTextureKind): Boolean;
function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;

{ Solves the 2-pass bar-level WFC production graph deterministically for
  ABarCount bars, shaped by AProfile and seeded from ASeed. Portable native + pas2js. }
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan; overload;
function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan; overload;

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
    'tex_blues_pocket'
  );

function ProductionArcToken(const AArc: TProductionArcKind): String;
begin
  Result := CArcTokens[AArc];
end;

function ProductionTextureToken(const ATexture: TProductionTextureKind): String;
begin
  Result := CTextureTokens[ATexture];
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

function ParseArcToken(const AToken: String): TProductionArcKind;
begin
  TryParseProductionArcToken(AToken, Result);
end;

function ParseTextureToken(const AToken: String): TProductionTextureKind;
begin
  TryParseProductionTextureToken(AToken, Result);
end;

function CopyProductionPlan(const APlan: TProductionPlan): TProductionPlan;
begin
  Result := APlan;
  Result.Bars := Copy(APlan.Bars);
end;

procedure PopulateBarParameters(var ABar: TProductionBarPlan;
  const AProfile: TAcousticProfile);
begin
  ABar.ArcToken := CArcTokens[ABar.Arc];
  ABar.TextureToken := CTextureTokens[ABar.Texture];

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
  end;
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed): TProductionPlan;
begin
  Result := SolveWfcProductionPlan(ABarCount, AProfile, ASeed, nil);
end;

function SolveWfcProductionPlan(const ABarCount: Integer;
  const AProfile: TAcousticProfile; const ASeed: TGraphSeed;
  const APins: TProductionBarPins): TProductionPlan;
var
  LBars, X, LDropBar, LPeakBar, I: Integer;
  LGraph: TGraph;
  LOpts: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LPass0, LPass1: TGraphValues;
  LAllowArp16, LAllowOctave, LAllowDrive, LAllowGated, LAllowChime: Boolean;
  LAllowPowerRiff, LAllowPalmChug, LAllowStrum, LAllowHalfTime, LAllowBluesPocket: Boolean;
  LIsRock, LIsSpaciousBlues, LIsCleanPluck: Boolean;
  LWOpen, LWWarm, LWDrive, LWOct, LWChime, LWArpUp, LWArpUD, LWGated: Integer;
  LWPowerRiff, LWPalmChug, LWStrum, LWHalfTime, LWBluesPocket: Integer;
  LAllowedTex, LAllTex, LAllArcs: TGraphValues;
  LSeenTex: array[TProductionTextureKind] of Boolean;
  LPinArc, LPinTex: array of String;
  LIsPinned: array of Boolean;
  LArcTmp: TProductionArcKind;
  LTexTmp: TProductionTextureKind;
  LPrevArc: String;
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

  function BuildGraph(const ARunSeed: TGraphSeed; const AForceMilestones, ARelaxRules: Boolean): TGraph;
  var
    G: TGraph;
    Idx: Integer;
  begin
    G := TGraph.Create;
    try
      G.Seed := ARunSeed;
      G.Reshape(LBars, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.SetAxisNames('bar', 'lane', 'depth');

      // =======================================================================
      // PASS 0: MACRO_ARC (Bar-by-bar musical arrangement & dynamic contour)
      // Note: in vendor/wfc/src/wfc.pas, A.NewRule([gdWest], [B]) allows A->B
      // moving left-to-right (+X) and A.NewRule([gdEast], [B]) allows B->A.
      // =======================================================================
      G.CurrentPass := 'macro_arc';
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        G.AddValue('arc_intro', 2).NewRule([gdWest, gdEast], LAllArcs);
        G.AddValue('arc_pulse', 6).NewRule([gdWest, gdEast], LAllArcs);
        G.AddValue('arc_lift', 5).NewRule([gdWest, gdEast], LAllArcs);
        G.AddValue('arc_peak', 6).NewRule([gdWest, gdEast], LAllArcs);
        G.AddValue('arc_drop', 3).NewRule([gdWest, gdEast], LAllArcs);
        G.AddValue('arc_resolve', 2).NewRule([gdWest, gdEast], LAllArcs);
      end
      else
      begin
        G.AddValue('arc_intro', 2)
          .NewRule([gdWest], ['arc_intro', 'arc_pulse', 'arc_lift'])
          .NewRule([gdEast], ['arc_intro', 'arc_resolve']);
        G.AddValue('arc_pulse', 6)
          .NewRule([gdWest], ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve']);
        G.AddValue('arc_lift', 5)
          .NewRule([gdWest], ['arc_lift', 'arc_peak', 'arc_pulse'])
          .NewRule([gdEast], ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_drop']);
        G.AddValue('arc_peak', 6)
          .NewRule([gdWest], ['arc_peak', 'arc_drop', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_lift', 'arc_peak']);
        G.AddValue('arc_drop', 3)
          .NewRule([gdWest], ['arc_drop', 'arc_lift', 'arc_pulse', 'arc_resolve'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop']);
        G.AddValue('arc_resolve', 2)
          .NewRule([gdWest], ['arc_resolve', 'arc_intro', 'arc_pulse'])
          .NewRule([gdEast], ['arc_pulse', 'arc_peak', 'arc_drop', 'arc_resolve']);
      end;

      for Idx := 0 to LBars - 1 do
        G.SetAllowedValues(Idx, 0, 0, LAllArcs);

      if AForceMilestones and (LBars >= 6) then
      begin
        { Section-aware bar domains prevent 1-bar energy whiplash and sculpt a
          real musical macro form: intro/groove -> build/peak -> atmospheric
          mid-track breakdown -> soaring lift/climax -> resolving cadence. }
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
      // PASS 1: TEXTURE (Sub-beat articulation, guitar riff & arpeggio matrix)
      // Cross-pass constrained by Pass 0 ('macro_arc') + source TAcousticProfile
      // =======================================================================
      G.SwitchToPass('texture');
      G.PassMode := gpmOverlay;

      if ARelaxRules then
      begin
        G.AddValue('tex_open_wash', LWOpen).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_warm_pocket', LWWarm).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_eighth_drive', LWDrive).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_octave_pump', LWOct).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_chime_eighth', LWChime).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_arp16_up', LWArpUp).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_arp16_updown', LWArpUD).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_gated_pulse', LWGated).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_power_riff', LWPowerRiff).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_palm_chug', LWPalmChug).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_strum_groove', LWStrum).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_halftime_heavy', LWHalfTime).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
        G.AddValue('tex_blues_pocket', LWBluesPocket).RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0), LAllArcs).NewRule([gdEast, gdWest], LAllTex);
      end
      else
      begin
        G.AddValue('tex_open_wash', LWOpen)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_warm_pocket', LWWarm)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_eighth_drive', LWDrive)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_octave_pump', LWOct)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_chime_eighth', LWChime)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_up', LWArpUp)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_arp16_updown', LWArpUD)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_gated_pulse', LWGated)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_power_riff', LWPowerRiff)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_palm_chug', LWPalmChug)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_strum_groove', LWStrum)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_halftime_heavy', LWHalfTime)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_pulse', 'arc_lift', 'arc_peak', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);

        G.AddValue('tex_blues_pocket', LWBluesPocket)
          .RequireFromPassAt('macro_arc', MakeGraphOffset(0, 0, 0),
            ['arc_intro', 'arc_pulse', 'arc_lift', 'arc_peak', 'arc_drop', 'arc_resolve'])
          .NewRule([gdEast, gdWest], LAllowedTex);
      end;

      for Idx := 0 to LBars - 1 do
      begin
        if LPinTex[Idx] <> '' then
          G.SetAllowedValues(Idx, 0, 0, [LPinTex[Idx]])
        else
          G.SetAllowedValues(Idx, 0, 0, LAllowedTex);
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
  Result.GraphShape := Format('%dx1 (%d-pass WFC: macro_arc -> texture)',
    [LBars, WfcProductionPassCount]);

  { Derive style-generalized Pass 1 domain admission and weights strictly from
    measured physical acoustics (zero genre-name overfitting). }
  LIsRock := AProfile.Valid and (AProfile.TimbreFamily = atfRockGuitar);
  LIsSpaciousBlues := LIsRock and (AProfile.Grit01 < 0.40) and (AProfile.SpaceTail01 >= 0.50) and
    (AProfile.SubBeatDrive01 < 0.25) and (AProfile.Punch01 < 0.42);
  LIsCleanPluck := AProfile.Valid and (AProfile.TimbreFamily = atfCleanPlucked);
  LAllowPowerRiff := False;
  LAllowPalmChug := False;
  LAllowStrum := False;
  LAllowHalfTime := False;
  LAllowBluesPocket := False;
  LWPowerRiff := 2;
  LWPalmChug := 2;
  LWStrum := 2;
  LWHalfTime := 2;
  LWBluesPocket := 2;

  if AProfile.Valid then
  begin
    if LIsSpaciousBlues then
    begin
      { Spacious Blues-Psych / Atmospheric Desert Rock: favor open swung blues
        comping and half-time groove over relentless palm-muted metal chugs. }
      LAllowBluesPocket := True;
      LAllowHalfTime := True;
      LAllowPowerRiff := True;
      LAllowStrum := True;
      LAllowPalmChug := False;
      LAllowDrive := False;
      LAllowArp16 := False;
      LAllowOctave := False;
      LAllowGated := False;
      LAllowChime := False;

      LWOpen := 6 + Round(AProfile.SpaceTail01 * 5.0);
      LWWarm := 4;
      LWDrive := 1;
      LWOct := 1;
      LWChime := 1;
      LWArpUp := 1;
      LWArpUD := 1;
      LWGated := 1;
      LWBluesPocket := 16 + Round(AProfile.SpaceTail01 * 10.0);
      LWHalfTime := 8 + Round((1.0 - AProfile.Punch01) * 5.0);
      LWPowerRiff := 4 + Round(AProfile.GuitarFuzz01 * 4.0);
      LWPalmChug := 1;
      LWStrum := 5 + Round(AProfile.Pluckiness01 * 4.0);
    end
    else if LIsRock then
    begin
      { Heavy Rock / Stoner / Doom Fuzz Guitar Band: crushing power riffs, half-time
        stomps and soulful blues-pocket breathing; admit tight palm-muted chugs only
        when the recording shows fast driving pulse (BassPulse >= 30% or Drive >= 25%). }
      LAllowPowerRiff := True;
      LAllowPalmChug := (AProfile.BassPulse01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.25);
      LAllowHalfTime := True;
      LAllowBluesPocket := (AProfile.SpaceTail01 >= 0.42) or (AProfile.SubBeatDrive01 < 0.25);
      LAllowStrum := (AProfile.Pluckiness01 >= 0.30) and (AProfile.GuitarFuzz01 < 0.45);
      LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.SubBeatDrive01 >= 0.25);
      LAllowArp16 := False;
      LAllowOctave := False;
      LAllowGated := False;
      LAllowChime := False;

      LWOpen := 4 + Round(AProfile.SpaceTail01 * 4.0);
      LWWarm := 2;
      LWDrive := 3 + Round(AProfile.BassPulse01 * 5.0);
      LWOct := 1;
      LWChime := 1;
      LWArpUp := 1;
      LWArpUD := 1;
      LWGated := 1;
      LWPowerRiff := 12 + Round(AProfile.GuitarFuzz01 * 10.0 + AProfile.Grit01 * 4.0);
      LWPalmChug := 6 + Round(AProfile.BassPulse01 * 8.0 + AProfile.SubBeatDrive01 * 6.0);
      LWStrum := 4 + Round(AProfile.Pluckiness01 * 6.0);
      LWHalfTime := 10 + Round(AProfile.GuitarFuzz01 * 6.0 + (1.0 - AProfile.SubBeatDrive01) * 6.0);
      LWBluesPocket := 8 + Round(AProfile.SpaceTail01 * 6.0);
    end
    else if LIsCleanPluck then
    begin
      { Clean Plucked / Indie / Acoustic Keys: natural strum grooves, warm pocket
        and gentle 8th chime without synthetic 16th EDM arps or heavy fuzz riffs. }
      LAllowStrum := True;
      LAllowDrive := (AProfile.BassPulse01 >= 0.28) or (AProfile.Punch01 >= 0.32);
      LAllowChime := (AProfile.Brightness01 >= 0.16) or (AProfile.SpaceTail01 >= 0.45);
      LAllowArp16 := False;
      LAllowOctave := False;
      LAllowGated := False;

      LWOpen := 4 + Round(AProfile.SpaceTail01 * 5.0);
      LWWarm := 7 + Round((1.0 - AProfile.SubBeatDrive01) * 5.0);
      LWDrive := 3 + Round(AProfile.BassPulse01 * 5.0);
      LWOct := 1;
      LWChime := 5 + Round(AProfile.Brightness01 * 5.0 + AProfile.SpaceTail01 * 3.0);
      LWArpUp := 1;
      LWArpUD := 1;
      LWGated := 1;
      LWStrum := 10 + Round(AProfile.Pluckiness01 * 10.0);
    end
    else
    begin
      { Electronic / Synth & Ambient / Wash: preserve full sub-beat arp, octave
        pump, gated pad and lush wash matrix. }
      LAllowArp16 := (AProfile.PulseSubdivision = 4) or (AProfile.SubBeatDrive01 >= 0.42);
      LAllowDrive := (AProfile.BassPulse01 >= 0.25) or (AProfile.Punch01 >= 0.32) or
                     (AProfile.Grit01 >= 0.30) or (AProfile.SubBeatDrive01 >= 0.35);
      LAllowOctave := (AProfile.SubWeight01 >= 0.48) and (AProfile.BassPulse01 >= 0.45) and
                      (AProfile.SubBeatDrive01 >= 0.40);
      LAllowGated := (AProfile.SpaceTail01 >= 0.50) and
                     ((AProfile.BassPulse01 >= 0.35) or (AProfile.SubBeatDrive01 >= 0.35));
      LAllowChime := ((AProfile.Brightness01 >= 0.22) or (AProfile.SpaceTail01 >= 0.52)) and
                     ((AProfile.Grit01 < 0.30) or (AProfile.SubBeatDrive01 >= 0.25));

      LWOpen  := 4 + Round(AProfile.SpaceTail01 * 5.0);
      LWWarm  := 2 + Round((1.0 - AProfile.SubBeatDrive01) * 9.0);
      LWDrive := 2 + Round(AProfile.BassPulse01 * 7.0 + AProfile.Grit01 * 7.0);
      LWOct   := 2 + Round(AProfile.SubWeight01 * 5.0 + AProfile.BassPulse01 * 6.0);
      LWChime := 1 + Round((1.0 - AProfile.SubBeatDrive01) * (AProfile.SpaceTail01 * 4.0 + AProfile.Brightness01 * 3.0));
      LWArpUp := 4 + Round(AProfile.SubBeatDrive01 * 24.0);
      LWArpUD := 4 + Round(AProfile.SubBeatDrive01 * 22.0);
      LWGated := 2 + Round(AProfile.SpaceTail01 * 4.0 + AProfile.BassPulse01 * 3.0);
    end;
  end
  else
  begin
    LAllowArp16 := False;
    LAllowDrive := True;
    LAllowOctave := False;
    LAllowGated := False;
    LAllowChime := True;
    LWOpen := 5;
    LWWarm := 8;
    LWDrive := 4;
    LWOct := 2;
    LWChime := 3;
    LWArpUp := 1;
    LWArpUD := 1;
    LWGated := 2;
  end;

  LAllArcs := nil;
  SetLength(LAllArcs, Length(CArcTokens));
  for LArcTmp := Low(TProductionArcKind) to High(TProductionArcKind) do
    LAllArcs[Ord(LArcTmp)] := CArcTokens[LArcTmp];

  LAllTex := nil;
  SetLength(LAllTex, Length(CTextureTokens));
  for LTexTmp := Low(TProductionTextureKind) to High(TProductionTextureKind) do
    LAllTex[Ord(LTexTmp)] := CTextureTokens[LTexTmp];

  SetLength(LPinArc, LBars);
  SetLength(LPinTex, LBars);
  SetLength(LIsPinned, LBars);
  for X := 0 to LBars - 1 do
  begin
    LPinArc[X] := '';
    LPinTex[X] := '';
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
  end;

  LAllowedTex := nil;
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
  for X := 0 to LBars - 1 do
    if LPinTex[X] <> '' then
      AddTex(LAllowedTex, LPinTex[X]);

  LOpts := DefaultGraphSolveOptions;
  LOpts.MaxBacktracks := 2048;

  LSolved := False;
  LPass0 := nil;
  LPass1 := nil;
  for LAttempt := 0 to 7 do
  begin
    LGraph := BuildGraph(Result.Seed + Cardinal(LAttempt * 7919),
      (LAttempt < 3) and (Length(APins) = 0), LAttempt >= 5);
    try
      if LGraph.TrySolve(LOpts, LReport) then
      begin
        SetLength(LPass0, LBars);
        SetLength(LPass1, LBars);
        for X := 0 to LBars - 1 do
        begin
          LPass0[X] := LGraph.PassGraph[0].Entry[X, 0, 0].Value;
          LPass1[X] := LGraph.PassGraph[1].Entry[X, 0, 0].Value;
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
  Result.ArcSummary := '';
  Result.TextureSummary := '';

  for X := 0 to LBars - 1 do
  begin
    Result.Bars[X].BarIndex := X;
    Result.Bars[X].Pinned := LIsPinned[X];
    if LSolved then
    begin
      Result.Bars[X].Arc := ParseArcToken(LPass0[X]);
      Result.Bars[X].Texture := ParseTextureToken(LPass1[X]);
    end
    else
    begin
      if LPinArc[X] <> '' then Result.Bars[X].Arc := ParseArcToken(LPinArc[X])
      else Result.Bars[X].Arc := pakPulse;
      if LPinTex[X] <> '' then Result.Bars[X].Texture := ParseTextureToken(LPinTex[X])
      else Result.Bars[X].Texture := ptkWarmPocket;
    end;
    PopulateBarParameters(Result.Bars[X], AProfile);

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
  end;

  Result.Solved := LSolved;
  Result.Enabled := True;
end;

end.
