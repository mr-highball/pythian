(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.instrumental.config;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.music.controls, pythian.instrument, pythian.music.sound,
  pythian.oscillator, pythian.percussion, pythian.instrument.recipe;

const
  StudioInstrumentalOrigin =
    'Authored symbolic starter v1; operator tempo/key/sounds; WFC pitched and drum decisions; no WAV learning';
  StudioInstrumentalRate = 48000;
  StudioLegacyInstrumentalRate = 24000;
  StudioPlaylistOrigin =
    'Experimental recording-derived musical providers; primary synthesized instruments; no original-audio reconstruction';

function IsSupportedStudioInstrumentalRate(const ASampleRate: Integer): Boolean;
function ScaleStudioFrames(const AFrames: Int64;
  const AFromRate, AToRate: Integer): Int64;
function StudioInstrumentShape(const AName: String): TWaveShape;
function StudioPlaylistInstrumentZones: TInstrumentZones;
function StudioPhysicalDrumsMode(const ASettings: TJSONObject): String;
function CreateStudioRecipeInstrument(const ATemplate: TInstrumentZones;
  const AName: String; const ASound: TMusicalSound; const AApplySound: Boolean;
  const ASampleRate: Integer; const ASettings: TJSONObject = nil;
  const APart: Integer = -1; const AExpressionVersion: Integer = 1): TRecipeInstrument;
function DecodeStudioPercussionSettings(const ARow: TJSONObject;
  const ASampleRate: Integer): TPercussionSettings;

implementation

uses SysUtils, Math, pythian.audio, pythian.synth, pythian.svf,
  pythian.instrument.catalog, pythian.tools.studio.sounds;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then raise EAudio.Create(AMessage);
end;

function StudioPhysicalDrumsMode(const ASettings: TJSONObject): String;
var
  LMode: TJSONData;
begin
  LMode := ASettings.Find('physical_drums');
  if LMode = nil then Exit('auto');
  if LMode.JSONType = jtBoolean then
  begin
    if LMode.AsBoolean then Exit('on');
    Exit('off');
  end;
  Result := LowerCase(Trim(LMode.AsString));
  Need((Result = 'auto') or (Result = 'on') or (Result = 'off'),
    'Expected auto, on, off or boolean for physical_drums');
end;

function Number(const AConfig: TJSONObject; const AName: String;
  const AMinimum, AMaximum: Integer): Integer;
var LValue: TJSONData;
begin
  LValue := AConfig.Find(AName);
  Need((LValue <> nil) and (LValue.JSONType = jtNumber),
    'Instrumental setting requires a whole number: ' + AName);
  Need((LValue.AsFloat = LValue.AsInt64) and (LValue.AsInt64 >= AMinimum) and
    (LValue.AsInt64 <= AMaximum), 'Instrumental setting is out of range: ' + AName);
  Result := LValue.AsInteger;
end;

function IsSupportedStudioInstrumentalRate(const ASampleRate: Integer): Boolean;
begin
  Result := (ASampleRate = StudioInstrumentalRate) or
    (ASampleRate = StudioLegacyInstrumentalRate);
end;

function ScaleStudioFrames(const AFrames: Int64;
  const AFromRate, AToRate: Integer): Int64;
begin
  if (AFrames <= 0) or (AFromRate <= 0) or (AToRate <= 0) or (AFromRate = AToRate) then
    Exit(AFrames);
  Result := Round(ToFloat64(AFrames) * ToFloat64(AToRate) / ToFloat64(AFromRate));
end;

function StudioInstrumentShape(const AName: String): TWaveShape;
begin
  if AName = 'sine' then Exit(wsSine);
  if AName = 'triangle' then Exit(wsTriangle);
  if AName = 'saw' then Exit(wsSaw);
  if AName = 'square' then Exit(wsSquare);
  raise EAudio.Create('Choose an available instrument sound');
end;

function StudioPlaylistInstrumentZones: TInstrumentZones;
var LZones: TInstrumentZones;
begin
  SetLength(LZones, 1);
  LZones[0].MinimumKey := 0;
  LZones[0].MaximumKey := 127;
  LZones[0].MinimumVelocity := 1;
  LZones[0].MaximumVelocity := 127;
  LZones[0].Voice := DefaultSynthVoice;
  LZones[0].Voice.OscillatorQuality := oqPolynomial;
  LZones[0].Voice.FilterModel := vfmSvf;
  LZones[0].Voice.SvfKind := svfLowPass;
  LZones[0].Voice.CutoffHz := 2200;
  LZones[0].Voice.BiquadQ := 0.85;
  LZones[0].Voice.Gain := 0.16;
  Result := LZones;
end;

function TryFindBuiltInPatch(const AName: String; out ARecipe: TInstrumentRecipe;
  const AExpressionVersion: Integer = DefaultInstrumentExpressionVersion): Boolean;
var
  LCatalog: TInstrumentRecipes;
  I: Integer;
begin
  LCatalog := BuiltInInstrumentRecipesForVersion(AExpressionVersion);
  for I := 0 to High(LCatalog) do
    if LCatalog[I].Id = AName then
    begin
      ARecipe := CopyInstrumentRecipe(LCatalog[I]);
      Exit(True);
    end;
  Result := False;
end;

function CreateStudioRecipeInstrument(const ATemplate: TInstrumentZones;
  const AName: String; const ASound: TMusicalSound; const AApplySound: Boolean;
  const ASampleRate: Integer; const ASettings: TJSONObject;
  const APart: Integer; const AExpressionVersion: Integer): TRecipeInstrument;
var
  LRecipe: TInstrumentRecipe;
  I: Integer;
begin
  if (ASettings <> nil) and (ASettings.Find('sound_design') <> nil) then
  begin
    Need((APart >= 0) and (APart < 3), 'Choose a pitched part for its sound recipe');
    LRecipe := DecodeStudioInstrumentRecipe(ASettings.Objects['sound_design'].Arrays['instruments'][APart]);
  end
  else if TryFindBuiltInPatch(AName, LRecipe, AExpressionVersion) then
  begin
    for I := 0 to High(LRecipe.Zones) do
    begin
      LRecipe.Zones[I].MinimumKey := 0;
      LRecipe.Zones[I].MaximumKey := 127;
      { Preserve the built-in recipe's filter topology (SVF/Ladder) and ADSR
        sustain so fade-in dynamics never crush pad sustain to single-digit %.
        Gently tilt cutoff toward source brightness when the patch has no
        cutoff automation controls. }
      if AApplySound and (Length(LRecipe.Zones[I].Controls) = 0) and
        (ASound.CutoffHz >= 100) and (ASound.CutoffHz < ASampleRate * 0.45) then
      begin
        LRecipe.Zones[I].Voice.CutoffHz :=
          Max(LRecipe.Zones[I].Voice.CutoffHz * 0.65,
            Min(Min(LRecipe.Zones[I].Voice.CutoffHz * 1.60, ASampleRate * 0.45),
              LRecipe.Zones[I].Voice.CutoffHz * 0.70 + ASound.CutoffHz * 0.30));
      end;
    end;
  end
  else
  begin
    LRecipe := Default(TInstrumentRecipe);
    LRecipe.Id := 'studio-oscillator-' + AName;
    LRecipe.Caption := AName;
    LRecipe.Origin := 'Studio oscillator; explicit voice controls';
    SetLength(LRecipe.Zones, Length(ATemplate));
    for I := 0 to High(ATemplate) do
    begin
      LRecipe.Zones[I] := DefaultInstrumentZoneRecipe;
      LRecipe.Zones[I].MinimumKey := ATemplate[I].MinimumKey;
      LRecipe.Zones[I].MaximumKey := ATemplate[I].MaximumKey;
      LRecipe.Zones[I].MinimumVelocity := ATemplate[I].MinimumVelocity;
      LRecipe.Zones[I].MaximumVelocity := ATemplate[I].MaximumVelocity;
      LRecipe.Zones[I].Voice := ATemplate[I].Voice;
      LRecipe.Zones[I].Voice.Shape := StudioInstrumentShape(AName);
      if AApplySound then
      begin
        LRecipe.Zones[I].Voice := ApplyMusicalSound(LRecipe.Zones[I].Voice, ASound, ASampleRate);
        LRecipe.Origin := 'Studio oscillator; Experimental recording-derived cutoff/sustain';
      end;
    end;
  end;
  Result := TRecipeInstrument.Create(LRecipe, ASampleRate);
end;

function DecodeStudioPercussionSettings(const ARow: TJSONObject;
  const ASampleRate: Integer): TPercussionSettings;
const
  CFields: array[0..5] of String =
    ('gain', 'pan', 'gate_seconds', 'release_seconds', 'tone_hz', 'cutoff_hz');
var LName: String;
begin
  Result := DefaultPercussionSettings(TPercussionKind(Number(ARow, 'kind', 0, 2)), ASampleRate);
  for LName in CFields do
    Need((ARow.Find(LName) <> nil) and (ARow.Find(LName).JSONType = jtNumber),
      'Saved drum recipe has a missing numeric setting');
  Result.Gain := ARow.Floats['gain'];
  Result.Pan := ARow.Floats['pan'];
  Result.GateSeconds := ARow.Floats['gate_seconds'];
  Result.ReleaseSeconds := ARow.Floats['release_seconds'];
  Result.ToneHz := ARow.Floats['tone_hz'];
  Result.CutoffHz := ARow.Floats['cutoff_hz'];
  if ARow.Find('character') <> nil then
    Result.Character := TPercussionCharacter(Number(ARow, 'character', 0, Ord(High(TPercussionCharacter))));
end;

end.
