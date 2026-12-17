(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.audio;

{$mode delphi}
{$H+}

interface

uses
  SysUtils;

const
  AudioContractVersion = 1;
  MaximumSampleRate = 384000;
  MaximumClipSamples = 64000000;

type
  EAudio = class(Exception);
  TAudioSamples = array of Single;
  TAudioBytes = array of Byte;

  { Immutable interleaved linear samples. The caller owns each returned clip.
    Finite values outside [-1, 1] preserve mixing headroom until encoding. }
  TAudioClip = class
  strict private
    FSampleRate: Integer;
    FChannels: Integer;
    FSamples: TAudioSamples;
    function GetFrameCount: Integer;
  public
    constructor Create(const ASampleRate, AChannels: Integer;
      const ASamples: TAudioSamples);
    function SampleAt(const AFrame, AChannel: Integer): Single;
    function CopySamples: TAudioSamples;
    property SampleRate: Integer read FSampleRate;
    property Channels: Integer read FChannels;
    property FrameCount: Integer read GetFrameCount;
  end;

{ Convert numbers by value through Pascal parameter assignment. Delphi-mode
  casts on FPC 3.2.2 may reinterpret equal-size operands as raw bits. }
function ToFloat64(const AValue: Double): Double; inline;
function ToFloat32(const AValue: Single): Single; inline;
function IsFiniteSample(const AValue: Double): Boolean; inline;
{ Keep exception construction off the normal path. FPC 3.2 needs a visible
  target to inline RequireFinite in other units. }
procedure RaiseNonFinite(const AName: String);
procedure RequireFinite(const AValue: Double; const AName: String); inline;
procedure ValidateAudioFormat(const ASampleRate, AChannels: Integer);
{ Copy existing sample values without allocation/conversion. Whole dynamic
  arrays may alias, including overlapping ranges of the same array. Both spans
  are validated before any write; invalid spans leave the target unchanged. }
procedure CopyAudioSampleRange(const ASource: TAudioSamples;
  const ASourceIndex: Integer; var ATarget: TAudioSamples;
  const ATargetIndex, ACount: Integer);
function QuantizePcm16(const ASample: Double): SmallInt;
function DownmixMono(const AClip: TAudioClip): TAudioClip;

implementation

uses
  Math;

function ToFloat64(const AValue: Double): Double;
begin
  Result := AValue;
end;

function ToFloat32(const AValue: Single): Single;
begin
  Result := AValue;
end;

procedure CopyAudioSampleRange(const ASource: TAudioSamples;
  const ASourceIndex: Integer; var ATarget: TAudioSamples;
  const ATargetIndex, ACount: Integer);
var
  LIndex: Integer;
begin
  if (ASourceIndex < 0) or (ATargetIndex < 0) or (ACount < 0) or
    (ASourceIndex > Length(ASource)) or (ATargetIndex > Length(ATarget)) then
  begin
    raise EAudio.Create('Audio sample copy range is outside its buffers');
  end;
  if (ACount > Length(ASource) - ASourceIndex) or
    (ACount > Length(ATarget) - ATargetIndex) then
  begin
    raise EAudio.Create('Audio sample copy range is outside its buffers');
  end;
  if ATargetIndex > ASourceIndex then
  begin
    for LIndex := ACount - 1 downto 0 do
      ATarget[ATargetIndex + LIndex] := ASource[ASourceIndex + LIndex];
  end
  else
  begin
    for LIndex := 0 to ACount - 1 do
      ATarget[ATargetIndex + LIndex] := ASource[ASourceIndex + LIndex];
  end;
end;

function IsFiniteSample(const AValue: Double): Boolean; inline;
begin
  {$if defined(ENDIAN_LITTLE) and not defined(PAS2JS)}
  { Only NaN and infinity have all eleven binary64 exponent bits set. }
  Result := (PQWord(@AValue)^ and QWord($7FF0000000000000)) <> QWord($7FF0000000000000);
  {$else}
  Result := (not IsNan(AValue)) and (not IsInfinite(AValue));
  {$endif}
end;

procedure RaiseNonFinite(const AName: String);
begin
  raise EAudio.Create(AName + ' must be finite');
end;

procedure RequireFinite(const AValue: Double; const AName: String); inline;
begin
  if not IsFiniteSample(AValue) then RaiseNonFinite(AName);
end;

procedure ValidateAudioFormat(const ASampleRate, AChannels: Integer);
begin
  if (ASampleRate < 1) or (ASampleRate > MaximumSampleRate) then
  begin
    raise EAudio.Create('Sample rate must be 1..384000 Hz');
  end;
  if (AChannels < 1) or (AChannels > 2) then
  begin
    raise EAudio.Create('Channel count must be mono or stereo');
  end;
end;

constructor TAudioClip.Create(const ASampleRate, AChannels: Integer;
  const ASamples: TAudioSamples);
var
  LIndex: Integer;
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, AChannels);
  if (Length(ASamples) > MaximumClipSamples) or
    (Length(ASamples) mod AChannels <> 0) then
  begin
    raise EAudio.Create('Clip exceeds sample budget or contains a partial frame');
  end;
  for LIndex := 0 to High(ASamples) do
  begin
    RequireFinite(ASamples[LIndex], 'Sample');
  end;
  FSampleRate := ASampleRate;
  FChannels := AChannels;
  FSamples := Copy(ASamples);
end;

function TAudioClip.GetFrameCount: Integer;
begin
  Result := Length(FSamples) div FChannels;
end;

function TAudioClip.SampleAt(const AFrame, AChannel: Integer): Single;
begin
  if (AFrame < 0) or (AFrame >= FrameCount) or
    (AChannel < 0) or (AChannel >= FChannels) then
  begin
    raise EAudio.Create('Sample coordinate outside clip');
  end;
  Result := FSamples[AFrame * FChannels + AChannel];
end;

function TAudioClip.CopySamples: TAudioSamples;
begin
  Result := Copy(FSamples);
end;

function QuantizePcm16(const ASample: Double): SmallInt;
var
  LScaled: Double;
begin
  RequireFinite(ASample, 'Sample');
  if ASample <= -1 then
  begin
    Exit(-32768);
  end;
  if ASample >= 32767 / 32768 then
  begin
    Exit(32767);
  end;
  LScaled := ASample * 32768;
  { Round halves away from zero, independent of the host rounding mode. }
  if LScaled < 0 then
  begin
    Result := Trunc(LScaled - 0.5);
  end
  else
  begin
    Result := Trunc(LScaled + 0.5);
  end;
end;

function DownmixMono(const AClip: TAudioClip): TAudioClip;
var
  LSamples: TAudioSamples;
  LFrame: Integer;
  LLeft: Double;
  LRight: Double;
begin
  if AClip = nil then
  begin
    raise EAudio.Create('Clip is required');
  end;
  SetLength(LSamples, AClip.FrameCount);
  for LFrame := 0 to High(LSamples) do
  begin
    if AClip.Channels = 1 then
    begin
      LSamples[LFrame] := AClip.SampleAt(LFrame, 0);
    end
    else
    begin
      LLeft := AClip.SampleAt(LFrame, 0);
      LRight := AClip.SampleAt(LFrame, 1);
      LSamples[LFrame] := LLeft * 0.5 + LRight * 0.5;
    end;
  end;
  Result := TAudioClip.Create(AClip.SampleRate, 1, LSamples);
end;

end.
