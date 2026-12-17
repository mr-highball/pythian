(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.inpaint;

{$mode delphi}
{$H+}
{$codepage utf8}

interface

uses
  Classes,
  fpjson,
  pythian.progress;

const
  MaxStudioInpaintDepth = 24;
  MaxStudioInpaintPreviewCells = 2048;

type
  TStudioInpaintPartFlags = array[0..5] of Boolean;
  TStudioFrameSpan = record
    StartFrame: Int64;
    EndFrame: Int64;
    Parts: TStudioInpaintPartFlags;
    EditHarmony: Boolean;
    EditRhythm: Boolean;
  end;
  TStudioFrameSpans = array of TStudioFrameSpan;

{ A part index of -1 asks for the union of spans, for building the shared frame grid. }
function StudioSpanIntersects(const ASpans: TStudioFrameSpans; const AF0, AF1: Int64;
  const APart: Integer): Boolean;

{ Counts non-destructive inpaint/revert revision depth from AParentJobId up to its
  root instrumental_generate / instrumental_style ancestor. }
function ComputeStudioInpaintDepth(const ACatalogRoot, AParentJobId: String): Integer;

{ Validates optional operator metadata attached to a guided inpaint or revert job. }
procedure ValidateStudioInpaintMeta(const AMeta: TJSONObject);

{ Finds a solved composition section inside an inpaint-history payload by exact
  section_id (case-insensitive) or 0-based section_index. Returns a borrowed
  TJSONObject owned by AHistory, or nil if not found. }
function FindStudioCompositionSection(const AHistory: TJSONObject;
  const ASectionId: String; const ASectionIndex: Integer = -1): TJSONObject;

{ Validates a surgical non-destructive revert request against parent & source jobs. }
procedure ValidateStudioRevertEdit(const ACatalogRoot, AParentJobId: String;
  const ARevert: TJSONObject; const AMusicFrames: Int64);

{ Splices AParts within [AStartFrame..AEndFrame) from AOverlayStream onto ABaseStream,
  producing a new content-addressed .pmd journal receipt. When ASpliceProviders is True,
  both cell parts and matching WFC provider tokens/states are spliced 1:1; when False
  (performed_decisions), exact sub-cell frame breakpoints are merged seamlessly so
  untouched parts/bars stay bit-exact while edited parts play the overlay performance. }
function SpliceStudioDecisionJournal(const ACatalogRoot, AJobId, ASuffix: String;
  const ABaseStream, AOverlayStream: TStream;
  const AParts: TStudioInpaintPartFlags;
  const AStartFrame, AEndFrame: Int64;
  const ASpliceProviders, ASpliceAllProviders: Boolean;
  out AChangedCells: Int64;
  out AActualStartFrame, AActualEndFrame: Int64;
  const AProgress: TWorkProgressCallback = nil;
  const APreviousLogical: TStream = nil; const AGuardLead: Boolean = False;
  const APerformanceReport: TJSONObject = nil;
  const AIncludedSpans: TStudioFrameSpans = nil): TJSONObject;

{ Executes a surgical non-destructive git-style revert on the retained WFC decisions
  journal by splicing ARevert.parts inside [start_frame..end_frame) from source_job_id
  onto the parent head journal. Returns owned JSON with 'decisions' and 'edit_report'. }
function RevertStudioRetainedNotes(const ACatalogRoot, AJobId: String;
  const AMeta, ARevert: TJSONObject; const ABaseSource: TStream;
  const AProgress: TWorkProgressCallback = nil): TJSONObject;

{ Returns an owned receipt for the selected take. Callers opening audio
  edits and callers inspecting history must agree on its performed score. }
function LoadStudioJournalReceipt(const ACatalogRoot, AJobId: String;
  const APreferPerformed: Boolean; out AIsPerformed: Boolean): TJSONObject;

{ Builds the complete Guided Inpaint session payload for GET /api/studio/inpaint-history:
  - Decoded multi-track score (up to 2048 cells, preferring performed_decisions)
  - Bar grid with chord labels & Graph 2 Arc/Feel/BPM metadata
  - True per-track x per-cell Git-Blame spans & cell revision matrix
  - Full versioned commit history (v0..vK) & sibling branches off the same root }
function BuildStudioInpaintHistory(const ACatalogRoot, AJobId: String;
  const AMaxPreviewCells: Integer = MaxStudioInpaintPreviewCells;
  const AStartBar: Integer = -1; const AEndBar: Integer = -1): TJSONObject;

implementation

uses
  SysUtils,
  StrUtils,
  Math,
  DateUtils,
  pythian.audio,
  pythian.chord,
  pythian.text,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.music.decisions,
  pythian.wfc.production,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.xray;

type
  TFlatCellEntry = record
    StartFrame: Int64;
    EndFrame: Int64;
    FrameCount: Int64;
    Parts: TChordFrame;
    Expression: TMusicalExpressions;
    Gates: TMusicAttackGates;
  end;
  TFlatCellEntries = array of TFlatCellEntry;

  TFlatProviderEntry = record
    Key: TScalarText;
    Tokens: TMusicDecisionTokens;
    States: TMusicDecisionStates;
  end;
  TFlatProviderEntries = array of TFlatProviderEntry;

  TFlatJournalData = record
    RecordVersion: Integer;
    TotalCells: Integer;
    TotalFrames: Int64;
    Cells: TFlatCellEntries;
    Providers: TFlatProviderEntries;
  end;

const
  CChromaNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );
  CPartNames: array[0..5] of String = (
    'Bass', 'Chords', 'Lead', 'Kick', 'Snare', 'Hat'
  );

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise EAudio.Create(AMessage);
end;

function SafeJobId(const AText: String): Boolean;
var
  C: Char;
begin
  Result := (Length(AText) >= 1) and (Length(AText) <= 64);
  for C in AText do
    if not (C in ['a'..'z', 'A'..'Z', '0'..'9', '_', '-']) then
      Exit(False);
end;

function ExactInt64Field(const AObj: TJSONObject; const AKey: String;
  const AMin, AMax: Int64): Int64;
var
  LV: TJSONData;
begin
  LV := AObj.Find(AKey);
  Need((LV <> nil) and (LV.JSONType = jtNumber) and
    (TJSONNumber(LV).NumberType in [ntInteger, ntInt64]),
    'Exact integer required for ' + AKey);
  Result := LV.AsInt64;
  Need((Result >= AMin) and (Result <= AMax), AKey + ' is out of range');
end;

function CopyPartState(const ASrc: TChordVoice): TChordVoice;
var
  I: Integer;
begin
  Result.Action := ASrc.Action;
  SetLength(Result.Tones, Length(ASrc.Tones));
  for I := 0 to High(ASrc.Tones) do
    Result.Tones[I] := ASrc.Tones[I];
end;

function SameChordPart(const A, B: TChordVoice): Boolean;
var
  I: Integer;
begin
  if (A.Action <> B.Action) or (Length(A.Tones) <> Length(B.Tones)) then
    Exit(False);
  for I := 0 to High(A.Tones) do
    if (A.Tones[I].Pitch <> B.Tones[I].Pitch) or
       (A.Tones[I].Velocity <> B.Tones[I].Velocity) then
      Exit(False);
  Result := True;
end;

function StudioSpanIntersects(const ASpans: TStudioFrameSpans; const AF0, AF1: Int64;
  const APart: Integer): Boolean;
var
  S: Integer;
begin
  for S := 0 to High(ASpans) do
    if (AF1 > ASpans[S].StartFrame) and (AF0 < ASpans[S].EndFrame) and
       ((APart < 0) or ((APart <= 5) and ASpans[S].Parts[APart])) then
      Exit(True);
  Result := False;
end;

function SamePartPitches(const A, B: TChordVoice): Boolean;
var
  I: Integer;
begin
  if Length(A.Tones) <> Length(B.Tones) then Exit(False);
  for I := 0 to High(A.Tones) do
    if A.Tones[I].Pitch <> B.Tones[I].Pitch then Exit(False);
  Result := True;
end;

procedure SanitizeCellTransition(var AParts: TChordFrame; const APrev: TChordFrame);
var
  P: Integer;
begin
  for P := 0 to High(AParts) do
  begin
    if AParts[P].Action = caHold then
    begin
      if (P > High(APrev)) or (APrev[P].Action = caRest) or
         (Length(AParts[P].Tones) = 0) or
         (not SamePartPitches(AParts[P], APrev[P])) then
      begin
        if Length(AParts[P].Tones) > 0 then
          AParts[P].Action := caAttack
        else
          AParts[P].Action := caRest;
      end
      else
      begin
        { Preserve exact active tones (pitch and velocity) across splice seams so
          ValidateChordTransition never fails when performed expression velocity
          differs from raw Graph 1 velocity on a sustained note! }
        AParts[P].Tones := Copy(APrev[P].Tones);
      end;
    end
    else if (AParts[P].Action = caAttack) and (Length(AParts[P].Tones) = 0) then
      AParts[P].Action := caRest;
  end;
end;

function ReadFlatJournal(const AStream: TStream;
  const AProgress: TWorkProgressCallback = nil): TFlatJournalData;
var
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LCellCap, LCellCount, I, P, LProvCount, LBase: Integer;
  LFrameAt: Int64;
begin
  Result := Default(TFlatJournalData);
  Result.RecordVersion := MusicDecisionVersion;
  LCellCap := 256;
  LCellCount := 0;
  SetLength(Result.Cells, LCellCap);
  LFrameAt := 0;
  LProvCount := -1;

  AStream.Position := 0;
  LReader := TMusicDecisionReader.Create(AStream);
  try
    LChunk := Default(TMusicDecisionChunk);
    while LReader.TryNext(LChunk, AProgress) do
    begin
      if LChunk.Version > Result.RecordVersion then
        Result.RecordVersion := LChunk.Version;
      if LProvCount < 0 then
      begin
        LProvCount := Length(LChunk.Providers);
        SetLength(Result.Providers, LProvCount);
        for P := 0 to LProvCount - 1 do
        begin
          Result.Providers[P].Key := LChunk.Providers[P].Key;
          SetLength(Result.Providers[P].Tokens, LCellCap);
          SetLength(Result.Providers[P].States, LCellCap);
        end;
      end;
      if LCellCount + Length(LChunk.Cells) > LCellCap then
      begin
        while LCellCount + Length(LChunk.Cells) > LCellCap do
          LCellCap := LCellCap * 2;
        SetLength(Result.Cells, LCellCap);
        for P := 0 to High(Result.Providers) do
        begin
          SetLength(Result.Providers[P].Tokens, LCellCap);
          SetLength(Result.Providers[P].States, LCellCap);
        end;
      end;
      LBase := LCellCount;
      for I := 0 to High(LChunk.Cells) do
      begin
        Result.Cells[LBase + I].StartFrame := LFrameAt;
        Result.Cells[LBase + I].FrameCount := LChunk.Cells[I].FrameCount;
        Result.Cells[LBase + I].EndFrame := LFrameAt + LChunk.Cells[I].FrameCount;
        Result.Cells[LBase + I].Parts := CopyChordFrame(LChunk.Cells[I].Parts);
        Result.Cells[LBase + I].Expression := Copy(LChunk.Cells[I].Expression);
        Result.Cells[LBase + I].Gates := Copy(LChunk.Cells[I].Gates);
        Inc(LFrameAt, LChunk.Cells[I].FrameCount);
      end;
      for P := 0 to Min(High(Result.Providers), High(LChunk.Providers)) do
        for I := 0 to Min(High(LChunk.Cells), High(LChunk.Providers[P].Tokens)) do
        begin
          Result.Providers[P].Tokens[LBase + I] := LChunk.Providers[P].Tokens[I];
          if I <= High(LChunk.Providers[P].States) then
            Result.Providers[P].States[LBase + I] := LChunk.Providers[P].States[I];
        end;
      Inc(LCellCount, Length(LChunk.Cells));
    end;
    Result.TotalCells := LCellCount;
    Result.TotalFrames := LFrameAt;
    SetLength(Result.Cells, LCellCount);
    for P := 0 to High(Result.Providers) do
    begin
      SetLength(Result.Providers[P].Tokens, LCellCount);
      SetLength(Result.Providers[P].States, LCellCount);
    end;
  finally
    LReader.Free;
  end;
end;

function FindCellAtFrame(const ACells: TFlatCellEntries; const AFrame: Int64): Integer;
var
  LLo, LHi, LMid: Integer;
begin
  Result := -1;
  if Length(ACells) = 0 then Exit;
  LLo := 0;
  LHi := High(ACells);
  while LLo <= LHi do
  begin
    LMid := (LLo + LHi) div 2;
    if AFrame < ACells[LMid].StartFrame then
      LHi := LMid - 1
    else if AFrame >= ACells[LMid].EndFrame then
      LLo := LMid + 1
    else
      Exit(LMid);
  end;
  if AFrame < ACells[0].StartFrame then Result := 0
  else Result := High(ACells);
end;

function ProviderPartIndex(const AKey: String; const AProviderIdx, AProviderCount: Integer): Integer;
var
  LK: String;
  LBaseVoice, LBaseDrum: Integer;
begin
  Result := -1;
  LK := LowerCase(Trim(AKey));
  if (Pos('voice:', LK) = 1) or (Pos('bass', LK) > 0) or (Pos('harmony-voice', LK) > 0) or
     (Pos('chord', LK) > 0) or (Pos('lead', LK) > 0) then
  begin
    if Pos('bass', LK) > 0 then Exit(0);
    if (Pos('harmony-voice', LK) > 0) or (Pos('chord', LK) > 0) then Exit(1);
    if Pos('lead', LK) > 0 then Exit(2);
  end;
  if Pos('percussion:', LK) = 1 then
  begin
    if Pos('kick', LK) > 0 then Exit(3);
    if Pos('snare', LK) > 0 then Exit(4);
    if (Pos('hat', LK) > 0) or (Pos('hihat', LK) > 0) or (Pos('cymbal', LK) > 0) then Exit(5);
  end;
  { Standard provider order fallback: [context?], harmony, rhythm, voice0..2, drum0..2 }
  if AProviderCount = 9 then
  begin
    LBaseVoice := 3;
    LBaseDrum := 6;
  end
  else if AProviderCount = 8 then
  begin
    LBaseVoice := 2;
    LBaseDrum := 5;
  end
  else
    Exit(-1);
  if (AProviderIdx >= LBaseVoice) and (AProviderIdx < LBaseVoice + 3) then
    Result := AProviderIdx - LBaseVoice
  else if (AProviderIdx >= LBaseDrum) and (AProviderIdx < LBaseDrum + 3) then
    Result := 3 + (AProviderIdx - LBaseDrum);
end;

procedure EnsurePartCount(var AFrame: TChordFrame; const ACount: Integer);
var
  LOld, I: Integer;
begin
  LOld := Length(AFrame);
  if LOld >= ACount then Exit;
  SetLength(AFrame, ACount);
  for I := LOld to ACount - 1 do
  begin
    AFrame[I].Action := caRest;
    AFrame[I].Tones := nil;
  end;
end;

procedure WriteFlatJournalChunks(const AWriter: TStudioDecisionWriter;
  const AData: TFlatJournalData; const AIncludeProviders: Boolean);
var
  LOffset, LChunkLen, I, P, LPartCount: Integer;
  LChunk: TMusicDecisionChunk;
  LPrev: TChordFrame;
begin
  if AData.TotalCells <= 0 then Exit;
  LPartCount := Length(AData.Cells[0].Parts);
  SetLength(LPrev, LPartCount);
  for I := 0 to LPartCount - 1 do
  begin
    LPrev[I].Action := caRest;
    LPrev[I].Tones := nil;
  end;

  LOffset := 0;
  while LOffset < AData.TotalCells do
  begin
    { Use bounded 16-cell segments (matching TInstrumentalMusicStream SegmentCells)
      so subsequent multi-generation guided inpaints stay well inside the state budget. }
    LChunkLen := Min(16, AData.TotalCells - LOffset);
    LChunk := Default(TMusicDecisionChunk);
    LChunk.Version := AData.RecordVersion;
    LChunk.FirstCell := LOffset;
    LChunk.StartFrame := AData.Cells[LOffset].StartFrame;
    LChunk.Previous := CopyChordFrame(LPrev);
    SetLength(LChunk.Cells, LChunkLen);
    for I := 0 to LChunkLen - 1 do
    begin
      LChunk.Cells[I].FrameCount := AData.Cells[LOffset + I].FrameCount;
      LChunk.Cells[I].Parts := CopyChordFrame(AData.Cells[LOffset + I].Parts);
      EnsurePartCount(LChunk.Cells[I].Parts, LPartCount);
      SanitizeCellTransition(LChunk.Cells[I].Parts, LPrev);
      if LChunk.Version >= MusicDecisionExpressionVersion then
        LChunk.Cells[I].Expression := Copy(AData.Cells[LOffset + I].Expression);
      if LChunk.Version >= MusicDecisionGateVersion then
        LChunk.Cells[I].Gates := Copy(AData.Cells[LOffset + I].Gates);
      if LChunk.Version >= MusicDecisionTimingVersion then
        for P := 0 to High(LChunk.Cells[I].Gates) do
          with LChunk.Cells[I] do
            if Parts[P].Action = caAttack then
              Gates[P].Timing := FitAttackTiming(Gates[P].Timing,
                Length(Parts[P].Tones), FrameCount, Gates[P].GateFrames)
            else Gates[P].Timing := Default(TMusicMicroTiming);
      LPrev := CopyChordFrame(LChunk.Cells[I].Parts);
    end;
    if AIncludeProviders and (Length(AData.Providers) > 0) then
    begin
      SetLength(LChunk.Providers, Length(AData.Providers));
      for P := 0 to High(AData.Providers) do
      begin
        LChunk.Providers[P].Key := AData.Providers[P].Key;
        SetLength(LChunk.Providers[P].Tokens, LChunkLen);
        SetLength(LChunk.Providers[P].States, LChunkLen);
        for I := 0 to LChunkLen - 1 do
        begin
          LChunk.Providers[P].Tokens[I] := AData.Providers[P].Tokens[LOffset + I];
          LChunk.Providers[P].States[I] := AData.Providers[P].States[LOffset + I];
        end;
      end;
    end;
    AWriter.Append(LChunk);
    Inc(LOffset, LChunkLen);
  end;
end;

function ComputeStudioInpaintDepth(const ACatalogRoot, AParentJobId: String): Integer;
var
  LCurId, LKind, LNextId: String;
  LJob, LReq, LRes: TJSONObject;
  LHops: Integer;
begin
  Result := 0;
  LCurId := Trim(AParentJobId);
  LHops := 0;
  while (LCurId <> '') and (LHops < 64) do
  begin
    Inc(LHops);
    LJob := nil;
    LReq := nil;
    try
      try
        LJob := ReadStudioJob(ACatalogRoot, LCurId);
      except
        Break;
      end;
      LKind := LJob.Get('kind', '');
      if LKind = 'instrumental_regenerate' then
        Inc(Result);
      if (LKind = 'instrumental_generate') or (LKind = 'instrumental_style') then
        Break;
      LNextId := '';
      if (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
      begin
        LRes := LJob.Objects['results'];
        LNextId := Trim(LRes.Get('parent_job_id', ''));
      end;
      if LNextId = '' then
      begin
        try
          LReq := ReadStudioJobRequest(ACatalogRoot, LCurId);
          LNextId := Trim(LReq.Get('parent_job_id', ''));
        except
          LNextId := '';
        end;
      end;
      if (LNextId = '') or (LNextId = LCurId) then Break;
      LCurId := LNextId;
    finally
      LReq.Free;
      LJob.Free;
    end;
  end;
end;

procedure ValidateStudioInpaintMeta(const AMeta: TJSONObject);
var
  I: Integer;
  LK: String;
  LSb, LEb: Int64;
begin
  Need((AMeta <> nil) and (AMeta.JSONType = jtObject), 'inpaint_meta must be an object');
  for I := 0 to AMeta.Count - 1 do
  begin
    LK := AMeta.Names[I];
    Need(Pos('|' + LK + '|', '|label|start_bar|end_bar|mode|guidance_summary|section_id|section_kind|') > 0,
      'Unsupported inpaint_meta field: ' + LK);
  end;
  if AMeta.Find('label') <> nil then
    Need((AMeta.Find('label').JSONType = jtString) and (Length(Trim(AMeta.Strings['label'])) <= 160),
      'inpaint_meta.label must be text up to 160 chars');
  if AMeta.Find('mode') <> nil then
    Need((AMeta.Find('mode').JSONType = jtString) and (Length(Trim(AMeta.Strings['mode'])) <= 32),
      'inpaint_meta.mode must be text up to 32 chars');
  if AMeta.Find('guidance_summary') <> nil then
    Need((AMeta.Find('guidance_summary').JSONType = jtString) and
      (Length(Trim(AMeta.Strings['guidance_summary'])) <= 140),
      'inpaint_meta.guidance_summary must be text up to 140 chars');
  if AMeta.Find('section_id') <> nil then
    Need((AMeta.Find('section_id').JSONType = jtString) and
      (Length(Trim(AMeta.Strings['section_id'])) <= 64),
      'inpaint_meta.section_id must be text up to 64 chars');
  if AMeta.Find('section_kind') <> nil then
    Need((AMeta.Find('section_kind').JSONType = jtString) and
      (Length(Trim(AMeta.Strings['section_kind'])) <= 32),
      'inpaint_meta.section_kind must be text up to 32 chars');
  LSb := 0;
  if AMeta.Find('start_bar') <> nil then
    LSb := ExactInt64Field(AMeta, 'start_bar', 0, 10000);
  if AMeta.Find('end_bar') <> nil then
  begin
    LEb := ExactInt64Field(AMeta, 'end_bar', 0, 10000);
    Need(LEb >= LSb, 'inpaint_meta.end_bar must be >= start_bar');
  end;
end;

function FindStudioCompositionSection(const AHistory: TJSONObject;
  const ASectionId: String; const ASectionIndex: Integer): TJSONObject;
var
  LArr: TJSONArray;
  LObj: TJSONObject;
  LWantId: String;
  I: Integer;
begin
  Result := nil;
  if (AHistory = nil) or (AHistory.Find('composition_sections') = nil) or
     (AHistory.Find('composition_sections').JSONType <> jtArray) then
    Exit;
  LArr := AHistory.Arrays['composition_sections'];
  LWantId := LowerCase(Trim(ASectionId));
  if LWantId <> '' then
  begin
    for I := 0 to LArr.Count - 1 do
    begin
      if LArr[I].JSONType <> jtObject then Continue;
      LObj := LArr.Objects[I];
      if LowerCase(Trim(LObj.Get('section_id', ''))) = LWantId then
        Exit(LObj);
    end;
    Exit(nil);
  end;
  if ASectionIndex >= 0 then
  begin
    for I := 0 to LArr.Count - 1 do
    begin
      if LArr[I].JSONType <> jtObject then Continue;
      LObj := LArr.Objects[I];
      if LObj.Get('index', I) = ASectionIndex then
        Exit(LObj);
    end;
    if (ASectionIndex < LArr.Count) and (LArr[ASectionIndex].JSONType = jtObject) then
      Exit(LArr.Objects[ASectionIndex]);
  end;
end;

procedure ValidateStudioRevertEdit(const ACatalogRoot, AParentJobId: String;
  const ARevert: TJSONObject; const AMusicFrames: Int64);
var
  I: Integer;
  LK, LSourceId, LParentModel, LSourceModel, LMode: String;
  LStart, LEnd: Int64;
  LAny: Boolean;
  LParentJob, LSourceJob: TJSONObject;
begin
  Need((AMusicFrames > 0) and (ARevert <> nil) and (ARevert.JSONType = jtObject),
    'revert_edit requires a completed track');
  for I := 0 to ARevert.Count - 1 do
  begin
    LK := ARevert.Names[I];
    Need(Pos('|' + LK + '|', '|source_job_id|start_frame|end_frame|parts|reverted_job_id|mode|') > 0,
      'Unsupported revert_edit field: ' + LK);
  end;
  Need((ARevert.Find('source_job_id') <> nil) and (ARevert.Find('source_job_id').JSONType = jtString),
    'revert_edit.source_job_id is required');
  LSourceId := Trim(ARevert.Strings['source_job_id']);
  Need(SafeJobId(LSourceId), 'Invalid revert_edit.source_job_id');
  Need(LSourceId <> Trim(AParentJobId), 'Cannot revert a revision onto itself');
  LStart := ExactInt64Field(ARevert, 'start_frame', 0, AMusicFrames - 1);
  LEnd := ExactInt64Field(ARevert, 'end_frame', 1, AMusicFrames);
  Need(LEnd > LStart, 'revert_edit.end_frame must follow start_frame');
  Need((ARevert.Find('parts') <> nil) and (ARevert.Find('parts').JSONType = jtArray) and
    (ARevert.Arrays['parts'].Count = 6), 'revert_edit.parts must be a 6-boolean array');
  LAny := False;
  for I := 0 to 5 do
  begin
    Need(ARevert.Arrays['parts'][I].JSONType = jtBoolean, 'revert_edit.parts items must be boolean');
    if ARevert.Arrays['parts'].Booleans[I] then LAny := True;
  end;
  Need(LAny, 'Select at least one part to revert');
  if ARevert.Find('reverted_job_id') <> nil then
    Need((ARevert.Find('reverted_job_id').JSONType = jtString) and
      ((Trim(ARevert.Strings['reverted_job_id']) = '') or SafeJobId(Trim(ARevert.Strings['reverted_job_id']))),
      'Invalid revert_edit.reverted_job_id');
  if ARevert.Find('mode') <> nil then
  begin
    Need(ARevert.Find('mode').JSONType = jtString, 'revert_edit.mode must be text');
    LMode := Trim(ARevert.Strings['mode']);
    Need((LMode = '') or (LMode = 'edit_part') or (LMode = 'edit_all') or
      (LMode = 'part_to_rev') or (LMode = 'full_snapshot'),
      'Unsupported revert_edit.mode');
  end;

  LParentJob := nil;
  LSourceJob := nil;
  try
    LParentJob := ReadStudioJob(ACatalogRoot, AParentJobId);
    LSourceJob := ReadStudioJob(ACatalogRoot, LSourceId);
    Need(LSourceJob.Get('status', '') = 'completed', 'Target revert revision is not completed');
    Need((LSourceJob.Find('results') <> nil) and (LSourceJob.Find('results').JSONType = jtObject) and
      (LSourceJob.Objects['results'].Find('decisions') <> nil) and
      (LSourceJob.Objects['results'].Objects['decisions'].Get('status', '') = 'completed'),
      'Target revert revision has no retained decision journal');
    Need(LSourceJob.Objects['results'].Objects['decisions'].Int64s['music_frames'] = AMusicFrames,
      'Target revert revision differs in duration from the active track');
    LParentModel := LParentJob.Objects['results'].Get('model_sha256', '');
    LSourceModel := LSourceJob.Objects['results'].Get('model_sha256', '');
    Need((LParentModel <> '') and (LParentModel = LSourceModel),
      'Target revert revision does not belong to the same learned track lineage');
  finally
    LSourceJob.Free;
    LParentJob.Free;
  end;
end;

function SpliceStudioDecisionJournal(const ACatalogRoot, AJobId, ASuffix: String;
  const ABaseStream, AOverlayStream: TStream;
  const AParts: TStudioInpaintPartFlags;
  const AStartFrame, AEndFrame: Int64;
  const ASpliceProviders, ASpliceAllProviders: Boolean;
  out AChangedCells: Int64;
  out AActualStartFrame, AActualEndFrame: Int64;
  const AProgress: TWorkProgressCallback;
  const APreviousLogical: TStream; const AGuardLead: Boolean;
  const APerformanceReport: TJSONObject;
  const AIncludedSpans: TStudioFrameSpans): TJSONObject;
var
  LBase, LOver, LOut: TFlatJournalData;
  LWriter: TStudioDecisionWriter;
  I, P, LProvPart, LBi, LOi, LPartCount, LBreakCount: Integer;
  LBreaks: array of Int64;
  LF0, LF1, LMid: Int64;
  LCellChanged, LSameGrid, LPitchesTransferred: Boolean;
  LPartNew: TChordVoice;
  LKeepSustain: array of Byte;

  function FrameInEditSpans(const AF0, AF1: Int64; const APart: Integer = -1): Boolean;
  begin
    if Length(AIncludedSpans) > 0 then
      Exit(StudioSpanIntersects(AIncludedSpans, AF0, AF1, APart));
    Result := (AF1 > AStartFrame) and (AF0 < AEndFrame);
  end;

  function PartEditableAtFrames(const APart: Integer; const AF0, AF1: Int64): Boolean;
  begin
    if (APart < 0) or (APart > 5) or (not AParts[APart]) then
      Exit(False);
    Result := FrameInEditSpans(AF0, AF1, APart);
  end;

  function MayReplacePart(const AIndex, APart: Integer; const AF0, AF1: Int64): Boolean;
  begin
    Result := PartEditableAtFrames(APart, AF0, AF1) and
      ((Length(LKeepSustain) = 0) or (AIndex < 0) or (AIndex > High(LKeepSustain)) or
       ((LKeepSustain[AIndex] and (1 shl APart)) = 0));
  end;

  function ProviderEditableAtFrames(const AProvKey: String; const AProvPart: Integer;
    const AF0, AF1: Int64): Boolean;
  var
    S: Integer;
    LK: String;
  begin
    if ASpliceAllProviders then
      Exit(FrameInEditSpans(AF0, AF1, -1));
    if (AProvPart >= 0) and (AProvPart <= 5) then
      Exit(PartEditableAtFrames(AProvPart, AF0, AF1));
    if Length(AIncludedSpans) = 0 then
      Exit(False);
    LK := LowerCase(Trim(AProvKey));
    for S := 0 to High(AIncludedSpans) do
      if (AF1 > AIncludedSpans[S].StartFrame) and (AF0 < AIncludedSpans[S].EndFrame) then
      begin
        if (LK = 'harmony') and AIncludedSpans[S].EditHarmony then Exit(True);
        if (LK = 'rhythm') and AIncludedSpans[S].EditRhythm then Exit(True);
        if (LK = 'musical-context') and (AIncludedSpans[S].EditHarmony or AIncludedSpans[S].EditRhythm) then Exit(True);
      end;
    Result := False;
  end;

  function AttackTraits(const AJ: TFlatJournalData; const AIndex, APart: Integer;
    const AFrame: Int64): TMusicAttackGate;
  begin
    Result := Default(TMusicAttackGate);
    if (AIndex >= 0) and (AFrame = AJ.Cells[AIndex].StartFrame) and
       (APart <= High(AJ.Cells[AIndex].Gates)) then
    begin
      Result.JoinPrevious := AJ.Cells[AIndex].Gates[APart].JoinPrevious;
      Result.ToneHz := AJ.Cells[AIndex].Gates[APart].ToneHz;
      Result.PitchCents := AJ.Cells[AIndex].Gates[APart].PitchCents;
      Result.Timing := AJ.Cells[AIndex].Gates[APart].Timing;
    end;
  end;

  function SameRelease(const A, B: TFlatJournalData; const AIndex, APart: Integer): Boolean;
  var
    X, Y: TMusicAttackGate;
  begin
    X := Default(TMusicAttackGate);
    Y := Default(TMusicAttackGate);
    if APart <= High(A.Cells[AIndex].Gates) then X := A.Cells[AIndex].Gates[APart];
    if APart <= High(B.Cells[AIndex].Gates) then Y := B.Cells[AIndex].Gates[APart];
    Result := (X.Mode = Y.Mode) and (X.SpanFrames = Y.SpanFrames) and
      (X.GateFrames = Y.GateFrames);
  end;

  function SameTraits(const A, B: TMusicAttackGate): Boolean;
  var
    P: Integer;
  begin
    for P := 0 to High(A.PitchCents) do
      if A.PitchCents[P] <> B.PitchCents[P] then Exit(False);
    Result := (A.Timing.DelayFrames = B.Timing.DelayFrames) and
      (A.Timing.StrumStepFrames = B.Timing.StrumStepFrames) and
      (A.JoinPrevious = B.JoinPrevious) and (A.ToneHz[0] = B.ToneHz[0]) and
      (A.ToneHz[1] = B.ToneHz[1]) and (A.ToneHz[2] = B.ToneHz[2]);
  end;

  { A pitch-only WFC change on the nominal clock can land inside a
    performed subdivision. Resolve only unambiguous one-to-one attacks,
    keeping the actual pick time, expression, holds and tone. Validate
    the entire edit before changing any performance cell. }
  function TransferLeadPitches: Boolean;
  var
    Prior: TFlatJournalData;
    Changes: array of Integer;
    N, K, J, Hit, Changed: Integer;
    OldVoice, NewVoice, Played: TChordVoice;
    X, Y: TMusicalExpression;
    Candidate: TChordFrame;
  begin
    Result := False;
    if (APreviousLogical = nil) or (LPartCount < 3) then Exit;
    Prior := ReadFlatJournal(APreviousLogical, AProgress);
    if (Prior.TotalCells <> LOver.TotalCells) or (Prior.TotalFrames <> LOver.TotalFrames) then Exit;
    SetLength(Changes, LBase.TotalCells);
    Changed := 0;
    K := 0;
    for N := 0 to LOver.TotalCells - 1 do
    begin
      if (Prior.Cells[N].StartFrame <> LOver.Cells[N].StartFrame) or
         (Prior.Cells[N].EndFrame <> LOver.Cells[N].EndFrame) then Exit;
      if not PartEditableAtFrames(2, LOver.Cells[N].StartFrame, LOver.Cells[N].EndFrame) then Continue;
      if (Length(Prior.Cells[N].Parts) < 3) or (Length(LOver.Cells[N].Parts) < 3) then Exit;
      OldVoice := Prior.Cells[N].Parts[2];
      NewVoice := LOver.Cells[N].Parts[2];
      X := DefaultMusicalExpression;
      Y := DefaultMusicalExpression;
      if Length(Prior.Cells[N].Expression) > 2 then X := Prior.Cells[N].Expression[2];
      if Length(LOver.Cells[N].Expression) > 2 then Y := LOver.Cells[N].Expression[2];
      if (X.VelocityPercent <> Y.VelocityPercent) or (X.GatePercent <> Y.GatePercent) or
         not SameRelease(Prior, LOver, N, 2) or
         not SameTraits(AttackTraits(Prior, N, 2, Prior.Cells[N].StartFrame),
           AttackTraits(LOver, N, 2, LOver.Cells[N].StartFrame)) then Exit;
      if SameChordPart(OldVoice, NewVoice) then Continue;
      if (OldVoice.Action <> caAttack) or (NewVoice.Action <> caAttack) or
         (Length(OldVoice.Tones) <> 1) or (Length(NewVoice.Tones) <> 1) or
         (OldVoice.Tones[0].Velocity <> NewVoice.Tones[0].Velocity) then Exit;
      while (K < LBase.TotalCells) and (LBase.Cells[K].StartFrame < LOver.Cells[N].StartFrame) do Inc(K);
      Hit := -1;
      while (K < LBase.TotalCells) and (LBase.Cells[K].StartFrame < LOver.Cells[N].EndFrame) do
      begin
        Played := LBase.Cells[K].Parts[2];
        if Played.Action = caAttack then
        begin
          if (Hit >= 0) or (Length(Played.Tones) <> 1) or
             (Played.Tones[0].Pitch <> OldVoice.Tones[0].Pitch) then Exit;
          Hit := K;
        end;
        Inc(K);
      end;
      if Hit < 0 then Exit;
      Candidate := CopyChordFrame(LBase.Cells[Hit].Parts);
      Candidate[2].Tones[0].Pitch := NewVoice.Tones[0].Pitch;
      if AGuardLead then ApplyLeadHarmonicGuard(Candidate);
      { The guard can resolve a requested pitch back to the played note. }
      if Candidate[2].Tones[0].Pitch = OldVoice.Tones[0].Pitch then Continue;
      J := Hit;
      repeat
        if (not PartEditableAtFrames(2, LBase.Cells[J].StartFrame, LBase.Cells[J].EndFrame)) or
           (Length(LBase.Cells[J].Parts[2].Tones) <> 1) or
           (LBase.Cells[J].Parts[2].Tones[0].Pitch <> OldVoice.Tones[0].Pitch) then Exit;
        Changes[J] := 1 + Candidate[2].Tones[0].Pitch;
        Inc(Changed);
        Inc(J);
      until (J >= LBase.TotalCells) or (LBase.Cells[J].Parts[2].Action <> caHold);
    end;
    LOut := LBase;
    for J := 0 to LOut.TotalCells - 1 do
      if Changes[J] > 0 then LOut.Cells[J].Parts[2].Tones[0].Pitch := Changes[J] - 1;
    AActualStartFrame := AStartFrame;
    AActualEndFrame := AEndFrame;
    AChangedCells := Changed;
    Result := True;
  end;

  procedure AddBreak(const AF: Int64);
  begin
    if LBreakCount >= Length(LBreaks) then
      SetLength(LBreaks, Max(64, Length(LBreaks) * 2));
    LBreaks[LBreakCount] := AF;
    Inc(LBreakCount);
  end;

  procedure QuickSortBreaks(const ALo, AHi: Integer);
  var
    LI, LJ: Integer;
    LPivot, LSwap: Int64;
  begin
    LI := ALo;
    LJ := AHi;
    LPivot := LBreaks[ALo + ((AHi - ALo) div 2)];
    repeat
      while LBreaks[LI] < LPivot do Inc(LI);
      while LBreaks[LJ] > LPivot do Dec(LJ);
      if LI <= LJ then
      begin
        LSwap := LBreaks[LI];
        LBreaks[LI] := LBreaks[LJ];
        LBreaks[LJ] := LSwap;
        Inc(LI);
        Dec(LJ);
      end;
    until LI > LJ;
    if ALo < LJ then QuickSortBreaks(ALo, LJ);
    if LI < AHi then QuickSortBreaks(LI, AHi);
  end;

  procedure SortBreaks;
  var
    A, LWrite: Integer;
  begin
    if LBreakCount <= 1 then Exit;
    QuickSortBreaks(0, LBreakCount - 1);
    LWrite := 1;
    for A := 1 to LBreakCount - 1 do
      if LBreaks[A] <> LBreaks[LWrite - 1] then
      begin
        LBreaks[LWrite] := LBreaks[A];
        Inc(LWrite);
      end;
    LBreakCount := LWrite;
  end;

  function SamplePartAt(const AJ: TFlatJournalData; const AIdx, APart: Integer;
    const ASegStart: Int64): TChordVoice;
  begin
    Result.Action := caRest;
    Result.Tones := nil;
    if (AIdx < 0) or (AIdx >= AJ.TotalCells) or (APart > High(AJ.Cells[AIdx].Parts)) then Exit;
    Result := CopyPartState(AJ.Cells[AIdx].Parts[APart]);
    { If this sub-segment starts AFTER the cell's attack onset, convert attack -> hold
      (or rest for 1-shot drums) so splicing across different subdivisions never double-triggers! }
    if (ASegStart > AJ.Cells[AIdx].StartFrame) and (Result.Action = caAttack) then
    begin
      if APart >= 3 then
      begin
        Result.Action := caRest;
        Result.Tones := nil;
      end
      else
        Result.Action := caHold;
    end;
  end;
begin
  AChangedCells := 0;
  AActualStartFrame := -1;
  AActualEndFrame := -1;
  LBase := ReadFlatJournal(ABaseStream, AProgress);
  LOver := ReadFlatJournal(AOverlayStream, AProgress);
  Need((LBase.TotalCells > 0) and (LOver.TotalCells > 0), 'Cannot splice empty decision journals');
  Need(LBase.TotalFrames = LOver.TotalFrames, 'Spliced journals must share identical music_frames');

  LPartCount := Length(LBase.Cells[0].Parts);
  { A hold continuing beyond a part's right edit boundary (or an active melodic cell
    straddling that right boundary) depends on its original attack. Preserve the note
    chain back to its initiating attack so SanitizeCellTransition never has to turn an
    untouched post-boundary hold into a new attack! }
  LKeepSustain := nil;
  if not ASpliceProviders then
  begin
    SetLength(LKeepSustain, LBase.TotalCells);
    for I := 0 to LBase.TotalCells - 1 do
      for P := 0 to Min(2, LPartCount - 1) do
        if AParts[P] and (LBase.Cells[I].Parts[P].Action in [caAttack, caHold]) and
           (LBase.Cells[I].EndFrame > LBase.Cells[I].StartFrame) and
           FrameInEditSpans(LBase.Cells[I].StartFrame, LBase.Cells[I].EndFrame, P) and
           (not FrameInEditSpans(LBase.Cells[I].EndFrame - 1, LBase.Cells[I].EndFrame, P)) then
          LKeepSustain[I] := LKeepSustain[I] or Byte(1 shl P);
    for I := LBase.TotalCells - 2 downto 0 do
      for P := 0 to Min(2, LPartCount - 1) do
        if AParts[P] and (LBase.Cells[I + 1].Parts[P].Action = caHold) and
           (((LKeepSustain[I + 1] and (1 shl P)) <> 0) or
            (not FrameInEditSpans(LBase.Cells[I + 1].StartFrame, LBase.Cells[I + 1].EndFrame, P))) then
          LKeepSustain[I] := LKeepSustain[I] or Byte(1 shl P);
  end;
  LSameGrid := (LBase.TotalCells = LOver.TotalCells);
  if LSameGrid then
    for I := 0 to LBase.TotalCells - 1 do
      if LBase.Cells[I].FrameCount <> LOver.Cells[I].FrameCount then
      begin
        LSameGrid := False;
        Break;
      end;

  Need(not AGuardLead or (APreviousLogical <> nil), 'Missing parent score for the lead guard');
  LPitchesTransferred := False;
  if APreviousLogical <> nil then
  begin
    Need((not ASpliceProviders) and AParts[2] and not (AParts[0] or AParts[1] or
      AParts[3] or AParts[4] or AParts[5]), 'A performed pitch edit requires lead only');
    LPitchesTransferred := TransferLeadPitches;
  end;

  if not LPitchesTransferred and (ASpliceProviders or LSameGrid) then
  begin
    { Exact 1:1 cell-clock splice (standard for decisions & matching performed_decisions) }
    Need(LSameGrid, 'Decision journals have mismatched cell clocks');
    LOut := LBase;
    LOut.RecordVersion := Max(LBase.RecordVersion, LOver.RecordVersion);
    SetLength(LOut.Cells, LBase.TotalCells);
    for I := 0 to LBase.TotalCells - 1 do
    begin
      LOut.Cells[I] := LBase.Cells[I];
      LOut.Cells[I].Parts := CopyChordFrame(LBase.Cells[I].Parts);
      LOut.Cells[I].Expression := Copy(LBase.Cells[I].Expression);
      LOut.Cells[I].Gates := Copy(LBase.Cells[I].Gates);
      { A single explicit join can raise the output version. Fill the
        neutral controls on earlier records without changing their notes. }
      if (LOut.RecordVersion >= MusicDecisionExpressionVersion) and
         (Length(LOut.Cells[I].Expression) = 0) then
      begin
        SetLength(LOut.Cells[I].Expression, LPartCount);
        for P := 0 to LPartCount - 1 do
          LOut.Cells[I].Expression[P] := DefaultMusicalExpression;
      end;
      if (LOut.RecordVersion >= MusicDecisionGateVersion) and
         (Length(LOut.Cells[I].Gates) = 0) then
        SetLength(LOut.Cells[I].Gates, LPartCount);
    end;
    if ASpliceProviders and (Length(LBase.Providers) > 0) then
    begin
      SetLength(LOut.Providers, Length(LBase.Providers));
      for P := 0 to High(LBase.Providers) do
      begin
        LOut.Providers[P].Key := LBase.Providers[P].Key;
        LOut.Providers[P].Tokens := Copy(LBase.Providers[P].Tokens);
        LOut.Providers[P].States := Copy(LBase.Providers[P].States);
      end;
    end
    else
      LOut.Providers := nil;

    for I := 0 to LOut.TotalCells - 1 do
    begin
      if not FrameInEditSpans(LOut.Cells[I].StartFrame, LOut.Cells[I].EndFrame) then
        Continue;
      if AActualStartFrame < 0 then AActualStartFrame := LOut.Cells[I].StartFrame;
      AActualEndFrame := LOut.Cells[I].EndFrame;
      LCellChanged := False;
      for P := 0 to Min(5, LPartCount - 1) do
      begin
        if not MayReplacePart(I, P, LOut.Cells[I].StartFrame, LOut.Cells[I].EndFrame) then Continue;
        if P <= High(LOver.Cells[I].Parts) then
        begin
          if not SameChordPart(LOut.Cells[I].Parts[P], LOver.Cells[I].Parts[P]) or
             not SameRelease(LBase, LOver, I, P) or
             not SameTraits(AttackTraits(LBase, I, P, LBase.Cells[I].StartFrame),
              AttackTraits(LOver, I, P, LOver.Cells[I].StartFrame)) then
            LCellChanged := True;
          LOut.Cells[I].Parts[P] := CopyPartState(LOver.Cells[I].Parts[P]);
          if P <= High(LOut.Cells[I].Expression) then
          begin
            if P <= High(LOver.Cells[I].Expression) then
              LOut.Cells[I].Expression[P] := LOver.Cells[I].Expression[P]
            else LOut.Cells[I].Expression[P] := DefaultMusicalExpression;
          end;
          if P <= High(LOut.Cells[I].Gates) then
          begin
            if P <= High(LOver.Cells[I].Gates) then
              LOut.Cells[I].Gates[P] := LOver.Cells[I].Gates[P]
            else LOut.Cells[I].Gates[P] := Default(TMusicAttackGate);
          end;
        end;
      end;
      if ASpliceProviders and (Length(LOut.Providers) = Length(LOver.Providers)) then
      begin
        for P := 0 to High(LOut.Providers) do
        begin
          LProvPart := ProviderPartIndex(LOut.Providers[P].Key, P, Length(LOut.Providers));
          if ProviderEditableAtFrames(LOut.Providers[P].Key, LProvPart,
               LOut.Cells[I].StartFrame, LOut.Cells[I].EndFrame) then
          begin
            if LOut.Providers[P].Tokens[I] <> LOver.Providers[P].Tokens[I] then
              LCellChanged := True;
            LOut.Providers[P].Tokens[I] := LOver.Providers[P].Tokens[I];
            LOut.Providers[P].States[I] := LOver.Providers[P].States[I];
          end;
        end;
      end;
      if LCellChanged then
        Inc(AChangedCells);
    end;
  end
  else if not LPitchesTransferred then
  begin
    { Mixed-subdivision splice (e.g. 16th-note performed_decisions + 8th-note decisions):
      preserve exact Base cells outside [AStartFrame..AEndFrame) and take the union of
      exact frame breakpoints inside the edited range! }
    LBreakCount := 0;
    SetLength(LBreaks, LBase.TotalCells + LOver.TotalCells + 4);
    for I := 0 to LBase.TotalCells - 1 do
    begin
      AddBreak(LBase.Cells[I].StartFrame);
      AddBreak(LBase.Cells[I].EndFrame);
    end;
    for I := 0 to LOver.TotalCells - 1 do
    begin
      if FrameInEditSpans(LOver.Cells[I].StartFrame, LOver.Cells[I].EndFrame) then
      begin
        AddBreak(LOver.Cells[I].StartFrame);
        AddBreak(LOver.Cells[I].EndFrame);
      end;
    end;
    { Include exact span boundaries so cells straddling adjacent/overlapping role
      spans split cleanly right at each part's authorized start/end frame. }
    if Length(AIncludedSpans) > 0 then
    begin
      for I := 0 to High(AIncludedSpans) do
      begin
        if (AIncludedSpans[I].StartFrame > 0) and (AIncludedSpans[I].StartFrame < LBase.TotalFrames) then
          AddBreak(AIncludedSpans[I].StartFrame);
        if (AIncludedSpans[I].EndFrame > 0) and (AIncludedSpans[I].EndFrame < LBase.TotalFrames) then
          AddBreak(AIncludedSpans[I].EndFrame);
      end;
    end
    else
    begin
      if (AStartFrame > 0) and (AStartFrame < LBase.TotalFrames) then AddBreak(AStartFrame);
      if (AEndFrame > 0) and (AEndFrame < LBase.TotalFrames) then AddBreak(AEndFrame);
    end;
    SortBreaks;

    LOut := Default(TFlatJournalData);
    LOut.RecordVersion := Max(LBase.RecordVersion, LOver.RecordVersion);
    LOut.TotalCells := Max(0, LBreakCount - 1);
    LOut.TotalFrames := LBase.TotalFrames;
    SetLength(LOut.Cells, LOut.TotalCells);

    for I := 0 to LOut.TotalCells - 1 do
    begin
      LF0 := LBreaks[I];
      LF1 := LBreaks[I + 1];
      LMid := LF0 + ((LF1 - LF0) div 2);
      LBi := FindCellAtFrame(LBase.Cells, LMid);
      LOi := FindCellAtFrame(LOver.Cells, LMid);
      LOut.Cells[I].StartFrame := LF0;
      LOut.Cells[I].EndFrame := LF1;
      LOut.Cells[I].FrameCount := LF1 - LF0;
      SetLength(LOut.Cells[I].Parts, LPartCount);
      if LOut.RecordVersion >= MusicDecisionExpressionVersion then
        SetLength(LOut.Cells[I].Expression, LPartCount);
      if LOut.RecordVersion >= MusicDecisionGateVersion then
        SetLength(LOut.Cells[I].Gates, LPartCount);

      LCellChanged := False;
      for P := 0 to LPartCount - 1 do
      begin
        if (P <= 5) and MayReplacePart(LBi, P, LF0, LF1) then
        begin
          if AActualStartFrame < 0 then AActualStartFrame := LF0;
          AActualEndFrame := LF1;
          LPartNew := SamplePartAt(LOver, LOi, P, LF0);
          if not SameChordPart(SamplePartAt(LBase, LBi, P, LF0), LPartNew) or
             not SameTraits(AttackTraits(LBase, LBi, P, LF0), AttackTraits(LOver, LOi, P, LF0)) then
            LCellChanged := True;
          LOut.Cells[I].Parts[P] := LPartNew;
          if LOut.RecordVersion >= MusicDecisionExpressionVersion then
          begin
            if (LOi >= 0) and (P <= High(LOver.Cells[LOi].Expression)) then
              LOut.Cells[I].Expression[P] := LOver.Cells[LOi].Expression[P]
            else
              LOut.Cells[I].Expression[P] := DefaultMusicalExpression;
          end;
          if LOut.RecordVersion >= MusicDecisionGateVersion then
          begin
            LOut.Cells[I].Gates[P] := AttackTraits(LOver, LOi, P, LF0);
            if (LPartNew.Action = caAttack) and (LOut.RecordVersion >= MusicDecisionExpressionVersion) and
               (LOut.Cells[I].Expression[P].GatePercent < 100) then
            begin
              LOut.Cells[I].Gates[P].Mode := mgOneShot;
              LOut.Cells[I].Gates[P].SpanFrames := LF1 - LF0;
              LOut.Cells[I].Gates[P].GateFrames :=
                MusicalExpressionGateLength(LF1 - LF0, LOut.Cells[I].Expression[P].GatePercent);
            end;
          end;
        end
        else
        begin
          LPartNew := SamplePartAt(LBase, LBi, P, LF0);
          LOut.Cells[I].Parts[P] := LPartNew;
          if LOut.RecordVersion >= MusicDecisionExpressionVersion then
          begin
            if (LBi >= 0) and (P <= High(LBase.Cells[LBi].Expression)) then
              LOut.Cells[I].Expression[P] := LBase.Cells[LBi].Expression[P]
            else
              LOut.Cells[I].Expression[P] := DefaultMusicalExpression;
          end;
          if LOut.RecordVersion >= MusicDecisionGateVersion then
          begin
            LOut.Cells[I].Gates[P] := AttackTraits(LBase, LBi, P, LF0);
            if (LPartNew.Action = caAttack) and (LBi >= 0) and (P <= High(LBase.Cells[LBi].Gates)) and
               (LBase.Cells[LBi].Gates[P].Mode <> mgUnspecified) and
               (LF0 = LBase.Cells[LBi].StartFrame) and
               (LF1 - LF0 = LBase.Cells[LBi].FrameCount) then
              LOut.Cells[I].Gates[P] := LBase.Cells[LBi].Gates[P]
            else if (LPartNew.Action = caAttack) and (LOut.RecordVersion >= MusicDecisionExpressionVersion) and
               (LOut.Cells[I].Expression[P].GatePercent < 100) then
            begin
              LOut.Cells[I].Gates[P].Mode := mgOneShot;
              LOut.Cells[I].Gates[P].SpanFrames := LF1 - LF0;
              LOut.Cells[I].Gates[P].GateFrames :=
                MusicalExpressionGateLength(LF1 - LF0, LOut.Cells[I].Expression[P].GatePercent);
            end;
          end;
        end;
      end;
      if LCellChanged then Inc(AChangedCells);
    end;
  end;

  if AGuardLead and not LPitchesTransferred then
    for I := 0 to LOut.TotalCells - 1 do
      if PartEditableAtFrames(2, LOut.Cells[I].StartFrame, LOut.Cells[I].EndFrame) then
        ApplyLeadHarmonicGuard(LOut.Cells[I].Parts);
  if (APreviousLogical <> nil) and (APerformanceReport <> nil) then
  begin
    if LPitchesTransferred then
    begin
      APerformanceReport.Add('lead_mapping', 'played_attacks');
      APerformanceReport.Add('repitched_cells', AChangedCells);
    end
    else APerformanceReport.Add('lead_mapping', 'score_overlay');
  end;
  LWriter := TStudioDecisionWriter.Create(ACatalogRoot, AJobId, ASuffix);
  try
    WriteFlatJournalChunks(LWriter, LOut, ASpliceProviders);
    Result := LWriter.Finish(LOut.TotalCells, LOut.TotalFrames, AProgress);
  finally
    LWriter.Free;
  end;
end;

function RevertStudioRetainedNotes(const ACatalogRoot, AJobId: String;
  const AMeta, ARevert: TJSONObject; const ABaseSource: TStream;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LSourceId: String;
  LSourceJob, LSourceDec, LNewDec, LReportJson: TJSONObject;
  LSourceStream: TFileStream;
  LParts: TStudioInpaintPartFlags;
  LStartFrame, LEndFrame, LChanged, LActStart, LActEnd: Int64;
  LAllParts: Boolean;
  I: Integer;
  LPasses: TJSONArray;
begin
  Result := nil;
  LSourceJob := nil;
  LSourceStream := nil;
  LNewDec := nil;
  try
    LSourceId := Trim(ARevert.Strings['source_job_id']);
    LStartFrame := ARevert.Int64s['start_frame'];
    LEndFrame := ARevert.Int64s['end_frame'];
    LAllParts := True;
    for I := 0 to 5 do
    begin
      LParts[I] := ARevert.Arrays['parts'].Booleans[I];
      if not LParts[I] then LAllParts := False;
    end;
    LSourceJob := ReadStudioJob(ACatalogRoot, LSourceId);
    LSourceDec := LSourceJob.Objects['results'].Objects['decisions'];
    LSourceStream := OpenStudioDecisionJournal(ACatalogRoot, LSourceDec, AProgress);

    LNewDec := SpliceStudioDecisionJournal(ACatalogRoot, AJobId, '',
      ABaseSource, LSourceStream, LParts, LStartFrame, LEndFrame,
      True, LAllParts, LChanged, LActStart, LActEnd, AProgress);

    LPasses := TJSONArray.Create;
    for I := 0 to 5 do
      if LParts[I] then LPasses.Add('revert:' + LowerCase(CPartNames[I]));

    LReportJson := TJSONObject.Create([
      'runtime_version', 1,
      'op_kind', 'revert',
      'source_job_id', LSourceId,
      'reverted_job_id', ARevert.Get('reverted_job_id', ''),
      'changed_cells', LChanged,
      'requested_start_frame', LStartFrame,
      'requested_end_frame', LEndFrame,
      'actual_start_frame', LActStart,
      'actual_end_frame', LActEnd,
      'seam_policy', 'non_destructive_git_revert']);
    LReportJson.Add('active_passes', LPasses);

    Result := TJSONObject.Create;
    Result.Add('decisions', LNewDec);
    LNewDec := nil;
    Result.Add('edit_report', LReportJson);
  finally
    LNewDec.Free;
    LSourceStream.Free;
    LSourceJob.Free;
  end;
end;

function LoadStudioJournalReceipt(const ACatalogRoot, AJobId: String;
  const APreferPerformed: Boolean; out AIsPerformed: Boolean): TJSONObject;
var
  LJob, LRes, LMeta: TJSONObject;
  LMetaPath: String;
begin
  Result := nil;
  AIsPerformed := False;
  LJob := nil;
  LMeta := nil;
  try
    LJob := ReadStudioJob(ACatalogRoot, AJobId);
    if (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then Exit;
    LRes := LJob.Objects['results'];
    if APreferPerformed then
    begin
      { A release edit shares the root notes but owns its own performance.
        Fall back to sidecars only for older results without this receipt. }
      if LRes.Find('performed_decisions') <> nil then
      begin
        Need((LRes.Find('performed_decisions') is TJSONObject) and
          (LRes.Objects['performed_decisions'].Get('status', '') = 'completed'),
          'Invalid performed journal for the selected take');
        AIsPerformed := True;
        Exit(TJSONObject(LRes.Objects['performed_decisions'].Clone));
      end;
      LMetaPath := StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'instrumental-stream-completed.json';
      if FileExists(LMetaPath) then
      try
        LMeta := ReadStudioJSON(LMetaPath);
        if (LMeta.Find('performed_decisions') <> nil) and
           (LMeta.Find('performed_decisions').JSONType = jtObject) and
           (LMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
        begin
          Result := TJSONObject(LMeta.Objects['performed_decisions'].Clone);
          AIsPerformed := True;
          Exit;
        end;
      except
        FreeAndNil(LMeta);
      end;
      { Older unedited replay jobs only identified their original performance. }
      if (LRes.Get('replay_source_job_id', '') <> '') and (LRes.Get('replay_source_job_id', '') <> AJobId) then
      begin
        LMetaPath := StudioJobDirectory(ACatalogRoot, LRes.Strings['replay_source_job_id']) +
          PathDelim + 'instrumental-stream-completed.json';
        if FileExists(LMetaPath) then
        try
          LMeta := ReadStudioJSON(LMetaPath);
          if (LMeta.Find('performed_decisions') <> nil) and
             (LMeta.Find('performed_decisions').JSONType = jtObject) and
             (LMeta.Objects['performed_decisions'].Get('status', '') = 'completed') then
          begin
            Result := TJSONObject(LMeta.Objects['performed_decisions'].Clone);
            AIsPerformed := True;
            Exit;
          end;
        except
          FreeAndNil(LMeta);
        end;
      end;
    end;
    if (LRes.Find('decisions') <> nil) and (LRes.Find('decisions').JSONType = jtObject) and
       (LRes.Objects['decisions'].Get('status', '') = 'completed') then
      Result := TJSONObject(LRes.Objects['decisions'].Clone);
  finally
    LMeta.Free;
    LJob.Free;
  end;
end;

function LoadJobFlatScore(const ACatalogRoot, AJobId: String;
  const APreferPerformed: Boolean; out AIsPerformed: Boolean): TFlatJournalData;
var
  LRec: TJSONObject;
  LS: TFileStream;
begin
  Result := Default(TFlatJournalData);
  AIsPerformed := False;
  LRec := LoadStudioJournalReceipt(ACatalogRoot, AJobId, APreferPerformed, AIsPerformed);
  if LRec = nil then Exit;
  LS := nil;
  try
    try
      LS := OpenStudioDecisionJournal(ACatalogRoot, LRec);
      Result := ReadFlatJournal(LS);
    except
      Result := Default(TFlatJournalData);
    end;
  finally
    LS.Free;
    LRec.Free;
  end;
end;

function InferChordLabelFromCell(const ACell: TFlatCellEntry): String;
var
  LBass, I, LMinP, LRootPc: Integer;
  LHasMin3, LHasMaj3, LHas5, LHasMin7, LHasMaj7, LHas9, LHasSus2, LHasSus4: Boolean;
  LDiff: Integer;
begin
  Result := '';
  LBass := -1;
  if (Length(ACell.Parts) > 0) and (ACell.Parts[0].Action <> caRest) and
     (Length(ACell.Parts[0].Tones) > 0) then
    LBass := ACell.Parts[0].Tones[0].Pitch;

  LMinP := 999;
  if (Length(ACell.Parts) > 1) and (ACell.Parts[1].Action <> caRest) and
     (Length(ACell.Parts[1].Tones) > 0) then
  begin
    for I := 0 to High(ACell.Parts[1].Tones) do
      if ACell.Parts[1].Tones[I].Pitch < LMinP then
        LMinP := ACell.Parts[1].Tones[I].Pitch;
  end;

  if LBass >= 0 then
    LRootPc := ((LBass mod 12) + 12) mod 12
  else if LMinP < 999 then
    LRootPc := ((LMinP mod 12) + 12) mod 12
  else
    Exit('');

  LHasMin3 := False;
  LHasMaj3 := False;
  LHas5 := False;
  LHasMin7 := False;
  LHasMaj7 := False;
  LHas9 := False;
  LHasSus2 := False;
  LHasSus4 := False;
  if (Length(ACell.Parts) > 1) and (ACell.Parts[1].Action <> caRest) then
    for I := 0 to High(ACell.Parts[1].Tones) do
    begin
      LDiff := (((ACell.Parts[1].Tones[I].Pitch - LRootPc) mod 12) + 12) mod 12;
      case LDiff of
        2: begin LHas9 := True; LHasSus2 := True; end;
        3: LHasMin3 := True;
        4: LHasMaj3 := True;
        5: LHasSus4 := True;
        7: LHas5 := True;
        10: LHasMin7 := True;
        11: LHasMaj7 := True;
      end;
    end;

  if LHasMin3 and (not LHasMaj3) then
  begin
    if LHasMin7 then Result := CChromaNames[LRootPc] + 'm7'
    else if LHas9 then Result := CChromaNames[LRootPc] + 'm(add9)'
    else Result := CChromaNames[LRootPc] + 'm';
  end
  else if LHasMaj3 then
  begin
    if LHasMaj7 then Result := CChromaNames[LRootPc] + 'maj7'
    else if LHasMin7 then Result := CChromaNames[LRootPc] + '7'
    else if LHas9 then Result := CChromaNames[LRootPc] + 'add9'
    else Result := CChromaNames[LRootPc];
  end
  else if LHasSus2 and LHas5 then
    Result := CChromaNames[LRootPc] + 'sus2'
  else if LHasSus4 and LHas5 then
    Result := CChromaNames[LRootPc] + 'sus4'
  else if LHas5 then
    Result := CChromaNames[LRootPc] + '5'
  else
    Result := CChromaNames[LRootPc];
end;

function BuildStudioInpaintHistory(const ACatalogRoot, AJobId: String;
  const AMaxPreviewCells: Integer; const AStartBar, AEndBar: Integer): TJSONObject;
type
  TRevEntry = record
    RevIndex: Integer;
    JobId: String;
    ParentJobId: String;
    Kind: String;
    OpKind: String;       // 'origin' | 'inpaint' | 'revert' | 'reperform'
    LabelText: String;
    GuidanceSummary: String;
    SectionId: String;
    SectionKind: String;
    CreatedAtMs: Int64;
    CreatedIso: String;
    Seed: Int64;
    StartFrame: Int64;
    EndFrame: Int64;
    StartBar: Integer;
    EndBar: Integer;
    ChangedCells: Int64;
    SymbolicChangedCells: Int64;
    SourceRevJobId: String;
    RevertedJobId: String;
    PartsTouched: TStudioInpaintPartFlags;
    HarmonyTouched: Boolean;
    RhythmTouched: Boolean;
    VariantSummary: String;
    ColorIndex: Integer;
  end;
var
  LChainIds: array of String;
  LChainCount, LHops, I, J, K, P, LRevIdx, LPartIdx, LCurIdx, LPrevIdx: Integer;
  LCurId, LNextId, LRootId, LKind, LOpKind, LLabel, LGuide, LShortHash: String;
  LJob, LReq, LRes, LMeta, LOpObj, LEditObj, LRevEditObj, LRepObj, LXRay: TJSONObject;
  LRevs: array of TRevEntry;
  LActiveScore, LParentScore, LRevScore: TFlatJournalData;
  LActiveIsPerf, LRevIsPerf, LParentIsPerf: Boolean;
  LRate, LBpm, LTonic, LBarCount, LBarIdx, LFullN, LPreviewN, LSpanStart, LSpanRev: Integer;
  LMeterNum, LCellsPerBar, LProdTotalBars: Integer;
  LMusicFrames, LFrameAt, LBarStartF, LBarEndF, LMidF, LRawTotalCells: Int64;
  LBarDurSec, LTotalSec, LCellStartSec, LCellDurSec: Double;
  LUseProdExactFrames, LProdCoversTrack: Boolean;
  LBlame: array[0..5] of array of Integer;  // LBlame[part][cell] = RevIndex (0..LChainCount-1)
  LBlameArr, LPartBlameArr, LSpansArr, LCommitsArr, LBranchesArr, LBarsArr: TJSONArray;
  LCellsArr, LNotesArr, LDrumsArr, LPartsMetaArr, LTouchedArr: TJSONArray;
  LCellObj, LNoteObj, LDrumObj, LBarObj, LSpanObj, LCommitObj, LPartObj, LBranchObj: TJSONObject;
  LProdGraph, LProdBarObj: TJSONObject;
  LAllJobsReport, LAllJobsRow, LAllJobsProv: TJSONObject;
  LAllJobsArr: TJSONArray;
  LCompSecsArr: TJSONArray;
  LCompSecObj, LPhrGraphObj, LPhrItemObj: TJSONObject;
  LSynthPlan: TProductionPlan;
  LSynthStarts: TProductionBarFrames;
  LSynthSecs: TCompositionSections;
  LSynthSecKind: TProductionSectionKind;
  LSynthDrumRole: TProductionDrumPhraseRole;
  LSynthCadSum, LSynthPrevCad, LSynthCadTok: String;
  LSynthHasRet: Boolean;
  LSynthMotif, LSynthS, LSynthP: Integer;
  LSibId, LSibParent, LSibRoot, LMetaPath, LChordLbl: String;
  LColorCounter: Integer;
  LUtc: TDateTime;
  LBarFrames: array of Int64;

  function FindBarForFrame(const AFrame: Int64): Integer;
  var
    LLo, LHi, LMid: Integer;
  begin
    if LBarCount <= 1 then Exit(0);
    if AFrame <= LBarFrames[0] then Exit(0);
    if AFrame >= LBarFrames[LBarCount - 1] then Exit(LBarCount - 1);
    LLo := 0;
    LHi := LBarCount - 1;
    while LLo < LHi do
    begin
      LMid := LLo + ((LHi - LLo + 1) div 2);
      if LBarFrames[LMid] <= AFrame then
        LLo := LMid
      else
        LHi := LMid - 1;
    end;
    Result := LLo;
  end;
begin
  Result := TJSONObject.Create;
  LXRay := nil;
  LAllJobsReport := nil;
  try
    try
      { 1. Collect lineage chain from AJobId up to root (bounded to 64 hops) }
    SetLength(LChainIds, 64);
    LChainCount := 0;
    LCurId := Trim(AJobId);
    LHops := 0;
    while (LCurId <> '') and (LHops < 64) do
    begin
      Inc(LHops);
      LJob := nil;
      LReq := nil;
      try
        LJob := ReadStudioJob(ACatalogRoot, LCurId);
        LChainIds[LChainCount] := LCurId;
        Inc(LChainCount);
        LKind := LJob.Get('kind', '');
        if (LKind = 'instrumental_generate') or (LKind = 'instrumental_style') then
          Break;
        LNextId := '';
        if (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
          LNextId := Trim(LJob.Objects['results'].Get('parent_job_id', ''));
        if LNextId = '' then
        try
          LReq := ReadStudioJobRequest(ACatalogRoot, LCurId);
          LNextId := Trim(LReq.Get('parent_job_id', ''));
        except
          LNextId := '';
        end;
        if (LNextId = '') or (LNextId = LCurId) then Break;
        LCurId := LNextId;
      finally
        LReq.Free;
        LJob.Free;
      end;
    end;
    Need(LChainCount > 0, 'Job not found for Guided Inpaint');

    { Reverse so index 0 = v0 (Root Origin) and index LChainCount-1 = Active Job }
    SetLength(LRevs, LChainCount);
    LColorCounter := 0;
    for I := 0 to LChainCount - 1 do
    begin
      LCurId := LChainIds[LChainCount - 1 - I];
      LRevs[I] := Default(TRevEntry);
      LRevs[I].RevIndex := I;
      LRevs[I].JobId := LCurId;
      LJob := nil;
      LReq := nil;
      LMeta := nil;
      try
        LJob := ReadStudioJob(ACatalogRoot, LCurId);
        try LReq := ReadStudioJobRequest(ACatalogRoot, LCurId); except LReq := nil; end;
        LMetaPath := StudioJobDirectory(ACatalogRoot, LCurId) + PathDelim + 'instrumental-stream-completed.json';
        if FileExists(LMetaPath) then
          try LMeta := ReadStudioJSON(LMetaPath); except LMeta := nil; end;

        LRevs[I].Kind := LJob.Get('kind', '');
        LRevs[I].CreatedAtMs := ReadStudioJobCreatedAtMs(ACatalogRoot, LCurId);
        if LRevs[I].CreatedAtMs > 0 then
        begin
          LUtc := UnixToDateTime(LRevs[I].CreatedAtMs div 1000, True);
          LRevs[I].CreatedIso := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', LUtc);
        end;
        LRes := nil;
        if (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
          LRes := LJob.Objects['results'];

        if LRes <> nil then
        begin
          LRevs[I].ParentJobId := Trim(LRes.Get('parent_job_id', ''));
          LRevs[I].VariantSummary := Trim(LRes.Get('variant_summary', ''));
        end;
        if (LRevs[I].ParentJobId = '') and (LReq <> nil) then
          LRevs[I].ParentJobId := Trim(LReq.Get('parent_job_id', ''));

        if I = 0 then
        begin
          LRevs[I].OpKind := 'origin';
          LRevs[I].LabelText := 'Original Track (v0)';
          LRevs[I].ColorIndex := 0;
          for P := 0 to 5 do LRevs[I].PartsTouched[P] := True;
        end
        else if LRevs[I].Kind = 'instrumental_reperform' then
        begin
          LRevs[I].OpKind := 'reperform';
          LRevs[I].LabelText := IfThen(LRevs[I].VariantSummary <> '', LRevs[I].VariantSummary, 'Sound / Mix Take');
          Inc(LColorCounter);
          LRevs[I].ColorIndex := ((LColorCounter - 1) mod 7) + 1;
        end
        else
        begin
          Inc(LColorCounter);
          LRevs[I].ColorIndex := ((LColorCounter - 1) mod 7) + 1;
          LOpObj := nil;
          if (LRes <> nil) and (LRes.Find('inpaint_op') <> nil) and
             (LRes.Find('inpaint_op').JSONType = jtObject) then
            LOpObj := LRes.Objects['inpaint_op']
          else if (LMeta <> nil) and (LMeta.Find('inpaint_op') <> nil) and
             (LMeta.Find('inpaint_op').JSONType = jtObject) then
            LOpObj := LMeta.Objects['inpaint_op'];

          if LOpObj <> nil then
          begin
            LRevs[I].OpKind := LOpObj.Get('op_kind', 'inpaint');
            LRevs[I].LabelText := Trim(LOpObj.Get('label', ''));
            LRevs[I].GuidanceSummary := Trim(LOpObj.Get('guidance_summary', ''));
            LRevs[I].SectionId := Trim(LOpObj.Get('section_id', ''));
            LRevs[I].SectionKind := Trim(LOpObj.Get('section_kind', ''));
            LRevs[I].Seed := LOpObj.Get('seed', Int64(0));
            LRevs[I].StartFrame := LOpObj.Get('start_frame', Int64(0));
            LRevs[I].EndFrame := LOpObj.Get('end_frame', Int64(0));
            LRevs[I].StartBar := LOpObj.Get('start_bar', 0);
            LRevs[I].EndBar := LOpObj.Get('end_bar', 0);
            LRevs[I].SourceRevJobId := Trim(LOpObj.Get('source_rev_job_id', ''));
            LRevs[I].RevertedJobId := Trim(LOpObj.Get('reverted_job_id', ''));
            LRevs[I].HarmonyTouched := LOpObj.Get('harmony', False);
            LRevs[I].RhythmTouched := LOpObj.Get('rhythm', False);
            if (LOpObj.Find('parts') <> nil) and (LOpObj.Find('parts').JSONType = jtArray) then
              for P := 0 to Min(5, LOpObj.Arrays['parts'].Count - 1) do
                LRevs[I].PartsTouched[P] := LOpObj.Arrays['parts'].Booleans[P];
          end
          else
          begin
            { Fallback for legacy instrumental_regenerate jobs without inpaint_op }
            LRevs[I].OpKind := 'inpaint';
            LEditObj := nil;
            if (LRes <> nil) and (LRes.Find('note_edit') <> nil) and
               (LRes.Find('note_edit').JSONType = jtObject) then
              LEditObj := LRes.Objects['note_edit']
            else if (LReq <> nil) and (LReq.Find('note_edit') <> nil) and
               (LReq.Find('note_edit').JSONType = jtObject) then
              LEditObj := LReq.Objects['note_edit'];
            if LEditObj <> nil then
            begin
              LRevs[I].StartFrame := LEditObj.Get('start_frame', Int64(0));
              LRevs[I].EndFrame := LEditObj.Get('end_frame', Int64(0));
              LRevs[I].Seed := LEditObj.Get('seed', Int64(0));
              LRevs[I].HarmonyTouched := LEditObj.Get('harmony', False);
              LRevs[I].RhythmTouched := LEditObj.Get('rhythm', False);
              if (LEditObj.Find('parts') <> nil) and (LEditObj.Find('parts').JSONType = jtArray) then
                for P := 0 to Min(5, LEditObj.Arrays['parts'].Count - 1) do
                  LRevs[I].PartsTouched[P] := LEditObj.Arrays['parts'].Booleans[P];
            end;
          end;

          if (LRes <> nil) and (LRes.Find('edit_report') <> nil) and
             (LRes.Find('edit_report').JSONType = jtObject) then
          begin
            LRepObj := LRes.Objects['edit_report'];
            LRevs[I].ChangedCells := LRepObj.Get('changed_cells', Int64(0));
            LRevs[I].SymbolicChangedCells := LRevs[I].ChangedCells;
            if LRevs[I].EndFrame <= LRevs[I].StartFrame then
            begin
              LRevs[I].StartFrame := Max(Int64(0), LRepObj.Get('actual_start_frame', Int64(0)));
              LRevs[I].EndFrame := Max(Int64(0), LRepObj.Get('actual_end_frame', Int64(0)));
            end;
          end;

          if LRevs[I].LabelText = '' then
          begin
            if LRevs[I].OpKind = 'revert' then
              LRevs[I].LabelText := IfThen(LRevs[I].VariantSummary <> '', LRevs[I].VariantSummary, 'Reverted Passage')
            else
              LRevs[I].LabelText := IfThen(LRevs[I].VariantSummary <> '', LRevs[I].VariantSummary, 'Guided Inpaint');
          end;
        end;
      finally
        LMeta.Free;
        LReq.Free;
        LJob.Free;
      end;
    end;

    LRootId := LRevs[0].JobId;

    { 2. Read full job X-Ray metadata for the active job }
    LXRay := ReadStudioJobXRay(ACatalogRoot, AJobId);
    LRate := Max(1, LXRay.Get('sample_rate', 48000));
    LMusicFrames := Max(Int64(1), LXRay.Get('music_frames', Int64(LRate)));
    LBpm := Max(40, Min(240, LXRay.Get('tempo_bpm', 116)));
    LTonic := LXRay.Get('tonic', 0);
    LTotalSec := ToFloat64(LMusicFrames) / ToFloat64(LRate);

    { 3. Decode active score (preferring performed_decisions so UI matches heard audio 1:1!) }
    LActiveScore := LoadJobFlatScore(ACatalogRoot, AJobId, True, LActiveIsPerf);
    LFullN := LActiveScore.TotalCells;
    if AMaxPreviewCells <= 0 then
      LPreviewN := LFullN
    else
      LPreviewN := Min(LFullN, AMaxPreviewCells);

    { 4. Compute true musical bar grid:
         - Use stitched multi-chapter production_graph.bars when complete (and exact
           recorded start_frame/end_frame when present).
         - For legacy 600s tracks whose production_graph only retained Chapter 0 (64 bars),
           never stretch 64 macro-bars over 600s; compute true musical bars from
           total_bars / total_cells / tempo_bpm! }
    LProdGraph := nil;
    if (LXRay.Find('production_graph') <> nil) and (LXRay.Find('production_graph').JSONType = jtObject) then
      LProdGraph := LXRay.Objects['production_graph'];

    LMeterNum := 4;
    if (LXRay.Find('rhythm_lattice') <> nil) and (LXRay.Find('rhythm_lattice').JSONType = jtObject) then
      LMeterNum := Max(2, Min(12, LXRay.Objects['rhythm_lattice'].Get('meter_numerator', 4)));
    LBarDurSec := (ToFloat64(LMeterNum) * 60.0) / ToFloat64(LBpm);

    LBarCount := 0;
    LUseProdExactFrames := False;
    LProdCoversTrack := False;
    if (LProdGraph <> nil) and (LProdGraph.Find('bars') <> nil) and
       (LProdGraph.Find('bars').JSONType = jtArray) and (LProdGraph.Arrays['bars'].Count > 0) then
    begin
      LProdTotalBars := LProdGraph.Get('total_bars', LProdGraph.Arrays['bars'].Count);
      LProdCoversTrack := (LProdGraph.Arrays['bars'].Count >= LProdTotalBars) and
        ((LTotalSec / ToFloat64(LProdGraph.Arrays['bars'].Count)) <= (LBarDurSec * 1.45));
      if LProdCoversTrack then
      begin
        LBarCount := LProdGraph.Arrays['bars'].Count;
        LProdBarObj := LProdGraph.Arrays['bars'].Objects[LBarCount - 1];
        if (LProdGraph.Arrays['bars'].Objects[0].Find('start_frame') <> nil) and
           (LProdBarObj.Find('end_frame') <> nil) and
           (LProdBarObj.Int64s['end_frame'] >= (LMusicFrames * 9) div 10) then
          LUseProdExactFrames := True;
      end
      else if (LProdTotalBars > LProdGraph.Arrays['bars'].Count) and
              ((LTotalSec / ToFloat64(LProdTotalBars)) <= (LBarDurSec * 1.45)) then
        LBarCount := LProdTotalBars;
    end;
    if LBarCount <= 0 then
    begin
      LRawTotalCells := LXRay.Get('total_cells', Int64(0));
      LCellsPerBar := Max(2, LMeterNum * 2);
      if LRawTotalCells > 0 then
      begin
        LBarCount := Max(1, Integer((LRawTotalCells + LCellsPerBar - 1) div LCellsPerBar));
        if ((LTotalSec / ToFloat64(LBarCount)) > (LBarDurSec * 1.45)) or
           ((LTotalSec / ToFloat64(LBarCount)) < (LBarDurSec * 0.55)) then
          LBarCount := Max(1, Round(LTotalSec / Max(0.25, LBarDurSec)));
      end
      else
        LBarCount := Max(1, Round(LTotalSec / Max(0.25, LBarDurSec)));
    end;

    SetLength(LBarFrames, LBarCount + 1);
    if LUseProdExactFrames then
    begin
      LBarFrames[0] := 0;
      for I := 0 to LBarCount - 1 do
      begin
        LBarStartF := LProdGraph.Arrays['bars'].Objects[I].Get('start_frame', Int64(0));
        if (I > 0) and (LBarStartF < LBarFrames[I - 1]) then
          LBarStartF := LBarFrames[I - 1];
        LBarFrames[I] := Min(LMusicFrames, Max(Int64(0), LBarStartF));
      end;
      LBarFrames[0] := 0;
      LBarFrames[LBarCount] := LMusicFrames;
    end
    else
    begin
      for I := 0 to LBarCount do
        LBarFrames[I] := Round((ToFloat64(I) / ToFloat64(LBarCount)) * ToFloat64(LMusicFrames));
      LBarFrames[0] := 0;
      LBarFrames[LBarCount] := LMusicFrames;
    end;

    { Backfill start_bar / end_bar on revisions that didn't record them explicitly }
    for I := 1 to LChainCount - 1 do
    begin
      if (LRevs[I].EndBar <= 0) and (LRevs[I].EndFrame > LRevs[I].StartFrame) then
      begin
        LRevs[I].StartBar := FindBarForFrame(LRevs[I].StartFrame);
        LRevs[I].EndBar := Max(LRevs[I].StartBar,
          FindBarForFrame(Max(LRevs[I].StartFrame, LRevs[I].EndFrame - 1)));
      end;
    end;

    { 5. Compute TRUE Per-Part x Per-Cell Git Blame across ALL cells (0..LFullN-1)
         so blame_spans cover 100% of long-form 600s+ tracks! }
    for P := 0 to 5 do
    begin
      SetLength(LBlame[P], LFullN);
      for I := 0 to LFullN - 1 do
        LBlame[P][I] := 0; // v0 Origin by default
    end;

    if (LChainCount > 1) and (LFullN > 0) then
    begin
      LParentScore := LoadJobFlatScore(ACatalogRoot, LRevs[0].JobId, LActiveIsPerf, LParentIsPerf);
      for LRevIdx := 1 to LChainCount - 1 do
      begin
        if LRevs[LRevIdx].OpKind = 'reperform' then
          Continue; // Pure WAV re-renders do not change note ownership
        LRevScore := LoadJobFlatScore(ACatalogRoot, LRevs[LRevIdx].JobId, LActiveIsPerf, LRevIsPerf);
        { [v56 MCP-CW-04] Count exact changed cells on the active performed score so
          commits[].changed_cells matches studio_inpaint_compare 1:1 while preserving
          symbolic_changed_cells from Graph 1 edit_report! }
        LRevs[LRevIdx].ChangedCells := 0;
        for I := 0 to LFullN - 1 do
        begin
          LMidF := LActiveScore.Cells[I].StartFrame + (LActiveScore.Cells[I].FrameCount div 2);
          LCurIdx := FindCellAtFrame(LRevScore.Cells, LMidF);
          LPrevIdx := FindCellAtFrame(LParentScore.Cells, LMidF);
          if (LCurIdx >= 0) and (LPrevIdx >= 0) then
          begin
            for P := 0 to 5 do
              if (P <= High(LRevScore.Cells[LCurIdx].Parts)) and
                 (P <= High(LParentScore.Cells[LPrevIdx].Parts)) and
                 (not SameChordPart(LRevScore.Cells[LCurIdx].Parts[P],
                                    LParentScore.Cells[LPrevIdx].Parts[P])) then
              begin
                Inc(LRevs[LRevIdx].ChangedCells);
                Break;
              end;
          end;
          if (LRevs[LRevIdx].EndFrame > LRevs[LRevIdx].StartFrame) and
             ((LActiveScore.Cells[I].EndFrame <= LRevs[LRevIdx].StartFrame) or
              (LActiveScore.Cells[I].StartFrame >= LRevs[LRevIdx].EndFrame)) then
            Continue;

          for P := 0 to 5 do
          begin
            if not LRevs[LRevIdx].PartsTouched[P] then Continue;
            if (LCurIdx >= 0) and (LPrevIdx >= 0) and
               (P <= High(LRevScore.Cells[LCurIdx].Parts)) and
               (P <= High(LParentScore.Cells[LPrevIdx].Parts)) then
            begin
              if not SameChordPart(LRevScore.Cells[LCurIdx].Parts[P],
                                   LParentScore.Cells[LPrevIdx].Parts[P]) then
                LBlame[P][I] := LRevIdx
              else if (LRevs[LRevIdx].OpKind = 'revert') or (LRevs[LRevIdx].OpKind = 'inpaint') then
              begin
                { Even if a cell happened to re-solve to the same rest/note inside the
                  explicitly targeted edit region, mark ownership on inpaint/revert so the
                  operator always sees the exact region touched by vK and can revert it! }
                if (LRevs[LRevIdx].EndFrame > LRevs[LRevIdx].StartFrame) and
                   (LMidF >= LRevs[LRevIdx].StartFrame) and (LMidF < LRevs[LRevIdx].EndFrame) then
                  LBlame[P][I] := LRevIdx;
              end;
            end;
          end;
        end;
        LParentScore := LRevScore;
      end;
    end;

    { 6. Assemble JSON response }
    Result.Add('format', 'pythian.studio.inpaint.history.v1');
    Result.Add('job_id', AJobId);
    Result.Add('root_job_id', LRootId);
    Result.Add('parent_job_id', LRevs[LChainCount - 1].ParentJobId);
    Result.Add('plan_sha256', LXRay.Get('plan_sha256', ''));
    Result.Add('project_id', LXRay.Get('project_id', ''));
    Result.Add('project_revision', LXRay.Get('project_revision', 1));
    Result.Add('project_snapshot_sha256', LXRay.Get('project_snapshot_sha256', ''));
    Result.Add('sample_rate', LRate);
    Result.Add('music_frames', LMusicFrames);
    Result.Add('duration_sec', Round(LTotalSec * 1000.0) / 1000.0);
    Result.Add('tempo_bpm', LBpm);
    Result.Add('tonic', LTonic);
    Result.Add('bar_count', LBarCount);
    Result.Add('total_cells', LActiveScore.TotalCells);
    Result.Add('preview_cells', LPreviewN);
    Result.Add('using_performed_decisions', LActiveIsPerf);
    Result.Add('current_rev_index', LChainCount - 1);
    Result.Add('inpaint_depth', ComputeStudioInpaintDepth(ACatalogRoot, AJobId));
    Result.Add('max_inpaint_depth', MaxStudioInpaintDepth);
    Result.Add('can_inpaint', (LXRay.Get('can_regenerate', False)) and
      (ComputeStudioInpaintDepth(ACatalogRoot, AJobId) < MaxStudioInpaintDepth));
    Result.Add('harmonic_clash_guard', LXRay.Get('harmonic_clash_guard', False));

    if LXRay.Find('instruments') <> nil then
      Result.Add('instruments', LXRay.Arrays['instruments'].Clone);
    if LXRay.Find('levels') <> nil then
      Result.Add('levels', LXRay.Arrays['levels'].Clone);
    if LXRay.Find('physical_modeling') <> nil then
      Result.Add('physical_modeling', LXRay.Objects['physical_modeling'].Clone);
    if LXRay.Find('tone_rigs') <> nil then
      Result.Add('tone_rigs', LXRay.Arrays['tone_rigs'].Clone);
    if LXRay.Find('provenance') <> nil then
      Result.Add('provenance', LXRay.Objects['provenance'].Clone);
    if LXRay.Find('production_graph') <> nil then
      Result.Add('production_graph', LXRay.Objects['production_graph'].Clone);
    if LXRay.Find('phrase_graph') <> nil then
      Result.Add('phrase_graph', LXRay.Objects['phrase_graph'].Clone);
    if (LXRay.Find('hook_kinship') <> nil) and (LXRay.Find('hook_kinship').JSONType = jtObject) then
      Result.Add('hook_kinship', LXRay.Objects['hook_kinship'].Clone);
    if (LXRay.Find('hook_return_constraints') <> nil) and (LXRay.Find('hook_return_constraints').JSONType = jtArray) then
      Result.Add('hook_return_constraints', LXRay.Arrays['hook_return_constraints'].Clone);

    { Expose solved composition_sections directly, or synthesize cleanly from
      production_graph.bars for legacy tracks that predate explicit section arrays. }
    if (LXRay.Find('composition_sections') <> nil) and
       (LXRay.Find('composition_sections').JSONType = jtArray) and
       (LXRay.Arrays['composition_sections'].Count > 0) then
      Result.Add('composition_sections', LXRay.Arrays['composition_sections'].Clone)
    else if (LProdGraph <> nil) and (LProdGraph.Find('bars') <> nil) and
            (LProdGraph.Find('bars').JSONType = jtArray) and
            (LProdGraph.Arrays['bars'].Count > 0) and (LBarCount > 0) then
    begin
      LSynthPlan := Default(TProductionPlan);
      LSynthPlan.Enabled := True;
      LSynthPlan.Solved := True;
      LSynthPlan.BarCount := Min(LBarCount, LProdGraph.Arrays['bars'].Count);
      SetLength(LSynthPlan.Bars, LSynthPlan.BarCount);
      SetLength(LSynthStarts, LSynthPlan.BarCount);
      for I := 0 to LSynthPlan.BarCount - 1 do
      begin
        LProdBarObj := LProdGraph.Arrays['bars'].Objects[I];
        LSynthStarts[I] := LBarFrames[I];
        LSynthSecKind := pskThemeA;
        if not TryParseProductionSectionToken(LProdBarObj.Get('section', ''), LSynthSecKind) then
          LSynthSecKind := pskThemeA;
        LSynthDrumRole := dprPocketA;
        if not TryParseProductionDrumPhraseToken(LProdBarObj.Get('drum_phrase', ''), LSynthDrumRole) then
          LSynthDrumRole := dprPocketA;
        LSynthPlan.Bars[I].BarIndex := I;
        LSynthPlan.Bars[I].Section := LSynthSecKind;
        LSynthPlan.Bars[I].SectionToken := ProductionSectionToken(LSynthSecKind);
        LSynthPlan.Bars[I].ArcToken := LProdBarObj.Get('arc', '');
        LSynthPlan.Bars[I].DrumPhrase := LSynthDrumRole;
        if LSynthSecKind in [pskThemeA, pskThemeAVar] then
          LSynthPlan.Bars[I].SectionMotifSlot := 0
        else if LSynthSecKind = pskContrastB then
          LSynthPlan.Bars[I].SectionMotifSlot := 1
        else
          LSynthPlan.Bars[I].SectionMotifSlot := -1;
      end;
      LSynthSecs := BuildCompositionSections(LSynthPlan, LSynthStarts, LMusicFrames);
      LPhrGraphObj := nil;
      if (LXRay.Find('phrase_graph') <> nil) and (LXRay.Find('phrase_graph').JSONType = jtObject) then
        LPhrGraphObj := LXRay.Objects['phrase_graph'];
      LCompSecsArr := TJSONArray.Create;
      for LSynthS := 0 to High(LSynthSecs) do
      begin
        LSynthCadSum := '';
        LSynthPrevCad := '';
        LSynthHasRet := LSynthSecs[LSynthS].HasHookReturn;
        LSynthMotif := LSynthSecs[LSynthS].MotifSlot;
        if (LPhrGraphObj <> nil) and (LPhrGraphObj.Find('phrases') <> nil) and
           (LPhrGraphObj.Find('phrases').JSONType = jtArray) then
        begin
          for LSynthP := 0 to LPhrGraphObj.Arrays['phrases'].Count - 1 do
          begin
            if LPhrGraphObj.Arrays['phrases'][LSynthP].JSONType <> jtObject then Continue;
            LPhrItemObj := LPhrGraphObj.Arrays['phrases'].Objects[LSynthP];
            if (LPhrItemObj.Get('end_bar', 0) < LSynthSecs[LSynthS].StartBar) or
               (LPhrItemObj.Get('start_bar', 0) > LSynthSecs[LSynthS].EndBar) then Continue;
            if LPhrItemObj.Get('is_hook_return', False) then LSynthHasRet := True;
            LSynthCadTok := LPhrItemObj.Get('harmonic_cadence', '');
            if (LSynthCadTok <> '') and (LSynthCadTok <> LSynthPrevCad) then
            begin
              if LSynthCadSum <> '' then LSynthCadSum := LSynthCadSum + ' -> ';
              LSynthCadSum := LSynthCadSum + LSynthCadTok;
              LSynthPrevCad := LSynthCadTok;
            end;
          end;
        end;
        LCompSecObj := TJSONObject.Create;
        LCompSecObj.Add('index', LSynthSecs[LSynthS].Index);
        LCompSecObj.Add('section_id', LSynthSecs[LSynthS].SectionId);
        LCompSecObj.Add('kind', LSynthSecs[LSynthS].LabelName);
        LCompSecObj.Add('token', LSynthSecs[LSynthS].Token);
        LCompSecObj.Add('start_bar', LSynthSecs[LSynthS].StartBar);
        LCompSecObj.Add('end_bar', LSynthSecs[LSynthS].EndBar);
        LCompSecObj.Add('start_frame', LSynthSecs[LSynthS].StartFrame);
        LCompSecObj.Add('end_frame', LSynthSecs[LSynthS].EndFrame);
        LCompSecObj.Add('start_sec', Round((ToFloat64(LSynthSecs[LSynthS].StartFrame) / ToFloat64(LRate)) * 1000.0) / 1000.0);
        LCompSecObj.Add('end_sec', Round((ToFloat64(LSynthSecs[LSynthS].EndFrame) / ToFloat64(LRate)) * 1000.0) / 1000.0);
        LCompSecObj.Add('motif_slot', LSynthMotif);
        LCompSecObj.Add('arc_summary', LSynthSecs[LSynthS].ArcSummary);
        LCompSecObj.Add('cadence_summary', LSynthCadSum);
        LCompSecObj.Add('transition_kind', LSynthSecs[LSynthS].TransitionKind);
        LCompSecObj.Add('has_hook_return', LSynthHasRet);
        LCompSecsArr.Add(LCompSecObj);
      end;
      Result.Add('composition_sections', LCompSecsArr);
    end;

    { Bar grid metadata (optionally sliced to [AStartBar..AEndBar] for surgical MCP reads) }
    LBarsArr := TJSONArray.Create;
    for I := 0 to LBarCount - 1 do
    begin
      if (AStartBar >= 0) and (I < AStartBar) then Continue;
      if (AEndBar >= 0) and (I > AEndBar) then Continue;
      LBarStartF := LBarFrames[I];
      LBarEndF := LBarFrames[I + 1];
      LBarObj := TJSONObject.Create;
      LBarObj.Add('bar', I);
      LBarObj.Add('start_frame', LBarStartF);
      LBarObj.Add('end_frame', LBarEndF);
      LBarObj.Add('start_sec', Round((ToFloat64(LBarStartF) / ToFloat64(LRate)) * 1000.0) / 1000.0);
      LBarObj.Add('end_sec', Round((ToFloat64(LBarEndF) / ToFloat64(LRate)) * 1000.0) / 1000.0);
      LChordLbl := '';
      LCurIdx := FindCellAtFrame(LActiveScore.Cells, LBarStartF + ((LBarEndF - LBarStartF) div 8));
      if (LCurIdx >= 0) and (LCurIdx < LActiveScore.TotalCells) then
        LChordLbl := InferChordLabelFromCell(LActiveScore.Cells[LCurIdx]);
      LBarObj.Add('chord', LChordLbl);
      if (LProdGraph <> nil) and (LProdGraph.Find('bars') <> nil) and
         (I < LProdGraph.Arrays['bars'].Count) then
      begin
        LProdBarObj := LProdGraph.Arrays['bars'].Objects[I];
        if LProdBarObj.Get('section', '') <> '' then
          LBarObj.Add('section', LProdBarObj.Get('section', ''));
        LBarObj.Add('arc', LProdBarObj.Get('arc', ''));
        LBarObj.Add('texture', LProdBarObj.Get('texture', ''));
        LBarObj.Add('feel', LProdBarObj.Get('feel', ''));
        LBarObj.Add('fx_space', LProdBarObj.Get('fx_space', LProdBarObj.Get('fx', '')));
        LBarObj.Add('bpm', LProdBarObj.Get('bpm', LProdBarObj.Get('bar_bpm', LBpm)));
      end
      else
      begin
        LBarObj.Add('arc', '');
        LBarObj.Add('texture', '');
        LBarObj.Add('feel', '');
        LBarObj.Add('fx_space', '');
        LBarObj.Add('bpm', LBpm);
      end;
      LBarsArr.Add(LBarObj);
    end;
    Result.Add('bars', LBarsArr);
    if (AStartBar >= 0) or (AEndBar >= 0) then
    begin
      Result.Add('slice_start_bar', Max(0, AStartBar));
      Result.Add('slice_end_bar', IfThen(AEndBar >= 0, Min(LBarCount - 1, AEndBar), LBarCount - 1));
    end;

    { Full decoded multi-track score cells (sliced cleanly when start_bar/end_bar requested) }
    LCellsArr := TJSONArray.Create;
    for I := 0 to IfThen((AStartBar >= 0) or (AEndBar >= 0), LFullN - 1, LPreviewN - 1) do
    begin
      LCellStartSec := ToFloat64(LActiveScore.Cells[I].StartFrame) / ToFloat64(LRate);
      LCellDurSec := ToFloat64(LActiveScore.Cells[I].FrameCount) / ToFloat64(LRate);
      LBarIdx := FindBarForFrame(LActiveScore.Cells[I].StartFrame);
      if (AStartBar >= 0) and (LBarIdx < AStartBar) then Continue;
      if (AEndBar >= 0) and (LBarIdx > AEndBar) then Continue;

      LCellObj := TJSONObject.Create;
      LCellObj.Add('cell', I);
      LCellObj.Add('bar', LBarIdx);
      LCellObj.Add('start_frame', LActiveScore.Cells[I].StartFrame);
      LCellObj.Add('end_frame', LActiveScore.Cells[I].EndFrame);
      LCellObj.Add('start_sec', Round(LCellStartSec * 1000.0) / 1000.0);
      LCellObj.Add('dur_sec', Round(LCellDurSec * 1000.0) / 1000.0);

      LNotesArr := TJSONArray.Create;
      LDrumsArr := TJSONArray.Create;
      for J := 0 to Min(2, High(LActiveScore.Cells[I].Parts)) do
      begin
        if LActiveScore.Cells[I].Parts[J].Action <> caRest then
          for K := 0 to High(LActiveScore.Cells[I].Parts[J].Tones) do
          begin
            LNoteObj := TJSONObject.Create;
            LNoteObj.Add('role', J);
            LNoteObj.Add('midi', LActiveScore.Cells[I].Parts[J].Tones[K].Pitch);
            LNoteObj.Add('vel', LActiveScore.Cells[I].Parts[J].Tones[K].Velocity);
            LNoteObj.Add('attack', LActiveScore.Cells[I].Parts[J].Action = caAttack);
            LNotesArr.Add(LNoteObj);
          end;
      end;
      for J := 3 to Min(5, High(LActiveScore.Cells[I].Parts)) do
      begin
        if (LActiveScore.Cells[I].Parts[J].Action = caAttack) and
           (Length(LActiveScore.Cells[I].Parts[J].Tones) > 0) then
        begin
          LDrumObj := TJSONObject.Create;
          LDrumObj.Add('drum', J - 3);
          LDrumObj.Add('vel', LActiveScore.Cells[I].Parts[J].Tones[0].Velocity);
          LDrumsArr.Add(LDrumObj);
        end;
      end;
      LCellObj.Add('notes', LNotesArr);
      LCellObj.Add('drums', LDrumsArr);
      LCellsArr.Add(LCellObj);
    end;
    Result.Add('score', TJSONObject.Create([
      'preview_cells', LCellsArr.Count,
      'total_cells', LActiveScore.TotalCells,
      'sample_rate', LRate,
      'cells', LCellsArr]));

    { Per-part metadata + compressed Git-Blame Spans + per-cell blame rev array }
    LPartsMetaArr := TJSONArray.Create;
    LBlameArr := TJSONArray.Create;
    for P := 0 to 5 do
    begin
      LPartObj := TJSONObject.Create;
      LPartObj.Add('index', P);
      LPartObj.Add('name', CPartNames[P]);
      if (LXRay.Find('parts') <> nil) and (P < LXRay.Arrays['parts'].Count) then
      begin
        LPartObj.Add('patch', LXRay.Arrays['parts'].Objects[P].Get('patch', ''));
        LPartObj.Add('level', LXRay.Arrays['parts'].Objects[P].Get('level', 75));
        LPartObj.Add('wav_bytes', LXRay.Arrays['parts'].Objects[P].Get('wav_bytes', Int64(0)));
        LPartObj.Add('attacks', LXRay.Arrays['parts'].Objects[P].Get('attacks', 0));
      end;

      { Compress LBlame[P][0..LFullN-1] into full-track contiguous git-blame spans
        (never truncated to preview_cells!), while keeping blame_cells bounded to LPreviewN. }
      LSpansArr := TJSONArray.Create;
      LPartBlameArr := TJSONArray.Create;
      for I := 0 to LPreviewN - 1 do
        LPartBlameArr.Add(LBlame[P][I]);
      if LFullN > 0 then
      begin
        LSpanStart := 0;
        LSpanRev := LBlame[P][0];
        for I := 1 to LFullN do
        begin
          if (I = LFullN) or (LBlame[P][I] <> LSpanRev) then
          begin
            LSpanObj := TJSONObject.Create;
            LSpanObj.Add('start_cell', LSpanStart);
            LSpanObj.Add('end_cell', I - 1);
            LSpanObj.Add('start_frame', LActiveScore.Cells[LSpanStart].StartFrame);
            LSpanObj.Add('end_frame', LActiveScore.Cells[I - 1].EndFrame);
            LSpanObj.Add('start_sec', Round((ToFloat64(LActiveScore.Cells[LSpanStart].StartFrame) / ToFloat64(LRate)) * 1000.0) / 1000.0);
            LSpanObj.Add('end_sec', Round((ToFloat64(LActiveScore.Cells[I - 1].EndFrame) / ToFloat64(LRate)) * 1000.0) / 1000.0);
            LSpanObj.Add('start_bar', FindBarForFrame(LActiveScore.Cells[LSpanStart].StartFrame));
            LSpanObj.Add('end_bar', FindBarForFrame(Max(Int64(0), LActiveScore.Cells[I - 1].EndFrame - 1)));
            LSpanObj.Add('rev_index', LSpanRev);
            LSpanObj.Add('job_id', LRevs[LSpanRev].JobId);
            LSpanObj.Add('parent_job_id', LRevs[LSpanRev].ParentJobId);
            LSpanObj.Add('op_kind', LRevs[LSpanRev].OpKind);
            LSpanObj.Add('label', LRevs[LSpanRev].LabelText);
            LSpanObj.Add('seed', LRevs[LSpanRev].Seed);
            LSpanObj.Add('color_index', LRevs[LSpanRev].ColorIndex);
            LSpanObj.Add('can_revert', (LSpanRev > 0) and (LRevs[LSpanRev].ParentJobId <> ''));
            LSpansArr.Add(LSpanObj);
            if I < LFullN then
            begin
              LSpanStart := I;
              LSpanRev := LBlame[P][I];
            end;
          end;
        end;
      end;
      LPartObj.Add('blame_spans', LSpansArr);
      LPartsMetaArr.Add(LPartObj);
      LBlameArr.Add(LPartBlameArr);
    end;
    Result.Add('parts', LPartsMetaArr);
    Result.Add('blame_cells', LBlameArr);

    { Optional dedicated Vocal Track score & metadata for Guided Inpaint + 3D Voxel Graph }
    if FileExists(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'vocal-score.json') then
    begin
      try
        Result.Add('vocal_score', ReadStudioJSON(StudioJobDirectory(ACatalogRoot, AJobId) + PathDelim + 'vocal-score.json'));
      except
        { Keep inpaint history resilient if optional sidecar is absent or unreadable }
      end;
    end;
    if (LXRay.Find('vocal_track') <> nil) and (LXRay.Find('vocal_track').JSONType = jtObject) then
      Result.Add('vocal_track', LXRay.Objects['vocal_track'].Clone);

    { Git-Log style revision commits (v0..vK) }
    LCommitsArr := TJSONArray.Create;
    for I := 0 to LChainCount - 1 do
    begin
      LCommitObj := TJSONObject.Create;
      LShortHash := Copy(StudioTextHash(LRevs[I].JobId), 1, 7);
      LCommitObj.Add('rev_index', I);
      LCommitObj.Add('rev_tag', 'v' + IntToStr(I));
      LCommitObj.Add('short_hash', LShortHash);
      LCommitObj.Add('job_id', LRevs[I].JobId);
      LCommitObj.Add('parent_job_id', LRevs[I].ParentJobId);
      LCommitObj.Add('kind', LRevs[I].Kind);
      LCommitObj.Add('op_kind', LRevs[I].OpKind);
      LCommitObj.Add('label', LRevs[I].LabelText);
      LCommitObj.Add('guidance_summary', LRevs[I].GuidanceSummary);
      if LRevs[I].SectionId <> '' then
        LCommitObj.Add('section_id', LRevs[I].SectionId);
      if LRevs[I].SectionKind <> '' then
        LCommitObj.Add('section_kind', LRevs[I].SectionKind);
      LCommitObj.Add('created_at_ms', LRevs[I].CreatedAtMs);
      LCommitObj.Add('created_at_iso', LRevs[I].CreatedIso);
      LCommitObj.Add('seed', LRevs[I].Seed);
      LCommitObj.Add('start_frame', LRevs[I].StartFrame);
      LCommitObj.Add('end_frame', LRevs[I].EndFrame);
      LCommitObj.Add('start_bar', LRevs[I].StartBar);
      LCommitObj.Add('end_bar', LRevs[I].EndBar);
      LCommitObj.Add('changed_cells', LRevs[I].ChangedCells);
      LCommitObj.Add('symbolic_changed_cells', LRevs[I].SymbolicChangedCells);
      LCommitObj.Add('source_rev_job_id', LRevs[I].SourceRevJobId);
      LCommitObj.Add('reverted_job_id', LRevs[I].RevertedJobId);
      LCommitObj.Add('harmony_touched', LRevs[I].HarmonyTouched);
      LCommitObj.Add('rhythm_touched', LRevs[I].RhythmTouched);
      LCommitObj.Add('color_index', LRevs[I].ColorIndex);
      LCommitObj.Add('is_head', I = LChainCount - 1);
      LCommitObj.Add('can_revert', (I > 0) and (LRevs[I].OpKind <> 'reperform') and (LRevs[I].ParentJobId <> ''));
      LTouchedArr := TJSONArray.Create;
      for P := 0 to 5 do LTouchedArr.Add(LRevs[I].PartsTouched[P]);
      LCommitObj.Add('parts_touched', LTouchedArr);
      LCommitsArr.Add(LCommitObj);
    end;
    Result.Add('commits', LCommitsArr);

    { Discover sibling branches / other child revisions sharing LRootId }
    LBranchesArr := TJSONArray.Create;
    try
      LAllJobsReport := ListStudioJobs(ACatalogRoot);
      EnrichStudioJobsWithProvenance(ACatalogRoot, LAllJobsReport);
      if (LAllJobsReport <> nil) and (LAllJobsReport.Find('jobs') <> nil) then
      begin
        LAllJobsArr := LAllJobsReport.Arrays['jobs'];
        for I := 0 to LAllJobsArr.Count - 1 do
        begin
          LAllJobsRow := LAllJobsArr.Objects[I];
          if LAllJobsRow.Get('status', '') <> 'completed' then Continue;
          LSibId := LAllJobsRow.Get('job_id', '');
          if (LSibId = '') or (LSibId = LRootId) then Continue;
          LKind := LAllJobsRow.Get('kind', '');
          if (LKind <> 'instrumental_regenerate') and (LKind <> 'instrumental_reperform') then Continue;
          LSibRoot := '';
          if (LAllJobsRow.Find('provenance') <> nil) and (LAllJobsRow.Find('provenance').JSONType = jtObject) then
          begin
            LAllJobsProv := LAllJobsRow.Objects['provenance'];
            LSibParent := LAllJobsProv.Get('parent_job_id', '');
            LSibRoot := LAllJobsProv.Get('replay_source_job_id', '');
          end
          else
            LSibParent := LAllJobsRow.Get('parent_job_id', '');
          { Match direct/descendant children of any revision in our current chain }
          J := 0;
          while J < LChainCount do
          begin
            if (LSibParent = LRevs[J].JobId) or (LSibRoot = LRevs[J].JobId) then Break;
            Inc(J);
          end;
          if J >= LChainCount then Continue;
          { Skip if already inside our active linear commit chain }
          K := 0;
          while K < LChainCount do
          begin
            if LRevs[K].JobId = LSibId then Break;
            Inc(K);
          end;
          if K < LChainCount then Continue;

          LBranchObj := TJSONObject.Create;
          LBranchObj.Add('job_id', LSibId);
          LBranchObj.Add('parent_job_id', LSibParent);
          LBranchObj.Add('kind', LKind);
          LBranchObj.Add('created_at_ms', LAllJobsRow.Get('created_at_ms', Int64(0)));
          if (LAllJobsRow.Find('provenance') <> nil) and (LAllJobsRow.Find('provenance').JSONType = jtObject) then
            LBranchObj.Add('label', LAllJobsRow.Objects['provenance'].Get('variant_summary', LSibId))
          else
            LBranchObj.Add('label', LSibId);
          LBranchesArr.Add(LBranchObj);
        end;
      end;
    except
      { Branch discovery is additive; never fail the primary history view }
    end;
    Result.Add('branches', LBranchesArr);
    except
      FreeAndNil(Result);
      raise;
    end;
  finally
    LAllJobsReport.Free;
    LXRay.Free;
  end;
end;

end.
