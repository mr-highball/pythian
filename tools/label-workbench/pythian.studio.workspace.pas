(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.workspace;

{$mode delphi}
{$H+}

interface

uses
  JS,
  Math,
  SysUtils,
  pythian.audio,
  pythian.hash,
  pythian.studio.audition;

{ Browser-tab recovery stores coordinates, never audio, credentials or
  server commands. Treat restored data as untrusted until it is bound
  to the current library snapshot or a freshly verified saved take. }

function PendingSubmission(const AWrite: TJSObject): TJSObject;
function SubmittedHere(const ATicket, ARow, AJob: TJSObject): Boolean;
function CompleteJobList(const AData: TJSObject): Boolean;
function SameTake(const AJob, ACue: TJSObject): Boolean;
function SameSource(const AEntry, ASaved: TJSObject): Boolean;
function ValidSlice(const AEntry, ASaved: TJSObject): Boolean;
function CapturePosition(const ACue: TJSObject; const ASeconds, AStart, AEnd: Double): TJSObject;
function ResumeSeconds(const ACue: TJSObject): Double;
function ValidWfcDraft(const AJobId, APlanSha: String; const ADraft: TJSObject): Boolean;
function ValidWfcDraftTombstone(const AJobId, APlanSha: String; const ADraft: TJSObject): Boolean;

implementation

function CompleteJobList(const AData: TJSObject): Boolean;
var
  Jobs: TJSArray;
  Row: TJSObject;
  I: Integer;
begin
  Result := False;
  if (AData = nil) or (AData['format'] <> 'pythian.studio.jobs.v1') or
     not isNumber(AData['count']) or not isArray(AData['jobs']) then Exit;
  Jobs := TJSArray(AData['jobs']);
  if AData['count'] <> Jobs.length then Exit;
  for I := 0 to Jobs.length - 1 do
  begin
    Row := TJSObject(Jobs[I]);
    if (Row = nil) or not isString(Row['job_id']) or (Row['job_id'] = '') or
       not isString(Row['status']) or (Row['status'] = '') or
       not isString(Row['request_sha256']) or (Row['request_sha256'] = '') then Exit;
  end;
  Result := True;
end;

function WholeFrame(const Value: JSValue; const Limit: Double): Boolean;
begin
  Result := isNumber(Value) and (Double(Value) >= 0) and (Double(Value) <= Limit) and
    (Trunc(Double(Value)) = Double(Value));
end;

{ This tab can lose the reply to a successful post. Retain the submitted
  field names and a digest, never a body that could be replayed. Compare
  like-for-like in the browser, leaving the server digest authoritative
  for the complete, frozen request with its added snapshot and settings. }
function SubmissionDigest(const AWrite: TJSObject; const AFields: TJSArray): String;
var
  Fields: TJSArray;
  K, Encoded: String;
  Bytes: TAudioBytes;
  I, N: Integer;
begin
  Result := '';
  if (AWrite = nil) or (AFields = nil) or (AFields.length = 0) or (AFields.length > 128) then Exit;
  Fields := TJSArray.new;
  for I := 0 to AFields.length - 1 do
  begin
    if not isString(AFields[I]) then Exit;
    K := String(AFields[I]);
    if not AWrite.hasOwnProperty(K) then Exit;
    Fields.push(K);
    Fields.push(AWrite[K]);
  end;
  Encoded := TJSJSON.stringify(Fields);
  SetLength(Bytes, Length(Encoded) * 2);
  for I := 1 to Length(Encoded) do
  begin
    N := Ord(Encoded[I]);
    Bytes[2*I-2] := N and $ff;
    Bytes[2*I-1] := N shr 8;
  end;
  Result := Sha256Bytes(Bytes);
end;

function PendingSubmission(const AWrite: TJSObject): TJSObject;
var
  Fields: TJSArray;
  Key, Digest: String;
begin
  Result := nil;
  if (AWrite = nil) or (AWrite['format'] <> 'pythian.studio.job.write.v1') or
     not isString(AWrite['kind']) or (Pos('instrumental_', String(AWrite['kind'])) <> 1) or
     not isString(AWrite['job_id']) or (String(AWrite['job_id']) = '') then Exit;
  Fields := TJSArray.new;
  for Key in TJSObject.keys(AWrite) do Fields.push(Key);
  Digest := SubmissionDigest(AWrite, Fields);
  if Digest = '' then Exit;
  Result := TJSObject.new;
  Result['job_id'] := AWrite['job_id'];
  Result['fields'] := Fields;
  Result['digest'] := Digest;
end;

function SubmittedHere(const ATicket, ARow, AJob: TJSObject): Boolean;
var
  Request: TJSObject;
begin
  Result := False;
  if (ATicket = nil) or (ARow = nil) or (AJob = nil) or
     not isString(ATicket['job_id']) or (ARow['job_id'] <> ATicket['job_id']) or
     (AJob['job_id'] <> ATicket['job_id']) or not isString(ARow['request_sha256']) or
     not IsAuditionHash(String(ARow['request_sha256'])) or
     (AJob['request_sha256'] <> ARow['request_sha256']) or not isObject(AJob['request']) or
     not isArray(ATicket['fields']) or not isString(ATicket['digest']) or
     not IsAuditionHash(String(ATicket['digest'])) then Exit;
  Request := TJSObject(AJob['request']);
  Result := (Request <> nil) and (Request['job_id'] = ATicket['job_id']) and
    (Request['kind'] = ARow['kind']) and
    (SubmissionDigest(Request, TJSArray(ATicket['fields'])) = String(ATicket['digest']));
end;

function SameTake(const AJob, ACue: TJSObject): Boolean;
begin
  Result := (AJob <> nil) and (ACue <> nil) and (AJob['status'] = 'completed') and
    isString(AJob['job_id']) and (AJob['job_id'] = ACue['job_id']) and
    isString(AJob['request_sha256']) and IsAuditionHash(String(AJob['request_sha256'])) and
    (AJob['request_sha256'] = ACue['request_sha256']);
end;

function SameSource(const AEntry, ASaved: TJSObject): Boolean;
begin
  Result := (AEntry <> nil) and (ASaved <> nil) and isString(AEntry['entry_id']) and
    (AEntry['entry_id'] = ASaved['entry_id']) and isString(AEntry['entry_snapshot_sha256']) and
    IsAuditionHash(String(AEntry['entry_snapshot_sha256'])) and
    (AEntry['entry_snapshot_sha256'] = ASaved['entry_snapshot_sha256']) and
    (AEntry['sample_rate'] = ASaved['sample_rate']) and (AEntry['frame_count'] = ASaved['frame_count']);
end;

function ValidSlice(const AEntry, ASaved: TJSObject): Boolean;
var
  Limit, Previous: Double;
  Markers: TJSArray;
  I: Integer;
begin
  Result := False;
  if not SameSource(AEntry, ASaved) then Exit;
  Limit := Double(AEntry['frame_count']);
  if not WholeFrame(ASaved['start'], Limit) or not WholeFrame(ASaved['end'], Limit) or
     (Double(ASaved['end']) <= Double(ASaved['start'])) or
     not WholeFrame(ASaved['left'], Limit) or not WholeFrame(ASaved['right'], Limit) or
     (Double(ASaved['right']) <= Double(ASaved['left'])) or
     not WholeFrame(ASaved['cursor'], Limit) or not isArray(ASaved['markers']) then Exit;
  Markers := TJSArray(ASaved['markers']);
  Previous := -1;
  for I := 0 to Markers.length - 1 do
  begin
    if not WholeFrame(Markers[I], Limit) or (Double(Markers[I]) <= Previous) then Exit;
    Previous := Double(Markers[I]);
  end;
  Result := True;
end;

function CapturePosition(const ACue: TJSObject; const ASeconds, AStart, AEnd: Double): TJSObject;
var
  Rate, Limit, First, Stop, Cursor: Double;
begin
  Result := nil;
  if ACue = nil then Exit;
  Rate := Double(ACue['sample_rate']);
  Limit := Double(ACue['frame_count']);
  if (Rate <= 0) or (Limit <= 0) or IsNaN(ASeconds) then Exit;
  First := 0;
  Stop := Limit;
  if (AStart >= 0) and (AEnd > AStart) then
  begin
    First := Round(AStart * Rate);
    Stop := Round(AEnd * Rate);
    if (First >= Stop) or (Stop > Limit) then Exit;
  end;
  Cursor := Round(ASeconds * Rate);
  if (Cursor < First) or (Cursor >= Stop) then Cursor := First;
  Result := TJSObject(TJSJSON.parse(TJSJSON.stringify(ACue)));
  Result['start_frame'] := First;
  Result['end_frame'] := Stop;
  Result['question'] := 'Resume listening';
  Result['resume_frame'] := Cursor;
end;

function ResumeSeconds(const ACue: TJSObject): Double;
begin
  Result := -1;
  if (ACue = nil) or not WholeFrame(ACue['resume_frame'], Double(ACue['frame_count'])) or
     (Double(ACue['resume_frame']) < Double(ACue['start_frame'])) or
     (Double(ACue['resume_frame']) >= Double(ACue['end_frame'])) or
     (Double(ACue['sample_rate']) <= 0) then Exit;
  Result := Double(ACue['resume_frame']) / Double(ACue['sample_rate']);
end;

function ValidWfcDraft(const AJobId, APlanSha: String; const ADraft: TJSObject): Boolean;
begin
  Result := (ADraft <> nil) and (AJobId <> '') and IsAuditionHash(APlanSha) and
    isString(ADraft['job_id']) and (String(ADraft['job_id']) = AJobId) and
    isString(ADraft['plan_sha256']) and (String(ADraft['plan_sha256']) = APlanSha) and
    isString(ADraft['script']) and (Trim(String(ADraft['script'])) <> '') and
    (Length(String(ADraft['script'])) <= 16384);
end;

function ValidWfcDraftTombstone(const AJobId, APlanSha: String; const ADraft: TJSObject): Boolean;
begin
  Result := (ADraft <> nil) and (AJobId <> '') and IsAuditionHash(APlanSha) and
    isString(ADraft['job_id']) and (String(ADraft['job_id']) = AJobId) and
    isString(ADraft['plan_sha256']) and (String(ADraft['plan_sha256']) = APlanSha) and
    isBoolean(ADraft['cleared']) and Boolean(ADraft['cleared']) and
    isNumber(ADraft['rev']) and
    ((not isString(ADraft['script'])) or (Trim(String(ADraft['script'])) = ''));
end;

end.
