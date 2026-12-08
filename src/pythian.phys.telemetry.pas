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
unit pythian.phys.telemetry;

{$mode delphi}
{$H+}

interface

uses
  Classes, pythian.phys.types;

type
  { Compact pure-Pascal JSONL telemetry writer for offline physical inspection
    and optional external 3D visualizers (e.g. tools/luthier-viewer CGE app).
    Zero dependency on any graphics engine or external JSON runtime. }
  TPhysicalTelemetryWriter = class
  private
    FStream: TStream;
    FOwnsStream: Boolean;
    FFrameCount: Integer;
    procedure WriteRawLine(const ALine: String);
  public
    constructor CreateToFile(const APath: String);
    constructor CreateToStream(const AStream: TStream; const AOwnsStream: Boolean = False);
    destructor Destroy; override;
    procedure WriteHeader(const AProfile: TPhysicalRigProfile; const ASimRate: Integer);
    procedure WriteFrame(const AFrame: TPhysicalTelemetryFrame);
    property FrameCount: Integer read FFrameCount;
  end;

implementation

uses
  SysUtils;

function FmtFloat(const X: Double): String;
{$IFNDEF PAS2JS}
var
  LFS: TFormatSettings;
{$ENDIF}
begin
  {$IFDEF PAS2JS}
  Result := FormatFloat('0.######E+00', X);
  {$ELSE}
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  Result := FormatFloat('0.######E+00', X, LFS);
  {$ENDIF}
end;

function JsonEsc(const S: String): String;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if S[I] = '"' then Result := Result + '\"'
    else if S[I] = '\' then Result := Result + '\\'
    else if Ord(S[I]) >= 32 then Result := Result + S[I];
end;

constructor TPhysicalTelemetryWriter.CreateToFile(const APath: String);
begin
  {$IFDEF PAS2JS}
  raise Exception.Create('File telemetry requires native runtime: ' + APath);
  {$ELSE}
  CreateToStream(TFileStream.Create(APath, fmCreate), True);
  {$ENDIF}
end;

constructor TPhysicalTelemetryWriter.CreateToStream(const AStream: TStream;
  const AOwnsStream: Boolean);
begin
  inherited Create;
  FStream := AStream;
  FOwnsStream := AOwnsStream;
  FFrameCount := 0;
end;

destructor TPhysicalTelemetryWriter.Destroy;
begin
  if FOwnsStream then
    FStream.Free;
  inherited Destroy;
end;

procedure TPhysicalTelemetryWriter.WriteRawLine(const ALine: String);
{$IFNDEF PAS2JS}
var
  LBytes: AnsiString;
{$ENDIF}
begin
  if FStream = nil then Exit;
  {$IFNDEF PAS2JS}
  LBytes := AnsiString(ALine + #10);
  if Length(LBytes) > 0 then
    FStream.WriteBuffer(LBytes[1], Length(LBytes));
  {$ENDIF}
end;

procedure TPhysicalTelemetryWriter.WriteHeader(const AProfile: TPhysicalRigProfile;
  const ASimRate: Integer);
begin
  WriteRawLine(
    '{"type":"header","version":' + IntToStr(PhysicalModelVersion) +
    ',"caption":"' + JsonEsc(AProfile.Caption) + '"' +
    ',"quality":"' + PhysicalQualityTierKey(AProfile.Quality) + '"' +
    ',"sim_rate":' + IntToStr(ASimRate) +
    ',"strings":' + IntToStr(Length(AProfile.Strings)) +
    ',"body_modes":' + IntToStr(AProfile.Body.ModeCount) + '}');
end;

procedure TPhysicalTelemetryWriter.WriteFrame(const AFrame: TPhysicalTelemetryFrame);
var
  I, LLen: Integer;
{$IFDEF PAS2JS}
  LS: String;
{$ELSE}
  LSb: TStringBuilder;
{$ENDIF}
begin
  {$IFDEF PAS2JS}
  LS := '{"type":"frame","t":' + FmtFloat(AFrame.TimeSeconds) +
    ',"strings":' + IntToStr(AFrame.StringCount) +
    ',"n":' + IntToStr(AFrame.GridPointsPerString) +
    ',"energy_j":' + FmtFloat(AFrame.TotalEnergyJ) +
    ',"fret_max_n":' + FmtFloat(AFrame.FretContactForceMax) +
    ',"bridge_vu":' + FmtFloat(AFrame.BridgeVelocityU) +
    ',"bridge_vv":' + FmtFloat(AFrame.BridgeVelocityV) +
    ',"pickup_v":' + FmtFloat(AFrame.PickupVoltage) +
    ',"rail_frac":' + FmtFloat(AFrame.AmpRailVoltageFrac) +
    ',"cone_x":' + FmtFloat(AFrame.SpeakerExcursionM) + ',"u":[';
  LLen := Length(AFrame.StringDisplacementU);
  for I := 0 to LLen - 1 do
  begin
    if I > 0 then LS := LS + ',';
    LS := LS + FmtFloat(AFrame.StringDisplacementU[I]);
  end;
  WriteRawLine(LS + ']}');
  {$ELSE}
  LSb := TStringBuilder.Create(4096);
  try
    LSb.Append('{"type":"frame","t":'); LSb.Append(FmtFloat(AFrame.TimeSeconds));
    LSb.Append(',"strings":'); LSb.Append(AFrame.StringCount);
    LSb.Append(',"n":'); LSb.Append(AFrame.GridPointsPerString);
    LSb.Append(',"energy_j":'); LSb.Append(FmtFloat(AFrame.TotalEnergyJ));
    LSb.Append(',"fret_max_n":'); LSb.Append(FmtFloat(AFrame.FretContactForceMax));
    LSb.Append(',"bridge_vu":'); LSb.Append(FmtFloat(AFrame.BridgeVelocityU));
    LSb.Append(',"bridge_vv":'); LSb.Append(FmtFloat(AFrame.BridgeVelocityV));
    LSb.Append(',"pickup_v":'); LSb.Append(FmtFloat(AFrame.PickupVoltage));
    LSb.Append(',"rail_frac":'); LSb.Append(FmtFloat(AFrame.AmpRailVoltageFrac));
    LSb.Append(',"cone_x":'); LSb.Append(FmtFloat(AFrame.SpeakerExcursionM));
    LSb.Append(',"u":[');
    LLen := Length(AFrame.StringDisplacementU);
    for I := 0 to LLen - 1 do
    begin
      if I > 0 then LSb.Append(',');
      LSb.Append(FmtFloat(AFrame.StringDisplacementU[I]));
    end;
    LSb.Append(']}');
    WriteRawLine(LSb.ToString);
  finally
    LSb.Free;
  end;
  {$ENDIF}
  Inc(FFrameCount);
end;

end.
