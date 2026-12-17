(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.schema;

{$mode delphi}
{$H+}

interface

const
  StudioJobWriteFormat = 'pythian.studio.job.write.v1';

{ admission and retry projection share the write schema. A public
  retained request also contains resolved worker inputs; these are not writes. }
function StudioInstrumentalWriteFields(const AKind: String): String;

implementation

function StudioInstrumentalWriteFields(const AKind: String): String;
const
  CIdentity = '|format|job_id|kind|project_id|project_revision|project_snapshot_sha256|';
begin
  Result := '';
  if AKind = 'instrumental_generate' then
  begin
    Result := CIdentity + 'seeds|instrumental|duration_ms|parent_job_id|retry_of|auto_save_style_name|base_style_id|base_style_weight|base_style_enrichment|base_style_sound|';
  end
  else if AKind = 'instrumental_style' then
  begin
    Result := CIdentity + 'style_id|style_blend|duration_ms|seeds|multi_graph|retry_of|auto_save_style_name|';
  end
  else if (AKind = 'instrumental_reperform') or (AKind = 'instrumental_regenerate') then
  begin
    Result := CIdentity + 'parent_job_id|parent_plan_sha256|instruments|note_edit|revert_edit|inpaint_meta|' +
      'retry_of|sound_design|percussion_kit|orchestration_mode|aux_percussion|' +
      'physical_strings|physical_quality|physical_drums|drum_rig|adaptive_timbre_enabled|adaptive_timbre_pct|' +
      'harmonic_clash_guard|enabled_parts|levels|variant_label|tone_rigs|';
    if AKind = 'instrumental_reperform' then Result := Result + 'note_length_pct|expression_version|';
  end;
end;

end.
