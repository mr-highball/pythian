(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.adaptive;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.effects.rack, pythian.instrument.fingerprint;

procedure PrependAdaptiveFx(var AList: TCatalogEffectRecipes;
  const AXfer: TAdaptiveTimbreTransfer; const ASampleRate: Integer;
  const AForceInstall: Boolean = False);
function BuildAdaptJson(const ARoleName, AInstId, ABand: String;
  const AXfer: TAdaptiveTimbreTransfer; const AIsConditional: Boolean): TJSONObject;
procedure PrependReplayAdaptiveFx(var AList: TCatalogEffectRecipes;
  const APartObj: TJSONObject; const AAlignmentPct, ABasePct, ASampleRate: Integer);

implementation

uses pythian.audio, Math, pythian.effects, pythian.effects.catalog;

procedure PrependAdaptiveFx(var AList: TCatalogEffectRecipes;
  const AXfer: TAdaptiveTimbreTransfer; const ASampleRate: Integer;
  const AForceInstall: Boolean);
var
  LMaxHz: Double;
  LAt, LParIdx, LShIdx: Integer;
  LRec: TCatalogEffectRecipe;
  LDef: TEffectDefinition;
begin
  if (not AForceInstall) and ((not AXfer.Valid) or (AXfer.Alignment01 <= 0.001)) then Exit;
  LMaxHz := ASampleRate * 0.42;
  LRec := DefaultEffectRecipe(ceAdaptiveTimbre);
  LDef := EffectDefinition(ceAdaptiveTimbre);
  if AXfer.Valid and (AXfer.Alignment01 > 0.001) then
    for LParIdx := 0 to High(LDef.Parameters) do
    begin
      if LDef.Parameters[LParIdx].Key = 'alignment' then LRec.Settings.Values[LParIdx] := AXfer.Alignment01
      else if LDef.Parameters[LParIdx].Key = 'low_tilt_db' then LRec.Settings.Values[LParIdx] := AXfer.LowTiltDb
      else if LDef.Parameters[LParIdx].Key = 'formant1_hz' then LRec.Settings.Values[LParIdx] := Min(LMaxHz, AXfer.FormantF1Hz)
      else if LDef.Parameters[LParIdx].Key = 'formant1_db' then LRec.Settings.Values[LParIdx] := AXfer.FormantF1Db
      else if LDef.Parameters[LParIdx].Key = 'formant2_hz' then LRec.Settings.Values[LParIdx] := Min(LMaxHz, AXfer.FormantF2Hz)
      else if LDef.Parameters[LParIdx].Key = 'formant2_db' then LRec.Settings.Values[LParIdx] := AXfer.FormantF2Db
      else if LDef.Parameters[LParIdx].Key = 'high_roll_hz' then LRec.Settings.Values[LParIdx] := Min(LMaxHz, AXfer.HighRollHz)
      else if LDef.Parameters[LParIdx].Key = 'odd_drive' then LRec.Settings.Values[LParIdx] := AXfer.OddDrive
      else if LDef.Parameters[LParIdx].Key = 'even_drive' then LRec.Settings.Values[LParIdx] := AXfer.EvenDrive
      else if LDef.Parameters[LParIdx].Key = 'noise_fuzz' then LRec.Settings.Values[LParIdx] := AXfer.NoiseFuzz
      else if LDef.Parameters[LParIdx].Key = 'noise_hz' then LRec.Settings.Values[LParIdx] := Min(LMaxHz, AXfer.NoiseToneHz)
      else if LDef.Parameters[LParIdx].Key = 'transient_punch' then LRec.Settings.Values[LParIdx] := AXfer.TransientPunch
      else if LDef.Parameters[LParIdx].Key = 'mod_quirk' then LRec.Settings.Values[LParIdx] := AXfer.ModQuirk;
    end;
  { Adapt the instrument before applying its other effects. }
  LAt := Length(AList);
  if LAt >= MaximumEffects then
    Exit;
  SetLength(AList, LAt + 1);
  for LShIdx := LAt downto 1 do
    AList[LShIdx] := AList[LShIdx - 1];
  AList[0] := LRec;
end;

function BuildAdaptJson(const ARoleName, AInstId, ABand: String;
  const AXfer: TAdaptiveTimbreTransfer; const AIsConditional: Boolean): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('role', ARoleName);
  Result.Add('instrument_id', AInstId);
  Result.Add('source_band', ABand);
  if AIsConditional then Result.Add('mode', 'class_conditional')
  else Result.Add('mode', 'band_fallback');
  Result.Add('vector_distance', Round(AXfer.VectorDistance * 1000) / 1000);
  { These are replay coefficients, not display-only diagnostics. Preserve the
    exact Double values used by the first render so an unchanged stem can be
    rebuilt sample-for-sample. Older rounded receipts remain readable. }
  Result.Add('low_tilt_db', AXfer.LowTiltDb);
  Result.Add('formant1_hz', AXfer.FormantF1Hz);
  Result.Add('formant1_db', AXfer.FormantF1Db);
  Result.Add('formant2_hz', AXfer.FormantF2Hz);
  Result.Add('formant2_db', AXfer.FormantF2Db);
  Result.Add('high_roll_hz', AXfer.HighRollHz);
  Result.Add('odd_drive', AXfer.OddDrive);
  Result.Add('even_drive', AXfer.EvenDrive);
  Result.Add('noise_fuzz', AXfer.NoiseFuzz);
  Result.Add('noise_hz', AXfer.NoiseToneHz);
  Result.Add('transient_punch', AXfer.TransientPunch);
  Result.Add('mod_quirk', AXfer.ModQuirk);
end;

procedure PrependReplayAdaptiveFx(var AList: TCatalogEffectRecipes;
  const APartObj: TJSONObject; const AAlignmentPct, ABasePct, ASampleRate: Integer);
var
  LXfer: TAdaptiveTimbreTransfer;
  LScale: Double;
begin
  if (APartObj = nil) or (AAlignmentPct <= 0) then Exit;
  { Only rescale a saved transfer when the control actually changed.
    Reconstructing a percentage from a fraction can spoil exact replay. }
  LScale := 1.0;
  if (ABasePct > 0) and (AAlignmentPct <> ABasePct) then
    LScale := Min(1.8, ToFloat64(AAlignmentPct) / ABasePct);
  LXfer := DefaultAdaptiveTimbreTransfer;
  LXfer.Valid := True;
  LXfer.Alignment01 := Min(100, AAlignmentPct) / 100.0;
  LXfer.LowTiltDb := EnsureRange(APartObj.Get('low_tilt_db', 0.0) * LScale, -6.0, 6.0);
  LXfer.FormantF1Hz := Max(80.0, APartObj.Get('formant1_hz', 400.0));
  LXfer.FormantF1Db := EnsureRange(APartObj.Get('formant1_db', 0.0) * LScale, -6.0, 6.0);
  LXfer.FormantF2Hz := Max(250.0, APartObj.Get('formant2_hz', 1500.0));
  LXfer.FormantF2Db := EnsureRange(APartObj.Get('formant2_db', 0.0) * LScale, -6.0, 6.0);
  LXfer.HighRollHz := Max(800.0, APartObj.Get('high_roll_hz', 8000.0));
  LXfer.OddDrive := EnsureRange(APartObj.Get('odd_drive', 0.0) * LScale, 0.0, 1.0);
  LXfer.EvenDrive := EnsureRange(APartObj.Get('even_drive', 0.0) * LScale, 0.0, 1.0);
  LXfer.NoiseFuzz := EnsureRange(APartObj.Get('noise_fuzz', 0.0) * LScale, 0.0, 1.0);
  LXfer.NoiseToneHz := Max(500.0, APartObj.Get('noise_hz', 2200.0));
  LXfer.TransientPunch := EnsureRange(APartObj.Get('transient_punch', 0.0) * LScale, -1.0, 1.0);
  LXfer.ModQuirk := EnsureRange(APartObj.Get('mod_quirk', 0.0) * LScale, 0.0, 1.0);
  PrependAdaptiveFx(AList, LXfer, ASampleRate);
end;

end.
