(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.source.activity;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson,
  pythian.wfc.source.activity;

{ Streaming read-only RMS/onset stem analyzer over a WAV stream (O(1) memory).
  Supports optional [AWindowStartFrame, AWindowEndFrame) cue slicing. }
function AnalyzeStemWaveStreamActivity(const AStream: TStream;
  const ARole: TSourceActivityRole; const ACellFrames: Integer;
  const AOrigin: TSourceActivityOrigin = saoRecordedRuntime;
  const AWindowStartFrame: Int64 = 0;
  const AWindowEndFrame: Int64 = -1): TRoleActivityCounts;

{ Strictly read-only end-to-end diagnostic trace of a saved Studio instrumental
  job across:
    1. proposal (recorded playlist_learning.source_activity if present; optional
       recomputed_from_source replay if ASourceWavPath is supplied)
    2. pooled_corpus (learned_style.production_corpus + motif_bank)
    3. wfc_domains (production_graph + phrase_graph + rhythm_lattice)
    4. logical_journal (decisions .pmd)
    5. performed_journal (performed_decisions .pmd)
    6. rendered_stems (parts 0..5 WAV streams)
  Never creates, edits, imports, retrains, rates or mutates the job directory.
  Never fabricates missing runtime fields; records exact missing field paths. }
function TraceStudioJobSourceActivity(const ACatalogRoot, AJobId: String;
  const ASourceWavPath: String = '';
  const AIncludeTimeline: Boolean = False;
  const ACueStartSec: Double = -1.0;
  const ACueEndSec: Double = -1.0): TSourceActivityReport;

{ Strictly read-only diagnostic over an arbitrary local WAV window through
  Pythian's ordinary observation -> proposal -> backing -> pooled corpus path. }
function AnalyzeSourceWavWindowActivity(const AWavPath: String;
  const AStartFrame, AEndFrame: Int64;
  const AForcedBpm: Double = 0.0;
  const AIncludeTimeline: Boolean = False): TSourceActivityReport;

{ Replays recorded provider_windows against explicitly matched source WAV paths,
  preserving per-window weights and marking any unresolved window unavailable
  rather than silently reading an unrelated source file. }
function ReplayProposalFromProviderWindows(const APlaylistLearning: TJSONObject;
  const ASourceWavPath: String; const AIncludeTimeline: Boolean): TSourceActivityStage;

implementation

uses
  Math,
  SysUtils,
  pythian.audio,
  pythian.hash,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.music.backing,
  pythian.music.decisions,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.tools.studio.jobs,
  pythian.tools.studio.decisions,
  pythian.tools.studio.style.json,
  pythian.tools.studio.sounds;

const
  CStemSilenceDb = -52.0;
  CStemAttackJumpDb = 6.0;
  CMinRmsFloor = 1.0e-9;

function ReadDecisionChunksFromReceipt(const ACatalogRoot: String;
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

function AnalyzeStemWaveStreamActivity(const AStream: TStream;
  const ARole: TSourceActivityRole; const ACellFrames: Integer;
  const AOrigin: TSourceActivityOrigin; const AWindowStartFrame: Int64;
  const AWindowEndFrame: Int64): TRoleActivityCounts;
var
  LReader: TWaveFrameReader;
  LStartF, LEndF, LRem, LTotalSamples, LCellAccumFrames: Int64;
  LStep, LChunkReq, LGotFrames, LCh, F, C: Integer;
  LSamples: TAudioSamples;
  LCellSumSq, LTotalSq, LRms, LDb, LPrevDb, LS: Double;

  procedure FlushCell;
  begin
    if LCellAccumFrames <= 0 then Exit;
    LRms := Sqrt(LCellSumSq / Max(1.0, ToFloat64(LCellAccumFrames * Int64(LCh))));
    LDb := 20.0 * Log10(Max(CMinRmsFloor, LRms));
    Inc(Result.TotalFrames, LCellAccumFrames);
    if LDb < CStemSilenceDb then
    begin
      Inc(Result.RestCells);
      Inc(Result.RestFrames, LCellAccumFrames);
    end
    else if (LPrevDb < CStemSilenceDb) or ((LDb - LPrevDb) >= CStemAttackJumpDb) then
    begin
      Inc(Result.AttackCells);
      Inc(Result.EmittedAttackCells);
      Inc(Result.ActiveFrames, LCellAccumFrames);
    end
    else
    begin
      Inc(Result.HoldCells);
      Inc(Result.EmittedHoldCells);
      Inc(Result.ActiveFrames, LCellAccumFrames);
      Inc(Result.HoldFrames, LCellAccumFrames);
    end;
    LPrevDb := LDb;
    LCellSumSq := 0.0;
    LCellAccumFrames := 0;
  end;

begin
  Result := EmptyRoleActivityCounts(ARole, AOrigin);
  if AStream = nil then
  begin
    Result.Origin := saoMissingUnrecorded;
    Exit;
  end;

  LReader := TWaveFrameReader.Create(AStream);
  try
    LCh := Max(1, LReader.Channels);
    LStartF := Max(Int64(0), AWindowStartFrame);
    if (AWindowEndFrame > LStartF) and (AWindowEndFrame <= LReader.FrameCount) then
      LEndF := AWindowEndFrame
    else
      LEndF := LReader.FrameCount;
    if LEndF <= LStartF then Exit;

    LStep := Max(64, ACellFrames);
    LReader.SeekFrame(LStartF);
    LRem := LEndF - LStartF;
    LPrevDb := -120.0;
    LCellSumSq := 0.0;
    LCellAccumFrames := 0;
    LTotalSq := 0.0;
    LTotalSamples := 0;

    while LRem > 0 do
    begin
      LChunkReq := Integer(Min(Int64(4096), LRem));
      LSamples := LReader.ReadFrames(LChunkReq);
      LGotFrames := Length(LSamples) div LCh;
      if LGotFrames <= 0 then Break;
      for F := 0 to LGotFrames - 1 do
      begin
        for C := 0 to LCh - 1 do
        begin
          LS := LSamples[F * LCh + C];
          LCellSumSq := LCellSumSq + LS * LS;
          LTotalSq := LTotalSq + LS * LS;
        end;
        Inc(LTotalSamples, LCh);
        Inc(LCellAccumFrames);
        if LCellAccumFrames >= LStep then
          FlushCell;
      end;
      Dec(LRem, LGotFrames);
    end;
    FlushCell;

    if LTotalSamples > 0 then
      Result.MeanRmsDb := 20.0 * Log10(Max(CMinRmsFloor, Sqrt(LTotalSq / ToFloat64(LTotalSamples))))
    else
      Result.MeanRmsDb := -120.0;

    FinalizeRoleActivityCounts(Result, 0.0, 0, ToFloat64(LStep) * 8.0);
  finally
    LReader.Free;
  end;
end;

function ReadRecordedProposalStage(const APlaylistLearning: TJSONObject): TSourceActivityStage;
var
  LAct, LRolesObj, LRoleObj: TJSONObject;
  R: TSourceActivityRole;
  LKey: String;
  LCells: Int64;
begin
  Result := EmptySourceActivityStage(saskProposal, saoMissingUnrecorded);
  if APlaylistLearning = nil then
  begin
    AddStageMissingField(Result, 'playlist_learning');
    Exit;
  end;

  if (APlaylistLearning.Find('source_activity') = nil) or
     not (APlaylistLearning.Find('source_activity') is TJSONObject) then
  begin
    AddStageMissingField(Result, 'playlist_learning.source_activity');
    Result.Details := 'runtime receipt predates playlist_learning.source_activity instrumentation';
    Exit;
  end;

  LAct := APlaylistLearning.Objects['source_activity'];
  Result.Origin := saoRecordedRuntime;
  Result.Available := True;
  LCells := LAct.Get('cells', Int64(0));
  Result.CellCount := LCells;
  Result.BarCount := Integer(LCells div 8);
  Result.Details := Format('recorded cells=%d unknown=%d silence=%d periodic=%d spectral=%d bass_with_chord=%d three_voices=%d drum_candidates=%d',
    [LCells, LAct.Get('unknown', Int64(0)), LAct.Get('silence', Int64(0)),
     LAct.Get('periodic', Int64(0)), LAct.Get('spectral', Int64(0)),
     LAct.Get('bass_with_chord', Int64(0)), LAct.Get('three_voices', Int64(0)),
     LAct.Get('drum_candidates', Int64(0))]);

  if (LAct.Find('roles') = nil) or not (LAct.Find('roles') is TJSONObject) then
  begin
    AddStageMissingField(Result, 'playlist_learning.source_activity.roles');
    for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      Result.Roles[R].Origin := saoMissingUnrecorded;
      Result.Roles[R].UnrecordedCells := LCells;
      FinalizeRoleActivityCounts(Result.Roles[R], 0.0, 0, 0.0);
    end;
    Exit;
  end;

  LRolesObj := LAct.Objects['roles'];
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LKey := SourceActivityRoleKey(R);
    if (LRolesObj.Find(LKey) <> nil) and (LRolesObj.Find(LKey) is TJSONObject) then
    begin
      LRoleObj := LRolesObj.Objects[LKey];
      Result.Roles[R].Origin := saoRecordedRuntime;
      Result.Roles[R].AttackCells := LRoleObj.Get('measured_attack', Int64(0));
      Result.Roles[R].HoldCells := LRoleObj.Get('measured_hold', Int64(0));
      Result.Roles[R].RestCells := LRoleObj.Get('measured_rest', Int64(0));
      Result.Roles[R].WeakUncertainCells := LRoleObj.Get('weak_uncertain', Int64(0));
      Result.Roles[R].UnknownMissingCells := LRoleObj.Get('unknown_missing', Int64(0));
      Result.Roles[R].UnrecordedCells := LRoleObj.Get('unrecorded', Int64(0));
      Result.Roles[R].EmittedAttackCells := LRoleObj.Get('emitted_attack', Result.Roles[R].AttackCells);
      Result.Roles[R].EmittedHoldCells := LRoleObj.Get('emitted_hold', Result.Roles[R].HoldCells);
      Result.Roles[R].PeriodicPitchCells := LRoleObj.Get('periodic_pitch_cells', Int64(0));
      Result.Roles[R].SpectralPitchCells := LRoleObj.Get('spectral_pitch_cells', Int64(0));
      Result.Roles[R].SilentMixCells := LRoleObj.Get('silent_mix_cells', Int64(0));
      FinalizeRoleActivityCounts(Result.Roles[R], 0.0, 0, 0.0);
    end
    else
    begin
      AddStageMissingField(Result, 'playlist_learning.source_activity.roles.' + LKey);
      Result.Roles[R].Origin := saoMissingUnrecorded;
      Result.Roles[R].UnrecordedCells := LCells;
      FinalizeRoleActivityCounts(Result.Roles[R], 0.0, 0, 0.0);
    end;
  end;
end;

function IsHex64Digest(const AValue: String): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := Length(AValue) = 64;
  if not Result then Exit;
  for I := 1 to 64 do
  begin
    C := AValue[I];
    if not (((C >= '0') and (C <= '9')) or
            ((C >= 'a') and (C <= 'f')) or
            ((C >= 'A') and (C <= 'F'))) then
      Exit(False);
  end;
end;

type
  TNullAudioByteSink = class(TAudioByteSink)
  public
    procedure WriteBytes(const ABytes: array of Byte); override;
  end;

procedure TNullAudioByteSink.WriteBytes(const ABytes: array of Byte);
begin
  { Intentionally discard bytes after THashedAudioByteSink hashes them. }
end;

function Sha256WaveSlice(const AReader: TWaveFrameReader;
  const AStartFrame, AEndFrame: Int64): String;
var
  LNull: TNullAudioByteSink;
  LHashed: THashedAudioByteSink;
begin
  Result := '';
  if (AReader = nil) or (AStartFrame < 0) or (AEndFrame <= AStartFrame) or
     (AEndFrame > AReader.FrameCount) then Exit;
  LNull := TNullAudioByteSink.Create;
  LHashed := THashedAudioByteSink.Create(LNull);
  try
    AReader.CopyRangeToWave(LHashed, AStartFrame, AEndFrame, nil);
    Result := LowerCase(LHashed.Finish);
  finally
    LHashed.Free;
    LNull.Free;
  end;
end;

function Sha256FilePath(const APath: String): String;
var
  LS: TFileStream;
begin
  Result := '';
  if (APath = '') or (not FileExists(APath)) then Exit;
  LS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := LowerCase(Sha256Stream(LS, LS.Size));
  finally
    LS.Free;
  end;
end;

function TitleMatchesWavBase(const ATitle, ABaseName: String): Boolean;
var
  LClean, LLeaf, LBaseNoExt, LLeafNoExt: String;
  LSlash: Integer;
begin
  Result := False;
  LClean := Trim(ATitle);
  if (LClean = '') or (ABaseName = '') then Exit;
  { Studio metadata titles can look like "collection / track.wav" }
  LLeaf := LClean;
  LSlash := LastDelimiter('/\', LLeaf);
  if LSlash > 0 then
    LLeaf := Trim(Copy(LLeaf, LSlash + 1, MaxInt));
  LLeaf := LowerCase(ExtractFileName(LLeaf));
  LBaseNoExt := LowerCase(ChangeFileExt(ABaseName, ''));
  LLeafNoExt := LowerCase(ChangeFileExt(LLeaf, ''));
  Result := (LLeaf = ABaseName) or ((LBaseNoExt <> '') and (LLeafNoExt = LBaseNoExt));
end;

function ReplayProposalFromProviderWindows(const APlaylistLearning: TJSONObject;
  const ASourceWavPath: String; const AIncludeTimeline: Boolean): TSourceActivityStage;
type
  TSliceHashCacheEntry = record
    Path: String;
    StartFrame: Int64;
    EndFrame: Int64;
    Digest: String;
  end;
var
  LWindows, LAudioSources: TJSONArray;
  LWin, LSrcObj, LPlItem, LAudioObj, LMetaObj, LClipRecObj, LRecipeObj: TJSONObject;
  LFile: TFileStream;
  LReader: TWaveFrameReader;
  LStages: array of TSourceActivityStage;
  LSliceCache: array of TSliceHashCacheEntry;
  W, LTempoUs, LSr, LBestCh, I, C, LSrcIdx, LClipSr, LClipCh: Integer;
  LOrigStart, LOrigEnd, LClipStart, LClipEnd, LReadStart, LReadEnd, LReportStart, LDerivedStart, LDerivedEnd, LLen: Int64;
  LParentFrames, LClipFrames, LRecipeStart, LRecipeEnd: Int64;
  LClip, LHarm, LPerc: TAudioClip;
  LMeasured: TMusicalObservations;
  LGrid: TProposedMusicalGrid;
  LBestScore, LWinWeight: Double;
  LBaseName, LWinPath, LWinSourceId, LWinTitle, LParentTitle, LWinSha, LClipSha, LActualPath: String;
  LCachedSrcSha, LActualSha, LSliceSha: String;
  LMatchedBase, LHasClipReceipt, LUseClipLocal, LSliceFound, LConflictingSha, LHasLocalRange, LHasOrigRange: Boolean;

  procedure MergeClipSha(const ACandidate: String);
  var
    LN: String;
  begin
    LN := LowerCase(Trim(ACandidate));
    if LN = '' then Exit;
    if LClipSha = '' then
      LClipSha := LN
    else if LClipSha <> LN then
      LConflictingSha := True;
  end;
begin
  Result := EmptySourceActivityStage(saskProposal, saoRecomputedFromSource);
  if (APlaylistLearning = nil) or (ASourceWavPath = '') or (not FileExists(ASourceWavPath)) then
  begin
    AddStageMissingField(Result, 'source_wav_replay');
    Exit;
  end;
  if (APlaylistLearning.Find('provider_windows') = nil) or
     not (APlaylistLearning.Find('provider_windows') is TJSONArray) then
  begin
    AddStageMissingField(Result, 'playlist_learning.provider_windows');
    Exit;
  end;

  LWindows := APlaylistLearning.Arrays['provider_windows'];
  if LWindows.Count <= 0 then
  begin
    AddStageMissingField(Result, 'playlist_learning.provider_windows.empty');
    Exit;
  end;

  LAudioSources := nil;
  if (APlaylistLearning.Find('audio_sources') <> nil) and
     (APlaylistLearning.Find('audio_sources') is TJSONArray) then
    LAudioSources := APlaylistLearning.Arrays['audio_sources'];
  LBaseName := LowerCase(ExtractFileName(ASourceWavPath));
  LCachedSrcSha := '';
  LSliceCache := nil;

  SetLength(LStages, LWindows.Count);
  for W := 0 to LWindows.Count - 1 do
  begin
    LStages[W] := EmptySourceActivityStage(saskProposal, saoRecomputedFromSource);
    if not (LWindows[W] is TJSONObject) then Continue;
    LWin := LWindows.Objects[W];
    LWinWeight := LWin.Get('weight', 0.0);
    LWinPath := Trim(LWin.Get('file_path', ''));
    LWinSourceId := Trim(LWin.Get('source_id', LWin.Get('source_sha256', '')));
    LWinTitle := Trim(LWin.Get('original_name', LWin.Get('title', '')));
    LParentTitle := '';
    LWinSha := LowerCase(Trim(LWin.Get('source_sha256', '')));
    LClipSha := '';
    LConflictingSha := False;
    MergeClipSha(LWinSha);
    LHasClipReceipt := False;
    LParentFrames := -1;
    LClipFrames := -1;
    LClipSr := -1;
    LClipCh := -1;
    LRecipeStart := -1;
    LRecipeEnd := -1;
    LSrcIdx := LWin.Get('source_index', -1);

    if (LAudioSources <> nil) and (LSrcIdx >= 0) and (LSrcIdx < LAudioSources.Count) and
       (LAudioSources[LSrcIdx] is TJSONObject) then
    begin
      LSrcObj := LAudioSources.Objects[LSrcIdx];
      if LWinSourceId = '' then
        LWinSourceId := Trim(LSrcObj.Get('source_sha256', LSrcObj.Get('id', '')));
      MergeClipSha(LSrcObj.Get('source_sha256', ''));
      if (LSrcObj.Find('audio') <> nil) and (LSrcObj.Find('audio') is TJSONObject) then
      begin
        LAudioObj := LSrcObj.Objects['audio'];
        MergeClipSha(LAudioObj.Get('sha256', ''));
        LClipFrames := LAudioObj.Get('frames', Int64(-1));
        LClipSr := LAudioObj.Get('sample_rate', -1);
        LClipCh := LAudioObj.Get('channels', -1);
      end;
      if (LSrcObj.Find('clip_receipt') <> nil) and (LSrcObj.Find('clip_receipt') is TJSONObject) then
      begin
        LClipRecObj := LSrcObj.Objects['clip_receipt'];
        if (LClipRecObj.Find('audio') <> nil) and (LClipRecObj.Find('audio') is TJSONObject) then
        begin
          LAudioObj := LClipRecObj.Objects['audio'];
          MergeClipSha(LAudioObj.Get('sha256', ''));
          if LClipFrames <= 0 then LClipFrames := LAudioObj.Get('frames', Int64(-1));
          if LClipSr <= 0 then LClipSr := LAudioObj.Get('sample_rate', -1);
          if LClipCh <= 0 then LClipCh := LAudioObj.Get('channels', -1);
        end;
        if (LClipRecObj.Find('parent_metadata') <> nil) and (LClipRecObj.Find('parent_metadata') is TJSONObject) then
        begin
          LMetaObj := LClipRecObj.Objects['parent_metadata'];
          if LParentTitle = '' then
            LParentTitle := Trim(LMetaObj.Get('title', LMetaObj.Get('original_name', '')));
        end;
        if (LClipRecObj.Find('recipe') <> nil) and (LClipRecObj.Find('recipe') is TJSONObject) then
        begin
          LRecipeObj := LClipRecObj.Objects['recipe'];
          LRecipeStart := LRecipeObj.Get('start_frame', Int64(-1));
          LRecipeEnd := LRecipeObj.Get('end_frame', Int64(-1));
          if LParentFrames <= 0 then
            LParentFrames := LRecipeObj.Get('parent_frame_count', Int64(-1));
          if LClipSr <= 0 then
            LClipSr := LRecipeObj.Get('sample_rate', -1);
          if (LRecipeStart >= 0) and (LRecipeEnd > LRecipeStart) then
            LHasClipReceipt := True;
        end;
      end;
      if LWinTitle = '' then
        LWinTitle := Trim(LSrcObj.Get('original_name', LSrcObj.Get('title', '')));
      if (LSrcObj.Find('source_metadata') <> nil) and (LSrcObj.Find('source_metadata') is TJSONObject) then
      begin
        LMetaObj := LSrcObj.Objects['source_metadata'];
        if LWinTitle = '' then
          LWinTitle := Trim(LMetaObj.Get('title', LMetaObj.Get('original_name', '')));
      end;
      if (LSrcObj.Find('parent_metadata') <> nil) and (LSrcObj.Find('parent_metadata') is TJSONObject) then
      begin
        LMetaObj := LSrcObj.Objects['parent_metadata'];
        if LParentTitle = '' then
          LParentTitle := Trim(LMetaObj.Get('title', LMetaObj.Get('original_name', '')));
      end;
      if (LSrcObj.Find('playlist_item') <> nil) and (LSrcObj.Find('playlist_item') is TJSONObject) then
      begin
        LPlItem := LSrcObj.Objects['playlist_item'];
        if LParentFrames <= 0 then
          LParentFrames := LPlItem.Get('parent_frame_count', LPlItem.Get('frame_count', Int64(-1)));
        if LParentTitle = '' then
          LParentTitle := Trim(LPlItem.Get('title', LPlItem.Get('original_name', '')));
        if LClipSr <= 0 then
          LClipSr := LPlItem.Get('sample_rate', -1);
        { Fallback to playlist_item.clips[0] only when clip_receipt.recipe is absent }
        if (not LHasClipReceipt) and (LPlItem.Find('clips') <> nil) and
           (LPlItem.Find('clips') is TJSONArray) and (LPlItem.Arrays['clips'].Count = 1) and
           (LPlItem.Arrays['clips'][0] is TJSONObject) then
        begin
          LRecipeStart := LPlItem.Arrays['clips'].Objects[0].Get('start_frame', Int64(-1));
          LRecipeEnd := LPlItem.Arrays['clips'].Objects[0].Get('end_frame', Int64(-1));
          if (LRecipeStart >= 0) and (LRecipeEnd > LRecipeStart) then
            LHasClipReceipt := True;
        end;
      end;
      if LWinPath = '' then
        LWinPath := Trim(LSrcObj.Get('file_path', ''));
      if LWinWeight <= 0.0 then
        LWinWeight := LSrcObj.Get('training_weight', LSrcObj.Get('influence', 1.0));
    end;
    if LWinWeight <= 0.0 then LWinWeight := 1.0;

    if LConflictingSha then
    begin
      AddStageMissingField(LStages[W], Format('provider_windows[%d].conflicting_source_hashes', [W]));
      Continue;
    end;

    LOrigStart := LWin.Get('original_start_frame', Int64(-1));
    LOrigEnd := LWin.Get('original_end_frame', Int64(-1));
    LClipStart := LWin.Get('start_frame', Int64(-1));
    LClipEnd := LWin.Get('end_frame', Int64(-1));

    { Resolve per-window source path strictly: never infer parenthood from offset differences! }
    LActualPath := '';
    if (LWinPath <> '') and FileExists(LWinPath) then
      LActualPath := LWinPath
    else
    begin
      LMatchedBase := False;
      if IsHex64Digest(LClipSha) then
      begin
        if LCachedSrcSha = '' then LCachedSrcSha := Sha256FilePath(ASourceWavPath);
        if LCachedSrcSha = LClipSha then
          LMatchedBase := True;
      end;
      if (not LMatchedBase) and TitleMatchesWavBase(LWinTitle, LBaseName) then
        LMatchedBase := True
      else if (not LMatchedBase) and TitleMatchesWavBase(LParentTitle, LBaseName) then
        LMatchedBase := True
      else if (not LMatchedBase) and TitleMatchesWavBase(LWinSourceId, LBaseName) then
        LMatchedBase := True
      else if (not LMatchedBase) and ((LAudioSources = nil) or (LAudioSources.Count <= 1)) then
      begin
        if (LWinSourceId = '') and (LWinTitle = '') and (LParentTitle = '') and (LWinPath = '') then
          LMatchedBase := True
        else if (LClipSha <> '') and (LWinTitle = '') and (LParentTitle = '') and (LWinPath = '') then
          LMatchedBase := True;
      end;
      if LMatchedBase then
        LActualPath := ASourceWavPath;
    end;

    if (LActualPath = '') or (not FileExists(LActualPath)) then
    begin
      if LWinSourceId = '' then LWinSourceId := LWinTitle;
      if LWinSourceId = '' then LWinSourceId := LParentTitle;
      if LWinSourceId = '' then LWinSourceId := 'unknown';
      AddStageMissingField(LStages[W], Format('provider_windows[%d].unresolved_source:%s', [W, LWinSourceId]));
      Continue;
    end;
    if LWinSourceId = '' then
      LWinSourceId := ExtractFileName(LActualPath);

    { Compute actual candidate file SHA-256 to verify exact clip OR verify clip slice inside parent }
    if SameText(LActualPath, ASourceWavPath) then
    begin
      if LCachedSrcSha = '' then LCachedSrcSha := Sha256FilePath(ASourceWavPath);
      LActualSha := LCachedSrcSha;
    end
    else
      LActualSha := Sha256FilePath(LActualPath);

    LFile := TFileStream.Create(LActualPath, fmOpenRead or fmShareDenyNone);
    try
      LReader := TWaveFrameReader.Create(LFile);
      try
        LSr := LReader.SampleRate;
        LUseClipLocal := False;
        if IsHex64Digest(LClipSha) and (LActualSha = LClipSha) then
        begin
          { Exact cached clip WAV match: read clip-local coordinates when present }
          LUseClipLocal := (LClipStart >= 0) and (LClipEnd > LClipStart) and (LClipEnd <= LReader.FrameCount);
        end
        else if IsHex64Digest(LClipSha) then
        begin
          { Candidate is not the cached clip file itself. Verify it cryptographically as the
            parent recording by hashing the exact clip_receipt.recipe slice [LRecipeStart..LRecipeEnd)
            through the identical CopyRangeToWave framing and requiring exact match with LClipSha!
            This verifies zero-offset clips (e.g. start_frame=0) AND offset clips alike, and
            rejects forged/wrong-content files even if clip-local and parent offsets differ. }
          if (not LHasClipReceipt) or
             (LRecipeStart < 0) or (LRecipeEnd <= LRecipeStart) or (LRecipeEnd > LReader.FrameCount) or
             ((LParentFrames > 0) and (LReader.FrameCount <> LParentFrames)) or
             ((LClipSr > 0) and (LReader.SampleRate <> LClipSr)) or
             ((LClipCh > 0) and (LReader.Channels <> LClipCh)) then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].source_wav_hash_mismatch', [W]));
            Continue;
          end;
          LSliceFound := False;
          LSliceSha := '';
          for I := 0 to High(LSliceCache) do
            if SameText(LSliceCache[I].Path, LActualPath) and
               (LSliceCache[I].StartFrame = LRecipeStart) and
               (LSliceCache[I].EndFrame = LRecipeEnd) then
            begin
              LSliceSha := LSliceCache[I].Digest;
              LSliceFound := True;
              Break;
            end;
          if not LSliceFound then
          begin
            LSliceSha := Sha256WaveSlice(LReader, LRecipeStart, LRecipeEnd);
            I := Length(LSliceCache);
            SetLength(LSliceCache, I + 1);
            LSliceCache[I].Path := LActualPath;
            LSliceCache[I].StartFrame := LRecipeStart;
            LSliceCache[I].EndFrame := LRecipeEnd;
            LSliceCache[I].Digest := LSliceSha;
          end;
          if LSliceSha <> LClipSha then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].source_wav_hash_mismatch', [W]));
            Continue;
          end;
        end;

        { Derive both parent endpoints strictly from the authenticated clip recipe plus
          clip-local range, require exact agreement with any supplied original coordinates,
          and reject out-of-bounds or contradictory coordinates so verified bytes can
          never authorize an unauthenticated passage! }
        LHasLocalRange := (LClipStart >= 0) or (LClipEnd >= 0);
        LHasOrigRange := (LOrigStart >= 0) or (LOrigEnd >= 0);
        LReadStart := -1;
        LReadEnd := -1;
        LReportStart := -1;

        if LHasClipReceipt then
        begin
          if (LClipFrames > 0) and ((LRecipeEnd - LRecipeStart) <> LClipFrames) then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
            Continue;
          end;
          if LHasLocalRange then
          begin
            if (LClipStart < 0) or (LClipEnd <= LClipStart) then
            begin
              AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
              Continue;
            end;
            LDerivedStart := LRecipeStart + LClipStart;
            LDerivedEnd := LRecipeStart + LClipEnd;
            if (LDerivedStart < LRecipeStart) or (LDerivedEnd > LRecipeEnd) then
            begin
              AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
              Continue;
            end;
            if LHasOrigRange and ((LOrigStart <> LDerivedStart) or (LOrigEnd <> LDerivedEnd)) then
            begin
              AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
              Continue;
            end;
            LReportStart := LDerivedStart;
            if LUseClipLocal then
            begin
              if LClipEnd > LReader.FrameCount then
              begin
                AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
                Continue;
              end;
              LReadStart := LClipStart;
              LReadEnd := LClipEnd;
            end
            else
            begin
              if LDerivedEnd > LReader.FrameCount then
              begin
                AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
                Continue;
              end;
              LReadStart := LDerivedStart;
              LReadEnd := LDerivedEnd;
            end;
          end
          else if LHasOrigRange then
          begin
            if (LOrigStart < LRecipeStart) or (LOrigEnd <= LOrigStart) or (LOrigEnd > LRecipeEnd) then
            begin
              AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
              Continue;
            end;
            LReportStart := LOrigStart;
            if LUseClipLocal then
            begin
              LReadStart := LOrigStart - LRecipeStart;
              LReadEnd := LOrigEnd - LRecipeStart;
              if LReadEnd > LReader.FrameCount then
              begin
                AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
                Continue;
              end;
            end
            else
            begin
              if LOrigEnd > LReader.FrameCount then
              begin
                AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
                Continue;
              end;
              LReadStart := LOrigStart;
              LReadEnd := LOrigEnd;
            end;
          end
          else
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
            Continue;
          end;
        end
        else if LUseClipLocal then
        begin
          if (LClipStart < 0) or (LClipEnd <= LClipStart) or (LClipEnd > LReader.FrameCount) then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
            Continue;
          end;
          if LHasOrigRange then
          begin
            if (LOrigStart < 0) or (LOrigEnd <= LOrigStart) or
               ((LOrigEnd - LOrigStart) <> (LClipEnd - LClipStart)) or
               ((LParentFrames > 0) and (LOrigEnd > LParentFrames)) or
               (((LParentFrames <= 0) or (LParentFrames = LReader.FrameCount)) and
                ((LOrigStart <> LClipStart) or (LOrigEnd <> LClipEnd))) then
            begin
              AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
              Continue;
            end;
            LReportStart := LOrigStart;
          end
          else
            LReportStart := LClipStart;
          LReadStart := LClipStart;
          LReadEnd := LClipEnd;
        end
        else if (LOrigStart >= 0) and (LOrigEnd > LOrigStart) and (LOrigEnd <= LReader.FrameCount) then
        begin
          if LHasLocalRange and ((LClipStart < 0) or (LClipEnd <= LClipStart) or
             ((LClipEnd - LClipStart) <> (LOrigEnd - LOrigStart))) then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
            Continue;
          end;
          LReadStart := LOrigStart;
          LReadEnd := LOrigEnd;
          LReportStart := LOrigStart;
        end
        else if (LClipStart >= 0) and (LClipEnd > LClipStart) and (LClipEnd <= LReader.FrameCount) then
        begin
          if LHasOrigRange then
          begin
            AddStageMissingField(LStages[W], Format('provider_windows[%d].source_range_mismatch', [W]));
            Continue;
          end;
          LReadStart := LClipStart;
          LReadEnd := LClipEnd;
          LReportStart := LClipStart;
        end
        else
        begin
          AddStageMissingField(LStages[W], Format('provider_windows[%d].frame_range_out_of_bounds', [W]));
          Continue;
        end;

        LLen := LReadEnd - LReadStart;
        LTempoUs := LWin.Get('tempo_microseconds', 600000);
        if LTempoUs < 150000 then LTempoUs := 600000;

        LClip := nil;
        LHarm := nil;
        LPerc := nil;
        try
          LClip := LReader.ReadClip(LReadStart, Integer(LLen));
          LMeasured := MeasureMusicalObservationsWithClips(LClip, LHarm, LPerc);
          LBestCh := 0;
          LBestScore := -1.0;
          for I := 0 to High(LMeasured.ChannelBeats) do
            if (Length(LMeasured.ChannelBeats[I].Grid.Candidates) > 0) and
               (LMeasured.ChannelBeats[I].Grid.Candidates[0].Score > LBestScore) then
            begin
              LBestScore := LMeasured.ChannelBeats[I].Grid.Candidates[0].Score;
              LBestCh := I;
            end;
          LGrid := ProposeMusicalGrid(LMeasured, LSr, LClip.FrameCount, LTempoUs, LBestCh);
          if LReportStart >= 0 then LGrid.SourceOffset := LReportStart
          else LGrid.SourceOffset := LReadStart;
          LGrid.SourceId := LWinSourceId;
          MeasureBackingPerformance(LClip, LGrid);
          LStages[W] := AnalyzeProposalGridActivity(LGrid, saoRecomputedFromSource, AIncludeTimeline, True);
          LStages[W].Weight := LWinWeight;
          if Length(LStages[W].Windows) > 0 then
            LStages[W].Windows[0].Weight := LWinWeight;
          for C := 0 to High(LStages[W].Timeline) do
            LStages[W].Timeline[C].Weight := LWinWeight;
        finally
          LPerc.Free;
          LHarm.Free;
          LClip.Free;
        end;
      finally
        LReader.Free;
      end;
    finally
      LFile.Free;
    end;
  end;
  Result := MergeProposalActivityStages(LStages, saoRecomputedFromSource);
end;

function AnalyzeWfcDomainsStage(const AResultObj: TJSONObject;
  const ACorpus: TLearnedProductionCorpus; const AMotifs: TLearnedMotifBank;
  const ASampleRate: Integer; const AWinStartFrame, AWinEndFrame: Int64): TSourceActivityStage;
var
  LProd, LPhrase, LRhythm, LBarObj, LPhrObj: TJSONObject;
  LBarsArr, LPhrArr: TJSONArray;
  I, S, K, LPatIdx, LSlot, LStartBar, LEndBar, LBarCount, LActiveBars: Integer;
  LBarStart, LBarEnd, LStepDur: Int64;
  LDrumPhrase, LVoicing, LBassMode, LDensity, LRoleName: String;
  LPat: TLearnedDrumPattern;
  LMotif: TLearnedMotifItem;
  LBit: Byte;
  LBassCode, LChordCode, LDrumVel: Integer;
  R: TSourceActivityRole;
  LUseWindow: Boolean;
  LVelSum: array[TSourceActivityRole] of Double;
  LVelCnt: array[TSourceActivityRole] of Int64;
  LTacetLeadBars, LActiveLeadBars, LArpBars, LDrTacetBars: Integer;
  LBarIncluded: array of Boolean;
begin
  Result := EmptySourceActivityStage(saskWfcDomains, saoRecordedRuntime);
  Result.SampleRate := ASampleRate;
  LUseWindow := (AWinStartFrame >= 0) and (AWinEndFrame > AWinStartFrame);

  if (AResultObj = nil) or (AResultObj.Find('production_graph') = nil) or
     not (AResultObj.Find('production_graph') is TJSONObject) then
  begin
    AddStageMissingField(Result, 'result.production_graph');
    Exit;
  end;
  LProd := AResultObj.Objects['production_graph'];
  if (LProd.Find('bars') = nil) or not (LProd.Find('bars') is TJSONArray) then
  begin
    AddStageMissingField(Result, 'production_graph.bars');
    Exit;
  end;

  LBarsArr := LProd.Arrays['bars'];
  LBarCount := LBarsArr.Count;
  if LBarCount <= 0 then
  begin
    AddStageMissingField(Result, 'production_graph.bars.empty');
    Exit;
  end;

  Result.Available := True;
  SetLength(LBarIncluded, LBarCount);
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
  begin
    LVelSum[R] := 0.0;
    LVelCnt[R] := 0;
  end;

  LActiveBars := 0;
  LArpBars := 0;
  LDrTacetBars := 0;

  for I := 0 to LBarCount - 1 do
  begin
    LBarIncluded[I] := False;
    if not (LBarsArr[I] is TJSONObject) then Continue;
    LBarObj := LBarsArr.Objects[I];
    LBarStart := LBarObj.Get('start_frame', Int64(0));
    LBarEnd := LBarObj.Get('end_frame', Int64(0));
    if LUseWindow and (LBarEnd > LBarStart) then
    begin
      if (LBarEnd <= AWinStartFrame) or (LBarStart >= AWinEndFrame) then
        Continue;
    end;
    LBarIncluded[I] := True;
    if LActiveBars = 0 then
      Result.StartFrame := LBarStart;
    if LBarEnd > Result.EndFrame then
      Result.EndFrame := LBarEnd;
    Inc(LActiveBars);

    LStepDur := Max(Int64(0), (LBarEnd - LBarStart) div 8);
    LDrumPhrase := LBarObj.Get('drum_phrase', '');
    LVoicing := LBarObj.Get('voicing_role', '');
    LBassMode := LBarObj.Get('bass', '');
    LPatIdx := LBarObj.Get('groove_pattern_index', -1);
    if (Pos('arp', LBarObj.Get('texture', '')) > 0) or (Pos('arp', LVoicing) > 0) then
      Inc(LArpBars);
    if (LDrumPhrase = 'drum_tacet') or (LBarObj.Get('drum_pct', 100) <= 0) then
      Inc(LDrTacetBars);

    if (LPatIdx >= 0) and (LPatIdx < Length(ACorpus.DrumPatterns)) then
    begin
      LPat := ACorpus.DrumPatterns[LPatIdx];
      for S := 0 to 7 do
      begin
        LBit := Byte(1 shl S);
        { Bass }
        if (LBassMode = 'tacet') or (LBassMode = 'off') then
        begin
          Inc(Result.Roles[sarBass].RestCells);
          Inc(Result.Roles[sarBass].TotalFrames, LStepDur);
          Inc(Result.Roles[sarBass].RestFrames, LStepDur);
        end
        else if (LPat.UnknownSteps and LBit) <> 0 then
          Inc(Result.Roles[sarBass].UnknownMissingCells)
        else if (LPat.SilentSteps and LBit) <> 0 then
        begin
          Inc(Result.Roles[sarBass].RestCells);
          Inc(Result.Roles[sarBass].TotalFrames, LStepDur);
          Inc(Result.Roles[sarBass].RestFrames, LStepDur);
        end
        else if not LPat.HasBassPocket then
          Inc(Result.Roles[sarBass].UnrecordedCells)
        else
        begin
          LBassCode := LPat.BassSteps[S];
          Inc(Result.Roles[sarBass].TotalFrames, LStepDur);
          if LBassCode = 0 then
          begin
            Inc(Result.Roles[sarBass].RestCells);
            Inc(Result.Roles[sarBass].RestFrames, LStepDur);
          end
          else if LBassCode <= 127 then
          begin
            Inc(Result.Roles[sarBass].EmittedAttackCells);
            Inc(Result.Roles[sarBass].ActiveFrames, LStepDur);
            if (LPat.BassOptionalMask and LBit) <> 0 then
              Inc(Result.Roles[sarBass].WeakUncertainCells)
            else
              Inc(Result.Roles[sarBass].AttackCells);
            LVelSum[sarBass] := LVelSum[sarBass] + ToFloat64(LBassCode);
            Inc(LVelCnt[sarBass]);
          end
          else
          begin
            Inc(Result.Roles[sarBass].EmittedHoldCells);
            Inc(Result.Roles[sarBass].ActiveFrames, LStepDur);
            Inc(Result.Roles[sarBass].HoldFrames, LStepDur);
            if (LPat.BassOptionalMask and LBit) <> 0 then
              Inc(Result.Roles[sarBass].WeakUncertainCells)
            else
              Inc(Result.Roles[sarBass].HoldCells);
            LVelSum[sarBass] := LVelSum[sarBass] + ToFloat64(LBassCode - 128);
            Inc(LVelCnt[sarBass]);
          end;
        end;

        { Harmony }
        if (LVoicing = 'voic_tacet') or (LVoicing = 'tacet') then
        begin
          Inc(Result.Roles[sarHarmony].RestCells);
          Inc(Result.Roles[sarHarmony].TotalFrames, LStepDur);
          Inc(Result.Roles[sarHarmony].RestFrames, LStepDur);
        end
        else if (LPat.SilentSteps and LBit) <> 0 then
        begin
          Inc(Result.Roles[sarHarmony].RestCells);
          Inc(Result.Roles[sarHarmony].TotalFrames, LStepDur);
          Inc(Result.Roles[sarHarmony].RestFrames, LStepDur);
        end
        else if (LPat.UnknownSteps and LBit) <> 0 then
          Inc(Result.Roles[sarHarmony].UnknownMissingCells)
        else if (LPat.ChordRestMask and LBit) <> 0 then
        begin
          Inc(Result.Roles[sarHarmony].RestCells);
          Inc(Result.Roles[sarHarmony].TotalFrames, LStepDur);
          Inc(Result.Roles[sarHarmony].RestFrames, LStepDur);
        end
        else
        begin
          LChordCode := LPat.ChordSteps[S];
          if LChordCode = 0 then
            Inc(Result.Roles[sarHarmony].UnknownMissingCells)
          else if LChordCode = 128 then
          begin
            Inc(Result.Roles[sarHarmony].HoldCells);
            Inc(Result.Roles[sarHarmony].EmittedHoldCells);
            Inc(Result.Roles[sarHarmony].TotalFrames, LStepDur);
            Inc(Result.Roles[sarHarmony].ActiveFrames, LStepDur);
            Inc(Result.Roles[sarHarmony].HoldFrames, LStepDur);
          end
          else
          begin
            Inc(Result.Roles[sarHarmony].AttackCells);
            Inc(Result.Roles[sarHarmony].EmittedAttackCells);
            Inc(Result.Roles[sarHarmony].TotalFrames, LStepDur);
            Inc(Result.Roles[sarHarmony].ActiveFrames, LStepDur);
            LVelSum[sarHarmony] := LVelSum[sarHarmony] + ToFloat64(LChordCode);
            Inc(LVelCnt[sarHarmony]);
          end;
        end;

        { Drums }
        for K := 0 to 2 do
        begin
          R := TSourceActivityRole(3 + K);
          if (LDrumPhrase = 'drum_tacet') or (LBarObj.Get('drum_pct', 100) <= 0) then
          begin
            Inc(Result.Roles[R].RestCells);
            Inc(Result.Roles[R].TotalFrames, LStepDur);
            Inc(Result.Roles[R].RestFrames, LStepDur);
          end
          else if LPat.KitUnknown then
            Inc(Result.Roles[R].UnknownMissingCells)
          else
          begin
            Inc(Result.Roles[R].TotalFrames, LStepDur);
            LDrumVel := LPat.Steps[K, S];
            if LDrumVel > 0 then
            begin
              Inc(Result.Roles[R].AttackCells);
              Inc(Result.Roles[R].EmittedAttackCells);
              Inc(Result.Roles[R].ActiveFrames, LStepDur);
              LVelSum[R] := LVelSum[R] + ToFloat64(LDrumVel);
              Inc(LVelCnt[R]);
            end
            else
            begin
              Inc(Result.Roles[R].RestCells);
              Inc(Result.Roles[R].RestFrames, LStepDur);
            end;
          end;
        end;
      end;
    end
    else
    begin
      { Bar has no mapped corpus groove_pattern_index; keep steps honestly unrecorded }
      for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
        if R <> sarLead then
          Inc(Result.Roles[R].UnrecordedCells, 8);
    end;
  end;

  { Lead domain from phrase_graph }
  LTacetLeadBars := 0;
  LActiveLeadBars := 0;
  if (AResultObj.Find('phrase_graph') <> nil) and (AResultObj.Find('phrase_graph') is TJSONObject) then
  begin
    LPhrase := AResultObj.Objects['phrase_graph'];
    if (LPhrase.Find('phrases') <> nil) and (LPhrase.Find('phrases') is TJSONArray) then
    begin
      LPhrArr := LPhrase.Arrays['phrases'];
      for I := 0 to LPhrArr.Count - 1 do
      begin
        if not (LPhrArr[I] is TJSONObject) then Continue;
        LPhrObj := LPhrArr.Objects[I];
        LStartBar := LPhrObj.Get('start_bar', 0);
        LEndBar := LPhrObj.Get('end_bar', LStartBar);
        LDensity := LPhrObj.Get('density', '');
        LRoleName := LPhrObj.Get('role', '');
        LSlot := LPhrObj.Get('motif_slot', -1);

        for K := LStartBar to LEndBar do
        begin
          if (K < 0) or (K >= LBarCount) or (not LBarIncluded[K]) then Continue;
          if LDensity = 'cd_tacet' then
          begin
            Inc(LTacetLeadBars);
            Inc(Result.Roles[sarLead].RestCells, 8);
          end
          else if ((LRoleName = 'phr_learned_motif') or (LRoleName = 'phr_learned_var')) and
                  AMotifs.Valid and (LSlot >= 0) and (LSlot < Length(AMotifs.Motifs)) then
          begin
            Inc(LActiveLeadBars);
            LMotif := AMotifs.Motifs[LSlot];
            for S := 0 to 7 do
            begin
              case LMotif.Action[((K - LStartBar) mod 2) * 8 + S] of
                lmsAttack:
                  begin
                    Inc(Result.Roles[sarLead].AttackCells);
                    Inc(Result.Roles[sarLead].EmittedAttackCells);
                  end;
                lmsHold:
                  begin
                    Inc(Result.Roles[sarLead].HoldCells);
                    Inc(Result.Roles[sarLead].EmittedHoldCells);
                  end;
              else
                Inc(Result.Roles[sarLead].RestCells);
              end;
            end;
          end
          else
          begin
            Inc(LActiveLeadBars);
            { Procedural non-motif phrase: cell-level note placement is resolved in voice graph }
            Inc(Result.Roles[sarLead].UnrecordedCells, 8);
          end;
        end;
      end;
    end
    else
      AddStageMissingField(Result, 'phrase_graph.phrases');
  end
  else
    AddStageMissingField(Result, 'result.phrase_graph');

  Result.BarCount := LActiveBars;
  Result.CellCount := Int64(LActiveBars) * 8;
  for R := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    FinalizeRoleActivityCounts(Result.Roles[R], LVelSum[R], LVelCnt[R], 0.0);

  Result.Roles[sarLead].Notes := Format('tacet_bars=%d active_bars=%d',
    [LTacetLeadBars, LActiveLeadBars]);
  Result.Details := Format('bars=%d arp_or_ripple_bars=%d drum_tacet_bars=%d lead_tacet_bars=%d tex=%s voicing=%s',
    [LActiveBars, LArpBars, LDrTacetBars, LTacetLeadBars,
     LProd.Get('texture_summary', ''), LProd.Get('voicing_summary', '')]);
  if (AResultObj.Find('rhythm_lattice') <> nil) and (AResultObj.Find('rhythm_lattice') is TJSONObject) then
  begin
    LRhythm := AResultObj.Objects['rhythm_lattice'];
    Result.Details := Result.Details + Format(' lattice_locks=%d limb_collisions=%d',
      [LRhythm.Get('bass_kick_locked_hits', 0), LRhythm.Get('limb_collisions', 0)]);
  end;
end;

function TraceStudioJobSourceActivity(const ACatalogRoot, AJobId: String;
  const ASourceWavPath: String; const AIncludeTimeline: Boolean;
  const ACueStartSec, ACueEndSec: Double): TSourceActivityReport;
var
  LJobDir, LResPath, LCompPath, LHash, LInstrSummary, LEvoSummary: String;
  LRes, LJobWrap, LComp, LEvo, LPlaylist, LStyle, LAcProf, LInstrSel, LSettings: TJSONObject;
  LLinkedLearnRes, LStyleSrcObj, LLinkedJobWrap: TJSONObject;
  LLinkedLearnId, LLinkedResPath, LLinkedNote, LWantCorpusRev, LLinkedCorpusRev: String;
  LLinkedMatch: Boolean;
  LCorpus: TLearnedProductionCorpus;
  LMotifs: TLearnedMotifBank;
  LProfile: TAcousticProfile;
  LStages: array of TSourceActivityStage;
  LStageCount, P, LSr, LCellFrames, LSharedBarCount, LBarIdx: Integer;
  LBpm, LSharedBarFrames: Double;
  LCueStartFrame, LCueEndFrame, LBarS, LBarE: Int64;
  LBarStarts: TSourceActivityInt64Array;
  LProdBarsArr: TJSONArray;
  LBarObj: TJSONObject;
  LLogicalChunks, LPerformedChunks: TMusicDecisionChunks;
  LStemStage, LProposalRecStage, LProposalRepStage, LCorpusStage, LWfcStage,
    LEvoBaseStage, LLogicalStage, LPerfStage: TSourceActivityStage;
  LStream: TStream;
  R: TSourceActivityRole;
  LAnyStem: Boolean;
  LInstrs: TJSONArray;

  procedure AppendStage(const AStage: TSourceActivityStage);
  begin
    SetLength(LStages, LStageCount + 1);
    LStages[LStageCount] := AStage;
    Inc(LStageCount);
  end;

  function DecodeRecordedActivityStageObj(const AObj: TJSONObject;
    const AKind: TSourceActivityStageKind; const ADefaultDetails: String): TSourceActivityStage;
  begin
    Result := DecodeSourceActivityStageJSON(AObj);
    Result.Kind := AKind;
    if Result.Origin = saoMissingUnrecorded then
      Result.Origin := saoRecordedRuntime;
    if Result.SampleRate <= 0 then Result.SampleRate := LSr;
    if (Result.Details = '') and (ADefaultDetails <> '') then
      Result.Details := ADefaultDetails;
  end;

begin
  LJobDir := StudioJobDirectory(ACatalogRoot, AJobId);
  LResPath := LJobDir + PathDelim + 'result.json';
  if FileExists(LResPath) then
    LRes := ReadStudioJSON(LResPath)
  else
  begin
    LJobWrap := ReadStudioJob(ACatalogRoot, AJobId);
    try
      if (LJobWrap.Find('results') = nil) or (not (LJobWrap.Find('results') is TJSONObject)) then
        raise EAudio.Create('Studio job results not found for ' + AJobId);
      LRes := TJSONObject(LJobWrap.Objects['results'].Clone);
    finally
      LJobWrap.Free;
    end;
  end;
  try
    LSr := 48000;
    if (LRes.Find('outputs') <> nil) and (LRes.Find('outputs') is TJSONArray) and
       (LRes.Arrays['outputs'].Count > 0) and (LRes.Arrays['outputs'][0] is TJSONObject) then
      LSr := Max(8000, LRes.Arrays['outputs'].Objects[0].Get('sample_rate', 48000));

    LBpm := 100.0;
    if (LRes.Find('settings') <> nil) and (LRes.Find('settings') is TJSONObject) then
    begin
      LSettings := LRes.Objects['settings'];
      LBpm := Max(30.0, LSettings.Get('tempo_bpm', 100.0));
    end;
    LCellFrames := Max(256, Round((ToFloat64(LSr) * 30.0) / LBpm));

    if (ACueStartSec >= 0.0) and (ACueEndSec > ACueStartSec) then
    begin
      LCueStartFrame := Round(ACueStartSec * ToFloat64(LSr));
      LCueEndFrame := Round(ACueEndSec * ToFloat64(LSr));
    end
    else
    begin
      LCueStartFrame := -1;
      LCueEndFrame := -1;
    end;

    LPlaylist := nil;
    LLinkedLearnRes := nil;
    LLinkedNote := '';
    if (LRes.Find('playlist_learning') <> nil) and (LRes.Find('playlist_learning') is TJSONObject) then
      LPlaylist := LRes.Objects['playlist_learning']
    else if (LRes.Find('style_source') <> nil) and (LRes.Find('style_source') is TJSONObject) then
    begin
      LStyleSrcObj := LRes.Objects['style_source'];
      LLinkedLearnId := Trim(LStyleSrcObj.Get('source_job_id', ''));
      if LLinkedLearnId <> '' then
      begin
        LLinkedResPath := StudioJobDirectory(ACatalogRoot, LLinkedLearnId) + PathDelim + 'result.json';
        try
          if FileExists(LLinkedResPath) then
            LLinkedLearnRes := ReadStudioJSON(LLinkedResPath)
          else
          begin
            LLinkedJobWrap := ReadStudioJob(ACatalogRoot, LLinkedLearnId);
            try
              if (LLinkedJobWrap.Find('results') <> nil) and (LLinkedJobWrap.Find('results') is TJSONObject) then
                LLinkedLearnRes := TJSONObject(LLinkedJobWrap.Objects['results'].Clone);
            finally
              LLinkedJobWrap.Free;
            end;
          end;
        except
          FreeAndNil(LLinkedLearnRes);
        end;
        if (LLinkedLearnRes <> nil) and (LLinkedLearnRes.Find('playlist_learning') is TJSONObject) then
        begin
          LLinkedMatch := True;
          LWantCorpusRev := Trim(LStyleSrcObj.Get('corpus_revision', ''));
          LLinkedCorpusRev := '';
          if (LLinkedLearnRes.Find('style_candidate') is TJSONObject) then
            LLinkedCorpusRev := Trim(LLinkedLearnRes.Objects['style_candidate'].Get('corpus_revision', ''));
          if (LWantCorpusRev <> '') and (LLinkedCorpusRev <> '') and (LWantCorpusRev <> LLinkedCorpusRev) then
            LLinkedMatch := False;
          if LLinkedMatch then
          begin
            LPlaylist := LLinkedLearnRes.Objects['playlist_learning'];
            LLinkedNote := 'linked_learn_job_id=' + LLinkedLearnId;
          end
          else
            LLinkedNote := 'linked_learn_receipt_mismatch:' + LLinkedLearnId;
        end
        else
          LLinkedNote := 'linked_learn_receipt_missing:' + LLinkedLearnId;
      end;
    end;

    LCorpus := DefaultLearnedProductionCorpus;
    LMotifs := DefaultLearnedMotifBank;
    LProfile := Default(TAcousticProfile);
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style') is TJSONObject) then
    begin
      LStyle := LRes.Objects['learned_style'];
      if (LStyle.Find('production_corpus') <> nil) then
        LCorpus := DecodeLearnedProductionCorpus(LStyle.Find('production_corpus'));
      if (LStyle.Find('motif_bank') <> nil) then
        LMotifs := DecodeLearnedMotifBank(LStyle.Find('motif_bank'));
    end;
    if (LRes.Find('acoustic_profile') <> nil) and (LRes.Find('acoustic_profile') is TJSONObject) then
    begin
      LAcProf := LRes.Objects['acoustic_profile'];
      LProfile := DecodeStudioAcousticProfile(LAcProf);
    end;

    LInstrSummary := '';
    if (LRes.Find('instrument_selection') <> nil) and (LRes.Find('instrument_selection') is TJSONObject) then
    begin
      LInstrSel := LRes.Objects['instrument_selection'];
      if (LInstrSel.Find('instruments') <> nil) and (LInstrSel.Find('instruments') is TJSONArray) then
      begin
        LInstrs := LInstrSel.Arrays['instruments'];
        for P := 0 to LInstrs.Count - 1 do
        begin
          if P > 0 then LInstrSummary := LInstrSummary + ',';
          LInstrSummary := LInstrSummary + LInstrs[P].AsString;
        end;
      end;
    end;

    LStages := nil;
    LStageCount := 0;

    { Stage 1a: Runtime recorded proposal activity (honest: never fabricated) }
    LProposalRecStage := ReadRecordedProposalStage(LPlaylist);
    if LLinkedNote <> '' then
    begin
      if Pos('linked_learn_job_id=', LLinkedNote) = 1 then
      begin
        if LProposalRecStage.Details <> '' then
          LProposalRecStage.Details := LProposalRecStage.Details + ' | ' + LLinkedNote
        else
          LProposalRecStage.Details := LLinkedNote;
      end
      else
        AddStageMissingField(LProposalRecStage, LLinkedNote);
    end;
    AppendStage(LProposalRecStage);

    { Stage 1b: Optional read-only source-WAV window replay (explicitly tagged recomputed_from_source) }
    if ASourceWavPath <> '' then
    begin
      LProposalRepStage := ReplayProposalFromProviderWindows(LPlaylist, ASourceWavPath, AIncludeTimeline);
      if (LLinkedNote <> '') and (Pos('linked_learn_job_id=', LLinkedNote) = 1) then
      begin
        if LProposalRepStage.Details <> '' then
          LProposalRepStage.Details := LProposalRepStage.Details + ' | ' + LLinkedNote
        else
          LProposalRepStage.Details := LLinkedNote;
      end;
      AppendStage(LProposalRepStage);
    end;

    { Stage 2: Pooled production corpus & motif bank }
    LCorpusStage := AnalyzeProductionCorpusActivity(LCorpus, LMotifs, saoRecordedRuntime,
      LProfile.Valid, LProfile.DrumPresence01);
    if LProfile.Valid then
      LCorpusStage.Details := LCorpusStage.Details + Format(
        ' | profile(soft=%.2f pluck=%.2f bright=%.2f drive=%.2f h16=%.2f drums=%.2f) instr=[%s]',
        [LProfile.AttackSoftness01, LProfile.Pluckiness01, LProfile.Brightness01,
         LProfile.SubBeatDrive01, LProfile.HatSubdiv16th01, LProfile.DrumPresence01,
         LInstrSummary]);
    AppendStage(LCorpusStage);

    { Stage 3: WFC bar & phrase domains }
    LWfcStage := AnalyzeWfcDomainsStage(LRes, LCorpus, LMotifs, LSr, LCueStartFrame, LCueEndFrame);
    AppendStage(LWfcStage);

    { Stage 3b: Optional pre-evolution primary WFC snapshot (when evolution ran) }
    LEvoSummary := '';
    LCompPath := LJobDir + PathDelim + 'instrumental-stream-completed.json';
    LComp := nil;
    if FileExists(LCompPath) then
    try
      LComp := ReadStudioJSON(LCompPath);
    except
      LComp := nil;
    end;
    try
      if (LComp <> nil) and (LComp.Find('evolution') <> nil) and
         (LComp.Find('evolution') is TJSONObject) and
         LComp.Objects['evolution'].Get('enabled', False) then
      begin
        LEvo := LComp.Objects['evolution'];
        LEvoSummary := Format('evo(steps=%d mut=%d/%d g2=%d g3=%d g4=%d fb=%d c2=%d c3=%d c4=%d)',
          [LEvo.Get('steps_completed', 0),
           LEvo.Get('total_cells_mutated', 0),
           LEvo.Get('total_cells', 0),
           LEvo.Get('graph2_bars_mutated', 0),
           LEvo.Get('graph3_phrases_mutated', 0),
           LEvo.Get('graph4_bars_mutated', 0),
           LEvo.Get('total_graph1_fallbacks', 0),
           LEvo.Get('total_graph2_contradictions', 0),
           LEvo.Get('total_graph3_contradictions', 0),
           LEvo.Get('total_graph4_contradictions', 0)]);
        if (LEvo.Find('baseline_activity') <> nil) and (LEvo.Find('baseline_activity') is TJSONObject) and
           (LCueStartFrame < 0) then
        begin
          LEvoBaseStage := DecodeRecordedActivityStageObj(LEvo.Objects['baseline_activity'],
            saskLogicalJournal, 'pre_evolution_primary_wfc');
          if LEvoBaseStage.Available then
            AppendStage(LEvoBaseStage);
        end;
        if (LEvo.Find('rounds') <> nil) and (LEvo.Find('rounds') is TJSONArray) and
           (LCueStartFrame < 0) then
        begin
          for P := 0 to LEvo.Arrays['rounds'].Count - 1 do
            if LEvo.Arrays['rounds'][P] is TJSONObject then
            begin
              if (LEvo.Arrays['rounds'].Objects[P].Find('after_activity') <> nil) and
                 (LEvo.Arrays['rounds'].Objects[P].Find('after_activity') is TJSONObject) then
              begin
                LEvoBaseStage := DecodeRecordedActivityStageObj(
                  LEvo.Arrays['rounds'].Objects[P].Objects['after_activity'],
                  saskLogicalJournal, Format('after_evolution_round_%d', [P + 1]));
                if (LEvo.Arrays['rounds'].Objects[P].Find('first_change') <> nil) and
                   (LEvo.Arrays['rounds'].Objects[P].Find('first_change') is TJSONObject) and
                   LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('detected', False) then
                begin
                  LEvoBaseStage.Details := LEvoBaseStage.Details + Format(' | first_change(%s cell=%d frame=%d %s->%s)',
                    [LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('role', ''),
                     LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('cell', -1),
                     LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('frame', Int64(0)),
                     LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('before_state', ''),
                     LEvo.Arrays['rounds'].Objects[P].Objects['first_change'].Get('after_state', '')]);
                end;
                if LEvoBaseStage.Available then
                  AppendStage(LEvoBaseStage);
              end;
            end;
        end;
      end;

      { Build shared frame-range bar clock from production_graph.bars (filtered to
        the optional cue window) so logical_journal, performed_journal, and stems
        all report counts on the exact same bar grid. }
      LSharedBarCount := 0;
      LSharedBarFrames := 0.0;
      LBarStarts := nil;
      if (LRes.Find('production_graph') <> nil) and (LRes.Find('production_graph') is TJSONObject) and
         (LRes.Objects['production_graph'].Find('bars') <> nil) and
         (LRes.Objects['production_graph'].Find('bars') is TJSONArray) then
      begin
        LProdBarsArr := LRes.Objects['production_graph'].Arrays['bars'];
        for LBarIdx := 0 to LProdBarsArr.Count - 1 do
        begin
          if not (LProdBarsArr[LBarIdx] is TJSONObject) then Continue;
          LBarObj := LProdBarsArr.Objects[LBarIdx];
          LBarS := LBarObj.Get('start_frame', Int64(-1));
          LBarE := LBarObj.Get('end_frame', Int64(-1));
          if (LBarS < 0) or (LBarE <= LBarS) then Continue;
          if (LCueStartFrame >= 0) and (LCueEndFrame > LCueStartFrame) then
            if (LBarE <= LCueStartFrame) or (LBarS >= LCueEndFrame) then Continue;
          if Length(LBarStarts) = 0 then
          begin
            SetLength(LBarStarts, 2);
            LBarStarts[0] := LBarS;
            LBarStarts[1] := LBarE;
          end
          else
          begin
            SetLength(LBarStarts, Length(LBarStarts) + 1);
            LBarStarts[High(LBarStarts)] := LBarE;
          end;
          Inc(LSharedBarCount);
          LSharedBarFrames := LSharedBarFrames + ToFloat64(LBarE - LBarS);
        end;
        if LSharedBarCount > 0 then
          LSharedBarFrames := LSharedBarFrames / ToFloat64(LSharedBarCount);
      end;

      { Stage 4: Logical WFC decision journal }
      LLogicalStage := EmptySourceActivityStage(saskLogicalJournal, saoMissingUnrecorded);
      if (LRes.Find('decisions') <> nil) and (LRes.Find('decisions') is TJSONObject) then
      begin
        try
          LLogicalChunks := ReadDecisionChunksFromReceipt(ACatalogRoot, LRes.Objects['decisions']);
          LLogicalStage := AnalyzeDecisionChunksActivity(LLogicalChunks, saskLogicalJournal,
            LSr, saoRecordedRuntime, AIncludeTimeline, LCueStartFrame, LCueEndFrame,
            LSharedBarCount, LSharedBarFrames, LBarStarts);
          if (Length(LLogicalChunks) > 0) and (Length(LLogicalChunks[0].Cells) > 0) and
             (LLogicalChunks[0].Cells[0].FrameCount >= 256) then
            LCellFrames := Integer(LLogicalChunks[0].Cells[0].FrameCount);
          if (LSharedBarCount <= 0) and LLogicalStage.Available and (LLogicalStage.BarCount > 0) then
          begin
            LSharedBarCount := LLogicalStage.BarCount;
            if LLogicalStage.EndFrame > LLogicalStage.StartFrame then
              LSharedBarFrames := ToFloat64(LLogicalStage.EndFrame - LLogicalStage.StartFrame) /
                ToFloat64(LSharedBarCount);
          end;
        except
          on E: Exception do
          begin
            AddStageMissingField(LLogicalStage, 'decisions.journal_unreadable');
            LLogicalStage.Details := E.Message;
          end;
        end;
      end
      else
        AddStageMissingField(LLogicalStage, 'result.decisions');
      if LEvoSummary <> '' then
      begin
        if LLogicalStage.Details <> '' then
          LLogicalStage.Details := LLogicalStage.Details + ' | ' + LEvoSummary
        else
          LLogicalStage.Details := LEvoSummary;
        if (LComp.Objects['evolution'].Find('baseline_activity') = nil) then
          AddStageMissingField(LLogicalStage, 'evolution.baseline_activity');
      end;
      AppendStage(LLogicalStage);
    finally
      LComp.Free;
    end;

    { Stage 5: Performed decision journal (strictly aligned onto the shared bar clock) }
    LPerfStage := EmptySourceActivityStage(saskPerformedJournal, saoMissingUnrecorded);
    if (LRes.Find('performed_decisions') <> nil) and (LRes.Find('performed_decisions') is TJSONObject) then
    begin
      try
        LPerformedChunks := ReadDecisionChunksFromReceipt(ACatalogRoot, LRes.Objects['performed_decisions']);
        LPerfStage := AnalyzeDecisionChunksActivity(LPerformedChunks, saskPerformedJournal,
          LSr, saoRecordedRuntime, AIncludeTimeline, LCueStartFrame, LCueEndFrame,
          LSharedBarCount, LSharedBarFrames, LBarStarts);
      except
        on E: Exception do
        begin
          AddStageMissingField(LPerfStage, 'performed_decisions.journal_unreadable');
          LPerfStage.Details := E.Message;
        end;
      end;
    end
    else
      AddStageMissingField(LPerfStage, 'result.performed_decisions');
    AppendStage(LPerfStage);

    { Stage 6: Rendered stems (parts 0..5) + mixer mute/level provenance }
    LStemStage := EmptySourceActivityStage(saskRenderedStems, saoRecordedRuntime);
    LStemStage.SampleRate := LSr;
    LAnyStem := False;
    for P := 0 to SourceActivityRoleCount - 1 do
    begin
      R := TSourceActivityRole(P);
      try
        LStream := OpenStudioInstrumentalAudio(ACatalogRoot, AJobId, P, LHash);
        try
          LStemStage.Roles[R] := AnalyzeStemWaveStreamActivity(LStream, R, LCellFrames,
            saoRecordedRuntime, Max(Int64(0), LCueStartFrame), LCueEndFrame);
          if not LAnyStem then
          begin
            LStemStage.StartFrame := Max(Int64(0), LCueStartFrame);
            LStemStage.EndFrame := LStemStage.StartFrame + LStemStage.Roles[R].TotalFrames;
            LStemStage.CellCount := LStemStage.Roles[R].TotalCells;
            if LSharedBarCount > 0 then
              LStemStage.BarCount := LSharedBarCount
            else
              LStemStage.BarCount := Integer(LStemStage.CellCount div 8);
            LAnyStem := True;
          end;
        finally
          LStream.Free;
        end;
      except
        on E: Exception do
        begin
          AddStageMissingField(LStemStage, 'stems.' + SourceActivityRoleKey(R));
          LStemStage.Roles[R].Origin := saoMissingUnrecorded;
          LStemStage.Roles[R].Notes := E.Message;
        end;
      end;
      { Record mixer levels & part enable flags directly from settings/isolation }
      if (LRes.Find('settings') is TJSONObject) and
         (LRes.Objects['settings'].Find('levels') is TJSONArray) and
         (P < LRes.Objects['settings'].Arrays['levels'].Count) then
      begin
        LStemStage.Roles[R].MixerLevelPct :=
          LRes.Objects['settings'].Arrays['levels'].Integers[P];
        if LStemStage.Roles[R].MixerLevelPct <= 0 then
          LStemStage.Roles[R].MixerMuted := True;
      end;
      if (LRes.Find('settings') is TJSONObject) and
         (LRes.Objects['settings'].Find('multi_graph') is TJSONObject) and
         (LRes.Objects['settings'].Objects['multi_graph'].Find('enabled_parts') is TJSONArray) and
         (P < LRes.Objects['settings'].Objects['multi_graph'].Arrays['enabled_parts'].Count) and
         (not LRes.Objects['settings'].Objects['multi_graph'].Arrays['enabled_parts'].Booleans[P]) then
        LStemStage.Roles[R].MixerMuted := True;
      if (LRes.Find('isolation') is TJSONObject) and
         (LRes.Objects['isolation'].Find('enabled_parts') is TJSONArray) and
         (P < LRes.Objects['isolation'].Arrays['enabled_parts'].Count) and
         (not LRes.Objects['isolation'].Arrays['enabled_parts'].Booleans[P]) then
        LStemStage.Roles[R].MixerMuted := True;
    end;
    LStemStage.Available := LAnyStem;
    if not LAnyStem then
      LStemStage.Origin := saoMissingUnrecorded;
    LStemStage.Details := Format('cell_frames=%d cue=%.2f..%.2fs',
      [LCellFrames, ACueStartSec, ACueEndSec]);
    AppendStage(LStemStage);

    if (ACueStartSec >= 0.0) and (ACueEndSec > ACueStartSec) then
      Result := BuildSourceActivityReport(
        Format('%s [cue %.2fs..%.2fs]', [AJobId, ACueStartSec, ACueEndSec]), LStages)
    else
      Result := BuildSourceActivityReport(AJobId, LStages);
  finally
    LLinkedLearnRes.Free;
    LRes.Free;
  end;
end;

function AnalyzeSourceWavWindowActivity(const AWavPath: String;
  const AStartFrame, AEndFrame: Int64; const AForcedBpm: Double;
  const AIncludeTimeline: Boolean): TSourceActivityReport;
var
  LFile: TFileStream;
  LReader: TWaveFrameReader;
  LSr, LWinCount, W, I, LBestCh, LTempoUs, LExpectedBars: Integer;
  LStartF, LEndF, LTotalF, LWinLimit, LWinStart, LWinLen: Int64;
  LWinClips, LHarmClips, LPercClips: array of TAudioClip;
  LWinMeasured: array of TMusicalObservations;
  LWinProfiles: array of TAcousticProfile;
  LWinGrids: array of TProposedMusicalGrid;
  LWinProds: array of TLearnedProductionCorpus;
  LWinMotifs: array of TLearnedMotifBank;
  LWinWeights: array of Double;
  LPropStages: array of TSourceActivityStage;
  LBarTempos: TBarTempoObservations;
  LBarFx: TBarFxObservations;
  LCandBpms, LCandScores: array of Double;
  LBestScore, LWConf, LConsensusBpm: Double;
  LBlendedCorpus: TLearnedProductionCorpus;
  LBlendedMotifs: TLearnedMotifBank;
  LBlendedProfile: TAcousticProfile;
  LInst0, LInst1, LInst2, LInstReason: String;
  LLev0, LLev1, LLev2, LLev3, LLev4, LLev5: Integer;
  LMergedProp, LCorpusStage: TSourceActivityStage;
  LStages: array[0..1] of TSourceActivityStage;
begin
  if not FileExists(AWavPath) then
    raise EAudio.Create('Source WAV not found: ' + AWavPath);

  LFile := TFileStream.Create(AWavPath, fmOpenRead or fmShareDenyNone);
  try
    LReader := TWaveFrameReader.Create(LFile);
    try
      LSr := LReader.SampleRate;
      LStartF := Max(Int64(0), AStartFrame);
      if (AEndFrame > LStartF) and (AEndFrame <= LReader.FrameCount) then
        LEndF := AEndFrame
      else
        LEndF := LReader.FrameCount;
      LTotalF := LEndF - LStartF;
      if LTotalF < Int64(LSr) then
        raise EAudio.Create('Source WAV window must be at least 1 second long');

      LWinLimit := Min(Int64(MaximumMusicalObservationFrames), Int64(LSr) * MusicalObservationSeconds);
      LWinCount := Integer((LTotalF + LWinLimit - 1) div LWinLimit);
      SetLength(LWinClips, LWinCount);
      SetLength(LHarmClips, LWinCount);
      SetLength(LPercClips, LWinCount);
      SetLength(LWinMeasured, LWinCount);
      SetLength(LWinProfiles, LWinCount);
      SetLength(LWinGrids, LWinCount);
      SetLength(LWinProds, LWinCount);
      SetLength(LWinMotifs, LWinCount);
      SetLength(LWinWeights, LWinCount);
      SetLength(LPropStages, LWinCount);
      try
        for W := 0 to LWinCount - 1 do
        begin
          LWinStart := LStartF + Int64(W) * LWinLimit;
          LWinLen := Min(LWinLimit, LEndF - LWinStart);
          LWinClips[W] := LReader.ReadClip(LWinStart, Integer(LWinLen));
          LWinMeasured[W] := MeasureMusicalObservationsWithClips(
            LWinClips[W], LHarmClips[W], LPercClips[W]);

          LBestCh := 0;
          LBestScore := -1.0;
          for I := 0 to High(LWinMeasured[W].ChannelBeats) do
            if (Length(LWinMeasured[W].ChannelBeats[I].Grid.Candidates) > 0) and
               (LWinMeasured[W].ChannelBeats[I].Grid.Candidates[0].Score > LBestScore) then
            begin
              LBestScore := LWinMeasured[W].ChannelBeats[I].Grid.Candidates[0].Score;
              LBestCh := I;
            end;

          LCandBpms := nil;
          LCandScores := nil;
          if (LBestScore >= 0.0) and (LBestCh <= High(LWinMeasured[W].ChannelBeats)) and
             (Length(LWinMeasured[W].ChannelBeats[LBestCh].Grid.Candidates) > 0) then
          begin
            SetLength(LCandBpms, Length(LWinMeasured[W].ChannelBeats[LBestCh].Grid.Candidates));
            SetLength(LCandScores, Length(LCandBpms));
            for I := 0 to High(LCandBpms) do
            begin
              LCandBpms[I] := LWinMeasured[W].ChannelBeats[LBestCh].Grid.Candidates[I].Bpm;
              LCandScores[I] := LWinMeasured[W].ChannelBeats[LBestCh].Grid.Candidates[I].Score;
            end;
          end;

          LWConf := 0.0;
          LConsensusBpm := EstimateWindowTempoConsensusBpm(
            LWinClips[W], LCandBpms, LCandScores, LWConf);
          if AForcedBpm > 0.0 then
          begin
            LTempoUs := Round(60000000.0 / AForcedBpm);
            LWinProfiles[W] := MeasureAcousticProfileSeparated(
              LWinClips[W], LHarmClips[W], LPercClips[W], LTempoUs);
          end
          else
          begin
            LTempoUs := Round(60000000.0 / Max(40.0, Min(240.0, LConsensusBpm)));
            LWinProfiles[W] := MeasureAcousticProfileSeparated(
              LWinClips[W], LHarmClips[W], LPercClips[W], LTempoUs);
            ResolveHarmonicTempoFold(LWinClips[W], LHarmClips[W], LPercClips[W],
              LTempoUs, LWinProfiles[W]);
          end;

          LWinGrids[W] := ProposeMusicalGrid(LWinMeasured[W], LSr,
            LWinClips[W].FrameCount, LTempoUs, LBestCh);
          LWinGrids[W].SourceOffset := LWinStart;
          LWinGrids[W].SourceId := ExtractFileName(AWavPath);
          MeasureBackingPerformance(LWinClips[W], LWinGrids[W]);

          LExpectedBars := Length(LWinGrids[W].Frames) div 8;
          LBarTempos := nil;
          LBarFx := nil;
          if LExpectedBars > 0 then
          begin
            LBarTempos := MeasureBarTempoObservations(LWinClips[W], LTempoUs, LExpectedBars);
            LBarFx := MeasureBarFxObservations(LWinClips[W], LTempoUs, LExpectedBars,
              LWinProfiles[W].EchoDelayBeatRatio);
          end;
          LWinProds[W] := LearnProductionCorpusFromGrid(LWinGrids[W], LWinProfiles[W],
            ExtractFileName(AWavPath), LBarTempos, LTempoUs, LBarFx);
          LWinMotifs[W] := LearnMotifBankFromGrid(LWinGrids[W], LWinProfiles[W],
            ExtractFileName(AWavPath));
          LWinWeights[W] := Max(0.1, ToFloat64(LWinClips[W].FrameCount) / ToFloat64(LSr));
          LPropStages[W] := AnalyzeProposalGridActivity(LWinGrids[W],
            saoRecomputedFromSource, AIncludeTimeline, True);
        end;

        LMergedProp := MergeProposalActivityStages(LPropStages, saoRecomputedFromSource);
        LBlendedProfile := BlendAcousticProfiles(LWinProfiles, LWinWeights);
        LBlendedCorpus := BlendProductionCorpora(LWinProds, LWinWeights);
        LBlendedMotifs := BlendMotifBanks(LWinMotifs, LWinWeights);
        LCorpusStage := AnalyzeProductionCorpusActivity(LBlendedCorpus, LBlendedMotifs,
          saoRecomputedFromSource, LBlendedProfile.Valid, LBlendedProfile.DrumPresence01);
        if LBlendedProfile.Valid then
        begin
          StudioProposeInstrumentsFromAcoustics(LBlendedProfile, '',
            LInst0, LInst1, LInst2, LLev0, LLev1, LLev2, LLev3, LLev4, LLev5, LInstReason);
          LCorpusStage.Details := LCorpusStage.Details + Format(
            ' | profile(soft=%.2f pluck=%.2f bright=%.2f drive=%.2f h16=%.2f drums=%.2f rest=%.2f) instr=[%s,%s,%s]',
            [LBlendedProfile.AttackSoftness01, LBlendedProfile.Pluckiness01,
             LBlendedProfile.Brightness01, LBlendedProfile.SubBeatDrive01,
             LBlendedProfile.HatSubdiv16th01, LBlendedProfile.DrumPresence01,
             LBlendedProfile.RhythmicRest01, LInst0, LInst1, LInst2]);
        end;

        LStages[0] := LMergedProp;
        LStages[1] := LCorpusStage;
        Result := BuildSourceActivityReport(
          Format('%s [%d..%d]', [ExtractFileName(AWavPath), LStartF, LEndF]), LStages);
      finally
        for W := 0 to LWinCount - 1 do
        begin
          LPercClips[W].Free;
          LHarmClips[W].Free;
          LWinClips[W].Free;
        end;
      end;
    finally
      LReader.Free;
    end;
  finally
    LFile.Free;
  end;
end;

end.
