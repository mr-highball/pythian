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
unit pythian.studio.voxel3d;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  JS,
  Web,
  pythian.studio.voxel3d.math;

type
  TVoxelDragMode = (vdmPan, vdmOrbit);
  TVoxelKind = (vkNone, vkProdBar, vkNote, vkDrum, vkPhrase, vkSection, vkArchetype);

  TVoxelSelection = record
    Kind: TVoxelKind;
    Index: Integer;       // BarIdx (Graph 2), CellIdx (Graph 1), PhraseIdx (Graph 3)
    SubIndex: Integer;    // Role 0..2 or Drum 0..2 for Graph 1
    ScreenX: Double;      // CSS px inside canvas
    ScreenY: Double;      // CSS px inside canvas
    Title: String;
    Subtitle: String;
    Detail: String;
    TimeSec: Double;
    MidiNote: Integer;
    Velocity: Integer;
    PartIndex: Integer;   // 0..5 for Solo Stem
  end;

  TVoxelHudSnapshot = record
    CellIndex: Integer;
    TotalCells: Integer;
    BarIndex: Integer;
    BarCount: Integer;
    BaseBpm: Integer;
    BarBpm: Integer;
    FeelLabel: String;
    FeelColor: String;
    ArcLabel: String;
    FxLabel: String;
    FxColor: String;
    HasGraph2: Boolean;
    HasGraph3: Boolean;
    HasLayer1: Boolean;
    SectionLabel: String;
    ArchetypeLabel: String;
    TimeSec: Double;
    DurationSec: Double;
    FollowPlayhead: Boolean;
    DragMode: TVoxelDragMode;
  end;

  TVoxelSelectCallback = procedure(const ASel: TVoxelSelection) of object;
  TVoxelHudCallback = procedure(const AHud: TVoxelHudSnapshot) of object;
  TVoxelSeekCallback = procedure(const ATimeSec: Double) of object;

  { Pure-Pascal Canvas 2D interactive 3D isometric / voxel visualizer for
    Pythian's 3-stratum Multi-Graph WFC architecture:
      - Stratum 0 (Floor):  Graph 2 (macro_arc -> texture -> tempo_feel -> fx_space) bar slabs
      - Stratum 1 (Middle): Graph 1 (9-provider decoded bass/chords/lead/drums)
      - Stratum 2 (Canopy): Graph 3 (phrase_role -> contour_density) 2-bar arches
    Supports direct drag-to-pan (default) & orbit toggle, pinch/wheel zoom,
    stratum toggles + explode animation, variable-tempo playhead laser stepping,
    and pixel-accurate front-to-back 3D voxel picking. }
  TStudioVoxelLattice3D = class
  private
    type
      TVoxelFaceColors = record
        Top: String;
        Left: String;
        Right: String;
        Stroke: String;
      end;

      TVoxelHitEntry = record
        Sel: TVoxelSelection;
        Quads: array[0..2] of TVoxelQuad2D;
        QuadCount: Integer;
      end;

      TVoxelDrawItem = record
        X0, X1, Y0, Y1, Z0, Z1: Double;
        Depth: Double;
        Colors: TVoxelFaceColors;
        Alpha: Double;
        IsActive: Boolean;
        IsPinned: Boolean;
        IsAttack: Boolean;
        LabelText: String;
        Sel: TVoxelSelection;
      end;

      TVoxelBarData = record
        BarIndex: Integer;
        Section: String;
        SectionBlock: Integer;
        SidechainPumpPct: Integer;
        Arc: String;
        Texture: String;
        Feel: String;
        FxSpace: String;
        DrumPhrase: String;
        GroovePattern: String;
        VoicingRole: String;
        BloomPct: Integer;
        EchoPct: Integer;
        ChorusPct: Integer;
        HallPct: Integer;
        BarBpm: Integer;
        DynPct: Integer;
        Pinned: Boolean;
      end;

      TVoxelPhraseData = record
        PhraseIndex: Integer;
        StartBar: Integer;
        EndBar: Integer;
        Role: String;
        Density: String;
        BreathPct: Integer;
        Pinned: Boolean;
        VocalActive: Boolean;
        VocalBreath: Boolean;
        VocalSectionRole: String;
      end;

      TVoxelSectionData = record
        SectionIndex: Integer;
        StartBar: Integer;
        EndBar: Integer;
        Token: String;
        LabelText: String;
      end;

      TVoxelNoteItem = record
        Role: Integer;
        Midi: Integer;
        Vel: Integer;
        Attack: Boolean;
      end;

      TVoxelDrumItem = record
        Drum: Integer;
        Vel: Integer;
      end;

      TVoxelCellData = record
        CellIndex: Integer;
        StartSec: Double;
        DurSec: Double;
        Notes: array of TVoxelNoteItem;
        Drums: array of TVoxelDrumItem;
      end;

      TActiveTouch = record
        PointerId: Integer;
        X, Y: Double;
      end;

    var
      FCanvas: TJSHTMLCanvasElement;
      FCam: TVoxelCamera;
      FDragMode: TVoxelDragMode;
      FCells: array of TVoxelCellData;
      FSpans: TVoxelCellSpans;
      FBars: array of TVoxelBarData;
      FPhrases: array of TVoxelPhraseData;
      FSections: array of TVoxelSectionData;
      FBaseBpm: Integer;
      FDurationSec: Double;
      FTotalCells: Integer;
      FHasGraph2: Boolean;
      FHasGraph3: Boolean;
      FShowLayer1: Boolean;
    FHasLayer1: Boolean;
      FArchetypeId: String;
      FArchetypeLabel: String;
      FArchetypeCount: Integer;
      FSectionSummary: String;
      FPlayTimeSec: Double;
      FPlayCell: Integer;
      FPlayFrac: Double;
      FPlaying: Boolean;
      FSelected: TVoxelSelection;
      FHitList: array of TVoxelHitEntry;
      FDirty: Boolean;
      FLastCssW: Integer;
      FLastCssH: Integer;
      FLastHudCell: Integer;
      FLastHudBar: Integer;
      FLastHudPlaying: Boolean;
      FLastTapMs: Double;
      // Pointer & pinch tracking
      FTouches: array of TActiveTouch;
      FDragging: Boolean;
      FDragMoved: Boolean;
      FDragPointerId: Integer;
      FDragOrbitOverride: Boolean;
      FDragStartX, FDragStartY: Double;
      FDragLastX, FDragLastY: Double;
      FPinchPrevDist: Double;
      FOnSelect: TVoxelSelectCallback;
      FOnHud: TVoxelHudCallback;
      FOnSeek: TVoxelSeekCallback;
      { Guided Inpaint integration: selection cage, per-part mute/target & 3D git-blame tinting }
      FHighlightStartCell: Integer;
      FHighlightEndCell: Integer;
      FMutedParts: array[0..5] of Boolean;
      FTargetedParts: array[0..5] of Boolean;
      FBlameCells: TJSArray;
      FBlameColorByRev: array of Integer;
      FShowBlameOverlay: Boolean;

    function JNum(const AObj: TJSObject; const AKey: String; const ADef: Double = 0): Double;
    function JStr(const AObj: TJSObject; const AKey: String; const ADef: String = ''): String;
    function JBool(const AObj: TJSObject; const AKey: String; const ADef: Boolean = False): Boolean;
    procedure EnsureCanvasSize(out ACssW, ACssH, ADpr: Double);
    procedure PushHit(const ASel: TVoxelSelection; const AQuads: array of TVoxelQuad2D;
      const AQuadCount: Integer);
    procedure DrawPrism(const ACtx: TJSCanvasRenderingContext2D;
      const AItem: TVoxelDrawItem; const AOriginX, AOriginY, ABaseScale: Double;
      const AFaces: TVoxelVisibleFaces; const ARecordHit: Boolean);
    procedure DrawBackground(const ACtx: TJSCanvasRenderingContext2D;
      const AW, AH: Double);
    procedure DrawPlayheadCurtain(const ACtx: TJSCanvasRenderingContext2D;
      const AOriginX, AOriginY, ABaseScale: Double; const AMaxZ: Double);
    procedure DrawCouplingBeams(const ACtx: TJSCanvasRenderingContext2D;
      const AOriginX, AOriginY, ABaseScale: Double;
      const AG1BaseZ, AG3BaseZ: Double);
    procedure DrawGraph2FxRibbons(const ACtx: TJSCanvasRenderingContext2D;
      const AOriginX, AOriginY, ABaseScale: Double;
      const AMinBar, AMaxBar, AActiveBar: Integer);
    procedure DrawGraph2PacingCues(const ACtx: TJSCanvasRenderingContext2D;
      const AOriginX, AOriginY, ABaseScale: Double;
      const AMinBar, AMaxBar, AActiveBar: Integer);
    procedure DrawInpaintSelectionCage(const ACtx: TJSCanvasRenderingContext2D;
      const AOriginX, AOriginY, ABaseScale, AG1BaseZ, AMaxZ: Double);
    function LookupCellBlameColor(const APart, ACell: Integer): Integer;
    function HitTest(const ALocalX, ALocalY: Double; out ASel: TVoxelSelection): Boolean;
    procedure EmitHud(const AForce: Boolean = False);
    procedure HandlePointerDown(const AE: TJSEvent);
    procedure HandlePointerMove(const AE: TJSEvent);
    procedure HandlePointerUp(const AE: TJSEvent);
    procedure HandleWheel(const AE: TJSEvent);
    procedure HandleContextMenu(const AE: TJSEvent);
    procedure UpsertTouch(const AId: Integer; const AX, AY: Double);
    procedure RemoveTouch(const AId: Integer);
    function TwoTouchDistance: Double;
    procedure UpdateSelectedScreenCoords;
  public
    constructor Create(const ACanvas: TJSHTMLCanvasElement);
    procedure LoadFromXRay(const AXRay, AScore, AArcPins, ATexPins, AFeelPins,
      AFxPins, APhrasePins: TJSObject; const ADrumPins: TJSObject = nil;
      const AGroovePins: TJSObject = nil; const AVoicPins: TJSObject = nil);
    procedure SyncPins(const AXRay, AArcPins, ATexPins, AFeelPins, AFxPins,
      APhrasePins: TJSObject; const ADrumPins: TJSObject = nil;
      const AGroovePins: TJSObject = nil; const AVoicPins: TJSObject = nil);
    procedure UpdatePlayback(const ATimeSec: Double; const APlaying: Boolean);
    procedure Tick(const ADtSec: Double);
    procedure Render;
    procedure StepByCells(const ADelta: Integer);
    procedure SeekToFraction(const AFrac: Double);
    procedure ResetCamera;
    procedure SetDragMode(const AMode: TVoxelDragMode);
    procedure ToggleDragMode;
    procedure SetFollowPlayhead(const AFollow: Boolean);
    procedure ToggleFollowPlayhead;
    procedure ToggleExplode;
    procedure ToggleStratum(const AStratum: Integer);
    function GetSectionBarRange(const ASectionIndex: Integer; out AStartBar, AEndBar: Integer): Boolean;
    procedure SetHighlightRange(const AStartCell, AEndCell: Integer);
    procedure SetPartStates(const AMuted, ATargeted: array of Boolean);
    procedure SetBlameData(const ABlameCells, ACommits: TJSArray; const AShow: Boolean);
    procedure ToggleBlameOverlay;
    procedure FocusCell(const ACellIndex: Integer);
    procedure ClearSelection;
    function CurrentHud: TVoxelHudSnapshot;
    property Camera: TVoxelCamera read FCam;
    property DragMode: TVoxelDragMode read FDragMode;
    property Selected: TVoxelSelection read FSelected;
    property HasGraph2: Boolean read FHasGraph2;
    property HasGraph3: Boolean read FHasGraph3;
    property HasLayer1: Boolean read FHasLayer1;
    property ShowLayer1: Boolean read FShowLayer1;
    property BaseBpm: Integer read FBaseBpm;
    property ShowBlameOverlay: Boolean read FShowBlameOverlay;
    property OnSelect: TVoxelSelectCallback read FOnSelect write FOnSelect;
    property OnHud: TVoxelHudCallback read FOnHud write FOnHud;
    property OnSeek: TVoxelSeekCallback read FOnSeek write FOnSeek;
  end;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  pythian.studio.canvas;

type
  TEventListenerProc = procedure(const AE: TJSEvent) of object;

procedure BindEv(const ATarget: TJSEventTarget; const AEvent: String;
  const AFn: TEventListenerProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, JSValue(AFn));
end;

function MakeFaceColors(const ATop, ALeft, ARight, AStroke: String): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  Result.Top := ATop;
  Result.Left := ALeft;
  Result.Right := ARight;
  Result.Stroke := AStroke;
end;

function ArcFaceColors(const AArc: String; const AIsActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  if AArc = 'arc_peak' then
  begin
    if AIsActive then
      Result := MakeFaceColors('rgba(34,211,238,0.44)', 'rgba(14,116,144,0.58)', 'rgba(8,51,68,0.68)', 'rgba(103,232,249,0.92)')
    else
      Result := MakeFaceColors('rgba(34,211,238,0.20)', 'rgba(14,116,144,0.34)', 'rgba(8,51,68,0.45)', 'rgba(34,211,238,0.48)');
  end
  else if AArc = 'arc_lift' then
  begin
    if AIsActive then
      Result := MakeFaceColors('rgba(129,140,248,0.42)', 'rgba(67,56,202,0.56)', 'rgba(49,46,129,0.66)', 'rgba(165,180,252,0.90)')
    else
      Result := MakeFaceColors('rgba(129,140,248,0.18)', 'rgba(67,56,202,0.32)', 'rgba(49,46,129,0.42)', 'rgba(129,140,248,0.42)');
  end
  else if AArc = 'arc_drop' then
  begin
    if AIsActive then
      Result := MakeFaceColors('rgba(244,114,182,0.42)', 'rgba(157,23,77,0.56)', 'rgba(80,7,36,0.68)', 'rgba(249,168,212,0.90)')
    else
      Result := MakeFaceColors('rgba(244,114,182,0.18)', 'rgba(157,23,77,0.32)', 'rgba(80,7,36,0.42)', 'rgba(244,114,182,0.42)');
  end
  else if (AArc = 'arc_intro') or (AArc = 'arc_resolve') then
  begin
    if AIsActive then
      Result := MakeFaceColors('rgba(52,211,153,0.40)', 'rgba(6,95,70,0.54)', 'rgba(6,78,59,0.66)', 'rgba(110,231,183,0.90)')
    else
      Result := MakeFaceColors('rgba(52,211,153,0.17)', 'rgba(6,95,70,0.30)', 'rgba(6,78,59,0.42)', 'rgba(52,211,153,0.40)');
  end
  else
  begin
    // arc_pulse / default
    if AIsActive then
      Result := MakeFaceColors('rgba(56,189,248,0.34)', 'rgba(30,58,138,0.50)', 'rgba(15,23,42,0.68)', 'rgba(125,211,252,0.85)')
    else
      Result := MakeFaceColors('rgba(30,41,59,0.68)', 'rgba(21,30,46,0.82)', 'rgba(13,19,31,0.90)', 'rgba(71,85,105,0.46)');
  end;
end;

function FeelAccentColor(const AFeel: String): String;
begin
  if AFeel = 'feel_halftime' then Exit('#f472b6');
  if AFeel = 'feel_doubletime' then Exit('#fbbf24');
  if AFeel = 'feel_push' then Exit('#38bdf8');
  if (AFeel = 'feel_pullback') or (AFeel = 'feel_ritard') then Exit('#34d399');
  if AFeel = 'feel_breakdown' then Exit('#f87171');
  Result := '#94a3b8';
end;

function NormalizeFxSendPct(const AVal: Double): Integer;
begin
  if AVal <= 0.0 then Exit(0);
  if AVal <= 1.0 then Result := Round(AVal * 100.0)
  else Result := Round(AVal);
  Result := Max(0, Min(100, Result));
end;

function FxAccentColor(const AFx: String): String;
begin
  if AFx = 'fx_key_bloom' then Exit('#22d3ee');
  if AFx = 'fx_dub_echo' then Exit('#fbbf24');
  if AFx = 'fx_wide_chorus' then Exit('#c084fc');
  if AFx = 'fx_cavern_wash' then Exit('#4fd1c5');
  if AFx = 'fx_gated_hall' then Exit('#fb7185');
  if AFx = 'fx_warm_room' then Exit('#eac570');
  if AFx = 'fx_dry_intimate' then Exit('#94a3b8');
  Result := '';
end;

function FormatBarFxDetail(const AFxSpace: String;
  const ABloomPct, AEchoPct, AChorusPct, AHallPct: Integer): String;
var
  LSends: String;
begin
  if AFxSpace = '' then Exit('');
  Result := ' · FX: ' + StringReplace(AFxSpace, 'fx_', '', []);
  LSends := '';
  if ABloomPct > 0 then
    LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Bloom ' + IntToStr(ABloomPct) + '%';
  if AEchoPct > 0 then
    LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Echo ' + IntToStr(AEchoPct) + '%';
  if AChorusPct > 0 then
    LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Chorus ' + IntToStr(AChorusPct) + '%';
  if AHallPct > 0 then
    LSends := LSends + IfThen(LSends <> '', ' · ', '') + 'Hall ' + IntToStr(AHallPct) + '%';
  if LSends <> '' then
    Result := Result + ' (' + LSends + ')';
end;

function NoteFaceColors(const ARole: Integer; const AAttack, AActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  case ARole of
    0: // Bass - coral/rose
      if AActive then
        Result := MakeFaceColors('#fda4af', '#fb7185', '#be123c', '#ffe4e6')
      else if AAttack then
        Result := MakeFaceColors('#fb7185', '#e11d48', '#881337', 'rgba(253,164,175,0.65)')
      else
        Result := MakeFaceColors('rgba(251,113,133,0.55)', 'rgba(225,29,72,0.48)', 'rgba(136,19,55,0.48)', 'rgba(251,113,133,0.30)');
    1: // Harmony - violet
      if AActive then
        Result := MakeFaceColors('#ddd6fe', '#a78bfa', '#6d28d9', '#f5f3ff')
      else if AAttack then
        Result := MakeFaceColors('#a78bfa', '#7c3aed', '#4c1d95', 'rgba(221,214,254,0.60)')
      else
        Result := MakeFaceColors('rgba(167,139,250,0.48)', 'rgba(124,58,237,0.42)', 'rgba(76,29,149,0.42)', 'rgba(167,139,250,0.26)');
  else // Lead - electric cyan
    if AActive then
      Result := MakeFaceColors('#a5f3fc', '#22d3ee', '#0e7490', '#ecfeff')
    else if AAttack then
      Result := MakeFaceColors('#22d3ee', '#0891b2', '#164e63', 'rgba(165,243,252,0.68)')
    else
      Result := MakeFaceColors('rgba(34,211,238,0.52)', 'rgba(8,145,178,0.45)', 'rgba(22,78,99,0.45)', 'rgba(34,211,238,0.28)');
  end;
end;

function DrumFaceColors(const ADrum: Integer; const AActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  case ADrum of
    0: // Kick - amber
      if AActive then
        Result := MakeFaceColors('#fde68a', '#f59e0b', '#b45309', '#fffbeb')
      else
        Result := MakeFaceColors('#f59e0b', '#d97706', '#78350f', 'rgba(253,230,138,0.55)');
    1: // Snare - bright orange
      if AActive then
        Result := MakeFaceColors('#fed7aa', '#fb923c', '#c2410c', '#fff7ed')
      else
        Result := MakeFaceColors('#fb923c', '#ea580c', '#7c2d12', 'rgba(254,215,170,0.55)');
  else // Hat / Cymbal - yellow gold
    if AActive then
      Result := MakeFaceColors('#fef9c3', '#fde047', '#a16207', '#fefce8')
    else
      Result := MakeFaceColors('#fde047', '#ca8a04', '#713f12', 'rgba(254,249,195,0.50)');
  end;
end;

function SectionFaceColors(const AToken: String; const AActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  if Pos('intro', AToken) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(125,211,252,0.52)', 'rgba(56,189,248,0.44)', 'rgba(2,132,199,0.48)', 'rgba(224,242,254,0.95)')
    else
      Result := MakeFaceColors('rgba(56,189,248,0.26)', 'rgba(14,165,233,0.22)', 'rgba(3,105,161,0.26)', 'rgba(125,211,252,0.58)');
  end
  else if Pos('contrast_b', AToken) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(244,114,182,0.56)', 'rgba(219,39,119,0.48)', 'rgba(157,23,77,0.52)', 'rgba(252,231,243,0.96)')
    else
      Result := MakeFaceColors('rgba(236,72,153,0.28)', 'rgba(190,24,93,0.24)', 'rgba(131,24,67,0.28)', 'rgba(244,114,182,0.62)');
  end
  else if Pos('theme_a_var', AToken) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(196,181,253,0.54)', 'rgba(139,92,246,0.46)', 'rgba(91,33,182,0.50)', 'rgba(237,233,254,0.95)')
    else
      Result := MakeFaceColors('rgba(167,139,250,0.27)', 'rgba(124,58,237,0.23)', 'rgba(76,29,149,0.27)', 'rgba(196,181,253,0.60)');
  end
  else if Pos('break', AToken) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(253,224,71,0.50)', 'rgba(234,179,8,0.42)', 'rgba(161,98,7,0.48)', 'rgba(254,249,195,0.95)')
    else
      Result := MakeFaceColors('rgba(250,204,21,0.24)', 'rgba(202,138,4,0.20)', 'rgba(133,77,14,0.24)', 'rgba(253,224,71,0.55)');
  end
  else if Pos('outro', AToken) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(148,163,184,0.50)', 'rgba(100,116,139,0.42)', 'rgba(51,65,85,0.48)', 'rgba(226,232,240,0.95)')
    else
      Result := MakeFaceColors('rgba(148,163,184,0.24)', 'rgba(100,116,139,0.20)', 'rgba(51,65,85,0.24)', 'rgba(203,213,225,0.52)');
  end
  else // sec_theme_a - glowing emerald/teal
  begin
    if AActive then
      Result := MakeFaceColors('rgba(52,211,153,0.56)', 'rgba(16,185,129,0.48)', 'rgba(6,95,70,0.52)', 'rgba(209,250,229,0.96)')
    else
      Result := MakeFaceColors('rgba(16,185,129,0.28)', 'rgba(5,150,105,0.24)', 'rgba(6,78,59,0.28)', 'rgba(110,231,183,0.60)');
  end;
end;

function FormatSectionShortLabel(const AToken: String): String;
begin
  if Pos('theme_a_var', AToken) > 0 then Result := 'Theme A'''
  else if Pos('theme_a', AToken) > 0 then Result := 'Theme A'
  else if Pos('contrast_b', AToken) > 0 then Result := 'Contrast B'
  else if Pos('intro', AToken) > 0 then Result := 'Intro'
  else if Pos('break', AToken) > 0 then Result := 'Break'
  else if Pos('outro', AToken) > 0 then Result := 'Outro'
  else Result := StringReplace(AToken, 'sec_', '', []);
end;

function PhraseFaceColors(const ARole: String; const AActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  if Pos('breath', ARole) > 0 then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(148,163,184,0.34)', 'rgba(100,116,139,0.28)', 'rgba(71,85,105,0.32)', 'rgba(203,213,225,0.80)')
    else
      Result := MakeFaceColors('rgba(100,116,139,0.16)', 'rgba(71,85,105,0.14)', 'rgba(51,65,85,0.18)', 'rgba(148,163,184,0.38)');
  end
  else if (Pos('solo', ARole) > 0) or (Pos('flurry', ARole) > 0) then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(251,191,36,0.44)', 'rgba(217,119,6,0.38)', 'rgba(146,64,14,0.44)', 'rgba(253,230,138,0.95)')
    else
      Result := MakeFaceColors('rgba(251,191,36,0.24)', 'rgba(217,119,6,0.22)', 'rgba(146,64,14,0.26)', 'rgba(251,191,36,0.55)');
  end
  else if (Pos('learned', ARole) > 0) or (Pos('motif', ARole) > 0) then
  begin
    if AActive then
      Result := MakeFaceColors('rgba(52,211,153,0.44)', 'rgba(16,185,129,0.38)', 'rgba(6,95,70,0.44)', 'rgba(167,243,208,0.95)')
    else
      Result := MakeFaceColors('rgba(52,211,153,0.22)', 'rgba(16,185,129,0.20)', 'rgba(6,95,70,0.24)', 'rgba(52,211,153,0.55)');
  end
  else
  begin
    if AActive then
      Result := MakeFaceColors('rgba(167,139,250,0.44)', 'rgba(124,58,237,0.38)', 'rgba(76,29,149,0.44)', 'rgba(221,214,254,0.95)')
    else
      Result := MakeFaceColors('rgba(167,139,250,0.22)', 'rgba(124,58,237,0.20)', 'rgba(76,29,149,0.24)', 'rgba(167,139,250,0.52)');
  end;
end;

function ShortRoleLabel(const ARole: Integer): String;
begin
  case ARole of
    0: Result := 'Bass';
    1: Result := 'Chords';
    2: Result := 'Lead';
  else
    Result := 'Voice';
  end;
end;

function BlameFaceColors(const AColorIndex: Integer; const AActive: Boolean): TStudioVoxelLattice3D.TVoxelFaceColors;
begin
  case ((AColorIndex - 1) mod 7) + 1 of
    1: if AActive then Result := MakeFaceColors('#f0abfc', '#e879f9', '#a21caf', '#fdf4ff')
       else Result := MakeFaceColors('#d946ef', '#a21caf', '#701a75', '#f5d0fe');
    2: if AActive then Result := MakeFaceColors('#fde047', '#facc15', '#a16207', '#fefce8')
       else Result := MakeFaceColors('#eab308', '#ca8a04', '#854d0e', '#fef08a');
    3: if AActive then Result := MakeFaceColors('#6ee7b7', '#34d399', '#047857', '#ecfdf5')
       else Result := MakeFaceColors('#10b981', '#059669', '#065f46', '#a7f3d0');
    4: if AActive then Result := MakeFaceColors('#fdba74', '#fb923c', '#c2410c', '#fff7ed')
       else Result := MakeFaceColors('#f97316', '#ea580c', '#9a3412', '#fed7aa');
    5: if AActive then Result := MakeFaceColors('#fda4af', '#fb7185', '#be123c', '#fff1f2')
       else Result := MakeFaceColors('#f43f5e', '#e11d48', '#9f1239', '#fecdd3');
    6: if AActive then Result := MakeFaceColors('#a5f3fc', '#22d3ee', '#0e7490', '#ecfeff')
       else Result := MakeFaceColors('#06b6d4', '#0891b2', '#155e75', '#67e8f9');
  else
    if AActive then Result := MakeFaceColors('#c4b5fd', '#a78bfa', '#6d28d9', '#f5f3ff')
    else Result := MakeFaceColors('#8b5cf6', '#7c3aed', '#5b21b6', '#ddd6fe');
  end;
end;

function ShortDrumLabel(const ADrum: Integer): String;
begin
  case ADrum of
    0: Result := 'Kick';
    1: Result := 'Snare';
    2: Result := 'Hi-Hat';
  else
    Result := 'Drum';
  end;
end;

constructor TStudioVoxelLattice3D.Create(const ACanvas: TJSHTMLCanvasElement);
begin
  inherited Create;
  FCanvas := ACanvas;
  FCam := DefaultVoxelCamera;
  FDragMode := vdmPan; // Default to tactile timeline pan/drag per operator preference
  FBaseBpm := 120;
  FShowLayer1 := True;
  FDurationSec := 32.0;
  FTotalCells := 0;
  FPlayTimeSec := 0.0;
  FPlayCell := 0;
  FPlayFrac := 0.0;
  FPlaying := False;
  FSelected.Kind := vkNone;
  FDirty := True;
  FHighlightStartCell := -1;
  FHighlightEndCell := -1;
  FShowBlameOverlay := False;
  FBlameCells := nil;
  SetLength(FBlameColorByRev, 0);
  FLastHudCell := -1;
  FLastHudBar := -1;
  FLastHudPlaying := False;
  FLastTapMs := 0.0;
  FDragging := False;
  FDragMoved := False;
  FDragPointerId := -1;
  FPinchPrevDist := 0.0;

  if FCanvas <> nil then
  begin
    BindEv(FCanvas, 'pointerdown', @HandlePointerDown);
    BindEv(FCanvas, 'pointermove', @HandlePointerMove);
    BindEv(FCanvas, 'pointerup', @HandlePointerUp);
    BindEv(FCanvas, 'pointercancel', @HandlePointerUp);
    BindEv(FCanvas, 'wheel', @HandleWheel);
    BindEv(FCanvas, 'contextmenu', @HandleContextMenu);
  end;
end;

function TStudioVoxelLattice3D.JNum(const AObj: TJSObject; const AKey: String;
  const ADef: Double): Double;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isNumber(V) then Result := Double(V)
  else Result := ADef;
end;

function TStudioVoxelLattice3D.JStr(const AObj: TJSObject; const AKey: String;
  const ADef: String): String;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isString(V) then Result := String(V)
  else Result := ADef;
end;

function TStudioVoxelLattice3D.JBool(const AObj: TJSObject; const AKey: String;
  const ADef: Boolean): Boolean;
var
  V: JSValue;
begin
  if AObj = nil then Exit(ADef);
  V := AObj[AKey];
  if isBoolean(V) then Result := Boolean(V)
  else Result := ADef;
end;

procedure TStudioVoxelLattice3D.LoadFromXRay(const AXRay, AScore, AArcPins,
  ATexPins, AFeelPins, AFxPins, APhrasePins: TJSObject;
  const ADrumPins: TJSObject; const AGroovePins: TJSObject;
  const AVoicPins: TJSObject);
var
  LCellsArr, LNotesArr, LDrumsArr, LBarsArr, LPhrArr: TJSArray;
  LCellObj, LNoteObj, LDrumObj, LProdObj, LBarObj, LPhrObj, LPhrGraph: TJSObject;
  I, J, LCount: Integer;
  LEndSec: Double;
begin
  FCells := nil;
  FSpans := nil;
  FBars := nil;
  FPhrases := nil;
  FSections := nil;
  FHasGraph2 := False;
  FHasGraph3 := False;
  FHasLayer1 := False;
  FArchetypeId := '';
  FArchetypeLabel := '';
  FArchetypeCount := 0;
  FSectionSummary := '';
  FSelected.Kind := vkNone;
  FTotalCells := 0;
  FBaseBpm := 120;
  FDurationSec := 0.0;

  if AXRay <> nil then
  begin
    FBaseBpm := Max(40, Min(240, Trunc(JNum(AXRay, 'tempo_bpm', 120))));
    FTotalCells := Trunc(JNum(AXRay, 'total_cells', 0));
    FDurationSec := JNum(AXRay, 'duration_ms', 0) / 1000.0;
    if (FDurationSec <= 0.1) and (JNum(AXRay, 'music_frames', 0) > 0) then
      FDurationSec := JNum(AXRay, 'music_frames', 0) / Max(8000.0, JNum(AXRay, 'sample_rate', 24000));
  end;

  if (AScore <> nil) and isArray(AScore['cells']) then
  begin
    LCellsArr := TJSArray(AScore['cells']);
    LCount := LCellsArr.length;
    SetLength(FCells, LCount);
    SetLength(FSpans, LCount);
    for I := 0 to LCount - 1 do
    begin
      LCellObj := TJSObject(LCellsArr[I]);
      FCells[I].CellIndex := Trunc(JNum(LCellObj, 'cell', I));
      FCells[I].StartSec := JNum(LCellObj, 'start_sec', I * 0.25);
      FCells[I].DurSec := Max(0.02, JNum(LCellObj, 'dur_sec', 0.25));
      FSpans[I].StartSec := FCells[I].StartSec;
      FSpans[I].DurSec := FCells[I].DurSec;

      if isArray(LCellObj['notes']) then
      begin
        LNotesArr := TJSArray(LCellObj['notes']);
        SetLength(FCells[I].Notes, LNotesArr.length);
        for J := 0 to LNotesArr.length - 1 do
        begin
          LNoteObj := TJSObject(LNotesArr[J]);
          FCells[I].Notes[J].Role := Trunc(JNum(LNoteObj, 'role', 0));
          FCells[I].Notes[J].Midi := Trunc(JNum(LNoteObj, 'midi', 60));
          FCells[I].Notes[J].Vel := Trunc(JNum(LNoteObj, 'vel', 88));
          FCells[I].Notes[J].Attack := JBool(LNoteObj, 'attack', True);
        end;
      end;

      if isArray(LCellObj['drums']) then
      begin
        LDrumsArr := TJSArray(LCellObj['drums']);
        SetLength(FCells[I].Drums, LDrumsArr.length);
        for J := 0 to LDrumsArr.length - 1 do
        begin
          LDrumObj := TJSObject(LDrumsArr[J]);
          FCells[I].Drums[J].Drum := Trunc(JNum(LDrumObj, 'drum', 0));
          FCells[I].Drums[J].Vel := Trunc(JNum(LDrumObj, 'vel', 96));
        end;
      end;
    end;
    if LCount > 0 then
    begin
      LEndSec := FCells[LCount - 1].StartSec + FCells[LCount - 1].DurSec;
      if LEndSec > FDurationSec then FDurationSec := LEndSec;
      if FTotalCells < LCount then FTotalCells := LCount;
    end;
  end;

  if (AXRay <> nil) and isObject(AXRay['production_graph']) and
     JBool(TJSObject(AXRay['production_graph']), 'enabled', False) then
  begin
    LProdObj := TJSObject(AXRay['production_graph']);
    if JNum(LProdObj, 'base_bpm', 0) > 0 then
      FBaseBpm := Trunc(JNum(LProdObj, 'base_bpm', FBaseBpm));
    FArchetypeId := JStr(LProdObj, 'archetype_id', '');
    FArchetypeLabel := JStr(LProdObj, 'archetype_label', '');
    FArchetypeCount := Trunc(JNum(LProdObj, 'archetype_count', 0));
    FSectionSummary := JStr(LProdObj, 'section_summary', '');
    if isArray(LProdObj['bars']) then
    begin
      LBarsArr := TJSArray(LProdObj['bars']);
      SetLength(FBars, LBarsArr.length);
      for I := 0 to LBarsArr.length - 1 do
      begin
        LBarObj := TJSObject(LBarsArr[I]);
        FBars[I].BarIndex := Trunc(JNum(LBarObj, 'bar', I));
        FBars[I].Section := JStr(LBarObj, 'section', '');
        FBars[I].SectionBlock := Trunc(JNum(LBarObj, 'section_block', I div 4));
        FBars[I].SidechainPumpPct := Trunc(JNum(LBarObj, 'sidechain_pump', 0));
        FBars[I].Arc := JStr(LBarObj, 'arc', 'arc_pulse');
        FBars[I].Texture := JStr(LBarObj, 'texture', 'tex_warm_pocket');
        FBars[I].Feel := JStr(LBarObj, 'feel', 'feel_steady');
        FBars[I].FxSpace := JStr(LBarObj, 'fx', '');
        FBars[I].DrumPhrase := JStr(LBarObj, 'drum_phrase', '');
        FBars[I].GroovePattern := JStr(LBarObj, 'groove_pattern', '');
        FBars[I].VoicingRole := JStr(LBarObj, 'voicing_role', '');
        FBars[I].BloomPct := NormalizeFxSendPct(JNum(LBarObj, 'bloom_send', 0));
        FBars[I].EchoPct := NormalizeFxSendPct(JNum(LBarObj, 'echo_send', 0));
        FBars[I].ChorusPct := NormalizeFxSendPct(JNum(LBarObj, 'chorus_send', 0));
        FBars[I].HallPct := NormalizeFxSendPct(JNum(LBarObj, 'drum_hall_send', 0));
        FBars[I].BarBpm := Trunc(JNum(LBarObj, 'bar_bpm', FBaseBpm));
        FBars[I].DynPct := Trunc(JNum(LBarObj, 'dyn_pct', 100));
        FBars[I].Pinned := JBool(LBarObj, 'pinned', False);
      end;
      // Group contiguous Layer 1 Macro Section bars into 4-bar/multi-bar section arches
      for I := 0 to High(FBars) do
      begin
        if FBars[I].Section = '' then Continue;
        FHasLayer1 := True;
        if (Length(FSections) > 0) and
           (FSections[High(FSections)].Token = FBars[I].Section) and
           (FSections[High(FSections)].EndBar = FBars[I].BarIndex - 1) then
        begin
          FSections[High(FSections)].EndBar := FBars[I].BarIndex;
        end
        else
        begin
          J := Length(FSections);
          SetLength(FSections, J + 1);
          FSections[J].SectionIndex := J;
          FSections[J].StartBar := FBars[I].BarIndex;
          FSections[J].EndBar := FBars[I].BarIndex;
          FSections[J].Token := FBars[I].Section;
          FSections[J].LabelText := FormatSectionShortLabel(FBars[I].Section);
        end;
      end;
      FHasGraph2 := Length(FBars) > 0;
    end;
  end;

  if (AXRay <> nil) and isObject(AXRay['phrase_graph']) and
     JBool(TJSObject(AXRay['phrase_graph']), 'enabled', False) then
  begin
    LPhrGraph := TJSObject(AXRay['phrase_graph']);
    if isArray(LPhrGraph['phrases']) then
    begin
      LPhrArr := TJSArray(LPhrGraph['phrases']);
      SetLength(FPhrases, LPhrArr.length);
      for I := 0 to LPhrArr.length - 1 do
      begin
        LPhrObj := TJSObject(LPhrArr[I]);
        FPhrases[I].PhraseIndex := Trunc(JNum(LPhrObj, 'phrase', I));
        FPhrases[I].StartBar := Trunc(JNum(LPhrObj, 'start_bar', I * 2));
        FPhrases[I].EndBar := Trunc(JNum(LPhrObj, 'end_bar', I * 2 + 1));
        FPhrases[I].Role := JStr(LPhrObj, 'role', 'phr_motif_a');
        FPhrases[I].Density := JStr(LPhrObj, 'density', 'cd_lyrical_hook');
        FPhrases[I].BreathPct := Trunc(JNum(LPhrObj, 'breath_pct', 30));
        FPhrases[I].Pinned := JBool(LPhrObj, 'pinned', False);
        FPhrases[I].VocalActive := JBool(LPhrObj, 'vocal_active', False);
        FPhrases[I].VocalBreath := JBool(LPhrObj, 'vocal_breath', False);
        FPhrases[I].VocalSectionRole := JStr(LPhrObj, 'vocal_section_role', '');
      end;
      FHasGraph3 := Length(FPhrases) > 0;
    end;
  end;

  SyncPins(AXRay, AArcPins, ATexPins, AFeelPins, AFxPins, APhrasePins,
    ADrumPins, AGroovePins, AVoicPins);

  FPlayTimeSec := 0.0;
  FPlayCell := 0;
  FPlayFrac := 0.0;
  FCam.CenterCell := Min(12.0, Max(4.0, Length(FCells) * 0.25));
  FCam.TargetCell := FCam.CenterCell;
  FDirty := True;
  EmitHud(True);
end;

procedure TStudioVoxelLattice3D.SyncPins(const AXRay, AArcPins, ATexPins,
  AFeelPins, AFxPins, APhrasePins: TJSObject; const ADrumPins: TJSObject;
  const AGroovePins: TJSObject; const AVoicPins: TJSObject);
var
  I: Integer;
  LKey, LArc, LTex, LFeel, LFx, LDrum, LGroove, LVoic, LRole: String;
  LProdObj, LBarObj, LPhrGraph, LPhrObj: TJSObject;
  LBarsArr, LPhrArr: TJSArray;
begin
  LProdObj := nil;
  LBarsArr := nil;
  if (AXRay <> nil) and isObject(AXRay['production_graph']) then
  begin
    LProdObj := TJSObject(AXRay['production_graph']);
    if isArray(LProdObj['bars']) then LBarsArr := TJSArray(LProdObj['bars']);
  end;

  for I := 0 to High(FBars) do
  begin
    LKey := IntToStr(I);
    LBarObj := nil;
    if (LBarsArr <> nil) and (I < LBarsArr.length) then LBarObj := TJSObject(LBarsArr[I]);
    LArc := JStr(AArcPins, LKey, '');
    LTex := JStr(ATexPins, LKey, '');
    LFeel := JStr(AFeelPins, LKey, '');
    LFx := JStr(AFxPins, LKey, '');
    LDrum := JStr(ADrumPins, LKey, '');
    LGroove := JStr(AGroovePins, LKey, '');
    LVoic := JStr(AVoicPins, LKey, '');
    FBars[I].Arc := IfThen(LArc <> '', LArc, JStr(LBarObj, 'arc', FBars[I].Arc));
    FBars[I].Texture := IfThen(LTex <> '', LTex, JStr(LBarObj, 'texture', FBars[I].Texture));
    FBars[I].Feel := IfThen(LFeel <> '', LFeel, JStr(LBarObj, 'feel', FBars[I].Feel));
    if LFx <> '' then
      FBars[I].FxSpace := LFx
    else if LBarObj <> nil then
      FBars[I].FxSpace := JStr(LBarObj, 'fx', '')
    else
      FBars[I].FxSpace := '';
    FBars[I].DrumPhrase := IfThen(LDrum <> '', LDrum, JStr(LBarObj, 'drum_phrase', FBars[I].DrumPhrase));
    FBars[I].GroovePattern := IfThen(LGroove <> '', LGroove, JStr(LBarObj, 'groove_pattern', FBars[I].GroovePattern));
    FBars[I].VoicingRole := IfThen(LVoic <> '', LVoic, JStr(LBarObj, 'voicing_role', FBars[I].VoicingRole));
    FBars[I].Pinned := (LArc <> '') or (LTex <> '') or (LFeel <> '') or (LFx <> '') or
      (LDrum <> '') or (LGroove <> '') or (LVoic <> '') or JBool(LBarObj, 'pinned', False);
  end;

  LPhrGraph := nil;
  LPhrArr := nil;
  if (AXRay <> nil) and isObject(AXRay['phrase_graph']) then
  begin
    LPhrGraph := TJSObject(AXRay['phrase_graph']);
    if isArray(LPhrGraph['phrases']) then LPhrArr := TJSArray(LPhrGraph['phrases']);
  end;

  for I := 0 to High(FPhrases) do
  begin
    LKey := IntToStr(I);
    LPhrObj := nil;
    if (LPhrArr <> nil) and (I < LPhrArr.length) then LPhrObj := TJSObject(LPhrArr[I]);
    LRole := JStr(APhrasePins, LKey, '');
    FPhrases[I].Role := IfThen(LRole <> '', LRole, JStr(LPhrObj, 'role', FPhrases[I].Role));
    FPhrases[I].Pinned := (LRole <> '') or JBool(LPhrObj, 'pinned', False);
  end;

  FDirty := True;
  EmitHud(True);
end;

procedure TStudioVoxelLattice3D.UpdatePlayback(const ATimeSec: Double;
  const APlaying: Boolean);
var
  LLook: TVoxelCellLookup;
begin
  FPlayTimeSec := Max(0.0, ATimeSec);
  FPlaying := APlaying;
  if Length(FSpans) > 0 then
  begin
    LLook := FindVoxelCellAtTime(FSpans, FPlayTimeSec);
    if (LLook.CellIndex <> FPlayCell) or (Abs(LLook.CellFrac - FPlayFrac) > 0.008) then
    begin
      FPlayCell := LLook.CellIndex;
      FPlayFrac := LLook.CellFrac;
      FDirty := True;
    end;
    if FCam.FollowPlayhead and APlaying then
    begin
      FCam.TargetCell := FPlayCell + FPlayFrac + 2.5;
      FDirty := True;
    end;
  end;
  EmitHud(False);
end;

procedure TStudioVoxelLattice3D.Tick(const ADtSec: Double);
var
  LEase, LMaxCells: Double;
begin
  if FCanvas = nil then Exit;
  LMaxCells := Max(16.0, Double(Max(Length(FCells), Length(FBars) * 8)));
  LEase := Min(1.0, Max(0.05, ADtSec * 9.5));

  if Abs(FCam.TargetCell - FCam.CenterCell) > 0.01 then
  begin
    FCam.CenterCell := FCam.CenterCell + (FCam.TargetCell - FCam.CenterCell) * LEase;
    FDirty := True;
  end
  else
    FCam.CenterCell := FCam.TargetCell;

  if Abs(FCam.TargetExplode01 - FCam.Explode01) > 0.005 then
  begin
    FCam.Explode01 := FCam.Explode01 + (FCam.TargetExplode01 - FCam.Explode01) * LEase;
    FDirty := True;
  end
  else
    FCam.Explode01 := FCam.TargetExplode01;

  ClampVoxelCamera(FCam, LMaxCells);

  if FDirty or FPlaying then
  begin
    Render;
    FDirty := False;
  end;
end;

procedure TStudioVoxelLattice3D.EnsureCanvasSize(out ACssW, ACssH, ADpr: Double);
var
  LRect: TJSDOMRect;
  LPixW, LPixH: Integer;
begin
  ACssW := 360.0;
  ACssH := 420.0;
  ADpr := 1.0;
  if FCanvas = nil then Exit;
  LRect := FCanvas.getBoundingClientRect;
  if LRect.width > 40 then ACssW := LRect.width;
  if LRect.height > 40 then ACssH := LRect.height;
  ADpr := Max(1.0, Min(2.0, window.devicePixelRatio));
  LPixW := Round(ACssW * ADpr);
  LPixH := Round(ACssH * ADpr);
  if (FCanvas.width <> LPixW) or (FCanvas.height <> LPixH) then
  begin
    FCanvas.width := LPixW;
    FCanvas.height := LPixH;
    FLastCssW := Round(ACssW);
    FLastCssH := Round(ACssH);
  end;
end;

procedure TStudioVoxelLattice3D.PushHit(const ASel: TVoxelSelection;
  const AQuads: array of TVoxelQuad2D; const AQuadCount: Integer);
var
  N, I: Integer;
begin
  N := Length(FHitList);
  SetLength(FHitList, N + 1);
  FHitList[N].Sel := ASel;
  FHitList[N].QuadCount := Min(3, AQuadCount);
  for I := 0 to FHitList[N].QuadCount - 1 do
    FHitList[N].Quads[I] := AQuads[I];
end;

procedure TStudioVoxelLattice3D.DrawPrism(const ACtx: TJSCanvasRenderingContext2D;
  const AItem: TVoxelDrawItem; const AOriginX, AOriginY, ABaseScale: Double;
  const AFaces: TVoxelVisibleFaces; const ARecordHit: Boolean);
var
  // 8 corners: B=bottom(z0), T=top(z1); 00=(x0,y0), 10=(x1,y0), 11=(x1,y1), 01=(x0,y1)
  B00, B10, B11, B01, T00, T10, T11, T01: TVoxelProjected;
  LQuads: array[0..2] of TVoxelQuad2D;
  LQuadCount: Integer;
  LSel: TVoxelSelection;

  procedure FillQuad(const P0, P1, P2, P3: TVoxelProjected;
    const AFill, AStroke: String; const ALineW: Double);
  begin
    ACtx.beginPath;
    ACtx.moveTo(P0.X, P0.Y);
    ACtx.lineTo(P1.X, P1.Y);
    ACtx.lineTo(P2.X, P2.Y);
    ACtx.lineTo(P3.X, P3.Y);
    ACtx.closePath;
    ACtx.fillStyle := AFill;
    ACtx.fill;
    if AStroke <> '' then
    begin
      ACtx.strokeStyle := AStroke;
      ACtx.lineWidth := ALineW;
      ACtx.stroke;
    end;
    if ARecordHit and (LQuadCount < 3) then
    begin
      LQuads[LQuadCount][0].X := P0.X; LQuads[LQuadCount][0].Y := P0.Y;
      LQuads[LQuadCount][1].X := P1.X; LQuads[LQuadCount][1].Y := P1.Y;
      LQuads[LQuadCount][2].X := P2.X; LQuads[LQuadCount][2].Y := P2.Y;
      LQuads[LQuadCount][3].X := P3.X; LQuads[LQuadCount][3].Y := P3.Y;
      Inc(LQuadCount);
    end;
  end;

begin
  B00 := ProjectVoxelPoint(AItem.X0, AItem.Y0, AItem.Z0, FCam, AOriginX, AOriginY, ABaseScale);
  B10 := ProjectVoxelPoint(AItem.X1, AItem.Y0, AItem.Z0, FCam, AOriginX, AOriginY, ABaseScale);
  B11 := ProjectVoxelPoint(AItem.X1, AItem.Y1, AItem.Z0, FCam, AOriginX, AOriginY, ABaseScale);
  B01 := ProjectVoxelPoint(AItem.X0, AItem.Y1, AItem.Z0, FCam, AOriginX, AOriginY, ABaseScale);

  T00 := ProjectVoxelPoint(AItem.X0, AItem.Y0, AItem.Z1, FCam, AOriginX, AOriginY, ABaseScale);
  T10 := ProjectVoxelPoint(AItem.X1, AItem.Y0, AItem.Z1, FCam, AOriginX, AOriginY, ABaseScale);
  T11 := ProjectVoxelPoint(AItem.X1, AItem.Y1, AItem.Z1, FCam, AOriginX, AOriginY, ABaseScale);
  T01 := ProjectVoxelPoint(AItem.X0, AItem.Y1, AItem.Z1, FCam, AOriginX, AOriginY, ABaseScale);

  LQuadCount := 0;
  ACtx.save;
  if AItem.Alpha < 0.99 then ACtx.globalAlpha := AItem.Alpha;

  // Draw the two visible side faces first, then the top face
  if AFaces.ShowPosY then
    FillQuad(T01, T11, B11, B01, AItem.Colors.Left, AItem.Colors.Stroke, IfThen(AItem.IsActive, 1.4, 0.85))
  else
    FillQuad(T00, T10, B10, B00, AItem.Colors.Left, AItem.Colors.Stroke, IfThen(AItem.IsActive, 1.4, 0.85));

  if AFaces.ShowPosX then
    FillQuad(T10, T11, B11, B10, AItem.Colors.Right, AItem.Colors.Stroke, IfThen(AItem.IsActive, 1.4, 0.85))
  else
    FillQuad(T00, T01, B01, B00, AItem.Colors.Right, AItem.Colors.Stroke, IfThen(AItem.IsActive, 1.4, 0.85));

  // Top face
  FillQuad(T00, T10, T11, T01, AItem.Colors.Top,
    IfThen(AItem.IsPinned, '#22d3ee', AItem.Colors.Stroke),
    IfThen(AItem.IsPinned or AItem.IsActive, 1.6, 0.9));

  // Extra cyan glow collar for pinned bars/phrases or selected voxel
  if AItem.IsPinned then
  begin
    ACtx.strokeStyle := '#22d3ee';
    ACtx.lineWidth := 2.0;
    ACtx.beginPath;
    ACtx.moveTo(T00.X, T00.Y);
    ACtx.lineTo(T10.X, T10.Y);
    ACtx.lineTo(T11.X, T11.Y);
    ACtx.lineTo(T01.X, T01.Y);
    ACtx.closePath;
    ACtx.stroke;
  end;

  if AItem.LabelText <> '' then
  begin
    ACtx.font := 'bold 10px ui-monospace, Consolas, monospace';
    ACtx.textAlign := 'center';
    ACtx.textBaseline := 'middle';
    ACtx.fillStyle := 'rgba(2,6,23,0.72)';
    ACtx.fillText(AItem.LabelText, (T00.X + T11.X) * 0.5 + 1, (T00.Y + T11.Y) * 0.5 + 1);
    ACtx.fillStyle := IfThen(AItem.IsPinned, '#67e8f9', '#f1f5f9');
    ACtx.fillText(AItem.LabelText, (T00.X + T11.X) * 0.5, (T00.Y + T11.Y) * 0.5);
  end;

  ACtx.restore;

  if ARecordHit and (AItem.Sel.Kind <> vkNone) then
  begin
    LSel := AItem.Sel;
    LSel.ScreenX := (T00.X + T11.X) * 0.5;
    LSel.ScreenY := (T00.Y + T11.Y) * 0.5;
    PushHit(LSel, LQuads, LQuadCount);
  end;
end;

procedure TStudioVoxelLattice3D.DrawBackground(const ACtx: TJSCanvasRenderingContext2D;
  const AW, AH: Double);
var
  LGrad: TJSCanvasGradient;
begin
  LGrad := ACtx.createRadialGradient(AW * 0.5, AH * 0.44, 16, AW * 0.5, AH * 0.5, Max(AW, AH) * 0.72);
  LGrad.addColorStop(0.0, '#111b2e');
  LGrad.addColorStop(0.60, '#0a101d');
  LGrad.addColorStop(1.0, '#060911');
  ACtx.fillStyle := LGrad;
  ACtx.fillRect(0, 0, AW, AH);
end;

procedure TStudioVoxelLattice3D.DrawPlayheadCurtain(const ACtx: TJSCanvasRenderingContext2D;
  const AOriginX, AOriginY, ABaseScale: Double; const AMaxZ: Double);
var
  LX: Double;
  P0, P1, P2, P3: TVoxelProjected;
begin
  if (Length(FCells) = 0) and (Length(FBars) = 0) then Exit;
  LX := FPlayCell + FPlayFrac;
  P0 := ProjectVoxelPoint(LX, -0.55, 0.0, FCam, AOriginX, AOriginY, ABaseScale);
  P1 := ProjectVoxelPoint(LX, 5.55, 0.0, FCam, AOriginX, AOriginY, ABaseScale);
  P2 := ProjectVoxelPoint(LX, 5.55, AMaxZ, FCam, AOriginX, AOriginY, ABaseScale);
  P3 := ProjectVoxelPoint(LX, -0.55, AMaxZ, FCam, AOriginX, AOriginY, ABaseScale);

  ACtx.save;
  ACtx.beginPath;
  ACtx.moveTo(P0.X, P0.Y);
  ACtx.lineTo(P1.X, P1.Y);
  ACtx.lineTo(P2.X, P2.Y);
  ACtx.lineTo(P3.X, P3.Y);
  ACtx.closePath;
  ACtx.fillStyle := IfThen(FPlaying, 'rgba(34,211,238,0.14)', 'rgba(34,211,238,0.08)');
  ACtx.fill;

  // Bright floor intersection laser beam
  ACtx.strokeStyle := '#22d3ee';
  ACtx.lineWidth := IfThen(FPlaying, 2.4, 1.8);
  ACtx.beginPath;
  ACtx.moveTo(P0.X, P0.Y);
  ACtx.lineTo(P1.X, P1.Y);
  ACtx.stroke();

  // Top laser edge
  ACtx.strokeStyle := 'rgba(103,232,249,0.55)';
  ACtx.lineWidth := 1.0;
  ACtx.beginPath;
  ACtx.moveTo(P3.X, P3.Y);
  ACtx.lineTo(P2.X, P2.Y);
  ACtx.stroke();
  ACtx.restore;
end;

procedure TStudioVoxelLattice3D.DrawCouplingBeams(const ACtx: TJSCanvasRenderingContext2D;
  const AOriginX, AOriginY, ABaseScale: Double;
  const AG1BaseZ, AG3BaseZ: Double);
var
  LCell: TVoxelCellData;
  I: Integer;
  LY, LZTop: Double;
  PBot, PMid, PTop: TVoxelProjected;
begin
  if (FPlayCell < 0) or (FPlayCell > High(FCells)) then Exit;
  LCell := FCells[FPlayCell];
  ACtx.save;
  ACtx.setLineDash([3, 3]);
  for I := 0 to High(LCell.Notes) do
  begin
    LY := LCell.Notes[I].Role;
    LZTop := AG1BaseZ + 0.45 + (Max(0, Min(48, LCell.Notes[I].Midi - 36)) / 48.0) * 2.45;
    PBot := ProjectVoxelPoint(FPlayCell + 0.5, LY, 0.42, FCam, AOriginX, AOriginY, ABaseScale);
    PMid := ProjectVoxelPoint(FPlayCell + 0.5, LY, LZTop, FCam, AOriginX, AOriginY, ABaseScale);
    ACtx.strokeStyle := 'rgba(34,211,238,0.45)';
    ACtx.lineWidth := 1.2;
    if FCam.ShowGraph2 then
    begin
      ACtx.beginPath;
      ACtx.moveTo(PBot.X, PBot.Y);
      ACtx.lineTo(PMid.X, PMid.Y);
      ACtx.stroke();
    end;
    if FCam.ShowGraph3 and FHasGraph3 and (LCell.Notes[I].Role >= 1) then
    begin
      PTop := ProjectVoxelPoint(FPlayCell + 0.5, LY, AG3BaseZ, FCam, AOriginX, AOriginY, ABaseScale);
      ACtx.strokeStyle := 'rgba(52,211,153,0.52)';
      ACtx.beginPath;
      ACtx.moveTo(PMid.X, PMid.Y);
      ACtx.lineTo(PTop.X, PTop.Y);
      ACtx.stroke();
    end;
  end;
  ACtx.restore;
end;

function FormatBpmDeltaText(const ABarBpm, ABaseBpm: Integer): String;
var
  LDelta: Integer;
begin
  LDelta := ABarBpm - ABaseBpm;
  if LDelta > 0 then
    Result := ' (+' + IntToStr(LDelta) + ')'
  else if LDelta < 0 then
    Result := ' (' + IntToStr(LDelta) + ')'
  else
    Result := '';
end;

procedure TStudioVoxelLattice3D.DrawGraph2FxRibbons(const ACtx: TJSCanvasRenderingContext2D;
  const AOriginX, AOriginY, ABaseScale: Double;
  const AMinBar, AMaxBar, AActiveBar: Integer);
var
  I, LMaxSend: Integer;
  LBar: TVoxelBarData;
  LX0, LX1, LIntensity01, LHaze, LEdgePx, LMidX, LMidY: Double;
  LFxCol, LFxShort: String;
  LIsSel, LIsActive: Boolean;
  P00, P10, P11, P01, V00, V10, V11, V01: TVoxelProjected;
  LGrad: TJSCanvasGradient;
begin
  if (AMinBar > AMaxBar) or (AMinBar < 0) or (AMaxBar > High(FBars)) then Exit;

  ACtx.save;
  ACtx.lineCap := 'round';
  ACtx.lineJoin := 'round';
  for I := AMinBar to AMaxBar do
  begin
    LBar := FBars[I];
    if LBar.FxSpace = '' then Continue;
    LFxCol := FxAccentColor(LBar.FxSpace);
    if LFxCol = '' then Continue;

    LX0 := I * 8.0 + 0.16;
    LX1 := (I + 1) * 8.0 - 0.16;
    LIsSel := (FSelected.Kind = vkProdBar) and (FSelected.Index = I);
    LIsActive := (I = AActiveBar) or LIsSel;
    LMaxSend := Max(Max(LBar.BloomPct, LBar.EchoPct), Max(LBar.ChorusPct, LBar.HallPct));
    LIntensity01 := 0.35 + (LMaxSend / 100.0) * 0.65;

    // 1. Translucent top-front FX atmosphere ribbon across Stratum 0 slab lip
    P00 := ProjectVoxelPoint(LX0, 4.86, 0.425, FCam, AOriginX, AOriginY, ABaseScale);
    P10 := ProjectVoxelPoint(LX1, 4.86, 0.425, FCam, AOriginX, AOriginY, ABaseScale);
    P11 := ProjectVoxelPoint(LX1, 5.40, 0.425, FCam, AOriginX, AOriginY, ABaseScale);
    P01 := ProjectVoxelPoint(LX0, 5.40, 0.425, FCam, AOriginX, AOriginY, ABaseScale);

    ACtx.beginPath;
    ACtx.moveTo(P00.X, P00.Y);
    ACtx.lineTo(P10.X, P10.Y);
    ACtx.lineTo(P11.X, P11.Y);
    ACtx.lineTo(P01.X, P01.Y);
    ACtx.closePath;
    ACtx.globalAlpha := IfThen(LIsActive, 0.34 + 0.22 * LIntensity01, 0.16 + 0.18 * LIntensity01);
    if LBar.FxSpace = 'fx_cavern_wash' then
    begin
      LGrad := ACtx.createLinearGradient(P01.X, P01.Y, P11.X, P11.Y);
      LGrad.addColorStop(0.0, '#6366f1');
      LGrad.addColorStop(1.0, '#2dd4bf');
      ACtx.fillStyle := LGrad;
    end
    else
      ACtx.fillStyle := LFxCol;
    ACtx.fill();

    // 2. Subtle atmospheric shimmer veil rising on back slab rim for lush FX spaces
    if (LBar.FxSpace <> 'fx_dry_intimate') and (LMaxSend >= 20) then
    begin
      LHaze := 0.16 + (LMaxSend / 100.0) * 0.36;
      V00 := ProjectVoxelPoint(LX0, -0.40, 0.425, FCam, AOriginX, AOriginY, ABaseScale);
      V10 := ProjectVoxelPoint(LX1, -0.40, 0.425, FCam, AOriginX, AOriginY, ABaseScale);
      V11 := ProjectVoxelPoint(LX1, -0.40, 0.425 + LHaze, FCam, AOriginX, AOriginY, ABaseScale);
      V01 := ProjectVoxelPoint(LX0, -0.40, 0.425 + LHaze, FCam, AOriginX, AOriginY, ABaseScale);
      LGrad := ACtx.createLinearGradient(
        (V00.X + V10.X) * 0.5, (V00.Y + V10.Y) * 0.5,
        (V01.X + V11.X) * 0.5, (V01.Y + V11.Y) * 0.5);
      LGrad.addColorStop(0.0, IfThen(LBar.FxSpace = 'fx_cavern_wash', '#6366f1', LFxCol));
      LGrad.addColorStop(1.0, 'rgba(6, 9, 17, 0.0)');
      ACtx.beginPath;
      ACtx.moveTo(V00.X, V00.Y);
      ACtx.lineTo(V10.X, V10.Y);
      ACtx.lineTo(V11.X, V11.Y);
      ACtx.lineTo(V01.X, V01.Y);
      ACtx.closePath;
      ACtx.globalAlpha := IfThen(LIsActive, 0.24 * LIntensity01, 0.14 * LIntensity01);
      ACtx.fillStyle := LGrad;
      ACtx.fill();
    end;

    // 3. Glowing front-edge FX ribbon lip
    ACtx.globalAlpha := IfThen(LIsActive, 0.42, 0.24);
    ACtx.strokeStyle := LFxCol;
    ACtx.lineWidth := IfThen(LIsActive, 5.2, 3.6);
    ACtx.beginPath;
    ACtx.moveTo(P01.X, P01.Y);
    ACtx.lineTo(P11.X, P11.Y);
    ACtx.stroke();

    ACtx.globalAlpha := IfThen(LIsActive, 0.96, 0.78);
    ACtx.strokeStyle := IfThen(LIsActive, '#ecfeff', LFxCol);
    ACtx.lineWidth := IfThen(LIsActive, 2.2, 1.5);
    ACtx.beginPath;
    ACtx.moveTo(P01.X, P01.Y);
    ACtx.lineTo(P11.X, P11.Y);
    ACtx.stroke();

    // 4. Compact FX label tucked onto the ribbon when zoomed in comfortably
    LEdgePx := Hypot(P11.X - P01.X, P11.Y - P01.Y);
    if LEdgePx >= 58.0 then
    begin
      LFxShort := StringReplace(LBar.FxSpace, 'fx_', '', []);
      LMidX := (P00.X + P10.X + P11.X + P01.X) * 0.25;
      LMidY := (P00.Y + P10.Y + P11.Y + P01.Y) * 0.25;
      ACtx.font := 'bold 8.5px ui-monospace, Consolas, monospace';
      ACtx.textAlign := 'center';
      ACtx.textBaseline := 'middle';
      ACtx.globalAlpha := IfThen(LIsActive, 0.94, 0.76);
      ACtx.fillStyle := 'rgba(2, 6, 23, 0.82)';
      ACtx.fillText(LFxShort, LMidX + 0.8, LMidY + 0.8);
      ACtx.fillStyle := IfThen(LIsActive, '#ecfeff', LFxCol);
      ACtx.fillText(LFxShort, LMidX, LMidY);
    end;
  end;
  ACtx.restore;
end;

procedure TStudioVoxelLattice3D.DrawGraph2PacingCues(const ACtx: TJSCanvasRenderingContext2D;
  const AOriginX, AOriginY, ABaseScale: Double;
  const AMinBar, AMaxBar, AActiveBar: Integer);
const
  CRailY = 5.46;
  CRailBaseZ = 0.62;
var
  I, LBoxCount: Integer;
  LBar: TVoxelBarData;
  LX0, LX1, LZ0, LZ1, LPrevEndZ, LTopZ, LSize: Double;
  LFeelCol: String;
  LIsSel, LIsActive, LShift: Boolean;
  PH0, PH1, PB0, PB1, PT0, PT1, LPrevEndP, LPrevBotP, PBot, PTop: TVoxelProjected;
  LBoxX0, LBoxY0, LBoxX1, LBoxY1: array of Double;

  function BarRailZ(const ABar: TVoxelBarData; const AIsEnd: Boolean): Double;
  var
    LDelta: Integer;
  begin
    LDelta := ABar.BarBpm - FBaseBpm;
    Result := CRailBaseZ + Max(-0.50, Min(0.72, LDelta * 0.075));
    if ABar.Feel = 'feel_ritard' then
    begin
      if AIsEnd then
        Result := Max(0.10, Result - 0.10)
      else
        Result := Min(1.34, Result + 0.08);
    end;
  end;

  procedure TracePillPath(const AX, AY, AW, AH, AR: Double);
  var
    LR: Double;
  begin
    LR := Min(AR, Min(AW * 0.5, AH * 0.5));
    ACtx.beginPath;
    ACtx.moveTo(AX + LR, AY);
    ACtx.lineTo(AX + AW - LR, AY);
    ACtx.quadraticCurveTo(AX + AW, AY, AX + AW, AY + LR);
    ACtx.lineTo(AX + AW, AY + AH - LR);
    ACtx.quadraticCurveTo(AX + AW, AY + AH, AX + AW - LR, AY + AH);
    ACtx.lineTo(AX + LR, AY + AH);
    ACtx.quadraticCurveTo(AX, AY + AH, AX, AY + AH - LR);
    ACtx.lineTo(AX, AY + LR);
    ACtx.quadraticCurveTo(AX, AY, AX + LR, AY);
    ACtx.closePath;
  end;

  procedure TryDrawBarTag(const ABarIdx: Integer; const AForceActive: Boolean);
  var
    LB: TVoxelBarData;
    LFeelName, LCol, LText: String;
    LAnchorP, LTagP: TVoxelProjected;
    LTW, LPillW, LPillH, LPadX, LDotSpace, LRx, LRy: Double;
    J: Integer;
    LOverlap: Boolean;
  begin
    if (ABarIdx < AMinBar) or (ABarIdx > AMaxBar) then Exit;
    LB := FBars[ABarIdx];
    LFeelName := StringReplace(LB.Feel, 'feel_', '', []);
    LCol := FeelAccentColor(LB.Feel);
    LText := 'B' + IntToStr(LB.BarIndex + 1) + ' · ' + IntToStr(LB.BarBpm) +
      FormatBpmDeltaText(LB.BarBpm, FBaseBpm) + ' ' + LFeelName;

    ACtx.font := 'bold 9.5px ui-monospace, Consolas, monospace';
    LTW := ACtx.measureText(LText).width;
    LPadX := 6.0;
    LDotSpace := 9.0;
    LPillW := LTW + LPadX * 2.0 + LDotSpace;
    LPillH := 17.0;

    LAnchorP := ProjectVoxelPoint(ABarIdx * 8.0 + 4.0, CRailY, 0.02,
      FCam, AOriginX, AOriginY, ABaseScale);
    LTagP := ProjectVoxelPoint(ABarIdx * 8.0 + 4.0, 6.35, 0.02,
      FCam, AOriginX, AOriginY, ABaseScale);
    if LTagP.Y < LAnchorP.Y + 15.0 then
      LTagP.Y := LAnchorP.Y + 15.0;
    LRx := LTagP.X - LPillW * 0.5;
    LRy := LTagP.Y - LPillH * 0.5;

    LOverlap := False;
    for J := 0 to LBoxCount - 1 do
    begin
      if (LRx - 3.0 < LBoxX1[J]) and (LRx + LPillW + 3.0 > LBoxX0[J]) and
         (LRy - 2.0 < LBoxY1[J]) and (LRy + LPillH + 2.0 > LBoxY0[J]) then
      begin
        LOverlap := True;
        Break;
      end;
    end;
    if LOverlap then Exit;

    if LBoxCount >= Length(LBoxX0) then
    begin
      SetLength(LBoxX0, Max(16, Length(LBoxX0) * 2));
      SetLength(LBoxY0, Length(LBoxX0));
      SetLength(LBoxX1, Length(LBoxX0));
      SetLength(LBoxY1, Length(LBoxX0));
    end;
    LBoxX0[LBoxCount] := LRx;
    LBoxY0[LBoxCount] := LRy;
    LBoxX1[LBoxCount] := LRx + LPillW;
    LBoxY1[LBoxCount] := LRy + LPillH;
    Inc(LBoxCount);

    ACtx.save;
    // Subtle anchor tick from front edge to pill
    ACtx.strokeStyle := LCol;
    ACtx.globalAlpha := IfThen(AForceActive, 0.72, 0.38);
    ACtx.lineWidth := 1.0;
    ACtx.beginPath;
    ACtx.moveTo(LAnchorP.X, LAnchorP.Y);
    ACtx.lineTo(LTagP.X, LRy);
    ACtx.stroke();

    // Subtle dark pill backing for crisp legibility on mobile at any zoom
    ACtx.globalAlpha := 1.0;
    TracePillPath(LRx, LRy, LPillW, LPillH, 8.5);
    ACtx.fillStyle := IfThen(AForceActive, 'rgba(8, 22, 38, 0.94)', 'rgba(6, 10, 20, 0.86)');
    ACtx.fill();
    ACtx.strokeStyle := IfThen(AForceActive, '#67e8f9', LCol);
    ACtx.globalAlpha := IfThen(AForceActive, 1.0, 0.72);
    ACtx.lineWidth := IfThen(AForceActive, 1.4, 0.95);
    ACtx.stroke();

    // Feel-colored indicator dot inside pill
    ACtx.globalAlpha := 1.0;
    ACtx.beginPath;
    ACtx.arc(LRx + LPadX + 2.5, LTagP.Y, 2.6, 0.0, Pi * 2.0);
    ACtx.fillStyle := LCol;
    ACtx.fill();

    // Crisp un-truncated pacing label
    ACtx.textAlign := 'left';
    ACtx.textBaseline := 'middle';
    if AForceActive then
      ACtx.fillStyle := '#ecfeff'
    else if LB.Feel = 'feel_steady' then
      ACtx.fillStyle := '#cbd5e1'
    else
      ACtx.fillStyle := LCol;
    ACtx.fillText(LText, LRx + LPadX + LDotSpace, LTagP.Y + 0.5);
    ACtx.restore;
  end;

begin
  if (AMinBar > AMaxBar) or (AMinBar < 0) or (AMaxBar > High(FBars)) then Exit;

  // 1. Subtle Base-BPM reference horizon along front face (y = 5.46)
  ACtx.save;
  PH0 := ProjectVoxelPoint(AMinBar * 8.0 + 0.14, CRailY, CRailBaseZ,
    FCam, AOriginX, AOriginY, ABaseScale);
  PH1 := ProjectVoxelPoint((AMaxBar + 1) * 8.0 - 0.14, CRailY, CRailBaseZ,
    FCam, AOriginX, AOriginY, ABaseScale);
  ACtx.setLineDash([4, 4]);
  ACtx.strokeStyle := 'rgba(148,163,184,0.28)';
  ACtx.lineWidth := 1.0;
  ACtx.beginPath;
  ACtx.moveTo(PH0.X, PH0.Y);
  ACtx.lineTo(PH1.X, PH1.Y);
  ACtx.stroke();
  ACtx.restore;

  // 2. 3D BPM Pacing Wave Curtain + Glowing 3D Contour Polyline
  ACtx.save;
  ACtx.lineCap := 'round';
  ACtx.lineJoin := 'round';
  for I := AMinBar to AMaxBar do
  begin
    LBar := FBars[I];
    LX0 := I * 8.0 + 0.14;
    LX1 := (I + 1) * 8.0 - 0.14;
    LZ0 := BarRailZ(LBar, False);
    LZ1 := BarRailZ(LBar, True);
    LFeelCol := FeelAccentColor(LBar.Feel);
    LIsSel := (FSelected.Kind = vkProdBar) and (FSelected.Index = I);
    LIsActive := (I = AActiveBar) or LIsSel;
    LShift := (I > 0) and ((FBars[I].Feel <> FBars[I - 1].Feel) or (FBars[I].BarBpm <> FBars[I - 1].BarBpm));

    PB0 := ProjectVoxelPoint(LX0, CRailY, 0.04, FCam, AOriginX, AOriginY, ABaseScale);
    PB1 := ProjectVoxelPoint(LX1, CRailY, 0.04, FCam, AOriginX, AOriginY, ABaseScale);
    PT0 := ProjectVoxelPoint(LX0, CRailY, LZ0, FCam, AOriginX, AOriginY, ABaseScale);
    PT1 := ProjectVoxelPoint(LX1, CRailY, LZ1, FCam, AOriginX, AOriginY, ABaseScale);

    // Connect seamlessly from previous bar's contour endpoint
    if I > AMinBar then
    begin
      LPrevEndZ := BarRailZ(FBars[I - 1], True);
      LPrevEndP := ProjectVoxelPoint(I * 8.0 - 0.14, CRailY, LPrevEndZ,
        FCam, AOriginX, AOriginY, ABaseScale);
      LPrevBotP := ProjectVoxelPoint(I * 8.0 - 0.14, CRailY, 0.04,
        FCam, AOriginX, AOriginY, ABaseScale);

      ACtx.globalAlpha := 0.14;
      ACtx.fillStyle := LFeelCol;
      ACtx.beginPath;
      ACtx.moveTo(LPrevBotP.X, LPrevBotP.Y);
      ACtx.lineTo(PB0.X, PB0.Y);
      ACtx.lineTo(PT0.X, PT0.Y);
      ACtx.lineTo(LPrevEndP.X, LPrevEndP.Y);
      ACtx.closePath;
      ACtx.fill();

      ACtx.globalAlpha := 0.30;
      ACtx.strokeStyle := LFeelCol;
      ACtx.lineWidth := 4.8;
      ACtx.beginPath;
      ACtx.moveTo(LPrevEndP.X, LPrevEndP.Y);
      ACtx.lineTo(PT0.X, PT0.Y);
      ACtx.stroke();

      ACtx.globalAlpha := 0.96;
      ACtx.strokeStyle := IfThen(LShift, '#f8fafc', LFeelCol);
      ACtx.lineWidth := 2.2;
      ACtx.beginPath;
      ACtx.moveTo(LPrevEndP.X, LPrevEndP.Y);
      ACtx.lineTo(PT0.X, PT0.Y);
      ACtx.stroke();
    end;

    // Translucent vertical 3D pacing wave curtain under the rail
    ACtx.globalAlpha := IfThen(LIsActive, 0.30, 0.16);
    ACtx.fillStyle := LFeelCol;
    ACtx.beginPath;
    ACtx.moveTo(PB0.X, PB0.Y);
    ACtx.lineTo(PB1.X, PB1.Y);
    ACtx.lineTo(PT1.X, PT1.Y);
    ACtx.lineTo(PT0.X, PT0.Y);
    ACtx.closePath;
    ACtx.fill();

    // Subtle bottom floor edge accent
    ACtx.globalAlpha := IfThen(LIsActive, 0.68, 0.36);
    ACtx.strokeStyle := LFeelCol;
    ACtx.lineWidth := 1.2;
    ACtx.beginPath;
    ACtx.moveTo(PB0.X, PB0.Y);
    ACtx.lineTo(PB1.X, PB1.Y);
    ACtx.stroke();

    // Outer glowing halo on top wave rail
    ACtx.globalAlpha := IfThen(LIsActive, 0.42, 0.24);
    ACtx.strokeStyle := LFeelCol;
    ACtx.lineWidth := IfThen(LIsActive, 6.4, 4.6);
    ACtx.beginPath;
    ACtx.moveTo(PT0.X, PT0.Y);
    ACtx.lineTo(PT1.X, PT1.Y);
    ACtx.stroke();

    // Crisp luminous core wave rail
    ACtx.globalAlpha := 1.0;
    ACtx.strokeStyle := IfThen(LIsActive, '#ecfeff', LFeelCol);
    ACtx.lineWidth := IfThen(LIsActive, 3.0, 2.2);
    ACtx.beginPath;
    ACtx.moveTo(PT0.X, PT0.Y);
    ACtx.lineTo(PT1.X, PT1.Y);
    ACtx.stroke();

    // Contour vertex node on active bar or tempo/feel shift
    if LIsActive or LShift or (LBar.BarBpm <> FBaseBpm) then
    begin
      ACtx.beginPath;
      ACtx.arc(PT0.X, PT0.Y, IfThen(LIsActive, 3.0, 2.1), 0.0, Pi * 2.0);
      ACtx.fillStyle := IfThen(LIsActive, '#ecfeff', LFeelCol);
      ACtx.fill();
    end;
  end;
  ACtx.restore;

  // 3. Glowing Vertical Section-Shift Beacons & Directional Chevrons
  ACtx.save;
  for I := Max(1, AMinBar) to AMaxBar do
  begin
    LShift := (FBars[I].Feel <> FBars[I - 1].Feel) or (FBars[I].BarBpm <> FBars[I - 1].BarBpm);
    if not LShift then Continue;

    LPrevEndZ := BarRailZ(FBars[I - 1], True);
    LZ0 := BarRailZ(FBars[I], False);
    LTopZ := Max(Max(LPrevEndZ, LZ0), CRailBaseZ) + 0.46;
    LFeelCol := FeelAccentColor(FBars[I].Feel);

    PBot := ProjectVoxelPoint(I * 8.0, CRailY, 0.0, FCam, AOriginX, AOriginY, ABaseScale);
    PTop := ProjectVoxelPoint(I * 8.0, CRailY, LTopZ, FCam, AOriginX, AOriginY, ABaseScale);

    // Outer vertical beacon glow
    ACtx.globalAlpha := 0.30;
    ACtx.strokeStyle := LFeelCol;
    ACtx.lineWidth := 5.2;
    ACtx.beginPath;
    ACtx.moveTo(PBot.X, PBot.Y);
    ACtx.lineTo(PTop.X, PTop.Y);
    ACtx.stroke();

    // Crisp inner beacon beam
    ACtx.globalAlpha := 0.94;
    ACtx.strokeStyle := '#f8fafc';
    ACtx.lineWidth := 1.5;
    ACtx.beginPath;
    ACtx.moveTo(PBot.X, PBot.Y);
    ACtx.lineTo(PTop.X, PTop.Y);
    ACtx.stroke();

    // Directional chevron / diamond head at beacon top
    LSize := 5.2;
    ACtx.globalAlpha := 0.98;
    ACtx.beginPath;
    if FBars[I].BarBpm > FBars[I - 1].BarBpm then
    begin
      // Upward chevron (tempo acceleration / push / doubletime)
      ACtx.moveTo(PTop.X, PTop.Y - LSize);
      ACtx.lineTo(PTop.X + LSize, PTop.Y + LSize * 0.72);
      ACtx.lineTo(PTop.X, PTop.Y + LSize * 0.22);
      ACtx.lineTo(PTop.X - LSize, PTop.Y + LSize * 0.72);
    end
    else if FBars[I].BarBpm < FBars[I - 1].BarBpm then
    begin
      // Downward chevron (tempo deceleration / pullback / halftime / ritard)
      ACtx.moveTo(PTop.X, PTop.Y + LSize);
      ACtx.lineTo(PTop.X + LSize, PTop.Y - LSize * 0.72);
      ACtx.lineTo(PTop.X, PTop.Y - LSize * 0.22);
      ACtx.lineTo(PTop.X - LSize, PTop.Y - LSize * 0.72);
    end
    else
    begin
      // Diamond beacon (metric/feel shift at constant BPM)
      ACtx.moveTo(PTop.X, PTop.Y - LSize * 0.85);
      ACtx.lineTo(PTop.X + LSize * 0.85, PTop.Y);
      ACtx.lineTo(PTop.X, PTop.Y + LSize * 0.85);
      ACtx.lineTo(PTop.X - LSize * 0.85, PTop.Y);
    end;
    ACtx.closePath;
    ACtx.fillStyle := LFeelCol;
    ACtx.fill();
    ACtx.strokeStyle := '#f8fafc';
    ACtx.lineWidth := 1.1;
    ACtx.stroke();
  end;
  ACtx.restore;

  // 4. Crisp Un-truncated Pacing Tags with Dark Pill Backing (priority: active/selected -> shifts -> rest)
  LBoxCount := 0;
  SetLength(LBoxX0, 16);
  SetLength(LBoxY0, 16);
  SetLength(LBoxX1, 16);
  SetLength(LBoxY1, 16);

  if (FSelected.Kind = vkProdBar) and (FSelected.Index >= AMinBar) and (FSelected.Index <= AMaxBar) then
    TryDrawBarTag(FSelected.Index, True);
  if (AActiveBar >= AMinBar) and (AActiveBar <= AMaxBar) and
     not ((FSelected.Kind = vkProdBar) and (FSelected.Index = AActiveBar)) then
    TryDrawBarTag(AActiveBar, True);

  for I := AMinBar to AMaxBar do
  begin
    LShift := (I = AMinBar) or ((I > 0) and
      ((FBars[I].Feel <> FBars[I - 1].Feel) or (FBars[I].BarBpm <> FBars[I - 1].BarBpm)));
    if LShift then
      TryDrawBarTag(I, (I = AActiveBar) or ((FSelected.Kind = vkProdBar) and (FSelected.Index = I)));
  end;

  for I := AMinBar to AMaxBar do
    TryDrawBarTag(I, (I = AActiveBar) or ((FSelected.Kind = vkProdBar) and (FSelected.Index = I)));
end;

procedure TStudioVoxelLattice3D.Render;
const
  CLaneLabels: array[0..5] of String = ('BASS', 'CHRD', 'LEAD', 'KICK', 'SNR', 'HAT');
  CLaneColors: array[0..5] of String = ('#fb7185', '#a78bfa', '#22d3ee', '#f59e0b', '#fb923c', '#fde047');
var
  LCtx: TJSCanvasRenderingContext2D;
  LCssW, LCssH, LDpr, LOriginX, LOriginY, LBaseScale: Double;
  LFaces: TVoxelVisibleFaces;
  LHalfSpan, LMinCellF, LMaxCellF: Double;
  LMinBar, LMaxBar, LMinCell, LMaxCell, LActiveBar, LActivePhrase: Integer;
  LG1BaseZ, LG3BaseZ, LL1BaseZ, LMaxZ: Double;
  LBarQueue, LVoxQueue, LPhrQueue, LSecQueue: array of TVoxelDrawItem;
  I, J, K, LBarCount, LVoxCount, LPhrCount, LSecCount, LHarmIdx: Integer;
  LItem: TVoxelDrawItem;
  LBar: TVoxelBarData;
  LPhr: TVoxelPhraseData;
  LSec: TVoxelSectionData;
  LCell: TVoxelCellData;
  LP0, LP1, LTagP: TVoxelProjected;
  LNHeight, LZ0, LZ1, LPop: Double;
  LIsSel: Boolean;

  procedure SortByDepth(var AArr: array of TVoxelDrawItem; const ACount: Integer);
  var
    A, B: Integer;
    LV: TVoxelDrawItem;
  begin
    for A := 1 to ACount - 1 do
    begin
      LV := AArr[A];
      B := A - 1;
      while (B >= 0) and (AArr[B].Depth > LV.Depth) do
      begin
        AArr[B + 1] := AArr[B];
        Dec(B);
      end;
      AArr[B + 1] := LV;
    end;
  end;

begin
  if FCanvas = nil then Exit;
  EnsureCanvasSize(LCssW, LCssH, LDpr);
  LCtx := TJSCanvasRenderingContext2D(FCanvas.getContext('2d'));
  if LCtx = nil then Exit;

  FHitList := nil;
  LCtx.save;
  LCtx.setTransform(LDpr, 0, 0, LDpr, 0, 0);
  DrawBackground(LCtx, LCssW, LCssH);

  if (Length(FCells) = 0) and (Length(FBars) = 0) then
  begin
    LCtx.fillStyle := '#94a3b8';
    LCtx.font := '13px system-ui, sans-serif';
    LCtx.textAlign := 'center';
    LCtx.fillText('Open a completed track on Stage to explore its 3D Multi-Graph Voxel Lattice.',
      LCssW * 0.5, LCssH * 0.5);
    LCtx.restore;
    Exit;
  end;

  LBaseScale := Max(11.0, Min(24.0, Min(LCssW / 26.0, LCssH / 22.0)));
  LOriginX := LCssW * 0.50;
  LOriginY := LCssH * 0.56;
  LFaces := VisibleVoxelSideFaces(FCam.YawDeg);

  LG1BaseZ := 0.54 + FCam.Explode01 * 1.25;
  LG3BaseZ := 3.70 + FCam.Explode01 * 2.55;
  LL1BaseZ := LG3BaseZ + 1.15 + FCam.Explode01 * 0.95;
  if FHasLayer1 then
    LMaxZ := LL1BaseZ + 0.95
  else
    LMaxZ := LG3BaseZ + 0.95;

  LHalfSpan := Max(18.0, Min(44.0, (LCssW / Max(8.0, LBaseScale * FCam.Zoom)) * 0.78));
  LMinCellF := FCam.CenterCell - LHalfSpan;
  LMaxCellF := FCam.CenterCell + LHalfSpan;
  LMinCell := Max(0, Floor(LMinCellF));
  LMaxCell := Min(High(FCells), Ceil(LMaxCellF));

  LActiveBar := FPlayCell div 8;
  LActivePhrase := LActiveBar div 2;

  // =========================================================================
  // STRATUM 0: GRAPH 2 FLOOR SLABS (macro_arc -> texture -> tempo_feel)
  // =========================================================================
  if FCam.ShowGraph2 then
  begin
    if FHasGraph2 then
    begin
      LMinBar := Max(0, Floor(LMinCellF / 8.0));
      LMaxBar := Min(High(FBars), Ceil(LMaxCellF / 8.0));
      LBarCount := Max(0, LMaxBar - LMinBar + 1);
      SetLength(LBarQueue, LBarCount);
      K := 0;
      for I := LMinBar to LMaxBar do
      begin
        LBar := FBars[I];
        LItem := Default(TVoxelDrawItem);
        LItem.X0 := I * 8.0 + 0.14;
        LItem.X1 := (I + 1) * 8.0 - 0.14;
        LItem.Y0 := -0.42;
        LItem.Y1 := 5.42;
        LItem.Z0 := 0.0;
        LItem.Z1 := 0.42;
        LIsSel := (FSelected.Kind = vkProdBar) and (FSelected.Index = I);
        LItem.IsActive := (I = LActiveBar) or LIsSel;
        LItem.IsPinned := LBar.Pinned or LIsSel;
        LItem.Colors := ArcFaceColors(LBar.Arc, LItem.IsActive);
        LItem.Alpha := 1.0;
        LItem.Depth := ProjectVoxelPoint((LItem.X0 + LItem.X1) * 0.5, 2.5, 0.21,
          FCam, LOriginX, LOriginY, LBaseScale).Depth;
        LItem.LabelText := '';
        LItem.Sel.Kind := vkProdBar;
        LItem.Sel.Index := I;
        LItem.Sel.SubIndex := 0;
        LItem.Sel.Title := 'Bar ' + IntToStr(I + 1) + ' · ' + IntToStr(LBar.BarBpm) + ' BPM' +
          FormatBpmDeltaText(LBar.BarBpm, FBaseBpm);
        LItem.Sel.Subtitle := StringReplace(LBar.Arc, 'arc_', '', []) + ' · ' +
          StringReplace(LBar.Feel, 'feel_', '', []);
        LItem.Sel.Detail := 'Texture: ' + StringReplace(LBar.Texture, 'tex_', '', []) +
          ' · Dyn ' + IntToStr(LBar.DynPct) + '%' +
          IfThen(LBar.DrumPhrase <> '', ' · Drum: ' + StringReplace(LBar.DrumPhrase, 'drum_', '', []), '') +
          IfThen(LBar.GroovePattern <> '', ' · Pat: ' + StringReplace(LBar.GroovePattern, 'gp_', '', []), '') +
          IfThen(LBar.VoicingRole <> '', ' · Voic: ' + StringReplace(LBar.VoicingRole, 'voic_', '', []), '') +
          FormatBarFxDetail(LBar.FxSpace, LBar.BloomPct, LBar.EchoPct, LBar.ChorusPct, LBar.HallPct);
        if (I * 8 >= 0) and (I * 8 <= High(FCells)) then
          LItem.Sel.TimeSec := FCells[I * 8].StartSec
        else
          LItem.Sel.TimeSec := (I * 8) * (30.0 / Max(40, FBaseBpm));
        LItem.Sel.PartIndex := 6;
        LBarQueue[K] := LItem;
        Inc(K);
      end;
      SortByDepth(LBarQueue, K);
      for I := 0 to K - 1 do
        DrawPrism(LCtx, LBarQueue[I], LOriginX, LOriginY, LBaseScale, LFaces, True);
      // Pass 3 (fx_space) glowing front-edge FX atmosphere ribbons on Stratum 0 slabs
      DrawGraph2FxRibbons(LCtx, LOriginX, LOriginY, LBaseScale, LMinBar, LMaxBar, LActiveBar);
      // 3D BPM Pacing Wave Rail, Section-Shift Beacons/Chevrons & Un-truncated Pacing Tags
      DrawGraph2PacingCues(LCtx, LOriginX, LOriginY, LBaseScale, LMinBar, LMaxBar, LActiveBar);
    end
    else
    begin
      // Fallback neutral floor platform for legacy starter tracks without Graph 2
      LMinBar := Max(0, Floor(LMinCellF / 8.0));
      LMaxBar := Min(Max(0, (Length(FCells) - 1) div 8), Ceil(LMaxCellF / 8.0));
      for I := LMinBar to LMaxBar do
      begin
        LItem := Default(TVoxelDrawItem);
        LItem.X0 := I * 8.0 + 0.14;
        LItem.X1 := (I + 1) * 8.0 - 0.14;
        LItem.Y0 := -0.42;
        LItem.Y1 := 5.42;
        LItem.Z0 := 0.0;
        LItem.Z1 := 0.36;
        LItem.IsActive := I = LActiveBar;
        LItem.Colors := ArcFaceColors('arc_pulse', LItem.IsActive);
        LItem.Alpha := 0.85;
        DrawPrism(LCtx, LItem, LOriginX, LOriginY, LBaseScale, LFaces, False);
      end;
    end;
  end;

  // Subtle instrument lane guide rails + edge lane badges
  LCtx.save;
  for J := 0 to 5 do
  begin
    LP0 := ProjectVoxelPoint(Max(0.0, LMinCellF), J, LG1BaseZ - 0.04, FCam, LOriginX, LOriginY, LBaseScale);
    LP1 := ProjectVoxelPoint(Min(Double(Max(8, Length(FCells))), LMaxCellF), J, LG1BaseZ - 0.04,
      FCam, LOriginX, LOriginY, LBaseScale);
    LCtx.strokeStyle := 'rgba(148,163,184,0.14)';
    LCtx.lineWidth := 1.0;
    LCtx.beginPath;
    LCtx.moveTo(LP0.X, LP0.Y);
    LCtx.lineTo(LP1.X, LP1.Y);
    LCtx.stroke();

    // Leading-edge lane label
    LTagP := ProjectVoxelPoint(Max(0.0, LMinCellF) - 0.85, J, LG1BaseZ + 0.05,
      FCam, LOriginX, LOriginY, LBaseScale);
    LCtx.font := 'bold 8.5px ui-monospace, Consolas, monospace';
    LCtx.textAlign := 'right';
    LCtx.textBaseline := 'middle';
    LCtx.fillStyle := CLaneColors[J];
    LCtx.fillText(CLaneLabels[J], LTagP.X, LTagP.Y);
  end;
  LCtx.restore;

  // =========================================================================
  // STRATUM 1: GRAPH 1 NOTE & DRUM VOXEL TOWERS (9-provider decoded score)
  // =========================================================================
  if FCam.ShowGraph1 and (LMinCell <= LMaxCell) then
  begin
    LVoxCount := 0;
    SetLength(LVoxQueue, (LMaxCell - LMinCell + 1) * 8);
    for I := LMinCell to LMaxCell do
    begin
      LCell := FCells[I];
      LHarmIdx := 0;
      for J := 0 to High(LCell.Notes) do
      begin
        if LVoxCount >= Length(LVoxQueue) then SetLength(LVoxQueue, Length(LVoxQueue) * 2);
        LItem := Default(TVoxelDrawItem);
        LItem.X0 := I + IfThen(LCell.Notes[J].Attack, 0.14, 0.05);
        LItem.X1 := I + IfThen(LCell.Notes[J].Attack, 0.86, 0.95);
        LItem.Y0 := LCell.Notes[J].Role - IfThen(LCell.Notes[J].Attack, 0.34, 0.24);
        LItem.Y1 := LCell.Notes[J].Role + IfThen(LCell.Notes[J].Attack, 0.34, 0.24);

        LNHeight := 0.42 + (Max(0, Min(48, LCell.Notes[J].Midi - 36)) / 48.0) * 2.35;
        LPop := IfThen(I = FPlayCell, 0.28, 0.0);

        // Stack multi-tone Harmony chords vertically as crystalline tiers
        if LCell.Notes[J].Role = 1 then
        begin
          LZ0 := LG1BaseZ + LHarmIdx * 0.48;
          LZ1 := LZ0 + 0.40 + LPop * 0.4;
          Inc(LHarmIdx);
        end
        else
        begin
          LZ0 := LG1BaseZ;
          LZ1 := LG1BaseZ + LNHeight + LPop;
        end;

        LItem.Z0 := LZ0;
        LItem.Z1 := LZ1;
        LIsSel := (FSelected.Kind = vkNote) and (FSelected.Index = I) and
                  (FSelected.SubIndex = LCell.Notes[J].Role);
        LItem.IsActive := (I = FPlayCell) or LIsSel;
        LItem.IsPinned := LIsSel;
        LItem.IsAttack := LCell.Notes[J].Attack;
        if FShowBlameOverlay and (LookupCellBlameColor(LCell.Notes[J].Role, I) > 0) then
        begin
          LItem.Colors := BlameFaceColors(LookupCellBlameColor(LCell.Notes[J].Role, I), LItem.IsActive);
          LItem.IsPinned := True;
        end
        else
          LItem.Colors := NoteFaceColors(LCell.Notes[J].Role, LCell.Notes[J].Attack, LItem.IsActive);
        LItem.Alpha := IfThen(LCell.Notes[J].Attack, 0.96, 0.58);
        if (LCell.Notes[J].Role >= 0) and (LCell.Notes[J].Role <= 5) and FMutedParts[LCell.Notes[J].Role] then
          LItem.Alpha := LItem.Alpha * 0.16;
        LItem.Depth := ProjectVoxelPoint((LItem.X0 + LItem.X1) * 0.5,
          (LItem.Y0 + LItem.Y1) * 0.5, (LZ0 + LZ1) * 0.5,
          FCam, LOriginX, LOriginY, LBaseScale).Depth;
        LItem.Sel.Kind := vkNote;
        LItem.Sel.Index := I;
        LItem.Sel.SubIndex := LCell.Notes[J].Role;
        LItem.Sel.Title := ShortRoleLabel(LCell.Notes[J].Role) + ' · ' + MidiNoteName(LCell.Notes[J].Midi);
        LItem.Sel.Subtitle := 'Bar ' + IntToStr((I div 8) + 1) + ' · Step ' + IntToStr(I + 1) +
          IfThen(LCell.Notes[J].Attack, ' · Attack', ' · Hold');
        LItem.Sel.Detail := 'MIDI ' + IntToStr(LCell.Notes[J].Midi) + ' · Vel ' + IntToStr(LCell.Notes[J].Vel);
        LItem.Sel.TimeSec := LCell.StartSec;
        LItem.Sel.MidiNote := LCell.Notes[J].Midi;
        LItem.Sel.Velocity := LCell.Notes[J].Vel;
        LItem.Sel.PartIndex := LCell.Notes[J].Role;
        LVoxQueue[LVoxCount] := LItem;
        Inc(LVoxCount);
      end;

      for J := 0 to High(LCell.Drums) do
      begin
        if LVoxCount >= Length(LVoxQueue) then SetLength(LVoxQueue, Length(LVoxQueue) * 2);
        LItem := Default(TVoxelDrawItem);
        LItem.X0 := I + 0.16;
        LItem.X1 := I + 0.84;
        LItem.Y0 := 3 + LCell.Drums[J].Drum - 0.34;
        LItem.Y1 := 3 + LCell.Drums[J].Drum + 0.34;
        LNHeight := 0.34 + (Max(20, Min(127, LCell.Drums[J].Vel)) / 127.0) * 1.05;
        LPop := IfThen(I = FPlayCell, 0.24, 0.0);
        LItem.Z0 := LG1BaseZ;
        LItem.Z1 := LG1BaseZ + LNHeight + LPop;
        LIsSel := (FSelected.Kind = vkDrum) and (FSelected.Index = I) and
                  (FSelected.SubIndex = LCell.Drums[J].Drum);
        LItem.IsActive := (I = FPlayCell) or LIsSel;
        LItem.IsPinned := LIsSel;
        LItem.IsAttack := True;
        if FShowBlameOverlay and (LookupCellBlameColor(3 + LCell.Drums[J].Drum, I) > 0) then
        begin
          LItem.Colors := BlameFaceColors(LookupCellBlameColor(3 + LCell.Drums[J].Drum, I), LItem.IsActive);
          LItem.IsPinned := True;
        end
        else
          LItem.Colors := DrumFaceColors(LCell.Drums[J].Drum, LItem.IsActive);
        LItem.Alpha := 0.96;
        if (LCell.Drums[J].Drum >= 0) and (LCell.Drums[J].Drum <= 2) and FMutedParts[3 + LCell.Drums[J].Drum] then
          LItem.Alpha := 0.16;
        LItem.Depth := ProjectVoxelPoint((LItem.X0 + LItem.X1) * 0.5,
          (LItem.Y0 + LItem.Y1) * 0.5, (LItem.Z0 + LItem.Z1) * 0.5,
          FCam, LOriginX, LOriginY, LBaseScale).Depth;
        LItem.Sel.Kind := vkDrum;
        LItem.Sel.Index := I;
        LItem.Sel.SubIndex := LCell.Drums[J].Drum;
        LItem.Sel.Title := ShortDrumLabel(LCell.Drums[J].Drum) + ' Hit';
        LItem.Sel.Subtitle := 'Bar ' + IntToStr((I div 8) + 1) + ' · Step ' + IntToStr(I + 1);
        LItem.Sel.Detail := 'Velocity ' + IntToStr(LCell.Drums[J].Vel);
        LItem.Sel.TimeSec := LCell.StartSec;
        LItem.Sel.MidiNote := 0;
        LItem.Sel.Velocity := LCell.Drums[J].Vel;
        LItem.Sel.PartIndex := 3 + LCell.Drums[J].Drum;
        LVoxQueue[LVoxCount] := LItem;
        Inc(LVoxCount);
      end;
    end;

    SortByDepth(LVoxQueue, LVoxCount);
    for I := 0 to LVoxCount - 1 do
      DrawPrism(LCtx, LVoxQueue[I], LOriginX, LOriginY, LBaseScale, LFaces, True);
  end;

  // Live Playhead Curtain + Inpaint Selection Cage + Vertical Multi-Graph Coupling Beams
  DrawCouplingBeams(LCtx, LOriginX, LOriginY, LBaseScale, LG1BaseZ, LG3BaseZ);
  DrawInpaintSelectionCage(LCtx, LOriginX, LOriginY, LBaseScale, LG1BaseZ, LMaxZ);
  DrawPlayheadCurtain(LCtx, LOriginX, LOriginY, LBaseScale, LMaxZ);

  // =========================================================================
  // STRATUM 2: GRAPH 3 FLOATING PHRASE & MOTIF CANOPY (2-bar arches)
  // =========================================================================
  if FCam.ShowGraph3 and FHasGraph3 then
  begin
    LPhrCount := 0;
    SetLength(LPhrQueue, Length(FPhrases));
    for I := 0 to High(FPhrases) do
    begin
      LPhr := FPhrases[I];
      if ((LPhr.EndBar + 1) * 8.0 < LMinCellF) or (LPhr.StartBar * 8.0 > LMaxCellF) then Continue;
      LItem := Default(TVoxelDrawItem);
      LItem.X0 := LPhr.StartBar * 8.0 + 0.28;
      LItem.X1 := (LPhr.EndBar + 1) * 8.0 - 0.28;
      LItem.Y0 := 0.55;
      LItem.Y1 := 2.45;
      LItem.Z0 := LG3BaseZ;
      LItem.Z1 := LG3BaseZ + 0.34 + Max(0, Min(100, 100 - LPhr.BreathPct)) * 0.0055;
      LIsSel := (FSelected.Kind = vkPhrase) and (FSelected.Index = I);
      LItem.IsActive := (I = LActivePhrase) or LIsSel;
      LItem.IsPinned := LPhr.Pinned or LIsSel;
      LItem.Colors := PhraseFaceColors(LPhr.Role, LItem.IsActive);
      LItem.Alpha := 0.92;
      LItem.Depth := ProjectVoxelPoint((LItem.X0 + LItem.X1) * 0.5, 1.5,
        (LItem.Z0 + LItem.Z1) * 0.5, FCam, LOriginX, LOriginY, LBaseScale).Depth;
      LItem.LabelText := IfThen(LPhr.Pinned, 'PIN: ', '') + StringReplace(LPhr.Role, 'phr_', '', []);
      LItem.Sel.Kind := vkPhrase;
      LItem.Sel.Index := I;
      LItem.Sel.SubIndex := 0;
      LItem.Sel.Title := 'Phrase ' + IntToStr(I + 1) + ' (Bars ' +
        IntToStr(LPhr.StartBar + 1) + '–' + IntToStr(LPhr.EndBar + 1) + ')';
      LItem.Sel.Subtitle := 'Role: ' + StringReplace(LPhr.Role, 'phr_', '', []);
      LItem.Sel.Detail := 'Contour: ' + StringReplace(LPhr.Density, 'cd_', '', []) +
        ' · Breath ' + IntToStr(LPhr.BreathPct) + '%';
      if (LPhr.StartBar * 8 >= 0) and (LPhr.StartBar * 8 <= High(FCells)) then
        LItem.Sel.TimeSec := FCells[LPhr.StartBar * 8].StartSec
      else
        LItem.Sel.TimeSec := (LPhr.StartBar * 8) * (30.0 / Max(40, FBaseBpm));
      LItem.Sel.PartIndex := 2;
      LPhrQueue[LPhrCount] := LItem;
      Inc(LPhrCount);
    end;

    SortByDepth(LPhrQueue, LPhrCount);
    for I := 0 to LPhrCount - 1 do
    begin
      // Delicate glass anchor pillar down to Graph 2 floor at phrase start
      LP0 := ProjectVoxelPoint(LPhrQueue[I].X0 + 0.12, 1.5, 0.42, FCam, LOriginX, LOriginY, LBaseScale);
      LP1 := ProjectVoxelPoint(LPhrQueue[I].X0 + 0.12, 1.5, LPhrQueue[I].Z0, FCam, LOriginX, LOriginY, LBaseScale);
      LCtx.save;
      LCtx.strokeStyle := IfThen(LPhrQueue[I].IsActive, 'rgba(110,231,183,0.45)', 'rgba(148,163,184,0.16)');
      LCtx.lineWidth := 1.0;
      LCtx.beginPath;
      LCtx.moveTo(LP0.X, LP0.Y);
      LCtx.lineTo(LP1.X, LP1.Y);
      LCtx.stroke();
      LCtx.restore;

      DrawPrism(LCtx, LPhrQueue[I], LOriginX, LOriginY, LBaseScale, LFaces, True);
      // Glowing rose-magenta Vocal Track Canopy Ribbon whenever VocalActive = True
      if (LPhrQueue[I].Sel.Index >= 0) and (LPhrQueue[I].Sel.Index <= High(FPhrases)) and
         FPhrases[LPhrQueue[I].Sel.Index].VocalActive then
      begin
        LItem := LPhrQueue[I];
        LItem.Y0 := 2.75;
        LItem.Y1 := 3.65;
        LItem.Z0 := LG3BaseZ + 0.25;
        LItem.Z1 := LG3BaseZ + 0.62;
        LItem.Colors.Top := IfThen(LItem.IsActive, '#f9a8d4', '#f472b6');
        LItem.Colors.Left := IfThen(LItem.IsActive, '#ec4899', '#db2777');
        LItem.Colors.Right := IfThen(LItem.IsActive, '#be185d', '#9d174d');
        LItem.Colors.Stroke := '#fbcfe8';
        LItem.LabelText := 'VOX · ' + IfThen(FPhrases[LPhrQueue[I].Sel.Index].VocalSectionRole <> '',
          FPhrases[LPhrQueue[I].Sel.Index].VocalSectionRole, 'sing');
        LItem.Alpha := 0.90;
        DrawPrism(LCtx, LItem, LOriginX, LOriginY, LBaseScale, LFaces, False);
      end;
    end;
  end;

  // =========================================================================
  // STRATUM 3 (CROWN): LAYER 1 MACRO SECTION / FORM ARCHES (4-BAR BLOCKS)
  // =========================================================================
  if FShowLayer1 and FHasLayer1 and (Length(FSections) > 0) then
  begin
    SetLength(LSecQueue, Length(FSections));
    LSecCount := 0;
    for I := 0 to High(FSections) do
    begin
      LSec := FSections[I];
      if ((LSec.EndBar + 1) * 8.0 < LMinCellF) or (LSec.StartBar * 8.0 > LMaxCellF) then Continue;
      LItem := Default(TVoxelDrawItem);
      LItem.X0 := LSec.StartBar * 8.0 + 0.35;
      LItem.X1 := (LSec.EndBar + 1) * 8.0 - 0.35;
      LItem.Y0 := -0.15;
      LItem.Y1 := 5.15;
      LItem.Z0 := LL1BaseZ;
      LItem.Z1 := LL1BaseZ + 0.42;
      LIsSel := (FSelected.Kind = vkSection) and (FSelected.Index = I);
      LItem.IsActive := ((LActiveBar >= LSec.StartBar) and (LActiveBar <= LSec.EndBar)) or LIsSel;
      LItem.IsPinned := LIsSel;
      LItem.Colors := SectionFaceColors(LSec.Token, LItem.IsActive);
      LItem.Alpha := 0.90;
      LItem.Depth := ProjectVoxelPoint((LItem.X0 + LItem.X1) * 0.5, 2.5,
        (LItem.Z0 + LItem.Z1) * 0.5, FCam, LOriginX, LOriginY, LBaseScale).Depth;
      LItem.LabelText := 'L1 · ' + LSec.LabelText;
      LItem.Sel.Kind := vkSection;
      LItem.Sel.Index := I;
      LItem.Sel.SubIndex := 0;
      LItem.Sel.Title := 'Layer 1 Section: ' + LSec.LabelText + ' (Bars ' +
        IntToStr(LSec.StartBar + 1) + '–' + IntToStr(LSec.EndBar + 1) + ')';
      LItem.Sel.Subtitle := 'Macro Form Token: ' + LSec.Token;
      LItem.Sel.Detail := IfThen(FSectionSummary <> '', 'Form: ' + FSectionSummary, '4-bar recurring WFC section form');
      if (LSec.StartBar * 8 >= 0) and (LSec.StartBar * 8 <= High(FCells)) then
        LItem.Sel.TimeSec := FCells[LSec.StartBar * 8].StartSec
      else
        LItem.Sel.TimeSec := (LSec.StartBar * 8) * (30.0 / Max(40, FBaseBpm));
      LItem.Sel.PartIndex := 6;
      LSecQueue[LSecCount] := LItem;
      Inc(LSecCount);
    end;
    SortByDepth(LSecQueue, LSecCount);
    for I := 0 to LSecCount - 1 do
    begin
      LP0 := ProjectVoxelPoint(LSecQueue[I].X0 + 0.20, 2.5, 0.42, FCam, LOriginX, LOriginY, LBaseScale);
      LP1 := ProjectVoxelPoint(LSecQueue[I].X0 + 0.20, 2.5, LSecQueue[I].Z0, FCam, LOriginX, LOriginY, LBaseScale);
      LCtx.save;
      LCtx.strokeStyle := IfThen(LSecQueue[I].IsActive, 'rgba(110,231,183,0.50)', 'rgba(148,163,184,0.18)');
      LCtx.lineWidth := 1.2;
      LCtx.beginPath;
      LCtx.moveTo(LP0.X, LP0.Y);
      LCtx.lineTo(LP1.X, LP1.Y);
      LCtx.stroke();
      LCtx.restore;
      DrawPrism(LCtx, LSecQueue[I], LOriginX, LOriginY, LBaseScale, LFaces, True);
    end;
  end;

  // =========================================================================
  // STRATUM 4 (APEX BANNER): LAYER 0 SONG ARCHETYPE HEADER PILL
  // =========================================================================
  if FShowLayer1 and ((FArchetypeId <> '') or FHasLayer1) then
  begin
    LCtx.save;
    LCtx.font := '600 11px ui-monospace, SFMono-Regular, Menlo, monospace';
    LCtx.textAlign := 'left';
    LCtx.textBaseline := 'middle';
    if FArchetypeId <> '' then
    begin
      LCtx.fillStyle := 'rgba(15,23,42,0.80)';
      LCtx.strokeStyle := 'rgba(56,189,248,0.55)';
      LCtx.lineWidth := 1.0;
      LCtx.beginPath;
      LCtx.rect(12, 48, Min(LCssW - 24, 460), 22);
      LCtx.fill();
      LCtx.stroke();
      LCtx.fillStyle := '#7dd3fc';
      LCtx.fillText('L0 ARCHETYPE [' + FArchetypeId +
        IfThen(FArchetypeCount > 1, '/' + IntToStr(FArchetypeCount), '') + ']: ' +
        IfThen(FArchetypeLabel <> '', FArchetypeLabel, IntToStr(FBaseBpm) + ' BPM'), 20, 59);
    end;
    if FHasLayer1 and (FSectionSummary <> '') then
    begin
      LCtx.fillStyle := 'rgba(15,23,42,0.74)';
      LCtx.strokeStyle := 'rgba(52,211,153,0.45)';
      LCtx.lineWidth := 1.0;
      LCtx.beginPath;
      LCtx.rect(12, IfThen(FArchetypeId <> '', 74, 48), Min(LCssW - 24, 460), 20);
      LCtx.fill();
      LCtx.stroke();
      LCtx.fillStyle := '#6ee7b7';
      LCtx.fillText('L1 FORM: ' + Copy(FSectionSummary, 1, 64), 20, IfThen(FArchetypeId <> '', 84, 58));
    end;
    LCtx.restore;
  end;

  LCtx.restore;
  UpdateSelectedScreenCoords;
end;

procedure TStudioVoxelLattice3D.UpdateSelectedScreenCoords;
var
  I: Integer;
begin
  if FSelected.Kind = vkNone then Exit;
  for I := High(FHitList) downto 0 do
    if (FHitList[I].Sel.Kind = FSelected.Kind) and
       (FHitList[I].Sel.Index = FSelected.Index) and
       (FHitList[I].Sel.SubIndex = FSelected.SubIndex) then
    begin
      FSelected.ScreenX := FHitList[I].Sel.ScreenX;
      FSelected.ScreenY := FHitList[I].Sel.ScreenY;
      FSelected.Title := FHitList[I].Sel.Title;
      FSelected.Subtitle := FHitList[I].Sel.Subtitle;
      FSelected.Detail := FHitList[I].Sel.Detail;
      Exit;
    end;
end;

function TStudioVoxelLattice3D.HitTest(const ALocalX, ALocalY: Double;
  out ASel: TVoxelSelection): Boolean;
var
  I, Q: Integer;
begin
  Result := False;
  ASel := Default(TVoxelSelection);
  ASel.Kind := vkNone;
  // Scan front-to-back (reverse painter's order) for exact visible voxel picking
  for I := High(FHitList) downto 0 do
    for Q := 0 to FHitList[I].QuadCount - 1 do
      if PointInVoxelQuad(ALocalX, ALocalY, FHitList[I].Quads[Q]) then
      begin
        ASel := FHitList[I].Sel;
        Exit(True);
      end;
end;

procedure TStudioVoxelLattice3D.UpsertTouch(const AId: Integer; const AX, AY: Double);
var
  I, N: Integer;
begin
  for I := 0 to High(FTouches) do
    if FTouches[I].PointerId = AId then
    begin
      FTouches[I].X := AX;
      FTouches[I].Y := AY;
      Exit;
    end;
  N := Length(FTouches);
  SetLength(FTouches, N + 1);
  FTouches[N].PointerId := AId;
  FTouches[N].X := AX;
  FTouches[N].Y := AY;
end;

procedure TStudioVoxelLattice3D.RemoveTouch(const AId: Integer);
var
  I, J: Integer;
begin
  for I := 0 to High(FTouches) do
    if FTouches[I].PointerId = AId then
    begin
      for J := I to High(FTouches) - 1 do FTouches[J] := FTouches[J + 1];
      SetLength(FTouches, Length(FTouches) - 1);
      Exit;
    end;
end;

function TStudioVoxelLattice3D.TwoTouchDistance: Double;
begin
  if Length(FTouches) < 2 then Exit(0.0);
  Result := Hypot(FTouches[1].X - FTouches[0].X, FTouches[1].Y - FTouches[0].Y);
end;

procedure TStudioVoxelLattice3D.HandlePointerDown(const AE: TJSEvent);
var
  LPe: TJSPointerEvent;
  LRect: TJSDOMRect;
  LX, LY: Double;
begin
  if FCanvas = nil then Exit;
  LPe := TJSPointerEvent(AE);
  LRect := FCanvas.getBoundingClientRect;
  LX := LPe.clientX - LRect.left;
  LY := LPe.clientY - LRect.top;
  try FCanvas.setPointerCapture(LPe.pointerId); except end;
  UpsertTouch(LPe.pointerId, LX, LY);

  if Length(FTouches) >= 2 then
  begin
    FPinchPrevDist := TwoTouchDistance;
    FDragMoved := True;
    Exit;
  end;

  FDragging := True;
  FDragMoved := False;
  FDragPointerId := LPe.pointerId;
  FDragOrbitOverride := (LPe.button = 2) or LPe.shiftKey;
  FDragStartX := LX;
  FDragStartY := LY;
  FDragLastX := LX;
  FDragLastY := LY;
end;

procedure TStudioVoxelLattice3D.HandlePointerMove(const AE: TJSEvent);
var
  LPe: TJSPointerEvent;
  LRect: TJSDOMRect;
  LX, LY, LDx, LDy, LDist, LMaxCells: Double;
  LDoOrbit: Boolean;
begin
  if FCanvas = nil then Exit;
  LPe := TJSPointerEvent(AE);
  LRect := FCanvas.getBoundingClientRect;
  LX := LPe.clientX - LRect.left;
  LY := LPe.clientY - LRect.top;
  UpsertTouch(LPe.pointerId, LX, LY);

  LMaxCells := Max(16.0, Double(Max(Length(FCells), Length(FBars) * 8)));

  if Length(FTouches) >= 2 then
  begin
    LDist := TwoTouchDistance;
    if (FPinchPrevDist > 12.0) and (LDist > 12.0) then
    begin
      FCam.Zoom := FCam.Zoom * (LDist / FPinchPrevDist);
      ClampVoxelCamera(FCam, LMaxCells);
      FDirty := True;
    end;
    FPinchPrevDist := LDist;
    FDragMoved := True;
    Exit;
  end;

  if (not FDragging) or (LPe.pointerId <> FDragPointerId) then Exit;
  LDx := LX - FDragLastX;
  LDy := LY - FDragLastY;
  FDragLastX := LX;
  FDragLastY := LY;

  if (not FDragMoved) and (Hypot(LX - FDragStartX, LY - FDragStartY) < 6.0) then Exit;
  FDragMoved := True;

  LDoOrbit := (FDragMode = vdmOrbit) or FDragOrbitOverride;
  if LDoOrbit then
  begin
    FCam.YawDeg := FCam.YawDeg + LDx * 0.38;
    FCam.PitchDeg := FCam.PitchDeg + LDy * 0.26;
  end
  else
  begin
    // Default Pan/Drag mode: smoothly glide timeline left/right + gentle pitch tilt vertically
    FCam.FollowPlayhead := False;
    FCam.CenterCell := FCam.CenterCell - (LDx / Max(9.0, 18.0 * FCam.Zoom));
    FCam.TargetCell := FCam.CenterCell;
    FCam.PitchDeg := FCam.PitchDeg + LDy * 0.14;
    EmitHud(True);
  end;

  ClampVoxelCamera(FCam, LMaxCells);
  FDirty := True;
end;

procedure TStudioVoxelLattice3D.HandlePointerUp(const AE: TJSEvent);
var
  LPe: TJSPointerEvent;
  LRect: TJSDOMRect;
  LX, LY, LNow: Double;
  LSel: TVoxelSelection;
begin
  if FCanvas = nil then Exit;
  LPe := TJSPointerEvent(AE);
  LRect := FCanvas.getBoundingClientRect;
  LX := LPe.clientX - LRect.left;
  LY := LPe.clientY - LRect.top;
  try FCanvas.releasePointerCapture(LPe.pointerId); except end;
  RemoveTouch(LPe.pointerId);
  if Length(FTouches) < 2 then FPinchPrevDist := 0.0;

  if LPe.pointerId = FDragPointerId then
  begin
    FDragging := False;
    FDragPointerId := -1;
    if not FDragMoved then
    begin
      LNow := TJSDate.now;
      if (LNow - FLastTapMs) < 300.0 then
      begin
        // Double-tap resets camera cleanly
        FLastTapMs := 0.0;
        ResetCamera;
        Exit;
      end;
      FLastTapMs := LNow;
      if HitTest(LX, LY, LSel) then
      begin
        FSelected := LSel;
        FDirty := True;
        if Assigned(FOnSelect) then FOnSelect(FSelected);
      end
      else
        ClearSelection;
    end;
  end;
end;

procedure TStudioVoxelLattice3D.HandleWheel(const AE: TJSEvent);
var
  LWe: TJSWheelEvent;
  LMaxCells: Double;
begin
  LWe := TJSWheelEvent(AE);
  LWe.preventDefault;
  LMaxCells := Max(16.0, Double(Max(Length(FCells), Length(FBars) * 8)));
  if LWe.deltaY > 0 then
    FCam.Zoom := FCam.Zoom * 0.90
  else
    FCam.Zoom := FCam.Zoom * 1.11;
  ClampVoxelCamera(FCam, LMaxCells);
  FDirty := True;
end;

procedure TStudioVoxelLattice3D.HandleContextMenu(const AE: TJSEvent);
begin
  AE.preventDefault;
end;

procedure TStudioVoxelLattice3D.StepByCells(const ADelta: Integer);
var
  LTarget: Integer;
  LTime: Double;
begin
  if Length(FCells) = 0 then Exit;
  LTarget := Max(0, Min(High(FCells), FPlayCell + ADelta));
  FPlayCell := LTarget;
  FPlayFrac := 0.0;
  LTime := FCells[LTarget].StartSec;
  FPlayTimeSec := LTime;
  FCam.TargetCell := LTarget + 2.0;
  FDirty := True;
  EmitHud(True);
  if Assigned(FOnSeek) then FOnSeek(LTime);
end;

procedure TStudioVoxelLattice3D.SeekToFraction(const AFrac: Double);
var
  LF: Double;
  LIdx: Integer;
begin
  if Length(FCells) = 0 then Exit;
  LF := Max(0.0, Min(1.0, AFrac));
  LIdx := Max(0, Min(High(FCells), Round(LF * High(FCells))));
  FPlayCell := LIdx;
  FPlayFrac := 0.0;
  FPlayTimeSec := FCells[LIdx].StartSec;
  FCam.TargetCell := LIdx + 2.0;
  FDirty := True;
  EmitHud(True);
  if Assigned(FOnSeek) then FOnSeek(FPlayTimeSec);
end;

procedure TStudioVoxelLattice3D.ResetCamera;
var
  LSaveG1, LSaveG2, LSaveG3: Boolean;
  LSaveExplode: Double;
begin
  LSaveG1 := FCam.ShowGraph1;
  LSaveG2 := FCam.ShowGraph2;
  LSaveG3 := FCam.ShowGraph3;
  LSaveExplode := FCam.TargetExplode01;
  FCam := DefaultVoxelCamera;
  FCam.ShowGraph1 := LSaveG1;
  FCam.ShowGraph2 := LSaveG2;
  FCam.ShowGraph3 := LSaveG3;
  FCam.Explode01 := LSaveExplode;
  FCam.TargetExplode01 := LSaveExplode;
  FCam.CenterCell := FPlayCell + 2.5;
  FCam.TargetCell := FCam.CenterCell;
  FDirty := True;
  EmitHud(True);
end;

procedure TStudioVoxelLattice3D.SetDragMode(const AMode: TVoxelDragMode);
begin
  FDragMode := AMode;
  FDirty := True;
  EmitHud(True);
end;

procedure TStudioVoxelLattice3D.ToggleDragMode;
begin
  if FDragMode = vdmPan then SetDragMode(vdmOrbit)
  else SetDragMode(vdmPan);
end;

procedure TStudioVoxelLattice3D.SetFollowPlayhead(const AFollow: Boolean);
begin
  FCam.FollowPlayhead := AFollow;
  if AFollow then FCam.TargetCell := FPlayCell + FPlayFrac + 2.5;
  FDirty := True;
  EmitHud(True);
end;

procedure TStudioVoxelLattice3D.ToggleFollowPlayhead;
begin
  SetFollowPlayhead(not FCam.FollowPlayhead);
end;

procedure TStudioVoxelLattice3D.ToggleExplode;
begin
  if FCam.TargetExplode01 > 0.5 then FCam.TargetExplode01 := 0.0
  else FCam.TargetExplode01 := 1.0;
  FDirty := True;
end;

procedure TStudioVoxelLattice3D.ToggleStratum(const AStratum: Integer);
begin
  case AStratum of
    1: FCam.ShowGraph1 := not FCam.ShowGraph1;
    2: FCam.ShowGraph2 := not FCam.ShowGraph2;
    3: FCam.ShowGraph3 := not FCam.ShowGraph3;
    4: FShowLayer1 := not FShowLayer1;
  end;
  FDirty := True;
  EmitHud(True);
end;

function TStudioVoxelLattice3D.GetSectionBarRange(const ASectionIndex: Integer;
  out AStartBar, AEndBar: Integer): Boolean;
begin
  AStartBar := 0;
  AEndBar := 0;
  if (ASectionIndex < 0) or (ASectionIndex > High(FSections)) then Exit(False);
  AStartBar := FSections[ASectionIndex].StartBar;
  AEndBar := FSections[ASectionIndex].EndBar;
  Result := True;
end;

function TStudioVoxelLattice3D.LookupCellBlameColor(const APart, ACell: Integer): Integer;
var
  LRow: TJSArray;
  LRev: Integer;
begin
  Result := 0;
  if (FBlameCells = nil) or (APart < 0) or (APart >= FBlameCells.Length) then Exit;
  if not isArray(FBlameCells[APart]) then Exit;
  LRow := TJSArray(FBlameCells[APart]);
  if (ACell < 0) or (ACell >= LRow.Length) then Exit;
  if not isNumber(LRow[ACell]) then Exit;
  LRev := Trunc(Double(LRow[ACell]));
  if (LRev <= 0) or (LRev >= Length(FBlameColorByRev)) then Exit;
  Result := FBlameColorByRev[LRev];
end;

procedure TStudioVoxelLattice3D.DrawInpaintSelectionCage(const ACtx: TJSCanvasRenderingContext2D;
  const AOriginX, AOriginY, ABaseScale, AG1BaseZ, AMaxZ: Double);
var
  LX0, LX1, LY0, LY1, LZ0, LZ1: Double;
  P000, P100, P110, P010, P001, P101, P111, P011: TVoxelProjected;
  LHasTarget: Boolean;
  I, LMinP, LMaxP: Integer;
begin
  if (FHighlightStartCell < 0) or (FHighlightEndCell < FHighlightStartCell) then Exit;
  LX0 := Double(FHighlightStartCell);
  LX1 := Double(FHighlightEndCell + 1);
  LHasTarget := False;
  LMinP := 5;
  LMaxP := 0;
  for I := 0 to 5 do
    if FTargetedParts[I] then
    begin
      LHasTarget := True;
      if I < LMinP then LMinP := I;
      if I > LMaxP then LMaxP := I;
    end;
  if LHasTarget then
  begin
    LY0 := Double(LMinP) - 0.44;
    LY1 := Double(LMaxP) + 0.44;
  end
  else
  begin
    LY0 := -0.46;
    LY1 := 5.46;
  end;
  LZ0 := Max(0.05, AG1BaseZ - 0.08);
  LZ1 := Max(AG1BaseZ + 2.6, AMaxZ * 0.86);

  P000 := ProjectVoxelPoint(LX0, LY0, LZ0, FCam, AOriginX, AOriginY, ABaseScale);
  P100 := ProjectVoxelPoint(LX1, LY0, LZ0, FCam, AOriginX, AOriginY, ABaseScale);
  P110 := ProjectVoxelPoint(LX1, LY1, LZ0, FCam, AOriginX, AOriginY, ABaseScale);
  P010 := ProjectVoxelPoint(LX0, LY1, LZ0, FCam, AOriginX, AOriginY, ABaseScale);

  P001 := ProjectVoxelPoint(LX0, LY0, LZ1, FCam, AOriginX, AOriginY, ABaseScale);
  P101 := ProjectVoxelPoint(LX1, LY0, LZ1, FCam, AOriginX, AOriginY, ABaseScale);
  P111 := ProjectVoxelPoint(LX1, LY1, LZ1, FCam, AOriginX, AOriginY, ABaseScale);
  P011 := ProjectVoxelPoint(LX0, LY1, LZ1, FCam, AOriginX, AOriginY, ABaseScale);

  ACtx.save;
  ACtx.fillStyle := 'rgba(34,211,238,0.14)';
  ACtx.beginPath;
  ACtx.moveTo(P000.X, P000.Y);
  ACtx.lineTo(P100.X, P100.Y);
  ACtx.lineTo(P110.X, P110.Y);
  ACtx.lineTo(P010.X, P010.Y);
  ACtx.closePath;
  ACtx.fill;

  ACtx.fillStyle := 'rgba(167,139,250,0.09)';
  ACtx.beginPath;
  ACtx.moveTo(P000.X, P000.Y); ACtx.lineTo(P010.X, P010.Y);
  ACtx.lineTo(P011.X, P011.Y); ACtx.lineTo(P001.X, P001.Y);
  ACtx.closePath; ACtx.fill;
  ACtx.beginPath;
  ACtx.moveTo(P100.X, P100.Y); ACtx.lineTo(P110.X, P110.Y);
  ACtx.lineTo(P111.X, P111.Y); ACtx.lineTo(P101.X, P101.Y);
  ACtx.closePath; ACtx.fill;

  ACtx.strokeStyle := 'rgba(34,211,238,0.85)';
  ACtx.lineWidth := 1.6;
  ACtx.beginPath;
  ACtx.moveTo(P000.X, P000.Y); ACtx.lineTo(P100.X, P100.Y);
  ACtx.lineTo(P110.X, P110.Y); ACtx.lineTo(P010.X, P010.Y); ACtx.closePath;
  ACtx.moveTo(P001.X, P001.Y); ACtx.lineTo(P101.X, P101.Y);
  ACtx.lineTo(P111.X, P111.Y); ACtx.lineTo(P011.X, P011.Y); ACtx.closePath;
  ACtx.moveTo(P000.X, P000.Y); ACtx.lineTo(P001.X, P001.Y);
  ACtx.moveTo(P100.X, P100.Y); ACtx.lineTo(P101.X, P101.Y);
  ACtx.moveTo(P110.X, P110.Y); ACtx.lineTo(P111.X, P111.Y);
  ACtx.moveTo(P010.X, P010.Y); ACtx.lineTo(P011.X, P011.Y);
  ACtx.stroke;
  ACtx.restore;
end;

procedure TStudioVoxelLattice3D.SetHighlightRange(const AStartCell, AEndCell: Integer);
begin
  if (FHighlightStartCell = AStartCell) and (FHighlightEndCell = AEndCell) then Exit;
  FHighlightStartCell := AStartCell;
  FHighlightEndCell := AEndCell;
  FDirty := True;
  Render;
end;

procedure TStudioVoxelLattice3D.SetPartStates(const AMuted, ATargeted: array of Boolean);
var
  I: Integer;
begin
  for I := 0 to 5 do
  begin
    if I <= High(AMuted) then FMutedParts[I] := AMuted[I] else FMutedParts[I] := False;
    if I <= High(ATargeted) then FTargetedParts[I] := ATargeted[I] else FTargetedParts[I] := False;
  end;
  FDirty := True;
  Render;
end;

procedure TStudioVoxelLattice3D.SetBlameData(const ABlameCells, ACommits: TJSArray; const AShow: Boolean);
var
  I, LRev, LCol: Integer;
  LC: TJSObject;
begin
  FBlameCells := ABlameCells;
  FShowBlameOverlay := AShow;
  SetLength(FBlameColorByRev, 0);
  if ACommits <> nil then
  begin
    SetLength(FBlameColorByRev, ACommits.Length + 2);
    for I := 0 to ACommits.Length - 1 do
    begin
      if isObject(ACommits[I]) then
      begin
        LC := TJSObject(ACommits[I]);
        LRev := Trunc(JNum(LC, 'rev_index', I));
        LCol := Trunc(JNum(LC, 'color_index', 0));
        if (LRev >= 0) and (LRev < Length(FBlameColorByRev)) then
          FBlameColorByRev[LRev] := LCol;
      end;
    end;
  end;
  FDirty := True;
  Render;
end;

procedure TStudioVoxelLattice3D.ToggleBlameOverlay;
begin
  FShowBlameOverlay := not FShowBlameOverlay;
  FDirty := True;
  Render;
end;

procedure TStudioVoxelLattice3D.FocusCell(const ACellIndex: Integer);
begin
  FCam.FollowPlayhead := False;
  FCam.TargetCell := Max(0.0, Double(ACellIndex));
  FCam.CenterCell := FCam.TargetCell;
  FDirty := True;
  Render;
end;

procedure TStudioVoxelLattice3D.ClearSelection;
begin
  if FSelected.Kind = vkNone then Exit;
  FSelected := Default(TVoxelSelection);
  FSelected.Kind := vkNone;
  FDirty := True;
  if Assigned(FOnSelect) then FOnSelect(FSelected);
end;

function TStudioVoxelLattice3D.CurrentHud: TVoxelHudSnapshot;
var
  LBarIdx, LClampedBar, LCellsPerBar: Integer;
begin
  Result.CellIndex := FPlayCell;
  Result.TotalCells := Max(Length(FCells), FTotalCells);
  if (Length(FBars) > 0) and (Result.TotalCells > 0) then
  begin
    LCellsPerBar := Max(1, Round(Result.TotalCells / Length(FBars)));
    LBarIdx := FPlayCell div LCellsPerBar;
    Result.BarCount := Length(FBars);
  end
  else
  begin
    LBarIdx := FPlayCell div 8;
    Result.BarCount := Max(1, (Result.TotalCells + 7) div 8);
  end;
  Result.BarIndex := LBarIdx;
  Result.BaseBpm := FBaseBpm;
  Result.BarBpm := FBaseBpm;
  Result.HasGraph2 := FHasGraph2;
  Result.HasGraph3 := FHasGraph3;
  if not FHasGraph2 then
  begin
    Result.FeelLabel := 'fixed (no G2)';
    Result.FeelColor := '#64748b';
    Result.ArcLabel := 'fixed';
    Result.FxLabel := '';
    Result.FxColor := '';
  end
  else
  begin
    Result.FeelLabel := 'steady';
    Result.FeelColor := FeelAccentColor('feel_steady');
    Result.ArcLabel := 'pulse';
    Result.FxLabel := '';
    Result.FxColor := '';
    if Length(FBars) > 0 then
    begin
      LClampedBar := Max(0, Min(High(FBars), LBarIdx));
      Result.BarBpm := FBars[LClampedBar].BarBpm;
      Result.FeelLabel := StringReplace(FBars[LClampedBar].Feel, 'feel_', '', []);
      Result.FeelColor := FeelAccentColor(FBars[LClampedBar].Feel);
      Result.ArcLabel := StringReplace(FBars[LClampedBar].Arc, 'arc_', '', []);
      Result.HasLayer1 := FHasLayer1;
      if FBars[LClampedBar].Section <> '' then
        Result.SectionLabel := FormatSectionShortLabel(FBars[LClampedBar].Section);
      if FArchetypeId <> '' then
        Result.ArchetypeLabel := FArchetypeId + IfThen(FArchetypeLabel <> '', ' · ' + FArchetypeLabel, '');
      if FBars[LClampedBar].FxSpace <> '' then
      begin
        Result.FxLabel := StringReplace(FBars[LClampedBar].FxSpace, 'fx_', '', []);
        Result.FxColor := FxAccentColor(FBars[LClampedBar].FxSpace);
      end;
    end;
  end;
  Result.TimeSec := FPlayTimeSec;
  Result.DurationSec := FDurationSec;
  Result.FollowPlayhead := FCam.FollowPlayhead;
  Result.DragMode := FDragMode;
end;

procedure TStudioVoxelLattice3D.EmitHud(const AForce: Boolean);
var
  LBarIdx, LCellsPerBar: Integer;
begin
  if (Length(FBars) > 0) and (Max(Length(FCells), FTotalCells) > 0) then
    LCellsPerBar := Max(1, Round(Max(Length(FCells), FTotalCells) / Length(FBars)))
  else
    LCellsPerBar := 8;
  LBarIdx := FPlayCell div LCellsPerBar;
  if (not AForce) and (FPlayCell = FLastHudCell) and (LBarIdx = FLastHudBar) and
     (FPlaying = FLastHudPlaying) then
    Exit;
  FLastHudCell := FPlayCell;
  FLastHudBar := LBarIdx;
  FLastHudPlaying := FPlaying;
  if Assigned(FOnHud) then
    FOnHud(CurrentHud);
end;

end.
