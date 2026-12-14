(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.wfc.instrumental.blend;

{$mode delphi}{$H+}

interface

uses pythian.music.blend, pythian.progress, pythian.wfc.semantic.style;

{ transport-free binding of the shared musical choice contract to the
  primary semantic factory. No new learner, codec or vocabulary alignment path.
  Repeated source evidence keeps the primary maximum policy, not double counts. }
function BlendInstrumentalStyles(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan; const ALabel: String;
  const AProgress: TWorkProgressCallback = nil;
  const AAllowExplicitOverlap: Boolean = False): TSemanticStyle;

implementation

uses pythian.audio, pythian.wfc.instrumental.stream;

function BlendInstrumentalStyles(const ALeft, ARight: TSemanticStyle;
  const APlan: TMusicBlendPlan; const ALabel: String;
  const AProgress: TWorkProgressCallback;
  const AAllowExplicitOverlap: Boolean): TSemanticStyle;
var
  LRecipe: TSemanticBlendRecipe;
  I: Integer;
begin
  if (ALeft = nil) or (ARight = nil) then
  begin
    raise EAudio.Create('Choose two saved instrumental styles to blend');
  end;
  { The primary constructor checks the actual inventory/role layout. Validate
    choices here without cloning every model/evidence row a second time. }
  ValidateMusicBlendPlan(APlan, Length(APlan.Providers), Length(APlan.Parts));
  LRecipe := Default(TSemanticBlendRecipe);
  if AAllowExplicitOverlap then
    LRecipe.RepeatPolicy := srpAddExplicit
  else
    LRecipe.RepeatPolicy := srpMaximum;
  SetLength(LRecipe.Providers, Length(APlan.Providers));
  for I := 0 to High(APlan.Providers) do
  begin
    LRecipe.Providers[I] := APlan.Providers[I];
  end;
  LRecipe.Instrumental.Enabled := True;
  LRecipe.Instrumental.LabelText := ALabel;
  LRecipe.Instrumental.BaseParent := APlan.BaseParent;
  LRecipe.Instrumental.TempoMode := APlan.TempoMode;
  LRecipe.Instrumental.MasterParent := APlan.MasterParent;
  LRecipe.Instrumental.FormParent := APlan.FormParent;
  LRecipe.Instrumental.UnionPitchRanges := APlan.UnionPitchRanges;
  LRecipe.Instrumental.OverrideContextBinding := APlan.Context <> mbcKeepBase;
  if APlan.Context = mbcAllRoles then
  begin
    LRecipe.Instrumental.ContextBinding := icbAllRoles;
  end
  else
  begin
    LRecipe.Instrumental.ContextBinding := icbDrivenRole;
  end;
  SetLength(LRecipe.Instrumental.Parts, Length(APlan.Parts));
  for I := 0 to High(APlan.Parts) do
  begin
    LRecipe.Instrumental.Parts[I] := APlan.Parts[I];
  end;
  Result := TSemanticStyle.CreateBlend(ALeft, ARight, LRecipe, nil, nil, AProgress);
end;

end.
