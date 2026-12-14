(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.activity;

{$mode delphi}
{$H+}

interface

uses
  pythian.activity,
  pythian.corpus,
  wfc_music_sequence,
  wfc_sequence;

{ Explicit activity projection onto WFC's real rest/attack/hold contract.
  One cell is one analysis hop in samples; no beat grid is inferred. }
function ProjectAcousticRhythm(const AActions: TAcousticActions): TWfcMusicRhythmCells;
function LearnAcousticRhythmModel(const ACorpus: TAcousticCorpusData;
  const AOptions: TActivityOptions; const AOrder: Integer = 2): TWfcSequenceModel;

implementation

uses
  pythian.audio,
  pythian.analysis,
  wfc_model,
  wfc_sequence_learn;

function ProjectAcousticRhythm(const AActions: TAcousticActions): TWfcMusicRhythmCells;
var
  LIndex: Integer;
begin
  if Length(AActions) > MaximumAnalysisFrames then
  begin
    raise EAudio.Create('Acoustic rhythm projection exceeds feature budget');
  end;
  Result := nil;
  SetLength(Result, Length(AActions));
  for LIndex := 0 to High(AActions) do
  begin
    case AActions[LIndex] of
      aaSilence:
      begin
        Result[LIndex] := MakeWfcMusicRhythmCell(wmcaRest);
      end;
      aaOnset:
      begin
        Result[LIndex] := MakeWfcMusicRhythmCell(wmcaAttack);
      end;
      aaSustain:
      begin
        Result[LIndex] := MakeWfcMusicRhythmCell(wmcaHold);
      end;
    end;
  end;
end;

function LearnAcousticRhythmModel(const ACorpus: TAcousticCorpusData;
  const AOptions: TActivityOptions; const AOrder: Integer): TWfcSequenceModel;
var
  LSamples: TWfcSequenceSamples;
  LRecording: TAcousticRecording;
  LActivity: TAcousticActivity;
  LIndex: Integer;
begin
  if (ACorpus = nil) or (AOrder < 1) or (AOrder > 4) then
  begin
    raise EAudio.Create('Acoustic rhythm learning requires a corpus and order 1..4');
  end;
  ValidateActivityOptions(AOptions);
  SetLength(LSamples, ACorpus.SourceCount);
  for LIndex := 0 to High(LSamples) do
  begin
    LRecording := ACorpus.RecordingAt(LIndex);
    LActivity := AnalyzeAcousticActivity(LRecording.Features, ACorpus.Options,
      LRecording.Info.FrameCount, AOptions);
    LSamples[LIndex] := MakeWfcSequenceSample(
      EncodeWfcMusicRhythmCells(ProjectAcousticRhythm(LActivity.Actions)));
  end;
  Result := LearnSequenceModelCorpus(LSamples, AOrder, wmbOpen);
end;

end.
