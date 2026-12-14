(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.collab;

{$mode delphi}
{$H+}

interface

uses
  fpjson;

const
  StudioCollabConfigFormat = 'pythian.studio.collab.config.v1';
  StudioCollabReviewFormat = 'pythian.studio.collab.review.v1';
  DefaultStudioCollabTimeoutMinutes = 15.0;
  MinStudioCollabTimeoutMinutes = 0.01;     { 0.6s minimum for deterministic automated tests }
  MaxStudioCollabTimeoutMinutes = 10080.0;  { 7 days maximum }

{ Durable Multi-Collaborator Mode & Review Gate Engine:
  When Collaborator Mode is enabled (explicitly requested by the operator with
  an arbitrary timeout in minutes), output-producing Studio operations create
  a locked Collaboration Review Gate in <catalog>/studio/collab/reviews/.
  - Producer Agent receives a locked handle (or awaits release) without receiving
    the final unlocked output until the Collaborator pulls, reviews/comments, and
    closes the review — OR until the configured timeout expires and automatically
    releases the lock.
  - Collaborator Agent pulls pending reviews (excluding its own unless allowed),
    attaches structured part/bar/severity comments, and closes with verdict
    (approved | changes_requested | rejected), releasing the lock so Producer
    retrieves both the original output and the complete collaborator review. }

function ReadStudioCollabConfig(const ACatalogRoot: String): TJSONObject;
function SaveStudioCollabConfig(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function IsStudioCollabGated(const ACatalogRoot, AOperation: String): Boolean;
function SweepExpiredStudioCollabReviews(const ACatalogRoot: String): Integer;

function GetStudioCollabStatus(const ACatalogRoot: String): TJSONObject;

function CreateStudioCollabReview(const ACatalogRoot, AProducerAgentId,
  AOperation, ATitle: String; const AArtifactSummary, ALockedOutput: TJSONObject;
  const AOverrideTimeoutMinutes: Double = 0.0): TJSONObject;

function ListStudioCollabReviews(const ACatalogRoot: String;
  const AStateFilter: String = ''; const AProducerFilter: String = '';
  const AReviewerFilter: String = ''; const AOperationFilter: String = '';
  const ALimit: Integer = 50; const AOffset: Integer = 0): TJSONObject;

function GetStudioCollabReview(const ACatalogRoot, AReviewId: String;
  const ACallerAgentId: String = ''; const ACallerRole: String = 'producer'): TJSONObject;

function PullStudioCollabPending(const ACatalogRoot, AReviewerAgentId: String;
  const AClaim: Boolean = True; const AOperationFilter: String = '';
  const AReviewId: String = ''): TJSONObject;

function AddStudioCollabComment(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;

function CloseStudioCollabReview(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;

function ReleaseStudioCollabLock(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;

function WithdrawStudioCollabReview(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;

{ Read-only boundary shared with clients of older Studio servers. Never use
  this compatibility reader for submitted reviews or other JSON inputs. }
function ParseStoredReviewJSON(const ABytes: RawByteString): TJSONData;

implementation

uses
  Classes,
  SysUtils,
  StrUtils,
  DateUtils,
  Math,
  SyncObjs,
  pythian.audio,
  pythian.text,
  pythian.tools.json;

const
  CDefaultGatedOps: array[0..8] of String = (
    'learn_clip',
    'bulk_style',
    'generate',
    'reperform',
    'inpaint',
    'revert',
    'master',
    'multigraph',
    'batch'
  );

var
  GCollabLock: TCriticalSection = nil;
  GCollabSeq: Int64 = 0;

procedure Need(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
    raise EAudio.Create(AMsg);
end;

function NowUnixMs: Int64;
begin
  Result := DateTimeToUnix(LocalTimeToUniversal(Now), False) * 1000 +
    MilliSecondOf(Now);
end;

function SafeCollabId(const AId: String): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := (Length(AId) >= 3) and (Length(AId) <= 128);
  if not Result then Exit;
  for I := 1 to Length(AId) do
  begin
    C := AId[I];
    if not (((C >= 'a') and (C <= 'z')) or ((C >= 'A') and (C <= 'Z')) or
            ((C >= '0') and (C <= '9')) or (C = '-') or (C = '_')) then
      Exit(False);
  end;
end;

function CollabRootDir(const ACatalogRoot: String): String;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) +
    'studio' + PathDelim + 'collab';
end;

function CollabConfigPath(const ACatalogRoot: String): String;
begin
  Result := CollabRootDir(ACatalogRoot) + PathDelim + 'config.json';
end;

function CollabReviewsDir(const ACatalogRoot: String): String;
begin
  Result := CollabRootDir(ACatalogRoot) + PathDelim + 'reviews';
end;

function CollabReviewPath(const ACatalogRoot, AReviewId: String): String;
begin
  Need(SafeCollabId(AReviewId), 'Invalid collaboration review_id');
  Result := CollabReviewsDir(ACatalogRoot) + PathDelim + AReviewId + '.json';
end;

function ParseStoredReviewJSON(const ABytes: RawByteString): TJSONData;
const
  { Standalone Windows punctuation in old comments. A valid UTF-8 scalar
    may contain these bytes too, so consume it as one unit. }
  QuotesAndDashes: array[$91..$97] of Word =
    ($2018, $2019, $201C, $201D, $2022, $2013, $2014);
var
  LFixed, LMark: RawByteString;
  LPos, LStart, LWritten, LWidth: Integer;
  LByte: Byte;
begin
  try
    Exit(ParseNativeJSON(ABytes));
  except
    on E: ETextValidation do
    begin
      if Length(ABytes) > High(Integer) div 3 then raise;
      LStart := 1;
      LPos := 1;
      LWritten := 0;
      while LPos <= Length(ABytes) do
      begin
        LByte := Ord(ABytes[LPos]);
        case LByte of
          0..127:
            begin
              Inc(LPos);
              Continue;
            end;
          $85: LMark := ScalarText($2026);
          $91..$97: LMark := ScalarText(QuotesAndDashes[LByte]);
        else
          ReadTextScalar(ABytes, LPos, LWidth);
          Continue;
        end;
        if LWritten = 0 then SetLength(LFixed, Length(ABytes) * 3);
        if LPos > LStart then
          Move(ABytes[LStart], LFixed[LWritten + 1], LPos - LStart);
        Inc(LWritten, LPos - LStart);
        Move(LMark[1], LFixed[LWritten + 1], Length(LMark));
        Inc(LWritten, Length(LMark));
        Inc(LPos);
        LStart := LPos;
      end;
      if LWritten = 0 then raise;
      if LPos > LStart then
        Move(ABytes[LStart], LFixed[LWritten + 1], LPos - LStart);
      SetLength(LFixed, LWritten + LPos - LStart);
      Result := ParseNativeJSON(LFixed);
    end;
  end;
end;

procedure WriteJsonAtomic(const APath: String; const AObj: TJSONObject);
var
  LDir, LTmp: String;
  LText: RawByteString;
  LStream: TFileStream;
  LSeq: Int64;
begin
  LDir := ExtractFileDir(APath);
  if not DirectoryExists(LDir) then
    ForceDirectories(LDir);
  Inc(GCollabSeq);
  LSeq := GCollabSeq;
  LTmp := APath + '.tmp-' + IntToStr(GetProcessID) + '-' + IntToStr(LSeq);
  LText := WriteNativeJSON(AObj, 8 * 1024 * 1024);
  LStream := TFileStream.Create(LTmp, fmCreate or fmShareExclusive);
  try
    if Length(LText) > 0 then
      LStream.WriteBuffer(LText[1], Length(LText));
  finally
    LStream.Free;
  end;
  if FileExists(APath) then
    DeleteFile(APath);
  if not RenameFile(LTmp, APath) then
  begin
    DeleteFile(LTmp);
    raise EAudio.Create('Could not commit collaboration state file: ' + ExtractFileName(APath));
  end;
end;

function ReadJsonObjectOrNil(const APath: String): TJSONObject;
var
  LStream: TFileStream;
  LRaw: RawByteString;
  LData: TJSONData;
begin
  Result := nil;
  if not FileExists(APath) then Exit;
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    if (LStream.Size <= 0) or (LStream.Size > 16 * 1024 * 1024) then Exit;
    SetLength(LRaw, Integer(LStream.Size));
    LStream.ReadBuffer(LRaw[1], Length(LRaw));
    SetCodePage(LRaw, CP_UTF8, False);
  finally
    LStream.Free;
  end;
  LData := nil;
  try
    if ExtractFileName(APath) = 'config.json' then
      LData := ParseNativeJSON(LRaw)
    else
      LData := ParseStoredReviewJSON(LRaw);
    if (LData <> nil) and (LData.JSONType = jtObject) then
    begin
      Result := TJSONObject(LData);
      LData := nil;
    end;
  finally
    LData.Free;
  end;
end;

function BuildDefaultConfigObject: TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', StudioCollabConfigFormat);
  Result.Add('enabled', False);
  Result.Add('timeout_minutes', DefaultStudioCollabTimeoutMinutes);
  LArr := TJSONArray.Create;
  for I := Low(CDefaultGatedOps) to High(CDefaultGatedOps) do
    LArr.Add(CDefaultGatedOps[I]);
  Result.Add('gated_operations', LArr);
  Result.Add('min_reviews', 1);
  Result.Add('allow_self_review', False);
  Result.Add('updated_at_ms', Int64(0));
  Result.Add('updated_by', 'default');
end;

function ReadConfigLocked(const ACatalogRoot: String): TJSONObject;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  LObj := ReadJsonObjectOrNil(CollabConfigPath(ACatalogRoot));
  if LObj = nil then
    Exit(BuildDefaultConfigObject);
  if LObj.Find('format') = nil then LObj.Add('format', StudioCollabConfigFormat);
  if LObj.Find('enabled') = nil then LObj.Add('enabled', False);
  if LObj.Find('timeout_minutes') = nil then LObj.Add('timeout_minutes', DefaultStudioCollabTimeoutMinutes);
  if (LObj.Find('gated_operations') = nil) or (LObj.Find('gated_operations').JSONType <> jtArray) then
  begin
    if LObj.Find('gated_operations') <> nil then LObj.Delete('gated_operations');
    LArr := TJSONArray.Create;
    for I := Low(CDefaultGatedOps) to High(CDefaultGatedOps) do
      LArr.Add(CDefaultGatedOps[I]);
    LObj.Add('gated_operations', LArr);
  end;
  if LObj.Find('min_reviews') = nil then LObj.Add('min_reviews', 1);
  if LObj.Find('allow_self_review') = nil then LObj.Add('allow_self_review', False);
  if LObj.Find('updated_at_ms') = nil then LObj.Add('updated_at_ms', Int64(0));
  if LObj.Find('updated_by') = nil then LObj.Add('updated_by', '');
  Result := LObj;
end;

function SweepExpiredLocked(const ACatalogRoot: String): Integer;
var
  LDir: String;
  LRec: TSearchRec;
  LPath, LState: String;
  LObj: TJSONObject;
  LNow, LExp: Int64;
  LTMin: Double;
begin
  Result := 0;
  LDir := CollabReviewsDir(ACatalogRoot);
  if not DirectoryExists(LDir) then Exit;
  LNow := NowUnixMs;
  if FindFirst(LDir + PathDelim + '*.json', faAnyFile, LRec) = 0 then
  try
    repeat
      if (LRec.Attr and faDirectory) <> 0 then Continue;
      if Pos('.tmp-', LRec.Name) > 0 then Continue;
      LPath := LDir + PathDelim + LRec.Name;
      LObj := ReadJsonObjectOrNil(LPath);
      if LObj = nil then Continue;
      try
        LState := LObj.Get('state', '');
        if (LState = 'pending_review') or (LState = 'in_review') then
        begin
          LExp := LObj.Get('expires_at_ms', Int64(0));
          if (LExp > 0) and (LNow >= LExp) then
          begin
            LTMin := LObj.Get('timeout_minutes', DefaultStudioCollabTimeoutMinutes);
            LObj.Strings['state'] := 'timed_out';
            LObj.Booleans['lock_released'] := True;
            LObj.Strings['verdict'] := 'timed_out';
            LObj.Strings['closed_by'] := 'timeout_watchdog';
            LObj.Int64s['closed_at_ms'] := LNow;
            LObj.Strings['closing_summary'] :=
              'Collaborator timeout (' + FormatFloat('0.##', LTMin) +
              ' min) elapsed with no completed review; lock auto-released.';
            WriteJsonAtomic(LPath, LObj);
            Inc(Result);
          end;
        end;
      finally
        LObj.Free;
      end;
    until FindNext(LRec) <> 0;
  finally
    FindClose(LRec);
  end;
end;

function BuildPublicReviewView(const ARaw: TJSONObject; const AIncludeOutput: Boolean;
  const AIncludeArtifact: Boolean): TJSONObject;
var
  LNow, LExp, LRemMs: Int64;
  LState: String;
  LLockRel: Boolean;
  LRevObj: TJSONObject;
  LComments: TJSONArray;
begin
  LNow := NowUnixMs;
  LState := ARaw.Get('state', 'pending_review');
  LLockRel := ARaw.Get('lock_released', False);
  LExp := ARaw.Get('expires_at_ms', Int64(0));
  LRemMs := Max(Int64(0), LExp - LNow);
  if LLockRel then LRemMs := 0;

  Result := TJSONObject.Create;
  Result.Add('review_id', ARaw.Get('review_id', ''));
  Result.Add('state', LState);
  Result.Add('locked', not LLockRel);
  Result.Add('lock_released', LLockRel);
  Result.Add('timed_out', LState = 'timed_out');
  Result.Add('operation', ARaw.Get('operation', ''));
  Result.Add('title', ARaw.Get('title', ''));
  Result.Add('producer_agent_id', ARaw.Get('producer_agent_id', ''));
  Result.Add('claimed_by', ARaw.Get('claimed_by', ''));
  Result.Add('reviewer_agent_id', ARaw.Get('closed_by', ARaw.Get('claimed_by', '')));
  Result.Add('claimed_at_ms', ARaw.Get('claimed_at_ms', Int64(0)));
  Result.Add('created_at_ms', ARaw.Get('created_at_ms', Int64(0)));
  Result.Add('timeout_minutes', ARaw.Get('timeout_minutes', DefaultStudioCollabTimeoutMinutes));
  Result.Add('expires_at_ms', LExp);
  Result.Add('remaining_ms', LRemMs);
  Result.Add('remaining_sec', ToFloat64(Round((ToFloat64(LRemMs) / 1000.0) * 10.0)) / 10.0);

  if AIncludeArtifact and (ARaw.Find('artifact_summary') <> nil) and
     (ARaw.Find('artifact_summary').JSONType = jtObject) then
    Result.Add('artifact_summary', ARaw.Objects['artifact_summary'].Clone);

  if (ARaw.Find('comments') <> nil) and (ARaw.Find('comments').JSONType = jtArray) then
    LComments := TJSONArray(ARaw.Arrays['comments'].Clone)
  else
    LComments := TJSONArray.Create;
  Result.Add('comment_count', LComments.Count);

  if LLockRel then
  begin
    if AIncludeOutput and (ARaw.Find('locked_output') <> nil) and
       (ARaw.Find('locked_output').JSONType = jtObject) then
      Result.Add('output', ARaw.Objects['locked_output'].Clone);

    { [MCP-11] Canonical single-location review payload (no top-level duplication
      of verdict, closing_summary, suggested_actions, or comments). }
    LRevObj := TJSONObject.Create;
    LRevObj.Add('state', LState);
    LRevObj.Add('verdict', ARaw.Get('verdict', ''));
    LRevObj.Add('reviewed_by', ARaw.Get('closed_by', ARaw.Get('claimed_by', '')));
    LRevObj.Add('closed_at_ms', ARaw.Get('closed_at_ms', Int64(0)));
    LRevObj.Add('closing_summary', ARaw.Get('closing_summary', ''));
    if (ARaw.Find('suggested_actions') <> nil) and (ARaw.Find('suggested_actions').JSONType = jtArray) then
      LRevObj.Add('suggested_actions', ARaw.Arrays['suggested_actions'].Clone)
    else
      LRevObj.Add('suggested_actions', TJSONArray.Create);
    LRevObj.Add('comments', LComments);
    Result.Add('review', LRevObj);
  end
  else
  begin
    Result.Add('comments', LComments);
    if AIncludeOutput and (ARaw.Find('locked_output') <> nil) and
       (ARaw.Find('locked_output').JSONType = jtObject) then
      Result.Add('output_preview', ARaw.Objects['locked_output'].Clone);
  end;
end;

function ReadStudioCollabConfig(const ACatalogRoot: String): TJSONObject;
begin
  GCollabLock.Acquire;
  try
    Result := ReadConfigLocked(ACatalogRoot);
  finally
    GCollabLock.Release;
  end;
end;

function SaveStudioCollabConfig(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LCfg: TJSONObject;
  LOpsIn, LOpsOut: TJSONArray;
  I: Integer;
  LOp: String;
  LTimeout: Double;
  LEnabled: Boolean;
begin
  Need(ABody <> nil, 'Collaboration configuration payload is required');
  GCollabLock.Acquire;
  try
    LCfg := ReadConfigLocked(ACatalogRoot);
    try
      LEnabled := LCfg.Get('enabled', False);
      if ABody.Find('enabled') <> nil then
      begin
        Need(ABody.Find('enabled').JSONType = jtBoolean, 'enabled must be a boolean');
        LEnabled := ABody.Booleans['enabled'];
        LCfg.Booleans['enabled'] := LEnabled;
      end;

      if ABody.Find('timeout_minutes') <> nil then
      begin
        Need(ABody.Find('timeout_minutes').JSONType = jtNumber, 'timeout_minutes must be numeric');
        LTimeout := ABody.Floats['timeout_minutes'];
        Need((LTimeout >= MinStudioCollabTimeoutMinutes) and (LTimeout <= MaxStudioCollabTimeoutMinutes),
          'timeout_minutes must be between 0.01 and 10080 minutes');
        LCfg.Floats['timeout_minutes'] := LTimeout;
      end;

      if ABody.Find('gated_operations') <> nil then
      begin
        Need(ABody.Find('gated_operations').JSONType = jtArray, 'gated_operations must be an array');
        LOpsIn := ABody.Arrays['gated_operations'];
        LOpsOut := TJSONArray.Create;
        for I := 0 to LOpsIn.Count - 1 do
        begin
          if LOpsIn[I].JSONType = jtString then
          begin
            LOp := LowerCase(Trim(LOpsIn.Strings[I]));
            if LOp <> '' then LOpsOut.Add(LOp);
          end;
        end;
        if LCfg.Find('gated_operations') <> nil then LCfg.Delete('gated_operations');
        LCfg.Add('gated_operations', LOpsOut);
      end;

      if ABody.Find('min_reviews') <> nil then
      begin
        Need(ABody.Find('min_reviews').JSONType = jtNumber, 'min_reviews must be numeric');
        LCfg.Integers['min_reviews'] := Max(1, Min(5, ABody.Integers['min_reviews']));
      end;

      if ABody.Find('allow_self_review') <> nil then
      begin
        Need(ABody.Find('allow_self_review').JSONType = jtBoolean, 'allow_self_review must be boolean');
        LCfg.Booleans['allow_self_review'] := ABody.Booleans['allow_self_review'];
      end;

      LCfg.Int64s['updated_at_ms'] := NowUnixMs;
      LCfg.Strings['updated_by'] := Copy(Trim(ABody.Get('updated_by', 'operator')), 1, 64);

      WriteJsonAtomic(CollabConfigPath(ACatalogRoot), LCfg);
      Result := TJSONObject(LCfg.Clone);
    finally
      LCfg.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function IsStudioCollabGated(const ACatalogRoot, AOperation: String): Boolean;
var
  LCfg: TJSONObject;
  LOps: TJSONArray;
  LNorm: String;
  I: Integer;
begin
  Result := False;
  LNorm := LowerCase(Trim(AOperation));
  if LNorm = '' then Exit;
  GCollabLock.Acquire;
  try
    LCfg := ReadConfigLocked(ACatalogRoot);
    try
      if not LCfg.Get('enabled', False) then Exit(False);
      LOps := LCfg.Arrays['gated_operations'];
      for I := 0 to LOps.Count - 1 do
        if (LOps.Strings[I] = '*') or (LowerCase(LOps.Strings[I]) = LNorm) then
          Exit(True);
    finally
      LCfg.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function SweepExpiredStudioCollabReviews(const ACatalogRoot: String): Integer;
begin
  GCollabLock.Acquire;
  try
    Result := SweepExpiredLocked(ACatalogRoot);
  finally
    GCollabLock.Release;
  end;
end;

function GetStudioCollabStatus(const ACatalogRoot: String): TJSONObject;
var
  LCfg, LCounts, LObj: TJSONObject;
  LDir, LState: String;
  LRec: TSearchRec;
  LPend, LInRev, LClosed, LTimedOut, LForceRel, LWithdrawn, LTotal: Integer;
  LNextExpMs, LNow, LExp: Int64;
begin
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LCfg := ReadConfigLocked(ACatalogRoot);
    LPend := 0; LInRev := 0; LClosed := 0; LTimedOut := 0; LForceRel := 0; LWithdrawn := 0; LTotal := 0;
    LNextExpMs := 0;
    LNow := NowUnixMs;

    LDir := CollabReviewsDir(ACatalogRoot);
    if DirectoryExists(LDir) then
    begin
      if FindFirst(LDir + PathDelim + '*.json', faAnyFile, LRec) = 0 then
      try
        repeat
          if (LRec.Attr and faDirectory) <> 0 then Continue;
          if Pos('.tmp-', LRec.Name) > 0 then Continue;
          LObj := ReadJsonObjectOrNil(LDir + PathDelim + LRec.Name);
          if LObj = nil then Continue;
          try
            Inc(LTotal);
            LState := LObj.Get('state', '');
            if LState = 'pending_review' then Inc(LPend)
            else if LState = 'in_review' then Inc(LInRev)
            else if LState = 'closed' then Inc(LClosed)
            else if LState = 'timed_out' then Inc(LTimedOut)
            else if LState = 'force_released' then Inc(LForceRel)
            else if LState = 'withdrawn' then Inc(LWithdrawn);
            if (LState = 'pending_review') or (LState = 'in_review') then
            begin
              LExp := LObj.Get('expires_at_ms', Int64(0));
              if (LExp > LNow) and ((LNextExpMs = 0) or (LExp < LNextExpMs)) then
                LNextExpMs := LExp;
            end;
          finally
            LObj.Free;
          end;
        until FindNext(LRec) <> 0;
      finally
        FindClose(LRec);
      end;
    end;

    LCounts := TJSONObject.Create;
    LCounts.Add('pending_review', LPend);
    LCounts.Add('in_review', LInRev);
    LCounts.Add('active_locks', LPend + LInRev);
    LCounts.Add('closed', LClosed);
    LCounts.Add('timed_out', LTimedOut);
    LCounts.Add('force_released', LForceRel);
    LCounts.Add('withdrawn', LWithdrawn);
    LCounts.Add('total', LTotal);

    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.studio.collab.status.v1');
    Result.Add('enabled', LCfg.Get('enabled', False));
    Result.Add('timeout_minutes', LCfg.Get('timeout_minutes', DefaultStudioCollabTimeoutMinutes));
    Result.Add('allow_self_review', LCfg.Get('allow_self_review', False));
    Result.Add('pending_review_count', LPend);
    Result.Add('in_review_count', LInRev);
    Result.Add('config', LCfg);
    Result.Add('counts', LCounts);
    if LNextExpMs > LNow then
      Result.Add('next_expiry_sec', ToFloat64(Round((ToFloat64(LNextExpMs - LNow) / 1000.0) * 10.0)) / 10.0)
    else
      Result.Add('next_expiry_sec', ToFloat64(0.0));
  finally
    GCollabLock.Release;
  end;
end;

function CreateStudioCollabReview(const ACatalogRoot, AProducerAgentId,
  AOperation, ATitle: String; const AArtifactSummary, ALockedOutput: TJSONObject;
  const AOverrideTimeoutMinutes: Double): TJSONObject;
var
  LCfg, LRec: TJSONObject;
  LNow, LExp: Int64;
  LTMin: Double;
  LId, LProd: String;
begin
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LCfg := ReadConfigLocked(ACatalogRoot);
    try
      LTMin := LCfg.Get('timeout_minutes', DefaultStudioCollabTimeoutMinutes);
    finally
      LCfg.Free;
    end;
    if AOverrideTimeoutMinutes >= MinStudioCollabTimeoutMinutes then
      LTMin := Min(MaxStudioCollabTimeoutMinutes, AOverrideTimeoutMinutes);

    LNow := NowUnixMs;
    LExp := LNow + Round(LTMin * 60000.0);
    Inc(GCollabSeq);
    LId := 'collab-' + IntToStr(LNow) + '-' + IntToStr((GCollabSeq * 997 + Random(9000)) mod 999999);
    LProd := Copy(Trim(AProducerAgentId), 1, 64);
    if LProd = '' then LProd := 'producer-agent';

    LRec := TJSONObject.Create;
    try
      LRec.Add('format', StudioCollabReviewFormat);
      LRec.Add('review_id', LId);
      LRec.Add('state', 'pending_review');
      LRec.Add('lock_released', False);
      LRec.Add('operation', LowerCase(Trim(AOperation)));
      LRec.Add('title', Copy(Trim(ATitle), 1, 160));
      LRec.Add('producer_agent_id', LProd);
      LRec.Add('claimed_by', '');
      LRec.Add('claimed_at_ms', Int64(0));
      LRec.Add('created_at_ms', LNow);
      LRec.Add('timeout_minutes', LTMin);
      LRec.Add('expires_at_ms', LExp);
      if AArtifactSummary <> nil then
        LRec.Add('artifact_summary', AArtifactSummary.Clone)
      else
        LRec.Add('artifact_summary', TJSONObject.Create);
      if ALockedOutput <> nil then
        LRec.Add('locked_output', ALockedOutput.Clone)
      else
        LRec.Add('locked_output', TJSONObject.Create);
      LRec.Add('comments', TJSONArray.Create);
      LRec.Add('verdict', '');
      LRec.Add('closing_summary', '');
      LRec.Add('suggested_actions', TJSONArray.Create);
      LRec.Add('closed_by', '');
      LRec.Add('closed_at_ms', Int64(0));

      WriteJsonAtomic(CollabReviewPath(ACatalogRoot, LId), LRec);
      { Return locked handle to Producer (without releasing locked_output!) }
      Result := BuildPublicReviewView(LRec, False, True);
      Result.Add('status', 'awaiting_collaborator_review');
      Result.Add('next_action',
        'Output is locked awaiting collaborator review. Call collab_await_release(review_id="' +
        LId + '") to wait for review closure or automatic timeout release.');
    finally
      LRec.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function ListStudioCollabReviews(const ACatalogRoot, AStateFilter, AProducerFilter,
  AReviewerFilter, AOperationFilter: String; const ALimit, AOffset: Integer): TJSONObject;
type
  TReviewEntry = record
    CreatedMs: Int64;
    Obj: TJSONObject;
  end;
var
  LDir, LSF, LPF, LRF, LOF: String;
  LRec: TSearchRec;
  LItems: array of TReviewEntry;
  LCount, I, J, LStart, LEnd, LLim: Integer;
  LTmp: TReviewEntry;
  LObj, LView: TJSONObject;
  LArr: TJSONArray;
begin
  LSF := LowerCase(Trim(AStateFilter));
  LPF := LowerCase(Trim(AProducerFilter));
  LRF := LowerCase(Trim(AReviewerFilter));
  LOF := LowerCase(Trim(AOperationFilter));
  LLim := Max(1, Min(200, ALimit));
  LItems := nil;
  LCount := 0;

  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LDir := CollabReviewsDir(ACatalogRoot);
    if DirectoryExists(LDir) then
    begin
      if FindFirst(LDir + PathDelim + '*.json', faAnyFile, LRec) = 0 then
      try
        repeat
          if (LRec.Attr and faDirectory) <> 0 then Continue;
          if Pos('.tmp-', LRec.Name) > 0 then Continue;
          LObj := ReadJsonObjectOrNil(LDir + PathDelim + LRec.Name);
          if LObj = nil then Continue;
          if (LSF <> '') and (LSF <> 'all') then
          begin
            if LSF = 'active' then
            begin
              if (LObj.Get('state', '') <> 'pending_review') and (LObj.Get('state', '') <> 'in_review') then
              begin
                LObj.Free;
                Continue;
              end;
            end
            else if LowerCase(LObj.Get('state', '')) <> LSF then
            begin
              LObj.Free;
              Continue;
            end;
          end;
          if (LPF <> '') and (LowerCase(LObj.Get('producer_agent_id', '')) <> LPF) then
          begin
            LObj.Free;
            Continue;
          end;
          if (LRF <> '') and (LowerCase(LObj.Get('claimed_by', '')) <> LRF) and
             (LowerCase(LObj.Get('closed_by', '')) <> LRF) then
          begin
            LObj.Free;
            Continue;
          end;
          if (LOF <> '') and (LowerCase(LObj.Get('operation', '')) <> LOF) then
          begin
            LObj.Free;
            Continue;
          end;
          SetLength(LItems, LCount + 1);
          LItems[LCount].CreatedMs := LObj.Get('created_at_ms', Int64(0));
          LItems[LCount].Obj := LObj;
          Inc(LCount);
        until FindNext(LRec) <> 0;
      finally
        FindClose(LRec);
      end;
    end;
  finally
    GCollabLock.Release;
  end;

  try
    { Newest first }
    for I := 0 to LCount - 2 do
      for J := I + 1 to LCount - 1 do
        if LItems[J].CreatedMs > LItems[I].CreatedMs then
        begin
          LTmp := LItems[I];
          LItems[I] := LItems[J];
          LItems[J] := LTmp;
        end;

    LArr := TJSONArray.Create;
    LStart := Max(0, AOffset);
    LEnd := Min(LCount - 1, LStart + LLim - 1);
    for I := LStart to LEnd do
    begin
      { Listing includes artifact_summary, and includes output only if lock_released }
      LView := BuildPublicReviewView(LItems[I].Obj, LItems[I].Obj.Get('lock_released', False), True);
      LArr.Add(LView);
    end;

    Result := TJSONObject.Create;
    Result.Add('format', 'pythian.studio.collab.list.v1');
    Result.Add('total', LCount);
    Result.Add('offset', LStart);
    Result.Add('limit', LLim);
    Result.Add('reviews', LArr);
  finally
    for I := 0 to LCount - 1 do
      LItems[I].Obj.Free;
  end;
end;

function GetStudioCollabReview(const ACatalogRoot, AReviewId,
  ACallerAgentId, ACallerRole: String): TJSONObject;
var
  LPath, LRole: String;
  LObj: TJSONObject;
  LAllowOutput: Boolean;
begin
  LPath := CollabReviewPath(ACatalogRoot, AReviewId);
  LRole := LowerCase(Trim(ACallerRole));
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LObj := ReadJsonObjectOrNil(LPath);
    Need(LObj <> nil, 'Collaboration review not found: ' + AReviewId);
    try
      { Producer only gets output once lock_released = True!
        Collaborator / Operator reviewing the item can inspect artifact_summary + preview. }
      LAllowOutput := LObj.Get('lock_released', False) or
        (LRole = 'operator') or
        ((LRole = 'collaborator') and (Trim(ACallerAgentId) <> '') and
         (LowerCase(Trim(ACallerAgentId)) <> LowerCase(LObj.Get('producer_agent_id', ''))));
      Result := BuildPublicReviewView(LObj, LAllowOutput, True);
    finally
      LObj.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function PullStudioCollabPending(const ACatalogRoot, AReviewerAgentId: String;
  const AClaim: Boolean; const AOperationFilter, AReviewId: String): TJSONObject;
var
  LDir, LRevAgent, LOpFilt, LBestPath, LPath: String;
  LRec: TSearchRec;
  LObj, LBestObj, LCfg: TJSONObject;
  LAllowSelf: Boolean;
  LBestCreated, LCrt: Int64;
begin
  LRevAgent := Copy(Trim(AReviewerAgentId), 1, 64);
  if LRevAgent = '' then LRevAgent := 'collaborator-agent';
  LOpFilt := LowerCase(Trim(AOperationFilter));
  LBestObj := nil;
  LBestPath := '';
  LBestCreated := High(Int64);

  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LCfg := ReadConfigLocked(ACatalogRoot);
    try
      LAllowSelf := LCfg.Get('allow_self_review', False) or (LowerCase(LRevAgent) = 'operator');
    finally
      LCfg.Free;
    end;

    if Trim(AReviewId) <> '' then
    begin
      LPath := CollabReviewPath(ACatalogRoot, Trim(AReviewId));
      LObj := ReadJsonObjectOrNil(LPath);
      Need(LObj <> nil, 'Collaboration review not found: ' + AReviewId);
      if (LObj.Get('state', '') <> 'pending_review') and
         not ((LObj.Get('state', '') = 'in_review') and
              (LowerCase(LObj.Get('claimed_by', '')) = LowerCase(LRevAgent))) then
      begin
        LOpFilt := LObj.Get('state', '');
        LObj.Free;
        raise EAudio.Create('Review is not available for pulling (state=' + LOpFilt + ')');
      end;
      if (not LAllowSelf) and (LowerCase(LObj.Get('producer_agent_id', '')) = LowerCase(LRevAgent)) then
      begin
        LObj.Free;
        raise EAudio.Create('Self-review is disabled; a different collaborator agent must pull this review.');
      end;
      LBestObj := LObj;
      LBestPath := LPath;
    end
    else
    begin
      LDir := CollabReviewsDir(ACatalogRoot);
      if DirectoryExists(LDir) then
      begin
        if FindFirst(LDir + PathDelim + '*.json', faAnyFile, LRec) = 0 then
        try
          repeat
            if (LRec.Attr and faDirectory) <> 0 then Continue;
            if Pos('.tmp-', LRec.Name) > 0 then Continue;
            LPath := LDir + PathDelim + LRec.Name;
            LObj := ReadJsonObjectOrNil(LPath);
            if LObj = nil then Continue;
            if LObj.Get('state', '') <> 'pending_review' then
            begin
              LObj.Free;
              Continue;
            end;
            if (LOpFilt <> '') and (LowerCase(LObj.Get('operation', '')) <> LOpFilt) then
            begin
              LObj.Free;
              Continue;
            end;
            if (not LAllowSelf) and (LowerCase(LObj.Get('producer_agent_id', '')) = LowerCase(LRevAgent)) then
            begin
              LObj.Free;
              Continue;
            end;
            LCrt := LObj.Get('created_at_ms', Int64(0));
            if LCrt < LBestCreated then
            begin
              LBestObj.Free;
              LBestObj := LObj;
              LBestPath := LPath;
              LBestCreated := LCrt;
            end
            else
              LObj.Free;
          until FindNext(LRec) <> 0;
        finally
          FindClose(LRec);
        end;
      end;
    end;

    if LBestObj = nil then
    begin
      Result := TJSONObject.Create;
      Result.Add('found', False);
      Result.Add('message', 'No pending collaboration reviews available for ' + LRevAgent);
      Exit;
    end;

    try
      if AClaim and (LBestObj.Get('state', '') = 'pending_review') then
      begin
        LBestObj.Strings['state'] := 'in_review';
        LBestObj.Strings['claimed_by'] := LRevAgent;
        LBestObj.Int64s['claimed_at_ms'] := NowUnixMs;
        WriteJsonAtomic(LBestPath, LBestObj);
      end;
      Result := BuildPublicReviewView(LBestObj, True, True);
      Result.Add('found', True);
      Result.Add('instructions',
        'Inspect artifact_summary (use studio_job_xray, studio_audio_metrics, studio_inpaint_history), ' +
        'post comments with collab_comment, then unlock for the producer with collab_close_review.');
    finally
      LBestObj.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function AddStudioCollabComment(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;
var
  LPath, LAuthor, LRole, LText, LSev, LPart, LState, LCid: String;
  LObj, LComment: TJSONObject;
  LNow: Int64;
begin
  Need(ABody <> nil, 'Comment payload is required');
  LText := Trim(ABody.Get('body', ''));
  Need(LText <> '', 'Comment body cannot be empty');
  LAuthor := Copy(Trim(ABody.Get('author_agent_id', ABody.Get('agent_id', 'collaborator-agent'))), 1, 64);
  if LAuthor = '' then LAuthor := 'collaborator-agent';
  LRole := LowerCase(Trim(ABody.Get('role', 'collaborator')));
  if LRole = '' then LRole := 'collaborator';
  LSev := LowerCase(Trim(ABody.Get('severity', 'suggestion')));
  if (LSev <> 'info') and (LSev <> 'suggestion') and (LSev <> 'issue') and (LSev <> 'blocker') then
    LSev := 'suggestion';
  LPart := LowerCase(Trim(ABody.Get('part', '')));

  LPath := CollabReviewPath(ACatalogRoot, AReviewId);
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LObj := ReadJsonObjectOrNil(LPath);
    Need(LObj <> nil, 'Collaboration review not found: ' + AReviewId);
    try
      LState := LObj.Get('state', '');
      Need((LState = 'pending_review') or (LState = 'in_review') or (LRole = 'operator'),
        'Cannot comment on finalized review (state=' + LState + ')');
      LNow := NowUnixMs;
      Inc(GCollabSeq);
      LCid := 'cmt-' + IntToStr(LNow) + '-' + IntToStr(GCollabSeq);
      LComment := TJSONObject.Create;
      LComment.Add('comment_id', LCid);
      LComment.Add('author_agent_id', LAuthor);
      LComment.Add('role', LRole);
      LComment.Add('created_at_ms', LNow);
      LComment.Add('severity', LSev);
      if LPart <> '' then LComment.Add('part', LPart);
      if (ABody.Find('bar_start') <> nil) and (ABody.Find('bar_start').JSONType = jtNumber) then
        LComment.Add('bar_start', ABody.Integers['bar_start']);
      if (ABody.Find('bar_end') <> nil) and (ABody.Find('bar_end').JSONType = jtNumber) then
        LComment.Add('bar_end', ABody.Integers['bar_end']);
      LComment.Add('body', Copy(LText, 1, 4000));
      if (ABody.Find('suggested_changes') <> nil) and
         ((ABody.Find('suggested_changes').JSONType = jtObject) or
          (ABody.Find('suggested_changes').JSONType = jtArray)) then
        LComment.Add('suggested_changes', ABody.Find('suggested_changes').Clone);

      LObj.Arrays['comments'].Add(LComment);
      if (LState = 'pending_review') and (LowerCase(LAuthor) <> LowerCase(LObj.Get('producer_agent_id', ''))) then
      begin
        LObj.Strings['state'] := 'in_review';
        LObj.Strings['claimed_by'] := LAuthor;
        LObj.Int64s['claimed_at_ms'] := LNow;
      end;
      WriteJsonAtomic(LPath, LObj);

      Result := TJSONObject.Create;
      Result.Add('review_id', AReviewId);
      Result.Add('comment_id', LCid);
      Result.Add('comment_count', LObj.Arrays['comments'].Count);
      Result.Add('state', LObj.Get('state', ''));
    finally
      LObj.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function CloseStudioCollabReview(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;
var
  LPath, LAgent, LRole, LVerdict, LSummary, LState: String;
  LObj, LCfg: TJSONObject;
  LAllowSelf: Boolean;
  LNow: Int64;
begin
  Need(ABody <> nil, 'Close review payload is required');
  LAgent := Copy(Trim(ABody.Get('agent_id', ABody.Get('reviewer_agent_id', 'collaborator-agent'))), 1, 64);
  if LAgent = '' then LAgent := 'collaborator-agent';
  LRole := LowerCase(Trim(ABody.Get('role', 'collaborator')));
  LVerdict := LowerCase(Trim(ABody.Get('verdict', 'approved')));
  Need((LVerdict = 'approved') or (LVerdict = 'changes_requested') or (LVerdict = 'rejected'),
    'verdict must be approved, changes_requested, or rejected');
  LSummary := Copy(Trim(ABody.Get('summary', ABody.Get('closing_summary', ''))), 1, 4000);

  LPath := CollabReviewPath(ACatalogRoot, AReviewId);
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LCfg := ReadConfigLocked(ACatalogRoot);
    try
      LAllowSelf := LCfg.Get('allow_self_review', False) or (LRole = 'operator') or (LowerCase(LAgent) = 'operator');
    finally
      LCfg.Free;
    end;

    LObj := ReadJsonObjectOrNil(LPath);
    Need(LObj <> nil, 'Collaboration review not found: ' + AReviewId);
    try
      LState := LObj.Get('state', '');
      Need((LState = 'pending_review') or (LState = 'in_review'),
        'Collaboration review is already finalized (state=' + LState + ')');
      Need(LAllowSelf or (LowerCase(LAgent) <> LowerCase(LObj.Get('producer_agent_id', ''))),
        'Producer agent cannot self-close its own collaboration review; wait for collaborator or timeout.');

      LNow := NowUnixMs;
      LObj.Strings['state'] := 'closed';
      LObj.Booleans['lock_released'] := True;
      LObj.Strings['verdict'] := LVerdict;
      LObj.Strings['closing_summary'] := LSummary;
      LObj.Strings['closed_by'] := LAgent;
      LObj.Int64s['closed_at_ms'] := LNow;
      if LObj.Get('claimed_by', '') = '' then
      begin
        LObj.Strings['claimed_by'] := LAgent;
        LObj.Int64s['claimed_at_ms'] := LNow;
      end;
      if (ABody.Find('suggested_actions') <> nil) and
         (ABody.Find('suggested_actions').JSONType = jtArray) then
      begin
        if LObj.Find('suggested_actions') <> nil then LObj.Delete('suggested_actions');
        LObj.Add('suggested_actions', ABody.Arrays['suggested_actions'].Clone);
      end;

      WriteJsonAtomic(LPath, LObj);
      Result := BuildPublicReviewView(LObj, True, True);
    finally
      LObj.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function ReleaseStudioCollabLock(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;
var
  LPath, LAction, LAgent, LRole, LReason, LState, LProdOwner: String;
  LObj: TJSONObject;
  LNow: Int64;
begin
  Need(ABody <> nil, 'Release lock payload is required');
  LAction := LowerCase(Trim(ABody.Get('action', 'force_release')));
  Need((LAction = 'unclaim') or (LAction = 'force_release') or (LAction = 'withdraw'),
    'action must be unclaim, force_release, or withdraw');
  LAgent := Copy(Trim(ABody.Get('agent_id', ABody.Get('producer_agent_id', 'operator'))), 1, 64);
  if LAgent = '' then LAgent := 'operator';
  LRole := LowerCase(Trim(ABody.Get('role', IfThen(LAction = 'withdraw', 'producer', 'operator'))));
  LReason := Copy(Trim(ABody.Get('reason', '')), 1, 500);

  LPath := CollabReviewPath(ACatalogRoot, AReviewId);
  GCollabLock.Acquire;
  try
    SweepExpiredLocked(ACatalogRoot);
    LObj := ReadJsonObjectOrNil(LPath);
    Need(LObj <> nil, 'Collaboration review not found: ' + AReviewId);
    try
      LState := LObj.Get('state', '');
      if LAction = 'unclaim' then
      begin
        Need(LState = 'in_review', 'Can only unclaim an in_review collaboration item');
        LObj.Strings['state'] := 'pending_review';
        LObj.Strings['claimed_by'] := '';
        LObj.Int64s['claimed_at_ms'] := 0;
        WriteJsonAtomic(LPath, LObj);
        Result := BuildPublicReviewView(LObj, False, True);
      end
      else if LAction = 'withdraw' then
      begin
        Need((LState = 'pending_review') or (LState = 'in_review'),
          'Collaboration review is already finalized (state=' + LState + ')');
        LProdOwner := LObj.Get('producer_agent_id', '');
        Need((LRole = 'operator') or (LowerCase(LAgent) = 'operator') or
          (LowerCase(LAgent) = LowerCase(LProdOwner)),
          'Only the submitting Producer (' + LProdOwner + ') or an operator can withdraw this review.');
        LNow := NowUnixMs;
        LObj.Strings['state'] := 'withdrawn';
        LObj.Booleans['lock_released'] := True;
        LObj.Strings['verdict'] := 'withdrawn';
        LObj.Strings['closed_by'] := LAgent;
        LObj.Int64s['closed_at_ms'] := LNow;
        LObj.Strings['closing_summary'] := IfThen(LReason <> '', LReason,
          'Review withdrawn by Producer ' + LAgent + '.');
        WriteJsonAtomic(LPath, LObj);
        Result := BuildPublicReviewView(LObj, True, True);
      end
      else
      begin
        Need((LState = 'pending_review') or (LState = 'in_review'),
          'Collaboration lock is already released (state=' + LState + ')');
        LNow := NowUnixMs;
        LObj.Strings['state'] := 'force_released';
        LObj.Booleans['lock_released'] := True;
        LObj.Strings['verdict'] := 'force_released';
        LObj.Strings['closed_by'] := LAgent;
        LObj.Int64s['closed_at_ms'] := LNow;
        LObj.Strings['closing_summary'] := IfThen(LReason <> '', LReason,
          'Lock manually force-released by ' + LAgent + '.');
        WriteJsonAtomic(LPath, LObj);
        Result := BuildPublicReviewView(LObj, True, True);
      end;
    finally
      LObj.Free;
    end;
  finally
    GCollabLock.Release;
  end;
end;

function WithdrawStudioCollabReview(const ACatalogRoot, AReviewId: String;
  const ABody: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.Add('action', 'withdraw');
    if ABody <> nil then
    begin
      if ABody.Get('agent_id', '') <> '' then
        LReq.Add('agent_id', ABody.Get('agent_id', ''))
      else if ABody.Get('producer_agent_id', '') <> '' then
        LReq.Add('agent_id', ABody.Get('producer_agent_id', ''));
      if ABody.Get('role', '') <> '' then
        LReq.Add('role', ABody.Get('role', ''));
      if ABody.Get('reason', '') <> '' then
        LReq.Add('reason', ABody.Get('reason', ''));
    end;
    Result := ReleaseStudioCollabLock(ACatalogRoot, AReviewId, LReq);
  finally
    LReq.Free;
  end;
end;

initialization
  GCollabLock := TCriticalSection.Create;

finalization
  FreeAndNil(GCollabLock);

end.
