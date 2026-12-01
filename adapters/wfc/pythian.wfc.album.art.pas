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
  wfc,
  pythian.wfc.album.art.elements;

const
  WfcAlbumArtGridSize = 4;
  WfcAlbumArtPassCount = 3;
  WfcAlbumArtLibrarySize = ArtTotalElementCount; // 341 reusable vector SVG elements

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
    LibrarySize: Integer;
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

{ Generates bespoke stylized vector SVG album cover art via a true 3-pass spatial WFC
  graph (4x4 compositional anchor grid, NOT a pixel grid) backed by 341 reusable
  stylized vector SVG elements (24 atmospheres, 240 motifs across 15 families,
  77 details/accents across 7 families) and 24 curated album color palettes:
  - Pass 0 ('backdrop'): macro spatial atmosphere, focal hierarchy, flow & framing
  - Pass 1 ('motifs'):   15 semantic motif families cross-pass constrained by Pass 0
  - Pass 2 ('details'):  7 accent/satellite/frame families & graph constellation edges
  Portable across native FPC and pas2js. }
function GenerateWfcAlbumArt(const AConfig: TWfcAlbumArtConfig): TWfcAlbumArtResult;

implementation

uses
  Math,
  StrUtils;

type
  TLooseAnchor = record
    X: Integer;
    Y: Integer;
    RotDeg: Integer;
    ScalePct: Integer;
  end;

const
  CPaletteCount = 24;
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
    (Name: 'Obsidian Gold';   Bg0: '#2a2112'; Bg1: '#171722'; Bg2: '#0b0d15'; Acc1: '#facc15'; Acc2: '#f59e0b'; Acc3: '#94a3b8'; Ink: '#fef9c3'),
    (Name: 'Tokyo Neon';      Bg0: '#1f0b36'; Bg1: '#0f1535'; Bg2: '#080e20'; Acc1: '#ff3cac'; Acc2: '#00f5d4'; Acc3: '#fee440'; Ink: '#f8fafc'),
    (Name: 'Desert Mirage';   Bg0: '#3b1f14'; Bg1: '#241819'; Bg2: '#131015'; Acc1: '#f59e0b'; Acc2: '#e11d48'; Acc3: '#38bdf8'; Ink: '#fef3c7'),
    (Name: 'Forest Moss';     Bg0: '#0e291d'; Bg1: '#12201d'; Bg2: '#0a1212'; Acc1: '#4ade80'; Acc2: '#facc15'; Acc3: '#2dd4bf'; Ink: '#dcfce7'),
    (Name: 'Dusty Vinyl';     Bg0: '#2b221e'; Bg1: '#1b181b'; Bg2: '#111014'; Acc1: '#e0a96d'; Acc2: '#d97757'; Acc3: '#94a3b8'; Ink: '#f5ebe0'),
    (Name: 'Glacial Mint';    Bg0: '#0a2930'; Bg1: '#0e1d26'; Bg2: '#091118'; Acc1: '#5eead4'; Acc2: '#a5b4fc'; Acc3: '#f0abfc'; Ink: '#ccfbf1'),
    (Name: 'Crimson Dub';     Bg0: '#3d0c16'; Bg1: '#1f0f18'; Bg2: '#100a10'; Acc1: '#ef4444'; Acc2: '#f59e0b'; Acc3: '#34d399'; Ink: '#fee2e2'),
    (Name: 'Solar Ochre';     Bg0: '#38240e'; Bg1: '#1f1814'; Bg2: '#100e12'; Acc1: '#eab308'; Acc2: '#fb923c'; Acc3: '#38bdf8'; Ink: '#fef9c3'),
    (Name: 'Deep Indigo';     Bg0: '#13184a'; Bg1: '#0d132e'; Bg2: '#080b1c'; Acc1: '#818cf8'; Acc2: '#38bdf8'; Acc3: '#f472b6'; Ink: '#e0e7ff'),
    (Name: 'Pastel Vapor';    Bg0: '#261a3b'; Bg1: '#1a1b33'; Bg2: '#111324'; Acc1: '#f9a8d4'; Acc2: '#93c5fd'; Acc3: '#a7f3d0'; Ink: '#fdf2f8'),
    (Name: 'Slate Mono';      Bg0: '#1e2430'; Bg1: '#131720'; Bg2: '#0b0e14'; Acc1: '#e2e8f0'; Acc2: '#94a3b8'; Acc3: '#38bdf8'; Ink: '#f8fafc'),
    (Name: 'Coral Haze';      Bg0: '#3a1624'; Bg1: '#201323'; Bg2: '#100d18'; Acc1: '#fb7185'; Acc2: '#fdba74'; Acc3: '#67e8f9'; Ink: '#fff1f2'),
    (Name: 'Cyber Plum';      Bg0: '#2e0d3d'; Bg1: '#17102a'; Bg2: '#0b0b18'; Acc1: '#e879f9'; Acc2: '#22d3ee'; Acc3: '#a3e635'; Ink: '#fae8ff')
  );

  CBackdropTokens: array[0..5] of String = (
    'bg_void', 'bg_nebula', 'bg_focal', 'bg_flow', 'bg_horizon', 'bg_frame'
  );

  // 15 Semantic Motif Families (+ m_none) -> 15 x 16 = 240 stylized vector SVG elements!
  CMotifTokens: array[0..15] of String = (
    'm_none',
    'm_vinyl_audio',       // Family 0
    'm_celestial',         // Family 1
    'm_synth_retro',       // Family 2
    'm_architecture',      // Family 3
    'm_botanical',         // Family 4
    'm_sacred_geo',        // Family 5
    'm_landscape',         // Family 6
    'm_waveform',          // Family 7
    'm_typography_emblem', // Family 8
    'm_optical_illusion',  // Family 9
    'm_mechanical',        // Family 10
    'm_cosmic_portal',     // Family 11
    'm_instrument_icon',   // Family 12
    'm_abstract_fluid',    // Family 13
    'm_brutalist_slab'     // Family 14
  );

  // 7 Detail / Accent Families (+ d_clear) -> 7 x 11 = 77 stylized detail SVG elements!
  CDetailTokens: array[0..7] of String = (
    'd_clear',
    'd_constellation', // Detail 0
    'd_orbit_sat',     // Detail 1
    'd_halftone',      // Detail 2
    'd_spark_star',    // Detail 3
    'd_tick_arc',      // Detail 4
    'd_echo_halo',     // Detail 5
    'd_micro_dust'     // Detail 6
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

function HashKey32(const AStr: String): Cardinal;
var
  I: Integer;
  S: String;
begin
  S := LowerCase(Trim(AStr));
  Result := 2166136261;
  for I := 1 to Length(S) do
  begin
    Result := Mul32Wrap(Result xor Cardinal(Ord(S[I])), 16777619) and $7FFFFFFF;
  end;
end;

function MixHash(const ASeed, AIndex: Cardinal): Cardinal;
var
  X: Cardinal;
begin
  X := (ASeed xor Mul32Wrap(AIndex, 2654435761)) and $7FFFFFFF;
  X := Mul32Wrap(X xor (X shr 13), 1274126177) and $7FFFFFFF;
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

function MotifFamilyIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 1 to High(CMotifTokens) do
    if CMotifTokens[I] = AToken then
      Exit(I - 1);
  Result := -1;
end;

function DetailFamilyIndex(const AToken: String): Integer;
var
  I: Integer;
begin
  for I := 1 to High(CDetailTokens) do
    if CDetailTokens[I] = AToken then
      Exit(I - 1);
  Result := -1;
end;

function SelectPaletteIndex(const AConfig: TWfcAlbumArtConfig; const AHash: Cardinal): Integer;
var
  LHint: String;
  LPick: Cardinal;
begin
  if AConfig.Variant > 0 then
    Exit(Integer(((AHash mod CPaletteCount) + (Cardinal(AConfig.Variant) mod CPaletteCount) * 7) mod CPaletteCount));

  LHint := LowerCase(Trim(AConfig.GenreHint + ' ' + AConfig.SeedKey));
  LPick := MixHash(AHash, 17);
  if SameText(AConfig.KindTag, 'new') then
  begin
    case LPick mod 4 of
      0: Exit(4);  // Emerald Synth
      1: Exit(0);  // Aurora Cyan
      2: Exit(9);  // Arctic Pulse
    else
      Exit(16);    // Glacial Mint
    end;
  end;
  if (Pos('chill', LHint) > 0) or (Pos('synth', LHint) > 0) or (Pos('dream', LHint) > 0) or (Pos('wave', LHint) > 0) then
  begin
    case LPick mod 8 of
      0: Exit(0);  // Aurora Cyan
      1: Exit(1);  // Vapor Sunset
      2: Exit(5);  // Midnight Violet
      3: Exit(6);  // Cobalt Prism
      4: Exit(12); // Tokyo Neon
      5: Exit(19); // Deep Indigo
      6: Exit(20); // Pastel Vapor
    else
      Exit(23);    // Cyber Plum
    end;
  end;
  if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or (Pos('jazz', LHint) > 0) or (Pos('ambient', LHint) > 0) then
  begin
    case LPick mod 6 of
      0: Exit(2);  // Lo-Fi Amber
      1: Exit(7);  // Copper & Teal
      2: Exit(14); // Forest Moss
      3: Exit(15); // Dusty Vinyl
      4: Exit(16); // Glacial Mint
    else
      Exit(21);    // Slate Mono
    end;
  end;
  if (Pos('rock', LHint) > 0) or (Pos('stoner', LHint) > 0) or (Pos('metal', LHint) > 0) or (Pos('doom', LHint) > 0) then
  begin
    case LPick mod 6 of
      0: Exit(3);  // Stoner Ember
      1: Exit(8);  // Velvet Rose
      2: Exit(11); // Obsidian Gold
      3: Exit(13); // Desert Mirage
      4: Exit(17); // Crimson Dub
    else
      Exit(18);    // Solar Ochre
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

function BuildArtGraph(const ASeed: TGraphSeed; const AHash: Cardinal;
  const AGenreHint: String): TGraph;
var
  LGraph: TGraph;
  LAllBg, LAllMotifs, LNonEmptyMotifs, LHeroMotifs, LFrameMotifs, LAllDet: TGraphValues;
  I, X, Y, LFocalX, LFocalY, LStyleMode: Integer;
  LWVoid, LWNeb, LWFlow, LWHor, LWFrame: Integer;
  LHint: String;
  LFamWeights: array[0..ArtMotifFamilyCount - 1] of Integer;
  LBoostA, LBoostB: Integer;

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

    FillArr(LHeroMotifs, [
      'm_vinyl_audio', 'm_celestial', 'm_synth_retro', 'm_architecture',
      'm_sacred_geo', 'm_cosmic_portal', 'm_optical_illusion', 'm_instrument_icon'
    ]);
    FillArr(LFrameMotifs, [
      'm_architecture', 'm_typography_emblem', 'm_mechanical',
      'm_brutalist_slab', 'm_sacred_geo', 'm_optical_illusion'
    ]);

    // Base family weights + organic genre affinity + seed-curated featured art-direction pair
    for I := 0 to ArtMotifFamilyCount - 1 do
      LFamWeights[I] := 2;

    LHint := LowerCase(Trim(AGenreHint));
    if (Pos('chill', LHint) > 0) or (Pos('synth', LHint) > 0) or (Pos('wave', LHint) > 0) then
    begin
      Inc(LFamWeights[1], 2);  // celestial
      Inc(LFamWeights[2], 3);  // synth_retro
      Inc(LFamWeights[6], 2);  // landscape
      Inc(LFamWeights[7], 2);  // waveform
      Inc(LFamWeights[11], 2); // cosmic_portal
    end
    else if (Pos('lofi', LHint) > 0) or (Pos('lo-fi', LHint) > 0) or (Pos('jazz', LHint) > 0) then
    begin
      Inc(LFamWeights[0], 3);  // vinyl_audio
      Inc(LFamWeights[3], 2);  // architecture
      Inc(LFamWeights[4], 3);  // botanical
      Inc(LFamWeights[8], 2);  // typography_emblem
      Inc(LFamWeights[12], 2); // instrument_icon
      Inc(LFamWeights[13], 2); // abstract_fluid
    end
    else if (Pos('rock', LHint) > 0) or (Pos('stoner', LHint) > 0) or (Pos('metal', LHint) > 0) or (Pos('doom', LHint) > 0) then
    begin
      Inc(LFamWeights[5], 3);  // sacred_geo
      Inc(LFamWeights[6], 2);  // landscape
      Inc(LFamWeights[9], 2);  // optical_illusion
      Inc(LFamWeights[11], 2); // cosmic_portal
      Inc(LFamWeights[14], 3); // brutalist_slab
    end;

    // Give each album seed a cohesive pair of featured aesthetic families so covers
    // feel art-directed rather than random grab-bags.
    LBoostA := Integer(MixHash(AHash, 41) mod ArtMotifFamilyCount);
    LBoostB := Integer((LBoostA + 1 + Integer(MixHash(AHash, 43) mod (ArtMotifFamilyCount - 1))) mod ArtMotifFamilyCount);
    Inc(LFamWeights[LBoostA], 4);
    Inc(LFamWeights[LBoostB], 3);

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

    LGraph.AddValue('bg_void', LWVoid)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllBg);
    LGraph.AddValue('bg_nebula', LWNeb)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllBg);
    LGraph.AddValue('bg_focal', 2)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], ['bg_void', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_frame']);
    LGraph.AddValue('bg_flow', LWFlow)
      .NewRule([gdEast, gdWest], LAllBg)
      .NewRule([gdNorth, gdSouth], ['bg_flow', 'bg_void', 'bg_nebula', 'bg_focal', 'bg_frame']);
    LGraph.AddValue('bg_horizon', LWHor)
      .NewRule([gdEast, gdWest], LAllBg)
      .NewRule([gdNorth, gdSouth], ['bg_void', 'bg_nebula', 'bg_focal', 'bg_frame']);
    LGraph.AddValue('bg_frame', LWFrame)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllBg);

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

    LFocalX := 1 + Integer(MixHash(AHash, 53) mod 2);
    LFocalY := 1 + Integer(MixHash(AHash, 71) mod 2);
    LGraph.SetAllowedValues(LFocalX, LFocalY, 0, ['bg_focal']);

    // =========================================================================
    // PASS 1: MOTIFS (15 Semantic Families -> 240 Stylized Vector Elements)
    // =========================================================================
    LGraph.SwitchToPass('motifs');
    LGraph.PassMode := gpmOverlay;

    // Generous m_none keeps clean editorial negative space around the hero centerpiece
    LGraph.AddValue('m_none', 18 + IfThen(LStyleMode = 0, 6, 0))
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_void', 'bg_nebula', 'bg_flow', 'bg_horizon', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    // Cross-pass RequireFromPassAt links macro backdrop zones to cohesive motif families
    LGraph.AddValue('m_vinyl_audio', LFamWeights[0])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_celestial', LFamWeights[1])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula', 'bg_void'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_synth_retro', LFamWeights[2])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_horizon', 'bg_flow'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_architecture', LFamWeights[3])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_frame', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_botanical', LFamWeights[4])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_flow', 'bg_nebula', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_sacred_geo', LFamWeights[5])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula', 'bg_frame', 'bg_void'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_landscape', LFamWeights[6])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_horizon', 'bg_focal'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_waveform', LFamWeights[7])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_flow', 'bg_horizon', 'bg_nebula', 'bg_focal'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_typography_emblem', LFamWeights[8])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_void', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_optical_illusion', LFamWeights[9])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_flow', 'bg_frame'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_mechanical', LFamWeights[10])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_focal', 'bg_void'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_cosmic_portal', LFamWeights[11])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_nebula', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_instrument_icon', LFamWeights[12])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_focal', 'bg_frame', 'bg_flow'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_abstract_fluid', LFamWeights[13])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_flow', 'bg_nebula', 'bg_focal'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);
    LGraph.AddValue('m_brutalist_slab', LFamWeights[14])
      .RequireFromPassAt('backdrop', MakeGraphOffset(0, 0, 0), ['bg_frame', 'bg_void', 'bg_focal', 'bg_horizon'])
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllMotifs);

    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
        LGraph.SetAllowedValues(X, Y, 0, LAllMotifs);

    // =========================================================================
    // PASS 2: DETAILS (7 Families -> 77 Stylized Accent/Satellite/Frame Stamps)
    // =========================================================================
    LGraph.SwitchToPass('details');
    LGraph.PassMode := gpmOverlay;

    LGraph.AddValue('d_clear', 12)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_constellation', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LNonEmptyMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_orbit_sat', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LHeroMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_halftone', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_spark_star', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_tick_arc', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LFrameMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_echo_halo', 2)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LHeroMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);
    LGraph.AddValue('d_micro_dust', 3)
      .RequireFromPassAt('motifs', MakeGraphOffset(0, 0, 0), LAllMotifs)
      .NewRule([gdNorth, gdSouth, gdEast, gdWest], LAllDet);

    for Y := 0 to WfcAlbumArtGridSize - 1 do
      for X := 0 to WfcAlbumArtGridSize - 1 do
        LGraph.SetAllowedValues(X, Y, 0, LAllDet);

    Result := LGraph;
  except
    LGraph.Free;
    raise;
  end;
end;

function BuildGradientDefs(const APrefix: String; const APal: TArtPalette;
  const AGradAngleIdx: Integer): String;
var
  LX1, LY1, LX2, LY2: String;
begin
  case AGradAngleIdx mod 4 of
    0: begin LX1:='0%';   LY1:='0%';   LX2:='100%'; LY2:='100%'; end;
    1: begin LX1:='100%'; LY1:='0%';   LX2:='0%';   LY2:='100%'; end;
    2: begin LX1:='15%';  LY1:='0%';   LX2:='85%';  LY2:='100%'; end;
  else
       begin LX1:='0%';   LY1:='20%';  LX2:='100%'; LY2:='80%';  end;
  end;

  Result :=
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
      '<stop offset="0%" stop-color="' + APal.Acc1 + '" stop-opacity="0.38"/>' +
      '<stop offset="60%" stop-color="' + APal.Acc2 + '" stop-opacity="0.12"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc2 + '" stop-opacity="0"/>' +
    '</radialGradient>' +
    '<radialGradient id="' + APrefix + '_glow2" cx="50%" cy="50%" r="50%">' +
      '<stop offset="0%" stop-color="' + APal.Acc2 + '" stop-opacity="0.34"/>' +
      '<stop offset="65%" stop-color="' + APal.Acc3 + '" stop-opacity="0.10"/>' +
      '<stop offset="100%" stop-color="' + APal.Acc3 + '" stop-opacity="0"/>' +
    '</radialGradient>';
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
  LFamIdx, LVarIdx, LAtmA, LAtmB: Integer;
  LHc: Cardinal;
  LPrefix, LTokBg, LTokM, LTokD, LDefId, LUsedIds, LDefsBody: String;
  LLayerBg, LLayerFlow, LLayerHero, LLayerDet, LBadge, LSleeveTrim: String;

  procedure EnsureMotifDef(const AFam, AVar: Integer; out ADefId: String);
  begin
    ADefId := LPrefix + '_m_' + IntToStr(AFam) + '_' + IntToStr(AVar);
    if Pos('|' + ADefId + '|', LUsedIds) = 0 then
    begin
      LUsedIds := LUsedIds + ADefId + '|';
      LDefsBody := LDefsBody +
        '<g id="' + ADefId + '">' + ArtMotifSvg(AFam, AVar, LPrefix, LPal) + '</g>';
    end;
  end;

  procedure EnsureDetailDef(const AFam, AVar: Integer; out ADefId: String);
  begin
    ADefId := LPrefix + '_d_' + IntToStr(AFam) + '_' + IntToStr(AVar);
    if Pos('|' + ADefId + '|', LUsedIds) = 0 then
    begin
      LUsedIds := LUsedIds + ADefId + '|';
      LDefsBody := LDefsBody +
        '<g id="' + ADefId + '">' + ArtDetailSvg(AFam, AVar, LPrefix, LPal) + '</g>';
    end;
  end;

begin
  Result := Default(TWfcAlbumArtResult);
  Result.PassCount := WfcAlbumArtPassCount;
  Result.GridSize := WfcAlbumArtGridSize;
  Result.LibrarySize := WfcAlbumArtLibrarySize;

  LHash := HashKey32(AConfig.SeedKey + '|' + AConfig.KindTag + '|' + IntToStr(AConfig.Variant));
  LSeed := TGraphSeed(Max(1, Integer((LHash mod 2147483000) + 1)));
  Result.Seed := LSeed;

  LPalIdx := SelectPaletteIndex(AConfig, LHash);
  LPal := CPalettes[LPalIdx];
  Result.PaletteName := LPal.Name;

  LPrefix := AConfig.UniquePrefix;
  if LPrefix = '' then LPrefix := 'pyw';

  LGraph := BuildArtGraph(LSeed, LHash, AConfig.GenreHint);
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
          if (X = 1) and (Y = 1) then
          begin
            LBgGrid[X, Y] := 'bg_focal';
            LMotifGrid[X, Y] := 'm_vinyl_audio';
            LDetGrid[X, Y] := 'd_orbit_sat';
          end
          else
          begin
            LBgGrid[X, Y] := 'bg_void';
            LMotifGrid[X, Y] := 'm_none';
            LDetGrid[X, Y] := 'd_clear';
          end;
        end;

        // Compute loose organic anchor coordinates across the 240x240 album canvas
        LHc := MixHash(LHash, Cardinal(Y * 13 + X * 37 + 7));
        LX := 34 + X * 57 + (Integer(LHc mod 25) - 12);
        LY := 34 + Y * 57 + (Integer((LHc shr 5) mod 25) - 12);
        if LBgGrid[X, Y] = 'bg_focal' then
        begin
          LX := (LX * 2 + 120) div 3;
          LY := (LY * 2 + 120) div 3;
        end;
        LAnchors[X, Y].X := Max(24, Min(216, LX));
        LAnchors[X, Y].Y := Max(24, Min(216, LY));
        LAnchors[X, Y].RotDeg := (Integer((LHc shr 10) mod 9) - 4) * 15;
        LAnchors[X, Y].ScalePct := 66 + Integer((LHc shr 14) mod 42);
      end;
  finally
    LGraph.Free;
  end;

  LLayerBg := '';
  LLayerFlow := '';
  LLayerHero := '';
  LLayerDet := '';
  LUsedIds := '|';
  LDefsBody := BuildGradientDefs(LPrefix, LPal, Integer(MixHash(LHash, 91)));

  // ---------------- RENDER PASS 0: 24 CURATED ATMOSPHERES + SPATIAL ZONES ----------------
  LAtmA := Integer(MixHash(LHash, 101) mod ArtAtmosphereElementCount);
  LAtmB := Integer((LAtmA + 3 + Integer(MixHash(LHash, 103) mod (ArtAtmosphereElementCount - 4))) mod ArtAtmosphereElementCount);
  LLayerBg := ArtAtmosphereSvg(LAtmA, LPrefix, LPal) + ArtAtmosphereSvg(LAtmB, LPrefix, LPal);

  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokBg := LBgGrid[X, Y];
      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LHc := MixHash(LHash, Cardinal(120 + Y * 7 + X));

      if LTokBg = 'bg_focal' then
      begin
        Inc(Result.FocalCount);
        LR := 84 + Integer(LHc mod 26);
        LLayerBg := LLayerBg +
          '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="' + IntToStr(LR) +
          '" fill="url(#' + LPrefix + '_glow1)"/>';
      end
      else if LTokBg = 'bg_nebula' then
      begin
        LR := 58 + Integer(LHc mod 30);
        LLayerBg := LLayerBg +
          '<circle cx="' + IntToStr(LX) + '" cy="' + IntToStr(LY) + '" r="' + IntToStr(LR) +
          '" fill="url(#' + LPrefix + IfThen((LHc and 1) = 0, '_glow2', '_glow1') + ')"/>';
      end
      else if LTokBg = 'bg_horizon' then
      begin
        LLayerBg := LLayerBg +
          '<line x1="0" y1="' + IntToStr(LY) + '" x2="240" y2="' + IntToStr(LY) +
          '" stroke="' + LPal.Acc1 + '" stroke-opacity="0.16" stroke-width="1"/>';
      end;
    end;

  // ---------------- RENDER PASS 1: 240 STYLIZED REUSABLE SVG MOTIFS ----------------
  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokM := LMotifGrid[X, Y];
      if LTokM = 'm_none' then Continue;
      LFamIdx := MotifFamilyIndex(LTokM);
      if LFamIdx < 0 then Continue;
      Inc(Result.MotifCount);

      LHc := MixHash(LHash, Cardinal(200 + Y * 19 + X * 7 + LFamIdx * 3));
      LVarIdx := Integer(LHc mod ArtMotifsPerFamily);
      EnsureMotifDef(LFamIdx, LVarIdx, LDefId);

      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LRot := LAnchors[X, Y].RotDeg;
      LScale := LAnchors[X, Y].ScalePct;

      if LBgGrid[X, Y] = 'bg_focal' then
      begin
        // Hero focal piece commands the album sleeve cleanly
        LScale := 136 + (LScale mod 36);
        LOp := 98;
        if ArtMotifKeepUpright(LFamIdx, LVarIdx) then
          LRot := 0
        else
          LRot := (LRot div 3);
      end
      else
      begin
        if ArtMotifKeepUpright(LFamIdx, LVarIdx) then
          LRot := 0;
        LScale := Max(46, Min(86, LScale - 14));
        LOp := 44 + (LScale mod 28);
      end;

      // Cross-cell wave bridge when horizontally adjacent cells share m_waveform
      if (LTokM = 'm_waveform') and (X < WfcAlbumArtGridSize - 1) and
         (LMotifGrid[X + 1, Y] = 'm_waveform') then
      begin
        LLayerFlow := LLayerFlow +
          '<path d="M' + IntToStr(LX) + ',' + IntToStr(LY) +
          ' C' + IntToStr(LX + 24) + ',' + IntToStr(LY - 22) +
          ' ' + IntToStr(LAnchors[X + 1, Y].X - 24) + ',' + IntToStr(LAnchors[X + 1, Y].Y + 22) +
          ' ' + IntToStr(LAnchors[X + 1, Y].X) + ',' + IntToStr(LAnchors[X + 1, Y].Y) +
          '" fill="none" stroke="url(#' + LPrefix + '_ga)" stroke-opacity="0.58" stroke-width="2.2" stroke-linecap="round"/>';
      end;

      if LBgGrid[X, Y] = 'bg_focal' then
        LLayerHero := LLayerHero +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')" opacity="' + OpStr(LOp) + '"/>'
      else
        LLayerFlow := LLayerFlow +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')" opacity="' + OpStr(LOp) + '"/>';
    end;

  // ---------------- RENDER PASS 2: 77 DETAIL STAMPS & GRAPH CONNECTORS ----------------
  for Y := 0 to WfcAlbumArtGridSize - 1 do
    for X := 0 to WfcAlbumArtGridSize - 1 do
    begin
      LTokD := LDetGrid[X, Y];
      if LTokD = 'd_clear' then Continue;
      LFamIdx := DetailFamilyIndex(LTokD);
      if LFamIdx < 0 then Continue;
      Inc(Result.AccentCount);

      LX := LAnchors[X, Y].X;
      LY := LAnchors[X, Y].Y;
      LHc := MixHash(LHash, Cardinal(300 + Y * 11 + X * 5 + LFamIdx * 13));
      LVarIdx := Integer(LHc mod ArtDetailsPerFamily);
      EnsureDetailDef(LFamIdx, LVarIdx, LDefId);

      if LTokD = 'd_constellation' then
      begin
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
          '<use href="#' + LDefId + '" transform="translate(' + IntToStr(LX) + ' ' + IntToStr(LY) + ')"/>';
      end
      else if LTokD = 'd_orbit_sat' then
      begin
        LRot := Integer(LHc mod 180) - 90;
        LScale := 98 + Integer((LHc shr 6) mod 42);
        LLayerDet := LLayerDet +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')"/>';
      end
      else if LTokD = 'd_spark_star' then
      begin
        LScale := 68 + Integer(LHc mod 58);
        LLayerDet := LLayerDet +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(Max(16, Min(224, LX + Integer(LHc mod 29) - 14))) + ' ' +
          IntToStr(Max(16, Min(224, LY + Integer((LHc shr 5) mod 29) - 14))) +
          ') scale(' + ScaleStr(LScale) + ')"/>';
      end
      else if LTokD = 'd_tick_arc' then
      begin
        LRot := ((X div 2) * 90) + ((Y div 2) * 180);
        LLayerDet := LLayerDet +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) + ') scale(1.05)"/>';
      end
      else
      begin
        LRot := Integer((LHc shr 8) mod 8) * 45;
        LScale := 88 + Integer(LHc mod 36);
        LLayerDet := LLayerDet +
          '<use href="#' + LDefId + '" transform="translate(' +
          IntToStr(LX) + ' ' + IntToStr(LY) + ') rotate(' + IntToStr(LRot) +
          ') scale(' + ScaleStr(LScale) + ')"/>';
      end;
    end;

  // Stylized vinyl-sleeve outer trim variation (4 crisp editorial border styles)
  case MixHash(LHash, 409) mod 4 of
    0: LSleeveTrim := '<rect x="1" y="1" width="238" height="238" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.11" stroke-width="1.5"/>';
    1: LSleeveTrim := '<rect x="8" y="8" width="224" height="224" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.12" stroke-width="1"/><path d="M8,22 V8 H22 M218,8 H232 V22 M8,218 V232 H22 M218,232 H232 V218" fill="none" stroke="' + LPal.Acc1 + '" stroke-opacity="0.45" stroke-width="1.5"/>';
    2: LSleeveTrim := '<circle cx="120" cy="120" r="113" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.06" stroke-width="2"/><rect x="1" y="1" width="238" height="238" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.10" stroke-width="1.5"/>';
  else
    LSleeveTrim := '<line x1="12" y1="228" x2="72" y2="228" stroke="' + LPal.Acc1 + '" stroke-opacity="0.45" stroke-width="2"/><line x1="214" y1="228" x2="228" y2="228" stroke="' + LPal.Ink + '" stroke-opacity="0.35" stroke-width="2"/><rect x="1" y="1" width="238" height="238" fill="none" stroke="' + LPal.Ink + '" stroke-opacity="0.10" stroke-width="1.5"/>';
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
    '3-pass WFC (4x4 · ' + IntToStr(WfcAlbumArtLibrarySize) + ' SVG) · ' + LPal.Name + ' · ' +
    IntToStr(Result.MotifCount) + ' motifs · ' +
    IntToStr(Result.AccentCount) + ' accents' +
    IfThen(Result.ConnectorCount > 0, ' · ' + IntToStr(Result.ConnectorCount) + ' edges', '');

  Result.Svg :=
    '<svg viewBox="0 0 240 240" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="WFC generative album art: ' +
    LPal.Name + '">' +
    '<defs>' + LDefsBody + '</defs>' +
    '<rect width="240" height="240" fill="url(#' + LPrefix + '_bg)"/>' +
    LLayerBg +
    LLayerFlow +
    LLayerHero +
    LLayerDet +
    LSleeveTrim +
    LBadge +
    '</svg>';
end;

end.
