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
program pythian.studio.mcp;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  Classes,
  SysUtils,
  StrUtils,
  SyncObjs,
  fpjson,
  fphttpserver,
  pythian.tools.studio.mcp.client,
  pythian.tools.studio.mcp.schema,
  pythian.tools.studio.mcp;

type
  TMcpHttpRunner = class
  private
    FServer: TFPHTTPServer;
    FEngine: TStudioMcpEngine;
    FLock: TCriticalSection;
    procedure HandleRequest(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
  public
    constructor Create(const AEngine: TStudioMcpEngine; const ABind: String; const APort: Word);
    destructor Destroy; override;
    procedure Run;
  end;

constructor TMcpHttpRunner.Create(const AEngine: TStudioMcpEngine;
  const ABind: String; const APort: Word);
begin
  inherited Create;
  FEngine := AEngine;
  FLock := TCriticalSection.Create;
  FServer := TFPHTTPServer.Create(nil);
  FServer.Address := ABind;
  FServer.Port := APort;
  FServer.Threaded := True;
  FServer.OnRequest := HandleRequest;
end;

destructor TMcpHttpRunner.Destroy;
begin
  FServer.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TMcpHttpRunner.HandleRequest(Sender: TObject;
  var ARequest: TFPHTTPConnectionRequest; var AResponse: TFPHTTPConnectionResponse);
var
  LPath, LRespText: String;
  LHealth: TJSONObject;
begin
  AResponse.CustomHeaders.Values['Access-Control-Allow-Origin'] := '*';
  AResponse.CustomHeaders.Values['Access-Control-Allow-Methods'] := 'GET, POST, OPTIONS';
  AResponse.CustomHeaders.Values['Access-Control-Allow-Headers'] := 'Content-Type, Mcp-Session-Id';

  if SameText(ARequest.Method, 'OPTIONS') then
  begin
    AResponse.Code := 204;
    AResponse.Content := '';
    Exit;
  end;

  LPath := ARequest.PathInfo;
  if LPath = '' then LPath := ARequest.URI;
  if Pos('?', LPath) > 0 then LPath := Copy(LPath, 1, Pos('?', LPath) - 1);

  if SameText(ARequest.Method, 'GET') and ((LPath = '/health') or (LPath = '/')) then
  begin
    LHealth := TJSONObject.Create([
      'ok', True,
      'server', StudioMcpServerName,
      'version', StudioMcpServerVersion,
      'protocol', StudioMcpProtocolVersion,
      'agent_id', FEngine.AgentId,
      'role', FEngine.AgentRole,
      'studio_url', FEngine.Client.BaseUrl
    ]);
    try
      AResponse.Code := 200;
      AResponse.ContentType := 'application/json; charset=utf-8';
      AResponse.Content := WriteCompactMcpJSON(LHealth, 65536);
    finally
      LHealth.Free;
    end;
    Exit;
  end;

  if SameText(ARequest.Method, 'POST') and ((LPath = '/mcp') or (LPath = '/')) then
  begin
    FLock.Acquire;
    try
      LRespText := FEngine.HandleJsonRpcText(ARequest.Content);
    finally
      FLock.Release;
    end;
    if LRespText = '' then
    begin
      AResponse.Code := 202;
      AResponse.Content := '';
    end
    else
    begin
      AResponse.Code := 200;
      AResponse.ContentType := 'application/json; charset=utf-8';
      AResponse.Content := LRespText;
    end;
    Exit;
  end;

  AResponse.Code := 404;
  AResponse.ContentType := 'application/json; charset=utf-8';
  AResponse.Content := '{"error":"Not found. POST JSON-RPC 2.0 requests to /mcp or GET /health."}';
end;

procedure TMcpHttpRunner.Run;
begin
  FServer.Active := True;
end;

procedure WriteAllStdOut(const AData: RawByteString);
var
  LOut: THandleStream;
begin
  if Length(AData) = 0 then Exit;
  LOut := THandleStream.Create(StdOutputHandle);
  try
    LOut.WriteBuffer(AData[1], Length(AData));
  finally
    LOut.Free;
  end;
end;

function ReadByteFromStream(const AStream: TStream; out B: Byte): Boolean;
begin
  Result := AStream.Read(B, 1) = 1;
end;

function ReadLineBinary(const AStream: TStream; out ALine: RawByteString): Boolean;
var
  B: Byte;
  LBuf: RawByteString;
  LLen, LCap: Integer;
begin
  Result := False;
  ALine := '';
  LLen := 0;
  LCap := 256;
  SetLength(LBuf, LCap);
  while ReadByteFromStream(AStream, B) do
  begin
    Result := True;
    if B = 10 then Break;
    if B = 13 then Continue;
    if LLen >= LCap then
    begin
      LCap := LCap * 2;
      SetLength(LBuf, LCap);
    end;
    Inc(LLen);
    LBuf[LLen] := AnsiChar(B);
  end;
  SetLength(LBuf, LLen);
  ALine := LBuf;
end;

function ReadExactBytes(const AStream: TStream; const ACount: Integer;
  out AData: RawByteString): Boolean;
var
  LGot, LChunk: Integer;
begin
  Result := False;
  AData := '';
  if ACount <= 0 then Exit(True);
  SetLength(AData, ACount);
  LGot := 0;
  while LGot < ACount do
  begin
    LChunk := AStream.Read(AData[LGot + 1], ACount - LGot);
    if LChunk <= 0 then Exit(False);
    Inc(LGot, LChunk);
  end;
  Result := True;
end;

procedure RunStdioLoop(const AEngine: TStudioMcpEngine);
var
  LIn: THandleStream;
  LLine, LPayload, LRespBytes: RawByteString;
  LTrimmed, LRespText: String;
  LContentLen: Integer;
  LUseContentLength: Boolean;
begin
  LIn := THandleStream.Create(StdInputHandle);
  try
    while ReadLineBinary(LIn, LLine) do
    begin
      SetCodePage(LLine, CP_UTF8, False);
      LTrimmed := Trim(String(LLine));
      if LTrimmed = '' then Continue;

      LUseContentLength := False;
      if Pos('content-length:', LowerCase(LTrimmed)) = 1 then
      begin
        LUseContentLength := True;
        LContentLen := StrToIntDef(Trim(Copy(LTrimmed, 16, Length(LTrimmed))), 0);
        { Consume remaining headers until empty line }
        while ReadLineBinary(LIn, LLine) do
        begin
          SetCodePage(LLine, CP_UTF8, False);
          if Trim(String(LLine)) = '' then Break;
        end;
        if LContentLen <= 0 then Continue;
        if not ReadExactBytes(LIn, LContentLen, LPayload) then Break;
        SetCodePage(LPayload, CP_UTF8, False);
        LTrimmed := String(LPayload);
      end;

      LRespText := AEngine.HandleJsonRpcText(LTrimmed);
      if LRespText <> '' then
      begin
        LRespBytes := UTF8String(LRespText);
        if LUseContentLength then
          WriteAllStdOut('Content-Length: ' + IntToStr(Length(LRespBytes)) + #13#10#13#10 + LRespBytes)
        else
          WriteAllStdOut(LRespBytes + #10);
      end;
    end;
  finally
    LIn.Free;
  end;
end;

procedure PrintHelp;
begin
  WriteLn(StdErr, 'Pythian Studio MCP Server v', StudioMcpServerVersion, ' (MCP ', StudioMcpProtocolVersion, ')');
  WriteLn(StdErr, 'Usage: pythian.studio.mcp [options]');
  WriteLn(StdErr, '  --url <http://host:port>          Studio server URL (env: PYTHIAN_STUDIO_URL, default http://127.0.0.1:18097)');
  WriteLn(StdErr, '  --access-key <key>                Studio access key if keyed LAN (env: PYTHIAN_STUDIO_ACCESS_KEY)');
  WriteLn(StdErr, '  --agent-id <id>                   Agent identifier (env: PYTHIAN_MCP_AGENT_ID, default studio-agent)');
  WriteLn(StdErr, '  --role <producer|collaborator>    Agent role (env: PYTHIAN_MCP_ROLE, default producer)');
  WriteLn(StdErr, '  --temp-dir <dir>                  Scratch directory for URL audio downloads/transcodes');
  WriteLn(StdErr, '  --collab-mode <on|off>            Optional operator startup toggle for Multi-Collaborator Mode');
  WriteLn(StdErr, '  --collab-timeout-minutes <float>  Arbitrary collaborator timeout in minutes (0.01..10080)');
  WriteLn(StdErr, '  --http-port <port>                Run Streamable HTTP MCP endpoint on /mcp instead of STDIO');
  WriteLn(StdErr, '  --bind <ip>                       Bind address for --http-port (default 127.0.0.1)');
  WriteLn(StdErr, '  --list-tools                      Print all registered MCP tool names and exit');
  WriteLn(StdErr, '  --version                         Print version and exit');
end;

var
  LUrl, LAccessKey, LAgentId, LRole, LTempDir, LBind, LCollabMode, LArg: String;
  LHttpPort, I: Integer;
  LCollabTimeout: Double;
  LHasCollabFlag: Boolean;
  LClient: TStudioHttpClient;
  LEngine: TStudioMcpEngine;
  LHttp: TMcpHttpRunner;
  LTools: TJSONArray;
  LCfg, LRes: TJSONObject;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  LUrl := GetEnvironmentVariable('PYTHIAN_STUDIO_URL');
  if LUrl = '' then LUrl := 'http://127.0.0.1:18097';
  LAccessKey := GetEnvironmentVariable('PYTHIAN_STUDIO_ACCESS_KEY');
  LAgentId := GetEnvironmentVariable('PYTHIAN_MCP_AGENT_ID');
  if LAgentId = '' then LAgentId := 'studio-agent';
  LRole := GetEnvironmentVariable('PYTHIAN_MCP_ROLE');
  if LRole = '' then LRole := 'producer';
  LTempDir := GetEnvironmentVariable('PYTHIAN_MCP_TEMP_DIR');
  LBind := '127.0.0.1';
  LHttpPort := 0;
  LCollabMode := '';
  LCollabTimeout := 0.0;
  LHasCollabFlag := False;

  I := 1;
  while I <= ParamCount do
  begin
    LArg := ParamStr(I);
    if (LArg = '--help') or (LArg = '-h') then
    begin
      PrintHelp;
      Exit;
    end
    else if LArg = '--version' then
    begin
      WriteLn(StudioMcpServerName, ' ', StudioMcpServerVersion, ' (protocol ', StudioMcpProtocolVersion, ')');
      Exit;
    end
    else if LArg = '--list-tools' then
    begin
      LTools := BuildStudioMcpToolsList;
      try
        WriteLn('Total MCP tools: ', LTools.Count);
        for I := 0 to LTools.Count - 1 do
          WriteLn('  ', Format('%.2d', [I + 1]), '. ', LTools.Objects[I].Strings['name']);
      finally
        LTools.Free;
      end;
      Exit;
    end
    else if (LArg = '--url') and (I < ParamCount) then begin Inc(I); LUrl := ParamStr(I); end
    else if (LArg = '--access-key') and (I < ParamCount) then begin Inc(I); LAccessKey := ParamStr(I); end
    else if (LArg = '--agent-id') and (I < ParamCount) then begin Inc(I); LAgentId := ParamStr(I); end
    else if (LArg = '--role') and (I < ParamCount) then begin Inc(I); LRole := ParamStr(I); end
    else if (LArg = '--temp-dir') and (I < ParamCount) then begin Inc(I); LTempDir := ParamStr(I); end
    else if (LArg = '--bind') and (I < ParamCount) then begin Inc(I); LBind := ParamStr(I); end
    else if (LArg = '--http-port') and (I < ParamCount) then begin Inc(I); LHttpPort := StrToIntDef(ParamStr(I), 0); end
    else if (LArg = '--collab-mode') and (I < ParamCount) then
    begin
      Inc(I);
      LCollabMode := LowerCase(Trim(ParamStr(I)));
      LHasCollabFlag := True;
    end
    else if (LArg = '--collab-timeout-minutes') and (I < ParamCount) then
    begin
      Inc(I);
      LCollabTimeout := StrToFloatDef(ParamStr(I), 15.0);
    end;
    Inc(I);
  end;

  LClient := TStudioHttpClient.Create(LUrl, LAccessKey, LTempDir);
  LEngine := TStudioMcpEngine.Create(LClient, True, LAgentId, LRole);
  try
    if LHasCollabFlag then
    begin
      LCfg := TJSONObject.Create;
      try
        LCfg.Add('enabled', (LCollabMode = 'on') or (LCollabMode = 'true') or (LCollabMode = '1'));
        if LCollabTimeout > 0.0 then LCfg.Add('timeout_minutes', LCollabTimeout);
        LCfg.Add('updated_by', 'cli-' + LAgentId);
        try
          LRes := LClient.PostJson('/api/studio/collab/config', LCfg);
          LRes.Free;
        except
          on E: Exception do
            WriteLn(StdErr, '[pythian-studio-mcp] Warning: could not apply --collab-mode on startup: ', E.Message);
        end;
      finally
        LCfg.Free;
      end;
    end;

    if LHttpPort > 0 then
    begin
      WriteLn(StdErr, '[pythian-studio-mcp] Streamable HTTP MCP listening on http://',
        LBind, ':', LHttpPort, '/mcp -> Studio ', LUrl, ' (agent=', LAgentId, ', role=', LRole, ')');
      Flush(StdErr);
      LHttp := TMcpHttpRunner.Create(LEngine, LBind, Word(LHttpPort));
      try
        LHttp.Run;
      finally
        LHttp.Free;
      end;
    end
    else
    begin
      WriteLn(StdErr, '[pythian-studio-mcp] STDIO MCP v', StudioMcpServerVersion,
        ' connected to ', LUrl, ' (agent=', LAgentId, ', role=', LRole, ')');
      Flush(StdErr);
      RunStdioLoop(LEngine);
    end;
  finally
    LEngine.Free;
  end;
end.
