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
unit pythian.wfc.lattice.music;

{$mode delphi}
{$H+}

interface

uses
  SysUtils,
  wfc,
  wfc_inspect,
  pythian.audio,
  pythian.percussion;

const
  WfcMusicLatticeVersion = 1;
  LatticeRoleCount = 4;   // Y = 0:Bass, 1:Harmony, 2:Lead, 3:Drums
  LatticeEffectCount = 3; // Z = 0:Note/Gesture, 1:Dynamics/Filter, 2:Space/FX

type
  TLatticeMusicScale = (lmsMajor, lmsMinor, lmsDorian, lmsMixolydian, lmsPentatonic);

  TLatticeCellLock = record
    PassIndex: Integer; // 0 = harmony, 1 = lattice
    X: Integer;
    Y: Integer;
    Z: Integer;
    Token: String;
  end;
  TLatticeCellLocks = array of TLatticeCellLock;

  TLatticeMusicConfig = record
    Steps: Integer;           // 8..64 eighth-note steps
    TempoBpm: Integer;        // 60..200 BPM
    Tonic: Integer;           // 0..11 (C..B)
    Scale: TLatticeMusicScale;
    CyclicLoop: Boolean;      // True => WrapX=True (seamless bar loop), WrapY=False, WrapZ=False
    Seed: TGraphSeed;
    Density: Integer;         // 0..100 musical activity preference
    BassPatch: String;        // Built-in patch ID (default 'analog-bass')
    HarmonyPatch: String;     // Built-in patch ID (default 'unison-pad')
    LeadPatch: String;        // Built-in patch ID (default 'acid-lead')
    Locks: TLatticeCellLocks; // Optional user-locked cells
  end;

  TLatticeNoteEvent = record
    Step: Integer;
    DurationSteps: Integer;
    Role: Integer;            // 0=bass, 1=harmony, 2=lead, 3=drums
    MidiNote: Integer;        // 0..127 (GM drum key when Role=3)
    Velocity: Integer;        // 1..127
    EffectTag: String;        // Z=1 expression token
    SpaceTag: String;         // Z=2 space token
    IsDrum: Boolean;
    DrumKind: TPercussionKind;
  end;
  TLatticeNoteEvents = array of TLatticeNoteEvent;

  TLatticeSolveResult = record
    Solved: Boolean;
    FailureDetail: String;
    Steps: Integer;
    TempoBpm: Integer;
    Tonic: Integer;
    Scale: TLatticeMusicScale;
    CyclicLoop: Boolean;
    Seed: TGraphSeed;
    Topology: TWfcInspectTopology;
    HarmonyCells: TWfcInspectCells;
    LatticeCells: TWfcInspectCells;
    Chords: array of String;
    Events: TLatticeNoteEvents;
  end;

function DefaultLatticeMusicConfig: TLatticeMusicConfig;
function LatticeScaleName(const AScale: TLatticeMusicScale): String;
function LatticeRoleName(const ARole: Integer): String;
function LatticeZLayerName(const AZ: Integer): String;

{ Solve a true 3D multi-dimensional WFC musical lattice:
  - Pass 0 ('harmony'): functional chord progression with cyclic/open X cadence.
  - Pass 1 ('lattice'): X=step (WrapX=CyclicLoop), Y=role (Bass/Harmony/Lead/Drums,
    open), Z=layer (0=Musical Gesture, 1=Filter/Dynamics Expression, 2=Space/FX Send,
    open).
  Exposes real wfc_inspect topology & cell state plus decoded musical note events. }
function SolveMusicLattice(const AConfig: TLatticeMusicConfig): TLatticeSolveResult;

{ Render a solved 3D WFC music lattice through Pythian's traditional synthesis
  engine (TPythianSynthEngine), applying Z=1 expression and Z=2 space/FX sends.
  Caller owns the returned stereo TAudioClip. }
function RenderMusicLattice(const ASolved: TLatticeSolveResult;
  const AConfig: TLatticeMusicConfig;
  const ASampleRate: Integer = 44100): TAudioClip;

implementation

uses
  Math,
  pythian.engine,
  pythian.effects.catalog;

function DefaultLatticeMusicConfig: TLatticeMusicConfig;
begin
  Result := Default(TLatticeMusicConfig);
  Result.Steps := 16;
  Result.TempoBpm := 116;
  Result.Tonic := 0;
  Result.Scale := lmsMinor;
  Result.CyclicLoop := True;
  Result.Seed := 2026;
  Result.Density := 65;
  Result.BassPatch := 'analog-bass';
  Result.HarmonyPatch := 'unison-pad';
  Result.LeadPatch := 'acid-lead';
  Result.Locks := nil;
end;

function LatticeScaleName(const AScale: TLatticeMusicScale): String;
begin
  case AScale of
    lmsMajor: Result := 'major';
    lmsMinor: Result := 'minor';
    lmsDorian: Result := 'dorian';
    lmsMixolydian: Result := 'mixolydian';
    lmsPentatonic: Result := 'pentatonic';
  else
    Result := 'minor';
  end;
end;

function LatticeRoleName(const ARole: Integer): String;
begin
  case ARole of
    0: Result := 'bass';
    1: Result := 'harmony';
    2: Result := 'lead';
    3: Result := 'drums';
  else
    Result := 'unknown';
  end;
end;

function LatticeZLayerName(const AZ: Integer): String;
begin
  case AZ of
    0: Result := 'gesture';
    1: Result := 'expression';
    2: Result := 'space';
  else
    Result := 'layer';
  end;
end;

procedure ScaleIntervals(const AScale: TLatticeMusicScale; out AInts: array of Integer);
begin
  // 7-degree diatonic/modal scale degrees (pentatonic duplicates color tones cleanly)
  case AScale of
    lmsMajor:
      begin AInts[0]:=0; AInts[1]:=2; AInts[2]:=4; AInts[3]:=5; AInts[4]:=7; AInts[5]:=9; AInts[6]:=11; end;
    lmsMinor:
      begin AInts[0]:=0; AInts[1]:=2; AInts[2]:=3; AInts[3]:=5; AInts[4]:=7; AInts[5]:=8; AInts[6]:=10; end;
    lmsDorian:
      begin AInts[0]:=0; AInts[1]:=2; AInts[2]:=3; AInts[3]:=5; AInts[4]:=7; AInts[5]:=9; AInts[6]:=10; end;
    lmsMixolydian:
      begin AInts[0]:=0; AInts[1]:=2; AInts[2]:=4; AInts[3]:=5; AInts[4]:=7; AInts[5]:=9; AInts[6]:=10; end;
    lmsPentatonic:
      begin AInts[0]:=0; AInts[1]:=3; AInts[2]:=5; AInts[3]:=7; AInts[4]:=10; AInts[5]:=12; AInts[6]:=15; end;
  end;
end;

function ChordDegree(const AChord: String): Integer;
begin
  if AChord = 'I' then Exit(0);
  if AChord = 'ii' then Exit(1);
  if AChord = 'iii' then Exit(2);
  if AChord = 'IV' then Exit(3);
  if AChord = 'V' then Exit(4);
  if AChord = 'vi' then Exit(5);
  if AChord = 'VII' then Exit(6);
  Result := 0;
end;

function ScaleMidi(const ATonic: Integer; const AScale: TLatticeMusicScale;
  const ABaseOctave, ADegree: Integer): Integer;
var
  LInts: array[0..6] of Integer;
  LOct, LIdx: Integer;
begin
  ScaleIntervals(AScale, LInts);
  LOct := ABaseOctave;
  LIdx := ADegree;
  while LIdx < 0 do
  begin
    Inc(LIdx, 7);
    Dec(LOct);
  end;
  while LIdx >= 7 do
  begin
    Dec(LIdx, 7);
    Inc(LOct);
  end;
  Result := Max(24, Min(108, LOct * 12 + ATonic + LInts[LIdx]));
end;

function BuildLatticeGraph(const AConfig: TLatticeMusicConfig): TGraph;
const
  CChords: array[0..5] of String = ('I', 'ii', 'IV', 'V', 'vi', 'VII');
  CBassTokens: array[0..4] of String = ('b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk');
  CHarmTokens: array[0..4] of String = ('h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp');
  CLeadTokens: array[0..5] of String = ('l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth');
  CDrumTokens: array[0..6] of String = ('d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat');
  CExprTokens: array[0..4] of String = ('fx_norm', 'fx_bright', 'fx_dark', 'fx_accent', 'fx_swell');
  CSpaceTokens: array[0..3] of String = ('sp_dry', 'sp_echo', 'sp_verb', 'sp_chorus');
var
  LGraph: TGraph;
  LRestW, LActiveW: Integer;
  X, Y, Z, I: Integer;
  LAllZ0, LAllZ1, LAllZ2, LAllChords: TGraphValues;
  LAllowed: TGraphValues;
begin
  LGraph := TGraph.Create;
  try
    LGraph.Seed := AConfig.Seed;
    LGraph.Reshape(AConfig.Steps, LatticeRoleCount, LatticeEffectCount);
    // Cylindrical 3D topology: X loops when CyclicLoop=True, Y (role) and Z (effect) stay bounded
    LGraph.SetWrapAxes(AConfig.CyclicLoop, False, False);
    LGraph.SetAxisNames('step', 'role', 'effect');

    // ---------------- PASS 0: HARMONIC PROGRESSION ----------------
    LGraph.CurrentPass := 'harmony';
    LGraph.PassMode := gpmOverlay;

    SetLength(LAllChords, Length(CChords));
    for I := 0 to High(CChords) do LAllChords[I] := CChords[I];

    // Functional harmony rules along X (gdWest = predecessor at X-1 -> allows successor at X;
    // gdEast = successor at X+1 -> allows predecessor at X); Y/Z columns stay uniform.
    LGraph.AddValue('I', 5)
      .NewRule([gdWest], ['I', 'IV', 'V', 'vi', 'ii', 'VII'])
      .NewRule([gdEast], ['I', 'V', 'IV', 'VII', 'vi'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['I']);
    LGraph.AddValue('ii', 2)
      .NewRule([gdWest], ['ii', 'V', 'IV', 'VII'])
      .NewRule([gdEast], ['ii', 'I', 'vi', 'IV'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['ii']);
    LGraph.AddValue('IV', 4)
      .NewRule([gdWest], ['IV', 'V', 'I', 'ii', 'VII'])
      .NewRule([gdEast], ['IV', 'I', 'vi', 'ii', 'VII'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['IV']);
    LGraph.AddValue('V', 4)
      .NewRule([gdWest], ['V', 'I', 'vi', 'IV'])
      .NewRule([gdEast], ['V', 'IV', 'ii', 'I', 'vi', 'VII'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['V']);
    LGraph.AddValue('vi', 3)
      .NewRule([gdWest], ['vi', 'IV', 'ii', 'V', 'VII'])
      .NewRule([gdEast], ['vi', 'I', 'V', 'VII'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['vi']);
    LGraph.AddValue('VII', 2)
      .NewRule([gdWest], ['VII', 'I', 'vi', 'IV', 'V'])
      .NewRule([gdEast], ['VII', 'I', 'vi', 'IV', 'ii'])
      .NewRule([gdNorth, gdSouth, gdUp, gdDown], ['VII']);

    // Anchor bar 1 on tonic 'I' unless user locked (0,0,0) differently
    LGraph.SetAllowedValues(0, 0, 0, ['I']);

    // ---------------- PASS 1: 3D (STEP x ROLE x EFFECT) LATTICE ----------------
    LGraph.SwitchToPass('lattice');
    LGraph.PassMode := gpmOverlay;

    LRestW := Max(1, (100 - AConfig.Density) div 14 + 1);
    LActiveW := Max(2, AConfig.Density div 14 + 2);

    // Build shared token sets for cross-axis allowlists
    SetLength(LAllZ0, 0);
    for I := 0 to High(CBassTokens) do begin SetLength(LAllZ0, Length(LAllZ0)+1); LAllZ0[High(LAllZ0)] := CBassTokens[I]; end;
    for I := 0 to High(CHarmTokens) do begin SetLength(LAllZ0, Length(LAllZ0)+1); LAllZ0[High(LAllZ0)] := CHarmTokens[I]; end;
    for I := 0 to High(CLeadTokens) do begin SetLength(LAllZ0, Length(LAllZ0)+1); LAllZ0[High(LAllZ0)] := CLeadTokens[I]; end;
    for I := 0 to High(CDrumTokens) do begin SetLength(LAllZ0, Length(LAllZ0)+1); LAllZ0[High(LAllZ0)] := CDrumTokens[I]; end;

    SetLength(LAllZ1, Length(CExprTokens));
    for I := 0 to High(CExprTokens) do LAllZ1[I] := CExprTokens[I];

    SetLength(LAllZ2, Length(CSpaceTokens));
    for I := 0 to High(CSpaceTokens) do LAllZ2[I] := CSpaceTokens[I];

    // Direction convention in WFC: A.NewRule([gdDir], B) means "when A sits at
    // neighbor direction gdDir relative to cell C, C may be B."
    // So Y=0 (Bass) sits gdSouth of Y=1 (Harmony); Z=0 sits gdDown of Z=1; Z=1 sits gdDown of Z=2!

    // --- Z = 0, Y = 0: BASS ---
    LGraph.AddValue('b_rest', LRestW)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['b_rest', 'b_root', 'b_fifth', 'b_oct'])
      .NewRule([gdSouth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdDown], ['fx_norm', 'fx_dark', 'fx_swell']);
    LGraph.AddValue('b_root', LActiveW + 3)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_dark', 'fx_accent']);
    LGraph.AddValue('b_fifth', LActiveW)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['b_rest', 'b_root', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['h_rest', 'h_triad', 'h_sev', 'h_arp'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_dark', 'fx_accent']);
    LGraph.AddValue('b_oct', LActiveW)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['b_rest', 'b_root', 'b_fifth', 'b_walk'])
      .NewRule([gdSouth], ['h_rest', 'h_triad', 'h_sev', 'h_arp'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent']);
    LGraph.AddValue('b_walk', Max(1, LActiveW - 1))
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['b_root', 'b_fifth', 'b_oct'])
      .NewRule([gdSouth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_dark']);

    // --- Z = 0, Y = 1: HARMONY ---
    LGraph.AddValue('h_rest', LRestW + 1)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdNorth], ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_dark', 'fx_swell']);
    LGraph.AddValue('h_triad', LActiveW + 2)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdNorth], ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_dark', 'fx_swell']);
    LGraph.AddValue('h_sev', LActiveW)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), ['I', 'ii', 'IV', 'V', 'vi'])
      .NewRule([gdEast, gdWest], ['h_rest', 'h_triad', 'h_sev', 'h_arp'])
      .NewRule([gdNorth], ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['l_rest', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_swell']);
    LGraph.AddValue('h_sus', Max(1, LActiveW - 1))
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), ['I', 'IV', 'V', 'ii'])
      .NewRule([gdEast, gdWest], ['h_triad', 'h_rest', 'h_arp'])
      .NewRule([gdNorth], ['b_rest', 'b_root', 'b_walk'])
      .NewRule([gdSouth], ['l_rest', 'l_root', 'l_fifth', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_swell']);
    LGraph.AddValue('h_arp', LActiveW)
      .RequireFromPassAt('harmony', MakeGraphOffset(0, 0, 0), LAllChords)
      .NewRule([gdEast, gdWest], ['h_arp', 'h_triad', 'h_sev', 'h_rest'])
      .NewRule([gdNorth], ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk'])
      .NewRule([gdSouth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent']);

    // --- Z = 0, Y = 2: LEAD ---
    LGraph.AddValue('l_rest', LRestW + 1)
      .NewRule([gdEast, gdWest], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_norm', 'fx_dark', 'fx_swell']);
    LGraph.AddValue('l_root', LActiveW + 1)
      .NewRule([gdEast, gdWest], ['l_rest', 'l_third', 'l_fifth', 'l_ninth', 'l_root'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sus', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent', 'fx_swell']);
    LGraph.AddValue('l_third', LActiveW + 1)
      .NewRule([gdEast, gdWest], ['l_rest', 'l_root', 'l_fifth', 'l_sev'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sev', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent', 'fx_swell']);
    LGraph.AddValue('l_fifth', LActiveW + 1)
      .NewRule([gdEast, gdWest], ['l_rest', 'l_third', 'l_root', 'l_sev', 'l_ninth'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent', 'fx_swell']);
    LGraph.AddValue('l_sev', LActiveW)
      .NewRule([gdEast, gdWest], ['l_rest', 'l_fifth', 'l_ninth', 'l_root', 'l_third'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sev', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_swell']);
    LGraph.AddValue('l_ninth', Max(1, LActiveW - 1))
      .NewRule([gdEast, gdWest], ['l_rest', 'l_root', 'l_fifth', 'l_sev'])
      .NewRule([gdNorth], ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp'])
      .NewRule([gdSouth], ['d_rest', 'd_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat'])
      .NewRule([gdDown], ['fx_bright', 'fx_swell', 'fx_norm']);

    // --- Z = 0, Y = 3: DRUMS ---
    LGraph.AddValue('d_rest', LRestW)
      .NewRule([gdEast, gdWest], ['d_kick', 'd_snare', 'd_hat', 'd_openhat', 'd_clap', 'd_kickhat', 'd_rest'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_dark']);
    LGraph.AddValue('d_kick', LActiveW + 2)
      .NewRule([gdEast, gdWest], ['d_hat', 'd_rest', 'd_snare', 'd_clap', 'd_openhat'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_accent', 'fx_dark']);
    LGraph.AddValue('d_kickhat', LActiveW + 2)
      .NewRule([gdEast, gdWest], ['d_hat', 'd_snare', 'd_clap', 'd_openhat', 'd_rest'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_accent', 'fx_bright']);
    LGraph.AddValue('d_snare', LActiveW + 1)
      .NewRule([gdEast, gdWest], ['d_hat', 'd_rest', 'd_kick', 'd_kickhat', 'd_openhat'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_accent', 'fx_bright']);
    LGraph.AddValue('d_clap', LActiveW)
      .NewRule([gdEast, gdWest], ['d_hat', 'd_rest', 'd_kick', 'd_kickhat'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_accent']);
    LGraph.AddValue('d_hat', LActiveW + 2)
      .NewRule([gdEast, gdWest], ['d_kick', 'd_kickhat', 'd_snare', 'd_clap', 'd_hat', 'd_openhat', 'd_rest'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_norm', 'fx_bright', 'fx_dark']);
    LGraph.AddValue('d_openhat', Max(1, LActiveW - 1))
      .NewRule([gdEast, gdWest], ['d_kick', 'd_kickhat', 'd_snare', 'd_hat', 'd_rest'])
      .NewRule([gdNorth], ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth'])
      .NewRule([gdDown], ['fx_bright', 'fx_swell', 'fx_norm']);

    // --- Z = 1: FILTER / DYNAMICS EXPRESSION ---
    LGraph.AddValue('fx_norm', 5)
      .NewRule([gdEast, gdWest, gdNorth, gdSouth], LAllZ1)
      .NewRule([gdUp], LAllZ0)
      .NewRule([gdDown], ['sp_dry', 'sp_echo', 'sp_verb', 'sp_chorus']);
    LGraph.AddValue('fx_bright', 3)
      .NewRule([gdEast, gdWest], ['fx_bright', 'fx_norm', 'fx_accent', 'fx_swell'])
      .NewRule([gdNorth, gdSouth], LAllZ1)
      .NewRule([gdUp], LAllZ0)
      .NewRule([gdDown], ['sp_dry', 'sp_echo', 'sp_verb', 'sp_chorus']);
    LGraph.AddValue('fx_dark', 2)
      .NewRule([gdEast, gdWest], ['fx_dark', 'fx_norm', 'fx_swell'])
      .NewRule([gdNorth, gdSouth], LAllZ1)
      .NewRule([gdUp], LAllZ0)
      .NewRule([gdDown], ['sp_dry', 'sp_verb', 'sp_chorus']);
    LGraph.AddValue('fx_accent', 2)
      .NewRule([gdEast, gdWest], ['fx_norm', 'fx_bright', 'fx_dark'])
      .NewRule([gdNorth, gdSouth], LAllZ1)
      .NewRule([gdUp], LAllZ0)
      .NewRule([gdDown], ['sp_dry', 'sp_echo']);
    LGraph.AddValue('fx_swell', 2)
      .NewRule([gdEast, gdWest], ['fx_swell', 'fx_bright', 'fx_norm', 'fx_dark'])
      .NewRule([gdNorth, gdSouth], LAllZ1)
      .NewRule([gdUp], LAllZ0)
      .NewRule([gdDown], ['sp_verb', 'sp_chorus', 'sp_echo']);

    // --- Z = 2: SPACE / MODULATION FX SEND ---
    LGraph.AddValue('sp_dry', 5)
      .NewRule([gdEast, gdWest], ['sp_dry', 'sp_echo', 'sp_chorus', 'sp_verb'])
      .NewRule([gdNorth, gdSouth], LAllZ2)
      .NewRule([gdUp], LAllZ1);
    LGraph.AddValue('sp_echo', 3)
      .NewRule([gdEast, gdWest], ['sp_echo', 'sp_dry', 'sp_verb'])
      .NewRule([gdNorth, gdSouth], LAllZ2)
      .NewRule([gdUp], ['fx_norm', 'fx_bright', 'fx_accent', 'fx_swell']);
    LGraph.AddValue('sp_verb', 3)
      .NewRule([gdEast, gdWest], ['sp_verb', 'sp_chorus', 'sp_echo', 'sp_dry'])
      .NewRule([gdNorth, gdSouth], LAllZ2)
      .NewRule([gdUp], ['fx_norm', 'fx_bright', 'fx_dark', 'fx_swell']);
    LGraph.AddValue('sp_chorus', 3)
      .NewRule([gdEast, gdWest], ['sp_chorus', 'sp_verb', 'sp_dry'])
      .NewRule([gdNorth, gdSouth], LAllZ2)
      .NewRule([gdUp], ['fx_norm', 'fx_bright', 'fx_dark', 'fx_swell']);

    // Scope each (Y, Z) plane to its semantic domain + groove anchors on downbeats/backbeats!
    for X := 0 to AConfig.Steps - 1 do
    begin
      // Z = 0 role vocabularies
      if (X mod 4) = 0 then
        LGraph.SetAllowedValues(X, 0, 0, ['b_root', 'b_fifth', 'b_oct'])
      else
        LGraph.SetAllowedValues(X, 0, 0, ['b_rest', 'b_root', 'b_fifth', 'b_oct', 'b_walk']);

      if (X mod 8) = 0 then
        LGraph.SetAllowedValues(X, 1, 0, ['h_triad', 'h_sev', 'h_arp'])
      else
        LGraph.SetAllowedValues(X, 1, 0, ['h_rest', 'h_triad', 'h_sev', 'h_sus', 'h_arp']);

      LGraph.SetAllowedValues(X, 2, 0, ['l_rest', 'l_root', 'l_third', 'l_fifth', 'l_sev', 'l_ninth']);

      if (X mod 8) = 0 then
        LGraph.SetAllowedValues(X, 3, 0, ['d_kick', 'd_kickhat'])
      else if ((X mod 8) = 2) or ((X mod 8) = 6) then
        LGraph.SetAllowedValues(X, 3, 0, ['d_snare', 'd_clap'])
      else
        LGraph.SetAllowedValues(X, 3, 0, ['d_rest', 'd_hat', 'd_openhat', 'd_kick', 'd_kickhat']);

      // Z = 1 expression layer & Z = 2 space layer domains
      for Y := 0 to LatticeRoleCount - 1 do
      begin
        LGraph.SetAllowedValues(X, Y, 1, LAllZ1);
        LGraph.SetAllowedValues(X, Y, 2, LAllZ2);
      end;
    end;

    // Apply caller-supplied cell locks on either pass (clamped & validated)
    for I := 0 to High(AConfig.Locks) do
    begin
      if (AConfig.Locks[I].PassIndex < 0) or (AConfig.Locks[I].PassIndex > 1) then
        raise EAudio.Create('Lattice lock pass index must be 0 (harmony) or 1 (lattice)');
      if (AConfig.Locks[I].X < 0) or (AConfig.Locks[I].X >= AConfig.Steps) or
        (AConfig.Locks[I].Y < 0) or (AConfig.Locks[I].Y >= LatticeRoleCount) or
        (AConfig.Locks[I].Z < 0) or (AConfig.Locks[I].Z >= LatticeEffectCount) then
        raise EAudio.Create('Lattice lock coordinates out of bounds');
      SetLength(LAllowed, 1);
      LAllowed[0] := AConfig.Locks[I].Token;
      if AConfig.Locks[I].PassIndex = 0 then
      begin
        // Lock harmony column across Y/Z
        LGraph.SwitchToPass('harmony');
        for Z := 0 to LatticeEffectCount - 1 do
          for Y := 0 to LatticeRoleCount - 1 do
            LGraph.SetAllowedValues(AConfig.Locks[I].X, Y, Z, LAllowed);
        LGraph.Entry[AConfig.Locks[I].X, 0, 0].Value := AConfig.Locks[I].Token;
      end
      else
      begin
        LGraph.SwitchToPass('lattice');
        LGraph.SetAllowedValues(AConfig.Locks[I].X, AConfig.Locks[I].Y,
          AConfig.Locks[I].Z, LAllowed);
        LGraph.Entry[AConfig.Locks[I].X, AConfig.Locks[I].Y,
          AConfig.Locks[I].Z].Value := AConfig.Locks[I].Token;
      end;
    end;

    Result := LGraph;
  except
    LGraph.Free;
    raise;
  end;
end;

function ExpressionVelocity(const ABase: Integer; const AExpr: String): Integer;
begin
  Result := ABase;
  if AExpr = 'fx_accent' then Inc(Result, 22)
  else if AExpr = 'fx_bright' then Inc(Result, 10)
  else if AExpr = 'fx_dark' then Dec(Result, 16)
  else if AExpr = 'fx_swell' then Dec(Result, 6);
  Result := Max(28, Min(124, Result));
end;

function SolveMusicLattice(const AConfig: TLatticeMusicConfig): TLatticeSolveResult;
var
  LGraph: TGraph;
  LOptions: TGraphSolveOptions;
  LReport: TGraphSolveReport;
  X, Y, LDeg, LN: Integer;
  LChord, LTok, LExpr, LSpace: String;

  procedure AddEvent(const AStep, ADur, ARole, ANote, AVel: Integer;
    const AExpr, ASpace: String; const AIsDrum: Boolean; const ADrum: TPercussionKind);
  var
    LAt: Integer;
  begin
    LAt := Length(Result.Events);
    SetLength(Result.Events, LAt + 1);
    Result.Events[LAt].Step := AStep;
    Result.Events[LAt].DurationSteps := ADur;
    Result.Events[LAt].Role := ARole;
    Result.Events[LAt].MidiNote := ANote;
    Result.Events[LAt].Velocity := AVel;
    Result.Events[LAt].EffectTag := AExpr;
    Result.Events[LAt].SpaceTag := ASpace;
    Result.Events[LAt].IsDrum := AIsDrum;
    Result.Events[LAt].DrumKind := ADrum;
  end;

begin
  if (AConfig.Steps < 4) or (AConfig.Steps > 64) then
    raise EAudio.Create('WFC music lattice steps must be 4..64');
  if (AConfig.TempoBpm < 50) or (AConfig.TempoBpm > 220) then
    raise EAudio.Create('WFC music lattice tempo must be 50..220 BPM');
  if (AConfig.Tonic < 0) or (AConfig.Tonic > 11) then
    raise EAudio.Create('WFC music lattice tonic must be 0..11');

  Result := Default(TLatticeSolveResult);
  Result.Steps := AConfig.Steps;
  Result.TempoBpm := AConfig.TempoBpm;
  Result.Tonic := AConfig.Tonic;
  Result.Scale := AConfig.Scale;
  Result.CyclicLoop := AConfig.CyclicLoop;
  Result.Seed := AConfig.Seed;

  LGraph := BuildLatticeGraph(AConfig);
  try
    LOptions := DefaultGraphSolveOptions;
    LOptions.MaxBacktracks := 512;
    Result.Solved := LGraph.TrySolve(LOptions, LReport);
    Result.Topology := InspectGraphTopology(LGraph);
    Result.HarmonyCells := InspectGraphPassCells(LGraph, 0);
    Result.LatticeCells := InspectGraphPassCells(LGraph, 1);

    if not Result.Solved then
    begin
      Result.FailureDetail := 'WFC contradiction in pass ' +
        IntToStr(LReport.FailedPassIndex) + ' (status ' +
        IntToStr(Ord(LReport.Status)) + ')';
      Exit;
    end;

    SetLength(Result.Chords, AConfig.Steps);
    for X := 0 to AConfig.Steps - 1 do
    begin
      LChord := LGraph.PassGraph[0].Entry[X, 0, 0].Value;
      Result.Chords[X] := LChord;
      LDeg := ChordDegree(LChord);

      for Y := 0 to LatticeRoleCount - 1 do
      begin
        LTok := LGraph.PassGraph[1].Entry[X, Y, 0].Value;
        LExpr := LGraph.PassGraph[1].Entry[X, Y, 1].Value;
        LSpace := LGraph.PassGraph[1].Entry[X, Y, 2].Value;

        case Y of
          0: // Bass
            begin
              if LTok = 'b_root' then
                AddEvent(X, 2, 0, ScaleMidi(AConfig.Tonic, AConfig.Scale, 3, LDeg),
                  ExpressionVelocity(102, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'b_fifth' then
                AddEvent(X, 1, 0, ScaleMidi(AConfig.Tonic, AConfig.Scale, 3, LDeg + 4),
                  ExpressionVelocity(94, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'b_oct' then
                AddEvent(X, 1, 0, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg),
                  ExpressionVelocity(92, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'b_walk' then
                AddEvent(X, 1, 0, ScaleMidi(AConfig.Tonic, AConfig.Scale, 3, LDeg + 2),
                  ExpressionVelocity(88, LExpr), LExpr, LSpace, False, pkKick);
            end;
          1: // Harmony
            begin
              if LTok = 'h_triad' then
              begin
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg),
                  ExpressionVelocity(74, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 2),
                  ExpressionVelocity(70, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 4),
                  ExpressionVelocity(68, LExpr), LExpr, LSpace, False, pkKick);
              end
              else if LTok = 'h_sev' then
              begin
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg),
                  ExpressionVelocity(72, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 2),
                  ExpressionVelocity(68, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 4),
                  ExpressionVelocity(66, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 6),
                  ExpressionVelocity(64, LExpr), LExpr, LSpace, False, pkKick);
              end
              else if LTok = 'h_sus' then
              begin
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg),
                  ExpressionVelocity(72, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 3),
                  ExpressionVelocity(68, LExpr), LExpr, LSpace, False, pkKick);
                AddEvent(X, 2, 1, ScaleMidi(AConfig.Tonic, AConfig.Scale, 4, LDeg + 4),
                  ExpressionVelocity(66, LExpr), LExpr, LSpace, False, pkKick);
              end
              else if LTok = 'h_arp' then
              begin
                LN := ScaleMidi(AConfig.Tonic, AConfig.Scale, 5, LDeg + ((X mod 3) * 2));
                AddEvent(X, 1, 1, LN, ExpressionVelocity(76, LExpr), LExpr, LSpace, False, pkKick);
              end;
            end;
          2: // Lead
            begin
              if LTok = 'l_root' then
                AddEvent(X, 1, 2, ScaleMidi(AConfig.Tonic, AConfig.Scale, 6, LDeg),
                  ExpressionVelocity(88, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'l_third' then
                AddEvent(X, 1, 2, ScaleMidi(AConfig.Tonic, AConfig.Scale, 6, LDeg + 2),
                  ExpressionVelocity(86, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'l_fifth' then
                AddEvent(X, 2, 2, ScaleMidi(AConfig.Tonic, AConfig.Scale, 6, LDeg + 4),
                  ExpressionVelocity(88, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'l_sev' then
                AddEvent(X, 1, 2, ScaleMidi(AConfig.Tonic, AConfig.Scale, 6, LDeg + 6),
                  ExpressionVelocity(84, LExpr), LExpr, LSpace, False, pkKick)
              else if LTok = 'l_ninth' then
                AddEvent(X, 1, 2, ScaleMidi(AConfig.Tonic, AConfig.Scale, 6, LDeg + 8),
                  ExpressionVelocity(82, LExpr), LExpr, LSpace, False, pkKick);
            end;
          3: // Drums
            begin
              if LTok = 'd_kick' then
                AddEvent(X, 1, 3, PercussionKey(pkKick), ExpressionVelocity(110, LExpr), LExpr, LSpace, True, pkKick)
              else if LTok = 'd_kickhat' then
              begin
                AddEvent(X, 1, 3, PercussionKey(pkKick), ExpressionVelocity(108, LExpr), LExpr, LSpace, True, pkKick);
                AddEvent(X, 1, 3, PercussionKey(pkClosedHat), ExpressionVelocity(72, LExpr), LExpr, LSpace, True, pkClosedHat);
              end
              else if LTok = 'd_snare' then
                AddEvent(X, 1, 3, PercussionKey(pkSnare), ExpressionVelocity(102, LExpr), LExpr, LSpace, True, pkSnare)
              else if LTok = 'd_clap' then
                AddEvent(X, 1, 3, PercussionKey(pkClap), ExpressionVelocity(94, LExpr), LExpr, LSpace, True, pkClap)
              else if LTok = 'd_hat' then
                AddEvent(X, 1, 3, PercussionKey(pkClosedHat), ExpressionVelocity(70, LExpr), LExpr, LSpace, True, pkClosedHat)
              else if LTok = 'd_openhat' then
                AddEvent(X, 1, 3, PercussionKey(pkOpenHat), ExpressionVelocity(78, LExpr), LExpr, LSpace, True, pkOpenHat);
            end;
        end;
      end;
    end;
  finally
    LGraph.Free;
  end;
end;

function RenderMusicLattice(const ASolved: TLatticeSolveResult;
  const AConfig: TLatticeMusicConfig; const ASampleRate: Integer): TAudioClip;
var
  LEngine: TPythianSynthEngine;
  LStepSec, LTotalSec, LGate: Double;
  I, LEchoCnt, LVerbCnt, LChorusCnt: Integer;
  LEv: TLatticeNoteEvent;
  LDelay, LReverb, LChorus: TCatalogEffectSettings;
  LBassP, LHarmP, LLeadP: String;
begin
  if not ASolved.Solved then
    raise EAudio.Create('Cannot render an unsolved WFC music lattice');

  LStepSec := 30.0 / ASolved.TempoBpm; // 8th note = half a beat
  LTotalSec := ASolved.Steps * LStepSec + 1.25;

  LBassP := AConfig.BassPatch; if LBassP = '' then LBassP := 'analog-bass';
  LHarmP := AConfig.HarmonyPatch; if LHarmP = '' then LHarmP := 'unison-pad';
  LLeadP := AConfig.LeadPatch; if LLeadP = '' then LLeadP := 'acid-lead';

  // Tally Z=2 spatial FX choices from the solved 3D lattice to drive real channel/master FX!
  LEchoCnt := 0;
  LVerbCnt := 0;
  LChorusCnt := 0;
  for I := 0 to High(ASolved.Events) do
  begin
    if ASolved.Events[I].SpaceTag = 'sp_echo' then Inc(LEchoCnt)
    else if ASolved.Events[I].SpaceTag = 'sp_verb' then Inc(LVerbCnt)
    else if ASolved.Events[I].SpaceTag = 'sp_chorus' then Inc(LChorusCnt);
  end;

  LEngine := TPythianSynthEngine.Create(ASampleRate, 4, Cardinal(ASolved.Seed), 192);
  try
    LEngine.LoadBuiltInPatch(0, LBassP);
    LEngine.LoadBuiltInPatch(1, LHarmP);
    LEngine.LoadBuiltInPatch(2, LLeadP);
    LEngine.SetChannelGain(0, 0.92);
    LEngine.SetChannelGain(1, 0.56);
    LEngine.SetChannelGain(2, 0.68);
    LEngine.SetDrumGain(0.82);

    if LChorusCnt > 0 then
    begin
      LChorus := DefaultCatalogEffect(ceChorus);
      LEngine.AddChannelEffect(1, LChorus);
    end;
    if LEchoCnt > 0 then
    begin
      LDelay := DefaultCatalogEffect(ceDelay);
      // Tempo-synced dotted-eighth echo!
      LDelay.Values[0] := Min(1500.0, LStepSec * 1500.0);
      LDelay.Values[3] := 0.34;
      LDelay.Values[4] := Min(0.38, 0.14 + 0.015 * LEchoCnt);
      LEngine.AddChannelEffect(2, LDelay);
    end;
    if LVerbCnt > 0 then
    begin
      LReverb := DefaultCatalogEffect(ceReverb);
      LReverb.Values[4] := Min(0.32, 0.12 + 0.01 * LVerbCnt);
      LEngine.AddMasterEffect(LReverb);
    end;

    for I := 0 to High(ASolved.Events) do
    begin
      LEv := ASolved.Events[I];
      if LEv.IsDrum then
        LEngine.ScheduleDrum(LEv.DrumKind, LEv.Velocity, LEv.Step * LStepSec)
      else
      begin
        LGate := LEv.DurationSteps * LStepSec * 0.86;
        if LEv.EffectTag = 'fx_accent' then LGate := LEv.DurationSteps * LStepSec * 0.65
        else if LEv.EffectTag = 'fx_swell' then LGate := LEv.DurationSteps * LStepSec * 0.98;
        LEngine.ScheduleNote(LEv.Role, LEv.MidiNote, LEv.Velocity,
          LEv.Step * LStepSec, Max(0.04, LGate));
      end;
    end;

    Result := LEngine.RenderClip(LTotalSec);
  finally
    LEngine.Free;
  end;
end;

end.
