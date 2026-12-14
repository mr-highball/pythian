(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.webaudio;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  JS,
  Web,
  pythian.audio,
  pythian.studio.monitor;

type
  TWebAudioAnalyserNode = class external name 'AnalyserNode' (TWebAudioNode)
    fftSize: Integer;
    frequencyBinCount: Integer;
    procedure getFloatTimeDomainData(const AArray: TJSFloat32Array);
  end;

  TWebAudioBuffer = class external name 'AudioBuffer'
    sampleRate: Double;
    length: Integer;
    duration: Double;
    numberOfChannels: Integer;
    function getChannelData(const AChannel: Integer): TJSFloat32Array;
  end;

  TWebAudioBufferSourceNode = class external name 'AudioBufferSourceNode' (TWebAudioNode)
    buffer: TWebAudioBuffer;
    loop: Boolean;
    loopStart, loopEnd: Double;
    onended: JSValue;
    procedure start(const AWhen: Double = 0; const AOffset: Double = 0);
    procedure stop(const AWhen: Double = 0);
  end;

  TWebAudioContext = class external name 'AudioContext' (TMonitorContext)
    currentTime: Double;
    sampleRate: Double;
    constructor new;
    function createBuffer(const AChannels, ALength: Integer;
      const ASampleRate: Double): TWebAudioBuffer;
    function createBufferSource: TWebAudioBufferSourceNode;
    function createAnalyser: TWebAudioAnalyserNode;
    function resume: TJSPromise;
  end;

  TStudioNotify = procedure of object;

  TStudioAudioPlayer = class
  private
    FCtx: TWebAudioContext;
    FAnalyser: TWebAudioAnalyserNode;
    FMasterGain: TWebAudioGainNode;
    FMainSource: TWebAudioBufferSourceNode;
    FOneShots: array of TWebAudioBufferSourceNode;
    FMainPlaying: Boolean;
    FMainLoop: Boolean;
    FMainStartTime: Double;
    FMainDuration: Double;
    FScopeBuf: TJSFloat32Array;
    FLastPreviewLeft: array of Double;
    FOnEnded: TStudioNotify;
    procedure EnsureContext;
    procedure StopOneShots;
    procedure PausePlayback;
    function ClipToBuffer(const AClip: TAudioClip): TWebAudioBuffer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure PlayMainClip(const AClip: TAudioClip; const ALoop: Boolean);
    procedure PlayOneShot(const AClip: TAudioClip);
    procedure StopMain;
    procedure SetLoop(const ALoop: Boolean);
    function PlaybackFraction: Double;
    function ReadScopeSamples(const ACount: Integer): TAudioSamples;
    procedure StoreStaticPreview(const AClip: TAudioClip);
    property IsPlaying: Boolean read FMainPlaying;
    property DurationSeconds: Double read FMainDuration;
    property OnEnded: TStudioNotify read FOnEnded write FOnEnded;
  end;

procedure TriggerBinaryDownload(const ABytes: array of Byte;
  const AMimeType, AFileName: String);

implementation

uses
  SysUtils,
  Math;

constructor TStudioAudioPlayer.Create;
begin
  inherited Create;
  FCtx := nil;
  FAnalyser := nil;
  FMasterGain := nil;
  FMainSource := nil;
  FMainPlaying := False;
  FMainLoop := True;
  FMainStartTime := 0;
  FMainDuration := 0;
  FScopeBuf := nil;
  FLastPreviewLeft := nil;
  FOnEnded := nil;
end;

destructor TStudioAudioPlayer.Destroy;
begin
  StopMain;
  StopOneShots;
  ReleaseMonitorGain(FMasterGain);
  if FAnalyser <> nil then FAnalyser.disconnect;
  if (FCtx <> nil) and (FCtx.state <> 'closed') then FCtx.close;
  inherited Destroy;
end;

procedure TStudioAudioPlayer.EnsureContext;
begin
  if FCtx = nil then
  begin
    FCtx := TWebAudioContext.new;
    FAnalyser := FCtx.createAnalyser;
    FAnalyser.fftSize := 1024;
    FMasterGain := CreateMonitorGain(FCtx, 0.92, FAnalyser, @PausePlayback);
    FAnalyser.connect(FCtx.destination);
    FScopeBuf := TJSFloat32Array.new(1024);
  end;
  if FCtx.state = 'suspended' then
    FCtx.resume;
end;

function TStudioAudioPlayer.ClipToBuffer(const AClip: TAudioClip): TWebAudioBuffer;
var
  LFrames, LCh, I: Integer;
  LLeft, LRight: TJSFloat32Array;
  LSrc: TAudioSamples;
begin
  EnsureContext;
  LFrames := AClip.FrameCount;
  if LFrames < 1 then LFrames := 1;
  LCh := AClip.Channels;
  if LCh < 1 then LCh := 1;
  if LCh > 2 then LCh := 2;
  Result := FCtx.createBuffer(LCh, LFrames, AClip.SampleRate);
  LSrc := AClip.CopySamples;
  LLeft := Result.getChannelData(0);
  if LCh = 2 then
  begin
    LRight := Result.getChannelData(1);
    for I := 0 to LFrames - 1 do
    begin
      LLeft[I] := LSrc[I * 2];
      LRight[I] := LSrc[I * 2 + 1];
    end;
  end
  else
  begin
    for I := 0 to LFrames - 1 do
      LLeft[I] := LSrc[I];
  end;
end;

procedure TStudioAudioPlayer.StoreStaticPreview(const AClip: TAudioClip);
var
  I, LFrames, LStep, LCount: Integer;
  LSrc: TAudioSamples;
begin
  if (AClip = nil) or (AClip.FrameCount <= 0) then
  begin
    FLastPreviewLeft := nil;
    Exit;
  end;
  LFrames := AClip.FrameCount;
  LCount := 512;
  SetLength(FLastPreviewLeft, LCount);
  LSrc := AClip.CopySamples;
  LStep := Max(1, LFrames div LCount);
  for I := 0 to LCount - 1 do
  begin
    if I * LStep < LFrames then
      FLastPreviewLeft[I] := LSrc[(I * LStep) * AClip.Channels]
    else
      FLastPreviewLeft[I] := 0;
  end;
end;

procedure TStudioAudioPlayer.StopMain;
begin
  if FMainSource <> nil then
  begin
    FMainSource.onended := nil;
    try
      FMainSource.stop(0);
    except
    end;
    try
      FMainSource.disconnect;
    except
    end;
    FMainSource := nil;
  end;
  FMainPlaying := False;
end;

procedure TStudioAudioPlayer.StopOneShots;
var
  I: Integer;
begin
  for I := 0 to High(FOneShots) do
  begin
    FOneShots[I].onended := nil;
    FOneShots[I].stop;
    FOneShots[I].disconnect;
  end;
  FOneShots := nil;
end;

procedure TStudioAudioPlayer.PausePlayback;
begin
  StopOneShots;
  if not FMainPlaying then Exit;
  StopMain;
  if Assigned(FOnEnded) then FOnEnded();
end;

procedure TStudioAudioPlayer.PlayMainClip(const AClip: TAudioClip; const ALoop: Boolean);
var
  LBuf: TWebAudioBuffer;
  LSrc: TWebAudioBufferSourceNode;
  LMySelf: TStudioAudioPlayer;
begin
  StopMain;
  if (AClip = nil) or (AClip.FrameCount <= 0) then Exit;
  StoreStaticPreview(AClip);
  LBuf := ClipToBuffer(AClip);
  LSrc := FCtx.createBufferSource;
  LSrc.buffer := LBuf;
  LSrc.loop := ALoop;
  LSrc.connect(FMasterGain);
  LMySelf := Self;
  LSrc.onended := procedure
  begin
    if LMySelf.FMainSource = LSrc then
    begin
      LMySelf.FMainSource := nil;
      LMySelf.FMainPlaying := False;
      if Assigned(LMySelf.FOnEnded) then
        LMySelf.FOnEnded();
    end;
  end;
  FMainSource := LSrc;
  FMainLoop := ALoop;
  FMainDuration := LBuf.duration;
  FMainStartTime := FCtx.currentTime;
  FMainPlaying := True;
  LSrc.start(0);
  PauseOtherPlayback(FMasterGain);
end;

procedure TStudioAudioPlayer.PlayOneShot(const AClip: TAudioClip);
var
  LBuf: TWebAudioBuffer;
  LSrc: TWebAudioBufferSourceNode;
begin
  if (AClip = nil) or (AClip.FrameCount <= 0) then Exit;
  StoreStaticPreview(AClip);
  LBuf := ClipToBuffer(AClip);
  LSrc := FCtx.createBufferSource;
  LSrc.buffer := LBuf;
  LSrc.loop := False;
  LSrc.connect(FMasterGain);
  LSrc.onended := procedure
  var
    I: Integer;
  begin
    LSrc.disconnect;
    for I := 0 to High(FOneShots) do
      if FOneShots[I] = LSrc then
      begin
        FOneShots[I] := FOneShots[High(FOneShots)];
        SetLength(FOneShots, High(FOneShots));
        Break;
      end;
  end;
  LSrc.start(0);
  SetLength(FOneShots, Length(FOneShots) + 1);
  FOneShots[High(FOneShots)] := LSrc;
  PauseOtherPlayback(FMasterGain);
end;

procedure TStudioAudioPlayer.SetLoop(const ALoop: Boolean);
begin
  FMainLoop := ALoop;
  if FMainSource <> nil then
    FMainSource.loop := ALoop;
end;

function TStudioAudioPlayer.PlaybackFraction: Double;
var
  LElapsed: Double;
begin
  if (not FMainPlaying) or (FCtx = nil) or (FMainDuration <= 0) then
    Exit(0);
  LElapsed := FCtx.currentTime - FMainStartTime;
  if LElapsed < 0 then LElapsed := 0;
  if FMainLoop then
    Result := Frac(LElapsed / FMainDuration)
  else
  begin
    Result := LElapsed / FMainDuration;
    if Result > 1 then Result := 1;
  end;
end;

function TStudioAudioPlayer.ReadScopeSamples(const ACount: Integer): TAudioSamples;
var
  I, J, N: Integer;
begin
  N := Max(64, Min(ACount, 1024));
  SetLength(Result, N);
  if (FAnalyser <> nil) and (FScopeBuf <> nil) and FMainPlaying then
  begin
    FAnalyser.getFloatTimeDomainData(FScopeBuf);
    for I := 0 to N - 1 do
      Result[I] := FScopeBuf[I];
    Exit;
  end;
  if (FAnalyser <> nil) and (FScopeBuf <> nil) then
  begin
    FAnalyser.getFloatTimeDomainData(FScopeBuf);
    for I := 0 to N - 1 do
      if Abs(FScopeBuf[I]) > 0.0008 then
      begin
        for J := 0 to N - 1 do
          Result[J] := FScopeBuf[J];
        Exit;
      end;
  end;
  if Length(FLastPreviewLeft) > 0 then
  begin
    for I := 0 to N - 1 do
      Result[I] := FLastPreviewLeft[(I * Length(FLastPreviewLeft)) div N];
  end
  else
    for I := 0 to N - 1 do
      Result[I] := 0;
end;

procedure TriggerBinaryDownload(const ABytes: array of Byte;
  const AMimeType, AFileName: String);
var
  LArr: TJSUint8Array;
  LBlobOpts: TJSBlobInit;
  LBlob: TJSBlob;
  LUrl: String;
  LLink: TJSHTMLAnchorElement;
  I: Integer;
begin
  LArr := TJSUint8Array.new(Length(ABytes));
  for I := 0 to High(ABytes) do
    LArr[I] := ABytes[I];
  LBlobOpts := TJSBlobInit(TJSObject.new);
  TJSObject(LBlobOpts)['type'] := AMimeType;
  LBlob := TJSBlob.new(TJSArray.new(LArr), LBlobOpts);
  LUrl := TJSURL.createObjectURL(LBlob);
  LLink := TJSHTMLAnchorElement(document.createElement('a'));
  LLink.href := LUrl;
  LLink.download := AFileName;
  document.body.appendChild(LLink);
  LLink.click;
  document.body.removeChild(LLink);
  window.setTimeout(procedure begin TJSURL.revokeObjectURL(LUrl); end, 1500);
end;

end.
