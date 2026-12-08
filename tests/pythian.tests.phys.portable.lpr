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
program pythian.tests.phys.portable;

{$mode delphi}
{$H+}

{ Verifies 100% pure-Pascal pas2js / Node.js portability of all 5 Physical
  Modeling Synthesis phases (SAV stiff string, frets, pickups, WDF tube amp,
  nonlinear speaker, orthotropic modal body + Helmholtz, thermal bow,
  Hunt-Crossley felt hammer, 3D mesh modal extraction, and role renderer). }

uses
  SysUtils, Math,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.linalg,
  pythian.phys.strings.sav,
  pythian.phys.exciter.pluck,
  pythian.phys.exciter.bow,
  pythian.phys.exciter.hammer,
  pythian.phys.body.modal,
  pythian.phys.body.mesh,
  pythian.phys.obstacles.world,
  pythian.phys.pickup,
  pythian.phys.amp.wdf,
  pythian.phys.speaker,
  pythian.phys.performer.fretted,
  pythian.phys.performer.bowed,
  pythian.phys.telemetry,
  pythian.phys.rig,
  pythian.phys.section,
  pythian.phys.render;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

procedure RunPortableRigCheck(const AInstId: String; const AMidi: Integer;
  const AFrames: Integer);
var
  LLedgers: TPhysicalRoleLedgers;
  LRes: TPhysicalRoleRenderResults;
  LNote: TMusicalNoteRequest;
  LAc: TAcousticProfile;
begin
  InitPhysicalRoleLedgers(LLedgers);
  LLedgers[2].DefaultInstrumentId := AInstId;
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 0;
  LNote.EndFrame := AFrames - 4000;
  LNote.MidiNote := AMidi;
  LNote.Velocity01 := 0.85;
  LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, AInstId);

  LAc := DefaultAcousticProfile;
  RenderPhysicalRoleStemsParallel(LLedgers, 24000, AFrames, pqtDraft, LAc, 0, 777, LRes);
  Check(LRes[2].Active, AInstId + ' active');
  Check((LRes[2].RmsLevel > 0.005) and (not IsNan(LRes[2].RmsLevel)),
    AInstId + ' finite audible RMS');
  WriteLn('PASS portable ', AInstId, ' RMS=', FloatToStr(Round(LRes[2].RmsLevel * 10000) / 10000));
end;

procedure RunPortableMeshCheck;
var
  LMesh: TPhysBodyMesh;
  LProf: TPhysicalRigProfile;
  LModes: TBodyEigenModes;
begin
  LMesh := BuildParametricSoundboardMesh(0.46, 0.36, 0.004, 7, 5);
  LProf := DefaultPhysicalRigProfile(pikAcousticSteelGuitar, pqtDraft);
  LModes := ExtractBodyModesFromMesh(LMesh, LProf.Body, 48);
  Check(Length(LModes) >= 8, 'Portable 3D mesh modal extraction produced >= 8 eigenmodes');
  Check((LModes[0].FreqHz > 40.0) and (LModes[0].FreqHz < 500.0), 'Portable 3D mesh f0 physical range');
  WriteLn('PASS portable 3D mesh modal extraction: modes=', Length(LModes),
    ' f0=', FloatToStr(Round(LModes[0].FreqHz * 10) / 10), ' Hz');
end;

begin
  RunPortableRigCheck('fuzz-guitar', 64, 12000);
  RunPortableRigCheck('acoustic-guitar', 52, 12000);
  RunPortableRigCheck('solo-violin', 69, 14000);
  RunPortableRigCheck('grand-piano', 60, 12000);
  RunPortableMeshCheck;
  WriteLn('ALL PORTABLE PHYSICAL MODELING CHECKS PASSED.');
end.
