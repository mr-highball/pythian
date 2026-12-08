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
program pythian_luthier_viewer;

{$mode delphi}
{$H+}

{ Optional external companion inspector for Pythian physical modeling telemetry
  and 3D OBJ/STL body modal extraction. Builds 100% headless with standard FPC
  by default (zero Castle Game Engine dependency in Pythian core!). }

uses
  Classes, SysUtils, Math,
  pythian.phys.types,
  pythian.phys.body.modal,
  pythian.phys.body.mesh;

function ExtractJsonField(const ALine, AKey: String): Double;
var
  LPos, LEnd: Integer;
  LTag, LVal: String;
  LFS: TFormatSettings;
begin
  Result := 0.0;
  LTag := '"' + AKey + '":';
  LPos := Pos(LTag, ALine);
  if LPos <= 0 then Exit;
  Inc(LPos, Length(LTag));
  LEnd := LPos;
  while (LEnd <= Length(ALine)) and (not (ALine[LEnd] in [',', '}', ']'])) do
    Inc(LEnd);
  LVal := Trim(Copy(ALine, LPos, LEnd - LPos));
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  Result := StrToFloatDef(LVal, 0.0, LFS);
end;

procedure InspectTelemetryFile(const APath: String);
var
  LLines: TStringList;
  I, LFrames: Integer;
  LEnergyMax, LFretMax, LMinRail, LConeMax, LV: Double;
begin
  if not FileExists(APath) then
    raise Exception.Create('Telemetry file not found: ' + APath);
  LLines := TStringList.Create;
  try
    LLines.LoadFromFile(APath);
    LFrames := 0;
    LEnergyMax := 0.0;
    LFretMax := 0.0;
    LMinRail := 1.0;
    LConeMax := 0.0;
    for I := 0 to LLines.Count - 1 do
    begin
      if Pos('"type":"header"', LLines[I]) > 0 then
        WriteLn('Header: ', LLines[I])
      else if Pos('"type":"frame"', LLines[I]) > 0 then
      begin
        Inc(LFrames);
        LV := ExtractJsonField(LLines[I], 'energy_j');
        if LV > LEnergyMax then LEnergyMax := LV;
        LV := ExtractJsonField(LLines[I], 'fret_max_n');
        if LV > LFretMax then LFretMax := LV;
        LV := ExtractJsonField(LLines[I], 'rail_frac');
        if (LV > 0.0) and (LV < LMinRail) then LMinRail := LV;
        LV := Abs(ExtractJsonField(LLines[I], 'cone_x'));
        if LV > LConeMax then LConeMax := LV;
      end;
    end;
    WriteLn(Format('Inspected %d physics frames: MaxEnergy=%.4e J | MaxFretForce=%.3f N | MinB+Rail=%.3f | MaxConeX=%.4f mm',
      [LFrames, LEnergyMax, LFretMax, LMinRail, LConeMax * 1000.0]));
  finally
    LLines.Free;
  end;
end;

procedure InspectMeshFile(const APath: String);
var
  LMesh: TPhysBodyMesh;
  LProf: TPhysicalRigProfile;
  LModes: TBodyEigenModes;
  I: Integer;
begin
  LMesh := LoadBodyMeshFile(APath);
  LProf := DefaultPhysicalRigProfile(pikAcousticSteelGuitar, pqtStudio);
  LModes := ExtractBodyModesFromMesh(LMesh, LProf.Body, 48);
  WriteLn(Format('Mesh %s: %d vertices, %d triangles -> %d extracted structural eigenmodes',
    [APath, Length(LMesh.Vertices), Length(LMesh.Triangles), Length(LModes)]));
  for I := 0 to Min(9, High(LModes)) do
    WriteLn(Format('  Mode %2d: f=%7.2f Hz  zeta=%.4f  phi_bridge=%.3f',
      [I, LModes[I].FreqHz, LModes[I].DampingRatio, LModes[I].PhiBridgeU]));
end;

begin
  if ParamCount < 2 then
  begin
    WriteLn('Usage:');
    WriteLn('  pythian.luthier.viewer telemetry <file.jsonl>');
    WriteLn('  pythian.luthier.viewer mesh <body.obj|body.stl>');
    Halt(1);
  end;
  if LowerCase(ParamStr(1)) = 'telemetry' then
    InspectTelemetryFile(ParamStr(2))
  else if LowerCase(ParamStr(1)) = 'mesh' then
    InspectMeshFile(ParamStr(2))
  else
  begin
    WriteLn('Unknown mode: ', ParamStr(1));
    Halt(1);
  end;
end.
