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
program pythian_tests_music_decisions;

{$mode delphi}
{$H+}

uses SysUtils, Classes, pythian.audio, pythian.chord, pythian.text,
  pythian.progress, pythian.hash, pythian.binary, pythian.time, pythian.stream.bytes,
  pythian.music.decisions, pythian.music.replay, pythian.music.controls,
  pythian.music.articulation;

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
  LRead := DecodeMusicDecisions(EncodeMusicDecisions(LHead));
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
