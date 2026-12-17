(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_benchmark;

{$mode delphi}
{$H+}

uses
  {$ifdef unix}cthreads,{$endif}
  {$ifdef windows}Windows,{$endif}
  SysUtils, Classes, fpjson,
  pythian.audio, pythian.hash, pythian.time, pythian.music, pythian.chord,
  pythian.percussion, pythian.acoustic.profile, pythian.phys.types,
  pythian.phys.performer.fretted, pythian.phys.render,
  pythian.phys.drum.score, pythian.phys.drum.render,
  pythian.wfc.instrumental, pythian.wfc.instrumental.starter,
  pythian.wfc.percussion;

const
  Rate = 48000;
  InstrumentIds: array[0..2] of String =
    ('upright-bass', 'crunch-guitar', 'fuzz-guitar');

{$ifdef windows}
type
  TProcessCounters = record
    Size, PageFaults: DWORD;
    PeakWorkingSet, WorkingSet: PtrUInt;
    PoolAndPageFile: array[0..5] of PtrUInt;
  end;

function ReadCounters(AProcess: THandle; var ACounters: TProcessCounters;
  ASize: DWORD): BOOL; stdcall; external 'kernel32.dll' name 'K32GetProcessMemoryInfo';
{$endif}

function PeakResidentBytes: Int64;
{$ifdef windows}
var
  LCounters: TProcessCounters;
{$endif}
{$ifdef linux}
var
  LStatus: TextFile;
  LLine: String;
{$endif}
begin
  Result := -1;
  {$ifdef windows}
  LCounters.Size := SizeOf(LCounters);
  if ReadCounters(GetCurrentProcess, LCounters, SizeOf(LCounters)) then
    Result := LCounters.PeakWorkingSet;
  {$endif}
  {$ifdef linux}
  if not FileExists('/proc/self/status') then Exit;
  { procfs reports a zero size even though status is readable. }
  AssignFile(LStatus, '/proc/self/status');
  Reset(LStatus);
  try
    while not EOF(LStatus) do
    begin
      ReadLn(LStatus, LLine);
      if Pos('VmHWM:', LLine) = 1 then
        Exit(StrToInt64(Trim(Copy(LLine, 7, Pos('kB', LLine) - 7))) * 1024);
    end;
  finally
    CloseFile(LStatus);
  end;
  {$endif}
end;

{ Use the notes themselves for identity. Seed, instrument noise, graph
  state IDs and wall clock measurements must not create new scores. }
function PrepareScore(const APlan: TInstrumentalPlan;
  out ARoles: TPhysicalRoleLedgers; out AKit: TPhysicalDrumLedger): String;
var
  LScore: TNoteSequence;
  LGate: TNoteGate;
  LNote: TMusicalNoteRequest;
  LHits: TPercussionHits;
  LHit: TPercussionHit;
  LPosition: TDrumScorePosition;
  LTone: TChordTone;
  LText: TStringStream;
  I: Integer;
begin
  InitPhysicalRoleLedgers(ARoles);
  InitPhysicalDrumLedger(AKit, pcRichStudio);
  LScore := APlan.CopyScore;
  try
    LText := TStringStream.Create('');
    try
      LNote := Default(TMusicalNoteRequest);
      LNote.ChordGroupId := -1;
      for I := 0 to LScore.NoteCount - 1 do
      begin
        LGate := LScore.GateAt(I);
        LText.WriteString(Format('n %d %d %d %d %d'#10, [LGate.Voice,
          LGate.StartTick, LGate.EndTick, LGate.Pitch, LGate.Velocity]));
        LNote.StartFrame := LScore.FrameAtTick(LGate.StartTick, Rate);
        LNote.EndFrame := LScore.FrameAtTick(LGate.EndTick, Rate);
        LNote.MidiNote := LGate.Pitch;
        LNote.Velocity01 := LGate.Velocity / 127.0;
        AppendPhysicalLedgerNote(ARoles[LGate.Voice], LNote, InstrumentIds[LGate.Voice]);
      end;
      LHits := APlan.CopyPercussionHits;
      LPosition := Default(TDrumScorePosition);
      LTone := Default(TChordTone);
      for LHit in LHits do
      begin
        LText.WriteString(Format('d %d %d %d'#10, [LHit.Part, LHit.StartTick, LHit.Velocity]));
        LPosition.LogicalCell := LHit.Cell;
        LTone.Pitch := PercussionKey(TPercussionKind(LHit.Part));
        LTone.Velocity := LHit.Velocity;
        AppendPhysicalDrumHit(AKit, ScoredDrumHit(LPosition, LHit.StartFrame,
          LHit.StartFrame, LHit.Part + 3, LTone, 100, pcRichStudio));
      end;
      LText.Position := 0;
      Result := Sha256Stream(LText, LText.Size);
    finally
      LText.Free;
    end;
  finally
    LScore.Free;
  end;
end;

procedure HashStem(const AHash: TSha256Hasher; const ASamples: TPhysFloatSamples;
  const AFrames: Int64);
var
  LBlock: array[0..16383] of Byte;
  LOffset, LCount: Integer;
begin
  if Length(ASamples) <> AFrames * 2 then
    raise EAudio.Create('Missing or truncated physical stem');
  LOffset := 0;
  while LOffset < Length(ASamples) do
  begin
    LCount := Length(ASamples) - LOffset;
    if LCount > Length(LBlock) div SizeOf(Single) then
      LCount := Length(LBlock) div SizeOf(Single);
    Move(ASamples[LOffset], LBlock[0], LCount * SizeOf(Single));
    AHash.Update(LBlock, 0, LCount * SizeOf(Single));
    Inc(LOffset, LCount);
  end;
end;

procedure Render(const ARoles: TPhysicalRoleLedgers; const AKit: TPhysicalDrumLedger;
  const ASeed: Cardinal; const AFrames: Int64; const ARow: TJSONObject);
var
  LStrings: TPhysicalRoleRenderResults;
  LKit: TPhysicalDrumRenderResult;
  LHash: TSha256Hasher;
  LStart: QWord;
  I: Integer;
begin
  { Measure the two engines separately. Studio may overlap them. }
  LStart := GetTickCount64;
  RenderPhysicalRoleStemsParallel(ARoles, Rate, AFrames, pqtStudio,
    DefaultAcousticProfile, 0, ASeed, LStrings);
  ARow.Add('strings_ms', GetTickCount64 - LStart);
  LStart := GetTickCount64;
  RenderPhysicalDrumStems(AKit, Rate, AFrames, pqtStudio,
    DefaultAcousticProfile, ASeed xor $57D00, LKit);
  ARow.Add('kit_ms', GetTickCount64 - LStart);
  if (not LKit.Active) or (LKit.HitCount = 0) then
    raise EAudio.Create('No physical drum hits');
  for I := 0 to 2 do
    if (not LStrings[I].Active) or (LStrings[I].PeakLevel <= 0) then
      raise EAudio.Create('Missing physical player ' + InstrumentIds[I]);
  LHash := TSha256Hasher.Create;
  try
    for I := 0 to 2 do HashStem(LHash, LStrings[I].Samples, AFrames);
    for I := 0 to 2 do HashStem(LHash, LKit.Stems[I], AFrames);
    ARow.Add('stems_f32_sha256', LHash.Finish);
  finally
    LHash.Free;
  end;
end;

function RunTake(const AStarter: TInstrumentalStarter; const ACells: Integer;
  const ASeed: Cardinal; const ARender: Boolean; const ARow: TJSONObject): Boolean;
var
  LOptions: TInstrumentalOptions;
  LPlan: TInstrumentalPlan;
  LReport: TInstrumentalReport;
  LRoles: TPhysicalRoleLedgers;
  LKit: TPhysicalDrumLedger;
  LStart: QWord;
begin
  ARow.Add('seed', Int64(ASeed));
  LOptions := DefaultInstrumentalOptions;
  LOptions.SampleRate := Rate;
  LOptions.Session.CellCount := ACells;
  LOptions.Session.Seed := ASeed;
  LOptions.Session.RequireObservedEnd := False;
  LOptions.PercussionSeed := ASeed xor Cardinal($50455243);
  LOptions.Tempos[0] := MakeTempoChange(0, 500000);
  LOptions.MaterialOrigin := 'Authored instrumental starter and percussion';
  LPlan := nil;
  try
    LStart := GetTickCount64;
    Result := TryCreateInstrumentalPlan(AStarter.Config, AStarter.CopyRoles,
      LOptions, AStarter.GuideMasks(ACells), nil, LPlan, LReport, nil,
      AStarter.CopyPercussion(Rate), AStarter.ContextModel);
    ARow.Add('plan_ms', GetTickCount64 - LStart);
    ARow.Add('solved', Result);
    if not Result then
    begin
      ARow.Add('failed_pass', LReport.FailedPass);
      ARow.Add('detail', LReport.Detail);
      Exit;
    end;
    ARow.Add('frames', LPlan.FrameCount);
    ARow.Add('score_sha256', PrepareScore(LPlan, LRoles, LKit));
    if ARender then Render(LRoles, LKit, ASeed, LPlan.FrameCount, ARow);
  finally
    LPlan.Free;
  end;
end;

function Argument(const AIndex, ADefault, AMin, AMax: Integer): Integer;
begin
  if AIndex > ParamCount then Exit(ADefault);
  if not TryStrToInt(ParamStr(AIndex), Result) or (Result < AMin) or (Result > AMax) then
    raise EAudio.CreateFmt('Argument %d must be in %d..%d', [AIndex, AMin, AMax]);
end;

procedure Run;
var
  LStarter: TInstrumentalStarter;
  LScores: TStringList;
  LRow: TJSONObject;
  LFirst, LTakes, LCells, I, LFailures: Integer;
  LRender: Boolean;
begin
  if (ParamCount > 4) or ((ParamCount = 4) and (ParamStr(4) <> '--score-only')) then
    raise EAudio.Create('Usage: pythian.benchmark [TAKES [CELLS [FIRST_SEED [--score-only]]]]');
  LTakes := Argument(1, 3, 1, 10000);
  LCells := Argument(2, 16, 8, 256);
  LFirst := Argument(3, 731, 0, High(Integer) - LTakes);
  LRender := ParamCount < 4;
  LScores := TStringList.Create;
  try
    LScores.Sorted := True;
    LScores.Duplicates := dupIgnore;
    LStarter := TInstrumentalStarter.Create(0, False, nil, 2);
    try
      LFailures := 0;
      for I := 0 to LTakes - 1 do
      begin
        LRow := TJSONObject.Create;
        try
          if RunTake(LStarter, LCells, LFirst + I, LRender, LRow) then
            LScores.Add(LRow.Strings['score_sha256'])
          else
            Inc(LFailures);
          WriteLn(LRow.AsJSON);
        finally
          LRow.Free;
        end;
      end;
      LRow := TJSONObject.Create(['fixture', 'instrumental-starter-v1', 'cells', LCells,
        'sample_rate', Rate, 'physical', LRender, 'attempts', LTakes,
        'failed_solves', LFailures, 'failure_rate', LFailures / LTakes,
        'distinct_scores', LScores.Count, 'peak_resident_bytes', PeakResidentBytes]);
      try
        WriteLn(LRow.AsJSON);
      finally
        LRow.Free;
      end;
      if LFailures <> 0 then ExitCode := 1;
    finally
      LStarter.Free;
    end;
  finally
    LScores.Free;
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
