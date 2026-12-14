(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0 AND MIT
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
The MIT notice below applies only to inherited portions.
*)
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
unit pythian.hash;

{$mode delphi}
{$H+}

interface

uses
  pythian.progress,
  Classes,
  pythian.audio;

type
  TSha256Words = array[0..7] of Cardinal;
  TSha256Block = array[0..63] of Byte;
  { Fixed-storage primary accumulator. Updates validate before mutation; Finish
    seals the prefix and is repeatable. Byte/stream/output consumers share its
    compression, padding and byte accounting. It owns no I/O or callback. }
  TSha256Hasher = class
  private
    FState: TSha256Words;
    FBlock: TSha256Block;
    FUsed: Integer;
    FByteCount: Int64;
    FFinished: Boolean;
    FDigest: String;
  public
    constructor Create;
    procedure Update(const ABytes: array of Byte; const AOffset, ACount: SizeInt);
    function Finish: String;
    property ByteCount: Int64 read FByteCount;
    property Finished: Boolean read FFinished;
  end;

{ SHA256 of exact bytes, retaining the Phanes provenance-helper contract.
  Native FIPS 180-4 algorithm with fixed-size working storage and RTL only.
  Digest publication follows the final callback, including forwarded native
  managed result slots. Observer exceptions preserve the caller's old digest. }
function Sha256Bytes(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback = nil): String;
{ Hash exactly AByteCount bytes from the current position, using fixed storage.
  Borrows the stream; short positive reads accumulate. Invalid counts reject
  before reading. pas2js rejects counts above 2^53-1; native permits SHA-256
  byte counts through 2^61-1. Source errors/early EOF may advance position. }
function Sha256Stream(const AStream: TStream; const AByteCount: Int64;
  const AProgress: TWorkProgressCallback = nil): String;

{ Fixed 64-byte lowercase hexadecimal fields, independent of host string
  storage. These do not compute a digest. Validate the complete field and
  canonical hash before touching bytes; no partial write on expected rejection. }
procedure WriteSha256Hex(var ABytes: array of Byte; const AOffset: Integer;
  const AHash: String);
function Sha256HexMatches(const ABytes: array of Byte; const AOffset: Integer;
  const AHash: String): Boolean;

implementation

uses
  pythian.stream.bytes;

type
  TShaState = TSha256Words;
  TShaBlock = TSha256Block;

function AddWords(const A, B: Cardinal): Cardinal; inline;
begin
  {$ifdef pas2js}
  Result := Cardinal((Int64(A) + Int64(B)) mod Int64(4294967296));
  {$else}
  Result := Cardinal((QWord(A) + B) and $FFFFFFFF);
  {$endif}
end;

function RotateRight(const AValue: Cardinal; const ACount: Integer): Cardinal; inline;
begin
  Result := (AValue shr ACount) or (AValue shl (32 - ACount));
end;

procedure Compress(var AState: TShaState; const ABlock: TShaBlock);
const
  CK: array[0..63] of Cardinal = (
    $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5, $3956C25B, $59F111F1, $923F82A4, $AB1C5ED5,
    $D807AA98, $12835B01, $243185BE, $550C7DC3, $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174,
    $E49B69C1, $EFBE4786, $0FC19DC6, $240CA1CC, $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA,
    $983E5152, $A831C66D, $B00327C8, $BF597FC7, $C6E00BF3, $D5A79147, $06CA6351, $14292967,
    $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13, $650A7354, $766A0ABB, $81C2C92E, $92722C85,
    $A2BFE8A1, $A81A664B, $C24B8B70, $C76C51A3, $D192E819, $D6990624, $F40E3585, $106AA070,
    $19A4C116, $1E376C08, $2748774C, $34B0BCB5, $391C0CB3, $4ED8AA4A, $5B9CCA4F, $682E6FF3,
    $748F82EE, $78A5636F, $84C87814, $8CC70208, $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2);
var
  LW: array[0..63] of Cardinal;
  LV: TShaState;
  LIndex: Integer;
  LS0: Cardinal;
  LS1: Cardinal;
  LChoice: Cardinal;
  LMajority: Cardinal;
  LT1: Cardinal;
  LT2: Cardinal;
begin
  for LIndex := 0 to 15 do
  begin
    LW[LIndex] := (Cardinal(ABlock[LIndex * 4]) shl 24) or
      (Cardinal(ABlock[LIndex * 4 + 1]) shl 16) or
      (Cardinal(ABlock[LIndex * 4 + 2]) shl 8) or ABlock[LIndex * 4 + 3];
  end;
  for LIndex := 16 to 63 do
  begin
    LS0 := RotateRight(LW[LIndex - 15], 7) xor RotateRight(LW[LIndex - 15], 18) xor
      (LW[LIndex - 15] shr 3);
    LS1 := RotateRight(LW[LIndex - 2], 17) xor RotateRight(LW[LIndex - 2], 19) xor
      (LW[LIndex - 2] shr 10);
    LW[LIndex] := AddWords(AddWords(LW[LIndex - 16], LS0), AddWords(LW[LIndex - 7], LS1));
  end;
  LV := AState;
  for LIndex := 0 to 63 do
  begin
    LS1 := RotateRight(LV[4], 6) xor RotateRight(LV[4], 11) xor RotateRight(LV[4], 25);
    LChoice := (LV[4] and LV[5]) xor ((not LV[4]) and LV[6]);
    LT1 := AddWords(AddWords(AddWords(AddWords(LV[7], LS1), LChoice), CK[LIndex]), LW[LIndex]);
    LS0 := RotateRight(LV[0], 2) xor RotateRight(LV[0], 13) xor RotateRight(LV[0], 22);
    LMajority := (LV[0] and LV[1]) xor (LV[0] and LV[2]) xor (LV[1] and LV[2]);
    LT2 := AddWords(LS0, LMajority);
    LV[7] := LV[6];
    LV[6] := LV[5];
    LV[5] := LV[4];
    LV[4] := AddWords(LV[3], LT1);
    LV[3] := LV[2];
    LV[2] := LV[1];
    LV[1] := LV[0];
    LV[0] := AddWords(LT1, LT2);
  end;
  for LIndex := 0 to 7 do
  begin
    AState[LIndex] := AddWords(AState[LIndex], LV[LIndex]);
  end;
end;

const
  CInitial: TShaState = (
    $6A09E667, $BB67AE85, $3C6EF372, $A54FF53A, $510E527F, $9B05688C, $1F83D9AB, $5BE0CD19);

function FinishHash(var AState: TShaState; var ABlock: TShaBlock;
  const ARemaining: Integer; const AByteCount: QWord): String;
const
  CHex: String = '0123456789abcdef';
var
  LHighBits: Cardinal;
  LLowBits: Cardinal;
  LIndex: Integer;
  LNibble: Integer;
begin
  ABlock[ARemaining] := $80;
  if ARemaining >= 56 then
  begin
    Compress(AState, ABlock);
    for LIndex := 0 to 63 do
    begin
      ABlock[LIndex] := 0;
    end;
  end;
  LHighBits := Cardinal(AByteCount div 536870912);
  LLowBits := Cardinal((AByteCount mod 536870912) * 8);
  for LIndex := 0 to 3 do
  begin
    ABlock[63 - LIndex] := (LLowBits shr (LIndex * 8)) and $FF;
    ABlock[59 - LIndex] := (LHighBits shr (LIndex * 8)) and $FF;
  end;
  Compress(AState, ABlock);
  Result := '';
  for LIndex := 0 to 7 do
  begin
    for LNibble := 0 to 7 do
    begin
      Result := Result + CHex[((AState[LIndex] shr ((7 - LNibble) * 4)) and $F) + 1];
    end;
  end;
end;

constructor TSha256Hasher.Create;
var
  I: Integer;
begin
  inherited Create;
  for I := 0 to 7 do FState[I] := CInitial[I];
  for I := 0 to 63 do FBlock[I] := 0;
end;

procedure TSha256Hasher.Update(const ABytes: array of Byte;
  const AOffset, ACount: SizeInt);
const
  CMaximumHashBytes: Int64 = {$ifdef pas2js}9007199254740991{$else}2305843009213693951{$endif};
var
  LAt, LRemaining: SizeInt;
  LTake, I: Integer;
begin
  if FFinished then raise EAudio.Create('SHA256 prefix is already finished');
  if (AOffset < 0) or (ACount < 0) or (AOffset > Length(ABytes)) or
    (ACount > Length(ABytes) - AOffset) or
    (FByteCount > CMaximumHashBytes - ACount) then
    raise EAudio.Create('Invalid incremental SHA256 extent');
  LAt := AOffset;
  LRemaining := ACount;
  while LRemaining > 0 do
  begin
    LTake := 64 - FUsed;
    if LRemaining < LTake then LTake := LRemaining;
    {$ifdef pas2js}
    for I := 0 to LTake - 1 do FBlock[FUsed + I] := ABytes[LAt + I];
    {$else}
    Move(ABytes[LAt], FBlock[FUsed], LTake);
    {$endif}
    Inc(FUsed, LTake);
    Inc(LAt, LTake);
    Dec(LRemaining, LTake);
    if FUsed = 64 then
    begin
      Compress(FState, FBlock);
      FUsed := 0;
    end;
  end;
  Inc(FByteCount, ACount);
end;

function TSha256Hasher.Finish: String;
var
  LState: TShaState;
  LBlock: TShaBlock;
  I: Integer;
begin
  if not FFinished then
  begin
    { Explicit value copies also keep actual pas2js instances independent. }
    for I := 0 to 7 do LState[I] := FState[I];
    for I := 0 to 63 do LBlock[I] := FBlock[I];
    for I := FUsed to 63 do LBlock[I] := 0;
    FDigest := FinishHash(LState, LBlock, FUsed, QWord(FByteCount));
    FFinished := True;
  end;
  Result := FDigest;
end;

function Sha256Bytes(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback): String;
var
  LHasher: TSha256Hasher;
  LOffset: SizeInt;
  LCount: Integer;
  LDigest: String;
begin
  ReportWork(AProgress, 'verify_audio_bytes', wuBytes, 0, Length(ABytes));
  LHasher := TSha256Hasher.Create;
  try
    LOffset := 0;
    while LOffset < Length(ABytes) do
    begin
      LCount := 8192;
      if Length(ABytes) - LOffset < LCount then LCount := Length(ABytes) - LOffset;
      LHasher.Update(ABytes, LOffset, LCount);
      Inc(LOffset, LCount);
      if LOffset < Length(ABytes) then
        ReportWork(AProgress, 'verify_audio_bytes', wuBytes, LOffset, Length(ABytes));
    end;
    LDigest := LHasher.Finish;
    ReportWork(AProgress, 'verify_audio_bytes', wuBytes, Length(ABytes), Length(ABytes));
    Result := LDigest;
  finally
    LHasher.Free;
  end;
end;

function Sha256Stream(const AStream: TStream; const AByteCount: Int64;
  const AProgress: TWorkProgressCallback): String;
var
  LHasher: TSha256Hasher;
  LBuffer: TAudioBytes;
  LRemaining: Int64;
  LCount, LRead, LReceived: Integer;
  LDigest: String;
begin
  if (AStream = nil) or (AByteCount < 0) or
    (AByteCount > 2305843009213693951)
    {$ifdef pas2js} or (AByteCount > 9007199254740991) {$endif} then
    raise EAudio.Create('Invalid SHA256 stream or byte count');
  ReportWork(AProgress, 'verify_audio_bytes', wuBytes, 0, AByteCount);
  LHasher := TSha256Hasher.Create;
  try
    SetLength(LBuffer, 8192);
    LRemaining := AByteCount;
    while LRemaining > 0 do
    begin
      LCount := 8192;
      if LRemaining < LCount then LCount := Integer(LRemaining);
      LReceived := 0;
      while LReceived < LCount do
      begin
        LRead := ReadStreamBytes(AStream, LBuffer, LReceived, LCount - LReceived);
        if (LRead <= 0) or (LRead > LCount - LReceived) then
          raise EAudio.Create('SHA256 source ended early or returned an invalid read count');
        Inc(LReceived, LRead);
      end;
      LHasher.Update(LBuffer, 0, LCount);
      Dec(LRemaining, LCount);
      if LRemaining > 0 then
        ReportWork(AProgress, 'verify_audio_bytes', wuBytes, AByteCount - LRemaining, AByteCount);
    end;
    LDigest := LHasher.Finish;
    ReportWork(AProgress, 'verify_audio_bytes', wuBytes, AByteCount, AByteCount);
    Result := LDigest;
  finally
    LHasher.Free;
  end;
end;

procedure RequireSha256HexField(const ALength, AOffset: Integer; const AHash: String);
var
  LIndex: Integer;
begin
  if (AOffset < 0) or (AOffset > ALength - 64) or (Length(AHash) <> 64) then
  begin
    raise EAudio.Create('SHA256 hexadecimal field requires 64 available bytes');
  end;
  for LIndex := 1 to 64 do
  begin
    if not (AHash[LIndex] in ['0'..'9', 'a'..'f']) then
    begin
      raise EAudio.Create('SHA256 hexadecimal field requires canonical lowercase text');
    end;
  end;
end;

procedure WriteSha256Hex(var ABytes: array of Byte; const AOffset: Integer;
  const AHash: String);
var
  LIndex: Integer;
begin
  RequireSha256HexField(Length(ABytes), AOffset, AHash);
  for LIndex := 1 to 64 do
  begin
    ABytes[AOffset + LIndex - 1] := Ord(AHash[LIndex]);
  end;
end;

function Sha256HexMatches(const ABytes: array of Byte; const AOffset: Integer;
  const AHash: String): Boolean;
var
  LIndex: Integer;
begin
  RequireSha256HexField(Length(ABytes), AOffset, AHash);
  for LIndex := 1 to 64 do
  begin
    if ABytes[AOffset + LIndex - 1] <> Ord(AHash[LIndex]) then
    begin
      Exit(False);
    end;
  end;
  Result := True;
end;

end.
