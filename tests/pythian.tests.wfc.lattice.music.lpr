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
program pythian_tests_wfc_lattice_music;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.wfc.lattice.music;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

procedure RunTests;
var
  LCfg: TLatticeMusicConfig;
  LSolved, LReplay, LOpen: TLatticeSolveResult;
  LClip: TAudioClip;
  I: Integer;
  LHasBass, LHasHarm, LHasLead, LHasDrum: Boolean;
  LEnergy: Double;
begin
  LCfg := DefaultLatticeMusicConfig;
  LCfg.Steps := 16;
  LCfg.TempoBpm := 120;
  LCfg.Tonic := 2; // D minor
  LCfg.Scale := lmsMinor;
  LCfg.CyclicLoop := True;
  LCfg.Seed := 4242;

  // Lock chord at step 8 to IV and lead at step 4 to l_fifth
  SetLength(LCfg.Locks, 2);
  LCfg.Locks[0].PassIndex := 0;
  LCfg.Locks[0].X := 8;
  LCfg.Locks[0].Y := 0;
  LCfg.Locks[0].Z := 0;
  LCfg.Locks[0].Token := 'IV';

  LCfg.Locks[1].PassIndex := 1;
  LCfg.Locks[1].X := 4;
  LCfg.Locks[1].Y := 2;
  LCfg.Locks[1].Z := 0;
  LCfg.Locks[1].Token := 'l_fifth';

  LSolved := SolveMusicLattice(LCfg);
  Check(LSolved.Solved, '3D cyclic music lattice must solve: ' + LSolved.FailureDetail);
  Check(LSolved.Topology.PassCount = 2, 'Topology reports 2 passes');
  Check((LSolved.Topology.Passes[0].LabelText = 'harmony') and
    (LSolved.Topology.Passes[1].LabelText = 'lattice'), 'Pass names match');
  Check((LSolved.Topology.Passes[1].Width = 16) and
    (LSolved.Topology.Passes[1].Height = 4) and
    (LSolved.Topology.Passes[1].Depth = 3), '3D dimensions 16x4x3');
  Check((LSolved.Topology.Passes[1].AxisX = 'step') and
    (LSolved.Topology.Passes[1].AxisY = 'role') and
    (LSolved.Topology.Passes[1].AxisZ = 'effect'), 'Semantic axis names');
  Check(LSolved.Topology.Passes[1].WrapX and
    (not LSolved.Topology.Passes[1].WrapY) and
    (not LSolved.Topology.Passes[1].WrapZ), 'Cylindrical per-axis wrap flags');
  Check(Length(LSolved.LatticeCells) = 192, 'All 192 3D cells inspected');
  Check(LSolved.Chords[8] = 'IV', 'User harmony lock respected');

  // Verify all 4 roles produced events
  LHasBass := False; LHasHarm := False; LHasLead := False; LHasDrum := False;
  for I := 0 to High(LSolved.Events) do
  begin
    case LSolved.Events[I].Role of
      0: LHasBass := True;
      1: LHasHarm := True;
      2: LHasLead := True;
      3: LHasDrum := True;
    end;
    Check(LSolved.Events[I].EffectTag <> '', 'Every event carries Z=1 expression tag');
    Check(LSolved.Events[I].SpaceTag <> '', 'Every event carries Z=2 space tag');
  end;
  Check(LHasBass and LHasHarm and LHasLead and LHasDrum,
    '3D lattice generates bass, harmony, lead, and drums');

  // Deterministic replay for identical seed
  LReplay := SolveMusicLattice(LCfg);
  Check(LReplay.Solved and (Length(LReplay.Events) = Length(LSolved.Events)),
    'Identical seed replays identical event count');
  for I := 0 to High(LSolved.Events) do
    Check((LReplay.Events[I].MidiNote = LSolved.Events[I].MidiNote) and
      (LReplay.Events[I].EffectTag = LSolved.Events[I].EffectTag) and
      (LReplay.Events[I].SpaceTag = LSolved.Events[I].SpaceTag),
      'Identical seed replays identical 3D lattice decisions');

  // Open non-cyclic mode (WrapX=False)
  LCfg.CyclicLoop := False;
  LOpen := SolveMusicLattice(LCfg);
  Check(LOpen.Solved and (not LOpen.Topology.Passes[1].WrapX),
    'Open (non-cyclic) 3D lattice solves with WrapX=False');

  // Render audio through Pythian traditional synthesis engine
  LClip := RenderMusicLattice(LSolved, LCfg, 24000);
  try
    Check((LClip.Channels = 2) and (LClip.FrameCount > 96000),
      'Rendered stereo audio matches musical length');
    LEnergy := 0;
    for I := 0 to LClip.FrameCount - 1 do
    begin
      Check((not IsNan(LClip.SampleAt(I, 0))) and (Abs(LClip.SampleAt(I, 0)) <= 2.0),
        'Rendered sample finite and bounded');
      LEnergy := LEnergy + Abs(LClip.SampleAt(I, 0)) + Abs(LClip.SampleAt(I, 1));
    end;
    Check(LEnergy > 100.0, 'Rendered 3D lattice produces rich audible music');
  finally
    LClip.Free;
  end;
end;

begin
  RunTests;
  WriteLn('PASS wfc 3D music lattice: ', GChecks, ' checks');
end.
