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
unit pythian.tools.studio.mcp.client;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  SysUtils,
  fpjson;

type
  { Pure-Pascal HTTP client for Pythian Studio's local/LAN catalog server:
    - Automatically acquires and refreshes X-Pythian-Token via /api/session
      (supports both open LAN and keyed LAN via access_key).
    - Zero-token local audio upload and safe URL download (curl + optional
      ffmpeg WAV transcode via argument-array TProcess, never shell-eval'd). }
  TStudioHttpClient = class
  private
    FBaseUrl: String;
    FAccessKey: String;
    FToken: String;
    FTempRoot: String;
    FSeq: Int64;
    function NormalizeUrl(const AUrl: String): String;
    function FullUrl(const APath: String): String;
    procedure EnsureSessionToken;
    function RawRequest(const AMethod, APath, AContentType, ABody: String;
      const AExtraHeaderName, AExtraHeaderValue: String;
      out AStatusCode: Integer; out AResponseBytes: RawByteString;
      const ARetryAuth: Boolean = True): Boolean;
    function ParseJsonResponse(const APath: String; const AStatus: Integer;
      const ABytes: RawByteString): TJSONObject;
    function HasWavHeader(const APath: String): Boolean;
    function FindExeOnPath(const AExeName: String): String;
    function RunProcessArgs(const AExe: String; const AArgs: array of String;
      out AErrText: String): Boolean;
    function ConvertToWav16(const ASrcPath, ADstWavPath: String;
      out AErrText: String): Boolean;
    function NextTempFile(const AExt: String): String;
  public
    constructor Create(const ABaseUrl: String; const AAccessKey: String = '';
      const ATempRoot: String = '');
    function GetJson(const APath: String): TJSONObject;
    function PostJson(const APath: String; const ABody: TJSONObject): TJSONObject;
    function PostTonePreviewMetrics(const ABody: TJSONObject): TJSONObject;
    function UploadWavStream(const AMeta: TJSONObject; const AWavPath: String): TJSONObject;
    function ImportLocalAudioFile(const ALocalPath, ATitle, ACollection,
      AArtist, ATags, ALicense, ANotes: String): TJSONObject;
    function ImportAudioFromUrl(const AUrl, ATitle, ACollection,
      AArtist, ATags, ALicense, ANotes: String;
      const AMaxSizeMb: Integer = 64): TJSONObject;
    property BaseUrl: String read FBaseUrl;
    property Token: String read FToken;
  end;

function UrlEncodeParam(const S: String): String;

implementation

uses
  StrUtils,
  Math,
  base64,
  process,
  fphttpclient,
  jsonparser,
  pythian.audio,
  pythian.hash,
  pythian.wave.read,
  pythian.tools.json;

function UrlEncodeParam(const S: String): String;
const
  CHex: array[0..15] of Char = '0123456789ABCDEF';
var
  I: Integer;
  B: Byte;
  U: UTF8String;
begin
  Result := '';
  U := UTF8String(S);
  for I := 1 to Length(U) do
  begin
    B := Ord(U[I]);
    if ((B >= Ord('A')) and (B <= Ord('Z'))) or
       ((B >= Ord('a')) and (B <= Ord('z'))) or
       ((B >= Ord('0')) and (B <= Ord('9'))) or
       (B = Ord('-')) or (B = Ord('_')) or (B = Ord('.')) or (B = Ord('~')) then
      Result := Result + Char(B)
    else
      Result := Result + '%' + CHex[B shr 4] + CHex[B and 15];
  end;
end;

constructor TStudioHttpClient.Create(const ABaseUrl, AAccessKey, ATempRoot: String);
begin
  inherited Create;
  FBaseUrl := NormalizeUrl(ABaseUrl);
  FAccessKey := Trim(AAccessKey);
  FToken := '';
  FSeq := 0;
  if Trim(ATempRoot) <> '' then
    FTempRoot := ExcludeTrailingPathDelimiter(ExpandFileName(ATempRoot))
  else
  begin
    FTempRoot := ExcludeTrailingPathDelimiter(GetTempDir(False)) + PathDelim + 'pythian-mcp-tmp';
  end;
end;

function TStudioHttpClient.NormalizeUrl(const AUrl: String): String;
begin
  Result := Trim(AUrl);
  if Result = '' then Result := 'http://127.0.0.1:18097';
  while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

function TStudioHttpClient.FullUrl(const APath: String): String;
begin
  if (Length(APath) > 0) and (APath[1] = '/') then
    Result := FBaseUrl + APath
  else
    Result := FBaseUrl + '/' + APath;
end;

function TStudioHttpClient.NextTempFile(const AExt: String): String;
begin
  if not DirectoryExists(FTempRoot) then
    ForceDirectories(FTempRoot);
  Inc(FSeq);
  Result := FTempRoot + PathDelim + 'mcp-' + IntToStr(GetProcessID) + '-' +
    IntToStr(GetTickCount64) + '-' + IntToStr(FSeq) + AExt;
end;

procedure TStudioHttpClient.EnsureSessionToken;
var
  LHttp: TFPHTTPClient;
  LBody, LRespText: String;
  LReqStream, LRespStream: TStringStream;
  LData: TJSONData;
  LObj, LReq: TJSONObject;
begin
  if FToken <> '' then Exit;
  LHttp := TFPHTTPClient.Create(nil);
  LRespStream := TStringStream.Create('');
  LReqStream := nil;
  try
    { Explicitly zero ConnectTimeout on Win64: TFPHTTPClient defaults to 3000ms,
      which triggers FPC 3.3.1 ssockets.pp 1-byte FIONBIO bug leaving sockets non-blocking }
    LHttp.ConnectTimeout := 0;
    LHttp.IOTimeout := 15000;
    LHttp.AllowRedirect := False;
    if FAccessKey = '' then
    begin
      LHttp.Get(FullUrl('/api/session'), LRespStream);
    end
    else
    begin
      LReq := TJSONObject.Create(['access_key', FAccessKey]);
      try
        LBody := LReq.AsJSON;
      finally
        LReq.Free;
      end;
      LHttp.AddHeader('Content-Type', 'application/json; charset=utf-8');
      LReqStream := TStringStream.Create(LBody);
      LHttp.RequestBody := LReqStream;
      LHttp.Post(FullUrl('/api/session'), LRespStream);
    end;
    if (LHttp.ResponseStatusCode < 200) or (LHttp.ResponseStatusCode >= 300) then
      raise EAudio.Create('Studio session auth failed (HTTP ' + IntToStr(LHttp.ResponseStatusCode) +
        '): ' + Trim(LRespStream.DataString));
    LRespText := LRespStream.DataString;
    LData := fpjson.GetJSON(LRespText);
    try
      if (LData = nil) or (LData.JSONType <> jtObject) then
        raise EAudio.Create('Invalid /api/session response from Studio server');
      LObj := TJSONObject(LData);
      FToken := Trim(LObj.Get('token', ''));
      if FToken = '' then
        raise EAudio.Create('Empty session token from Studio server');
    finally
      LData.Free;
    end;
  finally
    LReqStream.Free;
    LRespStream.Free;
    LHttp.Free;
  end;
end;

function TStudioHttpClient.RawRequest(const AMethod, APath, AContentType, ABody: String;
  const AExtraHeaderName, AExtraHeaderValue: String;
  out AStatusCode: Integer; out AResponseBytes: RawByteString;
  const ARetryAuth: Boolean): Boolean;
var
  LHttp: TFPHTTPClient;
  LReqStream: TMemoryStream;
  LRespStream: TMemoryStream;
begin
  Result := False;
  AStatusCode := 0;
  AResponseBytes := '';
  EnsureSessionToken;

  LHttp := TFPHTTPClient.Create(nil);
  LReqStream := nil;
  LRespStream := TMemoryStream.Create;
  try
    { Explicitly zero ConnectTimeout on Win64: TFPHTTPClient defaults to 3000ms,
      which triggers FPC 3.3.1 ssockets.pp 1-byte FIONBIO bug leaving sockets non-blocking }
    LHttp.ConnectTimeout := 0;
    LHttp.IOTimeout := 180000; { allow large uploads, clip-xray, and audio metrics }
    LHttp.AllowRedirect := False;
    LHttp.AddHeader('X-Pythian-Token', FToken);
    if AContentType <> '' then
      LHttp.AddHeader('Content-Type', AContentType);
    if AExtraHeaderName <> '' then
      LHttp.AddHeader(AExtraHeaderName, AExtraHeaderValue);
    if (AMethod = 'POST') and (Length(ABody) > 0) then
    begin
      LReqStream := TMemoryStream.Create;
      LReqStream.WriteBuffer(ABody[1], Length(ABody));
      LReqStream.Position := 0;
      LHttp.RequestBody := LReqStream;
    end;
    try
      if AMethod = 'POST' then
        LHttp.HTTPMethod('POST', FullUrl(APath), LRespStream, [])
      else
        LHttp.HTTPMethod('GET', FullUrl(APath), LRespStream, []);
    except
      on E: Exception do
      begin
        if LHttp.ResponseStatusCode = 0 then
          raise EAudio.Create('Studio HTTP error on ' + APath + ': ' + E.Message);
      end;
    end;
    AStatusCode := LHttp.ResponseStatusCode;
    if LRespStream.Size > 0 then
    begin
      SetLength(AResponseBytes, LRespStream.Size);
      LRespStream.Position := 0;
      LRespStream.ReadBuffer(AResponseBytes[1], LRespStream.Size);
    end;
  finally
    LRespStream.Free;
    LReqStream.Free;
    LHttp.Free;
  end;

  { Auto-recover once if Studio server rotated its session token }
  if (AStatusCode = 403) and ARetryAuth then
  begin
    FToken := '';
    Result := RawRequest(AMethod, APath, AContentType, ABody,
      AExtraHeaderName, AExtraHeaderValue, AStatusCode, AResponseBytes, False);
    Exit;
  end;
  Result := (AStatusCode >= 200) and (AStatusCode < 300);
end;

function TStudioHttpClient.ParseJsonResponse(const APath: String; const AStatus: Integer;
  const ABytes: RawByteString): TJSONObject;
var
  LData: TJSONData;
  LText: String;
begin
  LText := Trim(String(ABytes));
  if (AStatus < 200) or (AStatus >= 300) then
    raise EAudio.Create('Studio HTTP ' + IntToStr(AStatus) + ' on ' + APath + ': ' +
      Copy(LText, 1, 500));
  if LText = '' then
    Exit(TJSONObject.Create(['ok', True]));
  LData := nil;
  try
    LData := fpjson.GetJSON(LText);
    if (LData <> nil) and (LData.JSONType = jtObject) then
    begin
      Result := TJSONObject(LData);
      LData := nil;
    end
    else
    begin
      Result := TJSONObject.Create;
      if LData <> nil then
      begin
        Result.Add('data', LData);
        LData := nil;
      end;
    end;
  finally
    LData.Free;
  end;
end;

function TStudioHttpClient.GetJson(const APath: String): TJSONObject;
var
  LStatus: Integer;
  LBytes: RawByteString;
begin
  RawRequest('GET', APath, '', '', '', '', LStatus, LBytes, True);
  Result := ParseJsonResponse(APath, LStatus, LBytes);
end;

function TStudioHttpClient.PostJson(const APath: String; const ABody: TJSONObject): TJSONObject;
var
  LStatus: Integer;
  LBytes: RawByteString;
  LPayload: String;
begin
  if ABody <> nil then
    LPayload := WriteNativeJSON(ABody, 4 * 1024 * 1024)
  else
    LPayload := '{}';
  RawRequest('POST', APath, 'application/json; charset=utf-8', LPayload, '', '',
    LStatus, LBytes, True);
  Result := ParseJsonResponse(APath, LStatus, LBytes);
end;

function TStudioHttpClient.PostTonePreviewMetrics(const ABody: TJSONObject): TJSONObject;
var
  LStatus, I, LCh: Integer;
  LBytes: RawByteString;
  LPayload: String;
  LMem: TMemoryStream;
  LReader: TWaveFrameReader;
  LClip: TAudioClip;
  LPeak, LSumSq, LL, LR, LPeakDb, LRmsDb: Double;
  LSha: String;
begin
  if ABody <> nil then
    LPayload := WriteNativeJSON(ABody, 256 * 1024)
  else
    LPayload := '{}';
  RawRequest('POST', '/api/studio/tone-preview', 'application/json; charset=utf-8', LPayload,
    '', '', LStatus, LBytes, True);
  if (LStatus < 200) or (LStatus >= 300) then
    raise EAudio.Create('Tone preview failed (HTTP ' + IntToStr(LStatus) + '): ' +
      Copy(Trim(String(LBytes)), 1, 300));
  LSha := HashNativeText(LBytes);
  LMem := TMemoryStream.Create;
  LReader := nil;
  LClip := nil;
  try
    if Length(LBytes) > 0 then
    begin
      LMem.WriteBuffer(LBytes[1], Length(LBytes));
      LMem.Position := 0;
    end;
    LReader := TWaveFrameReader.Create(LMem);
    LClip := LReader.ReadClip(0, Min(Integer(LReader.FrameCount), 65536));
    LPeak := 0.0;
    LSumSq := 0.0;
    LCh := Max(1, LClip.Channels);
    for I := 0 to LClip.FrameCount - 1 do
    begin
      LL := LClip.SampleAt(I, 0);
      if LCh >= 2 then LR := LClip.SampleAt(I, 1) else LR := LL;
      if Abs(LL) > LPeak then LPeak := Abs(LL);
      if Abs(LR) > LPeak then LPeak := Abs(LR);
      LSumSq := LSumSq + 0.5 * (LL * LL + LR * LR);
    end;
    if LPeak > 1E-7 then LPeakDb := 20.0 * Log10(LPeak) else LPeakDb := -120.0;
    if (LClip.FrameCount > 0) and (LSumSq > 1E-14) then
      LRmsDb := 20.0 * Log10(Sqrt(LSumSq / LClip.FrameCount))
    else
      LRmsDb := -120.0;

    Result := TJSONObject.Create;
    Result.Add('ok', True);
    Result.Add('wav_bytes', Length(LBytes));
    Result.Add('wav_sha256', LSha);
    Result.Add('sample_rate', LReader.SampleRate);
    Result.Add('channels', LReader.Channels);
    Result.Add('duration_sec', Round((Double(LReader.FrameCount) / Double(Max(1, LReader.SampleRate))) * 100.0) / 100.0);
    Result.Add('peak_dbfs', Round(LPeakDb * 100.0) / 100.0);
    Result.Add('rms_dbfs', Round(LRmsDb * 100.0) / 100.0);
  finally
    LClip.Free;
    LReader.Free;
    LMem.Free;
  end;
end;

function TStudioHttpClient.HasWavHeader(const APath: String): Boolean;
var
  LS: TFileStream;
  LHdr: array[0..11] of AnsiChar;
begin
  Result := False;
  if not FileExists(APath) then Exit;
  LS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    if LS.Size < 44 then Exit;
    LS.ReadBuffer(LHdr[0], 12);
    Result := ((LHdr[0] = 'R') and (LHdr[1] = 'I') and (LHdr[2] = 'F') and (LHdr[3] = 'F') and
               (LHdr[8] = 'W') and (LHdr[9] = 'A') and (LHdr[10] = 'V') and (LHdr[11] = 'E')) or
              ((LHdr[0] = 'R') and (LHdr[1] = 'F') and (LHdr[2] = '6') and (LHdr[3] = '4') and
               (LHdr[8] = 'W') and (LHdr[9] = 'A') and (LHdr[10] = 'V') and (LHdr[11] = 'E'));
  finally
    LS.Free;
  end;
end;

function TStudioHttpClient.FindExeOnPath(const AExeName: String): String;
var
  LPathEnv, LDir, LCand: String;
  LParts: TStringList;
  I: Integer;
begin
  Result := '';
  if FileExists(AExeName) then Exit(ExpandFileName(AExeName));
  LPathEnv := GetEnvironmentVariable('PATH');
  LParts := TStringList.Create;
  try
    LParts.StrictDelimiter := True;
    LParts.Delimiter := PathSeparator;
    LParts.DelimitedText := LPathEnv;
    for I := 0 to LParts.Count - 1 do
    begin
      LDir := Trim(LParts[I]);
      if LDir = '' then Continue;
      LCand := IncludeTrailingPathDelimiter(LDir) + AExeName;
      if FileExists(LCand) then Exit(LCand);
    end;
  finally
    LParts.Free;
  end;
end;

function TStudioHttpClient.RunProcessArgs(const AExe: String;
  const AArgs: array of String; out AErrText: String): Boolean;
var
  LP: TProcess;
  I, LRead: Integer;
  LBuf: array[0..1023] of AnsiChar;
  LErrStr: String;
begin
  Result := False;
  AErrText := '';
  LP := TProcess.Create(nil);
  try
    LP.Executable := AExe;
    for I := Low(AArgs) to High(AArgs) do
      LP.Parameters.Add(AArgs[I]);
    LP.Options := [poUsePipes, poNoConsole];
    LP.Execute;
    LErrStr := '';
    while LP.Running do
    begin
      while LP.Stderr.NumBytesAvailable > 0 do
      begin
        LRead := LP.Stderr.Read(LBuf[0], SizeOf(LBuf));
        if LRead > 0 then
          LErrStr := LErrStr + Copy(String(PAnsiChar(@LBuf[0])), 1, LRead);
      end;
      while LP.Output.NumBytesAvailable > 0 do
        LP.Output.Read(LBuf[0], SizeOf(LBuf));
      Sleep(25);
    end;
    while LP.Stderr.NumBytesAvailable > 0 do
    begin
      LRead := LP.Stderr.Read(LBuf[0], SizeOf(LBuf));
      if LRead > 0 then
        LErrStr := LErrStr + Copy(String(PAnsiChar(@LBuf[0])), 1, LRead);
    end;
    Result := LP.ExitStatus = 0;
    if not Result then
      AErrText := Copy(Trim(LErrStr), 1, 500);
  finally
    LP.Free;
  end;
end;

function TStudioHttpClient.ConvertToWav16(const ASrcPath, ADstWavPath: String;
  out AErrText: String): Boolean;
var
  LFfmpeg: String;
begin
  LFfmpeg := FindExeOnPath({$IFDEF MSWINDOWS}'ffmpeg.exe'{$ELSE}'ffmpeg'{$ENDIF});
  if LFfmpeg = '' then
  begin
    AErrText := 'Source file is not a WAV and ffmpeg is not installed on PATH to transcode it.';
    Exit(False);
  end;
  Result := RunProcessArgs(LFfmpeg, [
    '-y', '-loglevel', 'error', '-i', ASrcPath,
    '-vn', '-ac', '2', '-ar', '48000', '-sample_fmt', 's16',
    ADstWavPath
  ], AErrText);
end;

function TStudioHttpClient.UploadWavStream(const AMeta: TJSONObject;
  const AWavPath: String): TJSONObject;
const
  CMaxUploadBytes = 64 * 1024 * 1024;
var
  LS: TFileStream;
  LBody: RawByteString;
  LMetaJson, LMetaB64: String;
  LStatus: Integer;
  LRespBytes: RawByteString;
begin
  if not FileExists(AWavPath) then
    raise EAudio.Create('WAV file not found: ' + AWavPath);
  LS := TFileStream.Create(AWavPath, fmOpenRead or fmShareDenyNone);
  try
    if (LS.Size < 44) or (LS.Size > CMaxUploadBytes) then
      raise EAudio.Create('WAV upload size must be between 44 bytes and 64 MiB');
    SetLength(LBody, Integer(LS.Size));
    LS.ReadBuffer(LBody[1], Length(LBody));
  finally
    LS.Free;
  end;
  LMetaJson := WriteNativeJSON(AMeta, 65536);
  LMetaB64 := EncodeStringBase64(LMetaJson);
  RawRequest('POST', '/api/studio/library-upload', 'audio/wav', String(LBody),
    'X-Pythian-Upload-Meta', LMetaB64, LStatus, LRespBytes, True);
  Result := ParseJsonResponse('/api/studio/library-upload', LStatus, LRespBytes);
end;

function TStudioHttpClient.ImportLocalAudioFile(const ALocalPath, ATitle, ACollection,
  AArtist, ATags, ALicense, ANotes: String): TJSONObject;
var
  LExpanded, LUseWav, LTmpWav, LFileName, LErr, LCol, LTitle, LLic: String;
  LMeta: TJSONObject;
begin
  LExpanded := ExpandFileName(Trim(ALocalPath));
  if not FileExists(LExpanded) then
    raise EAudio.Create('Local audio file does not exist: ' + LExpanded);

  LTmpWav := '';
  if HasWavHeader(LExpanded) then
    LUseWav := LExpanded
  else
  begin
    LTmpWav := NextTempFile('.wav');
    if not ConvertToWav16(LExpanded, LTmpWav, LErr) then
    begin
      if FileExists(LTmpWav) then DeleteFile(LTmpWav);
      raise EAudio.Create('Audio conversion to WAV failed: ' + LErr);
    end;
    LUseWav := LTmpWav;
  end;

  LFileName := ChangeFileExt(ExtractFileName(LExpanded), '.wav');
  LTitle := Trim(ATitle);
  if LTitle = '' then LTitle := ChangeFileExt(ExtractFileName(LExpanded), '');
  LCol := Trim(ACollection);
  if LCol = '' then LCol := 'agent-imports';
  LLic := Trim(ALicense);
  if LLic = '' then LLic := 'Private operator reference recording';

  LMeta := TJSONObject.Create;
  try
    LMeta.Add('title', Copy(LTitle, 1, 120));
    LMeta.Add('collection', Copy(LCol, 1, 60));
    LMeta.Add('filename', Copy(LFileName, 1, 120));
    LMeta.Add('artist', Copy(Trim(AArtist), 1, 120));
    LMeta.Add('tags', Copy(Trim(ATags), 1, 200));
    LMeta.Add('license', Copy(LLic, 1, 120));
    LMeta.Add('notes', Copy(Trim(ANotes), 1, 400));
    Result := UploadWavStream(LMeta, LUseWav);
  finally
    LMeta.Free;
    if (LTmpWav <> '') and FileExists(LTmpWav) then
      DeleteFile(LTmpWav);
  end;
end;

function TStudioHttpClient.ImportAudioFromUrl(const AUrl, ATitle, ACollection,
  AArtist, ATags, ALicense, ANotes: String; const AMaxSizeMb: Integer): TJSONObject;
var
  LUrl, LCurl, LTmpRaw, LErr, LBaseName, LTitle: String;
  LMaxBytes: Int64;
  LQPos, LSlash: Integer;
begin
  LUrl := Trim(AUrl);
  if (Pos('http://', LowerCase(LUrl)) <> 1) and (Pos('https://', LowerCase(LUrl)) <> 1) then
    raise EAudio.Create('Only http:// and https:// URLs are allowed for audio download');
  if (Pos(#10, LUrl) > 0) or (Pos(#13, LUrl) > 0) then
    raise EAudio.Create('Invalid characters in URL');

  LCurl := FindExeOnPath({$IFDEF MSWINDOWS}'curl.exe'{$ELSE}'curl'{$ENDIF});
  if LCurl = '' then
    raise EAudio.Create('curl is required on PATH to download external audio URLs');

  LMaxBytes := Int64(Max(1, Min(64, AMaxSizeMb))) * 1024 * 1024;
  LTmpRaw := NextTempFile('.download');
  try
    if not RunProcessArgs(LCurl, [
      '-fsSL', '--max-time', '180',
      '--max-filesize', IntToStr(LMaxBytes),
      '-o', LTmpRaw, LUrl
    ], LErr) then
      raise EAudio.Create('Download failed for URL: ' + IfThen(LErr <> '', LErr, 'curl exited non-zero'));

    if not FileExists(LTmpRaw) then
      raise EAudio.Create('Download produced no file');

    LTitle := Trim(ATitle);
    if LTitle = '' then
    begin
      LBaseName := LUrl;
      LQPos := Pos('?', LBaseName);
      if LQPos > 0 then LBaseName := Copy(LBaseName, 1, LQPos - 1);
      LSlash := LastDelimiter('/', LBaseName);
      if LSlash > 0 then LBaseName := Copy(LBaseName, LSlash + 1, Length(LBaseName));
      LTitle := ChangeFileExt(LBaseName, '');
      if Trim(LTitle) = '' then LTitle := 'downloaded-audio';
    end;

    Result := ImportLocalAudioFile(LTmpRaw, LTitle, ACollection, AArtist, ATags, ALicense,
      IfThen(Trim(ANotes) <> '', Trim(ANotes) + ' | ', '') + 'Downloaded from ' + Copy(LUrl, 1, 200));
  finally
    if FileExists(LTmpRaw) then
      DeleteFile(LTmpRaw);
  end;
end;

end.
