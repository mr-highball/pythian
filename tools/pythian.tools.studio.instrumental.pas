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

unit pythian.tools.studio.instrumental;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.tools.studio.&library,
  pythian.tools.studio.instrumental.publication;

type
  TStudioInstrumentalCheck = TInstrumentalWorkCheck;

function RunStudioInstrumental(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TStudioInstrumentalCheck;
  const AProgress: TWorkProgressCallback; const ALibraryRoot: String = '';
  const ACacheRoot: String = '';
  const ALibraryProgress: TStudioLibraryProgress = nil): TJSONObject;

implementation

uses SysUtils, Math,
  pythian.audio, pythian.instrument, pythian.instrument.recipe, pythian.percussion,
  pythian.acoustic.profile, pythian.wfc.style.learner,
  pythian.wfc.production, pythian.wfc.phrase,
  pythian.music.pattern, pythian.music.sound, pythian.music.form,
  pythian.wfc.instrumental, pythian.wfc.instrumental.starter,
  pythian.wfc.percussion, pythian.wfc.musical.context,
  pythian.wfc.musical.corpus, wfc_music_voices_graph,
  wfc_sequence, wfc_sequence_text,
  pythian.tools.studio.jobs, pythian.tools.studio.instrumental.config,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.material,
  pythian.tools.studio.playlist.learning,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.instrumental.stream, pythian.tools.studio.form,
  pythian.wfc.instrumental.stream, pythian.tools.studio.sounds,
  pythian.tools.studio.style.json,
  pythian.tools.json, pythian.wfc.semantic.style, pythian.tools.studio.styles,
  pythian.tools.studio.blend, pythian.wfc.instrumental.blend;

type
  TStyleBlendWork = class
    Check: TStudioInstrumentalCheck;
    Callback: TWorkProgressCallback;
    procedure Observe(const AWork: TWorkProgress);
  end;

procedure TStyleBlendWork.Observe(const AWork: TWorkProgress);
var
  LWork: TWorkProgress;
begin
  if Assigned(Check) then
  begin
    Check;
  end;
  LWork := AWork;
  if LWork.Stage = 'studio_style_read' then
  begin
    { Big Boss: individual files have different byte clocks. Keep their detail,
      while the workflow counts complete parent files once through style_open. }
    LWork.Stage := 'studio_style_parent_read';
  end;
  if Assigned(Callback) then
  begin
    Callback(LWork);
  end;
end;

function RunSavedStyle(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TStudioInstrumentalCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LStyle: TSemanticStyle;
  LLeftStyle: TSemanticStyle;
  LRightStyle: TSemanticStyle;
  LBlendWork: TStyleBlendWork;
  LArchive: TAudioBytes;
  LDefinition: TSemanticStyleDefinition;
  LMaterial: TStudioStreamMaterial;
  LRoles: TInstrumentalRoles;
  LSettings, LDesign, LSource: TJSONObject;
  LRecipes: TJSONArray;
  I: Integer;
begin
  LStyle := nil;
  LLeftStyle := nil;
  LRightStyle := nil;
  LBlendWork := nil;
  LSettings := nil;
  LSource := TJSONObject(ARequest.Objects['style_source'].Clone);
  try
    if Assigned(ACheck) then ACheck;
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    if ARequest.Find('style_blend') = nil then
    begin
      LStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Strings['sha256'], AProgress), nil, nil, AProgress);
    end
    else
    begin
      LBlendWork := TStyleBlendWork.Create;
      LBlendWork.Check := ACheck;
      LBlendWork.Callback := AProgress;
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 0, 2);
      LLeftStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Arrays['parents'].Objects[0].Strings['sha256'], LBlendWork.Observe),
        nil, nil, LBlendWork.Observe);
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 1, 2);
      LRightStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Arrays['parents'].Objects[1].Strings['sha256'], LBlendWork.Observe),
        nil, nil, LBlendWork.Observe);
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 2, 2);
      ReportWork(LBlendWork.Observe, 'studio_style_blend', wuItems, 0, 1);
      LStyle := BlendInstrumentalStyles(LLeftStyle, LRightStyle,
        DecodeStudioBlend(ARequest.Find('style_blend')), 'Studio blend', LBlendWork.Observe);
      LArchive := LStyle.Encode(LBlendWork.Observe);
      RetainStudioStyleBytes(ACatalogRoot, LStyle.Identity, LArchive, LBlendWork.Observe);
      LSource.Strings['sha256'] := LStyle.Identity;
      LSource.Int64s['bytes'] := Length(LArchive);
      LArchive := nil;
      FreeAndNil(LLeftStyle);
      FreeAndNil(LRightStyle);
      ReportWork(LBlendWork.Observe, 'studio_style_blend', wuItems, 1, 1);
    end;
    LDefinition := LStyle.CopyDefinition(AProgress);
    if not LDefinition.Instrumental.Enabled or
      (LDefinition.Instrumental.SampleRate <> StudioInstrumentalRate) or
      (Length(LDefinition.Instrumental.Instruments) <> 3) or
      (Length(LDefinition.Instrumental.Percussion) <> 3) then
      raise EAudio.Create('This saved style needs the Studio three-voice/three-drum layout at 24 kHz');
    LSource.Integers['provider_count'] := Length(LDefinition.Providers);
    LSource.Integers['source_count'] := Length(LDefinition.Sources);
    LSource.Integers['contribution_count'] := Length(LDefinition.Runs);
    LSource.Strings['corpus_revision'] := LDefinition.Corpus.RevisionIdentity;
    LSettings := TJSONObject(LSource.Objects['settings'].Clone);
    if ARequest.Find('style_blend') <> nil then
    begin
      { Flat settings from the base are not the combined provider policy. Actual
        selected rules remain in the semantic archive and the explicit plan. }
      LSettings.Delete('controls');
      LSettings.Delete('form');
      if Length(LDefinition.Instrumental.Form) > 0 then
      begin
        LSettings.Add('form', EncodeStudioForm(LDefinition.Instrumental.Form));
        LSettings.Integers['cells'] := StudioFormCells(LDefinition.Instrumental.Form);
      end;
    end;
    { The retained mix already includes its original level controls. Apply it
      once; changing the performance length/seed never changes frozen learning. }
    LSettings.Delete('levels');
    LSettings.Add('levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]));
    LSettings.Delete('sound_design');
    LDesign := TJSONObject.Create(['version', 1]);
    LSettings.Add('sound_design', LDesign);
    LRecipes := TJSONArray.Create;
    LDesign.Add('instruments', LRecipes);
    for I := 0 to High(LDefinition.Instrumental.Instruments) do
      LRecipes.Add(EncodeStudioInstrumentRecipe(LDefinition.Instrumental.Instruments[I]));
    LDesign.Add('mix', EncodeStudioMixRecipe(LDefinition.Instrumental.Mix));
    LSource.Delete('settings');
    LSource.Add('settings', LSettings.Clone);
    LMaterial := Default(TStudioStreamMaterial);
    LMaterial.Style := LStyle;
    LMaterial.SavedStyle := LSource;
    LMaterial.StyleOptions := LDefinition.Instrumental.Options;
    LMaterial.Config := SemanticStyleVoiceLayout(LDefinition);
    LMaterial.ContextBinding := LDefinition.Instrumental.Options.ContextBinding;
    LMaterial.Form := LDefinition.Instrumental.Form;
    LMaterial.TempoMicroseconds := LDefinition.Instrumental.Options.TempoMicroseconds;
    LMaterial.Origin := 'Saved style: ' + LSource.Strings['name'] + '; ' + LDefinition.Instrumental.Origin;
    LMaterial.SoundRecipes := LDefinition.Instrumental.Instruments;
    SetLength(LMaterial.Models, Length(LDefinition.Providers));
    SetLength(LMaterial.Labels, Length(LDefinition.Providers));
    for I := 0 to High(LDefinition.Providers) do
    begin
      LMaterial.Models[I] := LDefinition.Providers[I].ModelText;
      LMaterial.Labels[I] := LDefinition.Providers[I].Contract.Name;
      if I >= Length(LMaterial.Config.Voices) + 3 then
        LMaterial.Labels[I] := 'percussion:' + LMaterial.Labels[I];
    end;
    SetLength(LRoles, Length(LMaterial.Config.Voices));
    for I := 0 to High(LRoles) do
    begin
      LRoles[I].Name := LDefinition.Providers[I + 2].Contract.RoleId;
      LRoles[I].InstrumentId := String(LDefinition.Instrumental.Instruments[I].Id);
      LRoles[I].OutputBus := I;
    end;
    if Assigned(ACheck) then ACheck;
    Result := RunStudioInstrumentalStream(ACatalogRoot, AJobId, ARequest,
      LSettings, nil, LMaterial, LRoles, LDefinition.Instrumental.Percussion, ACheck, AProgress);
  finally
    LSettings.Free;
    LStyle.Free;
    LLeftStyle.Free;
    LRightStyle.Free;
    LBlendWork.Free;
    LSource.Free;
  end;
end;

function RunStudioInstrumental(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TStudioInstrumentalCheck;
  const AProgress: TWorkProgressCallback; const ALibraryRoot,
  ACacheRoot: String; const ALibraryProgress: TStudioLibraryProgress): TJSONObject;
var
  LStarter: TInstrumentalStarter;
  LRoles: TInstrumentalRoles;
  LInstruments: array[0..2] of TRecipeInstrument;
  LSoundRecipes: TInstrumentRecipes;
  LZones: TInstrumentZones;
  LDrums: TPercussionDefinitions;
  LConfig: TJSONObject;
  LRow: TJSONObject;
  LDirectory: String;
  LRole: Integer;
  LMaterial: TJSONObject;
  LPattern: TPitchPattern;
  LOrigin: String;
  LMode: String;
  LRecipeHash: String;
  LPatternRole: Integer;
  LSoundRole: Integer;
  LSound: TMusicalSound;
  LAcousticProfile: TAcousticProfile;
  LIsPlaylist: Boolean;
  LPlaylistHasSound: Boolean;
  LCorpus: TMusicalCorpus;
  LLearning: TJSONObject;
  LReferenceMaterial: TJSONObject;
  LWorkingConfig: TJSONObject;
  LGraphConfig: TWfcMusicVoicesGraphConfig;
  LContextModel: TWfcSequenceModel;
  LCache: String;
  LTempo: Integer;
  LModelArtifact: TJSONObject;
  LStreamMaterial: TStudioStreamMaterial;
  LHasForm: Boolean;
  LForm: TMusicForm;
  LStyleHint: String;
  LAutoDesign: TJSONObject;
  LInstSelection: TJSONObject;
  LUseAdaptiveProduction, LAllAuto, LAnyAuto, LExplicitFamily, LUseLiveRockKit: Boolean;
  LPropI0, LPropI1, LPropI2, LPropReason: String;
  LPropLv: array[0..5] of Integer;
  LSnap, LPlObj, LPlItem: TJSONObject;
  LTagIdx, LPinIdx: Integer;
  LMgObj, LAcObj, LPinRow, LBlendObj, LStyleBlendReceipt, LDonorRow: TJSONObject;
  LPinArr, LDonorArr, LBlendDonorsOut: TJSONArray;
  LProdPins: TProductionBarPins;
  LPhrasePins: TPhrasePins;
  LOverFamily: TAcousticTimbreFamily;
  LLearnedStyle, LBlendedStyle: TLearnedStyleGraph;
  LDonorStyles: array of TLearnedStyleGraph;
  LDonorWeights: array of Double;
  LDonorLabels: array of String;
  LDonorId, LDonorLbl: String;
  LApplyBlendTimbre: Boolean;
  LWeightSum: Double;
  procedure SetStreamModels;
  var
    I, LAt: Integer;
    procedure AddModel(const AName: String; const AModel: TWfcSequenceModel);
    begin
      LAt := Length(LStreamMaterial.Models);
      SetLength(LStreamMaterial.Models, LAt + 1);
      SetLength(LStreamMaterial.Labels, LAt + 1);
      LStreamMaterial.Models[LAt] := EncodeWfcSequenceText(AModel);
      LStreamMaterial.Labels[LAt] := AName;
    end;
  begin
    LStreamMaterial.Models := nil;
    LStreamMaterial.Labels := nil;
    AddModel('harmony', LGraphConfig.HarmonyModel);
    AddModel('rhythm', LGraphConfig.RhythmModel);
    for I := 0 to High(LRoles) do AddModel('voice:' + LRoles[I].Name, LGraphConfig.Voices[I].Model);
    if LStreamMaterial.Context <> nil then
      AddModel(MusicalContextPassName, LStreamMaterial.Context);
    for I := 0 to High(LDrums) do AddModel('percussion:' + LDrums[I].Name, LDrums[I].Model);
  end;
begin
  if ARequest.Strings['kind'] = 'instrumental_style' then
    Exit(RunSavedStyle(ACatalogRoot, AJobId, ARequest, ACheck, AProgress));
  LConfig := ARequest.Objects['instrumental'];
  ValidateStudioInstrumentalConfig(LConfig);
  LHasForm := LConfig.Find('form') <> nil;
  LForm := DecodeStudioForm(LConfig.Find('form'));
  LSound := Default(TMusicalSound);
  LAcousticProfile := DefaultAcousticProfile;
  LDirectory := StudioJobDirectory(ACatalogRoot, AJobId);
  LStarter := nil;
  LMaterial := nil;
  LCorpus := nil;
  LLearning := nil;
  LWorkingConfig := nil;
  LReferenceMaterial := nil;
  LInstSelection := nil;
  LStyleBlendReceipt := nil;
  LLearnedStyle := DefaultLearnedStyleGraph;
  LIsPlaylist := ARequest.Objects['project_snapshot'].Find('playlist') <> nil;
  LPlaylistHasSound := False;
  LUseAdaptiveProduction := False;
  for LRole := 0 to 2 do LInstruments[LRole] := nil;
  Result := TJSONObject.Create;
  try
    try
    if Assigned(ACheck) then ACheck;
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    LOrigin := StudioInstrumentalOrigin;
    LMode := 'major';
    LPattern := nil;
    LPatternRole := 2;
    LRecipeHash := '';
    LSoundRole := -1;
    if LIsPlaylist then
    begin
      AdmitStudioInstrumentalOutput(ACatalogRoot, ARequest.Int64s['duration_ms'],
        StudioSoundTailFrames(LConfig, StudioInstrumentalRate));
      LCache := ACacheRoot;
      if LCache = '' then LCache := SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_LEARNING_CACHE_ROOT');
      if LCache = '' then LCache := IncludeTrailingPathDelimiter(ACatalogRoot) +
        'studio' + PathDelim + 'musical-cache';
      LCorpus := LearnStudioPlaylist(ACatalogRoot, ALibraryRoot, LCache, AJobId,
        ARequest.Objects['project_snapshot'].Objects['playlist'], LLearning, AProgress,
        ALibraryProgress);
      LModelArtifact := StudioMusicalVocabulary(LCorpus, True, AProgress, LLearning.Arrays['audio_sources']);
      try
        WriteStudioJSONNew(LDirectory + PathDelim + 'musical-vocabulary.json', LModelArtifact);
      finally
        LModelArtifact.Free;
      end;
      LLearning.Objects['vocabulary'].Add('artifact', 'musical-vocabulary.json');
      LOrigin := StudioPlaylistOrigin;
      LRecipeHash := StudioTextHash(StudioPlaylistLearningPolicy +
        ARequest.Objects['project_snapshot'].Objects['playlist'].AsJSON);
      LWorkingConfig := TJSONObject(LConfig.Clone);
      LConfig := LWorkingConfig;
      LTempo := LLearning.Integers['output_tempo_microseconds'];
      LConfig.Integers['tempo_bpm'] := Round(60000000 / LTempo);
      if not LHasForm then LConfig.Integers['cells'] := 16;
      LAcousticProfile := DecodeStudioAcousticProfile(LLearning.Find('acoustic_profile'));
      LLearnedStyle := DecodeLearnedStyleGraph(LLearning.Find('learned_style'));
      LProdPins := nil;
      LPhrasePins := nil;
      if (LConfig.Find('multi_graph') <> nil) and (LConfig.Find('multi_graph').JSONType = jtObject) then
      begin
        LMgObj := LConfig.Objects['multi_graph'];
        { Cross-Song Multi-Graph WFC Style Transfer & Weighted Donor Blending:
          Blends Graph 2 (ProductionCorpus) + Graph 3 (MotifBank) + optional
          AcousticProfile from 1..6 donor tracks and applies them onto THIS
          project's learned Graph 1 Harmony / Chord / Section constraints! }
        if (LMgObj.Find('style_blend') <> nil) and (LMgObj.Find('style_blend').JSONType = jtObject) then
        begin
          LBlendObj := LMgObj.Objects['style_blend'];
          LApplyBlendTimbre := LBlendObj.Get('apply_timbre', True);
          LDonorArr := LBlendObj.Arrays['donors'];
          SetLength(LDonorStyles, LDonorArr.Count);
          SetLength(LDonorWeights, LDonorArr.Count);
          SetLength(LDonorLabels, LDonorArr.Count);
          LWeightSum := 0.0;
          for LPinIdx := 0 to LDonorArr.Count - 1 do
          begin
            LDonorId := Trim(LDonorArr.Objects[LPinIdx].Strings['job_id']);
            LDonorWeights[LPinIdx] := Max(1, LDonorArr.Objects[LPinIdx].Integers['weight']);
            LWeightSum := LWeightSum + LDonorWeights[LPinIdx];
            LDonorStyles[LPinIdx] := LoadJobLearnedStyleGraph(ACatalogRoot, LDonorId, LDonorLbl);
            LDonorLabels[LPinIdx] := LDonorLbl;
          end;
          LBlendedStyle := BlendStyleGraphs(LDonorStyles, LDonorWeights, LApplyBlendTimbre);
          if LBlendedStyle.ProductionCorpus.Valid then
            LLearnedStyle.ProductionCorpus := CopyLearnedProductionCorpus(LBlendedStyle.ProductionCorpus);
          if LBlendedStyle.MotifBank.Valid then
            LLearnedStyle.MotifBank := CopyLearnedMotifBank(LBlendedStyle.MotifBank);
          if LApplyBlendTimbre and LBlendedStyle.Profile.Valid then
          begin
            LAcousticProfile := LBlendedStyle.Profile;
            LLearnedStyle.Profile := LBlendedStyle.Profile;
          end;
          LLearnedStyle.DonorLabel := LBlendedStyle.DonorLabel;
          LLearnedStyle.Valid := LLearnedStyle.ProductionCorpus.Valid or LLearnedStyle.MotifBank.Valid or LAcousticProfile.Valid;

          LStyleBlendReceipt := TJSONObject.Create;
          LStyleBlendReceipt.Add('applied', True);
          LStyleBlendReceipt.Add('experimental', True);
          LStyleBlendReceipt.Add('apply_timbre', LApplyBlendTimbre);
          LStyleBlendReceipt.Add('donor_summary', LBlendedStyle.DonorLabel);
          LStyleBlendReceipt.Add('harmony_source_project', ARequest.Get('project_id', ''));
          LStyleBlendReceipt.Add('blended_bars', LLearnedStyle.ProductionCorpus.SourceBarCount);
          LStyleBlendReceipt.Add('blended_motifs', Length(LLearnedStyle.MotifBank.Motifs));
          LBlendDonorsOut := TJSONArray.Create;
          for LPinIdx := 0 to LDonorArr.Count - 1 do
          begin
            LDonorRow := TJSONObject.Create;
            LDonorRow.Add('job_id', Trim(LDonorArr.Objects[LPinIdx].Strings['job_id']));
            LDonorRow.Add('label', LDonorLabels[LPinIdx]);
            LDonorRow.Add('weight', Round(LDonorWeights[LPinIdx]));
            LDonorRow.Add('share_pct', Round(100.0 * LDonorWeights[LPinIdx] / Max(1.0, LWeightSum)));
            LDonorRow.Add('bars', LDonorStyles[LPinIdx].ProductionCorpus.SourceBarCount);
            LDonorRow.Add('motifs', Length(LDonorStyles[LPinIdx].MotifBank.Motifs));
            if LDonorStyles[LPinIdx].Profile.Valid then
              LDonorRow.Add('timbre_family', AcousticTimbreFamilyKey(LDonorStyles[LPinIdx].Profile.TimbreFamily));
            LBlendDonorsOut.Add(LDonorRow);
          end;
          LStyleBlendReceipt.Add('donors', LBlendDonorsOut);
        end;
        if (LMgObj.Find('acoustic_overrides') <> nil) and (LMgObj.Find('acoustic_overrides').JSONType = jtObject) then
        begin
          LAcObj := LMgObj.Objects['acoustic_overrides'];
          LAcousticProfile.Valid := True;
          if LAcObj.Find('brightness') <> nil then LAcousticProfile.Brightness01 := LAcObj.Integers['brightness'] / 100.0;
          if LAcObj.Find('sub_weight') <> nil then LAcousticProfile.SubWeight01 := LAcObj.Integers['sub_weight'] / 100.0;
          if LAcObj.Find('space_tail') <> nil then LAcousticProfile.SpaceTail01 := LAcObj.Integers['space_tail'] / 100.0;
          if LAcObj.Find('stereo_width') <> nil then LAcousticProfile.StereoWidth01 := LAcObj.Integers['stereo_width'] / 100.0;
          if LAcObj.Find('grit') <> nil then LAcousticProfile.Grit01 := LAcObj.Integers['grit'] / 100.0;
          if LAcObj.Find('punch') <> nil then LAcousticProfile.Punch01 := LAcObj.Integers['punch'] / 100.0;
          if LAcObj.Find('pluckiness') <> nil then LAcousticProfile.Pluckiness01 := LAcObj.Integers['pluckiness'] / 100.0;
          if LAcObj.Find('guitar_fuzz') <> nil then LAcousticProfile.GuitarFuzz01 := LAcObj.Integers['guitar_fuzz'] / 100.0;
          if LAcObj.Find('cymbal_wash') <> nil then LAcousticProfile.CymbalWash01 := LAcObj.Integers['cymbal_wash'] / 100.0;
          if LAcObj.Find('harmonic_purity') <> nil then LAcousticProfile.HarmonicPurity01 := LAcObj.Integers['harmonic_purity'] / 100.0;
          if LAcObj.Find('attack_softness') <> nil then LAcousticProfile.AttackSoftness01 := LAcObj.Integers['attack_softness'] / 100.0;
          if LAcObj.Find('drum_presence') <> nil then LAcousticProfile.DrumPresence01 := LAcObj.Integers['drum_presence'] / 100.0;
          if LAcObj.Find('dynamic_range') <> nil then LAcousticProfile.DynamicRange01 := LAcObj.Integers['dynamic_range'] / 100.0;
          if LAcObj.Find('sub_beat_drive') <> nil then
          begin
            LAcousticProfile.SubBeatDrive01 := LAcObj.Integers['sub_beat_drive'] / 100.0;
            if LAcousticProfile.SubBeatDrive01 >= 0.45 then LAcousticProfile.PulseSubdivision := 4
            else if LAcousticProfile.SubBeatDrive01 >= 0.22 then LAcousticProfile.PulseSubdivision := 2
            else LAcousticProfile.PulseSubdivision := 1;
          end;
          if LAcObj.Find('bass_pulse') <> nil then LAcousticProfile.BassPulse01 := LAcObj.Integers['bass_pulse'] / 100.0;
          LExplicitFamily := (LAcObj.Find('timbre_family') <> nil) and
            TryParseAcousticTimbreFamily(LAcObj.Strings['timbre_family'], LOverFamily);
          if LExplicitFamily then
            LAcousticProfile.TimbreFamily := LOverFamily
          else
            LAcousticProfile.TimbreFamily := ClassifyAcousticTimbreFamily(LAcousticProfile);
          ValidateAcousticProfile(LAcousticProfile);
        end;
        if (LMgObj.Find('production_pins') <> nil) and (LMgObj.Find('production_pins').JSONType = jtArray) then
        begin
          LPinArr := LMgObj.Arrays['production_pins'];
          SetLength(LProdPins, LPinArr.Count);
          for LPinIdx := 0 to LPinArr.Count - 1 do
          begin
            LPinRow := LPinArr.Objects[LPinIdx];
            LProdPins[LPinIdx].BarIndex := LPinRow.Get('bar', 0);
            LProdPins[LPinIdx].ArcToken := LPinRow.Get('arc', '');
            LProdPins[LPinIdx].TextureToken := LPinRow.Get('texture', '');
            LProdPins[LPinIdx].FeelToken := LPinRow.Get('feel', '');
          end;
        end;
        if (LMgObj.Find('phrase_pins') <> nil) and (LMgObj.Find('phrase_pins').JSONType = jtArray) then
        begin
          LPinArr := LMgObj.Arrays['phrase_pins'];
          SetLength(LPhrasePins, LPinArr.Count);
          for LPinIdx := 0 to LPinArr.Count - 1 do
          begin
            LPinRow := LPinArr.Objects[LPinIdx];
            LPhrasePins[LPinIdx].PhraseIndex := LPinRow.Get('phrase', 0);
            LPhrasePins[LPinIdx].RoleToken := LPinRow.Get('role', '');
            LPhrasePins[LPinIdx].DensityToken := LPinRow.Get('density', '');
          end;
        end;
      end;
      { Gather style hint only as fallback when acoustics are unavailable }
      LSnap := ARequest.Objects['project_snapshot'];
      LStyleHint := LSnap.Get('style_intent', '') + ' ' + LSnap.Get('name', '');
      if (LSnap.Find('playlist') <> nil) and (LSnap.Objects['playlist'].Find('items') <> nil) and
        (LSnap.Objects['playlist'].Arrays['items'].Count > 0) then
      begin
        LPlObj := LSnap.Objects['playlist'];
        LPlItem := LPlObj.Arrays['items'].Objects[0];
        LStyleHint := LStyleHint + ' ' + LPlItem.Get('title', '');
        if LPlItem.Find('classifications') <> nil then
          for LTagIdx := 0 to LPlItem.Arrays['classifications'].Count - 1 do
            LStyleHint := LStyleHint + ' ' + LPlItem.Arrays['classifications'].Strings[LTagIdx];
      end;

      { Resolve any 'auto' instrument slots directly from measured pure-DSP acoustics }
      LAllAuto := True;
      LAnyAuto := False;
      for LRole := 0 to 2 do
        if LConfig.Arrays['instruments'].Strings[LRole] = 'auto' then
          LAnyAuto := True
        else
          LAllAuto := False;
      if LAnyAuto then
      begin
        StudioProposeInstrumentsFromAcoustics(LAcousticProfile, LStyleHint,
          LPropI0, LPropI1, LPropI2,
          LPropLv[0], LPropLv[1], LPropLv[2], LPropLv[3], LPropLv[4], LPropLv[5],
          LPropReason);
        if LConfig.Arrays['instruments'].Strings[0] = 'auto' then
          LConfig.Arrays['instruments'].Strings[0] := LPropI0;
        if LConfig.Arrays['instruments'].Strings[1] = 'auto' then
          LConfig.Arrays['instruments'].Strings[1] := LPropI1;
        if LConfig.Arrays['instruments'].Strings[2] = 'auto' then
          LConfig.Arrays['instruments'].Strings[2] := LPropI2;
        if LAllAuto then
          for LRole := 0 to 5 do
            LConfig.Arrays['levels'].Integers[LRole] := LPropLv[LRole];
        LInstSelection := TJSONObject.Create;
        LInstSelection.Add('mode', 'audio_proposed');
        LInstSelection.Add('experimental', True);
        LInstSelection.Add('timbre_family', AcousticTimbreFamilyKey(LAcousticProfile.TimbreFamily));
        LInstSelection.Add('timbre_family_label', AcousticTimbreFamilyLabel(LAcousticProfile.TimbreFamily));
        LInstSelection.Add('reason', LPropReason);
        LInstSelection.Add('instruments', LConfig.Arrays['instruments'].Clone);
      end
      else
      begin
        LInstSelection := TJSONObject.Create;
        LInstSelection.Add('mode', 'operator_selected');
        LInstSelection.Add('experimental', False);
        LInstSelection.Add('timbre_family', AcousticTimbreFamilyKey(LAcousticProfile.TimbreFamily));
        LInstSelection.Add('timbre_family_label', AcousticTimbreFamilyLabel(LAcousticProfile.TimbreFamily));
        LInstSelection.Add('reason', 'Explicitly selected by operator.');
        LInstSelection.Add('instruments', LConfig.Arrays['instruments'].Clone);
      end;

      { Attach an adaptive pure-DSP effects/sound-design rack derived from the
        measured acoustic profile + tempo when built-in synth/guitar recipes are selected
        and no explicit operator sound_design override was provided. Legacy raw
        oscillator tests stay dry and bit-exact. }
      if LConfig.Find('sound_design') = nil then
      begin
        LAutoDesign := StudioAdaptiveSoundDesign(LStyleHint, LAcousticProfile, LTempo,
          LConfig.Arrays['instruments'].Strings[0],
          LConfig.Arrays['instruments'].Strings[1],
          LConfig.Arrays['instruments'].Strings[2], StudioInstrumentalRate);
        if LAutoDesign <> nil then
        begin
          LConfig.Add('sound_design', LAutoDesign);
          LUseAdaptiveProduction := LAcousticProfile.Valid;
          AdmitStudioInstrumentalOutput(ACatalogRoot, ARequest.Int64s['duration_ms'],
            StudioSoundTailFrames(LConfig, StudioInstrumentalRate));
        end;
      end;
      ValidateStudioInstrumentalConfig(LConfig);
      LGraphConfig := LCorpus.Config;
      LContextModel := LCorpus.ContextModel;
      SetLength(LRoles, 3);
      for LRole := 0 to 2 do LRoles[LRole].Name := LCorpus.CopyRoleNames[LRole];
      LPlaylistHasSound := LCorpus.ProposedSound(LSound);
      LReferenceMaterial := TJSONObject.Create;
      LReferenceMaterial.Add('source', LLearning.Objects['reference_source'].Clone);
    end
    else if ARequest.Objects['project_snapshot'].Find('musical_material') <> nil then
    begin
      LMaterial := CanonicalStudioMaterial(ARequest.Objects['project_snapshot'].Objects['musical_material']);
      LRecipeHash := StudioTextHash(LMaterial.AsJSON);
      LMode := LMaterial.Strings['mode'];
      if (LMaterial.Find('sound') <> nil) and
        (LMaterial.Objects['sound'].Strings['decision'] <> 'bypassed') then
      begin
        LSoundRole := LMaterial.Objects['sound'].Integers['part'];
        LSound := DecodeStudioSound(LMaterial.Objects['sound']);
      end;
      if LMaterial.Integers['part'] >= 0 then
      begin
        LPatternRole := LMaterial.Integers['part'];
        LPattern := DecodeStudioPitchPattern(LMaterial.Arrays['pattern']);
      end;
      LOrigin := 'Operator musical choices with authored accompaniment; experimental pitch cells, explicit part assignment and WFC decisions; no source-audio grains';
    end;
    if LConfig.Find('mode') <> nil then LMode := LConfig.Strings['mode'];
    if not LIsPlaylist then
    begin
      { Resolve any 'auto' instrument slot safely for non-playlist jobs }
      LAnyAuto := False;
      for LRole := 0 to 2 do
        if LConfig.Arrays['instruments'].Strings[LRole] = 'auto' then LAnyAuto := True;
      if LAnyAuto then
      begin
        LWorkingConfig := TJSONObject(LConfig.Clone);
        LConfig := LWorkingConfig;
        if LConfig.Arrays['instruments'].Strings[0] = 'auto' then
          LConfig.Arrays['instruments'].Strings[0] := 'analog-bass';
        if LConfig.Arrays['instruments'].Strings[1] = 'auto' then
          LConfig.Arrays['instruments'].Strings[1] := 'unison-pad';
        if LConfig.Arrays['instruments'].Strings[2] = 'auto' then
          LConfig.Arrays['instruments'].Strings[2] := 'soft-lead';
      end;
      LStarter := TInstrumentalStarter.Create(LConfig.Integers['tonic'],
        LMode = 'natural_minor', LPattern, LPatternRole, AProgress);
      LRoles := LStarter.CopyRoles;
      LGraphConfig := LStarter.Config;
      LContextModel := LStarter.ContextModel;
    end;
    if LConfig.Find('sound_design') <> nil then
    begin
      LPlaylistHasSound := False;
      LSoundRole := -1;
    end;
    SetLength(LSoundRecipes, 3);
    for LRole := 0 to 2 do
    begin
      if LIsPlaylist or LHasForm then
      begin
        LZones := StudioPlaylistInstrumentZones;
        LRoles[LRole].OutputBus := LRole;
      end
      else LZones := LRoles[LRole].Instrument.CopyZones;
      LInstruments[LRole] := CreateStudioRecipeInstrument(LZones,
        LConfig.Arrays['instruments'].Strings[LRole], LSound,
        (LRole = LSoundRole) or LPlaylistHasSound, StudioInstrumentalRate, LConfig, LRole);
      LRoles[LRole].Instrument := LInstruments[LRole].Instrument;
      LSoundRecipes[LRole] := LInstruments[LRole].CopyRecipe;
      if LIsPlaylist then
        LRoles[LRole].InstrumentId := 'playlist-primary-v1-' + LConfig.Arrays['instruments'].Strings[LRole]
      else if LHasForm then
        LRoles[LRole].InstrumentId := 'structured-primary-v1-' + LConfig.Arrays['instruments'].Strings[LRole]
      else LRoles[LRole].InstrumentId := 'starter-' + LConfig.Arrays['instruments'].Strings[LRole];
      if LConfig.Find('sound_design') <> nil then
      begin
        LRow := EncodeStudioInstrumentRecipe(LSoundRecipes[LRole]);
        try
          LRoles[LRole].InstrumentId := 'operator-patch-v1-' +
            HashNativeText(WriteNativeJSON(LRow, 262144));
        finally
          LRow.Free;
        end;
      end;
      if LRole = LSoundRole then
        LRoles[LRole].InstrumentId := LRoles[LRole].InstrumentId + '-cutoff' +
          IntToStr(LSound.CutoffHz) + '-sustain' + IntToStr(LSound.SustainPercent);
    end;
    LStreamMaterial := Default(TStudioStreamMaterial);
    LStreamMaterial.SoundRecipes := LSoundRecipes;
    LStreamMaterial.Config := CopyWfcMusicVoicesGraphConfig(LGraphConfig);
    LStreamMaterial.Context := LContextModel;
    LStreamMaterial.ContextBinding := icbDrivenRole;
    LStreamMaterial.Form := LForm;
    LStreamMaterial.TempoMicroseconds := Round(60000000 / LConfig.Integers['tempo_bpm']);
    LStreamMaterial.Origin := LOrigin;
    LStreamMaterial.Reference := LMaterial;
    LStreamMaterial.Material := LMaterial;
    LStreamMaterial.RecipeHash := LRecipeHash;
    LStreamMaterial.HasSound := LSoundRole >= 0;
    LStreamMaterial.Sound := LSound;
    LStreamMaterial.SoundPart := LSoundRole;
    if LIsPlaylist then
    begin
      LDrums := LCorpus.CopyPercussion(StudioInstrumentalRate);
      for LRole := 0 to 2 do LDrums[LRole].OutputBus := LRole + 3;
      if LUseAdaptiveProduction and (Length(LDrums) = 3) then
      begin
        LUseLiveRockKit := (LAcousticProfile.TimbreFamily = atfRockGuitar) or
          ((LAcousticProfile.CymbalWash01 >= 0.30) and (LAcousticProfile.SubWeight01 < 0.55)) or
          (LConfig.Arrays['instruments'].Strings[1] = 'crunch-guitar') or
          (LConfig.Arrays['instruments'].Strings[2] = 'fuzz-guitar');
        if LUseLiveRockKit then
        begin
          { Acoustic live rock drum kit: woody punchy kick, cracking maple snare,
            and washed bronze crash/ride/open-hat cymbals. }
          LDrums[0].Settings.Character := pcLiveRock;
          LDrums[0].Settings.ToneHz := 52.0 + (1.0 - LAcousticProfile.SubWeight01) * 10.0;
          LDrums[0].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            1900.0 + LAcousticProfile.Brightness01 * 1200.0);
          LDrums[1].Settings.Character := pcLiveRock;
          LDrums[1].Settings.ToneHz := 188.0 + LAcousticProfile.Brightness01 * 38.0;
          LDrums[1].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            2200.0 + LAcousticProfile.Brightness01 * 2400.0);
          LDrums[1].Settings.ReleaseSeconds := 0.045 + LAcousticProfile.SpaceTail01 * 0.045;
          LDrums[2].Settings.Character := pcLiveRock;
          LDrums[2].Settings.GateSeconds := 0.34 + LAcousticProfile.CymbalWash01 * 0.22;
          LDrums[2].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            5200.0 + LAcousticProfile.Brightness01 * 2600.0);
          LDrums[2].Settings.ReleaseSeconds := 0.16 + LAcousticProfile.CymbalWash01 * 0.16;
        end
        else
        begin
          { Rich studio electronic/hybrid percussion: kick beater click, pitched snare
            shell drop, metallic TR-808/909 hats. }
          LDrums[0].Settings.Character := pcRichStudio;
          LDrums[0].Settings.ToneHz := 42.0 + (1.0 - LAcousticProfile.SubWeight01) * 14.0;
          LDrums[0].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            1350.0 + LAcousticProfile.Brightness01 * 1250.0);
          LDrums[1].Settings.Character := pcRichStudio;
          LDrums[1].Settings.ToneHz := 162.0 + LAcousticProfile.Brightness01 * 48.0;
          LDrums[1].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            1600.0 + LAcousticProfile.Brightness01 * 2400.0);
          LDrums[1].Settings.ReleaseSeconds := 0.04 + LAcousticProfile.SpaceTail01 * 0.065;
          LDrums[2].Settings.Character := pcRichStudio;
          LDrums[2].Settings.CutoffHz := Min(StudioInstrumentalRate * 0.4,
            4600.0 + LAcousticProfile.Brightness01 * 3200.0);
          LDrums[2].Settings.ReleaseSeconds := 0.02 + LAcousticProfile.SpaceTail01 * 0.028;
        end;
      end;
      LStreamMaterial.Corpus := LCorpus;
      LStreamMaterial.ContextBinding := icbChordRhythm;
      LStreamMaterial.TempoMicroseconds := LTempo;
      LStreamMaterial.Reference := LReferenceMaterial;
      LStreamMaterial.HasSound := LPlaylistHasSound;
      LStreamMaterial.SoundPart := -1;
      LStreamMaterial.AcousticProfile := LAcousticProfile;
      LStreamMaterial.LearnedProduction := CopyLearnedProductionCorpus(LLearnedStyle.ProductionCorpus);
      LStreamMaterial.LearnedMotifs := CopyLearnedMotifBank(LLearnedStyle.MotifBank);
      LStreamMaterial.EnableProductionGraph := LUseAdaptiveProduction;
      LStreamMaterial.ProductionPins := LProdPins;
      LStreamMaterial.PhrasePins := LPhrasePins;
      LStreamMaterial.InstrumentSelection := LInstSelection;
      LStreamMaterial.StyleBlendReceipt := LStyleBlendReceipt;
    end
    else
    begin
      LDrums := LStarter.CopyPercussion(StudioInstrumentalRate);
      if LHasForm then
        LStreamMaterial.Origin := LOrigin + '; caller-authored section structure';
      if (LConfig.Find('controls') = nil) or LConfig.Objects['controls'].Booleans['guide'] then
      begin
        LStreamMaterial.DomainProvider := LStarter.GuideMasksRange;
        { Big Boss: actual authored domains already bind all parts. The paired
          context remains only when it carries the operator's selected notes. }
        if Length(LPattern) = 0 then LStreamMaterial.Context := nil;
      end;
    end;
    SetStreamModels;
    FreeAndNil(Result);
    Result := RunStudioInstrumentalStream(ACatalogRoot, AJobId, ARequest, LConfig,
      LLearning, LStreamMaterial, LRoles, LDrums, ACheck, AProgress);
  except
    FreeAndNil(Result);
    raise;
    end;
  finally
    LStyleBlendReceipt.Free;
    LInstSelection.Free;
    LReferenceMaterial.Free;
    LLearning.Free;
    LWorkingConfig.Free;
    LMaterial.Free;
    LStarter.Free;
    LCorpus.Free;
    for LRole := 0 to 2 do LInstruments[LRole].Free;
  end;
end;

end.
