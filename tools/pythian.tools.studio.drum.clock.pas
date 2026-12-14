(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.drum.clock;

{$mode delphi}
{$H+}

interface

uses
  Classes, fpjson, pythian.progress, pythian.music.decisions, pythian.phys.drum.score;

type
  { Join performed subdivisions to logical cells by frame, including variable
    tempo and partial bars. Keep one checked chunk and borrow the bar table. }
  TStudioDrumClock = class
  private
    FFile: TFileStream;
    FReader: TMusicDecisionReader;
    FChunk: TMusicDecisionChunk;
    FIndex: Integer;
    FStart, FAfter: Int64;
    FBars: TJSONArray;
    FFrameSeeds: Boolean;
    FProgress: TWorkProgressCallback;
  public
    constructor Create(const ACatalogRoot: String; const ALogical, AMeta: TJSONObject;
      const AProgress: TWorkProgressCallback = nil);
    destructor Destroy; override;
    function PositionAt(const AFrame: Int64): TDrumScorePosition;
    function SeedIndex(const AFrame, APerformedIndex: Int64): Int64;
  end;

implementation

uses
  pythian.audio, pythian.tools.studio.decisions;

constructor TStudioDrumClock.Create(const ACatalogRoot: String;
  const ALogical, AMeta: TJSONObject; const AProgress: TWorkProgressCallback);
var
  LPlan: TJSONObject;
begin
  inherited Create;
  FProgress := AProgress;
  if (AMeta <> nil) and (AMeta.Find('drum_seed_clock') <> nil) then
  begin
    if (AMeta.Find('drum_seed_clock').JSONType <> jtString) or
      (AMeta.Strings['drum_seed_clock'] <> DrumFrameSeedClock) then
      raise EAudio.Create('Unknown drum seed clock');
    FFrameSeeds := True;
  end;
  FFile := OpenStudioDecisionJournal(ACatalogRoot, ALogical, AProgress);
  FReader := TMusicDecisionReader.Create(FFile);
  FIndex := -1;
  if (AMeta <> nil) and (AMeta.Find('production_graph') is TJSONObject) then
  begin
    LPlan := AMeta.Objects['production_graph'];
    if LPlan.Find('bars') is TJSONArray then FBars := LPlan.Arrays['bars'];
  end;
end;

destructor TStudioDrumClock.Destroy;
begin
  FReader.Free;
  FFile.Free;
  inherited Destroy;
end;

function TStudioDrumClock.SeedIndex(const AFrame, APerformedIndex: Int64): Int64;
begin
  if FFrameSeeds then Result := AFrame
  else Result := APerformedIndex;
end;

function TStudioDrumClock.PositionAt(const AFrame: Int64): TDrumScorePosition;
var
  LBar: Int64;
  LRow: TJSONObject;
  LPhrase, LArc: String;
begin
  if AFrame < FStart then
    raise EAudio.Create('Drum replay cannot seek behind the current logical cell');
  while AFrame >= FAfter do
  begin
    Inc(FIndex);
    if FIndex = Length(FChunk.Cells) then
    begin
      if not FReader.TryNext(FChunk, FProgress) then
        raise EAudio.Create('Performed drum attack falls outside the logical clock');
      FIndex := 0;
    end;
    FStart := FAfter;
    Inc(FAfter, FChunk.Cells[FIndex].FrameCount);
  end;
  Result := Default(TDrumScorePosition);
  Result.LogicalCell := FChunk.FirstCell + FIndex;
  Result.Subdivision := AFrame > FStart;
  LBar := Result.LogicalCell div 8;
  if (FBars = nil) or (LBar >= FBars.Count) then Exit;
  LRow := FBars.Objects[Integer(LBar)];
  if LRow.Get('bar', Int64(-1)) <> LBar then Exit;
  LPhrase := LRow.Get('drum_phrase', '');
  LArc := LRow.Get('arc', '');
  Result.Fill := (LPhrase = 'drum_fill_light') or (LPhrase = 'drum_fill_big');
  Result.Peak := (LArc = 'arc_peak') or (LArc = 'arc_lift');
end;

end.