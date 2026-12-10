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
unit pythian.tools.studio.followup;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.tools.studio.instrumental.publication;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;

implementation

uses Classes, SysUtils, StrUtils, Math, pythian.audio, pythian.wave.read, pythian.bus, pythian.time, pythian.chord,
  pythian.instrument, pythian.instrument.recipe, pythian.percussion, pythian.music.sound,
  pythian.music.controls, pythian.music.articulation, pythian.music.stream, pythian.music.decisions, pythian.music.replay,
  pythian.mix.recipe, pythian.effects, pythian.effects.catalog, pythian.effects.rack,
  pythian.acoustic.profile, pythian.phys.types, pythian.phys.performer.fretted,
  pythian.phys.render, pythian.phys.drum.types, pythian.phys.drum.render, pythian.tone.rig,
  pythian.tools.studio.jobs, pythian.tools.studio.decisions, pythian.tools.studio.notes,
  pythian.tools.studio.inpaint,
  pythian.tools.studio.instrumental.config, pythian.tools.studio.instrumental.output,
  pythian.tools.studio.sounds, pythian.tools.studio.tone, pythian.tools.json,
  pythian.tools.studio.style.candidate, pythian.tools.studio.styles,
  pythian.wfc.semantic.style;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then raise EAudio.Create(AMessage);
end;

procedure PrependReplayAdaptiveFx(var AList: TCatalogEffectRecipes;
  const APartObj: TJSONObject; const AAlign01: Double; const ASampleRate: Integer);
var
  LMaxHz: Double;
  LAt, LParIdx, LShIdx: Integer;
  LRec: TCatalogEffectRecipe;
  LDef: TEffectDefinition;
  LBasePct, LScale: Double;
begin
  if (APartObj = nil) or (AAlign01 <= 0.001) then Exit;
  LMaxHz := ASampleRate * 0.42;
  { Parent stored transfer values at its alignment_pct; preserve linear scaling safely }
  LBasePct := APartObj.Get('base_alignment_pct', 0.0);
  if LBasePct > 1.0 then
    LScale := Min(1.8, (AAlign01 * 100.0) / LBasePct)
  else
    LScale := 1.0;
  LRec := DefaultEffectRecipe(ceAdaptiveTimbre);
  LDef := EffectDefinition(ceAdaptiveTimbre);
  for LParIdx := 0 to High(LDef.Parameters) do
  begin
    if LDef.Parameters[LParIdx].Key = 'alignment' then
      LRec.Settings.Values[LParIdx] := Max(0.0, Min(1.0, AAlign01))
    else if LDef.Parameters[LParIdx].Key = 'low_tilt_db' then
      LRec.Settings.Values[LParIdx] := Max(-6.0, Min(6.0, APartObj.Get('low_tilt_db', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'formant1_hz' then
      LRec.Settings.Values[LParIdx] := Max(80.0, Min(LMaxHz, APartObj.Get('formant1_hz', 400.0)))
    else if LDef.Parameters[LParIdx].Key = 'formant1_db' then
      LRec.Settings.Values[LParIdx] := Max(-6.0, Min(6.0, APartObj.Get('formant1_db', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'formant2_hz' then
      LRec.Settings.Values[LParIdx] := Max(250.0, Min(LMaxHz, APartObj.Get('formant2_hz', 1500.0)))
    else if LDef.Parameters[LParIdx].Key = 'formant2_db' then
      LRec.Settings.Values[LParIdx] := Max(-6.0, Min(6.0, APartObj.Get('formant2_db', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'high_roll_hz' then
      LRec.Settings.Values[LParIdx] := Max(800.0, Min(LMaxHz, APartObj.Get('high_roll_hz', 8000.0)))
    else if LDef.Parameters[LParIdx].Key = 'odd_drive' then
      LRec.Settings.Values[LParIdx] := Max(0.0, Min(1.0, APartObj.Get('odd_drive', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'even_drive' then
      LRec.Settings.Values[LParIdx] := Max(0.0, Min(1.0, APartObj.Get('even_drive', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'noise_fuzz' then
      LRec.Settings.Values[LParIdx] := Max(0.0, Min(1.0, APartObj.Get('noise_fuzz', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'noise_hz' then
      LRec.Settings.Values[LParIdx] := Max(500.0, Min(LMaxHz, APartObj.Get('noise_hz', 2200.0)))
    else if LDef.Parameters[LParIdx].Key = 'transient_punch' then
      LRec.Settings.Values[LParIdx] := Max(-1.0, Min(1.0, APartObj.Get('transient_punch', 0.0) * LScale))
    else if LDef.Parameters[LParIdx].Key = 'mod_quirk' then
      LRec.Settings.Values[LParIdx] := Max(0.0, Min(1.0, APartObj.Get('mod_quirk', 0.0) * LScale));
  end;
  LAt := Length(AList);
  if LAt >= MaximumEffects then Exit;
  SetLength(AList, LAt + 1);
  for LShIdx := LAt downto 1 do
    AList[LShIdx] := AList[LShIdx - 1];
  AList[0] := LRec;
end;

function BuildPartsSummary(const AEnabled: array of Boolean): String;
const
  CNames: array[0..5] of String = ('Bass', 'Harmony', 'Lead', 'Kick', 'Snare', 'Hat');
var
  I, LOnCount: Integer;
  LOn, LOff: String;
begin
  LOnCount := 0;
  LOn := '';
  LOff := '';
  for I := 0 to 5 do
    if AEnabled[I] then
    begin
      Inc(LOnCount);
      if LOn <> '' then LOn := LOn + '+';
      LOn := LOn + CNames[I];
    end
    else
    begin
      if LOff <> '' then LOff := LOff + '+';
      LOff := LOff + CNames[I];
    end;
  if LOnCount = 6 then Exit('');
  if LOnCount = 0 then Exit('All Muted');
  if (not AEnabled[3]) and (not AEnabled[4]) and (not AEnabled[5]) and
     AEnabled[0] and AEnabled[1] and AEnabled[2] then
    Exit('No Drums');
  if LOnCount <= 3 then
    Result := 'Only ' + LOn
  else
    Result := 'No ' + LOff;
end;

function RunStudioInstrumentalFollowup(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject; const ACheck: TInstrumentalWorkCheck;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LParent, LRoot, LMeta, LParentReplayMeta, LSettings, LReplayMeta, LStored, LResult: TJSONObject;
  LParentResult, LRootResult, LDecisions, LScoreReceipt, LRow: TJSONObject;
  LNoteChanges: TJSONObject;
  LResources: TJSONObject;
  LRecipeJSON, LAdaptObj, LPhysMeta, LPhysRoleJson, LPhysDrumJson: TJSONObject;
  LRecipeRows, LPhysRolesArr, LEnabledArr: TJSONArray;
  LActualRecipes: TInstrumentRecipes;
  LStyleCandidate: TJSONObject;
  LRetainedStyle: TSemanticStyle;
  LFile: TFileStream;
  LOutput: TStudioInstrumentalOutput;
  LReplay: TMusicDecisionReplay;
  LReader: TMusicDecisionReader;
  LMusicStream: TInstrumentMusicStream;
  LChunk: TMusicDecisionChunk;
  LCellIdx: Integer;
  LPrevFrame, LCurFrame: TChordFrame;
  LCurGates: TMusicAttackGates;
  LBindings: TInstrumentStreamBindings;
  LOptions: TInstrumentStreamOptions;
  LMixRecipe: TStemMixRecipe;
  LInstruments: array[0..2] of TRecipeInstrument;
  LDrums: array[0..2] of TPercussionInstrument;
  LAuxCowbellDrum, LAuxRimDrum: TPercussionInstrument;
  LHatAuxSlot, LDesiredHatSlot, LSnareAuxSlot, LDesiredSnareSlot: Integer;
  LSound: TMusicalSound;
  LDrumSettings, LAuxDrumSettings: TPercussionSettings;
  LDrumKeys: array[0..2] of Integer;
  LGlobalFrameIdx: Int64;
  LOverrideKit: TPercussionCharacter;
  LHasOverrideKit: Boolean;
  LKitKey, LPhysQualStr, LPhysDrumsMode, LDrumRigSum, LVariantSummary, LPartsSum, LCustomLabel, LMetaPath, LParentReplayPath, LToneSum: String;
  LRoleToneRigs: TRoleToneRigs;
  LHasAnyToneRig: Boolean;
  LExtraToneTailSec: Double;
  LMaster: TAudioSamples;
  LStems: TBusSampleBlocks;
  LRootId, LRootPlan, LPlanHash: String;
  LHasSound, LNoteEdit, LIsRevert, LNotesChanged: Boolean;
  LUseCustomLoop, LUsePhysicalPath, LUsePhysicalStrings, LUsePhysicalDrums, LPhysEnabled, LAdaptEnabled, LHarmGuard: Boolean;
  LAllPartsEnabled, LHasPotentialPhysical, LHasAnyDrumEnabled, LPhysAnyRendered, LUsingPerformedJournal: Boolean;
  LParentPhysDrumsEnabled, LHasCustomDrumRig, LReusedPhysDrums: Boolean;
  LDrumRig: TPhysicalDrumRig;
  LPhysDrumLedger: TPhysicalDrumLedger;
  LPhysDrumResult: TPhysicalDrumRenderResult;
  LDrumHitInput: TPhysicalDrumHitInput;
  LDrumStemIdx, LOrigDrumHitCount: Integer;
  LActiveKit: TPercussionCharacter;
  LDrumPiece: TPercussionKind;
  LDrumVel: Integer;
  LParentPerfDec, LNewPerfDec, LInpaintOpObj, LRevertSrcJob, LRevertSrcMeta, LRevertSrcPerfDec: TJSONObject;
  LParentPerfStream, LOverlayPerfStream: TFileStream;
  LInpaintParts: TStudioInpaintPartFlags;
  LInpaintStartF, LInpaintEndF, LPerfChanged, LPerfActS, LPerfActE: Int64;
  LInpaintPartsSum, LRevSrcId, LRevSrcMetaPath: String;
  LPartsArrJson: TJSONArray;
  LPhysQuality, LParentPhysQuality: TPhysicalQualityTier;
  LParentPhysEnabled, LParentHarmGuard, LNoAudioOverrides, LEditHarmOrRhy: Boolean;
  LReusedPhysRole: array[0..2] of Boolean;
  LReusedResults: TPhysicalRoleRenderResults;
  LOrigLedgerCount: array[0..2] of Integer;
  LReuseStream: TStream;
  LReuseReader: TWaveFrameReader;
  LReuseClip: TAudioClip;
  LReuseHash: String;
  LReusePos, LReuseRem, LReuseRead: Int64;
  LReuseSumSq, LReusePeak: Double;
  LSplicePre, LSplicePost, LWinStart, LWinEnd, LWinFrames, LXfadeFrames, LNoteS, LNoteE: Int64;
  LSliceLedger: TPhysicalRoleLedger;
  LSliceResult: TPhysicalRoleRenderResult;
  LSliceNote: TMusicalNoteRequest;
  LWinBlend, LSrcL, LSrcR: Double;
  LSliceNoteIdx: Integer;
  LAdaptPct, LParentAdaptPct, LTonic, LReplayRate, LPhysSimRate: Integer;
  LEnabledParts: array[0..5] of Boolean;
  LInstIds: array[0..2] of String;
  LAcousticProfile: TAcousticProfile;
  LPhysKind: TPhysicalInstrumentKind;
  LPhysLedgers: TPhysicalRoleLedgers;
  LPhysOpenIdx: array[0..2] of array of Integer;
  LPhysChordSeq: array[0..2] of Integer;
  LPhysSilencedRole: array[0..2] of Boolean;
  LPhysResults: TPhysicalRoleRenderResults;
  LPbufMaster: array of Single;
  LPbufStems: array[0..5] of array of Single;
  LPbufBlockStart, LPbufBlockLen: array of Int64;
  LPhysCapFrames, LRecFrames, LRecBlocks, LBlockLen, LBlockStart, LCellStart, LCellEnd, LGateF, LNoteEnd: Int64;
  LPhysDeltaScale, LVelScale, LPL, LPR, LGrit01: Double;
  LUserLevels: array[0..5] of Double;
  LReqNote: TMusicalNoteRequest;
  I, J, R, T, LIdx, LChordId, LGatePct, LStepCounter, LFrameIdx, LStemIdx, LBlockIdx: Integer;
  LPartAdaptObj: TJSONObject;
  procedure AppendSummaryPart(const ASeg: String);
  begin
    if Trim(ASeg) = '' then Exit;
    if LVariantSummary <> '' then LVariantSummary := LVariantSummary + ' | ';
    LVariantSummary := LVariantSummary + Trim(ASeg);
  end;

  function HashRawFileBytes(const APath: String): String;
  var
    LS: TFileStream;
    LBuf: RawByteString;
  begin
    Result := '';
    if not FileExists(APath) then Exit;
    LS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      if (LS.Size <= 0) or (LS.Size > 16 * 1024 * 1024) then Exit;
      SetLength(LBuf, Integer(LS.Size));
      LS.ReadBuffer(LBuf[1], Length(LBuf));
      Result := StudioTextHash(LBuf);
    finally
      LS.Free;
    end;
  end;
begin
  Result := nil;
  LParent := nil;
  LRoot := nil;
  LMeta := nil;
  LParentReplayMeta := nil;
  LSettings := nil;
  LReplayMeta := nil;
  LStored := nil;
  LResult := nil;
  LNoteChanges := nil;
  LResources := nil;
  LFile := nil;
  LParentPerfDec := nil;
  LNewPerfDec := nil;
  LInpaintOpObj := nil;
  LRevertSrcJob := nil;
  LRevertSrcMeta := nil;
  LParentPerfStream := nil;
  LOverlayPerfStream := nil;
  LIsRevert := False;
  for I := 0 to 5 do LInpaintParts[I] := False;
  LOutput := nil;
  LReplay := nil;
  LReader := nil;
  LMusicStream := nil;
  LRetainedStyle := nil;
  FillChar(LInstruments, SizeOf(LInstruments), 0);
  FillChar(LDrums, SizeOf(LDrums), 0);
  LAuxCowbellDrum := nil;
  LAuxRimDrum := nil;
  LHatAuxSlot := 2;
  LSnareAuxSlot := 1;
  for I := 0 to 5 do LEnabledParts[I] := True;
  InitPhysicalRoleLedgers(LPhysLedgers);
  InitPhysicalDrumLedger(LPhysDrumLedger, pcStandard);
  LDrumRig := DefaultPhysicalDrumRig;
  LHasCustomDrumRig := False;
  LPhysDrumsMode := 'auto';
  LUsePhysicalStrings := False;
  LUsePhysicalDrums := False;
  LParentPhysDrumsEnabled := False;
  LReusedPhysDrums := False;
  LPhysDrumResult := Default(TPhysicalDrumRenderResult);
  InitRoleToneRigs(LRoleToneRigs);
  LHasAnyToneRig := False;
  LExtraToneTailSec := 0.0;
  for I := 0 to 2 do
  begin
    LPhysOpenIdx[I] := nil;
    LPhysChordSeq[I] := 0;
    LPhysSilencedRole[I] := False;
    LPhysResults[I] := Default(TPhysicalRoleRenderResult);
  end;
  try
    ReportWork(AProgress, 'instrumental_prepare', wuItems, 0, 1);
    LNoteEdit := ARequest.Strings['kind'] = 'instrumental_regenerate';
    LIsRevert := LNoteEdit and (ARequest.Find('revert_edit') <> nil) and
      (ARequest.Find('revert_edit').JSONType = jtObject);
    LNotesChanged := False;
    LParent := ReadStudioInstrumentalParent(ACatalogRoot, ARequest);
    LParentResult := LParent.Objects['results'];
    LRootId := ARequest.Strings['replay_source_job_id'];
    LRootPlan := ARequest.Strings['replay_source_plan_sha256'];
    LRoot := ReadStudioJob(ACatalogRoot, LRootId);
    Need(((LRoot.Strings['kind'] = 'instrumental_generate') or
      (LRoot.Strings['kind'] = 'instrumental_style') or
      (LRoot.Strings['kind'] = 'instrumental_regenerate')) and
      (LRoot.Strings['status'] = 'completed'), 'Saved note source is unavailable');
    LRootResult := LRoot.Objects['results'];
    Need((LRootResult.Strings['plan_sha256'] = LRootPlan) and
      (LRootResult.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved notes differ from the previous track');
    LMetaPath := StudioJobDirectory(ACatalogRoot, LRootId) +
      PathDelim + 'instrumental-stream-completed.json';
    LMeta := ReadStudioJSON(LMetaPath);
    Need((LMeta.Strings['format'] = 'pythian.studio.instrumental.stream.v1') and
      ((StudioTextHash(LMeta.AsJSON) = LRootPlan) or (HashRawFileBytes(LMetaPath) = LRootPlan)),
      'Saved musical plan differs from its completed track');
    Need((LMeta.Arrays['roles'].Count = 3) and (LMeta.Arrays['percussion'].Count = 3),
      'This editor requires the three pitched parts and three drum parts');
    Need((LMeta.Strings['model_sha256'] = LParentResult.Strings['model_sha256']) and
      (LMeta.Objects['decisions'].AsJSON = LParentResult.Objects['decisions'].AsJSON),
      'Saved model or notes differ from the previous track');
    { Saved decision journals store exact per-cell FrameCount at the parent job's
      sample rate. Replay and edit at the parent's recorded clock (48 kHz for new
      jobs, 24 kHz for legacy jobs) so tempo and pitch stay 1:1 exact. }
    LReplayRate := LParentResult.Arrays['outputs'].Objects[0].Integers['sample_rate'];
    Need(IsSupportedStudioInstrumentalRate(LReplayRate),
      'Saved track sample clock is unsupported');
    LSettings := StudioFollowupSoundSettings(LParentResult.Objects['settings'],
      ARequest, LReplayRate);
    LDecisions := LParentResult.Objects['decisions'];
    AdmitStudioInstrumentalOutputFrames(ACatalogRoot, LDecisions.Int64s['music_frames'],
      StudioSoundTailFrames(LSettings, LReplayRate), LReplayRate);

    { Resolve AcousticProfile, Physical Strings, Adaptive Timbre, Harmonic Guard & Part Isolation }
    if LMeta.Find('acoustic_profile') <> nil then
      LAcousticProfile := DecodeStudioAcousticProfile(LMeta.Find('acoustic_profile'))
    else
      LAcousticProfile := DefaultAcousticProfile;
    LGrit01 := IfThen(LAcousticProfile.Valid, LAcousticProfile.Grit01, 0.0);
    LTonic := LSettings.Get('tonic', 0);

    LParentReplayPath := StudioJobDirectory(ACatalogRoot, ARequest.Strings['parent_job_id']) +
      PathDelim + 'instrumental-reperformance.json';
    if FileExists(LParentReplayPath) then
    try
      LParentReplayMeta := ReadStudioJSON(LParentReplayPath);
    except
      FreeAndNil(LParentReplayMeta);
    end;

    LPhysEnabled := False;
    LPhysQuality := pqtStudio;
    LPhysDrumsMode := 'auto';
    LParentPhysDrumsEnabled := False;
    if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) then
    begin
      if LSettings.Objects['multi_graph'].Find('physical_strings') <> nil then
        LPhysEnabled := LSettings.Objects['multi_graph'].Booleans['physical_strings'];
      if LSettings.Objects['multi_graph'].Find('physical_quality') <> nil then
      begin
        LPhysQualStr := LowerCase(Trim(LSettings.Objects['multi_graph'].Strings['physical_quality']));
        if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
        else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
        else LPhysQuality := pqtStudio;
      end;
      if LSettings.Objects['multi_graph'].Find('physical_drums') <> nil then
      begin
        if LSettings.Objects['multi_graph'].Find('physical_drums').JSONType = jtBoolean then
          LPhysDrumsMode := IfThen(LSettings.Objects['multi_graph'].Booleans['physical_drums'], 'on', 'off')
        else
          LPhysDrumsMode := LowerCase(Trim(LSettings.Objects['multi_graph'].Get('physical_drums', 'auto')));
      end;
      if LSettings.Objects['multi_graph'].Find('drum_rig') <> nil then
      begin
        LDrumRig := DecodePhysicalDrumRig(LSettings.Objects['multi_graph'].Find('drum_rig'));
        LHasCustomDrumRig := True;
      end;
    end;
    if (LMeta.Find('physical_modeling') <> nil) and (LMeta.Find('physical_modeling').JSONType = jtObject) then
    begin
      LPhysEnabled := LMeta.Objects['physical_modeling'].Get('enabled', LPhysEnabled);
      LPhysQualStr := LowerCase(Trim(LMeta.Objects['physical_modeling'].Get('quality', 'studio')));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
      if (LMeta.Objects['physical_modeling'].Find('drums') <> nil) and
         (LMeta.Objects['physical_modeling'].Find('drums').JSONType = jtObject) then
      begin
        LParentPhysDrumsEnabled := LMeta.Objects['physical_modeling'].Objects['drums'].Get('enabled', False);
        LPhysDrumsMode := IfThen(LParentPhysDrumsEnabled, 'on', 'off');
      end;
    end;
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('physical_modeling') <> nil) and
       (LParentReplayMeta.Find('physical_modeling').JSONType = jtObject) then
    begin
      LPhysEnabled := LParentReplayMeta.Objects['physical_modeling'].Get('enabled', LPhysEnabled);
      LPhysQualStr := LowerCase(Trim(LParentReplayMeta.Objects['physical_modeling'].Get('quality', 'studio')));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
      if (LParentReplayMeta.Objects['physical_modeling'].Find('drums') <> nil) and
         (LParentReplayMeta.Objects['physical_modeling'].Find('drums').JSONType = jtObject) then
      begin
        LParentPhysDrumsEnabled := LParentReplayMeta.Objects['physical_modeling'].Objects['drums'].Get('enabled', False);
        LPhysDrumsMode := IfThen(LParentPhysDrumsEnabled, 'on', 'off');
      end;
    end;
    LParentPhysEnabled := LPhysEnabled;
    LParentPhysQuality := LPhysQuality;
    if ARequest.Find('physical_strings') <> nil then
      LPhysEnabled := ARequest.Booleans['physical_strings'];
    if ARequest.Find('physical_quality') <> nil then
    begin
      LPhysQualStr := LowerCase(Trim(ARequest.Strings['physical_quality']));
      if LPhysQualStr = 'draft' then LPhysQuality := pqtDraft
      else if LPhysQualStr = 'luthiery' then LPhysQuality := pqtLuthiery
      else LPhysQuality := pqtStudio;
    end;
    if ARequest.Find('physical_drums') <> nil then
    begin
      if ARequest.Find('physical_drums').JSONType = jtBoolean then
        LPhysDrumsMode := IfThen(ARequest.Booleans['physical_drums'], 'on', 'off')
      else
        LPhysDrumsMode := LowerCase(Trim(ARequest.Get('physical_drums', 'auto')));
    end;
    if ARequest.Find('drum_rig') <> nil then
    begin
      LDrumRig := DecodePhysicalDrumRig(ARequest.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end
    else if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('drum_rig') <> nil) then
    begin
      LDrumRig := DecodePhysicalDrumRig(LParentReplayMeta.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end
    else if LMeta.Find('drum_rig') <> nil then
    begin
      LDrumRig := DecodePhysicalDrumRig(LMeta.Find('drum_rig'));
      LHasCustomDrumRig := True;
    end;

    LAdaptEnabled := False;
    LAdaptPct := 0;
    LParentAdaptPct := 0;
    if (LMeta.Find('adaptive_timbre') <> nil) and (LMeta.Find('adaptive_timbre').JSONType = jtObject) then
    begin
      LAdaptEnabled := LMeta.Objects['adaptive_timbre'].Get('enabled', False);
      LParentAdaptPct := LMeta.Objects['adaptive_timbre'].Get('alignment_pct', 0);
      LAdaptPct := LParentAdaptPct;
    end;
    if (LSettings.Find('multi_graph') <> nil) and (LSettings.Find('multi_graph').JSONType = jtObject) then
    begin
      if LSettings.Objects['multi_graph'].Find('adaptive_timbre_enabled') <> nil then
        LAdaptEnabled := LSettings.Objects['multi_graph'].Booleans['adaptive_timbre_enabled'];
      if LSettings.Objects['multi_graph'].Find('adaptive_timbre_pct') <> nil then
        LAdaptPct := Max(0, Min(100, LSettings.Objects['multi_graph'].Integers['adaptive_timbre_pct']));
    end;
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('adaptive_timbre') <> nil) and
       (LParentReplayMeta.Find('adaptive_timbre').JSONType = jtObject) then
    begin
      LAdaptEnabled := LParentReplayMeta.Objects['adaptive_timbre'].Get('enabled', LAdaptEnabled);
      LAdaptPct := LParentReplayMeta.Objects['adaptive_timbre'].Get('alignment_pct', LAdaptPct);
    end;
    if ARequest.Find('adaptive_timbre_enabled') <> nil then
      LAdaptEnabled := ARequest.Booleans['adaptive_timbre_enabled'];
    if ARequest.Find('adaptive_timbre_pct') <> nil then
      LAdaptPct := Max(0, Min(100, ARequest.Integers['adaptive_timbre_pct']));
    if not LAdaptEnabled then LAdaptPct := 0;

    LHarmGuard := False;
    if (LMeta.Find('isolation') <> nil) and (LMeta.Find('isolation').JSONType = jtObject) then
      LHarmGuard := LMeta.Objects['isolation'].Get('harmonic_clash_guard', False);
    if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('harmonic_clash_guard') <> nil) then
      LHarmGuard := LParentReplayMeta.Get('harmonic_clash_guard', LHarmGuard);
    LParentHarmGuard := LHarmGuard;
    if ARequest.Find('harmonic_clash_guard') <> nil then
      LHarmGuard := ARequest.Booleans['harmonic_clash_guard'];

    LAllPartsEnabled := True;
    if (ARequest.Find('enabled_parts') <> nil) and (ARequest.Find('enabled_parts').JSONType = jtArray) and
       (ARequest.Arrays['enabled_parts'].Count = 6) then
    begin
      for I := 0 to 5 do
      begin
        LEnabledParts[I] := ARequest.Arrays['enabled_parts'].Booleans[I];
        if not LEnabledParts[I] then LAllPartsEnabled := False;
      end;
    end;
    if ARequest.Find('tone_rigs') <> nil then
    begin
      ValidateStudioToneRigs(ARequest.Find('tone_rigs'));
      DecodeRoleToneRigs(ARequest.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end
    else if (LParentReplayMeta <> nil) and (LParentReplayMeta.Find('tone_rigs') <> nil) then
    begin
      DecodeRoleToneRigs(LParentReplayMeta.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end
    else if LMeta.Find('tone_rigs') <> nil then
    begin
      DecodeRoleToneRigs(LMeta.Find('tone_rigs'), LRoleToneRigs);
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) then
        begin
          LHasAnyToneRig := True;
          LExtraToneTailSec := Max(LExtraToneTailSec, ToneRigExtraTailSeconds(LRoleToneRigs[I]));
        end;
    end;

    { Preserve parent performed_decisions receipt before LNoteEdit modifies LMeta }
    if (LMeta.Find('performed_decisions') <> nil) and
       (LMeta.Find('performed_decisions').JSONType = jtObject) and
       (LMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LParentPerfDec := TJSONObject(LMeta.Objects['performed_decisions'].Clone);

    { Choose score journal: performed_decisions captures post-production grooves & chords on
      v48+ tracks; legacy tracks fall back seamlessly to decisions! }
    LUsingPerformedJournal := False;
    LScoreReceipt := LDecisions;
    if (not LNoteEdit) and (LParentPerfDec <> nil) then
    begin
      LScoreReceipt := LParentPerfDec;
      LUsingPerformedJournal := True;
    end;

    LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, AProgress);
    ReportWork(AProgress, 'instrumental_plan_begin', wuItems, 0, 1);
    if LNoteEdit then
    begin
      if LIsRevert then
      begin
        LNoteChanges := RevertStudioRetainedNotes(ACatalogRoot, AJobId, LMeta,
          ARequest.Objects['revert_edit'], LFile, AProgress);
        LInpaintStartF := ARequest.Objects['revert_edit'].Int64s['start_frame'];
        LInpaintEndF := ARequest.Objects['revert_edit'].Int64s['end_frame'];
        for I := 0 to 5 do
          LInpaintParts[I] := ARequest.Objects['revert_edit'].Arrays['parts'].Booleans[I];
      end
      else
      begin
        if (LParentResult.Find('style_candidate') <> nil) and
          (LParentResult.Objects['style_candidate'].Get('status', '') = 'ready') then
          LRetainedStyle := DecodeSemanticStyle(ReadStudioStyleBytes(ACatalogRoot,
            LParentResult.Objects['style_candidate'].Strings['sha256'], AProgress), nil, nil, AProgress);
        LNoteChanges := EditStudioRetainedNotes(ACatalogRoot, AJobId, LMeta,
          ARequest.Objects['note_edit'], LFile, AProgress, LRetainedStyle);
        LInpaintStartF := ARequest.Objects['note_edit'].Int64s['start_frame'];
        LInpaintEndF := ARequest.Objects['note_edit'].Int64s['end_frame'];
        for I := 0 to 5 do
          LInpaintParts[I] := ARequest.Objects['note_edit'].Arrays['parts'].Booleans[I];
      end;
      FreeAndNil(LFile);
      LDecisions := LNoteChanges.Objects['decisions'];
      LScoreReceipt := LDecisions;
      LNotesChanged := LNoteChanges.Objects['edit_report'].Int64s['changed_cells'] > 0;

      { If the parent track had a post-production performed_decisions journal, splice ONLY
        the edited/reverted (Parts, [StartFrame..EndFrame)) onto it so untouched tracks and
        bars remain 100% bit-exact performed audio! }
      if LParentPerfDec <> nil then
      begin
        LParentPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LParentPerfDec, AProgress);
        try
          if LIsRevert then
          begin
            LRevSrcId := Trim(ARequest.Objects['revert_edit'].Strings['source_job_id']);
            LRevertSrcJob := ReadStudioJob(ACatalogRoot, LRevSrcId);
            LRevertSrcPerfDec := nil;
            LRevSrcMetaPath := StudioJobDirectory(ACatalogRoot, LRevSrcId) + PathDelim +
              'instrumental-stream-completed.json';
            if FileExists(LRevSrcMetaPath) then
            try
              LRevertSrcMeta := ReadStudioJSON(LRevSrcMetaPath);
              if (LRevertSrcMeta.Find('performed_decisions') <> nil) and
                 (LRevertSrcMeta.Find('performed_decisions').JSONType = jtObject) and
                 (LRevertSrcMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
                LRevertSrcPerfDec := LRevertSrcMeta.Objects['performed_decisions'];
            except
              FreeAndNil(LRevertSrcMeta);
            end;
            if LRevertSrcPerfDec = nil then
              LRevertSrcPerfDec := LRevertSrcJob.Objects['results'].Objects['decisions'];
            LOverlayPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LRevertSrcPerfDec, AProgress);
          end
          else
            LOverlayPerfStream := OpenStudioDecisionJournal(ACatalogRoot, LDecisions, AProgress);

          LNewPerfDec := SpliceStudioDecisionJournal(ACatalogRoot, AJobId, '-performed',
            LParentPerfStream, LOverlayPerfStream, LInpaintParts, LInpaintStartF, LInpaintEndF,
            False, False, LPerfChanged, LPerfActS, LPerfActE, AProgress);
          if LPerfChanged > 0 then LNotesChanged := True;
        finally
          FreeAndNil(LOverlayPerfStream);
          FreeAndNil(LParentPerfStream);
          FreeAndNil(LRevertSrcMeta);
          FreeAndNil(LRevertSrcJob);
        end;
        LScoreReceipt := LNewPerfDec;
        LUsingPerformedJournal := True;
        if LMeta.Find('performed_decisions') <> nil then
          LMeta.Delete('performed_decisions');
        LMeta.Add('performed_decisions', LNewPerfDec.Clone);
      end;

      LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, AProgress);
      LMeta.Delete('decisions');
      LMeta.Add('decisions', LDecisions.Clone);
      LMeta.Delete('settings');
      LMeta.Add('settings', LSettings.Clone);
      LMeta.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
      LMeta.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
      LMeta.Booleans['learning_performed'] := False;
      if LMeta.Find('note_edit') <> nil then LMeta.Delete('note_edit');
      if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
        LMeta.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      if LMeta.Find('revert_edit') <> nil then LMeta.Delete('revert_edit');
      if LIsRevert then
        LMeta.Add('revert_edit', ARequest.Objects['revert_edit'].Clone);
      if LMeta.Find('edit_report') <> nil then LMeta.Delete('edit_report');
      LMeta.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);

      { Build structured inpaint_op provenance record for Git-Blame & version history }
      LInpaintOpObj := TJSONObject.Create;
      LInpaintOpObj.Add('op_kind', IfThen(LIsRevert, 'revert', 'inpaint'));
      LInpaintOpObj.Add('start_frame', LInpaintStartF);
      LInpaintOpObj.Add('end_frame', LInpaintEndF);
      LPartsArrJson := TJSONArray.Create;
      for I := 0 to 5 do LPartsArrJson.Add(LInpaintParts[I]);
      LInpaintOpObj.Add('parts', LPartsArrJson);
      if LIsRevert then
      begin
        LInpaintOpObj.Add('source_rev_job_id', Trim(ARequest.Objects['revert_edit'].Strings['source_job_id']));
        LInpaintOpObj.Add('reverted_job_id', Trim(ARequest.Objects['revert_edit'].Get('reverted_job_id', '')));
        LInpaintOpObj.Add('mode', Trim(ARequest.Objects['revert_edit'].Get('mode', 'edit_part')));
        LInpaintOpObj.Add('seed', Int64(0));
        LInpaintOpObj.Add('harmony', False);
        LInpaintOpObj.Add('rhythm', False);
      end
      else
      begin
        LInpaintOpObj.Add('seed', ARequest.Objects['note_edit'].Int64s['seed']);
        LInpaintOpObj.Add('harmony', ARequest.Objects['note_edit'].Booleans['harmony']);
        LInpaintOpObj.Add('rhythm', ARequest.Objects['note_edit'].Booleans['rhythm']);
      end;
      if (ARequest.Find('inpaint_meta') <> nil) and (ARequest.Find('inpaint_meta').JSONType = jtObject) then
      begin
        LInpaintOpObj.Add('label', Trim(ARequest.Objects['inpaint_meta'].Get('label', '')));
        LInpaintOpObj.Add('start_bar', ARequest.Objects['inpaint_meta'].Get('start_bar', 0));
        LInpaintOpObj.Add('end_bar', ARequest.Objects['inpaint_meta'].Get('end_bar', 0));
        LInpaintOpObj.Add('guidance_summary', Trim(ARequest.Objects['inpaint_meta'].Get('guidance_summary', '')));
      end
      else
      begin
        LInpaintOpObj.Add('label', Trim(ARequest.Get('variant_label', '')));
        LInpaintOpObj.Add('start_bar', 0);
        LInpaintOpObj.Add('end_bar', 0);
        LInpaintOpObj.Add('guidance_summary', '');
      end;
      if LMeta.Find('inpaint_op') <> nil then LMeta.Delete('inpaint_op');
      LMeta.Add('inpaint_op', LInpaintOpObj.Clone);
    end;
    LSound := Default(TMusicalSound);
    LHasSound := LMeta.Find('applied_sound') <> nil;
    if LHasSound then
    begin
      LSound.CutoffHz := LMeta.Objects['applied_sound'].Integers['cutoff_hz'];
      LSound.SustainPercent := LMeta.Objects['applied_sound'].Integers['sustain_percent'];
    end;
    LHasOverrideKit := False;
    LOverrideKit := pcStandard;
    if (ARequest.Find('percussion_kit') <> nil) and (ARequest.Find('percussion_kit').JSONType = jtString) then
    begin
      LKitKey := LowerCase(Trim(ARequest.Strings['percussion_kit']));
      if (LKitKey <> '') and (LKitKey <> 'auto') and TryParsePercussionCharacter(LKitKey, LOverrideKit) then
        LHasOverrideKit := True;
    end;

    LHasPotentialPhysical := False;
    SetLength(LBindings, 6);
    for I := 0 to 2 do
    begin
      Need((LSettings.Find('sound_design') <> nil) or
        (LMeta.Get('instrument_template', '') = 'primary-synth-v1'),
        'Choose full instrument recipes for this saved track');
      LInstIds[I] := Trim(LSettings.Arrays['instruments'].Strings[I]);
      LPhysLedgers[I].DefaultInstrumentId := LInstIds[I];
      LPhysLedgers[I].ToneRig := LRoleToneRigs[I];
      if LAdaptEnabled and (LAdaptPct > 0) then
        LPhysLedgers[I].AdaptiveAlignment01 := LAdaptPct / 100.0
      else
        LPhysLedgers[I].AdaptiveAlignment01 := 0.0;
      if LEnabledParts[I] and TryMapRecipeIdToPhysicalKind(LInstIds[I], LPhysKind) then
        LHasPotentialPhysical := True;
      LInstruments[I] := CreateStudioRecipeInstrument(StudioPlaylistInstrumentZones,
        LInstIds[I], LSound,
        LHasSound and ((LMeta.Objects['applied_sound'].Find('part') = nil) or
          (LMeta.Objects['applied_sound'].Integers['part'] < 0) or
          (LMeta.Objects['applied_sound'].Integers['part'] = I)), LReplayRate,
        LSettings, I);
      LBindings[I].Instrument := LInstruments[I].Instrument;
      LRecipeJSON := EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe);
      if LMeta.Arrays['roles'].Objects[I].Find('instrument_recipe') <> nil then
        LMeta.Arrays['roles'].Objects[I].Delete('instrument_recipe');
      if LSettings.Find('sound_design') <> nil then
        LMeta.Arrays['roles'].Objects[I].Strings['instrument_id'] := 'operator-patch-v1-' +
          HashNativeText(WriteNativeJSON(LRecipeJSON, 262144));
      LMeta.Arrays['roles'].Objects[I].Add('instrument_recipe', LRecipeJSON);
      LBindings[I].Bus := LMeta.Arrays['roles'].Objects[I].Integers['output_bus'];
      LBindings[I].MaximumTones := 128;

      LRow := LMeta.Arrays['percussion'].Objects[I];
      LDrumSettings := DecodeStudioPercussionSettings(LRow, LReplayRate);
      if LHasOverrideKit then
      begin
        LDrumSettings.Character := LOverrideKit;
        if LRow.Find('character') <> nil then
          LRow.Integers['character'] := Ord(LOverrideKit)
        else
          LRow.Add('character', Ord(LOverrideKit));
      end;
      LDrums[I] := TPercussionInstrument.Create(LReplayRate, LDrumSettings);
      LDrumKeys[I] := PercussionKey(LDrumSettings.Kind);
      LBindings[I + 3].Instrument := LDrums[I].Instrument;
      LBindings[I + 3].Bus := LRow.Integers['output_bus'];
      LBindings[I + 3].MaximumTones := 1;
      LBindings[I + 3].GateFrames :=
        SampleFramesFromSeconds(LDrumSettings.GateSeconds, LReplayRate);
    end;

    LOptions := DefaultInstrumentStreamOptions(LScoreReceipt.Int64s['music_frames']);
    LMixRecipe := StudioSoundMix(LSettings, LReplayRate);
    if LExtraToneTailSec > 0.0 then
      LMixRecipe.TailSeconds := Max(LMixRecipe.TailSeconds, Min(8.0, 1.0 + LExtraToneTailSec));
    LResources := StudioInstrumentalOutputEstimateFrames(LOptions.MusicFrames,
      Max(StudioSoundTailFrames(LSettings, LReplayRate),
        SampleFramesFromSeconds(LMixRecipe.TailSeconds, LReplayRate)), LReplayRate);
    LOptions.TailFrames := LResources.Int64s['tail_frames'];
    LOptions.Seed := LMeta.Int64s['seed'];
    LOptions.VoiceLimit := LMeta.Integers['voice_limit'];
    LOptions.WorkLimit := LMeta.Integers['work_limit'];

    { Apply Adaptive Timbre override cleanly onto part buses when enabled }
    if LAdaptEnabled and (LAdaptPct > 0) and
       (LMeta.Find('adaptive_timbre') <> nil) and (LMeta.Find('adaptive_timbre').JSONType = jtObject) and
       (LMeta.Objects['adaptive_timbre'].Find('parts') <> nil) and
       (LMeta.Objects['adaptive_timbre'].Find('parts').JSONType = jtArray) then
    begin
      for I := 0 to Min(2, LMeta.Objects['adaptive_timbre'].Arrays['parts'].Count - 1) do
      begin
        LPartAdaptObj := LMeta.Objects['adaptive_timbre'].Arrays['parts'].Objects[I];
        if LPartAdaptObj <> nil then
        begin
          LPartAdaptObj := TJSONObject(LPartAdaptObj.Clone);
          try
            if LParentAdaptPct > 0 then
              LPartAdaptObj.Add('base_alignment_pct', Double(LParentAdaptPct));
            PrependReplayAdaptiveFx(LMixRecipe.Parts[I].Effects, LPartAdaptObj,
              LAdaptPct / 100.0, LReplayRate);
          finally
            LPartAdaptObj.Free;
          end;
        end;
      end;
    end;

    { Append per-role pedalboard / FX rack onto non-physical/electronic part buses;
      physical string roles receive their exact WDF amp + post-amp pedal chain
      inside RenderPhysicalRoleStemsParallel (now active on Guided Inpaint & Revert too!). }
    LActiveKit := LDrums[0].CopySettings.Character;
    InitPhysicalDrumLedger(LPhysDrumLedger, LActiveKit);
    if LHasCustomDrumRig then
    begin
      LPhysDrumLedger.HasCustomRig := True;
      LPhysDrumLedger.Rig := LDrumRig;
    end;
    LHasAnyDrumEnabled := LEnabledParts[3] or LEnabledParts[4] or LEnabledParts[5];
    LUsePhysicalStrings := LPhysEnabled and LHasPotentialPhysical and
      (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames);
    if LPhysDrumsMode = 'off' then
      LUsePhysicalDrums := False
    else if LPhysDrumsMode = 'on' then
      LUsePhysicalDrums := LHasAnyDrumEnabled and (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames)
    else
      LUsePhysicalDrums := LPhysEnabled and LHasAnyDrumEnabled and
        (LResources.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames);
    LUsePhysicalPath := LUsePhysicalStrings or LUsePhysicalDrums;
    if LHasAnyToneRig then
      for I := 0 to 2 do
        if IsRoleToneRigActive(LRoleToneRigs[I]) and
           (not (LUsePhysicalStrings and TryMapRecipeIdToPhysicalKind(LInstIds[I], LPhysKind))) then
          AppendToneRigEffects(LMixRecipe.Parts[I].Effects, LRoleToneRigs[I], False, LReplayRate);

    for I := 0 to 5 do
    begin
      LUserLevels[I] := 1.0;
      if (LSettings.Find('levels') <> nil) and (LSettings.Find('levels').JSONType = jtArray) and
         (I < LSettings.Arrays['levels'].Count) then
        LUserLevels[I] := Max(0.0, Min(2.0, LSettings.Arrays['levels'].Floats[I] / 100.0));
      if not LEnabledParts[I] then
        LUserLevels[I] := 0.0;
    end;

    LOutput := TStudioInstrumentalOutput.Create(ACatalogRoot, AJobId,
      LReplayRate, LResources.Int64s['frame_count'],
      LSettings.Arrays['levels'], LOptions.Seed, LMixRecipe);

    LUsePhysicalStrings := LUsePhysicalStrings and (not LOutput.MasterOnly);
    LUsePhysicalDrums := LUsePhysicalDrums and (not LOutput.MasterOnly);
    LUsePhysicalPath := LUsePhysicalStrings or LUsePhysicalDrums;
    LUseCustomLoop := LUsePhysicalPath or LHarmGuard or (not LAllPartsEnabled) or LUsingPerformedJournal;
    LPhysAnyRendered := False;

    ReportWork(AProgress, 'instrumental_render', wuFrames, 0, LResources.Int64s['frame_count']);

    if not LUseCustomLoop then
    begin
      LReplay := TMusicDecisionReplay.Create(LFile, LBindings, LOutput.Graph, LOptions);
      while LReplay.ReadOutputs(2048, StudioInstrumentalStemBuses, LMaster, LStems, AProgress) do
      begin
        if Assigned(ACheck) then ACheck;
        LOutput.Append(LMaster, LStems);
        ReportWork(AProgress, 'instrumental_render', wuFrames, LReplay.Position,
          LResources.Int64s['frame_count']);
      end;
      Need((LReplay.State = issCompleted) and (LReplay.CellCount = LScoreReceipt.Int64s['cells']),
        'Saved notes did not complete on their declared cell clock');
    end
    else
    begin
      LReader := TMusicDecisionReader.Create(LFile);
      LMusicStream := TInstrumentMusicStream.Create(LBindings, LOutput.Graph, LOptions);
      LChunk := Default(TMusicDecisionChunk);
      LCellIdx := 0;
      LPrevFrame := nil;
      LStepCounter := 0;

      if LUsePhysicalPath then
      begin
        LPhysCapFrames := Max(Int64(4096), LResources.Int64s['frame_count'] + 4096);
        SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
        for LStemIdx := 0 to 5 do
          SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
        LPbufBlockStart := nil;
        LPbufBlockLen := nil;
        LRecFrames := 0;
        LRecBlocks := 0;
      end;

      while LMusicStream.State = issReady do
      begin
        if Assigned(ACheck) then ACheck;
        if LMusicStream.NeedsInput then
        begin
          if LCellIdx = Length(LChunk.Cells) then
          begin
            if not LReader.TryNext(LChunk, AProgress) then
              raise EAudio.Create('Decision journal ended before the requested music clock');
            LCellIdx := 0;
          end;
          LCurFrame := CopyChordFrame(LChunk.Cells[LCellIdx].Parts);
          if Length(LChunk.Cells[LCellIdx].Gates) > 0 then
            LCurGates := Copy(LChunk.Cells[LCellIdx].Gates)
          else
            LCurGates := nil;

          { 1. Optional Universal Harmonic Consonance Guard (A/B testable on any song!) }
          if LHarmGuard then
            ApplyUniversalHarmonicGuard(LCurFrame, LStepCounter mod 8, LInstIds[1], LGrit01);

          { 2. Selective Part Isolation (mute disabled parts cleanly before synthesis) }
          if not LAllPartsEnabled then
            for R := 0 to Min(5, High(LCurFrame)) do
              if not LEnabledParts[R] then
              begin
                LCurFrame[R].Action := caRest;
                LCurFrame[R].Tones := nil;
                if R <= High(LCurGates) then
                begin
                  LCurGates[R].Mode := mgUnspecified;
                  LCurGates[R].SpanFrames := 0;
                  LCurGates[R].GateFrames := 0;
                end;
              end;

          SanitizeChordFrameTransition(LCurFrame, LPrevFrame);

          { 3. Capture Physical String note ledgers when Physical Strings enabled }
          if LUsePhysicalStrings and (LChunk.Cells[LCellIdx].FrameCount > 0) then
          begin
            LCellStart := LMusicStream.AdmittedFrames;
            LCellEnd := LCellStart + LChunk.Cells[LCellIdx].FrameCount;
            for R := 0 to Min(2, High(LCurFrame)) do
            begin
              if not LEnabledParts[R] then Continue;
              case LCurFrame[R].Action of
                caAttack:
                begin
                  LPhysOpenIdx[R] := nil;
                  if TryMapRecipeIdToPhysicalKind(LInstIds[R], LPhysKind) and (Length(LCurFrame[R].Tones) > 0) then
                  begin
                    LVelScale := 1.0;
                    LGatePct := 100;
                    if R <= High(LChunk.Cells[LCellIdx].Expression) then
                    begin
                      if LChunk.Cells[LCellIdx].Expression[R].VelocityPercent > 0 then
                        LVelScale := LChunk.Cells[LCellIdx].Expression[R].VelocityPercent / 100.0;
                      if LChunk.Cells[LCellIdx].Expression[R].GatePercent > 0 then
                        LGatePct := LChunk.Cells[LCellIdx].Expression[R].GatePercent;
                    end;
                    LGateF := 0;
                    if (R <= High(LCurGates)) and (LCurGates[R].Mode <> mgUnspecified) and
                       (LCurGates[R].GateFrames > 0) then
                      LGateF := LCurGates[R].GateFrames;
                    if (LGateF > 0) and (LGateF < LChunk.Cells[LCellIdx].FrameCount) then
                      LNoteEnd := LCellStart + LGateF
                    else if LGatePct < 100 then
                      LNoteEnd := LCellStart + Max(Int64(1), (LChunk.Cells[LCellIdx].FrameCount * LGatePct) div 100)
                    else
                      LNoteEnd := LCellEnd;
                    if Length(LCurFrame[R].Tones) > 1 then
                    begin
                      Inc(LPhysChordSeq[R]);
                      LChordId := LPhysChordSeq[R];
                    end
                    else
                      LChordId := -1;
                    SetLength(LPhysOpenIdx[R], Length(LCurFrame[R].Tones));
                    for T := 0 to High(LCurFrame[R].Tones) do
                    begin
                      LReqNote := Default(TMusicalNoteRequest);
                      LReqNote.StartFrame := LCellStart;
                      LReqNote.EndFrame := Max(LReqNote.StartFrame + 128, LNoteEnd);
                      LReqNote.MidiNote := LCurFrame[R].Tones[T].Pitch;
                      LReqNote.Velocity01 := Max(0.08, Min(1.0, (LCurFrame[R].Tones[T].Velocity / 127.0) * LVelScale));
                      LReqNote.Staccato01 := Max(0.0, Min(1.0, (100.0 - LGatePct) / 60.0));
                      LReqNote.Expressive01 := Max(0.0, Min(1.0, (LReqNote.Velocity01 - 0.52) / 0.48));
                      LReqNote.ChordGroupId := LChordId;
                      LReqNote.StrumStepFrames := 0;
                      LIdx := LPhysLedgers[R].Count;
                      AppendPhysicalLedgerNote(LPhysLedgers[R], LReqNote, LInstIds[R]);
                      LPhysOpenIdx[R][T] := LIdx;
                    end;
                    LPhysSilencedRole[R] := True;
                    LCurFrame[R].Action := caRest;
                    LCurFrame[R].Tones := nil;
                    if R <= High(LCurGates) then
                    begin
                      LCurGates[R].Mode := mgUnspecified;
                      LCurGates[R].SpanFrames := 0;
                      LCurGates[R].GateFrames := 0;
                    end;
                  end
                  else
                    LPhysSilencedRole[R] := False;
                end;
                caHold:
                begin
                  if LPhysSilencedRole[R] then
                  begin
                    LGateF := 0;
                    if (R <= High(LCurGates)) and (LCurGates[R].Mode <> mgUnspecified) and
                       (LCurGates[R].GateFrames > 0) then
                      LGateF := LCurGates[R].GateFrames;
                    if (LGateF > 0) and (LGateF < LChunk.Cells[LCellIdx].FrameCount) then
                      LNoteEnd := LCellStart + LGateF
                    else
                      LNoteEnd := LCellEnd;
                    for T := 0 to High(LPhysOpenIdx[R]) do
                    begin
                      LIdx := LPhysOpenIdx[R][T];
                      if (LIdx >= 0) and (LIdx < LPhysLedgers[R].Count) then
                        LPhysLedgers[R].Notes[LIdx].Request.EndFrame :=
                          Max(LPhysLedgers[R].Notes[LIdx].Request.EndFrame, LNoteEnd);
                    end;
                    if (LGateF > 0) and (LGateF < LChunk.Cells[LCellIdx].FrameCount) then
                      LPhysOpenIdx[R] := nil;
                    LCurFrame[R].Action := caRest;
                    LCurFrame[R].Tones := nil;
                    if R <= High(LCurGates) then
                    begin
                      LCurGates[R].Mode := mgUnspecified;
                      LCurGates[R].SpanFrames := 0;
                      LCurGates[R].GateFrames := 0;
                    end;
                  end;
                end;
                caRest:
                begin
                  LPhysOpenIdx[R] := nil;
                  LPhysSilencedRole[R] := False;
                end;
              end;
            end;
          end;

          { 3b. Capture Physical Percussion hit ledger when Physical Drums enabled }
          if LUsePhysicalDrums and (LChunk.Cells[LCellIdx].FrameCount > 0) then
          begin
            LCellStart := LMusicStream.AdmittedFrames;
            for R := 3 to Min(5, High(LCurFrame)) do
            begin
              if (not LEnabledParts[R]) or (LCurFrame[R].Action <> caAttack) or
                 (Length(LCurFrame[R].Tones) = 0) then
                Continue;
              LVelScale := 1.0;
              if (R <= High(LChunk.Cells[LCellIdx].Expression)) and
                 (LChunk.Cells[LCellIdx].Expression[R].VelocityPercent > 0) then
                LVelScale := LChunk.Cells[LCellIdx].Expression[R].VelocityPercent / 100.0;
              LDrumVel := Max(1, Min(127, Round(LCurFrame[R].Tones[0].Velocity * LVelScale)));
              if R = 3 then
                LDrumPiece := pkKick
              else if R = 4 then
              begin
                if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkRim) then
                  LDrumPiece := pkRim
                else
                  LDrumPiece := pkSnare;
              end
              else
              begin
                if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkCowbell) then
                  LDrumPiece := pkCowbell
                else if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkRim) then
                  LDrumPiece := pkRim
                else if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkOpenHat) then
                  LDrumPiece := pkOpenHat
                else if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkRide) then
                  LDrumPiece := pkRide
                else if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkClap) then
                  LDrumPiece := pkClap
                else if LCurFrame[R].Tones[0].Pitch = PercussionKey(pkTom) then
                  LDrumPiece := pkTom
                else
                  LDrumPiece := pkClosedHat;
              end;
              LDrumHitInput := Default(TPhysicalDrumHitInput);
              LDrumHitInput.Frame := LCellStart;
              LDrumHitInput.Piece := LDrumPiece;
              LDrumHitInput.Velocity := LDrumVel;
              LDrumHitInput.Kit := LActiveKit;
              LDrumHitInput.BarIndex := LStepCounter div 16;
              LDrumHitInput.StepInBar := LStepCounter mod 16;
              LDrumHitInput.IsFillBar := ((LStepCounter div 16) mod 4 = 3) and ((LStepCounter mod 16) >= 12);
              LDrumHitInput.IsPeakBar := LDrumVel >= 112;
              LDrumHitInput.Seed := Cardinal(LOptions.Seed xor Cardinal(LStepCounter * 2654435761) xor Cardinal(R * 1013904223));
              AppendPhysicalDrumHit(LPhysDrumLedger, LDrumHitInput);
              { Silence legacy synth drum voice so physical percussion owns Parts 3..5 cleanly }
              LCurFrame[R].Action := caRest;
              LCurFrame[R].Tones := nil;
              if R <= High(LCurGates) then
              begin
                LCurGates[R].Mode := mgUnspecified;
                LCurGates[R].SpanFrames := 0;
                LCurGates[R].GateFrames := 0;
              end;
            end;
          end;

          { 4. Dynamic per-step aux percussion routing on Hat/Aux bus (Part 5: 56=Cowbell,
               37=Clave/Rim) & Snare bus (Part 4: 37=Rim) so performed_decisions replay
               matches live TInstrumentalMusicStream cleanly without SelectZones mismatch. }
          if (Length(LCurFrame) > 5) and (LCurFrame[5].Action = caAttack) and
             (Length(LCurFrame[5].Tones) > 0) then
          begin
            if LCurFrame[5].Tones[0].Pitch = PercussionKey(pkCowbell) then
              LDesiredHatSlot := 3
            else if LCurFrame[5].Tones[0].Pitch = PercussionKey(pkRim) then
              LDesiredHatSlot := 4
            else
            begin
              LDesiredHatSlot := 2;
              if LCurFrame[5].Tones[0].Pitch <> LDrumKeys[2] then
                LCurFrame[5].Tones[0].Pitch := LDrumKeys[2];
            end;
          end
          else
            LDesiredHatSlot := 2;
          if LDesiredHatSlot <> LHatAuxSlot then
          begin
            if LDesiredHatSlot = 3 then
            begin
              if LAuxCowbellDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkCowbell, LReplayRate);
                LAuxDrumSettings.Character := LDrums[2].CopySettings.Character;
                LAuxCowbellDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(5, LAuxCowbellDrum.Instrument, LBindings[5].Bus);
            end
            else if LDesiredHatSlot = 4 then
            begin
              if LAuxRimDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkRim, LReplayRate);
                LAuxDrumSettings.Character := LDrums[2].CopySettings.Character;
                LAuxRimDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(5, LAuxRimDrum.Instrument, LBindings[5].Bus);
            end
            else
              LMusicStream.SetBindingTarget(5, LDrums[2].Instrument, LBindings[5].Bus);
            LHatAuxSlot := LDesiredHatSlot;
          end;

          if (Length(LCurFrame) > 4) and (LCurFrame[4].Action = caAttack) and
             (Length(LCurFrame[4].Tones) > 0) then
          begin
            if LCurFrame[4].Tones[0].Pitch = PercussionKey(pkRim) then
              LDesiredSnareSlot := 4
            else
            begin
              LDesiredSnareSlot := 1;
              if LCurFrame[4].Tones[0].Pitch <> LDrumKeys[1] then
                LCurFrame[4].Tones[0].Pitch := LDrumKeys[1];
            end;
          end
          else
            LDesiredSnareSlot := 1;
          if LDesiredSnareSlot <> LSnareAuxSlot then
          begin
            if LDesiredSnareSlot = 4 then
            begin
              if LAuxRimDrum = nil then
              begin
                LAuxDrumSettings := DefaultPercussionSettings(pkRim, LReplayRate);
                LAuxDrumSettings.Character := LDrums[1].CopySettings.Character;
                LAuxRimDrum := TPercussionInstrument.Create(LReplayRate, LAuxDrumSettings);
              end;
              LMusicStream.SetBindingTarget(4, LAuxRimDrum.Instrument, LBindings[4].Bus);
            end
            else
              LMusicStream.SetBindingTarget(4, LDrums[1].Instrument, LBindings[4].Bus);
            LSnareAuxSlot := LDesiredSnareSlot;
          end;

          if (Length(LCurFrame) > 3) and (LCurFrame[3].Action = caAttack) and
             (Length(LCurFrame[3].Tones) > 0) and (LCurFrame[3].Tones[0].Pitch <> LDrumKeys[0]) then
            LCurFrame[3].Tones[0].Pitch := LDrumKeys[0];

          LMusicStream.AdmitFrame(LCurFrame, LChunk.Cells[LCellIdx].FrameCount,
            AProgress, LChunk.Cells[LCellIdx].Expression, LCurGates);
          Inc(LCellIdx);
          Inc(LStepCounter);
        end;

        if not LMusicStream.ReadOutputs(2048, StudioInstrumentalStemBuses, LMaster, LStems, AProgress) then
          Break;

        if not LUsePhysicalPath then
        begin
          LOutput.Append(LMaster, LStems);
          ReportWork(AProgress, 'instrumental_render', wuFrames, LMusicStream.Position,
            LResources.Int64s['frame_count']);
        end
        else
        begin
          LBlockLen := Length(LMaster) div 2;
          if LRecFrames + LBlockLen > LPhysCapFrames then
          begin
            LPhysCapFrames := Max(LPhysCapFrames * 2, LRecFrames + LBlockLen + 4096);
            SetLength(LPbufMaster, SizeInt(LPhysCapFrames) * 2);
            for LStemIdx := 0 to 5 do
              SetLength(LPbufStems[LStemIdx], SizeInt(LPhysCapFrames) * 2);
          end;
          if LRecBlocks >= Length(LPbufBlockStart) then
          begin
            SetLength(LPbufBlockStart, Max(256, Length(LPbufBlockStart) * 2));
            SetLength(LPbufBlockLen, Length(LPbufBlockStart));
          end;
          LPbufBlockStart[LRecBlocks] := LRecFrames;
          LPbufBlockLen[LRecBlocks] := LBlockLen;
          for LFrameIdx := 0 to Integer(LBlockLen) - 1 do
          begin
            LGlobalFrameIdx := LRecFrames + LFrameIdx;
            LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     := Single(LMaster[LFrameIdx * 2]);
            LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] := Single(LMaster[LFrameIdx * 2 + 1]);
            for LStemIdx := 0 to 5 do
            begin
              LPbufStems[LStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := Single(LStems[LStemIdx][LFrameIdx * 2]);
              LPbufStems[LStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := Single(LStems[LStemIdx][LFrameIdx * 2 + 1]);
            end;
          end;
          Inc(LRecFrames, LBlockLen);
          Inc(LRecBlocks);
        end;
      end;

      Need((LMusicStream.State = issCompleted) and (LReader.CellCount = LScoreReceipt.Int64s['cells']),
        'Saved notes did not complete on their declared cell clock');

      if LUsePhysicalPath and (LRecFrames > 0) then
      begin
        if (not LMixRecipe.BypassEffects) and (Length(LMixRecipe.MasterEffects) > 0) then
          LPhysDeltaScale := 0.90
        else if LMixRecipe.StemGain > 1E-6 then
          LPhysDeltaScale := LMixRecipe.MasterGain / LMixRecipe.StemGain
        else
          LPhysDeltaScale := 1.0;

        { [v54-OBS-02] Fast partial-stem physical WAV reuse on Guided Inpaint / Revert:
          when a physical-string role R (0=Bass, 1=Chords, 2=Lead) was NOT edited and
          sound/rig/level/engine settings match parent, stream parent's pre-rendered stem
          WAV directly instead of re-running 15-40 min of physical string simulation! }
        for R := 0 to 2 do
        begin
          LReusedPhysRole[R] := False;
          LOrigLedgerCount[R] := LPhysLedgers[R].Count;
        end;
        LEditHarmOrRhy := (LNoteEdit) and (not LIsRevert) and
          (ARequest.Find('note_edit') <> nil) and
          (ARequest.Objects['note_edit'].Get('harmony', False) or
           ARequest.Objects['note_edit'].Get('rhythm', False));
        LNoAudioOverrides := LNoteEdit and
          (LPhysEnabled = LParentPhysEnabled) and (LPhysQuality = LParentPhysQuality) and
          (LHarmGuard = LParentHarmGuard) and
          (ARequest.Find('instruments') = nil) and (ARequest.Find('tone_rigs') = nil) and
          (ARequest.Find('levels') = nil) and (ARequest.Find('enabled_parts') = nil) and
          (ARequest.Find('adaptive_timbre_enabled') = nil) and (ARequest.Find('adaptive_timbre_pct') = nil) and
          (ARequest.Find('sound_design') = nil) and (ARequest.Find('percussion_kit') = nil);
        if LNoAudioOverrides and (not LEditHarmOrRhy) then
        begin
          for R := 0 to 2 do
          begin
            if (LPhysLedgers[R].Count > 0) and (not LInpaintParts[R]) then
            begin
              LReuseStream := nil;
              LReuseReader := nil;
              try
                LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                  ARequest.Strings['parent_job_id'], R, LReuseHash);
                LReuseReader := TWaveFrameReader.Create(LReuseStream);
                if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                   (LReuseReader.FrameCount = LRecFrames) then
                begin
                  LReusePos := 0;
                  LReuseRem := LRecFrames;
                  LReuseSumSq := 0.0;
                  LReusePeak := 0.0;
                  while LReuseRem > 0 do
                  begin
                    if Assigned(ACheck) then ACheck;
                    LReuseRead := Min(Int64(8192), LReuseRem);
                    LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                    try
                      for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                      begin
                        LGlobalFrameIdx := LReusePos + LFrameIdx;
                        LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                        LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                        LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     + Single(LPL);
                        LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] + Single(LPR);
                        LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       + Single(LPL * LPhysDeltaScale);
                        LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   + Single(LPR * LPhysDeltaScale);
                        LReuseSumSq := LReuseSumSq + 0.5 * (LPL * LPL + LPR * LPR);
                        if Abs(LPL) > LReusePeak then LReusePeak := Abs(LPL);
                        if Abs(LPR) > LReusePeak then LReusePeak := Abs(LPR);
                      end;
                    finally
                      LReuseClip.Free;
                    end;
                    Inc(LReusePos, LReuseRead);
                    Dec(LReuseRem, LReuseRead);
                  end;
                  LReusedPhysRole[R] := True;
                  LPhysLedgers[R].Count := 0;
                  LPhysLedgers[R].HasPhysicalNotes := False;
                  LPhysLedgers[R].Notes := nil;
                  LPhysAnyRendered := True;
                  LReusedResults[R] := Default(TPhysicalRoleRenderResult);
                  LReusedResults[R].RoleIndex := R;
                  LReusedResults[R].Active := True;
                  LReusedResults[R].NoteCount := LOrigLedgerCount[R];
                  LReusedResults[R].RigCount := 1;
                  LReusedResults[R].RmsLevel := Sqrt(LReuseSumSq / Max(1.0, Double(LRecFrames)));
                  LReusedResults[R].PeakLevel := LReusePeak;
                  LReusedResults[R].Summary := LInstIds[R] + ' (reused from parent)';
                  LPhysResults[R] := LReusedResults[R];
                end;
              except
                { On any mismatch or missing parent stem, fall back cleanly to fresh simulation }
              end;
              LReuseReader.Free;
              LReuseStream.Free;
            end
            else if (LPhysLedgers[R].Count > 0) and LInpaintParts[R] and
                    (LInpaintEndF > LInpaintStartF) and
                    ((LInpaintEndF - LInpaintStartF) < (LRecFrames div 3)) then
            begin
              { [v58] Fast surgical window-splice physical simulation:
                When only a short slice (<1/3 track, e.g. 1..16 bars) of role R was
                reverted or inpainted with identical rigs/levels, stream parent's stem WAV,
                simulate ONLY [editStart - 2s .. editEnd + 3s], and crossfade seamlessly
                over 25 ms (15-35x faster than full-song 96 kHz re-simulation!). }
              LReuseStream := nil;
              LReuseReader := nil;
              try
                LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                  ARequest.Strings['parent_job_id'], R, LReuseHash);
                LReuseReader := TWaveFrameReader.Create(LReuseStream);
                if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                   (LReuseReader.FrameCount = LRecFrames) then
                begin
                  LSplicePre := Int64(LReplayRate) * 2;
                  LSplicePost := Int64(LReplayRate) * 3;
                  LWinStart := Max(Int64(0), LInpaintStartF - LSplicePre);
                  LWinEnd := Min(LRecFrames, LInpaintEndF + LSplicePost);
                  LWinFrames := LWinEnd - LWinStart;
                  LXfadeFrames := Min(LWinFrames div 4, Int64(Max(64, LReplayRate div 40)));

                  LSliceLedger := Default(TPhysicalRoleLedger);
                  LSliceLedger.RoleIndex := R;
                  LSliceLedger.DefaultInstrumentId := LPhysLedgers[R].DefaultInstrumentId;
                  LSliceLedger.ToneRig := LPhysLedgers[R].ToneRig;
                  LSliceLedger.AdaptiveAlignment01 := LPhysLedgers[R].AdaptiveAlignment01;
                  for LSliceNoteIdx := 0 to LPhysLedgers[R].Count - 1 do
                  begin
                    LNoteS := LPhysLedgers[R].Notes[LSliceNoteIdx].Request.StartFrame;
                    LNoteE := LPhysLedgers[R].Notes[LSliceNoteIdx].Request.EndFrame;
                    if (LNoteE >= LWinStart) and (LNoteS < LWinEnd) then
                    begin
                      LSliceNote := LPhysLedgers[R].Notes[LSliceNoteIdx].Request;
                      LSliceNote.StartFrame := Max(Int64(0), LNoteS - LWinStart);
                      LSliceNote.EndFrame := Max(LSliceNote.StartFrame + 1, Min(LWinFrames, LNoteE - LWinStart));
                      AppendPhysicalLedgerNote(LSliceLedger, LSliceNote,
                        LPhysLedgers[R].Notes[LSliceNoteIdx].InstrumentId);
                    end;
                  end;

                  LSliceResult := Default(TPhysicalRoleRenderResult);
                  if LSliceLedger.Count > 0 then
                    RenderPhysicalRoleStem(LSliceLedger, LReplayRate, LWinFrames,
                      LPhysQuality, LAcousticProfile, LTonic, LOptions.Seed, LSliceResult,
                      TPhysicalRenderCheck(ACheck))
                  else
                  begin
                    { Window edited to pure rest -> splice clean silence into edited span }
                    LSliceResult.Active := True;
                    SetLength(LSliceResult.Samples, SizeInt(LWinFrames) * 2);
                  end;

                  if LSliceResult.Active and (Length(LSliceResult.Samples) >= SizeInt(LWinFrames) * 2) then
                  begin
                    LReusePos := 0;
                    LReuseRem := LRecFrames;
                    LReuseSumSq := 0.0;
                    LReusePeak := 0.0;
                    while LReuseRem > 0 do
                    begin
                      if Assigned(ACheck) then ACheck;
                      LReuseRead := Min(Int64(8192), LReuseRem);
                      LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                      try
                        for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                        begin
                          LGlobalFrameIdx := LReusePos + LFrameIdx;
                          LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                          LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                          if (LGlobalFrameIdx >= Max(LWinStart, LInpaintStartF - LXfadeFrames)) and (LGlobalFrameIdx < LWinEnd) then
                          begin
                            LWinBlend := 1.0;
                            if (LInpaintStartF > LXfadeFrames) and (LGlobalFrameIdx < LInpaintStartF) then
                              LWinBlend := 0.5 - 0.5 * Cos(Pi * Double(LGlobalFrameIdx - (LInpaintStartF - LXfadeFrames)) / Double(Max(1, LXfadeFrames)))
                            else if (LWinEnd < LRecFrames) and (LGlobalFrameIdx >= LWinEnd - LXfadeFrames) then
                              LWinBlend := 0.5 - 0.5 * Cos(Pi * Double(LWinEnd - 1 - LGlobalFrameIdx) / Double(Max(1, LXfadeFrames)));
                            LSrcL := Double(LSliceResult.Samples[SizeInt(LGlobalFrameIdx - LWinStart) * 2]) * LUserLevels[R];
                            LSrcR := Double(LSliceResult.Samples[SizeInt(LGlobalFrameIdx - LWinStart) * 2 + 1]) * LUserLevels[R];
                            LPL := LPL * (1.0 - LWinBlend) + LSrcL * LWinBlend;
                            LPR := LPR * (1.0 - LWinBlend) + LSrcR * LWinBlend;
                          end;
                          LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     + Single(LPL);
                          LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] + Single(LPR);
                          LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       + Single(LPL * LPhysDeltaScale);
                          LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   + Single(LPR * LPhysDeltaScale);
                          LReuseSumSq := LReuseSumSq + 0.5 * (LPL * LPL + LPR * LPR);
                          if Abs(LPL) > LReusePeak then LReusePeak := Abs(LPL);
                          if Abs(LPR) > LReusePeak then LReusePeak := Abs(LPR);
                        end;
                      finally
                        LReuseClip.Free;
                      end;
                      Inc(LReusePos, LReuseRead);
                      Dec(LReuseRem, LReuseRead);
                    end;
                    LSliceResult.Samples := nil;
                    LReusedPhysRole[R] := True;
                    LPhysLedgers[R].Count := 0;
                    LPhysLedgers[R].HasPhysicalNotes := False;
                    LPhysLedgers[R].Notes := nil;
                    LPhysAnyRendered := True;
                    LReusedResults[R] := Default(TPhysicalRoleRenderResult);
                    LReusedResults[R].RoleIndex := R;
                    LReusedResults[R].Active := True;
                    LReusedResults[R].NoteCount := LOrigLedgerCount[R];
                    LReusedResults[R].RigCount := 1;
                    LReusedResults[R].RmsLevel := Sqrt(LReuseSumSq / Max(1.0, Double(LRecFrames)));
                    LReusedResults[R].PeakLevel := LReusePeak;
                    LReusedResults[R].Summary := LInstIds[R] + ' (window-spliced from parent)';
                    LPhysResults[R] := LReusedResults[R];
                  end;
                end;
              except
                { Fall back cleanly to full physical simulation if parent stem differs }
              end;
              LReuseReader.Free;
              LReuseStream.Free;
            end;
          end;
        end;

        if (LPhysLedgers[0].Count > 0) or (LPhysLedgers[1].Count > 0) or (LPhysLedgers[2].Count > 0) then
        begin
          RenderPhysicalRoleStemsParallel(LPhysLedgers, LReplayRate, LRecFrames,
            LPhysQuality, LAcousticProfile, LTonic, LOptions.Seed, LPhysResults,
            TPhysicalRenderCheck(ACheck), AProgress);

          for R := 0 to 2 do
            if LReusedPhysRole[R] then
              LPhysResults[R] := LReusedResults[R]
            else if LPhysResults[R].Active and
               (Length(LPhysResults[R].Samples) >= SizeInt(LRecFrames) * 2) then
            begin
              LPhysAnyRendered := True;
              for LGlobalFrameIdx := 0 to LRecFrames - 1 do
              begin
                LPL := Double(LPhysResults[R].Samples[SizeInt(LGlobalFrameIdx) * 2]) * LUserLevels[R];
                LPR := Double(LPhysResults[R].Samples[SizeInt(LGlobalFrameIdx) * 2 + 1]) * LUserLevels[R];
                LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2]     + Single(LPL);
                LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[R][SizeInt(LGlobalFrameIdx) * 2 + 1] + Single(LPR);
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]       + Single(LPL * LPhysDeltaScale);
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]   + Single(LPR * LPhysDeltaScale);
              end;
              LPhysResults[R].Samples := nil;
            end;
        end;

        { [v57] Fast partial-stem reuse or fresh simulation for Physical Drums (Parts 3..5) }
        LReusedPhysDrums := False;
        LOrigDrumHitCount := LPhysDrumLedger.Count;
        if LUsePhysicalDrums and (LOrigDrumHitCount > 0) and LNoAudioOverrides and (not LEditHarmOrRhy) and
           (LUsePhysicalDrums = LParentPhysDrumsEnabled) and
           (ARequest.Find('physical_drums') = nil) and (ARequest.Find('drum_rig') = nil) and
           (not LInpaintParts[3]) and (not LInpaintParts[4]) and (not LInpaintParts[5]) then
        begin
          LReusedPhysDrums := True;
          for LDrumStemIdx := 0 to 2 do
          begin
            LReuseStream := nil;
            LReuseReader := nil;
            try
              LReuseStream := OpenStudioInstrumentalAudio(ACatalogRoot,
                ARequest.Strings['parent_job_id'], 3 + LDrumStemIdx, LReuseHash);
              LReuseReader := TWaveFrameReader.Create(LReuseStream);
              if (LReuseReader.SampleRate = LReplayRate) and (LReuseReader.Channels = 2) and
                 (LReuseReader.FrameCount = LRecFrames) then
              begin
                LReusePos := 0;
                LReuseRem := LRecFrames;
                while LReuseRem > 0 do
                begin
                  if Assigned(ACheck) then ACheck;
                  LReuseRead := Min(Int64(8192), LReuseRem);
                  LReuseClip := LReuseReader.ReadClip(LReusePos, Integer(LReuseRead));
                  try
                    for LFrameIdx := 0 to LReuseClip.FrameCount - 1 do
                    begin
                      LGlobalFrameIdx := LReusePos + LFrameIdx;
                      LPL := LReuseClip.SampleAt(LFrameIdx, 0);
                      LPR := LReuseClip.SampleAt(LFrameIdx, 1);
                      LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     + Single(LPL);
                      LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] + Single(LPR);
                      LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      + Single(LPL * LPhysDeltaScale);
                      LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  + Single(LPR * LPhysDeltaScale);
                    end;
                  finally
                    LReuseClip.Free;
                  end;
                  Inc(LReusePos, LReuseRead);
                  Dec(LReuseRem, LReuseRead);
                end;
              end
              else
                LReusedPhysDrums := False;
            except
              LReusedPhysDrums := False;
            end;
            LReuseReader.Free;
            LReuseStream.Free;
            if not LReusedPhysDrums then Break;
          end;
          if LReusedPhysDrums then
          begin
            LPhysAnyRendered := True;
            LPhysDrumResult := Default(TPhysicalDrumRenderResult);
            LPhysDrumResult.Active := True;
            LPhysDrumResult.EngineMode := PhysicalDrumEngineModeForKit(LActiveKit);
            LPhysDrumResult.KitCharacter := LActiveKit;
            LPhysDrumResult.HitCount := LOrigDrumHitCount;
            case LPhysQuality of
              pqtDraft:    LPhysDrumResult.SimRateHz := LReplayRate;
              pqtLuthiery: LPhysDrumResult.SimRateHz := LReplayRate * 4;
            else           LPhysDrumResult.SimRateHz := LReplayRate * 2;
            end;
            LPhysDrumResult.HumanFeelPct := Round(IfThen(LHasCustomDrumRig, LDrumRig.Performer.HumanFeel01, 0.65) * 100);
            LPhysDrumResult.Summary := PercussionCharacterKey(LActiveKit) + ' (reused from parent)';
          end
          else
          begin
            { Reset any partial reused drum buffer before falling back cleanly to fresh simulation }
            for LDrumStemIdx := 0 to 2 do
              for LGlobalFrameIdx := 0 to LRecFrames - 1 do
              begin
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]     - LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     * Single(LPhysDeltaScale);
                LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1] - LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] * Single(LPhysDeltaScale);
                LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := 0.0;
                LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := 0.0;
              end;
          end;
        end;

        if LUsePhysicalDrums and (not LReusedPhysDrums) and (LPhysDrumLedger.Count > 0) then
        begin
          RenderPhysicalDrumStems(LPhysDrumLedger, LReplayRate, LRecFrames,
            LPhysQuality, LAcousticProfile, Cardinal(LOptions.Seed xor $57D00),
            LPhysDrumResult, TPhysicalRenderCheck(ACheck), AProgress);
          if LPhysDrumResult.Active then
          begin
            LPhysAnyRendered := True;
            for LDrumStemIdx := 0 to 2 do
            begin
              if Length(LPhysDrumResult.Stems[LDrumStemIdx]) >= SizeInt(LRecFrames) * 2 then
              begin
                for LGlobalFrameIdx := 0 to LRecFrames - 1 do
                begin
                  LPL := Double(LPhysDrumResult.Stems[LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]) * LUserLevels[3 + LDrumStemIdx];
                  LPR := Double(LPhysDrumResult.Stems[LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1]) * LUserLevels[3 + LDrumStemIdx];
                  LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2]     + Single(LPL);
                  LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] := LPbufStems[3 + LDrumStemIdx][SizeInt(LGlobalFrameIdx) * 2 + 1] + Single(LPR);
                  LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2]                      + Single(LPL * LPhysDeltaScale);
                  LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  := LPbufMaster[SizeInt(LGlobalFrameIdx) * 2 + 1]                  + Single(LPR * LPhysDeltaScale);
                end;
                LPhysDrumResult.Stems[LDrumStemIdx] := nil;
              end;
            end;
          end;
        end;

        LStems := nil;
        SetLength(LStems, 6);
        for LBlockIdx := 0 to LRecBlocks - 1 do
        begin
          if Assigned(ACheck) then ACheck;
          LBlockStart := LPbufBlockStart[LBlockIdx];
          LBlockLen := LPbufBlockLen[LBlockIdx];
          if LBlockLen <= 0 then Continue;
          SetLength(LMaster, Integer(LBlockLen) * 2);
          for LStemIdx := 0 to 5 do SetLength(LStems[LStemIdx], Integer(LBlockLen) * 2);
          for LFrameIdx := 0 to Integer(LBlockLen) - 1 do
          begin
            LMaster[LFrameIdx * 2]     := LPbufMaster[(SizeInt(LBlockStart) + LFrameIdx) * 2];
            LMaster[LFrameIdx * 2 + 1] := LPbufMaster[(SizeInt(LBlockStart) + LFrameIdx) * 2 + 1];
            for LStemIdx := 0 to 5 do
            begin
              LStems[LStemIdx][LFrameIdx * 2]     := LPbufStems[LStemIdx][(SizeInt(LBlockStart) + LFrameIdx) * 2];
              LStems[LStemIdx][LFrameIdx * 2 + 1] := LPbufStems[LStemIdx][(SizeInt(LBlockStart) + LFrameIdx) * 2 + 1];
            end;
          end;
          LOutput.Append(LMaster, LStems);
          ReportWork(AProgress, 'instrumental_render', wuFrames, LBlockStart + LBlockLen, LRecFrames);
        end;
        LPbufMaster := nil;
        for LStemIdx := 0 to 5 do LPbufStems[LStemIdx] := nil;
      end;
    end;

    { Build concise human-readable variant summary for Stage parent->child comparison }
    LVariantSummary := '';
    LCustomLabel := Trim(ARequest.Get('variant_label', ''));
    if LCustomLabel <> '' then AppendSummaryPart(LCustomLabel);
    if not LNoteEdit then
    begin
      if ARequest.Find('physical_strings') <> nil then
      begin
        if not LPhysEnabled then
          AppendSummaryPart('Physical: Off (Synth)')
        else case LPhysQuality of
          pqtDraft:    AppendSummaryPart('Physical: Draft 48k');
          pqtLuthiery: AppendSummaryPart('Physical: Luthiery 192k');
        else           AppendSummaryPart('Physical: Studio 96k');
        end;
      end
      else if ARequest.Find('physical_quality') <> nil then
      begin
        case LPhysQuality of
          pqtDraft:    AppendSummaryPart('Draft 48k');
          pqtLuthiery: AppendSummaryPart('Luthiery 192k');
        else           AppendSummaryPart('Studio 96k');
        end;
      end;
      if ARequest.Find('harmonic_clash_guard') <> nil then
        AppendSummaryPart(IfThen(LHarmGuard, 'Harmonic Guard: On', 'Harmonic Guard: Off'));
      if (ARequest.Find('adaptive_timbre_enabled') <> nil) or (ARequest.Find('adaptive_timbre_pct') <> nil) then
        AppendSummaryPart(IfThen(LAdaptEnabled and (LAdaptPct > 0), 'Adapt: ' + IntToStr(LAdaptPct) + '%', 'Adapt: Off'));
      LPartsSum := BuildPartsSummary(LEnabledParts);
      if LPartsSum <> '' then AppendSummaryPart(LPartsSum);
      if ARequest.Find('instruments') <> nil then
      begin
        for I := 0 to 2 do
          if (I < LParentResult.Objects['settings'].Arrays['instruments'].Count) and
             (LInstIds[I] <> LParentResult.Objects['settings'].Arrays['instruments'].Strings[I]) then
            AppendSummaryPart(LInstIds[I]);
      end;
      if LHasOverrideKit then AppendSummaryPart('Kit: ' + LKitKey);
      if ARequest.Find('physical_drums') <> nil then
        AppendSummaryPart(IfThen(LUsePhysicalDrums, 'Phys Drums: On', 'Phys Drums: Off (Synth)'));
      if LHasCustomDrumRig then
      begin
        LDrumRigSum := StudioDrumRigSummary(LDrumRig);
        if LDrumRigSum <> '' then AppendSummaryPart(LDrumRigSum);
      end;
      if ARequest.Find('levels') <> nil then AppendSummaryPart('Mix Levels');
      if LHasAnyToneRig then
      begin
        LToneSum := StudioToneRigsSummary(LRoleToneRigs);
        if LToneSum <> '' then AppendSummaryPart(LToneSum);
      end;
      if LVariantSummary = '' then AppendSummaryPart('Re-Render WAV');
    end
    else
    begin
      LInpaintPartsSum := '';
      for I := 0 to 5 do
        if LInpaintParts[I] then
        begin
          if LInpaintPartsSum <> '' then LInpaintPartsSum := LInpaintPartsSum + '+';
          case I of
            0: LInpaintPartsSum := LInpaintPartsSum + 'Bass';
            1: LInpaintPartsSum := LInpaintPartsSum + 'Chords';
            2: LInpaintPartsSum := LInpaintPartsSum + 'Lead';
            3: LInpaintPartsSum := LInpaintPartsSum + 'Kick';
            4: LInpaintPartsSum := LInpaintPartsSum + 'Snare';
            5: LInpaintPartsSum := LInpaintPartsSum + 'Hat';
          end;
        end;
      if LVariantSummary = '' then
      begin
        if LIsRevert then
          AppendSummaryPart('Revert ' + IfThen(LInpaintPartsSum <> '', LInpaintPartsSum, 'Passage'))
        else
          AppendSummaryPart('Inpaint ' + IfThen(LInpaintPartsSum <> '', LInpaintPartsSum, 'Passage'));
      end;
      if (LInpaintOpObj <> nil) and (LInpaintOpObj.Get('end_bar', 0) >= LInpaintOpObj.Get('start_bar', 0)) and
         ((LInpaintOpObj.Get('start_bar', 0) > 0) or (LInpaintOpObj.Get('end_bar', 0) > 0)) then
        AppendSummaryPart('Bars ' + IntToStr(LInpaintOpObj.Get('start_bar', 0) + 1) + '-' +
          IntToStr(LInpaintOpObj.Get('end_bar', 0) + 1));
    end;

    ReportWork(AProgress, 'instrumental_save', wuItems, 0, 1);
    LStored := LOutput.Finish(AProgress);
    if LNoteEdit then
    begin
      LMeta.Int64s['frame_count'] := LResources.Int64s['frame_count'];
      LMeta.Int64s['tail_frames'] := LResources.Int64s['tail_frames'];
      if (LSettings.Find('sound_design') <> nil) and (LMeta.Find('applied_sound') <> nil) then
        LMeta.Delete('applied_sound');
      { [v56 MCP-CW-05] Always persist the child's actual physical_modeling and
        adaptive_timbre settings onto LMeta so reperform->inpaint children never
        drift back to the root job's original settings! }
      begin
        case LPhysQuality of
          pqtDraft:    begin LPhysQualStr := 'draft';    LPhysSimRate := LReplayRate; end;
          pqtLuthiery: begin LPhysQualStr := 'luthiery'; LPhysSimRate := LReplayRate * 4; end;
        else           begin LPhysQualStr := 'studio';   LPhysSimRate := LReplayRate * 2; end;
        end;
        LPhysMeta := TJSONObject.Create;
        LPhysMeta.Add('enabled', LPhysEnabled);
        LPhysMeta.Add('active', LPhysAnyRendered);
        LPhysMeta.Add('quality', LPhysQualStr);
        LPhysMeta.Add('sim_rate_hz', LPhysSimRate);
        LPhysRolesArr := TJSONArray.Create;
        for R := 0 to 2 do
          if LPhysResults[R].Active then
          begin
            LPhysRoleJson := TJSONObject.Create;
            if R = 0 then LPhysRoleJson.Add('role', 'bass')
            else if R = 1 then LPhysRoleJson.Add('role', 'harmony-voice')
            else LPhysRoleJson.Add('role', 'lead');
            LPhysRoleJson.Add('notes', LPhysResults[R].NoteCount);
            LPhysRoleJson.Add('rigs', LPhysResults[R].RigCount);
            LPhysRoleJson.Add('rms', Round(LPhysResults[R].RmsLevel * 10000) / 10000);
            LPhysRoleJson.Add('peak', Round(LPhysResults[R].PeakLevel * 10000) / 10000);
            LPhysRoleJson.Add('instruments', LPhysResults[R].Summary);
            LPhysRolesArr.Add(LPhysRoleJson);
          end;
        LPhysMeta.Add('roles', LPhysRolesArr);
        LPhysDrumJson := TJSONObject.Create;
        LPhysDrumJson.Add('enabled', LUsePhysicalDrums);
        LPhysDrumJson.Add('active', LPhysDrumResult.Active);
        if LPhysDrumResult.Active then
        begin
          LPhysDrumJson.Add('engine_mode', LPhysDrumResult.EngineMode);
          LPhysDrumJson.Add('kit', PercussionCharacterKey(LPhysDrumResult.KitCharacter));
          LPhysDrumJson.Add('hits', LPhysDrumResult.HitCount);
          LPhysDrumJson.Add('sim_rate_hz', LPhysDrumResult.SimRateHz);
          LPhysDrumJson.Add('human_feel_pct', LPhysDrumResult.HumanFeelPct);
          LPhysDrumJson.Add('summary', LPhysDrumResult.Summary);
        end;
        LPhysMeta.Add('drums', LPhysDrumJson);
        if LMeta.Find('physical_modeling') <> nil then LMeta.Delete('physical_modeling');
        LMeta.Add('physical_modeling', LPhysMeta);
        if LHasCustomDrumRig then
        begin
          if LMeta.Find('drum_rig') <> nil then LMeta.Delete('drum_rig');
          LMeta.Add('drum_rig', EncodePhysicalDrumRig(LDrumRig));
        end;
      end;
      LAdaptObj := TJSONObject.Create;
      LAdaptObj.Add('enabled', LAdaptEnabled and (LAdaptPct > 0));
      LAdaptObj.Add('alignment_pct', LAdaptPct);
      if LMeta.Find('adaptive_timbre') <> nil then LMeta.Delete('adaptive_timbre');
      LMeta.Add('adaptive_timbre', LAdaptObj);
      if LHasAnyToneRig then
      begin
        if LMeta.Find('tone_rigs') <> nil then LMeta.Delete('tone_rigs');
        LMeta.Add('tone_rigs', EncodeRoleToneRigs(LRoleToneRigs));
      end;
      if LHarmGuard or (ARequest.Find('harmonic_clash_guard') <> nil) then
      begin
        if (LMeta.Find('isolation') = nil) or (LMeta.Find('isolation').JSONType <> jtObject) then
          LMeta.Add('isolation', TJSONObject.Create);
        if LMeta.Objects['isolation'].Find('harmonic_clash_guard') <> nil then
          LMeta.Objects['isolation'].Booleans['harmonic_clash_guard'] := LHarmGuard
        else
          LMeta.Objects['isolation'].Add('harmonic_clash_guard', LHarmGuard);
      end;
      LPlanHash := StudioTextHash(LMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-stream-completed.json', LMeta);
      LRootId := AJobId;
      LRootPlan := LPlanHash;
    end
    else
    begin
      LReplayMeta := TJSONObject.Create(['format', 'pythian.studio.reperformance.v1',
        'parent_job_id', ARequest.Strings['parent_job_id'],
        'parent_plan_sha256', ARequest.Strings['parent_plan_sha256'],
        'replay_source_job_id', LRootId, 'replay_source_plan_sha256', LRootPlan,
        'model_sha256', LParentResult.Strings['model_sha256'],
        'seed', Int64(LOptions.Seed), 'learning_performed', False, 'notes_changed', False,
        'used_performed_journal', LUsingPerformedJournal,
        'harmonic_clash_guard', LHarmGuard,
        'variant_summary', LVariantSummary,
        'math_target', {$I %FPCTARGETCPU%} + '-' + {$I %FPCTARGETOS%} + '/FPC' + {$I %FPCVERSION%}]);
      LReplayMeta.Add('settings', LSettings.Clone);
      if (ARequest.Find('orchestration_mode') <> nil) and (ARequest.Find('orchestration_mode').JSONType = jtString) then
        LReplayMeta.Add('orchestration_mode', ARequest.Strings['orchestration_mode']);
      if (ARequest.Find('aux_percussion') <> nil) and (ARequest.Find('aux_percussion').JSONType = jtString) then
        LReplayMeta.Add('aux_percussion', ARequest.Strings['aux_percussion']);
      LEnabledArr := TJSONArray.Create;
      for I := 0 to 5 do LEnabledArr.Add(LEnabledParts[I]);
      LReplayMeta.Add('enabled_parts', LEnabledArr);
      if LHasAnyToneRig then
        LReplayMeta.Add('tone_rigs', EncodeRoleToneRigs(LRoleToneRigs));

      case LPhysQuality of
        pqtDraft:    begin LPhysQualStr := 'draft';    LPhysSimRate := LReplayRate; end;
        pqtLuthiery: begin LPhysQualStr := 'luthiery'; LPhysSimRate := LReplayRate * 4; end;
      else           begin LPhysQualStr := 'studio';   LPhysSimRate := LReplayRate * 2; end;
      end;
      LPhysMeta := TJSONObject.Create;
      LPhysMeta.Add('enabled', LPhysEnabled);
      LPhysMeta.Add('active', LPhysAnyRendered);
      LPhysMeta.Add('quality', LPhysQualStr);
      LPhysMeta.Add('sim_rate_hz', LPhysSimRate);
      LPhysRolesArr := TJSONArray.Create;
      for R := 0 to 2 do
        if LPhysResults[R].Active then
        begin
          LPhysRoleJson := TJSONObject.Create;
          if R = 0 then LPhysRoleJson.Add('role', 'bass')
          else if R = 1 then LPhysRoleJson.Add('role', 'harmony-voice')
          else LPhysRoleJson.Add('role', 'lead');
          LPhysRoleJson.Add('notes', LPhysResults[R].NoteCount);
          LPhysRoleJson.Add('rigs', LPhysResults[R].RigCount);
          LPhysRoleJson.Add('rms', Round(LPhysResults[R].RmsLevel * 10000) / 10000);
          LPhysRoleJson.Add('peak', Round(LPhysResults[R].PeakLevel * 10000) / 10000);
          LPhysRoleJson.Add('instruments', LPhysResults[R].Summary);
          LPhysRolesArr.Add(LPhysRoleJson);
        end;
      LPhysMeta.Add('roles', LPhysRolesArr);
      LPhysDrumJson := TJSONObject.Create;
      LPhysDrumJson.Add('enabled', LUsePhysicalDrums);
      LPhysDrumJson.Add('active', LPhysDrumResult.Active);
      if LPhysDrumResult.Active then
      begin
        LPhysDrumJson.Add('engine_mode', LPhysDrumResult.EngineMode);
        LPhysDrumJson.Add('kit', PercussionCharacterKey(LPhysDrumResult.KitCharacter));
        LPhysDrumJson.Add('hits', LPhysDrumResult.HitCount);
        LPhysDrumJson.Add('sim_rate_hz', LPhysDrumResult.SimRateHz);
        LPhysDrumJson.Add('human_feel_pct', LPhysDrumResult.HumanFeelPct);
        LPhysDrumJson.Add('summary', LPhysDrumResult.Summary);
      end;
      LPhysMeta.Add('drums', LPhysDrumJson);
      LReplayMeta.Add('physical_modeling', LPhysMeta);
      if LHasCustomDrumRig then
        LReplayMeta.Add('drum_rig', EncodePhysicalDrumRig(LDrumRig));

      LAdaptObj := TJSONObject.Create;
      LAdaptObj.Add('enabled', LAdaptEnabled and (LAdaptPct > 0));
      LAdaptObj.Add('alignment_pct', LAdaptPct);
      LReplayMeta.Add('adaptive_timbre', LAdaptObj);

      LRecipeRows := TJSONArray.Create;
      LReplayMeta.Add('instrument_recipes', LRecipeRows);
      for I := 0 to 2 do
        LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
      LReplayMeta.Add('decisions', LDecisions.Clone);
      LReplayMeta.Add('output_resources', LResources.Clone);
      LPlanHash := StudioTextHash(LReplayMeta.AsJSON);
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
        PathDelim + 'instrumental-reperformance.json', LReplayMeta);
    end;
    LResult := TJSONObject(LParentResult.Clone);
    if LResult.Find('style_candidate') <> nil then
    begin
      if LNoteEdit and (not LIsRevert) then
      begin
        LStyleCandidate := RetainStudioPassageStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], ARequest.Objects['note_edit'],
          LMeta, LNoteChanges.Objects['edit_report'], LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, ACheck, AProgress);
        LResult.Delete('style_candidate');
        LResult.Add('style_candidate', LStyleCandidate);
      end
      else if not LNoteEdit then
      begin
        SetLength(LActualRecipes, 3);
        for I := 0 to 2 do LActualRecipes[I] := LInstruments[I].CopyRecipe;
        LStyleCandidate := RetainStudioSoundStyle(ACatalogRoot, AJobId,
          LParentResult.Objects['style_candidate'], LActualRecipes,
          LOutput.CopyMixRecipe, LDecisions.Int64s['music_frames'],
          LResources.Int64s['tail_frames'], LOptions.Seed, LMeta, ACheck, AProgress);
        LResult.Delete('style_candidate');
        LResult.Add('style_candidate', LStyleCandidate);
      end;
    end;
    for I := LResult.Count - 1 downto 0 do
      if Pos('|' + LResult.Names[I] + '|',
        '|outputs|parts|settings|stream|before|decisions|note_edit|revert_edit|inpaint_op|edit_report|output_resources|instrument_recipes|sound_design_origin|variant_summary|enabled_parts|harmonic_clash_guard|physical_modeling|adaptive_timbre|') > 0 then
        LResult.Delete(I);
    LResult.Add('outputs', LStored.Arrays['outputs'].Clone);
    LResult.Add('parts', LStored.Arrays['parts'].Clone);
    LResult.Add('settings', LSettings.Clone);
    if LNoteEdit then
    begin
      if LMeta.Find('physical_modeling') <> nil then
        LResult.Add('physical_modeling', LMeta.Objects['physical_modeling'].Clone);
      if LMeta.Find('adaptive_timbre') <> nil then
        LResult.Add('adaptive_timbre', LMeta.Objects['adaptive_timbre'].Clone);
    end
    else
    begin
      if (LReplayMeta <> nil) and (LReplayMeta.Find('physical_modeling') <> nil) then
        LResult.Add('physical_modeling', LReplayMeta.Objects['physical_modeling'].Clone);
      if (LReplayMeta <> nil) and (LReplayMeta.Find('adaptive_timbre') <> nil) then
        LResult.Add('adaptive_timbre', LReplayMeta.Objects['adaptive_timbre'].Clone);
    end;
    LResult.Add('decisions', LDecisions.Clone);
    if LNewPerfDec <> nil then
    begin
      if LResult.Find('performed_decisions') <> nil then LResult.Delete('performed_decisions');
      LResult.Add('performed_decisions', LNewPerfDec.Clone);
    end
    else if LParentPerfDec <> nil then
    begin
      if LResult.Find('performed_decisions') <> nil then LResult.Delete('performed_decisions');
      LResult.Add('performed_decisions', LParentPerfDec.Clone);
    end;
    LResult.Add('variant_summary', LVariantSummary);
    LResult.Add('harmonic_clash_guard', LHarmGuard);
    LEnabledArr := TJSONArray.Create;
    for I := 0 to 5 do LEnabledArr.Add(LEnabledParts[I]);
    LResult.Add('enabled_parts', LEnabledArr);
    LRecipeRows := TJSONArray.Create;
    LResult.Add('instrument_recipes', LRecipeRows);
    for I := 0 to 2 do
      LRecipeRows.Add(EncodeStudioInstrumentRecipe(LInstruments[I].CopyRecipe));
    LResult.Add('output_resources', LResources.Clone);
    if LSettings.Find('sound_design') <> nil then
    begin
      if LResult.Find('applied_sound') <> nil then
        LResult.Delete('applied_sound');
      LResult.Strings['sound_design_origin'] := 'operator_selected';
    end;
    LResult.Strings['runtime'] := 'retained_instrumental_score_replay';
    if LNoteEdit then
    begin
      LResult.Strings['runtime'] := IfThen(LIsRevert, 'retained_instrumental_git_revert', 'retained_instrumental_graph_edit');
      if (not LIsRevert) and (ARequest.Find('note_edit') <> nil) then
        LResult.Add('note_edit', ARequest.Objects['note_edit'].Clone);
      if LIsRevert then
        LResult.Add('revert_edit', ARequest.Objects['revert_edit'].Clone);
      if LInpaintOpObj <> nil then
        LResult.Add('inpaint_op', LInpaintOpObj.Clone);
      LResult.Add('edit_report', LNoteChanges.Objects['edit_report'].Clone);
    end;
    LResult.Strings['parent_job_id'] := ARequest.Strings['parent_job_id'];
    LResult.Strings['parent_plan_sha256'] := ARequest.Strings['parent_plan_sha256'];
    LResult.Strings['replay_source_job_id'] := LRootId;
    LResult.Strings['replay_source_plan_sha256'] := LRootPlan;
    LResult.Strings['plan_sha256'] := LPlanHash;
    LResult.Strings['request_sha256'] := ARequest.Strings['request_sha256'];
    LResult.Booleans['learning_performed'] := False;
    LResult.Booleans['notes_changed'] := LNotesChanged;
    LResult.Add('before', TJSONObject.Create(['job_id', ARequest.Strings['parent_job_id'],
      'plan_sha256', ARequest.Strings['parent_plan_sha256'],
      'wav_sha256', LParentResult.Arrays['outputs'].Objects[0].Strings['wav_sha256']]));
    if Assigned(ACheck) then ACheck;
    Result := LResult;
    LResult := nil;
  finally
    LRetainedStyle.Free;
    LMusicStream.Free;
    LReader.Free;
    LReplay.Free;
    LOutput.Free;
    LFile.Free;
    for I := 0 to 2 do
    begin
      LInstruments[I].Free;
      LDrums[I].Free;
    end;
    LAuxCowbellDrum.Free;
    LAuxRimDrum.Free;
    LOverlayPerfStream.Free;
    LParentPerfStream.Free;
    LRevertSrcMeta.Free;
    LRevertSrcJob.Free;
    LInpaintOpObj.Free;
    LNewPerfDec.Free;
    LParentPerfDec.Free;
    LResult.Free;
    LNoteChanges.Free;
    LResources.Free;
    LStored.Free;
    LReplayMeta.Free;
    LSettings.Free;
    LParentReplayMeta.Free;
    LMeta.Free;
    LRoot.Free;
    LParent.Free;
  end;
end;

end.
