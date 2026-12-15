(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0 AND MIT
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
The MIT notice below applies only to inherited portions.
*)
(*
MIT License

Copyright (c) 2021 mr-highball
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
unit pythian.tools.annotations.http;

{$mode delphi}
{$H+}

interface

{ Fixed-route catalog host. The bounded socket/header pattern derives from the
  pinned WFC wfc_serve_http reference. Optional static assets use exact names. }
procedure RunCatalogHttp(const AInboxRoot, ACatalogRoot,
  ABindAddress: String; const APort, AMaximumRequests: Integer;
  const AStaticRoot: String = ''; const AOpenLan: Boolean = False);

implementation

uses
  Classes,
  SysUtils,
  Math,
  Sockets,
  base64,
  zstream,
  {$if not declared(TGZipCompressionStream)}
  paszlib,
  {$endif}
  fpjson, pythian.tools.json,
  jsonparser,
  pythian.audio,
  pythian.wave, pythian.wave.read,
  pythian.hash,
  pythian.tools.net.transport,
  pythian.tools.annotations.catalog,
  pythian.tools.annotations.export,
  pythian.tools.annotations.media,
  pythian.tools.annotations.proposal,
  pythian.tools.annotations.queue,
  pythian.tools.annotations.replay,
  pythian.tools.annotations.review,
  pythian.tools.annotations.sourceguard,
  pythian.tools.listen.catalog,
  pythian.tools.listen.stream,
  pythian.tools.studio.projects,
  pythian.tools.studio.clips,
  pythian.tools.studio.styles,
  pythian.tools.studio.references,
  pythian.tools.studio.&library,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.jobs,
  pythian.tools.studio.xray,
  pythian.tools.studio.inpaint,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.collab,
  pythian.tools.studio.metrics,
  pythian.tools.studio.mastering,
  pythian.tools.studio.vocal.master,
  pythian.tools.studio.openmic,
  pythian.tools.studio.clip.xray,
  pythian.tools.studio.tone,
  pythian.tools.studio.supervisor
  {$IFDEF MSWINDOWS}, Windows, WinSock2{$ELSE}, BaseUnix{$ENDIF};

{$IFDEF MSWINDOWS}
function DecodeKeyFileDacl(ASddl: PWideChar; ARevision: DWORD;
  out ADescriptor: Pointer; ASize: PDWORD): BOOL; stdcall;
  external 'advapi32.dll' name 'ConvertStringSecurityDescriptorToSecurityDescriptorW';

function ApplyKeyFileDacl(APath: PWideChar; AInformation: DWORD;
  ADescriptor: Pointer): BOOL; stdcall;
  external 'advapi32.dll' name 'SetFileSecurityW';
{$ENDIF}

const
  CMaximumHeaderBytes = 262144;
  CMaximumBodyBytes = 4194304;
  CMaximumReviewedImportBytes = 67108864;
  CMaximumTargetBytes = 2048;
  CMaximumJsonResponseBytes = 8388608;
  CMaximumReviewedExportBytes = 67108864;
  CMaximumStaticBytes = 8388608;
  CReceiveDeadlineMs = 5000;
  CReviewedImportDeadlineMs = 60000;
  CSendDeadlineMs = 45000;
  CSocketBlockBytes = 65536;
  CStaticGzipCacheSlots = 16;

type
  TCatalogHttpRequest = record
    Method: String;
    Path: String;
    Query: String;
    Host: String;
    Origin: String;
    ContentType: String;
    Token: String;
    UploadMeta: String;
    Cookie: String;
    Range: String;
    IfRange: String;
    IfNoneMatch: String;
    AcceptEncoding: String;
    Body: String;
  end;

  TStaticGzipCacheEntry = record
    Path: String;
    Size: Int64;
    Age: LongInt;
    Data: RawByteString;
  end;

  TPendingCatalogClient = record
    Socket, Listener: Integer;
    AcceptedAt: QWord;
  end;
  TPendingCatalogClients = array[0..31] of TPendingCatalogClient;

  TListeningReviewWorker = class(TThread)
  private
    FSocket: Integer;
    FCatalogRoot: String;
    FBody: String;
  protected
    procedure Execute; override;
  public
    constructor Create(const ASocket: Integer;
      const ACatalogRoot, ABody: String);
  end;

var
  GActiveReviewWorkers: LongInt = 0;
  GStudioSupervisor: TStudioJobSupervisor = nil;
  GStudioLibraryRoot: String = '';
  GPhoneCaBytes: String = '';
  GPhoneCaSha256: String = '';
  GPhoneHttpsOrigin: String = '';
  GJobsCacheRoot: String = '';
  GJobsCacheStamp: LongInt = -1;
  GJobsCacheDirCount: Integer = -1;
  GJobsCacheJson: RawByteString = '';
  GJobsCacheHasActive: Boolean = True;
  GClipsCacheRoot: String = '';
  GClipsCacheStamp: LongInt = -1;
  GClipsCacheJson: RawByteString = '';
  GStaticGzipCache: array[0..CStaticGzipCacheSlots - 1] of TStaticGzipCacheEntry;
  GStaticGzipNextSlot: Integer = 0;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function StatusReason(const AStatus: Integer): String;
begin
  case AStatus of
    200: Result := 'OK';
    206: Result := 'Partial Content';
    302: Result := 'Found';
    304: Result := 'Not Modified';
    400: Result := 'Bad Request';
    403: Result := 'Forbidden';
    404: Result := 'Not Found';
    405: Result := 'Method Not Allowed';
    408: Result := 'Request Timeout';
    409: Result := 'Conflict';
    416: Result := 'Range Not Satisfiable';
    413: Result := 'Content Too Large';
    422: Result := 'Unprocessable Content';
    431: Result := 'Request Header Fields Too Large';
    503: Result := 'Service Unavailable';
  else
    Result := 'Internal Server Error';
  end;
end;

procedure SetClientTimeouts(const ASocket: Integer);
{$IFDEF MSWINDOWS}
var
  LTimeout: DWORD;
  LNoDelay: Integer;
begin
  LTimeout := 1000;
  LNoDelay := 1;
{$ELSE}
var
  LTimeout: TTimeVal;
  LNoDelay: Integer;
begin
  LTimeout.tv_sec := 1;
  LTimeout.tv_usec := 0;
  LNoDelay := 1;
{$ENDIF}
  Need((fpSetSockOpt(ASocket, SOL_SOCKET, SO_RCVTIMEO,
    @LTimeout, SizeOf(LTimeout)) = 0) and
    (fpSetSockOpt(ASocket, SOL_SOCKET, SO_SNDTIMEO,
    @LTimeout, SizeOf(LTimeout)) = 0),
    'Could not set client socket timeouts');
  fpSetSockOpt(ASocket, IPPROTO_TCP, TCP_NODELAY, @LNoDelay, SizeOf(LNoDelay));
{$IFDEF MSWINDOWS}
  LTimeout := 3000;
{$ELSE}
  LTimeout.tv_sec := 3;
{$ENDIF}
  fpSetSockOpt(ASocket, SOL_SOCKET, SO_SNDTIMEO, @LTimeout, SizeOf(LTimeout));
end;

function SocketErrorRetryable: Boolean;
var
  LError: Integer;
begin
  {$IFDEF MSWINDOWS}
  LError := WSAGetLastError;
  Result := (LError = WSAEWOULDBLOCK) or (LError = WSAETIMEDOUT) or
    (LError = WSAEINTR);
  {$ELSE}
  LError := fpGetErrNo;
  Result := (LError = ESysEAGAIN) or (LError = ESysEWOULDBLOCK) or
    (LError = ESysEINTR);
  {$ENDIF}
end;

function AcceptsGzip(const AAcceptEncoding: String): Boolean;
begin
  Result := Pos('gzip', LowerCase(AAcceptEncoding)) > 0;
end;

function GzipRawBytes(const AData: RawByteString): RawByteString;
{$if not declared(TGZipCompressionStream)}
const
  GzipHeader: array[0..9] of Byte = ($1f, $8b, 8, 0, 0, 0, 0, 0, 0, 255);
{$endif}
var
  LOut: TMemoryStream;
  {$if declared(TGZipCompressionStream)}
  LGz: TGZipCompressionStream;
  {$else}
  LGz: TCompressionStream;
  LTrailer: array[0..1] of Cardinal;
  {$endif}
begin
  Result := '';
  if AData = '' then Exit;
  LOut := TMemoryStream.Create;
  try
    {$if declared(TGZipCompressionStream)}
    LGz := TGZipCompressionStream.Create(clDefault, LOut);
    {$else}
    { FPC 3.2.2 provides raw DEFLATE. Supply the RFC 1952 envelope. }
    LOut.WriteBuffer(GzipHeader, SizeOf(GzipHeader));
    LGz := TCompressionStream.Create(clDefault, LOut, True);
    {$endif}
    try
      LGz.WriteBuffer(AData[1], Length(AData));
    finally
      LGz.Free;
    end;
    {$if not declared(TGZipCompressionStream)}
    LTrailer[0] := NtoLE(paszlib.crc32(0, PChar(AData), Length(AData)));
    LTrailer[1] := NtoLE(Cardinal(Length(AData)));
    LOut.WriteBuffer(LTrailer, SizeOf(LTrailer));
    {$endif}
    SetLength(Result, LOut.Size);
    if LOut.Size > 0 then
      Move(LOut.Memory^, Result[1], LOut.Size);
  finally
    LOut.Free;
  end;
end;

function CachedStaticGzip(const APath: String; const ASize: Int64;
  const AAge: LongInt; const AInput: TStream): RawByteString;
var
  I, LSlot: Integer;
  LRaw: RawByteString;
begin
  for I := 0 to CStaticGzipCacheSlots - 1 do
    if (GStaticGzipCache[I].Path = APath) and
       (GStaticGzipCache[I].Size = ASize) and
       (GStaticGzipCache[I].Age = AAge) and
       (GStaticGzipCache[I].Data <> '') then
      Exit(GStaticGzipCache[I].Data);
  AInput.Position := 0;
  SetLength(LRaw, Integer(ASize));
  if ASize > 0 then
    AInput.ReadBuffer(LRaw[1], Integer(ASize));
  Result := GzipRawBytes(LRaw);
  LSlot := -1;
  for I := 0 to CStaticGzipCacheSlots - 1 do
    if (GStaticGzipCache[I].Path = APath) or (GStaticGzipCache[I].Path = '') then
    begin
      LSlot := I;
      Break;
    end;
  if LSlot < 0 then
  begin
    LSlot := GStaticGzipNextSlot mod CStaticGzipCacheSlots;
    Inc(GStaticGzipNextSlot);
  end;
  GStaticGzipCache[LSlot].Path := APath;
  GStaticGzipCache[LSlot].Size := ASize;
  GStaticGzipCache[LSlot].Age := AAge;
  GStaticGzipCache[LSlot].Data := Result;
end;

function ETagMatches(const AIfNoneMatch, AETag: String): Boolean;
var
  LStart, LComma: Integer;
  LItem: String;
begin
  Result := False;
  if (AIfNoneMatch = '') or (AETag = '') then Exit;
  LStart := 1;
  while LStart <= Length(AIfNoneMatch) do
  begin
    LComma := Pos(',', Copy(AIfNoneMatch, LStart, MaxInt));
    if LComma = 0 then
    begin
      LItem := Trim(Copy(AIfNoneMatch, LStart, MaxInt));
      LStart := Length(AIfNoneMatch) + 1;
    end
    else
    begin
      LItem := Trim(Copy(AIfNoneMatch, LStart, LComma - 1));
      Inc(LStart, LComma);
    end;
    if Copy(LItem, 1, 2) = 'W/' then
      LItem := Trim(Copy(LItem, 3, MaxInt));
    if (LItem = AETag) or (LItem = '*') then
      Exit(True);
  end;
end;


function SendBytes(const ASocket: Integer; const ABuffer;
  const ACount: Integer): Boolean;
var
  LSent: Integer;
  LOffset: Integer;
  LStart: QWord;
  LPointer: PByte;
begin
  Result := False;
  LOffset := 0;
  LStart := GetTickCount64;
  LPointer := @ABuffer;
  while LOffset < ACount do
  begin
    if GetTickCount64 - LStart >= CSendDeadlineMs then
    begin
      Exit;
    end;
    LSent := TransportSend(ASocket, LPointer + LOffset, ACount - LOffset);
    if LSent = 0 then Exit;
    if LSent < 0 then
    begin
      if not SocketErrorRetryable then Exit;
      Sleep(10);
      Continue;
    end;
    Inc(LOffset, LSent);
  end;
  Result := True;
end;

function SendText(const ASocket: Integer; const AText: RawByteString): Boolean;
begin
  Result := (AText = '') or SendBytes(ASocket, AText[1], Length(AText));
end;

procedure SendResponse(const ASocket, AStatus: Integer;
  const AContentType: String; const ABody: RawByteString;
  const AExtraHeaders: String = '');
var
  LHeader: String;
begin
  LHeader := 'HTTP/1.1 ' + IntToStr(AStatus) + ' ' +
    StatusReason(AStatus) + #13#10 +
    'Content-Type: ' + AContentType + #13#10 +
    'Content-Length: ' + IntToStr(Length(ABody)) + #13#10 +
    AExtraHeaders +
    'Connection: close' + #13#10 +
    'Cache-Control: no-store' + #13#10 +
    'X-Content-Type-Options: nosniff' + #13#10 +
    'Cross-Origin-Resource-Policy: same-origin' + #13#10 +
    'Referrer-Policy: no-referrer' + #13#10#13#10;
  if SendText(ASocket, LHeader) and (ABody <> '') then
  begin
    SendText(ASocket, ABody);
  end;
end;

procedure SendStreamResponse(const ASocket: Integer; const AStream: TStream;
  const AContentType: String);
var
  LHeader: String;
  LBuffer: array[0..CSocketBlockBytes - 1] of Byte;
  LRemaining: Int64;
  LWant: Integer;
  LRead: Integer;
begin
  Need((AStream.Size >= 0) and (AStream.Size <= 16777260),
    'Audio response exceeds bound');
  LHeader := 'HTTP/1.1 200 OK'#13#10 +
    'Content-Type: ' + AContentType + #13#10 +
    'Content-Length: ' + IntToStr(AStream.Size) + #13#10 +
    'Connection: close'#13#10 +
    'Cache-Control: no-store'#13#10 +
    'X-Content-Type-Options: nosniff'#13#10 +
    'Cross-Origin-Resource-Policy: same-origin'#13#10 +
    'Referrer-Policy: no-referrer'#13#10#13#10;
  Need(SendText(ASocket, LHeader), 'Client closed before audio response');
  AStream.Position := 0;
  LRemaining := AStream.Size;
  while LRemaining > 0 do
  begin
    LWant := CSocketBlockBytes;
    if LRemaining < LWant then
    begin
      LWant := Integer(LRemaining);
    end;
    LRead := AStream.Read(LBuffer[0], LWant);
    Need(LRead = LWant, 'Short prepared audio response');
    Need(SendBytes(ASocket, LBuffer[0], LRead),
      'Client closed during audio response');
    Dec(LRemaining, LRead);
  end;
end;

function HeaderValue(var ATarget: String; const AValue: String): Boolean;
begin
  Result := ATarget = '';
  if Result then
  begin
    ATarget := AValue;
  end;
end;

function ValidHeaderName(const AName: String): Boolean;
var
  LIndex: Integer;
begin
  Result := AName <> '';
  if not Result then
  begin
    Exit;
  end;
  for LIndex := 1 to Length(AName) do
  begin
    if not (AName[LIndex] in ['A'..'Z', 'a'..'z', '0'..'9',
      '!', '#', '$', '%', '&', #39, '*', '+', '-', '.', '^', '_',
      '`', '|', '~']) then
    begin
      Exit(False);
    end;
  end;
end;

function ParseHeaders(const AHeaderText, ABindAddress: String;
  const APort, ASocket: Integer;
  out ARequest: TCatalogHttpRequest; out AContentLength: Integer;
  out AFailure: String): Integer;
var
  LStart: Integer;
  LBreak: Integer;
  LLine: String;
  LFirstSpace: Integer;
  LSecondSpace: Integer;
  LColon: Integer;
  LName: String;
  LValue: String;
  LTarget: String;
  LQuestion: Integer;
  LContentLengthText: String;
  LIndex: Integer;
  LRequestStart: Integer;
  LRangeSeen: Boolean;
  LCookieSeen: Boolean;
  LIfRangeSeen: Boolean;
begin
  ARequest := Default(TCatalogHttpRequest);
  AContentLength := 0;
  Result := 400;
  AFailure := 'header contains a control byte or malformed line ending';
  for LIndex := 1 to Length(AHeaderText) do
  begin
    if AHeaderText[LIndex] = #13 then
    begin
      if LIndex = Length(AHeaderText) then
      begin
        Exit;
      end;
      if AHeaderText[LIndex + 1] <> #10 then
      begin
        Exit;
      end;
    end
    else if AHeaderText[LIndex] = #10 then
    begin
      if LIndex = 1 then
      begin
        Exit;
      end;
      if AHeaderText[LIndex - 1] <> #13 then
      begin
        Exit;
      end;
    end
    else if not (AHeaderText[LIndex] in [#9, #32..#126, #128..#255]) then
    begin
      Exit;
    end;
  end;
  AFailure := 'request line terminator missing';
  LRequestStart := 1;
  while Copy(AHeaderText, LRequestStart, 2) = #13#10 do
  begin
    Inc(LRequestStart, 2);
    if LRequestStart > 9 then
    begin
      AFailure := 'too many leading empty request lines';
      Exit;
    end;
  end;
  LBreak := Pos(#13#10, Copy(AHeaderText, LRequestStart, MaxInt));
  if LBreak < 1 then
  begin
    Exit;
  end;
  LLine := Copy(AHeaderText, LRequestStart, LBreak - 1);
  AFailure := 'request line contains a control or non-ASCII byte';
  for LIndex := 1 to Length(LLine) do
  begin
    if not (LLine[LIndex] in [#32..#126]) then
    begin
      AFailure := 'request line byte ' + IntToStr(LIndex) +
        ' is 0x' + IntToHex(Ord(LLine[LIndex]), 2);
      Exit;
    end;
  end;
  LFirstSpace := Pos(' ', LLine);
  AFailure := 'request method separator missing (line bytes=' +
    IntToStr(Length(LLine)) + ')';
  if LFirstSpace < 2 then
  begin
    Exit;
  end;
  LSecondSpace := Pos(' ', Copy(LLine, LFirstSpace + 1, MaxInt));
  AFailure := 'request target separator missing (line bytes=' +
    IntToStr(Length(LLine)) + ')';
  if LSecondSpace < 2 then
  begin
    Exit;
  end;
  Inc(LSecondSpace, LFirstSpace);
  ARequest.Method := Copy(LLine, 1, LFirstSpace - 1);
  LTarget := Copy(LLine, LFirstSpace + 1,
    LSecondSpace - LFirstSpace - 1);
  if Copy(LLine, LSecondSpace + 1, MaxInt) <> 'HTTP/1.1' then
  begin
    AFailure := 'unsupported HTTP request version';
    Exit;
  end;
  if (Length(LTarget) < 1) or (Length(LTarget) > CMaximumTargetBytes) or
    (LTarget[1] <> '/') then
  begin
    AFailure := 'invalid request target form or length';
    Exit;
  end;
  if Pos('%', LTarget) > 0 then
  begin
    AFailure := 'encoded request target is unsupported';
    Exit;
  end;
  if (Pos('\', LTarget) > 0) or (Pos('#', LTarget) > 0) then
  begin
    AFailure := 'invalid request target character';
    Exit;
  end;
  LQuestion := Pos('?', LTarget);
  if LQuestion > 0 then
  begin
    ARequest.Path := Copy(LTarget, 1, LQuestion - 1);
    ARequest.Query := Copy(LTarget, LQuestion + 1, MaxInt);
  end
  else
  begin
    ARequest.Path := LTarget;
  end;
  LStart := LRequestStart + LBreak + 1;
  LContentLengthText := '';
  LRangeSeen := False;
  LCookieSeen := False;
  LIfRangeSeen := False;
  AFailure := 'malformed or duplicate request header';
  while LStart <= Length(AHeaderText) do
  begin
    LBreak := Pos(#13#10, Copy(AHeaderText, LStart, MaxInt));
    if LBreak = 0 then
    begin
      LLine := Copy(AHeaderText, LStart, MaxInt);
      LStart := Length(AHeaderText) + 1;
    end
    else
    begin
      LLine := Copy(AHeaderText, LStart, LBreak - 1);
      Inc(LStart, LBreak + 1);
    end;
    if LLine = '' then
    begin
      Continue;
    end;
    LColon := Pos(':', LLine);
    if LColon < 2 then
    begin
      Exit;
    end;
    if not ValidHeaderName(Copy(LLine, 1, LColon - 1)) then
    begin
      AFailure := 'invalid request header name';
      Exit;
    end;
    LName := LowerCase(Copy(LLine, 1, LColon - 1));
    LValue := Trim(Copy(LLine, LColon + 1, MaxInt));
    if LName = 'host' then
    begin
      if not HeaderValue(ARequest.Host, LValue) then
      begin
        Exit;
      end;
    end
    else if LName = 'origin' then
    begin
      if not HeaderValue(ARequest.Origin, LValue) then
      begin
        Exit;
      end;
    end
    else if LName = 'content-type' then
    begin
      if not HeaderValue(ARequest.ContentType, LowerCase(LValue)) then
      begin
        Exit;
      end;
    end
    else if LName = 'content-length' then
    begin
      if not HeaderValue(LContentLengthText, LValue) then
      begin
        Exit;
      end;
    end
    else if LName = 'x-pythian-token' then
    begin
      if not HeaderValue(ARequest.Token, LValue) then
      begin
        Exit;
      end;
    end
    else if LName = 'x-pythian-upload-meta' then
    begin
      if not HeaderValue(ARequest.UploadMeta, LValue) then
      begin
        Exit;
      end;
    end
    else if LName = 'cookie' then
    begin
      if LCookieSeen then Exit;
      LCookieSeen := True;
      ARequest.Cookie := LValue;
    end
    else if LName = 'range' then
    begin
      if LRangeSeen then Exit;
      LRangeSeen := True;
      ARequest.Range := LValue;
    end
    else if LName = 'if-range' then
    begin
      if LIfRangeSeen then Exit;
      LIfRangeSeen := True;
      ARequest.IfRange := LValue;
    end
    else if LName = 'if-none-match' then
    begin
      if ARequest.IfNoneMatch = '' then
        ARequest.IfNoneMatch := LValue;
    end
    else if LName = 'accept-encoding' then
    begin
      if ARequest.AcceptEncoding = '' then
        ARequest.AcceptEncoding := LValue
      else
        ARequest.AcceptEncoding := ARequest.AcceptEncoding + ', ' + LValue;
    end
    else if (LName = 'transfer-encoding') or (LName = 'expect') then
    begin
      Exit;
    end;
  end;
  if (ARequest.Host <> ABindAddress + ':' + IntToStr(APort)) and
    ((ABindAddress <> '127.0.0.1') or
    (ARequest.Host <> 'localhost:' + IntToStr(APort))) then
  begin
    Result := 403;
    AFailure := 'host does not match bound address';
    Exit;
  end;
  if not TransportOriginMatches(ASocket, ARequest.Host, ARequest.Origin) then
  begin
    Result := 403;
    AFailure := 'origin does not match host';
    Exit;
  end;
  if (ARequest.Method <> 'GET') and (ARequest.Method <> 'POST') and
    not ((ARequest.Method = 'HEAD') and
      ((ARequest.Path = '/api/listen-audio') or
       (ARequest.Path = '/api/studio/library-audio') or
       (ARequest.Path = '/api/studio/clip-audio') or
       (ARequest.Path = '/api/studio/xray-audio') or
       (ARequest.Path = '/api/studio/instrumental-audio') or
       (ARequest.Path = '/api/studio/openmic/audio'))) then
  begin
    Result := 405;
    AFailure := 'unsupported request method';
    Exit;
  end;
  if ARequest.Method = 'POST' then
  begin
    if (LContentLengthText = '') or
      not TryStrToInt(LContentLengthText, AContentLength) or
      (AContentLength < 1) or
      (((ARequest.Path = '/api/import-reviewed') or
        (ARequest.Path = '/api/studio/library-upload')) and
        (AContentLength > CMaximumReviewedImportBytes)) or
      ((ARequest.Path <> '/api/import-reviewed') and
        (ARequest.Path <> '/api/studio/library-upload') and
        (AContentLength > CMaximumBodyBytes)) then
    begin
      Result := 413;
      AFailure := 'POST content length is missing or exceeds bound';
      Exit;
    end;
    if ARequest.Path = '/api/studio/library-upload' then
    begin
      if (ARequest.ContentType <> 'audio/wav') and
        (ARequest.ContentType <> 'audio/x-wav') and
        (ARequest.ContentType <> 'application/octet-stream') then
      begin
        AFailure := 'Library upload content type must be audio/wav or application/octet-stream';
        Exit;
      end;
    end
    else if (Pos('application/json', LowerCase(ARequest.ContentType)) <> 1) then
    begin
      AFailure := 'POST content type must be application/json';
      Exit;
    end;
  end
  else if LContentLengthText <> '' then
  begin
    if not TryStrToInt(LContentLengthText, AContentLength) or
      (AContentLength <> 0) then
    begin
      AFailure := 'GET/HEAD content length must be zero';
      Exit;
    end;
  end;
  Result := 200;
  AFailure := '';
end;

function ReadRequest(const ASocket, APort: Integer;
  const ABindAddress, AToken: String;
  out ARequest: TCatalogHttpRequest; out AFailure: String): Integer;
var
  LRaw: String;
  LHeader: String;
  LBuffer: array[0..1023] of Char;
  LReceived: Integer;
  LSeparator: Integer;
  LRequestStart: Integer;
  LContentLength: Integer;
  LBodyStart: Integer;
  LBodyBytes: Integer;
  LDeadline: Integer;
  LStart: QWord;
begin
  LRaw := '';
  LSeparator := 0;
  ARequest := Default(TCatalogHttpRequest);
  AFailure := 'request header timed out';
  LStart := GetTickCount64;
  repeat
    if GetTickCount64 - LStart >= CReceiveDeadlineMs then
    begin
      Exit(408);
    end;
    LReceived := TransportRecv(ASocket, @LBuffer[0], SizeOf(LBuffer));
    if LReceived < 0 then
    begin
      if not SocketErrorRetryable then
      begin
        AFailure := 'connection reset while reading request';
        Exit(400);
      end;
      Continue;
    end;
    if LReceived = 0 then
    begin
      AFailure := 'connection closed before request header';
      Exit(400);
    end;
    if LReceived > CMaximumHeaderBytes +
      CMaximumReviewedImportBytes - Length(LRaw) then
    begin
      AFailure := 'request exceeds size bound';
      Exit(413);
    end;
    SetLength(LRaw, Length(LRaw) + LReceived);
    Move(LBuffer[0], LRaw[Length(LRaw) - LReceived + 1], LReceived);
    LRequestStart := 1;
    while Copy(LRaw, LRequestStart, 2) = #13#10 do
    begin
      Inc(LRequestStart, 2);
      if LRequestStart > 9 then
      begin
        AFailure := 'too many leading empty request lines';
        Exit(400);
      end;
    end;
    LSeparator := Pos(#13#10#13#10,
      Copy(LRaw, LRequestStart, MaxInt));
    if LSeparator > 0 then
      Inc(LSeparator, LRequestStart - 1);
    if (LSeparator = 0) and (Length(LRaw) > CMaximumHeaderBytes) then
    begin
      AFailure := 'request header exceeds size bound (bytes=' +
        IntToStr(Length(LRaw)) + ')';
      Exit(431);
    end;
  until LSeparator > 0;
  if LSeparator - 1 > CMaximumHeaderBytes then
  begin
    AFailure := 'request header exceeds size bound (bytes=' +
      IntToStr(LSeparator - 1) + ')';
    Exit(431);
  end;
  LHeader := Copy(LRaw, 1, LSeparator - 1);
  Result := ParseHeaders(LHeader, ABindAddress, APort, ASocket,
    ARequest, LContentLength, AFailure);
  if Result <> 200 then
  begin
    Exit;
  end;
  if ((ARequest.Path = '/api/import-reviewed') or (ARequest.Path = '/api/studio/library-upload')) and
    (ARequest.Token <> AToken) then
  begin
    AFailure := 'reviewed import session token is invalid';
    Exit(403);
  end;
  LBodyStart := LSeparator + 4;
  LBodyBytes := Min(Length(LRaw) - LBodyStart + 1, LContentLength);
  SetLength(ARequest.Body, LContentLength);
  if LBodyBytes > 0 then
  begin
    Move(LRaw[LBodyStart], ARequest.Body[1], LBodyBytes);
  end;
  LDeadline := CReceiveDeadlineMs;
  if (ARequest.Path = '/api/import-reviewed') or (ARequest.Path = '/api/studio/library-upload') then
  begin
    LDeadline := CReviewedImportDeadlineMs;
  end;
  while LBodyBytes < LContentLength do
  begin
    if GetTickCount64 - LStart >= LDeadline then
    begin
      AFailure := 'request body timed out';
      Exit(408);
    end;
    LReceived := TransportRecv(ASocket, @LBuffer[0],
      Min(SizeOf(LBuffer), LContentLength - LBodyBytes));
    if LReceived < 0 then
    begin
      if not SocketErrorRetryable then
      begin
        AFailure := 'connection reset while reading request';
        Exit(400);
      end;
      Continue;
    end;
    if LReceived = 0 then
    begin
      AFailure := 'connection closed before complete request body';
      Exit(400);
    end;
    Move(LBuffer[0], ARequest.Body[LBodyBytes + 1], LReceived);
    Inc(LBodyBytes, LReceived);
  end;
  AFailure := '';
end;

function QueryValue(const AQuery, AName: String): String;
var
  LStart: Integer;
  LEnd: Integer;
  LPair: String;
  LEqual: Integer;
  LIndex: Integer;
begin
  Result := '';
  Need(Length(AQuery) <= CMaximumTargetBytes, 'Query exceeds bound');
  for LIndex := 1 to Length(AQuery) do
  begin
    Need(AQuery[LIndex] in ['a'..'z', 'A'..'Z', '0'..'9', '=', '&', '-', '_', '.'],
      'Invalid query character');
  end;
  LStart := 1;
  while LStart <= Length(AQuery) do
  begin
    LEnd := Pos('&', Copy(AQuery, LStart, MaxInt));
    if LEnd = 0 then
    begin
      LEnd := Length(AQuery) + 1;
    end
    else
    begin
      Inc(LEnd, LStart - 1);
    end;
    LPair := Copy(AQuery, LStart, LEnd - LStart);
    LEqual := Pos('=', LPair);
    Need(LEqual > 1, 'Invalid query pair');
    if Copy(LPair, 1, LEqual - 1) = AName then
    begin
      Need(Result = '', 'Duplicate query key');
      Result := Copy(LPair, LEqual + 1, MaxInt);
      Need(Result <> '', 'Empty query value');
    end;
    LStart := LEnd + 1;
  end;
end;

function QueryInt64(const AQuery, AName: String): Int64;
begin
  Need(TryStrToInt64(QueryValue(AQuery, AName), Result),
    'Invalid integer query ' + AName);
end;

function QueryInteger(const AQuery, AName: String): Integer;
begin
  Need(TryStrToInt(QueryValue(AQuery, AName), Result),
    'Invalid integer query ' + AName);
end;

function MediaCookieName(const ASocket: Integer): String;
begin
  if TransportIsTls(ASocket) then
    Result := 'PythianListenTls'
  else
    Result := 'PythianListen';
end;

function MediaSessionCookie(const ASocket: Integer; const AToken: String): String;
begin
  Result := 'Set-Cookie: ' + MediaCookieName(ASocket) + '=' + AToken +
    '; Path=/api/; HttpOnly; SameSite=Strict';
  if TransportIsTls(ASocket) then
    Result := Result + '; Secure';
  Result := Result + #13#10;
end;

function MediaCookieValid(const ACookie, AToken: String;
  const ASocket: Integer): Boolean;
var
  LStart: Integer;
  LEnd: Integer;
  LPair: String;
  LEqual: Integer;
  LFound: Boolean;
begin
  Result := False;
  LFound := False;
  LStart := 1;
  while LStart <= Length(ACookie) do
  begin
    LEnd := Pos(';', Copy(ACookie, LStart, MaxInt));
    if LEnd = 0 then
      LEnd := Length(ACookie) + 1
    else
      Inc(LEnd, LStart - 1);
    LPair := Trim(Copy(ACookie, LStart, LEnd - LStart));
    LEqual := Pos('=', LPair);
    if (LEqual > 1) and
      (Copy(LPair, 1, LEqual - 1) = MediaCookieName(ASocket)) then
    begin
      if LFound then Exit(False);
      LFound := True;
      Result := Copy(LPair, LEqual + 1, MaxInt) = AToken;
    end;
    LStart := LEnd + 1;
  end;
  Result := Result and LFound;
end;

procedure SendJsonText(const ASocket: Integer; const AText: RawByteString;
  const AExtraHeaders: String = ''; const ACompress: Boolean = False);
var
  LBody: RawByteString;
  LHeaders: String;
begin
  Need(Length(AText) <= CMaximumJsonResponseBytes,
    'JSON response exceeds bound');
  LHeaders := AExtraHeaders;
  if ACompress and (Length(AText) >= 1024) then
  begin
    LBody := GzipRawBytes(AText);
    if (LBody <> '') and (Length(LBody) < Length(AText)) then
    begin
      LHeaders := LHeaders + 'Content-Encoding: gzip'#13#10 +
        'Vary: Accept-Encoding'#13#10;
      SendResponse(ASocket, 200, 'application/json; charset=utf-8', LBody,
        LHeaders);
      Exit;
    end;
  end;
  if ACompress then
    LHeaders := LHeaders + 'Vary: Accept-Encoding'#13#10;
  SendResponse(ASocket, 200, 'application/json; charset=utf-8', AText,
    LHeaders);
end;

procedure SendJson(const ASocket: Integer; const AJson: TJSONObject;
  const AExtraHeaders: String = ''; const ACompress: Boolean = False);
var
  LText: RawByteString;
begin
  LText := AJson.AsJSON + LineEnding;
  SendJsonText(ASocket, LText, AExtraHeaders, ACompress);
end;

function ParseBodyObject(const ABody: String): TJSONObject;
var
  LData: TJSONData;
begin
  try
    LData := ParseNativeJSON(ABody);
  except
    on E: Exception do
      raise EAudio.Create('Invalid JSON request body');
  end;
  if LData.JSONType <> jtObject then
  begin
    LData.Free;
    raise EAudio.Create('Expected JSON request object');
  end;
  Result := TJSONObject(LData);
end;

constructor TListeningReviewWorker.Create(const ASocket: Integer;
  const ACatalogRoot, ABody: String);
begin
  inherited Create(True);
  FSocket := ASocket;
  FCatalogRoot := ACatalogRoot;
  FBody := ABody;
end;

procedure TListeningReviewWorker.Execute;
var
  LBody: TJSONObject;
  LReport: TJSONObject;
  LStatus: Integer;
  LMessage: String;
begin
  LBody := nil;
  LReport := nil;
  try
    try
      LBody := ParseBodyObject(FBody);
      LReport := CommitListeningReview(FCatalogRoot, LBody);
      SendJson(FSocket, LReport);
    except
      on LError: Exception do
      begin
        if Pos('revision conflict', LowerCase(LError.Message)) > 0 then
          LStatus := 409
        else if (LError is EAudio) or (LError is EReviewQueue) then
          LStatus := 422
        else
        begin
          LStatus := 500;
          WriteLn(StdErr, 'Listening review worker failed: ',
            LError.ClassName, ': ', LError.Message);
        end;
        LMessage := Copy(StringReplace(StringReplace(LError.Message,
          #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]), 1, 240);
        SendResponse(FSocket, LStatus, 'text/plain; charset=utf-8',
          StatusReason(LStatus) + ': ' + LMessage + #10);
      end;
    end;
  finally
    LReport.Free;
    LBody.Free;
    TransportClose(FSocket);
    InterlockedDecrement(GActiveReviewWorkers);
  end;
end;

function DispatchListeningReview(const ASocket: Integer;
  const ACatalogRoot, ABody: String): Boolean;
var
  LWorker: TListeningReviewWorker;
begin
  Result := False;
  if InterlockedIncrement(GActiveReviewWorkers) > 4 then
  begin
    InterlockedDecrement(GActiveReviewWorkers);
    SendResponse(ASocket, 503, 'text/plain; charset=utf-8',
      'Listening review workers are busy.'#10);
    Exit;
  end;
  LWorker := nil;
  try
    LWorker := TListeningReviewWorker.Create(ASocket, ACatalogRoot, ABody);
    LWorker.FreeOnTerminate := True;
    LWorker.Start;
    Result := True;
  except
    if LWorker <> nil then
    begin
      LWorker.FreeOnTerminate := False;
      LWorker.Free;
    end;
    InterlockedDecrement(GActiveReviewWorkers);
    SendResponse(ASocket, 503, 'text/plain; charset=utf-8',
      'Listening review worker could not start.'#10);
  end;
end;

function StaticAssetName(const APath: String): String;
begin
  if APath = '/' then
  begin
    Exit('studio.html');
  end;
  if APath = '/index.html' then
  begin
    Exit('studio.html');
  end;
  if APath = '/app.js' then
  begin
    Exit('app.js');
  end;
  if APath = '/style.css' then
  begin
    Exit('style.css');
  end;
  if APath = '/listen.html' then
    Exit('listen.html');
  if APath = '/listen.js' then
    Exit('listen.js');
  if APath = '/listen.css' then
    Exit('listen.css');
  if APath = '/studio.html' then
    Exit('studio.html');
  if APath = '/studio.js' then
    Exit('studio.js');
  if APath = '/studio.css' then
    Exit('studio.css');
  if APath = '/workspace-nav.css' then
    Exit('workspace-nav.css');
  Result := '';
end;

procedure SendStaticAsset(const ASocket: Integer;
  const AStaticRoot, AName: String; const AIfNoneMatch: String = '';
  const AAcceptsGzip: Boolean = False);
var
  LPath: String;
  LContentType: String;
  LETag, LHeader: String;
  LInput: TFileStream;
  LBuffer: array[0..CSocketBlockBytes - 1] of Byte;
  LRemaining: Int64;
  LWant, LRead: Integer;
  LAge: LongInt;
  LGz: RawByteString;
  LUseGzip: Boolean;
begin
  LPath := IncludeTrailingPathDelimiter(ExpandFileName(AStaticRoot)) + AName;
  LInput := TFileStream.Create(LPath, fmOpenRead or fmShareDenyWrite);
  try
    Need((LInput.Size > 0) and (LInput.Size <= CMaximumStaticBytes),
      'Static asset exceeds size bound');
    LAge := FileAge(LPath);
    LUseGzip := AAcceptsGzip and (LInput.Size >= 1024);
    if LUseGzip then
      LETag := '"' + IntToStr(LInput.Size) + '-' + IntToStr(LAge) + '-gz"'
    else
      LETag := '"' + IntToStr(LInput.Size) + '-' + IntToStr(LAge) + '"';
    if ETagMatches(AIfNoneMatch, LETag) then
    begin
      LHeader := 'HTTP/1.1 304 Not Modified'#13#10 +
        'ETag: ' + LETag + #13#10 +
        'Vary: Accept-Encoding'#13#10 +
        'Cache-Control: no-cache'#13#10 +
        'Connection: close'#13#10 +
        'X-Content-Type-Options: nosniff'#13#10 +
        'Cross-Origin-Resource-Policy: same-origin'#13#10 +
        'Referrer-Policy: no-referrer'#13#10#13#10;
      SendText(ASocket, LHeader);
      Exit;
    end;
    if (AName = 'app.js') or (AName = 'listen.js') or
      (AName = 'studio.js') then
    begin
      LContentType := 'text/javascript; charset=utf-8';
    end
    else if (AName = 'style.css') or (AName = 'listen.css') or
      (AName = 'studio.css') or (AName = 'workspace-nav.css') then
    begin
      LContentType := 'text/css; charset=utf-8';
    end
    else
    begin
      LContentType := 'text/html; charset=utf-8';
    end;
    if LUseGzip then
    begin
      LGz := CachedStaticGzip(LPath, LInput.Size, LAge, LInput);
      if (LGz <> '') and (Length(LGz) < LInput.Size) then
      begin
        LHeader := 'HTTP/1.1 200 OK'#13#10 +
          'Content-Type: ' + LContentType + #13#10 +
          'Content-Encoding: gzip'#13#10 +
          'Vary: Accept-Encoding'#13#10 +
          'Content-Length: ' + IntToStr(Length(LGz)) + #13#10 +
          'ETag: ' + LETag + #13#10 +
          'Cache-Control: no-cache'#13#10 +
          'Connection: close'#13#10 +
          'X-Content-Type-Options: nosniff'#13#10 +
          'Cross-Origin-Resource-Policy: same-origin'#13#10 +
          'Referrer-Policy: no-referrer'#13#10#13#10;
        Need(SendText(ASocket, LHeader), 'Client closed before static gzip response');
        Need(SendBytes(ASocket, LGz[1], Length(LGz)), 'Client closed during static gzip response');
        Exit;
      end;
      LETag := '"' + IntToStr(LInput.Size) + '-' + IntToStr(LAge) + '"';
    end;
    LHeader := 'HTTP/1.1 200 OK'#13#10 +
      'Content-Type: ' + LContentType + #13#10 +
      'Content-Length: ' + IntToStr(LInput.Size) + #13#10 +
      'ETag: ' + LETag + #13#10 +
      'Vary: Accept-Encoding'#13#10 +
      'Cache-Control: no-cache'#13#10 +
      'Connection: close'#13#10 +
      'X-Content-Type-Options: nosniff'#13#10 +
      'Cross-Origin-Resource-Policy: same-origin'#13#10 +
      'Referrer-Policy: no-referrer'#13#10#13#10;
    Need(SendText(ASocket, LHeader), 'Client closed before static response');
    LInput.Position := 0;
    LRemaining := LInput.Size;
    while LRemaining > 0 do
    begin
      LWant := CSocketBlockBytes;
      if LRemaining < LWant then LWant := Integer(LRemaining);
      LRead := LInput.Read(LBuffer[0], LWant);
      Need(LRead = LWant, 'Short static asset read');
      Need(SendBytes(ASocket, LBuffer[0], LRead), 'Client closed during static response');
      Dec(LRemaining, LRead);
    end;
  finally
    LInput.Free;
  end;
end;

procedure ConfigurePhoneSetup(const AThumbprint, ABindAddress: String;
  const APort: Integer);
var
  LPath: String;
  LInput: TFileStream;
  LBytes: TBytes;
begin
  GPhoneCaBytes := '';
  GPhoneCaSha256 := '';
  GPhoneHttpsOrigin := '';
  LPath := SysUtils.GetEnvironmentVariable('PYTHIAN_TLS_CA_FILE');
  if AThumbprint = '' then
  begin
    Need(LPath = '', 'A public TLS certificate requires a configured server certificate');
    Exit;
  end;
  Need(LPath <> '', 'Configure PYTHIAN_TLS_CA_FILE for phone certificate setup');
  LInput := TFileStream.Create(LPath, fmOpenRead or fmShareDenyWrite);
  try
    Need((LInput.Size > 0) and (LInput.Size <= 16384),
      'Phone certificate must be a public DER certificate within 16 KiB');
    SetLength(LBytes, Integer(LInput.Size));
    LInput.ReadBuffer(LBytes[0], Length(LBytes));
    ValidatePublicCaDer(LBytes);
    LInput.Position := 0;
    GPhoneCaSha256 := Sha256Stream(LInput, LInput.Size);
    SetLength(GPhoneCaBytes, Length(LBytes));
    Move(LBytes[0], GPhoneCaBytes[1], Length(LBytes));
  finally
    LInput.Free;
  end;
  GPhoneHttpsOrigin := 'https://' + ABindAddress + ':' + IntToStr(APort);
end;

procedure SendPhoneSetup(const ASocket: Integer;
  const AStaticRoot, APath: String);
var
  LInput: TFileStream;
  LPage: String;
begin
  if GPhoneHttpsOrigin = '' then
  begin
    SendResponse(ASocket, 503, 'text/html; charset=utf-8',
      '<!doctype html><html lang="en"><meta charset="utf-8">' +
      '<meta name="viewport" content="width=device-width,initial-scale=1">' +
      '<title>Phone recording setup</title><h1>Phone recording needs HTTPS setup</h1>' +
      '<p>Configure the local certificate on the host computer using the LAN review guide.</p>' +
      '<p><a href="/studio.html">Return to Studio</a></p></html>');
    Exit;
  end;
  if APath = '/phone-ca.cer' then
  begin
    SendResponse(ASocket, 200, 'application/x-x509-ca-cert', GPhoneCaBytes,
      'Content-Disposition: attachment; filename="pythian-studio-ca.cer"'#13#10);
    Exit;
  end;
  LInput := TFileStream.Create(IncludeTrailingPathDelimiter(AStaticRoot) +
    'phone-setup.html', fmOpenRead or fmShareDenyWrite);
  try
    Need((LInput.Size > 0) and (LInput.Size <= 65536), 'Phone setup page exceeds bound');
    SetLength(LPage, Integer(LInput.Size));
    LInput.ReadBuffer(LPage[1], Length(LPage));
  finally
    LInput.Free;
  end;
  // Only the validated bind address/port and a hexadecimal public hash enter HTML.
  LPage := StringReplace(LPage, '@@PYTHIAN_HTTPS_URL@@',
    GPhoneHttpsOrigin + '/studio.html', [rfReplaceAll]);
  LPage := StringReplace(LPage, '@@PYTHIAN_CERT_SHA256@@', GPhoneCaSha256, [rfReplaceAll]);
  SendResponse(ASocket, 200, 'text/html; charset=utf-8', LPage);
end;

procedure HandleRoute(const ASocket: Integer;
  const ARequest: TCatalogHttpRequest;
  const AInboxRoot, ACatalogRoot, AStaticRoot, AToken,
    AAccessKey: String; const AOpenLan: Boolean;
  out AHandedOff: Boolean);
var
  LReport: TJSONObject;
  LBody: TJSONObject;
  LAudio: TMemoryStream;
  LTrack: TJSONObject;
  LHash: String;
  LStaticName: String;
  LMasterId: String;
  LMasterLabel: String;
  LDownloadName: String;
  LText: String;
  LJsonText: RawByteString;
  LExtraHeaders: String;
  LAsset: TJSONObject;
  LMediaStream: TFileStream;
  LLibraryAudio: TStream;
  LLibraryPreview: TJSONObject;
  LRows: TJSONArray;
  LIndex: Integer;
  LClipReceipt: TJSONObject;
  LWfcEval: TJSONObject;
  LWfcJobReq: TJSONObject;
  LClipReader: TWaveFrameReader;
  LClip: TAudioClip;
  LClipBytes: TAudioBytes;
  LClipStart, LClipEnd: Int64;
begin
  AHandedOff := False;
  LExtraHeaders := '';
  LStaticName := '';
  if (ARequest.Method = 'GET') and (AStaticRoot <> '') and
    ((ARequest.Path = '/phone-setup.html') or
     (ARequest.Path = '/phone-ca.cer')) then
  begin
    SendPhoneSetup(ASocket, AStaticRoot, ARequest.Path);
    Exit;
  end;
  { / and /index.html both serve studio.html directly via StaticAssetName with HTTP 200 }
  if (AStaticRoot <> '') and (ARequest.Method = 'GET') then
  begin
    LStaticName := StaticAssetName(ARequest.Path);
  end;
  if LStaticName <> '' then
  begin
    SendStaticAsset(ASocket, AStaticRoot, LStaticName, ARequest.IfNoneMatch,
      AcceptsGzip(ARequest.AcceptEncoding));
    Exit;
  end;
  if (ARequest.Path = '/api/listen-audio') or
    (ARequest.Path = '/api/audio') or
    (ARequest.Path = '/api/studio/library-audio') or
    (ARequest.Path = '/api/studio/clip-audio') or
    (ARequest.Path = '/api/studio/xray-audio') or
    (ARequest.Path = '/api/studio/source-audio') or
    (ARequest.Path = '/api/studio/instrumental-audio') or
    (ARequest.Path = '/api/studio/openmic/audio') then
  begin
    Need((ARequest.Token = AToken) or
      MediaCookieValid(ARequest.Cookie, AToken, ASocket),
      'Missing or invalid media session');
  end
  else if not ((ARequest.Path = '/api/session') and
    (((ARequest.Method = 'POST') and (AAccessKey <> '')) or
    ((ARequest.Method = 'GET') and (AAccessKey = '')))) and
    ((AAccessKey <> '') or AOpenLan) then
  begin
    Need(ARequest.Token = AToken, 'Missing or invalid session token');
  end
  else if (ARequest.Method = 'POST') and
    (ARequest.Path <> '/api/session') then
  begin
    Need(ARequest.Token = AToken, 'Missing or invalid session token');
  end;
  LReport := nil;
  LBody := nil;
  try
    if (ARequest.Method = 'GET') and (ARequest.Path = '/api/session') and
      (AAccessKey = '') then
    begin
      LReport := TJSONObject.Create;
      LReport.Add('version', 1);
      LReport.Add('token', AToken);
      LReport.Add('catalog_id', StudioTextHash('studio-browser-catalog-v1|' +
        IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot))));
      LExtraHeaders := MediaSessionCookie(ASocket, AToken);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/session') and (AAccessKey <> '') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      Need((LBody.Find('access_key') <> nil) and
        (LBody.Strings['access_key'] = AAccessKey),
        'Missing or invalid access key');
      LReport := TJSONObject.Create;
      LReport.Add('version', 1);
      LReport.Add('token', AToken);
      LReport.Add('catalog_id', StudioTextHash('studio-browser-catalog-v1|' +
        IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot))));
      LExtraHeaders := MediaSessionCookie(ASocket, AToken);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/catalog') then
    begin
      LReport := ListLabelCatalog(ACatalogRoot);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/sources') then
    begin
      LReport := ListStudioSources(ACatalogRoot);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/library') then
    begin
      LReport := ListStudioLibrary(ACatalogRoot);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/library-discovery') then
    begin
      LReport := ListStudioLibraryDiscovery(ACatalogRoot);
      EnrichStudioLibraryDiscoveryWithMeta(ACatalogRoot, LReport);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/library-upload') then
    begin
      Need(ARequest.UploadMeta <> '', 'Upload requires X-Pythian-Upload-Meta metadata header');
      LBody := ParseBodyObject(DecodeStringBase64(ARequest.UploadMeta));
      LReport := UploadStudioLibraryWav(ACatalogRoot, GStudioLibraryRoot, LBody, ARequest.Body);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/library-delete') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := DeleteStudioLibraryEntry(ACatalogRoot, GStudioLibraryRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/library-waveform') then
    begin
      LReport := ReadStudioLibraryWaveform(ACatalogRoot, GStudioLibraryRoot,
        QueryInteger(ARequest.Query, 'revision'),
        QueryValue(ARequest.Query, 'entry'), QueryValue(ARequest.Query, 'snapshot'),
        QueryInt64(ARequest.Query, 'start'), QueryInt64(ARequest.Query, 'end'),
        QueryInteger(ARequest.Query, 'bins'));
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/library-audio') then
    begin
      LLibraryPreview := nil;
      LLibraryAudio := OpenStudioLibraryEntryAudio(ACatalogRoot, GStudioLibraryRoot,
        QueryInteger(ARequest.Query, 'revision'),
        QueryValue(ARequest.Query, 'entry'), QueryValue(ARequest.Query, 'snapshot'),
        QueryInt64(ARequest.Query, 'start'), QueryInt64(ARequest.Query, 'end'),
        LLibraryPreview);
      try
        AHandedOff := DispatchListeningMedia(ASocket, LLibraryAudio,
          ARequest.Method, ARequest.Range, ARequest.IfRange,
          LLibraryPreview.Strings['preview_sha256']);
        if AHandedOff then
          LLibraryAudio := nil;
      finally
        LLibraryAudio.Free;
        LLibraryPreview.Free;
      end;
      Exit;
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/clip-audio') then
    begin
      LClipReceipt := nil;
      LMediaStream := OpenStudioClip(ACatalogRoot, QueryValue(ARequest.Query, 'id'),
        '', LClipReceipt, nil, False);
      try
        if QueryValue(ARequest.Query, 'start') = '' then
        begin
          AHandedOff := DispatchListeningMedia(ASocket, LMediaStream,
            ARequest.Method, ARequest.Range, ARequest.IfRange,
            LClipReceipt.Objects['audio'].Strings['sha256'],
            LMediaStream.FileName, LMediaStream.Size);
          if AHandedOff then LMediaStream := nil;
        end
        else
        begin
          LClipStart := QueryInt64(ARequest.Query, 'start');
          LClipEnd := QueryInt64(ARequest.Query, 'end');
          Need((LClipStart >= 0) and (LClipEnd > LClipStart) and
            (LClipEnd <= LClipReceipt.Objects['audio'].Int64s['frames']) and
            (LClipEnd - LClipStart <= MaximumLibraryPreviewFrames) and
            (LClipEnd - LClipStart <= Int64(LClipReceipt.Objects['audio'].Integers['sample_rate']) * 30),
            'Clip preview must fit within thirty seconds of the saved clip');
          LClipReader := TWaveFrameReader.Create(LMediaStream);
          try
            LClip := LClipReader.ReadClip(LClipStart, LClipEnd - LClipStart);
            try LClipBytes := EncodeWavePcm16(LClip) finally LClip.Free end;
          finally LClipReader.Free end;
          LAudio := TMemoryStream.Create;
          try
            LAudio.WriteBuffer(LClipBytes[0], Length(LClipBytes));
            LAudio.Position := 0;
            LHash := Sha256Bytes(LClipBytes);
            AHandedOff := DispatchListeningMedia(ASocket, LAudio,
              ARequest.Method, ARequest.Range, ARequest.IfRange, LHash);
            if AHandedOff then LAudio := nil;
          finally LAudio.Free end;
        end;
      finally
        LMediaStream.Free;
        LClipReceipt.Free;
      end;
      Exit;
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/source-audio') then
    begin
      LHash := QueryValue(ARequest.Query, 'hash');
      LMediaStream := OpenStudioSourceAudio(ACatalogRoot, LHash);
      try
        LText := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) +
          'sources' + PathDelim + LHash + '.wav';
        AHandedOff := DispatchListeningMedia(ASocket, LMediaStream,
          ARequest.Method, ARequest.Range, ARequest.IfRange, LHash,
          LText, LMediaStream.Size);
        if AHandedOff then
        begin
          LMediaStream := nil;
        end;
      finally
        LMediaStream.Free;
      end;
      Exit;
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/instrumental-audio') then
    begin
      LText := QueryValue(ARequest.Query, 'job');
      LMasterId := Trim(QueryValue(ARequest.Query, 'master'));
      LDownloadName := '';
      if QueryValue(ARequest.Query, 'download') = '1' then
        LDownloadName := SafeMasterDownloadFilename(ACatalogRoot, LText, LMasterId);
      if LMasterId <> '' then
        LLibraryAudio := OpenStudioMasterAudio(ACatalogRoot, LText, LMasterId, LHash, LMasterLabel)
      else
      begin
        Need(TryStrToInt(QueryValue(ARequest.Query, 'part'), LIndex), 'Invalid instrumental part');
        LLibraryAudio := OpenStudioInstrumentalAudio(ACatalogRoot, LText, LIndex, LHash);
      end;
      try
        if LLibraryAudio is TFileStream then
        begin
          LText := TFileStream(LLibraryAudio).FileName;
          AHandedOff := DispatchListeningMedia(ASocket, LLibraryAudio,
            ARequest.Method, ARequest.Range, ARequest.IfRange, LHash, LText,
            LLibraryAudio.Size, '', LDownloadName);
        end
        else
          AHandedOff := DispatchListeningMedia(ASocket, LLibraryAudio,
            ARequest.Method, ARequest.Range, ARequest.IfRange, LHash, '', 0, '', LDownloadName);
        if AHandedOff then LLibraryAudio := nil;
      finally
        LLibraryAudio.Free;
      end;
      Exit;
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/openmic/audio') then
    begin
      LLibraryAudio := OpenOpenMicAudioStream(ACatalogRoot,
        QueryValue(ARequest.Query, 'id'),
        QueryValue(ARequest.Query, 'role'),
        StrToIntDef(QueryValue(ARequest.Query, 'take'), 0), LHash);
      try
        if LLibraryAudio is TFileStream then
        begin
          LText := TFileStream(LLibraryAudio).FileName;
          AHandedOff := DispatchListeningMedia(ASocket, LLibraryAudio,
            ARequest.Method, ARequest.Range, ARequest.IfRange, LHash, LText,
            LLibraryAudio.Size, '', '');
        end
        else
          AHandedOff := DispatchListeningMedia(ASocket, LLibraryAudio,
            ARequest.Method, ARequest.Range, ARequest.IfRange, LHash, '', 0, '', '');
        if AHandedOff then LLibraryAudio := nil;
      finally
        LLibraryAudio.Free;
      end;
      Exit;
    end
    else if (ARequest.Method = 'GET') and (ARequest.Path = '/api/studio/saved-clips') then
    begin
      LText := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) + 'studio' + PathDelim + 'jobs' + PathDelim + 'listing-stamp.json';
      LIndex := FileAge(LText);
      if (GClipsCacheJson <> '') and (GClipsCacheRoot = ACatalogRoot) and (GClipsCacheStamp = LIndex) then
      begin
        SendJsonText(ASocket, GClipsCacheJson, '', AcceptsGzip(ARequest.AcceptEncoding));
        Exit;
      end;
      LReport := ListStudioSavedClips(ACatalogRoot);
      GClipsCacheRoot := ACatalogRoot;
      GClipsCacheStamp := LIndex;
      GClipsCacheJson := WriteNativeJSON(LReport, CMaximumJsonResponseBytes);
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/clip-save') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SaveStudioSingleClip(ACatalogRoot, GStudioLibraryRoot, LBody);
      GClipsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/clip-delete') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := DeleteStudioClips(ACatalogRoot, LBody);
      GClipsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/tone-preview') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      if (LowerCase(Trim(LBody.Get('format', ''))) = 'json') or
        LBody.Get('include_metrics', False) then
        LReport := RenderStudioTonePreviewMetrics(ACatalogRoot, LBody)
      else
      begin
        RenderStudioTonePreviewWav(ACatalogRoot, LBody, LClipBytes);
        SetLength(LText, Length(LClipBytes));
        if Length(LClipBytes) > 0 then
          Move(LClipBytes[0], LText[1], Length(LClipBytes));
        SendResponse(ASocket, 200, 'audio/wav', LText);
        Exit;
      end;
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/drum-preview') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      if (LowerCase(Trim(LBody.Get('format', ''))) = 'json') or
        LBody.Get('include_metrics', False) then
        LReport := RenderStudioDrumPreviewMetrics(ACatalogRoot, LBody)
      else
      begin
        RenderStudioDrumPreviewWav(ACatalogRoot, LBody, LClipBytes);
        SetLength(LText, Length(LClipBytes));
        if Length(LClipBytes) > 0 then
          Move(LClipBytes[0], LText[1], Length(LClipBytes));
        SendResponse(ASocket, 200, 'audio/wav', LText);
        Exit;
      end;
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/clip-xray') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LText := Trim(SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_STAGE_ROOT'));
      if LText = '' then
        LText := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) + 'studio' + PathDelim + 'stages';
      LReport := InspectStudioClipXRay(ACatalogRoot, GStudioLibraryRoot, LText, LBody);
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/studio/xray-audio') then
    begin
      LText := Trim(SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_STAGE_ROOT'));
      if LText = '' then
        LText := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) + 'studio' + PathDelim + 'stages';
      LMediaStream := OpenStudioXRayAudio(LText, QueryValue(ARequest.Query, 'hash'),
        QueryValue(ARequest.Query, 'stem'), LHash);
      try
        AHandedOff := DispatchListeningMedia(ASocket, LMediaStream,
          ARequest.Method, ARequest.Range, ARequest.IfRange,
          LHash, LMediaStream.FileName, LMediaStream.Size);
        if AHandedOff then LMediaStream := nil;
      finally
        LMediaStream.Free;
      end;
      Exit;
    end
    else if (ARequest.Method = 'GET') and (ARequest.Path = '/api/studio/styles') then
      LReport := ListStudioStyles(ACatalogRoot)
    else if (ARequest.Method = 'GET') and (ARequest.Path = '/api/studio/style-inspect') then
      LReport := InspectStudioStyle(ACatalogRoot, QueryValue(ARequest.Query, 'id'))
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/style') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SaveStudioStyle(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/style-rename') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := RenameStudioStyle(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and (ARequest.Path = '/api/studio/style-delete') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := DeleteStudioStyle(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/project') then
    begin
      LReport := ReadStudioProject(ACatalogRoot,
        QueryValue(ARequest.Query, 'id'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/project') then
    begin
      LBody := ParseStudioProjectWrite(ARequest.Body);
      LReport := SaveStudioProject(ACatalogRoot, LBody);
      { the immutable draft is already saved. Queue failure must not
        disguise that successful write; the operator can retry clip saving.
        Keep transient job state outside the signed project response. }
      try
        LClipReceipt := QueueStudioProjectClips(ACatalogRoot, LReport);
        LClipReceipt.Free;
      except
        on E: EOutOfMemory do raise;
        on E: Exception do WriteLn(StdErr, 'Clip save queue: ', E.Message);
      end;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/jobs') then
    begin
      LText := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) + 'studio' + PathDelim + 'jobs' + PathDelim + 'listing-stamp.json';
      LIndex := FileAge(LText);
      if (GJobsCacheJson <> '') and (not GJobsCacheHasActive) and
         (GJobsCacheRoot = ACatalogRoot) and (GJobsCacheStamp = LIndex) and
         (LIndex > 0) then
      begin
        SendJsonText(ASocket, GJobsCacheJson, '', AcceptsGzip(ARequest.AcceptEncoding));
        Exit;
      end;
      LReport := ListStudioJobs(ACatalogRoot);
      EnrichStudioJobsWithProvenance(ACatalogRoot, LReport);
      LReport.Add('worker_available', GStudioSupervisor <> nil);
      if GStudioSupervisor <> nil then
      begin
        LReport.Add('worker_error', GStudioSupervisor.LastError);
        LReport.Add('worker_slots', GStudioSupervisor.MaxWorkers);
        LReport.Add('active_workers', GStudioSupervisor.ActiveWorkerCount);
      end
      else
      begin
        LReport.Add('worker_slots', 0);
        LReport.Add('active_workers', 0);
      end;
      GJobsCacheHasActive := False;
      LRows := LReport.Arrays['jobs'];
      for LIndex := 0 to LRows.Count - 1 do
        if (LRows[LIndex].JSONType = jtObject) and
           ((LRows.Objects[LIndex].Get('status', '') = 'running') or
            (LRows.Objects[LIndex].Get('status', '') = 'queued')) then
        begin
          GJobsCacheHasActive := True;
          Break;
        end;
      if not GJobsCacheHasActive then
      begin
        if FileAge(LText) <= 0 then TouchStudioJobsListingStamp(ACatalogRoot);
        GJobsCacheRoot := ACatalogRoot;
        GJobsCacheStamp := FileAge(LText);
        GJobsCacheJson := WriteNativeJSON(LReport, CMaximumJsonResponseBytes);
      end
      else
        GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/job') then
    begin
      LReport := ReadStudioJob(ACatalogRoot, QueryValue(ARequest.Query, 'id'));
      if (LReport <> nil) and (LReport.Get('status', '') = 'failed') then
      begin
        LText := Trim(LReport.Get('error_message', ''));
        if (LText = '') or (Pos(LegacyGenericStudioFailureMessage, LText) = 1) then
        begin
          LText := ReadStudioJobFailureDetail(ACatalogRoot, LReport.Get('job_id', ''));
          if LText <> '' then
          begin
            LReport.Delete('error_message');
            LReport.Add('error_message', LText);
          end;
        end;
      end;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/job-xray') then
    begin
      LReport := ReadStudioJobXRay(ACatalogRoot, QueryValue(ARequest.Query, 'id'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/inpaint-history') then
    begin
      LReport := BuildStudioInpaintHistory(ACatalogRoot, QueryValue(ARequest.Query, 'job'),
        MaxStudioInpaintPreviewCells,
        StrToIntDef(QueryValue(ARequest.Query, 'start_bar'), -1),
        StrToIntDef(QueryValue(ARequest.Query, 'end_bar'), -1));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/inpaint-compare') then
    begin
      LReport := CompareStudioRevisions(ACatalogRoot,
        QueryValue(ARequest.Query, 'a'), QueryValue(ARequest.Query, 'b'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/wfc-graph') then
    begin
      LReport := InspectStudioWfcGraph(ACatalogRoot,
        QueryValue(ARequest.Query, 'job'),
        StrToIntDef(QueryValue(ARequest.Query, 'bar'), -1),
        StrToIntDef(QueryValue(ARequest.Query, 'cell'), -1),
        QueryValue(ARequest.Query, 'role'),
        QueryValue(ARequest.Query, 'pass'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/wfc-evaluate') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := EvaluateStudioWfcEdit(ACatalogRoot,
        LBody.Get('job_id', LBody.Get('parent_job_id', '')), LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/wfc-edit') then
    begin
      Need(GStudioSupervisor <> nil, 'Studio worker is not installed. Stage the worker beside the service.');
      LBody := ParseBodyObject(ARequest.Body);
      LWfcEval := nil;
      LWfcJobReq := nil;
      try
        LWfcJobReq := BuildStudioWfcEditJobRequest(ACatalogRoot,
          LBody.Get('parent_job_id', LBody.Get('job_id', '')), LBody, LWfcEval);
        if LWfcJobReq = nil then
        begin
          if LWfcEval = nil then
            LWfcEval := TJSONObject.Create(['valid', False, 'has_hard_contradiction', True]);
          LWfcEval.Add('last_valid_audition_preserved', True);
          LJsonText := WriteNativeJSON(LWfcEval, CMaximumJsonResponseBytes);
          SendResponse(ASocket, 422, 'application/json; charset=utf-8', LJsonText);
          Exit;
        end;
        LReport := EnqueueStudioJob(ACatalogRoot, LWfcJobReq);
        if LWfcEval <> nil then
        begin
          LReport.Add('evaluation', LWfcEval);
          LWfcEval := nil;
        end;
        GJobsCacheJson := '';
        GStudioSupervisor.Notify;
      finally
        LWfcJobReq.Free;
        LWfcEval.Free;
      end;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/audio-metrics') then
    begin
      LIndex := StrToIntDef(QueryValue(ARequest.Query, 'part'), 6);
      LReport := AnalyzeStudioAudioMetrics(ACatalogRoot,
        QueryValue(ARequest.Query, 'job'), LIndex,
        StrToFloatDef(QueryValue(ARequest.Query, 'start'), 0.0),
        StrToFloatDef(QueryValue(ARequest.Query, 'end'), 0.0),
        QueryValue(ARequest.Query, 'master'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/wav-pattern-audit') then
    begin
      LIndex := StrToIntDef(QueryValue(ARequest.Query, 'part'), 6);
      LReport := AnalyzeStudioWavPatternAudit(ACatalogRoot,
        QueryValue(ARequest.Query, 'job'), LIndex,
        QueryValue(ARequest.Query, 'master'),
        StrToFloatDef(QueryValue(ARequest.Query, 'window'), 16.0),
        QueryValue(ARequest.Query, 'timeline') <> '0');
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/wav-compare') then
    begin
      LIndex := StrToIntDef(QueryValue(ARequest.Query, 'part'), 6);
      LReport := CompareStudioWavPatterns(ACatalogRoot,
        QueryValue(ARequest.Query, 'a'),
        QueryValue(ARequest.Query, 'b'), LIndex,
        QueryValue(ARequest.Query, 'master_a'),
        QueryValue(ARequest.Query, 'master_b'),
        StrToFloatDef(QueryValue(ARequest.Query, 'window'), 30.0));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/score-audit') then
    begin
      LReport := AnalyzeStudioScoreAudit(ACatalogRoot,
        QueryValue(ARequest.Query, 'job'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/style-fidelity') then
    begin
      LReport := AnalyzeStudioStyleFidelity(ACatalogRoot,
        QueryValue(ARequest.Query, 'job'));
    end
    else if ((ARequest.Method = 'GET') or (ARequest.Method = 'POST')) and
      (ARequest.Path = '/api/studio/vocal-blueprint') then
    begin
      if ARequest.Method = 'POST' then
      begin
        LBody := ParseBodyObject(ARequest.Body);
        LReport := ExportStudioVocalBlueprint(ACatalogRoot,
          Trim(LBody.Get('job_id', '')),
          Trim(LBody.Get('format', 'both')),
          Trim(LBody.Get('output_dir', '')),
          LBody.Get('include_chords', True));
      end
      else
        LReport := ExportStudioVocalBlueprint(ACatalogRoot,
          QueryValue(ARequest.Query, 'job'),
          QueryValue(ARequest.Query, 'format'),
          QueryValue(ARequest.Query, 'output_dir'),
          QueryValue(ARequest.Query, 'include_chords') <> '0');
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/vocal-import-master') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := ImportAndMasterStudioVocalStem(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/instruments') then
    begin
      LReport := BuildStudioInstrumentsAndRigsCatalog(
        QueryValue(ARequest.Query, 'role'),
        QueryValue(ARequest.Query, 'q'),
        QueryValue(ARequest.Query, 'physical') = '1');
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/collab/status') then
    begin
      LReport := GetStudioCollabStatus(ACatalogRoot);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/config') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SaveStudioCollabConfig(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/collab/reviews') then
    begin
      LReport := ListStudioCollabReviews(ACatalogRoot,
        QueryValue(ARequest.Query, 'state'),
        QueryValue(ARequest.Query, 'producer'),
        QueryValue(ARequest.Query, 'reviewer'),
        QueryValue(ARequest.Query, 'operation'),
        StrToIntDef(QueryValue(ARequest.Query, 'limit'), 50),
        StrToIntDef(QueryValue(ARequest.Query, 'offset'), 0));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/collab/review') then
    begin
      LReport := GetStudioCollabReview(ACatalogRoot,
        QueryValue(ARequest.Query, 'id'),
        QueryValue(ARequest.Query, 'agent_id'),
        QueryValue(ARequest.Query, 'role'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/submit') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := CreateStudioCollabReview(ACatalogRoot,
        LBody.Get('producer_agent_id', 'producer-agent'),
        LBody.Get('operation', 'generate'),
        LBody.Get('title', 'Produced Studio Artifact'),
        TJSONObject(LBody.Find('artifact_summary')),
        TJSONObject(LBody.Find('locked_output')),
        LBody.Get('timeout_minutes', 0.0));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/pull') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := PullStudioCollabPending(ACatalogRoot,
        LBody.Get('agent_id', LBody.Get('reviewer_agent_id', 'collaborator-agent')),
        LBody.Get('claim', True),
        LBody.Get('operation', ''),
        LBody.Get('review_id', ''));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/comment') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := AddStudioCollabComment(ACatalogRoot, LBody.Get('review_id', ''), LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/close') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := CloseStudioCollabReview(ACatalogRoot, LBody.Get('review_id', ''), LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/collab/release') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := ReleaseStudioCollabLock(ACatalogRoot, LBody.Get('review_id', ''), LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/openmic/sessions') then
    begin
      LReport := ListOpenMicSessions(ACatalogRoot);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/create') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := CreateOpenMicSession(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/openmic/session') then
    begin
      LReport := GetOpenMicSession(ACatalogRoot, QueryValue(ARequest.Query, 'id'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/update') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := UpdateOpenMicSession(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/mic') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SetOpenMicStageMic(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/join') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := JoinOpenMicSession(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/ready') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SetOpenMicParticipantReady(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/openmic/references') then
    begin
      LReport := InspectOpenMicReferences(ACatalogRoot, QueryValue(ARequest.Query, 'id'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/part') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SubmitOpenMicPart(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/openmic/part') then
    begin
      LReport := GetOpenMicPartScore(ACatalogRoot,
        QueryValue(ARequest.Query, 'id'),
        QueryValue(ARequest.Query, 'role'),
        StrToIntDef(QueryValue(ARequest.Query, 'take'), 0));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/mix') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := UpdateOpenMicMixControl(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/vocal-fx') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SetOpenMicVocalFx(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/audit') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := AuditOpenMicSessionAudio(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/note') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := PostOpenMicFeedNote(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/request-publish') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := RequestOpenMicPublish(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/openmic/publish') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      if LBody.Get('sync', False) then
      begin
        LReport := PublishOpenMicSessionToStage(ACatalogRoot, LBody);
        GJobsCacheJson := '';
      end
      else
        LReport := StartOpenMicPublishAsync(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/masters') then
    begin
      LReport := ListStudioJobMasters(ACatalogRoot, QueryValue(ARequest.Query, 'job'));
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/master') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := StartStudioMasterTask(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/master-status') then
    begin
      LReport := ReadStudioMasterTask(QueryValue(ARequest.Query, 'task'));
      if (LReport <> nil) and (LReport.Get('status', '') = 'completed') then
        GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/master-default') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SetStudioJobDefaultMaster(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/master-delete') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := DeleteStudioJobMaster(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/master-rename') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := RenameStudioJobMaster(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/job-meta') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SaveStudioJobMeta(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/job-delete') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := DeleteStudioJobs(ACatalogRoot, LBody);
      GJobsCacheJson := '';
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/studio/albums') then
    begin
      LReport := ReadStudioAlbums(ACatalogRoot);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/albums') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := SaveStudioAlbums(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/preflight') then
    begin
      LBody := ParseStudioJobWrite(ARequest.Body);
      LReport := PrepareStudioJob(ACatalogRoot, LBody);
      LReport.Add('worker_available', GStudioSupervisor <> nil);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/job') then
    begin
      Need(GStudioSupervisor <> nil, 'Studio worker is not installed. Stage the worker beside the service.');
      LBody := ParseStudioJobWrite(ARequest.Body);
      LReport := EnqueueStudioJob(ACatalogRoot, LBody);
      GJobsCacheJson := '';
      GStudioSupervisor.Notify;
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/studio/cancel') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      Need((LBody.Count = 1) and (LBody.Find('job_id') <> nil) and
        (LBody.Find('job_id').JSONType = jtString), 'Cancel requires a job identity');
      LReport := CancelStudioJob(ACatalogRoot, LBody.Strings['job_id']);
      GJobsCacheJson := '';
      if GStudioSupervisor <> nil then
      begin
        GStudioSupervisor.Notify;
      end;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/inbox') then
    begin
      LReport := ReadPreparedLabelInbox(AInboxRoot);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/review-queue') then
    begin
      LReport := ReadReviewQueue(ACatalogRoot);
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/listen-performance') then
    begin
      LReport := ReadListeningPerformance(ACatalogRoot,
        QueryValue(ARequest.Query, 'request'), QueryValue(ARequest.Query, 'asset'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/listen-references') then
    begin
      LReport := ReadListeningSourceReferences(ACatalogRoot,
        QueryValue(ARequest.Query, 'request'), QueryValue(ARequest.Query, 'asset'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/listen-queue') then
    begin
      LReport := ReadListeningQueue(ACatalogRoot);
      ProjectListeningExperiments(LReport);
      LReport.Integers['waiting_count'] := LReport.Arrays['items'].Count;
      LReport.Integers['completed_count'] := LReport.Arrays['completed'].Count;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/proposals') then
    begin
      LHash := QueryValue(ARequest.Query, 'hash');
      LTrack := ReadCatalogTrack(ACatalogRoot, LHash);
      try
        Need(CatalogProposalsUnlocked(ACatalogRoot, LTrack),
          'Evaluation proposals require blind review');
      finally
        LTrack.Free;
      end;
      LReport := ReadCatalogBeatProposals(ACatalogRoot, LHash,
        QueryInt64(ARequest.Query, 'start'),
        QueryInt64(ARequest.Query, 'end'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/waveform') then
    begin
      LReport := CatalogWaveformRegion(ACatalogRoot,
        QueryValue(ARequest.Query, 'hash'),
        QueryInt64(ARequest.Query, 'start'),
        QueryInt64(ARequest.Query, 'end'),
        QueryInteger(ARequest.Query, 'bins'),
        QueryValue(ARequest.Query, 'sampled') = '1');
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/current') then
    begin
      LReport := ReadCatalogCurrentLabels(ACatalogRoot,
        QueryValue(ARequest.Query, 'hash'),
        QueryInt64(ARequest.Query, 'start'),
        QueryInt64(ARequest.Query, 'end'),
        QueryInteger(ARequest.Query, 'count'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/history') then
    begin
      LReport := ReadCatalogReviewHistory(ACatalogRoot,
        QueryValue(ARequest.Query, 'hash'),
        QueryInteger(ARequest.Query, 'first'),
        QueryInteger(ARequest.Query, 'count'));
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/export') then
    begin
      LReport := BuildReviewedCatalogPacket(ACatalogRoot);
      LJsonText := LReport.AsJSON + LineEnding;
      Need(Length(LJsonText) <= CMaximumReviewedExportBytes,
        'Reviewed export exceeds HTTP packet bound');
      SendResponse(ASocket, 200, 'application/json; charset=utf-8', LJsonText);
      Exit;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/audio') then
    begin
      LAudio := TMemoryStream.Create;
      try
        LHash := QueryValue(ARequest.Query, 'hash');
        WriteCatalogAudioRegion(ACatalogRoot, LHash,
          QueryInt64(ARequest.Query, 'start'),
          QueryInt64(ARequest.Query, 'end'), LAudio);
        SendStreamResponse(ASocket, LAudio, 'audio/wav');
        WriteLn(StdErr, 'HTTP audio served bytes=', LAudio.Size);
        Flush(StdErr);
      finally
        LAudio.Free;
      end;
      Exit;
    end
    else if ((ARequest.Method = 'GET') or
      (ARequest.Method = 'HEAD')) and
      (ARequest.Path = '/api/listen-audio') then
    begin
      LAsset := ResolveListeningAsset(ACatalogRoot,
        QueryValue(ARequest.Query, 'request'),
        QueryValue(ARequest.Query, 'asset'));
      try
        if LAsset.Strings['request_sha256'] <>
          QueryValue(ARequest.Query, 'packet') then
        begin
          SendResponse(ASocket, 409, 'text/plain; charset=utf-8',
            'Listening request changed'#10);
          Exit;
        end;
        LMediaStream := TFileStream.Create(LAsset.Strings['path'],
          fmOpenRead or fmShareDenyWrite);
        try
          Need(LMediaStream.Size = LAsset.Int64s['bytes'],
            'Listening asset changed after verification');
          AHandedOff := DispatchListeningMedia(ASocket, LMediaStream,
            ARequest.Method, ARequest.Range, ARequest.IfRange,
            LAsset.Strings['sha256'], LAsset.Strings['path'],
            LAsset.Int64s['bytes']);
          if AHandedOff then
            LMediaStream := nil;
        finally
          LMediaStream.Free;
        end;
      finally
        LAsset.Free;
      end;
      Exit;
    end
    else if (ARequest.Method = 'GET') and
      (ARequest.Path = '/api/cue') then
    begin
      LAudio := TMemoryStream.Create;
      try
        WriteCatalogBeatCueRegion(ACatalogRoot,
          QueryValue(ARequest.Query, 'hash'),
          QueryInt64(ARequest.Query, 'start'),
          QueryInt64(ARequest.Query, 'end'),
          QueryInteger(ARequest.Query, 'candidate'), LAudio);
        SendStreamResponse(ASocket, LAudio, 'audio/wav');
      finally
        LAudio.Free;
      end;
      Exit;
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/import') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      Need(LBody.Count = 0, 'Import request body must be empty object');
      LReport := ImportLabelInbox(AInboxRoot, ACatalogRoot);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/import-reviewed') then
    begin
      LReport := ReplayReviewedCatalogText(ACatalogRoot, ARequest.Body);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/review') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LReport := CommitCatalogReview(ACatalogRoot, LBody);
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/listen-review') then
    begin
      AHandedOff := DispatchListeningReview(ASocket, ACatalogRoot,
        ARequest.Body);
      Exit;
    end
    else if (ARequest.Method = 'POST') and
      (ARequest.Path = '/api/propose-beats') then
    begin
      LBody := ParseBodyObject(ARequest.Body);
      LHash := LBody.Strings['source_sha256'];
      LTrack := ReadCatalogTrack(ACatalogRoot, LHash);
      try
        Need(CatalogProposalsUnlocked(ACatalogRoot, LTrack),
          'Evaluation proposals require blind review');
      finally
        LTrack.Free;
      end;
      LReport := PublishCatalogBeatProposals(ACatalogRoot, LHash,
        LBody.Int64s['start_frame'], LBody.Int64s['end_frame']);
    end
    else
    begin
      SendResponse(ASocket, 404, 'text/plain; charset=utf-8',
        'Not Found'#10);
      Exit;
    end;
    SendJson(ASocket, LReport, LExtraHeaders, AcceptsGzip(ARequest.AcceptEncoding));
  finally
    LBody.Free;
    LReport.Free;
  end;
end;

procedure HandleClient(const ASocket, APort: Integer;
  const AInboxRoot, ACatalogRoot, AStaticRoot, ABindAddress, AToken,
    AAccessKey: String; const AOpenLan: Boolean;
  out AHandedOff: Boolean);
var
  LRequest: TCatalogHttpRequest;
  LStatus: Integer;
  LFailure: String;
begin
  AHandedOff := False;
  SetClientTimeouts(ASocket);
  AcceptTransport(ASocket, GPhoneHttpsOrigin <> '', CReceiveDeadlineMs);
  LStatus := ReadRequest(ASocket, APort, ABindAddress, AToken,
    LRequest, LFailure);
  if LStatus <> 200 then
  begin
    WriteLn(StdErr, 'HTTP request rejected status=', LStatus,
      ' path=', LRequest.Path, ' reason=', LFailure);
    Flush(StdErr);
    if LStatus = 400 then
    begin
      SendResponse(ASocket, LStatus, 'text/plain; charset=utf-8',
        StatusReason(LStatus) + ': ' + LFailure + #10);
    end
    else
    begin
      SendResponse(ASocket, LStatus, 'text/plain; charset=utf-8',
        StatusReason(LStatus) + #10);
    end;
    Exit;
  end;
  try
    HandleRoute(ASocket, LRequest, AInboxRoot, ACatalogRoot,
      AStaticRoot, AToken, AAccessKey, AOpenLan, AHandedOff);
  except
    on LError: Exception do
    begin
      if (LError is EStudioConflict) or (LError is EOpenMicStageLocked) or
        (Pos('revision conflict', LowerCase(LError.Message)) > 0) then
      begin
        LStatus := 409;
      end
      else if (LError is EOpenMicForbidden) or
        (Pos('session token', LowerCase(LError.Message)) > 0) or
        (Pos('media session', LowerCase(LError.Message)) > 0) or
        (Pos('access key', LowerCase(LError.Message)) > 0) or
        (Pos('evaluation proposals', LowerCase(LError.Message)) > 0) then
      begin
        LStatus := 403;
      end
      else if (LError is EOpenMicNotFound) or
        (Pos('stored proposal packet does not exist',
          LowerCase(LError.Message)) > 0) then
      begin
        LStatus := 404;
      end
      else if (Pos('listening request is not published',
        LowerCase(LError.Message)) > 0) or
        (Pos('asset is not declared', LowerCase(LError.Message)) > 0) then
      begin
        LStatus := 404;
      end
      else if LError is EReviewQueue then
      begin
        SendResponse(ASocket, 422, 'text/plain; charset=utf-8',
          LError.Message + #10);
        Exit;
      end
      else if LError is EAudio then
      begin
        LStatus := 422;
      end
      else
      begin
        LStatus := 500;
        WriteLn(StdErr, 'HTTP request failure: ', LError.ClassName,
          ': ', LError.Message);
      end;
      WriteLn(StdErr, 'HTTP route error status=', LStatus,
        ' path=', LRequest.Path, ' reason=', LError.ClassName, ': ', LError.Message);
      Flush(StdErr);
      if (LRequest.Path = '/api/listen-review') or
        (LRequest.Path = '/api/listen-audio') or
        ((Pos('/api/studio/', LRequest.Path) = 1) and
         (LError is EAudio)) then
        SendResponse(ASocket, LStatus, 'text/plain; charset=utf-8',
          StatusReason(LStatus) + ': ' +
          Copy(StringReplace(StringReplace(LError.Message, #13, ' ',
            [rfReplaceAll]), #10, ' ', [rfReplaceAll]), 1, 240) + #10)
      else
        SendResponse(ASocket, LStatus, 'text/plain; charset=utf-8',
          StatusReason(LStatus) + #10);
    end;
  end;
end;

function ValidBindAddress(const AAddress: String): Boolean;
var
  LParts: TStringList;
  LValues: array[0..3] of Integer;
  LIndex: Integer;
begin
  Result := False;
  LParts := TStringList.Create;
  try
    LParts.StrictDelimiter := True;
    LParts.Delimiter := '.';
    LParts.DelimitedText := AAddress;
    if LParts.Count <> 4 then
    begin
      Exit;
    end;
    for LIndex := 0 to 3 do
    begin
      if (LParts[LIndex] = '') or
        not TryStrToInt(LParts[LIndex], LValues[LIndex]) or
        (LValues[LIndex] < 0) or (LValues[LIndex] > 255) or
        (IntToStr(LValues[LIndex]) <> LParts[LIndex]) then
      begin
        Exit;
      end;
    end;
    Result := ((LValues[0] = 127) and (LValues[1] = 0) and
      (LValues[2] = 0) and (LValues[3] = 1)) or
      (LValues[0] = 10) or
      ((LValues[0] = 172) and (LValues[1] >= 16) and
      (LValues[1] <= 31)) or
      ((LValues[0] = 192) and (LValues[1] = 168));
  finally
    LParts.Free;
  end;
end;

procedure RestrictLanKeyFile(const APath: String);
{$IFDEF MSWINDOWS}
var
  LDescriptor: Pointer;
  LPath: WideString;
  LSddl: WideString;
begin
  LDescriptor := nil;
  LSddl := 'D:P(A;;FA;;;SY)(A;;FA;;;OW)';
  Need(DecodeKeyFileDacl(PWideChar(LSddl), 1, LDescriptor, nil),
    'Could not build LAN key file permissions');
  try
    LPath := UTF8Decode(APath);
    Need(ApplyKeyFileDacl(PWideChar(LPath), DACL_SECURITY_INFORMATION,
      LDescriptor), 'Could not restrict LAN key file permissions');
  finally
    LocalFree(HLOCAL(LDescriptor));
  end;
end;
{$ELSE}
begin
  Need(fpChmod(PChar(APath), &600) = 0,
    'Could not restrict LAN key file permissions');
end;
{$ENDIF}

function PersistentLanAccessKey(const ACatalogRoot: String): String;
var
  LPath: String;
  LStream: TFileStream;
  LGuid: TGUID;
begin
  LPath := IncludeTrailingPathDelimiter(ACatalogRoot) + '.access-key';
  if FileExists(LPath) then
  begin
    RestrictLanKeyFile(LPath);
    LStream := TFileStream.Create(LPath, fmOpenRead or fmShareDenyWrite);
    try
      Need((LStream.Size >= 16) and (LStream.Size <= 256),
        'Invalid saved LAN access key length');
      SetLength(Result, Integer(LStream.Size));
      LStream.ReadBuffer(Result[1], Length(Result));
    finally
      LStream.Free;
    end;
    while (Result <> '') and (Result[Length(Result)] in [#10, #13]) do
    begin
      SetLength(Result, Length(Result) - 1);
    end;
    Need(Length(Result) >= 16, 'Invalid saved LAN access key length');
    Exit;
  end;

  Result := SysUtils.GetEnvironmentVariable('PYTHIAN_CATALOG_ACCESS_KEY');
  if Result = '' then
  begin
    Need(CreateGUID(LGuid) = 0, 'Could not create LAN access key');
    Result := GUIDToString(LGuid);
    Need(CreateGUID(LGuid) = 0, 'Could not create LAN access key');
    Result := Result + GUIDToString(LGuid);
  end;
  Need((Length(Result) >= 16) and (Length(Result) <= 256),
    'LAN access key must have 16..256 characters');
  LStream := TFileStream.Create(LPath, fmCreate or fmShareExclusive);
  try
    // Restrict the empty file before any secret bytes reach disk.
  finally
    LStream.Free;
  end;
  try
    RestrictLanKeyFile(LPath);
  except
    SysUtils.DeleteFile(LPath);
    raise;
  end;
  LStream := TFileStream.Create(LPath, fmOpenWrite or fmShareExclusive);
  try
    LStream.WriteBuffer(Result[1], Length(Result));
  finally
    LStream.Free;
  end;
  WriteLn('LAN access key saved in ', LPath,
    '; enter it once per trusted browser origin.');
end;

function ReadyCatalogClient(const APrimary, ALoopback: Integer;
  var APending: TPendingCatalogClients; out AListener: Integer): Integer;
var
  LSet: TFDSet;
  LWait: TTimeVal;
  LReady, LHighest, I, LSlot, LClient: Integer;
  LNow: QWord;

  procedure IncludeSocket(const ASocket: Integer);
  begin
    if ASocket < 0 then Exit;
    LHighest := Math.Max(LHighest, ASocket);
    {$IFDEF MSWINDOWS}FD_SET(ASocket, LSet);{$ELSE}fpFD_SET(ASocket, LSet);{$ENDIF}
  end;

  function IsReady(const ASocket: Integer): Boolean;
  begin
    if ASocket < 0 then Exit(False);
    {$IFDEF MSWINDOWS}Result := FD_ISSET(ASocket, LSet);
    {$ELSE}Result := fpFD_ISSET(ASocket, LSet) <> 0;{$ENDIF}
  end;
begin
  { browsers reserve connections before sending bytes. Keep these
    bounded raw sockets outside TLS/routing until readable; one idle preconnect
    must not serialize a five-second wait ahead of every page/API request. }
  while True do
  begin
    {$IFDEF MSWINDOWS}FD_ZERO(LSet);{$ELSE}fpFD_ZERO(LSet);{$ENDIF}
    LHighest := APrimary;
    IncludeSocket(APrimary); IncludeSocket(ALoopback);
    for I := 0 to High(APending) do IncludeSocket(APending[I].Socket);
    LWait.tv_sec := 0; LWait.tv_usec := 200000;
    {$IFDEF MSWINDOWS}LReady := WinSock2.select(0, @LSet, nil, nil, @LWait);
    {$ELSE}LReady := fpSelect(LHighest + 1, @LSet, nil, nil, @LWait);{$ENDIF}
    Need(LReady >= 0, 'Catalog listener readiness failed');
    LNow := GetTickCount64;
    for I := 0 to High(APending) do
      if APending[I].Socket >= 0 then
      begin
        if (LReady > 0) and IsReady(APending[I].Socket) then
        begin
          Result := APending[I].Socket; AListener := APending[I].Listener;
          APending[I].Socket := -1;
          Exit;
        end;
        if LNow - APending[I].AcceptedAt >= CReceiveDeadlineMs then
        begin CloseSocket(APending[I].Socket); APending[I].Socket := -1 end;
      end;
    if LReady = 0 then Continue;
    AListener := -1;
    if IsReady(ALoopback) then AListener := ALoopback
    else if IsReady(APrimary) then AListener := APrimary;
    if AListener < 0 then Continue;
    LClient := fpAccept(AListener, nil, nil);
    Need(LClient >= 0, 'HTTP listener accept failed');
    LSlot := -1;
    for I := 0 to High(APending) do
      if APending[I].Socket < 0 then begin LSlot := I; Break end;
    if LSlot < 0 then
    begin
      LSlot := 0;
      for I := 1 to High(APending) do
        if APending[I].AcceptedAt < APending[LSlot].AcceptedAt then LSlot := I;
      CloseSocket(APending[LSlot].Socket);
    end;
    APending[LSlot].Socket := LClient;
    APending[LSlot].Listener := AListener;
    APending[LSlot].AcceptedAt := LNow;
  end;
end;

procedure RunCatalogHttp(const AInboxRoot, ACatalogRoot,
  ABindAddress: String; const APort, AMaximumRequests: Integer;
  const AStaticRoot: String; const AOpenLan: Boolean);
var
  LListener: Integer;
  LLoopback: Integer;
  LReadyListener: Integer;
  LClient: Integer;
  LPending: TPendingCatalogClients;
  LIndex: Integer;
  LAddress: TInetSockAddr;
  LCount: Integer;
  LGuid: TGUID;
  LToken: String;
  LAccessKey: String;
  LHandedOff: Boolean;
  LWorkerPath: String;
  LLibraryRoot: String;
  LTlsThumbprint: String;
begin
  for LIndex := 0 to High(LPending) do LPending[LIndex].Socket := -1;
  Need(ValidBindAddress(ABindAddress),
    'Bind address must be loopback or a private LAN IPv4 address');
  Need((not AOpenLan) or (ABindAddress <> '127.0.0.1'),
    'Open LAN mode requires an explicit private LAN IPv4 bind address');
  Need((APort > 0) and (APort <= 65535), 'Invalid HTTP port');
  Need(AMaximumRequests >= 0, 'Invalid maximum HTTP request count');
  Need(DirectoryExists(AInboxRoot) and
    FileExists(IncludeTrailingPathDelimiter(AInboxRoot) + 'manifest.json'),
    'Configured inbox manifest does not exist');
  Need(DirectoryExists(IncludeTrailingPathDelimiter(ACatalogRoot) + 'tracks'),
    'Configured catalog does not exist');
  if AStaticRoot <> '' then
  begin
    Need(DirectoryExists(AStaticRoot) and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'index.html') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'app.js') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'style.css') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'listen.html') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'listen.js') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'listen.css') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'studio.html') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'studio.js') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'studio.css') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'workspace-nav.css') and
      FileExists(IncludeTrailingPathDelimiter(AStaticRoot) + 'phone-setup.html'),
      'Configured browser assets are incomplete');
  end;
  Need(CreateGUID(LGuid) = 0, 'Could not create HTTP session token');
  LToken := GUIDToString(LGuid);
  LListener := fpSocket(AF_INET, SOCK_STREAM, 0);
  LLoopback := -1;
  Need(LListener >= 0, 'Could not create HTTP listener');
  try
    LTlsThumbprint := SysUtils.GetEnvironmentVariable('PYTHIAN_TLS_THUMBPRINT');
    ConfigureTransportTls(LTlsThumbprint);
    ConfigurePhoneSetup(LTlsThumbprint, ABindAddress, APort);
    FillChar(LAddress, SizeOf(LAddress), 0);
    LAddress.sin_family := AF_INET;
    LAddress.sin_port := htons(Word(APort));
    LAddress.sin_addr := StrToNetAddr(ABindAddress);
    Need(fpBind(LListener, @LAddress, SizeOf(LAddress)) = 0,
      'Could not bind catalog HTTP listener');
    LAccessKey := '';
    if (ABindAddress <> '127.0.0.1') and not AOpenLan then
    begin
      LAccessKey := PersistentLanAccessKey(ACatalogRoot);
    end;
    Need(fpListen(LListener, 32) = 0, 'Could not listen on catalog address');
    if (ABindAddress <> '127.0.0.1') and (AStaticRoot <> '') then
    begin
      LLoopback := fpSocket(AF_INET, SOCK_STREAM, 0);
      Need(LLoopback >= 0, 'Could not create local Studio listener');
      LAddress.sin_addr := StrToNetAddr('127.0.0.1');
      Need(fpBind(LLoopback, @LAddress, SizeOf(LAddress)) = 0,
        'Could not bind local Studio address');
      Need(fpListen(LLoopback, 32) = 0, 'Could not listen on local Studio address');
      WriteLn('Pythian local Studio: http://127.0.0.1:', APort, '/studio.html');
    end;
    LWorkerPath := SysUtils.GetEnvironmentVariable('PYTHIAN_STUDIO_WORKER');
    if LWorkerPath = '' then
    begin
      LWorkerPath := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0)))) +
        'pythian.studio.worker' {$IFDEF MSWINDOWS} + '.exe' {$ENDIF};
    end;
    LLibraryRoot := SysUtils.GetEnvironmentVariable('PYTHIAN_AUDIO_LIBRARY');
    if LLibraryRoot = '' then
    begin
      LLibraryRoot := ExpandFileName('local-audio');
    end;
    GStudioLibraryRoot := ExpandFileName(LLibraryRoot);
    if FileExists(LWorkerPath) then
    begin
      GStudioSupervisor := TStudioJobSupervisor.Create(ACatalogRoot, LLibraryRoot, LWorkerPath);
    end;
    WriteLn('Pythian catalog API: http://', ABindAddress, ':',
      APort, '/api/session');
    if GPhoneHttpsOrigin <> '' then
      WriteLn('Pythian phone microphone: ', GPhoneHttpsOrigin, '/phone-setup.html');
    Flush(Output);
    LCount := 0;
    while (AMaximumRequests = 0) or (LCount < AMaximumRequests) do
    begin
      LClient := ReadyCatalogClient(LListener, LLoopback, LPending, LReadyListener);
      LHandedOff := False;
      try
        try
          if LReadyListener = LLoopback then
          begin
            HandleClient(LClient, APort, AInboxRoot, ACatalogRoot,
              AStaticRoot, '127.0.0.1', LToken, '', False, LHandedOff);
          end
          else
          begin
            HandleClient(LClient, APort, AInboxRoot, ACatalogRoot,
              AStaticRoot, ABindAddress, LToken, LAccessKey, AOpenLan, LHandedOff);
          end;
        except
          on LError: Exception do
          begin
            WriteLn(StdErr, 'HTTP connection closed: ', LError.Message);
            Flush(StdErr);
          end;
        end;
      finally
        if not LHandedOff then
          TransportClose(LClient);
      end;
      Inc(LCount);
    end;
  finally
    for LIndex := 0 to High(LPending) do
      if LPending[LIndex].Socket >= 0 then CloseSocket(LPending[LIndex].Socket);
    FreeAndNil(GStudioSupervisor);
    CloseSocket(LListener);
    if LLoopback >= 0 then
    begin
      CloseSocket(LLoopback);
    end;
  end;
end;

finalization
  while InterlockedCompareExchange(GActiveReviewWorkers, 0, 0) <> 0 do
    Sleep(10);

end.
