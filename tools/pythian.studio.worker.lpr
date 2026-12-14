(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program StudioWorker;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  pythian.tools.studio.worker;

var
  LSlot: Integer;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  try
    if (ParamCount < 3) or (ParamCount > 4) then
    begin
      raise Exception.Create('Usage: pythian.studio.worker CATALOG_ROOT JOB_ID LIBRARY_ROOT [WORKER_SLOT]');
    end;
    LSlot := 0;
    if ParamCount = 4 then
      LSlot := StrToIntDef(ParamStr(4), 0);
    if not RunStudioWorker(ParamStr(1), ParamStr(2), ParamStr(3), LSlot) then
    begin
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': native Studio worker failed; inspect retained job evidence');
      ExitCode := 1;
    end;
  end;
end.
