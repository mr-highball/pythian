(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_tests_music_decisions;

{$mode delphi}
{$H+}

uses SysUtils, Classes, pythian.audio, pythian.chord, pythian.text,
  pythian.progress, pythian.hash, pythian.binary, pythian.time, pythian.stream.bytes,
  pythian.music.decisions, pythian.music.replay, pythian.music.controls,
  pythian.music.articulation, pythian.synth, pythian.instrument, pythian.bus,
  pythian.music.stream;

type
  TObserver = class
    CancelStage: String;
    Reader: TMusicDecisionReader;
    ReentryRejected: Boolean;
    procedure Observe(const AWork: TWorkProgress);
  end;
var Checks: Integer;

procedure Check(const AValue: Boolean; const AMessage: String);
begin
  Inc(Checks);
  if not AValue then raise Exception.Create(AMessage);
end;

procedure TObserver.Observe(const AWork: TWorkProgress);
var LChunk: TMusicDecisionChunk;
begin
  if (Reader <> nil) and not ReentryRejected then
  begin
    try Reader.TryNext(LChunk);
    except on EAudio do ReentryRejected := True; end;
  end;
  if AWork.Stage = CancelStage then raise EAudio.Create('Deliberate cancellation');
end;

function Chunk: TMusicDecisionChunk;
var LChunk: TMusicDecisionChunk; I: Integer;
begin
  LChunk := Default(TMusicDecisionChunk);
  LChunk.Version := MusicDecisionVersion;
  SetLength(LChunk.Previous, 1);
  LChunk.Previous[0] := Default(TChordVoice);
  SetLength(LChunk.Cells, 2);
  for I := 0 to 1 do
  begin
    LChunk.Cells[I].FrameCount := 2000 + I;
    SetLength(LChunk.Cells[I].Parts, 1);
    LChunk.Cells[I].Parts[0] := Default(TChordVoice);
    if I = 0 then LChunk.Cells[I].Parts[0].Action := caAttack
    else LChunk.Cells[I].Parts[0].Action := caHold;
    SetLength(LChunk.Cells[I].Parts[0].Tones, 1);
    LChunk.Cells[I].Parts[0].Tones[0].Pitch := 60;
    LChunk.Cells[I].Parts[0].Tones[0].Velocity := 83;
  end;
  SetLength(LChunk.Providers, 1);
  LChunk.Providers[0].Key := ScalarText($1F3B5);
  SetLength(LChunk.Providers[0].Tokens, 2);
  SetLength(LChunk.Providers[0].States, 2);
  LChunk.Providers[0].Tokens[0] := 'attack:60:83';
  LChunk.Providers[0].Tokens[1] := 'hold:60:83';
  LChunk.Providers[0].States[0] := 7;
  LChunk.Providers[0].States[1] := 11;
  Result := LChunk;
end;

procedure RejectChunk(const AChunk: TMusicDecisionChunk);
var LRejected: Boolean;
begin
  LRejected := False;
  try ValidateMusicDecisionChunk(AChunk);
  except on EAudio do LRejected := True; end;
  Check(LRejected, 'Malformed musical decisions reject');
end;

procedure CheckViews;
var
  LFirst: TMusicDecisionChunk;
  LSecond: TMusicDecisionChunk;
  LJoined: TMusicDecisionChunk;
  LSlice: TMusicDecisionChunk;
  LBad: TMusicDecisionChunk;
  LRejected: Boolean;
  I: Integer;
begin
  LFirst := Chunk;
  LSecond := CopyMusicDecisionChunk(LFirst);
  LSecond.FirstCell := 2;
  LSecond.StartFrame := 4001;
  LSecond.Previous := CopyChordFrame(LFirst.Cells[1].Parts);
  LJoined := AppendMusicDecisionChunk(LFirst, LSecond);
  Check((Length(LJoined.Cells) = 4) and (MusicDecisionFrameCount(LJoined) = 8002),
    'Bounded musical views join exact unequal cell clocks');
  LSlice := SliceMusicDecisionChunk(LJoined, 2, 2);
  Check(Sha256Bytes(EncodeMusicDecisions(LSlice)) = Sha256Bytes(EncodeMusicDecisions(LSecond)),
    'A musical slice retains the actual original clock, predecessor and provider records');
  LSlice.Cells[0].Parts[0].Tones[0].Pitch := 72;
  LSlice.Providers[0].Tokens[0] := 'detached';
  LJoined.Previous[0].Action := caAttack;
  LJoined.Cells[2].Parts[0].Tones[0].Pitch := 84;
  LJoined.Providers[0].States[2] := 99;
  Check((LFirst.Previous[0].Action = caRest) and
    (LSecond.Cells[0].Parts[0].Tones[0].Pitch = 60) and
    (LSecond.Providers[0].States[0] = 7) and
    (LSecond.Providers[0].Tokens[0] = 'attack:60:83'),
    'Join and slice detach nested arrays from both sources');
  for I := 0 to 4 do
  begin
    LBad := CopyMusicDecisionChunk(LSecond);
    case I of
      0: LBad.FirstCell := 3;
      1: LBad.StartFrame := 4002;
      2: LBad.Previous[0] := Default(TChordVoice);
      3: LBad.Providers[0].Key := 'other';
      4: SetLength(LBad.Providers, 0);
    end;
    LRejected := False;
    try LJoined := AppendMusicDecisionChunk(LFirst, LBad);
    except on EAudio do LRejected := True end;
    Check(LRejected, 'A bounded musical view rejects altered clocks, predecessor or provider identity');
  end;
  LRejected := False;
  try LSlice := SliceMusicDecisionChunk(LFirst, 1, 2);
  except on EAudio do LRejected := True end;
  Check(LRejected, 'A musical slice cannot overrun its source');
  LJoined := CopyMusicDecisionChunk(LFirst);
  for I := 1 to (MaximumMusicDecisionCells div 2) - 1 do
  begin
    LSecond.FirstCell := I * 2;
    LSecond.StartFrame := I * 4001;
    LJoined := AppendMusicDecisionChunk(LJoined, LSecond);
  end;
  LSecond.FirstCell := MaximumMusicDecisionCells;
  LSecond.StartFrame := (MaximumMusicDecisionCells div 2) * 4001;
  LRejected := False;
  try LJoined := AppendMusicDecisionChunk(LJoined, LSecond);
  except on EAudio do LRejected := True end;
  Check(LRejected, 'Joining does not exceed the portable decision cell budget');
end;

procedure CheckExpression;
var A, B, C: TMusicDecisionChunk; I: Integer; LRejected: Boolean;
begin
  A := Chunk;
  A.Version := MusicDecisionExpressionVersion;
  for I := 0 to High(A.Cells) do
  begin
    SetLength(A.Cells[I].Expression, 1);
    A.Cells[I].Expression[0] := DefaultMusicalExpression;
    A.Cells[I].Expression[0].VelocityPercent := 50 + I * 100;
  end;
  B := DecodeMusicDecisions(EncodeMusicDecisions(A));
  Check((B.Version = 2) and (B.Cells[0].Expression[0].VelocityPercent = 50) and
    (B.Cells[1].Expression[0].VelocityPercent = 150) and
    SameMusicDecisionFrame(B.Cells[0].Parts, A.Cells[0].Parts),
    'Expression records preserve both performance and unchanged logical tokens');
  C := CopyMusicDecisionChunk(B);
  C.Cells[0].Expression[0].VelocityPercent := 75;
  Check(B.Cells[0].Expression[0].VelocityPercent = 50, 'Expression copies detach');
  C := SliceMusicDecisionChunk(B, 1, 1);
  C.Cells[0].Expression[0].VelocityPercent := 65;
  Check(B.Cells[1].Expression[0].VelocityPercent = 150, 'Expression slices detach');
  C := Chunk;
  C.FirstCell := 2;
  C.StartFrame := 4001;
  C.Previous := B.Cells[1].Parts;
  C := AppendMusicDecisionChunk(B, C);
  Check((C.Version = 2) and (C.Cells[2].Expression[0].VelocityPercent = 100),
    'Mixed views promote source-only cells to explicit neutral performance');
  for I := 0 to 3 do
  begin
    C := CopyMusicDecisionChunk(B);
    case I of
      0: C.Version := 1;
      1: C.Cells[0].Expression := nil;
      2: C.Cells[0].Expression[0].VelocityPercent := 201;
      3: C.Cells[0].Expression[0].GatePercent := 80;
    end;
    LRejected := False;
    try EncodeMusicDecisions(C); except on EAudio do LRejected := True end;
    Check(LRejected, 'Invalid or hidden expression rejects before publication');
  end;
  Check((MusicalExpressionVelocity(83, 50) = 42) and
    (MusicalExpressionVelocity(127, 200) = 127), 'Primary velocity rounds and saturates');
end;

procedure CheckArticulation;
var
  LChunks: TMusicDecisionChunks;
  LHead, LNext, LRead, LBad: TMusicDecisionChunk;
  LStorage: TAudioBytesStream;
  LWriter: TMusicDecisionWriter;
  LReader: TMusicDecisionReader;
  LObserver: TObserver;
  LRejected: Boolean;
  LBefore: Int64;
  I: Integer;
begin
  SetLength(LChunks, 1);
  LChunks[0] := Chunk;
  LHead := Chunk;
  Check(not TryArticulateMusicDecisions(LChunks, [75], [0], False, LHead) and
    (LHead.Version = 1), 'Unknown held span waits without publishing a guessed gate');
  Check(TryArticulateMusicDecisions(LChunks, [75], [0], True, LHead),
    'Only true music end can close an otherwise open held note');
  Check((LHead.Cells[0].Gates[0].SpanFrames = 4001) and
    (LHead.Cells[0].Gates[0].GateFrames = 3000), 'Unequal final cell keeps its exact complete span');
  SetLength(LChunks, 2);
  LChunks[1] := Chunk;
  LChunks[1].FirstCell := 2;
  LChunks[1].StartFrame := 4001;
  LChunks[1].Previous := CopyChordFrame(LChunks[0].Cells[1].Parts);
  LChunks[1].Cells[0].FrameCount := 1000;
  LChunks[1].Cells[0].Parts[0].Action := caHold;
  LChunks[1].Cells[1].FrameCount := 1999;
  LChunks[1].Cells[1].Parts[0] := Default(TChordVoice);
  Check(TryArticulateMusicDecisions(LChunks, [75], [0], False, LHead) and
    (LHead.Version = 3) and (LHead.Cells[0].Gates[0].SpanFrames = 5001) and
    (LHead.Cells[0].Gates[0].GateFrames = 3750),
    'Actual committed future rest resolves a held note across prefixes');
  LBad := CopyMusicDecisionChunk(LHead);
  LBad.Cells[0].Gates[0].JoinPrevious := True;
  RejectChunk(LBad);
  LBad.Version := MusicDecisionJoinVersion;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check(LRead.Cells[0].Gates[0].JoinPrevious and not LRead.Cells[1].Gates[0].JoinPrevious and
    (LRead.Cells[0].Gates[0].GateFrames = 3750), 'V4 join is independent of the exact release');
  LBad.Cells[0].Gates[0].ToneHz[1] := 720;
  RejectChunk(LBad);
  LBad.Version := MusicDecisionToneVersion;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check((LRead.Cells[0].Gates[0].ToneHz[1] = 720) and
    (LRead.Cells[0].Gates[0].ToneHz[0] = 0) and LRead.Cells[0].Gates[0].JoinPrevious,
    'V5 measurement must preserve unavailable samples and the connected attack');
  LBad.Cells[0].Gates[0].PitchCents[0] := -35;
  LBad.Cells[0].Gates[0].PitchCents[3] := 35;
  RejectChunk(LBad);
  LBad.Version := MusicDecisionPitchVersion;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check((LRead.Cells[0].Gates[0].PitchCents[0] = -35) and
    (LRead.Cells[0].Gates[0].PitchCents[3] = 35) and
    (LRead.Cells[0].Gates[0].ToneHz[1] = 720) and LRead.Cells[0].Gates[0].JoinPrevious,
    'V6 signed pitch motion lost tone or join');
  LBad.Cells[1].Gates[0].PitchCents := LBad.Cells[0].Gates[0].PitchCents;
  RejectChunk(LBad);
  LBad.Cells[1].Gates[0].PitchCents := Default(TMusicPitchCurve);
  LBad.Cells[0].Gates[0].PitchCents[4] := 25;
  RejectChunk(LBad);
  LBad.Cells[0].Gates[0].PitchCents := Default(TMusicPitchCurve);
  LBad.Cells[0].Gates[0].PitchCents[0] := -101;
  LBad.Cells[0].Gates[0].PitchCents[1] := 101;
  RejectChunk(LBad);
  LBad.Cells[0].Gates[0].PitchCents := Default(TMusicPitchCurve);
  LBad.Cells[1].Gates[0].ToneHz[2] := 820;
  RejectChunk(LBad);
  LBad.Version := MusicDecisionHeldToneVersion;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check((LRead.Cells[1].Parts[0].Action = caHold) and
    (LRead.Cells[1].Gates[0].ToneHz[2] = 820) and
    (LRead.Cells[1].Gates[0].Mode = mgUnspecified) and
    (LRead.Cells[0].Gates[0].GateFrames = 3750),
    'V7 must keep the held curve and the original attack timing');
  LBad.Cells[1].Gates[0].ToneHz[2] := 3101;
  RejectChunk(LBad);
  LBad.Cells[1].Gates[0].ToneHz[2] := 0;
  LBad.Cells[0].Gates[0].ToneHz[1] := 1;
  RejectChunk(LBad);
  LBad.Cells[0].Gates[0].ToneHz[1] := 0;
  LBad.Cells[1].Gates[0].JoinPrevious := True;
  RejectChunk(LBad);
  LBad := CopyMusicDecisionChunk(LHead);
  for I := 0 to 1 do
  begin
    SetLength(LBad.Cells[I].Parts[0].Tones, 2);
    LBad.Cells[I].Parts[0].Tones[1].Pitch := 67;
    LBad.Cells[I].Parts[0].Tones[1].Velocity := 79;
  end;
  LBad.Cells[0].Gates[0].Timing.DelayFrames := 110;
  LBad.Cells[0].Gates[0].Timing.StrumStepFrames := -487;
  LBad.Version := MusicDecisionHeldToneVersion;
  RejectChunk(LBad);
  LBad.Version := MusicDecisionTimingVersion;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check((LRead.Cells[0].Gates[0].Timing.DelayFrames = 110) and
    (LRead.Cells[0].Gates[0].Timing.StrumStepFrames = -487) and
    (LRead.Cells[0].Gates[0].GateFrames = 3750), 'Signed strum or gate lost in V8');
  LBad.Cells[0].Gates[0].Timing.StrumStepFrames := 1890;
  RejectChunk(LBad);
  LBad.Cells[0].Gates[0].Timing.StrumStepFrames := 1889;
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LBad));
  Check(LRead.Cells[0].Gates[0].Timing.StrumStepFrames = 1889, 'Last in-window string');
  LBad.Cells[1].Gates[0].Timing.DelayFrames := 1;
  RejectChunk(LBad);
  LBad.Cells[1].Gates[0].Timing.DelayFrames := 0;
  LBad.Cells[0].Gates[0].Timing.DelayFrames := -1;
  RejectChunk(LBad);
  LBad := CopyMusicDecisionChunk(LHead);
  LBad.Version := MusicDecisionTimingVersion;
  LBad.Cells[0].Gates[0].Timing.StrumStepFrames := 1;
  RejectChunk(LBad);
  LBad.Cells[0].Gates[0].Timing.StrumStepFrames := -500;
  LBad.Cells[0].Gates[0].Timing.DelayFrames := 10;
  Check(FitAttackTiming(LBad.Cells[0].Gates[0].Timing, 3, 500, 101).StrumStepFrames = -45,
    'Splice failed to fit the sweep within the shorter release');
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LHead));
  Check(not LRead.Cells[0].Gates[0].JoinPrevious, 'V3 invented a join');
  Check((LRead.Cells[0].Expression[0].GatePercent = 75) and
    (LRead.Cells[0].Gates[0].GateFrames = 3750), 'V3 retains exact release and its control lineage');
  LRead.Cells[0].Gates[0].GateFrames := 1;
  Check(LHead.Cells[0].Gates[0].GateFrames = 3750, 'Decoded timing arrays are detached');
  LRead := SliceMusicDecisionChunk(LHead, 0, 1);
  LRead.Cells[0].Gates[0].GateFrames := 1;
  Check(LHead.Cells[0].Gates[0].GateFrames = 3750, 'Sliced timing arrays are detached');
  LBad := CopyMusicDecisionChunk(LHead);
  Inc(LBad.Cells[0].Gates[0].GateFrames);
  RejectChunk(LBad);
  LBad := CopyMusicDecisionChunk(LHead);
  LBad.Version := 2;
  RejectChunk(LBad);
  LChunks[0] := LChunks[1];
  SetLength(LChunks, 1);
  Check(TryArticulateMusicDecisions(LChunks, [75], [0], True, LNext),
    'Continuation holds carry no new attack gate');
  LStorage := TAudioBytesStream.Create(65536);
  LWriter := TMusicDecisionWriter.Create(LStorage);
  LReader := nil;
  try
    LWriter.Append(LHead);
    LRejected := False;
    try LWriter.Seal; except on EAudio do LRejected := True end;
    Check(LRejected, 'A journal cannot seal before its declared logical note ends');
    LBad := CopyMusicDecisionChunk(LNext);
    Inc(LBad.Cells[0].FrameCount);
    LBefore := LStorage.Size;
    LRejected := False;
    try LWriter.Append(LBad); except on EAudio do LRejected := True end;
    Check(LRejected and (LStorage.Size = LBefore) and (LWriter.FrameCount = 4001),
      'Contradictory cross-record hold rejects without publishing bytes or clocks');
    LWriter.Append(LNext);
    Check(Length(LWriter.Seal) = 64, 'Complete cross-prefix note seals normally');
    LStorage.Position := 0;
    LReader := TMusicDecisionReader.Create(LStorage);
    Check(LReader.TryNext(LRead) and (LRead.Cells[0].Gates[0].GateFrames = 3750),
      'Journal reader retains performed gate');
    Check(LReader.TryNext(LRead) and LReader.AtEnd and (LReader.FrameCount = 7000),
      'Journal reader validates the real cross-record note end');
  finally
    LReader.Free;
    LWriter.Free;
    LStorage.Free;
  end;
  LChunks[0] := Chunk;
  LHead := Chunk;
  LObserver := TObserver.Create;
  try
    LObserver.CancelStage := 'music_articulation';
    LRejected := False;
    try TryArticulateMusicDecisions(LChunks, [75], [0], True, LHead, LObserver.Observe);
    except on EAudio do LRejected := True end;
    Check(LRejected and (LHead.Version = 1), 'Cancelled resolution leaves its output unchanged');
  finally
    LObserver.Free;
  end;
  Check((MusicalExpressionGateLength(1, 1) = 1) and
    (MusicalExpressionGateLength(Int64(9007199254740991), 75) = Int64(6755399441055743)),
    'Percentage mapping retains one frame and avoids unsafe wide products');
  Check(TryArticulateMusicDecisions(LChunks, [75], [600], False, LHead) and
    (LHead.Cells[0].Gates[0].Mode = mgOneShot) and
    (LHead.Cells[0].Gates[0].GateFrames = 450), 'One-shot default span needs no guessed logical end');
  SetLength(LChunks, MaximumMusicArticulationCells div 2 + 1);
  for I := 0 to High(LChunks) do
  begin
    LChunks[I] := Chunk;
    LChunks[I].FirstCell := I * 2;
    LChunks[I].StartFrame := I * 4001;
    if I > 0 then LChunks[I].Previous := CopyChordFrame(LChunks[I - 1].Cells[1].Parts);
  end;
  LRejected := False;
  try TryArticulateMusicDecisions(LChunks, [75], [0], True, LHead);
  except on EAudio do LRejected := True end;
  Check(LRejected, 'Articulation cannot buffer beyond its explicit committed-cell bound');
end;

procedure CheckReplayInput(const AJournal: TStream);
var
  LInput: TMusicReplayInput;
  LCell: TMusicDecisionCell;
  LRejected: Boolean;
  I: Integer;

  procedure RejectNext(const AMessage: String);
  begin
    LRejected := False;
    try LCell := LInput.ReadCell;
    except on EAudio do LRejected := True; end;
    Check(LRejected, AMessage);
  end;

begin
  AJournal.Position := 0;
  LInput := TMusicReplayInput.Create(AJournal, 8002);
  try
    LCell := LInput.ReadCell;
    Check((LCell.Parts[0].Action = caAttack) and (LInput.Stats.DecodedCells = 2) and
      (LInput.Stats.ReadCells = 1) and (LInput.Stats.ReadFrames = 2000) and
      (LInput.Stats.Chunks = 1), 'Replay reads only the first chunk on demand');
    for I := 2 to 4 do
    begin
      LCell := LInput.ReadCell;
      Check(LCell.Parts[0].Action = caHold, 'Replay preserves a hold across chunks');
    end;
    Check((LInput.Stats.Chunks = 2) and (LInput.Stats.MaximumQueuedCells = 2) and
      (LInput.Stats.ReadCells = 4) and (LInput.Stats.ReadFrames = 8002),
      'Replay queue peak counts the largest loaded chunk, independent of total length');
  finally
    LInput.Free;
  end;
  AJournal.Position := 0;
  LInput := TMusicReplayInput.Create(AJournal, 4001);
  try
    LCell := LInput.ReadCell;
    RejectNext('A trailing chunk rejects before the apparent last cell is consumed');
    RejectNext('A failed playback input cannot be resumed');
    Check(LInput.Stats.ReadCells = 1, 'Rejected cell never advances the consumed clock');
  finally
    LInput.Free;
  end;
  AJournal.Position := 0;
  LInput := TMusicReplayInput.Create(AJournal, 4000);
  try
    RejectNext('Reject a chunk crossing the declared music clock');
    Check(LInput.Stats.ReadCells = 0, 'Oversized chunk exposes no cells');
  finally
    LInput.Free;
  end;
  AJournal.Position := 0;
  LInput := TMusicReplayInput.Create(AJournal, 8003);
  try
    for I := 1 to 4 do LCell := LInput.ReadCell;
    RejectNext('A short journal cannot manufacture a missing frame');
  finally
    LInput.Free;
  end;
end;

procedure CheckRepeatedLegatoBoundary;
var
  LSource, LTail: TMusicDecisionChunks;
  LFirst, LRepeat, LRest, LRead: TMusicDecisionChunk;
  LStorage: TAudioBytesStream;
  LWriter: TMusicDecisionWriter;
  LReader: TMusicDecisionReader;
  LReplay: TMusicReplayInput;
  LCell: TMusicDecisionCell;
  LActions: array[0..5] of TChordAction;
  I: Integer;
begin
  SetLength(LSource, 3);
  LSource[0] := Chunk;
  LSource[1] := Chunk;
  LSource[1].FirstCell := 2;
  LSource[1].StartFrame := 4001;
  LSource[1].Previous := CopyChordFrame(LSource[0].Cells[1].Parts);
  LSource[1].Cells[0].FrameCount := 1000;
  LSource[1].Cells[1].FrameCount := 1500;
  LSource[2] := Chunk;
  LSource[2].FirstCell := 4;
  LSource[2].StartFrame := 6501;
  LSource[2].Previous := CopyChordFrame(LSource[1].Cells[1].Parts);
  LSource[2].Cells[0].FrameCount := 800;
  LSource[2].Cells[0].Parts[0] := Default(TChordVoice);
  LSource[2].Cells[1].FrameCount := 700;
  LSource[2].Cells[1].Parts[0] := Default(TChordVoice);

  Check(TryArticulateMusicDecisions(LSource, [75], [0], False, LFirst),
    'A committed repeated attack must close the preceding held attack');
  Check((LFirst.Cells[0].Gates[0].SpanFrames = 4001) and
    (LFirst.Cells[0].Gates[0].GateFrames = 3000) and
    not LFirst.Cells[0].Gates[0].JoinPrevious,
    'The first bounded gate ends at the repeated attack, not after its legato continuation');

  SetLength(LTail, 2);
  LTail[0] := CopyMusicDecisionChunk(LSource[1]);
  LTail[1] := CopyMusicDecisionChunk(LSource[2]);
  Check(TryArticulateMusicDecisions(LTail, [75], [0], False, LRepeat),
    'A committed rest must close the repeated held attack');
  LRepeat.Version := MusicDecisionJoinVersion;
  LRepeat.Cells[0].Gates[0].JoinPrevious := True;
  ValidateMusicDecisionChunk(LRepeat);
  Check((LRepeat.Cells[0].Gates[0].SpanFrames = 2500) and
    (LRepeat.Cells[0].Gates[0].GateFrames = 1875) and
    LRepeat.Cells[0].Gates[0].JoinPrevious and
    not LRepeat.Cells[1].Gates[0].JoinPrevious,
    'Legato marks only the repeated attack and retains its own bounded release');

  SetLength(LTail, 1);
  LTail[0] := CopyMusicDecisionChunk(LSource[2]);
  Check(TryArticulateMusicDecisions(LTail, [75], [0], True, LRest) and
    (LRest.Cells[0].Parts[0].Action = caRest) and
    (LRest.Cells[0].Gates[0].Mode = mgUnspecified) and
    not LRest.Cells[0].Gates[0].JoinPrevious,
    'A rest boundary cannot acquire an attack gate or legato mark');

  LStorage := TAudioBytesStream.Create(65536);
  LWriter := TMusicDecisionWriter.Create(LStorage);
  LReader := nil;
  LReplay := nil;
  try
    LWriter.Append(LFirst);
    LWriter.Append(LRepeat);
    LWriter.Append(LRest);
    Check(Length(LWriter.Seal) = 64, 'Repeated legato journal seals on its exact rest boundary');
    LStorage.Position := 0;
    LReader := TMusicDecisionReader.Create(LStorage);
    Check(LReader.TryNext(LRead) and (LRead.Cells[0].Gates[0].GateFrames = 3000),
      'Journal replay retains the first held attack gate');
    Check(LReader.TryNext(LRead) and LRead.Cells[0].Gates[0].JoinPrevious and
      (LRead.Cells[0].Gates[0].GateFrames = 1875),
      'Journal replay retains the distinct repeated legato attack');
    Check(LReader.TryNext(LRead) and LReader.AtEnd and
      (LReader.CellCount = 6) and (LReader.FrameCount = 8001),
      'Journal replay closes on the six-cell attack, repeat, hold and rest clock');
    FreeAndNil(LReader);

    LStorage.Position := 0;
    LReplay := TMusicReplayInput.Create(LStorage, 8001);
    for I := 0 to 5 do
    begin
      LCell := LReplay.ReadCell;
      LActions[I] := LCell.Parts[0].Action;
      if I = 0 then Check(LCell.Gates[0].GateFrames = 3000, 'Cell replay lost first bounded gate');
      if I = 2 then Check(LCell.Gates[0].JoinPrevious and
        (LCell.Gates[0].GateFrames = 1875), 'Cell replay lost repeated legato gate');
      if I >= 4 then Check((LCell.Parts[0].Action = caRest) and
        not LCell.Gates[0].JoinPrevious, 'Cell replay turned a rest into legato articulation');
    end;
    Check((LActions[0] = caAttack) and (LActions[1] = caHold) and
      (LActions[2] = caAttack) and (LActions[3] = caHold) and
      (LActions[4] = caRest) and (LActions[5] = caRest) and
      (LReplay.Stats.ReadFrames = 8001) and (LReplay.Stats.MaximumQueuedCells = 2),
      'Bounded replay preserves the exact attack/hold/repeat/hold/rest sequence across records');
  finally
    LReplay.Free;
    LReader.Free;
    LWriter.Free;
    LStorage.Free;
  end;
end;

procedure CheckPerformedLengths;
var
  LLogical: TMusicDecisionChunks;
  LOpen, LRepeat, LRead, LHold: TMusicDecisionChunk;
  LInput, LOutput: TAudioBytesStream;
  LWriter, LSink: TMusicDecisionWriter;
  LReader: TMusicDecisionReader;
  LStats: TMusicLengthEdit;
  I: Integer;
  LRejected: Boolean;
  LOriginalSmall, LOriginalLarge, LNeutral, LShortSmall, LShortLarge: TAudioSamples;

  function Render(const AStorage: TAudioBytesStream; const APull: Integer): TAudioSamples;
  var
    LSettings: array[0..0] of TBusSettings;
    LGraph: TBusGraph;
    LZone: TInstrumentZone;
    LInstrument: TInstrument;
    LBinding: TInstrumentStreamBinding;
    LOptions: TInstrumentStreamOptions;
    LReplay: TMusicDecisionReplay;
    LBlock: TAudioSamples;
    LOutputs: TBusSampleBlocks;
    LFirst, J: Integer;
  begin
    Result := nil;
    AStorage.Position := 0;
    LSettings[0] := DefaultBusSettings;
    LGraph := TBusGraph.Create(8000, LSettings);
    LZone := Default(TInstrumentZone);
    LZone.MaximumKey := 127;
    LZone.MinimumVelocity := 1;
    LZone.MaximumVelocity := 127;
    LZone.Voice := DefaultSynthVoice;
    LZone.Voice.Envelope.AttackSeconds := 0.002;
    LZone.Voice.Envelope.DecaySeconds := 0.003;
    LZone.Voice.Envelope.SustainLevel := 0.6;
    LZone.Voice.Envelope.ReleaseSeconds := 0.005;
    LInstrument := TInstrument.Create([LZone]);
    LBinding := Default(TInstrumentStreamBinding);
    LBinding.Instrument := LInstrument;
    LBinding.MaximumTones := 1;
    LOptions := DefaultInstrumentStreamOptions(12003);
    LOptions.TailFrames := 80;
    LReplay := TMusicDecisionReplay.Create(AStorage, [LBinding], LGraph, LOptions);
    try
      while LReplay.ReadOutputs(APull, [], LBlock, LOutputs) do
      begin
        LFirst := Length(Result);
        SetLength(Result, LFirst + Length(LBlock));
        for J := 0 to High(LBlock) do Result[LFirst + J] := LBlock[J];
      end;
      Check(LReplay.State = issCompleted, 'Decision replay completes the performed journal');
      Check(LReplay.Stats.ReadFrames = 12003, 'Decision replay consumes the exact music clock');
    finally
      LReplay.Free;
      LInstrument.Free;
      LGraph.Free;
    end;
  end;

  function SameSamples(const A, B: TAudioSamples): Boolean;
  var J: Integer;
  begin
    Result := Length(A) = Length(B);
    if not Result then Exit;
    for J := 0 to High(A) do
      if A[J] <> B[J] then Exit(False);
  end;

  procedure WritePair;
  begin
    LInput.Size := 0;
    LInput.Position := 0;
    LWriter := TMusicDecisionWriter.Create(LInput);
    try
      LWriter.Append(LOpen);
      LWriter.Append(LHold);
      LWriter.Append(LRepeat);
      LWriter.Seal;
    finally
      LWriter.Free;
    end;
  end;

  procedure Limit(const APercent: Integer);
  begin
    LInput.Position := 0;
    LOutput.Size := 0;
    LOutput.Position := 0;
    LReader := TMusicDecisionReader.Create(LInput);
    try
      LSink := TMusicDecisionWriter.Create(LOutput);
      try
        LStats := LimitPerformedNoteLengths(LReader, [APercent], LSink.Append);
        LSink.Seal;
      finally
        LSink.Free;
      end;
    finally
      LReader.Free;
    end;
  end;

begin
  SetLength(LLogical, 1);
  LLogical[0] := Chunk;
  Check(TryArticulateMusicDecisions(LLogical, [100], [0], True, LOpen),
    'Prepare neutral performed cells');
  LOpen.Version := MusicDecisionTimingVersion;
  LOpen.Cells[0].Gates[0].Timing.DelayFrames := 121;
  LOpen.Cells[0].Gates[0].ToneHz[0] := 550;
  LOpen.Cells[0].Gates[0].PitchCents[0] := 3;
  LOpen.Cells[0].Gates[0].PitchCents[1] := -3;
  LHold := CopyMusicDecisionChunk(LOpen);
  LHold.Previous := CopyChordFrame(LOpen.Cells[1].Parts);
  LHold.Cells[0].Parts := CopyChordFrame(LHold.Previous);
  LHold.Cells[0].Gates[0] := Default(TMusicAttackGate);
  LHold.FirstCell := 2;
  LHold.StartFrame := 4001;
  LRepeat := CopyMusicDecisionChunk(LOpen);
  LRepeat.FirstCell := 4;
  LRepeat.StartFrame := 8002;
  LRepeat.Previous := CopyChordFrame(LHold.Cells[1].Parts);
  LRepeat.Cells[0].Expression[0].GatePercent := 40;
  LRepeat.Cells[1].Parts[0] := Default(TChordVoice);
  LRepeat.Cells[0].Gates[0] := MakeMusicAttackGate(LRepeat.Cells[0].FrameCount, 40);
  LRepeat.Cells[0].Gates[0].JoinPrevious := True;

  LInput := TAudioBytesStream.Create(1048576);
  LOutput := TAudioBytesStream.Create(1048576);
  try
    WritePair;
    LOriginalSmall := Render(LInput, 37);
    LOriginalLarge := Render(LInput, 503);
    Check(SameSamples(LOriginalSmall, LOriginalLarge),
      'Primary synth replay is independent of PCM pull boundaries');
    Limit(100);
    Check((LStats.Shortened = 0) and (LStats.PeakCells = 2),
      'Neutral performance preserves all existing releases without lookahead');
    LNeutral := Render(LOutput, 173);
    Check(SameSamples(LOriginalSmall, LNeutral),
      'Neutral note length is sample-identical and does not truncate performance');
    Limit(50);
    Check((LStats.Shortened = 1) and (LStats.PeakCells = 6),
      'Only one note needs shortening across the held record');
    LShortSmall := Render(LOutput, 41);
    LShortLarge := Render(LOutput, 601);
    Check(SameSamples(LShortSmall, LShortLarge),
      'Shortened held and joined notes replay identically at different PCM pulls');
    Check(not SameSamples(LOriginalSmall, LShortSmall),
      'Shortening changes the sounding held note before the repeated attack');
    LOutput.Position := 0;
    LReader := TMusicDecisionReader.Create(LOutput);
    try
      Check(LReader.TryNext(LRead) and (LRead.Cells[0].Gates[0].SpanFrames = 8002) and
        (LRead.Cells[0].Gates[0].GateFrames = 4001) and
        (LRead.Cells[0].Gates[0].Timing.DelayFrames = 121) and
        (LRead.Cells[0].Gates[0].ToneHz[0] = 550) and
        (LRead.Cells[0].Gates[0].PitchCents[1] = -3),
        'Half a four-cell note preserves its timing, tone and pitch');
      Check(LReader.TryNext(LRead) and (LRead.Cells[0].Parts[0].Action = caHold) and
        (LRead.Cells[1].Parts[0].Action = caHold), 'No extra pick at release');
      Check(LReader.TryNext(LRead) and LRead.Cells[0].Gates[0].JoinPrevious and
        (LRead.Cells[0].Gates[0].GateFrames = 800) and
        (LRead.Cells[1].Parts[0].Action = caRest) and LReader.AtEnd,
        'Never extend the shorter repeated pick or erase its following rest');
    finally
      LReader.Free;
    end;
    Limit(25);
    LOutput.Position := 0;
    LReader := TMusicDecisionReader.Create(LOutput);
    try
      Check(LReader.TryNext(LRead) and LReader.TryNext(LRead) and LReader.TryNext(LRead) and
        (LRead.Cells[0].Gates[0].GateFrames = 500) and LRead.Cells[0].Gates[0].JoinPrevious and
        (LRead.Cells[1].Parts[0].Action = caRest),
        'A shorter joined repeat closes before the observed rest');
    finally
      LReader.Free;
    end;
    LRepeat.Cells[0].Gates[0].Timing.DelayFrames := 600;
    WritePair;
    LRejected := False;
    try Limit(25);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'A shorter note cannot move its late pick');
    { The last committed note can still be open at music end. }
    LRepeat.Cells[0].Expression[0].GatePercent := 100;
    LRepeat.Cells[0].Gates[0] := Default(TMusicAttackGate);
    LRepeat.Cells[1].Parts := CopyChordFrame(LOpen.Cells[1].Parts);
    WritePair;
    Limit(50);
    LOutput.Position := 0;
    LReader := TMusicDecisionReader.Create(LOutput);
    try
      Check(LReader.TryNext(LRead) and LReader.TryNext(LRead) and LReader.TryNext(LRead) and
        (LRead.Cells[0].Gates[0].SpanFrames = 4001) and
        (LRead.Cells[0].Gates[0].GateFrames = 2000) and LReader.AtEnd,
        'Music end closes a previously open hold at its complete played duration');
    finally
      LReader.Free;
    end;
    LInput.Size := 0;
    LInput.Position := 0;
    LWriter := TMusicDecisionWriter.Create(LInput);
    try
      LWriter.Append(LOpen);
      for I := 1 to MaximumMusicArticulationCells div 2 do
      begin
        LHold.FirstCell := I * 2;
        LHold.StartFrame := I * 4001;
        LWriter.Append(LHold);
      end;
      LWriter.Seal;
    finally
      LWriter.Free;
    end;
    LRejected := False;
    try Limit(50);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LOutput.Size = 0), 'Reject an unbounded hold without guessing its duration');
  finally
    LOutput.Free;
    LInput.Free;
  end;
end;

procedure Run;
var
  A, B, C: TMusicDecisionChunk;
  LBytes, LBad, LExpected: TAudioBytes;
  LStorage, LTiny: TAudioBytesStream;
  LWriter, LFailed: TMusicDecisionWriter;
  LReader: TMusicDecisionReader;
  LObserver: TObserver;
  LRejected: Boolean;
  LHash: String;
  I: Integer;
begin
  CheckArticulation;
  CheckRepeatedLegatoBoundary;
  CheckPerformedLengths;
  CheckExpression;
  CheckViews;
  A := Chunk;
  ValidateMusicDecisionChunk(A);
  LBytes := EncodeMusicDecisions(A);
  B := DecodeMusicDecisions(LBytes);
  Check((B.Version = 1) and (B.Cells[1].Parts[0].Action = caHold) and
    (B.Cells[1].Parts[0].Tones[0].Velocity = 83) and
    (B.Providers[0].States[1] = 11) and
    (B.Providers[0].Key = A.Providers[0].Key), 'Clocks, Unicode, actions and latent states roundtrip');
  Check(MusicDecisionFrameCount(B) = 4001, 'Exact cell frame counts survive');
  LExpected := EncodeMusicDecisions(B);
  Check(Sha256Bytes(LBytes) = Sha256Bytes(LExpected), 'Canonical byte replay');
  WriteLn('Canonical decision digest: ', Sha256Bytes(LBytes));
  B := CopyMusicDecisionChunk(A);
  B.Previous[0].Action := caAttack;
  B.Cells[0].Parts[0].Tones[0].Pitch := 72;
  B.Providers[0].Tokens[0] := 'other';
  B.Providers[0].States[0] := 99;
  Check((A.Previous[0].Action = caRest) and
    (A.Cells[0].Parts[0].Tones[0].Pitch = 60) and
    (A.Providers[0].Tokens[0] = 'attack:60:83') and
    (A.Providers[0].States[0] = 7), 'Nested chunk copies are detached');
  B := CopyMusicDecisionChunk(A);
  B.Cells[1].Parts[0].Tones[0].Pitch := 61;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Cells[0].FrameCount := 0;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Cells[0].FrameCount := -1;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.StartFrame := 1;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Providers[0].States[0] := -1;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  SetLength(B.Cells, MaximumMusicDecisionCells + 1);
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  SetLength(B.Providers, MaximumMusicDecisionProviders + 1);
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  SetLength(B.Providers, 2);
  B.Providers[1] := B.Providers[0];
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Previous[0] := B.Cells[0].Parts[0];
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  SetLength(B.Cells[0].Parts, 2);
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Cells[0].Parts[0].Action := caHold;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.Providers[0].Tokens[0] := StringOfChar('a', 32769);
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.FirstCell := -1;
  RejectChunk(B);
  B := CopyMusicDecisionChunk(A);
  B.FirstCell := 1;
  B.StartFrame := MaximumTimingInteger - 1;
  RejectChunk(B);
  for I := 0 to 2 do
  begin
    LBad := Copy(LBytes);
    case I of
      0: LBad[0] := LBad[0] xor 1;
      1: SetLength(LBad, Length(LBad) - 1);
      2: begin SetLength(LBad, Length(LBad) + 1); LBad[High(LBad)] := 0 end;
    end;
    LRejected := False;
    try B := DecodeMusicDecisions(LBad);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'Corruption, truncation and trailing bytes reject');
  end;
  LBad := Copy(LBytes, 0, Length(LBytes) - 64);
  WriteInt32LE(LBad, 4, 2);
  LHash := Sha256Bytes(LBad);
  SetLength(LBad, Length(LBad) + 64);
  WriteSha256Hex(LBad, Length(LBad) - 64, LHash);
  LRejected := False;
  try B := DecodeMusicDecisions(LBad);
  except on EAudio do LRejected := True; end;
  Check(LRejected, 'A checksum-valid unsupported version still rejects');
  LObserver := TObserver.Create;
  LStorage := TAudioBytesStream.Create(1048576);
  LWriter := TMusicDecisionWriter.Create(LStorage);
  LReader := nil;
  try
    LObserver.CancelStage := 'music_decision_decode';
    B := Default(TMusicDecisionChunk);
    B.Version := 99;
    LRejected := False;
    try B := DecodeMusicDecisions(LBytes, LObserver.Observe);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (B.Version = 99), 'Final decode cancellation preserves the caller');
    LObserver.CancelStage := '';
    LWriter.Append(A);
    C := CopyMusicDecisionChunk(A);
    C.FirstCell := 2;
    C.StartFrame := 4001;
    C.Previous := CopyChordFrame(A.Cells[1].Parts);
    C.Cells[0].Parts[0].Action := caHold;
    LWriter.Append(C);
    Check((LWriter.CellCount = 4) and (LWriter.FrameCount = 8002), 'Sequential journal clocks accumulate');
    B := CopyMusicDecisionChunk(C);
    B.FirstCell := 4;
    B.StartFrame := 8003;
    LRejected := False;
    try LWriter.Append(B);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LWriter.CellCount = 4), 'Clock gaps reject before writing');
    LHash := LWriter.Seal;
    LExpected := LStorage.Snapshot;
    Check((LWriter.ByteCount = Length(LExpected)) and
      (LHash = Sha256Bytes(LExpected)), 'Completed digest binds every framed byte');
    LRejected := False;
    try LWriter.Append(C);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'Sealed journals cannot change');
    CheckReplayInput(LStorage);
    LStorage.Position := 0;
    LReader := TMusicDecisionReader.Create(LStorage);
    LObserver.Reader := LReader;
    Check(LReader.TryNext(B, LObserver.Observe) and LObserver.ReentryRejected,
      'Reader guards observer reentry while publishing one chunk');
    LObserver.Reader := nil;
    Check(LReader.TryNext(B) and (B.FirstCell = 2) and
      (B.Previous[0].Action = caHold), 'Continued holds retain their original predecessor');
    Check(not LReader.TryNext(B) and LReader.AtEnd and
      (LReader.FrameCount = 8002), 'Journal ends on an exact frame/cell boundary');
    FreeAndNil(LReader);
    LStorage.Position := 0;
    LReader := TMusicDecisionReader.Create(LStorage);
    LObserver.CancelStage := 'music_decision_read';
    B.Version := 99;
    LRejected := False;
    try LReader.TryNext(B, LObserver.Observe);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LReader.CellCount = 0) and (B.Version = 99),
      'Cancelled journal publication preserves cursor and caller value');
    LRejected := False;
    try LReader.TryNext(B);
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'A failed journal reader cannot silently resume after consuming bytes');
  finally
    LReader.Free;
    LWriter.Free;
    LStorage.Free;
    LObserver.Free;
  end;
  LTiny := TAudioBytesStream.Create(4);
  LFailed := TMusicDecisionWriter.Create(LTiny);
  LReader := nil;
  try
    LRejected := False;
    try LFailed.Append(A);
    except on EAudio do LRejected := True; end;
    Check(LRejected and (LTiny.Size = 4) and (LFailed.CellCount = 0),
      'A failed bounded sink may retain a partial record but no accepted cursor');
    LRejected := False;
    try LFailed.Seal;
    except on EAudio do LRejected := True; end;
    Check(LRejected, 'Partial decision writes cannot be sealed as complete');
    LTiny.Position := 0;
    LReader := TMusicDecisionReader.Create(LTiny);
    LRejected := False;
    try LReader.TryNext(B);
    except on EReadError do LRejected := True; end;
    Check(LRejected, 'A truncated framed record never becomes a chunk');
  finally
    LReader.Free;
    LFailed.Free;
    LTiny.Free;
  end;
  WriteLn('PASS music decisions: ', Checks, ' checks');
end;

begin
  Run;
end.
