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
  pythian.fourier,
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
  LRaw: RawByteString;
  LText: String;
begin
  LRaw := ABytes;
  SetCodePage(LRaw, CP_UTF8, False);
  LText := Trim(String(LRaw));
  if (AStatus < 200) or (AStatus >= 300) then
    raise EAudio.Create('Studio HTTP ' + IntToStr(AStatus) + ' on ' + APath + ': ' +
      Copy(LText, 1, 500));
  if LText = '' then
    Exit(TJSONObject.Create(['ok', True]));
  LData := nil;
  try
    try
      LData := ParseNativeJSON(LText);
    except
      LData := fpjson.GetJSON(LText);
    end;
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
const
  CFftN = 2048;
  CBlockFrames = 8192;
  CMaxPreviewFrames = 512000;
var
  LStatus, I, J, K, LCh, LRate, LRead, LHop, LWinCount, LBin, LMaxBin: Integer;
  LShortN, LShortTarget, LWinRmsCount, LRingFill, P20Idx, P95Idx: Integer;
  LTotalFrames, LRem, LPos, LFramesDone, LClipCount, LSilentFrames: Int64;
  LBytes: RawByteString;
  LPayload, LTrimResp, LSha: String;
  LReqObj: TJSONObject;
  LParsed: TJSONData;
  LMem: TMemoryStream;
  LReader: TWaveFrameReader;
  LClip: TAudioClip;
  LPeak, LSumSq, LSumL, LSumR, LSumSqL, LSumSqR, LSumLR, LSumSumSq, LSumDiffSq: Double;
  LL, LR, LMono, LMid, LSide, LPeakDb, LRmsDb, LCrestDb, LDynRangeDb: Double;
  LStereoCorr, LStereoWidthPct, LSilencePct, LDcOffset, LDurSec: Double;
  LRe, LIm: TFourierValues;
  LRing: array[0..CFftN - 1] of Double;
  LMag, LFreq, LSpecSum, LWeightedFreq, LLogSum, LLinSum, LFlatSum, LCentSum: Double;
  LESub, LEBass, LELowMid, LEHighMid, LEAir, LETot: Double;
  LPrevFluxE, LFlux, LOnsets, LCentroidHz, LFlatness01, LOnsetRate: Double;
  LWinRmsList: array of Double;
  LShortSq, LSwapTmp: Double;
  LBands: TJSONObject;
  LFlags: TJSONArray;
  function RoundN(const V: Double; const ADec: Integer): Double;
  var LM: Double;
  begin
    if IsNan(V) or IsInfinite(V) then Exit(0.0);
    LM := Power(10.0, ADec);
    Result := Round(V * LM) / LM;
  end;
  function LinToDb(const V: Double): Double;
  begin
    if V <= 1E-7 then Exit(-120.0);
    Result := 20.0 * Log10(V);
  end;
begin
  { [MCP-06] Request canonical JSON spectral metrics from v53 /api/studio/tone-preview;
    seamlessly fall back to computing the identical FFT/stereo metrics from raw WAV
    bytes when speaking to an older or raw-WAV tone-preview endpoint. }
  if ABody <> nil then
    LReqObj := TJSONObject(ABody.Clone)
  else
    LReqObj := TJSONObject.Create;
  try
    if LReqObj.Find('format') <> nil then LReqObj.Delete('format');
    LReqObj.Add('format', 'json');
    if LReqObj.Find('include_metrics') <> nil then LReqObj.Delete('include_metrics');
    LReqObj.Add('include_metrics', True);
    LPayload := WriteNativeJSON(LReqObj, 256 * 1024);
  finally
    LReqObj.Free;
  end;

  RawRequest('POST', '/api/studio/tone-preview', 'application/json; charset=utf-8', LPayload,
    '', '', LStatus, LBytes, True);
  if (LStatus < 200) or (LStatus >= 300) then
    raise EAudio.Create('Tone preview failed (HTTP ' + IntToStr(LStatus) + '): ' +
      Copy(Trim(String(LBytes)), 1, 300));

  { Fast path: v53 server returned canonical JSON metrics directly }
  LTrimResp := Trim(String(LBytes));
  if (Length(LTrimResp) > 0) and (LTrimResp[1] = '{') then
  begin
    LParsed := nil;
    try
      LParsed := fpjson.GetJSON(LTrimResp);
      if (LParsed <> nil) and (LParsed.JSONType = jtObject) then
      begin
        Result := TJSONObject(LParsed);
        LParsed := nil;
        if Result.Find('ok') = nil then Result.Add('ok', True);
        Exit;
      end;
    finally
      LParsed.Free;
    end;
  end;

  { Fallback path: server returned audio/wav bytes -> compute identical canonical metrics locally }
  LSha := HashNativeText(LBytes);
  LMem := TMemoryStream.Create;
  LReader := nil;
  try
    if Length(LBytes) > 0 then
    begin
      LMem.WriteBuffer(LBytes[1], Length(LBytes));
      LMem.Position := 0;
    end;
    LReader := TWaveFrameReader.Create(LMem);
    LRate := Max(1, LReader.SampleRate);
    LCh := Max(1, LReader.Channels);
    LTotalFrames := Min(LReader.FrameCount, Int64(CMaxPreviewFrames));
    LDurSec := Double(LReader.FrameCount) / Double(LRate);

    LPeak := 0.0;
    LSumSq := 0.0;
    LSumL := 0.0;
    LSumR := 0.0;
    LSumSqL := 0.0;
    LSumSqR := 0.0;
    LSumLR := 0.0;
    LSumSumSq := 0.0;
    LSumDiffSq := 0.0;
    LClipCount := 0;
    LSilentFrames := 0;
    LFramesDone := 0;

    LESub := 0.0; LEBass := 0.0; LELowMid := 0.0; LEHighMid := 0.0; LEAir := 0.0;
    LCentSum := 0.0;
    LFlatSum := 0.0;
    LWinCount := 0;
    LPrevFluxE := 0.0;
    LOnsets := 0.0;
    LRingFill := 0;
    FillChar(LRing, SizeOf(LRing), 0);
    SetLength(LRe, CFftN);
    SetLength(LIm, CFftN);

    LShortTarget := Max(1, LRate div 4);
    LShortSq := 0.0;
    LShortN := 0;
    LWinRmsList := nil;
    LWinRmsCount := 0;

    LHop := CFftN;
    LPos := 0;
    LRem := LTotalFrames;
    while LRem > 0 do
    begin
      LRead := Min(Int64(CBlockFrames), LRem);
      LClip := LReader.ReadClip(LPos, LRead);
      try
        for I := 0 to LClip.FrameCount - 1 do
        begin
          LL := LClip.SampleAt(I, 0);
          if LCh >= 2 then LR := LClip.SampleAt(I, 1) else LR := LL;
          LMono := 0.5 * (LL + LR);
          LMid := LMono;
          LSide := 0.5 * (LL - LR);

          if Abs(LL) > LPeak then LPeak := Abs(LL);
          if Abs(LR) > LPeak then LPeak := Abs(LR);
          if (Abs(LL) >= 0.998) or (Abs(LR) >= 0.998) then Inc(LClipCount);
          if (Abs(LL) < 0.001) and (Abs(LR) < 0.001) then Inc(LSilentFrames);

          LSumSq := LSumSq + 0.5 * (LL * LL + LR * LR);
          LSumL := LSumL + LL;
          LSumR := LSumR + LR;
          LSumSqL := LSumSqL + LL * LL;
          LSumSqR := LSumSqR + LR * LR;
          LSumLR := LSumLR + LL * LR;
          LSumSumSq := LSumSumSq + LMid * LMid;
          LSumDiffSq := LSumDiffSq + LSide * LSide;

          LShortSq := LShortSq + LMono * LMono;
          Inc(LShortN);
          if LShortN >= LShortTarget then
          begin
            SetLength(LWinRmsList, LWinRmsCount + 1);
            LWinRmsList[LWinRmsCount] := LinToDb(Sqrt(LShortSq / LShortN));
            Inc(LWinRmsCount);
            LShortSq := 0.0;
            LShortN := 0;
          end;

          if LRingFill < CFftN then
          begin
            LRing[LRingFill] := LMono;
            Inc(LRingFill);
          end;
          Inc(LFramesDone);

          if (LRingFill >= CFftN) and ((LFramesDone mod LHop) = 0) then
          begin
            for K := 0 to CFftN - 1 do
            begin
              LRe[K] := LRing[K] * PeriodicHannWeight(K, CFftN);
              LIm[K] := 0.0;
            end;
            Fourier(LRe, LIm, False);

            LMaxBin := CFftN div 2;
            LSpecSum := 0.0;
            LWeightedFreq := 0.0;
            LLogSum := 0.0;
            LLinSum := 0.0;
            for LBin := 1 to LMaxBin - 1 do
            begin
              LMag := Sqrt(LRe[LBin] * LRe[LBin] + LIm[LBin] * LIm[LBin]);
              LFreq := (Double(LBin) * Double(LRate)) / Double(CFftN);
              LSpecSum := LSpecSum + LMag * LMag;
              LWeightedFreq := LWeightedFreq + LFreq * (LMag * LMag);
              LLogSum := LLogSum + Ln(Max(1E-9, LMag));
              LLinSum := LLinSum + LMag;
              if (LFreq >= 20.0) and (LFreq < 60.0) then LESub := LESub + LMag * LMag
              else if (LFreq >= 60.0) and (LFreq < 250.0) then LEBass := LEBass + LMag * LMag
              else if (LFreq >= 250.0) and (LFreq < 800.0) then LELowMid := LELowMid + LMag * LMag
              else if (LFreq >= 800.0) and (LFreq < 4000.0) then LEHighMid := LEHighMid + LMag * LMag
              else if LFreq >= 4000.0 then LEAir := LEAir + LMag * LMag;
            end;
            if LSpecSum > 1E-9 then
            begin
              LCentSum := LCentSum + (LWeightedFreq / LSpecSum);
              if LLinSum > 1E-9 then
                LFlatSum := LFlatSum + (Exp(LLogSum / (LMaxBin - 1)) / (LLinSum / (LMaxBin - 1)));
              LFlux := LSpecSum - LPrevFluxE;
              if (LPrevFluxE > 1E-7) and (LFlux > LPrevFluxE * 0.65) then
                LOnsets := LOnsets + 1.0;
              LPrevFluxE := 0.6 * LPrevFluxE + 0.4 * LSpecSum;
              Inc(LWinCount);
            end;
            LRingFill := 0;
          end;
        end;
      finally
        LClip.Free;
      end;
      Inc(LPos, LRead);
      Dec(LRem, LRead);
    end;

    LPeakDb := LinToDb(LPeak);
    if LFramesDone > 0 then
    begin
      LRmsDb := LinToDb(Sqrt(LSumSq / LFramesDone));
      LSilencePct := (Double(LSilentFrames) / Double(LFramesDone)) * 100.0;
      LDcOffset := 0.5 * ((LSumL + LSumR) / LFramesDone);
    end
    else
    begin
      LRmsDb := -120.0;
      LSilencePct := 100.0;
      LDcOffset := 0.0;
    end;
    LCrestDb := Max(0.0, LPeakDb - LRmsDb);
    if Sqrt(LSumSqL * LSumSqR) > 1E-12 then
      LStereoCorr := Max(-1.0, Min(1.0, LSumLR / Sqrt(LSumSqL * LSumSqR)))
    else
      LStereoCorr := 1.0;
    if (LSumSumSq + LSumDiffSq) > 1E-12 then
      LStereoWidthPct := (LSumDiffSq / (LSumSumSq + LSumDiffSq)) * 200.0
    else
      LStereoWidthPct := 0.0;

    if LWinCount > 0 then
    begin
      LCentroidHz := LCentSum / LWinCount;
      LFlatness01 := Max(0.0, Min(1.0, LFlatSum / LWinCount));
    end
    else
    begin
      LCentroidHz := 0.0;
      LFlatness01 := 0.0;
    end;
    if LDurSec > 0.1 then LOnsetRate := LOnsets / LDurSec else LOnsetRate := 0.0;

    LDynRangeDb := 0.0;
    if LWinRmsCount >= 4 then
    begin
      for I := 0 to LWinRmsCount - 2 do
        for J := I + 1 to LWinRmsCount - 1 do
          if LWinRmsList[J] < LWinRmsList[I] then
          begin
            LSwapTmp := LWinRmsList[I];
            LWinRmsList[I] := LWinRmsList[J];
            LWinRmsList[J] := LSwapTmp;
          end;
      P20Idx := Max(0, Min(LWinRmsCount - 1, Round(0.20 * (LWinRmsCount - 1))));
      P95Idx := Max(0, Min(LWinRmsCount - 1, Round(0.95 * (LWinRmsCount - 1))));
      LDynRangeDb := Max(0.0, LWinRmsList[P95Idx] - LWinRmsList[P20Idx]);
    end;

    LETot := Max(1E-12, LESub + LEBass + LELowMid + LEHighMid + LEAir);
    LBands := TJSONObject.Create;
    LBands.Add('sub_20_60_pct', RoundN((LESub / LETot) * 100.0, 1));
    LBands.Add('bass_60_250_pct', RoundN((LEBass / LETot) * 100.0, 1));
    LBands.Add('lowmid_250_800_pct', RoundN((LELowMid / LETot) * 100.0, 1));
    LBands.Add('highmid_800_4k_pct', RoundN((LEHighMid / LETot) * 100.0, 1));
    LBands.Add('air_4k_20k_pct', RoundN((LEAir / LETot) * 100.0, 1));

    LFlags := TJSONArray.Create;
    if LSilencePct >= 95.0 then LFlags.Add('near_silent');
    if LClipCount > 20 then LFlags.Add('clipping_detected');
    if LPeakDb > -0.15 then LFlags.Add('hot_peak_near_0dbfs');
    if LStereoCorr < 0.0 then LFlags.Add('stereo_phase_cancellation');
    if ((LELowMid / LETot) > 0.50) and (LCentroidHz < 650.0) then LFlags.Add('muddy_lowmid');
    if ((LEAir / LETot) > 0.35) or (LCentroidHz > 4200.0) then LFlags.Add('bright_or_harsh_top');
    if LFlatness01 > 0.35 then LFlags.Add('noisy_or_fizzy_spectrum');
    if LFlags.Count = 0 then LFlags.Add('healthy');

    Result := TJSONObject.Create;
    Result.Add('ok', True);
    Result.Add('wav_bytes', Length(LBytes));
    Result.Add('wav_sha256', LSha);
    Result.Add('sample_rate', LRate);
    Result.Add('channels', LCh);
    Result.Add('duration_sec', RoundN(LDurSec, 2));
    Result.Add('peak_dbfs', RoundN(LPeakDb, 2));
    Result.Add('rms_dbfs', RoundN(LRmsDb, 2));
    Result.Add('crest_factor_db', RoundN(LCrestDb, 2));
    Result.Add('dynamic_range_db', RoundN(LDynRangeDb, 2));
    Result.Add('clipping_samples', LClipCount);
    Result.Add('silence_pct', RoundN(LSilencePct, 1));
    Result.Add('dc_offset', RoundN(LDcOffset, 5));
    Result.Add('stereo_correlation', RoundN(LStereoCorr, 3));
    Result.Add('stereo_width_pct', RoundN(LStereoWidthPct, 1));
    Result.Add('spectral_centroid_hz', RoundN(LCentroidHz, 1));
    Result.Add('spectral_flatness_01', RoundN(LFlatness01, 4));
    Result.Add('onset_rate_per_sec', RoundN(LOnsetRate, 2));
    Result.Add('band_energy', LBands);
    Result.Add('flags', LFlags);
  finally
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
