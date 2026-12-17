(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.clip.xray;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson;

const
  StudioClipXRayFormat = 'pythian.studio.clip.xray.v1';
  MaximumClipXRaySeconds = 120;
  MaximumClipXRayBins = 600;
  DefaultClipXRayBins = 240;

{ Runs the exact pure-DSP musical learner pipeline (HPSS separation, consensus
  tempo, separated acoustic/FX/pocket profiling, per-bar adaptive beat-phase
  tracking, Bass/Harmony/Lead/Drum cell extraction, and mined groove patterns)
  on any bounded saved clip or live library slicer selection (<= 120s).
  Optionally stages bounded HPSS Harmonic/Percussive preview WAVs under
  AStageRoot/xray-preview/ (LRU capped at 8 clips). Caller frees result. }
function InspectStudioClipXRay(const ACatalogRoot, ALibraryRoot, AStageRoot: String;
  const ABody: TJSONObject): TJSONObject;

{ Opens a staged HPSS Harmonic or Percussive preview WAV produced by
  InspectStudioClipXRay. Strictly validates 64-hex hash and stem name. }
function OpenStudioXRayAudio(const AStageRoot, AHash, AStem: String;
  out AAssetSha256: String): TFileStream;

implementation

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.chord,
  pythian.hash,
  pythian.tonal,
  pythian.wave,
  pythian.wave.read,
  pythian.music.observations,
  pythian.music.proposal,
  pythian.music.backing, pythian.music.connections,
  pythian.tools.studio.style.json,
  pythian.acoustic.profile,
  pythian.wfc.style.learner,
  pythian.tools.path,
  pythian.tools.studio.clips,
  pythian.tools.studio.jobs,
  pythian.tools.studio.sounds,
  pythian.tools.studio.&library.discovery;

const
  CNoteNames: array[0..11] of String = (
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'
  );
  CMaxPreviewFiles = 16; // 8 clips x 2 stems

procedure Need(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise EAudio.Create(AMessage);
end;

function Round4(const V: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 10000.0) / 10000.0;
end;

function Round2(const V: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 100.0) / 100.0;
end;

function IsHex64(const S: String): Boolean;
var
  I: Integer;
begin
  Result := Length(S) = 64;
  if not Result then Exit;
  for I := 1 to 64 do
    if not (S[I] in ['0'..'9', 'a'..'f']) then
      Exit(False);
end;

function PitchOriginName(const AOrigin: TMusicalProposalPitchOrigin): String;
begin
  case AOrigin of
    mppPeriodic: Result := 'periodic';
    mppSpectral: Result := 'spectral';
    mppMovingEstimate: Result := 'moving_estimate';
    mppSilence:  Result := 'silence';
  else
    Result := 'unknown';
  end;
end;

function FormatChordLabel(const ATones: TChordTones; const ABassMidi: Integer): String;
var
  LRootPc, I, LPc, LDiff: Integer;
  LHasMin3, LHasMaj3, LHas5, LHasMin7, LHasMaj7, LHasSus2, LHasSus4: Boolean;
begin
  if Length(ATones) = 0 then
  begin
    if ABassMidi >= 0 then
      Exit(CNoteNames[((ABassMidi mod 12) + 12) mod 12])
    else
      Exit('-');
  end;
  if ABassMidi >= 0 then
    LRootPc := ((ABassMidi mod 12) + 12) mod 12
  else
    LRootPc := ((ATones[0].Pitch mod 12) + 12) mod 12;

  LHasMin3 := False; LHasMaj3 := False; LHas5 := False;
  LHasMin7 := False; LHasMaj7 := False; LHasSus2 := False; LHasSus4 := False;
  for I := 0 to High(ATones) do
  begin
    LPc := ((ATones[I].Pitch mod 12) + 12) mod 12;
    LDiff := ((LPc - LRootPc) + 12) mod 12;
    case LDiff of
      2:  LHasSus2 := True;
      3:  LHasMin3 := True;
      4:  LHasMaj3 := True;
      5:  LHasSus4 := True;
      7:  LHas5 := True;
      10: LHasMin7 := True;
      11: LHasMaj7 := True;
    end;
  end;
  Result := CNoteNames[LRootPc];
  if LHasMin3 then
  begin
    Result := Result + 'm';
    if LHasMin7 then Result := Result + '7';
  end
  else if LHasMaj3 then
  begin
    if LHasMaj7 then Result := Result + 'maj7'
    else if LHasMin7 then Result := Result + '7';
  end
  else if LHas5 then
  begin
    if LHasSus4 then Result := Result + 'sus4'
    else if LHasSus2 then Result := Result + 'sus2'
    else Result := Result + '5';
  end;
end;

function ClassifyBarFxLabel(const AFx: TBarFxObservation; const AProfile: TAcousticProfile): String;
begin
  if AFx.Confidence < 0.08 then Exit('dry_intimate');
  if (AFx.EchoReturn01 >= 0.42) or (AProfile.EchoStrength01 >= 0.48) then Exit('dub_echo');
  if (AFx.KeyBloom01 >= 0.36) and (AFx.WetTail01 >= 0.34) then Exit('key_bloom');
  if (AFx.WetTail01 >= 0.58) and (AFx.StereoMod01 >= 0.42) then Exit('cavern_wash');
  if AFx.SnareHall01 >= 0.48 then Exit('gated_hall');
  if AFx.StereoMod01 >= 0.46 then Exit('wide_chorus');
  if AFx.WetTail01 >= 0.24 then Exit('warm_room');
  Result := 'dry_intimate';
end;

procedure PruneXRayPreviews(const ADir: String);
type
  TPreviewEntry = record
    Name: String;
    Age: TDateTime;
  end;
var
  LRec: TSearchRec;
  LEntries: array of TPreviewEntry;
  LCount, I, J: Integer;
  LTmp: TPreviewEntry;
begin
  if not DirectoryExists(ADir) then Exit;
  LCount := 0;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*.wav', faAnyFile and not faDirectory, LRec) = 0 then
  begin
    try
      repeat
        SetLength(LEntries, LCount + 1);
        LEntries[LCount].Name := LRec.Name;
        LEntries[LCount].Age := LRec.TimeStamp;
        Inc(LCount);
      until FindNext(LRec) <> 0;
    finally
      FindClose(LRec);
    end;
  end;
  if LCount <= CMaxPreviewFiles then Exit;
  { Sort oldest-first and delete excess }
  for I := 0 to LCount - 2 do
    for J := I + 1 to LCount - 1 do
      if LEntries[J].Age < LEntries[I].Age then
      begin
        LTmp := LEntries[I];
        LEntries[I] := LEntries[J];
        LEntries[J] := LTmp;
      end;
  for I := 0 to LCount - CMaxPreviewFiles - 1 do
    DeleteFile(IncludeTrailingPathDelimiter(ADir) + LEntries[I].Name);
end;

procedure WritePreviewWaveAtomic(const APath: String; const AClip: TAudioClip);
var
  LBytes: TAudioBytes;
  LTmpPath: String;
  LFs: TFileStream;
begin
  if (AClip = nil) or (AClip.FrameCount < 1) then Exit;
  LBytes := EncodeWavePcm16(AClip);
  LTmpPath := APath + '.tmp-' + IntToStr(GetTickCount64);
  LFs := TFileStream.Create(LTmpPath, fmCreate or fmShareExclusive);
  try
    if Length(LBytes) > 0 then
      LFs.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LFs.Free;
  end;
  if FileExists(APath) then
    DeleteFile(APath);
  RenameFile(LTmpPath, APath);
end;

function ConcatenateMonoClips(const AClips: array of TAudioClip;
  const ACount: Integer): TAudioClip;
var
  I, F, LTotal, LOffset, LRate: Integer;
  LSamples: TAudioSamples;
begin
  Result := nil;
  LTotal := 0;
  LRate := 0;
  for I := 0 to ACount - 1 do
  begin
    if AClips[I] = nil then Continue;
    if LRate = 0 then LRate := AClips[I].SampleRate;
    if AClips[I].SampleRate <> LRate then Continue;
    Inc(LTotal, AClips[I].FrameCount);
  end;
  if (LTotal < 1) or (LRate < 8000) then Exit;
  SetLength(LSamples, LTotal);
  LOffset := 0;
  for I := 0 to ACount - 1 do
  begin
    if (AClips[I] = nil) or (AClips[I].SampleRate <> LRate) then Continue;
    for F := 0 to AClips[I].FrameCount - 1 do
    begin
      if AClips[I].Channels >= 2 then
        LSamples[LOffset + F] := 0.5 * (AClips[I].SampleAt(F, 0) + AClips[I].SampleAt(F, 1))
      else
        LSamples[LOffset + F] := AClips[I].SampleAt(F, 0);
    end;
    Inc(LOffset, AClips[I].FrameCount);
  end;
  Result := TAudioClip.Create(LRate, 1, LSamples);
end;

function OpenStudioXRayAudio(const AStageRoot, AHash, AStem: String;
  out AAssetSha256: String): TFileStream;
var
  LDir, LPath: String;
begin
  AAssetSha256 := '';
  Need(Trim(AStageRoot) <> '', 'X-Ray audio preview storage is not configured');
  Need(IsHex64(AHash), 'Invalid X-Ray audio hash');
  Need((AStem = 'harmonic') or (AStem = 'percussive'), 'Unsupported X-Ray stem');
  LDir := IncludeTrailingPathDelimiter(ExpandFileName(AStageRoot)) + 'xray-preview' + PathDelim;
  LPath := LDir + AHash + '_' + AStem + '.wav';
  Need(FileExists(NativeFilePath(LPath)), 'X-Ray HPSS audio preview expired or unavailable; re-run X-Ray');
  Result := TFileStream.Create(NativeFilePath(LPath), fmOpenRead or fmShareDenyNone);
  try
    AAssetSha256 := Sha256Stream(Result, Result.Size);
    Result.Position := 0;
  except
    Result.Free;
    raise;
  end;
end;

function InspectStudioClipXRay(const ACatalogRoot, ALibraryRoot, AStageRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LClipId, LEntryId, LSnapshot, LTitle, LClipHash, LPreviewDir: String;
  LRev, LForcedBpm, LBins, LSr, LCh, LWinCount, W, I, K, B, LStep: Integer;
  LStartFrame, LEndFrame, LTotalFrames, LWinStart, LWinLen, LWinLimit: Int64;
  LIncludeHpss: Boolean;
  LSourceStream: TFileStream;
  LMeta, LClipReceipt, LDisc, LEntryRow: TJSONObject;
  LDiscEntries: TJSONArray;
  LHasStartFrame, LHasEndFrame: Boolean;
  LStartSecVal, LEndSecVal: Double;
  LReader: TWaveFrameReader;
  LWinClips, LHarmClips, LPercClips: array of TAudioClip;
  LWinProfiles: TAcousticProfiles;
  LWinWeights: array of Double;
  LWinProds: array of TLearnedProductionCorpus;
  LWinMeasured: array of TMusicalObservations;
  LWinGrids: array of TProposedMusicalGrid;
  LWinBarTempos: array of TBarTempoObservations;
  LWinBarFx: array of TBarFxObservations;
  LWinConf: array of Double;
  LWinStartMs: array of Double;
  LBlendedProfile: TAcousticProfile;
  LBlendedProd: TLearnedProductionCorpus;
  LConcatHarm, LConcatPerc: TAudioClip;
  LCandBpms, LCandScores: array of Double;
  LBestCh, LTempoUs, LExpectedBars, LKnownCells, LTotalCells: Integer;
  LPeriodicCells, LSpectralCells, LSilenceCells, LUnknownCells: Integer;
  LBestScore, LConsensusBpm, LWConf, LMinBpm, LMaxBpm, LSumBpm, LBpmCnt: Double;
  LHarmSumSq, LPercSumSq, LHarmShare, LPercShare: Double;
  LGlobalChroma: TPitchClassWeights;
  LGlobalTonal: TTonalReport;
  LChromaSum, LKeyConf: Double;
  LBinMin, LBinMax, LBinSq, LBinHarmSq, LBinPercSq: array of Double;
  LBinCnt, LBinHpssCnt: array of Integer;
  LBinIdx, LFrame, LHpssF: Integer;
  LMonoS, LHarmS, LPercS, LBarStartMs, LBarEndMs, LLocalBpm, LBeatConf, LChordConf: Double;
  LBarGlobalIdx, LCellIdx, LBassMidi, LLeadMidi, LBarDrumHits: Integer;
  LSummaryObj, LBarObj, LStepObj, LPatObj, LStepProbsObj, LHpssObj: TJSONObject;
  LChromaArr, LWarnArr, LTagsArr, LBinsArr, LBarsArr, LStepsArr, LChordArr: TJSONArray;
  LPatsArr, LKickA, LSnareA, LHatA, LBassA, LChordPA: TJSONArray;
  LModeStr, LKeyLabel, LChordLbl, LFxLbl: String;
  LHalfTimeVotes, LTotalBarTempoVotes: Integer;
  LHasHpssPreview: Boolean;
begin
  Need(ABody <> nil, 'Clip X-Ray request body is required');
  LClipId := Trim(ABody.Get('clip_id', ''));
  LForcedBpm := ABody.Get('forced_tempo_bpm', 0);
  if LForcedBpm <> 0 then
    Need((LForcedBpm >= 40) and (LForcedBpm <= 240), 'Forced tempo BPM must be 40..240');
  LBins := Max(64, Min(MaximumClipXRayBins, ABody.Get('waveform_bins', DefaultClipXRayBins)));
  LIncludeHpss := ABody.Get('include_hpss_audio', True);

  LSourceStream := nil;
  LMeta := nil;
  LClipReceipt := nil;
  LTitle := '';
  LStartFrame := 0;
  LEndFrame := 0;
  try
    if LClipId <> '' then
    begin
      LSourceStream := OpenStudioClip(ACatalogRoot, LClipId, '', LClipReceipt, nil, False);
      LStartFrame := 0;
      LEndFrame := LClipReceipt.Objects['audio'].Int64s['frames'];
      LTitle := LClipReceipt.Get('label', '');
      if (LTitle = '') and (LClipReceipt.Find('parent') <> nil) then
        LTitle := LClipReceipt.Objects['parent'].Get('title', LClipId);
    end
    else
    begin
      LRev := ABody.Get('revision', 0);
      LEntryId := Trim(ABody.Get('entry', ''));
      if LEntryId = '' then
        LEntryId := Trim(ABody.Get('entry_id', ''));
      LSnapshot := Trim(ABody.Get('snapshot', ''));
      if LSnapshot = '' then
        LSnapshot := Trim(ABody.Get('entry_snapshot_sha256', ''));
      if (LEntryId <> '') and ((LRev <= 0) or (LSnapshot = '')) then
      begin
        LDisc := ListStudioLibraryDiscovery(ACatalogRoot);
        try
          if LRev <= 0 then
            LRev := LDisc.Get('revision', 0);
          if (LSnapshot = '') and (LDisc.Find('entries') <> nil) and
             (LDisc.Find('entries').JSONType = jtArray) then
          begin
            LDiscEntries := LDisc.Arrays['entries'];
            for I := 0 to LDiscEntries.Count - 1 do
              if (LDiscEntries[I].JSONType = jtObject) and
                 ((LDiscEntries.Objects[I].Get('entry_id', '') = LEntryId) or
                  (LDiscEntries.Objects[I].Get('id', '') = LEntryId)) then
              begin
                LEntryRow := LDiscEntries.Objects[I];
                LSnapshot := Trim(LEntryRow.Get('entry_snapshot_sha256',
                  LEntryRow.Get('snapshot_sha256', '')));
                Break;
              end;
          end;
        finally
          LDisc.Free;
        end;
      end;
      Need((LRev > 0) and (LEntryId <> '') and (LSnapshot <> ''),
        'Clip X-Ray requires either clip_id or library entry_id (or revision/entry/snapshot)');
      LSourceStream := OpenStudioLibraryEntrySource(ACatalogRoot, ALibraryRoot,
        LRev, LEntryId, LSnapshot, LMeta);
      LTitle := LMeta.Get('title', LEntryId);
    end;

    LReader := TWaveFrameReader.Create(LSourceStream);
    try
      LSr := LReader.SampleRate;
      LCh := LReader.Channels;
      Need((LSr >= 8000) and (LSr <= 192000) and (LCh in [1, 2]),
        'Clip X-Ray supports mono/stereo PCM at 8..192 kHz');
      if LClipId = '' then
      begin
        LHasStartFrame := (ABody.Find('start_frame') <> nil) and (ABody.Find('start_frame').JSONType = jtNumber);
        LHasEndFrame := (ABody.Find('end_frame') <> nil) and (ABody.Find('end_frame').JSONType = jtNumber);
        if LHasStartFrame then
          LStartFrame := ABody.Int64s['start_frame']
        else if (ABody.Find('start_sec') <> nil) and (ABody.Find('start_sec').JSONType = jtNumber) then
        begin
          LStartSecVal := ABody.Floats['start_sec'];
          Need((not IsNan(LStartSecVal)) and (not IsInfinite(LStartSecVal)) and (LStartSecVal >= 0.0),
            'start_sec must be a non-negative finite number');
          LStartFrame := Round(LStartSecVal * ToFloat64(LSr));
        end
        else
          LStartFrame := 0;

        if LHasEndFrame then
          LEndFrame := ABody.Int64s['end_frame']
        else if (ABody.Find('end_sec') <> nil) and (ABody.Find('end_sec').JSONType = jtNumber) then
        begin
          LEndSecVal := ABody.Floats['end_sec'];
          Need((not IsNan(LEndSecVal)) and (not IsInfinite(LEndSecVal)) and (LEndSecVal > 0.0),
            'end_sec must be a positive finite number');
          LEndFrame := Min(LReader.FrameCount, Round(LEndSecVal * ToFloat64(LSr)));
        end
        else
          LEndFrame := 0;
      end;
      if LEndFrame <= 0 then
        LEndFrame := LReader.FrameCount;
      Need((LStartFrame >= 0) and (LEndFrame > LStartFrame) and (LEndFrame <= LReader.FrameCount),
        'Selected Clip X-Ray range lies outside the recording');
      if LClipId <> '' then
        LClipHash := StudioTextHash('xray-v10|clip|' + LClipId + '|bpm=' + IntToStr(LForcedBpm))
      else
        LClipHash := StudioTextHash('xray-v10|lib|' + LEntryId + '|' + LSnapshot + '|' +
          IntToStr(LStartFrame) + '|' + IntToStr(LEndFrame) + '|bpm=' + IntToStr(LForcedBpm));
      LTotalFrames := LEndFrame - LStartFrame;
      Need(LTotalFrames >= Int64(LSr), 'Clip X-Ray requires at least 1 second of audio');
      Need(LTotalFrames <= Int64(LSr) * MaximumClipXRaySeconds,
        Format('Clip X-Ray supports selections up to %d seconds; trim the selection and retry',
          [MaximumClipXRaySeconds]));

      { Split into <= 30 s bounded windows matching LearnStudioPlaylist }
      LWinLimit := Min(Int64(MaximumMusicalObservationFrames), Int64(LSr) * MusicalObservationSeconds);
      LWinCount := Integer((LTotalFrames + LWinLimit - 1) div LWinLimit);
      SetLength(LWinClips, LWinCount);
      SetLength(LHarmClips, LWinCount);
      SetLength(LPercClips, LWinCount);
      SetLength(LWinProfiles, LWinCount);
      SetLength(LWinWeights, LWinCount);
      SetLength(LWinProds, LWinCount);
      SetLength(LWinMeasured, LWinCount);
      SetLength(LWinGrids, LWinCount);
      SetLength(LWinBarTempos, LWinCount);
      SetLength(LWinBarFx, LWinCount);
      SetLength(LWinConf, LWinCount);
      SetLength(LWinStartMs, LWinCount);

      try
        for W := 0 to LWinCount - 1 do
        begin
          LWinStart := LStartFrame + Int64(W) * LWinLimit;
          LWinLen := Min(LWinLimit, LEndFrame - LWinStart);
          LWinStartMs[W] := ((LWinStart - LStartFrame) * 1000.0) / LSr;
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
          LWinConf[W] := LWConf;
          if LForcedBpm > 0 then
          begin
            LTempoUs := Round(60000000.0 / LForcedBpm);
            LWinProfiles[W] := MeasureAcousticProfileSeparated(
              LWinClips[W], LHarmClips[W], LPercClips[W], LTempoUs);
          end
          else
          begin
            LTempoUs := Round(60000000.0 / Max(40.0, Min(240.0, LConsensusBpm)));
            LWinProfiles[W] := MeasureAcousticProfileSeparated(
              LWinClips[W], LHarmClips[W], LPercClips[W], LTempoUs);
            if ResolveHarmonicTempoFold(LWinClips[W], LHarmClips[W], LPercClips[W],
                 LTempoUs, LWinProfiles[W]) then
              LConsensusBpm := 60000000.0 / Max(1, LTempoUs);
          end;
          LWinGrids[W] := ProposeMusicalGrid(LWinMeasured[W], LSr,
            LWinClips[W].FrameCount, LTempoUs, LBestCh);
          MeasureBackingPerformance(LWinClips[W], LWinGrids[W]);
          LWinGrids[W].LeadConnections := MeasureLeadConnections(LWinClips[W], LWinGrids[W]);
          LExpectedBars := Length(LWinGrids[W].Frames) div 8;
          if LExpectedBars > 0 then
          begin
            LWinBarTempos[W] := MeasureBarTempoObservations(LWinClips[W], LTempoUs, LExpectedBars);
            LWinBarFx[W] := MeasureBarFxObservations(LWinClips[W], LTempoUs,
              LExpectedBars, LWinProfiles[W].EchoDelayBeatRatio);
          end;
          LWinProds[W] := LearnProductionCorpusFromGrid(LWinGrids[W], LWinProfiles[W],
            'clip-xray', LWinBarTempos[W], LTempoUs, LWinBarFx[W]);
          LWinWeights[W] := Max(0.1, ToFloat64(LWinClips[W].FrameCount) / ToFloat64(LSr));
        end;

        LBlendedProfile := BlendAcousticProfiles(LWinProfiles, LWinWeights);
        LBlendedProd := BlendProductionCorpora(LWinProds, LWinWeights);

        { Compute synchronized Waveform + HPSS Harmonic/Percussive ribbon bins }
        SetLength(LBinMin, LBins);
        SetLength(LBinMax, LBins);
        SetLength(LBinSq, LBins);
        SetLength(LBinCnt, LBins);
        SetLength(LBinHarmSq, LBins);
        SetLength(LBinPercSq, LBins);
        SetLength(LBinHpssCnt, LBins);
        LHarmSumSq := 0.0;
        LPercSumSq := 0.0;
        for W := 0 to LWinCount - 1 do
        begin
          LWinStart := Int64(W) * LWinLimit;
          for LFrame := 0 to LWinClips[W].FrameCount - 1 do
          begin
            if LCh >= 2 then
              LMonoS := 0.5 * (LWinClips[W].SampleAt(LFrame, 0) + LWinClips[W].SampleAt(LFrame, 1))
            else
              LMonoS := LWinClips[W].SampleAt(LFrame, 0);
            LBinIdx := Min(LBins - 1, Integer(((LWinStart + LFrame) * LBins) div LTotalFrames));
            if (LBinCnt[LBinIdx] = 0) or (LMonoS < LBinMin[LBinIdx]) then LBinMin[LBinIdx] := LMonoS;
            if (LBinCnt[LBinIdx] = 0) or (LMonoS > LBinMax[LBinIdx]) then LBinMax[LBinIdx] := LMonoS;
            LBinSq[LBinIdx] := LBinSq[LBinIdx] + LMonoS * LMonoS;
            Inc(LBinCnt[LBinIdx]);
          end;
          if (LHarmClips[W] <> nil) and (LPercClips[W] <> nil) then
          begin
            for LHpssF := 0 to Min(LHarmClips[W].FrameCount, LPercClips[W].FrameCount) - 1 do
            begin
              LHarmS := LHarmClips[W].SampleAt(LHpssF, 0);
              LPercS := LPercClips[W].SampleAt(LHpssF, 0);
              LHarmSumSq := LHarmSumSq + LHarmS * LHarmS;
              LPercSumSq := LPercSumSq + LPercS * LPercS;
              LBinIdx := Min(LBins - 1,
                Integer(((LWinStart + Round(LHpssF * (ToFloat64(LSr) / LHarmClips[W].SampleRate))) * LBins) div LTotalFrames));
              LBinHarmSq[LBinIdx] := LBinHarmSq[LBinIdx] + LHarmS * LHarmS;
              LBinPercSq[LBinIdx] := LBinPercSq[LBinIdx] + LPercS * LPercS;
              Inc(LBinHpssCnt[LBinIdx]);
            end;
          end;
        end;
        if (LHarmSumSq + LPercSumSq) > 1E-12 then
        begin
          LHarmShare := LHarmSumSq / (LHarmSumSq + LPercSumSq);
          LPercShare := LPercSumSq / (LHarmSumSq + LPercSumSq);
        end
        else
        begin
          LHarmShare := 0.5;
          LPercShare := 0.5;
        end;

        { Aggregate global chroma & key fit across windows }
        LGlobalChroma := Default(TPitchClassWeights);
        for W := 0 to LWinCount - 1 do
        begin
          if LWinMeasured[W].HasHiResChroma then
          begin
            for I := 0 to High(LWinMeasured[W].HarmonicFeatures) do
              if not LWinMeasured[W].HarmonicFeatures[I].Silent then
                for K := 0 to 11 do
                  LGlobalChroma[K] := LGlobalChroma[K] +
                    LWinMeasured[W].HarmonicFeatures[I].Chroma[K] *
                    Sqr(LWinMeasured[W].HarmonicFeatures[I].Rms);
          end
          else
          begin
            for I := 0 to High(LWinMeasured[W].Features) do
              if not LWinMeasured[W].Features[I].Silent then
                for K := 0 to 11 do
                  LGlobalChroma[K] := LGlobalChroma[K] +
                    LWinMeasured[W].Features[I].Chroma[K] *
                    Sqr(LWinMeasured[W].Features[I].Rms);
          end;
        end;
        LChromaSum := 0.0;
        for K := 0 to 11 do LChromaSum := LChromaSum + LGlobalChroma[K];
        if LChromaSum > 1E-12 then
          for K := 0 to 11 do LGlobalChroma[K] := LGlobalChroma[K] / LChromaSum;
        LGlobalTonal := RankDiatonicFits(LGlobalChroma);
        if LGlobalTonal.CandidateCount > 0 then
        begin
          if LGlobalTonal.Fits[0].Mode = dmNaturalMinor then LModeStr := 'minor' else LModeStr := 'major';
          LKeyLabel := CNoteNames[LGlobalTonal.Fits[0].Root mod 12] + ' ' + LModeStr;
          LKeyConf := Max(0.0, Min(1.0, LGlobalTonal.ScoreGap * 7.5 + 0.35));
        end
        else
        begin
          LModeStr := 'major';
          LKeyLabel := 'Unknown';
          LKeyConf := 0.0;
        end;

        { Stage optional HPSS Harmonic & Percussive preview WAVs }
        LHasHpssPreview := False;
        if LIncludeHpss and (Trim(AStageRoot) <> '') then
        begin
          LPreviewDir := IncludeTrailingPathDelimiter(ExpandFileName(AStageRoot)) + 'xray-preview';
          if ForceDirectories(NativeFilePath(LPreviewDir)) then
          begin
            LConcatHarm := ConcatenateMonoClips(LHarmClips, LWinCount);
            LConcatPerc := ConcatenateMonoClips(LPercClips, LWinCount);
            try
              if (LConcatHarm <> nil) and (LConcatPerc <> nil) then
              begin
                WritePreviewWaveAtomic(
                  IncludeTrailingPathDelimiter(LPreviewDir) + LClipHash + '_harmonic.wav', LConcatHarm);
                WritePreviewWaveAtomic(
                  IncludeTrailingPathDelimiter(LPreviewDir) + LClipHash + '_percussive.wav', LConcatPerc);
                PruneXRayPreviews(LPreviewDir);
                LHasHpssPreview := True;
              end;
            finally
              LConcatPerc.Free;
              LConcatHarm.Free;
            end;
          end;
        end;

        { Build structured bars[] + cell extraction stats }
        Result := TJSONObject.Create;
        try
          Result.Add('format', StudioClipXRayFormat);
          Result.Add('clip_hash', LClipHash);
          Result.Add('title', LTitle);
          Result.Add('sample_rate', LSr);
          Result.Add('channels', LCh);
          Result.Add('start_frame', LStartFrame);
          Result.Add('end_frame', LEndFrame);
          Result.Add('duration_ms', Round((ToFloat64(LTotalFrames) * 1000.0) / LSr));
          Result.Add('duration_sec', Round2(ToFloat64(LTotalFrames) / LSr));
          Result.Add('forced_tempo_bpm', LForcedBpm);

          LBarsArr := TJSONArray.Create;
          LBarGlobalIdx := 0;
          LTotalCells := 0; LKnownCells := 0;
          LPeriodicCells := 0; LSpectralCells := 0; LSilenceCells := 0; LUnknownCells := 0;
          LMinBpm := 999.0; LMaxBpm := 0.0; LSumBpm := 0.0; LBpmCnt := 0.0;
          LHalfTimeVotes := 0; LTotalBarTempoVotes := 0;

          for W := 0 to LWinCount - 1 do
          begin
            LExpectedBars := Length(LWinGrids[W].Frames) div 8;
            for B := 0 to LExpectedBars - 1 do
            begin
              if B <= High(LWinGrids[W].BarDiagnostics) then
              begin
                LBarStartMs := LWinStartMs[W] + (ToFloat64(LWinGrids[W].BarDiagnostics[B].StartFrame) * 1000.0) / LSr;
                LBarEndMs := LWinStartMs[W] + (ToFloat64(LWinGrids[W].BarDiagnostics[B].EndFrame) * 1000.0) / LSr;
                LLocalBpm := LWinGrids[W].BarDiagnostics[B].LocalBpm;
                LBeatConf := LWinGrids[W].BarDiagnostics[B].BeatConfidence;
                LChordConf := LWinGrids[W].BarDiagnostics[B].ChordConfidence;
              end
              else
              begin
                LLocalBpm := 60000000.0 / Max(1, LWinGrids[W].TempoMicroseconds);
                LBarStartMs := LWinStartMs[W] + B * (240000.0 / Max(40.0, LLocalBpm));
                LBarEndMs := LBarStartMs + (240000.0 / Max(40.0, LLocalBpm));
                LBeatConf := LWinConf[W];
                LChordConf := 0.5;
              end;
              if (LLocalBpm >= 35.0) and (LLocalBpm <= 250.0) then
              begin
                if LLocalBpm < LMinBpm then LMinBpm := LLocalBpm;
                if LLocalBpm > LMaxBpm then LMaxBpm := LLocalBpm;
                LSumBpm := LSumBpm + LLocalBpm;
                LBpmCnt := LBpmCnt + 1.0;
              end;
              if B <= High(LWinBarTempos[W]) then
              begin
                Inc(LTotalBarTempoVotes);
                if LWinBarTempos[W][B].HalfTimeRatio >= 0.45 then
                  Inc(LHalfTimeVotes);
              end;
              if B <= High(LWinBarFx[W]) then
                LFxLbl := ClassifyBarFxLabel(LWinBarFx[W][B], LWinProfiles[W])
              else
                LFxLbl := 'warm_room';

              LChordLbl := '-';
              LBarDrumHits := 0;
              LStepsArr := TJSONArray.Create;
              for LStep := 0 to 7 do
              begin
                LCellIdx := B * 8 + LStep;
                Inc(LTotalCells);
                if (LCellIdx < Length(LWinGrids[W].Known)) and LWinGrids[W].Known[LCellIdx] then Inc(LKnownCells);
                if LCellIdx < Length(LWinGrids[W].PitchOrigins) then
                  case LWinGrids[W].PitchOrigins[LCellIdx] of
                    mppPeriodic: Inc(LPeriodicCells);
                    mppSpectral, mppMovingEstimate: Inc(LSpectralCells);
                    mppSilence:  Inc(LSilenceCells);
                  else
                    Inc(LUnknownCells);
                  end
                else
                  Inc(LUnknownCells);
                LBassMidi := -1;
                if (LCellIdx < Length(LWinGrids[W].Frames)) and
                   (Length(LWinGrids[W].Frames[LCellIdx]) >= 1) and
                   (LWinGrids[W].Frames[LCellIdx][0].Action <> caRest) and
                   (Length(LWinGrids[W].Frames[LCellIdx][0].Tones) > 0) then
                  LBassMidi := LWinGrids[W].Frames[LCellIdx][0].Tones[0].Pitch;
                LLeadMidi := -1;
                if (LCellIdx < Length(LWinGrids[W].Frames)) and
                   (Length(LWinGrids[W].Frames[LCellIdx]) >= 3) and
                   (LWinGrids[W].Frames[LCellIdx][2].Action <> caRest) and
                   (Length(LWinGrids[W].Frames[LCellIdx][2].Tones) > 0) then
                  LLeadMidi := LWinGrids[W].Frames[LCellIdx][2].Tones[0].Pitch;

                LChordArr := TJSONArray.Create;
                if (LCellIdx < Length(LWinGrids[W].Frames)) and
                   (Length(LWinGrids[W].Frames[LCellIdx]) >= 2) and
                   (LWinGrids[W].Frames[LCellIdx][1].Action <> caRest) then
                begin
                  for I := 0 to High(LWinGrids[W].Frames[LCellIdx][1].Tones) do
                    LChordArr.Add(LWinGrids[W].Frames[LCellIdx][1].Tones[I].Pitch);
                  if (LChordLbl = '-') and (Length(LWinGrids[W].Frames[LCellIdx][1].Tones) > 0) then
                    LChordLbl := FormatChordLabel(LWinGrids[W].Frames[LCellIdx][1].Tones, LBassMidi);
                end;

                if LCellIdx < Length(LWinGrids[W].Drums) then
                begin
                  if LWinGrids[W].Drums[LCellIdx][0] > 0 then Inc(LBarDrumHits);
                  if LWinGrids[W].Drums[LCellIdx][1] > 0 then Inc(LBarDrumHits);
                  if LWinGrids[W].Drums[LCellIdx][2] > 0 then Inc(LBarDrumHits);
                end;

                LStepObj := TJSONObject.Create;
                LStepObj.Add('step', LStep);
                LStepObj.Add('known', (LCellIdx < Length(LWinGrids[W].Known)) and LWinGrids[W].Known[LCellIdx]);
                if LCellIdx < Length(LWinGrids[W].PitchOrigins) then
                  LStepObj.Add('origin', PitchOriginName(LWinGrids[W].PitchOrigins[LCellIdx]))
                else
                  LStepObj.Add('origin', 'unknown');
                LStepObj.Add('bass', LBassMidi);
                if (LCellIdx < Length(LWinGrids[W].LowBandLevels)) and
                   (LWinGrids[W].LowBandLevels[LCellIdx] > 0) then
                  LStepObj.Add('low_band_dbfs', Round2(20 * Log10(
                    LWinGrids[W].LowBandLevels[LCellIdx] / 1000000)));
                if (LCellIdx < Length(LWinGrids[W].Frames)) and (Length(LWinGrids[W].Frames[LCellIdx]) >= 1) then
                  LStepObj.Add('bass_act', Ord(LWinGrids[W].Frames[LCellIdx][0].Action))
                else
                  LStepObj.Add('bass_act', Ord(caRest));
                LStepObj.Add('chord', LChordArr);
                if (LCellIdx < Length(LWinGrids[W].Frames)) and (Length(LWinGrids[W].Frames[LCellIdx]) >= 2) then
                  LStepObj.Add('chord_act', Ord(LWinGrids[W].Frames[LCellIdx][1].Action))
                else
                  LStepObj.Add('chord_act', Ord(caRest));
                LStepObj.Add('lead', LLeadMidi);
                if (LCellIdx < Length(LWinGrids[W].Frames)) and (Length(LWinGrids[W].Frames[LCellIdx]) >= 3) then
                  LStepObj.Add('lead_act', Ord(LWinGrids[W].Frames[LCellIdx][2].Action))
                else
                  LStepObj.Add('lead_act', Ord(caRest));
                if LCellIdx < Length(LWinGrids[W].Drums) then
                begin
                  LStepObj.Add('kick', LWinGrids[W].Drums[LCellIdx][0]);
                  LStepObj.Add('snare', LWinGrids[W].Drums[LCellIdx][1]);
                  LStepObj.Add('hat', LWinGrids[W].Drums[LCellIdx][2]);
                end
                else
                begin
                  LStepObj.Add('kick', 0);
                  LStepObj.Add('snare', 0);
                  LStepObj.Add('hat', 0);
                end;
                if B <= High(LWinGrids[W].BarDiagnostics) then
                  with LWinGrids[W].BarDiagnostics[B].UpperAttacks[LStep] do
                    if Frame > 0 then
                    begin
                      LStepObj.Add('upper_attack_ms', Round(LWinStartMs[W] + 1000.0 * Frame / LSr));
                      LStepObj.Add('hat_from_attack', ProposedHat);
                    end;
                LStepsArr.Add(LStepObj);
              end;

              LBarObj := TJSONObject.Create;
              LBarObj.Add('bar', LBarGlobalIdx);
              LBarObj.Add('start_ms', Round(LBarStartMs));
              LBarObj.Add('end_ms', Round(LBarEndMs));
              LBarObj.Add('local_bpm', Round2(LLocalBpm));
              LBarObj.Add('beat_conf', Round4(LBeatConf));
              LBarObj.Add('chord_label', LChordLbl);
              LBarObj.Add('chord_conf', Round4(LChordConf));
              LBarObj.Add('fx_space', LFxLbl);
              LBarObj.Add('drum_hits', LBarDrumHits);
              LBarObj.Add('steps', LStepsArr);
              LBarsArr.Add(LBarObj);
              Inc(LBarGlobalIdx);
            end;
          end;

          { Summary & Human-Readable Diagnostic Warnings / Pocket Tags }
          if LBpmCnt > 0.0 then
            LConsensusBpm := LSumBpm / LBpmCnt
          else
          begin
            LConsensusBpm := 120.0;
            LMinBpm := 120.0;
            LMaxBpm := 120.0;
          end;
          LWConf := 0.0;
          for W := 0 to LWinCount - 1 do LWConf := LWConf + LWinConf[W];
          LWConf := LWConf / Max(1, LWinCount);

          LSummaryObj := TJSONObject.Create;
          if LGlobalTonal.CandidateCount > 0 then
            LSummaryObj.Add('tonic', LGlobalTonal.Fits[0].Root)
          else
            LSummaryObj.Add('tonic', 0);
          LSummaryObj.Add('mode', LModeStr);
          LSummaryObj.Add('key_label', LKeyLabel);
          LSummaryObj.Add('key_confidence', Round4(LKeyConf));
          LSummaryObj.Add('tempo_bpm', Round(LConsensusBpm));
          LSummaryObj.Add('tempo_min_bpm', Round(LMinBpm));
          LSummaryObj.Add('tempo_max_bpm', Round(LMaxBpm));
          LSummaryObj.Add('beat_confidence', Round4(LWConf));
          LSummaryObj.Add('half_time_detected',
            (LTotalBarTempoVotes > 0) and (LHalfTimeVotes * 2 >= LTotalBarTempoVotes));
          LSummaryObj.Add('harmonic_share', Round4(LHarmShare));
          LSummaryObj.Add('percussive_share', Round4(LPercShare));
          LSummaryObj.Add('bar_count', LBarGlobalIdx);
          LSummaryObj.Add('known_cell_pct', Round((LKnownCells * 100.0) / Max(1, LTotalCells)));
          LSummaryObj.Add('periodic_pitch_pct', Round((LPeriodicCells * 100.0) / Max(1, LTotalCells)));
          LSummaryObj.Add('spectral_pitch_pct', Round((LSpectralCells * 100.0) / Max(1, LTotalCells)));
          LSummaryObj.Add('silence_pct', Round((LSilenceCells * 100.0) / Max(1, LTotalCells)));
          LSummaryObj.Add('unknown_pct', Round((LUnknownCells * 100.0) / Max(1, LTotalCells)));
          LSummaryObj.Add('timbre_label', AcousticTimbreFamilyLabel(LBlendedProfile.TimbreFamily));

          LChromaArr := TJSONArray.Create;
          for K := 0 to 11 do LChromaArr.Add(Round4(LGlobalChroma[K]));
          LSummaryObj.Add('chroma_12', LChromaArr);

          LTagsArr := TJSONArray.Create;
          if LBlendedProfile.DrumPresence01 < 0.16 then LTagsArr.Add('Drumless / Ambient')
          else if LBlendedProfile.DrumMicroJitter01 >= 0.55 then LTagsArr.Add('Loose Human Pocket')
          else if LBlendedProfile.DrumMicroJitter01 <= 0.25 then LTagsArr.Add('Tight Locked Pocket')
          else LTagsArr.Add('Natural Groove');
          if LBlendedProfile.SwingRatio01 >= 0.35 then LTagsArr.Add('Swung Feel');
          if LBlendedProfile.SnareLayback01 >= 0.28 then LTagsArr.Add('Laid-Back Snare');
          if LBlendedProfile.HatSubdiv16th01 >= 0.45 then LTagsArr.Add('16th-Note Hats');
          if LBlendedProfile.GuitarFuzz01 >= 0.38 then LTagsArr.Add('Heavy Fuzz / Distortion');
          if LBlendedProfile.KeyDownBloom01 >= 0.32 then LTagsArr.Add('Key-Down Reverb Bloom');
          if LBlendedProfile.EchoStrength01 >= 0.36 then LTagsArr.Add('Tempo-Synced Echo');
          if LBlendedProfile.ModulationDepth01 >= 0.32 then LTagsArr.Add('Chorus / Modulation');
          LSummaryObj.Add('pocket_tags', LTagsArr);

          LWarnArr := TJSONArray.Create;
          if LWConf < 0.32 then
            LWarnArr.Add('Weak beat pulse confidence - try testing 0.5x or 2x Forced BPM to check grid lock');
          if LKeyConf < 0.48 then
            LWarnArr.Add('Ambiguous key center - chroma energy spreads across multiple keys');
          if (LTotalCells > 0) and (LUnknownCells * 100 > LTotalCells * 20) then
            LWarnArr.Add(Format('%d%% of cells marked unknown - dense noise or very quiet passages',
              [Round((LUnknownCells * 100.0) / LTotalCells)]));
          if (LBlendedProfile.DrumPresence01 >= 0.30) and (LPercShare < 0.15) then
            LWarnArr.Add('Heavy sustain/fuzz may be masking HPSS percussive separation');
          if LBarGlobalIdx < 4 then
            LWarnArr.Add('Very short clip (<4 bars) - learner has limited pattern variety');
          LSummaryObj.Add('warnings', LWarnArr);

          Result.Add('summary', LSummaryObj);
          Result.Add('acoustic_profile', EncodeStudioAcousticProfile(LBlendedProfile));

          LBinsArr := TJSONArray.Create;
          for I := 0 to LBins - 1 do
          begin
            LBarObj := TJSONObject.Create;
            if LBinCnt[I] > 0 then
            begin
              LBarObj.Add('min', Round4(LBinMin[I]));
              LBarObj.Add('max', Round4(LBinMax[I]));
              LBarObj.Add('rms', Round4(Sqrt(LBinSq[I] / LBinCnt[I])));
            end
            else
            begin
              LBarObj.Add('min', 0.0);
              LBarObj.Add('max', 0.0);
              LBarObj.Add('rms', 0.0);
            end;
            if LBinHpssCnt[I] > 0 then
            begin
              LBarObj.Add('harm', Round4(Sqrt(LBinHarmSq[I] / LBinHpssCnt[I])));
              LBarObj.Add('perc', Round4(Sqrt(LBinPercSq[I] / LBinHpssCnt[I])));
            end
            else
            begin
              LBarObj.Add('harm', 0.0);
              LBarObj.Add('perc', 0.0);
            end;
            LBinsArr.Add(LBarObj);
          end;
          Result.Add('waveform_bins', LBinsArr);
          Result.Add('bars', LBarsArr);

          { Step probabilities & mined 1-bar drum groove patterns }
          LStepProbsObj := TJSONObject.Create;
          LKickA := TJSONArray.Create; LSnareA := TJSONArray.Create; LHatA := TJSONArray.Create;
          LBassA := TJSONArray.Create; LChordPA := TJSONArray.Create;
          for LStep := 0 to 7 do
          begin
            LKickA.Add(Round4(LBlendedProd.DrumStepProb[0, LStep]));
            LSnareA.Add(Round4(LBlendedProd.DrumStepProb[1, LStep]));
            LHatA.Add(Round4(LBlendedProd.DrumStepProb[2, LStep]));
            LBassA.Add(Round4(LBlendedProd.BassStepProb[LStep]));
            LChordPA.Add(Round4(LBlendedProd.ChordStepProb[LStep]));
          end;
          LStepProbsObj.Add('kick', LKickA);
          LStepProbsObj.Add('snare', LSnareA);
          LStepProbsObj.Add('hat', LHatA);
          LStepProbsObj.Add('bass', LBassA);
          LStepProbsObj.Add('chord', LChordPA);
          LStepProbsObj.Add('bar_density_kick', Round2(LBlendedProd.DrumBarDensity[0]));
          LStepProbsObj.Add('bar_density_snare', Round2(LBlendedProd.DrumBarDensity[1]));
          LStepProbsObj.Add('bar_density_hat', Round2(LBlendedProd.DrumBarDensity[2]));
          Result.Add('step_probs', LStepProbsObj);

          LPatsArr := TJSONArray.Create;
          for I := 0 to High(LBlendedProd.DrumPatterns) do
          begin
            LPatObj := TJSONObject.Create;
            LPatObj.Add('index', I);
            LPatObj.Add('is_fill', LBlendedProd.DrumPatterns[I].IsFill);
            LPatObj.Add('weight', Round2(LBlendedProd.DrumPatterns[I].Weight));
            LKickA := TJSONArray.Create; LSnareA := TJSONArray.Create; LHatA := TJSONArray.Create;
            for LStep := 0 to 7 do
            begin
              LKickA.Add(LBlendedProd.DrumPatterns[I].Steps[0, LStep]);
              LSnareA.Add(LBlendedProd.DrumPatterns[I].Steps[1, LStep]);
              LHatA.Add(LBlendedProd.DrumPatterns[I].Steps[2, LStep]);
            end;
            LPatObj.Add('kick', LKickA);
            LPatObj.Add('snare', LSnareA);
            LPatObj.Add('hat', LHatA);
            AddLearnedPitchedSteps(LPatObj, LBlendedProd.DrumPatterns[I]);
            LPatsArr.Add(LPatObj);
          end;
          Result.Add('drum_patterns', LPatsArr);

          LHpssObj := TJSONObject.Create;
          LHpssObj.Add('available', LHasHpssPreview);
          if LHasHpssPreview then
          begin
            LHpssObj.Add('harmonic_url', '/api/studio/xray-audio?hash=' + LClipHash + '&stem=harmonic');
            LHpssObj.Add('percussive_url', '/api/studio/xray-audio?hash=' + LClipHash + '&stem=percussive');
          end;
          Result.Add('hpss_audio', LHpssObj);
        except
          Result.Free;
          raise;
        end;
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
    LClipReceipt.Free;
    LMeta.Free;
    LSourceStream.Free;
  end;
end;

end.
