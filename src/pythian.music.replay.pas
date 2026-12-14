(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.replay;

{$mode delphi}
{$H+}

interface

uses Classes, pythian.audio, pythian.progress, pythian.bus,
  pythian.music.stream, pythian.music.decisions;

type
  TMusicReplayStats = record
    DecodedCells, ReadCells, ReadFrames, Chunks: Int64;
    MaximumQueuedCells: Integer;
  end;

  { Shared clock for ordinary replay and callers that transform individual
    cells before admission. The journal is borrowed. Only one decoded chunk
    is queued. A read or timing error is terminal. }
  TMusicReplayInput = class
  private
    FReader: TMusicDecisionReader;
    FChunk: TMusicDecisionChunk;
    FCell: Integer;
    FMusicFrames: Int64;
    FStats: TMusicReplayStats;
    FFailed, FBusy: Boolean;
  public
    constructor Create(const AJournal: TStream; const AMusicFrames: Int64);
    destructor Destroy; override;
    function ReadCell(const AProgress: TWorkProgressCallback = nil): TMusicDecisionCell;
    property Stats: TMusicReplayStats read FStats;
  end;

  { performs a retained source-free score with the primary instrument
    stream. No WFC/model/learning dependency. Borrowed stream, instruments and bus
    graph must outlive this object. Retains one bounded chunk and normal active
    voices/effects. Sound changes are caller instrument bindings, not score edits.
    The caller must verify the complete journal hash against its immutable owning
    completion receipt before replay; per-chunk checks also detect read damage.
    Pull/admission/observer/I/O failures are terminal and publish no failed block. }
  TMusicDecisionReplay = class
  private
    FInput: TMusicReplayInput;
    FMusic: TInstrumentMusicStream;
    FFailed: Boolean;
    FBusy: Boolean;
    procedure RequireIdle;
    procedure Admit(const AProgress: TWorkProgressCallback);
    function GetState: TInstrumentStreamState;
    function GetPosition: Int64;
    function GetCellCount: Int64;
    function GetStats: TMusicReplayStats;
  public
    constructor Create(const AJournal: TStream;
      const ABindings: TInstrumentStreamBindings; const AGraph: TBusGraph;
      const AOptions: TInstrumentStreamOptions);
    destructor Destroy; override;
    function ReadOutputs(const AMaximumFrames: Integer; const ABuses: array of Integer;
      out ASamples: TAudioSamples; out AOutputs: TBusSampleBlocks;
      const AProgress: TWorkProgressCallback = nil): Boolean;
    procedure SetMotionDepth(const AVoiceIndex: Integer; const ATone, APitch: Double;
      const AAttackDynamics: Double = 1.0);
    procedure Pause;
    procedure Resume;
    procedure Stop;
    property Position: Int64 read GetPosition;
    { Decoded retained cells, including the loaded chunk. At completion this is
      the complete journal extent, for binding to the caller's owning receipt. }
    property CellCount: Int64 read GetCellCount;
    property Stats: TMusicReplayStats read GetStats;
    property State: TInstrumentStreamState read GetState;
  end;

implementation

constructor TMusicReplayInput.Create(const AJournal: TStream; const AMusicFrames: Int64);
begin
  inherited Create;
  if AMusicFrames <= 0 then raise EAudio.Create('Replay requires a positive music clock');
  FMusicFrames := AMusicFrames;
  FReader := TMusicDecisionReader.Create(AJournal);
end;

destructor TMusicReplayInput.Destroy;
begin
  FReader.Free;
  inherited Destroy;
end;

function TMusicReplayInput.ReadCell(const AProgress: TWorkProgressCallback): TMusicDecisionCell;
begin
  if FFailed or FBusy then raise EAudio.Create('Decision replay input is failed or busy');
  FBusy := True;
  try
    try
      if FCell = Length(FChunk.Cells) then
      begin
        FChunk := Default(TMusicDecisionChunk);
        if not FReader.TryNext(FChunk, AProgress) then
          raise EAudio.Create('Decision journal ended before the requested music clock');
        if FReader.FrameCount > FMusicFrames then
          raise EAudio.Create('Decision journal exceeds the requested music clock');
        FCell := 0;
        Inc(FStats.Chunks);
        FStats.DecodedCells := FReader.CellCount;
        if Length(FChunk.Cells) > FStats.MaximumQueuedCells then
          FStats.MaximumQueuedCells := Length(FChunk.Cells);
      end;
      { Validate the end, including any outstanding gates, before handing
        the last cell to either player. }
      if (FReader.FrameCount = FMusicFrames) and (FCell = High(FChunk.Cells)) and
         not FReader.AtEnd then
        raise EAudio.Create('Decision journal continues beyond the requested music');
      Result := FChunk.Cells[FCell];
      Inc(FStats.ReadCells);
      Inc(FStats.ReadFrames, Result.FrameCount);
      Inc(FCell);
    except
      FFailed := True;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

constructor TMusicDecisionReplay.Create(const AJournal: TStream;
  const ABindings: TInstrumentStreamBindings; const AGraph: TBusGraph;
  const AOptions: TInstrumentStreamOptions);
begin
  inherited Create;
  FInput := TMusicReplayInput.Create(AJournal, AOptions.MusicFrames);
  FMusic := TInstrumentMusicStream.Create(ABindings, AGraph, AOptions);
end;

destructor TMusicDecisionReplay.Destroy;
begin
  FMusic.Free;
  FInput.Free;
  inherited Destroy;
end;

procedure TMusicDecisionReplay.RequireIdle;
begin
  if FBusy then raise EAudio.Create('Decision replay calls cannot reenter');
end;

procedure TMusicDecisionReplay.Admit(const AProgress: TWorkProgressCallback);
var
  LCell: TMusicDecisionCell;
begin
  LCell := FInput.ReadCell(AProgress);
  FMusic.AdmitFrame(LCell.Parts, LCell.FrameCount, AProgress, LCell.Expression, LCell.Gates);
end;

function TMusicDecisionReplay.ReadOutputs(const AMaximumFrames: Integer;
  const ABuses: array of Integer; out ASamples: TAudioSamples;
  out AOutputs: TBusSampleBlocks; const AProgress: TWorkProgressCallback): Boolean;
begin
  RequireIdle;
  ASamples := nil;
  AOutputs := nil;
  FMusic.ValidatePull(AMaximumFrames, ABuses);
  if FFailed then raise EAudio.Create('Decision replay failed; open a fresh verified journal');
  if State <> issReady then Exit(False);
  FBusy := True;
  try
    try
      if FMusic.NeedsInput then Admit(AProgress);
      Result := FMusic.ReadOutputs(AMaximumFrames, ABuses, ASamples, AOutputs, AProgress);
    except
      FFailed := True;
      ASamples := nil;
      AOutputs := nil;
      raise;
    end;
  finally
    FBusy := False;
  end;
end;

function TMusicDecisionReplay.GetState: TInstrumentStreamState;
begin
  if FFailed then Result := issFailed else Result := FMusic.State;
end;

function TMusicDecisionReplay.GetPosition: Int64;
begin
  Result := FMusic.Position;
end;

function TMusicDecisionReplay.GetCellCount: Int64;
begin
  Result := FInput.Stats.DecodedCells;
end;

function TMusicDecisionReplay.GetStats: TMusicReplayStats;
begin
  Result := FInput.Stats;
end;

procedure TMusicDecisionReplay.SetMotionDepth(const AVoiceIndex: Integer;
  const ATone, APitch, AAttackDynamics: Double);
begin
  RequireIdle;
  FMusic.SetMotionDepth(AVoiceIndex, ATone, APitch, AAttackDynamics);
end;

procedure TMusicDecisionReplay.Pause;
begin
  RequireIdle;
  FMusic.Pause;
end;

procedure TMusicDecisionReplay.Resume;
begin
  RequireIdle;
  FMusic.Resume;
end;

procedure TMusicDecisionReplay.Stop;
begin
  RequireIdle;
  FMusic.Stop;
end;

end.
