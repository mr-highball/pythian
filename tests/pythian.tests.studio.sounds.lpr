(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_tests_studio_sounds;

{$mode delphi}{$H+}

uses Classes, SysUtils, fpjson, pythian.audio, pythian.text, pythian.synth,
  pythian.instrument.recipe, pythian.instrument.catalog,
  pythian.mix.recipe, pythian.acoustic.profile, pythian.tools.studio.sounds, pythian.tools.json,
  pythian.tests.text.fixture,
  pythian.tools.studio.jobs, pythian.tools.studio.projects,
  pythian.tools.studio.worker, pythian.effects.catalog, pythian.wave.read;

var
  GChecks: Integer;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then raise Exception.Create(AMessage);
end;

procedure CheckAutomaticHarmony;
var
  LProfile: TAcousticProfile;
  LPlain: TJSONObject;
  LFitted: TJSONObject;
  LRecipe: TInstrumentRecipe;
  LAdjusted: TInstrumentRecipe;

  function Design(const AAuto: Boolean): TJSONObject;
  begin
    Result := StudioAdaptiveSoundDesign('', LProfile, 500000,
      'analog-bass', 'unison-pad', 'acid-lead', 48000, AAuto);
  end;

begin
  LProfile := DefaultAcousticProfile;
  LProfile.Valid := True;
  LProfile.BandMeasurement := abmNativeRate;
  LProfile.HasBandTimbres := True;
  LProfile.MidBand.Valid := True;
  LProfile.MidBand.EnergyRms := 0.09;
  LProfile.MidBand.AttackSharp01 := 0.6;
  LProfile.MidBand.SustainRatio01 := 0.65;
  LPlain := Design(False);
  try
    LRecipe := DecodeStudioInstrumentRecipe(LPlain.Arrays['instruments'].Items[1]);
    LFitted := Design(True);
    try
      LAdjusted := DecodeStudioInstrumentRecipe(LFitted.Arrays['instruments'].Items[1]);
      Check((LAdjusted.Id = LRecipe.Id) and
        (LAdjusted.Zones[0].Voice.Envelope.SustainLevel <
         LRecipe.Zones[0].Voice.Envelope.SustainLevel),
        'Proposed harmony must carry the measured decay into its saved recipe');
      Check((LPlain.Arrays['instruments'].Items[0].AsJSON =
        LFitted.Arrays['instruments'].Items[0].AsJSON) and
        (LPlain.Arrays['instruments'].Items[2].AsJSON =
        LFitted.Arrays['instruments'].Items[2].AsJSON) and
        (LPlain.Objects['mix'].AsJSON = LFitted.Objects['mix'].AsJSON),
        'Fitting the harmony changed another voice or the mix');
    finally
      LFitted.Free;
    end;
    LProfile.BandMeasurement := abmLegacyStride;
    LFitted := Design(True);
    try
      Check(LFitted.AsJSON = LPlain.AsJSON, 'Legacy band history changed the design');
    finally
      LFitted.Free;
    end;
    LProfile.BandMeasurement := abmNativeRate;
    LProfile.HasBandTimbres := False;
    LFitted := Design(True);
    try
      Check(LFitted.AsJSON = LPlain.AsJSON, 'Missing band evidence changed the design');
    finally
      LFitted.Free;
    end;
  finally
    LPlain.Free;
  end;
end;

procedure CheckSavedProfileFamily;
var
  Profile, Saved, Blend: TAcousticProfile;
  Data, CopyData: TJSONObject;
begin
  Profile := DefaultAcousticProfile;
  Profile.Valid := True;
  if ClassifyAcousticTimbreFamily(Profile) = atfRockGuitar then
    Profile.TimbreFamily := atfCleanPlucked
  else Profile.TimbreFamily := atfRockGuitar;
  Data := EncodeStudioAcousticProfile(Profile);
  try
    Check(Data.Get('policy', '') = AcousticProfilePolicy, 'Missing measurement policy');
    Data.Strings['policy'] := 'pure-dsp-spectral-fx-groove-v15';
    Saved := DecodeStudioAcousticProfile(Data);
    Check(Saved.Valid and (Saved.TimbreFamily = Profile.TimbreFamily),
      'A saved family must survive the band analysis policy change');
    Check(not Saved.HasBandTimbres, 'Do not invent missing bands for a saved style');
    CopyData := EncodeStudioAcousticProfile(Saved);
    try
      Check(CopyData.Strings['policy'] = Data.Strings['policy'], 'Saving must not relabel old evidence');
    finally
      CopyData.Free;
    end;
    Blend := BlendAcousticProfiles([Saved, Profile], [1.0, 0.0]);
    Check(Blend.BandMeasurement = abmLegacyStride, 'Ignore zero-weight measurement policies');
    Blend := BlendAcousticProfiles([Saved, Profile], [0.5, 0.5]);
    CopyData := EncodeStudioAcousticProfile(Blend);
    try
      Check((CopyData.Strings['policy'] = MixedAcousticProfilePolicy) and
        (DecodeStudioAcousticProfile(CopyData).BandMeasurement = abmMixed),
        'A blend must retain its mixed measurement history');
    finally
      CopyData.Free;
    end;
  finally
    Data.Free;
  end;
end;

procedure CheckRoundTrip;
const
  CRates: array[0..1] of Integer = (48000, 24000);
var
  LRecipes: TInstrumentRecipes;
  LRecipe: TInstrumentRecipe;
  LJSON: TJSONObject;
  LLegacyJSON: TJSONObject;
  LParsed: TJSONData;
  LBank: TRecipeInstrument;
  LDecodedBank: TRecipeInstrument;
  LA: TAudioClip;
  LB: TAudioClip;
  I, J, K, R, LRate: Integer;
begin
  LRecipes := BuiltInInstrumentRecipes;
  Check(Length(LRecipes) = 107, 'Expected all 107 built-in instrument recipes');
  for I := 0 to High(LRecipes) do
  begin
    LRecipe := CopyInstrumentRecipe(LRecipes[I]);
    LRecipe.Caption := FixtureText(['Sound ', ScalarText($E000), ScalarText($10000)]);
    LJSON := EncodeStudioInstrumentRecipe(LRecipe);
    try
      LParsed := ParseNativeJSON(WriteNativeJSON(LJSON, 262144), 262144, 16);
      try
        LRecipe := DecodeStudioInstrumentRecipe(LParsed);
      finally
        LParsed.Free;
      end;
      Check(CompareScalarText(LRecipe.Caption,
        FixtureText(['Sound ', ScalarText($E000), ScalarText($10000)]), 128) = 0,
        'Sound caption changed through the host code page');
      for J := 0 to High(LRecipes[I].Zones) do
      begin
        Check(Abs(LRecipe.Zones[J].Voice.VelocityCutoffAmount -
            LRecipes[I].Zones[J].Voice.VelocityCutoffAmount) <= 1e-12,
          'VelocityCutoffAmount lost in Studio JSON round-trip: ' + String(LRecipes[I].Id));
        Check(Abs(LRecipe.Zones[J].Voice.KeyTrackAmount -
            LRecipes[I].Zones[J].Voice.KeyTrackAmount) <= 1e-12,
          'KeyTrackAmount lost in Studio JSON round-trip: ' + String(LRecipes[I].Id));
      end;
      { Verify legacy JSON objects (without expressive voice fields or category/mix_class/roles)
        still decode cleanly with backward-compatible defaults. }
      LLegacyJSON := TJSONObject(LJSON.Clone);
      try
        if LLegacyJSON.Find('category') <> nil then LLegacyJSON.Delete('category');
        if LLegacyJSON.Find('mix_class') <> nil then LLegacyJSON.Delete('mix_class');
        if LLegacyJSON.Find('roles') <> nil then LLegacyJSON.Delete('roles');
        for J := 0 to LLegacyJSON.Arrays['zones'].Count - 1 do
        begin
          if LLegacyJSON.Arrays['zones'].Objects[J].Objects['voice'].Find('velocity_cutoff_amount') <> nil then
            LLegacyJSON.Arrays['zones'].Objects[J].Objects['voice'].Delete('velocity_cutoff_amount');
          if LLegacyJSON.Arrays['zones'].Objects[J].Objects['voice'].Find('key_track_amount') <> nil then
            LLegacyJSON.Arrays['zones'].Objects[J].Objects['voice'].Delete('key_track_amount');
        end;
        LRecipe := DecodeStudioInstrumentRecipe(LLegacyJSON);
        for J := 0 to High(LRecipe.Zones) do
          Check((LRecipe.Zones[J].Voice.VelocityCutoffAmount = 0) and
            (LRecipe.Zones[J].Voice.KeyTrackAmount = 0),
            'Legacy JSON voice did not default expressive fields to 0');
      finally
        LLegacyJSON.Free;
      end;
      { Re-decode full v4 JSON and prove exact PCM parity at both 48000 and 24000 Hz. }
      LRecipe := DecodeStudioInstrumentRecipe(LJSON);
      for R := 0 to High(CRates) do
      begin
        LRate := CRates[R];
        LBank := TRecipeInstrument.Create(LRecipes[I], LRate);
        LDecodedBank := nil;
        try
          LDecodedBank := TRecipeInstrument.Create(LRecipe, LRate);
          LA := RenderFrameTones(LBank.Instrument.PlanNote(69, 110, LRate, 0, LRate div 20, 731), LRate);
          LB := nil;
          try
            LB := RenderFrameTones(LDecodedBank.Instrument.PlanNote(69, 110, LRate, 0, LRate div 20, 731), LRate);
            Check(LA.FrameCount = LB.FrameCount, 'Saved recipe changed its release extent');
            for J := 0 to LA.FrameCount - 1 do
              for K := 0 to 1 do
                if Abs(LA.SampleAt(J, K) - LB.SampleAt(J, K)) > 0.000001 then
                  raise Exception.Create('Saved recipe changed the performed samples: ' + String(LRecipes[I].Id));
            Check(True, 'All saved recipe PCM matches');
          finally
            LA.Free;
            LB.Free;
          end;
        finally
          LBank.Free;
          LDecodedBank.Free;
        end;
      end;
    finally
      LJSON.Free;
    end;
  end;
end;

function MakeDesign: TJSONObject;
var
  LRecipes: TInstrumentRecipes;
  LRows: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create(['version', 1, 'mix', EncodeStudioMixRecipe(DefaultStemMixRecipe(6))]);
  try
    LRecipes := BuiltInInstrumentRecipes;
    LRows := TJSONArray.Create;
    Result.Add('instruments', LRows);
    for I := 0 to 2 do LRows.Add(EncodeStudioInstrumentRecipe(LRecipes[I]));
  except
    Result.Free;
    raise;
  end;
end;

procedure CheckDesign;
var
  LDesign: TJSONObject;
  LFirst: TJSONObject;
  LSecond: TJSONObject;
  LCatObj: TJSONObject;
begin
  LCatObj := StudioSoundCatalog;
  try
    Check(LCatObj.Arrays['instruments'].Count = Length(BuiltInInstrumentRecipes), 'StudioSoundCatalog instrument count differs');
    Check(LCatObj.Arrays['categories'].Count = 10, 'StudioSoundCatalog category count differs');
    Check(LCatObj.Arrays['percussion_kits'].Count = 7, 'StudioSoundCatalog percussion_kit count differs');
  finally
    LCatObj.Free;
  end;
  LDesign := MakeDesign;
  try
    LFirst := CanonicalStudioSoundDesign(LDesign, 48000);
    try
      LSecond := CanonicalStudioSoundDesign(LFirst, 48000);
      try
        Check(WriteNativeJSON(LFirst, 262144) = WriteNativeJSON(LSecond, 262144),
          'Sound design canonicalization is unstable');
      finally
        LSecond.Free;
      end;
    finally
      LFirst.Free;
    end;
  finally
    LDesign.Free;
  end;
end;

function SoundVariant(const ARoot, AId: String; const AParent, ADesign: TJSONObject): TJSONObject;
var
  LWrite: TJSONObject;
  LJob: TJSONObject;
begin
  LWrite := TJSONObject.Create(['format', StudioJobWriteFormat, 'kind', 'instrumental_reperform',
    'job_id', AId, 'project_id', AParent.Objects['results'].Strings['project_id'],
    'project_revision', AParent.Objects['results'].Int64s['project_revision'],
    'project_snapshot_sha256', AParent.Objects['results'].Strings['project_snapshot_sha256'],
    'parent_job_id', AParent.Strings['job_id'],
    'parent_plan_sha256', AParent.Objects['results'].Strings['plan_sha256'], 'sound_design', ADesign.Clone]);
  try
    LJob := PrepareStudioJob(ARoot, LWrite);
    LJob.Free;
    LJob := EnqueueStudioJob(ARoot, LWrite);
    LJob.Free;
    Check(RunStudioWorker(ARoot, AId, ARoot + '-absent-library'), 'Sound variant did not render: ' + AId);
    Result := ReadStudioJob(ARoot, AId);
    Check(Result.Strings['status'] = 'completed', 'Sound variant did not complete');
    Check(Result.Objects['results'].Objects['decisions'].AsJSON =
      AParent.Objects['results'].Objects['decisions'].AsJSON, 'Sound edits changed saved notes');
    Check((Result.Objects['results'].Strings['model_sha256'] = AParent.Objects['results'].Strings['model_sha256']) and
      not Result.Objects['results'].Booleans['learning_performed'] and
      not Result.Objects['results'].Booleans['notes_changed'], 'Sound edits learned or changed a model');
  finally
    LWrite.Free;
  end;
end;

procedure CheckWorker(const ARoot: String);
var
  LSettings: TJSONObject;
  LWrite: TJSONObject;
  LProject: TJSONObject;
  LBase: TJSONObject;
  LFX: TJSONObject;
  LDry: TJSONObject;
  LTimbre: TJSONObject;
  LTail: TJSONObject;
  LDesign: TJSONObject;
  LMix: TStemMixRecipe;
  LRecipes: TInstrumentRecipes;
  LStream: TStream;
  LReader: TWaveFrameReader;
  LSamples: TAudioSamples;
  LHash: String;
  LEnergy: Double;
  I: Integer;
begin
  Check(not DirectoryExists(ARoot), 'Worker sound test needs a fresh root');
  Check(ForceDirectories(ARoot), 'Create worker sound root');
  LSettings := TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0, 'cells', 16,
    'instruments', TJSONArray.Create(['saw', 'triangle', 'square']),
    'levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]),
    'form', TJSONArray.Create([TJSONObject.Create(['section', 'Opening', 'name', 'Opening',
      'cells', 16, 'repeat_from', -1, 'keep', TJSONArray.Create, 'energy', 50])])]);
  LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat, 'project_id', 'sounds',
    'expected_revision', 0, 'name', 'Sound controls', 'style_intent', '',
    'learning_mode', 'instrumental', 'sources', TJSONArray.Create, 'instrumental', LSettings.Clone]);
  LProject := nil;
  LBase := nil;
  LDesign := nil;
  LFX := nil;
  LDry := nil;
  LTimbre := nil;
  LTail := nil;
  try
    LProject := SaveStudioProject(ARoot, LWrite);
    FreeAndNil(LWrite);
    LWrite := TJSONObject.Create(['format', StudioJobWriteFormat, 'kind', 'instrumental_generate',
      'job_id', 'base', 'project_id', 'sounds', 'project_revision', 1,
      'project_snapshot_sha256', LProject.Strings['snapshot_sha256'],
      'seeds', TJSONArray.Create([731]), 'instrumental', LSettings.Clone]);
    LBase := EnqueueStudioJob(ARoot, LWrite);
    FreeAndNil(LBase);
    Check(RunStudioWorker(ARoot, 'base', ARoot + '-absent-library'), 'Base sound score did not render');
    LBase := ReadStudioJob(ARoot, 'base');
    Check(LBase.Objects['results'].Arrays['instrument_recipes'].Count >= 3,
      'Base sound score did not save instrument recipes');
    LMix := DefaultStemMixRecipe(6);
    SetLength(LMix.Parts[0].Effects, 1);
    LMix.Parts[0].Effects[0].Settings := DefaultCatalogEffect(ceGain);
    LMix.Parts[0].Effects[0].Settings.Values[0] := -6;
    LDesign := TJSONObject.Create(['version', 1,
      'instruments', LBase.Objects['results'].Arrays['instrument_recipes'].Clone,
      'mix', EncodeStudioMixRecipe(LMix)]);
    LFX := SoundVariant(ARoot, 'effects', LBase, LDesign);
    Check(LFX.Objects['results'].Arrays['parts'].Objects[0].Strings['wav_sha256'] <>
      LBase.Objects['results'].Arrays['parts'].Objects[0].Strings['wav_sha256'], 'Part gain effect did not change actual PCM');
    for I := 1 to 5 do
    begin
      Check(LFX.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'] =
        LBase.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'], 'Part effect changed an unselected stem');
    end;
    LDesign.Objects['mix'].Booleans['bypass'] := True;
    LDry := SoundVariant(ARoot, 'dry', LFX, LDesign);
    for I := 0 to 5 do
    begin
      Check(LDry.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'] =
        LBase.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'], 'Dry score replay differs from the actual base stem');
    end;
    LRecipes := BuiltInInstrumentRecipes;
    LDesign.Arrays['instruments'].Delete(2);
    LDesign.Arrays['instruments'].Add(EncodeStudioInstrumentRecipe(FindInstrumentRecipe(LRecipes, 'fm-bell')));
    LTimbre := SoundVariant(ARoot, 'timbre', LBase, LDesign);
    Check(LTimbre.Objects['results'].Arrays['parts'].Objects[2].Strings['wav_sha256'] <>
      LBase.Objects['results'].Arrays['parts'].Objects[2].Strings['wav_sha256'], 'FM instrument did not change the actual lead');
    for I := 0 to 5 do
    begin
      if I <> 2 then
      begin
        Check(LTimbre.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'] =
          LBase.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'], 'FM edit changed another part');
      end;
    end;
    LDesign.Arrays['instruments'].Objects[2].Arrays['zones'].Objects[0].Objects['voice'].Arrays['envelope'].Floats[3] := 8;
    LDesign.Objects['mix'].Floats['tail_seconds'] := 0.05;
    LTail := SoundVariant(ARoot, 'release', LTimbre, LDesign);
    Check(LTail.Objects['results'].Objects['output_resources'].Int64s['tail_frames'] = 384000,
      'Actual output admission truncated the declared note release');
    LStream := OpenStudioInstrumentalAudio(ARoot, 'release', 2, LHash);
    LReader := nil;
    try
      LReader := TWaveFrameReader.Create(LStream);
      Check(LReader.FrameCount = LTail.Objects['results'].Objects['output_resources'].Int64s['frame_count'],
        'Saved audio has a different resource clock');
      LReader.SeekFrame(LTail.Objects['results'].Objects['decisions'].Int64s['music_frames'] + 48000);
      LSamples := LReader.ReadFrames(4096);
      LEnergy := 0;
      for I := 0 to High(LSamples) do
      begin
        LEnergy := LEnergy + Abs(LSamples[I]);
      end;
      Check(LEnergy > 0.01, 'Long edited release has no actual tail beyond the old one-second limit');
    finally
      LReader.Free;
      LStream.Free;
    end;
  finally
    LTail.Free;
    LTimbre.Free;
    LDry.Free;
    LFX.Free;
    LDesign.Free;
    LBase.Free;
    LProject.Free;
    LWrite.Free;
    LSettings.Free;
  end;
end;

begin
  CheckAutomaticHarmony;
  CheckSavedProfileFamily;
  CheckRoundTrip;
  CheckDesign;
  if (ParamCount = 2) and (ParamStr(1) = '--worker') then
  begin
    CheckWorker(ExpandFileName(ParamStr(2)));
  end;
  WriteLn('Studio sound codec checks=', GChecks);
end.
