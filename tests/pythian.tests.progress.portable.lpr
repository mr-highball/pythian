(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_tests_progress_portable;
{$mode delphi}
{$H+}
uses SysUtils, pythian.audio, pythian.progress;
type
  TObserver = class
    Last: TWorkProgress;
    Abort: Boolean;
    procedure Receive(const AProgress: TWorkProgress);
  end;
procedure TObserver.Receive(const AProgress: TWorkProgress);
begin
  Last := AProgress;
  if Abort then raise EAudio.Create('Caller cancelled');
end;
var P: TObserver; Rejected: Boolean; B: TWorkBudget;
begin
  P := TObserver.Create; B := nil;
  try
    ReportWork(P.Receive, 'large-file', wuBytes, Int64(2147483648), Int64(4294967296), 3);
    if (P.Last.Done <> Int64(2147483648)) or (P.Last.Total <> Int64(4294967296)) or
      (P.Last.Pass <> 3) or (WorkUnitName(P.Last.Units) <> 'bytes') then
      raise Exception.Create('Callback truncated a large source count');
    ReportWork(P.Receive, 'discover', wuItems, 123, 0);
    if (P.Last.Done <> 123) or (P.Last.Total <> 0) then
      raise Exception.Create('Unknown total changed');
    ReportWork(P.Receive, 'selection', wuMilliseconds, 30000, 135000);
    if (P.Last.Done <> 30000) or (P.Last.Total <> 135000) or
      (WorkUnitName(P.Last.Units) <> 'milliseconds') then
      raise Exception.Create('Selected audio time changed across consumers');
    P.Abort := True; Rejected := False;
    try ReportWork(P.Receive, 'stop', wuFrames, 1, 2)
    except on EAudio do Rejected := True end;
    if not Rejected then raise Exception.Create('Callback exception swallowed');
    P.Abort := False; Rejected := False;
    try ReportWork(P.Receive, 'invalid', wuFrames, 3, 2)
    except on EAudio do Rejected := True end;
    if not Rejected then raise Exception.Create('Invalid progress accepted');
    B := TWorkBudget.Create(9007199254740991, 'Compound operation');
    B.Charge(Int64(4294967296)); B.Charge(9007194959773695);
    if (B.Used <> 9007199254740991) or (B.Remaining <> 0) then
      raise Exception.Create('Shared work budget loses exact large accumulation');
    Rejected := False;
    try B.Charge(1) except on EAudio do Rejected := True end;
    if not Rejected or (B.Used <> B.Maximum) then
      raise Exception.Create('Excessive shared charge mutates the retained budget');
    Rejected := False;
    try B.Charge(-1) except on EAudio do Rejected := True end;
    if not Rejected or (B.Used <> B.Maximum) then
      raise Exception.Create('Invalid shared charge mutates the retained budget');
    WriteLn('PASS portable progress: large counts, unknown totals, shared work and exception propagation');
  finally B.Free; P.Free end;
end.
