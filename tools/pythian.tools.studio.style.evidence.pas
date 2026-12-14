(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.style.evidence;

{$mode delphi}
{$H+}

interface

uses fpjson;

type
  TStudioLeadSteps = set of 0..15;

{ Both the worker and the WFC-free session reader check the same saved
  arrays. An absent attack supplies no evidence about the backing. }
function ReadObservedAttacks(const AValue: TJSONData): TStudioLeadSteps;
function ReadLinkedSteps(const ASteps: TJSONData; const AKnown: TStudioLeadSteps;
  const AName: String): TStudioLeadSteps;

implementation

uses pythian.audio;

function ReadObservedAttacks(const AValue: TJSONData): TStudioLeadSteps;
var
  I: Integer;
  LNote: TJSONData;
begin
  Result := [];
  if (AValue = nil) or (AValue.JSONType <> jtArray) or (AValue.Count <> 16) then
    raise EAudio.Create('Expected sixteen lead attack slots');
  for I := 0 to 15 do
  begin
    LNote := TJSONArray(AValue)[I];
    if (LNote.JSONType <> jtNumber) or (LNote.AsFloat < -1) or
       (LNote.AsFloat > 127) or (Frac(LNote.AsFloat) <> 0) then
      raise EAudio.Create('Invalid lead attack pitch');
    if LNote.AsInteger < 0 then Continue;
    Include(Result, I);
  end;
end;

function ReadLinkedSteps(const ASteps: TJSONData; const AKnown: TStudioLeadSteps;
  const AName: String): TStudioLeadSteps;
var
  J, LStep, LPrevious: Integer;
  LValue: TJSONData;
begin
  Result := [];
  if ASteps = nil then Exit;
  if (ASteps.JSONType <> jtArray) or (ASteps.Count > 16) then
    raise EAudio.Create('Invalid ' + AName + ' steps');
  LPrevious := -1;
  for J := 0 to ASteps.Count - 1 do
  begin
    LValue := TJSONArray(ASteps)[J];
    if (LValue.JSONType <> jtNumber) or (LValue.AsFloat <= LPrevious) or
       (LValue.AsFloat > 15) or (Frac(LValue.AsFloat) <> 0) then
      raise EAudio.Create('Invalid ' + AName + ' step');
    LStep := LValue.AsInteger;
    if not (LStep in AKnown) then
      raise EAudio.Create(AName + ' without an observed lead attack');
    Include(Result, LStep);
    LPrevious := LStep;
  end;
end;

end.
