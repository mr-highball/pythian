(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.relationship.trace;

{$mode delphi}
{$H+}

{ Strictly read-only saved Studio job relationship opportunity tracer (Stage R1).
  Reuses:
  - TraceLiveChapterReplyOpportunities (pythian.wfc.relationship.trace)
  - QueryMotifReplyEligibility (pythian.wfc.hook)
  - DecodeLearnedMotifBank (pythian.tools.studio.style.json)
  - OpenStudioDecisionJournal / TMusicDecisionReader (pythian.music.decisions)
  - OpenStudioInstrumentalAudio / TWaveFrameReader (pythian.wave.stream)

  Never modifies any job directory, never fabricates missing fields, and never
  alters solver decisions or RNG state. }

interface

uses
  fpjson,
  pythian.music.relationships,
  pythian.wfc.production,
  pythian.wfc.phrase;

type
  TBarFrameRange = record
    StartFrame: Int64;
    EndFrame: Int64;
    Valid: Boolean;
  end;
  TBarFrameRanges = array of TBarFrameRange;

function DecodeProductionFromJSON(const AProdObj: TJSONObject;
  out ABarRanges: TBarFrameRanges; out ABaseBpm: Double): TProductionPlan;
function DecodePhraseFromJSON(const APhraseObj: TJSONObject): TPhrasePlan;

{ Traces all supported call->answer relationship opportunities in a saved Studio
  instrumental job from saved production/phrase plans through the performed
  decision journal and dry Lead vs Mix WAV RMS obscuration audit. }
function TraceStudioJobRelationships(const ACatalogRoot, AJobId: String;
  const APhraseFilter: Integer = -1): TRelationshipTraceReport;

implementation

uses
  Classes,
  SysUtils,
  Math,
  pythian.audio,
  pythian.chord,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.music.proposal,
  pythian.music.decisions,
  pythian.wfc.style.learner,
  pythian.wfc.hook,
  pythian.wfc.relationship.trace,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.style.json;

const
  CMinRmsFloor = 1.0e-9;
  CLeadSilenceDb = -55.0;
  CLeadObscuredMarginDb = 18.0;

function ComputeWaveWindowRmsDb(const AStream: TStream;
  const AStartFrame, AEndFrame: Int64; out ARmsDb: Double): Boolean;
var
  LReader: TWaveFrameReader;
  LStartF, LEndF, LRem, LTotalSamples: Int64;
  LCh, LReq, LGot, F, C: Integer;
  LSamples: TAudioSamples;
  LSumSq, LS, LRms: Double;
begin
  Result := False;
  ARmsDb := -120.0;
  if (AStream = nil) or (AEndFrame <= AStartFrame) then Exit;
  LReader := TWaveFrameReader.Create(AStream);
  try
    LCh := Max(1, LReader.Channels);
    LStartF := Max(Int64(0), AStartFrame);
    LEndF := Min(LReader.FrameCount, AEndFrame);
    if LEndF <= LStartF then Exit;
    LReader.SeekFrame(LStartF);
    LRem := LEndF - LStartF;
    LSumSq := 0.0;
    LTotalSamples := 0;
    while LRem > 0 do
    begin
      LReq := Integer(Min(Int64(4096), LRem));
      LSamples := LReader.ReadFrames(LReq);
      LGot := Length(LSamples) div LCh;
      if LGot <= 0 then Break;
      for F := 0 to LGot - 1 do
        for C := 0 to LCh - 1 do
        begin
          LS := LSamples[F * LCh + C];
          LSumSq := LSumSq + LS * LS;
        end;
      Inc(LTotalSamples, Int64(LGot) * Int64(LCh));
      Dec(LRem, LGot);
    end;
    if LTotalSamples <= 0 then Exit;
    LRms := Sqrt(LSumSq / (LTotalSamples * 1.0));
    ARmsDb := 20.0 * Log10(Max(CMinRmsFloor, LRms));
    Result := True;
  finally
    LReader.Free;
  end;
end;

function ReadDecisionChunksFromJournal(const ACatalogRoot: String;
  const AReceipt: TJSONObject): TMusicDecisionChunks;
var
  LStream: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LCount, LCap: Integer;
begin
  Result := nil;
  LStream := OpenStudioDecisionJournal(ACatalogRoot, AReceipt);
  try
    LReader := TMusicDecisionReader.Create(LStream);
    try
      LCount := 0;
      LCap := 0;
      while LReader.TryNext(LChunk) do
      begin
        if LCount >= LCap then
        begin
          if LCap = 0 then LCap := 16 else LCap := LCap * 2;
          SetLength(Result, LCap);
        end;
        Result[LCount] := LChunk;
        Inc(LCount);
      end;
      SetLength(Result, LCount);
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;
end;

function StepSpanToFrames(const ABarRanges: TBarFrameRanges;
  const APhraseIdx, AStepStart, ASpan, ASampleRate: Integer;
  const ADefaultStepSec: Double;
  out AStartFrame, AEndFrame: Int64): Boolean;
var
  LB1, LB2, LS1, LS2: Integer;
  LStepFrames: Int64;
begin
  Result := False;
  AStartFrame := 0;
  AEndFrame := 0;
  if ASpan <= 0 then Exit;
  LB1 := APhraseIdx * 2 + (AStepStart div 8);
  LS1 := AStepStart mod 8;
  LB2 := APhraseIdx * 2 + ((AStepStart + ASpan - 1) div 8);
  LS2 := ((AStepStart + ASpan - 1) mod 8) + 1;
  if (LB1 >= 0) and (LB1 <= High(ABarRanges)) and ABarRanges[LB1].Valid and
     (LB2 >= 0) and (LB2 <= High(ABarRanges)) and ABarRanges[LB2].Valid then
  begin
    AStartFrame := ABarRanges[LB1].StartFrame +
      ((ABarRanges[LB1].EndFrame - ABarRanges[LB1].StartFrame) * LS1) div 8;
    AEndFrame := ABarRanges[LB2].StartFrame +
      ((ABarRanges[LB2].EndFrame - ABarRanges[LB2].StartFrame) * LS2) div 8;
    Result := AEndFrame > AStartFrame;
  end
  else if (ASampleRate > 0) and (ADefaultStepSec > 0.0) then
  begin
    LStepFrames := Round(ADefaultStepSec * ASampleRate);
    AStartFrame := Int64(APhraseIdx * 16 + AStepStart) * LStepFrames;
    AEndFrame := AStartFrame + Int64(ASpan) * LStepFrames;
    Result := AEndFrame > AStartFrame;
  end;
end;

procedure CollectPerformedWindowLead(const AChunks: TMusicDecisionChunks;
  const AStartFrame, AEndFrame: Int64;
  out AAttackCount: Integer; out APitches: TRelationshipIntArray);
var
  CI, I, LCount, LCap, LPitch: Integer;
  LCur, LNext: Int64;
begin
  AAttackCount := 0;
  APitches := nil;
  LCount := 0;
  LCap := 0;
  for CI := 0 to High(AChunks) do
  begin
    LCur := AChunks[CI].StartFrame;
    for I := 0 to High(AChunks[CI].Cells) do
    begin
      LNext := LCur + AChunks[CI].Cells[I].FrameCount;
      { Count only attacks whose onset starts strictly inside [AStartFrame, AEndFrame)
        so carry-over events from an adjacent left cell are never double-counted. }
      if (LCur >= AStartFrame) and (LCur < AEndFrame) then
      begin
        if (Length(AChunks[CI].Cells[I].Parts) > 2) and
           (AChunks[CI].Cells[I].Parts[2].Action = caAttack) then
        begin
          Inc(AAttackCount);
          if Length(AChunks[CI].Cells[I].Parts[2].Tones) > 0 then
            LPitch := AChunks[CI].Cells[I].Parts[2].Tones[0].Pitch
          else
            LPitch := -1;
          if LCount >= LCap then
          begin
            if LCap = 0 then LCap := 8 else LCap := LCap * 2;
            SetLength(APitches, LCap);
          end;
          APitches[LCount] := LPitch;
          Inc(LCount);
        end;
      end;
      LCur := LNext;
    end;
  end;
  SetLength(APitches, LCount);
end;

function DecodeProductionFromJSON(const AProdObj: TJSONObject;
  out ABarRanges: TBarFrameRanges; out ABaseBpm: Double): TProductionPlan;
var
  LBars: TJSONArray;
  LBarObj: TJSONObject;
  I: Integer;
  LSec: TProductionSectionKind;
  LArc: TProductionArcKind;
  LTex: TProductionTextureKind;
  LFeel: TProductionTempoFeelKind;
  LFx: TProductionFxSpaceKind;
  LDrumPh: TProductionDrumPhraseRole;
  LGroove: TProductionGroovePatternKind;
  LVoic: TProductionVoicingRole;
  LBass: TProductionBassStyle;
  LArp: TProductionArpStyle;
  LGtr: TProductionGuitarStyle;
  LS: String;
  LAnyOrch: Boolean;
begin
  Result := Default(TProductionPlan);
  ABarRanges := nil;
  ABaseBpm := 0.0;
  if AProdObj = nil then Exit;
  Result.Enabled := AProdObj.Get('enabled', False);
  Result.Solved := AProdObj.Get('solved', False);
  ABaseBpm := AProdObj.Get('base_bpm', 0.0);
  if (AProdObj.Find('bars') = nil) or not (AProdObj.Find('bars') is TJSONArray) then Exit;
  LBars := AProdObj.Arrays['bars'];
  SetLength(Result.Bars, LBars.Count);
  SetLength(ABarRanges, LBars.Count);
  Result.BarCount := LBars.Count;
  LAnyOrch := False;
  for I := 0 to LBars.Count - 1 do
  begin
    Result.Bars[I] := Default(TProductionBarPlan);
    ABarRanges[I] := Default(TBarFrameRange);
    if not (LBars.Items[I] is TJSONObject) then Continue;
    LBarObj := LBars.Objects[I];
    Result.Bars[I].BarIndex := LBarObj.Get('bar', I);
    LS := LBarObj.Get('section', '');
    Result.Bars[I].SectionToken := LS;
    if TryParseProductionSectionToken(LS, LSec) then
      Result.Bars[I].Section := LSec;
    Result.Bars[I].SectionBlockIdx := LBarObj.Get('section_block', 0);
    Result.Bars[I].BarInSection := LBarObj.Get('bar_in_section', 0);

    LS := LBarObj.Get('arc', '');
    if TryParseProductionArcToken(LS, LArc) then
      Result.Bars[I].Arc := LArc
    else
      Result.Bars[I].Arc := pakPulse;
    Result.Bars[I].ArcToken := ProductionArcToken(Result.Bars[I].Arc);

    LS := LBarObj.Get('texture', '');
    if TryParseProductionTextureToken(LS, LTex) then
      Result.Bars[I].Texture := LTex;
    Result.Bars[I].TextureToken := ProductionTextureToken(Result.Bars[I].Texture);

    LS := LBarObj.Get('feel', '');
    if TryParseProductionFeelToken(LS, LFeel) then
      Result.Bars[I].Feel := LFeel;
    Result.Bars[I].FeelToken := ProductionFeelToken(Result.Bars[I].Feel);

    LS := LBarObj.Get('fx', '');
    if TryParseProductionFxSpaceToken(LS, LFx) then
      Result.Bars[I].FxSpace := LFx;
    Result.Bars[I].FxSpaceToken := ProductionFxSpaceToken(Result.Bars[I].FxSpace);

    Result.Bars[I].TempoScaleStart := LBarObj.Get('tempo_scale_start', 1.0);
    Result.Bars[I].TempoScaleEnd := LBarObj.Get('tempo_scale_end', 1.0);
    if Result.Bars[I].TempoScaleStart <= 0.0 then Result.Bars[I].TempoScaleStart := 1.0;
    if Result.Bars[I].TempoScaleEnd <= 0.0 then Result.Bars[I].TempoScaleEnd := 1.0;

    LS := LowerCase(Trim(LBarObj.Get('bass', '')));
    for LBass := Low(TProductionBassStyle) to High(TProductionBassStyle) do
      if ProductionBassStyleName(LBass) = LS then
      begin
        Result.Bars[I].BassStyle := LBass;
        Break;
      end;
    LS := LowerCase(Trim(LBarObj.Get('arp', '')));
    for LArp := Low(TProductionArpStyle) to High(TProductionArpStyle) do
      if ProductionArpStyleName(LArp) = LS then
      begin
        Result.Bars[I].ArpStyle := LArp;
        Break;
      end;
    LS := LowerCase(Trim(LBarObj.Get('guitar', '')));
    for LGtr := Low(TProductionGuitarStyle) to High(TProductionGuitarStyle) do
      if ProductionGuitarStyleName(LGtr) = LS then
      begin
        Result.Bars[I].GuitarStyle := LGtr;
        Break;
      end;

    Result.Bars[I].DynamicPercent := LBarObj.Get('dyn_pct', 100);
    Result.Bars[I].DrumDensityPercent := LBarObj.Get('drum_pct', 100);
    Result.Bars[I].MeasuredKitOnly := LBarObj.Get('measured_kit_only', False);

    LS := LBarObj.Get('drum_phrase', '');
    if TryParseProductionDrumPhraseToken(LS, LDrumPh) then
      Result.Bars[I].DrumPhrase := LDrumPh;
    Result.Bars[I].DrumPhraseToken := ProductionDrumPhraseToken(Result.Bars[I].DrumPhrase);

    LS := LBarObj.Get('groove_pattern', '');
    if TryParseProductionGroovePatternToken(LS, LGroove) then
      Result.Bars[I].GroovePattern := LGroove;
    Result.Bars[I].GroovePatternToken := ProductionGroovePatternToken(Result.Bars[I].GroovePattern);
    Result.Bars[I].GroovePatternIndex := LBarObj.Get('groove_pattern_index', -1);

    LS := LBarObj.Get('voicing_role', '');
    if TryParseProductionVoicingToken(LS, LVoic) then
      Result.Bars[I].Voicing := LVoic;
    Result.Bars[I].VoicingToken := ProductionVoicingToken(Result.Bars[I].Voicing);

    Result.Bars[I].BassInstId := LBarObj.Get('orch_bass', '');
    Result.Bars[I].HarmInstId := LBarObj.Get('orch_harmony', '');
    Result.Bars[I].LeadInstId := LBarObj.Get('orch_lead', '');
    Result.Bars[I].PercToken := LBarObj.Get('orch_perc', '');
    if (Result.Bars[I].BassInstId <> '') or (Result.Bars[I].HarmInstId <> '') or
       (Result.Bars[I].LeadInstId <> '') then
      LAnyOrch := True;

    Result.Bars[I].Pinned := LBarObj.Get('pinned', False);
    ABarRanges[I].StartFrame := LBarObj.Get('start_frame', Int64(-1));
    ABarRanges[I].EndFrame := LBarObj.Get('end_frame', Int64(-1));
    ABarRanges[I].Valid := (ABarRanges[I].StartFrame >= 0) and
      (ABarRanges[I].EndFrame > ABarRanges[I].StartFrame);
    if (ABaseBpm <= 0.0) and (LBarObj.Get('bar_bpm', 0.0) > 0.0) then
      ABaseBpm := LBarObj.Get('bar_bpm', 0.0);
  end;
  Result.OrchestrationEnabled := LAnyOrch;
end;

function DecodePhraseFromJSON(const APhraseObj: TJSONObject): TPhrasePlan;
var
  LArr, LStepsArr: TJSONArray;
  LPObj, LRepObj, LHaObj: TJSONObject;
  I, K, LStep: Integer;
  LRole: TPhraseRoleKind;
  LDens: TPhraseContourDensity;
  LReg: TPhraseRegisterArc;
  LCad: TPhraseCadenceKind;
  LChoice: String;

  procedure ReadStepSet(const AObj: TJSONObject; const AKey: String; out ASteps: THookSteps);
  var
    J, LS: Integer;
    LSA: TJSONArray;
  begin
    ASteps := [];
    if (AObj = nil) or (AObj.Find(AKey) = nil) or not (AObj.Find(AKey) is TJSONArray) then Exit;
    LSA := AObj.Arrays[AKey];
    for J := 0 to LSA.Count - 1 do
    begin
      LS := LSA.Integers[J];
      if (LS >= 0) and (LS <= 15) then Include(ASteps, LS);
    end;
  end;
begin
  Result := Default(TPhrasePlan);
  if APhraseObj = nil then Exit;
  Result.Enabled := APhraseObj.Get('enabled', False);
  Result.Solved := APhraseObj.Get('solved', False);
  Result.Fallback := APhraseObj.Get('fallback', False);
  if (APhraseObj.Find('phrases') = nil) or not (APhraseObj.Find('phrases') is TJSONArray) then Exit;
  LArr := APhraseObj.Arrays['phrases'];
  SetLength(Result.Phrases, LArr.Count);
  Result.PhraseCount := LArr.Count;
  for I := 0 to LArr.Count - 1 do
  begin
    Result.Phrases[I] := Default(TPhraseCellPlan);
    Result.Phrases[I].Reply.SourceIndex := -1;
    Result.Phrases[I].VariationStep := -1;
    if not (LArr.Items[I] is TJSONObject) then Continue;
    LPObj := LArr.Objects[I];
    Result.Phrases[I].PhraseIndex := LPObj.Get('phrase', I);
    Result.Phrases[I].StartBar := LPObj.Get('start_bar', I * 2);
    Result.Phrases[I].EndBar := LPObj.Get('end_bar', I * 2 + 1);
    if ParsePhraseRoleToken(LPObj.Get('role', ''), LRole) then
    begin
      Result.Phrases[I].Role := LRole;
      Result.Phrases[I].RoleToken := PhraseRoleTokenName(LRole);
    end;
    if ParsePhraseDensityToken(LPObj.Get('density', ''), LDens) then
    begin
      Result.Phrases[I].Density := LDens;
      Result.Phrases[I].DensityToken := PhraseDensityTokenName(LDens);
    end;
    if ParsePhraseRegisterToken(LPObj.Get('register_arc', ''), LReg) then
    begin
      Result.Phrases[I].RegisterArc := LReg;
      Result.Phrases[I].RegisterToken := PhraseRegisterTokenName(LReg);
      case LReg of
        praLow:    Result.Phrases[I].RegisterShift := -3;
        praClimb:  Result.Phrases[I].RegisterShift := 4;
        praClimax: Result.Phrases[I].RegisterShift := 7;
      else
        Result.Phrases[I].RegisterShift := 0;
      end;
    end;
    if ParsePhraseCadenceToken(LPObj.Get('harmonic_cadence', ''), LCad) then
    begin
      Result.Phrases[I].Cadence := LCad;
      Result.Phrases[I].CadenceToken := PhraseCadenceTokenName(LCad);
    end;
    Result.Phrases[I].SectionToken := LPObj.Get('section', '');
    Result.Phrases[I].IsHookReturn := LPObj.Get('is_hook_return', False);
    Result.Phrases[I].VariationContourShift := LPObj.Get('variation_contour_shift', 0);
    Result.Phrases[I].VariationEndingDelta := LPObj.Get('variation_ending_delta', 0);
    Result.Phrases[I].VariationStep := LPObj.Get('variation_step', -1);
    Result.Phrases[I].PlaysHook := LPObj.Get('plays_hook', False);
    Result.Phrases[I].VocalActive := LPObj.Get('vocal_active', False);
    Result.Phrases[I].MotifSlot := LPObj.Get('motif_slot', -1);
    Result.Phrases[I].BreathPct := LPObj.Get('breath_pct', 0);
    Result.Phrases[I].Pinned := LPObj.Get('pinned', False);

    if (LPObj.Find('hook_answer') <> nil) and (LPObj.Find('hook_answer') is TJSONObject) then
    begin
      LHaObj := LPObj.Objects['hook_answer'];
      Result.Phrases[I].HookAnswer.Choices := LHaObj.Get('choices', 0);
      Result.Phrases[I].HookAnswer.Slot := LHaObj.Get('slot', 0);
      Result.Phrases[I].HookAnswer.Example := LHaObj.Get('example', 0);
      Result.Phrases[I].HookAnswer.Start := LHaObj.Get('start_step', 0);
      Result.Phrases[I].HookAnswer.FirstStep := LHaObj.Get('first_step', 0);
      Result.Phrases[I].HookAnswer.FirstPitch := LHaObj.Get('first_pitch', 0);
      Result.Phrases[I].HookAnswer.LowPitch := LHaObj.Get('low_pitch', 0);
      Result.Phrases[I].HookAnswer.HighPitch := LHaObj.Get('high_pitch', 0);
      Result.Phrases[I].HookAnswer.BackedReturn := (LHaObj.Get('kind', '') = 'backed');
    end;

    if (LPObj.Find('reply') <> nil) and (LPObj.Find('reply') is TJSONObject) then
    begin
      LRepObj := LPObj.Objects['reply'];
      Result.Phrases[I].Reply.SourceIndex := LRepObj.Get('example_index', -1);
      LChoice := LowerCase(LRepObj.Get('link_choice', ''));
      if LChoice = 'linked' then
      begin
        Result.Phrases[I].Reply.LinkOffered := True;
        Result.Phrases[I].Reply.Linked := True;
      end
      else if (LChoice = 'local') or (LChoice = 'independent') or (LChoice = 'muted') then
      begin
        Result.Phrases[I].Reply.LinkOffered := True;
        Result.Phrases[I].Reply.Linked := False;
      end;
      Result.Phrases[I].Reply.SecondTailVaried := LRepObj.Get('second_tail_varied', False);
      Result.Phrases[I].Reply.SecondTailKind := LRepObj.Get('second_tail_kind', '');
      Result.Phrases[I].Reply.SecondTailPitchDelta := LRepObj.Get('second_tail_pitch_delta', 0);
      Result.Phrases[I].Reply.SecondTailAccentPercent := LRepObj.Get('second_tail_accent_pct', 0);
      Result.Phrases[I].Reply.SecondTailGatePercent := LRepObj.Get('second_tail_gate_pct', 100);
      Result.Phrases[I].Reply.KitVelocityPercent := LRepObj.Get('kit_velocity_pct', 100);
      ReadStepSet(LRepObj, 'eligible_steps', Result.Phrases[I].Reply.Offered);
      ReadStepSet(LRepObj, 'break_steps', Result.Phrases[I].Reply.BreakSteps);
      ReadStepSet(LRepObj, 'lead_rest_steps', Result.Phrases[I].Reply.LeadRests);
      ReadStepSet(LRepObj, 'pair_eligible_steps', Result.Phrases[I].Reply.PairEvidence);
      ReadStepSet(LRepObj, 'paired_steps', Result.Phrases[I].Reply.PairSteps);
      ReadStepSet(LRepObj, 'octave_options', Result.Phrases[I].Reply.OctaveOptions);
      ReadStepSet(LRepObj, 'lower_octaves', Result.Phrases[I].Reply.LowerOctaves);
      LStepsArr := nil;
      LStep := 0;
      K := 0;
      if (LStepsArr <> nil) and (LStep = K) then ;
    end;
  end;
end;

function TraceStudioJobRelationships(const ACatalogRoot, AJobId: String;
  const APhraseFilter: Integer): TRelationshipTraceReport;
var
  LHash: String;
  LJob, LRes, LStyleObj: TJSONObject;
  LProd: TProductionPlan;
  LPhrase: TPhrasePlan;
  LMotifs: TLearnedMotifBank;
  LBarRanges: TBarFrameRanges;
  LBaseBpm, LStepSec, LDryDb, LMixDb: Double;
  LSampleRate, LTempoUs, I: Integer;
  LTotalCells, LCallStartF, LCallEndF, LAnsStartF, LAnsEndF: Int64;
  LPerformed: TMusicDecisionChunks;
  LHasPerformed, LHasAudio: Boolean;
  LLeadStream, LMixStream: TStream;
  LSnap: TRelationshipPassSnapshot;
begin
  Result := EmptyRelationshipTraceReport(AJobId);
  Result.TraceSource := 'reconstructed_from_saved_plan';
  LJob := nil;
  try
    LJob := ReadStudioJob(ACatalogRoot, AJobId);
  except
    LJob := nil;
  end;
  if LJob = nil then
  begin
    { Fallback only for legacy fixtures carrying result.json without event logs }
    if FileExists(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'result.json') then
    begin
      LJob := TJSONObject.Create;
      LJob.Add('results', ReadStudioJSON(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'result.json'));
    end
    else
    begin
      AddRelationshipString(Result.MissingFields, 'job.unreadable');
      Exit;
    end;
  end;

  try
    if (LJob.Find('results') = nil) or not (LJob.Find('results') is TJSONObject) then
    begin
      AddRelationshipString(Result.MissingFields, 'job.results');
      Exit;
    end;
    LRes := LJob.Objects['results'];
    if (LRes.Find('recorded_bridges') <> nil) and (LRes.Find('recorded_bridges') is TJSONArray) then
      Result.TraceSource := 'recorded_runtime';
    LSampleRate := 48000;
    if (LRes.Find('output_resources') <> nil) and (LRes.Find('output_resources') is TJSONObject) then
      LSampleRate := Max(8000, LRes.Objects['output_resources'].Get('sample_rate', 48000));

    LProd := Default(TProductionPlan);
    LBarRanges := nil;
    LBaseBpm := 0.0;
    if (LRes.Find('production_graph') <> nil) and (LRes.Find('production_graph') is TJSONObject) then
      LProd := DecodeProductionFromJSON(LRes.Objects['production_graph'], LBarRanges, LBaseBpm)
    else
      AddRelationshipString(Result.MissingFields, 'result.production_graph');

    LPhrase := Default(TPhrasePlan);
    if (LRes.Find('phrase_graph') <> nil) and (LRes.Find('phrase_graph') is TJSONObject) then
      LPhrase := DecodePhraseFromJSON(LRes.Objects['phrase_graph'])
    else
      AddRelationshipString(Result.MissingFields, 'result.phrase_graph');

    LMotifs := Default(TLearnedMotifBank);
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style') is TJSONObject) then
    begin
      LStyleObj := LRes.Objects['learned_style'];
      if LStyleObj.Find('motif_bank') <> nil then
        LMotifs := DecodeLearnedMotifBank(LStyleObj.Find('motif_bank'))
      else
        AddRelationshipString(Result.MissingFields, 'result.learned_style.motif_bank');
    end
    else
      AddRelationshipString(Result.MissingFields, 'result.learned_style');

    if LBaseBpm <= 0.0 then
    begin
      if (LRes.Find('settings') <> nil) and (LRes.Find('settings') is TJSONObject) then
        LBaseBpm := LRes.Objects['settings'].Get('bpm', 0.0);
    end;
    if LBaseBpm > 0.0 then
    begin
      Result.TempoBpm := LBaseBpm;
      LTempoUs := Round(60000000.0 / LBaseBpm);
      LStepSec := (LTempoUs / 1000000.0) * 0.5;
    end
    else
    begin
      LTempoUs := 500000;
      LStepSec := 0.25;
      AddRelationshipString(Result.MissingFields, 'production_graph.base_bpm');
    end;

    LTotalCells := Int64(Length(LProd.Bars)) * 8;
    if (LRes.Find('decisions') <> nil) and (LRes.Find('decisions') is TJSONObject) then
      LTotalCells := Max(LTotalCells, LRes.Objects['decisions'].Get('cells', Int64(0)));

    TraceLiveChapterReplyOpportunities('saved_job_plan', 0, 0, LProd, LPhrase,
      LMotifs, LTotalCells, LTempoUs, Result, APhraseFilter);

    { Audit performed decision journal }
    LPerformed := nil;
    LHasPerformed := False;
    if (LRes.Find('performed_decisions') <> nil) and (LRes.Find('performed_decisions') is TJSONObject) then
    begin
      try
        LPerformed := ReadDecisionChunksFromJournal(ACatalogRoot, LRes.Objects['performed_decisions']);
        LHasPerformed := Length(LPerformed) > 0;
      except
        on E: Exception do
          AddRelationshipString(Result.MissingFields, 'performed_decisions.unreadable:' + E.Message);
      end;
    end
    else
      AddRelationshipString(Result.MissingFields, 'result.performed_decisions');

    { Open dry Lead stem (part 2) and Mix WAV (part 6) for mix-obscuration audit }
    LLeadStream := nil;
    LMixStream := nil;
    LHasAudio := False;
    try
      try
        LLeadStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, 2, LHash);
      except
        AddRelationshipString(Result.MissingFields, 'stems.lead');
      end;
      try
        LMixStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, 6, LHash);
      except
        AddRelationshipString(Result.MissingFields, 'stems.mix');
      end;
      LHasAudio := (LLeadStream <> nil) and (LMixStream <> nil);

      for I := 0 to High(Result.Entries) do
      begin
        with Result.Entries[I] do
        begin
          if StepSpanToFrames(LBarRanges, Occurrence.PhraseIndex,
               SourceRef.Link.First, SourceRef.Link.Span, LSampleRate, LStepSec,
               LCallStartF, LCallEndF) then
          begin
            CallAuditionStartSec := LCallStartF / (LSampleRate * 1.0);
            CallAuditionEndSec := LCallEndF / (LSampleRate * 1.0);
          end;
          if StepSpanToFrames(LBarRanges, Occurrence.PhraseIndex,
               SourceRef.Link.Second, SourceRef.Link.Span, LSampleRate, LStepSec,
               LAnsStartF, LAnsEndF) then
          begin
            AnswerAuditionStartSec := LAnsStartF / (LSampleRate * 1.0);
            AnswerAuditionEndSec := LAnsEndF / (LSampleRate * 1.0);
          end;

          if LHasPerformed and (LCallEndF > LCallStartF) and (LAnsEndF > LAnsStartF) then
          begin
            CollectPerformedWindowLead(LPerformed, LCallStartF, LCallEndF,
              CallPerformedAttacks, CallPerformedPitches);
            CollectPerformedWindowLead(LPerformed, LAnsStartF, LAnsEndF,
              AnswerPerformedAttacks, AnswerPerformedPitches);
            LSnap := Default(TRelationshipPassSnapshot);
            LSnap.PassName := 'performed_journal';
            LSnap.FirstAffectedPart := 'lead';
            LSnap.FirstAffectedStep := SourceRef.Link.Second;
            if (Outcome = rokPlayedLinked) and (AnswerPerformedAttacks = 0) then
            begin
              LSnap.Excluded := True;
              LSnap.ChosenOption := 'dropped';
              LSnap.ExclusionReason := Format('performed_journal_answer_window_has_0_lead_attacks (call_attacks=%d)',
                [CallPerformedAttacks]);
              Outcome := rokDroppedInPerformance;
              if FirstExcludingPass = '' then
                FirstExcludingPass := 'performed_journal';
            end
            else
            begin
              LSnap.Excluded := False;
              LSnap.ChosenOption := Format('call=%d_attacks,answer=%d_attacks',
                [CallPerformedAttacks, AnswerPerformedAttacks]);
            end;
            AppendRelationshipSnapshot(Result.Entries[I], LSnap);
          end;

          if LHasAudio and (LAnsEndF > LAnsStartF) then
          begin
            LLeadStream.Position := 0;
            LMixStream.Position := 0;
            if ComputeWaveWindowRmsDb(LLeadStream, LAnsStartF, LAnsEndF, LDryDb) and
               ComputeWaveWindowRmsDb(LMixStream, LAnsStartF, LAnsEndF, LMixDb) then
            begin
              HasMixAudit := True;
              DryAnswerRmsDb := LDryDb;
              MixAnswerRmsDb := LMixDb;
              AnswerObscurationMarginDb := LMixDb - LDryDb;
              LSnap := Default(TRelationshipPassSnapshot);
              LSnap.PassName := 'mix_rms_audit';
              LSnap.FirstAffectedPart := 'lead';
              LSnap.FirstAffectedStep := SourceRef.Link.Second;
              if (Outcome = rokPlayedLinked) and
                 ((LDryDb < CLeadSilenceDb) or (AnswerObscurationMarginDb > CLeadObscuredMarginDb)) then
              begin
                LSnap.Excluded := True;
                LSnap.ChosenOption := 'obscured';
                LSnap.ExclusionReason := Format('dry_lead_rms=%.1fdB_mix_rms=%.1fdB_margin=%.1fdB',
                  [LDryDb, LMixDb, AnswerObscurationMarginDb]);
                Outcome := rokObscuredInMix;
                if FirstExcludingPass = '' then
                  FirstExcludingPass := 'mix_rms_audit';
              end
              else if LDryDb < CLeadSilenceDb then
              begin
                LSnap.Excluded := False;
                LSnap.ChosenOption := Format('silent_dry=%.1fdB_mix=%.1fdB_margin=%.1fdB',
                  [LDryDb, LMixDb, AnswerObscurationMarginDb]);
              end
              else
              begin
                LSnap.Excluded := False;
                LSnap.ChosenOption := Format('audible_dry=%.1fdB_mix=%.1fdB_margin=%.1fdB',
                  [LDryDb, LMixDb, AnswerObscurationMarginDb]);
              end;
              AppendRelationshipSnapshot(Result.Entries[I], LSnap);
            end;
          end;

          { Never report played_linked unless BOTH performed journal AND dry/mix audio
            actually verified the answer window; downgrade honestly otherwise. }
          if (Outcome = rokPlayedLinked) and ((not LHasPerformed) or (not HasMixAudit)) then
          begin
            Outcome := rokPlannedLinkedUnverified;
            if not LHasPerformed then
              AddRelationshipString(MissingFields, 'performed_decisions');
            if not HasMixAudit then
              AddRelationshipString(MissingFields, 'stems.lead_and_mix');
          end;
        end;
      end;
    finally
      LLeadStream.Free;
      LMixStream.Free;
    end;

    FinalizeRelationshipTraceReport(Result);
  finally
    LJob.Free;
  end;
end;

end.
