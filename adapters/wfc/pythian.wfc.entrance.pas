(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.wfc.entrance;

{$mode delphi}
{$H+}

interface

uses
  SysUtils, Math, wfc, pythian.acoustic.profile;

type
  TEntryRole = (erBass, erLead, erKit);
  TEntryCue = record
    Position, Support, Level: Double;
  end;
  TEntryCues = array[TEntryRole] of TEntryCue;
  TEntryWindow = record
    SourceIndex, SampleRate: Integer;
    Start, Frames: Int64;
    Rms, Weight: Double;
  end;
  TEntryPlan = record
    Solved: Boolean;
    FirstBar: array[TEntryRole] of Integer;
    OpeningLevel: Integer;
  end;

const
  EntryNames: array[TEntryRole] of String = ('bass', 'lead', 'kit');

function LearnEntryCues(const AWindows: array of TEntryWindow;
  const AProfiles: array of TAcousticProfile): TEntryCues;
procedure PoolEntryCues(var AResult: TEntryCues; const ASource: TEntryCues; AWeight: Double);
function SolveEntryPlan(const ACues: TEntryCues; ABars: Integer; ASeed: TGraphSeed): TEntryPlan;

implementation

procedure PoolEntryCues(var AResult: TEntryCues; const ASource: TEntryCues; AWeight: Double);
var
  R: TEntryRole;
  W, Total: Double;
begin
  for R := Low(R) to High(R) do
  begin
    W := AWeight * ASource[R].Support;
    if W <= 0 then Continue;
    Total := AResult[R].Support + W;
    with AResult[R] do
    begin
      Position := (Position * Support + ASource[R].Position * W) / Total;
      Level := (Level * Support + ASource[R].Level * W) / Total;
      Support := Total;
    end;
  end;
end;

function LearnEntryCues(const AWindows: array of TEntryWindow;
  const AProfiles: array of TAcousticProfile): TEntryCues;
var
  Start, Last, I: Integer;
  R: TEntryRole;
  Source: TEntryCues;
  Prior, Current, Ratio, Rise, SourceWeight, TotalWeight: Double;
  Span: Int64;

  function Activity(const Profile: TAcousticProfile): Double;
  begin
    { The evidence is a contrast in register, articulation or percussion,
      not a transcription of a particular instrument. }
    case R of
      erBass: Result := Max(Profile.SubWeight01, Profile.BassPulse01);
      erLead: Result := 1 - Profile.AttackSoftness01;
      erKit: Result := Profile.DrumPresence01;
    end;
    Result := EnsureRange(Result, 0.0, 1.0);
  end;

begin
  Result := Default(TEntryCues);
  if (Length(AWindows) < 2) or (Length(AWindows) <> Length(AProfiles)) then Exit;
  TotalWeight := 0;
  for I := 0 to High(AWindows) do TotalWeight := TotalWeight + Max(0.0, AWindows[I].Weight);
  if TotalWeight <= 0 then Exit;
  Start := 0;
  while Start < Length(AWindows) do
  begin
    Last := Start;
    while (Last < High(AWindows)) and
      (AWindows[Last + 1].SourceIndex = AWindows[Start].SourceIndex) do Inc(Last);
    Source := Default(TEntryCues);
    SourceWeight := 0;
    Span := 0;
    for I := Start to Last do
    begin
      { Never infer a transition across an omitted window, excerpt gap,
        recording boundary, zero weight or invalid measurement. }
      if not AProfiles[I].Valid or (AWindows[I].Weight <= 0) or
         (AWindows[I].SampleRate <= 0) or (AWindows[I].SampleRate <> AWindows[Start].SampleRate) or
         (AWindows[I].Frames <= 0) or (AWindows[I].Rms <= 0) or
         (AWindows[I].Start - AWindows[Start].Start <> Span) then
      begin
        Span := 0;
        Break;
      end;
      Inc(Span, AWindows[I].Frames);
      SourceWeight := SourceWeight + AWindows[I].Weight;
    end;
    if (Span > 0) and (Last > Start) then
    begin
      for R := Low(R) to High(R) do
      begin
        Prior := Activity(AProfiles[Start]);
        for I := Start + 1 to Last do
        begin
          Current := Activity(AProfiles[I]);
          Ratio := AWindows[Start].Rms / AWindows[I].Rms;
          { Require an independently louder passage and a clear rise
            over every preceding window. Never infer a missing note. }
          if (Ratio < 0.8) and (Current > Prior + 0.16) then
          begin
            Rise := (Current - Prior) / Current * Min(1.0, (1 - Ratio) * 2);
            if Rise > Source[R].Support then
            begin
              Source[R].Position := (AWindows[I].Start - AWindows[Start].Start) / Span;
              Source[R].Support := Rise;
              Source[R].Level := Ratio;
            end;
          end;
          Prior := Max(Prior, Current);
        end;
      end;
      PoolEntryCues(Result, Source, SourceWeight / TotalWeight);
    end;
    Start := Last + 1;
  end;
  for R := Low(R) to High(R) do Result[R].Support := Min(1.0, Result[R].Support);
end;

function SolveEntryPlan(const ACues: TEntryCues; ABars: Integer; ASeed: TGraphSeed): TEntryPlan;
var
  G: TGraph;
  Opt: TGraphSolveOptions;
  Report: TGraphSolveReport;
  Weights: TGraphValueWeights;
  R: TEntryRole;
  I, Target, WaitWeight, Count: Integer;
  Level, Mass: Double;
  JointRhythm: Boolean;
begin
  Result := Default(TEntryPlan);
  if ABars < 4 then Exit;
  Level := 0;
  Mass := 0;
  Opt := DefaultGraphSolveOptions;
  { A concurrent rise of low register and percussion is one rhythm
    section entrance. Choose its bar together, retaining separate
    note, accent and rest decisions inside the rhythm lattice. }
  JointRhythm := (ACues[erBass].Support > 0) and (ACues[erKit].Support > 0) and
    (Round(ACues[erBass].Position * ABars) = Round(ACues[erKit].Position * ABars));
  for R := Low(R) to High(R) do
  begin
    if (ACues[R].Support <= 0) or (JointRhythm and (R = erKit)) then Continue;
    Target := EnsureRange(Round(ACues[R].Position * ABars), 1, ABars - 1);
    Count := Min(ABars, Target + 2);
    G := TGraph.Create;
    try
      G.Seed := ASeed xor ($11405 + Ord(R) * 101);
      G.Reshape(Count, 1, 1);
      G.SetWrapAxes(False, False, False);
      G.CurrentPass := 'entry';
      G.PassMode := gpmOverlay;
      { Playing from the first bar stays legal. If waiting wins, the
        entry can anticipate or follow the observed change by one bar.
        Joining frees the ordinary score, it never forces an attack. }
      { NewRule names the direction from the allowed neighbour back
        to this value. Later cells therefore constrain the west edge. }
      G.AddValue('wait', 1).NewRule([gdWest], ['wait', 'join'])
        .NewRule([gdEast], ['wait']);
      G.AddValue('join', 1).NewRule([gdWest], ['play'])
        .NewRule([gdEast], ['wait']);
      G.AddValue('play', 1).NewRule([gdWest], ['play'])
        .NewRule([gdEast], ['play', 'join']);
      WaitWeight := EnsureRange(Round(100 * ACues[R].Support), 1, 99);
      if JointRhythm and (R = erBass) then
        WaitWeight := Max(WaitWeight, EnsureRange(Round(100 * ACues[erKit].Support), 1, 99));
      SetLength(Weights, 2);
      Weights[0].Value := 'wait';
      Weights[0].Weight := WaitWeight;
      Weights[1].Value := 'play';
      Weights[1].Weight := 100 - WaitWeight;
      for I := 0 to Count - 1 do
        if (I = 0) or (I < Target - 1) then
        begin
          G.SetAllowedValues(I, 0, 0, ['wait', 'play']);
          G.SetCellValueWeights(I, 0, 0, Weights);
        end
        else if I = Count - 1 then
          G.SetAllowedValues(I, 0, 0, ['join', 'play']);
      if not G.TrySolve(Opt, Report) then
        raise Exception.Create('Entry graph could not resolve source activity');
      Result.Solved := True;
      for I := 0 to Count - 1 do
        if G.PassGraph[0].Entry[I, 0, 0].Value = 'wait' then Inc(Result.FirstBar[R])
        else Break;
      if JointRhythm and (R = erBass) then Result.FirstBar[erKit] := Result.FirstBar[R];
      if Result.FirstBar[R] > 0 then
      begin
        Level := Level + ACues[R].Level * ACues[R].Support;
        Mass := Mass + ACues[R].Support;
      end;
    finally
      G.Free;
    end;
  end;
  if Mass > 0 then Result.OpeningLevel := EnsureRange(Round(100 * Sqrt(Level / Mass)), 1, 100)
  else if Result.Solved then Result.OpeningLevel := 100;
end;

end.
