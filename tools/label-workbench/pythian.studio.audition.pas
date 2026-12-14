(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.audition;

{$mode delphi}
{$H+}

interface

uses
  JS,
  Web,
  SysUtils;

function AuditionAudioPath(const AJob: String; const APart: Integer;
  const AMaster: String): String;
function IsAuditionHash(const S: String): Boolean;
function WavTagMatches(const AHash, ATag: String): Boolean;

implementation

function AuditionAudioPath(const AJob: String; const APart: Integer;
  const AMaster: String): String;
begin
  Result := '/api/studio/instrumental-audio?job=' + encodeURIComponent(AJob) +
    '&part=' + IntToStr(APart);
  if (APart = 6) and (AMaster <> '') then
    Result := Result + '&master=' + encodeURIComponent(AMaster);
end;

function IsAuditionHash(const S: String): Boolean;
var
  I: Integer;
begin
  if Length(S) <> 64 then Exit(False);
  for I := 1 to 64 do
    if Pos(S[I], '0123456789abcdef') = 0 then Exit(False);
  Result := True;
end;

function WavTagMatches(const AHash, ATag: String): Boolean;
begin
  Result := IsAuditionHash(AHash) and (LowerCase(ATag) = '"' + AHash + '"');
end;

end.
