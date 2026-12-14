(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.files;

{$mode delphi}
{$H+}

interface

uses
  pythian.audio,
  pythian.analysis;

type
  TWaveAnalysisInfo = record
    Sha256: String;
    SampleRate: Integer;
    Channels: Integer;
    FrameCount: Integer;
  end;

{ Bounded samples and hashing, with the existing learner source/work budgets.
  File remains open denying writes where supported; a second digest detects
  ordinary intervening changes. Concurrent source modification is unsupported. }
function AnalyzeWaveSource(const AFileName: String; const AOptions: TAnalysisOptions;
  out AInfo: TWaveAnalysisInfo): TAudioFeatures;

{ Native tool boundary: hashes precisely the bytes passed to the WAV decoder. }
function LoadWaveSource(const AFileName: String; out ASha256: String): TAudioClip;
function HashAudioBytes(const ABytes: TAudioBytes): String;
function HashText(const AText: String): String;
{ Writes exactly the supplied native bytes, independent of code-page tags. }
procedure WriteTextFile(const AFileName: String; const AText: RawByteString);
function ReadFileBytes(const AFileName: String; const AMaximumBytes: Integer): TAudioBytes;
procedure WriteFileBytes(const AFileName: String; const ABytes: TAudioBytes);

implementation

uses
  Classes,
  SysUtils,
  pythian.hash,
  pythian.wave,
  pythian.wave.read,
  pythian.analysis.wave, pythian.tools.path;

function AnalyzeWaveSource(const AFileName: String; const AOptions: TAnalysisOptions;
  out AInfo: TWaveAnalysisInfo): TAudioFeatures;
var
  LStream: TFileStream;
  LReader: TWaveFrameReader;
  LInfo: TWaveAnalysisInfo;
  LFeatures: TAudioFeatures;
  LSize: Int64;
  LCount: Integer;
  LWork: Int64;
begin
  AInfo := Default(TWaveAnalysisInfo);
  LStream := TFileStream.Create(NativeFilePath(AFileName), fmOpenRead or fmShareDenyWrite);
  try
    LSize := LStream.Size;
    if (LSize < 12) or (LSize > MaximumWaveBytes) then
    begin
      raise EAudio.Create('WAVE source file exceeds learner size envelope');
    end;
    LReader := TWaveFrameReader.Create(LStream);
    try
      if LReader.FrameCount > MaximumClipSamples div LReader.Channels then
      begin
        raise EAudio.Create('WAVE source exceeds learner sample budget');
      end;
      LInfo.SampleRate := LReader.SampleRate;
      LInfo.Channels := LReader.Channels;
      LInfo.FrameCount := Integer(LReader.FrameCount);
      PlanAudioAnalysis(LInfo.FrameCount, LInfo.Channels, AOptions, LCount, LWork);
      LStream.Position := 0;
      LInfo.Sha256 := Sha256Stream(LStream, LSize);
      LFeatures := AnalyzeWave(LReader, AOptions);
      LStream.Position := 0;
      if (LStream.Size <> LSize) or
        (Sha256Stream(LStream, LSize) <> LInfo.Sha256) then
      begin
        raise EAudio.Create('WAVE source changed during analysis');
      end;
      Result := LFeatures;
      AInfo := LInfo;
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;
end;

function HashAudioBytes(const ABytes: TAudioBytes): String;
begin
  Result := Sha256Bytes(ABytes);
end;

function ReadFileBytes(const AFileName: String; const AMaximumBytes: Integer): TAudioBytes;
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(NativeFilePath(AFileName), fmOpenRead or fmShareDenyWrite);
  try
    if (AMaximumBytes < 0) or (LStream.Size > AMaximumBytes) then
    begin
      raise EAudio.Create('Input file exceeds byte budget');
    end;
    Result := nil;
    SetLength(Result, LStream.Size);
    if Length(Result) > 0 then
    begin
      LStream.ReadBuffer(Result[0], Length(Result));
    end;
  finally
    LStream.Free;
  end;
end;

procedure WriteFileBytes(const AFileName: String; const ABytes: TAudioBytes);
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(NativeFilePath(AFileName), fmCreate);
  try
    if Length(ABytes) > 0 then
    begin
      LStream.WriteBuffer(ABytes[0], Length(ABytes));
    end;
  finally
    LStream.Free;
  end;
end;

function HashText(const AText: String): String;
var
  LBytes: TAudioBytes;
begin
  SetLength(LBytes, Length(AText));
  if Length(LBytes) > 0 then
  begin
    Move(AText[1], LBytes[0], Length(LBytes));
  end;
  Result := HashAudioBytes(LBytes);
end;

function LoadWaveSource(const AFileName: String; out ASha256: String): TAudioClip;
var
  LStream: TFileStream;
  LBytes: TAudioBytes;
  LHash: String;
begin
  LStream := TFileStream.Create(NativeFilePath(AFileName), fmOpenRead or fmShareDenyWrite);
  try
    if (LStream.Size < 12) or (LStream.Size > MaximumWaveBytes) then
    begin
      raise EAudio.Create('WAVE source file exceeds decoder size envelope');
    end;
    SetLength(LBytes, LStream.Size);
    LStream.ReadBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
  LHash := HashAudioBytes(LBytes);
  Result := DecodeWave(LBytes);
  ASha256 := LHash;
end;

procedure WriteTextFile(const AFileName: String; const AText: RawByteString);
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(NativeFilePath(AFileName), fmCreate);
  try
    if Length(AText) > 0 then
    begin
      LStream.WriteBuffer(AText[1], Length(AText));
    end;
  finally
    LStream.Free;
  end;
end;

end.
