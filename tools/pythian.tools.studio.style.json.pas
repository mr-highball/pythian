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

unit pythian.tools.studio.style.json;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.acoustic.profile,
  pythian.wfc.style.learner;

function EncodeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): TJSONObject;
function DecodeLearnedProductionCorpus(const AValue: TJSONData): TLearnedProductionCorpus;
function EncodeLearnedMotifBank(const ABank: TLearnedMotifBank): TJSONObject;
function DecodeLearnedMotifBank(const AValue: TJSONData): TLearnedMotifBank;
function EncodeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): TJSONObject;
function DecodeLearnedOrchestrationCorpus(const AValue: TJSONData): TLearnedOrchestrationCorpus;
function EncodeLearnedStyleGraph(const AStyle: TLearnedStyleGraph): TJSONObject;
function DecodeLearnedStyleGraph(const AValue: TJSONData): TLearnedStyleGraph;

{ Loads a completed Studio job's learned style graphs (ProductionCorpus,
  MotifBank & AcousticProfile) as a Style Graph Donor for cross-song style
  transfer and weighted blending. }
function LoadJobLearnedStyleGraph(const ACatalogRoot, AJobId: String;
  out ADonorLabel: String): TLearnedStyleGraph;

implementation

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.music.observations,
  pythian.instrument.fingerprint,
  pythian.percussion,
  pythian.tools.studio.jobs,
  pythian.tools.studio.sounds;

function R4(const V: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 10000.0) / 10000.0;
end;

function R3(const V: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 1000.0) / 1000.0;
end;

function EncodeVoiceTimbreVec(const AVec: TTimbreVector): TJSONArray;
begin
  Result := TJSONArray.Create;
  if not AVec.Valid then Exit;
  Result.Add(R3(AVec.Centroid01));
  Result.Add(R3(AVec.Spread01));
  Result.Add(R3(AVec.Flatness01));
  Result.Add(R3(AVec.OddHarmonic01));
  Result.Add(R3(AVec.HighHarmRoll01));
  Result.Add(R3(AVec.FormantF101));
  Result.Add(R3(AVec.FormantF201));
  Result.Add(R3(AVec.Inharmonicity01));
  Result.Add(R3(AVec.AttackSharp01));
  Result.Add(R3(AVec.SustainRatio01));
  Result.Add(R3(AVec.ModDepth01));
  Result.Add(R3(AVec.Grit01));
  Result.Add(R3(AVec.EnergyRms));
end;

function DecodeVoiceTimbreVec(const AData: TJSONData): TTimbreVector;
var
  LArr: TJSONArray;
begin
  Result := DefaultTimbreVector;
  if (AData = nil) or (AData.JSONType <> jtArray) then Exit;
  LArr := TJSONArray(AData);
  if LArr.Count < 12 then Exit;
  Result.Valid := True;
  Result.Centroid01 := LArr[0].AsFloat;
  Result.Spread01 := LArr[1].AsFloat;
  Result.Flatness01 := LArr[2].AsFloat;
  Result.OddHarmonic01 := LArr[3].AsFloat;
  Result.HighHarmRoll01 := LArr[4].AsFloat;
  Result.FormantF101 := LArr[5].AsFloat;
  Result.FormantF201 := LArr[6].AsFloat;
  Result.Inharmonicity01 := LArr[7].AsFloat;
  Result.AttackSharp01 := LArr[8].AsFloat;
  Result.SustainRatio01 := LArr[9].AsFloat;
  Result.ModDepth01 := LArr[10].AsFloat;
  Result.Grit01 := LArr[11].AsFloat;
  if LArr.Count >= 13 then Result.EnergyRms := LArr[12].AsFloat
  else Result.EnergyRms := 0.08;
  ValidateTimbreVector(Result);
end;

function EncodeDoubleVec(const AVec: array of Double): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AVec) do
    Result.Add(R4(AVec[I]));
end;

function EncodeDoubleMat(const AMat: array of Double; const ARows, ACols: Integer): TJSONArray;
var
  R, C: Integer;
  LRow: TJSONArray;
begin
  Result := TJSONArray.Create;
  for R := 0 to ARows - 1 do
  begin
    LRow := TJSONArray.Create;
    for C := 0 to ACols - 1 do
      LRow.Add(R4(AMat[R * ACols + C]));
    Result.Add(LRow);
  end;
end;

function EncodeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): TJSONObject;
var
  R, C: Integer;
  LFlatArcTrans: array[0..StyleArcCount * StyleArcCount - 1] of Double;
  LFlatArcTex: array[0..StyleArcCount * StyleTexCount - 1] of Double;
  LFlatTexTrans: array[0..StyleTexCount * StyleTexCount - 1] of Double;
  LFlatFeelTrans: array[0..StyleFeelCount * StyleFeelCount - 1] of Double;
  LFlatArcFeel: array[0..StyleArcCount * StyleFeelCount - 1] of Double;
  LFlatTexFeel: array[0..StyleTexCount * StyleFeelCount - 1] of Double;
  LFlatFxTrans: array[0..StyleFxCount * StyleFxCount - 1] of Double;
  LFlatArcFx: array[0..StyleArcCount * StyleFxCount - 1] of Double;
  LFlatTexFx: array[0..StyleTexCount * StyleFxCount - 1] of Double;
  LFlatDrumProb: array[0..23] of Double;
  LFlatDrumVel: array[0..23] of Double;
  LFlatDrumGhost: array[0..23] of Double;
  LFlatBeatPhase: array[0..35] of Double;
  LPatsArr, LStepsArr, LStepRow: TJSONArray;
  LPatObj: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-production.v1');
  Result.Add('valid', ACorpus.Valid);
  Result.Add('version', ACorpus.Version);
  Result.Add('policy', ACorpus.Policy);
  Result.Add('source_bar_count', ACorpus.SourceBarCount);
  Result.Add('source_clip_count', ACorpus.SourceClipCount);
  Result.Add('origin_summary', ACorpus.OriginSummary);
  Result.Add('summary', SummarizeLearnedProductionCorpus(ACorpus));
  if not ACorpus.Valid then Exit;

  Result.Add('arc_weights', EncodeDoubleVec(ACorpus.ArcWeights));
  Result.Add('tex_weights', EncodeDoubleVec(ACorpus.TexWeights));
  for R := 0 to StyleArcCount - 1 do
  begin
    for C := 0 to StyleArcCount - 1 do
      LFlatArcTrans[R * StyleArcCount + C] := ACorpus.ArcTrans[R, C];
    for C := 0 to StyleTexCount - 1 do
      LFlatArcTex[R * StyleTexCount + C] := ACorpus.ArcTexCooccur[R, C];
  end;
  for R := 0 to StyleTexCount - 1 do
    for C := 0 to StyleTexCount - 1 do
      LFlatTexTrans[R * StyleTexCount + C] := ACorpus.TexTrans[R, C];

  Result.Add('arc_trans', EncodeDoubleMat(LFlatArcTrans, StyleArcCount, StyleArcCount));
  Result.Add('arc_tex_cooccur', EncodeDoubleMat(LFlatArcTex, StyleArcCount, StyleTexCount));
  Result.Add('tex_trans', EncodeDoubleMat(LFlatTexTrans, StyleTexCount, StyleTexCount));
  Result.Add('avg_bass_attacks', R4(ACorpus.AvgBassAttacks));
  Result.Add('avg_chord_attacks', R4(ACorpus.AvgChordAttacks));
  Result.Add('avg_chord_polyphony', R4(ACorpus.AvgChordPolyphony));
  Result.Add('avg_lead_attacks', R4(ACorpus.AvgLeadAttacks));
  Result.Add('avg_drum_hits', R4(ACorpus.AvgDrumHits));
  Result.Add('avg_dynamic_spread', R4(ACorpus.AvgDynamicSpread));
  Result.Add('has_learned_tempo_feel', ACorpus.HasLearnedTempoFeel);
  if ACorpus.HasLearnedTempoFeel then
  begin
    Result.Add('feel_weights', EncodeDoubleVec(ACorpus.FeelWeights));
    for R := 0 to StyleFeelCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatFeelTrans[R * StyleFeelCount + C] := ACorpus.FeelTrans[R, C];
    for R := 0 to StyleArcCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatArcFeel[R * StyleFeelCount + C] := ACorpus.ArcFeelCooccur[R, C];
    for R := 0 to StyleTexCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatTexFeel[R * StyleFeelCount + C] := ACorpus.TexFeelCooccur[R, C];
    Result.Add('feel_trans', EncodeDoubleMat(LFlatFeelTrans, StyleFeelCount, StyleFeelCount));
    Result.Add('arc_feel_cooccur', EncodeDoubleMat(LFlatArcFeel, StyleArcCount, StyleFeelCount));
    Result.Add('tex_feel_cooccur', EncodeDoubleMat(LFlatTexFeel, StyleTexCount, StyleFeelCount));
    Result.Add('tempo_spread_ratio', R4(ACorpus.TempoSpreadRatio));
    Result.Add('within_song_tempo_spread', R4(ACorpus.WithinSongTempoSpread));
    Result.Add('feel_dwell_bars', R4(ACorpus.FeelDwellBars));
    Result.Add('observed_min_tempo_ratio', R4(ACorpus.ObservedMinTempoRatio));
    Result.Add('observed_max_tempo_ratio', R4(ACorpus.ObservedMaxTempoRatio));
  end;
  Result.Add('chord_extension_ratio', R4(ACorpus.ChordExtensionRatio01));
  Result.Add('sidechain_pump', R4(ACorpus.SidechainPump01));
  Result.Add('has_learned_groove', ACorpus.HasLearnedGroove);
  if ACorpus.HasLearnedGroove then
  begin
    for R := 0 to 2 do
      for C := 0 to 7 do
      begin
        LFlatDrumProb[R * 8 + C] := ACorpus.DrumStepProb[R, C];
        LFlatDrumVel[R * 8 + C] := ACorpus.DrumStepVel[R, C];
        LFlatDrumGhost[R * 8 + C] := ACorpus.DrumGhostProb[R, C];
      end;
    Result.Add('drum_step_prob', EncodeDoubleMat(LFlatDrumProb, 3, 8));
    Result.Add('drum_step_vel', EncodeDoubleMat(LFlatDrumVel, 3, 8));
    Result.Add('drum_ghost_prob', EncodeDoubleMat(LFlatDrumGhost, 3, 8));
    Result.Add('drum_bar_density', EncodeDoubleVec(ACorpus.DrumBarDensity));
    Result.Add('bass_step_prob', EncodeDoubleVec(ACorpus.BassStepProb));
    Result.Add('chord_step_prob', EncodeDoubleVec(ACorpus.ChordStepProb));
    if Length(ACorpus.DrumPatterns) > 0 then
    begin
      LPatsArr := TJSONArray.Create;
      for I := 0 to High(ACorpus.DrumPatterns) do
      begin
        LPatObj := TJSONObject.Create;
        LStepsArr := TJSONArray.Create;
        for R := 0 to 2 do
        begin
          LStepRow := TJSONArray.Create;
          for C := 0 to 7 do
            LStepRow.Add(ACorpus.DrumPatterns[I].Steps[R, C]);
          LStepsArr.Add(LStepRow);
        end;
        LPatObj.Add('steps', LStepsArr);
        if ACorpus.DrumPatterns[I].HasBassPocket then
        begin
          LStepRow := TJSONArray.Create;
          for C := 0 to 7 do
            LStepRow.Add(ACorpus.DrumPatterns[I].BassSteps[C]);
          LPatObj.Add('bass_steps', LStepRow);
        end;
        LPatObj.Add('is_fill', ACorpus.DrumPatterns[I].IsFill);
        LPatObj.Add('energy', R4(ACorpus.DrumPatterns[I].Energy01));
        LPatObj.Add('weight', R4(ACorpus.DrumPatterns[I].Weight));
        LPatObj.Add('hit_count', ACorpus.DrumPatterns[I].HitCount);
        LPatsArr.Add(LPatObj);
      end;
      Result.Add('drum_patterns', LPatsArr);
    end;
  end;
  Result.Add('has_learned_fx_space', ACorpus.HasLearnedFxSpace);
  if ACorpus.HasLearnedFxSpace then
  begin
    Result.Add('fx_weights', EncodeDoubleVec(ACorpus.FxWeights));
    for R := 0 to StyleFxCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatFxTrans[R * StyleFxCount + C] := ACorpus.FxTrans[R, C];
    for R := 0 to StyleArcCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatArcFx[R * StyleFxCount + C] := ACorpus.ArcFxCooccur[R, C];
    for R := 0 to StyleTexCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatTexFx[R * StyleFxCount + C] := ACorpus.TexFxCooccur[R, C];
    Result.Add('fx_trans', EncodeDoubleMat(LFlatFxTrans, StyleFxCount, StyleFxCount));
    Result.Add('arc_fx_cooccur', EncodeDoubleMat(LFlatArcFx, StyleArcCount, StyleFxCount));
    Result.Add('tex_fx_cooccur', EncodeDoubleMat(LFlatTexFx, StyleTexCount, StyleFxCount));
    Result.Add('observed_echo_beat_ratio', R4(ACorpus.ObservedEchoBeatRatio));
    Result.Add('observed_key_bloom', R4(ACorpus.ObservedKeyBloom01));
    Result.Add('observed_mod_depth', R4(ACorpus.ObservedModDepth01));
  end;
  Result.Add('has_beat_phase', ACorpus.HasBeatPhase);
  if ACorpus.HasBeatPhase then
  begin
    for R := 0 to 2 do
      for C := 0 to 11 do
        LFlatBeatPhase[R * 12 + C] := ACorpus.BeatPhaseProb[R, C];
    Result.Add('beat_phase_prob', EncodeDoubleMat(LFlatBeatPhase, 3, 12));
    Result.Add('learned_pulse_subdiv', ACorpus.LearnedPulseSubdiv);
    Result.Add('learned_triplet_feel', R4(ACorpus.LearnedTripletFeel01));
    Result.Add('learned_syncopation', R4(ACorpus.LearnedSyncopation01));
    Result.Add('learned_gallop_feel', R4(ACorpus.LearnedGallopFeel01));
    Result.Add('learned_rhythmic_rest', R4(ACorpus.LearnedRhythmicRest01));
    Result.Add('learned_meter_numerator', ACorpus.LearnedMeterNumerator);
    Result.Add('learned_meter_confidence', R4(ACorpus.LearnedMeterConfidence01));
  end;
end;

function DecodeLearnedProductionCorpus(const AValue: TJSONData): TLearnedProductionCorpus;
var
  LObj, LPatObj: TJSONObject;
  LArr, LRow, LStepsArr, LStepRow: TJSONArray;
  R, C, I, LPatCount: Integer;
  LDensSum: Double;
begin
  Result := DefaultLearnedProductionCorpus;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', StyleLearnerVersion);
  Result.Policy := LObj.Get('policy', StyleLearnerPolicy);
  Result.SourceBarCount := Max(0, LObj.Get('source_bar_count', 0));
  Result.SourceClipCount := Max(1, LObj.Get('source_clip_count', 1));
  Result.OriginSummary := LObj.Get('origin_summary', '');

  if (LObj.Find('arc_weights') <> nil) and (LObj.Find('arc_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_weights'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      Result.ArcWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('tex_weights') <> nil) and (LObj.Find('tex_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_weights'];
    for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      Result.TexWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('arc_trans') <> nil) and (LObj.Find('arc_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_trans'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleArcCount - 1, LRow.Count - 1) do
          Result.ArcTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;
  if (LObj.Find('arc_tex_cooccur') <> nil) and (LObj.Find('arc_tex_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_tex_cooccur'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleTexCount - 1, LRow.Count - 1) do
          Result.ArcTexCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;
  if (LObj.Find('tex_trans') <> nil) and (LObj.Find('tex_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_trans'];
    for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleTexCount - 1, LRow.Count - 1) do
          Result.TexTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;

  Result.AvgBassAttacks := Max(0.0, LObj.Get('avg_bass_attacks', 0.0));
  Result.AvgChordAttacks := Max(0.0, LObj.Get('avg_chord_attacks', 0.0));
  Result.AvgChordPolyphony := Max(0.0, LObj.Get('avg_chord_polyphony', 0.0));
  Result.AvgLeadAttacks := Max(0.0, LObj.Get('avg_lead_attacks', 0.0));
  Result.AvgDrumHits := Max(0.0, LObj.Get('avg_drum_hits', 0.0));
  Result.AvgDynamicSpread := Max(0.0, LObj.Get('avg_dynamic_spread', 0.0));
  Result.HasLearnedTempoFeel := LObj.Get('has_learned_tempo_feel', False);
  if Result.HasLearnedTempoFeel then
  begin
    if (LObj.Find('feel_weights') <> nil) and (LObj.Find('feel_weights').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['feel_weights'];
      for R := 0 to Min(StyleFeelCount - 1, LArr.Count - 1) do
        Result.FeelWeights[R] := Max(0.0, LArr[R].AsFloat);
    end;
    if (LObj.Find('feel_trans') <> nil) and (LObj.Find('feel_trans').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['feel_trans'];
      for R := 0 to Min(StyleFeelCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.FeelTrans[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('arc_feel_cooccur') <> nil) and (LObj.Find('arc_feel_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['arc_feel_cooccur'];
      for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.ArcFeelCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('tex_feel_cooccur') <> nil) and (LObj.Find('tex_feel_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['tex_feel_cooccur'];
      for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.TexFeelCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    Result.TempoSpreadRatio := Max(0.0, Min(0.25, LObj.Get('tempo_spread_ratio', 0.0)));
    Result.WithinSongTempoSpread := Max(0.0, Min(0.25, LObj.Get('within_song_tempo_spread', Result.TempoSpreadRatio)));
    Result.FeelDwellBars := Max(1.0, Min(128.0, LObj.Get('feel_dwell_bars', 4.0)));
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LObj.Get('observed_min_tempo_ratio', 1.0)));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LObj.Get('observed_max_tempo_ratio', 1.0)));
  end;
  Result.ChordExtensionRatio01 := Max(0.0, Min(1.0, LObj.Get('chord_extension_ratio', 0.0)));
  Result.SidechainPump01 := Max(0.0, Min(1.0, LObj.Get('sidechain_pump', 0.0)));
  Result.HasLearnedGroove := LObj.Get('has_learned_groove', False);
  if Result.HasLearnedGroove then
  begin
    if (LObj.Find('drum_step_prob') <> nil) and (LObj.Find('drum_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_step_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumStepProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('drum_step_vel') <> nil) and (LObj.Find('drum_step_vel').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_step_vel'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumStepVel[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('bass_step_prob') <> nil) and (LObj.Find('bass_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['bass_step_prob'];
      for C := 0 to Min(7, LArr.Count - 1) do
        Result.BassStepProb[C] := Max(0.0, Min(1.0, LArr[C].AsFloat));
    end;
    if (LObj.Find('chord_step_prob') <> nil) and (LObj.Find('chord_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['chord_step_prob'];
      for C := 0 to Min(7, LArr.Count - 1) do
        Result.ChordStepProb[C] := Max(0.0, Min(1.0, LArr[C].AsFloat));
    end;
    if (LObj.Find('drum_ghost_prob') <> nil) and (LObj.Find('drum_ghost_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_ghost_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumGhostProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('drum_bar_density') <> nil) and (LObj.Find('drum_bar_density').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_bar_density'];
      for R := 0 to Min(2, LArr.Count - 1) do
        Result.DrumBarDensity[R] := Max(0.0, Min(8.0, LArr[R].AsFloat));
    end
    else
    begin
      { Legacy .pysg backward compatibility: derive exact DrumBarDensity from DrumStepProb }
      for R := 0 to 2 do
      begin
        LDensSum := 0.0;
        for C := 0 to 7 do
          LDensSum := LDensSum + Result.DrumStepProb[R, C];
        Result.DrumBarDensity[R] := Max(0.0, Min(8.0, LDensSum));
      end;
    end;
    if (LObj.Find('drum_patterns') <> nil) and (LObj.Find('drum_patterns').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_patterns'];
      LPatCount := Min(MaximumLearnedDrumPatterns, LArr.Count);
      SetLength(Result.DrumPatterns, LPatCount);
      for I := 0 to LPatCount - 1 do
      begin
        Result.DrumPatterns[I] := Default(TLearnedDrumPattern);
        if LArr[I].JSONType <> jtObject then Continue;
        LPatObj := LArr.Objects[I];
        if (LPatObj.Find('steps') <> nil) and (LPatObj.Find('steps').JSONType = jtArray) then
        begin
          LStepsArr := LPatObj.Arrays['steps'];
          for R := 0 to Min(2, LStepsArr.Count - 1) do
            if LStepsArr[R].JSONType = jtArray then
            begin
              LStepRow := TJSONArray(LStepsArr[R]);
              for C := 0 to Min(7, LStepRow.Count - 1) do
                Result.DrumPatterns[I].Steps[R, C] := Byte(Max(0, Min(127, LStepRow.Integers[C])));
            end;
        end;
        if (LPatObj.Find('bass_steps') <> nil) and (LPatObj.Find('bass_steps').JSONType = jtArray) then
        begin
          LStepRow := LPatObj.Arrays['bass_steps'];
          Result.DrumPatterns[I].HasBassPocket := True;
          for C := 0 to Min(7, LStepRow.Count - 1) do
            Result.DrumPatterns[I].BassSteps[C] := Byte(Max(0, Min(254, LStepRow.Integers[C])));
        end;
        Result.DrumPatterns[I].IsFill := LPatObj.Get('is_fill', False);
        Result.DrumPatterns[I].Energy01 := Max(0.0, Min(1.0, LPatObj.Get('energy', 0.5)));
        Result.DrumPatterns[I].Weight := Max(0.0, LPatObj.Get('weight', 0.0));
        Result.DrumPatterns[I].HitCount := Byte(Max(0, Min(24, LPatObj.Get('hit_count', 0))));
      end;
    end;
  end;
  Result.HasLearnedFxSpace := LObj.Get('has_learned_fx_space', False);
  if Result.HasLearnedFxSpace then
  begin
    if (LObj.Find('fx_weights') <> nil) and (LObj.Find('fx_weights').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['fx_weights'];
      for R := 0 to Min(StyleFxCount - 1, LArr.Count - 1) do
        Result.FxWeights[R] := Max(0.0, LArr[R].AsFloat);
    end;
    if (LObj.Find('fx_trans') <> nil) and (LObj.Find('fx_trans').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['fx_trans'];
      for R := 0 to Min(StyleFxCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.FxTrans[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('arc_fx_cooccur') <> nil) and (LObj.Find('arc_fx_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['arc_fx_cooccur'];
      for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.ArcFxCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('tex_fx_cooccur') <> nil) and (LObj.Find('tex_fx_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['tex_fx_cooccur'];
      for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.TexFxCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    Result.ObservedEchoBeatRatio := Max(0.25, Min(2.0, LObj.Get('observed_echo_beat_ratio', 0.75)));
    Result.ObservedKeyBloom01 := Max(0.0, Min(1.0, LObj.Get('observed_key_bloom', 0.0)));
    Result.ObservedModDepth01 := Max(0.0, Min(1.0, LObj.Get('observed_mod_depth', 0.0)));
  end;
  Result.HasBeatPhase := LObj.Get('has_beat_phase', False);
  if Result.HasBeatPhase then
  begin
    if (LObj.Find('beat_phase_prob') <> nil) and (LObj.Find('beat_phase_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['beat_phase_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(11, LRow.Count - 1) do
            Result.BeatPhaseProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    R := LObj.Get('learned_pulse_subdiv', 2);
    if R in [1, 2, 3, 4, 6] then Result.LearnedPulseSubdiv := R else Result.LearnedPulseSubdiv := 2;
    Result.LearnedTripletFeel01 := Max(0.0, Min(1.0, LObj.Get('learned_triplet_feel', 0.0)));
    Result.LearnedSyncopation01 := Max(0.0, Min(1.0, LObj.Get('learned_syncopation', 0.18)));
    Result.LearnedGallopFeel01 := Max(0.0, Min(1.0, LObj.Get('learned_gallop_feel', 0.0)));
    Result.LearnedRhythmicRest01 := Max(0.0, Min(1.0, LObj.Get('learned_rhythmic_rest', 0.15)));
    Result.LearnedMeterNumerator := Max(2, Min(7, LObj.Get('learned_meter_numerator', 4)));
    Result.LearnedMeterConfidence01 := Max(0.0, Min(1.0, LObj.Get('learned_meter_confidence', 0.0)));
  end;
end;

function EncodeLearnedMotifBank(const ABank: TLearnedMotifBank): TJSONObject;
var
  LMotifsArr, LPrevArr, LActArr, LRelArr, LAccArr: TJSONArray;
  LSubCntArr, LSubOffArr, LSubD1Arr, LSubD2Arr, LExprArr: TJSONArray;
  LMObj: TJSONObject;
  I, S, R, C: Integer;
  LHasSub: Boolean;
  LFlatRoleTrans: array[0..StyleRoleCount * StyleRoleCount - 1] of Double;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-motifs.v1');
  Result.Add('valid', ABank.Valid);
  Result.Add('version', ABank.Version);
  Result.Add('policy', ABank.Policy);
  Result.Add('source_phrase_count', ABank.SourcePhraseCount);
  Result.Add('motif_count', Length(ABank.Motifs));
  Result.Add('origin_summary', ABank.OriginSummary);
  Result.Add('summary', SummarizeLearnedMotifBank(ABank));
  if not ABank.Valid then Exit;

  if ABank.MeanPhraseSteps > 0.0 then Result.Add('mean_phrase_steps', R4(ABank.MeanPhraseSteps));
  if ABank.MeanBreathSteps > 0.0 then Result.Add('mean_breath_steps', R4(ABank.MeanBreathSteps));
  if ABank.StrongBeatOnsetRatio > 0.0 then Result.Add('strong_beat_onset_ratio', R4(ABank.StrongBeatOnsetRatio));
  if ABank.CadenceToneRatio > 0.0 then Result.Add('cadence_tone_ratio', R4(ABank.CadenceToneRatio));
  if ABank.SubBeatRunRatio > 0.0 then Result.Add('sub_beat_run_ratio', R4(ABank.SubBeatRunRatio));
  if ABank.OffBeatEntryRatio > 0.0 then Result.Add('off_beat_entry_ratio', R4(ABank.OffBeatEntryRatio));
  if ABank.DynamicContourSpan > 0.0 then Result.Add('dynamic_contour_span', R4(ABank.DynamicContourSpan));
  Result.Add('role_weights', EncodeDoubleVec(ABank.RoleWeights));
  Result.Add('density_weights', EncodeDoubleVec(ABank.DensityWeights));
  for R := 0 to StyleRoleCount - 1 do
    for C := 0 to StyleRoleCount - 1 do
      LFlatRoleTrans[R * StyleRoleCount + C] := ABank.RoleTrans[R, C];
  Result.Add('role_trans', EncodeDoubleMat(LFlatRoleTrans, StyleRoleCount, StyleRoleCount));

  LMotifsArr := TJSONArray.Create;
  LPrevArr := TJSONArray.Create;
  for I := 0 to High(ABank.Motifs) do
  begin
    LMObj := TJSONObject.Create;
    LActArr := TJSONArray.Create;
    LRelArr := TJSONArray.Create;
    LAccArr := TJSONArray.Create;
    for S := 0 to 15 do
    begin
      LActArr.Add(Ord(ABank.Motifs[I].Action[S]));
      LRelArr.Add(ABank.Motifs[I].RelSemitone[S]);
      LAccArr.Add(ABank.Motifs[I].Accent[S]);
    end;
    LMObj.Add('actions', LActArr);
    LMObj.Add('rel_semitones', LRelArr);
    LMObj.Add('accents', LAccArr);
    LHasSub := False;
    for S := 0 to 15 do
      if (ABank.Motifs[I].SubCount[S] >= 2) or (ABank.Motifs[I].SubOffsetQ[S] > 0) or
         (ABank.Motifs[I].ExprFlags[S] <> 0) then
      begin
        LHasSub := True;
        Break;
      end;
    if LHasSub then
    begin
      LSubCntArr := TJSONArray.Create;
      LSubOffArr := TJSONArray.Create;
      LSubD1Arr := TJSONArray.Create;
      LSubD2Arr := TJSONArray.Create;
      LExprArr := TJSONArray.Create;
      for S := 0 to 15 do
      begin
        LSubCntArr.Add(ABank.Motifs[I].SubCount[S]);
        LSubOffArr.Add(ABank.Motifs[I].SubOffsetQ[S]);
        LSubD1Arr.Add(ABank.Motifs[I].SubDelta1[S]);
        LSubD2Arr.Add(ABank.Motifs[I].SubDelta2[S]);
        LExprArr.Add(ABank.Motifs[I].ExprFlags[S]);
      end;
      LMObj.Add('sub_counts', LSubCntArr);
      LMObj.Add('sub_offsets', LSubOffArr);
      LMObj.Add('sub_delta1', LSubD1Arr);
      LMObj.Add('sub_delta2', LSubD2Arr);
      LMObj.Add('expr_flags', LExprArr);
    end;
    LMObj.Add('active_steps', ABank.Motifs[I].ActiveSteps);
    LMObj.Add('rest_steps', ABank.Motifs[I].RestSteps);
    LMObj.Add('distinct_pitches', ABank.Motifs[I].DistinctPitches);
    LMObj.Add('mean_interval', R4(ABank.Motifs[I].MeanInterval));
    LMObj.Add('weight', R4(ABank.Motifs[I].Weight));
    LMObj.Add('source_tag', ABank.Motifs[I].SourceTag);
    LMObj.Add('preview', SummarizeMotifItem(ABank.Motifs[I]));
    LMotifsArr.Add(LMObj);
    LPrevArr.Add(SummarizeMotifItem(ABank.Motifs[I]));
  end;
  Result.Add('motifs', LMotifsArr);
  Result.Add('motifs_preview', LPrevArr);
end;

function DecodeLearnedMotifBank(const AValue: TJSONData): TLearnedMotifBank;
var
  LObj, LMObj: TJSONObject;
  LArr, LRow, LActArr, LRelArr, LAccArr: TJSONArray;
  I, S, R, C, LCount: Integer;
begin
  Result := DefaultLearnedMotifBank;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', StyleLearnerVersion);
  Result.Policy := LObj.Get('policy', StyleLearnerPolicy);
  Result.SourcePhraseCount := Max(0, LObj.Get('source_phrase_count', 0));
  Result.OriginSummary := LObj.Get('origin_summary', '');
  Result.MeanPhraseSteps := Max(0.0, Min(16.0, LObj.Get('mean_phrase_steps', 0.0)));
  Result.MeanBreathSteps := Max(0.0, Min(16.0, LObj.Get('mean_breath_steps', 0.0)));
  Result.StrongBeatOnsetRatio := Max(0.0, Min(1.0, LObj.Get('strong_beat_onset_ratio', 0.0)));
  Result.CadenceToneRatio := Max(0.0, Min(1.0, LObj.Get('cadence_tone_ratio', 0.0)));
  Result.SubBeatRunRatio := Max(0.0, Min(1.0, LObj.Get('sub_beat_run_ratio', 0.0)));
  Result.OffBeatEntryRatio := Max(0.0, Min(1.0, LObj.Get('off_beat_entry_ratio', 0.0)));
  Result.DynamicContourSpan := Max(0.0, Min(1.0, LObj.Get('dynamic_contour_span', 0.0)));

  if (LObj.Find('role_weights') <> nil) and (LObj.Find('role_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['role_weights'];
    for R := 0 to Min(StyleRoleCount - 1, LArr.Count - 1) do
      Result.RoleWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('density_weights') <> nil) and (LObj.Find('density_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['density_weights'];
    for R := 0 to Min(StyleDensCount - 1, LArr.Count - 1) do
      Result.DensityWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('role_trans') <> nil) and (LObj.Find('role_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['role_trans'];
    for R := 0 to Min(StyleRoleCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleRoleCount - 1, LRow.Count - 1) do
          Result.RoleTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;

  if (LObj.Find('motifs') <> nil) and (LObj.Find('motifs').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['motifs'];
    LCount := Min(MaximumLearnedMotifs, LArr.Count);
    SetLength(Result.Motifs, LCount);
    for I := 0 to LCount - 1 do
    begin
      Result.Motifs[I] := Default(TLearnedMotifItem);
      if LArr[I].JSONType <> jtObject then Continue;
      LMObj := LArr.Objects[I];
      if (LMObj.Find('actions') <> nil) and (LMObj.Find('actions').JSONType = jtArray) then
      begin
        LActArr := LMObj.Arrays['actions'];
        for S := 0 to Min(15, LActArr.Count - 1) do
          Result.Motifs[I].Action[S] := TLearnedMotifStepAction(Max(0, Min(2, LActArr.Integers[S])));
      end;
      if (LMObj.Find('rel_semitones') <> nil) and (LMObj.Find('rel_semitones').JSONType = jtArray) then
      begin
        LRelArr := LMObj.Arrays['rel_semitones'];
        for S := 0 to Min(15, LRelArr.Count - 1) do
          Result.Motifs[I].RelSemitone[S] := Max(-12, Min(24, LRelArr.Integers[S]));
      end;
      if (LMObj.Find('accents') <> nil) and (LMObj.Find('accents').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['accents'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].Accent[S] := Byte(Max(0, Min(127, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_counts') <> nil) and (LMObj.Find('sub_counts').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_counts'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubCount[S] := Byte(Max(0, Min(3, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_offsets') <> nil) and (LMObj.Find('sub_offsets').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_offsets'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubOffsetQ[S] := Byte(Max(0, Min(3, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_delta1') <> nil) and (LMObj.Find('sub_delta1').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_delta1'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubDelta1[S] := ShortInt(Max(-12, Min(12, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_delta2') <> nil) and (LMObj.Find('sub_delta2').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_delta2'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubDelta2[S] := ShortInt(Max(-12, Min(12, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('expr_flags') <> nil) and (LMObj.Find('expr_flags').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['expr_flags'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].ExprFlags[S] := Byte(Max(0, Min(255, LAccArr.Integers[S])));
      end;
      Result.Motifs[I].ActiveSteps := Byte(Max(0, Min(16, LMObj.Get('active_steps', 0))));
      Result.Motifs[I].RestSteps := Byte(Max(0, Min(16, LMObj.Get('rest_steps', 0))));
      Result.Motifs[I].DistinctPitches := Byte(Max(0, Min(16, LMObj.Get('distinct_pitches', 0))));
      Result.Motifs[I].MeanInterval := Max(0.0, LMObj.Get('mean_interval', 0.0));
      Result.Motifs[I].Weight := Max(0.001, LMObj.Get('weight', 0.1));
      Result.Motifs[I].SourceTag := LMObj.Get('source_tag', Result.OriginSummary);
    end;
  end;
end;

function EncodeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): TJSONObject;
var
  LVoicesArr, LArcAuxArr, LTexAuxArr, LKitTransArr, LAuxTransArr, LRow: TJSONArray;
  LVObj: TJSONObject;
  I, J, N: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-orchestration.v1');
  Result.Add('valid', ACorpus.Valid);
  Result.Add('version', ACorpus.Version);
  Result.Add('source_window_count', ACorpus.SourceWindowCount);
  Result.Add('origin_summary', ACorpus.OriginSummary);
  Result.Add('summary', SummarizeLearnedOrchestrationCorpus(ACorpus));
  N := Length(ACorpus.Voices);
  if (not ACorpus.Valid) or (N = 0) then Exit;

  LVoicesArr := TJSONArray.Create;
  for I := 0 to N - 1 do
  begin
    LVObj := TJSONObject.Create;
    LVObj.Add('id', ACorpus.Voices[I].InstrumentId);
    LVObj.Add('weight', R4(ACorpus.Voices[I].ObservedWeight));
    LVObj.Add('authored', ACorpus.Voices[I].AuthoredBoost);
    if ACorpus.Voices[I].BassTimbre.Valid then
      LVObj.Add('bass_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].BassTimbre));
    if ACorpus.Voices[I].HarmTimbre.Valid then
      LVObj.Add('harm_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].HarmTimbre));
    if ACorpus.Voices[I].LeadTimbre.Valid then
      LVObj.Add('lead_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].LeadTimbre));
    LVoicesArr.Add(LVObj);
  end;
  Result.Add('voices', LVoicesArr);
  Result.Add('bass_weights', EncodeDoubleVec(ACorpus.BassWeights));
  Result.Add('harm_weights', EncodeDoubleVec(ACorpus.HarmWeights));
  Result.Add('lead_weights', EncodeDoubleVec(ACorpus.LeadWeights));
  Result.Add('kit_weights', EncodeDoubleVec(ACorpus.KitWeights));
  Result.Add('aux_weights', EncodeDoubleVec(ACorpus.AuxWeights));
  Result.Add('bass_harm_cooccur', EncodeDoubleMat(ACorpus.BassHarmCooccur, N, N));
  Result.Add('harm_lead_cooccur', EncodeDoubleMat(ACorpus.HarmLeadCooccur, N, N));
  Result.Add('harm_kit_cooccur', EncodeDoubleMat(ACorpus.HarmKitCooccur, N, OrchestrationKitCount));
  Result.Add('arc_lead_cooccur', EncodeDoubleMat(ACorpus.ArcLeadCooccur, StyleArcCount, N));
  Result.Add('bass_trans', EncodeDoubleMat(ACorpus.BassTrans, N, N));
  Result.Add('harm_trans', EncodeDoubleMat(ACorpus.HarmTrans, N, N));
  Result.Add('lead_trans', EncodeDoubleMat(ACorpus.LeadTrans, N, N));

  LArcAuxArr := TJSONArray.Create;
  for I := 0 to StyleArcCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.ArcAuxCooccur[I, J]));
    LArcAuxArr.Add(LRow);
  end;
  Result.Add('arc_aux_cooccur', LArcAuxArr);

  LTexAuxArr := TJSONArray.Create;
  for I := 0 to StyleTexCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.TexAuxCooccur[I, J]));
    LTexAuxArr.Add(LRow);
  end;
  Result.Add('tex_aux_cooccur', LTexAuxArr);

  LKitTransArr := TJSONArray.Create;
  for I := 0 to OrchestrationKitCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationKitCount - 1 do LRow.Add(R4(ACorpus.KitTrans[I, J]));
    LKitTransArr.Add(LRow);
  end;
  Result.Add('kit_trans', LKitTransArr);

  LAuxTransArr := TJSONArray.Create;
  for I := 0 to OrchestrationAuxCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.AuxTrans[I, J]));
    LAuxTransArr.Add(LRow);
  end;
  Result.Add('aux_trans', LAuxTransArr);
end;

function DecodeLearnedOrchestrationCorpus(const AValue: TJSONData): TLearnedOrchestrationCorpus;
var
  LObj, LVObj: TJSONObject;
  LArr, LRow: TJSONArray;
  I, J, N: Integer;
  procedure ReadFlat(const AKey: String; var ADest: array of Double; const ARows, ACols: Integer);
  var
    LA, LR: TJSONArray;
    R, C: Integer;
  begin
    if (LObj.Find(AKey) = nil) or (LObj.Find(AKey).JSONType <> jtArray) then Exit;
    LA := LObj.Arrays[AKey];
    for R := 0 to Min(ARows - 1, LA.Count - 1) do
      if LA[R].JSONType = jtArray then
      begin
        LR := TJSONArray(LA[R]);
        for C := 0 to Min(ACols - 1, LR.Count - 1) do
          ADest[R * ACols + C] := Max(0.0, LR[C].AsFloat);
      end;
  end;
  procedure ReadVec(const AKey: String; var ADest: array of Double);
  var
    LA: TJSONArray;
    X: Integer;
  begin
    if (LObj.Find(AKey) = nil) or (LObj.Find(AKey).JSONType <> jtArray) then Exit;
    LA := LObj.Arrays[AKey];
    for X := 0 to Min(High(ADest), LA.Count - 1) do
      ADest[X] := Max(0.0, LA[X].AsFloat);
  end;
begin
  Result := DefaultLearnedOrchestrationCorpus;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;
  if (LObj.Find('voices') = nil) or (LObj.Find('voices').JSONType <> jtArray) then Exit;
  LArr := LObj.Arrays['voices'];
  N := Min(MaximumOrchestrationVoices, LArr.Count);
  if N <= 0 then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', OrchestrationCorpusVersion);
  Result.SourceWindowCount := Max(1, LObj.Get('source_window_count', 1));
  Result.OriginSummary := LObj.Get('origin_summary', '');

  SetLength(Result.Voices, N);
  SetLength(Result.BassWeights, N);
  SetLength(Result.HarmWeights, N);
  SetLength(Result.LeadWeights, N);
  SetLength(Result.BassHarmCooccur, N * N);
  SetLength(Result.HarmLeadCooccur, N * N);
  SetLength(Result.HarmKitCooccur, N * OrchestrationKitCount);
  SetLength(Result.ArcLeadCooccur, StyleArcCount * N);
  SetLength(Result.BassTrans, N * N);
  SetLength(Result.HarmTrans, N * N);
  SetLength(Result.LeadTrans, N * N);

  for I := 0 to N - 1 do
  begin
    Result.Voices[I] := Default(TOrchestrationVoiceEntry);
    Result.Voices[I].BassTimbre := DefaultTimbreVector;
    Result.Voices[I].HarmTimbre := DefaultTimbreVector;
    Result.Voices[I].LeadTimbre := DefaultTimbreVector;
    if LArr[I].JSONType = jtObject then
    begin
      LVObj := LArr.Objects[I];
      Result.Voices[I].InstrumentId := Trim(LVObj.Get('id', ''));
      Result.Voices[I].ObservedWeight := Max(0.0, LVObj.Get('weight', 0.0));
      Result.Voices[I].AuthoredBoost := LVObj.Get('authored', False);
      if LVObj.Find('bass_timbre') <> nil then
        Result.Voices[I].BassTimbre := DecodeVoiceTimbreVec(LVObj.Find('bass_timbre'));
      if LVObj.Find('harm_timbre') <> nil then
        Result.Voices[I].HarmTimbre := DecodeVoiceTimbreVec(LVObj.Find('harm_timbre'));
      if LVObj.Find('lead_timbre') <> nil then
        Result.Voices[I].LeadTimbre := DecodeVoiceTimbreVec(LVObj.Find('lead_timbre'));
    end;
  end;

  ReadVec('bass_weights', Result.BassWeights);
  ReadVec('harm_weights', Result.HarmWeights);
  ReadVec('lead_weights', Result.LeadWeights);
  ReadVec('kit_weights', Result.KitWeights);
  ReadVec('aux_weights', Result.AuxWeights);
  ReadFlat('bass_harm_cooccur', Result.BassHarmCooccur, N, N);
  ReadFlat('harm_lead_cooccur', Result.HarmLeadCooccur, N, N);
  ReadFlat('harm_kit_cooccur', Result.HarmKitCooccur, N, OrchestrationKitCount);
  ReadFlat('arc_lead_cooccur', Result.ArcLeadCooccur, StyleArcCount, N);
  ReadFlat('bass_trans', Result.BassTrans, N, N);
  ReadFlat('harm_trans', Result.HarmTrans, N, N);
  ReadFlat('lead_trans', Result.LeadTrans, N, N);

  if (LObj.Find('arc_aux_cooccur') <> nil) and (LObj.Find('arc_aux_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_aux_cooccur'];
    for I := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.ArcAuxCooccur[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('tex_aux_cooccur') <> nil) and (LObj.Find('tex_aux_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_aux_cooccur'];
    for I := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.TexAuxCooccur[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('kit_trans') <> nil) and (LObj.Find('kit_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['kit_trans'];
    for I := 0 to Min(OrchestrationKitCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationKitCount - 1, LRow.Count - 1) do
          Result.KitTrans[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('aux_trans') <> nil) and (LObj.Find('aux_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['aux_trans'];
    for I := 0 to Min(OrchestrationAuxCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.AuxTrans[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
end;

function EncodeLearnedStyleGraph(const AStyle: TLearnedStyleGraph): TJSONObject;
var
  I: Integer;
  LArchArr: TJSONArray;
  LArchObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-style-graph.v1');
  Result.Add('valid', AStyle.Valid);
  Result.Add('donor_label', AStyle.DonorLabel);
  if AStyle.SelectedArchetypeId <> '' then
    Result.Add('selected_archetype_id', AStyle.SelectedArchetypeId);
  if AStyle.SelectedArchetypeTempoUs > 0 then
    Result.Add('selected_archetype_tempo_us', AStyle.SelectedArchetypeTempoUs);
  if AStyle.Profile.Valid then
    Result.Add('acoustic_profile', EncodeStudioAcousticProfile(AStyle.Profile));
  Result.Add('production_corpus', EncodeLearnedProductionCorpus(AStyle.ProductionCorpus));
  Result.Add('motif_bank', EncodeLearnedMotifBank(AStyle.MotifBank));
  if AStyle.OrchestrationCorpus.Valid then
    Result.Add('orchestration_corpus', EncodeLearnedOrchestrationCorpus(AStyle.OrchestrationCorpus));
  if (AStyle.VocalMode <> vmInclude) or AStyle.HasVocalTrack or AStyle.VocalMotifBank.Valid then
  begin
    Result.Add('vocal_mode', VocalModeToString(AStyle.VocalMode));
    Result.Add('has_vocal_track', AStyle.HasVocalTrack);
    Result.Add('vocal_mono_fallback', AStyle.VocalMonoFallback);
    Result.Add('vocal_presence', R4(AStyle.VocalPresence01));
    if AStyle.VocalMotifBank.Valid then
      Result.Add('vocal_motif_bank', EncodeLearnedMotifBank(AStyle.VocalMotifBank));
  end;
  if Length(AStyle.Archetypes) > 0 then
  begin
    LArchArr := TJSONArray.Create;
    for I := 0 to High(AStyle.Archetypes) do
    begin
      LArchObj := TJSONObject.Create;
      LArchObj.Add('archetype_id', AStyle.Archetypes[I].ArchetypeId);
      LArchObj.Add('label', AStyle.Archetypes[I].LabelText);
      LArchObj.Add('weight', R4(AStyle.Archetypes[I].Weight));
      LArchObj.Add('segment_count', AStyle.Archetypes[I].SegmentCount);
      LArchObj.Add('bar_count', AStyle.Archetypes[I].BarCount);
      LArchObj.Add('median_tempo_us', AStyle.Archetypes[I].MedianTempoUs);
      LArchObj.Add('within_song_tempo_spread', R4(AStyle.Archetypes[I].WithinSongTempoSpread));
      if AStyle.Archetypes[I].Profile.Valid then
        LArchObj.Add('acoustic_profile', EncodeStudioAcousticProfile(AStyle.Archetypes[I].Profile));
      LArchObj.Add('production_corpus', EncodeLearnedProductionCorpus(AStyle.Archetypes[I].ProductionCorpus));
      LArchObj.Add('motif_bank', EncodeLearnedMotifBank(AStyle.Archetypes[I].MotifBank));
      if AStyle.Archetypes[I].OrchestrationCorpus.Valid then
        LArchObj.Add('orchestration_corpus', EncodeLearnedOrchestrationCorpus(AStyle.Archetypes[I].OrchestrationCorpus));
      LArchArr.Add(LArchObj);
    end;
    Result.Add('archetypes', LArchArr);
  end;
end;

function DecodeLearnedStyleGraph(const AValue: TJSONData): TLearnedStyleGraph;
var
  LObj, LArchObj: TJSONObject;
  LArchArr: TJSONArray;
  I, LArchCnt: Integer;
begin
  Result := DefaultLearnedStyleGraph;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  Result.DonorLabel := LObj.Get('donor_label', '');
  Result.SelectedArchetypeId := LObj.Get('selected_archetype_id', '');
  Result.SelectedArchetypeTempoUs := Max(0, LObj.Get('selected_archetype_tempo_us', 0));
  if LObj.Find('acoustic_profile') <> nil then
    Result.Profile := DecodeStudioAcousticProfile(LObj.Find('acoustic_profile'));
  if LObj.Find('production_corpus') <> nil then
    Result.ProductionCorpus := DecodeLearnedProductionCorpus(LObj.Find('production_corpus'));
  if LObj.Find('motif_bank') <> nil then
    Result.MotifBank := DecodeLearnedMotifBank(LObj.Find('motif_bank'));
  if LObj.Find('orchestration_corpus') <> nil then
    Result.OrchestrationCorpus := DecodeLearnedOrchestrationCorpus(LObj.Find('orchestration_corpus'));
  if LObj.Find('vocal_mode') <> nil then
    Result.VocalMode := StringToVocalMode(LObj.Get('vocal_mode', 'include'));
  Result.HasVocalTrack := LObj.Get('has_vocal_track', False);
  Result.VocalMonoFallback := LObj.Get('vocal_mono_fallback', False);
  Result.VocalPresence01 := Max(0.0, Min(1.0, LObj.Get('vocal_presence', 0.0)));
  if LObj.Find('vocal_motif_bank') <> nil then
    Result.VocalMotifBank := DecodeLearnedMotifBank(LObj.Find('vocal_motif_bank'));
  if Result.VocalMotifBank.Valid then
    Result.HasVocalTrack := True;
  if (LObj.Find('archetypes') <> nil) and (LObj.Find('archetypes').JSONType = jtArray) then
  begin
    LArchArr := LObj.Arrays['archetypes'];
    LArchCnt := Min(MaximumSongArchetypes, LArchArr.Count);
    SetLength(Result.Archetypes, LArchCnt);
    for I := 0 to LArchCnt - 1 do
    begin
      Result.Archetypes[I] := DefaultLearnedSongArchetype;
      if LArchArr[I].JSONType <> jtObject then Continue;
      LArchObj := LArchArr.Objects[I];
      Result.Archetypes[I].ArchetypeId := LArchObj.Get('archetype_id', 'arch-' + IntToStr(I + 1));
      Result.Archetypes[I].LabelText := LArchObj.Get('label', '');
      Result.Archetypes[I].Weight := Max(0.0, Min(1.0, LArchObj.Get('weight', 1.0)));
      Result.Archetypes[I].SegmentCount := Max(0, LArchObj.Get('segment_count', 1));
      Result.Archetypes[I].BarCount := Max(0, LArchObj.Get('bar_count', 0));
      Result.Archetypes[I].MedianTempoUs := Max(100000, Min(2000000, LArchObj.Get('median_tempo_us', 500000)));
      Result.Archetypes[I].WithinSongTempoSpread := Max(0.0, Min(0.25, LArchObj.Get('within_song_tempo_spread', 0.0)));
      if LArchObj.Find('acoustic_profile') <> nil then
        Result.Archetypes[I].Profile := DecodeStudioAcousticProfile(LArchObj.Find('acoustic_profile'));
      if LArchObj.Find('production_corpus') <> nil then
        Result.Archetypes[I].ProductionCorpus := DecodeLearnedProductionCorpus(LArchObj.Find('production_corpus'));
      if LArchObj.Find('motif_bank') <> nil then
        Result.Archetypes[I].MotifBank := DecodeLearnedMotifBank(LArchObj.Find('motif_bank'));
      if LArchObj.Find('orchestration_corpus') <> nil then
        Result.Archetypes[I].OrchestrationCorpus := DecodeLearnedOrchestrationCorpus(LArchObj.Find('orchestration_corpus'));
    end;
  end;
  Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
    Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
end;

function LoadJobLearnedStyleGraph(const ACatalogRoot, AJobId: String;
  out ADonorLabel: String): TLearnedStyleGraph;
var
  LJob, LRes, LPl: TJSONObject;
  LTag, LTitle: String;
  LAud: TJSONArray;
begin
  Result := DefaultLearnedStyleGraph;
  ADonorLabel := AJobId;
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    if (LJob = nil) or (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
      raise EAudio.Create('Style donor job has no completed results: ' + AJobId);
    LRes := LJob.Objects['results'];

    // Derive clean donor display label from playlist source title & tag
    LTag := '';
    LTitle := '';
    if (LRes.Find('playlist_learning') <> nil) and (LRes.Find('playlist_learning').JSONType = jtObject) then
    begin
      LPl := LRes.Objects['playlist_learning'];
      if (LPl.Find('audio_sources') <> nil) and (LPl.Find('audio_sources').JSONType = jtArray) then
      begin
        LAud := LPl.Arrays['audio_sources'];
        if (LAud.Count > 0) and (LAud[0].JSONType = jtObject) and
           (LAud.Objects[0].Find('playlist_item') <> nil) and
           (LAud.Objects[0].Find('playlist_item').JSONType = jtObject) then
        begin
          LTitle := Trim(LAud.Objects[0].Objects['playlist_item'].Get('title', ''));
          if (LAud.Objects[0].Objects['playlist_item'].Find('classifications') <> nil) and
             (LAud.Objects[0].Objects['playlist_item'].Arrays['classifications'].Count > 0) then
            LTag := Trim(LAud.Objects[0].Objects['playlist_item'].Arrays['classifications'].Strings[0]);
        end;
      end;
    end;
    if (LTag <> '') and (LTitle <> '') then
      ADonorLabel := LTag + ' (' + ExtractFileName(StringReplace(LTitle, '/', PathDelim, [rfReplaceAll])) + ')'
    else if LTag <> '' then
      ADonorLabel := LTag
    else if LTitle <> '' then
      ADonorLabel := ExtractFileName(StringReplace(LTitle, '/', PathDelim, [rfReplaceAll]))
    else
      ADonorLabel := Copy(AJobId, 1, 14);

    // 1. Primary path: load saved learned_style directly
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style').JSONType = jtObject) then
      Result := DecodeLearnedStyleGraph(LRes.Find('learned_style'))
    else if (LRes.Find('playlist_learning') <> nil) and
            (LRes.Objects['playlist_learning'].Find('learned_style') <> nil) then
      Result := DecodeLearnedStyleGraph(LRes.Objects['playlist_learning'].Find('learned_style'));

    // 2. Load acoustic_profile if not already inside learned_style
    if not Result.Profile.Valid then
    begin
      if LRes.Find('acoustic_profile') <> nil then
        Result.Profile := DecodeStudioAcousticProfile(LRes.Find('acoustic_profile'))
      else if (LRes.Find('playlist_learning') <> nil) and
              (LRes.Objects['playlist_learning'].Find('acoustic_profile') <> nil) then
        Result.Profile := DecodeStudioAcousticProfile(LRes.Objects['playlist_learning'].Find('acoustic_profile'));
    end;

    if Result.DonorLabel = '' then Result.DonorLabel := ADonorLabel;
    if Result.ProductionCorpus.Valid and (Result.ProductionCorpus.OriginSummary = '') then
      Result.ProductionCorpus.OriginSummary := ADonorLabel;
    if Result.MotifBank.Valid and (Result.MotifBank.OriginSummary = '') then
      Result.MotifBank.OriginSummary := ADonorLabel;
    if Result.OrchestrationCorpus.Valid and (Result.OrchestrationCorpus.OriginSummary = '') then
      Result.OrchestrationCorpus.OriginSummary := ADonorLabel;

    // 3. Backward-compatible bootstrap for legacy saved jobs lacking orchestration_corpus
    if not Result.OrchestrationCorpus.Valid then
    begin
      if (LRes.Find('sound_recipes') <> nil) and (LRes.Find('sound_recipes').JSONType = jtArray) and
         (LRes.Arrays['sound_recipes'].Count >= 3) then
      begin
        Result.OrchestrationCorpus := MakeAuthoredOrchestrationCorpus(
          LRes.Arrays['sound_recipes'].Objects[0].Get('id', 'sub-bass'),
          LRes.Arrays['sound_recipes'].Objects[1].Get('id', 'electric-piano'),
          LRes.Arrays['sound_recipes'].Objects[2].Get('id', 'soft-lead'),
          pcRichStudio, oakNone, ADonorLabel);
      end
      else if Result.Profile.Valid then
        Result.OrchestrationCorpus := LearnOrchestrationCorpusFromWindows(
          [Result.Profile], [Result.ProductionCorpus], [1.0], [0], ADonorLabel);
    end;

    Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
      Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
    if not Result.Valid then
      raise EAudio.Create('Style donor job has no usable style graph or acoustic profile: ' + AJobId);
  finally
    LJob.Free;
  end;
end;

end.
