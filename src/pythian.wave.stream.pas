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
unit pythian.wave.stream;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  pythian.audio,
  pythian.hash,
  pythian.progress;

const
  WaveStreamVersion = 1;
  WaveStreamBlockBytes = 4096;
  MaximumWaveStreamBytes: Int64 = 9007199254740991;
  RiffHeaderBytes = 44;
  Rf64HeaderBytes = 80;

type
  { The sample layout retained by the primary reader. Container metadata and
    source provenance belong to the caller; this describes audio bytes only. }
  TWaveSampleFormat = record
    SampleRate: Integer;
    Channels: Integer;
    FormatTag: Integer;
    EncodingTag: Integer;
    BitsPerSample: Integer;
    ValidBitsPerSample: Integer;
    ChannelMask: Cardinal;
  end;

  { Borrowed blocks must be consumed synchronously in full or raise. A raising
    sink may have emitted a partial block; physical rollback is not promised. }
  TAudioByteSink = class
  public
    procedure WriteBytes(const ABytes: array of Byte); virtual; abstract;
  end;

  TStreamAudioSink = class(TAudioByteSink)
  strict private
    FStream: TStream;
  public
    constructor Create(const AStream: TStream);
    procedure WriteBytes(const ABytes: array of Byte); override;
  end;

  { Borrows the sink. Hashes only fully confirmed blocks; a sink/hash exception
    permanently poisons publication. Finish seals the digest and is repeatable.
    No full output buffer or second read is required. Calls are non-reentrant. }
  THashedAudioByteSink = class(TAudioByteSink)
  private
    FSink: TAudioByteSink;
    FHasher: TSha256Hasher;
    FFailed: Boolean;
    FWriting: Boolean;
    function GetByteCount: Int64;
  public
    constructor Create(const ASink: TAudioByteSink);
    destructor Destroy; override;
    procedure WriteBytes(const ABytes: array of Byte); override;
    function Finish: String;
    property ByteCount: Int64 read GetByteCount;
    property Failed: Boolean read FFailed;
  end;

  { Sequential PCM16 RIFF/RF64 writer extracted from WFC's sink contract.
    Borrows its sink; neither destruction nor Finish closes it. Expected length
    is known before the first write. FrameCount includes confirmed blocks only.
    Input/short-Finish errors are recoverable. Sink or observer exceptions poison
    the writer; already confirmed bytes remain in the borrowed sink. Callbacks
    count validation items and confirmed PCM frames, not successful publication.
    Calls are sequential and non-reentrant, including sink/progress callbacks. }
  TWavePcm16Writer = class
  strict private
    FSink: TAudioByteSink;
    FSampleRate: Integer;
    FChannels: Integer;
    FExpectedFrames: Int64;
    FFrameCount: Int64;
    FFinished: Boolean;
    FFailed: Boolean;
    FWriting: Boolean;
    FProgress: TWorkProgressCallback;
    FIsRF64: Boolean;
    FDitherEnabled: Boolean;
    FDitherState: Cardinal;
    FBuffer: TAudioBytes;
    procedure CheckWritable;
    procedure Observe(const AStage: String; const AUnits: TWorkUnit;
      const ADone, ATotal: Int64);
    function NextDitherDelta: Double;
    procedure WriteBuffer(const AFrames: Integer);
    procedure Append(const AClip: TAudioClip; const ASamples: array of Single);
  public
    constructor Create(const ASink: TAudioByteSink; const ASampleRate, AChannels: Integer;
      const AExpectedFrames: Int64; const AProgress: TWorkProgressCallback = nil);
    { Enables deterministic triangular-PDF (TPDF) ±1 LSB dithering prior to
      16-bit PCM quantization. Default is off for bit-exact legacy compatibility. }
    procedure EnableDither(const AEnabled: Boolean;
      const ASeed: Cardinal = $9E3779B9);
    procedure AppendClip(const AClip: TAudioClip);
    { Interleaved borrowed samples; callers keep them unchanged until return. }
    procedure AppendSamples(const ASamples: array of Single);
    procedure Finish;
    property SampleRate: Integer read FSampleRate;
    property Channels: Integer read FChannels;
    property ExpectedFrames: Int64 read FExpectedFrames;
    property FrameCount: Int64 read FFrameCount;
    property Finished: Boolean read FFinished;
    property Failed: Boolean read FFailed;
    property IsRF64: Boolean read FIsRF64;
  end;

procedure WriteWavePcm16(const AStream: TStream; const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback = nil);
{ Shared header for native streaming and bounded device captures whose final
  frame count becomes known only at stop. Owns validation and RIFF/RF64 choice. }
function WavePcm16Header(const ASampleRate, AChannels: Integer;
  const AFrames: Int64): TAudioBytes;
{ Shared RIFF/RF64 container for unchanged integer PCM or IEEE32 sample bytes.
  Extensible precision/speaker layout survives. Float audio includes fact.
  Data length is frames*channels*container width; an odd data payload needs one
  zero pad byte after it, included in the RIFF size but not the data chunk size. }
function WaveSampleHeader(const AFormat: TWaveSampleFormat;
  const AFrames: Int64): TAudioBytes;
{ Exact complete RIFF/RF64 extent through the same header validation. }
function WavePcm16ByteCount(const ASampleRate, AChannels: Integer;
  const AFrames: Int64): Int64;

implementation

uses
  Math,
  pythian.binary,
  pythian.stream.bytes;

const
  DWordMaximum: Int64 = 4294967295;

function WavePcm16ByteCount(const ASampleRate, AChannels: Integer;
  const AFrames: Int64): Int64;
begin
  Result := Length(WavePcm16Header(ASampleRate, AChannels, AFrames)) +
    AFrames * AChannels * 2;
end;

procedure PutTag(var ABytes: TAudioBytes; const AOffset: Integer; const ATag: String);
var
  LIndex: Integer;
begin
  for LIndex := 1 to Length(ATag) do
  begin
    ABytes[AOffset + LIndex - 1] := Ord(ATag[LIndex]);
  end;
end;

constructor TStreamAudioSink.Create(const AStream: TStream);
begin
  inherited Create;
  if AStream = nil then
  begin
    raise EAudio.Create('Audio sink requires a stream');
  end;
  FStream := AStream;
end;

constructor THashedAudioByteSink.Create(const ASink: TAudioByteSink);
begin
  inherited Create;
  if ASink = nil then
    raise EAudio.Create('Hashed audio sink requires a sink');
  FSink := ASink;
  FHasher := TSha256Hasher.Create;
end;

destructor THashedAudioByteSink.Destroy;
begin
  FHasher.Free;
  inherited Destroy;
end;

function THashedAudioByteSink.GetByteCount: Int64;
begin
  Result := FHasher.ByteCount;
end;

procedure THashedAudioByteSink.WriteBytes(const ABytes: array of Byte);
begin
  if FWriting or FFailed or FHasher.Finished then
    raise EAudio.Create('Hashed audio sink is busy, failed or finished');
  if Length(ABytes) > MaximumWaveStreamBytes - FHasher.ByteCount then
    raise EAudio.Create('Hashed audio sink exceeds exact byte extent');
  FWriting := True;
  try
    try
      FSink.WriteBytes(ABytes);
      FHasher.Update(ABytes, 0, Length(ABytes));
    except
      FFailed := True;
      raise;
    end;
  finally
    FWriting := False;
  end;
end;

function THashedAudioByteSink.Finish: String;
begin
  if FWriting or FFailed then
    raise EAudio.Create('Cannot finish a busy or failed hashed audio sink');
  Result := FHasher.Finish;
end;

procedure TStreamAudioSink.WriteBytes(const ABytes: array of Byte);
var
  LWritten: Integer;
begin
  if Length(ABytes) > 0 then
  begin
    LWritten := WriteStreamBytes(FStream, ABytes, 0, Length(ABytes));
    if LWritten <> Length(ABytes) then
    begin
      raise EAudio.Create('Incomplete WAVE stream write');
    end;
  end;
end;

constructor TWavePcm16Writer.Create(const ASink: TAudioByteSink;
  const ASampleRate, AChannels: Integer; const AExpectedFrames: Int64;
  const AProgress: TWorkProgressCallback);
begin
  inherited Create;
  if ASink = nil then
  begin
    raise EAudio.Create('WAVE writer requires a sink');
  end;
  FSink := ASink;
  FSampleRate := ASampleRate;
  FChannels := AChannels;
  FExpectedFrames := AExpectedFrames;
  FProgress := AProgress;
  FBuffer := WavePcm16Header(ASampleRate, AChannels, AExpectedFrames);
  FIsRF64 := Length(FBuffer) = Rf64HeaderBytes;
  WriteBuffer(0);
end;

procedure TWavePcm16Writer.CheckWritable;
begin
  if FWriting then
  begin
    raise EAudio.Create('Sink callbacks cannot reenter a WAVE writer');
  end;
  if FFailed then
  begin
    raise EAudio.Create('A previous WAVE sink write failed');
  end;
  if FFinished then
  begin
    raise EAudio.Create('WAVE writer has already finished');
  end;
end;

procedure TWavePcm16Writer.WriteBuffer(const AFrames: Integer);
begin
  FWriting := True;
  try
    try
      FSink.WriteBytes(FBuffer);
      Inc(FFrameCount, AFrames);
      Observe('write_wave_pcm16', wuFrames, FFrameCount, FExpectedFrames);
    except
      FFailed := True;
      raise;
    end;
  finally
    FWriting := False;
  end;
end;

procedure TWavePcm16Writer.Observe(const AStage: String; const AUnits: TWorkUnit;
  const ADone, ATotal: Int64);
begin
  try
    ReportWork(FProgress, AStage, AUnits, ADone, ATotal);
  except
    FFailed := True;
    raise;
  end;
end;

function WavePcm16Header(const ASampleRate, AChannels: Integer;
  const AFrames: Int64): TAudioBytes;
var LFormat: TWaveSampleFormat;
begin
  LFormat := Default(TWaveSampleFormat);
  LFormat.SampleRate := ASampleRate;
  LFormat.Channels := AChannels;
  LFormat.FormatTag := 1;
  LFormat.EncodingTag := 1;
  LFormat.BitsPerSample := 16;
  LFormat.ValidBitsPerSample := 16;
  Result := WaveSampleHeader(LFormat, AFrames);
end;

function WaveSampleHeader(const AFormat: TWaveSampleFormat;
  const AFrames: Int64): TAudioBytes;
var
  LDataBytes: Int64;
  LFormatOffset: Integer;
  LDataOffset: Integer;
  LFormatBytes, LHeaderBytes, LFactBytes, LAlign, LPad: Integer;
  LIsRF64: Boolean;
begin
  ValidateAudioFormat(AFormat.SampleRate, AFormat.Channels);
  if not (AFormat.BitsPerSample in [8, 16, 24, 32]) or
    ((AFormat.FormatTag <> 1) and (AFormat.FormatTag <> 3) and (AFormat.FormatTag <> $FFFE)) or
    (AFormat.ValidBitsPerSample < 1) or
    (AFormat.ValidBitsPerSample > AFormat.BitsPerSample) or
    not ((AFormat.EncodingTag = 1) or ((AFormat.EncodingTag = 3) and
      (AFormat.BitsPerSample = 32) and (AFormat.ValidBitsPerSample = 32))) then
    raise EAudio.Create('Unsupported WAVE sample layout');
  if AFormat.FormatTag <> $FFFE then
  begin
    if (AFormat.EncodingTag <> AFormat.FormatTag) or
      (AFormat.ValidBitsPerSample <> AFormat.BitsPerSample) or (AFormat.ChannelMask <> 0) then
      raise EAudio.Create('Ordinary WAVE format cannot carry extensible sample fields');
  end
  else if (AFormat.ChannelMask <> 0) and
    not (((AFormat.Channels = 1) and (AFormat.ChannelMask = 4)) or
      ((AFormat.Channels = 2) and (AFormat.ChannelMask = 3))) then
    raise EAudio.Create('Unsupported extensible WAVE speaker layout');
  LAlign := AFormat.Channels * (AFormat.BitsPerSample div 8);
  LFormatBytes := 16;
  if AFormat.FormatTag = $FFFE then LFormatBytes := 40;
  LFactBytes := 0;
  if AFormat.EncodingTag = 3 then LFactBytes := 12;
  LHeaderBytes := 28 + LFormatBytes + LFactBytes;
  if (AFrames < 0) or (AFrames >
    (MaximumWaveStreamBytes - LHeaderBytes - 37) div LAlign) or
    (AFrames <> Trunc(AFrames)) then
    raise EAudio.Create('WAVE expected length exceeds exact file-size envelope');
  LDataBytes := AFrames * LAlign;
  LPad := LDataBytes mod 2;
  LIsRF64 := LDataBytes + LPad > DWordMaximum - LHeaderBytes + 8;
  if LIsRF64 then
  begin
    { EBU Tech 3306 v1.1, section 3.4 and Annex A.2. This encodes the RF64
      size extension, not broadcast metadata or multichannel speaker layouts. }
    Inc(LHeaderBytes, 36);
    SetLength(Result, LHeaderBytes);
    PutTag(Result, 0, 'RF64');
    WriteUnsignedLE(Result, 4, 4, DWordMaximum);
    PutTag(Result, 8, 'WAVE');
    PutTag(Result, 12, 'ds64');
    WriteUnsignedLE(Result, 16, 4, 28);
    WriteUnsignedLE(Result, 20, 8, LDataBytes + LPad + LHeaderBytes - 8);
    WriteUnsignedLE(Result, 28, 8, LDataBytes);
    WriteUnsignedLE(Result, 36, 8, AFrames);
    WriteUnsignedLE(Result, 44, 4, 0);
    LFormatOffset := 48;
  end
  else
  begin
    SetLength(Result, LHeaderBytes);
    PutTag(Result, 0, 'RIFF');
    WriteUnsignedLE(Result, 4, 4, LDataBytes + LPad + LHeaderBytes - 8);
    PutTag(Result, 8, 'WAVE');
    LFormatOffset := 12;
  end;
  LDataOffset := LFormatOffset + 8 + LFormatBytes + LFactBytes;
  PutTag(Result, LFormatOffset, 'fmt ');
  WriteUnsignedLE(Result, LFormatOffset + 4, 4, LFormatBytes);
  WriteUnsignedLE(Result, LFormatOffset + 8, 2, AFormat.FormatTag);
  WriteUnsignedLE(Result, LFormatOffset + 10, 2, AFormat.Channels);
  WriteUnsignedLE(Result, LFormatOffset + 12, 4, AFormat.SampleRate);
  WriteUnsignedLE(Result, LFormatOffset + 16, 4, AFormat.SampleRate * LAlign);
  WriteUnsignedLE(Result, LFormatOffset + 20, 2, LAlign);
  WriteUnsignedLE(Result, LFormatOffset + 22, 2, AFormat.BitsPerSample);
  if LFormatBytes = 40 then
  begin
    WriteUnsignedLE(Result, LFormatOffset + 24, 2, 22);
    WriteUnsignedLE(Result, LFormatOffset + 26, 2, AFormat.ValidBitsPerSample);
    WriteUnsignedLE(Result, LFormatOffset + 28, 4, AFormat.ChannelMask);
    WriteUnsignedLE(Result, LFormatOffset + 32, 4, AFormat.EncodingTag);
    WriteUnsignedLE(Result, LFormatOffset + 36, 4, $00100000);
    WriteUnsignedLE(Result, LFormatOffset + 40, 4, $AA000080);
    WriteUnsignedLE(Result, LFormatOffset + 44, 4, $719B3800);
  end;
  if LFactBytes <> 0 then
  begin
    PutTag(Result, LDataOffset - 12, 'fact');
    WriteUnsignedLE(Result, LDataOffset - 8, 4, 4);
    WriteUnsignedLE(Result, LDataOffset - 4, 4, Min(AFrames, DWordMaximum));
  end;
  PutTag(Result, LDataOffset, 'data');
  if LIsRF64 then
  begin
    WriteUnsignedLE(Result, LDataOffset + 4, 4, DWordMaximum);
  end
  else
  begin
    WriteUnsignedLE(Result, LDataOffset + 4, 4, LDataBytes);
  end;
end;

procedure TWavePcm16Writer.EnableDither(const AEnabled: Boolean;
  const ASeed: Cardinal);
begin
  FDitherEnabled := AEnabled;
  if ASeed <> 0 then
    FDitherState := ASeed
  else
    FDitherState := $9E3779B9;
end;

function TWavePcm16Writer.NextDitherDelta: Double;
var
  X: Cardinal;
  U1, U2: Double;
begin
  { Deterministic portable xorshift32 generator (identical across native FPC & pas2js) }
  X := FDitherState;
  X := (X xor (X shl 13)) and $FFFFFFFF;
  X := (X xor (X shr 17)) and $FFFFFFFF;
  X := (X xor (X shl 5)) and $FFFFFFFF;
  FDitherState := X;
  U1 := (X and $FFFFFF) * (1.0 / 16777216.0);
  X := (X xor (X shl 13)) and $FFFFFFFF;
  X := (X xor (X shr 17)) and $FFFFFFFF;
  X := (X xor (X shl 5)) and $FFFFFFFF;
  FDitherState := X;
  U2 := (X and $FFFFFF) * (1.0 / 16777216.0);
  Result := (U1 - U2) / 32768.0;
end;

procedure TWavePcm16Writer.Append(const AClip: TAudioClip; const ASamples: array of Single);
var
  LCount: Integer;
  LOffset: Integer;
  LFrames: Integer;
  LIndex: Integer;
  LSample: Integer;
  LVal: Double;
begin
  CheckWritable;
  if AClip <> nil then
  begin
    if (AClip.SampleRate <> FSampleRate) or (AClip.Channels <> FChannels) then
    begin
      raise EAudio.Create('Clip format does not match WAVE writer');
    end;
    LCount := AClip.FrameCount;
  end
  else
  begin
    if (Length(ASamples) mod FChannels <> 0) or (Length(ASamples) > MaximumClipSamples) then
    begin
      raise EAudio.Create('Sample block contains a partial frame or exceeds block-input budget');
    end;
    LCount := Length(ASamples) div FChannels;
  end;
  if LCount > FExpectedFrames - FFrameCount then
  begin
    raise EAudio.Create('Append exceeds declared WAVE frame count');
  end;
  if AClip = nil then
  begin
    FWriting := True;
    try
      Observe('validate_wave_samples', wuItems, 0, Length(ASamples));
      for LIndex := 0 to High(ASamples) do
      begin
        RequireFinite(ASamples[LIndex], 'Borrowed WAVE sample');
        if Assigned(FProgress) and (((LIndex + 1) mod 4096 = 0) or
          (LIndex = High(ASamples))) then
          Observe('validate_wave_samples', wuItems, LIndex + 1, Length(ASamples));
      end;
    finally
      FWriting := False;
    end;
  end;
  LOffset := 0;
  while LOffset < LCount do
  begin
    LFrames := Min(LCount - LOffset, WaveStreamBlockBytes div (FChannels * 2));
    SetLength(FBuffer, LFrames * FChannels * 2);
    for LIndex := 0 to LFrames * FChannels - 1 do
    begin
      if AClip <> nil then
        LVal := AClip.SampleAt(LOffset + LIndex div FChannels, LIndex mod FChannels)
      else
        LVal := ASamples[LOffset * FChannels + LIndex];
      if FDitherEnabled then
        LVal := LVal + NextDitherDelta;
      LSample := QuantizePcm16(LVal);
      if LSample < 0 then
      begin
        Inc(LSample, 65536);
      end;
      FBuffer[LIndex * 2] := LSample and $FF;
      FBuffer[LIndex * 2 + 1] := LSample shr 8;
    end;
    WriteBuffer(LFrames);
    Inc(LOffset, LFrames);
  end;
end;

procedure TWavePcm16Writer.AppendClip(const AClip: TAudioClip);
begin
  CheckWritable;
  if AClip = nil then
  begin
    raise EAudio.Create('WAVE append requires a clip');
  end;
  Append(AClip, []);
end;

procedure TWavePcm16Writer.AppendSamples(const ASamples: array of Single);
begin
  Append(nil, ASamples);
end;

procedure TWavePcm16Writer.Finish;
begin
  if FWriting then
  begin
    raise EAudio.Create('Sink callbacks cannot reenter a WAVE writer');
  end;
  if FFailed then
  begin
    raise EAudio.Create('A previous WAVE sink write failed');
  end;
  if FFinished then
  begin
    Exit;
  end;
  if FFrameCount <> FExpectedFrames then
  begin
    raise EAudio.Create('WAVE stream is short of its declared frame count');
  end;
  FFinished := True;
end;

procedure WriteWavePcm16(const AStream: TStream; const AClip: TAudioClip;
  const AProgress: TWorkProgressCallback);
var
  LSink: TStreamAudioSink;
  LWriter: TWavePcm16Writer;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('WAVE output requires a clip');
  end;
  LSink := TStreamAudioSink.Create(AStream);
  try
    LWriter := TWavePcm16Writer.Create(LSink, AClip.SampleRate,
      AClip.Channels, AClip.FrameCount, AProgress);
    try
      LWriter.AppendClip(AClip);
      LWriter.Finish;
    finally
      LWriter.Free;
    end;
  finally
    LSink.Free;
  end;
end;

end.
