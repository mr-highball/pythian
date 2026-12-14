(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.music.blend;

{$mode delphi}{$H+}

interface

const
  MaximumMusicBlendWeight = 64;

type
  { musical contributions and selected rules/sounds are separate.
    Parents are explicit indices 0 and 1; zero weight excludes observations,
    never implicitly replaces a rule or instrument. This contract owns no model. }
  TMusicBlendProvider = record
    LeftWeight: Integer;
    RightWeight: Integer;
    ControlParent: Integer;
  end;
  TMusicBlendPart = record
    InstrumentParent: Integer;
    EffectsParent: Integer;
    ExpressionParent: Integer;
  end;
  TMusicBlendContext = (mbcKeepBase, mbcDrivenRole, mbcAllRoles);
  TMusicBlendTempo = (mbtBase, mbtWeighted, mbtLeft, mbtRight);
  TMusicBlendPlan = record
    Providers: array of TMusicBlendProvider;
    Parts: array of TMusicBlendPart;
    BaseParent: Integer;
    TempoMode: TMusicBlendTempo;
    MasterParent: Integer;
    FormParent: Integer;
    UnionPitchRanges: Boolean;
    Context: TMusicBlendContext;
  end;

function DefaultMusicBlendPlan(const AProviders, AParts: Integer): TMusicBlendPlan;
procedure ValidateMusicBlendPlan(const APlan: TMusicBlendPlan;
  const AProviders, AParts: Integer);
function CopyMusicBlendPlan(const APlan: TMusicBlendPlan): TMusicBlendPlan;
{ Exact ratios when representable. Otherwise use the nearest bounded
  fraction, preferring the smallest whole-number pair on ties. }
procedure MusicBlendWeights(const ARightPercent: Integer; out ALeft, ARight: Integer);
function MusicBlendPeriod(const ALeftUs, ARightUs, ALeftWeight, ARightWeight: Integer): Integer;
function MusicBlendTempo(const AMode: TMusicBlendTempo; const ABaseParent: Integer;
  const AProviders: array of TMusicBlendProvider; const ALeftUs, ARightUs: Integer): Integer;
{ Both tails use the same sample clock. Timing/base, master, instruments and
  part effects retain their selected parent's tail. Music weights, expression
  and form do not select sound tails. No model or instrument needs opening. }
function MusicBlendSoundTailFrames(const ABaseParent, AMasterParent: Integer;
  const AParts: array of TMusicBlendPart;
  const ALeftFrames, ARightFrames: Int64): Int64;

implementation

uses SysUtils, pythian.audio, pythian.time;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

procedure Parent(const AValue: Integer; const AName: String);
begin
  Need((AValue = 0) or (AValue = 1), 'Choose style A or B for ' + AName);
end;

procedure MusicBlendWeights(const ARightPercent: Integer; out ALeft, ARight: Integer);
var
  Total, Right, Delta, Best, Denominator: Integer;
begin
  Need((ARightPercent >= 0) and (ARightPercent <= 100), 'Choose a blend percentage from 0 to 100');
  Best := 101;
  Denominator := 1;
  for Total := 1 to 2 * MaximumMusicBlendWeight do
  begin
    Right := (ARightPercent * Total + 50) div 100;
    if (Right > MaximumMusicBlendWeight) or (Total - Right > MaximumMusicBlendWeight) then Continue;
    Delta := Abs(Right * 100 - Total * ARightPercent);
    if Delta * Denominator >= Best * Total then Continue;
    Best := Delta;
    Denominator := Total;
    ALeft := Total - Right;
    ARight := Right;
    if Delta = 0 then Exit;
  end;
end;

function MusicBlendPeriod(const ALeftUs, ARightUs, ALeftWeight, ARightWeight: Integer): Integer;
var
  Total: Integer;
begin
  Need((ALeftUs > 0) and (ARightUs > 0), 'Both styles need a positive quarter-note duration');
  Need((ALeftWeight >= 0) and (ALeftWeight <= 256 * MaximumMusicBlendWeight) and
    (ARightWeight >= 0) and (ARightWeight <= 256 * MaximumMusicBlendWeight),
    'Invalid tempo weights');
  Total := ALeftWeight + ARightWeight;
  Need(Total > 0, 'Choose at least one tempo source');
  Result := (Int64(ALeftUs) * ALeftWeight + Int64(ARightUs) * ARightWeight + Total div 2) div Total;
end;

function MusicBlendTempo(const AMode: TMusicBlendTempo; const ABaseParent: Integer;
  const AProviders: array of TMusicBlendProvider; const ALeftUs, ARightUs: Integer): Integer;
var
  I, Left, Right: Integer;
begin
  Parent(ABaseParent, 'base settings');
  case AMode of
    mbtBase: if ABaseParent = 0 then Exit(ALeftUs) else Exit(ARightUs);
    mbtLeft: Exit(ALeftUs);
    mbtRight: Exit(ARightUs);
    mbtWeighted: ;
  else
    raise EAudio.Create('Unknown blend tempo choice');
  end;
  { Use the same total provider weights as the saved style graph. The
    source clocks in the observation ledger remain in recording time. }
  Left := 0;
  Right := 0;
  for I := 0 to High(AProviders) do
  begin
    Inc(Left, AProviders[I].LeftWeight);
    Inc(Right, AProviders[I].RightWeight);
  end;
  Result := MusicBlendPeriod(ALeftUs, ARightUs, Left, Right);
end;

procedure ValidateMusicBlendPlan(const APlan: TMusicBlendPlan;
  const AProviders, AParts: Integer);
var
  I: Integer;
begin
  Need((AProviders > 0) and (AParts > 0) and
    (Length(APlan.Providers) = AProviders) and (Length(APlan.Parts) = AParts),
    'Blend choices must match every musical provider and part');
  Parent(APlan.BaseParent, 'base settings');
  Need(APlan.TempoMode in [mbtBase, mbtWeighted, mbtLeft, mbtRight], 'Unknown tempo choice');
  Parent(APlan.MasterParent, 'master effects');
  Parent(APlan.FormParent, 'song sections');
  Need(APlan.Context in [mbcKeepBase, mbcDrivenRole, mbcAllRoles],
    'Choose how the shared musical context connects to parts');
  for I := 0 to High(APlan.Providers) do
  begin
    Need((APlan.Providers[I].LeftWeight >= 0) and
      (APlan.Providers[I].LeftWeight <= MaximumMusicBlendWeight) and
      (APlan.Providers[I].RightWeight >= 0) and
      (APlan.Providers[I].RightWeight <= MaximumMusicBlendWeight),
      'Musical weights must be whole numbers from 0 to 64');
    Need((APlan.Providers[I].LeftWeight > 0) or (APlan.Providers[I].RightWeight > 0),
      'Give style A or B a positive weight for musical provider ' + IntToStr(I + 1));
    Parent(APlan.Providers[I].ControlParent, 'musical rules');
  end;
  for I := 0 to High(APlan.Parts) do
  begin
    Parent(APlan.Parts[I].InstrumentParent, 'instrument');
    Parent(APlan.Parts[I].EffectsParent, 'part effects');
    Parent(APlan.Parts[I].ExpressionParent, 'expression');
  end;
end;

function DefaultMusicBlendPlan(const AProviders, AParts: Integer): TMusicBlendPlan;
var
  I: Integer;
begin
  Need((AProviders > 0) and (AProviders <= 256) and
    (AParts > 0) and (AParts <= 256), 'A blend needs bounded provider and part counts');
  Result := Default(TMusicBlendPlan);
  SetLength(Result.Providers, AProviders);
  SetLength(Result.Parts, AParts);
  for I := 0 to AProviders - 1 do
  begin
    Result.Providers[I].LeftWeight := 1;
    Result.Providers[I].RightWeight := 1;
  end;
end;

function CopyMusicBlendPlan(const APlan: TMusicBlendPlan): TMusicBlendPlan;
var
  I: Integer;
begin
  ValidateMusicBlendPlan(APlan, Length(APlan.Providers), Length(APlan.Parts));
  Result := APlan;
  Result.Providers := nil;
  Result.Parts := nil;
  SetLength(Result.Providers, Length(APlan.Providers));
  SetLength(Result.Parts, Length(APlan.Parts));
  for I := 0 to High(APlan.Providers) do
  begin
    Result.Providers[I] := APlan.Providers[I];
  end;
  for I := 0 to High(APlan.Parts) do
  begin
    Result.Parts[I] := APlan.Parts[I];
  end;
end;

function MusicBlendSoundTailFrames(const ABaseParent, AMasterParent: Integer;
  const AParts: array of TMusicBlendPart;
  const ALeftFrames, ARightFrames: Int64): Int64;
var
  LTails: array[0..1] of Int64;
  I: Integer;
  procedure Include(const AParent: Integer);
  begin
    Parent(AParent, 'sound tail');
    if LTails[AParent] > Result then
    begin
      Result := LTails[AParent];
    end;
  end;
begin
  RequireExactTimingCounter(ALeftFrames, 'Style A sound tail');
  RequireExactTimingCounter(ARightFrames, 'Style B sound tail');
  Need((ALeftFrames >= 0) and (ARightFrames >= 0), 'Sound tails cannot be negative');
  Need((Length(AParts) > 0) and (Length(AParts) <= 256), 'Choose bounded blend parts');
  LTails[0] := ALeftFrames;
  LTails[1] := ARightFrames;
  Result := 0;
  Include(ABaseParent);
  Include(AMasterParent);
  for I := 0 to High(AParts) do
  begin
    Include(AParts[I].InstrumentParent);
    Include(AParts[I].EffectsParent);
  end;
end;

end.
