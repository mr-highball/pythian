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
unit pythian.wfc.album.art;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc;

const
  WfcAlbumArtGridSize = 4;
  WfcAlbumArtPassCount = 3;

type
  TWfcAlbumArtConfig = record
    SeedKey: String;      // Album/genre/track key for deterministic hashing
    GenreHint: String;    // Optional style/genre hint for subtle palette/motif weights
    KindTag: String;      // 'genre' | 'custom' | 'new' | 'track'
    Variant: Integer;     // 0 = default deterministic cover; 1+ = live reroll variant
    UniquePrefix: String; // Unique SVG id prefix so multiple covers never collide in DOM
  end;

  TWfcAlbumArtResult = record
    Solved: Boolean;
    Seed: TGraphSeed;
    PassCount: Integer;
    GridSize: Integer;
    PaletteName: String;
    FocalCount: Integer;
    MotifCount: Integer;
    AccentCount: Integer;
    ConnectorCount: Integer;
    Summary: String;
    Svg: String;
  end;

function DefaultWfcAlbumArtConfig(const ASeedKey, AGenreHint, AKindTag: String;
  const AVariant: Integer = 0; const AUniquePrefix: String = 'pyw'): TWfcAlbumArtConfig;

{ Generates bespoke vector SVG album cover art via a true 3-pass spatial WFC
  graph (4x4 compositional anchor grid, NOT a pixel grid):
  - Pass 0 ('backdrop'): macro spatial atmosphere, focal hierarchy, flow & framing
  - Pass 1 ('motifs'):   16 reusable vector SVG elements cross-pass constrained by Pass 0
  - Pass 2 ('details'):  8 loose accents, orbital satellites & graph constellation connectors
  Portable across native FPC and pas2js. }
function GenerateWfcAlbumArt(const AConfig: TWfcAlbumArtConfig): TWfcAlbumArtResult;

implementation

uses
  Math,
  StrUtils;

type
  TArtPalette = record
    Name: String;
    Bg0: String;
    Bg1: String;
    Bg2: String;
    Acc1: String;
    Acc2: String;
    Acc3: String;
    Ink: String;
  end;

  TLooseAnchor = record
    X: Integer;
    Y: Integer;
    RotDeg: Integer;
    ScalePct: Integer;
  end;

const
  CPaletteCount = 12;
  CPalettes: array[0..CPaletteCount - 1] of TArtPalette = (
    (Name: 'Aurora Cyan';     Bg0: '#072235'; Bg1: '#0f172a'; Bg2: '#1a1333'; Acc1: '#22d3ee'; Acc2: '#818cf8'; Acc3: '#38bdf8'; Ink: '#e0f2fe'),
    (Name: 'Vapor Sunset';    Bg0: '#31103f'; Bg1: '#1c1230'; Bg2: '#0d1324'; Acc1: '#f472b6'; Acc2: '#fbbf24'; Acc3: '#c084fc'; Ink: '#fce7f3'),
    (Name: 'Lo-Fi Amber';     Bg0: '#331d10'; Bg1: '#1d151e'; Bg2: '#10131c'; Acc1: '#fbbf24'; Acc2: '#fb7185'; Acc3: '#34d399'; Ink: '#fef3c7'),
    (Name: 'Stoner Ember';    Bg0: '#3c111c'; Bg1: '#22121b'; Bg2: '#120e15'; Acc1: '#f97316'; Acc2: '#fb7185'; Acc3: '#facc15'; Ink: '#ffedd5'),
    (Name: 'Emerald Synth';   Bg0: '#072d26'; Bg1: '#0c1e24'; Bg2: '#0b111c'; Acc1: '#34d399'; Acc2: '#22d3ee'; Acc3: '#a3e635'; Ink: '#d1fae5'),
    (Name: 'Midnight Violet'; Bg0: '#211248'; Bg1: '#14122d'; Bg2: '#0b0f1d'; Acc1: '#a78bfa'; Acc2: '#f472b6'; Acc3: '#38bdf8'; Ink: '#ede9fe'),
    (Name: 'Cobalt Prism';    Bg0: '#0b2252'; Bg1: '#0f1830'; Bg2: '#0a0f1e'; Acc1: '#60a5fa'; Acc2: '#22d3ee'; Acc3: '#c084fc'; Ink: '#dbeafe'),
    (Name: 'Copper & Teal';   Bg0: '#301d16'; Bg1: '#132329'; Bg2: '#0b1219'; Acc1: '#fb923c'; Acc2: '#2dd4bf'; Acc3: '#fde047'; Ink: '#ffedd5'),
    (Name: 'Velvet Rose';     Bg0: '#38102d'; Bg1: '#1d1126'; Bg2: '#0f0e19'; Acc1: '#fb7185'; Acc2: '#e879f9'; Acc3: '#38bdf8'; Ink: '#ffe4e6'),
    (Name: 'Arctic Pulse';    Bg0: '#0c273b'; Bg1: '#101d2c'; Bg2: '#0b101a'; Acc1: '#67e8f9'; Acc2: '#93c5fd'; Acc3: '#a7f3d0'; Ink: '#ecfeff'),
    (Name: 'Acid Lime';       Bg0: '#1a2d12'; Bg1: '#102020'; Bg2: '#0a1018'; Acc1: '#a3e635'; Acc2: '#22d3ee'; Acc3: '#fbbf24'; Ink: '#ecfccb'),
    (Name: 'Obsidian Gold';   Bg0: '#2a2112'; Bg1: '#171722'; Bg2: '#0b0d15'; Acc1: '#facc15'; Acc2: '#f59e0b'; Acc3: '#94a3b8'; Ink: '#fef9c3')
  );

  CBackdropTokens: array[0..5] of String = (
    'bg_void', 'bg_nebula', 'bg_focal', 'bg_flow', 'bg_horizon', 'bg_frame'
  );

  CMotifTokens: array[0..15] of String = (
    'm_none', 'm_vinyl_rings', 'm_prism_diamond', 'm_crescent_orb',
    'm_synth_sun', 'm_portal_arch', 'm_wave_ribbon', 'm_eq_pillars',
    'm_chevron_stack', 'm_poly_hex', 'm_quarter_fan', 'm_spiral_bloom',
    'm_wire_globe', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams'
  );

  CDetailTokens: array[0..7] of String = (
    'd_clear', 'd_constellation', 'd_orbit_sat', 'd_halftone',
    'd_spark_star', 'd_tick_arc', 'd_echo_halo', 'd_micro_dust'
  );

function HashKey32(const AStr: String): Cardinal;
var
  I: Integer;
  S: String;
begin
  S := LowerCase(Trim(AStr));
  Result := 2166136261;
  for I := 1 to Length(S) do
  begin
    Result := (Result xor Cardinal(Ord(S[I]))) * 16777619;
    Result := Result and $7FFFFFFF;
  end;
end;

function MixHash(const ASeed, AIndex: Cardinal): Cardinal;
var
  X: Cardinal;
begin
  X := (ASeed xor (AIndex * 2654435761)) and $7FFFFFFF;
  X := ((X xor (X shr 13)) * 1274126177) and $7FFFFFFF;
  Result := (X xor (X shr 16)) and $7FFFFFFF;
end;

function ScaleStr(const APct: Integer): String;
var
  LVal: Integer;
begin
  LVal := Max(35, Min(220, APct));
  Result := IntToStr(LVal div 100) + '.' + Format('%.2d', [LVal mod 100]);
end;

function OpStr(const APct: Integer): String;
var
  LVal: Integer;
begin
  LVal := Max(5, Min(100, APct));
  if LVal >= 100 then Exit('1');
  Result := '0.' + Format('%.2d', [LVal]);
end;

function SelectPaletteIndex(const AConfig: TWfcAlbumArtConfig; const AHash: Cardinal): Integer;
var
  LHint: String;
  LPick: Cardinal;
begin
  if AConfig.Variant > 0 then
    Exit(Integer((AHash + Cardinal(AConfig.Variant) * 5) mod CPaletteCount));

  LHint := LowerCase(Trim(AConfig.GenreHint + ' ' + AConfig.SeedKey));
  LPick := MixHash(AHash, 17);
  if SameText(AConfig.KindTag, 'new') then
  begin
    case LPick mod 3 of
      0: Exit(4); // Emerald Synth
      1: Exit(0); // Aurora Cyan
    else
      Exit(9);    // Arctic Pulse
    end;
  end;
  if (Pos('chill', LHint) > 0) or (Pos('synth', LHint) > 0) or (Pos('dream', LHint) > 0) then
  begin
    case LPick mod 4 of
      0: Exit(0); // Aurora Cyan
      1: Exit(1); // Vapor Sunset
      2: Exit(5); // Midnight Violet
    else
      Exit(6);    // Cobalt Prism
    end;
  end;
  if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or (Pos('jazz', LHint) > 0) then
  begin
    case LPick mod 4 of
      0: Exit(2); // Lo-Fi Amber
      1: Exit(7); // Copper & Teal
      2: Exit(5); // Midnight Violet
    else
      Exit(11);   // Obsidian Gold
    end;
  end;
  if (Pos('rock', LHint) > 0) or (Pos('stoner', LHint) > 0) or (Pos('metal', LHint) > 0) or (Pos('doom', LHint) > 0) then
  begin
    case LPick mod 4 of
      0: Exit(3);  // Stoner Ember
      1: Exit(8);  // Velvet Rose
      2: Exit(11); // Obsidian Gold
    else
      Exit(7);     // Copper & Teal
    end;
  end;
  Result := Integer(AHash mod CPaletteCount);
end;

function DefaultWfcAlbumArtConfig(const ASeedKey, AGenreHint, AKindTag: String;
  const AVariant: Integer; const AUniquePrefix: String): TWfcAlbumArtConfig;
begin
  Result := Default(TWfcAlbumArtConfig);
  Result.SeedKey := ASeedKey;
  Result.GenreHint := AGenreHint;
  Result.KindTag := AKindTag;
  Result.Variant := AVariant;
  if Trim(AUniquePrefix) <> '' then
    Result.UniquePrefix := Trim(AUniquePrefix)
  else
    Result.UniquePrefix := 'pyw';
end;

function BuildArtGraph(const ASeed: TGraphSeed; const AHash: Cardinal): TGraph;
var
  LGraph: TGraph;
  LAllBg, LAllMotifs, LNonEmptyMotifs, LHeroMotifs, LFlowMotifs, LFrameMotifs, LAllDet: TGraphValues;
  I, X, Y, LFocalX, LFocalY, LStyleMode: Integer;
  LWVoid, LWNeb, LWFlow, LWHor, LWFrame: Integer;

  procedure FillArr(out ADst: TGraphValues; const ASrc: array of String);
  var
    K: Integer;
  begin
    SetLength(ADst, Length(ASrc));
    for K := 0 to High(ASrc) do ADst[K] := ASrc[K];
  end;

begin
  LGraph := TGraph.Create;
  try
    LGraph.Seed := ASeed;
    LGraph.Reshape(WfcAlbumArtGridSize, WfcAlbumArtGridSize, 1);
    LGraph.SetWrapAxes(False, False, False);
    LGraph.SetAxisNames('col', 'row', 'depth');

    FillArr(LAllBg, CBackdropTokens);
    FillArr(LAllMotifs, CMotifTokens);
    FillArr(LAllDet, CDetailTokens);

    SetLength(LNonEmptyMotifs, Length(CMotifTokens) - 1);
    for I := 1 to High(CMotifTokens) do LNonEmptyMotifs[I - 1] := CMotifTokens[I];

    FillArr(LHeroMotifs, ['m_vinyl_rings', 'm_prism_diamond', 'm_crescent_orb',
      'm_synth_sun', 'm_portal_arch', 'm_spiral_bloom', 'm_wire_globe']);
    FillArr(LFlowMotifs, ['m_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack',
      'm_quarter_fan', 'm_mountain_ridge', 'm_diag_beams']);
    FillArr(LFrameMotifs, ['m_poly_hex', 'm_cross_reticle', 'm_quarter_fan',
      'm_chevron_stack', 'm_prism_diamond', 'm_portal_arch']);

    // Vary compositional mood cleanly across seeds (minimalist / kinetic / horizon / architectural)
    LStyleMode := Integer(MixHash(AHash, 31) mod 4);
    LWVoid  := 3 + IfThen(LStyleMode = 0, 3, 0);
    LWNeb   := 3 + IfThen(LStyleMode = 1, 2, 0);
    LWFlow  := 3 + IfThen(LStyleMode = 1, 3, 0);
    LWHor   := 2 + IfThen(LStyleMode = 2, 4, 0);
    LWFrame := 2 + IfThen(LStyleMode = 3, 3, 0);

    // =========================================================================
    // PASS 0: BACKDROP (Macro Spatial Composition, Focal Hierarchy & Flow)
    // =========================================================================
    LGraph.CurrentPass := 'backdrop';
    LGraph.PassMode := gpmOverlay;

    // Symmetric 2D adjacency rules so macro zones balance focal weight & negative space:
    // - bg_void harmonizes with everything
    // - bg_focal avoids crowding beside another bg_focal (keeps a crisp focal centerpiece!)
    // - bg_horizon favors horizontal bands (gdEast/gdWest)
    // - bg_flow connects organically into sweeping multi-cell currents
    LGraph.AddValue('bg_void', LWVoid)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllBg);
    LGraph.AddValue('bg_nebula', LWNeb)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], ['bg_void', 'bg_nebula', 'bg_focal', 'bg_flow', 'bg_horizon', 'bg_frame']);
    LGraph.AddValue('bg_focal', 2)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], ['bg_void', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_frame']);
    LGraph.AddValue('bg_flow', LWFlow)
      .NewRule([gdEast, gdWest], ['bg_flow', 'bg_void', 'bg_nebula', 'bg_focal', 'bg_horizon', 'bg_frame'])
      .NewRule([gdNorth, gdSouth], ['bg_flow', 'bg_void', 'bg_nebula', 'bg_focal', 'bg_frame']);
    LGraph.AddValue('bg_horizon', LWHor)
      .NewRule([gdEast, gdWest], ['bg_horizon', 'bg_void', 'bg_nebula', 'bg_focal', 'bg_flow', 'bg_frame'])
      .NewRule([gdNorth, gdSouth], ['bg_void', 'bg_nebula', 'bg_focal', 'bg_frame']);
    LGraph.AddValue('bg_frame', LWFrame)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], ['bg_void', 'bg_nebula', 'bg_focal', 'bg_flow', 'bg_horizon', 'bg_frame']);

    // Spatial domain shaping:
    // - Frame anchors live on the outer perimeter
    // - Focal heroes stay inside the balanced central 2x2 composition core (1..2, 1..2)
    // - Horizon strata prefer the middle/lower rows (y >= 1)
    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
      begin
        if (X >= 1) and (X <= 2) and (Y >= 1) and (Y <= 2) then
          LGraph.SetAllowedValues(X, Y, 0, ['bg_focal', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_void'])
        else if Y = 0 then
          LGraph.SetAllowedValues(X, Y, 0, ['bg_frame', 'bg_nebula', 'bg_flow', 'bg_void'])
        else
          LGraph.SetAllowedValues(X, Y, 0, ['bg_frame', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_void']);
      end;

    // Guarantee at least one hero focal anchor inside the central 2x2 core
    LFocalX := 1 + Integer(MixHash(AHash, 53) mod 2);
    LFocalY := 1 + Integer(MixHash(AHash, 71) mod 2);
    LGraph.SetAllowedValues(LFocalX, LFocalY, 0, ['bg_focal']);

    // =========================================================================
    // PASS 1: MOTIFS (16 Reusable SVG Vector Shapes Cross-Pass Constrained)
    // =========================================================================
    LGraph.SwitchToPass('motifs');
    LGraph.PassMode := gpmOverlay;

    // Cross-pass RequireFromPassAt('backdrop', ...) links macro composition to motif families,
    // while spatial NewRule adjacency forbids identical hero clutter and encourages rhythmic flow.
    // Generous m_none weight preserves gallery-clean negative space around the hero focal centerpiece.
    LGraph.AddValue('m_none', 12 + IfThen(LStyleMode = 0, 5, 0))
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_void', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    // --- Hero Focal Motifs (never repeat identically adjacent to each other) ---
    LGraph.AddValue('m_vinyl_rings', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack', 'm_poly_hex',
         'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams', 'm_prism_diamond', 'm_crescent_orb']);

    LGraph.AddValue('m_prism_diamond', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_frame', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_vinyl_rings', 'm_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack',
         'm_poly_hex', 'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams', 'm_portal_arch']);

    LGraph.AddValue('m_crescent_orb', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_vinyl_rings', 'm_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack',
         'm_poly_hex', 'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams', 'm_spiral_bloom']);

    LGraph.AddValue('m_synth_sun', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack', 'm_poly_hex',
         'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams', 'm_portal_arch', 'm_wire_globe']);

    LGraph.AddValue('m_portal_arch', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_frame', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_prism_diamond', 'm_synth_sun', 'm_wave_ribbon', 'm_eq_pillars',
         'm_chevron_stack', 'm_poly_hex', 'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams']);

    LGraph.AddValue('m_spiral_bloom', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_crescent_orb', 'm_wave_ribbon', 'm_eq_pillars', 'm_chevron_stack',
         'm_poly_hex', 'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams', 'm_wire_globe']);

    LGraph.AddValue('m_wire_globe', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['m_none', 'm_synth_sun', 'm_spiral_bloom', 'm_wave_ribbon', 'm_eq_pillars',
         'm_chevron_stack', 'm_poly_hex', 'm_quarter_fan', 'm_mountain_ridge', 'm_cross_reticle', 'm_diag_beams']);

    // --- Kinetic / Landscape / Architectural Motifs (broad symmetric compatibility) ---
    LGraph.AddValue('m_wave_ribbon', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_flow', 'bg_horizon', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_eq_pillars', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_horizon', 'bg_flow', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_chevron_stack', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_flow', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_poly_hex', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_nebula', 'bg_void'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_quarter_fan', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_flow'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_mountain_ridge', 4)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_cross_reticle', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_void'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    LGraph.AddValue('m_diag_beams', 3)
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_flow', 'bg_nebula'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
        LGraph.SetAllowedValues(X, Y, 0, LAllMotifs);

    // =========================================================================
    // PASS 2: DETAILS (Loose Accents, Satellites & Graph Connectors)
    // =========================================================================
    LGraph.SwitchToPass('details');
    LGraph.PassMode := gpmOverlay;

    LGraph.AddValue('d_clear', 11)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);

    LGraph.AddValue('d_constellation', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LNonEmptyMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_spark_star', 'd_micro_dust', 'd_orbit_sat', 'd_tick_arc', 'd_halftone', 'd_echo_halo']);

    LGraph.AddValue('d_orbit_sat', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LHeroMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_spark_star', 'd_micro_dust', 'd_tick_arc', 'd_halftone', 'd_echo_halo']);

    LGraph.AddValue('d_halftone', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), ['m_none', 'm_quarter_fan', 'm_mountain_ridge', 'm_synth_sun', 'm_diag_beams', 'm_poly_hex'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_orbit_sat', 'd_spark_star', 'd_tick_arc', 'd_echo_halo', 'd_micro_dust']);

    LGraph.AddValue('d_spark_star', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_orbit_sat', 'd_halftone', 'd_tick_arc', 'd_echo_halo', 'd_micro_dust']);

    LGraph.AddValue('d_tick_arc', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LFrameMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_orbit_sat', 'd_halftone', 'd_spark_star', 'd_echo_halo', 'd_micro_dust']);

    LGraph.AddValue('d_echo_halo', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LHeroMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_orbit_sat', 'd_halftone', 'd_spark_star', 'd_tick_arc', 'd_micro_dust']);

    LGraph.AddValue('d_micro_dust', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), ['m_none', 'm_wave_ribbon', 'm_crescent_orb', 'm_diag_beams', 'm_cross_reticle', 'm_spiral_bloom'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest],
        ['d_clear', 'd_constellation', 'd_orbit_sat', 'd_halftone', 'd_spark_star', 'd_tick_arc', 'd_echo_halo', 'd_micro_dust']);

    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
        LGraph.SetAllowedValues(X, Y, 0, LAllDet);

    Result := LGraph;
  except
    LGraph.Free;
    raise;
  end;
end;

function BuildReusableDefs(const APrefix: String; const APal: TArtPalette;
  const AGradAngleIdx: Integer; const AUsedTokens: String): String;
var
  LX1, LY1, LX2, LY2: String;
  function Need(const ATok: String): Boolean;
  begin
    Result := Pos('|' + ATok + '|', AUsedTokens) > 0;
  end;
begin
  case AGradAngleIdx mod 4 of
    0: begin LX1:='0%';   LY1:='0%';   LX2:='100%'; LY2:='100%'; end;
    1: begin LX1:='100%'; LY1:='0%';   LX2:='0%';   LY2:='100%'; end;
    2: begin LX1:='15%';  LY1:='0%';   LX2:='85%';  LY2:='100%'; end;
  else
       begin LX1:='0%';   LY1:='20%';  LX2:='100%'; LY2:='80%';  end;
  end;

  // Reusable SVG <defs> library: gradients + only the referenced modular primitives & detail stamps
  Result :=
    '<defs>' +
    '<linearGradient id="' + APrefix + '_bg" x1="' + LX1 + '" y1="' + LY1 + '" x2="' + LX2 + '" y2="' + LY2 + '">' +
      '<stop offset="0%" stop-color="' + APal.Bg0 + '"/>' +
      '<stop offset="52%" stop-color="' + APal.Bg1 + '"/>' +
      '<stop offset="100%" stop-color="' + APal.Bg2 + '"/>' +
    '</linearGradient>' +
    '<linearGradient id="' + APrefix + '_ga" x1="0%" y1="0%" x2="100%" y2="100%">' +
      '<stop offset="0%" stop-color="' + APal.Acc1 + '"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc2 + '"/>' +
    '</linearGradient>' +
    '<linearGradient id="' + APrefix + '_gb" x1="0%" y1="100%" x2="100%" y2="0%">' +
      '<stop offset="0%" stop-color="' + APal.Acc2 + '"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc3 + '"/>' +
    '</linearGradient>' +
    '<radialGradient id="' + APrefix + '_glow1" cx="50%" cy="50%" r="50%">' +
      '<stop offset="0%" stop-color="' + APal.Acc1 + '" stop-opacity="0.36"/>' +
      '<stop offset="60%" stop-color="' + APal.Acc2 + '" stop-opacity="0.12"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc2 + '" stop-opacity="0"/>' +
    '</radialGradient>' +
    '<radialGradient id="' + APrefix + '_glow2" cx="50%" cy="50%" r="50%">' +
      '<stop offset="0%" stop-color="' + APal.Acc2 + '" stop-opacity="0.32"/>' +
      '<stop offset="65%" stop-color="' + APal.Acc3 + '" stop-opacity="0.10"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc3 + '" stop-opacity="0"/>' +
    '</radialGradient>';

  if Need('m_vinyl_rings') then
    Result := Result +
      '<g id="' + APrefix + '_m_vinyl_rings">' +
        '<circle cx="0" cy="0" r="46" fill="none" stroke="' + APal.Acc1 + '" stroke-opacity="0.28" stroke-width="1.8"/>' +
        '<circle cx="0" cy="0" r="35" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.54" stroke-width="2.2"/>' +
        '<circle cx="0" cy="0" r="24" fill="none" stroke="url(#' + APrefix + '_ga)" stroke-opacity="0.88" stroke-width="2.6"/>' +
        '<circle cx="0" cy="0" r="13" fill="' + APal.Acc1 + '" fill-opacity="0.24" stroke="' + APal.Ink + '" stroke-opacity="0.58" stroke-width="1.2"/>' +
        '<circle cx="0" cy="0" r="5.5" fill="' + APal.Acc1 + '"/>' +
      '</g>';

  if Need('m_prism_diamond') then
    Result := Result +
      '<g id="' + APrefix + '_m_prism_diamond">' +
        '<polygon points="0,-46 46,0 0,46 -46,0" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.42" stroke-width="2"/>' +
        '<polygon points="0,-32 32,0 0,32 -32,0" fill="url(#' + APrefix + '_ga)" fill-opacity="0.20" stroke="url(#' + APrefix + '_ga)" stroke-width="2.4"/>' +
        '<polygon points="0,-32 32,0 0,0" fill="' + APal.Ink + '" fill-opacity="0.16"/>' +
        '<polygon points="0,-16 16,0 0,16 -16,0" fill="' + APal.Acc1 + '" fill-opacity="0.88"/>' +
      '</g>';

  if Need('m_crescent_orb') then
    Result := Result +
      '<g id="' + APrefix + '_m_crescent_orb">' +
        '<circle cx="0" cy="0" r="36" fill="url(#' + APrefix + '_ga)" fill-opacity="0.90"/>' +
        '<circle cx="13" cy="-9" r="31" fill="' + APal.Bg1 + '" fill-opacity="0.96"/>' +
        '<circle cx="18" cy="-14" r="7" fill="' + APal.Acc3 + '" fill-opacity="0.88"/>' +
        '<circle cx="0" cy="0" r="44" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.34" stroke-width="1.4" stroke-dasharray="5 5"/>' +
      '</g>';

  if Need('m_synth_sun') then
    Result := Result +
      '<g id="' + APrefix + '_m_synth_sun">' +
        '<path d="M-38,0 A38,38 0 0,1 38,0 Z" fill="url(#' + APrefix + '_gb)" fill-opacity="0.92"/>' +
        '<rect x="-36" y="4" width="72" height="6" rx="2" fill="url(#' + APrefix + '_ga)" fill-opacity="0.84"/>' +
        '<rect x="-32" y="14" width="64" height="5" rx="2" fill="' + APal.Acc2 + '" fill-opacity="0.70"/>' +
        '<rect x="-24" y="23" width="48" height="4" rx="2" fill="' + APal.Acc1 + '" fill-opacity="0.54"/>' +
        '<rect x="-14" y="31" width="28" height="3" rx="1.5" fill="' + APal.Acc3 + '" fill-opacity="0.42"/>' +
      '</g>';

  if Need('m_portal_arch') then
    Result := Result +
      '<g id="' + APrefix + '_m_portal_arch">' +
        '<path d="M-28,36 L-28,-8 A28,28 0 0,1 28,-8 L28,36 Z" fill="url(#' + APrefix + '_ga)" fill-opacity="0.18" stroke="url(#' + APrefix + '_ga)" stroke-width="2.4"/>' +
        '<path d="M-16,36 L-16,-4 A16,16 0 0,1 16,-4 L16,36" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.74" stroke-width="2"/>' +
        '<circle cx="0" cy="-6" r="5" fill="' + APal.Ink + '" fill-opacity="0.84"/>' +
        '<line x1="-34" y1="36" x2="34" y2="36" stroke="' + APal.Acc2 + '" stroke-opacity="0.65" stroke-width="2"/>' +
      '</g>';

  if Need('m_wave_ribbon') then
    Result := Result +
      '<g id="' + APrefix + '_m_wave_ribbon">' +
        '<path d="M-46,8 Q-22,-22 0,0 T46,-6" fill="none" stroke="url(#' + APrefix + '_ga)" stroke-width="3.4" stroke-linecap="round"/>' +
        '<path d="M-46,18 Q-20,-8 4,10 T46,6" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.58" stroke-width="2.0" stroke-linecap="round"/>' +
        '<circle cx="-22" cy="-7" r="3" fill="' + APal.Ink + '" fill-opacity="0.78"/>' +
        '<circle cx="24" cy="4" r="3" fill="' + APal.Acc1 + '"/>' +
      '</g>';

  if Need('m_eq_pillars') then
    Result := Result +
      '<g id="' + APrefix + '_m_eq_pillars">' +
        '<rect x="-26" y="-8" width="7" height="32" rx="3.5" fill="' + APal.Acc2 + '" fill-opacity="0.55"/>' +
        '<rect x="-15" y="-26" width="7" height="50" rx="3.5" fill="' + APal.Acc1 + '" fill-opacity="0.86"/>' +
        '<rect x="-4" y="-16" width="7" height="40" rx="3.5" fill="' + APal.Acc3 + '" fill-opacity="0.72"/>' +
        '<rect x="7" y="-32" width="7" height="56" rx="3.5" fill="url(#' + APrefix + '_ga)" fill-opacity="0.92"/>' +
        '<rect x="18" y="-12" width="7" height="36" rx="3.5" fill="' + APal.Acc2 + '" fill-opacity="0.62"/>' +
      '</g>';

  if Need('m_chevron_stack') then
    Result := Result +
      '<g id="' + APrefix + '_m_chevron_stack">' +
        '<polyline points="-22,-18 0,-34 22,-18" fill="none" stroke="' + APal.Acc1 + '" stroke-width="3.0" stroke-linecap="round" stroke-linejoin="round"/>' +
        '<polyline points="-22,-2 0,-18 22,-2" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.80" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>' +
        '<polyline points="-22,14 0,-2 22,14" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.55" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round"/>' +
      '</g>';

  if Need('m_poly_hex') then
    Result := Result +
      '<g id="' + APrefix + '_m_poly_hex">' +
        '<polygon points="0,-32 28,-16 28,16 0,32 -28,16 -28,-16" fill="' + APal.Acc2 + '" fill-opacity="0.12" stroke="url(#' + APrefix + '_ga)" stroke-width="2.0"/>' +
        '<polygon points="0,-18 16,-9 16,9 0,18 -16,9 -16,-9" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.65" stroke-width="1.5"/>' +
        '<line x1="0" y1="-32" x2="0" y2="32" stroke="' + APal.Ink + '" stroke-opacity="0.22" stroke-width="1.2"/>' +
        '<circle cx="0" cy="0" r="4" fill="' + APal.Acc1 + '"/>' +
      '</g>';

  if Need('m_quarter_fan') then
    Result := Result +
      '<g id="' + APrefix + '_m_quarter_fan">' +
        '<path d="M-28,28 L-28,-28 A56,56 0 0,1 28,28 Z" fill="url(#' + APrefix + '_gb)" fill-opacity="0.18" stroke="' + APal.Acc1 + '" stroke-opacity="0.70" stroke-width="2"/>' +
        '<path d="M-28,28 A38,38 0 0,1 10,28" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.62" stroke-width="1.8"/>' +
        '<path d="M-28,-10 A38,38 0 0,1 10,28" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.78" stroke-width="2.0"/>' +
      '</g>';

  if Need('m_spiral_bloom') then
    Result := Result +
      '<g id="' + APrefix + '_m_spiral_bloom">' +
        '<ellipse cx="0" cy="0" rx="38" ry="12" fill="none" stroke="' + APal.Acc1 + '" stroke-opacity="0.78" stroke-width="1.8"/>' +
        '<ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(45)" fill="none" stroke="' + APal.Acc2 + '" stroke-opacity="0.65" stroke-width="1.8"/>' +
        '<ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(90)" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.75" stroke-width="1.8"/>' +
        '<ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(135)" fill="none" stroke="' + APal.Ink + '" stroke-opacity="0.45" stroke-width="1.4"/>' +
        '<circle cx="0" cy="0" r="7" fill="url(#' + APrefix + '_ga)"/>' +
      '</g>';

  if Need('m_wire_globe') then
    Result := Result +
      '<g id="' + APrefix + '_m_wire_globe">' +
        '<circle cx="0" cy="0" r="34" fill="' + APal.Acc2 + '" fill-opacity="0.12" stroke="url(#' + APrefix + '_ga)" stroke-width="2.2"/>' +
        '<ellipse cx="0" cy="0" rx="18" ry="34" fill="none" stroke="' + APal.Acc1 + '" stroke-opacity="0.65" stroke-width="1.5"/>' +
        '<ellipse cx="0" cy="0" rx="34" ry="13" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.65" stroke-width="1.5"/>' +
        '<line x1="-34" y1="0" x2="34" y2="0" stroke="' + APal.Ink + '" stroke-opacity="0.42" stroke-width="1.2"/>' +
      '</g>';

  if Need('m_mountain_ridge') then
    Result := Result +
      '<g id="' + APrefix + '_m_mountain_ridge">' +
        '<polygon points="-44,24 -14,-20 14,24" fill="url(#' + APrefix + '_ga)" fill-opacity="0.26" stroke="' + APal.Acc1 + '" stroke-opacity="0.76" stroke-width="1.8"/>' +
        '<polygon points="-10,24 18,-28 46,24" fill="url(#' + APrefix + '_gb)" fill-opacity="0.32" stroke="' + APal.Acc2 + '" stroke-opacity="0.84" stroke-width="2"/>' +
        '<line x1="18" y1="-28" x2="18" y2="24" stroke="' + APal.Ink + '" stroke-opacity="0.32" stroke-width="1.2"/>' +
      '</g>';

  if Need('m_cross_reticle') then
    Result := Result +
      '<g id="' + APrefix + '_m_cross_reticle">' +
        '<circle cx="0" cy="0" r="20" fill="none" stroke="' + APal.Acc3 + '" stroke-opacity="0.62" stroke-width="1.6"/>' +
        '<line x1="-30" y1="0" x2="-10" y2="0" stroke="' + APal.Acc1 + '" stroke-width="1.8"/>' +
        '<line x1="10" y1="0" x2="30" y2="0" stroke="' + APal.Acc1 + '" stroke-width="1.8"/>' +
        '<line x1="0" y1="-30" x2="0" y2="-10" stroke="' + APal.Acc2 + '" stroke-width="1.8"/>' +
        '<line x1="0" y1="10" x2="0" y2="30" stroke="' + APal.Acc2 + '" stroke-width="1.8"/>' +
        '<circle cx="0" cy="0" r="3" fill="' + APal.Ink + '"/>' +
      '</g>';

  if Need('m_diag_beams') then
    Result := Result +
      '<g id="' + APrefix + '_m_diag_beams">' +
        '<polygon points="-36,34 10,-36 26,-36 -20,34" fill="url(#' + APrefix + '_ga)" fill-opacity="0.22"/>' +
        '<polygon points="-12,34 34,-36 42,-36 -4,34" fill="' + APal.Acc3 + '" fill-opacity="0.16"/>' +
        '<line x1="-28" y1="34" x2="18" y2="-36" stroke="' + APal.Ink + '" stroke-opacity="0.42" stroke-width="1.4"/>' +
      '</g>';

  if Need('d_spark_star') then
    Result := Result +
      '<g id="' + APrefix + '_d_spark">' +
        '<path d="M0,-12 L2.8,-2.8 L12,0 L2.8,2.8 L0,12 L-2.8,2.8 L-12,0 L-2.8,-2.8 Z" fill="' + APal.Ink + '" fill-opacity="0.90"/>' +
      '</g>';

  if Need('d_halftone') then
    Result := Result +
      '<g id="' + APrefix + '_d_halftone">' +
        '<circle cx="-12" cy="-12" r="2" fill="' + APal.Acc3 + '" fill-opacity="0.45"/>' +
        '<circle cx="0" cy="-12" r="2.2" fill="' + APal.Acc1 + '" fill-opacity="0.55"/>' +
        '<circle cx="12" cy="-12" r="1.8" fill="' + APal.Acc2 + '" fill-opacity="0.40"/>' +
        '<circle cx="-12" cy="0" r="2.2" fill="' + APal.Acc1 + '" fill-opacity="0.50"/>' +
        '<circle cx="0" cy="0" r="2.6" fill="' + APal.Ink + '" fill-opacity="0.60"/>' +
        '<circle cx="12" cy="0" r="2" fill="' + APal.Acc3 + '" fill-opacity="0.45"/>' +
        '<circle cx="-12" cy="12" r="1.8" fill="' + APal.Acc2 + '" fill-opacity="0.40"/>' +
        '<circle cx="0" cy="12" r="2" fill="' + APal.Acc1 + '" fill-opacity="0.48"/>' +
        '<circle cx="12" cy="12" r="1.5" fill="' + APal.Acc3 + '" fill-opacity="0.35"/>' +
      '</g>';

  if Need('d_tick_arc') then
    Result := Result +
      '<g id="' + APrefix + '_d_ticks">' +
        '<path d="M-16,-16 L-6,-16 M-16,-16 L-16,-6" stroke="' + APal.Ink + '" stroke-opacity="0.60" stroke-width="1.8" stroke-linecap="round"/>' +
        '<circle cx="-10" cy="-10" r="1.8" fill="' + APal.Acc1 + '"/>' +
      '</g>';

  if Need('d_orbit_sat') then
    Result := Result +
      '<g id="' + APrefix + '_d_orbit">' +
        '<ellipse cx="0" cy="0" rx="48" ry="18" fill="none" stroke="' + APal.Ink + '" stroke-opacity="0.35" stroke-width="1.3" stroke-dasharray="3 4"/>' +
        '<circle cx="44" cy="-7" r="4.5" fill="' + APal.Acc3 + '"/>' +
        '<circle cx="-36" cy="12" r="2.8" fill="' + APal.Acc1 + '" fill-opacity="0.85"/>' +
      '</g>';

  if Need('d_micro_dust') then
    Result := Result +
      '<g id="' + APrefix + '_d_dust">' +
        '<circle cx="-18" cy="-10" r="1.6" fill="' + APal.Ink + '" fill-opacity="0.55"/>' +
        '<circle cx="14" cy="-18" r="1.2" fill="' + APal.Acc1 + '" fill-opacity="0.70"/>' +
        '<circle cx="20" cy="12" r="1.8" fill="' + APal.Acc3 + '" fill-opacity="0.60"/>' +
        '<circle cx="-12" cy="18" r="1.2" fill="' + APal.Acc2 + '" fill-opacity="0.65"/>' +
        '<circle cx="3" cy="-4" r="1.0" fill="' + APal.Ink + '" fill-opacity="0.45"/>' +
      '</g>';

  Result := Result + '</defs>';
end;

function GenerateWfcAlbumArt(const AConfig: TWfcAlbumArtConfig): TWfcAlbumArtResult;
var
  LHash: Cardinal;
  LSeed: TGraphSeed;
  LPalIdx: Integer;
  LPal: TArtPalette;
  LGraph: TGraph;
  LOptions: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  LBgGrid, LMotifGrid, LDetGrid: array[0..WfcAlbumArtGridSize - 1, 0..WfcAlbumArtGridSize - 1] of String;
  LAnchors: array[0..WfcAlbumArtGridSize - 1, 0..WfcAlbumArtGridSize - 1] of TLooseAnchor;
  X, Y, LX, LY, LRot, LScale, LOp, LR: Integer;
  LHc: Cardinal;
  LPrefix, LTokBg, LTokM, LTokD, LUsedTokens: String;
  LLayerBg, LLayerFlow, LLayerHero, LLayerDet, LBadge: String;
begin
  Result := Default(TWfcAlbumArtResult);
  Result.PassCount := WfcAlbumArtPassCount;
  Result.GridSize := WfcAlbumArtGridSize;

  LHash := HashKey32(AConfig.SeedKey + '|' + AConfig.KindTag + '|' + IntToStr(AConfig.Variant));
  LSeed := TGraphSeed(Max(1, Integer((LHash mod 2147483000) + 1)));
  Result.Seed := LSeed;

  LPalIdx := SelectPaletteIndex(AConfig, LHash);
  LPal := CPalettes[LPalIdx];
  Result.PaletteName := LPal.Name;

  LPrefix := AConfig.UniquePrefix;
  if LPrefix = '' then LPrefix := 'pyw';

  LGraph := BuildArtGraph(LSeed, LHash);
  try
    LOptions := DefaultGraphSolveOptions;
    LOptions.MaxBacktracks := 256;
    Result.Solved := LGraph.TrySolve(LOptions, LReport);

    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
      begin
        if Result.Solved then
        begin
          LBgGrid[X, Y]    := LGraph.PassGraph[0].Entry[X, Y, 0].Value;
          LMotifGrid[X, Y] := LGraph.PassGraph[1].Entry[X, Y, 0].Value;
          LDetGrid[X, Y]   := LGraph.PassGraph[2].Entry[X, Y, 0].Value;
        end
        else
        begin
          // Safe deterministic fallback if a pathological seed ever exceeds backtracks
          if (X = 1) and (Y = 1) then
          begin
            LBgGrid[X, Y] := 'bg_focal';
            LMotifGrid[X, Y] := 'm_vinyl_rings';
            LDetGrid[X, Y] := 'd_orbit_sat';
          end
          else
          begin
            LBgGrid[X, Y] := 'bg_void';
            LMotifGrid[X, Y] := 'm_none';
            LDetGrid[X, Y] := 'd_clear';
          end;
        end;

        // Compute loose organic anchor coordinates across the 240x240 composition canvas
        LHc := MixHash(LHash, Cardinal(Y * 13 + X * 37 + 7));
        LX := 34 + X * 57 + (Integer(LHc mod 25) - 12);
        LY := 34 + Y * 57 + (Integer((LHc shr 5) mod 25) - 12);
        if LBgGrid[X, Y] = 'bg_focal' then
        begin
          // Pull hero focal gently toward balanced center-thirds
          LX := (LX * 2 + 120) div 3;
          LY := (LY * 2 + 120) div 3;
        end;
        LAnchors[X, Y].X := Max(22, Min(218, LX));
        LAnchors[X, Y].Y := Max(22, Min(218, LY));
        LAnchors[X, Y].RotDeg := (Integer((LHc shr 10) mod 9) - 4) * 15;
        LAnchors[X, Y].ScalePct := 68 + Integer((LHc shr 14) mod 44);
      end;
  finally
    LGraph.Free;
  end;

  LLayerBg := '';
  LLayerFlow := '';
  LLayerHero := '';
  LLayerDet := '';
  LUsedTokens := '|';

  // ---------------- RENDER PASS 0: MACRO ATMOSPHERE & STRATA ----------------
  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokBg := LBgGrid[X, Y];
      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LHc := MixHash(LHash, Cardinal(100 + Y * 7 + X));

      if LTokBg = 'bg_focal' then
      begin
        Inc(Result.FocalCount);
        LR := 88 + Integer(LHc mod 26);
        LLayerBg := LLayerBg +
          '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="' + IntToStr(LR) +
          '" fill="url(#' + LPrefix + '_glow1)"/>';
      end
      else if LTokBg = 'bg_nebula' then
      begin
        LR := 64 + Integer(LHc mod 34);
        LLayerBg := LLayerBg +
          '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="' + IntToStr(LR) +
          '" fill="url(#' + LPrefix + IfThen((LHc and 1) = 0, '_glow2', '_glow1') + ')"/>';
      end
      else if LTokBg = 'bg_horizon' then
      begin
        LLayerBg := LLayerBg +
          '<rect x="0" y="' + IntToStr(Max(40, LY - 12)) + '" width="240" height="' +
          IntToStr(28 + Integer(LHc mod 28)) + '" fill="' + LPal.Acc2 + '" fill-opacity="0.06"/>' +
          '<line x1="0" y1="' + IntToStr(LY) + '" x2="240" y2="' + IntToStr(LY) +
          '" stroke="' + LPal.Acc1 + '" stroke-opacity="0.14" stroke-width="1"/>';
      end
      else if LTokBg = 'bg_flow' then
      begin
        LLayerBg := LLayerBg +
          '<path d="M-20,' + IntToStr(LY + 22) + ' Q' + IntToStr(LX) + ',' + IntToStr(LY - 26) +
          ' 260,' + IntToStr(LY + 6) + '" fill="none" stroke="' + LPal.Acc3 +
          '" stroke-opacity="0.10" stroke-width="' + IntToStr(8 + Integer(LHc mod 14)) + '"/>';
      end
      else if LTokBg = 'bg_frame' then
      begin
        LLayerBg := LLayerBg +
          '<rect x="' + IntToStr(LX - 26) + '" y="' + IntToStr(LY - 26) +
          '" width="52" height="52" rx="8" fill="none" stroke="' + LPal.Ink +
          '" stroke-opacity="0.08" stroke-width="1.2"/>';
      end;
    end;

  // ---------------- RENDER PASS 1: REUSABLE SVG MOTIFS ----------------
  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokM := LMotifGrid[X, Y];
      if LTokM = 'm_none' then Continue;
      Inc(Result.MotifCount);
      if Pos('|' + LTokM + '|', LUsedTokens) = 0 then
        LUsedTokens := LUsedTokens + LTokM + '|';

      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LRot := LAnchors[X, Y].RotDeg;
      LScale := LAnchors[X, Y].ScalePct;
      LOp := 72;

      // Hero focal zone elements scale generously as the unmistakable centerpiece!
      if LBgGrid[X, Y] = 'bg_focal' then
      begin
        LScale := 134 + (LScale mod 38);
        LOp := 98;
        if (LTokM = 'm_synth_sun') or (LTokM = 'm_portal_arch') or (LTokM = 'm_eq_pillars') then
          LRot := 0
        else
          LRot := (LRot div 3);
      end
      else
      begin
        // Keep horizon/landscape/bars upright while letting rings, fans, diamonds, beams rotate freely
        if (LTokM = 'm_synth_sun') or (LTokM = 'm_portal_arch') or
           (LTokM = 'm_eq_pillars') or (LTokM = 'm_mountain_ridge') then
          LRot := 0
        else if LTokM = 'm_quarter_fan' then
          LRot := ((X + Y) mod 4) * 90;
        LScale := Max(48, Min(92, LScale - 10));
        LOp := 46 + (LScale mod 28);
      end;

      // Cross-cell wave ribbon bridge when horizontally adjacent cells share m_wave_ribbon!
      if (LTokM = 'm_wave_ribbon') and (X < WfcAlbumArtGridSize - 1) and
         (LMotifGrid[X + 1, Y] = 'm_wave_ribbon') then
      begin
        LLayerFlow := LLayerFlow +
          '<path d="M' + IntToStr(LX) + ',' + IntToStr(LY) +
          ' C' + IntToStr(LX + 24) + ',' + IntToStr(LY - 24) +
          ' ' + IntToStr(LAnchors[X + 1, Y].X - 24) + ',' + IntToStr(LAnchors[X + 1, Y].Y + 24) +
          ' ' + IntToStr(LAnchors[X + 1, Y].X) + ',' + IntToStr(LAnchors[X + 1, Y].Y) +
          '" fill="none" stroke="url(#' + LPrefix + '_ga)" stroke-opacity="0.65" stroke-width="2.6" stroke-linecap="round"/>';
      end;

      if LBgGrid[X, Y] = 'bg_focal' then
        LLayerHero := LLayerHero +
          '<use href="#' + LPrefix + '_' + LTokM + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')" opacity="' + OpStr(LOp) + '"/>'
      else
        LLayerFlow := LLayerFlow +
          '<use href="#' + LPrefix + '_' + LTokM + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')" opacity="' + OpStr(LOp) + '"/>';
    end;

  // ---------------- RENDER PASS 2: LOOSE DETAILS & GRAPH CONNECTORS ----------------
  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokD := LDetGrid[X, Y];
      if LTokD = 'd_clear' then Continue;
      Inc(Result.AccentCount);
      if Pos('|' + LTokD + '|', LUsedTokens) = 0 then
        LUsedTokens := LUsedTokens + LTokD + '|';

      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LHc := MixHash(LHash, Cardinal(300 + Y * 11 + X * 5));

      if LTokD = 'd_constellation' then
      begin
        // Draw crisp graph edges to neighboring non-empty Pass 1 motif cells!
        if (X < WfcAlbumArtGridSize - 1) and (LMotifGrid[X + 1, Y] <> 'm_none') then
        begin
          Inc(Result.ConnectorCount);
          LLayerDet := LLayerDet +
            '<line x1="' + IntToStr(LX) + '" y1="' + IntToStr(LY) +
            '" x2="' + IntToStr(LAnchors[X + 1, Y].X) + '" y2="' + IntToStr(LAnchors[X + 1, Y].Y) +
            '" stroke="' + LPal.Ink + '" stroke-opacity="0.28" stroke-width="1.2" stroke-dasharray="3 3"/>';
        end;
        if (Y < WfcAlbumArtGridSize - 1) and (LMotifGrid[X, Y + 1] <> 'm_none') then
        begin
          Inc(Result.ConnectorCount);
          LLayerDet := LLayerDet +
            '<line x1="' + IntToStr(LX) + '" y1="' + IntToStr(LY) +
            '" x2="' + IntToStr(LAnchors[X, Y + 1].X) + '" y2="' + IntToStr(LAnchors[X, Y + 1].Y) +
            '" stroke="' + LPal.Acc1 + '" stroke-opacity="0.32" stroke-width="1.2"/>';
        end;
        LLayerDet := LLayerDet +
          '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="3.2" fill="' + LPal.Ink + '" fill-opacity="0.82"/>';
      end
      else if LTokD = 'd_orbit_sat' then
      begin
        LRot := Integer(LHc mod 180) - 90;
        LScale := 105 + Integer((LHc shr 6) mod 45);
        LLayerDet := LLayerDet +
          '<use href="#' + LPrefix + '_d_orbit" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')"/>';
      end
      else if LTokD = 'd_halftone' then
      begin
        LLayerDet := LLayerDet +
          '<use href="#' + LPrefix + '_d_halftone" transform="translate(' +
          IntToStr(LX + (Integer(LHc mod 17) - 8)) + ' ' + IntToStr(LY + (Integer((LHc shr 4) mod 17) - 8)) +
          ') rotate(' + IntToStr(Integer((LHc shr 8) mod 4) * 15) + ') scale(' + ScaleStr(95 + Integer(LHc mod 35)) + ')"/>';
      end
      else if LTokD = 'd_spark_star' then
      begin
        LScale := 65 + Integer(LHc mod 65);
        LLayerDet := LLayerDet +
          '<use href="#' + LPrefix + '_d_spark" transform="translate(' +
          IntToStr(Max(16, Min(224, LX + Integer(LHc mod 31) - 15))) + ' ' +
          IntToStr(Max(16, Min(224, LY + Integer((LHc shr 5) mod 31) - 15))) +
          ') scale(' + ScaleStr(LScale) + ')"/>';
      end
      else if LTokD = 'd_tick_arc' then
      begin
        LRot := ((X div 2) * 90) + ((Y div 2) * 180);
        LLayerDet := LLayerDet +
          '<use href="#' + LPrefix + '_d_ticks" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) + ') scale(1.1)"/>';
      end
      else if LTokD = 'd_echo_halo' then
      begin
        LR := 34 + Integer(LHc mod 24);
        LLayerDet := LLayerDet +
          '<circle cx="' + IntToStr(LX + 10) + '" cy="' + IntToStr(LY - 8) + '" r="' + IntToStr(LR) +
          '" fill="none" stroke="' + LPal.Acc3 + '" stroke-opacity="0.28" stroke-width="1.6"/>';
      end
      else if LTokD = 'd_micro_dust' then
      begin
        LLayerDet := LLayerDet +
          '<use href="#' + LPrefix + '_d_dust" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(Integer(LHc mod 360)) + ')"/>';
      end;
    end;

  // Subtle corner crest for Custom or New albums
  if SameText(AConfig.KindTag, 'custom') then
    LBadge := '<polygon points="212,20 222,30 212,40 202,30" fill="' + LPal.Acc1 +
      '" fill-opacity="0.92" stroke="' + LPal.Ink + '" stroke-opacity="0.55" stroke-width="1.2"/>'
  else if SameText(AConfig.KindTag, 'new') then
    LBadge := '<circle cx="212" cy="28" r="7" fill="' + LPal.Acc1 + '"/>' +
      '<circle cx="212" cy="28" r="12" fill="none" stroke="' + LPal.Acc1 + '" stroke-opacity="0.55" stroke-width="1.6"/>'
  else
    LBadge := '';

  Result.Summary :=
    '3-pass WFC (4x4) · ' + LPal.Name + ' · ' +
    IntToStr(Result.MotifCount) + ' motifs · ' +
    IntToStr(Result.AccentCount) + ' accents' +
    IfThen(Result.ConnectorCount > 0, ' · ' + IntToStr(Result.ConnectorCount) + ' edges', '');

  Result.Svg :=
    '<svg viewBox="0 0 240 240" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="WFC generative album art: ' +
    LPal.Name + '">' +
    BuildReusableDefs(LPrefix, LPal, Integer(MixHash(LHash, 91)), LUsedTokens) +
    '<rect width="240" height="240" fill="url(#' + LPrefix + '_bg)"/>' +
    LLayerBg +
    LLayerFlow +
    LLayerHero +
    LLayerDet +
    LBadge +
    '<rect x="1" y="1" width="238" height="238" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.09" stroke-width="1.5"/>' +
    '</svg>';
end;

end.
