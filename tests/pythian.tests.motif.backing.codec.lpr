(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianMotifBackingCodecTests;

{$mode delphi}
{$H+}

uses
  SysUtils, fpjson, pythian.audio, pythian.wfc.style.learner,
  pythian.tools.studio.style.json, pythian.tools.studio.instrumental.settings;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then raise Exception.Create(AMessage);
end;

function Fixture: TLearnedMotifBank;
begin
  Result := DefaultLearnedMotifBank;
  Result.Valid := True;
  Result.SourcePhraseCount := 1;
  SetLength(Result.Motifs, 1);
  Result.Motifs[0].Weight := 1;
  Result.Motifs[0].ExampleCount := 1;
  with Result.Motifs[0].Examples[0] do
  begin
    SourceId := '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    SampleRate := 48000;
    FirstFrame := 1000;
    EndFrame := 4200;
    Backing.SplitFrame := 2600;
    Backing.Known := $FFFF;
    Backing.Silent := $0002;
    Backing.BassAttack := $0001;
    Backing.BassHold := $0004;
    Backing.Kit[0] := $0008;
    Backing.Kit[1] := $0010;
    Backing.Kit[2] := $0020;
  end;
end;

procedure ExpectReadFailure(const AJson: TJSONObject; const AMessage: String);
var
  Rejected: Boolean;
  Bank: TLearnedMotifBank;
begin
  Rejected := False;
  try
    Bank := DecodeLearnedMotifBank(AJson);
    if Length(Bank.Motifs) > 100000 then WriteLn('unreachable');
  except
    on EAudio do Rejected := True;
  end;
  Check(Rejected, AMessage);
end;

procedure ExpectWriteFailure(const ABank: TLearnedMotifBank; const AMessage: String);
begin
  try
    EncodeLearnedMotifBank(ABank).Free;
  except
    on EAudio do Exit;
  end;
  raise Exception.Create(AMessage);
end;

var
  Bank, Loaded: TLearnedMotifBank;
  Json: TJSONObject;
  Example, Backing: TJSONObject;
  Rejected: Boolean;
begin
  Bank := Fixture;
  Check(ValidMotifBacking(Bank.Motifs[0].Examples[0]), 'Invalid test fixture');
  Json := EncodeLearnedMotifBank(Bank);
  try
    Example := Json.Arrays['motifs'].Objects[0].Arrays['examples'].Objects[0];
    Check(Example.Find('backing_v1') <> nil, 'Backing observation was not saved');
    Loaded := DecodeLearnedMotifBank(Json);
    with Loaded.Motifs[0].Examples[0].Backing do
      Check((SplitFrame = 2600) and (Known = $FFFF) and (Silent = $0002) and
        (BassAttack = $0001) and (BassHold = $0004) and (Kit[0] = $0008) and
        (Kit[1] = $0010) and (Kit[2] = $0020), 'Backing changed on save/load');

    Backing := Example.Objects['backing_v1'];
    Backing.Strings['silent'] := 'not-a-mask';
    ExpectReadFailure(Json, 'Wrong backing field type accepted');
    Backing.Integers['silent'] := $0002;
    Backing.Int64s['known'] := 65536;
    ExpectReadFailure(Json, 'Out-of-range mask accepted');
    Backing.Integers['known'] := $FFFF;
    Backing.Arrays['kit'].Delete(2);
    ExpectReadFailure(Json, 'Malformed kit accepted');
    Example.Delete('backing_v1');
    Loaded := DecodeLearnedMotifBank(Json);
    Check(Loaded.Motifs[0].Examples[0].Backing.SplitFrame = 0,
      'Absent legacy backing invented evidence');
  finally
    Json.Free;
  end;

  Bank := Fixture;
  Bank.Motifs[0].Examples[0].Backing.SplitFrame := 0;
  ExpectWriteFailure(Bank, 'Invalid nonempty backing encoded');
  Bank := Fixture;
  SetLength(Bank.Motifs[0].Examples[0].TouchSteps, 1);
  ExpectWriteFailure(Bank, 'Partial source touch span encoded');
  Bank := Fixture;
  Bank.Motifs[0].SubCount[15] := 4;
  ExpectWriteFailure(Bank, 'Invalid final step touch count encoded');
  Json := TJSONObject.Create;
  try
    Json.Booleans['match_phrase_backing'] := False;
    ValidateStudioMultiGraphOverrides(Json);
    Json.Booleans['match_phrase_backing'] := True;
    ValidateStudioMultiGraphOverrides(Json);
    Json.Strings['match_phrase_backing'] := 'true';
    Rejected := False;
    try
      ValidateStudioMultiGraphOverrides(Json);
    except
      on EAudio do Rejected := True;
    end;
    Check(Rejected, 'Non-Boolean phrase matching request accepted');
  finally
    Json.Free;
  end;
  WriteLn('PASS motif backing JSON codec and Studio option');
end.
