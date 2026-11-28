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
unit pythian.music.decisions;

{$mode delphi}
{$H+}

interface

uses Classes, pythian.audio, pythian.chord, pythian.progress, pythian.hash, pythian.text,
  pythian.music.controls, pythian.music.articulation;

const
  MusicDecisionVersion = 1;
  MusicDecisionJournalVersion = 1;
  { Framing and original records remain v1. V2 cells explicitly retain the
    performed attack expression separately from the model's logical tokens. }
  MusicDecisionExpressionVersion = 2;
  MusicDecisionGateVersion = 3;
  MaximumMusicDecisionCells = 256;
  MaximumMusicArticulationCells = 512;
  MaximumMusicDecisionParts = 12;
  MaximumMusicDecisionProviders = 16;
  MaximumMusicDecisionBytes = 2097152;

type
  TMusicDecisionTokens = array of TScalarText;
  TMusicDecisionStates = array of Integer;
  TMusicDecisionProvider = record
    Key: TScalarText;
    Tokens: TMusicDecisionTokens;
    States: TMusicDecisionStates;
  end;
  TMusicDecisionProviders = array of TMusicDecisionProvider;
  TMusicDecisionCell = record
    FrameCount: Int64;
    { Logical graph projection and separately performed attack expression. }
    Parts: TChordFrame;
    Expression: TMusicalExpressions;
    Gates: TMusicAttackGates;
  end;
  TMusicDecisionCells = array of TMusicDecisionCell;
  TMusicDecisionChunk = record
    Version: Integer;
    FirstCell: Int64;
    StartFrame: Int64;
    Previous: TChordFrame;
    Cells: TMusicDecisionCells;
    Providers: TMusicDecisionProviders;
  end;
  TMusicDecisionChunks = array of TMusicDecisionChunk;
  { Borrowed synchronous sink. May abort, but must not mutate/free inputs or
    reenter its producer. A completed journal is accepted only with its owning
    generation's completion receipt. Planned chunks alone do not prove rendering. }
  TMusicDecisionSink = procedure(const AChunk: TMusicDecisionChunk) of object;

  { One sequential boundary, not a duration-sized score. Streams are borrowed.
    A journal binds to its caller's immutable models/settings/job receipt; token
    and latent state rows are observations, not caller-authorized solver state.
    I/O failure is terminal and can leave a partial record. Never append/retry a
    failed writer or treat partial bytes as a completed performance. }
  TMusicDecisionCursor = class
  private
    FCells: Int64;
    FFrames: Int64;
    FPrevious: TChordFrame;
    FKeys: TMusicDecisionTokens;
    FGateEnds: TMusicGateEnds;
  protected
    procedure CheckNext(const AChunk: TMusicDecisionChunk);
    procedure Commit(const AChunk: TMusicDecisionChunk);
  public
    property CellCount: Int64 read FCells;
    property FrameCount: Int64 read FFrames;
  end;
  TMusicDecisionWriter = class(TMusicDecisionCursor)
  private
    FStream: TStream;
    FHash: TSha256Hasher;
    FFailed: Boolean;
    FSealed: Boolean;
    FBusy: Boolean;
    FBytes: Int64;
  public
    constructor Create(const AStream: TStream);
    destructor Destroy; override;
    procedure Append(const AChunk: TMusicDecisionChunk);
    function Seal: String;
    property ByteCount: Int64 read FBytes;
  end;
  TMusicDecisionReader = class(TMusicDecisionCursor)
  private
    FStream: TStream;
    FFailed: Boolean;
    FBusy: Boolean;
    function GetAtEnd: Boolean;
  public
    constructor Create(const AStream: TStream);
    function TryNext(var AChunk: TMusicDecisionChunk;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    property AtEnd: Boolean read GetAtEnd;
  end;

procedure ValidateMusicDecisionChunk(const AChunk: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback = nil);
function SameMusicDecisionFrame(const A, B: TChordFrame): Boolean;
function CopyMusicDecisionChunk(const AChunk: TMusicDecisionChunk): TMusicDecisionChunk;
{ Detached bounded musical views. Append requires the actual adjacent clock,
  predecessor and provider order. Slice keeps original absolute clocks and the
  real predecessor of its first cell. Neither operation assembles audio. }
function AppendMusicDecisionChunk(const AFirst, ASecond: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback = nil): TMusicDecisionChunk;
function SliceMusicDecisionChunk(const AChunk: TMusicDecisionChunk;
  const AFirstCell, ACellCount: Integer;
  const AProgress: TWorkProgressCallback = nil): TMusicDecisionChunk;
function MusicDecisionFrameCount(const AChunk: TMusicDecisionChunk): Int64;
function EncodeMusicDecisions(const AChunk: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback = nil): TAudioBytes;
function DecodeMusicDecisions(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback = nil): TMusicDecisionChunk;
{ Resolve only the first committed chunk. Following chunks must be actual
  adjacent committed logical decisions, not a disposable solver suffix.
  Returns False with AResult unchanged if a shortened attack has no known end.
  At true music end the final (possibly clipped) cell closes the note.
  Percussion one-shots use their known default spans. Memory is explicitly
  bounded by MaximumMusicArticulationCells, independently of track length. }
function TryArticulateMusicDecisions(const AChunks: TMusicDecisionChunks;
  const APercent: array of Integer; const AOneShotFrames: array of Int64;
  const AEndOfMusic: Boolean; var AResult: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback = nil): Boolean;

implementation

uses SysUtils, pythian.binary, pythian.time, pythian.stream.bytes;

const CMagic = $31444D50;

procedure Need(const AValue: Boolean; const AMessage: String);
begin
  if not AValue then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function SameMusicDecisionFrame(const A, B: TChordFrame): Boolean;
  var I, J: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then Exit;
  for I := 0 to High(A) do
  begin
    if (A[I].Action <> B[I].Action) or (Length(A[I].Tones) <> Length(B[I].Tones)) then Exit;
    for J := 0 to High(A[I].Tones) do
    begin
      if (A[I].Tones[J].Pitch <> B[I].Tones[J].Pitch) or
        (A[I].Tones[J].Velocity <> B[I].Tones[J].Velocity) then Exit;
    end;
  end;
  Result := True;
end;

function MusicDecisionFrameCount(const AChunk: TMusicDecisionChunk): Int64;
var I: Integer;
begin
  Result := 0;
  for I := 0 to High(AChunk.Cells) do
  begin
    RequireExactTimingCounter(AChunk.Cells[I].FrameCount, 'Decision cell frames');
    Need((AChunk.Cells[I].FrameCount > 0) and
      (AChunk.Cells[I].FrameCount <= MaximumTimingInteger - Result),
      'Decision cell must have a positive exact frame extent');
    Inc(Result, AChunk.Cells[I].FrameCount);
  end;
end;

procedure ValidateMusicDecisionChunk(const AChunk: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback);
var
  LCaps: TChordCapacities;
  LPrevious: TChordFrame;
  LNoteEnds: TMusicGateEnds;
  LFrameAt: Int64;
  I, J: Integer;
  procedure CheckFrame(const AFrame: TChordFrame);
  var LPart: Integer;
  begin
    for LPart := 0 to High(AFrame) do
    begin
      Need((Ord(AFrame[LPart].Action) >= Ord(caRest)) and
        (Ord(AFrame[LPart].Action) <= Ord(caHold)), 'Unknown decision action');
    end;
    ValidateChordTransition(AFrame, LPrevious, LCaps);
  end;
begin
  Need((AChunk.Version >= MusicDecisionVersion) and
    (AChunk.Version <= MusicDecisionGateVersion), 'Unsupported music decision version');
  RequireExactTimingCounter(AChunk.FirstCell, 'Decision first cell');
  RequireExactTimingCounter(AChunk.StartFrame, 'Decision first frame');
  Need((Length(AChunk.Cells) > 0) and
    (Length(AChunk.Cells) <= MaximumMusicDecisionCells), 'Decision chunk cell bound exceeded');
  Need(AChunk.FirstCell <= MaximumTimingInteger - Length(AChunk.Cells),
    'Decision cell clock exceeds exact timing');
  Need(AChunk.StartFrame <= MaximumTimingInteger - MusicDecisionFrameCount(AChunk),
    'Decision frame clock exceeds exact timing');
  Need((Length(AChunk.Previous) > 0) and
    (Length(AChunk.Previous) <= MaximumMusicDecisionParts), 'Decision part bound exceeded');
  Need(Length(AChunk.Providers) <= MaximumMusicDecisionProviders,
    'Decision provider bound exceeded');
  SetLength(LCaps, Length(AChunk.Previous));
  for I := 0 to High(LCaps) do LCaps[I] := 128;
  LPrevious := AChunk.Previous;
  LNoteEnds := nil;
  LFrameAt := AChunk.StartFrame;
  CheckFrame(AChunk.Previous);
  if AChunk.FirstCell = 0 then
  begin
    Need(AChunk.StartFrame = 0, 'First music decision must begin at frame zero');
    for I := 0 to High(AChunk.Previous) do
      Need(AChunk.Previous[I].Action = caRest, 'First decision has an active predecessor');
  end;
  for I := 0 to High(AChunk.Cells) do
  begin
    ReportWork(AProgress, 'music_decision_validate', wuItems, I, Length(AChunk.Cells));
    CheckFrame(AChunk.Cells[I].Parts);
    if AChunk.Version = MusicDecisionVersion then
      Need(Length(AChunk.Cells[I].Expression) = 0, 'V1 decisions cannot hide performance expression')
    else
    begin
      Need(Length(AChunk.Cells[I].Expression) = Length(AChunk.Previous),
        'Expression decisions require one control per part');
      for J := 0 to High(AChunk.Cells[I].Expression) do
      begin
        ValidateMusicalExpression(AChunk.Cells[I].Expression[J]);
        if AChunk.Version < MusicDecisionGateVersion then
          Need(AChunk.Cells[I].Expression[J].GatePercent = 100,
            'Decision expression cannot shorten an unknown held-note gate');
      end;
    end;
    if AChunk.Version < MusicDecisionGateVersion then
      Need(Length(AChunk.Cells[I].Gates) = 0, 'Old decisions cannot hide attack gate timing')
    else
    begin
      Need(Length(AChunk.Cells[I].Gates) = Length(AChunk.Previous),
        'Gate decisions require one timing per part');
      for J := 0 to High(AChunk.Previous) do
        ValidateMusicAttackGate(AChunk.Cells[I].Gates[J], AChunk.Cells[I].Parts[J].Action,
          AChunk.Cells[I].Expression[J].GatePercent);
    end;
    LNoteEnds := NextMusicGateEnds(AChunk.Cells[I].Parts, LFrameAt,
      AChunk.Cells[I].FrameCount, AChunk.Cells[I].Gates, LNoteEnds);
    Inc(LFrameAt, AChunk.Cells[I].FrameCount);
    LPrevious := AChunk.Cells[I].Parts;
  end;
  for I := 0 to High(AChunk.Providers) do
  begin
    ValidateScalarText(AChunk.Providers[I].Key, 256, False);
    for J := 0 to I - 1 do
      Need(AChunk.Providers[I].Key <> AChunk.Providers[J].Key, 'Duplicate decision provider');
    Need((Length(AChunk.Providers[I].Tokens) = Length(AChunk.Cells)) and
      (Length(AChunk.Providers[I].States) = Length(AChunk.Cells)),
      'Decision provider length differs from its cell clock');
    for J := 0 to High(AChunk.Cells) do
    begin
      ValidateScalarText(AChunk.Providers[I].Tokens[J], 32768, False);
      Need(AChunk.Providers[I].States[J] >= 0, 'Decision latent state is negative');
    end;
  end;
  ReportWork(AProgress, 'music_decision_validate', wuItems,
    Length(AChunk.Cells), Length(AChunk.Cells));
end;

function CopyMusicDecisionChunk(const AChunk: TMusicDecisionChunk): TMusicDecisionChunk;
var LCopy: TMusicDecisionChunk; I: Integer;
begin
  LCopy := AChunk;
  LCopy.Previous := CopyChordFrame(AChunk.Previous);
  LCopy.Cells := Copy(AChunk.Cells);
  for I := 0 to High(LCopy.Cells) do
  begin
    LCopy.Cells[I].Parts := CopyChordFrame(AChunk.Cells[I].Parts);
    LCopy.Cells[I].Expression := Copy(AChunk.Cells[I].Expression);
    LCopy.Cells[I].Gates := Copy(AChunk.Cells[I].Gates);
  end;
  LCopy.Providers := Copy(AChunk.Providers);
  for I := 0 to High(LCopy.Providers) do
  begin
    LCopy.Providers[I].Tokens := Copy(AChunk.Providers[I].Tokens);
    LCopy.Providers[I].States := Copy(AChunk.Providers[I].States);
  end;
  Result := LCopy;
end;

procedure RequireAdjacentMusicDecisions(const AFirst, ASecond: TMusicDecisionChunk);
var I: Integer;
begin
  Need((ASecond.FirstCell = AFirst.FirstCell + Length(AFirst.Cells)) and
    (ASecond.StartFrame = AFirst.StartFrame + MusicDecisionFrameCount(AFirst)) and
    SameMusicDecisionFrame(ASecond.Previous, AFirst.Cells[High(AFirst.Cells)].Parts),
    'Combined musical view needs actual adjacent clocks and predecessor');
  Need(Length(AFirst.Providers) = Length(ASecond.Providers),
    'Combined musical view provider layout differs');
  for I := 0 to High(AFirst.Providers) do
    Need(AFirst.Providers[I].Key = ASecond.Providers[I].Key,
      'Combined musical view provider order differs');
end;

function AppendMusicDecisionChunk(const AFirst, ASecond: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback): TMusicDecisionChunk;
var
  LResult: TMusicDecisionChunk;
  LFirstCount: Integer;
  I: Integer;
  J: Integer;
begin
  ValidateMusicDecisionChunk(AFirst, AProgress);
  ValidateMusicDecisionChunk(ASecond, AProgress);
  LFirstCount := Length(AFirst.Cells);
  Need(Length(ASecond.Cells) <= MaximumMusicDecisionCells - LFirstCount,
    'Combined musical view exceeds the bounded cell limit');
  RequireAdjacentMusicDecisions(AFirst, ASecond);
  LResult := CopyMusicDecisionChunk(AFirst);
  if ASecond.Version > LResult.Version then LResult.Version := ASecond.Version;
  SetLength(LResult.Cells, LFirstCount + Length(ASecond.Cells));
  for I := 0 to High(ASecond.Cells) do
  begin
    LResult.Cells[LFirstCount + I].FrameCount := ASecond.Cells[I].FrameCount;
    LResult.Cells[LFirstCount + I].Parts := CopyChordFrame(ASecond.Cells[I].Parts);
    LResult.Cells[LFirstCount + I].Expression := Copy(ASecond.Cells[I].Expression);
    LResult.Cells[LFirstCount + I].Gates := Copy(ASecond.Cells[I].Gates);
  end;
  if LResult.Version >= MusicDecisionExpressionVersion then
    for I := 0 to High(LResult.Cells) do
      if Length(LResult.Cells[I].Expression) = 0 then
      begin
        SetLength(LResult.Cells[I].Expression, Length(LResult.Previous));
        for J := 0 to High(LResult.Previous) do
          LResult.Cells[I].Expression[J] := DefaultMusicalExpression;
      end;
  if LResult.Version = MusicDecisionGateVersion then
    for I := 0 to High(LResult.Cells) do
      if Length(LResult.Cells[I].Gates) = 0 then
        SetLength(LResult.Cells[I].Gates, Length(LResult.Previous));
  for I := 0 to High(LResult.Providers) do
  begin
    SetLength(LResult.Providers[I].Tokens, Length(LResult.Cells));
    SetLength(LResult.Providers[I].States, Length(LResult.Cells));
    for J := 0 to High(ASecond.Cells) do
    begin
      LResult.Providers[I].Tokens[LFirstCount + J] := ASecond.Providers[I].Tokens[J];
      LResult.Providers[I].States[LFirstCount + J] := ASecond.Providers[I].States[J];
    end;
  end;
  ValidateMusicDecisionChunk(LResult, AProgress);
  Result := LResult;
end;

function SliceMusicDecisionChunk(const AChunk: TMusicDecisionChunk;
  const AFirstCell, ACellCount: Integer;
  const AProgress: TWorkProgressCallback): TMusicDecisionChunk;
var
  LResult: TMusicDecisionChunk;
  I: Integer;
  J: Integer;
begin
  ValidateMusicDecisionChunk(AChunk, AProgress);
  Need((AFirstCell = Trunc(AFirstCell)) and (ACellCount = Trunc(ACellCount)) and
    (AFirstCell >= 0) and (ACellCount > 0) and
    (AFirstCell <= Length(AChunk.Cells) - ACellCount), 'Musical slice lies outside its source');
  LResult := Default(TMusicDecisionChunk);
  LResult.Version := AChunk.Version;
  LResult.FirstCell := AChunk.FirstCell + AFirstCell;
  LResult.StartFrame := AChunk.StartFrame;
  for I := 0 to AFirstCell - 1 do Inc(LResult.StartFrame, AChunk.Cells[I].FrameCount);
  if AFirstCell = 0 then LResult.Previous := CopyChordFrame(AChunk.Previous)
  else LResult.Previous := CopyChordFrame(AChunk.Cells[AFirstCell - 1].Parts);
  SetLength(LResult.Cells, ACellCount);
  for I := 0 to ACellCount - 1 do
  begin
    LResult.Cells[I].FrameCount := AChunk.Cells[AFirstCell + I].FrameCount;
    LResult.Cells[I].Parts := CopyChordFrame(AChunk.Cells[AFirstCell + I].Parts);
    LResult.Cells[I].Expression := Copy(AChunk.Cells[AFirstCell + I].Expression);
    LResult.Cells[I].Gates := Copy(AChunk.Cells[AFirstCell + I].Gates);
  end;
  SetLength(LResult.Providers, Length(AChunk.Providers));
  for I := 0 to High(LResult.Providers) do
  begin
    LResult.Providers[I].Key := AChunk.Providers[I].Key;
    SetLength(LResult.Providers[I].Tokens, ACellCount);
    SetLength(LResult.Providers[I].States, ACellCount);
    for J := 0 to ACellCount - 1 do
    begin
      LResult.Providers[I].Tokens[J] := AChunk.Providers[I].Tokens[AFirstCell + J];
      LResult.Providers[I].States[J] := AChunk.Providers[I].States[AFirstCell + J];
    end;
  end;
  ValidateMusicDecisionChunk(LResult, AProgress);
  Result := LResult;
end;

function EncodeMusicDecisions(const AChunk: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback): TAudioBytes;
var
  LStream: TAudioBytesStream;
  LWord, LText, LBytes: TAudioBytes;
  LHash: String;
  I, J: Integer;
  procedure Number(const AValue: Integer);
  begin
    WriteInt32LE(LWord, 0, AValue);
    WriteStreamBytesExact(LStream, LWord, 0, 4);
  end;
  procedure Wide(const AValue: Int64);
  begin
    WriteInt64LE(LWord, 0, AValue);
    WriteStreamBytesExact(LStream, LWord, 0, 8);
  end;
  procedure Text(const AValue: TScalarText; const AMaximum: Integer);
  begin
    LText := EncodeUTF8Text(AValue, AMaximum, False);
    Number(Length(LText));
    WriteStreamBytesExact(LStream, LText, 0, Length(LText));
  end;
  procedure Frame(const AFrame: TChordFrame);
  var LPart, LTone: Integer;
  begin
    Number(Length(AFrame));
    for LPart := 0 to High(AFrame) do
    begin
      Number(Ord(AFrame[LPart].Action));
      Number(Length(AFrame[LPart].Tones));
      for LTone := 0 to High(AFrame[LPart].Tones) do
      begin
        Number(AFrame[LPart].Tones[LTone].Pitch);
        Number(AFrame[LPart].Tones[LTone].Velocity);
      end;
    end;
  end;
begin
  ValidateMusicDecisionChunk(AChunk, AProgress);
  LStream := TAudioBytesStream.Create(MaximumMusicDecisionBytes - 64);
  try
    SetLength(LWord, 8);
    Number(CMagic);
    Number(AChunk.Version);
    Wide(AChunk.FirstCell);
    Wide(AChunk.StartFrame);
    Frame(AChunk.Previous);
    Number(Length(AChunk.Cells));
    for I := 0 to High(AChunk.Cells) do
    begin
      Wide(AChunk.Cells[I].FrameCount);
      Frame(AChunk.Cells[I].Parts);
      if AChunk.Version >= MusicDecisionExpressionVersion then
        for J := 0 to High(AChunk.Cells[I].Expression) do
        begin
          Number(AChunk.Cells[I].Expression[J].VelocityPercent);
          if AChunk.Version = MusicDecisionGateVersion then
          begin
            Number(AChunk.Cells[I].Expression[J].GatePercent);
            Number(Ord(AChunk.Cells[I].Gates[J].Mode));
            Wide(AChunk.Cells[I].Gates[J].SpanFrames);
            Wide(AChunk.Cells[I].Gates[J].GateFrames);
          end;
        end;
    end;
    Number(Length(AChunk.Providers));
    for I := 0 to High(AChunk.Providers) do
    begin
      Text(AChunk.Providers[I].Key, 256);
      for J := 0 to High(AChunk.Cells) do
      begin
        Text(AChunk.Providers[I].Tokens[J], 32768);
        Number(AChunk.Providers[I].States[J]);
      end;
    end;
    LBytes := LStream.Snapshot;
  finally
    LStream.Free;
  end;
  LHash := Sha256Bytes(LBytes, AProgress);
  SetLength(LBytes, Length(LBytes) + 64);
  WriteSha256Hex(LBytes, Length(LBytes) - 64, LHash);
  ReportWork(AProgress, 'music_decision_encode', wuItems, 1, 1);
  Result := LBytes;
end;

function DecodeMusicDecisions(const ABytes: TAudioBytes;
  const AProgress: TWorkProgressCallback): TMusicDecisionChunk;
var
  LChunk: TMusicDecisionChunk;
  LPayload: TAudioBytes;
  LAt, LCells, LParts, LTones, LProviders, I, J: Integer;
  function Number(const AMinimum, AMaximum: Integer): Integer;
  begin
    Need(LAt <= Length(LPayload) - 4, 'Truncated music decision number');
    Result := ReadInt32LE(LPayload, LAt);
    Inc(LAt, 4);
    Need((Result >= AMinimum) and (Result <= AMaximum), 'Music decision number out of range');
  end;
  function Wide: Int64;
  begin
    Need(LAt <= Length(LPayload) - 8, 'Truncated music decision clock');
    Result := ReadInt64LE(LPayload, LAt);
    Inc(LAt, 8);
    RequireExactTimingCounter(Result, 'Decoded decision clock');
  end;
  function Text(const AMaximum: Integer): TScalarText;
  var LCount: Integer;
  begin
    LCount := Number(1, AMaximum);
    Need(LCount <= Length(LPayload) - LAt, 'Truncated music decision text');
    Result := DecodeUTF8Text(Copy(LPayload, LAt, LCount), AMaximum, False);
    Inc(LAt, LCount);
  end;
  function Frame: TChordFrame;
  var LResult: TChordFrame; LPart, LTone: Integer;
  begin
    LParts := Number(1, MaximumMusicDecisionParts);
    SetLength(LResult, LParts);
    for LPart := 0 to LParts - 1 do
    begin
      LResult[LPart].Action := TChordAction(Number(Ord(caRest), Ord(caHold)));
      LTones := Number(0, 128);
      SetLength(LResult[LPart].Tones, LTones);
      for LTone := 0 to LTones - 1 do
      begin
        LResult[LPart].Tones[LTone].Pitch := Number(0, 127);
        LResult[LPart].Tones[LTone].Velocity := Number(1, 127);
      end;
    end;
    Result := LResult;
  end;
begin
  Need((Length(ABytes) > 64) and (Length(ABytes) <= MaximumMusicDecisionBytes),
    'Music decision byte bound exceeded');
  LPayload := Copy(ABytes, 0, Length(ABytes) - 64);
  Need(Sha256HexMatches(ABytes, Length(LPayload), Sha256Bytes(LPayload, AProgress)),
    'Music decision checksum differs');
  LAt := 0;
  Number(CMagic, CMagic);
  LChunk := Default(TMusicDecisionChunk);
  LChunk.Version := Number(MusicDecisionVersion, MusicDecisionGateVersion);
  LChunk.FirstCell := Wide;
  LChunk.StartFrame := Wide;
  LChunk.Previous := Frame;
  LCells := Number(1, MaximumMusicDecisionCells);
  SetLength(LChunk.Cells, LCells);
  for I := 0 to LCells - 1 do
  begin
    LChunk.Cells[I].FrameCount := Wide;
    LChunk.Cells[I].Parts := Frame;
    if LChunk.Version >= MusicDecisionExpressionVersion then
    begin
      SetLength(LChunk.Cells[I].Expression, Length(LChunk.Previous));
      for J := 0 to High(LChunk.Cells[I].Expression) do
      begin
        LChunk.Cells[I].Expression[J] := DefaultMusicalExpression;
        LChunk.Cells[I].Expression[J].VelocityPercent := Number(1, 200);
        if LChunk.Version = MusicDecisionGateVersion then
        begin
          if J = 0 then SetLength(LChunk.Cells[I].Gates, Length(LChunk.Previous));
          LChunk.Cells[I].Expression[J].GatePercent := Number(1, 100);
          LChunk.Cells[I].Gates[J].Mode := TMusicGateMode(Number(0, 2));
          LChunk.Cells[I].Gates[J].SpanFrames := Wide;
          LChunk.Cells[I].Gates[J].GateFrames := Wide;
        end;
      end;
    end;
  end;
  LProviders := Number(0, MaximumMusicDecisionProviders);
  SetLength(LChunk.Providers, LProviders);
  for I := 0 to LProviders - 1 do
  begin
    LChunk.Providers[I].Key := Text(256);
    SetLength(LChunk.Providers[I].Tokens, LCells);
    SetLength(LChunk.Providers[I].States, LCells);
    for J := 0 to LCells - 1 do
    begin
      LChunk.Providers[I].Tokens[J] := Text(32768);
      LChunk.Providers[I].States[J] := Number(0, High(Integer));
    end;
  end;
  Need(LAt = Length(LPayload), 'Music decision has trailing payload');
  ValidateMusicDecisionChunk(LChunk, AProgress);
  ReportWork(AProgress, 'music_decision_decode', wuItems, 1, 1);
  Result := LChunk;
end;

function DecisionGateEnds(const AChunk: TMusicDecisionChunk;
  const APrevious: TMusicGateEnds): TMusicGateEnds;
var
  LEnds: TMusicGateEnds;
  LAt: Int64;
  I: Integer;
begin
  LEnds := Copy(APrevious);
  LAt := AChunk.StartFrame;
  for I := 0 to High(AChunk.Cells) do
  begin
    LEnds := NextMusicGateEnds(AChunk.Cells[I].Parts, LAt,
      AChunk.Cells[I].FrameCount, AChunk.Cells[I].Gates, LEnds);
    Inc(LAt, AChunk.Cells[I].FrameCount);
  end;
  Result := LEnds;
end;

procedure TMusicDecisionCursor.CheckNext(const AChunk: TMusicDecisionChunk);
var I: Integer;
begin
  ValidateMusicDecisionChunk(AChunk);
  Need((AChunk.FirstCell = FCells) and (AChunk.StartFrame = FFrames),
    'Music decision journal has a discontinuous cell/frame clock');
  if FCells = 0 then Exit;
  Need(SameMusicDecisionFrame(AChunk.Previous, FPrevious), 'Music decision predecessor differs');
  Need(Length(FKeys) = Length(AChunk.Providers), 'Music decision provider layout differs');
  for I := 0 to High(FKeys) do
    Need(FKeys[I] = AChunk.Providers[I].Key, 'Music decision provider order differs');
  DecisionGateEnds(AChunk, FGateEnds);
end;

procedure TMusicDecisionCursor.Commit(const AChunk: TMusicDecisionChunk);
var I: Integer;
begin
  FGateEnds := DecisionGateEnds(AChunk, FGateEnds);
  Inc(FCells, Length(AChunk.Cells));
  Inc(FFrames, MusicDecisionFrameCount(AChunk));
  FPrevious := CopyChordFrame(AChunk.Cells[High(AChunk.Cells)].Parts);
  SetLength(FKeys, Length(AChunk.Providers));
  for I := 0 to High(FKeys) do FKeys[I] := AChunk.Providers[I].Key;
end;

constructor TMusicDecisionWriter.Create(const AStream: TStream);
begin
  inherited Create;
  Need(AStream <> nil, 'Decision writer needs a stream');
  FStream := AStream;
  FHash := TSha256Hasher.Create;
end;

destructor TMusicDecisionWriter.Destroy;
begin
  FHash.Free;
  inherited Destroy;
end;

procedure TMusicDecisionWriter.Append(const AChunk: TMusicDecisionChunk);
var LBytes, LLength: TAudioBytes;
begin
  Need(not FFailed and not FSealed and not FBusy, 'Decision writer is failed, sealed or busy');
  CheckNext(AChunk);
  LBytes := EncodeMusicDecisions(AChunk);
  Need(FBytes <= MaximumTimingInteger - 4 - Length(LBytes),
    'Decision journal byte count exceeds exact timing counters');
  SetLength(LLength, 4);
  WriteInt32LE(LLength, 0, Length(LBytes));
  FBusy := True;
  try
    try
      WriteStreamBytesExact(FStream, LLength, 0, 4);
      WriteStreamBytesExact(FStream, LBytes, 0, Length(LBytes));
      FHash.Update(LLength, 0, 4);
      FHash.Update(LBytes, 0, Length(LBytes));
      Inc(FBytes, 4 + Length(LBytes));
      Commit(AChunk);
    except
      FFailed := True;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

function TMusicDecisionWriter.Seal: String;
var I: Integer;
begin
  Need(not FFailed and not FBusy and (CellCount > 0),
    'Cannot seal an empty, busy or failed decision journal');
  for I := 0 to High(FGateEnds) do
    Need(FGateEnds[I] <= FrameCount, 'Cannot seal before a declared logical note end');
  Result := FHash.Finish;
  FSealed := True;
end;

constructor TMusicDecisionReader.Create(const AStream: TStream);
begin
  inherited Create;
  Need(AStream <> nil, 'Decision reader needs a stream');
  FStream := AStream;
end;

function TMusicDecisionReader.GetAtEnd: Boolean;
var I: Integer;
begin
  Result := FStream.Position = FStream.Size;
  if Result then
    for I := 0 to High(FGateEnds) do
      Need(FGateEnds[I] <= FrameCount, 'Decision journal ended before a declared logical note end');
end;

function TMusicDecisionReader.TryNext(var AChunk: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback): Boolean;
var
  LBytes, LLength: TAudioBytes;
  LChunk: TMusicDecisionChunk;
  LSize: Integer;
begin
  Need(not FFailed and not FBusy, 'Decision reader is failed or busy');
  if AtEnd then Exit(False);
  FBusy := True;
  try
    try
      SetLength(LLength, 4);
      ReadStreamBytesExact(FStream, LLength, 0, 4);
      LSize := ReadInt32LE(LLength, 0);
      Need((LSize > 64) and (LSize <= MaximumMusicDecisionBytes),
        'Decision record length exceeds its byte bound');
      SetLength(LBytes, LSize);
      ReadStreamBytesExact(FStream, LBytes, 0, LSize);
      LChunk := DecodeMusicDecisions(LBytes, AProgress);
      CheckNext(LChunk);
      ReportWork(AProgress, 'music_decision_read', wuItems,
        CellCount + Length(LChunk.Cells), 0);
      Commit(LChunk);
      AChunk := LChunk;
      Result := True;
    except
      FFailed := True;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

function TryArticulateMusicDecisions(const AChunks: TMusicDecisionChunks;
  const APercent: array of Integer; const AOneShotFrames: array of Int64;
  const AEndOfMusic: Boolean; var AResult: TMusicDecisionChunk;
  const AProgress: TWorkProgressCallback): Boolean;
var
  LResult: TMusicDecisionChunk;
  LSpan: Int64;
  LCount: Integer;
  LChunk: Integer;
  LCell: Integer;
  LPart: Integer;
  LFutureChunk: Integer;
  LFutureCell: Integer;
  LFound: Boolean;
  LChunks: TMusicDecisionChunks;
  LPercents: array of Integer;
  LOneShotFrames: TMusicGateEnds;
begin
  Need(Length(AChunks) > 0, 'Articulation needs an actual committed prefix');
  Need((Length(APercent) = Length(AChunks[0].Previous)) and
    (Length(AOneShotFrames) = Length(APercent)), 'Articulation must match every performed part');
  LCount := 0;
  Need(Length(AChunks) <= MaximumMusicArticulationCells,
    'Too many committed articulation prefixes');
  SetLength(LChunks, Length(AChunks));
  for LChunk := 0 to High(AChunks) do
  begin
    ValidateMusicDecisionChunk(AChunks[LChunk]);
    Need(AChunks[LChunk].Version < MusicDecisionGateVersion,
      'Articulation resolves logical prefixes, not already performed gates');
    Need(Length(AChunks[LChunk].Cells) <= MaximumMusicArticulationCells - LCount,
      'Committed articulation lookahead exceeds its bounded cell limit');
    Inc(LCount, Length(AChunks[LChunk].Cells));
    if LChunk > 0 then RequireAdjacentMusicDecisions(AChunks[LChunk - 1], AChunks[LChunk]);
    LChunks[LChunk] := CopyMusicDecisionChunk(AChunks[LChunk]);
  end;
  SetLength(LPercents, Length(APercent));
  SetLength(LOneShotFrames, Length(APercent));
  for LPart := 0 to High(APercent) do
  begin
    MusicalExpressionGateLength(1, APercent[LPart]);
    RequireExactTimingCounter(AOneShotFrames[LPart], 'Articulation one-shot span');
    LPercents[LPart] := APercent[LPart];
    LOneShotFrames[LPart] := AOneShotFrames[LPart];
  end;
  LResult := CopyMusicDecisionChunk(LChunks[0]);
  LResult.Version := MusicDecisionGateVersion;
  for LCell := 0 to High(LResult.Cells) do
  begin
    ReportWork(AProgress, 'music_articulation', wuItems, LCell, Length(LResult.Cells));
    if Length(LResult.Cells[LCell].Expression) = 0 then
    begin
      SetLength(LResult.Cells[LCell].Expression, Length(APercent));
      for LPart := 0 to High(APercent) do
        LResult.Cells[LCell].Expression[LPart] := DefaultMusicalExpression;
    end;
    SetLength(LResult.Cells[LCell].Gates, Length(APercent));
    for LPart := 0 to High(LPercents) do
    begin
      LResult.Cells[LCell].Expression[LPart].GatePercent := LPercents[LPart];
      if (LResult.Cells[LCell].Parts[LPart].Action <> caAttack) or
        (LPercents[LPart] = 100) then Continue;
      if LOneShotFrames[LPart] > 0 then
      begin
        LResult.Cells[LCell].Gates[LPart] := MakeMusicAttackGate(
          LOneShotFrames[LPart], LPercents[LPart], mgOneShot);
        Continue;
      end;
      LSpan := LChunks[0].Cells[LCell].FrameCount;
      LFound := False;
      for LFutureChunk := 0 to High(LChunks) do
      begin
        LFutureCell := 0;
        if LFutureChunk = 0 then LFutureCell := LCell + 1;
        while LFutureCell < Length(LChunks[LFutureChunk].Cells) do
        begin
          if LChunks[LFutureChunk].Cells[LFutureCell].Parts[LPart].Action <> caHold then
          begin
            LFound := True;
            Break;
          end;
          Inc(LSpan, LChunks[LFutureChunk].Cells[LFutureCell].FrameCount);
          Inc(LFutureCell);
          if LFutureCell mod 32 = 0 then
            ReportWork(AProgress, 'music_articulation_span', wuItems,
              LFutureCell, Length(LChunks[LFutureChunk].Cells));
        end;
        if LFound then Break;
      end;
      if not LFound and not AEndOfMusic then Exit(False);
      LResult.Cells[LCell].Gates[LPart] := MakeMusicAttackGate(LSpan, LPercents[LPart]);
    end;
  end;
  ValidateMusicDecisionChunk(LResult, AProgress);
  ReportWork(AProgress, 'music_articulation', wuItems,
    Length(LResult.Cells), Length(LResult.Cells));
  AResult := LResult;
  Result := True;
end;

end.
