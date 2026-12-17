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
  pythian.music.relationships,
  pythian.wfc.relationship.trace,
  pythian.tools.studio.style.pair,
  pythian.tools.studio.source.activity,
  pythian.tools.studio.relationship.trace,
  pythian.tools.studio.groove.trace,
  pythian.tools.studio.transient.trace,
  pythian.tools.studio.hook.compare,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.listening.manifest,
  pythian.tools.json;

procedure PrintUsage;
begin
  WriteLn('Pythian Style Fidelity Inspector (pure-Pascal, strictly read-only)');
  WriteLn('Usage:');
  WriteLn('  pythian.style.inspect compare-pair [--catalog <dir> | --left-catalog <dir> --right-catalog <dir>] --left <jobId> --right <jobId> [--treatment evolution|bridge|seed|physical|revision] [--json <out.json>]');
  WriteLn('  pythian.style.inspect compare-revisions [--catalog <dir> | --left-catalog <dir> --right-catalog <dir>] --left <jobId> --right <jobId> [--treatment revision|evolution|bridge|seed|physical] [--window-sec 14] [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-job --catalog <dir> --job <jobId> [--source-wav <file.wav>] [--cue-start <sec> --cue-end <sec>] [--timeline] [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-window --wav <file.wav> [--start-frame <n>] [--end-frame <n>] [--bpm <f>] [--timeline] [--json <out.json>]');
  WriteLn('  pythian.style.inspect inspect-style --catalog <dir> --style <styleId> [--json <out.json>]');
  WriteLn('  pythian.style.inspect inspect-wfc --catalog <dir> --job <jobId> [--bar <n>] [--cell <n>] [--role <role>] [--json <out.json>]');
  WriteLn('  pythian.style.inspect compare-hooks --catalog <dir> --job <jobId> [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-relationships --catalog <dir> --job <jobId> [--phrase <n>] [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-groove --catalog <dir> --job <jobId> [--verbose] [--json <out.json>]');
  WriteLn('  pythian.style.inspect trace-transients --wav <file.wav> [--start-frame <n>] [--end-frame <n>] [--bpm <f>] [--max-bars <n>] [--json <out.json>]');
  WriteLn('  pythian.style.inspect diff-style-candidate --left-pysg <a.pysg> --right-pysg <b.pysg> [--json <out.json>]');
  WriteLn('  pythian.style.inspect build-manifest --catalog <dir> --package <dir> --loudness <receipt.json> --takes <lbl:job:wav,...> [--excerpt <rel/path.wav>] [--branch <bname>] [--commit <sha>] [--base <sha>] [--main <sha>] [--replay <jobId>] [--expr-v0 <jobId> --expr-v1 <jobId>] --json <out.json>');
  WriteLn('  pythian.style.inspect verify-manifest --manifest <seed-map.json> --catalog <dir> --package <dir> [--loudness <receipt.json>] [--json <out.json>]');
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
  LCmd, LCatalog, LLeftCat, LRightCat, LLeft, LRight, LJobId, LSourceWav, LWav, LJsonOut: String;
  LStartFrame, LEndFrame: Int64;
  LCueStart, LCueEnd, LBpm, LWinSec: Double;
  LTimeline: Boolean;
  LComp: TStylePairComparison;
  LOnsets: TJournalRevisionOnsetComparison;
  LRep: TSourceActivityReport;
  LRelRep: TRelationshipTraceReport;
  LGrooveRep: TGrooveTraceReport;
  LTransRep: TTransientTraceReport;
  LScDiff: TStyleCandidateDiffReport;
  LManRep: TListeningManifestReport;
  LTakeSpecs: TListeningTakeSpecs;
  LTakesCsv: String;
  LParts, LTri: TStringList;
  LTI: Integer;
  LFs: TFileStream;
  LBuf: RawByteString;
  LD: TJSONData;
  LObj, LPairObj, LOnsetObj: TJSONObject;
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
      LLeftCat := GetOpt('--left-catalog', LCatalog);
      LRightCat := GetOpt('--right-catalog', LCatalog);
      LLeft := GetOpt('--left', '');
      LRight := GetOpt('--right', '');
      if (LLeftCat = '') or (LRightCat = '') or (LLeft = '') or (LRight = '') then
      begin
        PrintUsage;
        Halt(2);
      end;
      LComp := CompareStudioStyleTakeDirs(LLeftCat, LLeft, LRightCat, LRight,
        GetOpt('--treatment', 'evolution'));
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
    else if LCmd = 'compare-revisions' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LLeftCat := GetOpt('--left-catalog', LCatalog);
      LRightCat := GetOpt('--right-catalog', LCatalog);
      LLeft := GetOpt('--left', '');
      LRight := GetOpt('--right', '');
      LWinSec := StrToFloatDef(GetOpt('--window-sec', '14'), 14.0);
      if (LLeftCat = '') or (LRightCat = '') or (LLeft = '') or (LRight = '') then
      begin
        PrintUsage;
        Halt(2);
      end;
      LComp := CompareStudioStyleTakeDirs(LLeftCat, LLeft, LRightCat, LRight,
        GetOpt('--treatment', 'revision'));
      LOnsets := CompareStudioJobOnsets(LLeftCat, LLeft, LRightCat, LRight, LWinSec, 50.0);
      WriteLn(FormatStylePairComparisonText(LComp));
      WriteLn(FormatJournalOnsetComparisonText(LOnsets));
      if LJsonOut <> '' then
      begin
        LObj := TJSONObject.Create;
        try
          LObj.Add('format', 'pythian.studio.revision.compare.v1');
          LPairObj := EncodeStylePairComparisonJSON(LComp);
          LOnsetObj := EncodeJournalOnsetComparisonJSON(LOnsets);
          LObj.Add('pair', LPairObj);
          LObj.Add('onsets', LOnsetObj);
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
    else if LCmd = 'trace-relationships' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--job', '');
      if (LCatalog = '') or (LJobId = '') then begin PrintUsage; Halt(2); end;
      LRelRep := TraceStudioJobRelationships(LCatalog, LJobId,
        StrToIntDef(GetOpt('--phrase', '-1'), -1));
      WriteLn(FormatRelationshipTraceText(LRelRep));
      if LJsonOut <> '' then
      begin
        LObj := EncodeRelationshipTraceReportJSON(LRelRep);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'trace-groove' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LJobId := GetOpt('--job', '');
      if (LCatalog = '') or (LJobId = '') then begin PrintUsage; Halt(2); end;
      LGrooveRep := TraceStudioJobGroove(LCatalog, LJobId);
      WriteLn(FormatGrooveTraceText(LGrooveRep, HasFlag('--verbose')));
      if LJsonOut <> '' then
      begin
        LObj := EncodeGrooveTraceJSON(LGrooveRep);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'trace-transients' then
    begin
      LWav := GetOpt('--wav', '');
      if LWav = '' then
      begin
        PrintUsage;
        Halt(2);
      end;
      LStartFrame := StrToInt64Def(GetOpt('--start-frame', '0'), 0);
      LEndFrame := StrToInt64Def(GetOpt('--end-frame', '-1'), -1);
      LBpm := StrToFloatDef(GetOpt('--bpm', '0'), 0.0);
      LTransRep := TraceSourceWavTransients(LWav, LStartFrame, LEndFrame, LBpm);
      WriteLn(FormatTransientTraceText(LTransRep, StrToIntDef(GetOpt('--max-bars', '12'), 12)));
      if LJsonOut <> '' then
      begin
        LObj := EncodeTransientTraceJSON(LTransRep);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'diff-style-candidate' then
    begin
      LLeft := GetOpt('--left-pysg', '');
      LRight := GetOpt('--right-pysg', '');
      if (LLeft = '') or (LRight = '') then begin PrintUsage; Halt(2); end;
      LScDiff := CompareStyleCandidateFiles(LLeft, LRight);
      WriteLn(FormatStyleCandidateDiffText(LScDiff));
      if LJsonOut <> '' then
      begin
        LObj := EncodeStyleCandidateDiffJSON(LScDiff);
        try
          WriteJSONFile(LJsonOut, LObj);
        finally
          LObj.Free;
        end;
      end;
    end
    else if LCmd = 'build-manifest' then
    begin
      LCatalog := GetOpt('--catalog', '');
      LTakesCsv := GetOpt('--takes', '');
      if (LCatalog = '') or (LTakesCsv = '') or (LJsonOut = '') then begin PrintUsage; Halt(2); end;
      LParts := TStringList.Create;
      LTri := TStringList.Create;
      try
        LParts.Delimiter := ',';
        LParts.StrictDelimiter := True;
        LParts.DelimitedText := LTakesCsv;
        SetLength(LTakeSpecs, LParts.Count);
        LTri.Delimiter := ':';
        LTri.StrictDelimiter := True;
        for LTI := 0 to LParts.Count - 1 do
        begin
          LTri.DelimitedText := Trim(LParts[LTI]);
          if LTri.Count < 2 then raise Exception.Create('Invalid --takes item (need label:job[:export]): ' + LParts[LTI]);
          LTakeSpecs[LTI].LabelName := Trim(LTri[0]);
          LTakeSpecs[LTI].JobId := Trim(LTri[1]);
          if LTri.Count >= 3 then LTakeSpecs[LTI].ExportFile := Trim(LTri[2])
          else LTakeSpecs[LTI].ExportFile := '';
        end;
      finally
        LTri.Free;
        LParts.Free;
      end;
      LObj := BuildListeningPackageManifest(
        LCatalog,
        GetOpt('--package', ''),
        GetOpt('--loudness', ''),
        GetOpt('--excerpt', ''),
        GetOpt('--branch', ''),
        GetOpt('--commit', ''),
        GetOpt('--base', ''),
        GetOpt('--main', ''),
        LTakeSpecs,
        GetOpt('--replay', ''),
        GetOpt('--expr-v0', ''),
        GetOpt('--expr-v1', ''));
      try
        WriteJSONFile(LJsonOut, LObj);
        WriteLn('Built & verified manifest: ', LJsonOut);
      finally
        LObj.Free;
      end;
    end
    else if LCmd = 'verify-manifest' then
    begin
      LWav := GetOpt('--manifest', '');
      LCatalog := GetOpt('--catalog', '');
      if (LWav = '') or (LCatalog = '') then begin PrintUsage; Halt(2); end;
      LFs := TFileStream.Create(LWav, fmOpenRead or fmShareDenyWrite);
      try
        SetLength(LBuf, LFs.Size);
        if LFs.Size > 0 then LFs.ReadBuffer(LBuf[1], LFs.Size);
      finally
        LFs.Free;
      end;
      LD := ParseNativeJSON(UTF8Decode(LBuf));
      try
        if not (LD is TJSONObject) then raise Exception.Create('Manifest root must be a JSON object');
        LManRep := VerifyListeningPackageManifest(
          TJSONObject(LD), LCatalog, GetOpt('--package', ''), GetOpt('--loudness', ''));
        WriteLn(FormatListeningManifestReportText(LManRep));
        if LJsonOut <> '' then
        begin
          LObj := EncodeListeningManifestReportJSON(LManRep);
          try
            WriteJSONFile(LJsonOut, LObj);
          finally
            LObj.Free;
          end;
        end;
        if not LManRep.Valid then Halt(1);
      finally
        LD.Free;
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
