(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianMilestone5ChildStyleTests;

{$mode delphi}
{$H+}

{ Milestone 5 (NS-5_child-style_01) regression suite:
  - B1: Separate identity vs enrichment sweep (0/50/100 x 0/50/100) across all 7
        musical dimensions, provenance summary, and JSON codec round-trip.
  - B2: Soft preference tension vs hard contradictory lock rejection, immutable
        save/reopen of child style, ancestry inspection, and Gen-2 reblend with
        an ancestor proving duplicate_source_count = 0.
  - B3: Full Studio end-to-end Parent A, Parent B, Child Gen-1, Grandchild Gen-2
        with same instrumentation, proving deterministic replay and distinct
        emerging child/grandchild outputs. }

uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  pythian.audio,
  pythian.wave.stream,
  pythian.music.blend,
  pythian.music.decisions,
  pythian.music.directions,
  pythian.music.relationships,
  pythian.music.behaviors,
  wfc_sequence,
  wfc_sequence_text,
  pythian.wfc.layers,
  pythian.wfc.instrumental.policy,
  pythian.wfc.instrumental.stream,
  pythian.wfc.style.learner,
  pythian.wfc.semantic.style,
  pythian.wfc.instrumental.blend,
  pythian.wfc.production,
  pythian.wfc.phrase,
  pythian.wfc.behavior.negotiate,
  pythian.wfc.relationship.bridge,
  pythian.tools.studio.style.json,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.styles,
  pythian.tools.studio.blend,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker,
  pythian.tools.studio.wfc.edit;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

procedure WriteSyntheticStyleWav(const APath: String; const ABpm: Integer;
  const ABaseFreq, ALeadFreq: Double; const ADurationSec: Integer);
const
  CSr = 48000;
var
  LStream: TFileStream;
  LHdr: TBytes;
  LTotalFrames, F: Int64;
  LPcm: array of SmallInt;
  LT, LBeat, LStepPhase, LEnv, LKick, LSnare, LVal, LLeadEnv: Double;
  LStep: Integer;
  LSmp: SmallInt;
begin
  ForceDirectories(ExtractFileDir(APath));
  LTotalFrames := Int64(CSr) * ADurationSec;
  SetLength(LPcm, Integer(LTotalFrames * 2));
  for F := 0 to LTotalFrames - 1 do
  begin
    LT := (1.0 * F) / CSr;
    LBeat := LT * (ABpm / 60.0);
    LStep := Trunc(LBeat * 2.0) mod 16;
    LStepPhase := Frac(LBeat * 2.0);
    LEnv := Exp(-LStepPhase * 4.5);
    LKick := 0.0;
    if (LStep = 0) or (LStep = 4) or (LStep = 8) or (LStep = 12) then
      LKick := 0.35 * Exp(-LStepPhase * 14.0) * Sin(2.0 * Pi * (55.0 + 70.0 * Exp(-LStepPhase * 18.0)) * LT);
    LSnare := 0.0;
    if (LStep = 4) or (LStep = 12) then
      LSnare := 0.16 * Exp(-LStepPhase * 18.0) * Sin(2.0 * Pi * 195.0 * LT);
    LLeadEnv := 0.0;
    if (LStep in [0, 2, 5, 7, 10, 14]) then
      LLeadEnv := 0.24 * Exp(-LStepPhase * 5.0);
    LVal := LKick + LSnare +
      0.22 * LEnv * Sin(2.0 * Pi * (ABaseFreq * (1.0 + 0.06 * (LStep mod 4))) * LT) +
      0.14 * Sin(2.0 * Pi * (ABaseFreq * 2.0) * LT) +
      LLeadEnv * Sin(2.0 * Pi * (ALeadFreq * (1.0 + 0.08 * ((LStep * 3) mod 5))) * LT);
    LSmp := SmallInt(Round(Max(-0.92, Min(0.92, LVal)) * 30000.0));
    LPcm[Integer(F) * 2] := LSmp;
    LPcm[Integer(F) * 2 + 1] := LSmp;
  end;
  LHdr := WavePcm16Header(CSr, 2, LTotalFrames);
  LStream := TFileStream.Create(APath, fmCreate);
  try
    LStream.WriteBuffer(LHdr[0], Length(LHdr));
    LStream.WriteBuffer(LPcm[0], Length(LPcm) * SizeOf(SmallInt));
  finally
    LStream.Free;
  end;
end;

procedure TestB1IdentityVsEnrichmentSweep;
const
  CGrid: array[0..2] of Integer = (0, 50, 100);
var
  I, J, LL, LR: Integer;
  LRole: TMusicBlendContributionRole;
  LDims: TMusicBlendDimensions;
  LPlan, LDecoded: TMusicBlendPlan;
  LProv: TMusicBlendDimensionProvenances;
  LJson: TJSONObject;
begin
  WriteLn('=== Test 1 (B1): 3x3 Identity x Enrichment Sweep & Dimensional Codec ===');
  for I := 0 to 2 do
    for J := 0 to 2 do
    begin
      MusicBlendIdentityEnrichmentWeights(CGrid[I], CGrid[J], LL, LR, LRole);
      Check((LL >= 0) and (LL <= MaximumMusicBlendWeight) and
            (LR >= 0) and (LR <= MaximumMusicBlendWeight) and
            ((LL > 0) or (LR > 0)),
        Format('B1 sweep (%d,%d) weights bounded and positive (%d,%d)', [CGrid[I], CGrid[J], LL, LR]));
      if (CGrid[I] = 0) and (CGrid[J] = 0) then
      begin
        Check((LL = 64) and (LR = 0) and (LRole = mbcrLeftOnly),
          'B1 (id=0,enr=0) keeps Parent A strictly exclusive (64:0)');
      end
      else if (CGrid[I] = 0) and (CGrid[J] > 0) then
      begin
        Check((LL = 64) and (LR > 0) and (LR <= 12) and (LRole = mbcrLeftIdentityRightEnrich),
          Format('B1 (id=0,enr=%d) keeps A identity (64) with subordinate B enrichment (%d)', [CGrid[J], LR]));
      end
      else if (CGrid[I] = 100) and (CGrid[J] = 0) then
      begin
        Check((LL = 0) and (LR = 64) and (LRole = mbcrRightOnly),
          'B1 (id=100,enr=0) keeps Parent B strictly exclusive (0:64)');
      end
      else if (CGrid[I] = 100) and (CGrid[J] > 0) then
      begin
        Check((LR = 64) and (LL > 0) and (LL <= 12) and (LRole = mbcrRightIdentityLeftEnrich),
          Format('B1 (id=100,enr=%d) keeps B identity (64) with subordinate A enrichment (%d)', [CGrid[J], LL]));
      end
      else if CGrid[I] = 50 then
      begin
        Check((LL = LR) and (LRole = mbcrSharedIdentity),
          Format('B1 (id=50,enr=%d) creates balanced shared identity (%d:%d)', [CGrid[J], LL, LR]));
      end;
    end;

  { Verify per-dimension separation in BuildMusicBlendPlanFromDimensions & JSON roundtrip }
  LDims := DefaultMusicBlendDimensions(50, 50);
  LDims[mbdRhythm].IdentityPercent := 0;
  LDims[mbdRhythm].EnrichmentPercent := 100;
  LDims[mbdMelody].IdentityPercent := 100;
  LDims[mbdMelody].EnrichmentPercent := 50;
  LDims[mbdInstruments].IdentityPercent := 0;
  LDims[mbdInstruments].EnrichmentPercent := 0;
  LDims[mbdInstruments].LockMode := mbrmLock;
  LDims[mbdInstruments].LockedParent := 0;
  LDims[mbdSound].IdentityPercent := 0;
  LDims[mbdSound].EnrichmentPercent := 0;

  LPlan := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);
  LProv := SummarizeMusicBlendDimensions(LPlan);
  Check(LProv[mbdRhythm].PrimaryParent = 0, 'B1 rhythm primary parent = A');
  Check(LProv[mbdRhythm].EnrichmentParent = 1, 'B1 rhythm enrichment parent = B');
  Check(LProv[mbdRhythm].VocabularyWidened, 'B1 rhythm marks vocabulary widened');
  Check(LProv[mbdMelody].PrimaryParent = 1, 'B1 melody primary parent = B');
  Check(LProv[mbdMelody].EnrichmentParent = 0, 'B1 melody enrichment parent = A');
  Check(LProv[mbdInstruments].PrimaryParent = 0, 'B1 instruments primary parent = A');
  Check(not LProv[mbdInstruments].VocabularyWidened, 'B1 instruments enrichment=0 not widened');
  Check(LPlan.Providers[1].LeftWeight = 64, 'B1 rhythm provider left_weight=64');
  Check((LPlan.Providers[1].RightWeight > 0) and (LPlan.Providers[1].RightWeight <= 12),
    'B1 rhythm provider right_weight subordinate enrichment');
  Check(LPlan.Providers[4].RightWeight = 64, 'B1 melody provider right_weight=64');
  Check((LPlan.Providers[4].LeftWeight > 0) and (LPlan.Providers[4].LeftWeight <= 12),
    'B1 melody provider left_weight subordinate enrichment');
  Check(LPlan.BaseParent = 0, 'B1 instruments lock keeps base_parent=0');

  LJson := EncodeStudioBlend(LPlan, 'style-dummy-right');
  try
    LDecoded := DecodeStudioBlend(LJson);
    Check(LDecoded.HasDimensions, 'B1 JSON roundtrip preserves HasDimensions');
    Check(LDecoded.Dimensions[mbdRhythm].EnrichmentPercent = 100, 'B1 JSON roundtrip preserves rhythm enrichment=100');
    Check(LDecoded.Dimensions[mbdMelody].IdentityPercent = 100, 'B1 JSON roundtrip preserves melody identity=100');
    Check(LDecoded.Dimensions[mbdInstruments].LockMode = mbrmLock, 'B1 JSON roundtrip preserves instruments explicit_lock');
  finally
    LJson.Free;
  end;

  { B1 lock parity check: IdentityPercent=100 + LockMode=mbrmLock + LockedParent=0 + Enr=0
    MUST agree 64:0 across BuildMusicBlendPlanFromDimensions AND SummarizeMusicBlendDimensions }
  LDims := DefaultMusicBlendDimensions(100, 0);
  LDims[mbdHarmony].LockMode := mbrmLock; LDims[mbdHarmony].LockedParent := 0;
  LDims[mbdRhythm].LockMode := mbrmLock;  LDims[mbdRhythm].LockedParent := 0;
  LDims[mbdMelody].LockMode := mbrmLock;  LDims[mbdMelody].LockedParent := 0;
  LPlan := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);
  LProv := SummarizeMusicBlendDimensions(LPlan);
  Check((LPlan.Providers[0].LeftWeight = 64) and (LPlan.Providers[0].RightWeight = 0) and
        (LProv[mbdHarmony].LeftWeight = 64) and (LProv[mbdHarmony].RightWeight = 0) and
        (LProv[mbdHarmony].PrimaryParent = 0) and (LProv[mbdHarmony].DonorOnlyScale01 = 0.0),
    'B1 lock-to-A with Identity=100 agrees 64:0 across providers and provenance summary');
  Check((LPlan.Providers[1].LeftWeight = 64) and (LPlan.Providers[1].RightWeight = 0) and
        (LProv[mbdRhythm].LeftWeight = 64) and (LProv[mbdRhythm].RightWeight = 0),
    'B1 lock-to-A rhythm agrees 64:0 across providers and provenance summary');
  Check((LPlan.Providers[4].LeftWeight = 64) and (LPlan.Providers[4].RightWeight = 0) and
        (LProv[mbdMelody].LeftWeight = 64) and (LProv[mbdMelody].RightWeight = 0),
    'B1 lock-to-A melody agrees 64:0 across providers and provenance summary');
end;

procedure TestB1GraphEnrichmentIndependence;
var
  LGLeft, LGRight, LG0, LG50, LG100, LGLock: TLearnedStyleGraph;
  LDims: TMusicBlendDimensions;
  LPlan0, LPlan50, LPlan100, LPlanLock: TMusicBlendPlan;
  LMShared, LMAOnly, LMBOnly: TLearnedMotifItem;
  LPShared, LPAOnly, LPBOnly: TLearnedDrumPattern;
  function WeightOfMotifTag(const ABank: TLearnedMotifBank; const ATag: String): Double;
  var K: Integer;
  begin
    Result := 0.0;
    for K := 0 to High(ABank.Motifs) do
      if ABank.Motifs[K].SourceTag = ATag then
        Result := Result + ABank.Motifs[K].Weight;
  end;
begin
  WriteLn('=== Test 1b (B1): Graph-Layer Lock Parity & Independent Enrichment (id=50, enr=0/50/100) ===');
  LGLeft := DefaultLearnedStyleGraph;
  LGRight := DefaultLearnedStyleGraph;
  LGLeft.Valid := True; LGRight.Valid := True;
  LGLeft.ProductionCorpus := DefaultLearnedProductionCorpus;
  LGRight.ProductionCorpus := DefaultLearnedProductionCorpus;
  LGLeft.ProductionCorpus.Valid := True; LGRight.ProductionCorpus.Valid := True;
  LGLeft.ProductionCorpus.HasLearnedGroove := True; LGRight.ProductionCorpus.HasLearnedGroove := True;
  LGLeft.ProductionCorpus.TexWeights[SL_TEX_WARM_POCKET] := 0.50;
  LGLeft.ProductionCorpus.TexWeights[SL_TEX_OPEN_WASH] := 0.50; { A-only }
  LGRight.ProductionCorpus.TexWeights[SL_TEX_WARM_POCKET] := 0.50;
  LGRight.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] := 0.50; { B-only }

  LPShared := Default(TLearnedDrumPattern);
  LPShared.Steps[0, 0] := 110; LPShared.Steps[1, 4] := 100; LPShared.HitCount := 2; LPShared.Weight := 10.0;
  LPAOnly := Default(TLearnedDrumPattern);
  LPAOnly.Steps[0, 0] := 110; LPAOnly.Steps[0, 2] := 105; LPAOnly.Steps[0, 4] := 110; LPAOnly.Steps[0, 6] := 105;
  LPAOnly.Steps[2, 0] := 70; LPAOnly.Steps[2, 1] := 70; LPAOnly.Steps[2, 2] := 70; LPAOnly.Steps[2, 3] := 70;
  LPAOnly.Steps[2, 4] := 70; LPAOnly.Steps[2, 5] := 70; LPAOnly.Steps[2, 6] := 70; LPAOnly.Steps[2, 7] := 70;
  LPAOnly.HitCount := 12; LPAOnly.Weight := 10.0;
  LPBOnly := Default(TLearnedDrumPattern);
  LPBOnly.Steps[0, 1] := 110; LPBOnly.Steps[0, 5] := 110;
  LPBOnly.Steps[1, 1] := 100; LPBOnly.Steps[1, 3] := 100; LPBOnly.Steps[1, 5] := 100; LPBOnly.Steps[1, 7] := 100;
  LPBOnly.HitCount := 6; LPBOnly.Weight := 10.0;
  SetLength(LGLeft.ProductionCorpus.DrumPatterns, 2);
  LGLeft.ProductionCorpus.DrumPatterns[0] := LPShared; LGLeft.ProductionCorpus.DrumPatterns[1] := LPAOnly;
  SetLength(LGRight.ProductionCorpus.DrumPatterns, 2);
  LGRight.ProductionCorpus.DrumPatterns[0] := LPShared; LGRight.ProductionCorpus.DrumPatterns[1] := LPBOnly;

  LMShared := Default(TLearnedMotifItem); LMShared.SourceTag := 'shared'; LMShared.ActiveSteps := 2;
  LMShared.Action[0] := lmsAttack; LMShared.RelSemitone[0] := 0; LMShared.Action[4] := lmsAttack; LMShared.RelSemitone[4] := 7; LMShared.Weight := 10.0;
  LMAOnly := Default(TLearnedMotifItem); LMAOnly.SourceTag := 'a_only'; LMAOnly.ActiveSteps := 2;
  LMAOnly.Action[0] := lmsAttack; LMAOnly.RelSemitone[0] := 0; LMAOnly.Action[2] := lmsAttack; LMAOnly.RelSemitone[2] := 3; LMAOnly.Weight := 10.0;
  LMBOnly := Default(TLearnedMotifItem); LMBOnly.SourceTag := 'b_only'; LMBOnly.ActiveSteps := 2;
  LMBOnly.Action[1] := lmsAttack; LMBOnly.RelSemitone[1] := 5; LMBOnly.Action[6] := lmsAttack; LMBOnly.RelSemitone[6] := 10; LMBOnly.Weight := 10.0;
  LGLeft.MotifBank := DefaultLearnedMotifBank; LGLeft.MotifBank.Valid := True;
  SetLength(LGLeft.MotifBank.Motifs, 2);
  LGLeft.MotifBank.Motifs[0] := LMShared; LGLeft.MotifBank.Motifs[1] := LMAOnly;
  LGRight.MotifBank := DefaultLearnedMotifBank; LGRight.MotifBank.Valid := True;
  SetLength(LGRight.MotifBank.Motifs, 2);
  LGRight.MotifBank.Motifs[0] := LMShared; LGRight.MotifBank.Motifs[1] := LMBOnly;

  LDims := DefaultMusicBlendDimensions(50, 0);
  LPlan0 := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);
  LDims := DefaultMusicBlendDimensions(50, 50);
  LPlan50 := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);
  LDims := DefaultMusicBlendDimensions(50, 100);
  LPlan100 := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);

  LG0 := BlendStoredStyleGraphsDimensional(LGLeft, LGRight, LPlan0, False);
  LG50 := BlendStoredStyleGraphsDimensional(LGLeft, LGRight, LPlan50, False);
  LG100 := BlendStoredStyleGraphsDimensional(LGLeft, LGRight, LPlan100, False);

  Check((LG0.ProductionCorpus.TexWeights[SL_TEX_OPEN_WASH] < 1e-6) and
        (LG0.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] < 1e-6) and
        (LG0.ProductionCorpus.TexWeights[SL_TEX_WARM_POCKET] > 0.99),
    'B1 graph (id=50,enr=0) retains shared texture core and drops donor-only textures');
  Check((LG50.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] > 0.05) and
        (LG50.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] < LG100.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] - 0.03),
    Format('B1 graph (id=50) donor-only texture grows strictly 0 < 50 (%.3f) < 100 (%.3f)',
      [LG50.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF], LG100.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF]]));
  Check((Length(LG0.ProductionCorpus.DrumPatterns) = 1) and
        (Length(LG50.ProductionCorpus.DrumPatterns) = 3) and
        (Length(LG100.ProductionCorpus.DrumPatterns) = 3),
    'B1 graph (id=50) drum patterns expand from shared-only (1) at enr=0 to widened (3) at enr=50/100');
  Check((WeightOfMotifTag(LG0.MotifBank, 'b_only') < 1e-6) and
        (WeightOfMotifTag(LG50.MotifBank, 'b_only') > 0.0) and
        (WeightOfMotifTag(LG50.MotifBank, 'b_only') < WeightOfMotifTag(LG100.MotifBank, 'b_only')),
    Format('B1 graph (id=50) donor-only motif mass grows strictly 0 < 50 (%.2f) < 100 (%.2f)',
      [WeightOfMotifTag(LG50.MotifBank, 'b_only'), WeightOfMotifTag(LG100.MotifBank, 'b_only')]));

  { Lock-to-A with Identity=100, Enr=0 must keep A's graph exclusively (NOT B's) }
  LDims := DefaultMusicBlendDimensions(100, 0);
  LDims[mbdRhythm].LockMode := mbrmLock; LDims[mbdRhythm].LockedParent := 0;
  LDims[mbdMelody].LockMode := mbrmLock; LDims[mbdMelody].LockedParent := 0;
  LPlanLock := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, nil);
  LGLock := BlendStoredStyleGraphsDimensional(LGLeft, LGRight, LPlanLock, False);
  Check((LGLock.ProductionCorpus.TexWeights[SL_TEX_OPEN_WASH] > 0.40) and
        (LGLock.ProductionCorpus.TexWeights[SL_TEX_POWER_RIFF] < 1e-6) and
        (WeightOfMotifTag(LGLock.MotifBank, 'a_only') > 0.0) and
        (WeightOfMotifTag(LGLock.MotifBank, 'b_only') < 1e-6),
    'B1 graph lock-to-A with Identity=100 preserves Parent A graph exclusively');
end;

procedure TestB2ConflictSeparation;
var
  LDims: TMusicBlendDimensions;
  LCons: TMusicBlendRelationshipConstraints;
  LPlan: TMusicBlendPlan;
  LConflicts: TMusicBlendConflicts;
begin
  WriteLn('=== Test 2 (B2): Soft Preference Tension vs Hard Contradictory Lock Rejection ===');
  LDims := DefaultMusicBlendDimensions(50, 50);

  { Soft preference disagreement: surfaces uncertainty without blocking blend }
  SetLength(LCons, 2);
  LCons[0] := Default(TMusicBlendRelationshipConstraint);
  LCons[0].Dimension := mbdMelody;
  LCons[0].ProviderIndex := 4;
  LCons[0].ParentSide := 0;
  LCons[0].Mode := mbrmPreference;
  LCons[0].LabelText := 'parent_a_low_melody';
  LCons[0].MinPitch := 48;
  LCons[0].MaxPitch := 60;

  LCons[1] := Default(TMusicBlendRelationshipConstraint);
  LCons[1].Dimension := mbdMelody;
  LCons[1].ProviderIndex := 4;
  LCons[1].ParentSide := 1;
  LCons[1].Mode := mbrmPreference;
  LCons[1].LabelText := 'parent_b_high_melody';
  LCons[1].MinPitch := 72;
  LCons[1].MaxPitch := 84;

  LPlan := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, LCons);
  LConflicts := CheckMusicBlendConstraintConflicts(LPlan);
  Check(Length(LConflicts) = 1, 'B2 soft disagreement reports 1 tension record');
  Check(not HasHardMusicBlendConflict(LConflicts), 'B2 soft disagreement is NOT a hard conflict');

  { Upgrade both to explicit hard locks -> MUST report hard conflict with relaxation }
  LCons[0].Mode := mbrmLock;
  LCons[1].Mode := mbrmLock;
  LPlan := BuildMusicBlendPlanFromDimensions(LDims, mbtWeighted, mbcKeepBase, LCons);
  LConflicts := CheckMusicBlendConstraintConflicts(LPlan);
  Check(Length(LConflicts) = 1, 'B2 hard lock pair reports 1 conflict');
  Check(HasHardMusicBlendConflict(LConflicts), 'B2 disjoint hard locks flagged as hard conflict');
  Check((Pos('parent_a_low_melody', LConflicts[0].Reason) > 0) and
        (Pos('parent_b_high_melody', LConflicts[0].Reason) > 0),
    'B2 hard conflict cites both lock labels');
  Check(LConflicts[0].SuggestedRelaxation <> '', 'B2 hard conflict supplies suggested relaxation');
end;

function MakeStyleGenRequest(const AJobId, AStyleId: String;
  const AProj: TJSONObject; const ABlendObj: TJSONObject; const ASeed: Integer;
  const APercKit: String = ''; const APhysDrums: String = 'off';
  const ADurationMs: Int64 = 10000): TJSONObject;
var
  LMg: TJSONObject;
begin
  LMg := TJSONObject.Create([
    'evolution_steps', 0,
    'physical_strings', False,
    'physical_drums', APhysDrums,
    'physical_quality', 'draft',
    'harmonic_clash_guard', True]);
  if APercKit <> '' then
    LMg.Add('percussion_kit', APercKit);
  Result := TJSONObject.Create([
    'format', 'pythian.studio.job.write.v1',
    'job_id', AJobId,
    'kind', 'instrumental_style',
    'project_id', AProj.Strings['project_id'],
    'project_revision', AProj.Integers['revision'],
    'project_snapshot_sha256', AProj.Strings['snapshot_sha256'],
    'style_id', AStyleId,
    'duration_ms', ADurationMs,
    'seeds', TJSONArray.Create([ASeed]),
    'multi_graph', LMg]);
  if ABlendObj <> nil then
    Result.Add('style_blend', ABlendObj);
end;

function SaveJobAsStyle(const ACatalog, AJobId, AName: String): TJSONObject;
var
  LWrite: TJSONObject;
begin
  LWrite := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', AJobId,
    'name', AName]);
  try
    Result := SaveStudioStyle(ACatalog, LWrite);
  finally
    LWrite.Free;
  end;
end;

type
  TDecisionTokenCollector = class
  public
    HarmonyTokens: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnChunk(const AChunk: TMusicDecisionChunk);
  end;

constructor TDecisionTokenCollector.Create;
begin
  inherited Create;
  HarmonyTokens := TStringList.Create;
end;

destructor TDecisionTokenCollector.Destroy;
begin
  HarmonyTokens.Free;
  inherited Destroy;
end;

procedure TDecisionTokenCollector.OnChunk(const AChunk: TMusicDecisionChunk);
var
  I, J: Integer;
begin
  for I := 0 to High(AChunk.Providers) do
    if LowerCase(Trim(String(AChunk.Providers[I].Key))) = 'harmony' then
    begin
      for J := 0 to High(AChunk.Providers[I].Tokens) do
        HarmonyTokens.Add(String(AChunk.Providers[I].Tokens[J]));
      Exit;
    end;
end;

procedure TestB2B3GenealogyAndDeduplication(const ARoot: String);
var
  LCatalog, LLibDir, LWavA, LWavB: String;
  LDisc, LEntryA, LEntryB, LProjA, LProjB: TJSONObject;
  LJobReq, LEnq, LJobA, LJobB, LJobChild1, LJobChild1Rep, LJobGrand, LJobKit: TJSONObject;
  LKitIdx: Integer;
  LKitReqKey, LKitPlanned, LKitPhysical: String;
  LStyleA, LStyleB, LStyleChild, LStyleGrand: TJSONObject;
  LInspChild, LInspGrand, LBlendObj, LDimsObj, LReblendObj, LReblendDims: TJSONObject;
  LResA, LResB, LResC1, LResC1Rep, LResG2: TJSONObject;
  LStyleIdA, LStyleIdB, LStyleIdChild, LStyleIdGrand: String;
  LHashA, LHashB, LHashC1, LHashC1Rep, LHashG2: String;
  LStyleObjA, LStyleObjB, LStyleOverlapDonor, LStyleEnr0, LStyleEnr50, LStyleEnr100, LStyleFullCap, LStyleLockedA, LStyleGrandObj: TSemanticStyle;
  LDefFull, LDefEnr0, LDefEnr50, LDefEnr100, LDefGrand, LDefA: TSemanticStyleDefinition;
  LHardPlan, LEnrPlan0, LEnrPlan50, LEnrPlan100, LCapPlan, LInhPlan: TMusicBlendPlan;
  LHardDims, LEnrDims: TMusicBlendDimensions;
  LHardCons, LCapCons, LInhCons: TMusicBlendRelationshipConstraints;
  LAn0, LAn50, LAn100: TInstrumentalBlendAnalysis;
  LListObj, LInspA, LInspB: TJSONObject;
  LStylesArr: TJSONArray;
  LRejectedHard, LRejectedCap, LRejectedInh, LRejectedDisjointEnr0, LFoundAFalse, LFoundBFalse, LFoundC1True, LFoundG2True, LRejected: Boolean;
  LProvArr: TJSONArray;
  I, K, LMaxRunW, LDonorPlayed0, LDonorPlayed50, LDonorPlayed100, LSeedLoop: Integer;
  LFoundRhyProv, LFoundMelProv, LEnr0Differs50, LEnr50Differs100: Boolean;
  LScope: TInstrumentalControlScope;
  LSeqModel: TWfcSequenceModel;
  LTok0, LTok1: String;
  LCoreHarmToks: TStringList;
  LCollector: TDecisionTokenCollector;
  LStreamOpts: TInstrumentalStreamOptions;
  LStyleStream: TSemanticInstrumentalStream;
  LTmpBuf: TAudioSamples;

  function CreateProjectForEntry(const AProjId, AName: String; const AEntry: TJSONObject): TJSONObject;
  var
    LWrite, LPl, LItem, LClip: TJSONObject;
  begin
    LClip := TJSONObject.Create([
      'start_frame', Int64(0),
      'end_frame', AEntry.Int64s['frame_count'],
      'included', True,
      'classifications', TJSONArray.Create(['synthetic'])]);
    LItem := TJSONObject.Create([
      'kind', 'library',
      'id', AEntry.Strings['entry_id'],
      'snapshot_sha256', AEntry.Strings['entry_snapshot_sha256'],
      'discovery_revision', LDisc.Integers['revision'],
      'title', AName,
      'sample_rate', AEntry.Int64s['sample_rate'],
      'frame_count', AEntry.Int64s['frame_count'],
      'influence', 4,
      'extent', 'clips',
      'clips', TJSONArray.Create([LClip])]);
    LPl := TJSONObject.Create([
      'format', StudioPlaylistFormat,
      'items', TJSONArray.Create([LItem])]);
    LWrite := TJSONObject.Create([
      'format', StudioProjectWriteFormat,
      'project_id', AProjId,
      'expected_revision', 0,
      'name', AName,
      'style_intent', '',
      'learning_mode', 'instrumental',
      'sources', TJSONArray.Create,
      'playlist', LPl]);
    try
      Result := SaveStudioProject(LCatalog, LWrite);
    finally
      LWrite.Free;
    end;
  end;

  function RunLearnJob(const AJobId: String; const AProj: TJSONObject; const ABpm, ASeed: Integer): TJSONObject;
  var
    LReq, LInst, LMg, LEnqObj: TJSONObject;
  begin
    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', ABpm,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['analog-bass', 'electric-piano', 'soft-lead']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LReq := TJSONObject.Create([
      'format', 'pythian.studio.job.write.v1',
      'job_id', AJobId,
      'kind', 'instrumental_generate',
      'project_id', AProj.Strings['project_id'],
      'project_revision', AProj.Integers['revision'],
      'project_snapshot_sha256', AProj.Strings['snapshot_sha256'],
      'duration_ms', Int64(10000),
      'seeds', TJSONArray.Create([ASeed]),
      'instrumental', LInst]);
    try
      LEnqObj := EnqueueStudioJob(LCatalog, LReq);
      LEnqObj.Free;
    finally
      LReq.Free;
    end;
    RunStudioWorker(LCatalog, AJobId, LLibDir);
    Result := ReadStudioJob(LCatalog, AJobId);
  end;

begin
  WriteLn('=== Test 3 (B2/B3): Full Parent A / Parent B / Child Gen-1 / Grandchild Gen-2 Lineage ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'library';
  LWavA := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'parents' + PathDelim + 'parent_a.wav';
  LWavB := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'parents' + PathDelim + 'parent_b.wav';
  ForceDirectories(LCatalog);
  WriteSyntheticStyleWav(LWavA, 96, 82.41, 220.0, 12);
  WriteSyntheticStyleWav(LWavB, 132, 110.0, 440.0, 12);

  LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
  LProjA := nil; LProjB := nil;
  LJobA := nil; LJobB := nil; LJobChild1 := nil; LJobChild1Rep := nil; LJobGrand := nil;
  LStyleA := nil; LStyleB := nil; LStyleChild := nil; LStyleGrand := nil;
  LInspChild := nil; LInspGrand := nil; LInspA := nil; LInspB := nil; LListObj := nil;
  LStyleObjA := nil; LStyleObjB := nil; LStyleOverlapDonor := nil;
  LStyleEnr0 := nil; LStyleEnr50 := nil; LStyleEnr100 := nil;
  LStyleFullCap := nil; LStyleLockedA := nil; LStyleGrandObj := nil;
  try
    Check(LDisc.Arrays['entries'].Count = 2, 'B3 discovered both synthetic parent WAVs');
    if Pos('parent_a', LowerCase(LDisc.Arrays['entries'].Objects[0].AsJSON)) > 0 then
    begin
      LEntryA := LDisc.Arrays['entries'].Objects[0];
      LEntryB := LDisc.Arrays['entries'].Objects[1];
    end
    else
    begin
      LEntryA := LDisc.Arrays['entries'].Objects[1];
      LEntryB := LDisc.Arrays['entries'].Objects[0];
    end;

    LProjA := CreateProjectForEntry('m5-proj-a', 'Parent A Synth', LEntryA);
    LProjB := CreateProjectForEntry('m5-proj-b', 'Parent B Synth', LEntryB);

    LJobA := RunLearnJob('m5-parent-a', LProjA, 96, 2026);
    LJobB := RunLearnJob('m5-parent-b', LProjB, 132, 2026);
    Check(LJobA.Strings['status'] = 'completed', 'B3 Parent A generation completed');
    Check(LJobB.Strings['status'] = 'completed', 'B3 Parent B generation completed');

    LStyleA := SaveJobAsStyle(LCatalog, 'm5-parent-a', 'Synthetic Parent A');
    LStyleB := SaveJobAsStyle(LCatalog, 'm5-parent-b', 'Synthetic Parent B');
    LStyleIdA := LStyleA.Strings['id'];
    LStyleIdB := LStyleB.Strings['id'];
    Check(Copy(LStyleIdA, 1, 6) = 'style-', 'B2 saved Parent A style');
    Check(Copy(LStyleIdB, 1, 6) = 'style-', 'B2 saved Parent B style');

    { Verify BlendInstrumentalStyles rejects contradictory hard locks against live styles }
    LStyleObjA := DecodeSemanticStyle(ReadStudioStyleBytes(LCatalog, LStyleA.Strings['sha256']));
    LStyleObjB := DecodeSemanticStyle(ReadStudioStyleBytes(LCatalog, LStyleB.Strings['sha256']));
    LHardDims := DefaultMusicBlendDimensions(50, 50);
    SetLength(LHardCons, 2);
    LHardCons[0] := Default(TMusicBlendRelationshipConstraint);
    LHardCons[0].Dimension := mbdMelody; LHardCons[0].ProviderIndex := 4;
    LHardCons[0].ParentSide := 0; LHardCons[0].Mode := mbrmLock;
    LHardCons[0].LabelText := 'lock_high'; LHardCons[0].MinPitch := 72; LHardCons[0].MaxPitch := 84;
    LHardCons[1] := Default(TMusicBlendRelationshipConstraint);
    LHardCons[1].Dimension := mbdMelody; LHardCons[1].ProviderIndex := 4;
    LHardCons[1].ParentSide := 1; LHardCons[1].Mode := mbrmLock;
    LHardCons[1].LabelText := 'lock_low'; LHardCons[1].MinPitch := 36; LHardCons[1].MaxPitch := 48;
    LHardPlan := BuildMusicBlendPlanFromDimensions(LHardDims, mbtWeighted, mbcKeepBase, LHardCons);
    LRejectedHard := False;
    try
      BlendInstrumentalStyles(LStyleObjA, LStyleObjB, LHardPlan, 'impossible-blend').Free;
    except
      on E: EAudio do
        LRejectedHard := Pos('Conflicting blend relationship locks', E.Message) > 0;
    end;
    Check(LRejectedHard, 'B2 BlendInstrumentalStyles explicitly rejects contradictory hard locks');

    { B1 WFC provider enrichment sweep at Identity=50:
      1) Disjoint parents (LStyleObjA vs LStyleObjB) at enr=0 MUST raise an explicit
         conflict naming the disjoint provider rather than silently admitting donor tokens! }
    LEnrDims := DefaultMusicBlendDimensions(50, 0);
    LEnrPlan0 := BuildMusicBlendPlanFromDimensions(LEnrDims, mbtWeighted, mbcKeepBase, nil);
    LEnrDims := DefaultMusicBlendDimensions(50, 50);
    LEnrPlan50 := BuildMusicBlendPlanFromDimensions(LEnrDims, mbtWeighted, mbcKeepBase, nil);
    LEnrDims := DefaultMusicBlendDimensions(50, 100);
    LEnrPlan100 := BuildMusicBlendPlanFromDimensions(LEnrDims, mbtWeighted, mbcKeepBase, nil);
    LRejectedDisjointEnr0 := False;
    try
      BlendInstrumentalStyles(LStyleObjA, LStyleObjB, LEnrPlan0, 'enr-0-disjoint').Free;
    except
      on E: EAudio do
        LRejectedDisjointEnr0 := (Pos('enrichment=0 conflict', E.Message) > 0) and
          (Pos('zero overlapping tokens', E.Message) > 0);
    end;
    Check(LRejectedDisjointEnr0,
      'B1/B2 enr=0 on disjoint parents raises explicit enrichment=0 conflict instead of silently falling back');

    { 2) Viable overlapping pair (LStyleObjA + LStyleOverlapDonor = A blended 50/50 with B at enr=100):
         shares all of A's closed-cycle core tokens while LStyleOverlapDonor adds B's donor-only tokens! }
    LStyleOverlapDonor := BlendInstrumentalStyles(LStyleObjA, LStyleObjB, LEnrPlan100, 'overlap-donor');
    LAn0 := AnalyzeInstrumentalStyleBlend(LStyleObjA, LStyleOverlapDonor, LEnrPlan0);
    LAn50 := AnalyzeInstrumentalStyleBlend(LStyleObjA, LStyleOverlapDonor, LEnrPlan50);
    LAn100 := AnalyzeInstrumentalStyleBlend(LStyleObjA, LStyleOverlapDonor, LEnrPlan100);
    Check((LAn0.Provenance[mbdMelody].DonorOnlyScale01 = 0.0) and
          (LAn50.Provenance[mbdMelody].DonorOnlyScale01 = 0.5) and
          (LAn100.Provenance[mbdMelody].DonorOnlyScale01 = 1.0),
      'B1 AnalyzeInstrumentalStyleBlend reports independent DonorOnlyScale01 (0.0 / 0.5 / 1.0) at id=50');
    Check(LAn0.TotalWidenedTokens < LAn100.TotalWidenedTokens,
      Format('B1 WFC widened token count strictly grows from enr=0 (%d) to enr=100 (%d) at id=50',
        [LAn0.TotalWidenedTokens, LAn100.TotalWidenedTokens]));
    LStyleEnr0 := BlendInstrumentalStyles(LStyleObjA, LStyleOverlapDonor, LEnrPlan0, 'enr-0');
    LStyleEnr50 := BlendInstrumentalStyles(LStyleObjA, LStyleOverlapDonor, LEnrPlan50, 'enr-50');
    LStyleEnr100 := BlendInstrumentalStyles(LStyleObjA, LStyleOverlapDonor, LEnrPlan100, 'enr-100');
    LDefEnr0 := LStyleEnr0.CopyDefinition;
    LDefEnr50 := LStyleEnr50.CopyDefinition;
    LDefEnr100 := LStyleEnr100.CopyDefinition;
    LEnr0Differs50 := (LStyleEnr0.Identity <> LStyleEnr50.Identity);
    LEnr50Differs100 := (LStyleEnr50.Identity <> LStyleEnr100.Identity);
    Check(LEnr0Differs50 and LEnr50Differs100 and
          (Length(LDefEnr0.Providers[0].Scopes) > Length(LDefEnr100.Providers[0].Scopes)) and
          (Length(LDefEnr50.Providers) = Length(LDefEnr100.Providers)),
      'B1 BlendInstrumentalStyles produces 3 distinct WFC child styles for viable overlapping id=50 x enr=0/50/100');

    { Verify ACTUAL solved WFC harmony tokens played by CreateInstrumentalStream across enr=0 vs enr=50 vs enr=100! }
    LCoreHarmToks := TStringList.Create;
    LCollector := TDecisionTokenCollector.Create;
    try
      LCoreHarmToks.Sorted := True;
      LCoreHarmToks.Duplicates := dupIgnore;
      LDefA := LStyleObjA.CopyDefinition;
      LSeqModel := DecodeWfcSequenceText(LDefA.Providers[0].ModelText);
      try
        for I := 0 to LSeqModel.PublicTokenCount - 1 do
          LCoreHarmToks.Add(String(LSeqModel.PublicTokenAt(I)));
      finally
        LSeqModel.Free;
      end;

      LDonorPlayed0 := 0;
      LDonorPlayed50 := 0;
      LDonorPlayed100 := 0;
      for LSeedLoop := 1 to 12 do
      begin
        LCollector.HarmonyTokens.Clear;
        LStreamOpts := LDefEnr0.Instrumental.Options;
        LStreamOpts.Seed := 2000 + LSeedLoop * 131;
        LStreamOpts.MusicFrames := 48000 * 4;
        LStreamOpts.TonicBias := 0;
        LStyleStream := LStyleEnr0.CreateInstrumentalStream(LStreamOpts, LCollector.OnChunk);
        try
          while LStyleStream.Stream.ReadSamples(8192, LTmpBuf) do ;
        finally
          LStyleStream.Free;
        end;
        for I := 0 to LCollector.HarmonyTokens.Count - 1 do
          if LCoreHarmToks.IndexOf(LCollector.HarmonyTokens[I]) < 0 then Inc(LDonorPlayed0);

        LCollector.HarmonyTokens.Clear;
        LStreamOpts := LDefEnr50.Instrumental.Options;
        LStreamOpts.Seed := 2000 + LSeedLoop * 131;
        LStreamOpts.MusicFrames := 48000 * 4;
        LStreamOpts.TonicBias := 0;
        LStyleStream := LStyleEnr50.CreateInstrumentalStream(LStreamOpts, LCollector.OnChunk);
        try
          while LStyleStream.Stream.ReadSamples(8192, LTmpBuf) do ;
        finally
          LStyleStream.Free;
        end;
        for I := 0 to LCollector.HarmonyTokens.Count - 1 do
          if LCoreHarmToks.IndexOf(LCollector.HarmonyTokens[I]) < 0 then Inc(LDonorPlayed50);

        LCollector.HarmonyTokens.Clear;
        LStreamOpts := LDefEnr100.Instrumental.Options;
        LStreamOpts.Seed := 2000 + LSeedLoop * 131;
        LStreamOpts.MusicFrames := 48000 * 4;
        LStreamOpts.TonicBias := 0;
        LStyleStream := LStyleEnr100.CreateInstrumentalStream(LStreamOpts, LCollector.OnChunk);
        try
          while LStyleStream.Stream.ReadSamples(8192, LTmpBuf) do ;
        finally
          LStyleStream.Free;
        end;
        for I := 0 to LCollector.HarmonyTokens.Count - 1 do
          if LCoreHarmToks.IndexOf(LCollector.HarmonyTokens[I]) < 0 then Inc(LDonorPlayed100);
      end;
      Check(LCollector.HarmonyTokens.Count > 0,
        Format('B1 decision sink observed harmony tokens (%d)', [LCollector.HarmonyTokens.Count]));
      Check(LDonorPlayed0 = 0,
        Format('B1 solved WFC stream plays 0 donor-only harmony tokens at enr=0 (got %d)', [LDonorPlayed0]));
      Check((LDonorPlayed50 + LDonorPlayed100) > 0,
        Format('B1 solved WFC stream actually plays donor-only harmony tokens when enr>0 (enr50=%d enr100=%d)',
          [LDonorPlayed50, LDonorPlayed100]));
    finally
      LCollector.Free;
      LCoreHarmToks.Free;
    end;
    FreeAndNil(LStyleEnr0); FreeAndNil(LStyleEnr50); FreeAndNil(LStyleEnr100);

    { B2 scope capacity check: filling provider 4 scopes to MaximumInstrumentalControlScopes
      and requesting another hard lock MUST raise EAudio naming the provider (never drop silently) }
    LDefFull := LStyleObjA.CopyDefinition;
    LSeqModel := DecodeWfcSequenceText(LDefFull.Providers[4].ModelText);
    try
      LTok0 := String(LSeqModel.PublicTokenAt(0));
      if LSeqModel.PublicTokenCount > 1 then
        LTok1 := String(LSeqModel.PublicTokenAt(1))
      else
        LTok1 := LTok0;
    finally
      LSeqModel.Free;
    end;
    SetLength(LDefFull.Providers[4].Scopes, MaximumInstrumentalControlScopes);
    for K := 0 to MaximumInstrumentalControlScopes - 1 do
    begin
      LScope := Default(TInstrumentalControlScope);
      LScope.TicksPerQuarter := Max(1, LDefFull.Providers[4].Contract.TicksPerQuarter);
      LScope.StepTicks := Max(1, LDefFull.Providers[4].Contract.TimeGrid.TicksPerCell);
      LScope.StartTick := Int64(K mod Max(1, LDefFull.Providers[4].Contract.Scope.CellCount)) * LScope.StepTicks;
      LScope.EndTick := LScope.StartTick + LScope.StepTicks;
      LScope.Origin := 'fill_cap';
      LScope.HasDomain := True;
      SetLength(LScope.AllowedTokens, 1);
      LScope.AllowedTokens[0] := LTok0;
      LDefFull.Providers[4].Scopes[K] := LScope;
    end;
    LStyleFullCap := TSemanticStyle.CreateDerived(LStyleObjA, LDefFull);
    SetLength(LCapCons, 1);
    LCapCons[0] := Default(TMusicBlendRelationshipConstraint);
    LCapCons[0].Dimension := mbdMelody; LCapCons[0].ProviderIndex := 4;
    LCapCons[0].ParentSide := 0; LCapCons[0].Mode := mbrmLock;
    LCapCons[0].LabelText := 'cap_lock';
    SetLength(LCapCons[0].AllowedTokens, 1); LCapCons[0].AllowedTokens[0] := LTok0;
    LCapPlan := BuildMusicBlendPlanFromDimensions(DefaultMusicBlendDimensions(0, 50), mbtWeighted, mbcKeepBase, LCapCons);
    LRejectedCap := False;
    try
      BlendInstrumentalStyles(LStyleFullCap, LStyleObjB, LCapPlan, 'cap-overflow').Free;
    except
      on E: EAudio do
        LRejectedCap := (Pos('control-scope capacity', E.Message) > 0) and
          (Pos(LDefFull.Providers[4].Contract.Name, E.Message) > 0);
    end;
    Check(LRejectedCap, 'B2 hard lock past scope capacity raises EAudio naming the provider');

    { B1/B2 enr=0 exhausted scope capacity MUST raise EAudio instead of silently dropping shared-only scope }
    LRejectedCap := False;
    try
      BlendInstrumentalStyles(LStyleFullCap, LStyleOverlapDonor, LEnrPlan0, 'enr0-cap-overflow').Free;
    except
      on E: EAudio do
        LRejectedCap := (Pos('enrichment=0 conflict', E.Message) > 0) and
          (Pos('capacity', E.Message) > 0);
    end;
    Check(LRejectedCap, 'B1/B2 enr=0 past scope capacity raises explicit enrichment=0 conflict instead of silently falling back');
    FreeAndNil(LStyleFullCap);
    FreeAndNil(LStyleOverlapDonor);

    { B2 contradictory inherited hard lock check: Parent A locked to LTok0, blend locks to disjoint LTok1 }
    LDefFull := LStyleObjA.CopyDefinition;
    SetLength(LDefFull.Providers[4].Scopes, 1);
    LScope := Default(TInstrumentalControlScope);
    LScope.TicksPerQuarter := Max(1, LDefFull.Providers[4].Contract.TicksPerQuarter);
    LScope.StepTicks := Max(1, LDefFull.Providers[4].Contract.TimeGrid.TicksPerCell);
    LScope.StartTick := 0;
    LScope.EndTick := Int64(Max(1, LDefFull.Providers[4].Contract.Scope.CellCount)) * LScope.StepTicks;
    LScope.Origin := 'inherited_lock';
    LScope.HasDomain := True;
    SetLength(LScope.AllowedTokens, 1);
    LScope.AllowedTokens[0] := LTok0;
    LDefFull.Providers[4].Scopes[0] := LScope;
    LStyleLockedA := TSemanticStyle.CreateDerived(LStyleObjA, LDefFull);
    SetLength(LInhCons, 1);
    LInhCons[0] := Default(TMusicBlendRelationshipConstraint);
    LInhCons[0].Dimension := mbdMelody; LInhCons[0].ProviderIndex := 4;
    LInhCons[0].ParentSide := 1; LInhCons[0].Mode := mbrmLock;
    LInhCons[0].LabelText := 'disjoint_new_lock';
    SetLength(LInhCons[0].AllowedTokens, 1); LInhCons[0].AllowedTokens[0] := LTok1;
    LInhPlan := BuildMusicBlendPlanFromDimensions(DefaultMusicBlendDimensions(0, 50), mbtWeighted, mbcKeepBase, LInhCons);
    LRejectedInh := False;
    try
      BlendInstrumentalStyles(LStyleLockedA, LStyleObjB, LInhPlan, 'inh-conflict').Free;
    except
      on E: EAudio do
        LRejectedInh := (Pos('Conflicting', E.Message) > 0);
    end;
    Check(LRejectedInh, 'B2 contradictory inherited hard lock is explicitly rejected');
    FreeAndNil(LStyleLockedA);

    FreeAndNil(LStyleObjA);
    FreeAndNil(LStyleObjB);

    { Blend Child Gen-1: Parent A Rhythm/Instruments/Sound identity + B Rhythm enrichment,
      Parent B Melody identity + A Melody enrichment }
    LDimsObj := TJSONObject.Create([
      'harmony', TJSONObject.Create(['identity_percent', 50, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'rhythm', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 100, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'melody', TJSONObject.Create(['identity_percent', 80, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'expression', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'form', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'sound', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 0, 'lock_mode', 'explicit_lock', 'locked_parent', 0]),
      'instruments', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 0, 'lock_mode', 'explicit_lock', 'locked_parent', 0])]);
    LBlendObj := TJSONObject.Create([
      'format', StudioBlendFormat,
      'right_style_id', LStyleIdB,
      'tempo_mode', 'weighted',
      'context', 0,
      'dimensions', LDimsObj]);
    LJobReq := MakeStyleGenRequest('m5-child-g1', LStyleIdA, LProjA, LBlendObj, 2026);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-child-g1', LLibDir);
    LJobChild1 := ReadStudioJob(LCatalog, 'm5-child-g1');
    Check(LJobChild1.Strings['status'] = 'completed', 'B3 Child Gen-1 blend completed');

    { Determinism check: repeat Child Gen-1 with exact same seed }
    LJobReq := MakeStyleGenRequest('m5-child-g1-rep', LStyleIdA, LProjA,
      TJSONObject(LJobChild1.Objects['results'].Objects['blend_plan'].Clone), 2026);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-child-g1-rep', LLibDir);
    LJobChild1Rep := ReadStudioJob(LCatalog, 'm5-child-g1-rep');
    Check(LJobChild1Rep.Strings['status'] = 'completed', 'B3 Child Gen-1 repeat completed');

    LStyleChild := SaveJobAsStyle(LCatalog, 'm5-child-g1', 'Synthetic Child Gen-1');
    LStyleIdChild := LStyleChild.Strings['id'];
    LInspChild := InspectStudioStyle(LCatalog, LStyleIdChild);
    Check(LInspChild.Objects['ancestry'].Integers['depth'] >= 1,
      'B2 Child Gen-1 ancestry depth >= 1');
    Check(LInspChild.Objects['ancestry'].Integers['unique_source_count'] = 2,
      'B2 Child Gen-1 retains both unique source identities (2)');
    Check(LInspChild.Objects['ancestry'].Integers['duplicate_source_count'] = 0,
      'B2 Child Gen-1 has 0 duplicate sources');
    Check(LInspChild.Arrays['parent_styles'].Count = 2,
      'B2 Child Gen-1 retains 2 parent references');
    Check(LInspChild.Find('style_blend_analysis') <> nil,
      'B2 Child Gen-1 persists style_blend_analysis');
    LProvArr := LInspChild.Objects['style_blend_analysis'].Arrays['dimension_provenance'];
    LFoundRhyProv := False;
    LFoundMelProv := False;
    for I := 0 to LProvArr.Count - 1 do
    begin
      if LProvArr.Objects[I].Strings['dimension'] = 'rhythm' then
        LFoundRhyProv := (LProvArr.Objects[I].Integers['primary_parent'] = 0) and
                         (LProvArr.Objects[I].Integers['enrichment_parent'] = 1);
      if LProvArr.Objects[I].Strings['dimension'] = 'melody' then
        LFoundMelProv := (LProvArr.Objects[I].Integers['primary_parent'] = 1) and
                         (LProvArr.Objects[I].Integers['enrichment_parent'] = 0);
    end;
    Check(LFoundRhyProv, 'B1/B2 persisted rhythm provenance records A identity + B enrichment');
    Check(LFoundMelProv, 'B1/B2 persisted melody provenance records B identity + A enrichment');

    { Gen-2 Reblend: Child Gen-1 + Ancestor Parent A -> MUST NOT duplicate ancestor source! }
    LReblendDims := TJSONObject.Create([
      'harmony', TJSONObject.Create(['identity_percent', 30, 'enrichment_percent', 75, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'rhythm', TJSONObject.Create(['identity_percent', 25, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'melody', TJSONObject.Create(['identity_percent', 20, 'enrichment_percent', 80, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'expression', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'form', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 50, 'lock_mode', 'learned_preference', 'locked_parent', -1]),
      'sound', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 0, 'lock_mode', 'explicit_lock', 'locked_parent', 0]),
      'instruments', TJSONObject.Create(['identity_percent', 0, 'enrichment_percent', 0, 'lock_mode', 'explicit_lock', 'locked_parent', 0])]);
    LReblendObj := TJSONObject.Create([
      'format', StudioBlendFormat,
      'right_style_id', LStyleIdA,
      'tempo_mode', 'weighted',
      'context', 0,
      'dimensions', LReblendDims]);
    LJobReq := MakeStyleGenRequest('m5-grandchild-g2', LStyleIdChild, LProjA, LReblendObj, 2026);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-grandchild-g2', LLibDir);
    LJobGrand := ReadStudioJob(LCatalog, 'm5-grandchild-g2');
    Check(LJobGrand.Strings['status'] = 'completed', 'B2/B3 Grandchild Gen-2 reblend with ancestor completed');

    LStyleGrand := SaveJobAsStyle(LCatalog, 'm5-grandchild-g2', 'Synthetic Grandchild Gen-2');
    LStyleIdGrand := LStyleGrand.Strings['id'];
    LInspGrand := InspectStudioStyle(LCatalog, LStyleIdGrand);
    Check(LInspGrand.Objects['ancestry'].Integers['depth'] >= 2,
      'B2 Grandchild Gen-2 ancestry depth >= 2');
    Check(LInspGrand.Objects['ancestry'].Integers['unique_source_count'] = 2,
      'B2 Grandchild Gen-2 keeps unique_source_count = 2 after ancestor reblend');
    Check(LInspGrand.Objects['ancestry'].Integers['duplicate_source_count'] = 0,
      'B2 Grandchild Gen-2 proves duplicate_source_count = 0 (no duplicated ancestor evidence)');
    Check(LInspGrand.Objects['ancestry'].Integers['archive_node_count'] >= 4,
      'B2 Grandchild Gen-2 archive DAG retains full lineage nodes (>= 4)');

    { B2 single-source vs blend-child classification check in ListStudioStyles & InspectStudioStyle }
    LInspA := InspectStudioStyle(LCatalog, LStyleIdA);
    LInspB := InspectStudioStyle(LCatalog, LStyleIdB);
    Check(not LInspA.Get('is_blend_child', True), 'B2 InspectStudioStyle marks single-source Parent A is_blend_child=False');
    Check(not LInspB.Get('is_blend_child', True), 'B2 InspectStudioStyle marks single-source Parent B is_blend_child=False');
    Check(LInspChild.Get('is_blend_child', False), 'B2 InspectStudioStyle marks Child Gen-1 is_blend_child=True');
    Check(LInspGrand.Get('is_blend_child', False), 'B2 InspectStudioStyle marks Grandchild Gen-2 is_blend_child=True');

    LListObj := ListStudioStyles(LCatalog);
    LStylesArr := LListObj.Arrays['styles'];
    LFoundAFalse := False; LFoundBFalse := False; LFoundC1True := False; LFoundG2True := False;
    for I := 0 to LStylesArr.Count - 1 do
    begin
      if LStylesArr.Objects[I].Get('id', '') = LStyleIdA then
        LFoundAFalse := not LStylesArr.Objects[I].Get('is_blend_child', True);
      if LStylesArr.Objects[I].Get('id', '') = LStyleIdB then
        LFoundBFalse := not LStylesArr.Objects[I].Get('is_blend_child', True);
      if LStylesArr.Objects[I].Get('id', '') = LStyleIdChild then
        LFoundC1True := LStylesArr.Objects[I].Get('is_blend_child', False);
      if LStylesArr.Objects[I].Get('id', '') = LStyleIdGrand then
        LFoundG2True := LStylesArr.Objects[I].Get('is_blend_child', False);
    end;
    Check(LFoundAFalse and LFoundBFalse and LFoundC1True and LFoundG2True,
      'B2 ListStudioStyles classifies single-source parents false and blend children true');

    { B2 Gen-2 (A+B)+A deduplicated run-weight bound check }
    LStyleGrandObj := DecodeSemanticStyle(ReadStudioStyleBytes(LCatalog, LStyleGrand.Strings['sha256']));
    LDefGrand := LStyleGrandObj.CopyDefinition;
    LMaxRunW := 0;
    for I := 0 to High(LDefGrand.Runs) do
      for K := 0 to High(LDefGrand.Runs[I].Weights) do
        if LDefGrand.Runs[I].Weights[K] > LMaxRunW then
          LMaxRunW := LDefGrand.Runs[I].Weights[K];
    Check((Length(LDefGrand.Sources) = 2) and (LMaxRunW <= MaximumMusicBlendWeight),
      Format('B2 Gen-2 (A+B)+A keeps 2 unique sources with bounded max run weight (%d <= 64)', [LMaxRunW]));

    { Verify determinism + distinct musical outputs across generations with same instrumentation }
    LResA := LJobA.Objects['results'];
    LResB := LJobB.Objects['results'];
    LResC1 := LJobChild1.Objects['results'];
    LResC1Rep := LJobChild1Rep.Objects['results'];
    LResG2 := LJobGrand.Objects['results'];
    LHashA := LResA.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    LHashB := LResB.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    LHashC1 := LResC1.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    LHashC1Rep := LResC1Rep.Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    LHashG2 := LResG2.Arrays['outputs'].Objects[0].Strings['wav_sha256'];

    Check(LHashC1 = LHashC1Rep, 'B3 Child Gen-1 deterministic replay is bit-identical');
    Check((LHashA <> LHashB) and (LHashC1 <> LHashA) and (LHashC1 <> LHashB),
      'B3 Child Gen-1 produces distinct output from both Parent A and Parent B');
    Check((LHashG2 <> LHashA) and (LHashG2 <> LHashB) and (LHashG2 <> LHashC1),
      'B3 Grandchild Gen-2 produces distinct output from parents and Child Gen-1');

    { Fourth-review kit caveat: verify saved-style creation honors differing kit (analog_808),
      explicit standard, AND auto with exact parity between planned bars and physical_modeling.drums.kit! }
    for LKitIdx := 0 to 2 do
    begin
      case LKitIdx of
        0: LKitReqKey := 'analog_808';
        1: LKitReqKey := 'standard';
      else
        LKitReqKey := 'auto';
      end;
      LJobReq := MakeStyleGenRequest('m5-kit-' + LKitReqKey, LStyleIdA, LProjA, nil, 2026,
        LKitReqKey, 'on', 6000);
      try
        LEnq := EnqueueStudioJob(LCatalog, LJobReq);
        LEnq.Free;
      finally
        LJobReq.Free;
      end;
      RunStudioWorker(LCatalog, 'm5-kit-' + LKitReqKey, LLibDir);
      LJobKit := ReadStudioJob(LCatalog, 'm5-kit-' + LKitReqKey);
      try
        Check(LJobKit.Strings['status'] = 'completed', 'Kit parity saved-style job completed (' + LKitReqKey + ')');
        LKitPlanned := LJobKit.Objects['results'].Objects['production_graph'].Arrays['bars'].Objects[0].Get('perc_kit', '');
        LKitPhysical := LJobKit.Objects['results'].Objects['physical_modeling'].Objects['drums'].Get('kit', '');
        if LKitReqKey <> 'auto' then
          Check((LKitPlanned = LKitReqKey) and (LKitPhysical = LKitReqKey),
            Format('Kit parity explicit %s: planned=%s physical=%s', [LKitReqKey, LKitPlanned, LKitPhysical]))
        else
          Check((LKitPlanned <> '') and (LKitPlanned = LKitPhysical),
            Format('Kit parity auto: planned=%s matches physical=%s', [LKitPlanned, LKitPhysical]));
      finally
        LJobKit.Free;
      end;
    end;

    { Finding 4c: SaveStudioStyle validates kept discoveries against parent job,
      never duplicates kept_relationships into kept_behavior_bundle, and honors
      explicit keep_relationships_mode (append vs replace)! }
    begin
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-parent-a',
        'name', 'Invalid Missing Lock Style',
        'keep_relationships', TJSONArray.Create([
          TJSONObject.Create([
            'kind', 'answer_return',
            'relation_id', 'missing',
            'role', 'lead',
            'phrase_index', 99,
            'locked', True
          ])
        ])
      ]);
      LEnq := nil;
      try
        try
          LEnq := SaveStudioStyle(LCatalog, LJobReq);
          Check(False, 'Finding 4c: SaveStudioStyle must reject locked missing relation on phrase 99');
        except
          on E: Exception do
            Check((Pos('out of range', LowerCase(E.Message)) > 0) or
                  (Pos('does not exist', LowerCase(E.Message)) > 0),
              'Finding 4c: SaveStudioStyle rejects locked missing relation on phrase 99 (' + E.Message + ')');
        end;
      finally
        LEnq.Free;
        LJobReq.Free;
      end;

      { Save valid authored guidance (rest_before_answer) -> single kept_relationships, NO duplicate bundle! }
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-parent-a',
        'name', 'Child Keep Rest 1',
        'keep_relationships', TJSONArray.Create([
          TJSONObject.Create([
            'kind', 'rest_before_answer',
            'origin', 'authored_guidance',
            'role', 'harmony',
            'phrase_index', 0,
            'steps', 1,
            'weight', 6,
            'locked', False,
            'label', 'pre_rest_1'
          ])
        ])
      ]);
      LJobKit := nil;
      try
        LJobKit := SaveStudioStyle(LCatalog, LJobReq);
        Check((LJobKit.Find('kept_relationships') <> nil) and
              (LJobKit.Arrays['kept_relationships'].Count = 1) and
              (LJobKit.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'authored_guidance') and
              (LJobKit.Find('kept_behavior_bundle') = nil),
          'Finding 4c: SaveStudioStyle stores kept_relationships once with NO duplicate kept_behavior_bundle');
        LKitPlanned := LJobKit.Strings['id'];
      finally
        LJobKit.Free;
        LJobReq.Free;
      end;

      { Phase B3: Blank-ID kept_discovery (unlocked OR locked) MUST be rejected }
      for K := 0 to 1 do
      begin
        LJobReq := TJSONObject.Create([
          'format', 'pythian.studio.style.write.v1',
          'job_id', 'm5-parent-a',
          'name', 'Blank Kept Reject ' + IntToStr(K),
          'keep_relationships', TJSONArray.Create([
            TJSONObject.Create([
              'kind', 'answer_return',
              'relation_id', '',
              'role', 'lead',
              'phrase_index', -1,
              'weight', 6,
              'locked', (K = 1)
            ])
          ])
        ]);
        LEnq := nil;
        try
          LRejected := False;
          try
            LEnq := SaveStudioStyle(LCatalog, LJobReq);
          except
            on E: Exception do
              LRejected := (Pos('ambiguous', LowerCase(E.Message)) > 0) or
                           (Pos('relation_id', LowerCase(E.Message)) > 0);
          end;
          Check(LRejected, Format('Phase B3: blank-ID kept_discovery (locked=%s) is rejected', [BoolToStr(K = 1, True)]));
        finally
          LEnq.Free;
          LJobReq.Free;
        end;
      end;

      { Generate a short job from Child Keep Rest 1, then test append vs replace carry-forward! }
      LJobReq := MakeStyleGenRequest('m5-keep-carry', LKitPlanned, LProjA, nil, 2026, 'auto', 'off', 6000);
      try
        LEnq := EnqueueStudioJob(LCatalog, LJobReq);
        LEnq.Free;
      finally
        LJobReq.Free;
      end;
      RunStudioWorker(LCatalog, 'm5-keep-carry', LLibDir);

      { Default append mode carries forward pre_rest_1 AND adds pre_rest_2 }
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-keep-carry',
        'name', 'Child Keep Append',
        'keep_relationships_mode', 'append',
        'keep_relationships', TJSONArray.Create([
          TJSONObject.Create([
            'kind', 'rest_before_answer',
            'origin', 'authored_guidance',
            'role', 'bass',
            'phrase_index', 1,
            'steps', 1,
            'weight', 5,
            'locked', False,
            'label', 'pre_rest_2'
          ])
        ])
      ]);
      LJobKit := nil;
      try
        LJobKit := SaveStudioStyle(LCatalog, LJobReq);
        Check((LJobKit.Find('kept_relationships') <> nil) and
              (LJobKit.Arrays['kept_relationships'].Count = 2),
          'Finding 4c: keep_relationships_mode=append carries forward parent discovery + new entry (count=2)');
      finally
        LJobKit.Free;
        LJobReq.Free;
      end;

      { Explicit replace mode retains ONLY the newly supplied entry }
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-keep-carry',
        'name', 'Child Keep Replace',
        'keep_relationships_mode', 'replace',
        'keep_relationships', TJSONArray.Create([
          TJSONObject.Create([
            'kind', 'rest_before_answer',
            'origin', 'authored_guidance',
            'role', 'bass',
            'phrase_index', 1,
            'steps', 2,
            'weight', 7,
            'locked', False,
            'label', 'pre_rest_only'
          ])
        ])
      ]);
      LJobKit := nil;
      try
        LJobKit := SaveStudioStyle(LCatalog, LJobReq);
        Check((LJobKit.Find('kept_relationships') <> nil) and
              (LJobKit.Arrays['kept_relationships'].Count = 1) and
              (LJobKit.Arrays['kept_relationships'].Objects[0].Get('label', '') = 'pre_rest_only') and
              (LJobKit.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'authored_guidance'),
          'Finding 4c: keep_relationships_mode=replace discards parent discoveries and keeps only new entry (count=1)');
      finally
        LJobKit.Free;
        LJobReq.Free;
      end;

      { Phase B3: Reblend carry-forward + deduplication + exact origin survival }
      { Blend Child Keep Rest 1 (which carries authored_guidance pre_rest_1) with Parent B }
      LJobReq := MakeStyleGenRequest('m5-reblend-origins', LKitPlanned, LProjA,
        EncodeStudioBlend(BuildMusicBlendPlanFromDimensions(DefaultMusicBlendDimensions(50, 50), mbtWeighted, mbcKeepBase, nil),
          LStyleB.Strings['id']),
        2026, 'auto', 'off', 6000);
      try
        LEnq := EnqueueStudioJob(LCatalog, LJobReq);
        LEnq.Free;
      finally
        LJobReq.Free;
      end;
      RunStudioWorker(LCatalog, 'm5-reblend-origins', LLibDir);
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-reblend-origins',
        'name', 'Grandchild Reblend Origins'
      ]);
      LJobKit := nil;
      try
        LJobKit := SaveStudioStyle(LCatalog, LJobReq);
        Check((LJobKit.Find('kept_relationships') <> nil) and
              (LJobKit.Arrays['kept_relationships'].Count = 1) and
              (LJobKit.Arrays['kept_relationships'].Objects[0].Get('label', '') = 'pre_rest_1') and
              (LJobKit.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'authored_guidance'),
          'Phase B3: 2-parent reblend carries forward parent kept_relationships and preserves authored_guidance origin');
      finally
        LJobKit.Free;
        LJobReq.Free;
      end;

      { Phase B3: Shared-ancestor diamond reblend deduplicates identical kept_relationships }
      LJobReq := MakeStyleGenRequest('m5-reblend-diamond', LKitPlanned, LProjA,
        EncodeStudioBlend(BuildMusicBlendPlanFromDimensions(DefaultMusicBlendDimensions(50, 50), mbtWeighted, mbcKeepBase, nil),
          LKitPlanned),
        2026, 'auto', 'off', 6000);
      try
        LEnq := EnqueueStudioJob(LCatalog, LJobReq);
        LEnq.Free;
      finally
        LJobReq.Free;
      end;
      RunStudioWorker(LCatalog, 'm5-reblend-diamond', LLibDir);
      LJobReq := TJSONObject.Create([
        'format', 'pythian.studio.style.write.v1',
        'job_id', 'm5-reblend-diamond',
        'name', 'Grandchild Diamond Dedup'
      ]);
      LJobKit := nil;
      try
        LJobKit := SaveStudioStyle(LCatalog, LJobReq);
        Check((LJobKit.Find('kept_relationships') <> nil) and
              (LJobKit.Arrays['kept_relationships'].Count = 1),
          'Phase B3: diamond reblend with shared parent discovery deduplicates kept_relationships (count=1)');
      finally
        LJobKit.Free;
        LJobReq.Free;
      end;
    end;
  finally
    LStyleGrandObj.Free;
    LStyleLockedA.Free;
    LStyleFullCap.Free;
    LStyleEnr100.Free;
    LStyleEnr50.Free;
    LStyleEnr0.Free;
    LStyleOverlapDonor.Free;
    LStyleObjB.Free;
    LStyleObjA.Free;
    LListObj.Free;
    LInspB.Free;
    LInspA.Free;
    LInspGrand.Free;
    LInspChild.Free;
    LStyleGrand.Free;
    LStyleChild.Free;
    LStyleB.Free;
    LStyleA.Free;
    LJobGrand.Free;
    LJobChild1Rep.Free;
    LJobChild1.Free;
    LJobB.Free;
    LJobA.Free;
    LProjB.Free;
    LProjA.Free;
    LDisc.Free;
  end;
end;

procedure TestPhaseB3StableResolutionAndOriginTraces(const ARoot: String);
var
  LCatalog, LJobDir, LEvtPath, LRel0, LRel1: String;
  LJobObj, LResObj, LReqObj, LSavedObj, LRelObj: TJSONObject;
  LBridges: TJSONArray;
  LJsonBytes: TBytes;
  LStream: TFileStream;
  LRejected, LFoundOp, LFoundChild: Boolean;
  LBank: TLearnedMotifBank;
  LProd: TProductionPlan;
  LPhr: TPhrasePlan;
  LDirs: TCompositionDirections;
  LBun: TReplyNegotiationBundle;
  LDir: TRelationshipDirective;
  I, J, K, LNextRev: Integer;
begin
  WriteLn('=== Test 4 (Phase B3): Stable Discovery Resolution & Authored vs Kept Origin Traces ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LJobDir := IncludeTrailingPathDelimiter(LCatalog) + 'studio' + PathDelim + 'jobs' + PathDelim +
    'm5-parent-a';
  { Append a next-revision event on m5-parent-a with 2 distinct call->answer recorded_bridges }
  LJobObj := ReadStudioJob(LCatalog, 'm5-parent-a');
  LEvtPath := '';
  try
    LNextRev := LJobObj.Integers['event_revision'] + 1;
    LJobObj.Integers['event_revision'] := LNextRev;
    if LJobObj.Find('request') <> nil then LJobObj.Delete('request');
    if LJobObj.Find('cancel_requested') <> nil then LJobObj.Delete('cancel_requested');
    if LJobObj.Find('maximum_worker_seconds') <> nil then LJobObj.Delete('maximum_worker_seconds');
    LResObj := LJobObj.Objects['results'];
    LRel0 := MakeSourceRelationId(mrkCallAnswer,
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 48000, 0, 96000, 0, 8, 3);
    LRel1 := MakeSourceRelationId(mrkCallAnswer,
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 48000, 96000, 192000, 2, 10, 3);
    LBridges := TJSONArray.Create([
      TJSONObject.Create(['phrase_index', 0, 'relation_id', LRel0]),
      TJSONObject.Create(['phrase_index', 1, 'relation_id', LRel1])]);
    if LResObj.Find('recorded_bridges') <> nil then
      LResObj.Delete('recorded_bridges');
    LResObj.Add('recorded_bridges', LBridges);
    LEvtPath := LJobDir + PathDelim + Format('%.8d.event.json', [LNextRev]);
    LJsonBytes := TEncoding.UTF8.GetBytes(LJobObj.FormatJSON);
    LStream := TFileStream.Create(LEvtPath, fmCreate);
    try
      LStream.WriteBuffer(LJsonBytes[0], Length(LJsonBytes));
    finally
      LStream.Free;
    end;
  finally
    LJobObj.Free;
  end;

  { 1. Ambiguous blank-ID kept_discovery across 2 relations (phrase=-1) MUST be rejected }
  LReqObj := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', 'm5-parent-a',
    'name', 'B3 Ambiguous Reject',
    'keep_relationships', TJSONArray.Create([
      TJSONObject.Create([
        'kind', 'answer_return',
        'relation_id', '',
        'role', 'lead',
        'phrase_index', -1,
        'weight', 6,
        'locked', True
      ])
    ])
  ]);
  LSavedObj := nil;
  try
    LRejected := False;
    try
      LSavedObj := SaveStudioStyle(LCatalog, LReqObj);
    except
      on E: Exception do
        LRejected := Pos('ambiguous', LowerCase(E.Message)) > 0;
    end;
    Check(LRejected, 'B3: ambiguous blank-ID kept_discovery matching 2 relations is rejected');
  finally
    LSavedObj.Free;
    LReqObj.Free;
  end;

  { 2. Unambiguous phrase-scoped blank-ID kept_discovery (phrase=0) auto-resolves to stable LRel0 }
  LReqObj := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', 'm5-parent-a',
    'name', 'B3 Resolved Stable Discovery',
    'keep_relationships', TJSONArray.Create([
      TJSONObject.Create([
        'kind', 'answer_return',
        'relation_id', '',
        'role', 'lead',
        'phrase_index', 0,
        'weight', 6,
        'locked', False,
        'label', 'resolved_p0'
      ])
    ])
  ]);
  LSavedObj := nil;
  try
    LSavedObj := SaveStudioStyle(LCatalog, LReqObj);
    Check((LSavedObj.Find('kept_relationships') <> nil) and
          (LSavedObj.Arrays['kept_relationships'].Count = 1) and
          (LSavedObj.Arrays['kept_relationships'].Objects[0].Get('relation_id', '') = LRel0) and
          (LSavedObj.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'kept_discovery'),
      'B3: unambiguous blank-ID kept_discovery on phrase 0 resolves to concrete stable relation_id');
  finally
    LSavedObj.Free;
    LReqObj.Free;
  end;

  { 3. Explicit authored_guidance with blank relation_id saves and preserves origin=authored_guidance }
  LReqObj := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', 'm5-parent-a',
    'name', 'B3 Authored Guidance Broad',
    'keep_relationships', TJSONArray.Create([
      TJSONObject.Create([
        'kind', 'answer_return',
        'relation_id', '',
        'origin', 'authored_guidance',
        'role', 'lead',
        'phrase_index', -1,
        'weight', 6,
        'locked', False,
        'label', 'broad_authored'
      ])
    ])
  ]);
  LSavedObj := nil;
  try
    LSavedObj := SaveStudioStyle(LCatalog, LReqObj);
    Check((LSavedObj.Find('kept_relationships') <> nil) and
          (LSavedObj.Arrays['kept_relationships'].Count = 1) and
          (LSavedObj.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'authored_guidance'),
      'B3: explicit authored_guidance saves with origin=authored_guidance preserved');

    { 4. Verify contribution trace distinguishes authored_guidance (roOperatorDirection) vs
      kept_discovery (roChildDiscovery) using exact Studio load mapping }
    LBank := DefaultLearnedMotifBank;
    LBank.Valid := True;
    LBank.SourcePhraseCount := 8;
    SetLength(LBank.Motifs, 1);
    LBank.Motifs[0].Weight := 10.0;
    LBank.Motifs[0].ActiveSteps := 6;
    LBank.Motifs[0].RestSteps := 10;
    LBank.Motifs[0].DistinctPitches := 3;
    LBank.Motifs[0].ExampleCount := 1;
    LBank.Motifs[0].Examples[0].SourceId := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    LBank.Motifs[0].Examples[0].SampleRate := 48000;
    LBank.Motifs[0].Examples[0].FirstFrame := 0;
    LBank.Motifs[0].Examples[0].EndFrame := 96000;
    LBank.Motifs[0].Examples[0].ReplyLowPercent := 28;
    LBank.Motifs[0].Examples[0].ReplyLink.First := 0;
    LBank.Motifs[0].Examples[0].ReplyLink.Second := 8;
    LBank.Motifs[0].Examples[0].ReplyLink.Span := 3;
    LBank.Motifs[0].Examples[0].ReplyLink.LagFrames := 48000;
    LBank.Motifs[0].Examples[0].ReplyLink.Similarity1000 := 820;
    for I := 0 to 15 do
    begin
      LBank.Motifs[0].Action[I] := lmsRest;
      LBank.Motifs[0].SubCount[I] := 1;
      LBank.Motifs[0].SubOffsetQ[I] := 0;
    end;
    for I := 0 to 2 do
    begin
      LBank.Motifs[0].Action[I] := lmsAttack;
      LBank.Motifs[0].RelSemitone[I] := I * 2;
      LBank.Motifs[0].Accent[I] := 185;
      LBank.Motifs[0].Action[8 + I] := lmsAttack;
      LBank.Motifs[0].RelSemitone[8 + I] := I * 2;
      LBank.Motifs[0].Accent[8 + I] := 185;
      Include(LBank.Motifs[0].Examples[0].Lead.Known, I);
      Include(LBank.Motifs[0].Examples[0].Lead.BackingBreaks, I);
      Include(LBank.Motifs[0].Examples[0].Lead.Known, 8 + I);
      Include(LBank.Motifs[0].Examples[0].Lead.BackingBreaks, 8 + I);
      LBank.Motifs[0].Examples[0].Lead.Pitch[I] := 69 - I * 2;
      LBank.Motifs[0].Examples[0].Lead.Pitch[8 + I] := 69 - I * 2;
    end;

    LProd := Default(TProductionPlan);
    LProd.Enabled := True; LProd.Solved := True; LProd.BarCount := 2;
    SetLength(LProd.Bars, 2);
    LProd.Bars[0].BarIndex := 0; LProd.Bars[0].Arc := pakPulse; LProd.Bars[0].ArcToken := 'arc_pulse';
    LProd.Bars[1].BarIndex := 1; LProd.Bars[1].Arc := pakPulse; LProd.Bars[1].ArcToken := 'arc_pulse';
    LPhr := Default(TPhrasePlan);
    LPhr.Enabled := True; LPhr.Solved := True; LPhr.PhraseCount := 1;
    SetLength(LPhr.Phrases, 1);
    LPhr.Phrases[0].PhraseIndex := 0; LPhr.Phrases[0].StartBar := 0; LPhr.Phrases[0].EndBar := 1;
    LPhr.Phrases[0].Role := prLearnedMotif; LPhr.Phrases[0].Density := pcdSparseSing;
    LPhr.Phrases[0].MotifSlot := 0; LPhr.Phrases[0].SectionToken := 'sec_theme_a';

    { 4a. Reload saved authored_guidance -> must emit roOperatorDirection, NOT roChildDiscovery }
    LRelObj := LSavedObj.Arrays['kept_relationships'].Objects[0];
    LDirs := DefaultCompositionDirections;
    LDir := DefaultRelationshipDirective;
    LDir.Kind := rdkAnswerReturn;
    LDir.Strength := wcsPrefer;
    LDir.RelationId := Trim(LRelObj.Get('relation_id', ''));
    LDir.RoleName := LowerCase(Trim(LRelObj.Get('role', 'lead')));
    LDir.PhraseIndex := LRelObj.Get('phrase_index', -1);
    LDir.Weight := LRelObj.Get('weight', 6);
    LDir.Origin := LowerCase(Trim(LRelObj.Get('origin', 'kept_discovery')));
    LDir.LabelText := LRelObj.Get('label', '');
    SetLength(LDirs.RelationshipDirectives, 1);
    LDirs.RelationshipDirectives[0] := LDir;
    LBun := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank,
      DefaultLearnedProductionCorpus, nil, LDirs, 16, 2026);
    LFoundOp := False;
    LFoundChild := False;
    if (LBun.Status = nsSolved) and (Length(LBun.Decisions) > 0) then
      for J := 0 to High(LBun.Decisions[0].Trace.FinalEvaluation.Candidates) do
        if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].CandidateKey = 'linked' then
          for K := 0 to High(LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions) do
          begin
            if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions[K].Origin = roOperatorDirection then
              LFoundOp := True;
            if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions[K].Origin = roChildDiscovery then
              LFoundChild := True;
          end;
    Check(LFoundOp and (not LFoundChild),
      'B3: reloaded authored_guidance emits roOperatorDirection (NOT roChildDiscovery) in trace');

    { 4b. Reload saved kept_discovery with concrete LRel0 -> emits roChildDiscovery, NOT roOperatorDirection }
    LDir.RelationId := LRel0;
    LDir.Origin := 'kept_discovery';
    LDirs.RelationshipDirectives[0] := LDir;
    LBun := NegotiatePhraseArrangementReplies(0, LProd, LPhr, LBank,
      DefaultLearnedProductionCorpus, nil, LDirs, 16, 2026);
    LFoundOp := False;
    LFoundChild := False;
    if (LBun.Status = nsSolved) and (Length(LBun.Decisions) > 0) then
      for J := 0 to High(LBun.Decisions[0].Trace.FinalEvaluation.Candidates) do
        if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].CandidateKey = 'linked' then
          for K := 0 to High(LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions) do
          begin
            if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions[K].Origin = roOperatorDirection then
              LFoundOp := True;
            if LBun.Decisions[0].Trace.FinalEvaluation.Candidates[J].Contributions[K].Origin = roChildDiscovery then
              LFoundChild := True;
          end;
    Check(LFoundChild and (not LFoundOp),
      'B3: reloaded kept_discovery with stable relation_id emits roChildDiscovery (NOT roOperatorDirection) in trace');
  finally
    LSavedObj.Free;
    LReqObj.Free;
  end;
end;

var
  LRoot: String;
begin
  if ParamCount >= 1 then
    LRoot := ParamStr(1)
  else
  begin
    Randomize;
    LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_m5_childstyle_' +
      IntToStr(GetProcessID) + '_' + IntToStr(Random(999999));
  end;
  ForceDirectories(LRoot);

  TestB1IdentityVsEnrichmentSweep;
  TestB1GraphEnrichmentIndependence;
  TestB2ConflictSeparation;
  TestB2B3GenealogyAndDeduplication(LRoot);
  TestPhaseB3StableResolutionAndOriginTraces(LRoot);

  WriteLn(Format('=== MILESTONE 5 CHILD-STYLE SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
