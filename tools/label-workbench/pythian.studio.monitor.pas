(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.studio.monitor;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  JS,
  Web;

type
  TPausePlayback = procedure of object;

  TWebAudioNode = class external name 'AudioNode'
    procedure connect(const ADestination: TWebAudioNode); overload;
    procedure disconnect;
  end;

  TWebAudioDestinationNode = class external name 'AudioDestinationNode' (TWebAudioNode)
  end;

  TWebAudioParam = class external name 'AudioParam'
    value: Double;
  end;

  TWebAudioGainNode = class external name 'GainNode' (TWebAudioNode)
    gain: TWebAudioParam;
  end;

  TMonitorContext = class external name 'AudioContext'
    state: String;
    destination: TWebAudioDestinationNode;
    function createGain: TWebAudioGainNode;
    function close: TJSPromise;
  end;

function PlaybackClockText(const ASeconds: Double; const ATenths: Boolean = False): String;
function MonitorLevel: Double;
procedure SetMonitorLevel(const AValue: Double);

{ Each graph owns one output gain. Its original headroom stays independent of
  the monitor setting and of any per-track mix controls upstream. }
function CreateMonitorGain(const AContext: TMonitorContext;
  const ANominal: Double = 1.0; const ADestination: TWebAudioNode = nil;
  const APause: TPausePlayback = nil): TWebAudioGainNode;
procedure ReleaseMonitorGain(var ANode: TWebAudioGainNode);
procedure PauseOtherPlayback(const AOutput: TWebAudioGainNode;
  const AMedia: TJSHTMLMediaElement = nil);

implementation

uses
  Math, SysUtils;

type
  TMonitorOutput = record
    Node: TWebAudioGainNode;
    Nominal: Double;
    Pause: TPausePlayback;
  end;

var
  GLevel: Double = 1.0;
  GOutputs: array of TMonitorOutput;

function PlaybackClockText(const ASeconds: Double; const ATenths: Boolean): String;
var
  LUnits, LSeconds, LHours: Integer;
begin
  if ATenths then
  begin
    LUnits := Max(0, Round(10 * ASeconds));
    LSeconds := LUnits div 10;
  end
  else LSeconds := Max(0, Round(ASeconds));
  LHours := LSeconds div 3600;
  Result := Format('%.2d:%.2d', [(LSeconds div 60) mod 60, LSeconds mod 60]);
  if LHours > 0 then Result := IntToStr(LHours) + ':' + Result;
  if ATenths then Result := Result + '.' + IntToStr(LUnits mod 10);
end;

function MonitorLevel: Double;
begin
  Result := GLevel;
end;

procedure SetMonitorLevel(const AValue: Double);
var
  I: Integer;
begin
  if not IsFinite(AValue) then Exit;
  GLevel := Max(0.0, Min(1.0, AValue));
  for I := 0 to High(GOutputs) do
    GOutputs[I].Node.gain.value := GLevel * GOutputs[I].Nominal;
end;

function CreateMonitorGain(const AContext: TMonitorContext;
  const ANominal: Double; const ADestination: TWebAudioNode;
  const APause: TPausePlayback): TWebAudioGainNode;
var
  I: Integer;
begin
  Result := AContext.createGain;
  Result.gain.value := GLevel * ANominal;
  if ADestination <> nil then
    Result.connect(ADestination)
  else
    Result.connect(AContext.destination);
  I := Length(GOutputs);
  SetLength(GOutputs, I + 1);
  GOutputs[I].Node := Result;
  GOutputs[I].Nominal := ANominal;
  GOutputs[I].Pause := APause;
end;

{ A graph owns one output, even when it plays several stems or notes.
  Hand playback over only once that graph or a media element has started. }
procedure PauseOtherPlayback(const AOutput: TWebAudioGainNode;
  const AMedia: TJSHTMLMediaElement);
var
  I: Integer;
  LElements: TJSNodeList;
  LItem: TJSHTMLMediaElement;
begin
  LElements := document.querySelectorAll('audio, video');
  for I := 0 to LElements.length - 1 do
  begin
    LItem := TJSHTMLMediaElement(LElements.item(I));
    if (LItem <> AMedia) and not LItem.paused then LItem.pause;
  end;
  for I := 0 to High(GOutputs) do
    if (GOutputs[I].Node <> AOutput) and Assigned(GOutputs[I].Pause) then
      GOutputs[I].Pause();
end;

procedure ReleaseMonitorGain(var ANode: TWebAudioGainNode);
var
  I: Integer;
begin
  if ANode = nil then Exit;
  for I := 0 to High(GOutputs) do
    if GOutputs[I].Node = ANode then
    begin
      GOutputs[I] := GOutputs[High(GOutputs)];
      SetLength(GOutputs, High(GOutputs));
      Break;
    end;
  ANode.disconnect;
  ANode := nil;
end;

end.
