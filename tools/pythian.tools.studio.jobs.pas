(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.jobs;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson, pythian.tools.json,
  pythian.audio, pythian.tools.studio.schema;

const
  StudioJobWriteFormat = pythian.tools.studio.schema.StudioJobWriteFormat;
  StudioJobFormat = 'pythian.studio.job.v1';
  StudioJobsFormat = 'pythian.studio.jobs.v1';
  StudioTimeoutMessage = 'Time limit reached. Try a shorter selection or smaller operation.';
  LegacyGenericStudioFailureMessage =
    'Native Studio work failed; inspect retained details and correct the input';
  MaximumStudioJobs = 4096;
  StudioJobRecyclePercent = 10;
  StudioJobTrashLimit = 1024;
  MaximumStudioQueuedJobs = 128;
  MaximumStudioJobSeconds = 600;
  MaximumStudioTrainingSeconds = 7200;
  MaximumStudioLibrarySeconds = 7200;
  MaximumStudioSessionSeconds = 172800;
  MaximumStudioJobMemoryBytes = 128 * 1024 * 1024;
  MaximumStudioJobSourceBytes: Int64 = 34359738368;
  MaximumStudioJobFeatures = 500000;

type
  EStudioJobCancelled = class(EAudio);
  EStudioJobTimeout = class(EAudio);

{ Owned detached results; no source PCM reads, WFC or worker launch here. }
function ParseStudioJobWrite(const AText: RawByteString): TJSONObject;
{ Collection verification and audition learning can read hours of source audio.
  Both worker and supervisor use the declared finite job policy. }
function StudioJobRuntimeSeconds(const AKind: String): Integer;
function IsStudioInstrumentalJob(const AKind: String): Boolean;
function IsStudioInstrumentalFollowup(const AKind: String): Boolean;
function ReadStudioInstrumentalParent(const ACatalogRoot: String;
  const ARequest: TJSONObject): TJSONObject;
function StudioJobRequestRuntimeSeconds(const ARequest: TJSONObject): Integer;
function PrepareStudioJob(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
function EnqueueStudioJob(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
{ Automatically recycles oldest terminal jobs into catalog/studio/trash when
  retained jobs reach ACap (freeing at least ARecyclePercent% of ACap).
  Priority: already-removed -> utility/failed/cancelled -> ungrouped completed
  -> album/parent tracks; never recycles queued or running jobs. }
function RecycleOldestStudioJobs(const ACatalogRoot: String;
  const ACap: Integer = MaximumStudioJobs;
  const ARecyclePercent: Integer = StudioJobRecyclePercent): Integer;
function ListStudioJobs(const ACatalogRoot: String): TJSONObject;
function ReadStudioJob(const ACatalogRoot, AJobId: String): TJSONObject;
function CancelStudioJob(const ACatalogRoot, AJobId: String): TJSONObject;
{ Named output playlists reference completed jobs and their existing audio.
  Listing never opens audio; saving changes metadata only, with idempotent retry. }
function ListStudioSongs(const ACatalogRoot: String): TJSONObject;
function SaveStudioSong(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;

{ Worker/supervisor boundary. Recovery is permitted only after the supervisor
  has established that no worker for this catalog remains alive. }
function ReadStudioJobRequest(const ACatalogRoot, AJobId: String): TJSONObject;
function ClaimStudioJob(const ACatalogRoot, AJobId: String;
  const ASlotIndex: Integer = 0): TJSONObject;
procedure AdvanceStudioJob(const ACatalogRoot, AJobId, AStatus, AStage: String;
  const ADone, ATotal: Int64; const AResults: TJSONObject = nil;
  const AErrorCode: String = ''; const AErrorMessage: String = '';
  const AProgressUnit: String = ''; const AProgressPass: Integer = 0;
  const AWorkflow: TJSONObject = nil);
function StudioJobCancelled(const ACatalogRoot, AJobId: String): Boolean;
procedure ReleaseStudioWorker(const ACatalogRoot: String;
  const AStream: Boolean = False; const ASlotIndex: Integer = 0);
function StudioWorkerLockDirectory(const ACatalogRoot: String;
  const AStream: Boolean = False; const ASlotIndex: Integer = 0): String;
function StudioWorkerLockDirectories(const ACatalogRoot: String): TStringList;
procedure RecoverStudioJobs(const ACatalogRoot: String; const AWorkerStopped: Boolean);
function StudioJobDirectory(const ACatalogRoot, AJobId: String): String;
procedure TouchStudioJobsListingStamp(const ACatalogRoot: String);
{ Safe, concise, path-redacted error text for UI display and job summaries. }
function SanitizeStudioFailureText(const AClassName, AMessage: String): String;
function SanitizeStudioFailureLine(const ALine: String): String;
function ReadStudioJobFailureDetail(const ACatalogRoot, AJobId: String): String;
function StudioFileLastWriteUtcMs(const APath: String): Int64;
function ReadStudioJobCreatedAtMs(const ACatalogRoot, AJobId: String): Int64;
function ExtractStudioJobDurationMs(const AResults, ARequest: TJSONObject): Int64;
{ Creates only the private parent. The fresh leaf remains absent for importer
  and library staging; it must be outside both durable catalog and library.
  PYTHIAN_STUDIO_STAGE_ROOT optionally selects a short host staging root instead
  of cwd/build/studio-stages. It is host configuration, never a browser path. }
function ReserveStudioJobStage(const ACatalogRoot, ALibraryRoot, AJobId,
  APurpose: String): String;
{ Original bytes, including fpjson UTF8String, without host code-page conversion. }
function StudioTextHash(const AText: RawByteString): String;
function ReadStudioJSON(const APath: String): TJSONObject;
function OpenStudioReadStream(const APath: String): TFileStream;
function OpenStudioInstrumentalAudio(const ACatalogRoot, AJobId: String;
  const APart: Integer; out AHash: String): TStream;
procedure WriteStudioJSONNew(const APath: String; const AObject: TJSONObject);
{ Mutable bounded checkpoints only; immutable job/identity records use New. }
procedure ReplaceStudioJSON(const APath: String; const AObject: TJSONObject);
procedure ReplaceStudioBinary(const APath: String; const ABytes: TAudioBytes;
  const AMaximumBytes: Integer = 1048576);
procedure WriteStudioBinaryNew(const APath: String; const ABytes: TAudioBytes;
  const AMaximumBytes: Integer = 1048576);

implementation

uses
  SysUtils,
  DateUtils,
  Math,
  jsonparser,
  jsonscanner,
  pythian.music.decisions,
  pythian.hash,
  pythian.percussion,
  pythian.tone.rig,
  pythian.wave.stream,
  pythian.tools.path,
  pythian.tools.studio.instrumental.config,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.sounds,
  pythian.tools.studio.styles,
  pythian.tools.studio.blend,
  pythian.tools.annotations.catalog,
  pythian.tools.annotations.sourceguard,
  pythian.tools.listen.assets,
  pythian.tools.studio.projects,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.inpaint
  {$IFDEF MSWINDOWS}, Windows{$ENDIF};

const
  CJobWriterWaitMilliseconds = 2000;

var
  GJobsLock: TRTLCriticalSection;

function IsStudioInstrumentalJob(const AKind: String): Boolean;
begin
  Result := StudioInstrumentalWriteFields(AKind) <> '';
end;

function IsStudioInstrumentalFollowup(const AKind: String): Boolean;
begin
  Result := (AKind = 'instrumental_reperform') or (AKind = 'instrumental_regenerate');
end;

function StudioJobRuntimeSeconds(const AKind: String): Integer;
begin
  if (AKind = 'instrumental_style') or IsStudioInstrumentalFollowup(AKind) then
    Result := MaximumStudioSessionSeconds
  else if (AKind = 'library_refresh') or (AKind = 'library_prepare') or (AKind = 'clip_save') then
    Result := MaximumStudioLibrarySeconds
  else
    Result := MaximumStudioJobSeconds;
end;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function StudioJobRequestRuntimeSeconds(const ARequest: TJSONObject): Integer;
var
  LValue: TJSONData;
  LMaximum: Integer;
begin
  LValue := ARequest.Find('worker_seconds');
  if LValue = nil then
    Exit(MaximumStudioJobSeconds);
  LMaximum := StudioJobRuntimeSeconds(ARequest.Strings['kind']);
  if (ARequest.Strings['kind'] = 'instrumental_generate') and
    (ARequest.Find('project_snapshot') <> nil) and
    (ARequest.Objects['project_snapshot'].Find('playlist') <> nil) then
    LMaximum := MaximumStudioSessionSeconds;
  Need((LValue.JSONType = jtNumber) and (LValue.AsFloat = LValue.AsInt64) and
    (LValue.AsInt64 >= 1) and
    (LValue.AsInt64 <= LMaximum),
    'Stored job runtime budget exceeds its supported policy');
  Result := LValue.AsInteger;
end;

function SafeId(const AText: String): Boolean;
var
  LCharacter: Char;
begin
  Result := (Length(AText) >= 1) and (Length(AText) <= 64);
  for LCharacter in AText do
  begin
    Result := Result and (LCharacter in ['a'..'z', 'A'..'Z', '0'..'9', '_', '-']);
  end;
  Result := Result and (UpperCase(AText) <> 'CON') and (UpperCase(AText) <> 'PRN') and
    (UpperCase(AText) <> 'AUX') and (UpperCase(AText) <> 'NUL') and
    not ((Length(AText) = 4) and
    ((Copy(UpperCase(AText), 1, 3) = 'COM') or
     (Copy(UpperCase(AText), 1, 3) = 'LPT')) and (AText[4] in ['1'..'9']));
end;

procedure CheckPath(const APath: String); forward;

function ValidHash(const AText: String): Boolean;
var
  LCharacter: Char;
begin
  Result := Length(AText) = 64;
  for LCharacter in AText do
  begin
    Result := Result and (LCharacter in ['0'..'9', 'a'..'f']);
  end;
end;

function ReserveStudioJobStage(const ACatalogRoot, ALibraryRoot, AJobId,
  APurpose: String): String;
var
  LBase: String;
  LCatalog: String;
  LLibrary: String;
  LGuid: TGuid;
begin
  Need(SafeId(AJobId) and SafeId(APurpose), 'Invalid Studio staging identity');
  LCatalog := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot));
  LLibrary := IncludeTrailingPathDelimiter(ExpandFileName(ALibraryRoot));
  LBase := SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_STAGE_ROOT');
  if LBase = '' then
    LBase := 'build' + PathDelim + 'studio-stages';
  LBase := IncludeTrailingPathDelimiter(ExpandFileName(
    IncludeTrailingPathDelimiter(LBase) +
    Copy(StudioTextHash('studio-stage-catalog-v1|' + LCatalog), 1, 16)));
  Need((Pos(LowerCase(LCatalog), LowerCase(LBase)) <> 1) and
    (Pos(LowerCase(LBase), LowerCase(LCatalog)) <> 1) and
    (Pos(LowerCase(LLibrary), LowerCase(LBase)) <> 1) and
    (Pos(LowerCase(LBase), LowerCase(LLibrary)) <> 1),
    'Studio import staging must be separate from catalog and library');
  CheckPath(LBase);
  Need(ForceDirectories(LBase), 'Cannot create private Studio staging parent');
  CreateGUID(LGuid);
  { Keep the stage path short enough for native importer hash subdirectories.
    The GUID provides leaf uniqueness; job/purpose remain in durable receipts. }
  Result := LBase + Copy(GUIDToString(LGuid), 2, 36);
  CheckPath(Result);
  Need(not FileExists(Result) and not DirectoryExists(Result), 'Studio stage already exists');
end;

function Text(const AObject: TJSONObject; const AKey: String;
  const ARequired: Boolean = True): String;
var
  LValue: TJSONData;
begin
  LValue := AObject.Find(AKey);
  if (LValue = nil) and not ARequired then
  begin
    Exit('');
  end;
  Need((LValue <> nil) and (LValue.JSONType = jtString), 'Missing or invalid ' + AKey);
  Result := LValue.AsString;
  Need(Length(Result) <= 2048, 'Text exceeds job bound');
end;

function Number(const AObject: TJSONObject; const AKey: String): Int64;
var
  LValue: TJSONData;
begin
  LValue := AObject.Find(AKey);
  Need((LValue <> nil) and (LValue.JSONType = jtNumber) and
    (TJSONNumber(LValue).NumberType in [ntInteger, ntInt64]), 'Exact integer required for ' + AKey);
  Result := LValue.AsInt64;
end;

procedure Keys(const AObject: TJSONObject; const AAllowed: String);
var
  LIndex: Integer;
begin
  for LIndex := 0 to AObject.Count - 1 do
  begin
    Need(Pos('|' + AObject.Names[LIndex] + '|', AAllowed) > 0, 'Unsupported job field');
  end;
end;

function StudioTextHash(const AText: RawByteString): String;
begin
  Result := HashNativeText(AText);
end;

procedure CheckPath(const APath: String);
var
  LPath: String;
  LParent: String;
  LAttributes: LongInt;
begin
  LPath := ExcludeTrailingPathDelimiter(ExpandFileName(APath));
  repeat
    if FileExists(NativeFilePath(LPath)) or DirectoryExists(NativeFilePath(LPath)) then
    begin
      LAttributes := FileGetAttr(NativeFilePath(LPath));
      Need(LAttributes >= 0, 'Cannot inspect Studio storage');
      {$IFDEF MSWINDOWS}
      Need((LAttributes and FILE_ATTRIBUTE_REPARSE_POINT) = 0,
        'Studio storage must not traverse links');
      {$ELSE}
      Need((LAttributes and faSymLink) = 0, 'Studio storage must not traverse links');
      {$ENDIF}
    end;
    LParent := ExtractFileDir(LPath);
    if LParent = LPath then
    begin
      Break;
    end;
    LPath := LParent;
  until LPath = '';
end;

procedure CheckLeafNotLink(const APath: String);
var
  LAttributes: LongInt;
begin
  LAttributes := FileGetAttr(NativeFilePath(APath));
  if LAttributes < 0 then Exit;
  {$IFDEF MSWINDOWS}
  Need((LAttributes and FILE_ATTRIBUTE_REPARSE_POINT) = 0,
    'Studio storage must not traverse links');
  {$ELSE}
  Need((LAttributes and faSymLink) = 0, 'Studio storage must not traverse links');
  {$ENDIF}
end;

const
  MaxStudioJobWriteBytes = 2 * 1024 * 1024;
  MaxStudioRecordBytes = 8 * 1024 * 1024;

function ParseStudioRecordJSON(const AText: RawByteString;
  const AMaximumBytes: Integer): TJSONObject;
var
  LValue: TJSONData;
begin
  Need((Length(AText) > 0) and (Length(AText) <= AMaximumBytes), 'Job JSON exceeds byte bound');
  try
    LValue := ParseNativeJSON(AText, AMaximumBytes, 16);
  except
    on LException: EJSON do
    begin
      raise EAudio.Create('Malformed job JSON');
    end;
    on LException: EParserError do
    begin
      raise EAudio.Create('Malformed job JSON');
    end;
  end;
  if LValue.JSONType <> jtObject then
  begin
    LValue.Free;
    raise EAudio.Create('Job JSON must be an object');
  end;
  Result := TJSONObject(LValue);
end;

function ReadStudioJSONFast(const APath: String): TJSONObject;
var
  LStream: TFileStream;
  LText: RawByteString;
begin
  CheckLeafNotLink(APath);
  LStream := TFileStream.Create(NativeFilePath(APath), fmOpenRead or fmShareDenyWrite);
  try
    Need((LStream.Size > 0) and (LStream.Size <= MaxStudioRecordBytes), 'Studio record exceeds byte bound');
    SetLength(LText, Integer(LStream.Size));
    LStream.ReadBuffer(LText[1], Length(LText));
  finally
    LStream.Free;
  end;
  Result := ParseStudioRecordJSON(LText, MaxStudioRecordBytes);
end;

function JobsRoot(const ACatalogRoot: String): String;
begin
  CheckPath(ACatalogRoot);
  Need(DirectoryExists(ACatalogRoot), 'Catalog root does not exist');
  Result := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) + 'studio' +
    PathDelim + 'jobs';
  CheckPath(Result);
end;

function StudioJobDirectory(const ACatalogRoot, AJobId: String): String;
begin
  Need(SafeId(AJobId), 'Invalid job identifier');
  Result := JobsRoot(ACatalogRoot) + PathDelim + AJobId;
  CheckPath(Result);
end;

function ParseStudioJobWrite(const AText: RawByteString): TJSONObject;
begin
  Result := ParseStudioRecordJSON(AText, MaxStudioJobWriteBytes);
end;

function OpenStudioReadStream(const APath: String): TFileStream;
var
  LStarted: QWord;
begin
  CheckPath(APath);
  LStarted := GetTickCount64;
  repeat
    try
      Exit(TFileStream.Create(NativeFilePath(APath), fmOpenRead or fmShareDenyWrite));
    except
      on E: EFOpenError do
      begin
        {$IFDEF MSWINDOWS}
        if not (GetLastError in [ERROR_SHARING_VIOLATION, ERROR_LOCK_VIOLATION]) or
          (GetTickCount64 - LStarted >= 2000) then raise;
        Sleep(5);
        {$ELSE}
        raise;
        {$ENDIF}
      end;
    end;
  until False;
end;

function ReadStudioJSON(const APath: String): TJSONObject;
var
  LStream: TFileStream;
  LText: RawByteString;
begin
  LStream := OpenStudioReadStream(APath);
  try
    Need((LStream.Size > 0) and (LStream.Size <= MaxStudioRecordBytes), 'Studio record exceeds byte bound');
    SetLength(LText, Integer(LStream.Size));
    LStream.ReadBuffer(LText[1], Length(LText));
  finally
    LStream.Free;
  end;
  Result := ParseStudioRecordJSON(LText, MaxStudioRecordBytes);
end;

procedure WriteStudioData(const APath: String; const AText: RawByteString;
  const AReplace: Boolean; const AMaximumBytes: Integer = 1048576);
var
  LStage: String;
  LStream: TFileStream;
  LGuid: TGuid;
  LReplaced: Boolean;
  LReplaceError: Integer;
  LStarted: QWord;
begin
  CheckPath(APath);
  Need((AReplace or not FileExists(NativeFilePath(APath))) and not DirectoryExists(NativeFilePath(APath)),
    'Studio record already exists');
  Need(ForceDirectories(NativeFilePath(ExtractFileDir(APath))), 'Cannot create Studio record directory');
  CreateGUID(LGuid);
  LStage := IncludeTrailingPathDelimiter(ExtractFileDir(APath)) +
    GUIDToString(LGuid) + '.stage';
  Need(not FileExists(NativeFilePath(LStage)) and not DirectoryExists(NativeFilePath(LStage)),
    'Studio record stage must be fresh');
  Need((AMaximumBytes > 0) and (AMaximumBytes <= 64 * 1024 * 1024) and
    (Length(AText) > 0) and (Length(AText) <= AMaximumBytes), 'Studio record exceeds byte bound');
  try
    LStream := TFileStream.Create(NativeFilePath(LStage), fmCreate or fmShareExclusive);
    try
      LStream.WriteBuffer(AText[1], Length(AText));
      Need(FileFlush(LStream.Handle), 'Cannot flush Studio record');
    finally
      LStream.Free;
    end;
    if AReplace then
    begin
      LStarted := GetTickCount64;
      repeat
        {$IFDEF MSWINDOWS}
        LReplaced := MoveFileExW(PWideChar(UnicodeString(NativeFilePath(LStage))),
          PWideChar(UnicodeString(NativeFilePath(APath))), MOVEFILE_REPLACE_EXISTING);
        {$ELSE}
        LReplaced := RenameFile(LStage, APath);
        {$ENDIF}
        if LReplaced then Break;
        LReplaceError := GetLastOSError;
        Sleep(5);
      until GetTickCount64 - LStarted >= 2000;
      Need(LReplaced, 'Cannot replace Studio checkpoint ' + ExtractFileName(APath) +
        ' (OS error ' + IntToStr(LReplaceError) + ')');
    end
    else
      Need(not FileExists(NativeFilePath(APath)) and
        RenameFile(NativeFilePath(LStage), NativeFilePath(APath)), 'Cannot publish Studio record');
  finally
    if FileExists(NativeFilePath(LStage)) then
    begin
      SysUtils.DeleteFile(NativeFilePath(LStage));
    end;
  end;
end;

procedure WriteStudioJSONNew(const APath: String; const AObject: TJSONObject);
begin
  WriteStudioData(APath, WriteNativeJSON(AObject, MaxStudioRecordBytes), False, MaxStudioRecordBytes);
end;

procedure ReplaceStudioJSON(const APath: String; const AObject: TJSONObject);
begin
  WriteStudioData(APath, WriteNativeJSON(AObject, MaxStudioRecordBytes), True, MaxStudioRecordBytes);
end;

procedure TouchStudioJobsListingStamp(const ACatalogRoot: String);
var
  LStamp: TJSONObject;
begin
  LStamp := TJSONObject.Create;
  try
    LStamp.Add('tick_ms', Int64(GetTickCount64));
    ReplaceStudioJSON(JobsRoot(ACatalogRoot) + PathDelim + 'listing-stamp.json', LStamp);
  except
  end;
  LStamp.Free;
end;

function StudioFileLastWriteUtcMs(const APath: String): Int64;
{$IFDEF MSWINDOWS}
var
  LAttr: WIN32_FILE_ATTRIBUTE_DATA;
  LFileTicks: QWord;
  LNative: UnicodeString;
begin
  Result := 0;
  if not FileExists(APath) then Exit;
  LNative := UnicodeString(NativeFilePath(APath));
  if GetFileAttributesExW(PWideChar(LNative), GetFileExInfoStandard, @LAttr) then
  begin
    LFileTicks := (QWord(LAttr.ftLastWriteTime.dwHighDateTime) shl 32) or
      QWord(LAttr.ftLastWriteTime.dwLowDateTime);
    if LFileTicks > QWord(116444736000000000) then
      Result := Int64((LFileTicks - QWord(116444736000000000)) div 10000);
  end;
end;
{$ELSE}
var
  LLocalDt, LUtcDt: TDateTime;
begin
  Result := 0;
  if not FileExists(APath) then Exit;
  if FileAge(APath, LLocalDt) then
  begin
    LUtcDt := LocalTimeToUniversal(LLocalDt);
    Result := Int64(DateTimeToUnix(LUtcDt, False)) * 1000;
  end;
end;
{$ENDIF}

function ReadStudioJobCreatedAtMs(const ACatalogRoot, AJobId: String): Int64;
var
  LDir: String;
begin
  Result := 0;
  if not SafeId(AJobId) then Exit;
  LDir := StudioJobDirectory(ACatalogRoot, AJobId);
  Result := StudioFileLastWriteUtcMs(LDir + PathDelim + 'result.json');
  if Result <= 0 then
    Result := StudioFileLastWriteUtcMs(LDir + PathDelim + 'request.json');
end;

function ExtractStudioJobDurationMs(const AResults, ARequest: TJSONObject): Int64;
var
  LOut, LRes, LDec: TJSONObject;
  LOutputs: TJSONData;
  LFrames: Int64;
  LRate: Integer;
begin
  Result := 0;
  if AResults <> nil then
  begin
    LOutputs := AResults.Find('outputs');
    if (LOutputs <> nil) and (LOutputs.JSONType = jtArray) and
      (TJSONArray(LOutputs).Count > 0) and
      (TJSONArray(LOutputs)[0].JSONType = jtObject) then
    begin
      LOut := TJSONArray(LOutputs).Objects[0];
      LFrames := LOut.Get('frame_count', Int64(0));
      LRate := LOut.Get('sample_rate', 0);
      if (LFrames > 0) and (LRate > 0) then
        Exit(Round((ToFloat64(LFrames) * 1000.0) / ToFloat64(LRate)));
    end;
    if (AResults.Find('output_resources') <> nil) and
      (AResults.Find('output_resources').JSONType = jtObject) then
    begin
      LRes := AResults.Objects['output_resources'];
      LFrames := LRes.Get('frame_count', Int64(0));
      if LFrames <= 0 then
        LFrames := LRes.Get('music_frames', Int64(0));
      LRate := LRes.Get('sample_rate', StudioInstrumentalRate);
      if (LFrames > 0) and (LRate > 0) then
        Exit(Round((ToFloat64(LFrames) * 1000.0) / ToFloat64(LRate)));
    end;
    if (AResults.Find('decisions') <> nil) and
      (AResults.Find('decisions').JSONType = jtObject) then
    begin
      LDec := AResults.Objects['decisions'];
      LFrames := LDec.Get('music_frames', Int64(0));
      if LFrames > 0 then
        Exit(Round((ToFloat64(LFrames) * 1000.0) / ToFloat64(StudioInstrumentalRate)));
    end;
  end;
  if ARequest <> nil then
  begin
    Result := ARequest.Get('duration_ms', Int64(0));
    if Result < 0 then Result := 0;
  end;
end;

function SafePathLeaf(const APath: String): String;
var
  S: String;
  LPos, I: Integer;
begin
  S := Trim(APath);
  while (Length(S) > 0) and (S[Length(S)] in ['\', '/']) do
    Delete(S, Length(S), 1);
  LPos := 0;
  for I := 1 to Length(S) do
    if S[I] in ['\', '/'] then
      LPos := I;
  if (LPos > 0) and (LPos < Length(S)) then
    Result := Copy(S, LPos + 1, Length(S) - LPos)
  else
    Result := '';
  if (Result = '') or (Result = '.') or (Result = '..') or (Pos(':', Result) > 0) then
    Result := '<path>';
  if Length(Result) > 64 then
    Result := Copy(Result, 1, 61) + '...';
end;

function RedactHostPaths(const AText: String): String;
var
  S, LNorm, LSub: String;
  I, J, N, LSlashes: Integer;
  LQuote: Char;
  LPrevSpace, LIsPath: Boolean;
  function IsAsciiLetter(const C: Char): Boolean;
  begin
    Result := ((C >= 'A') and (C <= 'Z')) or ((C >= 'a') and (C <= 'z'));
  end;
  function IsStopChar(const C: Char): Boolean;
  begin
    Result := C in [' ', '"', '''', ')', ']', '}', ',', ';', ':'];
  end;
  function IsBoundary(const AIdx: Integer): Boolean;
  begin
    Result := (AIdx <= 1) or (S[AIdx - 1] in [' ', '(', '[', '{', ':', ',', ';', '=', '"', '''']);
  end;
  function IsUnixBoundary(const AIdx: Integer): Boolean;
  begin
    Result := (AIdx <= 1) or (S[AIdx - 1] in [' ', '(', '[', '{', '=', '"', '''']);
  end;
begin
  LNorm := '';
  LPrevSpace := True;
  for I := 1 to Length(AText) do
  begin
    if Ord(AText[I]) <= 32 then
    begin
      if not LPrevSpace then
      begin
        LNorm := LNorm + ' ';
        LPrevSpace := True;
      end;
    end
    else
    begin
      LNorm := LNorm + AText[I];
      LPrevSpace := False;
    end;
  end;
  S := Trim(LNorm);
  Result := '';
  N := Length(S);
  I := 1;
  while I <= N do
  begin
    { Quoted Windows drive, UNC, or multi-segment Unix path }
    if (S[I] in ['"', '''']) and (I + 3 <= N) then
    begin
      LQuote := S[I];
      J := I + 1;
      while (J <= N) and (S[J] <> LQuote) do
        Inc(J);
      if (J <= N) and (J > I + 2) then
      begin
        LSub := Copy(S, I + 1, J - I - 1);
        LIsPath :=
          ((Length(LSub) >= 3) and IsAsciiLetter(LSub[1]) and (LSub[2] = ':') and (LSub[3] in ['\', '/'])) or
          ((Length(LSub) >= 3) and (LSub[1] = '\') and (LSub[2] = '\'));
        if (not LIsPath) and (Length(LSub) >= 3) and (LSub[1] = '/') then
          LIsPath := Pos('/', Copy(LSub, 2, Length(LSub) - 1)) > 0;
        if LIsPath then
        begin
          Result := Result + LQuote + SafePathLeaf(LSub) + LQuote;
          I := J + 1;
          Continue;
        end;
      end;
    end;
    { Unquoted Windows drive path: C:\... or C:/... }
    if IsBoundary(I) and (I + 2 <= N) and IsAsciiLetter(S[I]) and
      (S[I + 1] = ':') and (S[I + 2] in ['\', '/']) then
    begin
      J := I + 3;
      while (J <= N) and (not IsStopChar(S[J])) do
        Inc(J);
      if (J > I + 3) and (S[J - 1] = '.') then
        Dec(J);
      Result := Result + SafePathLeaf(Copy(S, I, J - I));
      I := J;
      Continue;
    end;
    { Unquoted UNC path: \\server\share\... }
    if IsBoundary(I) and (I + 2 <= N) and (S[I] = '\') and (S[I + 1] = '\') and
      (not IsStopChar(S[I + 2])) then
    begin
      J := I + 2;
      while (J <= N) and (not IsStopChar(S[J])) do
        Inc(J);
      if (J > I + 2) and (S[J - 1] = '.') then
        Dec(J);
      Result := Result + SafePathLeaf(Copy(S, I, J - I));
      I := J;
      Continue;
    end;
    { Unquoted Unix absolute path with >= 2 segments: /dir/file }
    if IsUnixBoundary(I) and (S[I] = '/') and (I + 2 <= N) and
      (not IsStopChar(S[I + 1])) and (S[I + 1] <> '/') then
    begin
      J := I + 1;
      LSlashes := 1;
      while (J <= N) and (not IsStopChar(S[J])) do
      begin
        if S[J] = '/' then Inc(LSlashes);
        Inc(J);
      end;
      if (J > I + 1) and (S[J - 1] = '.') then
        Dec(J);
      if LSlashes >= 2 then
      begin
        Result := Result + SafePathLeaf(Copy(S, I, J - I));
        I := J;
        Continue;
      end;
    end;
    Result := Result + S[I];
    Inc(I);
  end;
  Result := Trim(Result);
end;

function SanitizeStudioFailureText(const AClassName, AMessage: String): String;
var
  LClass, LDetail: String;
begin
  LClass := Trim(AClassName);
  LDetail := RedactHostPaths(AMessage);
  if (LClass <> '') and (Pos(LClass + ':', LDetail) = 1) then
    LDetail := Trim(Copy(LDetail, Length(LClass) + 2, Length(LDetail)));
  if SameText(LClass, 'EAudio') or SameText(LClass, 'EStudioJobTimeout') or
    SameText(LClass, 'EStudioJobCancelled') then
  begin
    if LDetail <> '' then Result := LDetail
    else Result := 'Studio audio processing failed.';
  end
  else if SameText(LClass, 'EOutOfMemory') then
    Result := 'Out of memory while processing audio. Try a shorter track or smaller clip.'
  else if SameText(LClass, 'EIntOverflow') or SameText(LClass, 'ERangeError') or
    SameText(LClass, 'EDivByZero') or SameText(LClass, 'EZeroDivide') or
    SameText(LClass, 'EMathError') or SameText(LClass, 'EInvalidOp') then
  begin
    if LDetail <> '' then
      Result := 'Internal audio math error (' + LClass + ': ' + LDetail +
        '). Try another seed or shorter duration.'
    else
      Result := 'Internal audio math error (' + LClass +
        '). Try another seed or shorter duration.';
  end
  else if SameText(LClass, 'EFOpenError') or SameText(LClass, 'EFCreateError') or
    SameText(LClass, 'EInOutError') then
  begin
    if LDetail <> '' then Result := 'File access failed: ' + LDetail
    else Result := 'File access failed while reading or writing Studio data.';
  end
  else if SameText(LClass, 'EJSON') or SameText(LClass, 'EParserError') or
    SameText(LClass, 'EScannerError') then
  begin
    if LDetail <> '' then Result := 'Invalid Studio data: ' + LDetail
    else Result := 'Invalid Studio JSON data.';
  end
  else
  begin
    if (LClass <> '') and (LDetail <> '') then
      Result := 'Studio worker error (' + LClass + '): ' + LDetail
    else if LDetail <> '' then
      Result := 'Studio worker error: ' + LDetail
    else if LClass <> '' then
      Result := 'Studio worker error (' + LClass + ').'
    else
      Result := 'Studio worker failed unexpectedly.';
  end;
  if Length(Result) > 256 then
    Result := Copy(Result, 1, 253) + '...';
end;

function SanitizeStudioFailureLine(const ALine: String): String;
var
  S, LPrefix, LRest: String;
  LColon, I: Integer;
  LValidClass: Boolean;
begin
  S := Trim(ALine);
  if S = '' then Exit('');
  LColon := Pos(':', S);
  if (LColon >= 3) and (LColon <= 40) then
  begin
    LPrefix := Trim(Copy(S, 1, LColon - 1));
    LValidClass := (Length(LPrefix) >= 2) and (LPrefix[1] = 'E');
    if LValidClass then
      for I := 2 to Length(LPrefix) do
        if not (LPrefix[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
        begin
          LValidClass := False;
          Break;
        end;
    if LValidClass then
    begin
      LRest := Trim(Copy(S, LColon + 1, Length(S)));
      Exit(SanitizeStudioFailureText(LPrefix, LRest));
    end;
  end;
  Result := SanitizeStudioFailureText('', S);
end;

function ReadStudioJobFailureDetail(const ACatalogRoot, AJobId: String): String;
var
  LPath, LLine: String;
  LStream: TFileStream;
  LBuf: RawByteString;
  LCount, LNl: Integer;
begin
  Result := '';
  if not SafeId(AJobId) then Exit;
  LPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'failure.txt';
  if not FileExists(NativeFilePath(LPath)) then Exit;
  LStream := nil;
  try
    LStream := TFileStream.Create(NativeFilePath(LPath), fmOpenRead or fmShareDenyNone);
    try
      LCount := Integer(Min(Int64(4096), LStream.Size));
      if LCount <= 0 then Exit;
      SetLength(LBuf, LCount);
      LStream.ReadBuffer(LBuf[1], LCount);
    finally
      LStream.Free;
    end;
    LLine := Trim(String(LBuf));
    LNl := Pos(#10, LLine);
    if LNl > 0 then LLine := Copy(LLine, 1, LNl - 1);
    LNl := Pos(#13, LLine);
    if LNl > 0 then LLine := Copy(LLine, 1, LNl - 1);
    LLine := Trim(LLine);
    if LLine <> '' then
      Result := SanitizeStudioFailureLine(LLine);
  except
    Result := '';
  end;
end;

function StudioBinaryText(const ABytes: TAudioBytes; const AMaximumBytes: Integer): RawByteString;
begin
  Need((AMaximumBytes > 0) and (AMaximumBytes <= 64 * 1024 * 1024) and
    (Length(ABytes) > 0) and (Length(ABytes) <= AMaximumBytes), 'Studio binary checkpoint exceeds byte bound');
  SetLength(Result, Length(ABytes));
  Move(ABytes[0], Result[1], Length(ABytes));
end;

procedure ReplaceStudioBinary(const APath: String; const ABytes: TAudioBytes;
  const AMaximumBytes: Integer);
begin
  WriteStudioData(APath, StudioBinaryText(ABytes, AMaximumBytes), True, AMaximumBytes);
end;

procedure WriteStudioBinaryNew(const APath: String; const ABytes: TAudioBytes;
  const AMaximumBytes: Integer);
begin
  WriteStudioData(APath, StudioBinaryText(ABytes, AMaximumBytes), False, AMaximumBytes);
end;

function Terminal(const AStatus: String): Boolean;
begin
  Result := (AStatus = 'completed') or (AStatus = 'failed') or (AStatus = 'cancelled');
end;

function JobNames(const ACatalogRoot: String): TStringList;
var
  LFound: TSearchRec;
  LStatus: Integer;
begin
  Result := TStringList.Create;
  try
    if DirectoryExists(JobsRoot(ACatalogRoot)) then
    begin
      LStatus := FindFirst(JobsRoot(ACatalogRoot) + PathDelim + '*', faAnyFile, LFound);
      if LStatus = 0 then
      begin
        try
          while LStatus = 0 do
          begin
            if (LFound.Attr and faDirectory <> 0) and SafeId(LFound.Name) then
            begin
              Result.Add(LFound.Name);
              Need(Result.Count <= MaximumStudioJobs, 'Studio job count exceeds bound');
            end;
            LStatus := FindNext(LFound);
          end;
        finally
          SysUtils.FindClose(LFound);
        end;
      end;
    end;
    Result.Sort;
  except
    Result.Free;
    raise;
  end;
end;

function ReadStudioJobRequest(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LHash: String;
begin
  Result := ReadStudioJSON(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'request.json');
  try
    Need(Result.Strings['job_id'] = AJobId, 'Stored job identifier differs');
    LHash := Result.Strings['request_sha256'];
    Result.Delete('request_sha256');
    Need(StudioTextHash(Result.AsJSON) = LHash, 'Stored job request digest differs');
    Result.Add('request_sha256', LHash);
    StudioJobRequestRuntimeSeconds(Result);
  except
    Result.Free;
    raise;
  end;
end;

function ReadStudioJob(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LDirectory: String;
  LFound: TSearchRec;
  LStatus: Integer;
  LRevision: Integer;
  LMaximum: Integer;
  LRequest: TJSONObject;
begin
  LDirectory := StudioJobDirectory(ACatalogRoot, AJobId);
  LMaximum := 0;
  LStatus := FindFirst(LDirectory + PathDelim + '*.event.json', faAnyFile, LFound);
  if LStatus = 0 then
  begin
    try
      while LStatus = 0 do
      begin
        Need((Length(LFound.Name) = 19) and
          TryStrToInt(Copy(LFound.Name, 1, 8), LRevision) and
          (LRevision >= 1) and (LRevision <= 100000), 'Invalid Studio event name');
        if LRevision > LMaximum then
        begin
          LMaximum := LRevision;
        end;
        LStatus := FindNext(LFound);
      end;
    finally
      SysUtils.FindClose(LFound);
    end;
  end;
  Need(LMaximum >= 1, 'Studio job has no accepted state');
  Result := ReadStudioJSON(LDirectory + PathDelim + Format('%.8d.event.json', [LMaximum]));
  try
    Need((Result.Strings['format'] = StudioJobFormat) and
      (Result.Strings['job_id'] = AJobId) and (Result.Integers['event_revision'] = LMaximum),
      'Studio event identity differs');
    LRequest := ReadStudioJobRequest(ACatalogRoot, AJobId);
    try
      Need(Result.Strings['request_sha256'] = LRequest.Strings['request_sha256'],
        'Studio event request binding differs');
      Result.Integers['maximum_worker_seconds'] := StudioJobRequestRuntimeSeconds(LRequest);
      LRequest.Delete('project_snapshot');
      LRequest.Delete('request_sha256');
      LRequest.Delete('worker_seconds');
      Result.Add('request', LRequest.Clone);
    finally
      LRequest.Free;
    end;
    Result.Booleans['cancel_requested'] := StudioJobCancelled(ACatalogRoot, AJobId);
  except
    Result.Free;
    raise;
  end;
end;

procedure LockJobs(const ACatalogRoot: String;
  const AWaitMilliseconds: QWord = CJobWriterWaitMilliseconds);
var
  LLock: String;
  LStarted: QWord;
begin
  EnterCriticalSection(GJobsLock);
  try
    Need(ForceDirectories(JobsRoot(ACatalogRoot)), 'Cannot create Studio job storage');
    LLock := JobsRoot(ACatalogRoot) + PathDelim + '.write-lock';
    LStarted := GetTickCount64;
    { the service and worker publish through the same directory lock.
      A live progress write is ordinary contention, not an interrupted writer.
      Wait briefly for its owner; never remove or take over an occupied lock. }
    while not CreateDir(LLock) do
    begin
      Need(GetTickCount64 - LStarted < AWaitMilliseconds,
        'Studio job writer remains busy; retry or inspect a stopped writer before recovery');
      Sleep(10);
    end;
  except
    LeaveCriticalSection(GJobsLock);
    raise;
  end;
end;

procedure UnlockJobs(const ACatalogRoot: String);
begin
  RemoveDir(JobsRoot(ACatalogRoot) + PathDelim + '.write-lock');
  LeaveCriticalSection(GJobsLock);
end;

procedure WriteStudioJobSummary(const ACatalogRoot, AJobId: String;
  const AState: TJSONObject; const ACancelRequested: Boolean);
var
  LSum, LReqLoaded: TJSONObject;
  LCompleted: Integer;
  LResults, LReqData: TJSONData;
  LResObj, LReqObj: TJSONObject;
  LDurMs, LCreatedMs: Int64;
begin
  if AState = nil then Exit;
  LSum := TJSONObject(AState.Clone);
  LReqLoaded := nil;
  try
    LCompleted := 0;
    LResObj := nil;
    LReqObj := nil;
    LResults := LSum.Find('results');
    if (LResults <> nil) and (LResults.JSONType = jtObject) then
    begin
      LResObj := TJSONObject(LResults);
      if LResObj.Find('completed_render_count') <> nil then
        LCompleted := LResObj.Integers['completed_render_count'];
    end;
    LReqData := LSum.Find('request');
    if (LReqData <> nil) and (LReqData.JSONType = jtObject) then
      LReqObj := TJSONObject(LReqData);
    LDurMs := ExtractStudioJobDurationMs(LResObj, LReqObj);
    if (LDurMs <= 0) and (LReqObj = nil) and
      IsStudioInstrumentalJob(LSum.Get('kind', '')) then
    begin
      try
        LReqLoaded := ReadStudioJobRequest(ACatalogRoot, AJobId);
        LDurMs := ExtractStudioJobDurationMs(LResObj, LReqLoaded);
      except
        FreeAndNil(LReqLoaded);
      end;
    end;
    LCreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, AJobId);
    LSum.Delete('results');
    LSum.Delete('request');
    LSum.Delete('completed_render_count');
    LSum.Add('completed_render_count', LCompleted);
    if LDurMs > 0 then
    begin
      LSum.Delete('duration_ms');
      LSum.Add('duration_ms', LDurMs);
    end;
    if LCreatedMs > 0 then
    begin
      LSum.Delete('created_at_ms');
      LSum.Add('created_at_ms', LCreatedMs);
    end;
    LSum.Booleans['cancel_requested'] := ACancelRequested;
    if LSum.Find('maximum_worker_seconds') = nil then
      LSum.Add('maximum_worker_seconds', MaximumStudioSessionSeconds);
    ReplaceStudioJSON(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'summary.json', LSum);
  finally
    LReqLoaded.Free;
    LSum.Free;
  end;
end;

function ReadStudioJobSummary(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LDir, LSumPath: String;
  LFull, LResObj, LReqObj: TJSONObject;
  LCompleted: Integer;
  LDurMs, LCreatedMs: Int64;
  LNeedsRefresh: Boolean;
begin
  LDir := StudioJobDirectory(ACatalogRoot, AJobId);
  LSumPath := LDir + PathDelim + 'summary.json';
  if FileExists(LSumPath) then
  begin
    try
      Result := ReadStudioJSON(LSumPath);
      if (Result <> nil) and (Result.Get('job_id', '') = AJobId) and
        (Result.Find('status') <> nil) and (Result.Find('event_revision') <> nil) then
      begin
        LNeedsRefresh :=
          (IsStudioInstrumentalJob(Result.Get('kind', '')) and
            (Result.Get('status', '') = 'completed') and
            (Result.Get('duration_ms', Int64(0)) <= 0));
        if not LNeedsRefresh then
        begin
          if Result.Get('created_at_ms', Int64(0)) <= 0 then
          begin
            LCreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, AJobId);
            if LCreatedMs > 0 then
            begin
              Result.Delete('created_at_ms');
              Result.Add('created_at_ms', LCreatedMs);
            end;
          end;
          Exit;
        end;
      end;
      FreeAndNil(Result);
    except
      Result := nil;
    end;
  end;
  { One-time lazy backfill for pre-existing jobs on disk }
  LFull := ReadStudioJob(ACatalogRoot, AJobId);
  try
    LCompleted := 0;
    LResObj := nil;
    LReqObj := nil;
    if (LFull.Find('results') <> nil) and (LFull.Find('results').JSONType = jtObject) then
    begin
      LResObj := LFull.Objects['results'];
      if LResObj.Find('completed_render_count') <> nil then
        LCompleted := LResObj.Integers['completed_render_count'];
    end;
    if (LFull.Find('request') <> nil) and (LFull.Find('request').JSONType = jtObject) then
      LReqObj := LFull.Objects['request'];
    LDurMs := ExtractStudioJobDurationMs(LResObj, LReqObj);
    LCreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, AJobId);
    LFull.Delete('results');
    LFull.Delete('request');
    LFull.Delete('completed_render_count');
    LFull.Add('completed_render_count', LCompleted);
    if LDurMs > 0 then
    begin
      LFull.Delete('duration_ms');
      LFull.Add('duration_ms', LDurMs);
    end;
    if LCreatedMs > 0 then
    begin
      LFull.Delete('created_at_ms');
      LFull.Add('created_at_ms', LCreatedMs);
    end;
    try
      ReplaceStudioJSON(LSumPath, LFull);
    except
    end;
    Result := LFull;
    LFull := nil;
  finally
    LFull.Free;
  end;
end;

procedure PublishSummaryAfterUnlock(const ACatalogRoot, AJobId: String;
  const AState: TJSONObject; const ACancelRequested: Boolean);
begin
  if AState = nil then Exit;
  try
    WriteStudioJobSummary(ACatalogRoot, AJobId, AState, ACancelRequested);
    TouchStudioJobsListingStamp(ACatalogRoot);
  except
  end;
end;

procedure AddState(const ACatalogRoot, AJobId: String; const AState: TJSONObject);
var
  LStored: TJSONObject;
begin
  LStored := TJSONObject(AState.Clone);
  try
    LStored.Delete('request');
    LStored.Delete('maximum_worker_seconds');
    WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim +
      Format('%.8d.event.json', [AState.Integers['event_revision']]), LStored);
  finally
    LStored.Free;
  end;
end;

procedure ValidateWeightVector(const AWrite: TJSONObject; const AName: String);
var
  LWeights: TJSONArray;
  LRow: TJSONObject;
  LHash: String;
  LIndex: Integer;
  LPrevious: Integer;
begin
  Need((AWrite.Find(AName) <> nil) and (AWrite.Find(AName).JSONType = jtArray),
    AName + ' must be an array');
  LWeights := AWrite.Arrays[AName];
  Need((LWeights.Count >= 1) and (LWeights.Count <= 32), AName + ' exceeds bounds');
  for LIndex := 0 to LWeights.Count - 1 do
  begin
    Need(LWeights[LIndex].JSONType = jtObject, 'Invalid ' + AName + ' entry');
    LRow := TJSONObject(LWeights[LIndex]);
    Keys(LRow, '|source_sha256|weight|');
    Need((Number(LRow, 'weight') >= 1) and (Number(LRow, 'weight') <= 16),
      AName + ' weight must be 1..16');
    LHash := Text(LRow, 'source_sha256');
    Need(ValidHash(LHash), 'Invalid ' + AName + ' source identity');
    for LPrevious := 0 to LIndex - 1 do
    begin
      Need(LWeights.Objects[LPrevious].Strings['source_sha256'] <> LHash,
        'Duplicate source in ' + AName);
    end;
  end;
end;

function ReadStudioInstrumentalParent(const ACatalogRoot: String;
  const ARequest: TJSONObject): TJSONObject;
var
  LParent: TJSONObject;
  LResult: TJSONObject;
  LParentId: String;
begin
  LParentId := Text(ARequest, 'parent_job_id');
  Need(SafeId(LParentId) and (LParentId <> Text(ARequest, 'job_id')), 'Invalid previous track');
  LParent := ReadStudioJob(ACatalogRoot, LParentId);
  try
    Need(IsStudioInstrumentalJob(LParent.Strings['kind']) and
      (LParent.Strings['status'] = 'completed'), 'Choose a finished instrumental track');
    LResult := LParent.Objects['results'];
    Need((LResult.Find('decisions') <> nil) and
      (LResult.Find('decisions').JSONType = jtObject),
      'This older track has no saved notes. Generate a new track first.');
    Need(LResult.Strings['plan_sha256'] = Text(ARequest, 'parent_plan_sha256'),
      'The previous track differs. Reopen it before making changes.');
    Need((LResult.Strings['project_id'] = Text(ARequest, 'project_id')) and
      (LResult.Int64s['project_revision'] = Number(ARequest, 'project_revision')) and
      (LResult.Strings['project_snapshot_sha256'] = Text(ARequest, 'project_snapshot_sha256')),
      'Changes must keep the saved selection from the previous track');
    Need((LResult.Find('settings') <> nil) and
      (LResult.Objects['settings'].Find('instruments') <> nil), 'Saved instrument sounds are missing');
    ValidateStudioInstrumentNames(LResult.Objects['settings'].Arrays['instruments']);
  except
    LParent.Free;
    raise;
  end;
  Result := LParent;
end;

function BuildJobRequest(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
var
  LRequest: TJSONObject;
  LProject: TJSONObject;
  LExisting: TJSONObject;
  LJobId: String;
  LKind: String;
  LName: String;
  LIndex: Integer;
  LClipIndex: Integer;
  LReplayRate: Integer;
  LParentRequest: TJSONObject;
  LParentResult: TJSONObject;
  LExperiment: TJSONObject;
  LSoundDesign: TJSONObject;
  LSavedStyle: TJSONObject;
  LOtherStyle: TJSONObject;
  LPercChar: TPercussionCharacter;
  LChanged: Boolean;
begin
  Need(AWrite <> nil, 'Job write is required');
  Keys(AWrite, '|format|job_id|kind|project_id|project_revision|project_snapshot_sha256|' +
    'duration_ms|seeds|parent_job_id|retry_of|' +
    'discovery_revision|entries|instrumental|parent_plan_sha256|instruments|note_edit|revert_edit|inpaint_meta|sound_design|' +
    'percussion_kit|orchestration_mode|aux_percussion|style_id|style_blend|multi_graph|' +
    'auto_save_style_name|base_style_id|base_style_weight|base_style_enrichment|base_style_sound|' +
    'physical_strings|physical_quality|physical_drums|drum_rig|adaptive_timbre_enabled|adaptive_timbre_pct|' +
    'harmonic_clash_guard|enabled_parts|levels|variant_label|tone_rigs|note_length_pct|expression_version|');
  Need(Text(AWrite, 'format') = StudioJobWriteFormat, 'Unsupported Studio job format');
  LJobId := Text(AWrite, 'job_id');
  Need(SafeId(LJobId), 'Invalid job identifier');
  LKind := Text(AWrite, 'kind');
  Need((LKind = 'library_refresh') or
    (LKind = 'library_discover') or (LKind = 'library_prepare') or
    (LKind = 'clip_save') or
    IsStudioInstrumentalJob(LKind), 'Unsupported Studio job kind');
  LRequest := TJSONObject(AWrite.Clone);
  try
    if LKind = 'clip_save' then
    begin
      Keys(AWrite, '|format|job_id|kind|project_id|project_revision|project_snapshot_sha256|retry_of|');
      LProject := ReadStudioProjectRevision(ACatalogRoot, Text(AWrite, 'project_id'),
        Number(AWrite, 'project_revision'));
      try
        Need((LProject.Strings['snapshot_sha256'] = Text(AWrite, 'project_snapshot_sha256')) and
          (LProject.Find('playlist') <> nil), 'Saved clip project differs; reopen the playlist');
        LIndex := 0;
        for LClipIndex := 0 to LProject.Objects['playlist'].Arrays['items'].Count - 1 do
          Inc(LIndex, LProject.Objects['playlist'].Arrays['items'].Objects[LClipIndex].Arrays['clips'].Count);
        Need(LIndex > 0, 'Save a clip before requesting clip files');
        LRequest.Add('project_snapshot', LProject.Clone);
      finally LProject.Free end;
    end
    else if LKind = 'instrumental_style' then
    begin
      Keys(AWrite, StudioInstrumentalWriteFields(LKind));
      Need((Number(AWrite, 'duration_ms') >= 2000) and
        (Number(AWrite, 'duration_ms') <= 86400000), 'Track length must be 2 seconds to 24 hours');
      Need((AWrite.Find('seeds') <> nil) and (AWrite.Find('seeds').JSONType = jtArray) and
        (AWrite.Arrays['seeds'].Count = 1) and
        (AWrite.Arrays['seeds'][0].JSONType = jtNumber) and
        (AWrite.Arrays['seeds'][0].AsFloat = AWrite.Arrays['seeds'][0].AsInt64) and
        (AWrite.Arrays['seeds'][0].AsInt64 >= 0) and
        (AWrite.Arrays['seeds'][0].AsInt64 <= 2147483000), 'Choose one valid instrumental seed');
      if AWrite.Find('multi_graph') <> nil then
      begin
        Need(AWrite.Find('multi_graph').JSONType = jtObject, 'multi_graph must be an object');
        ValidateStudioMultiGraphOverrides(AWrite.Objects['multi_graph']);
      end;
      if AWrite.Find('auto_save_style_name') <> nil then
      begin
        Need(AWrite.Find('auto_save_style_name').JSONType = jtString, 'Auto-save style name must be text');
        Need(Length(Trim(AWrite.Strings['auto_save_style_name'])) <= 128, 'Auto-save style name is too long');
      end;
      LProject := ReadStudioProjectRevision(ACatalogRoot, Text(AWrite, 'project_id'),
        Number(AWrite, 'project_revision'));
      try
        Need(LProject.Strings['snapshot_sha256'] = Text(AWrite, 'project_snapshot_sha256'),
          'Project snapshot differs; reopen the saved playlist');
        LRequest.Add('project_snapshot', LProject.Clone);
      finally LProject.Free end;
      LSavedStyle := ReadStudioNamedStyle(ACatalogRoot, Text(AWrite, 'style_id'));
      try
        if AWrite.Find('style_blend') = nil then
        begin
          LRequest.Add('style_source', LSavedStyle.Clone);
        end
        else
        begin
          Need(AWrite.Find('style_blend').JSONType = jtObject, 'Blend settings must be an object');
          LOtherStyle := ReadStudioNamedStyle(ACatalogRoot,
            Text(AWrite.Objects['style_blend'], 'right_style_id'));
          try
            LRequest.Add('style_source', StudioBlendSource(LSavedStyle, LOtherStyle,
              AWrite.Objects['style_blend']));
          finally
            LOtherStyle.Free;
          end;
          LExisting := ReadStudioJob(ACatalogRoot, LSavedStyle.Strings['source_job_id']);
          try
            Need((LExisting.Strings['status'] = 'completed') and
              IsStudioInstrumentalJob(LExisting.Strings['kind']),
              'Style A needs its finished song for Before playback');
            LParentResult := LExisting.Objects['results'];
            LRequest.Add('comparison_before', TJSONObject.Create([
              'job_id', LExisting.Strings['job_id'],
              'plan_sha256', LParentResult.Strings['plan_sha256'],
              'wav_sha256', LParentResult.Arrays['outputs'].Objects[0].Strings['wav_sha256']]));
          finally
            LExisting.Free;
          end;
        end;
        Need(not LRequest.Objects['style_source'].Booleans['has_form'] or
          (Number(AWrite, 'duration_ms') = LRequest.Objects['style_source'].Int64s['preferred_duration_ms']),
          'This style retains a song form. Use its saved length before generating.');
      finally LSavedStyle.Free end;
    end
    else if LKind = 'instrumental_generate' then
    begin
      Keys(AWrite, StudioInstrumentalWriteFields(LKind));
      Need((AWrite.Find('instrumental') <> nil) and
        (AWrite.Find('instrumental').JSONType = jtObject), 'Instrumental settings are required');
      ValidateStudioInstrumentalConfig(AWrite.Objects['instrumental']);
      Need((AWrite.Find('seeds') <> nil) and (AWrite.Find('seeds').JSONType = jtArray) and
        (AWrite.Arrays['seeds'].Count = 1), 'Instrumental experiments require one seed');
      Need((AWrite.Arrays['seeds'][0].JSONType = jtNumber) and
        (AWrite.Arrays['seeds'][0].AsFloat = AWrite.Arrays['seeds'][0].AsInt64) and
        (AWrite.Arrays['seeds'][0].AsInt64 >= 0) and
        (AWrite.Arrays['seeds'][0].AsInt64 <= 2147483000), 'Invalid instrumental seed');
      if AWrite.Find('auto_save_style_name') <> nil then
      begin
        Need(AWrite.Find('auto_save_style_name').JSONType = jtString, 'Auto-save style name must be text');
        Need(Length(Trim(AWrite.Strings['auto_save_style_name'])) <= 128, 'Auto-save style name is too long');
      end;
      LProject := ReadStudioProjectRevision(ACatalogRoot, Text(AWrite, 'project_id'),
        Number(AWrite, 'project_revision'));
      try
        Need(LProject.Strings['snapshot_sha256'] = Text(AWrite, 'project_snapshot_sha256'),
          'Project snapshot differs; reopen the saved project');
        Need(LProject.Strings['learning_mode'] = 'instrumental',
          'Save the project with Instrumental experiment selected');
        if LProject.Find('instrumental') <> nil then
        begin
          LExperiment := CanonicalStudioInstrumentalConfig(AWrite.Objects['instrumental']);
          try
            Need(LExperiment.AsJSON = LProject.Objects['instrumental'].AsJSON,
              'Save the experiment settings before generating');
          finally
            LExperiment.Free;
          end;
          if AWrite.Find('parent_job_id') <> nil then
          begin
            LExisting := ReadStudioJob(ACatalogRoot, Text(AWrite, 'parent_job_id'));
            try
              Need((LExisting.Strings['kind'] = 'instrumental_generate') and
                (LExisting.Strings['status'] = 'completed') and
                (LExisting.Strings['project_id'] = LProject.Strings['project_id']),
                'Compare against a finished version of this experiment');
              LParentRequest := ReadStudioJobRequest(ACatalogRoot, Text(AWrite, 'parent_job_id'));
              try
                Need(LParentRequest.Objects['project_snapshot'].Find('instrumental') <> nil,
                  'The previous version must be an authored experiment');
              finally
                LParentRequest.Free;
              end;
              LParentResult := LExisting.Objects['results'];
              LRequest.Add('comparison_before', TJSONObject.Create([
                'job_id', LExisting.Strings['job_id'],
                'plan_sha256', LParentResult.Strings['plan_sha256'],
                'wav_sha256', LParentResult.Arrays['outputs'].Objects[0].Strings['wav_sha256']]));
            finally
              LExisting.Free;
            end;
          end;
        end;
        if LProject.Find('playlist') <> nil then
        begin
          Need(StudioPlaylistIncludedTrackCount(LProject.Objects['playlist']) > 0,
            'Add music to your playlist before generating');
          Need((Number(AWrite, 'duration_ms') >= 2000) and
            (Number(AWrite, 'duration_ms') <= 86400000), 'Track length must be 2 seconds to 24 hours');
          Need(AWrite.Objects['instrumental'].Find('controls') = nil,
            'Playlist streaming uses learned musical inputs. Use the authored experiment editor for graph controls.');
          if AWrite.Find('base_style_id') <> nil then
          begin
            if AWrite.Find('base_style_weight') <> nil then
            begin
              Need((Number(AWrite, 'base_style_weight') >= 0) and
                (Number(AWrite, 'base_style_weight') <= 90),
                'Base style weight must be between 0 and 90 percent');
            end;
            if AWrite.Find('base_style_enrichment') <> nil then
              Need((Number(AWrite, 'base_style_enrichment') >= 0) and
                (Number(AWrite, 'base_style_enrichment') <= 100), 'Invalid drum enrichment');
            if AWrite.Find('base_style_sound') <> nil then
            begin
              Need(AWrite.Find('base_style_sound').JSONType = jtBoolean,
                'Base style sound choice must be true or false');
            end;
            LSavedStyle := ReadStudioNamedStyle(ACatalogRoot, Text(AWrite, 'base_style_id'));
            try
              LRequest.Add('base_style_source', LSavedStyle.Clone);
            finally
              LSavedStyle.Free;
            end;
          end
          else
          begin
            Need((AWrite.Find('base_style_enrichment') = nil) and
              (AWrite.Find('base_style_weight') = nil) and
              (AWrite.Find('base_style_sound') = nil),
              'Choose a saved style before setting base style weight or sound');
          end;
        end
        else
        begin
          Need(AWrite.Find('duration_ms') = nil,
            'Duration in seconds belongs to playlist learning; authored experiments use cells');
          Need((AWrite.Find('base_style_id') = nil) and
            (AWrite.Find('base_style_enrichment') = nil) and
            (AWrite.Find('base_style_weight') = nil) and
            (AWrite.Find('base_style_sound') = nil),
            'Applying a saved style prior requires playlist or clip learning');
        end;
        LRequest.Add('project_snapshot', LProject.Clone);
      finally
        LProject.Free;
      end;
    end
    else if IsStudioInstrumentalFollowup(LKind) then
    begin
      Keys(AWrite, StudioInstrumentalWriteFields(LKind));
      LExisting := ReadStudioInstrumentalParent(ACatalogRoot, AWrite);
      try
        LParentResult := LExisting.Objects['results'];
        LReplayRate := LParentResult.Arrays['outputs'].Objects[0].Integers['sample_rate'];
        Need(IsSupportedStudioInstrumentalRate(LReplayRate), 'Saved musical clock is unsupported');
        if LKind = 'instrumental_reperform' then
        begin
          Need(AWrite.Find('note_edit') = nil, 'Sound changes keep the saved notes');
          LChanged := False;
          if AWrite.Find('sound_design') <> nil then
          begin
            Need(AWrite.Find('instruments') = nil, 'Choose recipes or basic sounds, not both');
            LSoundDesign := CanonicalStudioSoundDesign(AWrite.Find('sound_design'), LReplayRate);
            try
              LChanged := LParentResult.Objects['settings'].Find('sound_design') = nil;
              if not LChanged then
              begin
                LChanged := LSoundDesign.AsJSON <>
                  LParentResult.Objects['settings'].Objects['sound_design'].AsJSON;
              end;
              LRequest.Delete('sound_design');
              LRequest.Add('sound_design', LSoundDesign);
              LSoundDesign := nil;
            finally
              LSoundDesign.Free;
            end;
          end
          else if AWrite.Find('instruments') <> nil then
          begin
            Need(AWrite.Find('instruments').JSONType = jtArray, 'Choose the instrument sounds');
            ValidateStudioInstrumentNames(AWrite.Arrays['instruments']);
            for LIndex := 0 to 2 do
            begin
              LChanged := LChanged or (AWrite.Arrays['instruments'].Strings[LIndex] <>
                LParentResult.Objects['settings'].Arrays['instruments'].Strings[LIndex]);
            end;
          end;
          if AWrite.Find('percussion_kit') <> nil then
          begin
            Need(AWrite.Find('percussion_kit').JSONType = jtString, 'percussion_kit must be text');
            if (LowerCase(Trim(AWrite.Strings['percussion_kit'])) <> '') and
               (LowerCase(Trim(AWrite.Strings['percussion_kit'])) <> 'auto') then
            begin
              Need(TryParsePercussionCharacter(AWrite.Strings['percussion_kit'], LPercChar),
                'Unsupported percussion_kit: ' + AWrite.Strings['percussion_kit']);
              LChanged := True;
            end;
          end;
          if AWrite.Find('orchestration_mode') <> nil then
          begin
            Need(AWrite.Find('orchestration_mode').JSONType = jtString, 'orchestration_mode must be text');
            Need((LowerCase(Trim(AWrite.Strings['orchestration_mode'])) = '') or
              (Pos('|' + LowerCase(Trim(AWrite.Strings['orchestration_mode'])) + '|', '|auto|dynamic|lock_trio|') > 0),
              'Unsupported orchestration_mode: ' + AWrite.Strings['orchestration_mode']);
            LChanged := True;
          end;
          if AWrite.Find('aux_percussion') <> nil then
          begin
            Need(AWrite.Find('aux_percussion').JSONType = jtString, 'aux_percussion must be text');
            Need((LowerCase(Trim(AWrite.Strings['aux_percussion'])) = '') or
              (Pos('|' + LowerCase(Trim(AWrite.Strings['aux_percussion'])) + '|', '|auto|none|cowbell|clave|shaker|tambourine|hand_bell|woodblock|') > 0),
              'Unsupported aux_percussion: ' + AWrite.Strings['aux_percussion']);
            LChanged := True;
          end;
          if AWrite.Find('physical_strings') <> nil then
          begin
            Need(AWrite.Find('physical_strings').JSONType = jtBoolean, 'physical_strings must be boolean');
            LChanged := True;
          end;
          if AWrite.Find('physical_quality') <> nil then
          begin
            Need(AWrite.Find('physical_quality').JSONType = jtString, 'physical_quality must be text');
            Need(Pos('|' + LowerCase(Trim(AWrite.Strings['physical_quality'])) + '|', '|draft|studio|luthiery|auto|') > 0,
              'Unsupported physical_quality: ' + AWrite.Strings['physical_quality']);
            LChanged := True;
          end;
          if AWrite.Find('physical_drums') <> nil then
          begin
            if AWrite.Find('physical_drums').JSONType = jtBoolean then
              LChanged := True
            else
            begin
              Need(AWrite.Find('physical_drums').JSONType = jtString, 'physical_drums must be auto, on, off, or boolean');
              Need(Pos('|' + LowerCase(Trim(AWrite.Strings['physical_drums'])) + '|', '|auto|on|off|') > 0,
                'Unsupported physical_drums: ' + AWrite.Strings['physical_drums']);
              LChanged := True;
            end;
          end;
          if AWrite.Find('drum_rig') <> nil then
          begin
            Need((AWrite.Find('drum_rig').JSONType = jtObject) or (AWrite.Find('drum_rig').JSONType = jtString),
              'drum_rig must be an object or preset name');
            LChanged := True;
          end;
          if AWrite.Find('adaptive_timbre_enabled') <> nil then
          begin
            Need(AWrite.Find('adaptive_timbre_enabled').JSONType = jtBoolean, 'adaptive_timbre_enabled must be boolean');
            LChanged := True;
          end;
          if AWrite.Find('adaptive_timbre_pct') <> nil then
          begin
            Need((AWrite.Find('adaptive_timbre_pct').JSONType = jtNumber) and
              (AWrite.Int64s['adaptive_timbre_pct'] >= 0) and (AWrite.Int64s['adaptive_timbre_pct'] <= 100),
              'adaptive_timbre_pct must be 0..100');
            LChanged := True;
          end;
          if AWrite.Find('harmonic_clash_guard') <> nil then
          begin
            Need(AWrite.Find('harmonic_clash_guard').JSONType = jtBoolean, 'harmonic_clash_guard must be boolean');
            LChanged := True;
          end;
          if AWrite.Find('enabled_parts') <> nil then
          begin
            Need((AWrite.Find('enabled_parts').JSONType = jtArray) and (AWrite.Arrays['enabled_parts'].Count = 6),
              'enabled_parts must be a 6-boolean array');
            for LIndex := 0 to 5 do
              Need(AWrite.Arrays['enabled_parts'][LIndex].JSONType = jtBoolean, 'enabled_parts items must be boolean');
            LChanged := True;
          end;
          if AWrite.Find('levels') <> nil then
          begin
            Need((AWrite.Find('levels').JSONType = jtArray) and (AWrite.Arrays['levels'].Count = 6),
              'levels must be a 6-number array');
            for LIndex := 0 to 5 do
              Need((AWrite.Arrays['levels'][LIndex].JSONType = jtNumber) and
                (AWrite.Arrays['levels'].Int64s[LIndex] >= 0) and (AWrite.Arrays['levels'].Int64s[LIndex] <= 200),
                'levels values must be 0..200');
            LChanged := True;
          end;
          if AWrite.Find('variant_label') <> nil then
          begin
            Need((AWrite.Find('variant_label').JSONType = jtString) and
              (Length(Trim(AWrite.Strings['variant_label'])) <= 160), 'variant_label must be text up to 160 chars');
            LChanged := True;
          end;
          if AWrite.Find('tone_rigs') <> nil then
          begin
            Need((AWrite.Find('tone_rigs').JSONType = jtArray) and
              (AWrite.Arrays['tone_rigs'].Count = 3), 'tone_rigs must be a 3-element array');
            for LIndex := 0 to 2 do
              Need((AWrite.Arrays['tone_rigs'][LIndex].JSONType = jtNull) or
                (AWrite.Arrays['tone_rigs'][LIndex].JSONType = jtObject),
                'tone_rigs entries must be objects or null');
            LChanged := True;
          end;
          if AWrite.Find('note_length_pct') <> nil then
          begin
            Need((LParentResult.Find('performed_decisions') is TJSONObject) and
              (LParentResult.Objects['performed_decisions'].Get('status', '') = 'completed') and
              (LParentResult.Objects['performed_decisions'].Get('record_version', 0) >= MusicDecisionGateVersion),
              'Note length needs a saved performed score');
            Need((AWrite.Find('note_length_pct') is TJSONArray) and
              (AWrite.Arrays['note_length_pct'].Count = 3),
              'Choose note length for bass, harmony and lead');
            for LIndex := 0 to 2 do
            begin
              Need((AWrite.Arrays['note_length_pct'][LIndex] is TJSONNumber) and
                (TJSONNumber(AWrite.Arrays['note_length_pct'][LIndex]).NumberType in [ntInteger, ntInt64]) and
                (AWrite.Arrays['note_length_pct'].Int64s[LIndex] >= 25) and
                (AWrite.Arrays['note_length_pct'].Int64s[LIndex] <= 100),
                'Note lengths must be whole percentages from 25 to 100');
              LChanged := LChanged or (AWrite.Arrays['note_length_pct'].Integers[LIndex] < 100);
            end;
          end;
          if AWrite.Find('expression_version') <> nil then
          begin
            Need((AWrite.Find('expression_version') is TJSONNumber) and
              (TJSONNumber(AWrite.Find('expression_version')).NumberType in [ntInteger, ntInt64]) and
              (AWrite.Int64s['expression_version'] >= 0) and
              (AWrite.Int64s['expression_version'] <= 1),
              'expression_version must be 0 or 1');
            LChanged := True;
          end;
          Need(LChanged, 'Change note length, a sound, engine, tone rig, expression version, or part toggle before rendering again');
        end
        else
        begin
          Need((AWrite.Find('instruments') = nil) and (AWrite.Find('sound_design') = nil),
            'Choose note edits or instrument re-renders separately');
          Need((AWrite.Find('note_edit') <> nil) xor (AWrite.Find('revert_edit') <> nil),
            'Choose either note_edit or revert_edit');
          Need(ComputeStudioInpaintDepth(ACatalogRoot, Text(AWrite, 'parent_job_id')) < MaxStudioInpaintDepth,
            'Maximum non-destructive version depth (' + IntToStr(MaxStudioInpaintDepth) +
            ') reached on this branch. Branch from an earlier revision or start a new track.');
          if AWrite.Find('note_edit') <> nil then
          begin
            Need(AWrite.Find('note_edit').JSONType = jtObject, 'Choose the notes to change');
            DecodeStudioPassageEdit(AWrite.Objects['note_edit'],
              LParentResult.Objects['decisions'].Int64s['music_frames']);
          end
          else
          begin
            Need(AWrite.Find('revert_edit').JSONType = jtObject, 'revert_edit must be an object');
            ValidateStudioRevertEdit(ACatalogRoot, Text(AWrite, 'parent_job_id'),
              AWrite.Objects['revert_edit'],
              LParentResult.Objects['decisions'].Int64s['music_frames']);
          end;
          if AWrite.Find('inpaint_meta') <> nil then
            ValidateStudioInpaintMeta(AWrite.Objects['inpaint_meta']);
          if AWrite.Find('physical_strings') <> nil then
            Need(AWrite.Find('physical_strings').JSONType = jtBoolean, 'physical_strings must be boolean');
          if AWrite.Find('physical_quality') <> nil then
          begin
            Need(AWrite.Find('physical_quality').JSONType = jtString, 'physical_quality must be text');
            Need(Pos('|' + LowerCase(Trim(AWrite.Strings['physical_quality'])) + '|', '|draft|studio|luthiery|auto|') > 0,
              'Unsupported physical_quality: ' + AWrite.Strings['physical_quality']);
          end;
          if AWrite.Find('physical_drums') <> nil then
          begin
            if AWrite.Find('physical_drums').JSONType <> jtBoolean then
            begin
              Need(AWrite.Find('physical_drums').JSONType = jtString, 'physical_drums must be auto, on, off, or boolean');
              Need(Pos('|' + LowerCase(Trim(AWrite.Strings['physical_drums'])) + '|', '|auto|on|off|') > 0,
                'Unsupported physical_drums: ' + AWrite.Strings['physical_drums']);
            end;
          end;
          if AWrite.Find('drum_rig') <> nil then
            Need((AWrite.Find('drum_rig').JSONType = jtObject) or (AWrite.Find('drum_rig').JSONType = jtString),
              'drum_rig must be an object or preset name');
          if AWrite.Find('harmonic_clash_guard') <> nil then
            Need(AWrite.Find('harmonic_clash_guard').JSONType = jtBoolean, 'harmonic_clash_guard must be boolean');
          if AWrite.Find('variant_label') <> nil then
            Need((AWrite.Find('variant_label').JSONType = jtString) and
              (Length(Trim(AWrite.Strings['variant_label'])) <= 160), 'variant_label must be text up to 160 chars');
          if AWrite.Find('tone_rigs') <> nil then
          begin
            Need((AWrite.Find('tone_rigs').JSONType = jtArray) and
              (AWrite.Arrays['tone_rigs'].Count = 3), 'tone_rigs must be a 3-element array');
            for LIndex := 0 to 2 do
              Need((AWrite.Arrays['tone_rigs'][LIndex].JSONType = jtNull) or
                (AWrite.Arrays['tone_rigs'][LIndex].JSONType = jtObject),
                'tone_rigs entries must be objects or null');
          end;
        end;
        LParentRequest := ReadStudioJobRequest(ACatalogRoot, Text(AWrite, 'parent_job_id'));
        try
          LRequest.Add('project_snapshot', LParentRequest.Objects['project_snapshot'].Clone);
          if LParentRequest.Find('duration_ms') <> nil then
            LRequest.Add('duration_ms', LParentRequest.Int64s['duration_ms'])
          else
          begin
            LReplayRate := LParentResult.Arrays['outputs'].Objects[0].Integers['sample_rate'];
            Need(LReplayRate > 0, 'Saved musical clock is missing');
            LRequest.Add('duration_ms', (LParentResult.Objects['decisions'].Int64s['music_frames'] *
              1000 + LReplayRate - 1) div LReplayRate);
          end;
          LRequest.Add('seeds', LParentRequest.Arrays['seeds'].Clone);
        finally
          LParentRequest.Free;
        end;
        if LParentResult.Find('replay_source_job_id') <> nil then
        begin
          LRequest.Add('replay_source_job_id', LParentResult.Strings['replay_source_job_id']);
          LRequest.Add('replay_source_plan_sha256', LParentResult.Strings['replay_source_plan_sha256']);
        end
        else
        begin
          LRequest.Add('replay_source_job_id', Text(AWrite, 'parent_job_id'));
          LRequest.Add('replay_source_plan_sha256', Text(AWrite, 'parent_plan_sha256'));
        end;
      finally
        LExisting.Free;
      end;
    end
    else if LKind = 'library_prepare' then
    begin
      Keys(AWrite, '|format|job_id|kind|discovery_revision|entries|parent_job_id|retry_of|');
      Need((Number(AWrite, 'discovery_revision') >= 1) and
        (Number(AWrite, 'discovery_revision') <= 10000) and
        (AWrite.Find('entries') <> nil) and (AWrite.Find('entries').JSONType = jtArray),
        'Preparation requires an immutable discovery selection');
      LExisting := ValidateStudioLibraryEntries(ACatalogRoot,
        Number(AWrite, 'discovery_revision'), AWrite.Arrays['entries']);
      LExisting.Free;
    end
    else
    begin
      Keys(AWrite, '|format|job_id|kind|parent_job_id|retry_of|');
    end;
    for LName in ['parent_job_id', 'retry_of'] do
    begin
      if AWrite.Find(LName) <> nil then
      begin
        Need(SafeId(Text(AWrite, LName)) and (Text(AWrite, LName) <> LJobId),
          'Invalid job ancestry');
        LExisting := ReadStudioJob(ACatalogRoot, Text(AWrite, LName));
        try
          if LName = 'retry_of' then
          begin
            Need((LExisting.Strings['status'] = 'failed') or
              (LExisting.Strings['status'] = 'cancelled'), 'Retry parent is not failed or cancelled');
          end;
        finally
          LExisting.Free;
        end;
      end;
    end;
    LRequest.Add('worker_seconds', StudioJobRuntimeSeconds(LKind));
    if (LKind = 'instrumental_generate') and
      (LRequest.Objects['project_snapshot'].Find('playlist') <> nil) then
      LRequest.Integers['worker_seconds'] := MaximumStudioSessionSeconds;
    LRequest.Add('request_sha256', StudioTextHash(LRequest.AsJSON));
    Result := LRequest;
    LRequest := nil;
  finally
    LRequest.Free;
  end;
end;

function PrepareStudioJob(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
var
  LRequest: TJSONObject;
  LTrack: TJSONObject;
  LIndex: Integer;
  LClipIndex: Integer;
  LLimits: TJSONObject;
  LSoundParent: TJSONObject;
  LSoundSettings: TJSONObject;
  LReplayRate: Integer;
begin
  LRequest := BuildJobRequest(ACatalogRoot, AWrite);
  try
    Result := TJSONObject.Create;
    try
      Result.Add('format', 'pythian.studio.job.preparation.v1');
      Result.Add('job_id', LRequest.Strings['job_id']);
      Result.Add('kind', LRequest.Strings['kind']);
      Result.Add('request_sha256', LRequest.Strings['request_sha256']);
      Result.Add('source_validation', 'metadata_only_pending_worker_content_verification');
      Result.Add('used_sources', TJSONArray.Create);
      Result.Add('exclusions', TJSONArray.Create);
      LLimits := TJSONObject.Create;
      Result.Add('limits', LLimits);
      LLimits.Add('worker_seconds', StudioJobRequestRuntimeSeconds(LRequest));
      LLimits.Add('logical_memory_bytes', MaximumStudioJobMemoryBytes);
      LLimits.Add('unique_source_bytes', MaximumStudioJobSourceBytes);
      LLimits.Add('analyzed_features', MaximumStudioJobFeatures);
      LLimits.Add('sources', 32);
      LLimits.Add('ranges', 64);
      LLimits.Add('output_count', 3);
      if LRequest.Strings['kind'] = 'clip_save' then
      begin
        Result.Strings['source_validation'] := 'selected_ranges_pending_lossless_capture';
        Result.Add('learning_mode', 'clip_storage');
        Result.Add('unique_source_bytes_to_verify', 0);
        Result.Add('parent_content_validation', 'metadata_snapshot; no full_parent_payload_scan');
        Result.Add('source_count', LRequest.Objects['project_snapshot'].Objects['playlist'].Arrays['items'].Count);
        LIndex := 0;
        for LClipIndex := 0 to LRequest.Objects['project_snapshot'].Objects['playlist'].Arrays['items'].Count - 1 do
          Inc(LIndex, LRequest.Objects['project_snapshot'].Objects['playlist'].Arrays['items'].Objects[LClipIndex].Arrays['clips'].Count);
        Result.Add('output_count', LIndex);
      end
      else if LRequest.Strings['kind'] = 'instrumental_style' then
      begin
        Result.Strings['source_validation'] := 'saved_style_pending_integrity_check';
        Result.Add('learning_mode', 'instrumental');
        Result.Add('learning_performed', LRequest.Find('style_blend') <> nil);
        Result.Add('recording_analysis_performed', False);
        Result.Add('model_recombination_performed', LRequest.Find('style_blend') <> nil);
        Result.Add('source_count', 0);
        Result.Add('unique_source_bytes_to_verify', 0);
        Result.Add('output_count', 1);
        Result.Add('style_source', LRequest.Objects['style_source'].Clone);
        Result.Add('requested_duration_ms', LRequest.Int64s['duration_ms']);
        Result.Add('output_resources', StudioInstrumentalOutputEstimate(LRequest.Int64s['duration_ms'],
          ScaleStudioFrames(LRequest.Objects['style_source'].Int64s['tail_frames'],
            LRequest.Objects['style_source'].Integers['sample_rate'], StudioInstrumentalRate)));
      end
      else if IsStudioInstrumentalFollowup(LRequest.Strings['kind']) then
      begin
        Result.Strings['source_validation'] := 'saved_decisions_pending_integrity_check';
        Result.Add('learning_mode', 'instrumental');
        Result.Add('output_count', 1);
        Result.Add('source_count', 0);
        Result.Add('unique_source_bytes_to_verify', 0);
        Result.Add('learning_performed', False);
        if LRequest.Strings['kind'] = 'instrumental_reperform' then
          Result.Add('notes_changed', False)
        else Result.Add('notes_change_requested', True);
        Result.Add('parent_job_id', LRequest.Strings['parent_job_id']);
        LSoundParent := ReadStudioInstrumentalParent(ACatalogRoot, LRequest);
        LSoundSettings := nil;
        try
          LReplayRate := LSoundParent.Objects['results'].Arrays['outputs'].Objects[0].Integers['sample_rate'];
          Need(IsSupportedStudioInstrumentalRate(LReplayRate), 'Saved musical clock is unsupported');
          LSoundSettings := StudioFollowupSoundSettings(LSoundParent.Objects['results'].Objects['settings'],
            LRequest, LReplayRate);
          Result.Add('output_resources', StudioInstrumentalOutputEstimateFrames(
            LSoundParent.Objects['results'].Objects['decisions'].Int64s['music_frames'],
            StudioSoundTailFrames(LSoundSettings, LReplayRate), LReplayRate));
        finally
          LSoundSettings.Free;
          LSoundParent.Free;
        end;
      end
      else if LRequest.Strings['kind'] = 'instrumental_generate' then
      begin
        Result.Strings['source_validation'] := 'authored_material_no_source_audio';
        Result.Add('learning_mode', 'instrumental');
        Result.Add('material_origin', StudioInstrumentalOrigin);
        Result.Add('output_count', 1);
        Result.Add('cells', LRequest.Objects['instrumental'].Integers['cells']);
        Result.Add('source_count', 0);
        Result.Add('unique_source_bytes_to_verify', 0);
        Result.Add('experimental', True);
        if LRequest.Objects['project_snapshot'].Find('playlist') <> nil then
        begin
          Result.Strings['source_validation'] := 'selected_recordings_pending_content_verification';
          Result.Strings['material_origin'] := StudioPlaylistOrigin;
          Result.Integers['source_count'] := StudioPlaylistIncludedTrackCount(
            LRequest.Objects['project_snapshot'].Objects['playlist']);
          Result.Delete('unique_source_bytes_to_verify');
          Result.Add('requested_duration_ms', LRequest.Int64s['duration_ms']);
          if LRequest.Find('base_style_source') <> nil then
          begin
            Result.Add('base_style_source', LRequest.Objects['base_style_source'].Clone);
            Result.Add('output_resources', StudioInstrumentalOutputEstimate(LRequest.Int64s['duration_ms'],
              Max(StudioSoundTailFrames(LRequest.Objects['instrumental'], StudioInstrumentalRate),
                ScaleStudioFrames(LRequest.Objects['base_style_source'].Int64s['tail_frames'],
                  LRequest.Objects['base_style_source'].Integers['sample_rate'], StudioInstrumentalRate))));
          end
          else
            Result.Add('output_resources', StudioInstrumentalOutputEstimate(LRequest.Int64s['duration_ms'],
              StudioSoundTailFrames(LRequest.Objects['instrumental'], StudioInstrumentalRate)));
          Result.Add('analysis_coverage', 'All included time; bounded representative musical cells enter providers');
        end;
      end
      else if LRequest.Strings['kind'] = 'library_prepare' then
      begin
        LTrack := ValidateStudioLibraryEntries(ACatalogRoot,
          LRequest.Integers['discovery_revision'], LRequest.Arrays['entries']);
        try
          Result.Add('selected_entry_count', LTrack.Integers['selected_entry_count']);
          Result.Add('selected_source_bytes', LTrack.Int64s['selected_source_bytes']);
          Result.Add('discovery_revision', LTrack.Integers['discovery_revision']);
          Result.Add('discovery_index_sha256', LTrack.Strings['discovery_index_sha256']);
          Result.Add('content_validation', LTrack.Strings['content_validation']);
        finally
          LTrack.Free;
        end;
      end
      else if LRequest.Strings['kind'] = 'library_discover' then
      begin
        Result.Add('content_validation', 'metadata_discovery_only');
        LLimits.Add('header_read_bytes_per_file', MaximumLibraryHeaderReadBytes);
        LLimits.Add('entries', 256);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    LRequest.Free;
  end;
end;

type
  TProgressiveWaveStream = class(TStream)
  private
    FFile: TFileStream;
    FHeader: TAudioBytes;
    FDataOffset: Int64;
    FDataBytes: Int64;
    FPosition: Int64;
  protected
    function GetSize: Int64; override;
  public
    constructor Create(const AFile: TFileStream; const AHeader: TAudioBytes;
      const ADataOffset, ADataBytes: Int64);
    destructor Destroy; override;
    function Read(var ABuffer; ACount: Longint): Longint; override;
    function Write(const ABuffer; ACount: Longint): Longint; override;
    function Seek(const AOffset: Int64; AOrigin: TSeekOrigin): Int64; override;
  end;

constructor TProgressiveWaveStream.Create(const AFile: TFileStream;
  const AHeader: TAudioBytes; const ADataOffset, ADataBytes: Int64);
begin
  inherited Create;
  FFile := AFile;
  FHeader := Copy(AHeader);
  FDataOffset := ADataOffset;
  FDataBytes := ADataBytes;
  FPosition := 0;
end;

destructor TProgressiveWaveStream.Destroy;
begin
  FFile.Free;
  inherited Destroy;
end;

function TProgressiveWaveStream.GetSize: Int64;
begin
  Result := Int64(Length(FHeader)) + FDataBytes;
end;

function TProgressiveWaveStream.Write(const ABuffer; ACount: Longint): Longint;
begin
  raise EAudio.Create('Progressive stream is read-only');
end;

function TProgressiveWaveStream.Seek(const AOffset: Int64; AOrigin: TSeekOrigin): Int64;
var
  LNext, LTotal: Int64;
begin
  LTotal := GetSize;
  case AOrigin of
    soBeginning: LNext := AOffset;
    soCurrent: LNext := FPosition + AOffset;
    soEnd: LNext := LTotal + AOffset;
  else
    LNext := -1;
  end;
  if LNext < 0 then LNext := 0
  else if LNext > LTotal then LNext := LTotal;
  FPosition := LNext;
  Result := FPosition;
end;

function TProgressiveWaveStream.Read(var ABuffer; ACount: Longint): Longint;
var
  LDst: PByte;
  LRem, LHeaderLen, LChunk, LGot: Longint;
  LPayloadPos, LAvail: Int64;
begin
  Result := 0;
  if ACount <= 0 then Exit;
  LDst := @ABuffer;
  LRem := ACount;
  LHeaderLen := Length(FHeader);
  if (LRem > 0) and (FPosition < LHeaderLen) then
  begin
    LChunk := LHeaderLen - Integer(FPosition);
    if LChunk > LRem then LChunk := LRem;
    Move(FHeader[Integer(FPosition)], LDst^, LChunk);
    Inc(LDst, LChunk);
    Inc(FPosition, LChunk);
    Inc(Result, LChunk);
    Dec(LRem, LChunk);
  end;
  if (LRem > 0) and (FPosition >= LHeaderLen) then
  begin
    LPayloadPos := FPosition - LHeaderLen;
    LAvail := FDataBytes - LPayloadPos;
    if LAvail <= 0 then Exit;
    if LAvail > LRem then LChunk := LRem else LChunk := Integer(LAvail);
    if FFile.Position <> FDataOffset + LPayloadPos then
      FFile.Seek(FDataOffset + LPayloadPos, soBeginning);
    LGot := FFile.Read(LDst^, LChunk);
    if LGot > 0 then
    begin
      Inc(FPosition, LGot);
      Inc(Result, LGot);
    end;
  end;
end;

function OpenStudioInstrumentalAudio(const ACatalogRoot, AJobId: String;
  const APart: Integer; out AHash: String): TStream;
var
  LJob, LAsset, LCk: TJSONObject;
  LPath, LCkPath, LStagePath: String;
  LFile: TFileStream;
  LHeaderBytes, LRendFrames, LAvailFrames, LDataBytes: Int64;
  LRate, LChans: Integer;
  LHeader: TAudioBytes;
begin
  Need((APart >= 0) and (APart <= 8), 'Choose a part, mix, original reference or vocal stem');
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    Need(IsStudioInstrumentalJob(LJob.Strings['kind']), 'Select an instrumental job');
    { Live progressive streaming while a long/marathon track is still synthesizing! }
    if (LJob.Strings['status'] = 'running') and (APart = 6) then
    begin
      LCkPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'stream-checkpoint.json';
      Need(FileExists(LCkPath), 'Track is still preparing its first streaming block');
      LCk := ReadStudioJSON(LCkPath);
      try
        LStagePath := LCk.Get('progressive_path', '');
        LRate := Max(8000, LCk.Get('sample_rate', StudioInstrumentalRate));
        LChans := Max(1, Min(2, LCk.Get('channels', 2)));
        LHeaderBytes := LCk.Get('header_bytes', Int64(44));
        LRendFrames := LCk.Get('rendered_frames', Int64(0));
        Need((LStagePath <> '') and FileExists(LStagePath) and (LRendFrames > 0),
          'Track is still buffering initial audio');
        LFile := TFileStream.Create(LStagePath, fmOpenRead or fmShareDenyNone);
        try
          LAvailFrames := Max(Int64(0), (LFile.Size - LHeaderBytes) div (LChans * 2));
          if LRendFrames > LAvailFrames then LRendFrames := LAvailFrames;
          Need(LRendFrames > 0, 'Track is still buffering initial audio');
          LDataBytes := LRendFrames * LChans * 2;
          LHeader := WavePcm16Header(LRate, LChans, LRendFrames);
          AHash := StudioTextHash('progressive|' + AJobId + '|' + IntToStr(LRendFrames));
          Result := TProgressiveWaveStream.Create(LFile, LHeader, LHeaderBytes, LDataBytes);
          LFile := nil;
        finally
          LFile.Free;
        end;
      finally
        LCk.Free;
      end;
      Exit;
    end;
    Need(LJob.Strings['status'] = 'completed', 'Select a completed instrumental job');
    if APart = 8 then
    begin
      Need((LJob.Objects['results'].Find('parts') <> nil) and
        (LJob.Objects['results'].Arrays['parts'].Count > 6),
        'This track does not have a split Vocal stem');
      LAsset := LJob.Objects['results'].Arrays['parts'].Objects[6];
    end
    else if APart = 7 then
    begin
      Need(LJob.Objects['results'].Find('original_reference') <> nil,
        'This instrumental job has no original reference');
      LAsset := LJob.Objects['results'].Objects['original_reference'];
    end
    else if APart = 6 then LAsset := LJob.Objects['results'].Arrays['outputs'].Objects[0]
    else
    begin
      Need((LJob.Objects['results'].Find('parts') <> nil) and
        (APart < LJob.Objects['results'].Arrays['parts'].Count),
        'Individual stems are omitted on long-form (>10 min) streaming tracks; play Full Mix');
      LAsset := LJob.Objects['results'].Arrays['parts'].Objects[APart];
    end;
    AHash := LAsset.Strings['wav_sha256'];
    if LAsset.Get('storage', '') = 'listening' then
    begin
      LPath := ListeningAssetPath(ACatalogRoot, AHash);
      VerifyListeningAsset(LPath, AHash, LAsset.Int64s['wav_bytes']);
    end
    else
    begin
      { Actual saved jobs still own their old per-job files. }
      LPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim +
        'part-' + IntToStr(APart) + '.wav';
      VerifyGuardedSource(LPath, AHash, LAsset.Int64s['wav_bytes']);
    end;
    Result := OpenStudioReadStream(LPath);
  finally
    LJob.Free;
  end;
end;

procedure RemoveDirectoryTree(const ADir: String);
var
  LFound: TSearchRec;
  LStatus: Integer;
  LChild: String;
begin
  if not DirectoryExists(ADir) then Exit;
  LStatus := FindFirst(ADir + PathDelim + '*', faAnyFile, LFound);
  if LStatus = 0 then
  begin
    try
      while LStatus = 0 do
      begin
        if (LFound.Name <> '.') and (LFound.Name <> '..') then
        begin
          LChild := ADir + PathDelim + LFound.Name;
          if (LFound.Attr and faDirectory) <> 0 then
            RemoveDirectoryTree(LChild)
          else
            SysUtils.DeleteFile(LChild);
        end;
        LStatus := FindNext(LFound);
      end;
    finally
      SysUtils.FindClose(LFound);
    end;
  end;
  RemoveDir(ADir);
end;

procedure PruneStudioTrashLocked(const ACatalogRoot: String);
type
  TTrashEntry = record
    Name: String;
    TimeStamp: LongInt;
  end;
var
  LTrashRoot, LDir: String;
  LFound: TSearchRec;
  LStatus, LCount, I, J, LToDelete: Integer;
  LEntries: array of TTrashEntry;
  LKey: TTrashEntry;
begin
  LTrashRoot := ACatalogRoot + PathDelim + 'studio' + PathDelim + 'trash';
  if not DirectoryExists(LTrashRoot) then Exit;
  LEntries := nil;
  LCount := 0;
  LStatus := FindFirst(LTrashRoot + PathDelim + '*', faAnyFile, LFound);
  if LStatus = 0 then
  begin
    try
      while LStatus = 0 do
      begin
        if ((LFound.Attr and faDirectory) <> 0) and (LFound.Name <> '.') and (LFound.Name <> '..') then
        begin
          if LCount >= Length(LEntries) then
            SetLength(LEntries, Max(64, Length(LEntries) * 2));
          LEntries[LCount].Name := LFound.Name;
          LEntries[LCount].TimeStamp := LFound.Time;
          Inc(LCount);
        end;
        LStatus := FindNext(LFound);
      end;
    finally
      SysUtils.FindClose(LFound);
    end;
  end;
  if LCount <= StudioJobTrashLimit then Exit;
  for I := 1 to LCount - 1 do
  begin
    LKey := LEntries[I];
    J := I - 1;
    while (J >= 0) and ((LEntries[J].TimeStamp > LKey.TimeStamp) or
      ((LEntries[J].TimeStamp = LKey.TimeStamp) and (LEntries[J].Name > LKey.Name))) do
    begin
      LEntries[J + 1] := LEntries[J];
      Dec(J);
    end;
    LEntries[J + 1] := LKey;
  end;
  LToDelete := LCount - StudioJobTrashLimit;
  for I := 0 to LToDelete - 1 do
  begin
    LDir := LTrashRoot + PathDelim + LEntries[I].Name;
    if DirectoryExists(LDir) then
      RemoveDirectoryTree(LDir);
  end;
end;

function RecycleOldestStudioJobsLocked(const ACatalogRoot: String;
  const ANames: TStringList; const ATargetCount: Integer): Integer;
type
  TRecycleCandidate = record
    JobId: String;
    Tier: Integer;       { 0=removed, 1=utility/failed/cancelled, 2=ungrouped completed, 3=album/parent }
    CreatedMs: Int64;
  end;
var
  LProtectedAlbumJobs, LParentRefs: TStringList;
  LAlbumsPath, LRoot, LTrashRoot, LName, LDir, LMetaPath, LSumPath, LStatus, LKind, LParentId, LDstDir: String;
  LAlbumsObj, LMetaObj, LSumObj: TJSONObject;
  LAlbsArr, LJobsArr: TJSONArray;
  LCands: array of TRecycleCandidate;
  LCandCount, I, J, LTier, LToMove: Integer;
  LRemoved: Boolean;
  LCreatedMs: Int64;
  LKey: TRecycleCandidate;
begin
  Result := 0;
  if (ANames = nil) or (ANames.Count = 0) or (ATargetCount <= 0) then Exit;

  LProtectedAlbumJobs := TStringList.Create;
  LProtectedAlbumJobs.Sorted := True;
  LProtectedAlbumJobs.Duplicates := dupIgnore;
  LParentRefs := TStringList.Create;
  LParentRefs.Sorted := True;
  LParentRefs.Duplicates := dupIgnore;
  try
    LAlbumsPath := ACatalogRoot + PathDelim + 'studio' + PathDelim + 'albums.json';
    if FileExists(LAlbumsPath) then
    begin
      LAlbumsObj := nil;
      try
        LAlbumsObj := ReadStudioJSONFast(LAlbumsPath);
        if (LAlbumsObj <> nil) and (LAlbumsObj.Find('albums') <> nil) and
           (LAlbumsObj.Find('albums').JSONType = jtArray) then
        begin
          LAlbsArr := LAlbumsObj.Arrays['albums'];
          for I := 0 to LAlbsArr.Count - 1 do
            if (LAlbsArr[I].JSONType = jtObject) and
               (LAlbsArr.Objects[I].Find('job_ids') <> nil) and
               (LAlbsArr.Objects[I].Find('job_ids').JSONType = jtArray) then
            begin
              LJobsArr := LAlbsArr.Objects[I].Arrays['job_ids'];
              for J := 0 to LJobsArr.Count - 1 do
                if LJobsArr[J].JSONType = jtString then
                  LProtectedAlbumJobs.Add(LJobsArr.Strings[J]);
            end;
        end;
      except
      end;
      LAlbumsObj.Free;
    end;

    LRoot := JobsRoot(ACatalogRoot);

    for I := 0 to ANames.Count - 1 do
    begin
      LSumPath := LRoot + PathDelim + ANames[I] + PathDelim + 'summary.json';
      if not FileExists(LSumPath) then Continue;
      LSumObj := nil;
      try
        LSumObj := ReadStudioJSONFast(LSumPath);
        if LSumObj <> nil then
        begin
          LParentId := Trim(LSumObj.Get('parent_job_id', ''));
          if LParentId <> '' then
            LParentRefs.Add(LParentId);
        end;
      except
      end;
      LSumObj.Free;
    end;

    SetLength(LCands, ANames.Count);
    LCandCount := 0;
    for I := 0 to ANames.Count - 1 do
    begin
      LName := ANames[I];
      LDir := LRoot + PathDelim + LName;
      LSumPath := LDir + PathDelim + 'summary.json';
      LStatus := '';
      LKind := '';
      LCreatedMs := 0;
      LSumObj := nil;
      try
        if FileExists(LSumPath) then
          LSumObj := ReadStudioJSONFast(LSumPath)
        else
          LSumObj := ReadStudioJobSummary(ACatalogRoot, LName);
        if LSumObj <> nil then
        begin
          LStatus := LSumObj.Get('status', '');
          LKind := LSumObj.Get('kind', '');
          LCreatedMs := LSumObj.Get('created_at_ms', Int64(0));
        end;
      except
        LStatus := '';
      end;
      LSumObj.Free;

      if (LStatus = '') or (not Terminal(LStatus)) then
        Continue;

      LRemoved := False;
      LMetaPath := LDir + PathDelim + 'operator-meta.json';
      if FileExists(LMetaPath) then
      begin
        LMetaObj := nil;
        try
          LMetaObj := ReadStudioJSONFast(LMetaPath);
          if LMetaObj <> nil then
            LRemoved := LMetaObj.Get('removed', False);
        except
          LRemoved := False;
        end;
        LMetaObj.Free;
      end;

      if LRemoved then
        LTier := 0
      else if (LStatus = 'failed') or (LStatus = 'cancelled') or
              (LKind = 'library_refresh') or (LKind = 'library_prepare') or (LKind = 'clip_save') then
        LTier := 1
      else if (LProtectedAlbumJobs.IndexOf(LName) < 0) and (LParentRefs.IndexOf(LName) < 0) then
        LTier := 2
      else
        LTier := 3;

      LCands[LCandCount].JobId := LName;
      LCands[LCandCount].Tier := LTier;
      LCands[LCandCount].CreatedMs := LCreatedMs;
      Inc(LCandCount);
    end;

    if LCandCount = 0 then Exit;

    for I := 1 to LCandCount - 1 do
    begin
      LKey := LCands[I];
      J := I - 1;
      while (J >= 0) and
            ((LCands[J].Tier > LKey.Tier) or
             ((LCands[J].Tier = LKey.Tier) and (LCands[J].CreatedMs > LKey.CreatedMs)) or
             ((LCands[J].Tier = LKey.Tier) and (LCands[J].CreatedMs = LKey.CreatedMs) and
              (LCands[J].JobId > LKey.JobId))) do
      begin
        LCands[J + 1] := LCands[J];
        Dec(J);
      end;
      LCands[J + 1] := LKey;
    end;

    LTrashRoot := ACatalogRoot + PathDelim + 'studio' + PathDelim + 'trash';
    if not DirectoryExists(LTrashRoot) then
      ForceDirectories(LTrashRoot);

    LToMove := Min(ATargetCount, LCandCount);
    for I := 0 to LToMove - 1 do
    begin
      LDir := LRoot + PathDelim + LCands[I].JobId;
      LDstDir := LTrashRoot + PathDelim + LCands[I].JobId;
      if DirectoryExists(LDstDir) then
        LDstDir := LDstDir + '-' + IntToStr(GetTickCount64) + '-' + IntToStr(I);
      if DirectoryExists(LDir) and RenameFile(LDir, LDstDir) then
        Inc(Result);
    end;

    if Result > 0 then
    begin
      PruneStudioTrashLocked(ACatalogRoot);
      TouchStudioJobsListingStamp(ACatalogRoot);
    end;
  finally
    LParentRefs.Free;
    LProtectedAlbumJobs.Free;
  end;
end;

function RecycleOldestStudioJobs(const ACatalogRoot: String;
  const ACap: Integer; const ARecyclePercent: Integer): Integer;
var
  LNames: TStringList;
  LTarget: Integer;
begin
  Result := 0;
  if ACap <= 0 then Exit;
  LockJobs(ACatalogRoot);
  try
    LNames := JobNames(ACatalogRoot);
    try
      if LNames.Count < ACap then Exit(0);
      LTarget := Max(1, (ACap * Max(1, Min(90, ARecyclePercent))) div 100);
      Result := RecycleOldestStudioJobsLocked(ACatalogRoot, LNames, LTarget);
    finally
      LNames.Free;
    end;
  finally
    UnlockJobs(ACatalogRoot);
  end;
end;

function EnqueueStudioJob(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
var
  LRequest: TJSONObject;
  LExisting: TJSONObject;
  LPrepared: TJSONObject;
  LJob: TJSONObject;
  LNames: TStringList;
  LJobId: String;
  LKind: String;
  LName: String;
  LQueued: Integer;
  LRecycled: Integer;
  LRecycleTarget: Integer;
begin
  Need(AWrite <> nil, 'Job write is required');
  LJobId := Text(AWrite, 'job_id');
  if FileExists(StudioJobDirectory(ACatalogRoot, LJobId) + PathDelim + 'request.json') then
  begin
    LExisting := ReadStudioJobRequest(ACatalogRoot, LJobId);
    try
      LExisting.Delete('request_sha256');
      LExisting.Delete('project_snapshot');
      LExisting.Delete('worker_seconds');
      LExisting.Delete('comparison_before');
      { style_source and base_style_source are native immutable snapshots,
        never fields accepted in the submitted write. Retry compares the submitted payload;
        the stored snapshot and request identity remain untouched. }
      LExisting.Delete('style_source');
      LExisting.Delete('base_style_source');
      if IsStudioInstrumentalFollowup(LExisting.Strings['kind']) then
      begin
        LExisting.Delete('duration_ms');
        LExisting.Delete('seeds');
        LExisting.Delete('replay_source_job_id');
        LExisting.Delete('replay_source_plan_sha256');
      end;
      if LExisting.AsJSON <> AWrite.AsJSON then
      begin
        raise EStudioConflict.Create('Job identifier already binds different settings');
      end;
      Result := ReadStudioJob(ACatalogRoot, LJobId);
      Result.Add('already_queued', True);
      Exit;
    finally
      LExisting.Free;
    end;
  end;
  LPrepared := PrepareStudioJob(ACatalogRoot, AWrite);
  LPrepared.Free;
  LRequest := BuildJobRequest(ACatalogRoot, AWrite);
  LKind := LRequest.Strings['kind'];
  try
    LockJobs(ACatalogRoot);
    try
      if FileExists(StudioJobDirectory(ACatalogRoot, LJobId) + PathDelim + 'request.json') then
      begin
        LExisting := ReadStudioJobRequest(ACatalogRoot, LJobId);
        try
          if LExisting.AsJSON <> LRequest.AsJSON then
          begin
            raise EStudioConflict.Create('Job identifier already binds different settings');
          end;
        finally
          LExisting.Free;
        end;
        Result := ReadStudioJob(ACatalogRoot, LJobId);
        Result.Add('already_queued', True);
        Exit;
      end;
      LRecycled := 0;
      LNames := JobNames(ACatalogRoot);
      try
        if LNames.Count >= MaximumStudioJobs then
        begin
          LRecycleTarget := Max(1, (MaximumStudioJobs * StudioJobRecyclePercent) div 100);
          LRecycled := RecycleOldestStudioJobsLocked(ACatalogRoot, LNames, LRecycleTarget);
          if LRecycled > 0 then
          begin
            LNames.Free;
            LNames := JobNames(ACatalogRoot);
          end;
        end;
        Need(LNames.Count < MaximumStudioJobs, 'Retained job limit reached');
        LQueued := 0;
        for LName in LNames do
        begin
          LExisting := ReadStudioJobSummary(ACatalogRoot, LName);
          try
            if not Terminal(LExisting.Strings['status']) then
            begin
              Inc(LQueued);
            end;
          finally
            LExisting.Free;
          end;
        end;
        Need(LQueued < MaximumStudioQueuedJobs, 'Queued job limit reached');
      finally
        LNames.Free;
      end;
      Need(not DirectoryExists(StudioJobDirectory(ACatalogRoot, LJobId)),
        'Interrupted job creation exists; retain it and choose a new identifier');
      WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, LJobId) + PathDelim + 'request.json', LRequest);
      LJob := TJSONObject.Create;
      try
        LJob.Add('format', StudioJobFormat);
        LJob.Add('job_id', LJobId);
        LJob.Add('kind', LKind);
        LJob.Add('request_sha256', LRequest.Strings['request_sha256']);
        LJob.Add('event_revision', 1);
        LJob.Add('status', 'queued');
        LJob.Add('stage', 'queued');
        LJob.Add('done', 0);
        LJob.Add('total', 0);
        LJob.Add('cancel_requested', False);
        LJob.Add('results', TJSONObject.Create);
        LJob.Add('error_code', '');
        LJob.Add('error_message', '');
        LJob.Add('project_id', Text(AWrite, 'project_id', False));
        if IsStudioInstrumentalFollowup(LKind) then
          LJob.Add('parent_job_id', LRequest.Strings['parent_job_id']);
        if not IsStudioInstrumentalFollowup(LKind) and (LRequest.Find('comparison_before') <> nil) then
          LJob.Add('parent_job_id', LRequest.Objects['comparison_before'].Strings['job_id']);
        AddState(ACatalogRoot, LJobId, LJob);
      finally
        LJob.Free;
      end;
      Result := ReadStudioJob(ACatalogRoot, LJobId);
      Result.Add('already_queued', False);
      if LRecycled > 0 then
        Result.Add('recycled_jobs', LRecycled);
    finally
      UnlockJobs(ACatalogRoot);
    end;
    PublishSummaryAfterUnlock(ACatalogRoot, LJobId, Result, False);
  finally
    LRequest.Free;
  end;
end;

function JobMarkedRemoved(const ACatalogRoot, AJobId: String): Boolean;
var
  LMetaPath: String;
  LMeta: TJSONObject;
begin
  Result := False;
  LMetaPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'operator-meta.json';
  if not FileExists(LMetaPath) then Exit;
  LMeta := nil;
  try
    LMeta := ReadStudioJSON(LMetaPath);
    if LMeta <> nil then
      Result := LMeta.Get('removed', False);
  except
    Result := False;
  end;
  LMeta.Free;
end;

function ListStudioJobs(const ACatalogRoot: String): TJSONObject;
var
  LNames: TStringList;
  LName, LRoot, LDir, LMetaPath, LSumPath, LKeyId: String;
  LRows: TJSONArray;
  LRow, LMeta: TJSONObject;
  LItems: array of TJSONObject;
  LTimes: array of Int64;
  LIds: array of String;
  LCount, I, J: Integer;
  LCreatedMs, LKeyTime: Int64;
  LRemoved, LNeedsBackfill: Boolean;
begin
  Result := TJSONObject.Create;
  LItems := nil;
  LCount := 0;
  try
    Result.Add('format', StudioJobsFormat);
    LRows := TJSONArray.Create;
    Result.Add('jobs', LRows);
    LRoot := JobsRoot(ACatalogRoot);
    LNames := JobNames(ACatalogRoot);
    try
      SetLength(LItems, LNames.Count);
      SetLength(LTimes, LNames.Count);
      SetLength(LIds, LNames.Count);
      for LName in LNames do
      begin
        LDir := LRoot + PathDelim + LName;
        CheckLeafNotLink(LDir);
        LMetaPath := LDir + PathDelim + 'operator-meta.json';
        LRemoved := False;
        if FileExists(LMetaPath) then
        begin
          LMeta := nil;
          try
            LMeta := ReadStudioJSONFast(LMetaPath);
            if LMeta <> nil then LRemoved := LMeta.Get('removed', False);
          except
            LRemoved := False;
          end;
          LMeta.Free;
        end;
        if LRemoved then Continue;
        LSumPath := LDir + PathDelim + 'summary.json';
        LRow := nil;
        if FileExists(LSumPath) then
        begin
          try
            LRow := ReadStudioJSONFast(LSumPath);
            if (LRow = nil) or (LRow.Get('job_id', '') <> LName) or
              (LRow.Find('status') = nil) or (LRow.Find('event_revision') = nil) then
              FreeAndNil(LRow)
            else
            begin
              LNeedsBackfill :=
                IsStudioInstrumentalJob(LRow.Get('kind', '')) and
                (LRow.Get('status', '') = 'completed') and
                (LRow.Get('duration_ms', Int64(0)) <= 0);
              if LNeedsBackfill then
                FreeAndNil(LRow);
            end;
          except
            FreeAndNil(LRow);
          end;
        end;
        if LRow = nil then
        begin
          { Another request may be mid-EnqueueStudioJob between CreateDir and
            writing 00000001.event.json; skip transient uninitialized dirs cleanly. }
          if not FileExists(LDir + PathDelim + '00000001.event.json') then
            Continue;
          LRow := ReadStudioJobSummary(ACatalogRoot, LName);
        end;
        LCreatedMs := LRow.Get('created_at_ms', Int64(0));
        if LCreatedMs <= 0 then
        begin
          LCreatedMs := ReadStudioJobCreatedAtMs(ACatalogRoot, LName);
          if LCreatedMs > 0 then
          begin
            LRow.Delete('created_at_ms');
            LRow.Add('created_at_ms', LCreatedMs);
          end;
        end;
        LItems[LCount] := LRow;
        LTimes[LCount] := LCreatedMs;
        LIds[LCount] := LName;
        Inc(LCount);
      end;
    finally
      LNames.Free;
    end;
    { Stable chronological sort ascending (oldest -> newest; tie-break by job_id)
      so TStudioPump FIFO polling claims oldest queued jobs first AND reverse-order
      Studio UI lists show newest jobs first. }
    for I := 1 to LCount - 1 do
    begin
      LRow := LItems[I];
      LKeyTime := LTimes[I];
      LKeyId := LIds[I];
      J := I - 1;
      while (J >= 0) and
        ((LTimes[J] > LKeyTime) or
         ((LTimes[J] = LKeyTime) and (CompareStr(LIds[J], LKeyId) > 0))) do
      begin
        LItems[J + 1] := LItems[J];
        LTimes[J + 1] := LTimes[J];
        LIds[J + 1] := LIds[J];
        Dec(J);
      end;
      LItems[J + 1] := LRow;
      LTimes[J + 1] := LKeyTime;
      LIds[J + 1] := LKeyId;
    end;
    for I := 0 to LCount - 1 do
    begin
      LRows.Add(LItems[I]);
      LItems[I] := nil;
    end;
    Result.Add('count', LRows.Count);
    Result.Add('maximum_retained', MaximumStudioJobs);
    Result.Add('maximum_queued', MaximumStudioQueuedJobs);
    Result.Add('maximum_worker_seconds', MaximumStudioSessionSeconds);
    Result.Add('maximum_generation_seconds', MaximumStudioSessionSeconds);
    Result.Add('maximum_training_seconds', MaximumStudioTrainingSeconds);
    Result.Add('maximum_track_duration_ms', 86400000);
    Result.Add('maximum_library_refresh_seconds', MaximumStudioLibrarySeconds);
    Result.Add('logical_memory_budget_bytes', MaximumStudioJobMemoryBytes);
  except
    for I := 0 to LCount - 1 do
      LItems[I].Free;
    Result.Free;
    raise;
  end;
end;

function StudioJobCancelled(const ACatalogRoot, AJobId: String): Boolean;
begin
  Result := FileExists(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'cancel.json');
end;

procedure AdvanceStudioJob(const ACatalogRoot, AJobId, AStatus, AStage: String;
  const ADone, ATotal: Int64; const AResults: TJSONObject;
  const AErrorCode: String; const AErrorMessage: String;
  const AProgressUnit: String; const AProgressPass: Integer;
  const AWorkflow: TJSONObject);
var
  LJob: TJSONObject;
begin
  Need((AStatus = 'running') or Terminal(AStatus), 'Invalid worker job status');
  { total zero retains the primary progress contract's unknown total;
    positive activity is real work, never an implied completion percentage. }
  Need((ADone >= 0) and (ATotal >= 0) and
    ((ATotal = 0) or (ADone <= ATotal)) and (Length(AStage) <= 64),
    'Invalid job progress');
  Need((AProgressPass >= 0) and
    ((AProgressUnit = '') or (AProgressUnit = 'bytes') or
     (AProgressUnit = 'observations') or (AProgressUnit = 'frames') or
     (AProgressUnit = 'items') or (AProgressUnit = 'milliseconds')),
    'Invalid job progress units');
  LJob := nil;
  try
    LockJobs(ACatalogRoot);
    try
      LJob := ReadStudioJob(ACatalogRoot, AJobId);
      Need(not Terminal(LJob.Strings['status']), 'Terminal job cannot be replaced');
      Need((AStatus <> 'completed') or not LJob.Booleans['cancel_requested'],
        'Cancelled job cannot complete');
      LJob.Integers['event_revision'] := LJob.Integers['event_revision'] + 1;
      Need(LJob.Integers['event_revision'] <= 100000, 'Job event limit reached');
      LJob.Strings['status'] := AStatus;
      LJob.Strings['stage'] := AStage;
      LJob.Int64s['done'] := ADone;
      LJob.Int64s['total'] := ATotal;
      LJob.Strings['progress_unit'] := AProgressUnit;
      LJob.Integers['progress_pass'] := AProgressPass;
      if AWorkflow <> nil then
      begin
        LJob.Delete('workflow');
        LJob.Add('workflow', AWorkflow.Clone);
      end;
      LJob.Strings['error_code'] := AErrorCode;
      LJob.Strings['error_message'] := Copy(AErrorMessage, 1, 256);
      if AResults <> nil then
      begin
        LJob.Delete('results');
        LJob.Add('results', AResults.Clone);
      end;
      AddState(ACatalogRoot, AJobId, LJob);
    finally
      UnlockJobs(ACatalogRoot);
    end;
    PublishSummaryAfterUnlock(ACatalogRoot, AJobId, LJob, StudioJobCancelled(ACatalogRoot, AJobId));
  finally
    LJob.Free;
  end;
end;

function CancelStudioJob(const ACatalogRoot, AJobId: String): TJSONObject;
var
  LMarker: TJSONObject;
  LUpdated: Boolean;
begin
  { a finite native progress commit can outlive the ordinary two-second
    writer wait. Cancel gets ten seconds, still inside the app's fifteen-second
    request bound. Do not remove another writer's lock or bypass its journal. }
  LUpdated := False;
  LockJobs(ACatalogRoot, 10000);
  try
    Result := ReadStudioJob(ACatalogRoot, AJobId);
    try
      if Terminal(Result.Strings['status']) then
      begin
        Exit;
      end;
      if not StudioJobCancelled(ACatalogRoot, AJobId) then
      begin
        LMarker := TJSONObject.Create;
        try
          LMarker.Add('job_id', AJobId);
          LMarker.Add('request_sha256', Result.Strings['request_sha256']);
          WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'cancel.json', LMarker);
        finally
          LMarker.Free;
        end;
      end;
      Result.Booleans['cancel_requested'] := True;
      LUpdated := True;
      if Result.Strings['status'] = 'queued' then
      begin
        Result.Integers['event_revision'] := Result.Integers['event_revision'] + 1;
        Result.Strings['status'] := 'cancelled';
        Result.Strings['stage'] := 'cancelled_before_start';
        AddState(ACatalogRoot, AJobId, Result);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    UnlockJobs(ACatalogRoot);
  end;
  if LUpdated then
    PublishSummaryAfterUnlock(ACatalogRoot, AJobId, Result, True);
end;

function ClaimStudioJob(const ACatalogRoot, AJobId: String;
  const ASlotIndex: Integer): TJSONObject;
var
  LState: TJSONObject;
  LOwner: TJSONObject;
  LStream: Boolean;
  LLock: String;
begin
  LockJobs(ACatalogRoot);
  try
    Result := ReadStudioJobRequest(ACatalogRoot, AJobId);
    try
      LStream := Result.Strings['kind'] = 'stream_generate';
      LLock := StudioWorkerLockDirectory(ACatalogRoot, LStream, ASlotIndex);
      LState := ReadStudioJob(ACatalogRoot, AJobId);
      try
        Need(LState.Strings['status'] = 'queued', 'Only a queued job can be claimed');
      finally
        LState.Free;
      end;
      Need(not StudioJobCancelled(ACatalogRoot, AJobId), 'Job was cancelled before claim');
      Need(CreateDir(LLock),
        'A Studio worker already owns this catalog slot');
      LOwner := TJSONObject.Create;
      try
        LOwner.Add('process_id', GetProcessID);
        LOwner.Add('job_id', AJobId);
        LOwner.Add('worker_slot', Max(0, ASlotIndex));
        WriteStudioJSONNew(LLock + PathDelim + 'owner.json', LOwner);
      finally
        LOwner.Free;
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    UnlockJobs(ACatalogRoot);
  end;
  try
    AdvanceStudioJob(ACatalogRoot, AJobId, 'running', 'preflight', 0, 0);
  except
    Result.Free;
    ReleaseStudioWorker(ACatalogRoot, LStream, ASlotIndex);
    raise;
  end;
end;

function StudioWorkerLockDirectory(const ACatalogRoot: String;
  const AStream: Boolean; const ASlotIndex: Integer): String;
var
  LSuffix: String;
begin
  if ASlotIndex > 0 then LSuffix := '-' + IntToStr(ASlotIndex)
  else LSuffix := '';
  Result := JobsRoot(ACatalogRoot) + PathDelim;
  if AStream then Result := Result + '.stream-worker-lock' + LSuffix
  else Result := Result + '.worker-lock' + LSuffix;
end;

function StudioWorkerLockDirectories(const ACatalogRoot: String): TStringList;
var
  LRoot: String;
  LFound: TSearchRec;
  LStatus: Integer;
begin
  Result := TStringList.Create;
  LRoot := JobsRoot(ACatalogRoot);
  if not DirectoryExists(LRoot) then Exit;
  LStatus := FindFirst(LRoot + PathDelim + '.*', faAnyFile, LFound);
  if LStatus = 0 then
  begin
    try
      while LStatus = 0 do
      begin
        if ((LFound.Attr and faDirectory) <> 0) and
           ((LFound.Name = '.worker-lock') or
            (Pos('.worker-lock-', LFound.Name) = 1) or
            (LFound.Name = '.stream-worker-lock') or
            (Pos('.stream-worker-lock-', LFound.Name) = 1)) then
        begin
          Result.Add(LRoot + PathDelim + LFound.Name);
        end;
        LStatus := FindNext(LFound);
      end;
    finally
      SysUtils.FindClose(LFound);
    end;
  end;
end;

procedure ReleaseStudioWorkerLockPath(const ALockPath: String);
begin
  if FileExists(ALockPath + PathDelim + 'owner.json') then
  begin
    SysUtils.DeleteFile(ALockPath + PathDelim + 'owner.json');
  end;
  if DirectoryExists(ALockPath) then
  begin
    RemoveDir(ALockPath);
  end;
end;

procedure ReleaseStudioWorker(const ACatalogRoot: String; const AStream: Boolean;
  const ASlotIndex: Integer);
begin
  ReleaseStudioWorkerLockPath(StudioWorkerLockDirectory(ACatalogRoot, AStream, ASlotIndex));
end;

procedure RecoverStudioJobs(const ACatalogRoot: String; const AWorkerStopped: Boolean);
var
  LNames, LLocks: TStringList;
  LName, LLockDir: String;
  LJob: TJSONObject;
begin
  Need(AWorkerStopped, 'Cannot recover jobs while a worker may be alive');
  if DirectoryExists(JobsRoot(ACatalogRoot) + PathDelim + '.write-lock') then
  begin
    Need(RemoveDir(JobsRoot(ACatalogRoot) + PathDelim + '.write-lock'),
      'Interrupted writer lock is not empty; retain and inspect it');
  end;
  if FileExists(JobsRoot(ACatalogRoot) + PathDelim + '.prepare-lock.owner') then
  begin
    SysUtils.DeleteFile(JobsRoot(ACatalogRoot) + PathDelim + '.prepare-lock.owner');
  end;
  if DirectoryExists(JobsRoot(ACatalogRoot) + PathDelim + '.prepare-lock') then
  begin
    RemoveDir(JobsRoot(ACatalogRoot) + PathDelim + '.prepare-lock');
  end;
  LNames := JobNames(ACatalogRoot);
  try
    for LName in LNames do
    begin
      LJob := ReadStudioJob(ACatalogRoot, LName);
      try
        if LJob.Strings['status'] = 'running' then
        begin
          AdvanceStudioJob(ACatalogRoot, LName, 'failed', 'interrupted', 0, 0,
            nil, 'interrupted', 'Worker stopped before a terminal receipt; retained files are not accepted');
        end;
      finally
        LJob.Free;
      end;
    end;
  finally
    LNames.Free;
  end;
  LLocks := StudioWorkerLockDirectories(ACatalogRoot);
  try
    for LLockDir in LLocks do
      ReleaseStudioWorkerLockPath(LLockDir);
  finally
    LLocks.Free;
  end;
  ReleaseStudioWorker(ACatalogRoot, False, 0);
  ReleaseStudioWorker(ACatalogRoot, True, 0);
end;

function SongRecord(const ACatalogRoot: String; const AJob: TJSONObject): TJSONObject;
var LPath: String; LResult, LAudio, LSaved: TJSONObject;
begin
  Result := nil;
  if not IsStudioInstrumentalJob(AJob.Strings['kind']) or
    (AJob.Strings['status'] <> 'completed') then Exit;
  LResult := AJob.Objects['results'];
  if (LResult = nil) or (LResult.Arrays['outputs'].Count <> 1) then Exit;
  LAudio := LResult.Arrays['outputs'].Objects[0];
  Need(ValidHash(LAudio.Strings['wav_sha256']) and
    (LAudio.Int64s['frame_count'] > 0) and (LAudio.Integers['sample_rate'] > 0),
    'Completed song audio metadata is invalid');
  Result := TJSONObject.Create(['format', 'pythian.studio.song.v1',
    'job_id', AJob.Strings['job_id'], 'project_id', AJob.Strings['project_id'],
    'title', 'Track ' + AJob.Strings['job_id'], 'playlist', '', 'saved', False,
    'wav_sha256', LAudio.Strings['wav_sha256'],
    'frame_count', LAudio.Int64s['frame_count'],
    'sample_rate', LAudio.Integers['sample_rate']]);
  try
    LPath := StudioJobDirectory(ACatalogRoot, AJob.Strings['job_id']) + PathDelim + 'song.json';
    if not FileExists(LPath) then Exit;
    LSaved := ReadStudioJSON(LPath);
    try
      Need((LSaved.Strings['format'] = 'pythian.studio.song.v1') and
        (LSaved.Strings['job_id'] = AJob.Strings['job_id']) and
        (LSaved.Strings['wav_sha256'] = LAudio.Strings['wav_sha256']),
        'Saved song differs from its completed generation');
      Result.Strings['title'] := LSaved.Strings['title'];
      Result.Strings['playlist'] := LSaved.Strings['playlist'];
      Result.Booleans['saved'] := True;
    finally LSaved.Free end;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

function ListStudioSongs(const ACatalogRoot: String): TJSONObject;
var LJob, LSong: TJSONObject; LRows: TJSONArray; LNames: TStringList; LName: String;
begin
  Result := TJSONObject.Create(['format', 'pythian.studio.songs.v1']);
  try
    LRows := TJSONArray.Create;
    Result.Add('songs', LRows);
    LNames := JobNames(ACatalogRoot);
    try
      for LName in LNames do
      begin
        LJob := ReadStudioJob(ACatalogRoot, LName);
        try LSong := SongRecord(ACatalogRoot, LJob) finally LJob.Free end;
        if LSong <> nil then LRows.Add(LSong);
      end;
    finally LNames.Free end;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

function SaveStudioSong(const ACatalogRoot: String;
  const AWrite: TJSONObject): TJSONObject;
const CNames: array[0..2] of String = ('job_id', 'title', 'playlist');
var LJob: TJSONObject; LField, LValue, LPath: String; I: Integer;
begin
  Need((AWrite <> nil) and (AWrite.Count = 4) and
    (AWrite.Get('format', '') = 'pythian.studio.song.write.v1'), 'Invalid song save');
  for LField in CNames do
  begin
    Need((AWrite.Find(LField) <> nil) and (AWrite.Find(LField).JSONType = jtString),
      'Song ' + LField + ' must be text');
    LValue := Trim(AWrite.Strings[LField]);
    Need((LValue <> '') and (Length(LValue) <= 160), 'Choose a short song title and playlist name');
    for I := 1 to Length(LValue) do
      Need(Ord(LValue[I]) >= 32, 'Song names cannot contain control characters');
  end;
  Result := nil;
  LockJobs(ACatalogRoot);
  try
    LJob := ReadStudioJob(ACatalogRoot, AWrite.Strings['job_id']);
    try Result := SongRecord(ACatalogRoot, LJob) finally LJob.Free end;
    Need(Result <> nil, 'Only a completed instrumental track can be saved');
    try
      Result.Strings['title'] := Trim(AWrite.Strings['title']);
      Result.Strings['playlist'] := Trim(AWrite.Strings['playlist']);
      Result.Booleans['saved'] := True;
      LPath := StudioJobDirectory(ACatalogRoot, AWrite.Strings['job_id']) + PathDelim + 'song.json';
      ReplaceStudioJSON(LPath, Result);
    except
      FreeAndNil(Result);
      raise;
    end;
  finally UnlockJobs(ACatalogRoot) end;
end;

initialization
  InitCriticalSection(GJobsLock);

finalization
  DoneCriticalSection(GJobsLock);

end.
