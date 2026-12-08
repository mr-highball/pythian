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
program pythian.tests.phys.render;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Math,
  pythian.audio,
  pythian.hash,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.phys.render;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AMsg);
    Halt(1);
  end;
end;

function HashFloatSamples(const ASamples: TPhysFloatSamples): String;
var
  LBytes: array of Byte;
  LH: TSha256Hasher;
begin
  if Length(ASamples) = 0 then Exit('empty');
  SetLength(LBytes, Length(ASamples) * SizeOf(Single));
  Move(ASamples[0], LBytes[0], Length(LBytes));
  LH := TSha256Hasher.Create;
  try
    LH.Update(LBytes, 0, Length(LBytes));
    Result := LH.Finish;
  finally
    LH.Free;
  end;
  Check(Length(Result) = 64, 'SHA-256 hex length');
end;

procedure TestAllCatalogMappings;
const
  CIds: array[0..32] of String = (
    'clean-guitar', 'crunch-guitar', 'fuzz-guitar', 'jazz-guitar',
    'picked-rock-bass', 'fingered-ebass', 'slap-bass',
    'acoustic-guitar', 'nylon-guitar', 'mandolin', 'banjo', 'charango',
    'cuatro', 'appalachian-dulcimer', 'concert-harp', 'kora', 'upright-bass', 'guitarron',
    'sitar', 'biwa', 'shamisen', 'koto', 'oud', 'berimbau',
    'solo-violin', 'folk-fiddle', 'bowed-viola', 'solo-cello', 'cello-bass',
    'bowed-strings', 'pizzicato-strings',
    'grand-piano', 'harpsichord'
  );
var
  I: Integer;
  LKind: TPhysicalInstrumentKind;
  LProf: TPhysicalRigProfile;
begin
  for I := 0 to High(CIds) do
  begin
    Check(TryMapRecipeIdToPhysicalKind(CIds[I], LKind), 'Map catalog ID: ' + CIds[I]);
    LProf := DefaultPhysicalRigProfile(LKind, pqtDraft);
    Check(Length(LProf.Strings) >= 1, 'Strings defined for ' + CIds[I]);
  end;
  Check(TryMapRecipeIdToPhysicalKind('upright-piano', LKind), 'Map upright-piano');
  Check(TryMapRecipeIdToPhysicalKind('clavinet', LKind), 'Map clavinet');
  Check(not TryMapRecipeIdToPhysicalKind('analog-bass', LKind), 'Electronic synth excluded');
  Check(not TryMapRecipeIdToPhysicalKind('unison-pad', LKind), 'Electronic pad excluded');
  WriteLn('PASS: All 35 string catalog IDs mapped cleanly; electronic synths excluded.');
end;

procedure TestParallelVsSequentialDeterminismAndDynamicSwitch;
const
  CRate = 48000;
  CTotalFrames = 48000 * 3; { 3.0 seconds }
var
  LLedgers: TPhysicalRoleLedgers;
  LPar, LSeq: TPhysicalRoleRenderResults;
  LAcBright, LAcDark: TAcousticProfile;
  LResBright, LResDark: TPhysicalRoleRenderResult;
  LNote: TMusicalNoteRequest;
  I, R: Integer;
  HPar, HSeq: String;
  LDiff: Double;
begin
  InitPhysicalRoleLedgers(LLedgers);
  LLedgers[0].DefaultInstrumentId := 'picked-rock-bass';
  LLedgers[1].DefaultInstrumentId := 'clean-guitar';
  LLedgers[2].DefaultInstrumentId := 'fuzz-guitar';

  { Bass: 4 steady eighth/quarter root hits }
  for I := 0 to 3 do
  begin
    LNote := Default(TMusicalNoteRequest);
    LNote.StartFrame := Int64(I) * 24000;
    LNote.EndFrame := LNote.StartFrame + 20000;
    LNote.MidiNote := 40 + (I mod 2) * 3;
    LNote.Velocity01 := 0.85;
    LNote.ChordGroupId := -1;
    AppendPhysicalLedgerNote(LLedgers[0], LNote, 'picked-rock-bass');
  end;

  { Harmony: Dynamic Graph 2 mid-song switch clean-guitar -> crunch-guitar! }
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 0; LNote.EndFrame := 40000; LNote.MidiNote := 52; LNote.Velocity01 := 0.72; LNote.ChordGroupId := 1;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'clean-guitar');
  LNote.MidiNote := 59;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'clean-guitar');

  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 48000; LNote.EndFrame := 92000; LNote.MidiNote := 40; LNote.Velocity01 := 0.92; LNote.ChordGroupId := 2;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'crunch-guitar');
  LNote.MidiNote := 47;
  AppendPhysicalLedgerNote(LLedgers[1], LNote, 'crunch-guitar');

  { Lead: singing fuzz notes }
  LNote := Default(TMusicalNoteRequest);
  LNote.StartFrame := 12000; LNote.EndFrame := 56000; LNote.MidiNote := 64; LNote.Velocity01 := 0.88; LNote.Expressive01 := 0.85; LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');
  LNote.StartFrame := 60000; LNote.EndFrame := 102000; LNote.MidiNote := 67; LNote.Velocity01 := 0.92; LNote.Expressive01 := 0.90; LNote.ChordGroupId := -1;
  AppendPhysicalLedgerNote(LLedgers[2], LNote, 'fuzz-guitar');

  LAcBright := DefaultAcousticProfile;
  LAcBright.Valid := True;
  LAcBright.Brightness01 := 0.85;
  LAcBright.GuitarFuzz01 := 0.85;
  LAcBright.Grit01 := 0.82;
  LAcBright.SubWeight01 := 0.70;
  LAcBright.AttackSoftness01 := 0.15;
  LAcBright.SpaceTail01 := 0.45;
  LAcBright.MidStereoWidth01 := 0.70;
  LAcBright.DynamicRange01 := 0.50;

  RenderPhysicalRoleStemsParallel(LLedgers, CRate, CTotalFrames, pqtDraft, LAcBright, 4, 202601, LPar);

  for R := 0 to 2 do
  begin
    RenderPhysicalRoleStem(LLedgers[R], CRate, CTotalFrames, pqtDraft, LAcBright, 4, 202601, LSeq[R]);
    Check(LPar[R].Active and LSeq[R].Active, Format('Role %d active', [R]));
    Check(LPar[R].RmsLevel > 0.02, Format('Role %d non-silent RMS=%.4f', [R, LPar[R].RmsLevel]));
    HPar := HashFloatSamples(LPar[R].Samples);
    HSeq := HashFloatSamples(LSeq[R].Samples);
    Check(HPar = HSeq, Format('Role %d parallel vs sequential bit-exact mismatch', [R]));
    WriteLn(Format('PASS: Role %d (%s) parallel==sequential SHA256=%s... RMS=%.4f Peak=%.4f Rigs=%d',
      [R, LPar[R].Summary, Copy(HPar, 1, 12), LPar[R].RmsLevel, LPar[R].PeakLevel, LPar[R].RigCount]));
  end;
  Check(LPar[1].RigCount = 2, 'Dynamic mid-song instrument switch created 2 persistent rigs on Harmony');

  { Verify continuous AcousticProfile adaptation changes physical tone with zero genre branches }
  LAcDark := LAcBright;
  LAcDark.Brightness01 := 0.15;
  LAcDark.GuitarFuzz01 := 0.10;
  LAcDark.Grit01 := 0.12;
  RenderPhysicalRoleStem(LLedgers[2], CRate, CTotalFrames, pqtDraft, LAcBright, 4, 202601, LResBright);
  RenderPhysicalRoleStem(LLedgers[2], CRate, CTotalFrames, pqtDraft, LAcDark, 4, 202601, LResDark);
  LDiff := 0.0;
  for I := 0 to High(LResBright.Samples) do
    LDiff := LDiff + Abs(Double(LResBright.Samples[I]) - Double(LResDark.Samples[I]));
  LDiff := LDiff / Double(Max(1, Length(LResBright.Samples)));
  Check(LDiff > 0.005, Format('AcousticProfile adaptation produced audible physical change (meanDiff=%.5f)', [LDiff]));
  WriteLn(Format('PASS: Continuous AcousticProfile adaptation verified (meanDiff=%.5f).', [LDiff]));
end;

begin
  TestAllCatalogMappings;
  TestParallelVsSequentialDeterminismAndDynamicSwitch;
  WriteLn('ALL PHYSICAL RENDER INTEGRATION CHECKS PASSED.');
end.
