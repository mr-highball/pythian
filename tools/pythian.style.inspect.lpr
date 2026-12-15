(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian.style.inspect;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  fpjson,
  pythian.wfc.source.activity,
  pythian.tools.studio.style.pair,
  pythian.tools.studio.source.activity,
  pythian.tools.studio.hook.compare,
  pythian.tools.studio.wfc.edit;

procedure PrintUsage;
begin
  WriteLn('Pythian Style Fidelity Inspector (pure-Pascal, strictly read-only)');
  WriteLn('Usage:');
  WriteLn('  pythian.style.inspect compare-pair --catalog <dir> --left <jobId> --right <jobId> [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-job --catalog <dir> --job <jobId> [--source-wav <file.wav>] [--cue-start <sec> --cue-end <sec>] [--timeline] [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-window --wav <file.wav> [--start-frame <n>] [--end-frame <n>] [--bpm <f>] [--timeline] [--json <out.json>]');
  WriteLn('  pythian.style.inspect inspect-style --catalog <dir> --style <styleId> [--json <out.json>]');
  WriteLn('  pythian.style.inspect inspect-wfc --catalog <dir> --job <jobId> [--bar <n>] [--cell <n>] [--role <role>] [--json <out.json>]');
  WriteLn('  pythian.style.inspect compare-hooks --catalog <dir> --job <jobId> [--json <out.json>]');
end;

function GetOpt(const AName: String; const ADefault: String = ''): String;
var
  I: Integer;
begin
  Result := ADefault;
  for I := 2 to ParamCount - 1 do
    if ParamStr(I) = AName then
      Exit(ParamStr(I + 1));
end;

function HasFlag(const AName: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 2 to ParamCount do
    if ParamStr(I) = AName then Exit(True);
end;

procedure WriteJSONFile(const APath: String; const AObj: TJSONObject);
var
  LFs: TFileStream;
  LText: RawByteString;
begin
  if (APath = '') or (AObj = nil) then Exit;
  ForceDirectories(ExtractFileDir(ExpandFileName(APath)));
  LText := UTF8Encode(AObj.FormatJSON([], 2)) + LineEnding;
  LFs := TFileStream.Create(APath, fmCreate);
  try
    if Length(LText) > 0 then
      LFs.WriteBuffer(LText[1], Length(LText));
  finally
    LFs.Free;
  end;
end;

var
  LCmd, LCatalog, LLeft, LRight, LJobId, LSourceWav, LWav, LJsonOut: String;
  LStartFrame, LEndFrame: Int64;
  LCueStart, LCueEnd, LBpm: Double;
  LTimeline: Boolean;
  LComp: TStylePairComparison;
  LRep: TSourceActivityReport;
  LObj: TJSONObject;
begin
  if ParamCount < 1 then
  begin
    PrintUsage;
    Halt(2);
  end;

  LCmd := LowerCase(ParamStr(1));
  LJsonOut := GetOpt('--json', '');

  try
    if LCmd = 'compare-pair' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LLeft := GetOpt('--left', '');
      LRight := GetOpt('--right', '');
      if (LCatalog = '') or (LLeft = '') or (LRight = '') then
      begin
        PrintUsage;
        Halt(2);
      end;
      LComp := CompareStudioStyleTakeJobs(LCatalog, LLeft, LRight);
      WriteLn(FormatStylePairComparisonText(LComp));
      if LJsonOut <> '' then
      begin
        LObj := EncodeStylePairComparisonJSON(LComp);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'trace-job' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--job', '');
      LSourceWav := GetOpt('--source-wav', '');
      LCueStart := StrToFloatDef(GetOpt('--cue-start', '-1'), -1.0);
      LCueEnd := StrToFloatDef(GetOpt('--cue-end', '-1'), -1.0);
      LTimeline := HasFlag('--timeline');
      if (LCatalog = '') or (LJobId = '') then
      begin
        PrintUsage;
        Halt(2);
      end;
      LRep := TraceStudioJobSourceActivity(LCatalog, LJobId, LSourceWav,
        LTimeline, LCueStart, LCueEnd);
      WriteLn(FormatSourceActivityReportText(LRep));
      if LJsonOut <> '' then
      begin
        LObj := EncodeSourceActivityReportJSON(LRep);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'trace-window' then
    begin
      LWav := GetOpt('--wav', '');
      LStartFrame := StrToInt64Def(GetOpt('--start-frame', '0'), 0);
      LEndFrame := StrToInt64Def(GetOpt('--end-frame', '-1'), -1);
      LBpm := StrToFloatDef(GetOpt('--bpm', '0'), 0.0);
      LTimeline := HasFlag('--timeline');
      if LWav = '' then
      begin
        PrintUsage;
        Halt(2);
      end;
      LRep := AnalyzeSourceWavWindowActivity(LWav, LStartFrame, LEndFrame, LBpm, LTimeline);
      WriteLn(FormatSourceActivityReportText(LRep));
      if LJsonOut <> '' then
      begin
        LObj := EncodeSourceActivityReportJSON(LRep);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'inspect-style' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--style', '');
      if (LCatalog = '') or (LJobId = '') then begin PrintUsage; Halt(2); end;
      LObj := InspectStudioStyle(LCatalog, LJobId);
      try
        WriteLn(LObj.FormatJSON([], 2));
        if LJsonOut <> '' then WriteJSONFile(LJsonOut, LObj);
      finally
        LObj.Free;
      end;
    end
    else if LCmd = 'inspect-wfc' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--job', '');
      if (LCatalog = '') or (LJobId = '') then begin PrintUsage; Halt(2); end;
      LObj := InspectStudioWfcGraph(LCatalog, LJobId,
        StrToIntDef(GetOpt('--bar', '-1'), -1),
        StrToIntDef(GetOpt('--cell', '-1'), -1),
        GetOpt('--role', 'lead'));
      try
        WriteLn(LObj.FormatJSON([], 2));
        if LJsonOut <> '' then WriteJSONFile(LJsonOut, LObj);
      finally
        LObj.Free;
      end;
    end
    else if LCmd = 'compare-hooks' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--job', '');
      if (LCatalog = '') or (LJobId = '') then begin PrintUsage; Halt(2); end;
      LObj := CompareStudioJobHooks(LCatalog, LJobId);
      try
        WriteLn(LObj.FormatJSON([], 2));
        if LJsonOut <> '' then WriteJSONFile(LJsonOut, LObj);
      finally
        LObj.Free;
      end;
    end
    else
    begin
      WriteLn(StdErr, 'Unknown command: ', LCmd);
      PrintUsage;
      Halt(2);
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'ERROR [', E.ClassName, ']: ', E.Message);
      Halt(1);
    end;
  end;
end.
