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
  pythian.phys.render,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.tone.rig;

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

procedure RunPortableToneRigCheck;
var
  LP: TToneRigPreset;
  LPresets: TToneRigPresets;
  LProfStock, LProfFuzz, LProfClean: TPhysicalRigProfile;
  LDry, LWet: array of Single;
  I, LFrames: Integer;
  LPhase, LDiffEnergy, LMaxAbs: Double;
  LFx: TCatalogEffectRecipes;
begin
  Check(ClassifyInstrumentToneFamily('fuzz-guitar') = trfElectricGuitar, 'fuzz-guitar family');
  Check(ClassifyInstrumentToneFamily('picked-rock-bass') = trfBass, 'picked-rock-bass family');
  Check(ClassifyInstrumentToneFamily('unison-pad') = trfSynthElectronic, 'unison-pad family');
  Check(ClassifyInstrumentToneFamily('acoustic-guitar') = trfAcousticStrings, 'acoustic-guitar family');

  LPresets := ToneRigPresetsForFamily(trfElectricGuitar);
  Check(Length(LPresets) >= 6, 'Electric guitar preset count >= 6');
  Check(not IsRoleToneRigActive(LPresets[0].Rig), 'Stock preset is bypassed');
  Check(FindToneRigPreset(trfElectricGuitar, 'desert_fuzz', LP), 'Find desert_fuzz');
  Check(IsRoleToneRigActive(LP.Rig), 'desert_fuzz is active');

  LProfStock := DefaultPhysicalRigProfile(pikElectricGuitarClean, pqtDraft);
  LProfFuzz := LProfStock;
  ApplyToneRigToPhysicalProfile(LProfFuzz, LP.Rig);
  Check(LProfFuzz.Amp.InputGainDb > LProfStock.Amp.InputGainDb, 'Fuzz preset increases WDF amp drive');
  Check(LProfFuzz.Amp.FuzzPedalAmount > 0.5, 'Fuzz preset engages WDF fuzz stage');
  Check(LProfFuzz.Speaker.Kind = ckClosed4x12Greenback, 'Fuzz preset selects 4x12 Greenback cab');

  Check(FindToneRigPreset(trfElectricGuitar, 'glass_chorus', LP), 'Find glass_chorus');
  LProfClean := LProfStock;
  ApplyToneRigToPhysicalProfile(LProfClean, LP.Rig);
  Check(LProfClean.Amp.InputGainDb < LProfFuzz.Amp.InputGainDb, 'Clean preset has lower drive than fuzz');
  Check(LProfClean.Pickup.Kind = pkSingleCoil, 'Clean preset selects single-coil pickup');

  Check(FindToneRigPreset(trfSynthElectronic, 'shimmer_cathedral', LP), 'Find shimmer_cathedral');
  LFx := BuildToneRigPostEffects(LP.Rig, False, 48000);
  Check(Length(LFx) >= 3, 'Synth shimmer rig builds multi-effect rack');
  Check(ToneRigExtraTailSeconds(LP.Rig) > 0.5, 'Reverb/delay rig requests extra tail');

  LFrames := 4800;
  SetLength(LDry, LFrames * 2);
  SetLength(LWet, LFrames * 2);
  for I := 0 to LFrames - 1 do
  begin
    LPhase := 2.0 * Pi * 220.0 * I / 48000.0;
    LDry[I * 2] := 0.35 * Sin(LPhase) * Exp(-3.5 * I / LFrames);
    LDry[I * 2 + 1] := LDry[I * 2];
    LWet[I * 2] := LDry[I * 2];
    LWet[I * 2 + 1] := LDry[I * 2 + 1];
  end;
  ApplyToneRigPostChainToStereoSamples(LWet, LFrames, 48000, LP.Rig, False);
  LDiffEnergy := 0.0;
  LMaxAbs := 0.0;
  for I := 0 to High(LWet) do
  begin
    Check((not IsNan(LWet[I])) and (not IsInfinite(LWet[I])), 'Tone rig sample finite');
    if Abs(LWet[I]) > LMaxAbs then LMaxAbs := Abs(LWet[I]);
    LDiffEnergy := LDiffEnergy + Sqr(LWet[I] - LDry[I]);
  end;
  Check(LMaxAbs <= 1.05, 'Tone rig output peak bounded');
  Check(Sqrt(LDiffEnergy / Length(LWet)) > 0.005, 'Active tone rig audibly transforms stereo signal');
  WriteLn('PASS portable tone rig presets + WDF/post-FX DSP (fx=', Length(LFx),
    ' peak=', FloatToStr(Round(LMaxAbs * 1000) / 1000), ')');
end;

begin
  RunPortableRigCheck('fuzz-guitar', 64, 12000);
  RunPortableRigCheck('acoustic-guitar', 52, 12000);
  RunPortableRigCheck('solo-violin', 69, 14000);
  RunPortableRigCheck('grand-piano', 60, 12000);
  RunPortableMeshCheck;
  RunPortableToneRigCheck;
  WriteLn('ALL PORTABLE PHYSICAL MODELING CHECKS PASSED.');
end.
