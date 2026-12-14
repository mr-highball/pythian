(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.corpus.text;

{$mode delphi}
{$H+}

interface

const
  MaximumCorpusTextBytes = 4096;

type
  {$ifdef pas2js}
  TCorpusText = String;
  {$else}
  TCorpusText = UTF8String;
  {$endif}

{ Exact Unicode scalar text; no normalization. NUL and malformed encodings
  reject, and the UTF-8 representation is bounded to 4096 bytes. }
procedure ValidateCorpusText(const AText: TCorpusText);
{ Canonical UTF-8 byte order for validated identities, independent of target. }
function CompareCorpusText(const ALeft, ARight: TCorpusText): Integer;

implementation

uses
  pythian.audio,
  pythian.text;

procedure ValidateCorpusText(const AText: TCorpusText);
begin
  try
    ValidateScalarText(AText, MaximumCorpusTextBytes, True, False);
  except
    on ETextValidation do
    begin
      raise EAudio.Create('Corpus text must be bounded UTF-8 without NUL bytes');
    end;
  end;
end;

function CompareCorpusText(const ALeft, ARight: TCorpusText): Integer;
begin
  try
    Result := CompareScalarText(ALeft, ARight, MaximumCorpusTextBytes, False);
  except
    on ETextValidation do
    begin
      raise EAudio.Create('Corpus text must be bounded UTF-8 without NUL bytes');
    end;
  end;
end;

end.
