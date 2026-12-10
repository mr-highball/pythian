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
