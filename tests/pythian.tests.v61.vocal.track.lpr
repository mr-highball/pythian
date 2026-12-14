(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian.tests.v61.vocal.track;

{$mode delphi}
{$H+}

uses
  SysUtils, Math, fpjson,
  pythian.audio, pythian.chord, pythian.acoustic.profile,
  pythian.music.observations, pythian.music.proposal,
  pythian.vocal.blueprint, pythian.midi.smf,
  pythian.wfc.style.learner, pythian.wfc.production, pythian.wfc.phrase,
  pythian.tools.studio.vocal.master;

var
  GPassCount: Integer = 0;
  GFailCount: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassCount)
  else
  begin
    Inc(GFailCount);
    WriteLn('FAIL: ', AMsg);
  end;
end;

procedure TestStereoMidSideVocalSeparation;
var
  LSamps, LMonoSamps: TAudioSamples;
  LStereoClip, LMonoClip: TAudioClip;
  LObsInc, LObsRem, LObsSplit, LObsMono: TMusicalObservations;
  LGridSplit: TProposedMusicalGrid;
  LVoxBank: TLearnedMotifBank;
  LProf: TAcousticProfile;
  I, LActiveVoxCells, LBreathBreaks: Integer;
  T, LBass, LPadL, LLeadR, LVoxC, LVoxEnv: Double;
begin
  { Build 8-second 48 kHz stereo mix:
    - Dead-center Bass E2 (82.41 Hz) -> MUST survive < 220 Hz untouched
    - Hard-panned Left Guitar chord E3+B3 -> MUST survive in Harmony
    - Hard-panned Right Lead A4 (440 Hz) -> MUST survive in Lead
    - Dead-center Singing Vocal G4 (392 Hz) / B4 (493.88 Hz) with breath rests }
  SetLength(LSamps, 48000 * 8 * 2);
  SetLength(LMonoSamps, 48000 * 4);
  for I := 0 to 48000 * 8 - 1 do
  begin
    T := I / 48000.0;
    LBass := 0.24 * Sin(2.0 * Pi * 82.41 * T);
    LPadL := 0.16 * Sin(2.0 * Pi * 164.81 * T) + 0.14 * Sin(2.0 * Pi * 246.94 * T);
    LLeadR := 0.15 * Sin(2.0 * Pi * 440.0 * T);
    { Singer sings 0..2.5s (G4=392Hz), breathes 2.5..3.5s, sings 3.5..6.5s (B4=493.88Hz), breathes 6.5..8s }
    if (T < 2.5) then
    begin
      LVoxEnv := 1.0;
      LVoxC := 0.34 * Sin(2.0 * Pi * 392.00 * T) + 0.12 * Sin(2.0 * Pi * 784.00 * T);
    end
    else if (T >= 3.5) and (T < 6.5) then
    begin
      LVoxEnv := 1.0;
      LVoxC := 0.34 * Sin(2.0 * Pi * 493.88 * T) + 0.12 * Sin(2.0 * Pi * 987.77 * T);
    end
    else
    begin
      LVoxEnv := 0.0;
      LVoxC := 0.0;
    end;
    LVoxC := LVoxC * LVoxEnv;
    LSamps[I * 2]     := ToFloat32(LBass + LPadL + LVoxC);
    LSamps[I * 2 + 1] := ToFloat32(LBass + LLeadR + LVoxC);
    if I < 48000 * 4 then
      LMonoSamps[I] := ToFloat32(LBass + LVoxC);
  end;

  LStereoClip := TAudioClip.Create(48000, 2, LSamps);
  LMonoClip := TAudioClip.Create(48000, 1, LMonoSamps);
  try
    LObsInc := MeasureMusicalObservations(LStereoClip, vmInclude);
    LObsRem := MeasureMusicalObservations(LStereoClip, vmRemove);
    LObsSplit := MeasureMusicalObservations(LStereoClip, vmSplit);
    LObsMono := MeasureMusicalObservations(LMonoClip, vmSplit);

    AssertTrue(LObsInc.VocalMode = vmInclude, 'vmInclude retains default vocal mode');
    AssertTrue((LObsRem.VocalMode = vmRemove) and LObsRem.VocalSeparationAvailable and (not LObsRem.VocalMonoFallback),
      'vmRemove activates stereo Mid/Side vocal attenuation cleanly');
    AssertTrue((LObsSplit.VocalMode = vmSplit) and LObsSplit.VocalSeparationAvailable and (not LObsSplit.VocalMonoFallback),
      'vmSplit activates stereo Mid/Side vocal separation cleanly');
    AssertTrue(LObsSplit.VocalPresenceRatio > 0.15,
      Format('vmSplit detects vocal presence ratio > 15%% (got %.3f)', [LObsSplit.VocalPresenceRatio]));
    AssertTrue(LObsMono.VocalMonoFallback,
      'Mono source honestly sets VocalMonoFallback=True');

    LGridSplit := ProposeMusicalGrid(LObsSplit, 48000, LStereoClip.FrameCount, 500000);
    AssertTrue(Length(LGridSplit.VocalCells) = Length(LGridSplit.Frames),
      'ProposeMusicalGrid populates aligned VocalCells in vmSplit mode');
    LActiveVoxCells := 0;
    LBreathBreaks := 0;
    for I := 0 to High(LGridSplit.VocalCells) do
    begin
      if (LGridSplit.VocalCells[I].Action <> caRest) and (LGridSplit.VocalCells[I].Pitch >= 45) then
        Inc(LActiveVoxCells);
      if LGridSplit.VocalCells[I].PhraseBreakAfter then
        Inc(LBreathBreaks);
    end;
    AssertTrue(LActiveVoxCells >= 6,
      Format('VocalCells captured real sung notes (active=%d)', [LActiveVoxCells]));
    AssertTrue(LBreathBreaks >= 1,
      Format('VocalCells detected authentic breath phrase break(s) (breaks=%d)', [LBreathBreaks]));

    LProf := DefaultAcousticProfile;
    LVoxBank := LearnVocalMotifBankFromGrid(LGridSplit, LProf, 'test-stereo-vocal');
    AssertTrue(LVoxBank.Valid and (Length(LVoxBank.Motifs) >= 1),
      Format('LearnVocalMotifBankFromGrid mines valid vocal motif bank (motifs=%d)', [Length(LVoxBank.Motifs)]));
  finally
    LMonoClip.Free;
    LStereoClip.Free;
  end;
end;

procedure TestPhraseVocalCallAndResponseAndGuideSynth;
var
  LProf: TAcousticProfile;
  LProd: TProductionPlan;
  LPhrOpts: TPhraseGraphOptions;
  LPhrPlan: TPhrasePlan;
  I, LVoxActiveCnt, LVoxBreathCnt: Integer;
  LEvents: TVocalScoreEvents;
  LStem, LMaster, LHarm, LLead: TAudioSamples;
  LPeakVox, LHarmRmsDuringVox, LHarmRmsDuringSilence: Double;
begin
  LProf := DefaultAcousticProfile;
  LProd := SolveWfcProductionPlan(16, LProf, 2026);
  LPhrOpts := DefaultPhraseGraphOptions(16, 2026, LProf, LProd);
  LPhrOpts.HasVocalTrack := True;
  LPhrOpts.VocalMotifCount := 4;
  LPhrPlan := SolvePhrasePlan(LPhrOpts);

  AssertTrue(LPhrPlan.Solved and (Length(LPhrPlan.Phrases) = 8), 'Phrase WFC solved 8 phrases with VocalTrack enabled');
  LVoxActiveCnt := 0;
  LVoxBreathCnt := 0;
  for I := 0 to High(LPhrPlan.Phrases) do
  begin
    if LPhrPlan.Phrases[I].VocalActive then Inc(LVoxActiveCnt);
    if LPhrPlan.Phrases[I].VocalBreathBar then Inc(LVoxBreathCnt);
  end;
  AssertTrue((LVoxActiveCnt >= 4) and (LVoxBreathCnt >= 1),
    Format('Phrase WFC balances vocal singing (%d) & breath breaks (%d)', [LVoxActiveCnt, LVoxBreathCnt]));

  { Render pure-Pascal formant guide vocal stem (vocal-guide-ooh) and verify presence ducking }
  SetLength(LEvents, 3);
  LEvents[0].StartFrame := 0;
  LEvents[0].DurationFrames := 24000;
  LEvents[0].BarIndex := 0;
  LEvents[0].BeatInBar := 0.0;
  LEvents[0].MidiPitch := 64;
  LEvents[0].Velocity := 96;
  LEvents[0].Stress := 2;
  LEvents[0].PhraseId := 0;
  LEvents[0].SectionRole := 'verse';
  LEvents[0].ChordLabel := 'Em';

  LEvents[1].StartFrame := 24000;
  LEvents[1].DurationFrames := 24000;
  LEvents[1].BarIndex := 0;
  LEvents[1].BeatInBar := 1.0;
  LEvents[1].MidiPitch := 67;
  LEvents[1].Velocity := 88;
  LEvents[1].Stress := 1;
  LEvents[1].PhraseId := 0;
  LEvents[1].SectionRole := 'verse';
  LEvents[1].ChordLabel := 'Em';

  LEvents[2].StartFrame := 96000;
  LEvents[2].DurationFrames := 24000;
  LEvents[2].BarIndex := 1;
  LEvents[2].BeatInBar := 0.0;
  LEvents[2].MidiPitch := 71;
  LEvents[2].Velocity := 100;
  LEvents[2].Stress := 2;
  LEvents[2].PhraseId := 1;
  LEvents[2].SectionRole := 'chorus';
  LEvents[2].ChordLabel := 'G';

  LStem := RenderVocalGuideStem(LEvents, 'vocal-guide-ooh', 48000, 144000, 777);
  AssertTrue(Length(LStem) = 144000 * 2, 'RenderVocalGuideStem outputs exact stereo frame buffer');
  LPeakVox := 0.0;
  for I := 0 to High(LStem) do
  begin
    AssertTrue((not IsNan(LStem[I])) and (not IsInfinite(LStem[I])), 'Vocal guide sample is finite');
    if Abs(LStem[I]) > LPeakVox then LPeakVox := Abs(LStem[I]);
  end;
  AssertTrue((LPeakVox > 0.02) and (LPeakVox <= 1.05),
    Format('Guide vocal vocal-guide-ooh renders clean audible audio (peak=%.3f)', [LPeakVox]));

  { Verify presence-pocket ducking lowers Harmony/Lead during active vocal vs silent gap }
  SetLength(LMaster, 144000 * 2);
  SetLength(LHarm, 144000 * 2);
  SetLength(LLead, 144000 * 2);
  for I := 0 to 144000 - 1 do
  begin
    LHarm[I * 2] := ToFloat32(0.30 * Sin(2.0 * Pi * 330.0 * (I / 48000.0)));
    LHarm[I * 2 + 1] := LHarm[I * 2];
    LLead[I * 2] := ToFloat32(0.20 * Sin(2.0 * Pi * 440.0 * (I / 48000.0)));
    LLead[I * 2 + 1] := LLead[I * 2];
    LMaster[I * 2] := LHarm[I * 2] + LLead[I * 2];
    LMaster[I * 2 + 1] := LHarm[I * 2 + 1] + LLead[I * 2 + 1];
  end;
  MixVocalStemWithPresenceDucking(LMaster, LHarm, LLead, LStem, 1.0, 3.5, 15.0, 1.0, 48000);
  LHarmRmsDuringVox := 0.0;
  for I := 10000 to 22000 do LHarmRmsDuringVox := LHarmRmsDuringVox + Sqr(LHarm[I * 2]);
  LHarmRmsDuringVox := Sqrt(LHarmRmsDuringVox / 12001.0);
  LHarmRmsDuringSilence := 0.0;
  for I := 72000 to 84000 do LHarmRmsDuringSilence := LHarmRmsDuringSilence + Sqr(LHarm[I * 2]);
  LHarmRmsDuringSilence := Sqrt(LHarmRmsDuringSilence / 12001.0);
  AssertTrue(LHarmRmsDuringVox < LHarmRmsDuringSilence * 0.90,
    Format('Presence ducking carves vocal pocket in Harmony (active=%.4f vs breath=%.4f)',
      [LHarmRmsDuringVox, LHarmRmsDuringSilence]));
end;

procedure TestVocalBlueprintJsonAndMidiExport;
var
  LEvents, LDecoded: TVocalScoreEvents;
  LMeta, LDecMeta: TVocalScoreMetadata;
  LScoreObj, LBlueObj, LPhr0: TJSONObject;
  LMidi: TMidiBytes;
begin
  LMeta := DefaultVocalScoreMetadata;
  LMeta.TempoBpm := 120.0;
  LMeta.KeyRootPc := 4;
  LMeta.KeyMode := 'minor';
  LMeta.TotalBars := 4;
  LMeta.DurationMs := 8000;
  LMeta.VocalPresence01 := 0.62;

  SetLength(LEvents, 4);
  LEvents[0].StartFrame := 0;     LEvents[0].DurationFrames := 12000; LEvents[0].BarIndex := 0; LEvents[0].BeatInBar := 0.0; LEvents[0].MidiPitch := 64; LEvents[0].Velocity := 98; LEvents[0].Stress := 2; LEvents[0].PhraseId := 0; LEvents[0].SectionRole := 'verse'; LEvents[0].ChordLabel := 'Em';
  LEvents[1].StartFrame := 12000; LEvents[1].DurationFrames := 12000; LEvents[1].BarIndex := 0; LEvents[1].BeatInBar := 0.5; LEvents[1].MidiPitch := 67; LEvents[1].Velocity := 80; LEvents[1].Stress := 0; LEvents[1].PhraseId := 0; LEvents[1].SectionRole := 'verse'; LEvents[1].ChordLabel := 'Em';
  LEvents[2].StartFrame := 24000; LEvents[2].DurationFrames := 24000; LEvents[2].BarIndex := 0; LEvents[2].BeatInBar := 1.0; LEvents[2].MidiPitch := 71; LEvents[2].Velocity := 94; LEvents[2].Stress := 1; LEvents[2].PhraseId := 0; LEvents[2].SectionRole := 'verse'; LEvents[2].ChordLabel := 'G';
  LEvents[3].StartFrame := 96000; LEvents[3].DurationFrames := 48000; LEvents[3].BarIndex := 1; LEvents[3].BeatInBar := 0.0; LEvents[3].MidiPitch := 69; LEvents[3].Velocity := 102; LEvents[3].Stress := 2; LEvents[3].PhraseId := 1; LEvents[3].SectionRole := 'chorus'; LEvents[3].ChordLabel := 'Am';

  LScoreObj := EncodeVocalScoreJSON(LEvents, LMeta);
  try
    AssertTrue(DecodeVocalScoreJSON(LScoreObj, LDecoded, LDecMeta), 'Vocal score JSON round-trips cleanly');
    AssertTrue((Length(LDecoded) = 4) and (LDecoded[2].ChordLabel = 'G') and (LDecoded[3].MidiPitch = 69),
      'Decoded vocal score preserves exact pitches, chords, and phrases');
  finally
    LScoreObj.Free;
  end;

  LBlueObj := BuildVocalBlueprintJSON(LEvents, LMeta, True);
  try
    AssertTrue(LBlueObj.Get('format', '') = VocalBlueprintFormat, 'Blueprint carries pythian.vocal.blueprint.v1 format');
    AssertTrue((LBlueObj.Get('total_phrases', 0) = 2) and (LBlueObj.Get('total_syllables', 0) = 4),
      'Blueprint counts exact phrases (2) and syllables (4)');
    LPhr0 := LBlueObj.Arrays['phrases'].Objects[0];
    AssertTrue(LPhr0.Get('stress_pattern', '') = 'S-w-s',
      'Blueprint builds exact S-w-s stress pattern (got ' + LPhr0.Get('stress_pattern', '') + ')');
    AssertTrue(LPhr0.Get('breath_gap_after_ms', Int64(0)) = 1000,
      'Blueprint measures exact 1000 ms breath gap between phrase 0 and phrase 1');
    AssertTrue(LPhr0.Arrays['chord_context'].Count = 2,
      'Blueprint includes distinct chord_context transitions per phrase');
  finally
    LBlueObj.Free;
  end;

  LMidi := ExportVocalBlueprintMidiBytes(LEvents, LMeta);
  AssertTrue((Length(LMidi) >= 48) and
    (LMidi[0] = Ord('M')) and (LMidi[1] = Ord('T')) and (LMidi[2] = Ord('h')) and (LMidi[3] = Ord('d')),
    Format('ExportVocalBlueprintMidiBytes generates valid Standard MIDI File (%d bytes)', [Length(LMidi)]));
end;

begin
  try
    TestStereoMidSideVocalSeparation;
    TestPhraseVocalCallAndResponseAndGuideSynth;
    TestVocalBlueprintJsonAndMidiExport;
    WriteLn(Format('v61 vocal separation, track & blueprint tests: %d passed, %d failed', [GPassCount, GFailCount]));
    if GFailCount > 0 then ExitCode := 1;
  except
    on E: Exception do
    begin
      WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
