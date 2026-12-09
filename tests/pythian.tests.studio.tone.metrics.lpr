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
program pythian_tests_studio_tone_metrics;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  Classes,
  Math,
  fpjson,
  jsonparser,
  fphttpclient,
  pythian.audio,
  pythian.wave,
  pythian.tone.rig,
  pythian.tools.annotations.http,
  pythian.tools.studio.mcp.client,
  pythian.tools.studio.metrics,
  pythian.tools.studio.tone;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create(AMessage);
end;

function FlagsContain(const AObj: TJSONObject; const AFlag: String): Boolean;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  if (AObj = nil) or (AObj.Find('flags') = nil) or (AObj.Find('flags').JSONType <> jtArray) then Exit;
  LArr := AObj.Arrays['flags'];
  for I := 0 to LArr.Count - 1 do
    if LArr.Strings[I] = AFlag then
      Exit(True);
end;

procedure VerifyTonePreviewCase(const ALabel: String; const ARole: Integer;
  const AInstId, APresetId: String; const AFamily: TToneRigFamily;
  const AStereoWidth: Double; const APhysicalStrings: Boolean);
var
  LPreset: TToneRigPreset;
  LRig: TRoleToneRig;
  LBody, LRes, LBands: TJSONObject;
  LSub, LBass, LLowMid, LHighMid, LAir, LBandSum, LCent, LCorr: Double;
begin
  Check(FindToneRigPreset(AFamily, APresetId, LPreset), 'Missing preset: ' + APresetId);
  LRig := LPreset.Rig;
  if AStereoWidth >= 0.0 then
  begin
    LRig.WarmthEnabled := True;
    LRig.StereoWidth := AStereoWidth;
  end;

  LBody := TJSONObject.Create;
  LRes := nil;
  try
    LBody.Add('role', ARole);
    LBody.Add('instrument_id', AInstId);
    LBody.Add('source_mode', 'riff');
    LBody.Add('physical_strings', APhysicalStrings);
    LBody.Add('tone_rig', EncodeRoleToneRig(LRig));

    LRes := RenderStudioTonePreviewMetrics('', LBody);
    Check(LRes <> nil, ALabel + ': nil response');
    Check(LRes.Get('ok', False), ALabel + ': ok must be true');
    Check(LRes.Get('format', '') = 'pythian.studio.tone.preview.metrics.v1',
      ALabel + ': unexpected format');
    Check(LRes.Get('role', -1) = ARole, ALabel + ': role mismatch');
    Check(LRes.Get('instrument_id', '') = AInstId, ALabel + ': instrument_id mismatch');
    Check(LRes.Get('preset_id', '') = APresetId, ALabel + ': preset_id mismatch');
    Check(LRes.Get('wav_bytes', 0) > 44, ALabel + ': wav_bytes too small');
    Check(Length(LRes.Get('wav_sha256', '')) = 64, ALabel + ': wav_sha256 invalid');
    Check(LRes.Get('sample_rate', 0) = 48000, ALabel + ': sample_rate mismatch');
    Check(LRes.Get('channels', 0) = 2, ALabel + ': channels mismatch');
    Check(LRes.Get('duration_sec', 0.0) >= 2.0, ALabel + ': duration_sec too short');
    Check(LRes.Get('silence_pct', 100.0) < 85.0, ALabel + ': preview mostly silent');

    LCent := LRes.Get('spectral_centroid_hz', 0.0);
    LCorr := LRes.Get('stereo_correlation', -2.0);
    Check((LCent > 120.0) and (LCent < 18000.0),
      Format('%s: spectral_centroid_hz out of musical range: %.1f', [ALabel, LCent]));
    Check(LCorr > 0.15,
      Format('%s: stereo_correlation too low (phase risk): %.3f', [ALabel, LCorr]));
    Check(not FlagsContain(LRes, 'stereo_phase_cancellation'),
      ALabel + ': stereo_phase_cancellation flag triggered');

    Check((LRes.Find('band_energy') <> nil) and (LRes.Find('band_energy').JSONType = jtObject),
      ALabel + ': missing band_energy object');
    LBands := LRes.Objects['band_energy'];
    Check(LBands.Find('sub_20_60_pct') <> nil, ALabel + ': missing sub_20_60_pct');
    Check(LBands.Find('bass_60_250_pct') <> nil, ALabel + ': missing bass_60_250_pct');
    Check(LBands.Find('lowmid_250_800_pct') <> nil, ALabel + ': missing lowmid_250_800_pct');
    Check(LBands.Find('highmid_800_4k_pct') <> nil, ALabel + ': missing highmid_800_4k_pct');
    Check(LBands.Find('air_4k_20k_pct') <> nil, ALabel + ': missing air_4k_20k_pct');

    LSub := LBands.Get('sub_20_60_pct', -1.0);
    LBass := LBands.Get('bass_60_250_pct', -1.0);
    LLowMid := LBands.Get('lowmid_250_800_pct', -1.0);
    LHighMid := LBands.Get('highmid_800_4k_pct', -1.0);
    LAir := LBands.Get('air_4k_20k_pct', -1.0);
    LBandSum := LSub + LBass + LLowMid + LHighMid + LAir;
    Check((LSub >= 0.0) and (LBass >= 0.0) and (LLowMid >= 0.0) and (LHighMid >= 0.0) and (LAir >= 0.0),
      ALabel + ': negative band energy pct');
    Check((LBandSum >= 98.0) and (LBandSum <= 102.0),
      Format('%s: 5-band energy sum %.1f%% not near 100%%', [ALabel, LBandSum]));

    WriteLn(Format('  %-30s cent=%6.1f Hz corr=%6.3f bands=[%.1f, %.1f, %.1f, %.1f, %.1f] rms=%.1f dBFS',
      [ALabel, LCent, LCorr, LSub, LBass, LLowMid, LHighMid, LAir, LRes.Get('rms_dbfs', -120.0)]));
  finally
    LRes.Free;
    LBody.Free;
  end;
end;

procedure CheckDirectWaveStreamMetrics;
const
  CRate = 48000;
  CFrames = 24000;
var
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LWav: TAudioBytes;
  LMem: TMemoryStream;
  LRes, LBands: TJSONObject;
  I: Integer;
  T, LSig: Double;
begin
  { Pure 1000 Hz mono-identical sine wave -> centroid ~1000 Hz, highmid ~100%, corr ~1.0 }
  SetLength(LSamples, CFrames * 2);
  for I := 0 to CFrames - 1 do
  begin
    T := I / Double(CRate);
    LSig := 0.4 * Sin(2.0 * Pi * 1000.0 * T);
    LSamples[I * 2] := Single(LSig);
    LSamples[I * 2 + 1] := Single(LSig);
  end;
  LClip := TAudioClip.Create(CRate, 2, LSamples);
  LMem := TMemoryStream.Create;
  LRes := nil;
  try
    LWav := EncodeWavePcm16(LClip);
    LMem.WriteBuffer(LWav[0], Length(LWav));
    LMem.Position := 0;
    LRes := AnalyzeStudioWaveStreamMetrics(LMem, 0.0, 0.0, 2);
    Check(Abs(LRes.Get('spectral_centroid_hz', 0.0) - 1000.0) < 35.0,
      Format('Direct stream centroid expected ~1000 Hz, got %.1f', [LRes.Get('spectral_centroid_hz', 0.0)]));
    Check(LRes.Get('stereo_correlation', 0.0) > 0.99,
      'Direct mono-identical stream correlation expected > 0.99');
    LBands := LRes.Objects['band_energy'];
    Check(LBands.Get('highmid_800_4k_pct', 0.0) > 95.0,
      Format('1000 Hz sine expected >95%% in highmid_800_4k_pct, got %.1f%%',
        [LBands.Get('highmid_800_4k_pct', 0.0)]));
  finally
    LRes.Free;
    LMem.Free;
    LClip.Free;
  end;
end;

type
  TCatalogHttpTestThread = class(TThread)
  private
    FInboxRoot: String;
    FCatalogRoot: String;
    FPort: Integer;
    FMaxRequests: Integer;
    FErrorMsg: String;
  protected
    procedure Execute; override;
  public
    constructor Create(const AInboxRoot, ACatalogRoot: String;
      const APort, AMaxRequests: Integer);
    property ErrorMsg: String read FErrorMsg;
  end;

constructor TCatalogHttpTestThread.Create(const AInboxRoot, ACatalogRoot: String;
  const APort, AMaxRequests: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FInboxRoot := AInboxRoot;
  FCatalogRoot := ACatalogRoot;
  FPort := APort;
  FMaxRequests := AMaxRequests;
  FErrorMsg := '';
end;

procedure TCatalogHttpTestThread.Execute;
begin
  try
    RunCatalogHttp(FInboxRoot, FCatalogRoot, '127.0.0.1', FPort, FMaxRequests);
  except
    on E: Exception do
      FErrorMsg := E.ClassName + ': ' + E.Message;
  end;
end;

procedure RemoveDirTree(const ADir: String);
var
  SR: TSearchRec;
  LBase: String;
begin
  if not DirectoryExists(ADir) then Exit;
  LBase := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(LBase + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then
        RemoveDirTree(LBase + SR.Name)
      else
        SysUtils.DeleteFile(LBase + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(ADir);
end;

function ResponseContentType(const AClient: TFPHTTPClient): String;
var
  I: Integer;
  LLine: String;
begin
  Result := '';
  if AClient = nil then Exit;
  for I := 0 to AClient.ResponseHeaders.Count - 1 do
  begin
    LLine := AClient.ResponseHeaders[I];
    if Pos('content-type:', LowerCase(LLine)) = 1 then
      Exit(LowerCase(Trim(Copy(LLine, 14, MaxInt))));
  end;
end;

function PostHttpRaw(const ABase, AToken, APath, ABody: String;
  out AStatus: Integer; out AContentType: String): RawByteString;
var
  LClient: TFPHTTPClient;
  LReqStream, LRespStream: TMemoryStream;
begin
  Result := '';
  AStatus := 0;
  AContentType := '';
  LClient := TFPHTTPClient.Create(nil);
  LReqStream := TMemoryStream.Create;
  LRespStream := TMemoryStream.Create;
  try
    LClient.ConnectTimeout := 0;
    LClient.IOTimeout := 30000;
    LClient.AddHeader('X-Pythian-Token', AToken);
    LClient.AddHeader('Origin', ABase);
    LClient.AddHeader('Content-Type', 'application/json; charset=utf-8');
    if Length(ABody) > 0 then
    begin
      LReqStream.WriteBuffer(ABody[1], Length(ABody));
      LReqStream.Position := 0;
    end;
    LClient.RequestBody := LReqStream;
    LClient.Post(ABase + APath, LRespStream);
    AStatus := LClient.ResponseStatusCode;
    AContentType := ResponseContentType(LClient);
    SetLength(Result, LRespStream.Size);
    if LRespStream.Size > 0 then
    begin
      LRespStream.Position := 0;
      LRespStream.ReadBuffer(Result[1], LRespStream.Size);
    end;
  finally
    LClient.RequestBody := nil;
    LRespStream.Free;
    LReqStream.Free;
    LClient.Free;
  end;
end;

procedure CheckHttpTonePreviewEndpoint;
var
  LTempRoot, LInboxDir, LCatalogDir, LBase, LToken, LContentType: String;
  LPort, LAttempt, LStatus: Integer;
  LManifest: TStringList;
  LServerThread: TCatalogHttpTestThread;
  LClient: TFPHTTPClient;
  LRaw: RawByteString;
  LParsed: TJSONData;
  LSessionObj, LJsonObj, LIncObj, LReqBody, LMcpObj, LBands: TJSONObject;
  LPreset: TToneRigPreset;
  LRig: TRoleToneRig;
  LMcpClient: TStudioHttpClient;
  LWavBytesFromJson: Integer;
begin
  WriteLn('  [HTTP] Testing real POST /api/studio/tone-preview (format=json, include_metrics=true, default audio/wav, MCP client)...');
  Check(FindToneRigPreset(trfElectricGuitar, 'desert_fuzz', LPreset),
    'HTTP test missing desert_fuzz preset');
  LRig := LPreset.Rig;
  LRig.WarmthEnabled := True;
  LRig.StereoWidth := 1.00;

  LTempRoot := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0)))) +
    'tmp-tone-http-' + IntToStr(GetTickCount64);
  LInboxDir := LTempRoot + PathDelim + 'inbox';
  LCatalogDir := LTempRoot + PathDelim + 'catalog';
  ForceDirectories(LInboxDir);
  ForceDirectories(LCatalogDir + PathDelim + 'tracks');
  LManifest := TStringList.Create;
  try
    LManifest.Text := '{"version":1,"tracks":[]}';
    LManifest.SaveToFile(LInboxDir + PathDelim + 'manifest.json');
  finally
    LManifest.Free;
  end;

  LPort := 28700 + Integer(GetTickCount64 mod 1000);
  LBase := 'http://127.0.0.1:' + IntToStr(LPort);
  { 6 exact requests:
    1) GET /api/session
    2) POST /api/studio/tone-preview (format="json")
    3) POST /api/studio/tone-preview (include_metrics=true)
    4) POST /api/studio/tone-preview (default audio/wav)
    5) MCP TStudioHttpClient GET /api/session
    6) MCP TStudioHttpClient POST /api/studio/tone-preview (format="json") }
  LServerThread := TCatalogHttpTestThread.Create(LInboxDir, LCatalogDir, LPort, 6);
  try
    LServerThread.Start;

    { Request 1: acquire session token (retry briefly until listener binds) }
    LToken := '';
    for LAttempt := 1 to 60 do
    begin
      LClient := TFPHTTPClient.Create(nil);
      LParsed := nil;
      try
        LClient.ConnectTimeout := 0;
        LClient.IOTimeout := 2000;
        try
          LRaw := LClient.Get(LBase + '/api/session');
          if LClient.ResponseStatusCode = 200 then
          begin
            LParsed := GetJSON(String(LRaw));
            if (LParsed <> nil) and (LParsed.JSONType = jtObject) then
            begin
              LSessionObj := TJSONObject(LParsed);
              LToken := LSessionObj.Get('token', '');
              Break;
            end;
          end;
        except
          Sleep(25);
        end;
      finally
        LParsed.Free;
        LClient.Free;
      end;
    end;
    Check(LToken <> '', 'HTTP tone-preview test failed to acquire loopback session token');

    { Request 2: POST /api/studio/tone-preview with format="json" }
    LReqBody := TJSONObject.Create;
    LParsed := nil;
    try
      LReqBody.Add('role', 1);
      LReqBody.Add('instrument_id', 'crunch-guitar');
      LReqBody.Add('source_mode', 'riff');
      LReqBody.Add('physical_strings', False);
      LReqBody.Add('tone_rig', EncodeRoleToneRig(LRig));
      LReqBody.Add('format', 'json');
      LRaw := PostHttpRaw(LBase, LToken, '/api/studio/tone-preview', LReqBody.AsJSON,
        LStatus, LContentType);
      Check(LStatus = 200, 'HTTP format=json expected 200, got ' + IntToStr(LStatus));
      Check(Pos('application/json', LContentType) = 1,
        'HTTP format=json expected application/json content-type, got: ' + LContentType);
      LParsed := GetJSON(String(LRaw));
      Check((LParsed <> nil) and (LParsed.JSONType = jtObject), 'HTTP format=json invalid JSON object');
      LJsonObj := TJSONObject(LParsed);
      Check(LJsonObj.Get('ok', False), 'HTTP format=json ok must be true');
      Check(LJsonObj.Get('spectral_centroid_hz', 0.0) > 120.0, 'HTTP format=json spectral_centroid_hz missing/low');
      Check(LJsonObj.Get('stereo_correlation', -2.0) > 0.15, 'HTTP format=json stereo_correlation too low');
      Check((LJsonObj.Find('band_energy') <> nil) and (LJsonObj.Find('band_energy').JSONType = jtObject),
        'HTTP format=json missing band_energy');
      LBands := LJsonObj.Objects['band_energy'];
      Check((LBands.Find('sub_20_60_pct') <> nil) and (LBands.Find('highmid_800_4k_pct') <> nil),
        'HTTP format=json band_energy fields missing');
      Check((LJsonObj.Find('flags') <> nil) and (LJsonObj.Find('flags').JSONType = jtArray),
        'HTTP format=json missing flags array');
      Check(not FlagsContain(LJsonObj, 'stereo_phase_cancellation'),
        'HTTP format=json unexpected stereo_phase_cancellation');
      LWavBytesFromJson := LJsonObj.Get('wav_bytes', 0);
      Check(LWavBytesFromJson > 44, 'HTTP format=json wav_bytes too small');
    finally
      LParsed.Free;
      LReqBody.Free;
    end;

    { Request 3: POST /api/studio/tone-preview with include_metrics=true }
    LReqBody := TJSONObject.Create;
    LParsed := nil;
    try
      LReqBody.Add('role', 1);
      LReqBody.Add('instrument_id', 'crunch-guitar');
      LReqBody.Add('source_mode', 'riff');
      LReqBody.Add('physical_strings', False);
      LReqBody.Add('tone_rig', EncodeRoleToneRig(LRig));
      LReqBody.Add('include_metrics', True);
      LRaw := PostHttpRaw(LBase, LToken, '/api/studio/tone-preview', LReqBody.AsJSON,
        LStatus, LContentType);
      Check(LStatus = 200, 'HTTP include_metrics=true expected 200, got ' + IntToStr(LStatus));
      Check(Pos('application/json', LContentType) = 1,
        'HTTP include_metrics=true expected application/json, got: ' + LContentType);
      LParsed := GetJSON(String(LRaw));
      Check((LParsed <> nil) and (LParsed.JSONType = jtObject), 'HTTP include_metrics=true invalid JSON');
      LIncObj := TJSONObject(LParsed);
      Check(LIncObj.Get('wav_bytes', 0) = LWavBytesFromJson,
        'HTTP include_metrics=true wav_bytes deterministic parity');
    finally
      LParsed.Free;
      LReqBody.Free;
    end;

    { Request 4: POST /api/studio/tone-preview default (no format / no include_metrics) -> audio/wav }
    LReqBody := TJSONObject.Create;
    try
      LReqBody.Add('role', 1);
      LReqBody.Add('instrument_id', 'crunch-guitar');
      LReqBody.Add('source_mode', 'riff');
      LReqBody.Add('physical_strings', False);
      LReqBody.Add('tone_rig', EncodeRoleToneRig(LRig));
      LRaw := PostHttpRaw(LBase, LToken, '/api/studio/tone-preview', LReqBody.AsJSON,
        LStatus, LContentType);
      Check(LStatus = 200, 'HTTP default audio/wav expected 200, got ' + IntToStr(LStatus));
      Check(Pos('audio/wav', LContentType) = 1,
        'HTTP default expected audio/wav content-type, got: ' + LContentType);
      Check(Length(LRaw) = LWavBytesFromJson,
        Format('HTTP default WAV length %d <> JSON wav_bytes %d', [Length(LRaw), LWavBytesFromJson]));
      Check((Length(LRaw) >= 12) and (Copy(String(LRaw), 1, 4) = 'RIFF') and
        (Copy(String(LRaw), 9, 4) = 'WAVE'),
        'HTTP default response must be a valid RIFF/WAVE payload');
    finally
      LReqBody.Free;
    end;

    { Requests 5 & 6: End-to-end MCP TStudioHttpClient.PostTonePreviewMetrics -> real HTTP fast JSON path }
    LMcpClient := TStudioHttpClient.Create(LBase, '', LTempRoot);
    LReqBody := TJSONObject.Create;
    LMcpObj := nil;
    try
      LReqBody.Add('role', 1);
      LReqBody.Add('instrument_id', 'crunch-guitar');
      LReqBody.Add('source_mode', 'riff');
      LReqBody.Add('physical_strings', False);
      LReqBody.Add('tone_rig', EncodeRoleToneRig(LRig));
      LMcpObj := LMcpClient.PostTonePreviewMetrics(LReqBody);
      Check(LMcpObj <> nil, 'MCP client PostTonePreviewMetrics returned nil');
      Check(LMcpObj.Get('ok', False), 'MCP client PostTonePreviewMetrics ok must be true');
      Check(LMcpObj.Get('format', '') = 'pythian.studio.tone.preview.metrics.v1',
        'MCP client should hit direct v53 JSON fast path (format=pythian.studio.tone.preview.metrics.v1)');
      Check(LMcpObj.Get('wav_bytes', 0) = LWavBytesFromJson,
        'MCP client wav_bytes must match server JSON');
      Check((LMcpObj.Find('band_energy') <> nil) and (LMcpObj.Find('flags') <> nil),
        'MCP client response must include band_energy and flags');
    finally
      LMcpObj.Free;
      LReqBody.Free;
      LMcpClient.Free;
    end;

    LServerThread.WaitFor;
    Check(LServerThread.ErrorMsg = '', 'HTTP server thread error: ' + LServerThread.ErrorMsg);
    WriteLn('  [HTTP] /api/studio/tone-preview JSON + WAV + MCP end-to-end PASSED');
  finally
    LServerThread.Free;
    RemoveDirTree(LTempRoot);
  end;
end;

begin
  try
    WriteLn('=== [MCP-06] Studio Tone Preview Spectral Metrics Suite ===');
    CheckDirectWaveStreamMetrics;
    VerifyTonePreviewCase('desert_fuzz synth w=0.76', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 0.76, False);
    VerifyTonePreviewCase('desert_fuzz synth w=1.00', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 1.00, False);
    VerifyTonePreviewCase('desert_fuzz phys  w=1.00', 1, 'crunch-guitar', 'desert_fuzz', trfElectricGuitar, 1.00, True);
    VerifyTonePreviewCase('psych_phaser synth w=1.00', 2, 'fuzz-guitar', 'psych_phaser', trfElectricGuitar, 1.00, False);
    VerifyTonePreviewCase('shoegaze_shimmer  w=1.00', 1, 'clean-guitar', 'shoegaze_shimmer', trfElectricGuitar, 1.00, False);
    CheckHttpTonePreviewEndpoint;
    WriteLn('Studio Tone Preview Metrics suite PASSED (checks=', GChecks, ')');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
