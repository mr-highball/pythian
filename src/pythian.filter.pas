(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.filter;

{$mode delphi}
{$H+}

interface

type
  TFilterKind = (fkLowPass, fkHighPass);

  TOnePoleFilter = class
  strict private
    FCoefficient: Double;
    FState: Double;
    FKind: TFilterKind;
    FSampleRate: Integer;
  public
    constructor Create(const ASampleRate: Integer; const ACutoffHz: Double;
      const AKind: TFilterKind = fkLowPass);
    procedure Reset;
    { Updates the coefficient while retaining history; rejected input preserves both. }
    procedure SetCutoff(const ACutoffHz: Double);
    function Process(const AInput: Double): Double;
  end;

implementation

uses
  Math,
  pythian.audio;

constructor TOnePoleFilter.Create(const ASampleRate: Integer;
  const ACutoffHz: Double; const AKind: TFilterKind);
begin
  inherited Create;
  ValidateAudioFormat(ASampleRate, 1);
  FSampleRate := ASampleRate;
  if not (AKind in [fkLowPass, fkHighPass]) then
  begin
    raise EAudio.Create('Unknown filter kind');
  end;
  FKind := AKind;
  SetCutoff(ACutoffHz);
end;

procedure TOnePoleFilter.SetCutoff(const ACutoffHz: Double);
begin
  RequireFinite(ACutoffHz, 'Cutoff');
  if (ACutoffHz <= 0) or (ACutoffHz >= FSampleRate * 0.5) then
  begin
    raise EAudio.Create('Cutoff must be positive and below Nyquist');
  end;
  FCoefficient := 1 - Exp(-2 * Pi * ACutoffHz / FSampleRate);
end;

procedure TOnePoleFilter.Reset;
begin
  FState := 0;
end;

function TOnePoleFilter.Process(const AInput: Double): Double;
begin
  RequireFinite(AInput, 'Filter input');
  FState := FCoefficient * AInput + (1 - FCoefficient) * FState;
  Result := FState;
  if FKind = fkHighPass then
  begin
    Result := AInput - FState;
  end;
end;

end.
