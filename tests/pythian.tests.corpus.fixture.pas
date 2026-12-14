(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tests.corpus.fixture;

{$mode delphi}
{$H+}

interface

uses
  pythian.corpus,
  pythian.granular;

function CreateCorpusFixture(out ASources: TAudioSources): TAcousticCorpusData;
procedure ReleaseFixtureSources(var ASources: TAudioSources);

implementation

uses
  Math,
  pythian.audio,
  pythian.analysis,
  pythian.wave,
  pythian.hash;

procedure ReleaseFixtureSources(var ASources: TAudioSources);
var
  LIndex: Integer;
begin
  for LIndex := 0 to High(ASources) do
  begin
    ASources[LIndex].Free;
  end;
  ASources := nil;
end;

function CreateCorpusFixture(out ASources: TAudioSources): TAcousticCorpusData;
var
  LInfo: TAcousticSourceInfos;
  LSamples: TAudioSamples;
  LOptions: TAnalysisOptions;
  LIndex: Integer;
  LFrame: Integer;
begin
  ASources := nil;
  SetLength(ASources, 2);
  SetLength(LInfo, 2);
  LOptions := DefaultAnalysisOptions;
  LOptions.WindowFrames := 64;
  LOptions.HopFrames := 32;
  try
    for LIndex := 0 to 1 do
    begin
      SetLength(LSamples, 256);
      for LFrame := 0 to High(LSamples) do
      begin
        LSamples[LFrame] := 0.5 * Sin(2 * Pi * (LIndex + 1) * LFrame / 8);
      end;
      ASources[LIndex] := TAudioClip.Create(8192, 1, LSamples);
      LInfo[LIndex].Name := 'tone.wav';
      LInfo[LIndex].Provenance := 'Analytic sine fixture, authored for this test';
      LInfo[LIndex].SampleRate := 8192;
      LInfo[LIndex].Channels := 1;
      LInfo[LIndex].FrameCount := 256;
      LInfo[LIndex].Sha256 := Sha256Bytes(EncodeWavePcm16(ASources[LIndex]));
    end;
    Result := TrainAcousticCorpus(ASources, LInfo, LOptions, 4);
  except
    ReleaseFixtureSources(ASources);
    raise;
  end;
end;

end.
