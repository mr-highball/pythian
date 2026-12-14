(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.path;

{$mode delphi}{$H+}

interface

{ Canonical UTF-8 OS boundary. Logical identities remain unchanged. Raw bytes
  prevent host code-page conversion; invalid UTF-8 falls back to the tagged
  native filename encoding. Windows uses its extended Unicode filesystem API. }
function NativeFilePath(const APath: RawByteString): RawByteString;

implementation

uses SysUtils, pythian.audio;

function NativeFilePath(const APath: RawByteString): RawByteString;
{$IFDEF MSWINDOWS}
var
  LWide: UnicodeString;
  LEncoded: RawByteString;
  LValidUTF8: Boolean;
  I: Integer;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LWide := UTF8Decode(APath);
  LEncoded := UTF8Encode(LWide);
  LValidUTF8 := Length(LEncoded) = Length(APath);
  if LValidUTF8 and (Length(APath) > 0) then
    LValidUTF8 := CompareByte(LEncoded[1], APath[1], Length(APath)) = 0;
  { Compare bytes explicitly: an ANSI/UTF-8 string comparison can reinterpret
    canonical UTF-8 through the host code page and select a false fallback. }
  if not LValidUTF8 then LWide := UnicodeString(APath);
  LWide := ExpandFileName(LWide);
  for I := 1 to Length(LWide) do
    if LWide[I] = '/' then LWide[I] := '\';
  if Copy(LWide, 1, 4) = '\\.\' then
    raise EAudio.Create('Native filesystem paths cannot name Windows devices');
  if Copy(LWide, 1, 4) <> '\\?\' then
  begin
    if Copy(LWide, 1, 2) = '\\' then
    begin
      Delete(LWide, 1, 2);
      Insert('\\?\UNC\', LWide, 1);
    end
    else Insert('\\?\', LWide, 1);
  end;
  Result := UTF8Encode(LWide);
  {$ELSE}
  Result := APath;
  {$ENDIF}
end;

end.
