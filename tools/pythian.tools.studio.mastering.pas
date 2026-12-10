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
unit pythian.tools.studio.mastering;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson;

{ Returns the job's non-destructive mastering manifest (pythian.studio.masters.v1),
  creating an empty in-memory default if no mastered versions exist yet. }
function ReadStudioJobMastersManifest(const ACatalogRoot, AJobId: String): TJSONObject;

{ Full payload for GET /api/studio/masters?job=<id>: manifest + preset catalog +
  whether a source acoustic profile is available for Auto (Match Source). }
function ListStudioJobMasters(const ACatalogRoot, AJobId: String): TJSONObject;

{ Starts non-destructive mastering of a completed track's original mix (part-6)
  on a background thread. Fast tracks (<= ~1 min) often complete within the brief
  750 ms wait window and return status='completed' directly; longer tracks return
  status='running' for polling via ReadStudioMasterTask. }
function StartStudioMasterTask(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Polls an active or recently completed mastering task (GET /api/studio/master-status). }
function ReadStudioMasterTask(const ATaskId: String): TJSONObject;

{ Promotes a saved master as the track's preferred default playback asset, or
  resets default_master_id='' to play the Original Mix by default. }
function SetStudioJobDefaultMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Removes a mastered take from masters.json without touching original part-6. }
function DeleteStudioJobMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Renames a mastered take's label (up to 160 chars) in masters.json. }
function RenameStudioJobMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Opens a verified SHA256 mastered WAV stream for HTTP 206 Range streaming or download. }
function OpenStudioMasterAudio(const ACatalogRoot, AJobId, AMasterId: String;
  out AHash, ALabel: String): TStream;

{ Helper for building safe WAV download filenames. }
function SafeMasterDownloadFilename(const ACatalogRoot, AJobId, AMasterId: String): String;

implementation

uses
  DateUtils,
  jsonparser,
  Math,
  SyncObjs,
  SysUtils,
  pythian.acoustic.profile,
  pythian.audio,
  pythian.mastering,
  pythian.progress,
  pythian.wave.read,
  pythian.tools.listen.assets,
  pythian.tools.studio.jobs,
  pythian.tools.studio.sounds;

const
  CMaxConcurrentMasters = 2;
  CMaxTrackedMasterTasks = 32;
  CSyncWaitMs = 750;

type
  TMasterTaskSlot = record
    TaskId: String;
    JobId: String;
    MasterId: String;
    Status: String;        { running | completed | failed }
    Stage: String;         { master_analyze | master_render | publish | completed | failed }
    ProgressPct: Integer;
    ErrorMessage: String;
    MasterJson: String;
    ManifestJson: String;
    UpdatedMs: Int64;
  end;

  TMasteringWorkerThread = class(TThread)
  private
    FSlotIdx: Integer;
    FCatalogRoot: String;
    FJobId: String;
    FMasterId: String;
    FLabel: String;
    FSettings: TMasteringSettings;
    FSourceProfile: TAcousticProfile;
    procedure OnWorkProgress(const AProgress: TWorkProgress);
  protected
    procedure Execute; override;
  public
    constructor Create(const ASlotIdx: Integer;
      const ACatalogRoot, AJobId, AMasterId, ALabel: String;
      const ASettings: TMasteringSettings;
      const ASourceProfile: TAcousticProfile);
  end;

var
  GMasterLock: TCriticalSection;
  GMasterTasks: array[0..CMaxTrackedMasterTasks - 1] of TMasterTaskSlot;
  GNextTaskSlot: Integer = 0;
  GActiveMasterThreads: Integer = 0;
  GMasterSeq: LongInt = 0;

function NowEpochMs: Int64;
begin
  Result := DateTimeToUnix(Now, False) * Int64(1000) + MilliSecondOfTheSecond(Now);
end;

function Round2(const AValue: Double): Double;
begin
  Result := Round(AValue * 100.0) / 100.0;
end;

function MastersManifestPath(const ACatalogRoot, AJobId: String): String;
begin
  Result := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'masters.json';
end;

function EncodeMasteringMetrics(const AM: TMasteringMetrics): TJSONObject;
var
  LBands: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('valid', AM.Valid);
  Result.Add('sample_rate', AM.SampleRate);
  Result.Add('channels', AM.Channels);
  Result.Add('frame_count', AM.FrameCount);
  Result.Add('integrated_lufs', Round2(AM.IntegratedLufs));
  Result.Add('short_term_max_lufs', Round2(AM.ShortTermMaxLufs));
  Result.Add('lra_lu', Round2(AM.LoudnessRangeLu));
  Result.Add('sample_peak_dbfs', Round2(AM.SamplePeakDbFs));
  Result.Add('true_peak_dbtp', Round2(AM.TruePeakDbTp));
  Result.Add('crest_db', Round2(AM.CrestFactorDb));
  Result.Add('stereo_correlation', Round2(AM.StereoCorrelation));
  LBands := TJSONArray.Create;
  for I := 0 to 3 do LBands.Add(Round2(AM.BandRmsDb[I]));
  Result.Add('band_rms_db', LBands);
end;

function EncodeMasteringSettings(const ASettings: TMasteringSettings): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('preset', MasteringPresetKey(ASettings.Preset));
  Result.Add('target_lufs', Round2(ASettings.TargetLufs));
  Result.Add('ceiling_dbtp', Round2(ASettings.CeilingDbTp));
  Result.Add('high_pass_hz', Round2(ASettings.HighPassHz));
  Result.Add('low_shelf_db', Round2(ASettings.LowShelfDb));
  Result.Add('low_mid_db', Round2(ASettings.LowMidDb));
  Result.Add('presence_db', Round2(ASettings.PresenceDb));
  Result.Add('high_air_db', Round2(ASettings.HighAirDb));
  Result.Add('glue_amount', Round2(ASettings.GlueAmount01));
  Result.Add('warmth', Round2(ASettings.Warmth01));
  Result.Add('stereo_width', Round2(ASettings.StereoWidth));
  Result.Add('mono_below_hz', Round2(ASettings.MonoBelowHz));
  Result.Add('dither', ASettings.DitherEnabled);
end;

function BuildMasteringPresetsCatalog: TJSONArray;
const
  CPresets: array[0..5] of TMasteringPreset = (
    mpAuto, mpStreamingBalanced, mpPunchyLoud, mpWarmAnalog, mpOpenDynamic, mpBassClub);
  CDescs: array[0..5] of String = (
    'Adapts loudness, tonal tilt, and compression from measured audio + learned source profile (never double-squashes dense mixes).',
    'Clean, open loudness for everyday listening and streaming (-14.0 LUFS, -1.0 dBTP, light glue + air).',
    'Tight, forward rock & electronic punch (-10.5 LUFS, -1.0 dBTP, focused low-end + assertive glue).',
    'Smooth top-end rolloff, warm low-mid body, and subtle analog tape hysteresis (-13.0 LUFS, -1.0 dBTP).',
    'Wide dynamic range with minimal compression for acoustic, ambient, or orchestral pieces (-16.0 LUFS, -1.2 dBTP).',
    'Deep mono-anchored sub shelf and firm club-ready limiting (-9.5 LUFS, -0.8 dBTP).'
  );
var
  I: Integer;
  LRow: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(CPresets) do
  begin
    LRow := TJSONObject.Create;
    LRow.Add('id', MasteringPresetKey(CPresets[I]));
    LRow.Add('name', MasteringPresetLabel(CPresets[I]));
    LRow.Add('description', CDescs[I]);
    LRow.Add('defaults', EncodeMasteringSettings(DefaultMasteringSettings(CPresets[I])));
    Result.Add(LRow);
  end;
end;

function LoadJobSourceAcousticProfile(const ACatalogRoot, AJobId: String): TAcousticProfile;
var
  LJob, LResults, LStreamObj: TJSONObject;
  LStreamPath: String;
  LProfNode: TJSONData;
begin
  Result := DefaultAcousticProfile;
  LJob := nil;
  LStreamObj := nil;
  try
    LJob := ReadStudioJob(ACatalogRoot, AJobId);
    LProfNode := nil;
    if (LJob <> nil) and (LJob.Find('results') <> nil) and
       (LJob.Find('results').JSONType = jtObject) then
    begin
      LResults := LJob.Objects['results'];
      if (LResults.Find('acoustic_profile') <> nil) and
         (LResults.Find('acoustic_profile').JSONType = jtObject) then
        LProfNode := LResults.Find('acoustic_profile')
      else if (LResults.Find('playlist_learning') <> nil) and
              (LResults.Find('playlist_learning').JSONType = jtObject) and
              (LResults.Objects['playlist_learning'].Find('acoustic_profile') <> nil) and
              (LResults.Objects['playlist_learning'].Find('acoustic_profile').JSONType = jtObject) then
        LProfNode := LResults.Objects['playlist_learning'].Find('acoustic_profile');
    end;
    if LProfNode = nil then
    begin
      LStreamPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'instrumental-stream-corpus.json';
      if FileExists(LStreamPath) then
      begin
        try
          LStreamObj := ReadStudioJSON(LStreamPath);
          if (LStreamObj <> nil) and (LStreamObj.Find('acoustic_profile') <> nil) and
             (LStreamObj.Find('acoustic_profile').JSONType = jtObject) then
            LProfNode := LStreamObj.Find('acoustic_profile');
        except
          LStreamObj := nil;
        end;
      end;
    end;
    if LProfNode <> nil then
      Result := DecodeStudioAcousticProfile(LProfNode);
  finally
    LStreamObj.Free;
    LJob.Free;
  end;
end;

function ReadStudioJobMastersManifest(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LPath: String;
begin
  LPath := MastersManifestPath(ACatalogRoot, AJobId);
  if FileExists(LPath) then
  begin
    try
      Result := ReadStudioJSON(LPath);
      if (Result <> nil) and (Result.Find('masters') <> nil) and
         (Result.Find('masters').JSONType = jtArray) then
        Exit;
      Result.Free;
    except
    end;
  end;
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.masters.v1');
  Result.Add('job_id', AJobId);
  Result.Add('default_master_id', '');
  Result.Add('masters', TJSONArray.Create);
end;

function ListStudioJobMasters(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LJob: TJSONObject;
  LProf: TAcousticProfile;
begin
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    if LJob.Get('status', '') <> 'completed' then
      raise EAudio.Create('Only completed instrumental tracks can be mastered');
  finally
    LJob.Free;
  end;
  LProf := LoadJobSourceAcousticProfile(ACatalogRoot, AJobId);
  GMasterLock.Acquire;
  try
    Result := ReadStudioJobMastersManifest(ACatalogRoot, AJobId);
  finally
    GMasterLock.Release;
  end;
  Result.Add('has_source_profile', LProf.Valid);
  Result.Add('presets', BuildMasteringPresetsCatalog);
end;

function ParseRequestedSettings(const ABody: TJSONObject;
  const AMasterSeed: Cardinal): TMasteringSettings;
var
  LPreset: TMasteringPreset;
  LHasOverride: Boolean;
  function HasNum(const AKey: String; out AVal: Double): Boolean;
  var
    LN: TJSONData;
  begin
    Result := False;
    if ABody = nil then Exit;
    LN := ABody.Find(AKey);
    if (LN <> nil) and (LN.JSONType in [jtNumber]) then
    begin
      AVal := LN.AsFloat;
      Result := True;
    end;
  end;
var
  LV: Double;
begin
  LPreset := ParseMasteringPreset(ABody.Get('preset', 'auto'));
  Result := DefaultMasteringSettings(LPreset);
  Result.DitherSeed := AMasterSeed;

  LHasOverride := False;
  if HasNum('target_lufs', LV) then begin Result.TargetLufs := LV; LHasOverride := True; end;
  if HasNum('ceiling_dbtp', LV) then begin Result.CeilingDbTp := LV; LHasOverride := True; end;
  if HasNum('high_pass_hz', LV) then begin Result.HighPassHz := LV; LHasOverride := True; end;
  if HasNum('low_shelf_db', LV) then begin Result.LowShelfDb := LV; LHasOverride := True; end;
  if HasNum('low_mid_db', LV) then begin Result.LowMidDb := LV; LHasOverride := True; end;
  if HasNum('presence_db', LV) then begin Result.PresenceDb := LV; LHasOverride := True; end;
  if HasNum('high_air_db', LV) then begin Result.HighAirDb := LV; LHasOverride := True; end;
  if HasNum('glue_amount', LV) then begin Result.GlueAmount01 := LV; LHasOverride := True; end;
  if HasNum('warmth', LV) then begin Result.Warmth01 := LV; LHasOverride := True; end;
  if HasNum('stereo_width', LV) then begin Result.StereoWidth := LV; LHasOverride := True; end;
  if HasNum('mono_below_hz', LV) then begin Result.MonoBelowHz := LV; LHasOverride := True; end;
  if (ABody.Find('dither') <> nil) and (ABody.Find('dither').JSONType = jtBoolean) then
    Result.DitherEnabled := ABody.Booleans['dither'];

  if LHasOverride and ABody.Get('use_custom', False) then
    Result.Preset := mpCustom;

  ValidateMasteringSettings(Result);
end;

function FormatTaskResponseLocked(const ASlot: TMasterTaskSlot): TJSONObject;
var
  LParsed: TJSONData;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.studio.master.task.v1');
  Result.Add('task_id', ASlot.TaskId);
  Result.Add('job_id', ASlot.JobId);
  Result.Add('master_id', ASlot.MasterId);
  Result.Add('status', ASlot.Status);
  Result.Add('stage', ASlot.Stage);
  Result.Add('progress_pct', ASlot.ProgressPct);
  if ASlot.ErrorMessage <> '' then
    Result.Add('error_message', ASlot.ErrorMessage);
  if ASlot.MasterJson <> '' then
  begin
    LParsed := GetJSON(ASlot.MasterJson);
    if LParsed is TJSONObject then Result.Add('master', TJSONObject(LParsed))
    else LParsed.Free;
  end;
  if ASlot.ManifestJson <> '' then
  begin
    LParsed := GetJSON(ASlot.ManifestJson);
    if LParsed is TJSONObject then Result.Add('manifest', TJSONObject(LParsed))
    else LParsed.Free;
  end;
end;

{ TMasteringWorkerThread }

constructor TMasteringWorkerThread.Create(const ASlotIdx: Integer;
  const ACatalogRoot, AJobId, AMasterId, ALabel: String;
  const ASettings: TMasteringSettings;
  const ASourceProfile: TAcousticProfile);
begin
  inherited Create(True);
  FreeOnTerminate := True;
  FSlotIdx := ASlotIdx;
  FCatalogRoot := ACatalogRoot;
  FJobId := AJobId;
  FMasterId := AMasterId;
  FLabel := ALabel;
  FSettings := ASettings;
  FSourceProfile := ASourceProfile;
end;

procedure TMasteringWorkerThread.OnWorkProgress(const AProgress: TWorkProgress);
var
  LPct: Integer;
begin
  if AProgress.Total > 0 then
    LPct := Round((AProgress.Done / AProgress.Total) * 100.0)
  else
    LPct := 0;
  if AProgress.Stage = 'master_analyze' then
    LPct := Min(35, Round(LPct * 0.35))
  else if AProgress.Stage = 'master_render' then
    LPct := 35 + Min(60, Round(LPct * 0.60));

  GMasterLock.Acquire;
  try
    GMasterTasks[FSlotIdx].Stage := AProgress.Stage;
    GMasterTasks[FSlotIdx].ProgressPct := LPct;
    GMasterTasks[FSlotIdx].UpdatedMs := NowEpochMs;
  finally
    GMasterLock.Release;
  end;
end;

procedure TMasteringWorkerThread.Execute;
var
  LInStream: TStream;
  LReader: TWaveFrameReader;
  LWriter: TListeningAssetWriter;
  LHash, LLabel: String;
  LRep: TMasteringReport;
  LAsset, LEntry, LMetrics, LManifest, LJobMeta: TJSONObject;
  LMastersArr: TJSONArray;
  LNowMs, LScoreFrames: Int64;
  LWavDurSec, LScoreDurSec, LTailDurSec: Double;
begin
  LInStream := nil;
  LReader := nil;
  LWriter := nil;
  LAsset := nil;
  try
    try
      LInStream := OpenStudioInstrumentalAudio(FCatalogRoot, FJobId, 6, LHash);
      LReader := TWaveFrameReader.Create(LInStream);
      LWriter := TListeningAssetWriter.Create(FCatalogRoot, FJobId + '-' + FMasterId);

      LRep := MasterWaveStream(LReader, LWriter, FSettings, FSourceProfile, OnWorkProgress);
      LAsset := LWriter.Finish;

      GMasterLock.Acquire;
      try
        GMasterTasks[FSlotIdx].Stage := 'publish';
        GMasterTasks[FSlotIdx].ProgressPct := 96;
      finally
        GMasterLock.Release;
      end;

      LNowMs := NowEpochMs;
      LLabel := Trim(FLabel);
      if LLabel = '' then
      begin
        if LRep.Plan.Origin = 'auto_source_matched' then
          LLabel := 'Auto (Match Source)'
        else if LRep.Plan.Origin = 'auto_self_balanced' then
          LLabel := 'Auto (Self-Balanced)'
        else
          LLabel := MasteringPresetLabel(LRep.Plan.Settings.Preset);
      end;

      LEntry := TJSONObject.Create;
      try
        LEntry.Add('master_id', FMasterId);
        LEntry.Add('label', LLabel);
        LEntry.Add('preset', MasteringPresetKey(LRep.Plan.Settings.Preset));
        LEntry.Add('origin', LRep.Plan.Origin);
        LEntry.Add('summary', LRep.Plan.SummaryText);
        LEntry.Add('created_at_ms', LNowMs);
        LEntry.Add('storage', 'listening');
        LEntry.Add('wav_sha256', LAsset.Strings['sha256']);
        LEntry.Add('wav_bytes', LAsset.Int64s['bytes']);
        LEntry.Add('sample_rate', LAsset.Integers['sample_rate']);
        LEntry.Add('channels', LAsset.Integers['channels']);
        LEntry.Add('frame_count', LAsset.Int64s['frames']);
        LWavDurSec := Round((Double(LAsset.Int64s['frames']) / Max(1.0, Double(LAsset.Integers['sample_rate']))) * 1000.0) / 1000.0;
        LScoreDurSec := LWavDurSec;
        LScoreFrames := 0;
        try
          LJobMeta := ReadStudioJob(FCatalogRoot, FJobId);
          try
            if (LJobMeta.Find('results') <> nil) and (LJobMeta.Find('results').JSONType = jtObject) and
               (LJobMeta.Objects['results'].Find('decisions') <> nil) and
               (LJobMeta.Objects['results'].Find('decisions').JSONType = jtObject) then
              LScoreFrames := LJobMeta.Objects['results'].Objects['decisions'].Get('music_frames', Int64(0));
            if LScoreFrames > 0 then
              LScoreDurSec := Round((Double(LScoreFrames) / Max(1.0, Double(LAsset.Integers['sample_rate']))) * 1000.0) / 1000.0;
          finally
            LJobMeta.Free;
          end;
        except
          LScoreDurSec := LWavDurSec;
        end;
        LTailDurSec := Max(0.0, Round((LWavDurSec - LScoreDurSec) * 1000.0) / 1000.0);
        LEntry.Add('score_duration_sec', LScoreDurSec);
        LEntry.Add('wav_duration_sec', LWavDurSec);
        LEntry.Add('tail_duration_sec', LTailDurSec);
        LEntry.Add('settings', EncodeMasteringSettings(LRep.Plan.Settings));

        LMetrics := TJSONObject.Create;
        LMetrics.Add('input_lufs', Round2(LRep.InputMetrics.IntegratedLufs));
        LMetrics.Add('output_lufs', Round2(LRep.OutputMetrics.IntegratedLufs));
        LMetrics.Add('input_true_peak_dbtp', Round2(LRep.InputMetrics.TruePeakDbTp));
        LMetrics.Add('output_true_peak_dbtp', Round2(LRep.OutputMetrics.TruePeakDbTp));
        LMetrics.Add('input_lra_lu', Round2(LRep.InputMetrics.LoudnessRangeLu));
        LMetrics.Add('output_lra_lu', Round2(LRep.OutputMetrics.LoudnessRangeLu));
        LMetrics.Add('input_crest_db', Round2(LRep.InputMetrics.CrestFactorDb));
        LMetrics.Add('output_crest_db', Round2(LRep.OutputMetrics.CrestFactorDb));
        LMetrics.Add('gain_applied_db', Round2(LRep.GainAppliedDb));
        LMetrics.Add('max_limiter_gr_db', Round2(LRep.MaxLimiterGrDb));
        LMetrics.Add('max_comp_gr_db', Round2(LRep.MaxCompGrDb));
        LMetrics.Add('crest_guard_scale', Round2(LRep.Plan.CrestGuardScale));
        LEntry.Add('metrics', LMetrics);

        GMasterLock.Acquire;
        try
          LManifest := ReadStudioJobMastersManifest(FCatalogRoot, FJobId);
          try
            if LManifest.Find('original_metrics') <> nil then
              LManifest.Delete('original_metrics');
            LManifest.Add('original_metrics', EncodeMasteringMetrics(LRep.InputMetrics));
            LMastersArr := LManifest.Arrays['masters'];
            LMastersArr.Add(LEntry.Clone);
            ReplaceStudioJSON(MastersManifestPath(FCatalogRoot, FJobId), LManifest);

            GMasterTasks[FSlotIdx].MasterJson := LEntry.AsJSON;
            GMasterTasks[FSlotIdx].ManifestJson := LManifest.AsJSON;
            GMasterTasks[FSlotIdx].Status := 'completed';
            GMasterTasks[FSlotIdx].Stage := 'completed';
            GMasterTasks[FSlotIdx].ProgressPct := 100;
            GMasterTasks[FSlotIdx].UpdatedMs := NowEpochMs;
          finally
            LManifest.Free;
          end;
        finally
          GMasterLock.Release;
        end;
      finally
        LEntry.Free;
      end;
    except
      on E: Exception do
      begin
        GMasterLock.Acquire;
        try
          GMasterTasks[FSlotIdx].Status := 'failed';
          GMasterTasks[FSlotIdx].Stage := 'failed';
          GMasterTasks[FSlotIdx].ErrorMessage := E.Message;
          GMasterTasks[FSlotIdx].UpdatedMs := NowEpochMs;
        finally
          GMasterLock.Release;
        end;
      end;
    end;
  finally
    LAsset.Free;
    LWriter.Free;
    LReader.Free;
    LInStream.Free;
    InterlockedDecrement(GActiveMasterThreads);
  end;
end;

function StartStudioMasterTask(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LMasterId, LTaskId, LLabel: String;
  LJob: TJSONObject;
  LSettings: TMasteringSettings;
  LProf: TAcousticProfile;
  LSeq, LNowMs: Int64;
  LSlotIdx, LWaited: Integer;
  LWorker: TMasteringWorkerThread;
begin
  if ABody = nil then
    raise EAudio.Create('Mastering payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  if LJobId = '' then
    raise EAudio.Create('Select a completed track before mastering');

  LJob := ReadStudioJob(ACatalogRoot, LJobId);
  try
    if LJob.Get('status', '') <> 'completed' then
      raise EAudio.Create('Track must be completed before mastering');
  finally
    LJob.Free;
  end;

  LNowMs := NowEpochMs;
  LSeq := InterlockedIncrement(GMasterSeq);
  LMasterId := 'master-' + IntToStr(LNowMs) + '-' + IntToStr(LSeq);
  LTaskId := 'mtask-' + IntToStr(LNowMs) + '-' + IntToStr(LSeq);
  LLabel := Copy(Trim(ABody.Get('label', '')), 1, 160);
  LSettings := ParseRequestedSettings(ABody, Cardinal(LNowMs and $FFFFFFFF) xor Cardinal((LSeq * 2654435761) and $FFFFFFFF));
  LProf := LoadJobSourceAcousticProfile(ACatalogRoot, LJobId);

  if InterlockedIncrement(GActiveMasterThreads) > CMaxConcurrentMasters then
  begin
    InterlockedDecrement(GActiveMasterThreads);
    raise EAudio.Create('Mastering is already busy with two tracks; wait a moment and try again.');
  end;

  GMasterLock.Acquire;
  try
    LSlotIdx := GNextTaskSlot mod CMaxTrackedMasterTasks;
    Inc(GNextTaskSlot);
    GMasterTasks[LSlotIdx].TaskId := LTaskId;
    GMasterTasks[LSlotIdx].JobId := LJobId;
    GMasterTasks[LSlotIdx].MasterId := LMasterId;
    GMasterTasks[LSlotIdx].Status := 'running';
    GMasterTasks[LSlotIdx].Stage := 'master_analyze';
    GMasterTasks[LSlotIdx].ProgressPct := 0;
    GMasterTasks[LSlotIdx].ErrorMessage := '';
    GMasterTasks[LSlotIdx].MasterJson := '';
    GMasterTasks[LSlotIdx].ManifestJson := '';
    GMasterTasks[LSlotIdx].UpdatedMs := LNowMs;
  finally
    GMasterLock.Release;
  end;

  LWorker := TMasteringWorkerThread.Create(
    LSlotIdx, ACatalogRoot, LJobId, LMasterId, LLabel, LSettings, LProf);
  LWorker.Start;

  { Brief wait so short tracks (32s - 1m) return completed immediately without an extra poll }
  LWaited := 0;
  while LWaited < CSyncWaitMs do
  begin
    Sleep(25);
    Inc(LWaited, 25);
    GMasterLock.Acquire;
    try
      if (GMasterTasks[LSlotIdx].TaskId = LTaskId) and
         (GMasterTasks[LSlotIdx].Status <> 'running') then
      begin
        Result := FormatTaskResponseLocked(GMasterTasks[LSlotIdx]);
        Exit;
      end;
    finally
      GMasterLock.Release;
    end;
  end;

  GMasterLock.Acquire;
  try
    Result := FormatTaskResponseLocked(GMasterTasks[LSlotIdx]);
  finally
    GMasterLock.Release;
  end;
end;

function ReadStudioMasterTask(const ATaskId: String): TJSONObject;
var
  I: Integer;
begin
  if Trim(ATaskId) = '' then
    raise EAudio.Create('Mastering task ID is required');
  GMasterLock.Acquire;
  try
    for I := 0 to CMaxTrackedMasterTasks - 1 do
      if GMasterTasks[I].TaskId = ATaskId then
        Exit(FormatTaskResponseLocked(GMasterTasks[I]));
  finally
    GMasterLock.Release;
  end;
  raise EAudio.Create('Mastering task not found: ' + ATaskId);
end;

function SetStudioJobDefaultMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LMasterId: String;
  LManifest: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LFound: Boolean;
begin
  if ABody = nil then
    raise EAudio.Create('Default master payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  LMasterId := Trim(ABody.Get('master_id', ''));
  if LJobId = '' then
    raise EAudio.Create('job_id is required');

  GMasterLock.Acquire;
  try
    LManifest := ReadStudioJobMastersManifest(ACatalogRoot, LJobId);
    try
      if LMasterId <> '' then
      begin
        LArr := LManifest.Arrays['masters'];
        LFound := False;
        for I := 0 to LArr.Count - 1 do
          if (LArr[I].JSONType = jtObject) and
             (LArr.Objects[I].Get('master_id', '') = LMasterId) then
          begin
            LFound := True;
            Break;
          end;
        if not LFound then
          raise EAudio.Create('Master version not found: ' + LMasterId);
      end;
      if LManifest.Find('default_master_id') <> nil then
        LManifest.Delete('default_master_id');
      LManifest.Add('default_master_id', LMasterId);
      ReplaceStudioJSON(MastersManifestPath(ACatalogRoot, LJobId), LManifest);
      Result := TJSONObject(LManifest.Clone);
    finally
      LManifest.Free;
    end;
  finally
    GMasterLock.Release;
  end;
end;

function DeleteStudioJobMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LMasterId: String;
  LManifest: TJSONObject;
  LArr, LNewArr: TJSONArray;
  I: Integer;
  LRemoved: Boolean;
begin
  if ABody = nil then
    raise EAudio.Create('Master delete payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  LMasterId := Trim(ABody.Get('master_id', ''));
  if (LJobId = '') or (LMasterId = '') then
    raise EAudio.Create('job_id and master_id are required');

  GMasterLock.Acquire;
  try
    LManifest := ReadStudioJobMastersManifest(ACatalogRoot, LJobId);
    try
      LArr := LManifest.Arrays['masters'];
      LNewArr := TJSONArray.Create;
      LRemoved := False;
      for I := 0 to LArr.Count - 1 do
      begin
        if (LArr[I].JSONType = jtObject) and
           (LArr.Objects[I].Get('master_id', '') = LMasterId) then
          LRemoved := True
        else
          LNewArr.Add(LArr[I].Clone);
      end;
      if not LRemoved then
      begin
        LNewArr.Free;
        raise EAudio.Create('Master version not found: ' + LMasterId);
      end;
      LManifest.Delete('masters');
      LManifest.Add('masters', LNewArr);
      if LManifest.Get('default_master_id', '') = LMasterId then
      begin
        LManifest.Delete('default_master_id');
        LManifest.Add('default_master_id', '');
      end;
      ReplaceStudioJSON(MastersManifestPath(ACatalogRoot, LJobId), LManifest);
      Result := TJSONObject(LManifest.Clone);
    finally
      LManifest.Free;
    end;
  finally
    GMasterLock.Release;
  end;
end;

function RenameStudioJobMaster(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LJobId, LMasterId, LLabel: String;
  LManifest: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LFound: Boolean;
begin
  if ABody = nil then
    raise EAudio.Create('Master rename payload is required');
  LJobId := Trim(ABody.Get('job_id', ''));
  LMasterId := Trim(ABody.Get('master_id', ''));
  LLabel := Copy(Trim(ABody.Get('label', '')), 1, 160);
  if (LJobId = '') or (LMasterId = '') or (LLabel = '') then
    raise EAudio.Create('job_id, master_id, and non-empty label are required');

  GMasterLock.Acquire;
  try
    LManifest := ReadStudioJobMastersManifest(ACatalogRoot, LJobId);
    try
      LArr := LManifest.Arrays['masters'];
      LFound := False;
      for I := 0 to LArr.Count - 1 do
        if (LArr[I].JSONType = jtObject) and
           (LArr.Objects[I].Get('master_id', '') = LMasterId) then
        begin
          LArr.Objects[I].Strings['label'] := LLabel;
          LFound := True;
          Break;
        end;
      if not LFound then
        raise EAudio.Create('Master version not found: ' + LMasterId);
      ReplaceStudioJSON(MastersManifestPath(ACatalogRoot, LJobId), LManifest);
      Result := TJSONObject(LManifest.Clone);
    finally
      LManifest.Free;
    end;
  finally
    GMasterLock.Release;
  end;
end;

function OpenStudioMasterAudio(const ACatalogRoot, AJobId, AMasterId: String;
  out AHash, ALabel: String): TStream;
var
  LManifest, LEntry: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LPath: String;
  LBytes: Int64;
begin
  AHash := '';
  ALabel := '';
  if (Trim(AJobId) = '') or (Trim(AMasterId) = '') then
    raise EAudio.Create('job_id and master_id are required');

  LEntry := nil;
  GMasterLock.Acquire;
  try
    LManifest := ReadStudioJobMastersManifest(ACatalogRoot, AJobId);
    try
      LArr := LManifest.Arrays['masters'];
      for I := 0 to LArr.Count - 1 do
        if (LArr[I].JSONType = jtObject) and
           (LArr.Objects[I].Get('master_id', '') = AMasterId) then
        begin
          LEntry := TJSONObject(LArr.Objects[I].Clone);
          Break;
        end;
    finally
      LManifest.Free;
    end;
  finally
    GMasterLock.Release;
  end;

  if LEntry = nil then
    raise EAudio.Create('Mastered version not found: ' + AMasterId);
  try
    AHash := LEntry.Strings['wav_sha256'];
    ALabel := LEntry.Get('label', 'mastered');
    LBytes := LEntry.Int64s['wav_bytes'];
    LPath := ListeningAssetPath(ACatalogRoot, AHash);
    VerifyListeningAsset(LPath, AHash, LBytes);
    Result := OpenStudioReadStream(LPath);
  finally
    LEntry.Free;
  end;
end;

function SanitizeFilenamePart(const S: String): String;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if ((C >= 'a') and (C <= 'z')) or ((C >= 'A') and (C <= 'Z')) or
       ((C >= '0') and (C <= '9')) or (C = '-') or (C = '_') then
      Result := Result + C
    else if (C = ' ') or (C = '.') or (C = '/') then
    begin
      if (Length(Result) > 0) and (Result[Length(Result)] <> '-') then
        Result := Result + '-';
    end;
    if Length(Result) >= 48 then Break;
  end;
  while (Length(Result) > 0) and (Result[Length(Result)] = '-') do
    Delete(Result, Length(Result), 1);
  if Result = '' then Result := 'pythian-track';
end;

function SafeMasterDownloadFilename(const ACatalogRoot, AJobId, AMasterId: String): String;
var
  LManifest: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LSuffix: String;
begin
  LSuffix := 'original-mix';
  if Trim(AMasterId) <> '' then
  begin
    LSuffix := 'mastered';
    GMasterLock.Acquire;
    try
      LManifest := ReadStudioJobMastersManifest(ACatalogRoot, AJobId);
      try
        LArr := LManifest.Arrays['masters'];
        for I := 0 to LArr.Count - 1 do
          if (LArr[I].JSONType = jtObject) and
             (LArr.Objects[I].Get('master_id', '') = AMasterId) then
          begin
            LSuffix := SanitizeFilenamePart(LArr.Objects[I].Get('preset', 'mastered'));
            Break;
          end;
      finally
        LManifest.Free;
      end;
    finally
      GMasterLock.Release;
    end;
  end;
  Result := SanitizeFilenamePart(AJobId) + '-' + LSuffix + '.wav';
end;

initialization
  GMasterLock := TCriticalSection.Create;

finalization
  while InterlockedCompareExchange(GActiveMasterThreads, 0, 0) <> 0 do
    Sleep(10);
  GMasterLock.Free;

end.
