(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program PythianMilestone5WfcEditTests;

{$mode delphi}
{$H+}

{ Milestone 5 (NS-4_wfc-editing_01) regression suite:
  - G1: Actual WFC graph inspection (passes, dependencies, vocabularies,
        composition_sections, synchronized role lanes, seam-compatible
        domain_before / domain_after / valid_alternatives, origins, and
        performed notes).
  - G2: Portable WFC direction script parse/format roundtrip, soft exceptions
        vs hard locks, targeted regeneration keeping unrelated parts bit-exact,
        bit-identical deterministic replay across repeat runs, wfc_edit_trail
        provenance, and TraceStudioJobSourceActivity on regenerated child take.
  - G3: Impossible contradictory lock pair rejected cleanly with exact
        conflicting rule labels + suggested_relaxation, last valid audition
        preserved bit-identical, and deterministic recovery after relaxing lock. }

uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  wfc_model,
  wfc_sequence,
  wfc_sequence_learn,
  pythian.audio,
  pythian.chord,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.music.directions,
  pythian.music.relationships,
  pythian.music.behaviors,
  pythian.music.decisions,
  pythian.wfc.source.activity,
  pythian.wfc.instrumental.policy,
  pythian.wfc.graph.inspect,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.styles,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.inpaint,
  pythian.tools.studio.worker,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.source.activity;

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

procedure WriteSyntheticTrackWav(const APath: String);
const
  CSr = 48000;
  CDurSec = 14;
var
  LStream: TFileStream;
  LHdr: TBytes;
  LTotalFrames, F: Int64;
  LPcm: array of SmallInt;
  LT, LBeat, LStepPhase, LKick, LSnare, LBass, LPad, LLead: Double;
  LStep: Integer;
  LSmp: SmallInt;
begin
  ForceDirectories(ExtractFileDir(APath));
  LTotalFrames := Int64(CSr) * CDurSec;
  SetLength(LPcm, Integer(LTotalFrames * 2));
  for F := 0 to LTotalFrames - 1 do
  begin
    LT := (1.0 * F) / CSr;
    LBeat := LT * 2.0; { 120 BPM }
    LStep := Trunc(LBeat * 2.0) mod 16;
    LStepPhase := Frac(LBeat * 2.0);
    LKick := 0.0;
    if LStep in [0, 4, 8, 12] then
      LKick := 0.34 * Exp(-LStepPhase * 14.0) * Sin(2.0 * Pi * 60.0 * LT);
    LSnare := 0.0;
    if LStep in [4, 12] then
      LSnare := 0.16 * Exp(-LStepPhase * 16.0) * Sin(2.0 * Pi * 200.0 * LT);
    LBass := 0.22 * Exp(-LStepPhase * 4.0) * Sin(2.0 * Pi * (98.0 + 14.0 * (LStep mod 3)) * LT);
    LPad := 0.14 * Sin(2.0 * Pi * 246.94 * LT);
    LLead := 0.0;
    if LStep in [0, 2, 3, 6, 8, 11, 14] then
      LLead := 0.24 * Exp(-LStepPhase * 5.0) * Sin(2.0 * Pi * (329.63 + 55.0 * (LStep mod 5)) * LT);
    LSmp := SmallInt(Round(Max(-0.92, Min(0.92, LKick + LSnare + LBass + LPad + LLead)) * 30000.0));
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

procedure TestG1DomainHonesty;
var
  LModel: TWfcSequenceModel;
  LObs: TWfcSequenceSamples;
  LDeps: TWfcStringArray;
  LDirs: TWfcEditDirectives;
  LInspEmpty, LInspUnavail, LInspValid: TWfcCellInspection;
  I, LS0, LS1, LS2: Integer;
begin
  { Train a strict linear 2-component sequence model: A->B->C and D->E->F
    so Prev=A and Next=F have ZERO valid seam-compatible middle states! }
  SetLength(LObs, 2);
  LObs[0] := MakeWfcSequenceSample(['wme1:1:60', 'wme1:1:62', 'wme1:1:64']);
  LObs[1] := MakeWfcSequenceSample(['wme1:1:70', 'wme1:1:72', 'wme1:1:74']);
  LModel := LearnSequenceModelCorpus(LObs, 2, wmbOpen);
  try
    LS0 := -1; LS1 := -1; LS2 := -1;
    for I := 0 to LModel.StateCount - 1 do
    begin
      if (LS0 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:60') then LS0 := I;
      if (LS1 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:64') then LS1 := I;
      if (LS2 < 0) and (String(LModel.ProjectStateToken(I)) = 'wme1:1:74') then LS2 := I;
    end;
    LDeps := nil; LDirs := nil;

    LInspValid := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, LS0, LS1, LDirs);
    Check((LInspValid.DomainSource = 'inferred_neighbor_seam') and (not LInspValid.HasSeamContradiction) and
          (Length(LInspValid.DomainBefore) = 1) and (LInspValid.DomainBefore[0].Token = 'wme1:1:62'),
      'G1 compatible seam neighbors infer exact 1-state domain without widening');

    LInspEmpty := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, LS0, LS2, LDirs);
    Check((LInspEmpty.DomainSource = 'inferred_neighbor_seam') and LInspEmpty.HasSeamContradiction and
          (Length(LInspEmpty.DomainBefore) = 0),
      'G1 empty seam intersection reports has_seam_contradiction=True and domain_before=0 (no silent widen)');

    LInspUnavail := InspectWfcGraphCell(LModel, 4, 'voice:lead', 'Lead Voice', 'melody', 'measured',
      LDeps, 1, 8, 16, 'wme1:1:62', -1, -1, -1, LDirs);
    Check((LInspUnavail.DomainSource = 'unavailable') and (not LInspUnavail.HasSeamContradiction) and
          (Length(LInspUnavail.DomainBefore) = 0),
      'G1 missing neighbor states report domain_source=unavailable and domain_before=0 (no silent widen)');
  finally
    LModel.Free;
  end;
end;

procedure VerifyFullMultiRoleScope(const ACatalog, ABaseJobId, AEditJobId, ALabel: String;
  const ABaseJob, AEditJob: TJSONObject;
  const ALeadStartF, ALeadEndF, ABassStartF, ABassEndF: Int64);
  function SameVoiceFull(const A, B: TChordVoice): Boolean;
  var
    K: Integer;
  begin
    if (A.Action <> B.Action) or (Length(A.Tones) <> Length(B.Tones)) then Exit(False);
    for K := 0 to High(A.Tones) do
      if (A.Tones[K].Pitch <> B.Tones[K].Pitch) or (A.Tones[K].Velocity <> B.Tones[K].Velocity) then
        Exit(False);
    Result := True;
  end;
  function SameExprFull(const A, B: TMusicalExpression): Boolean;
  begin
    Result := (A.VelocityPercent = B.VelocityPercent) and (A.GatePercent = B.GatePercent);
  end;
  function SameGateFull(const A, B: TMusicAttackGate): Boolean;
  var
    K: Integer;
  begin
    if (A.Mode <> B.Mode) or (A.SpanFrames <> B.SpanFrames) or (A.GateFrames <> B.GateFrames) or
       (A.JoinPrevious <> B.JoinPrevious) or
       (A.Timing.DelayFrames <> B.Timing.DelayFrames) or
       (A.Timing.StrumStepFrames <> B.Timing.StrumStepFrames) then Exit(False);
    for K := 0 to 2 do
      if A.ToneHz[K] <> B.ToneHz[K] then Exit(False);
    for K := 0 to 4 do
      if A.PitchCents[K] <> B.PitchCents[K] then Exit(False);
    Result := True;
  end;
  procedure CheckJournal(const AField, AKindLabel: String);
  type
    TCellRec = record
      S, E: Int64;
      Parts: TChordFrame;
      Expr: TMusicalExpressions;
      Gates: TMusicAttackGates;
    end;
  var
    LBS, LES: TFileStream;
    LBR, LER: TMusicDecisionReader;
    LBC, LEC: TMusicDecisionChunk;
    LBaseCells, LEditCells: array of TCellRec;
    LPos: Int64;
    I, P, N, LBi, LEi, LMismatches, LBCount, LIdx: Integer;
    LAuthS, LAuthE, LSubS, LSubE, LTotalF, LTmp: Int64;
    LBounds: array of Int64;
    LExprA, LExprB: TMusicalExpression;
    LGateA, LGateB: TMusicAttackGate;
    LBaseV, LEditV: TChordVoice;
    LAdded: Boolean;

    procedure AddBound(const AF: Int64);
    var
      K: Integer;
    begin
      if (AF < 0) or (AF > LTotalF) then Exit;
      for K := 0 to LBCount - 1 do
        if LBounds[K] = AF then Exit;
      if LBCount >= Length(LBounds) then
        SetLength(LBounds, Max(64, Length(LBounds) * 2));
      LBounds[LBCount] := AF;
      Inc(LBCount);
    end;

    function SameVoiceTones(const A, B: TChordVoice): Boolean;
    var
      K: Integer;
    begin
      if Length(A.Tones) <> Length(B.Tones) then Exit(False);
      for K := 0 to High(A.Tones) do
        if (A.Tones[K].Pitch <> B.Tones[K].Pitch) or
           (A.Tones[K].Velocity <> B.Tones[K].Velocity) then
          Exit(False);
      Result := True;
    end;
  begin
    if (ABaseJob.Objects['results'].Find(AField) = nil) or
       (AEditJob.Objects['results'].Find(AField) = nil) then
    begin
      Check(False, ALabel + ' [' + AKindLabel + '] journal receipt present');
      Exit;
    end;
    LBS := OpenStudioDecisionJournal(ACatalog, ABaseJob.Objects['results'].Objects[AField]);
    LES := OpenStudioDecisionJournal(ACatalog, AEditJob.Objects['results'].Objects[AField]);
    LBR := TMusicDecisionReader.Create(LBS);
    LER := TMusicDecisionReader.Create(LES);
    try
      LBaseCells := nil;
      LPos := 0;
      while LBR.TryNext(LBC) do
        for I := 0 to High(LBC.Cells) do
        begin
          N := Length(LBaseCells);
          SetLength(LBaseCells, N + 1);
          LBaseCells[N].S := LPos;
          LBaseCells[N].E := LPos + LBC.Cells[I].FrameCount;
          LBaseCells[N].Parts := LBC.Cells[I].Parts;
          LBaseCells[N].Expr := LBC.Cells[I].Expression;
          LBaseCells[N].Gates := LBC.Cells[I].Gates;
          Inc(LPos, LBC.Cells[I].FrameCount);
        end;
      LTotalF := LPos;
      LEditCells := nil;
      LPos := 0;
      while LER.TryNext(LEC) do
        for I := 0 to High(LEC.Cells) do
        begin
          N := Length(LEditCells);
          SetLength(LEditCells, N + 1);
          LEditCells[N].S := LPos;
          LEditCells[N].E := LPos + LEC.Cells[I].FrameCount;
          LEditCells[N].Parts := LEC.Cells[I].Parts;
          LEditCells[N].Expr := LEC.Cells[I].Expression;
          LEditCells[N].Gates := LEC.Cells[I].Gates;
          Inc(LPos, LEC.Cells[I].FrameCount);
        end;

      { Build exact common subdivision across base cell edges, edited cell edges,
        and per-part permission boundaries so overlapping cells or split continuations
        can never hide out-of-scope mutations. }
      LBCount := 0;
      LBounds := nil;
      for I := 0 to High(LBaseCells) do begin AddBound(LBaseCells[I].S); AddBound(LBaseCells[I].E); end;
      for I := 0 to High(LEditCells) do begin AddBound(LEditCells[I].S); AddBound(LEditCells[I].E); end;
      if ABassStartF >= 0 then AddBound(ABassStartF);
      if ABassEndF >= 0 then AddBound(ABassEndF);
      if ALeadStartF >= 0 then AddBound(ALeadStartF);
      if ALeadEndF >= 0 then AddBound(ALeadEndF);
      for I := 1 to LBCount - 1 do
      begin
        LTmp := LBounds[I];
        N := I - 1;
        while (N >= 0) and (LBounds[N] > LTmp) do
        begin
          LBounds[N + 1] := LBounds[N];
          Dec(N);
        end;
        LBounds[N + 1] := LTmp;
      end;

      LMismatches := 0;
      if LPos <> LTotalF then Inc(LMismatches);
      LBi := 0;
      LEi := 0;
      for LIdx := 0 to LBCount - 2 do
      begin
        LSubS := LBounds[LIdx];
        LSubE := LBounds[LIdx + 1];
        if LSubE <= LSubS then Continue;
        while (LBi < Length(LBaseCells)) and (LBaseCells[LBi].E <= LSubS) do Inc(LBi);
        while (LEi < Length(LEditCells)) and (LEditCells[LEi].E <= LSubS) do Inc(LEi);
        if (LBi >= Length(LBaseCells)) or (LEi >= Length(LEditCells)) or
           (LBaseCells[LBi].S > LSubS) or (LBaseCells[LBi].E < LSubE) or
           (LEditCells[LEi].S > LSubS) or (LEditCells[LEi].E < LSubE) then
        begin
          Inc(LMismatches);
          Continue;
        end;
        for P := 0 to Min(5, Min(High(LBaseCells[LBi].Parts), High(LEditCells[LEi].Parts))) do
        begin
          LAuthS := -1; LAuthE := -1;
          if P = 0 then begin LAuthS := ABassStartF; LAuthE := ABassEndF; end
          else if P = 2 then begin LAuthS := ALeadStartF; LAuthE := ALeadEndF; end;
          if (LAuthS >= 0) and (LSubS >= LAuthS) and (LSubE <= LAuthE) then
            Continue;
          LBaseV := LBaseCells[LBi].Parts[P];
          LEditV := LEditCells[LEi].Parts[P];
          if LSubS = LBaseCells[LBi].S then
          begin
            LAdded := (LEditCells[LEi].S = LSubS) and SameVoiceFull(LBaseV, LEditV);
            if LAdded then
            begin
              LExprA := DefaultMusicalExpression; LExprB := DefaultMusicalExpression;
              if P <= High(LBaseCells[LBi].Expr) then LExprA := LBaseCells[LBi].Expr[P];
              if P <= High(LEditCells[LEi].Expr) then LExprB := LEditCells[LEi].Expr[P];
              LGateA := Default(TMusicAttackGate); LGateB := Default(TMusicAttackGate);
              if P <= High(LBaseCells[LBi].Gates) then LGateA := LBaseCells[LBi].Gates[P];
              if P <= High(LEditCells[LEi].Gates) then LGateB := LEditCells[LEi].Gates[P];
              if (not SameExprFull(LExprA, LExprB)) or
                 ((LSubE = LBaseCells[LBi].E) and (LEditCells[LEi].E = LSubE) and (not SameGateFull(LGateA, LGateB))) then
                LAdded := False;
            end;
            if not LAdded then
            begin
              if LMismatches < 5 then
                WriteLn(Format('  [DIFF] %s [%s] part=%d frame=%d..%d',
                  [ALabel, AKindLabel, P, LSubS, LSubE]));
              Inc(LMismatches);
            end;
          end
          else
          begin
            { Continuation inside an unedited base cell: ONLY a legal continuation of that
              unedited attack/hold is allowed (never a spurious re-attack, rest, or pitch shift). }
            if LEditCells[LEi].S = LBaseCells[LBi].S then
              LAdded := SameVoiceFull(LBaseV, LEditV)
            else if P <= 2 then
            begin
              if LBaseV.Action in [caAttack, caHold] then
                LAdded := (LEditV.Action = caHold) and SameVoiceTones(LBaseV, LEditV)
              else
                LAdded := (LEditV.Action = caRest) and (Length(LEditV.Tones) = 0);
            end
            else
              LAdded := (LEditV.Action = caRest) and (Length(LEditV.Tones) = 0);
            if not LAdded then
            begin
              if LMismatches < 5 then
                WriteLn(Format('  [DIFF-SUB] %s [%s] part=%d frame=%d..%d',
                  [ALabel, AKindLabel, P, LSubS, LSubE]));
              Inc(LMismatches);
            end;
          end;
        end;
      end;
      Check((LMismatches = 0) and (Length(LEditCells) > 0),
        ALabel + ' [' + AKindLabel + '] zero out-of-scope action/pitch/vel/expr/gate changes across common subdivision (diffs=' + IntToStr(LMismatches) + ')');
    finally
      LER.Free; LBR.Free; LES.Free; LBS.Free;
    end;
  end;
  procedure CheckStemWavPreBoundary(const APart: Integer; const APartName: String; const AFirstAuthFrame: Int64);
  var
    LBS, LES: TStream;
    LBR, LER: TWaveFrameReader;
    LHashA, LHashB: String;
    LPos, LLimit, LChunk, LDiffs: Int64;
    LClipA, LClipB: TAudioClip;
    LSmpA, LSmpB: TAudioSamples;
    I: Integer;
  begin
    LBS := OpenStudioInstrumentalAudio(ACatalog, ABaseJobId, APart, LHashA);
    LES := OpenStudioInstrumentalAudio(ACatalog, AEditJobId, APart, LHashB);
    try
      if AFirstAuthFrame < 0 then
      begin
        Check((LHashA <> '') and (LHashA = LHashB),
          ALabel + ' unarmed stem ' + APartName + ' is bit-identical SHA-256');
        Exit;
      end;
      LBR := TWaveFrameReader.Create(LBS);
      LER := TWaveFrameReader.Create(LES);
      try
        LLimit := Min(AFirstAuthFrame, Min(LBR.FrameCount, LER.FrameCount));
        LPos := 0;
        LDiffs := 0;
        while LPos < LLimit do
        begin
          LChunk := Min(Int64(4096), LLimit - LPos);
          LClipA := LBR.ReadClip(LPos, LChunk);
          LClipB := LER.ReadClip(LPos, LChunk);
          try
            LSmpA := LClipA.CopySamples;
            LSmpB := LClipB.CopySamples;
            if Length(LSmpA) <> Length(LSmpB) then
            begin
              Inc(LDiffs);
              Break;
            end;
            for I := 0 to High(LSmpA) do
              if Abs(LSmpA[I] - LSmpB[I]) > 1e-6 then
              begin
                Inc(LDiffs);
                Break;
              end;
          finally
            LClipB.Free;
            LClipA.Free;
          end;
          if LDiffs > 0 then Break;
          Inc(LPos, LChunk);
        end;
        Check(LDiffs = 0,
          ALabel + ' stem ' + APartName + ' raw WAV is bit-identical before frame ' + IntToStr(AFirstAuthFrame));
      finally
        LER.Free; LBR.Free;
      end;
    finally
      LES.Free; LBS.Free;
    end;
  end;
begin
  CheckJournal('decisions', 'logical');
  CheckJournal('performed_decisions', 'performed');
  CheckStemWavPreBoundary(1, 'harmony', -1);
  CheckStemWavPreBoundary(3, 'kick', -1);
  CheckStemWavPreBoundary(4, 'snare', -1);
  CheckStemWavPreBoundary(5, 'hat', -1);
  CheckStemWavPreBoundary(0, 'bass', ABassStartF);
  CheckStemWavPreBoundary(2, 'lead', ALeadStartF);
end;

procedure TestPerformedScope(const ACatalog: String; const AOverlayCells: Integer;
  const AWithGap, AHoldAcrossEnd, AStraddleRight: Boolean);
var
  LB, LO, LS: TStream;
  LRes: TJSONObject;
  LR: TMusicDecisionReader;
  LC: TMusicDecisionChunk;
  LSpans: TStudioFrameSpans;
  LParts: TStudioInpaintPartFlags;
  LCh, LSt, LEn, LFr: Int64;
  K, Q, LExpPitch: Integer;
  procedure WriteSynthJournal(const AStr: TStream; const ACount, APitch: Integer; const AIsBase: Boolean);
  var
    CC: TMusicDecisionChunk;
    WW: TMusicDecisionWriter;
    JJ, KK: Integer;
  begin
    CC := Default(TMusicDecisionChunk);
    CC.Version := MusicDecisionVersion;
    SetLength(CC.Previous, 3);
    SetLength(CC.Cells, ACount);
    for JJ := 0 to ACount - 1 do
    begin
      CC.Cells[JJ].FrameCount := 4000 div ACount;
      SetLength(CC.Cells[JJ].Parts, 3);
      for KK := 0 to 2 do
      begin
        CC.Cells[JJ].Parts[KK].Action := caAttack;
        SetLength(CC.Cells[JJ].Parts[KK].Tones, 1);
        CC.Cells[JJ].Parts[KK].Tones[0].Pitch := APitch + KK;
        CC.Cells[JJ].Parts[KK].Tones[0].Velocity := 85;
      end;
    end;
    if AHoldAcrossEnd and AIsBase and (ACount >= 4) then
      CC.Cells[3].Parts[0].Action := caHold;
    WW := TMusicDecisionWriter.Create(AStr);
    try
      WW.Append(CC);
      WW.Seal;
    finally
      WW.Free;
    end;
    AStr.Position := 0;
  end;
begin
  LParts := Default(TStudioInpaintPartFlags);
  LParts[0] := True;
  LParts[2] := True;
  SetLength(LSpans, 2);
  LSpans[0] := Default(TStudioFrameSpan);
  LSpans[1] := Default(TStudioFrameSpan);
  if AWithGap then
  begin
    LSpans[0].StartFrame := 0;    LSpans[0].EndFrame := 1000; LSpans[0].Parts[2] := True;
    LSpans[1].StartFrame := 2000; LSpans[1].EndFrame := 3000; LSpans[1].Parts[0] := True;
  end
  else
  begin
    LSpans[0].StartFrame := 1000; LSpans[0].EndFrame := 2000; LSpans[0].Parts[2] := True;
    LSpans[1].StartFrame := 2000; LSpans[1].EndFrame := IfThen(AStraddleRight, 2500, 3000); LSpans[1].Parts[0] := True;
  end;
  LB := TMemoryStream.Create;
  LO := TMemoryStream.Create;
  LRes := nil; LS := nil; LR := nil;
  try
    WriteSynthJournal(LB, 4, 48, True);
    WriteSynthJournal(LO, AOverlayCells, 60, False);
    LRes := SpliceStudioDecisionJournal(ACatalog, 'm5-wfc-base',
      Format('-sp-%d-%d-%d-%d', [AOverlayCells, Ord(AWithGap), Ord(AHoldAcrossEnd), Ord(AStraddleRight)]),
      LB, LO, LParts, LSpans[0].StartFrame, LSpans[1].EndFrame, False, False, LCh, LSt, LEn,
      nil, nil, False, nil, LSpans);
    LS := OpenStudioDecisionJournal(ACatalog, LRes);
    LR := TMusicDecisionReader.Create(LS);
    LFr := 0;
    while LR.TryNext(LC) do
      for K := 0 to High(LC.Cells) do
      begin
        for Q := 0 to 2 do
        begin
          LExpPitch := 48 + Q;
          if (Q = 2) and (LFr >= LSpans[0].StartFrame) and (LFr < LSpans[0].EndFrame) then
            LExpPitch := 60 + Q
          else if (Q = 0) and (not AHoldAcrossEnd) and (not AStraddleRight) and
                  (LFr >= LSpans[1].StartFrame) and (LFr < LSpans[1].EndFrame) then
            LExpPitch := 60 + Q;
          if AHoldAcrossEnd and (Q = 0) and (LFr = 3000) then
            Check(LC.Cells[K].Parts[Q].Action = caHold,
              'G2/C3 hold continuing past edit right boundary stays caHold (no re-attack)');
          if AStraddleRight and (Q = 0) and (LFr = 2500) then
            Check(LC.Cells[K].Parts[Q].Action = caHold,
              'G2/C3 straddling cell split at right boundary stays caHold (no re-attack)');
          Check((Length(LC.Cells[K].Parts[Q].Tones) = 1) and
                (LC.Cells[K].Parts[Q].Tones[0].Pitch = LExpPitch),
            Format('G2/C3 performed scope exact at frame=%d part=%d ov=%d gap=%d hold=%d strad=%d',
              [LFr, Q, AOverlayCells, Ord(AWithGap), Ord(AHoldAcrossEnd), Ord(AStraddleRight)]));
        end;
        Inc(LFr, LC.Cells[K].FrameCount);
      end;
    Check(LFr = 4000, 'G2/C3 performed scope preserves exact total frames');
  finally
    LR.Free; LS.Free; LRes.Free; LO.Free; LB.Free;
  end;
end;

procedure TestDirectionScriptCodec;
var
  LScript, LScript2: TWfcEditScript;
  LErr, LFormatted: String;
  LOk: Boolean;
begin
  WriteLn('=== Test 1 (G2): Portable WFC Direction Script Parser & Formatter ===');
  LOk := ParseWfcDirectionScript(
    '// Example WFC direction script'#10 +
    'seed 7777;'#10 +
    'prefer lead bars 2..5 pitch 60..76 weight 6 label "bright_lead";'#10 +
    'lock bass bars 0..3 pitch 36..52 label "low_bass";'#10 +
    'forbid snare bars 4..5 active label "breakdown_tacet";',
    LScript, LErr);
  Check(LOk and (LErr = ''), 'Direction script parses valid multi-clause input: ' + LErr);
  Check(LScript.Seed = 7777, 'Direction script captures seed=7777');
  Check(Length(LScript.Directives) = 3, 'Direction script parses 3 directives');
  Check((LScript.Directives[0].Strength = wcsPrefer) and
        (LScript.Directives[0].Kind = wdkPitchRange) and
        (LScript.Directives[0].StartBar = 2) and (LScript.Directives[0].EndBar = 5) and
        (LScript.Directives[0].MinPitch = 60) and (LScript.Directives[0].MaxPitch = 76) and
        (LScript.Directives[0].Weight = 6) and
        (LScript.Directives[0].LabelText = 'bright_lead'),
    'Directive 0 captures prefer/pitch/bars/weight/label');
  Check((LScript.Directives[1].Strength = wcsLock) and
        (LScript.Directives[1].RoleOrProvider = 'bass'),
    'Directive 1 captures lock bass');
  Check((LScript.Directives[2].Strength = wcsForbid) and
        (LScript.Directives[2].Density = wddActive),
    'Directive 2 captures forbid snare active');

  LFormatted := FormatWfcDirectionScript(LScript);
  LOk := ParseWfcDirectionScript(LFormatted, LScript2, LErr);
  Check(LOk and (Length(LScript2.Directives) = 3) and (LScript2.Seed = 7777),
    'Formatted direction script round-trips cleanly');

  LOk := ParseWfcDirectionScript('lock unknown_instrument bars 0..2 active;', LScript2, LErr);
  Check((not LOk) and (LErr <> ''), 'Parser rejects unknown role with descriptive error');

  LOk := ParseWfcDirectionScript('lock lead bars 5..2 pitch 60..72;', LScript2, LErr);
  Check((not LOk) and (LErr <> ''), 'Parser rejects inverted bar range');
end;

procedure TestG1G2G3EndToEnd(const ARoot: String);
var
  LCatalog, LLibDir, LWavPath: String;
  LDisc, LEntry, LWrite, LPl, LItem, LClip, LProj: TJSONObject;
  LJobReq, LInst, LMg, LEnq, LBaseJob, LEditJobA, LEditJobB, LRecovJob: TJSONObject;
  LGraphLead, LGraphBass, LGraphL2, LGraphL3, LGraphChild, LSelCell, LEvalReq, LEvalRes, LBuiltReq: TJSONObject;
  LBaseMasterSha, LBasePartSha, LEditPartSha: String;
  LBaseMasterAfter: String;
  LPasses, LLanes, LHardArr, LConfRules, LTestSecs, LBarStarts, LBarEnds: TJSONArray;
  LPassIdsSeen: TStringList;
  LUniquePassIds, LHasL2Pass, LHasL3Pass, LMonoSecs: Boolean;
  LPassIdStr: String;
  LTrace: TSourceActivityReport;
  I, J, LRuleN, LCellIdx: Integer;
  LFoundHigh, LFoundLow, LAllUnrelatedExact, LRejected, LGapExact: Boolean;
  LScriptN, LDecodedN: TWfcEditScript;
  LBigScript, LDecodeErr, LRecovShaA, LRecovShaB: String;
  LDisjJob, LRecovJob2, LRuleReq, LRuleEval, LRuleBuilt, LNoteEditObj: TJSONObject;
  LBaseDecStream, LDisjDecStream: TFileStream;
  LBaseReader, LDisjReader: TMusicDecisionReader;
  LBaseChunk, LDisjChunk: TMusicDecisionChunk;
  LBaseToksLead, LDisjToksLead: array of String;
  LTestPolIn, LTestPolOut: TInstrumentalProviderPolicies;
  LTestParts: array[0..5] of Boolean;
  LTestS, LTestE: Integer;
  LTestHarm, LTestRhy: Boolean;
  LBaseLeadTok: String;
  LL0, LL1, LB0, LB1: Int64;
  LMultiSpans: TJSONArray;
  LFirstSecId: String;
  LFirstSecS, LFirstSecE: Integer;
begin
  WriteLn('=== Test 2 (G1/G2/G3): WFC Graph Inspection, Soft/Hard Edits, Contradictions & Recovery ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'library';
  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'wfc' + PathDelim + 'wfc_seed.wav';
  ForceDirectories(LCatalog);
  WriteSyntheticTrackWav(LWavPath);

  LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
  LProj := nil; LBaseJob := nil; LEditJobA := nil; LEditJobB := nil; LRecovJob := nil;
  LGraphLead := nil; LGraphBass := nil; LGraphL2 := nil; LGraphL3 := nil; LGraphChild := nil;
  try
    Check(LDisc.Arrays['entries'].Count >= 1, 'G1 discovered synthetic WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];
    LClip := TJSONObject.Create([
      'start_frame', Int64(0),
      'end_frame', LEntry.Int64s['frame_count'],
      'included', True,
      'classifications', TJSONArray.Create(['synthetic'])]);
    LItem := TJSONObject.Create([
      'kind', 'library',
      'id', LEntry.Strings['entry_id'],
      'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
      'discovery_revision', LDisc.Integers['revision'],
      'title', 'wfc_seed',
      'sample_rate', LEntry.Int64s['sample_rate'],
      'frame_count', LEntry.Int64s['frame_count'],
      'influence', 4,
      'extent', 'clips',
      'clips', TJSONArray.Create([LClip])]);
    LPl := TJSONObject.Create(['format', StudioPlaylistFormat, 'items', TJSONArray.Create([LItem])]);
    LWrite := TJSONObject.Create([
      'format', StudioProjectWriteFormat,
      'project_id', 'm5-wfc-proj',
      'expected_revision', 0,
      'name', 'Milestone 5 WFC Edit Test',
      'style_intent', '',
      'learning_mode', 'instrumental',
      'sources', TJSONArray.Create,
      'playlist', LPl]);
    try
      LProj := SaveStudioProject(LCatalog, LWrite);
    finally
      LWrite.Free;
    end;

    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', False,
      'physical_drums', 'off',
      'physical_quality', 'studio',
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['analog-bass', 'electric-piano', 'soft-lead']),
      'levels', TJSONArray.Create([86, 82, 74, 86, 80, 56]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', 'pythian.studio.job.write.v1',
      'job_id', 'm5-wfc-base',
      'kind', 'instrumental_generate',
      'project_id', LProj.Strings['project_id'],
      'project_revision', LProj.Integers['revision'],
      'project_snapshot_sha256', LProj.Strings['snapshot_sha256'],
      'duration_ms', Int64(12000),
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-base', LLibDir);
    LBaseJob := ReadStudioJob(LCatalog, 'm5-wfc-base');
    Check(LBaseJob.Strings['status'] = 'completed', 'G1 base track completed');
    LBaseMasterSha := LBaseJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];

    { G1: Inspect WFC graph on Lead and Bass }
    LGraphLead := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 2, -1, 'lead');
    LGraphBass := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 0, 0, 'bass');
    Check(LGraphLead.Strings['format'] = StudioWfcGraphFormat, 'G1 graph format matches contract');
    LPasses := LGraphLead.Arrays['passes'];
    LLanes := LGraphLead.Arrays['lanes'];
    Check(LPasses.Count >= 9, 'G1 exposes all Graph 1 + multi-graph passes (>= 9)');
    Check(LLanes.Count >= 8, 'G1 exposes synchronized role lanes');
    Check(LGraphLead.Find('selected_cell') <> nil, 'G1 returns selected_cell inspection');
    Check(LGraphLead.Get('selected_pass_id', '') = 'graph1.voice.lead', 'G1 emits selected_pass_id=graph1.voice.lead');
    Check((LGraphLead.Objects['selected_cell'].Get('domain_source', '') = 'inferred_neighbor_seam') and
          (not LGraphLead.Objects['selected_cell'].Get('has_seam_contradiction', True)),
      'G1 selected_cell exposes honest domain_source and has_seam_contradiction=False');

    LPassIdsSeen := TStringList.Create;
    try
      LUniquePassIds := True; LHasL2Pass := False; LHasL3Pass := False;
      for I := 0 to LPasses.Count - 1 do
      begin
        LPassIdStr := LPasses.Objects[I].Get('pass_id', '');
        if (LPassIdStr = '') or (LPassIdsSeen.IndexOf(LPassIdStr) >= 0) then
          LUniquePassIds := False;
        LPassIdsSeen.Add(LPassIdStr);
        if LPassIdStr = 'layer2.production_graph' then LHasL2Pass := True;
        if LPassIdStr = 'layer3.phrase_graph' then LHasL3Pass := True;
      end;
      Check(LUniquePassIds, 'G1 every pass carries a non-empty unique pass_id');
    finally
      LPassIdsSeen.Free;
    end;
    if LHasL2Pass then
    begin
      LGraphL2 := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 1, -1, 'form', 'layer2.production_graph');
      Check((LGraphL2.Get('selected_pass_id', '') = 'layer2.production_graph') and
            (LGraphL2.Objects['selected_cell'].Get('provider_key', '') = 'layer2.production_graph') and
            (LGraphL2.Objects['selected_cell'].Get('choice_source', '') = 'recorded_collapse') and
            (LGraphL2.Objects['selected_cell'].Get('domain_source', '') = 'unrecorded') and
            (LGraphL2.Objects['selected_cell'].Get('domain_before_count', -1) = 0) and
            (LGraphL2.Objects['selected_cell'].Get('domain_after_count', -1) = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['domain_before'].Count = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['domain_after'].Count = 0) and
            (LGraphL2.Objects['selected_cell'].Arrays['valid_alternatives'].Count = 0) and
            (not LGraphL2.Objects['selected_cell'].Get('state_count_recorded', True)) and
            (LGraphL2.Objects['selected_cell'].Get('bar_count', 0) > 0) and
            (LGraphL2.Objects['selected_cell'].Find('catalog_preview') <> nil),
        'G1 Layer 2 separates recorded_collapse winner from unrecorded per-cell domain and reports bar_count + catalog_preview');
    end;
    if LHasL3Pass then
    begin
      LGraphL3 := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', 1, -1, 'lead', 'layer3.phrase_graph');
      Check((LGraphL3.Get('selected_pass_id', '') = 'layer3.phrase_graph') and
            (LGraphL3.Objects['selected_cell'].Get('provider_key', '') = 'layer3.phrase_graph') and
            (LGraphL3.Objects['selected_cell'].Get('provider_key', '') <> LGraphLead.Objects['selected_cell'].Get('provider_key', '')) and
            (LGraphL3.Objects['selected_cell'].Get('choice_source', '') = 'recorded_collapse') and
            (LGraphL3.Objects['selected_cell'].Get('domain_source', '') = 'unrecorded') and
            (LGraphL3.Objects['selected_cell'].Get('domain_before_count', -1) = 0) and
            (LGraphL3.Objects['selected_cell'].Get('domain_after_count', -1) = 0) and
            (LGraphL3.Objects['selected_cell'].Arrays['valid_alternatives'].Count = 0) and
            (not LGraphL3.Objects['selected_cell'].Get('state_count_recorded', True)) and
            (LGraphL3.Objects['selected_cell'].Find('catalog_preview') <> nil),
        'G1 Layer 3 separates recorded_collapse winner from unrecorded per-cell domain and reports phrase_count + catalog_preview');
    end;
    LBarStarts := LGraphLead.Arrays['bar_start_secs'];
    LBarEnds := LGraphLead.Arrays['bar_end_secs'];
    LMonoSecs := (LBarStarts.Count >= 4) and (LBarEnds.Count = LBarStarts.Count);
    if LMonoSecs then
      for I := 0 to LBarStarts.Count - 1 do
      begin
        if LBarEnds.Floats[I] < LBarStarts.Floats[I] then LMonoSecs := False;
        if (I > 0) and (LBarStarts.Floats[I] < LBarStarts.Floats[I - 1]) then LMonoSecs := False;
      end;
    Check(LMonoSecs, 'G1 emits monotonic tempo-synced bar_start_secs and bar_end_secs');
    LSelCell := LGraphLead.Objects['selected_cell'];
    Check(LSelCell.Strings['provider_key'] = 'voice:lead', 'G1 lead inspection resolves voice:lead');
    Check(LSelCell.Integers['bar_index'] = 2, 'G1 bar=2 resolves bar_index=2');
    Check(LSelCell.Integers['domain_before_count'] > 0, 'G1 computes real seam-compatible domain_before (> 0)');
    Check(LSelCell.Integers['domain_after_count'] = LSelCell.Integers['domain_before_count'],
      'G1 unconstrained domain_after matches domain_before');
    Check(LSelCell.Arrays['dependencies'].Count >= 2, 'G1 lead pass reports explicit dependencies');
    Check(LSelCell.Strings['chosen_token'] <> '', 'G1 reports chosen WFC token');
    Check(LSelCell.Int64s['cell_end_frame'] > LSelCell.Int64s['cell_start_frame'],
      'G1 reports synchronized frame span for transport alignment');
    Check(LGraphBass.Objects['selected_cell'].Strings['provider_key'] = 'voice:bass',
      'G1 bass inspection resolves voice:bass');

    { G2-a: Soft exception check (preference outside learned pitch range keeps solve valid) }
    LEvalReq := TJSONObject.Create([
      'wfc_script', 'prefer lead bars 2..3 pitch 120..127 weight 8 label "ultra_high_pref";',
      'origin', 'pascal']);
    try
      LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
      try
        Check(LEvalRes.Booleans['valid'], 'G2 soft exception remains valid=true');
        Check(not LEvalRes.Booleans['has_hard_contradiction'], 'G2 soft exception has_hard_contradiction=false');
        Check(LEvalRes.Booleans['has_soft_exceptions'], 'G2 soft exception surfaces has_soft_exceptions=true');
        Check((LEvalRes.Arrays['soft_exceptions'].Count >= 1) and
              (LEvalRes.Arrays['soft_exceptions'].Objects[0].Strings['rule_label'] = 'ultra_high_pref'),
          'G2 soft exception cites exact preference rule label');
      finally
        LEvalRes.Free;
      end;
    finally
      LEvalReq.Free;
    end;

    { G2-b: Targeted WFC direction edit (two identical runs -> bit-identical replay + untouched stems) }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-edit-a',
      'wfc_script', 'prefer lead bars 2..3 active weight 6 label "active_lead_pref";',
      'seed', 7777,
      'origin', 'pascal']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check((LBuiltReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'],
        'G2 valid WFC direction builds canonical instrumental_regenerate payload');
      LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
      LEnq.Free;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-edit-a', LLibDir);
    LEditJobA := ReadStudioJob(LCatalog, 'm5-wfc-edit-a');
    Check(LEditJobA.Strings['status'] = 'completed', 'G2 targeted WFC edit A completed');
    Check(LEditJobA.Objects['results'].Find('wfc_edit_trail') <> nil,
      'G2 emits wfc_edit_trail on results');
    Check(LEditJobA.Objects['results'].Objects['edit_report'].Find('wfc_edit_trail') <> nil,
      'G2 emits wfc_edit_trail on edit_report');

    { Verify deterministic replay on second run with identical seed/script }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-edit-b',
      'wfc_script', 'prefer lead bars 2..3 active weight 6 label "active_lead_pref";',
      'seed', 7777,
      'origin', 'mcp']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
      LEnq.Free;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-edit-b', LLibDir);
    LEditJobB := ReadStudioJob(LCatalog, 'm5-wfc-edit-b');
    Check(LEditJobB.Strings['status'] = 'completed', 'G2 targeted WFC edit B completed');
    Check(LEditJobA.Objects['results'].Objects['decisions'].Strings['sha256'] =
          LEditJobB.Objects['results'].Objects['decisions'].Strings['sha256'],
      'G2 native/pascal and mcp WFC edits produce bit-identical decision journals for same seed');
    Check(LEditJobA.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'] =
          LEditJobB.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'],
      'G2 native/pascal and mcp WFC edits produce bit-identical WAV output for same seed');

    { Verify every unarmed part (0=bass, 1=harmony, 3=kick, 4=snare, 5=hat) is bit-identical to parent }
    LAllUnrelatedExact := True;
    for I := 0 to 5 do
    begin
      if I = 2 then Continue; { Lead was armed }
      LBasePartSha := LBaseJob.Objects['results'].Arrays['parts'].Objects[I].Get('wav_sha256', LBaseJob.Objects['results'].Arrays['parts'].Objects[I].Get('sha256', ''));
      LEditPartSha := LEditJobA.Objects['results'].Arrays['parts'].Objects[I].Get('wav_sha256', LEditJobA.Objects['results'].Arrays['parts'].Objects[I].Get('sha256', ''));
      if LBasePartSha <> LEditPartSha then
      begin
        LAllUnrelatedExact := False;
        WriteLn('  [INFO] Part ', I, ' differed: ', LBasePartSha, ' vs ', LEditPartSha);
      end;
    end;
    Check(LAllUnrelatedExact, 'G2 all 5 unarmed stems remain 100% bit-identical to parent');

    { Verify TraceStudioJobSourceActivity works on regenerated child take (ReadStudioJob fallback) }
    LTrace := TraceStudioJobSourceActivity(LCatalog, 'm5-wfc-edit-a');
    Check(Length(LTrace.Stages) > 0, 'G2 TraceStudioJobSourceActivity traces regenerated child job cleanly');

    { G3: Genuinely impossible hard contradiction -> reject cleanly, preserve parent, recover asymmetrically }
    LCellIdx := 16;
    for I := 16 to 31 do
    begin
      LRuleEval := InspectStudioWfcGraph(LCatalog, 'm5-wfc-base', -1, I, 'lead');
      try
        if (LRuleEval.Find('selected_cell') <> nil) and
           (LRuleEval.Objects['selected_cell'].Strings['chosen_human'] <> 'Rest') then
        begin
          LCellIdx := I;
          Break;
        end;
      finally
        LRuleEval.Free;
      end;
    end;
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-impossible',
      'wfc_script', Format('lock lead cells %d..%d active label "high_lock"; lock lead cells %d..%d rest label "low_lock";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check(LBuiltReq = nil, 'G3 impossible lock pair returns nil job request (blocks mutation)');
      Check((LEvalRes <> nil) and (not LEvalRes.Booleans['valid']) and
            LEvalRes.Booleans['has_hard_contradiction'],
        'G3 impossible lock pair reports valid=false & has_hard_contradiction=true');
      LHardArr := LEvalRes.Arrays['hard_contradictions'];
      Check(LHardArr.Count >= 1, 'G3 reports at least one structured hard contradiction');
      LFoundHigh := False;
      LFoundLow := False;
      if LHardArr.Count > 0 then
      begin
        LConfRules := LHardArr.Objects[0].Arrays['conflicting_rules'];
        for I := 0 to LConfRules.Count - 1 do
        begin
          if Pos('high_lock', LConfRules.Strings[I]) > 0 then LFoundHigh := True;
          if Pos('low_lock', LConfRules.Strings[I]) > 0 then LFoundLow := True;
        end;
        Check(LHardArr.Objects[0].Strings['suggested_relaxation'] <> '',
          'G3 contradiction provides actionable suggested_relaxation');
      end;
      Check(LFoundHigh and LFoundLow, 'G3 contradiction cites BOTH high_lock and low_lock');
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;

    { Confirm last valid audition (m5-wfc-base) is untouched }
    FreeAndNil(LBaseJob);
    LBaseJob := ReadStudioJob(LCatalog, 'm5-wfc-base');
    LBaseMasterAfter := LBaseJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
    Check(LBaseMasterAfter = LBaseMasterSha, 'G3 last valid audition remains bit-identical after conflict');

    { Deterministic asymmetric recovery: keep high_lock HARD (lock active)
      and relax ONLY its opposing lock (low_lock -> prefer rest); verify recovered audio & deterministic replay. }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-recovered',
      'wfc_script', Format('lock lead cells %d..%d active label "kept_hard_lock"; prefer lead cells %d..%d rest weight 4 label "relaxed_opponent_pref";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      Check((LBuiltReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'] and
            (not LEvalRes.Booleans['has_hard_contradiction']) and
            (LEvalRes.Integers['effective_rule_count'] = 2),
        'G3 keeping one lock hard and relaxing only its opponent recovers cleanly with 2 rules');
      if LBuiltReq <> nil then
      begin
        LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
        LEnq.Free;
      end;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-recovered', LLibDir);
    LRecovJob := ReadStudioJob(LCatalog, 'm5-wfc-recovered');
    Check(LRecovJob.Strings['status'] = 'completed', 'G3 asymmetric recovered edit completes cleanly');
    LRecovShaA := LRecovJob.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];

    { Repeat asymmetric recovery -> bit-identical deterministic WAV }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm5-wfc-recovered-rep',
      'wfc_script', Format('lock lead cells %d..%d active label "kept_hard_lock"; prefer lead cells %d..%d rest weight 4 label "relaxed_opponent_pref";',
        [LCellIdx, LCellIdx, LCellIdx, LCellIdx]),
      'seed', 7777,
      'origin', 'operator']);
    LEvalRes := nil; LBuiltReq := nil; LRecovJob2 := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LEvalReq, LEvalRes);
      if LBuiltReq <> nil then
      begin
        LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
        LEnq.Free;
      end;
    finally
      LBuiltReq.Free; LEvalRes.Free; LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-recovered-rep', LLibDir);
    LRecovJob2 := ReadStudioJob(LCatalog, 'm5-wfc-recovered-rep');
    try
      LRecovShaB := LRecovJob2.Objects['results'].Arrays['outputs'].Objects[0].Strings['wav_sha256'];
      Check((LRecovJob2.Strings['status'] = 'completed') and (LRecovShaA = LRecovShaB),
        'G3 asymmetric recovered edit replays deterministically bit-identical');
    finally
      LRecovJob2.Free;
    end;

    { G2 Scope Validation: unknown section, ambiguous role, out-of-range bars, inclusive end_bar & 1-bar section }
    WriteLn('=== Test 3 (G2 Scope & Single-Source Rules): Strict Ranges, Disjoint Gaps, 1/33/64 Rules ===');
    LRejected := False;
    LEvalReq := TJSONObject.Create(['wfc_script', 'prefer lead section nonexistent active weight 6;']);
    try
      try
        LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
        LEvalRes.Free;
      except
        on EAudio do LRejected := True;
      end;
    finally
      LEvalReq.Free;
    end;
    Check(LRejected, 'G2 rejects unknown section "nonexistent" instead of widening to full song');

    LRejected := False;
    LEvalReq := TJSONObject.Create(['wfc_script', 'prefer lead bars 900..901 active weight 6;']);
    try
      try
        LEvalRes := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LEvalReq);
        LEvalRes.Free;
      except
        on EAudio do LRejected := True;
      end;
    finally
      LEvalReq.Free;
    end;
    Check(LRejected, 'G2 rejects out-of-range bars 900..901 instead of clamping to last cell');

    { Verify inclusive section end_bar contract: bars 8..19 -> cells 64..159, 1-bar section -> 8 cells, ambiguous role rejected }
    LTestSecs := TJSONArray.Create([
      TJSONObject.Create(['section_id', 'sec-1-theme_a', 'role', 'theme_a', 'start_bar', 4, 'end_bar', 7]),
      TJSONObject.Create(['section_id', 'sec-2-contrast_b', 'role', 'contrast_b', 'start_bar', 8, 'end_bar', 19]),
      TJSONObject.Create(['section_id', 'sec-3-theme_a_ret', 'role', 'theme_a', 'start_bar', 20, 'end_bar', 23]),
      TJSONObject.Create(['section_id', 'sec-4-onebar', 'role', 'outro', 'start_bar', 24, 'end_bar', 24])
    ]);
    try
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section sec-2-contrast_b active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              (LDecodedN.Directives[0].StartBar = 8) and (LDecodedN.Directives[0].EndBar = 19),
          'G2 inclusive section sec-2-contrast_b resolves exact bars 8..19 (cells 64..159)');
        Check(TryResolveDirectiveCellSpan(LDecodedN.Directives[0], 8, 216, LTestS, LTestE, LDecodeErr) and
              (LTestS = 64) and (LTestE = 159),
          Format('G2 sec-2-contrast_b spans exact cells 64..159 (got %d..%d)', [LTestS, LTestE]));
      finally
        LRuleReq.Free;
      end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section sec-4-onebar active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              TryResolveDirectiveCellSpan(LDecodedN.Directives[0], 8, 216, LTestS, LTestE, LDecodeErr) and
              (LTestS = 192) and (LTestE = 199),
          Format('G2 1-bar section sec-4-onebar spans exact 8 cells 192..199 (got %d..%d)', [LTestS, LTestE]));
      finally
        LRuleReq.Free;
      end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section theme_a active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('Ambiguous', LDecodeErr) > 0) and
              (Pos('sec-1-theme_a', LDecodeErr) > 0) and
              (Pos('sec-3-theme_a_ret', LDecodeErr) > 0),
          'G2 rejects ambiguous section role and lists exact matching section_ids: ' + LDecodeErr);
      finally
        LRuleReq.Free;
      end;
    finally
      LTestSecs.Free;
    end;

    { Verify composition_sections[].kind (actual studio schema key) + strict negative/partial/non-int JSON bounds }
    LTestSecs := TJSONArray.Create([
      TJSONObject.Create(['section_id', 'sec-k-1', 'kind', 'theme_a', 'start_bar', 0, 'end_bar', 3]),
      TJSONObject.Create(['section_id', 'sec-k-2', 'kind', 'contrast_b', 'start_bar', 4, 'end_bar', 7]),
      TJSONObject.Create(['section_id', 'sec-k-3', 'kind', 'theme_a', 'start_bar', 8, 'end_bar', 11])
    ]);
    try
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section contrast_b active weight 6;']);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              (LDecodedN.Directives[0].StartBar = 4) and (LDecodedN.Directives[0].EndBar = 7),
          'G2 resolves unique composition_sections[].kind ("contrast_b") to exact bars 4..7');
      finally
        LRuleReq.Free;
      end;
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section theme_a active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('Ambiguous', LDecodeErr) > 0) and
              (Pos('sec-k-1', LDecodeErr) > 0) and (Pos('sec-k-3', LDecodeErr) > 0),
          'G2 rejects ambiguous composition_sections[].kind ("theme_a") with matching IDs');
      finally
        LRuleReq.Free;
      end;
    finally
      LTestSecs.Free;
    end;

    { Strict JSON bound rejection: start_bar=-2/end_bar=-2, partial unset, fractional bound }
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', -2, 'end_bar', -2, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects negative JSON bounds start_bar=-2, end_bar=-2 instead of defaulting to full song');
    finally
      LRuleReq.Free;
    end;
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', -1, 'end_bar', 3, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects partial unset JSON bounds start_bar=-1, end_bar=3');
    finally
      LRuleReq.Free;
    end;
    LRuleReq := TJSONObject.Create([
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_cell', 1.5, 'end_cell', 4, 'density', 'active'])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects fractional JSON cell bound start_cell=1.5');
    finally
      LRuleReq.Free;
    end;

    { Verify single-authoritative representation: dual wfc_script + wfc_directives rejected; 1, 33, 64 rules keep exact count }
    LRuleReq := TJSONObject.Create([
      'wfc_script', 'prefer lead bars 1..1 active weight 6;',
      'wfc_directives', TJSONArray.Create([
        TJSONObject.Create(['strength', 'prefer', 'kind', 'density', 'role', 'lead', 'start_bar', 1, 'end_bar', 1, 'density', 'active', 'weight', 6])])]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects ambiguous payload containing both wfc_script and wfc_directives');
    finally
      LRuleReq.Free;
    end;

    for LRuleN in [1, 33, 64] do
    begin
      LBigScript := 'seed 4242;'#10;
      for I := 1 to LRuleN do
        LBigScript := LBigScript + Format('prefer lead bars 1..1 active weight 5 label "r_%d";'#10, [I]);
      LRuleReq := TJSONObject.Create(['wfc_script', LBigScript, 'origin', 'mcp']);
      LRuleEval := nil; LRuleBuilt := nil;
      try
        LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
        Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and (LRuleEval.Integers['effective_rule_count'] = LRuleN),
          Format('G2 %d-rule preview builds cleanly with exact effective_rule_count=%d', [LRuleN, LRuleN]));
        LNoteEditObj := LRuleBuilt.Objects['note_edit'];
        Check((LNoteEditObj.Find('wfc_script') = nil) and
              (LNoteEditObj.Find('wfc_script_display') <> nil) and
              (LNoteEditObj.Arrays['wfc_directives'].Count = LRuleN),
          Format('G2 %d-rule queued note_edit stores only authoritative wfc_directives + display text', [LRuleN]));
        Check(DecodeWfcEditScriptJSON(LNoteEditObj, nil, LScriptN, LDecodeErr) and
              (Length(LScriptN.Directives) = LRuleN) and
              (LScriptN.Seed = 4242) and
              (LScriptN.Directives[0].Origin = 'mcp') and
              (LScriptN.Directives[0].Weight = 5),
          Format('G2 %d-rule worker decode preserves exact count, seed, origin & weight (no doubling)', [LRuleN]));
      finally
        LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
      end;
    end;

    { 65 rules rejected }
    LBigScript := '';
    for I := 1 to 65 do
      LBigScript := LBigScript + Format('prefer lead bars 1..1 active weight 5 label "r_%d";'#10, [I]);
    LRuleReq := TJSONObject.Create(['wfc_script', LBigScript]);
    try
      Check(not DecodeWfcEditScriptJSON(LRuleReq, nil, LDecodedN, LDecodeErr),
        'G2 rejects 65-rule script above 64-rule limit');
    finally
      LRuleReq.Free;
    end;

    { G2 Disjoint spans preserve gap cells bit-exact (bars 1..1 and bars 4..4 -> gap bars 2..3 untouched!) }
    LRuleReq := TJSONObject.Create([
      'job_id', 'm5-wfc-disjoint',
      'wfc_script', 'prefer lead bars 1..1 active weight 6 label "early"; prefer lead bars 4..4 active weight 6 label "late";',
      'seed', 7788,
      'origin', 'pascal']);
    LRuleEval := nil; LRuleBuilt := nil; LDisjJob := nil;
    try
      LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
      Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 2) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 15) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 32) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 39),
        'G2 disjoint edits emit 2 exact non-overlapping resolved_spans (8..15 and 32..39)');
      LEnq := EnqueueStudioJob(LCatalog, LRuleBuilt);
      LEnq.Free;
    finally
      LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-disjoint', LLibDir);
    LDisjJob := ReadStudioJob(LCatalog, 'm5-wfc-disjoint');
    try
      Check(LDisjJob.Strings['status'] = 'completed', 'G2 disjoint-span edit completes cleanly');
      { Compare gap cells 16..31 (bars 2..3) in decisions journal -> must be 100% identical }
      LBaseDecStream := OpenStudioDecisionJournal(LCatalog, LBaseJob.Objects['results'].Objects['decisions']);
      LDisjDecStream := OpenStudioDecisionJournal(LCatalog, LDisjJob.Objects['results'].Objects['decisions']);
      try
        LBaseReader := TMusicDecisionReader.Create(LBaseDecStream);
        LDisjReader := TMusicDecisionReader.Create(LDisjDecStream);
        try
          LBaseToksLead := nil; LDisjToksLead := nil;
          while LBaseReader.TryNext(LBaseChunk) do
            for I := 0 to High(LBaseChunk.Cells) do
            begin
              LCellIdx := Length(LBaseToksLead);
              SetLength(LBaseToksLead, LCellIdx + 1);
              if (Length(LBaseChunk.Cells[I].Parts) > 2) and (Length(LBaseChunk.Cells[I].Parts[2].Tones) > 0) then
                LBaseToksLead[LCellIdx] := IntToStr(Ord(LBaseChunk.Cells[I].Parts[2].Action)) + ':' + IntToStr(LBaseChunk.Cells[I].Parts[2].Tones[0].Pitch)
              else
                LBaseToksLead[LCellIdx] := IntToStr(Ord(LBaseChunk.Cells[I].Parts[2].Action));
            end;
          while LDisjReader.TryNext(LDisjChunk) do
            for I := 0 to High(LDisjChunk.Cells) do
            begin
              LCellIdx := Length(LDisjToksLead);
              SetLength(LDisjToksLead, LCellIdx + 1);
              if (Length(LDisjChunk.Cells[I].Parts) > 2) and (Length(LDisjChunk.Cells[I].Parts[2].Tones) > 0) then
                LDisjToksLead[LCellIdx] := IntToStr(Ord(LDisjChunk.Cells[I].Parts[2].Action)) + ':' + IntToStr(LDisjChunk.Cells[I].Parts[2].Tones[0].Pitch)
              else
                LDisjToksLead[LCellIdx] := IntToStr(Ord(LDisjChunk.Cells[I].Parts[2].Action));
            end;
          LGapExact := (Length(LBaseToksLead) = Length(LDisjToksLead)) and (Length(LBaseToksLead) >= 40);
          if LGapExact then
            for I := 16 to 31 do
              if LBaseToksLead[I] <> LDisjToksLead[I] then
              begin
                LGapExact := False;
                Break;
              end;
          Check(LGapExact, 'G2 disjoint edit preserves gap bars 2..3 (cells 16..31) 100% bit-identical');
        finally
          LDisjReader.Free; LBaseReader.Free;
        end;
      finally
        LDisjDecStream.Free; LBaseDecStream.Free;
      end;
      LGraphChild := InspectStudioWfcGraph(LCatalog, 'm5-wfc-disjoint', 1, 8, 'lead', 'graph1:voice:lead');
      Check((LGraphChild.Find('selected_cell') <> nil) and
            (LGraphChild.Objects['selected_cell'].Arrays['active_constraints'].Count >= 1) and
            (LGraphChild.Objects['selected_cell'].Arrays['active_constraints'].Objects[0].Get('label', '') = 'early'),
        'G1 inspecting edited child job surfaces persisted active_constraints instead of empty list');
    finally
      LDisjJob.Free;
    end;

    { G2/C3 Adjacent & Overlapping Multi-Role Spans:
      1) Overlapping Lead [8..23] + Bass [16..31] decomposes into 3 elementary intervals with exact per-span roles.
      2) Adjacent Lead [8..23] + Bass [24..39] executes strictly per-interval so Lead NEVER changes in [24..39]
         and Bass NEVER changes in [8..23]! }
    LRuleReq := TJSONObject.Create([
      'wfc_script', 'prefer lead cells 8..23 active weight 6 label "ov_lead"; prefer bass cells 16..31 active weight 6 label "ov_bass";',
      'seed', 7791,
      'origin', 'pascal']);
    LRuleEval := nil;
    try
      LRuleEval := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LRuleReq);
      Check((LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 3) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 15) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[2]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 16) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 23) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[2]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Integers['start_cell'] = 24) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Integers['end_cell'] = 31) and
            (LRuleEval.Arrays['resolved_spans'].Objects[2].Arrays['armed_parts'].Booleans[0]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[2].Arrays['armed_parts'].Booleans[2]),
        'G2/C3 overlapping Lead [8..23] + Bass [16..31] decomposes into 3 exact role-scoped elementary intervals');
    finally
      LRuleEval.Free; LRuleReq.Free;
    end;

    LRuleReq := TJSONObject.Create([
      'job_id', 'm5-wfc-adjacent-roles',
      'wfc_script', 'prefer lead cells 8..23 active weight 8 label "adj_lead"; prefer bass cells 24..39 active weight 8 label "adj_bass";',
      'seed', 7792,
      'origin', 'pascal']);
    LRuleEval := nil; LRuleBuilt := nil; LDisjJob := nil;
    try
      LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
      Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and
            (LRuleEval.Arrays['resolved_spans'].Count = 2) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['start_cell'] = 8) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Integers['end_cell'] = 23) and
            (LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[2]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[0].Arrays['armed_parts'].Booleans[0]) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['start_cell'] = 24) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Integers['end_cell'] = 39) and
            (LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[0]) and
            (not LRuleEval.Arrays['resolved_spans'].Objects[1].Arrays['armed_parts'].Booleans[2]),
        'G2/C3 adjacent Lead [8..23] + Bass [24..39] stays split into 2 role-scoped spans (never merged)');
      LEnq := EnqueueStudioJob(LCatalog, LRuleBuilt);
      LEnq.Free;
    finally
      LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm5-wfc-adjacent-roles', LLibDir);
    LDisjJob := ReadStudioJob(LCatalog, 'm5-wfc-adjacent-roles');
    try
      Check(LDisjJob.Strings['status'] = 'completed', 'G2/C3 adjacent multi-role edit completes cleanly');
      TestPerformedScope(LCatalog, 4, False, False, False);
      TestPerformedScope(LCatalog, 8, False, False, False);
      TestPerformedScope(LCatalog, 4, False, True, False);
      TestPerformedScope(LCatalog, 8, False, True, False);
      TestPerformedScope(LCatalog, 8, True, True, False);
      TestPerformedScope(LCatalog, 8, False, False, True);
      LBaseDecStream := OpenStudioDecisionJournal(LCatalog, LBaseJob.Objects['results'].Objects['decisions']);
      LDisjDecStream := OpenStudioDecisionJournal(LCatalog, LDisjJob.Objects['results'].Objects['decisions']);
      try
        LBaseReader := TMusicDecisionReader.Create(LBaseDecStream);
        LDisjReader := TMusicDecisionReader.Create(LDisjDecStream);
        try
          LBaseToksLead := nil; LDisjToksLead := nil;
          LGapExact := True;
          LCellIdx := 0;
          while LBaseReader.TryNext(LBaseChunk) and LDisjReader.TryNext(LDisjChunk) do
          begin
            if Length(LBaseChunk.Cells) <> Length(LDisjChunk.Cells) then
            begin
              LGapExact := False;
              Break;
            end;
            for I := 0 to High(LBaseChunk.Cells) do
            begin
              { Bass (part 0) MUST be identical outside [24..39]; Lead (part 2) MUST be identical outside [8..23];
                Harmony (part 1) & Drums (parts 3..5) MUST be identical everywhere! }
              for J := 0 to Min(High(LBaseChunk.Cells[I].Parts), High(LDisjChunk.Cells[I].Parts)) do
              begin
                if (J = 0) and (LCellIdx >= 24) and (LCellIdx <= 39) then Continue;
                if (J = 2) and (LCellIdx >= 8) and (LCellIdx <= 23) then Continue;
                if (LBaseChunk.Cells[I].Parts[J].Action <> LDisjChunk.Cells[I].Parts[J].Action) or
                   (Length(LBaseChunk.Cells[I].Parts[J].Tones) <> Length(LDisjChunk.Cells[I].Parts[J].Tones)) or
                   ((Length(LBaseChunk.Cells[I].Parts[J].Tones) > 0) and
                    (LBaseChunk.Cells[I].Parts[J].Tones[0].Pitch <> LDisjChunk.Cells[I].Parts[J].Tones[0].Pitch)) then
                begin
                  LGapExact := False;
                  WriteLn(Format('  UNEXPECTED ROLE MUTATION at cell %d part %d', [LCellIdx, J]));
                  Break;
                end;
              end;
              if not LGapExact then Break;
              Inc(LCellIdx);
            end;
            if not LGapExact then Break;
          end;
          Check(LGapExact and (LCellIdx >= 40),
            'G2/C3 adjacent Lead [8..23] + Bass [24..39] leaves Lead untouched in [24..39], Bass untouched in [8..23], and all other roles untouched everywhere');
        finally
          LDisjReader.Free; LBaseReader.Free;
        end;
      finally
        LDisjDecStream.Free; LBaseDecStream.Free;
      end;
      { Full logical + performed + raw pre-boundary WAV verification on adjacent case }
      LMultiSpans := LDisjJob.Objects['request'].Objects['note_edit'].Arrays['resolved_spans'];
      VerifyFullMultiRoleScope(LCatalog, 'm5-wfc-base', 'm5-wfc-adjacent-roles',
        'G2/C3 adjacent (Lead 1..2 + Bass 3..4)', LBaseJob, LDisjJob,
        LMultiSpans.Objects[0].Int64s['start_frame'], LMultiSpans.Objects[0].Int64s['end_frame'],
        LMultiSpans.Objects[1].Int64s['start_frame'], LMultiSpans.Objects[1].Int64s['end_frame']);
    finally
      LDisjJob.Free;
    end;

    { Real mixed-role worker runs: Overlapping, Reversed-Order, and Gapped spans! }
    for LRuleN := 0 to 2 do
    begin
      case LRuleN of
        0: LBigScript := 'prefer lead bars 1..3 active weight 6 label "ov_lead"; prefer bass bars 2..4 rest weight 6 label "ov_bass";';
        1: LBigScript := 'prefer bass bars 3..4 rest weight 6 label "rev_bass"; prefer lead bars 1..2 active weight 6 label "rev_lead";';
        2: LBigScript := 'prefer lead bars 1..1 active weight 6 label "gap_lead"; prefer bass bars 4..4 rest weight 6 label "gap_bass";';
      end;
      LRuleReq := TJSONObject.Create([
        'job_id', 'm5-wfc-multi-' + IntToStr(LRuleN),
        'wfc_script', LBigScript,
        'seed', 7793 + LRuleN,
        'origin', 'pascal']);
      LRuleEval := nil; LRuleBuilt := nil; LDisjJob := nil;
      try
        LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
        Check((LRuleBuilt <> nil) and (LRuleEval <> nil) and LRuleEval.Get('valid', False),
          'G2/C3 multi-role case ' + IntToStr(LRuleN) + ' builds cleanly');
        LEnq := EnqueueStudioJob(LCatalog, LRuleBuilt);
        LEnq.Free;
      finally
        LRuleBuilt.Free; LRuleEval.Free; LRuleReq.Free;
      end;
      RunStudioWorker(LCatalog, 'm5-wfc-multi-' + IntToStr(LRuleN), LLibDir);
      LDisjJob := ReadStudioJob(LCatalog, 'm5-wfc-multi-' + IntToStr(LRuleN));
      try
        Check(LDisjJob.Strings['status'] = 'completed',
          'G2/C3 multi-role case ' + IntToStr(LRuleN) + ' completes cleanly');
        LMultiSpans := LDisjJob.Objects['request'].Objects['note_edit'].Arrays['resolved_spans'];
        LL0 := -1; LL1 := -1; LB0 := -1; LB1 := -1;
        for I := 0 to LMultiSpans.Count - 1 do
        begin
          if LMultiSpans.Objects[I].Arrays['armed_parts'].Booleans[2] then
          begin
            if (LL0 < 0) or (LMultiSpans.Objects[I].Int64s['start_frame'] < LL0) then
              LL0 := LMultiSpans.Objects[I].Int64s['start_frame'];
            if LMultiSpans.Objects[I].Int64s['end_frame'] > LL1 then
              LL1 := LMultiSpans.Objects[I].Int64s['end_frame'];
          end;
          if LMultiSpans.Objects[I].Arrays['armed_parts'].Booleans[0] then
          begin
            if (LB0 < 0) or (LMultiSpans.Objects[I].Int64s['start_frame'] < LB0) then
              LB0 := LMultiSpans.Objects[I].Int64s['start_frame'];
            if LMultiSpans.Objects[I].Int64s['end_frame'] > LB1 then
              LB1 := LMultiSpans.Objects[I].Int64s['end_frame'];
          end;
        end;
        VerifyFullMultiRoleScope(LCatalog, 'm5-wfc-base', 'm5-wfc-multi-' + IntToStr(LRuleN),
          'G2/C3 multi-role case ' + IntToStr(LRuleN), LBaseJob, LDisjJob, LL0, LL1, LB0, LB1);
      finally
        LDisjJob.Free;
      end;
    end;

    { G2 Conflicting Location Selectors: reject bars + section mismatch on preview,
      queue, forward/reversed text, and JSON while preserving matching round-trip bounds! }
    LTestSecs := TJSONArray.Create([
      TJSONObject.Create(['section_id', 'sec-2-contrast_b', 'kind', 'contrast_b',
        'start_bar', 8, 'end_bar', 19])]);
    try
      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead bars 1..2 section sec-2-contrast_b active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('conflicting', LowerCase(LDecodeErr)) > 0),
          'G2 rejects conflicting bars + section in forward text: ' + LDecodeErr);
      finally LRuleReq.Free; end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead section sec-2-contrast_b bars 1..2 active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('conflicting', LowerCase(LDecodeErr)) > 0),
          'G2 rejects conflicting section + bars in reversed text: ' + LDecodeErr);
      finally LRuleReq.Free; end;

      LRuleReq := TJSONObject.Create(['wfc_script', 'prefer lead bars 1..2 bars 3..4 active weight 6;']);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('duplicate', LowerCase(LDecodeErr)) > 0),
          'G2 rejects duplicate bars selector in text: ' + LDecodeErr);
      finally LRuleReq.Free; end;

      LRuleReq := TJSONObject.Create([
        'wfc_directives', TJSONArray.Create([
          TJSONObject.Create(['strength', 'prefer', 'role', 'lead', 'kind', 'density',
            'density', 'active', 'section_id', 'sec-2-contrast_b', 'start_bar', 1, 'end_bar', 2])])]);
      try
        Check((not DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr)) and
              (Pos('conflicting', LowerCase(LDecodeErr)) > 0),
          'G2 rejects contradictory JSON section_id + bars: ' + LDecodeErr);
      finally LRuleReq.Free; end;

      LRuleReq := TJSONObject.Create([
        'wfc_directives', TJSONArray.Create([
          TJSONObject.Create(['strength', 'prefer', 'role', 'lead', 'kind', 'density',
            'density', 'active', 'section_id', 'sec-2-contrast_b', 'start_bar', 8, 'end_bar', 19])])]);
      try
        Check(DecodeWfcEditScriptJSON(LRuleReq, LTestSecs, LDecodedN, LDecodeErr) and
              (Length(LDecodedN.Directives) = 1) and
              (LDecodedN.Directives[0].StartBar = 8) and (LDecodedN.Directives[0].EndBar = 19),
          'G2 preserves round-trip decoding of matching resolved section_id + bar bounds');
      finally LRuleReq.Free; end;
    finally
      LTestSecs.Free;
    end;

    { Also test real preview + queue rejection on m5-wfc-base's actual composition_sections }
    if (LBaseJob.Objects['results'].Find('composition_sections') <> nil) and
       (LBaseJob.Objects['results'].Arrays['composition_sections'].Count > 0) then
    begin
      LFirstSecId := LBaseJob.Objects['results'].Arrays['composition_sections'].Objects[0].Strings['section_id'];
      LFirstSecS := LBaseJob.Objects['results'].Arrays['composition_sections'].Objects[0].Integers['start_bar'];
      LFirstSecE := LBaseJob.Objects['results'].Arrays['composition_sections'].Objects[0].Integers['end_bar'];
      LRuleReq := TJSONObject.Create([
        'job_id', 'm5-wfc-bad-conflict',
        'wfc_script', Format('prefer lead bars %d..%d section %s active weight 6;',
          [LFirstSecE + 1, LFirstSecE + 2, LFirstSecId]),
        'seed', 7799, 'origin', 'pascal']);
      LRejected := False;
      try
        LRuleEval := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LRuleReq);
        try
          LRejected := not LRuleEval.Get('valid', True);
        finally
          LRuleEval.Free;
        end;
      except
        on EAudio do LRejected := True;
      end;
      Check(LRejected, 'G2 live preview rejects conflicting bars + real section "' + LFirstSecId + '"');
      LRejected := False;
      LRuleEval := nil; LRuleBuilt := nil;
      try
        LRuleBuilt := BuildStudioWfcEditJobRequest(LCatalog, 'm5-wfc-base', LRuleReq, LRuleEval);
        LRuleBuilt.Free; LRuleEval.Free;
      except
        on EAudio do LRejected := True;
      end;
      Check(LRejected, 'G2 live queue rejects conflicting bars + real section "' + LFirstSecId + '"');
      LRuleReq.Free;

      { Round-trip matching section + exact bounds on live preview succeeds }
      LRuleReq := TJSONObject.Create([
        'wfc_directives', TJSONArray.Create([
          TJSONObject.Create(['strength', 'prefer', 'role', 'lead', 'kind', 'density',
            'density', 'active', 'section_id', LFirstSecId,
            'start_bar', LFirstSecS, 'end_bar', LFirstSecE])]),
        'seed', 7799, 'origin', 'pascal']);
      try
        LRuleEval := EvaluateStudioWfcEdit(LCatalog, 'm5-wfc-base', LRuleReq);
        try
          Check(LRuleEval.Get('valid', False),
            'G2 live preview accepts matching round-trip section + exact bounds');
        finally
          LRuleEval.Free;
        end;
      finally
        LRuleReq.Free;
      end;
    end;

    { G3 Alias-Safety Probe: unrelated inherited policy survives CompileWfcEditScriptToPolicies even when aliased }
    SetLength(LTestPolIn, 1);
    LTestPolIn[0] := Default(TInstrumentalProviderPolicy);
    LTestPolIn[0].Key := 'bass';
    SetLength(LTestPolIn[0].Scopes, 1);
    LTestPolIn[0].Scopes[0] := Default(TInstrumentalControlScope);
    LTestPolIn[0].Scopes[0].TicksPerQuarter := 480;
    LTestPolIn[0].Scopes[0].StepTicks := 240;
    LTestPolIn[0].Scopes[0].StartTick := 0;
    LTestPolIn[0].Scopes[0].EndTick := 3840;
    LTestPolIn[0].Scopes[0].Origin := 'inherited_bass_lock';
    LTestPolIn[0].Scopes[0].HasDomain := True;
    SetLength(LTestPolIn[0].Scopes[0].AllowedTokens, 1);
    LTestPolIn[0].Scopes[0].AllowedTokens[0] := 'wme1:1:r';
    LBaseLeadTok := LSelCell.Strings['chosen_token'];
    LScriptN := Default(TWfcEditScript);
    LScriptN.Origin := 'operator';
    SetLength(LScriptN.Directives, 0);
    { Test both aliased and separate output variables }
    LTestPolOut := nil;
    CompileWfcEditScriptToPolicies([], [], 480, 240, 8, 48, LScriptN, LTestPolIn, LTestPolOut,
      LTestS, LTestE, LTestParts, LTestHarm, LTestRhy);
    Check((Length(LTestPolOut) = 1) and (LTestPolOut[0].Key = 'bass') and
          (Length(LTestPolOut[0].Scopes) = 1) and (LTestPolOut[0].Scopes[0].Origin = 'inherited_bass_lock'),
      'G3 separate output preserves unrelated inherited hard lock');
    CompileWfcEditScriptToPolicies([], [], 480, 240, 8, 48, LScriptN, LTestPolIn, LTestPolIn,
      LTestS, LTestE, LTestParts, LTestHarm, LTestRhy);
    Check((Length(LTestPolIn) = 1) and (LTestPolIn[0].Key = 'bass') and
          (Length(LTestPolIn[0].Scopes) = 1) and (LTestPolIn[0].Scopes[0].Origin = 'inherited_bass_lock') and
          (LBaseLeadTok <> ''),
      'G3 aliased CompileWfcEditScriptToPolicies also preserves unrelated inherited hard lock');
    { Finding 2 End-to-End Keep Discovery -> Child Style Save -> Immutable Parent Check -> Reopen }
    LRuleReq := TJSONObject.Create([
      'format', 'pythian.studio.style.write.v1',
      'job_id', 'm5-wfc-base',
      'name', 'Kept Discovery Parent Base']);
    try
      LRuleEval := SaveStudioStyle(LCatalog, LRuleReq);
      LRuleEval.Free;
    finally
      LRuleReq.Free;
    end;

    { Finding 4c: Claimed kept_discovery whose relation_id does not exist in parent job MUST be rejected }
    LRuleReq := TJSONObject.Create([
      'format', 'pythian.studio.style.write.v1',
      'job_id', 'm5-wfc-base',
      'name', 'Kept Discovery Bogus Rejected',
      'keep_relationships', TJSONArray.Create([
        TJSONObject.Create([
          'kind', 'answer_return',
          'relation_id', 'ca:test_src@48000:0..96000:s4->12x4',
          'role', 'lead',
          'phrase_index', -1,
          'weight', 6,
          'locked', True,
          'source_span', 'test_src [0..96000) @48000Hz',
          'label', 'bogus_discovery_rejected'])])]);
    try
      LRejected := False;
      try
        LRuleEval := SaveStudioStyle(LCatalog, LRuleReq);
        LRuleEval.Free;
      except
        on EAudio do LRejected := True;
      end;
      Check(LRejected, 'F4c Keep Discovery rejects nonexistent relation_id claimed as kept_discovery');
    finally
      LRuleReq.Free;
    end;

    { Explicit authored_guidance saves cleanly as single canonical kept_relationships (no duplicate kept_behavior_bundle) }
    LRuleReq := TJSONObject.Create([
      'format', 'pythian.studio.style.write.v1',
      'job_id', 'm5-wfc-base',
      'name', 'Kept Discovery Child v1',
      'keep_relationships', TJSONArray.Create([
        TJSONObject.Create([
          'kind', 'answer_return',
          'relation_id', 'ca:test_src@48000:0..96000:s4->12x4',
          'origin', 'authored_guidance',
          'role', 'lead',
          'phrase_index', -1,
          'weight', 6,
          'locked', True,
          'source_span', 'test_src [0..96000) @48000Hz',
          'label', 'kept_call_answer_child'])])]);
    try
      LRuleEval := SaveStudioStyle(LCatalog, LRuleReq);
      try
        Check((LRuleEval.Find('kept_relationships') <> nil) and
              (LRuleEval.Arrays['kept_relationships'].Count = 1) and
              (LRuleEval.Arrays['kept_relationships'].Objects[0].Get('origin', '') = 'authored_guidance') and
              (LRuleEval.Arrays['kept_relationships'].Objects[0].Get('source_job_id', '') = 'm5-wfc-base') and
              (LRuleEval.Arrays['kept_relationships'].Objects[0].Get('locked', False)),
          'F4 Keep Discovery persists canonical kept_relationships with explicit origin & source_job_id');
        Check(LRuleEval.Find('kept_behavior_bundle') = nil,
          'F4 Keep Discovery does not emit duplicate auto-generated kept_behavior_bundle');
      finally
        LRuleEval.Free;
      end;
      { Attempting to overwrite the same style name with a kept discovery MUST be rejected }
      LRejected := False;
      try
        LRuleEval := SaveStudioStyle(LCatalog, LRuleReq);
        LRuleEval.Free;
      except
        on EAudio do LRejected := True;
      end;
      Check(LRejected, 'F2 Keep Discovery rejects overwriting an existing style name (parents stay immutable)');
    finally
      LRuleReq.Free;
    end;
  finally
    LGraphChild.Free;
    LGraphL3.Free;
    LGraphL2.Free;
    LGraphBass.Free;
    LGraphLead.Free;
    LRecovJob.Free;
    LEditJobB.Free;
    LEditJobA.Free;
    LBaseJob.Free;
    LProj.Free;
    LDisc.Free;
  end;
end;

procedure TestFinding1And2ScopedRelationshipDirectives;
var
  LMockRes, LPhr0, LPhr1, LPhr3, LRepObj, LExObj, LLinkObj: TJSONObject;
  LPhrArr: TJSONArray;
  LScript, LScript2: TWfcEditScript;
  LRep: TResolvedRelationshipSpansReport;
  LErr, LRelP3, LFormatted: String;
  LEmptyModels: array of TWfcSequenceModel;
  LEmptyLabels: array of String;
  LEmptyStates: TWfcCellStateMatrix;
  LRelDirs: TRelationshipDirectives;
begin
  WriteLn('=== Test 3 (Findings 1 & 2): Strict Scoped Relationship Spans, RelationId, Mute & Cell Decoupling ===');
  LEmptyModels := nil; LEmptyLabels := nil; LEmptyStates := nil;

  { Construct deterministic phrase_graph fixture:
    - Phrase 0 (bars 0..1, cells 0..15): unlinked (link_choice = 'local')
    - Phrase 2 (bars 4..5, cells 32..47): linked answer at step 0 (tests step-0 boundary -> cell 31 in bar 3)
    - Phrase 3 (bars 6..7, cells 48..63): linked answer at step 12 (pre-answer rest = cell 59 in bar 7!) }
  LRelP3 := MakeSourceRelationId(mrkCallAnswer, 'src_fixture', 48000, 100000, 340000, 4, 12, 4);
  LMockRes := TJSONObject.Create;
  try
    LMockRes.Add('decisions', TJSONObject.Create(['cells', Int64(64)]));
    LPhrArr := TJSONArray.Create;
    LPhr0 := TJSONObject.Create(['phrase', 0, 'start_bar', 0, 'end_bar', 1,
      'reply', TJSONObject.Create(['link_choice', 'local'])]);
    LPhrArr.Add(LPhr0);

    LPhr1 := TJSONObject.Create(['phrase', 2, 'start_bar', 4, 'end_bar', 5]);
    LLinkObj := TJSONObject.Create(['first_step', 0, 'second_step', 0, 'steps', 4, 'similarity_1000', 800]);
    LExObj := TJSONObject.Create(['source_id', 'src_fixture', 'sample_rate', 48000,
      'first_frame', Int64(10000), 'end_frame', Int64(90000), 'reply_link', LLinkObj]);
    LRepObj := TJSONObject.Create(['link_choice', 'linked', 'example', LExObj]);
    LPhr1.Add('reply', LRepObj);
    LPhrArr.Add(LPhr1);

    LPhr3 := TJSONObject.Create(['phrase', 3, 'start_bar', 6, 'end_bar', 7]);
    LLinkObj := TJSONObject.Create(['first_step', 4, 'second_step', 12, 'steps', 4, 'similarity_1000', 910]);
    LExObj := TJSONObject.Create(['source_id', 'src_fixture', 'sample_rate', 48000,
      'first_frame', Int64(100000), 'end_frame', Int64(340000), 'reply_link', LLinkObj]);
    LRepObj := TJSONObject.Create(['link_choice', 'linked', 'example', LExObj]);
    LPhr3.Add('reply', LRepObj);
    LPhrArr.Add(LPhr3);
    LMockRes.Add('phrase_graph', TJSONObject.Create(['phrases', LPhrArr]));

    { Adverse 1a: require on unlinked bars 0..1 MUST hard-block (never silently drop!) }
    Check(ParseWfcDirectionScript('require harmony bars 0..1 rest_before_answer label "req_unlinked";', LScript, LErr),
      'F1a parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 1) and (Length(LScript.Directives) = 0),
      'F1a: require harmony bars 0..1 rest_before_answer hard-blocks when phrase 0 is unlinked');

    { Adverse 1b: prefer bars 6..6 MUST NOT leak to bar 7 (cell 59 lies outside cells 48..55!) }
    Check(ParseWfcDirectionScript('prefer harmony bars 6..6 rest_before_answer label "pref_bar6_only";', LScript, LErr),
      'F1b parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LRep.SkippedDirectives) = 1) and (Length(LScript.Directives) = 0),
      'F1b: prefer harmony bars 6..6 rest_before_answer skips cleanly instead of mutating bar 7 cell 59');

    { Adverse 1c: wrong RelationId on phrase 3 MUST NOT mutate phrase 3! }
    Check(ParseWfcDirectionScript('prefer harmony phrase 3 relation "wrong_id" rest_before_answer label "pref_wrong_rel";', LScript, LErr),
      'F1c-pref parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.SkippedDirectives) = 1) and (Length(LScript.Directives) = 0),
      'F1c: prefer with wrong RelationId skips cleanly without mutating Harmony cell 59');

    Check(ParseWfcDirectionScript('require harmony phrase 3 relation "wrong_id" rest_before_answer label "req_wrong_rel";', LScript, LErr),
      'F1c-req parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 1) and (Length(LScript.Directives) = 0),
      'F1c: require with wrong RelationId hard-blocks explicitly');

    { Adverse 1d: explicit cells 0..3 (StartCell >= 0) MUST NOT skip conditional matching! }
    Check(ParseWfcDirectionScript('prefer harmony cells 0..3 rest_before_answer label "pref_cells_0_3";', LScript, LErr),
      'F1d parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.SkippedDirectives) = 1) and (Length(LScript.Directives) = 0),
      'F1d: explicit cells 0..3 with no linked answer skips cleanly (never edits unconditionally)');

    { Positive exact match: phrase 3 + exact RelationId + authorized bars 6..7 -> cell 59..59 }
    Check(ParseWfcDirectionScript('prefer harmony phrase 3 relation "' + LRelP3 + '" rest_before_answer steps 1 label "ok_p3";', LScript, LErr),
      'F1-ok parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LScript.Directives) = 1) and
          (LScript.Directives[0].StartCell = 59) and (LScript.Directives[0].EndCell = 59),
      'F1-ok: exact phrase 3 + exact RelationId narrows strictly to cell 59..59');

    { Positive step-0 boundary: phrase 2 answer at step 0 derives cell 31 (bar 3), intersects bars 3..4! }
    Check(ParseWfcDirectionScript('prefer harmony bars 3..4 phrase 2 rest_before_answer steps 1 label "ok_step0";', LScript, LErr),
      'F1-step0 parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LScript.Directives) = 1) and
          (LScript.Directives[0].StartCell = 31) and (LScript.Directives[0].EndCell = 31),
      'F1-step0: linked answer at step 0 resolves preceding cell 31 inside caller bars 3..4');

    { Finding 2: explicit mute strength + shared typed translator }
    Check(ParseWfcDirectionScript(
      'mute lead phrase 3 relation "' + LRelP3 + '" answer label "mute_bridge_p3";', LScript, LErr),
      'F2 mute directive parses cleanly: ' + LErr);
    Check((Length(LScript.Directives) = 1) and (LScript.Directives[0].Strength = wcsMute) and
          (LScript.Directives[0].Kind = wdkRelationAnswer),
      'F2 mute directive decodes with Strength=wcsMute and Kind=wdkRelationAnswer');
    LFormatted := FormatWfcDirectionScript(LScript);
    Check(ParseWfcDirectionScript(LFormatted, LScript2, LErr) and
          (Length(LScript2.Directives) = 1) and (LScript2.Directives[0].Strength = wcsMute),
      'F2 mute directive formats and round-trips cleanly');
    LRelDirs := TranslateScriptToRelationshipDirectives(LScript);
    Check((Length(LRelDirs) = 1) and (LRelDirs[0].Kind = rdkAnswerReturn) and
          (LRelDirs[0].Strength = wcsMute) and (LRelDirs[0].RelationId = LRelP3) and
          (LRelDirs[0].PhraseIndex = 3),
      'F2 shared TranslateScriptToRelationshipDirectives preserves exact mute strength and RelationId');

    { Sixth Review Finding 1: Strict answer occurrence, role, cell-bound & missing-target checks }
    Check(ParseWfcDirectionScript('mute lead cells 48..48 phrase 3 answer label "mute_cell48_only";', LScript, LErr),
      'R6-F1a parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LRep.SkippedDirectives) = 1) and (Length(LScript.Directives) = 0),
      'R6-F1a: mute lead cells 48..48 phrase 3 answer skips cleanly (answer cells 60..63 lie outside 48..48)');

    Check(ParseWfcDirectionScript('mute bass bars 6..7 phrase 3 answer label "mute_bass_wrong_role";', LScript, LErr),
      'R6-F1b parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LRep.SkippedDirectives) = 1) and (Length(LScript.Directives) = 0),
      'R6-F1b: mute bass phrase 3 answer skips cleanly without arming Lead');

    Check(ParseWfcDirectionScript('require bass bars 6..7 phrase 3 answer label "req_bass_wrong_role";', LScript, LErr),
      'R6-F1b2 parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 1) and (Length(LScript.Directives) = 0),
      'R6-F1b2: require bass phrase 3 answer hard-blocks mismatched role');

    Check(ParseWfcDirectionScript('require lead cells 48..48 phrase 99 relation "missing" answer label "req_missing_p99";', LScript, LErr),
      'R6-F1c parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 1) and (Length(LScript.Directives) = 0),
      'R6-F1c: require lead cells 48..48 phrase 99 relation "missing" answer hard-blocks explicitly');

    Check(ParseWfcDirectionScript('mute lead phrase 3 answer label "mute_p3_exact";', LScript, LErr),
      'R6-F1d parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 0) and (Length(LScript.Directives) = 1) and
          (LScript.Directives[0].StartCell = 60) and (LScript.Directives[0].EndCell = 63) and
          (LScript.Directives[0].PhraseIndex = 3) and (LScript.Directives[0].RelationId = LRelP3),
      'R6-F1d: mute lead phrase 3 answer narrows strictly to exact answer cells 60..63 and exact RelationId');
    LRelDirs := TranslateScriptToRelationshipDirectives(LScript);
    Check((Length(LRelDirs) = 1) and LRelDirs[0].HasCellBounds and
          (LRelDirs[0].StartCell = 60) and (LRelDirs[0].EndCell = 63),
      'R6-F1e: TranslateScriptToRelationshipDirectives preserves exact cell bounds without bar promotion');

    { Phase B6: Pre-queue joint-domain conflict detection (Seventh Review #5) }
    Check(ParseWfcDirectionScript(
      'require lead phrase 3 answer label "req_ans_p3"; require lead cells 60..62 rest label "req_rest_60_62";',
      LScript, LErr), 'B6 conflict script parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check((Length(LRep.HardFailures) = 1) and
          (LRep.HardFailures[0].CellIndex = 60) and
          (LRep.HardFailures[0].BarIndex = 7) and
          (LRep.HardFailures[0].ProviderKey = 'voice:lead') and
          (Pos('phrase 3', LowerCase(LRep.HardFailures[0].Reason)) > 0) and
          (Pos('60..62', LRep.HardFailures[0].Reason) > 0) and
          (Length(LRep.HardFailures[0].ConflictingRules) = 2),
      'B6a: require lead phrase 3 answer + require lead cells 60..62 rest fails pre-queue with exact phrase, role, cells & rules');

    { B6 negative controls: different role (bass), disjoint cells (48..55), or soft prefer rest MUST pass }
    Check(ParseWfcDirectionScript(
      'require lead phrase 3 answer label "req_ans_p3"; require bass cells 60..62 rest label "req_bass_rest";',
      LScript, LErr), 'B6 diff-role script parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check(Length(LRep.HardFailures) = 0,
      'B6b: require lead answer + require bass rest on same cells has zero lead joint-domain conflict');

    Check(ParseWfcDirectionScript(
      'require lead phrase 3 answer label "req_ans_p3"; require lead cells 48..55 rest label "req_lead_disjoint";',
      LScript, LErr), 'B6 disjoint-cells script parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check(Length(LRep.HardFailures) = 0,
      'B6c: require lead answer (60..63) + require lead rest on disjoint cells (48..55) has zero conflict');

    Check(ParseWfcDirectionScript(
      'require lead phrase 3 answer label "req_ans_p3"; prefer lead cells 60..62 rest label "pref_rest_60_62";',
      LScript, LErr), 'B6 soft-rest script parsed: ' + LErr);
    LRep := ResolveRelationshipDirectiveSpansChecked(LMockRes, LScript, 8, 64, LEmptyModels, LEmptyLabels, LEmptyStates);
    Check(Length(LRep.HardFailures) = 0,
      'B6d: require lead answer + soft prefer lead rest has zero hard conflict');
  finally
    LMockRes.Free;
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
    LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_m5_wfcedit_' +
      IntToStr(GetProcessID) + '_' + IntToStr(Random(999999));
  end;
  ForceDirectories(LRoot);

  TestG1DomainHonesty;
  TestDirectionScriptCodec;
  TestFinding1And2ScopedRelationshipDirectives;
  TestG1G2G3EndToEnd(LRoot);

  WriteLn(Format('=== MILESTONE 5 WFC-EDIT SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then ExitCode := 1;
end.
