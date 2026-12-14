(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.progress;

{$mode delphi}{$H+}

interface

uses
  pythian.progress;

type
  { Native presentation only. Per-stage throttling retains interleaved phase
    counters, starts/resets and completion without logging every core block. }
  TConsoleWorkProgress = class
  private
    type
      TStage = record
        Name: String;
        Units: TWorkUnit;
        Pass: Integer;
        LastDone: Int64;
        LastTotal: Int64;
        EmittedAt: QWord;
      end;
    var
      FStages: array of TStage;
  public
    procedure Observe(const AProgress: TWorkProgress);
  end;

implementation

uses
  SysUtils;

procedure TConsoleWorkProgress.Observe(const AProgress: TWorkProgress);
var
  LIndex: Integer;
  LNow: QWord;
  LEmit: Boolean;
begin
  LIndex := 0;
  while (LIndex < Length(FStages)) and (FStages[LIndex].Name <> AProgress.Stage) do
    Inc(LIndex);
  LEmit := LIndex = Length(FStages);
  if LEmit then
  begin
    SetLength(FStages, LIndex + 1);
    FStages[LIndex].Name := AProgress.Stage;
  end;
  LNow := GetTickCount64;
  LEmit := LEmit or (AProgress.Done = 0) or
    (AProgress.Done < FStages[LIndex].LastDone) or
    (AProgress.Total <> FStages[LIndex].LastTotal) or
    (AProgress.Units <> FStages[LIndex].Units) or
    (AProgress.Pass <> FStages[LIndex].Pass) or
    ((AProgress.Total > 0) and (AProgress.Done = AProgress.Total)) or
    (LNow - FStages[LIndex].EmittedAt >= 250);
  FStages[LIndex].Units := AProgress.Units;
  FStages[LIndex].Pass := AProgress.Pass;
  FStages[LIndex].LastDone := AProgress.Done;
  FStages[LIndex].LastTotal := AProgress.Total;
  if LEmit then
  begin
    Write(StdErr, AProgress.Stage, ' ', AProgress.Done);
    if AProgress.Total > 0 then
      Write(StdErr, '/', AProgress.Total);
    Write(StdErr, ' ', WorkUnitName(AProgress.Units));
    if AProgress.Pass > 0 then
      Write(StdErr, ' pass ', AProgress.Pass);
    WriteLn(StdErr);
    FStages[LIndex].EmittedAt := LNow;
  end;
end;

end.
