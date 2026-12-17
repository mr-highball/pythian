(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.instrumental;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.acoustic.profile,
  pythian.wfc.production, pythian.wfc.phrase,
  pythian.tools.studio.&library,
  pythian.tools.studio.instrumental.publication;

type
  TStudioInstrumentalCheck = TInstrumentalWorkCheck;

procedure DecodeMultiGraphOverridesAndPins(const AMgObj: TJSONObject;
  var AAcousticProfile: TAcousticProfile;
  var AProdPins: TProductionBarPins;
  var APhrasePins: TPhrasePins;
  out AHasOverridesOrPins: Boolean;
  out AHasAcousticOverrides: Boolean);

function RunStudioInstrumental(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TStudioInstrumentalCheck;
  const AProgress: TWorkProgressCallback; const ALibraryRoot: String = '';
  const ACacheRoot: String = '';
  const ALibraryProgress: TStudioLibraryProgress = nil): TJSONObject;

implementation

uses SysUtils, Math,
  pythian.audio, pythian.time, pythian.instrument, pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.mix.recipe, pythian.percussion, pythian.phys.types,
  pythian.wfc.style.learner, pythian.wfc.hook,
  pythian.music.observations, pythian.music.pattern, pythian.music.sound, pythian.music.form, pythian.music.blend,
  pythian.wfc.instrumental, pythian.wfc.instrumental.starter,
  pythian.wfc.percussion, pythian.wfc.musical.context,
  pythian.wfc.musical.corpus, wfc_music_voices_graph,
  wfc_sequence, wfc_sequence_text,
  pythian.tools.studio.jobs, pythian.tools.studio.instrumental.config,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.playlist.learning,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.instrumental.stream, pythian.tools.studio.form,
  pythian.wfc.instrumental.stream, pythian.tools.studio.sounds,
  pythian.tools.studio.style.json, pythian.tools.studio.tone,
  pythian.tools.json, pythian.wfc.semantic.style, pythian.tools.studio.styles,
  pythian.tools.studio.blend, pythian.wfc.instrumental.blend,
  pythian.tools.studio.style.candidate;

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
    { individual files have different byte clocks. Keep their detail,
      while the workflow counts complete parent files once through style_open. }
    LWork.Stage := 'studio_style_parent_read';
  end;
  if Assigned(Callback) then
  begin
    Callback(LWork);
  end;
end;

procedure ApplyMultiGraphStyleBlend(const ACatalogRoot, AProjectId: String;
  const AMgObj: TJSONObject; var ALearnedStyle: TLearnedStyleGraph;
  var AAcousticProfile: TAcousticProfile; out AReceipt: TJSONObject);
var
  LBlendObj, LDonorRow: TJSONObject;
  LDonorArr, LBlendDonorsOut: TJSONArray;
  LDonorStyles: array of TLearnedStyleGraph;
  LDonorWeights: array of Double;
  LDonorLabels: array of String;
  LBlendedStyle: TLearnedStyleGraph;
  LDonorId, LDonorLbl: String;
  LApplyBlendTimbre: Boolean;
  LWeightSum: Double;
  LPinIdx: Integer;
begin
  AReceipt := nil;
  if (AMgObj = nil) or (AMgObj.Find('style_blend') = nil) or
    (AMgObj.Find('style_blend').JSONType <> jtObject) then Exit;
  LBlendObj := AMgObj.Objects['style_blend'];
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
  LBlendedStyle := BlendStoredStyleGraphs(LDonorStyles, LDonorWeights, LApplyBlendTimbre);
  for LPinIdx := 0 to High(ALearnedStyle.Archetypes) do
    InheritBlendedLayers(ALearnedStyle.Archetypes[LPinIdx], LBlendedStyle);
  if LBlendedStyle.ProductionCorpus.Valid then
    ALearnedStyle.ProductionCorpus := CopyLearnedProductionCorpus(LBlendedStyle.ProductionCorpus);
  if LBlendedStyle.MotifBank.Valid then
    ALearnedStyle.MotifBank := CopyLearnedMotifBank(LBlendedStyle.MotifBank);
  if LBlendedStyle.OrchestrationCorpus.Valid then
    ALearnedStyle.OrchestrationCorpus := CopyLearnedOrchestrationCorpus(LBlendedStyle.OrchestrationCorpus);
  if LApplyBlendTimbre and LBlendedStyle.Profile.Valid then
  begin
    AAcousticProfile := LBlendedStyle.Profile;
    ALearnedStyle.Profile := LBlendedStyle.Profile;
  end;
  ALearnedStyle.DonorLabel := LBlendedStyle.DonorLabel;
  ALearnedStyle.Valid := ALearnedStyle.ProductionCorpus.Valid or ALearnedStyle.MotifBank.Valid or
    ALearnedStyle.OrchestrationCorpus.Valid or AAcousticProfile.Valid;

  AReceipt := TJSONObject.Create;
  AReceipt.Add('applied', True);
  AReceipt.Add('experimental', True);
  AReceipt.Add('apply_timbre', LApplyBlendTimbre);
  AReceipt.Add('donor_summary', LBlendedStyle.DonorLabel);
  AReceipt.Add('harmony_source_project', AProjectId);
  AReceipt.Add('blended_bars', ALearnedStyle.ProductionCorpus.SourceBarCount);
  AReceipt.Add('blended_motifs', Length(ALearnedStyle.MotifBank.Motifs));
  AReceipt.Add('blended_voices', Length(ALearnedStyle.OrchestrationCorpus.Voices));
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
  AReceipt.Add('donors', LBlendDonorsOut);
end;

procedure DecodeMultiGraphOverridesAndPins(const AMgObj: TJSONObject;
  var AAcousticProfile: TAcousticProfile;
  var AProdPins: TProductionBarPins;
  var APhrasePins: TPhrasePins;
  out AHasOverridesOrPins: Boolean;
  out AHasAcousticOverrides: Boolean);
var
  LAcObj, LPinRow: TJSONObject;
  LPinArr: TJSONArray;
  LPinIdx: Integer;
  LExplicitFamily: Boolean;
  LOverFamily: TAcousticTimbreFamily;
  LFxRaw, LDrumRaw, LGrooveRaw, LVoicRaw, LPercRaw: String;
  LFxKind: TProductionFxSpaceKind;
  LDrumKind: TProductionDrumPhraseRole;
  LGrooveKind: TProductionGroovePatternKind;
  LVoicKind: TProductionVoicingRole;
  LPinKit: TPercussionCharacter;
  LPinAux: TOrchestrationAuxKind;
begin
  AHasOverridesOrPins := False;
  AHasAcousticOverrides := False;
  if AMgObj = nil then Exit;
  if (AMgObj.Find('acoustic_overrides') <> nil) and
    (AMgObj.Find('acoustic_overrides').JSONType = jtObject) then
  begin
    LAcObj := AMgObj.Objects['acoustic_overrides'];
    if not AAcousticProfile.Valid then
      AAcousticProfile := DefaultAcousticProfile;
    AAcousticProfile.Valid := True;
    if LAcObj.Find('brightness') <> nil then AAcousticProfile.Brightness01 := LAcObj.Integers['brightness'] / 100.0;
    if LAcObj.Find('sub_weight') <> nil then AAcousticProfile.SubWeight01 := LAcObj.Integers['sub_weight'] / 100.0;
    if LAcObj.Find('space_tail') <> nil then AAcousticProfile.SpaceTail01 := LAcObj.Integers['space_tail'] / 100.0;
    if LAcObj.Find('stereo_width') <> nil then AAcousticProfile.StereoWidth01 := LAcObj.Integers['stereo_width'] / 100.0;
    if LAcObj.Find('grit') <> nil then AAcousticProfile.Grit01 := LAcObj.Integers['grit'] / 100.0;
    if LAcObj.Find('punch') <> nil then AAcousticProfile.Punch01 := LAcObj.Integers['punch'] / 100.0;
    if LAcObj.Find('pluckiness') <> nil then AAcousticProfile.Pluckiness01 := LAcObj.Integers['pluckiness'] / 100.0;
    if LAcObj.Find('guitar_fuzz') <> nil then AAcousticProfile.GuitarFuzz01 := LAcObj.Integers['guitar_fuzz'] / 100.0;
    if LAcObj.Find('cymbal_wash') <> nil then AAcousticProfile.CymbalWash01 := LAcObj.Integers['cymbal_wash'] / 100.0;
    if LAcObj.Find('harmonic_purity') <> nil then AAcousticProfile.HarmonicPurity01 := LAcObj.Integers['harmonic_purity'] / 100.0;
    if LAcObj.Find('attack_softness') <> nil then AAcousticProfile.AttackSoftness01 := LAcObj.Integers['attack_softness'] / 100.0;
    if LAcObj.Find('drum_presence') <> nil then AAcousticProfile.DrumPresence01 := LAcObj.Integers['drum_presence'] / 100.0;
    if LAcObj.Find('dynamic_range') <> nil then AAcousticProfile.DynamicRange01 := LAcObj.Integers['dynamic_range'] / 100.0;
    if LAcObj.Find('swing_ratio') <> nil then AAcousticProfile.SwingRatio01 := LAcObj.Integers['swing_ratio'] / 100.0;
    if LAcObj.Find('key_down_bloom') <> nil then AAcousticProfile.KeyDownBloom01 := LAcObj.Integers['key_down_bloom'] / 100.0;
    if LAcObj.Find('echo_strength') <> nil then AAcousticProfile.EchoStrength01 := LAcObj.Integers['echo_strength'] / 100.0;
    if LAcObj.Find('modulation_depth') <> nil then AAcousticProfile.ModulationDepth01 := LAcObj.Integers['modulation_depth'] / 100.0;
    if LAcObj.Find('mid_stereo_width') <> nil then AAcousticProfile.MidStereoWidth01 := LAcObj.Integers['mid_stereo_width'] / 100.0;
    if LAcObj.Find('mid_space_tail') <> nil then AAcousticProfile.MidSpaceTail01 := LAcObj.Integers['mid_space_tail'] / 100.0;
    if LAcObj.Find('sub_beat_drive') <> nil then
    begin
      AAcousticProfile.SubBeatDrive01 := LAcObj.Integers['sub_beat_drive'] / 100.0;
      if AAcousticProfile.SubBeatDrive01 >= 0.45 then AAcousticProfile.PulseSubdivision := 4
      else if AAcousticProfile.SubBeatDrive01 >= 0.22 then AAcousticProfile.PulseSubdivision := 2
      else AAcousticProfile.PulseSubdivision := 1;
    end;
    if LAcObj.Find('bass_pulse') <> nil then AAcousticProfile.BassPulse01 := LAcObj.Integers['bass_pulse'] / 100.0;
    LExplicitFamily := (LAcObj.Find('timbre_family') <> nil) and
      TryParseAcousticTimbreFamily(LAcObj.Strings['timbre_family'], LOverFamily);
    if LExplicitFamily then
      AAcousticProfile.TimbreFamily := LOverFamily
    else
      AAcousticProfile.TimbreFamily := ClassifyAcousticTimbreFamily(AAcousticProfile);
    ValidateAcousticProfile(AAcousticProfile);
    if LAcObj.Count > 0 then
    begin
      AHasOverridesOrPins := True;
      AHasAcousticOverrides := True;
    end;
  end;
  if (AMgObj.Find('production_pins') <> nil) and
    (AMgObj.Find('production_pins').JSONType = jtArray) then
  begin
    LPinArr := AMgObj.Arrays['production_pins'];
    SetLength(AProdPins, LPinArr.Count);
    for LPinIdx := 0 to LPinArr.Count - 1 do
    begin
      LPinRow := LPinArr.Objects[LPinIdx];
      AProdPins[LPinIdx].BarIndex := LPinRow.Get('bar', 0);
      AProdPins[LPinIdx].ArcToken := LPinRow.Get('arc', '');
      AProdPins[LPinIdx].TextureToken := LPinRow.Get('texture', '');
      AProdPins[LPinIdx].FeelToken := LPinRow.Get('feel', '');
      LFxRaw := Trim(LPinRow.Get('fx', ''));
      if LFxRaw <> '' then
      begin
        if not TryParseProductionFxSpaceToken(LFxRaw, LFxKind) then
          raise EAudio.Create('Unsupported production pin fx token: ' + LFxRaw);
        AProdPins[LPinIdx].FxToken := ProductionFxSpaceToken(LFxKind);
      end
      else
        AProdPins[LPinIdx].FxToken := '';

      LDrumRaw := Trim(LPinRow.Get('drum_phrase', ''));
      if LDrumRaw <> '' then
      begin
        if not TryParseProductionDrumPhraseToken(LDrumRaw, LDrumKind) then
          raise EAudio.Create('Unsupported production pin drum_phrase token: ' + LDrumRaw);
        AProdPins[LPinIdx].DrumPhraseToken := ProductionDrumPhraseToken(LDrumKind);
      end
      else
        AProdPins[LPinIdx].DrumPhraseToken := '';

      LGrooveRaw := Trim(LPinRow.Get('groove_pattern', ''));
      if LGrooveRaw <> '' then
      begin
        if not TryParseProductionGroovePatternToken(LGrooveRaw, LGrooveKind) then
          raise EAudio.Create('Unsupported production pin groove_pattern token: ' + LGrooveRaw);
        AProdPins[LPinIdx].GroovePatternToken := ProductionGroovePatternToken(LGrooveKind);
      end
      else
        AProdPins[LPinIdx].GroovePatternToken := '';

      LVoicRaw := Trim(LPinRow.Get('voicing_role', LPinRow.Get('voicing', '')));
      if LVoicRaw <> '' then
      begin
        if not TryParseProductionVoicingToken(LVoicRaw, LVoicKind) then
          raise EAudio.Create('Unsupported production pin voicing_role token: ' + LVoicRaw);
        AProdPins[LPinIdx].VoicingToken := ProductionVoicingToken(LVoicKind);
      end
      else
        AProdPins[LPinIdx].VoicingToken := '';

      AProdPins[LPinIdx].BassInstId := Trim(LPinRow.Get('orch_bass', ''));
      AProdPins[LPinIdx].HarmInstId := Trim(LPinRow.Get('orch_harmony', ''));
      AProdPins[LPinIdx].LeadInstId := Trim(LPinRow.Get('orch_lead', ''));
      LPercRaw := Trim(LPinRow.Get('orch_perc', ''));
      if LPercRaw <> '' then
      begin
        if not TryParseOrchestrationPercToken(LPercRaw, LPinKit, LPinAux) then
          raise EAudio.Create('Unsupported production pin orch_perc token: ' + LPercRaw);
        AProdPins[LPinIdx].PercToken := OrchestrationPercToken(LPinKit, LPinAux);
      end
      else
        AProdPins[LPinIdx].PercToken := '';
    end;
    if LPinArr.Count > 0 then
      AHasOverridesOrPins := True;
  end;
  if (AMgObj.Find('orchestration_mode') <> nil) and
     (LowerCase(Trim(AMgObj.Get('orchestration_mode', ''))) <> '') and
     (LowerCase(Trim(AMgObj.Get('orchestration_mode', ''))) <> 'auto') then
    AHasOverridesOrPins := True;
  if (AMgObj.Find('aux_percussion') <> nil) and
     (LowerCase(Trim(AMgObj.Get('aux_percussion', ''))) <> '') and
     (LowerCase(Trim(AMgObj.Get('aux_percussion', ''))) <> 'auto') then
    AHasOverridesOrPins := True;
  if (AMgObj.Find('phrase_pins') <> nil) and
    (AMgObj.Find('phrase_pins').JSONType = jtArray) then
  begin
    LPinArr := AMgObj.Arrays['phrase_pins'];
    SetLength(APhrasePins, LPinArr.Count);
    for LPinIdx := 0 to LPinArr.Count - 1 do
    begin
      LPinRow := LPinArr.Objects[LPinIdx];
      APhrasePins[LPinIdx].PhraseIndex := LPinRow.Get('phrase', 0);
      APhrasePins[LPinIdx].RoleToken := LPinRow.Get('role', '');
      APhrasePins[LPinIdx].DensityToken := LPinRow.Get('density', '');
    end;
    if LPinArr.Count > 0 then
      AHasOverridesOrPins := True;
  end;
end;

function BuildStudioOrchestrationConfig(const AOrchMode, AAuxPerc: String;
  const AAutoEligible: Boolean;
  const ALearnedStyle: TLearnedStyleGraph;
  const AAcousticProfile: TAcousticProfile;
  const ABassId, AHarmId, ALeadId: String;
  const ADefaultKit: TPercussionCharacter;
  const AForceKit: Boolean = False): TProductionOrchestrationConfig;
var
  LMode, LAuxStr: String;
  LAux: TOrchestrationAuxKind;
  LAuxProbs: array[0..OrchestrationAuxCount - 1] of Double;
  LBestAux: TOrchestrationAuxKind;
  LBestW: Double;
  LProfs: array[0..0] of TAcousticProfile;
  LProds: array[0..0] of TLearnedProductionCorpus;
  LWeights: array[0..0] of Double;
  LSrcs: array[0..0] of Integer;
  I: Integer;
begin
  Result := DefaultProductionOrchestrationConfig;
  Result.Enabled := True;
  LMode := LowerCase(Trim(AOrchMode));
  if LMode = 'dynamic' then
    Result.DynamicMode := True
  else if LMode = 'lock_trio' then
    Result.DynamicMode := False
  else
    Result.DynamicMode := AAutoEligible;

  Result.DefaultBassId := ABassId;
  Result.DefaultHarmId := AHarmId;
  Result.DefaultLeadId := ALeadId;
  Result.DefaultKit := ADefaultKit;
  Result.ForceKit := AForceKit;

  if ALearnedStyle.OrchestrationCorpus.Valid and
     (Length(ALearnedStyle.OrchestrationCorpus.Voices) > 0) then
    Result.Corpus := CopyLearnedOrchestrationCorpus(ALearnedStyle.OrchestrationCorpus)
  else if AAcousticProfile.Valid and AAcousticProfile.HasBandTimbres then
  begin
    LProfs[0] := AAcousticProfile;
    LProds[0] := ALearnedStyle.ProductionCorpus;
    LWeights[0] := 1.0;
    LSrcs[0] := 0;
    Result.Corpus := LearnOrchestrationCorpusFromWindows(LProfs, LProds, LWeights, LSrcs,
      ALearnedStyle.DonorLabel);
  end
  else
    Result.Corpus := MakeAuthoredOrchestrationCorpus(ABassId, AHarmId, ALeadId,
      ADefaultKit, oakNone, 'Authored trio fallback');

  LAuxStr := LowerCase(Trim(AAuxPerc));
  if (LAuxStr <> '') and (LAuxStr <> 'auto') and TryParseOrchestrationAux(LAuxStr, LAux) then
  begin
    Result.DefaultAux := LAux;
    Result.ForceAux := True;
  end
  else
  begin
    Result.ForceAux := False;
    LBestAux := oakNone;
    LBestW := 0.24;
    if Result.Corpus.Valid then
    begin
      for I := 1 to OrchestrationAuxCount - 1 do
        if Result.Corpus.AuxWeights[I] > LBestW then
        begin
          LBestW := Result.Corpus.AuxWeights[I];
          LBestAux := TOrchestrationAuxKind(I);
        end;
    end
    else if AAcousticProfile.Valid then
    begin
      ScoreAuxPercussionFromProfile(AAcousticProfile, LAuxProbs);
      for I := 1 to OrchestrationAuxCount - 1 do
        if LAuxProbs[I] > LBestW then
        begin
          LBestW := LAuxProbs[I];
          LBestAux := TOrchestrationAuxKind(I);
        end;
    end;
    Result.DefaultAux := LBestAux;
  end;
end;

{ A direct oscillator performance replays the original decisions and dry
  kit. A physical kit or a post-solve pitch edit needs a different performer.
  Use the same defaults when learning and reopening the saved recipe. }
function DirectOscillators(const ASettings, ARequest: TJSONObject;
  const AProduction: Boolean): Boolean;
var
  LNames: TJSONArray;
begin
  Result := False;
  if AProduction or (ASettings.Find('multi_graph') <> nil) or
     (ARequest.Find('multi_graph') <> nil) or (ASettings.Find('instruments') = nil) then Exit;
  LNames := ASettings.Arrays['instruments'];
  Result := (LNames.Count = 3) and StudioRawOscillator(LNames.Strings[0]) and
    StudioRawOscillator(LNames.Strings[1]) and StudioRawOscillator(LNames.Strings[2]);
end;

procedure LoadSavedStyleLearnedGraph(const ACatalogRoot: String;
  const AStyleObj: TJSONObject; out AEnableProd: Boolean;
  out AGraph: TLearnedStyleGraph);
var
  LSourceJobId, LDonorLbl: String;
  LJob, LRes: TJSONObject;
  LHasExplicitProdFlag: Boolean;
begin
  AEnableProd := False;
  AGraph := DefaultLearnedStyleGraph;
  if AStyleObj = nil then Exit;

  LHasExplicitProdFlag := (AStyleObj.Find('production_enabled') <> nil) and
    (AStyleObj.Find('production_enabled').JSONType = jtBoolean);
  if LHasExplicitProdFlag then
    AEnableProd := AStyleObj.Booleans['production_enabled'];

  if (AStyleObj.Find('learned_style') <> nil) and
    (AStyleObj.Find('learned_style').JSONType = jtObject) then
    AGraph := DecodeLearnedStyleGraph(AStyleObj.Find('learned_style'));

  { Pre-v22 saved styles omit production_enabled and learned_style in their style JSON.
    Recover them read-only from the originating completed source_job_id without mutating
    existing saved style files on disk. }
  if (not LHasExplicitProdFlag) or (AEnableProd and not AGraph.Valid) then
  begin
    LSourceJobId := Trim(AStyleObj.Get('source_job_id', ''));
    if LSourceJobId <> '' then
    begin
      LJob := nil;
      try
        LJob := ReadStudioJob(ACatalogRoot, LSourceJobId);
        if (LJob <> nil) and (LJob.Get('status', '') = 'completed') and
          (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
        begin
          LRes := LJob.Objects['results'];
          if (not LHasExplicitProdFlag) and
            (LRes.Find('production_graph') <> nil) and
            (LRes.Find('production_graph').JSONType = jtObject) and
            LRes.Objects['production_graph'].Get('enabled', False) then
            AEnableProd := True;
          if not AGraph.Valid then
          begin
            try
              AGraph := LoadJobLearnedStyleGraph(ACatalogRoot, LSourceJobId, LDonorLbl);
            except
              { Non-fatal when source job had no universal corpus (e.g. dry-oscillator tests) }
            end;
          end;
        end;
      except
        { Non-fatal if source job is absent or unreadable }
      end;
      LJob.Free;
    end;
  end;
end;

function UpgradeLegacyStyleToStudioRate(var AStyle: TSemanticStyle;
  const AProfile: TAcousticProfile; const AStyleHint: String;
  const AProgress: TWorkProgressCallback): Boolean;
var
  LDef: TSemanticStyleDefinition;
  LRecipe: TSemanticInstrumentalRecipe;
  LLegacyRate, I: Integer;
  LUpgraded: TSemanticStyle;
  LMinTail: Int64;
  LDesign: TJSONObject;
  LPropI0, LPropI1, LPropI2, LPropReason: String;
  LPropLv: array[0..5] of Integer;
  LReleaseSec, LMaxReleaseSec: Double;
  Z: Integer;
begin
  Result := False;
  if AStyle = nil then Exit;
  LDef := AStyle.CopyDefinition(AProgress);
  if (not LDef.Instrumental.Enabled) or
     (LDef.Instrumental.SampleRate = StudioInstrumentalRate) or
     (not IsSupportedStudioInstrumentalRate(LDef.Instrumental.SampleRate)) then
    Exit;
  LLegacyRate := LDef.Instrumental.SampleRate;
  LRecipe := LDef.Instrumental;
  LRecipe.SampleRate := StudioInstrumentalRate;
  LRecipe.Options.MusicFrames := ScaleStudioFrames(LRecipe.Options.MusicFrames,
    LLegacyRate, StudioInstrumentalRate);
  LRecipe.Options.TailFrames := ScaleStudioFrames(LRecipe.Options.TailFrames,
    LLegacyRate, StudioInstrumentalRate);
  { When upgrading a legacy 24 kHz saved style to the 48 kHz studio engine,
    refresh built-in instrument recipes, adaptive FX rack, calibrated part levels
    and adaptive percussion so existing saved styles immediately benefit from
    48 kHz stereo staging and open cutoffs. Dry oscillator styles (returns nil)
    and fresh 48 kHz saved styles remain verbatim. }
  if Length(LRecipe.Instruments) = 3 then
  begin
    LDesign := StudioAdaptiveSoundDesign(AStyleHint, AProfile,
      LRecipe.Options.TempoMicroseconds,
      String(LRecipe.Instruments[0].Id),
      String(LRecipe.Instruments[1].Id),
      String(LRecipe.Instruments[2].Id),
      StudioInstrumentalRate);
    if LDesign <> nil then
    begin
      try
        for I := 0 to 2 do
          LRecipe.Instruments[I] := DecodeStudioInstrumentRecipe(
            LDesign.Arrays['instruments'].Objects[I]);
        LRecipe.Mix := DecodeStudioMixRecipe(LDesign.Objects['mix'], StudioInstrumentalRate);
        StudioProposeInstrumentsFromAcoustics(AProfile, AStyleHint,
          LPropI0, LPropI1, LPropI2,
          LPropLv[0], LPropLv[1], LPropLv[2], LPropLv[3], LPropLv[4], LPropLv[5],
          LPropReason);
        for I := 0 to 5 do
        begin
          if (I < Length(LDef.Instrumental.Mix.Parts)) and
             (LDef.Instrumental.Mix.Parts[I].Gain <= 0.001) then
            LRecipe.Mix.Parts[I].Gain := 0.0
          else
            LRecipe.Mix.Parts[I].Gain := LRecipe.Mix.Parts[I].Gain * (LPropLv[I] / 100.0);
        end;
        if (Length(LRecipe.Percussion) = 3) and AProfile.Valid then
          ApplyAdaptivePercussionProfile(LRecipe.Percussion, AProfile,
            StudioInstrumentalRate,
            String(LRecipe.Instruments[1].Id),
            String(LRecipe.Instruments[2].Id));
        LMaxReleaseSec := LRecipe.Mix.TailSeconds;
        for I := 0 to 2 do
          for Z := 0 to High(LRecipe.Instruments[I].Zones) do
          begin
            LReleaseSec := LRecipe.Instruments[I].Zones[Z].Voice.Envelope.ReleaseSeconds;
            if LReleaseSec > LMaxReleaseSec then
              LMaxReleaseSec := LReleaseSec;
          end;
        LMinTail := SampleFramesFromSeconds(LMaxReleaseSec, StudioInstrumentalRate, frCeiling);
        if LRecipe.Options.TailFrames < LMinTail then
          LRecipe.Options.TailFrames := LMinTail;
      finally
        LDesign.Free;
      end;
    end;
  end;
  LMinTail := SampleFramesFromSeconds(LRecipe.Mix.TailSeconds,
    StudioInstrumentalRate, frCeiling);
  if LRecipe.Options.TailFrames < LMinTail then
    LRecipe.Options.TailFrames := LMinTail;
  ValidateStemMixRecipe(LRecipe.Mix, StudioInstrumentalRate);
  LRecipe.Origin := LRecipe.Origin + '; upgraded to ' +
    IntToStr(StudioInstrumentalRate) + ' Hz Studio clock';
  LUpgraded := TSemanticStyle.CreateInstrumentalVariant(AStyle, LRecipe,
    nil, nil, AProgress);
  AStyle.Free;
  AStyle := LUpgraded;
  Result := True;
end;

function EncodeSemanticAncestryJSON(const AReport: TSemanticAncestryReport): TJSONObject;
var
  LNodes: TJSONArray;
  I: Integer;
  LHasBlendNode: Boolean;
begin
  Result := TJSONObject.Create;
  try
    LHasBlendNode := False;
    Result.Add('format', 'pythian.studio.style.ancestry.v1');
    Result.Add('identity', AReport.Identity);
    Result.Add('depth', AReport.Depth);
    Result.Add('archive_node_count', AReport.ArchiveNodeCount);
    Result.Add('unique_source_count', AReport.UniqueSourceCount);
    Result.Add('duplicate_source_count', AReport.DuplicateSourceCount);
    Result.Add('run_count', AReport.RunCount);
    Result.Add('provider_count', AReport.ProviderCount);
    Result.Add('archive_payload_bytes', AReport.ArchivePayloadBytes);
    LNodes := TJSONArray.Create;
    for I := 0 to High(AReport.Nodes) do
    begin
      if (AReport.Nodes[I].Kind >= 2) or
         (Pos('blend', LowerCase(AReport.Nodes[I].KindName)) > 0) then
        LHasBlendNode := True;
      LNodes.Add(TJSONObject.Create([
        'identity', AReport.Nodes[I].Identity,
        'kind', AReport.Nodes[I].Kind,
        'kind_name', AReport.Nodes[I].KindName,
        'parent_left', AReport.Nodes[I].ParentLeft,
        'parent_right', AReport.Nodes[I].ParentRight]));
    end;
    Result.Add('is_blend_child', LHasBlendNode);
    Result.Add('nodes', LNodes);
  except
    Result.Free;
    raise;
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
  LBlendPlan: TMusicBlendPlan;
  LBlendAnalysis: TInstrumentalBlendAnalysis;
  LAncestryReport: TSemanticAncestryReport;
  LArchive: TAudioBytes;
  LDefinition: TSemanticStyleDefinition;
  LMaterial: TStudioStreamMaterial;
  LRoles: TInstrumentalRoles;
  LDrums: TPercussionDefinitions;
  LSettings, LDesign, LSource, LStyleBlendReceipt, LConflictObj, LParentStyleObj, LRelClone: TJSONObject;
  LRecipes, LMergedKeptRels, LParentKeptRels: TJSONArray;
  LLearnedStyle, LLeftGraph, LRightGraph: TLearnedStyleGraph;
  LProdPins: TProductionBarPins;
  LPhrasePins: TPhrasePins;
  LEnableProd, LLeftProd, LRightProd, LApplyTimbre, LHasMultiGraph, LHasMgPins, LHasAcousticOverrides, LAutoOrchEligible, LHasBlendAnalysis, LIsDupRel: Boolean;
  LPercKit, LOrchMode, LAuxPerc, LParentId: String;
  LLeftW, LRightW: Double;
  I, J, K, LArchIdx: Integer;
  LArchSeed: Cardinal;
  LArchLabel: String;

  function SameBlendKeptRel(const A, B: TJSONObject): Boolean;
  begin
    Result := (LowerCase(Trim(A.Get('kind', ''))) = LowerCase(Trim(B.Get('kind', '')))) and
      (Trim(A.Get('relation_id', '')) = Trim(B.Get('relation_id', ''))) and
      (LowerCase(Trim(A.Get('role', ''))) = LowerCase(Trim(B.Get('role', '')))) and
      (LowerCase(Trim(A.Get('origin', 'kept_discovery'))) = LowerCase(Trim(B.Get('origin', 'kept_discovery')))) and
      (A.Get('phrase_index', -1) = B.Get('phrase_index', -1)) and
      (A.Get('start_bar', -1) = B.Get('start_bar', -1)) and
      (A.Get('end_bar', -1) = B.Get('end_bar', -1));
  end;
begin
  LStyle := nil;
  LLeftStyle := nil;
  LRightStyle := nil;
  LBlendWork := nil;
  LSettings := nil;
  LStyleBlendReceipt := nil;
  LConflictObj := nil;
  LBlendAnalysis := Default(TInstrumentalBlendAnalysis);
  LHasBlendAnalysis := False;
  LLearnedStyle := DefaultLearnedStyleGraph;
  LProdPins := nil;
  LPhrasePins := nil;
  LEnableProd := False;
  LHasMultiGraph := False;
  LHasMgPins := False;
  LHasAcousticOverrides := False;
  LSource := TJSONObject(ARequest.Objects['style_source'].Clone);
  try
    if Assigned(ACheck) then ACheck;
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    if ARequest.Find('style_blend') = nil then
    begin
      LStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Strings['sha256'], AProgress), nil, nil, AProgress);
      LoadSavedStyleLearnedGraph(ACatalogRoot, LSource, LEnableProd, LLearnedStyle);
      LBlendWork := TStyleBlendWork.Create;
      LBlendWork.Check := ACheck;
      LBlendWork.Callback := AProgress;
      if UpgradeLegacyStyleToStudioRate(LStyle, LLearnedStyle.Profile,
           LSource.Get('name', ''), LBlendWork.Observe) then
      begin
        LArchive := LStyle.Encode(LBlendWork.Observe);
        RetainStudioStyleBytes(ACatalogRoot, LStyle.Identity, LArchive, LBlendWork.Observe);
        LSource.Strings['sha256'] := LStyle.Identity;
        LSource.Int64s['bytes'] := Length(LArchive);
        LSource.Integers['sample_rate'] := StudioInstrumentalRate;
        LArchive := nil;
      end;
    end
    else
    begin
      LBlendWork := TStyleBlendWork.Create;
      LBlendWork.Check := ACheck;
      LBlendWork.Callback := AProgress;
      LoadSavedStyleLearnedGraph(ACatalogRoot, LSource.Arrays['parents'].Objects[0],
        LLeftProd, LLeftGraph);
      LoadSavedStyleLearnedGraph(ACatalogRoot, LSource.Arrays['parents'].Objects[1],
        LRightProd, LRightGraph);
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 0, 2);
      LLeftStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Arrays['parents'].Objects[0].Strings['sha256'], LBlendWork.Observe),
        nil, nil, LBlendWork.Observe);
      UpgradeLegacyStyleToStudioRate(LLeftStyle, LLeftGraph.Profile,
        LSource.Arrays['parents'].Objects[0].Get('name', ''), LBlendWork.Observe);
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 1, 2);
      LRightStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
        LSource.Arrays['parents'].Objects[1].Strings['sha256'], LBlendWork.Observe),
        nil, nil, LBlendWork.Observe);
      UpgradeLegacyStyleToStudioRate(LRightStyle, LRightGraph.Profile,
        LSource.Arrays['parents'].Objects[1].Get('name', ''), LBlendWork.Observe);
      ReportWork(LBlendWork.Observe, 'studio_style_open', wuItems, 2, 2);
      ReportWork(LBlendWork.Observe, 'studio_style_blend', wuItems, 0, 1);
      LBlendPlan := DecodeStudioBlend(ARequest.Find('style_blend'));
      LBlendAnalysis := AnalyzeInstrumentalStyleBlend(LLeftStyle, LRightStyle,
        LBlendPlan, LBlendWork.Observe);
      LHasBlendAnalysis := True;
      if LBlendAnalysis.HasHardConflict then
      begin
        LConflictObj := EncodeMusicBlendAnalysisJSON(LBlendAnalysis.Provenance,
          LBlendAnalysis.Conflicts, LBlendAnalysis.TotalWidenedTokens);
        try
          WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) + 'blend-conflict.json',
            LConflictObj);
        except
          { Keep primary conflict error even if artifact file already exists }
        end;
        FreeAndNil(LConflictObj);
      end;
      LStyle := BlendInstrumentalStyles(LLeftStyle, LRightStyle,
        LBlendPlan, 'Studio blend', LBlendWork.Observe);
      LArchive := LStyle.Encode(LBlendWork.Observe);
      RetainStudioStyleBytes(ACatalogRoot, LStyle.Identity, LArchive, LBlendWork.Observe);
      LSource.Strings['sha256'] := LStyle.Identity;
      LSource.Int64s['bytes'] := Length(LArchive);
      LSource.Integers['sample_rate'] := StudioInstrumentalRate;
      LArchive := nil;
      FreeAndNil(LLeftStyle);
      FreeAndNil(LRightStyle);
      LLeftW := 0.0;
      LRightW := 0.0;
      for I := 0 to High(LBlendPlan.Providers) do
      begin
        LLeftW := LLeftW + LBlendPlan.Providers[I].LeftWeight;
        LRightW := LRightW + LBlendPlan.Providers[I].RightWeight;
      end;
      LEnableProd := (LLeftProd and (LLeftW > 0)) or (LRightProd and (LRightW > 0));
      LApplyTimbre := LLeftGraph.Profile.Valid or LRightGraph.Profile.Valid;
      if LLeftGraph.Valid and LRightGraph.Valid and (LLeftW > 0) and (LRightW > 0) then
      begin
        if LBlendPlan.HasDimensions then
          LLearnedStyle := BlendStoredStyleGraphsDimensional(LLeftGraph, LRightGraph,
            LBlendPlan, LApplyTimbre)
        else
          LLearnedStyle := BlendStoredStyleGraphs([LLeftGraph, LRightGraph], [LLeftW, LRightW], LApplyTimbre);
      end
      else if LLeftGraph.Valid and (LLeftW > 0) then
        LLearnedStyle := LLeftGraph
      else if LRightGraph.Valid and (LRightW > 0) then
        LLearnedStyle := LRightGraph;
      { Phase B3: merge & deduplicate kept_relationships from contributing parent
        styles onto LSource so reblended takes preserve kept_discovery vs
        authored_guidance origins without double-counting shared ancestors. }
      LMergedKeptRels := TJSONArray.Create;
      try
        for I := 0 to LSource.Arrays['parents'].Count - 1 do
        begin
          if ((I = 0) and (LLeftW <= 0.0)) or ((I = 1) and (LRightW <= 0.0)) then
            Continue;
          LParentStyleObj := nil;
          LParentKeptRels := nil;
          try
            if (LSource.Arrays['parents'][I].JSONType = jtObject) and
               (LSource.Arrays['parents'].Objects[I].Find('kept_relationships') <> nil) and
               (LSource.Arrays['parents'].Objects[I].Find('kept_relationships').JSONType = jtArray) then
              LParentKeptRels := LSource.Arrays['parents'].Objects[I].Arrays['kept_relationships']
            else if LSource.Arrays['parents'][I].JSONType = jtObject then
            begin
              LParentId := Trim(LSource.Arrays['parents'].Objects[I].Get('id', ''));
              if LParentId <> '' then
              begin
                LParentStyleObj := ReadStudioNamedStyle(ACatalogRoot, LParentId);
                if (LParentStyleObj <> nil) and
                   (LParentStyleObj.Find('kept_relationships') <> nil) and
                   (LParentStyleObj.Find('kept_relationships').JSONType = jtArray) then
                  LParentKeptRels := LParentStyleObj.Arrays['kept_relationships'];
              end;
            end;
            if LParentKeptRels <> nil then
              for J := 0 to LParentKeptRels.Count - 1 do
                if LParentKeptRels[J].JSONType = jtObject then
                begin
                  LRelClone := TJSONObject(LParentKeptRels.Objects[J].Clone);
                  LIsDupRel := False;
                  for K := 0 to LMergedKeptRels.Count - 1 do
                    if SameBlendKeptRel(LMergedKeptRels.Objects[K], LRelClone) then
                    begin
                      LIsDupRel := True;
                      Break;
                    end;
                  if LIsDupRel or (LMergedKeptRels.Count >= 32) then
                    LRelClone.Free
                  else
                    LMergedKeptRels.Add(LRelClone);
                end;
          except
            { Ignore unreadable optional parent metadata during blend }
          end;
          FreeAndNil(LParentStyleObj);
        end;
        if LMergedKeptRels.Count > 0 then
        begin
          if LSource.Find('kept_relationships') <> nil then
            LSource.Delete('kept_relationships');
          LSource.Add('kept_relationships', LMergedKeptRels);
          LMergedKeptRels := nil;
        end;
      finally
        LMergedKeptRels.Free;
      end;
      ReportWork(LBlendWork.Observe, 'studio_style_blend', wuItems, 1, 1);
    end;
    { Avoid duplicating bulky corpus arrays inside style_source receipts; active
      universal learner state is emitted cleanly once at top-level learned_style. }
    if LSource.Find('learned_style') <> nil then
      LSource.Delete('learned_style');
    if (LSource.Find('parents') <> nil) and (LSource.Find('parents').JSONType = jtArray) then
      for I := 0 to LSource.Arrays['parents'].Count - 1 do
        if (LSource.Arrays['parents'][I].JSONType = jtObject) and
          (LSource.Arrays['parents'].Objects[I].Find('learned_style') <> nil) then
          LSource.Arrays['parents'].Objects[I].Delete('learned_style');

    if (ARequest.Find('multi_graph') <> nil) and
      (ARequest.Find('multi_graph').JSONType = jtObject) then
    begin
      ApplyMultiGraphStyleBlend(ACatalogRoot, ARequest.Get('project_id', ''),
        ARequest.Objects['multi_graph'], LLearnedStyle, LLearnedStyle.Profile, LStyleBlendReceipt);
      if LStyleBlendReceipt <> nil then
        LHasMultiGraph := True;
      DecodeMultiGraphOverridesAndPins(ARequest.Objects['multi_graph'],
        LLearnedStyle.Profile, LProdPins, LPhrasePins, LHasMgPins, LHasAcousticOverrides);
      LHasMultiGraph := LHasMultiGraph or LHasMgPins;
    end;

    LDefinition := LStyle.CopyDefinition(AProgress);
    if not LDefinition.Instrumental.Enabled or
      (LDefinition.Instrumental.SampleRate <> StudioInstrumentalRate) or
      (Length(LDefinition.Instrumental.Instruments) <> 3) or
      (Length(LDefinition.Instrumental.Percussion) <> 3) then
      raise EAudio.Create('This saved style needs the Studio three-voice/three-drum layout at 48 kHz (or legacy 24 kHz)');
    LSource.Int64s['tail_frames'] := LDefinition.Instrumental.Options.TailFrames;
    LSource.Integers['provider_count'] := Length(LDefinition.Providers);
    LSource.Integers['source_count'] := Length(LDefinition.Sources);
    LSource.Integers['contribution_count'] := Length(LDefinition.Runs);
    LSource.Strings['corpus_revision'] := LDefinition.Corpus.RevisionIdentity;
    LSettings := TJSONObject(LSource.Objects['settings'].Clone);
    if LStyle.BlendTempoMode <> mbtBase then
      LSettings.Integers['tempo_bpm'] := Round(60000000.0 /
        LDefinition.Instrumental.Options.TempoMicroseconds);
    if ARequest.Find('style_blend') <> nil then
    begin
      { Flat settings from the base are not the combined provider policy. Actual
        selected rules remain in the semantic archive and the explicit plan. }
      LSettings.Delete('controls');
      LSettings.Delete('form');
      { The catalog fallback for a custom instrument must follow the selected
        sound parent, even when the base timing comes from the other side. }
      LSettings.Delete('instruments');
      LRecipes := TJSONArray.Create;
      LSettings.Add('instruments', LRecipes);
      for I := 0 to High(LDefinition.Instrumental.Instruments) do
        LRecipes.Add(LSource.Arrays['parents'].Objects[LBlendPlan.Parts[I].InstrumentParent]
          .Objects['settings'].Arrays['instruments'].Strings[I]);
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
    LMaterial.PerformanceExpressionVersion := DefaultInstrumentExpressionVersion;
    LMaterial.Style := LStyle;
    LMaterial.SavedStyle := LSource;
    LMaterial.StyleOptions := LDefinition.Instrumental.Options;
    LMaterial.Config := SemanticStyleVoiceLayout(LDefinition);
    LMaterial.ContextBinding := LDefinition.Instrumental.Options.ContextBinding;
    LMaterial.Form := LDefinition.Instrumental.Form;
    LMaterial.TempoMicroseconds := LDefinition.Instrumental.Options.TempoMicroseconds;
    LMaterial.Origin := 'Saved style: ' + LSource.Strings['name'] + '; ' + LDefinition.Instrumental.Origin;
    LMaterial.SoundRecipes := LDefinition.Instrumental.Instruments;
    { Layer 0 Song Archetype collapse (v56 Stage B): when generating from a multi-song
      style with learned archetypes, deterministically select ONE coherent Song Archetype
      so tempo, groove, chord extensions, motifs, and timbre stay cohesive! }
    if (LEnableProd or LHasMultiGraph) and (Length(LLearnedStyle.Archetypes) > 0) then
    begin
      LArchSeed := Cardinal(Max(1, ARequest.Get('seed', LSettings.Get('seed', 1))));
      LArchIdx := -1;
      if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) then
        LArchIdx := ARequest.Objects['multi_graph'].Get('archetype_index', -1);
      LLearnedStyle := SelectSongArchetypeForSeed(LLearnedStyle, LArchSeed, LArchIdx);
      if (LStyle.BlendTempoMode = mbtBase) and
         (LLearnedStyle.SelectedArchetypeTempoUs >= 250000) and
         (LLearnedStyle.SelectedArchetypeTempoUs <= 1500000) then
      begin
        LMaterial.TempoMicroseconds := LLearnedStyle.SelectedArchetypeTempoUs;
        LSettings.Integers['tempo_bpm'] := Max(40, Min(240, Round(60000000.0 / LMaterial.TempoMicroseconds)));
      end;
      LArchLabel := '';
      for I := 0 to High(LLearnedStyle.Archetypes) do
        if LLearnedStyle.Archetypes[I].ArchetypeId = LLearnedStyle.SelectedArchetypeId then
        begin
          LArchLabel := LLearnedStyle.Archetypes[I].LabelText;
          Break;
        end;
      LMaterial.SelectedArchetypeId := LLearnedStyle.SelectedArchetypeId;
      LMaterial.SelectedArchetypeLabel := LArchLabel;
      LMaterial.SelectedArchetypeTempoUs := LLearnedStyle.SelectedArchetypeTempoUs;
      SetLength(LMaterial.Archetypes, Length(LLearnedStyle.Archetypes));
      for I := 0 to High(LLearnedStyle.Archetypes) do
        LMaterial.Archetypes[I] := CopyLearnedSongArchetype(LLearnedStyle.Archetypes[I]);
    end;
    if LEnableProd or LHasMultiGraph then
    begin
      LMaterial.EnableProductionGraph := True;
      LMaterial.AcousticProfile := LLearnedStyle.Profile;
      LMaterial.LearnedProduction := CopyLearnedProductionCorpus(LLearnedStyle.ProductionCorpus);
      LMaterial.LearnedMotifs := CopyLearnedMotifBank(LLearnedStyle.MotifBank);
      LMaterial.VocalMode := LLearnedStyle.VocalMode;
      LMaterial.HasVocalTrack := LLearnedStyle.HasVocalTrack;
      LMaterial.VocalMonoFallback := LLearnedStyle.VocalMonoFallback;
      LMaterial.VocalPresence01 := LLearnedStyle.VocalPresence01;
      LMaterial.LearnedVocalMotifs := CopyLearnedMotifBank(LLearnedStyle.VocalMotifBank);
      LMaterial.ProductionPins := LProdPins;
      LMaterial.PhrasePins := LPhrasePins;
      LMaterial.StyleBlendReceipt := LStyleBlendReceipt;
    end;
    LMaterial.PhysicalStringsEnabled := not DirectOscillators(LSettings, ARequest,
      LMaterial.EnableProductionGraph);
    LMaterial.PhysicalQuality := pqtStudio;
    LMaterial.HarmonicClashGuard := LMaterial.PhysicalStringsEnabled;
    if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) then
    begin
      LMaterial.EvolutionSteps := Max(0, Min(10, ARequest.Objects['multi_graph'].Get('evolution_steps', 0)));
      if ARequest.Objects['multi_graph'].Find('expression_version') <> nil then
        LMaterial.PerformanceExpressionVersion := Max(0, Min(1, ARequest.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)));
      LMaterial.AdaptiveTimbreEnabled := ARequest.Objects['multi_graph'].Get('adaptive_timbre_enabled', False);
      LMaterial.AdaptiveTimbrePct := Max(0, Min(100, ARequest.Objects['multi_graph'].Get('adaptive_timbre_pct', 0)));
      LMaterial.PhysicalStringsEnabled := ARequest.Objects['multi_graph'].Get('physical_strings', True);
      LMaterial.PhysicalDrumsMode := StudioPhysicalDrumsMode(ARequest.Objects['multi_graph']);
      if ARequest.Objects['multi_graph'].Find('drum_rig') <> nil then
      begin
        LMaterial.HasCustomDrumRig := True;
        LMaterial.DrumRig := DecodePhysicalDrumRig(ARequest.Objects['multi_graph'].Find('drum_rig'));
      end;
      if LowerCase(Trim(ARequest.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'draft' then
        LMaterial.PhysicalQuality := pqtDraft
      else if LowerCase(Trim(ARequest.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'luthiery' then
        LMaterial.PhysicalQuality := pqtLuthiery
      else
        LMaterial.PhysicalQuality := pqtStudio;
      LMaterial.HarmonicClashGuard := ARequest.Objects['multi_graph'].Get('harmonic_clash_guard', True);
      LMaterial.DisableLearnedGroove := ARequest.Objects['multi_graph'].Get('disable_learned_groove', False);
      LMaterial.DisableLearnedEntries := ARequest.Objects['multi_graph'].Get('disable_learned_entries', False);
      LMaterial.MatchPhraseBacking := ARequest.Objects['multi_graph'].Get('match_phrase_backing', False);
      LMaterial.DisableLearnedMotifs := ARequest.Objects['multi_graph'].Get('disable_learned_motifs', False);
      LMaterial.DisableDynamicVoices := ARequest.Objects['multi_graph'].Get('disable_dynamic_voices', False);
      if ARequest.Objects['multi_graph'].Find('pin_tempo_bpm') <> nil then
      begin
        LSettings.Integers['tempo_bpm'] := Max(40, Min(240, Round(ARequest.Objects['multi_graph'].Get('pin_tempo_bpm', 100.0))));
        LMaterial.TempoMicroseconds := Round(60000000.0 / Max(40, LSettings.Integers['tempo_bpm']));
        LMaterial.PinFlatTempoMap := True;
      end;
      if (ARequest.Objects['multi_graph'].Find('enabled_parts') <> nil) and
         (ARequest.Objects['multi_graph'].Find('enabled_parts').JSONType = jtArray) and
         (ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 6) then
      begin
        for I := 0 to 5 do
          LMaterial.DisabledParts[I] := not ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[I];
        if (ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 7) and
           (not ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[6]) then
          LMaterial.VocalMuted := True;
      end;
      if ARequest.Objects['multi_graph'].Find('vocal_mode') <> nil then
      begin
        LMaterial.VocalMode := StringToVocalMode(ARequest.Objects['multi_graph'].Get('vocal_mode', 'include'));
        if LMaterial.VocalMode = vmSplit then LMaterial.HasVocalTrack := True
        else if LMaterial.VocalMode = vmRemove then LMaterial.HasVocalTrack := False;
      end;
      if ARequest.Objects['multi_graph'].Find('vocal_level_pct') <> nil then
        LMaterial.VocalLevelPct := Max(0, Min(150, ARequest.Objects['multi_graph'].Get('vocal_level_pct', 78)));
      if ARequest.Objects['multi_graph'].Find('vocal_muted') <> nil then
        LMaterial.VocalMuted := ARequest.Objects['multi_graph'].Get('vocal_muted', False);
      if ARequest.Objects['multi_graph'].Find('vocal_guide_instrument') <> nil then
        LMaterial.VocalGuideInstrument := Trim(ARequest.Objects['multi_graph'].Get('vocal_guide_instrument', 'vocal-guide-ooh'));
    end;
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
    LDrums := CopyPercussionDefinitions(LDefinition.Instrumental.Percussion);
    LPercKit := '';
    LOrchMode := '';
    LAuxPerc := '';
    if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) then
    begin
      LPercKit := Trim(ARequest.Objects['multi_graph'].Get('percussion_kit', ''));
      LOrchMode := Trim(ARequest.Objects['multi_graph'].Get('orchestration_mode', ''));
      LAuxPerc := Trim(ARequest.Objects['multi_graph'].Get('aux_percussion', ''));
    end;
    if LMaterial.DisableDynamicVoices then
      LOrchMode := 'lock_trio';
    if ((LPercKit <> '') and (LowerCase(LPercKit) <> 'auto')) or
       (LMaterial.EnableProductionGraph and LMaterial.AcousticProfile.Valid and
        (Length(LDrums) = 3) and
        ((LDrums[0].Settings.Character = pcStandard) or LHasAcousticOverrides)) then
      ApplyAdaptivePercussionProfile(LDrums, LMaterial.AcousticProfile,
        StudioInstrumentalRate,
        String(LDefinition.Instrumental.Instruments[1].Id),
        String(LDefinition.Instrumental.Instruments[2].Id),
        LPercKit);
    if LMaterial.EnableProductionGraph then
    begin
      LAutoOrchEligible := (ARequest.Find('style_blend') <> nil) or
        (LStyleBlendReceipt <> nil) or
        (LLearnedStyle.OrchestrationCorpus.Valid and (Length(LLearnedStyle.OrchestrationCorpus.Voices) > 3));
      LMaterial.OrchestrationConfig := BuildStudioOrchestrationConfig(
        LOrchMode, LAuxPerc, LAutoOrchEligible, LLearnedStyle, LMaterial.AcousticProfile,
        String(LDefinition.Instrumental.Instruments[0].Id),
        String(LDefinition.Instrumental.Instruments[1].Id),
        String(LDefinition.Instrumental.Instruments[2].Id),
        LDrums[0].Settings.Character,
        (LPercKit <> '') and (LowerCase(LPercKit) <> 'auto'));
    end;
    if Assigned(ACheck) then ACheck;
    Result := RunStudioInstrumentalStream(ACatalogRoot, AJobId, ARequest,
      LSettings, nil, LMaterial, LRoles, LDrums, ACheck, AProgress);
    if Result <> nil then
    begin
      LAncestryReport := LStyle.InspectAncestry;
      Result.Add('style_ancestry', EncodeSemanticAncestryJSON(LAncestryReport));
      if LHasBlendAnalysis then
      begin
        Result.Add('style_blend_analysis', EncodeMusicBlendAnalysisJSON(
          LBlendAnalysis.Provenance, LBlendAnalysis.Conflicts,
          LBlendAnalysis.TotalWidenedTokens));
        Result.Add('blend_plan', EncodeStudioBlend(LBlendPlan,
          ARequest.Objects['style_blend'].Get('right_style_id', '')));
      end;
    end;
  finally
    LConflictObj.Free;
    LStyleBlendReceipt.Free;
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
  LPassage: TPassageSelection;
  LPlaylistVocalMode: TVocalSeparationMode;
  LTempo: Integer;
  LModelArtifact: TJSONObject;
  LStreamMaterial: TStudioStreamMaterial;
  LHasForm: Boolean;
  LForm: TMusicForm;
  LStyleHint: String;
  LAutoDesign: TJSONObject;
  LInstSelection: TJSONObject;
  LUseAdaptiveProduction, LAllAuto, LAnyAuto, LHasMgOverrides, LHasAcousticOverrides: Boolean;
  LPropI0, LPropI1, LPropI2, LPropReason: String;
  LPropLv: array[0..5] of Integer;
  LSnap, LPlObj, LPlItem: TJSONObject;
  LTagIdx: Integer;
  LMgObj, LStyleBlendReceipt: TJSONObject;
  LProdPins: TProductionBarPins;
  LPhrasePins: TPhrasePins;
  LLearnedStyle, LPriorLearnedStyle: TLearnedStyleGraph;
  LPriorStyle, LClipStyle, LMergedStyle: TSemanticStyle;
  LPriorDef, LMergedDef: TSemanticStyleDefinition;
  LBaseStyleSrc, LMergedStyleSource, LMergedDesign, LEstClip: TJSONObject;
  LMergedRecipes: TJSONArray;
  LBaseStyleName, LPercKit, LOrchMode, LAuxPerc, LOrchBass, LOrchHarm, LOrchLead: String;
  LEnrichPct, LBaseStyleWeightPct, LWeightIntPrior, LWeightIntClip, I, LExprVersion: Integer;
  LBaseStyleSound, LPriorProdEnabled, LAutoOrchEligible: Boolean;
  LWeightPrior, LWeightClip: Double;
  LPriorPlan: TMusicBlendPlan;
  LClipRecipe: TSemanticInstrumentalRecipe;
  LMergedArchive: TAudioBytes;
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
  LPriorLearnedStyle := DefaultLearnedStyleGraph;
  LPriorStyle := nil;
  LClipStyle := nil;
  LMergedStyle := nil;
  LMergedStyleSource := nil;
  LBaseStyleSrc := nil;
  LBaseStyleName := '';
  LBaseStyleWeightPct := 50;
  LEnrichPct := 0;
  LBaseStyleSound := True;
  LPriorProdEnabled := False;
  LWeightPrior := 0.5;
  LWeightClip := 0.5;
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
      LPassage := Default(TPassageSelection);
      LPassage.Focus := StudioCompositionDirections(LConfig, ARequest).GuitarFocus;
      LPlaylistVocalMode := vmInclude;
      if (LConfig.Find('multi_graph') <> nil) and (LConfig.Objects['multi_graph'].Find('vocal_mode') <> nil) then
        LPlaylistVocalMode := StringToVocalMode(LConfig.Objects['multi_graph'].Strings['vocal_mode'])
      else if (ARequest.Find('multi_graph') <> nil) and (ARequest.Objects['multi_graph'].Find('vocal_mode') <> nil) then
        LPlaylistVocalMode := StringToVocalMode(ARequest.Objects['multi_graph'].Strings['vocal_mode']);
      LCorpus := LearnStudioPlaylist(ACatalogRoot, ALibraryRoot, LCache, AJobId,
        ARequest.Objects['project_snapshot'].Objects['playlist'], LLearning, AProgress,
        ALibraryProgress, LPlaylistVocalMode, @LPassage);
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
      if (ARequest.Find('base_style_source') <> nil) and
         (ARequest.Find('base_style_source').JSONType = jtObject) then
      begin
        LBaseStyleSrc := ARequest.Objects['base_style_source'];
        LBaseStyleName := Trim(LBaseStyleSrc.Get('name', 'Saved style'));
        LBaseStyleWeightPct := Max(0, Min(90, ARequest.Get('base_style_weight', 50)));
        LEnrichPct := ARequest.Get('base_style_enrichment', 0);
        LBaseStyleSound := ARequest.Get('base_style_sound', True);
        LWeightPrior := LBaseStyleWeightPct / 100.0;
        LWeightClip := 1.0 - LWeightPrior;
        ReportWork(AProgress, 'studio_style_open', wuItems, 0, 1);
        LoadSavedStyleLearnedGraph(ACatalogRoot, LBaseStyleSrc, LPriorProdEnabled, LPriorLearnedStyle);
        LPriorStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
          LBaseStyleSrc.Strings['sha256'], AProgress), nil, nil, AProgress);
        if LPriorLearnedStyle.Profile.Valid then
          UpgradeLegacyStyleToStudioRate(LPriorStyle, LPriorLearnedStyle.Profile, LBaseStyleName, AProgress)
        else
          UpgradeLegacyStyleToStudioRate(LPriorStyle, LAcousticProfile, LBaseStyleName, AProgress);
        LPriorDef := LPriorStyle.CopyDefinition(AProgress);
        if not LPriorDef.Instrumental.Enabled or
          (LPriorDef.Instrumental.SampleRate <> StudioInstrumentalRate) or
          (Length(LPriorDef.Instrumental.Instruments) <> 3) or
          (Length(LPriorDef.Instrumental.Percussion) <> 3) then
          raise EAudio.Create('This saved style needs the Studio three-voice/three-drum layout at 48 kHz (or legacy 24 kHz)');
        ReportWork(AProgress, 'studio_style_open', wuItems, 1, 1);
        if LBaseStyleWeightPct = 0 then
        begin
          LBaseStyleSound := False;
          FreeAndNil(LPriorStyle);
        end
        else if LPriorLearnedStyle.Valid and LLearnedStyle.Valid then
          LLearnedStyle := BlendStoredStyleGraphs([LPriorLearnedStyle, LLearnedStyle],
            [LWeightPrior, LWeightClip], True)
        else if LPriorLearnedStyle.Valid then
          LLearnedStyle := LPriorLearnedStyle;
        if LLearnedStyle.Profile.Valid then
          LAcousticProfile := LLearnedStyle.Profile;
        EnrichDrumPossibilities(LLearnedStyle.ProductionCorpus,
          LPriorLearnedStyle.ProductionCorpus, LEnrichPct);
        if LBaseStyleWeightPct > 0 then
        begin
          MusicBlendWeights(LBaseStyleWeightPct, LWeightIntClip, LWeightIntPrior);
          LTempo := MusicBlendPeriod(LPriorDef.Instrumental.Options.TempoMicroseconds,
            LTempo, LWeightIntPrior, LWeightIntClip);
          LConfig.Integers['tempo_bpm'] := Max(40, Min(240, Round(60000000.0 / Max(1, LTempo))));
        end;
        if ((LBaseStyleWeightPct > 0) and LPriorProdEnabled) or LLearnedStyle.Valid then
          LUseAdaptiveProduction := True;
      end;
      LProdPins := nil;
      LPhrasePins := nil;
      LHasMgOverrides := False;
      LHasAcousticOverrides := False;
      if (LConfig.Find('multi_graph') <> nil) and (LConfig.Find('multi_graph').JSONType = jtObject) then
      begin
        LMgObj := LConfig.Objects['multi_graph'];
        ApplyMultiGraphStyleBlend(ACatalogRoot, ARequest.Get('project_id', ''),
          LMgObj, LLearnedStyle, LAcousticProfile, LStyleBlendReceipt);
        DecodeMultiGraphOverridesAndPins(LMgObj, LAcousticProfile, LProdPins, LPhrasePins,
          LHasMgOverrides, LHasAcousticOverrides);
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
        begin
          { The track average can hide the kit in a locally measured
            pattern. WFC still decides whether any of it is played. }
          if LAcousticProfile.Valid and (LAcousticProfile.DrumPresence01 < 0.20) and
             LLearnedStyle.ProductionCorpus.Valid and LLearnedStyle.ProductionCorpus.HasLearnedGroove and
             HasObservedKit(LLearnedStyle.ProductionCorpus) and
             (LPropLv[3] + LPropLv[4] + LPropLv[5] = 0) then
            StudioKitLevels(LAcousticProfile.DrumPresence01, LPropLv[3], LPropLv[4], LPropLv[5]);
          for LRole := 0 to 5 do
            if LConfig.Arrays['levels'].Integers[LRole] <> 0 then
              LConfig.Arrays['levels'].Integers[LRole] := LPropLv[LRole];
        end;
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

      LExprVersion := DefaultInstrumentExpressionVersion;
      if (LConfig.Find('multi_graph') <> nil) and (LConfig.Find('multi_graph').JSONType = jtObject) and
         (LConfig.Objects['multi_graph'].Find('expression_version') <> nil) then
        LExprVersion := Max(0, Min(1, LConfig.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)))
      else if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) and
              (ARequest.Objects['multi_graph'].Find('expression_version') <> nil) then
        LExprVersion := Max(0, Min(1, ARequest.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)));

      { Attach an adaptive pure-DSP effects/sound-design rack derived from the
        measured acoustic profile + tempo when built-in synth/guitar recipes are selected
        and no explicit operator sound_design override was provided. Legacy raw
        oscillator tests stay dry and bit-exact. }
      if LConfig.Find('sound_design') = nil then
      begin
        LAutoDesign := StudioAdaptiveSoundDesign(LStyleHint, LAcousticProfile, LTempo,
          LConfig.Arrays['instruments'].Strings[0],
          LConfig.Arrays['instruments'].Strings[1],
          LConfig.Arrays['instruments'].Strings[2], StudioInstrumentalRate, LAllAuto,
          LExprVersion);
        if LAutoDesign <> nil then
        begin
          LConfig.Add('sound_design', LAutoDesign);
          LUseAdaptiveProduction := LAcousticProfile.Valid or LHasMgOverrides or (LStyleBlendReceipt <> nil);
          AdmitStudioInstrumentalOutput(ACatalogRoot, ARequest.Int64s['duration_ms'],
            StudioSoundTailFrames(LConfig, StudioInstrumentalRate));
        end
        else if LHasMgOverrides or (LStyleBlendReceipt <> nil) then
          LUseAdaptiveProduction := True;
      end
      else
      begin
        { Explicit sound_design must never silently disable Graph 2/3, learned corpus,
          pins, or adaptive percussion. }
        LUseAdaptiveProduction := LAcousticProfile.Valid or LHasMgOverrides or LHasAcousticOverrides or (LStyleBlendReceipt <> nil);
      end;
      ValidateStudioInstrumentalConfig(LConfig);
      LGraphConfig := LCorpus.Config;
      LContextModel := LCorpus.ContextModel;
      SetLength(LRoles, 3);
      for LRole := 0 to 2 do LRoles[LRole].Name := LCorpus.CopyRoleNames[LRole];
      LPlaylistHasSound := LCorpus.ProposedSound(LSound);
      LReferenceMaterial := TJSONObject.Create;
      LReferenceMaterial.Add('source', LLearning.Objects['reference_source'].Clone);
    end;
    if LConfig.Find('mode') <> nil then LMode := LConfig.Strings['mode'];
    if not LIsPlaylist then
    begin
      LExprVersion := DefaultInstrumentExpressionVersion;
      if (LConfig.Find('multi_graph') <> nil) and (LConfig.Find('multi_graph').JSONType = jtObject) and
         (LConfig.Objects['multi_graph'].Find('expression_version') <> nil) then
        LExprVersion := Max(0, Min(1, LConfig.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)))
      else if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) and
              (ARequest.Objects['multi_graph'].Find('expression_version') <> nil) then
        LExprVersion := Max(0, Min(1, ARequest.Objects['multi_graph'].Get('expression_version', DefaultInstrumentExpressionVersion)));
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
        (LRole = LSoundRole) or LPlaylistHasSound, StudioInstrumentalRate, LConfig, LRole, LExprVersion);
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
    LStreamMaterial.PerformanceExpressionVersion := LExprVersion;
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
    LPercKit := '';
    LOrchMode := '';
    LAuxPerc := '';
    LStreamMaterial.PhysicalStringsEnabled := True;
    LStreamMaterial.PhysicalQuality := pqtStudio;
    LStreamMaterial.HarmonicClashGuard := LIsPlaylist or LUseAdaptiveProduction;
    if LIsPlaylist and DirectOscillators(LConfig, ARequest, LUseAdaptiveProduction) then
    begin
      LStreamMaterial.PhysicalStringsEnabled := False;
      LStreamMaterial.HarmonicClashGuard := False;
    end;
    if (LConfig.Find('multi_graph') <> nil) and (LConfig.Find('multi_graph').JSONType = jtObject) then
    begin
      LStreamMaterial.EvolutionSteps := Max(0, Min(10, LConfig.Objects['multi_graph'].Get('evolution_steps', 0)));
      LPercKit := Trim(LConfig.Objects['multi_graph'].Get('percussion_kit', ''));
      LOrchMode := Trim(LConfig.Objects['multi_graph'].Get('orchestration_mode', ''));
      LAuxPerc := Trim(LConfig.Objects['multi_graph'].Get('aux_percussion', ''));
      LStreamMaterial.AdaptiveTimbreEnabled := LConfig.Objects['multi_graph'].Get('adaptive_timbre_enabled', False);
      LStreamMaterial.AdaptiveTimbrePct := Max(0, Min(100, LConfig.Objects['multi_graph'].Get('adaptive_timbre_pct', 0)));
      LStreamMaterial.PhysicalStringsEnabled := LConfig.Objects['multi_graph'].Get('physical_strings', True);
      LStreamMaterial.PhysicalDrumsMode := StudioPhysicalDrumsMode(LConfig.Objects['multi_graph']);
      if LConfig.Objects['multi_graph'].Find('drum_rig') <> nil then
      begin
        LStreamMaterial.HasCustomDrumRig := True;
        LStreamMaterial.DrumRig := DecodePhysicalDrumRig(LConfig.Objects['multi_graph'].Find('drum_rig'));
      end;
      if LowerCase(Trim(LConfig.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'draft' then
        LStreamMaterial.PhysicalQuality := pqtDraft
      else if LowerCase(Trim(LConfig.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'luthiery' then
        LStreamMaterial.PhysicalQuality := pqtLuthiery
      else
        LStreamMaterial.PhysicalQuality := pqtStudio;
      LStreamMaterial.HarmonicClashGuard := LConfig.Objects['multi_graph'].Get('harmonic_clash_guard', LIsPlaylist or LUseAdaptiveProduction);
      LStreamMaterial.DisableLearnedGroove := LConfig.Objects['multi_graph'].Get('disable_learned_groove', False);
      LStreamMaterial.DisableLearnedEntries := LConfig.Objects['multi_graph'].Get('disable_learned_entries', False);
      LStreamMaterial.MatchPhraseBacking := LConfig.Objects['multi_graph'].Get('match_phrase_backing', False);
      LStreamMaterial.DisableLearnedMotifs := LConfig.Objects['multi_graph'].Get('disable_learned_motifs', False);
      LStreamMaterial.DisableDynamicVoices := LConfig.Objects['multi_graph'].Get('disable_dynamic_voices', False);
      if LStreamMaterial.DisableDynamicVoices then LOrchMode := 'lock_trio';
      if LConfig.Objects['multi_graph'].Find('pin_tempo_bpm') <> nil then
      begin
        LConfig.Integers['tempo_bpm'] := Max(40, Min(240, Round(LConfig.Objects['multi_graph'].Get('pin_tempo_bpm', 100.0))));
        LStreamMaterial.TempoMicroseconds := Round(60000000.0 / Max(40, LConfig.Integers['tempo_bpm']));
        LStreamMaterial.PinFlatTempoMap := True;
      end;
      if (LConfig.Objects['multi_graph'].Find('enabled_parts') <> nil) and
         (LConfig.Objects['multi_graph'].Find('enabled_parts').JSONType = jtArray) and
         (LConfig.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 6) then
      begin
        for LRole := 0 to 5 do
          LStreamMaterial.DisabledParts[LRole] := not LConfig.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[LRole];
        if (LConfig.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 7) and
           (not LConfig.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[6]) then
          LStreamMaterial.VocalMuted := True;
      end;
      if LConfig.Objects['multi_graph'].Find('vocal_mode') <> nil then
      begin
        LStreamMaterial.VocalMode := StringToVocalMode(LConfig.Objects['multi_graph'].Get('vocal_mode', 'include'));
        if LStreamMaterial.VocalMode = vmSplit then LStreamMaterial.HasVocalTrack := True;
      end;
      if LConfig.Objects['multi_graph'].Find('vocal_level_pct') <> nil then
        LStreamMaterial.VocalLevelPct := Max(0, Min(150, LConfig.Objects['multi_graph'].Get('vocal_level_pct', 78)));
      if LConfig.Objects['multi_graph'].Find('vocal_muted') <> nil then
        LStreamMaterial.VocalMuted := LConfig.Objects['multi_graph'].Get('vocal_muted', False);
      if LConfig.Objects['multi_graph'].Find('vocal_guide_instrument') <> nil then
        LStreamMaterial.VocalGuideInstrument := Trim(LConfig.Objects['multi_graph'].Get('vocal_guide_instrument', 'vocal-guide-ooh'));
    end
    else if (ARequest.Find('multi_graph') <> nil) and (ARequest.Find('multi_graph').JSONType = jtObject) then
    begin
      LStreamMaterial.EvolutionSteps := Max(0, Min(10, ARequest.Objects['multi_graph'].Get('evolution_steps', 0)));
      LPercKit := Trim(ARequest.Objects['multi_graph'].Get('percussion_kit', ''));
      LOrchMode := Trim(ARequest.Objects['multi_graph'].Get('orchestration_mode', ''));
      LAuxPerc := Trim(ARequest.Objects['multi_graph'].Get('aux_percussion', ''));
      LStreamMaterial.AdaptiveTimbreEnabled := ARequest.Objects['multi_graph'].Get('adaptive_timbre_enabled', False);
      LStreamMaterial.AdaptiveTimbrePct := Max(0, Min(100, ARequest.Objects['multi_graph'].Get('adaptive_timbre_pct', 0)));
      LStreamMaterial.PhysicalStringsEnabled := ARequest.Objects['multi_graph'].Get('physical_strings', True);
      LStreamMaterial.PhysicalDrumsMode := StudioPhysicalDrumsMode(ARequest.Objects['multi_graph']);
      if ARequest.Objects['multi_graph'].Find('drum_rig') <> nil then
      begin
        LStreamMaterial.HasCustomDrumRig := True;
        LStreamMaterial.DrumRig := DecodePhysicalDrumRig(ARequest.Objects['multi_graph'].Find('drum_rig'));
      end;
      if LowerCase(Trim(ARequest.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'draft' then
        LStreamMaterial.PhysicalQuality := pqtDraft
      else if LowerCase(Trim(ARequest.Objects['multi_graph'].Get('physical_quality', 'studio'))) = 'luthiery' then
        LStreamMaterial.PhysicalQuality := pqtLuthiery
      else
        LStreamMaterial.PhysicalQuality := pqtStudio;
      LStreamMaterial.HarmonicClashGuard := ARequest.Objects['multi_graph'].Get('harmonic_clash_guard', LIsPlaylist or LUseAdaptiveProduction);
      LStreamMaterial.DisableLearnedGroove := ARequest.Objects['multi_graph'].Get('disable_learned_groove', False);
      LStreamMaterial.DisableLearnedEntries := ARequest.Objects['multi_graph'].Get('disable_learned_entries', False);
      LStreamMaterial.MatchPhraseBacking := ARequest.Objects['multi_graph'].Get('match_phrase_backing', False);
      LStreamMaterial.DisableLearnedMotifs := ARequest.Objects['multi_graph'].Get('disable_learned_motifs', False);
      LStreamMaterial.DisableDynamicVoices := ARequest.Objects['multi_graph'].Get('disable_dynamic_voices', False);
      if LStreamMaterial.DisableDynamicVoices then LOrchMode := 'lock_trio';
      if ARequest.Objects['multi_graph'].Find('pin_tempo_bpm') <> nil then
      begin
        LConfig.Integers['tempo_bpm'] := Max(40, Min(240, Round(ARequest.Objects['multi_graph'].Get('pin_tempo_bpm', 100.0))));
        LStreamMaterial.TempoMicroseconds := Round(60000000.0 / Max(40, LConfig.Integers['tempo_bpm']));
        LStreamMaterial.PinFlatTempoMap := True;
      end;
      if (ARequest.Objects['multi_graph'].Find('enabled_parts') <> nil) and
         (ARequest.Objects['multi_graph'].Find('enabled_parts').JSONType = jtArray) and
         (ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 6) then
      begin
        for LRole := 0 to 5 do
          LStreamMaterial.DisabledParts[LRole] := not ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[LRole];
        if (ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Count >= 7) and
           (not ARequest.Objects['multi_graph'].Arrays['enabled_parts'].Booleans[6]) then
          LStreamMaterial.VocalMuted := True;
      end;
      if ARequest.Objects['multi_graph'].Find('vocal_mode') <> nil then
      begin
        LStreamMaterial.VocalMode := StringToVocalMode(ARequest.Objects['multi_graph'].Get('vocal_mode', 'include'));
        if LStreamMaterial.VocalMode = vmSplit then LStreamMaterial.HasVocalTrack := True;
      end;
      if ARequest.Objects['multi_graph'].Find('vocal_level_pct') <> nil then
        LStreamMaterial.VocalLevelPct := Max(0, Min(150, ARequest.Objects['multi_graph'].Get('vocal_level_pct', 78)));
      if ARequest.Objects['multi_graph'].Find('vocal_muted') <> nil then
        LStreamMaterial.VocalMuted := ARequest.Objects['multi_graph'].Get('vocal_muted', False);
      if ARequest.Objects['multi_graph'].Find('vocal_guide_instrument') <> nil then
        LStreamMaterial.VocalGuideInstrument := Trim(ARequest.Objects['multi_graph'].Get('vocal_guide_instrument', 'vocal-guide-ooh'));
    end;
    if LIsPlaylist then
    begin
      LDrums := LCorpus.CopyPercussion(StudioInstrumentalRate);
      for LRole := 0 to 2 do LDrums[LRole].OutputBus := LRole + 3;
      if (Length(LDrums) = 3) and
         (LUseAdaptiveProduction or ((LPercKit <> '') and (LowerCase(LPercKit) <> 'auto'))) then
        ApplyAdaptivePercussionProfile(LDrums, LAcousticProfile, StudioInstrumentalRate,
          LConfig.Arrays['instruments'].Strings[1], LConfig.Arrays['instruments'].Strings[2],
          LPercKit);
      LStreamMaterial.Corpus := LCorpus;
      LStreamMaterial.ContextBinding := icbChordRhythm;
      LStreamMaterial.TempoMicroseconds := LTempo;
      LStreamMaterial.Reference := LReferenceMaterial;
      LStreamMaterial.HasSound := LPlaylistHasSound;
      LStreamMaterial.SoundPart := -1;
      LStreamMaterial.AcousticProfile := LAcousticProfile;
      LStreamMaterial.LearnedProduction := CopyLearnedProductionCorpus(LLearnedStyle.ProductionCorpus);
      LStreamMaterial.LearnedMotifs := CopyLearnedMotifBank(LLearnedStyle.MotifBank);
      if LIsPlaylist then ReservePassage(LPassage, LStreamMaterial.LearnedMotifs);
      LStreamMaterial.VocalMode := LLearnedStyle.VocalMode;
      if LLearnedStyle.HasVocalTrack then LStreamMaterial.HasVocalTrack := True;
      LStreamMaterial.VocalMonoFallback := LLearnedStyle.VocalMonoFallback;
      LStreamMaterial.VocalPresence01 := LLearnedStyle.VocalPresence01;
      LStreamMaterial.LearnedVocalMotifs := CopyLearnedMotifBank(LLearnedStyle.VocalMotifBank);
      LStreamMaterial.EnableProductionGraph := LUseAdaptiveProduction;
      LStreamMaterial.ProductionPins := LProdPins;
      LStreamMaterial.PhrasePins := LPhrasePins;
      LStreamMaterial.InstrumentSelection := LInstSelection;
      if (LBaseStyleSrc <> nil) and (LBaseStyleWeightPct = 0) and
         (LStyleBlendReceipt = nil) then
        LStyleBlendReceipt := TJSONObject.Create(['mode', 'drum_suggestions',
          'base_style_id', LBaseStyleSrc.Get('id', ''), 'base_style_weight', 0,
          'base_style_enrichment', LEnrichPct, 'base_style_sound', False,
          'applied', (LEnrichPct > 0) and LPriorLearnedStyle.ProductionCorpus.HasLearnedGroove
            and LLearnedStyle.ProductionCorpus.HasLearnedGroove]);
      LStreamMaterial.StyleBlendReceipt := LStyleBlendReceipt;
      if LPriorStyle <> nil then
      begin
        ReportWork(AProgress, 'studio_style_blend', wuItems, 0, 1);
        LEstClip := StudioInstrumentalOutputEstimate(ARequest.Int64s['duration_ms'],
          StudioSoundTailFrames(LConfig, StudioInstrumentalRate));
        try
          LClipRecipe := Default(TSemanticInstrumentalRecipe);
          LClipRecipe.Enabled := True;
          LClipRecipe.LabelText := 'Clip learn';
          LClipRecipe.Origin := LOrigin;
          LClipRecipe.SampleRate := StudioInstrumentalRate;
          LClipRecipe.Options := DefaultInstrumentalStreamOptions(LEstClip.Int64s['music_frames']);
          { Keep the measured clip clock in its own parent. The combined
            recipe below resolves the output period exactly once. }
          LClipRecipe.Options.TempoMicroseconds := LLearning.Integers['output_tempo_microseconds'];
          if LHasForm then
            LClipRecipe.Options.MusicFrames := StudioFormFramesAtTempo(LForm,
              LClipRecipe.Options.TempoMicroseconds, StudioInstrumentalRate);
          LClipRecipe.Options.ContextBinding := icbChordRhythm;
          LClipRecipe.Options.TailFrames := StudioSoundTailFrames(LConfig, StudioInstrumentalRate);
          LClipRecipe.Instruments := LSoundRecipes;
          LClipRecipe.Mix := StudioSoundMix(LConfig, StudioInstrumentalRate);
          for LRole := 0 to 5 do
            LClipRecipe.Mix.Parts[LRole].Gain := LClipRecipe.Mix.Parts[LRole].Gain *
              LConfig.Arrays['levels'].Integers[LRole] / 100;
          LClipRecipe.Percussion := LDrums;
          LClipRecipe.Form := LForm;
        finally
          LEstClip.Free;
        end;
        LClipStyle := BuildStudioCorpusStyle(LCorpus, LLearning.Arrays['audio_sources'],
          LClipRecipe, AProgress);
        LPriorPlan := Default(TMusicBlendPlan);
        if LBaseStyleSound then
        begin
          LPriorPlan.BaseParent := 0;
          LPriorPlan.MasterParent := 0;
        end
        else
        begin
          LPriorPlan.BaseParent := 1;
          LPriorPlan.MasterParent := 1;
        end;
        LPriorPlan.FormParent := 1;
        LPriorPlan.Context := mbcKeepBase;
        LPriorPlan.UnionPitchRanges := True;
        LPriorPlan.TempoMode := mbtWeighted;
        SetLength(LPriorPlan.Providers, StudioBlendProviders);
        for I := 0 to StudioBlendProviders - 1 do
        begin
          LPriorPlan.Providers[I].LeftWeight := LWeightIntPrior;
          LPriorPlan.Providers[I].RightWeight := LWeightIntClip;
          if LBaseStyleWeightPct >= 50 then
            LPriorPlan.Providers[I].ControlParent := 0
          else
            LPriorPlan.Providers[I].ControlParent := 1;
        end;
        SetLength(LPriorPlan.Parts, StudioBlendParts);
        for I := 0 to StudioBlendParts - 1 do
        begin
          if LBaseStyleSound then
          begin
            LPriorPlan.Parts[I].InstrumentParent := 0;
            LPriorPlan.Parts[I].EffectsParent := 0;
            LPriorPlan.Parts[I].ExpressionParent := 0;
          end
          else
          begin
            LPriorPlan.Parts[I].InstrumentParent := 1;
            LPriorPlan.Parts[I].EffectsParent := 1;
            LPriorPlan.Parts[I].ExpressionParent := 1;
          end;
        end;
        LMergedStyle := BlendInstrumentalStyles(LPriorStyle, LClipStyle, LPriorPlan,
          'Prior style: ' + LBaseStyleName + ' + clip learn', AProgress, True);
        LMergedArchive := LMergedStyle.Encode(AProgress);
        RetainStudioStyleBytes(ACatalogRoot, LMergedStyle.Identity, LMergedArchive, AProgress);
        LMergedDef := LMergedStyle.CopyDefinition(AProgress);
        { Sync settings levels & sound_design to the merged semantic mix so output
          gains are applied once and Sound Editor reflects the actual performed mix. }
        if LBaseStyleSound then
        begin
          LConfig.Delete('instruments');
          LConfig.Add('instruments', LBaseStyleSrc.Objects['settings'].Arrays['instruments'].Clone);
        end;
        LConfig.Delete('levels');
        LConfig.Add('levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]));
        LConfig.Delete('sound_design');
        LMergedDesign := TJSONObject.Create(['version', 1]);
        LConfig.Add('sound_design', LMergedDesign);
        LMergedRecipes := TJSONArray.Create;
        LMergedDesign.Add('instruments', LMergedRecipes);
        for I := 0 to High(LMergedDef.Instrumental.Instruments) do
          LMergedRecipes.Add(EncodeStudioInstrumentRecipe(LMergedDef.Instrumental.Instruments[I]));
        LMergedDesign.Add('mix', EncodeStudioMixRecipe(LMergedDef.Instrumental.Mix));

        LMergedStyleSource := TJSONObject.Create;
        LMergedStyleSource.Add('format', 'pythian.studio.prior-learn-source.v1');
        LMergedStyleSource.Add('kind', 'prior_learn');
        LMergedStyleSource.Add('id', LBaseStyleSrc.Get('id', ''));
        LMergedStyleSource.Add('name', LBaseStyleName + ' (' + IntToStr(LBaseStyleWeightPct) + '% prior)');
        LMergedStyleSource.Add('base_style_id', LBaseStyleSrc.Get('id', ''));
        LMergedStyleSource.Add('base_style_name', LBaseStyleName);
        LMergedStyleSource.Add('base_style_weight', LBaseStyleWeightPct);
        LMergedStyleSource.Add('base_style_sound', LBaseStyleSound);
        LMergedStyleSource.Add('sha256', LMergedStyle.Identity);
        LMergedStyleSource.Add('bytes', Int64(Length(LMergedArchive)));
        LMergedStyleSource.Add('provider_count', Length(LMergedDef.Providers));
        LMergedStyleSource.Add('source_count', Length(LMergedDef.Sources));
        LMergedStyleSource.Add('contribution_count', Length(LMergedDef.Runs));
        LMergedStyleSource.Add('corpus_revision', LMergedDef.Corpus.RevisionIdentity);
        LMergedArchive := nil;

        LStreamMaterial.Style := LMergedStyle;
        LStreamMaterial.SavedStyle := LMergedStyleSource;
        LStreamMaterial.StyleOptions := LMergedDef.Instrumental.Options;
        LStreamMaterial.Config := SemanticStyleVoiceLayout(LMergedDef);
        LStreamMaterial.ContextBinding := LMergedDef.Instrumental.Options.ContextBinding;
        LStreamMaterial.Form := LMergedDef.Instrumental.Form;
        LStreamMaterial.TempoMicroseconds := LMergedDef.Instrumental.Options.TempoMicroseconds;
        LStreamMaterial.Origin := 'Saved style prior (' + LBaseStyleName + ', ' +
          IntToStr(LBaseStyleWeightPct) + '%) + ' + LOrigin;
        LStreamMaterial.SoundRecipes := LMergedDef.Instrumental.Instruments;
        SetLength(LStreamMaterial.Models, Length(LMergedDef.Providers));
        SetLength(LStreamMaterial.Labels, Length(LMergedDef.Providers));
        for I := 0 to High(LMergedDef.Providers) do
        begin
          LStreamMaterial.Models[I] := LMergedDef.Providers[I].ModelText;
          LStreamMaterial.Labels[I] := LMergedDef.Providers[I].Contract.Name;
          if I >= Length(LStreamMaterial.Config.Voices) + 3 then
            LStreamMaterial.Labels[I] := 'percussion:' + LStreamMaterial.Labels[I];
        end;
        SetLength(LRoles, Length(LStreamMaterial.Config.Voices));
        for I := 0 to High(LRoles) do
        begin
          LRoles[I].Name := LMergedDef.Providers[I + 2].Contract.RoleId;
          LRoles[I].InstrumentId := String(LMergedDef.Instrumental.Instruments[I].Id);
          LRoles[I].OutputBus := I;
        end;
        LDrums := CopyPercussionDefinitions(LMergedDef.Instrumental.Percussion);
        if (Length(LDrums) = 3) and
           (((LPercKit <> '') and (LowerCase(LPercKit) <> 'auto')) or
            (LStreamMaterial.EnableProductionGraph and LStreamMaterial.AcousticProfile.Valid and
             ((LDrums[0].Settings.Character = pcStandard) or (not LBaseStyleSound)))) then
          ApplyAdaptivePercussionProfile(LDrums, LStreamMaterial.AcousticProfile,
            StudioInstrumentalRate,
            String(LMergedDef.Instrumental.Instruments[1].Id),
            String(LMergedDef.Instrumental.Instruments[2].Id),
            LPercKit);
        if LStyleBlendReceipt = nil then
        begin
          LStyleBlendReceipt := TJSONObject.Create;
          LStyleBlendReceipt.Add('applied', True);
          LStyleBlendReceipt.Add('mode', 'saved_style_prior');
          LStyleBlendReceipt.Add('base_style_id', LBaseStyleSrc.Get('id', ''));
          LStyleBlendReceipt.Add('base_style_name', LBaseStyleName);
          LStyleBlendReceipt.Add('base_style_weight', LBaseStyleWeightPct);
          LStyleBlendReceipt.Add('base_style_enrichment', LEnrichPct);
          LStyleBlendReceipt.Add('base_style_sound', LBaseStyleSound);
          LStyleBlendReceipt.Add('donor_summary', LBaseStyleName + ' (' +
            IntToStr(LBaseStyleWeightPct) + '% prior) + Clip (' +
            IntToStr(100 - LBaseStyleWeightPct) + '%)');
          LStreamMaterial.StyleBlendReceipt := LStyleBlendReceipt;
        end;
        ReportWork(AProgress, 'studio_style_blend', wuItems, 1, 1);
      end;
      if LStreamMaterial.EnableProductionGraph then
      begin
        if LMergedStyle <> nil then
        begin
          LOrchBass := String(LMergedDef.Instrumental.Instruments[0].Id);
          LOrchHarm := String(LMergedDef.Instrumental.Instruments[1].Id);
          LOrchLead := String(LMergedDef.Instrumental.Instruments[2].Id);
          LAutoOrchEligible := True;
        end
        else
        begin
          LOrchBass := LConfig.Arrays['instruments'].Strings[0];
          LOrchHarm := LConfig.Arrays['instruments'].Strings[1];
          LOrchLead := LConfig.Arrays['instruments'].Strings[2];
          LAutoOrchEligible := LAllAuto or (LStyleBlendReceipt <> nil);
        end;
        LStreamMaterial.OrchestrationConfig := BuildStudioOrchestrationConfig(
          LOrchMode, LAuxPerc, LAutoOrchEligible, LLearnedStyle, LStreamMaterial.AcousticProfile,
          LOrchBass, LOrchHarm, LOrchLead, LDrums[0].Settings.Character,
          (LPercKit <> '') and (LowerCase(LPercKit) <> 'auto'));
      end;
    end
    else
    begin
      LDrums := LStarter.CopyPercussion(StudioInstrumentalRate);
      if LHasForm then
        LStreamMaterial.Origin := LOrigin + '; caller-authored section structure';
      if (LConfig.Find('controls') = nil) or LConfig.Objects['controls'].Booleans['guide'] then
      begin
        LStreamMaterial.DomainProvider := LStarter.GuideMasksRange;
        { actual authored domains already bind all parts. The paired
          context remains only when it carries the operator's selected notes. }
        if Length(LPattern) = 0 then LStreamMaterial.Context := nil;
      end;
    end;
    if LMergedStyle = nil then
      SetStreamModels;
    FreeAndNil(Result);
    Result := RunStudioInstrumentalStream(ACatalogRoot, AJobId, ARequest, LConfig,
      LLearning, LStreamMaterial, LRoles, LDrums, ACheck, AProgress);
  except
    FreeAndNil(Result);
    raise;
    end;
  finally
    LMergedStyleSource.Free;
    LMergedStyle.Free;
    LClipStyle.Free;
    LPriorStyle.Free;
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
