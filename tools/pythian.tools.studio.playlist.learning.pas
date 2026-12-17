(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.playlist.learning;

{$mode delphi}
{$H+}

interface

uses fpjson, pythian.progress, pythian.music.observations, pythian.wfc.musical.corpus, pythian.wfc.hook,
  pythian.tools.studio.&library;

const
  StudioPlaylistLearningPolicy = 'whole-window-uniform-musical-bars-v1';
  StudioPlaylistAnalysisPolicy = 'window-pulse-drum-groove-v23';
  StudioPlaylistModelCells = 1024;
  StudioPlaylistBlockCells = 8;

{ Worker-only orchestration of shared primary measurements/proposals and WFC
  musical learning. Traverses the complete included time in bounded windows.
  A fixed model budget chooses known musical bars spread across that time;
  original proposal caches retain all windows, including unknowns. Coverage
  distinguishes analyzed audio, retained provider windows and actual model use.
  Cache root is host configuration, never supplied by the browser. }
function LearnStudioPlaylist(const ACatalogRoot, ALibraryRoot, ACacheRoot,
  AJobId: String; const APlaylist: TJSONObject; out AReceipt: TJSONObject;
  const AProgress: TWorkProgressCallback = nil;
  const ALibraryProgress: TStudioLibraryProgress = nil;
  const AVocalMode: TVocalSeparationMode = vmInclude;
  const APassage: PPassageSelection = nil): TMusicalCorpus;
{ Presentation of the shared corpus contract. Summary receipts omit token text;
  the native worker saves the full ordered bindings beside its provider models. }
function StudioMusicalVocabulary(const ACorpus: TMusicalCorpus;
  const AIncludeTokens: Boolean = True;
  const AProgress: TWorkProgressCallback = nil;
  const AAudioSources: TJSONArray = nil): TJSONObject;

implementation

uses {$IFDEF MSWINDOWS}Windows, {$ELSE}BaseUnix, Unix, {$ENDIF}
  Classes, SysUtils, Math, pythian.audio, pythian.chord, pythian.time, pythian.tempo, pythian.wave.read,
  pythian.hash, pythian.stream.bytes, pythian.music.selection,
  pythian.acoustic.profile, pythian.wfc.entrance, pythian.wfc.style.learner,
  pythian.wfc.source.activity,
  pythian.tools.studio.sounds, pythian.tools.studio.style.json,
  pythian.tools.path,
  pythian.music.proposal, pythian.music.proposal.codec, pythian.music.backing,
  pythian.music.pairs, pythian.music.replies, pythian.music.connections,
  pythian.music.pattern, pythian.wfc.layers,
  pythian.tools.studio.projects, pythian.tools.studio.jobs,
  pythian.tools.studio.clips,
  pythian.tools.studio.&library.discovery;

type
  TFramePositions = array of Int64;
  TSourceMeasurement = record
    AnalyzedFrames: Int64;
    ProposedFrames: Int64;
    CacheHits: Integer;
    MeasuredWindows: Integer;
    RejectedCaches: Integer;
    Windows: Integer;
  end;
  TCollectedSourceWindow = record
    SelectionIndex: Integer;
    SelectionBefore: Int64;
    StartFrame: Int64;
    EndFrame: Int64;
    Frames: Integer;
    Bound: TBoundMusicalProposal;
    Profile: TAcousticProfile;
    BarTempos: TBarTempoObservations;
    BarFx: TBarFxObservations;
    WindowRms: Double;
    WindowTempoConf: Double;
    MeasuredTempoUs: Integer;
    ValidBars: Integer;
    ExcludedTail: Boolean;
  end;

function StudioMusicalVocabulary(const ACorpus: TMusicalCorpus;
  const AIncludeTokens: Boolean; const AProgress: TWorkProgressCallback;
  const AAudioSources: TJSONArray): TJSONObject;
var
  LVocabularies: TMusicalProviderVocabularies;
  LContributions: TMusicalCorpusContributions;
  LSources: TMusicalCorpusSources;
  LValue: TJSONObject;
  LProviders: TJSONArray;
  LLeaves: TJSONArray;
  LTokens: TJSONArray;
  LRow: TJSONObject;
  I: Integer;
  J: Integer;
begin
  LValue := TJSONObject.Create;
  try
    LVocabularies := ACorpus.CopyVocabularies;
    LContributions := ACorpus.CopyContributions;
    LSources := ACorpus.CopySources;
    LValue.Add('format', 'pythian.musical.vocabulary.v1');
    LValue.Add('revision_sha256', ACorpus.RevisionIdentity);
    LValue.Add('token_identity_policy', 'Codec, provider key, relevant role schema and canonical token value; independent of local index and training count');
    LValue.Add('rebuild_policy', 'Replace from the complete selected evidence; never append previous observation counts');
    LProviders := TJSONArray.Create;
    LValue.Add('providers', LProviders);
    for I := 0 to High(LVocabularies) do
    begin
      ReportWork(AProgress, 'musical_vocabulary_publication', wuItems, I, Length(LVocabularies));
      LRow := TJSONObject.Create(['key', LVocabularies[I].Key,
        'codec', LVocabularies[I].Codec, 'schema_sha256', LVocabularies[I].SchemaSha256,
        'model_sha256', LVocabularies[I].ModelSha256,
        'token_count', Length(LVocabularies[I].Tokens)]);
      LProviders.Add(LRow);
      if AIncludeTokens then
      begin
        LTokens := TJSONArray.Create;
        LRow.Add('tokens', LTokens);
        for J := 0 to High(LVocabularies[I].Tokens) do
        begin
          LTokens.Add(TJSONObject.Create(['local_index', J,
            'identity', LVocabularies[I].Tokens[J].Identity,
            'value', LVocabularies[I].Tokens[J].Value]));
        end;
      end;
    end;
    LLeaves := TJSONArray.Create;
    LValue.Add('contributions', LLeaves);
    for I := 0 to High(LContributions) do
    begin
      LRow := TJSONObject.Create(['identity', LContributions[I].Identity,
        'source_index', LContributions[I].SourceIndex,
        'source_sha256', LSources[LContributions[I].SourceIndex].Sha256,
        'sample_rate', LSources[LContributions[I].SourceIndex].SampleRate,
        'run_index', LContributions[I].RunIndex,
        'first_cell', LContributions[I].FirstCell,
        'cell_count', LContributions[I].CellCount,
        'start_frame', LContributions[I].StartFrame,
        'end_frame', LContributions[I].EndFrame,
        'training_weight', LContributions[I].TrainingWeight]);
      LLeaves.Add(LRow);
      if AAudioSources <> nil then
      begin
        J := LContributions[I].SourceIndex;
        LRow.Add('parent_index', AAudioSources.Objects[J].Integers['parent_index']);
        LRow.Add('original_start_frame', AAudioSources.Objects[J].Int64s['original_start_frame'] +
          LContributions[I].StartFrame);
        LRow.Add('original_end_frame', AAudioSources.Objects[J].Int64s['original_start_frame'] +
          LContributions[I].EndFrame);
        if AAudioSources.Objects[J].Find('clip_receipt') <> nil then
          LRow.Add('clip_id', AAudioSources.Objects[J].Objects['clip_receipt'].Strings['clip_id']);
      end;
    end;
    ReportWork(AProgress, 'musical_vocabulary_publication', wuItems,
      Length(LVocabularies), Length(LVocabularies));
    Result := LValue;
    LValue := nil;
  finally
    LValue.Free;
  end;
end;

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
  begin
    raise EAudio.Create(AMessage);
  end;
end;

function PrepareProcessAlive(const AId: Int64): Boolean;
{$IFDEF MSWINDOWS}
var
  LHandle: THandle;
{$ENDIF}
begin
  if (AId <= 0) or (AId > High(Cardinal)) then Exit(False);
  {$IFDEF MSWINDOWS}
  LHandle := OpenProcess(SYNCHRONIZE, False, Cardinal(AId));
  if LHandle = 0 then
  begin
    if GetLastError = ERROR_INVALID_PARAMETER then Exit(False);
    { Access denied or transient OS error: assume process may still be alive }
    Exit(True);
  end;
  try
    Result := WaitForSingleObject(LHandle, 0) = WAIT_TIMEOUT;
  finally
    CloseHandle(LHandle);
  end;
  {$ELSE}
  Result := (fpKill(AId, 0) = 0) or (fpGetErrno <> ESysESRCH);
  {$ENDIF}
end;

procedure WritePrepareLockOwner(const AOwnerPath, AJobId: String);
var
  LStream: TFileStream;
  LText: RawByteString;
begin
  try
    LText := RawByteString(IntToStr(GetProcessID) + #10 + AJobId + #10);
    LStream := TFileStream.Create(AOwnerPath, fmCreate or fmShareDenyNone);
    try
      if Length(LText) > 0 then
        LStream.WriteBuffer(LText[1], Length(LText));
    finally
      LStream.Free;
    end;
  except
    { Best-effort owner metadata; lock directory itself enforces mutual exclusion }
  end;
end;

function PrepareLockOwnerAlive(const AOwnerPath: String; out AHasOwner: Boolean): Boolean;
var
  LLines: TStringList;
  LPid: Int64;
begin
  AHasOwner := False;
  Result := True;
  if not FileExists(AOwnerPath) then Exit;
  LLines := TStringList.Create;
  try
    try
      LLines.LoadFromFile(AOwnerPath);
      if (LLines.Count > 0) and TryStrToInt64(Trim(LLines[0]), LPid) and (LPid > 0) then
      begin
        AHasOwner := True;
        Result := PrepareProcessAlive(LPid);
      end;
    except
      { Owner file may still be mid-write by holder; treat as alive }
      AHasOwner := False;
      Result := True;
    end;
  finally
    LLines.Free;
  end;
end;

function SourceHash(const ACatalogRoot, ALibraryRoot, AJobId: String;
  const AItem: TJSONObject; const AOrdinal: Integer;
  const ALibraryProgress: TStudioLibraryProgress): String;
const
  { Multi-GiB 5+ hour WAV verification can legitimately hold .prepare-lock for
    several minutes; wait patiently while the holder worker is alive and
    report live progress so cancel requests remain responsive. }
  CPrepareLockWaitMaxMs = QWord(30) * 60 * 1000;
  CPrepareLockStaleGraceMs = QWord(5000);
var
  LEntries: TJSONArray;
  LEntry: TJSONObject;
  LPrepared: TJSONObject;
  LLockDir, LLockOwner: String;
  LStarted, LElapsed, LLastNotify, LLastAliveCheck: QWord;
  LLocked, LHasOwner: Boolean;
begin
  if AItem.Strings['kind'] = 'catalog' then Exit(AItem.Strings['id']);
  LEntries := TJSONArray.Create;
  LPrepared := nil;
  LLocked := False;
  LLockDir := IncludeTrailingPathDelimiter(ACatalogRoot) + 'studio' + PathDelim +
    'jobs' + PathDelim + '.prepare-lock';
  LLockOwner := LLockDir + '.owner';
  try
    LEntry := TJSONObject.Create;
    LEntry.Add('entry_id', AItem.Strings['id']);
    LEntry.Add('entry_snapshot_sha256', AItem.Strings['snapshot_sha256']);
    LEntries.Add(LEntry);
    ForceDirectories(ExtractFileDir(LLockDir));
    LStarted := GetTickCount64;
    LLastNotify := 0;
    LLastAliveCheck := 0;
    while not CreateDir(LLockDir) do
    begin
      LElapsed := GetTickCount64 - LStarted;
      if Assigned(ALibraryProgress) and ((LLastNotify = 0) or (GetTickCount64 - LLastNotify >= 1000)) then
      begin
        LLastNotify := GetTickCount64;
        ALibraryProgress('waiting_library_lock', 0, 0);
      end;
      if (LElapsed >= CPrepareLockStaleGraceMs) and
         ((LLastAliveCheck = 0) or (GetTickCount64 - LLastAliveCheck >= 2000)) then
      begin
        LLastAliveCheck := GetTickCount64;
        if (not PrepareLockOwnerAlive(LLockOwner, LHasOwner)) and LHasOwner then
        begin
          SysUtils.DeleteFile(LLockOwner);
          if RemoveDir(LLockDir) then
            Continue;
        end;
      end;
      Need(LElapsed < CPrepareLockWaitMaxMs,
        'Library preparation lock remained busy across parallel workers');
      Sleep(50);
    end;
    LLocked := True;
    WritePrepareLockOwner(LLockOwner, AJobId);
    LPrepared := PrepareStudioLibraryEntries(ACatalogRoot, ALibraryRoot,
      ReserveStudioJobStage(ACatalogRoot, ALibraryRoot, AJobId,
        'playlist-' + IntToStr(AOrdinal)), AItem.Integers['discovery_revision'],
      LEntries, ALibraryProgress);
    Result := LPrepared.Arrays['mappings'].Objects[0].Strings['source_sha256'];
  finally
    if LLocked then
    begin
      SysUtils.DeleteFile(LLockOwner);
      RemoveDir(LLockDir);
    end;
    LPrepared.Free;
    LEntries.Free;
  end;
end;

function ComputeClipRms(const AClip: TAudioClip): Double;
var
  I, C, LFrames, LCh: Integer;
  LSumSq, LVal: Double;
begin
  Result := 0.0;
  if (AClip = nil) or (AClip.FrameCount <= 0) or (AClip.Channels <= 0) then Exit;
  LFrames := AClip.FrameCount;
  LCh := AClip.Channels;
  LSumSq := 0.0;
  if LCh = 1 then
  begin
    for I := 0 to LFrames - 1 do
    begin
      LVal := AClip.SampleAt(I, 0);
      LSumSq := LSumSq + LVal * LVal;
    end;
    Result := Sqrt(LSumSq / LFrames);
  end
  else if LCh = 2 then
  begin
    for I := 0 to LFrames - 1 do
      LSumSq := LSumSq + Sqr(ToFloat64(AClip.SampleAt(I, 0))) + Sqr(ToFloat64(AClip.SampleAt(I, 1)));
    Result := Sqrt(LSumSq / (2.0 * LFrames));
  end
  else
  begin
    for I := 0 to LFrames - 1 do
      for C := 0 to LCh - 1 do
        LSumSq := LSumSq + Sqr(ToFloat64(AClip.SampleAt(I, C)));
    Result := Sqrt(LSumSq / (ToFloat64(LCh) * LFrames));
  end;
end;

function CountValidGridBars(const AGrid: TProposedMusicalGrid): Integer;
var
  LBarCount, B, P, C, LKnown: Integer;
begin
  Result := 0;
  LBarCount := Length(AGrid.Frames) div 8;
  for B := 0 to LBarCount - 1 do
  begin
    LKnown := 0;
    for P := 0 to 7 do
    begin
      C := B * 8 + P;
      if (C < Length(AGrid.Known)) and AGrid.Known[C] then
        Inc(LKnown);
    end;
    if LKnown >= 3 then
      Inc(Result);
  end;
end;

function IsNearHarmonicRatio(const ARatio: Double): Boolean;
const
  CTargets: array[0..5] of Double = (0.5, 2.0 / 3.0, 0.75, 4.0 / 3.0, 1.5, 2.0);
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(CTargets) do
    if Abs(ARatio - CTargets[I]) <= CTargets[I] * 0.08 then
      Exit(True);
end;

function ChooseBeatAlignedBlock(const AGrid: TProposedMusicalGrid;
  const APreferredCell, ABlockCells, ADownbeatShift: Integer;
  const AMask: TMusicalProposalFlags;
  const AAlreadyAdmitted: Integer): TProposedMusicalBlock;
var
  LAlignedCell, LBestStart, LBestDist, LCandStart, LDist, K, LMaxBars, B: Integer;
  LOk: Boolean;
begin
  Result := Default(TProposedMusicalBlock);
  if (ABlockCells = 8) and (Length(AGrid.Frames) >= 16) then
  begin
    LAlignedCell := ((Max(0, APreferredCell - ADownbeatShift) + 4) div 8) * 8 + ADownbeatShift;
    if LAlignedCell < ADownbeatShift then
      LAlignedCell := ADownbeatShift;
    while (LAlignedCell + 8 > Length(AGrid.Frames)) and (LAlignedCell >= ADownbeatShift + 8) do
      Dec(LAlignedCell, 8);

    { First try the exact snapped Beat-1 bar }
    if (LAlignedCell >= 0) and (LAlignedCell + 8 <= Length(AGrid.Frames)) then
    begin
      LOk := True;
      for K := LAlignedCell to LAlignedCell + 7 do
        if (not AGrid.Known[K]) or ((Length(AMask) > K) and AMask[K]) then
        begin
          LOk := False;
          Break;
        end;
      if LOk then
      begin
        Result.FirstCell := LAlignedCell;
        Result.CellCount := 8;
        Exit;
      end;
    end;

    { Otherwise pick the nearest unadmitted complete Beat-1 bar in this window }
    LBestStart := -1;
    LBestDist := High(Integer);
    LMaxBars := (Length(AGrid.Frames) - ADownbeatShift) div 8;
    for B := 0 to LMaxBars - 1 do
    begin
      LCandStart := ADownbeatShift + B * 8;
      if LCandStart + 8 > Length(AGrid.Frames) then Break;
      LOk := True;
      for K := LCandStart to LCandStart + 7 do
        if (not AGrid.Known[K]) or ((Length(AMask) > K) and AMask[K]) then
        begin
          LOk := False;
          Break;
        end;
      if LOk then
      begin
        LDist := Abs(LCandStart - LAlignedCell);
        if LDist < LBestDist then
        begin
          LBestDist := LDist;
          LBestStart := LCandStart;
        end;
      end;
    end;
    if LBestStart >= 0 then
    begin
      Result.FirstCell := LBestStart;
      Result.CellCount := 8;
      Exit;
    end;

    { All complete Beat-1 bars in this window are already admitted; do not
      contaminate Graph 1 by admitting off-beat leading/trailing fragments. }
    if AAlreadyAdmitted > 0 then
      Exit;
  end;

  Result := ChooseProposedMusicalBlock(AGrid, APreferredCell, ABlockCells, AMask);
end;

function CachedWindow(const ACacheDirectory, AHash: String;
  const AReader: TWaveFrameReader; const AStart: Int64; const AFrames: Integer;
  var AStats: TSourceMeasurement; out AProfile: TAcousticProfile;
  out ABarTempos: TBarTempoObservations;
  out ABarFx: TBarFxObservations;
  out AWindowRms, AWindowTempoConf: Double;
  const AProgress: TWorkProgressCallback;
  const AForcedTempoUs: Integer = 0;
  const AVocalMode: TVocalSeparationMode = vmInclude): TBoundMusicalProposal;
var
  LKeyInput, LKey: String;
  LPath, LProfilePath, LTempoPath, LGesturePath: String;
  LFile: TFileStream;
  LBytes: TAudioBytes;
  LClip, LHarmClip, LPercClip: TAudioClip;
  LMeasured: TMusicalObservations;
  LProposal: TBoundMusicalProposal;
  LProfJson, LTempoJson, LGestJson: TJSONObject;
  LTempo, LClampedForcedTempo: Integer;
  LBestChannel, LExpectedBars: Integer;
  I: Integer;
  LScore, LConsensusBpm: Double;
  LCandBpms, LCandScores: array of Double;
  LCacheValid, LTempoValid, LFxValid: Boolean;
  { The acoustic and gesture codecs quantize observations. Feed their
    published values to the very first solve as well as to later cache
    hits so a second render cannot inherit different attack velocities. }
  function ReadLowBandLevels(const AData: TJSONObject): TLowBandLevels;
  var
    LArray: TJSONArray;
    LItem: TJSONData;
    K: Integer;
    V: Double;
  begin
    Result := nil;
    LItem := AData.Find('low_band_rms_v1');
    if (LItem = nil) or (LItem.JSONType <> jtArray) then Exit;
    LArray := TJSONArray(LItem);
    if LArray.Count <> Length(LProposal.Grid.Frames) then Exit;
    SetLength(Result, LArray.Count);
    for K := 0 to LArray.Count - 1 do
    begin
      if LArray[K].JSONType <> jtNumber then Exit(nil);
      V := LArray[K].AsFloat;
      if not ((V >= 0) and (V <= 1000000)) or (Frac(V) <> 0) then Exit(nil);
      Result[K] := Round(V);
    end;
  end;
  function NeedsBackingObservations: Boolean;
  begin
    Result := (Length(LProposal.Grid.CellOffsets) > 0) and
      ((Length(LProposal.Grid.BackingBreaks) = 0) or
       (Length(LProposal.Grid.LeadPairs) = 0) or
       (Length(LProposal.Grid.ReplyLinks) = 0) or
       (Length(LProposal.Grid.LowBandLevels) = 0) or
       (Length(LProposal.Grid.WeakLowBand) = 0) or
       (Length(LProposal.Grid.ChordReleases) = 0) or
       (Length(LProposal.Grid.ChordAttacks) = 0) or
       (Length(LProposal.Grid.HatDecays) = 0) or
       ((Length(LProposal.Grid.LeadGestures) > 0) and
        (Length(LProposal.Grid.LeadConnections) = 0)));
  end;
  procedure ApplyGestureCache(const AData: TJSONObject);
  var
    LGestArr: TJSONArray;
    LGestRow: TJSONObject;
    LLink: TReplyLink;
    I, J: Integer;
  begin
    if AData.Get('format', '') <> 'pythian.lead.gestures.v3' then
      raise EAudio.Create('Missing source timing in cached gestures');
    if (AData.Find('analysis_policy') <> nil) and
       (AData.Get('analysis_policy', '') <> StudioPlaylistAnalysisPolicy) then
      raise EAudio.Create('Cached gestures belong to a previous analysis policy');
    if (AData.Find('proposal_policy') <> nil) and
       (AData.Get('proposal_policy', '') <> MusicalProposalPolicy) then
      raise EAudio.Create('Cached gestures belong to a previous proposal policy');
    LGestArr := AData.Arrays['cell_offsets'];
    if LGestArr.Count <> Length(LProposal.Grid.Frames) + 1 then
      raise EAudio.Create('Incomplete cached grid boundaries');
    SetLength(LProposal.Grid.CellOffsets, LGestArr.Count);
    for I := 0 to LGestArr.Count - 1 do
    begin
      LProposal.Grid.CellOffsets[I] := LGestArr.Int64s[I];
      if (LProposal.Grid.CellOffsets[I] < 0) or
        (LProposal.Grid.CellOffsets[I] > AFrames) or
        ((I > 0) and (LProposal.Grid.CellOffsets[I] < LProposal.Grid.CellOffsets[I - 1])) then
        raise EAudio.Create('Invalid cached grid boundaries');
    end;
    LProposal.Grid.LowBandLevels := ReadLowBandLevels(AData);
    LProposal.Grid.WeakLowBand := nil;
    if AData.Find('weak_low_band_v1') <> nil then
    begin
      LGestArr := AData.Arrays['weak_low_band_v1'];
      Need(LGestArr.Count = Length(LProposal.Grid.Frames), 'Invalid low-band evidence length');
      SetLength(LProposal.Grid.WeakLowBand, LGestArr.Count);
      for I := 0 to LGestArr.Count - 1 do
      begin
        Need(LGestArr[I].JSONType = jtBoolean, 'Invalid low-band evidence');
        LProposal.Grid.WeakLowBand[I] := LGestArr.Booleans[I];
      end;
    end;
    LProposal.Grid.LeadConnections := nil;
    if AData.Find('lead_connections_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['lead_connections_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) then
      begin
        SetLength(LProposal.Grid.LeadConnections, LGestArr.Count);
        for I := 0 to LGestArr.Count - 1 do
        begin
          if (LGestArr[I].JSONType <> jtNumber) or (LGestArr[I].AsFloat < 0) or
             (LGestArr[I].AsFloat > CLgfConnectionMask) or (Frac(LGestArr[I].AsFloat) <> 0) or
             ((LGestArr.Integers[I] and CLgfConnectionMask) <> LGestArr.Integers[I]) then
          begin
            LProposal.Grid.LeadConnections := nil;
            Break;
          end;
          LProposal.Grid.LeadConnections[I] := LGestArr.Integers[I];
        end;
      end;
    end;
    LProposal.Grid.ChordAttacks := DecodeChordAttacks(AData.Find('chord_attacks_v1'),
      Length(LProposal.Grid.Frames));
    if AData.Find('hat_decays_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['hat_decays_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) then
      begin
        SetLength(LProposal.Grid.HatDecays, LGestArr.Count);
        for I := 0 to LGestArr.Count - 1 do
        begin
          if (LGestArr[I].JSONType <> jtNumber) or (LGestArr[I].AsFloat < 0) or
             (LGestArr[I].AsFloat > Ord(High(THatDecay))) or (Frac(LGestArr[I].AsFloat) <> 0) then
          begin
            LProposal.Grid.HatDecays := nil;
            Break;
          end;
          LProposal.Grid.HatDecays[I] := THatDecay(LGestArr.Integers[I]);
        end;
      end;
    end;
    if AData.Find('chord_releases_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['chord_releases_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) then
      begin
        SetLength(LProposal.Grid.ChordReleases, LGestArr.Count);
        for I := 0 to LGestArr.Count - 1 do
        begin
          if (LGestArr[I].JSONType <> jtNumber) or (LGestArr[I].AsFloat < 0) or
             (LGestArr[I].AsFloat > 100) or (Frac(LGestArr[I].AsFloat) <> 0) then
          begin
            LProposal.Grid.ChordReleases := nil;
            Break;
          end;
          LProposal.Grid.ChordReleases[I] := LGestArr.Integers[I];
        end;
      end;
    end;
    LProposal.Grid.DrumEvidence := nil;
    if AData.Find('drum_evidence_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['drum_evidence_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) * 3 then
      begin
        SetLength(LProposal.Grid.DrumEvidence, Length(LProposal.Grid.Frames));
        for I := 0 to Length(LProposal.Grid.Frames) - 1 do
          for J := 0 to 2 do
            LProposal.Grid.DrumEvidence[I][J] :=
              TDrumStepEvidence(Max(0, Min(Ord(High(TDrumStepEvidence)), LGestArr.Integers[I * 3 + J])));
      end;
    end;
    LProposal.Grid.DrumConfidence01 := nil;
    if AData.Find('drum_confidence_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['drum_confidence_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) * 3 then
      begin
        SetLength(LProposal.Grid.DrumConfidence01, Length(LProposal.Grid.Frames));
        for I := 0 to Length(LProposal.Grid.Frames) - 1 do
          for J := 0 to 2 do
            LProposal.Grid.DrumConfidence01[I][J] :=
              Byte(Max(0, Min(100, LGestArr.Integers[I * 3 + J])));
      end;
    end;
    LProposal.Grid.DrumOffsetsMs := nil;
    if AData.Find('drum_offsets_ms_v1') is TJSONArray then
    begin
      LGestArr := AData.Arrays['drum_offsets_ms_v1'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) * 3 then
      begin
        SetLength(LProposal.Grid.DrumOffsetsMs, Length(LProposal.Grid.Frames));
        for I := 0 to Length(LProposal.Grid.Frames) - 1 do
          for J := 0 to 2 do
            LProposal.Grid.DrumOffsetsMs[I][J] :=
              SmallInt(Max(-250, Min(250, LGestArr.Integers[I * 3 + J])));
      end;
    end;
    if AData.Find('backing_contrast_v3') <> nil then
    begin
      LGestArr := AData.Arrays['backing_contrast_v3'];
      Need(LGestArr.Count = Length(LProposal.Grid.Frames), 'Invalid backing contrast length');
      SetLength(LProposal.Grid.BackingBreaks, LGestArr.Count);
      for I := 0 to LGestArr.Count - 1 do
      begin
        Need(LGestArr[I].JSONType = jtBoolean, 'Invalid backing contrast observation');
        LProposal.Grid.BackingBreaks[I] := LGestArr.Booleans[I];
      end;
      if AData.Find('lead_pairs_v3') <> nil then
        LProposal.Grid.LeadPairs := DecodePitchPairs(AData.Find('lead_pairs_v3'),
          LProposal.Grid.BackingBreaks);
      { Save also applies the encoded sidecar to this same proposal.
        Validate duplicates within the new array only. }
      LProposal.Grid.ReplyLinks := nil;
      if AData.Find('reply_links_v1') <> nil then
      begin
        LGestArr := AData.Arrays['reply_links_v1'];
        Need(LGestArr.Count <= Length(LProposal.Grid.Frames), 'Excess reply links');
        SetLength(LProposal.Grid.ReplyLinks, Length(LProposal.Grid.Frames));
        for I := 0 to LGestArr.Count - 1 do
        begin
          LLink := DecodeReplyLink(LGestArr[I], Length(LProposal.Grid.Frames), AFrames);
          Need(LProposal.Grid.ReplyLinks[LLink.First].Span = 0, 'Duplicate reply link');
          for J := 0 to LLink.Span - 1 do
            Need(LProposal.Grid.BackingBreaks[LLink.First + J] and
              LProposal.Grid.BackingBreaks[LLink.Second + J], 'Missing linked backing break');
          LProposal.Grid.ReplyLinks[LLink.First] := LLink;
        end;
      end;
    end;
    if (AData.Find('cells') <> nil) and (AData.Find('cells').JSONType = jtArray) then
    begin
      LGestArr := AData.Arrays['cells'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) then
      begin
        SetLength(LProposal.Grid.LeadGestures, LGestArr.Count);
        for I := 0 to LGestArr.Count - 1 do
        begin
          LProposal.Grid.LeadGestures[I] := Default(TLeadSubCellGesture);
          if LGestArr[I].JSONType = jtObject then
          begin
            LGestRow := LGestArr.Objects[I];
            LProposal.Grid.LeadGestures[I].SubCount := Byte(Max(0, Min(3, LGestRow.Get('sc', 0))));
            LProposal.Grid.LeadGestures[I].SubOffsetQ := Byte(Max(0, Min(3, LGestRow.Get('so', 0))));
            LProposal.Grid.LeadGestures[I].SubDelta1 := ShortInt(Max(-12, Min(12, LGestRow.Get('d1', 0))));
            LProposal.Grid.LeadGestures[I].SubDelta2 := ShortInt(Max(-12, Min(12, LGestRow.Get('d2', 0))));
            LProposal.Grid.LeadGestures[I].VelRatio01 := ToFloat32(Max(0.30, Min(1.50, LGestRow.Get('vr', 1.0))));
            LProposal.Grid.LeadGestures[I].ExprFlags := Byte(Max(0, Min(255, LGestRow.Get('ef', 0))));
            LProposal.Grid.LeadGestures[I].Touches := DecodeLeadTouches(
              LGestRow.Find('touch'), LProposal.Grid.LeadGestures[I].SubCount);
          end;
        end;
      end;
    end;
    LProposal.Grid.VocalMode := StringToVocalMode(AData.Get('vocal_mode', VocalModeToString(AVocalMode)));
    LProposal.Grid.VocalMonoFallback := AData.Get('vocal_mono_fallback', False);
    LProposal.Grid.VocalPresence01 := Max(0.0, Min(1.0, AData.Get('vocal_presence', 0.0)));
    if (AData.Find('vocal_cells') <> nil) and (AData.Find('vocal_cells').JSONType = jtArray) then
    begin
      LGestArr := AData.Arrays['vocal_cells'];
      if LGestArr.Count = Length(LProposal.Grid.Frames) then
      begin
        SetLength(LProposal.Grid.VocalCells, LGestArr.Count);
        for I := 0 to LGestArr.Count - 1 do
        begin
          LProposal.Grid.VocalCells[I] := Default(TVocalProposalCell);
          LProposal.Grid.VocalCells[I].Action := caRest;
          LProposal.Grid.VocalCells[I].Gesture.VelRatio01 := 1.0;
          if LGestArr[I].JSONType = jtObject then
          begin
            LGestRow := LGestArr.Objects[I];
            LProposal.Grid.VocalCells[I].Action := TChordAction(Max(0, Min(2, LGestRow.Get('a', 0))));
            LProposal.Grid.VocalCells[I].Pitch := Max(0, Min(127, LGestRow.Get('p', 0)));
            LProposal.Grid.VocalCells[I].Velocity := Max(0, Min(127, LGestRow.Get('v', 0)));
            LProposal.Grid.VocalCells[I].Prominence01 := ToFloat32(Max(0.0, Min(1.0, LGestRow.Get('pr', 0.0))));
            LProposal.Grid.VocalCells[I].SyllableStress := Byte(Max(0, Min(2, LGestRow.Get('st', 0))));
            LProposal.Grid.VocalCells[I].PhraseBreakAfter := LGestRow.Get('pb', False);
            LProposal.Grid.VocalCells[I].Gesture.SubCount := Byte(Max(0, Min(3, LGestRow.Get('sc', 0))));
            LProposal.Grid.VocalCells[I].Gesture.SubOffsetQ := Byte(Max(0, Min(3, LGestRow.Get('so', 0))));
            LProposal.Grid.VocalCells[I].Gesture.SubDelta1 := ShortInt(Max(-12, Min(12, LGestRow.Get('d1', 0))));
            LProposal.Grid.VocalCells[I].Gesture.SubDelta2 := ShortInt(Max(-12, Min(12, LGestRow.Get('d2', 0))));
            LProposal.Grid.VocalCells[I].Gesture.VelRatio01 := ToFloat32(Max(0.30, Min(1.50, LGestRow.Get('vr', 1.0))));
            LProposal.Grid.VocalCells[I].Gesture.ExprFlags := Byte(Max(0, Min(255, LGestRow.Get('ef', 0))));
          end;
        end;
      end;
    end;
  end;

  procedure ApplyBarCache(const AData: TJSONObject);
  var
    LTempoArr, LFxArr: TJSONArray;
    LTempoRow, LFxRow: TJSONObject;
    I: Integer;
  begin
    if (AData.Get('version', 0) = 4) and
       ((AData.Find('analysis_policy') = nil) or (AData.Get('analysis_policy', '') = StudioPlaylistAnalysisPolicy)) and
       ((AData.Find('proposal_policy') = nil) or (AData.Get('proposal_policy', '') = MusicalProposalPolicy)) and
       (AData.Get('base_tempo_us', 0) = LProposal.Grid.TempoMicroseconds) and
       (AData.Find('window_rms') <> nil) and
       (AData.Find('tempo_conf') <> nil) and
       (AData.Find('bars') <> nil) and (AData.Find('bars').JSONType = jtArray) then
    begin
      LTempoArr := AData.Arrays['bars'];
      if LTempoArr.Count = LExpectedBars then
      begin
        SetLength(ABarTempos, LExpectedBars);
        for I := 0 to LExpectedBars - 1 do
        begin
          LTempoRow := LTempoArr.Objects[I];
          ABarTempos[I].TempoRatio := LTempoRow.Get('r', 1.0);
          ABarTempos[I].HalfTimeRatio := LTempoRow.Get('h', 0.0);
          ABarTempos[I].DoubleTimeRatio := LTempoRow.Get('d', 0.0);
          ABarTempos[I].Confidence := LTempoRow.Get('c', 0.0);
        end;
        AWindowRms := Max(0.0, AData.Get('window_rms', 0.0));
        AWindowTempoConf := Max(0.0, Min(1.0, AData.Get('tempo_conf', 0.0)));
        LTempoValid := True;
        if (AData.Find('bar_fx') <> nil) and
           (AData.Find('bar_fx').JSONType = jtArray) then
        begin
          LFxArr := AData.Arrays['bar_fx'];
          if LFxArr.Count = LExpectedBars then
          begin
            SetLength(ABarFx, LExpectedBars);
            for I := 0 to LExpectedBars - 1 do
            begin
              LFxRow := LFxArr.Objects[I];
              ABarFx[I].WetTail01 := Max(0.0, Min(1.0, LFxRow.Get('wt', 0.0)));
              ABarFx[I].KeyBloom01 := Max(0.0, Min(1.0, LFxRow.Get('kb', 0.0)));
              ABarFx[I].EchoReturn01 := Max(0.0, Min(1.0, LFxRow.Get('er', 0.0)));
              ABarFx[I].StereoMod01 := Max(0.0, Min(1.0, LFxRow.Get('sm', 0.0)));
              ABarFx[I].SnareHall01 := Max(0.0, Min(1.0, LFxRow.Get('sh', 0.0)));
              ABarFx[I].Grit01 := Max(0.0, Min(1.0, LFxRow.Get('gr', 0.0)));
              ABarFx[I].Confidence := Max(0.0, Min(1.0, LFxRow.Get('c', 0.0)));
            end;
            LFxValid := True;
          end;
        end;
      end;
    end;
  end;

  procedure SaveProfileCache(var AP: TAcousticProfile);
  var LJ: TJSONObject;
  begin
    if not AP.Valid then Exit;
    LJ := EncodeStudioAcousticProfile(AP);
    try
      Need(ForceDirectories(NativeFilePath(ACacheDirectory)), 'Cannot create the private musical analysis cache');
      ReplaceStudioJSON(LProfilePath, LJ);
      AP := DecodeStudioAcousticProfile(LJ);
    finally
      LJ.Free;
    end;
  end;
  procedure SaveLeadGesturesCache(const AGrid: TProposedMusicalGrid);
  var
    LJ, LR: TJSONObject;
    LA, LVA, LTouch: TJSONArray;
    K: Integer;
  begin
    if (Length(AGrid.LeadGestures) = 0) and (Length(AGrid.VocalCells) = 0) then Exit;
    LJ := TJSONObject.Create;
    try
      LJ.Add('format', 'pythian.lead.gestures.v3');
      LJ.Add('analysis_policy', StudioPlaylistAnalysisPolicy);
      LJ.Add('proposal_policy', MusicalProposalPolicy);
      LA := TJSONArray.Create;
      LJ.Add('cell_offsets', LA);
      for K := 0 to High(AGrid.CellOffsets) do
        LA.Add(AGrid.CellOffsets[K]);
      if Length(AGrid.LowBandLevels) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('low_band_rms_v1', LA);
        for K := 0 to High(AGrid.LowBandLevels) do LA.Add(AGrid.LowBandLevels[K]);
      end;
      if Length(AGrid.WeakLowBand) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('weak_low_band_v1', LA);
        for K := 0 to High(AGrid.WeakLowBand) do LA.Add(AGrid.WeakLowBand[K]);
      end;
      if Length(AGrid.LeadConnections) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('lead_connections_v1', LA);
        for K := 0 to High(AGrid.LeadConnections) do LA.Add(AGrid.LeadConnections[K]);
      end;
      if Length(AGrid.ChordAttacks) = Length(AGrid.Frames) then
        LJ.Add('chord_attacks_v1', EncodeChordAttacks(AGrid.ChordAttacks));
      if Length(AGrid.HatDecays) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('hat_decays_v1', LA);
        for K := 0 to High(AGrid.HatDecays) do LA.Add(Ord(AGrid.HatDecays[K]));
      end;
      if Length(AGrid.ChordReleases) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('chord_releases_v1', LA);
        for K := 0 to High(AGrid.ChordReleases) do LA.Add(AGrid.ChordReleases[K]);
      end;
      if Length(AGrid.DrumEvidence) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('drum_evidence_v1', LA);
        for K := 0 to High(AGrid.DrumEvidence) do
        begin
          LA.Add(Ord(AGrid.DrumEvidence[K][0]));
          LA.Add(Ord(AGrid.DrumEvidence[K][1]));
          LA.Add(Ord(AGrid.DrumEvidence[K][2]));
        end;
      end;
      if Length(AGrid.DrumConfidence01) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('drum_confidence_v1', LA);
        for K := 0 to High(AGrid.DrumConfidence01) do
        begin
          LA.Add(Integer(AGrid.DrumConfidence01[K][0]));
          LA.Add(Integer(AGrid.DrumConfidence01[K][1]));
          LA.Add(Integer(AGrid.DrumConfidence01[K][2]));
        end;
      end;
      if Length(AGrid.DrumOffsetsMs) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('drum_offsets_ms_v1', LA);
        for K := 0 to High(AGrid.DrumOffsetsMs) do
        begin
          LA.Add(Integer(AGrid.DrumOffsetsMs[K][0]));
          LA.Add(Integer(AGrid.DrumOffsetsMs[K][1]));
          LA.Add(Integer(AGrid.DrumOffsetsMs[K][2]));
        end;
      end;
      if Length(AGrid.BackingBreaks) = Length(AGrid.Frames) then
      begin
        LA := TJSONArray.Create;
        LJ.Add('backing_contrast_v3', LA);
        for K := 0 to High(AGrid.BackingBreaks) do LA.Add(AGrid.BackingBreaks[K]);
        if Length(AGrid.LeadPairs) = Length(AGrid.Frames) then
          LJ.Add('lead_pairs_v3', EncodePitchPairs(AGrid.LeadPairs));
        if Length(AGrid.ReplyLinks) = Length(AGrid.Frames) then
        begin
          LA := TJSONArray.Create;
          LJ.Add('reply_links_v1', LA);
          for K := 0 to High(AGrid.ReplyLinks) do
            if AGrid.ReplyLinks[K].Span > 0 then LA.Add(EncodeReplyLink(AGrid.ReplyLinks[K]));
        end;
      end;
      LA := TJSONArray.Create;
      for K := 0 to High(AGrid.LeadGestures) do
      begin
        LR := TJSONObject.Create;
        LR.Add('sc', AGrid.LeadGestures[K].SubCount);
        LR.Add('so', AGrid.LeadGestures[K].SubOffsetQ);
        LR.Add('d1', AGrid.LeadGestures[K].SubDelta1);
        LR.Add('d2', AGrid.LeadGestures[K].SubDelta2);
        LR.Add('vr', Round(AGrid.LeadGestures[K].VelRatio01 * 1000.0) / 1000.0);
        LR.Add('ef', AGrid.LeadGestures[K].ExprFlags);
        LTouch := EncodeLeadTouches(AGrid.LeadGestures[K].Touches, AGrid.LeadGestures[K].SubCount);
        if LTouch <> nil then LR.Add('touch', LTouch);
        LA.Add(LR);
      end;
      LJ.Add('cells', LA);
      LJ.Add('vocal_mode', VocalModeToString(AGrid.VocalMode));
      LJ.Add('vocal_mono_fallback', AGrid.VocalMonoFallback);
      LJ.Add('vocal_presence', Round(AGrid.VocalPresence01 * 10000.0) / 10000.0);
      if Length(AGrid.VocalCells) > 0 then
      begin
        LVA := TJSONArray.Create;
        for K := 0 to High(AGrid.VocalCells) do
        begin
          LR := TJSONObject.Create;
          LR.Add('a', Ord(AGrid.VocalCells[K].Action));
          LR.Add('p', AGrid.VocalCells[K].Pitch);
          LR.Add('v', AGrid.VocalCells[K].Velocity);
          LR.Add('pr', Round(AGrid.VocalCells[K].Prominence01 * 1000.0) / 1000.0);
          LR.Add('st', AGrid.VocalCells[K].SyllableStress);
          LR.Add('pb', AGrid.VocalCells[K].PhraseBreakAfter);
          LR.Add('sc', AGrid.VocalCells[K].Gesture.SubCount);
          LR.Add('so', AGrid.VocalCells[K].Gesture.SubOffsetQ);
          LR.Add('d1', AGrid.VocalCells[K].Gesture.SubDelta1);
          LR.Add('d2', AGrid.VocalCells[K].Gesture.SubDelta2);
          LR.Add('vr', Round(AGrid.VocalCells[K].Gesture.VelRatio01 * 1000.0) / 1000.0);
          LR.Add('ef', AGrid.VocalCells[K].Gesture.ExprFlags);
          LVA.Add(LR);
        end;
        LJ.Add('vocal_cells', LVA);
      end;
      Need(ForceDirectories(NativeFilePath(ACacheDirectory)), 'Cannot create the private musical analysis cache');
      ReplaceStudioJSON(LGesturePath, LJ);
      ApplyGestureCache(LJ);
    finally
      LJ.Free;
    end;
  end;
  procedure SaveBarTempoCache(const AObs: TBarTempoObservations;
    const AFxObs: TBarFxObservations; const ABaseTempo: Integer;
    const AWinRms, AWinTempoConf: Double);
  var
    LJ, LR: TJSONObject;
    LA, LFxA: TJSONArray;
    K: Integer;
  begin
    LJ := TJSONObject.Create;
    try
      LJ.Add('version', 4);
      LJ.Add('analysis_policy', StudioPlaylistAnalysisPolicy);
      LJ.Add('proposal_policy', MusicalProposalPolicy);
      LJ.Add('base_tempo_us', ABaseTempo);
      LJ.Add('window_rms', Round(Max(0.0, AWinRms) * 1000000.0) / 1000000.0);
      LJ.Add('tempo_conf', Round(Max(0.0, Min(1.0, AWinTempoConf)) * 10000.0) / 10000.0);
      LA := TJSONArray.Create;
      for K := 0 to High(AObs) do
      begin
        LR := TJSONObject.Create;
        LR.Add('r', Round(AObs[K].TempoRatio * 10000.0) / 10000.0);
        LR.Add('h', Round(AObs[K].HalfTimeRatio * 10000.0) / 10000.0);
        LR.Add('d', Round(AObs[K].DoubleTimeRatio * 10000.0) / 10000.0);
        LR.Add('c', Round(AObs[K].Confidence * 10000.0) / 10000.0);
        LA.Add(LR);
      end;
      LJ.Add('bars', LA);
      LFxA := TJSONArray.Create;
      for K := 0 to High(AFxObs) do
      begin
        LR := TJSONObject.Create;
        LR.Add('wt', Round(AFxObs[K].WetTail01 * 10000.0) / 10000.0);
        LR.Add('kb', Round(AFxObs[K].KeyBloom01 * 10000.0) / 10000.0);
        LR.Add('er', Round(AFxObs[K].EchoReturn01 * 10000.0) / 10000.0);
        LR.Add('sm', Round(AFxObs[K].StereoMod01 * 10000.0) / 10000.0);
        LR.Add('sh', Round(AFxObs[K].SnareHall01 * 10000.0) / 10000.0);
        LR.Add('gr', Round(AFxObs[K].Grit01 * 10000.0) / 10000.0);
        LR.Add('c', Round(AFxObs[K].Confidence * 10000.0) / 10000.0);
        LFxA.Add(LR);
      end;
      LJ.Add('bar_fx', LFxA);
      Need(ForceDirectories(NativeFilePath(ACacheDirectory)), 'Cannot create the private musical analysis cache');
      ReplaceStudioJSON(LTempoPath, LJ);
      ApplyBarCache(LJ);
    finally
      LJ.Free;
    end;
  end;
begin
  AProfile := DefaultAcousticProfile;
  ABarTempos := nil;
  ABarFx := nil;
  AWindowRms := 0.0;
  AWindowTempoConf := 0.0;
  LCandBpms := nil;
  LCandScores := nil;
  LClampedForcedTempo := 0;
  if AForcedTempoUs > 0 then
    LClampedForcedTempo := Max(250000, Min(1500000, AForcedTempoUs));
  LKeyInput := StudioPlaylistAnalysisPolicy + '|' + MusicalProposalPolicy + '|' +
    AcousticProfilePolicy + '|v64-openalign|' + AHash + '|' + IntToStr(AStart) + '|' + IntToStr(AFrames);
  if AVocalMode <> vmInclude then
    LKeyInput := LKeyInput + '|vocal=' + VocalModeToString(AVocalMode);
  if LClampedForcedTempo > 0 then
    LKeyInput := LKeyInput + '|tempo=' + IntToStr(LClampedForcedTempo);
  LKey := StudioTextHash(LKeyInput);
  LPath := IncludeTrailingPathDelimiter(ACacheDirectory) + LKey + '.pmp';
  LProfilePath := IncludeTrailingPathDelimiter(ACacheDirectory) + LKey + '.pap.json';
  LTempoPath := IncludeTrailingPathDelimiter(ACacheDirectory) + LKey + '.pbt.json';
  LGesturePath := IncludeTrailingPathDelimiter(ACacheDirectory) + LKey + '.plg.json';
  LCacheValid := False;
  ReportWork(AProgress, 'playlist_analysis_cache', wuItems, AStats.Windows, 0);
  if FileExists(NativeFilePath(LPath)) then
  begin
    LFile := OpenStudioReadStream(LPath);
    try
      if (LFile.Size > 64) and (LFile.Size <= MaximumMusicalProposalBytes) then
      begin
        SetLength(LBytes, LFile.Size);
        ReadStreamBytesExact(LFile, LBytes, 0, Length(LBytes));
        try
          { Bounded cache decoding has no cancellation callback to accidentally
            reinterpret a cancellation exception as damaged cache evidence. }
          LProposal := DecodeMusicalProposal(LBytes);
          LCacheValid := (LProposal.SourceSha256 = AHash) and
            (LProposal.StartFrame = AStart) and (LProposal.Grid.SourceFrames = AFrames) and
            (LProposal.Grid.SampleRate = AReader.SampleRate) and
            (LProposal.Grid.Policy = MusicalProposalPolicy) and
            ((LClampedForcedTempo <= 0) or
             (LProposal.Grid.TempoMicroseconds = LClampedForcedTempo));
        except
          on E: EAudio do LCacheValid := False;
        end;
      end;
    finally LFile.Free end;
    { A partial hit must not replace the separated harmonic and drum
      measurements with the whole mix. Rebuild just this window through
      the same vocal mode, separation and clock selection as a fresh job. }
    if LCacheValid and FileExists(NativeFilePath(LProfilePath)) then
    begin
      try
        LProfJson := ReadStudioJSON(LProfilePath);
        try
          if LProfJson.Get('policy', '') = AcousticProfilePolicy then
            AProfile := DecodeStudioAcousticProfile(LProfJson);
        finally
          LProfJson.Free;
        end;
      except
        AProfile := DefaultAcousticProfile;
      end;
    end;
    if LCacheValid and AProfile.Valid then
    begin
      if FileExists(NativeFilePath(LGesturePath)) then
      begin
        try
          LGestJson := ReadStudioJSON(LGesturePath);
          try
            ApplyGestureCache(LGestJson);
          finally
            LGestJson.Free;
          end;
        except
          LProposal.Grid.LeadGestures := nil;
          LProposal.Grid.LeadConnections := nil;
          LProposal.Grid.CellOffsets := nil;
          LProposal.Grid.BackingBreaks := nil;
          LProposal.Grid.LowBandLevels := nil;
          LProposal.Grid.WeakLowBand := nil;
          LProposal.Grid.ChordAttacks := nil;
          LProposal.Grid.ChordReleases := nil;
          LProposal.Grid.HatDecays := nil;
          LProposal.Grid.LeadPairs := nil;
          LProposal.Grid.ReplyLinks := nil;
        end;
      end;
      LExpectedBars := Length(LProposal.Grid.Frames) div 8;
      LTempoValid := False;
      LFxValid := (LExpectedBars = 0);
      if FileExists(NativeFilePath(LTempoPath)) then
      begin
        try
          LTempoJson := ReadStudioJSON(LTempoPath);
          try
            ApplyBarCache(LTempoJson);
          finally
            LTempoJson.Free;
          end;
        except
          ABarTempos := nil;
          ABarFx := nil;
          LTempoValid := False;
          LFxValid := False;
        end;
      end;
      if (not LTempoValid) or (not LFxValid) or NeedsBackingObservations then
      begin
        LClip := AReader.ReadClip(AStart, AFrames, AProgress);
        try
          { Older clocked sidecars can be enriched from the bound recording
            without replacing the source grid or guessing from pitch votes. }
          if NeedsBackingObservations then
          begin
            if (Length(LProposal.Grid.BackingBreaks) = 0) or
               (Length(LProposal.Grid.LowBandLevels) = 0) or
               (Length(LProposal.Grid.WeakLowBand) = 0) or
               (Length(LProposal.Grid.ChordAttacks) = 0) or
               (Length(LProposal.Grid.ChordReleases) = 0) then
              MeasureBackingPerformance(LClip, LProposal.Grid, AProgress)
            else if Length(LProposal.Grid.HatDecays) = 0 then
              LProposal.Grid.HatDecays := MeasureHatDecays(LClip, LProposal.Grid, AProgress);
            if Length(LProposal.Grid.LeadConnections) = 0 then
              LProposal.Grid.LeadConnections := MeasureLeadConnections(LClip, LProposal.Grid, AProgress);
            if Length(LProposal.Grid.LeadPairs) = 0 then
              LProposal.Grid.LeadPairs := MeasureLeadPairs(LClip,
                LProposal.Grid.CellOffsets, LProposal.Grid.BackingBreaks, AProgress);
            if Length(LProposal.Grid.ReplyLinks) = 0 then
              LProposal.Grid.ReplyLinks := MeasureReplyLinks(LClip,
                LProposal.Grid.CellOffsets, LProposal.Grid.BackingBreaks, AProgress);
            SaveLeadGesturesCache(LProposal.Grid);
          end;
          if not LTempoValid then
          begin
            AWindowRms := ComputeClipRms(LClip);
            EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, AWindowTempoConf);
            if LExpectedBars > 0 then
              ABarTempos := MeasureBarTempoObservations(LClip, LProposal.Grid.TempoMicroseconds, LExpectedBars)
            else
              ABarTempos := nil;
          end;
          if not LFxValid then
          begin
            if LExpectedBars > 0 then
              ABarFx := MeasureBarFxObservations(LClip, LProposal.Grid.TempoMicroseconds,
                LExpectedBars, AProfile.EchoDelayBeatRatio)
            else
              ABarFx := nil;
          end;
          if (not LTempoValid) or (not LFxValid) then
            SaveBarTempoCache(ABarTempos, ABarFx, LProposal.Grid.TempoMicroseconds, AWindowRms, AWindowTempoConf);
        finally
          LClip.Free;
        end;
      end;
      if Length(LProposal.Grid.CellOffsets) = Length(LProposal.Grid.Frames) + 1 then
      begin
        Inc(AStats.CacheHits);
        Exit(LProposal);
      end;
    end;
    Inc(AStats.RejectedCaches);
  end;
  ReportWork(AProgress, 'playlist_measure_window', wuFrames, 0, AFrames);
  LClip := AReader.ReadClip(AStart, AFrames, AProgress);
  LHarmClip := nil;
  LPercClip := nil;
  try
    Need(LClip.FrameCount = AFrames, 'Selected music ended before its saved source extent');
    AWindowRms := ComputeClipRms(LClip);
    LMeasured := MeasureMusicalObservationsWithClips(LClip, AVocalMode, LHarmClip, LPercClip, AProgress);
    LBestChannel := 0;
    LScore := -1;
    for I := 0 to High(LMeasured.ChannelBeats) do
    begin
      if (Length(LMeasured.ChannelBeats[I].Grid.Candidates) > 0) and
        (LMeasured.ChannelBeats[I].Grid.Candidates[0].Score > LScore) then
      begin
        LScore := LMeasured.ChannelBeats[I].Grid.Candidates[0].Score;
        LBestChannel := I;
      end;
    end;
    if (LScore >= 0) and (LBestChannel <= High(LMeasured.ChannelBeats)) and
       (Length(LMeasured.ChannelBeats[LBestChannel].Grid.Candidates) > 0) then
    begin
      SetLength(LCandBpms, Length(LMeasured.ChannelBeats[LBestChannel].Grid.Candidates));
      SetLength(LCandScores, Length(LMeasured.ChannelBeats[LBestChannel].Grid.Candidates));
      for I := 0 to High(LCandBpms) do
      begin
        LCandBpms[I] := LMeasured.ChannelBeats[LBestChannel].Grid.Candidates[I].Bpm;
        LCandScores[I] := LMeasured.ChannelBeats[LBestChannel].Grid.Candidates[I].Score;
      end;
    end;
    LConsensusBpm := EstimateWindowTempoConsensusBpm(LClip, LCandBpms, LCandScores, AWindowTempoConf);
    if LClampedForcedTempo > 0 then
    begin
      LTempo := LClampedForcedTempo;
      AProfile := MeasureAcousticProfileSeparated(LClip, LHarmClip, LPercClip, LTempo, AProgress);
    end
    else
    begin
      LTempo := Round(60000000 / Max(40.0, Min(240.0, LConsensusBpm)));
      AProfile := MeasureAcousticProfileSeparated(LClip, LHarmClip, LPercClip, LTempo, AProgress);
      { Universal 2:1 octave & 3:2 compound-triplet tempo disambiguation }
      if ResolveHarmonicTempoFold(LClip, LHarmClip, LPercClip, LTempo, AProfile, AProgress) then
        LConsensusBpm := 60000000.0 / Max(1, LTempo);
    end;
    LProposal := Default(TBoundMusicalProposal);
    LProposal.SourceSha256 := AHash;
    LProposal.StartFrame := AStart;
    LProposal.Grid := ProposeMusicalGrid(LMeasured, AReader.SampleRate,
      AFrames, LTempo, LBestChannel, AProgress);
    MeasureBackingPerformance(LClip, LProposal.Grid, AProgress);
    LProposal.Grid.LeadConnections := MeasureLeadConnections(LClip, LProposal.Grid, AProgress);
    LProposal.Grid.LeadPairs := MeasureLeadPairs(LClip,
      LProposal.Grid.CellOffsets, LProposal.Grid.BackingBreaks, AProgress);
    LProposal.Grid.ReplyLinks := MeasureReplyLinks(LClip,
      LProposal.Grid.CellOffsets, LProposal.Grid.BackingBreaks, AProgress);
    LExpectedBars := Length(LProposal.Grid.Frames) div 8;
    if LExpectedBars > 0 then
    begin
      ABarTempos := MeasureBarTempoObservations(LClip, LProposal.Grid.TempoMicroseconds, LExpectedBars);
      ABarFx := MeasureBarFxObservations(LClip, LProposal.Grid.TempoMicroseconds,
        LExpectedBars, AProfile.EchoDelayBeatRatio);
    end;
  finally
    LPercClip.Free;
    LHarmClip.Free;
    LClip.Free;
  end;
  LBytes := EncodeMusicalProposal(LProposal, AProgress);
  Need(ForceDirectories(NativeFilePath(ACacheDirectory)), 'Cannot create the private musical analysis cache');
  ReplaceStudioBinary(LPath, LBytes);
  SaveProfileCache(AProfile);
  SaveBarTempoCache(ABarTempos, ABarFx, LProposal.Grid.TempoMicroseconds, AWindowRms, AWindowTempoConf);
  SaveLeadGesturesCache(LProposal.Grid);
  Inc(AStats.MeasuredWindows);
  ReportWork(AProgress, 'playlist_measure_window', wuFrames, AFrames, AFrames);
  Result := LProposal;
end;

function LearnStudioPlaylist(const ACatalogRoot, ALibraryRoot, ACacheRoot,
  AJobId: String; const APlaylist: TJSONObject; out AReceipt: TJSONObject;
  const AProgress: TWorkProgressCallback;
  const ALibraryProgress: TStudioLibraryProgress;
  const AVocalMode: TVocalSeparationMode;
  const APassage: PPassageSelection): TMusicalCorpus;
var
  LPlaylist: TJSONObject;
  LItems: TJSONArray;
  LParents, LGrouped: TJSONArray;
  LParent, LSavedClip, LPhysical: TJSONObject;
  LParentFrames, LParentOffset, LTargetFrame: Int64;
  LParentIndex, LTargetCount: Integer;
  LItem: TJSONObject;
  LSourceMetadata: TJSONObject;
  LClipRow: TJSONObject;
  LRows: TJSONArray;
  LProviderWindows: TJSONArray;
  LProviderWindow, LProposalTotals: TJSONObject;
  LCells: TJSONArray;
  LRow: TJSONObject;
  LReceipt: TJSONObject;
  LReference: TJSONObject;
  LSources: TMusicalCorpusSources;
  LSelections: TMusicalCorpusSelections;
  LRuns: TMusicalCorpusRuns;
  LCoverage: TMusicalCorpusCoverages;
  LStats: array of TSourceMeasurement;
  LTargets: TFramePositions;
  LInput: TFileStream;
  LReader: TWaveFrameReader;
  LClock: TTempoMap;
  LBound: TBoundMusicalProposal;
  LWinProfile, LBlendedProfile: TAcousticProfile;
  LWinBarTempos: TBarTempoObservations;
  LWinBarFx: TBarFxObservations;
  LRunProfiles: TAcousticProfiles;
  LRunBarTempos: array of TBarTempoObservations;
  LRunBarFx: array of TBarFxObservations;
  LRunWeights: array of Double;
  LRunTempoUs: TStyleIntegerArray;
  LSegIds: TStyleIntegerArray;
  LSegMedTempoUs: TStyleIntegerArray;
  LSegMedRms: TStyleDoubleArray;
  LSegId: Integer;
  LRunRms: array of Double;
  LEntryWindows: array of TEntryWindow;
  LRunProd: array of TLearnedProductionCorpus;
  LRunMotifs: array of TLearnedMotifBank;
  LRunVocalMotifs: array of TLearnedMotifBank;
  LVocalPresSum, LVocalPresW: Double;
  LVocalMonoAny: Boolean;
  LRunSourceIdx: array of Integer;
  LSrcRmsBuf: array of Double;
  LSrcMedRms: array of Double;
  LSrcRmsCnt: Integer;
  LWinRelEnergy, LTmpRms: Double;
  LSourceWindows: array of TCollectedSourceWindow;
  LRegridStats: TSourceMeasurement;
  LLearnedStyle: TLearnedStyleGraph;
  LRunLabel, LWindowId: String;
  LBlock: TProposedMusicalBlock;
  LMask: TMusicalProposalFlags;
  LCandidate: TMusicalCorpus;
  LCacheBase: String;
  LHash: String;
  LSourceCache: String;
  LSelectedFrames: Int64;
  LSelectionTotal: Int64;
  LSelectionBefore: Int64;
  LBefore: Int64;
  LPosition: Int64;
  LRemaining: Int64;
  LWindowEnd: Int64;
  LWinSelStart: Int64;
  LWinSelEnd: Int64;
  LUsedFrame: Int64;
  LTotalSourceBytes: Int64;
  LTempoTotal: Double;
  LSourceVotes: TTempoWindowVotes;
  LProviderVotes: TTempoWindowVotes;
  LWinRms, LWinTempoConf, LRegridRms, LRegridConf: Double;
  LPeakSourceRms: Double;
  LTempoDiff, LAvgBarConf, LTempoRatio: Double;
  I: Integer;
  J: Integer;
  K: Integer;
  R: Integer;
  W, LMainValidBars, LActiveWinCount, LConsensusTempoUs, LDownbeatShift: Integer;
  LTargetsInActive, LLoudestWin: Integer;
  LStartSelection: Integer;
  LSlots: Integer;
  LTarget: Integer;
  LFrames: Integer;
  LWindowLimit: Integer;
  LCell: Integer;
  LAdmitted: Integer;
  LExcludedItems: Integer;
  LHasSelection: Boolean;
  LExcludedRows: TJSONArray;
  LTaught: TJSONArray;
  LProviderNames: TLayerModelTexts;
  procedure ResolveItems;
  var P, C: Integer; LOriginal, LRange, LNew: TJSONObject; LOffset: Int64;
  begin
    for P := 0 to LParents.Count - 1 do
    begin
      LOriginal := LParents.Objects[P];
      LOffset := 0;
      if LOriginal.Strings['extent'] = 'whole' then
      begin
        LNew := TJSONObject(LOriginal.Clone);
        LItems.Add(LNew);
        LNew.Add('parent_index', P);
        LNew.Add('original_start_frame', Int64(0));
        LNew.Add('selection_offset', Int64(0));
      end
      else for C := 0 to LOriginal.Arrays['clips'].Count - 1 do
      begin
        LRange := LOriginal.Arrays['clips'].Objects[C];
        if not LRange.Booleans['included'] then Continue;
        LSavedClip := ReadStudioClip(ACatalogRoot, StudioClipIdentity(LOriginal, LRange));
        if LSavedClip = nil then
          LSavedClip := PrepareStudioClip(ACatalogRoot, ALibraryRoot,
            AJobId + '-clip-' + IntToStr(P) + '-' + IntToStr(C), LOriginal, LRange, AProgress);
        LNew := TJSONObject.Create;
        LItems.Add(LNew);
        LNew.Add('clip_receipt', LSavedClip);
        LSavedClip := nil;
        LNew.Add('kind', 'saved_clip');
        LNew.Add('extent', 'whole');
        LNew.Add('title', LOriginal.Strings['title']);
        LNew.Add('sample_rate', LOriginal.Integers['sample_rate']);
        LNew.Add('frame_count', LRange.Int64s['end_frame'] - LRange.Int64s['start_frame']);
        LNew.Add('influence', LOriginal.Integers['influence']);
        if LRange.Find('classifications') <> nil then
          LNew.Add('classifications', LRange.Find('classifications').Clone);
        LNew.Add('parent_index', P);
        LNew.Add('original_start_frame', LRange.Int64s['start_frame']);
        LNew.Add('selection_offset', LOffset);
        Inc(LOffset, LNew.Int64s['frame_count']);
      end;
    end;
    Need(LItems.Count <= MaximumMusicalCorpusSources, 'Use at most64 included tracks/clips');
  end;
  { Count each independent provider window once, regardless of weight or
    tempo. These are proposed notes, including holds, not isolated stems.
    The corpus token stream may contain drum candidates that the local
    production learner deliberately excludes from the groove. }
  procedure RecordActivity(const AGrid: TProposedMusicalGrid; const AWindow: TJSONObject;
    const AKitEligible: Boolean);
  var
    Summary, RolesObj, TotalRolesObj, RoleObj, TotRoleObj: TJSONObject;
    Cell, K, Silent, Missing, Periodic, Spectral, MovingEstimate, Joint, Aligned, Trio, Hits: Integer;
    Frame: TChordFrame;
    Stage: TSourceActivityStage;
    Role: TSourceActivityRole;
    RoleKey: String;
    function Sounds(const RoleIdx: Integer): Boolean;
    begin
      Result := (RoleIdx < Length(Frame)) and (Frame[RoleIdx].Action <> caRest) and
        (Length(Frame[RoleIdx].Tones) > 0);
    end;
    procedure Tally(const Key: String; const Value: Integer);
    begin
      Summary.Add(Key, Value);
      LProposalTotals.Int64s[Key] := LProposalTotals.Get(Key, Int64(0)) + Value;
    end;
    procedure AddRoleTally(const AWinObj, ATotObj: TJSONObject; const AKey: String; const AVal: Int64);
    begin
      AWinObj.Add(AKey, AVal);
      ATotObj.Int64s[AKey] := ATotObj.Get(AKey, Int64(0)) + AVal;
    end;
  begin
    Summary := TJSONObject.Create;
    AWindow.Add('source_activity', Summary);
    Silent := 0;
    Missing := 0;
    Periodic := 0;
    Spectral := 0;
    MovingEstimate := 0;
    Joint := 0;
    Aligned := 0;
    Trio := 0;
    Hits := 0;
    for Cell := 0 to High(AGrid.Frames) do
    begin
      if Cell < Length(AGrid.Drums) then
        for K := 0 to 2 do if AGrid.Drums[Cell][K] > 0 then Inc(Hits);
      if not AGrid.Known[Cell] then
      begin
        Inc(Missing);
        Continue;
      end;
      case AGrid.PitchOrigins[Cell] of
        mppSilence: begin Inc(Silent); Continue end;
        mppPeriodic: Inc(Periodic);
        mppSpectral: Inc(Spectral);
        mppMovingEstimate: Inc(MovingEstimate);
      else
        Inc(Missing);
        Continue;
      end;
      Frame := AGrid.Frames[Cell];
      if Sounds(0) and Sounds(1) then
      begin
        Inc(Joint);
        if Sounds(2) then Inc(Trio);
        for K := 0 to High(Frame[1].Tones) do
          if (Frame[0].Tones[0].Pitch mod 12) = (Frame[1].Tones[K].Pitch mod 12) then
          begin
            Inc(Aligned);
            Break;
          end;
      end;

    end;
    Tally('cells', Length(AGrid.Frames));
    Tally('unknown', Missing);
    Tally('silence', Silent);
    Tally('periodic', Periodic);
    Tally('spectral', Spectral);
    Tally('moving_estimate', MovingEstimate);
    Tally('bass_with_chord', Joint);
    Tally('bass_in_chord', Aligned);
    Tally('three_voices', Trio);
    Tally('drum_candidates', Hits);
    Tally('kit_eligible_candidates', Hits * Ord(AKitEligible));
    Summary.Add('kit_eligible', AKitEligible);
    LProposalTotals.Integers['kit_windows'] := LProposalTotals.Get('kit_windows', 0) + Ord(AKitEligible);
    LProposalTotals.Integers['windows'] := LProviderWindows.Count;

    { Additive per-role proposal evidence counts (NS-3_source-activity_01) }
    Stage := AnalyzeProposalGridActivity(AGrid, saoRecordedRuntime, False, AKitEligible);
    RolesObj := TJSONObject.Create;
    Summary.Add('roles', RolesObj);
    if (LProposalTotals.Find('roles') = nil) or not (LProposalTotals.Find('roles') is TJSONObject) then
    begin
      TotalRolesObj := TJSONObject.Create;
      LProposalTotals.Add('roles', TotalRolesObj);
    end
    else
      TotalRolesObj := LProposalTotals.Objects['roles'];
    for Role := Low(TSourceActivityRole) to High(TSourceActivityRole) do
    begin
      RoleKey := SourceActivityRoleKey(Role);
      RoleObj := TJSONObject.Create;
      RolesObj.Add(RoleKey, RoleObj);
      if (TotalRolesObj.Find(RoleKey) = nil) or not (TotalRolesObj.Find(RoleKey) is TJSONObject) then
      begin
        TotRoleObj := TJSONObject.Create;
        TotalRolesObj.Add(RoleKey, TotRoleObj);
      end
      else
        TotRoleObj := TotalRolesObj.Objects[RoleKey];
      AddRoleTally(RoleObj, TotRoleObj, 'measured_attack', Stage.Roles[Role].AttackCells);
      AddRoleTally(RoleObj, TotRoleObj, 'measured_hold', Stage.Roles[Role].HoldCells);
      AddRoleTally(RoleObj, TotRoleObj, 'measured_rest', Stage.Roles[Role].RestCells);
      AddRoleTally(RoleObj, TotRoleObj, 'weak_uncertain', Stage.Roles[Role].WeakUncertainCells);
      AddRoleTally(RoleObj, TotRoleObj, 'unknown_missing', Stage.Roles[Role].UnknownMissingCells);
      AddRoleTally(RoleObj, TotRoleObj, 'unrecorded', Stage.Roles[Role].UnrecordedCells);
      AddRoleTally(RoleObj, TotRoleObj, 'emitted_attack', Stage.Roles[Role].EmittedAttackCells);
      AddRoleTally(RoleObj, TotRoleObj, 'emitted_hold', Stage.Roles[Role].EmittedHoldCells);
      AddRoleTally(RoleObj, TotRoleObj, 'periodic_pitch_cells', Stage.Roles[Role].PeriodicPitchCells);
      AddRoleTally(RoleObj, TotRoleObj, 'spectral_pitch_cells', Stage.Roles[Role].SpectralPitchCells);
      AddRoleTally(RoleObj, TotRoleObj, 'moving_estimate_pitch_cells', Stage.Roles[Role].MovingEstimatePitchCells);
      AddRoleTally(RoleObj, TotRoleObj, 'silent_mix_cells', Stage.Roles[Role].SilentMixCells);
    end;
  end;
  function ItemFrames(const AItem: TJSONObject): Int64;
  var
    LIndex: Integer;
    LClip: TJSONObject;
  begin
    Result := 0;
    if AItem.Strings['extent'] = 'whole' then Exit(AItem.Int64s['frame_count']);
    for LIndex := 0 to AItem.Arrays['clips'].Count - 1 do
    begin
      LClip := AItem.Arrays['clips'].Objects[LIndex];
      if LClip.Booleans['included'] then
        Inc(Result, LClip.Int64s['end_frame'] - LClip.Int64s['start_frame']);
    end;
  end;
  function Milliseconds(const AFrames: Int64; const ARate: Integer): Int64;
  begin
    Result := (AFrames div ARate) * 1000 + (AFrames mod ARate) * 1000 div ARate;
  end;
  procedure AddSelection(const ASource: Integer; const AStart, AEnd: Int64;
    const AClassifications: TMusicClassifications);
  var LAt: Integer;
  begin
    LAt := Length(LSelections);
    Need(LAt < MaximumMusicalCorpusSelections, 'Playlist contains more than64 included ranges');
    SetLength(LSelections, LAt + 1);
    LSelections[LAt].SourceIndex := ASource;
    LSelections[LAt].StartFrame := AStart;
    LSelections[LAt].EndFrame := AEnd;
    LSelections[LAt].Classifications := Copy(AClassifications);
  end;
begin
  LPlaylist := CanonicalStudioPlaylist(APlaylist);
  LItems := TJSONArray.Create;
  LSavedClip := nil;
  LReceipt := nil;
  LCandidate := nil;
  LInput := nil;
  LReader := nil;
  LSourceMetadata := nil;
  LSelections := nil;
  LRuns := nil;
  LRunProfiles := nil;
  LRunBarTempos := nil;
  LRunBarFx := nil;
  LRunWeights := nil;
  LExcludedRows := nil;
  try
    LParents := LPlaylist.Arrays['items'];
    LExcludedItems := 0;
    LExcludedRows := TJSONArray.Create;
    { keep excluded choices in the immutable playlist, but do not
      prepare/hash a recording with no included whole track or clip. }
    for I := LParents.Count - 1 downto 0 do
    begin
      LHasSelection := StudioPlaylistItemIncluded(LParents.Objects[I]);
      if not LHasSelection then
      begin
        LExcludedRows.Add(TJSONObject.Create(['title', LParents.Objects[I].Strings['title'],
          'frame_count', LParents.Objects[I].Int64s['frame_count'],
          'sample_rate', LParents.Objects[I].Integers['sample_rate'],
          'reason', 'not_in_teaching_selection']));
        LParents.Delete(I);
        Inc(LExcludedItems);
      end;
    end;
    Need(LParents.Count > 0, 'Select a whole track or clip before generating');
    ResolveItems;
    LSelectionTotal := 0;
    LSelectionBefore := 0;
    for I := 0 to LItems.Count - 1 do
      Inc(LSelectionTotal, Milliseconds(ItemFrames(LItems.Objects[I]),
        LItems.Objects[I].Integers['sample_rate']));
    Need(LSelectionTotal > 0, 'Select at least one millisecond of music');
    ReportWork(AProgress, 'playlist_selection_progress', wuMilliseconds, 0, LSelectionTotal);
    Need(ACacheRoot <> '', 'The host musical cache directory is missing');
    LCacheBase := IncludeTrailingPathDelimiter(ExpandFileName(ACacheRoot)) +
      Copy(StudioTextHash(IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot))), 1, 16);
    SetLength(LSources, LItems.Count);
    SetLength(LStats, LItems.Count);
    LReceipt := TJSONObject.Create;
    LReceipt.Add('format', 'pythian.studio.playlist.learning.v1');
    LReceipt.Add('policy', StudioPlaylistLearningPolicy);
    LReceipt.Add('proposal_policy', MusicalProposalPolicy);
    LReceipt.Add('analysis_policy', StudioPlaylistAnalysisPolicy);
    LReceipt.Add('experimental', True);
    LReceipt.Add('excluded_playlist_item_count', LExcludedItems);
    LReceipt.Add('excluded_sources', LExcludedRows);
    LExcludedRows := nil;
    if LPlaylist.Find('learning_label') <> nil then
      LReceipt.Add('classification_selection', TJSONObject.Create([
        'label', LPlaylist.Strings['learning_label'], 'policy', MusicalClassificationPolicy,
        'effect', 'Select teaching recordings/clips; no genre or instrument inference']));
    LReceipt.Add('model_cell_budget', StudioPlaylistModelCells);
    LReceipt.Add('musical_block_cells', StudioPlaylistBlockCells);
    LReceipt.Add('tempo_policy', 'Tempo votes use window duration and confidence. Playlist votes include source influence. Outliers may be re-gridded before beat alignment. Fallback is 120 BPM.');
    LRows := TJSONArray.Create;
    LReceipt.Add('audio_sources', LRows);
    LReceipt.Add('source_clock_policy', 'Actual independent audio hashes and local clocks; parent ranges retained separately');
    LProviderWindows := TJSONArray.Create;
    LReceipt.Add('provider_windows', LProviderWindows);
    LProposalTotals := TJSONObject.Create;
    LReceipt.Add('source_activity', LProposalTotals);
    LSlots := Max(1, StudioPlaylistModelCells div StudioPlaylistBlockCells div LParents.Count);
    LTotalSourceBytes := 0;
    for I := 0 to LItems.Count - 1 do
    begin
      ReportWork(AProgress, 'playlist_prepare_music', wuItems, I, LItems.Count);
      LItem := LItems.Objects[I];
      LParentIndex := LItem.Integers['parent_index'];
      LParent := LParents.Objects[LParentIndex];
      LParentFrames := ItemFrames(LParent);
      LParentOffset := LItem.Int64s['selection_offset'];
      if LItem.Strings['kind'] = 'saved_clip' then
      begin
        LHash := LItem.Objects['clip_receipt'].Objects['audio'].Strings['sha256'];
        LSources[I].OriginIdentity := LItem.Objects['clip_receipt'].Strings['clip_id'];
      end
      else LHash := SourceHash(ACatalogRoot, ALibraryRoot, AJobId, LItem, I, ALibraryProgress);
      for J := 0 to I - 1 do
      begin
        Need((LHash <> LSources[J].Sha256) or
          ((LSources[I].OriginIdentity <> '') and (LSources[J].OriginIdentity <> '') and
          (LSources[I].OriginIdentity <> LSources[J].OriginIdentity)),
          'Two included tracks/clips contain identical audio. Remove one duplicate and generate again.');
      end;
      LSources[I].Sha256 := LHash;
      FreeAndNil(LSourceMetadata);
      if LItem.Strings['kind'] = 'saved_clip' then
        LSourceMetadata := TJSONObject(LItem.Objects['clip_receipt'].Objects['parent_metadata'].Clone)
      else LSourceMetadata := ReadStudioSourceMetadata(ACatalogRoot, LHash);
      LSources[I].GroupId := LSourceMetadata.Strings['source_group'];
      LSources[I].SampleRate := LItem.Integers['sample_rate'];
      LSources[I].FrameCount := LItem.Int64s['frame_count'];
      LSources[I].TrainingWeight := LItem.Integers['influence'];
      LSources[I].Classifications := StudioMusicClassifications(LItem);
      LStartSelection := Length(LSelections);
      if LItem.Strings['extent'] = 'whole' then
        AddSelection(I, 0, LSources[I].FrameCount, LSources[I].Classifications)
      else
      begin
        for J := 0 to LItem.Arrays['clips'].Count - 1 do
        begin
          LClipRow := LItem.Arrays['clips'].Objects[J];
          if LClipRow.Booleans['included'] then
            AddSelection(I, LClipRow.Int64s['start_frame'], LClipRow.Int64s['end_frame'],
              StudioMusicClassifications(LClipRow));
        end;
      end;
      LSelectedFrames := ItemFrames(LItem);
      LRow := TJSONObject.Create;
      LRow.Add('playlist_item', LParent.Clone);
      LRow.Add('parent_index', LParentIndex);
      LRow.Add('original_start_frame', LItem.Int64s['original_start_frame']);
      if LItem.Find('clip_receipt') <> nil then
        LRow.Add('clip_receipt', LItem.Find('clip_receipt').Clone);
      LRow.Add('source_sha256', LHash);
      LRow.Add('source_metadata', LSourceMetadata.Clone);
      LRow.Add('source_origin', LSources[I].OriginIdentity);
      LRow.Add('influence', LSources[I].TrainingWeight);
      LRow.Add('sample_rate', LSources[I].SampleRate);
      LRow.Add('included_frames', LSelectedFrames);
      LRow.Add('excluded_frames', LSources[I].FrameCount - LSelectedFrames);
      LRows.Add(LRow);
      if LSelectedFrames = 0 then Continue;
      if LItem.Strings['kind'] = 'saved_clip' then
      begin
        LInput := OpenStudioClip(ACatalogRoot, LItem.Objects['clip_receipt'].Strings['clip_id'],
          LHash, LSavedClip, AProgress);
        FreeAndNil(LSavedClip);
      end
      else LInput := OpenStudioSourceAudio(ACatalogRoot, LHash);
      try
        if LItem.Strings['kind'] <> 'saved_clip' then
          ReportWork(AProgress, 'playlist_verify_recording', wuBytes, 0, LInput.Size, I);
        Need(LInput.Size <= MaximumLibrarySourceBytes, 'Recording exceeds the source byte limit');
        Need(LTotalSourceBytes <= MaximumStudioJobSourceBytes - LInput.Size,
          'Selected recordings exceed the total original byte limit');
        Inc(LTotalSourceBytes, LInput.Size);
        LInput.Position := 0;
        if LItem.Strings['kind'] <> 'saved_clip' then
          Need(Sha256Stream(LInput, LInput.Size, AProgress) = LHash,
            'Saved recording bytes differ; refresh the library before generating');
        LRow.Add('audio_bytes_verified', LInput.Size);
        if LItem.Strings['kind'] <> 'saved_clip' then
          LRow.Add('original_bytes_verified', LInput.Size);
        LInput.Position := 0;
        LReader := TWaveFrameReader.Create(LInput);
        try
          Need((LReader.SampleRate = LSources[I].SampleRate) and
            (LReader.FrameCount = LSources[I].FrameCount), 'Recording differs from its playlist clock');
          SetLength(LTargets, LSlots);
          LTargetCount := 0;
          for J := 0 to LSlots - 1 do
          begin
            LTargetFrame := (LParentFrames * (2 * J + 1)) div (2 * LSlots);
            if (LTargetFrame >= LParentOffset) and
              (LTargetFrame < LParentOffset + LSelectedFrames) then
            begin
              LTargets[LTargetCount] := LTargetFrame - LParentOffset;
              Inc(LTargetCount);
            end;
          end;
          SetLength(LTargets, LTargetCount);
          LBefore := 0;
          LTarget := 0;
          LWindowLimit := Min(MaximumMusicalObservationFrames,
            LReader.SampleRate * MusicalObservationSeconds);
          LSourceCache := LCacheBase + PathDelim + LHash;
          LSourceWindows := nil;

          { Pass 1 (Measure/Collect): measure or load every bounded window of
            this source while preserving full analyzed_frames and monotonic
            selection progress across all windows. }
          for J := LStartSelection to High(LSelections) do
          begin
            LPosition := LSelections[J].StartFrame;
            while LPosition < LSelections[J].EndFrame do
            begin
              ReportWork(AProgress, 'playlist_analyze_music', wuFrames,
                LStats[I].AnalyzedFrames, LSelectedFrames, I);
              LRemaining := LSelections[J].EndFrame - LPosition;
              { Every possible 40..240 BPM clock needs at most 0.75s per eighth.
                Keep a final short remainder in a complete observation window. }
              if LRemaining < (Int64(LReader.SampleRate) * 3 + 3) div 4 then Break;
              LFrames := Min(LWindowLimit, LRemaining);
              if (LRemaining > LWindowLimit) and
                (LRemaining - LWindowLimit < (Int64(LReader.SampleRate) * 3 + 3) div 4) then
                LFrames := LRemaining - (Int64(LReader.SampleRate) * 3 + 3) div 4;
              LWindowEnd := LPosition + LFrames;
              LBound := CachedWindow(LSourceCache, LHash, LReader, LPosition, LFrames,
                LStats[I], LWinProfile, LWinBarTempos, LWinBarFx, LWinRms, LWinTempoConf, AProgress, 0, AVocalMode);
              Inc(LStats[I].Windows);
              Inc(LStats[I].AnalyzedFrames, LFrames);
              ReportWork(AProgress, 'playlist_selection_progress', wuMilliseconds,
                LSelectionBefore + Milliseconds(LStats[I].AnalyzedFrames,
                  LSources[I].SampleRate), LSelectionTotal, I + 1);
              W := Length(LSourceWindows);
              SetLength(LSourceWindows, W + 1);
              LSourceWindows[W].SelectionIndex := J;
              LSourceWindows[W].SelectionBefore := LBefore;
              LSourceWindows[W].StartFrame := LPosition;
              LSourceWindows[W].EndFrame := LWindowEnd;
              LSourceWindows[W].Frames := LFrames;
              LSourceWindows[W].Bound := LBound;
              LSourceWindows[W].Profile := LWinProfile;
              LSourceWindows[W].BarTempos := LWinBarTempos;
              LSourceWindows[W].BarFx := LWinBarFx;
              LSourceWindows[W].WindowRms := LWinRms;
              LSourceWindows[W].WindowTempoConf := LWinTempoConf;
              LSourceWindows[W].MeasuredTempoUs := LBound.Grid.TempoMicroseconds;
              LSourceWindows[W].ValidBars := CountValidGridBars(LBound.Grid);
              LSourceWindows[W].ExcludedTail := False;
              LPosition := LWindowEnd;
            end;
            Inc(LBefore, LSelections[J].EndFrame - LSelections[J].StartFrame);
          end;

          { Quiet / Tiny Tail Exclusion (multi-window clips only):
            When a source has >= 2 windows and non-tail main windows supply
            >= 8 valid bars, exclude quiet (< -14 dB below peak window RMS) or
            tiny (< 3 valid bars) windows from profile/tempo/corpus learning
            while preserving them honestly in analyzed_frames. }
          if Length(LSourceWindows) >= 2 then
          begin
            LPeakSourceRms := 0.0;
            for W := 0 to High(LSourceWindows) do
              if LSourceWindows[W].WindowRms > LPeakSourceRms then
                LPeakSourceRms := LSourceWindows[W].WindowRms;
            LMainValidBars := 0;
            for W := 0 to High(LSourceWindows) do
            begin
              if not (((LPeakSourceRms > 1E-6) and
                       (LSourceWindows[W].WindowRms < 0.20 * LPeakSourceRms)) or
                      (LSourceWindows[W].ValidBars < 3)) then
                Inc(LMainValidBars, LSourceWindows[W].ValidBars);
            end;
            if LMainValidBars >= 8 then
            begin
              for W := 0 to High(LSourceWindows) do
                LSourceWindows[W].ExcludedTail :=
                  ((LPeakSourceRms > 1E-6) and
                   (LSourceWindows[W].WindowRms < 0.20 * LPeakSourceRms)) or
                  (LSourceWindows[W].ValidBars < 3);
            end;
          end;

          { Cross-Window Consensus Tempo Re-Gridding:
            Compute dominant-cluster consensus tempo (+/-7%) across non-excluded
            windows of this source. Re-grid any outlier window (> 12% off consensus
            with low bar confidence or near a harmonic/subharmonic multiple) locked
            to the source consensus clock so all windows share one musical grid. }
          LActiveWinCount := 0;
          for W := 0 to High(LSourceWindows) do
            if not LSourceWindows[W].ExcludedTail then Inc(LActiveWinCount);
          if LActiveWinCount >= 2 then
          begin
            { Valid bar counts favor fast clocks in equally long windows.
              Only represented time and measured confidence vote here. }
            SetLength(LSourceVotes, LActiveWinCount);
            K := 0;
            for W := 0 to High(LSourceWindows) do
            begin
              if LSourceWindows[W].ExcludedTail then
              begin
                Continue;
              end;
              LSourceVotes[K].MicrosecondsPerQuarter := LSourceWindows[W].MeasuredTempoUs;
              LSourceVotes[K].Seconds := LSourceWindows[W].Frames / LReader.SampleRate;
              LSourceVotes[K].Confidence := LSourceWindows[W].WindowTempoConf;
              LSourceVotes[K].Influence := 1;
              Inc(K);
            end;
            LConsensusTempoUs := ConsensusTempoMicroseconds(LSourceVotes);
            if LConsensusTempoUs > 0 then
            begin
              LConsensusTempoUs := Max(250000, Min(1500000, LConsensusTempoUs));
              for W := 0 to High(LSourceWindows) do
              begin
                if LSourceWindows[W].ExcludedTail then Continue;
                LTempoDiff := Abs(ToFloat64(LSourceWindows[W].Bound.Grid.TempoMicroseconds) -
                  ToFloat64(LConsensusTempoUs)) / Max(1.0, ToFloat64(LConsensusTempoUs));
                if LTempoDiff > 0.12 then
                begin
                  if Length(LSourceWindows[W].BarTempos) > 0 then
                  begin
                    LAvgBarConf := 0.0;
                    for K := 0 to High(LSourceWindows[W].BarTempos) do
                      LAvgBarConf := LAvgBarConf + LSourceWindows[W].BarTempos[K].Confidence;
                    LAvgBarConf := LAvgBarConf / Length(LSourceWindows[W].BarTempos);
                  end
                  else
                    LAvgBarConf := LSourceWindows[W].WindowTempoConf;
                  LTempoRatio := ToFloat64(LConsensusTempoUs) /
                    Max(1.0, ToFloat64(LSourceWindows[W].Bound.Grid.TempoMicroseconds));
                  if (LAvgBarConf < 0.25) or IsNearHarmonicRatio(LTempoRatio) then
                  begin
                    LRegridStats := Default(TSourceMeasurement);
                    LSourceWindows[W].Bound := CachedWindow(LSourceCache, LHash, LReader,
                      LSourceWindows[W].StartFrame, LSourceWindows[W].Frames,
                      LRegridStats, LSourceWindows[W].Profile, LSourceWindows[W].BarTempos,
                      LSourceWindows[W].BarFx,
                      LRegridRms, LRegridConf, AProgress, LConsensusTempoUs, AVocalMode);
                    Inc(LStats[I].RejectedCaches, LRegridStats.RejectedCaches);
                    if LRegridRms > 0.0 then
                      LSourceWindows[W].WindowRms := LRegridRms;
                    LSourceWindows[W].WindowTempoConf := LRegridConf;
                    LSourceWindows[W].ValidBars := CountValidGridBars(LSourceWindows[W].Bound.Grid);
                  end;
                end;
              end;
            end;
          end;

          { Guard sparse-slot edge case: if a playlist has very few slots per
            source and every target happened to fall inside excluded quiet windows,
            redirect the first target to the loudest active window midpoint. }
          if (Length(LTargets) > 0) and (LActiveWinCount > 0) then
          begin
            LTargetsInActive := 0;
            LLoudestWin := -1;
            LPeakSourceRms := -1.0;
            for W := 0 to High(LSourceWindows) do
            begin
              if LSourceWindows[W].ExcludedTail then Continue;
              if LSourceWindows[W].WindowRms > LPeakSourceRms then
              begin
                LPeakSourceRms := LSourceWindows[W].WindowRms;
                LLoudestWin := W;
              end;
              LWinSelStart := LSourceWindows[W].SelectionBefore +
                (LSourceWindows[W].StartFrame - LSelections[LSourceWindows[W].SelectionIndex].StartFrame);
              LWinSelEnd := LWinSelStart + LSourceWindows[W].Frames;
              for K := 0 to High(LTargets) do
                if (LTargets[K] >= LWinSelStart) and (LTargets[K] < LWinSelEnd) then
                  Inc(LTargetsInActive);
            end;
            if (LTargetsInActive = 0) and (LLoudestWin >= 0) then
            begin
              LWinSelStart := LSourceWindows[LLoudestWin].SelectionBefore +
                (LSourceWindows[LLoudestWin].StartFrame -
                 LSelections[LSourceWindows[LLoudestWin].SelectionIndex].StartFrame);
              LTargets[0] := LWinSelStart + (LSourceWindows[LLoudestWin].Frames div 2);
            end;
          end;

          { Pass 2 (Beat-1 Aligned Admission): record proposed_frames across all
            windows, exclude quiet/tiny tails from learning, and snap every
            8-cell Graph-1 block onto Beat 1 via ComputeMusicalGridDownbeatShift. }
          for W := 0 to High(LSourceWindows) do
          begin
            LBound := LSourceWindows[W].Bound;
            LWinProfile := LSourceWindows[W].Profile;
            LWinBarTempos := LSourceWindows[W].BarTempos;
            LWinBarFx := LSourceWindows[W].BarFx;
            LPosition := LSourceWindows[W].StartFrame;
            LWindowEnd := LSourceWindows[W].EndFrame;
            LWinSelStart := LSourceWindows[W].SelectionBefore +
              (LPosition - LSelections[LSourceWindows[W].SelectionIndex].StartFrame);
            LWinSelEnd := LWinSelStart + LSourceWindows[W].Frames;
            LClock := TTempoMap.Create(PitchPatternPpq,
              Length(LBound.Grid.Frames) * PitchPatternStepTicks,
              [MakeTempoChange(0, LBound.Grid.TempoMicroseconds)]);
            try
              for K := 0 to High(LBound.Grid.Frames) do
                if LBound.Grid.Known[K] then
                  Inc(LStats[I].ProposedFrames,
                    LClock.FrameAtTick((K + 1) * PitchPatternStepTicks, LReader.SampleRate, frCeiling) -
                    LClock.FrameAtTick(K * PitchPatternStepTicks, LReader.SampleRate, frCeiling));
              if LSourceWindows[W].ExcludedTail then
              begin
                while (LTarget < Length(LTargets)) and (LTargets[LTarget] < LWinSelEnd) do
                  Inc(LTarget);
                Continue;
              end;
              LDownbeatShift := ComputeMusicalGridDownbeatShift(LBound.Grid,
                ProductionKitEligible(LWinProfile));
              LMask := nil;
              SetLength(LMask, Length(LBound.Grid.Frames));
              LAdmitted := 0;
              while (LTarget < Length(LTargets)) and (LTargets[LTarget] < LWinSelEnd) do
              begin
                LUsedFrame := Max(0, LTargets[LTarget] - LWinSelStart);
                LUsedFrame := Min(LUsedFrame,
                  LClock.FrameAtTick(LClock.LengthTicks, LReader.SampleRate) - 1);
                LCell := Min(High(LBound.Grid.Frames),
                  Max(0, LClock.NextGridTick(LUsedFrame, LReader.SampleRate,
                    PitchPatternStepTicks) div PitchPatternStepTicks - 1));
                LBlock := ChooseBeatAlignedBlock(LBound.Grid, LCell,
                  StudioPlaylistBlockCells, LDownbeatShift, LMask, LAdmitted);
                for K := LBlock.FirstCell to LBlock.FirstCell + LBlock.CellCount - 1 do
                  LMask[K] := True;
                Inc(LAdmitted, LBlock.CellCount);
                Inc(LTarget);
              end;
              if LAdmitted > 0 then
              begin
                R := Length(LRuns);
                Need(R < MaximumMusicalCorpusRuns, 'Representative provider window limit exceeded');
                SetLength(LRuns, R + 1);
                LRuns[R].SourceIndex := I;
                LRuns[R].StartFrame := LPosition;
                LRuns[R].Grid := LBound.Grid;
                LRuns[R].Grid.SourceId := LBound.SourceSha256;
                LRuns[R].Grid.SourceOffset := LPosition;
                LRuns[R].AdmittedCells := LMask;
                SetLength(LRunProfiles, R + 1);
                SetLength(LRunBarTempos, R + 1);
                SetLength(LRunBarFx, R + 1);
                SetLength(LRunWeights, R + 1);
                SetLength(LRunRms, R + 1);
                LRunProfiles[R] := LWinProfile;
                LRunBarTempos[R] := LWinBarTempos;
                LRunBarFx[R] := LWinBarFx;
                LRunWeights[R] := LAdmitted * LSources[I].TrainingWeight;
                LRunRms[R] := LSourceWindows[W].WindowRms;
                SetLength(LEntryWindows, R + 1);
                LEntryWindows[R].SourceIndex := LRuns[R].SourceIndex;
                LEntryWindows[R].SampleRate := LReader.SampleRate;
                LEntryWindows[R].Start := LPosition;
                LEntryWindows[R].Frames := LSourceWindows[W].Frames;
                LEntryWindows[R].Rms := LRunRms[R];
                LEntryWindows[R].Weight := LRunWeights[R];
                SetLength(LProviderVotes, R + 1);
                LProviderVotes[R].MicrosecondsPerQuarter := LBound.Grid.TempoMicroseconds;
                LProviderVotes[R].Seconds := LSourceWindows[W].Frames / LReader.SampleRate;
                LProviderVotes[R].Confidence := LSourceWindows[W].WindowTempoConf;
                LProviderVotes[R].Influence := LSources[I].TrainingWeight;
                LProviderWindow := TJSONObject.Create;
                LProviderWindow.Add('measured_tempo_microseconds', LSourceWindows[W].MeasuredTempoUs);
                LProviderWindow.Add('tempo_confidence', LProviderVotes[R].Confidence);
                LProviderWindow.Add('tempo_regridded',
                  LBound.Grid.TempoMicroseconds <> LSourceWindows[W].MeasuredTempoUs);
                LProviderWindow.Add('source_index', I);
                LProviderWindow.Add('parent_index', LParentIndex);
                LProviderWindow.Add('original_start_frame', LItem.Int64s['original_start_frame'] + LPosition);
                LProviderWindow.Add('original_end_frame', LItem.Int64s['original_start_frame'] + LWindowEnd);
                LProviderWindow.Add('start_frame', LPosition);
                LProviderWindow.Add('end_frame', LWindowEnd);
                LProviderWindow.Add('tempo_microseconds', LBound.Grid.TempoMicroseconds);
                LProviderWindow.Add('downbeat_shift', LDownbeatShift);
                LProviderWindow.Add('window_rms', Round(LSourceWindows[W].WindowRms * 1000000.0) / 1000000.0);
                LProviderWindow.Add('proposal_sha256', Sha256Bytes(EncodeMusicalProposal(LBound)));
                LCells := TJSONArray.Create;
                for K := 0 to High(LMask) do
                  if LMask[K] then LCells.Add(K);
                LProviderWindow.Add('admitted_cells', LCells);
                LProviderWindows.Add(LProviderWindow);
                RecordActivity(LBound.Grid, LProviderWindow, ProductionKitEligible(LWinProfile));
                if LReceipt.Find('reference_source') = nil then
                begin
                  LReference := TJSONObject.Create;
                  if LItem.Strings['kind'] = 'saved_clip' then
                  begin
                    LReference.Add('kind', 'saved_clip');
                    LReference.Add('clip_id', LItem.Objects['clip_receipt'].Strings['clip_id']);
                    LReference.Add('parent', LItem.Objects['clip_receipt'].Objects['recipe'].Clone);
                    LReference.Add('original_start_frame', LItem.Int64s['original_start_frame'] + LPosition);
                    LReference.Add('original_end_frame', LItem.Int64s['original_start_frame'] + LWindowEnd);
                  end
                  else LReference.Add('kind', 'catalog');
                  LReference.Add('source_sha256', LHash);
                  LReference.Add('id', LHash);
                  LReference.Add('title', LItem.Strings['title']);
                  LReference.Add('source_group', LSourceMetadata.Strings['source_group']);
                  LReference.Add('clock_id', LSourceMetadata.Strings['clock_id']);
                  LReference.Add('partition', LSourceMetadata.Strings['partition']);
                  LReference.Add('license', LSourceMetadata.Strings['license']);
                  LReference.Add('provenance', LSourceMetadata.Strings['provenance']);
                  LReference.Add('sample_rate', LReader.SampleRate);
                  LReference.Add('start_frame', LPosition);
                  LReference.Add('end_frame', LWindowEnd);
                  LReceipt.Add('reference_source', LReference);
                end;
              end;
            finally LClock.Free end;
          end;
        finally FreeAndNil(LReader) end;
      finally FreeAndNil(LInput) end;
      { Completed selection traversal includes cache hits and sub-window tails.
        The receipt separately records measured, reused and unanalysable time. }
      Inc(LSelectionBefore, Milliseconds(LSelectedFrames, LSources[I].SampleRate));
      ReportWork(AProgress, 'playlist_selection_progress', wuMilliseconds,
        LSelectionBefore, LSelectionTotal, I + 1);
    end;
    Need(Length(LRuns) > 0,
      'No usable musical notes were found. Try tonal music or a longer selection.');
    ReportWork(AProgress, 'playlist_learn_music', wuItems, 0, 1);
    LCandidate := TMusicalCorpus.Create(LSources, LSelections, LRuns, 2, 2, 65536, AProgress);
    LReceipt.Add('vocabulary', StudioMusicalVocabulary(LCandidate, False, AProgress, LRows));
    LCoverage := LCandidate.CopyCoverage;
    LProviderNames := LCandidate.CopyProviderNames;
    { Each admitted window votes once. Sampling more cells at a faster
      tempo still affects the musical corpus, never the clock vote. }
    LBlendedProfile := BlendAcousticProfiles(LRunProfiles, LRunWeights);
    LTempoTotal := ConsensusTempoMicroseconds(LProviderVotes);
    Need(LTempoTotal > 0, 'No weighted playlist tempo observations');
    { Fold double-time slow drumless acoustic pulse (e.g. 138 BPM -> 69 BPM) even
      when analysis windows came from the existing proposal cache, keeping per-run
      grid tempos synchronized with AReferenceTempoUs so LWinRatio stays accurate. }
    if LBlendedProfile.Valid and (LTempoTotal < 490000) and
       (LBlendedProfile.DrumPresence01 < 0.15) and (LBlendedProfile.SubBeatDrive01 < 0.15) then
    begin
      LTempoTotal := LTempoTotal * 2;
      for R := 0 to High(LRuns) do
        if (LRuns[R].Grid.TempoMicroseconds > 0) and (LRuns[R].Grid.TempoMicroseconds < 490000) then
          LRuns[R].Grid.TempoMicroseconds := LRuns[R].Grid.TempoMicroseconds * 2;
    end;
    LReceipt.Add('output_tempo_microseconds', Round(LTempoTotal));
    if LBlendedProfile.Valid then
      LReceipt.Add('acoustic_profile', EncodeStudioAcousticProfile(LBlendedProfile));
    { Data-first WFC corpus mining with universal long-form song-boundary
      segmentation & Layer 0 Song Archetype clustering (v56 Stage A+B):
      segment ordered windows at genuine source/tempo/timbre boundaries so
      each window measures tempo/feel & energy arc strictly relative to its
      own coherent song segment, never fabricating cross-song transitions! }
    SetLength(LRunProd, Length(LRuns));
    SetLength(LRunMotifs, Length(LRuns));
    SetLength(LRunVocalMotifs, Length(LRuns));
    SetLength(LRunSourceIdx, Length(LRuns));
    SetLength(LRunTempoUs, Length(LRuns));
    LVocalPresSum := 0.0;
    LVocalPresW := 0.0;
    LVocalMonoAny := False;
    for R := 0 to High(LRuns) do
    begin
      LRunSourceIdx[R] := LRuns[R].SourceIndex;
      LRunTempoUs[R] := LRuns[R].Grid.TempoMicroseconds;
    end;
    SegmentLongFormWindows(LRunSourceIdx, LRunTempoUs, LRunProfiles, LRunRms,
      LSegIds, LSegMedTempoUs, LSegMedRms);
    for R := 0 to High(LRuns) do
    begin
      LRunLabel := '';
      if (LRuns[R].SourceIndex >= 0) and (LRuns[R].SourceIndex < LRows.Count) and
         (LRows.Objects[LRuns[R].SourceIndex].Find('playlist_item') <> nil) then
        LRunLabel := LRows.Objects[LRuns[R].SourceIndex].Objects['playlist_item'].Get('title', '');
      if Pos('/', LRunLabel) > 0 then
        LRunLabel := ExtractFileName(StringReplace(LRunLabel, '/', PathDelim, [rfReplaceAll]));
      if LRunLabel = '' then LRunLabel := 'clip-' + IntToStr(R + 1);
      LSegId := 0;
      if R <= High(LSegIds) then LSegId := LSegIds[R];
      if (LSegId >= 0) and (LSegId <= High(LSegMedRms)) and
         (LSegMedRms[LSegId] > 1e-6) and (LRunRms[R] > 1e-6) then
        LWinRelEnergy := LRunRms[R] / LSegMedRms[LSegId]
      else
        LWinRelEnergy := 1.0;
      if (LSegId >= 0) and (LSegId <= High(LSegMedTempoUs)) and (LSegMedTempoUs[LSegId] > 100000) then
        LRunProd[R] := LearnProductionCorpusFromGrid(LRuns[R].Grid, LRunProfiles[R], LRunLabel,
          LRunBarTempos[R], LSegMedTempoUs[LSegId], LRunBarFx[R], LWinRelEnergy)
      else
        LRunProd[R] := LearnProductionCorpusFromGrid(LRuns[R].Grid, LRunProfiles[R], LRunLabel,
          LRunBarTempos[R], Round(LTempoTotal), LRunBarFx[R], LWinRelEnergy);
      LRunMotifs[R] := LearnMotifBankFromGrid(LRuns[R].Grid, LRunProfiles[R], LRunLabel);
      { Bind evidence to the recording and its interval, independent of
        the project name, cache location, declared style and parent weight. }
      LWindowId := StudioTextHash('window-v1|' + LRuns[R].Grid.SourceId + '|' +
        IntToStr(LRuns[R].Grid.SampleRate) + '|' + IntToStr(LRuns[R].Grid.SourceOffset) +
        '|' + IntToStr(LRuns[R].Grid.SourceFrames));
      LRunProd[R].WindowCounts := SingleWindowCount(LWindowId, LRunProd[R].SourceBarCount);
      LRunMotifs[R].WindowCounts := SingleWindowCount(LWindowId, LRunMotifs[R].SourcePhraseCount);
      if (APassage <> nil) and (LRunWeights[R] > 0) then
        ConsiderPassage(APassage^, LRunMotifs[R]);
      if AVocalMode = vmSplit then
      begin
        LRunVocalMotifs[R] := LearnVocalMotifBankFromGrid(LRuns[R].Grid, LRunProfiles[R], LRunLabel);
        LRunVocalMotifs[R].WindowCounts := SingleWindowCount(LWindowId, LRunVocalMotifs[R].SourcePhraseCount);
        LVocalPresSum := LVocalPresSum + LRuns[R].Grid.VocalPresence01 * Max(1.0, LRunWeights[R]);
        LVocalPresW := LVocalPresW + Max(1.0, LRunWeights[R]);
        if LRuns[R].Grid.VocalMonoFallback then LVocalMonoAny := True;
      end
      else
      begin
        LRunVocalMotifs[R] := DefaultLearnedMotifBank;
        if LRuns[R].Grid.VocalMonoFallback then LVocalMonoAny := True;
      end;
    end;
    LLearnedStyle := DefaultLearnedStyleGraph;
    LLearnedStyle.Profile := LBlendedProfile;
    LLearnedStyle.ProductionCorpus := BlendProductionCorporaSegmented(LRunProd, LRunWeights, LSegIds);
    LLearnedStyle.ProductionCorpus.EntryCues := LearnEntryCues(LEntryWindows, LRunProfiles);
    LLearnedStyle.MotifBank := BlendMotifBanks(LRunMotifs, LRunWeights);
    LLearnedStyle.VocalMode := AVocalMode;
    LLearnedStyle.VocalMonoFallback := LVocalMonoAny;
    if LVocalPresW > 0.0 then
      LLearnedStyle.VocalPresence01 := Max(0.0, Min(1.0, LVocalPresSum / LVocalPresW));
    if AVocalMode = vmSplit then
    begin
      LLearnedStyle.VocalMotifBank := BlendMotifBanks(LRunVocalMotifs, LRunWeights);
      LLearnedStyle.HasVocalTrack := True;
    end;
    LLearnedStyle.DonorLabel := LLearnedStyle.ProductionCorpus.OriginSummary;
    if LLearnedStyle.DonorLabel = '' then LLearnedStyle.DonorLabel := LLearnedStyle.MotifBank.OriginSummary;
    LLearnedStyle.OrchestrationCorpus := LearnOrchestrationCorpusFromWindows(
      LRunProfiles, LRunProd, LRunWeights, LRunSourceIdx, LLearnedStyle.DonorLabel);
    LLearnedStyle.Archetypes := BuildSongArchetypesFromWindows(
      LRunProfiles, LRunProd, LRunMotifs, LRunWeights, LRunSourceIdx, LRunTempoUs,
      LSegIds, LLearnedStyle.DonorLabel);
    LLearnedStyle.Valid := LLearnedStyle.ProductionCorpus.Valid or LLearnedStyle.MotifBank.Valid or
      LLearnedStyle.OrchestrationCorpus.Valid or LLearnedStyle.Profile.Valid;
    if LLearnedStyle.Valid then
      LReceipt.Add('learned_style', EncodeLearnedStyleGraph(LLearnedStyle));
    for I := 0 to High(LSources) do
    begin
      LRow := LRows.Objects[I];
      LRow.Add('analyzed_frames', LStats[I].AnalyzedFrames);
      LRow.Add('unanalyzed_frames', LRow.Int64s['included_frames'] - LStats[I].AnalyzedFrames);
      LRow.Add('proposed_frames', LStats[I].ProposedFrames);
      LRow.Add('unknown_or_partial_frames', LStats[I].AnalyzedFrames - LStats[I].ProposedFrames);
      LRow.Add('provider_window_frames', LCoverage[I].ProcessedFrames);
      LRow.Add('model_used_frames', LCoverage[I].ModelUsedFrames);
      LRow.Add('budget_omitted_frames', LStats[I].ProposedFrames - LCoverage[I].ModelUsedFrames);
      LRow.Add('model_cells', LCoverage[I].ModelCells);
      LRow.Add('weighted_cells', LCoverage[I].WeightedCells);
      LRow.Add('windows', LStats[I].Windows);
      LRow.Add('measured_windows', LStats[I].MeasuredWindows);
      LRow.Add('cache_hits', LStats[I].CacheHits);
      LRow.Add('rejected_caches', LStats[I].RejectedCaches);
      LTaught := TJSONArray.Create;
      LRow.Add('providers_taught', LTaught);
      if LCoverage[I].ModelCells > 0 then
      begin
        for J := 0 to High(LProviderNames) do LTaught.Add(LProviderNames[J]);
      end;
    end;
    { coverage stays grouped by the operator's original track, while
      audio_sources records each real clip hash/local clock and its ancestry. }
    LGrouped := TJSONArray.Create;
    LReceipt.Add('sources', LGrouped);
    for I := 0 to LParents.Count - 1 do
    begin
      LParent := LParents.Objects[I];
      LRow := TJSONObject.Create(['playlist_item', LParent.Clone,
        'influence', LParent.Integers['influence'], 'sample_rate', LParent.Integers['sample_rate'],
        'included_frames', ItemFrames(LParent),
        'excluded_frames', LParent.Int64s['frame_count'] - ItemFrames(LParent)]);
      LGrouped.Add(LRow);
      for J := 0 to LRows.Count - 1 do
      begin
        LPhysical := LRows.Objects[J];
        if LPhysical.Integers['parent_index'] <> I then Continue;
        for K := 0 to LPhysical.Count - 1 do
          if Pos('|' + LPhysical.Names[K] + '|',
            '|audio_bytes_verified|original_bytes_verified|analyzed_frames|unanalyzed_frames|proposed_frames|unknown_or_partial_frames|provider_window_frames|model_used_frames|budget_omitted_frames|model_cells|weighted_cells|windows|measured_windows|cache_hits|rejected_caches|') > 0 then
            LRow.Int64s[LPhysical.Names[K]] := LRow.Get(LPhysical.Names[K], Int64(0)) + LPhysical.Items[K].AsInt64;
        if LParent.Strings['extent'] = 'whole' then LRow.Strings['source_sha256'] := LPhysical.Strings['source_sha256'];
      end;
      LTaught := TJSONArray.Create;
      LRow.Add('providers_taught', LTaught);
      if LRow.Get('model_cells', 0) > 0 then
        for J := 0 to High(LProviderNames) do LTaught.Add(LProviderNames[J]);
    end;
    ReportWork(AProgress, 'playlist_learn_music', wuItems, 1, 1);
    AReceipt := LReceipt;
    LReceipt := nil;
    Result := LCandidate;
    LCandidate := nil;
  finally
    LCandidate.Free;
    LReceipt.Free;
    LPlaylist.Free;
    LItems.Free;
    LSavedClip.Free;
    LSourceMetadata.Free;
    LExcludedRows.Free;
  end;
end;

end.
