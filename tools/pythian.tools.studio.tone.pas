(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.tone;

{$mode delphi}
{$H+}

interface

uses
  SysUtils, Classes, fpjson,
  pythian.audio,
  pythian.tone.rig,
  pythian.phys.drum.types;

function EncodeRoleToneRig(const ARig: TRoleToneRig): TJSONObject;
function DecodeRoleToneRig(const AData: TJSONData): TRoleToneRig;
function EncodeRoleToneRigs(const ARigs: TRoleToneRigs): TJSONArray;
procedure DecodeRoleToneRigs(const AData: TJSONData; out ARigs: TRoleToneRigs);
procedure ValidateStudioToneRigs(const AData: TJSONData);
function StudioToneRigsSummary(const ARigs: TRoleToneRigs): String;

function EncodePhysicalDrumRig(const ARig: TPhysicalDrumRig): TJSONObject;
function DecodePhysicalDrumRig(const AData: TJSONData): TPhysicalDrumRig;
function StudioDrumRigSummary(const ARig: TPhysicalDrumRig): String;

{ Renders a fast ~3.2s real-DSP WAV preview of the Physical Percussion Engine
  (either extracting actual scored drum hits from job_id or playing a built-in
  dynamic groove with spaced accents, ghost taps, rapid 16th snare fill, and
  open->closed hi-hat choke; supports dry_bypass=true for legacy synth A/B). }
procedure RenderStudioDrumPreviewWav(const ACatalogRoot: String;
  const ABody: TJSONObject; out AWavBytes: TAudioBytes);
function RenderStudioDrumPreviewMetrics(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Renders a fast ~3.2s + tail real-DSP WAV preview for one role's pedalboard /
  tone rig (either extracting the first active phrase from the song's saved
  score or playing a musical test riff), using the exact same physical string
  WDF/cab engine or studio FX rack used during full child WAV re-renders. }
procedure RenderStudioTonePreviewWav(const ACatalogRoot: String;
  const ABody: TJSONObject; out AWavBytes: TAudioBytes);

{ Renders a tone preview WAV and returns objective DSP spectral + stereo
  metrics (spectral_centroid_hz, 5-band band_energy percentages, stereo
  correlation/width, peak/RMS dBFS, flags, wav_bytes, wav_sha256) by reusing
  AnalyzeStudioWaveStreamMetrics from pythian.tools.studio.metrics. }
function RenderStudioTonePreviewMetrics(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

implementation

uses
  Math, StrUtils,
  pythian.hash,
  pythian.wave,
  pythian.chord,
  pythian.music.articulation,
  pythian.music.decisions,
  pythian.music.controls,
  pythian.music.sound,
  pythian.music.stream,
  pythian.instrument,
  pythian.instrument.recipe,
  pythian.synth,
  pythian.bus,
  pythian.mix.recipe,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.acoustic.profile,
  pythian.percussion,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.phys.render,
  pythian.phys.drum.render,
  pythian.tools.studio.jobs,
  pythian.time, pythian.phys.drum.score, pythian.tools.studio.drum.clock,
  pythian.tools.studio.decisions,
  pythian.tools.studio.instrumental.config,
  pythian.tools.studio.metrics,
  pythian.tools.studio.sounds;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise EAudio.Create(AMessage);
end;

function JsonNum(const AObj: TJSONObject; const AKey: String; const ADefault: Double): Double;
var
  D: TJSONData;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtNumber) then
    Result := D.AsFloat;
end;

function JsonInt(const AObj: TJSONObject; const AKey: String; const ADefault: Integer): Integer;
var
  D: TJSONData;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtNumber) then
    Result := D.AsInteger;
end;

function JsonBool(const AObj: TJSONObject; const AKey: String; const ADefault: Boolean): Boolean;
var
  D: TJSONData;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtBoolean) then
    Result := D.AsBoolean;
end;

function EncodeRoleToneRig(const ARig: TRoleToneRig): TJSONObject;
var
  R: TRoleToneRig;
begin
  R := ARig;
  NormalizeRoleToneRig(R);
  Result := TJSONObject.Create([
    'enabled', R.Enabled,
    'preset_id', R.PresetId,
    'preset_label', R.PresetLabel,
    'drive_enabled', R.DriveEnabled,
    'drive_amount', R.DriveAmount,
    'fuzz_amount', R.FuzzAmount,
    'drive_tone', R.DriveTone,
    'tone_enabled', R.ToneEnabled,
    'bass', R.Bass,
    'mid', R.Mid,
    'treble', R.Treble,
    'presence', R.Presence,
    'tone_motion', R.ToneMotion,
    'pitch_motion', R.PitchMotion,
    'attack_dynamics', R.AttackDynamics,
    'pick_dynamics', R.PickDynamics,
    'double_track', R.DoubleTrack,
    'cabinet_index', R.CabinetIndex,
    'pickup_index', R.PickupIndex,
    'mod_enabled', R.ModEnabled,
    'mod_kind', ToneModKindToKey(R.ModKind),
    'mod_rate', R.ModRate,
    'mod_depth', R.ModDepth,
    'mod_mix', R.ModMix,
    'delay_enabled', R.DelayEnabled,
    'delay_time', R.DelayTime,
    'delay_feedback', R.DelayFeedback,
    'delay_mix', R.DelayMix,
    'reverb_enabled', R.ReverbEnabled,
    'reverb_decay', R.ReverbDecay,
    'reverb_shimmer', R.ReverbShimmer,
    'reverb_mix', R.ReverbMix,
    'warmth_enabled', R.WarmthEnabled,
    'comp_punch', R.CompPunch,
    'tape_warmth', R.TapeWarmth,
    'stereo_width', R.StereoWidth
  ]);
  if R.PickSeparation > 0 then Result.Add('pick_separation', R.PickSeparation);
end;

function DecodeRoleToneRig(const AData: TJSONData): TRoleToneRig;
var
  O: TJSONObject;
  LModKind: TToneModKind;
begin
  Result := DefaultRoleToneRig;
  if (AData = nil) or (AData.JSONType <> jtObject) then Exit;
  O := TJSONObject(AData);
  Result.Enabled := JsonBool(O, 'enabled', False);
  Result.PresetId := O.Get('preset_id', 'stock');
  Result.PresetLabel := O.Get('preset_label', '');
  Result.DriveEnabled := JsonBool(O, 'drive_enabled', False);
  Result.DriveAmount := JsonNum(O, 'drive_amount', Result.DriveAmount);
  Result.FuzzAmount := JsonNum(O, 'fuzz_amount', Result.FuzzAmount);
  Result.DriveTone := JsonNum(O, 'drive_tone', Result.DriveTone);
  Result.ToneEnabled := JsonBool(O, 'tone_enabled', False);
  Result.Bass := JsonNum(O, 'bass', Result.Bass);
  Result.Mid := JsonNum(O, 'mid', Result.Mid);
  Result.Treble := JsonNum(O, 'treble', Result.Treble);
  Result.Presence := JsonNum(O, 'presence', Result.Presence);
  Result.ToneMotion := JsonNum(O, 'tone_motion', Result.ToneMotion);
  Result.PitchMotion := JsonNum(O, 'pitch_motion', Result.PitchMotion);
  Result.AttackDynamics := JsonNum(O, 'attack_dynamics', Result.AttackDynamics);
  Result.PickSeparation := JsonNum(O, 'pick_separation', Result.PickSeparation);
  Result.PickDynamics := JsonNum(O, 'pick_dynamics', Result.PickDynamics);
  Result.DoubleTrack := JsonNum(O, 'double_track', Result.DoubleTrack);
  Result.CabinetIndex := JsonInt(O, 'cabinet_index', -1);
  Result.PickupIndex := JsonInt(O, 'pickup_index', -1);
  Result.ModEnabled := JsonBool(O, 'mod_enabled', False);
  if TryParseToneModKind(O.Get('mod_kind', 'chorus'), LModKind) then
    Result.ModKind := LModKind;
  Result.ModRate := JsonNum(O, 'mod_rate', Result.ModRate);
  Result.ModDepth := JsonNum(O, 'mod_depth', Result.ModDepth);
  Result.ModMix := JsonNum(O, 'mod_mix', Result.ModMix);
  Result.DelayEnabled := JsonBool(O, 'delay_enabled', False);
  Result.DelayTime := JsonNum(O, 'delay_time', Result.DelayTime);
  Result.DelayFeedback := JsonNum(O, 'delay_feedback', Result.DelayFeedback);
  Result.DelayMix := JsonNum(O, 'delay_mix', Result.DelayMix);
  Result.ReverbEnabled := JsonBool(O, 'reverb_enabled', False);
  Result.ReverbDecay := JsonNum(O, 'reverb_decay', Result.ReverbDecay);
  Result.ReverbShimmer := JsonNum(O, 'reverb_shimmer', Result.ReverbShimmer);
  Result.ReverbMix := JsonNum(O, 'reverb_mix', Result.ReverbMix);
  Result.WarmthEnabled := JsonBool(O, 'warmth_enabled', False);
  Result.CompPunch := JsonNum(O, 'comp_punch', Result.CompPunch);
  Result.TapeWarmth := JsonNum(O, 'tape_warmth', Result.TapeWarmth);
  Result.StereoWidth := JsonNum(O, 'stereo_width', Result.StereoWidth);
  NormalizeRoleToneRig(Result);
end;

function EncodeRoleToneRigs(const ARigs: TRoleToneRigs): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to 2 do
    Result.Add(EncodeRoleToneRig(ARigs[I]));
end;

procedure DecodeRoleToneRigs(const AData: TJSONData; out ARigs: TRoleToneRigs);
var
  I: Integer;
  LArr: TJSONArray;
begin
  InitRoleToneRigs(ARigs);
  if (AData = nil) or (AData.JSONType <> jtArray) then Exit;
  LArr := TJSONArray(AData);
  for I := 0 to Min(2, LArr.Count - 1) do
    ARigs[I] := DecodeRoleToneRig(LArr[I]);
end;

procedure ValidateStudioToneRigs(const AData: TJSONData);
var
  LArr: TJSONArray;
  I: Integer;
  LObj: TJSONObject;
  LModKind: TToneModKind;
  LKey: String;
  procedure CheckUnitFloat(const AName: String);
  var D: TJSONData;
  begin
    D := LObj.Find(AName);
    if D <> nil then
      Need((D.JSONType = jtNumber) and (D.AsFloat >= 0.0) and (D.AsFloat <= 1.0),
        'tone_rigs.' + AName + ' must be 0..1');
  end;
begin
  Need((AData <> nil) and (AData.JSONType = jtArray) and (TJSONArray(AData).Count = 3),
    'tone_rigs must be a 3-element array (Bass, Harmony, Lead)');
  LArr := TJSONArray(AData);
  for I := 0 to 2 do
  begin
    if LArr[I].JSONType = jtNull then Continue;
    Need(LArr[I].JSONType = jtObject, 'tone_rigs entry must be an object or null');
    LObj := TJSONObject(LArr[I]);
    CheckUnitFloat('drive_amount');
    CheckUnitFloat('fuzz_amount');
    CheckUnitFloat('drive_tone');
    CheckUnitFloat('bass');
    CheckUnitFloat('mid');
    CheckUnitFloat('treble');
    CheckUnitFloat('presence');
    CheckUnitFloat('tone_motion');
    CheckUnitFloat('pitch_motion');
    CheckUnitFloat('attack_dynamics');
    if (I <> 2) and (LObj.Find('attack_dynamics') <> nil) then
      Need(LObj.Find('attack_dynamics').AsFloat = 1.0,
        'tone_rigs.attack_dynamics changes lead attacks only');
    CheckUnitFloat('pick_separation');
    CheckUnitFloat('pick_dynamics');
    CheckUnitFloat('double_track');
    CheckUnitFloat('mod_rate');
    CheckUnitFloat('mod_depth');
    CheckUnitFloat('mod_mix');
    CheckUnitFloat('delay_time');
    CheckUnitFloat('delay_feedback');
    CheckUnitFloat('delay_mix');
    CheckUnitFloat('reverb_decay');
    CheckUnitFloat('reverb_shimmer');
    CheckUnitFloat('reverb_mix');
    CheckUnitFloat('comp_punch');
    CheckUnitFloat('tape_warmth');
    CheckUnitFloat('stereo_width');
    if LObj.Find('cabinet_index') <> nil then
      Need((LObj.Find('cabinet_index').JSONType = jtNumber) and
        (LObj.Integers['cabinet_index'] >= -1) and (LObj.Integers['cabinet_index'] <= 4),
        'tone_rigs.cabinet_index must be -1..4');
    if LObj.Find('pickup_index') <> nil then
      Need((LObj.Find('pickup_index').JSONType = jtNumber) and
        (LObj.Integers['pickup_index'] >= -1) and (LObj.Integers['pickup_index'] <= 6),
        'tone_rigs.pickup_index must be -1..6');
    if LObj.Find('mod_kind') <> nil then
    begin
      Need(LObj.Find('mod_kind').JSONType = jtString, 'tone_rigs.mod_kind must be text');
      LKey := LObj.Strings['mod_kind'];
      Need(TryParseToneModKind(LKey, LModKind), 'Unsupported tone_rigs.mod_kind: ' + LKey);
    end;
  end;
end;

function StudioToneRigsSummary(const ARigs: TRoleToneRigs): String;
const
  CRoleNames: array[0..2] of String = ('Bass', 'Chords', 'Lead');
var
  I: Integer;
  LLbl: String;
begin
  Result := '';
  for I := 0 to 2 do
  begin
    if not IsRoleToneRigActive(ARigs[I]) then Continue;
    LLbl := Trim(ARigs[I].PresetLabel);
    if (LLbl = '') or (LowerCase(LLbl) = 'stock') then LLbl := 'Custom Rig';
    if ARigs[I].DoubleTrack > 0 then
      LLbl := LLbl + ' + second guitar ' + IntToStr(Round(100 * ARigs[I].DoubleTrack)) + '%';
    if ARigs[I].PickSeparation > 0 then
      LLbl := LLbl + ' + pick separation ' + IntToStr(Round(100 * ARigs[I].PickSeparation)) + '%';
    if (I = 2) and (ARigs[I].AttackDynamics < 1.0) then
      LLbl := LLbl + ' + attack dynamics ' + IntToStr(Round(100 * ARigs[I].AttackDynamics)) + '%';
    if Result <> '' then Result := Result + ' | ';
    Result := Result + CRoleNames[I] + ': ' + LLbl;
  end;
end;

type
  TPreviewCell = record
    Part: TChordVoice;
    FrameCount: Int64;
    Expr: TMusicalExpression;
    Gate: TMusicAttackGate;
  end;
  TPreviewCells = array of TPreviewCell;

procedure BuildReferenceRiffCells(const ARole, ATonic, ASampleRate: Integer;
  const AInstId: String; out ACells: TPreviewCells; out AMusicFrames: Int64);
var
  LStepF, LIdx, K, LRoot: Integer;
  LIsHeavyGtr: Boolean;
  procedure AddCell(const AAction: TChordAction; const APitches: array of Integer;
    const AVel: Integer; const AFrames: Int64; const AGatePct: Integer = 92);
  var
    N, J: Integer;
  begin
    N := Length(ACells);
    SetLength(ACells, N + 1);
    ACells[N].Part.Action := AAction;
    SetLength(ACells[N].Part.Tones, Length(APitches));
    for J := 0 to High(APitches) do
    begin
      ACells[N].Part.Tones[J].Pitch := APitches[J];
      ACells[N].Part.Tones[J].Velocity := Max(28, Min(124, AVel - J * 4));
    end;
    ACells[N].FrameCount := AFrames;
    ACells[N].Expr := DefaultMusicalExpression;
    ACells[N].Expr.VelocityPercent := 100;
    ACells[N].Expr.GatePercent := AGatePct;
    Inc(AMusicFrames, AFrames);
  end;
begin
  ACells := nil;
  AMusicFrames := 0;
  LStepF := Round(ASampleRate * 0.25); { 120 BPM 8th-note pulse -> 3.0s = 12 steps }
  LRoot := ((ATonic mod 12) + 12) mod 12;
  LIsHeavyGtr := (AInstId = 'fuzz-guitar') or (AInstId = 'crunch-guitar');

  case ARole of
    0: { Bass: punchy root-b7-5th-octave groove }
    begin
      LIdx := 36 + ((LRoot - 0 + 12) mod 12); { C2..B2 }
      if LIdx > 45 then Dec(LIdx, 12);
      AddCell(caAttack, [LIdx], 108, LStepF, 86);
      AddCell(caHold,   [LIdx], 108, LStepF, 100);
      AddCell(caAttack, [LIdx], 92,  LStepF, 76);
      AddCell(caAttack, [LIdx + 3], 98, LStepF, 88);
      AddCell(caAttack, [LIdx + 5], 104, LStepF, 92);
      AddCell(caHold,   [LIdx + 5], 104, LStepF, 100);
      AddCell(caAttack, [LIdx + 7], 110, LStepF, 86);
      AddCell(caAttack, [LIdx + 10], 98, LStepF, 82);
      AddCell(caAttack, [LIdx + 12], 108, LStepF, 90);
      AddCell(caAttack, [LIdx + 7], 96, LStepF, 84);
      AddCell(caAttack, [LIdx], 112, LStepF * 2, 95);
    end;
    1: { Harmony: resonant chord progression (power stacks for fuzz/crunch, lush triads otherwise) }
    begin
      if LIsHeavyGtr then
      begin
        LIdx := 40 + ((LRoot - 4 + 12) mod 12); { E2..Eb3 }
        AddCell(caAttack, [LIdx, LIdx + 7, LIdx + 12], 108, LStepF * 2, 96);
        AddCell(caHold,   [LIdx, LIdx + 7, LIdx + 12], 108, LStepF, 100);
        AddCell(caAttack, [LIdx + 3, LIdx + 10, LIdx + 15], 104, LStepF * 2, 96);
        AddCell(caHold,   [LIdx + 3, LIdx + 10, LIdx + 15], 104, LStepF, 100);
        AddCell(caAttack, [LIdx + 5, LIdx + 12, LIdx + 17], 106, LStepF * 2, 96);
        AddCell(caAttack, [LIdx + 7, LIdx + 14, LIdx + 19], 108, LStepF, 94);
        AddCell(caAttack, [LIdx, LIdx + 7, LIdx + 12], 112, LStepF * 3, 98);
      end
      else
      begin
        LIdx := 57 + ((LRoot - 9 + 12) mod 12); { A3..Ab4 }
        AddCell(caAttack, [LIdx, LIdx + 3, LIdx + 7], 94, LStepF * 3, 98);
        AddCell(caAttack, [LIdx - 4, LIdx, LIdx + 3], 92, LStepF * 3, 98);
        AddCell(caAttack, [LIdx - 2, LIdx + 2, LIdx + 5], 96, LStepF * 3, 98);
        AddCell(caAttack, [LIdx, LIdx + 3, LIdx + 7], 98, LStepF * 3, 98);
      end;
    end;
  else { Lead: expressive pentatonic phrase }
    begin
      LIdx := 60 + LRoot; { C4..B4 }
      AddCell(caAttack, [LIdx], 100, LStepF, 92);
      AddCell(caAttack, [LIdx + 3], 104, LStepF, 92);
      AddCell(caAttack, [LIdx + 5], 108, LStepF, 90);
      AddCell(caAttack, [LIdx + 7], 114, LStepF * 2, 96);
      AddCell(caAttack, [LIdx + 10], 112, LStepF, 90);
      AddCell(caAttack, [LIdx + 7], 104, LStepF, 88);
      AddCell(caAttack, [LIdx + 5], 100, LStepF, 88);
      AddCell(caAttack, [LIdx + 3], 96, LStepF, 90);
      AddCell(caAttack, [LIdx], 108, LStepF * 3, 96);
    end;
  end;
  K := Length(ACells);
  if K = 0 then
    AddCell(caAttack, [60], 96, LStepF * 4, 95);
end;

function ExtractSongRoleExcerpt(const ACatalogRoot, AJobId: String;
  const ARole: Integer; const AInstId: String; const AHarmGuard: Boolean;
  const ATargetRate: Integer; const AStartFrame: Int64;
  out ACells: TPreviewCells; out AMusicFrames: Int64;
  out AAcoustic: TAcousticProfile; out ATonic: Integer; out ASeed: Cardinal;
  out AParentSettings: TJSONObject): Boolean;
var
  LJob, LRoot, LMeta, LRes, LScoreReceipt: TJSONObject;
  LRootId, LMetaPath, LHarmInst: String;
  LFile: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LPrevFrame, LCurFrame: TChordFrame;
  LCapFrames, LScaledF, LAtFrame, LAttackFrame: Int64;
  LOrigRate, C, StepIdx, N: Integer;
  LStarted, LApplyGuard: Boolean;
  LGrit01: Double;
begin
  Result := False;
  ACells := nil;
  AMusicFrames := 0;
  AAcoustic := DefaultAcousticProfile;
  ATonic := 0;
  ASeed := 2026;
  AParentSettings := nil;
  if Trim(AJobId) = '' then Exit;

  LJob := nil;
  LRoot := nil;
  LMeta := nil;
  LFile := nil;
  LReader := nil;
  try
    try
      LJob := ReadStudioJob(ACatalogRoot, AJobId);
    except
      Exit;
    end;
    if (LJob = nil) or (LJob.Get('status', '') <> 'completed') or
       (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
      Exit;
    LRes := LJob.Objects['results'];
    if (LRes.Find('settings') <> nil) and (LRes.Find('settings').JSONType = jtObject) then
    begin
      AParentSettings := TJSONObject(LRes.Objects['settings'].Clone);
      ATonic := AParentSettings.Get('tonic', 0);
    end;
    LOrigRate := 48000;
    if (LRes.Find('outputs') <> nil) and (LRes.Find('outputs').JSONType = jtArray) and
       (LRes.Arrays['outputs'].Count > 0) and (LRes.Arrays['outputs'][0].JSONType = jtObject) then
      LOrigRate := Max(8000, LRes.Arrays['outputs'].Objects[0].Get('sample_rate', 48000));

    LRootId := Trim(LRes.Get('replay_source_job_id', ''));
    if LRootId = '' then LRootId := AJobId;
    LMetaPath := StudioJobDirectory(ACatalogRoot, LRootId) + PathDelim + 'instrumental-stream-completed.json';
    if not FileExists(LMetaPath) then Exit;
    LMeta := ReadStudioJSON(LMetaPath);
    if LMeta.Find('acoustic_profile') <> nil then
      AAcoustic := DecodeStudioAcousticProfile(LMeta.Find('acoustic_profile'));
    LGrit01 := IfThen(AAcoustic.Valid, AAcoustic.Grit01, 0.0);
    ASeed := Cardinal(LMeta.Get('seed', Int64(2026)) and $FFFFFFFF);

    LHarmInst := AInstId;
    if (ARole <> 1) and (AParentSettings <> nil) and (AParentSettings.Find('instruments') <> nil) and
       (AParentSettings.Arrays['instruments'].Count >= 2) then
      LHarmInst := AParentSettings.Arrays['instruments'].Strings[1];

    LScoreReceipt := nil;
    { Match X-Ray. An edited take may have a different performed journal
      from its parent's instrumental metadata. }
    if (LRes.Find('performed_decisions') is TJSONObject) and
       (LRes.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LScoreReceipt := LRes.Objects['performed_decisions']
    else if (LMeta.Find('performed_decisions') <> nil) and (LMeta.Find('performed_decisions').JSONType = jtObject) and
       (LMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
      LScoreReceipt := LMeta.Objects['performed_decisions']
    else if (LRes.Find('decisions') <> nil) and (LRes.Find('decisions').JSONType = jtObject) then
      LScoreReceipt := LRes.Objects['decisions'];
    if LScoreReceipt = nil then Exit;
    LApplyGuard := AHarmGuard and not StudioJournalHasHarmonicGuard(LMeta, LScoreReceipt);

    LFile := OpenStudioDecisionJournal(ACatalogRoot, LScoreReceipt, nil);
    LReader := TMusicDecisionReader.Create(LFile);
    LChunk := Default(TMusicDecisionChunk);
    LPrevFrame := nil;
    LStarted := False;
    LAtFrame := 0;
    StepIdx := 0;
    LCapFrames := Int64(ATargetRate) * 32 div 10; { 3.2 seconds of active music }

    while LReader.TryNext(LChunk, nil) do
    begin
      for C := 0 to High(LChunk.Cells) do
      begin
        { Address an attack on the original clock. Never round a cue to
          the next onset or reinterpret an initial hold as a new pick. }
        if not LStarted and (AStartFrame >= 0) then
        begin
          { A v8 lead mark is the performed onset, which can be
            inside the cell. Compare before resampling the excerpt. }
          LAttackFrame := LAtFrame;
          if ARole <= High(LChunk.Cells[C].Gates) then
            Inc(LAttackFrame, LChunk.Cells[C].Gates[ARole].Timing.DelayFrames);
          if LAttackFrame > AStartFrame then Exit;
          if LAttackFrame < AStartFrame then
          begin
            Inc(LAtFrame, LChunk.Cells[C].FrameCount);
            Inc(StepIdx);
            Continue;
          end;
          if (ARole > High(LChunk.Cells[C].Parts)) or
             (LChunk.Cells[C].Parts[ARole].Action <> caAttack) or
             (Length(LChunk.Cells[C].Parts[ARole].Tones) = 0) then Exit;
        end;
        LCurFrame := CopyChordFrame(LChunk.Cells[C].Parts);
        if LApplyGuard then
          ApplyUniversalHarmonicGuard(LCurFrame, StepIdx mod 8, LHarmInst, LGrit01);
        SanitizeChordFrameTransition(LCurFrame, LPrevFrame);
        Inc(StepIdx);

        if (ARole > High(LCurFrame)) or (LChunk.Cells[C].FrameCount <= 0) then Continue;
        if not LStarted then
        begin
          if (LCurFrame[ARole].Action = caAttack) and (Length(LCurFrame[ARole].Tones) > 0) then
            LStarted := True
          else if AStartFrame >= 0 then Exit
          else Continue;
        end;

        LScaledF := Max(Int64(64), Round(ToFloat64(LChunk.Cells[C].FrameCount) *
          ToFloat64(ATargetRate) / ToFloat64(LOrigRate)));
        if AMusicFrames + LScaledF > LCapFrames then
          LScaledF := Max(Int64(64), LCapFrames - AMusicFrames);

        N := Length(ACells);
        SetLength(ACells, N + 1);
        ACells[N].Part.Action := LCurFrame[ARole].Action;
        ACells[N].Part.Tones := Copy(LCurFrame[ARole].Tones);
        if (N = 0) and (ACells[N].Part.Action = caHold) then
          ACells[N].Part.Action := caAttack;
        ACells[N].FrameCount := LScaledF;
        if ARole <= High(LChunk.Cells[C].Expression) then
          ACells[N].Expr := LChunk.Cells[C].Expression[ARole]
        else
          ACells[N].Expr := DefaultMusicalExpression;
        if (ACells[N].Part.Action in [caAttack, caHold]) and
          (ARole <= High(LChunk.Cells[C].Gates)) then
        begin
          ACells[N].Gate := LChunk.Cells[C].Gates[ARole];
          if (LOrigRate <> ATargetRate) and (ACells[N].Gate.Mode <> mgUnspecified) then
            ACells[N].Gate := MakeMusicAttackGate(Max(Int64(1),
              Round(ToFloat64(ACells[N].Gate.SpanFrames) * ATargetRate / LOrigRate)),
              ACells[N].Expr.GatePercent, ACells[N].Gate.Mode);
          ACells[N].Gate.JoinPrevious := LChunk.Cells[C].Gates[ARole].JoinPrevious;
          ACells[N].Gate.ToneHz := LChunk.Cells[C].Gates[ARole].ToneHz;
          ACells[N].Gate.PitchCents := LChunk.Cells[C].Gates[ARole].PitchCents;
          with LChunk.Cells[C].Gates[ARole].Timing do
          begin
            ACells[N].Gate.Timing.DelayFrames := Round(ToFloat64(DelayFrames) * ATargetRate / LOrigRate);
            ACells[N].Gate.Timing.StrumStepFrames := Round(ToFloat64(StrumStepFrames) * ATargetRate / LOrigRate);
          end;
          ACells[N].Gate.Timing := FitAttackTiming(ACells[N].Gate.Timing,
            Length(ACells[N].Part.Tones), LScaledF, ACells[N].Gate.GateFrames);
        end;
        Inc(AMusicFrames, LScaledF);
        if AMusicFrames >= LCapFrames then Break;
      end;
      if AMusicFrames >= LCapFrames then Break;
    end;
    Result := (Length(ACells) > 0) and
      ((AStartFrame >= 0) or (AMusicFrames >= Int64(ATargetRate) div 2));
  finally
    LReader.Free;
    LFile.Free;
    LMeta.Free;
    LRoot.Free;
    LJob.Free;
  end;
end;

procedure RenderStudioTonePreviewWav(const ACatalogRoot: String;
  const ABody: TJSONObject; out AWavBytes: TAudioBytes);
const
  CPreviewRate = 48000;
var
  LJobId, LInstId, LSourceMode: String;
  LRole, ATonic, I, LTotalFrames, F: Integer;
  LStartFrame: Int64;
  LCue, LToneData: TJSONData;
  LPhysEnabled, LHarmGuard, LDryBypass, LUseSong, LUsePhysical: Boolean;
  LRig, LEffectiveRig: TRoleToneRig;
  LCells: TPreviewCells;
  LMusicFrames, LTailFrames, LCellStart: Int64;
  LAcoustic: TAcousticProfile;
  LSeed: Cardinal;
  LParentSettings: TJSONObject;
  LPhysKind: TPhysicalInstrumentKind;
  LPhysLedgers: TPhysicalRoleLedgers;
  LPhysRes: TPhysicalRoleRenderResult;
  LAttack: TPhysicalAttackState;
  LAttackGate: TMusicAttackGate;
  LInst: TRecipeInstrument;
  LBindings: TInstrumentStreamBindings;
  LMixRecipe: TStemMixRecipe;
  LGraph: TBusGraph;
  LOptions: TInstrumentStreamOptions;
  LStream: TInstrumentMusicStream;
  LFrame, LPrevSynthFrame: TChordFrame;
  LExprArr: TMusicalExpressions;
  LGateArr: TMusicAttackGates;
  LBlock: TAudioSamples;
  LStems: TBusSampleBlocks;
  LOutSamples: TAudioSamples;
  LOutPos, LBlockFrames, LCopyFrames: Integer;
  LPeak, LScale, LTailSec: Double;
  LClip: TAudioClip;

  { An authored riff has a finite list of cells. Its gate can account
    for all holds. Recorded physical gates already have a known span. }
  function ExcerptGate(const AIndex: Integer): TMusicAttackGate;
  var
    LNext: Integer;
    LSpan: Int64;
  begin
    LSpan := LCells[AIndex].FrameCount;
    LNext := AIndex + 1;
    while (LNext <= High(LCells)) and (LCells[LNext].Part.Action = caHold) do
    begin
      Inc(LSpan, LCells[LNext].FrameCount);
      Inc(LNext);
    end;
    Result := MakeMusicAttackGate(LSpan, LCells[AIndex].Expr.GatePercent, mgSustained);
  end;

begin
  AWavBytes := nil;
  Need(ABody <> nil, 'Tone preview request body is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  LRole := Max(0, Min(2, JsonInt(ABody, 'role', 1)));
  LInstId := Trim(ABody.Get('instrument_id', ''));
  Need(LInstId <> '', 'instrument_id is required for tone preview');
  LPhysEnabled := JsonBool(ABody, 'physical_strings', True);
  LHarmGuard := JsonBool(ABody, 'harmonic_clash_guard', True);
  LDryBypass := JsonBool(ABody, 'dry_bypass', False);
  LSourceMode := LowerCase(Trim(ABody.Get('source_mode', 'song')));
  LStartFrame := -1;
  LCue := ABody.Find('start_frame');
  if LCue <> nil then
  begin
    Need((LSourceMode = 'song') and (LJobId <> ''), 'A tone cue needs a song job');
    Need((LCue.JSONType = jtNumber) and (LCue.AsFloat >= 0) and
      (LCue.AsFloat <= 9007199254740991) and (Frac(LCue.AsFloat) = 0),
      'start_frame must be a nonnegative whole frame');
    LStartFrame := LCue.AsInt64;
  end;
  LToneData := ABody.Find('tone_rig');
  if (LToneData <> nil) and (LToneData.JSONType = jtObject) and
     (TJSONObject(LToneData).Find('attack_dynamics') <> nil) then
  begin
    LCue := TJSONObject(LToneData).Find('attack_dynamics');
    Need((LCue.JSONType = jtNumber) and (LCue.AsFloat >= 0.0) and
      (LCue.AsFloat <= 1.0), 'tone_rig.attack_dynamics must be 0..1');
    Need((LRole = 2) or (LCue.AsFloat = 1.0),
      'attack_dynamics changes the lead role only');
  end;
  if (LToneData <> nil) and (LToneData.JSONType = jtObject) and
     (TJSONObject(LToneData).Find('pick_separation') <> nil) then
  begin
    LCue := TJSONObject(LToneData).Find('pick_separation');
    Need((LCue.JSONType = jtNumber) and (LCue.AsFloat >= 0.0) and
      (LCue.AsFloat <= 1.0), 'tone_rig.pick_separation must be 0..1');
  end;
  LRig := DecodeRoleToneRig(LToneData);
  if LDryBypass then
    LEffectiveRig := DefaultRoleToneRig
  else
    LEffectiveRig := LRig;

  LParentSettings := nil;
  LInst := nil;
  LGraph := nil;
  LStream := nil;
  LClip := nil;
  try
    LAcoustic := DefaultAcousticProfile;
    ATonic := 0;
    LSeed := 4901;
    LUseSong := (LSourceMode <> 'riff') and (LJobId <> '');
    if (not LUseSong) or
       (not ExtractSongRoleExcerpt(ACatalogRoot, LJobId, LRole, LInstId, LHarmGuard,
         CPreviewRate, LStartFrame, LCells, LMusicFrames, LAcoustic, ATonic, LSeed, LParentSettings)) then
    begin
      Need(LStartFrame < 0, 'No saved attack for this instrument at the selected frame');
      BuildReferenceRiffCells(LRole, ATonic, CPreviewRate, LInstId, LCells, LMusicFrames);
    end;

    LTailSec := Max(1.15, Min(2.2, 1.15 + ToneRigExtraTailSeconds(LEffectiveRig) * 0.45));
    LTailFrames := Round(LTailSec * CPreviewRate);
    LTotalFrames := Integer(Min(Int64(CPreviewRate * 6), LMusicFrames + LTailFrames));
    SetLength(LOutSamples, LTotalFrames * 2);
    for I := 0 to High(LOutSamples) do LOutSamples[I] := 0.0;

    LUsePhysical := LPhysEnabled and TryMapRecipeIdToPhysicalKind(LInstId, LPhysKind);

    if LUsePhysical then
    begin
      InitPhysicalRoleLedgers(LPhysLedgers);
      LPhysLedgers[LRole].DefaultInstrumentId := LInstId;
      LPhysLedgers[LRole].ToneRig := LEffectiveRig;
      LAttack := Default(TPhysicalAttackState);
      LCellStart := 0;
      for I := 0 to High(LCells) do
      begin
        LAttackGate := LCells[I].Gate;
        if (LCells[I].Part.Action = caAttack) and
          (LAttackGate.Mode = mgUnspecified) and (LCells[I].Expr.GatePercent < 100) then
          LAttackGate := ExcerptGate(I);
        LAttackGate.Timing := LCells[I].Gate.Timing;
        CapturePhysicalRoleCell(LPhysLedgers[LRole], LAttack, LCells[I].Part,
          LInstId, LCellStart, LCells[I].FrameCount, LCells[I].Expr, LAttackGate);
        Inc(LCellStart, LCells[I].FrameCount);
      end;

      { Draft 48 kHz gives sub-second interactive preview with exact WDF/pickup/cab/pedal DSP }
      RenderPhysicalRoleStem(LPhysLedgers[LRole], CPreviewRate, LTotalFrames,
        pqtDraft, LAcoustic, ATonic, LSeed, LPhysRes, nil);
      if LPhysRes.Active and (Length(LPhysRes.Samples) >= LTotalFrames * 2) then
        for I := 0 to LTotalFrames * 2 - 1 do
          LOutSamples[I] := LPhysRes.Samples[I];
    end
    else
    begin
      LInst := CreateStudioRecipeInstrument(StudioPlaylistInstrumentZones,
        LInstId, Default(TMusicalSound), False, CPreviewRate, nil, LRole);
      SetLength(LBindings, 1);
      LBindings[0].Instrument := LInst.Instrument;
      LBindings[0].Bus := 0;
      LBindings[0].MaximumTones := 64;

      LMixRecipe := DefaultStemMixRecipe(1);
      LMixRecipe.StemGain := 0.85;
      LMixRecipe.MasterGain := 0.85;
      LMixRecipe.TailSeconds := LTailSec;
      LMixRecipe.Parts[0].Gain := 1.0;
      LMixRecipe.Parts[0].Pan := 0.0;
      if IsRoleToneRigActive(LEffectiveRig) then
        AppendToneRigEffects(LMixRecipe.Parts[0].Effects, LEffectiveRig, False, CPreviewRate);
      LGraph := CreateStemMixGraph(LMixRecipe, CPreviewRate);

      LOptions := DefaultInstrumentStreamOptions(LMusicFrames);
      LOptions.TailFrames := LTailFrames;
      LOptions.Seed := LSeed;
      LStream := TInstrumentMusicStream.Create(LBindings, LGraph, LOptions);
      if (LRole = 2) and LEffectiveRig.Enabled then
        LStream.SetMotionDepth(0, LEffectiveRig.ToneMotion, LEffectiveRig.PitchMotion,
          LEffectiveRig.AttackDynamics);

      LPrevSynthFrame := nil;
      I := 0;
      LOutPos := 0;
      while LStream.State = issReady do
      begin
        if LStream.NeedsInput then
        begin
          if I <= High(LCells) then
          begin
            SetLength(LFrame, 1);
            LFrame[0].Action := LCells[I].Part.Action;
            LFrame[0].Tones := Copy(LCells[I].Part.Tones);
            SanitizeChordFrameTransition(LFrame, LPrevSynthFrame);
            SetLength(LExprArr, 1);
            LExprArr[0] := LCells[I].Expr;
            SetLength(LGateArr, 1);
            if LFrame[0].Action = caAttack then
            begin
              { Keep the production clock open when it was open in the
                performance. A known sustain may end inside this excerpt. }
              LGateArr[0] := LCells[I].Gate;
              ProjectPitchedSynthAttack(LGateArr[0], LExprArr[0].GatePercent);
              if (LGateArr[0].Mode = mgSustained) or
                ((LGateArr[0].Mode = mgUnspecified) and (LExprArr[0].GatePercent < 100)) then
              begin
                LGateArr[0] := ExcerptGate(I);
                LGateArr[0].Timing := LCells[I].Gate.Timing;
                LGateArr[0].PitchCents := LCells[I].Gate.PitchCents;
                LGateArr[0].ToneHz := LCells[I].Gate.ToneHz;
              end;
            end
            else
            begin
              LExprArr[0].GatePercent := 100;
              LGateArr[0] := Default(TMusicAttackGate);
              if LFrame[0].Action = caHold then LGateArr[0].ToneHz := LCells[I].Gate.ToneHz;
            end;
            LStream.AdmitFrame(LFrame, LCells[I].FrameCount, nil, LExprArr, LGateArr);
            Inc(I);
          end
          else
            Break;
        end;
        if not LStream.ReadOutputs(2048, [1], LBlock, LStems, nil) then
          Break;
        LBlockFrames := Length(LBlock) div 2;
        LCopyFrames := Min(LBlockFrames, LTotalFrames - LOutPos);
        if LCopyFrames > 0 then
        begin
          for F := 0 to LCopyFrames * 2 - 1 do
            LOutSamples[LOutPos * 2 + F] := LBlock[F];
          Inc(LOutPos, LCopyFrames);
        end;
        if LOutPos >= LTotalFrames then Break;
      end;
    end;

    { Gentle safety peak ceiling + smooth 25ms fade-out at end of preview }
    LPeak := 0.0;
    for I := 0 to High(LOutSamples) do
      if Abs(LOutSamples[I]) > LPeak then LPeak := Abs(LOutSamples[I]);
    if LPeak > 0.94 then
    begin
      LScale := 0.92 / LPeak;
      for I := 0 to High(LOutSamples) do
        LOutSamples[I] := ToFloat32(ToFloat64(LOutSamples[I]) * LScale);
    end;
    I := Min(LTotalFrames, CPreviewRate div 40); { 25ms end fade }
    for F := 0 to I - 1 do
    begin
      LScale := ToFloat64(I - 1 - F) / ToFloat64(Max(1, I - 1));
      LOutSamples[(LTotalFrames - I + F) * 2]     := ToFloat32(ToFloat64(LOutSamples[(LTotalFrames - I + F) * 2]) * LScale);
      LOutSamples[(LTotalFrames - I + F) * 2 + 1] := ToFloat32(ToFloat64(LOutSamples[(LTotalFrames - I + F) * 2 + 1]) * LScale);
    end;

    LClip := TAudioClip.Create(CPreviewRate, 2, LOutSamples);
    AWavBytes := EncodeWavePcm16(LClip);
  finally
    LClip.Free;
    LStream.Free;
    LGraph.Free;
    LInst.Free;
    LParentSettings.Free;
  end;
end;

function RenderStudioTonePreviewMetrics(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LWavBytes: TAudioBytes;
  LMem: TMemoryStream;
  LMetrics: TJSONObject;
  LRole: Integer;
  LInstId, LPresetId, LKey: String;
  LPhysEnabled, LDryBypass: Boolean;
  LRigData: TJSONData;
  LItem: TJSONData;
begin
  Need(ABody <> nil, 'Tone preview request body is required');
  LRole := Max(0, Min(2, JsonInt(ABody, 'role', 1)));
  LInstId := Trim(ABody.Get('instrument_id', ''));
  LPhysEnabled := JsonBool(ABody, 'physical_strings', True);
  LDryBypass := JsonBool(ABody, 'dry_bypass', False);
  LPresetId := Trim(ABody.Get('preset_id', ''));
  LRigData := ABody.Find('tone_rig');
  if (LRigData <> nil) and (LRigData.JSONType = jtObject) then
    LPresetId := Trim(TJSONObject(LRigData).Get('preset_id', LPresetId));
  if LPresetId = '' then
    LPresetId := 'stock';

  RenderStudioTonePreviewWav(ACatalogRoot, ABody, LWavBytes);
  LMem := TMemoryStream.Create;
  LMetrics := nil;
  try
    if Length(LWavBytes) > 0 then
      LMem.WriteBuffer(LWavBytes[0], Length(LWavBytes));
    LMem.Position := 0;
    LMetrics := AnalyzeStudioWaveStreamMetrics(LMem, 0.0, 0.0, LRole);

    Result := TJSONObject.Create;
    try
      Result.Add('ok', True);
      Result.Add('format', 'pythian.studio.tone.preview.metrics.v1');
      Result.Add('role', LRole);
      Result.Add('instrument_id', LInstId);
      Result.Add('preset_id', LPresetId);
      Result.Add('physical_strings', LPhysEnabled);
      Result.Add('dry_bypass', LDryBypass);
      Result.Add('wav_bytes', Length(LWavBytes));
      Result.Add('wav_sha256', Sha256Bytes(LWavBytes));
      while LMetrics.Count > 0 do
      begin
        LKey := LMetrics.Names[0];
        LItem := LMetrics.Extract(0);
        Result.Add(LKey, LItem);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LMetrics.Free;
    LMem.Free;
  end;
end;

function EncodePhysicalDrumRig(const ARig: TPhysicalDrumRig): TJSONObject;
var
  R: TPhysicalDrumRig;
begin
  R := ARig;
  SanitizePhysicalDrumRig(R);
  Result := TJSONObject.Create;
  Result.Add('enabled', R.Enabled);
  Result.Add('preset_id', R.PresetId);
  Result.Add('kit_override', R.KitOverride);
  Result.Add('kick_tune', Round(R.KickTuneSemi * 100.0) / 100.0);
  Result.Add('kick_punch', Round(R.KickPunch01 * 1000.0) / 1000.0);
  Result.Add('kick_damp', Round(R.KickDamp01 * 1000.0) / 1000.0);
  Result.Add('kick_beater', DrumBeaterKey(R.KickBeater));
  Result.Add('snare_tune', Round(R.SnareTuneSemi * 100.0) / 100.0);
  Result.Add('snare_wire_tension', Round(R.SnareWireTension01 * 1000.0) / 1000.0);
  Result.Add('snare_wire_mix', Round(R.SnareWireMix01 * 1000.0) / 1000.0);
  Result.Add('snare_damp', Round(R.SnareDamp01 * 1000.0) / 1000.0);
  Result.Add('snare_bleed', Round(R.SnareBleed01 * 1000.0) / 1000.0);
  Result.Add('snare_stick', DrumBeaterKey(R.SnareStick));
  Result.Add('hat_brightness', Round(R.HatBrightness01 * 1000.0) / 1000.0);
  Result.Add('hat_wash', Round(R.HatWash01 * 1000.0) / 1000.0);
  Result.Add('hat_tightness', Round(R.HatTightness01 * 1000.0) / 1000.0);
  Result.Add('cymbal_size', Round(R.CymbalSize01 * 1000.0) / 1000.0);
  Result.Add('overhead_mix', Round(R.OverheadMix01 * 1000.0) / 1000.0);
  Result.Add('room_size', Round(R.RoomSize01 * 1000.0) / 1000.0);
  Result.Add('bus_glue', Round(R.BusGlue01 * 1000.0) / 1000.0);
  Result.Add('human_feel', Round(R.Performer.HumanFeel01 * 1000.0) / 1000.0);
  Result.Add('rapid_coupling', Round(R.Performer.RapidCoupling01 * 1000.0) / 1000.0);
  Result.Add('wiggle_amount', Round(R.Performer.WiggleAmount01 * 1000.0) / 1000.0);
  Result.Add('hand_asymmetry', Round(R.Performer.HandAsymmetry01 * 1000.0) / 1000.0);
  Result.Add('micro_timing_ms', Round(R.Performer.MicroTimingMs * 100.0) / 100.0);
end;

function DecodePhysicalDrumRig(const AData: TJSONData): TPhysicalDrumRig;
var
  O: TJSONObject;
  LPreset: String;
  LB: TDrumBeaterMaterial;
  function NumPctOrUnit(const AKey: String; const ADef: Double): Double;
  var
    V: TJSONData;
    F: Double;
  begin
    Result := ADef;
    V := O.Find(AKey);
    if (V = nil) or (V.JSONType <> jtNumber) then Exit;
    F := V.AsFloat;
    if F > 1.5 then F := F / 100.0; // Accept both 0..1 and 0..100 cleanly
    Result := F;
  end;
begin
  Result := DefaultPhysicalDrumRig;
  if AData = nil then Exit;
  if AData.JSONType = jtString then
  begin
    LPreset := Trim(AData.AsString);
    if FindPhysicalDrumPreset(LPreset, Result) then Exit;
    Result.PresetId := LPreset;
    Exit;
  end;
  if AData.JSONType <> jtObject then Exit;
  O := TJSONObject(AData);
  LPreset := Trim(O.Get('preset', O.Get('preset_id', '')));
  if (LPreset <> '') and (LowerCase(LPreset) <> 'auto') then
    FindPhysicalDrumPreset(LPreset, Result);
  if LPreset <> '' then Result.PresetId := LPreset;

  Result.Enabled := O.Get('enabled', Result.Enabled);
  if (O.Find('kit_override') <> nil) and (O.Find('kit_override').JSONType = jtNumber) then
    Result.KitOverride := O.Integers['kit_override'];
  if (O.Find('kick_tune') <> nil) and (O.Find('kick_tune').JSONType = jtNumber) then
    Result.KickTuneSemi := O.Floats['kick_tune'];
  Result.KickPunch01 := NumPctOrUnit('kick_punch', Result.KickPunch01);
  Result.KickDamp01 := NumPctOrUnit('kick_damp', NumPctOrUnit('muffling', Result.KickDamp01));
  if TryParseDrumBeater(O.Get('kick_beater', O.Get('beater', '')), LB) then Result.KickBeater := LB;
  if (O.Find('snare_tune') <> nil) and (O.Find('snare_tune').JSONType = jtNumber) then
    Result.SnareTuneSemi := O.Floats['snare_tune'];
  Result.SnareWireTension01 := NumPctOrUnit('snare_wire_tension', NumPctOrUnit('snare_wires', Result.SnareWireTension01));
  Result.SnareWireMix01 := NumPctOrUnit('snare_wire_mix', NumPctOrUnit('snare_wires', Result.SnareWireMix01));
  Result.SnareDamp01 := NumPctOrUnit('snare_damp', NumPctOrUnit('muffling', Result.SnareDamp01));
  Result.SnareBleed01 := NumPctOrUnit('snare_bleed', Result.SnareBleed01);
  if TryParseDrumBeater(O.Get('snare_stick', O.Get('beater', '')), LB) then Result.SnareStick := LB;
  Result.HatBrightness01 := NumPctOrUnit('hat_brightness', Result.HatBrightness01);
  Result.HatWash01 := NumPctOrUnit('hat_wash', NumPctOrUnit('cymbal_wash', Result.HatWash01));
  Result.HatTightness01 := NumPctOrUnit('hat_tightness', Result.HatTightness01);
  Result.CymbalSize01 := NumPctOrUnit('cymbal_size', Result.CymbalSize01);
  Result.OverheadMix01 := NumPctOrUnit('overhead_mix', NumPctOrUnit('overhead_room', Result.OverheadMix01));
  Result.RoomSize01 := NumPctOrUnit('room_size', NumPctOrUnit('overhead_room', Result.RoomSize01));
  Result.BusGlue01 := NumPctOrUnit('bus_glue', Result.BusGlue01);
  Result.Performer.HumanFeel01 := NumPctOrUnit('human_feel', NumPctOrUnit('human_feel_pct', Result.Performer.HumanFeel01));
  Result.Performer.RapidCoupling01 := NumPctOrUnit('rapid_coupling', Result.Performer.RapidCoupling01);
  Result.Performer.WiggleAmount01 := NumPctOrUnit('wiggle_amount', Result.Performer.WiggleAmount01);
  Result.Performer.HandAsymmetry01 := NumPctOrUnit('hand_asymmetry', Result.Performer.HandAsymmetry01);
  if (O.Find('micro_timing_ms') <> nil) and (O.Find('micro_timing_ms').JSONType = jtNumber) then
    Result.Performer.MicroTimingMs := O.Floats['micro_timing_ms'];
  SanitizePhysicalDrumRig(Result);
end;

function StudioDrumRigSummary(const ARig: TPhysicalDrumRig): String;
begin
  if (ARig.PresetId <> '') and (LowerCase(ARig.PresetId) <> 'auto') then
    Result := 'Drum Rig: ' + ARig.PresetId
  else
    Result := Format('Drum Rig (feel %d%%, room %d%%)',
      [Round(ARig.Performer.HumanFeel01 * 100), Round(ARig.OverheadMix01 * 100)]);
end;

procedure RenderStudioDrumPreviewWav(const ACatalogRoot: String;
  const ABody: TJSONObject; out AWavBytes: TAudioBytes);
const
  CPreviewRate = 48000;
  CPreviewFrames = 48000 * 3 + 24000; // 3.5 s cleanly captures accents + fill + choke + ringout
var
  LJobId, LSrcMode, LKitStr, LQualStr: String;
  LDryBypass: Boolean;
  LKit: TPercussionCharacter;
  LQual: TPhysicalQualityTier;
  LRig: TPhysicalDrumRig;
  LLedger: TPhysicalDrumLedger;
  LHit: TPhysicalDrumHitInput;
  LPhysRes: TPhysicalDrumRenderResult;
  LStepF: Int64;
  S, I, LStemIdx: Integer;
  LSamples: TAudioSamples;
  LL, LR, LMul: Double;
  LJob, LRes, LDecObj: TJSONObject;
  LDecStream: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LDrumClock: TStudioDrumClock;
  LSourceAt, LFrameAt, LFirstHitFrame: Int64;
  LOrigRate, LVelocityPercent: Integer;
  LClip: TAudioClip;
  LInstruments: array[TPercussionKind] of TPercussionInstrument;
  LPiece: TPercussionKind;
  LSet: TPercussionSettings;
  LTones, LAllTones: TFrameTones;
  LCnt: Integer;
begin
  Need(ABody <> nil, 'Drum preview payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  LSrcMode := LowerCase(Trim(ABody.Get('source_mode', IfThen(LJobId <> '', 'song', 'groove'))));
  LDryBypass := JsonBool(ABody, 'dry_bypass', False);
  LKitStr := LowerCase(Trim(ABody.Get('percussion_kit', 'rich_studio')));
  if not TryParsePercussionCharacter(LKitStr, LKit) then
    LKit := pcRichStudio;
  LQualStr := LowerCase(Trim(ABody.Get('physical_quality', 'draft')));
  if LQualStr = 'luthiery' then LQual := pqtLuthiery
  else if LQualStr = 'studio' then LQual := pqtStudio
  else LQual := pqtDraft;

  if ABody.Find('drum_rig') <> nil then
    LRig := DecodePhysicalDrumRig(ABody.Find('drum_rig'))
  else
    LRig := DerivePhysicalDrumRigFromAcoustic(DefaultAcousticProfile, LKit);
  if LRig.KitOverride >= 0 then
    LKit := TPercussionCharacter(LRig.KitOverride);

  InitPhysicalDrumLedger(LLedger, LKit);
  LLedger.HasCustomRig := (ABody.Find('drum_rig') <> nil);
  LLedger.Rig := LRig;

  { Try extracting actual scored drums from job_id when source_mode='song' }
  if (LSrcMode = 'song') and (LJobId <> '') then
  begin
    LJob := nil;
    LDecStream := nil;
    LReader := nil;
    LDrumClock := nil;
    try
      LJob := ReadStudioJob(ACatalogRoot, LJobId);
      Need(LJob.Find('results') is TJSONObject, 'Song drum preview needs a completed job');
      LRes := LJob.Objects['results'];
      Need(LRes.Find('decisions') is TJSONObject, 'Song drum preview needs a logical score');
      LOrigRate := LRes.Arrays['outputs'].Objects[0].Integers['sample_rate'];
      Need(LOrigRate > 0, 'Song drum preview needs a positive sample rate');
      LDecObj := LRes.Objects['decisions'];
      if LRes.Find('performed_decisions') is TJSONObject then
        LDecObj := LRes.Objects['performed_decisions'];
      LDrumClock := TStudioDrumClock.Create(ACatalogRoot, LRes.Objects['decisions'], LRes);
      LDecStream := OpenStudioDecisionJournal(ACatalogRoot, LDecObj, nil);
      LReader := TMusicDecisionReader.Create(LDecStream);
      LFirstHitFrame := -1;
      LChunk := Default(TMusicDecisionChunk);
      while LReader.TryNext(LChunk, nil) do
      begin
        LSourceAt := LChunk.StartFrame;
        for I := 0 to High(LChunk.Cells) do
        begin
          LFrameAt := Round(ToFloat64(LSourceAt) * CPreviewRate / LOrigRate);
          if (LFirstHitFrame >= 0) and
            (LFrameAt - LFirstHitFrame >= CPreviewFrames - CPreviewRate div 2) then Break;
          for S := 3 to Min(5, High(LChunk.Cells[I].Parts)) do
          begin
            if (LChunk.Cells[I].Parts[S].Action <> caAttack) or
              (Length(LChunk.Cells[I].Parts[S].Tones) = 0) then Continue;
            if LFirstHitFrame < 0 then LFirstHitFrame := LFrameAt;
            LVelocityPercent := 100;
            if S <= High(LChunk.Cells[I].Expression) then
              LVelocityPercent := LChunk.Cells[I].Expression[S].VelocityPercent;
            LHit := ScoredDrumHit(LDrumClock.PositionAt(LSourceAt),
              LFrameAt - LFirstHitFrame, LDrumClock.SeedIndex(LSourceAt, LChunk.FirstCell + I), S,
              LChunk.Cells[I].Parts[S].Tones[0], LVelocityPercent, LKit);
            AppendPhysicalDrumHit(LLedger, LHit);
          end;
          Inc(LSourceAt, LChunk.Cells[I].FrameCount);
        end;
        if (LFirstHitFrame >= 0) and
          (LFrameAt - LFirstHitFrame >= CPreviewFrames - CPreviewRate div 2) then Break;
      end;
      Need(LLedger.Count > 0, 'This saved score has no drum attacks. Select the preview groove to audition the kit.');
    finally
      LDrumClock.Free;
      LReader.Free;
      LDecStream.Free;
      LJob.Free;
    end;
  end;

  { Built-in dynamic audition groove (100 BPM: spaced accents, ghost taps, open->closed hat choke & rapid 16th fill!) }
  if LLedger.Count = 0 then
  begin
    LStepF := Round(0.150 * CPreviewRate); // 16th note @ 100 BPM
    for S := 0 to 19 do
    begin
      { Kick: strong spaced downbeats + syncopated pickup }
      if S in [0, 6, 8, 14, 16] then
      begin
        LHit := Default(TPhysicalDrumHitInput);
        LHit.Frame := Int64(S) * LStepF;
        LHit.Piece := pkKick;
        LHit.Velocity := IfThen(S in [0, 8, 16], 118, 92);
        LHit.Kit := LKit; LHit.StepInBar := S mod 16; LHit.Seed := Cardinal(S * 131 + 11);
        AppendPhysicalDrumHit(LLedger, LHit);
      end;
      { Snare: big backbeats (4, 12), trailing ghost (5), rapid 16th fill (13, 14, 15)! }
      if S in [4, 5, 12, 13, 14, 15] then
      begin
        LHit := Default(TPhysicalDrumHitInput);
        LHit.Frame := Int64(S) * LStepF;
        LHit.Piece := pkSnare;
        if S in [4, 12] then LHit.Velocity := 120
        else if S = 5 then LHit.Velocity := 66
        else LHit.Velocity := 88 + (S - 13) * 12;
        LHit.Kit := LKit; LHit.StepInBar := S mod 16; LHit.IsFillBar := (S >= 12);
        LHit.Seed := Cardinal(S * 257 + 29);
        AppendPhysicalDrumHit(LLedger, LHit);
      end;
      { Hats: steady 8ths with open-hat on 6 & physical closed choke on 8! }
      if (S mod 2 = 0) and (S <= 16) then
      begin
        LHit := Default(TPhysicalDrumHitInput);
        LHit.Frame := Int64(S) * LStepF;
        if S = 6 then LHit.Piece := pkOpenHat else LHit.Piece := pkClosedHat;
        LHit.Velocity := IfThen(S in [0, 6, 8, 16], 104, 78);
        LHit.Kit := LKit; LHit.StepInBar := S mod 16; LHit.Seed := Cardinal(S * 389 + 53);
        AppendPhysicalDrumHit(LLedger, LHit);
      end;
    end;
  end;

  SetLength(LSamples, CPreviewFrames * 2);
  if LDryBypass then
  begin
    { Legacy one-shot TPercussionInstrument render for instant Dry/Synth A/B comparison }
    for LPiece := Low(TPercussionKind) to High(TPercussionKind) do
      LInstruments[LPiece] := nil;
    try
      LAllTones := nil;
      for I := 0 to LLedger.Count - 1 do
      begin
        LHit := LLedger.Hits[I];
        LPiece := LHit.Piece;
        { The original snare recipe owns separate key zones for the toms. }
        if LPiece = pkTom then LPiece := pkSnare;
        if LInstruments[LPiece] = nil then
        begin
          LSet := DefaultPercussionSettings(LPiece, CPreviewRate);
          LSet.Character := LKit;
          LInstruments[LPiece] := TPercussionInstrument.Create(CPreviewRate, LSet);
        end;
        if LHit.Piece = pkTom then
          LTones := LInstruments[pkSnare].Instrument.PlanNote(LHit.MidiNote, LHit.Velocity,
            CPreviewRate, LHit.Frame, SampleFramesFromSeconds(
              LInstruments[pkSnare].CopySettings.GateSeconds, CPreviewRate), LHit.Seed)
        else
          LTones := LInstruments[LPiece].PlanHit(LHit.Frame, LHit.Velocity, LHit.Seed);
        LCnt := Length(LAllTones);
        SetLength(LAllTones, LCnt + Length(LTones));
        for S := 0 to High(LTones) do LAllTones[LCnt + S] := LTones[S];
      end;
      LClip := RenderFrameTones(LAllTones, CPreviewRate, CPreviewFrames);
      try
        for I := 0 to Min(CPreviewFrames - 1, LClip.FrameCount - 1) do
        begin
          LSamples[I * 2] := LClip.SampleAt(I, 0);
          LSamples[I * 2 + 1] := LClip.SampleAt(I, 1);
        end;
      finally
        LClip.Free;
      end;
    finally
      for LPiece := Low(TPercussionKind) to High(TPercussionKind) do
        LInstruments[LPiece].Free;
    end;
  end
  else
  begin
    RenderPhysicalDrumStems(LLedger, CPreviewRate, CPreviewFrames, LQual,
      DefaultAcousticProfile, 57001, LPhysRes, nil, nil);
    for I := 0 to CPreviewFrames - 1 do
    begin
      LL := 0.0; LR := 0.0;
      for LStemIdx := 0 to 2 do
        if Length(LPhysRes.Stems[LStemIdx]) >= CPreviewFrames * 2 then
        begin
          LMul := IfThen(LStemIdx = 2, 0.72, 0.88);
          LL := LL + ToFloat64(LPhysRes.Stems[LStemIdx][I * 2]) * LMul;
          LR := LR + ToFloat64(LPhysRes.Stems[LStemIdx][I * 2 + 1]) * LMul;
        end;
      LSamples[I * 2] := ToFloat32(Max(-0.98, Min(0.98, LL)));
      LSamples[I * 2 + 1] := ToFloat32(Max(-0.98, Min(0.98, LR)));
    end;
  end;

  LClip := TAudioClip.Create(CPreviewRate, 2, LSamples);
  try
    AWavBytes := EncodeWavePcm16(LClip);
  finally
    LClip.Free;
  end;
end;

function RenderStudioDrumPreviewMetrics(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LWavBytes: TAudioBytes;
  LMem: TMemoryStream;
  LMetrics: TJSONObject;
  LKey: String;
  LItem: TJSONData;
begin
  RenderStudioDrumPreviewWav(ACatalogRoot, ABody, LWavBytes);
  LMem := TMemoryStream.Create;
  LMetrics := nil;
  try
    if Length(LWavBytes) > 0 then
      LMem.WriteBuffer(LWavBytes[0], Length(LWavBytes));
    LMem.Position := 0;
    LMetrics := AnalyzeStudioWaveStreamMetrics(LMem, 0.0, 0.0, 6);
    Result := TJSONObject.Create;
    try
      Result.Add('ok', True);
      Result.Add('format', 'pythian.studio.drum.preview.metrics.v1');
      Result.Add('percussion_kit', ABody.Get('percussion_kit', 'rich_studio'));
      Result.Add('dry_bypass', JsonBool(ABody, 'dry_bypass', False));
      Result.Add('wav_bytes', Length(LWavBytes));
      Result.Add('wav_sha256', Sha256Bytes(LWavBytes));
      while LMetrics.Count > 0 do
      begin
        LKey := LMetrics.Names[0];
        LItem := LMetrics.Extract(0);
        Result.Add(LKey, LItem);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LMetrics.Free;
    LMem.Free;
  end;
end;

end.
