(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_tests_corpus_text;
{$mode delphi}{$H+}{$codepage utf8}
uses SysUtils, pythian.audio, pythian.corpus.text;
const
  { Keep concatenation in the corpus representation. An untyped astral literal
    promotes it through the host Unicode conversion manager on native FPC. }
  CAstralText: TCorpusText = '😀';
var
  LChecks: Integer;
procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise Exception.Create(AMessage);
  end;
  Inc(LChecks);
end;
procedure Reject(const AText: TCorpusText);
var
  LRejected: Boolean;
begin
  LRejected := False;
  try
    ValidateCorpusText(AText);
  except
    on E: EAudio do
    begin
      LRejected := True;
      Check(E.Message = 'Corpus text must be bounded UTF-8 without NUL bytes', 'Error contract');
    end;
  end;
  Check(LRejected, 'Invalid text accepted');
end;
var
  LText: TCorpusText;
  LIndex: Integer;
begin
  ValidateCorpusText('');
  ValidateCorpusText('é東😀é');
  ValidateCorpusText('￿');
  Check(CompareCorpusText('', '😀') < 0, 'UTF-8 scalar order');
  Check(CompareCorpusText('é', 'é') > 0, 'No normalization');
  Check(CompareCorpusText('a', 'ab') < 0, 'Prefix ordering');
  Check(CompareCorpusText('😀', '😀') = 0, 'Astral equality');
  LText := '';
  for LIndex := 1 to 1024 do
  begin
    LText := LText + CAstralText;
  end;
  {$ifdef pas2js}
  Check(Length(LText) = 2048, 'Astral fixture UTF-16 length');
  {$else}
  Check(Length(LText) = 4096, 'Astral fixture UTF-8 byte length');
  {$endif}
  ValidateCorpusText(LText);
  Reject(LText + 'a');
  Reject('abc' + #0);
  {$ifdef pas2js}
  Reject(Chr($D800));
  Reject(Chr($DC00));
  Reject(Chr($D800) + 'x');
  {$else}
  Reject(#$C0#$80);
  Reject(#$ED#$A0#$80);
  Reject(#$F4#$90#$80#$80);
  Reject(#$E2#$82);
  Reject(#$80);
  {$endif}
  WriteLn('Corpus text: ', LChecks, ' checks passed');
end.
