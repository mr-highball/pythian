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
unit pythian.tools.studio.worker;

{$mode delphi}
{$H+}

interface

uses
  fpjson, pythian.progress;

type
  TStudioWorkerCheck = procedure of object;

{ One claimed Studio job with no service/session/browser dependency.
  Dispatches instrumental synthesis/style/followup, clip saving, and library
  discovery/preparation/refresh. Never falls back to full-mix source grains. }
function RunStudioWorker(const ACatalogRoot, AJobId, ALibraryRoot: String;
  const ASlotIndex: Integer = 0): Boolean;

implementation

uses
  Classes,
  SysUtils,
  pythian.audio,
  pythian.tools.studio.jobs,
  pythian.tools.studio.styles,
  pythian.tools.studio.instrumental,
  pythian.tools.studio.followup,
  pythian.tools.studio.clips,
  pythian.tools.studio.progress,
  pythian.tools.studio.&library,
  pythian.tools.studio.&library.discovery;

type
  TStudioWork = class
  private
    FCatalogRoot: String;
    FJobId: String;
    FRequest: TJSONObject;
    FStarted: QWord;
    FLastControlCheck: QWord;
    FMaximumMilliseconds: QWord;
    FLastProgressAt: QWord;
    FLastProgressStage: String;
    FLastProgressPass: Integer;
    FLastProgressDone: Int64;
    FLastProgressTotal: Int64;
    FRenderProgressGate: TStudioRenderProgressGate;
    FGenerationProgress: TStudioGenerationProgress;
    procedure Progress(const AStage: String; const ADone, ATotal: Int64;
      const AUnit: String = ''; const APass: Integer = 0);
    procedure AudioProgress(const AProgress: TWorkProgress);
    procedure LibraryProgress(const AStage: String; const ADone, ATotal: Int64);
  public
    constructor Create(const ACatalogRoot, AJobId: String; const ARequest: TJSONObject);
    procedure Check;
    procedure CheckNow;
    function FailureResults: TJSONObject;
    function Run(const ALibraryRoot: String): TJSONObject;
  end;

procedure WriteTextNew(const APath, AText: String);
var
  LStream: TFileStream;
begin
  if FileExists(APath) then
    raise EAudio.Create('Worker artifact already exists');
  LStream := TFileStream.Create(APath, fmCreate or fmShareExclusive);
  try
    if Length(AText) > 0 then
      LStream.WriteBuffer(AText[1], Length(AText));
    if not FileFlush(LStream.Handle) then
      raise EAudio.Create('Cannot flush worker artifact');
  finally
    LStream.Free;
  end;
end;

constructor TStudioWork.Create(const ACatalogRoot, AJobId: String;
  const ARequest: TJSONObject);
begin
  inherited Create;
  FCatalogRoot := ExpandFileName(ACatalogRoot);
  FJobId := AJobId;
  FRequest := ARequest;
  FStarted := GetTickCount64;
  FMaximumMilliseconds := QWord(StudioJobRequestRuntimeSeconds(FRequest)) * 1000;
end;

function TStudioWork.FailureResults: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('grounded_acceptance', False);
end;

procedure TStudioWork.Check;
begin
  if GetTickCount64 - FStarted > FMaximumMilliseconds then
  begin
    CheckNow;
    Exit;
  end;
  { Disk-backed control checks run at most every 100 ms so checkpoints never
    dominate inner audio/WFC loops. }
  if (FLastControlCheck <> 0) and
    (GetTickCount64 - FLastControlCheck < 100) then Exit;
  CheckNow;
end;

procedure TStudioWork.CheckNow;
begin
  FLastControlCheck := GetTickCount64;
  if StudioJobCancelled(FCatalogRoot, FJobId) then
    raise EStudioJobCancelled.Create('Studio job cancellation requested');
  if GetTickCount64 - FStarted > FMaximumMilliseconds then
    raise EStudioJobTimeout.Create(StudioTimeoutMessage);
end;

procedure TStudioWork.Progress(const AStage: String; const ADone, ATotal: Int64;
  const AUnit: String; const APass: Integer);
var
  LInstrumental: Boolean;
  LPreviousPhase: Integer;
  LWorkflow: TJSONObject;
begin
  Check;
  LInstrumental := IsStudioInstrumentalJob(FRequest.Strings['kind']);
  LPreviousPhase := FGenerationProgress.Phase;
  if LInstrumental then FGenerationProgress.Observe(AStage, ADone, ATotal);
  if (AStage = FLastProgressStage) and (APass = FLastProgressPass) and
    (ATotal = FLastProgressTotal) and (ADone >= FLastProgressDone) and
    ((ADone = FLastProgressDone) or
     (((ATotal = 0) or (ADone < ATotal)) and
      (GetTickCount64 - FLastProgressAt < 500))) then Exit;
  if LInstrumental then
  begin
    if not FRenderProgressGate.Accept(AStage, ADone, ATotal, GetTickCount64, True,
      FGenerationProgress.Phase <> LPreviousPhase) then Exit;
  end;
  LWorkflow := nil;
  try
    if LInstrumental then
    begin
      LWorkflow := TJSONObject.Create;
      LWorkflow.Add('phase', FGenerationProgress.Phase);
      LWorkflow.Add('phases', 4);
      LWorkflow.Add('done', FGenerationProgress.Done);
      LWorkflow.Add('total', FGenerationProgress.Total);
      LWorkflow.Add('unit', FGenerationProgress.Units);
    end;
    AdvanceStudioJob(FCatalogRoot, FJobId, 'running', AStage, ADone, ATotal,
      nil, '', '', AUnit, APass, LWorkflow);
  finally
    LWorkflow.Free;
  end;
  if LInstrumental then FRenderProgressGate.PublishedAt(GetTickCount64);
  FLastProgressAt := GetTickCount64;
  FLastProgressStage := AStage;
  FLastProgressPass := APass;
  FLastProgressDone := ADone;
  FLastProgressTotal := ATotal;
end;

procedure TStudioWork.AudioProgress(const AProgress: TWorkProgress);
begin
  Progress(AProgress.Stage, AProgress.Done, AProgress.Total,
    WorkUnitName(AProgress.Units), AProgress.Pass);
end;

procedure TStudioWork.LibraryProgress(const AStage: String; const ADone, ATotal: Int64);
begin
  if Pos('_bytes', AStage) > 0 then Progress(AStage, ADone, ATotal, 'bytes')
  else Progress(AStage, ADone, ATotal, 'items');
end;

function TStudioWork.Run(const ALibraryRoot: String): TJSONObject;
var
  LKind: String;
begin
  LKind := FRequest.Strings['kind'];
  if IsStudioInstrumentalFollowup(LKind) then
    Exit(RunStudioInstrumentalFollowup(FCatalogRoot, FJobId, FRequest, Check, AudioProgress));
  if LKind = 'clip_save' then
    Exit(PrepareStudioPlaylistClips(FCatalogRoot, ALibraryRoot, FJobId,
      FRequest.Objects['project_snapshot'].Objects['playlist'], AudioProgress));
  if (LKind = 'instrumental_generate') or (LKind = 'instrumental_style') then
    Exit(RunStudioInstrumental(FCatalogRoot, FJobId, FRequest, Check, AudioProgress,
      ALibraryRoot, '', LibraryProgress));
  if LKind = 'library_discover' then
    Exit(DiscoverStudioLibrary(FCatalogRoot, ALibraryRoot, LibraryProgress));
  if LKind = 'library_prepare' then
    Exit(PrepareStudioLibraryEntries(FCatalogRoot, ALibraryRoot,
      ReserveStudioJobStage(FCatalogRoot, ALibraryRoot, FJobId, 'library-prepare'),
      FRequest.Integers['discovery_revision'], FRequest.Arrays['entries'], LibraryProgress));
  if LKind = 'library_refresh' then
    Exit(RefreshStudioLibrary(FCatalogRoot, ALibraryRoot,
      ReserveStudioJobStage(FCatalogRoot, ALibraryRoot, FJobId, 'library-refresh'), LibraryProgress));
  raise EAudio.Create('Unsupported Studio worker job kind: ' + LKind);
end;

function RunStudioWorker(const ACatalogRoot, AJobId, ALibraryRoot: String;
  const ASlotIndex: Integer): Boolean;
var
  LRequest: TJSONObject;
  LResults: TJSONObject;
  LWork: TStudioWork;
  LWorkflow: TJSONObject;
  LStyleWrite, LSavedStyle: TJSONObject;
  LAutoStyleName: String;
  LMessage: String;
  LIsStream: Boolean;
begin
  Result := False;
  LRequest := ClaimStudioJob(ACatalogRoot, AJobId, ASlotIndex);
  LIsStream := LRequest.Get('kind', '') = 'stream_generate';
  try
    LWork := TStudioWork.Create(ACatalogRoot, AJobId, LRequest);
    try
      try
        LResults := LWork.Run(ALibraryRoot);
        LWorkflow := nil;
        try
          LWork.CheckNow;
          if IsStudioInstrumentalJob(LRequest.Strings['kind']) then
          begin
            LWorkflow := TJSONObject.Create(['phase', 4, 'phases', 4,
              'done', 8, 'total', 8, 'unit', 'save_steps']);
          end;
          AdvanceStudioJob(ACatalogRoot, AJobId, 'completed', 'completed', 1, 1,
            LResults, '', '', '', 0, LWorkflow);
          { Durable server-side style auto-save: persists the learned style right upon
            job completion even if the operator closed their browser during a long run. }
          LAutoStyleName := Trim(LRequest.Get('auto_save_style_name', ''));
          if (LAutoStyleName <> '') and (LResults <> nil) and
             (LResults.Find('style_candidate') <> nil) then
          begin
            LStyleWrite := TJSONObject.Create(['format', 'pythian.studio.style.write.v1',
              'name', LAutoStyleName, 'job_id', AJobId]);
            try
              try
                LSavedStyle := SaveStudioStyle(ACatalogRoot, LStyleWrite);
                LSavedStyle.Free;
              except
                { Non-fatal: the completed job and its model remain retained in catalog }
              end;
            finally
              LStyleWrite.Free;
            end;
          end;
          Result := True;
        finally
          LWorkflow.Free;
          LResults.Free;
        end;
      except
        on E: EStudioJobTimeout do
        begin
          LResults := LWork.FailureResults;
          try
            AdvanceStudioJob(ACatalogRoot, AJobId, 'failed', 'runtime_budget', 0, 0,
              LResults, 'runtime_budget', E.Message);
          finally
            LResults.Free;
          end;
        end;
        on E: EStudioJobCancelled do
        begin
          LResults := LWork.FailureResults;
          try
            AdvanceStudioJob(ACatalogRoot, AJobId, 'cancelled', 'cancelled', 0, 0,
              LResults, 'cancelled', 'Cancelled; completed artifacts and partial diagnostics retained');
          finally
            LResults.Free;
          end;
        end;
        on E: Exception do
        begin
          WriteTextNew(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'failure.txt',
            E.ClassName + ': ' + E.Message + LineEnding + BackTraceStrFunc(ExceptAddr));
          LResults := LWork.FailureResults;
          try
            WriteStudioJSONNew(StudioJobDirectory(ACatalogRoot, AJobId) +
              PathDelim + 'attempt-result.json', LResults);
            if E is EAudio then
              LMessage := SanitizeStudioFailureText('EAudio', E.Message)
            else
              LMessage := SanitizeStudioFailureText(E.ClassName, E.Message);
            AdvanceStudioJob(ACatalogRoot, AJobId, 'failed', 'failed', 0, 0,
              LResults, 'worker_failure', LMessage);
          finally
            LResults.Free;
          end;
        end;
      end;
    finally
      LWork.Free;
    end;
  finally
    ReleaseStudioWorker(ACatalogRoot, LIsStream, ASlotIndex);
    LRequest.Free;
  end;
end;

end.
