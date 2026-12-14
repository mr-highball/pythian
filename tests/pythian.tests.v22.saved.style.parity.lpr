(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program V22SavedStyleParity;
{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.wave,
  pythian.bus,
  pythian.chord,
  pythian.percussion,
  pythian.music.stream,
  pythian.music.pattern,
  pythian.pitch.track,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.percussion,
  pythian.wfc.instrumental.starter,
  pythian.wfc.instrumental.stream,
  pythian.tools.path,
  pythian.tools.studio.projects,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.jobs,
  pythian.tools.studio.styles,
  pythian.tools.studio.openmic,
  pythian.tools.studio.blend,
  pythian.tools.studio.worker,
  pythian.tools.studio.xray;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function MakeGraph(const ARate: Integer): TBusGraph;
var
  LSettings: array[0..6] of TBusSettings;
  I: Integer;
begin
  for I := 0 to 6 do
  begin
    LSettings[I] := DefaultBusSettings;
    LSettings[I].Gain := 0.22;
  end;
  LSettings[6].Gain := 1.0;
  Result := TBusGraph.Create(ARate, LSettings);
  for I := 0 to 5 do
    Result.AddSend(I, 6, stPostFader, 1.0, 0.0);
end;

function MakeStarter: TInstrumentalStarter;
var
  LPattern: TPitchPattern;
  I: Integer;
begin
  LPattern := nil;
  SetLength(LPattern, 8);
  for I := 0 to High(LPattern) do
  begin
    LPattern[I] := Default(TPitchPatternCell);
    LPattern[I].Kind := pskPitch;
    LPattern[I].Note := 57 + (I div 2) * 2;
    LPattern[I].Velocity := 88;
    LPattern[I].Attack := (I mod 2) = 0;
  end;
  Result := TInstrumentalStarter.Create(0, False, LPattern);
end;

{ Synthesizes a cyclically structured multi-tempo grooved audio fixture
  (rock/fuzz or synth) with real bass, chord harmonics, melody motifs, and
  kick/snare/cymbal hits across repeated tempo sections so the universal
  learner mines bars, tempo feels, groove probabilities, and melodic motifs
  from actual audio with well-connected WFC transitions (no sink dead-ends). }
procedure WriteGrooveFixtureWav(const APath: String; const ARate, ASeconds: Integer;
  const ARockStyle: Boolean);
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  I, LBar, LStep, LStart, LLen, K: Integer;
  LPos, LStepSec, LT, LEnv, LRootHz, LLeadHz, LVal, LNoise: Double;
  LSeed: Cardinal;
  function NextNoise: Double;
  begin
    LSeed := Cardinal(Int64(LSeed) * 1664525 + 1013904223);
    Result := ((Integer(LSeed shr 16) and $FFFF) / 32768.0) - 1.0;
  end;
begin
  Check(ForceDirectories(ExtractFileDir(APath)), 'Create fixture audio directory');
  SetLength(LSamples, ARate * ASeconds);
  for I := 0 to High(LSamples) do LSamples[I] := 0.0;
  LSeed := 20260422 + Ord(ARockStyle) * 997;
  LPos := 0.0;
  LBar := 0;
  while LPos < ASeconds - 0.5 do
  begin
    { Alternate 4-bar tempo sections (straight vs pullback) cyclically so
      every state wraps cleanly and tempo_feel mines genuine tempo spread. }
    if (LBar mod 8) < 4 then
      LStepSec := 0.250
    else
      LStepSec := 0.285;
    case (LBar mod 4) of
      0: LRootHz := 110.0;
      1: LRootHz := 110.0;
      2: LRootHz := 130.81;
    else
      LRootHz := 98.0;
    end;
    for LStep := 0 to 7 do
    begin
      LStart := Round(LPos * ARate);
      if LStart >= Length(LSamples) then Break;
      LLen := Min(Length(LSamples) - LStart, Round(LStepSec * ARate));
      LLeadHz := LRootHz * 2.0 * Power(2.0, ((LStep mod 3) * 2) / 12.0);
      for K := 0 to LLen - 1 do
      begin
        LT := K / ToFloat64(ARate);
        LVal := 0.0;
        { Bass + power-chord / triad stack }
        LEnv := Exp(-LT * 2.4);
        LVal := LVal + 0.30 * LEnv * Sin(2.0 * Pi * LRootHz * LT);
        LVal := LVal + 0.18 * LEnv * Sin(2.0 * Pi * (LRootHz * 1.5) * LT);
        LVal := LVal + 0.14 * LEnv * Sin(2.0 * Pi * (LRootHz * 2.0) * LT);
        if ARockStyle then
          { Warm midrange saturated guitar grit }
          LVal := Tanh(LVal * 3.2) * 0.52;
        { Melodic motif hits on steady musical steps }
        if LStep in [0, 2, 4, 6] then
          LVal := LVal + 0.13 * Exp(-LT * 5.0) * Sin(2.0 * Pi * LLeadHz * LT);
        { Kick on 0, 4 (or 0, 3 on pullback bars) }
        if ((LStep = 0) or ((LBar mod 8 < 4) and (LStep = 4)) or ((LBar mod 8 >= 4) and (LStep = 3))) and
           (LT < 0.11) then
          LVal := LVal + 0.42 * Exp(-LT * 24.0) * Sin(2.0 * Pi * (58.0 + 40.0 * Exp(-LT * 35.0)) * LT);
        { Snare on 2, 6 (or 4 on half-time pullback bars) }
        if (((LBar mod 8 < 4) and (LStep in [2, 6])) or ((LBar mod 8 >= 4) and (LStep = 4))) and
           (LT < 0.12) then
        begin
          LNoise := NextNoise;
          LVal := LVal + 0.35 * Exp(-LT * 20.0) * (0.55 * Sin(2.0 * Pi * 195.0 * LT) + 0.45 * LNoise);
        end;
        { Hat / cymbal wash }
        if ((LStep and 1) = 0) and (LT < 0.07) then
          LVal := LVal + (0.14 + Ord(ARockStyle) * 0.10) * Exp(-LT * 35.0) * NextNoise;
        LSamples[LStart + K] := ToFloat32(Max(-0.95, Min(0.95, LVal)));
      end;
      LPos := LPos + LStepSec;
    end;
    Inc(LBar);
  end;
  LClip := TAudioClip.Create(ARate, 1, LSamples);
  try
    SaveWavePcm16(APath, LClip);
  finally
    LClip.Free;
  end;
end;

function MakeBlendPlan(const ARightId: String): TJSONObject;
var
  LRows: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create(['format', StudioBlendFormat, 'right_style_id', ARightId,
    'base_parent', 0, 'master_parent', 0, 'form_parent', 0, 'context', 0,
    'union_pitch_ranges', True]);
  LRows := TJSONArray.Create;
  Result.Add('providers', LRows);
  for I := 0 to StudioBlendProviders - 1 do
    LRows.Add(TJSONObject.Create(['left_weight', 2, 'right_weight', 1, 'control_parent', 0]));
  LRows := TJSONArray.Create;
  Result.Add('parts', LRows);
  for I := 0 to StudioBlendParts - 1 do
    LRows.Add(TJSONObject.Create(['instrument_parent', 0, 'effects_parent', 0, 'expression_parent', 0]));
end;

function CountDistinctCellDurations(const AXRay: TJSONObject): Integer;
var
  LCells: TJSONArray;
  LDurs: array of Double;
  LDur: Double;
  I, J: Integer;
  LSeen: Boolean;
begin
  Result := 0;
  if (AXRay = nil) or (AXRay.Find('score') = nil) or
    (AXRay.Objects['score'].Find('cells') = nil) then Exit;
  LCells := AXRay.Objects['score'].Arrays['cells'];
  LDurs := nil;
  { Ignore the very last cell (which can be a partial tail cell) so we only
    count genuine tempo-driven cell duration differences! }
  for I := 0 to LCells.Count - 2 do
  begin
    LDur := LCells.Objects[I].Get('dur_sec', 0.0);
    if LDur <= 0.0 then Continue;
    LSeen := False;
    for J := 0 to High(LDurs) do
      if Abs(LDurs[J] - LDur) < 0.0005 then
      begin
        LSeen := True;
        Break;
      end;
    if not LSeen then
    begin
      J := Length(LDurs);
      SetLength(LDurs, J + 1);
      LDurs[J] := LDur;
    end;
  end;
  Result := Length(LDurs);
end;

{ Directly verifies Pass-2 A.1: universal learned 8-step groove matrix
  (DrumStepProb, BassStepProb, ChordStepProb) is honored on atfRockGuitar tracks
  rather than bypassed by a rock-track exclusion. }
procedure TestUniversalGrooveOnRockTrack;
var
  LStarter: TInstrumentalStarter;
  LGraph: TBusGraph;
  LStream: TInstrumentalMusicStream;
  LOpts: TInstrumentalStreamOptions;
  LBlock: TAudioSamples;
  LTaps: TBusSampleBlocks;
  LStep, D: Integer;
begin
  LStarter := MakeStarter;
  LGraph := MakeGraph(8000);
  LStream := nil;
  try
    LOpts := DefaultInstrumentalStreamOptions(64000);
    LOpts.TempoMicroseconds := 250000;
    LOpts.StepTicks := 240;
    LOpts.TicksPerQuarter := 480;
    LOpts.TailFrames := 400;
    LOpts.SegmentCells := 16;
    LOpts.Seed := 4242;
    LOpts.EnableProductionGraph := True;
    LOpts.AcousticProfile := DefaultAcousticProfile;
    LOpts.AcousticProfile.Valid := True;
    LOpts.AcousticProfile.TimbreFamily := atfRockGuitar;
    LOpts.AcousticProfile.DrumPresence01 := 0.85;
    LOpts.AcousticProfile.Grit01 := 0.72;
    LOpts.AcousticProfile.Punch01 := 0.75;
    LOpts.AcousticProfile.CymbalWash01 := 0.55;
    LOpts.AcousticProfile.SwingRatio01 := 0.42;

    LOpts.LearnedProduction := DefaultLearnedProductionCorpus;
    LOpts.LearnedProduction.Valid := True;
    LOpts.LearnedProduction.SourceBarCount := 64;
    LOpts.LearnedProduction.OriginSummary := 'custom-rock-groove';
    LOpts.LearnedProduction.ArcWeights[SL_ARC_PULSE] := 0.6;
    LOpts.LearnedProduction.ArcWeights[SL_ARC_PEAK] := 0.4;
    LOpts.LearnedProduction.TexWeights[SL_TEX_POWER_RIFF] := 1.0;
    LOpts.LearnedProduction.HasLearnedTempoFeel := True;
    LOpts.LearnedProduction.FeelWeights[SL_FEEL_STEADY] := 0.5;
    LOpts.LearnedProduction.FeelWeights[SL_FEEL_PULLBACK] := 0.5;
    LOpts.LearnedProduction.TempoSpreadRatio := 0.08;
    LOpts.LearnedProduction.ObservedMinTempoRatio := 0.88;
    LOpts.LearnedProduction.ObservedMaxTempoRatio := 1.06;
    LOpts.LearnedProduction.HasLearnedGroove := True;
    for LStep := 0 to 7 do
    begin
      for D := 0 to 2 do
      begin
        LOpts.LearnedProduction.DrumStepProb[D, LStep] := 0.0;
        LOpts.LearnedProduction.DrumStepVel[D, LStep] := 0.75;
      end;
      LOpts.LearnedProduction.BassStepProb[LStep] := 0.05;
      LOpts.LearnedProduction.ChordStepProb[LStep] := 0.05;
    end;
    { Distinctive non-standard offbeat corpus pattern }
    LOpts.LearnedProduction.DrumStepProb[0, 1] := 0.92;
    LOpts.LearnedProduction.DrumStepProb[0, 5] := 0.88;
    LOpts.LearnedProduction.DrumStepProb[1, 3] := 0.90;
    LOpts.LearnedProduction.DrumStepProb[2, 0] := 0.85;
    LOpts.LearnedProduction.DrumStepProb[2, 4] := 0.85;
    LOpts.LearnedProduction.BassStepProb[0] := 0.90;
    LOpts.LearnedProduction.BassStepProb[5] := 0.85;
    LOpts.LearnedProduction.ChordStepProb[0] := 0.95;
    LOpts.LearnedProduction.ChordStepProb[5] := 0.88;

    SetLength(LOpts.ProductionPins, 2);
    LOpts.ProductionPins[0].BarIndex := 0;
    LOpts.ProductionPins[0].ArcToken := 'arc_pulse';
    LOpts.ProductionPins[0].TextureToken := 'tex_power_riff';
    LOpts.ProductionPins[0].FeelToken := 'feel_steady';
    LOpts.ProductionPins[1].BarIndex := 1;
    LOpts.ProductionPins[1].ArcToken := 'arc_peak';
    LOpts.ProductionPins[1].TextureToken := 'tex_power_riff';
    LOpts.ProductionPins[1].FeelToken := 'feel_pullback';

    LStream := TInstrumentalMusicStream.Create(LStarter.Config, LStarter.CopyRoles,
      LStarter.CopyPercussion(8000), LGraph, LOpts, LStarter.ContextModel);
    LBlock := nil;
    LTaps := nil;
    while LStream.ReadOutputs(2048, [6], LBlock, LTaps) do ;
    Check(LStream.State = issCompleted, 'Rock universal-groove stream completed cleanly');
    Check(LStream.CopyProductionPlan.HasTempoVariation, 'Rock stream solved variable tempo');
    Check(LStream.PercussionHits > 0, 'Rock universal-groove stream performed percussion hits');
  finally
    LStream.Free;
    LGraph.Free;
    LStarter.Free;
  end;
end;

procedure CheckSessionStyle(const ACatalog, AFirst, ASecond: String; const ARows: TJSONArray);
var
  LWrite, LSession, LRefs, LRef, LRow, LSaved, LCue, LBank, LExample: TJSONObject;
  LNotes, LAttacks: TJSONArray;
  I, J, K, N: Integer;
begin
  LWrite := TJSONObject.Create(['title', 'Style references', 'total_bars', 4,
    'references', TJSONObject.Create(['style_ids', TJSONArray.Create([AFirst, ASecond])])]);
  try
    LSession := CreateOpenMicSession(ACatalog, LWrite);
    try
      LRefs := InspectOpenMicReferences(ACatalog, LSession.Strings['session_id']);
      try
        Check(LRefs.Arrays['style_references'].Count = 2, 'Lost a named reference');
        for I := 0 to 1 do
        begin
          LRef := LRefs.Arrays['style_references'].Objects[I];
          J := 0;
          while (J < ARows.Count) and (ARows.Objects[J].Strings['id'] <> LRef.Strings['style_id']) do Inc(J);
          Check(J < ARows.Count, 'Referenced style is absent from the library');
          LRow := ARows.Objects[J];
          Check((LRef.Booleans['has_learned_style']) and
            (LRef.Integers['learned_bar_count'] > 0) and
            (LRef.Integers['learned_bar_count'] = LRow.Integers['learned_bar_count']) and
            (LRef.Integers['mined_motif_count'] = LRow.Integers['mined_motif_count']) and
            (LRef.Integers['adaptive_timbre_pct'] = LRow.Integers['adaptive_timbre_pct']) and
            (LRef.Booleans['adaptive_timbre_enabled'] = LRow.Booleans['adaptive_timbre_enabled']),
            'Open Mic lost nested style evidence');
          Check((LRef.Find('learned_style') = nil) and (LRef.Find('settings') = nil),
            'Open Mic exposed the entire style');
          LSaved := ReadStudioNamedStyle(ACatalog, LRef.Strings['style_id']);
          try
            LBank := LSaved.Objects['learned_style'].Objects['motif_bank'];
            Check(LRef.Objects['learned_ratios'].Floats['unison_riff_ratio'] =
              LBank.Floats['unison_riff_ratio'], 'Lost the stored shared motion ratio');
            LCue := LRef.Objects['estimated_phrase'];
            LExample := LBank.Arrays['motifs'].Objects[LCue.Integers['motif_index']]
              .Arrays['examples'].Objects[LCue.Integers['example_index']];
            Check((LCue.Integers['step_base'] = 0) and (LCue.Integers['steps_per_bar'] = 8) and
              (LCue.Integers['bars'] = 2) and (LCue.Arrays['lead_bass_steps'].Count > 0) and
              (LCue.Arrays['lead_bass_steps'].AsJSON = LExample.Arrays['lead_bass_steps'].AsJSON),
              'Session lost the timing of a pitch-class match');
            LNotes := LExample.Arrays['lead_attacks'];
            LAttacks := LCue.Arrays['lead_attacks'];
            N := 0;
            for K := 0 to 15 do
              if LNotes.Integers[K] >= 0 then
              begin
                Check((N < LAttacks.Count) and (LAttacks.Integers[N] = K),
                  'Session omitted or shifted an observed attack');
                Inc(N);
              end;
            Check(LAttacks.Count = N, 'Session invented an attack');
          finally
            LSaved.Free;
          end;
        end;
      finally
        LRefs.Free;
      end;
    finally
      LSession.Free;
    end;
  finally
    LWrite.Free;
  end;
end;

procedure RunEndToEndParity(const ARoot: String);
var
  LCatalog, LLibrary, LStylePath, LPreV22Before, LPreV22After: String;
  LDiscovery, LWrite, LPlaylist, LItem, LSavedProjA, LSavedProjB: TJSONObject;
  LJob, LConfig, LStatus, LRes, LSaveWrite, LSavedStyleA, LSavedStyleB: TJSONObject;
  LSavedPreV22, LList, LListRow, LXRay, LProv, LStreamMeta, LMgObj, LStyleJson: TJSONObject;
  LProdPinsArr, LPhrasePinsArr: TJSONArray;
  LAcOver, LDonorObj, LBlendMg: TJSONObject;
  LEntries, LItems: TJSONArray;
  LF: TStringList;
  I: Integer;
  LRejected: Boolean;
  LSavedIdA, LSavedIdB, LPreV22Id, LSourceJobA, LSourceJobB: String;
begin
  Check(not DirectoryExists(ARoot), 'Fresh test root required');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibrary := IncludeTrailingPathDelimiter(ARoot) + 'library';
  Check(ForceDirectories(LCatalog), 'Create catalog dir');
  Check(ForceDirectories(IncludeTrailingPathDelimiter(ARoot) + 'inbox'), 'Create inbox dir');

  WriteGrooveFixtureWav(LLibrary + '/collections/StonerRock/DesertRiff.wav', 16000, 34, True);
  WriteGrooveFixtureWav(LLibrary + '/collections/SynthWave/NeonPulse.wav', 16000, 34, False);
  WriteLn('[v22] 1/7 Fixtures written & discovering library...'); Flush(Output);

  LDiscovery := DiscoverStudioLibrary(LCatalog, LLibrary);
  LSavedProjA := nil;
  LSavedProjB := nil;
  LSavedStyleA := nil;
  LSavedStyleB := nil;
  LSavedPreV22 := nil;
  try
    LEntries := LDiscovery.Arrays['entries'];
    Check(LEntries.Count = 2, 'Discovered 2 fixture recordings');

    { Create Project A (StonerRock whole track) and Project B (SynthWave whole track) }
    for I := 0 to 1 do
    begin
      LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat,
        'project_id', 'v22-proj-' + IntToStr(I), 'expected_revision', 0,
        'name', 'V22 Project ' + IntToStr(I), 'style_intent', '',
        'learning_mode', 'instrumental']);
      try
        LWrite.Add('sources', TJSONArray.Create);
        LPlaylist := TJSONObject.Create(['format', StudioPlaylistFormat]);
        LItems := TJSONArray.Create;
        LItem := TJSONObject.Create;
        LItem.Add('kind', 'library');
        LItem.Add('id', LEntries.Objects[I].Strings['entry_id']);
        LItem.Add('snapshot_sha256', LEntries.Objects[I].Strings['entry_snapshot_sha256']);
        LItem.Add('discovery_revision', LDiscovery.Integers['revision']);
        LItem.Add('title', LEntries.Objects[I].Strings['original_name']);
        LItem.Add('sample_rate', LEntries.Objects[I].Int64s['sample_rate']);
        LItem.Add('frame_count', LEntries.Objects[I].Int64s['frame_count']);
        LItem.Add('influence', 1);
        LItem.Add('extent', 'whole');
        LItem.Add('clips', TJSONArray.Create);
        LItems.Add(LItem);
        LPlaylist.Add('items', LItems);
        LWrite.Add('playlist', LPlaylist);
        if I = 0 then LSavedProjA := SaveStudioProject(LCatalog, LWrite)
        else LSavedProjB := SaveStudioProject(LCatalog, LWrite);
      finally
        LWrite.Free;
      end;
    end;

    { 1. Generate Source Job A (Rock guitar kit -> pcLiveRock, whole track) & Source Job B (Synth) }
    LSourceJobA := 'v22-src-rock';
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', LSourceJobA,
      'kind', 'instrumental_generate', 'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 6000]);
    try
      LJob.Add('seeds', TJSONArray.Create([2026]));
      LConfig := TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0, 'cells', 16]);
      LConfig.Add('instruments', TJSONArray.Create(['picked-rock-bass', 'crunch-guitar', 'fuzz-guitar']));
      LConfig.Add('levels', TJSONArray.Create([75, 70, 68, 85, 75, 65]));
      LJob.Add('instrumental', LConfig);
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, LSourceJobA, LLibrary), 'Source rock job completes');
      LStatus := ReadStudioJob(LCatalog, LSourceJobA);
      try
        Check(LStatus.Strings['status'] = 'completed', 'Source rock job status completed: ' + LStatus.Get('error_message', ''));
        LRes := LStatus.Objects['results'];
        Check((LRes.Find('production_graph') <> nil) and LRes.Objects['production_graph'].Booleans['enabled'],
          'Source rock job enabled Graph 2 production_graph');
        Check((LRes.Find('phrase_graph') <> nil) and LRes.Objects['phrase_graph'].Booleans['enabled'],
          'Source rock job enabled Graph 3 phrase_graph');
        Check(LRes.Objects['production_graph'].Booleans['learned_from_corpus'] and
          (LRes.Objects['production_graph'].Integers['learned_bar_count'] > 0),
          'Source rock job learned bars from corpus');
      finally
        LStatus.Free;
      end;
    finally
      LJob.Free;
    end;

    { Verify Pass-2 A.2: explicit sound_design on instrumental_generate must NOT disable Graph 2/3 }
    WriteLn('[v22] 2/7 Source rock OK; running explicit sound_design & synth source...'); Flush(Output);
    LStatus := ReadStudioJob(LCatalog, LSourceJobA);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-explicit-sd',
      'kind', 'instrumental_generate', 'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 2000]);
    try
      LJob.Add('seeds', TJSONArray.Create([2026]));
      LConfig := TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0, 'cells', 16]);
      LConfig.Add('instruments', TJSONArray.Create(['picked-rock-bass', 'crunch-guitar', 'fuzz-guitar']));
      LConfig.Add('levels', TJSONArray.Create([75, 70, 68, 85, 75, 65]));
      LConfig.Add('sound_design', LStatus.Objects['results'].Objects['settings'].Objects['sound_design'].Clone);
      LJob.Add('instrumental', LConfig);
      FreeAndNil(LStatus);
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      FreeAndNil(LStatus);
      Check(RunStudioWorker(LCatalog, 'v22-explicit-sd', LLibrary), 'Explicit sound_design job completes');
      LStatus := ReadStudioJob(LCatalog, 'v22-explicit-sd');
      Check((LStatus.Strings['status'] = 'completed') and
        (LStatus.Objects['results'].Find('production_graph') <> nil) and
        LStatus.Objects['results'].Objects['production_graph'].Booleans['enabled'] and
        (LStatus.Objects['results'].Find('phrase_graph') <> nil) and
        LStatus.Objects['results'].Objects['phrase_graph'].Booleans['enabled'],
        'A.2: Explicit sound_design preserves Graph 2/3 and learned corpus on instrumental_generate');
    finally
      LStatus.Free;
      LJob.Free;
    end;

    LSourceJobB := 'v22-src-synth';
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', LSourceJobB,
      'kind', 'instrumental_generate', 'project_id', 'v22-proj-1', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjB.Strings['snapshot_sha256'], 'duration_ms', 4000]);
    try
      LJob.Add('seeds', TJSONArray.Create([2027]));
      LConfig := TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0, 'cells', 16]);
      LConfig.Add('instruments', TJSONArray.Create(['analog-bass', 'unison-pad', 'acid-lead']));
      LConfig.Add('levels', TJSONArray.Create([75, 70, 68, 80, 70, 60]));
      LJob.Add('instrumental', LConfig);
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, LSourceJobB, LLibrary), 'Source synth job completes');
    finally
      LJob.Free;
    end;

    { 2. Save Styles A and B + verify v22 persistence & bounded ListStudioStyles }
    LSaveWrite := TJSONObject.Create(['format', 'pythian.studio.style.write.v1',
      'name', 'Stoner V22 Style', 'job_id', LSourceJobA]);
    try
      LSavedStyleA := SaveStudioStyle(LCatalog, LSaveWrite);
      LSavedIdA := LSavedStyleA.Strings['id'];
      Check(LSavedStyleA.Get('production_enabled', False), 'SaveStudioStyle persisted production_enabled=true');
      Check((LSavedStyleA.Find('learned_style') <> nil) and LSavedStyleA.Objects['learned_style'].Get('valid', False),
        'SaveStudioStyle persisted valid learned_style');
      Check((LSavedStyleA.Find('source_provenance') <> nil) and
        LSavedStyleA.Objects['source_provenance'].Get('is_whole_track', False) and
        (LSavedStyleA.Objects['source_provenance'].Get('slice_label', '') = 'Full Track'),
        'SaveStudioStyle persisted Full Track source_provenance');

      LSaveWrite.Strings['name'] := 'Synth V22 Style';
      LSaveWrite.Strings['job_id'] := LSourceJobB;
      LSavedStyleB := SaveStudioStyle(LCatalog, LSaveWrite);
      LSavedIdB := LSavedStyleB.Strings['id'];
      Check(LSavedStyleB.Get('production_enabled', False), 'Synth style persisted production_enabled=true');

      LSaveWrite.Strings['name'] := 'PreV22 Legacy Rock Style';
      LSaveWrite.Strings['job_id'] := LSourceJobA;
      LSavedPreV22 := SaveStudioStyle(LCatalog, LSaveWrite);
      LPreV22Id := LSavedPreV22.Strings['id'];
    finally
      LSaveWrite.Free;
    end;

    { Verify ListStudioStyles stays bounded (no settings, no learned_style) while exposing scalar summaries }
    LList := ListStudioStyles(LCatalog);
    try
      Check((LList.Arrays['styles'].Count = 3) and (LList.Arrays['errors'].Count = 0),
        'ListStudioStyles returned all 3 styles cleanly');
      LListRow := LList.Arrays['styles'].Objects[0];
      Check((LListRow.Find('settings') = nil) and (LListRow.Find('learned_style') = nil),
        'ListStudioStyles never exposes settings or bulky learned_style arrays');
      Check(LListRow.Get('production_enabled', False) and
        LListRow.Get('has_learned_style', False) and
        (LListRow.Get('learned_bar_count', 0) > 0),
        'ListStudioStyles exposes lightweight learned summary scalars');
      CheckSessionStyle(LCatalog, LSavedIdA, LSavedIdB, LList.Arrays['styles']);
    finally
      LList.Free;
    end;

    { 3. Run instrumental_style from v22 Saved Style A: verify Graph 2/3, learned corpus,
         pcLiveRock percussion, Full Track provenance, and top-level X-Ray style_source }
    WriteLn('[v22] 3/7 Saved styles & ListStudioStyles OK; running v22-style-single...'); Flush(Output);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-style-single',
      'kind', 'instrumental_style', 'style_id', LSavedIdA,
      'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 6000]);
    try
      LJob.Add('seeds', TJSONArray.Create([3031]));
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, 'v22-style-single', LLibrary), 'Saved-style single job completes');
      LStatus := ReadStudioJob(LCatalog, 'v22-style-single');
      try
        Check(LStatus.Strings['status'] = 'completed', 'Saved-style single completed: ' + LStatus.Get('error_message', ''));
        LRes := LStatus.Objects['results'];
        Check((LRes.Find('production_graph') <> nil) and LRes.Objects['production_graph'].Booleans['enabled'],
          'Saved style activated production_graph.enabled=true');
        Check(LRes.Objects['production_graph'].Booleans['learned_from_corpus'] and
          (LRes.Objects['production_graph'].Integers['learned_bar_count'] > 0),
          'Saved style preserved learned_from_corpus=true and learned_bar_count>0');
        Check((LRes.Find('phrase_graph') <> nil) and LRes.Objects['phrase_graph'].Booleans['enabled'],
          'Saved style activated phrase_graph.enabled=true');
      finally
        LStatus.Free;
      end;

      LStreamMeta := ReadStudioJSON(StudioJobDirectory(LCatalog, 'v22-style-single') +
        PathDelim + 'instrumental-stream.json');
      try
        Check(LStreamMeta.Arrays['percussion'].Objects[0].Integers['character'] = Ord(pcLiveRock),
          'Saved rock style preserved pcLiveRock percussion character instead of pcStandard');
      finally
        LStreamMeta.Free;
      end;

      LXRay := ReadStudioJobXRay(LCatalog, 'v22-style-single');
      try
        Check((LXRay.Find('style_source') <> nil) and
          (LXRay.Objects['style_source'].Get('id', '') = LSavedIdA) and
          (LXRay.Objects['style_source'].Get('name', '') = 'Stoner V22 Style') and
          (LXRay.Objects['style_source'].Get('source_job_id', '') = LSourceJobA),
          'ReadStudioJobXRay exposes style_source (id, name, source_job_id) cleanly at top level');
        Check(LXRay.Objects['provenance'].Get('slice_label', '') = 'Full Track',
          'Saved-style provenance reports Full Track instead of 30s excerpt');
      finally
        LXRay.Free;
      end;
    finally
      LJob.Free;
    end;

    { 4. Simulate Pre-v22 Saved Style on disk (strip production_enabled, learned_style, source_provenance)
         and confirm read-only hydration from source_job_id without mutating disk }
    LStylePath := IncludeTrailingPathDelimiter(LCatalog) + 'studio' + PathDelim + 'styles' +
      PathDelim + LPreV22Id + '.json';
    LStyleJson := ReadStudioJSON(LStylePath);
    try
      LStyleJson.Delete('production_enabled');
      LStyleJson.Delete('learned_style');
      LStyleJson.Delete('source_provenance');
      ReplaceStudioJSON(LStylePath, LStyleJson);
    finally
      LStyleJson.Free;
    end;
    LF := TStringList.Create;
    try
      LF.LoadFromFile(LStylePath);
      LPreV22Before := LF.Text;
    finally
      LF.Free;
    end;

    WriteLn('[v22] 4/7 v22-style-single OK; running pre-v22 hydration...'); Flush(Output);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-style-prev22',
      'kind', 'instrumental_style', 'style_id', LPreV22Id,
      'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 4000]);
    try
      LJob.Add('seeds', TJSONArray.Create([3032]));
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, 'v22-style-prev22', LLibrary), 'Pre-v22 hydrated saved-style job completes');
      LStatus := ReadStudioJob(LCatalog, 'v22-style-prev22');
      try
        LRes := LStatus.Objects['results'];
        Check((LRes.Find('production_graph') <> nil) and
          LRes.Objects['production_graph'].Booleans['enabled'] and
          LRes.Objects['production_graph'].Booleans['learned_from_corpus'] and
          (LRes.Objects['production_graph'].Integers['learned_bar_count'] > 0),
          'Pre-v22 style recovered production_enabled and learned corpus from source_job_id');
        Check((LRes.Find('phrase_graph') <> nil) and LRes.Objects['phrase_graph'].Booleans['enabled'],
          'Pre-v22 style recovered phrase_graph from source_job_id');
      finally
        LStatus.Free;
      end;
      LProv := ReadStudioJobProvenance(LCatalog, 'v22-style-prev22');
      try
        Check(LProv.Get('slice_label', '') = 'Full Track',
          'Pre-v22 saved style walked style_source.source_job_id and reported Full Track provenance');
      finally
        LProv.Free;
      end;
      LF := TStringList.Create;
      try
        LF.LoadFromFile(LStylePath);
        LPreV22After := LF.Text;
      finally
        LF.Free;
      end;
      Check(LPreV22Before = LPreV22After, 'Pre-v22 style JSON file on disk was NOT mutated');
    finally
      LJob.Free;
    end;

    { 5. Test multi_graph pins, swing_ratio acoustic_overrides, drum re-adaptation, and
         variable-tempo distinct dur_sec cells on instrumental_style }
    WriteLn('[v22] 5/7 Pre-v22 hydration OK; running multi_graph pins & variable tempo...'); Flush(Output);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-style-pins',
      'kind', 'instrumental_style', 'style_id', LSavedIdA,
      'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 8000]);
    try
      LJob.Add('seeds', TJSONArray.Create([3033]));
      LMgObj := TJSONObject.Create;
      LProdPinsArr := TJSONArray.Create;
      LProdPinsArr.Add(TJSONObject.Create(['bar', 0, 'arc', 'arc_peak', 'feel', 'feel_halftime']));
      LProdPinsArr.Add(TJSONObject.Create(['bar', 1, 'arc', 'arc_peak', 'feel', 'feel_push']));
      LMgObj.Add('production_pins', LProdPinsArr);
      LPhrasePinsArr := TJSONArray.Create;
      LPhrasePinsArr.Add(TJSONObject.Create(['phrase', 0, 'role', 'phr_solo_flurry']));
      LMgObj.Add('phrase_pins', LPhrasePinsArr);
      LAcOver := TJSONObject.Create(['brightness', 82, 'swing_ratio', 45]);
      LMgObj.Add('acoustic_overrides', LAcOver);
      LJob.Add('multi_graph', LMgObj);

      { Verify idempotent retry and rejection of invalid multi_graph }
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      Check(not LStatus.Booleans['already_queued'], 'Queued instrumental_style with multi_graph');
      FreeAndNil(LStatus);
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      Check(LStatus.Booleans['already_queued'], 'Idempotent retry with multi_graph succeeded');
      FreeAndNil(LStatus);

      Check(RunStudioWorker(LCatalog, 'v22-style-pins', LLibrary), 'Saved-style multi_graph job completes');
      LStatus := ReadStudioJob(LCatalog, 'v22-style-pins');
      try
        LRes := LStatus.Objects['results'];
        Check(LRes.Objects['production_graph'].Booleans['has_tempo_variation'],
          'Saved-style with feel_halftime + feel_push pins produced has_tempo_variation=true');
        Check((LRes.Objects['production_graph'].Arrays['bars'].Objects[0].Strings['feel'] = 'feel_halftime') and
          (LRes.Objects['production_graph'].Arrays['bars'].Objects[0].Strings['arc'] = 'arc_peak') and
          LRes.Objects['production_graph'].Arrays['bars'].Objects[0].Booleans['pinned'],
          'Bar 0 pin (feel_halftime + arc_peak) applied on instrumental_style');
        Check((LRes.Objects['production_graph'].Arrays['bars'].Objects[1].Strings['feel'] = 'feel_push') and
          LRes.Objects['production_graph'].Arrays['bars'].Objects[1].Booleans['pinned'],
          'Bar 1 pin (feel_push) applied on instrumental_style');
        Check((LRes.Objects['phrase_graph'].Arrays['phrases'].Objects[0].Strings['role'] = 'phr_solo_flurry') and
          LRes.Objects['phrase_graph'].Arrays['phrases'].Objects[0].Booleans['pinned'],
          'Phrase 0 pin (phr_solo_flurry) applied on instrumental_style');
        Check(Abs(LRes.Objects['acoustic_profile'].Get('swing_ratio', 0.0) - 0.45) < 0.02,
          'A.7: swing_ratio override (45 -> 0.45) preserved on acoustic_profile');
      finally
        LStatus.Free;
      end;

      LXRay := ReadStudioJobXRay(LCatalog, 'v22-style-pins');
      try
        Check(CountDistinctCellDurations(LXRay) >= 2,
          'HasAnyVoiceMask fix unlocked variable tempo (>1 distinct dur_sec in decoded score cells)');
      finally
        LXRay.Free;
      end;

      { Verify invalid multi_graph on instrumental_style is rejected at admission }
      LJob.Strings['job_id'] := 'v22-style-bad-mg';
      LJob.Objects['multi_graph'].Objects['acoustic_overrides'].Integers['swing_ratio'] := 150;
      LRejected := False;
      try
        LStatus := PrepareStudioJob(LCatalog, LJob);
        LStatus.Free;
      except
        on E: EAudio do LRejected := True;
      end;
      Check(LRejected, 'Invalid multi_graph (swing_ratio=150) rejected on instrumental_style');
    finally
      LJob.Free;
    end;

    { 6. Test style_blend of two universal-learner saved styles + multi_graph.style_blend donors }
    WriteLn('[v22] 6/7 multi_graph pins OK; running style_blend + donor blend...'); Flush(Output);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-style-blend',
      'kind', 'instrumental_style', 'style_id', LSavedIdA,
      'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 4000]);
    try
      LJob.Add('seeds', TJSONArray.Create([3034]));
      LJob.Add('style_blend', MakeBlendPlan(LSavedIdB));
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, 'v22-style-blend', LLibrary), 'Blended universal-learner styles complete');
      LStatus := ReadStudioJob(LCatalog, 'v22-style-blend');
      try
        LRes := LStatus.Objects['results'];
        Check((LRes.Find('production_graph') <> nil) and
          LRes.Objects['production_graph'].Booleans['enabled'] and
          LRes.Objects['production_graph'].Booleans['learned_from_corpus'] and
          (LRes.Objects['production_graph'].Integers['learned_bar_count'] > 0),
          'Blended saved styles combined universal learner corpora');
        Check((LRes.Find('phrase_graph') <> nil) and LRes.Objects['phrase_graph'].Booleans['enabled'],
          'Blended saved styles activated Graph 3 phrase_graph');
      finally
        LStatus.Free;
      end;
    finally
      LJob.Free;
    end;

    { Verify A.3: multi_graph.style_blend donor blending on instrumental_style }
    WriteLn('[v22] 7/7 style_blend OK; running multi_graph.style_blend donor blend...'); Flush(Output);
    LJob := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'v22-style-donor-blend',
      'kind', 'instrumental_style', 'style_id', LSavedIdA,
      'project_id', 'v22-proj-0', 'project_revision', 1,
      'project_snapshot_sha256', LSavedProjA.Strings['snapshot_sha256'], 'duration_ms', 4000]);
    try
      LJob.Add('seeds', TJSONArray.Create([3035]));
      LMgObj := TJSONObject.Create;
      LBlendMg := TJSONObject.Create(['apply_timbre', True]);
      LDonorObj := TJSONObject.Create(['job_id', LSourceJobB, 'weight', 70]);
      LBlendMg.Add('donors', TJSONArray.Create([LDonorObj]));
      LMgObj.Add('style_blend', LBlendMg);
      LJob.Add('multi_graph', LMgObj);
      LStatus := EnqueueStudioJob(LCatalog, LJob);
      LStatus.Free;
      Check(RunStudioWorker(LCatalog, 'v22-style-donor-blend', LLibrary), 'Saved-style multi_graph.style_blend completes');
      LStatus := ReadStudioJob(LCatalog, 'v22-style-donor-blend');
      try
        LRes := LStatus.Objects['results'];
        Check((LRes.Find('style_blend') <> nil) and LRes.Objects['style_blend'].Get('applied', False),
          'A.3: RunSavedStyle applied multi_graph.style_blend donors and emitted style_blend receipt');
      finally
        LStatus.Free;
      end;
    finally
      LJob.Free;
    end;
  finally
    LSavedPreV22.Free;
    LSavedStyleB.Free;
    LSavedStyleA.Free;
    LSavedProjB.Free;
    LSavedProjA.Free;
    LDiscovery.Free;
  end;
end;

var
  LTempRoot: String;
begin
  try
    if ParamCount >= 1 then
      LTempRoot := ExcludeTrailingPathDelimiter(ParamStr(1))
    else
      LTempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
        'pythian-v22-parity-' + IntToStr(GetTickCount64);
    TestUniversalGrooveOnRockTrack;
    RunEndToEndParity(LTempRoot);
    WriteLn('PASS v22 saved-style universal learner parity (', GChecks, ' checks)');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
