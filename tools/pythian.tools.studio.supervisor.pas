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
unit pythian.tools.studio.supervisor;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  SyncObjs;

const
  DefaultStudioMaxWorkers = 2;
  MaximumStudioWorkers = 4;

type
  { Owns a bounded pool (1..4, default 2 or PYTHIAN_STUDIO_MAX_WORKERS) of
    configured child workers for Studio jobs. Catalog-mutating library jobs stay
    strictly serialized while audio generation/learning jobs run concurrently
    across independent worker lock slots (.worker-lock, .worker-lock-1, ...). }
  TStudioJobSupervisor = class
  private
    FCatalogRoot: String;
    FLibraryRoot: String;
    FWorkerExecutable: String;
    FMaxWorkers: Integer;
    FActiveWorkers: LongInt;
    FThread: TThread;
    FWake: TEvent;
    FLock: TFileStream;
    FMessageLock: TRTLCriticalSection;
    FLastError: String;
    procedure SetLastError(const AMessage: String);
    function GetLastError: String;
    function GetActiveWorkerCount: Integer;
    procedure SetActiveWorkerCount(const ACount: Integer);
  public
    constructor Create(const ACatalogRoot, ALibraryRoot, AWorkerExecutable: String;
      const AMaxWorkers: Integer = 0);
    destructor Destroy; override;
    procedure Notify;
    property LastError: String read GetLastError;
    property MaxWorkers: Integer read FMaxWorkers;
    property ActiveWorkerCount: Integer read GetActiveWorkerCount;
  end;

implementation

uses
  SysUtils,
  Process,
  fpjson,
  pythian.audio,
  pythian.tools.studio.jobs
  {$IFDEF MSWINDOWS}, Windows{$ELSE}, BaseUnix, Unix{$ENDIF};

type
  TStudioWorkerSlot = record
    Process: TProcess;
    JobId: String;
    Kind: String;
    IsStream: Boolean;
    Started: QWord;
    MaximumSeconds: Integer;
    CancelAt: QWord;
    Log: TFileStream;
  end;

  TStudioPump = class(TThread)
  private
    FOwner: TStudioJobSupervisor;
    FSlots: array of TStudioWorkerSlot;
    procedure DrainSlot(const ASlotIndex: Integer);
    procedure StopSlot(const ASlotIndex: Integer; const ACode, AMessage: String);
    procedure StopAllSlots(const ACode, AMessage: String);
    function JobAssignedToSlot(const AJobId: String): Boolean;
    function HasExclusiveRunningJob: Boolean;
    function CountActiveSlots: Integer;
    procedure Poll;
  protected
    procedure Execute; override;
  public
    constructor Create(const AOwner: TStudioJobSupervisor);
    destructor Destroy; override;
  end;

function IsExclusiveCatalogJobKind(const AKind: String): Boolean;
begin
  Result := (AKind = 'library_refresh') or (AKind = 'library_discover') or
    (AKind = 'library_prepare') or (AKind = 'source_import');
end;

function ResolveMaxWorkers(const ARequested: Integer): Integer;
var
  LEnv: String;
  LParsed: Integer;
begin
  if ARequested > 0 then
    Result := ARequested
  else
  begin
    LEnv := Trim(SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_MAX_WORKERS'));
    if (LEnv <> '') and TryStrToInt(LEnv, LParsed) then
      Result := LParsed
    else
      Result := DefaultStudioMaxWorkers;
  end;
  if Result < 1 then Result := 1;
  if Result > MaximumStudioWorkers then Result := MaximumStudioWorkers;
end;

function ProcessAlive(const AId: Int64): Boolean;
{$IFDEF MSWINDOWS}
var
  LHandle: THandle;
{$ENDIF}
begin
  if (AId <= 0) or (AId > High(Cardinal)) then
  begin
    Exit(False);
  end;
  {$IFDEF MSWINDOWS}
  LHandle := OpenProcess(SYNCHRONIZE, False, Cardinal(AId));
  if LHandle = 0 then
  begin
    if GetLastError = ERROR_INVALID_PARAMETER then
    begin
      Exit(False);
    end;
    raise EAudio.Create('Cannot establish stopped Studio worker identity');
  end;
  try
    Result := WaitForSingleObject(LHandle, 0) = WAIT_TIMEOUT;
  finally
    CloseHandle(LHandle);
  end;
  {$ELSE}
  Result := (fpKill(AId, 0) = 0) or (fpGetErrno <> ESysESRCH);
  {$ENDIF}
end;

constructor TStudioJobSupervisor.Create(const ACatalogRoot, ALibraryRoot,
  AWorkerExecutable: String; const AMaxWorkers: Integer);
var
  LRoot: String;
  LOwner: TJSONObject;
  LLocks: TStringList;
  LWorkerLock: String;
begin
  inherited Create;
  InitCriticalSection(FMessageLock);
  FCatalogRoot := ExpandFileName(ACatalogRoot);
  FLibraryRoot := ExpandFileName(ALibraryRoot);
  FWorkerExecutable := ExpandFileName(AWorkerExecutable);
  FMaxWorkers := ResolveMaxWorkers(AMaxWorkers);
  FActiveWorkers := 0;
  if not DirectoryExists(FCatalogRoot) or not FileExists(FWorkerExecutable) then
  begin
    raise EAudio.Create('Studio catalog or configured native worker is unavailable');
  end;
  LRoot := IncludeTrailingPathDelimiter(FCatalogRoot) + 'studio' + PathDelim + 'jobs';
  ForceDirectories(LRoot);
  FLock := TFileStream.Create(LRoot + PathDelim + '.supervisor.lock',
    fmCreate or fmShareExclusive);
  {$IFNDEF MSWINDOWS}
  if fpFlock(FLock.Handle, LOCK_EX or LOCK_NB) <> 0 then
  begin
    raise EAudio.Create('A Studio supervisor already owns this catalog');
  end;
  {$ENDIF}
  LLocks := StudioWorkerLockDirectories(FCatalogRoot);
  try
    for LWorkerLock in LLocks do
    begin
      if FileExists(LWorkerLock + PathDelim + 'owner.json') then
      begin
        LOwner := ReadStudioJSON(LWorkerLock + PathDelim + 'owner.json');
        try
          if ProcessAlive(LOwner.Int64s['process_id']) then
          begin
            raise EAudio.Create('An earlier Studio worker is still running; do not start another');
          end;
        finally
          LOwner.Free;
        end;
      end;
    end;
  finally
    LLocks.Free;
  end;
  RecoverStudioJobs(FCatalogRoot, True);
  FWake := TEvent.Create(nil, False, False, '');
  FThread := TStudioPump.Create(Self);
  FThread.Start;
end;

destructor TStudioJobSupervisor.Destroy;
begin
  if FThread <> nil then FThread.Terminate;
  Notify;
  if FThread <> nil then
  begin
    FThread.WaitFor;
    FThread.Free;
  end;
  FWake.Free;
  FLock.Free;
  DoneCriticalSection(FMessageLock);
  inherited Destroy;
end;

procedure TStudioJobSupervisor.Notify;
begin
  if FWake <> nil then
  begin
    FWake.SetEvent;
  end;
end;

procedure TStudioJobSupervisor.SetLastError(const AMessage: String);
begin
  EnterCriticalSection(FMessageLock);
  try
    FLastError := AMessage;
  finally
    LeaveCriticalSection(FMessageLock);
  end;
end;

function TStudioJobSupervisor.GetLastError: String;
begin
  EnterCriticalSection(FMessageLock);
  try
    Result := FLastError;
  finally
    LeaveCriticalSection(FMessageLock);
  end;
end;

function TStudioJobSupervisor.GetActiveWorkerCount: Integer;
begin
  EnterCriticalSection(FMessageLock);
  try
    Result := FActiveWorkers;
  finally
    LeaveCriticalSection(FMessageLock);
  end;
end;

procedure TStudioJobSupervisor.SetActiveWorkerCount(const ACount: Integer);
begin
  EnterCriticalSection(FMessageLock);
  try
    FActiveWorkers := ACount;
  finally
    LeaveCriticalSection(FMessageLock);
  end;
end;

constructor TStudioPump.Create(const AOwner: TStudioJobSupervisor);
var
  I: Integer;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
  SetLength(FSlots, FOwner.FMaxWorkers);
  for I := 0 to High(FSlots) do
    FSlots[I] := Default(TStudioWorkerSlot);
end;

destructor TStudioPump.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FSlots) do
  begin
    FreeAndNil(FSlots[I].Log);
    FreeAndNil(FSlots[I].Process);
  end;
  inherited Destroy;
end;

procedure TStudioPump.DrainSlot(const ASlotIndex: Integer);
var
  LBytes: array[0..65535] of Byte;
  LCount: Integer;
begin
  if (FSlots[ASlotIndex].Process = nil) or (FSlots[ASlotIndex].Log = nil) then
  begin
    Exit;
  end;
  while FSlots[ASlotIndex].Process.Output.NumBytesAvailable > 0 do
  begin
    LCount := FSlots[ASlotIndex].Process.Output.Read(LBytes, SizeOf(LBytes));
    if LCount <= 0 then
    begin
      Break;
    end;
    if FSlots[ASlotIndex].Log.Size + LCount > 1048576 then
    begin
      raise EAudio.Create('Studio worker diagnostic output exceeds its bound');
    end;
    FSlots[ASlotIndex].Log.WriteBuffer(LBytes, LCount);
  end;
end;

procedure TStudioPump.StopSlot(const ASlotIndex: Integer; const ACode, AMessage: String);
var
  LState: TJSONObject;
  LStatus, LJobId: String;
  LIsStream: Boolean;
begin
  if FSlots[ASlotIndex].Process = nil then
  begin
    Exit;
  end;
  LJobId := FSlots[ASlotIndex].JobId;
  LIsStream := FSlots[ASlotIndex].IsStream;
  if FSlots[ASlotIndex].Process.Running then
  begin
    FSlots[ASlotIndex].Process.Terminate(1);
    FSlots[ASlotIndex].Process.WaitOnExit(5000);
    if FSlots[ASlotIndex].Process.Running then
    begin
      raise EAudio.Create('Owned Studio worker did not terminate; retain lock and stop supervision');
    end;
  end;
  DrainSlot(ASlotIndex);
  ReleaseStudioWorker(FOwner.FCatalogRoot, LIsStream, ASlotIndex);
  if LJobId <> '' then
  begin
    LState := ReadStudioJob(FOwner.FCatalogRoot, LJobId);
    try
      if (LState.Strings['status'] = 'running') or (LState.Strings['status'] = 'queued') then
      begin
        LStatus := 'failed';
        if StudioJobCancelled(FOwner.FCatalogRoot, LJobId) then
        begin
          LStatus := 'cancelled';
        end;
        AdvanceStudioJob(FOwner.FCatalogRoot, LJobId, LStatus, ACode, 0, 0,
          nil, ACode, AMessage);
      end;
    finally
      LState.Free;
    end;
  end;
  FreeAndNil(FSlots[ASlotIndex].Log);
  FreeAndNil(FSlots[ASlotIndex].Process);
  FSlots[ASlotIndex].JobId := '';
  FSlots[ASlotIndex].Kind := '';
  FSlots[ASlotIndex].IsStream := False;
  FSlots[ASlotIndex].Started := 0;
  FSlots[ASlotIndex].MaximumSeconds := 0;
  FSlots[ASlotIndex].CancelAt := 0;
end;

procedure TStudioPump.StopAllSlots(const ACode, AMessage: String);
var
  I: Integer;
begin
  for I := 0 to High(FSlots) do
  begin
    if FSlots[I].Process <> nil then
      StopSlot(I, ACode, AMessage);
  end;
  FOwner.SetActiveWorkerCount(0);
end;

function TStudioPump.JobAssignedToSlot(const AJobId: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(FSlots) do
    if (FSlots[I].Process <> nil) and (FSlots[I].JobId = AJobId) then
      Exit(True);
end;

function TStudioPump.HasExclusiveRunningJob: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(FSlots) do
    if (FSlots[I].Process <> nil) and IsExclusiveCatalogJobKind(FSlots[I].Kind) then
      Exit(True);
end;

function TStudioPump.CountActiveSlots: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FSlots) do
    if FSlots[I].Process <> nil then
      Inc(Result);
end;

procedure TStudioPump.Poll;
var
  LJobs: TJSONObject;
  LRow: TJSONObject;
  LIndex, LSlot: Integer;
  LFailDetail, LJobId, LKind: String;
  LHasFreeSlot: Boolean;
begin
  { 1. Monitor every active worker slot independently }
  for LSlot := 0 to High(FSlots) do
  begin
    if FSlots[LSlot].Process = nil then Continue;
    try
      DrainSlot(LSlot);
      if not FSlots[LSlot].Process.Running then
      begin
        LFailDetail := ReadStudioJobFailureDetail(FOwner.FCatalogRoot, FSlots[LSlot].JobId);
        if LFailDetail = '' then
          LFailDetail := 'Native worker stopped without a completed receipt';
        StopSlot(LSlot, 'worker_exit', LFailDetail);
        Continue;
      end;
      if GetTickCount64 - FSlots[LSlot].Started > QWord(FSlots[LSlot].MaximumSeconds) * 1000 then
      begin
        StopSlot(LSlot, 'runtime_budget', StudioTimeoutMessage);
        Continue;
      end;
      if StudioJobCancelled(FOwner.FCatalogRoot, FSlots[LSlot].JobId) then
      begin
        if FSlots[LSlot].CancelAt = 0 then
          FSlots[LSlot].CancelAt := GetTickCount64;
        if GetTickCount64 - FSlots[LSlot].CancelAt > 5000 then
          StopSlot(LSlot, 'cancelled', 'Stopped the owned worker after its cancellation grace period');
      end;
    except
      on E: Exception do
      begin
        FOwner.SetLastError(E.ClassName + ': Studio queue supervision failed; inspect retained worker log');
        if FSlots[LSlot].Process <> nil then
          StopSlot(LSlot, 'supervisor_error', 'Studio worker supervision failed');
      end;
    end;
  end;

  { 2. Dispatch eligible queued jobs into every free worker slot }
  LHasFreeSlot := False;
  for LSlot := 0 to High(FSlots) do
    if FSlots[LSlot].Process = nil then
    begin
      LHasFreeSlot := True;
      Break;
    end;
  if LHasFreeSlot then
  begin
    try
      LJobs := ListStudioJobs(FOwner.FCatalogRoot);
      try
        for LIndex := 0 to LJobs.Arrays['jobs'].Count - 1 do
        begin
          LRow := LJobs.Arrays['jobs'].Objects[LIndex];
          if LRow.Strings['status'] <> 'queued' then Continue;
          LJobId := LRow.Strings['job_id'];
          if JobAssignedToSlot(LJobId) then Continue;
          LKind := LRow.Get('kind', '');
          if IsExclusiveCatalogJobKind(LKind) and HasExclusiveRunningJob then
            Continue;

          { Pick first free slot (preferring Slot 0 so single-job runs keep .worker-lock) }
          LSlot := -1;
          for LSlot := 0 to High(FSlots) do
            if FSlots[LSlot].Process = nil then Break;
          if (LSlot < 0) or (LSlot > High(FSlots)) or (FSlots[LSlot].Process <> nil) then
            Break;

          FSlots[LSlot].JobId := LJobId;
          FSlots[LSlot].Kind := LKind;
          FSlots[LSlot].IsStream := (LKind = 'stream_generate');
          FSlots[LSlot].MaximumSeconds := LRow.Integers['maximum_worker_seconds'];
          FSlots[LSlot].Process := TProcess.Create(nil);
          FSlots[LSlot].Process.Executable := FOwner.FWorkerExecutable;
          FSlots[LSlot].Process.Parameters.Add(FOwner.FCatalogRoot);
          FSlots[LSlot].Process.Parameters.Add(LJobId);
          FSlots[LSlot].Process.Parameters.Add(FOwner.FLibraryRoot);
          if LSlot > 0 then
            FSlots[LSlot].Process.Parameters.Add(IntToStr(LSlot));
          FSlots[LSlot].Process.Options := [poUsePipes, poStderrToOutput, poNoConsole];
          {$IFDEF MSWINDOWS}
          FSlots[LSlot].Process.ShowWindow := swoHIDE;
          {$ENDIF}
          FSlots[LSlot].Log := TFileStream.Create(StudioJobDirectory(FOwner.FCatalogRoot, LJobId) +
            PathDelim + 'worker.log', fmCreate or fmShareDenyWrite);
          FSlots[LSlot].Started := GetTickCount64;
          FSlots[LSlot].CancelAt := 0;
          FSlots[LSlot].Process.Execute;
        end;
      finally
        LJobs.Free;
      end;
    except
      on E: Exception do
        FOwner.SetLastError(E.ClassName + ': Studio queue poll failed; active workers kept running');
    end;
  end;

  FOwner.SetActiveWorkerCount(CountActiveSlots);
end;

procedure TStudioPump.Execute;
begin
  try
    while not Terminated do
    begin
      try
        Poll;
        FOwner.SetLastError('');
      except
        on E: Exception do
        begin
          FOwner.SetLastError(E.ClassName + ': Studio queue supervision failed; inspect retained worker log');
        end;
      end;
      FOwner.FWake.WaitFor(250);
    end;
  finally
    StopAllSlots('service_stopped', 'Review service stopped; completed files retained, unfinished work rejected');
  end;
end;

end.
